import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

// Mirror cycle 588 (iOS): production transport boundary.
// Android PR #756 merge 2ece76dc relocated the fake AIS
// transport and the legacy UrlConnection HTTP stack out
// of production; these vectors pin the iOS translation.

final class ProductionTransportBoundaryPolicyTests: XCTestCase {
    private func decl(
        _ name: String,
        _ kind: TransportKind,
        _ target: TransportTarget
    ) -> TransportDeclaration {
        TransportDeclaration(name: name, kind: kind, target: target)
    }

    func testLiveTransportsAllowedInAppTarget() {
        for (name, kind) in [
            ("UrlSessionHttp", TransportKind.liveHttpStack),
            ("HttpAisTransport", TransportKind.liveAisBridge),
            ("CachingHttp", TransportKind.cachingWrapper),
        ] {
            XCTAssertTrue(
                ProductionTransportBoundaryPolicy
                    .decision(for: decl(name, kind, .app))
                    .isAllowed, name
            )
        }
    }

    func testDoublesForbiddenInAppTarget() {
        for (name, kind) in [
            ("FakeAisTransport", TransportKind.fakeAis),
            ("MockHttp", TransportKind.mockHttp),
            ("LegacyRawSocketHttp", TransportKind.legacyRawSocketHttp),
        ] {
            XCTAssertFalse(
                ProductionTransportBoundaryPolicy
                    .decision(for: decl(name, kind, .app))
                    .isAllowed, name
            )
        }
    }

    func testDoublesAllowedInTestsWithHonestNames() {
        XCTAssertTrue(
            ProductionTransportBoundaryPolicy.decision(
                for: decl("FakeAisTransport", .fakeAis, .tests)
            ).isAllowed
        )
        XCTAssertTrue(
            ProductionTransportBoundaryPolicy.decision(
                for: decl("StubHttp", .mockHttp, .tests)
            ).isAllowed
        )
    }

    func testFakeNamedForLiveStackRejected() {
        // The Android defect: OkHttpAisTransport was a
        // closure double wearing a live stack's name.
        XCTAssertFalse(
            ProductionTransportBoundaryPolicy.decision(
                for: decl("OkHttpAisTransport", .fakeAis, .tests)
            ).isAllowed
        )
        XCTAssertFalse(
            ProductionTransportBoundaryPolicy.decision(
                for: decl("UrlSessionAisTransport", .fakeAis, .tests)
            ).isAllowed
        )
    }

    func testProductionTypeWithDoubleNameRejected() {
        XCTAssertFalse(
            ProductionTransportBoundaryPolicy.decision(
                for: decl("FakeHttp", .liveHttpStack, .app)
            ).isAllowed
        )
    }

    func testEmptyNameRejected() {
        XCTAssertFalse(
            ProductionTransportBoundaryPolicy.decision(
                for: decl("  ", .liveHttpStack, .app)
            ).isAllowed
        )
    }

    func testSingleProductionStackRule() {
        let ok = [
            decl("UrlSessionHttp", .liveHttpStack, .app),
            decl("HttpAisTransport", .liveAisBridge, .app),
            decl("CachingHttp", .cachingWrapper, .app),
            decl("FakeAisTransport", .fakeAis, .tests),
        ]
        XCTAssertEqual(
            ProductionTransportBoundaryPolicy.violations(in: ok),
            []
        )
        let twoStacks = ok + [
            decl("LegacyRawSocketHttp", .legacyRawSocketHttp, .app),
        ]
        let found = ProductionTransportBoundaryPolicy
            .violations(in: twoStacks)
        XCTAssertTrue(found.contains {
            $0.contains("exactly one production stack")
        }, "\(found)")
    }

    func testViolationsDeterministicAndSorted() {
        let manifest = [
            decl("MockHttp", .mockHttp, .app),
            decl("FakeAisTransport", .fakeAis, .app),
        ]
        let first = ProductionTransportBoundaryPolicy
            .violations(in: manifest)
        let second = ProductionTransportBoundaryPolicy
            .violations(in: Array(manifest.reversed()))
        XCTAssertEqual(first, second)
        XCTAssertEqual(first, first.sorted())
        XCTAssertEqual(first.count, 2)
    }

    func testEndpointPolicySubjectsAreLiveOnly() {
        for kind in TransportKind.allCases {
            XCTAssertEqual(
                ProductionTransportBoundaryPolicy
                    .isEndpointPolicySubject(kind),
                kind.isLive, kind.rawValue
            )
        }
    }

    func testAisOutcomeMapping() {
        let p = ProductionTransportBoundaryPolicy.self
        XCTAssertEqual(
            p.aisOutcome(status: 200, headers: [:]),
            .success(status: 200)
        )
        XCTAssertEqual(
            p.aisOutcome(status: 204, headers: [:]),
            .success(status: 204)
        )
        XCTAssertEqual(
            p.aisOutcome(status: 405, headers: [:]),
            .capabilityUnavailable(status: 405)
        )
        XCTAssertEqual(
            p.aisOutcome(status: 501, headers: [:]),
            .capabilityUnavailable(status: 501)
        )
        XCTAssertEqual(
            p.aisOutcome(status: 404, headers: [:]),
            .httpError(status: 404, retryAfterSeconds: nil)
        )
        XCTAssertEqual(
            p.aisOutcome(
                status: 429, headers: ["Retry-After": "30"]
            ),
            .httpError(status: 429, retryAfterSeconds: 30)
        )
    }

    func testRetryAfterParsingBounds() {
        let p = ProductionTransportBoundaryPolicy.self
        XCTAssertEqual(
            p.retryAfterSeconds(headers: ["retry-after": " 5 "]), 5
        )
        XCTAssertEqual(
            p.retryAfterSeconds(headers: ["RETRY-AFTER": "99999999"]),
            ProductionTransportBoundaryPolicy.maxRetryAfterSeconds
        )
        XCTAssertNil(p.retryAfterSeconds(headers: [:]))
        XCTAssertNil(
            p.retryAfterSeconds(headers: ["Retry-After": "-3"])
        )
        XCTAssertNil(
            p.retryAfterSeconds(
                headers: ["Retry-After": "Wed, 21 Oct 2026 07:28:00 GMT"]
            )
        )
        XCTAssertNil(
            p.retryAfterSeconds(headers: ["Retry-After": "soon"])
        )
    }

    func testIosProductionPlanConstants() {
        XCTAssertEqual(
            ProductionTransportBoundaryPolicy.productionStackName,
            "URLSession (ephemeral)"
        )
        XCTAssertTrue(
            ProductionTransportBoundaryPolicy
                .requiresAppTransportSecurity
        )
        XCTAssertTrue(
            ProductionTransportBoundaryPolicy
                .lanGridNeedsLocalNetworkPrompt
        )
        XCTAssertFalse(
            ProductionTransportBoundaryPolicy
                .claimsNetworkEntitlement
        )
        XCTAssertEqual(
            ProductionTransportBoundaryPolicy.retryTouchTargetPt, 44
        )
        XCTAssertEqual(
            ProductionTransportBoundaryPolicy.aisTimeoutSeconds, 30
        )
    }
}
