import Foundation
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

/// The live half of the D261 client-side AO. The sheet
/// reads `runtime` for the "Playing now" feedback; the
/// world view calls `evaluate` on its locomotion tick.
@MainActor
final class ClientAoSessionAdapter: ObservableObject {
    /// Live UI telemetry for the sheet: enabled, active
    /// set, detected slot, what is playing now. Empty
    /// (defaults) while no session is attached.
    @Published private(set) var runtime: ClientAoRuntimeState = ClientAoRuntimeState()

    /// True while a live session is attached. The sheet
    /// reads "Not connected" until the app attaches one
    /// on login (see the `LinkpointApp.swift` patch in
    /// the landing note).
    @Published private(set) var isConnected: Bool = false

    /// The last apply failure, in plain words, or nil
    /// when the last action succeeded. The sheet shows
    /// this; it never shows a stack trace.
    @Published private(set) var lastError: String?

    /// The last locomotion snapshot, for the sheet's Next
    /// Stand button and profile-change re-evaluation.
    /// Neutral (standing) until the world view feeds
    /// real locomotion.
    private(set) var lastLocomotion: ClientAoLocomotionState = ClientAoLocomotionState()

    #if canImport(UIKit)
        private weak var bridge: SessionBridge?
    #endif
    private let controller = ClientAoController()

    // MARK: - Session cycle

    /// Attach the session bridge. The app calls this
    /// once the login state becomes `.connected`. The
    /// controller resets so the first post-login
    /// evaluate starts clean — a stale "playing" asset
    /// from the previous login must never suppress the
    /// first start (the controller only sends diffs).
    #if canImport(UIKit)
        func attach(bridge: SessionBridge) {
            self.bridge = bridge
            isConnected = true
            _ = controller.reset()
            runtime = ClientAoRuntimeState()
            lastError = nil
        }
    #endif

    /// Detach on logout / teardown. The read-out clears
    /// with the session and the controller resets; the
    /// core's own animations are cleared by the
    /// disconnect itself (`ownAnimations` is cleared on
    /// disconnect), so no stop is sent here — the
    /// circuit is gone, and sending into it would be
    /// faked traffic.
    func detach() {
        #if canImport(UIKit)
            bridge = nil
        #endif
        isConnected = false
        _ = controller.reset()
        runtime = ClientAoRuntimeState()
        lastLocomotion = ClientAoLocomotionState()
        lastError = nil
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
        forceNextStand: Bool = false
    ) -> [(UUID, Bool)] {
        lastLocomotion = locomotion
        let (updates, newRuntime) = controller.evaluate(
            profile: profile, locomotion: locomotion, nowMs: nowMs, forceNextStand: forceNextStand
        )
        runtime = newRuntime
        #if canImport(UIKit)
            guard isConnected, let bridge else { return updates }
            apply(updates, via: bridge)
        #endif
        return updates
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

    /// Apply one evaluate() diff through the proven
    /// per-animation send pair on the bridge. The diff
    /// is at most two toggles, applied stop-then-start.
    /// The bridge is itself a no-op while disconnected,
    /// so this is double-guarded with `isConnected`.
    #if canImport(UIKit)
        private func apply(_ updates: [(UUID, Bool)], via bridge: SessionBridge) {
            for (assetId, start) in updates {
                if start {
                    bridge.startAnimation(id: assetId.uuidString.lowercased())
                } else {
                    bridge.stopAnimation(id: assetId.uuidString.lowercased())
                }
            }
        }
    #endif
}
