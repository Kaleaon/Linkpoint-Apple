// Linkpoint for iOS — Shared 3D world viewport host view.
//
// Mounts the native MetalKit renderer (`MetalWorldViewportRepresentable` +
// `WorldSurfaceView`) underneath the six staged HUD and control surfaces:
// 1. `WorldSurfaceView` (accessible touch/pinch/VoiceOver surface)
// 2. `WorldEssentialsCockpit` + `WorldZenToggle` (TopStart / TopEnd)
// 3. `WorldDrawerMount` (Quick-Prefs, AO, World Tools inside safe area)
// 4. `WorldToolsMenu` (mounted by `WorldDrawerMount`)
// 5. `WorldMovementPad` (BottomStart joystick / D-pad)
// 6. `WorldBottomEndCluster` (BottomEnd Cam/Hover, Fly, HUD scale)
//
// Guarded with `#if canImport(UIKit)` so `Package.swift` pure-Swift unit tests
// continue to compile cleanly without UIKit or MetalKit.

#if canImport(UIKit)
    import SwiftUI

    // MARK: - Host Controller (owns engine lifecycle & HUD state)

    @MainActor
    final class WorldViewportHostController: ObservableObject {
        @Published var cockpit = WorldCockpitState()
        @Published var bottomEnd = WorldBottomEndState()
        @Published var selectedPick: WorldPickResult?
        @Published var initErrorMessage: String?

        private(set) var engine: MetalWorldRenderEngine?
        private(set) var focusController: WorldInputFocusController?
        private weak var boundBridge: SessionBridge?

        func attachIfNeeded(bridge: SessionBridge, aoStore: ClientAoStore, aoAdapter: ClientAoSessionAdapter) {
            if boundBridge === bridge && (engine != nil || initErrorMessage != nil) {
                syncFromBridge(bridge: bridge, aoStore: aoStore, aoAdapter: aoAdapter)
                return
            }
            detach()
            boundBridge = bridge

            let focus = WorldInputFocusController(input: bridge.worldInputController)
            focus.worldActive = true
            self.focusController = focus

            let capability = RenderBackendProbe.detectMetalCapability()
            let selection = WorldRenderBackendResolver.resolveForMetalKit(
                requested: bridge.renderBackend,
                capability: capability
            )

            do {
                let metalEngine = try MetalWorldRenderEngine(requestedBackend: selection.backend)
                metalEngine.avatarYaw = bridge.movementBodyYaw
                metalEngine.hoverHeight = bridge.quickPrefsHoverHeight
                metalEngine.isFlying = bridge.quickPrefsIsFlying
                metalEngine.locomotionProvider = { [weak bridge] in
                    bridge?.movementLocomotion ?? .neutral
                }
                metalEngine.onCoupledAvatarYawChanged = { [weak bridge] yaw in
                    DispatchQueue.main.async {
                        bridge?.noteCameraCoupledAvatarYaw(yaw)
                    }
                }
                metalEngine.onFpsSample = { [weak bridge] fps in
                    DispatchQueue.main.async {
                        bridge?.feedAdaptiveFpsSample(fps)
                    }
                }

                self.engine = metalEngine
                self.initErrorMessage = nil

                bridge.updateRenderBackendStatus(selection.status)
                bridge.onMovementOrbitYaw = { [weak metalEngine] radians in
                    metalEngine?.orbitByYaw(radians)
                }
                bridge.startMovementDispatch()
                metalEngine.start()
                syncFromBridge(bridge: bridge, aoStore: aoStore, aoAdapter: aoAdapter)
            } catch {
                let fallbackStatus = RenderBackendProbe.buildInitFailureFallback(
                    requested: bridge.renderBackend,
                    capability: capability,
                    error: error
                )
                bridge.updateRenderBackendStatus(fallbackStatus)
                self.engine = nil
                self.initErrorMessage = fallbackStatus.fallbackReason ?? error.localizedDescription
            }
        }

        func detach() {
            focusController?.worldActive = false
            focusController?.overlayOpen = false
            focusController = nil

            if let bridge = boundBridge {
                bridge.onMovementOrbitYaw = nil
                bridge.stopMovementDispatch()
            }
            boundBridge = nil

            engine?.tearDown()
            engine = nil
        }

        func handleScenePhase(_ phase: ScenePhase) {
            switch phase {
            case .active:
                engine?.resumeFromBackground()
            case .inactive, .background:
                engine?.pauseForBackground()
            @unknown default:
                engine?.pauseForBackground()
            }
        }

        func syncFromBridge(bridge: SessionBridge, aoStore: ClientAoStore, aoAdapter: ClientAoSessionAdapter) {
            bottomEnd.isFlying = bridge.quickPrefsIsFlying
            bottomEnd.localHoverHeight = bridge.quickPrefsHoverHeight
            if let engine {
                engine.isFlying = bridge.quickPrefsIsFlying
                engine.hoverHeight = bridge.quickPrefsHoverHeight
                bottomEnd.wornHuds = engine.hudLayout.wornHuds
                bottomEnd.displayedHudId = engine.hudLayout.displayedHudId
                cockpit.cameraModeLabel = engine.cameraState.mode.label
            }
            cockpit.isSeated = bridge.movementLocomotion.isSeated
            cockpit.aoEnabled = aoStore.profile.enabled
            cockpit.aoSlotShortLabel = aoAdapter.runtime.detectedSlot.shortLabel
            focusController?.overlayOpen = cockpit.activeTool != .none || selectedPick != nil
        }

        func handlePick(_ pick: WorldPickResult?) {
            selectedPick = pick
            if pick != nil {
                cockpit.closeTool()
            }
            focusController?.overlayOpen = cockpit.activeTool != .none || selectedPick != nil
        }

        func dismissPick() {
            selectedPick = nil
            focusController?.overlayOpen = cockpit.activeTool != .none
            if cockpit.activeTool == .none {
                focusController?.noteOverlayClosed()
            }
        }
    }

    // MARK: - Shared World Viewport Host View

    /// Shared 3D world viewport host mounted in `DockedSessionHost`,
    /// `ConnectedView`, and `AppContentDispatcherView`, keyed by
    /// `bridge.renderBackend` so switching backends cleanly tears down and
    /// recreates the engine.
    struct WorldViewportHostView: View {
        @Environment(SessionBridge.self) private var bridge
        @EnvironmentObject private var clientAoStore: ClientAoStore
        @EnvironmentObject private var clientAoAdapter: ClientAoSessionAdapter
        @Environment(\.scenePhase) private var scenePhase

        @StateObject private var controller = WorldViewportHostController()
        @State private var showingGesturesSheet = false
        @State private var showingCameraSheet = false
        @State private var showingDiagnosticsSheet = false

        var onOpenGraphicsSettings: () -> Void = {}
        var onOpenVoiceControls: () -> Void = {}
        var bottomClearance: CGFloat = WorldDrawerGeometry.bottomClearanceWithoutChatBar

        var body: some View {
            ZStack {
                // 1. Live MetalKit 3D viewport + accessible WorldSurfaceView
                viewportLayer

                // 2. HUD overlays inside safe-area bounds
                hudOverlayLayer
            }
            .accessibilityIdentifier("world_viewport_host")
            .onAppear {
                controller.attachIfNeeded(
                    bridge: bridge,
                    aoStore: clientAoStore,
                    aoAdapter: clientAoAdapter
                )
            }
            .onDisappear {
                controller.detach()
            }
            .onChange(of: scenePhase) { _, phase in
                controller.handleScenePhase(phase)
            }
            .onChange(of: bridge.quickPrefsIsFlying) { _, _ in
                controller.syncFromBridge(bridge: bridge, aoStore: clientAoStore, aoAdapter: clientAoAdapter)
            }
            .onChange(of: bridge.quickPrefsHoverHeight) { _, _ in
                controller.syncFromBridge(bridge: bridge, aoStore: clientAoStore, aoAdapter: clientAoAdapter)
            }
            .onChange(of: bridge.movementLocomotion) { _, _ in
                controller.syncFromBridge(bridge: bridge, aoStore: clientAoStore, aoAdapter: clientAoAdapter)
            }
            .onChange(of: clientAoStore.profile.enabled) { _, _ in
                controller.syncFromBridge(bridge: bridge, aoStore: clientAoStore, aoAdapter: clientAoAdapter)
            }
            .onChange(of: clientAoAdapter.runtime.detectedSlot) { _, _ in
                controller.syncFromBridge(bridge: bridge, aoStore: clientAoStore, aoAdapter: clientAoAdapter)
            }
            .onChange(of: controller.cockpit.activeTool) { _, nextTool in
                if nextTool != .none {
                    controller.selectedPick = nil
                }
                controller.focusController?.overlayOpen = nextTool != .none || controller.selectedPick != nil
                if nextTool == .none && controller.selectedPick == nil {
                    controller.focusController?.noteOverlayClosed()
                }
            }
            .sheet(isPresented: $showingGesturesSheet) {
                GesturesView()
                    .environment(bridge)
            }
            .sheet(isPresented: $showingCameraSheet) {
                CameraView()
                    .environment(bridge)
            }
            .sheet(isPresented: $showingDiagnosticsSheet) {
                DiagnosticsSummaryView(regionName: activeRegionName)
                    .environment(bridge)
            }
        }

        private var activeRegionName: String {
            if case .connected(let session) = bridge.state {
                return session.regionName ?? ""
            }
            return ""
        }

        @ViewBuilder
        private var viewportLayer: some View {
            if let engine = controller.engine, let focus = controller.focusController {
                MetalWorldViewportRepresentable(
                    engine: engine,
                    focusController: focus,
                    onPickResult: { pick in
                        if controller.cockpit.quickTouchEnabled, let pick {
                            bridge.touchObject(
                                localId: pick.localId,
                                face: pick.face,
                                uv: (pick.uv.x, pick.uv.y),
                                st: (pick.st.x, pick.st.y)
                            )
                        } else {
                            controller.handlePick(pick)
                        }
                    },
                    onActivateHudPrim: { localId in
                        bridge.touchObject(
                            localId: localId,
                            face: 0,
                            uv: (0.5, 0.5),
                            st: (0.5, 0.5)
                        )
                    }
                )
                .ignoresSafeArea()
            } else {
                ZStack {
                    Color.black
                    VStack(spacing: 8) {
                        Image(systemName: "cube.transparent")
                            .linkpointFont(.largeTitle)
                            .foregroundStyle(.secondary)
                        Text(controller.initErrorMessage ?? "Initializing Metal 3D viewport…")
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 24)
                    }
                }
            }
        }

        @ViewBuilder
        private var hudOverlayLayer: some View {
            ZStack {
                // Top bar: Essentials cockpit (hidden in Zen) + Zen toggle (always reachable TopEnd)
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .top, spacing: 8) {
                        if !controller.cockpit.zenMode {
                            WorldEssentialsCockpit(
                                state: $controller.cockpit,
                                onOpenVoiceControls: onOpenVoiceControls,
                                onStandUp: {
                                    bridge.standUp()
                                }
                            )
                        } else {
                            Spacer(minLength: 0)
                        }

                        WorldZenToggle(
                            zenMode: $controller.cockpit.zenMode,
                            onToggleZen: {
                                if controller.cockpit.zenMode {
                                    controller.cockpit.closeTool()
                                    controller.dismissPick()
                                }
                            }
                        )
                    }
                    .padding(.top, 8)
                    .padding(.horizontal, 8)

                    if !controller.cockpit.zenMode && bridge.renderBackendStatus.showFallbackBanner {
                        renderFallbackBanner
                            .padding(.horizontal, 10)
                    }

                    Spacer(minLength: 0)
                }

                // TopStart drawers (Quick-Prefs, AO, World Tools) — hidden in Zen or while pick is open
                if !controller.cockpit.zenMode {
                    VStack {
                        HStack {
                            WorldDrawerMount(
                                cockpit: $controller.cockpit,
                                aoStore: clientAoStore,
                                aoAdapter: clientAoAdapter,
                                isPickOpen: controller.selectedPick != nil,
                                bottomClearance: bottomClearance,
                                onSelectToolItem: handleToolsMenuItem,
                                onCycleCameraMode: {
                                    controller.engine?.cycleCameraMode()
                                    if let label = controller.engine?.cameraState.mode.label {
                                        controller.cockpit.cameraModeLabel = label
                                    }
                                },
                                onToggleQuickTouch: {
                                    controller.cockpit.quickTouchEnabled.toggle()
                                }
                            )
                            Spacer(minLength: 0)
                        }
                        Spacer(minLength: 0)
                    }
                }

                // Selected object pick banner (hides drawers while open)
                if let pick = controller.selectedPick, !controller.cockpit.zenMode {
                    VStack {
                        Spacer(minLength: 0)
                        pickActionCard(for: pick)
                            .padding(.horizontal, 16)
                            .padding(.bottom, bottomClearance + 64)
                    }
                }

                // Bottom controls: Movement pad (BottomStart) + Cam/Hover/Fly/HUD cluster (BottomEnd)
                if !controller.cockpit.zenMode {
                    VStack {
                        Spacer(minLength: 0)
                        HStack(alignment: .bottom, spacing: 8) {
                            WorldMovementPad(
                                bottomClearance: bottomClearance,
                                hardwareInputActive: bridge.worldInputController.axes.hardwareActive,
                                joystickHorizontalMode: MovementPreferences.horizontalMode()
                            )
                            Spacer(minLength: 0)
                            WorldBottomEndCluster(
                                state: $controller.bottomEnd,
                                actions: bottomEndActions
                            )
                            .padding(.bottom, max(bottomClearance - 12, 0))
                        }
                    }
                }
            }
        }

        private var bottomEndActions: WorldBottomEndActions {
            WorldBottomEndActions(
                onZoomBy: { deltaMeters in
                    controller.engine?.zoomCamera(deltaMeters: deltaMeters)
                    if let label = controller.engine?.cameraState.mode.label {
                        controller.cockpit.cameraModeLabel = label
                    }
                },
                onSetHoverHeight: { height, syncImmediately in
                    bridge.setQuickPrefsHoverHeight(height, syncImmediately: syncImmediately)
                    controller.engine?.hoverHeight = bridge.quickPrefsHoverHeight
                    controller.bottomEnd.localHoverHeight = bridge.quickPrefsHoverHeight
                },
                onToggleFly: { nextFly in
                    bridge.setQuickPrefsFlying(nextFly)
                    controller.engine?.isFlying = nextFly
                    controller.bottomEnd.isFlying = nextFly
                    if !nextFly {
                        var pressed = bridge.movementPressedButtonsState
                        pressed.up = false
                        pressed.down = false
                        bridge.noteMovementPadPressed(pressed)
                    }
                },
                onFlyStep: { direction in
                    bridge.movementTapStep(.up, direction: direction)
                },
                onFlyPressedChanged: { up, down in
                    var pressed = bridge.movementPressedButtonsState
                    if let up { pressed.up = up }
                    if let down { pressed.down = down }
                    bridge.noteMovementPadPressed(pressed)
                },
                onHudScaleBy: { delta in
                    controller.engine?.adjustHudScale(delta: delta)
                },
                onResetHudLayout: {
                    controller.engine?.resetHudLayout()
                },
                onSelectHud: { localId in
                    controller.engine?.selectHud(localId: localId)
                    controller.bottomEnd.displayedHudId = controller.engine?.hudLayout.displayedHudId
                }
            )
        }

        private func handleToolsMenuItem(_ item: WorldToolsMenuItem) {
            controller.cockpit.closeTool()
            switch item {
            case .gestures:
                showingGesturesSheet = true
            case .camera:
                showingCameraSheet = true
            case .inspect3D:
                showingDiagnosticsSheet = true
            case .photo, .search, .quickTouch, .rlva:
                break
            }
        }

        private var renderFallbackBanner: some View {
            VStack(alignment: .leading, spacing: 6) {
                Text(bridge.renderBackendStatus.fallbackReason ?? "Running on Reduced Metal.")
                    .linkpointFont(.footnote)
                    .foregroundStyle(.primary)
                HStack(spacing: 12) {
                    Button("Dismiss") { bridge.dismissRenderFallbackNotice() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .frame(minHeight: 48)
                        .accessibilityIdentifier("render_fallback_dismiss_button")
                    Button("Open Graphics Settings") {
                        bridge.dismissRenderFallbackNotice()
                        onOpenGraphicsSettings()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .frame(minHeight: 48)
                    .accessibilityIdentifier("render_fallback_settings_button")
                }
            }
            .padding(10)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
            .accessibilityIdentifier("render_fallback_banner")
        }

        private func pickActionCard(for pick: WorldPickResult) -> some View {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(pick.label)
                        .linkpointFont(.headline)
                        .linkpointHeading(.h2)
                        .lineLimit(1)
                    Text(String(format: "%.1f m away", pick.distanceMeters))
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Button("Touch") {
                    bridge.touchObject(
                        localId: pick.localId,
                        face: pick.face,
                        uv: (pick.uv.x, pick.uv.y),
                        st: (pick.st.x, pick.st.y)
                    )
                }
                .buttonStyle(.borderedProminent)
                .frame(minHeight: 48)
                .accessibilityIdentifier("world_pick_touch_button")

                Button(
                    action: { controller.dismissPick() },
                    label: {
                        Image(systemName: "xmark")
                    }
                )
                .buttonStyle(.bordered)
                .frame(minWidth: 48, minHeight: 48)
                .accessibilityLabel("Close object selection")
                .accessibilityIdentifier("world_pick_close_button")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            .accessibilityIdentifier("world_pick_card")
        }
    }
#endif
