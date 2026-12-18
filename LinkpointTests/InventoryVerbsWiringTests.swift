import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Unit tests covering `CommerceInventoryStore` callback wiring, Quick Unpacker
/// state transitions & unconfirmed-box safety, notecard create/save & error
/// handling, and give-to-resident policy enforcement & no-copy local removal.
@MainActor
final class InventoryVerbsWiringTests: XCTestCase {
    private let selfAgentId = UUID()
    private let recipientId = UUID()
    private let rootFolderId = UUID()
    private let trashFolderId = UUID()
    private let notecardsFolderId = UUID()

    private func makeFastUnpackTiming() -> UnpackTimingConfig {
        UnpackTimingConfig(
            rezPollIntervalMs: 5,
            rezTimeoutMs: 40,
            taskInventoryPollIntervalMs: 5,
            taskInventoryTimeoutMs: 40,
            copySpacingMs: 1,
            verifyPollMs: 5,
            verifyDeadlineMs: 30
        )
    }

    private func makeBoundStore(itemsByFolder: [UUID: [InventoryItemInfo]] = [:]) -> CommerceInventoryStore {
        let store = CommerceInventoryStore()
        store.unpackTiming = makeFastUnpackTiming()
        store.bindSession(gridKey: "agni", name: "Test Resident", agentId: selfAgentId)
        let folders: [UUID: InventoryFolderInfo] = [
            rootFolderId: InventoryFolderInfo(id: rootFolderId, parentId: nil, name: "My Inventory", typeDefault: 8, version: 1),
            trashFolderId: InventoryFolderInfo(id: trashFolderId, parentId: rootFolderId, name: "Trash", typeDefault: 14, version: 1),
            notecardsFolderId: InventoryFolderInfo(id: notecardsFolderId, parentId: rootFolderId, name: "Notecards", typeDefault: 7, version: 1),
        ]
        store.applyInventorySnapshot(InventorySnapshot(
            rootId: rootFolderId,
            folders: folders,
            items: itemsByFolder,
            loaded: Set(folders.keys)
        ))
        return store
    }

    private func waitUntil(timeoutMs: Int = 1_500, condition: @escaping @MainActor () -> Bool) async {
        let deadline = Date().addingTimeInterval(Double(timeoutMs) / 1_000.0)
        while Date() < deadline {
            if condition() { return }
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
    }

    // MARK: - Callback wiring & capability flag

    func testSupportsGiveInventoryItemTracksCallbackWiring() {
        let store = CommerceInventoryStore()
        XCTAssertFalse(store.supportsGiveInventoryItem)

        store.onGiveInventoryItem = { _, _ in true }
        XCTAssertTrue(store.supportsGiveInventoryItem)

        store.onGiveInventoryItem = nil
        XCTAssertFalse(store.supportsGiveInventoryItem)
    }

    func testSupportsQuickUnpackTracksAllSevenCallbacks() {
        let store = CommerceInventoryStore()
        XCTAssertFalse(store.supportsQuickUnpack)
        XCTAssertFalse(store.supportsBoxUnpacking)

        func wireAll() {
            store.onRezInventoryItem = { _, _, completion in completion(nil) }
            store.onRezzedObjectCandidates = { [] }
            store.onRequestTaskInventory = { _ in true }
            store.onTaskInventoryItems = { _ in nil }
            store.onCreateInventoryFolderReturningId = { _, _, completion in completion(UUID(), nil) }
            store.onCopyTaskInventoryToFolder = { _, _, _ in true }
            store.onDeleteObject = { _, _ in true }
        }

        wireAll()
        XCTAssertTrue(store.supportsQuickUnpack)
        XCTAssertTrue(store.supportsBoxUnpacking)

        let clearEach: [(String, @MainActor () -> Void)] = [
            ("onRezInventoryItem", { store.onRezInventoryItem = nil }),
            ("onRezzedObjectCandidates", { store.onRezzedObjectCandidates = nil }),
            ("onRequestTaskInventory", { store.onRequestTaskInventory = nil }),
            ("onTaskInventoryItems", { store.onTaskInventoryItems = nil }),
            ("onCreateInventoryFolderReturningId", { store.onCreateInventoryFolderReturningId = nil }),
            ("onCopyTaskInventoryToFolder", { store.onCopyTaskInventoryToFolder = nil }),
            ("onDeleteObject", { store.onDeleteObject = nil }),
        ]

        for (callbackName, clearCallback) in clearEach {
            wireAll()
            clearCallback()
            XCTAssertFalse(store.supportsQuickUnpack, "Expected supportsQuickUnpack false when \(callbackName) is nil")
            XCTAssertFalse(store.supportsBoxUnpacking, "Expected supportsBoxUnpacking false when \(callbackName) is nil")
        }

        wireAll()
        XCTAssertTrue(store.supportsQuickUnpack)
        XCTAssertTrue(store.supportsBoxUnpacking)
    }

    // MARK: - Quick Unpacker

    func testUnpackBoxHappyPathCopiesVerifiesAndDeletesTemporaryBox() async {
        let boxItem = InventoryItemInfo(
            id: UUID(),
            parentId: rootFolderId,
            name: "Spring Outfit Box",
            assetType: 6,
            description: "Boxed outfit",
            assetId: UUID()
        )
        let store = makeBoundStore(itemsByFolder: [rootFolderId: [boxItem]])
        let destFolderId = UUID()
        let taskItemA = TaskInventoryEntry(id: UUID(), name: "Shirt", assetType: 5, canCopy: true, isScript: false)
        let taskItemB = TaskInventoryEntry(id: UUID(), name: "Pants", assetType: 5, canCopy: true, isScript: false)
        let scriptItem = TaskInventoryEntry(id: UUID(), name: "Hovertext", assetType: 10, canCopy: true, isScript: true)

        var rezzed = false
        var requestedTaskInvLocalId: Int64?
        var copiedTaskItemIds: [UUID] = []
        var deletedLocalIds: [Int64] = []

        store.onRezInventoryItem = { itemId, _, completion in
            XCTAssertEqual(itemId, boxItem.id)
            rezzed = true
            completion(nil)
        }
        store.onRezzedObjectCandidates = {
            var list = [RezzedObjectCandidate(localId: 100, parentId: 0, isAvatar: false, name: "Floor")]
            if rezzed {
                list.append(RezzedObjectCandidate(localId: 901, parentId: 0, isAvatar: false, name: "Spring Outfit Box"))
            }
            return list
        }
        store.onRequestTaskInventory = { localId in
            requestedTaskInvLocalId = localId
            return true
        }
        store.onTaskInventoryItems = { localId in
            localId == 901 ? [taskItemA, taskItemB, scriptItem] : nil
        }
        store.onCreateInventoryFolderReturningId = { _, _, completion in
            completion(destFolderId, nil)
        }
        store.onCopyTaskInventoryToFolder = { localId, itemId, folderId in
            XCTAssertEqual(localId, 901)
            XCTAssertEqual(folderId, destFolderId)
            copiedTaskItemIds.append(itemId)
            // Simulate simulator BulkUpdateInventory delivery into destFolderId.
            let deliveredItem = InventoryItemInfo(
                id: UUID(),
                parentId: destFolderId,
                name: itemId == taskItemA.id ? "Shirt" : "Pants",
                assetType: 5,
                description: "",
                assetId: UUID()
            )
            var nextItems = store.inventorySnapshot.items
            nextItems[destFolderId, default: []].append(deliveredItem)
            store.applyInventorySnapshot(InventorySnapshot(
                rootId: store.inventorySnapshot.rootId,
                folders: store.inventorySnapshot.folders,
                items: nextItems,
                loaded: store.inventorySnapshot.loaded
            ))
            return true
        }
        store.onDeleteObject = { localId, force in
            XCTAssertFalse(force)
            deletedLocalIds.append(localId)
            return true
        }

        store.unpackBoxItem(item: boxItem)
        await waitUntil {
            if case .done = store.unpackProgress { return true }
            return false
        }

        XCTAssertEqual(requestedTaskInvLocalId, 901)
        XCTAssertEqual(copiedTaskItemIds, [taskItemA.id, taskItemB.id])
        XCTAssertEqual(deletedLocalIds, [901])
        XCTAssertEqual(
            store.unpackProgress,
            .done(
                itemName: "Spring Outfit Box",
                summary: SafeUnpackPolicy.verifiedSummary(confirmed: 2, copied: 2, boxName: "Spring Outfit Box")
            )
        )
    }

    func testUnpackBoxUnconfirmedNeverDeletesBoxUntilManualDeleteUnpackedBox() async {
        let boxItem = InventoryItemInfo(
            id: UUID(),
            parentId: rootFolderId,
            name: "No-Copy Gacha Box",
            assetType: 6,
            description: "",
            assetId: UUID()
        )
        let store = makeBoundStore(itemsByFolder: [rootFolderId: [boxItem]])
        let destFolderId = UUID()
        let prize = TaskInventoryEntry(id: UUID(), name: "Rare Prize", assetType: 6, canCopy: false, isScript: false)

        var rezzed = false
        var deletedLocalIds: [Int64] = []

        store.onRezInventoryItem = { _, _, completion in
            rezzed = true
            completion(nil)
        }
        store.onRezzedObjectCandidates = {
            rezzed ? [RezzedObjectCandidate(localId: 777, parentId: 0, isAvatar: false, name: "No-Copy Gacha Box")] : []
        }
        store.onRequestTaskInventory = { _ in true }
        store.onTaskInventoryItems = { _ in [prize] }
        store.onCreateInventoryFolderReturningId = { _, _, completion in completion(destFolderId, nil) }
        store.onCopyTaskInventoryToFolder = { _, _, _ in true }
        store.onDeleteObject = { localId, _ in
            deletedLocalIds.append(localId)
            return true
        }

        store.unpackBoxItem(item: boxItem)
        await waitUntil {
            if case .unconfirmed = store.unpackProgress { return true }
            return false
        }

        // Guardrail 1: box must NEVER be deleted before copy confirmation.
        XCTAssertTrue(deletedLocalIds.isEmpty)
        XCTAssertEqual(
            store.unpackProgress,
            .unconfirmed(
                itemName: "No-Copy Gacha Box",
                reason: SafeUnpackPolicy.unconfirmedReason(boxName: "No-Copy Gacha Box"),
                boxLocalId: 777
            )
        )

        // Manual cleanup invokes deleteObject and returns to .idle.
        store.deleteUnpackedBox(localId: 777)
        XCTAssertEqual(deletedLocalIds, [777])
        XCTAssertEqual(store.unpackProgress, .idle)
    }

    func testUnpackBoxLifecycleCancellationSurfacesCleanError() async {
        let boxItem = InventoryItemInfo(
            id: UUID(),
            parentId: rootFolderId,
            name: "Slow Box",
            assetType: 6,
            description: "",
            assetId: UUID()
        )
        let store = makeBoundStore(itemsByFolder: [rootFolderId: [boxItem]])
        store.unpackTiming.rezTimeoutMs = 5_000
        store.onRezInventoryItem = { _, _, completion in completion(nil) }
        store.onRezzedObjectCandidates = { [] }
        store.onRequestTaskInventory = { _ in true }
        store.onTaskInventoryItems = { _ in nil }
        store.onCreateInventoryFolderReturningId = { _, _, completion in completion(UUID(), nil) }
        store.onCopyTaskInventoryToFolder = { _, _, _ in true }
        store.onDeleteObject = { _, _ in true }

        store.unpackBoxItem(item: boxItem)
        await waitUntil {
            if case .working = store.unpackProgress { return true }
            return false
        }

        store.cancelInFlightInventoryOperationsForLifecycleBoundary(reason: "Cancelled in background.")
        XCTAssertEqual(
            store.unpackProgress,
            .error(itemName: "Slow Box", reason: "Cancelled in background.")
        )
    }

    // MARK: - Notecard create & save

    func testCreateNotecardCleansTitleAndInsertsIntoSnapshot() async throws {
        let store = makeBoundStore()
        let newItemId = UUID()
        let newAssetId = UUID()
        var receivedName: String?
        var receivedBody: String?

        store.onCreateNotecard = { folderId, name, body in
            XCTAssertEqual(folderId, self.notecardsFolderId)
            receivedName = name
            receivedBody = body
            return InventoryItemInfo(
                id: newItemId,
                parentId: folderId,
                name: name,
                assetType: 7,
                description: "",
                assetId: newAssetId,
                invType: 7
            )
        }

        try await store.createNotecard(folderId: notecardsFolderId, name: "   ", body: "Hello\r\nWorld")
        XCTAssertEqual(receivedName, "New Note")
        XCTAssertEqual(receivedBody, "Hello\r\nWorld")
        let stored = store.inventorySnapshot.items[notecardsFolderId]?.first(where: { $0.id == newItemId })
        XCTAssertEqual(stored?.assetId, newAssetId)
    }

    func testSaveNotecardTextUpdatesAssetIdAndPropagatesErrors() async throws {
        let noteId = UUID()
        let oldAssetId = UUID()
        let updatedAssetId = UUID()
        let note = InventoryItemInfo(
            id: noteId,
            parentId: notecardsFolderId,
            name: "Field Notes",
            assetType: 7,
            description: "",
            assetId: oldAssetId,
            invType: 7
        )
        let store = makeBoundStore(itemsByFolder: [notecardsFolderId: [note]])

        let editContext = NotecardEmbeddedItemsPolicy.EditContext(
            itemId: noteId.uuidString,
            parsed: NotecardParser.ParsedNotecard(bodyText: "")
        )

        store.onSaveNotecardText = { itemId, body, embeddedItemsBlock in
            XCTAssertEqual(itemId, noteId)
            XCTAssertEqual(body, "Updated body")
            XCTAssertNil(embeddedItemsBlock)
            return updatedAssetId
        }

        try await store.saveNotecardText(
            item: note,
            body: "Updated body",
            editContext: editContext
        )
        let refreshed = store.inventorySnapshot.items[notecardsFolderId]?.first(where: { $0.id == noteId })
        XCTAssertEqual(refreshed?.assetId, updatedAssetId)

        // Error propagation when handler throws.
        store.onSaveNotecardText = { _, _, _ in throw InventoryBridgeError.notecardFetchFailed(500) }
        do {
            try await store.saveNotecardText(
                item: note,
                body: "Failing save",
                editContext: editContext
            )
            XCTFail("Expected notecard save error to propagate")
        } catch let error as InventoryBridgeError {
            if case .notecardFetchFailed(500) = error {
                // Expected.
            } else {
                XCTFail("Unexpected InventoryBridgeError: \(error)")
            }
        }
    }

    // MARK: - Give to Resident

    func testGiveInventoryItemEnforcesPolicyBeforeSend() async {
        let noTransferItem = InventoryItemInfo(
            id: UUID(),
            parentId: rootFolderId,
            name: "No-Transfer Hat",
            assetType: 6,
            description: "",
            assetId: UUID(),
            ownerMask: InventoryPermissions.permCopy
        )
        let trashedItem = InventoryItemInfo(
            id: UUID(),
            parentId: trashFolderId,
            name: "Trashed Gift",
            assetType: 6,
            description: "",
            assetId: UUID(),
            ownerMask: InventoryPermissions.permTransfer | InventoryPermissions.permCopy
        )
        let linkItem = InventoryItemInfo(
            id: UUID(),
            parentId: rootFolderId,
            name: "Link",
            assetType: 24,
            description: "",
            assetId: UUID(),
            ownerMask: InventoryPermissions.permTransfer | InventoryPermissions.permCopy
        )
        let store = makeBoundStore(itemsByFolder: [
            rootFolderId: [noTransferItem, linkItem],
            trashFolderId: [trashedItem],
        ])
        var sendCalls = 0
        store.onGiveInventoryItem = { _, _ in
            sendCalls += 1
            return true
        }

        for (item, target, expectedReason) in [
            (noTransferItem, recipientId, InventoryGiveDenial.noTransferPermission),
            (trashedItem, recipientId, InventoryGiveDenial.inTrash),
            (linkItem, recipientId, InventoryGiveDenial.isLink),
            (trashedItem, selfAgentId, InventoryGiveDenial.selfRecipient),
            (trashedItem, InventoryStreaming.nullUuid, InventoryGiveDenial.invalidRecipient),
        ] {
            do {
                try await store.giveInventoryItem(item: item, recipientId: target)
                XCTFail("Expected denial \(expectedReason)")
            } catch let error as InventoryGiveError {
                XCTAssertEqual(error, .denied(expectedReason))
            } catch {
                XCTFail("Unexpected error: \(error)")
            }
        }
        XCTAssertEqual(sendCalls, 0)
    }

    func testGiveInventoryItemRemovesNoCopyLocalItemOnlyAfterConfirmedSend() async throws {
        let copyableItem = InventoryItemInfo(
            id: UUID(),
            parentId: rootFolderId,
            name: "Copyable Landmark",
            assetType: 3,
            description: "",
            assetId: UUID(),
            ownerMask: InventoryPermissions.permCopy | InventoryPermissions.permTransfer
        )
        let noCopyItem = InventoryItemInfo(
            id: UUID(),
            parentId: rootFolderId,
            name: "Unique Trophy",
            assetType: 6,
            description: "",
            assetId: UUID(),
            ownerMask: InventoryPermissions.permTransfer
        )
        let store = makeBoundStore(itemsByFolder: [rootFolderId: [copyableItem, noCopyItem]])

        // 1. Copyable item: sent and local copy stays in inventory.
        store.onGiveInventoryItem = { _, _ in true }
        try await store.giveInventoryItem(item: copyableItem, recipientId: recipientId)
        XCTAssertTrue(store.inventorySnapshot.items[rootFolderId]?.contains(where: { $0.id == copyableItem.id }) == true)

        // 2. No-copy item when send returns false: local copy MUST NOT be removed.
        store.onGiveInventoryItem = { _, _ in false }
        do {
            try await store.giveInventoryItem(item: noCopyItem, recipientId: recipientId)
            XCTFail("Expected sendFailed error")
        } catch let error as InventoryGiveError {
            XCTAssertEqual(error, .sendFailed)
        }
        XCTAssertTrue(store.inventorySnapshot.items[rootFolderId]?.contains(where: { $0.id == noCopyItem.id }) == true)

        // 3. No-copy item when send succeeds: local copy IS removed after confirmation.
        store.onGiveInventoryItem = { _, _ in true }
        try await store.giveInventoryItem(item: noCopyItem, recipientId: recipientId)
        XCTAssertFalse(store.inventorySnapshot.items[rootFolderId]?.contains(where: { $0.id == noCopyItem.id }) == true)
    }

    // MARK: - Clipboard, Paste, and Trash Restore Wiring

    func testClipboardLifecycleClearsOnLogoutAndPermanentDelete() async {
        let itemA = InventoryItemInfo(
            id: UUID(),
            parentId: notecardsFolderId,
            name: "Project Notes",
            assetType: InventoryActionLogic.assetNotecard,
            description: "Specs",
            assetId: UUID(),
            invType: 7,
            ownerMask: InventoryPermissions.permCopy
        )
        let itemB = InventoryItemInfo(
            id: UUID(),
            parentId: notecardsFolderId,
            name: "Other Notes",
            assetType: InventoryActionLogic.assetNotecard,
            description: "",
            assetId: UUID(),
            invType: 7,
            ownerMask: InventoryPermissions.permCopy
        )
        let store = makeBoundStore(itemsByFolder: [notecardsFolderId: [itemA, itemB]])
        store.onRemoveInventoryItem = { _, completion in completion(nil) }

        store.copyToInventoryClipboard(itemA)
        XCTAssertEqual(store.inventoryClipboard?.itemId, itemA.id)
        XCTAssertEqual(store.inventoryClipboard?.canOwnerCopy, true)

        // Deleting an unrelated item keeps the clipboard intact.
        let removedOther = await store.deleteInventoryItem(itemId: itemB.id)
        XCTAssertTrue(removedOther)
        await waitUntil { store.inventoryClipboard?.itemId == itemA.id }
        XCTAssertEqual(store.inventoryClipboard?.itemId, itemA.id)

        // Permanently deleting the copied item clears the clipboard.
        let removedCopied = await store.deleteInventoryItem(itemId: itemA.id)
        XCTAssertTrue(removedCopied)
        await waitUntil { store.inventoryClipboard == nil }
        XCTAssertNil(store.inventoryClipboard)

        // Logout always clears the clipboard.
        store.copyToInventoryClipboard(itemB)
        XCTAssertEqual(store.inventoryClipboard?.itemId, itemB.id)
        store.resetForLogout()
        XCTAssertNil(store.inventoryClipboard)
    }

    func testPasteClipboardItemInvokesCopyVerbAndBlocksNoCopyOrDisallowedFolders() async {
        let copyableItem = InventoryItemInfo(
            id: UUID(),
            parentId: notecardsFolderId,
            name: "Script Template",
            assetType: InventoryActionLogic.assetScript,
            description: "",
            assetId: UUID(),
            invType: 10,
            ownerMask: InventoryPermissions.permCopy
        )
        let noCopyItem = InventoryItemInfo(
            id: UUID(),
            parentId: notecardsFolderId,
            name: "Unique Box",
            assetType: InventoryActionLogic.assetObject,
            description: "",
            assetId: UUID(),
            invType: 6,
            ownerMask: InventoryPermissions.permTransfer
        )
        let store = makeBoundStore(itemsByFolder: [notecardsFolderId: [copyableItem, noCopyItem]])
        XCTAssertFalse(store.supportsCopyInventoryItem)

        var copiedCalls: [(UUID, UUID, String)] = []
        var fetchedFolderIds: [UUID] = []
        store.onCopyInventoryItem = { itemId, targetFolderId, newName, completion in
            copiedCalls.append((itemId, targetFolderId, newName))
            completion(nil)
        }
        store.onFetchInventoryFolder = { folderId, completion in
            fetchedFolderIds.append(folderId)
            completion(nil)
        }
        XCTAssertTrue(store.supportsCopyInventoryItem)

        // Copyable item pastes into eligible folder and triggers refresh.
        store.copyToInventoryClipboard(copyableItem)
        var pasteError: Error?
        let donePaste = expectation(description: "paste completes")
        store.pasteClipboardItem(into: rootFolderId) { err in
            pasteError = err
            donePaste.fulfill()
        }
        await fulfillment(of: [donePaste], timeout: 1.0)
        XCTAssertNil(pasteError)
        XCTAssertEqual(copiedCalls.count, 1)
        XCTAssertEqual(copiedCalls.first?.0, copyableItem.id)
        XCTAssertEqual(copiedCalls.first?.1, rootFolderId)
        XCTAssertEqual(copiedCalls.first?.2, copyableItem.name)
        await waitUntil { fetchedFolderIds.contains(self.rootFolderId) }
        XCTAssertTrue(fetchedFolderIds.contains(rootFolderId))

        // Pasting into Trash is blocked.
        let doneTrash = expectation(description: "trash paste rejected")
        store.pasteClipboardItem(into: trashFolderId) { err in
            XCTAssertNotNil(err)
            doneTrash.fulfill()
        }
        await fulfillment(of: [doneTrash], timeout: 1.0)
        XCTAssertEqual(copiedCalls.count, 1)

        // No-copy item is blocked from Paste.
        store.copyToInventoryClipboard(noCopyItem)
        let doneNoCopy = expectation(description: "no-copy paste rejected")
        store.pasteClipboardItem(into: rootFolderId) { err in
            XCTAssertNotNil(err)
            doneNoCopy.fulfill()
        }
        await fulfillment(of: [doneNoCopy], timeout: 1.0)
        XCTAssertEqual(copiedCalls.count, 1)
    }

    func testRestoreFromTrashMovesTargetAndRefreshesTrashAndDestination() async {
        let trashedNotecard = InventoryItemInfo(
            id: UUID(),
            parentId: trashFolderId,
            name: "Recovered Note",
            assetType: InventoryActionLogic.assetNotecard,
            description: "",
            assetId: UUID(),
            invType: 7
        )
        let store = makeBoundStore(itemsByFolder: [trashFolderId: [trashedNotecard]])

        var movedItems: [(UUID, UUID)] = []
        var fetchedFolderIds: [UUID] = []
        store.onMoveInventoryItem = { itemId, targetFolderId, _, completion in
            movedItems.append((itemId, targetFolderId))
            completion(nil)
        }
        store.onFetchInventoryFolder = { folderId, completion in
            fetchedFolderIds.append(folderId)
            completion(nil)
        }

        var restoredDestination: InventoryRestoreDestination?
        let doneRestore = expectation(description: "restore completes")
        store.restoreFromTrash(target: .item(trashedNotecard)) { result in
            if case .success(let destination) = result {
                restoredDestination = destination
            }
            doneRestore.fulfill()
        }
        await fulfillment(of: [doneRestore], timeout: 1.0)

        XCTAssertEqual(
            restoredDestination,
            InventoryRestoreDestination(folderId: notecardsFolderId, folderName: "Notecards")
        )
        XCTAssertEqual(movedItems.count, 1)
        XCTAssertEqual(movedItems.first?.0, trashedNotecard.id)
        XCTAssertEqual(movedItems.first?.1, notecardsFolderId)
        await waitUntil {
            fetchedFolderIds.contains(self.trashFolderId)
                && fetchedFolderIds.contains(self.notecardsFolderId)
        }
        XCTAssertTrue(fetchedFolderIds.contains(trashFolderId))
        XCTAssertTrue(fetchedFolderIds.contains(notecardsFolderId))
    }
}
