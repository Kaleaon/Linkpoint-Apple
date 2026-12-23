import Foundation
import Observation
import SwiftUI

// MARK: - Client-side AO session adapter (D261) — iOS shell side

//
// The adapter owns the live half of the D261 client-side
// AO: it holds the `ClientAoController`, evaluates the
// store's profile against locomotion snapshots, and
// applies the resulting `(assetId, start)` diffs to the
// session. It owns no profile itself — the sheet edits
// the store, the world view (when it lands) feeds
// locomotion, and this adapter is the seam between them.
//
// LIVE-APPLY PATH (D-D261-6 — iOS adaptation): the
// trunk's batched `ViewerSession.sendAnimations
// (updates)` (Android `ViewerSession.kt:3612`) does NOT
// exist in linkpoint-base — 0 hits in the remote base
// `ViewerSession.kt` (blob `1188ea69…`, read at remote
// base main `f251ca87` by the macOS leg of this cycle;
// the local base-seed copy differs from remote for that
// file, so the remote blob is the authority). What DOES
// exist, public and already called by the iOS shell
// (`TextModeView.swift:394` / `:401`), is the proven
// per-animation pair on the bridge —
// `SessionBridge.startAnimation(id:)` /
// `stopAnimation(id:)` (`SessionBridge.swift:4318` /
// `:4325`): one AgentAnimation toggle out each, via the
// core's own batched codec (`sendOwnAnimations`,
// `ViewerSession.kt:2256`, the Slipstream "one message"
// rule applied per toggle), no-op while disconnected.
// The evaluate() diff is at most two toggles (stop the
// previous asset, start the new one), so the adapter
// applies it through those two proven calls: the
// behaviour is the trunk's, the wire shape differs only
// in that two AgentAnimation messages go out instead of
// one batched message. Unlike the macOS adapter, this
// one needs NO framework import and no `Uuid`
// conversion — the bridge takes String UUIDs, and
// `stopAllAnimations` is deliberately NOT used here:
// it is a batched off-toggle PULSE
// (`SessionBridge.swift:4335`), not an AO disable.
//
// BASE FOLLOW-UP (specified, not faked): confirm the
// `sendOwnAnimations(toggles: List<AoToggle>)` Swift
// export shape (`AoToggle` construction from Swift) so
// a future cycle can send the ≤2-toggle diff as ONE
// batched AgentAnimation message, matching the trunk's
// `sendAnimations` exactly. That is a base-side
// confirmation, not shell code — this adapter must not
// re-implement the codec.
//
// CALL POINT (specified, not faked): no world view
// exists yet (D-JOY-6), so nothing calls `evaluate`
// on a tick today. The caller is the world view's
// locomotion tick (or the world input focus
// controller's motion change): it builds a
// `ClientAoLocomotionState` from
// `WorldInputController.axes` —
// `ClientAoLocomotionState.from(axes:isFlying:
// isRunning:isSeated:isGroundSitting:)` — and calls
// `evaluate(profile:locomotion:nowMs:)`; the adapter
// remembers the last locomotion so the sheet's Next
// Stand button and the profile-change re-evaluation
// have a snapshot to work from. Until then the
// controller is testable standalone and the sheet edits
// the profile — neither is claimed as live.
//
// SIT TRACKING (honest degradation — no session source
// exists yet): `SessionBridge` has no `isSeated` /
// `isFlying` / `isRunning` feed. The adapter tracks
// seated / ground-sitting from the calls the user
// issues: the future world-view call site calls
// `noteSeated(true)` alongside `bridge.sitOnGround()`
// (furniture sit — the sit the smart-sit rule yields
// to) or `noteGroundSitting(true)` alongside the
// ground-sit call, and `noteStandUp()` alongside
// `bridge.standUp()`. Until those calls are wired,
// `isSeated` / `isGroundSitting` stay false and SIT /
// GROUND_SIT can never fire — see the landing note's
// degradation table. Nothing here invents a session
// source.
//
// This adapter is NOT the U-52 animation-override
// adapter: iOS has no U-52 adapter at all, only
// citations (`Poser.swift:525,553`,
// `CmdLinePreferences.swift` `cao`). Different model,
// different folder, different send path. Do not merge
// them.

/// Shape Studio Auto-Stand mount decisions (s1757).
/// Android BodyShapeStudio DisposableEffect calls
/// host.onBodyShapeStudioOpened/Closed; iOS Shape Studio
/// only had a manual toggle, so the persisted
/// pose_stand_auto_stand preference was never consumed
/// on open. Auto-activation additionally refuses to
/// stack on a legacy unmapped-preset stand (runtime
/// active while the controller is inactive) and fails
/// closed offline like startPoseStand; release only
/// ever releases an auto-activated stand, so a manual
/// stand that predates the studio survives closing it.
enum ShapeStudioAutoStandMountPolicy {
    static func shouldAutoActivate(
        autoStand: Bool,
        controllerActive: Bool,
        runtimeActive: Bool,
        connected: Bool,
        hasMappedPreset: Bool
    ) -> Bool {
        autoStand && !controllerActive && !runtimeActive
            && connected && hasMappedPreset
    }

    static func shouldRelease(
        controllerActive: Bool,
        autoActivated: Bool
    ) -> Bool {
        controllerActive && autoActivated
    }
}

/// The live half of the D261 client-side AO. The sheet
/// reads `runtime` for the "Playing now" feedback; the
/// world view calls `evaluate` on its locomotion tick.
@MainActor
@Observable
final class ClientAoSessionAdapter {
    /// Live UI telemetry for the sheet: enabled, active
    /// set, detected slot, what is playing now. Empty
    /// (defaults) while no session is attached.
    private(set) var runtime: ClientAoRuntimeState = ClientAoRuntimeState()

    /// True while a live session is attached. The sheet
    /// reads "Not connected" until the app attaches one
    /// on login (see the `LinkpointApp.swift` patch in
    /// the landing note).
    private(set) var isConnected: Bool = false

    /// The last apply failure, in plain words, or nil
    /// when the last action succeeded. The sheet shows
    /// this; it never shows a stack trace.
    private(set) var lastError: String?

    /// The last locomotion snapshot, for the sheet's Next
    /// Stand button and profile-change re-evaluation.
    /// Neutral (standing) until the world view feeds
    /// real locomotion.
    @ObservationIgnored private(set) var lastLocomotion: ClientAoLocomotionState = ClientAoLocomotionState()

    @ObservationIgnored private weak var inventoryStore: CommerceInventoryStore?
    @ObservationIgnored private let controller = ClientAoController()

    // MARK: - Pose Stand dispatch mount (s1756)

    /// Local-preview stance while offline/deferred, nil
    /// when the stand is dispatched to the session.
    private(set) var poseStandPreviewId: UUID?

    /// s1761: stance the sheet preview row shows;
    /// nil connected or when no preview is set.
    var poseStandPreviewStance: PoseStandStance? {
        PoseStandLocalPreviewPolicy.visibleStance(
            previewId: poseStandPreviewId,
            isConnected: isConnected
        )
    }

    /// c915: animation id the renderer should preview
    /// locally (nil connected / no preview), and the
    /// change hook LinkpointApp wires to the rendering
    /// store. Fired after dispatched effects (incl.
    /// background-deferred flush) and attach/detach.
    var poseStandRendererPreviewId: UUID? {
        PoseStandPreviewRendererPolicy915
            .rendererAnimationId(
                previewId: poseStandPreviewId,
                isConnected: isConnected
            )
    }

    @ObservationIgnored var onPoseStandPreviewChanged:
        ((UUID?) -> Void)?

    private func notifyPoseStandPreviewChanged() {
        onPoseStandPreviewChanged?(
            poseStandRendererPreviewId
        )
    }

    /// The c910 dispatcher lives here, not in the sheet:
    /// the adapter outlives sheet dismissal, so the
    /// caller-monotonic sequence never resets on
    /// re-present and a background-deferred plan can
    /// flush on foreground with no sheet up. Mapped
    /// presets (7 stances) route through
    /// PoseStandController + PoseStandDispatcher910;
    /// the 4 unmapped legacy presets keep the direct
    /// adapter path and never write a stance.
    @ObservationIgnored private var poseStandController =
        PoseStandPreferencesStore().makeController()
    @ObservationIgnored private var poseStandDispatcher =
        PoseStandDispatcher910()
    @ObservationIgnored private var poseStandSequence = 0
    @ObservationIgnored private var poseStandSceneActive = true
    @ObservationIgnored private var lastAoProfile: ClientAoProfile?
    @ObservationIgnored private var pendingPoseStandPreset:
        ClientAoPoseStandPreset?
    @ObservationIgnored private var pendingPoseStandProfile:
        ClientAoProfile?
    @ObservationIgnored private var pendingPoseStandStopAll = false

    /// c912: single pose-stand sheet owner record.
    /// The adapter outlives either sheet, so claim
    /// replaces (never stacks) and a stale release
    /// from a replaced sheet cannot clear the new
    /// owner. Dismissal never deactivates a stand.
    private(set) var poseStandSheetArbitration =
        PoseStandSheetArbitration912()

    @discardableResult
    func claimPoseStandSheet(
        _ owner: PoseStandSheetOwner910
    ) -> PoseStandSheetMountPlan910 {
        poseStandSheetArbitration.claim(owner)
    }

    func releasePoseStandSheet(
        _ owner: PoseStandSheetOwner910
    ) {
        poseStandSheetArbitration.release(owner)
    }

    /// Client-AO TYPING override for the local typing
    /// producer (s1760, Android 546aec92): live runtime
    /// HUD yield + controller selected TYPING index.
    /// Nil keeps the built-in typing animation.
    func typingAnimationId(
        profile: ClientAoProfile
    ) -> UUID? {
        ClientAoTypingOverridePolicy.animationId(
            profile: profile,
            yieldedToHudAo: runtime.yieldedToHudAo,
            selectedIndex: controller
                .selectedIndexForSlot(.typing)
        )
    }

    /// Host scenePhase feed: background defers dispatch
    /// (coalesced to latest), foreground flushes once.
    func setPoseStandSceneActive(_ active: Bool) {
        poseStandSceneActive = active
        guard active else { return }
        let effects = poseStandDispatcher.flushOnForeground()
        guard !effects.isEmpty else { return }
        applyPoseStandEffects(
            effects,
            preset: pendingPoseStandPreset,
            profile: pendingPoseStandProfile,
            stopAllBeforeStart: pendingPoseStandStopAll
        )
        pendingPoseStandPreset = nil
        pendingPoseStandProfile = nil
        pendingPoseStandStopAll = false
    }

    /// Auto-Stand toggle through the controller so the
    /// persisted value and controller state never split.
    func setPoseStandAutoStand(_ enabled: Bool) {
        let transition = poseStandController.setAutoStand(enabled)
        _ = dispatchPoseStand(
            transition, preset: runtime.poseStandPreset,
            profile: lastAoProfile, stopAllBeforeStart: false
        )
    }

    /// Shape Studio opened (Android DisposableEffect
    /// host.onBodyShapeStudioOpened): auto-activate the
    /// persisted selected stance through the s1756
    /// dispatcher when Auto-Stand is on. No-op when
    /// Auto-Stand is off, a stand is already up (mapped
    /// or legacy), or offline.
    func onBodyShapeStudioOpened(
        profile: ClientAoProfile
    ) {
        lastAoProfile = profile
        let preset = poseStandController.state
            .selectedStance.preset
        guard ShapeStudioAutoStandMountPolicy
            .shouldAutoActivate(
                autoStand: poseStandController.state
                    .autoStandOnShapeStudio,
                controllerActive: poseStandController.state.active,
                runtimeActive: runtime.poseStandActive,
                connected: isConnected
                    && (inventoryStore?.isConnected
                        ?? false),
                hasMappedPreset: preset != nil
            ),
            let preset
        else { return }
        let transition = poseStandController
            .onBodyShapeStudioOpened(
                currentAoEnabled: profile.enabled,
                connected: true
            )
        guard transition.state.active else { return }
        _ = dispatchPoseStand(
            transition, preset: preset, profile: profile,
            stopAllBeforeStart: true
        )
    }

    /// Shape Studio closed (Android onDispose
    /// host.onBodyShapeStudioClosed): release only an
    /// auto-activated stand; manual stands stay (the
    /// sheet's own started-in-studio cleanup still runs
    /// after this for stands toggled on inside).
    func onBodyShapeStudioClosed(
        profile: ClientAoProfile
    ) {
        lastAoProfile = profile
        guard ShapeStudioAutoStandMountPolicy
            .shouldRelease(
                controllerActive: poseStandController.state.active,
                autoActivated: poseStandController.state
                    .autoStandActivated
            )
        else { return }
        _ = dispatchPoseStand(
            poseStandController.onBodyShapeStudioClosed(
                connected: isConnected
                    && (inventoryStore?.isConnected
                        ?? false)
            ),
            preset: runtime.poseStandPreset,
            profile: profile, stopAllBeforeStart: false
        )
    }

    func poseStandMountPlan(
        current: PoseStandSheetOwner910,
        requested: PoseStandSheetOwner910
    ) -> PoseStandSheetMountPlan910 {
        PoseStandSheetReconcile910.mountPlan(
            current: current,
            requested: requested
        )
    }

    func handlePoseStandRegionChanged() {
        let transition = poseStandController.onRegionChanged(
            connected: isConnected
        )
        dispatchPoseStand(
            transition,
            preset: nil,
            profile: nil,
            stopAllBeforeStart: false
        )
    }

    func handlePoseStandManualAoChanged(_ enabled: Bool) {
        _ = poseStandController.onManualAoChanged(enabled)
    }

    @discardableResult
    private func dispatchPoseStand(
        _ transition: PoseStandTransition,
        preset: ClientAoPoseStandPreset?,
        profile: ClientAoProfile?,
        stopAllBeforeStart: Bool
    ) -> Bool {
        poseStandSequence += 1
        let plan = PoseStandDispatchPlan910(
            sequence: poseStandSequence,
            effects: PoseStandSheetReconcile910.effects(
                for: transition
            )
        )
        let effects = poseStandDispatcher.submit(
            plan, sceneActive: poseStandSceneActive
        )
        guard !effects.isEmpty else {
            pendingPoseStandPreset = preset
            pendingPoseStandProfile = profile
            pendingPoseStandStopAll = stopAllBeforeStart
            return false
        }
        pendingPoseStandPreset = nil
        pendingPoseStandProfile = nil
        pendingPoseStandStopAll = false
        applyPoseStandEffects(
            effects, preset: preset, profile: profile,
            stopAllBeforeStart: stopAllBeforeStart
        )
        return true
    }

    private func applyPoseStandEffects(
        _ effects: [PoseStandDispatchEffect910],
        preset: ClientAoPoseStandPreset?,
        profile: ClientAoProfile?,
        stopAllBeforeStart: Bool
    ) {
        var stopAllPending = stopAllBeforeStart
        var restoreAo = false
        for effect in effects {
            switch effect {
            case .setAoEnabled(false):
                if let preset {
                    _ = controller.suspendForPoseStand(
                        preset: preset
                    )
                }
                runtime.playingAssetId = nil
                runtime.playingName = nil
            case .setAoEnabled(true):
                restoreAo = true
            case .animation(let id, let start):
                if start, stopAllPending {
                    inventoryStore?.stopAllAnimations()
                    stopAllPending = false
                }
                if start {
                    inventoryStore?.startAnimation(
                        id: id.uuidString.lowercased()
                    )
                } else {
                    inventoryStore?.stopAnimation(
                        id: id.uuidString.lowercased()
                    )
                }
            case .localPreview(let id):
                poseStandPreviewId = id
            case .clearLocalPreview:
                poseStandPreviewId = nil
            case .persistPreferences:
                PoseStandPreferencesStore().save(
                    state: poseStandController.state
                )
            }
        }
        if poseStandController.state.active {
            if let preset {
                _ = controller.suspendForPoseStand(
                    preset: preset
                )
            }
            runtime.poseStandActive = true
            runtime.poseStandPreset =
                preset ?? runtime.poseStandPreset
            runtime.playingAssetId = nil
            runtime.playingName = nil
        } else {
            // Clear suspension even when AO was off (no
            // setAoEnabled(true) effect was emitted).
            controller.resumeFromPoseStand()
            runtime.poseStandActive = false
            runtime.poseStandPreset = nil
            if restoreAo || profile != nil,
               let profile = profile ?? lastAoProfile {
                reevaluate(profile: profile)
            }
        }
        notifyPoseStandPreviewChanged()
    }

    // MARK: - Session cycle

    /// Attach the inventory/animation store once the login state becomes `.connected`.
    func attach(store: CommerceInventoryStore) {
        self.inventoryStore = store
        isConnected = true
        _ = controller.reset()
        poseStandController =
            PoseStandPreferencesStore().makeController()
        poseStandDispatcher = PoseStandDispatcher910()
        poseStandPreviewId = nil
        runtime = ClientAoRuntimeState()
        lastError = nil
        notifyPoseStandPreviewChanged()
    }

    /// Detach on logout / teardown.
    func detach() {
        if isConnected,
           let inventoryStore,
           inventoryStore.isConnected,
           let activePreset = runtime.poseStandPreset ?? controller.poseStandPreset {
            inventoryStore.stopAnimation(id: activePreset.assetId.uuidString.lowercased())
        }
        inventoryStore = nil
        isConnected = false
        _ = poseStandController.onDisconnected()
        poseStandDispatcher = PoseStandDispatcher910()
        poseStandPreviewId = nil
        pendingPoseStandPreset = nil
        pendingPoseStandProfile = nil
        pendingPoseStandStopAll = false
        _ = controller.reset()
        runtime = ClientAoRuntimeState()
        lastLocomotion = ClientAoLocomotionState()
        lastError = nil
        notifyPoseStandPreviewChanged()
    }

    /// Alias the session window's Log Out path uses,
    /// matching the other adapters'
    /// `resetOnDisconnected` spelling.
    func resetOnDisconnected() {
        detach()
    }

    // MARK: - Sit tracking (world-view call site)

    /// Record a furniture sit: call alongside
    /// `bridge.sitOnGround()` (or the furniture-sit
    /// call, when the world view lands it). Feeds the
    /// next evaluate's `isSeated` — the slot the
    /// smart-sit rule yields to when `overrideSits`
    /// is off.
    func noteSeated(_ seated: Bool) {
        lastLocomotion.isSeated = seated
        if seated { lastLocomotion.isGroundSitting = false }
    }

    /// Record a ground sit: call alongside the
    /// ground-sit call, when the world view lands it.
    func noteGroundSitting(_ groundSitting: Bool) {
        lastLocomotion.isGroundSitting = groundSitting
        if groundSitting { lastLocomotion.isSeated = false }
    }

    /// Record flight state (mirror cycle 354): call alongside
    /// the fly toggle. Feeds the next evaluate's `isFlying`.
    func noteFlying(_ flying: Bool) {
        lastLocomotion.isFlying = flying
    }

    /// Build a locomotion snapshot from live axes (mirror
    /// cycle 354): `LocomotionSnapshotFeed` combines the axes
    /// (incl. `axes.runDetent` for `isRunning`) with the
    /// avatar flags tracked by the `note*` hooks above.
    func locomotionSnapshot(axes: WorldInputAxes) -> ClientAoLocomotionState {
        LocomotionSnapshotFeed.snapshot(
            axes: axes,
            avatar: AvatarLocomotionFlags(
                isFlying: lastLocomotion.isFlying,
                isRunning: lastLocomotion.isRunning,
                isSeated: lastLocomotion.isSeated,
                isGroundSitting: lastLocomotion.isGroundSitting
            ),
            runDetent: axes.runDetent
        )
    }

    /// Record standing up: call alongside
    /// `bridge.standUp()`. Clears both sit flags.
    func noteStandUp() {
        lastLocomotion.isSeated = false
        lastLocomotion.isGroundSitting = false
    }

    // MARK: - Evaluate + apply

    /// Evaluate `profile` against `locomotion` at
    /// `nowMs` (milliseconds) and apply the diff to the
    /// attached session. Returns the diff (empty when
    /// nothing changed). With no session attached the
    /// controller still evaluates — the sheet's runtime
    /// read-out stays truthful — but nothing is sent.
    /// The caller is the world view's locomotion tick.
    @discardableResult
    func evaluate(
        profile: ClientAoProfile,
        locomotion: ClientAoLocomotionState,
        nowMs: Int64,
        forceNextStand: Bool = false,
        hudAoConflictDetected: Bool = false,
        hudAoConflictSourceName: String? = nil,
        worldAnimationSourceActive: Bool = false,
        worldAnimationSourceName: String? = nil,
        foreignSeatAnimationActive: Bool = false,
        forceStepDirection: ClientAoStepDirection? = nil,
        selectSlot: ClientAoSlot? = nil,
        selectAssetId: UUID? = nil
    ) -> [(UUID, Bool)] {
        lastAoProfile = profile
        lastLocomotion = locomotion
        let (updates, newRuntime) = controller.evaluate(
            profile: profile,
            locomotion: locomotion,
            nowMs: nowMs,
            forceNextStand: forceNextStand,
            hudAoConflictDetected: hudAoConflictDetected,
            hudAoConflictSourceName: hudAoConflictSourceName,
            worldAnimationSourceActive: worldAnimationSourceActive,
            worldAnimationSourceName: worldAnimationSourceName,
            foreignSeatAnimationActive: foreignSeatAnimationActive,
            forceStepDirection: forceStepDirection,
            selectSlot: selectSlot,
            selectAssetId: selectAssetId
        )
        runtime = newRuntime
        guard isConnected, let inventoryStore, inventoryStore.isConnected else { return updates }
        apply(updates, via: inventoryStore)
        return updates
    }

    /// Clears the AO controller's playing asset slot only if `assetId` matches the
    /// currently playing AO animation, without disabling or pausing the client-side AO.
    @discardableResult
    func clearPlayingAssetIfMatched(_ assetId: UUID) -> Bool {
        let cleared = controller.clearPlayingAsset(assetId)
        if cleared {
            runtime.playingAssetId = controller.currentPlayingAssetId()
        }
        return cleared
    }

    // MARK: - Pose Stand lifecycle

    /// Enter built-in Pose Stand mode: pause the Client AO without mutating
    /// the persisted `ClientAoProfile.enabled` flag, stop active avatar
    /// animations, and start the selected fitting pose. Offline, a mapped
    /// stance previews locally (s1761, Android connected=false: no
    /// AgentAnimation packets); unmapped legacy presets fail closed.
    @discardableResult
    func startPoseStand(preset: ClientAoPoseStandPreset = .defaultPreset) -> Bool {
        let connected = isConnected
            && (inventoryStore?.isConnected ?? false)
        if runtime.poseStandActive {
            if runtime.poseStandPreset == preset {
                return true
            }
            return selectPoseStandPreset(preset)
        }
        if let stance = preset.stance {
            let transition = poseStandController.activate(
                stance: stance,
                currentAoEnabled: lastAoProfile?.enabled ?? runtime.enabled,
                connected: connected
            )
            return dispatchPoseStand(
                transition, preset: preset,
                profile: lastAoProfile,
                stopAllBeforeStart: true
            )
        }
        guard connected, let inventoryStore else {
            return false
        }
        _ = controller.suspendForPoseStand(preset: preset)
        inventoryStore.stopAllAnimations()
        inventoryStore.startAnimation(id: preset.assetId.uuidString.lowercased())
        runtime.poseStandActive = true
        runtime.poseStandPreset = preset
        runtime.playingAssetId = nil
        runtime.playingName = nil
        return true
    }

    /// Switch the active Pose Stand fitting pose (stop previous pose UUID,
    /// then start the newly selected pose UUID). If Pose Stand is not active,
    /// starts Pose Stand with `preset`.
    @discardableResult
    func selectPoseStandPreset(_ preset: ClientAoPoseStandPreset) -> Bool {
        let connected = isConnected
            && (inventoryStore?.isConnected ?? false)
        if !runtime.poseStandActive {
            return startPoseStand(preset: preset)
        }
        if runtime.poseStandPreset == preset {
            return true
        }
        if let stance = preset.stance,
           poseStandController.state.active {
            let transition =
                poseStandController.selectStance(
                    stance, connected: connected
                )
            return dispatchPoseStand(
                transition, preset: preset,
                profile: lastAoProfile,
                stopAllBeforeStart: false
            )
        }
        // s1761: mapped->unmapped offline keeps the
        // local preview; releasing it into a
        // fail-closed unmapped start would lose it.
        guard connected, let inventoryStore else {
            return false
        }
        if preset.stance == nil,
           poseStandController.state.active {
            // Mapped -> unmapped: release the controller
            // stand first, then the legacy path below
            // suspends AO again for the extra preset.
            _ = dispatchPoseStand(
                poseStandController.deactivate(
                    connected: true
                ),
                preset: runtime.poseStandPreset,
                profile: lastAoProfile,
                stopAllBeforeStart: false
            )
            return startPoseStand(preset: preset)
        }
        if let previous = runtime.poseStandPreset ?? controller.poseStandPreset {
            inventoryStore.stopAnimation(id: previous.assetId.uuidString.lowercased())
        }
        controller.updatePoseStandPreset(preset)
        runtime.poseStandPreset = preset
        inventoryStore.startAnimation(id: preset.assetId.uuidString.lowercased())
        return true
    }

    /// Exit Pose Stand mode, stop the active fitting pose, and re-evaluate
    /// `profile` so an enabled Client AO resumes automatically.
    func stopPoseStand(profile: ClientAoProfile) {
        lastAoProfile = profile
        if poseStandController.state.active {
            _ = dispatchPoseStand(
                poseStandController.deactivate(
                    connected: isConnected
                        && (inventoryStore?.isConnected
                            ?? false)
                ),
                preset: runtime.poseStandPreset,
                profile: profile,
                stopAllBeforeStart: false
            )
            return
        }
        guard runtime.poseStandActive || controller.isPoseStandSuspended else { return }
        let activePreset = runtime.poseStandPreset ?? controller.poseStandPreset
        controller.resumeFromPoseStand()
        if isConnected, let inventoryStore, inventoryStore.isConnected, let activePreset {
            inventoryStore.stopAnimation(id: activePreset.assetId.uuidString.lowercased())
        }
        runtime.poseStandActive = false
        runtime.poseStandPreset = nil
        reevaluate(profile: profile)
    }

    /// Re-evaluate after a profile change (master toggle,
    /// set switch, option change): the trunk's
    /// `ViewerHost` calls `evaluateAoNow()` on every
    /// profile mutation, so disabling the AO stops the
    /// playing animation at once instead of on the next
    /// locomotion tick. Uses the last locomotion
    /// snapshot; a no-op when nothing is attached.
    func reevaluate(profile: ClientAoProfile) {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1_000)
        evaluate(profile: profile, locomotion: lastLocomotion, nowMs: nowMs)
    }

    /// Advance to the next stand animation now (the
    /// sheet's Next Stand button): the trunk's
    /// `cycleAoStandNow` → `evaluateAoNow(forceNextStand:
    /// true)`. Only has an effect while standing with
    /// more than one stand animation in the active set.
    func cycleStandNow(profile: ClientAoProfile) {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1_000)
        evaluate(profile: profile, locomotion: lastLocomotion, nowMs: nowMs, forceNextStand: true)
    }

    /// Transport step (the drawer's previous/next
    /// buttons, `stepAoSlotNow`): shuffle-aware step
    /// within the currently detected slot.
    func stepNow(direction: ClientAoStepDirection, profile: ClientAoProfile) {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1_000)
        evaluate(
            profile: profile, locomotion: lastLocomotion,
            nowMs: nowMs, forceStepDirection: direction
        )
    }

    /// Explicit select (tap-to-play on an assigned
    /// animation, `selectAoSlotAnimation`): plays that
    /// entry when its slot is the resolved slot.
    func selectNow(slot: ClientAoSlot, assetId: UUID, profile: ClientAoProfile) {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1_000)
        evaluate(
            profile: profile, locomotion: lastLocomotion,
            nowMs: nowMs, selectSlot: slot, selectAssetId: assetId
        )
    }

    /// Apply one evaluate() diff through the proven
    /// per-animation send pair on CommerceInventoryStore. The diff
    /// is at most two toggles, applied stop-then-start.
    /// The store is itself a no-op while disconnected,
    /// so this is double-guarded with `isConnected`.
    private func apply(_ updates: [(UUID, Bool)], via store: CommerceInventoryStore) {
        for (assetId, start) in updates {
            if start {
                store.startAnimation(id: assetId.uuidString.lowercased())
            } else {
                store.stopAnimation(id: assetId.uuidString.lowercased())
            }
        }
    }
}
