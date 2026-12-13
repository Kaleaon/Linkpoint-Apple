// Linkpoint for iOS — HttpResponseCapPolicy tests
// (mirror cycle 455, STAGED; UNVERIFIED-ON-APPLE, no Xcode).
// Vectors mirror Android HttpResponseCapTest /
// OkHttpViewerHttpCapTest boundary cases.

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class HttpResponseCapPolicyTests: XCTestCase {
    func testConstants() {
        XCTAssertEqual(HttpResponseCapPolicy.defaultMaxResponseBytes, 16 * 1024 * 1024)
        XCTAssertEqual(HttpResponseCapPolicy.maxErrorResponseBytes, 64 * 1024)
        XCTAssertEqual(HttpResponseCapPolicy.maxHeaderBytes, 64 * 1024)
        XCTAssertEqual(HttpResponseCapPolicy.maxCapabilityResponseBytes, 1 * 1024 * 1024)
        XCTAssertEqual(HttpResponseCapPolicy.maxLoginResponseBytes, 16 * 1024 * 1024)
        XCTAssertEqual(HttpResponseCapPolicy.maxSeedResponseBytes, 8 * 1024 * 1024)
        XCTAssertEqual(HttpResponseCapPolicy.maxEventQueueResponseBytes, 8 * 1024 * 1024)
        XCTAssertEqual(HttpResponseCapPolicy.maxGridInfoResponseBytes, 1 * 1024 * 1024)
        XCTAssertEqual(HttpResponseCapPolicy.maxSoundBytes, 4 * 1024 * 1024)
        XCTAssertEqual(HttpResponseCapPolicy.maxTextureResponseBytes, 32 * 1024 * 1024)
        XCTAssertEqual(HttpResponseCapPolicy.maxMeshResponseBytes, 32 * 1024 * 1024)
        XCTAssertEqual(HttpResponseCapPolicy.maxSculptResponseBytes, 32 * 1024 * 1024)
    }

    func testEffectiveCapCapsErrorsAt64KiB() throws {
        let d = HttpResponseCapPolicy.defaultMaxResponseBytes
        XCTAssertEqual(try HttpResponseCapPolicy.effectiveCap(status: 200, maxResponseBytes: d), d)
        XCTAssertEqual(try HttpResponseCapPolicy.effectiveCap(status: 399, maxResponseBytes: d), d)
        XCTAssertEqual(try HttpResponseCapPolicy.effectiveCap(status: 404, maxResponseBytes: d), 64 * 1024)
        XCTAssertEqual(try HttpResponseCapPolicy.effectiveCap(status: 500, maxResponseBytes: d), 64 * 1024)
        XCTAssertEqual(try HttpResponseCapPolicy.effectiveCap(status: 500, maxResponseBytes: 1024), 1024)
        XCTAssertEqual(try HttpResponseCapPolicy.effectiveCap(status: 200, maxResponseBytes: 0), 0)
    }

    func testNegativeCapRejected() {
        XCTAssertThrowsError(try HttpResponseCapPolicy.effectiveCap(status: 200, maxResponseBytes: -1)) {
            XCTAssertEqual($0 as? HttpResponseCapError, .negativeCap(-1))
        }
        XCTAssertThrowsError(try HttpResponseCapPolicy.checkCached(size: 0, maxResponseBytes: -5))
    }

    func testDeclaredLengthUpfront() throws {
        try HttpResponseCapPolicy.checkDeclaredLength(-1, limit: 64 * 1024)
        try HttpResponseCapPolicy.checkDeclaredLength(64 * 1024, limit: 64 * 1024)
        XCTAssertThrowsError(
            try HttpResponseCapPolicy.checkDeclaredLength(100 * 1024 * 1024, limit: 64 * 1024)
        ) {
            XCTAssertEqual($0 as? HttpResponseCapError,
                           .declaredLengthExceeds(declared: 100 * 1024 * 1024, limit: 64 * 1024))
        }
    }

    func testInitialCapacityNeverPreallocates() {
        XCTAssertEqual(HttpResponseCapPolicy.initialCapacity(declaredLength: 100 * 1024 * 1024, limit: 64 * 1024), 65_536)
        XCTAssertEqual(HttpResponseCapPolicy.initialCapacity(declaredLength: 100, limit: 64 * 1024), 100)
        XCTAssertEqual(HttpResponseCapPolicy.initialCapacity(declaredLength: -1, limit: 64 * 1024), 8_192)
        XCTAssertEqual(HttpResponseCapPolicy.initialCapacity(declaredLength: 0, limit: 1024), 1024)
    }

    func testStreamingExactCapAndOverflow() throws {
        var total = 0
        total = try HttpResponseCapPolicy.accumulate(total: total, chunkCount: 40 * 1024, limit: 40 * 1024)
        XCTAssertEqual(total, 40 * 1024)
        XCTAssertThrowsError(
            try HttpResponseCapPolicy.accumulate(total: total, chunkCount: 1, limit: 40 * 1024)
        ) {
            XCTAssertEqual($0 as? HttpResponseCapError, .bodyExceeds(limit: 40 * 1024))
        }
    }

    // Mirror cycle 503 (Android ce10de8b): account-scaled
    // login / seed / event-queue bodies clear 1 MiB;
    // small fixed-shape replies stay capped.
    func testLoginSeedEventQueueCaps503() {
        let mib = 1024 * 1024
        XCTAssertTrue(HttpResponseCapPolicy.accepts(bodyBytes: mib + 1, domain: .loginXmlRpc))
        XCTAssertTrue(HttpResponseCapPolicy.accepts(bodyBytes: 16 * mib, domain: .loginXmlRpc))
        XCTAssertFalse(HttpResponseCapPolicy.accepts(bodyBytes: 16 * mib + 1, domain: .loginXmlRpc))
        XCTAssertTrue(HttpResponseCapPolicy.accepts(bodyBytes: mib + 1, domain: .seedCapability))
        XCTAssertTrue(HttpResponseCapPolicy.accepts(bodyBytes: 8 * mib, domain: .seedCapability))
        XCTAssertFalse(HttpResponseCapPolicy.accepts(bodyBytes: 8 * mib + 1, domain: .seedCapability))
        XCTAssertTrue(HttpResponseCapPolicy.accepts(bodyBytes: mib + 1, domain: .eventQueue))
        XCTAssertTrue(HttpResponseCapPolicy.accepts(bodyBytes: 8 * mib, domain: .eventQueue))
        XCTAssertFalse(HttpResponseCapPolicy.accepts(bodyBytes: 8 * mib + 1, domain: .eventQueue))
        XCTAssertTrue(HttpResponseCapPolicy.accepts(bodyBytes: mib, domain: .smallCapability))
        XCTAssertFalse(HttpResponseCapPolicy.accepts(bodyBytes: mib + 1, domain: .smallCapability))
        XCTAssertFalse(HttpResponseCapPolicy.accepts(bodyBytes: mib + 1, domain: .gridInfo))
        XCTAssertFalse(HttpResponseCapPolicy.accepts(bodyBytes: -1, domain: .loginXmlRpc))
        XCTAssertEqual(HttpResponseCapPolicy.cap(for: .loginXmlRpc),
                       HttpResponseCapPolicy.defaultMaxResponseBytes)
    }

    func testAccumulateRejectsNegativeAndOverflow() {
        XCTAssertThrowsError(
            try HttpResponseCapPolicy.accumulate(total: -1, chunkCount: 1, limit: 1024)
        ) {
            XCTAssertEqual($0 as? HttpResponseCapError,
                           .invalidAccumulation(total: -1, chunkCount: 1))
        }
        XCTAssertThrowsError(
            try HttpResponseCapPolicy.accumulate(total: 0, chunkCount: Int.max, limit: 1024)
        ) {
            XCTAssertEqual($0 as? HttpResponseCapError, .bodyExceeds(limit: 1024))
        }
    }

    func testCachedHitGuard() throws {
        try HttpResponseCapPolicy.checkCached(size: 1024, maxResponseBytes: 1024)
        XCTAssertThrowsError(try HttpResponseCapPolicy.checkCached(size: 1025, maxResponseBytes: 1024)) {
            XCTAssertEqual($0 as? HttpResponseCapError,
                           .cachedBodyExceeds(size: 1025, limit: 1024))
        }
    }
}
