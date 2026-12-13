// XCTest cycle 507 disconnect ordering (Android PR #380).
// No sockets/timers. UNVERIFIED-ON-APPLE until Appetize/Xcode.
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class DisconnectOrderingPolicyTests: XCTestCase {
    typealias P = DisconnectOrderingPolicy

    func testKickNoticeStrictlyBeforeDisconnected() {
        XCTAssertEqual(P.kickEventSequence(reason: "Kicked by estate manager"), [
            .kickNotice(reason: "Kicked by estate manager", kicked: true),
            .teardown(preserveVoiceIntent: true),
            .disconnectedState,
        ])
        XCTAssertEqual(P.kickEventSequence(reason: "  ").first,
                       .kickNotice(reason: "You were disconnected by the simulator", kicked: true))
    }

    func testKickStopsReconnectExactlyOnceStaleIgnored() {
        var gate = P.KickGate()
        let gen = gate.beginConnection()
        XCTAssertTrue(gate.mayAutoReconnect())
        XCTAssertEqual(gate.handleKick(generation: gen)?.cancelAutoReconnect, true)
        XCTAssertFalse(gate.mayAutoReconnect())
        XCTAssertNil(gate.handleKick(generation: gen))
        XCTAssertEqual(gate.stopServiceCount, 1)
        let gen2 = gate.beginConnection()
        XCTAssertNil(gate.handleKick(generation: gen))
        XCTAssertTrue(gate.mayAutoReconnect())
        XCTAssertNotNil(gate.handleKick(generation: gen2))
        XCTAssertEqual(gate.stopServiceCount, 2)
    }

    func testAttemptTickOrderingAndTimeout() {
        func tick(_ e: Int64, c: Bool = false, m: Bool = false,
                  f: Bool = false, d: Bool = false, w: Bool = true) -> P.AttemptOutcome {
            P.attemptTick(elapsedMs: e, isConnected: c, needsMfa: m,
                          loginFailed: f, isDisconnected: d, userWantsConnected: w)
        }
        XCTAssertEqual(tick(0, c: true, m: true), .connected)
        XCTAssertEqual(tick(0, m: true), .abortNeedsMfa(stopBackgroundSession: true))
        XCTAssertEqual(tick(0, f: true, d: true), .retryFailedCleanly)
        XCTAssertEqual(tick(0, f: true), .keepWaiting)
        XCTAssertEqual(tick(44_999), .keepWaiting)
        XCTAssertEqual(tick(45_000), .retryAfterTimeoutCleanup)
        XCTAssertEqual(tick(0, w: false), .retryAfterTimeoutCleanup)
        XCTAssertEqual(tick(-5), .keepWaiting)
    }

    func testTimeoutCleanupGenerationGuarded() {
        XCTAssertEqual(P.timeoutCleanup(attemptGeneration: 3, currentGeneration: 3)?.cancelLoginTask, true)
        XCTAssertNil(P.timeoutCleanup(attemptGeneration: 3, currentGeneration: 4))
    }

    func testCanAutoReconnectCredentials() {
        XCTAssertTrue(P.canAutoReconnectCredentials(hasGrid: true, name: "Local", secret: "", isLocalGrid: true, hasLocalSecret: true))
        XCTAssertFalse(P.canAutoReconnectCredentials(hasGrid: true, name: "Local", secret: "", isLocalGrid: true, hasLocalSecret: false))
        XCTAssertFalse(P.canAutoReconnectCredentials(hasGrid: true, name: "Ext", secret: "", isLocalGrid: false, hasLocalSecret: true))
        XCTAssertTrue(P.canAutoReconnectCredentials(hasGrid: true, name: "Ext", secret: "s", isLocalGrid: false, hasLocalSecret: false))
        XCTAssertFalse(P.canAutoReconnectCredentials(hasGrid: true, name: "  ", secret: "s", isLocalGrid: true, hasLocalSecret: true))
        XCTAssertFalse(P.canAutoReconnectCredentials(hasGrid: false, name: "Ext", secret: "s", isLocalGrid: false, hasLocalSecret: false))
    }

    func testRetainedRemember() {
        var r = P.RetainedRemember()
        r.recordLogin(remember: false)
        XCTAssertFalse(r.reconnectRemember)
        r.recordLogin(remember: true)
        XCTAssertTrue(r.reconnectRemember)
        r.clearForLogoutOrAccountSwitch()
        XCTAssertFalse(r.reconnectRemember)
    }

    func testNotificationClearingTriState() {
        var fields = P.NotificationFields()
        fields.update(statusText: "Reconnecting…", nowPlaying: "SomaFM",
                      voiceCallLabel: "Parcel Voice", gridName: "Agni")
        fields.update()
        XCTAssertEqual(fields.statusText, "Reconnecting…")
        fields.update(clearStatusText: true, clearNowPlaying: true,
                      clearVoiceCallLabel: true, gridName: "  ")
        XCTAssertEqual(fields.statusText, "Connected")
        XCTAssertNil(fields.nowPlaying)
        XCTAssertNil(fields.voiceCallLabel)
        XCTAssertEqual(fields.gridName, "Agni")
    }

    func testRefcountedReasons() {
        var reasons = P.RefcountedReasons()
        reasons.acquire(reason: "network_handover")
        reasons.acquire(reason: "network_handover")
        XCTAssertFalse(reasons.release(reason: "network_handover"))
        XCTAssertTrue(reasons.isHeld)
        XCTAssertTrue(reasons.release(reason: "network_handover"))
        XCTAssertTrue(reasons.release(reason: "network_handover"))
        reasons.acquire(reason: "  ")
        XCTAssertEqual(reasons.activeReasons, ["handshake"])
    }
}
