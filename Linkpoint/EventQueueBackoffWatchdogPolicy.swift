// Linkpoint for iOS — duration-gated EventQueue backoff +
// watchdog liveness (mirror cycle 517).
//
// Swift translation of Android PR #378, merge
// 4d6b9f65d89ce55e1e03776508bd6e72abe76e0c (feature
// 607d996601ebdc56df7beb180bbf7d1b9c68efbb, base dbda1e28,
// 5 files +930/-82), read exactly via PAT route. Substantive
// files: core Caps.kt +21/-5, ViewerSession.kt +197/-77,
// EventQueueBackoffAndWatchdogTest.kt +709. The two
// SharedTextureCacheCoordinator lines are an unrelated
// compile fix, not mirrored here. No Xcode here —
// UNVERIFIED-ON-APPLE.
//
// Supersedes the EventQueue step in
// NetworkHandoverRecoveryPolicy (cycle 424), which still
// treats 499/502/503/504 as unconditional held polls with
// linear backoff and misses 410. Live wiring of the poll
// loop / watchdog to this policy is catch-up G-517-1;
// this slice is the pure decision surface + vectors.
//
// iOS parameters (translation, never Android/macOS copy):
// single-window, strict lifecycle. Elapsed time is ACTIVE
// elapsed (SuspendingClock / scenePhase .active spans):
// a poll suspended in background must not let wall/monotonic
// suspension inflate a fast 499/502 into a "held" poll, and
// the watchdog defers while backgrounded instead of
// counting a recovery attempt against a suspended app.
// NWPathMonitor supplies isOnline. Pure value types only.
//
// Defects not copied: Android backoff multiplication can
// overflow for a huge configured base (saturating here);
// watchdog/held classification has no suspension guard
// (sceneActive gate here); seed retry telemetry is
// first-or-every-5th, kept explicit as shouldLogRetry.

import Foundation

enum EventQueueBackoffWatchdogPolicy {
    // Android constants, exact.
    static let minHeldPollMs: Int64 = 5_000
    static let maxBackoffMs: Int64 = 30_000
    static let baseBackoffMs: Int64 = 1_000
    static let maxTransientFailures = 15
    static let staleTimeoutMs: Int64 = 90_000
    static let maxWatchdogRecoveries = 2
    static let maxSeedTransientRetries = 15
    static let seedFetchMaxBackoffMs: Int64 = 30_000

    // MARK: - Backoff (Caps.EventQueue.transientBackoffMs)

    /// Bounded exponential: base * 2^(failures-1), shift
    /// capped at 10, result capped at min(base*30, 30 s).
    /// failures is the post-increment count (1-based).
    /// Saturating: never overflows for any configured base.
    static func transientBackoffMs(
        failures: Int, baseBackoffMs base: Int64 = baseBackoffMs
    ) -> Int64 {
        if base <= 0 || failures <= 0 { return 0 }
        let cap = min(saturatingMultiply(base, 30), maxBackoffMs)
        let shift = min(max(failures - 1, 0), 10)
        return min(saturatingMultiply(base, Int64(1) << Int64(shift)), cap)
    }

    /// Seed-fetch backoff: same shape, shift capped at 5,
    /// cap 30 s flat (ViewerSession seed retry loop).
    static func seedBackoffMs(
        failures: Int, baseBackoffMs base: Int64 = baseBackoffMs
    ) -> Int64 {
        if base <= 0 || failures <= 0 { return 0 }
        let shift = min(max(failures - 1, 0), 5)
        return min(saturatingMultiply(base, Int64(1) << Int64(shift)),
                   seedFetchMaxBackoffMs)
    }

    static func saturatingMultiply(_ a: Int64, _ b: Int64) -> Int64 {
        if a <= 0 || b <= 0 { return 0 }
        if a > Int64.max / b { return Int64.max }
        return a * b
    }

    // MARK: - Poll classification (Caps.EventQueue.run)

    enum PollDecision: Equatable {
        /// Offline or backgrounded: ack kept, no failure
        /// counted, classification deferred.
        case waitForActiveOnline
        /// 404/410: queue gone, exit immediately.
        case gone(status: Int)
        /// 499/502 after a genuinely held poll
        /// (active elapsed >= minHeldPollMs): failures
        /// reset to 0, onPollSuccess, ack kept.
        case heldPollContinue
        /// 2xx: deliver events, failures reset to 0.
        case deliverAndContinue
        /// Transient: failures is post-increment count.
        case transientFailure(failures: Int, backoffMs: Int64)
        /// Failure budget exhausted: exit MAX_FAILURES.
        case maxFailures
    }

    /// One poll outcome. `failuresBefore` is the count
    /// before this outcome; `activeElapsedMs` excludes
    /// background suspension. Immediate 499/502 and every
    /// 503/504 (held or not) are transient failures.
    static func pollDecision(
        status: Int?, activeElapsedMs: Int64, failuresBefore: Int,
        isOnline: Bool, sceneActive: Bool = true,
        minHeldPollMs: Int64 = minHeldPollMs,
        maxTransientFailures: Int = maxTransientFailures,
        baseBackoffMs base: Int64 = baseBackoffMs
    ) -> PollDecision {
        if !isOnline || !sceneActive { return .waitForActiveOnline }
        if let status {
            if status == 404 || status == 410 { return .gone(status: status) }
            if (status == 499 || status == 502)
                && max(activeElapsedMs, 0) >= minHeldPollMs {
                return .heldPollContinue
            }
            if (200 ..< 300).contains(status) { return .deliverAndContinue }
        }
        let failures = max(failuresBefore, 0) + 1
        if failures >= maxTransientFailures { return .maxFailures }
        return .transientFailure(
            failures: failures,
            backoffMs: transientBackoffMs(failures: failures, baseBackoffMs: base)
        )
    }

    // MARK: - Seed-capability fetch retry (startCaps loop)

    enum SeedDecision: Equatable {
        /// Seed changed or session disconnecting: abort.
        case abortStale
        /// Permanent (non-retryable) seed error: record
        /// CAPS_FETCH_GONE, clear caps, clean disconnect
        /// with notice — never silently exit.
        case permanentGoneDisconnect
        /// Offline: pause until online; retry budget and
        /// failure count are NOT consumed.
        case pauseOffline
        /// Retry in-loop after backoff. attempt is the
        /// post-increment count; telemetry on 1st and
        /// every 5th attempt.
        case retry(attempt: Int, backoffMs: Int64, shouldLogRetry: Bool)
        /// 15 transient attempts exhausted: give up.
        case exhausted(attempt: Int)
        /// Seed already consumed: never re-POST it; reuse
        /// the existing EventQueueGet cap after one base
        /// backoff delay.
        case reuseExistingCap(delayMs: Int64)
        /// Seed consumed and no EventQueueGet cap: surface
        /// the error and exit the caps loop.
        case consumedNoCapSurfaceError
    }

    static func seedDecision(
        failuresBefore: Int, isOnline: Bool, seedConsumed: Bool,
        hasEventQueueCap: Bool, isNonRetryable: Bool,
        seedStillCurrent: Bool = true,
        disconnecting: Bool = false,
        baseBackoffMs base: Int64 = baseBackoffMs
    ) -> SeedDecision {
        if !seedStillCurrent || disconnecting { return .abortStale }
        if isNonRetryable { return .permanentGoneDisconnect }
        if !isOnline { return .pauseOffline }
        if seedConsumed {
            return hasEventQueueCap
                ? .reuseExistingCap(delayMs: max(base, 0))
                : .consumedNoCapSurfaceError
        }
        let attempt = max(failuresBefore, 0) + 1
        if attempt >= maxSeedTransientRetries {
            return .exhausted(attempt: attempt)
        }
        return .retry(
            attempt: attempt,
            backoffMs: seedBackoffMs(failures: attempt, baseBackoffMs: base),
            shouldLogRetry: attempt == 1 || attempt % 5 == 0
        )
    }

    // MARK: - Watchdog liveness (checkEventQueueLiveness)

    enum WatchdogDecision: Equatable {
        case noAction
        /// Restart caps. Preserve lastEventQueueAck and
        /// the single-use seed rule; do NOT refresh
        /// lastEventQueueOkAt or reset the attempt count
        /// (only a fresh poll success does that).
        case restart(attempt: Int, reuseExistingCaps: Bool)
        /// Attempts exceeded maxWatchdogRecoveries: clear
        /// caps, clean teardown, Disconnected notice.
        case disconnectExhausted(attempt: Int)
    }

    /// `nowMs`/`lastOkAtMs`/`startedAtMs` are monotonic
    /// active-time stamps; 0 means never. Stalled is
    /// strictly greater than staleTimeoutMs past the
    /// later of last success and (re)start.
    static func watchdogDecision(
        connected: Bool, recoveryInProgress: Bool,
        handoverInProgress: Bool, recoveryPending: Bool,
        isOnline: Bool, sceneActive: Bool = true,
        hasEventQueueCap: Bool, seedBlank: Bool,
        seedConsumed: Bool, capsActive: Bool,
        nowMs: Int64, lastOkAtMs: Int64, startedAtMs: Int64,
        attemptsBefore: Int,
        staleTimeoutMs: Int64 = staleTimeoutMs,
        maxRecoveries: Int = maxWatchdogRecoveries
    ) -> WatchdogDecision {
        if !connected || recoveryInProgress || handoverInProgress
            || recoveryPending || !isOnline || !sceneActive {
            return .noAction
        }
        let needsInitialSeed = !seedBlank && !seedConsumed
        if !hasEventQueueCap && !needsInitialSeed { return .noAction }
        let refAt = max(lastOkAtMs, startedAtMs)
        let stalled = hasEventQueueCap && refAt > 0
            && (nowMs - refAt) > staleTimeoutMs
        if capsActive && !stalled { return .noAction }
        let attempt = max(attemptsBefore, 0) + 1
        if attempt > maxRecoveries {
            return .disconnectExhausted(attempt: attempt)
        }
        return .restart(attempt: attempt,
                        reuseExistingCaps: hasEventQueueCap)
    }
}
