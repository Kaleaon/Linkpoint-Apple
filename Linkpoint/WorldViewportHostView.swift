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
// Multiplatform host view (`iOS`, `macOS`, `visionOS`); UIKit and AppKit
// snapshot capture helpers are guarded with `#if canImport(UIKit)` / `#if canImport(AppKit)`.

#if canImport(AVKit)
    import AVKit
#endif
import Observation
import SwiftUI
#if canImport(UIKit)
    import UIKit
#elseif canImport(AppKit)
    import AppKit
#endif

// MARK: - Host Controller (owns engine lifecycle & HUD state)

@MainActor
@Observable
final class WorldViewportHostController {
    var cockpit = WorldCockpitState()
    var bottomEnd = WorldBottomEndState()
    var eepSession = EepEditorSessionState()
    var hudOverlayState = HudOverlayState()
    var sharedMediaTarget: ObjectMediaSnapshot? {
        didSet {
            let present = sharedMediaTarget != nil
            hudOverlayState = hudOverlayState.setSharedMediaTarget(present: present)
            let blocking = isBlockingOverlayOpen
            focusController?.overlayOpen = blocking
            if !present && !blocking {
                focusController?.noteOverlayClosed()
            }
        }
    }

    var sharedMediaInitialFaceIndex: Int?
    var selectedPick: WorldPickResult? {
        didSet {
            cockpit.buildStudioAvailable = boundLifecycleStore?.hasLiveSession ?? false
            syncGizmoState()
        }
    }

    var buildSelection = WorldBuildSelectionState()
    var gizmoMode: WorldGizmoMode = .none {
        didSet {
            syncGizmoState()
        }
    }

    var gizmoSnap = WorldGizmoSnapConfig.loadPersisted() {
        didSet {
            let clamped = gizmoSnap.clamped()
            if clamped != gizmoSnap {
                gizmoSnap = clamped
                return
            }
            clamped.savePersisted()
            syncGizmoState()
        }
    }

    var alignPackMode: Bool = false

    var pendingRezPreset: PrimCreationPreset?
    var buildStatusMessage: String?
    var buildStatusIsError: Bool = true
    @ObservationIgnored private var buildStatusDismissTask: Task<Void, Never>?
    @ObservationIgnored private var gizmoThrottle = BuildStudioGizmoThrottlePolicy()

    func showTransientStatusMessage(
        _ message: String,
        isError: Bool = false,
        durationSeconds: TimeInterval = 3.0
    ) {
        buildStatusDismissTask?.cancel()
        buildStatusIsError = isError
        buildStatusMessage = message
        buildStatusDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(max(durationSeconds, 0.5)))
            guard !Task.isCancelled else { return }
            if self?.buildStatusMessage == message {
                self?.buildStatusMessage = nil
                self?.buildStatusIsError = true
            }
        }
    }

    var initErrorMessage: String?
    private(set) var lifecycleState: ViewportLifecycleState = .initializing

    @ObservationIgnored private(set) var engine: (any WorldRenderEngine)?
    #if os(iOS) || os(macOS)
        let videoRecorder = ViewportVideoRecorder()
    #endif

    init(engine: (any WorldRenderEngine)? = nil) {
        self.engine = engine
    }

    @ObservationIgnored private(set) var focusController: WorldInputFocusController?
    @ObservationIgnored private weak var boundRenderingStore: RenderingSettingsStore?
    @ObservationIgnored private weak var boundTeleportStore: TeleportStore?
    @ObservationIgnored private weak var boundLifecycleStore: SessionLifecycleStore?
    @ObservationIgnored private weak var boundCommerceStore: CommerceInventoryStore?
    @ObservationIgnored private var sceneSyncTimer: Timer?
    /// Tracked (mirror cycle 617, G-616-1 audit):
    /// presentation state feeding the computed
    /// `isBlockingOverlayOpen`; ignored, a body
    /// reader of either would not invalidate when
    /// the snapshot sheet presents/dismisses (the
    /// imperative focus updates in the setter below
    /// masked it). Low-frequency (sheet present/
    /// dismiss only); writes are equality-suppressed.
    private(set) var isSnapshotPreviewPresented: Bool = false
    private(set) var isAvatarHealthPresented: Bool = false
    var hudHoverLabels: [UnifiedHudPresentationPolicy.HoverLabel] = []
    /// Live camera distance in meters (`0` in mouselook), driving
    /// `RlvaVisionSphereState.overlayAlpha(cameraDistanceMeters:)`.
    var cameraDistanceMeters: Float = CameraRigCouplingPolicy.defaultDistance
    private var lastViewportSize = SIMD2<Float>(0, 0)

    /// Last laid-out viewport size in points, for
    /// snapshot capture dimensions.
    var viewportSize: CGSize {
        CGSize(
            width: Double(lastViewportSize.x),
            height: Double(lastViewportSize.y)
        )
    }

    func syncCameraDistanceFromEngine() {
        guard let engine else { return }
        let nextDistance: Float = engine.cameraState.mode == .mouselook ? 0 : engine.cameraState.distance
        if abs(cameraDistanceMeters - nextDistance) > 0.001 {
            cameraDistanceMeters = nextDistance
        }
        let nextLabel = engine.cameraState.mode.label
        if cockpit.cameraModeLabel != nextLabel {
            cockpit.cameraModeLabel = nextLabel
        }
    }

    func updateViewportGeometry(size: CGSize, safeArea: EdgeInsets) {
        let nextSize = SIMD2<Float>(Float(max(size.width, 0)), Float(max(size.height, 0)))
        lastViewportSize = nextSize
        engine?.hudSafeAreaInsets = WorldHudSafeAreaInsets(
            top: Double(safeArea.top),
            bottom: Double(safeArea.bottom),
            leading: Double(safeArea.leading),
            trailing: Double(safeArea.trailing)
        )
        refreshHudHoverLabels()
    }

    func refreshHudHoverLabels() {
        guard let engine, lastViewportSize.x > 0, lastViewportSize.y > 0 else {
            if !hudHoverLabels.isEmpty {
                hudHoverLabels = []
            }
            return
        }
        let next = engine.projectedHudHoverLabels(viewportSize: lastViewportSize)
        if hudHoverLabels != next {
            hudHoverLabels = next
        }
    }

    var modalOverlaySurfaces: ModalOverlaySurfaces {
        var surfaces = ModalOverlaySurfaces()
        surfaces.selectedPick = selectedPick != nil
        surfaces.sharedMediaTarget = hudOverlayState.hasSharedMediaTarget
        surfaces.snapshotPreviewShown = isSnapshotPreviewPresented
        return surfaces
    }

    var isBlockingOverlayOpen: Bool {
        let activeModalTool: DockedWorldTool? = isAvatarHealthPresented ? .avatarHealth : nil
        let modalOverlayOpen = DockedViewportPolicy.overlayOpen(
            activeTool: activeModalTool,
            cameraControlsExpanded: false,
            surfaces: modalOverlaySurfaces
        )
        return (cockpit.activeTool != .none
            && cockpit.activeTool != .eepEditor
            && cockpit.activeTool != .places
            && cockpit.activeTool != .animationExplorer)
            || modalOverlayOpen
    }

    var showMinimapOverlay: Bool {
        let expanded = WorldHudSlotArchitecture.anySheetOrPickExpanded(
            camControlsExpanded: false,
            activeToolPresent: cockpit.activeTool != .none,
            pickPresent: selectedPick != nil,
            sharedMediaPresent: hudOverlayState.hasSharedMediaTarget
        )
        return WorldHudSlotArchitecture.showMinimap(
            zenMode: cockpit.zenMode,
            anySheetOrPickExpanded: expanded
        )
    }

    func openSharedMedia(_ snapshot: ObjectMediaSnapshot, faceIndex: Int? = nil) {
        sharedMediaInitialFaceIndex = faceIndex
        sharedMediaTarget = snapshot
    }

    func dismissSharedMedia() {
        sharedMediaInitialFaceIndex = nil
        sharedMediaTarget = nil
    }

    @discardableResult
    func dismissTopHudOverlay() -> Bool {
        guard let top = hudOverlayState.topOverlay else { return false }
        hudOverlayState = hudOverlayState.dismissTopOverlay()
        switch top {
        case .sharedMedia:
            dismissSharedMedia()
        case .selectedPick:
            dismissPick()
        case .activeTool, .cameraControls:
            cockpit.closeTool()
        case .diagnosticPick, .hudEditLayout, .hoverPopover, .hudMenu:
            break
        }
        return true
    }

    func resetOverlaysForZenMode() {
        hudOverlayState = hudOverlayState.resetForZenMode()
        dismissSharedMedia()
        cockpit.closeTool()
        dismissPick()
        focusController?.textInputFocused = false
    }

    func retryAttachment(
        renderingStore: RenderingSettingsStore,
        teleportStore: TeleportStore,
        lifecycleStore: SessionLifecycleStore,
        commerceStore: CommerceInventoryStore,
        aoStore: ClientAoStore,
        aoAdapter: ClientAoSessionAdapter
    ) {
        lifecycleState.resetForRetry()
        initErrorMessage = nil
        attachIfNeeded(
            renderingStore: renderingStore,
            teleportStore: teleportStore,
            lifecycleStore: lifecycleStore,
            commerceStore: commerceStore,
            aoStore: aoStore,
            aoAdapter: aoAdapter
        )
    }

    func attachIfNeeded(
        renderingStore: RenderingSettingsStore,
        teleportStore: TeleportStore,
        lifecycleStore: SessionLifecycleStore,
        commerceStore: CommerceInventoryStore,
        aoStore: ClientAoStore,
        aoAdapter: ClientAoSessionAdapter
    ) {
        if boundRenderingStore === renderingStore && lifecycleState.isResolved {
            boundTeleportStore = teleportStore
            boundLifecycleStore = lifecycleStore
            boundCommerceStore = commerceStore
            engine?.textureFetchSource = commerceStore.effectiveTextureFetchSource
            engine?.meshSupply = renderingStore.waterPrimMeshSupply
            syncFromStore(
                renderingStore: renderingStore,
                teleportStore: teleportStore,
                lifecycleStore: lifecycleStore,
                commerceStore: commerceStore,
                aoStore: aoStore,
                aoAdapter: aoAdapter
            )
            return
        }
        detach()
        boundRenderingStore = renderingStore
        boundTeleportStore = teleportStore
        boundLifecycleStore = lifecycleStore
        boundCommerceStore = commerceStore

        let focus = WorldInputFocusController(input: renderingStore.worldInputController)
        focus.worldActive = true
        self.focusController = focus

        let capability = RenderBackendProbe.detectMetalCapability()
        let filamentAvailable = WorldRenderBackendResolver.supportsFilamentOnCurrentPlatform
        let filamentUnavailableReason: String? = filamentAvailable
            ? nil
            : "Filament.xcframework does not bundle visionOS slices; windowed mode is running on native Reduced Metal."
        let selection = WorldRenderBackendResolver.resolve(
            requested: renderingStore.renderBackend,
            capability: capability,
            filamentAvailable: filamentAvailable,
            unavailableReason: filamentUnavailableReason
        )

        let createdEngine: any WorldRenderEngine
        let resolvedStatus: RenderBackendStatus

        #if os(iOS) || os(macOS)
            if selection.backend == .metal {
                // Arm the interrupted-start marker before native engine
                // creation (mirror cycle 641, Android #856): a process
                // death inside Filament start leaves it set, and the next
                // launch auto-reverts to Reduced Metal instead of
                // retrying the same configuration. Cleared below once an
                // engine (Filament or the in-constructor fallback) has
                // started; if both fail, it stays armed on purpose.
                renderingStore.markRenderAttemptStarted()
                do {
                    let filamentEngine = try FilamentWorldRenderEngine(requireMetal3: true)
                    filamentEngine.onVideoFrameTick = { [weak self] engine, timestampNs in
                        self?.videoRecorder.captureFrameIfDue(engine: engine, frameTimestampNs: timestampNs)
                    }
                    createdEngine = filamentEngine
                    resolvedStatus = selection.status.withActiveEngine(.filamentMetal)
                } catch let filamentError {
                    // Automatic fallback to Reduced Metal (MetalWorldRenderEngine) with honest banner.
                    let fallbackStatus = RenderBackendProbe.buildInitFailureFallback(
                        requested: renderingStore.renderBackend,
                        capability: capability,
                        error: filamentError
                    ).withActiveEngine(.metalReduced)
                    do {
                        createdEngine = try MetalWorldRenderEngine(requestedBackend: .metalReduced)
                        resolvedStatus = fallbackStatus
                    } catch {
                        let reason = fallbackStatus.fallbackReason ?? error.localizedDescription
                        renderingStore.updateRenderBackendStatus(fallbackStatus)
                        self.engine = nil
                        self.initErrorMessage = reason
                        self.lifecycleState.markFailed(reason)
                        return
                    }
                }
            } else {
                do {
                    createdEngine = try MetalWorldRenderEngine(requestedBackend: selection.backend)
                    resolvedStatus = selection.status.withActiveEngine(.metalReduced)
                } catch {
                    let fallbackStatus = RenderBackendProbe.buildInitFailureFallback(
                        requested: renderingStore.renderBackend,
                        capability: capability,
                        error: error
                    ).withActiveEngine(.metalReduced)
                    let reason = fallbackStatus.fallbackReason ?? error.localizedDescription
                    renderingStore.updateRenderBackendStatus(fallbackStatus)
                    self.engine = nil
                    self.initErrorMessage = reason
                    self.lifecycleState.markFailed(reason)
                    return
                }
            }
        #else
            do {
                createdEngine = try MetalWorldRenderEngine(requestedBackend: selection.backend)
                resolvedStatus = selection.status.withActiveEngine(.metalReduced)
            } catch {
                let fallbackStatus = RenderBackendProbe.buildInitFailureFallback(
                    requested: renderingStore.renderBackend,
                    capability: capability,
                    error: error
                ).withActiveEngine(.metalReduced)
                let reason = fallbackStatus.fallbackReason ?? error.localizedDescription
                renderingStore.updateRenderBackendStatus(fallbackStatus)
                self.engine = nil
                self.initErrorMessage = reason
                self.lifecycleState.markFailed(reason)
                return
            }
        #endif

        createdEngine.avatarYaw = renderingStore.movementBodyYaw
        createdEngine.hoverHeight = renderingStore.quickPrefsHoverHeight
        createdEngine.isFlying = renderingStore.quickPrefsIsFlying
        createdEngine.textureFetchSource = commerceStore.effectiveTextureFetchSource
        createdEngine.meshSupply = renderingStore.waterPrimMeshSupply
        createdEngine.applyGraphicsSettings(renderingStore.graphicsRenderPreferences.snapshot())
        createdEngine.updateAvatarRenderOverrides(renderingStore.avatarRenderOverrides)
        createdEngine.updateAlwaysShowFriends(
            UserDefaults.standard.bool(
                forKey: AlwaysShowFriendsLabels.defaultsKey
            )
        )
        createdEngine.setHudSuppressedByRlva(
            RlvaUiGateDecision.decide(store: commerceStore.rlvaRestrictions).hudHidden
        )
        syncHudMouselookSuppression(engine: createdEngine)
        if let baseEngine = createdEngine as? BaseWorldRenderEngine {
            baseEngine.locomotionProvider = { [weak renderingStore] in
                renderingStore?.movementLocomotion ?? .neutral
            }
            baseEngine.onCoupledAvatarYawChanged = { [weak renderingStore] yaw in
                DispatchQueue.main.async {
                    renderingStore?.noteCameraCoupledAvatarYaw(yaw)
                }
            }
            baseEngine.onFpsSample = { [weak renderingStore] fps in
                DispatchQueue.main.async {
                    renderingStore?.feedAdaptiveFpsSample(fps)
                }
            }
            baseEngine.onSelfAvatarComplexityChanged = { [weak renderingStore] report, sceneVersion in
                DispatchQueue.main.async {
                    renderingStore?.updateSelfAvatarComplexity(report, sceneVersion: sceneVersion)
                }
            }
            baseEngine.onCameraAnnouncement = { announcement in
                DispatchQueue.main.async {
                    LinkpointAccessibilityAnnouncer.announcePolite(announcement)
                }
            }
        }

        self.engine = createdEngine
        self.initErrorMessage = nil
        self.lifecycleState.markReady()

        renderingStore.updateRenderBackendStatus(resolvedStatus)
        renderingStore.onMovementOrbitYaw = { [weak createdEngine] radians in
            createdEngine?.orbitByYaw(radians)
        }
        renderingStore.onFocusWorldPoint = { [weak createdEngine, weak self] target in
            guard let createdEngine else { return }
            createdEngine.focusOnWorldPoint(target)
            self?.cockpit.cameraModeLabel = createdEngine.cameraState.mode.label
        }
        renderingStore.startMovementDispatch()
        createdEngine.start()
        // Engine ready (Filament, or the Reduced Metal fallback after a
        // handled Filament failure): the attempt did not die, so the
        // interrupted-start marker must not trigger a recovery next
        // launch. Idempotent when no marker was armed (reduced-only
        // starts, non-iOS shells); mark/clear are synchronous on the
        // main actor, so no live attempt can be cleared by another
        // attach in between.
        renderingStore.clearRenderAttemptMarker()
        syncFromStore(
            renderingStore: renderingStore,
            teleportStore: teleportStore,
            lifecycleStore: lifecycleStore,
            commerceStore: commerceStore,
            aoStore: aoStore,
            aoAdapter: aoAdapter
        )
        startSceneSyncTimer()
    }

    func detach() {
        stopSceneSyncTimer()
        if isSnapshotPreviewPresented {
            isSnapshotPreviewPresented = false
        }
        focusController?.worldActive = false
        focusController?.overlayOpen = false
        focusController = nil

        if let renderingStore = boundRenderingStore {
            renderingStore.onMovementOrbitYaw = nil
            renderingStore.onFocusWorldPoint = nil
            renderingStore.stopMovementDispatch()
            renderingStore.markRendererComplexityInactive()
        }
        boundRenderingStore = nil
        boundTeleportStore = nil
        boundLifecycleStore = nil
        boundCommerceStore = nil

        engine?.tearDown()
        engine = nil
        initErrorMessage = nil
        lifecycleState.resetForRetry()
    }

    func handleScenePhase(_ phase: ScenePhase) {
        switch phase {
        case .active:
            engine?.resumeFromBackground()
            #if os(iOS) || os(macOS)
                videoRecorder.handleScenePhaseChanged(isActive: true)
            #endif
            startSceneSyncTimer()
        case .inactive, .background:
            stopSceneSyncTimer()
            #if os(iOS) || os(macOS)
                videoRecorder.handleScenePhaseChanged(isActive: false)
            #endif
            engine?.pauseForBackground()
            boundRenderingStore?.markRendererComplexityInactive()
        @unknown default:
            stopSceneSyncTimer()
            #if os(iOS) || os(macOS)
                videoRecorder.handleScenePhaseChanged(isActive: false)
            #endif
            engine?.pauseForBackground()
            boundRenderingStore?.markRendererComplexityInactive()
        }
    }

    func syncFromStore(
        renderingStore: RenderingSettingsStore,
        teleportStore: TeleportStore,
        lifecycleStore: SessionLifecycleStore,
        commerceStore: CommerceInventoryStore,
        aoStore: ClientAoStore,
        aoAdapter: ClientAoSessionAdapter
    ) {
        bottomEnd.isFlying = renderingStore.quickPrefsIsFlying
        bottomEnd.localHoverHeight = renderingStore.quickPrefsHoverHeight
        if let engine {
            engine.isFlying = renderingStore.quickPrefsIsFlying
            engine.hoverHeight = renderingStore.quickPrefsHoverHeight
            engine.disableCameraConstraints = renderingStore.disableCameraConstraints
            engine.nameTagSettings = renderingStore.nameTagSettings
            engine.skyConfig = renderingStore.resolvedWorldSkyConfig
            engine.applyGraphicsSettings(renderingStore.graphicsRenderPreferences.snapshot())
            engine.updateInspectionOverlays(
                highlightTransparent: renderingStore.highlightTransparentEnabled,
                beacons: renderingStore.beaconSettings
            )
            engine.updateAvatarRenderOverrides(renderingStore.avatarRenderOverrides)
            engine.updateAlwaysShowFriends(
                UserDefaults.standard.bool(
                    forKey: AlwaysShowFriendsLabels.defaultsKey
                )
            )
            engine.setHudSuppressedByRlva(
                RlvaUiGateDecision.decide(store: commerceStore.rlvaRestrictions).hudHidden
            )
            syncHudMouselookSuppression(engine: engine)
            engine.setRlvaCameraDistanceLimits(
                minMeters: commerceStore.rlvaRestrictions.minCameraDistanceMeters(),
                maxMeters: commerceStore.rlvaRestrictions.maxCameraDistanceMeters()
            )
            syncLiveScene(
                renderingStore: renderingStore,
                teleportStore: teleportStore,
                lifecycleStore: lifecycleStore
            )
            syncBottomEndHudState(
                from: engine,
                rlvaHudHidden: RlvaUiGateDecision
                    .decide(store: commerceStore.rlvaRestrictions).hudHidden
            )
            cockpit.cameraModeLabel = engine.cameraState.mode.label
            syncCameraDistanceFromEngine()
        }
        cockpit.isSeated = renderingStore.movementLocomotion.isSeated
        bottomEnd.isSeated =
            renderingStore.movementLocomotion.isSeated
        bottomEnd.isGroundSitting =
            renderingStore.movementLocomotion.isGroundSitting
        bottomEnd.isFalling =
            renderingStore.movementLocomotion.isFalling
        bottomEnd.isJumping =
            renderingStore.movementLocomotion.isJumping
        bottomEnd.isConnected = lifecycleStore.hasLiveSession
        bottomEnd.rlvaRunSitRestrictions =
            renderingStore.rlvaRunSitRestrictions
        cockpit.aoEnabled = aoStore.profile.enabled
        cockpit.aoSlotShortLabel = aoAdapter.runtime.detectedSlot.shortLabel
        cockpit.buildStudioAvailable = lifecycleStore.hasLiveSession
        cockpit.poserAvailable = true
        cockpit.poseStandAvailable = true
        cockpit.poseStandActive = aoAdapter.runtime.poseStandActive
        cockpit.outfitsAvailable = true
        cockpit.avatarHealthAvailable = true
        cockpit.animationExplorerAvailable = true
        cockpit.scriptDebugAvailable = true
        cockpit.visualLensAvailable = true
        cockpit.soundExplorerAvailable = true
        cockpit.mcpAgentAvailable = true
        cockpit.rlvaEnabled = commerceStore.rlvaRestrictions.enabled
        cockpit.rlvaRestrictionCount = WorldViewportActionCoordinator
            .rlvaAuditSnapshot(from: commerceStore.rlvaRestrictions)
            .totalRestrictionCount
        cockpit.rlvaCanSetEnvironment = commerceStore.rlvaRestrictions.canSetEnvironment()
        cockpit.highlightTransparentEnabled = renderingStore.highlightTransparentEnabled
        cockpit.hasActiveBeacon = renderingStore.hasActiveBeacon
        cockpit.hasActiveRenderFilterOverrides = renderingStore.hasActiveRenderFilterOverrides
        focusController?.overlayOpen = isBlockingOverlayOpen
    }

    func setSnapshotPreviewPresented(_ presented: Bool) {
        if isSnapshotPreviewPresented != presented {
            isSnapshotPreviewPresented = presented
        }
        let blocking = isBlockingOverlayOpen
        focusController?.overlayOpen = blocking
        if !presented {
            focusController?.textInputFocused = false
            if !blocking {
                focusController?.noteOverlayClosed()
            }
        }
    }

    func setAvatarHealthPresented(_ presented: Bool) {
        if isAvatarHealthPresented != presented {
            isAvatarHealthPresented = presented
        }
        let blocking = isBlockingOverlayOpen
        focusController?.overlayOpen = blocking
        if !presented && !blocking {
            focusController?.noteOverlayClosed()
        }
    }

    func syncLiveScene(
        renderingStore: RenderingSettingsStore,
        teleportStore: TeleportStore,
        lifecycleStore: SessionLifecycleStore
    ) {
        guard let engine else { return }
        syncHudMouselookSuppression(engine: engine)
        let heights = teleportStore.currentRegionTerrainHeights
        if lifecycleStore.hasLiveSession {
            switch renderingStore.fetchLiveSceneSnapshotResult(
                terrainHeights: heights,
                forceRefresh: !engine.hasLiveSceneSnapshot
            ) {
            case .updated(let snapshot):
                engine.syncLiveScene(snapshot)
            case .unchanged:
                break
            case .unavailable:
                let fallbackSnapshot = WorldLiveSceneSnapshot(
                    isConnected: true,
                    prims: [],
                    wornHuds: [],
                    terrainHeights: heights,
                    waterState: WorldWaterSurfaceState(settings: renderingStore.currentWaterFogSettings)
                )
                renderingStore.publishLiveSceneSnapshot(fallbackSnapshot)
                engine.syncLiveScene(fallbackSnapshot)
            }
        } else if engine.hasLiveSceneSnapshot {
            let disconnectedSnapshot = WorldLiveSceneSnapshot(
                isConnected: false,
                prims: [],
                wornHuds: [],
                terrainHeights: heights,
                waterState: WorldWaterSurfaceState(settings: renderingStore.currentWaterFogSettings)
            )
            renderingStore.publishLiveSceneSnapshot(disconnectedSnapshot)
            engine.syncLiveScene(disconnectedSnapshot)
        }
        let nextRlvaHudHidden = boundCommerceStore.map {
            RlvaUiGateDecision.decide(store: $0.rlvaRestrictions).hudHidden
        }
        syncBottomEndHudState(
            from: engine,
            rlvaHudHidden: nextRlvaHudHidden
        )
        syncCameraDistanceFromEngine()
        refreshHudHoverLabels()
        renderingStore.noteViewportTelemetry(
            cameraEye: engine.cameraPose.eye,
            diagnostics: engine.diagnosticsSnapshot,
            selectedLocalId: selectedPick?.localId
        )
        if renderingStore.showLodDebug {
            renderingStore.refreshLodDebugSnapshot()
        }
        syncGizmoState()
    }

    /// Mirror cycle 905: worn HUDs hide in touch
    /// mouselook unless show_huds_in_mouselook is
    /// on (Android PR #3003, s1747 policy/store).
    /// Re-evaluated on every store/live-scene sync
    /// so camera-mode and toggle changes apply
    /// without recreating the engine; RLVa stays
    /// its own independent suppression flag.
    func syncHudMouselookSuppression(
        engine: WorldRenderEngine
    ) {
        let suppressed =
            ShowHudsInMouselookPolicy
                .suppressedByMouselook(
                    isMouselook: engine.cameraState.mode
                        == .mouselook,
                    showHudsInMouselook: ShowHudsInMouselookStore
                        .load()
                )
        engine.setHudSuppressedByMouselook(suppressed)
        // Session 1749: feed the HUD chip menu's
        // hidden-notice/selection gate from the same
        // decision, equality-guarded so store syncs
        // do not invalidate the cluster every pass.
        if bottomEnd.mouselookHudHidden != suppressed {
            bottomEnd.mouselookHudHidden = suppressed
        }
    }

    func syncBottomEndHudState(
        from engine: WorldRenderEngine? = nil,
        rlvaHudHidden: Bool? = nil
    ) {
        let resolvedEngine = engine ?? self.engine
        guard let resolvedEngine else { return }
        let wornHuds = resolvedEngine.hudLayout.wornHuds
        let displayedHudId = resolvedEngine.hudLayout.displayedHudId
        let showAllHuds = resolvedEngine.hudLayout.showAllHuds
        let visibleHudIds = resolvedEngine.hudVisibilityState.visibleIds.map {
            Int64(bitPattern: $0)
        }
        let frontHudId = resolvedEngine.hudVisibilityState.frontHudId.map {
            Int64(bitPattern: $0)
        }
        let rlvaChanged = rlvaHudHidden.map { bottomEnd.rlvaHudHidden != $0 } ?? false
        guard bottomEnd.wornHuds != wornHuds
            || bottomEnd.displayedHudId != displayedHudId
            || bottomEnd.showAllHuds != showAllHuds
            || bottomEnd.visibleHudIds != visibleHudIds
            || bottomEnd.frontHudId != frontHudId
            || rlvaChanged
        else { return }
        var updated = bottomEnd
        updated.wornHuds = wornHuds
        updated.displayedHudId = displayedHudId
        updated.showAllHuds = showAllHuds
        updated.visibleHudIds = visibleHudIds
        updated.frontHudId = frontHudId
        if let rlvaHudHidden {
            updated.rlvaHudHidden = rlvaHudHidden
        }
        bottomEnd = updated
    }

    private func startSceneSyncTimer() {
        stopSceneSyncTimer()
        sceneSyncTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self,
                      let renderingStore = self.boundRenderingStore,
                      let teleportStore = self.boundTeleportStore,
                      let lifecycleStore = self.boundLifecycleStore
                else { return }
                self.syncLiveScene(
                    renderingStore: renderingStore,
                    teleportStore: teleportStore,
                    lifecycleStore: lifecycleStore
                )
            }
        }
    }

    private func stopSceneSyncTimer() {
        sceneSyncTimer?.invalidate()
        sceneSyncTimer = nil
    }

    func handlePick(_ pick: WorldPickResult?) {
        if let pick, !pick.isAvatar, !pick.isHudPrim {
            if buildSelection.multiSelectMode {
                buildSelection.toggleSelection(pick.localId)
            } else {
                buildSelection.selectSingle(pick.localId)
            }
        } else {
            buildSelection.clear()
            gizmoMode = .none
        }
        selectedPick = pick
        if let pick {
            hudOverlayState = hudOverlayState.openPick()
            cockpit.closeTool()
            if let commerceStore = boundCommerceStore, !pick.isAvatar, !pick.isHudPrim {
                let hasCachedLocal = commerceStore.objectPropertiesByLocalId[pick.localId] != nil
                let hasCachedSale = pick.fullId.flatMap { commerceStore.objectPropertiesById[$0] } != nil
                if !hasCachedLocal && !hasCachedSale {
                    if commerceStore.objectPropertiesCapabilityStatus == .available {
                        _ = commerceStore.requestObjectProperties(localId: pick.localId)
                    }
                    if let fullId = pick.fullId {
                        Task { @MainActor in
                            _ = await commerceStore.requestObjectProperties(objectId: fullId)
                        }
                    }
                }
            }
            if let fullId = pick.fullId,
               let commerceStore = boundCommerceStore {
                Task { @MainActor in
                    _ = await commerceStore.fetchObjectMedia(
                        objectId: fullId,
                        localId: pick.localId,
                        objectName: pick.label
                    )
                }
            }
        } else {
            hudOverlayState = hudOverlayState.dismissPick()
        }
        focusController?.overlayOpen = isBlockingOverlayOpen
        if let renderingStore = boundRenderingStore, let engine {
            renderingStore.noteViewportTelemetry(
                cameraEye: engine.cameraPose.eye,
                diagnostics: engine.diagnosticsSnapshot,
                selectedLocalId: pick?.localId
            )
            if renderingStore.showLodDebug {
                renderingStore.refreshLodDebugSnapshot()
            }
        }
    }

    func dismissPick() {
        buildSelection.clear()
        gizmoMode = .none
        selectedPick = nil
        hudOverlayState = hudOverlayState.dismissPick()
        let blocking = isBlockingOverlayOpen
        focusController?.overlayOpen = blocking
        if !blocking {
            focusController?.noteOverlayClosed()
        }
        if let renderingStore = boundRenderingStore, let engine {
            renderingStore.noteViewportTelemetry(
                cameraEye: engine.cameraPose.eye,
                diagnostics: engine.diagnosticsSnapshot,
                selectedLocalId: nil
            )
            if renderingStore.showLodDebug {
                renderingStore.refreshLodDebugSnapshot()
            }
        }
    }

    func currentTransform(for localId: Int64) -> BuildStudioObjectTransform {
        if let baseEngine = engine as? BaseWorldRenderEngine,
           let prim = baseEngine.primsByLocalId[localId] {
            return BuildStudioObjectTransform(
                position: prim.position,
                rotation: prim.rotation,
                scale: prim.scale
            )
        }
        if let pick = selectedPick, pick.localId == localId {
            return BuildStudioObjectTransform(position: pick.worldPosition)
        }
        return BuildStudioObjectTransform()
    }

    func linkedParts(for localId: Int64) -> [WorldLinksetPart] {
        guard localId > 0,
              let baseEngine = engine as? BaseWorldRenderEngine
        else {
            return []
        }
        var nodesByLocalId: [Int64: WorldLinksetPrimNode] = [:]
        nodesByLocalId.reserveCapacity(baseEngine.primsByLocalId.count)
        for (primId, prim) in baseEngine.primsByLocalId {
            nodesByLocalId[primId] = WorldLinksetPrimNode(
                localId: prim.localId,
                parentId: prim.parentId,
                name: prim.name,
                isAvatar: prim.isAvatar
            )
        }
        return WorldBuildSelectionState.resolveLinksetParts(
            for: localId,
            in: nodesByLocalId
        )
    }

    var activeLinkedParts: [WorldLinksetPart] {
        guard let localId = buildSelection.primaryLocalId ?? selectedPick?.localId,
              localId > 0,
              !(selectedPick?.isAvatar ?? false),
              !(selectedPick?.isHudPrim ?? false)
        else {
            return []
        }
        return linkedParts(for: localId)
    }

    @discardableResult
    func selectLinkedPart(localId: Int64) -> WorldPickResult? {
        guard localId > 0,
              let baseEngine = engine as? BaseWorldRenderEngine,
              let prim = baseEngine.primsByLocalId[localId],
              !prim.isAvatar
        else {
            return nil
        }

        let trimmedName = prim.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let label = trimmedName.isEmpty ? "Prim \(prim.localId)" : trimmedName
        let distance = simd_distance(baseEngine.cameraPose.eye, prim.position)
        let pick = WorldPickResult(
            localId: prim.localId,
            fullId: prim.fullId,
            label: label,
            isHudPrim: false,
            isAvatar: false,
            isScripted: prim.isScripted,
            isAnimesh: prim.isAnimesh,
            hoverText: prim.hoverText,
            face: -1,
            uv: .zero,
            st: .zero,
            worldPosition: prim.position,
            distanceMeters: distance,
            clickAction: prim.clickAction
        )

        buildSelection.editLinked = true
        buildSelection.selectSingle(prim.localId)
        selectedPick = pick

        if let commerceStore = boundCommerceStore {
            let hasCachedLocal = commerceStore.objectPropertiesByLocalId[pick.localId] != nil
            let hasCachedSale = pick.fullId.flatMap { commerceStore.objectPropertiesById[$0] } != nil
            if !hasCachedLocal && !hasCachedSale {
                if commerceStore.objectPropertiesCapabilityStatus == .available {
                    _ = commerceStore.requestObjectProperties(localId: pick.localId)
                }
                if let fullId = pick.fullId {
                    Task { @MainActor in
                        _ = await commerceStore.requestObjectProperties(objectId: fullId)
                    }
                }
            }
            if let fullId = pick.fullId {
                Task { @MainActor in
                    _ = await commerceStore.fetchObjectMedia(
                        objectId: fullId,
                        localId: pick.localId,
                        objectName: pick.label
                    )
                }
            }
        }

        if let renderingStore = boundRenderingStore {
            renderingStore.noteViewportTelemetry(
                cameraEye: baseEngine.cameraPose.eye,
                diagnostics: baseEngine.diagnosticsSnapshot,
                selectedLocalId: pick.localId
            )
            if renderingStore.showLodDebug {
                renderingStore.refreshLodDebugSnapshot()
            }
        }

        syncGizmoState()
        return pick
    }

    @discardableResult
    func stepLinkedPart(delta: Int) -> WorldPickResult? {
        guard let currentLocalId = buildSelection.primaryLocalId ?? selectedPick?.localId,
              currentLocalId > 0
        else {
            return nil
        }
        let parts = linkedParts(for: currentLocalId)
        guard let nextPart = WorldBuildSelectionState.stepLinkedPart(
            in: parts,
            currentLocalId: currentLocalId,
            delta: delta
        ) else {
            return nil
        }
        return selectLinkedPart(localId: nextPart.localId)
    }

    func alignItemsForSelection() -> [WorldGizmoAlignItem] {
        let selectedIds = buildSelection.selectedLocalIds
        guard selectedIds.count >= 2 else { return [] }
        guard let baseEngine = engine as? BaseWorldRenderEngine else {
            return selectedIds.map { localId in
                let transform = currentTransform(for: localId)
                return WorldGizmoAlignItem(
                    localId: localId,
                    position: transform.position,
                    rotation: transform.quaternion,
                    scale: transform.scale
                )
            }
        }
        let primsById = baseEngine.primsByLocalId
        if buildSelection.editLinked {
            return selectedIds.compactMap { localId in
                guard let prim = primsById[localId], prim.attachmentPoint == 0 else { return nil }
                return WorldGizmoAlignItem(
                    localId: prim.localId,
                    position: prim.position,
                    rotation: prim.rotation,
                    scale: prim.scale
                )
            }
        }
        var seenRoots = Set<Int64>()
        var items: [WorldGizmoAlignItem] = []
        let allPrims = Array(primsById.values)
        for localId in selectedIds {
            guard let prim = primsById[localId], prim.attachmentPoint == 0 else { continue }
            let rootId: Int64 = (prim.parentId > 0 && primsById[prim.parentId] != nil)
                ? prim.parentId
                : prim.localId
            guard seenRoots.insert(rootId).inserted,
                  let rootPrim = primsById[rootId] else { continue }
            let members = allPrims.filter { $0.localId == rootId || $0.parentId == rootId }
            var bounds = WorldGizmoAlignItem.worldBounds(
                position: rootPrim.position,
                rotation: rootPrim.rotation,
                scale: rootPrim.scale
            )
            for member in members where member.localId != rootId {
                bounds = bounds.union(
                    WorldGizmoAlignItem.worldBounds(
                        position: member.position,
                        rotation: member.rotation,
                        scale: member.scale
                    )
                )
            }
            items.append(
                WorldGizmoAlignItem(
                    localId: rootPrim.localId,
                    position: rootPrim.position,
                    rotation: rootPrim.rotation,
                    scale: rootPrim.scale,
                    bounds: bounds
                )
            )
        }
        return items
    }

    @discardableResult
    func performAlign(
        axis: WorldGizmoAxis,
        operation: WorldGizmoAlignOperation
    ) -> (status: BuildStudioStatus, updatedPrimaryTransform: BuildStudioObjectTransform?) {
        guard buildSelection.canAlign else {
            let status = BuildStudioStatus(message: "Select two or more objects to align.", isError: true)
            showTransientStatusMessage(status.message, isError: true)
            return (status, nil)
        }
        let items = alignItemsForSelection()
        guard items.count >= 2 else {
            let status = BuildStudioStatus(message: "Select two or more in-world objects to align.", isError: true)
            showTransientStatusMessage(status.message, isError: true)
            return (status, nil)
        }
        let alignedPositions = WorldGizmoMath.computeAlignedPositions(
            items: items,
            axis: axis,
            operation: operation,
            coordinateSpace: .region
        )
        guard !alignedPositions.isEmpty else {
            let status = BuildStudioStatus(message: "Could not compute alignment bounds.", isError: true)
            showTransientStatusMessage(status.message, isError: true)
            return (status, nil)
        }

        var previousTransforms: [Int64: BuildStudioObjectTransform] = [:]
        var updates: [(localId: Int64, transform: BuildStudioObjectTransform)] = []
        for item in items {
            let prev = BuildStudioObjectTransform(
                position: item.position,
                rotation: item.rotation,
                scale: item.scale,
                coordinateSpace: .region
            )
            previousTransforms[item.localId] = prev
            guard let nextPos = alignedPositions[item.localId] else { continue }
            let nextTransform = BuildStudioObjectTransform(
                position: nextPos,
                rotation: item.rotation,
                scale: item.scale,
                coordinateSpace: .region
            )
            updates.append((localId: item.localId, transform: nextTransform))
            engine?.applyOptimisticPrimTransform(localId: item.localId, transform: nextTransform)
        }

        let commitResult = boundCommerceStore?.updateObjectPositions(
            updates,
            editLinked: buildSelection.editLinked
        ) ?? (allAccepted: false, rejectedLocalIds: updates.map(\.localId))

        if !commitResult.allAccepted {
            for rejectedId in commitResult.rejectedLocalIds {
                if let prev = previousTransforms[rejectedId] {
                    engine?.applyOptimisticPrimTransform(localId: rejectedId, transform: prev)
                }
            }
            syncGizmoState()
            let status = BuildStudioStatus(
                message: "Alignment rejected by simulator — reverted.",
                isError: true
            )
            showTransientStatusMessage(status.message, isError: true)
            return (status, nil)
        }

        syncGizmoState()
        let primaryId = buildSelection.primaryLocalId ?? items.first?.localId
        let updatedPrimary = primaryId.flatMap { id in
            updates.first(where: { $0.localId == id })?.transform
        }
        let status = BuildStudioStatus(
            message: "Aligned \(updates.count) objects (\(axis.rawValue.uppercased()) \(operation.label)).",
            isError: false
        )
        showTransientStatusMessage(status.message, isError: false)
        return (status, updatedPrimary)
    }

    func currentFeatures(for localId: Int64) -> BuildStudioFeaturesDraft {
        guard let baseEngine = engine as? BaseWorldRenderEngine,
              let prim = baseEngine.primsByLocalId[localId] else {
            return BuildStudioFeaturesDraft()
        }
        return BuildStudioFeaturesDraft(
            animatedMesh: prim.isAnimesh,
            flexibleEnabled: prim.flexibleParams != nil,
            flexible: prim.flexibleParams ?? .default,
            lightEnabled: prim.lightParams != nil,
            light: prim.lightParams ?? .buildFloaterDefaults,
            lightImage: prim.lightImageParams ?? .default,
            reflectionProbeEnabled: prim.reflectionProbeParams != nil,
            reflectionProbe: prim.reflectionProbeParams ?? ReflectionProbeParams(),
            physics: prim.physicsProperties ?? BuildStudioPhysicsProperties(),
            physicalMaterial: BuildStudioPhysicalMaterial(wireValue: prim.physicalMaterial)
        )
    }

    func syncGizmoState() {
        guard let engine else { return }
        if engine.gizmoState.activeAxis != nil {
            return
        }
        guard let targetId = buildSelection.primaryLocalId ?? selectedPick?.localId,
              targetId > 0,
              !(selectedPick?.isAvatar ?? false),
              !(selectedPick?.isHudPrim ?? false) else {
            if engine.gizmoState.mode != .none || engine.gizmoState.targetLocalId != nil {
                engine.gizmoState = WorldGizmoState()
            }
            return
        }
        if gizmoMode == .align && !buildSelection.canAlign {
            gizmoMode = .none
            return
        }
        let transform = currentTransform(for: targetId)
        let refRotation: simd_quatf?
        if gizmoSnap.rulerMode == .reference,
           let refId = gizmoSnap.referenceLocalId,
           refId > 0,
           let baseEngine = engine as? BaseWorldRenderEngine,
           let refPrim = baseEngine.primsByLocalId[refId] {
            refRotation = refPrim.rotation
        } else {
            refRotation = nil
        }
        let alignBounds: WorldGizmoBounds?
        if gizmoMode == .align && buildSelection.canAlign {
            alignBounds = WorldGizmoMath.computeSelectionBounds(items: alignItemsForSelection())
        } else {
            alignBounds = nil
        }
        let nextGizmoState = WorldGizmoState(
            mode: gizmoMode,
            targetLocalId: targetId,
            selectedLocalIds: buildSelection.selectedLocalIds.isEmpty ? [targetId] : buildSelection.selectedLocalIds,
            editLinked: buildSelection.editLinked,
            anchorPosition: transform.position,
            anchorRotation: transform.quaternion,
            anchorScale: transform.scale,
            referenceRotation: refRotation,
            selectionBounds: alignBounds,
            activeAxis: nil,
            activeAlignHandle: nil,
            snap: gizmoSnap
        )
        if engine.gizmoState != nextGizmoState {
            engine.gizmoState = nextGizmoState
        }
    }

    func handleGizmoTransformChanged(
        localId: Int64,
        transform: BuildStudioObjectTransform,
        isFinal: Bool
    ) {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        if gizmoThrottle.baselineTransform == nil {
            gizmoThrottle.beginDrag(initialTransform: currentTransform(for: localId))
        }
        guard gizmoThrottle.shouldDispatch(nowMs: nowMs, force: isFinal) else {
            return
        }
        let accepted = boundCommerceStore?.updateObjectTransform(
            localId: localId,
            transform: transform,
            isLinkedChild: buildSelection.editLinked
        ) ?? false
        let resolved = gizmoThrottle.resolveCommit(candidate: transform, accepted: accepted)
        if !accepted {
            engine?.applyOptimisticPrimTransform(localId: localId, transform: resolved)
            buildStatusMessage = "Transform rejected by simulator — reverted."
        } else {
            buildStatusMessage = nil
        }
        if isFinal {
            gizmoThrottle.endDrag()
            syncGizmoState()
        }
    }
}

// MARK: - Shared World Viewport Host View

/// Shared 3D world viewport host mounted in `DockedSessionHost`,
/// `ConnectedView`, and `AppContentDispatcherView`, keyed by
/// `renderingSettingsStore.renderBackend` so switching backends cleanly tears down and
/// recreates the engine.
struct WorldViewportHostView: View {
    @Environment(VoiceStore.self) private var voiceStore
    @Environment(RenderingSettingsStore.self) private var renderingSettingsStore
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(CameraDirectorStore.self) private var cameraDirectorStore
    @Environment(ClientAoStore.self) private var clientAoStore
    @Environment(ClientAoSessionAdapter.self) private var clientAoAdapter
    @Environment(McpBridgeCoordinator.self) private var mcpCoordinator: McpBridgeCoordinator?
    @Environment(NavigationCoordinator.self) private var navigation: NavigationCoordinator?
    @Environment(ShellCommandRouter.self) private var shellCommandRouter
    @Environment(ParcelAudioPlayerController.self) private var parcelAudioPlayer
    @Environment(ParcelMediaFilterStore.self) private var parcelMediaFilterStore
    @Environment(SharedMediaStore.self) private var sharedMediaStore
    @Environment(ViewerUriRouter.self) private var viewerUriRouter
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.locale) private var locale
    @Environment(\.privacyShieldActive)
    private var privacyShieldActive
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.openWorldAreaSearch) private var openWorldAreaSearch
    @Environment(\.onWorldZenModeChanged) private var onWorldZenModeChanged
    #if os(visionOS)
        @Environment(\.openImmersiveSpace) private var openImmersiveSpace
        @Environment(\.dismissImmersiveSpace) private var dismissImmersiveSpace
        @State private var isImmersiveSpaceOpen = false
        @State private var isTogglingImmersiveSpace = false
    #endif

    @State private var controller = WorldViewportHostController()
    @AccessibilityFocusState private var focusedCockpitTriggerId: String?
    @State private var showingGesturesSheet = false
    @State private var showingMiniMapSheet = false
    @State private var showingCameraSheet = false
    @State private var showingRlvaAuditSheet = false
    @State private var showingDiagnosticsSheet = false
    @State private var inspectedObject: TextModeObject?
    @State private var inspectedObjectFocus: ObjectInteractionSheetFocus = .overview
    @State private var buySheetTarget: WorldPickBuyTarget?
    @State private var buySheetTaskItems: [ShoppingTaskItem]?
    @State private var buySpendGuardrailConfig = LindenSpendGuardrailConfig()
    @State private var showingBuySpendGuardrails = false
    @State private var pendingDeletePick: WorldPickResult?
    @State private var activeParcelVideo: ParcelVideoTarget?
    @State private var isParcelVideoMuted = false
    @State private var lastFreezeTrackedRegionName: String?
    @State private var pendingParcelMediaLaunch: PendingWorldParcelMediaLaunch?
    @State private var paymentTarget: PaymentTarget?
    @State private var pendingAvatarMuteAction: SocialDestructiveAction?
    @State private var showingGraphicsSettingsSheet = false
    @State private var showingAreaSearchSheet = false
    @State private var showingPoserSheet = false
    @State private var showingPoseStandSheet = false
    @State private var showingOutfitLookbookSheet = false
    @State private var showingAvatarHealthSheet = false
    @State private var showingSoundExplorerSheet = false
    @State private var showingMcpControlCenterSheet = false
    @State private var buildStudioTarget: BuildStudioTarget?
    /// s1825: wizard closures cached per sheet
    /// presentation -- the rez supplier carries cancel
    /// state, so rebuilding per body render would orphan
    /// a running rez from its cancel verb.
    @State private var studioPlanWizardClosures:
        RezStudioPlanWizardClosures?
    @State private var showingGridOptionsPopover = false
    @State private var suppressInterfaceUIForSnapshot = false
    @State private var suppressWornHudsForSnapshot = false
    @State private var suppressNameTagsForSnapshot = false
    @State private var worldControlsOverlayDismissed = false
    @State private var worldControlsOverlayCompleted = false
    @State private var worldDropTargeted = false
    @AppStorage(AlwaysShowFriendsLabels.defaultsKey)
    private var alwaysShowFriends =
        AlwaysShowFriendsLabels.defaultEnabled
    @AppStorage(HudOverlayLayoutPolicy.scaleKey) private var hudGlobalScale: Double = HudOverlayLayoutSettings.defaultGlobalScale
    @AppStorage(HudOverlayLayoutPolicy.horizontalPaddingKey) private var hudPaddingHorizontal: Double = HudOverlayLayoutSettings.defaultPadding
    @AppStorage(HudOverlayLayoutPolicy.topPaddingKey) private var hudPaddingTop: Double = HudOverlayLayoutSettings.defaultPadding
    @AppStorage(HudOverlayLayoutPolicy.bottomPaddingKey) private var hudPaddingBottom: Double = HudOverlayLayoutSettings.defaultPadding
    @AppStorage(GyroCameraPreferences.enabledKey) private var handheldGyroEnabled: Bool = false
    @AppStorage(GyroCameraPreferences.sensitivityKey) private var handheldGyroSensitivity: Double = GyroCameraPolicy.defaultSensitivity
    @AppStorage(PictureInPictureWorldToolsPolicy.settingKey) private var pipEnabled: Bool = PictureInPictureWorldToolsPolicy.defaultEnabled
    @State private var pipSession = PictureInPicturePolicy.Session()
    @State private var pipAnnouncementTracker = PictureInPictureAnnouncementTracker()
    @State private var pipForegroundTracker = PictureInPicturePolicy.ForegroundTracker(initialVisibleCount: 1)
    #if os(iOS)
        @State private var gyroController = GyroCameraController()
    #endif
    @AppStorage(RenderStatsHudPolicy.defaultsKey)
    private var showRenderStats: Bool = RenderStatsHudPolicy.defaultShowRenderStats
    @AppStorage(RenderStatsHudPolicy.performanceMonitorDefaultsKey)
    private var performanceMonitorEnabled: Bool = RenderStatsHudPolicy.defaultPerformanceMonitorEnabled
    @AppStorage(WorldHudLayoutState.userHudHiddenDefaultsKey)
    private var hideWornHudsLive: Bool = false
    @AppStorage(HudClusterVisibilityPolicy.topEssentialsBarKey)
    private var hudShowTopEssentialsBar: Bool = true
    @AppStorage(HudClusterVisibilityPolicy.movementPadKey)
    private var hudShowMovementPad: Bool = true
    @AppStorage(HudClusterVisibilityPolicy.actionClusterKey)
    private var hudShowActionCluster: Bool = true
    @AppStorage(HudClusterVisibilityPolicy.bottomChatBarKey)
    private var hudShowBottomChatBar: Bool = true
    @AppStorage(HudClusterVisibilityPolicy.miniMapKey)
    private var hudShowMiniMap: Bool = false
    @AppStorage(HudClusterVisibilityPolicy.lagMeterKey)
    private var hudShowLagMeter: Bool = false
    @State private var statsHudExpanded = false
    @State private var hudLoupeActive = false
    @State private var hudLoupeReticlePoint: CGPoint = .zero
    @State private var hudLoupeSnapshot: HudLoupeSnapshotImage?
    @State private var hudLoupePinOnRelease = false
    @State private var hudLoupeModeEnabled = false
    @State private var hudRecordMacroModeEnabled = false
    @State private var hudMacroStripExpanded = false
    @State private var savedHudMacros: [HudTapMacro] = []
    @State private var pendingMacroCapture: (capture: HudTapMacroCaptureInput, hudLabel: String, suggestedLabel: String)?
    @State private var hudLoupeCaptureTask: Task<Void, Never>?
    #if canImport(UIKit)
        @State private var showingSnapshotPreviewSheet = false
        @State private var capturedSnapshotImage: UIImage?
        @State private var hideHudBeforeSnapshotCapture = false
        @State private var hideInterfaceBeforeSnapshotCapture = false
        @State private var viewportCaptureAnchor = SnapshotViewportCaptureBox()
        @State private var visualLensTarget: VisualLensSessionTarget?
        @State private var visualLensFrozenFrame: UIImage?
        @State private var visualLensCropRect: NormalizedCropRect = .defaultRect
        @State private var visualLensCropVisible = false
        @State private var visualLensSheetVisible = false
        @State private var visualLensScanState: VisualLensScanState = .loading(sourceKind: .viewportCrop)
        @State private var visualLensFallbackBannerKey: L10nKey?
        @State private var visualLensCanSwitchToPrimTexture = false
        @State private var visualLensStatusNotice: VisualLensStatusNotice?
        @State private var visualLensScanTask: Task<Void, Never>?
    #elseif canImport(AppKit)
        @State private var showingSnapshotPreviewSheet = false
        @State private var capturedSnapshotImage: NSImage?
        @State private var hideHudBeforeSnapshotCapture = false
        @State private var hideInterfaceBeforeSnapshotCapture = false
        @State private var viewportCaptureAnchor = SnapshotViewportCaptureBox()
    #endif

    private var isSnapshotPreviewPresented: Bool {
        #if canImport(UIKit) || canImport(AppKit)
            showingSnapshotPreviewSheet
        #else
            false
        #endif
    }

    var onOpenGraphicsSettings: (() -> Void)?
    var onOpenVoiceControls: (() -> Void)?
    var cockpitDocked: Bool = false
    var reopenPane: SplitCockpitHeaderPolicy.Pane?
    var onReopenSplitPane: ((SplitCockpitHeaderPolicy.Pane) -> Void)?
    var onOpenAreaSearch: (() -> Void)?
    var onZenModeChanged: ((Bool) -> Void)?
    var showChatBar: Bool = true
    var bottomClearance: CGFloat?

    private var hudVisibilitySettings: HudClusterVisibilitySettings {
        HudClusterVisibilitySettings(
            showTopEssentialsBar: hudShowTopEssentialsBar,
            showMovementPad: hudShowMovementPad,
            showActionCluster: hudShowActionCluster,
            showBottomChatBar: hudShowBottomChatBar,
            showMiniMap: hudShowMiniMap,
            performanceMonitorEnabled: performanceMonitorEnabled,
            showRenderStats: showRenderStats,
            showLagMeter: hudShowLagMeter
        )
    }

    /// Live HUD cluster gate (Android 2679861b, policy
    /// c853): QuickPrefs visibility flags + zen + pick.
    private var hudGatePlan: HudCockpitGatePlan {
        HudCockpitGatePolicy.plan(
            settings: hudVisibilitySettings,
            zenActive: controller.cockpit.zenMode,
            pickActive: controller.selectedPick != nil
        )
    }

    private var isChatBarVisible: Bool {
        showChatBar && hudGatePlan.showBottomChatBar
            && !suppressInterfaceUIForSnapshot
    }

    private var shouldShowWorldControlsOverlay: Bool {
        WorldControlsOverlayPolicy.shouldShowOverlay(
            hasCompletedOverlay: worldControlsOverlayCompleted,
            zenMode: controller.cockpit.zenMode,
            suppressHudForSnapshotCapture: suppressInterfaceUIForSnapshot,
            isDismissedForSession: worldControlsOverlayDismissed
        )
    }

    private var effectiveBottomClearance: CGFloat {
        if let bottomClearance {
            return bottomClearance
        }
        return isChatBarVisible
            ? WorldDrawerGeometry.bottomClearanceWithChatBar
            : WorldDrawerGeometry.bottomClearanceWithoutChatBar
    }

    private var hudOverlayLayoutSettings: HudOverlayLayoutSettings {
        HudOverlayLayoutSettings(
            globalScale: hudGlobalScale,
            horizontalPadding: hudPaddingHorizontal,
            topPadding: hudPaddingTop,
            bottomPadding: hudPaddingBottom
        ).normalized
    }

    private var hudExtraInsets: HudCockpitInsets {
        HudOverlayLayoutPolicy.cockpitInsets(
            settings: hudOverlayLayoutSettings,
            safeAreaLeading: 0,
            safeAreaTrailing: 0,
            safeAreaTop: 0,
            safeAreaBottom: 0
        )
    }

    private var pipDeviceSupported: Bool {
        #if canImport(AVKit)
            AVPictureInPictureController.isPictureInPictureSupported()
        #else
            false
        #endif
    }

    private var isPipEligible: Bool {
        let connectionState: PictureInPicturePolicy.ConnectionState = lifecycleStore.hasLiveSession
            ? .connected
            : .disconnected
        return PictureInPicturePolicy.isEligible(
            connectionState: connectionState,
            activeTab: .world,
            settingEnabled: pipEnabled,
            deviceSupported: pipDeviceSupported,
            hasSampleBufferSource: false
        )
    }

    private var pipChromePlan: PictureInPicturePolicy.ChromePlan {
        PictureInPicturePolicy.chromePlan(isInPictureInPicture: pipSession.isInPictureInPicture)
    }

    private var shouldShowGyroRecenterChip: Bool {
        #if os(iOS)
            GyroCameraPolicy.shouldShowRecenter(
                enabled: handheldGyroEnabled,
                stereoEnabled: false,
                hasSensor: gyroController.hasSensor,
                phototoolsGyroActive: false
            )
        #else
            false
        #endif
    }

    private func syncGyroTracking(sceneActive: Bool) {
        #if os(iOS)
            gyroController.setSensitivity(GyroCameraPolicy.validatedSensitivity(handheldGyroSensitivity))
            gyroController.onGyroDelta = { deltaYaw, deltaPitch in
                controller.engine?.handleWorldDrag(
                    deltaX: Float(deltaYaw * 160),
                    deltaY: Float(deltaPitch * 160)
                )
            }
            gyroController.syncTracking(
                isActive: controller.lifecycleState.isResolved,
                enabled: handheldGyroEnabled,
                stereoEnabled: false,
                sceneActive: sceneActive
            )
        #else
            _ = sceneActive
        #endif
    }

    /// Polite VoiceOver announcement for a PiP transition
    /// (mirror cycle 816): initial observation silent, each
    /// later flip announced once, labels resolved in the
    /// in-app locale at transition time.
    private func announcePictureInPictureTransition() {
        if let announcement = pipAnnouncementTracker.observe(
            isInPictureInPicture: pipSession.isInPictureInPicture,
            labels: .localized(in: locale)
        ) {
            LinkpointAccessibilityAnnouncer.announcePolite(announcement)
        }
    }

    private func syncPictureInPictureEligibility() {
        if pipSession.eligibilityChanged(eligible: isPipEligible) == .stopPictureInPicture {
            _ = pipSession.didStop()
            _ = pipForegroundTracker.setPictureInPicture(false)
            announcePictureInPictureTransition()
        }
    }

    var body: some View {
        hostSheets
    }

    private var hostLifecycle: some View {
        hostLifecycleStage4
    }

    private var hostLifecycleStage1: some View {
        ZStack {
            // 1. Live MetalKit 3D viewport + shared transparent HUD overlay + accessible WorldSurfaceView
            viewportLayer

            // 1a. Non-interactive RLVa @setsphere vision-sphere overlay above the 3D world
            // and strictly below HUD, safe-area controls, and emergency RLVa escape sheets.
            rlvaVisionSphereOverlay

            // 1b. Projected HUD llSetText hover labels inside safe-area bounds
            if !suppressNameTagsForSnapshot && !controller.hudHoverLabels.isEmpty {
                hudHoverLabelsLayer
            }

            // 2. HUD overlays inside safe-area bounds (temporarily hidden when Interface / UI capture is off or in PiP)
            if !suppressInterfaceUIForSnapshot && pipChromePlan.showHudOverlays {
                hudOverlayLayer
            }
        }
        .background {
            GeometryReader { proxy in
                Color.clear
                    .onAppear {
                        controller.updateViewportGeometry(
                            size: proxy.size,
                            safeArea: proxy.safeAreaInsets
                        )
                    }
                    .onChange(of: proxy.size) { _, newSize in
                        controller.updateViewportGeometry(
                            size: newSize,
                            safeArea: proxy.safeAreaInsets
                        )
                    }
            }
        }
        .accessibilityIdentifier("world_viewport_host")
        .cockpitWorldDropHost(
            isTargeted: $worldDropTargeted
        ) { payloads in
            handleWorldDrop(payloads)
        }
        .cockpitPencilHoverHost()
        .cockpitPencilPrimaryHost {
            openSelectedPickInspect()
        }
        .onAppear {
            controller.attachIfNeeded(
                renderingStore: renderingSettingsStore,
                teleportStore: teleportStore,
                lifecycleStore: lifecycleStore,
                commerceStore: commerceInventoryStore,
                aoStore: clientAoStore,
                aoAdapter: clientAoAdapter
            )
            savedHudMacros = HudTapMacroStore.load()
            controller.bottomEnd.hudMacroCount = savedHudMacros.count
            HudTapMacroRuntimeRegistry.shared.triggerHandler = { macroId, macroLabel in
                triggerHudMacro(id: macroId, label: macroLabel)
            }
            // Mirror cycle 939: bubble host feed. The
            // store emits each new live local-chat row
            // once (mute-filtered, watermarked); map it
            // to an utterance on the current engine.
            // Mirror cycle 941: ownerId provenance
            // rides the row into the utterance, so
            // the c939 object-owner mute purge fires
            // once base ChatEntry surfaces the wire
            // OwnerID (still owed base-side; rows
            // arrive nil until then, never faked).
            // Object IM rows anchor as objects,
            // local rows as avatars.
            socialChatStore.onLiveLocalChatEntry = {
                [weak controller] entry in
                guard let speakerId = entry.fromId else {
                    return
                }
                controller?.engine?.recordOverheadChat(
                    OverheadChatUtterance(
                        id: entry.id,
                        speakerId: speakerId,
                        speakerName: entry.fromName,
                        ownerId: entry.ownerId,
                        isObject: entry.kind == .objectIm,
                        text: entry.text,
                        chatType: entry.chatType,
                        timestampMs: entry.timestampMs
                    )
                )
            }
            socialChatStore.onMuteFiltersReapplied = {
                [weak controller, weak socialChatStore] in
                guard let socialChatStore else { return }
                controller?.engine?.purgeMutedOverheadChat {
                    speakerId, speakerName, ownerId in
                    if socialChatStore.isResidentMuted(
                        speakerId, name: speakerName
                    ) {
                        return true
                    }
                    if socialChatStore.muteEntry(
                        id: speakerId, type: .object
                    ) != nil
                        || socialChatStore.muteEntry(
                            id: speakerId,
                            type: .resident
                        ) != nil {
                        return true
                    }
                    guard let ownerId else { return false }
                    return socialChatStore.isResidentMuted(
                        ownerId
                    )
                        || socialChatStore.muteEntry(
                            id: ownerId,
                            type: .resident
                        ) != nil
                }
            }
            syncEepConnectionState()
            renderingSettingsStore.bindViewportPhotoToolActions(
                onOpenEepStudio: {
                    syncEepConnectionState()
                    controller.cockpit.zenMode = false
                    if controller.cockpit.canOpenEepEditor {
                        controller.selectedPick = nil
                        controller.cockpit.activeTool = .eepEditor
                    }
                },
                onCaptureSnapshot: {
                    handleToolsMenuItem(.photo)
                },
                onOpenVisualLens: {
                    handleToolsMenuItem(.visualLens)
                }
            )
            renderingSettingsStore.worldInputController.onAction = { action in
                switch action {
                case .toggleHud:
                    controller.cockpit.zenMode.toggle()
                    if controller.cockpit.zenMode {
                        controller.resetOverlaysForZenMode()
                    }
                case .toggleHighlightTransparent:
                    renderingSettingsStore.toggleHighlightTransparent()
                case .toggleBeacons:
                    if controller.cockpit.activeTool == .beacons {
                        controller.cockpit.closeTool()
                    } else {
                        controller.cockpit.zenMode = false
                        controller.selectedPick = nil
                        controller.cockpit.activeTool = .beacons
                    }
                default:
                    break
                }
            }
            onZenModeChanged?(controller.cockpit.zenMode)
            onWorldZenModeChanged?(controller.cockpit.zenMode)
            syncGyroTracking(sceneActive: scenePhase == .active)
            announcePictureInPictureTransition()
            syncPictureInPictureEligibility()
            worldControlsOverlayCompleted = lifecycleStore.hasCompletedWorldControlsOverlay()
            if !worldControlsOverlayCompleted {
                worldControlsOverlayDismissed = false
            }
        }
        .onChange(of: lifecycleStore.worldControlsOverlayReplayToken) { _, _ in
            worldControlsOverlayCompleted = lifecycleStore.hasCompletedWorldControlsOverlay()
            worldControlsOverlayDismissed = false
        }
        .onDisappear {
            #if os(iOS)
                gyroController.stopTracking()
            #endif
            _ = pipForegroundTracker.sceneBecameHidden()
            pipAnnouncementTracker.reset()
            socialChatStore.onLiveLocalChatEntry = nil
            socialChatStore.onMuteFiltersReapplied = nil
            renderingSettingsStore.clearViewportPhotoToolActions()
            renderingSettingsStore.worldInputController.onAction = nil
            onZenModeChanged?(false)
            onWorldZenModeChanged?(false)
            hudLoupeCaptureTask?.cancel()
            hudLoupeCaptureTask = nil
            HudTapMacroRuntimeRegistry.shared.triggerHandler = nil
            controller.detach()
        }
    }

    private var hostLifecycleStage2: some View {
        // AnyView erasure at each stage boundary caps the
        // nested ModifiedContent type the solver must infer
        // (s1594's opaque stages still timed out at stage3).
        AnyView(hostLifecycleStage1)
            .onChange(of: controller.cockpit.zenMode) { _, isZen in
                onZenModeChanged?(isZen)
                onWorldZenModeChanged?(isZen)
            }
            .onChange(of: lifecycleStore.state) { _, nextState in
                syncEepConnectionState()
                handleFreezeFrameLifecycleChange(nextState)
            }
            .onChange(of: renderingSettingsStore.baseCapabilities) { _, _ in
                syncEepConnectionState()
            }
            .onChange(of: lifecycleStore.sessionCapabilities) { _, _ in
                syncEepConnectionState()
            }
            .onChange(of: teleportStore.currentParcel) { _, _ in
                syncEepConnectionState()
            }
            .onChange(of: socialChatStore.groupMemberships) { _, _ in
                syncEepConnectionState()
            }
            .onChange(of: shellCommandRouter.sequence) { _, _ in
                guard let command = shellCommandRouter.lastCommand else { return }
                switch command {
                case .cycleCameraMode:
                    controller.engine?.cycleCameraMode()
                    controller.syncCameraDistanceFromEngine()
                case .setCameraMode(let mode):
                    controller.engine?.setCameraMode(mode)
                    controller.syncCameraDistanceFromEngine()
                case .snapCamera(let preset):
                    controller.engine?.snapCamera(preset: preset)
                    controller.syncCameraDistanceFromEngine()
                case .resetCamera:
                    controller.engine?.resetCamera()
                    controller.syncCameraDistanceFromEngine()
                case .captureSnapshot:
                    handleToolsMenuItem(.photo)
                case .toggleWornHuds:
                    setUserWornHudsHidden(!hideWornHudsLive)
                case .sitOnGround:
                    sitOnGround()
                case .standUp:
                    standUp()
                case .openSettings,
                     .openLocalChat,
                     .openInventory,
                     .openWorldMap,
                     .openBuildStudio,
                     .toggleHud,
                     .openDiagnostics,
                     .openParcelInfo,
                     .openNearbyObjects,
                     .openPeople,
                     .openGroups,
                     .openRadar,
                     .openOutfits,
                     .openAppearance,
                     .openAnimationOverrider:
                    break
                }
            }
            .onChange(of: teleportStore.isCurrentRegionEstateManager) { _, _ in
                syncEepConnectionState()
            }
            .onChange(of: scenePhase) { _, phase in
                controller.handleScenePhase(phase)
                clientAoAdapter.setPoseStandSceneActive(
                    phase == .active
                )
                syncGyroTracking(sceneActive: phase == .active)
                if phase == .active {
                    _ = pipForegroundTracker.sceneBecameVisible()
                } else {
                    _ = pipForegroundTracker.sceneBecameHidden()
                    restoreSnapshotVisibilitySuppression()
                }
                syncPictureInPictureEligibility()
            }
            .onChange(of: handheldGyroEnabled) { _, _ in
                syncGyroTracking(sceneActive: scenePhase == .active)
            }
            .onChange(of: handheldGyroSensitivity) { _, _ in
                syncGyroTracking(sceneActive: scenePhase == .active)
            }
            .onChange(of: pipEnabled) { _, _ in
                syncPictureInPictureEligibility()
            }
            .onChange(of: hideWornHudsLive) { _, hidden in
                controller.engine?.setHudSuppressedByUser(hidden)
                controller.bottomEnd.userHudHidden = hidden
                controller.refreshHudHoverLabels()
            }
    }

    private var hostLifecycleStage3: some View {
        AnyView(hostLifecycleStage2)
            .onChange(of: renderingSettingsStore.quickPrefsIsFlying) { _, _ in
                syncHostFromStores()
            }
            .onChange(of: renderingSettingsStore.quickPrefsHoverHeight) { _, _ in
                syncHostFromStores()
            }
            .onChange(of: renderingSettingsStore.disableCameraConstraints) { _, _ in
                syncHostFromStores()
            }
            .onChange(of: renderingSettingsStore.nameTagSettings) { _, _ in
                syncHostFromStores()
            }
            .onChange(of: privacyShieldActive) { _, _ in
                syncHostFromStores()
            }
            .onChange(of: alwaysShowFriends) { _, _ in
                syncHostFromStores()
            }
            .onChange(of: activeRegionName) { oldRegion, newRegion in
                guard oldRegion != newRegion else { return }
                commerceInventoryStore.clearLocalTexturesForSessionReset()
                controller.engine?.evictLocalTextures()
                controller.engine?.clearFocusTargetForRegionChange()
                if let mode = controller.engine?.cameraState.mode {
                    controller.cockpit.cameraModeLabel = mode.label
                }
            }
            .onChange(of: renderingSettingsStore.movementLocomotion) { _, _ in
                syncHostFromStores()
            }
            .onChange(of: renderingSettingsStore.graphicsRenderPreferences) { _, _ in
                syncHostFromStores()
            }
            .onChange(of: renderingSettingsStore.quickPrefsSkyPreset) { _, _ in
                syncHostFromStores()
            }
            .onChange(of: renderingSettingsStore.eepLocalPreview) { _, _ in
                syncHostFromStores()
            }
            .onChange(of: renderingSettingsStore.highlightTransparentEnabled) { _, _ in
                syncHostFromStores()
            }
            .onChange(of: renderingSettingsStore.beaconSettings) { _, _ in
                syncHostFromStores()
            }
            .onChange(of: renderingSettingsStore.showLodDebug) { _, isEnabled in
                if isEnabled {
                    renderingSettingsStore.refreshLodDebugSnapshot()
                }
            }
            .onChange(of: renderingSettingsStore.waterPrimDrawCount) { _, _ in
                controller.syncLiveScene(
                    renderingStore: renderingSettingsStore,
                    teleportStore: teleportStore,
                    lifecycleStore: lifecycleStore
                )
            }
            .onChange(of: teleportStore.currentRegionTerrainHeights) { _, _ in
                controller.syncLiveScene(
                    renderingStore: renderingSettingsStore,
                    teleportStore: teleportStore,
                    lifecycleStore: lifecycleStore
                )
            }
            .onChange(of: teleportStore.currentParcel?.localId) { _, _ in
                pendingParcelMediaLaunch = nil
                parcelMediaFilterStore.supersedePendingPrompt(matchingKinds: [.video, .webPage, .safari])
            }
            .onChange(of: teleportStore.currentParcel?.mediaUrl) { _, _ in
                pendingParcelMediaLaunch = nil
                parcelMediaFilterStore.supersedePendingPrompt(matchingKinds: [.video, .webPage, .safari])
            }
            .onChange(of: lifecycleStore.state) { _, _ in
                controller.syncLiveScene(
                    renderingStore: renderingSettingsStore,
                    teleportStore: teleportStore,
                    lifecycleStore: lifecycleStore
                )
            }
    }

    private var hostLifecycleStage4: some View {
        AnyView(hostLifecycleStage3)
            .onChange(of: clientAoStore.profile.enabled) { _, _ in
                syncHostFromStores()
            }
            .onChange(of: clientAoAdapter.runtime.detectedSlot) { _, _ in
                syncHostFromStores()
            }
            .onChange(of: commerceInventoryStore.rlvaRestrictions) { _, _ in
                syncHostFromStores()
                syncEepConnectionState()
            }
            .onChange(of: renderingSettingsStore.rlvaCameraMinDistanceMeters) { _, _ in
                controller.engine?.setRlvaCameraDistanceLimits(
                    minMeters: renderingSettingsStore.rlvaCameraMinDistanceMeters,
                    maxMeters: renderingSettingsStore.rlvaCameraMaxDistanceMeters
                )
                controller.syncCameraDistanceFromEngine()
            }
            .onChange(of: renderingSettingsStore.rlvaCameraMaxDistanceMeters) { _, _ in
                controller.engine?.setRlvaCameraDistanceLimits(
                    minMeters: renderingSettingsStore.rlvaCameraMinDistanceMeters,
                    maxMeters: renderingSettingsStore.rlvaCameraMaxDistanceMeters
                )
                controller.syncCameraDistanceFromEngine()
            }
            .onChange(of: cameraDirectorStore.cameraState?.mode) { _, nextMode in
                guard let nextMode else { return }
                let rigMode = WorldViewportActionCoordinator.cameraRigMode(from: nextMode)
                controller.engine?.setCameraMode(rigMode)
                controller.syncCameraDistanceFromEngine()
            }
            .onChange(of: cameraDirectorStore.selfPoserOverrides) { _, nextOverrides in
                controller.engine?.updateSelfPoserOverrides(
                    nextOverrides.overrides(isSelf: true),
                    positions: nextOverrides.positionOverrides(isSelf: true)
                )
            }
            .onChange(of: cameraDirectorStore.resolvedCinematicLook) { _, nextLook in
                controller.engine?.updateCinematicLook(nextLook)
            }
            .onChange(of: cameraDirectorStore.freezeFrameEnabled) { _, nextFrozen in
                controller.engine?.setFreezeFrame(nextFrozen)
            }
            .onChange(of: cameraDirectorStore.directorIsRecording) { _, isRecording in
                if isRecording {
                    cameraDirectorStore.evaluateFreezeFrameAutoUnfreeze(videoRecordingStarting: true)
                }
            }
            .onChange(of: teleportStore.teleportSession) { _, nextSession in
                if let nextSession, nextSession.active, !nextSession.phase.isTerminal {
                    cameraDirectorStore.evaluateFreezeFrameAutoUnfreeze(teleportActive: true)
                }
            }
            .onChange(of: cameraDirectorStore.studioLightState) { _, nextLight in
                controller.engine?.updateStudioLight(nextLight)
            }
            .onChange(of: cameraDirectorStore.effectiveLiveFovDegrees) { _, nextFov in
                controller.engine?.fovDegrees = nextFov
            }
            .onChange(of: renderingSettingsStore.selfSkeletonResetToken) { _, _ in
                controller.engine?.forceSelfSkeletonReskin()
            }
            .onChange(of: renderingSettingsStore.avatarRenderOverrides) { _, nextOverrides in
                controller.engine?.updateAvatarRenderOverrides(nextOverrides)
            }
            .onChange(of: commerceInventoryStore.liveShapePreviewVisualParams) { _, nextParams in
                controller.engine?.updateSelfShapePreview(visualParams: nextParams)
            }
            .onChange(of: controller.cockpit.activeTool) { _, nextTool in
                if nextTool != .none {
                    controller.selectedPick = nil
                }
                let blocking = controller.isBlockingOverlayOpen
                controller.focusController?.overlayOpen = blocking
                if !blocking {
                    controller.focusController?.noteOverlayClosed()
                }
            }
            .onKeyPress(.escape) {
                controller.dismissTopHudOverlay() ? .handled : .ignored
            }
    }

    private var hostSheets: some View {
        hostSheetsStage3
    }

    private var hostSheetsStage1: some View {
        hostLifecycle
            .sheet(isPresented: $showingGesturesSheet) {
                WorldGesturesQuickPlayView()
            }
            .sheet(isPresented: $showingMiniMapSheet) {
                MinimapView()
            }
            .sheet(isPresented: $showingCameraSheet) {
                CameraView()
            }
            .sheet(isPresented: $showingRlvaAuditSheet) {
                RlvaAuditSheetView()
            }
            .sheet(isPresented: $showingDiagnosticsSheet) {
                DiagnosticsSummaryView(regionName: activeRegionName)
            }
            .sheet(item: $inspectedObject) { object in
                ObjectInteractionSheetView(
                    object: object,
                    initialFocus: inspectedObjectFocus,
                    onOpenSharedMedia: { media in
                        controller.openSharedMedia(media)
                    }
                )
            }
            .sheet(item: $buySheetTarget) { target in
                let pick = target.pick
                let resolved = resolvedPickActions(for: pick)
                let capabilities = commerceInventoryStore.baseCapabilities
                let canMutateContents = commerceInventoryStore.canMutateTaskInventory
                ObjectBuySheetView(
                    objectName: pick.label,
                    saleType: resolved.saleType,
                    saleTypeLabel: resolved
                        .localizedSaleTypeLabel(
                            labels: ObjectSaleTypeLabels
                                .localized(in: locale)
                        ),
                    salePrice: resolved.salePrice,
                    balance: commerceInventoryStore.lindenBalance,
                    contents: capabilities.taskInventory
                        ? buySheetTaskItems
                        : (canMutateContents ? commerceInventoryStore.taskInventoryContents(localId: pick.localId) : []),
                    buyCurrencyURL: commerceInventoryStore.buyCurrencyUrl?.absoluteString,
                    objectId: pick.fullId,
                    spendGuardrailConfig: buySpendGuardrailConfig,
                    spendGuardrailLedger: commerceInventoryStore.spendGuardrailLedger,
                    onOpenSpendGuardrails: {
                        showingBuySpendGuardrails = true
                    },
                    onAppearRequest: {
                        reloadBuySpendGuardrailConfig()
                        commerceInventoryStore.refreshLindenBalance()
                        if commerceInventoryStore.objectPropertiesCapabilityStatus == .available {
                            _ = commerceInventoryStore.requestObjectProperties(localId: pick.localId)
                        }
                        if canMutateContents {
                            commerceInventoryStore.requestTaskInventory(localId: pick.localId)
                        }
                        Task { @MainActor in
                            if let fullId = pick.fullId {
                                _ = await commerceInventoryStore.requestObjectProperties(objectId: fullId)
                            }
                            if capabilities.taskInventory {
                                buySheetTaskItems = await commerceInventoryStore.loadTaskInventory(
                                    localId: pick.localId
                                ) ?? []
                            }
                        }
                    },
                    onRefreshBalance: {
                        commerceInventoryStore.refreshLindenBalance()
                    },
                    onConfirmBuy: {
                        if let objectId = pick.fullId {
                            return await commerceInventoryStore.buyObject(
                                objectId: objectId,
                                localId: pick.localId,
                                saleType: resolved.saleType,
                                salePrice: resolved.salePrice,
                                objectName: pick.label
                            )
                        }
                        return await commerceInventoryStore.buyObject(
                            localId: pick.localId,
                            saleType: resolved.saleType,
                            salePrice: resolved.salePrice
                        )
                    },
                    onPurchased: { message in
                        controller.buildStatusMessage = message
                        buySheetTarget = nil
                    },
                    onDismiss: {
                        buySheetTarget = nil
                    }
                )
                .sheet(
                    isPresented: $showingBuySpendGuardrails,
                    onDismiss: { reloadBuySpendGuardrailConfig() },
                    content: {
                        LindenSpendGuardrailsSettingsView()
                    }
                )
            }
            .parcelVideoPlayerSheet(
                activeParcelVideo: $activeParcelVideo,
                isParcelVideoMuted: $isParcelVideoMuted
            )
    }

    private var hostSheetsStage2: some View {
        @Bindable var bindableController = controller
        return hostSheetsStage1
            .alert(
                L10n.Shell.Docked.deleteInWorldObjectTitle.key,
                isPresented: Binding(
                    get: { pendingDeletePick != nil },
                    set: { if !$0 { pendingDeletePick = nil } }
                ),
                presenting: pendingDeletePick,
                actions: { pick in
                    Button(L10n.Shell.Common.delete.key, role: .destructive) {
                        pendingDeletePick = nil
                        Task { @MainActor in
                            let deleted = await commerceInventoryStore.deleteObject(localId: pick.localId)
                            if deleted {
                                controller.buildStatusMessage = "Deleted \(pick.label)."
                                controller.dismissPick()
                            } else {
                                controller.buildStatusMessage = "Could not delete \(pick.label)."
                            }
                        }
                    }
                    Button(L10n.Common.cancel.key, role: .cancel) {
                        pendingDeletePick = nil
                    }
                },
                message: { pick in
                    Text(
                        L10n.Shell.Docked.deleteInWorldObjectConfirm.formatted(
                            in: locale,
                            values: ["object": pick.label]
                        )
                    )
                }
            )
            .sheet(item: $bindableController.sharedMediaTarget) { media in
                SharedMediaSheetView(
                    snapshot: media,
                    initialFaceIndex: controller.sharedMediaInitialFaceIndex,
                    onDismiss: {
                        controller.dismissSharedMedia()
                    }
                )
            }
            .sheet(item: $paymentTarget) { target in
                LindenPaymentView(target: target, onDismiss: { paymentTarget = nil })
            }
            .confirmationDialog(
                avatarMuteConfirmationSpec?.title ?? "",
                isPresented: Binding(
                    get: { pendingAvatarMuteAction != nil },
                    set: { isPresented in
                        if !isPresented { pendingAvatarMuteAction = nil }
                    }
                ),
                titleVisibility: .visible
            ) {
                if let action = pendingAvatarMuteAction, let spec = avatarMuteConfirmationSpec {
                    Button(spec.confirmLabel, role: .destructive) {
                        pendingAvatarMuteAction = nil
                        switch action {
                        case .muteResident(let id, let name):
                            let result = socialChatStore.muteResident(agentId: id, name: name)
                            controller.buildStatusMessage = result.statusMessage
                        case .removeFriend(let id, let name):
                            let result = socialChatStore.terminateFriendship(friendId: id, name: name)
                            controller.buildStatusMessage = result.statusMessage
                        case .grantModifyObjects(let id, _):
                            let updated = RadarFriendRights.toggling(
                                RadarFriendRights.modify,
                                enabled: true,
                                in: socialChatStore.friendRightsGiven(for: id)
                            )
                            let result = socialChatStore.grantUserRights(friendId: id, rightsMask: updated)
                            controller.buildStatusMessage = result.statusMessage
                        }
                    }
                    .accessibilityIdentifier(spec.confirmAccessibilityId)

                    Button(L10n.Common.cancel.key, role: .cancel) {
                        pendingAvatarMuteAction = nil
                    }
                    .accessibilityIdentifier(spec.dismissAccessibilityId)
                }
            } message: {
                if let spec = avatarMuteConfirmationSpec {
                    Text(spec.message)
                }
            }
    }

    private var hostSheetsStage3: some View {
        hostSheetsStage2
            .sheet(isPresented: $showingGraphicsSettingsSheet) {
                GraphicsSettingsView()
            }
            .sheet(isPresented: $showingAreaSearchSheet) {
                DockedAreaSearchPanelHost(onClose: { showingAreaSearchSheet = false })
                    .linkpointScreenSurface()
            }
            .sheet(isPresented: $showingPoserSheet) {
                DockedPoserPanelHost(onClose: { showingPoserSheet = false })
                    .linkpointScreenSurface()
            }
            .sheet(isPresented: $showingMcpControlCenterSheet) {
                McpControlCenterView()
            }
            .onChange(of: mcpCoordinator?.isRunningOrStarting ?? false) { _, running in
                controller.cockpit.mcpRunning = running
            }
            .onChange(of: mcpCoordinator?.killSwitchEngaged ?? false) { _, engaged in
                controller.cockpit.mcpKillSwitchEngaged = engaged
            }
            .sheet(isPresented: $showingOutfitLookbookSheet) {
                #if canImport(UIKit)
                    OutfitLookbookSheetView(
                        onCaptureViewportThumbnail: {
                            await captureFrozenViewportFrame(hideHud: true)
                        }
                    )
                #else
                    OutfitLookbookSheetView()
                #endif
            }
            .onChange(of: showingAvatarHealthSheet) { _, isPresented in
                controller.setAvatarHealthPresented(isPresented)
            }
            .sheet(isPresented: $showingAvatarHealthSheet) {
                AvatarHealthSheetView(onOpenAnimationExplorer: {
                    controller.selectedPick = nil
                    controller.cockpit.activeTool = .animationExplorer
                })
            }
            .sheet(isPresented: $showingSoundExplorerSheet) {
                SoundExplorerView()
                    .linkpointScreenSurface()
            }
            .sheet(isPresented: $showingPoseStandSheet) {
                PoseStandSheetView()
                    .presentationDetents([.medium, .large])
            }
            .overlay {
                if hudLoupeActive && HudLoupeGeometryPolicy.canActivateLoupe(hudLoupeVisibilityInput) {
                    HudPrecisionLoupeOverlayView(
                        snapshot: hudLoupeSnapshot,
                        reticlePoint: hudLoupeReticlePoint,
                        pinOnRelease: hudLoupePinOnRelease,
                        onTogglePinOnRelease: {
                            hudLoupePinOnRelease.toggle()
                        },
                        onCancel: {
                            cancelHudLoupeSession()
                        }
                    )
                    .transition(.opacity)
                }
            }
            .sheet(
                isPresented: Binding(
                    get: { pendingMacroCapture != nil },
                    set: { if !$0 { pendingMacroCapture = nil } }
                )
            ) {
                if let pending = pendingMacroCapture {
                    HudMacroNamePromptSheet(
                        hudLabel: pending.hudLabel,
                        suggestedLabel: pending.suggestedLabel,
                        onSave: { finalLabel in
                            savePendingHudMacro(capture: pending.capture, label: finalLabel)
                            pendingMacroCapture = nil
                        },
                        onCancel: {
                            pendingMacroCapture = nil
                        }
                    )
                    .presentationDetents([.medium])
                }
            }
        #if canImport(UIKit)
            .overlay {
                if visualLensCropVisible, let frozenFrame = visualLensFrozenFrame {
                    VisualLensCropOverlayView(
                        snapshotImage: frozenFrame,
                        cropRect: $visualLensCropRect,
                        fallbackBannerKey: visualLensFallbackBannerKey,
                        onConfirmScan: {
                            scanVisualLensCrop()
                        },
                        onRecapture: {
                            recaptureVisualLensViewport()
                        },
                        onCancel: {
                            dismissVisualLens()
                        }
                    )
                    .transition(.opacity)
                }
            }
            .sheet(
                isPresented: $visualLensSheetVisible,
                onDismiss: {
                    if !visualLensCropVisible {
                        clearVisualLensSession()
                    }
                },
                content: {
                    VisualLensSheetView(
                        title: visualLensSheetTitle,
                        scanState: visualLensScanState,
                        canSwitchToPrimTexture: visualLensCanSwitchToPrimTexture,
                        statusNotice: visualLensStatusNotice,
                        onSwitchToPrimTexture: {
                            switchVisualLensToPrimTexture()
                        },
                        onRescanCrop: {
                            switchVisualLensToViewportCrop()
                        },
                        onRetryScan: {
                            retryVisualLensScan()
                        },
                        onRecaptureViewport: {
                            recaptureVisualLensViewport()
                        },
                        onActionItemTap: { item in
                            handleVisualLensAction(item)
                        },
                        onCopyText: { text in
                            copyVisualLensText(text)
                        },
                        onDismiss: {
                            dismissVisualLens()
                        }
                    )
                }
            )
        #endif
        #if canImport(UIKit)
            .onAppear {
            commerceInventoryStore.onCaptureViewportThumbnail = {
                await captureFrozenViewportFrame(hideHud: true)
            }
            bindDirectorVideoRecorder()
        }
        .onDisappear {
            commerceInventoryStore.onCaptureViewportThumbnail = nil
            unbindDirectorVideoRecorder()
        }
        #elseif os(macOS)
        .onAppear {
            bindDirectorVideoRecorder()
        }
        .onDisappear {
            unbindDirectorVideoRecorder()
        }
        #endif
        .onAppear {
            commerceInventoryStore.onLocalTexturesEvicted = { evictedIds in
                controller.engine?.evictTextures(evictedIds)
            }
            commerceInventoryStore.onTexturesEvicted = { evictedIds in
                controller.engine?.evictTextures(evictedIds)
            }
            commerceInventoryStore.onCollectPrimTextureIds = { localId, faceIndex in
                guard let baseEngine = controller.engine as? BaseWorldRenderEngine else {
                    return []
                }
                return WorldTextureRefreshCollector.collectObjectTextureIds(
                    targetLocalId: localId,
                    primsByLocalId: baseEngine.primsByLocalId,
                    faceIndex: faceIndex,
                    includeLinkset: false
                )
            }
            commerceInventoryStore.onCollectSelfAvatarTextureIds = {
                guard let baseEngine = controller.engine as? BaseWorldRenderEngine else {
                    return []
                }
                return WorldTextureRefreshCollector.collectAvatarTextureIds(
                    avatarId: socialChatStore.signedInAgentId,
                    primsByLocalId: baseEngine.primsByLocalId
                )
            }
            commerceInventoryStore.onApplyLocalFaceTexture = { localId, faceIndex, textureId in
                controller.engine?.applyLocalFaceTextureOverride(
                    localId: localId,
                    faceIndex: faceIndex,
                    textureId: textureId
                )
            }
            commerceInventoryStore.onLocalBomAppearanceChanged = {
                controller.syncLiveScene(
                    renderingStore: renderingSettingsStore,
                    teleportStore: teleportStore,
                    lifecycleStore: lifecycleStore
                )
            }
        }
        .onDisappear {
            commerceInventoryStore.onLocalTexturesEvicted = nil
            commerceInventoryStore.onTexturesEvicted = nil
            commerceInventoryStore.onCollectPrimTextureIds = nil
            commerceInventoryStore.onCollectSelfAvatarTextureIds = nil
            commerceInventoryStore.onApplyLocalFaceTexture = nil
            commerceInventoryStore.onLocalBomAppearanceChanged = nil
        }
        .sheet(item: $buildStudioTarget) { target in
            BuildStudioSheetView(
                target: target,
                onRequestTapToRez: { preset in
                    controller.pendingRezPreset = preset
                    buildStudioTarget = nil
                },
                onObjectTransformCommitted: { localId, transform in
                    if transform.coordinateSpace == .attachmentLocal {
                        renderingSettingsStore.sceneStore.updateSelfAttachmentTransform(
                            localId: localId,
                            transform: transform
                        )
                    }
                    controller.engine?.applyOptimisticPrimTransform(localId: localId, transform: transform)
                    controller.syncGizmoState()
                },
                onSelectLinkedPart: { localId in
                    if let pick = controller.selectLinkedPart(localId: localId) {
                        buildStudioTarget = makeBuildStudioTarget(
                            localId: pick.localId,
                            objectId: pick.fullId,
                            label: pick.label,
                            initialFaceIndex: -1,
                            initialTab: .object
                        )
                    }
                },
                initialGizmoSnap: controller.gizmoSnap,
                onUpdateGizmoSnap: { updated in
                    controller.gizmoSnap = updated
                },
                onAlignSelection: { axis, operation in
                    controller.performAlign(axis: axis, operation: operation)
                },
                wizardClosures: studioPlanWizardClosures,
                oxpBackupClosures: makeOxpBackupClosures(for: target)
            )
        }
        .onChange(of: buildStudioTarget?.id) { _, targetId in
            studioPlanWizardClosures = targetId == nil
                ? nil
                : makeStudioPlanWizardClosures()
        }
        #if canImport(UIKit) || canImport(AppKit)
        .onChange(of: showingSnapshotPreviewSheet) { _, isPresented in
            controller.setSnapshotPreviewPresented(isPresented)
            if !isPresented {
                capturedSnapshotImage = nil
            }
        }
        .sheet(isPresented: $showingSnapshotPreviewSheet) {
            SnapshotPreviewSheetView(
                capturedImage: $capturedSnapshotImage,
                hideHudBeforeCapture: $hideHudBeforeSnapshotCapture,
                hideInterfaceBeforeCapture: $hideInterfaceBeforeSnapshotCapture,
                isConnected: isSessionConnected,
                uploadCapabilityURL: commerceInventoryStore.uploadCapabilityUrl,
                webProfileCapabilityURL: commerceInventoryStore.webProfileUploadCapabilityUrl,
                profileFeedCapabilityURL: commerceInventoryStore.profileFeedCapabilityUrl,
                sendPostcardCapabilityURL: commerceInventoryStore.sendPostcardCapabilityUrl,
                locationMetadata: currentSnapshotLocationMetadata(),
                onRetake: { hideHud, hideInterface in
                    let frame =
                        await captureFrozenViewportFrame(
                            hideHud: hideHud,
                            hideInterface: hideInterface
                        )
                    if UiSoundEventCuePolicy
                        .effectForSnapshotCapture(
                            capturedFrame: frame != nil
                        ) != nil {
                        UiInteractionCuePlayer.shared
                            .playEffect(
                                .snapshotShutter,
                                settings: voiceStore
                                    .soundAudioSettings
                            )
                    }
                    return frame
                },
                onCaptureWithOptions: { options, targetDimensions in
                    let frame = await captureViewportFrame(
                        options: options,
                        targetDimensions: targetDimensions
                    )
                    if UiSoundEventCuePolicy
                        .effectForSnapshotCapture(
                            capturedFrame: frame != nil
                        ) != nil {
                        UiInteractionCuePlayer.shared
                            .playEffect(
                                .snapshotShutter,
                                settings: voiceStore
                                    .soundAudioSettings
                            )
                    }
                    return frame
                },
                onTextInputFocusChanged: { focused in
                    controller.focusController?.textInputFocused = focused
                },
                onExtractMicroVideo: { durationMs in
                    #if os(iOS) || os(macOS)
                        return await extractMicroVideoForMotionSnapshot(durationMs: durationMs)
                    #else
                        return nil
                    #endif
                }
            )
        }
        #endif
    }

    #if os(iOS) || os(macOS)
        private func bindDirectorVideoRecorder() {
            controller.videoRecorder.graphicsPresetLevelProvider = { [weak renderingSettingsStore] in
                renderingSettingsStore?.graphicsRenderPreferences.adaptiveQualityCeilingLevel ?? 2
            }
            controller.videoRecorder.onClipFinalized = { [weak cameraDirectorStore] clip, error in
                cameraDirectorStore?.directorReportRecordingFinished(
                    url: clip?.fileURL,
                    statusMessage: clip.map { "\($0.resolution.label) @ \($0.fps) fps" },
                    error: error
                )
            }
            cameraDirectorStore.onDirectorStartRecording = { [weak controller] resolution, fps in
                guard let controller else { return false }
                return controller.videoRecorder.startLiveRecording(resolution: resolution, fps: fps)
            }
            cameraDirectorStore.onDirectorStopRecording = { [weak controller] reason in
                controller?.videoRecorder.stopLiveRecording(reason: reason)
            }
            cameraDirectorStore.onDirectorTickRecording = { [weak controller, weak cameraDirectorStore] _, _ in
                if let frames = controller?.videoRecorder.encodedFrameCount {
                    cameraDirectorStore?.directorReportRecordingProgress(encodedFrameCount: frames)
                }
            }
            cameraDirectorStore.onDirectorSetReplayArmed = { [weak controller] armed, resolution, windowSeconds in
                guard let controller else { return false }
                if armed {
                    return controller.videoRecorder.armInstantReplay(
                        resolution: resolution,
                        windowSeconds: windowSeconds
                    )
                } else {
                    controller.videoRecorder.disarmInstantReplay(reason: .userStopped)
                    return false
                }
            }
            cameraDirectorStore.onDirectorSaveReplayClip = { [weak controller] in
                guard let controller else { return (nil, nil, "Video recorder unavailable.") }
                if let clip = await controller.videoRecorder.extractTrailingReplayMp4(trailingDurationMs: nil) {
                    return (clip.fileURL, "Replay \(clip.resolution.label) (\(clip.durationMs / 1000)s)", nil)
                }
                return (nil, nil, controller.videoRecorder.errorMessage ?? "No replay clip buffered yet.")
            }
        }

        private func unbindDirectorVideoRecorder() {
            cameraDirectorStore.onDirectorStartRecording = nil
            cameraDirectorStore.onDirectorStopRecording = nil
            cameraDirectorStore.onDirectorTickRecording = nil
            cameraDirectorStore.onDirectorSetReplayArmed = nil
            cameraDirectorStore.onDirectorSaveReplayClip = nil
            controller.videoRecorder.onClipFinalized = nil
        }

        private func extractMicroVideoForMotionSnapshot(durationMs: Int64) async -> URL? {
            let clampedMs = MotionExportLogic.clampMicroVideoDurationMs(durationMs)
            if controller.videoRecorder.isReplayArmed {
                let clip = await controller.videoRecorder.extractTrailingReplayMp4(trailingDurationMs: clampedMs)
                return clip?.fileURL
            }
            // If Instant Replay is off, briefly arm replay for a short burst, extract, and disarm.
            guard controller.videoRecorder.armInstantReplay(
                resolution: .hd720p,
                windowSeconds: VideoRecordingPolicy.minReplayWindowSeconds
            ) else {
                return nil
            }
            defer { controller.videoRecorder.disarmInstantReplay(reason: .userStopped) }
            try? await Task.sleep(for: .milliseconds(clampedMs))
            let clip = await controller.videoRecorder.extractTrailingReplayMp4(trailingDurationMs: clampedMs)
            return clip?.fileURL
        }
    #endif

    private var isSessionConnected: Bool {
        if case .connected = lifecycleStore.state { return true }
        return false
    }

    private var activeRegionName: String {
        if case .connected(let session) = lifecycleStore.state {
            return session.regionName ?? ""
        }
        return ""
    }

    /// World drop verb host (mirror cycle 705,
    /// G-702-1): route through the cycle-702 policy
    /// against live RLVa state, then run the existing
    /// verbs only. Objects rez 2 m in front via
    /// `rezInventoryItemInWorld`; wearables wear via
    /// `wearItem`, whose own guards re-check at send.
    /// Textures stay rejected: no picked-face modify
    /// seam exists yet, so `targetCanModify` is never
    /// guessed true. Landmarks/other reject in policy.
    private func handleWorldDrop(
        _ payloads: [CockpitDragDropPolicy.Payload]
    ) -> Bool {
        guard let payload = payloads.first,
              let item = commerceInventoryStore
                  .inventorySnapshot.items.values
                  .flatMap({ $0 })
                  .first(where: {
                      $0.id.uuidString == payload.itemId
                  })
        else { return false }
        let action = CockpitDragDropPolicy.worldDropAction(
            payload: payload,
            restrictions: CockpitDragDropPolicy.restrictions(
                fromRlvaStore: commerceInventoryStore
                    .rlvaRestrictions
            ),
            targetCanModify: false
        )
        switch action {
        case .rez:
            commerceInventoryStore.rezInventoryItemInWorld(
                item: item
            )
            return true
        case .wear:
            Task {
                _ = await commerceInventoryStore
                    .wearablesController.wearItem(item)
            }
            return true
        case .applyTexture, .rejected:
            return false
        }
    }

    private func syncHostFromStores() {
        controller.syncFromStore(
            renderingStore: renderingSettingsStore,
            teleportStore: teleportStore,
            lifecycleStore: lifecycleStore,
            commerceStore: commerceInventoryStore,
            aoStore: clientAoStore,
            aoAdapter: clientAoAdapter
        )
        controller.engine?.skyConfig = renderingSettingsStore.resolvedWorldSkyConfig
        controller.engine?.fovDegrees = cameraDirectorStore.effectiveLiveFovDegrees
        controller.engine?.updateSelfPoserOverrides(
            cameraDirectorStore.selfPoserOverrides.overrides(isSelf: true),
            positions: cameraDirectorStore.selfPoserOverrides.positionOverrides(isSelf: true)
        )
        controller.engine?.updateCinematicLook(
            cameraDirectorStore.resolvedCinematicLook
        )
        controller.engine?.setFreezeFrame(
            cameraDirectorStore.freezeFrameEnabled
        )
        controller.engine?.onLiveDofFocusDistanceChanged = { [cameraDirectorStore] meters in
            cameraDirectorStore.updateLiveDofFocusDistance(meters)
        }
        controller.engine?.updateStudioLight(
            cameraDirectorStore.studioLightState
        )
        controller.engine?.updateAlwaysShowFriends(
            alwaysShowFriends
        )
        controller.engine?.privacyShieldActive =
            privacyShieldActive
        controller.engine?.rlvaHideNames =
            RlvaUiGateDecision.decide(
                store: commerceInventoryStore
                    .rlvaRestrictions
            ).hideNames
        controller.engine?.rlvaCanReceiveChat =
            RlvaUiGateDecision.decide(
                store: commerceInventoryStore
                    .rlvaRestrictions
            ).canReceiveChat
        controller.engine?.setHudSuppressedByUser(hideWornHudsLive)
        controller.bottomEnd.userHudHidden = hideWornHudsLive
        controller.engine?.updateSelfShapePreview(
            visualParams: commerceInventoryStore.liveShapePreviewVisualParams
        )
        if case .connected(let session) = lifecycleStore.state,
           let region = session.regionName?.trimmingCharacters(in: .whitespacesAndNewlines),
           !region.isEmpty {
            lastFreezeTrackedRegionName = region
        }
    }

    private func handleFreezeFrameLifecycleChange(_ nextState: LoginState) {
        if case .connected(let session) = nextState {
            let nextRegion = session.regionName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let regionChanged = !nextRegion.isEmpty
                && lastFreezeTrackedRegionName != nil
                && lastFreezeTrackedRegionName != nextRegion
            if !nextRegion.isEmpty {
                lastFreezeTrackedRegionName = nextRegion
            }
            if regionChanged {
                cameraDirectorStore.evaluateFreezeFrameAutoUnfreeze(regionChanged: true)
            }
        } else {
            lastFreezeTrackedRegionName = nil
            cameraDirectorStore.evaluateFreezeFrameAutoUnfreeze(sessionDisconnected: true)
        }
    }

    private func openGraphicsSettings() {
        if let onOpenGraphicsSettings {
            onOpenGraphicsSettings()
        } else {
            showingGraphicsSettingsSheet = true
        }
    }

    @ViewBuilder
    private var viewportLayer: some View {
        switch controller.lifecycleState {
        case .ready:
            if let engine = controller.engine, let focus = controller.focusController {
                #if canImport(AppKit)
                    MetalWorldViewportRepresentable(
                        engine: engine,
                        focusController: focus,
                        suppressHudForSnapshot: suppressWornHudsForSnapshot,
                        suppressNameTagsForSnapshot: suppressNameTagsForSnapshot,
                        onPickResult: { pick in
                            handlePrimaryPick(pick)
                        },
                        onActivateHudPrim: { pick in activateHudPrim(pick) },
                        onGizmoTransformChanged: { localId, transform, isFinal in
                            controller.handleGizmoTransformChanged(
                                localId: localId,
                                transform: transform,
                                isFinal: isFinal
                            )
                        },
                        onGizmoAlignHandleTapped: { handle in
                            let op: WorldGizmoAlignOperation = controller.alignPackMode ? .pack : handle.operation
                            _ = controller.performAlign(axis: handle.axis, operation: op)
                        },
                        onTerrainTap: { point in
                            if let preset = controller.pendingRezPreset {
                                rezPendingPreset(preset, at: point)
                                return true
                            }
                            return false
                        },
                        onSurfaceDoubleTap: { pick, terrainPoint in
                            handleSurfaceDoubleTap(pick: pick, terrainPoint: terrainPoint)
                        },
                        onSecondaryPick: { pick, point, sourceView in
                            presentDesktopObjectContextMenu(
                                for: pick,
                                at: point,
                                in: sourceView
                            )
                        }
                    )
                    .ignoresSafeArea()
                    .background {
                        snapshotCaptureBackground
                    }
                    .simultaneousGesture(hudLoupeLongPressGesture)
                    .overlay {
                        if (hudLoupeModeEnabled || hudRecordMacroModeEnabled)
                            && HudLoupeGeometryPolicy.canActivateLoupe(hudLoupeVisibilityInput) {
                            Color.clear
                                .contentShape(Rectangle())
                                .gesture(hudLoupeDirectDragGesture)
                        }
                    }
                #else
                    MetalWorldViewportRepresentable(
                        engine: engine,
                        focusController: focus,
                        suppressHudForSnapshot: suppressWornHudsForSnapshot,
                        suppressNameTagsForSnapshot: suppressNameTagsForSnapshot,
                        onPickResult: { pick in
                            handlePrimaryPick(pick)
                        },
                        onActivateHudPrim: { pick in activateHudPrim(pick) },
                        onGizmoTransformChanged: { localId, transform, isFinal in
                            controller.handleGizmoTransformChanged(
                                localId: localId,
                                transform: transform,
                                isFinal: isFinal
                            )
                        },
                        onGizmoAlignHandleTapped: { handle in
                            let op: WorldGizmoAlignOperation = controller.alignPackMode ? .pack : handle.operation
                            _ = controller.performAlign(axis: handle.axis, operation: op)
                        },
                        onTerrainTap: { point in
                            if let preset = controller.pendingRezPreset {
                                rezPendingPreset(preset, at: point)
                                return true
                            }
                            return false
                        },
                        onSurfaceDoubleTap: { pick, terrainPoint in
                            handleSurfaceDoubleTap(pick: pick, terrainPoint: terrainPoint)
                        }
                    )
                    .ignoresSafeArea()
                    .background {
                        snapshotCaptureBackground
                    }
                    .simultaneousGesture(hudLoupeLongPressGesture)
                    .overlay {
                        if (hudLoupeModeEnabled || hudRecordMacroModeEnabled)
                            && HudLoupeGeometryPolicy.canActivateLoupe(hudLoupeVisibilityInput) {
                            Color.clear
                                .contentShape(Rectangle())
                                .gesture(hudLoupeDirectDragGesture)
                        }
                    }
                #endif
            } else {
                initializingViewportFallback
            }
        case .initializing:
            initializingViewportFallback
        case .failed(let reason):
            failedViewportFallback(reason: reason)
        }
    }

    @ViewBuilder
    private var snapshotCaptureBackground: some View {
        #if canImport(UIKit) || canImport(AppKit)
            SnapshotViewportCaptureAnchor(box: viewportCaptureAnchor)
        #else
            EmptyView()
        #endif
    }

    private var initializingViewportFallback: some View {
        ZStack {
            theme.scheme.background.color
                .ignoresSafeArea()
            AccessibleLoadingStateView(
                AppLocalization.string("world.viewport.initializing", locale: locale),
                font: .footnote,
                spacing: 12
            )
            .tint(.white)
            .padding(.horizontal, 24)
            .accessibilityIdentifier("world_viewport_initializing_progress")
        }
        .environment(\.colorScheme, .dark)
        .accessibilityIdentifier("world_viewport_initializing")
    }

    private func failedViewportFallback(reason: String) -> some View {
        let unavailableTitle = AppLocalization.string("world.viewport.unavailable", locale: locale)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedReason = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        let failureAnnouncement = trimmedReason.isEmpty
            ? unavailableTitle
            : "\(unavailableTitle). \(trimmedReason)"

        return ZStack {
            theme.scheme.background.color
                .ignoresSafeArea()
            VStack(spacing: 12) {
                Image(systemName: "cube.transparent")
                    .linkpointFont(.largeTitle)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text(LocalizedStringKey("world.viewport.unavailable"))
                    .linkpointFont(.headline)
                    .foregroundStyle(.primary)
                    .linkpointHeading(.h2)
                Text(reason)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
                    .accessibilityIdentifier("world_viewport_error_reason")
                HStack(spacing: 12) {
                    Button(L10n.Common.retry.key) {
                        controller.retryAttachment(
                            renderingStore: renderingSettingsStore,
                            teleportStore: teleportStore,
                            lifecycleStore: lifecycleStore,
                            commerceStore: commerceInventoryStore,
                            aoStore: clientAoStore,
                            aoAdapter: clientAoAdapter
                        )
                    }
                    .buttonStyle(.borderedProminent)
                    .frame(minHeight: 48)
                    .accessibilityIdentifier("world_viewport_retry_button")

                    Button(L10n.Shell.Connected.openGraphicsSettings.key) {
                        openGraphicsSettings()
                    }
                    .buttonStyle(.bordered)
                    .frame(minHeight: 48)
                    .accessibilityIdentifier("world_viewport_open_graphics_settings_button")
                }
                .padding(.top, 4)
            }
            .padding(.horizontal, 24)
        }
        .environment(\.colorScheme, .dark)
        .linkpointAssertiveAlert(failureAnnouncement)
        .accessibilityIdentifier("world_viewport_failed")
    }

    @ViewBuilder
    private var rlvaVisionSphereOverlay: some View {
        let sphere = renderingSettingsStore.rlvaVisionSphereState.active
            && commerceInventoryStore.rlvaRestrictions.enabled
            ? renderingSettingsStore.rlvaVisionSphereState
            : commerceInventoryStore.rlvaRestrictions.visionSphereState()
        let alpha = sphere.overlayAlpha(cameraDistanceMeters: controller.cameraDistanceMeters)
        if sphere.active && alpha > 0 {
            let tint = Color(
                red: Double(sphere.tintRed),
                green: Double(sphere.tintGreen),
                blue: Double(sphere.tintBlue)
            )
            RadialGradient(
                gradient: Gradient(stops: [
                    .init(color: tint.opacity(Double(alpha) * 0.85), location: 0.0),
                    .init(color: tint.opacity(Double(alpha)), location: 1.0),
                ]),
                center: .center,
                startRadius: 24,
                endRadius: 520
            )
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .accessibilityIdentifier("rlva_vision_sphere_overlay")
        }
    }

    @ViewBuilder
    private var hudHoverLabelsLayer: some View {
        ZStack(alignment: .topLeading) {
            ForEach(controller.hudHoverLabels, id: \.localId) { label in
                Text(label.text)
                    .linkpointFont(.caption2)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(theme.scheme.scrim.color.opacity(0.68))
                    )
                    .position(x: CGFloat(label.screenX), y: CGFloat(label.screenY))
                    .accessibilityHidden(true)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityIdentifier("world_hud_hover_labels_layer")
    }

    @ViewBuilder
    private var hudOverlayLayer: some View {
        @Bindable var controller = controller
        ZStack {
            // Top bar: Essentials cockpit (hidden in Zen) + Zen toggle (always reachable TopEnd)
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 8) {
                    if hudGatePlan.showTopEssentialsBar {
                        WorldEssentialsCockpit(
                            state: $controller.cockpit,
                            focusedTriggerId: $focusedCockpitTriggerId,
                            onOpenVoiceControls: onOpenVoiceControls,
                            onStandUp: standUp,
                            onClearBeacon: {
                                renderingSettingsStore.clearAllBeacons()
                            }
                        )
                    } else {
                        Spacer(minLength: 0)
                    }

                    if hudGatePlan.restoreChipVisible,
                       !suppressInterfaceUIForSnapshot {
                        Button {
                            let restored = HudCockpitGatePolicy.applyingRestore(to: hudVisibilitySettings)
                            hudShowTopEssentialsBar = restored.showTopEssentialsBar
                            hudShowMovementPad = restored.showMovementPad
                            hudShowActionCluster = restored.showActionCluster
                            hudShowBottomChatBar = restored.showBottomChatBar
                        } label: {
                            Label(
                                HudClusterVisibilityLabels
                                    .localized(in: locale).showAll,
                                systemImage: "eye"
                            )
                            .linkpointFont(
                                .caption, weight: .semibold
                            )
                            .padding(.horizontal, 10)
                            .frame(
                                minHeight: HudCockpitGatePolicy
                                    .restoreChipMinHeight
                            )
                        }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier(
                            "world_hud_restore_chip"
                        )
                    }

                    // SplitCockpitHeaderPolicy.reopenPlan is the split-cockpit
                    // expand chip (isZen/availableWidth/cockpitEnabled, used by
                    // AppContentDispatcher); this button reopens a collapsed
                    // docked pane, so it gates on the host's own props.
                    if !controller.cockpit.zenMode, cockpitDocked,
                       let reopenPane, let onReopenSplitPane {
                        Button {
                            onReopenSplitPane(reopenPane)
                        } label: {
                            Label(reopenPane.label, systemImage: "sidebar.right")
                                .linkpointFont(.caption, weight: .semibold)
                                .padding(.horizontal, 10)
                                .frame(minWidth: 48, minHeight: 48)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityLabel(L10n.Shell.Ui.reopenPane.formatted(in: locale, ["v1": "\(reopenPane.label)"]))
                        .accessibilityIdentifier("world_cockpit_reopen_button")
                    }

                    #if os(visionOS)
                        visionOsImmersiveToggleButton
                    #endif

                    GyroRecenterChipView(isVisible: !controller.cockpit.zenMode && shouldShowGyroRecenterChip) {
                        #if os(iOS)
                            gyroController.recenter()
                        #endif
                    }

                    ParcelAudioHudControl(
                        style: controller.cockpit.zenMode ? .icon : .chip,
                        activeStreamOnly: controller.cockpit.zenMode
                    )

                    WorldZenToggle(
                        zenMode: $controller.cockpit.zenMode,
                        onToggleZen: {
                            UiInteractionCuePlayer.shared.play(
                                UiInteractionCuePolicy.toggleCue(
                                    next: controller.cockpit.zenMode
                                ),
                                settings: voiceStore
                                    .soundAudioSettings
                            )
                            if controller.cockpit.zenMode {
                                controller.resetOverlaysForZenMode()
                            }
                        }
                    )
                }
                .padding(.top, 8)
                .padding(.horizontal, 8)

                let isSessionConnected: Bool = {
                    if case .connected = lifecycleStore.state {
                        return true
                    }
                    return false
                }()
                if ParcelStatusBarPolicy.shouldShowViewportPill(
                    isConnected: isSessionConnected,
                    zenMode: controller.cockpit.zenMode,
                    showTopEssentialsBar: hudGatePlan.showTopEssentialsBar,
                    suppressForSnapshot: suppressInterfaceUIForSnapshot
                ) {
                    let hideLocation = RlvaUiGateDecision
                        .decide(store: commerceInventoryStore.rlvaRestrictions)
                        .applyingPrivacyShield(active: privacyShieldActive)
                        .hideLocation
                    let parcelPresentation = ParcelStatusBarPolicy.presentation(
                        parcel: teleportStore.currentParcel,
                        regionName: teleportStore.minimapSnapshot?.regionName,
                        regionMaturity: nil,
                        selfPosition: teleportStore.minimapSnapshot?.selfPosition,
                        hideLocation: hideLocation,
                        locale: locale
                    )
                    ViewportParcelStatusPill(
                        presentation: parcelPresentation,
                        onOpenParcelInfo: {
                            guard !hideLocation else { return }
                            shellCommandRouter.send(.openParcelInfo)
                        },
                        onCopySlurl: { slurl in
                            guard !hideLocation else { return }
                            PlatformBridge.copyToClipboard(slurl)
                        }
                    )
                    .padding(.horizontal, 8)
                }

                let miniMapMount =
                    HudMiniMapMountPolicy.plan(
                        gateShowMiniMap: hudGatePlan.showMiniMap,
                        slotOverlayAllowed: controller.showMinimapOverlay,
                        suppressForSnapshotCapture: suppressInterfaceUIForSnapshot
                    )
                if miniMapMount.mounted {
                    HStack {
                        Spacer(minLength: 0)
                        MinimapView(
                            isStandaloneSheet: false,
                            cornerOverlay: true
                        )
                        .frame(
                            width: miniMapMount.canvasSide,
                            height: miniMapMount.canvasSide
                        )
                        .overlay(
                            alignment: .topTrailing
                        ) {
                            Button {
                                showingMiniMapSheet = true
                            } label: {
                                Image(
                                    systemName: "arrow.up.left.and.arrow.down.right"
                                )
                                .frame(
                                    minWidth: HudMiniMapMountPolicy.chipMinHeight,
                                    minHeight: HudMiniMapMountPolicy.chipMinHeight
                                )
                            }
                            .buttonStyle(.bordered)
                            .accessibilityLabel(
                                L10n.Shell.Connected
                                    .minimap.key
                            )
                            .accessibilityIdentifier(
                                "world_minimap_expand_button"
                            )
                        }
                        .accessibilityIdentifier(
                            "world_minimap_corner_canvas"
                        )
                    }
                    .padding(.horizontal, 8)
                }

                if !controller.cockpit.zenMode && controller.selectedPick == nil {
                    LandmarkFavoritesBarView(
                        onOpenPlaces: {
                            controller.cockpit.activeTool = .places
                        }
                    )
                    .padding(.horizontal, 8)
                }

                if !controller.cockpit.zenMode && renderingSettingsStore.renderBackendStatus.showFallbackBanner {
                    renderFallbackBanner
                        .padding(.horizontal, 10)
                }

                let statsHudSurface = RenderStatsHudSurface.resolve(
                    perfMonitorEnabled: performanceMonitorEnabled,
                    showRenderStats: showRenderStats
                )
                if hudGatePlan.showPerformanceOverlays && statsHudSurface != .hidden {
                    worldRenderStatsHudOverlay(surface: statsHudSurface)
                        .padding(.horizontal, 10)
                }

                if !controller.cockpit.zenMode && !voiceStore.soundRadarBlips.isEmpty {
                    HStack {
                        Spacer(minLength: 0)
                        SoundRadarRingView(blips: voiceStore.soundRadarBlips)
                    }
                    .padding(.horizontal, 10)
                }

                if !controller.cockpit.zenMode, let preset = controller.pendingRezPreset {
                    tapToRezBanner(for: preset)
                        .padding(.horizontal, 10)
                }

                if !controller.cockpit.zenMode, let statusMsg = controller.buildStatusMessage {
                    Text(statusMsg)
                        .linkpointFont(.caption, weight: .semibold)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(
                            controller.buildStatusIsError
                                ? theme.scheme.error.color.opacity(0.85)
                                : theme.scheme.primary.color.opacity(0.88),
                            in: RoundedRectangle(cornerRadius: 10)
                        )
                        .padding(.horizontal, 10)
                        .accessibilityIdentifier("world_build_status_banner")
                }

                if !controller.cockpit.zenMode, let prompt = parcelMediaFilterStore.pendingPrompt {
                    ParcelMediaFilterPromptCard(
                        prompt: prompt,
                        isInline: false,
                        accessibilityPrefix: "world_media_filter_prompt"
                    ) { action in
                        handleMediaFilterPromptAction(action, prompt: prompt)
                    }
                    .frame(maxWidth: 420)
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
                            worldInput: renderingSettingsStore.worldInputController,
                            isPickOpen: controller.selectedPick != nil,
                            bottomClearance: effectiveBottomClearance,
                            supportedItems: WorldToolsMenu.hostSupportedItems,
                            onSelectToolItem: handleToolsMenuItem,
                            onCycleCameraMode: {
                                let currentRigMode = controller.engine?.cameraState.mode ?? .follow
                                let result = cameraDirectorStore.cycleCameraMode(from: currentRigMode)
                                controller.engine?.setCameraMode(result.rigMode)
                                controller.cockpit.cameraModeLabel = result.hudLabel
                            },
                            onToggleQuickTouch: {
                                controller.cockpit.quickTouchEnabled.toggle()
                            },
                            pictureInPictureEnabled: pipEnabled,
                            onTogglePictureInPicture: {
                                pipEnabled = PictureInPictureWorldToolsPolicy
                                    .requestedEnabled(current: pipEnabled)
                                syncPictureInPictureEligibility()
                            },
                            renderStatsVisible: showRenderStats || performanceMonitorEnabled,
                            onToggleRenderStats: {
                                var state = RenderStatsHudState(
                                    showRenderStats: showRenderStats,
                                    performanceMonitorEnabled: performanceMonitorEnabled
                                )
                                _ = state.tapStatsChip()
                                showRenderStats = state.showRenderStats
                                performanceMonitorEnabled = state.performanceMonitorEnabled
                                _ = renderingSettingsStore.setShowRenderStats(state.showRenderStats)
                            },
                            onFocusAction: { action in
                                if case .restore(let elementId) = action {
                                    focusedCockpitTriggerId = elementId
                                }
                            }
                        )
                        Spacer(minLength: 0)
                    }
                    Spacer(minLength: 0)
                }

                // Trailing-edge EEP Environment Studio side drawer — hidden in Zen or while pick is open
                VStack {
                    HStack {
                        Spacer(minLength: 0)
                        WorldTrailingDrawerMount(
                            cockpit: $controller.cockpit,
                            eepSession: $controller.eepSession,
                            worldInput: renderingSettingsStore.worldInputController,
                            isPickOpen: controller.selectedPick != nil,
                            bottomClearance: effectiveBottomClearance,
                            onPreviewLocal: { payload in
                                renderingSettingsStore.applyEepLocalPreview(payload)
                            },
                            onRevert: {
                                renderingSettingsStore.clearEepLocalPreview()
                                controller.eepSession.revert(to: currentRegionEnvironmentSnapshot)
                            },
                            onApplyToGrid: { scope, draft in
                                applyEepToGrid(scope: scope, draft: draft)
                            },
                            onSaveAsset: { draftSnapshot in
                                controller.eepSession.isWorking = true
                                controller.eepSession.errorMessage = nil
                                controller.eepSession.statusMessage = nil
                                Task { @MainActor in
                                    defer { controller.eepSession.isWorking = false }
                                    let result = await renderingSettingsStore.saveEepInventoryAsset(
                                        from: draftSnapshot
                                    )
                                    switch result {
                                    case .success:
                                        controller.eepSession.errorMessage = nil
                                        controller.eepSession.statusMessage =
                                            "Saved \(draftSnapshot.saveTarget.label) \"\(draftSnapshot.resolvedAssetName)\" to Inventory"
                                    case .failure(let error):
                                        controller.eepSession.statusMessage = nil
                                        controller.eepSession.errorMessage = error.localizedDescription
                                    }
                                }
                            },
                            onSaveLocalPreset: { draftSnapshot in
                                do {
                                    let saved = try renderingSettingsStore.saveEepPreset(from: draftSnapshot)
                                    controller.eepSession.errorMessage = nil
                                    controller.eepSession.statusMessage =
                                        "Saved \(saved.target.label) preset \"\(saved.name)\" locally"
                                } catch {
                                    controller.eepSession.statusMessage = nil
                                    controller.eepSession.errorMessage =
                                        "Could not save preset locally: \(error.localizedDescription)"
                                }
                            },
                            savedPresets: renderingSettingsStore.eepPresets,
                            onApplyPreset: { preset in
                                _ = renderingSettingsStore.applyEepPreset(
                                    preset,
                                    to: &controller.eepSession
                                )
                            },
                            onDeletePreset: { preset in
                                do {
                                    let removed = try renderingSettingsStore.deleteEepPreset(id: preset.id)
                                    controller.eepSession.errorMessage = nil
                                    controller.eepSession.statusMessage =
                                        "Deleted \(removed.target.label) preset \"\(removed.name)\""
                                } catch {
                                    controller.eepSession.statusMessage = nil
                                    controller.eepSession.errorMessage =
                                        "Could not delete preset: \(error.localizedDescription)"
                                }
                            },
                            onFocusAction: { action in
                                if case .restore(let elementId) = action {
                                    focusedCockpitTriggerId = elementId
                                }
                            }
                        )
                    }
                    Spacer(minLength: 0)
                }

                // Bottom-docked Animation Explorer panel — non-modal (no scrim) so the
                // self avatar remains visible and orbitable above while inspecting or
                // previewing active and recent animations.
                if controller.selectedPick == nil, controller.cockpit.activeTool == .animationExplorer {
                    GeometryReader { proxy in
                        let maxDockHeight = WorldToolHostPolicy.dockMaxHeight(
                            viewportHeight: proxy.size.height,
                            safeAreaBottom: proxy.safeAreaInsets.bottom
                        )
                        let dockWidth = WorldToolHostPolicy.dockWidth(
                            viewportWidth: proxy.size.width
                        )
                        VStack {
                            Spacer(minLength: 0)
                            HStack {
                                Spacer(minLength: 0)
                                AnimationExplorerDrawerView(
                                    onClose: {
                                        renderingSettingsStore.clearLocalPreviewAnimation()
                                        controller.cockpit.activeTool = .none
                                    }
                                )
                                .frame(
                                    maxWidth: dockWidth > 0 ? dockWidth : 560,
                                    maxHeight: maxDockHeight > 0 ? maxDockHeight : 448
                                )
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, WorldDrawerGeometry.horizontalInset)
                            .padding(.bottom, effectiveBottomClearance)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }

            // Selected object pick banner + 3D Gizmo toolbar (hides drawers while open)
            if let pick = controller.selectedPick, !controller.cockpit.zenMode {
                VStack(spacing: 8) {
                    Spacer(minLength: 0)
                    if !pick.isAvatar && !pick.isHudPrim {
                        gizmoToolbar()
                            .padding(.horizontal, 16)
                    }
                    pickActionCard(for: pick)
                        .padding(.horizontal, 16)
                        .padding(.bottom, effectiveBottomClearance + 64)
                }
            }

            // Bottom controls: Movement pad (BottomStart) + Cam/Hover/Fly/HUD cluster (BottomEnd)
            // G-528-1 (mirror cycle 663): the row spans the solved
            // bottom slots — movementPadBounds / actionClusterBounds
            // from live viewport, safe areas, pad style, seated /
            // flying and worn-HUD inputs. The spacer keeps at
            // least the solved horizontal gap between the slots,
            // and only on narrow viewports, where the solved
            // gap cannot carry the row padding, are the pad /
            // cluster capped at
            // their solved widths (+ their own 12 pt padding),
            // anchored to their safe-area edges so neither slides
            // under a landscape notch. Degenerate geometry keeps
            // the previous uncapped row.
            if hudGatePlan.showMovementPad
                || hudGatePlan.showActionCluster {
                GeometryReader { proxy in
                    let caps = bottomSlotCaps(proxy: proxy)
                    VStack {
                        Spacer(minLength: 0)
                        HStack(alignment: .bottom, spacing: 8) {
                            if hudGatePlan.showMovementPad {
                                WorldMovementPad(
                                    bottomClearance: effectiveBottomClearance,
                                    hardwareInputActive: renderingSettingsStore.worldInputController.axes.hardwareActive,
                                    joystickHorizontalMode: MovementPreferences.horizontalMode()
                                )
                                .frame(maxWidth: caps.pad, alignment: .leading)
                            }
                            Spacer(minLength: caps.gap)
                            if hudGatePlan.showActionCluster {
                                WorldBottomEndCluster(
                                    state: $controller.bottomEnd,
                                    actions: bottomEndActions
                                )
                                .frame(maxWidth: caps.action, alignment: .trailing)
                                .padding(.bottom, max(effectiveBottomClearance - 12, 0))
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }

            // Bottom-center seated Stand band (G-528-1, mirror
            // cycle 664): the solved standButtonBounds place a
            // 128x48 pt Stand button above both bottom clusters
            // (compact) or at the bottom clearance (wide), in
            // addition to the cockpit Stand pill. Same stand-up
            // action as the pill; hidden in Zen like the other
            // bottom controls. Degenerate geometry falls back
            // to the solver's own 128 pt width at the effective
            // bottom clearance, never a guessed position.
            if !controller.cockpit.zenMode, controller.cockpit.isSeated {
                GeometryReader { proxy in
                    let slot = standSlot(proxy: proxy)
                    VStack {
                        Spacer(minLength: 0)
                        HStack {
                            Spacer(minLength: 0)
                            Button {
                                standUp()
                            } label: {
                                Label(L10n.Shell.Ui.stand.key, systemImage: "chair")
                                    .linkpointFont(.body, weight: .semibold)
                                    .frame(width: slot.width, height: 48)
                            }
                            .buttonStyle(.borderedProminent)
                            .accessibilityLabel(L10n.Shell.TextMode.standUp.key)
                            .accessibilityIdentifier("world_stand_up_bottom_button")
                            Spacer(minLength: 0)
                        }
                        .offset(x: slot.centerOffset)
                        .padding(.bottom, slot.bottomPadding)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }

            if HudLoupeGeometryPolicy.shouldShowMacroStrip(
                hudLoupeVisibilityInput,
                stripExpanded: hudMacroStripExpanded
            ) {
                GeometryReader { proxy in
                    let isCompact = proxy.size.width < 600
                    let stripBottom = WorldHudSlotLayout.macroStripBottomPadding(
                        chatBarClearance: Double(effectiveBottomClearance),
                        isSeated: controller.cockpit.isSeated,
                        isCompactWidth: isCompact
                    )
                    let stripMaxWidth = WorldHudSlotLayout.macroStripMaxWidth(
                        viewportWidth: Double(proxy.size.width)
                    )
                    VStack {
                        Spacer(minLength: 0)
                        HudMacroStripOverlayView(
                            macros: savedHudMacros.filter(\.pinned),
                            canShowHuds: !controller.bottomEnd.rlvaHudHidden && !hideWornHudsLive,
                            recordModeEnabled: hudRecordMacroModeEnabled,
                            onTriggerMacro: { macro in
                                _ = triggerHudMacro(macro)
                            },
                            onDeleteMacro: { macro in
                                savedHudMacros = HudTapMacroStore.remove(id: macro.id)
                                controller.bottomEnd.hudMacroCount = savedHudMacros.count
                            },
                            onToggleRecordMode: {
                                toggleHudRecordMacroMode()
                            },
                            onCollapse: {
                                setHudMacroStripVisible(false)
                            }
                        )
                        .frame(maxWidth: CGFloat(stripMaxWidth))
                        .padding(.bottom, CGFloat(stripBottom))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }

            // Bottom-center local chat bar (hidden in Zen or snapshot capture).
            // G-528-1 (mirror cycle 662): width caps at the solved
            // bottom-slot chatBarBounds (680 pt cap, safe-area
            // leading/trailing clamp for landscape notch / home
            // indicator), solved from live seated/flying inputs.
            // Degenerate geometry falls back to the chat bar's own
            // 680 pt cap, never a guessed width.
            if isChatBarVisible {
                GeometryReader { proxy in
                    VStack {
                        Spacer(minLength: 0)
                        WorldChatBar(
                            onTextInputFocusChanged: { focused in
                                controller.focusController?.textInputFocused = focused
                            },
                            onMessageSent: {
                                controller.focusController?.requestViewportFocus(clearTextInput: true)
                            }
                        )
                        .frame(maxWidth: chatBarSlotMaxWidth(proxy: proxy))
                        .padding(.horizontal, 12)
                        .padding(.bottom, 8)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }

            if shouldShowWorldControlsOverlay {
                WorldControlsOverlayView(
                    bottomClearance: effectiveBottomClearance
                ) {
                    worldControlsOverlayDismissed = true
                    worldControlsOverlayCompleted = true
                    lifecycleStore.markWorldControlsOverlayCompleted()
                }
            }
        }
        .padding(.top, hudExtraInsets.top)
        .padding(.bottom, hudExtraInsets.bottom)
        .padding(.leading, hudExtraInsets.leading)
        .padding(.trailing, hudExtraInsets.trailing)
    }

    /// Pencil squeeze primary action (session 1443,
    /// G-702-1): opens the selected pick's Inspect
    /// sheet, the same contextual sheet the pick
    /// card's Inspect button opens, resolved the same
    /// way. No pick (or Zen), no sheet: squeeze never
    /// invents a target.
    private func openSelectedPickInspect() {
        guard let pick = controller.selectedPick else {
            return
        }
        guard !controller.cockpit.zenMode else {
            return
        }
        inspectedObjectFocus = .overview
        if pick.fullId != nil {
            inspectedObject = WorldViewportActionCoordinator
                .inspectObject(for: pick)
        } else {
            inspectedObject = WorldPickActionResolver.resolve(
                pick: pick,
                nearbyObjects: commerceInventoryStore.nearbyObjects()
            ).object
        }
    }

    @ViewBuilder
    private func worldRenderStatsHudOverlay(surface: RenderStatsHudSurface) -> some View {
        TimelineView(.periodic(from: .now, by: 1.0)) { context in
            let nowMs = Int64(context.date.timeIntervalSince1970 * 1_000.0)
            let sceneSnap = renderingSettingsStore.sceneDiagnostics
            let simSnap = renderingSettingsStore.simTelemetrySnapshot
            let lastUpdateText = simSnap.flatMap {
                formattedSimStatsLastUpdateText(updatedAtMs: $0.updatedAtMs, locale: locale)
            }
            let plan = SharedStateSimStatsPolicy.simStatsFreshnessPlan(
                snapshot: simSnap,
                nowMs: nowMs,
                lastUpdateText: lastUpdateText
            )
            let isLive = plan.colourRole == .ok
            let statusColor = isLive ? theme.extra.ok.color : theme.extra.mutedOnSurface.color
            let valueColor = isLive ? theme.scheme.onSurface.color : theme.extra.mutedOnSurface.color
            let localStrip = sceneSnap?.statsStrip
                ?? "[\(renderingSettingsStore.renderBackend.shortLabel)] —"
            let simCompact = RenderStatsHudPolicy.compactTelemetrySummary(
                snapshot: simSnap,
                nowMs: nowMs
            )
            let lagSnapshot = LagMeterPolicy.evaluate(
                sceneDiagnostics: sceneSnap,
                simTelemetry: simSnap,
                nowMs: nowMs,
                thermalState: ProcessInfo.processInfo.thermalState
            )
            let lagRows = [lagSnapshot.client, lagSnapshot.network, lagSnapshot.server]
            let showRawTelemetry = statsHudExpanded || surface == .performanceMonitorOverlay
            let lagSummary = LagMeterPolicy.accessibilitySummary(
                snapshot: lagSnapshot,
                expanded: showRawTelemetry,
                localStrip: localStrip,
                simCompact: simCompact
            )
            let lagHint = LagMeterPolicy.toggleAccessibilityHint(expanded: statsHudExpanded)

            Button {
                statsHudExpanded.toggle()
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(lagRows) { row in
                        let rowColor = lagMeterSeverityColor(row.severity)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(rowColor)
                                    .frame(width: 8, height: 8)
                                    .accessibilityHidden(true)
                                Text(row.label)
                                    .linkpointFont(.caption2, weight: .semibold)
                                    .foregroundStyle(theme.scheme.onSurface.color)
                                    .lineLimit(1)
                                Spacer(minLength: 8)
                                Text(row.severity.statusLabel)
                                    .linkpointFont(.caption2, weight: .semibold)
                                    .foregroundStyle(rowColor)
                                    .lineLimit(1)
                            }

                            if statsHudExpanded {
                                Text(row.cause)
                                    .linkpointFont(.caption2)
                                    .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                                    .lineLimit(2)
                                    .padding(.leading, 14)
                            }
                        }
                    }

                    if showRawTelemetry {
                        Divider()
                            .overlay(theme.scheme.outlineVariant.color.opacity(0.5))

                        HStack(spacing: 6) {
                            Circle()
                                .fill(statusColor)
                                .frame(width: 7, height: 7)
                                .accessibilityHidden(true)
                            Text(localStrip)
                                .linkpointMonospacedFont(.caption2, weight: .semibold)
                                .foregroundStyle(theme.scheme.onSurface.color)
                                .lineLimit(1)
                        }

                        Text(simCompact)
                            .linkpointMonospacedFont(.caption2)
                            .foregroundStyle(valueColor)
                            .lineLimit(1)

                        if surface == .performanceMonitorOverlay {
                            let ft = sceneSnap?.frameTelemetry
                            let hasPacingSamples = (ft?.sampleCount ?? 0) > 0
                            let p50Text = (hasPacingSamples && (ft?.p50FrameMs ?? 0) > 0)
                                ? String(format: "%.1fms", ft?.p50FrameMs ?? 0) : "—"
                            let p95Text = (hasPacingSamples && (ft?.p95FrameMs ?? 0) > 0)
                                ? String(format: "%.1fms", ft?.p95FrameMs ?? 0) : "—"
                            let p99Text = (hasPacingSamples && (ft?.p99FrameMs ?? 0) > 0)
                                ? String(format: "%.1fms", ft?.p99FrameMs ?? 0) : "—"
                            let jankText = hasPacingSamples
                                ? "\(ft?.jankFrames ?? 0)/\(ft?.sampleCount ?? 0)" : "—"

                            Text(
                                L10n.Shell.Diagnostics.perfPacingRow.formatted(
                                    in: locale,
                                    values: [
                                        "p50": p50Text,
                                        "p95": p95Text,
                                        "p99": p99Text,
                                        "jank": jankText,
                                    ]
                                )
                            )
                            .linkpointMonospacedFont(.caption2)
                            .foregroundStyle(theme.scheme.onSurface.color)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                            .accessibilityIdentifier("world_perf_overlay_pacing_row")

                            let hasPhaseSamples = hasPacingSamples
                                || (ft?.syncPhaseMs ?? 0) > 0
                                || (ft?.avatarSkinPhaseMs ?? 0) > 0
                                || (ft?.uiPhaseMs ?? 0) > 0
                                || (ft?.swapPhaseMs ?? 0) > 0
                            let syncText = hasPhaseSamples ? String(format: "%.1fms", ft?.syncPhaseMs ?? 0) : "—"
                            let skinText = hasPhaseSamples ? String(format: "%.1fms", ft?.avatarSkinPhaseMs ?? 0) : "—"
                            let uiText = hasPhaseSamples ? String(format: "%.1fms", ft?.uiPhaseMs ?? 0) : "—"
                            let swapText = hasPhaseSamples ? String(format: "%.1fms", ft?.swapPhaseMs ?? 0) : "—"

                            Text(
                                L10n.Shell.Diagnostics.perfPhasesRow.formatted(
                                    in: locale,
                                    values: [
                                        "sync": syncText,
                                        "skin": skinText,
                                        "ui": uiText,
                                        "swap": swapText,
                                    ]
                                )
                            )
                            .linkpointMonospacedFont(.caption2)
                            .foregroundStyle(theme.extra.mutedOnSurface.color)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                            .accessibilityIdentifier("world_perf_overlay_phases_row")

                            let hasDrawLoad = hasPacingSamples
                                || (ft?.drawCalls ?? 0) > 0
                                || (ft?.triangleCount ?? 0) > 0
                            let drawsText = hasDrawLoad ? "\(ft?.drawCalls ?? 0)" : "—"
                            let kTrisText = hasDrawLoad ? String(format: "%.1f", ft?.kTris ?? 0) : "—"

                            Text(
                                L10n.Shell.Diagnostics.perfDrawLoadRow.formatted(
                                    in: locale,
                                    values: [
                                        "draws": drawsText,
                                        "ktris": kTrisText,
                                    ]
                                )
                            )
                            .linkpointMonospacedFont(.caption2)
                            .foregroundStyle(theme.scheme.onSurface.color)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                            .accessibilityIdentifier("world_perf_overlay_draw_load_row")

                            let trackedGpuMb = (ft?.trackedGpuMemoryMb ?? 0) > 0
                                ? (ft?.trackedGpuMemoryMb ?? 0)
                                : (sceneSnap?.vramUsedMb ?? 0)
                            let texMbText = "\(ft?.textureMemoryMb ?? 0)"
                            let geoMbText = "\(ft?.geometryMemoryMb ?? 0)"
                            let shdMbText = "\(ft?.shadowBufferMemoryMb ?? 0)"
                            let footprintText = (ft?.totalPssMb ?? FramePerformanceTelemetry.unmeasuredPssMb) >= 0
                                ? "\(ft?.totalPssMb ?? 0)MB" : "—"

                            Text(
                                L10n.Shell.Diagnostics.perfMemoryRow.formatted(
                                    in: locale,
                                    values: [
                                        "gpu": "\(trackedGpuMb)",
                                        "tex": texMbText,
                                        "geo": geoMbText,
                                        "shd": shdMbText,
                                        "footprint": footprintText,
                                    ]
                                )
                            )
                            .linkpointMonospacedFont(.caption2)
                            .foregroundStyle(theme.extra.mutedOnSurface.color)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                            .accessibilityIdentifier("world_perf_overlay_memory_row")

                            if let sceneSnap {
                                Text(
                                    L10n.Shell.Diagnostics.sceneStatsSummary.formatted(
                                        in: locale,
                                        values: [
                                            "drawn": "\(sceneSnap.drawn)",
                                            "total": "\(sceneSnap.objectsInRegion)",
                                            "culled": "\(sceneSnap.culled)",
                                            "avatars": "\(sceneSnap.avatars)",
                                            "vram": "\(sceneSnap.vramUsedMb)",
                                        ]
                                    )
                                )
                                .linkpointMonospacedFont(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            }
                            Text(plan.statusLine)
                                .linkpointFont(.caption2, weight: isLive ? .semibold : .regular)
                                .foregroundStyle(statusColor)
                                .lineLimit(2)
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .fill(
                            reduceTransparency
                                ? theme.scheme.surfaceContainerHigh.color
                                : theme.scheme.surfaceContainerHigh.color.opacity(0.88)
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(theme.scheme.outlineVariant.color.opacity(0.5), lineWidth: 1)
                )
            }
            .buttonStyle(.linkpointFocusable)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(lagSummary)
            .accessibilityHint(lagHint)
            .accessibilityIdentifier(RenderStatsHudPolicy.overlayIdentifier)
        }
    }

    private func lagMeterSeverityColor(_ severity: LagMeterSeverity) -> Color {
        switch severity {
        case .good:
            return theme.extra.ok.color
        case .warning:
            return theme.extra.warn.color
        case .critical:
            return theme.scheme.error.color
        case .stale:
            return theme.extra.mutedOnSurface.color
        }
    }

    /// Sit on the ground via `CommerceInventoryStore`, surfacing any RLVa
    /// restriction notice without forcing `isSeated` when blocked.
    private func sitOnGround() {
        commerceInventoryStore.sitOnGround()
        if let notice = commerceInventoryStore.rlvaSitBlockedNotice {
            controller.buildStatusMessage = notice
        } else {
            controller.dismissPick()
        }
    }

    /// Stand up from a seated pose: the one action behind
    /// both the cockpit Stand pill and the bottom-center
    /// Stand band (mirror cycle 664).
    private func standUp() {
        commerceInventoryStore.standUp()
        (controller.engine as? BaseWorldRenderEngine)?.clearSitCameraForSceneReconnect()
        renderingSettingsStore.movementLocomotion.isSeated = false
        controller.cockpit.isSeated = false
    }

    /// Solved bottom-slot Stand band (G-528-1, mirror
    /// cycle 664): `HudMeasuredSlotLayout.solveBottomSlots`
    /// standButtonBounds width / centre and
    /// standButtonBottomPadding for this viewport and its
    /// safe areas, with live pad-style / flying / worn-HUD /
    /// chat inputs, in the same proxy coordinates the
    /// cycle 662/663 consumers solve in. The bottom padding
    /// drops the bottom safe-area inset the solver already
    /// counted, so the band sits the solved distance from
    /// the full-viewport bottom, above the home indicator.
    /// Falls back to the solver's
    /// 128 pt width at the effective bottom clearance when
    /// the solver returns no usable bounds.
    private func standSlot(proxy: GeometryProxy)
        -> (width: CGFloat, centerOffset: CGFloat, bottomPadding: CGFloat) {
        let fallback = (width: CGFloat(128), centerOffset: CGFloat(0),
                        bottomPadding: effectiveBottomClearance)
        let width = Double(proxy.size.width)
        guard width.isFinite, width > 0 else { return fallback }
        let slots = HudMeasuredSlotLayout.solveBottomSlots(
            viewportWidth: width,
            viewportHeight: Double(proxy.size.height),
            safeAreaBottom: Double(proxy.safeAreaInsets.bottom),
            safeAreaLeading: Double(proxy.safeAreaInsets.leading),
            safeAreaTrailing: Double(proxy.safeAreaInsets.trailing),
            useDpad: renderingSettingsStore.movementControlStyle == .dpad,
            isSeated: true,
            isFlying: renderingSettingsStore.quickPrefsIsFlying,
            hasWornHud: !controller.bottomEnd.wornHuds.isEmpty,
            chatBarVisible: isChatBarVisible
        )
        guard let bounds = slots.standButtonBounds,
              bounds.width.isFinite, bounds.width > 0,
              slots.standButtonBottomPadding.isFinite else {
            return fallback
        }
        let centerOffset = bounds.left + bounds.width / 2 - width / 2
        let bottomPadding = max(
            slots.standButtonBottomPadding
                - Double(proxy.safeAreaInsets.bottom),
            8
        )
        return (CGFloat(bounds.width), CGFloat(centerOffset),
                CGFloat(bottomPadding))
    }

    /// Solved bottom-slot chat-bar width (G-528-1, mirror
    /// cycle 662): `HudMeasuredSlotLayout.solveBottomSlots`
    /// chatBarBounds width for this viewport and its safe
    /// areas, with live seated/flying inputs. Falls back to
    /// the chat bar geometry cap when the solver returns no
    /// usable bounds.
    private func chatBarSlotMaxWidth(proxy: GeometryProxy) -> CGFloat {
        let slots = HudMeasuredSlotLayout.solveBottomSlots(
            viewportWidth: Double(proxy.size.width),
            viewportHeight: Double(proxy.size.height),
            safeAreaBottom: Double(proxy.safeAreaInsets.bottom),
            safeAreaLeading: Double(proxy.safeAreaInsets.leading),
            safeAreaTrailing: Double(proxy.safeAreaInsets.trailing),
            isSeated: controller.cockpit.isSeated,
            isFlying: renderingSettingsStore.quickPrefsIsFlying,
            chatBarVisible: true
        )
        guard let bounds = slots.chatBarBounds else {
            return WorldChatBarGeometry.maxWidth
        }
        let width = bounds.right - bounds.left
        return width.isFinite && width > 0
            ? min(CGFloat(width), WorldChatBarGeometry.maxWidth)
            : WorldChatBarGeometry.maxWidth
    }

    /// Solved bottom-slot pad / action caps (G-528-1, mirror
    /// cycle 663). `gap` is the solved horizontal separation
    /// between movementPadBounds and actionClusterBounds,
    /// floored at the row spacing and capped at the viewport
    /// width. `pad` / `action` caps apply only when the
    /// solved gap cannot carry the row's padding + spacing
    /// (72 pt) — narrow viewports where the uncapped row
    /// would overflow; otherwise nil (uncapped, the
    /// pre-663 layout). Each cap adds the view's own 12 pt
    /// padding on both sides to the solved content width.
    private func bottomSlotCaps(proxy: GeometryProxy)
        -> (pad: CGFloat?, action: CGFloat?, gap: CGFloat) {
        let width = Double(proxy.size.width)
        guard width.isFinite, width > 0 else { return (nil, nil, 8) }
        let slots = HudMeasuredSlotLayout.solveBottomSlots(
            viewportWidth: width,
            viewportHeight: Double(proxy.size.height),
            safeAreaBottom: Double(proxy.safeAreaInsets.bottom),
            safeAreaLeading: Double(proxy.safeAreaInsets.leading),
            safeAreaTrailing: Double(proxy.safeAreaInsets.trailing),
            useDpad: renderingSettingsStore.movementControlStyle == .dpad,
            isSeated: controller.cockpit.isSeated,
            isFlying: renderingSettingsStore.quickPrefsIsFlying,
            hasWornHud: !controller.bottomEnd.wornHuds.isEmpty,
            chatBarVisible: isChatBarVisible
        )
        let pad = slots.movementPadBounds
        let action = slots.actionClusterBounds
        // Solved gap is content-to-content; the row also
        // carries each view's 12 pt padding (24 + 24) and
        // two 8 pt spacings, so subtract those 64 pt or the
        // row overflows the viewport on wide screens.
        let gap = min(max(action.left - pad.right - 64, 8), width)
        guard action.left - pad.right < 72 else {
            return (nil, nil, CGFloat(gap))
        }
        let padCap = pad.width > 0 ? CGFloat(pad.width) + 24 : nil
        let actionCap = action.width > 0 ? CGFloat(action.width) + 24 : nil
        return (padCap, actionCap, CGFloat(gap))
    }

    private var bottomEndActions: WorldBottomEndActions {
        WorldBottomEndActions(
            onZoomBy: { deltaMeters in
                controller.engine?.zoomCamera(deltaMeters: deltaMeters)
                controller.syncCameraDistanceFromEngine()
            },
            onSetHoverHeight: { height, syncImmediately in
                renderingSettingsStore.setQuickPrefsHoverHeight(height, syncImmediately: syncImmediately)
                controller.engine?.hoverHeight = renderingSettingsStore.quickPrefsHoverHeight
                controller.bottomEnd.localHoverHeight = renderingSettingsStore.quickPrefsHoverHeight
            },
            onToggleFly: { nextFly in
                renderingSettingsStore.setQuickPrefsFlying(nextFly)
                controller.engine?.isFlying = nextFly
                controller.bottomEnd.isFlying = nextFly
                if !nextFly {
                    var pressed = renderingSettingsStore.movementPressedButtonsState
                    pressed.up = false
                    pressed.down = false
                    renderingSettingsStore.noteMovementPadPressed(pressed)
                }
            },
            onFlyStep: { direction in
                renderingSettingsStore.movementTapStep(.up, direction: direction)
            },
            onFlyPressedChanged: { up, down in
                var pressed = renderingSettingsStore.movementPressedButtonsState
                if let up { pressed.up = up }
                if let down { pressed.down = down }
                renderingSettingsStore.noteMovementPadPressed(pressed)
            },
            onHudScaleBy: { delta in
                controller.engine?.adjustHudScale(delta: delta)
            },
            onResetHudLayout: {
                controller.engine?.resetHudLayout()
            },
            onSelectHud: { localId in
                controller.engine?.selectHud(localId: localId)
                controller.syncBottomEndHudState()
            },
            onBringHudToFront: { localId in
                controller.engine?.bringHudToFront(localId: localId)
                controller.syncBottomEndHudState()
            },
            onSetShowAllHuds: { show in
                controller.engine?.setShowAllHuds(show)
                controller.syncBottomEndHudState()
            },
            onSetUserHudHidden: { hidden in
                setUserWornHudsHidden(hidden)
            },
            onToggleHudLoupeMode: {
                toggleHudLoupeMode()
            },
            onToggleHudRecordMacroMode: {
                toggleHudRecordMacroMode()
            },
            onToggleHudMacroStrip: {
                setHudMacroStripVisible(!hudMacroStripExpanded)
            },
            onSitOnGround: { sitOnGround() },
            onStandUp: { standUp() }
        )
    }

    private func setUserWornHudsHidden(_ hidden: Bool) {
        if RlvaUiGateDecision.decide(store: commerceInventoryStore.rlvaRestrictions).hudHidden {
            controller.buildStatusIsError = true
            controller.buildStatusMessage = L10n.Shell.Rlva.hudHiddenNotice.localized(in: locale)
            return
        }
        hideWornHudsLive = hidden
        controller.engine?.setHudSuppressedByUser(hidden)
        controller.bottomEnd.userHudHidden = hidden
        controller.refreshHudHoverLabels()
    }

    /// RLVa touch gate (sessions 1473-1474, reach limit
    /// session 1531): HUD prims follow
    /// `@showhud`/`@touchhud`/`@touchall` with per-HUD
    /// exceptions; world objects follow `@touchall`, then
    /// the `@fartouch` reach limit against the pick
    /// distance. Blocked touches surface the notice banner
    /// and never reach the wire.
    private func touchBlockedNotice(for pick: WorldPickResult) -> String? {
        if pick.isHudPrim {
            return RlvaUiGateDecision.hudTouchBlockedNotice(
                store: commerceInventoryStore.rlvaRestrictions,
                hudObjectId: pick.fullId,
                locale: locale
            )
        }
        if let notice = RlvaUiGateDecision.worldTouchBlockedNotice(
            store: commerceInventoryStore.rlvaRestrictions,
            locale: locale
        ) {
            return notice
        }
        return RlvaUiGateDecision.farTouchBlockedNotice(
            maxTouchMeters: commerceInventoryStore.rlvaRestrictions
                .maxTouchDistanceMeters(),
            distanceMeters: pick.distanceMeters,
            isHudOrSelfAttached: false,
            locale: locale
        )
    }

    private func activateHudPrim(_ pick: WorldPickResult) {
        if let notice = touchBlockedNotice(for: pick) {
            controller.buildStatusIsError = true
            controller.buildStatusMessage = notice
            return
        }
        if let hudRootLocalId = pick.hudRootLocalId {
            controller.engine?.bringHudToFront(localId: hudRootLocalId)
            controller.syncBottomEndHudState()
        }
        let touchPosition = pick.hudTouchPosition.map { ($0.x, $0.y, $0.z) }
        commerceInventoryStore.touchObject(
            localId: pick.localId,
            face: pick.face,
            uv: (pick.uv.x, pick.uv.y),
            st: (pick.st.x, pick.st.y),
            position: touchPosition
        )
    }

    // MARK: - 4x HUD Precision Loupe & Tap Macros

    private var hudLoupeVisibilityInput: HudLoupeVisibilityInput {
        HudLoupeVisibilityInput(
            zenMode: controller.cockpit.zenMode,
            suppressedForSnapshot: suppressWornHudsForSnapshot || suppressInterfaceUIForSnapshot,
            suppressedByMouselook: controller.bottomEnd.mouselookHudHidden,
            suppressedByRlva: controller.bottomEnd.rlvaHudHidden
                || RlvaUiGateDecision.decide(store: commerceInventoryStore.rlvaRestrictions).hudHidden,
            suppressedByUser: hideWornHudsLive,
            stereoPreviewEnabled: controller.engine?.stereoPreviewEnabled ?? false,
            visibleHudCount: controller.bottomEnd.visibleHudIds.count,
            wornHudCount: controller.bottomEnd.wornHuds.count
        )
    }

    private var hudLoupeLongPressGesture: some Gesture {
        LongPressGesture(minimumDuration: 0.35)
            .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .local))
            .onChanged { value in
                switch value {
                case .first(true):
                    break
                case .second(true, let drag):
                    guard let location = drag?.location else { return }
                    if !hudLoupeActive {
                        beginHudLoupeSession(at: location)
                    } else {
                        hudLoupeReticlePoint = location
                    }
                default:
                    break
                }
            }
            .onEnded { value in
                if case .second(true, let drag) = value, hudLoupeActive {
                    let finalPoint = drag?.location ?? hudLoupeReticlePoint
                    commitHudLoupeSession(at: finalPoint)
                } else if hudLoupeActive {
                    cancelHudLoupeSession()
                }
            }
    }

    private var hudLoupeDirectDragGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { value in
                if !hudLoupeActive {
                    beginHudLoupeSession(at: value.location)
                } else {
                    hudLoupeReticlePoint = value.location
                }
            }
            .onEnded { value in
                if hudLoupeActive {
                    commitHudLoupeSession(at: value.location)
                }
            }
    }

    private func toggleHudLoupeMode() {
        let next = !hudLoupeModeEnabled
        hudLoupeModeEnabled = next
        controller.bottomEnd.hudLoupeModeEnabled = next
        if !next {
            cancelHudLoupeSession()
        } else {
            LinkpointAccessibilityAnnouncer.announcePolite(
                L10n.World.hudLoupeActivatedNotice.localized(in: locale)
            )
        }
    }

    private func toggleHudRecordMacroMode() {
        let next = !hudRecordMacroModeEnabled
        hudRecordMacroModeEnabled = next
        hudLoupePinOnRelease = next
        controller.bottomEnd.hudRecordMacroModeEnabled = next
        if next {
            setHudMacroStripVisible(true)
        }
    }

    private func setHudMacroStripVisible(_ visible: Bool) {
        hudMacroStripExpanded = visible
        controller.bottomEnd.hudMacroStripVisible = visible
    }

    private func beginHudLoupeSession(at point: CGPoint) {
        guard HudLoupeGeometryPolicy.canActivateLoupe(hudLoupeVisibilityInput),
              let engine = controller.engine else {
            return
        }
        let vp = SIMD2<Float>(
            Float(max(controller.viewportSize.width, 1)),
            Float(max(controller.viewportSize.height, 1))
        )
        let pt = SIMD2<Float>(Float(point.x), Float(point.y))
        guard hudLoupeModeEnabled || hudRecordMacroModeEnabled
            || (engine.pickObject(at: pt, viewportSize: vp)?.isHudPrim == true) else {
            return
        }
        hudLoupeReticlePoint = point
        hudLoupePinOnRelease = hudRecordMacroModeEnabled
        hudLoupeActive = true
        LinkpointAccessibilityAnnouncer.announcePolite(
            L10n.World.hudLoupeActivatedNotice.localized(in: locale)
        )
        hudLoupeCaptureTask?.cancel()
        hudLoupeCaptureTask = Task { @MainActor in
            #if canImport(UIKit)
                if let image = await captureFrozenViewportFrame(hideHud: false) {
                    hudLoupeSnapshot = HudLoupeSnapshotImage(uiImage: image)
                }
            #elseif canImport(AppKit)
                if let image = await captureFrozenViewportFrame(hideHud: false) {
                    hudLoupeSnapshot = HudLoupeSnapshotImage(nsImage: image)
                }
            #endif
        }
    }

    private func cancelHudLoupeSession() {
        hudLoupeCaptureTask?.cancel()
        hudLoupeCaptureTask = nil
        hudLoupeActive = false
        hudLoupeSnapshot = nil
    }

    private func commitHudLoupeSession(at point: CGPoint) {
        let shouldPin = hudLoupePinOnRelease || hudRecordMacroModeEnabled
        cancelHudLoupeSession()
        guard HudLoupeGeometryPolicy.canActivateLoupe(hudLoupeVisibilityInput),
              let engine = controller.engine else {
            return
        }
        let vp = SIMD2<Float>(
            Float(max(controller.viewportSize.width, 1)),
            Float(max(controller.viewportSize.height, 1))
        )
        let pt = SIMD2<Float>(Float(point.x), Float(point.y))
        guard let hit = engine.pickObject(at: pt, viewportSize: vp), hit.isHudPrim else {
            return
        }
        if shouldPin {
            if let notice = touchBlockedNotice(for: hit) {
                controller.buildStatusIsError = true
                controller.buildStatusMessage = notice
                LinkpointAccessibilityAnnouncer.announcePolite(notice)
                return
            }
            let rootId = hit.hudRootLocalId ?? hit.localId
            let rootPrim = engine.hudPrims.first { $0.localId == rootId }
            let hudLabel = rootPrim?.name.isEmpty == false ? (rootPrim?.name ?? hit.label) : hit.label
            let touchPos = hit.hudTouchPosition ?? hit.worldPosition
            let capture = HudTapMacroCaptureInput(
                hudRootLocalId: rootId,
                targetLocalId: hit.localId,
                faceIndex: hit.face,
                hitPosition: HudTapMacroVec3(touchPos),
                uv: HudTapMacroVec3(x: hit.uv.x, y: hit.uv.y, z: 0),
                st: HudTapMacroVec3(x: hit.st.x, y: hit.st.y, z: 0),
                normal: .zero,
                binormal: .zero,
                fallbackHudLabel: hudLabel,
                fallbackAttachItemId: rootPrim?.attachItemId,
                fallbackRootFullId: rootPrim?.fullId
            )
            pendingMacroCapture = (
                capture: capture,
                hudLabel: hudLabel,
                suggestedLabel: hit.label.isEmpty ? hudLabel : hit.label
            )
            hudRecordMacroModeEnabled = false
            controller.bottomEnd.hudRecordMacroModeEnabled = false
            return
        }
        activateHudPrim(hit)
    }

    private func savePendingHudMacro(capture: HudTapMacroCaptureInput, label: String) {
        let candidates = currentHudMacroCandidates()
        let rlvaStore = commerceInventoryStore.rlvaRestrictions
        let macro = HudTapMacroResolver.captureFromHit(
            capture,
            wornPrims: candidates,
            label: label,
            canShowHud: { !RlvaUiGateDecision.decide(store: rlvaStore).hudHidden },
            canTouchHud: { rootId in
                RlvaUiGateDecision.hudTouchBlockedNotice(
                    store: rlvaStore,
                    hudObjectId: rootId,
                    locale: locale
                ) == nil
            }
        )
        guard let macro else {
            let notice = L10n.World.hudMacroSaveFailedNotice.localized(in: locale)
            controller.buildStatusIsError = true
            controller.buildStatusMessage = notice
            LinkpointAccessibilityAnnouncer.announcePolite(notice)
            return
        }
        savedHudMacros = HudTapMacroStore.upsert(macro)
        controller.bottomEnd.hudMacroCount = savedHudMacros.count
        setHudMacroStripVisible(true)
        let savedNotice = L10n.World.hudMacroSavedNotice.formatted(in: locale, ["name": macro.label])
        controller.buildStatusIsError = false
        controller.buildStatusMessage = savedNotice
        LinkpointAccessibilityAnnouncer.announcePolite(savedNotice)
    }

    private func currentHudMacroCandidates() -> [HudTapMacroPrimCandidate] {
        guard let engine = controller.engine else { return [] }
        let rootIds = Set(controller.bottomEnd.wornHuds.map(\.localId))
        return engine.hudPrims.map { prim in
            HudTapMacroPrimCandidate(
                prim: prim,
                isHudRoot: rootIds.contains(prim.localId) || prim.parentId == 0
            )
        }
    }

    private func triggerHudMacro(id: String?, label: String?) -> HudTapMacroTriggerResult {
        guard let macro = HudTapMacroStore.find(id: id, label: label) else {
            let notice = L10n.World.hudMacroNotFoundNotice.localized(in: locale)
            controller.buildStatusIsError = true
            controller.buildStatusMessage = notice
            LinkpointAccessibilityAnnouncer.announcePolite(notice)
            return .failure(macroId: id, macroLabel: label, message: notice)
        }
        return triggerHudMacro(macro)
    }

    private func triggerHudMacro(_ macro: HudTapMacro) -> HudTapMacroTriggerResult {
        let rlvaStore = commerceInventoryStore.rlvaRestrictions
        let resolution = HudTapMacroResolver.resolve(
            macro: macro,
            wornPrims: currentHudMacroCandidates(),
            canShowHud: { !RlvaUiGateDecision.decide(store: rlvaStore).hudHidden },
            canTouchHud: { rootId in
                RlvaUiGateDecision.hudTouchBlockedNotice(
                    store: rlvaStore,
                    hudObjectId: rootId,
                    locale: locale
                ) == nil
            }
        )
        switch resolution {
        case .resolved(let payload):
            controller.engine?.bringHudToFront(localId: payload.rootLocalId)
            controller.syncBottomEndHudState()
            commerceInventoryStore.touchObject(
                localId: payload.targetLocalId,
                face: payload.faceIndex,
                uv: (payload.uv.x, payload.uv.y),
                st: (payload.st.x, payload.st.y),
                position: (payload.hitPosition.x, payload.hitPosition.y, payload.hitPosition.z)
            )
            let message = L10n.World.hudMacroTriggeredNotice.formatted(in: locale, ["name": macro.label])
            controller.buildStatusIsError = false
            controller.buildStatusMessage = message
            LinkpointAccessibilityAnnouncer.announcePolite(message)
            return .success(macro: macro, strategy: payload.matchStrategy, message: message)

        case .blockedByRlva(let hudHidden):
            let notice = hudHidden
                ? L10n.Shell.Rlva.hudHiddenNotice.localized(in: locale)
                : (RlvaUiGateDecision.hudTouchBlockedNotice(
                    store: rlvaStore,
                    hudObjectId: nil,
                    locale: locale
                ) ?? L10n.World.hudMacroRlvaBlockedNotice.localized(in: locale))
            controller.buildStatusIsError = true
            controller.buildStatusMessage = notice
            LinkpointAccessibilityAnnouncer.announcePolite(notice)
            return .failure(
                macroId: macro.id,
                macroLabel: macro.label,
                blockedByRlva: true,
                hudHiddenByRlva: hudHidden,
                message: notice
            )

        case .hudNotWorn(let hudLabel):
            let notice = L10n.World.hudMacroNotWornNotice.formatted(in: locale, ["hud": hudLabel])
            controller.buildStatusIsError = true
            controller.buildStatusMessage = notice
            LinkpointAccessibilityAnnouncer.announcePolite(notice)
            return .failure(macroId: macro.id, macroLabel: macro.label, message: notice)

        case .childPrimNotFound(let macroLabel):
            let notice = L10n.World.hudMacroPrimNotFoundNotice.formatted(in: locale, ["name": macroLabel])
            controller.buildStatusIsError = true
            controller.buildStatusMessage = notice
            LinkpointAccessibilityAnnouncer.announcePolite(notice)
            return .failure(macroId: macro.id, macroLabel: macro.label, message: notice)
        }
    }

    private func resolvedPickActions(for pick: WorldPickResult) -> WorldPickResolvedActions {
        let nearby = commerceInventoryStore.nearbyObjects()
        let cachedMetadata = commerceInventoryStore.objectPropertiesByLocalId[pick.localId]
        let cachedSale = pick.fullId.flatMap { commerceInventoryStore.objectPropertiesById[$0] }
        return WorldPickActionResolver.resolve(
            pick: pick,
            nearbyObjects: nearby,
            metadata: cachedMetadata,
            saleMetadata: cachedSale,
            hasActiveSession: commerceInventoryStore.hasActiveSession,
            capabilities: commerceInventoryStore.baseCapabilities,
            selfId: commerceInventoryStore.selfId ?? lifecycleStore.selfId,
            canPreviewPurchase: commerceInventoryStore.canPreviewObjectPurchase,
            canMutateContents: commerceInventoryStore.canMutateTaskInventory,
            avatarContext: avatarContext(for: pick, nearbyObjects: nearby)
        )
    }

    private func prefetchObjectPropertiesIfNeeded(for pick: WorldPickResult, resolved: WorldPickResolvedActions) {
        guard resolved.needsObjectPropertiesFetch else { return }
        if commerceInventoryStore.objectPropertiesCapabilityStatus == .available {
            _ = commerceInventoryStore.requestObjectProperties(localId: pick.localId)
        }
        if let fullId = pick.fullId {
            Task { @MainActor in
                _ = await commerceInventoryStore.requestObjectProperties(objectId: fullId)
            }
        }
    }

    private func handlePrimaryPick(_ pick: WorldPickResult?) {
        if let preset = controller.pendingRezPreset, let pick {
            rezPendingPreset(preset, at: pick.worldPosition)
            return
        }
        guard let pick else {
            controller.handlePick(nil)
            return
        }
        if pick.isHudPrim {
            activateHudPrim(pick)
            return
        }

        let resolved = resolvedPickActions(for: pick)
        prefetchObjectPropertiesIfNeeded(for: pick, resolved: resolved)

        let dispatch = WorldViewportActionCoordinator.resolvePrimaryPickAction(
            pick: pick,
            resolvedActions: resolved,
            quickTouchEnabled: controller.cockpit.quickTouchEnabled,
            rlvaStore: commerceInventoryStore.rlvaRestrictions,
            runSitRestrictions: renderingSettingsStore.rlvaRunSitRestrictions,
            isSeated: controller.cockpit.isSeated || renderingSettingsStore.movementLocomotion.isSeated,
            canPreviewPurchase: commerceInventoryStore.canPreviewObjectPurchase,
            locale: locale
        )

        switch dispatch {
        case .touch(let targetPick):
            commerceInventoryStore.touchObject(
                localId: targetPick.localId,
                face: targetPick.face,
                uv: (targetPick.uv.x, targetPick.uv.y),
                st: (targetPick.st.x, targetPick.st.y)
            )
        case .showPickCard(let targetPick):
            controller.handlePick(targetPick)
        case .sit(let targetPick):
            performSit(on: targetPick)
        case .buy(let targetPick):
            openBuySheet(for: targetPick)
        case .pay(let target):
            paymentTarget = target
        case .openContents(let object):
            inspectedObjectFocus = .contents
            inspectedObject = object
        case .playParcelMedia:
            openValidatedParcelMediaFromClickAction()
        case .openSharedMedia(let targetPick, let faceIndex):
            openSharedMediaFromClickAction(for: targetPick, faceIndex: faceIndex)
        case .zoom(let target, let distanceMeters, let minLimit, let maxLimit):
            controller.engine?.focusCamera(
                on: target,
                distanceMeters: distanceMeters,
                minDistanceLimit: minLimit,
                maxDistanceLimit: maxLimit
            )
            controller.cockpit.cameraModeLabel = CameraRigMode.freeOrbit.label
        case .blockedByRlva(let notice):
            controller.buildStatusMessage = notice
        case .ignore:
            break
        }
    }

    private func performSit(on pick: WorldPickResult) {
        if let notice = WorldViewportActionCoordinator.sitBlockedNotice(
            rlvaStore: commerceInventoryStore.rlvaRestrictions,
            runSitRestrictions: renderingSettingsStore.rlvaRunSitRestrictions,
            avatarDistanceMeters: Double(pick.distanceMeters),
            isSeated: controller.cockpit.isSeated || renderingSettingsStore.movementLocomotion.isSeated
        ) {
            controller.buildStatusMessage = notice
            return
        }
        let accepted = commerceInventoryStore.sitOnObject(
            objectId: pick.fullId,
            localId: pick.localId
        )
        if accepted {
            renderingSettingsStore.movementLocomotion.isSeated = true
            controller.cockpit.isSeated = true
            controller.dismissPick()
        }
    }

    private func openBuySheet(for pick: WorldPickResult) {
        buySheetTaskItems = nil
        reloadBuySpendGuardrailConfig()
        buySheetTarget = WorldPickBuyTarget(pick: pick)
    }

    private func reloadBuySpendGuardrailConfig() {
        buySpendGuardrailConfig = LindenSpendGuardrailStore.load(
            gridKey: commerceInventoryStore.activeGridKey
                ?? lifecycleStore.lastGridKey,
            name: lifecycleStore.signedInDisplayName
        )
    }

    private func performTake(pick: WorldPickResult) {
        Task { @MainActor in
            let taken = await commerceInventoryStore.takeObject(localId: pick.localId)
            if taken {
                controller.buildStatusMessage = L10n.Shell.Docked.tookName.formatted(
                    in: locale,
                    values: ["name": pick.label]
                )
                controller.dismissPick()
            } else {
                controller.buildStatusMessage = L10n.Shell.Docked.couldNotTakeName.formatted(
                    in: locale,
                    values: ["name": pick.label]
                )
            }
        }
    }

    private func performTakeCopy(pick: WorldPickResult) {
        Task { @MainActor in
            let copied = await commerceInventoryStore.takeObjectCopy(localId: pick.localId)
            if copied {
                controller.buildStatusMessage = L10n.Shell.Docked.tookCopyName.formatted(
                    in: locale,
                    values: ["name": pick.label]
                )
            } else {
                controller.buildStatusMessage = L10n.Shell.Docked.couldNotTakeCopyName.formatted(
                    in: locale,
                    values: ["name": pick.label]
                )
            }
        }
    }

    private func performDerender(pick: WorldPickResult, isAvatar: Bool, permanent: Bool) {
        let derendered = renderingSettingsStore.onDerenderObject?(
            pick.localId,
            pick.label,
            isAvatar,
            permanent
        ) ?? false
        if derendered {
            controller.dismissPick()
            controller.buildStatusMessage = permanent
                ? "Added \(pick.label) to permanent Asset Blacklist."
                : "Temporarily derendered \(pick.label) for this session."
        } else {
            controller.buildStatusMessage = permanent
                ? "Could not blacklist \(pick.label)."
                : "Could not derender \(pick.label)."
        }
    }

    private func openValidatedParcelMediaFromClickAction() {
        let parcel = teleportStore.currentParcel
        let decision = ParcelMediaLaunchPolicy.resolve(
            rawUrl: parcel?.mediaUrl,
            parcelDisplayName: parcel?.displayName,
            endpointPolicy: lifecycleStore.endpointSecurityPolicy,
            preferences: sharedMediaStore.preferences
        )
        switch decision {
        case .directVideo(let target):
            switch parcelMediaFilterStore.evaluate(url: target.url) {
            case .deny(let reason):
                pendingParcelMediaLaunch = nil
                controller.buildStatusMessage = reason
            case .prompt(let normalizedHost):
                controller.buildStatusMessage = nil
                pendingParcelMediaLaunch = .directVideo(target)
                parcelMediaFilterStore.setPendingPrompt(
                    PendingParcelMediaPrompt(
                        url: target.url,
                        host: normalizedHost,
                        parcelName: parcel?.displayName ?? "Current Parcel",
                        mediaKind: .video
                    )
                )
            case .allow:
                pendingParcelMediaLaunch = nil
                launchApprovedWorldParcelMedia(.directVideo(target))
            }
        case .webPage(let snapshot):
            guard let rawFaceUrl = snapshot.faces.first?.currentUrl,
                  let url = URL(string: rawFaceUrl) else {
                pendingParcelMediaLaunch = nil
                launchApprovedWorldParcelMedia(.webPage(snapshot))
                return
            }
            switch parcelMediaFilterStore.evaluate(url: url) {
            case .deny(let reason):
                pendingParcelMediaLaunch = nil
                controller.buildStatusMessage = reason
            case .prompt(let normalizedHost):
                controller.buildStatusMessage = nil
                pendingParcelMediaLaunch = .webPage(snapshot)
                parcelMediaFilterStore.setPendingPrompt(
                    PendingParcelMediaPrompt(
                        url: url,
                        host: normalizedHost,
                        parcelName: parcel?.displayName ?? "Current Parcel",
                        mediaKind: .webPage
                    )
                )
            case .allow:
                pendingParcelMediaLaunch = nil
                launchApprovedWorldParcelMedia(.webPage(snapshot))
            }
        case .blocked(let reason):
            pendingParcelMediaLaunch = nil
            controller.buildStatusMessage = reason
        }
    }

    private func handleMediaFilterPromptAction(
        _ action: ParcelMediaFilterAction,
        prompt: PendingParcelMediaPrompt
    ) {
        parcelMediaFilterStore.recordDecision(action, for: prompt.host)
        guard prompt.mediaKind != .audio else { return }
        let pending = pendingParcelMediaLaunch
        pendingParcelMediaLaunch = nil

        switch action {
        case .allowOnce, .alwaysAllow:
            if let pending {
                launchApprovedWorldParcelMedia(pending)
            }
        case .denyOnce, .alwaysDeny:
            if case .deny(let reason) = parcelMediaFilterStore.evaluate(url: prompt.url) {
                controller.buildStatusMessage = reason
            }
        }
    }

    private func launchApprovedWorldParcelMedia(_ launch: PendingWorldParcelMediaLaunch) {
        controller.buildStatusMessage = nil
        switch launch {
        case .directVideo(let target):
            parcelAudioPlayer.setParcelVideoActive(true)
            activeParcelVideo = target
        case .webPage(let snapshot):
            controller.openSharedMedia(snapshot, faceIndex: 0)
        }
    }

    private func openSharedMediaFromClickAction(for pick: WorldPickResult, faceIndex: Int) {
        guard let fullId = pick.fullId else {
            controller.buildStatusMessage = "Shared media is unavailable for \(pick.label)."
            return
        }
        if let cached = commerceInventoryStore.objectMedia(for: fullId), cached.hasMedia {
            controller.openSharedMedia(cached, faceIndex: faceIndex)
            return
        }
        Task { @MainActor in
            if let fetched = await commerceInventoryStore.fetchObjectMedia(
                objectId: fullId,
                localId: pick.localId,
                objectName: pick.label
            ), fetched.hasMedia {
                controller.openSharedMedia(fetched, faceIndex: faceIndex)
            } else {
                controller.buildStatusMessage = "No shared media is configured on \(pick.label)."
            }
        }
    }

    private func handleSurfaceDoubleTap(
        pick: WorldPickResult?,
        terrainPoint: SIMD3<Float>
    ) -> Bool {
        let mode = MovementPreferences.doubleTapMovementMode()
        let isRlvaTplocRestricted = commerceInventoryStore.rlvaRestrictions.isRestricted("tploc")
        let decision = DoubleTapMovementPolicy.evaluate(
            mode: mode,
            pick: pick,
            terrainPoint: terrainPoint,
            hasPendingRezPreset: controller.pendingRezPreset != nil,
            isBlockingOverlayOpen: controller.isBlockingOverlayOpen,
            isRlvaTeleportLocationRestricted: isRlvaTplocRestricted,
            rlvaBlockedNotice: DoubleTapMovementPolicy.rlvaTeleportLocationBlockedNotice
        )
        switch decision {
        case .ignore:
            return false
        case .blockedByRlva(let notice):
            controller.showTransientStatusMessage(notice, isError: true)
            return true
        case .teleport(let position, let label):
            guard let navigation else { return false }
            let regionName = currentDoubleTapRegionName
            if !regionName.isEmpty {
                navigation.teleport(
                    to: .namedRegion(
                        regionName: regionName,
                        x: position.x,
                        y: position.y,
                        z: position.z,
                        gridHost: nil
                    )
                )
            } else if let handle = teleportStore.minimapSnapshot?.regionHandle, handle != 0 {
                navigation.teleport(
                    to: .regionHandle(
                        handle: UInt64(bitPattern: handle),
                        x: position.x,
                        y: position.y,
                        z: position.z,
                        label: label
                    )
                )
            } else {
                controller.showTransientStatusMessage(
                    "Current region is unavailable.",
                    isError: true
                )
                return true
            }
            controller.showTransientStatusMessage(
                DoubleTapMovementPolicy.teleportStatusMessage(for: position),
                isError: false
            )
            return true
        case .walk(let position, let label):
            guard let navigation else { return false }
            guard navigation.walkToPosition(
                x: position.x,
                y: position.y,
                z: position.z,
                label: label
            ) else {
                return false
            }
            controller.showTransientStatusMessage(
                DoubleTapMovementPolicy.walkStatusMessage(for: position),
                isError: false
            )
            return true
        }
    }

    private var currentDoubleTapRegionName: String {
        if let name = teleportStore.minimapSnapshot?.regionName?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !name.isEmpty {
            return name
        }
        if case .connected(let session) = lifecycleStore.state {
            let name = (session.regionName ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !name.isEmpty {
                return name
            }
        }
        return ""
    }

    private func handleToolsMenuItem(_ item: WorldToolsMenuItem) {
        controller.cockpit.closeTool()
        let context = WorldToolHostContext(
            zenMode: controller.cockpit.zenMode,
            pickPresent: controller.selectedPick != nil,
            snapshotPreview: isSnapshotPreviewPresented,
            splitCockpitDocked: false,
            chatBarVisible: isChatBarVisible
        )
        let resolution = WorldViewportActionCoordinator.resolveToolsMenuAction(
            item: item,
            selectedPick: controller.selectedPick,
            canOpenEepEditor: controller.cockpit.canOpenEepEditor,
            context: context
        )
        switch resolution.action {
        case .presentSnapshotPreview:
            #if canImport(UIKit) || canImport(AppKit)
                Task { @MainActor in
                    capturedSnapshotImage = await captureFrozenViewportFrame(
                        hideHud: hideHudBeforeSnapshotCapture,
                        hideInterface: hideInterfaceBeforeSnapshotCapture
                    )
                    if UiSoundEventCuePolicy
                        .effectForSnapshotCapture(
                            capturedFrame: capturedSnapshotImage != nil
                        ) != nil {
                        UiInteractionCuePlayer.shared
                            .playEffect(
                                .snapshotShutter,
                                settings: voiceStore
                                    .soundAudioSettings
                            )
                    }
                    showingSnapshotPreviewSheet = true
                }
            #else
                break
            #endif
        case .presentVisualLens:
            #if canImport(UIKit)
                startVisualLensFromViewport()
            #else
                break
            #endif
        case .openDockedEepEditor:
            controller.cockpit.activeTool = .eepEditor
        case .presentGesturesSheet:
            showingGesturesSheet = true
        case .presentSearchSheet:
            switch SplitCockpitHeaderPolicy.areaSearchRoute(
                cockpitDocked: cockpitDocked,
                hasPaneOpener: onReopenSplitPane != nil
            ) {
            case .dockedPane(let pane):
                onReopenSplitPane?(pane)
            case .moreDestination:
                if let onOpenAreaSearch {
                    onOpenAreaSearch()
                } else if let openWorldAreaSearch {
                    openWorldAreaSearch()
                } else {
                    showingAreaSearchSheet = true
                }
            }
        case .presentCameraSheet:
            showingCameraSheet = true
        case .toggleQuickTouch:
            controller.cockpit.quickTouchEnabled.toggle()
        case .togglePictureInPicture:
            pipEnabled = PictureInPictureWorldToolsPolicy
                .requestedEnabled(current: pipEnabled)
            syncPictureInPictureEligibility()
        case .toggleHighlightTransparent:
            renderingSettingsStore.toggleHighlightTransparent()
        case .openBeaconsPanel:
            controller.cockpit.zenMode = false
            controller.selectedPick = nil
            controller.cockpit.activeTool = .beacons
        case .presentRlvaAuditSheet:
            showingRlvaAuditSheet = true
        case .presentDiagnosticsSheet:
            showingDiagnosticsSheet = true
        case .presentBuildStudio(let localId, let objectId, let label, let initialFaceIndex):
            if localId > 0 {
                buildStudioTarget = makeBuildStudioTarget(
                    localId: localId,
                    objectId: objectId,
                    label: label,
                    initialFaceIndex: initialFaceIndex,
                    initialTab: initialFaceIndex >= 0 ? .texture : .object
                )
            } else {
                buildStudioTarget = BuildStudioTarget(
                    localId: 0,
                    objectId: nil,
                    label: "New Prim",
                    initialFaceIndex: -1,
                    initialTab: .create,
                    permissions: currentBuildPermissions
                )
            }
        case .presentPoserSheet:
            showingPoserSheet = true
        case .presentPoseStandSheet:
            showingPoseStandSheet = true
        case .presentOutfitLookbookSheet:
            showingOutfitLookbookSheet = true
        case .presentAvatarHealthSheet:
            showingAvatarHealthSheet = true
        case .openDockedAnimationExplorer:
            controller.cockpit.activeTool = .animationExplorer
        case .openDockedScriptDebug:
            controller.cockpit.activeTool = .scriptDebug
        case .presentSoundExplorerSheet:
            showingSoundExplorerSheet = true
        case .presentMcpControlCenter:
            showingMcpControlCenterSheet = true
        case .triggerMcpKillSwitch:
            if mcpCoordinator?.killSwitchEngaged == true {
                showingMcpControlCenterSheet = true
            } else {
                mcpCoordinator?.engageKillSwitch()
            }
        case .suspended, .unavailable:
            break
        }
    }

    private func restoreSnapshotVisibilitySuppression() {
        suppressInterfaceUIForSnapshot = false
        suppressWornHudsForSnapshot = false
        suppressNameTagsForSnapshot = false
        controller.engine?.setHudSuppressedForSnapshot(false)
    }

    /// s1825: live wizard closures for the Build Studio
    /// sheet, built once per presentation from the same
    /// snapshots the EEP sync already feeds (teleport
    /// parcel/godlike, social groups/active group) plus
    /// engine anchor/scene prims. RLVa rez gate mirrors
    /// Android `RlvaEngine.canRez()` / iOS drag-drop
    /// policy (`isRestricted("rez")`). Nil when no
    /// engine anchor exists yet; deselect keeps s1824
    /// injected defaults. UNVERIFIED-ON-APPLE.
    @MainActor
    private func makeStudioPlanWizardClosures()
        -> RezStudioPlanWizardClosures? {
        RezStudioPlanWizardSceneAdapter.closuresIfAnchored(
            store: commerceInventoryStore,
            anchor: controller.engine?.avatarPosition,
            parcel: teleportStore.currentParcel,
            selfId: commerceInventoryStore.selfId
                ?? lifecycleStore.selfId,
            activeGroupId: socialChatStore.activeGroupId,
            groups: socialChatStore.groupMemberships,
            rlvaAllowsRez: !commerceInventoryStore
                .rlvaRestrictions.isRestricted("rez"),
            isGodlike: teleportStore.isGodlike
                || teleportStore.isCurrentSessionGodlike,
            scenePrims: { [weak controller] in
                controller?.engine?.scenePrims ?? []
            }
        )
    }

    @MainActor
    private func makeOxpBackupClosures(for target: BuildStudioTarget) -> OxpBackupUiClosures {
        let gridInfo = lifecycleStore.gridCapabilityProfile
        let policyMode: OxpExportPolicyMode
        if gridInfo.supportsOpenSimExport {
            policyMode = .openSimExportFlag
        } else if gridInfo.platform == .opensim {
            policyMode = .openSimLegacy
        } else {
            policyMode = .secondLife
        }
        return OxpBackupLiveAdapter.makeClosures(
            target: target,
            store: commerceInventoryStore,
            selfId: commerceInventoryStore.selfId ?? lifecycleStore.selfId,
            policyMode: policyMode,
            regionName: activeRegionName,
            gridName: gridInfo.platform == .opensim ? "OpenSimulator" : "Second Life",
            authorName: lifecycleStore.displayName,
            anchorPosition: { [weak controller] in
                let pos = controller?.engine?.avatarPosition ?? SIMD3<Float>(128, 128, 25)
                return OxpVec3(x: Double(pos.x), y: Double(pos.y), z: Double(pos.z))
            },
            scenePrimsProvider: { [weak controller] in
                controller?.engine?.scenePrims ?? []
            }
        )
    }

    private func currentSnapshotLocationMetadata() -> SnapshotPreviewPolicy.ProfileFeedLocation? {
        let region = activeRegionName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !region.isEmpty else { return nil }
        let pos = controller.engine?.avatarPosition ?? SIMD3<Float>(128, 128, 25)
        let parcelName = teleportStore.currentParcel?.displayName
        return SnapshotPreviewPolicy.ProfileFeedLocation(
            regionName: region,
            parcelName: parcelName,
            x: Int(pos.x.rounded()),
            y: Int(pos.y.rounded()),
            z: Int(pos.z.rounded())
        )
    }

    #if canImport(UIKit)

        // MARK: - Hybrid Visual Lens

        private var visualLensSheetTitle: String {
            switch visualLensTarget {
            case .primSign(_, let displayName, _):
                return displayName
            case .viewportLens, .none:
                return L10n.Shell.VisualLens.title.localized(in: locale)
            }
        }

        private func startVisualLensForPrim(_ pick: WorldPickResult) {
            visualLensScanTask?.cancel()
            visualLensStatusNotice = nil
            visualLensTarget = .primSign(
                pick: pick,
                displayName: pick.label,
                faceIndex: pick.face
            )
            controller.dismissPick()

            let prim = controller.engine?.scenePrims.first(where: { $0.localId == pick.localId })
            let appearance = prim?.appearance(forFace: pick.face)
            let hasSharedMedia: Bool
            if let fullId = pick.fullId,
               let media = commerceInventoryStore.objectMedia(for: fullId) {
                hasSharedMedia = media.hasMedia
            } else {
                hasSharedMedia = false
            }

            let textureReadFallback = VisualLensImageResolver.evaluatePrimFaceForTextureRead(
                appearance: appearance,
                textureAnim: prim?.textureAnim,
                hasSharedMedia: hasSharedMedia
            )

            if textureReadFallback == .none,
               let textureId = appearance?.textureId,
               let cachedEntry = controller.engine?.resourcePool.peekTexture(id: textureId) {
                visualLensCanSwitchToPrimTexture = true
                visualLensFallbackBannerKey = nil
                visualLensCropVisible = false
                visualLensScanState = .loading(sourceKind: .primTexture)
                visualLensSheetVisible = true
                runVisualLensPrimTextureScan(cachedEntry: cachedEntry)
                return
            }

            let fallbackReason: VisualLensFallbackReason = textureReadFallback == .none
                ? .textureUnavailable
                : textureReadFallback
            visualLensCanSwitchToPrimTexture = false
            visualLensFallbackBannerKey = visualLensFallbackKey(for: fallbackReason)
            visualLensCropRect = .defaultRect
            captureAndOpenVisualLensCrop(fallbackReason: fallbackReason)
        }

        private func startVisualLensFromViewport() {
            visualLensScanTask?.cancel()
            visualLensStatusNotice = nil
            visualLensTarget = .viewportLens
            visualLensCanSwitchToPrimTexture = false
            visualLensFallbackBannerKey = nil
            visualLensCropRect = .defaultRect
            controller.dismissPick()
            captureAndOpenVisualLensCrop(fallbackReason: .none)
        }

        private func captureAndOpenVisualLensCrop(fallbackReason: VisualLensFallbackReason) {
            visualLensScanTask?.cancel()
            visualLensSheetVisible = false
            visualLensScanTask = Task { @MainActor in
                let frame = await captureFrozenViewportFrame(
                    hideHud: true,
                    hideInterface: true
                )
                guard !Task.isCancelled else { return }
                guard let frame else {
                    visualLensFrozenFrame = nil
                    visualLensCropVisible = false
                    visualLensScanState = .error(
                        sourceKind: .viewportCrop,
                        fallbackReason: fallbackReason,
                        reason: .captureFailed
                    )
                    visualLensSheetVisible = true
                    return
                }
                visualLensFrozenFrame = frame
                visualLensCropVisible = true
            }
        }

        private func runVisualLensPrimTextureScan(cachedEntry: SharedTextureEntry) {
            visualLensScanTask?.cancel()
            let textureData = cachedEntry.data
            let preflipped = cachedEntry.duplicateMetalTopDownLevel0()
            visualLensScanTask = Task { @MainActor in
                let cgImage: CGImage? = await Task.detached(priority: .userInitiated) {
                    if let preflipped {
                        let topDownTexture = PooledTextureData(
                            width: textureData.width,
                            height: textureData.height,
                            hasAlpha: textureData.hasAlpha,
                            levels: [preflipped],
                            isPreviewMip: textureData.isPreviewMip,
                            targetMaxDimension: textureData.targetMaxDimension
                        )
                        return VisualLensImageResolver.makeCGImage(
                            from: topDownTexture,
                            isTopDown: true
                        )
                    }
                    return VisualLensImageResolver.makeCGImage(
                        from: textureData,
                        isTopDown: false
                    )
                }.value

                guard !Task.isCancelled else { return }
                guard let cgImage else {
                    visualLensCanSwitchToPrimTexture = false
                    visualLensFallbackBannerKey = visualLensFallbackKey(for: .textureUnavailable)
                    captureAndOpenVisualLensCrop(fallbackReason: .textureUnavailable)
                    return
                }

                #if canImport(Vision)
                    let scanner = VisualLensScanner.makeNativeVisionScanner()
                    let outcome = await scanner.analyze(
                        VisualLensCGImageInput(cgImage: cgImage),
                        sourceKind: .primTexture,
                        fallbackReason: .none
                    )
                    guard !Task.isCancelled else { return }
                    visualLensScanState = outcome.toScanState()
                #else
                    visualLensScanState = .error(
                        sourceKind: .primTexture,
                        fallbackReason: .none,
                        reason: .enginesFailed
                    )
                #endif
            }
        }

        private func scanVisualLensCrop() {
            guard let frozenFrame = visualLensFrozenFrame,
                  let sourceCGImage = frozenFrame.cgImage
            else {
                visualLensCropVisible = false
                visualLensScanState = .error(
                    sourceKind: .viewportCrop,
                    fallbackReason: visualLensScanState.fallbackReason,
                    reason: .captureFailed
                )
                visualLensSheetVisible = true
                return
            }

            let cropRect = visualLensCropRect.clamped()
            let fallbackReason = visualLensScanState.fallbackReason
            visualLensCropVisible = false
            visualLensStatusNotice = nil
            visualLensScanState = .loading(
                sourceKind: .viewportCrop,
                fallbackReason: fallbackReason
            )
            visualLensSheetVisible = true

            visualLensScanTask?.cancel()
            visualLensScanTask = Task { @MainActor in
                let cropped: CGImage? = await Task.detached(priority: .userInitiated) {
                    VisualLensImageResolver.cropCGImage(sourceCGImage, crop: cropRect)
                }.value

                guard !Task.isCancelled else { return }
                guard let cropped else {
                    visualLensScanState = .error(
                        sourceKind: .viewportCrop,
                        fallbackReason: fallbackReason,
                        reason: .cropFailed
                    )
                    return
                }

                #if canImport(Vision)
                    let scanner = VisualLensScanner.makeNativeVisionScanner()
                    let outcome = await scanner.analyze(
                        VisualLensCGImageInput(cgImage: cropped),
                        sourceKind: .viewportCrop,
                        fallbackReason: fallbackReason
                    )
                    guard !Task.isCancelled else { return }
                    visualLensScanState = outcome.toScanState()
                #else
                    visualLensScanState = .error(
                        sourceKind: .viewportCrop,
                        fallbackReason: fallbackReason,
                        reason: .enginesFailed
                    )
                #endif
            }
        }

        private func switchVisualLensToPrimTexture() {
            guard case .primSign(let pick, _, _) = visualLensTarget,
                  let prim = controller.engine?.scenePrims.first(where: { $0.localId == pick.localId }),
                  let textureId = prim.appearance(forFace: pick.face).textureId,
                  let cachedEntry = controller.engine?.resourcePool.peekTexture(id: textureId)
            else {
                return
            }
            visualLensCropVisible = false
            visualLensStatusNotice = nil
            visualLensScanState = .loading(sourceKind: .primTexture)
            visualLensSheetVisible = true
            runVisualLensPrimTextureScan(cachedEntry: cachedEntry)
        }

        private func switchVisualLensToViewportCrop() {
            visualLensSheetVisible = false
            visualLensStatusNotice = nil
            if visualLensFrozenFrame != nil {
                visualLensCropVisible = true
            } else {
                captureAndOpenVisualLensCrop(fallbackReason: visualLensScanState.fallbackReason)
            }
        }

        private func retryVisualLensScan() {
            if visualLensScanState.sourceKind == .primTexture {
                switchVisualLensToPrimTexture()
            } else if visualLensFrozenFrame != nil {
                scanVisualLensCrop()
            } else {
                recaptureVisualLensViewport()
            }
        }

        private func recaptureVisualLensViewport() {
            visualLensFrozenFrame = nil
            visualLensCropVisible = false
            visualLensSheetVisible = false
            captureAndOpenVisualLensCrop(fallbackReason: visualLensScanState.fallbackReason)
        }

        private func handleVisualLensAction(_ item: VisualLensActionItem) {
            switch item {
            case .slurl(let rawUri, _, _):
                dismissVisualLens()
                _ = lifecycleStore.handleExternalSlurl(rawUri)
            case .viewerUri(let rawUri, let uri, _):
                dismissVisualLens()
                _ = viewerUriRouter.open(
                    uri,
                    rawUrl: rawUri,
                    socialChatStore: socialChatStore,
                    teleportStore: teleportStore,
                    lifecycleStore: lifecycleStore
                )
            case .webUrl(let rawUri, let url, _):
                dismissVisualLens()
                let span = InlineChatLinkSpan(
                    utf16Start: 0,
                    utf16EndExclusive: rawUri.utf16.count,
                    rawText: rawUri,
                    url: url,
                    kind: .web,
                    slurl: nil
                )
                _ = socialChatStore.openWebLinkCaution(
                    span: span,
                    senderName: nil,
                    body: rawUri
                )
            case .pairing(let rawUri, _):
                copyVisualLensText(rawUri)
            case .plainQr(let text):
                copyVisualLensText(text)
            }
        }

        private func copyVisualLensText(_ text: String) {
            UIPasteboard.general.string = text
            visualLensStatusNotice = VisualLensStatusNotice(
                message: L10n.Shell.VisualLens.copiedNotice.localized(in: locale)
            )
        }

        private func dismissVisualLens() {
            visualLensCropVisible = false
            visualLensSheetVisible = false
            clearVisualLensSession()
        }

        private func clearVisualLensSession() {
            visualLensScanTask?.cancel()
            visualLensScanTask = nil
            visualLensFrozenFrame = nil
            visualLensTarget = nil
            visualLensStatusNotice = nil
            visualLensFallbackBannerKey = nil
            visualLensCanSwitchToPrimTexture = false
        }

        private func visualLensFallbackKey(for reason: VisualLensFallbackReason) -> L10nKey? {
            switch reason {
            case .none:
                return nil
            case .nonStandardUv:
                return L10n.Shell.VisualLens.fallbackNonStandardUv
            case .animatedTexture:
                return L10n.Shell.VisualLens.fallbackAnimatedTexture
            case .sharedMediaFace:
                return L10n.Shell.VisualLens.fallbackSharedMedia
            case .noTextureEntry, .blankOrNullTexture, .textureUnavailable:
                return L10n.Shell.VisualLens.fallbackTextureUnavailable
            }
        }

        @MainActor
        private func captureFrozenViewportFrame(
            hideHud: Bool,
            hideInterface: Bool = false
        ) async -> UIImage? {
            let options = SnapshotPreviewPolicy.CaptureVisibilityOptions(
                includeInterfaceUI: !hideInterface,
                includeHuds: !hideHud,
                includeNameTags: !hideHud
            )
            let dims = SnapshotPreviewPolicy.Dimensions(
                width: max(Int(controller.viewportSize.width.rounded()), 1),
                height: max(Int(controller.viewportSize.height.rounded()), 1)
            )
            return await captureViewportFrame(options: options, targetDimensions: dims)
        }

        @MainActor
        private func captureViewportFrame(
            options: SnapshotPreviewPolicy.CaptureVisibilityOptions,
            targetDimensions: SnapshotPreviewPolicy.Dimensions
        ) async -> UIImage? {
            let maxDim = SnapshotPreviewPolicy.maxOffscreenDimension(
                thermalState: ProcessInfo.processInfo.thermalState,
                isLowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled
            )
            // Pure 3D offscreen capture skips screen-level HUD hiding so the live viewport never flickers.
            if options.canUsePureOffscreenCapture, let engine = controller.engine {
                let request = SnapshotOffscreenCaptureRequest(
                    width: targetDimensions.width,
                    height: targetDimensions.height,
                    includeHuds: options.includeHuds,
                    includeNameTags: options.includeNameTags,
                    maxAllowedDimension: maxDim
                )
                if let frame = await engine.captureOffscreenSnapshot(request: request) {
                    let image = await Task.detached(priority: .userInitiated) {
                        SnapshotImageRenderer.image(from: frame)
                    }.value
                    if let image {
                        return image
                    }
                }
            }

            let suppressUI = !options.includeInterfaceUI
            let suppressHuds = !options.includeHuds
            let suppressNameTags = !options.includeNameTags
            var suppressionToken: UnifiedHudPresentationPolicy.SuppressionToken?

            if suppressUI || suppressHuds || suppressNameTags {
                if suppressHuds {
                    suppressionToken = controller.engine?.suppressHudsTemporarilyForSnapshot()
                    suppressWornHudsForSnapshot = true
                    controller.engine?.setHudSuppressedForSnapshot(true)
                }
                if suppressUI {
                    suppressInterfaceUIForSnapshot = true
                }
                if suppressNameTags {
                    suppressNameTagsForSnapshot = true
                }
                try? await Task.sleep(for: .milliseconds(50))
            }
            defer {
                if let suppressionToken {
                    _ = controller.engine?.restoreHudsAfterSnapshot(suppressionToken)
                }
                if suppressUI || suppressHuds || suppressNameTags {
                    restoreSnapshotVisibilitySuppression()
                    controller.refreshHudHoverLabels()
                }
            }
            return viewportCaptureAnchor.captureImage()
        }
    #elseif canImport(AppKit)
        @MainActor
        private func captureFrozenViewportFrame(
            hideHud: Bool,
            hideInterface: Bool = false
        ) async -> NSImage? {
            let options = SnapshotPreviewPolicy.CaptureVisibilityOptions(
                includeInterfaceUI: !hideInterface,
                includeHuds: !hideHud,
                includeNameTags: !hideHud
            )
            let dims = SnapshotPreviewPolicy.Dimensions(
                width: max(Int(controller.viewportSize.width.rounded()), 1),
                height: max(Int(controller.viewportSize.height.rounded()), 1)
            )
            return await captureViewportFrame(options: options, targetDimensions: dims)
        }

        @MainActor
        private func captureViewportFrame(
            options: SnapshotPreviewPolicy.CaptureVisibilityOptions,
            targetDimensions: SnapshotPreviewPolicy.Dimensions
        ) async -> NSImage? {
            let maxDim = SnapshotPreviewPolicy.maxOffscreenDimension(
                thermalState: ProcessInfo.processInfo.thermalState,
                isLowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled
            )
            if options.canUsePureOffscreenCapture, let engine = controller.engine {
                let request = SnapshotOffscreenCaptureRequest(
                    width: targetDimensions.width,
                    height: targetDimensions.height,
                    includeHuds: options.includeHuds,
                    includeNameTags: options.includeNameTags,
                    maxAllowedDimension: maxDim
                )
                if let frame = await engine.captureOffscreenSnapshot(request: request) {
                    let image = await Task.detached(priority: .userInitiated) {
                        SnapshotImageRenderer.image(from: frame)
                    }.value
                    if let image {
                        return image
                    }
                }
            }

            let suppressUI = !options.includeInterfaceUI
            let suppressHuds = !options.includeHuds
            let suppressNameTags = !options.includeNameTags
            var suppressionToken: UnifiedHudPresentationPolicy.SuppressionToken?

            if suppressUI || suppressHuds || suppressNameTags {
                if suppressHuds {
                    suppressionToken = controller.engine?.suppressHudsTemporarilyForSnapshot()
                    suppressWornHudsForSnapshot = true
                    controller.engine?.setHudSuppressedForSnapshot(true)
                }
                if suppressUI {
                    suppressInterfaceUIForSnapshot = true
                }
                if suppressNameTags {
                    suppressNameTagsForSnapshot = true
                }
                try? await Task.sleep(for: .milliseconds(50))
            }
            defer {
                if let suppressionToken {
                    _ = controller.engine?.restoreHudsAfterSnapshot(suppressionToken)
                }
                if suppressUI || suppressHuds || suppressNameTags {
                    restoreSnapshotVisibilitySuppression()
                    controller.refreshHudHoverLabels()
                }
            }
            return viewportCaptureAnchor.captureImage()
        }
    #endif

    #if os(visionOS)
        private var visionOsImmersiveToggleButton: some View {
            Button {
                Task { @MainActor in
                    guard !isTogglingImmersiveSpace else { return }
                    isTogglingImmersiveSpace = true
                    defer { isTogglingImmersiveSpace = false }
                    if isImmersiveSpaceOpen {
                        await dismissImmersiveSpace()
                        isImmersiveSpaceOpen = false
                    } else {
                        let result = await openImmersiveSpace(id: LinkpointXrSpace.immersiveSpaceId)
                        if case .opened = result {
                            isImmersiveSpaceOpen = true
                        }
                    }
                }
            } label: {
                Label(
                    LocalizedStrings.resolve(
                        L10nKey(
                            rawValue: isImmersiveSpaceOpen
                                ? "shell_xr_return_to_window"
                                : "shell_xr_spatial_world"
                        ),
                        locale: locale
                    ),
                    systemImage: isImmersiveSpaceOpen ? "visionpro.slash" : "visionpro"
                )
                .frame(minHeight: 48)
            }
            .buttonStyle(.borderedProminent)
            .disabled(isTogglingImmersiveSpace)
            .accessibilityIdentifier("world_visionos_immersive_toggle")
        }
    #endif

    private var currentRegionEnvironmentSnapshot: EepEnvironmentSnapshot {
        var snapshot = controller.eepSession.draft.baseline
        snapshot.regionName = activeRegionName.isEmpty ? nil : activeRegionName
        snapshot.parcelLocalId = controller.eepSession.parcelLocalId
        snapshot.parcelName = controller.eepSession.parcelName
        return snapshot
    }

    private func syncEepConnectionState() {
        let connected: Bool
        let region: String?
        if case .connected(let session) = lifecycleStore.state {
            connected = true
            region = session.regionName
        } else {
            connected = false
            region = nil
        }
        controller.cockpit.isConnected = connected
        if connected {
            EepGridApplyCoordinator.syncSessionState(
                &controller.eepSession,
                isConnected: true,
                regionName: region,
                parcel: teleportStore.currentParcel,
                rlvaEnabled: controller.cockpit.rlvaEnabled,
                rlvaCanSetEnvironment: controller.cockpit.rlvaCanSetEnvironment,
                supportsInventoryAssetUpload: renderingSettingsStore.baseCapabilities.eepAssetUpload,
                supportsBaseEepGridApply: renderingSettingsStore.baseCapabilities.eepGridApply,
                sessionCapabilities: lifecycleStore.sessionCapabilities,
                endpointSecurityPolicy: lifecycleStore.endpointSecurityPolicy,
                selfId: lifecycleStore.selfId,
                groups: socialChatStore.groupMemberships.map(\.parcelAdminGroup),
                estateOwnerId: teleportStore.estateOwnerId ?? teleportStore.currentRegionEstateOwnerId,
                isEstateManager: teleportStore.isCurrentRegionEstateManager,
                isGodlike: teleportStore.isGodlike || teleportStore.isCurrentSessionGodlike
            )
            controller.cockpit.closeEepEditorIfRestricted()
        } else {
            controller.cockpit.closeEepEditorIfRestricted()
            renderingSettingsStore.clearEepLocalPreview()
            controller.eepSession.resetForDisconnectOrLogout()
        }
    }

    private func applyEepToGrid(scope: EepGridApplyScope, draft: EepDraftState) {
        Task { @MainActor in
            await EepGridApplyCoordinator.applyToGrid(
                scope: scope,
                draft: draft,
                readSession: { controller.eepSession },
                updateSession: { mutate in mutate(&controller.eepSession) },
                hasSession: controller.eepSession.isConnected,
                fallbackRegionName: activeRegionName.isEmpty ? nil : activeRegionName,
                parcel: teleportStore.currentParcel,
                lifecycleStore: lifecycleStore,
                renderingSettingsStore: renderingSettingsStore,
                selfId: lifecycleStore.selfId,
                groups: socialChatStore.groupMemberships.map(\.parcelAdminGroup),
                estateOwnerId: teleportStore.estateOwnerId ?? teleportStore.currentRegionEstateOwnerId,
                isEstateManager: teleportStore.isCurrentRegionEstateManager,
                isGodlike: teleportStore.isGodlike || teleportStore.isCurrentSessionGodlike,
                onCapabilityGoneResync: { syncEepConnectionState() }
            )
        }
    }

    private var renderFallbackBanner: some View {
        AccessibleRenderFallbackBanner(
            message: renderingSettingsStore.renderBackendStatus.fallbackReason ?? "Running on Reduced Metal.",
            onDismiss: { renderingSettingsStore.dismissRenderFallbackNotice() },
            onOpenSettings: {
                renderingSettingsStore.dismissRenderFallbackNotice()
                openGraphicsSettings()
            }
        )
    }

    private var avatarMuteConfirmationSpec: ConfirmDestructiveSpec? {
        guard let pendingAvatarMuteAction else { return nil }
        return SocialDestructiveConfirmationPolicy.spec(for: pendingAvatarMuteAction)
    }

    private func avatarContext(
        for pick: WorldPickResult,
        nearbyObjects: [TextModeObject]
    ) -> WorldPickAvatarContext {
        let matched = nearbyObjects.first { $0.localId == pick.localId }
        let resolvedUuid = pick.fullId ?? matched?.fullId.flatMap(UUID.init(uuidString:))
        let isSeated = controller.cockpit.isSeated || renderingSettingsStore.movementLocomotion.isSeated
        let runSitRestrictions = RlvaRuntimeEnforcementCoordinator.runSitRestrictions(
            from: commerceInventoryStore.rlvaRestrictions
        )
        let canSitOnGround = RlvaRunSitLockPolicy.groundSitChipEnabled(
            restrictions: runSitRestrictions
        )
        let sitOnGroundDisabledReason: String? = if !runSitRestrictions.canSit {
            RlvaRuntimeEnforcementCoordinator.sitBlockedNotice(for: .sitLocked)
        } else if !runSitRestrictions.canSitGround {
            RlvaRuntimeEnforcementCoordinator.sitBlockedNotice(for: .groundSitLocked)
        } else {
            nil
        }
        let canUnsit = runSitRestrictions.canUnsit
        let standUpDisabledReason: String? = canUnsit
            ? nil
            : RlvaRuntimeEnforcementCoordinator.sitBlockedNotice(for: .unsitLocked)
        return WorldPickAvatarContext(
            signedInAgentId: socialChatStore.signedInAgentId,
            isFriend: resolvedUuid.map { socialChatStore.isFriend($0) } ?? false,
            isMuted: resolvedUuid.map { socialChatStore.isResidentMuted($0, name: pick.label) } ?? false,
            isConnected: socialChatStore.isSessionConnected,
            isSeated: isSeated,
            canSitOnGround: canSitOnGround,
            canUnsit: canUnsit,
            sitOnGroundDisabledReason: sitOnGroundDisabledReason,
            standUpDisabledReason: standUpDisabledReason
        )
    }

    private func avatarActionL10nKey(for action: WorldPickAvatarAction) -> L10nKey {
        switch action.kind {
        case .profile:
            return L10n.Screen.profile
        case .sitOnGround:
            return L10n.Shell.TextMode.sitOnGround
        case .standUp:
            return L10n.Shell.TextMode.standUp
        case .sendIm:
            return L10n.Profile.sendIm
        case .addFriend:
            return action.label == "Friends" ? L10n.Screen.friends : L10n.Chrome.addFriend
        case .offerTeleport:
            return L10n.Profile.offerTeleport
        case .pay:
            return L10n.Shell.TextMode.pay
        case .zoomIn:
            return L10n.Shell.Typed.WorldAction.zoomIn
        case .toggleMute:
            return action.isDestructive ? L10n.Shell.Radar.mute : L10n.Shell.Ui.unmute
        case .derender:
            return L10n.Shell.Ui.derender
        case .derenderBlacklist:
            return L10n.Shell.Ui.blacklist
        case .textureRefresh:
            return L10n.World.actionTextureRefresh
        case .inspect:
            return L10n.Shell.Docked.inspect
        }
    }

    private func avatarActionAccessibilityLabel(
        for action: WorldPickAvatarAction,
        residentName: String
    ) -> String {
        switch action.kind {
        case .profile:
            return "\(L10n.Shell.Radar.viewProfile.localized(in: locale)) \(residentName)"
        case .sitOnGround:
            return L10n.Shell.TextMode.sitOnGround.localized(in: locale)
        case .standUp:
            return L10n.Shell.TextMode.standUp.localized(in: locale)
        case .sendIm:
            return "\(L10n.Profile.sendIm.localized(in: locale)) \(residentName)"
        case .addFriend:
            return action.isEnabled
                ? L10n.Shell.Ui.addAsAFriend.formatted(in: locale, ["v1": residentName])
                : "\(L10n.Screen.friends.localized(in: locale)) \(residentName)"
        case .offerTeleport:
            return L10n.Shell.Ui.offerTeleportTo.formatted(in: locale, ["v1": residentName])
        case .pay:
            return "Pay resident \(residentName)"
        case .zoomIn:
            return "\(L10n.Shell.Typed.WorldAction.zoomIn.localized(in: locale)) \(residentName)"
        case .toggleMute:
            return action.isDestructive
                ? L10n.Shell.Ui.mute.formatted(in: locale, ["v1": residentName])
                : L10n.Shell.Ui.unmute2.formatted(in: locale, ["v1": residentName])
        case .derender:
            return L10n.Shell.Ui.temporarilyDerender.formatted(in: locale, ["v1": residentName])
        case .derenderBlacklist:
            return L10n.Shell.Ui.permanentlyBlacklist.formatted(in: locale, ["v1": residentName])
        case .textureRefresh:
            return "\(TextureRefreshLabels.localized(in: locale).action) \(residentName)"
        case .inspect:
            return L10n.Shell.Ui.inspect.formatted(in: locale, ["v1": residentName])
        }
    }

    private func executeAvatarPickAction(
        _ action: WorldPickAvatarAction,
        pick: WorldPickResult,
        resolved: WorldPickResolvedActions
    ) {
        switch action.kind {
        case .profile:
            guard let avatarId = resolved.avatarId else { return }
            socialChatStore.openProfile(id: avatarId, name: pick.label)
        case .sitOnGround:
            sitOnGround()
        case .standUp:
            standUp()
            controller.dismissPick()
        case .sendIm:
            guard let avatarId = resolved.avatarId else { return }
            socialChatStore.openIm(partnerId: avatarId, partnerName: pick.label)
        case .addFriend:
            guard let avatarId = resolved.avatarId else { return }
            let result = socialChatStore.offerFriendship(toId: avatarId, name: pick.label)
            controller.buildStatusMessage = result.statusMessage
        case .offerTeleport:
            guard let avatarId = resolved.avatarId else { return }
            let result = socialChatStore.offerTeleport(toId: avatarId, name: pick.label)
            controller.buildStatusMessage = result.statusMessage
        case .pay:
            if let target = resolved.paymentTarget ?? WorldViewportActionCoordinator.paymentTarget(for: pick) {
                paymentTarget = target
            }
        case .zoomIn:
            controller.engine?.focusOn(
                target: pick.worldPosition,
                distance: CameraRigCouplingPolicy.defaultFocusDistance
            )
            controller.cockpit.cameraModeLabel = CameraRigMode.freeOrbit.label
        case .toggleMute:
            guard let avatarId = resolved.avatarId else { return }
            if socialChatStore.isResidentMuted(avatarId, name: pick.label) {
                let result = socialChatStore.unmuteResident(agentId: avatarId, name: pick.label)
                controller.buildStatusMessage = result.statusMessage
            } else {
                pendingAvatarMuteAction = .muteResident(id: avatarId, name: pick.label)
            }
        case .derender:
            performDerender(pick: pick, isAvatar: true, permanent: false)
        case .derenderBlacklist:
            performDerender(pick: pick, isAvatar: true, permanent: true)
        case .textureRefresh:
            performTextureRefresh(pick: pick, isAvatar: true, avatarId: resolved.avatarId)
        case .inspect:
            inspectedObjectFocus = .overview
            inspectedObject = pick.fullId != nil
                ? WorldViewportActionCoordinator.inspectObject(for: pick)
                : resolved.object
        }
    }

    private func performTextureRefresh(
        pick: WorldPickResult,
        isAvatar: Bool,
        avatarId: UUID? = nil
    ) {
        let primsByLocalId = (controller.engine as? BaseWorldRenderEngine)?.primsByLocalId ?? [:]
        let textureIds: Set<UUID> = if isAvatar {
            WorldTextureRefreshCollector.collectAvatarTextureIds(
                avatarLocalId: pick.localId,
                avatarId: avatarId ?? pick.fullId,
                primsByLocalId: primsByLocalId
            )
        } else {
            WorldTextureRefreshCollector.collectObjectTextureIds(
                targetLocalId: pick.localId,
                primsByLocalId: primsByLocalId
            )
        }

        let labels = TextureRefreshLabels.localized(in: locale)
        switch commerceInventoryStore.refreshTextures(textureIds) {
        case .refreshed(let count):
            controller.buildStatusMessage = labels.status(count: count, locale: locale)
        case .noTextures:
            controller.buildStatusMessage = labels.noTextures
        case .assetFetchDisabled:
            controller.buildStatusMessage = ViewerAssetTextureError.assetFetchDisabled.errorDescription
                ?? labels.noTextures
        }
    }

    private func pickActionCard(for pick: WorldPickResult) -> some View {
        let resolved = resolvedPickActions(for: pick)
        let resolvedPayTarget = WorldViewportActionCoordinator.paymentTarget(for: pick)
            ?? resolved.paymentTarget
        let resolvedInspectObject = pick.fullId != nil
            ? WorldViewportActionCoordinator.inspectObject(for: pick)
            : resolved.object
        let canSit = WorldViewportActionCoordinator.canSit(on: pick) && !resolved.isAvatar
        let distanceText = resolved.isAvatar
            ? String(format: "Avatar · %.1f m away", pick.distanceMeters)
            : String(format: "%.1f m away", pick.distanceMeters)

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(pick.label)
                        .linkpointFont(.headline)
                        .linkpointHeading(.h2)
                        .lineLimit(1)
                    Text(distanceText)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Button(action: { controller.dismissPick() }, label: {
                    Image(systemName: "xmark")
                })
                .buttonStyle(.bordered)
                .frame(minWidth: 48, minHeight: 48)
                .accessibilityLabel(L10n.Shell.Ui.closeObjectSelection.key)
                .accessibilityIdentifier("world_pick_close_button")
            }

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 96), spacing: 8)],
                alignment: .leading,
                spacing: 8
            ) {
                if resolved.isAvatar {
                    ForEach(resolved.avatarActions) { action in
                        if action.kind == .profile {
                            Button {
                                executeAvatarPickAction(action, pick: pick, resolved: resolved)
                            } label: {
                                Label(avatarActionL10nKey(for: action).key, systemImage: action.systemImage)
                                    .frame(maxWidth: .infinity, minHeight: 48)
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(!action.isEnabled)
                            .accessibilityLabel(avatarActionAccessibilityLabel(for: action, residentName: pick.label))
                            .accessibilityHint(action.disabledReason ?? "")
                            .accessibilityIdentifier(action.accessibilityIdentifier)
                        } else {
                            Button(role: action.isDestructive ? .destructive : nil) {
                                executeAvatarPickAction(action, pick: pick, resolved: resolved)
                            } label: {
                                Label(avatarActionL10nKey(for: action).key, systemImage: action.systemImage)
                                    .frame(maxWidth: .infinity, minHeight: 48)
                            }
                            .buttonStyle(.bordered)
                            .disabled(!action.isEnabled)
                            .accessibilityLabel(avatarActionAccessibilityLabel(for: action, residentName: pick.label))
                            .accessibilityHint(action.disabledReason ?? "")
                            .accessibilityIdentifier(action.accessibilityIdentifier)
                        }
                    }
                } else {
                    if resolved.showTouch {
                        Button {
                            if let notice = touchBlockedNotice(for: pick) {
                                controller.buildStatusMessage = notice
                            } else {
                                commerceInventoryStore.touchObject(
                                    localId: pick.localId,
                                    face: pick.face,
                                    uv: (pick.uv.x, pick.uv.y),
                                    st: (pick.st.x, pick.st.y)
                                )
                            }
                        } label: {
                            Label(L10n.Shell.Docked.touch.key, systemImage: "hand.tap.fill")
                                .frame(maxWidth: .infinity, minHeight: 48)
                        }
                        .buttonStyle(.borderedProminent)
                        .accessibilityLabel(L10n.Shell.Ui.touch.formatted(in: locale, ["v1": "\(pick.label)"]))
                        .accessibilityIdentifier("world_pick_touch_button")
                    }

                    if resolved.showBuy, let buyLabel = resolved.localizedBuyLabel(buyWord: L10n.Shell.Docked.areaBuyAction.localized(in: locale)) {
                        Button {
                            openBuySheet(for: pick)
                        } label: {
                            Label(buyLabel, systemImage: "cart.fill")
                                .frame(maxWidth: .infinity, minHeight: 48)
                        }
                        .buttonStyle(.borderedProminent)
                        .accessibilityLabel("\(buyLabel) \(pick.label)")
                        .accessibilityIdentifier("world_pick_buy_button")
                    }

                    if resolved.showOpen {
                        Button {
                            inspectedObjectFocus = .contents
                            inspectedObject = resolvedInspectObject
                        } label: {
                            Label(L10n.Shell.Docked.contents.key, systemImage: "shippingbox.fill")
                                .frame(maxWidth: .infinity, minHeight: 48)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityLabel(L10n.Shell.Docked.contents.key)
                        .accessibilityIdentifier("world_pick_open_button")
                    }

                    Button {
                        performSit(on: pick)
                    } label: {
                        Label(L10n.Shell.Ui.sit.key, systemImage: "figure.seated.side")
                            .frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .buttonStyle(.bordered)
                    .disabled(!canSit)
                    .accessibilityLabel(L10n.Shell.Ui.sitOn.formatted(in: locale, ["v1": "\(pick.label)"]))
                    .accessibilityHint(
                        canSit
                            ? "Sits your avatar on the selected object."
                            : "Sitting is only available on in-world objects."
                    )
                    .accessibilityIdentifier("world_pick_sit_button")

                    if let sitBlockedNotice = commerceInventoryStore.rlvaSitBlockedNotice {
                        Text(sitBlockedNotice)
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("world_pick_sit_rlva_notice")
                    }

                    Button {
                        if let resolvedPayTarget {
                            paymentTarget = resolvedPayTarget
                        }
                    } label: {
                        Label(L10n.Shell.TextMode.pay.key, systemImage: "dollarsign.circle.fill")
                            .frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .buttonStyle(.bordered)
                    .disabled(resolvedPayTarget == nil)
                    .accessibilityLabel("\(L10n.Shell.TextMode.pay.localized(in: locale)) \(pick.label)")
                    .accessibilityHint(
                        resolvedPayTarget == nil
                            ? "Payment is unavailable because this object has no UUID yet."
                            : "Opens the two-step Linden Dollar payment sheet."
                    )
                    .accessibilityIdentifier("world_pick_pay_button")

                    if resolved.showTake {
                        Button {
                            performTake(pick: pick)
                        } label: {
                            Label(L10n.Shell.Docked.takeObject.key, systemImage: "tray.and.arrow.down")
                                .frame(maxWidth: .infinity, minHeight: 48)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityLabel(L10n.Shell.Docked.takeObject.key)
                        .accessibilityIdentifier("world_pick_take_button")
                    }

                    if resolved.showTakeCopy {
                        Button {
                            performTakeCopy(pick: pick)
                        } label: {
                            Label(L10n.Shell.Docked.takeObjectCopy.key, systemImage: "doc.on.doc")
                                .frame(maxWidth: .infinity, minHeight: 48)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityLabel(L10n.Shell.Docked.takeObjectCopy.key)
                        .accessibilityIdentifier("world_pick_take_copy_button")
                    }

                    Button {
                        inspectedObjectFocus = .overview
                        inspectedObject = resolvedInspectObject
                    } label: {
                        Label(L10n.Shell.Docked.inspect.key, systemImage: "info.circle.fill")
                            .frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel(L10n.Shell.Ui.inspect.formatted(in: locale, ["v1": "\(pick.label)"]))
                    .accessibilityIdentifier("world_pick_inspect_button")

                    #if canImport(UIKit)
                        if resolved.showScanSign {
                            Button {
                                startVisualLensForPrim(pick)
                            } label: {
                                Label(L10n.Shell.VisualLens.scanSign.key, systemImage: "viewfinder")
                                    .frame(maxWidth: .infinity, minHeight: 48)
                            }
                            .buttonStyle(.bordered)
                            .accessibilityLabel(
                                L10n.Shell.VisualLens.scanSignA11y.formatted(in: locale, ["name": pick.label])
                            )
                            .accessibilityIdentifier("world_pick_scan_sign_button")
                        }
                    #endif

                    if let fullId = pick.fullId,
                       let media = commerceInventoryStore.objectMedia(for: fullId),
                       media.hasMedia {
                        Button {
                            controller.openSharedMedia(media, faceIndex: pick.face)
                        } label: {
                            Label(L10n.Settings.sharedMedia.key, systemImage: "globe")
                                .frame(maxWidth: .infinity, minHeight: 48)
                        }
                        .buttonStyle(.borderedProminent)
                        .accessibilityLabel(L10n.Settings.sharedMedia.key)
                        .accessibilityIdentifier("world_pick_shared_media_button")
                    }

                    if resolved.showBuild {
                        Button {
                            buildStudioTarget = makeBuildStudioTarget(
                                localId: pick.localId,
                                objectId: pick.fullId,
                                label: pick.label,
                                initialFaceIndex: pick.face,
                                initialTab: .object
                            )
                        } label: {
                            Label(L10n.Shell.Ui.build.key, systemImage: "hammer.fill")
                                .frame(maxWidth: .infinity, minHeight: 48)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityLabel(L10n.Shell.Ui.inspectInBuildStudio.key)
                        .accessibilityIdentifier("world_pick_build_button")
                    }

                    if resolved.showTextureRefresh {
                        Button {
                            performTextureRefresh(pick: pick, isAvatar: false)
                        } label: {
                            Label(L10n.World.actionTextureRefresh.key, systemImage: "arrow.clockwise")
                                .frame(maxWidth: .infinity, minHeight: 48)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityLabel(L10n.World.actionTextureRefresh.key)
                        .accessibilityIdentifier("world_pick_texture_refresh_button")
                    }

                    if resolved.showDerender {
                        Button {
                            performDerender(pick: pick, isAvatar: false, permanent: false)
                        } label: {
                            Label(L10n.Shell.Ui.derender.key, systemImage: "eye.slash")
                                .frame(maxWidth: .infinity, minHeight: 48)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityLabel(
                            L10n.Shell.Ui.temporarilyDerender.formatted(in: locale, ["v1": "\(pick.label)"])
                        )
                        .accessibilityIdentifier("world_pick_derender_button")

                        Button(role: .destructive) {
                            performDerender(pick: pick, isAvatar: false, permanent: true)
                        } label: {
                            Label(L10n.Shell.Ui.blacklist.key, systemImage: "eye.slash.fill")
                                .frame(maxWidth: .infinity, minHeight: 48)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityLabel(
                            L10n.Shell.Ui.permanentlyBlacklist.formatted(in: locale, ["v1": "\(pick.label)"])
                        )
                        .accessibilityIdentifier("world_pick_blacklist_button")
                    }

                    if resolved.showDelete {
                        Button(role: .destructive) {
                            pendingDeletePick = pick
                        } label: {
                            Label(L10n.Shell.Docked.deleteObject.key, systemImage: "trash")
                                .frame(maxWidth: .infinity, minHeight: 48)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityLabel(L10n.Shell.Docked.deleteObject.key)
                        .accessibilityIdentifier("world_pick_delete_button")
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            theme.translucentSurfaceStyle(.regularMaterial, reduceTransparency: reduceTransparency),
            in: RoundedRectangle(cornerRadius: 12)
        )
        .linkpointPoliteStatus("\(pick.label), \(distanceText)")
        .accessibilityIdentifier("world_pick_card")
    }

    private func makeBuildStudioTarget(
        localId: Int64,
        objectId: UUID?,
        label: String,
        initialFaceIndex: Int,
        initialTab: BuildStudioTab
    ) -> BuildStudioTarget {
        let selectedIds = controller.buildSelection.selectedLocalIds.isEmpty
            ? [localId]
            : controller.buildSelection.selectedLocalIds
        let linksetParts = controller.linkedParts(for: localId)
        let initialFeatures = controller.currentFeatures(for: localId)
        if let selfAttachment = renderingSettingsStore.sceneStore.selfAttachment(localId: localId) {
            return BuildStudioTarget(
                localId: localId,
                objectId: objectId ?? selfAttachment.fullId,
                label: label,
                initialFaceIndex: initialFaceIndex,
                initialTextureEntry: commerceInventoryStore
                    .textureEntryForObject(localId: localId),
                initialTab: initialTab,
                initialTransform: selfAttachment.attachmentTransform,
                initialFeatures: initialFeatures,
                selectedLocalIds: selectedIds,
                editLinked: controller.buildSelection.editLinked,
                linksetParts: linksetParts,
                permissions: currentBuildPermissions,
                coordinateSpace: .attachmentLocal,
                attachmentPointName: selfAttachment.attachmentPointName
            )
        }
        let transform = controller.currentTransform(for: localId)
        return BuildStudioTarget(
            localId: localId,
            objectId: objectId,
            label: label,
            initialFaceIndex: initialFaceIndex,
            initialTextureEntry: commerceInventoryStore
                .textureEntryForObject(localId: localId),
            initialTab: initialTab,
            initialTransform: transform,
            initialFeatures: initialFeatures,
            selectedLocalIds: selectedIds,
            editLinked: controller.buildSelection.editLinked,
            linksetParts: linksetParts,
            permissions: currentBuildPermissions
        )
    }

    private var currentBuildPermissions: BuildStudioPermissions {
        BuildStudioPermissions(
            parcelAllowsBuild: true,
            canModify: true,
            canCopy: true,
            canTransfer: true,
            isLocked: false,
            isOwner: true
        )
    }

    private func rezPendingPreset(_ preset: PrimCreationPreset, at position: SIMD3<Float>) {
        let rezPos = SIMD3<Float>(position.x, position.y, position.z + 0.5)
        let accepted = commerceInventoryStore.createPrim(
            preset: preset,
            at: rezPos,
            scale: preset.defaultScale
        )
        controller.pendingRezPreset = nil
        if accepted {
            controller.buildStatusMessage = nil
        } else {
            controller.buildStatusMessage = "Could not rez \(preset.label) here."
        }
    }

    private func tapToRezBanner(for preset: PrimCreationPreset) -> some View {
        HStack(spacing: 10) {
            Image(systemName: preset.systemImage)
                .foregroundStyle(Color.accentColor)
                .accessibilityHidden(true)
            Text(
                L10n.Shell.BuildStudio.tapGroundToRez.formatted(
                    in: locale,
                    values: ["shape": preset.label]
                )
            )
            .linkpointFont(.subheadline, weight: .semibold)
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(L10n.Common.cancel.key) {
                controller.pendingRezPreset = nil
            }
            .buttonStyle(.bordered)
            .frame(minHeight: 44)
            .accessibilityIdentifier("world_tap_to_rez_cancel")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            theme.translucentSurfaceStyle(.regularMaterial, reduceTransparency: reduceTransparency),
            in: RoundedRectangle(cornerRadius: 12)
        )
        .accessibilityIdentifier("world_tap_to_rez_banner")
    }

    private func gizmoToolbar() -> some View {
        let isEditingAttachment: Bool = {
            guard let targetId = controller.buildSelection.primaryLocalId ?? controller.selectedPick?.localId else {
                return false
            }
            return renderingSettingsStore.sceneStore.selfAttachment(forLocalId: targetId) != nil
        }()
        let canAlignSelection = controller.buildSelection.canAlign && !isEditingAttachment
        let snapBinding = Binding<WorldGizmoSnapConfig>(
            get: { controller.gizmoSnap },
            set: { controller.gizmoSnap = $0 }
        )

        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach([WorldGizmoMode.move, .rotate, .scale, .align], id: \.self) { mode in
                    let active = controller.gizmoMode == mode
                    let isDisabled = mode == .align && !canAlignSelection
                    Button {
                        controller.gizmoMode = active ? .none : mode
                    } label: {
                        Label(mode.label, systemImage: mode.systemImage)
                            .linkpointFont(.caption, weight: .semibold)
                            .frame(minHeight: 44)
                            .padding(.horizontal, 6)
                    }
                    .buttonStyle(.bordered)
                    .tint(active ? Color.accentColor : .secondary)
                    .disabled(isDisabled)
                    .accessibilityLabel(
                        L10n.Shell.BuildStudio.gizmoModeA11y.formatted(
                            in: locale,
                            values: ["mode": mode.label]
                        )
                    )
                    .accessibilityAddTraits(active ? .isSelected : [])
                    .accessibilityIdentifier("world_gizmo_mode_\(mode.rawValue)")
                }

                if controller.gizmoMode == .align && canAlignSelection {
                    Button {
                        controller.alignPackMode.toggle()
                    } label: {
                        Label(L10n.Shell.BuildStudio.alignPackMode.key, systemImage: "rectangle.compress.vertical")
                            .linkpointFont(.caption, weight: .semibold)
                            .frame(minHeight: 44)
                            .padding(.horizontal, 6)
                    }
                    .buttonStyle(.bordered)
                    .tint(controller.alignPackMode ? Color.accentColor : .secondary)
                    .accessibilityAddTraits(controller.alignPackMode ? .isSelected : [])
                    .accessibilityIdentifier("world_gizmo_align_pack_toggle")
                }

                Button {
                    controller.gizmoSnap.enabled.toggle()
                } label: {
                    Label(L10n.Shell.BuildStudio.snap.key, systemImage: controller.gizmoSnap.enabled ? "grid" : "grid.circle")
                        .linkpointFont(.caption, weight: .semibold)
                        .frame(minHeight: 44)
                        .padding(.horizontal, 6)
                }
                .buttonStyle(.bordered)
                .tint(controller.gizmoSnap.enabled ? Color.accentColor : .secondary)
                .accessibilityLabel(L10n.Shell.BuildStudio.toggleGridSnapA11y.key)
                .accessibilityIdentifier("world_gizmo_snap_toggle")

                Button {
                    showingGridOptionsPopover = true
                } label: {
                    Label(L10n.Shell.BuildStudio.gridOptions.key, systemImage: "slider.horizontal.3")
                        .linkpointFont(.caption, weight: .semibold)
                        .frame(minHeight: 44)
                        .padding(.horizontal, 6)
                }
                .buttonStyle(.bordered)
                .tint(controller.gizmoSnap.rulerMode != .world ? Color.accentColor : .secondary)
                .accessibilityLabel(L10n.Shell.BuildStudio.gridOptionsA11y.key)
                .accessibilityIdentifier("world_gizmo_grid_options_button")
                .popover(isPresented: $showingGridOptionsPopover) {
                    BuildStudioGridOptionsView(
                        snap: snapBinding,
                        selectedLocalId: controller.buildSelection.primaryLocalId ?? controller.selectedPick?.localId
                    )
                }
                .popoverCloseAudio(
                    isPresented: showingGridOptionsPopover
                )

                Button {
                    controller.buildSelection.editLinked.toggle()
                    controller.syncGizmoState()
                } label: {
                    Label(L10n.Shell.BuildStudio.editLinked.key, systemImage: "link.circle")
                        .linkpointFont(.caption, weight: .semibold)
                        .frame(minHeight: 44)
                        .padding(.horizontal, 6)
                }
                .buttonStyle(.bordered)
                .tint(controller.buildSelection.editLinked ? Color.accentColor : .secondary)
                .accessibilityLabel(L10n.Shell.BuildStudio.toggleEditLinkedA11y.key)
                .accessibilityIdentifier("world_gizmo_edit_linked_toggle")

                if controller.buildSelection.editLinked {
                    let linkedParts = controller.activeLinkedParts
                    if linkedParts.count > 1 {
                        let currentId = controller.buildSelection.primaryLocalId ?? controller.selectedPick?.localId ?? 0
                        let currentPart = linkedParts.first(where: { $0.localId == currentId }) ?? linkedParts[0]

                        Button {
                            controller.stepLinkedPart(delta: -1)
                        } label: {
                            Image(systemName: "chevron.backward")
                                .linkpointFont(.caption, weight: .semibold)
                                .frame(minWidth: 32, minHeight: 44)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityLabel(L10n.Shell.BuildStudio.previousPart.key)
                        .accessibilityIdentifier("world_gizmo_prev_part_button")

                        Text("\(currentPart.linkNumber)/\(linkedParts.count)")
                            .linkpointFont(.caption, weight: .semibold)
                            .monospacedDigit()
                            .padding(.horizontal, 6)
                            .accessibilityLabel(
                                L10n.Shell.BuildStudio.linkedPartCounter.formatted(
                                    in: locale,
                                    values: [
                                        "index": "\(currentPart.linkNumber)",
                                        "total": "\(linkedParts.count)",
                                    ]
                                )
                            )
                            .accessibilityIdentifier("world_gizmo_part_index_badge")

                        Button {
                            controller.stepLinkedPart(delta: 1)
                        } label: {
                            Image(systemName: "chevron.forward")
                                .linkpointFont(.caption, weight: .semibold)
                                .frame(minWidth: 32, minHeight: 44)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityLabel(L10n.Shell.BuildStudio.nextPart.key)
                        .accessibilityIdentifier("world_gizmo_next_part_button")
                    }
                }

                Button {
                    controller.buildSelection.multiSelectMode.toggle()
                } label: {
                    let count = controller.buildSelection.selectionCount
                    Label(count > 1 ? "Multi (\(count))" : "Multi", systemImage: "square.stack.3d.up")
                        .linkpointFont(.caption, weight: .semibold)
                        .frame(minHeight: 44)
                        .padding(.horizontal, 6)
                }
                .buttonStyle(.bordered)
                .tint(controller.buildSelection.multiSelectMode ? Color.accentColor : .secondary)
                .accessibilityLabel(L10n.Shell.BuildStudio.toggleMultiselectA11y.key)
                .accessibilityValue(
                    BuildStudioSaleAndStatusLabels
                        .localized(in: locale)
                        .multiSelectStatus(
                            enabled: controller.buildSelection
                                .multiSelectMode
                        )
                )
                .accessibilityIdentifier("world_gizmo_multiselect_toggle")
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
        }
        .background(
            theme.translucentSurfaceStyle(.regularMaterial, reduceTransparency: reduceTransparency),
            in: RoundedRectangle(cornerRadius: 12)
        )
        .accessibilityIdentifier("world_gizmo_toolbar")
    }

    #if canImport(AppKit)
        private func presentDesktopObjectContextMenu(
            for pick: WorldPickResult,
            at point: CGPoint,
            in sourceView: NSView
        ) {
            controller.handlePick(pick)
            let resolved = resolvedPickActions(for: pick)
            let resolvedPayTarget = WorldViewportActionCoordinator.paymentTarget(for: pick)
                ?? resolved.paymentTarget
            let resolvedInspectObject = pick.fullId != nil
                ? WorldViewportActionCoordinator.inspectObject(for: pick)
                : resolved.object
            let canSit = WorldViewportActionCoordinator.canSit(on: pick) && !resolved.isAvatar

            var actions: [DesktopObjectContextMenuAction] = []
            if resolved.isAvatar {
                var addedSection = false
                for section in WorldPickAvatarActionSection.allCases {
                    let sectionActions = resolved.avatarActions.filter { $0.section == section }
                    guard !sectionActions.isEmpty else { continue }
                    if addedSection {
                        actions.append(.separator)
                    }
                    for avatarAction in sectionActions {
                        let title = avatarActionL10nKey(for: avatarAction).localized(in: locale)
                        actions.append(
                            DesktopObjectContextMenuAction(
                                title: title,
                                isEnabled: avatarAction.isEnabled,
                                toolTip: avatarAction.disabledReason
                            ) {
                                executeAvatarPickAction(avatarAction, pick: pick, resolved: resolved)
                            }
                        )
                    }
                    addedSection = true
                }
            } else {
                if resolved.showTouch {
                    actions.append(
                        DesktopObjectContextMenuAction(title: "Touch") {
                            if let notice = touchBlockedNotice(for: pick) {
                                controller.buildStatusMessage = notice
                            } else {
                                commerceInventoryStore.touchObject(
                                    localId: pick.localId,
                                    face: pick.face,
                                    uv: (pick.uv.x, pick.uv.y),
                                    st: (pick.st.x, pick.st.y)
                                )
                            }
                        }
                    )
                }
                if resolved.showBuy, let buyLabel = resolved.localizedBuyLabel(buyWord: L10n.Shell.Docked.areaBuyAction.localized(in: locale)) {
                    actions.append(
                        DesktopObjectContextMenuAction(title: "\(buyLabel)…") {
                            openBuySheet(for: pick)
                        }
                    )
                }
                if resolved.showOpen {
                    actions.append(
                        DesktopObjectContextMenuAction(title: "Open") {
                            inspectedObjectFocus = .contents
                            inspectedObject = resolvedInspectObject
                        }
                    )
                }
                if canSit {
                    actions.append(
                        DesktopObjectContextMenuAction(title: "Sit Here") {
                            performSit(on: pick)
                        }
                    )
                }
                if let resolvedPayTarget {
                    actions.append(
                        DesktopObjectContextMenuAction(title: "Pay…") {
                            paymentTarget = resolvedPayTarget
                        }
                    )
                }
                if resolved.showTake {
                    actions.append(
                        DesktopObjectContextMenuAction(title: "Take") {
                            performTake(pick: pick)
                        }
                    )
                }
                if resolved.showTakeCopy {
                    actions.append(
                        DesktopObjectContextMenuAction(title: "Take Copy") {
                            performTakeCopy(pick: pick)
                        }
                    )
                }
                actions.append(
                    DesktopObjectContextMenuAction(title: "Inspect") {
                        inspectedObjectFocus = .overview
                        inspectedObject = resolvedInspectObject
                    }
                )
                if resolved.showBuild {
                    actions.append(
                        DesktopObjectContextMenuAction(title: "Open in Build Studio") {
                            shellCommandRouter.openBuildStudio(
                                for: DesktopBuildStudioSelection(
                                    localId: pick.localId,
                                    objectId: pick.fullId,
                                    label: pick.label,
                                    initialFaceIndex: pick.face
                                )
                            )
                        }
                    )
                }
                if resolved.showTextureRefresh {
                    actions.append(
                        DesktopObjectContextMenuAction(
                            title: TextureRefreshLabels.localized(in: locale).action
                        ) {
                            performTextureRefresh(pick: pick, isAvatar: false)
                        }
                    )
                }
                if resolved.showDerender {
                    actions.append(
                        DesktopObjectContextMenuAction(title: L10n.Shell.Ui.derender.localized(in: locale)) {
                            performDerender(pick: pick, isAvatar: false, permanent: false)
                        }
                    )
                    actions.append(
                        DesktopObjectContextMenuAction(title: L10n.Shell.Ui.blacklist.localized(in: locale)) {
                            performDerender(pick: pick, isAvatar: false, permanent: true)
                        }
                    )
                }
                if resolved.showDelete {
                    actions.append(
                        DesktopObjectContextMenuAction(title: "Delete…") {
                            pendingDeletePick = pick
                        }
                    )
                }
            }

            DesktopObjectContextMenuPresenter.present(
                title: pick.label,
                actions: actions,
                at: point,
                in: sourceView
            )
        }
    #endif
}

/// Identifiable wrapper for presenting `ObjectBuySheetView` directly from a 3D pick.
private struct WorldPickBuyTarget: Identifiable {
    let pick: WorldPickResult
    var id: Int64 { pick.localId }
}

// MARK: - Viewport Frame Capture Anchor

#if canImport(UIKit)
    /// Holds a weak reference to the viewport anchor `UIView` so Phototools can
    /// freeze the hosting `UIViewController`'s viewport bounds without capturing
    /// presented modal sheets or surrounding docked chrome, and without modifying
    /// `MetalWorldRenderer`.
    @MainActor
    private final class SnapshotViewportCaptureBox {
        weak var anchorView: UIView?

        func captureImage() -> UIImage? {
            guard let anchor = anchorView else {
                return nil
            }
            let targetView = hostingViewControllerView(from: anchor) ?? anchor.superview ?? anchor
            guard targetView.bounds.width > 0,
                  targetView.bounds.height > 0 else {
                return nil
            }

            let cropRect = anchor.convert(anchor.bounds, to: targetView)
            guard cropRect.width > 0, cropRect.height > 0 else {
                return nil
            }

            let format = UIGraphicsImageRendererFormat()
            format.scale = Self.resolvedDisplayScale(for: targetView)
            format.opaque = true
            let renderer = UIGraphicsImageRenderer(size: cropRect.size, format: format)
            return renderer.image { ctx in
                ctx.cgContext.translateBy(x: -cropRect.origin.x, y: -cropRect.origin.y)
                targetView.drawHierarchy(in: targetView.bounds, afterScreenUpdates: true)
            }
        }

        private static func resolvedDisplayScale(for view: UIView) -> CGFloat {
            #if os(iOS)
                if let windowScale = view.window?.windowScene?.screen.scale, windowScale > 0 {
                    return windowScale
                }
            #endif
            if view.traitCollection.displayScale > 0 {
                return view.traitCollection.displayScale
            }
            return 2.0
        }

        private func hostingViewControllerView(from view: UIView) -> UIView? {
            var responder: UIResponder? = view.next
            while let current = responder {
                if let vc = current as? UIViewController {
                    return vc.view
                }
                responder = current.next
            }
            return nil
        }
    }

    private struct SnapshotViewportCaptureAnchor: UIViewRepresentable {
        let box: SnapshotViewportCaptureBox

        func makeUIView(context: Context) -> UIView {
            let view = UIView(frame: .zero)
            view.isUserInteractionEnabled = false
            view.backgroundColor = .clear
            box.anchorView = view
            return view
        }

        func updateUIView(_ uiView: UIView, context: Context) {
            box.anchorView = uiView
        }
    }
#elseif canImport(AppKit)
    /// Holds a weak reference to the viewport anchor `NSView` so Phototools can
    /// freeze the hosting window content view's viewport bounds on macOS without
    /// capturing presented sheets or surrounding window chrome.
    @MainActor
    private final class SnapshotViewportCaptureBox {
        weak var anchorView: NSView?

        func captureImage() -> NSImage? {
            guard let anchor = anchorView else {
                return nil
            }
            let targetView = anchor.window?.contentView ?? anchor.superview ?? anchor
            guard targetView.bounds.width > 0,
                  targetView.bounds.height > 0 else {
                return nil
            }

            let cropRect = anchor.convert(anchor.bounds, to: targetView)
            guard cropRect.width > 0, cropRect.height > 0,
                  let rep = targetView.bitmapImageRepForCachingDisplay(in: cropRect) else {
                return nil
            }
            targetView.cacheDisplay(in: cropRect, to: rep)
            let image = NSImage(size: cropRect.size)
            image.addRepresentation(rep)
            return image
        }
    }

    private struct SnapshotViewportCaptureAnchor: NSViewRepresentable {
        let box: SnapshotViewportCaptureBox

        func makeNSView(context: Context) -> NSView {
            let view = NSView(frame: .zero)
            box.anchorView = view
            return view
        }

        func updateNSView(_ nsView: NSView, context: Context) {
            box.anchorView = nsView
        }
    }

    private struct DesktopObjectContextMenuAction {
        let title: String
        let isEnabled: Bool
        let isSeparator: Bool
        let toolTip: String?
        let handler: @MainActor () -> Void

        static var separator: DesktopObjectContextMenuAction {
            DesktopObjectContextMenuAction(
                title: "",
                isEnabled: false,
                isSeparator: true,
                toolTip: nil,
                handler: {}
            )
        }

        init(
            title: String,
            isEnabled: Bool = true,
            isSeparator: Bool = false,
            toolTip: String? = nil,
            handler: @escaping @MainActor () -> Void
        ) {
            self.title = title
            self.isEnabled = isEnabled
            self.isSeparator = isSeparator
            self.toolTip = toolTip
            self.handler = handler
        }
    }

    @MainActor
    private final class DesktopMenuActionTrampoline: NSObject {
        let handler: @MainActor () -> Void

        init(handler: @escaping @MainActor () -> Void) {
            self.handler = handler
        }

        @objc func invoke(_ sender: Any?) {
            _ = sender
            handler()
        }
    }

    @MainActor
    private enum DesktopObjectContextMenuPresenter {
        static func present(
            title: String,
            actions: [DesktopObjectContextMenuAction],
            at point: CGPoint,
            in view: NSView
        ) {
            let menu = NSMenu(title: title)
            menu.autoenablesItems = false
            let header = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            header.isEnabled = false
            menu.addItem(header)
            menu.addItem(.separator())

            for action in actions {
                if action.isSeparator {
                    menu.addItem(.separator())
                    continue
                }
                let item: NSMenuItem
                if action.isEnabled {
                    let trampoline = DesktopMenuActionTrampoline(handler: action.handler)
                    item = NSMenuItem(
                        title: action.title,
                        action: #selector(DesktopMenuActionTrampoline.invoke(_:)),
                        keyEquivalent: ""
                    )
                    item.target = trampoline
                    item.representedObject = trampoline
                    item.isEnabled = true
                } else {
                    item = NSMenuItem(title: action.title, action: nil, keyEquivalent: "")
                    item.isEnabled = false
                }
                item.toolTip = action.toolTip
                menu.addItem(item)
            }

            menu.popUp(positioning: nil, at: point, in: view)
        }
    }
#endif

/// Session 1624: peripheral sound-radar ring (mirror cycle 800
/// policy, now wired). Blips sit on a listener-relative ring —
/// top is ahead, right is right — sized by nothing, faded by
/// intensity, coloured by kind. Non-interactive so world touches
/// pass through; VoiceOver gets a count + loudest-direction
/// summary instead of per-blip elements.
struct SoundRadarRingView: View {
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointHighContrast) private var highContrast
    @Environment(\.linkpointColourblindPreset) private var colourblindPreset

    let blips: [SoundRadarBlip]

    var body: some View {
        ZStack {
            Circle()
                .strokeBorder(theme.scheme.inverseOnSurface.color.opacity(0.35), lineWidth: 1)
            Circle()
                .fill(theme.scheme.inverseOnSurface.color.opacity(0.8))
                .frame(width: 4, height: 4)
            ForEach(blips, id: \.id) { blip in
                Circle()
                    .fill(color(for: blip.kind).opacity(
                        Double(max(blip.intensity, 0.25))
                    ))
                    .frame(width: 8, height: 8)
                    .offset(
                        x: CGFloat(sin(blip.azimuthRad)) * 30,
                        y: -CGFloat(cos(blip.azimuthRad)) * 30
                    )
            }
        }
        .frame(width: 72, height: 72)
        .background(theme.scheme.scrim.color.opacity(0.35), in: Circle())
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySummary)
        .accessibilityIdentifier("world_sound_radar_ring")
    }

    private func color(for kind: SoundRadarBlipKind) -> Color {
        switch kind {
        case .voice:
            return theme.statusChromeColor(
                .positive,
                colourblindPreset: colourblindPreset,
                highContrast: highContrast,
                on: theme.scheme.scrim
            )
        case .avatarSound:
            return theme.statusChromeColor(
                .warning,
                colourblindPreset: colourblindPreset,
                highContrast: highContrast,
                on: theme.scheme.scrim
            )
        case .objectSound:
            return theme.extra.info.color
        }
    }

    private var accessibilitySummary: String {
        guard let loudest = blips.max(by: { $0.intensity < $1.intensity }) else {
            return "Sound radar: no nearby sounds"
        }
        let noun = blips.count == 1 ? "sound" : "sounds"
        return "Sound radar: \(blips.count) nearby \(noun), "
            + "loudest \(loudest.compassDirection)"
    }
}

private enum PendingWorldParcelMediaLaunch {
    case directVideo(ParcelVideoTarget)
    case webPage(ObjectMediaSnapshot)
}
