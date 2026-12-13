// Mirror cycle 500 (iOS): Android PR #291 batched
// FetchInventoryDescendents2 + level-order BFS. Behaviour
// tests only; UNVERIFIED-ON-APPLE, Appetize owed.
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class InventoryBatchFetchPolicyTests: XCTestCase {
    typealias P = InventoryBatchFetchPolicy

    func testChunkingDedupesAndBoundsAt12() {
        let ids = (0 ..< 30).map { "f\($0)" }
        XCTAssertEqual(P.chunks(ids).map(\.count), [12, 12, 6])
        XCTAssertEqual(P.chunks(ids).flatMap { $0 }, ids)
        XCTAssertEqual(P.chunks([" A ", "a", "", "B"]), [["A", "B"]])
        XCTAssertTrue(P.chunks([]).isEmpty)
        XCTAssertTrue(P.chunks([" ", ""]).isEmpty)
        XCTAssertEqual(P.batchSize, 12)
        XCTAssertEqual(P.capability, "FetchInventoryDescendents2")
    }

    func testEntryShape() {
        let e = P.entries(["f1"], ownerId: "agent-1")
        XCTAssertEqual(e.count, 1)
        XCTAssertEqual(e[0].folderId, "f1")
        XCTAssertEqual(e[0].ownerId, "agent-1")
        XCTAssertTrue(e[0].fetchFolders)
        XCTAssertTrue(e[0].fetchItems)
        XCTAssertEqual(e[0].sortOrder, 1)
    }

    func testMaxRequestsBound() {
        XCTAssertEqual(P.maxRequests((0 ..< 30).map { "f\($0)" }), 33)
        XCTAssertEqual(P.maxRequests(["only"]), 1)
        XCTAssertEqual(P.maxRequests([]), 0)
    }

    func testVerdictCompletePartialAndRetry() {
        XCTAssertEqual(
            P.verdict(requested: ["a", "b"], returnedIds: ["B", "a"],
                      mode: .requireAll),
            .complete(returned: ["a", "b"])
        )
        XCTAssertEqual(
            P.verdict(requested: ["a", "b", "c"], returnedIds: ["b"],
                      mode: .requireAll),
            .retrySingles(["a", "c"])
        )
        XCTAssertEqual(
            P.verdict(requested: ["a", "b"], returnedIds: [],
                      mode: .requireAll),
            .retrySingles(["a", "b"])
        )
        XCTAssertEqual(
            P.verdict(requested: ["a"], returnedIds: [],
                      mode: .requireAll),
            .failedMissing(["a"])
        )
        XCTAssertEqual(
            P.verdict(requested: ["a"], returnedIds: [],
                      mode: .requireAll, isRetrySingle: true),
            .failedMissing(["a"])
        )
    }

    func testVerdictBestEffortNamesMissing() {
        XCTAssertEqual(
            P.verdict(requested: ["a", "b"], returnedIds: ["a"],
                      mode: .bestEffort),
            .bestEffortMissing(returned: ["a"], missing: ["b"])
        )
    }

    func testExtrasIgnoredAndRecordKnown() {
        XCTAssertEqual(
            P.extraReturned(requested: ["a"], returnedIds: ["a", "x"]),
            ["x"]
        )
        XCTAssertEqual(
            P.recordKnownIds(requested: ["a", "b"],
                             returnedIds: ["a", "x"],
                             childCategoryIds: ["c1"],
                             itemIds: ["i1", "c1"]),
            ["a", "c1", "i1"]
        )
    }

    func testEnsureDecisionOrder() {
        XCTAssertEqual(
            P.ensureDecision(folderIds: ["a"], loaded: ["A"],
                             connected: false, capabilityPresent: false,
                             capabilitiesPending: false),
            .alreadyLoaded
        )
        XCTAssertEqual(
            P.ensureDecision(folderIds: ["a", "a", "b"], loaded: ["b"],
                             connected: false, capabilityPresent: true,
                             capabilitiesPending: false),
            .notConnected
        )
        XCTAssertEqual(
            P.ensureDecision(folderIds: ["a"], loaded: [],
                             connected: true, capabilityPresent: false,
                             capabilitiesPending: true),
            .waitForCapabilities(seconds: 3)
        )
        XCTAssertEqual(
            P.ensureDecision(folderIds: ["a"], loaded: [],
                             connected: true, capabilityPresent: false,
                             capabilitiesPending: false),
            .capabilityMissing
        )
        XCTAssertEqual(
            P.ensureDecision(folderIds: ["a", "b"], loaded: ["b"],
                             connected: true, capabilityPresent: true,
                             capabilitiesPending: true),
            .fetch(["a"])
        )
    }

    func testBfsWavesPackSkeletonThenDiscover() {
        var planner = InventoryBfsHydrationPlanner(
            rootId: "root", includeDescendants: true
        )
        let known = ["root": ["a", "b"], "a": ["c"], "b": [],
                     "c": []]
        let wave1 = planner.nextWave(children: known, loaded: ["a"])
        XCTAssertEqual(wave1?.folderIds, ["root", "a", "b", "c"])
        XCTAssertEqual(wave1?.unloadedIds, ["root", "b", "c"])
        XCTAssertEqual(wave1?.batches, [["root", "b", "c"]])
        planner.finishWave(childrenAfterFetch: ["c": ["d"],
                                                "root": ["a", "b"]])
        let wave2 = planner.nextWave(children: ["d": ["e"]],
                                     loaded: [])
        XCTAssertEqual(wave2?.folderIds, ["d", "e"])
        planner.finishWave(childrenAfterFetch: [:])
        XCTAssertNil(planner.nextWave(children: [:], loaded: []))
    }

    func testBfsCycleSafeAndNoDescendants() {
        var planner = InventoryBfsHydrationPlanner(
            rootId: "r", includeDescendants: true
        )
        let cyclic = ["r": ["a"], "a": ["r", "a"]]
        XCTAssertEqual(
            planner.nextWave(children: cyclic, loaded: [])?.folderIds,
            ["r", "a"]
        )
        planner.finishWave(childrenAfterFetch: cyclic)
        XCTAssertNil(planner.nextWave(children: cyclic, loaded: []))

        var single = InventoryBfsHydrationPlanner(
            rootId: "r", includeDescendants: false
        )
        XCTAssertEqual(
            single.nextWave(children: ["r": ["a"]], loaded: [])?
                .folderIds,
            ["r"]
        )
        single.finishWave(childrenAfterFetch: ["r": ["a"]])
        XCTAssertNil(single.nextWave(children: [:], loaded: []))
    }

    func testOutfitScreenBatching() {
        XCTAssertEqual(
            P.outfitScreenFolderIds(cofId: "cof", myOutfitsId: "mine",
                                    loaded: ["cof"]),
            ["mine"]
        )
        XCTAssertEqual(
            P.outfitScreenFolderIds(cofId: "cof", myOutfitsId: "mine",
                                    loaded: nil),
            ["cof", "mine"]
        )
        XCTAssertEqual(
            P.outfitScreenFolderIds(cofId: nil, myOutfitsId: "mine",
                                    loaded: []),
            ["mine"]
        )
        XCTAssertTrue(
            P.outfitScreenFolderIds(cofId: "cof", myOutfitsId: "cof",
                                    loaded: ["cof"]).isEmpty
        )
        XCTAssertEqual(
            P.outfitScreenFolderIds(cofId: "same", myOutfitsId: "SAME",
                                    loaded: nil),
            ["same"]
        )
        XCTAssertNotEqual(P.outfitScreenErrorKey(refresh: false),
                          P.outfitScreenErrorKey(refresh: true))
    }

    func testWearPlanAndFailureResolution() {
        XCTAssertEqual(P.wearPlan(folderId: "o", cofId: "cof",
                                  loaded: []),
                       .batch(["o", "cof"]))
        XCTAssertEqual(P.wearPlan(folderId: "o", cofId: "cof",
                                  loaded: ["cof"]),
                       .outfitOnly("o"))
        XCTAssertEqual(P.wearPlan(folderId: "o", cofId: "cof",
                                  loaded: ["o"]),
                       .cofOnly("cof"))
        XCTAssertEqual(P.wearPlan(folderId: "o", cofId: "o",
                                  loaded: ["o"]),
                       .none)
        XCTAssertEqual(P.wearPlan(folderId: "o", cofId: nil,
                                  loaded: ["o"]),
                       .none)
        XCTAssertEqual(
            P.resolveWearBatchFailure(folderId: "o", loadedAfter: ["o"]),
            .continueBestEffort
        )
        XCTAssertEqual(
            P.resolveWearBatchFailure(folderId: "o", loadedAfter: []),
            .retryOutfitOnly("o")
        )
        XCTAssertTrue(P.shouldPropagateCancellation(true))
        XCTAssertFalse(P.shouldPropagateCancellation(false))
    }
}
