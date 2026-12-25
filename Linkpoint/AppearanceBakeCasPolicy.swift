// Mirror cycle 536 (iOS): Android PR #382 merge fea8865c
// bundled appearance slice, split out unmirrored in cycle 512.
// Origin semantics (ViewerSession + AppearanceBakeCoordinator):
// (1) legacy bakes serialise on a mutex: a new bake cancels the
// previous job, then waits its turn and re-checks cancellation
// before publishing the Baking state; (2) AgentWearablesRequest
// is compare-and-set once-only in the two unsynced outfit paths;
// (3) an immediate legacy sync (SSA disabled) cancels the
// pending debounced bake, ORs the pending rebake flag into the
// dispatch, unions pending + new forced-rebake indices, and
// clears the pending slot so the debounced job can never fire
// afterwards and clobber the forced indices.
//
// iOS PARAMETERS (translation, never Android/macOS copy):
// single-window touch shell, @MainActor-owned state instead of
// a coroutine mutex — Swift structured concurrency gives the
// same serialisation via a generation token: only the current
// generation may publish bake state, a superseded generation
// that wakes late is dropped (the ensureActive re-check).
// Background limits: a bake dispatched while the scene is
// backgrounded is held as pending, not started, because iOS
// may suspend the process mid-handshake; it dispatches on
// scene activation, coalesced with anything queued meanwhile.
// Safe areas / touch: no geometry here; the rebake affordance
// stays a >=44pt control in the outfit sheet (existing views).
// Entitlements: no new capability; legacy bake rides the
// existing circuit, SSA rides UpdateAvatarAppearance.
//
// Credited, not duplicated: AppearanceWire148Policy (cycle 488
// once-only predicate + cached-texture merge),
// WearablesController.requestWearablesIfNeeded (mark-synced-
// first live path), SsaShapeSyncCoordinator (SSA bake tasks).
// This policy owns only the missing scheduler contract.
//
// Origin defects recorded, not copied: (1) the CAS flag is
// never reset, so a reconnect would not re-request wearables —
// here login/disconnect/region-handover reset it; (2) queued
// legacy bakes serialise instead of coalescing, so N rapid
// outfit changes run N full bakes — here a superseded pending
// bake coalesces into the newest dispatch (indices unioned,
// rebake ORed), only an already-running bake finishes.

import Foundation

/// Pure scheduler contract for legacy appearance bake +
/// once-only wearables request. The live controller owns
/// timers/tasks and applies the returned effects.
enum AppearanceBakeCasPolicy {
    struct State: Equatable {
        /// Debounced bake waiting out its debounce window.
        var pendingRebake: Bool = false
        var pendingForcedIndices: Set<Int> = []
        var hasPendingDebounced: Bool = false
        /// Generation of the bake currently running (0 = none).
        var runningGeneration: Int = 0
        var nextGeneration: Int = 1
        /// Once-only AgentWearablesRequest CAS flag.
        var wearablesRequestSent: Bool = false
        var wearablesSyncedFromServer: Bool = false
        /// Scene foreground; background holds dispatch (iOS
        /// suspension would strand the bake handshake).
        var sceneActive: Bool = true
    }

    enum Effect: Equatable {
        case cancelDebouncedBake
        /// Cancel the already-started legacy bake of this
        /// generation AND wait for it to stop (Android
        /// c3c21b5d cancel + join) before the explicit
        /// save publishes any terminal state.
        case cancelAndAwaitRunningLegacyBake(generation: Int)
        case dispatchLegacyBake(
            generation: Int, isRebake: Bool, forcedIndices: Set<Int>
        )
        case holdForSceneActivation
        case sendWearablesRequest
        case none
    }

    // MARK: - Debounced scheduling (wear-item path)

    /// Queue/coalesce a debounced legacy bake. Rebake ORs and
    /// forced indices union across the debounce window, exactly
    /// as the origin schedule lock accumulates them.
    static func scheduleDebounced(
        _ state: inout State, isRebake: Bool, forcedIndices: Set<Int>
    ) {
        state.pendingRebake = state.pendingRebake || isRebake
        state.pendingForcedIndices.formUnion(forcedIndices)
        state.hasPendingDebounced = true
    }

    /// Debounce elapsed: dispatch the accumulated bake unless
    /// the scene is backgrounded, in which case it stays
    /// pending for activation. Returns the dispatch effect.
    static func debounceElapsed(_ state: inout State) -> Effect {
        guard state.hasPendingDebounced else { return .none }
        guard state.sceneActive else { return .holdForSceneActivation }
        return takePendingAsDispatch(&state, extraRebake: false,
                                     extraIndices: [])
    }

    // MARK: - Immediate legacy sync (manual rebake path)

    /// Origin #382: immediate + SSA disabled cancels the
    /// debounced bake and dispatches now with merged state.
    /// With SSA enabled this is not the legacy path at all —
    /// pending legacy state is left untouched for the SSA
    /// coordinator. Backgrounded scene holds the merged
    /// dispatch as pending instead of starting it.
    static func immediateLegacySync(
        _ state: inout State, isRebake: Bool,
        forcedIndices: Set<Int>, ssaEnabled: Bool
    ) -> [Effect] {
        guard !ssaEnabled else { return [.none] }
        var effects: [Effect] = []
        if state.hasPendingDebounced {
            effects.append(.cancelDebouncedBake)
        }
        guard state.sceneActive else {
            scheduleDebounced(&state, isRebake: isRebake,
                              forcedIndices: forcedIndices)
            effects.append(.holdForSceneActivation)
            return effects
        }
        effects.append(takePendingAsDispatch(
            &state, extraRebake: isRebake, extraIndices: forcedIndices
        ))
        return effects
    }

    private static func takePendingAsDispatch(
        _ state: inout State, extraRebake: Bool, extraIndices: Set<Int>
    ) -> Effect {
        let rebake = state.pendingRebake || extraRebake
        var indices = state.pendingForcedIndices
        indices.formUnion(extraIndices)
        state.pendingRebake = false
        state.pendingForcedIndices = []
        state.hasPendingDebounced = false
        // Serialisation: dispatching supersedes any running
        // bake; its generation can no longer publish state.
        let generation = state.nextGeneration
        state.nextGeneration += 1
        state.runningGeneration = generation
        return .dispatchLegacyBake(
            generation: generation, isRebake: rebake,
            forcedIndices: indices
        )
    }

    // MARK: - Bake completion (mutex ensureActive twin)

    /// Only the current generation may publish Baking /
    /// Succeeded / Failed. A superseded bake that wakes after
    /// cancellation publishes nothing.
    static func mayPublishBakeState(
        _ state: State, generation: Int
    ) -> Bool {
        generation != 0 && generation == state.runningGeneration
    }

    static func bakeFinished(_ state: inout State, generation: Int) {
        if state.runningGeneration == generation {
            state.runningGeneration = 0
        }
    }

    // MARK: - Explicit appearance save preemption

    /// Session 1889, Android c3c21b5d ("Wait for started
    /// legacy bake before explicit appearance save"): an
    /// explicit appearance save first cancels the pending
    /// debounced bake, then cancels AND waits for a legacy
    /// bake that already started, and only then publishes
    /// its terminal state -- otherwise the late legacy
    /// bake overwrites e.g. a no-modify save failure.
    /// Pending forced indices are dropped, not merged:
    /// the explicit save supersedes them. The running
    /// generation is invalidated here, so a bake that
    /// wakes after cancellation publishes nothing
    /// (mayPublishBakeState). The caller applies the
    /// effects in order, awaits the cancel-and-await
    /// effect to completion, re-checks its own
    /// cancellation (Android ensureActive after join),
    /// and holds save serialisation throughout so no new
    /// bake can dispatch in between. An empty result
    /// means nothing was pending or running.
    static func explicitAppearanceSavePreemption(
        _ state: inout State
    ) -> [Effect] {
        var effects: [Effect] = []
        if state.hasPendingDebounced {
            effects.append(.cancelDebouncedBake)
        }
        state.pendingRebake = false
        state.pendingForcedIndices = []
        state.hasPendingDebounced = false
        if state.runningGeneration != 0 {
            effects.append(.cancelAndAwaitRunningLegacyBake(
                generation: state.runningGeneration
            ))
            state.runningGeneration = 0
        }
        return effects
    }

    /// Terminal-state gate after preemption effects have
    /// completed: the save itself must not have been
    /// cancelled while waiting, the preempted generation
    /// must no longer be able to publish, and no other
    /// bake may have started in the meantime.
    static func explicitSaveMayPublishTerminal(
        _ state: State,
        preemptedGeneration: Int,
        saveCancelled: Bool
    ) -> Bool {
        !saveCancelled
            && state.runningGeneration == 0
            && !mayPublishBakeState(
                state, generation: preemptedGeneration)
    }

    // MARK: - Scene lifecycle

    /// Activation flushes a held pending bake as one coalesced
    /// dispatch; backgrounding only flips the gate (a running
    /// bake is left to finish or be superseded, never killed
    /// mid-handshake by policy).
    static func sceneActiveChanged(
        _ state: inout State, active: Bool
    ) -> Effect {
        state.sceneActive = active
        guard active, state.hasPendingDebounced else { return .none }
        return takePendingAsDispatch(&state, extraRebake: false,
                                     extraIndices: [])
    }

    // MARK: - Once-only wearables request (CAS twin)

    /// Compare-and-set: first unsynced outfit action sends
    /// AgentWearablesRequest, later ones do not, and a synced
    /// session never sends. Unlike the origin, the flag resets
    /// on login/disconnect/handover (see resetForNewSession).
    static func claimWearablesRequest(_ state: inout State) -> Effect {
        guard AppearanceWire148Policy.shouldSendWearablesRequest(
            syncedFromServer: state.wearablesSyncedFromServer,
            alreadySent: state.wearablesRequestSent
        )
        else { return .none }
        state.wearablesRequestSent = true
        return .sendWearablesRequest
    }

    static func wearablesSynced(_ state: inout State) {
        state.wearablesSyncedFromServer = true
    }

    /// Login, disconnect, and region handover all start a
    /// fresh once-only window and drop stale pending bakes;
    /// a running bake is superseded (generation invalidated).
    static func resetForNewSession(_ state: inout State) {
        state.wearablesRequestSent = false
        state.wearablesSyncedFromServer = false
        state.pendingRebake = false
        state.pendingForcedIndices = []
        state.hasPendingDebounced = false
        state.runningGeneration = 0
    }
}

/// Session 1939 (iOS): stale legacy-bake commit guard,
/// Android d1d5f561 (SceneStore.commitPersistedVisualParams
/// expectedAppearanceVersion/expectedCofVersion, fed by
/// performLegacyBake's bake-start snapshot, -1/-1 when no
/// appearance existed yet). The bake snapshots persisted
/// visual params, fetches wearables asynchronously, then
/// commits snapshot-derived params; an authoritative
/// AvatarAppearance landing mid-fetch carries newer
/// clean-slot bytes that the stale commit must not roll
/// back in either the preview or the persisted baseline.
///
/// iOS PARAMETERS: the live store applies this decision
/// atomically inside its @MainActor mutation (the Android
/// avatarStates.compute twin) -- check and write are one
/// step, never check-then-write across an await. A drop
/// bumps no revision counters. Local preview applies
/// preserve both stored versions, so they never trip the
/// guard; the wearable-save caller passes no expectation
/// and is unchanged. No new entitlement or geometry.
enum LegacyBakeCommitGuardPolicy {
    /// Appearance/COF version pair identifying the snapshot
    /// a caller's parameters were derived from.
    struct Versions: Equatable {
        var appearance: Int
        var cof: Int
    }

    /// Expectation for a bake-start snapshot: the snapshot's
    /// versions, or -1/-1 when no appearance existed yet, so
    /// an appearance arriving mid-fetch trips the guard.
    static func expectedVersions(
        snapshot: Versions?
    ) -> Versions {
        snapshot ?? Versions(appearance: -1, cof: -1)
    }

    enum Decision: Equatable {
        /// Write the supplied params and bump revisions.
        case commit
        /// Stored versions moved since the caller's
        /// snapshot: drop the commit whole, bump nothing.
        case dropStaleSnapshot
        /// Both param arrays empty: Android early return,
        /// checked before the version guard.
        case ignoreEmpty
    }

    /// What the store does with one commit attempt.
    struct Plan: Equatable {
        var decision: Decision
        /// Preview params replaced (only when supplied
        /// non-empty; empty keeps the stored preview).
        var replacesPreview: Bool
        /// Persisted baseline replaced (same empty rule).
        var replacesPersisted: Bool
        /// Revision/appearance-revision/version bumps run
        /// only on a real commit.
        var bumpsRevisions: Bool
    }

    static func plan(
        persistedCount: Int,
        previewCount: Int,
        stored: Versions?,
        expected: Versions?
    ) -> Plan {
        if persistedCount == 0 && previewCount == 0 {
            return Plan(
                decision: .ignoreEmpty,
                replacesPreview: false,
                replacesPersisted: false,
                bumpsRevisions: false)
        }
        // No expectation (wearable-save caller) or no stored
        // state yet (commit creates the base, appearance 1 /
        // COF 0 on Android): the guard cannot trip.
        if let expected, let stored,
            stored.appearance != expected.appearance
                || stored.cof != expected.cof
        {
            return Plan(
                decision: .dropStaleSnapshot,
                replacesPreview: false,
                replacesPersisted: false,
                bumpsRevisions: false)
        }
        return Plan(
            decision: .commit,
            replacesPreview: previewCount > 0,
            replacesPersisted: persistedCount > 0,
            bumpsRevisions: true)
    }
}
