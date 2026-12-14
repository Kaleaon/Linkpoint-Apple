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

    // MARK: - Current Outfit / Trash guards (Android PR #609, cycle 579)

    private func makeCofSnapshot() -> InventorySnapshot {
        let cofId = UUID(uuidString: "10000000-0000-4000-8000-000000000046")!
        let cofSubId = UUID(uuidString: "10000000-0000-4000-8000-000000000146")!
        var folders = makeSnapshot().folders
        folders[cofId] = InventoryFolderInfo(
            id: cofId, parentId: rootId, name: "Current Outfit",
            typeDefault: 46, version: 1
        )
        folders[cofSubId] = InventoryFolderInfo(
            id: cofSubId, parentId: cofId, name: "Nested COF",
            typeDefault: -1, version: 1
        )
        var items = makeSnapshot().items
        items[cofId] = [InventoryItemInfo(
            id: UUID(uuidString: "20000000-0000-4000-8000-000000000091")!,
            parentId: cofId, name: "Red Shirt", assetType: 24,
            description: "", assetId: shirtId
        )]
        items[cofSubId] = [InventoryItemInfo(
            id: UUID(uuidString: "20000000-0000-4000-8000-000000000092")!,
            parentId: cofSubId, name: "Nested Jacket",
            assetType: InventoryActionLogic.assetClothing,
            description: "", assetId: UUID()
        )]
        items[userFolderId] = (items[userFolderId] ?? []) + [
            InventoryItemInfo(
                id: UUID(uuidString: "20000000-0000-4000-8000-000000000093")!,
                parentId: userFolderId, name: "Discarded Link",
                assetType: 24, description: "", assetId: trashedItemId
            ),
        ]
        return InventorySnapshot(
            rootId: rootId, folders: folders, items: items,
            loaded: [rootId, userFolderId, trashId, cofId, cofSubId]
        )
    }

    func testCurrentOutfitSubtreeHelpersAndMoveTargets() {
        let snap = makeCofSnapshot()
        let cofId = snap.currentOutfitFolderId()!
        let cofSubId = snap.children(of: cofId).first!.id
        XCTAssertTrue(snap.isCurrentOutfitFolder(cofId))
        XCTAssertTrue(snap.isCurrentOutfitFolder(cofSubId))
        XCTAssertFalse(snap.isCurrentOutfitFolder(userFolderId))
        XCTAssertTrue(snap.isItemInCurrentOutfit(snap.items[cofId]!.first!))
        XCTAssertTrue(snap.isItemInCurrentOutfit(snap.items[cofSubId]!.first!))
        XCTAssertFalse(snap.isItemInCurrentOutfit(
            snap.items[userFolderId]!.first { $0.id == shirtId }!
        ))
        let targets = Set(snap.eligibleMoveTargets().map(\.id))
        XCTAssertFalse(targets.contains(cofId))
        XCTAssertFalse(targets.contains(cofSubId))
        XCTAssertFalse(targets.contains(trashId))
        XCTAssertTrue(targets.contains(userFolderId))
    }

    func testCurrentOutfitCapabilitiesBlockRawMutationsKeepUse() {
        let snap = makeCofSnapshot()
        let cofId = snap.currentOutfitFolderId()!
        let cofSub = snap.children(of: cofId).first!
        for folder in [snap.folders[cofId]!, cofSub] {
            let caps = InventoryActionLogic.capabilitiesFor(
                state: snap, target: .folder(folder)
            )
            XCTAssertFalse(caps.canCreateSubfolder)
            XCTAssertFalse(caps.canRename)
            XCTAssertFalse(caps.canMove)
            XCTAssertFalse(caps.canMoveToTrash)
            XCTAssertFalse(caps.canDeletePermanentlyWithConfirm)
            XCTAssertTrue(InventoryActionLogic.isProtectedForBulkDelete(
                state: snap, folder: folder
            ))
        }
        let cofItem = snap.items[cofSub.id]!.first!
        let caps = InventoryActionLogic.capabilitiesFor(
            state: snap, target: .item(cofItem)
        )
        XCTAssertFalse(caps.canCreateSubfolder)
        XCTAssertFalse(caps.canRename)
        XCTAssertFalse(caps.canMove)
        XCTAssertFalse(caps.canMoveToTrash)
        XCTAssertFalse(caps.canDeletePermanentlyWithConfirm)
        // Take-off/detach use stays available for worn items.
        XCTAssertTrue(caps.canWearOrAttach)
        let share = InventorySharingPolicy.capabilities(
            state: snap, target: .item(cofItem)
        )
        XCTAssertFalse(share.canShare)
        XCTAssertTrue(share.canViewProperties)
    }

    func testTrashedAndResolvedTrashItemsLoseUseActions() {
        let snap = makeCofSnapshot()
        let trashed = snap.items[trashId]!.first!
        let caps = InventoryActionLogic.capabilitiesFor(
            state: snap, target: .item(trashed)
        )
        XCTAssertFalse(caps.canWearOrAttach)
        XCTAssertFalse(caps.canRezInWorld)
        XCTAssertFalse(caps.canMoveToTrash)
        // A link outside Trash whose target is trashed also
        // loses use actions (PR #609 resolvedInTrash).
        let link = snap.items[userFolderId]!.first {
            $0.name == "Discarded Link"
        }!
        let linkCaps = InventoryActionLogic.capabilitiesFor(
            state: snap, target: .item(link)
        )
        XCTAssertFalse(linkCaps.canWearOrAttach)
        XCTAssertFalse(linkCaps.canRezInWorld)
        // Normal item keeps use actions.
        let shirt = snap.items[userFolderId]!.first { $0.id == shirtId }!
        XCTAssertTrue(InventoryActionLogic.capabilitiesFor(
            state: snap, target: .item(shirt)
        ).canWearOrAttach)
    }

    func testGuardVerdictsWearSyncAndChromeGates() {
        let snap = makeCofSnapshot()
        let cofId = snap.currentOutfitFolderId()!
        let cofSubId = snap.children(of: cofId).first!.id
        XCTAssertNotNil(InventoryActionLogic.currentOutfitFolderGuardReason(
            state: snap, folderId: cofSubId
        ))
        XCTAssertNil(InventoryActionLogic.currentOutfitFolderGuardReason(
            state: snap, folderId: userFolderId
        ))
        XCTAssertNotNil(InventoryActionLogic.currentOutfitFolderGuardReason(
            state: snap, folderId: UUID()
        ))
        XCTAssertNotNil(InventoryActionLogic.createFolderGuardReason(
            state: snap, parentId: cofId
        ))
        XCTAssertEqual(
            InventoryActionLogic.wearOutfitFolderRejection(
                state: snap, folderId: cofId
            ),
            "Current Outfit cannot be worn as an outfit folder."
        )
        XCTAssertEqual(
            InventoryActionLogic.wearOutfitFolderRejection(
                state: snap, folderId: trashedFolderId
            ),
            "Restore this folder from Trash before wearing it as an outfit."
        )
        XCTAssertNil(InventoryActionLogic.wearOutfitFolderRejection(
            state: snap, folderId: userFolderId
        ))
        XCTAssertNil(InventoryActionLogic.effectiveBaseOutfitFolderId(
            state: snap, baseOutfitFolderId: cofId, cofId: cofId
        ))
        XCTAssertNil(InventoryActionLogic.effectiveBaseOutfitFolderId(
            state: snap, baseOutfitFolderId: cofSubId, cofId: cofId
        ))
        XCTAssertEqual(
            InventoryActionLogic.effectiveBaseOutfitFolderId(
                state: snap, baseOutfitFolderId: userFolderId, cofId: cofId
            ),
            userFolderId
        )
        XCTAssertFalse(InventoryActionLogic.canShowCreationControls(
            state: snap, currentFolderId: cofId,
            isGlobalSearch: false, isRecentView: false
        ))
        XCTAssertFalse(InventoryActionLogic.canShowCreationControls(
            state: snap, currentFolderId: trashId,
            isGlobalSearch: false, isRecentView: false
        ))
        XCTAssertTrue(InventoryActionLogic.canShowCreationControls(
            state: snap, currentFolderId: userFolderId,
            isGlobalSearch: false, isRecentView: false
        ))
        XCTAssertFalse(InventoryActionLogic.canShowOutfitBanner(
            state: snap, currentFolderId: cofSubId, wearableCount: 2
        ))
        XCTAssertTrue(InventoryActionLogic.canShowOutfitBanner(
            state: snap, currentFolderId: userFolderId, wearableCount: 2
        ))
        XCTAssertFalse(InventoryActionLogic.canShowOutfitBanner(
            state: snap, currentFolderId: userFolderId, wearableCount: 0
        ))
    }

    func testBulkSelectionExcludesCurrentOutfit() {
        let snap = makeCofSnapshot()
        let cofId = snap.currentOutfitFolderId()!
        let cofSubId = snap.children(of: cofId).first!.id
        let cofItemId = snap.items[cofSubId]!.first!.id
        var sel = InventoryBulkSelection()
        XCTAssertFalse(sel.canSelectFolder(cofSubId, in: snap))
        XCTAssertFalse(sel.toggleFolder(cofSubId, in: snap))
        sel.selectedFolderIds = [cofSubId, userFolderId]
        sel.selectedItemIds = [cofItemId, shirtId]
        sel.prune(against: snap)
        XCTAssertEqual(sel.selectedFolderIds, [userFolderId])
        XCTAssertEqual(sel.selectedItemIds, [shirtId])
        let only = InventoryBulkSelection(
            selectedFolderIds: [cofSubId], selectedItemIds: [cofItemId]
        )
        XCTAssertTrue(only.resolvedTargets(in: snap).isEmpty)
        XCTAssertFalse(only.canMoveToTrash(in: snap))
        XCTAssertFalse(only.canDeletePermanently(in: snap))
    }
}
