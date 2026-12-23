// Linkpoint for iOS — BackgroundSessionPolicy runtime controller and
// UserDefaults preference persistence (gap G-426-3 wiring).
//
// Pure Foundation/Swift (no SwiftUI/UIKit/UserNotifications/linkpoint_base
// imports) so both `LinkpointCore` (`swift test`) and the iOS app target
// (`xcodebuild test`) can compile and unit-test lifecycle bridging,
// preference persistence, notification filtering, and the deferred
// auto-relogin loop directly.
//
// Security guardrail: passwords are NEVER persisted to disk or
// UserDefaults. `BackgroundSessionPolicy.RetainedLogin` stays strictly
// in memory and is cleared immediately on logout or alt switch.

import Foundation

/// Persists `BackgroundSessionPolicy.Settings` in `UserDefaults` using the
/// exact Android/iOS keys (`auto_reconnect`, `notify_im_group`,
/// `notify_local_chat`, `keep_wifi_on`).
///
/// Absent keys resolve to `BackgroundSessionPolicy.Settings()` defaults
/// (`autoReconnect = true`, `notifyImGroup = true`, `notifyLocalChat = false`,
/// `keepConnection = true`) rather than `UserDefaults.bool(forKey:)`'s `false`.
enum BackgroundSessionSettingsStore {
    enum Keys {
        static let autoReconnect = "auto_reconnect"
        static let notifyImGroup = "notify_im_group"
        static let notifyLocalChat = "notify_local_chat"
        static let keepConnection = "keep_wifi_on"
    }

    static func load(defaults: UserDefaults = .standard) -> BackgroundSessionPolicy.Settings {
        var settings = BackgroundSessionPolicy.Settings()
        if defaults.object(forKey: Keys.autoReconnect) != nil {
            settings.autoReconnect = defaults.bool(forKey: Keys.autoReconnect)
        }
        if defaults.object(forKey: Keys.notifyImGroup) != nil {
            settings.notifyImGroup = defaults.bool(forKey: Keys.notifyImGroup)
        }
        if defaults.object(forKey: Keys.notifyLocalChat) != nil {
            settings.notifyLocalChat = defaults.bool(forKey: Keys.notifyLocalChat)
        }
        if defaults.object(forKey: Keys.keepConnection) != nil {
            settings.keepConnection = defaults.bool(forKey: Keys.keepConnection)
        }
        return settings
    }

    static func save(
        _ settings: BackgroundSessionPolicy.Settings,
        defaults: UserDefaults = .standard
    ) {
        defaults.set(settings.autoReconnect, forKey: Keys.autoReconnect)
        defaults.set(settings.notifyImGroup, forKey: Keys.notifyImGroup)
        defaults.set(settings.notifyLocalChat, forKey: Keys.notifyLocalChat)
        defaults.set(settings.keepConnection, forKey: Keys.keepConnection)
    }
}

/// Pure-Swift chat message snapshot passed from `SessionBridge` into
/// `BackgroundSessionLifecycleController` for background notification
/// evaluation (non-group IM, object IM, local chat, system).
struct BackgroundSessionChatInput: Equatable {
    let id: Int64
    let kind: BackgroundSessionPolicy.ChatKind
    let outgoing: Bool
    let fromName: String
    let text: String
    let sessionKey: String?
}

/// Pure-Swift group message snapshot passed from `SessionBridge` into
/// `BackgroundSessionLifecycleController` for group-chat freshness and
/// background notification evaluation.
struct BackgroundSessionGroupInput: Equatable {
    let id: Int64
    let groupID: String
    let outgoing: Bool
    let fromName: String
    let text: String
}

/// Shaped local notification payload ready to hand to `UNUserNotificationCenter`.
struct BackgroundSessionNotificationPayload: Equatable {
    let identifier: String
    let title: String
    let body: String
    let expandedBody: String
    let threadIdentifier: String
    let categoryIdentifier: String?
    let userInfo: [String: String]
    let quickReplies: [String]
    let catchUpLine: String?

    init(
        identifier: String,
        title: String,
        body: String,
        expandedBody: String,
        threadIdentifier: String,
        categoryIdentifier: String? = nil,
        userInfo: [String: String] = [:],
        quickReplies: [String] = [],
        catchUpLine: String? = nil
    ) {
        self.identifier = identifier
        self.title = title
        self.body = body
        self.expandedBody = expandedBody
        self.threadIdentifier = threadIdentifier
        self.categoryIdentifier = categoryIdentifier
        self.userInfo = userInfo
        self.quickReplies = quickReplies
        self.catchUpLine = catchUpLine
    }
}

/// Deterministic FNV-1a 32-bit hash for notification `rawID` derivation so
/// request IDs (`2000 + (rawID & 0x3FF)`) are stable across launches and tests
/// (unlike Swift's randomized `Hasher`).
func backgroundSessionStableHash(_ value: String) -> Int {
    var hash: UInt32 = 2_166_136_261
    for byte in value.utf8 {
        hash ^= UInt32(byte)
        hash = hash &* 16_777_619
    }
    return Int(hash & 0x7FFF_FFFF)
}

/// Drives `BackgroundSessionPolicy` for the iOS shell:
/// - Tracks `SceneActivity` (`.active`, `.inactive`, `.background`).
/// - Requests at most one finite background grace task on `.background` when
///   connected and `keepConnection` is enabled, and ends it cleanly on
///   expiration, foreground return, logout, or alt switch.
/// - Retains `BackgroundSessionPolicy.RetainedLogin` in memory only, clearing
///   it immediately on logout or alt switch.
/// - Evaluates incoming chat and group messages through `ChatFreshness`,
///   `GroupFreshness`, `shouldNotify`, `shouldNotifyGroup`, and
///   `NotificationContent`.
/// - Runs the deferred auto-relogin state machine on `.active` return with a
///   3 s delay, 45 s resolve cap, 500 ms poll, up to 10 attempts, and `"last"`
///   start location.
@MainActor
final class BackgroundSessionLifecycleController {
    private let defaults: UserDefaults

    private(set) var settings: BackgroundSessionPolicy.Settings
    private(set) var retainedLogin = BackgroundSessionPolicy.RetainedLogin()
    private(set) var sceneActivity: BackgroundSessionPolicy.SceneActivity = .active
    private(set) var chatFreshness = BackgroundSessionPolicy.ChatFreshness()
    private(set) var groupFreshness = BackgroundSessionPolicy.GroupFreshness()
    private(set) var backgroundGraceTracker = BackgroundGraceReconnectPolicy.BackgroundTaskTracker()
    private(set) var backgroundTaskActive = false
    private(set) var keepaliveScheduleTarget:
        BackgroundGraceReconnectPolicy.KeepaliveScheduleTarget?
    /// s1815: live auto-reconnect phase from the auto-relogin
    /// loop below -- `.scheduled` while it sleeps
    /// `autoReloginDelayMs` before an attempt, `.attempting`
    /// while a relogin is in flight, `.exhausted` when the
    /// attempt gate gives up, `.idle` otherwise. This is the
    /// phase source c955 lacked; s1817 adds the heartbeat
    /// source below, so neither input is invented.
    private(set) var autoReconnectPhase:
        BackgroundGraceReconnectPolicy.AutoReconnectPhase = .idle
    /// s1817: true while `executeBackgroundHeartbeat` runs --
    /// the heartbeat source c955/s1815 lacked. While true,
    /// keepalive sync neither arms nor reschedules (Android
    /// `activeHeartbeatJob` guard); eligibility loss still
    /// cancels.
    private(set) var heartbeatActive = false
    private var lastKeepaliveAgentPaused = false
    private var lastKeepaliveOnline = true
    private var hasKeepaliveInputs = false
    /// c957 tick driver: the grace-window task sleeping until
    /// the armed keepalive target is due, plus a generation
    /// bumped on every schedule cancel so a heartbeat that
    /// finishes after foreground return, logout, or grace
    /// expiry cannot re-arm a schedule those events cancelled.
    private var keepaliveTickTask: Task<Void, Never>?
    private var keepaliveGeneration = 0
    private(set) var isAutoReconnecting = false
    private(set) var reconnectingStatusText = BackgroundSessionPolicy.statusReconnecting
    private(set) var reconnectingAttempt = 0

    private var autoReloginTask: Task<Void, Never>?

    var now: () -> Date
    var beginBackgroundTask: () -> Bool
    var endBackgroundTask: () -> Void
    var postNotification: (BackgroundSessionNotificationPayload) -> Void
    var requestNotificationAuth: () -> Void
    var currentConnectionState: () -> BackgroundSessionPolicy.ConnectionState
    var isNeedsMfa: () -> Bool
    var isLoginFailed: () -> Bool
    var isFatalAuthFailure: () -> Bool
    var savePasswordPreference: (String, String) -> Bool
    var performRelogin: (String, String, String, BackgroundSessionPolicy.ReloginRequest) -> Void
    var onDisconnectDetected: (String) -> Void
    var onForegroundStayConnected: (Bool) -> Void
    var onReloginStateChanged: (Bool, String, Int) -> Void
    var onReloginGaveUp: () -> Void
    var quickRepliesProvider: (String, [ChatDigestMessage]) -> [String]
    var catchUpLineProvider: (String, [ChatDigestMessage], Int) -> String?
    var sleepMs: (Int64) async -> Void
    /// c957: caller-supplied heartbeat flush (bridge sends an
    /// immediate AgentUpdate); nil means no tick is driven.
    var heartbeatFlush: (@MainActor () async throws -> Void)?

    init(
        defaults: UserDefaults = .standard,
        now: @escaping () -> Date = Date.init,
        beginBackgroundTask: @escaping () -> Bool = { false },
        endBackgroundTask: @escaping () -> Void = {},
        postNotification: @escaping (BackgroundSessionNotificationPayload) -> Void = { _ in },
        requestNotificationAuth: @escaping () -> Void = {},
        currentConnectionState: @escaping () -> BackgroundSessionPolicy.ConnectionState = { .disconnected },
        isNeedsMfa: @escaping () -> Bool = { false },
        isLoginFailed: @escaping () -> Bool = { false },
        isFatalAuthFailure: @escaping () -> Bool = { false },
        savePasswordPreference: @escaping (String, String) -> Bool = { _, _ in false },
        performRelogin: @escaping (String, String, String, BackgroundSessionPolicy.ReloginRequest) -> Void = { _, _, _, _ in },
        onDisconnectDetected: @escaping (String) -> Void = { _ in },
        onForegroundStayConnected: @escaping (Bool) -> Void = { _ in },
        onReloginStateChanged: @escaping (Bool, String, Int) -> Void = { _, _, _ in },
        onReloginGaveUp: @escaping () -> Void = {},
        quickRepliesProvider: @escaping (String, [ChatDigestMessage]) -> [String] = { _, _ in [] },
        catchUpLineProvider: @escaping (String, [ChatDigestMessage], Int) -> String? = { _, _, _ in nil },
        sleepMs: @escaping (Int64) async -> Void = { ms in
            let clamped = max(ms, 0)
            try? await Task.sleep(for: .milliseconds(clamped))
        },
        heartbeatFlush: (@MainActor () async throws -> Void)? = nil
    ) {
        self.defaults = defaults
        self.now = now
        self.settings = BackgroundSessionSettingsStore.load(defaults: defaults)
        self.beginBackgroundTask = beginBackgroundTask
        self.endBackgroundTask = endBackgroundTask
        self.postNotification = postNotification
        self.requestNotificationAuth = requestNotificationAuth
        self.currentConnectionState = currentConnectionState
        self.isNeedsMfa = isNeedsMfa
        self.isLoginFailed = isLoginFailed
        self.isFatalAuthFailure = isFatalAuthFailure
        self.savePasswordPreference = savePasswordPreference
        self.performRelogin = performRelogin
        self.onDisconnectDetected = onDisconnectDetected
        self.onForegroundStayConnected = onForegroundStayConnected
        self.onReloginStateChanged = onReloginStateChanged
        self.onReloginGaveUp = onReloginGaveUp
        self.quickRepliesProvider = quickRepliesProvider
        self.catchUpLineProvider = catchUpLineProvider
        self.sleepMs = sleepMs
        self.heartbeatFlush = heartbeatFlush
    }

    // MARK: - Settings

    /// Persists updated settings to `UserDefaults` and applies runtime policy
    /// changes immediately (notification auth on enable, cancelling relogin if
    /// `autoReconnect` is disabled, ending grace task if `keepConnection` is
    /// disabled while backgrounded).
    func updateSettings(_ next: BackgroundSessionPolicy.Settings) {
        let previous = settings
        settings = next
        BackgroundSessionSettingsStore.save(next, defaults: defaults)

        let enabledImGroup = !previous.notifyImGroup && next.notifyImGroup
        let enabledLocal = !previous.notifyLocalChat && next.notifyLocalChat
        if enabledImGroup || enabledLocal {
            requestNotificationAuth()
        }

        if !next.autoReconnect {
            cancelAutoRelogin()
        }

        if !next.keepConnection && backgroundTaskActive {
            endBackgroundGraceTaskIfActive()
        }
    }

    // MARK: - Session login / logout / alt-switch

    /// Records memory-only credentials on a successful connected login and
    /// resets chat/group freshness so initial history loaded at login never
    /// triggers background notifications.
    func recordConnectedLogin(
        gridKey: String,
        name: String,
        secret: String,
        gridLabel: String = "",
        loginUrl: String = "",
        allowInsecureHTTP: Bool = false
    ) {
        retainedLogin.recordLogin(
            gridKey: gridKey,
            name: name,
            secret: secret,
            gridLabel: gridLabel,
            loginUrl: loginUrl,
            allowInsecureHTTP: allowInsecureHTTP
        )
        retainedLogin.wasConnected = true
        chatFreshness = BackgroundSessionPolicy.ChatFreshness()
        groupFreshness = BackgroundSessionPolicy.GroupFreshness()

        cancelAutoRelogin()

        if settings.notifyImGroup || settings.notifyLocalChat {
            requestNotificationAuth()
        }
    }

    /// Immediately clears memory-only credentials, cancels any pending
    /// auto-relogin loop, and ends any active background grace task.
    func clearForLogoutOrAltSwitch() {
        retainedLogin.clearForLogoutOrAltSwitch()
        retainedLogin.wasConnected = false
        cancelAutoRelogin()
        cancelKeepaliveSchedule()
        _ = backgroundGraceTracker.resetForLogoutOrTermination()
        endBackgroundGraceTaskIfActive()
    }

    /// Immediately clears in-memory credentials and stops automatic relogin
    /// after a fatal authentication failure (`bad_credentials`,
    /// `account_disabled`, `mfa_failed`).
    func handleFatalAuthFailure() {
        retainedLogin.clearForLogoutOrAltSwitch()
        cancelAutoRelogin()
    }

    // MARK: - Scene lifecycle & unified reconnect orchestration

    /// Handles `.active`, `.inactive`, and `.background` transitions per
    /// `BackgroundSessionPolicy` and `BackgroundGraceReconnectPolicy`.
    func handleSceneActivityChanged(
        _ activity: BackgroundSessionPolicy.SceneActivity,
        allowBackgroundGraceTask: Bool = true
    ) {
        sceneActivity = activity
        switch activity {
        case .background:
            let isConnected = currentConnectionState() == .connected
            if isConnected {
                _ = backgroundGraceTracker.prepareForBackground(isConnected: true, now: now())
            }
            let promise = BackgroundSessionPolicy.backgroundPromise(
                scene: .background,
                settings: settings
            )
            if allowBackgroundGraceTask, promise == .finiteGraceThenSuspend, isConnected {
                beginBackgroundGraceTaskIfNeeded()
            } else {
                endBackgroundGraceTaskIfActive()
            }
        case .inactive:
            // Transient overlays (Control Center, incoming call banner):
            // do not start background tasks, suppress notifications, and
            // defer relogin attempts while not `.active`.
            break
        case .active:
            cancelKeepaliveSchedule()
            endBackgroundGraceTaskIfActive()
            if currentConnectionState() == .disconnected {
                _ = evaluateReloginIfNeeded()
            }
        }
    }

    /// Ends any active background grace task on return to `.active` and returns
    /// the elapsed background window and expiration state for foreground health
    /// evaluation before auto-relogin runs.
    func consumeForegroundTransitionSnapshot() -> BackgroundGraceReconnectPolicy.ForegroundTransitionSnapshot {
        endBackgroundGraceTaskIfActive()
        return backgroundGraceTracker.handleBecomeActive(now: now())
    }

    /// Evaluates foreground session health on return to `.active` BEFORE
    /// running `handleSceneActivityChanged(.active)` so expired or dead
    /// backgrounded sessions transition to `.disconnected` and immediately
    /// schedule inline auto-relogin.
    @discardableResult
    func evaluateForegroundHealthAndReconnect(
        isSessionConnected: Bool,
        coreIsConnected: Bool,
        savedPassword: String = ""
    ) -> BackgroundGraceReconnectPolicy.ForegroundHealthDecision? {
        let snapshot = consumeForegroundTransitionSnapshot()
        var decision: BackgroundGraceReconnectPolicy.ForegroundHealthDecision?
        if isSessionConnected {
            let evaluated = BackgroundGraceReconnectPolicy.evaluateForegroundHealth(
                coreIsConnected: coreIsConnected,
                elapsedBackgroundSeconds: snapshot.elapsedBackgroundSeconds,
                didExpire: snapshot.didExpire
            )
            decision = evaluated
            switch evaluated {
            case .stayConnectedAndRefresh(let scheduleWatchdogRecheck):
                onForegroundStayConnected(scheduleWatchdogRecheck)
            case .transitionToDisconnected(let reasonKey):
                onDisconnectDetected(reasonKey)
            }
        }
        handleSceneActivityChanged(.active)
        if !savedPassword.isEmpty, currentConnectionState() == .disconnected {
            _ = evaluateReloginIfNeeded(savedPassword: savedPassword)
        }
        return decision
    }

    /// Unified disconnect-edge handler for foreground `ConnectionState.disconnected`
    /// emissions and post-foreground watchdog timeouts.
    @discardableResult
    func handleDisconnectEdge(
        reasonKey: String = BackgroundGraceReconnectPolicy.disconnectedBySimulatorKey,
        savedPassword: String = ""
    ) -> BackgroundSessionPolicy.ReloginDecision {
        onDisconnectDetected(reasonKey)
        return evaluateReloginIfNeeded(savedPassword: savedPassword)
    }

    /// Invoked by the system background task expiration handler.
    func handleBackgroundTaskExpired() {
        _ = backgroundGraceTracker.handleExpiration()
        cancelKeepaliveSchedule()
        endBackgroundGraceTaskIfActive()
    }

    // MARK: - Keepalive / reconnect-backoff schedule (s1811 policy)

    /// Syncs the held keepalive/backoff deadline through
    /// `BackgroundGraceReconnectPolicy` (Android d32692ca): the
    /// bridge feeds agent-paused / online / auto-reconnect phase /
    /// heartbeat inputs, foreground is derived from the tracked
    /// scene (only `.background` may hold a deadline; `.inactive`
    /// overlays still run timers, so they count as foreground).
    /// Arm/reschedule store the new target, cancel drops it, and
    /// keep/none leave it untouched -- including the heartbeat
    /// case, where Android neither arms nor reschedules. This
    /// holds the decision only; iOS has no AlarmManager wakeup,
    /// so no timer is claimed beyond the finite grace window.
    @discardableResult
    func syncKeepaliveSchedule(
        stopped: Bool = false,
        agentPaused: Bool,
        online: Bool = true,
        autoReconnectPhase: BackgroundGraceReconnectPolicy.AutoReconnectPhase? = nil,
        heartbeatActive: Bool? = nil
    ) -> BackgroundGraceReconnectPolicy.KeepaliveSyncAction {
        lastKeepaliveAgentPaused = agentPaused
        lastKeepaliveOnline = online
        hasKeepaliveInputs = true
        let next = BackgroundGraceReconnectPolicy.resolveScheduleTarget(
            stopped: stopped,
            connectionState: currentConnectionState(),
            agentPaused: agentPaused,
            online: online,
            autoReconnectPhase: autoReconnectPhase ?? self.autoReconnectPhase,
            inForeground: sceneActivity != .background
        )
        let action = BackgroundGraceReconnectPolicy.keepaliveSyncAction(
            current: keepaliveScheduleTarget,
            next: next,
            heartbeatActive: heartbeatActive ?? self.heartbeatActive
        )
        switch action {
        case .arm(let target), .reschedule(let target):
            keepaliveScheduleTarget = target
            scheduleKeepaliveTick(for: target)
        case .cancel:
            keepaliveScheduleTarget = nil
            cancelKeepaliveTick()
        case .keep, .none:
            break
        }
        return action
    }

    /// Executes one background heartbeat flush in Android
    /// `BackgroundKeepaliveScheduler.onAlarmTriggered`
    /// parameters: overlapping triggers coalesce (a second
    /// call while one runs is a no-op returning false),
    /// disconnected/logging-out sessions skip the flush
    /// (Android still wakes auto-reconnect there; iOS phase
    /// loop is separate, so nothing is faked), the work is
    /// bounded by the clamped budget (default 3,500 ms,
    /// Android `BACKGROUND_KEEPALIVE_WORK_TIMEOUT_MS`, capped
    /// under its 5,000 ms wake lock), errors are swallowed,
    /// and scheduling re-syncs with the last bridge inputs
    /// once the heartbeat clears. The flush itself -- waking
    /// UDP/EventQueue loops -- is caller-supplied; no iOS
    /// alarm wakeup exists, so callers invoke this from the
    /// finite grace window. Returns whether work ran.
    @discardableResult
    func executeBackgroundHeartbeat(
        workTimeoutMs: Int64 =
            BackgroundGraceReconnectPolicy
                .backgroundKeepaliveWorkTimeoutMs,
        work: @escaping @MainActor () async throws -> Void
    ) async -> Bool {
        guard !heartbeatActive else { return false }
        let state = currentConnectionState()
        guard state != .disconnected, state != .loggingOut
        else { return false }
        heartbeatActive = true
        let generation = keepaliveGeneration
        let budgetMs = BackgroundGraceReconnectPolicy
            .heartbeatWorkBudgetMs(workTimeoutMs)
        await withTaskGroup(of: Void.self) { group in
            group.addTask { @MainActor in
                try? await work()
            }
            group.addTask {
                try? await Task.sleep(
                    for: .milliseconds(budgetMs)
                )
            }
            _ = await group.next()
            group.cancelAll()
        }
        heartbeatActive = false
        if generation == keepaliveGeneration, hasKeepaliveInputs {
            _ = syncKeepaliveSchedule(
                agentPaused: lastKeepaliveAgentPaused,
                online: lastKeepaliveOnline
            )
        }
        return true
    }

    private func cancelKeepaliveSchedule() {
        keepaliveGeneration += 1
        keepaliveScheduleTarget = nil
        cancelKeepaliveTick()
    }

    /// c957 tick driver, c958 backoff wake: iOS has no
    /// AlarmManager, so armed deadlines are driven by a task
    /// inside the finite background grace window. A
    /// `.keepalive` target fires the bridge-supplied flush
    /// (no flush, no tick). A `.reconnectBackoff` target never logs in
    /// from the background -- the attempt gates defer until
    /// `.active`, and a running auto-relogin loop owns its
    /// own sleep, so the tick leaves its target untouched
    /// rather than double-firing. Only a stale backoff with
    /// no loop running (cancelled/disabled mid-schedule)
    /// wakes here: it consumes the target and clears the
    /// scheduled phase so keepalive can arm again instead
    /// of being blocked by a deadline nothing will meet.
    /// Firing consumes the target before executing, so the
    /// heartbeat's completion re-sync arms the next interval
    /// instead of seeing the same target and holding. Grace
    /// expiry, foreground return, and logout cancel the tick
    /// via `cancelKeepaliveSchedule`; suspension simply
    /// means the tick never fires, disclosed, not faked.
    private func scheduleKeepaliveTick(
        for target: BackgroundGraceReconnectPolicy
            .KeepaliveScheduleTarget
    ) {
        cancelKeepaliveTick()
        guard sceneActivity == .background else { return }
        let flush = heartbeatFlush
        if target.mode == .keepalive, flush == nil { return }
        let sleepMs = self.sleepMs
        keepaliveTickTask = Task { @MainActor [weak self] in
            await sleepMs(target.delayMs)
            guard let self, !Task.isCancelled,
                  self.sceneActivity == .background,
                  self.keepaliveScheduleTarget == target
            else { return }
            switch target.mode {
            case .keepalive:
                guard let flush else { return }
                self.keepaliveScheduleTarget = nil
                self.keepaliveTickTask = nil
                _ = await self.executeBackgroundHeartbeat(
                    work: flush
                )
            case .reconnectBackoff:
                guard self.autoReloginTask == nil else { return }
                self.keepaliveScheduleTarget = nil
                self.keepaliveTickTask = nil
                if case .scheduled = self.autoReconnectPhase {
                    self.updateAutoReconnectPhase(.idle)
                }
            }
        }
    }

    private func cancelKeepaliveTick() {
        keepaliveTickTask?.cancel()
        keepaliveTickTask = nil
    }

    /// Records a phase transition from the auto-relogin loop
    /// and re-syncs the keepalive/backoff deadline with the
    /// last bridge-fed agent-paused/online inputs, so a
    /// scheduled backoff arms (and an attempt/exhaustion
    /// releases it) without waiting for the next bridge sync.
    /// Before any bridge sync there are no known inputs, so
    /// only the phase is recorded.
    func updateAutoReconnectPhase(
        _ phase: BackgroundGraceReconnectPolicy.AutoReconnectPhase
    ) {
        autoReconnectPhase = phase
        guard hasKeepaliveInputs else { return }
        _ = syncKeepaliveSchedule(
            agentPaused: lastKeepaliveAgentPaused,
            online: lastKeepaliveOnline
        )
    }

    private func beginBackgroundGraceTaskIfNeeded() {
        guard !backgroundTaskActive else { return }
        if beginBackgroundTask() {
            backgroundTaskActive = true
        }
    }

    private func endBackgroundGraceTaskIfActive() {
        guard backgroundTaskActive else { return }
        backgroundTaskActive = false
        endBackgroundTask()
    }

    // MARK: - Incoming message notification evaluation

    /// Evaluates non-group chat entries (`ChatFreshness` + `shouldNotify`) and
    /// group chat entries (`GroupFreshness` + `shouldNotifyGroup`).
    ///
    /// Watermarks always advance (even when `.active`, `.inactive`, or toggles
    /// are off) so foregrounded history never re-notifies after backgrounding.
    func evaluateIncomingMessages(
        chatEntries: [BackgroundSessionChatInput],
        groupEntriesByGroup: [String: [BackgroundSessionGroupInput]],
        groupNames: [String: String],
        doNotDisturb: Bool = false
    ) {
        // 1. Non-group chat stream (1-to-1 IM, object IM, local, system).
        let freshChatIDs = Set(chatFreshness.freshIDs(chatEntries.map(\.id)))
        if !freshChatIDs.isEmpty {
            for entry in chatEntries where freshChatIDs.contains(entry.id) {
                guard BackgroundSessionPolicy.shouldNotify(
                    kind: entry.kind,
                    outgoing: entry.outgoing,
                    settings: settings,
                    scene: sceneActivity,
                    doNotDisturb: doNotDisturb
                ) else { continue }

                let rawID: Int
                let threadIdentifier: String
                switch entry.kind {
                case .im:
                    let key = entry.sessionKey ?? entry.fromName
                    rawID = backgroundSessionStableHash(key)
                    threadIdentifier = "im_\(key)"
                case .objectIm:
                    let key = entry.sessionKey ?? entry.fromName
                    rawID = backgroundSessionStableHash(key)
                    threadIdentifier = "object_im_\(key)"
                case .local:
                    rawID = 100
                    threadIdentifier = "local_chat"
                case .system:
                    continue
                }

                let shaped = BackgroundSessionPolicy.NotificationContent(
                    title: entry.fromName,
                    text: entry.text,
                    rawID: rawID
                )
                var categoryIdentifier: String?
                var userInfo: [String: String] = [:]
                var quickReplies: [String] = []
                var catchUpLine: String?
                if entry.kind == .im,
                   let targetId = entry.sessionKey.flatMap(UUID.init(uuidString:)),
                   let target = ChatDirectReplyPolicy.replyTarget(
                       channelId: ChatDirectReplyPolicy.channelPrivateIm,
                       destination: ChatDirectReplyPolicy.destinationPrivateIm,
                       targetId: targetId,
                       title: entry.fromName
                   ) {
                    categoryIdentifier = ChatDirectReplyPolicy.categoryIdentifier(for: target)
                    userInfo = ChatDirectReplyPolicy.extras(
                        target: target,
                        notificationId: shaped.requestID,
                        channelId: ChatDirectReplyPolicy.channelPrivateIm,
                        groupKey: ChatDirectReplyPolicy.defaultGroupKey
                    )
                    let threadKey = ChatIntelligenceController.imThreadKey(targetId)
                    let peerMessages = chatEntries
                        .filter { $0.kind == .im && $0.sessionKey == entry.sessionKey }
                        .map {
                            ChatDigestMessage(
                                id: $0.id,
                                senderName: $0.fromName,
                                text: $0.text,
                                timestampMs: 0,
                                isOutgoing: $0.outgoing,
                                isSystem: false
                            )
                        }
                    quickReplies = Array(
                        quickRepliesProvider(threadKey, peerMessages)
                            .prefix(ChatDirectReplyPolicy.maxQuickReplyActions)
                    )
                    if !quickReplies.isEmpty {
                        userInfo[ChatDirectReplyPolicy.extraQuickReplies] =
                            ChatDirectReplyPolicy.encodeQuickReplies(quickReplies)
                    }
                    let incomingBurstCount = peerMessages.filter { !$0.isOutgoing }.count
                    if incomingBurstCount >= 2,
                       let line = catchUpLineProvider(threadKey, peerMessages, incomingBurstCount) {
                        catchUpLine = line
                        userInfo[ChatDirectReplyPolicy.extraCatchUpLine] = line
                    }
                }
                let finalBody = catchUpLine.map { "\($0)\n\(shaped.body)" } ?? shaped.body
                postNotification(BackgroundSessionNotificationPayload(
                    identifier: "\(shaped.requestID)",
                    title: shaped.title,
                    body: finalBody,
                    expandedBody: shaped.expandedBody,
                    threadIdentifier: threadIdentifier,
                    categoryIdentifier: categoryIdentifier,
                    userInfo: userInfo,
                    quickReplies: quickReplies,
                    catchUpLine: catchUpLine
                ))
            }
        }

        // 2. Group chat stream (per-group last-ID watermarks,
        // Android PR #382; freshness advances before the DND /
        // scene / toggle gates so suppressed mail never
        // re-notifies).
        let freshByGroup = groupFreshness.freshIDs(
            byGroup: groupEntriesByGroup.mapValues { $0.map(\.id) }
        )
        for groupID in freshByGroup.keys.sorted() {
            let freshIDs = Set(freshByGroup[groupID] ?? [])
            let messages = (groupEntriesByGroup[groupID] ?? [])
                .filter { freshIDs.contains($0.id) }
            let groupName = groupNames[groupID]
            let rawID = backgroundSessionStableHash(groupID)
            for entry in messages {
                guard BackgroundSessionPolicy.shouldNotifyGroup(
                    outgoing: entry.outgoing,
                    settings: settings,
                    scene: sceneActivity,
                    doNotDisturb: doNotDisturb
                ) else { continue }
                let title = BackgroundSessionPolicy.groupTitle(
                    groupName: groupName,
                    fromName: entry.fromName
                )
                let shaped = BackgroundSessionPolicy.NotificationContent(
                    title: title,
                    text: entry.text,
                    rawID: rawID
                )
                var categoryIdentifier: String?
                var userInfo: [String: String] = [:]
                var quickReplies: [String] = []
                var catchUpLine: String?
                if let groupUuid = UUID(uuidString: groupID),
                   let target = ChatDirectReplyPolicy.replyTarget(
                       channelId: ChatDirectReplyPolicy.channelGroupChat,
                       destination: ChatDirectReplyPolicy.destinationGroupChat,
                       targetId: groupUuid,
                       title: groupName ?? entry.fromName
                   ) {
                    categoryIdentifier = ChatDirectReplyPolicy.categoryIdentifier(for: target)
                    userInfo = ChatDirectReplyPolicy.extras(
                        target: target,
                        notificationId: shaped.requestID,
                        channelId: ChatDirectReplyPolicy.channelGroupChat,
                        groupKey: ChatDirectReplyPolicy.defaultGroupKey
                    )
                    let threadKey = ChatIntelligenceController.groupThreadKey(groupUuid)
                    let groupMessages = (groupEntriesByGroup[groupID] ?? []).map {
                        ChatDigestMessage(
                            id: $0.id,
                            senderName: $0.fromName,
                            text: $0.text,
                            timestampMs: 0,
                            isOutgoing: $0.outgoing,
                            isSystem: false
                        )
                    }
                    quickReplies = Array(
                        quickRepliesProvider(threadKey, groupMessages)
                            .prefix(ChatDirectReplyPolicy.maxQuickReplyActions)
                    )
                    if !quickReplies.isEmpty {
                        userInfo[ChatDirectReplyPolicy.extraQuickReplies] =
                            ChatDirectReplyPolicy.encodeQuickReplies(quickReplies)
                    }
                    let incomingBurstCount = groupMessages.filter { !$0.isOutgoing }.count
                    if incomingBurstCount >= 2,
                       let line = catchUpLineProvider(threadKey, groupMessages, incomingBurstCount) {
                        catchUpLine = line
                        userInfo[ChatDirectReplyPolicy.extraCatchUpLine] = line
                    }
                }
                let finalBody = catchUpLine.map { "\($0)\n\(shaped.body)" } ?? shaped.body
                postNotification(BackgroundSessionNotificationPayload(
                    identifier: "\(shaped.requestID)",
                    title: shaped.title,
                    body: finalBody,
                    expandedBody: shaped.expandedBody,
                    threadIdentifier: "group_\(groupID)",
                    categoryIdentifier: categoryIdentifier,
                    userInfo: userInfo,
                    quickReplies: quickReplies,
                    catchUpLine: catchUpLine
                ))
            }
        }
    }

    // MARK: - Deferred auto-relogin state machine

    /// Evaluates `BackgroundSessionPolicy.reloginDecision` and starts the
    /// auto-relogin task if `.schedule`. Returns the decision for callers/tests.
    @discardableResult
    func evaluateReloginIfNeeded(savedPassword: String = "") -> BackgroundSessionPolicy.ReloginDecision {
        let decision = BackgroundSessionPolicy.reloginDecision(
            retained: retainedLogin,
            settings: settings,
            jobAlreadyRunning: autoReloginTask != nil,
            savedPassword: savedPassword,
            scene: sceneActivity
        )
        guard decision == .schedule else {
            return decision
        }
        guard let gridKey = retainedLogin.gridKey else {
            return .notEligible
        }
        let name = retainedLogin.name
        let secret = retainedLogin.effectiveSecret(savedPassword: savedPassword)
        guard !secret.isEmpty else {
            return .notEligible
        }

        setReloginState(active: true, status: BackgroundSessionPolicy.statusReconnecting, attempt: 0)
        autoReloginTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.runAutoReloginLoop(gridKey: gridKey, name: name, secret: secret)
        }
        return .schedule
    }

    /// Cancels any running auto-relogin task and clears the reconnecting UI state.
    func cancelAutoRelogin() {
        autoReloginTask?.cancel()
        autoReloginTask = nil
        // c958: a cancelled loop will never meet its scheduled
        // backoff deadline; clear the phase now (re-syncing the
        // schedule) instead of leaving a stale `.scheduled`
        // target blocking keepalive. `.exhausted` is kept: it
        // arms no backoff and records the give-up.
        switch autoReconnectPhase {
        case .scheduled, .attempting:
            updateAutoReconnectPhase(.idle)
        case .idle, .waitingForNetwork, .exhausted:
            break
        }
        updateAutoReconnectPhase(.idle)
        if isAutoReconnecting || reconnectingAttempt != 0 {
            setReloginState(active: false, status: BackgroundSessionPolicy.statusConnected, attempt: 0)
        }
    }

    /// Awaits completion of any active auto-relogin task (used by unit tests).
    func waitForAutoReloginTask() async {
        await autoReloginTask?.value
    }

    private func runAutoReloginLoop(gridKey: String, name: String, secret: String) async {
        defer {
            autoReloginTask = nil
            if autoReconnectPhase != .exhausted {
                updateAutoReconnectPhase(.idle)
            }
        }

        for attempt in 0 ... BackgroundSessionPolicy.maxAutoReloginAttempts {
            if Task.isCancelled {
                setReloginState(active: false, status: BackgroundSessionPolicy.statusConnected, attempt: 0)
                return
            }

            let gate = BackgroundSessionPolicy.attemptGate(
                attempt: attempt,
                retained: retainedLogin,
                settings: settings,
                state: currentConnectionState(),
                scene: sceneActivity
            )
            switch gate {
            case .giveUp:
                updateAutoReconnectPhase(.exhausted)
                setReloginState(active: false, status: BackgroundSessionPolicy.statusConnected, attempt: 0)
                onReloginGaveUp()
                return
            case .stopConnected, .stopUserOrPrefOff:
                setReloginState(active: false, status: BackgroundSessionPolicy.statusConnected, attempt: 0)
                return
            case .deferUntilActive:
                // Pause without burning attempts; returning to `.active` will
                // re-evaluate `reloginDecision` and schedule again.
                setReloginState(active: false, status: BackgroundSessionPolicy.statusReconnecting, attempt: 0)
                return
            case .waitDelayThenLogin:
                updateAutoReconnectPhase(
                    .scheduled(delayMs: BackgroundSessionPolicy.autoReloginDelayMs)
                )
                setReloginState(
                    active: true,
                    status: BackgroundSessionPolicy.statusReconnecting,
                    attempt: attempt + 1
                )
            case .stopNotDisconnected, .stopMfa, .attemptFailed:
                setReloginState(active: false, status: BackgroundSessionPolicy.statusConnected, attempt: 0)
                return
            }

            await sleepMs(BackgroundSessionPolicy.autoReloginDelayMs)
            if Task.isCancelled {
                setReloginState(active: false, status: BackgroundSessionPolicy.statusConnected, attempt: 0)
                return
            }

            let afterGate = BackgroundSessionPolicy.afterDelayGate(
                retained: retainedLogin,
                state: currentConnectionState(),
                scene: sceneActivity
            )
            switch afterGate {
            case .waitDelayThenLogin:
                break
            case .deferUntilActive:
                setReloginState(active: false, status: BackgroundSessionPolicy.statusReconnecting, attempt: 0)
                return
            case .stopConnected, .stopUserOrPrefOff, .stopNotDisconnected,
                 .stopMfa, .attemptFailed, .giveUp:
                setReloginState(active: false, status: BackgroundSessionPolicy.statusConnected, attempt: 0)
                return
            }

            let request = BackgroundSessionPolicy.ReloginRequest(
                savePassword: savePasswordPreference(gridKey, name)
            )
            updateAutoReconnectPhase(.attempting)
            performRelogin(gridKey, name, secret, request)

            var waitedMs: Int64 = 0
            while !Task.isCancelled {
                if isFatalAuthFailure() {
                    retainedLogin.clearForLogoutOrAltSwitch()
                    setReloginState(active: false, status: BackgroundSessionPolicy.statusConnected, attempt: 0)
                    return
                }
                if let outcome = BackgroundSessionPolicy.resolveOutcome(
                    state: currentConnectionState(),
                    needsMfa: isNeedsMfa(),
                    loginFailed: isLoginFailed(),
                    waitedMs: waitedMs,
                    userWantsConnected: retainedLogin.userWantsConnected
                ) {
                    switch outcome {
                    case .stopConnected, .stopMfa, .stopUserOrPrefOff:
                        setReloginState(active: false, status: BackgroundSessionPolicy.statusConnected, attempt: 0)
                        return
                    case .attemptFailed:
                        break
                    case .waitDelayThenLogin, .stopNotDisconnected, .giveUp, .deferUntilActive:
                        setReloginState(active: false, status: BackgroundSessionPolicy.statusConnected, attempt: 0)
                        return
                    }
                    break
                }
                await sleepMs(BackgroundSessionPolicy.attemptResolvePollMs)
                waitedMs += BackgroundSessionPolicy.attemptResolvePollMs
            }
        }
    }

    private func setReloginState(active: Bool, status: String, attempt: Int) {
        isAutoReconnecting = active
        reconnectingStatusText = status
        reconnectingAttempt = attempt
        onReloginStateChanged(active, status, attempt)
    }
}
