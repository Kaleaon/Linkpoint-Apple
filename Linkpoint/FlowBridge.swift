// FlowBridge.swift — Swift Concurrency lifecycle adapter for reactive
// streams and Kotlin StateFlow / SharedFlow collection.
//
// Wraps asynchronous stream / Kotlin Flow collection in structured `Task`
// lifecycles tied to login and logout. All delivered values are dispatched
// onto `@MainActor` so `@Observable` domain stores mutate UI state safely,
// and cancelling a `FlowSubscription` (or `FlowSubscriptionBag.cancelAll()`)
// immediately suppresses any further emissions and cancels the underlying
// collection task with zero retain cycles between stores and `ViewerSession`.

import Foundation
#if canImport(linkpoint_base)
    import linkpoint_base
#endif

/// An active, cancellable flow collection handle.
///
/// Cancelling is idempotent and also runs automatically on `deinit` so
/// dropping a subscription handle never leaks a live collector task.
final class FlowSubscription {
    private let lock = NSLock()
    private var cancelled = false
    private let onCancel: () -> Void

    init(onCancel: @escaping () -> Void) {
        self.onCancel = onCancel
    }

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    func cancel() {
        lock.lock()
        if cancelled {
            lock.unlock()
            return
        }
        cancelled = true
        lock.unlock()
        onCancel()
    }

    deinit {
        cancel()
    }
}

/// Deterministic lifecycle container for all flow collectors belonging to a
/// single login session.
///
/// `SessionBridge` stores every Kotlin `StateFlow` and `SharedFlow`
/// subscription here on login (starting `VoiceController.events` before
/// `session.connect` so `replay = 0` emissions are never missed) and calls
/// `cancelAll()` deterministically on logout or connect failure.
@MainActor
final class FlowSubscriptionBag {
    private var subscriptions: [FlowSubscription] = []

    /// Number of currently active (non-cancelled) subscriptions.
    var activeCount: Int {
        subscriptions.filter { !$0.isCancelled }.count
    }

    /// Total subscriptions registered since the last `cancelAll()`.
    var count: Int {
        subscriptions.count
    }

    func store(_ subscription: FlowSubscription) {
        subscriptions.append(subscription)
    }

    /// Deterministically cancels every active collector task and drops
    /// all subscription references.
    func cancelAll() {
        let current = subscriptions
        subscriptions.removeAll()
        for subscription in current {
            subscription.cancel()
        }
    }

    deinit {
        for subscription in subscriptions {
            subscription.cancel()
        }
    }
}

/// Reusable Swift Concurrency bridge for collecting pure-Swift `AsyncStream`s
/// (used in unit tests and pure-Swift domain stores) and Kotlin/Native
/// `StateFlow` / `SharedFlow` streams (used when `linkpoint_base` is linked).
enum FlowBridge {
    /// Collects a pure-Swift `AsyncStream<Value>` in a structured `Task`,
    /// delivering each element on `@MainActor` until the stream finishes or
    /// the returned `FlowSubscription` is cancelled.
    @MainActor
    @discardableResult
    static func collect<Value: Sendable>(
        _ stream: AsyncStream<Value>,
        onValue: @MainActor @escaping (Value) -> Void
    ) -> FlowSubscription {
        let state = CancellationFlag()
        let task = Task { @MainActor in
            for await value in stream {
                if Task.isCancelled || state.isCancelled {
                    break
                }
                onValue(value)
            }
        }
        return FlowSubscription {
            state.cancel()
            task.cancel()
        }
    }

    /// Collects a pure-Swift `AsyncStream<Value>` and registers the handle
    /// directly in `bag`.
    @MainActor
    @discardableResult
    static func collect<Value: Sendable>(
        _ stream: AsyncStream<Value>,
        in bag: FlowSubscriptionBag,
        onValue: @MainActor @escaping (Value) -> Void
    ) -> FlowSubscription {
        let subscription = collect(stream, onValue: onValue)
        bag.store(subscription)
        return subscription
    }
}

/// Thread-safe cancellation flag shared between a `FlowSubscription` and
/// its collector adapter so cancellation takes effect synchronously across
/// threads without waiting for the next coroutine suspension point.
final class CancellationFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }
}

#if canImport(linkpoint_base)
    /// Objective-C / Kotlin/Native `FlowCollector` adapter that bridges emissions
    /// from `kotlinx.coroutines.flow.Flow` (`StateFlow` / `SharedFlow`) onto
    /// `@MainActor` and terminates collection immediately upon cancellation.
    private final class KotlinFlowCollectorAdapter: NSObject, Kotlinx_coroutines_coreFlowCollector {
        private let flag: CancellationFlag
        private let onEmit: @MainActor (Any?) -> Void

        init(flag: CancellationFlag, onEmit: @MainActor @escaping (Any?) -> Void) {
            self.flag = flag
            self.onEmit = onEmit
        }

        func emit(value: Any?, completionHandler: @escaping (Error?) -> Void) {
            if flag.isCancelled {
                completionHandler(CancellationError())
                return
            }
            Task { @MainActor [flag, onEmit] in
                guard !flag.isCancelled else {
                    completionHandler(CancellationError())
                    return
                }
                onEmit(value)
                completionHandler(nil)
            }
        }
    }

    @MainActor
    extension FlowBridge {
        /// Subscribes to a Kotlin `StateFlow` and delivers each typed emission
        /// (including the initial replay value and subsequent state changes) on
        /// `@MainActor`.
        @discardableResult
        static func collectStateFlow<T>(
            _ flow: Kotlinx_coroutines_coreStateFlow,
            as type: T.Type = T.self,
            in bag: FlowSubscriptionBag,
            onValue: @MainActor @escaping (T?) -> Void
        ) -> FlowSubscription {
            let flag = CancellationFlag()
            let collector = KotlinFlowCollectorAdapter(flag: flag) { raw in
                onValue(raw as? T)
            }
            let task = Task {
                await withTaskCancellationHandler {
                    await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                        flow.collect(collector: collector) { _ in
                            continuation.resume()
                        }
                    }
                } onCancel: {
                    flag.cancel()
                }
            }
            let subscription = FlowSubscription {
                flag.cancel()
                task.cancel()
            }
            bag.store(subscription)
            return subscription
        }

        /// Subscribes to a Kotlin `SharedFlow` (such as `VoiceController.events`
        /// with `replay = 0`) and delivers each non-nil typed emission on
        /// `@MainActor`. Call before `ViewerSession.connect` so zero early
        /// emissions are missed.
        @discardableResult
        static func collectSharedFlow<T>(
            _ flow: Kotlinx_coroutines_coreSharedFlow,
            as type: T.Type = T.self,
            in bag: FlowSubscriptionBag,
            onEvent: @MainActor @escaping (T) -> Void
        ) -> FlowSubscription {
            let flag = CancellationFlag()
            let collector = KotlinFlowCollectorAdapter(flag: flag) { raw in
                if let typed = raw as? T {
                    onEvent(typed)
                }
            }
            let task = Task {
                await withTaskCancellationHandler {
                    await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                        flow.collect(collector: collector) { _ in
                            continuation.resume()
                        }
                    }
                } onCancel: {
                    flag.cancel()
                }
            }
            let subscription = FlowSubscription {
                flag.cancel()
                task.cancel()
            }
            bag.store(subscription)
            return subscription
        }
    }
#endif
