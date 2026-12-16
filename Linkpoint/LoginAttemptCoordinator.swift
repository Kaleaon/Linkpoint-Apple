// Linkpoint for iOS — cancellable login attempt coordinator and abortable HTTP
// task tracker (Android PR #72 parity, docs/NETWORK-HANDOVER-RECOVERY-IOS.md).

import Foundation

/// Thread-safe tracker for in-flight HTTP request `Task`s owned by a single
/// login attempt's HTTP adapter.
///
/// Cancelling via `cancelAll()` immediately cancels every tracked Swift `Task`
/// (which propagates through `URLSession.boundedData`'s cancellation handler to
/// abort the underlying `URLSessionDataTask` within the < 1 s contract) and
/// suppresses late completions per `NetworkHandoverRecoveryPolicy.httpResultDelivered`.
final class AbortableHttpTaskTracker: @unchecked Sendable {
    private final class TaskEntry: @unchecked Sendable {
        var task: Task<Void, Never>?
        var finished = false
    }

    private let lock = NSLock()
    private var nextID: UInt64 = 0
    private var activeEntries: [UInt64: TaskEntry] = [:]
    private var isCancelled = false

    var cancelled: Bool {
        lock.withLock { isCancelled }
    }

    var activeTaskCount: Int {
        lock.withLock { activeEntries.count }
    }

    /// Launches `operation` inside a tracked `Task` unless the tracker has
    /// already been cancelled. The provided `shouldDeliver` closure returns
    /// `true` only while both the Swift `Task` and this tracker remain active.
    @discardableResult
    func run(
        _ operation: @escaping @Sendable (_ shouldDeliver: @escaping @Sendable () -> Bool) async -> Void
    ) -> Bool {
        let id: UInt64
        let entry = TaskEntry()

        lock.lock()
        if isCancelled {
            lock.unlock()
            return false
        }
        nextID &+= 1
        id = nextID
        activeEntries[id] = entry
        lock.unlock()

        let task = Task { [weak self] in
            defer {
                self?.markFinished(id: id)
            }
            let shouldDeliver: @Sendable () -> Bool = { [weak self] in
                guard let self else { return false }
                let active = !Task.isCancelled && !self.cancelled
                return NetworkHandoverRecoveryPolicy.httpResultDelivered(taskActive: active)
            }
            await operation(shouldDeliver)
        }

        lock.lock()
        if isCancelled {
            activeEntries.removeValue(forKey: id)
            lock.unlock()
            task.cancel()
            return false
        }
        if entry.finished {
            activeEntries.removeValue(forKey: id)
            lock.unlock()
            return true
        }
        entry.task = task
        lock.unlock()
        return true
    }

    /// Immediately cancels every tracked in-flight task and ensures late
    /// completions are dropped.
    func cancelAll() {
        lock.lock()
        isCancelled = true
        let tasks = activeEntries.values.compactMap(\.task)
        activeEntries.removeAll()
        lock.unlock()

        for task in tasks {
            task.cancel()
        }
    }

    private func markFinished(id: UInt64) {
        lock.lock()
        activeEntries[id]?.finished = true
        activeEntries.removeValue(forKey: id)
        lock.unlock()
    }
}

/// Owns the monotonic attempt token, abort hook, and 45-second overall deadline
/// timer for active login attempts.
@MainActor
final class LoginAttemptCoordinator {
    typealias SleepOperation = @Sendable (Int64) async throws -> Void

    private final class DeadlineTaskBox: @unchecked Sendable {
        private let lock = NSLock()
        private var task: Task<Void, Never>?

        func replace(with newTask: Task<Void, Never>?) {
            let previous: Task<Void, Never>?
            lock.lock()
            previous = task
            task = newTask
            lock.unlock()
            previous?.cancel()
        }

        func cancel() {
            replace(with: nil)
        }
    }

    private(set) var currentAttemptToken: Int = 0
    private(set) var activeAttemptToken: Int?
    private var activeAbortHandler: (() -> Void)?
    private let deadlineBox = DeadlineTaskBox()

    let timeoutMs: Int64
    private let sleep: SleepOperation

    /// Invoked on the main actor when the active attempt's overall deadline
    /// expires. The HTTP abort handler has already been called and the attempt
    /// token invalidated before this callback runs.
    var onTimeout: ((_ token: Int, _ message: String) -> Void)?

    var hasActiveAttempt: Bool {
        activeAttemptToken != nil
    }

    init(
        timeoutMs: Int64 = NetworkHandoverRecoveryPolicy.loginOverallTimeoutMs,
        sleep: @escaping SleepOperation = LoginAttemptCoordinator.defaultSleep
    ) {
        self.timeoutMs = timeoutMs
        self.sleep = sleep
    }

    deinit {
        deadlineBox.cancel()
    }

    /// Formats the user-facing overall timeout message from
    /// `NetworkHandoverRecoveryPolicy.loginTimeoutError(overallTimeoutMs:)`.
    static func timeoutMessage(
        overallTimeoutMs: Int64 = NetworkHandoverRecoveryPolicy.loginOverallTimeoutMs
    ) -> String {
        switch NetworkHandoverRecoveryPolicy.loginTimeoutError(overallTimeoutMs: overallTimeoutMs) {
        case .timedOut(let seconds):
            return "Login timed out after \(seconds)s"
        case .userCancelled:
            return "Login cancelled"
        }
    }

    /// Starts a new login attempt with a strictly monotonic token and arms the
    /// overall deadline timer. Any previous active attempt is aborted first.
    func beginAttempt(onAbort: @escaping () -> Void) -> Int {
        if activeAttemptToken != nil {
            cancelActiveAttempt()
        }

        currentAttemptToken += 1
        let token = currentAttemptToken
        activeAttemptToken = token
        activeAbortHandler = onAbort

        let configuredTimeoutMs = timeoutMs
        let sleepFn = sleep
        let task = Task { @MainActor [weak self] in
            do {
                try await sleepFn(configuredTimeoutMs)
            } catch {
                return
            }
            guard !Task.isCancelled, let self else { return }
            self.handleDeadlineExpired(token: token)
        }
        deadlineBox.replace(with: task)

        return token
    }

    /// Returns `true` if `token` is still the active login attempt.
    func isCurrentAttempt(_ token: Int) -> Bool {
        activeAttemptToken == token
    }

    /// Claims completion for `token`, disarming the deadline timer and clearing
    /// the active attempt. Returns `false` if `token` was already cancelled,
    /// timed out, or superseded by a newer attempt.
    @discardableResult
    func completeAttempt(_ token: Int) -> Bool {
        guard activeAttemptToken == token else { return false }
        activeAttemptToken = nil
        deadlineBox.cancel()
        activeAbortHandler = nil
        return true
    }

    /// Cancels the active login attempt (if any): disarms the deadline timer,
    /// invalidates the active token, and immediately aborts the HTTP adapter.
    @discardableResult
    func cancelActiveAttempt() -> Bool {
        deadlineBox.cancel()
        let wasActive = activeAttemptToken != nil
        activeAttemptToken = nil
        let abort = activeAbortHandler
        activeAbortHandler = nil
        abort?()
        return wasActive
    }

    private func handleDeadlineExpired(token: Int) {
        guard activeAttemptToken == token else { return }
        activeAttemptToken = nil
        deadlineBox.cancel()
        let abort = activeAbortHandler
        activeAbortHandler = nil
        abort?()
        onTimeout?(token, Self.timeoutMessage(overallTimeoutMs: timeoutMs))
    }

    private static func defaultSleep(milliseconds: Int64) async throws {
        guard milliseconds > 0 else { return }
        let clamped = UInt64(milliseconds)
        let nanoseconds = clamped.multipliedReportingOverflow(by: 1_000_000).partialValue
        try await Task.sleep(nanoseconds: nanoseconds)
    }
}
