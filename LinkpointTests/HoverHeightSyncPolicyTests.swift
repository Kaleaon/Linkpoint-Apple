// Mirror cycle 496 (iOS): Android PR #232 hover single
// source + AgentPreferences sync. Behaviour tests only;
// UNVERIFIED-ON-APPLE, Appetize owed.
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class HoverHeightSyncPolicyTests: XCTestCase {
    typealias P = HoverHeightSyncPolicy

    func testClampAndRejectNonFinite() {
        XCTAssertEqual(P.clampedHover(0.25), 0.25)
        XCTAssertEqual(P.clampedHover(2.0), 2.0)
        XCTAssertEqual(P.clampedHover(-2.0), -2.0)
        XCTAssertEqual(P.clampedHover(3.0), 3.0)
        XCTAssertEqual(P.clampedHover(-3.0), -3.0)
        XCTAssertEqual(P.clampedHover(4.5), 3.0)
        XCTAssertEqual(P.clampedHover(-4.5), -3.0)
        XCTAssertNil(P.clampedHover(.nan))
        XCTAssertNil(P.clampedHover(.infinity))
        XCTAssertNil(P.clampedHover(-.infinity))
    }

    func testResolvedHoverSingleSource() {
        XCTAssertEqual(P.resolvedHover(hoverZ: 0.3), 0.3)
        XCTAssertEqual(P.resolvedHover(hoverZ: 2.75), 2.75)
        XCTAssertEqual(P.resolvedHover(hoverZ: -2.75), -2.75)
        XCTAssertEqual(P.resolvedHover(hoverZ: 5), 3.0)
        XCTAssertEqual(P.resolvedHover(hoverZ: -5), -3.0)
        XCTAssertEqual(P.resolvedHover(hoverZ: .nan), 0)
        XCTAssertEqual(P.resolvedHover(hoverZ: .infinity), 0)
    }

    func testPayloadShape() {
        let body = P.agentPreferencesPayload(hoverMetres: 0.25)
        XCTAssertNotNil(body)
        XCTAssertTrue(body!.contains("<key>hover_height</key>"))
        XCTAssertTrue(body!.contains("<real>0.250000</real>"))
        // Clamped before encoding; non-finite rejected.
        XCTAssertTrue(P.agentPreferencesPayload(hoverMetres: 9)!
            .contains("<real>3.000000</real>"))
        XCTAssertTrue(P.agentPreferencesPayload(hoverMetres: -9)!
            .contains("<real>-3.000000</real>"))
        XCTAssertNil(P.agentPreferencesPayload(hoverMetres: .nan))
    }

    func testBoundingSizeGuard() {
        let scene = P.boundingSize(
            sceneScale: (0.5, 0.6, 1.8), computed: (1, 1, 1)
        )
        XCTAssertEqual(scene.z, 1.8)
        let computed = P.boundingSize(
            sceneScale: (0, 0.6, 1.8), computed: (0.4, 0.5, 1.6)
        )
        XCTAssertEqual(computed.z, 1.6)
        let fallback = P.boundingSize(
            sceneScale: (.nan, 1, 1), computed: (0.01, 1, 1)
        )
        XCTAssertEqual(fallback.x, 0.45)
        XCTAssertEqual(fallback.y, 0.6)
        XCTAssertEqual(fallback.z, 1.75)
        XCTAssertEqual(P.boundingSize(sceneScale: nil,
                                      computed: nil).z, 1.75)
    }

    func testServerParamsMonotonic() {
        XCTAssertTrue(P.serverVisualParamsReceived(
            previous: false, authoritative: true,
            visualParamCount: 249
        ))
        XCTAssertFalse(P.serverVisualParamsReceived(
            previous: false, authoritative: true,
            visualParamCount: 0
        ))
        XCTAssertFalse(P.serverVisualParamsReceived(
            previous: false, authoritative: false,
            visualParamCount: 249
        ))
        XCTAssertTrue(P.serverVisualParamsReceived(
            previous: true, authoritative: false,
            visualParamCount: 0
        ))
    }

    func testDecisionMatrix() {
        var gate = HoverSyncGate()
        XCTAssertEqual(
            gate.setHover(0.2, syncImmediately: false,
                          connected: true, capURL: "https://x"),
            .localOnly(reason: .syncNotRequested)
        )
        XCTAssertEqual(gate.localHover, 0.2)
        XCTAssertEqual(
            gate.setHover(0.2, syncImmediately: true,
                          connected: false, capURL: "https://x"),
            .localOnly(reason: .disconnected)
        )
        XCTAssertEqual(
            gate.setHover(0.2, syncImmediately: true,
                          connected: true, capURL: nil),
            .localOnly(reason: .capUnavailable)
        )
        XCTAssertEqual(
            gate.setHover(0.2, syncImmediately: true,
                          connected: true, capURL: ""),
            .localOnly(reason: .capUnavailable)
        )
        if case .post(let url, let payload, _) = gate.setHover(
            0.2, syncImmediately: true, connected: true,
            capURL: "https://x"
        ) {
            XCTAssertEqual(url, "https://x")
            XCTAssertTrue(payload.contains("hover_height"))
        } else {
            XCTFail("expected post decision")
        }
    }

    func testRejectedKeepsLocalValue() {
        var gate = HoverSyncGate()
        _ = gate.setHover(0.3, syncImmediately: false,
                          connected: true, capURL: nil)
        XCTAssertEqual(
            gate.setHover(.nan, syncImmediately: true,
                          connected: true, capURL: "https://x"),
            .rejected
        )
        XCTAssertEqual(gate.localHover, 0.3)
    }

    func testDragCoalescingSupersedesInFlight() {
        var gate = HoverSyncGate()
        guard case .post(_, _, let first) = gate.setHover(
            0.1, syncImmediately: true, connected: true,
            capURL: "https://x"
        ) else {
            return XCTFail("expected post")
        }
        // Touch drag continues: newer change supersedes.
        _ = gate.setHover(0.15, syncImmediately: false,
                          connected: true, capURL: "https://x")
        XCTAssertFalse(gate.maySend(ticket: first))
        XCTAssertFalse(gate.complete(ticket: first))
        guard case .post(_, _, let second) = gate.setHover(
            0.15, syncImmediately: true, connected: true,
            capURL: "https://x"
        ) else {
            return XCTFail("expected post")
        }
        XCTAssertTrue(gate.maySend(ticket: second))
        XCTAssertTrue(gate.complete(ticket: second))
        XCTAssertFalse(gate.complete(ticket: second))
    }

    func testDisconnectKeepsValueTeardownClears() {
        var gate = HoverSyncGate()
        guard case .post(_, _, let ticket) = gate.setHover(
            -0.4, syncImmediately: true, connected: true,
            capURL: "https://x"
        ) else {
            return XCTFail("expected post")
        }
        gate.disconnect()
        XCTAssertEqual(gate.localHover, -0.4)
        XCTAssertFalse(gate.maySend(ticket: ticket))
        gate.teardown()
        XCTAssertEqual(gate.localHover, 0)
    }

    func testCapNameAndTimeout() {
        XCTAssertEqual(P.agentPreferencesCapName,
                       "AgentPreferences")
        XCTAssertEqual(P.postTimeoutMs, 15_000)
    }

    // Mirror cycle 1089: Android AvatarHoverBoundsTest parity.
    func testClampAvatarHoverZ() {
        XCTAssertEqual(P.clampAvatarHoverZ(0), 0)
        XCTAssertEqual(P.clampAvatarHoverZ(-2.0), -2.0)
        XCTAssertEqual(P.clampAvatarHoverZ(2.0), 2.0)
        XCTAssertEqual(P.clampAvatarHoverZ(.greatestFiniteMagnitude), 2.0)
        XCTAssertEqual(P.clampAvatarHoverZ(-.greatestFiniteMagnitude), -2.0)
        XCTAssertEqual(P.clampAvatarHoverZ(.nan), 0)
        XCTAssertEqual(P.clampAvatarHoverZ(.infinity), 0)
        XCTAssertEqual(P.clampAvatarHoverZ(-.infinity), 0)
        // Active range is narrower than touch entry range.
        XCTAssertEqual(P.clampAvatarHoverZ(2.75), 2.0)
        XCTAssertEqual(P.clampedHover(2.75), 2.75)
    }

    func testActiveAvatarHoverZSelection() {
        XCTAssertEqual(P.activeAvatarHoverZ(
            localOverride: 0.5, appearanceHoverZ: 1.5), 0.5)
        XCTAssertEqual(P.activeAvatarHoverZ(
            localOverride: nil, appearanceHoverZ: 1.5), 1.5)
        XCTAssertEqual(P.activeAvatarHoverZ(
            localOverride: nil, appearanceHoverZ: nil), 0)
        XCTAssertEqual(P.activeAvatarHoverZ(
            localOverride: .nan, appearanceHoverZ: 1.5), 0)
    }

    func testResolveAvatarBoundingSize() {
        var sceneConsulted = false
        let computed = P.resolveAvatarBoundingSize(
            visualParamCount: 3,
            computed: { (0.5, 0.4, 1.8) },
            sceneScale: { sceneConsulted = true; return (9, 9, 9) })
        XCTAssertEqual(computed.x, 0.5)
        XCTAssertEqual(computed.z, 1.8)
        XCTAssertFalse(sceneConsulted)
        let scene = P.resolveAvatarBoundingSize(
            visualParamCount: 0,
            computed: { (9, 9, 9) },
            sceneScale: { (0.5, 0.4, 1.8) })
        XCTAssertEqual(scene.y, 0.4)
        for bad: (x: Float, y: Float, z: Float)? in [
            nil, (0, 0.4, 1.8), (0.5, .nan, 1.8), (0.5, 0.4, 0.01),
        ] {
            let fallback = P.resolveAvatarBoundingSize(
                visualParamCount: 0,
                computed: { (9, 9, 9) },
                sceneScale: { bad })
            XCTAssertEqual(fallback.x, P.defaultBoundingSize.x)
            XCTAssertEqual(fallback.y, P.defaultBoundingSize.y)
            XCTAssertEqual(fallback.z, P.defaultBoundingSize.z)
        }
    }
}
