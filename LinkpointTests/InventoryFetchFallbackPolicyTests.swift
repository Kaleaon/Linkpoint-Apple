// Mirror cycle 495 (iOS): Android PR #159 AIS -> UDP inventory
// fallback + circuit breaker. Behaviour tests only;
// UNVERIFIED-ON-APPLE, Appetize owed.
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class InventoryFetchFallbackPolicyTests: XCTestCase {
    typealias P = InventoryFetchFallbackPolicy

    private func req(_ folders: [String], owner: String = "owner-1",
                     sort: Int32 = 7) -> InventoryFetchRequest {
        InventoryFetchRequest(folderIds: folders, ownerId: owner,
                              sortOrder: sort)
    }

    func testNormalizationAndIdentity() {
        let r = req([" B ", "a", "b", "", "A"])
        XCTAssertEqual(r.normalizedFolderIds, ["B", "a"])
        // Folder order does not change identity; owner/sort do.
        XCTAssertEqual(req(["a", "b"]).identityKey,
                       req(["B", "A"]).identityKey)
        XCTAssertNotEqual(req(["a"]).identityKey,
                          req(["a"], owner: "owner-2").identityKey)
        XCTAssertNotEqual(req(["a"]).identityKey,
                          req(["a"], sort: 8).identityKey)
    }

    func testFallbackDecisionMatrix() {
        XCTAssertTrue(P.shouldFallback(.notConfigured))
        XCTAssertTrue(P.shouldFallback(.transport))
        XCTAssertTrue(P.shouldFallback(.timeout))
        XCTAssertTrue(P.shouldFallback(.malformedResponse))
        XCTAssertFalse(P.shouldFallback(.cancelled))
        for status in [404, 405, 410, 501, 500, 503] {
            XCTAssertTrue(P.shouldFallback(.http(status: status)),
                          "status \(status)")
        }
        for status in [400, 401, 403, 409, 422] {
            XCTAssertFalse(P.shouldFallback(.http(status: status)),
                           "status \(status)")
            XCTAssertFalse(P.countsTowardBreaker(.http(status: status)))
        }
    }

    func testBatchesBeyond255WithoutTruncation() {
        let folders = (0 ..< 600).map { "f\($0)" }
        let batches = P.udpBatches(req(folders, sort: 3))
        XCTAssertEqual(batches.map(\.folderIds.count), [255, 255, 90])
        XCTAssertEqual(batches.flatMap(\.folderIds), folders)
        for batch in batches {
            XCTAssertEqual(batch.ownerId, "owner-1")
            XCTAssertEqual(batch.sortOrder, 3)
            XCTAssertTrue(batch.fetchFolders)
            XCTAssertTrue(batch.fetchItems)
        }
        XCTAssertTrue(P.udpBatches(req([])).isEmpty)
    }

    func testBreakerThresholdCooldownAndProbe() {
        var breaker = AisCircuitBreaker()
        XCTAssertEqual(breaker.admit(now: 0), .allowed)
        XCTAssertFalse(breaker.recordFailure(now: 0))
        XCTAssertFalse(breaker.recordFailure(now: 1))
        XCTAssertTrue(breaker.recordFailure(now: 2))
        XCTAssertEqual(breaker.admit(now: 10),
                       .denied(retryAfterSeconds: 52))
        // Cooldown over: exactly one probe, then denied.
        XCTAssertEqual(breaker.admit(now: 62), .probe)
        XCTAssertEqual(breaker.admit(now: 63),
                       .denied(retryAfterSeconds: 29))
        // Probe success closes and resets.
        breaker.recordSuccess()
        XCTAssertEqual(breaker.consecutiveFailures, 0)
        XCTAssertEqual(breaker.admit(now: 64), .allowed)
    }

    func testProbeFailureReopensAndLeaseExpiry() {
        var breaker = AisCircuitBreaker()
        for i in 0 ..< 3 { breaker.recordFailure(now: Double(i)) }
        XCTAssertEqual(breaker.admit(now: 100), .probe)
        XCTAssertTrue(breaker.recordFailure(now: 101))
        XCTAssertEqual(breaker.admit(now: 120),
                       .denied(retryAfterSeconds: 41))
        // A stranded probe's lease expires; a new probe is let.
        XCTAssertEqual(breaker.admit(now: 161), .probe)
        XCTAssertEqual(breaker.admit(now: 191), .probe)
    }

    func testInFlightDedupeAndEmptyRequest() {
        var c = InventoryFetchCoordinator()
        let first = c.begin(req(["a", "b"]), now: 0)
        XCTAssertEqual(first.route, .ais)
        XCTAssertNotNil(first.ticket)
        let second = c.begin(req(["B", "A"]), now: 1)
        XCTAssertEqual(second.route, .joinInFlight)
        XCTAssertNil(second.ticket)
        // Different owner never joins.
        XCTAssertEqual(c.begin(req(["a", "b"], owner: "o2"),
                               now: 1).route, .ais)
        XCTAssertEqual(c.begin(req([" ", ""]), now: 1).route,
                       .emptyRequest)
    }

    func testAisFailureFallsBackIdempotently() {
        var c = InventoryFetchCoordinator()
        let begun = c.begin(req(["a"]), now: 0)
        let ticket = begun.ticket!
        let plan = c.aisFailed(ticket, request: req(["a"]),
                               failure: .http(status: 503), now: 1)
        XCTAssertEqual(plan?.count, 1)
        XCTAssertEqual(plan?.first?.folderIds, ["a"])
        XCTAssertEqual(c.breaker.consecutiveFailures, 1)
        // Replay under the same ticket: same plan, no double count.
        let replay = c.aisFailed(ticket, request: req(["a"]),
                                 failure: .http(status: 503), now: 2)
        XCTAssertEqual(replay, plan)
        XCTAssertEqual(c.breaker.consecutiveFailures, 1)
        // UDP success completes but does not reset the breaker.
        XCTAssertTrue(c.succeeded(ticket, now: 3))
        XCTAssertEqual(c.breaker.consecutiveFailures, 1)
    }

    func testAuthFailureDoesNotFallBackOrTripBreaker() {
        var c = InventoryFetchCoordinator()
        let ticket = c.begin(req(["a"]), now: 0).ticket!
        XCTAssertNil(c.aisFailed(ticket, request: req(["a"]),
                                 failure: .http(status: 401), now: 1))
        XCTAssertEqual(c.breaker.consecutiveFailures, 0)
        XCTAssertTrue(c.failed(ticket))
        // Nothing cached: an explicit retry begins at once.
        XCTAssertEqual(c.begin(req(["a"]), now: 2).route, .ais)
    }

    func testFreshnessTtlExpiry() {
        var c = InventoryFetchCoordinator()
        let ticket = c.begin(req(["a"]), now: 0).ticket!
        XCTAssertTrue(c.succeeded(ticket, now: 10))
        XCTAssertTrue(c.isFresh(req(["a"]), now: 39))
        XCTAssertEqual(c.begin(req(["a"]), now: 39).route,
                       .freshCached)
        XCTAssertFalse(c.isFresh(req(["a"]), now: 40))
        XCTAssertEqual(c.begin(req(["a"]), now: 40).route, .ais)
    }

    func testStaleTicketCannotCompleteNewerRequest() {
        var c = InventoryFetchCoordinator()
        let old = c.begin(req(["a"]), now: 0).ticket!
        XCTAssertTrue(c.failed(old))
        let new = c.begin(req(["a"]), now: 1).ticket!
        XCTAssertNotEqual(old.generation, new.generation)
        XCTAssertFalse(c.succeeded(old, now: 2))
        XCTAssertFalse(c.failed(old))
        XCTAssertNil(c.aisFailed(old, request: req(["a"]),
                                 failure: .transport, now: 2))
        XCTAssertTrue(c.succeeded(new, now: 3))
    }

    func testOpenBreakerRoutesStraightToUdp() {
        var c = InventoryFetchCoordinator()
        for i in 0 ..< 3 {
            let t = c.begin(req(["f\(i)"]), now: Double(i)).ticket!
            _ = c.aisFailed(t, request: req(["f\(i)"]),
                            failure: .transport, now: Double(i))
            _ = c.failed(t)
        }
        XCTAssertTrue(c.breaker.isOpen)
        let begun = c.begin(req(["x", "y"], sort: 9), now: 10)
        guard case .udpFallback(let batches) = begun.route else {
            return XCTFail("expected udpFallback, got \(begun.route)")
        }
        XCTAssertEqual(batches.first?.folderIds, ["x", "y"])
        XCTAssertEqual(batches.first?.sortOrder, 9)
        // After cooldown the next distinct request probes AIS.
        XCTAssertEqual(c.begin(req(["z"]), now: 100).route, .ais)
    }
}
