// Linkpoint for iOS — Filament 1.81.0 on Metal WorldRenderEngine implementation.
//
// Supports both `.metal` (full PBR, 4-split cascaded sun shadows, spot shadows,
// bloom/glow) and `.metalReduced` (0.75 resolution scale, shadows & glow disabled).
//
// Lifecycle & safety guarantees:
// - `SwapChainLifecyclePolicy<FilamentSwapChainToken>` manages bounded
//   `CAMetalLayer` swapchain creation, resize/recreation, background teardown,
//   and 50 ms main-runloop deferred FIFO reclamation.
// - `CADisplayLink` frame loop is gated by `SwapChainFrameGate.shouldRunFrame`
//   and pauses immediately on backgrounding so Metal submits zero GPU work in
//   the background.
// - `FilamentRendererSafetyPolicy` validates native `UInt64` MaterialInstance*
//   and Texture* handles before every frame commit.
// - All 13 `.filamat` binaries in `Materials/` are validated with
//   `FilamentMaterialPackage.validate` -> `FilamentVersion.canLoad(materialVersion:)`
//   (version 81 only) before loading into Filament.

#if os(iOS)
    import Foundation
    import QuartzCore
    import UIKit

    /// Live Filament 1.81.0 on Metal implementation of `FilamentMetalViewportEngine`.
    @MainActor
    final class FilamentMetalRenderEngine: FilamentMetalViewportEngine {
        /// Filament Metal GPU skinning bone budget (`GpuSkinningPolicy.filamentMaxBones`).
        static let maxSkinnedBones: Int = GpuSkinningPolicy.filamentMaxBones
        static let defaultSkinnedMaskCutoff: Float = GpuSkinningPolicy.defaultMaskCutoff

        let backend: RenderBackend
        private(set) var isRunning: Bool = false

        private var bridge: FilamentMetalBridge?
        private var swapChainPolicy: SwapChainLifecyclePolicy<FilamentSwapChainToken>?
        private var deferredDrainWorkItem: DispatchWorkItem?
        private var displayLink: CADisplayLink?
        private var displayLinkTarget: DisplayLinkProxy?

        private weak var attachedLayer: CAMetalLayer?
        private var viewportSize: WorldViewportSize = .zero
        private var qualityConfig: WorldRenderQualityConfig
        private var cameraPose: WorldOrbitCameraPose = .default

        private var isPaused: Bool = false
        private var isDestroyed: Bool = false

        // Safety-policy tracking for native UInt64 MaterialInstance* / Texture* handles.
        private var retiredMaterialHandles: [UInt64] = []
        private var destroyedMaterialHandles: Set<UInt64> = []
        private var textureBindings: [UInt64: [FilamentRendererSafetyPolicy.BoundSlot]] = [:]

        // Cached specs for intensity-only updates on punctual lights.
        private var appliedLightSpecs: [Int64: FilamentLightSpec] = [:]

        // Rolling FPS & frame telemetry.
        private var totalFramesRendered: UInt64 = 0
        private var fpsWindowStartNs: UInt64 = 0
        private var fpsWindowFrames: Int = 0
        private var measuredFps: Int = 0
        private var lastDiagnosticsReportNs: UInt64 = 0

        /// Invoked ~2/sec with measured diagnostics and FPS so the host can feed
        /// `SceneDiagnostics.buildSnapshot` and `SessionBridge.feedAdaptiveFpsSample`.
        var onDiagnosticsUpdate: ((WorldFrameDiagnostics) -> Void)?

        /// Invoked each rendered frame before commit so the host can run
        /// `SessionBridge.syncFilamentLights` and push live light actions.
        var onBeforeFrameRender: ((_ pose: WorldOrbitCameraPose, _ frameIntervalSeconds: Double) -> Void)?

        private var lastFrameTimestampNs: UInt64 = 0

        init(backend: RenderBackend) {
            self.backend = backend
            self.qualityConfig = WorldRenderQualityConfig.resolve(
                backend: backend,
                drawDistanceMeters: 128.0,
                shadowDetail: backend == .metal ? shadowDetailDefault : 0,
                glowOn: backend == .metal,
                ssaoQuality: backend == .metal ? SsaoQuality.default : .off,
                antiAliasingMode: backend == .metal ? AntiAliasingMode.default : .none,
                ssrEnabled: false
            )
        }

        deinit {
            // Ensure CADisplayLink and deferred drains do not outlive the engine.
            displayLink?.invalidate()
            deferredDrainWorkItem?.cancel()
        }

        // MARK: - WorldRenderEngine lifecycle

        func start() throws {
            guard !isRunning, !isDestroyed else { return }

            let nativeBridge = try FilamentMetalBridge(error: ())
            self.bridge = nativeBridge

            // Load and validate all 13 Metal v81 .filamat binaries via FilamentVersion.canLoad.
            try loadValidatedMetalMaterials(into: nativeBridge)
            nativeBridge.buildInitialRegionScene()

            // Wire SwapChainLifecyclePolicy to native bounded flushAndWait + destroySwapChain.
            self.swapChainPolicy = SwapChainLifecyclePolicy<FilamentSwapChainToken>(
                flushAndWait: { [weak self] timeoutNs in
                    guard let bridge = self?.bridge else { return true }
                    return bridge.flushAndWait(withTimeoutNs: UInt64(max(timeoutNs, 0)))
                },
                destroySwapChain: { [weak self] token in
                    self?.bridge?.destroySwapChain(token)
                },
                scheduleDeferredDrain: { [weak self] delayMs in
                    self?.scheduleDeferredSwapChainDrain(delayMs: delayMs)
                },
                cancelDeferredDrain: { [weak self] in
                    self?.cancelDeferredSwapChainDrain()
                }
            )

            isRunning = true
            applyQuality(qualityConfig)
            updateCamera(cameraPose)

            if let layer = attachedLayer, viewportSize.isValid {
                createOrReplaceWindowSwapChain(for: layer, size: viewportSize)
            }
            startDisplayLinkIfForeground()
        }

        func attachMetalLayer(_ layer: AnyObject, viewportSize: WorldViewportSize) {
            guard let metalLayer = layer as? CAMetalLayer else { return }
            attachedLayer = metalLayer
            self.viewportSize = viewportSize

            metalLayer.pixelFormat = .bgra8Unorm
            metalLayer.framebufferOnly = true
            if viewportSize.isValid {
                metalLayer.contentsScale = CGFloat(viewportSize.scale)
                metalLayer.drawableSize = CGSize(
                    width: CGFloat(viewportSize.widthPx),
                    height: CGFloat(viewportSize.heightPx)
                )
            }

            guard isRunning, !isDestroyed, !isPaused else { return }
            createOrReplaceWindowSwapChain(for: metalLayer, size: viewportSize)
            startDisplayLinkIfForeground()
        }

        func resize(viewportSize: WorldViewportSize) {
            guard viewportSize.isValid else { return }
            self.viewportSize = viewportSize
            if let layer = attachedLayer {
                layer.contentsScale = CGFloat(viewportSize.scale)
                layer.drawableSize = CGSize(
                    width: CGFloat(viewportSize.widthPx),
                    height: CGFloat(viewportSize.heightPx)
                )
            }
            bridge?.setViewportWidth(
                UInt32(viewportSize.widthPx),
                height: UInt32(viewportSize.heightPx),
                resolutionScale: qualityConfig.resolutionScale
            )
            bridge?.setCameraProjectionFovYDegrees(
                Double(cameraPose.fovYDegrees),
                aspect: viewportSize.aspectRatio,
                nearClip: Double(cameraPose.nearClip),
                farClip: Double(min(cameraPose.farClip, qualityConfig.drawDistanceMeters))
            )
        }

        func detachMetalLayer() {
            stopDisplayLink()
            _ = swapChainPolicy?.onSurfaceDestroyed()
            attachedLayer = nil
        }

        func pause() {
            guard !isPaused else { return }
            isPaused = true
            // Stop CADisplayLink and retire the CAMetalLayer swapchain so Metal
            // submits zero GPU work while the app is inactive or backgrounded.
            stopDisplayLink()
            _ = swapChainPolicy?.onSurfaceDestroyed()
        }

        func resume() {
            guard isPaused, !isDestroyed else { return }
            isPaused = false
            guard isRunning else { return }
            if let layer = attachedLayer, viewportSize.isValid {
                createOrReplaceWindowSwapChain(for: layer, size: viewportSize)
            }
            startDisplayLinkIfForeground()
        }

        func teardown() {
            guard !isDestroyed else { return }
            isDestroyed = true
            isRunning = false
            isPaused = true

            stopDisplayLink()
            cancelDeferredSwapChainDrain()

            _ = bridge?.flushAndWait(withTimeoutNs: UInt64(SwapChainLifecycle.surfaceDestroyFlushTimeoutNs))
            swapChainPolicy?.destroyAll()
            swapChainPolicy = nil

            bridge?.destroy()
            bridge = nil
            attachedLayer = nil
            retiredMaterialHandles.removeAll()
            destroyedMaterialHandles.removeAll()
            textureBindings.removeAll()
            appliedLightSpecs.removeAll()
        }

        // MARK: - Quality, camera, lights

        func applyQuality(_ config: WorldRenderQualityConfig) {
            qualityConfig = config
            guard let bridge, bridge.isAlive else { return }

            let bloom = resolveGlowBloom(enabled: config.glowEnabled)
            let effectivePostProcess = config.postProcessingEnabled
            let effectiveBloom = config.postProcessingEnabled && config.glowEnabled && bloom.enabled

            bridge.configureViewPostProcessing(
                effectivePostProcess,
                fxaaEnabled: config.antiAliasingMode == .fxaa && config.fxaaEnabled,
                bloomEnabled: effectiveBloom,
                bloomStrength: bloom.strength,
                bloomResolution: UInt32(bloom.resolution),
                bloomLevels: UInt8(bloom.levels),
                bloomThreshold: bloom.threshold,
                bloomHighlight: 1000.0,
                bloomAdditive: bloom.blendAdditive,
                resolutionScale: config.resolutionScale
            )

            bridge.configureViewEffectsSsaoQuality(
                UInt8(effectivePostProcess ? config.ssaoQuality.ordinal : 0),
                antiAliasingMode: UInt8(effectivePostProcess ? config.antiAliasingMode.ordinal : 0),
                ssrEnabled: effectivePostProcess && config.ssrEnabled
            )

            if viewportSize.isValid {
                bridge.setViewportWidth(
                    UInt32(viewportSize.widthPx),
                    height: UInt32(viewportSize.heightPx),
                    resolutionScale: config.resolutionScale
                )
                bridge.setCameraProjectionFovYDegrees(
                    Double(cameraPose.fovYDegrees),
                    aspect: viewportSize.aspectRatio,
                    nearClip: Double(cameraPose.nearClip),
                    farClip: Double(min(cameraPose.farClip, config.drawDistanceMeters))
                )
            }
        }

        func updateCamera(_ pose: WorldOrbitCameraPose) {
            cameraPose = pose
            guard let bridge, bridge.isAlive else { return }
            let eye = pose.eyePosition
            bridge.setCameraProjectionFovYDegrees(
                Double(pose.fovYDegrees),
                aspect: viewportSize.aspectRatio,
                nearClip: Double(pose.nearClip),
                farClip: Double(min(pose.farClip, qualityConfig.drawDistanceMeters))
            )
            bridge.setCameraEyeX(
                eye[0], eyeY: eye[1], eyeZ: eye[2],
                centerX: Double(pose.targetX), centerY: Double(pose.targetY), centerZ: Double(pose.targetZ),
                upX: 0.0, upY: 0.0, upZ: 1.0
            )
        }

        func syncLights(
            actions: [FilamentLightSyncAction],
            sunShadow: SunShadowOptions?,
            sunShadowsEnabled: Bool
        ) {
            guard let bridge, bridge.isAlive else { return }

            // 1. Directional sun light + 4-split CSM (clamped via FilamentRendererSafetyPolicy).
            let effectiveSunShadows = qualityConfig.sunShadowsEnabled && sunShadowsEnabled
            let cascades = effectiveSunShadows
                ? FilamentRendererSafetyPolicy.shadowPlan(cascades: qualityConfig.sunShadowCascades).clampedCascades
                : FilamentRendererSafetyPolicy.minCascades
            let mapSize = UInt32(sunShadow?.mapSize ?? 1024)
            let splits = sunShadow?.splitFractions ?? [0.125, 0.25, 0.50]
            let s0 = splits.count > 0 ? splits[0] : 0.125
            let s1 = splits.count > 1 ? splits[1] : 0.25
            let s2 = splits.count > 2 ? splits[2] : 0.50
            bridge.updateSunLightDirectionX(
                -0.45, y: -0.35, z: -0.82,
                colorR: 1.0, g: 0.98, b: 0.92,
                intensity: 90_000.0,
                shadowsEnabled: effectiveSunShadows,
                mapSize: mapSize,
                cascades: UInt8(cascades),
                split0: s0, split1: s1, split2: s2
            )

            // 2. Punctual point / spot lights (FilamentLightSync actions).
            for action in actions {
                switch action {
                case .create(let spec, let visibility, let castsShadow):
                    appliedLightSpecs[spec.localId] = spec
                    let effectiveSpotShadow = qualityConfig.spotShadowsEnabled && castsShadow
                    let pos = spec.position
                    let dir = spec.direction ?? [0, 0, -1]
                    bridge.upsertLocalLight(
                        spec.localId,
                        isSpot: spec.isSpot,
                        positionX: Float(pos.count > 0 ? pos[0] : 0),
                        y: Float(pos.count > 1 ? pos[1] : 0),
                        z: Float(pos.count > 2 ? pos[2] : 0),
                        directionX: Float(dir.count > 0 ? dir[0] : 0),
                        y: Float(dir.count > 1 ? dir[1] : 0),
                        z: Float(dir.count > 2 ? dir[2] : -1),
                        colorR: Float(spec.colorR),
                        g: Float(spec.colorG),
                        b: Float(spec.colorB),
                        intensityCandela: Float(spec.intensityCandela * visibility),
                        falloff: Float(spec.falloff),
                        spotInnerAngle: Float(spec.spotInner),
                        spotOuterAngle: Float(spec.spotOuter),
                        castsShadow: effectiveSpotShadow
                    )
                case .reissue(let spec, let visibility):
                    appliedLightSpecs[spec.localId] = spec
                    let pos = spec.position
                    let dir = spec.direction ?? [0, 0, -1]
                    bridge.updateLocalLight(
                        spec.localId,
                        positionX: Float(pos.count > 0 ? pos[0] : 0),
                        y: Float(pos.count > 1 ? pos[1] : 0),
                        z: Float(pos.count > 2 ? pos[2] : 0),
                        directionX: Float(dir.count > 0 ? dir[0] : 0),
                        y: Float(dir.count > 1 ? dir[1] : 0),
                        z: Float(dir.count > 2 ? dir[2] : -1),
                        colorR: Float(spec.colorR),
                        g: Float(spec.colorG),
                        b: Float(spec.colorB),
                        intensityCandela: Float(spec.intensityCandela * visibility),
                        falloff: Float(spec.falloff),
                        spotInnerAngle: Float(spec.spotInner),
                        spotOuterAngle: Float(spec.spotOuter)
                    )
                case .intensityOnly(let localId, let intensityCandela):
                    guard let spec = appliedLightSpecs[localId] else { continue }
                    let pos = spec.position
                    let dir = spec.direction ?? [0, 0, -1]
                    bridge.updateLocalLight(
                        localId,
                        positionX: Float(pos.count > 0 ? pos[0] : 0),
                        y: Float(pos.count > 1 ? pos[1] : 0),
                        z: Float(pos.count > 2 ? pos[2] : 0),
                        directionX: Float(dir.count > 0 ? dir[0] : 0),
                        y: Float(dir.count > 1 ? dir[1] : 0),
                        z: Float(dir.count > 2 ? dir[2] : -1),
                        colorR: Float(spec.colorR),
                        g: Float(spec.colorG),
                        b: Float(spec.colorB),
                        intensityCandela: Float(intensityCandela),
                        falloff: Float(spec.falloff),
                        spotInnerAngle: Float(spec.spotInner),
                        spotOuterAngle: Float(spec.spotOuter)
                    )
                case .destroy(let localId):
                    appliedLightSpecs.removeValue(forKey: localId)
                    bridge.removeLocalLight(localId)
                }
            }
        }

        // MARK: - Frame rendering & safety hooks

        @discardableResult
        func renderFrame(timestampNs: UInt64) -> Bool {
            guard SwapChainFrameGate.shouldRunFrame(started: isRunning && !isPaused, destroyed: isDestroyed),
                  let bridge, bridge.isAlive,
                  let swapChain = swapChainPolicy?.windowSwapChain else {
                return false
            }

            // Compute frame delta for light fader & animations.
            let dtSeconds: Double
            if lastFrameTimestampNs > 0 && timestampNs > lastFrameTimestampNs {
                dtSeconds = min(Double(timestampNs - lastFrameTimestampNs) / 1_000_000_000.0, 0.25)
            } else {
                dtSeconds = 1.0 / 60.0
            }
            lastFrameTimestampNs = timestampNs

            // Allow host to sync lights/camera before frame commit.
            onBeforeFrameRender?(cameraPose, dtSeconds)

            // FilamentRendererSafetyPolicy: collect native UInt64 handles across all
            // active renderable primitive slots and reclaim only detached instances.
            let rawActive = bridge.collectActiveMaterialInstanceHandles().map { $0.uint64Value }
            let activeHandles = FilamentRendererSafetyPolicy.collectActiveHandles(
                primitiveSlotsPerRenderable: [rawActive]
            )
            _ = reclaimUnusedMaterials(activeHandles: activeHandles)

            // Execute beginFrame -> render -> endFrame.
            let rendered = bridge.renderFrame(withSwapChain: swapChain, timestampNs: timestampNs)
            if rendered {
                totalFramesRendered += 1
                recordRenderedFrameForFps(timestampNs: timestampNs)
            }
            return rendered
        }

        @discardableResult
        func reclaimUnusedMaterials(activeHandles: Set<UInt64>) -> Int {
            guard !retiredMaterialHandles.isEmpty else { return 0 }
            let plan = FilamentRendererSafetyPolicy.reclaimUnused(
                retired: retiredMaterialHandles,
                active: activeHandles
            )
            retiredMaterialHandles = plan.keptRetired
            if plan.batchCallbackFires {
                let destroyable = FilamentRendererSafetyPolicy.destroyableHandles(
                    plan.toDestroy,
                    destroyed: destroyedMaterialHandles
                )
                for handle in destroyable {
                    bridge?.destroyMaterialInstanceHandle(handle)
                    destroyedMaterialHandles.insert(handle)
                }
            }
            return plan.reclaimedCount
        }

        @discardableResult
        func notifyBeforeDestroyTexture(handle: UInt64, replacementHandle: UInt64?) -> Int {
            guard handle != FilamentRendererSafetyPolicy.nullHandle else { return 0 }
            let validReplacement = FilamentRendererSafetyPolicy.safeHandle(
                replacementHandle,
                destroyed: false
            )
            let hasReplacement = validReplacement != FilamentRendererSafetyPolicy.nullHandle
            let slots = textureBindings[handle]
            let plan = FilamentRendererSafetyPolicy.rebindSlots(slots, hasReplacement: hasReplacement)
            let targetHandle = hasReplacement ? validReplacement : (bridge?.whiteTextureHandle ?? 0)
            let useFlagValue: Float = hasReplacement ? 1.0 : 0.0

            for slot in plan.rebound {
                _ = bridge?.rebindTexture(
                    onMaterialInstance: slot.instanceHandle,
                    parameterName: slot.textureParam,
                    textureHandle: targetHandle,
                    useFlagParameter: slot.useFlagParam,
                    useFlagValue: useFlagValue
                )
            }
            textureBindings.removeValue(forKey: handle)
            if plan.tracksReplacement && hasReplacement {
                textureBindings[validReplacement, default: []].append(contentsOf: plan.rebound)
            }
            return plan.reboundCount
        }

        func currentDiagnostics() -> WorldFrameDiagnostics {
            let drawnCount = bridge?.drawnObjectCount ?? 0
            let drawnRecords = (0 ..< drawnCount).map { idx in
                DiagnosticDrawnRecord(
                    localId: Int64(idx + 1),
                    geometryKind: "region_ground",
                    meshLod: nil,
                    skinningMode: "none",
                    faceCount: 1
                )
            }
            return WorldFrameDiagnostics(
                backend: backend,
                drawnRecords: drawnRecords,
                objectsInRegion: drawnCount,
                culled: 0,
                avatars: 0,
                jellyDolls: 0,
                fps: measuredFps,
                vramUsedMb: bridge?.estimatedVramMb ?? 0,
                totalFramesRendered: totalFramesRendered,
                activeMaterialInstances: bridge?.collectActiveMaterialInstanceHandles().count ?? 0,
                pipelineTelemetry: nil
            )
        }

        // MARK: - Private helpers

        private func loadValidatedMetalMaterials(into bridge: FilamentMetalBridge) throws {
            let bundle = Bundle.main
            for name in FilamentMaterialPackageValidator.requiredMaterialNames {
                guard let url = bundle.url(forResource: name, withExtension: "filamat", subdirectory: "Materials")
                        ?? bundle.url(forResource: name, withExtension: "filamat") else {
                    throw FilamentMaterialError.missingResource(name)
                }
                let data = try Data(contentsOf: url)
                // Enforce FilamentVersion.canLoad(materialVersion:) == version 81 before handing to C++.
                _ = try FilamentMaterialPackageValidator.validate(data, resourceName: name)
                do {
                    try bridge.loadMaterialNamed(name, package: data)
                } catch {
                    throw FilamentMaterialError.engineRejectedPackage(name)
                }
            }
        }

        private func createOrReplaceWindowSwapChain(for layer: CAMetalLayer, size: WorldViewportSize) {
            guard let bridge, bridge.isAlive, let policy = swapChainPolicy else { return }
            _ = policy.onSurfaceCreated {
                bridge.createWindowSwapChain(for: layer)
                    ?? bridge.createHeadlessSwapChain(withWidth: 1, height: 1)!
            }
            resize(viewportSize: size)
        }

        private func startDisplayLinkIfForeground() {
            guard isRunning, !isPaused, !isDestroyed, displayLink == nil else { return }
            let proxy = DisplayLinkProxy { [weak self] link in
                let ts = UInt64(link.timestamp * 1_000_000_000.0)
                self?.renderFrame(timestampNs: ts)
            }
            let link = CADisplayLink(target: proxy, selector: #selector(DisplayLinkProxy.tick(_:)))
            link.add(to: .main, forMode: .common)
            self.displayLinkTarget = proxy
            self.displayLink = link
        }

        private func stopDisplayLink() {
            displayLink?.invalidate()
            displayLink = nil
            displayLinkTarget = nil
        }

        private func scheduleDeferredSwapChainDrain(delayMs: Int64) {
            cancelDeferredSwapChainDrain()
            let item = DispatchWorkItem { [weak self] in
                self?.swapChainPolicy?.drainPending()
            }
            deferredDrainWorkItem = item
            DispatchQueue.main.asyncAfter(
                deadline: .now() + .milliseconds(Int(delayMs)),
                execute: item
            )
        }

        private func cancelDeferredSwapChainDrain() {
            deferredDrainWorkItem?.cancel()
            deferredDrainWorkItem = nil
        }

        private func recordRenderedFrameForFps(timestampNs: UInt64) {
            if fpsWindowStartNs == 0 {
                fpsWindowStartNs = timestampNs
                fpsWindowFrames = 1
                return
            }
            fpsWindowFrames += 1
            let elapsedNs = timestampNs > fpsWindowStartNs ? (timestampNs - fpsWindowStartNs) : 0
            if elapsedNs >= 500_000_000 { // ~2 Hz telemetry cadence
                let seconds = Double(elapsedNs) / 1_000_000_000.0
                measuredFps = max(0, Int((Double(fpsWindowFrames) / seconds).rounded()))
                fpsWindowStartNs = timestampNs
                fpsWindowFrames = 0
                lastDiagnosticsReportNs = timestampNs
                onDiagnosticsUpdate?(currentDiagnostics())
            }
        }
    }

    private final class DisplayLinkProxy: NSObject {
        private let onTick: (CADisplayLink) -> Void

        init(onTick: @escaping (CADisplayLink) -> Void) {
            self.onTick = onTick
        }

        @objc func tick(_ link: CADisplayLink) {
            onTick(link)
        }
    }
#endif
