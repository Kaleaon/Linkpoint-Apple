#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

// Mirror cycle 436 (STAGED) — XCTest mirror of Android
// McpBridgeServiceTimeoutAndLifecycleTest (8 tests) translated to
// the iOS policy. No Xcode here: Apple proof pending.
import XCTest

final class McpBridgeLifecyclePolicyTests: XCTestCase {
    private func running(now: Int64 = 10_000) -> McpBridgeLifecyclePolicy {
        let policy = McpBridgeLifecyclePolicy(nowMs: now)
        _ = policy.start(enabled: true, sessionInitialised: true)
        _ = policy.startSucceeded(nowMs: now)
        return policy
    }

    func testBackgroundExpiryTearsDownAndClearsPreference() {
        let policy = running()
        let effects = policy.backgroundExpiry()
        XCTAssertEqual(policy.status, .stopped)
        XCTAssertTrue(effects.contains(.closeServerAndRelay))
        XCTAssertTrue(effects.contains(.clearEnabledPreference))
        XCTAssertTrue(effects.contains(.endBackgroundAssertion))
        XCTAssertEqual(effects.last, .requestStop)
    }

    func testTaskRemovedTearsDownAndClearsPreference() {
        let policy = running()
        let effects = policy.taskRemoved()
        XCTAssertEqual(policy.status, .stopped)
        XCTAssertTrue(effects.contains(.clearEnabledPreference))
        XCTAssertEqual(effects.last, .requestStop)
    }

    func testRelaunchWithoutExplicitStartNeverResurrects() {
        let policy = McpBridgeLifecyclePolicy(nowMs: 1_000_000)
        let effects = policy.relaunchWithoutExplicitStart()
        XCTAssertEqual(policy.status, .stopped)
        XCTAssertFalse(effects.contains(.clearEnabledPreference))
        XCTAssertEqual(effects.last, .requestStop)
    }

    func testIdleWatchdogDisconnectedStopsAt15MinutesAndResetsOnRequest() {
        let policy = running()
        var result = policy.evaluateIdleWatchdog(nowMs: 10_000 + 600_000,
                                                 sessionConnected: false)
        XCTAssertFalse(result.stopped)
        policy.noteJsonRpcActivity(nowMs: 610_000)
        result = policy.evaluateIdleWatchdog(nowMs: 610_000 + 600_000,
                                             sessionConnected: false)
        XCTAssertFalse(result.stopped)
        result = policy.evaluateIdleWatchdog(nowMs: 610_000 + 900_000,
                                             sessionConnected: false)
        XCTAssertTrue(result.stopped)
        XCTAssertEqual(policy.status, .stopped)
    }

    func testIdleWatchdogConnectedAllows60Minutes() {
        let policy = running()
        XCTAssertFalse(policy.evaluateIdleWatchdog(
            nowMs: 10_000 + 1_800_000, sessionConnected: true
        ).stopped)
        XCTAssertTrue(policy.evaluateIdleWatchdog(
            nowMs: 10_000 + 3_600_000, sessionConnected: true
        ).stopped)
    }

    func testDisabledStartAndUninitialisedStart() {
        let policy = McpBridgeLifecyclePolicy(nowMs: 0)
        let disabled = policy.start(enabled: false, sessionInitialised: true)
        XCTAssertTrue(disabled.contains(.clearEnabledPreference))
        XCTAssertEqual(policy.status, .stopped)
        let uninitialised = policy.start(enabled: true,
                                         sessionInitialised: false)
        XCTAssertEqual(policy.status,
                       .failed("Viewer session is not initialized yet."))
        XCTAssertFalse(uninitialised.contains(.clearEnabledPreference))
    }

    func testStartFailureKeepsFailedStatusAndDestroyPreservesIt() {
        let policy = McpBridgeLifecyclePolicy(nowMs: 0)
        _ = policy.start(enabled: true, sessionInitialised: true)
        let effects = policy.startFailed(message: nil)
        XCTAssertEqual(policy.status, .failed("Could not start MCP server"))
        XCTAssertFalse(effects.contains(.setStatusStopped))
        _ = policy.destroy()
        XCTAssertEqual(policy.status, .failed("Could not start MCP server"))
    }

    func testKillSwitchKeepsBridgeRunningAndRestartIsBounded() {
        let policy = running()
        XCTAssertEqual(policy.killSwitch(),
                       [.triggerKillSwitch, .updateKillSwitchNotice])
        XCTAssertEqual(policy.status, .running)
        XCTAssertEqual(policy.start(enabled: true, sessionInitialised: true),
                       [.cancelIdleWatchdog, .closeServerAndRelay])
        XCTAssertEqual(policy.status, .starting)
    }
}
