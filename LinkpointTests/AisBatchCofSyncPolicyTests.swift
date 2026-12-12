// Mirror cycle 480 (iOS): Android PR #259 AISv3 batch / COF sync.
// Behaviour tests only; UNVERIFIED-ON-APPLE, Appetize owed.
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class AisBatchCofSyncPolicyTests: XCTestCase {
    typealias P = AisBatchCofSyncPolicy

    private func req(_ id: String) -> AisLinkRequest {
        AisLinkRequest(targetId: id, name: "n-\(id)")
    }

    func testDefaultsAndChunking() {
        XCTAssertEqual(req("a").assetType, 24)
        XCTAssertEqual(req("a").invType, 18)
        XCTAssertEqual(req("a").description, "")
        XCTAssertTrue(P.chunks([]).isEmpty)
        let many = (0 ..< 120).map { req("t\($0)") }
        XCTAssertEqual(P.chunks(many).map(\.count), [50, 50, 20])
        XCTAssertEqual(P.chunks(many, maxPerBatch: 0).count, 120)
        XCTAssertEqual(P.categoryPath(folderId: "f1"), "/category/f1")
        XCTAssertEqual(P.payloadFields(req("a")).map(\.0),
                       ["linked_id", "type", "inv_type", "name", "desc"])
    }

    func testMatchByTargetOutOfOrderCaseInsensitive() {
        let requests = [req("AAA"), req("BBB")]
        let parsed = [AisParsedLinkEntry(linkId: "l2", targetId: "bbb"),
                      AisParsedLinkEntry(linkId: "l1", targetId: "aaa")]
        XCTAssertEqual(P.matchLinkIds(folderId: "cof", requests: requests,
                                      parsed: parsed), ["l1", "l2"])
    }

    func testPositionalOnlyWhenCountsMatchAndInvalidRejected() {
        let requests = [req("a"), req("b")]
        let full = [AisParsedLinkEntry(linkId: "l1", targetId: nil),
                    AisParsedLinkEntry(linkId: "cof", targetId: nil)]
        XCTAssertEqual(P.matchLinkIds(folderId: "cof", requests: requests,
                                      parsed: full), ["l1", nil])
        let subset = [AisParsedLinkEntry(linkId: "l1", targetId: nil)]
        XCTAssertEqual(P.matchLinkIds(folderId: "cof", requests: requests,
                                      parsed: subset), [nil, nil])
        XCTAssertEqual(P.matchLinkIds(folderId: "cof", requests: [req("a")],
                                      parsed: [], singleFallbackId: "a"),
                       [nil])
        XCTAssertEqual(P.matchLinkIds(folderId: "cof", requests: [req("a")],
                                      parsed: [], singleFallbackId: "l9"),
                       ["l9"])
    }

    func testJsonArrayAndMapForms() {
        let array = #"{"_embedded":{"links":[{"item_id":"l1","linked_id":"a"},{"id":"l2","target_id":"b"}]}}"#
        XCTAssertEqual(P.parsedLinksFromJson(array),
                       [AisParsedLinkEntry(linkId: "l1", targetId: "a"),
                        AisParsedLinkEntry(linkId: "l2", targetId: "b")])
        let map = #"{"_embedded":{"links":{"l2":{"target_id":"b"},"l1":{"linked_id":"a"}}}}"#
        XCTAssertEqual(P.parsedLinksFromJson(map).map(\.linkId), ["l1", "l2"])
        XCTAssertTrue(P.parsedLinksFromJson("{}").isEmpty)
        XCTAssertTrue(P.parsedLinksFromJson("not json").isEmpty)
    }

    func testFallbackAndDeleteWaves() {
        XCTAssertEqual(P.transport(aisAvailable: false, aisStatus: nil),
                       .udpSequential)
        XCTAssertEqual(P.transport(aisAvailable: true, aisStatus: 405),
                       .udpSequential)
        XCTAssertEqual(P.transport(aisAvailable: true, aisStatus: 501),
                       .udpSequential)
        XCTAssertEqual(P.transport(aisAvailable: true, aisStatus: nil), .ais)
        XCTAssertNil(P.transport(aisAvailable: true, aisStatus: 500))
        let ids = (0 ..< 13).map { "i\($0)" }
        XCTAssertEqual(P.deleteWaves(itemIds: ids, transport: .ais).map(\.count),
                       [6, 6, 1])
        XCTAssertEqual(P.deleteWaves(itemIds: ids, transport: .udpSequential)
            .map(\.count), Array(repeating: 1, count: 13))
        XCTAssertEqual(P.deleteWaves(itemIds: ids, transport: .ais,
                                     maxConcurrency: 0).count, 13)
        XCTAssertTrue(P.deleteWaves(itemIds: [], transport: .ais).isEmpty)
    }

    func testVersionsRoundTripsFetchPlan() {
        XCTAssertEqual(P.mergeVersions([["a": 1, "b": 5], ["a": 3]]),
                       ["a": 3, "b": 5])
        XCTAssertEqual(P.roundTrips(deletes: 13, links: 120), 1 + 3 + 3)
        XCTAssertEqual(P.roundTrips(deletes: 0, links: 0, fetchNeeded: false), 0)
        XCTAssertEqual(P.fetchPlan(folderId: "o", cofId: "c", loaded: []),
                       .concurrent)
        XCTAssertEqual(P.fetchPlan(folderId: "o", cofId: "o", loaded: []),
                       .outfitOnly)
        XCTAssertEqual(P.fetchPlan(folderId: "o", cofId: "c", loaded: ["o"]),
                       .cofOnly)
        XCTAssertEqual(P.fetchPlan(folderId: "o", cofId: nil, loaded: ["o"]),
                       .none)
    }

    func testStaleAndPendingPlanning() {
        let cof = [P.CofEntry(id: "l1", assetType: 24, assetId: "old"),
                   P.CofEntry(id: "l2", assetType: 25, assetId: "base"),
                   P.CofEntry(id: "l1", assetType: 24, assetId: "old"),
                   P.CofEntry(id: "keep", assetType: 24, assetId: "worn")]
        XCTAssertEqual(P.staleLinkIds(existingCof: cof,
                                      replacedItemIds: ["old"],
                                      hasBaseOutfitFolder: true),
                       ["l1", "l2"])
        let items = [
            P.PendingItem(targetId: "worn", effectiveAssetType: 5,
                          invType: 5, name: "dup", description: "", flags: 0),
            P.PendingItem(targetId: "new", effectiveAssetType: 13,
                          invType: 13, name: "shirt", description: "d",
                          flags: 7),
            P.PendingItem(targetId: "new", effectiveAssetType: 6,
                          invType: 6, name: "again", description: "", flags: 0),
            P.PendingItem(targetId: "obj", effectiveAssetType: 6,
                          invType: 6, name: "hat", description: "", flags: 0),
        ]
        let pending = P.pendingLinks(existingCof: cof, items: items,
                                     baseOutfitFolder: (id: "base2",
                                                        name: "Base"))
        XCTAssertEqual(pending.map(\.targetId), ["new", "obj", "base2"])
        XCTAssertEqual(pending.map(\.invType), [18, 6, 8])
        XCTAssertEqual(pending.last?.assetType, 25)
        XCTAssertEqual(pending.last?.description, "")
    }

    func testBatchSlotAndErrorRouting() {
        let good = "11111111-1111-4111-8111-111111111111"
        XCTAssertEqual(P.batchSlot(returnedId: " \(good) ", targetId: "t",
                                   cofId: "c"), .created(linkId: good))
        XCTAssertEqual(P.batchSlot(returnedId: nil, targetId: "t", cofId: "c"),
                       .needsRefresh)
        XCTAssertEqual(P.batchSlot(returnedId: P.nullUuid, targetId: "t",
                                   cofId: "c"), .needsRefresh)
        XCTAssertEqual(P.batchSlot(returnedId: "nope", targetId: "t",
                                   cofId: "c"), .invalidUuid("nope"))
        XCTAssertEqual(P.batchErrorRoute(isCancellation: true, aisStatus: 200),
                       .propagateCancellation)
        XCTAssertEqual(P.batchErrorRoute(isCancellation: false, aisStatus: 201),
                       .refreshOnly)
        XCTAssertEqual(P.batchErrorRoute(isCancellation: false, aisStatus: 500),
                       .failure)
        XCTAssertEqual(P.singleLinkOutcome(statusCode: 200, linkId: "cof",
                                           folderId: "cof", targetId: "t"),
                       .failure(.init(statusCode: 200)))
    }
}
