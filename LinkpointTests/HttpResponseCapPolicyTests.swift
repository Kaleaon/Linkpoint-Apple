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

    // Mirror cycle 506 (Android PR #376): typed
    // oversized error, parameterised caps, structured
    // login failure. Caps themselves are cycle-503
    // values; PR #376 changes no cap constant.
    func testParameterisedCaps506() throws {
        XCTAssertEqual(try HttpResponseCapPolicy.loginCap(), 16 * 1024 * 1024)
        XCTAssertEqual(try HttpResponseCapPolicy.seedCap(), 8 * 1024 * 1024)
        XCTAssertEqual(try HttpResponseCapPolicy.eventQueueCap(), 8 * 1024 * 1024)
        XCTAssertEqual(try HttpResponseCapPolicy.loginCap(override: 64 * 1024), 64 * 1024)
        XCTAssertEqual(try HttpResponseCapPolicy.seedCap(override: 512 * 1024), 512 * 1024)
        XCTAssertEqual(try HttpResponseCapPolicy.eventQueueCap(override: 0), 0)
        XCTAssertThrowsError(try HttpResponseCapPolicy.loginCap(override: -1))
        XCTAssertThrowsError(try HttpResponseCapPolicy.seedCap(override: -1))
        XCTAssertThrowsError(try HttpResponseCapPolicy.eventQueueCap(override: -1))
    }

    func testNewUserLoginReplyClearsOldCap506() {
        // >1.5 MiB new-user reply (inventory-skeleton +
        // inventory-skel-lib) succeeds by default and
        // fails only past the real 16 MiB bound.
        let payload = 3 * 1024 * 1024 / 2 + 1
        XCTAssertTrue(HttpResponseCapPolicy.accepts(bodyBytes: payload, domain: .loginXmlRpc))
        XCTAssertTrue(HttpResponseCapPolicy.accepts(bodyBytes: payload, domain: .seedCapability))
        XCTAssertFalse(HttpResponseCapPolicy.accepts(
            bodyBytes: 16 * 1024 * 1024 + 1, domain: .loginXmlRpc
        ))
    }

    func testTypedTooLargeMapping506() {
        let declared = HttpResponseCapError.declaredLengthExceeds(
            declared: 200_000, limit: 64 * 1024
        ).tooLarge
        XCTAssertEqual(declared?.kind, .declaredLength)
        XCTAssertEqual(declared?.maxBytes, 64 * 1024)
        XCTAssertEqual(declared?.declaredLength, 200_000)
        XCTAssertEqual(declared?.message,
                       "HTTP response body length 200000 exceeds limit of 65536 bytes")
        let streaming = HttpResponseCapError.bodyExceeds(limit: 64 * 1024).tooLarge
        XCTAssertEqual(streaming?.declaredLength, -1)
        XCTAssertEqual(streaming?.message,
                       "HTTP response body exceeded limit of 65536 bytes")
        let cached = HttpResponseCapError.cachedBodyExceeds(
            size: 1025, limit: 1024
        ).tooLarge
        XCTAssertEqual(cached?.kind, .cached)
        XCTAssertEqual(cached?.message,
                       "Cached HTTP response body (1025 bytes) exceeds limit of 1024 bytes")
        XCTAssertNil(HttpResponseCapError.negativeCap(-1).tooLarge)
    }

    func testChunkedGuard506() throws {
        try HttpResponseCapPolicy.checkChunk(chunkSize: 1024, total: 0, limit: 1024)
        XCTAssertThrowsError(
            try HttpResponseCapPolicy.checkChunk(chunkSize: 1025, total: 0, limit: 1024)
        ) {
            XCTAssertEqual($0 as? HttpResponseTooLarge,
                           HttpResponseTooLarge(kind: .chunked, maxBytes: 1024))
        }
        XCTAssertThrowsError(
            try HttpResponseCapPolicy.checkChunk(chunkSize: 1, total: 1024, limit: 1024)
        )
        XCTAssertThrowsError(
            try HttpResponseCapPolicy.checkChunk(chunkSize: -1, total: 0, limit: 1024)
        )
    }

    func testLoginFailureMapping506() {
        for kind in [HttpResponseTooLarge.Kind.declaredLength, .chunked] {
            let failure = HttpResponseCapPolicy.loginFailure(
                for: HttpResponseTooLarge(
                    kind: kind, maxBytes: 64 * 1024, declaredLength: 200_000
                )
            )
            XCTAssertEqual(failure.code, "response_too_large")
            XCTAssertEqual(failure.reason, "response_too_large")
            XCTAssertFalse(failure.mfaRequired)
            XCTAssertTrue(failure.message.contains("64 KiB"))
            XCTAssertEqual(failure.maxBytes, 64 * 1024)
        }
        let full = HttpResponseCapPolicy.loginFailure(
            for: HttpResponseTooLarge(
                kind: .streaming, maxBytes: 16 * 1024 * 1024
            )
        )
        XCTAssertEqual(full.message,
                       "The login server's response exceeded the maximum supported size (16 MiB).")
    }

    func testFormatByteLimit506() {
        XCTAssertEqual(HttpResponseCapPolicy.formatByteLimit(16 * 1024 * 1024), "16 MiB")
        XCTAssertEqual(HttpResponseCapPolicy.formatByteLimit(3 * 1024 * 1024 / 2), "1.5 MiB")
        XCTAssertEqual(HttpResponseCapPolicy.formatByteLimit(64 * 1024), "64 KiB")
        XCTAssertEqual(HttpResponseCapPolicy.formatByteLimit(1536), "1.5 KiB")
        XCTAssertEqual(HttpResponseCapPolicy.formatByteLimit(512), "512 bytes")
        XCTAssertEqual(HttpResponseCapPolicy.formatByteLimit(1), "1 byte")
        XCTAssertEqual(HttpResponseCapPolicy.formatByteLimit(0), "0 bytes")
    }
}
