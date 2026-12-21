import XCTest

#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class SessionCleanupGenerationPolicyTests: XCTestCase {
    func testDisconnectNoReconnectCleanupRuns() {
        var policy = SessionCleanupGenerationPolicy()
        let token = policy.beginConnect()
        policy.markConnected(generation: token)
        policy.markDisconnected(generation: token)
        XCTAssertTrue(policy.shouldRunDisconnectCleanup(capturedGeneration: token))
    }

    func testStaleDisconnectAfterReconnectSkipped() {
        var policy = SessionCleanupGenerationPolicy()
        let old = policy.beginConnect()
        policy.markConnected(generation: old)
        policy.markDisconnected(generation: old)
        let new = policy.beginConnect()
        policy.markConnected(generation: new)
        XCTAssertFalse(policy.shouldRunDisconnectCleanup(capturedGeneration: old))
        XCTAssertFalse(
            policy.shouldClearAccountStateOnGridSwitch(capturedGeneration: old)
        )
    }

    func testStaleDisconnectWhileConnectingSkipped() {
        var policy = SessionCleanupGenerationPolicy()
        let old = policy.beginConnect()
        policy.markDisconnected(generation: old)
        _ = policy.beginConnect()
        XCTAssertFalse(policy.shouldRunDisconnectCleanup(capturedGeneration: old))
    }

    func testFailedReconnectCleanupRunsUnderNewGeneration() {
        var policy = SessionCleanupGenerationPolicy()
        let old = policy.beginConnect()
        policy.markDisconnected(generation: old)
        let new = policy.beginConnect()
        policy.markDisconnected(generation: new)
        XCTAssertTrue(policy.shouldRunDisconnectCleanup(capturedGeneration: new))
        XCTAssertFalse(policy.shouldRunDisconnectCleanup(capturedGeneration: old))
    }

    func testGridSwitchPreConnectClearsConnectedDoesNot() {
        var policy = SessionCleanupGenerationPolicy()
        let token = policy.beginConnect()
        XCTAssertTrue(
            policy.shouldClearAccountStateOnGridSwitch(capturedGeneration: token)
        )
        policy.markConnected(generation: token)
        XCTAssertFalse(
            policy.shouldClearAccountStateOnGridSwitch(capturedGeneration: token)
        )
    }

    func testStaleMarkCallsIgnored() {
        var policy = SessionCleanupGenerationPolicy()
        let old = policy.beginConnect()
        let new = policy.beginConnect()
        policy.markDisconnected(generation: old)
        XCTAssertEqual(policy.phase, .connecting)
        policy.markConnected(generation: new)
        XCTAssertEqual(policy.phase, .connected)
    }
}
