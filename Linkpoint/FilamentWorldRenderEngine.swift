// Linkpoint for iOS — Native Filament v1.81.0 Metal World Render Engine.
//
// Subclasses `BaseWorldRenderEngine` and conforms to `WorldRenderEngine` with
// `backend == .metal`, loading all 20 pre-compiled v81 Metal `.filamat` bundles
// from `Linkpoint/Materials/` and driving them through `LPFilamentMetalBridge`
// (`FilamentMetalBridge.h` / `FilamentMetalBridge.mm`).
//
// Wires all nine previously-dormant rendering modules + `BackgroundFramePrepWorker`
// + `SwapChainLifecyclePolicy` into the live `CADisplayLink` frame loop:
//   - `WaterMaterialDriverPolicy` (water/underwater instance swap + env/refraction binds)
//   - `ReflectionsManager` + `DynamicCubemap` (R11F_G11F_B10F per-face cubemap + skybox + IBL)
//   - `RefractionPass` (half-res offscreen behind-water pass, water layer deselected, post OFF)
//   - `MeshSkinner` (avatar joint palette uploaded via `RenderableManager::setBones`)
//   - `SpatialOctree` + `SharedSceneCuller` + `BackgroundFramePrepWorker` (octree culling)
//   - `SpotShadow` (2-slot spot shadow-map winners) + `SunShadow` (4-split sun CSM)
//   - `WeatherPrecipMaterial` (foreground-only `uTime` + 11 precipitation uniforms)
//   - `SwapChainLifecyclePolicy` (1.2 s bounded flush & deferred drain on background/teardown)
//
// Guarded with `#if os(iOS)` so `Package.swift` pure-Swift `swift test`,
// macOS, and visionOS targets build without linking iOS-only Filament.xcframework.

#if os(iOS)
    import Foundation
    import Metal
    import QuartzCore
    import simd
    import UIKit

    // MARK: - CAMetalLayer Host View for Filament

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

        // All 20 loaded v81 .filamat materials
        private(set) var loadedMaterials: [String: LPFilamentMaterial] = [:]
        private var sharedInstances: [String: LPFilamentMaterialInstance] = [:]

        // Shared procedural GPU geometry & placeholders
        private var terrainVertexBuffer: LPFilamentVertexBuffer
        private var terrainIndexBuffer: LPFilamentIndexBuffer
        private var lastTerrainFingerprint: Int = 0
        private var currentWaterHeight: Float = 20.0
        private let terrainEntity: LPFilamentEntity
        private let cubeVertexBuffer: LPFilamentVertexBuffer
        private let cubeIndexBuffer: LPFilamentIndexBuffer
        private let avatarVertexBuffer: LPFilamentVertexBuffer
        private let avatarIndexBuffer: LPFilamentIndexBuffer
        private let waterVertexBuffer: LPFilamentVertexBuffer
        private let waterIndexBuffer: LPFilamentIndexBuffer
        private let waterEntity: LPFilamentEntity
        private let weatherVertexBuffer: LPFilamentVertexBuffer
        private let weatherIndexBuffer: LPFilamentIndexBuffer
        private let weatherEntity: LPFilamentEntity
        private let whiteTexture2D: LPFilamentTexture
        private let whiteCubemap: LPFilamentTexture

        // Active dynamic entities
        private var primEntities: [Int64: (entity: LPFilamentEntity, materialInstance: LPFilamentMaterialInstance, isAvatar: Bool)] = [:]
        private var punctualLightEntities: [Int64: LPFilamentEntity] = [:]
        private var activeIndirectLight: LPFilamentIndirectLight?

        // Frame pipeline coordinator (9 rendering modules + BackgroundFramePrepWorker)
        private let pipeline: FilamentFramePipelineCoordinator
        private lazy var reflectionsEngine = makeReflectionsEngine()
        private lazy var refractionPassEngine = makeRefractionPassEngine()

        // SwapChain lifecycle & display link
        private weak var metalLayerView: FilamentMetalLayerView?
        private var displayLink: CADisplayLink?
        private lazy var displayLinkProxy = FilamentDisplayLinkProxy(engine: self)
        private var deferredDrainWorkItem: DispatchWorkItem?
        private var lifecycleObservers: [NSObjectProtocol] = []
        private var isDestroyed = false
        private var isForegroundActive = true
        private var lastFrameTimestampNs: Int64 = 0
        private var lastFpsWindowTimestamp: CFTimeInterval = 0
        private var framesInCurrentWindow: Int = 0
        private var viewportDrawableSize = CGSize(width: 1, height: 1)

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
                    self?.scheduleDeferredSwapChainDrain(delayMs: delayMs)
                },
                cancelDeferredDrain: { [weak self] in
                    self?.deferredDrainWorkItem?.cancel()
                    self?.deferredDrainWorkItem = nil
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
                // Plain init is nullable (nil on Metal failure, same as the
                // designated initWithError:); unwrap instead of assigning the
                // optional (Appetize step 12, 28f95ab2).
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

            // 2. Load & validate all 20 pre-compiled v81 .filamat bundles
            let packages: [String: FilamentMaterialPackage]
            do {
                packages = try FilamentMaterialCatalog.loadAllPrecompiledBundles(from: materialBundle)
            } catch {
                createdBridge.destroyEngine()
                throw InitError.materialLoadFailed(error.localizedDescription)
            }

            var compiledMaterials: [String: LPFilamentMaterial] = [:]
            compiledMaterials.reserveCapacity(packages.count)
            for name in MaterialBundlePolicy.catalog {
                guard let pkg = packages[name] else {
                    createdBridge.destroyEngine()
                    throw InitError.materialLoadFailed("Missing material \(name)")
                }
                do {
                    let mat = try createdBridge.createMaterial(withPackageData: pkg.data)
                    compiledMaterials[name] = mat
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

            // Configure main View (layer 0 + water layer 1, shadows, LINEAR color grading, bloom)
            createdBridge.setScene(createdScene, on: createdMainView)
            createdBridge.setCamera(createdCamera, on: createdMainView)
            createdBridge.setVisibleLayersSelect(
                UInt8(WaterRenderLayers.mainViewLayers),
                values: UInt8(WaterRenderLayers.mainViewLayers),
                on: createdMainView
            )
            createdBridge.setShadowingEnabled(true, on: createdMainView)
            createdBridge.configureLinearColorGrading(on: createdMainView)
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

            // 5. Build shared GPU meshes (terrain, rigid prim cube, skinned avatar, water plane, weather volume)
            let terrainMesh = WorldProceduralGeometry.buildTerrainMesh(cellsPerSide: 32)
            let cubeMesh = WorldProceduralGeometry.buildUnitCube()
            let waterMesh = Self.buildWaterPlaneMesh(waterZ: 20.0)
            let weatherMesh = Self.buildWeatherQuadMesh()

            guard let tVB = Self.uploadRigidVertices(terrainMesh.vertices, bridge: createdBridge),
                  let tIB = Self.uploadIndices(terrainMesh.indices, bridge: createdBridge),
                  let cVB = Self.uploadRigidVertices(cubeMesh.vertices, bridge: createdBridge),
                  let cIB = Self.uploadIndices(cubeMesh.indices, bridge: createdBridge),
                  let aVB = Self.uploadSkinnedVertices(cubeMesh.vertices, bridge: createdBridge),
                  let aIB = Self.uploadIndices(cubeMesh.indices, bridge: createdBridge),
                  let wVB = Self.uploadRigidVertices(waterMesh.vertices, bridge: createdBridge),
                  let wIB = Self.uploadIndices(waterMesh.indices, bridge: createdBridge),
                  let pVB = Self.uploadRigidVertices(weatherMesh.vertices, bridge: createdBridge),
                  let pIB = Self.uploadIndices(weatherMesh.indices, bridge: createdBridge) else {
                createdBridge.destroy(tex2D)
                createdBridge.destroy(cubeWhite)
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
            self.avatarVertexBuffer = aVB
            self.avatarIndexBuffer = aIB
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
            self.pipeline = FilamentFramePipelineCoordinator(initialSkybox: initialFlatSkybox)

            super.init(backend: .metal)

            // 6. Initialize shared material instances, scene entities, refraction pass, and sun light
            setupSharedSceneEntities()
            pipeline.installRefractionPass(engine: refractionPassEngine, scene: createdScene, camera: createdCamera)
            pipeline.syncScenePrims(scenePrims)
            rebuildPrimEntities(from: scenePrims)
            installLifecycleObservers()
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
            metalLayerView = nil
        }

        private func handleDrawableResize(boundsSize: CGSize, scale: CGFloat) {
            let w = max(Int((boundsSize.width * scale).rounded()), 1)
            let h = max(Int((boundsSize.height * scale).rounded()), 1)
            viewportDrawableSize = CGSize(width: w, height: h)
            bridge.setViewportX(0, y: 0, width: UInt32(w), height: UInt32(h), on: mainView)
            pipeline.resizeRefractionPass(viewportWidth: w, viewportHeight: h)
        }

        // MARK: - WorldRenderEngine Lifecycle

        override func start() {
            guard !isDestroyed else { return }
            super.start()
            if isForegroundActive {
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
            super.pauseForBackground()
            stopDisplayLink()
            // Retire window swapchain within 1.2 s budget before iOS suspends.
            _ = swapChainPolicy.onSurfaceDestroyed()
        }

        override func resumeFromBackground() {
            guard !isDestroyed else { return }
            isForegroundActive = true
            super.resumeFromBackground()
            if let layerView = metalLayerView {
                _ = swapChainPolicy.onSurfaceCreated { [bridge, metalLayer = layerView.metalLayer] in
                    bridge.createSwapChain(with: metalLayer)
                        ?? bridge.createHeadlessSwapChain(withWidth: 1, height: 1)!
                }
                startDisplayLink()
            }
        }

        override func tearDown() {
            guard !isDestroyed else { return }
            isDestroyed = true
            isForegroundActive = false
            super.tearDown()

            stopDisplayLink()
            removeLifecycleObservers()
            deferredDrainWorkItem?.cancel()
            deferredDrainWorkItem = nil

            // Unbind water env/refraction maps BEFORE ReflectionsManager destroys cubemap
            // (WaterMaterialDriverPolicy.unbindBeforeUninstall).
            if let waterMi = sharedInstances["water"] {
                bridge.setTexture(whiteCubemap, samplerMode: .repeatLinear, forParameter: "uEnvironmentMap", on: waterMi)
                bridge.setFloat(0, forParameter: "uUseEnvironmentMap", on: waterMi)
                bridge.setTexture(whiteTexture2D, samplerMode: .clampLinear, forParameter: "uRefractionMap", on: waterMi)
                bridge.setFloat(0, forParameter: "uUseRefraction", on: waterMi)
            }

            bridge.setSkybox(nil, on: scene)
            bridge.setIndirectLight(nil, on: scene)
            if let ibl = activeIndirectLight {
                bridge.destroy(ibl)
                activeIndirectLight = nil
            }

            pipeline.destroy(reflectionsEngine: reflectionsEngine)

            // Remove and destroy dynamic prim & light entities
            for record in primEntities.values {
                bridge.remove(record.entity, from: scene)
                bridge.destroyRenderableComponent(on: record.entity)
                bridge.destroy(record.entity)
                bridge.destroy(record.materialInstance)
            }
            primEntities.removeAll()

            for entity in punctualLightEntities.values {
                bridge.remove(entity, from: scene)
                bridge.destroyLightComponent(on: entity)
                bridge.destroy(entity)
            }
            punctualLightEntities.removeAll()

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

            for vb in [terrainVertexBuffer, cubeVertexBuffer, avatarVertexBuffer, waterVertexBuffer, weatherVertexBuffer] {
                bridge.destroy(vb)
            }
            for ib in [terrainIndexBuffer, cubeIndexBuffer, avatarIndexBuffer, waterIndexBuffer, weatherIndexBuffer] {
                bridge.destroy(ib)
            }
            bridge.destroy(whiteTexture2D)
            bridge.destroy(whiteCubemap)

            for mat in loadedMaterials.values {
                bridge.destroy(mat)
            }
            loadedMaterials.removeAll()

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
        }

        override func syncLiveScene(_ snapshot: WorldLiveSceneSnapshot) {
            super.syncLiveScene(snapshot)
            guard !isDestroyed else { return }
            pipeline.syncScenePrims(scenePrims)
            rebuildPrimEntities(from: scenePrims)
            if !snapshot.terrainHeights.isEmpty {
                rebuildTerrainBuffersIfNeeded(
                    heights: snapshot.terrainHeights,
                    waterHeight: snapshot.waterState.waterHeight
                )
            }
            if abs(snapshot.waterState.waterHeight - currentWaterHeight) > 0.01 {
                currentWaterHeight = snapshot.waterState.waterHeight
                var waterTransform = matrix_identity_float4x4
                waterTransform.columns.3 = SIMD4<Float>(0, 0, currentWaterHeight - 20.0, 1.0)
                bridge.setTransformMatrix(waterTransform, on: waterEntity)
            }
        }

        private func rebuildTerrainBuffersIfNeeded(heights: [Float], waterHeight: Float) {
            var hasher = Hasher()
            hasher.combine(heights.count)
            hasher.combine(waterHeight.bitPattern)
            let strideStep = max(heights.count / 32, 1)
            var idx = 0
            while idx < heights.count {
                hasher.combine(heights[idx].bitPattern)
                idx += strideStep
            }
            let fingerprint = hasher.finalize()
            guard fingerprint != lastTerrainFingerprint else { return }

            guard let mesh = WorldProceduralGeometry.buildHeightfieldTerrainMesh(
                      heights: heights,
                      waterHeight: waterHeight,
                      maxCellsPerSide: 64
                  ),
                  mesh.vertices.count <= Int(UInt16.max),
                  let newVB = Self.uploadRigidVertices(mesh.vertices, bridge: bridge),
                  let newIB = Self.uploadIndices(mesh.indices, bridge: bridge),
                  let terrainMi = sharedInstances["terrain"] else {
                return
            }

            let oldVB = terrainVertexBuffer
            let oldIB = terrainIndexBuffer
            terrainVertexBuffer = newVB
            terrainIndexBuffer = newIB
            lastTerrainFingerprint = fingerprint

            bridge.destroyRenderableComponent(on: terrainEntity)
            bridge.buildRenderable(
                on: terrainEntity,
                vertexBuffer: newVB,
                indexBuffer: newIB,
                materialInstance: terrainMi,
                boundsMin: SIMD3<Float>(0, 0, -64),
                boundsMax: SIMD3<Float>(256, 256, 256),
                layerMaskSelect: UInt8(WaterRenderLayers.defaultLayerMask),
                layerMaskValues: UInt8(WaterRenderLayers.defaultLayerMask),
                culling: true,
                castShadows: true,
                receiveShadows: true,
                boneCount: 0
            )
            bridge.destroy(oldVB)
            bridge.destroy(oldIB)
        }

        // MARK: - Frame Loop

        private func startDisplayLink() {
            guard displayLink == nil, !isDestroyed else { return }
            let link = CADisplayLink(target: displayLinkProxy, selector: #selector(FilamentDisplayLinkProxy.handleDisplayLinkTick(_:)))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
            link.add(to: .main, forMode: .common)
            displayLink = link
        }

        private func stopDisplayLink() {
            displayLink?.invalidate()
            displayLink = nil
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
            let aspect = max(Double(viewportDrawableSize.width) / max(Double(viewportDrawableSize.height), 1.0), 0.1)
            bridge.setProjectionFovDegrees(
                Double(pose.fovDegrees),
                aspect: aspect,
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

            // Execute the 9-module frame pipeline coordinator
            let step = pipeline.stepFrame(
                dt: dt,
                sceneIsActive: isForegroundActive,
                cameraPose: pose,
                skyConfig: skyConfig,
                punctualLights: punctualLights,
                reflectionsEngine: reflectionsEngine,
                reflectionsFormatSupported: bridge.isR11G11B10FCubemapSupported(),
                hasWaterRenderableInstance: true,
                isMouselook: cameraState.mode == .mouselook,
                viewportAspect: Float(aspect)
            )

            // Apply skybox + IBL if ReflectionsManager rebuilt the cubemap
            if step.reflectionsRebuilt {
                if let skybox = pipeline.reflectionsManager.skybox as? LPFilamentSkybox {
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
                            bridge.setBonesWithColumnMajorMatrices(base, count: UInt(palette.count), on: record.entity)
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

            // Update live SceneDiagnosticsSnapshot fields & FPS telemetry
            updateFpsAndDiagnostics(now: link.timestamp, step: step)
        }

        // MARK: - Scene Setup & Module Application

        private func setupSharedSceneEntities() {
            // Terrain (terrain.filamat)
            if let terrainMat = loadedMaterials["terrain"],
               let terrainMi = bridge.createMaterialInstance(from: terrainMat, name: "region_terrain") {
                sharedInstances["terrain"] = terrainMi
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
                bridge.setTexture(whiteTexture2D, samplerMode: .clampLinear, forParameter: "uRefractionMap", on: waterMi)
                bridge.setFloat3(SIMD3<Float>(0, 0, 1), forParameter: "uLightDir", on: underwaterMi)
                bridge.setFloat(0.0, forParameter: "uVolumetric", on: underwaterMi)

                bridge.buildRenderable(
                    on: waterEntity,
                    vertexBuffer: waterVertexBuffer,
                    indexBuffer: waterIndexBuffer,
                    materialInstance: waterMi,
                    boundsMin: SIMD3<Float>(0, 0, 19),
                    boundsMax: SIMD3<Float>(256, 256, 21),
                    layerMaskSelect: UInt8(WaterRenderLayers.waterLayerSelect),
                    layerMaskValues: UInt8(WaterRenderLayers.waterLayerValues),
                    culling: false,
                    castShadows: false,
                    receiveShadows: false,
                    boneCount: 0
                )
                bridge.add(waterEntity, to: scene)
            }

            // Weather precipitation volume (weather_precip.filamat)
            if let weatherMat = loadedMaterials["weather_precip"],
               let weatherMi = bridge.createMaterialInstance(from: weatherMat, name: "weather_precip") {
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

            // Sun light with 4-split CSM
            bridge.buildSunLight(
                on: sunEntity,
                direction: -skyConfig.sunDirection,
                color: skyConfig.sunColor,
                intensity: 95_000.0,
                castShadows: true,
                shadowMapSize: 2048,
                shadowCascades: UInt8(sunCascades),
                split0: 0.125,
                split1: 0.25,
                split2: 0.50
            )
            bridge.add(sunEntity, to: scene)
        }

        private func rebuildPrimEntities(from prims: [WorldRenderPrim]) {
            let incomingIds = Set(prims.map(\.localId))
            for (existingId, record) in primEntities where !incomingIds.contains(existingId) {
                bridge.remove(record.entity, from: scene)
                bridge.destroyRenderableComponent(on: record.entity)
                bridge.destroy(record.entity)
                bridge.destroy(record.materialInstance)
                primEntities.removeValue(forKey: existingId)
            }

            for prim in prims {
                if let existing = primEntities[prim.localId] {
                    bridge.setTransformMatrix(modelMatrix(for: prim), on: existing.entity)
                    continue
                }
                let matKey = prim.isAvatar ? "prim_lit_skinned" : "prim_lit"
                guard let mat = loadedMaterials[matKey] ?? loadedMaterials["prim"],
                      let mi = bridge.createMaterialInstance(from: mat, name: "prim_\(prim.localId)") else {
                    continue
                }
                bridge.setFloat4(prim.color, forParameter: "baseColor", on: mi)
                bridge.setTexture(whiteTexture2D, samplerMode: .repeatLinear, forParameter: "baseColorMap", on: mi)

                let entity = bridge.createEntity()
                bridge.buildRenderable(
                    on: entity,
                    vertexBuffer: prim.isAvatar ? avatarVertexBuffer : cubeVertexBuffer,
                    indexBuffer: prim.isAvatar ? avatarIndexBuffer : cubeIndexBuffer,
                    materialInstance: mi,
                    boundsMin: SIMD3<Float>(-0.5, -0.5, -0.5),
                    boundsMax: SIMD3<Float>(0.5, 0.5, 0.5),
                    layerMaskSelect: UInt8(WaterRenderLayers.defaultLayerMask),
                    layerMaskValues: UInt8(WaterRenderLayers.defaultLayerMask),
                    culling: true,
                    castShadows: true,
                    receiveShadows: true,
                    boneCount: prim.isAvatar ? 4 : 0
                )
                bridge.setTransformMatrix(modelMatrix(for: prim), on: entity)
                bridge.add(entity, to: scene)
                primEntities[prim.localId] = (entity: entity, materialInstance: mi, isAvatar: prim.isAvatar)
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
                    // WaterMaterialDriverPolicy: refraction ALWAYS clampLinearSampler.
                    bridge.setTexture(refrTex, samplerMode: .clampLinear, forParameter: "uRefractionMap", on: waterMi)
                    bridge.setFloat(flag, forParameter: "uUseRefraction", on: waterMi)
                }
            case .bindWhitePlaceholder(let flag):
                bridge.setTexture(whiteTexture2D, samplerMode: .clampLinear, forParameter: "uRefractionMap", on: waterMi)
                bridge.setFloat(flag, forParameter: "uUseRefraction", on: waterMi)
            }

            bridge.setFloat(step.weatherTimeSeconds, forParameter: "uTime", on: waterMi)
            bridge.setFloat(pipeline.waterHeightMeters, forParameter: "uWaterHeight", on: waterMi)
            bridge.setFloat3(pose.eye, forParameter: "uCameraPos", on: waterMi)

            // Write all 9 underwater uniforms every sync per WaterMaterialDriverPolicy.
            bridge.setFloat3(SIMD3<Float>(0.05, 0.24, 0.34), forParameter: "uFogColor", on: underwaterMi)
            bridge.setFloat(0.04, forParameter: "uFogDensity", on: underwaterMi)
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
            bridge.updateLightIntensity(95_000.0, direction: -skyConfig.sunDirection, color: skyConfig.sunColor, on: sunEntity)

            let activeIds = Set(punctualLights.map(\.localId))
            for (id, entity) in punctualLightEntities where !activeIds.contains(id) {
                bridge.remove(entity, from: scene)
                bridge.destroyLightComponent(on: entity)
                bridge.destroy(entity)
                punctualLightEntities.removeValue(forKey: id)
            }

            for spec in punctualLights where punctualLightEntities[spec.localId] == nil {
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
            bands[0] = skyConfig.horizonColor.x * 0.65
            bands[1] = skyConfig.horizonColor.y * 0.65
            bands[2] = skyConfig.horizonColor.z * 0.65
            let newIbl = bands.withUnsafeBufferPointer { ptr -> LPFilamentIndirectLight? in
                guard let base = ptr.baseAddress else { return nil }
                return bridge.createIndirectLight(withReflections: reflections, irradianceBands: base, intensity: 30_000.0)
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
                    self.bridge.setRenderTarget(nil, on: view)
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

        // MARK: - Deferred Drain & App Lifecycle Observers

        private func scheduleDeferredSwapChainDrain(delayMs: Int64) {
            deferredDrainWorkItem?.cancel()
            let item = DispatchWorkItem { [weak self] in
                _ = self?.swapChainPolicy.drainPending()
            }
            deferredDrainWorkItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(Int(delayMs)), execute: item)
        }

        private func installLifecycleObservers() {
            let nc = NotificationCenter.default
            lifecycleObservers = [
                nc.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
                    self?.pauseForBackground()
                },
                nc.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
                    self?.pauseForBackground()
                },
                nc.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                    self?.resumeFromBackground()
                },
            ]
        }

        private func removeLifecycleObservers() {
            let nc = NotificationCenter.default
            for obs in lifecycleObservers {
                nc.removeObserver(obs)
            }
            lifecycleObservers = []
        }

        // MARK: - Procedural Mesh Packing Helpers

        private func modelMatrix(for prim: WorldRenderPrim) -> simd_float4x4 {
            let rot = simd_float4x4(prim.rotation)
            let scale = simd_float4x4(diagonal: SIMD4<Float>(prim.scale.x, prim.scale.y, prim.scale.z, 1.0))
            var mat = simd_mul(rot, scale)
            mat.columns.3 = SIMD4<Float>(prim.position.x, prim.position.y, prim.position.z, 1.0)
            return mat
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
                appendFloat2(&bytes, SIMD2<Float>(v.position.x * 0.1, v.position.y * 0.1))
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
                appendFloat2(&bytes, SIMD2<Float>(v.position.x * 0.5 + 0.5, v.position.y * 0.5 + 0.5))
                bytes.append(contentsOf: [0, 1, 2, 3])
                appendFloat4(&bytes, SIMD4<Float>(1, 0, 0, 0))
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
                WorldLitVertex(position: SIMD3<Float>(0, 0, waterZ), normal: n, color: c),
                WorldLitVertex(position: SIMD3<Float>(256, 0, waterZ), normal: n, color: c),
                WorldLitVertex(position: SIMD3<Float>(256, 256, waterZ), normal: n, color: c),
                WorldLitVertex(position: SIMD3<Float>(0, 256, waterZ), normal: n, color: c),
            ]
            return (verts, [0, 1, 2, 0, 2, 3])
        }

        private static func buildWeatherQuadMesh() -> (vertices: [WorldLitVertex], indices: [UInt16]) {
            let n = SIMD3<Float>(0, 0, 1)
            let c = SIMD4<Float>(1, 1, 1, 1)
            let verts = [
                WorldLitVertex(position: SIMD3<Float>(-0.5, -0.5, 0), normal: n, color: c),
                WorldLitVertex(position: SIMD3<Float>(0.5, -0.5, 0), normal: n, color: c),
                WorldLitVertex(position: SIMD3<Float>(0.5, 0.5, 0), normal: n, color: c),
                WorldLitVertex(position: SIMD3<Float>(-0.5, 0.5, 0), normal: n, color: c),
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
            var x = v.x; var y = v.y
            data.append(Data(bytes: &x, count: 4))
            data.append(Data(bytes: &y, count: 4))
        }

        private static func appendFloat3(_ data: inout Data, _ v: SIMD3<Float>) {
            var x = v.x; var y = v.y; var z = v.z
            data.append(Data(bytes: &x, count: 4))
            data.append(Data(bytes: &y, count: 4))
            data.append(Data(bytes: &z, count: 4))
        }

        private static func appendFloat4(_ data: inout Data, _ v: SIMD4<Float>) {
            var x = v.x; var y = v.y; var z = v.z; var w = v.w
            data.append(Data(bytes: &x, count: 4))
            data.append(Data(bytes: &y, count: 4))
            data.append(Data(bytes: &z, count: 4))
            data.append(Data(bytes: &w, count: 4))
        }
    }
#endif
