// Linkpoint for iOS — HttpResponseCapPolicy tests
// (mirror cycle 455, STAGED; UNVERIFIED-ON-APPLE, no Xcode).
// Vectors mirror Android HttpResponseCapTest /
// OkHttpViewerHttpCapTest boundary cases.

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

private struct BoundedHTTPMockStub {
    let statusCode: Int
    let headers: [String: String]
    let chunks: [Data]
    let sendBody: Bool
    let finishLoading: Bool
}

private final class BoundedHTTPMockURLProtocol: URLProtocol {
    private static let lock = NSLock()
    private static var stubs: [URL: BoundedHTTPMockStub] = [:]

    private let stateLock = NSLock()
    private var stopped = false

    static func register(url: URL, stub: BoundedHTTPMockStub) {
        lock.lock()
        stubs[url] = stub
        lock.unlock()
    }

    static func unregister(url: URL) {
        lock.lock()
        stubs.removeValue(forKey: url)
        lock.unlock()
    }

    private static func stub(for url: URL) -> BoundedHTTPMockStub? {
        lock.lock()
        defer { lock.unlock() }
        return stubs[url]
    }

    override static func canInit(with request: URLRequest) -> Bool {
        guard let url = request.url else { return false }
        return stub(for: url) != nil
    }

    override static func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    private var isStopped: Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return stopped
    }

    override func startLoading() {
        guard let url = request.url, let stub = Self.stub(for: url) else {
            client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
            return
        }
        guard let response = HTTPURLResponse(
            url: url,
            statusCode: stub.statusCode,
            httpVersion: "HTTP/1.1",
            headerFields: stub.headers
        ) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        // Deliver headers asynchronously, as a real
        // network stack does. A headers-only stall
        // (sendBody false) is deferred entirely by
        // CFNetwork in this transport -- neither the
        // data-delegate didReceive nor task.response
        // ever populated, synchronously (Appetize
        // 49596617204 at 628ebab4) or asynchronously
        // (49600817660 at a1a0b974) -- while the same
        // headers flush the moment body bytes follow
        // (chunked/exact-cap tests). Declared-length
        // stubs therefore send one body byte: that
        // exercises the delegate's declared-length
        // rejection on response delivery. One byte
        // alone still did not flush (Appetize
        // 49608765501 at ba6bfece: declared-200
        // CancellationError, declared-500 -1001, while
        // chunked/exact-cap delivered): CFNetwork's
        // URLProtocol client coalesces a response whose
        // declared length exceeds the delivered bytes
        // until loading finishes. Declared-length stubs
        // therefore also finish loading; the delegate
        // must still reject in didReceive response,
        // before any data or completion is consumed --
        // without the declared check these loads would
        // succeed with one byte and the tests fail.
        // Pure headers-only / pre-finish delivery is
        // the real stack's delegate contract;
        // URLProtocol cannot prove it, and this stub
        // does not claim to.
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self, !self.isStopped else { return }
            self.client?.urlProtocol(
                self, didReceive: response, cacheStoragePolicy: .notAllowed
            )
            guard stub.sendBody else {
                return
            }
            for chunk in stub.chunks {
                if self.isStopped {
                    return
                }
                self.client?.urlProtocol(self, didLoad: chunk)
            }
            if stub.finishLoading && !self.isStopped {
                self.client?.urlProtocolDidFinishLoading(self)
            }
        }
    }

    override func stopLoading() {
        stateLock.lock()
        stopped = true
        stateLock.unlock()
    }
}

private final class CapPolicyTestURLProtocol: URLProtocol {
    struct StubResponse {
        let statusCode: Int
        let headers: [String: String]
        let chunks: [Data]
    }

    private static let lock = NSLock()
    private static var handlers: [String: (URLRequest) -> StubResponse] = [:]

    static func register(url: URL, handler: @escaping (URLRequest) -> StubResponse) {
        lock.lock()
        handlers[url.absoluteString] = handler
        lock.unlock()
    }

    static func unregister(url: URL) {
        lock.lock()
        handlers.removeValue(forKey: url.absoluteString)
        lock.unlock()
    }

    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        Self.lock.lock()
        let handler = Self.handlers[url.absoluteString]
        Self.lock.unlock()
        guard let handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
            return
        }
        let stub = handler(request)
        guard let response = HTTPURLResponse(
            url: url,
            statusCode: stub.statusCode,
            httpVersion: "HTTP/1.1",
            headerFields: stub.headers
        ) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        for chunk in stub.chunks {
            client?.urlProtocol(self, didLoad: chunk)
        }
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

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

    // Mirror cycle 628: declaredLength is identity-only on
    // every path. An encoded body's expectedContentLength
    // is its compressed length, not the decoded length the
    // cap governs, so it must not feed the upfront check
    // (streaming enforcement still caps the decoded bytes).
    func testDeclaredLengthIdentityOnly628() {
        func declared(
            _ expected: Int64, _ length: String?, _ encoding: String?
        ) -> Int64 {
            HttpResponseCapPolicy.declaredLength(
                expectedContentLength: expected,
                contentLengthHeader: length,
                contentEncodingHeader: encoding
            )
        }
        XCTAssertEqual(declared(4096, nil, nil), 4096)
        XCTAssertEqual(declared(4096, nil, "identity"), 4096)
        XCTAssertEqual(declared(-1, "4096", nil), 4096)
        XCTAssertEqual(declared(-1, "4096", " Identity "), 4096)
        XCTAssertEqual(declared(-1, "128", ""), 128)
        XCTAssertEqual(declared(4096, "4096", "gzip"), -1)
        XCTAssertEqual(declared(-1, "4096", "br"), -1)
        XCTAssertEqual(declared(4096, nil, "gzip, identity"), -1)
        XCTAssertEqual(declared(-1, "abc", nil), -1)
        XCTAssertEqual(declared(-1, "-5", nil), -1)
        XCTAssertEqual(declared(-1, "99999999999999999999", nil), -1)
        XCTAssertEqual(declared(-1, nil, nil), -1)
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

    // MARK: - URLSession.boundedData & CachingHttp Enforcement

    private func makeMockSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [BoundedHTTPMockURLProtocol.self]
        return URLSession(configuration: config)
    }

    func testBoundedDataRejectsDeclaredLengthUpfront() async throws {
        let url = try XCTUnwrap(URL(string: "https://cap-test.example/declared-\(UUID().uuidString)"))
        BoundedHTTPMockURLProtocol.register(
            url: url,
            stub: BoundedHTTPMockStub(
                statusCode: 200,
                headers: ["Content-Length": "1048576"],
                // One byte flushes the response through
                // URLProtocol (see stub note); rejection
                // must still be the declared-length
                // verdict, not a streaming one.
                chunks: [Data([0x41])],
                sendBody: true,
                finishLoading: true
            )
        )
        defer { BoundedHTTPMockURLProtocol.unregister(url: url) }

        let session = makeMockSession()
        defer { session.invalidateAndCancel() }

        do {
            _ = try await session.boundedData(from: url, maxResponseBytes: 1024)
            XCTFail("Expected HttpResponseCapError.declaredLengthExceeds")
        } catch let error as HttpResponseCapError {
            XCTAssertEqual(error, .declaredLengthExceeds(declared: 1_048_576, limit: 1024))
        }
    }

    func testBoundedDataAbortsChunkedStreamMidFlight() async throws {
        let url = try XCTUnwrap(URL(string: "https://cap-test.example/chunked-\(UUID().uuidString)"))
        let chunk = Data(repeating: 0x41, count: 2048)
        BoundedHTTPMockURLProtocol.register(
            url: url,
            stub: BoundedHTTPMockStub(
                statusCode: 200,
                headers: [:],
                chunks: Array(repeating: chunk, count: 8),
                sendBody: true,
                finishLoading: false
            )
        )
        defer { BoundedHTTPMockURLProtocol.unregister(url: url) }

        let session = makeMockSession()
        defer { session.invalidateAndCancel() }

        do {
            _ = try await session.boundedData(from: url, maxResponseBytes: 4096)
            XCTFail("Expected HttpResponseCapError.bodyExceeds")
        } catch let error as HttpResponseCapError {
            XCTAssertEqual(error, .bodyExceeds(limit: 4096))
        }
    }

    func testBoundedDataCapsHTTP500ErrorBodyAt64KiB() async throws {
        let declaredUrl = try XCTUnwrap(
            URL(string: "https://cap-test.example/error-declared-\(UUID().uuidString)")
        )
        let oversizedErrorLength = HttpResponseCapPolicy.maxErrorResponseBytes + 1
        BoundedHTTPMockURLProtocol.register(
            url: declaredUrl,
            stub: BoundedHTTPMockStub(
                statusCode: 500,
                headers: ["Content-Length": "\(oversizedErrorLength)"],
                chunks: [Data([0x45])],
                sendBody: true,
                finishLoading: true
            )
        )
        defer { BoundedHTTPMockURLProtocol.unregister(url: declaredUrl) }

        let chunkedUrl = try XCTUnwrap(
            URL(string: "https://cap-test.example/error-chunked-\(UUID().uuidString)")
        )
        let errorChunk = Data(repeating: 0x45, count: 8192)
        BoundedHTTPMockURLProtocol.register(
            url: chunkedUrl,
            stub: BoundedHTTPMockStub(
                statusCode: 500,
                headers: [:],
                chunks: Array(repeating: errorChunk, count: 10),
                sendBody: true,
                finishLoading: false
            )
        )
        defer { BoundedHTTPMockURLProtocol.unregister(url: chunkedUrl) }

        let session = makeMockSession()
        defer { session.invalidateAndCancel() }

        do {
            _ = try await session.boundedData(
                from: declaredUrl,
                maxResponseBytes: HttpResponseCapPolicy.maxTextureResponseBytes
            )
            XCTFail("Expected HttpResponseCapError.declaredLengthExceeds for HTTP 500")
        } catch let error as HttpResponseCapError {
            XCTAssertEqual(
                error,
                .declaredLengthExceeds(
                    declared: Int64(oversizedErrorLength),
                    limit: HttpResponseCapPolicy.maxErrorResponseBytes
                )
            )
        }

        do {
            _ = try await session.boundedData(
                from: chunkedUrl,
                maxResponseBytes: HttpResponseCapPolicy.maxTextureResponseBytes
            )
            XCTFail("Expected HttpResponseCapError.bodyExceeds for chunked HTTP 500")
        } catch let error as HttpResponseCapError {
            XCTAssertEqual(error, .bodyExceeds(limit: HttpResponseCapPolicy.maxErrorResponseBytes))
        }
    }

    func testBoundedDataAcceptsExactCapBody() async throws {
        let url = try XCTUnwrap(URL(string: "https://cap-test.example/exact-\(UUID().uuidString)"))
        let chunk = Data(repeating: 0x5A, count: 2048)
        BoundedHTTPMockURLProtocol.register(
            url: url,
            stub: BoundedHTTPMockStub(
                statusCode: 200,
                headers: [:],
                chunks: [chunk, chunk],
                sendBody: true,
                finishLoading: true
            )
        )
        defer { BoundedHTTPMockURLProtocol.unregister(url: url) }

        let session = makeMockSession()
        defer { session.invalidateAndCancel() }

        let (data, response) = try await session.boundedData(from: url, maxResponseBytes: 4096)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
        XCTAssertEqual(data, chunk + chunk)
    }

    func testCachingHttpRejectsOversizedDiskCacheEntry() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("linkpoint-caching-http-cap-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let diskCache = DiskByteCache(directory: tempDir, maxBytes: 1024 * 1024)
        let url = try XCTUnwrap(URL(string: "https://cap-test.example/cached-\(UUID().uuidString)"))
        let cachedPayload = Data(repeating: 0x33, count: 2048)
        diskCache.put(key: CachingHttp.keyPrefix + url.absoluteString, data: cachedPayload)

        let session = makeMockSession()
        defer { session.invalidateAndCancel() }
        let cachingHttp = CachingHttp(session: session, diskCache: diskCache)

        do {
            _ = try await cachingHttp.get(url: url, maxResponseBytes: 1024)
            XCTFail("Expected HttpResponseTooLarge for oversized disk cache entry")
        } catch let error as HttpResponseTooLarge {
            XCTAssertEqual(
                error,
                HttpResponseTooLarge(kind: .cached, maxBytes: 1024, declaredLength: 2048)
            )
        }

        let (status, body) = try await cachingHttp.get(url: url, maxResponseBytes: 2048)
        XCTAssertEqual(status, 200)
        XCTAssertEqual(body, cachedPayload)
    }

    // MARK: - CachingHttp Streaming Cap Enforcement

    private func makeCapTestClient(tempDir: URL) -> CachingHttp {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [CapPolicyTestURLProtocol.self]
        let session = URLSession(configuration: config)
        let cache = DiskByteCache(directory: tempDir, maxBytes: 1024 * 1024)
        return CachingHttp(session: session, diskCache: cache, endpointPolicy: .publicOnly)
    }

    func testCachingHttpStreamingAllowsExactCapAndAbortsAtCapPlusOne() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("linkpoint-cap-stream-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let client = makeCapTestClient(tempDir: tempDir)
        let cap = 256
        let exactUrl = try XCTUnwrap(URL(string: "https://sim.example/cap/exact-\(UUID().uuidString)"))
        let overflowUrl = try XCTUnwrap(URL(string: "https://sim.example/cap/overflow-\(UUID().uuidString)"))
        defer {
            CapPolicyTestURLProtocol.unregister(url: exactUrl)
            CapPolicyTestURLProtocol.unregister(url: overflowUrl)
        }

        CapPolicyTestURLProtocol.register(url: exactUrl) { _ in
            CapPolicyTestURLProtocol.StubResponse(
                statusCode: 200,
                headers: [:],
                chunks: [Data(repeating: 0x41, count: 128), Data(repeating: 0x42, count: 128)]
            )
        }
        CapPolicyTestURLProtocol.register(url: overflowUrl) { _ in
            CapPolicyTestURLProtocol.StubResponse(
                statusCode: 200,
                headers: [:],
                chunks: [Data(repeating: 0x41, count: cap), Data([0x43])]
            )
        }

        let exact = try await client.get(url: exactUrl, maxResponseBytes: cap)
        XCTAssertEqual(exact.statusCode, 200)
        XCTAssertEqual(exact.body.count, cap)

        do {
            _ = try await client.get(url: overflowUrl, maxResponseBytes: cap)
            XCTFail("Expected HttpResponseTooLarge at cap + 1")
        } catch let error as HttpResponseTooLarge {
            XCTAssertEqual(error, HttpResponseTooLarge(kind: .streaming, maxBytes: cap))
        }
    }

    func testCachingHttpRejectsDeclaredContentLengthOverCap() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("linkpoint-cap-declared-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let client = makeCapTestClient(tempDir: tempDir)
        let url = try XCTUnwrap(URL(string: "https://sim.example/cap/declared-\(UUID().uuidString)"))
        defer { CapPolicyTestURLProtocol.unregister(url: url) }

        CapPolicyTestURLProtocol.register(url: url) { _ in
            CapPolicyTestURLProtocol.StubResponse(
                statusCode: 200,
                headers: ["Content-Length": "4096"],
                chunks: [Data(repeating: 0x55, count: 4096)]
            )
        }

        do {
            _ = try await client.get(url: url, maxResponseBytes: 1024)
            XCTFail("Expected declared-length rejection")
        } catch let error as HttpResponseTooLarge {
            XCTAssertEqual(
                error,
                HttpResponseTooLarge(kind: .declaredLength, maxBytes: 1024, declaredLength: 4096)
            )
        }
    }

    func testCachingHttpEnforces64KiBErrorCap() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("linkpoint-cap-error-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let client = makeCapTestClient(tempDir: tempDir)
        let exactErrorUrl = try XCTUnwrap(URL(string: "https://sim.example/cap/err64k-\(UUID().uuidString)"))
        let overErrorUrl = try XCTUnwrap(URL(string: "https://sim.example/cap/err64kplus1-\(UUID().uuidString)"))
        defer {
            CapPolicyTestURLProtocol.unregister(url: exactErrorUrl)
            CapPolicyTestURLProtocol.unregister(url: overErrorUrl)
        }

        let errCap = HttpResponseCapPolicy.maxErrorResponseBytes
        CapPolicyTestURLProtocol.register(url: exactErrorUrl) { _ in
            CapPolicyTestURLProtocol.StubResponse(
                statusCode: 500,
                headers: [:],
                chunks: [Data(repeating: 0x45, count: errCap)]
            )
        }
        CapPolicyTestURLProtocol.register(url: overErrorUrl) { _ in
            CapPolicyTestURLProtocol.StubResponse(
                statusCode: 502,
                headers: [:],
                chunks: [Data(repeating: 0x45, count: errCap), Data([0x21])]
            )
        }

        let exact = try await client.get(
            url: exactErrorUrl,
            maxResponseBytes: HttpResponseCapPolicy.defaultMaxResponseBytes
        )
        XCTAssertEqual(exact.statusCode, 500)
        XCTAssertEqual(exact.body.count, errCap)

        do {
            _ = try await client.get(
                url: overErrorUrl,
                maxResponseBytes: HttpResponseCapPolicy.defaultMaxResponseBytes
            )
            XCTFail("Expected 64 KiB error cap rejection")
        } catch let error as HttpResponseTooLarge {
            XCTAssertEqual(error, HttpResponseTooLarge(kind: .streaming, maxBytes: errCap))
        }
    }

    func testCachingHttpRejectsOversizedCachedHit() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("linkpoint-cap-cached-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let client = makeCapTestClient(tempDir: tempDir)
        let url = try XCTUnwrap(URL(string: "https://asset-cdn.example/asset/cached-\(UUID().uuidString)"))
        defer { CapPolicyTestURLProtocol.unregister(url: url) }

        CapPolicyTestURLProtocol.register(url: url) { _ in
            CapPolicyTestURLProtocol.StubResponse(
                statusCode: 200,
                headers: [:],
                chunks: [Data(repeating: 0x7A, count: 512)]
            )
        }

        // First fetch populates disk cache under a 1024-byte cap.
        let initial = try await client.get(url: url, maxResponseBytes: 1024)
        XCTAssertEqual(initial.statusCode, 200)
        XCTAssertEqual(initial.body.count, 512)

        // Second fetch with a tighter 256-byte cap rejects the oversized cached hit.
        do {
            _ = try await client.get(url: url, maxResponseBytes: 256)
            XCTFail("Expected cached-hit cap rejection")
        } catch let error as HttpResponseTooLarge {
            XCTAssertEqual(
                error,
                HttpResponseTooLarge(kind: .cached, maxBytes: 256, declaredLength: 512)
            )
        }
    }

    func testCachingHttpPostOverflowMapsToLoginFailure() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("linkpoint-cap-post-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let client = makeCapTestClient(tempDir: tempDir)
        let url = try XCTUnwrap(URL(string: "https://login.example/cgi-bin/login.cgi?id=\(UUID().uuidString)"))
        defer { CapPolicyTestURLProtocol.unregister(url: url) }

        CapPolicyTestURLProtocol.register(url: url) { _ in
            CapPolicyTestURLProtocol.StubResponse(
                statusCode: 200,
                headers: [:],
                chunks: [Data(repeating: 0x58, count: 1025)]
            )
        }

        do {
            _ = try await client.post(
                url: url,
                body: Data("<methodCall/>".utf8),
                contentType: "text/xml",
                maxResponseBytes: 1024
            )
            XCTFail("Expected POST overflow to throw HttpResponseTooLarge")
        } catch let error as HttpResponseTooLarge {
            let failure = HttpResponseCapPolicy.loginFailure(for: error)
            XCTAssertEqual(failure.code, "response_too_large")
            XCTAssertEqual(failure.reason, "response_too_large")
            XCTAssertFalse(failure.mfaRequired)
            XCTAssertTrue(failure.message.contains("1 KiB"))
        }
    }

    func testHttpDeadlineCountsQueueingBeforeDispatch() throws {
        // No deadline: nil or non-positive interval.
        XCTAssertNil(try HttpDeadlinePolicy.remainingInterval(
            timeoutInterval: nil, startedAt: 100, now: 500
        ))
        XCTAssertNil(try HttpDeadlinePolicy.remainingInterval(
            timeoutInterval: 0, startedAt: 100, now: 500
        ))
        // Queueing counts: 0.25 s spent of a 1 s budget
        // leaves 0.75 s at dispatch, not a fresh 1 s.
        XCTAssertEqual(
            try HttpDeadlinePolicy.remainingInterval(
                timeoutInterval: 1, startedAt: 100, now: 100.25
            ),
            0.75
        )
        // Backwards clock sample never extends the budget.
        XCTAssertEqual(
            try HttpDeadlinePolicy.remainingInterval(
                timeoutInterval: 1, startedAt: 100, now: 99
            ),
            1
        )
        // Budget spent (exactly or past) at dispatch:
        // timed out before any network leg.
        for now in [101.0, 102.5] {
            XCTAssertThrowsError(
                try HttpDeadlinePolicy.remainingInterval(
                    timeoutInterval: 1, startedAt: 100, now: now
                )
            ) {
                XCTAssertEqual(
                    ($0 as? URLError)?.code, .timedOut
                )
            }
        }
    }
}
