import Foundation
import XCTest
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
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

    func testWornItemGuardsBlockPermanentDeleteAndEmptyTrash() {
        let snap = makeSnapshot()
        let worn: Set<UUID> = [trashedItemId, shirtId]
        let trashedItem = snap.items[trashId]!.first { $0.id == trashedItemId }!
        // Unworn baseline unchanged; worn item cannot be deleted.
        XCTAssertTrue(
            InventoryActionLogic.capabilitiesFor(state: snap, target: .item(trashedItem))
                .canDeletePermanentlyWithConfirm
        )
        XCTAssertFalse(
            InventoryActionLogic.capabilitiesFor(
                state: snap, target: .item(trashedItem), activeWornItemIds: worn
            ).canDeletePermanentlyWithConfirm
        )
        // Trash holding a worn descendant cannot be emptied.
        XCTAssertTrue(snap.hasWornDescendant(trashId, activeWornItemIds: worn))
        XCTAssertFalse(snap.hasWornDescendant(trashId, activeWornItemIds: []))
        XCTAssertFalse(
            InventoryActionLogic.capabilitiesFor(
                state: snap, target: .folder(snap.folders[trashId]!),
                activeWornItemIds: worn
            ).canEmptyTrashWithConfirm
        )
        // Folder with a worn descendant: descendant check sees
        // it, move-to-Trash capability is not gated here
        // (session guard owns that path, as on Android).
        XCTAssertTrue(snap.hasWornDescendant(userFolderId, activeWornItemIds: worn))
        XCTAssertTrue(
            InventoryActionLogic.capabilitiesFor(
                state: snap, target: .folder(snap.folders[userFolderId]!),
                activeWornItemIds: worn
            ).canMoveToTrash
        )
        // Sibling subtree without worn items stays deletable.
        XCTAssertFalse(snap.hasWornDescendant(trashedFolderId, activeWornItemIds: worn))
        XCTAssertTrue(
            InventoryActionLogic.capabilitiesFor(
                state: snap, target: .folder(snap.folders[trashedFolderId]!),
                activeWornItemIds: worn
            ).canDeletePermanentlyWithConfirm
        )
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

    // MARK: - Unloaded-item move invalidation (mirror 1046)

    func testUnloadedMoveInvalidation1046() {
        typealias Policy = InventoryUnloadedMoveInvalidationPolicy
        // Unknown item into a loaded, non-active folder: invalidate
        // only, so the next open re-fetches with the moved item.
        XCTAssertEqual(
            Policy.decision(
                itemKnownLocally: false,
                destinationLoaded: true,
                destinationIsActive: false,
                inBulkOperation: false
            ),
            Policy.Decision(
                invalidateDestination: true,
                refreshActiveDestination: false,
                deferRefresh: false
            )
        )
        // Loaded and currently open: invalidate + refresh now.
        XCTAssertEqual(
            Policy.decision(
                itemKnownLocally: false,
                destinationLoaded: true,
                destinationIsActive: true,
                inBulkOperation: false
            ),
            Policy.Decision(
                invalidateDestination: true,
                refreshActiveDestination: true,
                deferRefresh: false
            )
        )
        // Known item splices locally; unloaded destination fetches
        // fresh on first open. Neither invalidates.
        XCTAssertEqual(
            Policy.decision(
                itemKnownLocally: true,
                destinationLoaded: true,
                destinationIsActive: true,
                inBulkOperation: true
            ),
            .none
        )
        XCTAssertEqual(
            Policy.decision(
                itemKnownLocally: false,
                destinationLoaded: false,
                destinationIsActive: true,
                inBulkOperation: true
            ),
            .none
        )
    }

    func testUnloadedMoveBulkDeferralCoalesces1046() {
        typealias Policy = InventoryUnloadedMoveInvalidationPolicy
        let bulkActive = Policy.decision(
            itemKnownLocally: false,
            destinationLoaded: true,
            destinationIsActive: true,
            inBulkOperation: true
        )
        XCTAssertTrue(bulkActive.deferRefresh)
        var deferred: Set<UUID> = []
        deferred = Policy.coalescedDeferredRefreshes(
            deferred, destinationFolderId: trashId, decision: bulkActive
        )
        deferred = Policy.coalescedDeferredRefreshes(
            deferred, destinationFolderId: trashId, decision: bulkActive
        )
        XCTAssertEqual(deferred, [trashId])
        // Non-deferred decisions never record a folder.
        deferred = Policy.coalescedDeferredRefreshes(
            deferred, destinationFolderId: userFolderId, decision: .none
        )
        XCTAssertEqual(deferred, [trashId])
    }

    func testUnloadedMoveRefreshGuard1046() {
        typealias Policy = InventoryUnloadedMoveInvalidationPolicy
        XCTAssertTrue(Policy.shouldRefreshActiveDestination(
            folderId: trashId, activeFolderId: trashId, loaded: [rootId]
        ))
        // Reloaded already, navigated away, or no active folder: moot.
        XCTAssertFalse(Policy.shouldRefreshActiveDestination(
            folderId: trashId, activeFolderId: trashId, loaded: [trashId]
        ))
        XCTAssertFalse(Policy.shouldRefreshActiveDestination(
            folderId: trashId, activeFolderId: userFolderId, loaded: []
        ))
        XCTAssertFalse(Policy.shouldRefreshActiveDestination(
            folderId: trashId, activeFolderId: nil, loaded: []
        ))
    }

    // MARK: - Deep search unloaded folder discovery

    func testDeepSearchFindsUnloadedFoldersInDeterministicOrder() {
        let snap = makeSnapshot()
        let unloaded = InventoryDeepSearchLogic.unloadedFolderIds(in: snap)
        // rootId, userFolderId, trashId are loaded; the remaining 5 folders are unloaded.
        XCTAssertEqual(Set(unloaded), [lostAndFoundId, objectsSystemId, childFolderId, trashedFolderId, unloadedFolderId])
        XCTAssertEqual(InventoryDeepSearchLogic.unloadedFolderCount(in: snap), unloaded.count)
        // Shallow children of root appear before deeper children of userFolderId / trashId.
        let lostIdx = unloaded.firstIndex(of: lostAndFoundId)!
        let childIdx = unloaded.firstIndex(of: childFolderId)!
        XCTAssertLessThan(lostIdx, childIdx)

        // Excluding already-attempted folders drops them from the next batch.
        let excluded: Set<UUID> = [lostAndFoundId, objectsSystemId]
        let remaining = InventoryDeepSearchLogic.unloadedFolderIds(in: snap, excluding: excluded)
        XCTAssertEqual(Set(remaining), [childFolderId, trashedFolderId, unloadedFolderId])
        XCTAssertEqual(InventoryDeepSearchLogic.unloadedFolderCount(in: snap, excluding: excluded), remaining.count)
        XCTAssertGreaterThan(InventoryDeepSearchLogic.maxConcurrentFetches, 0)
    }

    func testDeepSearchUnloadedFolderCountMatchesWithStaleLoadedAndExcludedIds() {
        let base = makeSnapshot()
        let staleLoadedId = UUID(uuidString: "90000000-0000-4000-8000-000000000001")!
        let staleExcludedId = UUID(uuidString: "90000000-0000-4000-8000-000000000002")!
        let snap = InventorySnapshot(
            rootId: base.rootId,
            folders: base.folders,
            items: base.items,
            loaded: base.loaded.union([staleLoadedId])
        )
        let excluded: Set<UUID> = [staleExcludedId, lostAndFoundId]

        let expected = InventoryDeepSearchLogic.unloadedFolderIds(in: snap, excluding: excluded)
        XCTAssertEqual(InventoryDeepSearchLogic.unloadedFolderCount(in: snap, excluding: excluded), expected.count)
        XCTAssertEqual(InventoryDeepSearchLogic.unloadedFolderCount(in: InventorySnapshot()), 0)
    }

    func testDeepSearchWideTreeOrphansAndParentCycles() {
        let root = UUID(uuidString: "30000000-0000-4000-8000-000000000001")!
        let childAlphaLower = UUID(uuidString: "30000000-0000-4000-8000-000000000002")!
        let childAlphaUpper = UUID(uuidString: "30000000-0000-4000-8000-000000000003")!
        let childBeta = UUID(uuidString: "30000000-0000-4000-8000-000000000004")!
        let childGamma = UUID(uuidString: "30000000-0000-4000-8000-000000000005")!
        let grandChild = UUID(uuidString: "30000000-0000-4000-8000-000000000006")!
        let orphanLoaded = UUID(uuidString: "30000000-0000-4000-8000-000000000007")!
        let orphanExcluded = UUID(uuidString: "30000000-0000-4000-8000-000000000008")!
        let orphanB = UUID(uuidString: "30000000-0000-4000-8000-000000000009")!
        let orphanA = UUID(uuidString: "30000000-0000-4000-8000-00000000000A")!
        let cycle1 = UUID(uuidString: "30000000-0000-4000-8000-00000000000B")!
        let cycle2 = UUID(uuidString: "30000000-0000-4000-8000-00000000000C")!
        let missingParent = UUID(uuidString: "30000000-0000-4000-8000-0000000000FF")!

        let snap = InventorySnapshot(
            rootId: root,
            folders: [
                root: InventoryFolderInfo(id: root, parentId: nil, name: "Root", typeDefault: 8, version: 1),
                childGamma: InventoryFolderInfo(id: childGamma, parentId: root, name: "gamma", typeDefault: -1, version: 1),
                childAlphaUpper: InventoryFolderInfo(id: childAlphaUpper, parentId: root, name: "Alpha", typeDefault: -1, version: 1),
                childAlphaLower: InventoryFolderInfo(id: childAlphaLower, parentId: root, name: "alpha", typeDefault: -1, version: 1),
                childBeta: InventoryFolderInfo(id: childBeta, parentId: root, name: "Beta", typeDefault: -1, version: 1),
                grandChild: InventoryFolderInfo(id: grandChild, parentId: childGamma, name: "Deep", typeDefault: -1, version: 1),
                orphanLoaded: InventoryFolderInfo(id: orphanLoaded, parentId: missingParent, name: "AAA Loaded Orphan", typeDefault: -1, version: 1),
                orphanExcluded: InventoryFolderInfo(id: orphanExcluded, parentId: missingParent, name: "AAB Excluded Orphan", typeDefault: -1, version: 1),
                orphanB: InventoryFolderInfo(id: orphanB, parentId: nil, name: "Orphan Zebra", typeDefault: -1, version: 1),
                orphanA: InventoryFolderInfo(id: orphanA, parentId: missingParent, name: "orphan apple", typeDefault: -1, version: 1),
                cycle1: InventoryFolderInfo(id: cycle1, parentId: cycle2, name: "Cycle One", typeDefault: -1, version: 1),
                cycle2: InventoryFolderInfo(id: cycle2, parentId: cycle1, name: "Cycle Two", typeDefault: -1, version: 1),
            ],
            items: [:],
            loaded: [root, orphanLoaded]
        )

        let excluded: Set<UUID> = [orphanExcluded]
        let unloaded = InventoryDeepSearchLogic.unloadedFolderIds(in: snap, excluding: excluded)

        // Expected order:
        // Level 1 BFS (sorted by lowercased name, then UUID): childAlphaLower (..02), childAlphaUpper (..03), childBeta, childGamma
        // Level 2 BFS: grandChild
        // Unreachable orphans + parent cycle (filtered before sort, sorted by lowercased name): cycle1, cycle2, orphanA, orphanB
        XCTAssertEqual(
            unloaded,
            [
                childAlphaLower,
                childAlphaUpper,
                childBeta,
                childGamma,
                grandChild,
                cycle1,
                cycle2,
                orphanA,
                orphanB,
            ]
        )
        XCTAssertEqual(
            InventoryDeepSearchLogic.unloadedFolderCount(in: snap, excluding: excluded),
            unloaded.count
        )
    }

    func testDeepSearchWaveBasedDrainingSkipsLoadedAndRefillsNewSubfolders() {
        var folders = makeSnapshot().folders
        var loaded: Set<UUID> = [rootId, userFolderId, trashId]
        let discoveredSubfolderId = UUID(uuidString: "40000000-0000-4000-8000-000000000001")!

        var snap = InventorySnapshot(rootId: rootId, folders: folders, items: [:], loaded: loaded)
        var wave = InventoryDeepSearchLogic.unloadedFolderIds(in: snap)
        var cursor = 0
        var attempted = Set<UUID>()
        var fetchedOrder: [UUID] = []

        // First wave batch takes up to maxConcurrentFetches (3) from initial wave.
        let batch1 = InventoryDeepSearchLogic.nextWaveBatch(
            from: wave,
            cursor: &cursor,
            in: snap,
            attempted: &attempted,
            limit: InventoryDeepSearchLogic.maxConcurrentFetches
        )
        XCTAssertEqual(batch1, Array(wave.prefix(3)))
        fetchedOrder.append(contentsOf: batch1)

        // Simulate fetching batch1, plus another folder becoming loaded out-of-band,
        // and a newly discovered subfolder appearing under lostAndFoundId.
        loaded.formUnion(batch1)
        let skippedOutOfBand = wave[3]
        loaded.insert(skippedOutOfBand)
        folders[discoveredSubfolderId] = InventoryFolderInfo(
            id: discoveredSubfolderId,
            parentId: lostAndFoundId,
            name: "Discovered Child",
            typeDefault: -1,
            version: 1
        )
        snap = InventorySnapshot(rootId: rootId, folders: folders, items: [:], loaded: loaded)

        // Second batch skips skippedOutOfBand without re-running BFS.
        let batch2 = InventoryDeepSearchLogic.nextWaveBatch(
            from: wave,
            cursor: &cursor,
            in: snap,
            attempted: &attempted,
            limit: InventoryDeepSearchLogic.maxConcurrentFetches
        )
        XCTAssertEqual(batch2, [wave[4]])
        XCTAssertFalse(batch2.contains(skippedOutOfBand))
        fetchedOrder.append(contentsOf: batch2)
        loaded.formUnion(batch2)
        snap = InventorySnapshot(rootId: rootId, folders: folders, items: [:], loaded: loaded)

        // Wave is now exhausted; draining returns empty and triggers a single refill.
        let exhausted = InventoryDeepSearchLogic.nextWaveBatch(
            from: wave,
            cursor: &cursor,
            in: snap,
            attempted: &attempted,
            limit: InventoryDeepSearchLogic.maxConcurrentFetches
        )
        XCTAssertTrue(exhausted.isEmpty)

        wave = InventoryDeepSearchLogic.unloadedFolderIds(in: snap, excluding: attempted)
        cursor = 0
        XCTAssertEqual(wave, [discoveredSubfolderId])

        let batch3 = InventoryDeepSearchLogic.nextWaveBatch(
            from: wave,
            cursor: &cursor,
            in: snap,
            attempted: &attempted,
            limit: InventoryDeepSearchLogic.maxConcurrentFetches
        )
        XCTAssertEqual(batch3, [discoveredSubfolderId])
        fetchedOrder.append(contentsOf: batch3)
        loaded.formUnion(batch3)
        snap = InventorySnapshot(rootId: rootId, folders: folders, items: [:], loaded: loaded)

        XCTAssertEqual(InventoryDeepSearchLogic.unloadedFolderCount(in: snap), 0)
        XCTAssertTrue(InventoryDeepSearchLogic.unloadedFolderIds(in: snap, excluding: attempted).isEmpty)
        XCTAssertEqual(fetchedOrder.count, 5)
    }

    func testDeepSearchBenchmarkTwoThousandFolders() {
        let folderCount = 2_000
        var ids: [UUID] = []
        ids.reserveCapacity(folderCount)
        for index in 0 ..< folderCount {
            let suffix = String(format: "%012x", index + 1)
            ids.append(UUID(uuidString: "50000000-0000-4000-8000-\(suffix)")!)
        }

        // Build a deterministic 2,000-folder wide tree (branching factor 10).
        let branching = 10
        var folders: [UUID: InventoryFolderInfo] = [:]
        folders.reserveCapacity(folderCount)
        folders[ids[0]] = InventoryFolderInfo(
            id: ids[0],
            parentId: nil,
            name: "My Inventory",
            typeDefault: 8,
            version: 1
        )
        for index in 1 ..< folderCount {
            let parentIndex = (index - 1) / branching
            let prefix = index.isMultiple(of: 2) ? "Folder" : "folder"
            folders[ids[index]] = InventoryFolderInfo(
                id: ids[index],
                parentId: ids[parentIndex],
                name: "\(prefix)_\((folderCount - index) % 97)_\(index)",
                typeDefault: -1,
                version: 1
            )
        }
        let snapshot = InventorySnapshot(
            rootId: ids[0],
            folders: folders,
            items: [:],
            loaded: [ids[0]]
        )

        // Baseline implementation mirroring the pre-optimization BFS (removeFirst + snapshot.children).
        func baselineUnloadedFolderIds(
            in snap: InventorySnapshot,
            excluding excluded: Set<UUID> = []
        ) -> [UUID] {
            var visited = Set<UUID>()
            var result: [UUID] = []
            if let rootId = snap.rootId, snap.folders[rootId] != nil {
                var queue: [UUID] = [rootId]
                visited.insert(rootId)
                while !queue.isEmpty {
                    let current = queue.removeFirst()
                    if !snap.loaded.contains(current) && !excluded.contains(current) {
                        result.append(current)
                    }
                    for child in snap.children(of: current) where visited.insert(child.id).inserted {
                        queue.append(child.id)
                    }
                }
            }
            let orphans = snap.folders.values
                .filter { !visited.contains($0.id) }
                .sorted { lhs, rhs in
                    let an = lhs.name.lowercased()
                    let bn = rhs.name.lowercased()
                    if an != bn { return an < bn }
                    return lhs.id.uuidString < rhs.id.uuidString
                }
            for folder in orphans where !snap.loaded.contains(folder.id) && !excluded.contains(folder.id) {
                result.append(folder.id)
            }
            return result
        }

        // Verify exact deterministic equivalence between baseline and optimized BFS.
        let baselineOrder = baselineUnloadedFolderIds(in: snapshot)
        let optimizedOrder = InventoryDeepSearchLogic.unloadedFolderIds(in: snapshot)
        XCTAssertEqual(optimizedOrder, baselineOrder)
        XCTAssertEqual(
            InventoryDeepSearchLogic.unloadedFolderCount(in: snapshot),
            baselineOrder.count
        )

        // Benchmark draining 40 batches of maxConcurrentFetches plus banner count checks:
        // baseline re-runs BFS on every batch and banner redraw; optimized drains wave cursor + O(F) count.
        let batchIterations = 40
        let maxConcurrent = InventoryDeepSearchLogic.maxConcurrentFetches

        let baselineStart = Date().timeIntervalSinceReferenceDate
        var baselineAttempted = Set<UUID>()
        var baselineDrained: [UUID] = []
        baselineDrained.reserveCapacity(batchIterations * maxConcurrent)
        for _ in 0 ..< batchIterations {
            _ = baselineUnloadedFolderIds(in: snapshot).count
            let pending = baselineUnloadedFolderIds(in: snapshot, excluding: baselineAttempted)
            let batch = Array(pending.prefix(maxConcurrent))
            for id in batch { baselineAttempted.insert(id) }
            baselineDrained.append(contentsOf: batch)
        }
        let baselineElapsed = Date().timeIntervalSinceReferenceDate - baselineStart

        let optimizedStart = Date().timeIntervalSinceReferenceDate
        var optimizedAttempted = Set<UUID>()
        var optimizedDrained: [UUID] = []
        optimizedDrained.reserveCapacity(batchIterations * maxConcurrent)
        let wave = InventoryDeepSearchLogic.unloadedFolderIds(in: snapshot)
        var cursor = 0
        for _ in 0 ..< batchIterations {
            _ = InventoryDeepSearchLogic.unloadedFolderCount(in: snapshot)
            let batch = InventoryDeepSearchLogic.nextWaveBatch(
                from: wave,
                cursor: &cursor,
                in: snapshot,
                attempted: &optimizedAttempted,
                limit: maxConcurrent
            )
            optimizedDrained.append(contentsOf: batch)
        }
        let optimizedElapsed = Date().timeIntervalSinceReferenceDate - optimizedStart

        XCTAssertEqual(optimizedDrained, baselineDrained)
        XCTAssertLessThan(
            optimizedElapsed,
            baselineElapsed,
            "Expected optimized deep search (\(String(format: "%.4f", optimizedElapsed))s) to be faster than baseline (\(String(format: "%.4f", baselineElapsed))s)"
        )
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

    // MARK: - Bounded concurrent bulk mutations

    private struct MockMutationError: LocalizedError, Sendable {
        let message: String
        var errorDescription: String? { message }
    }

    private actor ConcurrencyTracker {
        private(set) var current = 0
        private(set) var peak = 0
        private(set) var completedIds: [UUID] = []

        func begin() {
            current += 1
            if current > peak {
                peak = current
            }
        }

        func end(id: UUID) {
            current -= 1
            completedIds.append(id)
        }
    }

    private func makeMockTargets(count: Int) -> [InventoryTarget] {
        (0 ..< count).map { idx in
            let item = InventoryItemInfo(
                id: UUID(),
                parentId: userFolderId,
                name: String(format: "Item %02d", idx),
                assetType: InventoryActionLogic.assetObject,
                description: "",
                assetId: UUID()
            )
            return .item(item)
        }
    }

    func testBulkMutationEmptyTargetsReturnsImmediately() async {
        let tracker = ConcurrencyTracker()
        let failures = await InventoryBulkMutationLogic.run(targets: []) { target in
            await tracker.begin()
            await tracker.end(id: target.id)
            return nil
        }

        XCTAssertTrue(failures.isEmpty)
        let completed = await tracker.completedIds
        XCTAssertTrue(completed.isEmpty)
        XCTAssertNil(
            InventoryBulkMutationLogic.formatErrorSummary(
                actionLabel: "delete",
                totalCount: 0,
                failures: failures
            )
        )
    }

    func testBulkMutationBoundsPeakConcurrency() async {
        let targets = makeMockTargets(count: 16)
        let tracker = ConcurrencyTracker()

        let failures = await InventoryBulkMutationLogic.run(targets: targets) { target in
            await tracker.begin()
            try? await Task.sleep(for: .milliseconds(25))
            await tracker.end(id: target.id)
            return nil
        }

        let peak = await tracker.peak
        let completed = await tracker.completedIds
        XCTAssertTrue(failures.isEmpty)
        XCTAssertEqual(completed.count, targets.count)
        XCTAssertEqual(Set(completed), Set(targets.map(\.id)))
        XCTAssertGreaterThanOrEqual(peak, 2)
        XCTAssertLessThanOrEqual(peak, InventoryBulkMutationLogic.maxConcurrentMutations)
    }

    func testBulkMutationClampsNonPositiveMaxConcurrentToOne() async {
        let targets = makeMockTargets(count: 4)
        let tracker = ConcurrencyTracker()

        let failures = await InventoryBulkMutationLogic.run(
            targets: targets,
            maxConcurrent: 0
        ) { target in
            await tracker.begin()
            try? await Task.sleep(for: .milliseconds(10))
            await tracker.end(id: target.id)
            return nil
        }

        let peak = await tracker.peak
        let completed = await tracker.completedIds
        XCTAssertTrue(failures.isEmpty)
        XCTAssertEqual(completed.count, targets.count)
        XCTAssertEqual(peak, 1)
    }

    func testBulkMutationPartialFailuresDoNotShortCircuitAndPreserveOrder() async {
        let targets = makeMockTargets(count: 8)
        let failingIndices: [Int: UInt64] = [
            1: 60_000_000, // slower than later failures so completion order is reversed
            3: 40_000_000,
            5: 20_000_000,
            7: 5_000_000,
        ]
        let indexById = Dictionary(uniqueKeysWithValues: targets.enumerated().map { ($1.id, $0) })
        let tracker = ConcurrencyTracker()

        let failures = await InventoryBulkMutationLogic.run(targets: targets) { target in
            await tracker.begin()
            let idx = indexById[target.id] ?? -1
            if let delay = failingIndices[idx] {
                try? await Task.sleep(for: .nanoseconds(delay))
                await tracker.end(id: target.id)
                return MockMutationError(message: "err-\(idx)")
            }
            try? await Task.sleep(for: .milliseconds(10))
            await tracker.end(id: target.id)
            return nil
        }

        let completed = await tracker.completedIds
        XCTAssertEqual(completed.count, targets.count)
        XCTAssertEqual(failures.map(\.index), [1, 3, 5, 7])
        XCTAssertEqual(
            failures.map(\.targetName),
            ["Item 01", "Item 03", "Item 05", "Item 07"]
        )

        let summary = InventoryBulkMutationLogic.formatErrorSummary(
            actionLabel: "delete",
            totalCount: targets.count,
            failures: failures
        )
        XCTAssertEqual(
            summary,
            "Failed to delete 4/8: Item 01: err-1; Item 03: err-3; Item 05: err-5 (+1 more)"
        )

        // Formatting <= 3 failures omits the (+N more) suffix and sorts unsorted inputs.
        let smallSummary = InventoryBulkMutationLogic.formatErrorSummary(
            actionLabel: "move",
            totalCount: 5,
            failures: [failures[1], failures[0]]
        )
        XCTAssertEqual(
            smallSummary,
            "Failed to move 2/5: Item 01: err-1; Item 03: err-3"
        )
    }

    func testBulkMutationSynchronousCallbackResumesContinuationOnce() async {
        let targets = makeMockTargets(count: 6)
        let failures = await InventoryBulkMutationLogic.run(targets: targets) { _ in
            await withCheckedContinuation { continuation in
                Task { @MainActor in
                    let completion: (Error?) -> Void = { err in
                        continuation.resume(returning: err)
                    }
                    completion(MockMutationError(message: "no active session"))
                }
            }
        }

        XCTAssertEqual(failures.count, targets.count)
        XCTAssertEqual(failures.map(\.index), Array(0 ..< targets.count))
    }

    func testBulkMutation24TargetsRunConcurrentlyWithinCap() async {
        // 24 targets span several concurrency waves. Concurrency is proven by the
        // tracker peak, not elapsed wall clock: the previous elapsed < 0.7 * sequential
        // assert flaked under CI runner load (Appetize 49616497837, 0.68-0.70s vs 0.588s)
        // while the bounded-peak proof in testBulkMutationBoundsPeakConcurrency held.
        let targetCount = 24
        let perTargetDelayNs: UInt64 = 35_000_000
        let targets = makeMockTargets(count: targetCount)
        let tracker = ConcurrencyTracker()

        let failures = await InventoryBulkMutationLogic.run(targets: targets) { target in
            await tracker.begin()
            try? await Task.sleep(for: .nanoseconds(perTargetDelayNs))
            await tracker.end(id: target.id)
            return nil
        }

        let peak = await tracker.peak
        let completed = await tracker.completedIds
        XCTAssertTrue(failures.isEmpty)
        XCTAssertEqual(completed.count, targetCount)
        XCTAssertEqual(Set(completed), Set(targets.map(\.id)))
        XCTAssertGreaterThanOrEqual(peak, 2, "24-target bulk mutation must overlap, not run serially")
        XCTAssertLessThanOrEqual(peak, InventoryBulkMutationLogic.maxConcurrentMutations)
    }

    // MARK: - Clipboard, Paste as Link, and Trash Restore

    func testClipboardCapabilitiesAndVisibilityForCopyableNoCopyAndLinkItems() {
        let cofId = UUID(uuidString: "10000000-0000-4000-8000-000000000099")!
        let cofItemId = UUID(uuidString: "20000000-0000-4000-8000-000000000099")!
        let noCopyId = UUID(uuidString: "20000000-0000-4000-8000-000000000098")!
        let linkId = UUID(uuidString: "20000000-0000-4000-8000-000000000097")!
        let linkFolderId = UUID(uuidString: "20000000-0000-4000-8000-000000000096")!

        let copyableItem = InventoryItemInfo(
            id: notecardId,
            parentId: userFolderId,
            name: "Copyable Note",
            assetType: InventoryActionLogic.assetNotecard,
            description: "Desc",
            assetId: UUID(),
            invType: 7,
            ownerMask: InventoryPermissions.permCopy | InventoryPermissions.permModify
        )
        let noCopyItem = InventoryItemInfo(
            id: noCopyId,
            parentId: userFolderId,
            name: "No-Copy Hair",
            assetType: InventoryActionLogic.assetObject,
            description: "",
            assetId: UUID(),
            invType: 6,
            ownerMask: InventoryPermissions.permTransfer
        )
        let linkItem = InventoryItemInfo(
            id: linkId,
            parentId: userFolderId,
            name: "Hair Link",
            assetType: WearableResolutionPolicy.assetLink,
            description: "",
            assetId: noCopyId,
            invType: 6,
            ownerMask: InventoryPermissions.permAll
        )
        let folderLinkItem = InventoryItemInfo(
            id: linkFolderId,
            parentId: userFolderId,
            name: "Base Outfit Link",
            assetType: WearableResolutionPolicy.assetLinkFolder,
            description: "",
            assetId: userFolderId,
            invType: 8,
            ownerMask: InventoryPermissions.permAll
        )
        let cofItem = InventoryItemInfo(
            id: cofItemId,
            parentId: cofId,
            name: "Worn Shirt",
            assetType: InventoryActionLogic.assetClothing,
            description: "",
            assetId: UUID()
        )
        let trashedItem = InventoryItemInfo(
            id: trashedItemId,
            parentId: trashId,
            name: "Discarded",
            assetType: InventoryActionLogic.assetObject,
            description: "",
            assetId: UUID()
        )

        let snap = InventorySnapshot(
            rootId: rootId,
            folders: [
                rootId: InventoryFolderInfo(id: rootId, parentId: nil, name: "My Inventory", typeDefault: 8, version: 1),
                trashId: InventoryFolderInfo(id: trashId, parentId: rootId, name: "Trash", typeDefault: 14, version: 1),
                cofId: InventoryFolderInfo(id: cofId, parentId: rootId, name: "Current Outfit", typeDefault: AgentWearablesFoundationPolicy.ftCurrentOutfit, version: 1),
                objectsSystemId: InventoryFolderInfo(id: objectsSystemId, parentId: rootId, name: "Objects", typeDefault: 6, version: 1),
                userFolderId: InventoryFolderInfo(id: userFolderId, parentId: rootId, name: "My Outfit", typeDefault: -1, version: 1),
                trashedFolderId: InventoryFolderInfo(id: trashedFolderId, parentId: trashId, name: "Old Outfit", typeDefault: -1, version: 1),
            ],
            items: [
                userFolderId: [copyableItem, noCopyItem, linkItem, folderLinkItem],
                cofId: [cofItem],
                trashId: [trashedItem],
            ],
            loaded: [rootId, trashId, cofId, userFolderId]
        )

        // Copy capability: enabled for normal items, disabled in Trash and Current Outfit.
        XCTAssertTrue(InventoryActionLogic.capabilitiesFor(state: snap, target: .item(copyableItem)).canCopy)
        XCTAssertTrue(InventoryActionLogic.capabilitiesFor(state: snap, target: .item(noCopyItem)).canCopy)
        XCTAssertFalse(InventoryActionLogic.capabilitiesFor(state: snap, target: .item(trashedItem)).canCopy)
        XCTAssertFalse(InventoryActionLogic.capabilitiesFor(state: snap, target: .item(cofItem)).canCopy)

        // Copyable clipboard enables both Paste and Paste as Link on eligible user folder.
        let copyableClip = InventoryClipboardItem(item: copyableItem)
        let folderCopyableCaps = InventoryActionLogic.capabilitiesFor(
            state: snap,
            target: .folder(snap.folders[userFolderId]!),
            clipboard: copyableClip
        )
        XCTAssertTrue(folderCopyableCaps.canPaste)
        XCTAssertTrue(folderCopyableCaps.canPasteAsLink)
        XCTAssertFalse(folderCopyableCaps.canCopy)
        XCTAssertFalse(folderCopyableCaps.canRestoreFromTrash)

        let wiredVis = InventoryActionSheetVisibility.evaluate(
            target: .folder(snap.folders[userFolderId]!),
            capabilities: folderCopyableCaps,
            showsWearableAttachRow: false,
            supportsPurgeInventoryFolder: false,
            supportsNotecardEditing: false,
            supportsBoxUnpacking: false,
            supportsCopyInventoryItem: true,
            supportsCreateInventoryLink: true
        )
        XCTAssertTrue(wiredVis.showsPaste)
        XCTAssertTrue(wiredVis.showsPasteAsLink)
        XCTAssertFalse(wiredVis.showsCopy)
        XCTAssertFalse(wiredVis.showsRestoreFromTrash)

        let unwiredVis = InventoryActionSheetVisibility.evaluate(
            target: .folder(snap.folders[userFolderId]!),
            capabilities: folderCopyableCaps,
            showsWearableAttachRow: false,
            supportsPurgeInventoryFolder: false,
            supportsNotecardEditing: false,
            supportsBoxUnpacking: false,
            supportsCopyInventoryItem: false,
            supportsCreateInventoryLink: false
        )
        XCTAssertFalse(unwiredVis.showsPaste)
        XCTAssertFalse(unwiredVis.showsPasteAsLink)

        // No-copy clipboard disables Paste but enables Paste as Link.
        let noCopyClip = InventoryClipboardItem(item: noCopyItem)
        let folderNoCopyCaps = InventoryActionLogic.capabilitiesFor(
            state: snap,
            target: .folder(snap.folders[userFolderId]!),
            clipboard: noCopyClip
        )
        XCTAssertFalse(folderNoCopyCaps.canPaste)
        XCTAssertTrue(folderNoCopyCaps.canPasteAsLink)

        // AT_LINK clipboard disables Paste (isLink) but enables Paste as Link (unwraps to original).
        let linkClip = InventoryClipboardItem(item: linkItem)
        let folderLinkCaps = InventoryActionLogic.capabilitiesFor(
            state: snap,
            target: .folder(snap.folders[userFolderId]!),
            clipboard: linkClip
        )
        XCTAssertFalse(folderLinkCaps.canPaste)
        XCTAssertTrue(folderLinkCaps.canPasteAsLink)

        // AT_LINK_FOLDER disables both Paste and Paste as Link.
        let folderLinkClip = InventoryClipboardItem(item: folderLinkItem)
        let folderLinkFolderCaps = InventoryActionLogic.capabilitiesFor(
            state: snap,
            target: .folder(snap.folders[userFolderId]!),
            clipboard: folderLinkClip
        )
        XCTAssertFalse(folderLinkFolderCaps.canPaste)
        XCTAssertFalse(folderLinkFolderCaps.canPasteAsLink)

        // Trash root, trashed folder, and Current Outfit block Paste and Paste as Link.
        for blockedId in [trashId, trashedFolderId, cofId] {
            let blockedCaps = InventoryActionLogic.capabilitiesFor(
                state: snap,
                target: .folder(snap.folders[blockedId]!),
                clipboard: copyableClip
            )
            XCTAssertFalse(blockedCaps.canPaste)
            XCTAssertFalse(blockedCaps.canPasteAsLink)
        }

        // Restore from Trash: allowed on trashed item and non-root trashed user folder only.
        XCTAssertTrue(InventoryActionLogic.capabilitiesFor(state: snap, target: .item(trashedItem)).canRestoreFromTrash)
        XCTAssertTrue(InventoryActionLogic.capabilitiesFor(state: snap, target: .folder(snap.folders[trashedFolderId]!)).canRestoreFromTrash)
        XCTAssertFalse(InventoryActionLogic.capabilitiesFor(state: snap, target: .folder(snap.folders[trashId]!)).canRestoreFromTrash)
        XCTAssertFalse(InventoryActionLogic.capabilitiesFor(state: snap, target: .folder(snap.folders[rootId]!)).canRestoreFromTrash)
        XCTAssertFalse(InventoryActionLogic.capabilitiesFor(state: snap, target: .folder(snap.folders[objectsSystemId]!)).canRestoreFromTrash)
        XCTAssertFalse(InventoryActionLogic.capabilitiesFor(state: snap, target: .folder(snap.folders[userFolderId]!)).canRestoreFromTrash)
        XCTAssertFalse(InventoryActionLogic.capabilitiesFor(state: snap, target: .item(copyableItem)).canRestoreFromTrash)
    }

    func testCurrentFolderToolbarPasteGatesBlockTrashCofSearchAndRecent() {
        let cofId = UUID()
        let copyableItem = InventoryItemInfo(
            id: notecardId,
            parentId: userFolderId,
            name: "Script",
            assetType: InventoryActionLogic.assetScript,
            description: "",
            assetId: UUID(),
            ownerMask: InventoryPermissions.permCopy
        )
        let noCopyItem = InventoryItemInfo(
            id: objectId,
            parentId: userFolderId,
            name: "HUD",
            assetType: InventoryActionLogic.assetObject,
            description: "",
            assetId: UUID(),
            ownerMask: InventoryPermissions.permTransfer
        )
        let snap = InventorySnapshot(
            rootId: rootId,
            folders: [
                rootId: InventoryFolderInfo(id: rootId, parentId: nil, name: "My Inventory", typeDefault: 8, version: 1),
                trashId: InventoryFolderInfo(id: trashId, parentId: rootId, name: "Trash", typeDefault: 14, version: 1),
                cofId: InventoryFolderInfo(id: cofId, parentId: rootId, name: "Current Outfit", typeDefault: AgentWearablesFoundationPolicy.ftCurrentOutfit, version: 1),
                userFolderId: InventoryFolderInfo(id: userFolderId, parentId: rootId, name: "Projects", typeDefault: -1, version: 1),
                trashedFolderId: InventoryFolderInfo(id: trashedFolderId, parentId: trashId, name: "Old", typeDefault: -1, version: 1),
            ],
            items: [userFolderId: [copyableItem, noCopyItem]],
            loaded: [rootId, trashId, cofId, userFolderId]
        )

        let copyClip = InventoryClipboardItem(item: copyableItem)
        let noCopyClip = InventoryClipboardItem(item: noCopyItem)

        // Eligible user folder in normal view
        XCTAssertTrue(InventoryActionLogic.canPasteInCurrentFolder(
            state: snap, currentFolderId: userFolderId, isGlobalSearch: false, isRecentView: false, clipboard: copyClip
        ))
        XCTAssertTrue(InventoryActionLogic.canPasteAsLinkInCurrentFolder(
            state: snap, currentFolderId: userFolderId, isGlobalSearch: false, isRecentView: false, clipboard: copyClip
        ))
        XCTAssertFalse(InventoryActionLogic.canPasteInCurrentFolder(
            state: snap, currentFolderId: userFolderId, isGlobalSearch: false, isRecentView: false, clipboard: noCopyClip
        ))
        XCTAssertTrue(InventoryActionLogic.canPasteAsLinkInCurrentFolder(
            state: snap, currentFolderId: userFolderId, isGlobalSearch: false, isRecentView: false, clipboard: noCopyClip
        ))

        // Blocked in global search, Recent view, Trash, Trash subfolder, and Current Outfit
        XCTAssertFalse(InventoryActionLogic.canPasteInCurrentFolder(
            state: snap, currentFolderId: userFolderId, isGlobalSearch: true, isRecentView: false, clipboard: copyClip
        ))
        XCTAssertFalse(InventoryActionLogic.canPasteAsLinkInCurrentFolder(
            state: snap, currentFolderId: userFolderId, isGlobalSearch: true, isRecentView: false, clipboard: copyClip
        ))
        XCTAssertFalse(InventoryActionLogic.canPasteInCurrentFolder(
            state: snap, currentFolderId: userFolderId, isGlobalSearch: false, isRecentView: true, clipboard: copyClip
        ))
        XCTAssertFalse(InventoryActionLogic.canPasteAsLinkInCurrentFolder(
            state: snap, currentFolderId: userFolderId, isGlobalSearch: false, isRecentView: true, clipboard: copyClip
        ))
        for blockedId in [trashId, trashedFolderId, cofId] {
            XCTAssertFalse(InventoryActionLogic.canPasteInCurrentFolder(
                state: snap, currentFolderId: blockedId, isGlobalSearch: false, isRecentView: false, clipboard: copyClip
            ))
            XCTAssertFalse(InventoryActionLogic.canPasteAsLinkInCurrentFolder(
                state: snap, currentFolderId: blockedId, isGlobalSearch: false, isRecentView: false, clipboard: copyClip
            ))
        }
    }

    func testResolvePasteLinkTargetUnwrapsAtLinkChainsAndRejectsInvalidTargets() {
        let originalId = UUID()
        let link1Id = UUID()
        let link2Id = UUID()
        let unloadedTargetId = UUID()
        let unloadedLinkId = UUID()
        let nullLinkId = UUID()
        let cycleAId = UUID()
        let cycleBId = UUID()
        let folderLinkId = UUID()

        let original = InventoryItemInfo(
            id: originalId,
            parentId: userFolderId,
            name: "Mesh Hair",
            assetType: InventoryActionLogic.assetObject,
            description: "Hair desc",
            assetId: UUID(),
            invType: 6
        )
        let link1 = InventoryItemInfo(
            id: link1Id,
            parentId: userFolderId,
            name: "Hair Link 1",
            assetType: WearableResolutionPolicy.assetLink,
            description: "Link 1",
            assetId: originalId,
            invType: 0
        )
        let link2 = InventoryItemInfo(
            id: link2Id,
            parentId: userFolderId,
            name: "Hair Link 2",
            assetType: WearableResolutionPolicy.assetLink,
            description: "Link 2",
            assetId: link1Id,
            invType: 0
        )
        let unloadedLink = InventoryItemInfo(
            id: unloadedLinkId,
            parentId: userFolderId,
            name: "Unloaded Target Link",
            assetType: WearableResolutionPolicy.assetLink,
            description: "",
            assetId: unloadedTargetId,
            invType: 18
        )
        let nullLink = InventoryItemInfo(
            id: nullLinkId,
            parentId: userFolderId,
            name: "Broken Link",
            assetType: WearableResolutionPolicy.assetLink,
            description: "",
            assetId: InventoryStreaming.nullUuid,
            invType: 6
        )
        let cycleA = InventoryItemInfo(
            id: cycleAId,
            parentId: userFolderId,
            name: "Cycle A",
            assetType: WearableResolutionPolicy.assetLink,
            description: "",
            assetId: cycleBId,
            invType: 6
        )
        let cycleB = InventoryItemInfo(
            id: cycleBId,
            parentId: userFolderId,
            name: "Cycle B",
            assetType: WearableResolutionPolicy.assetLink,
            description: "",
            assetId: cycleAId,
            invType: 6
        )
        let folderLink = InventoryItemInfo(
            id: folderLinkId,
            parentId: userFolderId,
            name: "Folder Link",
            assetType: WearableResolutionPolicy.assetLinkFolder,
            description: "",
            assetId: userFolderId,
            invType: 8
        )

        let snap = InventorySnapshot(
            rootId: rootId,
            folders: [
                rootId: InventoryFolderInfo(id: rootId, parentId: nil, name: "My Inventory", typeDefault: 8, version: 1),
                userFolderId: InventoryFolderInfo(id: userFolderId, parentId: rootId, name: "Outfits", typeDefault: -1, version: 1),
            ],
            items: [userFolderId: [original, link1, link2, unloadedLink, nullLink, cycleA, cycleB, folderLink]],
            loaded: [rootId, userFolderId]
        )

        // Multi-hop AT_LINK chain unwraps to originalId and preserves original invType.
        let payloadFromChain = InventoryActionLogic.resolvePasteLinkTarget(
            state: snap,
            clipboard: InventoryClipboardItem(item: link2)
        )
        XCTAssertEqual(payloadFromChain?.targetId, originalId)
        XCTAssertEqual(payloadFromChain?.assetType, WearableResolutionPolicy.assetLink)
        XCTAssertEqual(payloadFromChain?.invType, 6)

        // Unloaded non-null target UUID is preserved.
        let payloadFromUnloaded = InventoryActionLogic.resolvePasteLinkTarget(
            state: snap,
            clipboard: InventoryClipboardItem(item: unloadedLink)
        )
        XCTAssertEqual(payloadFromUnloaded?.targetId, unloadedTargetId)
        XCTAssertEqual(payloadFromUnloaded?.invType, 18)

        // Null UUID, cycles, and AT_LINK_FOLDER are rejected.
        XCTAssertNil(InventoryActionLogic.resolvePasteLinkTarget(
            state: snap,
            clipboard: InventoryClipboardItem(item: nullLink)
        ))
        XCTAssertNil(InventoryActionLogic.resolvePasteLinkTarget(
            state: snap,
            clipboard: InventoryClipboardItem(item: cycleA)
        ))
        XCTAssertNil(InventoryActionLogic.resolvePasteLinkTarget(
            state: snap,
            clipboard: InventoryClipboardItem(item: folderLink)
        ))
        XCTAssertNil(InventoryActionLogic.resolvePasteLinkTarget(
            state: snap,
            clipboard: InventoryClipboardItem(
                itemId: InventoryStreaming.nullUuid,
                assetType: InventoryActionLogic.assetObject,
                invType: 6,
                name: "Null",
                description: "",
                canOwnerCopy: true
            )
        ))
    }

    func testResolveRestoreDestinationMapsEverySupportedAssetTypeAndFallsBackToRoot() {
        let systemTypes: [(assetType: Int, expectedFolderType: Int, name: String)] = [
            (InventoryActionLogic.assetTexture, 0, "Textures"),
            (InventoryActionLogic.assetSound, 1, "Sounds"),
            (InventoryActionLogic.assetCallingCard, 2, "Calling Cards"),
            (InventoryActionLogic.assetLandmark, 3, "Landmarks"),
            (InventoryActionLogic.assetClothing, 5, "Clothing"),
            (InventoryActionLogic.assetObject, 6, "Objects"),
            (InventoryActionLogic.assetNotecard, 7, "Notecards"),
            (InventoryActionLogic.assetScript, 10, "Scripts"),
            (InventoryActionLogic.assetBodyPart, 13, "Body Parts"),
            (InventoryActionLogic.assetAnimation, 20, "Animations"),
            (InventoryActionLogic.assetGesture, 21, "Gestures"),
            (InventoryActionLogic.assetMesh, 6, "Objects"),
            (InventoryActionLogic.assetSettings, 56, "Settings"),
            (InventoryActionLogic.assetMaterial, 57, "Materials"),
        ]

        var folders: [UUID: InventoryFolderInfo] = [
            rootId: InventoryFolderInfo(id: rootId, parentId: nil, name: "My Inventory", typeDefault: 8, version: 1),
            trashId: InventoryFolderInfo(id: trashId, parentId: rootId, name: "Trash", typeDefault: 14, version: 1),
            trashedFolderId: InventoryFolderInfo(id: trashedFolderId, parentId: trashId, name: "Summer Outfit", typeDefault: -1, version: 1),
        ]
        var folderIdByType: [Int: UUID] = [:]
        for entry in systemTypes where folderIdByType[entry.expectedFolderType] == nil {
            let fid = UUID()
            folderIdByType[entry.expectedFolderType] = fid
            folders[fid] = InventoryFolderInfo(
                id: fid,
                parentId: rootId,
                name: entry.name,
                typeDefault: entry.expectedFolderType,
                version: 1
            )
        }

        let snap = InventorySnapshot(
            rootId: rootId,
            folders: folders,
            items: [:],
            loaded: Set(folders.keys)
        )

        for entry in systemTypes {
            XCTAssertEqual(
                InventoryActionLogic.defaultRestoreFolderType(forAssetType: entry.assetType),
                entry.expectedFolderType,
                "Unexpected default folder type for assetType \(entry.assetType)"
            )
            let trashed = InventoryItemInfo(
                id: UUID(),
                parentId: trashId,
                name: "Item \(entry.assetType)",
                assetType: entry.assetType,
                description: "",
                assetId: UUID()
            )
            let destination = InventoryActionLogic.resolveRestoreDestination(
                state: snap,
                target: .item(trashed)
            )
            XCTAssertEqual(
                destination?.folderId,
                folderIdByType[entry.expectedFolderType],
                "AssetType \(entry.assetType) should restore to \(entry.name)"
            )
            XCTAssertEqual(destination?.folderName, entry.name)
        }

        // Missing default system folder falls back to rootId.
        let minimalSnap = InventorySnapshot(
            rootId: rootId,
            folders: [
                rootId: InventoryFolderInfo(id: rootId, parentId: nil, name: "My Inventory", typeDefault: 8, version: 1),
                trashId: InventoryFolderInfo(id: trashId, parentId: rootId, name: "Trash", typeDefault: 14, version: 1),
                trashedFolderId: InventoryFolderInfo(id: trashedFolderId, parentId: trashId, name: "Summer Outfit", typeDefault: -1, version: 1),
            ],
            items: [:],
            loaded: [rootId, trashId]
        )
        let trashedNote = InventoryItemInfo(
            id: UUID(),
            parentId: trashId,
            name: "Lost Note",
            assetType: InventoryActionLogic.assetNotecard,
            description: "",
            assetId: UUID()
        )
        let fallbackDest = InventoryActionLogic.resolveRestoreDestination(
            state: minimalSnap,
            target: .item(trashedNote)
        )
        XCTAssertEqual(fallbackDest, InventoryRestoreDestination(folderId: rootId, folderName: "My Inventory"))

        // Trashed user folder restores to rootId; Trash root and protected folders return nil.
        let folderDest = InventoryActionLogic.resolveRestoreDestination(
            state: minimalSnap,
            target: .folder(minimalSnap.folders[trashedFolderId]!)
        )
        XCTAssertEqual(folderDest, InventoryRestoreDestination(folderId: rootId, folderName: "My Inventory"))
        XCTAssertNil(InventoryActionLogic.resolveRestoreDestination(
            state: minimalSnap,
            target: .folder(minimalSnap.folders[trashId]!)
        ))
        XCTAssertNil(InventoryActionLogic.resolveRestoreDestination(
            state: minimalSnap,
            target: .folder(minimalSnap.folders[rootId]!)
        ))

        // Before restore, wearing the trashed outfit folder triggers wearOutfitFolderRejection.
        XCTAssertNotNil(InventoryActionLogic.wearOutfitFolderRejection(state: minimalSnap, folderId: trashedFolderId))

        // After moving to the resolved restore destination (rootId), wearOutfitFolderRejection clears.
        let restoredSnap = InventorySnapshot(
            rootId: rootId,
            folders: [
                rootId: InventoryFolderInfo(id: rootId, parentId: nil, name: "My Inventory", typeDefault: 8, version: 1),
                trashId: InventoryFolderInfo(id: trashId, parentId: rootId, name: "Trash", typeDefault: 14, version: 1),
                trashedFolderId: InventoryFolderInfo(
                    id: trashedFolderId,
                    parentId: folderDest!.folderId,
                    name: "Summer Outfit",
                    typeDefault: -1,
                    version: 1
                ),
            ],
            items: [:],
            loaded: [rootId, trashId, trashedFolderId]
        )
        XCTAssertNil(InventoryActionLogic.wearOutfitFolderRejection(state: restoredSnap, folderId: trashedFolderId))
    }

    // MARK: - Multi-item clipboard (Android 18c1a841, cycle 755)

    private func multiClipboardFixture() -> (
        snap: InventorySnapshot, cofId: UUID, notecard: InventoryItemInfo,
        noCopy: InventoryItemInfo, link: InventoryItemInfo,
        folderLink: InventoryItemInfo, trashed: InventoryItemInfo,
        worn: InventoryItemInfo
    ) {
        let cofId = UUID(uuidString: "10000000-0000-4000-8000-000000000099")!
        let noCopyId = UUID(uuidString: "20000000-0000-4000-8000-000000000098")!
        let linkId = UUID(uuidString: "20000000-0000-4000-8000-000000000097")!
        let folderLinkId = UUID(uuidString: "20000000-0000-4000-8000-000000000096")!
        let wornId = UUID(uuidString: "20000000-0000-4000-8000-000000000095")!
        let notecard = InventoryItemInfo(
            id: notecardId, parentId: childFolderId, name: "Copyable Note",
            assetType: InventoryActionLogic.assetNotecard, description: "",
            assetId: UUID(), invType: 7,
            ownerMask: InventoryPermissions.permCopy | InventoryPermissions.permModify
        )
        let noCopy = InventoryItemInfo(
            id: noCopyId, parentId: childFolderId, name: "No-Copy Hair",
            assetType: InventoryActionLogic.assetObject, description: "",
            assetId: UUID(), invType: 6,
            ownerMask: InventoryPermissions.permTransfer
        )
        let link = InventoryItemInfo(
            id: linkId, parentId: userFolderId, name: "Note Link",
            assetType: WearableResolutionPolicy.assetLink, description: "",
            assetId: notecardId, invType: 7,
            ownerMask: InventoryPermissions.permAll
        )
        let folderLink = InventoryItemInfo(
            id: folderLinkId, parentId: userFolderId, name: "Folder Link",
            assetType: WearableResolutionPolicy.assetLinkFolder, description: "",
            assetId: userFolderId, invType: 8,
            ownerMask: InventoryPermissions.permAll
        )
        let trashed = InventoryItemInfo(
            id: trashedItemId, parentId: trashId, name: "Discarded",
            assetType: InventoryActionLogic.assetObject, description: "",
            assetId: UUID(), invType: 6,
            ownerMask: InventoryPermissions.permAll
        )
        let worn = InventoryItemInfo(
            id: wornId, parentId: cofId, name: "Worn Shirt",
            assetType: InventoryActionLogic.assetClothing, description: "",
            assetId: UUID(), invType: 5,
            ownerMask: InventoryPermissions.permAll
        )
        let snap = InventorySnapshot(
            rootId: rootId,
            folders: [
                rootId: InventoryFolderInfo(id: rootId, parentId: nil, name: "My Inventory", typeDefault: 8, version: 1),
                trashId: InventoryFolderInfo(id: trashId, parentId: rootId, name: "Trash", typeDefault: 14, version: 1),
                cofId: InventoryFolderInfo(id: cofId, parentId: rootId, name: "Current Outfit", typeDefault: AgentWearablesFoundationPolicy.ftCurrentOutfit, version: 1),
                userFolderId: InventoryFolderInfo(id: userFolderId, parentId: rootId, name: "My Stuff", typeDefault: -1, version: 1),
                childFolderId: InventoryFolderInfo(id: childFolderId, parentId: userFolderId, name: "Nested", typeDefault: -1, version: 1),
            ],
            items: [
                childFolderId: [notecard, noCopy],
                userFolderId: [link, folderLink],
                trashId: [trashed],
                cofId: [worn],
            ],
            loaded: [rootId, trashId, cofId, userFolderId, childFolderId]
        )
        return (snap, cofId, notecard, noCopy, link, folderLink, trashed, worn)
    }

    func testCaptureSelectionSkipsTrashAndCurrentOutfitAndDedupesInOrder() {
        let f = multiClipboardFixture()
        let captured = InventoryActionLogic.captureSelection(
            state: f.snap,
            items: [f.link, f.trashed, f.notecard, f.worn, f.notecard, f.noCopy]
        )
        XCTAssertEqual(captured.map { $0.itemId }, [f.link.id, f.notecard.id, f.noCopy.id])
        XCTAssertTrue(InventoryActionLogic.captureSelection(
            state: f.snap, items: [f.trashed, f.worn]
        ).isEmpty)
        XCTAssertTrue(InventoryActionLogic.captureSelection(
            state: f.snap, items: []
        ).isEmpty)
    }

    func testPasteCopyEntriesKeepOnlyOwnerCopyableNonLinks() {
        let f = multiClipboardFixture()
        let clipboard = InventoryActionLogic.captureSelection(
            state: f.snap, items: [f.notecard, f.noCopy, f.link]
        )
        XCTAssertTrue(InventoryActionLogic.canPasteAny(
            state: f.snap, folderId: userFolderId, clipboard: clipboard
        ))
        XCTAssertEqual(
            InventoryActionLogic.pasteCopyEntries(
                state: f.snap, folderId: userFolderId, clipboard: clipboard
            ).map { $0.itemId },
            [f.notecard.id]
        )
        XCTAssertFalse(InventoryActionLogic.canPasteAny(
            state: f.snap, folderId: trashId, clipboard: clipboard
        ))
        XCTAssertTrue(InventoryActionLogic.pasteCopyEntries(
            state: f.snap, folderId: f.cofId, clipboard: clipboard
        ).isEmpty)
        XCTAssertFalse(InventoryActionLogic.canPasteAny(
            state: f.snap, folderId: userFolderId,
            clipboard: [InventoryClipboardItem(item: f.noCopy)]
        ))
        XCTAssertFalse(InventoryActionLogic.canPasteAny(
            state: f.snap, folderId: userFolderId, clipboard: []
        ))
        XCTAssertFalse(InventoryActionLogic.canReceivePaste(
            state: f.snap, folderId: UUID()
        ))
    }

    func testPasteLinkPayloadsDedupeItemAndItsLinkAndSkipUnresolvable() {
        let f = multiClipboardFixture()
        let clipboard = [
            InventoryClipboardItem(item: f.notecard),
            InventoryClipboardItem(item: f.link),
            InventoryClipboardItem(item: f.folderLink),
            InventoryClipboardItem(item: f.noCopy),
        ]
        XCTAssertTrue(InventoryActionLogic.canPasteAsLinkAny(
            state: f.snap, folderId: userFolderId, clipboard: clipboard
        ))
        XCTAssertEqual(
            InventoryActionLogic.pasteLinkPayloads(
                state: f.snap, folderId: userFolderId, clipboard: clipboard
            ).map { $0.targetId },
            [f.notecard.id, f.noCopy.id]
        )
        XCTAssertTrue(InventoryActionLogic.pasteLinkPayloads(
            state: f.snap, folderId: trashId, clipboard: clipboard
        ).isEmpty)
        XCTAssertFalse(InventoryActionLogic.canPasteAsLinkAny(
            state: f.snap, folderId: userFolderId,
            clipboard: [InventoryClipboardItem(item: f.folderLink)]
        ))
    }

    func testPruneDropsOnlyDeletedEntriesAndKeepsSurvivors() {
        let f = multiClipboardFixture()
        let clipboard = InventoryActionLogic.captureSelection(
            state: f.snap, items: [f.notecard, f.noCopy, f.link]
        )
        XCTAssertEqual(
            InventoryActionLogic.pruneOnItemsDeleted(
                clipboard: clipboard, deletedItemIds: [f.notecard.id]
            ).map { $0.itemId },
            [f.noCopy.id, f.link.id]
        )
        XCTAssertEqual(
            InventoryActionLogic.pruneOnItemsDeleted(
                clipboard: clipboard, deletedItemIds: []
            ),
            clipboard
        )
        // notecard + noCopy live under childFolderId; the link in userFolderId.
        XCTAssertEqual(
            InventoryActionLogic.pruneOnFolderDeleted(
                state: f.snap, clipboard: clipboard, deletedFolderId: childFolderId
            ).map { $0.itemId },
            [f.link.id]
        )
        XCTAssertEqual(
            InventoryActionLogic.pruneOnFolderDeleted(
                state: f.snap, clipboard: clipboard, deletedFolderId: trashId
            ),
            clipboard
        )
    }

    func testMultiClipboardToolbarGatesUseAnyEntry() {
        let f = multiClipboardFixture()
        // No-copy first: single gate would block, multi gate opens
        // on the copyable second entry.
        let clipboard = InventoryActionLogic.captureSelection(
            state: f.snap, items: [f.noCopy, f.notecard]
        )
        XCTAssertTrue(InventoryActionLogic.canPasteInCurrentFolder(
            state: f.snap, currentFolderId: userFolderId,
            isGlobalSearch: false, isRecentView: false,
            clipboard: clipboard
        ))
        XCTAssertFalse(InventoryActionLogic.canPasteInCurrentFolder(
            state: f.snap, currentFolderId: userFolderId,
            isGlobalSearch: true, isRecentView: false,
            clipboard: clipboard
        ))
        XCTAssertFalse(InventoryActionLogic.canPasteInCurrentFolder(
            state: f.snap, currentFolderId: userFolderId,
            isGlobalSearch: false, isRecentView: true,
            clipboard: clipboard
        ))
        XCTAssertFalse(InventoryActionLogic.canPasteInCurrentFolder(
            state: f.snap, currentFolderId: trashId,
            isGlobalSearch: false, isRecentView: false,
            clipboard: clipboard
        ))
        XCTAssertFalse(InventoryActionLogic.canPasteInCurrentFolder(
            state: f.snap, currentFolderId: userFolderId,
            isGlobalSearch: false, isRecentView: false,
            clipboard: [InventoryClipboardItem(item: f.noCopy)]
        ))
        // Folder-link first: link gate opens on the resolvable
        // second entry, still blocked in Trash.
        let linkClipboard = [
            InventoryClipboardItem(item: f.folderLink),
            InventoryClipboardItem(item: f.notecard),
        ]
        XCTAssertTrue(InventoryActionLogic.canPasteAsLinkInCurrentFolder(
            state: f.snap, currentFolderId: userFolderId,
            isGlobalSearch: false, isRecentView: false,
            clipboard: linkClipboard
        ))
        XCTAssertFalse(InventoryActionLogic.canPasteAsLinkInCurrentFolder(
            state: f.snap, currentFolderId: trashId,
            isGlobalSearch: false, isRecentView: false,
            clipboard: linkClipboard
        ))
        XCTAssertFalse(InventoryActionLogic.canPasteAsLinkInCurrentFolder(
            state: f.snap, currentFolderId: userFolderId,
            isGlobalSearch: false, isRecentView: false,
            clipboard: [InventoryClipboardItem]()
        ))
    }

    // MARK: - Unified Create New menu capabilities, targeting, transport & errors

    func testCanCreateItemsBlocksTrashCurrentOutfitAndReadOnlyStates() {
        let cofId = UUID(uuidString: "10000000-0000-4000-8000-000000000099")!
        let cofChildId = UUID(uuidString: "10000000-0000-4000-8000-00000000009A")!
        var base = makeSnapshot()
        var folders = base.folders
        folders[cofId] = InventoryFolderInfo(
            id: cofId,
            parentId: rootId,
            name: "Current Outfit",
            typeDefault: 46,
            version: 1
        )
        folders[cofChildId] = InventoryFolderInfo(
            id: cofChildId,
            parentId: cofId,
            name: "COF Nested",
            typeDefault: -1,
            version: 1
        )
        base = InventorySnapshot(
            rootId: base.rootId,
            folders: folders,
            items: base.items,
            loaded: base.loaded
        )

        let userCaps = InventoryActionLogic.capabilitiesFor(
            state: base,
            target: .folder(folders[userFolderId]!)
        )
        XCTAssertTrue(userCaps.canCreateItems)

        let readOnlyCaps = InventoryActionLogic.capabilitiesFor(
            state: base,
            target: .folder(folders[userFolderId]!),
            isReadOnly: true
        )
        XCTAssertFalse(readOnlyCaps.canCreateItems)

        let trashCaps = InventoryActionLogic.capabilitiesFor(
            state: base,
            target: .folder(folders[trashId]!)
        )
        XCTAssertFalse(trashCaps.canCreateItems)

        let trashedFolderCaps = InventoryActionLogic.capabilitiesFor(
            state: base,
            target: .folder(folders[trashedFolderId]!)
        )
        XCTAssertFalse(trashedFolderCaps.canCreateItems)

        let cofCaps = InventoryActionLogic.capabilitiesFor(
            state: base,
            target: .folder(folders[cofId]!)
        )
        XCTAssertFalse(cofCaps.canCreateItems)

        let cofChildCaps = InventoryActionLogic.capabilitiesFor(
            state: base,
            target: .folder(folders[cofChildId]!)
        )
        XCTAssertFalse(cofChildCaps.canCreateItems)

        // Toolbar gate blocks Trash, COF, multi-select, global search, Recent, and read-only.
        XCTAssertTrue(InventoryActionLogic.canCreateInCurrentFolder(
            state: base,
            currentFolderId: userFolderId,
            isGlobalSearch: false,
            isRecentView: false,
            isMultiSelectMode: false,
            isReadOnly: false
        ))
        XCTAssertFalse(InventoryActionLogic.canCreateInCurrentFolder(
            state: base,
            currentFolderId: trashId,
            isGlobalSearch: false,
            isRecentView: false,
            isMultiSelectMode: false
        ))
        XCTAssertFalse(InventoryActionLogic.canCreateInCurrentFolder(
            state: base,
            currentFolderId: cofId,
            isGlobalSearch: false,
            isRecentView: false,
            isMultiSelectMode: false
        ))
        XCTAssertFalse(InventoryActionLogic.canCreateInCurrentFolder(
            state: base,
            currentFolderId: userFolderId,
            isGlobalSearch: false,
            isRecentView: false,
            isMultiSelectMode: true
        ))
        XCTAssertFalse(InventoryActionLogic.canCreateInCurrentFolder(
            state: base,
            currentFolderId: userFolderId,
            isGlobalSearch: true,
            isRecentView: false,
            isMultiSelectMode: false
        ))
        XCTAssertFalse(InventoryActionLogic.canCreateInCurrentFolder(
            state: base,
            currentFolderId: userFolderId,
            isGlobalSearch: false,
            isRecentView: true,
            isMultiSelectMode: false
        ))
        XCTAssertFalse(InventoryActionLogic.canCreateInCurrentFolder(
            state: base,
            currentFolderId: userFolderId,
            isGlobalSearch: false,
            isRecentView: false,
            isMultiSelectMode: false,
            isReadOnly: true
        ))

        // Action sheet visibility mirrors canCreateItems.
        let writableSheet = InventoryActionSheetVisibility.evaluate(
            target: .folder(folders[userFolderId]!),
            capabilities: userCaps,
            showsWearableAttachRow: false,
            supportsPurgeInventoryFolder: true,
            supportsNotecardEditing: true,
            supportsBoxUnpacking: true
        )
        XCTAssertTrue(writableSheet.showsCreateNew)

        let trashSheet = InventoryActionSheetVisibility.evaluate(
            target: .folder(folders[trashId]!),
            capabilities: trashCaps,
            showsWearableAttachRow: false,
            supportsPurgeInventoryFolder: true,
            supportsNotecardEditing: true,
            supportsBoxUnpacking: true
        )
        XCTAssertFalse(trashSheet.showsCreateNew)
    }

    func testCreateNewMenuHierarchyAndDefaultPayloadsAreValid() throws {
        XCTAssertEqual(InventoryCreateItemKind.clothingSlots.count, 13)
        XCTAssertEqual(InventoryCreateItemKind.bodyPartSlots.count, 4)
        XCTAssertEqual(InventoryCreateItemKind.settingKinds, [.sky, .water, .dayCycle])
        XCTAssertTrue(InventoryCreateItemKind.clothing(.shirt).usesUdpCreateInventoryItem)
        XCTAssertTrue(InventoryCreateItemKind.bodyPart(.shape).usesUdpCreateInventoryItem)
        XCTAssertFalse(InventoryCreateItemKind.script.usesUdpCreateInventoryItem)
        XCTAssertFalse(InventoryCreateItemKind.material.usesUdpCreateInventoryItem)
        XCTAssertTrue(InventoryCreateItemKind.script.opensEditorOnCreate)
        XCTAssertTrue(InventoryCreateItemKind.notecard.opensEditorOnCreate)
        XCTAssertTrue(InventoryCreateItemKind.gesture.opensEditorOnCreate)
        XCTAssertFalse(InventoryCreateItemKind.material.opensEditorOnCreate)

        let materialBytes = InventoryCreatePayloadBuilder.defaultMaterialGltfPayload(name: "Chrome")
        let inspectedMaterial = try AssetUploadLogic.inspectMaterial(bytes: materialBytes)
        XCTAssertEqual(inspectedMaterial.materialName, "Chrome")

        for kind in EepSettingsKind.allCases {
            let xmlBytes = InventoryCreatePayloadBuilder.defaultEepSettingsLlsdPayload(kind: kind)
            let xml = String(decoding: xmlBytes, as: UTF8.self)
            XCTAssertTrue(xml.contains("<llsd><map>"))
            switch kind {
            case .sky:
                XCTAssertTrue(xml.contains("<key>type</key><string>sky</string>"))
                XCTAssertTrue(xml.contains("<key>sunlight_color</key>"))
            case .water:
                XCTAssertTrue(xml.contains("<key>type</key><string>water</string>"))
                XCTAssertTrue(xml.contains("<key>water_fog_color</key>"))
            case .dayCycle:
                XCTAssertTrue(xml.contains("<key>type</key><string>daycycle</string>"))
                XCTAssertTrue(xml.contains("<key>tracks</key>"))
                XCTAssertTrue(xml.contains("<key>frames</key>"))
            }
        }

        let shirtParams = InventoryCreatePayloadBuilder.wearableCreateParameters(slot: .shirt)
        XCTAssertEqual(shirtParams?.assetType, WearableUdpPersistencePolicy.clothingAssetType)
        XCTAssertEqual(shirtParams?.invType, WearableUdpPersistencePolicy.wearableInvType)
        XCTAssertEqual(shirtParams?.wearableTypeCode, WearableResolutionPolicy.Slot.shirt.code)

        let shapeParams = InventoryCreatePayloadBuilder.wearableCreateParameters(slot: .shape)
        XCTAssertEqual(shapeParams?.assetType, WearableUdpPersistencePolicy.bodyPartAssetType)
        XCTAssertEqual(shapeParams?.invType, WearableUdpPersistencePolicy.wearableInvType)
        XCTAssertEqual(shapeParams?.wearableTypeCode, WearableResolutionPolicy.Slot.shape.code)
    }

    @MainActor
    func testCreateInventoryEntryRoutesScriptGestureMaterialAndSettingsToTargetFolder() async throws {
        let createdItemId = UUID(uuidString: "30000000-0000-4000-8000-000000000001")!
        let createdAssetId = UUID(uuidString: "30000000-0000-4000-8000-000000000002")!
        let transport = CreateNewMockCapabilityTransport { _, callIndex in
            if callIndex % 2 == 0 {
                return (Data("""
                <llsd><map>
                    <key>state</key><string>upload</string>
                    <key>uploader</key><string>https://sim.secondlife.com/cap/create-new-uploader</string>
                </map></llsd>
                """.utf8), 200)
            }
            return (Data("""
            <llsd><map>
                <key>state</key><string>complete</string>
                <key>new_asset</key><uuid>\(createdAssetId.uuidString.lowercased())</uuid>
                <key>new_inventory_item</key><uuid>\(createdItemId.uuidString.lowercased())</uuid>
            </map></llsd>
            """.utf8), 200)
        }

        let store = CommerceInventoryStore(uploadTransport: transport)
        store.bindSession(gridKey: "agni", name: "Creator Resident", agentId: UUID())
        store.applyCapabilities([
            "NewFileAgentInventory": "https://sim.secondlife.com/cap/new-file",
        ])
        store.applyInventorySnapshot(makeSnapshot())

        // Script creation targets childFolderId with lsltext/script and default LSL source.
        let scriptResult = try await store.createInventoryEntry(kind: .script, in: childFolderId)
        guard case .item(let createdScript) = scriptResult else {
            return XCTFail("Expected created script item")
        }
        XCTAssertEqual(createdScript.id, createdItemId)
        XCTAssertEqual(createdScript.parentId, childFolderId)
        XCTAssertEqual(createdScript.assetType, InventoryActionLogic.assetScript)
        let scriptQuoteXml = String(decoding: transport.requests[0].body, as: UTF8.self)
        XCTAssertTrue(scriptQuoteXml.contains("<key>asset_type</key><string>lsltext</string>"))
        XCTAssertTrue(scriptQuoteXml.contains("<key>inventory_type</key><string>script</string>"))
        XCTAssertTrue(scriptQuoteXml.contains(childFolderId.uuidString.lowercased()))
        XCTAssertEqual(
            String(decoding: transport.requests[1].body, as: UTF8.self),
            LSLEditorRules.defaultNewScriptSource
        )

        // Folder-aware gesture targets childFolderId instead of default Gestures folder.
        var capturedGestureFolder: UUID?
        store.onCreateGesture = { folderId, name, desc, _ in
            capturedGestureFolder = folderId
            return InventoryItemInfo(
                id: UUID(),
                parentId: folderId,
                name: name,
                assetType: InventoryActionLogic.assetGesture,
                description: desc,
                assetId: createdAssetId,
                invType: InventoryActionLogic.assetGesture
            )
        }
        _ = try await store.createInventoryEntry(kind: .gesture, in: childFolderId)
        XCTAssertEqual(capturedGestureFolder, childFolderId)

        // Material routes through uploadNewFileAgentInventory with asset_type=material.
        let materialResult = try await store.createInventoryEntry(kind: .material, in: userFolderId)
        guard case .item(let createdMaterial) = materialResult else {
            return XCTFail("Expected created material item")
        }
        XCTAssertEqual(createdMaterial.parentId, userFolderId)
        XCTAssertEqual(createdMaterial.assetType, InventoryActionLogic.assetMaterial)

        // EEP settings route through uploadNewFileAgentInventory with asset_type=settings.
        let skyResult = try await store.createInventoryEntry(kind: .settings(.sky), in: userFolderId)
        guard case .item(let createdSky) = skyResult else {
            return XCTFail("Expected created sky settings item")
        }
        XCTAssertEqual(createdSky.parentId, userFolderId)
        XCTAssertEqual(createdSky.assetType, InventoryActionLogic.assetSettings)
    }

    @MainActor
    func testCreateInventoryWearableUsesUdpPipelineAndNeverFabricatesUuidOnTimeout() async throws {
        let transport = CreateNewMockCapabilityTransport { _, _ in
            XCTFail("Wearable creation must never call NewFileAgentInventory")
            return (Data(), 500)
        }
        let store = CommerceInventoryStore(uploadTransport: transport)
        store.bindSession(gridKey: "agni", name: "Creator Resident", agentId: UUID())
        store.applyCapabilities([
            "NewFileAgentInventory": "https://sim.secondlife.com/cap/new-file",
        ])
        store.applyInventorySnapshot(makeSnapshot())

        let realShirtId = UUID(uuidString: "40000000-0000-4000-8000-000000000001")!
        var capturedFolder: UUID?
        var capturedParams: WearableUdpPersistencePolicy.CreateParameters?
        var capturedCallbackId: UInt32 = 0
        store.onCreateUdpWearable = { folderId, params, _, callbackId in
            capturedFolder = folderId
            capturedParams = params
            capturedCallbackId = callbackId
            return realShirtId
        }

        let result = try await store.createInventoryEntry(kind: .clothing(.jacket), in: childFolderId)
        guard case .item(let createdJacket) = result else {
            return XCTFail("Expected created clothing item")
        }
        XCTAssertEqual(createdJacket.id, realShirtId)
        XCTAssertEqual(createdJacket.parentId, childFolderId)
        XCTAssertEqual(capturedFolder, childFolderId)
        XCTAssertEqual(capturedParams?.assetType, WearableUdpPersistencePolicy.clothingAssetType)
        XCTAssertEqual(capturedParams?.invType, WearableUdpPersistencePolicy.wearableInvType)
        XCTAssertEqual(capturedParams?.wearableTypeCode, WearableResolutionPolicy.Slot.jacket.code)
        XCTAssertNotEqual(capturedCallbackId, 0)
        XCTAssertTrue(transport.requests.isEmpty)

        // Timeout (nil) or nullUUID must throw wearableCreationTimedOut and never insert a fake item.
        let countBeforeTimeout = (store.inventorySnapshot.items[childFolderId] ?? []).count
        store.onCreateUdpWearable = { _, _, _, _ in nil }
        do {
            _ = try await store.createInventoryEntry(kind: .bodyPart(.eyes), in: childFolderId)
            XCTFail("Expected wearableCreationTimedOut")
        } catch let error as InventoryBridgeError {
            XCTAssertEqual(error, .wearableCreationTimedOut)
        }
        XCTAssertEqual((store.inventorySnapshot.items[childFolderId] ?? []).count, countBeforeTimeout)
    }

    @MainActor
    func testCreateInventoryEntryErrorsWhenOfflineBlockedOrMissingCapability() async {
        let store = CommerceInventoryStore()
        store.applyInventorySnapshot(makeSnapshot())

        // Offline throws noSession.
        do {
            _ = try await store.createInventoryEntry(kind: .script, in: userFolderId)
            XCTFail("Expected noSession")
        } catch let error as InventoryBridgeError {
            XCTAssertEqual(error, .noSession)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        store.bindSession(gridKey: "agni", name: "Creator Resident", agentId: UUID())

        // Blocked folder (Trash) throws folderNotWritable.
        do {
            _ = try await store.createInventoryEntry(kind: .script, in: trashId)
            XCTFail("Expected folderNotWritable")
        } catch let error as InventoryBridgeError {
            XCTAssertEqual(error, .folderNotWritable)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        // Missing NewFileAgentInventory capability throws actionable errors.
        do {
            _ = try await store.createInventoryEntry(kind: .script, in: userFolderId)
            XCTFail("Expected scriptCreateUnavailable")
        } catch let error as InventoryBridgeError {
            XCTAssertEqual(error, .scriptCreateUnavailable)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        do {
            _ = try await store.createInventoryEntry(kind: .material, in: userFolderId)
            XCTFail("Expected materialCreateUnavailable")
        } catch let error as InventoryBridgeError {
            XCTAssertEqual(error, .materialCreateUnavailable)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        do {
            _ = try await store.createInventoryEntry(kind: .settings(.water), in: userFolderId)
            XCTFail("Expected settingsCreateUnavailable")
        } catch let error as InventoryBridgeError {
            XCTAssertEqual(error, .settingsCreateUnavailable)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        do {
            _ = try await store.createInventoryEntry(kind: .clothing(.shirt), in: userFolderId)
            XCTFail("Expected wearableCreateUnavailable")
        } catch let error as InventoryBridgeError {
            XCTAssertEqual(error, .wearableCreateUnavailable)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }
}

private final class CreateNewMockCapabilityTransport: CapabilityHTTPTransport, @unchecked Sendable {
    struct RecordedRequest {
        let method: String
        let url: String
        let body: Data
    }

    private let lock = NSLock()
    private var recorded: [RecordedRequest] = []
    private let handler: (URLRequest, Int) throws -> (Data, Int)

    init(handler: @escaping (URLRequest, Int) throws -> (Data, Int)) {
        self.handler = handler
    }

    var requests: [RecordedRequest] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        lock.lock()
        let callIndex = recorded.count
        recorded.append(
            RecordedRequest(
                method: request.httpMethod ?? "GET",
                url: request.url?.absoluteString ?? "",
                body: request.httpBody ?? Data()
            )
        )
        lock.unlock()
        let (data, statusCode) = try handler(request, callIndex)
        let response = HTTPURLResponse(
            url: request.url ?? URL(string: "https://sim.secondlife.com")!,
            statusCode: statusCode,
            httpVersion: nil,
            headerFields: nil
        )!
        return (data, response)
    }
}
