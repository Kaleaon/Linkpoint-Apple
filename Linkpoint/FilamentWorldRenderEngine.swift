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
    import CoreVideo
    import Foundation
    import Metal
    import QuartzCore
    import simd
    #if os(iOS)
        import os
    #endif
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
        var materialInstance: LPFilamentMaterialInstance
        let faceIndex: Int
        let isSkinned: Bool
        var isUnlit: Bool
        var isBlend: Bool = false
        var isMasked: Bool = false
        var appliedShaderPath: String = LitBlendMaterialPolicy.FaceShader.opaqueLit.rawValue
        var appliedAllowLitBlend: Bool = true
        var vertexBuffer: LPFilamentVertexBuffer?
        var textureId: UUID?
        var boundTextureId: UUID?
        var normalTextureId: UUID?
        var boundNormalTextureId: UUID?
        var metallicRoughnessTextureId: UUID?
        var boundMetallicRoughnessTextureId: UUID?
        var emissiveTextureId: UUID?
        var boundEmissiveTextureId: UUID?
    }

    private struct FilamentBeaconEntityRecord {
        let entity: LPFilamentEntity
        let materialInstance: LPFilamentMaterialInstance
    }

    private struct FilamentParticleBatchRecord {
        let key: WorldParticleBatchKey
        let entity: LPFilamentEntity
        let vertexBuffer: LPFilamentVertexBuffer
        let materialInstance: LPFilamentMaterialInstance
        var boundTextureId: UUID?
        var activeIndexCount: UInt32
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
        var isAttachment: Bool = false
        var isHiddenForCameraInside: Bool = false
        var worldPosition: SIMD3<Float> = .zero
        var worldRotation: simd_quatf = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
        var worldScale: SIMD3<Float> = SIMD3<Float>(repeating: 1)
    }

    private struct ColorGradingViewProxy {
        let bridge: LPFilamentMetalBridge
        let view: LPFilamentView
        var colorGrading: AnyObject? {
            get { nil }
            set {
                if newValue == nil {
                    bridge.clearColorGrading(on: view)
                }
            }
        }
    }

    private struct FilamentColorGradingBuilder {
        private var selectedToneMapper: LPFilamentToneMapper = .linear

        @discardableResult
        mutating func toneMapper(_ mapper: LPFilamentToneMapper) -> Self {
            selectedToneMapper = mapper
            return self
        }

        func apply(
            bridge: LPFilamentMetalBridge,
            key: ColorGradingBuildKey,
            quality: LPFilamentColorGradingQuality,
            on view: LPFilamentView
        ) {
            bridge.configureColorGrading(
                with: selectedToneMapper,
                exposureEv: Float(key.exposureEv),
                contrast: Float(key.contrast),
                saturation: Float(key.saturation),
                temperature: Float(key.temperature),
                tint: Float(key.tint),
                shadowsBalance: Float(key.shadowsBalance),
                midtonesBalance: Float(key.midtonesBalance),
                highlightsBalance: Float(key.highlightsBalance),
                lutQuality: quality,
                gamutMapping: key.wideColorGamutEnabled,
                on: view
            )
        }
    }

    private struct FilamentFoliageBatchKey: Hashable {
        let pcode: Int
        let species: Int
        let detailTier: FoliageDetailTier
        let faceIndex: Int
        let textureId: UUID?
        let colorHash: Int
    }

    private struct FilamentFoliageBatchRecord {
        let entity: LPFilamentEntity
        let vertexBuffer: LPFilamentVertexBuffer
        let indexBuffer: LPFilamentIndexBuffer
        let instanceBuffer: LPFilamentInstanceBuffer
        let materialInstance: LPFilamentMaterialInstance
        let instanceCount: UInt32
        let textureId: UUID?
        var boundTextureId: UUID?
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
        private var terrainMetadata: WorldTerrainMetadata = .default
        private var terrainCompositionTexture: LPFilamentTexture?
        private var terrainDetailArray: LPFilamentTexture?
        private var terrainNormalArray: LPFilamentTexture?
        private var terrainMrArray: LPFilamentTexture?
        private var terrainArraySliceDimension: Int = 0
        private var terrainUploadedDiffuseIds: [UUID?] = [nil, nil, nil, nil]
        private var terrainUploadedNormalIds: [UUID?] = [nil, nil, nil, nil]
        private var terrainUploadedMrIds: [UUID?] = [nil, nil, nil, nil]
        private var terrainCompositionDirty: Bool = true
        private var terrainLastHeights: [Float] = []

        // CPU billboard particle simulator & Filament render pass (`particle.filamat`, `particle_add.filamat`)
        private let particleSimulator = WorldParticleSimulator()
        private var particleBatches: [WorldParticleBatchKey: FilamentParticleBatchRecord] = [:]
        private var particleQuadIndexBuffer: LPFilamentIndexBuffer?
        private let particleBatchQuadCapacity: Int = 512
        private var latestParticleEmitters: [WorldParticleEmitterSpec] = []

        // Six-category Beacons overlay pass (`beacon.filamat` vertical beams + `prim_blend` highlight boxes)
        private var beaconBeamEntities: [Int64: FilamentBeaconEntityRecord] = [:]
        private var beaconBoxEntities: [Int64: FilamentBeaconEntityRecord] = [:]
        private var beaconBeamVertexBuffer: LPFilamentVertexBuffer?
        private var beaconBeamIndexBuffer: LPFilamentIndexBuffer?
        private var beaconElapsedSeconds: Float = 0
        private var beaconsDirty: Bool = false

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
        /// Evicted-but-still-referenced textures awaiting a
        /// bounded re-resolve (session 1838).
        private var evictedTextureRequeue = EvictedTextureRequeueQueue()
        private let legacyBumpCache: FilamentLegacyBumpCache
        private var decodedDiffuseForBump: [UUID: (width: Int, height: Int, rgbaBytes: Data)] = [:]

        // Active dynamic entities & hardware-instanced foliage batches
        private var primEntities: [Int64: FilamentPrimEntityRecord] = [:]
        private var foliageBatches: [FilamentFoliageBatchKey: FilamentFoliageBatchRecord] = [:]
        private var punctualLightEntities: [Int64: LPFilamentEntity] = [:]
        private var appliedPunctualLightSpecs: [Int64: FilamentLightSpec] = [:]
        private var activeIndirectLight: LPFilamentIndirectLight?
        private var waterShadowSwitchState = WaterShadowSwitchState()

        // Frame pipeline coordinator (9 rendering modules + BackgroundFramePrepWorker + FilamentWorldPipeline)
        private let pipeline: FilamentFramePipelineCoordinator
        private let worldPipeline: FilamentWorldPipeline
        private lazy var reflectionsEngine = makeReflectionsEngine()
        private lazy var refractionPassEngine = makeRefractionPassEngine()
        private var flexibleElapsedSeconds: Float = 0
        private var freezeFrameClock = FreezeFrameClock()
        private var sceneResyncPendingWhileFrozen: Bool = false
        private var pendingFrozenParticleEmitters: [WorldParticleEmitter]?
        private var appliedLiveDofFocusDistanceMeters: Double?
        private var lastPublishedDofFocusDistanceMeters: Double?
        private var lastPublishedDofFocusNanos: Int64 = 0
        private var frameIndex: Int64 = 0
        private let flexiScratchBuffers = FlexiScratchBuffers()
        private var warmedMaterialMasks: [String: UInt32] = [:]
        private var appliedViewFogPlan: FilamentViewFogPlan?
        private var appliedColorGradingKey: ColorGradingBuildKey?
        private var lastGradingInputChangeNanos: Int64?
        private var appliedSunShadowActive: Bool?
        private var appliedSunShadowMapSize: Int = 0
        private var sculptRebuildNeeded: Bool = false
        private let processMemorySampler = ProcessMemoryFootprintSampler()
        private var lastDisplayLinkTimestamp: CFTimeInterval = 0
        private let targetFrameRate: Int = 60

        // SwapChain lifecycle & display link
        private weak var metalLayerView: FilamentMetalLayerView?
        private var displayLink: CADisplayLink?
        private lazy var displayLinkProxy = FilamentDisplayLinkProxy(engine: self)
        private let lifecycleHelper = WorldRenderLifecycleHelper()
        private var isDestroyed = false
        /// iOS memory-warning observer (mirror cycle 971);
        /// removed in `tearDown`. Nil on macOS, where the
        /// pressure signal is DispatchSource-based and the
        /// mac shell owns it (different parameters).
        private var memoryWarningObserver: NSObjectProtocol?
        private var isForegroundActive = true
        private var lastFrameTimestampNs: Int64 = 0
        private var lastFpsWindowTimestamp: CFTimeInterval = 0
        private var framesInCurrentWindow: Int = 0
        private var viewportDrawableSize = CGSize(width: 1, height: 1)
        private var lastAppliedFovDegrees: Double?
        private var projectorShadowMotionTracker = ProjectorShadowMotionPolicy.Tracker()
        private let scaledSceneCoordinator = WorldScaledSceneCoordinator()
        private var pickGeneration: UInt64 = 0
        private(set) var textureCompressionProfile: TextureCompressionProfile = .uncompressed
        private var retiredMaterialInstances: [LPFilamentMaterialInstance] = []
        private var destroyRefusalLogGate = DestroyRefusalLogGate()
        private let motionQueue = SceneDirtyMotionPolicy.BoundedMotionQueue()
        private var sceneVersionSplit = SceneDirtyMotionPolicy.VersionSplit()
        private var lastSyncedStructuralVersion: Int64 = -1
        private var forceStructuralSync = false
        private var primsByLocalId: [Int64: WorldRenderPrim] = [:]

        /// Caller-supplied unified-memory budget provider in bytes (defaults to
        /// `os_proc_available_memory()` on iOS; never substitutes `ProcessInfo.physicalMemory`).
        var memoryBudgetBytesProvider: (() -> Int64?)?

        /// Punctual lights fed by the session (synced through `SpotShadow`).
        var punctualLights: [FilamentLightSpec] = []

        /// Optional callback invoked on every rendered display frame with the monotonic
        /// frame timestamp (ns) so `ViewportVideoRecorder` can pace 24/30/60 FPS capture.
        var onVideoFrameTick: ((FilamentWorldRenderEngine, UInt64) -> Void)?

        private struct VideoCaptureTargetSlot {
            let pixelBuffer: CVPixelBuffer
            let cvMetalTexture: CVMetalTexture
            let renderTarget: LPFilamentRenderTarget
        }

        private var videoTextureCache: CVMetalTextureCache?
        private var videoCaptureTargets: [VideoCaptureTargetSlot] = []
        private var videoCaptureWidth: Int = 0
        private var videoCaptureHeight: Int = 0
        private var videoCaptureSlotCursor: Int = 0
        private var videoCaptureView: LPFilamentView?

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

            // 4. Probe hardware texture compression & create placeholder white textures
            let probedCompression = TextureCompressionProfile.select { format in
                createdBridge.isTextureFormatSupported(format.filamentInternalFormatName)
            }
            self.textureCompressionProfile = probedCompression
            let whitePixel = Data([255, 255, 255, 255])
            guard let tex2D = FilamentTextureUploads.upload2D(
                      bridge: createdBridge,
                      width: 1,
                      height: 1,
                      rgba: whitePixel,
                      generateMipmaps: false
                  ),
                  let cubeWhite = FilamentTextureUploads.createSolidWhiteCubemap(
                      bridge: createdBridge
                  ) else {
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
            self.legacyBumpCache = FilamentLegacyBumpCache(bridge: createdBridge)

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
            textureUploadDriver.compressionProfile = probedCompression
            #if os(iOS)
                memoryBudgetBytesProvider = {
                    let available = os_proc_available_memory()
                    return available > 0 ? Int64(available) : nil
                }
            #endif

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
            #if os(iOS)
                // Memory-pressure trigger for flush-gated
                // unused-texture eviction (cycle 971): the
                // app-level warning only trimmed shared-media
                // / grid-web caches; resident GPU textures
                // were never evicted under pressure.
                memoryWarningObserver = NotificationCenter.default.addObserver(
                    forName: UIApplication.didReceiveMemoryWarningNotification,
                    object: nil,
                    queue: .main
                ) { [weak self] _ in
                    self?.handleMemoryWarningEvictUnusedTextures()
                }
            #endif
        }

        deinit {
            tearDown()
        }

        /// iOS memory warning (mirror cycle 971): evict
        /// resident textures not resolved this frame through
        /// the cycle-968/969 flush gate. A flush timeout
        /// destroys nothing and preserves accounting (the
        /// next warning retries); textures resolved this
        /// frame are protected, so bound textures in active
        /// use survive. Evicted ids rebind to the white
        /// placeholder and re-upload from the CPU pool on
        /// the next resolve, same as admission evictions.
        private func handleMemoryWarningEvictUnusedTextures() {
            guard !isDestroyed else { return }
            textureUploadDriver.evictUnusedTextures(
                flushAndWait: { [weak self] in
                    guard let self, !self.isDestroyed else { return true }
                    return self.bridge.flushAndWait(
                        withTimeoutNs: UInt64(
                            SwapChainLifecycle.surfaceDestroyFlushTimeoutNs
                        )
                    )
                },
                destroy: { [weak self] id, texture in
                    guard let self else { return }
                    let referenced = self.rebindTextureReferences(
                        for: id, to: self.whiteTexture2D, enabled: false
                    )
                    self.evictedTextureRequeue.noteEvicted(
                        id: id, stillReferenced: referenced
                    )
                    self.bridge.destroy(texture)
                }
            )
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
            guard !isDestroyed else { return }
            let samplerMode: LPFilamentSamplerMode = RefractionMapSampler.wrapMode == .clampToEdge
                ? .clampLinear
                : .repeatLinear
            let waterInstances = [sharedInstances["water"], sharedInstances["water_lit"]].compactMap { $0 }
            let depthTex = (textureObj != nil) ? (pipeline.refractionPass?.depthTexture as? LPFilamentTexture) : nil
            for waterMi in waterInstances {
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
                if let depthTex {
                    bridge.setTexture(depthTex, samplerMode: .clampNearest, forParameter: "uRefractionDepthMap", on: waterMi)
                    bridge.setFloat(1.0, forParameter: "uUseRefractionDepth", on: waterMi)
                } else {
                    bridge.setTexture(whiteTexture2D, samplerMode: .clampNearest, forParameter: "uRefractionDepthMap", on: waterMi)
                    bridge.setFloat(0.0, forParameter: "uUseRefractionDepth", on: waterMi)
                }
            }
            if depthTex == nil {
                for record in particleBatches.values {
                    bridge.setTexture(whiteTexture2D, samplerMode: .clampNearest, forParameter: "uSceneDepthMap", on: record.materialInstance)
                    bridge.setFloat(0.0, forParameter: "uUseSceneDepth", on: record.materialInstance)
                }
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
            particleSimulator.setPaused(true)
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
            particleSimulator.setPaused(false)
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
            if let memoryWarningObserver {
                NotificationCenter.default.removeObserver(memoryWarningObserver)
                self.memoryWarningObserver = nil
            }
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
            onVideoFrameTick = nil
            releaseVideoCaptureTargets()

            // Unbind water env/refraction/depth maps and particle scene depth BEFORE
            // ReflectionsManager and RefractionPass destroy their GPU textures.
            for waterKey in ["water", "water_lit"] {
                if let waterMi = sharedInstances[waterKey] {
                    bridge.setTexture(whiteCubemap, samplerMode: .repeatLinear, forParameter: "uEnvironmentMap", on: waterMi)
                    bridge.setFloat(0, forParameter: "uUseEnvironmentMap", on: waterMi)
                    bridge.setTexture(whiteTexture2D, samplerMode: .clampLinear, forParameter: RefractionMapSampler.uniformName, on: waterMi)
                    bridge.setFloat(0, forParameter: "uUseRefraction", on: waterMi)
                    bridge.setTexture(whiteTexture2D, samplerMode: .clampNearest, forParameter: "uRefractionDepthMap", on: waterMi)
                    bridge.setFloat(0, forParameter: "uUseRefractionDepth", on: waterMi)
                }
            }
            for record in particleBatches.values {
                bridge.setTexture(whiteTexture2D, samplerMode: .clampNearest, forParameter: "uSceneDepthMap", on: record.materialInstance)
                bridge.setFloat(0, forParameter: "uUseSceneDepth", on: record.materialInstance)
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

            // Remove and destroy dynamic prim, instanced foliage, & light entities
            for record in primEntities.values {
                destroyPrimEntityRecord(record)
            }
            primEntities.removeAll()
            destroyFoliageBatches()

            // Destroy HUD overlay entities before cached per-prim geometry buffers
            for record in hudEntities.values {
                destroyHudEntityRecord(record)
            }
            hudEntities.removeAll()

            // Destroy particle pass batches & shared quad index buffer
            destroyParticleResources()
            // Destroy beacon beam & highlight box overlay entities and shared beam mesh
            destroyBeaconResources()

            // Destroy terrain PBR texture arrays and composition map
            if let compTex = terrainCompositionTexture {
                bridge.destroy(compTex)
                terrainCompositionTexture = nil
            }
            if let detailArr = terrainDetailArray {
                bridge.destroy(detailArr)
                terrainDetailArray = nil
            }
            if let normalArr = terrainNormalArray {
                bridge.destroy(normalArr)
                terrainNormalArray = nil
            }
            if let mrArr = terrainMrArray {
                bridge.destroy(mrArr)
                terrainMrArray = nil
            }

            // Destroy cached per-prim geometry buffers
            primMeshCache.clear { [bridge] sub in
                guard !sub.isFallbackCube else { return }
                bridge.destroy(sub.vertexBuffer)
                bridge.destroy(sub.indexBuffer)
            }

            // Destroy streamed 2D GPU textures and legacy bump normal map cache
            legacyBumpCache.destroy()
            decodedDiffuseForBump.removeAll()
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
            for key in ["water", "water_lit", "underwater"] {
                if let mi = sharedInstances.removeValue(forKey: key) {
                    bridge.destroy(mi)
                }
            }
            for mi in sharedInstances.values {
                bridge.destroy(mi)
            }
            sharedInstances.removeAll()
            reclaimRetiredMaterialInstances(forceAll: true)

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
            destroy()
            bridge.destroy(scene)

            _ = bridge.flushAndWait(withTimeoutNs: UInt64(SwapChainLifecycle.surfaceDestroyFlushTimeoutNs))
            swapChainPolicy.destroyAll()
            bridge.destroyEngine()
        }

        /// Clears view color grading before destroying the grading object and
        /// the Filament view (`FilamentUploadGradingPolicy.destroySteps`).
        func destroy() {
            var view = ColorGradingViewProxy(bridge: bridge, view: mainView)
            view.colorGrading = nil
            destroyColorGrading(on: mainView)
            destroyView(mainView)
        }

        private func destroyColorGrading(on view: LPFilamentView) {
            bridge.destroyColorGrading(on: view)
        }

        private func destroyView(_ view: LPFilamentView) {
            bridge.destroy(view)
        }

        override func syncScene(prims: [WorldRenderPrim], wornHuds: [WorldHudRef]) {
            super.syncScene(prims: prims, wornHuds: wornHuds)
            guard !isDestroyed else { return }
            sceneVersionSplit.applyStructuralMutator()
            primsByLocalId = Dictionary(uniqueKeysWithValues: scenePrims.map { ($0.localId, $0) })
            motionQueue.clear()
            if isFreezeFrameActive {
                sceneResyncPendingWhileFrozen = true
                hudEntitiesDirty = true
                return
            }
            pipeline.syncScenePrims(scenePrims)
            rebuildPrimEntities(from: scenePrims)
            lastSyncedStructuralVersion = sceneVersionSplit.structuralVersion
            hudEntitiesDirty = true
        }

        override func syncLiveScene(_ snapshot: WorldLiveSceneSnapshot) {
            super.syncLiveScene(snapshot)
            guard !isDestroyed else { return }
            if lastSyncChangedPrims {
                sceneVersionSplit.applyStructuralMutator()
                primsByLocalId = Dictionary(uniqueKeysWithValues: scenePrims.map { ($0.localId, $0) })
                motionQueue.clear()
            }
            if snapshot.terrainMetadata != terrainMetadata {
                terrainMetadata = snapshot.terrainMetadata
                terrainCompositionDirty = true
            }
            if !snapshot.terrainHeights.isEmpty {
                if snapshot.terrainHeights != terrainLastHeights {
                    terrainLastHeights = snapshot.terrainHeights
                    terrainCompositionDirty = true
                }
                rebuildTerrainBuffersIfNeeded(
                    heights: snapshot.terrainHeights,
                    waterHeight: snapshot.waterState.waterHeight
                )
            }
            updateTerrainCompositionIfNeeded()
            pumpTerrainPbrTextures()
            latestParticleEmitters = snapshot.particleEmitters
            beaconsDirty = true
            updateWaterHeight(snapshot.waterState.waterHeight)
            if isFreezeFrameActive {
                pendingFrozenParticleEmitters = snapshot.particleEmitters
                if lastSyncChangedPrims {
                    sceneResyncPendingWhileFrozen = true
                }
                if lastSyncChangedHuds || lastSyncChangedPrims {
                    hudEntitiesDirty = true
                }
                return
            }
            particleSimulator.syncEmitters(snapshot.particleEmitters)
            if lastSyncChangedPrims {
                pipeline.syncScenePrims(scenePrims)
                rebuildPrimEntities(from: scenePrims)
                lastSyncedStructuralVersion = sceneVersionSplit.structuralVersion
            }
            if lastSyncChangedHuds || lastSyncChangedPrims {
                hudEntitiesDirty = true
            }
        }

        /// Applies an incremental motion packet using `SceneDirtyMotionPolicy`:
        /// texture-free motion bumps only `version` (not `structuralVersion`) and
        /// queues root + linkset descendants for O(k) transform patching.
        func applyMotionUpdate(
            movedRootIds: [Int64],
            updatedPrims: [Int64: WorldRenderPrim],
            childrenByParent: [Int64: [Int64]] = [:],
            hasTextureChange: Bool = false
        ) {
            guard !isDestroyed, !movedRootIds.isEmpty else { return }
            let isStructural = SceneDirtyMotionPolicy.packetIsStructural(
                hasFull: false,
                hasRemovedKilled: false,
                hasTextureBearingMotion: hasTextureChange
            )
            sceneVersionSplit.applyPacket(structuralChanged: isStructural)
            for (localId, prim) in updatedPrims {
                primsByLocalId[localId] = prim
            }
            for rootId in movedRootIds {
                let expanded = SceneDirtyMotionPolicy.motionExpansion(
                    root: rootId,
                    children: childrenByParent
                )
                motionQueue.addAll(expanded)
            }
        }

        override func selectHud(localId: Int64?) {
            super.selectHud(localId: localId)
            hudEntitiesDirty = true
        }

        override func bringHudToFront(localId: Int64) {
            super.bringHudToFront(localId: localId)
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

        override func setHudSuppressedByUser(_ suppressed: Bool) {
            guard hudLayout.suppressedByUser != suppressed else { return }
            super.setHudSuppressedByUser(suppressed)
            hudEntitiesDirty = true
        }

        override func setHudSuppressedByMouselook(_ suppressed: Bool) {
            guard hudLayout.suppressedByMouselook != suppressed else { return }
            super.setHudSuppressedByMouselook(suppressed)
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

        /// Releases reusable IOSurface-backed video capture targets and view.
        func releaseVideoCaptureTargets() {
            if let view = videoCaptureView {
                bridge.setRenderTarget(nil, on: view)
                bridge.destroy(view)
                videoCaptureView = nil
            }
            for slot in videoCaptureTargets {
                bridge.destroy(slot.renderTarget)
            }
            videoCaptureTargets.removeAll()
            videoCaptureWidth = 0
            videoCaptureHeight = 0
            videoCaptureSlotCursor = 0
            if let cache = videoTextureCache {
                CVMetalTextureCacheFlush(cache, 0)
            }
        }

        /// Renders a HUD-free (or optionally HUD-inclusive) 3D frame directly into a
        /// reusable IOSurface-backed `CVPixelBuffer` via `CVMetalTextureCache` with zero
        /// CPU `readPixels` copies, ready for `VTCompressionSession`.
        ///
        /// Enforces `SnapshotRecordingConsentEvaluator` on every pass so muted avatars
        /// stay hidden and opted-out avatars never leak full meshes or name tags.
        func renderVideoFrame(
            width: Int,
            height: Int,
            optedOutAvatarLocalIds: Set<Int64> = [],
            mutedAvatarLocalIds: Set<Int64> = [],
            includeHuds: Bool = false
        ) -> CVPixelBuffer? {
            guard !isDestroyed, isForegroundActive, width >= 2, height >= 2 else { return nil }
            guard ensureVideoCaptureTargets(width: width, height: height),
                  !videoCaptureTargets.isEmpty,
                  let captureView = videoCaptureView else {
                return nil
            }

            let slot = videoCaptureTargets[videoCaptureSlotCursor % videoCaptureTargets.count]
            videoCaptureSlotCursor = (videoCaptureSlotCursor + 1) % videoCaptureTargets.count

            let pose = cameraPose
            let previousAspect = max(
                Double(viewportDrawableSize.width) / max(Double(viewportDrawableSize.height), 1.0),
                0.1
            )
            let captureAspect = max(Double(width) / max(Double(height), 1.0), 0.1)

            // Enforce SnapshotRecordingConsentEvaluator during every video and replay render pass.
            var temporarilyHiddenEntities: [LPFilamentEntity] = []
            for (localId, record) in primEntities where record.isAvatar {
                let isSelf = (selfAvatarLocalId != nil && localId == selfAvatarLocalId)
                let isMuted = mutedAvatarLocalIds.contains(localId)
                let consent: Bool? = optedOutAvatarLocalIds.contains(localId) ? false : nil
                let decision = SnapshotRecordingConsentEvaluator.avatarRenderDecision(
                    recordingConsent: consent,
                    isSelf: isSelf,
                    isMuted: isMuted
                )
                // Hide muted avatars and suppress opted-out avatars' full meshes so
                // neither muted nor opted-out avatars leak full geometry into video/replay.
                if decision == .hidden || decision == .silhouette {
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
            }

            bridge.setScene(scene, on: captureView)
            bridge.setCamera(camera, on: captureView)
            bridge.setRenderTarget(slot.renderTarget, on: captureView)
            bridge.setViewportX(0, y: 0, width: UInt32(width), height: UInt32(height), on: captureView)
            bridge.setPostProcessingEnabled(true, on: captureView)
            let effectiveShadowDetail = GltfPbrShadowPolicy.effectiveSelectedDetail(appliedGraphicsSettings.shadowDetail)
            bridge.setShadowingEnabled(effectiveShadowDetail > 0 && !currentLowPowerMode(), on: captureView)

            bridge.setProjectionFovDegrees(
                Double(pose.fovDegrees),
                aspect: captureAspect,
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

            bridge.renderStandaloneView(captureView)

            if includeHuds && hudLayout.hasVisibleHuds && !hudEntities.isEmpty,
               let hudCaptureView = bridge.createView() {
                defer {
                    bridge.setRenderTarget(nil, on: hudCaptureView)
                    bridge.destroy(hudCaptureView)
                }
                let frustum = WorldHudMath.orthoFrustum(aspect: Float(captureAspect), layout: hudLayout)
                bridge.setOrthographicProjectionLeft(
                    Double(frustum.left),
                    right: Double(frustum.right),
                    bottom: Double(frustum.bottom),
                    top: Double(frustum.top),
                    near: Double(frustum.near),
                    far: Double(frustum.far),
                    on: hudCamera
                )
                bridge.setScene(hudScene, on: hudCaptureView)
                bridge.setCamera(hudCamera, on: hudCaptureView)
                bridge.setBlendMode(.translucent, on: hudCaptureView)
                bridge.setPostProcessingEnabled(false, on: hudCaptureView)
                bridge.setRenderTarget(slot.renderTarget, on: hudCaptureView)
                bridge.setViewportX(0, y: 0, width: UInt32(width), height: UInt32(height), on: hudCaptureView)
                bridge.renderStandaloneView(hudCaptureView)
            }

            return slot.pixelBuffer
        }

        private func ensureVideoCaptureTargets(width: Int, height: Int) -> Bool {
            if videoCaptureWidth == width,
               videoCaptureHeight == height,
               !videoCaptureTargets.isEmpty,
               videoCaptureView != nil {
                return true
            }

            releaseVideoCaptureTargets()

            if videoTextureCache == nil {
                guard let device = MTLCreateSystemDefaultDevice() else { return false }
                var cache: CVMetalTextureCache?
                let status = CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, device, nil, &cache)
                guard status == kCVReturnSuccess, let createdCache = cache else { return false }
                videoTextureCache = createdCache
            }

            guard let cache = videoTextureCache,
                  let captureView = bridge.createView() else {
                return false
            }

            let pixelBufferAttrs: [CFString: Any] = [
                kCVPixelBufferCGImageCompatibilityKey: true,
                kCVPixelBufferCGBitmapContextCompatibilityKey: true,
                kCVPixelBufferMetalCompatibilityKey: true,
                kCVPixelBufferIOSurfacePropertiesKey: [:] as [String: Any],
            ]

            var slots: [VideoCaptureTargetSlot] = []
            let ringCount = 3
            for _ in 0 ..< ringCount {
                var pixelBufferOut: CVPixelBuffer?
                let pbStatus = CVPixelBufferCreate(
                    kCFAllocatorDefault,
                    width,
                    height,
                    kCVPixelFormatType_32BGRA,
                    pixelBufferAttrs as CFDictionary,
                    &pixelBufferOut
                )
                guard pbStatus == kCVReturnSuccess, let pixelBuffer = pixelBufferOut else {
                    for slot in slots {
                        bridge.destroy(slot.renderTarget)
                    }
                    bridge.destroy(captureView)
                    return false
                }

                var cvTexOut: CVMetalTexture?
                let texStatus = CVMetalTextureCacheCreateTextureFromImage(
                    kCFAllocatorDefault,
                    cache,
                    pixelBuffer,
                    nil,
                    .bgra8Unorm,
                    width,
                    height,
                    0,
                    &cvTexOut
                )
                guard texStatus == kCVReturnSuccess,
                      let cvMetalTexture = cvTexOut,
                      let mtlTexture = CVMetalTextureGetTexture(cvMetalTexture),
                      let renderTarget = bridge.createRenderTarget(
                          withExternalMetalTexture: mtlTexture,
                          width: UInt32(width),
                          height: UInt32(height)
                      ) else {
                    for slot in slots {
                        bridge.destroy(slot.renderTarget)
                    }
                    bridge.destroy(captureView)
                    return false
                }

                slots.append(
                    VideoCaptureTargetSlot(
                        pixelBuffer: pixelBuffer,
                        cvMetalTexture: cvMetalTexture,
                        renderTarget: renderTarget
                    )
                )
            }

            videoCaptureTargets = slots
            videoCaptureWidth = width
            videoCaptureHeight = height
            videoCaptureSlotCursor = 0
            videoCaptureView = captureView
            return true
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
            if let memoryBudgetBytes = memoryBudgetBytesProvider?(), memoryBudgetBytes > 0 {
                textureUploadDriver.resourcePool.updateVramBudgetMb(
                    clamped.vramBudgetMb,
                    memoryBudgetBytes: memoryBudgetBytes
                )
            } else {
                textureUploadDriver.resourcePool.updateVramBudgetMb(clamped.vramBudgetMb)
            }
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
            let pose = cameraPose
            let autoDistance = CinematicLookState.computeAutoFocusDistanceMeters(
                eyeX: Double(pose.eye.x),
                eyeY: Double(pose.eye.y),
                eyeZ: Double(pose.eye.z),
                centerX: Double(pose.center.x),
                centerY: Double(pose.center.y),
                centerZ: Double(pose.center.z),
                fallbackMeters: cinematicLook.focusDistanceMeters
            )
            let resolvedFocus = CinematicLookState.resolveLiveFocusDistanceMeters(
                look: cinematicLook,
                cameraTargetDistanceMeters: autoDistance
            )
            bridge.setDepthOfFieldEnabled(
                effectiveDepthOfFieldEnabled,
                cocScale: Float(cinematicLook.circleOfConfusion),
                focusDistance: Float(resolvedFocus),
                on: mainView,
                camera: camera
            )
            appliedLiveDofFocusDistanceMeters = resolvedFocus
        }

        private func updateLiveDepthOfFieldFocus(pose: WorldEngineCameraPose, nowNanos: Int64) {
            let autoDistance = CinematicLookState.computeAutoFocusDistanceMeters(
                eyeX: Double(pose.eye.x),
                eyeY: Double(pose.eye.y),
                eyeZ: Double(pose.eye.z),
                centerX: Double(pose.center.x),
                centerY: Double(pose.center.y),
                centerZ: Double(pose.center.z),
                fallbackMeters: cinematicLook.focusDistanceMeters
            )
            let targetFocus = CinematicLookState.resolveLiveFocusDistanceMeters(
                look: cinematicLook,
                cameraTargetDistanceMeters: autoDistance
            )
            if effectiveDepthOfFieldEnabled,
               CinematicLookState.shouldUpdateLiveFocusDistance(
                   appliedMeters: appliedLiveDofFocusDistanceMeters,
                   targetMeters: targetFocus,
                   thresholdMeters: CinematicLookState.dofFocusUpdateThresholdMeters
               ) {
                bridge.setFocusDistance(Float(targetFocus), on: camera)
                appliedLiveDofFocusDistanceMeters = targetFocus
            }
            if CinematicLookState.shouldPublishLiveFocusReadout(
                publishedMeters: lastPublishedDofFocusDistanceMeters,
                targetMeters: targetFocus,
                lastPublishNanos: lastPublishedDofFocusNanos,
                nowNanos: nowNanos,
                minDeltaMeters: CinematicLookState.dofReadoutPublishThresholdMeters,
                minIntervalNanos: CinematicLookState.dofReadoutPublishMinIntervalNanos
            ) {
                lastPublishedDofFocusDistanceMeters = targetFocus
                lastPublishedDofFocusNanos = nowNanos
                onLiveDofFocusDistanceChanged?(targetFocus)
            }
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
            lastDisplayLinkTimestamp = 0
            framePacingTelemetry.resetWindow()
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

        override func updateInspectionOverlays(
            highlightTransparent: Bool,
            beacons: BeaconOverlaySettings
        ) {
            let highlightChanged = (highlightTransparent != highlightTransparentEnabled)
            let beaconsChanged = (beacons != beaconSettings)
            super.updateInspectionOverlays(
                highlightTransparent: highlightTransparent,
                beacons: beacons
            )
            guard !isDestroyed else { return }
            if highlightChanged {
                resyncPrimMaterialsForHighlightTransparent()
            }
            if beaconsChanged {
                beaconsDirty = true
                if !beacons.hasActiveBeacon {
                    clearBeaconEntities()
                }
            }
        }

        private func ensureMaterialLoaded(_ name: String) -> LPFilamentMaterial? {
            if let existing = loadedMaterials[name] {
                return existing
            }
            guard !isDestroyed else { return nil }
            guard let pkg = try? FilamentMaterialCatalog.loadPrecompiledBundle(
                      name: name,
                      from: materialBundle
                  ),
                  let created = try? bridge.createMaterial(withPackageData: pkg.data) else {
                return nil
            }
            loadedMaterials[name] = created
            warmUpMaterial(created, name: name, highPriority: false)
            return created
        }

        private func resolveCanonicalPrimMaterial(
            appearance: WorldPrimFaceAppearance,
            isMirror: Bool = false
        ) -> (
            material: LPFilamentMaterial,
            shaderPath: String,
            isUnlit: Bool,
            isBlend: Bool,
            isMasked: Bool,
            allowLitBlend: Bool
        )? {
            let thermalTier = currentThermalHeadroomTier()
            let budgetTier = currentAdaptiveBudgetTier()
            let blendDecision = LitBlendMaterialPolicy.allowLitBlend(
                lowPowerMode: currentLowPowerMode(),
                conserveTier: budgetTier == .conserve,
                thermalThrottled: thermalTier == .throttled
            )
            let allowLitBlend = blendDecision.allowed && !isConserveThermalOrPowerActive()
            let alpha = Double(appearance.color.w)
            let isMasked = appearance.alphaMode == .mask
            let isBlended = appearance.alphaMode == .blend || (!isMasked && alpha < 0.99)
            let resolvedAlpha: LitBlendMaterialPolicy.ResolvedAlphaKind = isMasked
                ? .mask
                : (isBlended ? .blend : .opaque)
            if LitBlendMaterialPolicy.shouldHighlightTransparentFace(
                   highlightTransparent: highlightTransparentEnabled,
                   hud: false,
                   isMirror: isMirror,
                   faceAlpha: appearance.color.w,
                   resolvedAlpha: resolvedAlpha,
                   fullbright: appearance.fullbright,
                   glow: appearance.glow,
                   allowLitBlend: allowLitBlend
               ),
               let highlightMat = ensureMaterialLoaded(LitBlendMaterialPolicy.highlightTransparentShaderPath) {
                return (
                    highlightMat,
                    LitBlendMaterialPolicy.highlightTransparentShaderPath,
                    true,
                    true,
                    false,
                    allowLitBlend
                )
            }
            let faceShader = LitBlendMaterialPolicy.selectFaceShader(
                resolvedAlpha: resolvedAlpha,
                fullbright: appearance.fullbright,
                glow: appearance.glow,
                hud: false,
                allowLitBlend: allowLitBlend
            )
            let litAlphaMode: LitBlendMaterialPolicy.AlphaMode
            switch appearance.alphaMode {
            case .opaque: litAlphaMode = .opaque
            case .mask: litAlphaMode = .mask
            case .blend: litAlphaMode = .blend
            }
            let litVariant = LitBlendMaterialPolicy.litVariant(
                fullbright: appearance.fullbright,
                blend: isBlended,
                alphaMode: litAlphaMode,
                colorAlpha: appearance.color.w,
                glow: appearance.glow,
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
                let resolvedMasked = (materialName == LitBlendMaterialPolicy.FaceShader.maskedLit.rawValue)
                return (mat, materialName, isUnlit, faceShader.isTransparent, resolvedMasked, allowLitBlend)
            }
            if materialName == LitBlendMaterialPolicy.FaceShader.blendLit.rawValue,
               let blendFallback = loadedMaterials[LitBlendMaterialPolicy.FaceShader.unlitBlend.rawValue] {
                return (
                    blendFallback,
                    LitBlendMaterialPolicy.FaceShader.unlitBlend.rawValue,
                    true,
                    true,
                    false,
                    allowLitBlend
                )
            }
            if let fallback = loadedMaterials[PbrCoreMaterial.primLit.rawValue] ?? loadedMaterials[PbrCoreMaterial.prim.rawValue] {
                let fallbackName = loadedMaterials[PbrCoreMaterial.primLit.rawValue] != nil
                    ? PbrCoreMaterial.primLit.rawValue
                    : PbrCoreMaterial.prim.rawValue
                return (fallback, fallbackName, loadedMaterials[PbrCoreMaterial.primLit.rawValue] == nil, false, false, allowLitBlend)
            }
            return nil
        }

        /// Swaps material instances in-place on affected world prim faces when Highlight
        /// Transparent toggles, without rebuilding entities or geometry buffers.
        private func resyncPrimMaterialsForHighlightTransparent() {
            guard !primEntities.isEmpty else { return }
            let primsByLocalId = Dictionary(uniqueKeysWithValues: scenePrims.map { ($0.localId, $0) })
            let cameraPosition = cameraPose.eye
            for (localId, var record) in primEntities {
                guard !record.isAvatar, let prim = primsByLocalId[localId] else { continue }
                let diff = prim.position - cameraPosition
                let distSq = simd_length_squared(diff)
                let priorityTier = distSq < 400.0 ? TexturePriorityTier.worldNear : TexturePriorityTier.worldDistant
                var didMutate = false
                for idx in record.submeshes.indices {
                    let sub = record.submeshes[idx]
                    let appearance = prim.appearance(forFace: sub.faceIndex)
                    guard let resolved = resolveCanonicalPrimMaterial(
                        appearance: appearance,
                        isMirror: prim.isMirror
                    ) else { continue }
                    let shaderChanged = sub.appliedShaderPath != resolved.shaderPath
                    let blendTierChanged = LitBlendMaterialPolicy.needsResync(
                        appliedAllowLitBlend: sub.appliedAllowLitBlend,
                        currentAllowLitBlend: resolved.allowLitBlend,
                        appliedShaderPath: sub.appliedShaderPath
                    )
                    guard shaderChanged || blendTierChanged,
                          let newMi = bridge.createMaterialInstance(
                              from: resolved.material,
                              name: "prim_\(localId)_f\(sub.faceIndex)_\(resolved.shaderPath)"
                          ) else {
                        continue
                    }
                    let tex = resolveGpuTexture(id: appearance.textureId, priorityTier: priorityTier, distanceSq: distSq)
                    let normTex = resolveGpuTexture(id: appearance.normalTextureId, priorityTier: priorityTier, distanceSq: distSq)
                    let mrTex = resolveGpuTexture(id: appearance.metallicRoughnessTextureId, priorityTier: priorityTier, distanceSq: distSq)
                    let emTex = resolveGpuTexture(id: appearance.emissiveTextureId, priorityTier: priorityTier, distanceSq: distSq)
                    let useUnlit = resolved.isUnlit || (loadedMaterials["prim_lit"] == nil)
                    applyRigidMaterialParameters(
                        on: newMi,
                        appearance: appearance,
                        texture: tex,
                        normalTexture: normTex,
                        metallicRoughnessTexture: mrTex,
                        emissiveTexture: emTex,
                        isUnlit: useUnlit,
                        isBlend: resolved.isBlend,
                        isMasked: resolved.isMasked
                    )
                    bridge.setMaterialInstance(newMi, atPrimitiveIndex: 0, on: sub.entity)
                    bridge.destroy(sub.materialInstance)
                    record.submeshes[idx].materialInstance = newMi
                    record.submeshes[idx].isUnlit = useUnlit
                    record.submeshes[idx].isBlend = resolved.isBlend
                    record.submeshes[idx].isMasked = resolved.isMasked
                    record.submeshes[idx].appliedShaderPath = resolved.shaderPath
                    record.submeshes[idx].appliedAllowLitBlend = resolved.allowLitBlend
                    didMutate = true
                }
                if didMutate {
                    primEntities[localId] = record
                }
            }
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

            let policyCurve: FilamentUploadGradingPolicy.ToneMapperCurve
            switch cinematicLook.toneMapper {
            case .neutral: policyCurve = .neutral
            case .aces: policyCurve = .aces
            case .filmic: policyCurve = .filmic
            case .linear: policyCurve = .linear
            }
            let toneMapperName = FilamentUploadGradingPolicy.toneMapper(for: policyCurve)
            let bridgeToneMapper: LPFilamentToneMapper
            switch toneMapperName {
            case "ToneMapper.ACES": bridgeToneMapper = .ACES
            case "ToneMapper.Filmic": bridgeToneMapper = .filmic
            case "ToneMapper.Linear": bridgeToneMapper = .linear
            default: bridgeToneMapper = .linear
            }
            let bridgeQuality: LPFilamentColorGradingQuality
            switch effectiveQuality {
            case .medium: bridgeQuality = .medium
            case .high: bridgeQuality = .high
            case .ultra: bridgeQuality = .ultra
            }
            var gradingBuilder = FilamentColorGradingBuilder()
            gradingBuilder.toneMapper(bridgeToneMapper).apply(
                bridge: bridge,
                key: resolvedKey,
                quality: bridgeQuality,
                on: mainView
            )
            appliedColorGradingKey = resolvedKey
        }

        private func applyViewFog(pose: WorldEngineCameraPose) {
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

        private func updateFlexiblePrims(pose: WorldEngineCameraPose) {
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
                    self.warmUpMaterial(createdMaterial, name: name, highPriority: false)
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

            let frameStartUptimeNs = Int64(DispatchTime.now().uptimeNanoseconds)
            let nowNs = Int64(link.timestamp * 1_000_000_000.0)
            let frameDeltaNs: Int64
            if lastDisplayLinkTimestamp > 0, link.timestamp > lastDisplayLinkTimestamp {
                frameDeltaNs = Int64((link.timestamp - lastDisplayLinkTimestamp) * 1_000_000_000.0)
            } else if lastFrameTimestampNs > 0, nowNs > lastFrameTimestampNs {
                frameDeltaNs = nowNs - lastFrameTimestampNs
            } else {
                frameDeltaNs = 0
            }
            lastDisplayLinkTimestamp = link.timestamp

            let targetIntervalNs: Int64
            if link.targetTimestamp > link.timestamp {
                targetIntervalNs = Int64((link.targetTimestamp - link.timestamp) * 1_000_000_000.0)
            } else {
                targetIntervalNs = Int64(1_000_000_000 / max(targetFrameRate, 1))
            }

            let dt = SwapChainFrameGate.windowFrameDt(lastFrameNs: lastFrameTimestampNs, frameNs: nowNs)
            lastFrameTimestampNs = nowNs
            let frozen = isFreezeFrameActive
            let simDt = freezeFrameClock.advance(dtSeconds: Float(dt), frozen: frozen)
            if freezeFrameClock.consumeResumeEdge(frozen: frozen), sceneResyncPendingWhileFrozen {
                sceneResyncPendingWhileFrozen = false
                if let pendingEmitters = pendingFrozenParticleEmitters {
                    pendingFrozenParticleEmitters = nil
                    particleSimulator.syncEmitters(pendingEmitters)
                }
                pipeline.syncScenePrims(scenePrims)
                rebuildPrimEntities(from: scenePrims)
                lastSyncedStructuralVersion = sceneVersionSplit.structuralVersion
                motionQueue.clear()
                hudEntitiesDirty = true
            }
            flexibleElapsedSeconds = freezeFrameClock.elapsedSeconds
            frameIndex &+= 1

            let syncStartNs = Int64(DispatchTime.now().uptimeNanoseconds)

            // Residency frame (session 1835): used-this-frame
            // means resolved/uploaded during this tick, so
            // the upload driver's budget eviction has real
            // LRU victims. Unused-eviction is deliberately
            // not driven per frame (resolves are rebuild-
            // time, not per-frame binds).
            textureUploadDriver.beginResidencyFrame()

            // Pump bounded streamed 2D texture uploads on the main/Filament thread
            pumpAndUploadTextures()

            // Requeue-on-evict (session 1838): re-resolve a
            // bounded number of evicted-but-referenced
            // textures per frame at distant priority. The
            // streamer dedupes, a pooled CPU entry re-uploads
            // without a refetch, and onInstalled rebinds the
            // records that were left on white.
            for evictedId in evictedTextureRequeue.drain(maxCount: 2) {
                _ = resolveGpuTexture(
                    id: evictedId,
                    priorityTier: TexturePriorityTier.worldDistant,
                    distanceSq: 10_000
                )
            }

            // Pump sculpt-map texture decoding into WaterPrimMeshSupply
            pumpSculptTextureDecodes()
            if sculptRebuildNeeded {
                sculptRebuildNeeded = false
                forceStructuralSync = true
            }

            // Drain incremental motion queue and decide structural sync vs O(k) transform patch
            if !frozen {
                let motionBatch = motionQueue.drain()
                let frameAction = SceneDirtyMotionPolicy.filamentFrame(
                    structuralChanged: sceneVersionSplit.structuralVersion != lastSyncedStructuralVersion,
                    forceSync: forceStructuralSync,
                    motionOverflowed: motionBatch.overflowed,
                    motionCount: motionBatch.localIds.count,
                    syncGateAllows: true
                )
                switch frameAction {
                case .structuralSync:
                    forceStructuralSync = false
                    rebuildPrimEntities(from: scenePrims)
                    lastSyncedStructuralVersion = sceneVersionSplit.structuralVersion
                case .patchMotion:
                    patchMovedPrimTransforms(localIds: motionBatch.localIds)
                case .idle:
                    break
                }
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
                let workNs = max(Int64(DispatchTime.now().uptimeNanoseconds) - frameStartUptimeNs, 0)
                framePacingTelemetry.recordSkippedFrame(
                    targetFrameIntervalNanos: targetIntervalNs,
                    workNanos: workNs
                )
                return
            }
            defer {
                bridge.endFrame()
            }

            // Advance avatar locomotion (paused while Freeze Frame is active)
            if !frozen, let locomotion = locomotionProvider?() {
                updateMovementStep(locomotion: locomotion, dt: simDt)
            }

            // Update Filament camera projection & lookAt
            let pose = cameraPose
            updateCameraInsideAlphaVisibility(pose: pose)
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

            // Live camera-target DoF focus distance update without rebuilding color-grading LUTs
            updateLiveDepthOfFieldFocus(pose: pose, nowNanos: nowNs)

            // Step per-avatar poses, CPU-reskinning, and flexible prims (paused while frozen)
            let avatarSkinStartNs = Int64(DispatchTime.now().uptimeNanoseconds)
            if !frozen {
                stepAvatarPoses(dt: simDt, cameraPosition: pose.eye)
                reskinActiveRiggedEntitiesIfNeeded(cameraPosition: pose.eye)
            }
            let avatarSkinPart1EndNs = Int64(DispatchTime.now().uptimeNanoseconds)
            if !frozen {
                updateFlexiblePrims(pose: pose)
            }

            // Apply Z-up-safe atmospheric view fog
            applyViewFog(pose: pose)

            let mergedLights = effectivePunctualLights(worldLights: punctualLights)

            // Execute the 9-module frame pipeline coordinator (simDt == 0 freezes water/weather time)
            let step = pipeline.stepFrame(
                dt: simDt,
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

            // Apply MeshSkinner pre-flattened joint palettes to visible skinned avatars
            let bonePaletteStartNs = Int64(DispatchTime.now().uptimeNanoseconds)
            for (localId, flatPalette) in step.avatarJointPalettes {
                if let record = primEntities[localId], record.isAvatar {
                    let boneCount = UInt(flatPalette.count / 16)
                    flatPalette.withUnsafeBufferPointer { ptr in
                        if let base = ptr.baseAddress, boneCount > 0 {
                            for sub in record.submeshes where sub.isSkinned {
                                bridge.setBonesWithColumnMajorMatrices(base, count: boneCount, on: sub.entity)
                            }
                        }
                    }
                }
            }
            let bonePaletteEndNs = Int64(DispatchTime.now().uptimeNanoseconds)

            // Apply sun CSM & SpotShadow punctual lights
            applyLighting(step: step)

            // Apply WeatherPrecipMaterial uniforms
            applyWeatherUniforms(step: step)

            // Update PBR terrain layers & CPU billboard particle pass (simDt == 0 freezes particle integration)
            pumpTerrainPbrTextures()
            updateParticles(dt: simDt, pose: pose)
            updateBeaconOverlays(dt: Float(dt))
            let swapPhaseStartNs = Int64(DispatchTime.now().uptimeNanoseconds)

            // Render half-res RefractionPass BEFORE the main View
            pipeline.refractionPass?.render()

            // Render main View
            bridge.renderView(mainView)
            let uiPassStartNs = Int64(DispatchTime.now().uptimeNanoseconds)

            // Render translucent orthographic HUD View immediately after main View
            let hudDrawnCount: Int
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
                hudDrawnCount = hudEntities.count
            } else {
                hudDrawnCount = 0
            }
            let uiPassEndNs = Int64(DispatchTime.now().uptimeNanoseconds)
            hasRenderedFirstFrame = true

            // Record rolling frame pacing, phase timings, draw load, and GPU/process memory
            let avatarSkinNanos = max(avatarSkinPart1EndNs - avatarSkinStartNs, 0)
                + max(bonePaletteEndNs - bonePaletteStartNs, 0)
            let totalPreRenderNanos = max(swapPhaseStartNs - syncStartNs, 0)
            let syncNanos = max(totalPreRenderNanos - avatarSkinNanos, 0)
            let swapNanos = max(uiPassStartNs - swapPhaseStartNs, 0)
            let uiNanos = max(uiPassEndNs - uiPassStartNs, 0)

            var frameDrawCalls = 2 + hudDrawnCount // terrain + region water + HUD quads
            var frameTriangles = 2050 + hudDrawnCount * 2
            for record in step.drawnRecords {
                let faces = max(record.faceCount, 1)
                frameDrawCalls += faces
                frameTriangles += faces * 12
            }
            for batch in particleBatches.values where batch.activeIndexCount > 0 {
                frameDrawCalls += 1
                frameTriangles += Int(batch.activeIndexCount / 3)
            }

            let totalGpuBytes = Int64(bridge.estimatedGpuBytes)
            let shadowBufferBytes: Int64
            if appliedSunShadowActive == true, appliedSunShadowMapSize > 0 {
                shadowBufferBytes = Int64(appliedSunShadowMapSize) * Int64(appliedSunShadowMapSize) * 16
            } else {
                shadowBufferBytes = 0
            }
            let textureBytes = min(resourcePool.texturePoolBytes, max(totalGpuBytes - shadowBufferBytes, 0))
            let geometryBytes = max(totalGpuBytes - textureBytes - shadowBufferBytes, 0)

            processMemorySampler.pollIfNeeded(nowNanos: frameStartUptimeNs, telemetry: framePacingTelemetry)
            let deadlineMissed = frameDeltaNs > (targetIntervalNs + targetIntervalNs / 4)
            framePacingTelemetry.recordRenderLoopFrame(
                frameDurationNanos: frameDeltaNs,
                deadlineMissed: deadlineMissed,
                syncNanos: syncNanos,
                avatarSkinNanos: avatarSkinNanos,
                uiNanos: uiNanos,
                swapNanos: swapNanos,
                drawCalls: frameDrawCalls,
                triangleCount: frameTriangles,
                textureBytes: textureBytes,
                geometryBytes: geometryBytes,
                shadowBufferBytes: shadowBufferBytes
            )

            // Drive active live video recording or armed Instant Replay capture on paced frames.
            if let tick = onVideoFrameTick {
                tick(self, UInt64(max(lastFrameTimestampNs, 0)))
            }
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

            // Region Water (water.filamat + water_lit.filamat + underwater.filamat on water layer bit 1)
            if let waterMat = loadedMaterials["water"],
               let waterMi = bridge.createMaterialInstance(from: waterMat, name: "region_water"),
               let underwaterMat = loadedMaterials["underwater"],
               let underwaterMi = bridge.createMaterialInstance(from: underwaterMat, name: "region_underwater") {
                sharedInstances["water"] = waterMi
                sharedInstances["underwater"] = underwaterMi

                let waterLitMi: LPFilamentMaterialInstance? = loadedMaterials["water_lit"].flatMap {
                    bridge.createMaterialInstance(from: $0, name: "region_water_lit")
                }
                if let waterLitMi {
                    sharedInstances["water_lit"] = waterLitMi
                }

                for surfaceMi in [waterMi, waterLitMi].compactMap({ $0 }) {
                    bridge.setFloat(0.06, forParameter: "uNormalScale", on: surfaceMi)
                    bridge.setFloat(1.0, forParameter: "uSunUp", on: surfaceMi)
                    bridge.setFloat(0.0, forParameter: "uUseNormalMap", on: surfaceMi)
                    bridge.setFloat(0.0, forParameter: "uUseEnvironmentMap", on: surfaceMi)
                    bridge.setFloat(0.0, forParameter: "uUseRefraction", on: surfaceMi)
                    bridge.setFloat(0.0, forParameter: "uUseRefractionDepth", on: surfaceMi)
                    bridge.setFloat(1.0, forParameter: "uRefractionDepth", on: surfaceMi)
                    bridge.setFloat(1.0, forParameter: "uDynamicWaves", on: surfaceMi)
                    bridge.setFloat(WorldCameraMath.nearPlaneMeters, forParameter: "uDepthNear", on: surfaceMi)
                    bridge.setFloat(WorldCameraMath.farPlaneMeters, forParameter: "uDepthFar", on: surfaceMi)
                    bridge.setFloat(WaterShorelineDefaults.shoreFadeDepthMeters, forParameter: "uShoreFadeDepth", on: surfaceMi)
                    bridge.setFloat(WaterShorelineDefaults.shoreFoamDepthMeters, forParameter: "uShoreFoamDepth", on: surfaceMi)
                    bridge.setFloat(WaterShorelineDefaults.shoreFoamStrength, forParameter: "uShoreFoamStrength", on: surfaceMi)
                    bridge.setFloat(0.0, forParameter: "uUseRippleMap", on: surfaceMi)
                    bridge.setFloat(0.0, forParameter: "uMeniscusFactor", on: surfaceMi)
                    bridge.setTexture(whiteTexture2D, samplerMode: .repeatLinear, forParameter: "uNormalMap", on: surfaceMi)
                    bridge.setTexture(whiteTexture2D, samplerMode: .repeatLinear, forParameter: "uNormalMap2", on: surfaceMi)
                    bridge.setTexture(whiteTexture2D, samplerMode: .clampLinear, forParameter: "uRippleMap", on: surfaceMi)
                    bridge.setTexture(whiteCubemap, samplerMode: .repeatLinear, forParameter: "uEnvironmentMap", on: surfaceMi)
                    bridge.setTexture(
                        whiteTexture2D,
                        samplerMode: .clampLinear,
                        forParameter: RefractionMapSampler.uniformName,
                        on: surfaceMi
                    )
                    bridge.setTexture(
                        whiteTexture2D,
                        samplerMode: .clampNearest,
                        forParameter: "uRefractionDepthMap",
                        on: surfaceMi
                    )
                }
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
            ensureTerrainTextureArraysIfNeeded()
            bridge.setTexture(terrainCompositionTexture ?? whiteTexture2D, samplerMode: .clampLinear, forParameter: "uComposition", on: terrainMi)
            if let detailArr = terrainDetailArray {
                bridge.setTexture(detailArr, samplerMode: .repeatLinear, forParameter: "uDetailArray", on: terrainMi)
            }
            if let normalArr = terrainNormalArray {
                bridge.setTexture(normalArr, samplerMode: .repeatLinear, forParameter: "uNormalArray", on: terrainMi)
            }
            if let mrArr = terrainMrArray {
                bridge.setTexture(mrArr, samplerMode: .repeatLinear, forParameter: "uMrArray", on: terrainMi)
            }
            applyTerrainPbrUniforms(on: terrainMi)
            applyTerrainProjectorShadowPlan(on: terrainMi, isRegistration: true)
        }

        private func ensureTerrainTextureArraysIfNeeded() {
            guard !isDestroyed else { return }
            let budget = WorldParticleThrottlePolicy.budget(
                lowPowerMode: currentLowPowerMode(),
                thermalState: currentPbrThermalState(),
                scenePhase: currentPbrScenePhase()
            )
            let desiredDim = budget.terrainArrayDimension
            if terrainDetailArray == nil || terrainNormalArray == nil || terrainMrArray == nil
                || terrainArraySliceDimension != desiredDim {
                if let old = terrainDetailArray { bridge.destroy(old) }
                if let old = terrainNormalArray { bridge.destroy(old) }
                if let old = terrainMrArray { bridge.destroy(old) }
                let dim = UInt32(desiredDim)
                terrainDetailArray = bridge.create2DArrayRGBA8Texture(withWidth: dim, height: dim, layers: 4, generateMipmaps: true)
                terrainNormalArray = bridge.create2DArrayRGBA8Texture(withWidth: dim, height: dim, layers: 4, generateMipmaps: true)
                terrainMrArray = bridge.create2DArrayRGBA8Texture(withWidth: dim, height: dim, layers: 4, generateMipmaps: true)
                terrainArraySliceDimension = desiredDim
                terrainUploadedDiffuseIds = [nil, nil, nil, nil]
                terrainUploadedNormalIds = [nil, nil, nil, nil]
                terrainUploadedMrIds = [nil, nil, nil, nil]
                // Initialize array slices with neutral placeholders (white diffuse, flat normal, default ORM).
                let pixelCount = desiredDim * desiredDim
                let whiteSlice = Data(repeating: 255, count: pixelCount * 4)
                var flatNormalSlice = Data(count: pixelCount * 4)
                flatNormalSlice.withUnsafeMutableBytes { raw in
                    guard let ptr = raw.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
                    for i in 0 ..< pixelCount {
                        let base = i * 4
                        ptr[base] = 128
                        ptr[base + 1] = 128
                        ptr[base + 2] = 255
                        ptr[base + 3] = 255
                    }
                }
                for layer: UInt32 in 0 ..< 4 {
                    if let detailArr = terrainDetailArray {
                        FilamentTextureUploads.uploadArrayLayer(
                            bridge: bridge, layer: layer, width: dim, height: dim,
                            rgba: whiteSlice, generateMipmaps: layer == 3, to: detailArr
                        )
                    }
                    if let normalArr = terrainNormalArray {
                        FilamentTextureUploads.uploadArrayLayer(
                            bridge: bridge, layer: layer, width: dim, height: dim,
                            rgba: flatNormalSlice, generateMipmaps: layer == 3, to: normalArr
                        )
                    }
                    if let mrArr = terrainMrArray {
                        FilamentTextureUploads.uploadArrayLayer(
                            bridge: bridge, layer: layer, width: dim, height: dim,
                            rgba: whiteSlice, generateMipmaps: layer == 3, to: mrArr
                        )
                    }
                }
                if let terrainMi = sharedInstances["terrain"] {
                    if let detailArr = terrainDetailArray {
                        bridge.setTexture(detailArr, samplerMode: .repeatLinear, forParameter: "uDetailArray", on: terrainMi)
                    }
                    if let normalArr = terrainNormalArray {
                        bridge.setTexture(normalArr, samplerMode: .repeatLinear, forParameter: "uNormalArray", on: terrainMi)
                    }
                    if let mrArr = terrainMrArray {
                        bridge.setTexture(mrArr, samplerMode: .repeatLinear, forParameter: "uMrArray", on: terrainMi)
                    }
                }
            }
        }

        private func updateTerrainCompositionIfNeeded() {
            guard !isDestroyed, terrainCompositionDirty,
                  let terrainMi = sharedInstances["terrain"] else { return }
            terrainCompositionDirty = false
            let gridSize = Int(sqrt(Double(terrainLastHeights.count)))
            let heights: [Float]
            let size: Int
            if gridSize >= 16 && gridSize * gridSize == terrainLastHeights.count {
                heights = terrainLastHeights
                size = gridSize
            } else {
                size = 64
                var procedural = [Float](repeating: 0, count: size * size)
                for y in 0 ..< size {
                    for x in 0 ..< size {
                        let wx = Float(x) * (256.0 / Float(size))
                        let wy = Float(y) * (256.0 / Float(size))
                        procedural[y * size + x] = WorldProceduralGeometry.terrainHeight(x: wx, y: wy)
                    }
                }
                heights = procedural
            }
            let values = WorldTerrainCompositionBuilder.compose(
                heights: heights,
                size: size,
                metadata: terrainMetadata
            )
            let rgba = WorldTerrainCompositionBuilder.toRGBA8Bytes(values: values)
            if let existing = terrainCompositionTexture,
               existing.width == UInt32(size),
               existing.height == UInt32(size) {
                FilamentTextureUploads.update2D(
                    bridge: bridge,
                    texture: existing,
                    width: size,
                    height: size,
                    rgba: rgba,
                    generateMipmaps: false
                )
            } else {
                if let old = terrainCompositionTexture {
                    bridge.setTexture(whiteTexture2D, samplerMode: .clampLinear, forParameter: "uComposition", on: terrainMi)
                    bridge.destroy(old)
                }
                terrainCompositionTexture = FilamentTextureUploads.upload2D(
                    bridge: bridge,
                    width: size,
                    height: size,
                    rgba: rgba,
                    generateMipmaps: false
                )
            }
            bridge.setTexture(terrainCompositionTexture ?? whiteTexture2D, samplerMode: .clampLinear, forParameter: "uComposition", on: terrainMi)
            applyTerrainPbrUniforms(on: terrainMi)
        }

        private func pumpTerrainPbrTextures() {
            guard !isDestroyed, isForegroundActive,
                  let terrainMi = sharedInstances["terrain"] else { return }
            ensureTerrainTextureArraysIfNeeded()
            let dim = terrainArraySliceDimension
            guard dim > 0 else { return }
            let fetcher = textureFetchSource
            var anyUpdated = false

            for i in 0 ..< 4 {
                let layer = terrainMetadata.layers[i]
                let layerIdx = UInt32(i)

                if let diffId = layer.diffuseTextureId, terrainUploadedDiffuseIds[i] != diffId {
                    if let texData = fetcher?.peek(id: diffId),
                       let level0 = texData.levels.first,
                       let detailArr = terrainDetailArray {
                        let pixels = WorldTerrainCompositionBuilder.resampleRGBA8(
                            source: level0,
                            srcWidth: texData.width,
                            srcHeight: texData.height,
                            dstWidth: dim,
                            dstHeight: dim
                        )
                        FilamentTextureUploads.uploadArrayLayer(
                            bridge: bridge, layer: layerIdx, width: UInt32(dim), height: UInt32(dim),
                            rgba: pixels, generateMipmaps: true, to: detailArr
                        )
                        terrainUploadedDiffuseIds[i] = diffId
                        anyUpdated = true
                    } else {
                        _ = resolveGpuTexture(id: diffId, priorityTier: TexturePriorityTier.worldNear, distanceSq: 100)
                    }
                } else if layer.diffuseTextureId == nil && terrainUploadedDiffuseIds[i] != nil {
                    terrainUploadedDiffuseIds[i] = nil
                    anyUpdated = true
                }

                if let normId = layer.normalTextureId, terrainUploadedNormalIds[i] != normId {
                    if let texData = fetcher?.peek(id: normId),
                       let level0 = texData.levels.first,
                       let normalArr = terrainNormalArray {
                        let pixels = WorldTerrainCompositionBuilder.resampleRGBA8(
                            source: level0,
                            srcWidth: texData.width,
                            srcHeight: texData.height,
                            dstWidth: dim,
                            dstHeight: dim
                        )
                        FilamentTextureUploads.uploadArrayLayer(
                            bridge: bridge, layer: layerIdx, width: UInt32(dim), height: UInt32(dim),
                            rgba: pixels, generateMipmaps: true, to: normalArr
                        )
                        terrainUploadedNormalIds[i] = normId
                        anyUpdated = true
                    } else {
                        _ = resolveGpuTexture(id: normId, priorityTier: TexturePriorityTier.worldNear, distanceSq: 100)
                    }
                } else if layer.normalTextureId == nil && terrainUploadedNormalIds[i] != nil {
                    terrainUploadedNormalIds[i] = nil
                    anyUpdated = true
                }

                if let mrId = layer.metallicRoughnessTextureId, terrainUploadedMrIds[i] != mrId {
                    if let texData = fetcher?.peek(id: mrId),
                       let level0 = texData.levels.first,
                       let mrArr = terrainMrArray {
                        let pixels = WorldTerrainCompositionBuilder.resampleRGBA8(
                            source: level0,
                            srcWidth: texData.width,
                            srcHeight: texData.height,
                            dstWidth: dim,
                            dstHeight: dim
                        )
                        FilamentTextureUploads.uploadArrayLayer(
                            bridge: bridge, layer: layerIdx, width: UInt32(dim), height: UInt32(dim),
                            rgba: pixels, generateMipmaps: true, to: mrArr
                        )
                        terrainUploadedMrIds[i] = mrId
                        anyUpdated = true
                    } else {
                        _ = resolveGpuTexture(id: mrId, priorityTier: TexturePriorityTier.worldNear, distanceSq: 100)
                    }
                } else if layer.metallicRoughnessTextureId == nil && terrainUploadedMrIds[i] != nil {
                    terrainUploadedMrIds[i] = nil
                    anyUpdated = true
                }
            }

            if anyUpdated {
                applyTerrainPbrUniforms(on: terrainMi)
            }
        }

        private func applyTerrainPbrUniforms(on terrainMi: LPFilamentMaterialInstance) {
            let layers = terrainMetadata.layers
            let detailUse = SIMD4<Float>(
                terrainUploadedDiffuseIds[0] != nil ? 1 : 0,
                terrainUploadedDiffuseIds[1] != nil ? 1 : 0,
                terrainUploadedDiffuseIds[2] != nil ? 1 : 0,
                terrainUploadedDiffuseIds[3] != nil ? 1 : 0
            )
            let normalUse = SIMD4<Float>(
                terrainUploadedNormalIds[0] != nil ? 1 : 0,
                terrainUploadedNormalIds[1] != nil ? 1 : 0,
                terrainUploadedNormalIds[2] != nil ? 1 : 0,
                terrainUploadedNormalIds[3] != nil ? 1 : 0
            )
            let mrUse = SIMD4<Float>(
                terrainUploadedMrIds[0] != nil ? 1 : 0,
                terrainUploadedMrIds[1] != nil ? 1 : 0,
                terrainUploadedMrIds[2] != nil ? 1 : 0,
                terrainUploadedMrIds[3] != nil ? 1 : 0
            )
            bridge.setFloat4(detailUse, forParameter: "uDetailUse", on: terrainMi)
            bridge.setFloat4(normalUse, forParameter: "uNormalUse", on: terrainMi)
            bridge.setFloat4(mrUse, forParameter: "uMrUse", on: terrainMi)

            let fallbacks = WorldTerrainCompositionBuilder.fallbackLinearColors
            bridge.setFloat3(fallbacks[0], forParameter: "uFallback0", on: terrainMi)
            bridge.setFloat3(fallbacks[1], forParameter: "uFallback1", on: terrainMi)
            bridge.setFloat3(fallbacks[2], forParameter: "uFallback2", on: terrainMi)
            bridge.setFloat3(fallbacks[3], forParameter: "uFallback3", on: terrainMi)

            bridge.setFloat4(
                SIMD4<Float>(layers[0].roughnessFactor, layers[1].roughnessFactor, layers[2].roughnessFactor, layers[3].roughnessFactor),
                forParameter: "uRoughnessFactors",
                on: terrainMi
            )
            bridge.setFloat4(
                SIMD4<Float>(layers[0].metallicFactor, layers[1].metallicFactor, layers[2].metallicFactor, layers[3].metallicFactor),
                forParameter: "uMetallicFactors",
                on: terrainMi
            )
            for i in 0 ..< 4 {
                bridge.setFloat4(layers[i].baseTransform.khrXform, forParameter: "uBaseXform\(i)", on: terrainMi)
                bridge.setFloat4(layers[i].normalTransform.khrXform, forParameter: "uNormalXform\(i)", on: terrainMi)
                bridge.setFloat4(layers[i].mrTransform.khrXform, forParameter: "uMrXform\(i)", on: terrainMi)
            }
            bridge.setFloat4(
                SIMD4<Float>(layers[0].baseTransform.rotation, layers[1].baseTransform.rotation, layers[2].baseTransform.rotation, layers[3].baseTransform.rotation),
                forParameter: "uBaseRot",
                on: terrainMi
            )
            bridge.setFloat4(
                SIMD4<Float>(layers[0].normalTransform.rotation, layers[1].normalTransform.rotation, layers[2].normalTransform.rotation, layers[3].normalTransform.rotation),
                forParameter: "uNormalRot",
                on: terrainMi
            )
            bridge.setFloat4(
                SIMD4<Float>(layers[0].mrTransform.rotation, layers[1].mrTransform.rotation, layers[2].mrTransform.rotation, layers[3].mrTransform.rotation),
                forParameter: "uMrRot",
                on: terrainMi
            )
            bridge.setFloat(terrainMetadata.tileScale, forParameter: "uTileScale", on: terrainMi)
        }

        // MARK: - Filament Billboard Particle Pass (`particle.filamat`, `particle_add.filamat`)

        private func ensureParticleQuadIndexBuffer() -> LPFilamentIndexBuffer? {
            if let existing = particleQuadIndexBuffer {
                return existing
            }
            let totalIndices = particleBatchQuadCapacity * WorldParticleDrawBatch.indicesPerQuad
            var indices = [UInt16]()
            indices.reserveCapacity(totalIndices)
            for q in 0 ..< particleBatchQuadCapacity {
                let base = UInt16(q * WorldParticleDrawBatch.verticesPerQuad)
                indices.append(contentsOf: [base, base + 1, base + 2, base, base + 2, base + 3])
            }
            let data = indices.withUnsafeBufferPointer { Data(buffer: $0) }
            particleQuadIndexBuffer = bridge.createIndexBuffer(withUInt16Data: data, indexCount: UInt32(totalIndices))
            return particleQuadIndexBuffer
        }

        private func updateParticles(dt: Float, pose: WorldEngineCameraPose) {
            guard !isDestroyed else { return }
            let budget = WorldParticleThrottlePolicy.budget(
                lowPowerMode: currentLowPowerMode(),
                thermalState: currentPbrThermalState(),
                scenePhase: currentPbrScenePhase()
            )
            guard budget.allowParticles, particleSimulator.activeEmitterCount > 0 else {
                // Zero draws when no emitters exist or paused.
                if !particleBatches.isEmpty, let quadIb = particleQuadIndexBuffer {
                    for (key, var record) in particleBatches where record.activeIndexCount > 0 {
                        bridge.setGeometryIndexCount(0, on: record.entity, vertexBuffer: record.vertexBuffer, indexBuffer: quadIb)
                        record.activeIndexCount = 0
                        particleBatches[key] = record
                    }
                }
                return
            }

            particleSimulator.step(dt: dt, budget: budget)
            let drawBatches = particleSimulator.buildBatches(
                cameraPose: pose,
                budget: budget,
                ambientColor: SIMD3<Float>(0.35, 0.38, 0.44),
                sunColor: skyConfig.sunColor
            )
            guard let quadIb = ensureParticleQuadIndexBuffer() else { return }

            let sceneDepthTex = pipeline.refractionPass?.depthTexture as? LPFilamentTexture
            let softDepthEnabled = ParticleHdrEncoder.shouldEnableSoftDepthFade(
                lowPowerMode: currentLowPowerMode(),
                thermalState: currentPbrThermalState(),
                hasSceneDepthTexture: sceneDepthTex != nil
            )

            var activeKeys = Set<WorldParticleBatchKey>()
            activeKeys.reserveCapacity(drawBatches.count)

            for batch in drawBatches {
                activeKeys.insert(batch.key)
                let clampedQuads = min(batch.quadCount, particleBatchQuadCapacity)
                let indexCount = UInt32(clampedQuads * WorldParticleDrawBatch.indicesPerQuad)
                guard indexCount > 0 else { continue }

                var record: FilamentParticleBatchRecord
                if let existing = particleBatches[batch.key] {
                    record = existing
                } else {
                    let matName = WorldParticleMaterialSelection.resolve(
                        preset: batch.key.blendPreset,
                        isAdditive: batch.key.isAdditive
                    ).materialName
                    guard let mat = loadedMaterials[matName],
                          let mi = bridge.createMaterialInstance(from: mat, name: "particle_\(matName)_\(particleBatches.count)"),
                          let vb = bridge.createParticleVertexBuffer(withVertexCount: UInt32(particleBatchQuadCapacity * WorldParticleDrawBatch.verticesPerQuad)) else {
                        continue
                    }
                    let entity = bridge.createEntity()
                    bridge.setTexture(whiteTexture2D, samplerMode: .clampLinear, forParameter: "uTexture", on: mi)
                    bridge.setFloat(0.0, forParameter: "uUseTexture", on: mi)
                    bridge.setTexture(whiteTexture2D, samplerMode: .clampNearest, forParameter: "uSceneDepthMap", on: mi)
                    bridge.setFloat(0.0, forParameter: "uUseSceneDepth", on: mi)
                    bridge.setFloat(WorldCameraMath.nearPlaneMeters, forParameter: "uDepthNear", on: mi)
                    bridge.setFloat(WorldCameraMath.farPlaneMeters, forParameter: "uDepthFar", on: mi)
                    bridge.setFloat(ParticleHdrEncoder.defaultSoftFadeDistanceMeters, forParameter: "uSoftFadeDistance", on: mi)
                    bridge.buildRenderable(
                        on: entity,
                        vertexBuffer: vb,
                        indexBuffer: quadIb,
                        materialInstance: mi,
                        boundsMin: SIMD3<Float>(-1000, -1000, -1000),
                        boundsMax: SIMD3<Float>(1000, 1000, 1000),
                        layerMaskSelect: UInt8(WaterRenderLayers.defaultLayerMask),
                        layerMaskValues: UInt8(WaterRenderLayers.defaultLayerMask),
                        culling: false,
                        castShadows: false,
                        receiveShadows: false,
                        boneCount: 0
                    )
                    bridge.setGeometryIndexCount(0, on: entity, vertexBuffer: vb, indexBuffer: quadIb)
                    bridge.add(entity, to: scene)
                    record = FilamentParticleBatchRecord(
                        key: batch.key,
                        entity: entity,
                        vertexBuffer: vb,
                        materialInstance: mi,
                        boundTextureId: nil,
                        activeIndexCount: 0
                    )
                }

                if softDepthEnabled, let depthTex = sceneDepthTex {
                    bridge.setTexture(depthTex, samplerMode: .clampNearest, forParameter: "uSceneDepthMap", on: record.materialInstance)
                    bridge.setFloat(1.0, forParameter: "uUseSceneDepth", on: record.materialInstance)
                    bridge.setFloat(WorldCameraMath.nearPlaneMeters, forParameter: "uDepthNear", on: record.materialInstance)
                    bridge.setFloat(WorldCameraMath.farPlaneMeters, forParameter: "uDepthFar", on: record.materialInstance)
                    bridge.setFloat(ParticleHdrEncoder.defaultSoftFadeDistanceMeters, forParameter: "uSoftFadeDistance", on: record.materialInstance)
                } else {
                    bridge.setTexture(whiteTexture2D, samplerMode: .clampNearest, forParameter: "uSceneDepthMap", on: record.materialInstance)
                    bridge.setFloat(0.0, forParameter: "uUseSceneDepth", on: record.materialInstance)
                }

                if let texId = batch.key.textureId {
                    if record.boundTextureId != texId,
                       let tex = resolveGpuTexture(id: texId, priorityTier: TexturePriorityTier.worldNear, distanceSq: 64) {
                        bridge.setTexture(tex, samplerMode: .clampLinear, forParameter: "uTexture", on: record.materialInstance)
                        bridge.setFloat(2.0, forParameter: "uUseTexture", on: record.materialInstance)
                        record.boundTextureId = texId
                    }
                } else if record.boundTextureId != nil {
                    bridge.setTexture(whiteTexture2D, samplerMode: .clampLinear, forParameter: "uTexture", on: record.materialInstance)
                    bridge.setFloat(0.0, forParameter: "uUseTexture", on: record.materialInstance)
                    record.boundTextureId = nil
                }

                let maxBytes = clampedQuads * WorldParticleDrawBatch.verticesPerQuad * WorldParticleDrawBatch.vertexStrideBytes
                let uploadData = batch.vertexData.count > maxBytes ? batch.vertexData.prefix(maxBytes) : batch.vertexData
                bridge.updateParticleVertexBuffer(record.vertexBuffer, with: uploadData)
                bridge.setGeometryIndexCount(indexCount, on: record.entity, vertexBuffer: record.vertexBuffer, indexBuffer: quadIb)
                record.activeIndexCount = indexCount
                particleBatches[batch.key] = record
            }

            // Zero out any batch not active this frame.
            for (key, var record) in particleBatches where !activeKeys.contains(key) && record.activeIndexCount > 0 {
                bridge.setGeometryIndexCount(0, on: record.entity, vertexBuffer: record.vertexBuffer, indexBuffer: quadIb)
                record.activeIndexCount = 0
                particleBatches[key] = record
            }
        }

        private func destroyParticleResources() {
            for record in particleBatches.values {
                bridge.remove(record.entity, from: scene)
                bridge.destroyRenderableComponent(on: record.entity)
                bridge.destroy(record.entity)
                bridge.destroy(record.vertexBuffer)
                bridge.destroy(record.materialInstance)
            }
            particleBatches.removeAll()
            if let quadIb = particleQuadIndexBuffer {
                bridge.destroy(quadIb)
                particleQuadIndexBuffer = nil
            }
            particleSimulator.reset()
        }

        // MARK: - Six-Category Beacons Overlay Pass (`beacon.filamat` + Highlight Boxes)

        private func ensureBeaconBeamMesh() -> (LPFilamentVertexBuffer, LPFilamentIndexBuffer)? {
            if let vb = beaconBeamVertexBuffer, let ib = beaconBeamIndexBuffer {
                return (vb, ib)
            }
            // Two crossed vertical quads (XZ and YZ planes) spanning [-0.5, 0.5] in width
            // and [0.0, 1.0] in Z/V so `beacon.mat` verticalFade & edgeGlow render from any azimuth.
            let white = SIMD4<Float>(1, 1, 1, 1)
            let vertices: [WorldLitVertex] = [
                WorldLitVertex(position: SIMD3<Float>(-0.5, 0, 0), normal: SIMD3<Float>(0, 1, 0), color: white, uv: SIMD2<Float>(0, 0)),
                WorldLitVertex(position: SIMD3<Float>(0.5, 0, 0), normal: SIMD3<Float>(0, 1, 0), color: white, uv: SIMD2<Float>(1, 0)),
                WorldLitVertex(position: SIMD3<Float>(0.5, 0, 1), normal: SIMD3<Float>(0, 1, 0), color: white, uv: SIMD2<Float>(1, 1)),
                WorldLitVertex(position: SIMD3<Float>(-0.5, 0, 1), normal: SIMD3<Float>(0, 1, 0), color: white, uv: SIMD2<Float>(0, 1)),
                WorldLitVertex(position: SIMD3<Float>(0, -0.5, 0), normal: SIMD3<Float>(1, 0, 0), color: white, uv: SIMD2<Float>(0, 0)),
                WorldLitVertex(position: SIMD3<Float>(0, 0.5, 0), normal: SIMD3<Float>(1, 0, 0), color: white, uv: SIMD2<Float>(1, 0)),
                WorldLitVertex(position: SIMD3<Float>(0, 0.5, 1), normal: SIMD3<Float>(1, 0, 0), color: white, uv: SIMD2<Float>(1, 1)),
                WorldLitVertex(position: SIMD3<Float>(0, -0.5, 1), normal: SIMD3<Float>(1, 0, 0), color: white, uv: SIMD2<Float>(0, 1)),
            ]
            let indices: [UInt32] = [
                0, 1, 2, 0, 2, 3,
                4, 5, 6, 4, 6, 7,
            ]
            guard let vb = Self.uploadRigidVertices(vertices, bridge: bridge),
                  let ib = Self.uploadIndices(indices, bridge: bridge) else {
                return nil
            }
            beaconBeamVertexBuffer = vb
            beaconBeamIndexBuffer = ib
            return (vb, ib)
        }

        private func updateBeaconOverlays(dt: Float) {
            guard !isDestroyed else { return }
            guard beaconSettings.hasActiveBeacon else {
                if !beaconBeamEntities.isEmpty || !beaconBoxEntities.isEmpty {
                    clearBeaconEntities()
                }
                beaconsDirty = false
                return
            }

            beaconElapsedSeconds += max(dt, 0)

            if beaconsDirty {
                beaconsDirty = false
                syncBeaconOverlayEntities()
            }

            // Animate `timeSeconds` uniform on active `beacon.filamat` beam instances.
            for record in beaconBeamEntities.values {
                bridge.setFloat(beaconElapsedSeconds, forParameter: "timeSeconds", on: record.materialInstance)
            }
        }

        private func syncBeaconOverlayEntities() {
            let targets = BeaconOverlayEvaluator.matchingTargets(
                prims: scenePrims,
                particleEmitters: latestParticleEmitters,
                activeSoundObjectIds: activeSoundObjectIds,
                settings: beaconSettings
            )
            let activeIds = Set(targets.map(\.localId))

            for (localId, record) in beaconBeamEntities where !activeIds.contains(localId) || !beaconSettings.showBeaconLines {
                bridge.remove(record.entity, from: scene)
                bridge.destroyRenderableComponent(on: record.entity)
                bridge.destroy(record.materialInstance)
                bridge.destroy(record.entity)
                beaconBeamEntities.removeValue(forKey: localId)
            }

            for (localId, record) in beaconBoxEntities where !activeIds.contains(localId) || !beaconSettings.showHighlights {
                bridge.remove(record.entity, from: scene)
                bridge.destroyRenderableComponent(on: record.entity)
                bridge.destroy(record.materialInstance)
                bridge.destroy(record.entity)
                beaconBoxEntities.removeValue(forKey: localId)
            }

            let beamWidth = BeaconOverlayEvaluator.beamWidthMeters(forLineWidth: beaconSettings.clampedLineWidth)
            let beamHeight: Float = 24.0

            if beaconSettings.showBeaconLines,
               let beaconMat = ensureMaterialLoaded(FilamentMaterialName.beacon.resourceName),
               let (beamVb, beamIb) = ensureBeaconBeamMesh() {
                let bMin = SIMD3<Float>(-0.5, -0.5, 0)
                let bMax = SIMD3<Float>(0.5, 0.5, 1)
                for target in targets {
                    let beamTransform = WorldCameraMath.modelMatrix(
                        position: SIMD3<Float>(target.position.x, target.position.y, target.position.z - 2.0),
                        rotation: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1),
                        scale: SIMD3<Float>(beamWidth, beamWidth, beamHeight)
                    )
                    if let existing = beaconBeamEntities[target.localId] {
                        bridge.setFloat4(target.color, forParameter: "beamColor", on: existing.materialInstance)
                        bridge.setFloat(beaconElapsedSeconds, forParameter: "timeSeconds", on: existing.materialInstance)
                        bridge.setTransformMatrix(beamTransform, on: existing.entity)
                    } else if let mi = bridge.createMaterialInstance(
                        from: beaconMat,
                        name: "beacon_beam_\(target.localId)"
                    ) {
                        bridge.setFloat4(target.color, forParameter: "beamColor", on: mi)
                        bridge.setFloat(beaconElapsedSeconds, forParameter: "timeSeconds", on: mi)
                        let entity = bridge.createEntity()
                        bridge.buildRenderable(
                            on: entity,
                            vertexBuffer: beamVb,
                            indexBuffer: beamIb,
                            materialInstance: mi,
                            boundsMin: bMin,
                            boundsMax: bMax,
                            layerMaskSelect: UInt8(WaterRenderLayers.defaultLayerMask),
                            layerMaskValues: UInt8(WaterRenderLayers.defaultLayerMask),
                            culling: false,
                            castShadows: false,
                            receiveShadows: false,
                            boneCount: 0
                        )
                        bridge.setTransformMatrix(beamTransform, on: entity)
                        bridge.add(entity, to: scene)
                        beaconBeamEntities[target.localId] = FilamentBeaconEntityRecord(
                            entity: entity,
                            materialInstance: mi
                        )
                    }
                }
            }

            if beaconSettings.showHighlights,
               let boxMat = loadedMaterials["prim_blend"] ?? loadedMaterials["prim"] {
                let bMin = SIMD3<Float>(-0.5, -0.5, -0.5)
                let bMax = SIMD3<Float>(0.5, 0.5, 0.5)
                for target in targets {
                    let boxColor = SIMD4<Float>(target.color.x, target.color.y, target.color.z, 0.34)
                    let paddedScale = SIMD3<Float>(
                        max(target.scale.x, 0.25) * 1.08,
                        max(target.scale.y, 0.25) * 1.08,
                        max(target.scale.z, 0.25) * 1.08
                    )
                    let boxTransform = WorldCameraMath.modelMatrix(
                        position: target.position,
                        rotation: target.rotation,
                        scale: paddedScale
                    )
                    let boxAppearance = WorldPrimFaceAppearance(
                        faceIndex: 0,
                        textureId: nil,
                        color: boxColor,
                        fullbright: true,
                        glow: 0.15,
                        alphaMode: .blend
                    )
                    if let existing = beaconBoxEntities[target.localId] {
                        applyRigidMaterialParameters(
                            on: existing.materialInstance,
                            appearance: boxAppearance,
                            texture: nil,
                            normalTexture: nil,
                            metallicRoughnessTexture: nil,
                            emissiveTexture: nil,
                            isUnlit: true,
                            isBlend: true,
                            isMasked: false
                        )
                        bridge.setTransformMatrix(boxTransform, on: existing.entity)
                    } else if let mi = bridge.createMaterialInstance(
                        from: boxMat,
                        name: "beacon_box_\(target.localId)"
                    ) {
                        applyRigidMaterialParameters(
                            on: mi,
                            appearance: boxAppearance,
                            texture: nil,
                            normalTexture: nil,
                            metallicRoughnessTexture: nil,
                            emissiveTexture: nil,
                            isUnlit: true,
                            isBlend: true,
                            isMasked: false
                        )
                        let entity = bridge.createEntity()
                        bridge.buildRenderable(
                            on: entity,
                            vertexBuffer: cubeVertexBuffer,
                            indexBuffer: cubeIndexBuffer,
                            materialInstance: mi,
                            boundsMin: bMin,
                            boundsMax: bMax,
                            layerMaskSelect: UInt8(WaterRenderLayers.defaultLayerMask),
                            layerMaskValues: UInt8(WaterRenderLayers.defaultLayerMask),
                            culling: false,
                            castShadows: false,
                            receiveShadows: false,
                            boneCount: 0
                        )
                        bridge.setTransformMatrix(boxTransform, on: entity)
                        bridge.add(entity, to: scene)
                        beaconBoxEntities[target.localId] = FilamentBeaconEntityRecord(
                            entity: entity,
                            materialInstance: mi
                        )
                    }
                }
            }
        }

        private func clearBeaconEntities() {
            for record in beaconBeamEntities.values {
                bridge.remove(record.entity, from: scene)
                bridge.destroyRenderableComponent(on: record.entity)
                bridge.destroy(record.materialInstance)
                bridge.destroy(record.entity)
            }
            beaconBeamEntities.removeAll()
            for record in beaconBoxEntities.values {
                bridge.remove(record.entity, from: scene)
                bridge.destroyRenderableComponent(on: record.entity)
                bridge.destroy(record.materialInstance)
                bridge.destroy(record.entity)
            }
            beaconBoxEntities.removeAll()
        }

        private func destroyBeaconResources() {
            clearBeaconEntities()
            if let vb = beaconBeamVertexBuffer {
                bridge.destroy(vb)
                beaconBeamVertexBuffer = nil
            }
            if let ib = beaconBeamIndexBuffer {
                bridge.destroy(ib)
                beaconBeamIndexBuffer = nil
            }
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
                retiredMaterialInstances.append(sub.materialInstance)
            }
            for vb in record.ownedVertexBuffers {
                bridge.destroy(vb)
            }
            for ib in record.ownedIndexBuffers {
                bridge.destroy(ib)
            }
            releaseCachedMesh(for: record.meshKey)
        }

        private func activeMaterialInstanceHandles() -> Set<Int64> {
            var handles = Set<Int64>()
            for record in primEntities.values {
                for sub in record.submeshes {
                    handles.insert(Int64(Int(bitPattern: ObjectIdentifier(sub.materialInstance))))
                }
            }
            for record in hudEntities.values {
                for sub in record.submeshes {
                    handles.insert(Int64(Int(bitPattern: ObjectIdentifier(sub.materialInstance))))
                }
            }
            for mi in sharedInstances.values {
                handles.insert(Int64(Int(bitPattern: ObjectIdentifier(mi))))
            }
            return handles
        }

        private func reclaimRetiredMaterialInstances(forceAll: Bool = false) {
            guard !retiredMaterialInstances.isEmpty else { return }
            let activeHandles = forceAll ? Set<Int64>() : activeMaterialInstanceHandles()
            _ = MaterialRetirementLogic.reclaimUnused(
                retired: &retiredMaterialInstances,
                activeNativeObjects: activeHandles,
                nativeObjectOf: { Int64(Int(bitPattern: ObjectIdentifier($0))) },
                onDestroy: { [weak self] mi in
                    guard let self else { return false }
                    self.bridge.destroy(mi)
                    return true
                }
            )
            if !retiredMaterialInstances.isEmpty, destroyRefusalLogGate.shouldLogRefusal() {
                NSLog(
                    "FilamentWorldRenderEngine: deferred destruction of %d retired material instances still referenced by active renderables",
                    retiredMaterialInstances.count
                )
            }
        }

        private func updateCameraInsideAlphaVisibility(pose: WorldEngineCameraPose) {
            let eye = CameraVec3(x: pose.eye.x, y: pose.eye.y, z: pose.eye.z)
            for (localId, var record) in primEntities {
                let shaderPaths = record.submeshes.map { $0.isBlend ? "prim_blend" : "prim_lit" }
                let center = CameraVec3(
                    x: record.worldPosition.x,
                    y: record.worldPosition.y,
                    z: record.worldPosition.z
                )
                let halfExtents = CameraVec3(
                    x: abs(record.worldScale.x) * 0.5,
                    y: abs(record.worldScale.y) * 0.5,
                    z: abs(record.worldScale.z) * 0.5
                )
                let worldRot = CameraQuat(
                    x: record.worldRotation.imag.x,
                    y: record.worldRotation.imag.y,
                    z: record.worldRotation.imag.z,
                    w: record.worldRotation.real
                )
                let shouldHide = CameraInsideAlphaPolicy.shouldHide(
                    shaderPaths: shaderPaths,
                    isAvatarOrAttachment: record.isAvatar || record.isAttachment,
                    eye: eye,
                    center: center,
                    halfExtents: halfExtents,
                    worldRot: worldRot
                )
                switch CameraInsideAlphaPolicy.transition(
                    currentlyHidden: record.isHiddenForCameraInside,
                    shouldHide: shouldHide
                ) {
                case .none:
                    break
                case .hideRemoveEntity:
                    for sub in record.submeshes {
                        bridge.remove(sub.entity, from: scene)
                    }
                    record.isHiddenForCameraInside = true
                    primEntities[localId] = record
                case .restoreAddEntity:
                    for sub in record.submeshes {
                        bridge.add(sub.entity, to: scene)
                    }
                    record.isHiddenForCameraInside = false
                    primEntities[localId] = record
                }
            }
        }

        private func patchMovedPrimTransforms(localIds: [Int64]) {
            for localId in localIds {
                guard var record = primEntities[localId],
                      let prim = primsByLocalId[localId] else { continue }
                let kind = SceneDirtyMotionPolicy.filamentPatchKind(
                    isAvatar: prim.isAvatar,
                    isAnimesh: prim.isAnimesh,
                    hasRiggedDecoded: record.isCpuSkinned,
                    hasOwnerAvatar: record.isAttachment,
                    inAnimatedDrawn: false
                )
                let mat4: simd_float4x4
                switch kind {
                case .animatedSkip:
                    continue
                case .avatarUnitScale:
                    mat4 = WorldCameraMath.modelMatrix(
                        position: prim.position,
                        rotation: prim.rotation,
                        scale: SIMD3<Float>(repeating: 1)
                    )
                case .attachment, .plainAbsScale:
                    mat4 = WorldCameraMath.modelMatrix(
                        position: prim.position,
                        rotation: prim.rotation,
                        scale: SIMD3<Float>(
                            abs(prim.scale.x),
                            abs(prim.scale.y),
                            abs(prim.scale.z)
                        )
                    )
                }
                for sub in record.submeshes {
                    bridge.setTransformMatrix(mat4, on: sub.entity)
                }
                record.worldPosition = prim.position
                record.worldRotation = prim.rotation
                record.worldScale = prim.scale
                primEntities[localId] = record
            }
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
            // Partition hardware-instanced foliage (SL trees & grass) out of per-prim entities.
            let foliagePrims = prims.filter {
                $0.isFoliage && !$0.isWaterPrim && !$0.isAvatar && !isHudAttachmentPoint($0.attachmentPoint)
            }
            rebuildFoliageInstanceBatches(from: foliagePrims, cameraPosition: pose.eye)

            // Exclude water prims, foliage prims, and HUD attachments from the per-prim entity pass.
            let activePrims = prims.filter {
                !$0.isWaterPrim && !$0.isFoliage && ($0.isAvatar || !isHudAttachmentPoint($0.attachmentPoint))
            }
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
                                    let tex = resolveGpuTexture(id: appearance.textureId, priorityTier: priorityTier, distanceSq: distSq)
                                    let normTex = resolveGpuTexture(id: appearance.normalTextureId, priorityTier: priorityTier, distanceSq: distSq)
                                    let mrTex = resolveGpuTexture(id: appearance.metallicRoughnessTextureId, priorityTier: priorityTier, distanceSq: distSq)
                                    let emTex = resolveGpuTexture(id: appearance.emissiveTextureId, priorityTier: priorityTier, distanceSq: distSq)
                                    existing.submeshes[idx].textureId = appearance.textureId
                                    existing.submeshes[idx].boundTextureId = tex != nil ? appearance.textureId : nil
                                    existing.submeshes[idx].normalTextureId = appearance.normalTextureId
                                    existing.submeshes[idx].boundNormalTextureId = normTex != nil ? appearance.normalTextureId : nil
                                    existing.submeshes[idx].metallicRoughnessTextureId = appearance.metallicRoughnessTextureId
                                    existing.submeshes[idx].boundMetallicRoughnessTextureId = mrTex != nil ? appearance.metallicRoughnessTextureId : nil
                                    existing.submeshes[idx].emissiveTextureId = appearance.emissiveTextureId
                                    existing.submeshes[idx].boundEmissiveTextureId = emTex != nil ? appearance.emissiveTextureId : nil
                                    bridge.setTransformMatrix(skinMat, on: existing.submeshes[idx].entity)
                                    applyRigidMaterialParameters(
                                        on: existing.submeshes[idx].materialInstance,
                                        appearance: appearance,
                                        texture: tex,
                                        normalTexture: normTex,
                                        metallicRoughnessTexture: mrTex,
                                        emissiveTexture: emTex,
                                        isUnlit: existing.submeshes[idx].isUnlit,
                                        isBlend: existing.submeshes[idx].isBlend,
                                        isMasked: existing.submeshes[idx].isMasked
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
                            guard let resolved = resolveCanonicalPrimMaterial(appearance: appearance, isMirror: prim.isMirror),
                                  let mi = bridge.createMaterialInstance(from: resolved.material, name: "skinned_\(prim.localId)_f\(sub.faceIndex)") else {
                                bridge.destroy(vb)
                                bridge.destroy(ib)
                                continue
                            }
                            let useUnlit = resolved.isUnlit
                            let useBlend = resolved.isBlend
                            let useMasked = resolved.isMasked
                            let tex = resolveGpuTexture(id: appearance.textureId, priorityTier: priorityTier, distanceSq: distSq)
                            let normTex = resolveGpuTexture(id: appearance.normalTextureId, priorityTier: priorityTier, distanceSq: distSq)
                            let mrTex = resolveGpuTexture(id: appearance.metallicRoughnessTextureId, priorityTier: priorityTier, distanceSq: distSq)
                            let emTex = resolveGpuTexture(id: appearance.emissiveTextureId, priorityTier: priorityTier, distanceSq: distSq)
                            applyRigidMaterialParameters(
                                on: mi,
                                appearance: appearance,
                                texture: tex,
                                normalTexture: normTex,
                                metallicRoughnessTexture: mrTex,
                                emissiveTexture: emTex,
                                isUnlit: useUnlit || (loadedMaterials["prim_lit"] == nil),
                                isBlend: useBlend,
                                isMasked: useMasked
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
                                culling: GltfPbrShadowPolicy.cullBackFaces(doubleSided: appearance.doubleSided),
                                castShadows: !useUnlit && !useBlend,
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
                                isBlend: useBlend,
                                isMasked: useMasked,
                                appliedShaderPath: resolved.shaderPath,
                                appliedAllowLitBlend: resolved.allowLitBlend,
                                textureId: appearance.textureId,
                                boundTextureId: tex != nil ? appearance.textureId : nil,
                                normalTextureId: appearance.normalTextureId,
                                boundNormalTextureId: normTex != nil ? appearance.normalTextureId : nil,
                                metallicRoughnessTextureId: appearance.metallicRoughnessTextureId,
                                boundMetallicRoughnessTextureId: mrTex != nil ? appearance.metallicRoughnessTextureId : nil,
                                emissiveTextureId: appearance.emissiveTextureId,
                                boundEmissiveTextureId: emTex != nil ? appearance.emissiveTextureId : nil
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
                            let tex = isJellyDoll ? nil : resolveGpuTexture(id: appearance.textureId, priorityTier: priorityTier, distanceSq: distSq)
                            let normTex = isJellyDoll ? nil : resolveGpuTexture(id: appearance.normalTextureId, priorityTier: priorityTier, distanceSq: distSq)
                            let mrTex = isJellyDoll ? nil : resolveGpuTexture(id: appearance.metallicRoughnessTextureId, priorityTier: priorityTier, distanceSq: distSq)
                            let emTex = isJellyDoll ? nil : resolveGpuTexture(id: appearance.emissiveTextureId, priorityTier: priorityTier, distanceSq: distSq)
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
                            existing.submeshes[idx].normalTextureId = appearance.normalTextureId
                            existing.submeshes[idx].metallicRoughnessTextureId = appearance.metallicRoughnessTextureId
                            existing.submeshes[idx].emissiveTextureId = appearance.emissiveTextureId
                            if existing.submeshes[idx].isSkinned {
                                applySkinnedMaterialParameters(
                                    on: existing.submeshes[idx].materialInstance,
                                    appearance: appearance,
                                    color: slotColor,
                                    texture: tex,
                                    normalTexture: normTex,
                                    metallicRoughnessTexture: mrTex,
                                    emissiveTexture: emTex
                                )
                            } else {
                                var tintedAppearance = appearance
                                tintedAppearance.color = slotColor
                                applyRigidMaterialParameters(
                                    on: existing.submeshes[idx].materialInstance,
                                    appearance: tintedAppearance,
                                    texture: tex,
                                    normalTexture: normTex,
                                    metallicRoughnessTexture: mrTex,
                                    emissiveTexture: emTex,
                                    isUnlit: existing.submeshes[idx].isUnlit,
                                    metallic: Float(PbrMaterialUnifyPolicy.avatarSkinMetallic(
                                        hasPbrMaterial: appearance.pbrMaterialId != nil,
                                        resolvedMetallic: Double(appearance.metallicFactor)
                                    ))
                                )
                            }
                            existing.submeshes[idx].boundTextureId = tex != nil ? appearance.textureId : nil
                            existing.submeshes[idx].boundNormalTextureId = normTex != nil ? appearance.normalTextureId : nil
                            existing.submeshes[idx].boundMetallicRoughnessTextureId = mrTex != nil ? appearance.metallicRoughnessTextureId : nil
                            existing.submeshes[idx].boundEmissiveTextureId = emTex != nil ? appearance.emissiveTextureId : nil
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

                    var subRecords: [FilamentPrimSubmeshRecord] = []
                    subRecords.reserveCapacity(visibleChannels.count)
                    for sub in visibleChannels {
                        let slot = sub.faceIndex
                        let appearance = prim.bakedAppearance(forChannelSlot: slot)
                        guard let mi = bridge.createMaterialInstance(from: mat, name: "avatar_\(prim.localId)_ch\(slot)") else {
                            continue
                        }
                        let tex = isJellyDoll ? nil : resolveGpuTexture(id: appearance.textureId, priorityTier: priorityTier, distanceSq: distSq)
                        let normTex = isJellyDoll ? nil : resolveGpuTexture(id: appearance.normalTextureId, priorityTier: priorityTier, distanceSq: distSq)
                        let mrTex = isJellyDoll ? nil : resolveGpuTexture(id: appearance.metallicRoughnessTextureId, priorityTier: priorityTier, distanceSq: distSq)
                        let emTex = isJellyDoll ? nil : resolveGpuTexture(id: appearance.emissiveTextureId, priorityTier: priorityTier, distanceSq: distSq)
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
                                appearance: appearance,
                                color: slotColor,
                                texture: tex,
                                normalTexture: normTex,
                                metallicRoughnessTexture: mrTex,
                                emissiveTexture: emTex
                            )
                        } else {
                            var tintedAppearance = appearance
                            tintedAppearance.color = slotColor
                            applyRigidMaterialParameters(
                                on: mi,
                                appearance: tintedAppearance,
                                texture: tex,
                                normalTexture: normTex,
                                metallicRoughnessTexture: mrTex,
                                emissiveTexture: emTex,
                                isUnlit: loadedMaterials[PbrCoreMaterial.primLit.rawValue] == nil,
                                metallic: Float(PbrMaterialUnifyPolicy.avatarSkinMetallic(
                                    hasPbrMaterial: appearance.pbrMaterialId != nil,
                                    resolvedMetallic: Double(appearance.metallicFactor)
                                ))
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
                            boundTextureId: tex != nil ? appearance.textureId : nil,
                            normalTextureId: appearance.normalTextureId,
                            boundNormalTextureId: normTex != nil ? appearance.normalTextureId : nil,
                            metallicRoughnessTextureId: appearance.metallicRoughnessTextureId,
                            boundMetallicRoughnessTextureId: mrTex != nil ? appearance.metallicRoughnessTextureId : nil,
                            emissiveTextureId: appearance.emissiveTextureId,
                            boundEmissiveTextureId: emTex != nil ? appearance.emissiveTextureId : nil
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
                        let tex = resolveGpuTexture(id: appearance.textureId, priorityTier: priorityTier, distanceSq: distSq)
                        let normTex = resolveGpuTexture(id: appearance.normalTextureId, priorityTier: priorityTier, distanceSq: distSq)
                        let mrTex = resolveGpuTexture(id: appearance.metallicRoughnessTextureId, priorityTier: priorityTier, distanceSq: distSq)
                        let emTex = resolveGpuTexture(id: appearance.emissiveTextureId, priorityTier: priorityTier, distanceSq: distSq)
                        existing.submeshes[idx].textureId = appearance.textureId
                        existing.submeshes[idx].boundTextureId = tex != nil ? appearance.textureId : nil
                        existing.submeshes[idx].normalTextureId = appearance.normalTextureId
                        existing.submeshes[idx].boundNormalTextureId = normTex != nil ? appearance.normalTextureId : nil
                        existing.submeshes[idx].metallicRoughnessTextureId = appearance.metallicRoughnessTextureId
                        existing.submeshes[idx].boundMetallicRoughnessTextureId = mrTex != nil ? appearance.metallicRoughnessTextureId : nil
                        existing.submeshes[idx].emissiveTextureId = appearance.emissiveTextureId
                        existing.submeshes[idx].boundEmissiveTextureId = emTex != nil ? appearance.emissiveTextureId : nil
                        bridge.setTransformMatrix(mat4, on: existing.submeshes[idx].entity)
                        applyRigidMaterialParameters(
                            on: existing.submeshes[idx].materialInstance,
                            appearance: appearance,
                            texture: tex,
                            normalTexture: normTex,
                            metallicRoughnessTexture: mrTex,
                            emissiveTexture: emTex,
                            isUnlit: existing.submeshes[idx].isUnlit,
                            isBlend: existing.submeshes[idx].isBlend,
                            isMasked: existing.submeshes[idx].isMasked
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
                    guard let resolved = resolveCanonicalPrimMaterial(appearance: appearance, isMirror: prim.isMirror),
                          let mi = bridge.createMaterialInstance(from: resolved.material, name: "prim_\(prim.localId)_f\(sub.faceIndex)") else {
                        continue
                    }
                    let useUnlit = resolved.isUnlit
                    let useBlend = resolved.isBlend
                    let useMasked = resolved.isMasked
                    let tex = resolveGpuTexture(id: appearance.textureId, priorityTier: priorityTier, distanceSq: distSq)
                    var normTex = resolveGpuTexture(id: appearance.normalTextureId, priorityTier: priorityTier, distanceSq: distSq)
                    if normTex == nil,
                       appearance.pbrMaterialId == nil,
                       LegacySurfaceMaterial.isSupportedBump(appearance.bump) {
                        let diffuseSource = appearance.textureId.flatMap { decodedDiffuseForBump[$0] }
                        normTex = legacyBumpCache.resolveNormalTexture(
                            bump: appearance.bump,
                            diffuseTextureId: appearance.textureId,
                            diffuseSource: diffuseSource
                        )
                    }
                    let mrTex = resolveGpuTexture(id: appearance.metallicRoughnessTextureId, priorityTier: priorityTier, distanceSq: distSq)
                    let emTex = resolveGpuTexture(id: appearance.emissiveTextureId, priorityTier: priorityTier, distanceSq: distSq)
                    applyRigidMaterialParameters(
                        on: mi,
                        appearance: appearance,
                        texture: tex,
                        normalTexture: normTex,
                        metallicRoughnessTexture: mrTex,
                        emissiveTexture: emTex,
                        isUnlit: useUnlit || (loadedMaterials["prim_lit"] == nil),
                        isBlend: useBlend,
                        isMasked: useMasked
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
                        culling: GltfPbrShadowPolicy.cullBackFaces(doubleSided: appearance.doubleSided),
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
                        isMasked: useMasked,
                        appliedShaderPath: resolved.shaderPath,
                        appliedAllowLitBlend: resolved.allowLitBlend,
                        vertexBuffer: sub.vertexBuffer,
                        textureId: appearance.textureId,
                        boundTextureId: tex != nil ? appearance.textureId : nil,
                        normalTextureId: appearance.normalTextureId,
                        boundNormalTextureId: normTex != nil ? appearance.normalTextureId : nil,
                        metallicRoughnessTextureId: appearance.metallicRoughnessTextureId,
                        boundMetallicRoughnessTextureId: mrTex != nil ? appearance.metallicRoughnessTextureId : nil,
                        emissiveTextureId: appearance.emissiveTextureId,
                        boundEmissiveTextureId: emTex != nil ? appearance.emissiveTextureId : nil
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
                    ownedIndexBuffers: [],
                    isAttachment: false,
                    isHiddenForCameraInside: false,
                    worldPosition: prim.position,
                    worldRotation: prim.rotation,
                    worldScale: prim.scale
                )
            }
            reclaimRetiredMaterialInstances()
        }

        private func rebuildFoliageInstanceBatches(
            from foliagePrims: [WorldRenderPrim],
            cameraPosition: SIMD3<Float>
        ) {
            destroyFoliageBatches()
            guard !foliagePrims.isEmpty else { return }

            let terrainGridSide = Int(sqrt(Double(terrainLastHeights.count)))
            let hasTerrainGrid = terrainGridSide >= 2 && terrainGridSide * terrainGridSide == terrainLastHeights.count
            let sampleTerrain: ((Float, Float) -> Float)? = hasTerrainGrid ? { [heights = terrainLastHeights] wx, wy in
                let gx = min(max(wx / 256.0 * Float(terrainGridSide - 1), 0), Float(terrainGridSide - 1))
                let gy = min(max(wy / 256.0 * Float(terrainGridSide - 1), 0), Float(terrainGridSide - 1))
                let ix = min(Int(gx), terrainGridSide - 1)
                let iy = min(Int(gy), terrainGridSide - 1)
                return heights[iy * terrainGridSide + ix]
            } : nil

            struct GroupedFoliage {
                var submesh: WorldBuiltSubmesh
                var appearance: WorldPrimFaceAppearance
                var transforms: [simd_float4x4]
                var isMasked: Bool
            }

            var grouped: [FilamentFoliageBatchKey: GroupedFoliage] = [:]
            var cachedUnitMeshes: [String: [WorldBuiltSubmesh]] = [:]

            for prim in foliagePrims {
                let isGrass = prim.pcode == PCode.grass.rawValue
                let species = isGrass
                    ? FoliageMeshGenerator.normalizedGrassSpecies(prim.treeSpecies)
                    : FoliageMeshGenerator.normalizedTreeSpecies(prim.treeSpecies)
                let dist = simd_distance(prim.position, cameraPosition)
                let detailTier: FoliageDetailTier = dist < 48.0 ? .high : (dist < 120.0 ? .medium : .low)
                let meshCacheTag = "\(prim.pcode)_\(species)_\(detailTier)"
                let submeshes: [WorldBuiltSubmesh]
                if let existing = cachedUnitMeshes[meshCacheTag] {
                    submeshes = existing
                } else {
                    let generated = isGrass
                        ? FoliageMeshGenerator.buildGrassSubmeshes(species: species, detail: detailTier)
                        : FoliageMeshGenerator.buildTreeSubmeshes(species: species, detail: detailTier)
                    cachedUnitMeshes[meshCacheTag] = generated
                    submeshes = generated
                }
                let defaultAppearances = FoliageMeshGenerator.defaultFaceAppearances(pcode: prim.pcode, species: species)
                let mat4: simd_float4x4
                if isGrass, let sampleTerrain {
                    let conformedZ = sampleTerrain(prim.position.x, prim.position.y)
                    mat4 = WorldCameraMath.modelMatrix(
                        position: SIMD3<Float>(prim.position.x, prim.position.y, conformedZ),
                        rotation: prim.rotation,
                        scale: prim.scale
                    )
                } else {
                    mat4 = modelMatrix(for: prim)
                }

                for sub in submeshes where !sub.vertices.isEmpty && !sub.indices.isEmpty {
                    let appearance = prim.faceAppearances[sub.faceIndex]
                        ?? defaultAppearances[sub.faceIndex]
                        ?? prim.appearance(forFace: sub.faceIndex)
                    var colorHasher = Hasher()
                    colorHasher.combine(Int((appearance.color.x * 255).rounded()))
                    colorHasher.combine(Int((appearance.color.y * 255).rounded()))
                    colorHasher.combine(Int((appearance.color.z * 255).rounded()))
                    colorHasher.combine(Int((appearance.color.w * 255).rounded()))
                    let key = FilamentFoliageBatchKey(
                        pcode: prim.pcode,
                        species: species,
                        detailTier: detailTier,
                        faceIndex: sub.faceIndex,
                        textureId: appearance.textureId,
                        colorHash: colorHasher.finalize()
                    )
                    let isMasked = isGrass || sub.faceIndex == FoliageMeshGenerator.canopyFaceIndex
                    if var existing = grouped[key] {
                        existing.transforms.append(mat4)
                        grouped[key] = existing
                    } else {
                        grouped[key] = GroupedFoliage(
                            submesh: sub,
                            appearance: appearance,
                            transforms: [mat4],
                            isMasked: isMasked
                        )
                    }
                }
            }

            for (key, group) in grouped where !group.transforms.isEmpty {
                let matName = group.isMasked ? FilamentMaterialName.primLitMask.rawValue : FilamentMaterialName.primLit.rawValue
                guard let mat = loadedMaterials[matName] ?? loadedMaterials["prim_lit"] ?? loadedMaterials["prim"],
                      let mi = bridge.createMaterialInstance(from: mat, name: "foliage_\(key.pcode)_\(key.species)_f\(key.faceIndex)"),
                      let vb = Self.uploadRigidVertices(group.submesh.vertices, bridge: bridge),
                      let ib = Self.uploadIndices(group.submesh.indices, bridge: bridge) else {
                    continue
                }
                let instanceCount = UInt32(group.transforms.count)
                let instanceBuffer: LPFilamentInstanceBuffer? = group.transforms.withUnsafeBufferPointer { ptr in
                    guard let base = ptr.baseAddress else { return nil }
                    return bridge.createInstanceBuffer(withCapacity: instanceCount, localTransforms: base)
                }
                guard let instanceBuffer else {
                    bridge.destroy(vb)
                    bridge.destroy(ib)
                    bridge.destroy(mi)
                    continue
                }
                let tex = resolveGpuTexture(id: group.appearance.textureId, priorityTier: TexturePriorityTier.worldMid, distanceSq: 100)
                applyRigidMaterialParameters(
                    on: mi,
                    appearance: group.appearance,
                    texture: tex,
                    isUnlit: loadedMaterials["prim_lit"] == nil,
                    isBlend: false,
                    isMasked: group.isMasked
                )
                let entity = bridge.createEntity()
                bridge.buildInstancedRenderable(
                    on: entity,
                    vertexBuffer: vb,
                    indexBuffer: ib,
                    materialInstance: mi,
                    instanceBuffer: instanceBuffer,
                    instanceCount: instanceCount,
                    boundsMin: SIMD3<Float>(-256, -256, -256),
                    boundsMax: SIMD3<Float>(512, 512, 512),
                    layerMaskSelect: UInt8(WaterRenderLayers.defaultLayerMask),
                    layerMaskValues: UInt8(WaterRenderLayers.defaultLayerMask),
                    culling: false,
                    castShadows: true,
                    receiveShadows: true
                )
                bridge.add(entity, to: scene)
                foliageBatches[key] = FilamentFoliageBatchRecord(
                    entity: entity,
                    vertexBuffer: vb,
                    indexBuffer: ib,
                    instanceBuffer: instanceBuffer,
                    materialInstance: mi,
                    instanceCount: instanceCount,
                    textureId: group.appearance.textureId,
                    boundTextureId: tex != nil ? group.appearance.textureId : nil
                )
            }
        }

        private func destroyFoliageBatches() {
            for record in foliageBatches.values {
                bridge.remove(record.entity, from: scene)
                bridge.destroyRenderableComponent(on: record.entity)
                bridge.destroy(record.entity)
                bridge.destroy(record.instanceBuffer)
                bridge.destroy(record.vertexBuffer)
                bridge.destroy(record.indexBuffer)
                bridge.destroy(record.materialInstance)
            }
            foliageBatches.removeAll()
        }

        private func applyRigidMaterialParameters(
            on mi: LPFilamentMaterialInstance,
            appearance: WorldPrimFaceAppearance,
            texture: LPFilamentTexture?,
            normalTexture: LPFilamentTexture? = nil,
            metallicRoughnessTexture: LPFilamentTexture? = nil,
            emissiveTexture: LPFilamentTexture? = nil,
            isUnlit: Bool,
            isBlend: Bool = false,
            isMasked: Bool = false,
            metallic: Float? = nil
        ) {
            bridge.setFloat4(appearance.color, forParameter: "uColor", on: mi)
            bridge.setFloat4(
                SIMD4<Float>(appearance.repeatU, appearance.repeatV, appearance.offsetU, appearance.offsetV),
                forParameter: "uUvXform",
                on: mi
            )
            bridge.setFloat(appearance.rotation, forParameter: "uRotation", on: mi)
            if !isMasked {
                bridge.setFloat(appearance.glow, forParameter: "uGlow", on: mi)
            }
            bridge.setTexture(texture ?? whiteTexture2D, samplerMode: .repeatLinear, forParameter: "uTexture", on: mi)
            bridge.setFloat(texture != nil ? 1.0 : 0.0, forParameter: "uUseTexture", on: mi)

            if isUnlit {
                bridge.setFloat3(skyConfig.sunDirection, forParameter: "uLightDir", on: mi)
                bridge.setFloat3(skyConfig.sunColor, forParameter: "uLightColor", on: mi)
                bridge.setFloat3(SIMD3<Float>(0.35, 0.38, 0.44), forParameter: "uAmbientColor", on: mi)
                bridge.setFloat(appearance.fullbright ? 1.0 : 0.0, forParameter: "uFullbright", on: mi)
            } else {
                let effectiveMetallic = metallic ?? appearance.metallicFactor
                let clampedRoughness = Float(GltfPbrShadowPolicy.clampRoughness(Double(appearance.roughnessFactor)))
                let clampedMetallic = Float(GltfPbrShadowPolicy.clampMetallic(Double(effectiveMetallic)))
                bridge.setFloat(clampedRoughness, forParameter: "uRoughness", on: mi)
                bridge.setFloat(clampedMetallic, forParameter: "uMetallic", on: mi)
                bridge.setFloat3(appearance.emissiveFactor, forParameter: "uEmissive", on: mi)
                bridge.setFloat4(appearance.baseColorTransform.khrXform, forParameter: "uKhrXform", on: mi)
                bridge.setFloat(appearance.baseColorTransform.rotation, forParameter: "uKhrRotation", on: mi)

                bridge.setFloat(normalTexture != nil ? 1.0 : 0.0, forParameter: "uUseNormalMap", on: mi)
                bridge.setFloat4(appearance.normalTransform.khrXform, forParameter: "uKhrNormalXform", on: mi)
                bridge.setFloat(appearance.normalTransform.rotation, forParameter: "uKhrNormalRotation", on: mi)
                bridge.setTexture(normalTexture ?? whiteTexture2D, samplerMode: .repeatLinear, forParameter: "uNormalMap", on: mi)

                bridge.setFloat(metallicRoughnessTexture != nil ? 1.0 : 0.0, forParameter: "uUseMetallicRoughnessMap", on: mi)
                bridge.setFloat4(appearance.metallicRoughnessTransform.khrXform, forParameter: "uKhrMrXform", on: mi)
                bridge.setFloat(appearance.metallicRoughnessTransform.rotation, forParameter: "uKhrMrRotation", on: mi)
                bridge.setTexture(metallicRoughnessTexture ?? whiteTexture2D, samplerMode: .repeatLinear, forParameter: "uMetallicRoughnessMap", on: mi)

                bridge.setFloat(emissiveTexture != nil ? 1.0 : 0.0, forParameter: "uUseEmissiveMap", on: mi)
                bridge.setFloat4(appearance.emissiveTransform.khrXform, forParameter: "uKhrEmissiveXform", on: mi)
                bridge.setFloat(appearance.emissiveTransform.rotation, forParameter: "uKhrEmissiveRotation", on: mi)
                bridge.setTexture(emissiveTexture ?? whiteTexture2D, samplerMode: .repeatLinear, forParameter: "uEmissiveMap", on: mi)

                bridge.setFloat(0.0, forParameter: "uUseProjector", on: mi)
                if isMasked {
                    bridge.setMaskThreshold(appearance.alphaCutoff, on: mi)
                }
                if appearance.doubleSided {
                    bridge.setDoubleSided(true, on: mi)
                }
            }

            if isBlend || isMasked {
                let sunZ = max(skyConfig.sunDirection.z, 0.3)
                bridge.setFloat3(waterState.fogColor, forParameter: "uWaterFogColor", on: mi)
                bridge.setFloat(waterState.fogDensity, forParameter: "uWaterFogDensity", on: mi)
                bridge.setFloat(1.0 / sunZ, forParameter: "uWaterFogKS", on: mi)
                bridge.setFloat(waterState.waterHeight, forParameter: "uWaterHeight", on: mi)
            }
        }

        private func applySkinnedMaterialParameters(
            on mi: LPFilamentMaterialInstance,
            appearance: WorldPrimFaceAppearance = WorldPrimFaceAppearance(),
            color: SIMD4<Float>,
            texture: LPFilamentTexture?,
            normalTexture: LPFilamentTexture? = nil,
            metallicRoughnessTexture: LPFilamentTexture? = nil,
            emissiveTexture: LPFilamentTexture? = nil
        ) {
            let resolvedMetallic = Float(PbrMaterialUnifyPolicy.avatarSkinMetallic(
                hasPbrMaterial: appearance.pbrMaterialId != nil,
                resolvedMetallic: Double(appearance.metallicFactor)
            ))
            let resolvedRoughness = Float(GltfPbrShadowPolicy.clampRoughness(Double(appearance.roughnessFactor)))
            bridge.setFloat4(color, forParameter: "baseColorFactor", on: mi)
            bridge.setTexture(texture ?? whiteTexture2D, samplerMode: .repeatLinear, forParameter: "baseColorMap", on: mi)
            bridge.setFloat(texture != nil ? 1.0 : 0.0, forParameter: "useBaseColorMap", on: mi)
            bridge.setFloat(resolvedMetallic, forParameter: "metallicFactor", on: mi)
            bridge.setFloat(resolvedRoughness, forParameter: "roughnessFactor", on: mi)
            bridge.setFloat3(appearance.emissiveFactor, forParameter: "emissiveFactor", on: mi)
            bridge.setFloat(appearance.glow, forParameter: "glowStrength", on: mi)
            bridge.setFloat4(
                SIMD4<Float>(appearance.repeatU, appearance.repeatV, appearance.offsetU, appearance.offsetV),
                forParameter: "uvTransform",
                on: mi
            )
            bridge.setFloat(appearance.rotation, forParameter: "uvRotation", on: mi)
            bridge.setFloat(normalTexture != nil ? 1.0 : 0.0, forParameter: "useNormalMap", on: mi)
            bridge.setTexture(normalTexture ?? whiteTexture2D, samplerMode: .repeatLinear, forParameter: "normalMap", on: mi)
            bridge.setFloat(metallicRoughnessTexture != nil ? 1.0 : 0.0, forParameter: "useMrMap", on: mi)
            bridge.setTexture(metallicRoughnessTexture ?? whiteTexture2D, samplerMode: .repeatLinear, forParameter: "mrMap", on: mi)
            bridge.setFloat(emissiveTexture != nil ? 1.0 : 0.0, forParameter: "useEmissiveMap", on: mi)
            bridge.setTexture(emissiveTexture ?? whiteTexture2D, samplerMode: .repeatLinear, forParameter: "emissiveMap", on: mi)
        }

        // MARK: - Streamed 2D Texture Uploads (`WorldTextureUploadDriver`)

        override func evictTextures(_ ids: Set<UUID>) {
            guard !ids.isEmpty, !isDestroyed else { return }
            // Explicit eviction is deliberate: never requeue.
            evictedTextureRequeue.forget(ids: ids)
            _ = textureUploadDriver.evictTextures(ids) { [weak self] id, texture in
                guard let self else { return }
                self.rebindTextureReferences(for: id, to: self.whiteTexture2D, enabled: false)
                self.bridge.destroy(texture)
            }
            super.evictTextures(ids)
        }

        override func evictLocalTextures() {
            guard !isDestroyed else { return }
            evictedTextureRequeue.forget(ids: Set(
                evictedTextureRequeue.pending.filter {
                    LocalTextureRegistry.isLocalTextureId($0)
                }
            ))
            _ = textureUploadDriver.evictLocalTextures { [weak self] id, texture in
                guard let self else { return }
                self.rebindTextureReferences(for: id, to: self.whiteTexture2D, enabled: false)
                self.bridge.destroy(texture)
            }
            super.evictLocalTextures()
        }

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
            textureUploadDriver.pumpAndUploadWithEntry(
                fetcher: textureFetchSource,
                canContinue: { [weak self] in
                    guard let self else { return false }
                    return self.isRunning && self.isForegroundActive && !self.isDestroyed
                },
                consumeImmediately: false,
                createTexture: { [weak self] req, entry, rgba in
                    guard let self else { return nil }
                    let isPreviewMip = entry.data.isPreviewMip
                    let texId = req.id
                    return FilamentTextureUploads.upload2DCompressedOrFallback(
                        bridge: self.bridge,
                        width: entry.data.width,
                        height: entry.data.height,
                        rgbaTopDown: rgba,
                        hasAlpha: entry.data.hasAlpha,
                        profile: self.textureCompressionProfile,
                        blockCompressor: self.textureUploadDriver.blockCompressor,
                        generateMipmaps: true,
                        onUploadComplete: { [weak self] in
                            let consume = { [weak self] in
                                guard let self,
                                      self.isRunning,
                                      self.isForegroundActive,
                                      !self.isDestroyed else { return }
                                if UploadedCpuEvictionPolicy.shouldConsumeTexture(
                                    isPreviewMip: isPreviewMip
                                ) {
                                    _ = self.textureUploadDriver.resourcePool
                                        .consumeAfterGpuUpload(id: texId)
                                }
                            }
                            if Thread.isMainThread {
                                consume()
                            } else {
                                DispatchQueue.main.async(execute: consume)
                            }
                        }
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
                    guard let self else { return }
                    self.evictedTextureRequeue.noteInstalled(id: id)
                    self.rebindTextureReferences(for: id, to: tex, enabled: true)
                },
                onResidencyEvict: { [weak self] id, texture in
                    guard let self else { return }
                    let referenced = self.rebindTextureReferences(
                        for: id, to: self.whiteTexture2D, enabled: false
                    )
                    self.evictedTextureRequeue.noteEvicted(
                        id: id, stillReferenced: referenced
                    )
                    self.bridge.destroy(texture)
                },
                flushAndWait: { [weak self] in
                    guard let self, !self.isDestroyed else { return true }
                    return self.bridge.flushAndWait(
                        withTimeoutNs: UInt64(
                            SwapChainLifecycle.surfaceDestroyFlushTimeoutNs
                        )
                    )
                }
            )
        }

        /// Rebinds every record referencing `textureId`;
        /// returns whether any record still references it
        /// (session 1838 requeue-on-evict input).
        @discardableResult
        private func rebindTextureReferences(
            for textureId: UUID,
            to texture: LPFilamentTexture,
            enabled: Bool
        ) -> Bool {
            let flag: Float = enabled ? 1.0 : 0.0
            var referenced = false
            for (localId, var record) in primEntities {
                var modified = false
                for idx in record.submeshes.indices {
                    let mi = record.submeshes[idx].materialInstance
                    let isSkinned = record.submeshes[idx].isSkinned
                    if record.submeshes[idx].textureId == textureId {
                        if isSkinned {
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
                    if record.submeshes[idx].normalTextureId == textureId {
                        bridge.setTexture(texture, samplerMode: .repeatLinear, forParameter: isSkinned ? "normalMap" : "uNormalMap", on: mi)
                        bridge.setFloat(flag, forParameter: isSkinned ? "useNormalMap" : "uUseNormalMap", on: mi)
                        record.submeshes[idx].boundNormalTextureId = enabled ? textureId : nil
                        modified = true
                    }
                    if record.submeshes[idx].metallicRoughnessTextureId == textureId {
                        bridge.setTexture(texture, samplerMode: .repeatLinear, forParameter: isSkinned ? "mrMap" : "uMetallicRoughnessMap", on: mi)
                        bridge.setFloat(flag, forParameter: isSkinned ? "useMrMap" : "uUseMetallicRoughnessMap", on: mi)
                        record.submeshes[idx].boundMetallicRoughnessTextureId = enabled ? textureId : nil
                        modified = true
                    }
                    if record.submeshes[idx].emissiveTextureId == textureId {
                        bridge.setTexture(texture, samplerMode: .repeatLinear, forParameter: isSkinned ? "emissiveMap" : "uEmissiveMap", on: mi)
                        bridge.setFloat(flag, forParameter: isSkinned ? "useEmissiveMap" : "uUseEmissiveMap", on: mi)
                        record.submeshes[idx].boundEmissiveTextureId = enabled ? textureId : nil
                        modified = true
                    }
                }
                if modified {
                    referenced = true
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
                    referenced = true
                    hudEntities[localId] = record
                }
            }
            for (key, var record) in particleBatches where key.textureId == textureId {
                bridge.setTexture(texture, samplerMode: .clampLinear, forParameter: "uTexture", on: record.materialInstance)
                bridge.setFloat(enabled ? 2.0 : 0.0, forParameter: "uUseTexture", on: record.materialInstance)
                record.boundTextureId = enabled ? textureId : nil
                referenced = true
                particleBatches[key] = record
            }
            for (key, var record) in foliageBatches where record.textureId == textureId {
                bridge.setTexture(texture, samplerMode: .repeatLinear, forParameter: "uTexture", on: record.materialInstance)
                bridge.setFloat(flag, forParameter: "uUseTexture", on: record.materialInstance)
                record.boundTextureId = enabled ? textureId : nil
                referenced = true
                foliageBatches[key] = record
            }
            if enabled {
                pumpTerrainPbrTextures()
            }
            return referenced
        }

        private func evictAllGpuTexturesSafely(_ textures: [UUID: LPFilamentTexture]) {
            for (localId, var record) in primEntities {
                var modified = false
                for idx in record.submeshes.indices {
                    let mi = record.submeshes[idx].materialInstance
                    let isSkinned = record.submeshes[idx].isSkinned
                    if record.submeshes[idx].boundTextureId != nil {
                        bridge.setTexture(whiteTexture2D, samplerMode: .repeatLinear, forParameter: isSkinned ? "baseColorMap" : "uTexture", on: mi)
                        bridge.setFloat(0.0, forParameter: isSkinned ? "useBaseColorMap" : "uUseTexture", on: mi)
                        record.submeshes[idx].boundTextureId = nil
                        modified = true
                    }
                    if record.submeshes[idx].boundNormalTextureId != nil {
                        bridge.setTexture(whiteTexture2D, samplerMode: .repeatLinear, forParameter: isSkinned ? "normalMap" : "uNormalMap", on: mi)
                        bridge.setFloat(0.0, forParameter: isSkinned ? "useNormalMap" : "uUseNormalMap", on: mi)
                        record.submeshes[idx].boundNormalTextureId = nil
                        modified = true
                    }
                    if record.submeshes[idx].boundMetallicRoughnessTextureId != nil {
                        bridge.setTexture(whiteTexture2D, samplerMode: .repeatLinear, forParameter: isSkinned ? "mrMap" : "uMetallicRoughnessMap", on: mi)
                        bridge.setFloat(0.0, forParameter: isSkinned ? "useMrMap" : "uUseMetallicRoughnessMap", on: mi)
                        record.submeshes[idx].boundMetallicRoughnessTextureId = nil
                        modified = true
                    }
                    if record.submeshes[idx].boundEmissiveTextureId != nil {
                        bridge.setTexture(whiteTexture2D, samplerMode: .repeatLinear, forParameter: isSkinned ? "emissiveMap" : "uEmissiveMap", on: mi)
                        bridge.setFloat(0.0, forParameter: isSkinned ? "useEmissiveMap" : "uUseEmissiveMap", on: mi)
                        record.submeshes[idx].boundEmissiveTextureId = nil
                        modified = true
                    }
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
            for (key, var record) in particleBatches where record.boundTextureId != nil {
                bridge.setTexture(whiteTexture2D, samplerMode: .clampLinear, forParameter: "uTexture", on: record.materialInstance)
                bridge.setFloat(0.0, forParameter: "uUseTexture", on: record.materialInstance)
                record.boundTextureId = nil
                particleBatches[key] = record
            }
            for (key, var record) in foliageBatches where record.boundTextureId != nil {
                bridge.setTexture(whiteTexture2D, samplerMode: .repeatLinear, forParameter: "uTexture", on: record.materialInstance)
                bridge.setFloat(0.0, forParameter: "uUseTexture", on: record.materialInstance)
                record.boundTextureId = nil
                foliageBatches[key] = record
            }
            for tex in textures.values {
                bridge.destroy(tex)
            }
        }

        private func applyWaterDriver(step: FilamentFrameStepOutput, pose: WorldEngineCameraPose) {
            guard let waterMi = sharedInstances["water"],
                  let underwaterMi = sharedInstances["underwater"] else { return }
            let waterLitMi = sharedInstances["water_lit"]
            let surfaceInstances = [waterMi, waterLitMi].compactMap { $0 }

            for surfaceMi in surfaceInstances {
                switch step.waterEnvBindAction {
                case .noOpUnchanged:
                    break
                case .bindTexture(let flag):
                    if let envTex = pipeline.reflectionsManager.reflections as? LPFilamentTexture {
                        bridge.setTexture(envTex, samplerMode: .repeatLinear, forParameter: "uEnvironmentMap", on: surfaceMi)
                        bridge.setFloat(flag, forParameter: "uUseEnvironmentMap", on: surfaceMi)
                    }
                case .bindWhitePlaceholder(let flag):
                    bridge.setTexture(whiteCubemap, samplerMode: .repeatLinear, forParameter: "uEnvironmentMap", on: surfaceMi)
                    bridge.setFloat(flag, forParameter: "uUseEnvironmentMap", on: surfaceMi)
                }

                switch step.waterRefractionBindAction {
                case .noOpUnchanged:
                    break
                case .bindTexture(let flag):
                    if let refrTex = pipeline.refractionPass?.texture as? LPFilamentTexture {
                        bridge.setTexture(
                            refrTex,
                            samplerMode: .clampLinear,
                            forParameter: RefractionMapSampler.uniformName,
                            on: surfaceMi
                        )
                        bridge.setFloat(flag, forParameter: "uUseRefraction", on: surfaceMi)
                    }
                    if let depthTex = pipeline.refractionPass?.depthTexture as? LPFilamentTexture {
                        bridge.setTexture(depthTex, samplerMode: .clampNearest, forParameter: "uRefractionDepthMap", on: surfaceMi)
                        bridge.setFloat(flag, forParameter: "uUseRefractionDepth", on: surfaceMi)
                    } else {
                        bridge.setTexture(whiteTexture2D, samplerMode: .clampNearest, forParameter: "uRefractionDepthMap", on: surfaceMi)
                        bridge.setFloat(0.0, forParameter: "uUseRefractionDepth", on: surfaceMi)
                    }
                case .bindWhitePlaceholder(let flag):
                    bridge.setTexture(
                        whiteTexture2D,
                        samplerMode: .clampLinear,
                        forParameter: RefractionMapSampler.uniformName,
                        on: surfaceMi
                    )
                    bridge.setFloat(flag, forParameter: "uUseRefraction", on: surfaceMi)
                    bridge.setTexture(whiteTexture2D, samplerMode: .clampNearest, forParameter: "uRefractionDepthMap", on: surfaceMi)
                    bridge.setFloat(0.0, forParameter: "uUseRefractionDepth", on: surfaceMi)
                }

                bridge.setFloat(step.weatherTimeSeconds, forParameter: "uTime", on: surfaceMi)
                bridge.setFloat(pipeline.waterHeightMeters, forParameter: "uWaterHeight", on: surfaceMi)
                bridge.setFloat(WorldCameraMath.nearPlaneMeters, forParameter: "uDepthNear", on: surfaceMi)
                bridge.setFloat(WorldCameraMath.farPlaneMeters, forParameter: "uDepthFar", on: surfaceMi)
                bridge.setFloat(WaterShorelineDefaults.shoreFadeDepthMeters, forParameter: "uShoreFadeDepth", on: surfaceMi)
                bridge.setFloat(WaterShorelineDefaults.shoreFoamDepthMeters, forParameter: "uShoreFoamDepth", on: surfaceMi)
                bridge.setFloat(WaterShorelineDefaults.shoreFoamStrength, forParameter: "uShoreFoamStrength", on: surfaceMi)
                bridge.setFloat3(
                    waterState.fogColor,
                    forParameter: WaterMaterialDriverPolicy.waterFogSyncUniforms[0],
                    on: surfaceMi
                )
                bridge.setFloat(
                    waterState.fogDensity,
                    forParameter: WaterMaterialDriverPolicy.waterFogSyncUniforms[1],
                    on: surfaceMi
                )
            }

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

            let isUnderwater = step.waterSwapPlan.appliedAfter
            let wantLitWater = !isUnderwater && (appliedSunShadowActive == true) && waterLitMi != nil
            let shadowChanged = waterShadowSwitchState.update(
                underwater: isUnderwater,
                receiveShadows: wantLitWater
            )
            if step.waterSwapPlan.setMaterialInstance || shadowChanged {
                let targetInstance: LPFilamentMaterialInstance
                if isUnderwater {
                    targetInstance = underwaterMi
                } else if wantLitWater, let litMi = waterLitMi {
                    targetInstance = litMi
                } else {
                    targetInstance = waterMi
                }
                bridge.setMaterialInstance(targetInstance, atPrimitiveIndex: 0, on: waterEntity)
                bridge.setReceiveShadows(wantLitWater, on: waterEntity)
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
            let uniforms = step.weatherUniforms
            bridge.setFloat3(uniforms.cameraPos, forParameter: "uCameraPos", on: weatherMi)
            bridge.setFloat3(uniforms.volumeSize, forParameter: "uVolumeSize", on: weatherMi)
            bridge.setFloat(uniforms.time, forParameter: "uTime", on: weatherMi)
            bridge.setFloat(uniforms.density, forParameter: "uDensity", on: weatherMi)
            bridge.setFloat(uniforms.kind, forParameter: "uKind", on: weatherMi)
            bridge.setFloat(uniforms.fallSpeed, forParameter: "uFallSpeed", on: weatherMi)
            bridge.setFloat2(uniforms.windDrift, forParameter: "uWindDrift", on: weatherMi)
            bridge.setFloat2(uniforms.dropSize, forParameter: "uDropSize", on: weatherMi)
            bridge.setFloat(uniforms.swayAmp, forParameter: "uSwayAmp", on: weatherMi)
            bridge.setFloat3(uniforms.tint, forParameter: "uTint", on: weatherMi)
            bridge.setFloat(uniforms.lightningBoost, forParameter: "uLightningBoost", on: weatherMi)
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
                let elapsed = max(now - lastFpsWindowTimestamp, 0.001)
                let fps = Int((Double(framesInCurrentWindow) / elapsed).rounded())
                let meanMs = Float((elapsed * 1_000.0) / Double(max(framesInCurrentWindow, 1)))
                measuredFps = fps
                frameTelemetry = framePacingTelemetry.toDiagnosticsTelemetry(
                    fps: fps,
                    targetFps: targetFrameRate,
                    meanFrameMs: meanMs,
                    nowNanos: Int64(DispatchTime.now().uptimeNanoseconds)
                )
                framesInCurrentWindow = 0
                lastFpsWindowTimestamp = now
                onFpsSample?(fps)
            }

            measuredCulledCount = step.culledCount
            measuredDrawnCount = step.drawnCount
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
                            FilamentTextureUploads.uploadCubeFace(
                                bridge: self.bridge,
                                face: UInt32(face),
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
                createTargetWithDepth: { [weak self] viewObj, width, height -> (AnyObject, AnyObject, AnyObject?)? in
                    guard let self, !self.isDestroyed,
                          let view = viewObj as? LPFilamentView,
                          let rt = self.bridge.createOffscreenRenderTarget(withWidth: UInt32(width), height: UInt32(height)) else {
                        return nil
                    }
                    self.bridge.setRenderTarget(rt, on: view)
                    self.bridge.setViewportX(0, y: 0, width: UInt32(width), height: UInt32(height), on: view)
                    return (rt, rt.colorTexture, rt.depthTexture)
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

        // MARK: - Renderer Crash-Safety Breadcrumbs & Scene Dirty/Motion Contracts

        private var regionBreadcrumbGate = RegionBreadcrumbGate()
        private var lastBreadcrumbCategory: String?
        private var lastBreadcrumbMessage: String?

        /// Records a region transition breadcrumb only when `(handle, name)` changes
        /// and consecutive `(category, message)` duplicates are suppressed
        /// (`RendererCrashSafetyPolicy`).
        @discardableResult
        func recordRegionBreadcrumb(handle: UInt64?, name: String?) -> String? {
            guard let regionName = regionBreadcrumbGate.regionToBreadcrumb(
                handle: handle,
                name: name
            ) else {
                return nil
            }
            let category = "region"
            let sanitized = String(regionName.prefix(240))
            guard !BreadcrumbDedupe.shouldSuppress(
                lastCategory: lastBreadcrumbCategory,
                lastSanitizedMessage: lastBreadcrumbMessage,
                category: category,
                sanitizedMessage: sanitized
            ) else {
                return nil
            }
            lastBreadcrumbCategory = category
            lastBreadcrumbMessage = sanitized
            return sanitized
        }

        /// Evaluates camera-inside alpha-blend hide with the policy's default margin.
        static func shouldHideAlphaPrimForCamera(
            shaderPaths: [String],
            isAvatarOrAttachment: Bool,
            eye: CameraVec3,
            center: CameraVec3,
            halfExtents: CameraVec3,
            worldRot: CameraQuat,
            nearMargin: Float = CameraInsideAlphaPolicy.defaultNearMargin
        ) -> Bool {
            CameraInsideAlphaPolicy.shouldHide(
                shaderPaths: shaderPaths,
                isAvatarOrAttachment: isAvatarOrAttachment,
                eye: eye,
                center: center,
                halfExtents: halfExtents,
                worldRot: worldRot,
                nearMargin: nearMargin
            )
        }

        /// Scene dirty-motion, LOD, transparency, media, and water-marker helpers
        /// governed by `SceneDirtyMotionPolicy`.
        static let motionQueueCapacity = SceneDirtyMotionPolicy.maxDirtyMotionIds
        static let motionLinksetDepthLimit = SceneDirtyMotionPolicy.linksetDepthLimit
        static let minLodFactor = SceneDirtyMotionPolicy.minEffectiveLodFactor
        static let fallbackSyncIntervalNanos = SceneDirtyMotionPolicy.glesFullSyncIntervalNanos
        static let transparentFaceAlphaThreshold = SceneDirtyMotionPolicy.transparentAlphaThreshold
        static let minMeshRadius = SceneDirtyMotionPolicy.meshRadiusFloor

        static func recordObjectDirtyFacts(
            previous: SceneDirtyMotionPolicy.ObjectFacts?,
            next: SceneDirtyMotionPolicy.ObjectFacts,
            children: [Int64: [Int64]],
            hasText: [Int64: Bool],
            mediaDirtyIds: inout Set<Int64>,
            waterDirtyIds: inout Set<Int64>,
            waterTrackerMarked: inout Set<UUID>
        ) -> SceneDirtyMotionPolicy.DirtyRecord {
            let record = SceneDirtyMotionPolicy.recordDirty(prev: previous, next: next)
            if record.mediaDirty {
                mediaDirtyIds.insert(next.localId)
            }
            if record.waterDirty {
                waterDirtyIds.insert(next.localId)
            }
            if record.attachmentLinkChanged {
                for desc in SceneDirtyMotionPolicy.waterDescendants(
                    root: next.localId,
                    children: children,
                    hasText: hasText
                ) {
                    waterDirtyIds.insert(desc)
                }
            }
            if let killed = record.killedFullId {
                SceneDirtyMotionPolicy.trackerRemoveAll(
                    marked: &waterTrackerMarked,
                    killed: [killed]
                )
            }
            return record
        }

        static func drainAndEvaluateDirtyMedia(
            dirtyIds: inout Set<Int64>,
            presentIds: Set<Int64>,
            allObjects: [SceneDirtyMotionPolicy.ObjectFacts],
            markAllOnCapArrival: Bool,
            launched: Int,
            launchCap: Int,
            hasFullId: Bool,
            versionParses: Bool,
            isNewer: Bool,
            fetchActive: Bool,
            inCooldown: Bool
        ) -> (drained: [Int64], action: SceneDirtyMotionPolicy.MediaAction) {
            if markAllOnCapArrival {
                dirtyIds.formUnion(SceneDirtyMotionPolicy.markAllMediaDirty(objects: allObjects))
            }
            let drained = SceneDirtyMotionPolicy.drainDirty(ids: &dirtyIds, present: presentIds)
            let action = SceneDirtyMotionPolicy.mediaAction(
                launched: launched,
                launchCap: launchCap,
                hasFullId: hasFullId,
                versionParses: versionParses,
                isNewer: isNewer,
                fetchActive: fetchActive,
                inCooldown: inCooldown
            )
            if action == .requeue, let first = drained.first {
                SceneDirtyMotionPolicy.requeue(id: first, into: &dirtyIds, present: presentIds)
            }
            return (drained, action)
        }

        static func evaluateWaterMarkerEligibility(
            attachmentPoint: Int,
            hasAttachmentRoot: Bool,
            isAvatar: Bool,
            hasFullId: Bool,
            isMarker: Bool,
            isTracked: Bool,
            noteEvent: Int,
            hasCircuit: Bool,
            launched: Int,
            launchCap: Int
        ) -> (eligible: Bool, action: SceneDirtyMotionPolicy.WaterAction) {
            let eligible = SceneDirtyMotionPolicy.waterEligible(
                attachmentPoint: attachmentPoint,
                hasAttachmentRoot: hasAttachmentRoot,
                isAvatar: isAvatar
            )
            let action = SceneDirtyMotionPolicy.waterAction(
                hasFullId: hasFullId,
                isMarker: isMarker,
                isTracked: isTracked,
                noteEvent: noteEvent,
                hasCircuit: hasCircuit,
                launched: launched,
                launchCap: launchCap
            )
            return (eligible, action)
        }

        static func evaluateMotionLodAndTransparency(
            lodFactor: Float,
            lodScaleMultiplier: Float,
            isMesh: Bool,
            hasMeshLod: Bool,
            desiredLod: String?,
            currentLod: String?,
            scale: (Float, Float, Float),
            hasOwnerAvatar: Bool,
            attachmentMinRadius: Float,
            useAlphaMask: Bool,
            alpha: Float,
            bomClearAlphaSkin: Bool,
            texHasAlpha: Bool,
            structuralChanged: Bool,
            forceSync: Bool,
            motionOverflowed: Bool,
            motionCount: Int,
            nanosSinceSync: Int64
        ) -> (
            effectiveLod: Float,
            lodChanged: Bool,
            meshRadius: Float,
            isTransparent: Bool,
            fallbackAction: SceneDirtyMotionPolicy.FrameAction
        ) {
            let effectiveLod = SceneDirtyMotionPolicy.effectiveLodFactor(
                lodFactor: lodFactor,
                lodScaleMultiplier: lodScaleMultiplier
            )
            let changed = SceneDirtyMotionPolicy.lodChanged(
                isMesh: isMesh,
                hasMeshLod: hasMeshLod,
                desiredLod: desiredLod,
                currentLod: currentLod
            )
            let radius = SceneDirtyMotionPolicy.glesMeshRadius(
                scale: scale,
                hasOwnerAvatar: hasOwnerAvatar,
                attachmentMinRadius: attachmentMinRadius
            )
            let transparent = SceneDirtyMotionPolicy.isTransparentFace(
                useAlphaMask: useAlphaMask,
                alpha: alpha,
                bomClearAlphaSkin: bomClearAlphaSkin,
                texHasAlpha: texHasAlpha
            )
            let fallbackAction = SceneDirtyMotionPolicy.glesFrame(
                structuralChanged: structuralChanged,
                forceSync: forceSync,
                motionOverflowed: motionOverflowed,
                motionCount: motionCount,
                nanosSinceSync: nanosSinceSync
            )
            return (effectiveLod, changed, radius, transparent, fallbackAction)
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
