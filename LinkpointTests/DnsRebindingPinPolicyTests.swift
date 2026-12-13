// XCTest goldens for DnsRebindingPinPolicy.swift (mirror
// cycle 505, Android PR #369 merge 8f6955cd). No sockets:
// the resolver is injected, exactly like Android's
// EndpointPolicy.withResolver seam.
// UNVERIFIED-ON-APPLE: no Xcode on the Linux VM.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class DnsRebindingPinPolicyTests: XCTestCase {
    typealias P = DnsRebindingPinPolicy

    private func addr(_ bytes: [UInt8]) -> PinnedAddress {
        PinnedAddress(bytes: bytes)!
    }

    /// The PR #369 regression: lookup 1 public, lookup 2
    /// loopback. Planning must resolve exactly once and
    /// pin only the validated public address.
    func testRebindingResolvesOnceAndPinsValidated() throws {
        var lookups = 0
        let policy = P(endpointPolicy: .publicOnly) { _ in
            lookups += 1
            return lookups == 1
                ? [self.addr([192, 0, 2, 1])]
                : [self.addr([127, 0, 0, 1])]
        }
        let plan = try policy.plan(
            url: "http://rebind.example.invalid:8080/probe", method: "GET"
        )
        XCTAssertEqual(lookups, 1)
        XCTAssertEqual(plan.addresses, [addr([192, 0, 2, 1])])
        XCTAssertEqual(plan.peerHost, "rebind.example.invalid")
        XCTAssertEqual(plan.hostHeader, "rebind.example.invalid:8080")
        XCTAssertFalse(P.urlSessionCanPin)
    }

    /// One private address in the answer blocks the hop,
    /// even behind a public first address.
    func testMixedAnswerBlockedWholeHop() {
        let policy = P(endpointPolicy: .publicOnly) { _ in
            [self.addr([8, 8, 8, 8]), self.addr([10, 0, 0, 5])]
        }
        XCTAssertThrowsError(try policy.resolveAndValidate(host: "mixed.example"))
    }

    func testLoopbackLiteralBlockedBeforeResolver() {
        var lookups = 0
        let policy = P(endpointPolicy: .publicOnly) { _ in
            lookups += 1
            return [self.addr([127, 0, 0, 1])]
        }
        XCTAssertThrowsError(try policy.resolveAndValidate(host: "localhost"))
        XCTAssertThrowsError(try policy.resolveAndValidate(host: "[::1]"))
        XCTAssertEqual(lookups, 0)
    }

    func testEmptyAnswerIsUnknownHostAndDuplicatesDeduped() throws {
        let empty = P(endpointPolicy: .allowLocal) { _ in [] }
        XCTAssertThrowsError(try empty.resolveAndValidate(host: "none.example")) {
            XCTAssertEqual($0 as? DnsPinError, .unknownHost("none.example"))
        }
        let dup = P(endpointPolicy: .allowLocal) { _ in
            [self.addr([127, 0, 0, 1]), self.addr([127, 0, 0, 1]),
             self.addr([192, 168, 1, 2])]
        }
        XCTAssertEqual(
            try dup.resolveAndValidate(host: "local.example"),
            [addr([127, 0, 0, 1]), addr([192, 168, 1, 2])]
        )
    }

    func testFallbackOnlyOnConnectFailure() {
        var attempts = PinnedConnectAttempts(addresses: [
            addr([192, 0, 2, 1]), addr([127, 0, 0, 1]),
        ])
        XCTAssertEqual(attempts.current, addr([192, 0, 2, 1]))
        XCTAssertEqual(attempts.recordConnectFailure(), addr([127, 0, 0, 1]))
        attempts.recordConnected()
        // No fall-through after connect: TLS/response
        // failures propagate instead of trying address 3.
        XCTAssertNil(attempts.recordConnectFailure())
        var empty = PinnedConnectAttempts(addresses: [])
        XCTAssertTrue(empty.exhausted)
        XCTAssertNil(empty.recordConnectFailure())
        XCTAssertEqual(
            PinnedConnectAttempts.attemptTimeoutMs(budgetMs: 400, elapsedMs: 450), 0
        )
        XCTAssertEqual(
            PinnedConnectAttempts.attemptTimeoutMs(budgetMs: 400, elapsedMs: 150), 250
        )
    }

    func testHostHeaderVectors() {
        XCTAssertEqual(P.formatHostHeader(host: "example.org", port: 80, isHttps: false),
                       "example.org")
        XCTAssertEqual(P.formatHostHeader(host: "example.org", port: 443, isHttps: true),
                       "example.org")
        XCTAssertEqual(P.formatHostHeader(host: "example.org", port: 8080, isHttps: false),
                       "example.org:8080")
        XCTAssertEqual(P.formatHostHeader(host: "example.org", port: 443, isHttps: false),
                       "example.org:443")
        XCTAssertEqual(P.formatHostHeader(host: "[::1]", port: 80, isHttps: false), "[::1]")
        XCTAssertEqual(P.formatHostHeader(host: "::1", port: 443, isHttps: true), "[::1]")
        XCTAssertEqual(P.formatHostHeader(host: "[::1]", port: 8443, isHttps: true),
                       "[::1]:8443")
    }

    func testTlsNamesAndManagedHeaders() throws {
        let policy = P(endpointPolicy: .publicOnly) { _ in [self.addr([8, 8, 4, 4])] }
        let named = try policy.plan(
            url: "https://caps.example/path?q=1", method: "POST",
            headers: [("Host", "evil.example"), ("Content-Length", "999"),
                      ("Authorization", "Bearer x")],
            hasBody: true
        )
        XCTAssertEqual(named.tlsServerName, "caps.example")
        XCTAssertEqual(named.verificationHost, "caps.example")
        XCTAssertEqual(named.pathAndQuery, "/path?q=1")
        XCTAssertEqual(named.headers.map(\.name), ["Authorization"])
        XCTAssertTrue(named.sendContentLength)
        XCTAssertEqual(named.contentType, "application/octet-stream")

        let literal = try policy.plan(url: "https://8.8.8.8/", method: "GET")
        XCTAssertNil(literal.tlsServerName)
        XCTAssertEqual(literal.verificationHost, "8.8.8.8")
        XCTAssertFalse(literal.sendContentLength)
    }

    func testHeaderInjectionRejected() {
        let policy = P(endpointPolicy: .allowLocal) { _ in [self.addr([127, 0, 0, 1])] }
        XCTAssertThrowsError(try policy.plan(
            url: "http://127.0.0.1/", method: "GET",
            headers: [("X-Test", "ok\r\nInjected: 1")]
        ))
        XCTAssertThrowsError(try policy.plan(
            url: "http://127.0.0.1/", method: "GET\r\nInjected"
        ))
    }

    func testRedirectOncePerHopStripsSecretsConvertsPost() throws {
        var counts: [String: Int] = [:]
        let policy = P(endpointPolicy: .allowLocal) { host in
            counts[host, default: 0] += 1
            return [self.addr([127, 0, 0, 1])]
        }
        let current = URL(string: "http://hop1.example:9000/start")!
        let hop = try policy.redirectPlan(
            status: 302, method: "GET", current: current,
            location: "http://hop2.example:9000/final", redirectsSoFar: 0,
            headers: [("Authorization", "Bearer x"), ("Cookie", "sid=abc"),
                      ("X-Keep", "1")]
        )
        XCTAssertEqual(counts["hop2.example"], 1)
        XCTAssertEqual(hop?.stripSensitiveHeaders, true)
        XCTAssertEqual(hop?.plan.headers.map(\.name), ["X-Keep"])
        XCTAssertEqual(hop?.plan.hostHeader, "hop2.example:9000")

        // Same-host 302 POST -> GET, body dropped.
        let post = try policy.redirectPlan(
            status: 302, method: "POST", current: current,
            location: "/final", redirectsSoFar: 0, hasBody: true
        )
        XCTAssertEqual(post?.plan.method, "GET")
        XCTAssertEqual(post?.dropBody, true)
        XCTAssertEqual(post?.plan.sendContentLength, false)

        // 303 keeps HEAD (Android defect not copied).
        let head = try policy.redirectPlan(
            status: 303, method: "HEAD", current: current,
            location: "/final", redirectsSoFar: 0
        )
        XCTAssertEqual(head?.plan.method, "HEAD")
    }

    func testRedirectFinalAndLimit() throws {
        let policy = P(endpointPolicy: .allowLocal) { _ in [self.addr([127, 0, 0, 1])] }
        let current = URL(string: "http://hop.example/loop")!
        XCTAssertNil(try policy.redirectPlan(
            status: 200, method: "GET", current: current,
            location: "/x", redirectsSoFar: 0
        ))
        XCTAssertNil(try policy.redirectPlan(
            status: 302, method: "GET", current: current,
            location: "  ", redirectsSoFar: 0
        ))
        XCTAssertThrowsError(try policy.redirectPlan(
            status: 302, method: "GET", current: current,
            location: "/loop", redirectsSoFar: P.maxRedirects
        ))
    }

    func testInformationalAndBodyKind() throws {
        XCTAssertTrue(P.isInformational(status: 100))
        XCTAssertTrue(P.isInformational(status: 103))
        XCTAssertFalse(P.isInformational(status: 101))
        XCTAssertFalse(P.isInformational(status: 200))
        XCTAssertEqual(
            try P.bodyKind(method: "HEAD", status: 200,
                           headers: ["Content-Length": "12345"]), .empty
        )
        XCTAssertEqual(try P.bodyKind(method: "GET", status: 204, headers: [:]), .empty)
        XCTAssertEqual(try P.bodyKind(method: "GET", status: 304, headers: [:]), .empty)
        XCTAssertEqual(
            try P.bodyKind(method: "GET", status: 200,
                           headers: ["Transfer-Encoding": "chunked"]), .chunked
        )
        XCTAssertEqual(
            try P.bodyKind(method: "GET", status: 200,
                           headers: ["content-length": "42"]), .fixedLength(42)
        )
        XCTAssertEqual(try P.bodyKind(method: "GET", status: 200, headers: [:]),
                       .untilClose)
        XCTAssertThrowsError(try P.bodyKind(
            method: "GET", status: 200, headers: ["Content-Length": "-1"]
        ))
    }
}
