// Cycle-483 iOS tests — Android PR #194 (merge c47f9d33)
// parent-index + sort-once-per-batch vectors, mirroring
// InventoryLiveMergeTest's cases without its wall-clock
// assert. No Xcode here, Apple proof pending,
// UNVERIFIED-ON-APPLE.
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class InventoryParentBatchSortPolicyTests: XCTestCase {
    let folderA = UUID(uuidString: "aaaaaaaa-0000-0000-0000-000000000001")!
    let folderB = UUID(uuidString: "bbbbbbbb-0000-0000-0000-000000000002")!
    let folderC = UUID(uuidString: "cccccccc-0000-0000-0000-000000000003")!
    let null = InventoryStreaming.nullUuid

    func item(_ id: String, _ parent: UUID, _ name: String,
              crc: UInt32 = 1) -> InventoryItemInfo {
        InventoryItemInfo(
            id: UUID(uuidString: id)!, parentId: parent,
            name: name, assetType: 6, description: "",
            assetId: nil, invType: 6, crc32: crc
        )
    }

    func folder(_ id: UUID, _ name: String) -> InventoryFolderInfo {
        InventoryFolderInfo(id: id, parentId: nil, name: name,
                            typeDefault: -1, version: 1)
    }

    func names(_ state: InventoryParentBatchState,
               _ folder: UUID) -> [String] {
        (state.items[folder] ?? []).map(\.name)
    }

    func testCrossFolderMovesSortAndTouchedSource() {
        var state = InventoryParentBatchState(
            snapshot: InventorySnapshot()
        )
        let moved = "11111111-0000-0000-0000-00000000000a"
        let first = state.mergeLive(
            folders: [folder(folderA, "Folder A"),
                      folder(folderB, "Folder B"),
                      folder(folderC, "Folder C")],
            items: [
                item("11111111-0000-0000-0000-000000000001",
                     folderA, "zeta", crc: 101),
                item(moved, folderA, "middle", crc: 102),
                item("11111111-0000-0000-0000-000000000003",
                     folderA, "Alpha", crc: 103),
                item("11111111-0000-0000-0000-000000000004",
                     folderB, "delta", crc: 201),
                item("11111111-0000-0000-0000-000000000005",
                     folderB, "Beta", crc: 202),
            ]
        )
        XCTAssertNotNil(first)
        XCTAssertEqual(names(state, folderA),
                       ["Alpha", "middle", "zeta"])
        XCTAssertEqual(names(state, folderB), ["Beta", "delta"])
        // Two destination folders, one sort pass each.
        XCTAssertEqual(state.lastBatchSortedFolders,
                       [folderA, folderB])
        XCTAssertEqual(state.totalSortPasses, 2)
        XCTAssertTrue(state.indexIsConsistent)

        // Move A -> B with crc 0: computed, source touched
        // (Android omits the source from touchedFolders).
        let second = state.mergeLive(folders: [], items: [
            item(moved, folderB, "Charlie", crc: 0),
        ])
        XCTAssertEqual(names(state, folderA), ["Alpha", "zeta"])
        XCTAssertEqual(names(state, folderB),
                       ["Beta", "Charlie", "delta"])
        XCTAssertTrue(second!.event.folderIds.contains(folderA))
        XCTAssertTrue(second!.event.folderIds.contains(folderB))
        XCTAssertNotEqual(
            state.items[folderB]!.first {
                $0.id.uuidString.lowercased().hasSuffix("000a")
            }!.crc32, 0
        )
        XCTAssertEqual(state.parent(
            of: UUID(uuidString: moved)!
        ), folderB)

        // Second move B -> C proves the index tracked it.
        _ = state.mergeLive(folders: [], items: [
            item(moved, folderC, "Echo", crc: 303),
        ])
        XCTAssertEqual(names(state, folderB), ["Beta", "delta"])
        XCTAssertEqual(names(state, folderC), ["Echo"])
        XCTAssertTrue(state.indexIsConsistent)
    }

    func testDuplicateReplacementMultiHopAndNullSkip() {
        var state = InventoryParentBatchState(
            snapshot: InventorySnapshot()
        )
        let replace = "22222222-0000-0000-0000-00000000000a"
        let hop = "22222222-0000-0000-0000-00000000000b"
        _ = state.mergeLive(folders: [], items: [
            item(replace, folderA, "Original", crc: 1),
            item(hop, folderA, "Hopper", crc: 2),
            item("22222222-0000-0000-0000-000000000003",
                 folderA, "banana", crc: 3),
        ])
        _ = state.mergeLive(folders: [], items: [
            InventoryItemInfo(id: null, parentId: folderA,
                              name: "IgnoredNullId", assetType: 6,
                              description: "", assetId: nil),
            item("22222222-0000-0000-0000-000000000009",
                 null, "IgnoredNullParent"),
            item(replace, folderA, "Intermediate", crc: 10),
            item(replace, folderA, "Apricot", crc: 20),
            item(hop, folderB, "HopMid", crc: 30),
            item(hop, folderC, "HopEnd", crc: 40),
            item("22222222-0000-0000-0000-000000000004",
                 folderB, "zebra", crc: 50),
            item("22222222-0000-0000-0000-000000000005",
                 folderB, "Apple", crc: 51),
            item("22222222-0000-0000-0000-000000000006",
                 folderB, "cherry", crc: 52),
        ])
        XCTAssertEqual(names(state, folderA), ["Apricot", "banana"])
        XCTAssertEqual(state.items[folderA]!.first {
            $0.name == "Apricot"
        }!.crc32, 20)
        XCTAssertEqual(names(state, folderB),
                       ["Apple", "cherry", "zebra"])
        XCTAssertEqual(names(state, folderC), ["HopEnd"])
        XCTAssertTrue(state.indexIsConsistent)
        // A, B, C destinations sorted once each this batch.
        XCTAssertEqual(state.lastBatchSortedFolders,
                       [folderA, folderB, folderC])
    }

    func testEmptyBatchAndReplaceIdsAndStaleReport() {
        var state = InventoryParentBatchState(
            snapshot: InventorySnapshot()
        )
        XCTAssertNil(state.mergeLive(folders: [], items: []))
        let keep = "33333333-0000-0000-0000-000000000001"
        let drop = "33333333-0000-0000-0000-000000000002"
        _ = state.mergeLive(folders: [], items: [
            item(keep, folderA, "keep"),
            item(drop, folderA, "drop"),
        ])
        let unknown = UUID(
            uuidString: "33333333-0000-0000-0000-000000000099"
        )!
        let result = state.mergeLive(
            folders: [], items: [],
            replaceItemIds: [UUID(uuidString: drop)!, unknown]
        )
        XCTAssertEqual(names(state, folderA), ["keep"])
        XCTAssertEqual(result!.staleReplaceIds, [unknown])
        XCTAssertNil(state.parent(of: UUID(uuidString: drop)!))
        XCTAssertTrue(state.indexIsConsistent)
    }

    func testTieBreakDeterministicAndDuplicateCollapse() {
        let low = item("44444444-0000-0000-0000-000000000001",
                       folderA, "same")
        let high = item("44444444-0000-0000-0000-000000000002",
                        folderA, "Same")
        // Same item filed in two folders + equal-name pair:
        // first folder (uuidString order) wins, recorded.
        let snapshot = InventorySnapshot(items: [
            folderB: [low.withParent(folderB)],
            folderA: [high, low],
        ])
        var state = InventoryParentBatchState(snapshot: snapshot)
        XCTAssertEqual(state.duplicateItemIds, [low.id])
        XCTAssertEqual(state.parent(of: low.id), folderA)
        XCTAssertEqual(state.items[folderB] ?? [], [])
        _ = state.mergeLive(folders: [], items: [high])
        XCTAssertEqual((state.items[folderA] ?? []).map(\.id),
                       [low.id, high.id])
        XCTAssertTrue(state.indexIsConsistent)
    }

    func testFetchedDescendentsCofAndDeleteMaintenance() {
        var state = InventoryParentBatchState(
            snapshot: InventorySnapshot()
        )
        let one = "55555555-0000-0000-0000-000000000001"
        let two = "55555555-0000-0000-0000-000000000002"
        // Fetched path: batch-sorted once, null parent skip.
        let touched = state.applyFetchedItems([
            item(two, folderA, "zulu"),
            item(one, folderA, "Alpha"),
            item("55555555-0000-0000-0000-000000000009",
                 null, "ignored"),
        ])
        XCTAssertEqual(touched, [folderA])
        XCTAssertEqual(names(state, folderA), ["Alpha", "zulu"])
        XCTAssertEqual(state.totalSortPasses, 1)

        // Descendents replacement moves `one` to B wholesale.
        state.replaceFolderContents([
            folderA: [item(two, folderA, "zulu")],
            folderB: [item(one, folderA, "Alpha")],
        ])
        XCTAssertEqual(state.parent(of: UUID(uuidString: one)!),
                       folderB)
        XCTAssertEqual(state.items[folderB]!.first!.parentId,
                       folderB)
        XCTAssertTrue(state.indexIsConsistent)

        // COF add only missing; remove guarded by folder.
        let three = item("55555555-0000-0000-0000-000000000003",
                         folderB, "link")
        XCTAssertEqual(
            state.registerAdded(folderId: folderB,
                                newItems: [three, three]),
            [three.id]
        )
        state.unregisterRemoved(folderId: folderA,
                                itemIds: [three.id])
        XCTAssertEqual(state.parent(of: three.id), folderB)
        state.unregisterRemoved(folderId: folderB,
                                itemIds: [three.id])
        XCTAssertNil(state.parent(of: three.id))

        // Purge keeps the folder empty; delete drops it.
        state.deleteFolders([folderA, folderB],
                            keepFolderIds: [folderA])
        XCTAssertEqual(state.items[folderA], [])
        XCTAssertNil(state.items[folderB])
        XCTAssertTrue(state.parentByItem.isEmpty)
        XCTAssertTrue(state.indexIsConsistent)

        // Login reset clears index and items.
        _ = state.mergeLive(folders: [], items: [
            item(one, folderC, "again"),
        ])
        state.resetForLogin(rootId: folderA,
                            folders: [folder(folderA, "Root")])
        XCTAssertTrue(state.items.isEmpty)
        XCTAssertTrue(state.parentByItem.isEmpty)
        XCTAssertEqual(state.rootId, folderA)
    }

    func testBulkBatchSortPassesNotWallClock() {
        var state = InventoryParentBatchState(
            snapshot: InventorySnapshot()
        )
        var folders: [UUID] = []
        var initial: [InventoryItemInfo] = []
        for f in 0 ..< 50 {
            let fid = UUID(uuidString: String(
                format: "66666666-0000-0000-0000-%012d", f
            ))!
            folders.append(fid)
            for i in 0 ..< 20 {
                initial.append(item(
                    String(format:
                        "77777777-0000-0000-%04d-%012d", f, i),
                    fid, String(format: "Item_%d_%03d", f, i)
                ))
            }
        }
        _ = state.mergeLive(folders: [], items: initial)
        XCTAssertEqual(state.parentByItem.count, 1000)
        XCTAssertEqual(state.totalSortPasses, 50)
        // 30 moves into 3 folders + 40 new into 2 folders:
        // exactly 5 destination sort passes, not 70.
        var batch: [InventoryItemInfo] = []
        for i in 0 ..< 30 {
            batch.append(initial[i * 20].withParent(folders[i % 3]))
        }
        for i in 0 ..< 40 {
            batch.append(item(
                String(format:
                    "88888888-0000-0000-0000-%012d", i),
                folders[10 + (i % 2)], "new_\(i)"
            ))
        }
        _ = state.mergeLive(folders: [], items: batch)
        XCTAssertEqual(state.lastBatchSortedFolders.count, 5)
        XCTAssertEqual(state.totalSortPasses, 55)
        XCTAssertEqual(state.parentByItem.count, 1040)
        for (_, list) in state.items {
            XCTAssertEqual(list.map { $0.name.lowercased() },
                           list.map { $0.name.lowercased() }.sorted())
            XCTAssertEqual(Set(list.map(\.id)).count, list.count)
        }
        XCTAssertTrue(state.indexIsConsistent)
    }
}
