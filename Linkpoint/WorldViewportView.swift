// Linkpoint for iOS — Live Filament 1.81 on Metal SwiftUI 3D viewport.
//
// Hosts `WorldSurfaceView` (backed by `CAMetalLayer`) inside a
// `UIViewRepresentable`, manages engine initialization and graceful fallback
// via `RenderBackendProbe.createEngineSelection` / `buildInitFailureFallback`,
// wires `SwapChainLifecyclePolicy` to `scenePhase` and layer layout changes,
// applies live graphics/shadow/glow preferences without relogging, feeds
// measured diagnostics and FPS into `SessionBridge`, and mounts the World HUD
// overlays (`WorldEssentialsCockpit`, `WorldZenToggle`, `WorldDrawerMount`,
// `WorldMovementPad`, and the fallback banner) with safe-area awareness.

import QuartzCore
import SwiftUI
#if os(iOS)
    import UIKit
#endif

#if os(iOS)

    // MARK: - UIViewRepresentable host for WorldSurfaceView + FilamentMetalRenderEngine

    /// Bridges UIKit's `CAMetalLayer`-backed `WorldSurfaceView` to SwiftUI and
    /// owns the active `FilamentMetalRenderEngine` for the selected `RenderBackend`.
    struct WorldMetalSurfaceRepresentable: UIViewRepresentable {
        let requestedBackend: RenderBackend
        let qualityConfig: WorldRenderQualityConfig
        let isForegroundActive: Bool
        @Binding var cameraPose: WorldOrbitCameraPose
        let renderingSettingsStore: RenderingSettingsStore
        let onEngineUnavailable: (String) -> Void

        func makeCoordinator() -> Coordinator {
            Coordinator(
                requestedBackend: requestedBackend,
                qualityConfig: qualityConfig,
                cameraPose: $cameraPose,
                renderingSettingsStore: renderingSettingsStore,
                onEngineUnavailable: onEngineUnavailable
            )
        }

        func makeUIView(context: Context) -> WorldSurfaceView {
            let surface = WorldSurfaceView(frame: .zero)
            let coordinator = context.coordinator
            coordinator.attach(to: surface)
            coordinator.updateForegroundState(isForegroundActive)
            return surface
        }

        func updateUIView(_ uiView: WorldSurfaceView, context: Context) {
            let coordinator = context.coordinator
            coordinator.applyQuality(qualityConfig)
            coordinator.updateCamera(cameraPose)
            coordinator.updateForegroundState(isForegroundActive)
        }

        static func dismantleUIView(_ uiView: WorldSurfaceView, coordinator: Coordinator) {
            coordinator.teardown()
        }

        @MainActor
        final class Coordinator {
            private let requestedBackend: RenderBackend
            private var qualityConfig: WorldRenderQualityConfig
            private let cameraPoseBinding: Binding<WorldOrbitCameraPose>
            private weak var renderingSettingsStore: RenderingSettingsStore?
            private let onEngineUnavailable: (String) -> Void

            private var engine: FilamentMetalRenderEngine?
            private var currentPose: WorldOrbitCameraPose
            private var hasAttachedLayer: Bool = false
            private var isForegroundActive: Bool = true
            private var didFailToStart: Bool = false

            init(
                requestedBackend: RenderBackend,
                qualityConfig: WorldRenderQualityConfig,
                cameraPose: Binding<WorldOrbitCameraPose>,
                renderingSettingsStore: RenderingSettingsStore,
                onEngineUnavailable: @escaping (String) -> Void
            ) {
                self.requestedBackend = requestedBackend
                self.qualityConfig = qualityConfig
                self.cameraPoseBinding = cameraPose
                self.currentPose = cameraPose.wrappedValue
                self.renderingSettingsStore = renderingSettingsStore
                self.onEngineUnavailable = onEngineUnavailable
            }

            func attach(to surface: WorldSurfaceView) {
                // Wire touch orbit, pinch zoom, and tap callbacks while preserving
                // WorldSurfaceView's single-pointer routing and VoiceOver virtual nodes.
                surface.onWorldDragDelta = { [weak self] dx, dy in
                    guard let self else { return }
                    self.currentPose.applyOrbitDelta(dxPoints: Float(dx), dyPoints: Float(dy))
                    self.cameraPoseBinding.wrappedValue = self.currentPose
                    self.engine?.updateCamera(self.currentPose)
                }
                surface.onPinchScale = { [weak self] factor in
                    guard let self else { return }
                    self.currentPose.applyPinchScale(Float(factor))
                    self.cameraPoseBinding.wrappedValue = self.currentPose
                    self.engine?.updateCamera(self.currentPose)
                }
                surface.onSurfaceLayoutChanged = { [weak self] layer, drawableSize, scale in
                    guard let self else { return }
                    let size = WorldViewportSize(
                        widthPx: Int(drawableSize.width),
                        heightPx: Int(drawableSize.height),
                        scale: Float(scale)
                    )
                    guard size.isValid else { return }
                    self.startEngineIfNeeded()
                    guard let engine = self.engine else { return }
                    if !self.hasAttachedLayer {
                        self.hasAttachedLayer = true
                        engine.attachMetalLayer(layer, viewportSize: size)
                    } else {
                        engine.resize(viewportSize: size)
                    }
                }
                surface.onSurfaceDetached = { [weak self] in
                    guard let self else { return }
                    self.hasAttachedLayer = false
                    self.engine?.detachMetalLayer()
                }

                startEngineIfNeeded()
            }

            func applyQuality(_ config: WorldRenderQualityConfig) {
                qualityConfig = config
                engine?.applyQuality(config)
            }

            func updateCamera(_ pose: WorldOrbitCameraPose) {
                guard pose != currentPose else { return }
                currentPose = pose
                engine?.updateCamera(pose)
            }

            func updateForegroundState(_ active: Bool) {
                guard active != isForegroundActive else { return }
                isForegroundActive = active
                if active {
                    engine?.resume()
                } else {
                    engine?.pause()
                }
            }

            func teardown() {
                engine?.teardown()
                engine = nil
                hasAttachedLayer = false
            }

            private func startEngineIfNeeded() {
                guard engine == nil, !didFailToStart else { return }

                let capability = RenderBackendProbe.detectMetalCapability()
                let selection = RenderBackendProbe.createEngineSelection(
                    requested: requestedBackend,
                    capability: capability
                )
                renderingSettingsStore?.updateRenderBackendStatus(selection.status)

                // Try the pre-flight selected backend first.
                if let started = tryStartEngine(backend: selection.backend) {
                    engine = started
                    return
                }

                // If full `.metal` failed at runtime, fall back automatically to `.metalReduced`.
                if selection.backend == .metal {
                    let fallbackError = NSError(
                        domain: "app.linkpoint.render",
                        code: 2001,
                        userInfo: [NSLocalizedDescriptionKey: "Metal engine failed to initialize."]
                    )
                    let fallbackStatus = RenderBackendProbe.buildInitFailureFallback(
                        requested: .metal,
                        capability: capability,
                        error: fallbackError
                    )
                    renderingSettingsStore?.updateRenderBackendStatus(fallbackStatus)

                    if let reduced = tryStartEngine(backend: .metalReduced) {
                        engine = reduced
                        return
                    }
                }

                // Both full Metal and Reduced Metal failed — surface the safe placeholder without crashing.
                didFailToStart = true
                let fatalError = NSError(
                    domain: "app.linkpoint.render",
                    code: 2002,
                    userInfo: [NSLocalizedDescriptionKey: "Unable to initialize Filament on Metal."]
                )
                let status = RenderBackendProbe.buildInitFailureFallback(
                    requested: .metalReduced,
                    capability: capability,
                    error: fatalError
                )
                renderingSettingsStore?.updateRenderBackendStatus(status)
                onEngineUnavailable(status.fallbackReason ?? "3D Metal viewport unavailable on this device.")
            }

            private func tryStartEngine(backend: RenderBackend) -> FilamentMetalRenderEngine? {
                let candidate = FilamentMetalRenderEngine(backend: backend)
                candidate.onBeforeFrameRender = { [weak self, weak candidate] pose, dtSeconds in
                    guard let self, let store = self.renderingSettingsStore, let engine = candidate else { return }
                    let actions = store.syncFilamentLights(
                        cameraPosition: pose.eyePosition,
                        cameraAt: pose.forwardUnit,
                        farClip: Double(self.qualityConfig.drawDistanceMeters),
                        frameInterval: dtSeconds,
                        deferred: true,
                        localLightCount: self.qualityConfig.maxLocalLights
                    )
                    engine.syncLights(
                        actions: actions,
                        sunShadow: store.sunShadowOptions,
                        sunShadowsEnabled: store.sunShadowsActive && self.qualityConfig.sunShadowsEnabled
                    )
                }
                candidate.onDiagnosticsUpdate = { [weak self] diag in
                    guard let store = self?.renderingSettingsStore else { return }
                    let snapshot = diag.toSceneDiagnosticsSnapshot()
                    store.updateSceneDiagnostics(snapshot)
                    if diag.fps > 0 {
                        store.feedAdaptiveFpsSample(diag.fps)
                    }
                }

                do {
                    try candidate.start()
                    let effectiveQuality = WorldRenderQualityConfig.resolve(
                        backend: backend,
                        drawDistanceMeters: qualityConfig.drawDistanceMeters,
                        shadowDetail: qualityConfig.shadowDetail,
                        glowOn: qualityConfig.glowEnabled
                    )
                    candidate.applyQuality(effectiveQuality)
                    candidate.updateCamera(currentPose)
                    if !isForegroundActive {
                        candidate.pause()
                    }
                    return candidate
                } catch {
                    candidate.teardown()
                    return nil
                }
            }
        }
    }
#endif

// MARK: - WorldViewportView (live 3D surface + HUD overlays)

/// Live 3D Metal world viewport with safe-area-aware HUD overlays:
/// `WorldEssentialsCockpit`, `WorldZenToggle`, `WorldDrawerMount`,
/// `WorldMovementPad`, and the auto-fallback banner.
struct WorldViewportView: View {
    @Environment(RenderingSettingsStore.self) private var renderingSettingsStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @EnvironmentObject private var clientAoStore: ClientAoStore
    @EnvironmentObject private var clientAoAdapter: ClientAoSessionAdapter
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openWorldAreaSearch) private var openWorldAreaSearch
    @Environment(\.onWorldZenModeChanged) private var onWorldZenModeChanged

    var onOpenGraphicsSettings: () -> Void = {}
    var onOpenVoiceControls: () -> Void = {}
    var onSelectToolItem: (WorldToolsMenuItem) -> Void = { _ in }
    var onZenModeChanged: ((Bool) -> Void)?

    @State private var cameraPose: WorldOrbitCameraPose = .default
    @State private var cockpit = WorldCockpitState()
    @State private var fallbackPlaceholderReason: String?

    private var activeQualityConfig: WorldRenderQualityConfig {
        WorldRenderQualityConfig.resolve(
            backend: renderingSettingsStore.renderBackend,
            drawDistanceMeters: renderingSettingsStore.graphicsRenderPreferences.drawDistanceMeters,
            shadowDetail: renderingSettingsStore.shadowDetail,
            glowOn: renderingSettingsStore.glowOn
        )
    }

    private var isForegroundActive: Bool {
        scenePhase == .active && lifecycleStore.isSceneForegroundActive
    }

    var body: some View {
        #if os(iOS)
            ZStack {
                if let reason = fallbackPlaceholderReason {
                    safeFallbackView(reason: reason)
                } else {
                    WorldMetalSurfaceRepresentable(
                        requestedBackend: renderingSettingsStore.renderBackend,
                        qualityConfig: activeQualityConfig,
                        isForegroundActive: isForegroundActive,
                        cameraPose: $cameraPose,
                        renderingSettingsStore: renderingSettingsStore,
                        onEngineUnavailable: { reason in
                            fallbackPlaceholderReason = reason
                        }
                    )
                    // Keyed by `renderingSettingsStore.renderBackend` so switching between `.metal`
                    // and `.metalReduced` tears down the old engine and mounts the
                    // new tier cleanly without leaking swapchains.
                    .id(renderingSettingsStore.renderBackend)
                    .ignoresSafeArea(.container, edges: [])
                    .accessibilityIdentifier("world_metal_viewport")
                }

                // Safe-area-aware HUD overlays.
                hudOverlays
            }
            .onChange(of: renderingSettingsStore.renderBackend) { _, _ in
                // Allow retry when the user switches backend tier in Graphics Settings.
                fallbackPlaceholderReason = nil
            }
            .onChange(of: clientAoAdapter.runtime) { _, runtime in
                cockpit.aoEnabled = runtime.enabled
                cockpit.aoSlotShortLabel = runtime.detectedSlot.shortLabel
            }
            .onAppear {
                cockpit.aoEnabled = clientAoAdapter.runtime.enabled
                cockpit.aoSlotShortLabel = clientAoAdapter.runtime.detectedSlot.shortLabel
                onWorldZenModeChanged?(cockpit.zenMode)
                onZenModeChanged?(cockpit.zenMode)
            }
            .onDisappear {
                onWorldZenModeChanged?(false)
                onZenModeChanged?(false)
            }
            .onChange(of: cockpit.zenMode) { _, isZen in
                onWorldZenModeChanged?(isZen)
                onZenModeChanged?(isZen)
            }
        #else
            WorldViewportHostView(
                onOpenGraphicsSettings: onOpenGraphicsSettings,
                onOpenVoiceControls: onOpenVoiceControls,
                onZenModeChanged: onZenModeChanged
            )
            .id(renderingSettingsStore.renderBackend)
            .accessibilityIdentifier("world_metal_viewport")
        #endif
    }

    @ViewBuilder
    private var hudOverlays: some View {
        ZStack {
            // Top bar: Essentials cockpit (leading) + Zen toggle (trailing).
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 8) {
                    if !cockpit.zenMode {
                        WorldEssentialsCockpit(
                            state: $cockpit,
                            onOpenVoiceControls: onOpenVoiceControls,
                            onStandUp: {
                                commerceInventoryStore.standUp()
                                clientAoAdapter.noteStandUp()
                            }
                        )
                    } else {
                        Spacer()
                    }
                    WorldZenToggle(zenMode: $cockpit.zenMode)
                }
                .padding(.horizontal, 8)
                .padding(.top, 8)

                if !cockpit.zenMode, renderingSettingsStore.renderBackendStatus.showFallbackBanner {
                    fallbackBanner
                        .padding(.horizontal, 10)
                }

                if !cockpit.zenMode, let diag = renderingSettingsStore.sceneDiagnostics {
                    Text(diag.statsStrip)
                        .linkpointMonospacedFont(.caption2)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.ultraThinMaterial, in: Capsule())
                        .padding(.leading, 10)
                        .accessibilityIdentifier("world_stats_strip")
                }

                Spacer()
            }

            // TopStart drawers (Quick-Prefs, AO, World Tools), hidden in Zen mode.
            if !cockpit.zenMode {
                VStack {
                    HStack {
                        WorldDrawerMount(
                            cockpit: $cockpit,
                            aoStore: clientAoStore,
                            aoAdapter: clientAoAdapter,
                            isPickOpen: false,
                            bottomClearance: WorldDrawerGeometry.bottomClearanceWithoutChatBar,
                            onSelectToolItem: { item in
                                if item == .search {
                                    cockpit.closeTool()
                                    openWorldAreaSearch?()
                                }
                                onSelectToolItem(item)
                            },
                            onCycleCameraMode: {
                                cameraPose = .default
                            },
                            onToggleQuickTouch: {
                                cockpit.quickTouchEnabled.toggle()
                            }
                        )
                        Spacer()
                    }
                    Spacer()
                }
            }

            // BottomStart movement pad (Touch Joystick / D-Pad), hidden in Zen mode.
            if !cockpit.zenMode {
                VStack {
                    Spacer()
                    HStack {
                        WorldMovementPad(
                            bottomClearance: WorldDrawerGeometry.bottomClearanceWithoutChatBar,
                            hardwareInputActive: false
                        )
                        Spacer()
                    }
                }
            }
        }
    }

    private var fallbackBanner: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(renderingSettingsStore.renderBackendStatus.fallbackReason ?? "Running on Reduced Metal.")
                .linkpointFont(.footnote)
            HStack(spacing: 12) {
                Button("Dismiss") { renderingSettingsStore.dismissRenderFallbackNotice() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .linkpointTouchTarget()
                    .accessibilityIdentifier("render_fallback_dismiss_button")
                Button("Open Graphics Settings") {
                    renderingSettingsStore.dismissRenderFallbackNotice()
                    onOpenGraphicsSettings()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .linkpointTouchTarget()
                .accessibilityIdentifier("render_fallback_settings_button")
            }
        }
        .padding(10)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
        .accessibilityIdentifier("render_fallback_banner")
    }

    private func safeFallbackView(reason: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "cube.transparent")
                .linkpointFont(.largeTitle)
                .foregroundStyle(.secondary)
            Text("3D Viewport Unavailable")
                .linkpointFont(.headline)
            Text(reason)
                .linkpointFont(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal)
            Button("Open Graphics Settings", action: onOpenGraphicsSettings)
                .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .linkpointScreenSurface()
        .accessibilityIdentifier("world_safe_fallback")
    }
}
