// Mirror cycle 824 (iOS) tests, landed cycle 825.
// UNVERIFIED-ON-APPLE until run under Xcode/Appetize.

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class PickerFilterGenerationPolicyTests: XCTestCase {
    func testNothingClaimedNeverPublishes() {
        var gate = PickerFilterGenerationGate()
        XCTAssertFalse(gate.shouldPublish(generation: 0))
        XCTAssertFalse(gate.publish(generation: 0))
        XCTAssertFalse(gate.hasPublished)
    }

    func testCurrentGenerationPublishesAndSetsLoaded() {
        var gate = PickerFilterGenerationGate()
        let generation = gate.claim()
        XCTAssertTrue(gate.publish(generation: generation))
        XCTAssertTrue(gate.hasPublished)
    }

    func testSupersededGenerationCannotPublishOrSetLoaded() {
        var gate = PickerFilterGenerationGate()
        let stale = gate.claim()
        _ = gate.claim()
        XCTAssertFalse(gate.publish(generation: stale))
        XCTAssertFalse(gate.hasPublished)
    }

    func testClaimIsMonotonic() {
        var gate = PickerFilterGenerationGate()
        XCTAssertEqual(gate.claim(), 1)
        XCTAssertEqual(gate.claim(), 2)
        XCTAssertEqual(gate.currentGeneration, 2)
    }

    func testInventoryChurnFinishesThenGenerationChecks() {
        var gate = PickerFilterGenerationGate()
        let generation = gate.claim()
        XCTAssertEqual(gate.handle(.inventoryEmission), .finishThenGenerationCheck)
        XCTAssertEqual(gate.handle(.queryChange), .finishThenGenerationCheck)
        XCTAssertEqual(gate.handle(.localeChange), .finishThenGenerationCheck)
        // The churn events themselves do not supersede the generation;
        // the restarted task's own claim does.
        XCTAssertTrue(gate.shouldPublish(generation: generation))
    }

    func testBackgroundingDoesNotInvalidate() {
        var gate = PickerFilterGenerationGate()
        let generation = gate.claim()
        XCTAssertEqual(gate.handle(.backgrounded), .finishThenGenerationCheck)
        XCTAssertTrue(gate.publish(generation: generation))
    }

    func testSheetDismissalAbandonsAndInvalidates() {
        var gate = PickerFilterGenerationGate()
        let generation = gate.claim()
        XCTAssertTrue(gate.publish(generation: generation))
        XCTAssertEqual(gate.handle(.sheetDismissed), .abandonAndInvalidate)
        XCTAssertFalse(gate.hasPublished)
        XCTAssertFalse(gate.shouldPublish(generation: generation))
    }

    func testLogoutAbandonsAndLateCompletionIsInert() {
        var gate = PickerFilterGenerationGate()
        let generation = gate.claim()
        XCTAssertEqual(gate.handle(.logout), .abandonAndInvalidate)
        XCTAssertFalse(gate.publish(generation: generation))
        XCTAssertFalse(gate.hasPublished)
    }
}
