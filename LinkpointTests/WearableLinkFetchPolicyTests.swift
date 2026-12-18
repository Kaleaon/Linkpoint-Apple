// Mirror cycle 476 (iOS): PR #144 shape-code-zero + unloaded
// link-target fetch policy. Behaviour tests only.
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class WearableLinkFetchPolicyTests: XCTestCase {
    typealias P = WearableLinkFetchPolicy
    typealias W = WearableResolutionPolicy
    let id1 = UUID(), id2 = UUID(), id9 = UUID()
    let folderA = UUID(), folderB = UUID()

    func item(_ id: UUID, _ asset: Int, inv: Int = 0,
              flags: Int = 0, assetId: UUID? = nil,
              name: String = "") -> W.Item {
        W.Item(id: id, name: name, assetType: asset, invType: inv,
               assetId: assetId, flags: flags)
    }

    func testShapeCodeZeroClassification() {
        let link = item(id1, 24, inv: 18, flags: 0, assetId: id9)
        let inv = W.Inventory(items: [link])
        XCTAssertEqual(inv.effectiveAssetType(link), 13)
        XCTAssertEqual(inv.resolveWearableType(link), .shape)
        XCTAssertEqual(
            W.resolveWearableSlot(link, inventory: inv, worn: []),
            .shape
        )
        // Direct clothing flags 0 stays clothing/Shirt.
        let shirt = item(id2, 5, inv: 18, flags: 0, assetId: id9)
        XCTAssertEqual(inv.effectiveAssetType(shirt), 5)
        XCTAssertEqual(inv.resolveWearableType(shirt), .shirt)
        // Guarded: clothing with skin code -> Shirt, body part
        // with shirt code -> Shape.
        XCTAssertEqual(
            inv.resolveWearableType(item(id2, 5, flags: 1)), .shirt
        )
        XCTAssertEqual(
            inv.resolveWearableType(item(id2, 13, flags: 4)), .shape
        )
        XCTAssertNil(inv.resolveWearableType(
            item(id1, 24, inv: 18, flags: 17, assetId: id9)
        ))
    }

    func testNeedsLinkTargetFetchGate() {
        let link = item(id1, 24, inv: 18, flags: 0, assetId: id9)
        XCTAssertTrue(P.needsLinkTargetFetch(
            link, inventory: W.Inventory(), worn: []
        ))
        // Loaded target, object/attachment links, null target,
        // and worn-with-real-asset all suppress the fetch.
        XCTAssertFalse(P.needsLinkTargetFetch(
            link, inventory: W.Inventory(items: [item(id9, 13)]),
            worn: []
        ))
        XCTAssertFalse(P.needsLinkTargetFetch(
            item(id1, 24, inv: 6, assetId: id9),
            inventory: W.Inventory(), worn: []
        ))
        XCTAssertFalse(P.needsLinkTargetFetch(
            item(id1, 24, inv: 17, assetId: id9),
            inventory: W.Inventory(), worn: []
        ))
        XCTAssertFalse(P.needsLinkTargetFetch(
            item(id1, 24, inv: 18, assetId: P.nullUuid),
            inventory: W.Inventory(), worn: []
        ))
        XCTAssertFalse(P.needsLinkTargetFetch(
            link, inventory: W.Inventory(),
            worn: [W.Worn(slot: .shape, itemId: id9, assetId: id2)]
        ))
        XCTAssertTrue(P.needsLinkTargetFetch(
            link, inventory: W.Inventory(),
            worn: [W.Worn(slot: .shape, itemId: id9)]
        ))
    }

    func testWearDecisionOrder() {
        let link = item(id1, 24, inv: 18, flags: 0,
                        assetId: id9, name: "Classic Shape")
        let inv = W.Inventory()
        XCTAssertEqual(
            P.wearDecision(link, inventory: inv, worn: [],
                           capabilities: ["FetchInventory2": "https://x"],
                           rlvaCanAddOutfit: false),
            .blockedRlva(notice: P.rlvaNotice)
        )
        XCTAssertEqual(
            P.wearDecision(link, inventory: inv, worn: [],
                           capabilities: ["InventoryAPIv3": "https://x"],
                           rlvaCanAddOutfit: true),
            .fetchThenWear(targetId: id9)
        )
        XCTAssertEqual(
            P.wearDecision(link, inventory: inv, worn: [],
                           capabilities: ["FetchInventory2": "  "],
                           rlvaCanAddOutfit: true),
            .couldNotLoad(
                notice: "Could not load linked item \"Classic Shape\""
            )
        )
        // Post-fetch: resolved target proceeds, still-link fails.
        let loaded = W.Inventory(items: [item(id9, 13, flags: 0)])
        XCTAssertEqual(P.postFetchWearDecision(link, inventory: loaded),
                       .proceedResolved(resolvedId: id9))
        XCTAssertEqual(P.postFetchWearDecision(link, inventory: inv),
                       .couldNotLoad(notice:
                           "Could not load linked item \"Classic Shape\""))
    }

    func testResolvedWearAndTransmit() {
        let resolved = item(id9, 13, flags: 0, name: "Shape")
        XCTAssertEqual(
            P.resolvedWearDecision(
                resolved: resolved, replacedCount: 1,
                rlvaCanAddLayer: true, rlvaCanRemoveLayer: false,
                matchingWorn: nil
            ),
            .blockedRlva(notice: P.rlvaNotice)
        )
        XCTAssertEqual(
            P.resolvedWearDecision(
                resolved: resolved, replacedCount: 0,
                rlvaCanAddLayer: true, rlvaCanRemoveLayer: true,
                matchingWorn: nil
            ),
            .couldNotLoad(notice: "Could not load linked item \"Shape\"")
        )
        XCTAssertEqual(
            P.resolvedWearDecision(
                resolved: resolved, replacedCount: 0,
                rlvaCanAddLayer: true, rlvaCanRemoveLayer: true,
                matchingWorn: W.Worn(slot: .shape, itemId: id9,
                                     assetId: id2)
            ),
            .proceed(assetId: id2)
        )
        XCTAssertTrue(P.transmitNeedsWearablesRequest(
            worn: [W.Worn(slot: .shape, itemId: id9)]
        ))
        XCTAssertFalse(P.transmitNeedsWearablesRequest(
            worn: [W.Worn(slot: .shape, itemId: id9, assetId: id2)]
        ))
    }

    func testFetchRoundsAndBatches() {
        let link = item(id1, 24, inv: 18, assetId: id9)
        let first = P.missingTargetIds(
            current: [link, link], inventory: W.Inventory(),
            visited: []
        )
        XCTAssertEqual(first.missing, [id9])
        let second = P.missingTargetIds(
            current: [link], inventory: W.Inventory(),
            visited: first.visited
        )
        XCTAssertTrue(second.missing.isEmpty)
        XCTAssertTrue(P.shouldContinueFetchRounds(
            round: 0, fetchedCount: 1
        ))
        XCTAssertFalse(P.shouldContinueFetchRounds(
            round: 2, fetchedCount: 1
        ))
        XCTAssertFalse(P.shouldContinueFetchRounds(
            round: 0, fetchedCount: 0
        ))
        let ids = (0 ..< 51).map { _ in UUID() }
        let batches = P.fetchBatches(missing: ids + [ids[0]],
                                     agentId: id1)
        XCTAssertEqual(batches.map { $0.items.count }, [50, 1])
        XCTAssertEqual(batches[0].agentId, id1)
        XCTAssertEqual(batches[0].items[0].ownerId, id1)
    }

    func testMergeFetchedDedupesAndSorts() {
        let stale = item(id9, 13, name: "zebra")
        let fetched = item(id9, 13, name: "Alpha")
        let other = item(id2, 5, name: "beta")
        let merged = P.mergeFetched(
            folders: [folderA: [stale], folderB: [other]],
            fetched: [
                P.LocatedItem(parentId: folderB, item: fetched),
                P.LocatedItem(parentId: folderB,
                              item: item(P.nullUuid, 13)),
            ]
        )
        XCTAssertEqual(merged[folderA]?.count, 0)
        XCTAssertEqual(merged[folderB]?.map { $0.name },
                       ["Alpha", "beta"])
    }

    func testFolderOutfitDecisionAndPrefetch() {
        let link = item(id1, 24, inv: 18, flags: 4, assetId: id9)
        let obj = item(id2, 6, inv: 6)
        let inv = W.Inventory(items: [link, obj])
        XCTAssertEqual(
            P.folderOutfitDecision(
                rawItems: [link, obj], inventory: inv, worn: [],
                capabilities: ["FetchInventory2": "https://x"]
            ),
            .fetchThenApply(estimatedCount: 2)
        )
        XCTAssertEqual(
            P.folderOutfitDecision(
                rawItems: [link, obj], inventory: inv, worn: [],
                capabilities: [:]
            ),
            .applyNow
        )
        XCTAssertEqual(
            P.outfitPrefetchLinks(folderItems: [link, obj],
                                  cofItems: [link], replace: true)
                .count, 2
        )
        XCTAssertEqual(
            P.outfitPrefetchLinks(folderItems: [link, obj],
                                  cofItems: [link], replace: false)
                .count, 1
        )
    }

    func testUnresolvedNoticesAndSkipRules() {
        XCTAssertNil(P.unresolvedNotice(count: 0,
                                        kind: .brokenOutfitLink))
        XCTAssertEqual(
            P.unresolvedNotice(count: 1, kind: .brokenOutfitLink),
            "Skipped 1 broken outfit link"
        )
        XCTAssertEqual(
            P.unresolvedNotice(count: 3,
                               kind: .unresolvedWearableLink),
            "Skipped 3 unresolved wearable links"
        )
        XCTAssertTrue(P.outfitNullAssetSkips(
            hasFetchCapability: true, slot: .shirt,
            existingHasRealAsset: false, matchingHasRealAsset: false
        ))
        XCTAssertFalse(P.outfitNullAssetSkips(
            hasFetchCapability: false, slot: .shirt,
            existingHasRealAsset: true, matchingHasRealAsset: false
        ))
        XCTAssertTrue(P.outfitNullAssetSkips(
            hasFetchCapability: false, slot: .physics,
            existingHasRealAsset: true, matchingHasRealAsset: false
        ))
        XCTAssertTrue(P.shouldRequestAfterReplaceOutfit(
            appliedCount: 0, removedCount: 0, unresolvedCount: 1
        ))
        XCTAssertFalse(P.shouldRequestAfterReplaceOutfit(
            appliedCount: 1, removedCount: 0, unresolvedCount: 1
        ))
        XCTAssertTrue(P.shouldRequestAfterFolderOutfit(
            appliedWearableCount: 0, unresolvedCount: 2
        ))
    }

    func testOutfitMutationAdmissionQueuesUnloadedLink() {
        // Android 99550b9d: invType-6 unloaded hat link queues
        // behind the active operation; resolved item and
        // loaded link still fail fast; idle proceeds.
        let queuedLink = item(id1, 24, inv: 6, assetId: id9)
        let empty = W.Inventory()
        XCTAssertTrue(P.isUnloadedLink(queuedLink, inventory: empty))
        XCTAssertEqual(
            P.outfitMutationAdmission(
                isBusy: true, item: queuedLink, inventory: empty
            ),
            .queuePrefetch
        )
        XCTAssertEqual(
            P.outfitMutationAdmission(
                isBusy: false, item: queuedLink, inventory: empty
            ),
            .proceed
        )
        let resolved = item(id2, 6, inv: 6, assetId: id9)
        XCTAssertEqual(
            P.outfitMutationAdmission(
                isBusy: true, item: resolved, inventory: empty
            ),
            .failFastBusy
        )
        let loaded = W.Inventory(items: [item(id9, 6, inv: 6)])
        XCTAssertFalse(P.isUnloadedLink(queuedLink, inventory: loaded))
        XCTAssertEqual(
            P.outfitMutationAdmission(
                isBusy: true, item: queuedLink, inventory: loaded
            ),
            .failFastBusy
        )
        let nullTarget = item(id1, 24, inv: 6, assetId: P.nullUuid)
        XCTAssertEqual(
            P.outfitMutationAdmission(
                isBusy: true, item: nullTarget, inventory: empty
            ),
            .failFastBusy
        )
        XCTAssertTrue(P.outfitBusyNotice.contains("in progress"))
    }

    func testPrefetchWearQueueFifoDedupeAndBusyGate() {
        var queue = P.PrefetchWearQueue()
        let first = P.QueuedPrefetchWear(
            itemId: id1, targetId: id9, replace: false
        )
        let second = P.QueuedPrefetchWear(
            itemId: id2, targetId: id9, replace: true
        )
        XCTAssertTrue(queue.enqueue(first))
        XCTAssertTrue(queue.enqueue(second))
        // Duplicate tap coalesces; first replace flag wins.
        XCTAssertFalse(queue.enqueue(P.QueuedPrefetchWear(
            itemId: id1, targetId: id9, replace: true
        )))
        XCTAssertEqual(queue.count, 2)
        // Nothing drains (rezzes) while the guard is held.
        XCTAssertNil(queue.dequeueNext(isBusy: true))
        XCTAssertEqual(queue.count, 2)
        XCTAssertEqual(queue.dequeueNext(isBusy: false), first)
        XCTAssertEqual(queue.dequeueNext(isBusy: false), second)
        XCTAssertTrue(queue.isEmpty)
        XCTAssertNil(queue.dequeueNext(isBusy: false))
        // Session boundary drops queued wears.
        XCTAssertTrue(queue.enqueue(first))
        queue.clear()
        XCTAssertTrue(queue.isEmpty)
    }

    func testQueuedPrefetchWearPreservesAttachPoint() {
        // Cycle 731 host wiring: attach-queued entries keep
        // their encoded point (0x80 = add); wear entries
        // default to nil and cycle-730 inits stay valid.
        var queue = P.PrefetchWearQueue()
        let attach = P.QueuedPrefetchWear(
            itemId: id1, targetId: id9, replace: false,
            attachPoint: 6 | 0x80
        )
        let wear = P.QueuedPrefetchWear(
            itemId: id2, targetId: id9, replace: true
        )
        XCTAssertNil(wear.attachPoint)
        XCTAssertTrue(queue.enqueue(attach))
        XCTAssertTrue(queue.enqueue(wear))
        XCTAssertEqual(
            queue.dequeueNext(isBusy: false)?.attachPoint,
            6 | 0x80
        )
        XCTAssertNil(queue.dequeueNext(isBusy: false)?.attachPoint)
        XCTAssertTrue(
            P.queuedPrefetchNotice(name: "Hat").contains("Queued")
        )
        XCTAssertFalse(
            P.queuedPrefetchNotice(name: "Hat").contains("worn.")
        )
    }
}
