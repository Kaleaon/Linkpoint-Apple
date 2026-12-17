import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class WearableSaveSwitchGuardPolicyTests: XCTestCase {
    func testSwitchingAllowedWhenIdle() {
        let guardState = WearableSaveSwitchGuard()
        XCTAssertTrue(guardState.canSwitchSlot)
        XCTAssertTrue(guardState.canSwitchLayer)
        XCTAssertFalse(guardState.isSaving)
    }

    func testSaveLocksSlotAndLayerSwitching() {
        var guardState = WearableSaveSwitchGuard()
        let snapshot = guardState.beginSave(
            operation: .saveInPlace, slot: 4, itemID: "item-a",
            displayName: "Shirt", visualParams: [1, 2, 3]
        )
        XCTAssertNotNil(snapshot)
        XCTAssertTrue(guardState.isSaving)
        XCTAssertFalse(guardState.canSwitchSlot)
        XCTAssertFalse(guardState.canSwitchLayer)
    }

    func testSyncAloneLocksSwitchingWithoutSaving() {
        var guardState = WearableSaveSwitchGuard()
        guardState.setSyncActive(true)
        XCTAssertFalse(guardState.isSaving)
        XCTAssertFalse(guardState.canSwitchSlot)
        XCTAssertFalse(guardState.canSwitchLayer)
        guardState.setSyncActive(false)
        XCTAssertTrue(guardState.canSwitchSlot)
    }

    func testSecondSaveTapCoalescesOntoInFlight() {
        var guardState = WearableSaveSwitchGuard()
        let first = guardState.beginSave(
            operation: .saveInPlace, slot: 4, itemID: "item-a",
            displayName: "Shirt", visualParams: [1]
        )
        let second = guardState.beginSave(
            operation: .saveAsCopy, slot: 5, itemID: "item-b",
            displayName: "Pants", visualParams: [2]
        )
        XCTAssertNotNil(first)
        XCTAssertNil(second)
        XCTAssertEqual(guardState.inFlight, first)
    }

    func testSnapshotIsImmuneToLaterEditorMutation() {
        var guardState = WearableSaveSwitchGuard()
        var params: [UInt8] = [10, 20, 30]
        let snapshot = guardState.beginSave(
            operation: .saveAsCopy, slot: 0, itemID: nil,
            displayName: "Shape", visualParams: params
        )
        params[0] = 99
        XCTAssertEqual(snapshot?.visualParams, [10, 20, 30])
        XCTAssertEqual(snapshot?.slot, 0)
        XCTAssertNil(snapshot?.itemID)
    }

    func testCompletionAppliesToSnapshotNotCurrentSelection() {
        var guardState = WearableSaveSwitchGuard()
        let snapshot = guardState.beginSave(
            operation: .saveInPlace, slot: 4, itemID: "item-a",
            displayName: "Shirt", visualParams: [7]
        )
        guard let generation = snapshot?.generation else {
            return XCTFail("expected snapshot")
        }
        // Editor selection conceptually moved to slot 5 meanwhile;
        // completion still reports the saved slot/item/name.
        let finished = guardState.finishSave(generation: generation)
        XCTAssertEqual(finished?.slot, 4)
        XCTAssertEqual(finished?.itemID, "item-a")
        XCTAssertEqual(
            finished.map(WearableSaveSwitchGuard.savedStatusText),
            "Saved Shirt"
        )
        XCTAssertTrue(guardState.canSwitchSlot)
    }

    func testStaleGenerationCompletionIsIgnored() {
        var guardState = WearableSaveSwitchGuard()
        let first = guardState.beginSave(
            operation: .saveInPlace, slot: 4, itemID: "item-a",
            displayName: "Shirt", visualParams: [1]
        )
        guard let firstGeneration = first?.generation else {
            return XCTFail("expected snapshot")
        }
        _ = guardState.finishSave(generation: firstGeneration)
        let second = guardState.beginSave(
            operation: .saveInPlace, slot: 5, itemID: "item-b",
            displayName: "Pants", visualParams: [2]
        )
        XCTAssertNotEqual(second?.generation, firstGeneration)
        XCTAssertNil(guardState.finishSave(generation: firstGeneration))
        XCTAssertTrue(guardState.isSaving)
        XCTAssertEqual(guardState.inFlight, second)
    }

    func testSyncToggleDoesNotCancelInFlightSave() {
        var guardState = WearableSaveSwitchGuard()
        let snapshot = guardState.beginSave(
            operation: .saveInPlace, slot: 4, itemID: "item-a",
            displayName: "Shirt", visualParams: [1]
        )
        guardState.setSyncActive(true)
        guardState.setSyncActive(false)
        XCTAssertEqual(guardState.inFlight, snapshot)
        XCTAssertFalse(guardState.canSwitchSlot)
    }
}
