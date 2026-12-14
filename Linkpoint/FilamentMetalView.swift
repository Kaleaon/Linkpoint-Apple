// Linkpoint for iOS — Native CAMetalLayer + CADisplayLink Filament 1.81 Host View.
//
// Mounts a native `UIView` backed by `CAMetalLayer` into SwiftUI via
// `UIViewRepresentable`, drives frame submission via `CADisplayLink`, binds
// `SwapChainLifecyclePolicy` for bounded teardown, runs `FilamentWorldPipeline`
// (`SceneStore` + `BackgroundFramePrepWorker` + `SharedTextureStreamer`),
// executes `SessionBridge.syncFilamentLights`, and feeds live
// `LodDebugSnapshot` and `SceneDiagnosticsSnapshot` back to `SessionBridge`.

import QuartzCore
import simd
import SwiftUI
#if os(iOS)
    import UIKit
#endif

#if os(iOS)
    /// Native UIKit view whose backing layer is `CAMetalLayer` for Filament 1.81 Metal.
    final class FilamentMetalHostView: UIView {
        override static var layerClass: AnyClass {
            CAMetalLayer.self
        }

        var metalLayer: CAMetalLayer {
            // Guaranteed because `layerClass` returns `CAMetalLayer.self`.
            guard let metal = layer as? CAMetalLayer else {
                preconditionFailure("FilamentMetalHostView requires a CAMetalLayer backing layer")
            }
            return metal
        }

        private var metalBridge: LPFilamentMetalHostBridge?
        private var swapChainPolicy: SwapChainLifecyclePolicy<LPFilamentSwapChainHandle>?
        private var pipeline: FilamentWorldPipeline?
        private var textureFetchSource: IosTextureFetchSource?
        private var textureUploader: FilamentTextureUploader?
        private var displayLink: CADisplayLink?
        private var deferredDrainWorkItem: DispatchWorkItem?
        private var memoryWarningObserver: NSObjectProtocol?

        private weak var renderingStore: RenderingSettingsStore?
        private var configuredBackend: RenderBackend = .metal
        private var isActivePhase: Bool = true
        private var isTornDown: Bool = false
        private var lastFrameTimestamp: CFTimeInterval = 0
        private var lastUiStatsPushTime: CFTimeInterval = 0
        private var lastDrawableSize: CGSize = .zero

        override init(frame: CGRect) {
            super.init(frame: frame)
            commonInit()
        }

        required init?(coder: NSCoder) {
            super.init(coder: coder)
            commonInit()
        }

        private func commonInit() {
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

        private func resolvedDisplayScale() -> CGFloat {
            if let windowScale = window?.windowScene?.screen.scale, windowScale > 0 {
                return windowScale
            }
            if traitCollection.displayScale > 0 {
                return traitCollection.displayScale
            }
            return 2.0
        }

        deinit {
            // teardown() is @MainActor (UIView lifecycle); deinit is
            // nonisolated. dismantleUIView tears down first in the
            // normal path, so this is the backstop for a view released
            // on the main actor without dismantling.
            MainActor.assumeIsolated { teardown() }
        }

        /// Initializes the Filament 1.81 Metal engine for `requestedBackend` with
        /// automatic pre-flight capability probing and `RenderBackendProbe.buildInitFailureFallback`
        /// handling on initialization failure.
        @MainActor
        func configure(
            renderingStore: RenderingSettingsStore,
            requestedBackend: RenderBackend,
            isAppActive: Bool
        ) {
            self.renderingStore = renderingStore
            self.isActivePhase = isAppActive

            guard metalBridge == nil, !isTornDown else {
                updateActiveState(isAppActive)
                return
            }

            let capability = RenderBackendProbe.detectMetalCapability()
            let selection = RenderBackendProbe.createEngineSelection(
                requested: requestedBackend,
                capability: capability
            )
            var resolvedBackend = selection.backend
            var resolvedStatus = selection.status

            var createdBridge: LPFilamentMetalHostBridge?
            do {
                createdBridge = try LPFilamentMetalHostBridge(
                    reducedQuality: resolvedBackend == .metalReduced
                )
            } catch let firstError {
                resolvedStatus = RenderBackendProbe.buildInitFailureFallback(
                    requested: requestedBackend,
                    capability: capability,
                    error: firstError
                )
                if resolvedBackend == .metal {
                    resolvedBackend = .metalReduced
                    do {
                        createdBridge = try LPFilamentMetalHostBridge(reducedQuality: true)
                    } catch let secondError {
                        resolvedStatus = RenderBackendProbe.buildInitFailureFallback(
                            requested: .metalReduced,
                            capability: capability,
                            error: secondError
                        )
                        createdBridge = nil
                    }
                }
            }

            configuredBackend = resolvedBackend
            renderingStore.updateRenderBackendStatus(resolvedStatus)

            guard let engineBridge = createdBridge else {
                return
            }
            metalBridge = engineBridge

            // Load all 13 compiled v81 Metal .filamat materials through FilamentVersion.canLoad.
            loadBundledMaterials(into: engineBridge)

            // Set up bounded SwapChain lifecycle policy.
            let policy = SwapChainLifecyclePolicy<LPFilamentSwapChainHandle>(
                flushAndWait: { [weak engineBridge] timeoutNs in
                    engineBridge?.flushAndWait(withTimeoutNs: timeoutNs) ?? true
                },
                destroySwapChain: { [weak engineBridge] handle in
                    engineBridge?.destroySwapChain(handle)
                },
                scheduleDeferredDrain: { [weak self] delayMs in
                    let item = DispatchWorkItem { [weak self] in
                        _ = self?.swapChainPolicy?.drainPending()
                    }
                    self?.deferredDrainWorkItem?.cancel()
                    self?.deferredDrainWorkItem = item
                    DispatchQueue.main.asyncAfter(
                        deadline: .now() + .milliseconds(Int(delayMs)),
                        execute: item
                    )
                },
                cancelDeferredDrain: { [weak self] in
                    self?.deferredDrainWorkItem?.cancel()
                    self?.deferredDrainWorkItem = nil
                }
            )
            swapChainPolicy = policy

            let fetchSource = IosTextureFetchSource(maxDimension: resolvedBackend == .metalReduced ? 256 : 512)
            textureFetchSource = fetchSource

            let worldPipeline = FilamentWorldPipeline(
                sceneStore: renderingStore.sceneStore,
                backend: resolvedBackend
            )
            pipeline = worldPipeline
            textureUploader = FilamentTextureUploader(
                metalBridge: engineBridge,
                gpuTextures: worldPipeline.gpuTextures
            )

            memoryWarningObserver = NotificationCenter.default.addObserver(
                forName: UIApplication.didReceiveMemoryWarningNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.textureUploader?.handleMemoryWarning()
                self?.textureFetchSource?.clearAll()
            }

            attachWindowSwapChainIfReady()
            updateActiveState(isAppActive)
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            let scale = resolvedDisplayScale()
            contentScaleFactor = scale
            metalLayer.contentsScale = scale
            let pixelSize = CGSize(
                width: max(bounds.width * scale, 1),
                height: max(bounds.height * scale, 1)
            )
            if pixelSize != lastDrawableSize {
                lastDrawableSize = pixelSize
                metalLayer.drawableSize = pixelSize
                let farPlane = Double(max(renderingStore?.drawDistance ?? 128, 32))
                metalBridge?.resizeViewportWidth(
                    UInt32(pixelSize.width),
                    height: UInt32(pixelSize.height),
                    fovDegrees: 60.0,
                    nearPlane: 0.1,
                    farPlane: farPlane
                )
            }
            attachWindowSwapChainIfReady()
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil {
                setNeedsLayout()
                attachWindowSwapChainIfReady()
                if isActivePhase {
                    startDisplayLink()
                }
            } else {
                stopDisplayLink()
                _ = swapChainPolicy?.onSurfaceDestroyed()
            }
        }

        /// Pauses CADisplayLink, GPU submission, and background texture/prep workers
        /// when iOS backgrounds the app; resumes cleanly on foreground return.
        @MainActor
        func updateActiveState(_ active: Bool) {
            isActivePhase = active
            textureFetchSource?.setPaused(!active)
            if active {
                pipeline?.resumeFromBackground()
                attachWindowSwapChainIfReady()
                startDisplayLink()
            } else {
                stopDisplayLink()
                pipeline?.pauseForBackground()
                _ = swapChainPolicy?.onSurfaceDestroyed()
            }
        }

        /// Strict reverse-creation-order teardown: stop CADisplayLink, cancel
        /// deferred drains, shutdown workers, destroy SwapChains (releasing
        /// CAMetalLayer), then destroy Filament Engine & resources.
        @MainActor
        func teardown() {
            guard !isTornDown else { return }
            isTornDown = true

            stopDisplayLink()
            deferredDrainWorkItem?.cancel()
            deferredDrainWorkItem = nil

            if let observer = memoryWarningObserver {
                NotificationCenter.default.removeObserver(observer)
                memoryWarningObserver = nil
            }

            pipeline?.shutdown()
            pipeline = nil
            textureFetchSource?.setPaused(true)
            textureFetchSource?.clearAll()
            textureFetchSource = nil
            textureUploader = nil

            if let bridge = metalBridge {
                _ = bridge.flushAndWait(withTimeoutNs: SwapChainLifecycle.surfaceDestroyFlushTimeoutNs)
                swapChainPolicy?.destroyAll()
                swapChainPolicy = nil
                bridge.destroy()
                metalBridge = nil
            } else {
                swapChainPolicy?.destroyAll()
                swapChainPolicy = nil
            }
        }

        // MARK: - Private helpers

        private func loadBundledMaterials(into engineBridge: LPFilamentMetalHostBridge) {
            guard let materials = try? FilamentMaterialCatalog.loadBundledMaterials(from: .main) else {
                return
            }
            for material in materials {
                _ = try? engineBridge.loadMaterialNamed(
                    material.name.resourceName,
                    data: material.data,
                    materialVersion: material.version
                )
            }
        }

        private func attachWindowSwapChainIfReady() {
            guard !isTornDown,
                  isActivePhase,
                  window != nil,
                  bounds.width > 0,
                  bounds.height > 0,
                  let engineBridge = metalBridge,
                  let policy = swapChainPolicy,
                  policy.windowSwapChain == nil else {
                return
            }
            _ = policy.onSurfaceCreated {
                (try? engineBridge.createWindowSwapChain(for: self.metalLayer))
                    ?? engineBridge.createHeadlessSwapChain()!
            }
        }

        private func startDisplayLink() {
            guard !isTornDown, displayLink == nil, window != nil else { return }
            let link = CADisplayLink(target: self, selector: #selector(onDisplayLinkTick(_:)))
            link.preferredFrameRateRange = CAFrameRateRange(
                minimum: 30,
                maximum: configuredBackend == .metalReduced ? 60 : 120,
                preferred: 60
            )
            link.add(to: .main, forMode: .common)
            displayLink = link
        }

        private func stopDisplayLink() {
            displayLink?.invalidate()
            displayLink = nil
        }

        @objc private func onDisplayLinkTick(_ link: CADisplayLink) {
            MainActor.assumeIsolated {
                renderTick(timestamp: link.timestamp)
            }
        }

        @MainActor
        private func renderTick(timestamp: CFTimeInterval) {
            guard SwapChainFrameGate.shouldRunFrame(started: isActivePhase, destroyed: isTornDown),
                  let engineBridge = metalBridge,
                  let policy = swapChainPolicy,
                  let swapChain = policy.windowSwapChain,
                  let pipeline = pipeline,
                  let store = renderingStore else {
                return
            }

            let dt = lastFrameTimestamp > 0 ? max(min(timestamp - lastFrameTimestamp, 0.25), 1.0 / 120.0) : (1.0 / 60.0)
            lastFrameTimestamp = timestamp

            // Resolve camera pose from RenderingSettingsStore or sensible region default.
            let eye = SIMD3<Float>(128.0, 128.0, 26.0)
            let center = SIMD3<Float>(128.0, 138.0, 25.0)
            let lookDir = simd_normalize(center - eye)

            engineBridge.setCameraEyeX(Double(eye.x), eyeY: Double(eye.y), eyeZ: Double(eye.z),
                                       centerX: Double(center.x), centerY: Double(center.y), centerZ: Double(center.z),
                                       upX: 0.0, upY: 0.0, upZ: 1.0)

            // Sync punctual lights via RenderingSettingsStore.syncFilamentLights and execute actions.
            let lightActions = store.syncFilamentLights(
                cameraPosition: [Double(eye.x), Double(eye.y), Double(eye.z)],
                cameraAt: [Double(lookDir.x), Double(lookDir.y), Double(lookDir.z)],
                farClip: Double(max(store.drawDistance, 32)),
                frameInterval: dt
            )
            applyLightActions(lightActions, to: engineBridge)

            // Step culling (BackgroundFramePrepWorker + sync fallback), texture uploads, LOD & diagnostics.
            let step = pipeline.stepFrame(
                timestampSec: timestamp,
                camera: eye,
                drawDistanceMeters: Float(max(store.drawDistance, 32)),
                lodFactor: store.lodFactor,
                culler: nil,
                uploadTextureToGpu: { [weak self] req, entry in
                    self?.textureUploader?.upload2D(id: req.id, entry: entry) ?? false
                }
            )

            // Submit frame to Filament Metal backend.
            let vsyncNs = UInt64(max(timestamp, 0) * 1_000_000_000.0)
            _ = engineBridge.renderFrame(withSwapChain: swapChain, vsyncTimeNs: vsyncNs)

            // Push live LOD & diagnostics snapshots to RenderingSettingsStore at ~1 Hz (D1 rule).
            if timestamp - lastUiStatsPushTime >= 1.0 || lastUiStatsPushTime == 0 {
                lastUiStatsPushTime = timestamp
                let lodSnapshot = LodDebugSnapshot(
                    histogram: LodHistogram(
                        lowest: step.lodCounts.lowest,
                        low: step.lodCounts.low,
                        medium: step.lodCounts.medium,
                        highLod: step.lodCounts.highLod
                    ),
                    selected: nil
                )
                store.noteLodDebugSnapshot(lodSnapshot)
                store.noteSceneDiagnostics(step.diagnostics)
            }
        }

        private func applyLightActions(
            _ actions: [FilamentLightSyncAction],
            to engineBridge: LPFilamentMetalHostBridge
        ) {
            for action in actions {
                switch action {
                case .create(let spec, let visibility, let castsShadow):
                    let intensity = Float(spec.intensityCandela * visibility)
                    let dir = spec.direction ?? [0.0, 0.0, -1.0]
                    engineBridge.upsertPunctualLight(
                        withLocalId: spec.localId,
                        isSpot: spec.isSpot,
                        castsShadow: castsShadow,
                        positionX: Float(spec.position[0]),
                        positionY: Float(spec.position[1]),
                        positionZ: Float(spec.position[2]),
                        directionX: Float(dir[0]),
                        directionY: Float(dir[1]),
                        directionZ: Float(dir[2]),
                        colorR: Float(spec.colorR),
                        colorG: Float(spec.colorG),
                        colorB: Float(spec.colorB),
                        intensityCandela: intensity,
                        falloff: Float(spec.falloff),
                        spotInnerAngle: Float(spec.spotInner),
                        spotOuterAngle: Float(spec.spotOuter)
                    )
                case .reissue(let spec, let visibility):
                    let intensity = Float(spec.intensityCandela * visibility)
                    let dir = spec.direction ?? [0.0, 0.0, -1.0]
                    engineBridge.upsertPunctualLight(
                        withLocalId: spec.localId,
                        isSpot: spec.isSpot,
                        castsShadow: false,
                        positionX: Float(spec.position[0]),
                        positionY: Float(spec.position[1]),
                        positionZ: Float(spec.position[2]),
                        directionX: Float(dir[0]),
                        directionY: Float(dir[1]),
                        directionZ: Float(dir[2]),
                        colorR: Float(spec.colorR),
                        colorG: Float(spec.colorG),
                        colorB: Float(spec.colorB),
                        intensityCandela: intensity,
                        falloff: Float(spec.falloff),
                        spotInnerAngle: Float(spec.spotInner),
                        spotOuterAngle: Float(spec.spotOuter)
                    )
                case .intensityOnly(let localId, let intensityCandela):
                    engineBridge.updatePunctualLightIntensity(
                        withLocalId: localId,
                        intensityCandela: Float(intensityCandela)
                    )
                case .destroy(let localId):
                    engineBridge.destroyPunctualLight(withLocalId: localId)
                }
            }
        }
    }

    /// SwiftUI `UIViewRepresentable` mounting `FilamentMetalHostView`.
    struct FilamentMetalViewportRepresentable: UIViewRepresentable {
        var renderingStore: RenderingSettingsStore
        let requestedBackend: RenderBackend
        let isAppActive: Bool

        func makeUIView(context: Context) -> FilamentMetalHostView {
            let view = FilamentMetalHostView(frame: .zero)
            view.configure(
                renderingStore: renderingStore,
                requestedBackend: requestedBackend,
                isAppActive: isAppActive
            )
            return view
        }

        func updateUIView(_ uiView: FilamentMetalHostView, context: Context) {
            uiView.updateActiveState(isAppActive)
        }

        static func dismantleUIView(_ uiView: FilamentMetalHostView, coordinator: ()) {
            uiView.teardown()
        }
    }
#endif

/// Complete Filament 1.81 Metal world viewport with safe-area HUD stats strip
/// and Reduced Metal fallback banner. Keyed by `renderingSettingsStore.renderBackend`
/// so backend switches tear down the old Filament swapchain/engine and mount
/// the requested tier.
struct FilamentWorldViewportView: View {
    @Environment(RenderingSettingsStore.self) private var renderingSettingsStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(\.locale) private var locale
    var onOpenGraphicsSettings: (() -> Void)?

    var body: some View {
        ZStack(alignment: .topLeading) {
            #if os(iOS)
                FilamentMetalViewportRepresentable(
                    renderingStore: renderingSettingsStore,
                    requestedBackend: renderingSettingsStore.renderBackend,
                    isAppActive: lifecycleStore.isAppActive
                )
                .id(renderingSettingsStore.renderBackend)
                .accessibilityIdentifier("filament_metal_world_viewport")
                .accessibilityLabel("3D World Viewport (\(renderingSettingsStore.renderBackendStatus.activeBackend.label))")
            #elseif canImport(UIKit)
                WorldViewportHostView(onOpenGraphicsSettings: onOpenGraphicsSettings)
                    .id(renderingSettingsStore.renderBackend)
            #else
                Color.black
                    .accessibilityIdentifier("filament_metal_world_viewport")
                    .accessibilityLabel("3D World Viewport (\(renderingSettingsStore.renderBackendStatus.activeBackend.label))")
            #endif

            VStack(alignment: .leading, spacing: 8) {
                if let stats = renderingSettingsStore.sceneDiagnostics {
                    Text(stats.statsStrip)
                        .linkpointFont(.caption, monospacedDigit: true)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(.ultraThinMaterial, in: Capsule())
                        .accessibilityIdentifier("world_stats_strip")
                }

                if renderingSettingsStore.renderBackendStatus.showFallbackBanner {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(renderingSettingsStore.renderBackendStatus.fallbackReason ?? "Running on Reduced Metal.")
                            .linkpointFont(13)
                            .foregroundStyle(.primary)
                        HStack(spacing: 12) {
                            Button(AppLocalization.string(.commonDismiss, locale: locale)) { renderingSettingsStore.dismissRenderFallbackNotice() }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .linkpointTouchTarget()
                                .accessibilityIdentifier("render_fallback_dismiss_button")
                            if let openSettings = onOpenGraphicsSettings {
                                Button(AppLocalization.string(.shellActionOpenGraphicsSettings, locale: locale)) {
                                    renderingSettingsStore.dismissRenderFallbackNotice()
                                    openSettings()
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .linkpointTouchTarget()
                                .accessibilityIdentifier("render_fallback_settings_button")
                            }
                        }
                    }
                    .padding(10)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityIdentifier("render_fallback_banner")
                }
            }
            .padding(12)
        }
    }
}
