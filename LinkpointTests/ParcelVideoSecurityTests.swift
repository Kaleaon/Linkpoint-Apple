// ParcelVideoSecurityTests.swift — Pure-Swift unit tests for parcel video
// redirect validation, HLS manifest URI validation/rewriting, and preflight
// resolution against EndpointSecurityPolicy and user blockedDomains.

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

private struct ParcelVideoMockResponse {
    let statusCode: Int
    let headers: [String: String]
    let body: Data

    init(
        statusCode: Int,
        headers: [String: String] = [:],
        body: Data = Data()
    ) {
        self.statusCode = statusCode
        self.headers = headers
        self.body = body
    }
}

private final class ParcelVideoMockURLProtocol: URLProtocol {
    private static let lock = NSLock()
    private static var stubs: [String: ParcelVideoMockResponse] = [:]

    static func register(
        url: URL,
        method: String? = nil,
        response: ParcelVideoMockResponse
    ) {
        lock.lock()
        stubs[key(url: url, method: method)] = response
        lock.unlock()
    }

    static func reset() {
        lock.lock()
        stubs.removeAll()
        lock.unlock()
    }

    private static func key(url: URL, method: String?) -> String {
        if let method {
            return "\(method.uppercased())|\(url.absoluteString)"
        }
        return "*|\(url.absoluteString)"
    }

    private static func stub(for request: URLRequest) -> ParcelVideoMockResponse? {
        guard let url = request.url else { return nil }
        let method = (request.httpMethod ?? "GET").uppercased()
        lock.lock()
        defer { lock.unlock() }
        return stubs[key(url: url, method: method)] ?? stubs[key(url: url, method: nil)]
    }

    override static func canInit(with request: URLRequest) -> Bool {
        stub(for: request) != nil
    }

    override static func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let url = request.url, let stub = Self.stub(for: request) else {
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

        if EndpointSecurityPolicy.redirectStatuses.contains(stub.statusCode),
           let location = stub.headers["Location"] ?? stub.headers["location"],
           let nextUrl = URL(string: location, relativeTo: url)?.absoluteURL {
            var nextRequest = URLRequest(url: nextUrl)
            nextRequest.httpMethod = request.httpMethod
            client?.urlProtocol(self, wasRedirectedTo: nextRequest, redirectResponse: response)
            return
        }

        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if !stub.body.isEmpty, (request.httpMethod ?? "GET").uppercased() != "HEAD" {
            client?.urlProtocol(self, didLoad: stub.body)
        }
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

final class ParcelVideoSecurityTests: XCTestCase {
    override func tearDown() {
        ParcelVideoMockURLProtocol.reset()
        super.tearDown()
    }

    private func makeMockSession(policy: EndpointSecurityPolicy = .publicOnly) -> URLSession {
        let config = EndpointPolicySessionFactory.makeEphemeralConfiguration(
            timeoutIntervalForRequest: 5,
            timeoutIntervalForResource: 10
        )
        config.protocolClasses = [ParcelVideoMockURLProtocol.self]
        return EndpointPolicySessionFactory.makeSession(configuration: config, policy: policy)
    }

    // MARK: - Media URL & Custom Scheme Validation

    func testValidateMediaUrlAllowsPublicHttpsAndBlocksHttpUserinfoPrivateAndBlockedDomains() throws {
        let allowed = try ParcelVideoUrlGuard.validateMediaUrl(
            "https://cdn.example.com/live/stream.m3u8",
            policy: .publicOnly,
            blockedDomains: ["ads.example.net"]
        )
        XCTAssertEqual(allowed.host, "cdn.example.com")

        XCTAssertThrowsError(
            try ParcelVideoUrlGuard.validateMediaUrl(
                "http://cdn.example.com/movies/intro.mp4",
                policy: .publicOnly,
                blockedDomains: []
            )
        ) { error in
            XCTAssertEqual(error as? ParcelVideoValidationError, .insecureScheme("http"))
        }

        XCTAssertThrowsError(
            try ParcelVideoUrlGuard.validateMediaUrl(
                "https://user:pass@cdn.example.com/movies/intro.mp4",
                policy: .publicOnly,
                blockedDomains: []
            )
        ) { error in
            XCTAssertEqual(error as? ParcelVideoValidationError, .embeddedUserinfo)
        }

        for privateUrl in [
            "https://127.0.0.1/internal.mp4",
            "https://localhost/internal.mp4",
            "https://[::1]/internal.mp4",
            "https://10.0.0.5/internal.mp4",
            "https://172.16.0.10/internal.mp4",
            "https://192.168.1.25/internal.mp4",
        ] {
            XCTAssertThrowsError(
                try ParcelVideoUrlGuard.validateMediaUrl(
                    privateUrl,
                    policy: .publicOnly,
                    blockedDomains: []
                ),
                "Expected publicOnly to block \(privateUrl)"
            )
        }

        XCTAssertThrowsError(
            try ParcelVideoUrlGuard.validateMediaUrl(
                "https://video.blocked.example/clip.mp4",
                policy: .publicOnly,
                blockedDomains: ["*.blocked.example"]
            )
        ) { error in
            XCTAssertEqual(error as? ParcelVideoValidationError, .blockedDomain(host: "video.blocked.example"))
        }

        // Under .allowLocal, HTTPS loopback is allowed, while HTTP and blockedDomains stay blocked.
        let localAllowed = try ParcelVideoUrlGuard.validateMediaUrl(
            "https://127.0.0.1/local.m3u8",
            policy: .allowLocal,
            blockedDomains: []
        )
        XCTAssertEqual(localAllowed.host, "127.0.0.1")

        XCTAssertThrowsError(
            try ParcelVideoUrlGuard.validateMediaUrl(
                "http://127.0.0.1/local.m3u8",
                policy: .allowLocal,
                blockedDomains: []
            )
        ) { error in
            XCTAssertEqual(error as? ParcelVideoValidationError, .insecureScheme("http"))
        }
    }

    func testCustomSchemeRoundTripOnlyAcceptsHttps() throws {
        let httpsUrl = try XCTUnwrap(URL(string: "https://cdn.example.com/live/master.m3u8?token=abc"))
        let customUrl = try XCTUnwrap(ParcelVideoUrlGuard.customSchemeUrl(for: httpsUrl))
        XCTAssertEqual(customUrl.scheme, ParcelVideoUrlGuard.customScheme)
        XCTAssertEqual(ParcelVideoUrlGuard.httpsUrl(from: customUrl), httpsUrl)

        let httpUrl = try XCTUnwrap(URL(string: "http://cdn.example.com/live/master.m3u8"))
        XCTAssertNil(ParcelVideoUrlGuard.customSchemeUrl(for: httpUrl))
        XCTAssertNil(ParcelVideoUrlGuard.httpsUrl(from: httpsUrl))
    }

    // MARK: - Redirect Preflight Validation

    func testPreflightFollowsPublicHttpsRedirectAndReturnsFinalVerifiedHost() async throws {
        let originUrl = try XCTUnwrap(URL(string: "https://origin.example.com/watch/intro.mp4"))
        let finalUrl = try XCTUnwrap(URL(string: "https://edge-cdn.example.org/streams/intro.mp4"))

        ParcelVideoMockURLProtocol.register(
            url: originUrl,
            response: ParcelVideoMockResponse(
                statusCode: 302,
                headers: ["Location": finalUrl.absoluteString]
            )
        )
        ParcelVideoMockURLProtocol.register(
            url: finalUrl,
            response: ParcelVideoMockResponse(
                statusCode: 200,
                headers: ["Content-Type": "video/mp4", "Content-Length": "1024"]
            )
        )

        let session = makeMockSession(policy: .publicOnly)
        defer { session.invalidateAndCancel() }

        let result = try await ParcelVideoPreflightResolver.resolve(
            url: originUrl,
            policy: .publicOnly,
            blockedDomains: [],
            session: session
        )
        XCTAssertEqual(result.finalUrl, finalUrl)
        XCTAssertEqual(result.verifiedHost, "edge-cdn.example.org")
    }

    func testPreflightBlocksHttpsToHttpDowngradeRedirect() async throws {
        let originUrl = try XCTUnwrap(URL(string: "https://origin.example.com/watch/downgrade.mp4"))
        let httpTarget = "http://cdn.example.com/streams/downgrade.mp4"

        ParcelVideoMockURLProtocol.register(
            url: originUrl,
            response: ParcelVideoMockResponse(
                statusCode: 302,
                headers: ["Location": httpTarget]
            )
        )

        let session = makeMockSession(policy: .publicOnly)
        defer { session.invalidateAndCancel() }

        do {
            _ = try await ParcelVideoPreflightResolver.resolve(
                url: originUrl,
                policy: .publicOnly,
                blockedDomains: [],
                session: session
            )
            XCTFail("Expected HTTPS-to-HTTP downgrade redirect to be blocked")
        } catch let error as ParcelVideoValidationError {
            XCTAssertTrue(
                error.message.lowercased().contains("downgrade") || error.message.lowercased().contains("https"),
                "Unexpected error message: \(error.message)"
            )
        }
    }

    func testPreflightBlocksRedirectToLoopbackAndRfc1918Addresses() async throws {
        let targets = [
            "https://127.0.0.1/secret.mp4",
            "http://127.0.0.1/secret.mp4",
            "https://10.0.0.1/lan.mp4",
            "https://172.16.4.8/lan.mp4",
            "https://192.168.1.50/lan.mp4",
        ]

        for (index, target) in targets.enumerated() {
            let originUrl = try XCTUnwrap(URL(string: "https://origin.example.com/redirect-\(index).mp4"))
            ParcelVideoMockURLProtocol.register(
                url: originUrl,
                response: ParcelVideoMockResponse(
                    statusCode: 302,
                    headers: ["Location": target]
                )
            )

            let session = makeMockSession(policy: .publicOnly)
            defer { session.invalidateAndCancel() }

            do {
                _ = try await ParcelVideoPreflightResolver.resolve(
                    url: originUrl,
                    policy: .publicOnly,
                    blockedDomains: [],
                    session: session
                )
                XCTFail("Expected redirect to \(target) to be blocked")
            } catch is ParcelVideoValidationError {
                // Expected
            }
        }
    }

    func testPreflightBlocksRedirectToBlockedDomain() async throws {
        let originUrl = try XCTUnwrap(URL(string: "https://origin.example.com/redirect-blocked.mp4"))
        let blockedTarget = "https://tracker.evil.example/video.mp4"

        ParcelVideoMockURLProtocol.register(
            url: originUrl,
            response: ParcelVideoMockResponse(
                statusCode: 302,
                headers: ["Location": blockedTarget]
            )
        )

        let session = makeMockSession(policy: .publicOnly)
        defer { session.invalidateAndCancel() }

        do {
            _ = try await ParcelVideoPreflightResolver.resolve(
                url: originUrl,
                policy: .publicOnly,
                blockedDomains: ["*.evil.example"],
                session: session
            )
            XCTFail("Expected redirect to blocked domain to be rejected")
        } catch let error as ParcelVideoValidationError {
            XCTAssertEqual(error, .blockedDomain(host: "tracker.evil.example"))
        }
    }

    func testPreflightBlocksExcessiveRedirectChain() async throws {
        for hop in 0 ... EndpointSecurityPolicy.maxRedirects {
            let current = try XCTUnwrap(URL(string: "https://hop\(hop).example.com/video.mp4"))
            let next = "https://hop\(hop + 1).example.com/video.mp4"
            ParcelVideoMockURLProtocol.register(
                url: current,
                response: ParcelVideoMockResponse(
                    statusCode: 302,
                    headers: ["Location": next]
                )
            )
        }
        let finalUrl = try XCTUnwrap(URL(string: "https://hop\(EndpointSecurityPolicy.maxRedirects + 1).example.com/video.mp4"))
        ParcelVideoMockURLProtocol.register(
            url: finalUrl,
            response: ParcelVideoMockResponse(statusCode: 200)
        )

        let startUrl = try XCTUnwrap(URL(string: "https://hop0.example.com/video.mp4"))
        let session = makeMockSession(policy: .publicOnly)
        defer { session.invalidateAndCancel() }

        do {
            _ = try await ParcelVideoPreflightResolver.resolve(
                url: startUrl,
                policy: .publicOnly,
                blockedDomains: [],
                session: session
            )
            XCTFail("Expected redirect chain exceeding maxRedirects to be blocked")
        } catch let error as ParcelVideoValidationError {
            XCTAssertEqual(error, .tooManyRedirects(max: EndpointSecurityPolicy.maxRedirects))
        }
    }

    // MARK: - HLS Manifest Validation & Rewriting

    func testValidateAndRewriteHlsManifestRewritesValidRelativeAndAbsoluteUris() throws {
        let baseUrl = try XCTUnwrap(URL(string: "https://cdn.example.com/live/master.m3u8"))
        let manifest = """
        #EXTM3U
        #EXT-X-VERSION:7
        #EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="audio",NAME="English, HQ",URI="audio/en.m3u8"
        #EXT-X-KEY:METHOD=AES-128,URI="/keys/stream.key",IV=0x00000001
        #EXT-X-MAP:URI="https://media.example.org/init.mp4"
        #EXT-X-KEY:METHOD=NONE
        #EXT-X-STREAM-INF:BANDWIDTH=1280000
        variants/high.m3u8
        #EXTINF:6.0,
        https://segments.example.org/seg0.ts
        """

        let rewritten = try ParcelVideoUrlGuard.validateAndRewriteHlsManifest(
            manifest,
            baseUrl: baseUrl,
            policy: .publicOnly,
            blockedDomains: ["blocked.example.net"],
            rewriteToCustomScheme: true
        )

        XCTAssertTrue(rewritten.contains(#"URI="linkpoint-parcel-video://cdn.example.com/live/audio/en.m3u8""#))
        XCTAssertTrue(rewritten.contains(#"URI="linkpoint-parcel-video://cdn.example.com/keys/stream.key""#))
        XCTAssertTrue(rewritten.contains(#"URI="linkpoint-parcel-video://media.example.org/init.mp4""#))
        XCTAssertTrue(rewritten.contains("linkpoint-parcel-video://cdn.example.com/live/variants/high.m3u8"))
        XCTAssertTrue(rewritten.contains("linkpoint-parcel-video://segments.example.org/seg0.ts"))
        XCTAssertTrue(rewritten.contains("#EXT-X-KEY:METHOD=NONE"))
    }

    func testHlsManifestBlocksLoopbackSegmentUri() throws {
        let baseUrl = try XCTUnwrap(URL(string: "https://cdn.example.com/live/index.m3u8"))
        let manifest = """
        #EXTM3U
        #EXTINF:4.0,
        https://127.0.0.1/internal/seg0.ts
        """

        XCTAssertThrowsError(
            try ParcelVideoUrlGuard.validateAndRewriteHlsManifest(
                manifest,
                baseUrl: baseUrl,
                policy: .publicOnly,
                blockedDomains: []
            )
        )
    }

    func testHlsManifestBlocksRfc1918KeyUri() throws {
        let baseUrl = try XCTUnwrap(URL(string: "https://cdn.example.com/live/index.m3u8"))
        let manifest = """
        #EXTM3U
        #EXT-X-KEY:METHOD=AES-128,URI="https://192.168.1.1/key.bin"
        #EXTINF:4.0,
        seg0.ts
        """

        XCTAssertThrowsError(
            try ParcelVideoUrlGuard.validateAndRewriteHlsManifest(
                manifest,
                baseUrl: baseUrl,
                policy: .publicOnly,
                blockedDomains: []
            )
        )
    }

    func testHlsManifestBlocksCleartextHttpMapAndProtocolRelativePrivateUri() throws {
        let baseUrl = try XCTUnwrap(URL(string: "https://cdn.example.com/live/index.m3u8"))

        let httpMapManifest = """
        #EXTM3U
        #EXT-X-MAP:URI="http://cdn.example.com/live/init.mp4"
        #EXTINF:4.0,
        seg0.ts
        """
        XCTAssertThrowsError(
            try ParcelVideoUrlGuard.validateAndRewriteHlsManifest(
                httpMapManifest,
                baseUrl: baseUrl,
                policy: .publicOnly,
                blockedDomains: []
            )
        ) { error in
            XCTAssertEqual(error as? ParcelVideoValidationError, .insecureScheme("http"))
        }

        let protocolRelativePrivateManifest = """
        #EXTM3U
        #EXTINF:4.0,
        //10.0.0.2/seg0.ts
        """
        XCTAssertThrowsError(
            try ParcelVideoUrlGuard.validateAndRewriteHlsManifest(
                protocolRelativePrivateManifest,
                baseUrl: baseUrl,
                policy: .publicOnly,
                blockedDomains: []
            )
        )
    }

    func testHlsManifestBlocksDomainInBlockedDomainsForKeyMediaAndSegment() throws {
        let baseUrl = try XCTUnwrap(URL(string: "https://cdn.example.com/live/index.m3u8"))
        let blocked = ["evil.example", "*.tracker.example"]

        let blockedKeyManifest = """
        #EXTM3U
        #EXT-X-KEY:METHOD=AES-128,URI="https://evil.example/key.bin"
        #EXTINF:4.0,
        seg0.ts
        """
        XCTAssertThrowsError(
            try ParcelVideoUrlGuard.validateAndRewriteHlsManifest(
                blockedKeyManifest,
                baseUrl: baseUrl,
                policy: .publicOnly,
                blockedDomains: blocked
            )
        ) { error in
            XCTAssertEqual(error as? ParcelVideoValidationError, .blockedDomain(host: "evil.example"))
        }

        let blockedMediaManifest = """
        #EXTM3U
        #EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",NAME="Audio",URI="https://sub.tracker.example/audio.m3u8"
        """
        XCTAssertThrowsError(
            try ParcelVideoUrlGuard.validateAndRewriteHlsManifest(
                blockedMediaManifest,
                baseUrl: baseUrl,
                policy: .publicOnly,
                blockedDomains: blocked
            )
        ) { error in
            XCTAssertEqual(error as? ParcelVideoValidationError, .blockedDomain(host: "sub.tracker.example"))
        }

        let blockedSegmentManifest = """
        #EXTM3U
        #EXTINF:4.0,
        https://evil.example/seg0.ts
        """
        XCTAssertThrowsError(
            try ParcelVideoUrlGuard.validateAndRewriteHlsManifest(
                blockedSegmentManifest,
                baseUrl: baseUrl,
                policy: .publicOnly,
                blockedDomains: blocked
            )
        ) { error in
            XCTAssertEqual(error as? ParcelVideoValidationError, .blockedDomain(host: "evil.example"))
        }
    }

    func testHlsManifestEnforcesMaxPlaylistByteCap() throws {
        let baseUrl = try XCTUnwrap(URL(string: "https://cdn.example.com/live/huge.m3u8"))
        let oversized = "#EXTM3U\n" + String(repeating: "a", count: ParcelVideoUrlGuard.maxPlaylistBytes + 1)

        XCTAssertThrowsError(
            try ParcelVideoUrlGuard.validateAndRewriteHlsManifest(
                oversized,
                baseUrl: baseUrl,
                policy: .publicOnly,
                blockedDomains: []
            )
        ) { error in
            XCTAssertEqual(
                error as? ParcelVideoValidationError,
                .playlistTooLarge(maxBytes: ParcelVideoUrlGuard.maxPlaylistBytes)
            )
        }
    }
}
