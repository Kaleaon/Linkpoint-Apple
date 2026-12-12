// Mirror cycle 481 (iOS): Android PR #233 monotonic pings +
// AgentPause. Behaviour tests only; UNVERIFIED-ON-APPLE.
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class MonotonicCircuitPingPolicyTests: XCTestCase {
    typealias P = MonotonicCircuitPingPolicy

    func testDefaultsExact() {
        XCTAssertEqual(P.pingIntervalMs, 5_000)
        XCTAssertEqual(P.defaultPingSilenceMs, 10_000)
        XCTAssertEqual(P.defaultPingTimeoutMs, 5_000)
        XCTAssertEqual(P.maxUnansweredPings, 3)
        XCTAssertEqual(P.backgroundPauseDelayMs, 10_000)
        XCTAssertEqual(P.foregroundIdleUpdateIntervalMs, 1_000)
        XCTAssertEqual(P.backgroundIdleUpdateIntervalMs, 2_000)
        XCTAssertEqual(P.agentPauseLowId, 78)
        XCTAssertEqual(P.agentResumeLowId, 79)
        let cfg = P.PingConfig()
        XCTAssertEqual(cfg.effectiveSilenceMs, 10_000)
        XCTAssertEqual(cfg.effectiveTimeoutMs, 5_000)
    }

    func testProbesAt10_15_20TimeoutAt25Once() {
        var s = P.PingScheduler(now: 0)
        XCTAssertEqual(s.check(now: 9_999, oldestUnacked: 7), .none)
        XCTAssertEqual(s.check(now: 10_000, oldestUnacked: 7),
                       .sendStartPingCheck(pingId: 1, oldestUnacked: 7))
        XCTAssertEqual(s.check(now: 14_999, oldestUnacked: 7), .none)
        XCTAssertEqual(s.check(now: 15_000, oldestUnacked: 9),
                       .sendStartPingCheck(pingId: 2, oldestUnacked: 9))
        XCTAssertEqual(s.check(now: 20_000, oldestUnacked: 9),
                       .sendStartPingCheck(pingId: 3, oldestUnacked: 9))
        XCTAssertFalse(s.isTimedOut)
        XCTAssertEqual(s.check(now: 24_999, oldestUnacked: 9), .none)
        XCTAssertEqual(s.check(now: 25_000, oldestUnacked: 9),
                       .timedOut(unanswered: 3))
        XCTAssertTrue(s.isTimedOut)
        // Emits once until reset.
        XCTAssertEqual(s.check(now: 60_000, oldestUnacked: 9), .none)
    }

    func testPacketReceiptResetsSilenceAnchor() {
        var s = P.PingScheduler(now: 0)
        _ = s.check(now: 10_000, oldestUnacked: 0)
        s.onPacketReceived(now: 12_000)
        XCTAssertEqual(s.unansweredPings, 0)
        XCTAssertEqual(s.lastReceivedAt, 12_000)
        XCTAssertEqual(s.check(now: 21_999, oldestUnacked: 0), .none)
        XCTAssertEqual(s.check(now: 22_000, oldestUnacked: 0),
                       .sendStartPingCheck(pingId: 2, oldestUnacked: 0))
    }

    func testCompletePingCheckRttOnlyOnIdMatch() {
        var s = P.PingScheduler(now: 0)
        _ = s.check(now: 10_000, oldestUnacked: 0)
        s.onCompletePingCheck(pingId: 99, now: 10_400)
        XCTAssertEqual(s.lastPongAt, 10_400)
        XCTAssertEqual(s.lastPingRttMs, -1)
        XCTAssertEqual(s.unansweredPings, 0)
        _ = s.check(now: 20_400, oldestUnacked: 0)
        s.onCompletePingCheck(pingId: 2, now: 20_650)
        XCTAssertEqual(s.lastPingRttMs, 250)
    }

    func testResetPreservesLastReceivedAndResumesProbing() {
        var s = P.PingScheduler(now: 0)
        s.onPacketReceived(now: 3_000)
        _ = s.check(now: 13_000, oldestUnacked: 0)
        _ = s.check(now: 18_000, oldestUnacked: 0)
        _ = s.check(now: 23_000, oldestUnacked: 0)
        _ = s.check(now: 28_000, oldestUnacked: 0)
        XCTAssertTrue(s.isTimedOut)
        s.reset(now: 30_000)
        XCTAssertFalse(s.isTimedOut)
        XCTAssertEqual(s.lastReceivedAt, 3_000)
        XCTAssertEqual(s.check(now: 39_999, oldestUnacked: 0), .none)
        XCTAssertEqual(s.check(now: 40_000, oldestUnacked: 0),
                       .sendStartPingCheck(pingId: 4, oldestUnacked: 0))
    }

    func testDisabledIntervalAndCustomSilence() {
        var off = P.PingScheduler(
            config: P.PingConfig(pingIntervalMs: 0), now: 0
        )
        XCTAssertEqual(off.check(now: 999_999, oldestUnacked: 0), .none)
        var cfg = P.PingConfig()
        cfg.pingSilenceMs = 2_000
        cfg.pingTimeoutMs = 1_000
        cfg.maxUnansweredPings = 2
        var s = P.PingScheduler(config: cfg, now: 0)
        XCTAssertEqual(s.check(now: 2_000, oldestUnacked: 0),
                       .sendStartPingCheck(pingId: 1, oldestUnacked: 0))
        XCTAssertEqual(s.check(now: 3_000, oldestUnacked: 0),
                       .sendStartPingCheck(pingId: 2, oldestUnacked: 0))
        XCTAssertEqual(s.check(now: 4_000, oldestUnacked: 0),
                       .timedOut(unanswered: 2))
    }

    func testPauseAfter10sBackgroundAndResumeSerials() {
        var life = P.AgentPauseLifecycle()
        XCTAssertTrue(life.inForeground)
        XCTAssertEqual(life.idleAgentUpdateIntervalMs, 1_000)
        XCTAssertEqual(life.scenePhaseChanged(.background, now: 0, connected: true),
                       [.requestBackgroundTime])
        XCTAssertEqual(life.tick(now: 9_999, connected: true), [])
        XCTAssertFalse(life.agentPaused)
        let pause = life.tick(now: 10_000, connected: true)
        XCTAssertEqual(pause, [.send(P.AgentPauseCommand(isPause: true, serial: 1))])
        XCTAssertEqual(pause.first.map { _ in P.agentPauseLowId }, 78)
        XCTAssertTrue(life.agentPaused)
        XCTAssertEqual(life.idleAgentUpdateIntervalMs, 2_000)
        // No duplicate pause while already paused.
        XCTAssertEqual(life.scenePhaseChanged(.background, now: 11_000, connected: true), [])
        let resume = life.scenePhaseChanged(.active, now: 12_000, connected: true)
        XCTAssertEqual(resume, [.send(P.AgentPauseCommand(isPause: false, serial: 2)),
                                .sendAgentUpdate])
        XCTAssertFalse(life.agentPaused)
        XCTAssertEqual(life.idleAgentUpdateIntervalMs, 1_000)
    }

    func testForegroundBeforeDeadlineCancelsPause() {
        var life = P.AgentPauseLifecycle()
        _ = life.scenePhaseChanged(.background, now: 0, connected: true)
        XCTAssertEqual(life.scenePhaseChanged(.active, now: 5_000, connected: true), [])
        XCTAssertEqual(life.tick(now: 20_000, connected: true), [])
        XCTAssertFalse(life.agentPaused)
        XCTAssertEqual(life.serial, 0)
    }

    func testInactiveHoldsAndDisconnectedNeverPauses() {
        var life = P.AgentPauseLifecycle()
        XCTAssertEqual(life.scenePhaseChanged(.inactive, now: 0, connected: true), [])
        XCTAssertNil(life.pauseDeadline)
        XCTAssertEqual(life.scenePhaseChanged(.background, now: 0, connected: false), [])
        XCTAssertNil(life.pauseDeadline)
        _ = life.scenePhaseChanged(.background, now: 0, connected: true)
        XCTAssertEqual(life.tick(now: 10_000, connected: false), [])
        XCTAssertFalse(life.agentPaused)
    }

    func testResetRescheduleAndTeardown() {
        var life = P.AgentPauseLifecycle()
        _ = life.scenePhaseChanged(.background, now: 0, connected: true)
        _ = life.tick(now: 10_000, connected: true)
        XCTAssertTrue(life.agentPaused)
        // Rebind/teleport arrival while backgrounded: clear + re-arm.
        XCTAssertEqual(life.reset(rescheduleIfBackgrounded: true, now: 20_000, connected: true),
                       [.requestBackgroundTime])
        XCTAssertFalse(life.agentPaused)
        XCTAssertEqual(life.pauseDeadline, 30_000)
        // Teardown: clear, no re-arm; serial is preserved.
        _ = life.tick(now: 30_000, connected: true)
        XCTAssertEqual(life.reset(rescheduleIfBackgrounded: false, now: 31_000, connected: true), [])
        XCTAssertFalse(life.agentPaused)
        XCTAssertNil(life.pauseDeadline)
        XCTAssertEqual(life.serial, 2)
    }

    func testPollClamp() {
        var life = P.AgentPauseLifecycle()
        XCTAssertNil(life.nextPollDelayMs(now: 0))
        _ = life.scenePhaseChanged(.background, now: 0, connected: true)
        XCTAssertEqual(life.nextPollDelayMs(now: 0), 100)
        XCTAssertEqual(life.nextPollDelayMs(now: 9_950), 50)
        XCTAssertEqual(life.nextPollDelayMs(now: 9_999), 10)
    }
}
