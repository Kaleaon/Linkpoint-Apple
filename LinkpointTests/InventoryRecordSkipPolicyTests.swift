// InventoryRecordSkipPolicyTests.swift — Mirror cycle 432 (iOS
// leg, STAGED). XCTest mirror of Android 4c662201 semantics
// (SessionRobustnessTest.malformedInventoryRecordsAreSkippedNotFatal
// + ViewerHost bug-title change), at policy level: no sockets, no
// live sim. UNVERIFIED-ON-APPLE (no Xcode here; Apple proof
// pending).

#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif
import XCTest

final class InventoryRecordSkipPolicyTests: XCTestCase {
    private typealias P = InventoryRecordSkipPolicy

    private let rootID = UUID(uuidString:
        "00000000-0000-4000-8000-000000000001")!
    private let goodItemID = UUID(uuidString:
        "10000000-0000-4000-8000-000000000001")!
    private let goodChildID = UUID(uuidString:
        "00000000-0000-4000-8000-0000000000aa")!
    private let otherID = UUID(uuidString:
        "20000000-0000-4000-8000-000000000002")!

    /// The Android test scenario verbatim: good item + good child
    /// folder land; no-ID child, no-ID item, wrong-parent item and
    /// the ID-less top-level folder are skipped (4), telemetry
    /// fires, requested folder loads.
    func testMalformedRecordsAreSkippedNotFatal() {
        let outcome = P.evaluate(folderRecords: [
            P.FolderRecord(folderID: rootID, categories: [
                P.CategoryRecord(categoryID: goodChildID,
                                 parentID: rootID),
                P.CategoryRecord(categoryID: nil, parentID: rootID),
            ], items: [
                P.ItemRecord(itemID: goodItemID, parentID: rootID,
                             name: "Good Item"),
                P.ItemRecord(itemID: nil, parentID: rootID,
                             name: "No ID Item"),
                P.ItemRecord(itemID: otherID, parentID: otherID,
                             name: "Wrong Parent Item"),
            ]),
            P.FolderRecord(folderID: nil, categories: [], items: []),
        ], requestedFolderID: rootID)
        XCTAssertTrue(outcome.isSuccess)
        XCTAssertEqual(outcome.itemsByFolder[rootID]?.map(\.name),
                       ["Good Item"])
        XCTAssertEqual(outcome.itemsByFolder[rootID]?.first?.itemID,
                       goodItemID)
        XCTAssertEqual(outcome.folderUpdates, [goodChildID])
        XCTAssertEqual(outcome.skippedRecords, 4)
        XCTAssertEqual(outcome.telemetry?.category, "inventory")
        XCTAssertEqual(outcome.telemetry?.code,
                       "INVENTORY_RECORD_SKIPPED")
        XCTAssertEqual(outcome.telemetry?.message,
                       "Skipped 4 malformed inventory record(s) without a " +
                           "usable ID/parent")
    }

    func testNoFolderListStaysError() {
        let outcome = P.evaluate(folderRecords: nil,
                                 requestedFolderID: rootID)
        XCTAssertEqual(outcome.errorMessage,
                       "Inventory service returned no folder list.")
        XCTAssertEqual(outcome.skippedRecords, 0)
        XCTAssertNil(outcome.telemetry)
    }

    func testRequestedFolderAbsentStaysError() {
        let outcome = P.evaluate(folderRecords: [
            P.FolderRecord(folderID: otherID, categories: [],
                           items: []),
        ], requestedFolderID: rootID)
        XCTAssertEqual(outcome.errorMessage,
                       "Inventory service did not return the requested folder.")
        XCTAssertNil(outcome.telemetry)
    }

    /// Requested folder present but ID-less: skipped, so the
    /// requested-folder check still throws — after telemetry.
    func testRequestedFolderIDLessErrorsAfterTelemetry() {
        let outcome = P.evaluate(folderRecords: [
            P.FolderRecord(folderID: nil, categories: [], items: []),
        ], requestedFolderID: rootID)
        XCTAssertEqual(outcome.errorMessage,
                       P.requestedFolderMissingMessage)
        XCTAssertEqual(outcome.skippedRecords, 1)
        XCTAssertEqual(outcome.telemetry?.code,
                       "INVENTORY_RECORD_SKIPPED")
    }

    /// Requested folder present, every item skipped: success with
    /// an empty list (folder key exists).
    func testAllItemsSkippedStillLoadsFolder() {
        let outcome = P.evaluate(folderRecords: [
            P.FolderRecord(folderID: rootID, categories: [], items: [
                P.ItemRecord(itemID: nil, name: "No ID Item"),
            ]),
        ], requestedFolderID: rootID)
        XCTAssertTrue(outcome.isSuccess)
        XCTAssertEqual(outcome.itemsByFolder[rootID], [])
        XCTAssertEqual(outcome.skippedRecords, 1)
    }

    /// Missing / non-list categories+items read as empty and do
    /// not count as skips (previously "incomplete listing").
    func testMissingCategoriesAndItemsReadAsEmpty() {
        let outcome = P.evaluate(folderRecords: [
            P.FolderRecord(folderID: rootID),
        ], requestedFolderID: rootID)
        XCTAssertTrue(outcome.isSuccess)
        XCTAssertEqual(outcome.itemsByFolder[rootID], [])
        XCTAssertEqual(outcome.folderUpdates, [])
        XCTAssertEqual(outcome.skippedRecords, 0)
        XCTAssertNil(outcome.telemetry)
    }

    func testNonMapRecordsAreSkipped() {
        let outcome = P.evaluate(folderRecords: [
            P.FolderRecord(folderID: rootID, categories: [
                P.CategoryRecord(isMap: false,
                                 categoryID: goodChildID),
            ], items: [
                P.ItemRecord(isMap: false, itemID: goodItemID,
                             name: "Non Map Item"),
            ]),
            P.FolderRecord(isMap: false, folderID: otherID),
        ], requestedFolderID: rootID)
        XCTAssertTrue(outcome.isSuccess)
        XCTAssertEqual(outcome.folderUpdates, [])
        XCTAssertEqual(outcome.itemsByFolder[rootID], [])
        XCTAssertEqual(outcome.skippedRecords, 3)
    }

    /// Missing parent_id defaults to the containing folder for
    /// both child folders and items; wrong parent skips both.
    func testParentDefaultingAndWrongParent() {
        let outcome = P.evaluate(folderRecords: [
            P.FolderRecord(folderID: rootID, categories: [
                P.CategoryRecord(categoryID: goodChildID),
                P.CategoryRecord(categoryID: otherID,
                                 parentID: otherID),
            ], items: [
                P.ItemRecord(itemID: goodItemID, name: "Kept"),
                P.ItemRecord(itemID: otherID, parentID: otherID,
                             name: "Dropped"),
            ]),
        ], requestedFolderID: rootID)
        XCTAssertTrue(outcome.isSuccess)
        XCTAssertEqual(outcome.folderUpdates, [goodChildID])
        XCTAssertEqual(outcome.itemsByFolder[rootID]?.map(\.name),
                       ["Kept"])
        XCTAssertEqual(outcome.skippedRecords, 2)
    }

    /// A skipped ID-less folder's children are not processed.
    func testIDLessFolderChildrenNotProcessed() {
        let outcome = P.evaluate(folderRecords: [
            P.FolderRecord(folderID: rootID, categories: [],
                           items: []),
            P.FolderRecord(folderID: nil, categories: [
                P.CategoryRecord(categoryID: goodChildID),
            ], items: [
                P.ItemRecord(itemID: goodItemID, name: "Orphan"),
            ]),
        ], requestedFolderID: rootID)
        XCTAssertTrue(outcome.isSuccess)
        XCTAssertEqual(outcome.folderUpdates, [])
        XCTAssertEqual(outcome.itemsByFolder.count, 1)
        XCTAssertEqual(outcome.skippedRecords, 1)
    }

    func testItemsSortByLowercasedName() {
        let outcome = P.evaluate(folderRecords: [
            P.FolderRecord(folderID: rootID, categories: [], items: [
                P.ItemRecord(itemID: otherID, name: "banana"),
                P.ItemRecord(itemID: goodItemID, name: "Apple"),
                P.ItemRecord(itemID: goodChildID, name: "cherry"),
            ]),
        ], requestedFolderID: rootID)
        XCTAssertEqual(outcome.itemsByFolder[rootID]?.map(\.name),
                       ["Apple", "banana", "cherry"])
        XCTAssertEqual(outcome.skippedRecords, 0)
        XCTAssertNil(outcome.telemetry)
    }

    /// Android gap mirrored as-is: a duplicate folder record
    /// overwrites that folder's items while child-folder updates
    /// append.
    func testDuplicateFolderOverwritesItemsAppendsUpdates() {
        let outcome = P.evaluate(folderRecords: [
            P.FolderRecord(folderID: rootID, categories: [
                P.CategoryRecord(categoryID: goodChildID),
            ], items: [
                P.ItemRecord(itemID: goodItemID, name: "First"),
            ]),
            P.FolderRecord(folderID: rootID, categories: [
                P.CategoryRecord(categoryID: otherID),
            ], items: [
                P.ItemRecord(itemID: otherID, name: "Second"),
            ]),
        ], requestedFolderID: rootID)
        XCTAssertTrue(outcome.isSuccess)
        XCTAssertEqual(outcome.itemsByFolder[rootID]?.map(\.name),
                       ["Second"])
        XCTAssertEqual(outcome.folderUpdates,
                       [goodChildID, otherID])
    }

    /// Zero UUID is not rejected as an ID (Android gap, mirrored);
    /// a zero parent_id is a wrong-parent skip.
    func testZeroUUIDIDKeptZeroParentSkipped() {
        let zero = UUID(uuidString:
            "00000000-0000-0000-0000-000000000000")!
        let outcome = P.evaluate(folderRecords: [
            P.FolderRecord(folderID: rootID, categories: [
                P.CategoryRecord(categoryID: zero),
            ], items: [
                P.ItemRecord(itemID: zero, name: "Zero Item"),
                P.ItemRecord(itemID: goodItemID, parentID: zero,
                             name: "Zero Parent"),
            ]),
        ], requestedFolderID: rootID)
        XCTAssertTrue(outcome.isSuccess)
        XCTAssertEqual(outcome.folderUpdates, [zero])
        XCTAssertEqual(outcome.itemsByFolder[rootID]?.map(\.name),
                       ["Zero Item"])
        XCTAssertEqual(outcome.skippedRecords, 1)
    }

    /// No dedupe: duplicate items both kept (Android gap).
    func testDuplicateItemsBothKept() {
        let outcome = P.evaluate(folderRecords: [
            P.FolderRecord(folderID: rootID, categories: [], items: [
                P.ItemRecord(itemID: goodItemID, name: "Same"),
                P.ItemRecord(itemID: goodItemID, name: "Same"),
            ]),
        ], requestedFolderID: rootID)
        XCTAssertEqual(outcome.itemsByFolder[rootID]?.count, 2)
        XCTAssertEqual(outcome.skippedRecords, 0)
    }

    func testBugReportTitleIsCodeAndCategoryOnly() {
        XCTAssertEqual(
            P.bugReportTitle(code: "CAPS_FETCH", category: "caps"),
            "[CAPS_FETCH] caps"
        )
    }

    func testTelemetryMessageWording() {
        XCTAssertEqual(P.telemetryMessage(skippedRecords: 1),
                       "Skipped 1 malformed inventory record(s) without a " +
                           "usable ID/parent")
    }
}
