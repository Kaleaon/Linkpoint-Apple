// Mirror cycle 645 (iOS) tests: base f9daa792..4d4101fc
// session-recovery coordination (PR #33). UNVERIFIED-ON-APPLE.
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class SessionRecoveryPolicy645Tests: XCTestCase {
    typealias P = SessionRecoveryPolicy645

    func testConstantsAndBackoff() {
        XCTAssertEqual(P.capsRecoveryMaxRetries, 3)
        XCTAssertEqual(P.circuitRecoveryMaxRetries, 2)
        XCTAssertEqual(P.maxEventQueueRecoveries, 3)
        XCTAssertEqual(P.effectiveMaxRetries(0), 1)
        XCTAssertEqual(P.effectiveMaxRetries(9), 9)
        XCTAssertEqual(P.backoffMs(attempt: 1), 1_000)
        XCTAssertEqual(P.backoffMs(attempt: 2), 2_000)
        XCTAssertEqual(P.backoffMs(attempt: 3), 4_000)
        XCTAssertEqual(P.backoffMs(attempt: 30), 4_000)
    }

    func testSanitize() {
        XCTAssertEqual(P.sanitizeMessage(nil), "Unknown error")
        XCTAssertEqual(P.sanitizeMessage("  "), "Unknown error")
        XCTAssertEqual(
            P.sanitizeMessage("token=abc123 failed"),
            "token=[REDACTED] failed"
        )
        XCTAssertEqual(
            P.sanitizeMessage("Authorization: Bearer xyz"),
            "Authorization:[REDACTED]"
        )
        XCTAssertEqual(
            P.sanitizeMessage("hdr Bearer abc.def end"),
            "hdr Bearer [REDACTED] end"
        )
        let details = P.sanitizeDetails(
            ["password": "hunter2", "region": "Ahern", "note": nil]
        )
        XCTAssertEqual(details["password"], "[REDACTED]")
        XCTAssertEqual(details["region"], "Ahern")
        XCTAssertEqual(details["note"], "null")
    }

    func testExhaustThenManualRetry() {
        var c = P.Coordinator()
        c.enqueue(.init(
            id: "t1", category: "caps", code: P.capsRecoveryCode,
            maxRetries: P.capsRecoveryMaxRetries
        ))
        for attempt in 1 ... 3 {
            XCTAssertEqual(
                c.beginAttempt(id: "t1"),
                .run(attempt: attempt, maxRetries: 3,
                     backoffMs: P.backoffMs(attempt: attempt))
            )
            let decision = c.recordFailure(id: "t1", rawError: "boom")
            if attempt < 3 {
                XCTAssertEqual(
                    decision,
                    .retryAfter(ms: P.backoffMs(attempt: attempt))
                )
            } else {
                XCTAssertEqual(
                    decision,
                    .exhausted(
                        message: "Operation failed after 3 retries: boom"
                    )
                )
            }
        }
        XCTAssertTrue(c.canRetry)
        XCTAssertEqual(c.activeErrorCode, P.capsRecoveryCode)
        XCTAssertEqual(c.beginAttempt(id: "t1"), .exhausted)
        XCTAssertTrue(c.manualRetry(id: "t1"))
        XCTAssertFalse(c.canRetry)
        XCTAssertEqual(
            c.beginAttempt(id: "t1"),
            .run(attempt: 1, maxRetries: 3, backoffMs: 1_000)
        )
        c.recordSuccess(id: "t1")
        XCTAssertNil(c.activeErrorCode)
        XCTAssertEqual(c.beginAttempt(id: "t1"), .notQueued)
    }

    func testOfflineAndBackgroundPause() {
        var c = P.Coordinator(isOnline: false)
        c.enqueue(.init(
            id: "t2", category: "circuit", code: P.circuitRecoveryCode,
            maxRetries: P.circuitRecoveryMaxRetries
        ))
        XCTAssertEqual(c.beginAttempt(id: "t2"), .pausedOffline)
        c.isOnline = true
        c.appIsActive = false
        XCTAssertEqual(c.beginAttempt(id: "t2"), .pausedBackground)
        XCTAssertFalse(c.isRetrying)
        c.appIsActive = true
        XCTAssertEqual(
            c.beginAttempt(id: "t2"),
            .run(attempt: 1, maxRetries: 2, backoffMs: 1_000)
        )
        XCTAssertEqual(c.beginAttempt(id: "t2"), .alreadyRunning)
        c.isOnline = false
        XCTAssertEqual(
            c.recordFailure(id: "t2", rawError: "drop"), .pausedOffline
        )
    }

    func testCancelPendingPreservesExhausted() {
        var c = P.Coordinator()
        c.enqueue(.init(
            id: "a", category: "caps", code: P.capsRecoveryCode,
            maxRetries: 1
        ))
        c.enqueue(.init(
            id: "b", category: "circuit", code: P.circuitRecoveryCode,
            maxRetries: 2
        ))
        _ = c.beginAttempt(id: "a")
        _ = c.recordFailure(id: "a", rawError: "x")
        c.cancelPending(clearExhausted: false)
        XCTAssertEqual(c.exhaustedTasks.map(\.id), ["a"])
        XCTAssertTrue(c.canRetry)
        XCTAssertEqual(c.manualRetryAll(), 1)
        c.cancelPending(clearExhausted: true)
        XCTAssertTrue(c.exhaustedTasks.isEmpty)
        XCTAssertFalse(c.canRetry)
    }

    func testEventQueueExitGate() {
        XCTAssertEqual(
            P.eventQueueExitDecision(
                cancelled: true, intentionalLogout: false,
                gate: .connected, seedIsBlank: false,
                consecutiveRecoveries: 0, rawMessage: "m"
            ), .ignoreCancelled
        )
        XCTAssertEqual(
            P.eventQueueExitDecision(
                cancelled: false, intentionalLogout: true,
                gate: .connected, seedIsBlank: false,
                consecutiveRecoveries: 0, rawMessage: "m"
            ), .ignoreLoggingOutOrDisconnected
        )
        XCTAssertEqual(
            P.eventQueueExitDecision(
                cancelled: false, intentionalLogout: false,
                gate: .connected, seedIsBlank: true,
                consecutiveRecoveries: 0, rawMessage: "token=abc"
            ), .failNoSeed(message: "token=[REDACTED]")
        )
        XCTAssertEqual(
            P.eventQueueExitDecision(
                cancelled: false, intentionalLogout: false,
                gate: .connected, seedIsBlank: false,
                consecutiveRecoveries: 3, rawMessage: "gone"
            ),
            .failRecoveryCap(
                message: "Operation failed after 3 retries: gone"
            )
        )
        XCTAssertEqual(
            P.eventQueueExitDecision(
                cancelled: false, intentionalLogout: false,
                gate: .connected, seedIsBlank: false,
                consecutiveRecoveries: 2, rawMessage: "gone"
            ), .scheduleCapsRecovery
        )
    }

    func testBannerRetryOnlyWhenFailedAndCanRetry() {
        var c = P.Coordinator()
        c.enqueue(.init(
            id: "a", category: "caps", code: P.capsRecoveryCode,
            maxRetries: 1
        ))
        _ = c.beginAttempt(id: "a")
        _ = c.recordFailure(id: "a", rawError: "x")
        let banner = P.banner(
            phase: .failed, attempt: 1, maxRetries: 1, coordinator: c
        )
        XCTAssertTrue(banner.showsRetryButton)
        XCTAssertEqual(banner.retryTargetPt, 44)
        c.appIsActive = false
        XCTAssertFalse(
            P.banner(
                phase: .failed, attempt: 1, maxRetries: 1, coordinator: c
            ).showsRetryButton
        )
    }
}
