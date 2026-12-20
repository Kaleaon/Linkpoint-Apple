// Linkpoint for iOS — inventory shopping tools tests (mirror cycle 342).
//
// XCTest goldens for the pure logic in InventoryShoppingTools.swift,
// cross-checked against the independent Python re-implementation
// /tmp/c342-ios-shopping-vectors.py (49/49 PASS), which was written
// from the ANDROID source, not from these Swift files. Where a
// vector disagrees, the Python side wins and the Swift code is
// wrong — fix the code, never the vector.
//
// Android sources: InventoryShoppingToolsUi.kt blob e9572564…,
// InventoryActionLogic.kt blob 0f92479c…, ViewerHost.kt
// unpackBoxItem (commit a60b1d1c patch), InventoryActionLogicTest.kt
// blob 6d013be9… (texture-preview decision change).

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class InventoryShoppingToolsTests: XCTestCase {
    // MARK: - Primary tap: texture opens the preview (Android test change)

    private func item(assetType: Int, name: String = "Item") -> InventoryItemInfo {
        InventoryItemInfo(
            id: UUID(), parentId: UUID(), name: name,
            assetType: assetType, description: "", assetId: UUID()
        )
    }

    func testTexturePrimaryTapOpensPreview() {
        // Android: trashedItem (assetType 0) changed from
        // OPEN_ACTION_SHEET to OPEN_TEXTURE_PREVIEW in a60b1d1c.
        XCTAssertEqual(
            InventoryActionLogic.primaryTapDecision(item(assetType: 0)),
            .openTexturePreview
        )
    }

    func testObjectPrimaryTapStillOpensActionSheet() {
        // Android: object item (assetType 6) stays OPEN_ACTION_SHEET.
        XCTAssertEqual(
            InventoryActionLogic.primaryTapDecision(item(assetType: 6, name: "Boxed Jacket")),
            .openActionSheet
        )
    }

    func testLandmarkAndNotecardDecisionsUnchanged() {
        XCTAssertEqual(
            InventoryActionLogic.primaryTapDecision(item(assetType: 3)),
            .openLandmarkTeleportConfirm
        )
        XCTAssertEqual(
            InventoryActionLogic.primaryTapDecision(item(assetType: 7)),
            .openNotecardReader
        )
    }

    func testAnimationDecisionUnchanged() {
        XCTAssertEqual(
            InventoryActionLogic.primaryTapDecision(item(assetType: 20)),
            .openActionSheet
        )
    }

    func testAssetConstants() {
        XCTAssertEqual(InventoryActionLogic.assetTexture, 0)
        XCTAssertEqual(InventoryActionLogic.assetAnimation, 20)
        XCTAssertEqual(InventoryActionLogic.assetTypeLabel(0), "Texture")
        XCTAssertEqual(InventoryActionLogic.assetTypeLabel(20), "Animation")
    }

    // MARK: - Unpack progress strings (verbatim)

    func testBannerTitlesAndDetails() {
        XCTAssertEqual(
            UnpackProgressState.working(itemName: "Boxed Jacket", stepLabel: "Rezzing box in front of avatar…").title,
            "Unpacking Boxed Jacket"
        )
        XCTAssertEqual(
            UnpackProgressState.working(itemName: "Boxed Jacket", stepLabel: "Rezzing box in front of avatar…").detail,
            "Rezzing box in front of avatar…"
        )
        XCTAssertEqual(
            UnpackProgressState.done(itemName: "Boxed Jacket", summary: "Copied 3 items into \"Boxed Jacket\".").title,
            "Unpacked Boxed Jacket"
        )
        XCTAssertEqual(
            UnpackProgressState.error(itemName: "Boxed Jacket", reason: "Not connected to a region.").title,
            "Could not unpack Boxed Jacket"
        )
        XCTAssertEqual(UnpackProgressState.idle.title, "")
        XCTAssertEqual(UnpackProgressState.idle.detail, "")
    }

    func testStepLabelsAndSummaries() {
        XCTAssertEqual(UnpackStepLabels.rezzing, "Rezzing box in front of avatar…")
        XCTAssertEqual(UnpackStepLabels.reading, "Reading contents inside box…")
        XCTAssertEqual(UnpackStepLabels.copying(3), "Creating folder & copying 3 items…")
        XCTAssertEqual(UnpackStepLabels.cleaningUp, "Cleaning up temporary box…")
        XCTAssertEqual(
            UnpackStepLabels.doneSummary(copied: 1, boxName: "Boxed Jacket"),
            "Copied 1 item into \"Boxed Jacket\"."
        )
        XCTAssertEqual(
            UnpackStepLabels.doneSummary(copied: 3, boxName: "Boxed Jacket"),
            "Copied 3 items into \"Boxed Jacket\"."
        )
        XCTAssertEqual(UnpackStepLabels.notConnected, "Not connected to a region.")
        XCTAssertEqual(
            UnpackStepLabels.boxDidNotRez,
            "Box did not rez here. Check that this parcel allows building/rezzing, or move to a sandbox."
        )
        XCTAssertEqual(
            UnpackStepLabels.noCopyableItems(boxName: "Boxed Jacket"),
            "No copyable items were found inside \"Boxed Jacket\" (it may use a touch-to-unpack script — try wearing or touching it in-world)."
        )
    }

    // MARK: - Rezzed-object matcher

    private func candidate(
        localId: Int64, parentId: Int64 = 0, isAvatar: Bool = false, name: String? = nil
    ) -> RezzedObjectCandidate {
        RezzedObjectCandidate(localId: localId, parentId: parentId, isAvatar: isAvatar, name: name)
    }

    func testMatcherSkipsBeforeAvatarAndChildren() {
        // D342.2: name is nil on iOS today, so the fallback (first
        // new non-avatar root) is what runs; the name-priority arm
        // is exercised by the next test with names supplied.
        let objects = [
            candidate(localId: 1, name: "Boxed Jacket"),
            candidate(localId: 2, isAvatar: true),
            candidate(localId: 3, parentId: 9),
            candidate(localId: 4),
            candidate(localId: 5),
        ]
        XCTAssertEqual(
            firstRezzedCandidate(beforeLocalIds: [1], objects: objects, boxName: "Boxed Jacket")?.localId, 4
        )
    }

    func testMatcherNamePriorityWhenNameAvailable() {
        let objects = [
            candidate(localId: 4, name: "Other Box"),
            candidate(localId: 5, name: "Boxed Jacket"),
        ]
        XCTAssertEqual(
            firstRezzedCandidate(beforeLocalIds: [], objects: objects, boxName: "Boxed Jacket")?.localId, 5
        )
        XCTAssertEqual(
            firstRezzedCandidate(beforeLocalIds: [], objects: objects, boxName: "BOXED JACKET")?.localId, 5
        )
    }

    func testMatcherReturnsNilWhenNothingNew() {
        let objects = [candidate(localId: 1), candidate(localId: 2, isAvatar: true)]
        XCTAssertNil(firstRezzedCandidate(beforeLocalIds: [1, 2], objects: objects, boxName: "Box"))
        XCTAssertNil(firstRezzedCandidate(beforeLocalIds: [], objects: [], boxName: "Box"))
    }

    // MARK: - RGBA row flip

    func testUprightFlip2x2() {
        // Bottom-up rows: [A B] (bottom) then [C D] (top).
        let bottomUp = Data([10, 20, 30, 255, 40, 50, 60, 255,
                             70, 80, 90, 255, 100, 110, 120, 255])
        let want = Data([70, 80, 90, 255, 100, 110, 120, 255,
                         10, 20, 30, 255, 40, 50, 60, 255])
        XCTAssertEqual(TexturePixelConversion.uprightRGBA8(bottomUp, width: 2, height: 2), want)
    }

    func testUprightFlipRejectsBadInput() {
        XCTAssertNil(TexturePixelConversion.uprightRGBA8(Data(), width: 0, height: 2))
        XCTAssertNil(TexturePixelConversion.uprightRGBA8(Data([1, 2, 3]), width: 2, height: 2))
    }

    func testTextureInfoLine() {
        XCTAssertEqual(
            TexturePixelConversion.infoLine(width: 512, height: 512, hasAlpha: true),
            "512 × 512px · RGBA (alpha)"
        )
        XCTAssertEqual(
            TexturePixelConversion.infoLine(width: 256, height: 128, hasAlpha: false),
            "256 × 128px · RGB opaque"
        )
    }

    func testZoomPanClamps() {
        XCTAssertEqual(TexturePixelConversion.clampedZoom(9), 4)
        XCTAssertEqual(TexturePixelConversion.clampedZoom(0.2), 1)
        XCTAssertEqual(
            TexturePixelConversion.clampedPan(zoom: 1, pan: CGSize(width: 50, height: 50), change: CGSize(width: 10, height: 10)),
            .zero
        )
        XCTAssertEqual(
            TexturePixelConversion.clampedPan(zoom: 2, pan: CGSize(width: 350, height: 0), change: CGSize(width: 50, height: 0)),
            CGSize(width: 360, height: 0)
        )
    }

    // MARK: - Notecard editor rules

    func testNotecardByteCount() {
        XCTAssertEqual(NotecardEditorRules.byteCount("hello"), 5)
        XCTAssertEqual(NotecardEditorRules.byteCount("Jöhn Dœ"), 9)
        XCTAssertEqual(NotecardEditorRules.byteCount(""), 0)
    }

    func testNotecardDirtyAndCanSave() {
        XCTAssertTrue(NotecardEditorRules.isDirty(isCreate: true, body: "", initialBody: ""))
        XCTAssertFalse(NotecardEditorRules.isDirty(isCreate: false, body: "abc", initialBody: "abc"))
        XCTAssertTrue(NotecardEditorRules.isDirty(isCreate: false, body: "abd", initialBody: "abc"))
        XCTAssertFalse(NotecardEditorRules.canSave(
            isCreate: true, title: "   ", saving: false, body: ""
        ))
        XCTAssertTrue(NotecardEditorRules.canSave(
            isCreate: true, title: "New Notecard", saving: false, body: ""
        ))
        XCTAssertFalse(NotecardEditorRules.canSave(
            isCreate: false, title: "", saving: true, body: ""
        ))
        XCTAssertTrue(NotecardEditorRules.canSave(
            isCreate: false, title: "", saving: false, body: ""
        ))
    }

    func testNotecardBodyByteLimit() {
        // Mirror cycle 724: Android #1738 / NotecardParser
        // MAX_NOTECARD_BODY_BYTES = 65,536 UTF-8 bytes.
        XCTAssertEqual(NotecardEditorRules.maxBodyBytes, 65_536)
        let atLimit = String(repeating: "x", count: 65_536)
        XCTAssertFalse(NotecardEditorRules.isOverLimit(atLimit))
        XCTAssertEqual(NotecardEditorRules.overLimitBy(atLimit), 0)
        XCTAssertTrue(NotecardEditorRules.canSave(
            isCreate: false, title: "", saving: false, body: atLimit
        ))
        let overLimit = atLimit + "x"
        XCTAssertTrue(NotecardEditorRules.isOverLimit(overLimit))
        XCTAssertEqual(NotecardEditorRules.overLimitBy(overLimit), 1)
        XCTAssertFalse(NotecardEditorRules.canSave(
            isCreate: false, title: "", saving: false, body: overLimit
        ))
        XCTAssertFalse(NotecardEditorRules.canSave(
            isCreate: true, title: "New Notecard", saving: false, body: overLimit
        ))
        // The limit counts UTF-8 bytes, not characters: U+00E9 is
        // two bytes, so 32,768 of them sit exactly at the limit.
        let multibyteAtLimit = String(repeating: "\u{00E9}", count: 32_768)
        XCTAssertEqual(NotecardEditorRules.byteCount(multibyteAtLimit), 65_536)
        XCTAssertFalse(NotecardEditorRules.isOverLimit(multibyteAtLimit))
        XCTAssertTrue(NotecardEditorRules.isOverLimit(multibyteAtLimit + "x"))
        XCTAssertEqual(NotecardEditorRules.overLimitBy("short"), 0)
    }

    func testCleanedNewTitle() {
        XCTAssertEqual(NotecardEditorRules.cleanedNewTitle("   "), "New Note")
        XCTAssertEqual(NotecardEditorRules.cleanedNewTitle("  My Note  "), "My Note")
        XCTAssertEqual(NotecardEditorRules.cleanedNewTitle(String(repeating: "x", count: 100)).count, 63)
    }

    func testNotecardEditModeIdentity() {
        let folder = UUID()
        let item = item(assetType: 7, name: "Card")
        XCTAssertEqual(NotecardEditMode.create(folderId: folder).id, "create-\(folder.uuidString)")
        XCTAssertEqual(NotecardEditMode.edit(item: item, initialText: "hi").id, "edit-\(item.id.uuidString)")
        XCTAssertTrue(NotecardEditMode.create(folderId: folder).isCreate)
        XCTAssertFalse(NotecardEditMode.edit(item: item, initialText: "hi").isCreate)
        XCTAssertEqual(NotecardEditMode.create(folderId: folder).defaultTitle, "New Notecard")
        XCTAssertEqual(NotecardEditMode.edit(item: item, initialText: "hi").initialBody, "hi")
    }

    // MARK: - Store capability flags & action-sheet visibility

    @MainActor
    func testCommerceInventoryStoreDefaultCapabilityFlags() {
        let store = CommerceInventoryStore()
        XCTAssertTrue(store.supportsPurgeInventoryFolder)
        XCTAssertFalse(store.supportsNotecardEditing)
        XCTAssertFalse(store.supportsQuickUnpack)
        XCTAssertFalse(store.supportsBoxUnpacking)
    }

    @MainActor
    func testWiredStoreEnablesUnpackBoxInObjectActionSheetVisibility() {
        let rootId = UUID()
        let folderId = UUID()
        let boxedObject = InventoryItemInfo(
            id: UUID(),
            parentId: folderId,
            name: "Boxed Jacket",
            assetType: InventoryActionLogic.assetObject,
            description: "",
            assetId: UUID()
        )
        let notecard = InventoryItemInfo(
            id: UUID(),
            parentId: folderId,
            name: "Instructions",
            assetType: InventoryActionLogic.assetNotecard,
            description: "",
            assetId: UUID()
        )
        let snapshot = InventorySnapshot(
            rootId: rootId,
            folders: [
                rootId: InventoryFolderInfo(id: rootId, parentId: nil, name: "My Inventory", typeDefault: 8, version: 1),
                folderId: InventoryFolderInfo(id: folderId, parentId: rootId, name: "Objects", typeDefault: -1, version: 1),
            ],
            items: [folderId: [boxedObject, notecard]],
            loaded: [rootId, folderId]
        )

        let objectCaps = InventoryActionLogic.capabilitiesFor(state: snapshot, target: .item(boxedObject))
        let notecardCaps = InventoryActionLogic.capabilitiesFor(state: snapshot, target: .item(notecard))
        let wearableSpec = InventoryWearableActionSpec.evaluate(
            item: boxedObject,
            snapshot: snapshot,
            worn: []
        )

        let store = CommerceInventoryStore()
        let unwiredVisibility = InventoryActionSheetVisibility.evaluate(
            target: .item(boxedObject),
            capabilities: objectCaps,
            showsWearableAttachRow: wearableSpec.showsAttachRow,
            supportsPurgeInventoryFolder: store.supportsPurgeInventoryFolder,
            supportsNotecardEditing: store.supportsNotecardEditing,
            supportsBoxUnpacking: store.supportsBoxUnpacking
        )
        XCTAssertFalse(unwiredVisibility.showsUnpackBox)

        store.onRezInventoryItem = { _, _, completion in completion(nil) }
        store.onRezzedObjectCandidates = { [] }
        store.onRequestTaskInventory = { _ in true }
        store.onTaskInventoryItems = { _ in nil }
        store.onCreateInventoryFolderReturningId = { _, _, completion in completion(UUID(), nil) }
        store.onCopyTaskInventoryToFolder = { _, _, _ in true }
        store.onDeleteObject = { _, _ in true }

        XCTAssertTrue(store.supportsQuickUnpack)
        XCTAssertTrue(store.supportsBoxUnpacking)

        let wiredObjectVisibility = InventoryActionSheetVisibility.evaluate(
            target: .item(boxedObject),
            capabilities: objectCaps,
            showsWearableAttachRow: wearableSpec.showsAttachRow,
            supportsPurgeInventoryFolder: store.supportsPurgeInventoryFolder,
            supportsNotecardEditing: store.supportsNotecardEditing,
            supportsBoxUnpacking: store.supportsBoxUnpacking
        )
        XCTAssertTrue(wiredObjectVisibility.showsUnpackBox)

        let wiredNotecardVisibility = InventoryActionSheetVisibility.evaluate(
            target: .item(notecard),
            capabilities: notecardCaps,
            showsWearableAttachRow: false,
            supportsPurgeInventoryFolder: store.supportsPurgeInventoryFolder,
            supportsNotecardEditing: store.supportsNotecardEditing,
            supportsBoxUnpacking: store.supportsBoxUnpacking
        )
        XCTAssertFalse(wiredNotecardVisibility.showsUnpackBox)
    }

    @MainActor
    func testSupportsQuickUnpackRequiresAllSevenCallbacks() {
        let store = CommerceInventoryStore()
        store.onRezInventoryItem = { _, _, completion in completion(nil) }
        store.onRezzedObjectCandidates = { [] }
        store.onRequestTaskInventory = { _ in true }
        store.onTaskInventoryItems = { _ in [] }
        store.onCreateInventoryFolderReturningId = { _, _, completion in completion(UUID(), nil) }
        store.onCopyTaskInventoryToFolder = { _, _, _ in true }

        // Missing onDeleteObject — must remain false.
        XCTAssertFalse(store.supportsQuickUnpack)
        XCTAssertFalse(store.supportsBoxUnpacking)

        store.onDeleteObject = { _, _ in true }
        XCTAssertTrue(store.supportsQuickUnpack)
        XCTAssertTrue(store.supportsBoxUnpacking)
    }

    func testTrashFolderActionSheetRendersSingleEmptyTrashRow() {
        let rootId = UUID()
        let trashId = UUID()
        let userFolderId = UUID()
        let trashFolder = InventoryFolderInfo(id: trashId, parentId: rootId, name: "Trash", typeDefault: 14, version: 1)
        let userFolder = InventoryFolderInfo(id: userFolderId, parentId: rootId, name: "Stuff", typeDefault: -1, version: 1)
        let snapshot = InventorySnapshot(
            rootId: rootId,
            folders: [
                rootId: InventoryFolderInfo(id: rootId, parentId: nil, name: "My Inventory", typeDefault: 8, version: 1),
                trashId: trashFolder,
                userFolderId: userFolder,
            ],
            items: [:],
            loaded: [rootId, trashId, userFolderId]
        )

        let trashCaps = InventoryActionLogic.capabilitiesFor(state: snapshot, target: .folder(trashFolder))
        let enabledVisibility = InventoryActionSheetVisibility.evaluate(
            target: .folder(trashFolder),
            capabilities: trashCaps,
            showsWearableAttachRow: false,
            supportsPurgeInventoryFolder: true,
            supportsNotecardEditing: false,
            supportsBoxUnpacking: false
        )
        XCTAssertTrue(enabledVisibility.showsEmptyTrash)
        XCTAssertEqual(enabledVisibility.emptyTrashRowCount, 1)

        let disabledVisibility = InventoryActionSheetVisibility.evaluate(
            target: .folder(trashFolder),
            capabilities: trashCaps,
            showsWearableAttachRow: false,
            supportsPurgeInventoryFolder: false,
            supportsNotecardEditing: false,
            supportsBoxUnpacking: false
        )
        XCTAssertFalse(disabledVisibility.showsEmptyTrash)
        XCTAssertEqual(disabledVisibility.emptyTrashRowCount, 0)

        let userCaps = InventoryActionLogic.capabilitiesFor(state: snapshot, target: .folder(userFolder))
        let userVisibility = InventoryActionSheetVisibility.evaluate(
            target: .folder(userFolder),
            capabilities: userCaps,
            showsWearableAttachRow: false,
            supportsPurgeInventoryFolder: true,
            supportsNotecardEditing: false,
            supportsBoxUnpacking: false
        )
        XCTAssertFalse(userVisibility.showsEmptyTrash)
        XCTAssertEqual(userVisibility.emptyTrashRowCount, 0)
    }

    func testObjectActionSheetDeduplicatesAttachAndGatesUnpackBox() {
        let rootId = UUID()
        let folderId = UUID()
        let boxedObject = InventoryItemInfo(
            id: UUID(),
            parentId: folderId,
            name: "Boxed Jacket",
            assetType: InventoryActionLogic.assetObject,
            description: "",
            assetId: UUID()
        )
        let snapshot = InventorySnapshot(
            rootId: rootId,
            folders: [
                rootId: InventoryFolderInfo(id: rootId, parentId: nil, name: "My Inventory", typeDefault: 8, version: 1),
                folderId: InventoryFolderInfo(id: folderId, parentId: rootId, name: "Objects", typeDefault: -1, version: 1),
            ],
            items: [folderId: [boxedObject]],
            loaded: [rootId, folderId]
        )

        let caps = InventoryActionLogic.capabilitiesFor(state: snapshot, target: .item(boxedObject))
        let wearableSpec = InventoryWearableActionSpec.evaluate(
            item: boxedObject,
            snapshot: snapshot,
            worn: []
        )
        XCTAssertTrue(wearableSpec.showsAttachRow)

        let defaultVisibility = InventoryActionSheetVisibility.evaluate(
            target: .item(boxedObject),
            capabilities: caps,
            showsWearableAttachRow: wearableSpec.showsAttachRow,
            supportsPurgeInventoryFolder: true,
            supportsNotecardEditing: false,
            supportsBoxUnpacking: false
        )
        XCTAssertFalse(defaultVisibility.showsAddAttachment)
        XCTAssertTrue(defaultVisibility.showsRezInWorld)
        XCTAssertFalse(defaultVisibility.showsUnpackBox)
        XCTAssertFalse(defaultVisibility.showsEditNotecard)

        let unpackEnabledVisibility = InventoryActionSheetVisibility.evaluate(
            target: .item(boxedObject),
            capabilities: caps,
            showsWearableAttachRow: wearableSpec.showsAttachRow,
            supportsPurgeInventoryFolder: true,
            supportsNotecardEditing: false,
            supportsBoxUnpacking: true
        )
        XCTAssertTrue(unpackEnabledVisibility.showsUnpackBox)
        XCTAssertFalse(unpackEnabledVisibility.showsAddAttachment)
    }

    func testNotecardActionSheetAndReaderEditCapabilityGating() {
        let rootId = UUID()
        let folderId = UUID()
        let card = InventoryItemInfo(
            id: UUID(),
            parentId: folderId,
            name: "Welcome Note",
            assetType: InventoryActionLogic.assetNotecard,
            description: "",
            assetId: UUID()
        )
        let snapshot = InventorySnapshot(
            rootId: rootId,
            folders: [
                rootId: InventoryFolderInfo(id: rootId, parentId: nil, name: "My Inventory", typeDefault: 8, version: 1),
                folderId: InventoryFolderInfo(id: folderId, parentId: rootId, name: "Notecards", typeDefault: -1, version: 1),
            ],
            items: [folderId: [card]],
            loaded: [rootId, folderId]
        )

        let caps = InventoryActionLogic.capabilitiesFor(state: snapshot, target: .item(card))
        let hiddenVisibility = InventoryActionSheetVisibility.evaluate(
            target: .item(card),
            capabilities: caps,
            showsWearableAttachRow: false,
            supportsPurgeInventoryFolder: true,
            supportsNotecardEditing: false,
            supportsBoxUnpacking: false
        )
        XCTAssertFalse(hiddenVisibility.showsEditNotecard)

        let visibleVisibility = InventoryActionSheetVisibility.evaluate(
            target: .item(card),
            capabilities: caps,
            showsWearableAttachRow: false,
            supportsPurgeInventoryFolder: true,
            supportsNotecardEditing: true,
            supportsBoxUnpacking: false
        )
        XCTAssertTrue(visibleVisibility.showsEditNotecard)

        XCTAssertFalse(NotecardEditorRules.canOpenEditorFromReader(loading: false, error: nil, supportsNotecardEditing: false))
        XCTAssertFalse(NotecardEditorRules.canOpenEditorFromReader(loading: true, error: nil, supportsNotecardEditing: true))
        XCTAssertFalse(NotecardEditorRules.canOpenEditorFromReader(loading: false, error: "Network error", supportsNotecardEditing: true))
        XCTAssertTrue(NotecardEditorRules.canOpenEditorFromReader(loading: false, error: nil, supportsNotecardEditing: true))
    }

    func testNotecardDraftDiscardAndInteractiveDismissRules() {
        XCTAssertFalse(NotecardEditorRules.shouldConfirmDiscard(isCreate: false, body: "hello", initialBody: "hello"))
        XCTAssertTrue(NotecardEditorRules.shouldConfirmDiscard(isCreate: false, body: "hello!", initialBody: "hello"))
        XCTAssertTrue(NotecardEditorRules.shouldConfirmDiscard(isCreate: true, body: "", initialBody: ""))

        XCTAssertFalse(NotecardEditorRules.shouldPreventInteractiveDismiss(isCreate: false, body: "hello", initialBody: "hello", saving: false))
        XCTAssertTrue(NotecardEditorRules.shouldPreventInteractiveDismiss(isCreate: false, body: "hello!", initialBody: "hello", saving: false))
        XCTAssertTrue(NotecardEditorRules.shouldPreventInteractiveDismiss(isCreate: false, body: "hello", initialBody: "hello", saving: true))
        XCTAssertTrue(NotecardEditorRules.shouldPreventInteractiveDismiss(isCreate: true, body: "", initialBody: "", saving: false))
    }

    func testSerializedPayloadByteCountAndExactBoundary() {
        let emptyPayload = NotecardParser.encodeLindenNotecard("", embeddedItemsBlock: nil)
        XCTAssertEqual(
            NotecardEditorRules.serializedByteCount("", embeddedItemsBlock: nil),
            emptyPayload.count
        )

        let embeddedBlock = Array((
            "LLEmbeddedItems version 1\n{\ncount 1\n{\n"
                + "ext char index 0\ninv_item\t0\n\t{\n"
                + "\tname\tWelcome Landmark|\n\t}\n}\n}"
        ).utf8)
        let withEmbedded = NotecardParser.encodeLindenNotecard("Hello", embeddedItemsBlock: embeddedBlock)
        XCTAssertEqual(
            NotecardEditorRules.serializedByteCount("Hello", embeddedItemsBlock: embeddedBlock),
            withEmbedded.count
        )
        XCTAssertGreaterThan(
            NotecardEditorRules.serializedByteCount("Hello", embeddedItemsBlock: embeddedBlock),
            NotecardEditorRules.serializedByteCount("Hello", embeddedItemsBlock: nil)
        )

        // Exact 65,536-byte serialized payload boundary (without embedded block).
        let overheadNoBlock = NotecardEditorRules.serializedByteCount(
            String(repeating: "a", count: 60_000),
            embeddedItemsBlock: nil
        ) - 60_000
        let exactBodyNoBlock = String(repeating: "a", count: 65_536 - overheadNoBlock)
        XCTAssertEqual(
            NotecardEditorRules.serializedByteCount(exactBodyNoBlock, embeddedItemsBlock: nil),
            65_536
        )
        XCTAssertFalse(
            NotecardEditorRules.isSerializedPayloadOverLimit(exactBodyNoBlock, embeddedItemsBlock: nil)
        )
        XCTAssertEqual(
            NotecardEditorRules.serializedPayloadOverLimitBy(exactBodyNoBlock, embeddedItemsBlock: nil),
            0
        )
        XCTAssertTrue(
            NotecardEditorRules.canSave(
                isCreate: false,
                title: "",
                saving: false,
                body: exactBodyNoBlock,
                embeddedItemsBlock: nil,
                canOwnerModify: true,
                connectionState: .connected,
                scene: .active
            )
        )

        // 65,537 bytes (1 byte over serialized limit) must be rejected.
        let oneOverBodyNoBlock = exactBodyNoBlock + "a"
        XCTAssertEqual(
            NotecardEditorRules.serializedByteCount(oneOverBodyNoBlock, embeddedItemsBlock: nil),
            65_537
        )
        XCTAssertTrue(
            NotecardEditorRules.isSerializedPayloadOverLimit(oneOverBodyNoBlock, embeddedItemsBlock: nil)
        )
        XCTAssertEqual(
            NotecardEditorRules.serializedPayloadOverLimitBy(oneOverBodyNoBlock, embeddedItemsBlock: nil),
            1
        )
        XCTAssertFalse(
            NotecardEditorRules.canSave(
                isCreate: false,
                title: "",
                saving: false,
                body: oneOverBodyNoBlock,
                embeddedItemsBlock: nil,
                canOwnerModify: true,
                connectionState: .connected,
                scene: .active
            )
        )

        // Exact 65,536-byte serialized payload boundary WITH embeddedItemsBlock.
        let overheadWithBlock = NotecardEditorRules.serializedByteCount(
            String(repeating: "b", count: 60_000),
            embeddedItemsBlock: embeddedBlock
        ) - 60_000
        let exactBodyWithBlock = String(repeating: "b", count: 65_536 - overheadWithBlock)
        XCTAssertEqual(
            NotecardEditorRules.serializedByteCount(exactBodyWithBlock, embeddedItemsBlock: embeddedBlock),
            65_536
        )
        XCTAssertFalse(
            NotecardEditorRules.isSerializedPayloadOverLimit(exactBodyWithBlock, embeddedItemsBlock: embeddedBlock)
        )
        XCTAssertTrue(
            NotecardEditorRules.canSave(
                isCreate: false,
                title: "",
                saving: false,
                body: exactBodyWithBlock,
                embeddedItemsBlock: embeddedBlock
            )
        )

        let oneOverWithBlock = exactBodyWithBlock + "b"
        XCTAssertEqual(
            NotecardEditorRules.serializedByteCount(oneOverWithBlock, embeddedItemsBlock: embeddedBlock),
            65_537
        )
        XCTAssertTrue(
            NotecardEditorRules.isSerializedPayloadOverLimit(oneOverWithBlock, embeddedItemsBlock: embeddedBlock)
        )
        XCTAssertEqual(
            NotecardEditorRules.serializedPayloadOverLimitBy(oneOverWithBlock, embeddedItemsBlock: embeddedBlock),
            1
        )
        XCTAssertFalse(
            NotecardEditorRules.canSave(
                isCreate: false,
                title: "",
                saving: false,
                body: oneOverWithBlock,
                embeddedItemsBlock: embeddedBlock
            )
        )
    }

    func testNotecardPermissionAndConnectionGateRules() {
        // Copy permission gating for reader text selection.
        XCTAssertTrue(NotecardEditorRules.canCopyText(canOwnerCopy: true))
        XCTAssertFalse(NotecardEditorRules.canCopyText(canOwnerCopy: false))

        // Modify permission gating for reader Edit button.
        XCTAssertTrue(
            NotecardEditorRules.canOpenEditorFromReader(
                loading: false,
                error: nil,
                supportsNotecardEditing: true,
                canOwnerModify: true
            )
        )
        XCTAssertFalse(
            NotecardEditorRules.canOpenEditorFromReader(
                loading: false,
                error: nil,
                supportsNotecardEditing: true,
                canOwnerModify: false
            )
        )

        // Action sheet hides Edit Notecard when canOwnerModify is false.
        let noModifyCard = InventoryItemInfo(
            id: UUID(),
            parentId: UUID(),
            name: "Read Only Card",
            assetType: InventoryActionLogic.assetNotecard,
            description: "",
            assetId: UUID(),
            ownerMask: InventoryPermissions.permCopy
        )
        let caps = InventoryActionLogic.capabilitiesFor(state: InventorySnapshot(), target: .item(noModifyCard))
        let visibility = InventoryActionSheetVisibility.evaluate(
            target: .item(noModifyCard),
            capabilities: caps,
            showsWearableAttachRow: false,
            supportsPurgeInventoryFolder: true,
            supportsNotecardEditing: true,
            supportsBoxUnpacking: false
        )
        XCTAssertFalse(visibility.showsEditNotecard)

        // Modify permission gating for edit-mode save (create mode ignores canOwnerModify).
        XCTAssertFalse(
            NotecardEditorRules.canSave(
                isCreate: false,
                title: "",
                saving: false,
                body: "hello",
                embeddedItemsBlock: nil,
                canOwnerModify: false,
                connectionState: .connected,
                scene: .active
            )
        )
        XCTAssertTrue(
            NotecardEditorRules.canSave(
                isCreate: true,
                title: "New Card",
                saving: false,
                body: "hello",
                embeddedItemsBlock: nil,
                canOwnerModify: false,
                connectionState: .connected,
                scene: .active
            )
        )

        // SimulatorConnectionGatePolicy combinations for .notecardEditor.
        let nonConnectedStates: [SimulatorConnectionGatePolicy.ConnectionState] = [
            .disconnected,
            .connecting,
            .reconnecting,
            .loggingOut,
        ]
        for state in nonConnectedStates {
            XCTAssertFalse(
                NotecardEditorRules.canSave(
                    isCreate: false,
                    title: "",
                    saving: false,
                    body: "hello",
                    embeddedItemsBlock: nil,
                    canOwnerModify: true,
                    connectionState: state,
                    scene: .active
                ),
                "Save must be blocked in state \(state)"
            )
        }
        for scene in [SimulatorConnectionGatePolicy.SceneActivity.inactive, .background] {
            XCTAssertFalse(
                NotecardEditorRules.canSave(
                    isCreate: false,
                    title: "",
                    saving: false,
                    body: "hello",
                    embeddedItemsBlock: nil,
                    canOwnerModify: true,
                    connectionState: .connected,
                    scene: scene
                ),
                "Save must be blocked when scene is \(scene)"
            )
        }
    }
}
