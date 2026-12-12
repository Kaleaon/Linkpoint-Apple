import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Unit tests for inventory action capabilities (wear/attach, rez, gesture
/// activation), Trash & Lost-and-Found purge guards, multi-select bulk
/// organisation protection guards, and throttled deep-search folder discovery.
final class InventoryActionsAndBulkTests: XCTestCase {
    private let rootId = UUID(uuidString: "10000000-0000-4000-8000-000000000001")!
    private let trashId = UUID(uuidString: "10000000-0000-4000-8000-000000000002")!
    private let lostAndFoundId = UUID(uuidString: "10000000-0000-4000-8000-000000000003")!
    private let objectsSystemId = UUID(uuidString: "10000000-0000-4000-8000-000000000004")!
    private let userFolderId = UUID(uuidString: "10000000-0000-4000-8000-000000000005")!
    private let childFolderId = UUID(uuidString: "10000000-0000-4000-8000-000000000006")!
    private let trashedFolderId = UUID(uuidString: "10000000-0000-4000-8000-000000000007")!
    private let unloadedFolderId = UUID(uuidString: "10000000-0000-4000-8000-000000000008")!

    private let shirtId = UUID(uuidString: "20000000-0000-4000-8000-000000000001")!
    private let shapeId = UUID(uuidString: "20000000-0000-4000-8000-000000000002")!
    private let objectId = UUID(uuidString: "20000000-0000-4000-8000-000000000003")!
    private let gestureId = UUID(uuidString: "20000000-0000-4000-8000-000000000004")!
    private let notecardId = UUID(uuidString: "20000000-0000-4000-8000-000000000005")!
    private let landmarkId = UUID(uuidString: "20000000-0000-4000-8000-000000000006")!
    private let textureId = UUID(uuidString: "20000000-0000-4000-8000-000000000007")!
    private let trashedItemId = UUID(uuidString: "20000000-0000-4000-8000-000000000008")!

    private func makeSnapshot() -> InventorySnapshot {
        InventorySnapshot(
            rootId: rootId,
            folders: [
                rootId: InventoryFolderInfo(id: rootId, parentId: nil, name: "My Inventory", typeDefault: 8, version: 1),
                trashId: InventoryFolderInfo(id: trashId, parentId: rootId, name: "Trash", typeDefault: 14, version: 1),
                lostAndFoundId: InventoryFolderInfo(id: lostAndFoundId, parentId: rootId, name: "Lost And Found", typeDefault: 16, version: 1),
                objectsSystemId: InventoryFolderInfo(id: objectsSystemId, parentId: rootId, name: "Objects", typeDefault: 6, version: 1),
                userFolderId: InventoryFolderInfo(id: userFolderId, parentId: rootId, name: "My Stuff", typeDefault: -1, version: 1),
                childFolderId: InventoryFolderInfo(id: childFolderId, parentId: userFolderId, name: "Nested", typeDefault: -1, version: 1),
                trashedFolderId: InventoryFolderInfo(id: trashedFolderId, parentId: trashId, name: "Old Folder", typeDefault: -1, version: 1),
                unloadedFolderId: InventoryFolderInfo(id: unloadedFolderId, parentId: userFolderId, name: "Archive", typeDefault: -1, version: 1),
            ],
            items: [
                userFolderId: [
                    InventoryItemInfo(id: shirtId, parentId: userFolderId, name: "Red Shirt", assetType: InventoryActionLogic.assetClothing, description: "", assetId: UUID()),
                    InventoryItemInfo(id: shapeId, parentId: userFolderId, name: "Avatar Shape", assetType: InventoryActionLogic.assetBodyPart, description: "", assetId: UUID()),
                    InventoryItemInfo(id: objectId, parentId: userFolderId, name: "Campfire", assetType: InventoryActionLogic.assetObject, description: "", assetId: UUID()),
                    InventoryItemInfo(id: gestureId, parentId: userFolderId, name: "Wave", assetType: InventoryActionLogic.assetGesture, description: "", assetId: UUID()),
                    InventoryItemInfo(id: notecardId, parentId: userFolderId, name: "Readme", assetType: InventoryActionLogic.assetNotecard, description: "", assetId: UUID()),
                    InventoryItemInfo(id: landmarkId, parentId: userFolderId, name: "Home", assetType: InventoryActionLogic.assetLandmark, description: "", assetId: UUID()),
                    InventoryItemInfo(id: textureId, parentId: userFolderId, name: "Wood", assetType: InventoryActionLogic.assetTexture, description: "", assetId: UUID()),
                ],
                trashId: [
                    InventoryItemInfo(id: trashedItemId, parentId: trashId, name: "Discarded", assetType: InventoryActionLogic.assetObject, description: "", assetId: UUID()),
                ],
            ],
            loaded: [rootId, userFolderId, trashId]
        )
    }

    // MARK: - InventoryActionLogic.capabilitiesFor flags

    func testClothingAndBodyPartEnableWearOnly() {
        let snap = makeSnapshot()
        let items = snap.items[userFolderId]!
        let shirt = items.first { $0.id == shirtId }!
        let shape = items.first { $0.id == shapeId }!

        let shirtCaps = InventoryActionLogic.capabilitiesFor(state: snap, target: .item(shirt))
        XCTAssertTrue(shirtCaps.canWearOrAttach)
        XCTAssertFalse(shirtCaps.canRezInWorld)
        XCTAssertFalse(shirtCaps.canToggleGestureActive)
        XCTAssertFalse(shirtCaps.canEmptyTrashWithConfirm)

        let shapeCaps = InventoryActionLogic.capabilitiesFor(state: snap, target: .item(shape))
        XCTAssertTrue(shapeCaps.canWearOrAttach)
        XCTAssertFalse(shapeCaps.canRezInWorld)
        XCTAssertFalse(shapeCaps.canToggleGestureActive)
    }

    func testObjectEnablesWearAttachAndRezInWorld() {
        let snap = makeSnapshot()
        let obj = snap.items[userFolderId]!.first { $0.id == objectId }!
        let caps = InventoryActionLogic.capabilitiesFor(state: snap, target: .item(obj))

        XCTAssertTrue(caps.canWearOrAttach)
        XCTAssertTrue(caps.canRezInWorld)
        XCTAssertFalse(caps.canToggleGestureActive)
    }

    func testGestureEnablesToggleGestureActiveOnly() {
        let snap = makeSnapshot()
        let gesture = snap.items[userFolderId]!.first { $0.id == gestureId }!
        let caps = InventoryActionLogic.capabilitiesFor(state: snap, target: .item(gesture))

        XCTAssertFalse(caps.canWearOrAttach)
        XCTAssertFalse(caps.canRezInWorld)
        XCTAssertTrue(caps.canToggleGestureActive)
    }

    func testNonActionableAssetTypesAndFoldersDisableNewActionFlags() {
        let snap = makeSnapshot()
        let items = snap.items[userFolderId]!
        for id in [notecardId, landmarkId, textureId] {
            let item = items.first { $0.id == id }!
            let caps = InventoryActionLogic.capabilitiesFor(state: snap, target: .item(item))
            XCTAssertFalse(caps.canWearOrAttach)
            XCTAssertFalse(caps.canRezInWorld)
            XCTAssertFalse(caps.canToggleGestureActive)
        }

        let folderCaps = InventoryActionLogic.capabilitiesFor(state: snap, target: .folder(snap.folders[userFolderId]!))
        XCTAssertFalse(folderCaps.canWearOrAttach)
        XCTAssertFalse(folderCaps.canRezInWorld)
        XCTAssertFalse(folderCaps.canToggleGestureActive)
    }

    // MARK: - Trash and Lost and Found purge eligibility

    func testPurgeEligibilityAllowsOnlyTrashAndLostAndFound() {
        let snap = makeSnapshot()
        XCTAssertTrue(snap.canPurgeFolder(trashId))
        XCTAssertTrue(snap.canPurgeFolder(lostAndFoundId))
        XCTAssertFalse(snap.canPurgeFolder(rootId))
        XCTAssertFalse(snap.canPurgeFolder(objectsSystemId))
        XCTAssertFalse(snap.canPurgeFolder(userFolderId))
        XCTAssertFalse(snap.canPurgeFolder(trashedFolderId))
        XCTAssertFalse(snap.canPurgeFolder(UUID()))

        let trashCaps = InventoryActionLogic.capabilitiesFor(state: snap, target: .folder(snap.folders[trashId]!))
        XCTAssertTrue(trashCaps.canEmptyTrashWithConfirm)
        XCTAssertTrue(trashCaps.isProtectedSystemFolder)
        XCTAssertFalse(trashCaps.canRename)
        XCTAssertFalse(trashCaps.canMove)
        XCTAssertFalse(trashCaps.canDeletePermanentlyWithConfirm)

        let userCaps = InventoryActionLogic.capabilitiesFor(state: snap, target: .folder(snap.folders[userFolderId]!))
        XCTAssertFalse(userCaps.canEmptyTrashWithConfirm)
    }

    // MARK: - Bulk selection protection guards

    func testBulkSelectionRefusesProtectedSystemFolders() {
        let snap = makeSnapshot()
        var sel = InventoryBulkSelection()

        XCTAssertFalse(sel.canSelectFolder(rootId, in: snap))
        XCTAssertFalse(sel.canSelectFolder(trashId, in: snap))
        XCTAssertFalse(sel.canSelectFolder(lostAndFoundId, in: snap))
        XCTAssertFalse(sel.canSelectFolder(objectsSystemId, in: snap))
        XCTAssertTrue(sel.canSelectFolder(userFolderId, in: snap))
        XCTAssertTrue(sel.canSelectFolder(trashedFolderId, in: snap))

        XCTAssertFalse(sel.toggleFolder(rootId, in: snap))
        XCTAssertFalse(sel.toggleFolder(trashId, in: snap))
        XCTAssertFalse(sel.toggleFolder(objectsSystemId, in: snap))
        XCTAssertTrue(sel.isEmpty)

        XCTAssertTrue(sel.toggleFolder(userFolderId, in: snap))
        XCTAssertEqual(sel.count, 1)
        XCTAssertTrue(sel.contains(folderId: userFolderId))

        sel.toggleItem(shirtId)
        XCTAssertEqual(sel.count, 2)
    }

    func testBulkSelectionCycleGuardAndDeduplicatedTargets() {
        let snap = makeSnapshot()
        var sel = InventoryBulkSelection()
        // Select both parent folder and a child folder + child item inside it.
        sel.toggleFolder(userFolderId, in: snap)
        sel.toggleFolder(childFolderId, in: snap)
        sel.toggleItem(shirtId)

        // Move targets must exclude Trash, Trash children, and userFolderId's subtree.
        let targets = Set(sel.eligibleMoveTargets(in: snap).map(\.id))
        XCTAssertFalse(targets.contains(userFolderId))
        XCTAssertFalse(targets.contains(childFolderId))
        XCTAssertFalse(targets.contains(unloadedFolderId))
        XCTAssertFalse(targets.contains(trashId))
        XCTAssertFalse(targets.contains(trashedFolderId))
        XCTAssertTrue(targets.contains(rootId))
        XCTAssertTrue(targets.contains(objectsSystemId))

        // Resolved targets should collapse redundant descendants under userFolderId.
        let resolved = sel.resolvedTargets(in: snap)
        XCTAssertEqual(resolved.count, 1)
        XCTAssertEqual(resolved.first?.id, userFolderId)
        XCTAssertTrue(sel.canMoveToTrash(in: snap))
        XCTAssertTrue(sel.canDeletePermanently(in: snap))
    }

    func testBulkSelectionTrashedItemsCannotMoveToTrashAgain() {
        let snap = makeSnapshot()
        var sel = InventoryBulkSelection()
        sel.toggleItem(trashedItemId)

        XCTAssertFalse(sel.canMoveToTrash(in: snap))
        XCTAssertTrue(sel.canDeletePermanently(in: snap))
    }

    func testBulkSelectionPruneDropsMissingOrProtectedEntries() {
        let snap = makeSnapshot()
        var sel = InventoryBulkSelection(
            selectedFolderIds: [rootId, userFolderId, UUID()],
            selectedItemIds: [shirtId, UUID()]
        )
        sel.prune(against: snap)
        XCTAssertEqual(sel.selectedFolderIds, [userFolderId])
        XCTAssertEqual(sel.selectedItemIds, [shirtId])
    }

    // MARK: - Deep search unloaded folder discovery

    func testDeepSearchFindsUnloadedFoldersInDeterministicOrder() {
        let snap = makeSnapshot()
        let unloaded = InventoryDeepSearchLogic.unloadedFolderIds(in: snap)
        // rootId, userFolderId, trashId are loaded; the remaining 5 folders are unloaded.
        XCTAssertEqual(Set(unloaded), [lostAndFoundId, objectsSystemId, childFolderId, trashedFolderId, unloadedFolderId])
        // Shallow children of root appear before deeper children of userFolderId / trashId.
        let lostIdx = unloaded.firstIndex(of: lostAndFoundId)!
        let childIdx = unloaded.firstIndex(of: childFolderId)!
        XCTAssertLessThan(lostIdx, childIdx)

        // Excluding already-attempted folders drops them from the next batch.
        let remaining = InventoryDeepSearchLogic.unloadedFolderIds(in: snap, excluding: [lostAndFoundId, objectsSystemId])
        XCTAssertEqual(Set(remaining), [childFolderId, trashedFolderId, unloadedFolderId])
        XCTAssertGreaterThan(InventoryDeepSearchLogic.maxConcurrentFetches, 0)
    }
}
