// Mirror cycle 545 (iOS): Android PR #383 (merge
// e6185205, 10 files +538/-249) "Split Notifications
// and Connection panels with drawer shortcut",
// translated to iOS parameters: touch, single-window
// phone/tablet, safe areas owned by the shell, strict
// lifecycle (scenePhase, finite background grace, no
// WifiLock / battery-exemption analogue), VoiceOver
// instead of TalkBack. Never a copy of Android/macOS.
//
// Android delta: messaging + connectivity preferences
// leave GraphicsSettingsPanel for top-level
// Notifications and Connection & Background panels in
// SettingsScreen (live subtitles, four category rows
// with channel shortcuts, auto-reconnect / keep-Wi-Fi /
// battery-optimization rows refreshed ON_RESUME);
// SettingsSectionRole gains NOTIFICATIONS/CONNECTIVITY
// accents per palette family; the notification drawer
// gains a 48dp header gear that closes the drawer,
// opens Settings on the More destination and scrolls
// to the Notifications panel via a one-shot target key.
//
// Prior iOS credit, not duplicated: BackgroundSession
// Policy/View (cycle 426: auto_reconnect, combined
// notify_im_group, notify_local_chat, keep_wifi_on
// keys, honest iOS background limits),
// NotificationCenterPolicy (cycle 434: drawer metrics),
// SettingsThemeStyle (cycle 349: shape/spacing, no
// section roles). Genuine gaps this contract pins: no
// unified Settings screen, no section-role accents, no
// split panels, no four-category split (IM/group are
// combined, world alerts absent), no drawer gear, no
// one-shot scroll target. Live wiring is G-545-1.
// UNVERIFIED-ON-APPLE (no Xcode); Appetize owed G-545-2.

import Foundation

/// Android `SettingsSectionRole`, same seven cases in
/// the same order (NOTIFICATIONS/CONNECTIVITY inserted
/// by PR #383 between APPEARANCE and GRAPHICS).
enum SettingsSectionRole: String, Equatable, CaseIterable {
    case overview, appearance, notifications, connectivity
    case graphics, controls, advanced
}

/// Android `PaletteFamily` preset groups.
enum SettingsPaletteFamily: String, Equatable, CaseIterable {
    case all, terminalNeon, consoleAmber, metalJewel, daylight
}

/// Semantic accent token a section role resolves to;
/// the shell maps tokens to themed colours (Material
/// colorScheme roles + Linkpoint extra info/ok/warn).
enum SettingsAccentToken: String, Equatable, CaseIterable {
    case primary, secondary, tertiary, info, ok, warn
}

/// The four background-alert categories, Android order.
/// iOS has no per-category system channel: every
/// category shares the one app notification setting,
/// so the Android channel-shortcut button translates
/// to a single system-settings row (see below).
enum NotificationCategorySetting: String, Equatable, CaseIterable {
    case privateIM, groupChat, localChat, worldAlerts

    var toggleIdentifier: String {
        switch self {
        case .privateIM: return "settings_notify_private_im_toggle"
        case .groupChat: return "settings_notify_group_chat_toggle"
        case .localChat: return "settings_notify_local_chat_toggle"
        case .worldAlerts: return "settings_notify_world_alerts_toggle"
        }
    }

    /// Android per-channel shortcut identifier, kept for
    /// parity auditing; iOS renders no such button.
    var androidChannelButtonTag: String {
        switch self {
        case .privateIM: return "settings_notify_private_im_channel_button"
        case .groupChat: return "settings_notify_group_chat_channel_button"
        case .localChat: return "settings_notify_local_chat_channel_button"
        case .worldAlerts: return "settings_notify_world_alerts_channel_button"
        }
    }
}

/// Top-level Settings panels addressable by the one-shot
/// scroll target. Raw values are the Android LazyColumn
/// item keys, preserved verbatim.
enum SettingsPanelKey: String, Equatable, CaseIterable {
    case notifications = "settings_notifications_panel"
    case connection = "settings_connection_panel"
    case graphics = "settings_graphics_panel"

    var role: SettingsSectionRole {
        switch self {
        case .notifications: return .notifications
        case .connection: return .connectivity
        case .graphics: return .graphics
        }
    }
}

/// Which top-level panel owns a settings control.
/// PR #383 moved seven controls out of Graphics;
/// `keepWorldBackground` deliberately stays there.
enum SettingsControl: String, Equatable, CaseIterable {
    case notifyPrivateIM, notifyGroupChat, notifyLocalChat
    case notifyWorldAlerts, autoReconnect, keepWifiOn
    case batteryOptimization, keepWorldBackground

    var panel: SettingsPanelKey {
        switch self {
        case .notifyPrivateIM, .notifyGroupChat,
             .notifyLocalChat, .notifyWorldAlerts:
            return .notifications
        case .autoReconnect, .keepWifiOn, .batteryOptimization:
            return .connection
        case .keepWorldBackground:
            return .graphics
        }
    }

    var identifier: String {
        switch self {
        case .notifyPrivateIM:
            return NotificationCategorySetting.privateIM.toggleIdentifier
        case .notifyGroupChat:
            return NotificationCategorySetting.groupChat.toggleIdentifier
        case .notifyLocalChat:
            return NotificationCategorySetting.localChat.toggleIdentifier
        case .notifyWorldAlerts:
            return NotificationCategorySetting.worldAlerts.toggleIdentifier
        case .autoReconnect: return "settings_auto_reconnect_toggle"
        case .keepWifiOn: return "settings_keep_wifi_on_toggle"
        case .batteryOptimization:
            return "settings_battery_optimization_row"
        case .keepWorldBackground:
            return "settings_keep_world_background_toggle"
        }
    }
}

/// iOS translation of the Android battery-optimization
/// status: iOS grants no exemption, so the honest
/// signals are Low Power Mode and Background App
/// Refresh, refreshed when the scene becomes active
/// (the ON_RESUME analogue).
enum IOSBackgroundPowerStatus: String, Equatable, CaseIterable {
    case unrestricted, lowPowerMode, backgroundRefreshOff

    var subtitle: String {
        switch self {
        case .unrestricted: return "Background Unrestricted"
        case .lowPowerMode: return "Low Power Mode"
        case .backgroundRefreshOff: return "Background Refresh Off"
        }
    }

    static func resolve(lowPowerMode: Bool,
                        backgroundRefreshEnabled: Bool)
        -> IOSBackgroundPowerStatus {
        if lowPowerMode { return .lowPowerMode }
        if !backgroundRefreshEnabled { return .backgroundRefreshOff }
        return .unrestricted
    }
}

/// Ordered effects of the drawer gear shortcut, in
/// Android Root.kt order: close, arm target, request
/// Settings, switch destination.
enum DrawerSettingsShortcutEffect: String, Equatable, CaseIterable {
    case closeDrawer, armScrollTarget, requestSettings
    case switchToMoreDestination
}

enum NotificationsConnectionSettingsPolicy {
    static let totalNotificationCategories = 4
    /// Android gear is 48dp; iOS floor is 44pt, the
    /// larger target is kept for parity.
    static let drawerGearTargetPt: Double = 48
    static let drawerGearIdentifier = "notification_drawer_settings"
    static let drawerCloseIdentifier = "notification_drawer_close"
    static let drawerGearLabel = "Notification settings"
    /// Single iOS system-settings row replacing the four
    /// Android channel shortcuts.
    static let systemNotificationSettingsIdentifier =
        "settings_system_notifications_row"

    /// Top-level panel order in the unified Settings
    /// list. Android hardcodes scroll indices 3/4 in
    /// MoreScreens; that defect is not copied — the
    /// index is derived from this order by key identity,
    /// so inserting a panel above cannot misdirect the
    /// shortcut.
    static let orderedPanels: [SettingsPanelKey] = [
        .notifications, .connection, .graphics,
    ]

    static func panelIndex(for key: SettingsPanelKey) -> Int? {
        orderedPanels.firstIndex(of: key)
    }

    /// SettingsThemeStyle.sectionAccent table at
    /// e6185205, verbatim per family (DAYLIGHT and ALL
    /// share a branch on Android).
    static func sectionAccent(role: SettingsSectionRole,
                              family: SettingsPaletteFamily)
        -> SettingsAccentToken {
        switch family {
        case .terminalNeon:
            switch role {
            case .overview: return .primary
            case .appearance: return .tertiary
            case .notifications: return .info
            case .connectivity: return .secondary
            case .graphics: return .ok
            case .controls: return .info
            case .advanced: return .warn
            }
        case .consoleAmber:
            switch role {
            case .overview: return .primary
            case .appearance: return .secondary
            case .notifications: return .info
            case .connectivity: return .ok
            case .graphics: return .tertiary
            case .controls: return .warn
            case .advanced: return .secondary
            }
        case .metalJewel:
            switch role {
            case .overview: return .primary
            case .appearance: return .tertiary
            case .notifications: return .info
            case .connectivity: return .secondary
            case .graphics: return .primary
            case .controls: return .info
            case .advanced: return .warn
            }
        case .daylight, .all:
            switch role {
            case .overview: return .primary
            case .appearance: return .secondary
            case .notifications: return .tertiary
            case .connectivity: return .info
            case .graphics: return .primary
            case .controls: return .info
            case .advanced: return .warn
            }
        }
    }

    static func activeCategoryCount(
        _ enabled: [NotificationCategorySetting: Bool]
    ) -> Int {
        NotificationCategorySetting.allCases
            .filter { enabled[$0] == true }.count
    }

    /// "%1$d of %2$d channel(s) active". Android passes
    /// TOTAL as the plural quantity, so the singular
    /// form never renders; that defect is not copied —
    /// quantity keys on the active count.
    static func notificationsSubtitle(active: Int) -> String {
        let clamped = min(max(active, 0), totalNotificationCategories)
        let noun = clamped == 1 ? "channel" : "channels"
        return "\(clamped) of \(totalNotificationCategories) "
            + "\(noun) active"
    }

    /// "%1$s · %2$s" reconnect/power subtitle.
    static func connectionSubtitle(autoReconnect: Bool,
                                   power: IOSBackgroundPowerStatus)
        -> String {
        let reconnect = autoReconnect
            ? "Auto-reconnect on" : "Auto-reconnect off"
        return "\(reconnect) · \(power.subtitle)"
    }

    /// Graphics must hold no notification/connection
    /// control after the split (PR #383 contract test).
    static func graphicsPanelIsIsolated(
        _ controls: [SettingsControl]
    ) -> Bool {
        controls.allSatisfy { $0.panel == .graphics }
    }

    /// Gear renders only when a handler is wired
    /// (Android optional callback); close always shows.
    static func drawerGearVisible(hasHandler: Bool) -> Bool {
        hasHandler
    }

    static func drawerGearEffects() -> [DrawerSettingsShortcutEffect] {
        [.closeDrawer, .armScrollTarget, .requestSettings,
         .switchToMoreDestination]
    }

    /// One-shot scroll target: consumed exactly once.
    /// A known key yields its panel; an unknown key is
    /// ignored but still cleared (Android clears
    /// unconditionally), and a second consume is nil.
    struct ScrollTargetRequest: Equatable {
        private(set) var pendingKey: String?

        init(key: String?) { pendingKey = key }

        mutating func consume() -> SettingsPanelKey? {
            let key = pendingKey
            pendingKey = nil
            guard let key else { return nil }
            return SettingsPanelKey(rawValue: key)
        }
    }

    /// Power status refreshes only when the scene
    /// becomes active (returning from iOS Settings),
    /// never on background/inactive transitions.
    static func shouldRefreshPowerStatus(
        sceneBecameActive: Bool
    ) -> Bool {
        sceneBecameActive
    }
}

// Mirror cycle 1033 (iOS): Android daee1365 shared
// tone URI readability validator, translated to iOS
// parameters. Android resolves a stored tri-state
// (null/blank = system default, "silent" = silent,
// custom content/file/android.resource URI) and
// falls back to the default tone when the custom URI
// is malformed or unreadable, without mutating the
// persisted preference. iOS has no arbitrary-URI
// notification sound: UNNotificationSound is the
// system default or a named sound file in the app
// bundle / Library/Sounds. So the custom arm here
// is a bare sound file name, readability is injected
// (host checks bundle / Library/Sounds), and every
// malformed or unreadable custom value falls back
// to the system default exactly as on Android.
// Host mapping: .systemDefault ->
// UNNotificationSound.default, .silent -> no sound,
// .custom(name) -> UNNotificationSound(named: name).
enum NotificationTonePolicy {
    static let silentSentinel = "silent"

    enum Resolution: Equatable {
        case systemDefault
        case silent
        case custom(fileName: String)
    }

    /// Android Prefs.normalizeNotificationToneUri:
    /// nil for absent/blank, the sentinel for silent
    /// (trimmed, case-insensitive), else the trimmed
    /// custom value.
    static func normalize(_ stored: String?) -> String? {
        guard let clean = stored?
            .trimmingCharacters(in: .whitespacesAndNewlines),
            !clean.isEmpty else { return nil }
        return clean.lowercased() == silentSentinel
            ? silentSentinel : clean
    }

    static func isSilent(_ stored: String?) -> Bool {
        normalize(stored) == silentSentinel
    }

    /// A custom iOS tone is a bare sound file name:
    /// no scheme, no path separators, and an
    /// UNNotificationSound-supported extension.
    static func isSupportedCustomName(_ name: String) -> Bool {
        guard !name.contains("://"),
            !name.contains("/"), !name.contains("\\"),
            name != ".", name != ".." else { return false }
        let parts = name.split(
            separator: ".", omittingEmptySubsequences: false)
        guard parts.count >= 2,
            let ext = parts.last?.lowercased(),
            ["aiff", "wav", "caf"].contains(ext) else {
            return false
        }
        return !parts.dropLast().joined(separator: ".").isEmpty
    }

    /// Android resolveSoundUri order: silent first
    /// (readability never consulted), absent/blank ->
    /// default, malformed or unreadable custom ->
    /// default, readable custom -> custom. The stored
    /// preference is never modified here.
    static func resolve(
        stored: String?,
        isReadable: (String) -> Bool
    ) -> Resolution {
        guard let normalized = normalize(stored) else {
            return .systemDefault
        }
        if normalized == silentSentinel { return .silent }
        guard isSupportedCustomName(normalized),
            isReadable(normalized) else {
            return .systemDefault
        }
        return .custom(fileName: normalized)
    }
}

// Mirror cycle 1112 (iOS): Android 43191549
// "pause replay must not schedule a second OS check".
// Android rememberOsNotificationsEnabled hoisted the
// resume counter and last-checked pair out of the
// effect: a restart replays the current
// (permissionVersion, resumeCount) pair, and that
// replay must neither re-run the OS checker nor
// reset the retained result to initialEnabled. Only
// a future resume or a new permission version is a
// new pair and checks exactly once. The permission
// launcher only bumps the version; it must not also
// schedule a query. Registration catch-up is ignored
// because the initial check already covers the
// current state.
//
// iOS translation (never a copy): the host reads
// UNUserNotificationCenter.getNotificationSettings
// when this gate claims a check, feeds scenePhase
// .active transitions as future resumes (marking the
// registration catch-up), and bumps the permission
// version once from the authorization callback.
// Single-window touch shell; no Android lifecycle,
// channel, or produceState analogue is copied.
struct OsNotificationCheckGate: Equatable {
    private(set) var permissionVersion: Int
    private(set) var resumeCount: Int64
    private var lastCheckedPermission: Int?
    private var lastCheckedResume: Int64?
    private(set) var retainedEnabled: Bool?

    init(permissionVersion: Int = 0) {
        self.permissionVersion = permissionVersion
        self.resumeCount = 0
        self.lastCheckedPermission = nil
        self.lastCheckedResume = nil
        self.retainedEnabled = nil
    }

    /// Retained result wins; the initial value shows
    /// only before the first check completes, and a
    /// replay never resets back to it.
    func displayedEnabled(initialEnabled: Bool) -> Bool {
        retainedEnabled ?? initialEnabled
    }

    /// Claim the OS check for the current pair.
    /// Returns true exactly once per pair; a replay
    /// of an already-checked pair returns false.
    mutating func claimCheck() -> Bool {
        if lastCheckedPermission == permissionVersion,
           lastCheckedResume == resumeCount {
            return false
        }
        lastCheckedPermission = permissionVersion
        lastCheckedResume = resumeCount
        return true
    }

    mutating func recordCheckResult(_ enabled: Bool) {
        retainedEnabled = enabled
    }

    /// Scene became active. Registration catch-up is
    /// ignored (initial check covers it); a genuine
    /// future resume forms a new pair.
    mutating func noteSceneBecameActive(
        isRegistrationCatchUp: Bool
    ) {
        if isRegistrationCatchUp { return }
        resumeCount += 1
    }

    /// Authorization callback: bump the version once.
    /// The caller must not also schedule a query;
    /// the next claimCheck sees the new pair.
    mutating func notePermissionResult() {
        permissionVersion += 1
    }
}
