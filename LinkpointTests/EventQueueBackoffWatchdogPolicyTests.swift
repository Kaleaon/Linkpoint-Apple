import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Mirror cycle 517 vectors for Android PR #378
/// (duration-gated EventQueue backoff + watchdog).
/// UNVERIFIED-ON-APPLE until Appetize/Xcode runs them.
final class EventQueueBackoffWatchdogPolicyTests: XCTestCase {
    typealias P = EventQueueBackoffWatchdogPolicy

    func testHeld499And502Reset() {
        for status in [499, 502] {
            XCTAssertEqual(
                P.pollDecision(status: status, activeElapsedMs: 5_000,
                               failuresBefore: 7, isOnline: true),
                .heldPollContinue
            )
            XCTAssertEqual(
                P.pollDecision(status: status, activeElapsedMs: 44_000,
                               failuresBefore: 7, isOnline: true),
                .heldPollContinue
            )
        }
    }

    func testImmediate499And502AreTransient() {
        for status in [499, 502] {
            XCTAssertEqual(
                P.pollDecision(status: status, activeElapsedMs: 4_999,
                               failuresBefore: 0, isOnline: true),
                .transientFailure(failures: 1, backoffMs: 1_000)
            )
        }
    }

    func test503And504AlwaysTransientEvenHeld() {
        for status in [503, 504] {
            XCTAssertEqual(
                P.pollDecision(status: status, activeElapsedMs: 60_000,
                               failuresBefore: 1, isOnline: true),
                .transientFailure(failures: 2, backoffMs: 2_000)
            )
        }
    }

    func testGoneAndDeliver() {
        XCTAssertEqual(P.pollDecision(status: 404, activeElapsedMs: 0,
                                      failuresBefore: 0, isOnline: true),
                       .gone(status: 404))
        XCTAssertEqual(P.pollDecision(status: 410, activeElapsedMs: 0,
                                      failuresBefore: 0, isOnline: true),
                       .gone(status: 410))
        XCTAssertEqual(P.pollDecision(status: 200, activeElapsedMs: 10,
                                      failuresBefore: 3, isOnline: true),
                       .deliverAndContinue)
    }

    func testOfflineAndBackgroundDeferWithoutCounting() {
        XCTAssertEqual(P.pollDecision(status: 502, activeElapsedMs: 0,
                                      failuresBefore: 14, isOnline: false),
                       .waitForActiveOnline)
        // Suspension-inflated elapsed must not fake a held poll.
        XCTAssertEqual(P.pollDecision(status: 502, activeElapsedMs: 600_000,
                                      failuresBefore: 0, isOnline: true,
                                      sceneActive: false),
                       .waitForActiveOnline)
    }

    func testMaxFailuresAndBackoffShape() {
        XCTAssertEqual(P.pollDecision(status: nil, activeElapsedMs: 0,
                                      failuresBefore: 14, isOnline: true),
                       .maxFailures)
        XCTAssertEqual(P.transientBackoffMs(failures: 1), 1_000)
        XCTAssertEqual(P.transientBackoffMs(failures: 2), 2_000)
        XCTAssertEqual(P.transientBackoffMs(failures: 5), 16_000)
        XCTAssertEqual(P.transientBackoffMs(failures: 6), 30_000)
        XCTAssertEqual(P.transientBackoffMs(failures: 99), 30_000)
        XCTAssertEqual(P.transientBackoffMs(failures: 3, baseBackoffMs: 0), 0)
        // Saturating, never overflow (Android defect not copied).
        XCTAssertEqual(P.transientBackoffMs(failures: 3,
                                            baseBackoffMs: Int64.max),
                       30_000)
    }

    func testSeedRetryOfflinePermanentAndExhaustion() {
        XCTAssertEqual(
            P.seedDecision(failuresBefore: 0, isOnline: false,
                           seedConsumed: false, hasEventQueueCap: false,
                           isNonRetryable: false),
            .pauseOffline
        )
        XCTAssertEqual(
            P.seedDecision(failuresBefore: 0, isOnline: true,
                           seedConsumed: false, hasEventQueueCap: false,
                           isNonRetryable: true),
            .permanentGoneDisconnect
        )
        XCTAssertEqual(
            P.seedDecision(failuresBefore: 0, isOnline: true,
                           seedConsumed: false, hasEventQueueCap: false,
                           isNonRetryable: false),
            .retry(attempt: 1, backoffMs: 1_000, shouldLogRetry: true)
        )
        XCTAssertEqual(
            P.seedDecision(failuresBefore: 4, isOnline: true,
                           seedConsumed: false, hasEventQueueCap: false,
                           isNonRetryable: false),
            .retry(attempt: 5, backoffMs: 16_000, shouldLogRetry: true)
        )
        XCTAssertEqual(
            P.seedDecision(failuresBefore: 14, isOnline: true,
                           seedConsumed: false, hasEventQueueCap: false,
                           isNonRetryable: false),
            .exhausted(attempt: 15)
        )
        XCTAssertEqual(
            P.seedDecision(failuresBefore: 0, isOnline: true,
                           seedConsumed: true, hasEventQueueCap: true,
                           isNonRetryable: false),
            .reuseExistingCap(delayMs: 1_000)
        )
        XCTAssertEqual(
            P.seedDecision(failuresBefore: 0, isOnline: true,
                           seedConsumed: true, hasEventQueueCap: false,
                           isNonRetryable: false),
            .consumedNoCapSurfaceError
        )
    }

    private func watchdog(
        capsActive: Bool = true, now: Int64 = 200_000,
        lastOk: Int64 = 0, started: Int64 = 100_000,
        attempts: Int = 0, hasCap: Bool = true,
        seedBlank: Bool = false, seedConsumed: Bool = true,
        sceneActive: Bool = true, connected: Bool = true
    ) -> P.WatchdogDecision {
        P.watchdogDecision(
            connected: connected, recoveryInProgress: false,
            handoverInProgress: false, recoveryPending: false,
            isOnline: true, sceneActive: sceneActive,
            hasEventQueueCap: hasCap, seedBlank: seedBlank,
            seedConsumed: seedConsumed, capsActive: capsActive,
            nowMs: now, lastOkAtMs: lastOk, startedAtMs: started,
            attemptsBefore: attempts
        )
    }

    func testWatchdogStalledInactiveAndExhausted() {
        // Exactly at the timeout is not stalled (strict >).
        XCTAssertEqual(watchdog(now: 190_000), .noAction)
        XCTAssertEqual(watchdog(now: 190_001),
                       .restart(attempt: 1, reuseExistingCaps: true))
        XCTAssertEqual(watchdog(capsActive: false, now: 100_001),
                       .restart(attempt: 1, reuseExistingCaps: true))
        XCTAssertEqual(watchdog(attempts: 2),
                       .disconnectExhausted(attempt: 3))
        // Fresh success moves the reference.
        XCTAssertEqual(watchdog(lastOk: 195_000), .noAction)
    }

    func testWatchdogGuards() {
        XCTAssertEqual(watchdog(connected: false), .noAction)
        XCTAssertEqual(watchdog(sceneActive: false), .noAction)
        // No cap and no initial seed: nothing to supervise.
        XCTAssertEqual(watchdog(capsActive: false, hasCap: false,
                                seedBlank: true),
                       .noAction)
        // Initial seed pending + inactive: restart without reuse.
        XCTAssertEqual(watchdog(capsActive: false, hasCap: false,
                                seedConsumed: false),
                       .restart(attempt: 1, reuseExistingCaps: false))
    }
}
