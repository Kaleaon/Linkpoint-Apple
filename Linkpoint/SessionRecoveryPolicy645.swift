// Mirror cycle 645 (iOS): session-recovery coordination policy.
//
// Origin: linkpoint-base f9daa792..4d4101fc (22 commits, PRs
// #27/#32/#33/#36/#38). The substantive contract mirrored here is
// PR #33 (4bd2a1b1) "Coordinate session recovery with error and
// network managers": ErrorRecoveryManager gains attempt/success/
// exhausted callbacks, a dead-letter (exhausted) queue with manual
// retry, single-run guard, offline pause, cancellable pending
// jobs, message sanitization, and ViewerSession wires caps
// (EVENT_QUEUE_RECOVERY, max 3) and circuit (CIRCUIT_RECOVERY,
// max 2) recovery through it, surfacing canRetry only when the
// exhausted queue is non-empty. Also in range, credited not
// duplicated: BaseHttp extraction (#27, appleMain HttpCFNetwork
// now delegates), CapabilityAssetCache single-flight (#36),
// unused-import removal (#32), native release workflow (#38) —
// those are base-internal; the shell owes no copy of them, only
// the recovery surface the user sees and taps.
//
// iOS parameters (translation, never a macOS/Android copy):
// touch, single-window phone/tablet, safe areas owned by the
// shell, strict lifecycle/background limits, iOS sandbox. The
// shell feeds NWPathMonitor online state and scenePhase into
// this pure policy; background/inactive DEFERS attempt execution
// exactly like offline (iOS suspends the process — no retry is
// faked in the background, it resumes on .active). The manual
// retry affordance is a 44 pt touch target. Pure value types:
// no SwiftUI/UIKit/Network imports. Execution (caps refetch,
// circuit re-entry) stays in linkpoint-base; this policy only
// decides. UNVERIFIED-ON-APPLE: no Xcode on this VM.

import Foundation

enum SessionRecoveryPolicy645 {
    // Base constants, exact (ViewerSession / ErrorRecoveryManager).
    static let maxEventQueueRecoveries = 3
    static let capsRecoveryMaxRetries = 3
    static let circuitRecoveryMaxRetries = 2
    static let defaultMaxRetries = 3
    static let baseBackoffMs: Int64 = 1_000
    static let maxBackoffMs: Int64 = 4_000
    static let telemetryCap = 100
    static let minTouchTargetPt: Double = 44

    static let capsRecoveryCode = "EVENT_QUEUE_RECOVERY"
    static let circuitRecoveryCode = "CIRCUIT_RECOVERY"

    /// Base: maxRetries.coerceAtLeast(1) — no upper cap (the old
    /// minOf(maxRetries, 3) cap was removed in this range).
    static func effectiveMaxRetries(_ requested: Int) -> Int {
        max(requested, 1)
    }

    /// Base: min(base * 2^(attempt-1), max), shift capped at 20.
    /// `attempt` is 1-based (attempts already incremented).
    static func backoffMs(attempt: Int) -> Int64 {
        let shift = min(max(attempt - 1, 0), 20)
        return min(baseBackoffMs * (Int64(1) << Int64(shift)), maxBackoffMs)
    }

    // MARK: - Sanitization (base sanitizeMessage / sanitizeMap)

    private static let sensitiveKeys: Set<String> = [
        "password", "pass", "token", "mfatoken", "mfahash", "auth",
        "authorization", "cookie", "secret", "credential",
        "credentials", "email", "ssn",
    ]

    private static let kvPattern =
        "(?i)\\b(password|passwd|pass|token|mfa_?token|mfa_?hash|" +
        "authorization|auth|cookie|secret|credentials?|session_?id|" +
        "secure_?session_?id|api_?key)\\s*([=:])\\s*(?:Bearer\\s+)?" +
        "([^\\s&;,)\"']+)"
    private static let bearerPattern = "(?i)\\bBearer\\s+[^\\s&;,)\"']+"

    static func sanitizeMessage(_ raw: String?) -> String {
        guard let raw, !raw.trimmingCharacters(in: .whitespaces).isEmpty
        else { return "Unknown error" }
        var result = raw
        if let regex = try? NSRegularExpression(pattern: kvPattern) {
            let range = NSRange(result.startIndex..., in: result)
            result = regex.stringByReplacingMatches(
                in: result, range: range, withTemplate: "$1$2[REDACTED]"
            )
        }
        if let regex = try? NSRegularExpression(pattern: bearerPattern) {
            let range = NSRange(result.startIndex..., in: result)
            result = regex.stringByReplacingMatches(
                in: result, range: range, withTemplate: "Bearer [REDACTED]"
            )
        }
        return result
    }

    static func sanitizeDetails(
        _ details: [String: String?]
    ) -> [String: String] {
        var out: [String: String] = [:]
        for (key, value) in details {
            let lower = key.lowercased()
            if sensitiveKeys.contains(lower) || lower.contains("pass") ||
                lower.contains("token") || lower.contains("secret") {
                out[key] = "[REDACTED]"
            } else {
                out[key] = value.map(sanitizeMessage) ?? "null"
            }
        }
        return out
    }

    // MARK: - Recovery task state machine

    enum TaskStatus: Equatable {
        case queued, running, exhausted, succeeded, cancelled
    }

    struct RecoveryTask: Equatable {
        let id: String
        let category: String
        let code: String
        let maxRetries: Int
        private(set) var attempts = 0
        private(set) var status: TaskStatus = .queued
        private(set) var lastError: String?

        init(id: String, category: String, code: String, maxRetries: Int) {
            self.id = id
            self.category = category
            self.code = code
            self.maxRetries = SessionRecoveryPolicy645
                .effectiveMaxRetries(maxRetries)
        }

        mutating func markRunning() { status = .running; attempts += 1 }
        mutating func markQueued() { status = .queued }
        mutating func markExhausted(error: String) {
            status = .exhausted
            lastError = error
        }

        mutating func markSucceeded() { status = .succeeded }
        mutating func markCancelled() { status = .cancelled }
        mutating func resetForManualRetry() {
            attempts = 0
            lastError = nil
            status = .queued
        }
    }

    enum BeginDecision: Equatable {
        case run(attempt: Int, maxRetries: Int, backoffMs: Int64)
        case pausedOffline
        case pausedBackground
        case alreadyRunning
        case notQueued
        case exhausted
    }

    enum FailureDecision: Equatable {
        case retryAfter(ms: Int64)
        case pausedOffline
        case pausedBackground
        case exhausted(message: String)
    }

    /// Pure coordinator mirroring the base queue semantics. The
    /// shell owns timers/tasks; this type owns every decision.
    struct Coordinator: Equatable {
        private(set) var tasks: [RecoveryTask] = []
        private(set) var activeErrorCode: String?
        var isOnline: Bool
        var appIsActive: Bool

        init(isOnline: Bool = true, appIsActive: Bool = true) {
            self.isOnline = isOnline
            self.appIsActive = appIsActive
        }

        var exhaustedTasks: [RecoveryTask] {
            tasks.filter { $0.status == .exhausted }
        }

        /// Base failSessionRecovery: canRetry only when the
        /// dead-letter queue is non-empty. iOS adds foreground:
        /// a backgrounded app cannot run the retry the user taps.
        var canRetry: Bool { !exhaustedTasks.isEmpty && appIsActive }

        var isRetrying: Bool {
            isOnline && appIsActive &&
                tasks.contains { $0.status == .queued || $0.status == .running }
        }

        mutating func enqueue(_ task: RecoveryTask) {
            tasks.append(task)
        }

        private func index(of id: String) -> Int? {
            tasks.firstIndex { $0.id == id }
        }

        /// Single-run guard + offline/background pause, checked
        /// before every attempt exactly as base executeTask does.
        mutating func beginAttempt(id: String) -> BeginDecision {
            guard let i = index(of: id) else { return .notQueued }
            switch tasks[i].status {
            case .running: return .alreadyRunning
            case .exhausted: return .exhausted
            case .succeeded, .cancelled: return .notQueued
            case .queued: break
            }
            if !isOnline { return .pausedOffline }
            if !appIsActive { return .pausedBackground }
            if tasks[i].attempts >= tasks[i].maxRetries {
                return .exhausted
            }
            tasks[i].markRunning()
            return .run(
                attempt: tasks[i].attempts,
                maxRetries: tasks[i].maxRetries,
                backoffMs: SessionRecoveryPolicy645
                    .backoffMs(attempt: tasks[i].attempts)
            )
        }

        mutating func recordSuccess(id: String) {
            guard let i = index(of: id) else { return }
            tasks[i].markSucceeded()
            if activeErrorCode == tasks[i].code { activeErrorCode = nil }
        }

        /// Cancellation is not a failure (base rethrows
        /// CancellationException): the shell calls cancel, never
        /// recordFailure, for a cancelled attempt.
        mutating func recordFailure(
            id: String, rawError: String?
        ) -> FailureDecision {
            guard let i = index(of: id) else {
                return .exhausted(message: "Unknown error")
            }
            let sanitized = SessionRecoveryPolicy645
                .sanitizeMessage(rawError)
            if tasks[i].attempts < tasks[i].maxRetries {
                tasks[i].markQueued()
                if !isOnline { return .pausedOffline }
                if !appIsActive { return .pausedBackground }
                return .retryAfter(
                    ms: SessionRecoveryPolicy645
                        .backoffMs(attempt: tasks[i].attempts)
                )
            }
            tasks[i].markExhausted(error: sanitized)
            activeErrorCode = tasks[i].code
            return .exhausted(
                message: "Operation failed after " +
                    "\(tasks[i].maxRetries) retries: \(sanitized)"
            )
        }

        /// Base retryExhaustedTask: reset attempts, re-queue.
        mutating func manualRetry(id: String) -> Bool {
            guard let i = index(of: id),
                  tasks[i].status == .exhausted else { return false }
            tasks[i].resetForManualRetry()
            return true
        }

        /// Base retryAllExhausted / ViewerSession.retryRecovery.
        mutating func manualRetryAll() -> Int {
            var count = 0
            for i in tasks.indices where tasks[i].status == .exhausted {
                tasks[i].resetForManualRetry()
                count += 1
            }
            return count
        }

        /// Base cancelPendingTasks (logout/teardown/connect):
        /// queued+running are cancelled; exhausted survive only
        /// when preserveRecoveryFailure keeps them for canRetry.
        mutating func cancelPending(clearExhausted: Bool) {
            for i in tasks.indices {
                switch tasks[i].status {
                case .queued, .running:
                    tasks[i].markCancelled()
                case .exhausted where clearExhausted:
                    tasks[i].markCancelled()
                default:
                    break
                }
            }
            if clearExhausted { activeErrorCode = nil }
        }
    }

    // MARK: - Event-queue exit gate (base handleEventQueueExit)

    enum SessionGate: Equatable {
        case connected, recovering, loggingOut, disconnected, other
    }

    enum EventQueueExitDecision: Equatable {
        case ignoreCancelled
        case ignoreLoggingOutOrDisconnected
        case failNoSeed(message: String)
        case failRecoveryCap(message: String)
        case scheduleCapsRecovery
    }

    static func eventQueueExitDecision(
        cancelled: Bool,
        intentionalLogout: Bool,
        gate: SessionGate,
        seedIsBlank: Bool,
        consecutiveRecoveries: Int,
        rawMessage: String?
    ) -> EventQueueExitDecision {
        if cancelled { return .ignoreCancelled }
        if intentionalLogout || gate == .loggingOut ||
            gate == .disconnected {
            return .ignoreLoggingOutOrDisconnected
        }
        let sanitized = sanitizeMessage(rawMessage)
        if seedIsBlank { return .failNoSeed(message: sanitized) }
        if consecutiveRecoveries + 1 > maxEventQueueRecoveries {
            return .failRecoveryCap(
                message: "Operation failed after " +
                    "\(maxEventQueueRecoveries) retries: \(sanitized)"
            )
        }
        return .scheduleCapsRecovery
    }

    // MARK: - Shell presentation

    enum Phase: Equatable {
        case detecting, reconnecting, recovered, failed
    }

    /// What the single-window shell shows: a banner in the safe
    /// area with a 44 pt retry target only when canRetry.
    struct Banner: Equatable {
        let phase: Phase
        let attempt: Int
        let maxRetries: Int
        let showsRetryButton: Bool
        let retryTargetPt: Double
    }

    static func banner(
        phase: Phase, attempt: Int, maxRetries: Int,
        coordinator: Coordinator
    ) -> Banner {
        Banner(
            phase: phase,
            attempt: attempt,
            maxRetries: maxRetries,
            showsRetryButton: phase == .failed && coordinator.canRetry,
            retryTargetPt: minTouchTargetPt
        )
    }
}
