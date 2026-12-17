// Mirror cycle 694 (iOS): XCTest for the staged sound
// clear policy (Android PR #1354 in iOS parameters).
// UNVERIFIED-ON-APPLE (no Xcode in this sandbox).
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class StagedSoundClearPolicyTests: XCTestCase {
    func testAwaitDefaultsMatchAndroid() {
        XCTAssertTrue(StagedSoundClearPolicy.clearStagedSoundsAwaitsByDefault)
        XCTAssertFalse(StagedSoundClearPolicy.gridSwitchResetAwaitsByDefault)
    }

    func testExecutionSelection() {
        XCTAssertEqual(
            StagedSoundClearPolicy.execution(
                awaitCompletion: true, callerIsIOWorker: true
            ),
            .inlineOnWorker
        )
        XCTAssertEqual(
            StagedSoundClearPolicy.execution(
                awaitCompletion: true, callerIsIOWorker: false
            ),
            .submitAndAwait
        )
        XCTAssertEqual(
            StagedSoundClearPolicy.execution(
                awaitCompletion: false, callerIsIOWorker: true
            ),
            .submitFireAndForget
        )
        XCTAssertEqual(
            StagedSoundClearPolicy.execution(
                awaitCompletion: false, callerIsIOWorker: false
            ),
            .submitFireAndForget
        )
    }

    func testPendingClearedOnlyForMatchingPreserveInUseGeneration() {
        for outcome in [
            StagedSoundClearOutcome.completed, .rejected,
            .interruptedBeforeStart, .cancelledBeforeStart,
            .executionFailed,
        ] {
            XCTAssertTrue(
                StagedSoundClearPolicy.shouldClearPendingGeneration(
                    outcome: outcome, preserveInUse: true,
                    pendingGeneration: 7, expectedGeneration: 7
                ),
                "\(outcome)"
            )
            XCTAssertFalse(
                StagedSoundClearPolicy.shouldClearPendingGeneration(
                    outcome: outcome, preserveInUse: false,
                    pendingGeneration: 7, expectedGeneration: 7
                ),
                "\(outcome) grid switch tracks no pending generation"
            )
            XCTAssertFalse(
                StagedSoundClearPolicy.shouldClearPendingGeneration(
                    outcome: outcome, preserveInUse: true,
                    pendingGeneration: 8, expectedGeneration: 7
                ),
                "\(outcome) stale resolution clears nothing"
            )
            XCTAssertFalse(
                StagedSoundClearPolicy.shouldClearPendingGeneration(
                    outcome: outcome, preserveInUse: true,
                    pendingGeneration: nil, expectedGeneration: 7
                ),
                "\(outcome) nothing pending"
            )
        }
    }

    func testInterruptionAfterStartLeavesGenerationToStartedTask() {
        for outcome in [
            StagedSoundClearOutcome.interruptedAfterStart,
            .cancelledAfterStart,
        ] {
            XCTAssertFalse(
                StagedSoundClearPolicy.shouldClearPendingGeneration(
                    outcome: outcome, preserveInUse: true,
                    pendingGeneration: 7, expectedGeneration: 7
                ),
                "\(outcome)"
            )
        }
    }

    func testTrackerCoalescesDuplicatesAndResolves() {
        var tracker = StagedSoundClearPolicy.Tracker()
        let first = tracker.beginClear(preserveInUse: true)
        XCTAssertEqual(first, 1)
        XCTAssertEqual(tracker.pendingGeneration, 1)
        XCTAssertNil(
            tracker.beginClear(preserveInUse: true),
            "duplicate clear coalesces into the pending one"
        )
        XCTAssertFalse(
            tracker.resolve(
                outcome: .interruptedAfterStart,
                generation: 1, preserveInUse: true
            )
        )
        XCTAssertEqual(tracker.pendingGeneration, 1)
        XCTAssertTrue(
            tracker.resolve(
                outcome: .completed, generation: 1, preserveInUse: true
            )
        )
        XCTAssertNil(tracker.pendingGeneration)
        XCTAssertEqual(tracker.beginClear(preserveInUse: true), 2)
        XCTAssertTrue(
            tracker.resolve(
                outcome: .interruptedBeforeStart,
                generation: 2, preserveInUse: true
            )
        )
        XCTAssertNil(tracker.pendingGeneration)
    }

    func testTrackerGridSwitchTracksNoPendingGeneration() {
        var tracker = StagedSoundClearPolicy.Tracker()
        XCTAssertEqual(tracker.beginClear(preserveInUse: false), 1)
        XCTAssertNil(tracker.pendingGeneration)
        XCTAssertFalse(
            tracker.resolve(
                outcome: .rejected, generation: 1, preserveInUse: false
            )
        )
        XCTAssertEqual(tracker.beginClear(preserveInUse: false), 2)
    }
}
