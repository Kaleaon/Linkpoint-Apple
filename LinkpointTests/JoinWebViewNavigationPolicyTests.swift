import Foundation
import XCTest
#if canImport(LinkpointCore)
@testable import LinkpointCore
#else
@testable import Linkpoint
#endif

final class JoinWebViewNavigationPolicyTests: XCTestCase {

    // MARK: - HTTPS + Allowed Host Validation

    func testAllowsHttpsOnAllowedRootAndSubdomainHosts() throws {
        let allowed = [
            "https://secondlife.com/",
            "https://join.secondlife.com/",
            "https://a.b.secondlife.com/signup?step=2",
            "https://lindenlab.com/tos",
            "https://www.lindenlab.com/legal/second-life-terms-and-conditions",
            "HTTPS://JOIN.SECONDLIFE.COM/path",
            "https://LindenLab.com/privacy",
        ]

        for raw in allowed {
            let url = try XCTUnwrap(URL(string: raw), "Invalid test URL: \(raw)")
            XCTAssertTrue(
                JoinWebViewNavigationPolicy.isAllowedWebURL(url),
                "Expected HTTPS allowed host to pass: \(raw)"
            )
        }
    }

    func testRejectsHttpAndNonHttpsSchemesWithAllowedHostAuthority() throws {
        let rejected = [
            "http://join.secondlife.com/inert-check",
            "http://secondlife.com/",
            "http://lindenlab.com/tos",
            "HTTP://JOIN.SECONDLIFE.COM/",
            "javascript://secondlife.com/test",
            "javascript:alert(1)",
            "file://secondlife.com/etc/passwd",
            "ftp://join.secondlife.com/file",
            "data:text/html,<h1>spoof</h1>",
            "about:blank",
            "secondlife:///app/floaterjoin/close",
        ]

        for raw in rejected {
            let url = try XCTUnwrap(URL(string: raw), "Invalid test URL: \(raw)")
            XCTAssertFalse(
                JoinWebViewNavigationPolicy.isAllowedWebURL(url),
                "Expected non-HTTPS URL to be rejected: \(raw)"
            )
        }
    }

    func testRejectsLookalikeAndUntrustedHttpsDomains() throws {
        let rejected = [
            "https://secondlife.com.evil.com/",
            "https://lindenlab.com.attacker.test/tos",
            "https://notsecondlife.com/",
            "https://notlindenlab.com/",
            "https://evil-secondlife.com/",
            "https://.secondlife.com/",
            "https://join.secondlife.com@evil.com/",
            "https://example.com/?next=https://join.secondlife.com/",
        ]

        for raw in rejected {
            let url = try XCTUnwrap(URL(string: raw), "Invalid test URL: \(raw)")
            XCTAssertFalse(
                JoinWebViewNavigationPolicy.isAllowedWebURL(url),
                "Expected lookalike/untrusted host to be rejected: \(raw)"
            )
        }
    }

    // MARK: - Main-Frame Bridge Guard

    func testBridgeInterceptionRequiresMainFrameSourceAndTarget() {
        XCTAssertTrue(
            JoinWebViewNavigationPolicy.canInterceptBridge(
                interceptBridge: true,
                sourceFrameIsMainFrame: true,
                targetFrameIsMainFrame: true
            )
        )
        XCTAssertFalse(
            JoinWebViewNavigationPolicy.canInterceptBridge(
                interceptBridge: false,
                sourceFrameIsMainFrame: true,
                targetFrameIsMainFrame: true
            )
        )
        XCTAssertFalse(
            JoinWebViewNavigationPolicy.canInterceptBridge(
                interceptBridge: true,
                sourceFrameIsMainFrame: false,
                targetFrameIsMainFrame: true
            )
        )
        XCTAssertFalse(
            JoinWebViewNavigationPolicy.canInterceptBridge(
                interceptBridge: true,
                sourceFrameIsMainFrame: true,
                targetFrameIsMainFrame: false
            )
        )
        XCTAssertFalse(
            JoinWebViewNavigationPolicy.canInterceptBridge(
                interceptBridge: true,
                sourceFrameIsMainFrame: false,
                targetFrameIsMainFrame: false
            )
        )
        XCTAssertFalse(
            JoinWebViewNavigationPolicy.canInterceptBridge(
                interceptBridge: true,
                sourceFrameIsMainFrame: true,
                targetFrameIsMainFrame: nil
            )
        )
    }

    func testEvaluateNavigationInterceptsMainFrameBridgeAction() throws {
        let bridgeURL = try XCTUnwrap(URL(string: "secondlife:///app/floaterjoin/close"))
        var parseCalls = 0

        let decision = JoinWebViewNavigationPolicy.evaluateNavigation(
            url: bridgeURL,
            interceptBridge: true,
            sourceFrameIsMainFrame: true,
            targetFrameIsMainFrame: true,
            parseBridge: { url in
                parseCalls += 1
                return url.absoluteString.hasPrefix("secondlife:///app/floaterjoin/") ? "close" : nil
            }
        )

        XCTAssertEqual(decision, .interceptBridge("close"))
        XCTAssertEqual(parseCalls, 1)
    }

    func testEvaluateNavigationRejectsSubframeAndBlankTargetBridgeAttemptsWithoutParsing() throws {
        let bridgeURL = try XCTUnwrap(URL(string: "secondlife:///app/floaterjoin/join/alice/secret"))
        let blockedFrames: [(Bool, Bool?)] = [
            (false, false), // subframe navigating itself
            (false, true),  // subframe targeting _top
            (true, false),  // main frame targeting a subframe
            (true, nil),    // target="_blank" (nil targetFrame)
            (false, nil),   // subframe target="_blank"
        ]

        for (sourceIsMain, targetIsMain) in blockedFrames {
            var parseCalls = 0
            let decision = JoinWebViewNavigationPolicy.evaluateNavigation(
                url: bridgeURL,
                interceptBridge: true,
                sourceFrameIsMainFrame: sourceIsMain,
                targetFrameIsMainFrame: targetIsMain,
                parseBridge: { _ in
                    parseCalls += 1
                    return "join"
                }
            )

            XCTAssertEqual(
                decision,
                .cancelBlockedNavigation,
                "Expected bridge URL to be canceled for source=\(sourceIsMain), target=\(String(describing: targetIsMain))"
            )
            XCTAssertEqual(
                parseCalls,
                0,
                "Bridge parser must not be called for non-main-frame navigation"
            )
        }
    }

    func testEvaluateNavigationAllowsHttpsWebAndBlocksHttpOnDocumentAndJoinSheets() throws {
        let httpsURL = try XCTUnwrap(URL(string: "https://lindenlab.com/tos"))
        let httpURL = try XCTUnwrap(URL(string: "http://join.secondlife.com/inert-check"))
        let jsURL = try XCTUnwrap(URL(string: "javascript://secondlife.com/test"))

        for interceptBridge in [true, false] {
            let allowDecision: JoinWebViewNavigationDecision<String> =
                JoinWebViewNavigationPolicy.evaluateNavigation(
                    url: httpsURL,
                    interceptBridge: interceptBridge,
                    sourceFrameIsMainFrame: true,
                    targetFrameIsMainFrame: true,
                    parseBridge: { _ in nil }
                )
            XCTAssertEqual(allowDecision, .allowWebNavigation)

            let httpDecision: JoinWebViewNavigationDecision<String> =
                JoinWebViewNavigationPolicy.evaluateNavigation(
                    url: httpURL,
                    interceptBridge: interceptBridge,
                    sourceFrameIsMainFrame: true,
                    targetFrameIsMainFrame: true,
                    parseBridge: { _ in nil }
                )
            XCTAssertEqual(httpDecision, .cancelBlockedNavigation)

            let jsDecision: JoinWebViewNavigationDecision<String> =
                JoinWebViewNavigationPolicy.evaluateNavigation(
                    url: jsURL,
                    interceptBridge: interceptBridge,
                    sourceFrameIsMainFrame: true,
                    targetFrameIsMainFrame: true,
                    parseBridge: { _ in nil }
                )
            XCTAssertEqual(jsDecision, .cancelBlockedNavigation)
        }
    }
}
