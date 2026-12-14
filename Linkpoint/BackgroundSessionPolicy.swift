// Linkpoint for iOS — background session / notifications /
// auto-relogin (mirror cycle 426, STAGED, sub-chunk A).
//
// Swift translation of Android e2584fd5bd8072965afb53e2838e0ac2734b96fa
// sub-chunk A only (Lumiya-model background session, auto-relogin,
// message notifications), read exactly via PAT route (gh.py GET,
// GH_LIMIT=1000000, STATUS 200, 18 files; A = Prefs +20,
// ViewerService +48/-2, ViewerHost A hunks, MainActivity +11,
// GraphicsSettingsSection +36, manifest +2, LocalGridService +6).
// Crash-safety/VRAM/glass/list-item hunks are other sub-chunks,
// NOT mirrored here. Landing BLOCKED on s896 flag — staged only,
// not landed to Kaleaon/Linkpoint-Apple. No Xcode here — Apple
// proof pending, UNVERIFIED-ON-APPLE.
//
// iOS parameters (translation, never Android/macOS copy):
// Swift/SwiftUI, Filament Metal, base iosArm64/iosSimulatorArm64
// XCFramework; touch, single-window phone/tablet, safe areas
// owned by shell, STRICT iOS background limits. What iOS CANNOT
// do, labelled not faked: no START_STICKY foreground service, no
// session survival after swipe-kill (user termination is final),
// no WifiLock/WAKE_LOCK, no indefinite background UDP/session, no
// Android-15 dataSync onTimeout analogue, no ongoing status
// notification. The shell may request finite background time
// (beginBackgroundTask, system-determined) and post local
// notifications only while the process is alive and not yet
// suspended; after suspension nothing runs until foregrounding
// (or a future APNs push design, which needs a server and is
// NOT invented here). Auto-relogin attempts therefore DEFER
// while scenePhase != .active instead of burning attempts.
// Pure value types only: no SwiftUI/UIKit/UserNotifications
// imports; the shell maps ScenePhase/UNUserNotificationCenter
// onto these decisions at landing.

import Foundation

enum BackgroundSessionPolicy {
    // Android constants, exact.
    static let maxAutoReloginAttempts = 10
    static let autoReloginDelayMs: Int64 = 3_000
    static let attemptResolveWaitMs: Int64 = 45_000
    static let attemptResolvePollMs: Int64 = 500
    static let reloginStartLocation = "last"
    static let statusReconnecting = "Reconnecting…"
    static let statusConnected = "Connected"
    static let notificationBodyLimit = 240
    static let notificationBigBodyLimit = 1_000
    static let notificationIDBase = 2_000
    static let notificationIDMask = 0x3FF
    static let minTouchTargetPt: Double = 44 // iOS floor (Android 48dp)

    // MARK: - Preferences (Prefs.kt keys + defaults, exact)

    struct Settings: Equatable {
        var autoReconnect: Bool = true // "auto_reconnect"
        var notifyImGroup: Bool = true // "notify_im_group"
        var notifyLocalChat: Bool = false // "notify_local_chat"
        /// Android keepWifiOn ("keep_wifi_on", default on) holds a
        /// WifiLock. iOS has no equivalent lock: this records the
        /// user's keep-connection INTENT only — at landing it
        /// gates requesting finite background time, nothing more.
        var keepConnection: Bool = true // "keep_wifi_on"
    }

    /// Settings toggles. Android ships three switch rows (exact
    /// titles/summaries below); keepWifiOn is pref-only there.
    /// iOS keeps the same three rows; a fourth keep-connection
    /// row is a landing decision (its effect is weaker on iOS,
    /// so its copy must not promise Android behaviour).
    struct ToggleRow: Equatable {
        var key: String
        var title: String
        var summaryOn: String
        var summaryOff: String
        var testTag: String
    }

    static let toggleRows: [ToggleRow] = [
        ToggleRow(
            key: "auto_reconnect",
            title: "Auto-Reconnect After Network Change",
            summaryOn: "Active — if the connection drops or you switch networks, Linkpoint logs back in at your last location automatically",
            summaryOff: "Off — a dropped connection stays logged out until you sign in again",
            testTag: "settings_auto_reconnect_toggle"
        ),
        ToggleRow(
            key: "notify_im_group",
            title: "IM & Group Notifications in Background",
            summaryOn: "Active — incoming IMs and group chat notify while Linkpoint runs in the background",
            summaryOff: "Off — no message notifications while backgrounded",
            testTag: "settings_notify_im_group_toggle"
        ),
        ToggleRow(
            key: "notify_local_chat",
            title: "Local Chat Notifications in Background",
            summaryOn: "Active — nearby local chat also notifies while backgrounded",
            summaryOff: "Off — nearby chat stays quiet in the background",
            testTag: "settings_notify_local_chat_toggle"
        ),
    ]

    // MARK: - Retained credentials (memory only)

    /// Retained for auto-relogin only. Never persisted beyond the
    /// existing opt-in saved-password store (Keychain on iOS).
    /// Cleared on explicit logout and on alt-switch (Android
    /// clears retainedSecret + userWantsConnected + cancels the
    /// job in both paths; grid/name are overwritten next login).
    struct RetainedLogin: Equatable {
        var userWantsConnected = false
        var gridKey: String?
        var gridLabel = ""
        var loginUrl = ""
        var allowInsecureHTTP = false
        var name = ""
        var secret = ""
        var wasConnected = false

        mutating func recordLogin(
            gridKey: String,
            name: String,
            secret: String,
            gridLabel: String = "",
            loginUrl: String = "",
            allowInsecureHTTP: Bool = false
        ) {
            userWantsConnected = true
            self.gridKey = gridKey
            self.gridLabel = gridLabel
            self.loginUrl = loginUrl
            self.allowInsecureHTTP = allowInsecureHTTP
            self.name = name
            self.secret = secret
        }

        /// Logout / alt-switch: identical clearing in Android.
        mutating func clearForLogoutOrAltSwitch() {
            userWantsConnected = false
            secret = ""
            loginUrl = ""
            allowInsecureHTTP = false
        }

        /// secret.ifEmpty { savedPassword(grid, name) }
        func effectiveSecret(savedPassword: String) -> String {
            secret.isEmpty ? savedPassword : secret
        }
    }

    // MARK: - Auto-relogin (final fallback behind PR72 handover)

    enum ConnectionState: Equatable {
        case disconnected, connecting, connected, reconnecting, loggingOut
    }

    /// scenePhase mapping done by shell: .active / .inactive /
    /// .background. Only .active runs timers and sockets freely.
    enum SceneActivity: Equatable {
        case active, inactive, background
    }

    enum ReloginDecision: Equatable {
        case schedule
        case alreadyRunning
        case notEligible
        case deferUntilActive
    }

    /// Disconnect-edge gate (ViewerHost state collector):
    /// wasConnected && userWantsConnected && autoReconnect, plus
    /// scheduleAutoReconnect's own guards (job active, retained
    /// grid/name/secret present). iOS addition, labelled: while
    /// not .active the attempt defers (suspended process cannot
    /// run the 3 s delay or the login) and does not count.
    static func reloginDecision(
        retained: RetainedLogin, settings: Settings,
        jobAlreadyRunning: Bool, savedPassword: String,
        scene: SceneActivity
    ) -> ReloginDecision {
        guard retained.wasConnected, retained.userWantsConnected,
              settings.autoReconnect else { return .notEligible }
        if jobAlreadyRunning { return .alreadyRunning }
        guard retained.gridKey != nil, !retained.name.isBlank,
              !retained.effectiveSecret(savedPassword: savedPassword).isEmpty
        else { return .notEligible }
        if scene != .active { return .deferUntilActive }
        return .schedule
    }

    enum AttemptStep: Equatable {
        case waitDelayThenLogin // post status, delay 3 s, re-check, login at "last"
        case stopConnected
        case stopUserOrPrefOff
        case stopNotDisconnected // after delay: state != DISCONNECTED
        case stopMfa // LoginUi.NeedsMfa during resolve wait
        case attemptFailed // Failed && DISCONNECTED: next attempt
        case giveUp // 10 attempts exhausted
        case deferUntilActive
    }

    /// One loop iteration's pre-delay gate (attempt is 0-based,
    /// Android repeat(10)). Status text posts before the delay.
    static func attemptGate(
        attempt: Int, retained: RetainedLogin, settings: Settings,
        state: ConnectionState, scene: SceneActivity
    ) -> AttemptStep {
        if attempt >= maxAutoReloginAttempts { return .giveUp }
        if !retained.userWantsConnected || !settings.autoReconnect {
            return .stopUserOrPrefOff
        }
        if state == .connected { return .stopConnected }
        if scene != .active { return .deferUntilActive }
        return .waitDelayThenLogin
    }

    /// After the 3 s delay, before calling login().
    static func afterDelayGate(
        retained: RetainedLogin, state: ConnectionState,
        scene: SceneActivity
    ) -> AttemptStep {
        if !retained.userWantsConnected { return .stopUserOrPrefOff }
        if state != .disconnected { return .stopNotDisconnected }
        if scene != .active { return .deferUntilActive }
        return .waitDelayThenLogin
    }

    /// Resolve-wait outcome (45 s cap, 500 ms poll).
    static func resolveOutcome(
        state: ConnectionState, needsMfa: Bool, loginFailed: Bool,
        waitedMs: Int64, userWantsConnected: Bool
    ) -> AttemptStep? {
        if state == .connected { return .stopConnected }
        if needsMfa { return .stopMfa }
        if loginFailed && state == .disconnected { return .attemptFailed }
        if !userWantsConnected { return .stopUserOrPrefOff }
        if waitedMs >= attemptResolveWaitMs { return .attemptFailed }
        return nil // keep waiting
    }

    /// login() arguments Android passes, exact. remember=true,
    /// mfaToken="" (an MFA demand stops the loop, never guessed),
    /// tosAccepted=true, savePassword follows the existing pref.
    struct ReloginRequest: Equatable {
        var start = reloginStartLocation
        var remember = true
        var mfaToken = ""
        var tosAccepted = true
        var savePassword: Bool
    }

    // MARK: - Background message notifications

    enum ChatKind: Equatable {
        case im, objectIm, local, system
    }

    /// Android: notify only while app NOT in foreground
    /// (appInForeground false from MainActivity.onStop). iOS
    /// mapping: .background only — .inactive is transient
    /// (Control Center, incoming-call banner) with the app still
    /// visible, so notifying then would double-surface. Labelled
    /// delta G-426-2. Outgoing and SYSTEM never notify.
    static func shouldNotify(
        kind: ChatKind, outgoing: Bool, settings: Settings,
        scene: SceneActivity, doNotDisturb: Bool = false
    ) -> Bool {
        if outgoing || doNotDisturb || scene != .background { return false }
        switch kind {
        case .im, .objectIm: return settings.notifyImGroup
        case .local: return settings.notifyLocalChat
        case .system: return false
        }
    }

    /// Group chat: same notifyImGroup gate, outgoing and
    /// Do Not Disturb skipped (Android PR #382 DND guards).
    static func shouldNotifyGroup(
        outgoing: Bool, settings: Settings, scene: SceneActivity,
        doNotDisturb: Bool = false
    ) -> Bool {
        !outgoing && !doNotDisturb && scene == .background
            && settings.notifyImGroup
    }

    /// Chat-stream freshness: first emission is history loaded at
    /// login (seed lastChatId, notify nothing); later, fresh =
    /// id > lastChatId, then lastChatId advances to the max seen
    /// even when foregrounded (Android updates before the
    /// foreground check, so foregrounded mail never re-notifies).
    struct ChatFreshness: Equatable {
        private(set) var lastChatId: Int64 = -1
        private(set) var firstEmission = true

        mutating func freshIDs(_ ids: [Int64]) -> [Int64] {
            if firstEmission {
                firstEmission = false
                if let maxId = ids.max() { lastChatId = maxId }
                return []
            }
            let fresh = ids.filter { $0 > lastChatId }
            if let maxId = ids.max() { lastChatId = max(lastChatId, maxId) }
            return fresh
        }
    }

    /// Group-stream freshness (Android PR #382): per-group
    /// last-entry-ID watermarks with a first-emission baseline,
    /// replacing seen-count tracking — a count cannot see a
    /// sliding window (size pinned at the 500-entry cap) and
    /// seeded a newly active group's first message as history.
    /// The first snapshot baselines every group present (login
    /// history, notify nothing); a group appearing later
    /// notifies from its first entry, and entries past the cap
    /// notify because their IDs exceed the watermark.
    /// Watermarks advance even when foregrounded / DND / toggle
    /// off (the caller evaluates freshness before the notify
    /// gate), so suppressed mail never re-notifies.
    /// Deliberate delta from Android #382: an empty snapshot, a
    /// vanished group, or an emptied list RETAINS its watermark
    /// (Android clears it, so re-emitted history re-notifies).
    /// Entry IDs are session-monotonic and logout resets
    /// freshness, so retention only suppresses true duplicates.
    struct GroupFreshness: Equatable {
        private(set) var lastIDsByGroup: [String: Int64] = [:]
        private(set) var firstEmission = true

        mutating func freshIDs(
            byGroup: [String: [Int64]]
        ) -> [String: [Int64]] {
            if firstEmission {
                firstEmission = false
                for (groupID, ids) in byGroup {
                    if let maxID = ids.max() {
                        lastIDsByGroup[groupID] = maxID
                    }
                }
                return [:]
            }
            var fresh: [String: [Int64]] = [:]
            for (groupID, ids) in byGroup {
                guard let maxID = ids.max() else { continue }
                let lastID = lastIDsByGroup[groupID] ?? -1
                var seen = Set<Int64>()
                var newIDs: [Int64] = []
                for id in ids where id > lastID && !seen.contains(id) {
                    seen.insert(id)
                    newIDs.append(id)
                }
                lastIDsByGroup[groupID] = max(lastID, maxID)
                if !newIDs.isEmpty { fresh[groupID] = newIDs }
            }
            return fresh
        }
    }

    /// Notification content shaping (postMessageNotification):
    /// title falls back to "Linkpoint" when blank, body 240
    /// chars, expanded 1000, id 2000 + (id & 0x3FF), auto-cancel
    /// on open. iOS: UNMutableNotificationContent title/body,
    /// threadIdentifier = session/group for grouping; the numeric
    /// id becomes the request identifier string. Channel
    /// "messages"/"Messages"/IMPORTANCE_DEFAULT has no iOS twin —
    /// authorization + interruption level are landing work.
    struct NotificationContent: Equatable {
        var title: String
        var body: String
        var expandedBody: String
        var requestID: Int

        init(title: String, text: String, rawID: Int) {
            self.title = title.isBlank ? "Linkpoint" : title
            body = String(text.prefix(BackgroundSessionPolicy.notificationBodyLimit))
            expandedBody = String(text.prefix(BackgroundSessionPolicy.notificationBigBodyLimit))
            requestID = BackgroundSessionPolicy.notificationIDBase
                + (rawID & BackgroundSessionPolicy.notificationIDMask)
        }
    }

    /// Group title format: "<group> · <from>", group falls back
    /// to "Group" when unknown.
    static func groupTitle(groupName: String?, fromName: String) -> String {
        "\(groupName ?? "Group") · \(fromName)"
    }

    // MARK: - Background-session honesty (iOS limits)

    /// What the shell may promise per scene state. Android's
    /// ViewerService guarantees (START_STICKY, task-removal
    /// survival, WiFi lock, ongoing status, dataSync timeout
    /// clean-stop) have NO iOS equivalents — see header. The
    /// strongest honest iOS offer: finite background-task time
    /// to finish in-flight work, then suspension; on return,
    /// PR72 handover / this auto-relogin contract recovers.
    enum BackgroundPromise: Equatable {
        case fullSession // .active
        case transientOnly // .inactive: no new work started
        case finiteGraceThenSuspend // .background, keepConnection on
        case suspendPromptly // .background, keepConnection off
    }

    static func backgroundPromise(
        scene: SceneActivity, settings: Settings
    ) -> BackgroundPromise {
        switch scene {
        case .active: return .fullSession
        case .inactive: return .transientOnly
        case .background:
            return settings.keepConnection
                ? .finiteGraceThenSuspend : .suspendPromptly
        }
    }
}

private extension String {
    var isBlank: Bool {
        trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
