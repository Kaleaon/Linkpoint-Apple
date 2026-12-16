import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class LoginAttemptCoordinatorTests: XCTestCase {
    @MainActor
    func testMonotonicTokensAndNormalCompletionDisarmDeadline() async {
        var timeoutCalls = 0
        var abortCalls = 0
        let coordinator = LoginAttemptCoordinator(
            timeoutMs: 80,
            sleep: { ms in
                try await Task.sleep(nanoseconds: UInt64(ms) * 1_000_000)
            }
        )
        coordinator.onTimeout = { _, _ in
            timeoutCalls += 1
        }

        let first = coordinator.beginAttempt {
            abortCalls += 1
        }
        XCTAssertEqual(first, 1)
        XCTAssertTrue(coordinator.hasActiveAttempt)
        XCTAssertTrue(coordinator.isCurrentAttempt(first))

        XCTAssertTrue(coordinator.completeAttempt(first))
        XCTAssertFalse(coordinator.hasActiveAttempt)
        XCTAssertFalse(coordinator.isCurrentAttempt(first))
        // Duplicate completion for the same token is suppressed.
        XCTAssertFalse(coordinator.completeAttempt(first))

        // Wait past the deadline to verify timer was disarmed.
        try? await Task.sleep(nanoseconds: 140_000_000)
        XCTAssertEqual(timeoutCalls, 0)
        XCTAssertEqual(abortCalls, 0)

        let second = coordinator.beginAttempt {}
        XCTAssertEqual(second, 2)
        XCTAssertTrue(coordinator.completeAttempt(second))
    }

    @MainActor
    func testCancelActiveAttemptAbortsHttpAndSuppressesLateResponse() async {
        var abortCalls = 0
        var timeoutCalls = 0
        let coordinator = LoginAttemptCoordinator(
            timeoutMs: 200,
            sleep: { ms in
                try await Task.sleep(nanoseconds: UInt64(ms) * 1_000_000)
            }
        )
        coordinator.onTimeout = { _, _ in
            timeoutCalls += 1
        }

        let token = coordinator.beginAttempt {
            abortCalls += 1
        }
        XCTAssertTrue(coordinator.cancelActiveAttempt())
        XCTAssertEqual(abortCalls, 1)
        XCTAssertFalse(coordinator.hasActiveAttempt)
        // Idempotent when nothing is active.
        XCTAssertFalse(coordinator.cancelActiveAttempt())
        XCTAssertEqual(abortCalls, 1)

        // Late response arriving after cancellation must be dropped.
        XCTAssertFalse(coordinator.completeAttempt(token))

        // Deadline must not fire after cancellation.
        try? await Task.sleep(nanoseconds: 250_000_000)
        XCTAssertEqual(timeoutCalls, 0)
    }

    @MainActor
    func testOverallDeadlineExpiresAbortsHttpAndFailsWithTimeoutMessage() async {
        XCTAssertEqual(
            LoginAttemptCoordinator.timeoutMessage(),
            "Login timed out after 45s"
        )
        XCTAssertEqual(
            NetworkHandoverRecoveryPolicy.loginOverallTimeoutMs,
            45_000
        )

        var abortCalls = 0
        var timedOutToken: Int?
        var timedOutMessage: String?
        let timeoutExpectation = expectation(description: "login deadline expired")

        let coordinator = LoginAttemptCoordinator(
            timeoutMs: NetworkHandoverRecoveryPolicy.loginOverallTimeoutMs,
            sleep: { _ in
                try await Task.sleep(nanoseconds: 25_000_000)
            }
        )
        coordinator.onTimeout = { token, message in
            timedOutToken = token
            timedOutMessage = message
            timeoutExpectation.fulfill()
        }

        let token = coordinator.beginAttempt {
            abortCalls += 1
        }
        await fulfillment(of: [timeoutExpectation], timeout: 1.0)

        XCTAssertEqual(abortCalls, 1)
        XCTAssertEqual(timedOutToken, token)
        XCTAssertEqual(timedOutMessage, "Login timed out after 45s")
        XCTAssertFalse(coordinator.hasActiveAttempt)
        // Late response arriving after timeout must be dropped.
        XCTAssertFalse(coordinator.completeAttempt(token))
    }

    @MainActor
    func testSupersedingAttemptAbortsPriorAndIgnoresStaleCompletion() {
        var firstAborted = false
        var secondAborted = false
        let coordinator = LoginAttemptCoordinator(timeoutMs: 45_000)

        let first = coordinator.beginAttempt {
            firstAborted = true
        }
        let second = coordinator.beginAttempt {
            secondAborted = true
        }

        XCTAssertTrue(firstAborted)
        XCTAssertFalse(secondAborted)
        XCTAssertGreaterThan(second, first)
        XCTAssertFalse(coordinator.completeAttempt(first))
        XCTAssertTrue(coordinator.isCurrentAttempt(second))
        XCTAssertTrue(coordinator.completeAttempt(second))
    }

    func testAbortableHttpTaskTrackerCancelsWithinOneSecondAndDropsLateCompletions() async {
        let tracker = AbortableHttpTaskTracker()
        let startedExpectation = expectation(description: "request task started")
        let cancelledExpectation = expectation(description: "request task observed cancellation")
        let deliveredLock = NSLock()
        var deliveredCount = 0

        let launched = tracker.run { shouldDeliver in
            startedExpectation.fulfill()
            do {
                try await Task.sleep(nanoseconds: 5_000_000_000)
                if shouldDeliver() {
                    deliveredLock.withLock { deliveredCount += 1 }
                }
            } catch {
                if shouldDeliver() {
                    deliveredLock.withLock { deliveredCount += 1 }
                }
                cancelledExpectation.fulfill()
            }
        }
        XCTAssertTrue(launched)
        await fulfillment(of: [startedExpectation], timeout: 1.0)

        let cancelStart = Date()
        tracker.cancelAll()
        await fulfillment(of: [cancelledExpectation], timeout: 1.0)
        let elapsedMs = Int64(Date().timeIntervalSince(cancelStart) * 1_000)

        XCTAssertLessThan(
            elapsedMs,
            NetworkHandoverRecoveryPolicy.httpCancelAbortBoundMs,
            "HTTP cancellation must abort within 1 second"
        )
        XCTAssertTrue(tracker.cancelled)
        XCTAssertEqual(deliveredLock.withLock { deliveredCount }, 0)

        // New tasks submitted after cancellation are refused immediately.
        var lateTaskRan = false
        let launchedAfterCancel = tracker.run { _ in
            lateTaskRan = true
        }
        XCTAssertFalse(launchedAfterCancel)
        XCTAssertFalse(lateTaskRan)
    }

    @MainActor
    func testSessionLifecycleStoreCancelLoginAndTypedDisconnectNotice() {
        let suiteName = "LoginAttemptCoordinatorTests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            XCTFail("Failed to create UserDefaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = SessionLifecycleStore(defaults: defaults)

        var cancelRequestedCount = 0
        store.onCancelLoginRequested = {
            cancelRequestedCount += 1
        }
        store.cancelLogin()
        XCTAssertEqual(cancelRequestedCount, 1)

        // User-initiated logout must not record a disconnect notice.
        store.recordUnexpectedDisconnectNotice(
            reason: "User logged out",
            regionName: "Ahern",
            timestampMs: 1_000,
            userInitiatedLogout: true
        )
        XCTAssertNil(store.sessionDisconnectNotice)

        // Unexpected disconnect records typed notice with formatted detail and region label.
        store.recordUnexpectedDisconnectNotice(
            reason: "Connection lost",
            regionName: "Ahern",
            timestampMs: 2_000
        )
        XCTAssertEqual(store.sessionDisconnectNotice?.formattedDetail(), "Connection lost in Ahern.")
        XCTAssertEqual(store.sessionDisconnectNotice?.reconnectLabel, "Reconnect to Ahern")

        // Blank reason and missing region fall back to defaults.
        store.recordUnexpectedDisconnectNotice(
            reason: "   ",
            regionName: nil,
            timestampMs: 3_000
        )
        XCTAssertEqual(
            store.sessionDisconnectNotice?.formattedDetail(),
            "The simulator stopped responding."
        )
        XCTAssertEqual(store.sessionDisconnectNotice?.reconnectLabel, "Reconnect")

        // Dismiss clears notice.
        store.dismissSessionDisconnectNotice()
        XCTAssertNil(store.sessionDisconnectNotice)

        // Logout also clears any existing notice.
        store.recordUnexpectedDisconnectNotice(
            reason: "Network dropped",
            regionName: "Sandboxes",
            timestampMs: 4_000
        )
        XCTAssertNotNil(store.sessionDisconnectNotice)
        store.logout()
        XCTAssertNil(store.sessionDisconnectNotice)
    }

    func testDisconnectBannerReconnectGatingRequiresValidCredentialsAndTos() {
        XCTAssertTrue(
            NetworkHandoverRecoveryPolicy.canReconnect(
                working: false,
                name: "Ada Resident",
                password: "secret",
                tosAccepted: true
            )
        )
        XCTAssertFalse(
            NetworkHandoverRecoveryPolicy.canReconnect(
                working: true,
                name: "Ada Resident",
                password: "secret",
                tosAccepted: true
            )
        )
        XCTAssertFalse(
            NetworkHandoverRecoveryPolicy.canReconnect(
                working: false,
                name: "   ",
                password: "secret",
                tosAccepted: true
            )
        )
        XCTAssertFalse(
            NetworkHandoverRecoveryPolicy.canReconnect(
                working: false,
                name: "Ada Resident",
                password: "",
                tosAccepted: true
            )
        )
        XCTAssertFalse(
            NetworkHandoverRecoveryPolicy.canReconnect(
                working: false,
                name: "Ada Resident",
                password: "secret",
                tosAccepted: false
            )
        )
    }
}
