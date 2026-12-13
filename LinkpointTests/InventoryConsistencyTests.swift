import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Mirror cycle 179 — Android PR #22 ("Fix inventory
/// consistency and mutations", merge e70ddb41, v2.0.0.96):
/// the inventory consistency / mutation rules at the iOS
/// shell edge.
///
/// The trunk tests mirrored here:
/// - `refreshingFolderRemovesStaleSubtreesAndTheirCachedContents`
///   (InventoryMutationsSessionTest): a refresh drops the
///   locally-known subtree the server reply omits, with its
///   cached items and `loaded` entries.
/// - `createFolderRejectsResponsesWithoutANewFolderId`
///   (AisClientTest): a created id that is blank or equals the
///   parent is rejected.
/// - `invalidUdpInventoryIdsFailInsteadOfSilentlySkippingThePacket`:
///   ids are validated strictly, never skipped silently — the
///   shell's form is the snapshot builder dropping unparseable
///   UUIDs and `isValidCreatedFolderId` refusing the zero UUID.
///
/// The base halves (stale purge in `applyFetchReply`,
/// fail-loudly fetch parsing, createFolder `!= parentId`
/// check) are BF-179-1…BF-179-3; these tests pin the shell
/// side of the contract so the base landing and the shell
/// agree on the sets and the rule.
final class InventoryConsistencyTests: XCTestCase {
    private let rootId = UUID(uuidString: "00000000-0000-4000-8000-000000000001")!
    private let userFolderId = UUID(uuidString: "00000000-0000-4000-8000-000000000002")!
    private let childFolderId = UUID(uuidString: "00000000-0000-4000-8000-000000000003")!
    private let siblingFolderId = UUID(uuidString: "00000000-0000-4000-8000-000000000004")!
    private let itemId = UUID(uuidString: "00000000-0000-4000-8000-000000000005")!

    /// root
    /// ├─ User (userFolderId)
    /// │  └─ Child (childFolderId, holds one cached notecard)
    /// └─ Sibling (siblingFolderId)
    private func makeSnapshot() -> InventorySnapshot {
        InventorySnapshot(
            rootId: rootId,
            folders: [
                rootId: InventoryFolderInfo(id: rootId, parentId: nil, name: "My Inventory", typeDefault: -1, version: 1),
                userFolderId: InventoryFolderInfo(id: userFolderId, parentId: rootId, name: "User", typeDefault: -1, version: 1),
                childFolderId: InventoryFolderInfo(id: childFolderId, parentId: userFolderId, name: "Child", typeDefault: -1, version: 1),
                siblingFolderId: InventoryFolderInfo(id: siblingFolderId, parentId: rootId, name: "Sibling", typeDefault: -1, version: 1),
            ],
            items: [childFolderId: [
                InventoryItemInfo(id: itemId, parentId: childFolderId, name: "Note", assetType: 7, description: "", assetId: nil),
            ]],
            loaded: [rootId, userFolderId, childFolderId, siblingFolderId]
        )
    }

    // MARK: - Stale-descendant purge set (trunk: refreshingFolderRemovesStaleSubtreesAndTheirCachedContents)

    func testStaleDescendantPurgeDropsHiddenSubtreeAndItsCachedContents() {
        let snapshot = makeSnapshot()
        // Refreshing root; the server reply carries only root and
        // Sibling — User and its Child subtree are gone.
        let stale = snapshot.staleDescendantIds(under: rootId, serverFolderIds: [rootId, siblingFolderId])
        XCTAssertEqual(stale, [userFolderId, childFolderId])
        // The cached contents live under the purged folders, so
        // the caller must drop them with the folders.
        XCTAssertNotNil(snapshot.items[childFolderId])
        XCTAssertTrue(snapshot.loaded.contains(userFolderId))
        XCTAssertTrue(snapshot.loaded.contains(childFolderId))
        // The surviving sibling is untouched.
        XCTAssertFalse(stale.contains(siblingFolderId))
        XCTAssertFalse(stale.contains(rootId))
    }

    func testStaleDescendantPurgeEmptyWhenNothingHidden() {
        let snapshot = makeSnapshot()
        let stale = snapshot.staleDescendantIds(
            under: rootId,
            serverFolderIds: [rootId, userFolderId, childFolderId, siblingFolderId]
        )
        XCTAssertTrue(stale.isEmpty)
    }

    func testStaleDescendantPurgeIsScopedToTheRefreshedParent() {
        let snapshot = makeSnapshot()
        // Refreshing User only; the reply carries User and Child.
        // Sibling is not a descendant of User, so it is never in
        // the set even though the reply omits it.
        let stale = snapshot.staleDescendantIds(under: userFolderId, serverFolderIds: [userFolderId, childFolderId])
        XCTAssertTrue(stale.isEmpty)
        // And a refresh of User that omits Child purges Child alone.
        let staleChild = snapshot.staleDescendantIds(under: userFolderId, serverFolderIds: [userFolderId])
        XCTAssertEqual(staleChild, [childFolderId])
    }

    // MARK: - Created-folder id validation (trunk: createFolderRejectsResponsesWithoutANewFolderId)

    func testCreatedFolderIdAcceptsARealNewId() {
        let fresh = UUID()
        XCTAssertTrue(InventorySnapshot.isValidCreatedFolderId(fresh, parentId: rootId))
    }

    func testCreatedFolderIdRejectsTheParentId() {
        XCTAssertFalse(InventorySnapshot.isValidCreatedFolderId(rootId, parentId: rootId))
    }

    func testCreatedFolderIdRejectsTheZeroUUID() {
        XCTAssertFalse(InventorySnapshot.isValidCreatedFolderId(InventorySnapshot.zeroUUID, parentId: rootId))
    }

    func testCreatedFolderIdRejectsNil() {
        XCTAssertFalse(InventorySnapshot.isValidCreatedFolderId(nil, parentId: rootId))
    }

    // MARK: - Indexed folder lookup, equality & cycle safety

    func testSnapshotEqualityIgnoresDerivedIndexAndCachesTrashFolderId() {
        let trashId = UUID(uuidString: "00000000-0000-4000-8000-000000000014")!
        let folders: [UUID: InventoryFolderInfo] = [
            rootId: InventoryFolderInfo(id: rootId, parentId: nil, name: "My Inventory", typeDefault: 8, version: 1),
            trashId: InventoryFolderInfo(id: trashId, parentId: rootId, name: "Trash", typeDefault: 14, version: 1),
            userFolderId: InventoryFolderInfo(id: userFolderId, parentId: rootId, name: "User", typeDefault: -1, version: 1),
            siblingFolderId: InventoryFolderInfo(id: siblingFolderId, parentId: rootId, name: "Sibling", typeDefault: -1, version: 1),
        ]
        let snapA = InventorySnapshot(rootId: rootId, folders: folders, items: [:], loaded: [rootId])
        let snapB = InventorySnapshot(rootId: rootId, folders: folders, items: [:], loaded: [rootId])
        XCTAssertEqual(snapA, snapB)
        XCTAssertEqual(snapA.trashFolderId(), trashId)

        let differentLoaded = InventorySnapshot(rootId: rootId, folders: folders, items: [:], loaded: [rootId, userFolderId])
        XCTAssertNotEqual(snapA, differentLoaded)

        let noTrash = makeSnapshot()
        XCTAssertNil(noTrash.trashFolderId())
    }

    func testChildrenOrderingAndSubtreeReachabilityWithCycles() {
        let tieA = UUID(uuidString: "00000000-0000-4000-8000-0000000000a1")!
        let tieB = UUID(uuidString: "00000000-0000-4000-8000-0000000000a2")!
        let alpha = UUID(uuidString: "00000000-0000-4000-8000-0000000000a3")!
        let cycleA = UUID(uuidString: "00000000-0000-4000-8000-0000000000c1")!
        let cycleB = UUID(uuidString: "00000000-0000-4000-8000-0000000000c2")!
        let selfCycle = UUID(uuidString: "00000000-0000-4000-8000-0000000000c3")!
        let unknown = UUID(uuidString: "00000000-0000-4000-8000-0000000000ff")!

        let snapshot = InventorySnapshot(
            rootId: rootId,
            folders: [
                rootId: InventoryFolderInfo(id: rootId, parentId: nil, name: "Root", typeDefault: 8, version: 1),
                tieB: InventoryFolderInfo(id: tieB, parentId: rootId, name: "beta", typeDefault: -1, version: 1),
                tieA: InventoryFolderInfo(id: tieA, parentId: rootId, name: "Beta", typeDefault: -1, version: 1),
                alpha: InventoryFolderInfo(id: alpha, parentId: rootId, name: "Alpha", typeDefault: -1, version: 1),
                cycleA: InventoryFolderInfo(id: cycleA, parentId: cycleB, name: "Cycle A", typeDefault: -1, version: 1),
                cycleB: InventoryFolderInfo(id: cycleB, parentId: cycleA, name: "Cycle B", typeDefault: -1, version: 1),
                selfCycle: InventoryFolderInfo(id: selfCycle, parentId: selfCycle, name: "Self", typeDefault: -1, version: 1),
            ],
            items: [:],
            loaded: [rootId]
        )

        // Direct children sorted case-insensitively with UUID string tie-break.
        XCTAssertEqual(snapshot.children(of: rootId).map(\.id), [alpha, tieA, tieB])

        // Reachability excludes disjoint cycles and handles unknown IDs cleanly.
        XCTAssertEqual(snapshot.subtreeFolderIds(rootId), [rootId, alpha, tieA, tieB])
        XCTAssertEqual(snapshot.subtreeFolderIds(unknown), [unknown])

        // Parent cycles terminate without infinite loops.
        XCTAssertEqual(snapshot.subtreeFolderIds(cycleA), [cycleA, cycleB])
        XCTAssertEqual(snapshot.subtreeFolderIds(selfCycle), [selfCycle])
    }

    // MARK: - Bottom-up filterVisibleEntries equivalence

    func testFilterVisibleEntriesMatchesReferenceAcrossAllTabsGlobalSearchAndOrphanItemFolders() {
        let texturesFolderId = UUID(uuidString: "00000000-0000-4000-8000-000000000101")!
        let nestedTextureFolderId = UUID(uuidString: "00000000-0000-4000-8000-000000000102")!
        let mixedFolderId = UUID(uuidString: "00000000-0000-4000-8000-000000000103")!
        let emptyFolderId = UUID(uuidString: "00000000-0000-4000-8000-000000000104")!
        let cycleAId = UUID(uuidString: "00000000-0000-4000-8000-000000000105")!
        let cycleBId = UUID(uuidString: "00000000-0000-4000-8000-000000000106")!
        let orphanItemsOnlyFolderId = UUID(uuidString: "00000000-0000-4000-8000-000000000107")!

        let texItem = InventoryItemInfo(id: UUID(uuidString: "00000000-0000-4000-8000-000000000201")!, parentId: nestedTextureFolderId, name: "Sky Texture", assetType: 0, description: "", assetId: nil)
        let matItem = InventoryItemInfo(id: UUID(uuidString: "00000000-0000-4000-8000-000000000202")!, parentId: mixedFolderId, name: "PBR Material", assetType: 57, description: "", assetId: nil)
        let objItem = InventoryItemInfo(id: UUID(uuidString: "00000000-0000-4000-8000-000000000203")!, parentId: mixedFolderId, name: "Crate Object", assetType: 6, description: "", assetId: nil)
        let meshItem = InventoryItemInfo(id: UUID(uuidString: "00000000-0000-4000-8000-000000000204")!, parentId: rootId, name: "Chair Mesh", assetType: 49, description: "", assetId: nil)
        let clothItem = InventoryItemInfo(id: UUID(uuidString: "00000000-0000-4000-8000-000000000205")!, parentId: mixedFolderId, name: "Jacket", assetType: 5, description: "", assetId: nil)
        let soundItem = InventoryItemInfo(id: UUID(uuidString: "00000000-0000-4000-8000-000000000206")!, parentId: mixedFolderId, name: "Chime", assetType: 1, description: "", assetId: nil)
        let scriptItem = InventoryItemInfo(id: UUID(uuidString: "00000000-0000-4000-8000-000000000207")!, parentId: cycleBId, name: "Door Script", assetType: 10, description: "", assetId: nil)
        let noteItem = InventoryItemInfo(id: UUID(uuidString: "00000000-0000-4000-8000-000000000208")!, parentId: orphanItemsOnlyFolderId, name: "Orphan Note", assetType: 7, description: "", assetId: nil)

        let favourites: Set<UUID> = [texItem.id, scriptItem.id]

        let snapshot = InventorySnapshot(
            rootId: rootId,
            folders: [
                rootId: InventoryFolderInfo(id: rootId, parentId: nil, name: "My Inventory", typeDefault: 8, version: 1),
                texturesFolderId: InventoryFolderInfo(id: texturesFolderId, parentId: rootId, name: "Textures Dir", typeDefault: -1, version: 1),
                nestedTextureFolderId: InventoryFolderInfo(id: nestedTextureFolderId, parentId: texturesFolderId, name: "Nested Dir", typeDefault: -1, version: 1),
                mixedFolderId: InventoryFolderInfo(id: mixedFolderId, parentId: rootId, name: "Mixed Dir", typeDefault: -1, version: 1),
                emptyFolderId: InventoryFolderInfo(id: emptyFolderId, parentId: rootId, name: "Empty Dir", typeDefault: -1, version: 1),
                cycleAId: InventoryFolderInfo(id: cycleAId, parentId: cycleBId, name: "Cycle A Dir", typeDefault: -1, version: 1),
                cycleBId: InventoryFolderInfo(id: cycleBId, parentId: cycleAId, name: "Cycle B Dir", typeDefault: -1, version: 1),
            ],
            items: [
                rootId: [meshItem],
                nestedTextureFolderId: [texItem],
                mixedFolderId: [matItem, objItem, clothItem, soundItem],
                cycleBId: [scriptItem],
                orphanItemsOnlyFolderId: [noteItem],
            ],
            loaded: [rootId, texturesFolderId, nestedTextureFolderId, mixedFolderId, emptyFolderId, cycleAId, cycleBId]
        )

        func referenceFilter(
            _ entries: InventoryVisibleEntries,
            tab: InventoryFilterTab
        ) -> InventoryVisibleEntries {
            if tab == .all { return entries }
            func keep(_ item: InventoryItemInfo) -> Bool {
                inventoryItemMatchesTab(item, tab: tab)
                    && (tab != .favourites || favourites.contains(item.id))
            }
            func subtreeHasKept(_ folderId: UUID) -> Bool {
                for desc in snapshot.subtreeFolderIds(folderId)
                    where (snapshot.items[desc] ?? []).contains(where: keep) {
                    return true
                }
                return false
            }
            return InventoryVisibleEntries(
                isGlobalSearch: entries.isGlobalSearch,
                folders: entries.folders.filter { subtreeHasKept($0.id) },
                items: entries.items.filter { keep($0) }
            )
        }

        let rootEntries = InventoryActionLogic.resolveVisibleEntries(state: snapshot, currentFolderId: rootId, query: "")
        let globalEntries = InventoryActionLogic.resolveVisibleEntries(state: snapshot, currentFolderId: rootId, query: "Dir")
        let orphanFolderInfo = InventoryFolderInfo(id: orphanItemsOnlyFolderId, parentId: nil, name: "Orphan", typeDefault: -1, version: 1)
        let entriesWithOrphan = InventoryVisibleEntries(
            isGlobalSearch: true,
            folders: globalEntries.folders + [orphanFolderInfo],
            items: [texItem, noteItem]
        )

        for tab in InventoryFilterTab.allCases {
            XCTAssertEqual(
                filterVisibleEntries(rootEntries, state: snapshot, tab: tab, favouriteIds: favourites),
                referenceFilter(rootEntries, tab: tab),
                "Root browse mismatch for tab \(tab.label)"
            )
            XCTAssertEqual(
                filterVisibleEntries(globalEntries, state: snapshot, tab: tab, favouriteIds: favourites),
                referenceFilter(globalEntries, tab: tab),
                "Global search mismatch for tab \(tab.label)"
            )
            XCTAssertEqual(
                filterVisibleEntries(entriesWithOrphan, state: snapshot, tab: tab, favouriteIds: favourites),
                referenceFilter(entriesWithOrphan, tab: tab),
                "Orphan-folder mismatch for tab \(tab.label)"
            )
        }

        // Explicitly confirm the orphan folder present only in state.items survives .other and is excluded from .textures.
        let otherFiltered = filterVisibleEntries(entriesWithOrphan, state: snapshot, tab: .other, favouriteIds: favourites)
        XCTAssertTrue(otherFiltered.folders.contains(where: { $0.id == orphanItemsOnlyFolderId }))
        let texturesFiltered = filterVisibleEntries(entriesWithOrphan, state: snapshot, tab: .textures, favouriteIds: favourites)
        XCTAssertFalse(texturesFiltered.folders.contains(where: { $0.id == orphanItemsOnlyFolderId }))
    }

    // MARK: - eligibleMoveTargets ordering & exclusions

    func testEligibleMoveTargetsOrderingExclusionsAndBreadcrumbFallback() {
        let trashId = UUID(uuidString: "00000000-0000-4000-8000-000000000301")!
        let trashedChildId = UUID(uuidString: "00000000-0000-4000-8000-000000000302")!
        let zebraId = UUID(uuidString: "00000000-0000-4000-8000-000000000303")!
        let alphaId = UUID(uuidString: "00000000-0000-4000-8000-000000000304")!
        let alphaChildId = UUID(uuidString: "00000000-0000-4000-8000-000000000305")!
        let betaId = UUID(uuidString: "00000000-0000-4000-8000-000000000306")!
        let unknownId = UUID(uuidString: "00000000-0000-4000-8000-0000000003ff")!

        let snapshot = InventorySnapshot(
            rootId: rootId,
            folders: [
                rootId: InventoryFolderInfo(id: rootId, parentId: nil, name: "My Inventory", typeDefault: 8, version: 1),
                trashId: InventoryFolderInfo(id: trashId, parentId: rootId, name: "Trash", typeDefault: 14, version: 1),
                trashedChildId: InventoryFolderInfo(id: trashedChildId, parentId: trashId, name: "Old", typeDefault: -1, version: 1),
                zebraId: InventoryFolderInfo(id: zebraId, parentId: rootId, name: "zebra", typeDefault: -1, version: 1),
                alphaId: InventoryFolderInfo(id: alphaId, parentId: rootId, name: "Alpha", typeDefault: -1, version: 1),
                alphaChildId: InventoryFolderInfo(id: alphaChildId, parentId: alphaId, name: "Sub", typeDefault: -1, version: 1),
                betaId: InventoryFolderInfo(id: betaId, parentId: rootId, name: "beta", typeDefault: -1, version: 1),
            ],
            items: [:],
            loaded: [rootId]
        )

        XCTAssertEqual(snapshot.folderBreadcrumb(unknownId), "—")

        // Moving an item: rootId first, then case-insensitive breadcrumb order, Trash subtree excluded.
        let itemTargets = snapshot.eligibleMoveTargets(movingFolderId: nil).map(\.id)
        XCTAssertEqual(itemTargets, [rootId, alphaId, alphaChildId, betaId, zebraId])

        // Moving Alpha: also excludes Alpha and Alpha/Sub.
        let folderTargets = snapshot.eligibleMoveTargets(movingFolderId: alphaId).map(\.id)
        XCTAssertEqual(folderTargets, [rootId, betaId, zebraId])
    }

    // MARK: - Large-inventory regression benchmark

    func testLargeInventorySubtreeFilterAndMoveTargetsPerformance() {
        func syntheticUUID(_ n: Int) -> UUID {
            let hex = String(format: "%012x", n)
            return UUID(uuidString: "00000000-0000-4000-8000-\(hex)")!
        }

        let benchRootId = syntheticUUID(1)
        let benchTrashId = syntheticUUID(2)
        var folders: [UUID: InventoryFolderInfo] = [
            benchRootId: InventoryFolderInfo(id: benchRootId, parentId: nil, name: "My Inventory", typeDefault: 8, version: 1),
            benchTrashId: InventoryFolderInfo(id: benchTrashId, parentId: benchRootId, name: "Trash", typeDefault: 14, version: 1),
        ]
        var items: [UUID: [InventoryItemInfo]] = [:]
        var loaded: Set<UUID> = [benchRootId, benchTrashId]
        var favourites: Set<UUID> = []

        var ids: [UUID] = [benchRootId]
        var nextId = 3
        for i in 0 ..< 200 {
            let id = syntheticUUID(nextId)
            nextId += 1
            folders[id] = InventoryFolderInfo(id: id, parentId: benchRootId, name: "Category \(i)", typeDefault: -1, version: 1)
            loaded.insert(id)
            ids.append(id)
        }
        var trashParent = benchTrashId
        for i in 0 ..< 40 {
            let id = syntheticUUID(nextId)
            nextId += 1
            folders[id] = InventoryFolderInfo(id: id, parentId: trashParent, name: "Trashed \(i)", typeDefault: -1, version: 1)
            loaded.insert(id)
            if i % 5 == 0 { trashParent = id }
        }
        var itemCounter = 1_000_000
        while folders.count < 2_000 {
            let parentId = ids[1 + ((nextId - 3) % (ids.count - 1))]
            let id = syntheticUUID(nextId)
            nextId += 1
            folders[id] = InventoryFolderInfo(id: id, parentId: parentId, name: "Folder \(nextId)", typeDefault: -1, version: 1)
            loaded.insert(id)
            ids.append(id)

            var folderItems: [InventoryItemInfo] = []
            for j in 0 ..< 2 {
                let idItem = syntheticUUID(itemCounter)
                itemCounter += 1
                let assetType = (itemCounter % 11 == 0) ? 0 : 7
                folderItems.append(InventoryItemInfo(
                    id: idItem,
                    parentId: id,
                    name: "Item \(itemCounter)_\(j)",
                    assetType: assetType,
                    description: "",
                    assetId: nil
                ))
                if itemCounter % 50 == 0 {
                    favourites.insert(idItem)
                }
            }
            items[id] = folderItems
        }

        let snapshot = InventorySnapshot(rootId: benchRootId, folders: folders, items: items, loaded: loaded)
        let rootEntries = InventoryActionLogic.resolveVisibleEntries(state: snapshot, currentFolderId: benchRootId, query: "")
        let movingId = ids[1]

        let subtreeStart = DispatchTime.now().uptimeNanoseconds
        let subtree = snapshot.subtreeFolderIds(benchRootId)
        let subtreeMs = Double(DispatchTime.now().uptimeNanoseconds - subtreeStart) / 1_000_000.0
        XCTAssertEqual(subtree.count, folders.count)

        let filterStart = DispatchTime.now().uptimeNanoseconds
        let filteredTextures = filterVisibleEntries(rootEntries, state: snapshot, tab: .textures, favouriteIds: favourites)
        let filteredFavs = filterVisibleEntries(rootEntries, state: snapshot, tab: .favourites, favouriteIds: favourites)
        let filterMs = Double(DispatchTime.now().uptimeNanoseconds - filterStart) / 1_000_000.0
        XCTAssertFalse(filteredTextures.folders.isEmpty)
        XCTAssertFalse(filteredFavs.folders.isEmpty)

        let moveStart = DispatchTime.now().uptimeNanoseconds
        let moveTargets = snapshot.eligibleMoveTargets(movingFolderId: movingId)
        let moveMs = Double(DispatchTime.now().uptimeNanoseconds - moveStart) / 1_000_000.0
        XCTAssertEqual(moveTargets.first?.id, benchRootId)
        XCTAssertFalse(moveTargets.contains(where: { $0.id == benchTrashId || $0.id == movingId }))

        // Linear-time guardrails (quadratic scans on 2,000 folders exceed 1,000 ms in Debug).
        XCTAssertLessThan(subtreeMs, 250.0, "subtreeFolderIds regressed: \(subtreeMs) ms")
        XCTAssertLessThan(filterMs, 250.0, "filterVisibleEntries regressed: \(filterMs) ms")
        XCTAssertLessThan(moveMs, 500.0, "eligibleMoveTargets regressed: \(moveMs) ms")
    }
}
