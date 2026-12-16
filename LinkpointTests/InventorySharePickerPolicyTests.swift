// Mirror cycle 677: recipient-first inventory share picker
// (Android PR #1178 InventorySharePickerLogicTest, translated).
// UNVERIFIED-ON-APPLE (no Xcode); Appetize verdict owed.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class InventorySharePickerPolicyTests: XCTestCase {
    private func item(
        _ name: String,
        parentId: UUID,
        assetType: Int = 3,
        ownerMask: UInt32 = InventoryPermissions.permCMT,
        description: String = ""
    ) -> InventoryItemInfo {
        InventoryItemInfo(
            id: UUID(),
            parentId: parentId,
            name: name,
            assetType: assetType,
            description: description,
            assetId: UUID(),
            ownerMask: ownerMask
        )
    }

    private func folder(
        id: UUID = UUID(),
        parentId: UUID?,
        name: String,
        typeDefault: Int = -1
    ) -> InventoryFolderInfo {
        InventoryFolderInfo(
            id: id,
            parentId: parentId,
            name: name,
            typeDefault: typeDefault,
            version: 1
        )
    }

    func testCanOpenForRecipientBlocksDisconnectedNullAndSelf() {
        let selfId = UUID()
        let peerId = UUID()
        XCTAssertTrue(InventorySharePickerPolicy.canOpenForRecipient(
            isConnected: true, selfId: selfId, recipientId: peerId))
        XCTAssertFalse(InventorySharePickerPolicy.canOpenForRecipient(
            isConnected: false, selfId: selfId, recipientId: peerId))
        XCTAssertFalse(InventorySharePickerPolicy.canOpenForRecipient(
            isConnected: true, selfId: selfId, recipientId: selfId))
        XCTAssertFalse(InventorySharePickerPolicy.canOpenForRecipient(
            isConnected: true, selfId: selfId,
            recipientId: InventorySnapshot.zeroUUID))
    }

    func testEvaluateItemEnforcesTransferLinkTrashCurrentOutfitLibraryAndNoCopy() {
        let root = folder(parentId: nil, name: "My Inventory", typeDefault: 8)
        let gifts = folder(parentId: root.id, name: "Gifts")
        let trash = folder(parentId: root.id, name: "Trash", typeDefault: 14)
        let cof = folder(parentId: root.id, name: "Current Outfit", typeDefault: 46)
        let library = folder(parentId: nil, name: "Library", typeDefault: 8)
        let ok = item("Welcome Landmark", parentId: gifts.id)
        let noCopy = item(
            "Rare Sculpture", parentId: gifts.id,
            ownerMask: InventoryPermissions.permTransfer)
        let noTransfer = item(
            "Personal HUD", parentId: gifts.id,
            ownerMask: InventoryPermissions.permCopy | InventoryPermissions.permModify)
        let link = item("Outfit Link", parentId: gifts.id, assetType: 24)
        let trashItem = item("Old Notecard", parentId: trash.id)
        let cofItem = item("Worn Jacket", parentId: cof.id)
        let libraryItem = item("Library Texture", parentId: library.id)
        let state = InventorySnapshot(
            rootId: root.id,
            folders: Dictionary(uniqueKeysWithValues: [root, gifts, trash, cof, library]
                .map { ($0.id, $0) }),
            items: [
                gifts.id: [ok, noCopy, noTransfer, link],
                trash.id: [trashItem],
                cof.id: [cofItem],
                library.id: [libraryItem],
            ],
            loaded: [root.id, gifts.id, trash.id, cof.id, library.id]
        )

        let okEval = InventorySharePickerPolicy.evaluateItem(state: state, item: ok)
        XCTAssertTrue(okEval.canShare)
        XCTAssertFalse(okEval.requiresNoCopyConfirm)
        XCTAssertNil(okEval.blockedReason)

        let noCopyEval = InventorySharePickerPolicy.evaluateItem(state: state, item: noCopy)
        XCTAssertTrue(noCopyEval.canShare)
        XCTAssertTrue(noCopyEval.requiresNoCopyConfirm)

        XCTAssertEqual(
            InventorySharePickerPolicy.evaluateItem(state: state, item: noTransfer)
                .blockedReason, .notTransferable)
        XCTAssertEqual(
            InventorySharePickerPolicy.evaluateItem(state: state, item: link)
                .blockedReason, .link)
        XCTAssertEqual(
            InventorySharePickerPolicy.evaluateItem(state: state, item: trashItem)
                .blockedReason, .trashItem)
        XCTAssertEqual(
            InventorySharePickerPolicy.evaluateItem(state: state, item: cofItem)
                .blockedReason, .currentOutfitItem)
        XCTAssertEqual(
            InventorySharePickerPolicy.evaluateItem(state: state, item: libraryItem)
                .blockedReason, .libraryItem)
    }

    func testEvaluateFolderDetectsUnloadedSubtreeNoCopyAndRestricted() {
        let root = folder(parentId: nil, name: "My Inventory", typeDefault: 8)
        let clean = folder(parentId: root.id, name: "Gift Box")
        let unloadedParent = folder(parentId: root.id, name: "Pending Pack")
        let unloadedChild = folder(parentId: unloadedParent.id, name: "Nested")
        let restricted = folder(parentId: root.id, name: "Mixed Pack")
        let library = folder(parentId: nil, name: "Library", typeDefault: 8)
        let trash = folder(parentId: root.id, name: "Trash", typeDefault: 14)
        let cof = folder(parentId: root.id, name: "Current Outfit", typeDefault: 46)
        let noCopy = item(
            "Unique Token", parentId: clean.id,
            ownerMask: InventoryPermissions.permTransfer)
        let bound = item(
            "Bound Item", parentId: restricted.id,
            ownerMask: InventoryPermissions.permCopy)
        let all = [root, clean, unloadedParent, unloadedChild, restricted, library, trash, cof]
        let state = InventorySnapshot(
            rootId: root.id,
            folders: Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) }),
            items: [clean.id: [noCopy], restricted.id: [bound]],
            loaded: [root.id, clean.id, unloadedParent.id, restricted.id,
                     library.id, trash.id, cof.id]
        )

        let cleanEval = InventorySharePickerPolicy.evaluateFolder(state: state, folder: clean)
        XCTAssertTrue(cleanEval.canShare)
        XCTAssertTrue(cleanEval.requiresNoCopyConfirm)
        XCTAssertFalse(cleanEval.hasUnloadedSubtree)

        let unloadedEval = InventorySharePickerPolicy.evaluateFolder(
            state: state, folder: unloadedParent)
        XCTAssertTrue(unloadedEval.canShare)
        XCTAssertTrue(unloadedEval.hasUnloadedSubtree)

        XCTAssertEqual(
            InventorySharePickerPolicy.evaluateFolder(state: state, folder: restricted)
                .blockedReason, .folderContainsNonTransferable)
        XCTAssertEqual(
            InventorySharePickerPolicy.evaluateFolder(state: state, folder: library)
                .blockedReason, .libraryFolder)
        XCTAssertFalse(
            InventorySharePickerPolicy.evaluateFolder(state: state, folder: trash).canShare)
        XCTAssertFalse(
            InventorySharePickerPolicy.evaluateFolder(state: state, folder: cof).canShare)
        XCTAssertFalse(
            InventorySharePickerPolicy.evaluateFolder(state: state, folder: root).canShare)
    }

    func testFilterEntriesBrowsesCurrentFolderAndSupportsGlobalSearch() {
        let root = folder(parentId: nil, name: "My Inventory", typeDefault: 8)
        let landmarks = folder(parentId: root.id, name: "Landmarks", typeDefault: 3)
        let notes = folder(parentId: root.id, name: "Notecards", typeDefault: 7)
        let beach = item("Sunset Beach", parentId: landmarks.id, description: "Tropical cove")
        let club = item("Club Rules", parentId: notes.id, description: "Welcome info")
        let state = InventorySnapshot(
            rootId: root.id,
            folders: Dictionary(uniqueKeysWithValues: [root, landmarks, notes]
                .map { ($0.id, $0) }),
            items: [landmarks.id: [beach], notes.id: [club]],
            loaded: [root.id, landmarks.id, notes.id]
        )

        let browse = InventorySharePickerPolicy.filterEntries(
            state: state, currentFolderId: root.id, query: "")
        XCTAssertFalse(browse.isGlobalSearch)
        XCTAssertEqual(browse.folders.count, 2)
        XCTAssertTrue(browse.items.isEmpty)

        let searchBeach = InventorySharePickerPolicy.filterEntries(
            state: state, currentFolderId: root.id, query: "sunset")
        XCTAssertTrue(searchBeach.isGlobalSearch)
        XCTAssertEqual(searchBeach.items, [beach])

        let searchFolder = InventorySharePickerPolicy.filterEntries(
            state: state, currentFolderId: root.id, query: "notecard")
        XCTAssertTrue(searchFolder.isGlobalSearch)
        XCTAssertEqual(searchFolder.folders, [notes])
    }
}
