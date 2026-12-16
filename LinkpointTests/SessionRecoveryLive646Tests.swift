// Mirror cycle 646 (iOS) tests: live SessionRecoveryPolicy645
// banner controller. UNVERIFIED-ON-APPLE.
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

@MainActor
final class SessionRecoveryLive646Tests: XCTestCase {
    func testReconnectingAttemptAndRecoveredAnnounceOnce() {
        let c = SessionRecoveryLiveController646()
        c.noteRecovered()
        XCTAssertNil(c.phase)
        c.noteReconnecting(attempt: 1, maxRetries: 3)
        XCTAssertEqual(c.phase, .reconnecting)
        XCTAssertEqual(c.attempt, 1)
        XCTAssertEqual(c.maxRetries, 3)
        XCTAssertFalse(c.showsRetryButton)
        let first = c.announcement
        c.noteReconnecting(attempt: 1, maxRetries: 3)
        XCTAssertEqual(c.announcement, first)
        c.noteReconnecting(attempt: 2, maxRetries: 3)
        XCTAssertNotEqual(c.announcement?.sequence, first?.sequence)
        c.noteRecovered()
        XCTAssertEqual(c.phase, .recovered)
        let recovered = c.announcement
        c.noteRecovered()
        XCTAssertEqual(c.announcement, recovered)
        c.dismissRecovered()
        XCTAssertFalse(c.isVisible)
    }

    func testOfflineAndBackgroundDeferLikeEachOther() {
        let c = SessionRecoveryLiveController646()
        c.noteReconnecting(attempt: 1, maxRetries: 3)
        c.setOnline(false)
        XCTAssertEqual(c.waitingReason, .offline)
        XCTAssertTrue(c.isWaiting)
        c.setOnline(true)
        XCTAssertNil(c.waitingReason)
        c.setAppActive(false)
        XCTAssertEqual(c.waitingReason, .background)
        c.setAppActive(true)
        XCTAssertNil(c.waitingReason)
    }

    func testFailedRetryOnlyWhenCanRetryAndExactlyOnce() {
        let c = SessionRecoveryLiveController646()
        var retries = 0
        c.onRetryRequested = { retries += 1 }
        c.apply(
            phase: .failed, attempt: 3, maxRetries: 3,
            baseCanRetry: false
        )
        XCTAssertFalse(c.showsRetryButton)
        XCTAssertFalse(c.requestRetry())
        XCTAssertEqual(retries, 0)
        c.apply(
            phase: .failed, attempt: 3, maxRetries: 3,
            baseCanRetry: true
        )
        // Same presentation: canRetry now true, one tap fires.
        XCTAssertTrue(c.canRetry)
        XCTAssertTrue(c.requestRetry())
        XCTAssertEqual(retries, 1)
        XCTAssertFalse(c.canRetry)
        XCTAssertFalse(c.requestRetry())
        XCTAssertEqual(retries, 1)
    }

    func testRetryDeferredWhileOfflineFlushesOnce() {
        let c = SessionRecoveryLiveController646()
        var retries = 0
        c.onRetryRequested = { retries += 1 }
        c.apply(
            phase: .failed, attempt: 2, maxRetries: 2,
            baseCanRetry: true
        )
        c.setOnline(false)
        XCTAssertFalse(c.showsRetryButton)
        XCTAssertFalse(c.requestRetry())
        XCTAssertTrue(c.pendingRetry)
        XCTAssertEqual(retries, 0)
        c.setAppActive(false)
        c.setOnline(true)
        XCTAssertEqual(retries, 0)
        c.setAppActive(true)
        XCTAssertEqual(retries, 1)
        XCTAssertFalse(c.pendingRetry)
        c.setOnline(false)
        c.setOnline(true)
        XCTAssertEqual(retries, 1)
    }

    func testNewFailureRearmsRetry() {
        let c = SessionRecoveryLiveController646()
        var retries = 0
        c.onRetryRequested = { retries += 1 }
        c.apply(
            phase: .failed, attempt: 3, maxRetries: 3,
            baseCanRetry: true
        )
        XCTAssertTrue(c.requestRetry())
        c.noteReconnecting(attempt: 1, maxRetries: 3)
        c.apply(
            phase: .failed, attempt: 3, maxRetries: 3,
            baseCanRetry: true
        )
        XCTAssertTrue(c.canRetry)
        XCTAssertTrue(c.requestRetry())
        XCTAssertEqual(retries, 2)
    }
}
