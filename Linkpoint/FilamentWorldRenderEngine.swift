// Linkpoint for iOS — Native Filament v1.81.0 Metal World Render Engine.
//
// Subclasses `BaseWorldRenderEngine` and conforms to `WorldRenderEngine` with
// `backend == .metal`, loading all 20 pre-compiled v81 Metal `.filamat` bundles
// from `Linkpoint/Materials/` and driving them through `LPFilamentMetalBridge`
// (`FilamentMetalBridge.h` / `FilamentMetalBridge.mm`).
//
// Wires all nine rendering modules + `BackgroundFramePrepWorker` +
// `SwapChainLifecyclePolicy` + live heightfield terrain + `WorldPrimGeometryBuilder`
// per-prim submeshes + `WorldAvatarRigBuilder` articulated skinned avatars +
// `SharedRenderResourcePool` / `TextureUploadFrameCoordinator` streamed 2D textures
// + live `GraphicsQualitySnapshot` (SSAO, SSR, AA) into the `CADisplayLink` loop.
//
// Guarded with `#if os(iOS) || os(macOS)` (and excluded from `Package.swift`)
// so `Package.swift` pure-Swift `swift test` and visionOS targets build
// without linking Filament.xcframework.

#if os(iOS) || os(macOS)
    import Foundation
    import Metal
    import QuartzCore
    import simd
    #if canImport(UIKit)
        import UIKit
    #elseif canImport(AppKit)
        import AppKit
    #endif

    // MARK: - CAMetalLayer Host View for Filament

    #if canImport(UIKit)
        /// `UIView` backed directly by a `CAMetalLayer` so Filament's Metal backend
        /// owns the swapchain drawables without `MTKView` interference.
        final class FilamentMetalLayerView: UIView {
            override static var layerClass: AnyClass {
                CAMetalLayer.self
            }

            var metalLayer: CAMetalLayer {
                // Guaranteed by `layerClass` override above.
                guard let metalLayer = layer as? CAMetalLayer else {
                    preconditionFailure("FilamentMetalLayerView layer must be CAMetalLayer")
                }
                return metalLayer
            }

            var onBoundsChanged: ((CGSize, CGFloat) -> Void)?

            override init(frame: CGRect) {
                super.init(frame: frame)
                configureLayer()
            }

            required init?(coder: NSCoder) {
                super.init(coder: coder)
                configureLayer()
            }

            private func configureLayer() {
                backgroundColor = .black
                isOpaque = true
                let scale = resolvedDisplayScale()
                contentScaleFactor = scale
                metalLayer.pixelFormat = .bgra8Unorm
                metalLayer.framebufferOnly = true
                metalLayer.contentsScale = scale
                _ = registerForTraitChanges([UITraitDisplayScale.self]) { (view: Self, _) in
                    view.setNeedsLayout()
                }
            }

            func resolvedDisplayScale() -> CGFloat {
                if let windowScale = window?.windowScene?.screen.scale, windowScale > 0 {
                    return windowScale
                }
                if traitCollection.displayScale > 0 {
                    return traitCollection.displayScale
                }
                return 2.0
            }

            override func didMoveToWindow() {
                super.didMoveToWindow()
                if window != nil {
                    setNeedsLayout()
                }
            }

            override func layoutSubviews() {
                super.layoutSubviews()
                let scale = resolvedDisplayScale()
                if contentScaleFactor != scale {
                    contentScaleFactor = scale
                }
                if metalLayer.contentsScale != scale {
                    metalLayer.contentsScale = scale
                }
                let drawableWidth = max(bounds.width * scale, 1)
                let drawableHeight = max(bounds.height * scale, 1)
                let newDrawableSize = CGSize(width: drawableWidth, height: drawableHeight)
                if metalLayer.drawableSize != newDrawableSize {
                    metalLayer.drawableSize = newDrawableSize
                }
                onBoundsChanged?(bounds.size, scale)
            }
        }
    #elseif canImport(AppKit)
        /// `NSView` backed directly by a `CAMetalLayer` so Filament's Metal backend
        /// owns the swapchain drawables without `MTKView` interference on macOS.
        final class FilamentMetalLayerView: NSView {
            private let backingMetalLayer = CAMetalLayer()

            var metalLayer: CAMetalLayer {
                backingMetalLayer
            }

            var onBoundsChanged: ((CGSize, CGFloat) -> Void)?
            var onWindowAttached: (() -> Void)?

            override init(frame frameRect: NSRect) {
                super.init(frame: frameRect)
                configureLayer()
            }

            required init?(coder: NSCoder) {
                super.init(coder: coder)
                configureLayer()
            }

            override func makeBackingLayer() -> CALayer {
                backingMetalLayer
            }

            override var isOpaque: Bool {
                true
            }

            override func hitTest(_ point: NSPoint) -> NSView? {
                nil
            }

            private func configureLayer() {
                wantsLayer = true
                layerContentsRedrawPolicy = .duringViewResize
                let scale = resolvedDisplayScale()
                backingMetalLayer.backgroundColor = NSColor.black.cgColor
                backingMetalLayer.isOpaque = true
                backingMetalLayer.pixelFormat = .bgra8Unorm
                backingMetalLayer.framebufferOnly = true
                backingMetalLayer.contentsScale = scale
            }

            func resolvedDisplayScale() -> CGFloat {
                if let windowScale = window?.backingScaleFactor, windowScale > 0 {
                    return windowScale
                }
                if let screenScale = NSScreen.main?.backingScaleFactor, screenScale > 0 {
                    return screenScale
                }
                return 2.0
            }

            override func viewDidMoveToWindow() {
                super.viewDidMoveToWindow()
                if window != nil {
                    needsLayout = true
                    updateDrawableSize()
                    onWindowAttached?()
                }
            }

            override func viewDidChangeBackingProperties() {
                super.viewDidChangeBackingProperties()
                needsLayout = true
                updateDrawableSize()
            }

            override func layout() {
                super.layout()
                updateDrawableSize()
            }

            private func updateDrawableSize() {
                let scale = resolvedDisplayScale()
                if backingMetalLayer.contentsScale != scale {
                    backingMetalLayer.contentsScale = scale
                }
                let drawableWidth = max(bounds.width * scale, 1)
                let drawableHeight = max(bounds.height * scale, 1)
                let newDrawableSize = CGSize(width: drawableWidth, height: drawableHeight)
                if backingMetalLayer.drawableSize != newDrawableSize {
                    backingMetalLayer.drawableSize = newDrawableSize
                }
                onBoundsChanged?(bounds.size, scale)
            }
        }
    #endif

    // MARK: - DisplayLink Weak Proxy

    private final class FilamentDisplayLinkProxy: NSObject {
        weak var engine: FilamentWorldRenderEngine?

        init(engine: FilamentWorldRenderEngine) {
            self.engine = engine
        }

        @objc func handleDisplayLinkTick(_ link: CADisplayLink) {
            engine?.handleDisplayLinkTick(link)
        }
    }

    // MARK: - Per-Prim Geometry Cache Types

    private struct FilamentSubmeshBuffers {
        let faceIndex: Int
        let vertexBuffer: LPFilamentVertexBuffer
        let indexBuffer: LPFilamentIndexBuffer
        let boundsMin: SIMD3<Float>
        let boundsMax: SIMD3<Float>
        let isFallbackCube: Bool
    }

    private struct FilamentPrimSubmeshRecord {
        let entity: LPFilamentEntity
        let materialInstance: LPFilamentMaterialInstance
        let faceIndex: Int
        let isSkinned: Bool
        let isUnlit: Bool
        var isBlend: Bool = false
        var vertexBuffer: LPFilamentVertexBuffer?
        var textureId: UUID?
        var boundTextureId: UUID?
    }

    private struct FilamentPrimEntityRecord {
        let isAvatar: Bool
        let isFlyingRig: Bool
        let isCpuSkinned: Bool
        var appliedPoseRevision: Int64
        var customSelfRigRevision: UInt64 = 0
        let meshKey: PrimGeometryCacheKey?
        var submeshes: [FilamentPrimSubmeshRecord]
        var ownedVertexBuffers: [LPFilamentVertexBuffer]
        var ownedIndexBuffers: [LPFilamentIndexBuffer]
    }

    // MARK: - FilamentWorldRenderEngine

    /// Native Filament v1.81.0 Metal implementation of `WorldRenderEngine`.
    final class FilamentWorldRenderEngine: BaseWorldRenderEngine {
        /// Filament Metal GPU skinning bone budget (`GpuSkinningPolicy.filamentMaxBones`).
        static let maxSkinnedBones: Int = GpuSkinningPolicy.filamentMaxBones
        static let defaultSkinnedMaskCutoff: Float = GpuSkinningPolicy.defaultMaskCutoff

        enum InitError: LocalizedError {
            case metal3Unsupported
            case bridgeCreationFailed(String)
            case materialLoadFailed(String)
            case sceneCreationFailed

            var errorDescription: String? {
                switch self {
                case .metal3Unsupported:
                    return "Metal 3 GPU family is required for Filament Metal rendering."
                case .bridgeCreationFailed(let reason):
                    return "Filament Metal engine initialization failed: \(reason)"
                case .materialLoadFailed(let reason):
                    return "Filament v81 material bundle load failed: \(reason)"
                case .sceneCreationFailed:
                    return "Filament scene/view/camera creation failed."
                }
            }
        }

        // Native Filament bridge & core scene graph objects
        private let bridge: LPFilamentMetalBridge
        private let scene: LPFilamentScene
        private let mainView: LPFilamentView
        private let cameraEntity: LPFilamentEntity
        private let camera: LPFilamentCamera
        private let sunEntity: LPFilamentEntity

        // Dedicated orthographic HUD overlay scene, camera, and translucent view
        private let hudScene: LPFilamentScene
        private let hudView: LPFilamentView
        private let hudCameraEntity: LPFilamentEntity
        private let hudCamera: LPFilamentCamera
        private var hudEntities: [Int64: FilamentPrimEntityRecord] = [:]
        private var hudEntitiesDirty: Bool = false

        // Loaded v81 .filamat materials: all 13 core from init,
        // plus each optional as the post-first-frame pump stages
        // it (cycle 644; cycle 643 staged all 7 at init).
        // Downstream lookups already fall back while an optional
        // is pending or failed, e.g. skinned -> prim_lit/prim,
        // weather if-let.
        private(set) var loadedMaterials: [String: LPFilamentMaterial] = [:]
        /// Optional materials that failed to prepare/attach while
        /// staging, in staging order (empty when all 7 attached).
        private(set) var optionalMaterialFailures: [StagedOptionalFailure] = []
        /// Bundle the optional .filamat payloads load from, kept
        /// for the deferred pump (init loads core only).
        private let materialBundle: Bundle
        /// Optionals not yet staged; drained 2 per display-link
        /// tick after the first rendered frame.
        private var optionalStagingQueue = OptionalMaterialStagingQueue()
        private var hasRenderedFirstFrame = false
        private var sharedInstances: [String: LPFilamentMaterialInstance] = [:]

        // Dynamic terrain heightfield buffers (rebuilt when `terrainHeights` updates)
        private var terrainVertexBuffer: LPFilamentVertexBuffer
        private var terrainIndexBuffer: LPFilamentIndexBuffer
        private let terrainEntity: LPFilamentEntity
        private var terrainFingerprint = WorldTerrainFingerprint()

        // Shared procedural GPU geometry & placeholders
        private let cubeVertexBuffer: LPFilamentVertexBuffer
        private let cubeIndexBuffer: LPFilamentIndexBuffer
        private let standingAvatarSubmeshes: [FilamentSubmeshBuffers]
        private let flyingAvatarSubmeshes: [FilamentSubmeshBuffers]
        private var customSelfAvatarSubmeshes: [FilamentSubmeshBuffers] = []
        private var customSelfAvatarRigRevision: UInt64 = 0
        private var customSelfAvatarIsFlying: Bool = false
        private var customSelfAvatarDirty: Bool = false
        private let waterVertexBuffer: LPFilamentVertexBuffer
        private let waterIndexBuffer: LPFilamentIndexBuffer
        private let waterEntity: LPFilamentEntity
        private let weatherVertexBuffer: LPFilamentVertexBuffer
        private let weatherIndexBuffer: LPFilamentIndexBuffer
        private let weatherEntity: LPFilamentEntity
        private let whiteTexture2D: LPFilamentTexture
        private let whiteCubemap: LPFilamentTexture

        // Per-prim GPU geometry cache (ref-counted so buffers are never freed while bound)
        private var primMeshCache = WorldPrimSubmeshCache<FilamentSubmeshBuffers>(
            maxEntries: WorldRenderSceneDefaults.maxCachedPrimMeshes,
            evictionPolicy: .refCounted
        )

        // Texture streaming & GPU upload cache (`SharedRenderResourcePool` + `TextureUploadFrameCoordinator`)
        private let textureUploadDriver = WorldTextureUploadDriver<LPFilamentTexture>()

        // Active dynamic entities
        private var primEntities: [Int64: FilamentPrimEntityRecord] = [:]
        private var punctualLightEntities: [Int64: LPFilamentEntity] = [:]
        private var appliedPunctualLightSpecs: [Int64: FilamentLightSpec] = [:]
        private var activeIndirectLight: LPFilamentIndirectLight?

        // Frame pipeline coordinator (9 rendering modules + BackgroundFramePrepWorker + FilamentWorldPipeline)
        private let pipeline: FilamentFramePipelineCoordinator
        private let worldPipeline: FilamentWorldPipeline
        private lazy var reflectionsEngine = makeReflectionsEngine()
        private lazy var refractionPassEngine = makeRefractionPassEngine()
        private var flexibleElapsedSeconds: Float = 0
        private var frameIndex: Int64 = 0
        private let flexiScratchBuffers = FlexiScratchBuffers()
        private var warmedMaterialMasks: [String: UInt32] = [:]
        private var appliedViewFogPlan: FilamentViewFogPlan?
        private var appliedColorGradingKey: ColorGradingBuildKey?
        private var lastGradingInputChangeNanos: Int64?
        private var appliedSunShadowActive: Bool?
        private var appliedSunShadowMapSize: Int = 0
        private var sculptRebuildNeeded: Bool = false

        // SwapChain lifecycle & display link
        private weak var metalLayerView: FilamentMetalLayerView?
        private var displayLink: CADisplayLink?
        private lazy var displayLinkProxy = FilamentDisplayLinkProxy(engine: self)
        private let lifecycleHelper = WorldRenderLifecycleHelper()
        private var isDestroyed = false
        private var isForegroundActive = true
        private var lastFrameTimestampNs: Int64 = 0
        private var lastFpsWindowTimestamp: CFTimeInterval = 0
        private var framesInCurrentWindow: Int = 0
        private var viewportDrawableSize = CGSize(width: 1, height: 1)
        private var lastAppliedFovDegrees: Double?
        private var projectorShadowMotionTracker = ProjectorShadowMotionPolicy.Tracker()
        private let scaledSceneCoordinator = WorldScaledSceneCoordinator()
        private var pickGeneration: UInt64 = 0

        /// Punctual lights fed by the session (synced through `SpotShadow`).
        var punctualLights: [FilamentLightSpec] = []

        private lazy var swapChainPolicy: SwapChainLifecyclePolicy<LPFilamentSwapChain> = {
            SwapChainLifecyclePolicy(
                flushAndWait: { [weak self] timeoutNs in
                    guard let self, !self.isDestroyed else { return true }
                    return self.bridge.flushAndWait(withTimeoutNs: UInt64(max(timeoutNs, 0)))
                },
                destroySwapChain: { [weak self] chain in
                    self?.bridge.destroy(chain)
                },
                scheduleDeferredDrain: { [weak self] delayMs in
                    self?.lifecycleHelper.scheduleDeferredSwapChainDrain(delayMs: delayMs) { [weak self] in
                        _ = self?.swapChainPolicy.drainPending()
                    }
                },
                cancelDeferredDrain: { [weak self] in
                    self?.lifecycleHelper.cancelDeferredSwapChainDrain()
                },
                surfaceDestroyFlushTimeoutNs: SwapChainLifecycle.surfaceDestroyFlushTimeoutNs,
                probeFlushTimeoutNs: SwapChainLifecycle.probeFlushTimeoutNs,
                retryDelayMs: SwapChainLifecycle.retryDelayMs
            )
        }()

        // MARK: - Initialization

        init(
            materialBundle: Bundle = .main,
            requireMetal3: Bool = true
        ) throws {
            if requireMetal3 {
                let cap = RenderBackendProbe.detectMetalCapability()
                guard cap.deviceAvailable && cap.supportsMetal3Features else {
                    throw InitError.metal3Unsupported
                }
            }

            // 1. Create Filament v1.81.0 Engine with Backend::METAL
            let createdBridge: LPFilamentMetalBridge
            do {
                guard let bridge = try LPFilamentMetalBridge() else {
                    throw InitError.bridgeCreationFailed("LPFilamentMetalBridge init returned nil")
                }
                createdBridge = bridge
            } catch let error as InitError {
                throw error
            } catch {
                throw InitError.bridgeCreationFailed(error.localizedDescription)
            }
            self.bridge = createdBridge

            // 2. Load the 13 core pre-compiled v81 .filamat bundles
            // (fatal — first frame cannot render without them).
            // The 7 optional materials no longer load here (cycle
            // 644, completing Android #856's staged half; cycle
            // 643 made them non-fatal at init): they stage through
            // StagedOptionalMaterialRunner in budgeted batches on
            // display-link ticks after the first rendered frame
            // (pumpOptionalMaterialStaging), and a failure skips
            // that material instead of destroying the engine
            // (which previously forced the Reduced Metal fallback
            // for e.g. a corrupt weather bundle).
            self.materialBundle = materialBundle
            var compiledMaterials: [String: LPFilamentMaterial] = [:]
            compiledMaterials.reserveCapacity(MaterialBundlePolicy.catalog.count)
            for name in StagedMaterialCatalog.coreNames {
                do {
                    let pkg = try FilamentMaterialCatalog.loadPrecompiledBundle(
                        name: name, from: materialBundle
                    )
                    compiledMaterials[name] = try createdBridge.createMaterial(
                        withPackageData: pkg.data
                    )
                } catch {
                    for loaded in compiledMaterials.values {
                        createdBridge.destroy(loaded)
                    }
                    createdBridge.destroyEngine()
                    throw InitError.materialLoadFailed("\(name): \(error.localizedDescription)")
                }
            }
            self.loadedMaterials = compiledMaterials

            // 3. Create Scene, Main View, Camera, and Sun Light
            guard let createdScene = createdBridge.createScene(),
                  let createdMainView = createdBridge.createView() else {
                for loaded in compiledMaterials.values { createdBridge.destroy(loaded) }
                createdBridge.destroyEngine()
                throw InitError.sceneCreationFailed
            }
            let camEntity = createdBridge.createEntity()
            guard let createdCamera = createdBridge.createCamera(for: camEntity) else {
                createdBridge.destroy(createdMainView)
                createdBridge.destroy(createdScene)
                createdBridge.destroy(camEntity)
                for loaded in compiledMaterials.values { createdBridge.destroy(loaded) }
                createdBridge.destroyEngine()
                throw InitError.sceneCreationFailed
            }

            self.scene = createdScene
            self.mainView = createdMainView
            self.cameraEntity = camEntity
            self.camera = createdCamera
            self.sunEntity = createdBridge.createEntity()

            // Create dedicated HUD Scene, Translucent View, and Orthographic Camera
            guard let createdHudScene = createdBridge.createScene(),
                  let createdHudView = createdBridge.createView() else {
                createdBridge.destroyCamera(for: camEntity)
                createdBridge.destroy(camEntity)
                createdBridge.destroy(createdMainView)
                createdBridge.destroy(createdScene)
                for loaded in compiledMaterials.values { createdBridge.destroy(loaded) }
                createdBridge.destroyEngine()
                throw InitError.sceneCreationFailed
            }
            let createdHudCamEntity = createdBridge.createEntity()
            guard let createdHudCamera = createdBridge.createCamera(for: createdHudCamEntity) else {
                createdBridge.destroy(createdHudCamEntity)
                createdBridge.destroy(createdHudView)
                createdBridge.destroy(createdHudScene)
                createdBridge.destroyCamera(for: camEntity)
                createdBridge.destroy(camEntity)
                createdBridge.destroy(createdMainView)
                createdBridge.destroy(createdScene)
                for loaded in compiledMaterials.values { createdBridge.destroy(loaded) }
                createdBridge.destroyEngine()
                throw InitError.sceneCreationFailed
            }
            self.hudScene = createdHudScene
            self.hudView = createdHudView
            self.hudCameraEntity = createdHudCamEntity
            self.hudCamera = createdHudCamera

            // Configure translucent orthographic HUD View with post-processing, shadows, bloom, and SSAO disabled
            createdBridge.setScene(createdHudScene, on: createdHudView)
            createdBridge.setCamera(createdHudCamera, on: createdHudView)
            createdBridge.setBlendMode(.translucent, on: createdHudView)
            createdBridge.setPostProcessingEnabled(false, on: createdHudView)
            createdBridge.setShadowingEnabled(false, on: createdHudView)
            createdBridge.setBloomEnabled(false, strength: 0.0, levels: 0, highlight: 0.0, on: createdHudView)
            createdBridge.setAmbientOcclusionQuality(.off, on: createdHudView)
            createdBridge.setScreenSpaceReflectionsEnabled(false, on: createdHudView)
            createdBridge.setAntiAliasingMode(.none, on: createdHudView)
            createdBridge.setDynamicResolutionEnabled(false, minScale: 1.0, maxScale: 1.0, on: createdHudView)
            createdBridge.look(
                atEye: simd_double3(
                    Double(WorldHudMath.cameraEye.x),
                    Double(WorldHudMath.cameraEye.y),
                    Double(WorldHudMath.cameraEye.z)
                ),
                center: simd_double3(
                    Double(WorldHudMath.cameraCenter.x),
                    Double(WorldHudMath.cameraCenter.y),
                    Double(WorldHudMath.cameraCenter.z)
                ),
                up: simd_double3(
                    Double(WorldHudMath.cameraUp.x),
                    Double(WorldHudMath.cameraUp.y),
                    Double(WorldHudMath.cameraUp.z)
                ),
                on: createdHudCamera
            )

            // Configure main View (layer 0 + water layer 1, shadows, LINEAR color grading, bloom)
            createdBridge.setScene(createdScene, on: createdMainView)
            createdBridge.setCamera(createdCamera, on: createdMainView)
            createdBridge.setVisibleLayersSelect(
                UInt8(WaterRenderLayers.mainViewLayers),
                values: UInt8(WaterRenderLayers.mainViewLayers),
                on: createdMainView
            )
            createdBridge.setShadowingEnabled(true, on: createdMainView)
            createdBridge.setPostProcessingEnabled(true, on: createdMainView)
            createdBridge.setBloomEnabled(
                true,
                strength: min(0.18, FilamentRenderPolicy.maxFilamentBloomStrength),
                levels: UInt8(FilamentRenderPolicy.safeFilamentBloomLevels),
                highlight: FilamentRenderPolicy.maxBloomHighlightClamp,
                on: createdMainView
            )
            createdBridge.setClearColorR(0.12, g: 0.24, b: 0.48, a: 1.0, clear: true, discard: true)

            // 4. Create placeholder white 2D texture and white cubemap
            let whitePixel = Data([255, 255, 255, 255])
            guard let tex2D = createdBridge.create2DRGBA8Texture(withWidth: 1, height: 1, pixels: whitePixel, generateMipmaps: false),
                  let cubeWhite = createdBridge.createSolidWhiteCubemap() else {
                createdBridge.destroyCamera(for: createdHudCamEntity)
                createdBridge.destroy(createdHudCamEntity)
                createdBridge.destroy(createdHudView)
                createdBridge.destroy(createdHudScene)
                createdBridge.destroyCamera(for: camEntity)
                createdBridge.destroy(camEntity)
                createdBridge.destroy(createdMainView)
                createdBridge.destroy(createdScene)
                for loaded in compiledMaterials.values { createdBridge.destroy(loaded) }
                createdBridge.destroyEngine()
                throw InitError.sceneCreationFailed
            }
            self.whiteTexture2D = tex2D
            self.whiteCubemap = cubeWhite

            // 5. Build shared GPU meshes (terrain, fallback cube, per-channel standing & flying avatars, water plane, weather volume)
            let terrainMesh = WorldProceduralGeometry.buildTerrainMesh(cellsPerSide: 32)
            let cubeMesh = WorldProceduralGeometry.buildUnitCube()
            let standingRigSubs = WorldAvatarRigBuilder.buildArticulatedAvatarSubmeshes(isFlying: false, includeSkirt: true)
            let flyingRigSubs = WorldAvatarRigBuilder.buildArticulatedAvatarSubmeshes(isFlying: true, includeSkirt: true)
            let waterMesh = Self.buildWaterPlaneMesh(waterZ: 0.0)
            let weatherMesh = Self.buildWeatherQuadMesh()

            var uploadedStandingSubs: [FilamentSubmeshBuffers] = []
            uploadedStandingSubs.reserveCapacity(standingRigSubs.count)
            for sub in standingRigSubs {
                if let vb = Self.uploadSkinnedVertices(sub.vertices, bridge: createdBridge),
                   let ib = Self.uploadIndices(sub.indices, bridge: createdBridge) {
                    let (bMin, bMax) = Self.computeBounds(for: sub.vertices)
                    uploadedStandingSubs.append(FilamentSubmeshBuffers(
                        faceIndex: sub.faceIndex,
                        vertexBuffer: vb,
                        indexBuffer: ib,
                        boundsMin: bMin,
                        boundsMax: bMax,
                        isFallbackCube: false
                    ))
                }
            }
            var uploadedFlyingSubs: [FilamentSubmeshBuffers] = []
            uploadedFlyingSubs.reserveCapacity(flyingRigSubs.count)
            for sub in flyingRigSubs {
                if let vb = Self.uploadSkinnedVertices(sub.vertices, bridge: createdBridge),
                   let ib = Self.uploadIndices(sub.indices, bridge: createdBridge) {
                    let (bMin, bMax) = Self.computeBounds(for: sub.vertices)
                    uploadedFlyingSubs.append(FilamentSubmeshBuffers(
                        faceIndex: sub.faceIndex,
                        vertexBuffer: vb,
                        indexBuffer: ib,
                        boundsMin: bMin,
                        boundsMax: bMax,
                        isFallbackCube: false
                    ))
                }
            }

            guard let tVB = Self.uploadRigidVertices(terrainMesh.vertices, bridge: createdBridge),
                  let tIB = Self.uploadIndices(terrainMesh.indices, bridge: createdBridge),
                  let cVB = Self.uploadRigidVertices(cubeMesh.vertices, bridge: createdBridge),
                  let cIB = Self.uploadIndices(cubeMesh.indices, bridge: createdBridge),
                  !uploadedStandingSubs.isEmpty,
                  !uploadedFlyingSubs.isEmpty,
                  let wVB = Self.uploadRigidVertices(waterMesh.vertices, bridge: createdBridge),
                  let wIB = Self.uploadIndices(waterMesh.indices, bridge: createdBridge),
                  let pVB = Self.uploadRigidVertices(weatherMesh.vertices, bridge: createdBridge),
                  let pIB = Self.uploadIndices(weatherMesh.indices, bridge: createdBridge) else {
                for sub in uploadedStandingSubs {
                    createdBridge.destroy(sub.vertexBuffer)
                    createdBridge.destroy(sub.indexBuffer)
                }
                for sub in uploadedFlyingSubs {
                    createdBridge.destroy(sub.vertexBuffer)
                    createdBridge.destroy(sub.indexBuffer)
                }
                createdBridge.destroy(tex2D)
                createdBridge.destroy(cubeWhite)
                createdBridge.destroyCamera(for: createdHudCamEntity)
                createdBridge.destroy(createdHudCamEntity)
                createdBridge.destroy(createdHudView)
                createdBridge.destroy(createdHudScene)
                createdBridge.destroyCamera(for: camEntity)
                createdBridge.destroy(camEntity)
                createdBridge.destroy(createdMainView)
                createdBridge.destroy(createdScene)
                for loaded in compiledMaterials.values { createdBridge.destroy(loaded) }
                createdBridge.destroyEngine()
                throw InitError.sceneCreationFailed
            }

            self.terrainVertexBuffer = tVB
            self.terrainIndexBuffer = tIB
            self.cubeVertexBuffer = cVB
            self.cubeIndexBuffer = cIB
            self.standingAvatarSubmeshes = uploadedStandingSubs
            self.flyingAvatarSubmeshes = uploadedFlyingSubs
            self.waterVertexBuffer = wVB
            self.waterIndexBuffer = wIB
            self.weatherVertexBuffer = pVB
            self.weatherIndexBuffer = pIB

            self.terrainEntity = createdBridge.createEntity()
            self.waterEntity = createdBridge.createEntity()
            self.weatherEntity = createdBridge.createEntity()

            let initialFlatSkybox = createdBridge.createFlatColorSkyboxR(0.14, g: 0.34, b: 0.68, a: 1.0)
            if let initialFlatSkybox {
                createdBridge.setSkybox(initialFlatSkybox, on: createdScene)
            }
            let framePipeline = FilamentFramePipelineCoordinator(initialSkybox: initialFlatSkybox)
            self.pipeline = framePipeline
            self.worldPipeline = FilamentWorldPipeline(
                sceneStore: framePipeline.cullIndex,
                backend: .metal,
                framePrepWorker: framePipeline.prepWorker,
                resourcePool: textureUploadDriver.resourcePool
            )

            super.init(backend: .metal, resourcePool: textureUploadDriver.resourcePool)

            // 6. Initialize shared material instances, scene entities, refraction pass, and sun light
            setupSharedSceneEntities()
            applyGraphicsSettings(appliedGraphicsSettings)
            applyColorGradingIfNeeded(nowNanos: Int64(CACurrentMediaTime() * 1_000_000_000.0))
            warmUpCoreMaterialsIfForeground()
            pipeline.installRefractionPass(engine: refractionPassEngine, scene: createdScene, camera: createdCamera)
            pipeline.syncScenePrims(scenePrims)
            rebuildPrimEntities(from: scenePrims)
            lifecycleHelper.installObservers(
                appKitPreset: .hideUnhideAndActive,
                onPause: { [weak self] in
                    self?.pauseForBackground()
                },
                onResume: { [weak self] in
                    self?.resumeFromBackground()
                }
            )
        }

        deinit {
            tearDown()
        }

        // MARK: - Surface Attachment

        func attach(to layerView: FilamentMetalLayerView) {
            guard !isDestroyed else { return }
            metalLayerView = layerView
            layerView.onBoundsChanged = { [weak self] size, scale in
                self?.handleDrawableResize(boundsSize: size, scale: scale)
            }
            #if os(macOS)
                layerView.onWindowAttached = { [weak self] in
                    guard let self, self.isRunning, self.isForegroundActive, !self.isDestroyed else { return }
                    self.stopDisplayLink()
                    self.startDisplayLink()
                }
            #endif
            let scale = layerView.resolvedDisplayScale()
            handleDrawableResize(boundsSize: layerView.bounds.size, scale: scale)
            _ = swapChainPolicy.onSurfaceCreated { [bridge, metalLayer = layerView.metalLayer] in
                bridge.createSwapChain(with: metalLayer)
                    ?? bridge.createHeadlessSwapChain(withWidth: 1, height: 1)!
            }
            if isRunning && isForegroundActive {
                startDisplayLink()
            }
        }

        func detachSurface() {
            stopDisplayLink()
            _ = swapChainPolicy.onSurfaceDestroyed()
            metalLayerView?.onBoundsChanged = nil
            #if os(macOS)
                metalLayerView?.onWindowAttached = nil
            #endif
            metalLayerView = nil
        }

        private func handleDrawableResize(boundsSize: CGSize, scale: CGFloat) {
            let w = max(Int((boundsSize.width * scale).rounded()), 1)
            let h = max(Int((boundsSize.height * scale).rounded()), 1)
            viewportDrawableSize = CGSize(width: w, height: h)
            let proj = FilamentHandleLifecyclePolicy.resizeProjection(
                currentFovDegrees: Double(cameraPose.fovDegrees),
                lastAppliedFovDegrees: lastAppliedFovDegrees,
                drawableWidth: w,
                drawableHeight: h
            )
            bridge.setProjectionFovDegrees(
                proj.fovDegrees,
                aspect: proj.aspect,
                near: Double(WorldCameraMath.nearPlaneMeters),
                far: Double(WorldCameraMath.farPlaneMeters),
                on: camera
            )
            lastAppliedFovDegrees = FilamentHandleLifecyclePolicy.lastAppliedFovAfterResize(
                appliedFovDegrees: proj.fovDegrees,
                applySucceeded: true,
                previousLastAppliedFovDegrees: lastAppliedFovDegrees
            )
            bridge.setViewportX(0, y: 0, width: UInt32(proj.drawableWidth), height: UInt32(proj.drawableHeight), on: mainView)
            bridge.setViewportX(0, y: 0, width: UInt32(proj.drawableWidth), height: UInt32(proj.drawableHeight), on: hudView)
            hudEntitiesDirty = true
            pipeline.resizeRefractionPass(viewportWidth: proj.drawableWidth, viewportHeight: proj.drawableHeight) { [weak self] textureObj in
                self?.bindWaterRefractionMap(textureObj)
            }
        }

        private func bindWaterRefractionMap(_ textureObj: AnyObject?) {
            guard !isDestroyed, let waterMi = sharedInstances["water"] else { return }
            let samplerMode: LPFilamentSamplerMode = RefractionMapSampler.wrapMode == .clampToEdge
                ? .clampLinear
                : .repeatLinear
            if let tex = textureObj as? LPFilamentTexture {
                bridge.setTexture(
                    tex,
                    samplerMode: samplerMode,
                    forParameter: RefractionMapSampler.uniformName,
                    on: waterMi
                )
                bridge.setFloat(1.0, forParameter: "uUseRefraction", on: waterMi)
            } else {
                bridge.setTexture(
                    whiteTexture2D,
                    samplerMode: samplerMode,
                    forParameter: RefractionMapSampler.uniformName,
                    on: waterMi
                )
                bridge.setFloat(0.0, forParameter: "uUseRefraction", on: waterMi)
            }
        }

        // MARK: - WorldRenderEngine Lifecycle

        override func start() {
            guard !isDestroyed else { return }
            super.start()
            textureUploadDriver.isSceneActive = isForegroundActive
            if isForegroundActive {
                worldPipeline.resumeFromBackground()
                if let layerView = metalLayerView, swapChainPolicy.windowSwapChain == nil {
                    _ = swapChainPolicy.onSurfaceCreated { [bridge, metalLayer = layerView.metalLayer] in
                        bridge.createSwapChain(with: metalLayer)
                            ?? bridge.createHeadlessSwapChain(withWidth: 1, height: 1)!
                    }
                }
                startDisplayLink()
            }
        }

        override func pauseForBackground() {
            isForegroundActive = false
            textureUploadDriver.isSceneActive = false
            worldPipeline.pauseForBackground()
            super.pauseForBackground()
            stopDisplayLink()
            // Retire window swapchain within 1.2 s budget before iOS suspends.
            _ = swapChainPolicy.onSurfaceDestroyed()
        }

        override func resumeFromBackground() {
            guard !isDestroyed else { return }
            isForegroundActive = true
            textureUploadDriver.isSceneActive = true
            worldPipeline.resumeFromBackground()
            super.resumeFromBackground()
            if let layerView = metalLayerView {
                _ = swapChainPolicy.onSurfaceCreated { [bridge, metalLayer = layerView.metalLayer] in
                    bridge.createSwapChain(with: metalLayer)
                        ?? bridge.createHeadlessSwapChain(withWidth: 1, height: 1)!
                }
                startDisplayLink()
            }
            warmUpCoreMaterialsIfForeground()
        }

        override func tearDown() {
            guard !isDestroyed else { return }
            isDestroyed = true
            pickGeneration &+= 1
            isForegroundActive = false
            optionalStagingQueue.cancel()
            textureUploadDriver.isSceneActive = false
            scaledSceneCoordinator.reset()
            worldPipeline.shutdown()
            super.tearDown()

            stopDisplayLink()
            lifecycleHelper.removeObservers()
            lifecycleHelper.cancelDeferredSwapChainDrain()

            // Unbind water env/refraction maps BEFORE ReflectionsManager destroys cubemap
            // (WaterMaterialDriverPolicy.unbindBeforeUninstall).
            if let waterMi = sharedInstances["water"] {
                bridge.setTexture(whiteCubemap, samplerMode: .repeatLinear, forParameter: "uEnvironmentMap", on: waterMi)
                bridge.setFloat(0, forParameter: "uUseEnvironmentMap", on: waterMi)
                bridge.setTexture(whiteTexture2D, samplerMode: .clampLinear, forParameter: RefractionMapSampler.uniformName, on: waterMi)
                bridge.setFloat(0, forParameter: "uUseRefraction", on: waterMi)
            }

            if FilamentHandleLifecyclePolicy.teardownSteps().contains(.nullSceneSkybox) {
                bridge.setSkybox(nil, on: scene)
            }
            bridge.setIndirectLight(nil, on: scene)
            if let ibl = activeIndirectLight {
                bridge.destroy(ibl)
                activeIndirectLight = nil
            }

            pipeline.destroy(reflectionsEngine: reflectionsEngine)

            // Remove and destroy dynamic prim & light entities
            for record in primEntities.values {
                destroyPrimEntityRecord(record)
            }
            primEntities.removeAll()

            // Destroy HUD overlay entities before cached per-prim geometry buffers
            for record in hudEntities.values {
                destroyHudEntityRecord(record)
            }
            hudEntities.removeAll()

            // Destroy cached per-prim geometry buffers
            primMeshCache.clear { [bridge] sub in
                guard !sub.isFallbackCube else { return }
                bridge.destroy(sub.vertexBuffer)
                bridge.destroy(sub.indexBuffer)
            }

            // Destroy streamed 2D GPU textures
            textureUploadDriver.tearDown { [bridge] tex in
                bridge.destroy(tex)
            }

            for entity in punctualLightEntities.values {
                bridge.remove(entity, from: scene)
                bridge.destroyLightComponent(on: entity)
                bridge.destroy(entity)
            }
            punctualLightEntities.removeAll()
            appliedPunctualLightSpecs.removeAll()

            for entity in [terrainEntity, waterEntity, weatherEntity] {
                bridge.remove(entity, from: scene)
                bridge.destroyRenderableComponent(on: entity)
                bridge.destroy(entity)
            }
            bridge.remove(sunEntity, from: scene)
            bridge.destroyLightComponent(on: sunEntity)
            bridge.destroy(sunEntity)

            // Destroy material instances in WaterMaterialDriverPolicy.destroyOrder (water then underwater)
            for key in ["water", "underwater"] {
                if let mi = sharedInstances.removeValue(forKey: key) {
                    bridge.destroy(mi)
                }
            }
            for mi in sharedInstances.values {
                bridge.destroy(mi)
            }
            sharedInstances.removeAll()

            for vb in [
                terrainVertexBuffer,
                cubeVertexBuffer,
                waterVertexBuffer,
                weatherVertexBuffer,
            ] {
                bridge.destroy(vb)
            }
            for ib in [
                terrainIndexBuffer,
                cubeIndexBuffer,
                waterIndexBuffer,
                weatherIndexBuffer,
            ] {
                bridge.destroy(ib)
            }
            for sub in standingAvatarSubmeshes {
                bridge.destroy(sub.vertexBuffer)
                bridge.destroy(sub.indexBuffer)
            }
            for sub in flyingAvatarSubmeshes {
                bridge.destroy(sub.vertexBuffer)
                bridge.destroy(sub.indexBuffer)
            }
            for sub in customSelfAvatarSubmeshes {
                bridge.destroy(sub.vertexBuffer)
                bridge.destroy(sub.indexBuffer)
            }
            customSelfAvatarSubmeshes.removeAll()
            bridge.destroy(whiteTexture2D)
            bridge.destroy(whiteCubemap)

            for mat in loadedMaterials.values {
                bridge.destroy(mat)
            }
            loadedMaterials.removeAll()

            bridge.destroyCamera(for: hudCameraEntity)
            bridge.destroy(hudCameraEntity)
            bridge.destroy(hudView)
            bridge.destroy(hudScene)

            bridge.destroyCamera(for: cameraEntity)
            bridge.destroy(cameraEntity)
            bridge.destroy(mainView)
            bridge.destroy(scene)

            _ = bridge.flushAndWait(withTimeoutNs: UInt64(SwapChainLifecycle.surfaceDestroyFlushTimeoutNs))
            swapChainPolicy.destroyAll()
            bridge.destroyEngine()
        }

        override func syncScene(prims: [WorldRenderPrim], wornHuds: [WorldHudRef]) {
            super.syncScene(prims: prims, wornHuds: wornHuds)
            guard !isDestroyed else { return }
            pipeline.syncScenePrims(scenePrims)
            rebuildPrimEntities(from: scenePrims)
            hudEntitiesDirty = true
        }

        override func syncLiveScene(_ snapshot: WorldLiveSceneSnapshot) {
            super.syncLiveScene(snapshot)
            guard !isDestroyed else { return }
            if !snapshot.terrainHeights.isEmpty {
                rebuildTerrainBuffersIfNeeded(
                    heights: snapshot.terrainHeights,
                    waterHeight: snapshot.waterState.waterHeight
                )
            }
            updateWaterHeight(snapshot.waterState.waterHeight)
            pipeline.syncScenePrims(scenePrims)
            rebuildPrimEntities(from: scenePrims)
            hudEntitiesDirty = true
        }

        override func selectHud(localId: Int64?) {
            super.selectHud(localId: localId)
            hudEntitiesDirty = true
        }

        override func setShowAllHuds(_ show: Bool) {
            super.setShowAllHuds(show)
            hudEntitiesDirty = true
        }

        override func setHudSuppressedForSnapshot(_ suppressed: Bool) {
            super.setHudSuppressedForSnapshot(suppressed)
            hudEntitiesDirty = true
        }

        /// Renders a native offscreen 3D frame at the requested custom dimensions via
        /// Filament's offscreen `LPFilamentRenderTarget` + async `readPixels` without
        /// altering the live viewport swapchain or blocking the main thread on readback.
        func captureOffscreenSnapshot(
            request: SnapshotOffscreenCaptureRequest
        ) async -> SnapshotOffscreenFrame? {
            guard !isDestroyed else { return nil }
            let thermalCap = SnapshotPreviewPolicy.maxOffscreenDimension(
                thermalState: ProcessInfo.processInfo.thermalState,
                isLowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled
            )
            let safeCap = min(request.maxAllowedDimension, thermalCap)
            let clamped = SnapshotPreviewPolicy.clampCustomDimensions(
                width: request.width,
                height: request.height,
                maxDimension: safeCap
            )
            let targetWidth = UInt32(clamped.width)
            let targetHeight = UInt32(clamped.height)

            guard let offscreenTarget = bridge.createOffscreenRenderTarget(
                withWidth: targetWidth,
                height: targetHeight
            ), let offscreenView = bridge.createView() else {
                return nil
            }

            let pose = cameraPose
            let previousAspect = max(
                Double(viewportDrawableSize.width) / max(Double(viewportDrawableSize.height), 1.0),
                0.1
            )
            let offscreenAspect = max(Double(clamped.width) / max(Double(clamped.height), 1.0), 0.1)

            // Enforce recording-consent rules for opted-out/muted avatars during the offscreen pass.
            var temporarilyHiddenEntities: [LPFilamentEntity] = []
            for (localId, record) in primEntities where record.isAvatar {
                let isSelf = (selfAvatarLocalId != nil && localId == selfAvatarLocalId)
                let isMuted = request.mutedAvatarLocalIds.contains(localId)
                let consent: Bool? = request.optedOutAvatarLocalIds.contains(localId) ? false : nil
                let decision = SnapshotRecordingConsentEvaluator.avatarRenderDecision(
                    recordingConsent: consent,
                    isSelf: isSelf,
                    isMuted: isMuted
                )
                if decision == .hidden {
                    for sub in record.submeshes {
                        bridge.remove(sub.entity, from: scene)
                        temporarilyHiddenEntities.append(sub.entity)
                    }
                }
            }

            defer {
                for entity in temporarilyHiddenEntities {
                    bridge.add(entity, to: scene)
                }
                bridge.setProjectionFovDegrees(
                    Double(pose.fovDegrees),
                    aspect: previousAspect,
                    near: Double(WorldCameraMath.nearPlaneMeters),
                    far: Double(WorldCameraMath.farPlaneMeters),
                    on: camera
                )
                bridge.setRenderTarget(nil, on: offscreenView)
                bridge.destroy(offscreenView)
                bridge.destroy(offscreenTarget)
            }

            bridge.setScene(scene, on: offscreenView)
            bridge.setCamera(camera, on: offscreenView)
            bridge.setRenderTarget(offscreenTarget, on: offscreenView)
            bridge.setViewportX(0, y: 0, width: targetWidth, height: targetHeight, on: offscreenView)
            bridge.setPostProcessingEnabled(true, on: offscreenView)
            let effectiveShadowDetail = GltfPbrShadowPolicy.effectiveSelectedDetail(appliedGraphicsSettings.shadowDetail)
            bridge.setShadowingEnabled(effectiveShadowDetail > 0 && !currentLowPowerMode(), on: offscreenView)

            bridge.setProjectionFovDegrees(
                Double(pose.fovDegrees),
                aspect: offscreenAspect,
                near: Double(WorldCameraMath.nearPlaneMeters),
                far: Double(WorldCameraMath.farPlaneMeters),
                on: camera
            )
            bridge.look(
                atEye: simd_double3(Double(pose.eye.x), Double(pose.eye.y), Double(pose.eye.z)),
                center: simd_double3(Double(pose.center.x), Double(pose.center.y), Double(pose.center.z)),
                up: simd_double3(Double(pose.up.x), Double(pose.up.y), Double(pose.up.z)),
                on: camera
            )

            bridge.renderStandaloneView(offscreenView)

            if request.includeHuds && hudLayout.hasVisibleHuds && !hudEntities.isEmpty,
               let offscreenHudView = bridge.createView() {
                defer {
                    bridge.setRenderTarget(nil, on: offscreenHudView)
                    bridge.destroy(offscreenHudView)
                }
                let frustum = WorldHudMath.orthoFrustum(aspect: Float(offscreenAspect), layout: hudLayout)
                bridge.setOrthographicProjectionLeft(
                    Double(frustum.left),
                    right: Double(frustum.right),
                    bottom: Double(frustum.bottom),
                    top: Double(frustum.top),
                    near: Double(frustum.near),
                    far: Double(frustum.far),
                    on: hudCamera
                )
                bridge.setScene(hudScene, on: offscreenHudView)
                bridge.setCamera(hudCamera, on: offscreenHudView)
                bridge.setBlendMode(.translucent, on: offscreenHudView)
                bridge.setPostProcessingEnabled(false, on: offscreenHudView)
                bridge.setRenderTarget(offscreenTarget, on: offscreenHudView)
                bridge.setViewportX(0, y: 0, width: targetWidth, height: targetHeight, on: offscreenHudView)
                bridge.renderStandaloneView(offscreenHudView)
            }

            let rgbaData: Data? = await withCheckedContinuation { continuation in
                let started = bridge.readPixels(
                    from: offscreenTarget,
                    width: targetWidth,
                    height: targetHeight
                ) { data in
                    continuation.resume(returning: data)
                }
                if !started {
                    // Completion was already dispatched with nil by the bridge on failure.
                }
            }
            guard let rgbaData else { return nil }
            let frame = SnapshotOffscreenFrame(
                rgbaPixels: rgbaData,
                width: clamped.width,
                height: clamped.height
            )
            return frame.isValid ? frame : nil
        }

        override func setHudSuppressedByRlva(_ suppressed: Bool) {
            guard hudLayout.suppressedByRlva != suppressed else { return }
            super.setHudSuppressedByRlva(suppressed)
            hudEntitiesDirty = true
        }

        override func adjustHudScale(delta: Float) {
            super.adjustHudScale(delta: delta)
            hudEntitiesDirty = true
        }

        override func resetHudLayout() {
            super.resetHudLayout()
            hudEntitiesDirty = true
        }

        override func applyGraphicsSettings(_ snapshot: GraphicsQualitySnapshot) {
            super.applyGraphicsSettings(snapshot)
            guard !isDestroyed else { return }
            let clamped = appliedGraphicsSettings

            pipeline.drawDistanceMeters = clamped.drawDistanceMeters
            let effectiveShadowDetail = GltfPbrShadowPolicy.effectiveSelectedDetail(clamped.shadowDetail)
            pipeline.shadowDetail = effectiveShadowDetail
            pipeline.glowEnabled = clamped.glowOn

            bridge.setShadowingEnabled(effectiveShadowDetail > 0 && !currentLowPowerMode(), on: mainView)
            bridge.setBloomEnabled(
                clamped.glowOn,
                strength: min(0.18, FilamentRenderPolicy.maxFilamentBloomStrength),
                levels: UInt8(FilamentRenderPolicy.safeFilamentBloomLevels),
                highlight: FilamentRenderPolicy.maxBloomHighlightClamp,
                on: mainView
            )
            bridge.setDynamicResolutionEnabled(
                clamped.dynamicResolutionEnabled,
                minScale: 0.70,
                maxScale: 1.0,
                on: mainView
            )

            let ssaoMode: LPFilamentSsaoQuality
            switch clamped.ssaoQuality {
            case .off: ssaoMode = .off
            case .low: ssaoMode = .low
            case .medium: ssaoMode = .medium
            case .high: ssaoMode = .high
            }
            bridge.setAmbientOcclusionQuality(ssaoMode, on: mainView)
            bridge.setScreenSpaceReflectionsEnabled(clamped.ssrEnabled, on: mainView)

            let aaMode: LPFilamentAntiAliasingMode
            switch clamped.antiAliasingMode {
            case .none: aaMode = .none
            case .fxaa: aaMode = .FXAA
            case .taa: aaMode = .TAA
            case .msaa4x: aaMode = .msaa4x
            }
            bridge.setAntiAliasingMode(aaMode, on: mainView)
            applyDepthOfFieldToView()
            applyColorGradingIfNeeded(nowNanos: Int64(CACurrentMediaTime() * 1_000_000_000.0))
        }

        override func onCinematicLookDidChange() {
            super.onCinematicLookDidChange()
            applyDepthOfFieldToView()
            applyColorGradingIfNeeded(nowNanos: Int64(CACurrentMediaTime() * 1_000_000_000.0))
        }

        private func applyDepthOfFieldToView() {
            guard !isDestroyed else { return }
            recomputeEffectiveDepthOfField()
            bridge.setDepthOfFieldEnabled(
                effectiveDepthOfFieldEnabled,
                cocScale: Float(cinematicLook.circleOfConfusion),
                focusDistance: Float(cinematicLook.focusDistanceMeters),
                on: mainView,
                camera: camera
            )
        }

        // MARK: - Frame Loop

        private func startDisplayLink() {
            guard displayLink == nil, !isDestroyed else { return }
            #if os(iOS)
                let link = CADisplayLink(target: displayLinkProxy, selector: #selector(FilamentDisplayLinkProxy.handleDisplayLinkTick(_:)))
                link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
                link.add(to: .main, forMode: .common)
                displayLink = link
            #elseif os(macOS)
                guard let layerView = metalLayerView else { return }
                let link = layerView.displayLink(target: displayLinkProxy, selector: #selector(FilamentDisplayLinkProxy.handleDisplayLinkTick(_:)))
                link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
                link.add(to: .main, forMode: .common)
                displayLink = link
            #endif
        }

        private func stopDisplayLink() {
            displayLink?.invalidate()
            displayLink = nil
        }

        private func currentPbrThermalState() -> PbrMaterialUnifyPolicy.ThermalState {
            switch ProcessInfo.processInfo.thermalState {
            case .nominal: return .nominal
            case .fair: return .fair
            case .serious: return .serious
            case .critical: return .critical
            @unknown default: return .nominal
            }
        }

        private func currentPbrScenePhase() -> PbrMaterialUnifyPolicy.ScenePhase {
            isForegroundActive ? .active : .background
        }

        private func currentThermalHeadroomTier() -> ThermalHeadroomTier {
            if let override = thermalTierOverride {
                return override
            }
            switch ProcessInfo.processInfo.thermalState {
            case .nominal: return .normal
            case .fair: return .preThrottle
            case .serious, .critical: return .throttled
            @unknown default: return .normal
            }
        }

        private func currentLowPowerMode() -> Bool {
            batterySaverOverride ?? ProcessInfo.processInfo.isLowPowerModeEnabled
        }

        private func currentAdaptiveBudgetTier() -> AdaptiveBudgetTier {
            if currentLowPowerMode() || currentThermalHeadroomTier() == .throttled {
                return .conserve
            }
            if currentThermalHeadroomTier() == .preThrottle {
                return .balanced
            }
            return .full
        }

        private func isConserveThermalOrPowerActive() -> Bool {
            !PbrMaterialUnifyPolicy.allowLitBlend(
                lowPowerMode: currentLowPowerMode(),
                thermalState: currentPbrThermalState()
            )
        }

        private func resolveCanonicalPrimMaterial(
            appearance: WorldPrimFaceAppearance
        ) -> (material: LPFilamentMaterial, isUnlit: Bool, isBlend: Bool)? {
            let thermalTier = currentThermalHeadroomTier()
            let budgetTier = currentAdaptiveBudgetTier()
            let blendDecision = LitBlendMaterialPolicy.allowLitBlend(
                lowPowerMode: currentLowPowerMode(),
                conserveTier: budgetTier == .conserve,
                thermalThrottled: thermalTier == .throttled
            )
            let allowLitBlend = blendDecision.allowed && !isConserveThermalOrPowerActive()
            let alpha = Double(appearance.color.w)
            let isBlended = alpha < 0.99
            let resolvedAlpha: LitBlendMaterialPolicy.ResolvedAlphaKind = isBlended ? .blend : .opaque
            let faceShader = LitBlendMaterialPolicy.selectFaceShader(
                resolvedAlpha: resolvedAlpha,
                fullbright: appearance.fullbright,
                glow: 0,
                hud: false,
                allowLitBlend: allowLitBlend
            )
            let litVariant = LitBlendMaterialPolicy.litVariant(
                fullbright: appearance.fullbright,
                blend: isBlended,
                alphaMode: isBlended ? .blend : .opaque,
                colorAlpha: appearance.color.w,
                glow: 0,
                allowLitBlend: allowLitBlend
            )
            let materialName: String
            switch litVariant {
            case .blend:
                materialName = faceShader == .blendLit ? LitBlendMaterialPolicy.FaceShader.blendLit.rawValue : LitBlendMaterialPolicy.FaceShader.unlitBlend.rawValue
            case .masked:
                materialName = LitBlendMaterialPolicy.FaceShader.maskedLit.rawValue
            case .opaque:
                materialName = LitBlendMaterialPolicy.FaceShader.opaqueLit.rawValue
            case .unlit:
                materialName = isBlended ? LitBlendMaterialPolicy.FaceShader.unlitBlend.rawValue : LitBlendMaterialPolicy.FaceShader.unlitOpaque.rawValue
            }
            if let mat = loadedMaterials[materialName] {
                let isUnlit = (materialName == LitBlendMaterialPolicy.FaceShader.unlitOpaque.rawValue
                    || materialName == LitBlendMaterialPolicy.FaceShader.unlitBlend.rawValue)
                return (mat, isUnlit, faceShader.isTransparent)
            }
            if materialName == LitBlendMaterialPolicy.FaceShader.blendLit.rawValue,
               let blendFallback = loadedMaterials[LitBlendMaterialPolicy.FaceShader.unlitBlend.rawValue] {
                return (blendFallback, true, true)
            }
            if let fallback = loadedMaterials[PbrCoreMaterial.primLit.rawValue] ?? loadedMaterials[PbrCoreMaterial.prim.rawValue] {
                return (fallback, loadedMaterials[PbrCoreMaterial.primLit.rawValue] == nil, false)
            }
            return nil
        }

        private func warmUpMaterial(
            _ material: LPFilamentMaterial,
            name: String,
            highPriority: Bool
        ) {
            let lifecyclePlan = PbrMaterialUnifyPolicy.lifecyclePlan(
                phase: currentPbrScenePhase(),
                memoryWarning: false
            )
            guard !isDestroyed, isForegroundActive, lifecyclePlan.mayWarmUp else { return }
            let mask = MaterialVariantWarmupPolicy.variantMask(
                for: name,
                ssrEnabled: appliedGraphicsSettings.ssrEnabled,
                vsmEnabled: GltfPbrShadowPolicy.effectiveSelectedDetail(appliedGraphicsSettings.shadowDetail) > 0
            )
            guard warmedMaterialMasks[name] != mask else { return }
            warmedMaterialMasks[name] = mask
            bridge.compileMaterial(material, variantMask: mask, highPriority: highPriority)
        }

        private func warmUpCoreMaterialsIfForeground() {
            let lifecyclePlan = PbrMaterialUnifyPolicy.lifecyclePlan(
                phase: currentPbrScenePhase(),
                memoryWarning: false
            )
            guard !isDestroyed, isForegroundActive, lifecyclePlan.mayWarmUp else { return }
            for name in StagedMaterialCatalog.coreNames {
                guard let material = loadedMaterials[name] else { continue }
                warmUpMaterial(material, name: name, highPriority: true)
            }
        }

        private func applyColorGradingIfNeeded(nowNanos: Int64) {
            guard !isDestroyed else { return }
            let requestedQuality: ColorGradingLutQuality = (cinematicLook.gradeActive && !currentLowPowerMode())
                ? .ultra
                : .medium
            let requestedKey = ColorGradingBuildKey(
                toneMapperRawValue: cinematicLook.toneMapper.rawValue,
                exposureEv: cinematicLook.exposure,
                contrast: cinematicLook.contrast,
                saturation: cinematicLook.saturation,
                temperature: cinematicLook.temperature,
                tint: 0.0,
                shadowsBalance: 0.0,
                midtonesBalance: 0.0,
                highlightsBalance: 0.0,
                lutQuality: requestedQuality,
                wideColorGamutEnabled: false
            )
            if ColorGradingDirtyKeyPolicy.gradingInputsChanged(applied: appliedColorGradingKey, next: requestedKey),
               appliedColorGradingKey != nil {
                lastGradingInputChangeNanos = nowNanos
            }
            let effectiveQuality = ColorGradingDirtyKeyPolicy.resolveInteractiveLutQuality(
                requested: requestedQuality,
                hasAppliedColorGrading: appliedColorGradingKey != nil,
                nowNanos: nowNanos,
                lastGradingInputChangeNanos: lastGradingInputChangeNanos
            )
            let resolvedKey = ColorGradingBuildKey(
                toneMapperRawValue: requestedKey.toneMapperRawValue,
                exposureEv: requestedKey.exposureEv,
                contrast: requestedKey.contrast,
                saturation: requestedKey.saturation,
                temperature: requestedKey.temperature,
                tint: requestedKey.tint,
                shadowsBalance: requestedKey.shadowsBalance,
                midtonesBalance: requestedKey.midtonesBalance,
                highlightsBalance: requestedKey.highlightsBalance,
                lutQuality: effectiveQuality,
                wideColorGamutEnabled: requestedKey.wideColorGamutEnabled
            )
            guard ColorGradingDirtyKeyPolicy.shouldRebuildGrading(
                applied: appliedColorGradingKey,
                next: resolvedKey
            ) else { return }

            let bridgeToneMapper: LPFilamentToneMapper
            switch cinematicLook.toneMapper {
            case .neutral: bridgeToneMapper = .neutral
            case .aces: bridgeToneMapper = .ACES
            case .filmic: bridgeToneMapper = .filmic
            case .linear: bridgeToneMapper = .linear
            }
            let bridgeQuality: LPFilamentColorGradingQuality
            switch effectiveQuality {
            case .medium: bridgeQuality = .medium
            case .high: bridgeQuality = .high
            case .ultra: bridgeQuality = .ultra
            }
            bridge.configureColorGrading(
                withToneMapper: bridgeToneMapper,
                exposureEv: Float(resolvedKey.exposureEv),
                contrast: Float(resolvedKey.contrast),
                saturation: Float(resolvedKey.saturation),
                temperature: Float(resolvedKey.temperature),
                tint: Float(resolvedKey.tint),
                shadowsBalance: Float(resolvedKey.shadowsBalance),
                midtonesBalance: Float(resolvedKey.midtonesBalance),
                highlightsBalance: Float(resolvedKey.highlightsBalance),
                lutQuality: bridgeQuality,
                gamutMapping: resolvedKey.wideColorGamutEnabled,
                on: mainView
            )
            appliedColorGradingKey = resolvedKey
        }

        private func applyViewFog(pose: WorldCameraPose) {
            guard !isDestroyed else { return }
            let isUnderwater = pose.eye.z < waterState.waterHeight
            let horizonColor = SIMD3<Float>(
                skyConfig.horizonColor.x,
                skyConfig.horizonColor.y,
                skyConfig.horizonColor.z
            )
            let auroraFrame = AuroraAtmosphereFrame(
                godRaysStrength: 0,
                sunScreenU: 0.5,
                sunScreenV: 0.5,
                godRaysColor: skyConfig.sunColor,
                lightIsSun: skyConfig.sunDirection.z >= 0,
                sunAlignment: 0,
                auroraStrength: 0,
                auroraPhase: 0,
                auroraPrimaryColor: SIMD3<Float>(0, 0, 0),
                auroraSecondaryColor: SIMD3<Float>(0, 0, 0),
                fogDensity: max(waterState.fogDensity * 0.04, 0.002),
                fogHeightFalloff: 0,
                fogHorizonColor: horizonColor,
                fogInscatterColor: skyConfig.sunColor,
                fogInscatterPower: 1,
                underwater: isUnderwater,
                bloomEnabled: appliedGraphicsSettings.glowOn,
                bloomStrength: 0.18,
                bloomThreshold: 1.0,
                exposure: Float(cinematicLook.exposure)
            )
            let plan = FilamentRenderPolicy.resolveViewFog(
                auroraFrame: auroraFrame,
                drawDistanceMeters: appliedGraphicsSettings.drawDistanceMeters,
                cameraFar: WorldCameraMath.farPlaneMeters
            )
            guard plan != appliedViewFogPlan else { return }
            appliedViewFogPlan = plan
            bridge.setFogEnabled(
                plan.enabled,
                distance: plan.distance,
                cutOffDistance: plan.cutOffDistance,
                maximumOpacity: plan.maximumOpacity,
                density: plan.density,
                height: plan.height,
                heightFalloff: plan.heightFalloff,
                inScatteringStart: plan.inScatteringStart,
                inScatteringSize: plan.inScatteringSize,
                fogColorFromIbl: plan.fogColorFromIbl,
                color: SIMD3<Float>(plan.colorR, plan.colorG, plan.colorB),
                on: mainView
            )
        }

        private func pumpSculptTextureDecodes() {
            guard !isDestroyed, isForegroundActive,
                  let supply = meshSupply,
                  let fetcher = textureFetchSource else { return }
            for prim in scenePrims where prim.sculptKind == .other {
                guard let assetId = prim.sculptAssetId,
                      supply.peek(assetId: assetId) == nil,
                      !supply.hasFailed(assetId: assetId) else {
                    continue
                }
                if let cachedTex = fetcher.peek(id: assetId) {
                    if supply.supplySculptTexture(
                        assetId: assetId,
                        textureData: cachedTex,
                        sculptType: prim.sculptType
                    ) {
                        sculptRebuildNeeded = true
                    }
                    continue
                }
                if supply.request(assetId: assetId) {
                    let sculptType = prim.sculptType
                    fetcher.observeFullAsync(
                        id: assetId,
                        targetMaxDimension: 128,
                        highPriority: true,
                        onReady: { [weak self] data in
                            DispatchQueue.main.async {
                                guard let self, !self.isDestroyed,
                                      let supply = self.meshSupply else { return }
                                if supply.supplySculptTexture(
                                    assetId: assetId,
                                    textureData: data,
                                    sculptType: sculptType
                                ) {
                                    self.sculptRebuildNeeded = true
                                }
                            }
                        },
                        onFailed: { [weak self] in
                            DispatchQueue.main.async {
                                self?.meshSupply?.noteFailed(assetId: assetId)
                            }
                        }
                    )
                }
            }
        }

        private func updateFlexiblePrims(pose: WorldCameraPose) {
            guard !isDestroyed else { return }
            let stepDivisor = FlexiblePrimUpdatePolicy.resolveStepDivisor(
                tier: currentAdaptiveBudgetTier(),
                batterySaverEnabled: currentLowPowerMode(),
                thermalTier: currentThermalHeadroomTier()
            )
            let cameraPos = CameraVec3(x: pose.eye.x, y: pose.eye.y, z: pose.eye.z)
            for prim in scenePrims {
                guard let flex = prim.flexibleParams,
                      let record = primEntities[prim.localId],
                      !record.isAvatar else {
                    continue
                }
                let worldCenter = CameraVec3(x: prim.position.x, y: prim.position.y, z: prim.position.z)
                let halfExtents = CameraVec3(
                    x: abs(prim.scale.x) * 0.5,
                    y: abs(prim.scale.y) * 0.5,
                    z: abs(prim.scale.z) * 0.5
                )
                let scaleVec = CameraVec3(x: prim.scale.x, y: prim.scale.y, z: prim.scale.z)
                guard FlexiblePrimUpdatePolicy.shouldUpdateFlexiPrim(
                    localId: prim.localId,
                    worldCenterPos: worldCenter,
                    worldHalfExtents: halfExtents,
                    scale: scaleVec,
                    flex: flex,
                    cameraPos: cameraPos,
                    frustumCuller: nil,
                    frameIndex: frameIndex,
                    stepDivisor: stepDivisor
                ) else {
                    continue
                }
                let baseMesh: PrimMesh
                if let assetId = prim.sculptAssetId,
                   let cached = meshSupply?.peek(assetId: assetId) {
                    baseMesh = cached
                } else {
                    baseMesh = PrimVolume.build(params: prim.primParams)
                }
                let deformedFaces = baseMesh.faces.map { face in
                    flex.deformFace(face, timeSeconds: flexibleElapsedSeconds)
                }
                let builtSubmeshes = WorldPrimGeometryBuilder.submeshes(from: PrimMesh(faces: deformedFaces))
                for built in builtSubmeshes {
                    guard let subRecord = record.submeshes.first(where: { $0.faceIndex == built.faceIndex }),
                          let vb = subRecord.vertexBuffer,
                          Int(vb.vertexCount) == built.vertices.count,
                          !built.vertices.isEmpty else {
                        continue
                    }
                    flexiScratchBuffers.ensureCapacity(vertexCount: built.vertices.count)
                    let (bMin, bMax) = Self.computeBounds(for: built.vertices)
                    flexiScratchBuffers.boundsMinMax[0] = bMin.x
                    flexiScratchBuffers.boundsMinMax[1] = bMin.y
                    flexiScratchBuffers.boundsMinMax[2] = bMin.z
                    flexiScratchBuffers.boundsMinMax[3] = bMax.x
                    flexiScratchBuffers.boundsMinMax[4] = bMax.y
                    flexiScratchBuffers.boundsMinMax[5] = bMax.z
                    var bytes = Data()
                    bytes.reserveCapacity(built.vertices.count * 36)
                    for v in built.vertices {
                        Self.appendFloat3(&bytes, v.position)
                        let q = Self.tangentQuat(fromNormal: v.normal)
                        Self.appendFloat4(&bytes, SIMD4<Float>(q.imag.x, q.imag.y, q.imag.z, q.real))
                        Self.appendFloat2(&bytes, v.uv)
                    }
                    bridge.updateRigidVertexBuffer(vb, with: bytes)
                    bridge.setAxisAlignedBoundingBoxMin(bMin, max: bMax, on: subRecord.entity)
                }
            }
        }

        /// Deferred optional-material staging (cycle 644): after
        /// the first rendered frame, each display-link tick
        /// stages at most `FrameCompileBudget.defaultFrameBudget`
        /// (2) optionals in catalog order, between frames on the
        /// main thread — the only thread that touches the
        /// Filament bridge. Enforces `PbrMaterialUnifyPolicy`:
        /// pauses warmup when `scenePhase` leaves `.active` and
        /// skips retired `*_skinned` bundles so static and
        /// GPU-skinned faces share the canonical core materials.
        private func pumpOptionalMaterialStaging() {
            let lifecyclePlan = PbrMaterialUnifyPolicy.lifecyclePlan(
                phase: currentPbrScenePhase(),
                memoryWarning: false
            )
            guard lifecyclePlan.mayWarmUp,
                  !optionalStagingQueue.isComplete,
                  OptionalMaterialStagingQueue.shouldStage(
                      hasRenderedFirstFrame: hasRenderedFirstFrame,
                      isForegroundActive: isForegroundActive,
                      isDestroyed: isDestroyed
                  ) else { return }
            let rawBatch = optionalStagingQueue.nextBatch()
            let batch = rawBatch.filter { name in
                !PbrMaterialUnifyPolicy.retiredMaterialNames.contains(name)
            }
            guard !batch.isEmpty else { return }
            let bundle = materialBundle
            let summary = StagedOptionalMaterialRunner.runSynchronously(
                names: batch,
                prepare: { name in
                    try FilamentMaterialCatalog.loadPrecompiledBundle(
                        name: name, from: bundle
                    )
                },
                attach: { name, pkg in
                    let createdMaterial = try self.bridge.createMaterial(
                        withPackageData: pkg.data
                    )
                    self.loadedMaterials[name] = createdMaterial
                    if let createdMaterial {
                        self.warmUpMaterial(createdMaterial, name: name, highPriority: false)
                    }
                    return true
                }
            )
            optionalMaterialFailures.append(
                contentsOf: summary.failures
            )
            if summary.attached.contains("weather_precip") {
                installWeatherMaterialIfNeeded()
            }
        }

        override func onSelfAvatarRigDidChange() {
            customSelfAvatarDirty = true
        }

        private func syncCustomSelfAvatarBuffersIfNeeded() {
            guard !isDestroyed else { return }
            let needsRebuild = customSelfAvatarDirty
                || (hasCustomSelfAvatarRig && customSelfAvatarIsFlying != isFlying)
            guard needsRebuild else { return }
            customSelfAvatarDirty = false

            let oldSubmeshes = customSelfAvatarSubmeshes

            if hasCustomSelfAvatarRig {
                let builtSubmeshes = buildSelfAvatarSubmeshes(isFlying: isFlying)
                var uploaded: [FilamentSubmeshBuffers] = []
                uploaded.reserveCapacity(builtSubmeshes.count)
                for sub in builtSubmeshes {
                    guard let newVB = Self.uploadSkinnedVertices(sub.vertices, bridge: bridge),
                          let newIB = Self.uploadIndices(sub.indices, bridge: bridge) else {
                        continue
                    }
                    let (bMin, bMax) = Self.computeBounds(for: sub.vertices)
                    uploaded.append(FilamentSubmeshBuffers(
                        faceIndex: sub.faceIndex,
                        vertexBuffer: newVB,
                        indexBuffer: newIB,
                        boundsMin: bMin,
                        boundsMax: bMax,
                        isFallbackCube: false
                    ))
                }
                if !uploaded.isEmpty {
                    customSelfAvatarSubmeshes = uploaded
                    customSelfAvatarRigRevision = selfAvatarRigRevision
                    customSelfAvatarIsFlying = isFlying
                }
            } else {
                customSelfAvatarSubmeshes.removeAll()
                customSelfAvatarRigRevision = 0
                customSelfAvatarIsFlying = false
            }

            rebuildPrimEntities(from: scenePrims)

            let activeVertexIds = Set(customSelfAvatarSubmeshes.map { ObjectIdentifier($0.vertexBuffer) })
            let activeIndexIds = Set(customSelfAvatarSubmeshes.map { ObjectIdentifier($0.indexBuffer) })
            for sub in oldSubmeshes {
                if !activeVertexIds.contains(ObjectIdentifier(sub.vertexBuffer)) {
                    bridge.destroy(sub.vertexBuffer)
                }
                if !activeIndexIds.contains(ObjectIdentifier(sub.indexBuffer)) {
                    bridge.destroy(sub.indexBuffer)
                }
            }
        }

        func handleDisplayLinkTick(_ link: CADisplayLink) {
            guard SwapChainFrameGate.shouldRunFrame(started: isRunning && isForegroundActive, destroyed: isDestroyed) else {
                return
            }
            if swapChainPolicy.hasPendingDestroy {
                _ = swapChainPolicy.drainPending()
            }
            guard let activeSwapChain = swapChainPolicy.windowSwapChain else {
                return
            }

            let nowNs = Int64(link.timestamp * 1_000_000_000.0)
            let dt = SwapChainFrameGate.windowFrameDt(lastFrameNs: lastFrameTimestampNs, frameNs: nowNs)
            lastFrameTimestampNs = nowNs
            flexibleElapsedSeconds += max(dt, 0)
            frameIndex &+= 1

            // Pump bounded streamed 2D texture uploads on the main/Filament thread
            pumpAndUploadTextures()

            // Pump sculpt-map texture decoding into WaterPrimMeshSupply
            pumpSculptTextureDecodes()
            if sculptRebuildNeeded {
                sculptRebuildNeeded = false
                rebuildPrimEntities(from: scenePrims)
            }

            // Stage deferred optional materials between frames
            // (never inside beginFrame/endFrame), at most the
            // per-frame budget per tick after first frame.
            pumpOptionalMaterialStaging()

            // Promote settled interactive color-grading LUT quality (HIGH -> ULTRA after 200 ms)
            applyColorGradingIfNeeded(nowNanos: nowNs)

            // Refresh local self-avatar preview/poser buffers between frames
            syncCustomSelfAvatarBuffersIfNeeded()

            // Rebuild orthographic HUD overlay entities on the main thread when dirty
            if hudEntitiesDirty {
                hudEntitiesDirty = false
                rebuildHudEntities()
            }

            // beginFrame gating: update and render only inside a successful beginFrame.
            guard bridge.beginFrame(with: activeSwapChain) else {
                return
            }
            defer {
                bridge.endFrame()
            }

            // Advance avatar locomotion
            if let locomotion = locomotionProvider?() {
                updateMovementStep(locomotion: locomotion, dt: dt)
            }

            // Update Filament camera projection & lookAt
            let pose = cameraPose
            let proj = FilamentHandleLifecyclePolicy.resizeProjection(
                currentFovDegrees: Double(pose.fovDegrees),
                lastAppliedFovDegrees: lastAppliedFovDegrees,
                drawableWidth: Int(viewportDrawableSize.width),
                drawableHeight: Int(viewportDrawableSize.height)
            )
            let aspect = proj.aspect
            bridge.setProjectionFovDegrees(
                proj.fovDegrees,
                aspect: aspect,
                near: Double(WorldCameraMath.nearPlaneMeters),
                far: Double(WorldCameraMath.farPlaneMeters),
                on: camera
            )
            lastAppliedFovDegrees = FilamentHandleLifecyclePolicy.lastAppliedFovAfterResize(
                appliedFovDegrees: proj.fovDegrees,
                applySucceeded: true,
                previousLastAppliedFovDegrees: lastAppliedFovDegrees
            )

            // Evaluate ScaledSceneMetalTargetPolicy for thermal/GPU-governed draw distance & scale
            let thermalPressure = currentScaledThermalPressure()
            let effectiveDrawDistance = scaledSceneCoordinator.effectiveDrawDistanceMeters(
                userMeters: appliedGraphicsSettings.drawDistanceMeters,
                thermal: thermalPressure,
                gpuOverloaded: false
            )
            pipeline.drawDistanceMeters = effectiveDrawDistance
            _ = scaledSceneCoordinator.updateFrame(
                nativeWidth: proj.drawableWidth,
                nativeHeight: proj.drawableHeight,
                maxDimension: 4096,
                dynamicResolutionEnabled: true,
                thermal: thermalPressure,
                gpuOverloaded: false,
                emaFrameTimeMs: Float(dt * 1000.0),
                targetFrameTimeMs: 16.67,
                nowNanos: lastFrameTimestampNs,
                sceneActive: isForegroundActive
            )
            bridge.look(
                atEye: simd_double3(Double(pose.eye.x), Double(pose.eye.y), Double(pose.eye.z)),
                center: simd_double3(Double(pose.center.x), Double(pose.center.y), Double(pose.center.z)),
                up: simd_double3(Double(pose.up.x), Double(pose.up.y), Double(pose.up.z)),
                on: camera
            )

            // Step per-avatar poses and CPU-reskin rigged meshes within 48m when poseRevision changes
            stepAvatarPoses(dt: Float(dt), cameraPosition: pose.eye)
            reskinActiveRiggedEntitiesIfNeeded(cameraPosition: pose.eye)

            // Update culled/staggered flexible prims using FlexiScratchBuffers
            updateFlexiblePrims(pose: pose)

            // Apply Z-up-safe atmospheric view fog
            applyViewFog(pose: pose)

            let mergedLights = effectivePunctualLights(worldLights: punctualLights)

            // Execute the 9-module frame pipeline coordinator
            let step = pipeline.stepFrame(
                dt: dt,
                sceneIsActive: isForegroundActive,
                cameraPose: pose,
                skyConfig: skyConfig,
                punctualLights: mergedLights,
                reflectionsEngine: reflectionsEngine,
                reflectionsFormatSupported: bridge.isR11G11B10FCubemapSupported(),
                hasWaterRenderableInstance: true,
                isMouselook: cameraState.mode == .mouselook,
                viewportAspect: Float(aspect)
            )

            // Apply skybox + IBL if ReflectionsManager rebuilt the cubemap
            if step.reflectionsRebuilt {
                let skybox = pipeline.reflectionsManager.skybox as? LPFilamentSkybox
                let transition = FilamentHandleLifecyclePolicy.skyboxTransition(
                    buildSucceeded: skybox != nil,
                    overridesWorldSky: false
                )
                if transition.contains(.repointSceneToNewSkybox),
                   FilamentHandleLifecyclePolicy.shouldAttachToScene(overridesWorldSky: false),
                   let skybox {
                    bridge.setSkybox(skybox, on: scene)
                }
                rebuildIndirectLight(reflections: pipeline.reflectionsManager.reflections as? LPFilamentTexture)
                pipeline.reflectionsManager.destroyRetired(engine: reflectionsEngine)
            }

            // Apply water driver swap + env/refraction binds + underwater uniforms
            applyWaterDriver(step: step, pose: pose)

            // Apply MeshSkinner joint palettes to visible skinned avatars
            for (localId, palette) in step.avatarJointPalettes {
                if let record = primEntities[localId], record.isAvatar {
                    let flat = palette.flatMap { $0 }
                    flat.withUnsafeBufferPointer { ptr in
                        if let base = ptr.baseAddress {
                            for sub in record.submeshes where sub.isSkinned {
                                bridge.setBonesWithColumnMajorMatrices(base, count: UInt(palette.count), on: sub.entity)
                            }
                        }
                    }
                }
            }

            // Apply sun CSM & SpotShadow punctual lights
            applyLighting(step: step)

            // Apply WeatherPrecipMaterial uniforms
            applyWeatherUniforms(step: step)

            // Render half-res RefractionPass BEFORE the main View
            pipeline.refractionPass?.render()

            // Render main View
            bridge.renderView(mainView)

            // Render translucent orthographic HUD View immediately after main View
            if hudLayout.hasVisibleHuds && !hudEntities.isEmpty {
                let frustum = WorldHudMath.orthoFrustum(aspect: Float(aspect), layout: hudLayout)
                bridge.setOrthographicProjectionLeft(
                    Double(frustum.left),
                    right: Double(frustum.right),
                    bottom: Double(frustum.bottom),
                    top: Double(frustum.top),
                    near: Double(frustum.near),
                    far: Double(frustum.far),
                    on: hudCamera
                )
                bridge.renderView(hudView)
            }
            hasRenderedFirstFrame = true

            // Update live SceneDiagnosticsSnapshot fields & FPS telemetry
            updateFpsAndDiagnostics(now: link.timestamp, step: step)
        }

        // MARK: - Scene Setup & Dynamic Terrain / Water / Prim / Texture Pipeline

        private func setupSharedSceneEntities() {
            // Terrain (terrain.filamat)
            if let terrainMat = loadedMaterials["terrain"],
               let terrainMi = bridge.createMaterialInstance(from: terrainMat, name: "region_terrain") {
                sharedInstances["terrain"] = terrainMi
                configureTerrainMaterialInstance(terrainMi)
                bridge.buildRenderable(
                    on: terrainEntity,
                    vertexBuffer: terrainVertexBuffer,
                    indexBuffer: terrainIndexBuffer,
                    materialInstance: terrainMi,
                    boundsMin: SIMD3<Float>(0, 0, 0),
                    boundsMax: SIMD3<Float>(256, 256, 64),
                    layerMaskSelect: UInt8(WaterRenderLayers.defaultLayerMask),
                    layerMaskValues: UInt8(WaterRenderLayers.defaultLayerMask),
                    culling: true,
                    castShadows: true,
                    receiveShadows: true,
                    boneCount: 0
                )
                bridge.add(terrainEntity, to: scene)
            }

            // Region Water (water.filamat + underwater.filamat on water layer bit 1)
            if let waterMat = loadedMaterials["water"],
               let waterMi = bridge.createMaterialInstance(from: waterMat, name: "region_water"),
               let underwaterMat = loadedMaterials["underwater"],
               let underwaterMi = bridge.createMaterialInstance(from: underwaterMat, name: "region_underwater") {
                sharedInstances["water"] = waterMi
                sharedInstances["underwater"] = underwaterMi

                bridge.setFloat(0.06, forParameter: "uNormalScale", on: waterMi)
                bridge.setFloat(1.0, forParameter: "uSunUp", on: waterMi)
                bridge.setFloat(0.0, forParameter: "uUseNormalMap", on: waterMi)
                bridge.setFloat(0.0, forParameter: "uUseEnvironmentMap", on: waterMi)
                bridge.setFloat(0.0, forParameter: "uUseRefraction", on: waterMi)
                bridge.setFloat(1.0, forParameter: "uRefractionDepth", on: waterMi)
                bridge.setFloat(1.0, forParameter: "uDynamicWaves", on: waterMi)
                bridge.setTexture(whiteTexture2D, samplerMode: .repeatLinear, forParameter: "uNormalMap", on: waterMi)
                bridge.setTexture(whiteTexture2D, samplerMode: .repeatLinear, forParameter: "uNormalMap2", on: waterMi)
                bridge.setTexture(whiteCubemap, samplerMode: .repeatLinear, forParameter: "uEnvironmentMap", on: waterMi)
                bridge.setTexture(
                    whiteTexture2D,
                    samplerMode: .clampLinear,
                    forParameter: RefractionMapSampler.uniformName,
                    on: waterMi
                )
                bridge.setFloat3(SIMD3<Float>(0, 0, 1), forParameter: "uLightDir", on: underwaterMi)
                bridge.setFloat(0.0, forParameter: "uVolumetric", on: underwaterMi)

                bridge.buildRenderable(
                    on: waterEntity,
                    vertexBuffer: waterVertexBuffer,
                    indexBuffer: waterIndexBuffer,
                    materialInstance: waterMi,
                    boundsMin: SIMD3<Float>(0, 0, -1),
                    boundsMax: SIMD3<Float>(256, 256, 1),
                    layerMaskSelect: UInt8(WaterRenderLayers.waterLayerSelect),
                    layerMaskValues: UInt8(WaterRenderLayers.waterLayerValues),
                    culling: false,
                    castShadows: false,
                    receiveShadows: false,
                    boneCount: 0
                )
                updateWaterHeight(waterState.waterHeight)
                bridge.add(waterEntity, to: scene)
            }

            // Weather precipitation volume: installed when the
            // optional weather_precip material attaches (cycle
            // 644 — normally from the staging pump, not init).
            installWeatherMaterialIfNeeded()

            // Sun light with 4-split CSM
            bridge.buildSunLight(
                on: sunEntity,
                direction: -skyConfig.sunDirection,
                color: skyConfig.sunColor,
                intensity: skyConfig.sunIntensityLux,
                castShadows: true,
                shadowMapSize: 2048,
                shadowCascades: UInt8(sunCascades),
                split0: 0.125,
                split1: 0.25,
                split2: 0.50
            )
            bridge.add(sunEntity, to: scene)
        }

        /// Install the weather precipitation volume once the
        /// optional weather_precip material has attached; a
        /// no-op before attach or after install (cycle 644).
        private func installWeatherMaterialIfNeeded() {
            guard sharedInstances["weather_precip"] == nil,
                  let weatherMat = loadedMaterials["weather_precip"],
                  let weatherMi = bridge.createMaterialInstance(
                      from: weatherMat, name: "weather_precip"
                  ) else { return }
            sharedInstances["weather_precip"] = weatherMi
            bridge.buildRenderable(
                on: weatherEntity,
                vertexBuffer: weatherVertexBuffer,
                indexBuffer: weatherIndexBuffer,
                materialInstance: weatherMi,
                boundsMin: SIMD3<Float>(-256, -256, -64),
                boundsMax: SIMD3<Float>(512, 512, 512),
                layerMaskSelect: UInt8(WaterRenderLayers.defaultLayerMask),
                layerMaskValues: UInt8(WaterRenderLayers.defaultLayerMask),
                culling: false,
                castShadows: false,
                receiveShadows: false,
                boneCount: 0
            )
            bridge.add(weatherEntity, to: scene)
        }

        private func configureTerrainMaterialInstance(_ terrainMi: LPFilamentMaterialInstance) {
            bridge.setTexture(whiteTexture2D, samplerMode: .clampLinear, forParameter: "uComposition", on: terrainMi)
            bridge.setTexture(whiteTexture2D, samplerMode: .repeatLinear, forParameter: "uDetail0", on: terrainMi)
            bridge.setTexture(whiteTexture2D, samplerMode: .repeatLinear, forParameter: "uDetail1", on: terrainMi)
            bridge.setTexture(whiteTexture2D, samplerMode: .repeatLinear, forParameter: "uDetail2", on: terrainMi)
            bridge.setTexture(whiteTexture2D, samplerMode: .repeatLinear, forParameter: "uDetail3", on: terrainMi)
            bridge.setFloat4(SIMD4<Float>(0, 0, 0, 0), forParameter: "uDetailUse", on: terrainMi)
            bridge.setFloat3(SIMD3<Float>(0.76, 0.70, 0.52), forParameter: "uFallback0", on: terrainMi)
            bridge.setFloat3(SIMD3<Float>(0.34, 0.52, 0.26), forParameter: "uFallback1", on: terrainMi)
            bridge.setFloat3(SIMD3<Float>(0.46, 0.44, 0.40), forParameter: "uFallback2", on: terrainMi)
            bridge.setFloat3(SIMD3<Float>(0.84, 0.86, 0.88), forParameter: "uFallback3", on: terrainMi)
            bridge.setFloat3(skyConfig.sunDirection * 500.0 + SIMD3<Float>(128, 128, 128), forParameter: "uLightPos", on: terrainMi)
            bridge.setFloat3(skyConfig.sunColor, forParameter: "uLightColor", on: terrainMi)
            bridge.setFloat3(SIMD3<Float>(0.35, 0.38, 0.44), forParameter: "uAmbientColor", on: terrainMi)
            bridge.setFloat(16.0, forParameter: "uTileScale", on: terrainMi)
            applyTerrainProjectorShadowPlan(on: terrainMi, isRegistration: true)
        }

        private func applyTerrainProjectorShadowPlan(
            on terrainMi: LPFilamentMaterialInstance,
            isRegistration: Bool,
            shadowTexture: LPFilamentTexture? = nil,
            lightSpaceMatrix: [Float]? = nil
        ) {
            guard let terrainMat = loadedMaterials["terrain"] else { return }
            let declared = Set(
                TerrainProjectorShadowPolicy.allParameters.filter { terrainMat.hasParameter($0) }
            )
            let plan: TerrainProjectorShadowPolicy.Plan
            if isRegistration {
                plan = TerrainProjectorShadowPolicy.registrationPlan(declaredParameters: declared)
            } else {
                let thermalState = currentPbrThermalState()
                let thermalSeriousOrWorse = (thermalState == .serious || thermalState == .critical)
                plan = TerrainProjectorShadowPolicy.plan(
                    TerrainProjectorShadowPolicy.Inputs(
                        declaredParameters: declared,
                        shadowTextureAvailable: shadowTexture != nil,
                        lightSpaceMatrix: lightSpaceMatrix,
                        sceneActive: isForegroundActive,
                        lowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled,
                        thermalSeriousOrWorse: thermalSeriousOrWorse
                    )
                )
            }
            for binding in plan.bindings {
                switch binding {
                case .float(let name, let value):
                    bridge.setFloat(value, forParameter: name, on: terrainMi)
                case .matrix(let name, let values):
                    guard values.count == 16 else { continue }
                    let mat = simd_float4x4(
                        SIMD4<Float>(values[0], values[1], values[2], values[3]),
                        SIMD4<Float>(values[4], values[5], values[6], values[7]),
                        SIMD4<Float>(values[8], values[9], values[10], values[11]),
                        SIMD4<Float>(values[12], values[13], values[14], values[15])
                    )
                    bridge.setMat4(mat, forParameter: name, on: terrainMi)
                case .texture(let name, let role):
                    let tex = (role == .shadowMap ? shadowTexture : nil) ?? whiteTexture2D
                    bridge.setTexture(tex, samplerMode: .clampLinear, forParameter: name, on: terrainMi)
                }
            }
        }

        private func updateWaterHeight(_ waterHeight: Float) {
            pipeline.waterHeightMeters = waterHeight
            var mat = matrix_identity_float4x4
            mat.columns.3 = SIMD4<Float>(0, 0, waterHeight, 1.0)
            bridge.setTransformMatrix(mat, on: waterEntity)
        }

        private func rebuildTerrainBuffersIfNeeded(heights: [Float], waterHeight: Float) {
            terrainFingerprint.rebuildIfNeeded(
                heights: heights,
                waterHeight: waterHeight,
                maxCellsPerSide: 64
            ) { mesh in
                guard let newVB = Self.uploadRigidVertices(mesh.vertices, bridge: bridge),
                      let newIB = Self.uploadIndices(mesh.indices, bridge: bridge),
                      let terrainMi = sharedInstances["terrain"] else {
                    return false
                }

                let (bMin, bMax) = Self.computeBounds(for: mesh.vertices)
                bridge.remove(terrainEntity, from: scene)
                bridge.destroyRenderableComponent(on: terrainEntity)
                bridge.destroy(terrainVertexBuffer)
                bridge.destroy(terrainIndexBuffer)

                terrainVertexBuffer = newVB
                projectorShadowMotionTracker.markUnenumeratedSceneMotion()
                terrainIndexBuffer = newIB

                bridge.buildRenderable(
                    on: terrainEntity,
                    vertexBuffer: terrainVertexBuffer,
                    indexBuffer: terrainIndexBuffer,
                    materialInstance: terrainMi,
                    boundsMin: bMin,
                    boundsMax: bMax,
                    layerMaskSelect: UInt8(WaterRenderLayers.defaultLayerMask),
                    layerMaskValues: UInt8(WaterRenderLayers.defaultLayerMask),
                    culling: true,
                    castShadows: true,
                    receiveShadows: true,
                    boneCount: 0
                )
                bridge.add(terrainEntity, to: scene)
                return true
            }
        }

        private func retainSubmeshes(for prim: WorldRenderPrim) -> (key: PrimGeometryCacheKey, submeshes: [FilamentSubmeshBuffers]) {
            primMeshCache.retainOrBuild(
                for: prim,
                meshSupply: meshSupply,
                timeSeconds: flexibleElapsedSeconds,
                makeSubmesh: { sub in
                    guard let vb = Self.uploadRigidVertices(sub.vertices, bridge: bridge),
                          let ib = Self.uploadIndices(sub.indices, bridge: bridge) else {
                        return nil
                    }
                    let (bMin, bMax) = Self.computeBounds(for: sub.vertices)
                    return FilamentSubmeshBuffers(
                        faceIndex: sub.faceIndex,
                        vertexBuffer: vb,
                        indexBuffer: ib,
                        boundsMin: bMin,
                        boundsMax: bMax,
                        isFallbackCube: false
                    )
                },
                makeFallback: {
                    FilamentSubmeshBuffers(
                        faceIndex: 0,
                        vertexBuffer: cubeVertexBuffer,
                        indexBuffer: cubeIndexBuffer,
                        boundsMin: SIMD3<Float>(-0.5, -0.5, -0.5),
                        boundsMax: SIMD3<Float>(0.5, 0.5, 0.5),
                        isFallbackCube: true
                    )
                },
                onEvict: { [bridge] sub in
                    guard !sub.isFallbackCube else { return }
                    bridge.destroy(sub.vertexBuffer)
                    bridge.destroy(sub.indexBuffer)
                }
            )
        }

        private func releaseCachedMesh(for key: PrimGeometryCacheKey?) {
            primMeshCache.release(key: key)
        }

        private func destroyPrimEntityRecord(_ record: FilamentPrimEntityRecord) {
            for sub in record.submeshes {
                bridge.remove(sub.entity, from: scene)
                bridge.destroyRenderableComponent(on: sub.entity)
                bridge.destroy(sub.entity)
                bridge.destroy(sub.materialInstance)
            }
            for vb in record.ownedVertexBuffers {
                bridge.destroy(vb)
            }
            for ib in record.ownedIndexBuffers {
                bridge.destroy(ib)
            }
            releaseCachedMesh(for: record.meshKey)
        }

        private func destroyHudEntityRecord(_ record: FilamentPrimEntityRecord) {
            for sub in record.submeshes {
                bridge.remove(sub.entity, from: hudScene)
                bridge.destroyRenderableComponent(on: sub.entity)
                bridge.destroy(sub.entity)
                bridge.destroy(sub.materialInstance)
            }
            for vb in record.ownedVertexBuffers {
                bridge.destroy(vb)
            }
            for ib in record.ownedIndexBuffers {
                bridge.destroy(ib)
            }
            releaseCachedMesh(for: record.meshKey)
        }

        private func rebuildHudEntities() {
            guard !isDestroyed else { return }
            let visiblePrims = WorldHudMath.visibleHudPrims(hudPrims: hudPrims, layout: hudLayout)
            let incomingIds = Set(visiblePrims.map(\.localId))

            for (existingId, record) in hudEntities where !incomingIds.contains(existingId) {
                destroyHudEntityRecord(record)
                hudEntities.removeValue(forKey: existingId)
            }

            guard !visiblePrims.isEmpty else { return }
            let aspect = Float(max(viewportDrawableSize.width, 1.0) / max(viewportDrawableSize.height, 1.0))

            for prim in visiblePrims {
                let rev = prim.sculptAssetId.flatMap { meshSupply?.revision(for: $0) } ?? 0
                let desiredKey = PrimGeometryCacheKey(prim: prim, sculptRevision: rev)
                let mat4 = WorldHudMath.hudPrimModelMatrix(prim: prim, aspect: aspect)

                if var existing = hudEntities[prim.localId],
                   existing.meshKey == desiredKey {
                    for idx in existing.submeshes.indices {
                        let faceIdx = existing.submeshes[idx].faceIndex
                        let appearance = prim.appearance(forFace: faceIdx)
                        let tex = resolveGpuTexture(
                            id: appearance.textureId,
                            priorityTier: TexturePriorityTier.otherAvatarOrHud,
                            distanceSq: 0
                        )
                        existing.submeshes[idx].textureId = appearance.textureId
                        existing.submeshes[idx].boundTextureId = tex != nil ? appearance.textureId : nil
                        bridge.setTransformMatrix(mat4, on: existing.submeshes[idx].entity)
                        applyHudMaterialParameters(
                            on: existing.submeshes[idx].materialInstance,
                            appearance: appearance,
                            texture: tex
                        )
                    }
                    hudEntities[prim.localId] = existing
                    continue
                }

                if let old = hudEntities.removeValue(forKey: prim.localId) {
                    destroyHudEntityRecord(old)
                }

                let (meshKey, submeshes) = retainSubmeshes(for: prim)
                var subRecords: [FilamentPrimSubmeshRecord] = []
                subRecords.reserveCapacity(submeshes.count)

                for sub in submeshes {
                    let appearance = prim.appearance(forFace: sub.faceIndex)
                    if appearance.color.w <= 0.01 || appearance.textureId == AvatarTextureSlots.imgInvisible {
                        continue
                    }
                    guard let mat = loadedMaterials["prim_blend"] ?? loadedMaterials["prim"],
                          let mi = bridge.createMaterialInstance(from: mat, name: "hud_\(prim.localId)_f\(sub.faceIndex)") else {
                        continue
                    }
                    let tex = resolveGpuTexture(
                        id: appearance.textureId,
                        priorityTier: TexturePriorityTier.otherAvatarOrHud,
                        distanceSq: 0
                    )
                    applyHudMaterialParameters(on: mi, appearance: appearance, texture: tex)

                    let entity = bridge.createEntity()
                    bridge.buildRenderable(
                        on: entity,
                        vertexBuffer: sub.vertexBuffer,
                        indexBuffer: sub.indexBuffer,
                        materialInstance: mi,
                        boundsMin: sub.boundsMin,
                        boundsMax: sub.boundsMax,
                        layerMaskSelect: UInt8(WaterRenderLayers.defaultLayerMask),
                        layerMaskValues: UInt8(WaterRenderLayers.defaultLayerMask),
                        culling: false,
                        castShadows: false,
                        receiveShadows: false,
                        boneCount: 0
                    )
                    bridge.setTransformMatrix(mat4, on: entity)
                    bridge.add(entity, to: hudScene)

                    subRecords.append(FilamentPrimSubmeshRecord(
                        entity: entity,
                        materialInstance: mi,
                        faceIndex: sub.faceIndex,
                        isSkinned: false,
                        isUnlit: true,
                        textureId: appearance.textureId,
                        boundTextureId: tex != nil ? appearance.textureId : nil
                    ))
                }

                hudEntities[prim.localId] = FilamentPrimEntityRecord(
                    isAvatar: false,
                    isFlyingRig: false,
                    isCpuSkinned: false,
                    appliedPoseRevision: 0,
                    meshKey: meshKey,
                    submeshes: subRecords,
                    ownedVertexBuffers: [],
                    ownedIndexBuffers: []
                )
            }
        }

        private func applyHudMaterialParameters(
            on mi: LPFilamentMaterialInstance,
            appearance: WorldPrimFaceAppearance,
            texture: LPFilamentTexture?
        ) {
            bridge.setFloat4(appearance.color, forParameter: "uColor", on: mi)
            bridge.setFloat4(
                SIMD4<Float>(appearance.repeatU, appearance.repeatV, appearance.offsetU, appearance.offsetV),
                forParameter: "uUvXform",
                on: mi
            )
            bridge.setFloat(appearance.rotation, forParameter: "uRotation", on: mi)
            bridge.setFloat(0.0, forParameter: "uGlow", on: mi)
            bridge.setTexture(texture ?? whiteTexture2D, samplerMode: .repeatLinear, forParameter: "uTexture", on: mi)
            bridge.setFloat(texture != nil ? 1.0 : 0.0, forParameter: "uUseTexture", on: mi)
            bridge.setFloat3(SIMD3<Float>(0, 0, 1), forParameter: "uLightDir", on: mi)
            bridge.setFloat3(SIMD3<Float>(1, 1, 1), forParameter: "uLightColor", on: mi)
            bridge.setFloat3(SIMD3<Float>(1, 1, 1), forParameter: "uAmbientColor", on: mi)
            bridge.setFloat(1.0, forParameter: "uFullbright", on: mi)
            // Disable water fog on prim_blend HUD material instances.
            bridge.setFloat3(SIMD3<Float>(0, 0, 0), forParameter: "uWaterFogColor", on: mi)
            bridge.setFloat(0.0, forParameter: "uWaterFogDensity", on: mi)
            bridge.setFloat(1.0, forParameter: "uWaterFogKS", on: mi)
            bridge.setFloat(-1000.0, forParameter: "uWaterHeight", on: mi)
        }

        /// Re-skin active CPU-skinned rigged meshes when `poseRevision` advances and
        /// the avatar is within `PoseRiggedUnifyPolicy.avatarSkinDistance` (48m) or self.
        private func reskinActiveRiggedEntitiesIfNeeded(cameraPosition: SIMD3<Float>) {
            for prim in scenePrims {
                guard prim.hasSkin,
                      !prim.isWaterPrim,
                      prim.isAvatar || !isHudAttachmentPoint(prim.attachmentPoint),
                      let existing = primEntities[prim.localId],
                      existing.isCpuSkinned,
                      let assetId = prim.sculptAssetId,
                      let mesh = meshSupply?.peek(assetId: assetId),
                      let skin = meshSupply?.peekSkin(assetId: assetId) else {
                    continue
                }
                let ownerAvatar = prim.parentId > 0 ? primsByLocalId[prim.parentId] : nil
                guard let decision = WorldAvatarRigBuilder.riggedDecision(
                    for: prim,
                    ownerAvatar: ownerAvatar,
                    selfLocalId: selfAvatarLocalId,
                    cameraPosition: cameraPosition
                ) else {
                    continue
                }
                let anchorPrim = ownerAvatar ?? prim
                let dVec = anchorPrim.position - cameraPosition
                let isSelf = prim.isSelfAvatar || decision.isSelfAttachment
                let withinDistance = isSelf || PoseRiggedUnifyPolicy.withinReskinDistance(
                    dx: dVec.x,
                    dy: dVec.y,
                    dz: dVec.z,
                    isGpuSkinned: false,
                    maxSkinDistance: PoseRiggedUnifyPolicy.avatarSkinDistance,
                    maxGpuSkinDistance: PoseRiggedUnifyPolicy.avatarSkinDistance
                )
                guard withinDistance else { continue }

                let poseState = avatarPoseCoordinator.state(for: decision.poseOwnerId)
                let reskinAction = PoseRiggedUnifyPolicy.reskin(
                    hasSkin: prim.hasSkin,
                    isAnimesh: decision.isAnimesh,
                    hasState: avatarPoseCoordinator.hasState(for: decision.poseOwnerId),
                    jellyDolled: poseState.jellyDolled,
                    appliedPoseRevision: existing.appliedPoseRevision,
                    poseRevision: poseState.poseRevision,
                    isGpuSkinned: false,
                    decodedFaceCount: mesh.faces.count,
                    drawnFaceCount: existing.submeshes.count
                )
                guard reskinAction == .reskinCpuFaces else { continue }

                let isSelfPose = anchorPrim.isSelfAvatar
                    || (selfAvatarLocalId != nil && anchorPrim.localId == selfAvatarLocalId)
                let avatarIsFlying = isSelfPose ? (isFlying || anchorPrim.isFlying) : anchorPrim.isFlying
                let built = WorldAvatarRigBuilder.skinPrimFaces(
                    prim: prim,
                    mesh: mesh,
                    skin: skin,
                    poseState: poseState,
                    ownerHeightMeters: decision.fallbackScaleZ,
                    isFlying: avatarIsFlying
                )
                guard !built.isEmpty else { continue }

                let skinMat = decision.isAnimesh
                    ? modelMatrix(for: prim)
                    : WorldCameraMath.modelMatrix(
                        position: SIMD3<Float>(
                            anchorPrim.position.x,
                            anchorPrim.position.y,
                            anchorPrim.position.z - (anchorPrim.scale.z * 0.5)
                        ),
                        rotation: anchorPrim.rotation,
                        scale: SIMD3<Float>(1, 1, 1)
                    )
                var updatedRecord = existing
                var newOwnedVbs: [LPFilamentVertexBuffer] = []
                var newOwnedIbs: [LPFilamentIndexBuffer] = []
                let builtByFace = Dictionary(uniqueKeysWithValues: built.map { ($0.faceIndex, $0) })

                for idx in updatedRecord.submeshes.indices {
                    let subRecord = updatedRecord.submeshes[idx]
                    guard let skinned = builtByFace[subRecord.faceIndex],
                          !skinned.vertices.isEmpty,
                          !skinned.indices.isEmpty,
                          let vb = Self.uploadRigidVertices(skinned.vertices, bridge: bridge),
                          let ib = Self.uploadIndices(skinned.indices, bridge: bridge) else {
                        continue
                    }
                    let (bMin, bMax) = Self.computeBounds(for: skinned.vertices)
                    bridge.destroyRenderableComponent(on: subRecord.entity)
                    bridge.buildRenderable(
                        on: subRecord.entity,
                        vertexBuffer: vb,
                        indexBuffer: ib,
                        materialInstance: subRecord.materialInstance,
                        boundsMin: bMin,
                        boundsMax: bMax,
                        layerMaskSelect: UInt8(WaterRenderLayers.defaultLayerMask),
                        layerMaskValues: UInt8(WaterRenderLayers.defaultLayerMask),
                        culling: true,
                        castShadows: !subRecord.isUnlit,
                        receiveShadows: true,
                        boneCount: 0
                    )
                    bridge.setTransformMatrix(skinMat, on: subRecord.entity)
                    newOwnedVbs.append(vb)
                    newOwnedIbs.append(ib)
                }

                for oldVb in updatedRecord.ownedVertexBuffers {
                    bridge.destroy(oldVb)
                }
                for oldIb in updatedRecord.ownedIndexBuffers {
                    bridge.destroy(oldIb)
                }
                updatedRecord.ownedVertexBuffers = newOwnedVbs
                updatedRecord.ownedIndexBuffers = newOwnedIbs
                updatedRecord.appliedPoseRevision = poseState.poseRevision
                primEntities[prim.localId] = updatedRecord
            }
        }

        private func rebuildPrimEntities(from prims: [WorldRenderPrim]) {
            let pose = cameraPose
            // Exclude water prims and HUD attachments from the 3D world pass.
            let activePrims = prims.filter { !$0.isWaterPrim && ($0.isAvatar || !isHudAttachmentPoint($0.attachmentPoint)) }
            let primsById = Dictionary(uniqueKeysWithValues: activePrims.map { ($0.localId, $0) })
            let incomingIds = Set(activePrims.map(\.localId))

            for (existingId, record) in primEntities where !incomingIds.contains(existingId) {
                destroyPrimEntityRecord(record)
                primEntities.removeValue(forKey: existingId)
            }

            for prim in activePrims {
                let dVec = prim.position - pose.eye
                let distSq = simd_dot(dVec, dVec)
                let ownerAvatar = prim.parentId > 0 ? primsById[prim.parentId] : nil
                let isRiggedAttachment = !prim.isAvatar && prim.attachmentPoint > 0 && prim.hasSkin
                let isRigidAttachment = !prim.isAvatar && prim.attachmentPoint > 0 && !prim.hasSkin
                let isRiggedAvatar = prim.isAvatar
                    || (prim.isAnimesh && PoseRiggedUnifyPolicy.tracksAnimesh(sculpt: prim.sculptKind))
                    || isRiggedAttachment

                if isRiggedAvatar {
                    guard let decision = WorldAvatarRigBuilder.riggedDecision(
                        for: prim,
                        ownerAvatar: ownerAvatar,
                        selfLocalId: selfAvatarLocalId,
                        cameraPosition: pose.eye
                    ) else {
                        continue
                    }

                    let anchorPrim = ownerAvatar ?? prim
                    let isSelfPose = anchorPrim.isSelfAvatar
                        || (selfAvatarLocalId != nil && anchorPrim.localId == selfAvatarLocalId)
                    let useFlyingRig = isSelfPose ? (isFlying || anchorPrim.isFlying) : anchorPrim.isFlying
                    let poseState = avatarPoseCoordinator.state(for: decision.poseOwnerId)
                    let priorityTier = (decision.isSelfAttachment || prim.isSelfAvatar)
                        ? TexturePriorityTier.selfAvatar
                        : TexturePriorityTier.otherAvatarOrHud

                    // CPU-skinned rigged mesh body, rigged attachment, or animesh
                    if prim.hasSkin,
                       let assetId = prim.sculptAssetId,
                       let mesh = meshSupply?.peek(assetId: assetId),
                       let skin = meshSupply?.peekSkin(assetId: assetId) {
                        if !decision.isAnimesh && poseState.jellyDolled {
                            if let old = primEntities.removeValue(forKey: prim.localId) {
                                destroyPrimEntityRecord(old)
                            }
                            continue
                        }
                        let rev = meshSupply?.revision(for: assetId) ?? 0
                        let desiredKey = PrimGeometryCacheKey(prim: prim, sculptRevision: rev)
                        let skinMat = decision.isAnimesh
                            ? modelMatrix(for: prim)
                            : WorldCameraMath.modelMatrix(
                                position: WorldCameraMath.avatarRigBasePosition(for: anchorPrim),
                                rotation: anchorPrim.rotation,
                                scale: SIMD3<Float>(1, 1, 1)
                            )

                        if var existing = primEntities[prim.localId],
                           existing.isCpuSkinned,
                           existing.meshKey == desiredKey {
                            let reskinAction = PoseRiggedUnifyPolicy.reskin(
                                hasSkin: prim.hasSkin,
                                isAnimesh: decision.isAnimesh,
                                hasState: avatarPoseCoordinator.hasState(for: decision.poseOwnerId),
                                jellyDolled: poseState.jellyDolled,
                                appliedPoseRevision: existing.appliedPoseRevision,
                                poseRevision: poseState.poseRevision,
                                isGpuSkinned: false,
                                decodedFaceCount: mesh.faces.count,
                                drawnFaceCount: existing.submeshes.count
                            )
                            if reskinAction == .skipRevisionCurrent {
                                for idx in existing.submeshes.indices {
                                    let faceIdx = existing.submeshes[idx].faceIndex
                                    let appearance = prim.appearance(forFace: faceIdx)
                                    let tex = resolveGpuTexture(
                                        id: appearance.textureId,
                                        priorityTier: priorityTier,
                                        distanceSq: distSq
                                    )
                                    existing.submeshes[idx].textureId = appearance.textureId
                                    existing.submeshes[idx].boundTextureId = tex != nil ? appearance.textureId : nil
                                    bridge.setTransformMatrix(skinMat, on: existing.submeshes[idx].entity)
                                    applyRigidMaterialParameters(
                                        on: existing.submeshes[idx].materialInstance,
                                        appearance: appearance,
                                        texture: tex,
                                        isUnlit: existing.submeshes[idx].isUnlit
                                    )
                                }
                                primEntities[prim.localId] = existing
                                continue
                            }
                        }

                        if let old = primEntities.removeValue(forKey: prim.localId) {
                            destroyPrimEntityRecord(old)
                        }

                        let skinnedSubs = WorldAvatarRigBuilder.skinPrimFaces(
                            prim: prim,
                            mesh: mesh,
                            skin: skin,
                            poseState: poseState,
                            ownerHeightMeters: decision.fallbackScaleZ,
                            isFlying: useFlyingRig
                        )
                        var subRecords: [FilamentPrimSubmeshRecord] = []
                        var ownedVbs: [LPFilamentVertexBuffer] = []
                        var ownedIbs: [LPFilamentIndexBuffer] = []
                        subRecords.reserveCapacity(skinnedSubs.count)

                        for sub in skinnedSubs {
                            guard !sub.vertices.isEmpty,
                                  !sub.indices.isEmpty,
                                  let vb = Self.uploadRigidVertices(sub.vertices, bridge: bridge),
                                  let ib = Self.uploadIndices(sub.indices, bridge: bridge) else {
                                continue
                            }
                            let appearance = prim.appearance(forFace: sub.faceIndex)
                            guard let resolved = resolveCanonicalPrimMaterial(appearance: appearance),
                                  let mi = bridge.createMaterialInstance(from: resolved.material, name: "skinned_\(prim.localId)_f\(sub.faceIndex)") else {
                                bridge.destroy(vb)
                                bridge.destroy(ib)
                                continue
                            }
                            let useUnlit = resolved.isUnlit
                            let tex = resolveGpuTexture(
                                id: appearance.textureId,
                                priorityTier: priorityTier,
                                distanceSq: distSq
                            )
                            applyRigidMaterialParameters(
                                on: mi,
                                appearance: appearance,
                                texture: tex,
                                isUnlit: useUnlit || (loadedMaterials["prim_lit"] == nil)
                            )
                            let (bMin, bMax) = Self.computeBounds(for: sub.vertices)
                            let entity = bridge.createEntity()
                            bridge.buildRenderable(
                                on: entity,
                                vertexBuffer: vb,
                                indexBuffer: ib,
                                materialInstance: mi,
                                boundsMin: bMin,
                                boundsMax: bMax,
                                layerMaskSelect: UInt8(WaterRenderLayers.defaultLayerMask),
                                layerMaskValues: UInt8(WaterRenderLayers.defaultLayerMask),
                                culling: true,
                                castShadows: !useUnlit,
                                receiveShadows: true,
                                boneCount: 0
                            )
                            bridge.setTransformMatrix(skinMat, on: entity)
                            bridge.add(entity, to: scene)

                            ownedVbs.append(vb)
                            ownedIbs.append(ib)
                            subRecords.append(FilamentPrimSubmeshRecord(
                                entity: entity,
                                materialInstance: mi,
                                faceIndex: sub.faceIndex,
                                isSkinned: false,
                                isUnlit: useUnlit || (loadedMaterials["prim_lit"] == nil),
                                textureId: appearance.textureId,
                                boundTextureId: tex != nil ? appearance.textureId : nil
                            ))
                        }

                        if !subRecords.isEmpty {
                            primEntities[prim.localId] = FilamentPrimEntityRecord(
                                isAvatar: true,
                                isFlyingRig: useFlyingRig,
                                isCpuSkinned: true,
                                appliedPoseRevision: poseState.poseRevision,
                                meshKey: desiredKey,
                                submeshes: subRecords,
                                ownedVertexBuffers: ownedVbs,
                                ownedIndexBuffers: ownedIbs
                            )
                            continue
                        }
                    }

                    if isRiggedAttachment {
                        continue
                    }

                    // Classic per-channel avatar rig (head 8, upper 9, lower 10, eyes 11, skirt 19, hair 20)
                    let avatarMat = WorldCameraMath.avatarRigModelMatrix(
                        for: anchorPrim,
                        fallbackScaleZ: decision.fallbackScaleZ,
                        isAnimesh: decision.isAnimesh,
                        useUnscaledSelfPreview: anchorPrim.isSelfAvatar && selfShapePreviewVisualParams != nil
                    )
                    let useCustomSelfRig = prim.isSelfAvatar
                        && hasCustomSelfAvatarRig
                        && !customSelfAvatarSubmeshes.isEmpty
                    let desiredCustomRevision: UInt64 = useCustomSelfRig ? customSelfAvatarRigRevision : 0
                    let channelBuffers = useCustomSelfRig
                        ? customSelfAvatarSubmeshes
                        : (useFlyingRig ? flyingAvatarSubmeshes : standingAvatarSubmeshes)
                    let visibleChannels = channelBuffers.filter { sub in
                        let appearance = prim.bakedAppearance(forChannelSlot: sub.faceIndex)
                        return !WorldAvatarRigBuilder.shouldHideAvatarChannel(
                            slot: sub.faceIndex,
                            appearance: appearance
                        )
                    }
                    let visibleSlots = visibleChannels.map(\.faceIndex)
                    let isJellyDoll = !decision.isAnimesh && poseState.jellyDolled

                    if var existing = primEntities[prim.localId],
                       existing.isAvatar,
                       !existing.isCpuSkinned,
                       existing.isFlyingRig == useFlyingRig,
                       existing.customSelfRigRevision == desiredCustomRevision,
                       existing.submeshes.map(\.faceIndex) == visibleSlots {
                        for idx in existing.submeshes.indices {
                            let slot = existing.submeshes[idx].faceIndex
                            let appearance = prim.bakedAppearance(forChannelSlot: slot)
                            bridge.setTransformMatrix(avatarMat, on: existing.submeshes[idx].entity)
                            let tex = isJellyDoll ? nil : resolveGpuTexture(
                                id: appearance.textureId,
                                priorityTier: priorityTier,
                                distanceSq: distSq
                            )
                            let slotColor: SIMD4<Float>
                            if isJellyDoll {
                                slotColor = SIMD4<Float>(0.62, 0.66, 0.72, 1.0)
                            } else if tex != nil {
                                slotColor = appearance.color
                            } else {
                                slotColor = WorldAvatarRigBuilder.fallbackColor(
                                    forBakedSlot: slot,
                                    accentColor: prim.color
                                )
                            }
                            existing.submeshes[idx].textureId = appearance.textureId
                            if existing.submeshes[idx].isSkinned {
                                applySkinnedMaterialParameters(
                                    on: existing.submeshes[idx].materialInstance,
                                    color: slotColor,
                                    texture: tex
                                )
                            } else {
                                var tintedAppearance = appearance
                                tintedAppearance.color = slotColor
                                applyRigidMaterialParameters(
                                    on: existing.submeshes[idx].materialInstance,
                                    appearance: tintedAppearance,
                                    texture: tex,
                                    isUnlit: existing.submeshes[idx].isUnlit
                                )
                            }
                            existing.submeshes[idx].boundTextureId = tex != nil ? appearance.textureId : nil
                        }
                        primEntities[prim.localId] = existing
                        continue
                    }

                    if let old = primEntities.removeValue(forKey: prim.localId) {
                        destroyPrimEntityRecord(old)
                    }

                    // PbrMaterialUnifyPolicy: static and GPU-skinned faces share the
                    // canonical core materials (`prim_lit` / `prim`) without loading
                    // retired `*_skinned` bundles.
                    let canonicalAvatarMat = loadedMaterials[PbrCoreMaterial.primLit.rawValue]
                        ?? loadedMaterials[PbrCoreMaterial.prim.rawValue]
                    guard let mat = canonicalAvatarMat else {
                        continue
                    }
                    let isSkinnedMat = false
                    let avatarSkinMetallic = Float(
                        PbrMaterialUnifyPolicy.avatarSkinMetallic(hasPbrMaterial: false, resolvedMetallic: 0)
                    )

                    var subRecords: [FilamentPrimSubmeshRecord] = []
                    subRecords.reserveCapacity(visibleChannels.count)
                    for sub in visibleChannels {
                        let slot = sub.faceIndex
                        let appearance = prim.bakedAppearance(forChannelSlot: slot)
                        guard let mi = bridge.createMaterialInstance(from: mat, name: "avatar_\(prim.localId)_ch\(slot)") else {
                            continue
                        }
                        let tex = isJellyDoll ? nil : resolveGpuTexture(
                            id: appearance.textureId,
                            priorityTier: priorityTier,
                            distanceSq: distSq
                        )
                        let slotColor: SIMD4<Float>
                        if isJellyDoll {
                            slotColor = SIMD4<Float>(0.62, 0.66, 0.72, 1.0)
                        } else if tex != nil {
                            slotColor = appearance.color
                        } else {
                            slotColor = WorldAvatarRigBuilder.fallbackColor(
                                forBakedSlot: slot,
                                accentColor: prim.color
                            )
                        }
                        if isSkinnedMat {
                            applySkinnedMaterialParameters(
                                on: mi,
                                color: slotColor,
                                texture: tex
                            )
                        } else {
                            var tintedAppearance = appearance
                            tintedAppearance.color = slotColor
                            applyRigidMaterialParameters(
                                on: mi,
                                appearance: tintedAppearance,
                                texture: tex,
                                isUnlit: loadedMaterials[PbrCoreMaterial.primLit.rawValue] == nil,
                                metallic: avatarSkinMetallic
                            )
                        }

                        let entity = bridge.createEntity()
                        bridge.buildRenderable(
                            on: entity,
                            vertexBuffer: sub.vertexBuffer,
                            indexBuffer: sub.indexBuffer,
                            materialInstance: mi,
                            boundsMin: sub.boundsMin,
                            boundsMax: sub.boundsMax,
                            layerMaskSelect: UInt8(WaterRenderLayers.defaultLayerMask),
                            layerMaskValues: UInt8(WaterRenderLayers.defaultLayerMask),
                            culling: true,
                            castShadows: true,
                            receiveShadows: true,
                            boneCount: isSkinnedMat ? 4 : 0
                        )
                        bridge.setTransformMatrix(avatarMat, on: entity)
                        bridge.add(entity, to: scene)
                        subRecords.append(FilamentPrimSubmeshRecord(
                            entity: entity,
                            materialInstance: mi,
                            faceIndex: slot,
                            isSkinned: isSkinnedMat,
                            isUnlit: !isSkinnedMat && loadedMaterials["prim_lit"] == nil,
                            textureId: appearance.textureId,
                            boundTextureId: tex != nil ? appearance.textureId : nil
                        ))
                    }

                    primEntities[prim.localId] = FilamentPrimEntityRecord(
                        isAvatar: true,
                        isFlyingRig: useFlyingRig,
                        isCpuSkinned: false,
                        appliedPoseRevision: poseState.poseRevision,
                        customSelfRigRevision: desiredCustomRevision,
                        meshKey: nil,
                        submeshes: subRecords,
                        ownedVertexBuffers: [],
                        ownedIndexBuffers: []
                    )
                    continue
                }

                if isRigidAttachment,
                   let ownerAvatar,
                   avatarPoseCoordinator.hasState(for: ownerAvatar.localId),
                   avatarPoseCoordinator.state(for: ownerAvatar.localId).jellyDolled {
                    if let old = primEntities.removeValue(forKey: prim.localId) {
                        destroyPrimEntityRecord(old)
                    }
                    continue
                }

                // Rigid prim / mesh / sculpt / non-HUD rigid attachment with per-face submeshes
                let rev = prim.sculptAssetId.flatMap { meshSupply?.revision(for: $0) } ?? 0
                let desiredKey = PrimGeometryCacheKey(prim: prim, sculptRevision: rev)
                let mat4: simd_float4x4
                if isRigidAttachment, let ownerAvatar {
                    let ownerFlying = ownerAvatar.isSelfAvatar
                        ? (isFlying || ownerAvatar.isFlying)
                        : ownerAvatar.isFlying
                    mat4 = WorldAvatarRigBuilder.rigidAttachmentModelMatrix(
                        attachment: prim,
                        parentAvatar: ownerAvatar,
                        isFlying: ownerFlying
                    )
                } else {
                    mat4 = modelMatrix(for: prim)
                }
                let priorityTier = isRigidAttachment
                    ? TexturePriorityTier.otherAvatarOrHud
                    : (distSq < 400.0 ? TexturePriorityTier.worldNear : TexturePriorityTier.worldDistant)

                if var existing = primEntities[prim.localId],
                   !existing.isAvatar,
                   existing.meshKey == desiredKey {
                    for idx in existing.submeshes.indices {
                        let faceIdx = existing.submeshes[idx].faceIndex
                        let appearance = prim.appearance(forFace: faceIdx)
                        let tex = resolveGpuTexture(
                            id: appearance.textureId,
                            priorityTier: priorityTier,
                            distanceSq: distSq
                        )
                        existing.submeshes[idx].textureId = appearance.textureId
                        existing.submeshes[idx].boundTextureId = tex != nil ? appearance.textureId : nil
                        bridge.setTransformMatrix(mat4, on: existing.submeshes[idx].entity)
                        applyRigidMaterialParameters(
                            on: existing.submeshes[idx].materialInstance,
                            appearance: appearance,
                            texture: tex,
                            isUnlit: existing.submeshes[idx].isUnlit,
                            isBlend: existing.submeshes[idx].isBlend
                        )
                    }
                    primEntities[prim.localId] = existing
                    continue
                }

                if let old = primEntities.removeValue(forKey: prim.localId) {
                    destroyPrimEntityRecord(old)
                }

                let (meshKey, submeshes) = retainSubmeshes(for: prim)
                var subRecords: [FilamentPrimSubmeshRecord] = []
                subRecords.reserveCapacity(submeshes.count)

                for sub in submeshes {
                    let appearance = prim.appearance(forFace: sub.faceIndex)
                    guard let resolved = resolveCanonicalPrimMaterial(appearance: appearance),
                          let mi = bridge.createMaterialInstance(from: resolved.material, name: "prim_\(prim.localId)_f\(sub.faceIndex)") else {
                        continue
                    }
                    let useUnlit = resolved.isUnlit
                    let useBlend = resolved.isBlend
                    let tex = resolveGpuTexture(
                        id: appearance.textureId,
                        priorityTier: priorityTier,
                        distanceSq: distSq
                    )
                    applyRigidMaterialParameters(
                        on: mi,
                        appearance: appearance,
                        texture: tex,
                        isUnlit: useUnlit || (loadedMaterials["prim_lit"] == nil),
                        isBlend: useBlend
                    )

                    let entity = bridge.createEntity()
                    bridge.buildRenderable(
                        on: entity,
                        vertexBuffer: sub.vertexBuffer,
                        indexBuffer: sub.indexBuffer,
                        materialInstance: mi,
                        boundsMin: sub.boundsMin,
                        boundsMax: sub.boundsMax,
                        layerMaskSelect: UInt8(WaterRenderLayers.defaultLayerMask),
                        layerMaskValues: UInt8(WaterRenderLayers.defaultLayerMask),
                        culling: GltfPbrShadowPolicy.cullBackFaces(doubleSided: false),
                        castShadows: !useUnlit && !useBlend,
                        receiveShadows: true,
                        boneCount: 0
                    )
                    bridge.setTransformMatrix(mat4, on: entity)
                    bridge.add(entity, to: scene)

                    subRecords.append(FilamentPrimSubmeshRecord(
                        entity: entity,
                        materialInstance: mi,
                        faceIndex: sub.faceIndex,
                        isSkinned: false,
                        isUnlit: useUnlit || (loadedMaterials["prim_lit"] == nil),
                        isBlend: useBlend,
                        vertexBuffer: sub.vertexBuffer,
                        textureId: appearance.textureId,
                        boundTextureId: tex != nil ? appearance.textureId : nil
                    ))
                }

                primEntities[prim.localId] = FilamentPrimEntityRecord(
                    isAvatar: false,
                    isFlyingRig: false,
                    isCpuSkinned: false,
                    appliedPoseRevision: 0,
                    meshKey: meshKey,
                    submeshes: subRecords,
                    ownedVertexBuffers: [],
                    ownedIndexBuffers: []
                )
            }
        }

        private func applyRigidMaterialParameters(
            on mi: LPFilamentMaterialInstance,
            appearance: WorldPrimFaceAppearance,
            texture: LPFilamentTexture?,
            isUnlit: Bool,
            isBlend: Bool = false,
            metallic: Float = Float(GltfPbrShadowPolicy.defaultMetallic)
        ) {
            bridge.setFloat4(appearance.color, forParameter: "uColor", on: mi)
            bridge.setFloat4(
                SIMD4<Float>(appearance.repeatU, appearance.repeatV, appearance.offsetU, appearance.offsetV),
                forParameter: "uUvXform",
                on: mi
            )
            bridge.setFloat(appearance.rotation, forParameter: "uRotation", on: mi)
            bridge.setFloat(0.0, forParameter: "uGlow", on: mi)
            bridge.setTexture(texture ?? whiteTexture2D, samplerMode: .repeatLinear, forParameter: "uTexture", on: mi)
            bridge.setFloat(texture != nil ? 1.0 : 0.0, forParameter: "uUseTexture", on: mi)

            if isUnlit {
                bridge.setFloat3(skyConfig.sunDirection, forParameter: "uLightDir", on: mi)
                bridge.setFloat3(skyConfig.sunColor, forParameter: "uLightColor", on: mi)
                bridge.setFloat3(SIMD3<Float>(0.35, 0.38, 0.44), forParameter: "uAmbientColor", on: mi)
                bridge.setFloat(appearance.fullbright ? 1.0 : 0.0, forParameter: "uFullbright", on: mi)
            } else {
                let clampedRoughness = Float(GltfPbrShadowPolicy.clampRoughness(GltfPbrShadowPolicy.defaultRoughness))
                let clampedMetallic = Float(GltfPbrShadowPolicy.clampMetallic(Double(metallic)))
                bridge.setFloat(clampedRoughness, forParameter: "uRoughness", on: mi)
                bridge.setFloat(clampedMetallic, forParameter: "uMetallic", on: mi)
                bridge.setFloat3(SIMD3<Float>(0, 0, 0), forParameter: "uEmissive", on: mi)
                bridge.setFloat4(SIMD4<Float>(1, 1, 0, 0), forParameter: "uKhrXform", on: mi)
                bridge.setFloat(0.0, forParameter: "uKhrRotation", on: mi)
                bridge.setFloat(0.0, forParameter: "uUseNormalMap", on: mi)
                bridge.setTexture(whiteTexture2D, samplerMode: .repeatLinear, forParameter: "uNormalMap", on: mi)
                bridge.setFloat(0.0, forParameter: "uUseMetallicRoughnessMap", on: mi)
                bridge.setTexture(whiteTexture2D, samplerMode: .repeatLinear, forParameter: "uMetallicRoughnessMap", on: mi)
                bridge.setFloat(0.0, forParameter: "uUseEmissiveMap", on: mi)
                bridge.setTexture(whiteTexture2D, samplerMode: .repeatLinear, forParameter: "uEmissiveMap", on: mi)
                bridge.setFloat(0.0, forParameter: "uUseProjector", on: mi)
            }

            if isBlend {
                let sunZ = max(skyConfig.sunDirection.z, 0.3)
                bridge.setFloat3(waterState.fogColor, forParameter: "uWaterFogColor", on: mi)
                bridge.setFloat(waterState.fogDensity, forParameter: "uWaterFogDensity", on: mi)
                bridge.setFloat(1.0 / sunZ, forParameter: "uWaterFogKS", on: mi)
                bridge.setFloat(waterState.waterHeight, forParameter: "uWaterHeight", on: mi)
            }
        }

        private func applySkinnedMaterialParameters(
            on mi: LPFilamentMaterialInstance,
            color: SIMD4<Float>,
            texture: LPFilamentTexture?
        ) {
            bridge.setFloat4(color, forParameter: "baseColorFactor", on: mi)
            bridge.setTexture(texture ?? whiteTexture2D, samplerMode: .repeatLinear, forParameter: "baseColorMap", on: mi)
            bridge.setFloat(texture != nil ? 1.0 : 0.0, forParameter: "useBaseColorMap", on: mi)
            bridge.setFloat(0.0, forParameter: "metallicFactor", on: mi)
            bridge.setFloat(0.85, forParameter: "roughnessFactor", on: mi)
            bridge.setFloat3(SIMD3<Float>(0, 0, 0), forParameter: "emissiveFactor", on: mi)
            bridge.setFloat(0.0, forParameter: "glowStrength", on: mi)
            bridge.setFloat4(SIMD4<Float>(1, 1, 0, 0), forParameter: "uvTransform", on: mi)
            bridge.setFloat(0.0, forParameter: "uvRotation", on: mi)
            bridge.setFloat(0.0, forParameter: "useNormalMap", on: mi)
            bridge.setTexture(whiteTexture2D, samplerMode: .repeatLinear, forParameter: "normalMap", on: mi)
            bridge.setFloat(0.0, forParameter: "useMrMap", on: mi)
            bridge.setTexture(whiteTexture2D, samplerMode: .repeatLinear, forParameter: "mrMap", on: mi)
            bridge.setFloat(0.0, forParameter: "useEmissiveMap", on: mi)
            bridge.setTexture(whiteTexture2D, samplerMode: .repeatLinear, forParameter: "emissiveMap", on: mi)
        }

        // MARK: - Streamed 2D Texture Uploads (`WorldTextureUploadDriver`)

        private func resolveGpuTexture(
            id: UUID?,
            priorityTier: Int,
            distanceSq: Float
        ) -> LPFilamentTexture? {
            textureUploadDriver.resolveTexture(
                id: id,
                fetcher: textureFetchSource,
                priorityTier: priorityTier,
                distanceSq: distanceSq,
                targetMaxDimension: 1024
            )
        }

        private func pumpAndUploadTextures() {
            textureUploadDriver.pumpAndUpload(
                fetcher: textureFetchSource,
                canContinue: { [weak self] in
                    guard let self else { return false }
                    return self.isRunning && self.isForegroundActive && !self.isDestroyed
                },
                createTexture: { [weak self] width, height, rgba in
                    self?.bridge.create2DRGBA8Texture(
                        withWidth: UInt32(width),
                        height: UInt32(height),
                        pixels: rgba,
                        generateMipmaps: true
                    )
                },
                onEvictAll: { [weak self] evictedTextures in
                    self?.evictAllGpuTexturesSafely(evictedTextures)
                },
                onReplacePrevious: { [weak self] id, previous in
                    guard let self else { return }
                    self.rebindTextureReferences(for: id, to: self.whiteTexture2D, enabled: false)
                    self.bridge.destroy(previous)
                },
                onInstalled: { [weak self] id, tex in
                    self?.rebindTextureReferences(for: id, to: tex, enabled: true)
                }
            )
        }

        private func rebindTextureReferences(
            for textureId: UUID,
            to texture: LPFilamentTexture,
            enabled: Bool
        ) {
            let flag: Float = enabled ? 1.0 : 0.0
            for (localId, var record) in primEntities {
                var modified = false
                for idx in record.submeshes.indices where record.submeshes[idx].textureId == textureId {
                    let mi = record.submeshes[idx].materialInstance
                    if record.submeshes[idx].isSkinned {
                        bridge.setTexture(texture, samplerMode: .repeatLinear, forParameter: "baseColorMap", on: mi)
                        bridge.setFloat(flag, forParameter: "useBaseColorMap", on: mi)
                        if enabled {
                            bridge.setFloat4(SIMD4<Float>(1, 1, 1, 1), forParameter: "baseColorFactor", on: mi)
                        }
                    } else {
                        bridge.setTexture(texture, samplerMode: .repeatLinear, forParameter: "uTexture", on: mi)
                        bridge.setFloat(flag, forParameter: "uUseTexture", on: mi)
                        if enabled && record.isAvatar {
                            bridge.setFloat4(SIMD4<Float>(1, 1, 1, 1), forParameter: "uColor", on: mi)
                        }
                    }
                    record.submeshes[idx].boundTextureId = enabled ? textureId : nil
                    modified = true
                }
                if modified {
                    primEntities[localId] = record
                }
            }
            for (localId, var record) in hudEntities {
                var modified = false
                for idx in record.submeshes.indices where record.submeshes[idx].textureId == textureId {
                    let mi = record.submeshes[idx].materialInstance
                    bridge.setTexture(texture, samplerMode: .repeatLinear, forParameter: "uTexture", on: mi)
                    bridge.setFloat(flag, forParameter: "uUseTexture", on: mi)
                    record.submeshes[idx].boundTextureId = enabled ? textureId : nil
                    modified = true
                }
                if modified {
                    hudEntities[localId] = record
                }
            }
        }

        private func evictAllGpuTexturesSafely(_ textures: [UUID: LPFilamentTexture]) {
            for (localId, var record) in primEntities {
                var modified = false
                for idx in record.submeshes.indices where record.submeshes[idx].boundTextureId != nil {
                    let mi = record.submeshes[idx].materialInstance
                    if record.submeshes[idx].isSkinned {
                        bridge.setTexture(whiteTexture2D, samplerMode: .repeatLinear, forParameter: "baseColorMap", on: mi)
                        bridge.setFloat(0.0, forParameter: "useBaseColorMap", on: mi)
                    } else {
                        bridge.setTexture(whiteTexture2D, samplerMode: .repeatLinear, forParameter: "uTexture", on: mi)
                        bridge.setFloat(0.0, forParameter: "uUseTexture", on: mi)
                    }
                    record.submeshes[idx].boundTextureId = nil
                    modified = true
                }
                if modified {
                    primEntities[localId] = record
                }
            }
            for (localId, var record) in hudEntities {
                var modified = false
                for idx in record.submeshes.indices where record.submeshes[idx].boundTextureId != nil {
                    let mi = record.submeshes[idx].materialInstance
                    bridge.setTexture(whiteTexture2D, samplerMode: .repeatLinear, forParameter: "uTexture", on: mi)
                    bridge.setFloat(0.0, forParameter: "uUseTexture", on: mi)
                    record.submeshes[idx].boundTextureId = nil
                    modified = true
                }
                if modified {
                    hudEntities[localId] = record
                }
            }
            for tex in textures.values {
                bridge.destroy(tex)
            }
        }

        private func applyWaterDriver(step: FilamentFrameStepOutput, pose: WorldEngineCameraPose) {
            guard let waterMi = sharedInstances["water"],
                  let underwaterMi = sharedInstances["underwater"] else { return }

            switch step.waterEnvBindAction {
            case .noOpUnchanged:
                break
            case .bindTexture(let flag):
                if let envTex = pipeline.reflectionsManager.reflections as? LPFilamentTexture {
                    bridge.setTexture(envTex, samplerMode: .repeatLinear, forParameter: "uEnvironmentMap", on: waterMi)
                    bridge.setFloat(flag, forParameter: "uUseEnvironmentMap", on: waterMi)
                }
            case .bindWhitePlaceholder(let flag):
                bridge.setTexture(whiteCubemap, samplerMode: .repeatLinear, forParameter: "uEnvironmentMap", on: waterMi)
                bridge.setFloat(flag, forParameter: "uUseEnvironmentMap", on: waterMi)
            }

            switch step.waterRefractionBindAction {
            case .noOpUnchanged:
                break
            case .bindTexture(let flag):
                if let refrTex = pipeline.refractionPass?.texture as? LPFilamentTexture {
                    // RefractionMapSampler + WaterMaterialDriverPolicy: LINEAR min/mag, CLAMP_TO_EDGE.
                    bridge.setTexture(
                        refrTex,
                        samplerMode: .clampLinear,
                        forParameter: RefractionMapSampler.uniformName,
                        on: waterMi
                    )
                    bridge.setFloat(flag, forParameter: "uUseRefraction", on: waterMi)
                }
            case .bindWhitePlaceholder(let flag):
                bridge.setTexture(
                    whiteTexture2D,
                    samplerMode: .clampLinear,
                    forParameter: RefractionMapSampler.uniformName,
                    on: waterMi
                )
                bridge.setFloat(flag, forParameter: "uUseRefraction", on: waterMi)
            }

            bridge.setFloat(step.weatherTimeSeconds, forParameter: "uTime", on: waterMi)
            bridge.setFloat(pipeline.waterHeightMeters, forParameter: "uWaterHeight", on: waterMi)
            bridge.setFloat3(pose.eye, forParameter: "uCameraPos", on: waterMi)

            // Write all 9 underwater uniforms every sync per WaterMaterialDriverPolicy.
            bridge.setFloat3(waterState.fogColor, forParameter: "uFogColor", on: underwaterMi)
            bridge.setFloat(waterState.fogDensity, forParameter: "uFogDensity", on: underwaterMi)
            bridge.setFloat(1.0, forParameter: "uFogKS", on: underwaterMi)
            bridge.setFloat(pipeline.waterHeightMeters, forParameter: "uWaterHeight", on: underwaterMi)
            bridge.setFloat3(pose.eye, forParameter: "uCameraPos", on: underwaterMi)
            bridge.setFloat3(SIMD3<Float>(0.2, 0.35, 0.45), forParameter: "uSurfaceAmbient", on: underwaterMi)
            bridge.setFloat3(skyConfig.sunColor, forParameter: "uLightColor", on: underwaterMi)
            bridge.setFloat3(skyConfig.sunDirection, forParameter: "uLightDir", on: underwaterMi)
            bridge.setFloat(0.0, forParameter: "uVolumetric", on: underwaterMi)

            if step.waterSwapPlan.setMaterialInstance {
                let targetInstance = step.waterSwapPlan.appliedAfter ? underwaterMi : waterMi
                bridge.setMaterialInstance(targetInstance, atPrimitiveIndex: 0, on: waterEntity)
            }
        }

        private func applyLighting(step: FilamentFrameStepOutput) {
            let sunDir = skyConfig.sunDirection
            let effectiveShadowDetail = GltfPbrShadowPolicy.effectiveSelectedDetail(appliedGraphicsSettings.shadowDetail)
            let sunShadowsActive = GltfPbrShadowPolicy.shadowActive(
                detail: effectiveShadowDetail,
                lowPowerMode: currentLowPowerMode(),
                appActive: isForegroundActive,
                lightDirZ: Double(sunDir.z),
                lightDirLength: Double(simd_length(sunDir))
            )
            let shadowMapSize = GltfPbrShadowPolicy.shadowMapSize(
                viewportWidth: Int(viewportDrawableSize.width),
                viewportHeight: Int(viewportDrawableSize.height),
                resolutionScale: GltfPbrShadowPolicy.defaultShadowResolutionScale
            )
            if appliedSunShadowActive != sunShadowsActive || appliedSunShadowMapSize != shadowMapSize {
                appliedSunShadowActive = sunShadowsActive
                appliedSunShadowMapSize = shadowMapSize
                bridge.setShadowingEnabled(sunShadowsActive, on: mainView)
                bridge.destroyLightComponent(on: sunEntity)
                bridge.buildSunLight(
                    on: sunEntity,
                    direction: -sunDir,
                    color: skyConfig.sunColor,
                    intensity: skyConfig.sunIntensityLux,
                    castShadows: sunShadowsActive,
                    shadowMapSize: UInt32(shadowMapSize),
                    shadowCascades: UInt8(sunCascades),
                    split0: 0.125,
                    split1: 0.25,
                    split2: 0.50
                )
            } else {
                bridge.updateLightIntensity(
                    skyConfig.sunIntensityLux,
                    direction: -sunDir,
                    color: skyConfig.sunColor,
                    on: sunEntity
                )
            }
            if let terrainMi = sharedInstances["terrain"] {
                bridge.setFloat3(skyConfig.sunDirection * 500.0 + SIMD3<Float>(128, 128, 128), forParameter: "uLightPos", on: terrainMi)
                bridge.setFloat3(skyConfig.sunColor, forParameter: "uLightColor", on: terrainMi)
                let thermalState = currentPbrThermalState()
                let moderateLoad = currentLowPowerMode()
                    || thermalState == .serious
                    || thermalState == .critical
                if let activeSpot = punctualLights.first(where: { $0.isSpot && step.spotShadowWinners.contains($0.localId) }),
                   let dir = activeSpot.direction {
                    let pose = ProjectorShadowMotionPolicy.Pose(
                        localId: activeSpot.localId,
                        origin: activeSpot.position,
                        axis: dir,
                        up: [0.0, 0.0, 1.0],
                        tanHalfFov: tan(activeSpot.spotOuter),
                        aspect: 1.0,
                        near: 0.1,
                        far: max(activeSpot.radius, 1.0)
                    )
                    let shouldRedraw = projectorShadowMotionTracker.shouldRedraw(
                        sceneActive: isForegroundActive,
                        hasValidTarget: true,
                        structuralVersionChanged: false,
                        currentPose: pose,
                        moderateLoad: moderateLoad
                    )
                    projectorShadowMotionTracker.recordFrame(
                        projectorActive: true,
                        redrew: shouldRedraw,
                        currentPose: pose
                    )
                } else {
                    projectorShadowMotionTracker.recordFrame(
                        projectorActive: false,
                        redrew: false,
                        currentPose: nil
                    )
                }
                applyTerrainProjectorShadowPlan(on: terrainMi, isRegistration: false)
            }

            let mergedLights = effectivePunctualLights(worldLights: punctualLights)
            let activeIds = Set(mergedLights.map(\.localId))
            for (id, entity) in punctualLightEntities where !activeIds.contains(id) {
                bridge.remove(entity, from: scene)
                bridge.destroyLightComponent(on: entity)
                bridge.destroy(entity)
                punctualLightEntities.removeValue(forKey: id)
                appliedPunctualLightSpecs.removeValue(forKey: id)
            }

            for spec in mergedLights {
                let needsBuild = punctualLightEntities[spec.localId] == nil
                let specChanged = appliedPunctualLightSpecs[spec.localId] != spec
                guard needsBuild || specChanged else { continue }
                if let existing = punctualLightEntities.removeValue(forKey: spec.localId) {
                    bridge.remove(existing, from: scene)
                    bridge.destroyLightComponent(on: existing)
                    bridge.destroy(existing)
                }
                let entity = bridge.createEntity()
                let castsShadow = step.spotShadowWinners.contains(spec.localId)
                let dir = spec.direction ?? [0, 0, -1]
                bridge.buildPunctualLight(
                    on: entity,
                    type: spec.isSpot ? .spot : .point,
                    position: SIMD3<Float>(Float(spec.position[0]), Float(spec.position[1]), Float(spec.position[2])),
                    direction: SIMD3<Float>(Float(dir[0]), Float(dir[1]), Float(dir[2])),
                    color: SIMD3<Float>(Float(spec.colorR), Float(spec.colorG), Float(spec.colorB)),
                    intensity: Float(spec.intensityCandela),
                    falloff: Float(max(spec.falloff, 0.5)),
                    innerCone: Float(spec.spotInner),
                    outerCone: Float(spec.spotOuter),
                    castShadows: castsShadow
                )
                bridge.add(entity, to: scene)
                punctualLightEntities[spec.localId] = entity
                appliedPunctualLightSpecs[spec.localId] = spec
            }
        }

        /// Synchronize punctual light actions with active client-only studio light overrides
        /// merged locally without sending object edits to the region server.
        func syncLights(
            actions: [FilamentLightSyncAction],
            sunShadow: SunShadowOptions?,
            sunShadowsEnabled: Bool
        ) {
            guard !isDestroyed else { return }
            let studioSpec = studioLightState.resolveLightSpec(
                avatarPosition: avatarPosition,
                avatarYaw: avatarYaw,
                cameraPose: cameraPose
            )
            let previouslyActive = punctualLightEntities[StudioLightState.studioLightLocalId] != nil
            let worldLightCount = punctualLightEntities.keys.filter { $0 != StudioLightState.studioLightLocalId }.count
            let mergedActions = StudioLightState.mergeSyncActions(
                worldActions: actions,
                studioLight: studioSpec,
                previouslyActive: previouslyActive,
                activeWorldLightCount: worldLightCount,
                maxCount: maxSyncedLights
            )
            for action in mergedActions {
                switch action {
                case .destroy(let localId):
                    if let entity = punctualLightEntities.removeValue(forKey: localId) {
                        bridge.remove(entity, from: scene)
                        bridge.destroyLightComponent(on: entity)
                        bridge.destroy(entity)
                    }
                    appliedPunctualLightSpecs.removeValue(forKey: localId)
                case .create(let spec, let visibility, let castsShadow):
                    if let existing = punctualLightEntities.removeValue(forKey: spec.localId) {
                        bridge.remove(existing, from: scene)
                        bridge.destroyLightComponent(on: existing)
                        bridge.destroy(existing)
                    }
                    let entity = bridge.createEntity()
                    let dir = spec.direction ?? [0, 0, -1]
                    bridge.buildPunctualLight(
                        on: entity,
                        type: spec.isSpot ? .spot : .point,
                        position: SIMD3<Float>(Float(spec.position[0]), Float(spec.position[1]), Float(spec.position[2])),
                        direction: SIMD3<Float>(Float(dir[0]), Float(dir[1]), Float(dir[2])),
                        color: SIMD3<Float>(Float(spec.colorR), Float(spec.colorG), Float(spec.colorB)),
                        intensity: Float(spec.intensityCandela * visibility),
                        falloff: Float(max(spec.falloff, 0.5)),
                        innerCone: Float(spec.spotInner),
                        outerCone: Float(spec.spotOuter),
                        castShadows: castsShadow
                    )
                    bridge.add(entity, to: scene)
                    punctualLightEntities[spec.localId] = entity
                    appliedPunctualLightSpecs[spec.localId] = spec
                case .reissue(let spec, let visibility):
                    if let existing = punctualLightEntities.removeValue(forKey: spec.localId) {
                        bridge.remove(existing, from: scene)
                        bridge.destroyLightComponent(on: existing)
                        bridge.destroy(existing)
                    }
                    let entity = bridge.createEntity()
                    let dir = spec.direction ?? [0, 0, -1]
                    bridge.buildPunctualLight(
                        on: entity,
                        type: spec.isSpot ? .spot : .point,
                        position: SIMD3<Float>(Float(spec.position[0]), Float(spec.position[1]), Float(spec.position[2])),
                        direction: SIMD3<Float>(Float(dir[0]), Float(dir[1]), Float(dir[2])),
                        color: SIMD3<Float>(Float(spec.colorR), Float(spec.colorG), Float(spec.colorB)),
                        intensity: Float(spec.intensityCandela * visibility),
                        falloff: Float(max(spec.falloff, 0.5)),
                        innerCone: Float(spec.spotInner),
                        outerCone: Float(spec.spotOuter),
                        castShadows: false
                    )
                    bridge.add(entity, to: scene)
                    punctualLightEntities[spec.localId] = entity
                    appliedPunctualLightSpecs[spec.localId] = spec
                case .intensityOnly(let localId, let intensityCandela):
                    if let entity = punctualLightEntities[localId],
                       let spec = appliedPunctualLightSpecs[localId] {
                        let dir = spec.direction ?? [0, 0, -1]
                        bridge.updateLightIntensity(
                            Float(intensityCandela),
                            direction: SIMD3<Float>(Float(dir[0]), Float(dir[1]), Float(dir[2])),
                            color: SIMD3<Float>(Float(spec.colorR), Float(spec.colorG), Float(spec.colorB)),
                            on: entity
                        )
                    }
                }
            }
            if sunShadowsEnabled, let sunShadow {
                bridge.setShadowingEnabled(sunShadow.mapSize > 0, on: mainView)
            }
        }

        private func applyWeatherUniforms(step: FilamentFrameStepOutput) {
            guard let weatherMi = sharedInstances["weather_precip"] else { return }
            for (name, values) in step.weatherUniformValues {
                switch values.count {
                case 1:
                    bridge.setFloat(values[0], forParameter: name, on: weatherMi)
                case 2:
                    bridge.setFloat2(SIMD2<Float>(values[0], values[1]), forParameter: name, on: weatherMi)
                case 3:
                    bridge.setFloat3(SIMD3<Float>(values[0], values[1], values[2]), forParameter: name, on: weatherMi)
                default:
                    break
                }
            }
        }

        private func rebuildIndirectLight(reflections: LPFilamentTexture?) {
            var bands = [Float](repeating: 0, count: 27)
            bands[0] = max(skyConfig.ambientColor.x * 0.70 + skyConfig.horizonColor.x * 0.30, 0.04)
            bands[1] = max(skyConfig.ambientColor.y * 0.70 + skyConfig.horizonColor.y * 0.30, 0.04)
            bands[2] = max(skyConfig.ambientColor.z * 0.70 + skyConfig.horizonColor.z * 0.30, 0.04)
            let newIbl = bands.withUnsafeBufferPointer { ptr -> LPFilamentIndirectLight? in
                guard let base = ptr.baseAddress else { return nil }
                return bridge.createIndirectLight(
                    withReflections: reflections,
                    irradianceBands: base,
                    intensity: skyConfig.iblIntensity
                )
            }
            bridge.setIndirectLight(newIbl, on: scene)
            if let old = activeIndirectLight {
                bridge.destroy(old)
            }
            activeIndirectLight = newIbl
        }

        private func updateFpsAndDiagnostics(now: CFTimeInterval, step: FilamentFrameStepOutput) {
            framesInCurrentWindow += 1
            if lastFpsWindowTimestamp == 0 {
                lastFpsWindowTimestamp = now
            } else if now - lastFpsWindowTimestamp >= 1.0 {
                let elapsed = now - lastFpsWindowTimestamp
                let fps = Int((Double(framesInCurrentWindow) / max(elapsed, 0.001)).rounded())
                measuredFps = fps
                framesInCurrentWindow = 0
                lastFpsWindowTimestamp = now
                onFpsSample?(fps)
            }

            measuredCulledCount = step.culledCount
            measuredDrawnRecords = step.drawnRecords
            measuredAvatarCount = step.avatarCount
            measuredVramMb = max(Int(bridge.estimatedGpuBytes / (1024 * 1024)), 1)
            pipelineTelemetry = step.pipelineTelemetry
        }

        // MARK: - Module Engine Adapters (ReflectionsManager + RefractionPass)

        private func makeReflectionsEngine() -> ReflectionsEngine {
            ReflectionsEngine(
                buildTexture: { [weak self] cubemap -> AnyObject? in
                    guard let self, !self.isDestroyed else { return nil }
                    guard let tex = self.bridge.createCubemapR11G11B10F(
                        withSize: UInt32(cubemap.size),
                        levels: UInt8(cubemap.levels)
                    ) else { return nil }
                    for level in 0 ..< cubemap.levels {
                        let dim = UInt32(cubemap.levelSize(level))
                        for face in 0 ..< DynamicCubemap.faceCount {
                            let words = cubemap.faceBuffer(level: level, face: face)
                            let data = words.withUnsafeBufferPointer { Data(buffer: $0) }
                            self.bridge.uploadCubemapFace(
                                UInt32(face),
                                level: UInt32(level),
                                width: dim,
                                height: dim,
                                packedWords: data,
                                to: tex
                            )
                        }
                    }
                    return tex
                },
                buildSkybox: { [weak self] textureObj -> AnyObject? in
                    guard let self, !self.isDestroyed,
                          let tex = textureObj as? LPFilamentTexture else { return nil }
                    return self.bridge.createCubemapSkybox(with: tex, showSun: false)
                },
                buildFlatSkybox: { [weak self] rgb -> AnyObject? in
                    guard let self, !self.isDestroyed, rgb.count >= 3 else { return nil }
                    return self.bridge.createFlatColorSkyboxR(Float(rgb[0]), g: Float(rgb[1]), b: Float(rgb[2]), a: 1.0)
                },
                destroyTexture: { [weak self] textureObj in
                    guard let self, let tex = textureObj as? LPFilamentTexture else { return }
                    self.bridge.destroy(tex)
                },
                destroySkybox: { [weak self] skyboxObj in
                    guard let self, let skybox = skyboxObj as? LPFilamentSkybox else { return }
                    self.bridge.destroy(skybox)
                }
            )
        }

        private func makeRefractionPassEngine() -> RefractionPassEngine {
            RefractionPassEngine(
                createView: { [weak self] sceneObj, cameraObj -> AnyObject? in
                    guard let self, !self.isDestroyed,
                          let sc = sceneObj as? LPFilamentScene,
                          let cam = cameraObj as? LPFilamentCamera,
                          let view = self.bridge.createView() else { return nil }
                    self.bridge.setScene(sc, on: view)
                    self.bridge.setCamera(cam, on: view)
                    return view
                },
                setLayerEnabled: { [weak self] viewObj, layerBit, enabled in
                    guard let self, !self.isDestroyed, let view = viewObj as? LPFilamentView else { return }
                    let mask = UInt8(1 << layerBit)
                    self.bridge.setVisibleLayersSelect(mask, values: enabled ? mask : 0, on: view)
                },
                setPostProcessingEnabled: { [weak self] viewObj, enabled in
                    guard let self, !self.isDestroyed, let view = viewObj as? LPFilamentView else { return }
                    self.bridge.setPostProcessingEnabled(enabled, on: view)
                },
                createTarget: { [weak self] viewObj, width, height -> (AnyObject, AnyObject)? in
                    guard let self, !self.isDestroyed,
                          let view = viewObj as? LPFilamentView,
                          let rt = self.bridge.createOffscreenRenderTarget(withWidth: UInt32(width), height: UInt32(height)) else {
                        return nil
                    }
                    self.bridge.setRenderTarget(rt, on: view)
                    self.bridge.setViewportX(0, y: 0, width: UInt32(width), height: UInt32(height), on: view)
                    return (rt, rt.colorTexture)
                },
                renderView: { [weak self] viewObj in
                    guard let self, !self.isDestroyed, let view = viewObj as? LPFilamentView else { return }
                    self.bridge.renderView(view)
                },
                detachRenderTarget: { [weak self] viewObj, _ in
                    // Cycle 557 (Android PR #549): detach the
                    // pass's view from its target before the
                    // target is destroyed (resize + teardown).
                    guard let self, let view = viewObj as? LPFilamentView else { return }
                    if FilamentHandleLifecyclePolicy.shouldDetachRenderTarget(
                        boundTargetIsPassTarget: true,
                        passTargetExists: true
                    ) {
                        self.bridge.setRenderTarget(nil, on: view)
                    }
                },
                destroyTarget: { [weak self] targetObj in
                    guard let self, let rt = targetObj as? LPFilamentRenderTarget else { return }
                    self.bridge.destroy(rt)
                },
                destroyView: { [weak self] viewObj in
                    guard let self, let view = viewObj as? LPFilamentView else { return }
                    self.bridge.destroy(view)
                }
            )
        }

        private func currentScaledThermalPressure() -> ScaledSceneMetalTargetPolicy.ThermalPressure {
            switch currentPbrThermalState() {
            case .nominal:
                return .none
            case .fair:
                return .elevated
            case .serious, .critical:
                return .throttling
            }
        }

        override func pickObject(at point: SIMD2<Float>, viewportSize: SIMD2<Float>) -> WorldPickResult? {
            let gen = pickGeneration
            guard WorldScenePickResidualHelper.pickAccepted(
                destroyed: isDestroyed,
                generationMatches: gen == pickGeneration
            ) else {
                return nil
            }
            return super.pickObject(at: point, viewportSize: viewportSize)
        }

        // MARK: - Procedural Mesh Packing Helpers

        private func modelMatrix(for prim: WorldRenderPrim) -> simd_float4x4 {
            let rot = simd_float4x4(prim.rotation)
            let scale = simd_float4x4(diagonal: SIMD4<Float>(prim.scale.x, prim.scale.y, prim.scale.z, 1.0))
            var mat = simd_mul(rot, scale)
            mat.columns.3 = SIMD4<Float>(prim.position.x, prim.position.y, prim.position.z, 1.0)
            return mat
        }

        private static func computeBounds(for vertices: [WorldLitVertex]) -> (SIMD3<Float>, SIMD3<Float>) {
            guard let first = vertices.first else {
                return (SIMD3<Float>(-0.5, -0.5, -0.5), SIMD3<Float>(0.5, 0.5, 0.5))
            }
            var minV = first.position
            var maxV = first.position
            for v in vertices {
                minV = simd_min(minV, v.position)
                maxV = simd_max(maxV, v.position)
            }
            // Ensure non-degenerate AABB extents for Filament culling
            let eps = SIMD3<Float>(0.01, 0.01, 0.01)
            return (minV - eps, maxV + eps)
        }

        private static func uploadRigidVertices(
            _ vertices: [WorldLitVertex],
            bridge: LPFilamentMetalBridge
        ) -> LPFilamentVertexBuffer? {
            var bytes = Data()
            bytes.reserveCapacity(vertices.count * 36)
            for v in vertices {
                appendFloat3(&bytes, v.position)
                let q = tangentQuat(fromNormal: v.normal)
                appendFloat4(&bytes, SIMD4<Float>(q.imag.x, q.imag.y, q.imag.z, q.real))
                appendFloat2(&bytes, v.uv)
            }
            return bridge.createRigidVertexBuffer(with: bytes, vertexCount: UInt32(vertices.count))
        }

        private static func uploadSkinnedVertices(
            _ vertices: [WorldLitVertex],
            bridge: LPFilamentMetalBridge
        ) -> LPFilamentVertexBuffer? {
            var bytes = Data()
            bytes.reserveCapacity(vertices.count * 56)
            for v in vertices {
                appendFloat3(&bytes, v.position)
                let q = tangentQuat(fromNormal: v.normal)
                appendFloat4(&bytes, SIMD4<Float>(q.imag.x, q.imag.y, q.imag.z, q.real))
                appendFloat2(&bytes, v.uv)
                // Map articulated avatar vertex Z-height (feet ~0.0, pelvis ~0.94, torso ~1.22, head ~1.58)
                // across the 4 MeshSkinner defaultAvatarSkin bones: [0: mPelvis, 1: mTorso, 2: mHead, 3: mCustomAttachment].
                let weights: SIMD4<Float>
                if v.position.z >= 1.45 {
                    weights = SIMD4<Float>(0.0, 0.15, 0.85, 0.0)
                } else if v.position.z >= 1.05 {
                    weights = SIMD4<Float>(0.2, 0.8, 0.0, 0.0)
                } else {
                    weights = SIMD4<Float>(1.0, 0.0, 0.0, 0.0)
                }
                bytes.append(contentsOf: [0, 1, 2, 3])
                appendFloat4(&bytes, weights)
            }
            return bridge.createSkinnedVertexBuffer(with: bytes, vertexCount: UInt32(vertices.count))
        }

        private static func uploadIndices(
            _ indices: [UInt16],
            bridge: LPFilamentMetalBridge
        ) -> LPFilamentIndexBuffer? {
            let data = indices.withUnsafeBufferPointer { Data(buffer: $0) }
            return bridge.createIndexBuffer(withUInt16Data: data, indexCount: UInt32(indices.count))
        }

        private static func uploadIndices(
            _ indices: [UInt32],
            bridge: LPFilamentMetalBridge
        ) -> LPFilamentIndexBuffer? {
            let u16 = indices.map { UInt16(clamping: $0) }
            return uploadIndices(u16, bridge: bridge)
        }

        private static func buildWaterPlaneMesh(waterZ: Float) -> (vertices: [WorldLitVertex], indices: [UInt16]) {
            let n = SIMD3<Float>(0, 0, 1)
            let c = SIMD4<Float>(0.10, 0.36, 0.52, 0.85)
            let verts = [
                WorldLitVertex(position: SIMD3<Float>(0, 0, waterZ), normal: n, color: c, uv: SIMD2<Float>(0, 0)),
                WorldLitVertex(position: SIMD3<Float>(256, 0, waterZ), normal: n, color: c, uv: SIMD2<Float>(1, 0)),
                WorldLitVertex(position: SIMD3<Float>(256, 256, waterZ), normal: n, color: c, uv: SIMD2<Float>(1, 1)),
                WorldLitVertex(position: SIMD3<Float>(0, 256, waterZ), normal: n, color: c, uv: SIMD2<Float>(0, 1)),
            ]
            return (verts, [0, 1, 2, 0, 2, 3])
        }

        private static func buildWeatherQuadMesh() -> (vertices: [WorldLitVertex], indices: [UInt16]) {
            let n = SIMD3<Float>(0, 0, 1)
            let c = SIMD4<Float>(1, 1, 1, 1)
            let verts = [
                WorldLitVertex(position: SIMD3<Float>(-0.5, -0.5, 0), normal: n, color: c, uv: SIMD2<Float>(0, 0)),
                WorldLitVertex(position: SIMD3<Float>(0.5, -0.5, 0), normal: n, color: c, uv: SIMD2<Float>(1, 0)),
                WorldLitVertex(position: SIMD3<Float>(0.5, 0.5, 0), normal: n, color: c, uv: SIMD2<Float>(1, 1)),
                WorldLitVertex(position: SIMD3<Float>(-0.5, 0.5, 0), normal: n, color: c, uv: SIMD2<Float>(0, 1)),
            ]
            return (verts, [0, 1, 2, 0, 2, 3])
        }

        private static func tangentQuat(fromNormal n: SIMD3<Float>) -> simd_quatf {
            let up = SIMD3<Float>(0, 0, 1)
            let nn = simd_length(n) > 1e-5 ? simd_normalize(n) : up
            let d = simd_dot(up, nn)
            if d > 0.9999 {
                return simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
            }
            if d < -0.9999 {
                return simd_quatf(angle: .pi, axis: SIMD3<Float>(1, 0, 0))
            }
            return simd_quatf(from: up, to: nn)
        }

        private static func appendFloat2(_ data: inout Data, _ v: SIMD2<Float>) {
            var x = v.x
            var y = v.y
            data.append(Data(bytes: &x, count: 4))
            data.append(Data(bytes: &y, count: 4))
        }

        private static func appendFloat3(_ data: inout Data, _ v: SIMD3<Float>) {
            var x = v.x
            var y = v.y
            var z = v.z
            data.append(Data(bytes: &x, count: 4))
            data.append(Data(bytes: &y, count: 4))
            data.append(Data(bytes: &z, count: 4))
        }

        private static func appendFloat4(_ data: inout Data, _ v: SIMD4<Float>) {
            var x = v.x
            var y = v.y
            var z = v.z
            var w = v.w
            data.append(Data(bytes: &x, count: 4))
            data.append(Data(bytes: &y, count: 4))
            data.append(Data(bytes: &z, count: 4))
            data.append(Data(bytes: &w, count: 4))
        }
    }
#endif
