// Mirror cycle 533 (iOS): PR #373 sit-latch / pause-parity /
// handover-coalescing contract. UNVERIFIED-ON-APPLE.

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class SitLatchPauseHandoverPolicyTests: XCTestCase {
    typealias P = SitLatchPauseHandoverPolicy

    func testGroundSitLatchMonotonicExpiry() {
        var s = P.SitLatchState()
        _ = s.sitOnGround(now: 11_000)
        XCTAssertEqual(s.sitOnGroundLatchUntilMs, 11_600)
        XCTAssertEqual(s.agentUpdateDelayMs(
            now: 11_599, controlActive: false,
            autopilotActive: false, agentPaused: true
        ), 100)
        XCTAssertEqual(s.agentUpdateDelayMs(
            now: 11_600, controlActive: false,
            autopilotActive: false, agentPaused: true
        ), 2_000)
    }

    func testUnconfirmedGroundSitTimeoutClearsLatch() {
        var s = P.SitLatchState()
        _ = s.sitOnGround(now: 1_000)
        // Grace (3 s) expires unconfirmed: revert + latch 0.
        _ = s.follow(simSeated: false, simGroundSitting: false,
                     parented: false, now: 4_000)
        XCTAssertEqual(s.sitOnGroundLatchUntilMs, 0)
        XCTAssertFalse(s.isSeated)
        XCTAssertFalse(s.isGroundSitting)
    }

    func testConfirmedGroundSitClearsLatchAndKeepsSeated() {
        var s = P.SitLatchState()
        _ = s.sitOnGround(now: 1_000)
        _ = s.follow(simSeated: true, simGroundSitting: true,
                     parented: false, now: 1_100)
        XCTAssertEqual(s.sitOnGroundLatchUntilMs, 0)
        XCTAssertTrue(s.isGroundSitting)
    }

    func testStandUpLatchAndUnconfirmedTimeoutKeepsSeated() {
        var s = P.SitLatchState()
        _ = s.sitOnGround(now: 0)
        _ = s.follow(simSeated: true, simGroundSitting: true,
                     parented: false, now: 10)
        _ = s.standUp(now: 1_000)
        XCTAssertEqual(s.standUpLatchUntilMs, 1_600)
        XCTAssertEqual(s.agentUpdateDelayMs(
            now: 1_500, controlActive: false,
            autopilotActive: false, agentPaused: true
        ), 100)
        _ = s.follow(simSeated: true, simGroundSitting: true,
                     parented: false, now: 4_000)
        XCTAssertEqual(s.standUpLatchUntilMs, 0)
        XCTAssertTrue(s.isSeated)
    }

    func testLatchDeadlineZeroSentinelNudged() {
        XCTAssertEqual(P.SitLatchState.latchDeadline(
            now: -600, durationMs: 600
        ), 1)
    }

    func testPendingRequestDeadlineCancels() {
        var s = P.SitLatchState()
        s.requestSit(now: 1_000, awaitingArrival: true)
        XCTAssertEqual(s.pendingRequestDeadlineMs, 16_000)
        let fx = s.follow(simSeated: false, simGroundSitting: false,
                          parented: false, now: 16_000)
        XCTAssertTrue(fx.contains(.cancelPendingSitRequest))
        XCTAssertNil(s.pendingRequestDeadlineMs)
    }

    func testLiveGroundLatchNotClearedByIdleFollow() {
        // Defect fix: no pending sit, latch still live.
        var s = P.SitLatchState()
        _ = s.sitOnGround(now: 1_000)
        _ = s.follow(simSeated: true, simGroundSitting: false,
                     parented: true, now: 1_100)
        XCTAssertEqual(s.sitOnGroundLatchUntilMs, 1_600)
    }

    private func pausedState() -> P.PauseParityState {
        var p = P.PauseParityState()
        _ = p.scenePhaseChanged(.background, state: .connected, now: 0)
        _ = p.tick(now: 10_000, state: .connected)
        return p
    }

    func testBackgroundRebindPreservesPauseParity() {
        var p = pausedState()
        XCTAssertTrue(p.agentPaused)
        XCTAssertEqual(p.transportRebound(state: .connected, now: 20_000), [])
        XCTAssertTrue(p.agentPaused)
        XCTAssertEqual(p.idleUpdateMs, 2_000)
    }

    func testForegroundAfterBackgroundRebindResumesIncrementedSerial() {
        var p = pausedState()
        _ = p.transportRebound(state: .connected, now: 20_000)
        let fx = p.scenePhaseChanged(.active, state: .connected, now: 21_000)
        XCTAssertEqual(fx, [.sendAgentResume(serial: 2), .sendAgentUpdate])
        XCTAssertTrue(p.agentPaused) // until send confirmed
        p.resumeSendConfirmed()
        XCTAssertFalse(p.agentPaused)
        XCTAssertEqual(p.idleUpdateMs, 1_000)
    }

    func testForegroundWhileReconnectingKeepsPausedThenReconnectResumes() {
        var p = pausedState()
        _ = p.scenePhaseChanged(.active, state: .reconnecting, now: 20_000)
        XCTAssertTrue(p.agentPaused)
        let fx = p.reconnectedToConnected(now: 25_000)
        XCTAssertEqual(fx, [.sendAgentResume(serial: 2), .sendAgentUpdate])
    }

    func testReconnectWhileBackgroundedArmsPauseTimer() {
        var p = P.PauseParityState()
        _ = p.scenePhaseChanged(.background, state: .reconnecting, now: 0)
        XCTAssertNil(p.pauseDeadlineMs)
        let fx = p.reconnectedToConnected(now: 5_000)
        XCTAssertEqual(fx, [.armPauseTimer(deadlineMs: 15_000)])
        XCTAssertEqual(p.tick(now: 15_000, state: .connected),
                       [.sendAgentPause(serial: 1)])
        XCTAssertTrue(p.agentPaused)
    }

    func testInactiveIsNoOp() {
        var p = pausedState()
        XCTAssertEqual(p.scenePhaseChanged(
            .inactive, state: .connected, now: 99_000
        ), [])
        XCTAssertTrue(p.agentPaused)
        XCTAssertFalse(p.inForeground)
    }

    func testResumeSendFailureRetainsParityAndRetries() {
        var p = pausedState()
        _ = p.scenePhaseChanged(.active, state: .connected, now: 20_000)
        p.resumeSendFailed()
        XCTAssertTrue(p.agentPaused)
        XCTAssertEqual(p.reconnectedToConnected(now: 21_000),
                       [.sendAgentResume(serial: 3), .sendAgentUpdate])
    }

    func testNewRegionCircuitResetsAndReschedules() {
        var p = pausedState()
        let fx = p.newRegionCircuit(state: .connected, now: 30_000)
        XCTAssertFalse(p.agentPaused)
        XCTAssertEqual(fx, [.armPauseTimer(deadlineMs: 40_000)])
    }

    func testOverlappingHandoverCoalescesImmediateRebind() {
        var h = P.HandoverCoalescer()
        XCTAssertEqual(h.handoverRequested(state: .connected, now: 0),
                       [.rebindTransport])
        XCTAssertEqual(h.handoverRequested(state: .connected, now: 100),
                       [.breakProbeWait])
        XCTAssertEqual(h.probeFinished(
            answeredOnCurrentSocket: false, state: .connected, now: 150
        ),
        [.rebindTransport])
        XCTAssertEqual(h.probeFinished(
            answeredOnCurrentSocket: true, state: .connected, now: 200
        ), [])
        XCTAssertFalse(h.inProgress)
    }

    func testHandoverFollowUpsCappedThenEscalates() {
        var h = P.HandoverCoalescer()
        _ = h.handoverRequested(state: .connected, now: 0)
        var now: Int64 = 0
        for _ in 0 ..< P.maxCoalescedFollowUps {
            _ = h.handoverRequested(state: .connected, now: now)
            now += 10
            XCTAssertEqual(h.probeFinished(
                answeredOnCurrentSocket: false,
                state: .connected, now: now
            ), [.rebindTransport])
        }
        _ = h.handoverRequested(state: .connected, now: now)
        XCTAssertEqual(h.probeFinished(
            answeredOnCurrentSocket: false, state: .connected, now: now
        ),
        [.enterReconnecting, .rebindTransport])
        XCTAssertEqual(h.probeFinished(
            answeredOnCurrentSocket: false, state: .reconnecting, now: now
        ),
        [.escalateFullReconnect])
    }

    func testHandoverIgnoredWhenDisconnectedAndTeardownClears() {
        var h = P.HandoverCoalescer()
        XCTAssertEqual(h.handoverRequested(state: .disconnected, now: 0),
                       [.ignored])
        _ = h.handoverRequested(state: .reconnecting, now: 0)
        _ = h.handoverRequested(state: .reconnecting, now: 1)
        h.teardown()
        XCTAssertFalse(h.pending)
        XCTAssertFalse(h.inProgress)
    }
}
