// XCTest goldens for EndpointSecurityPolicy.swift (mirror
// cycle 469, Android PR #296 merge 1cf86c09).
// UNVERIFIED-ON-APPLE: no Xcode on the Linux VM.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class EndpointSecurityPolicyTests: XCTestCase {
    typealias P = EndpointSecurityPolicy

    func testLoopbackLiteralsExactOnly() {
        XCTAssertTrue(P.isLoopbackHost("localhost"))
        XCTAssertTrue(P.isLoopbackHost("127.0.0.1"))
        XCTAssertTrue(P.isLoopbackHost("[::1]"))
        XCTAssertTrue(P.isLoopbackHost("0:0:0:0:0:0:0:1"))
        XCTAssertFalse(P.isLoopbackHost("127.0.0.1.attacker.example"))
        XCTAssertFalse(P.isLoopbackHost("localhost.attacker.example"))
        XCTAssertFalse(P.isLoopbackHost(nil))
    }

    func testDisallowedIpv4Ranges() {
        for host in ["0.1.2.3", "10.0.0.5", "100.64.0.1", "100.127.255.1",
                     "127.0.0.2", "169.254.1.1", "172.16.0.1", "172.31.0.1",
                     "192.168.1.1", "224.0.0.1", "240.0.0.1", "255.255.255.255"] {
            XCTAssertTrue(P.isDisallowedIpv4(P.parseIpv4(host)!), host)
        }
        for host in ["8.8.8.8", "100.63.0.1", "100.128.0.1", "172.32.0.1",
                     "192.169.0.1", "1.1.1.1"] {
            XCTAssertFalse(P.isDisallowedIpv4(P.parseIpv4(host)!), host)
        }
    }

    func testDisallowedIpv6Ranges() {
        for host in ["::", "::1", "::ffff:127.0.0.1", "::ffff:8.8.8.8",
                     "fc00::1", "fd12::1", "fe80::1", "febf::1",
                     "fec0::1", "ff02::1"] {
            XCTAssertTrue(P.isDisallowedIpv6(P.parseIpv6(host)!), host)
        }
        XCTAssertFalse(P.isDisallowedIpv6(P.parseIpv6("2606:4700:4700::1111")!))
        XCTAssertNil(P.parseIpv6("12345::1"))
        XCTAssertNil(P.parseIpv6("1::2::3"))
    }

    func testPublicOnlyBlocksLiteralPrivateAllowLocalPermits() throws {
        XCTAssertThrowsError(try P.publicOnly.validateUrl("https://192.168.1.1/cap"))
        XCTAssertThrowsError(try P.publicOnly.validateUrl("http://127.0.0.1:9000/"))
        XCTAssertThrowsError(try P.publicOnly.validateUrl("https://[::ffff:10.0.0.1]/"))
        XCTAssertNoThrow(try P.allowLocal.validateUrl("http://127.0.0.1:9000/"))
        XCTAssertNoThrow(try P.publicOnly.validateUrl("https://login.agni.lindenlab.com/"))
    }

    func testParseRejectsUserinfoSchemeAndBadPort() {
        XCTAssertThrowsError(try P.parseHttpUrl("https://user:pass@example.com/"))
        XCTAssertThrowsError(try P.parseHttpUrl("ftp://example.com/"))
        XCTAssertThrowsError(try P.parseHttpUrl("https://example.com:99999/"))
        XCTAssertThrowsError(try P.parseHttpUrl(""))
    }

    func testRequireHttpsOrLoopback() throws {
        XCTAssertNoThrow(try P.requireHttpsOrLoopback("https://login.osgrid.org/"))
        XCTAssertNoThrow(try P.requireHttpsOrLoopback("http://127.0.0.1:9000/"))
        XCTAssertThrowsError(try P.requireHttpsOrLoopback("http://login.osgrid.org/"))
        XCTAssertThrowsError(try P.requireHttpsOrLoopback(
            "http://localhost:9000/", allowLoopback: false
        ))
    }

    func testExplicitLocalAndGridPolicy() {
        XCTAssertTrue(P.isExplicitLocalUrl("http://192.168.1.10:9000/"))
        XCTAssertTrue(P.isExplicitLocalUrl("http://localhost:9000/"))
        XCTAssertFalse(P.isExplicitLocalUrl("https://login.osgrid.org/"))
        XCTAssertEqual(P.policyForGrid(key: "local", localKey: "local",
                                       isCustom: false, loginUrl: "https://x.example/"),
                       .allowLocal)
        XCTAssertEqual(P.policyForGrid(key: "custom", localKey: "local",
                                       isCustom: true, loginUrl: "http://10.0.0.9:9000/"),
                       .allowLocal)
        XCTAssertEqual(P.policyForGrid(key: "agni", localKey: "local",
                                       isCustom: false, loginUrl: "http://127.0.0.1:9000/"),
                       .publicOnly)
    }

    func testRedirectHopRules() throws {
        let current = URL(string: "https://login.example.com/cgi-bin/login.cgi")!
        XCTAssertNoThrow(try P.publicOnly.validateRedirectHop(
            method: "GET", current: current, location: "/next"
        ))
        XCTAssertThrowsError(try P.publicOnly.validateRedirectHop(
            method: "GET", current: current, location: "http://login.example.com/next"
        ))
        XCTAssertThrowsError(try P.publicOnly.validateRedirectHop(
            method: "POST", current: current, location: "https://other.example.com/next"
        ))
        XCTAssertNoThrow(try P.publicOnly.validateRedirectHop(
            method: "POST", current: current, location: "https://login.example.com/next"
        ))
        XCTAssertThrowsError(try P.publicOnly.validateRedirectHop(
            method: "GET", current: current, location: "https://169.254.169.254/latest"
        ))
        XCTAssertThrowsError(try P.publicOnly.validateRedirectHop(
            method: "GET", current: current, location: ""
        ))
    }

    func testRedirectDecisionRewriteStripAndBound() throws {
        let current = URL(string: "https://a.example.com/start")!
        let decision = try P.publicOnly.redirectDecision(
            status: 302, method: "POST", current: current,
            location: "https://a.example.com/done", redirectsSoFar: 0
        )
        XCTAssertEqual(decision.nextMethod, "GET")
        XCTAssertTrue(decision.dropBody)
        XCTAssertFalse(decision.stripSensitiveHeaders)
        let cross = try P.publicOnly.redirectDecision(
            status: 307, method: "GET", current: current,
            location: "https://b.example.com/done", redirectsSoFar: 4
        )
        XCTAssertEqual(cross.nextMethod, "GET")
        XCTAssertTrue(cross.stripSensitiveHeaders)
        XCTAssertThrowsError(try P.publicOnly.redirectDecision(
            status: 307, method: "GET", current: current,
            location: "https://b.example.com/done", redirectsSoFar: 5
        ))
        XCTAssertEqual(P.maxRedirects, 5)
        XCTAssertEqual(P.redirectStatuses, [301, 302, 303, 307, 308])
    }

    func testLoginRedirectSameSite() throws {
        XCTAssertNoThrow(try P.validateLoginRedirectTarget(
            initialUrl: "https://login.example.com/",
            candidateUrl: "https://auth.example.com/next"
        ))
        XCTAssertNoThrow(try P.validateLoginRedirectTarget(
            initialUrl: "https://login.example.co.uk/",
            candidateUrl: "https://auth.example.co.uk/next"
        ))
        XCTAssertThrowsError(try P.validateLoginRedirectTarget(
            initialUrl: "https://login.example.com/",
            candidateUrl: "https://login.evil.com/next"
        ))
        XCTAssertThrowsError(try P.validateLoginRedirectTarget(
            initialUrl: "https://login.example.co.uk/",
            candidateUrl: "https://login.other.co.uk/next"
        ))
        XCTAssertThrowsError(try P.validateLoginRedirectTarget(
            initialUrl: "https://login.example.com/",
            candidateUrl: "http://login.example.com/next"
        ))
        XCTAssertNoThrow(try P.validateLoginRedirectTarget(
            initialUrl: "http://127.0.0.1:9000/",
            candidateUrl: "http://127.0.0.1:9000/next"
        ))
    }

    func testSplashHttpsOnlyAndCapsFilter() {
        XCTAssertEqual(P.selectHttpsSplashUrl(
            ["http://www.osgrid.org/welcome", "https://www.osgrid.org/welcome"]
        ),
        "https://www.osgrid.org/welcome")
        XCTAssertEqual(P.selectHttpsSplashUrl([nil, "http://x.example/"]), "")
        XCTAssertTrue(P.shouldBlockSplashNavigation("http://x.example/"))
        XCTAssertFalse(P.shouldBlockSplashNavigation("https://x.example/"))
        let caps = P.publicOnly.filterCapabilityUrls([
            "EventQueueGet": "https://sim.example.com/cap",
            "Bad": "https://192.168.1.1/cap",
            "Worse": "file:///etc/passwd",
        ])
        XCTAssertEqual(caps, ["EventQueueGet": "https://sim.example.com/cap"])
    }

    func testAtsContractPinned() {
        XCTAssertFalse(P.atsAllowsArbitraryLoads)
        XCTAssertTrue(P.atsAllowsLocalNetworking)
    }

    func testTrailingDotAndSubdomainLocalhostBlocked() {
        for host in ["localhost.", "localhost...", "sub.localhost", "sub.localhost.", "127.0.0.1."] {
            XCTAssertTrue(P.isLoopbackHost(host), host)
        }
        XCTAssertFalse(P.isLoopbackHost("notlocalhost"))
        XCTAssertFalse(P.isLoopbackHost("localhost.attacker.example."))

        for url in [
            "https://localhost./",
            "https://sub.localhost/",
            "https://sub.localhost./",
            "https://127.0.0.1./",
            "https://./",
        ] {
            XCTAssertThrowsError(try P.publicOnly.validateUrl(url), url)
        }

        XCTAssertTrue(P.isExplicitLocalUrl("http://localhost.:9000/"))
        XCTAssertTrue(P.isExplicitLocalUrl("http://sub.localhost:9000/"))
        XCTAssertTrue(P.isExplicitLocalUrl("http://127.0.0.1.:9000/"))
        XCTAssertNoThrow(try P.allowLocal.validateUrl("http://localhost.:9000/"))
        XCTAssertNoThrow(try P.allowLocal.validateUrl("http://sub.localhost:9000/"))
    }

    func testAlternateIpv4LiteralsParsedAndBlocked() {
        XCTAssertEqual(P.parseIpv4("127.0.0.1."), [127, 0, 0, 1])
        XCTAssertEqual(P.parseIpv4("127.1"), [127, 0, 0, 1])
        XCTAssertEqual(P.parseIpv4("2130706433"), [127, 0, 0, 1])
        XCTAssertEqual(P.parseIpv4("0x7f000001"), [127, 0, 0, 1])
        XCTAssertEqual(P.parseIpv4("0177.0.0.1"), [127, 0, 0, 1])
        XCTAssertEqual(P.parseIpv4("0x7f.0.0.1"), [127, 0, 0, 1])
        XCTAssertNil(P.parseIpv4("08.0.0.1"))
        XCTAssertNil(P.parseIpv4("127.0.0.256"))

        let blockedHosts = [
            "127.0.0.1.",
            "127.1",
            "2130706433",
            "0x7f000001",
            "0177.0.0.1",
            "08.0.0.1",
            "127.0.0.256",
        ]
        let current = URL(string: "https://login.example.com/start")!
        for host in blockedHosts {
            XCTAssertThrowsError(try P.publicOnly.validateUrl("https://\(host)/"), host)
            XCTAssertThrowsError(try P.publicOnly.validateRedirectHop(
                method: "GET", current: current, location: "https://\(host)/next"
            ), host)
        }

        XCTAssertTrue(P.isExplicitLocalUrl("http://127.1:9000/"))
        XCTAssertTrue(P.isExplicitLocalUrl("http://0177.0.0.1:9000/"))
        XCTAssertNoThrow(try P.publicOnly.validateUrl("https://8.8.8.8/"))
        XCTAssertNoThrow(try P.publicOnly.validateUrl("https://login.agni.lindenlab.com/"))
        XCTAssertNoThrow(try P.allowLocal.validateUrl("http://127.1:9000/"))
    }
}
