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
}
