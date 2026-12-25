// Mirror cycle 536 (iOS): PR #382 appearance-bake/wearables
// CAS slice contract. UNVERIFIED-ON-APPLE.

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class AppearanceBakeCasPolicyTests: XCTestCase {
    typealias P = AppearanceBakeCasPolicy

    func testImmediateCancelsDebouncedAndMerges() {
        var s = P.State()
        P.scheduleDebounced(&s, isRebake: true, forcedIndices: [1, 2])
        let fx = P.immediateLegacySync(
            &s, isRebake: false, forcedIndices: [0], ssaEnabled: false
        )
        XCTAssertEqual(fx.count, 2)
        XCTAssertEqual(fx[0], .cancelDebouncedBake)
        XCTAssertEqual(
            fx[1],
            .dispatchLegacyBake(
                generation: 1, isRebake: true, forcedIndices: [0, 1, 2]
            )
        )
        XCTAssertFalse(s.hasPendingDebounced)
        XCTAssertEqual(P.debounceElapsed(&s), .none)
    }

    func testImmediateWithoutPendingDispatchesAlone() {
        var s = P.State()
        let fx = P.immediateLegacySync(
            &s, isRebake: false, forcedIndices: [0], ssaEnabled: false
        )
        XCTAssertEqual(
            fx,
            [.dispatchLegacyBake(
                generation: 1, isRebake: false, forcedIndices: [0]
            )]
        )
    }

    func testImmediateWithSsaLeavesLegacyPendingUntouched() {
        var s = P.State()
        P.scheduleDebounced(&s, isRebake: false, forcedIndices: [3])
        let fx = P.immediateLegacySync(
            &s, isRebake: true, forcedIndices: [0], ssaEnabled: true
        )
        XCTAssertEqual(fx, [.none])
        XCTAssertTrue(s.hasPendingDebounced)
        XCTAssertEqual(s.pendingForcedIndices, [3])
    }

    func testDebouncedCoalescesRebakeAndIndices() {
        var s = P.State()
        P.scheduleDebounced(&s, isRebake: false, forcedIndices: [1])
        P.scheduleDebounced(&s, isRebake: true, forcedIndices: [2])
        XCTAssertEqual(
            P.debounceElapsed(&s),
            .dispatchLegacyBake(
                generation: 1, isRebake: true, forcedIndices: [1, 2]
            )
        )
        XCTAssertEqual(P.debounceElapsed(&s), .none)
    }

    func testSupersededGenerationCannotPublish() {
        var s = P.State()
        _ = P.immediateLegacySync(
            &s, isRebake: false, forcedIndices: [], ssaEnabled: false
        )
        XCTAssertTrue(P.mayPublishBakeState(s, generation: 1))
        _ = P.immediateLegacySync(
            &s, isRebake: true, forcedIndices: [], ssaEnabled: false
        )
        XCTAssertFalse(P.mayPublishBakeState(s, generation: 1))
        XCTAssertTrue(P.mayPublishBakeState(s, generation: 2))
        P.bakeFinished(&s, generation: 1)
        XCTAssertTrue(P.mayPublishBakeState(s, generation: 2))
        P.bakeFinished(&s, generation: 2)
        XCTAssertFalse(P.mayPublishBakeState(s, generation: 2))
        XCTAssertFalse(P.mayPublishBakeState(s, generation: 0))
    }

    func testBackgroundHoldsAndActivationFlushesCoalesced() {
        var s = P.State()
        XCTAssertEqual(P.sceneActiveChanged(&s, active: false), .none)
        P.scheduleDebounced(&s, isRebake: false, forcedIndices: [1])
        XCTAssertEqual(P.debounceElapsed(&s), .holdForSceneActivation)
        let fx = P.immediateLegacySync(
            &s, isRebake: true, forcedIndices: [0], ssaEnabled: false
        )
        XCTAssertEqual(fx, [.cancelDebouncedBake, .holdForSceneActivation])
        XCTAssertEqual(
            P.sceneActiveChanged(&s, active: true),
            .dispatchLegacyBake(
                generation: 1, isRebake: true, forcedIndices: [0, 1]
            )
        )
    }

    func testWearablesRequestOnceOnlyUntilReset() {
        var s = P.State()
        XCTAssertEqual(P.claimWearablesRequest(&s), .sendWearablesRequest)
        XCTAssertEqual(P.claimWearablesRequest(&s), .none)
        P.resetForNewSession(&s)
        XCTAssertEqual(P.claimWearablesRequest(&s), .sendWearablesRequest)
        P.wearablesSynced(&s)
        P.resetForNewSession(&s)
        P.wearablesSynced(&s)
        XCTAssertEqual(P.claimWearablesRequest(&s), .none)
    }

    func testResetDropsPendingAndInvalidatesRunning() {
        var s = P.State()
        P.scheduleDebounced(&s, isRebake: true, forcedIndices: [1])
        _ = P.immediateLegacySync(
            &s, isRebake: false, forcedIndices: [], ssaEnabled: false
        )
        P.scheduleDebounced(&s, isRebake: false, forcedIndices: [2])
        P.resetForNewSession(&s)
        XCTAssertFalse(s.hasPendingDebounced)
        XCTAssertFalse(P.mayPublishBakeState(s, generation: 1))
        XCTAssertEqual(P.debounceElapsed(&s), .none)
    }

    // Session 1889: Android c3c21b5d explicit-save
    // preemption of a started legacy bake.
    func testExplicitSavePreemptsPendingAndRunningBake() {
        var s = P.State()
        _ = P.immediateLegacySync(
            &s, isRebake: false, forcedIndices: [], ssaEnabled: false
        )
        P.scheduleDebounced(&s, isRebake: true, forcedIndices: [2])
        let fx = P.explicitAppearanceSavePreemption(&s)
        XCTAssertEqual(
            fx,
            [.cancelDebouncedBake,
             .cancelAndAwaitRunningLegacyBake(generation: 1)]
        )
        XCTAssertFalse(s.hasPendingDebounced)
        XCTAssertTrue(s.pendingForcedIndices.isEmpty)
        XCTAssertFalse(s.pendingRebake)
        XCTAssertEqual(P.debounceElapsed(&s), .none)
        // The preempted bake can no longer overwrite the
        // save's terminal state when it wakes late.
        XCTAssertFalse(P.mayPublishBakeState(s, generation: 1))
        XCTAssertTrue(P.explicitSaveMayPublishTerminal(
            s, preemptedGeneration: 1, saveCancelled: false))
        XCTAssertFalse(P.explicitSaveMayPublishTerminal(
            s, preemptedGeneration: 1, saveCancelled: true))
    }

    func testExplicitSavePreemptionWithNothingRunning() {
        var s = P.State()
        XCTAssertEqual(P.explicitAppearanceSavePreemption(&s), [])
        XCTAssertTrue(P.explicitSaveMayPublishTerminal(
            s, preemptedGeneration: 0, saveCancelled: false))
        P.scheduleDebounced(&s, isRebake: false, forcedIndices: [1])
        XCTAssertEqual(
            P.explicitAppearanceSavePreemption(&s),
            [.cancelDebouncedBake])
        XCTAssertFalse(s.hasPendingDebounced)
    }

    func testNewBakeAfterPreemptionBlocksSaveTerminal() {
        var s = P.State()
        _ = P.immediateLegacySync(
            &s, isRebake: false, forcedIndices: [], ssaEnabled: false
        )
        _ = P.explicitAppearanceSavePreemption(&s)
        _ = P.immediateLegacySync(
            &s, isRebake: true, forcedIndices: [], ssaEnabled: false
        )
        XCTAssertFalse(P.explicitSaveMayPublishTerminal(
            s, preemptedGeneration: 1, saveCancelled: false))
        P.bakeFinished(&s, generation: 2)
        XCTAssertTrue(P.explicitSaveMayPublishTerminal(
            s, preemptedGeneration: 1, saveCancelled: false))
    }

    // Session 1939: stale legacy-bake commit guard
    // (Android d1d5f561).
    func testLegacyBakeCommitDropsWhenVersionsMoved1939() {
        typealias G = LegacyBakeCommitGuardPolicy
        let snap = G.Versions(appearance: 7, cof: 3)
        // Authoritative appearance landed mid-fetch.
        XCTAssertEqual(
            G.plan(persistedCount: 218, previewCount: 218,
                   stored: G.Versions(appearance: 8, cof: 3),
                   expected: snap).decision,
            .dropStaleSnapshot)
        // COF-only move also trips.
        XCTAssertEqual(
            G.plan(persistedCount: 218, previewCount: 218,
                   stored: G.Versions(appearance: 7, cof: 4),
                   expected: snap).decision,
            .dropStaleSnapshot)
        // No appearance at bake start (-1/-1), one arrived.
        let absent = G.expectedVersions(snapshot: nil)
        XCTAssertEqual(absent, G.Versions(appearance: -1, cof: -1))
        let dropped = G.plan(
            persistedCount: 218, previewCount: 218,
            stored: G.Versions(appearance: 1, cof: 0),
            expected: absent)
        XCTAssertEqual(dropped.decision, .dropStaleSnapshot)
        XCTAssertFalse(dropped.bumpsRevisions)
        XCTAssertFalse(dropped.replacesPreview)
        XCTAssertFalse(dropped.replacesPersisted)
    }

    func testLegacyBakeCommitProceedsWhenGuardClear1939() {
        typealias G = LegacyBakeCommitGuardPolicy
        let snap = G.Versions(appearance: 7, cof: 3)
        XCTAssertEqual(G.expectedVersions(snapshot: snap), snap)
        // Versions unchanged (local preview applies preserve
        // both, so they land here too).
        XCTAssertEqual(
            G.plan(persistedCount: 218, previewCount: 218,
                   stored: snap, expected: snap).decision,
            .commit)
        // Wearable-save caller: no expectation, never trips.
        XCTAssertEqual(
            G.plan(persistedCount: 218, previewCount: 218,
                   stored: G.Versions(appearance: 9, cof: 9),
                   expected: nil).decision,
            .commit)
        // Nothing stored yet: commit creates the base.
        XCTAssertEqual(
            G.plan(persistedCount: 218, previewCount: 218,
                   stored: nil,
                   expected: G.expectedVersions(snapshot: nil)
            ).decision,
            .commit)
    }

    func testLegacyBakeCommitEmptyAndFieldRules1939() {
        typealias G = LegacyBakeCommitGuardPolicy
        let snap = G.Versions(appearance: 7, cof: 3)
        // Both empty is ignored before the version guard,
        // even against moved stored versions.
        XCTAssertEqual(
            G.plan(persistedCount: 0, previewCount: 0,
                   stored: G.Versions(appearance: 8, cof: 3),
                   expected: snap).decision,
            .ignoreEmpty)
        // Empty preview keeps stored preview; persisted
        // baseline still replaces, revisions bump.
        let plan = G.plan(
            persistedCount: 218, previewCount: 0,
            stored: snap, expected: snap)
        XCTAssertEqual(plan.decision, .commit)
        XCTAssertFalse(plan.replacesPreview)
        XCTAssertTrue(plan.replacesPersisted)
        XCTAssertTrue(plan.bumpsRevisions)
        // Preview-only commit leaves the baseline alone.
        let previewOnly = G.plan(
            persistedCount: 0, previewCount: 218,
            stored: snap, expected: snap)
        XCTAssertTrue(previewOnly.replacesPreview)
        XCTAssertFalse(previewOnly.replacesPersisted)
    }
}
