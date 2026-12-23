// Linkpoint for iOS — background task grace window & foreground
// reconnect recovery policy.
//
// Pure-Swift value types and state transitions shared between
// `LinkpointCore` (SwiftPM unit tests) and the `Linkpoint` iOS app
// target (`SessionBridge` + `ContentView`).
//
// iOS parameters honoured:
// - No `UIBackgroundModes` are claimed in Info.plist; the shell
//   requests only a finite `UIApplication` background task grace
//   window while `.connected` so brief app switches (<= 25 s) keep
//   the UDP circuit alive without App Store Review policy risks.
// - No user password is ever written to UserDefaults, Keychain, or
//   disk. `InMemoryReconnectContext` is intentionally non-`Codable`
//   and cleared immediately on explicit `logout()`, fatal auth
//   failure, or process termination.
// - Touch-first: all reconnect controls enforce a >= 44 pt tap
//   target floor inside safe areas.

import Foundation

/// Pure policy and state tracking for the iOS background task grace
/// window and foreground reconnect recovery flow.
enum BackgroundGraceReconnectPolicy {
    /// Named `UIApplication` background task requested when entering
    /// `.background` during an active connected session.
    static let backgroundTaskName = "app.linkpoint.viewer.session-keepalive"

    /// UDP silence timeout configured on `ViewerSession`
    /// (`silenceTimeoutMs: 60_000` in `SessionBridge.swift`).
    static let udpSilenceTimeoutSeconds: TimeInterval = 60.0

    /// Post-foreground watchdog re-check delay, slightly longer than
    /// `ViewerSession`'s `watchdogIntervalMs: 5_000`, so a disconnect
    /// detected by the core watchdog immediately after resume still
    /// transitions cleanly into reconnect recovery.
    static let watchdogRecheckDelaySeconds: TimeInterval = 5.5

    /// Minimum iOS touch target height/width in points.
    static let minTouchTargetPt: Double = 44.0

    /// Existing `Localizable.xcstrings` keys (en / fr / ja) rendered
    /// by the reconnect recovery banner.
    static let retryReconnectionKey = "offlinegrid.retry_reconnection"
    static let reconnectGridKey = "settings.reconnect_grid"
    static let disconnectedNoResponseKey = "session.disconnected.no_response"
    static let disconnectedBySimulatorKey = "session.disconnected.by_simulator"

    /// Sentinel matching `UIBackgroundTaskIdentifier.invalid` without
    /// importing UIKit into `LinkpointCore`.
    static let invalidTaskIdentifier = -1

    /// Authentication failure codes from `LoginFailure.code` that
    /// invalidate any in-memory reconnect password immediately.
    static let fatalAuthFailureCodes: Set<String> = [
        "bad_credentials",
        "account_disabled",
        "mfa_failed",
    ]

    static func isFatalAuthFailure(code: String) -> Bool {
        fatalAuthFailureCodes.contains(code)
    }

    // MARK: - Background task lifecycle tracker

    struct ForegroundTransitionSnapshot: Equatable {
        let taskIdToEnd: Int?
        let elapsedBackgroundSeconds: TimeInterval?
        let didExpire: Bool
    }

    /// Deterministic tracker for the finite iOS background task
    /// grace window. Guarantees task identifiers are ended on
    /// foreground return, expiration, logout, or termination without
    /// leaking identifiers or calling `endBackgroundTask` twice.
    struct BackgroundTaskTracker: Equatable {
        private(set) var activeTaskId: Int = BackgroundGraceReconnectPolicy.invalidTaskIdentifier
        private(set) var enteredBackgroundAt: Date?
        private(set) var didExpire: Bool = false

        var hasActiveTask: Bool {
            activeTaskId != BackgroundGraceReconnectPolicy.invalidTaskIdentifier
        }

        /// Called when `scenePhase` transitions to `.background`.
        /// Returns true iff the shell should request a new
        /// `UIApplication` background task.
        mutating func prepareForBackground(isConnected: Bool, now: Date) -> Bool {
            guard isConnected else { return false }
            enteredBackgroundAt = now
            didExpire = false
            return true
        }

        /// Records the task identifier returned by
        /// `UIApplication.shared.beginBackgroundTask`. If a previous
        /// identifier was still tracked, returns it so the caller can
        /// end it and avoid leaking a task identifier. If `taskId` is
        /// invalid, marks the grace window as expired immediately.
        @discardableResult
        mutating func recordStartedTask(id taskId: Int) -> Int? {
            let previous = hasActiveTask ? activeTaskId : nil
            if taskId == BackgroundGraceReconnectPolicy.invalidTaskIdentifier {
                activeTaskId = BackgroundGraceReconnectPolicy.invalidTaskIdentifier
                didExpire = true
            } else {
                activeTaskId = taskId
            }
            return previous
        }

        /// Called when the iOS background task expiration handler
        /// fires. Marks the grace window expired and returns the task
        /// identifier to pass to `endBackgroundTask`, or `nil` if
        /// already ended.
        mutating func handleExpiration() -> Int? {
            didExpire = true
            guard hasActiveTask else { return nil }
            let id = activeTaskId
            activeTaskId = BackgroundGraceReconnectPolicy.invalidTaskIdentifier
            return id
        }

        /// Called when `scenePhase` returns to `.active`. Clears the
        /// background tracking window and returns any active task
        /// identifier to end plus the elapsed background duration.
        mutating func handleBecomeActive(now: Date) -> ForegroundTransitionSnapshot {
            let taskToEnd = hasActiveTask ? activeTaskId : nil
            activeTaskId = BackgroundGraceReconnectPolicy.invalidTaskIdentifier
            let elapsed = enteredBackgroundAt.map { max(0, now.timeIntervalSince($0)) }
            let expired = didExpire
            enteredBackgroundAt = nil
            didExpire = false
            return ForegroundTransitionSnapshot(
                taskIdToEnd: taskToEnd,
                elapsedBackgroundSeconds: elapsed,
                didExpire: expired
            )
        }

        /// Called on explicit `logout()` or app termination. Resets
        /// all tracking state and returns any active task identifier
        /// that must be ended.
        mutating func resetForLogoutOrTermination() -> Int? {
            let taskToEnd = hasActiveTask ? activeTaskId : nil
            activeTaskId = BackgroundGraceReconnectPolicy.invalidTaskIdentifier
            enteredBackgroundAt = nil
            didExpire = false
            return taskToEnd
        }
    }

    // MARK: - Foreground health evaluation

    enum ForegroundHealthDecision: Equatable {
        /// Session is still live; refresh live surfaces and keep the
        /// connected shell active with zero UI reset.
        case stayConnectedAndRefresh(scheduleWatchdogRecheck: Bool)
        /// Session dropped while suspended; transition `LoginState`
        /// into the recoverable `.disconnected` state with the given
        /// `Localizable.xcstrings` reason key.
        case transitionToDisconnected(reasonKey: String)
    }

    /// Evaluates whether the session survived a background period on
    /// return to `.active`, combining the live `ViewerSession`
    /// connection state with the 60-second UDP silence timeout and
    /// background task expiration status.
    static func evaluateForegroundHealth(
        coreIsConnected: Bool,
        elapsedBackgroundSeconds: TimeInterval?,
        didExpire: Bool,
        silenceTimeoutSeconds: TimeInterval = udpSilenceTimeoutSeconds
    ) -> ForegroundHealthDecision {
        if !coreIsConnected {
            let key = (didExpire || (elapsedBackgroundSeconds ?? 0) >= silenceTimeoutSeconds)
                ? disconnectedNoResponseKey
                : disconnectedBySimulatorKey
            return .transitionToDisconnected(reasonKey: key)
        }
        if let elapsed = elapsedBackgroundSeconds, elapsed >= silenceTimeoutSeconds {
            return .transitionToDisconnected(reasonKey: disconnectedNoResponseKey)
        }
        let shouldRecheck = didExpire || (elapsedBackgroundSeconds ?? 0) > 0
        return .stayConnectedAndRefresh(scheduleWatchdogRecheck: shouldRecheck)
    }

    // MARK: - In-memory reconnect context (RAM-only, never persisted)

    /// Holds the active session's reconnect parameters strictly in
    /// volatile memory. Intentionally does NOT conform to `Codable`
    /// so it can never be serialized to UserDefaults, Keychain, or
    /// disk (preserving the no-stored-password policy in
    /// `LoginProfile.swift` and `docs/LOGIN-IOS.md`).
    struct InMemoryReconnectContext: Equatable {
        let gridKey: String
        let gridLabel: String
        let loginUrl: String
        let gridOrigin: LocalSimulatorAutoStartPolicy.GridOrigin
        let allowInsecureHTTP: Bool
        let avatarName: String
        let startLocation: String
        private(set) var password: String?

        init(
            gridKey: String,
            gridLabel: String = "",
            loginUrl: String = "",
            gridOrigin: LocalSimulatorAutoStartPolicy.GridOrigin = .builtIn,
            allowInsecureHTTP: Bool = false,
            avatarName: String,
            startLocation: String,
            password: String?
        ) {
            self.gridKey = gridKey
            self.gridLabel = gridLabel
            self.loginUrl = loginUrl
            self.gridOrigin = gridOrigin
            self.allowInsecureHTTP = allowInsecureHTTP
            self.avatarName = avatarName
            self.startLocation = startLocation
            self.password = (password?.isEmpty == false) ? password : nil
        }

        var hasPassword: Bool {
            if let password, !password.isEmpty { return true }
            return false
        }

        /// True when reconnecting requires the user to supply a password.
        /// Always false for the built-in on-device local region.
        var needsPasswordToReconnect: Bool {
            if LocalSimulatorAutoStartPolicy.isPasswordOptional(
                gridKey: gridKey,
                origin: gridOrigin
            ) {
                return false
            }
            return !hasPassword
        }

        mutating func updatePassword(_ newPassword: String?) {
            if let newPassword, !newPassword.isEmpty {
                password = newPassword
            }
        }

        /// Clears the volatile password immediately (e.g. on fatal
        /// authentication failure) while keeping grid/avatar/start
        /// so the user can re-enter their password or log out.
        mutating func clearPassword() {
            password = nil
        }
    }

    // MARK: - Reconnect failure transition

    struct ReconnectFailureResult: Equatable {
        let clearedPassword: Bool
        let needsPassword: Bool
        let needsMfa: Bool
        let errorMessage: String
    }

    /// Computes the next recoverable disconnected UI state after a
    /// failed reconnect attempt, clearing the in-memory password
    /// immediately on fatal authentication failure.
    static func handleReconnectFailure(
        code: String?,
        mfaRequired: Bool,
        message: String,
        context: inout InMemoryReconnectContext?
    ) -> ReconnectFailureResult {
        let isFatal = code.map(isFatalAuthFailure(code:)) ?? false
        if isFatal {
            context?.clearPassword()
        }
        let needsPassword = context?.needsPasswordToReconnect ?? true
        return ReconnectFailureResult(
            clearedPassword: isFatal,
            needsPassword: needsPassword,
            needsMfa: mfaRequired,
            errorMessage: message
        )
    }

    // MARK: - Keepalive / reconnect-backoff schedule target

    /// Android d32692ca `BackgroundKeepaliveScheduler` modes,
    /// translated to iOS parameters: there is no AlarmManager
    /// one-shot wakeup on iOS, so the target below is the pure
    /// decision the finite background-task grace window (and any
    /// future BGTask seam) consumes -- which deadline the shell
    /// should hold, reschedule, or drop. It never claims the OS
    /// will wake a suspended app at that deadline.
    enum KeepaliveScheduleMode: Equatable {
        case keepalive
        case reconnectBackoff
    }

    /// Mirror of base `AutoReconnectState` phases the scheduler
    /// distinguishes; only `.scheduled` arms a backoff deadline.
    enum AutoReconnectPhase: Equatable {
        case idle
        case waitingForNetwork
        case attempting
        case scheduled(delayMs: Int64)
        case exhausted
    }

    struct KeepaliveScheduleTarget: Equatable {
        let mode: KeepaliveScheduleMode
        let delayMs: Int64
    }

    /// Android `BACKGROUND_IDLE_AGENT_UPDATE_INTERVAL_MS`.
    static let backgroundIdleAgentUpdateIntervalMs: Int64 = 25_000

    /// Android `BACKGROUND_KEEPALIVE_WORK_TIMEOUT_MS`.
    static let backgroundKeepaliveWorkTimeoutMs: Int64 = 3_500

    /// Android heartbeat budget clamp: at least 1 ms and
    /// strictly under the 5,000 ms wake-lock ceiling
    /// (`workTimeoutMs.coerceIn(1, 5_000 - 1)`).
    static func heartbeatWorkBudgetMs(
        _ workTimeoutMs: Int64
    ) -> Int64 {
        min(max(workTimeoutMs, 1), 4_999)
    }

    /// Android `resolveScheduleTarget`: stopped, offline,
    /// foregrounded, or logging out cancels everything; a
    /// scheduled reconnect backoff wins over keepalive (even
    /// unpaused / disconnected); otherwise connected or
    /// reconnecting while agent-paused holds the keepalive
    /// interval. Negative backoff delays clamp to zero.
    static func resolveScheduleTarget(
        stopped: Bool,
        connectionState: BackgroundSessionPolicy.ConnectionState,
        agentPaused: Bool,
        online: Bool,
        autoReconnectPhase: AutoReconnectPhase,
        inForeground: Bool,
        intervalMs: Int64 = backgroundIdleAgentUpdateIntervalMs
    ) -> KeepaliveScheduleTarget? {
        if stopped || !online || inForeground
            || connectionState == .loggingOut {
            return nil
        }
        if case .scheduled(let delayMs) = autoReconnectPhase {
            return KeepaliveScheduleTarget(
                mode: .reconnectBackoff,
                delayMs: max(0, delayMs)
            )
        }
        if (connectionState == .connected
            || connectionState == .reconnecting) && agentPaused {
            return KeepaliveScheduleTarget(
                mode: .keepalive, delayMs: intervalMs
            )
        }
        return nil
    }

    enum KeepaliveSyncAction: Equatable {
        case arm(KeepaliveScheduleTarget)
        case reschedule(KeepaliveScheduleTarget)
        case keep
        case cancel
        case none
    }

    /// Android `sync`: arm when eligible and unarmed, reschedule
    /// when the mode or delay changed (a mode change reschedules
    /// even at an equal delay), keep on a redundant sync, cancel
    /// immediately when no longer eligible. While a heartbeat is
    /// actively running Android neither arms nor reschedules;
    /// eligibility loss still cancels.
    static func keepaliveSyncAction(
        current: KeepaliveScheduleTarget?,
        next: KeepaliveScheduleTarget?,
        heartbeatActive: Bool
    ) -> KeepaliveSyncAction {
        guard let next else {
            return current == nil ? .none : .cancel
        }
        if heartbeatActive {
            return .keep
        }
        guard let current else {
            return .arm(next)
        }
        return current == next ? .keep : .reschedule(next)
    }

    /// Android d32692ca immediate pause: a session that connects
    /// while backgrounded via auto-reconnect, or with a preserved
    /// reconnect snapshot, pauses at once (AgentPause, no grace
    /// delay); a foreground (re)connect never pauses this way,
    /// and an ordinary backgrounded first connect keeps its
    /// existing grace-timer path.
    static func immediateBackgroundPause(
        inForeground: Bool,
        isAutoReconnect: Bool,
        reconnectSnapshotActive: Bool
    ) -> Bool {
        !inForeground && (isAutoReconnect || reconnectSnapshotActive)
    }
}
