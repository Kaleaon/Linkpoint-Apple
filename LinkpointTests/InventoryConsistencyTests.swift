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

    // MARK: - Lazy wearable index & incremental bridge regression tests

    func testLazyWearablePolicyInventoryDefersAllocationAndMatchesFreshOutputs() {
        let folderA = UUID(uuidString: "00000000-0000-4000-8000-000000000401")!
        let folderB = UUID(uuidString: "00000000-0000-4000-8000-000000000402")!
        let cofId = UUID(uuidString: "00000000-0000-4000-8000-000000000403")!
        let myOutfitsId = UUID(uuidString: "00000000-0000-4000-8000-000000000404")!
        let shirtId = UUID(uuidString: "00000000-0000-4000-8000-000000000501")!
        let link1Id = UUID(uuidString: "00000000-0000-4000-8000-000000000502")!
        let link2Id = UUID(uuidString: "00000000-0000-4000-8000-000000000503")!
        let missingTargetId = UUID(uuidString: "00000000-0000-4000-8000-000000000504")!
        let danglingLinkId = UUID(uuidString: "00000000-0000-4000-8000-000000000505")!
        let duplicateId = UUID(uuidString: "00000000-0000-4000-8000-000000000506")!

        let shirt = InventoryItemInfo(
            id: shirtId,
            parentId: folderA,
            name: "Blue Shirt",
            assetType: 5,
            description: "",
            assetId: nil,
            invType: 18,
            flags: 4
        )
        let link1 = InventoryItemInfo(
            id: link1Id,
            parentId: folderB,
            name: "Shirt Link 1",
            assetType: 24,
            description: "",
            assetId: shirtId,
            invType: 18,
            flags: 4
        )
        let link2 = InventoryItemInfo(
            id: link2Id,
            parentId: cofId,
            name: "Shirt Link 2",
            assetType: 24,
            description: "",
            assetId: link1Id,
            invType: 18,
            flags: 4
        )
        let danglingLink = InventoryItemInfo(
            id: danglingLinkId,
            parentId: cofId,
            name: "Unloaded Tattoo Link",
            assetType: 24,
            description: "",
            assetId: missingTargetId,
            invType: 18,
            flags: 14
        )
        let dupFirst = InventoryItemInfo(
            id: duplicateId,
            parentId: folderA,
            name: "First Jacket",
            assetType: 5,
            description: "",
            assetId: nil,
            invType: 18,
            flags: 8
        )
        let dupSecond = InventoryItemInfo(
            id: duplicateId,
            parentId: folderB,
            name: "Second Pants",
            assetType: 5,
            description: "",
            assetId: nil,
            invType: 18,
            flags: 5
        )

        let snapshot = InventorySnapshot(
            rootId: rootId,
            folders: [
                rootId: InventoryFolderInfo(id: rootId, parentId: nil, name: "My Inventory", typeDefault: 8, version: 1),
                folderA: InventoryFolderInfo(id: folderA, parentId: rootId, name: "Folder A", typeDefault: -1, version: 1),
                folderB: InventoryFolderInfo(id: folderB, parentId: rootId, name: "Folder B", typeDefault: -1, version: 1),
                cofId: InventoryFolderInfo(id: cofId, parentId: rootId, name: "Current Outfit", typeDefault: AgentWearablesFoundationPolicy.ftCurrentOutfit, version: 1),
                myOutfitsId: InventoryFolderInfo(id: myOutfitsId, parentId: rootId, name: "My Outfits", typeDefault: AgentWearablesFoundationPolicy.ftMyOutfits, version: 1),
            ],
            items: [
                folderB: [link1, dupSecond],
                folderA: [shirt, dupFirst],
                cofId: [link2, danglingLink],
            ],
            loaded: [rootId, folderA, folderB, cofId, myOutfitsId]
        )

        // Constructing InventorySnapshot and invoking non-wearable helpers must
        // NOT materialize WearableResolutionPolicy.Inventory.
        XCTAssertFalse(snapshot.hasCachedWearablePolicyInventory)
        XCTAssertEqual(snapshot.findItem(id: shirtId), shirt)
        XCTAssertEqual(snapshot.currentOutfitFolderId(), cofId)
        XCTAssertEqual(snapshot.myOutfitsFolderId(), myOutfitsId)
        XCTAssertEqual(snapshot.resolveLinkedItem(shirt), shirt)
        XCTAssertFalse(snapshot.hasCachedWearablePolicyInventory)

        // First wearable query materializes the lazy index with deterministic
        // UUID-string folder ordering and first-match duplicate semantics.
        let policyInv = snapshot.toWearablePolicyInventory()
        XCTAssertTrue(snapshot.hasCachedWearablePolicyInventory)

        let expectedReference = WearableResolutionPolicy.Inventory(items: [
            shirt.toWearablePolicyItem(),
            dupFirst.toWearablePolicyItem(),
            link1.toWearablePolicyItem(),
            dupSecond.toWearablePolicyItem(),
            link2.toWearablePolicyItem(),
            danglingLink.toWearablePolicyItem(),
        ])
        XCTAssertEqual(policyInv, expectedReference)
        XCTAssertEqual(policyInv.findItem(duplicateId), dupFirst.toWearablePolicyItem())

        let worn = [WearableResolutionPolicy.Worn(slot: .shirt, itemId: shirtId)]
        XCTAssertEqual(snapshot.resolveLinkedItem(link2), shirt)
        XCTAssertEqual(snapshot.linkTargetId(link2), shirtId)
        XCTAssertEqual(snapshot.linkTargetId(danglingLink), missingTargetId)
        XCTAssertEqual(snapshot.effectiveAssetType(link2), 5)
        XCTAssertEqual(snapshot.effectiveAssetType(danglingLink), 5)
        XCTAssertEqual(snapshot.resolveWearableSlot(link2, worn: worn), .shirt)
        XCTAssertEqual(snapshot.resolveWearableSlot(danglingLink), .tattoo)
        XCTAssertEqual(snapshot.classifyOutfitItem(link2, worn: worn), .wearable(.shirt))
        XCTAssertEqual(snapshot.classifyOutfitItem(danglingLink), .wearable(.tattoo))
    }

    func testInventorySnapshotBridgeIncrementalEquivalenceAcrossMutationsAndResets() {
        let trashId = UUID(uuidString: "00000000-0000-4000-8000-000000000614")!
        let cofId = UUID(uuidString: "00000000-0000-4000-8000-000000000646")!
        let myOutfitsId = UUID(uuidString: "00000000-0000-4000-8000-000000000648")!
        let folderA = UUID(uuidString: "00000000-0000-4000-8000-000000000601")!
        let folderB = UUID(uuidString: "00000000-0000-4000-8000-000000000602")!
        let item1Id = UUID(uuidString: "00000000-0000-4000-8000-000000000701")!
        let item2Id = UUID(uuidString: "00000000-0000-4000-8000-000000000702")!

        let bridge = InventorySnapshotBridge(maxUuidCacheEntries: 3)

        // Verify bounded UUID parse cache and reset behavior.
        XCTAssertEqual(bridge.parseUUID(rootId.uuidString), rootId)
        XCTAssertEqual(bridge.parseUUID(rootId.uuidString), rootId)
        XCTAssertEqual(bridge.parseUUID(folderA.uuidString), folderA)
        XCTAssertEqual(bridge.parseUUID(folderB.uuidString), folderB)
        XCTAssertEqual(bridge.cachedUUIDCount, 3)
        // Beyond cap: still parses correctly without growing cache past cap.
        XCTAssertEqual(bridge.parseUUID(trashId.uuidString), trashId)
        XCTAssertEqual(bridge.cachedUUIDCount, 3)
        XCTAssertNil(bridge.parseUUID("not-a-uuid"))

        func assertMatchesFresh(
            rootId: UUID?,
            folders: [UUID: InventoryFolderInfo],
            items: [UUID: [InventoryItemInfo]],
            loaded: Set<UUID>,
            label: String
        ) {
            let incremental = bridge.apply(rootId: rootId, folders: folders, items: items, loaded: loaded)
            let fresh = InventorySnapshot(rootId: rootId, folders: folders, items: items, loaded: loaded)
            XCTAssertFalse(incremental.hasCachedWearablePolicyInventory, "\(label): lazy wearable index must remain unmaterialized")
            XCTAssertEqual(incremental, fresh, "\(label): snapshot equality mismatch")
            XCTAssertEqual(incremental.trashFolderId(), fresh.trashFolderId(), "\(label): trashFolderId mismatch")
            XCTAssertEqual(incremental.currentOutfitFolderId(), fresh.currentOutfitFolderId(), "\(label): currentOutfitFolderId mismatch")
            XCTAssertEqual(incremental.myOutfitsFolderId(), fresh.myOutfitsFolderId(), "\(label): myOutfitsFolderId mismatch")
            for fid in folders.keys {
                XCTAssertEqual(incremental.children(of: fid), fresh.children(of: fid), "\(label): children mismatch for \(fid)")
            }
            for list in items.values {
                for item in list {
                    XCTAssertEqual(incremental.findItem(id: item.id), fresh.findItem(id: item.id), "\(label): findItem mismatch for \(item.id)")
                }
            }
            XCTAssertEqual(incremental.toWearablePolicyInventory(), fresh.toWearablePolicyInventory(), "\(label): wearable policy inventory mismatch")
        }

        // Step 1: initial hydration
        var folders: [UUID: InventoryFolderInfo] = [
            rootId: InventoryFolderInfo(id: rootId, parentId: nil, name: "My Inventory", typeDefault: 8, version: 1),
            trashId: InventoryFolderInfo(id: trashId, parentId: rootId, name: "Trash", typeDefault: 14, version: 1),
            cofId: InventoryFolderInfo(id: cofId, parentId: rootId, name: "Current Outfit", typeDefault: AgentWearablesFoundationPolicy.ftCurrentOutfit, version: 1),
            myOutfitsId: InventoryFolderInfo(id: myOutfitsId, parentId: rootId, name: "My Outfits", typeDefault: AgentWearablesFoundationPolicy.ftMyOutfits, version: 1),
            folderA: InventoryFolderInfo(id: folderA, parentId: rootId, name: "Alpha", typeDefault: -1, version: 1),
        ]
        var items: [UUID: [InventoryItemInfo]] = [
            folderA: [
                InventoryItemInfo(id: item1Id, parentId: folderA, name: "Note 1", assetType: 7, description: "v1", assetId: nil),
            ],
        ]
        var loaded: Set<UUID> = [rootId, folderA]
        assertMatchesFresh(rootId: rootId, folders: folders, items: items, loaded: loaded, label: "initial")

        // Step 2: add folderB + item2
        folders[folderB] = InventoryFolderInfo(id: folderB, parentId: rootId, name: "Beta", typeDefault: -1, version: 1)
        items[folderB] = [
            InventoryItemInfo(id: item2Id, parentId: folderB, name: "Shirt", assetType: 5, description: "", assetId: nil, invType: 18, flags: 4),
        ]
        loaded.insert(folderB)
        assertMatchesFresh(rootId: rootId, folders: folders, items: items, loaded: loaded, label: "add folderB")

        // Step 3: rename folderA and move folderB under folderA
        folders[folderA] = InventoryFolderInfo(id: folderA, parentId: rootId, name: "Alpha Renamed", typeDefault: -1, version: 2)
        folders[folderB] = InventoryFolderInfo(id: folderB, parentId: folderA, name: "Beta", typeDefault: -1, version: 2)
        assertMatchesFresh(rootId: rootId, folders: folders, items: items, loaded: loaded, label: "rename and reparent")

        // Step 4: edit item1 and move item1 from folderA to folderB in a single emission
        items[folderA] = []
        items[folderB] = [
            InventoryItemInfo(id: item2Id, parentId: folderB, name: "Shirt", assetType: 5, description: "", assetId: nil, invType: 18, flags: 4),
            InventoryItemInfo(id: item1Id, parentId: folderB, name: "Note 1 Moved", assetType: 7, description: "v2", assetId: nil),
        ]
        assertMatchesFresh(rootId: rootId, folders: folders, items: items, loaded: loaded, label: "cross-folder item move")

        // Step 5: delete item2 and delete folderA + trashId
        items[folderB] = [
            InventoryItemInfo(id: item1Id, parentId: folderB, name: "Note 1 Moved", assetType: 7, description: "v2", assetId: nil),
        ]
        folders.removeValue(forKey: folderA)
        folders.removeValue(forKey: trashId)
        items.removeValue(forKey: folderA)
        folders[folderB] = InventoryFolderInfo(id: folderB, parentId: rootId, name: "Beta", typeDefault: -1, version: 3)
        assertMatchesFresh(rootId: rootId, folders: folders, items: items, loaded: loaded, label: "deletions")

        // Step 6: logout reset clears cache and allows clean reconnect hydration
        bridge.reset()
        XCTAssertEqual(bridge.cachedUUIDCount, 0)
        assertMatchesFresh(rootId: nil, folders: [:], items: [:], loaded: [], label: "post-reset empty")
        assertMatchesFresh(rootId: rootId, folders: folders, items: items, loaded: loaded, label: "reconnect hydration")
    }

    func testTargetedItemMutationsAndThumbnailOverlayMatchFreshSnapshot() {
        let base = makeSnapshot()
        let newItemId = UUID(uuidString: "00000000-0000-4000-8000-000000000801")!
        let thumbId = UUID(uuidString: "00000000-0000-4000-8000-000000000899")!

        // Upsert new item into userFolderId
        let created = InventoryItemInfo(id: newItemId, parentId: userFolderId, name: "Created", assetType: 7, description: "", assetId: nil)
        let afterInsert = base.upsertingItem(created)
        XCTAssertFalse(afterInsert.hasCachedWearablePolicyInventory)
        XCTAssertEqual(afterInsert.findItem(id: newItemId), created)

        // Move existing item from userFolderId to siblingFolderId via upsert
        let moved = InventoryItemInfo(id: newItemId, parentId: siblingFolderId, name: "Moved", assetType: 7, description: "desc", assetId: nil)
        let afterMove = afterInsert.upsertingItem(moved)
        XCTAssertEqual(afterMove.items[userFolderId] ?? [], [])
        XCTAssertEqual(afterMove.items[siblingFolderId], [moved])
        XCTAssertEqual(afterMove.findItem(id: newItemId), moved)

        // Removing missing IDs is a no-op
        let missingResult = afterMove.removingItems(ids: [UUID()])
        XCTAssertFalse(missingResult.changed)
        XCTAssertEqual(missingResult.snapshot, afterMove)

        // Removing existing IDs updates only affected folders and itemById
        let removedResult = afterMove.removingItems(ids: [newItemId, itemId])
        XCTAssertTrue(removedResult.changed)
        XCTAssertNil(removedResult.snapshot.findItem(id: newItemId))
        XCTAssertNil(removedResult.snapshot.findItem(id: itemId))
        XCTAssertEqual(removedResult.snapshot.items[siblingFolderId] ?? [], [])
        XCTAssertEqual(removedResult.snapshot.items[childFolderId] ?? [], [])

        // Thumbnail overlay updates folder, childrenByParent, item, and itemById incrementally
        let overlayResult = base.applyingThumbnailOverlay(
            folderOverlay: [userFolderId: thumbId],
            itemOverlay: [itemId: thumbId]
        )
        XCTAssertTrue(overlayResult.changed)
        XCTAssertFalse(overlayResult.snapshot.hasCachedWearablePolicyInventory)
        XCTAssertEqual(overlayResult.snapshot.folders[userFolderId]?.thumbnailId, thumbId)
        XCTAssertEqual(overlayResult.snapshot.children(of: rootId).first(where: { $0.id == userFolderId })?.thumbnailId, thumbId)
        XCTAssertEqual(overlayResult.snapshot.findItem(id: itemId)?.thumbnailId, thumbId)

        // Re-applying the same overlay is a no-op
        let repeatOverlay = overlayResult.snapshot.applyingThumbnailOverlay(
            folderOverlay: [userFolderId: thumbId],
            itemOverlay: [itemId: thumbId]
        )
        XCTAssertFalse(repeatOverlay.changed)
    }

    func testIncrementalBridgeHydrationAndIdleSelectionPruneBenchmark() {
        func syntheticUUID(_ n: Int) -> UUID {
            let hex = String(format: "%012x", n)
            return UUID(uuidString: "00000000-0000-4000-8000-\(hex)")!
        }

        let benchRootId = syntheticUUID(1)
        let benchTrashId = syntheticUUID(2)

        // Pre-build 200 sequential folder-load deltas growing to 2,000 folders and 10,000 items.
        var stepDeltas: [(folders: [InventoryFolderInfo], items: [(UUID, [InventoryItemInfo])])] = []
        stepDeltas.reserveCapacity(200)
        var folderIdCounter = 3
        var itemIdCounter = 1_000_000
        for step in 0 ..< 200 {
            let foldersToAdd = (step == 0) ? 8 : 10
            var newFolders: [InventoryFolderInfo] = []
            var newItems: [(UUID, [InventoryItemInfo])] = []
            for f in 0 ..< foldersToAdd {
                let fid = syntheticUUID(folderIdCounter)
                folderIdCounter += 1
                newFolders.append(InventoryFolderInfo(
                    id: fid,
                    parentId: benchRootId,
                    name: "Folder \(step)_\(f)",
                    typeDefault: -1,
                    version: 1
                ))
                let itemsCount = (step == 0 && f < 2) ? 10 : 5
                var list: [InventoryItemInfo] = []
                list.reserveCapacity(itemsCount)
                for j in 0 ..< itemsCount {
                    let iid = syntheticUUID(itemIdCounter)
                    itemIdCounter += 1
                    list.append(InventoryItemInfo(
                        id: iid,
                        parentId: fid,
                        name: "Item \(itemIdCounter)_\(j)",
                        assetType: 7,
                        description: "",
                        assetId: nil
                    ))
                }
                newItems.append((fid, list))
            }
            stepDeltas.append((folders: newFolders, items: newItems))
        }

        let initialFolders: [UUID: InventoryFolderInfo] = [
            benchRootId: InventoryFolderInfo(id: benchRootId, parentId: nil, name: "My Inventory", typeDefault: 8, version: 1),
            benchTrashId: InventoryFolderInfo(id: benchTrashId, parentId: benchRootId, name: "Trash", typeDefault: 14, version: 1),
        ]

        // 1. Baseline: full InventorySnapshot construction + eager wearable policy indexing
        //    (reproducing pre-fix eager double-indexing on every emission).
        var baselineFolders = initialFolders
        var baselineItems: [UUID: [InventoryItemInfo]] = [:]
        var baselineLoaded: Set<UUID> = [benchRootId, benchTrashId]
        var baselineSnapshot = InventorySnapshot()
        let baselineStart = DispatchTime.now().uptimeNanoseconds
        for delta in stepDeltas {
            for folder in delta.folders {
                baselineFolders[folder.id] = folder
                baselineLoaded.insert(folder.id)
            }
            for (fid, list) in delta.items {
                baselineItems[fid] = list
            }
            baselineSnapshot = InventorySnapshot(
                rootId: benchRootId,
                folders: baselineFolders,
                items: baselineItems,
                loaded: baselineLoaded
            )
            _ = baselineSnapshot.toWearablePolicyInventory()
        }
        let baselineMs = Double(DispatchTime.now().uptimeNanoseconds - baselineStart) / 1_000_000.0

        // 2. Post-fix: incremental InventorySnapshotBridge with lazy wearable index.
        let bridge = InventorySnapshotBridge()
        var incFolders = initialFolders
        var incItems: [UUID: [InventoryItemInfo]] = [:]
        var incLoaded: Set<UUID> = [benchRootId, benchTrashId]
        var incSnapshot = InventorySnapshot()
        let incStart = DispatchTime.now().uptimeNanoseconds
        for delta in stepDeltas {
            for folder in delta.folders {
                incFolders[folder.id] = folder
                incLoaded.insert(folder.id)
            }
            for (fid, list) in delta.items {
                incItems[fid] = list
            }
            incSnapshot = bridge.apply(
                rootId: benchRootId,
                folders: incFolders,
                items: incItems,
                loaded: incLoaded
            )
        }
        let incMs = Double(DispatchTime.now().uptimeNanoseconds - incStart) / 1_000_000.0

        let totalItems = incSnapshot.items.values.reduce(0) { $0 + $1.count }
        XCTAssertEqual(incSnapshot.folders.count, 2_000)
        XCTAssertEqual(totalItems, 10_000)
        XCTAssertEqual(incSnapshot, baselineSnapshot)
        XCTAssertFalse(incSnapshot.hasCachedWearablePolicyInventory)
        XCTAssertLessThan(
            incMs * 5.0,
            baselineMs,
            "Expected >= 5x speedup: incremental=\(incMs) ms vs baseline=\(baselineMs) ms"
        )

        // 3. 200 idle InventoryView selection-pruning checks with multi-select off.
        var idleState = InventoryMultiSelectState()
        let idlePruneStart = DispatchTime.now().uptimeNanoseconds
        for _ in 0 ..< 200 where !idleState.selectedIds.isEmpty {
            idleState = idleState.retainingValid(in: incSnapshot)
        }
        let idlePruneMs = Double(DispatchTime.now().uptimeNanoseconds - idlePruneStart) / 1_000_000.0
        XCTAssertLessThan(idlePruneMs, 1.0, "Idle selection pruning regressed: \(idlePruneMs) ms")
    }
}
