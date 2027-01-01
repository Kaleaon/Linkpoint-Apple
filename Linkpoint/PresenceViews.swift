// Linkpoint for iOS — presence status + auto-response UI.
//
// Mirror cycle 343 — Android a60b1d1c ("feat(viewer): add new UI
// layout packs and movement preferences", v2.0.0.106):
// `PresenceAndLogsUi.kt` — the PresenceStatusChip,
// PresenceSettingsDialog, and the presence half of
// AltAccountSwitcherDialog, re-expressed in iOS parameters —
// never copied from the Android shell.
//
// What this file is NOT (deliberately, see LANDING-NOTE §7):
// - The ChatLogHistorySheet half of PresenceAndLogsUi.kt is
//   cycle 340 (`ChatLogHistoryView.swift`) — NOT redone here.
// - The saved-accounts half of AltAccountSwitcherDialog is
//   cycle 341 (`SavedAccountsSheet.swift`) — NOT redone here;
//   this file only adds the presence section that sits above
//   it (`AltSwitcherPresenceSection`, patched into that sheet).
// - Simulator-side Away/Busy posture animations (`awayAnimId` and
//   `busyAnimId`) and optional `linkpoint_base` `AgentControl.AWAY`
//   capability probing are wired via `SocialChatStore.onSetPresenceStatus`
//   in `SessionBridge`. Busy mode couples with Do Not Disturb and
//   auto-declines configured incoming offers.
//
// iOS parameters honoured:
// - Touch-first: status chips + Save/Close at the 44pt floor;
//   no hover/focus affordances, no keyboard shortcuts.
// - Single-window phone/tablet form factor: the settings are a
//   NavigationStack sheet, safe-area aware; no desktop window.
// - SF Symbols stand in for the Material icons (Online =
//   checkmark, Away = clock, Busy = do-not-disturb); the
//   symbol names are first-Xcode-build pins (§7).
// - Labels, default messages, the 10-minute per-sender
//   auto-reply throttle, and the busy-auto-decline flag are
//   Android's values verbatim (PresenceAndAo.kt).

import SwiftUI
#if canImport(WidgetKit)
    import WidgetKit
#endif

/// Resident online presence (Android `PresenceStatus`,
/// core/tools/PresenceAndAo.kt:10-27). Raw values are the
/// Kotlin enum names, so a persisted / logged key round-trips.
enum PresenceStatus: String, CaseIterable, Codable, Equatable {
    case online = "ONLINE"
    case away = "AWAY"
    case busy = "BUSY"

    /// Android `label` verbatim.
    var label: String {
        switch self {
        case .online: return "Online"
        case .away: return "Away"
        case .busy: return "Busy (Do Not Disturb)"
        }
    }

    /// Android `shortLabel` verbatim.
    var shortLabel: String {
        switch self {
        case .online: return "Online"
        case .away: return "Away"
        case .busy: return "Busy"
        }
    }

    /// SF Symbol for the status (Android's Material icon in iOS
    /// form — first-Xcode-build pin: symbol names).
    var systemImage: String {
        switch self {
        case .online: return "checkmark.circle.fill"
        case .away: return "clock.fill"
        case .busy: return "minus.circle.fill"
        }
    }

    /// Android `PresenceStatus.fromKey`: case-insensitive,
    /// trims, unknown → `.online`.
    static func fromKey(_ raw: String?) -> PresenceStatus {
        guard let raw else { return .online }
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return allCases.first {
            $0.rawValue.lowercased(with: Locale(identifier: "en_US"))
                == key.lowercased(with: Locale(identifier: "en_US"))
        } ?? .online
    }

    /// Standard Second Life built-in Away animation UUID
    /// (`ANIM_AGENT_AWAY`), dispatched by `SessionBridge` on Away transitions.
    static let awayAnimId = UUID(uuidString: "fd037134-85d4-f241-72c6-4f42164fedee")!

    /// Standard Second Life built-in Busy animation UUID
    /// (`ANIM_AGENT_BUSY`), dispatched by `SessionBridge` on Busy transitions.
    static let busyAnimId = UUID(uuidString: "efcf670c-2d18-8128-973a-034ebc806b67")!

    /// Lossless conversion to the More-hub / design-pack shell presence enum.
    var morePresenceStatus: MorePresenceStatus {
        switch self {
        case .online: return .online
        case .away: return .away
        case .busy: return .busy
        }
    }

    /// Lossless conversion from the More-hub / design-pack shell presence enum.
    init(_ moreStatus: MorePresenceStatus) {
        switch moreStatus {
        case .online: self = .online
        case .away: self = .away
        case .busy: self = .busy
        }
    }
}

extension MorePresenceStatus {
    /// Lossless conversion to the bridge/settings `PresenceStatus` enum.
    var presenceStatus: PresenceStatus {
        PresenceStatus(self)
    }

    /// Lossless conversion from `PresenceStatus`.
    init(_ status: PresenceStatus) {
        self = status.morePresenceStatus
    }
}

/// Editable presence configuration, persisted locally
/// (Android `PresenceConfig`, PresenceAndAo.kt:28-46).
struct PresenceConfig: Codable, Equatable {
    static let defaultAutoAwayTimeoutSeconds: Int = PresenceAutoAwayTimeoutPreset.fiveMinutes.rawValue

    var status: PresenceStatus = .online
    var awayMessage: String = PresenceConfig.defaultAwayMessage
    var busyMessage: String = PresenceConfig.defaultBusyMessage
    var busyAutoDeclineTp: Bool = true
    var busyAutoDeclineInventory: Bool = true
    var busyAutoDeclineFriend: Bool = false
    var busyAutoDeclineGroupInvite: Bool = false
    var autoAwayTimeoutSeconds: Int = PresenceConfig.defaultAutoAwayTimeoutSeconds
    var autoAwayOnBackground: Bool = false
    var onlineAutoResponseEnabled: Bool = false
    var onlineAutoResponseMessage: String = PresenceConfig.defaultOnlineAutoResponseMessage
    var nonFriendAutoResponseEnabled: Bool = false
    var nonFriendAutoResponseMessage: String = PresenceConfig.defaultNonFriendAutoResponseMessage
    var mutedAutoResponseEnabled: Bool = false
    var mutedAutoResponseMessage: String = PresenceConfig.defaultMutedAutoResponseMessage
    var sendTyping: Bool = true

    private enum CodingKeys: String, CodingKey {
        case status
        case awayMessage
        case busyMessage
        case busyAutoDeclineTp
        case busyAutoDeclineInventory
        case busyAutoDeclineFriend
        case busyAutoDeclineGroupInvite
        case autoAwayTimeoutSeconds
        case autoAwayOnBackground
        case onlineAutoResponseEnabled
        case onlineAutoResponseMessage
        case nonFriendAutoResponseEnabled
        case nonFriendAutoResponseMessage
        case mutedAutoResponseEnabled
        case mutedAutoResponseMessage
        case sendTyping
    }

    static let defaultAwayMessage =
        "I am currently away from my device and will reply when I return."
    static let defaultBusyMessage =
        "I am in Busy mode right now and cannot respond to messages."
    static let defaultOnlineAutoResponseMessage =
        "I am currently online, but using auto-response and will reply when available."
    static let defaultNonFriendAutoResponseMessage =
        "I am currently only responding to friends and will reply when available."
    static let defaultMutedAutoResponseMessage =
        "You have been muted and your messages are not being received."

    init(
        status: PresenceStatus = .online,
        awayMessage: String = PresenceConfig.defaultAwayMessage,
        busyMessage: String = PresenceConfig.defaultBusyMessage,
        busyAutoDeclineTp: Bool = true,
        busyAutoDeclineInventory: Bool = true,
        busyAutoDeclineFriend: Bool = false,
        busyAutoDeclineGroupInvite: Bool = false,
        autoAwayTimeoutSeconds: Int = PresenceConfig.defaultAutoAwayTimeoutSeconds,
        autoAwayOnBackground: Bool = false,
        onlineAutoResponseEnabled: Bool = false,
        onlineAutoResponseMessage: String = PresenceConfig.defaultOnlineAutoResponseMessage,
        nonFriendAutoResponseEnabled: Bool = false,
        nonFriendAutoResponseMessage: String = PresenceConfig.defaultNonFriendAutoResponseMessage,
        mutedAutoResponseEnabled: Bool = false,
        mutedAutoResponseMessage: String = PresenceConfig.defaultMutedAutoResponseMessage,
        sendTyping: Bool = true
    ) {
        self.status = status
        self.awayMessage = awayMessage
        self.busyMessage = busyMessage
        self.busyAutoDeclineTp = busyAutoDeclineTp
        self.busyAutoDeclineInventory = busyAutoDeclineInventory
        self.busyAutoDeclineFriend = busyAutoDeclineFriend
        self.busyAutoDeclineGroupInvite = busyAutoDeclineGroupInvite
        self.autoAwayTimeoutSeconds = max(0, autoAwayTimeoutSeconds)
        self.autoAwayOnBackground = autoAwayOnBackground
        self.onlineAutoResponseEnabled = onlineAutoResponseEnabled
        self.onlineAutoResponseMessage = onlineAutoResponseMessage
        self.nonFriendAutoResponseEnabled = nonFriendAutoResponseEnabled
        self.nonFriendAutoResponseMessage = nonFriendAutoResponseMessage
        self.mutedAutoResponseEnabled = mutedAutoResponseEnabled
        self.mutedAutoResponseMessage = mutedAutoResponseMessage
        self.sendTyping = sendTyping
    }

    // s1127: synthesized Codable does not use property defaults
    // for missing keys — a partial/old blob failed the whole
    // decode and silently reset presence to Online defaults.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.status = try container.decodeIfPresent(PresenceStatus.self, forKey: .status) ?? .online
        self.awayMessage = try container.decodeIfPresent(String.self, forKey: .awayMessage) ?? Self.defaultAwayMessage
        self.busyMessage = try container.decodeIfPresent(String.self, forKey: .busyMessage) ?? Self.defaultBusyMessage
        self.busyAutoDeclineTp = try container.decodeIfPresent(Bool.self, forKey: .busyAutoDeclineTp) ?? true
        self.busyAutoDeclineInventory = try container.decodeIfPresent(Bool.self, forKey: .busyAutoDeclineInventory) ?? true
        self.busyAutoDeclineFriend = try container.decodeIfPresent(Bool.self, forKey: .busyAutoDeclineFriend) ?? false
        self.busyAutoDeclineGroupInvite = try container.decodeIfPresent(Bool.self, forKey: .busyAutoDeclineGroupInvite) ?? false
        let decodedTimeout = try container.decodeIfPresent(Int.self, forKey: .autoAwayTimeoutSeconds)
            ?? Self.defaultAutoAwayTimeoutSeconds
        self.autoAwayTimeoutSeconds = max(0, decodedTimeout)
        self.autoAwayOnBackground = try container.decodeIfPresent(Bool.self, forKey: .autoAwayOnBackground) ?? false
        self.onlineAutoResponseEnabled = try container.decodeIfPresent(Bool.self, forKey: .onlineAutoResponseEnabled) ?? false
        self.onlineAutoResponseMessage = try container.decodeIfPresent(String.self, forKey: .onlineAutoResponseMessage)
            ?? Self.defaultOnlineAutoResponseMessage
        self.nonFriendAutoResponseEnabled = try container.decodeIfPresent(Bool.self, forKey: .nonFriendAutoResponseEnabled) ?? false
        self.nonFriendAutoResponseMessage = try container.decodeIfPresent(String.self, forKey: .nonFriendAutoResponseMessage)
            ?? Self.defaultNonFriendAutoResponseMessage
        self.mutedAutoResponseEnabled = try container.decodeIfPresent(Bool.self, forKey: .mutedAutoResponseEnabled) ?? false
        self.mutedAutoResponseMessage = try container.decodeIfPresent(String.self, forKey: .mutedAutoResponseMessage)
            ?? Self.defaultMutedAutoResponseMessage
        self.sendTyping = try container.decodeIfPresent(Bool.self, forKey: .sendTyping) ?? true
    }

    /// Active auto-reply text for the current status (including standalone Online mode).
    func activeAutoReplyText() -> String? {
        switch status {
        case .online:
            guard onlineAutoResponseEnabled else { return nil }
            let text = onlineAutoResponseMessage.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? Self.defaultOnlineAutoResponseMessage : text
        case .away:
            let text = awayMessage.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? Self.defaultAwayMessage : text
        case .busy:
            let text = busyMessage.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? Self.defaultBusyMessage : text
        }
    }
}

/// The presence-config store: one JSON blob in UserDefaults
/// (the MacroPreferences / LoginProfileStore pattern). No
/// credential ever lives here — status + messages only.
/// Fail-open: a corrupt blob loads as defaults.
enum PresenceStore {
    static let defaultsKey = "linkpoint.presenceConfig"

    static func load(from defaults: UserDefaults = .standard) -> PresenceConfig {
        guard
            let data = defaults.data(forKey: defaultsKey),
            let stored = try? JSONDecoder().decode(PresenceConfig.self, from: data)
        else {
            return PresenceConfig()
        }
        return stored
    }

    static func save(_ config: PresenceConfig, to defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(config) else { return }
        defaults.set(data, forKey: defaultsKey)
    }

    /// Per-account UserDefaults key for `L10n.Settings.sendTyping`
    /// (Firestorm `FSSendTypingState` parity).
    static func sendTypingDefaultsKey(accountKey: String) -> String {
        let normalized = accountKey.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return "linkpoint.sendTyping.\(normalized)"
    }

    /// Loads the per-account `sendTyping` preference (defaults to `true`,
    /// matching Firestorm's `FSSendTypingState` default).
    static func loadSendTyping(
        accountKey: String?,
        fallback: Bool = true,
        from defaults: UserDefaults = .standard
    ) -> Bool {
        guard let accountKey, !accountKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return fallback
        }
        let key = sendTypingDefaultsKey(accountKey: accountKey)
        guard defaults.object(forKey: key) != nil else {
            return fallback
        }
        return defaults.bool(forKey: key)
    }

    /// Persists the per-account `sendTyping` preference.
    static func saveSendTyping(
        _ enabled: Bool,
        accountKey: String?,
        to defaults: UserDefaults = .standard
    ) {
        guard let accountKey, !accountKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return
        }
        defaults.set(enabled, forKey: sendTypingDefaultsKey(accountKey: accountKey))
    }
}

/// Pure, testable IM auto-responder rate limiter (Android
/// `PresenceAutoReplyPolicy`, PresenceAndAo.kt:48-96): at most
/// one auto-response per unique sender within the cooldown
/// (default 10 minutes), suppressing replies to self, group
/// messages, system/object IMs, and non-standard agent IMs.
final class PresenceAutoReplyPolicy {
    static let defaultCooldownMs: Int64 = 10 * 60 * 1_000
    private static let maxTrackedSenders = 256

    let cooldownMs: Int64
    private var lastRepliedBySender: [UUID: Int64] = [:]

    init(cooldownMs: Int64 = PresenceAutoReplyPolicy.defaultCooldownMs) {
        self.cooldownMs = cooldownMs
    }

    func clearHistory() {
        lastRepliedBySender.removeAll()
    }

    /// The auto-response text to send for an incoming IM, or
    /// nil when no auto-reply should be sent. `selfId` nil means
    /// the agent id is unknown — the self-suppression arm is
    /// skipped then (the bridge always passes its `selfId`).
    func evaluateReply(
        config: PresenceConfig,
        senderId: UUID,
        selfId: UUID?,
        fromGroup: Bool,
        isStandardAgentIm: Bool,
        nowMs: Int64
    ) -> String? {
        guard let reply = config.activeAutoReplyText() else { return nil }
        guard isStandardAgentIm, !fromGroup else { return nil }
        if senderId == UUID(uuidString: "00000000-0000-0000-0000-000000000000") { return nil }
        if let selfId, senderId == selfId { return nil }
        if let prev = lastRepliedBySender[senderId],
           (nowMs - prev) >= 0, (nowMs - prev) < cooldownMs {
            return nil
        }
        lastRepliedBySender[senderId] = nowMs
        if lastRepliedBySender.count > Self.maxTrackedSenders {
            if let oldest = lastRepliedBySender.min(by: { $0.value < $1.value })?.key {
                lastRepliedBySender.removeValue(forKey: oldest)
            }
        }
        return reply
    }
}

/// Compact presence indicator pill (Android
/// `PresenceStatusChip`, PresenceAndLogsUi.kt:70-137): icon +
/// label, coloured per status (Android ONLINE → primary,
/// AWAY → tertiary, BUSY → error; iOS accent / orange / red),
/// 44pt floor, tap opens the settings sheet. The Logs half of
/// Android's ChatScreen header is NOT here — cycle 340's
/// "Chat logs" button is its iOS form.
struct PresenceStatusChip: View {
    @Environment(\.locale) private var locale
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointHighContrast) private var highContrast
    @Environment(\.linkpointColourblindPreset) private var colourblindPreset
    let onTap: () -> Void

    private var tint: Color {
        switch socialChatStore.presenceConfig.status {
        case .online: return .accentColor
        case .away: return theme.statusColor(.warning, colourblindPreset: colourblindPreset, highContrast: highContrast)
        case .busy: return theme.statusColor(.error, colourblindPreset: colourblindPreset, highContrast: highContrast)
        }
    }

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 6) {
                Image(systemName: socialChatStore.presenceConfig.status.systemImage)
                    .linkpointFont(.caption)
                Text(socialChatStore.presenceConfig.status.label)
                    .linkpointFont(.subheadline)
                    .fontWeight(.semibold)
                    .lineLimit(1)
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(tint.opacity(0.15), in: RoundedRectangle(cornerRadius: theme.layout.cornerMedium))
            .overlay {
                RoundedRectangle(cornerRadius: theme.layout.cornerMedium)
                    .stroke(tint.opacity(0.55), lineWidth: 1)
            }
            .foregroundStyle(tint)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("presence_status_chip")
        .accessibilityLabel(L10n.Shell.Ui.presenceStatusTapToChange.formatted(in: locale, ["v1": "\(socialChatStore.presenceConfig.status.label)"]))
    }
}

/// Inline Presence & Auto-Response settings sheet (Android
/// `PresenceSettingsDialog`, PresenceAndLogsUi.kt:139-246):
/// status picker (applies immediately, like Android's chip
/// tap), Away / Busy auto-reply drafts (Save persists them),
/// and the Busy auto-decline-teleports switch. Drafts are
/// seeded from the `config` passed at presentation; the live
/// status always comes from the bridge.
struct PresenceSettingsView: View {
    var embeddedInNavigationStack: Bool = false
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    @State private var awayDraft: String
    @State private var busyDraft: String
    @State private var onlineAutoResponseEnabled: Bool
    @State private var onlineAutoResponseDraft: String
    @State private var nonFriendAutoResponseEnabled: Bool
    @State private var nonFriendAutoResponseDraft: String
    @State private var mutedAutoResponseEnabled: Bool
    @State private var mutedAutoResponseDraft: String
    @State private var autoDeclineTp: Bool
    @State private var autoDeclineInventory: Bool
    @State private var autoDeclineFriend: Bool
    @State private var autoDeclineGroupInvite: Bool
    @State private var autoAwayTimeout: PresenceAutoAwayTimeoutPreset
    @State private var autoAwayOnBackground: Bool
    @State private var sendTyping: Bool
    @State private var playTypingAnimation: Bool
    @State private var sendLocalTyping: Bool
    @State private var sendImTyping: Bool
    @State private var orderingState = OfflinePresenceOrderingPolicy.State()
    @State private var widgetThrottler = PresenceWidgetPolicy.Throttler()

    init(
        config: PresenceConfig,
        chatTypingPreferences: ChatTypingPreferences = ChatTypingPreferences(),
        embeddedInNavigationStack: Bool = false
    ) {
        self.embeddedInNavigationStack = embeddedInNavigationStack
        _awayDraft = State(initialValue: config.awayMessage)
        _busyDraft = State(initialValue: config.busyMessage)
        _onlineAutoResponseEnabled = State(initialValue: config.onlineAutoResponseEnabled)
        _onlineAutoResponseDraft = State(initialValue: config.onlineAutoResponseMessage)
        _nonFriendAutoResponseEnabled = State(initialValue: config.nonFriendAutoResponseEnabled)
        _nonFriendAutoResponseDraft = State(initialValue: config.nonFriendAutoResponseMessage)
        _mutedAutoResponseEnabled = State(initialValue: config.mutedAutoResponseEnabled)
        _mutedAutoResponseDraft = State(initialValue: config.mutedAutoResponseMessage)
        _autoDeclineTp = State(initialValue: config.busyAutoDeclineTp)
        _autoDeclineInventory = State(initialValue: config.busyAutoDeclineInventory)
        _autoDeclineFriend = State(initialValue: config.busyAutoDeclineFriend)
        _autoDeclineGroupInvite = State(initialValue: config.busyAutoDeclineGroupInvite)
        _autoAwayTimeout = State(
            initialValue: PresenceAutoAwayTimeoutPreset.nearest(to: config.autoAwayTimeoutSeconds)
        )
        _autoAwayOnBackground = State(initialValue: config.autoAwayOnBackground)
        _sendTyping = State(initialValue: config.sendTyping)
        _playTypingAnimation = State(
            initialValue: chatTypingPreferences.playAnimation
        )
        _sendLocalTyping = State(
            initialValue: chatTypingPreferences.sendLocal
        )
        _sendImTyping = State(
            initialValue: chatTypingPreferences.sendIm
        )
    }

    private func autoAwayLabel(for preset: PresenceAutoAwayTimeoutPreset) -> L10nKey {
        switch preset {
        case .off: return L10n.Shell.Presence.autoAwayOff
        case .oneMinute: return L10n.Shell.Presence.autoAway1Min
        case .fiveMinutes: return L10n.Shell.Presence.autoAway5Min
        case .tenMinutes: return L10n.Shell.Presence.autoAway10Min
        case .fifteenMinutes: return L10n.Shell.Presence.autoAway15Min
        }
    }

    private func orderingStatus(for status: PresenceStatus) -> OfflinePresenceOrderingPolicy.Status {
        switch status {
        case .online: return .online
        case .away: return .away
        case .busy: return .busy
        }
    }

    private func presenceStatus(for status: OfflinePresenceOrderingPolicy.Status) -> PresenceStatus {
        switch status {
        case .online: return .online
        case .away: return .away
        case .busy: return .busy
        }
    }

    private func widgetStatus(for status: PresenceStatus) -> PresenceWidgetPolicy.PresenceStatus {
        switch status {
        case .online: return .online
        case .away: return .away
        case .busy: return .busy
        }
    }

    private func orderingConfig(from config: PresenceConfig) -> OfflinePresenceOrderingPolicy.Config {
        OfflinePresenceOrderingPolicy.Config(
            status: orderingStatus(for: config.status),
            awayMessage: config.awayMessage,
            busyMessage: config.busyMessage,
            busyAutoDeclineTp: config.busyAutoDeclineTp
        )
    }

    private func publishWidgetSnapshot(for status: PresenceStatus) {
        let snapshot = PresenceWidgetPolicy.Snapshot(
            connected: true,
            regionName: nil,
            onlineFriendsCount: 0,
            unreadImCount: 0,
            voiceActive: false,
            voiceMuted: false,
            presenceStatus: widgetStatus(for: status)
        )
        let nowMs = Int64(Date().timeIntervalSince1970 * 1_000)
        if let published = widgetThrottler.submit(snapshot, nowMs: nowMs) {
            _ = PresenceWidgetPolicy.widgetModel(published)
            #if canImport(WidgetKit)
                WidgetCenter.shared.reloadAllTimelines()
            #endif
        }
    }

    var body: some View {
        Group {
            formContent
                .linkpointSheetChrome(
                    title: L10n.Shell.Ui.presenceAutoResponse,
                    embeddedInNavigationStack: embeddedInNavigationStack,
                    showsDismissButton: false
                )
        }
        .accessibilityIdentifier("presence_settings_dialog")
    }

    private var typingLabels: ChatTypingToggleLabels {
        ChatTypingToggleLabels.localized(in: locale)
    }

    /// Android 546aec92 toggles (c891 labels, c892 policy,
    /// s1732 store): each flip persists through the store,
    /// which flushes IM_TYPING_STOP if sendIm goes off
    /// mid-typing. Local/animation producers still owed.
    private func applyChatTypingPreferences() {
        var preferences = socialChatStore.chatTypingPreferences
        preferences.playAnimation = playTypingAnimation
        preferences.sendLocal = sendLocalTyping
        preferences.sendIm = sendImTyping
        socialChatStore.setChatTypingPreferences(preferences)
    }

    private var formContent: some View {
        Form {
            if let reapplyLabel = OfflinePresenceOrderingPolicy.reapplyBannerLabel(orderingState) {
                Section {
                    Button(reapplyLabel) {
                        if let pending = orderingState.pendingReapply {
                            _ = OfflinePresenceOrderingPolicy.apply(pending, to: &orderingState)
                            let targetStatus = presenceStatus(for: pending.status)
                            socialChatStore.setPresenceStatus(targetStatus)
                            publishWidgetSnapshot(for: targetStatus)
                        }
                    }
                    .frame(minHeight: CGFloat(OfflinePresenceOrderingPolicy.reapplyBannerMinHeight))
                    .accessibilityIdentifier("presence_reapply_banner")
                }
            }
            Section(L10n.Shell.Presence.currentStatus.key) {
                HStack(spacing: 6) {
                    ForEach(PresenceStatus.allCases, id: \.self) { status in
                        statusButton(status)
                    }
                }
                .listRowBackground(Color.clear)
                Text(LocalizedStringKey("presence.away_busy_footer"))
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
            }
            Section(L10n.Shell.Presence.autoReplyMessages.key) {
                // Bevel per-field adoption
                // (c1253): the presence away
                // auto-reply well takes the
                // s2157
                // AccessibleLabeledTextField
                // opt-in (sunken, rimless,
                // bevelEnabled true, no
                // disabled gate on the
                // field itself), host on the
                // field control, caption
                // label outside the
                // overlay, per field not to
                // the form body. The s2063
                // gate keeps
                // non-skeuomorph packs
                // unchanged (host nil on
                // shipped packs, G-544-1);
                // the overlay is decorative
                // and hit-test-transparent,
                // label, binding, axis and
                // identifier untouched.
                AccessibleLabeledTextField(
                    L10n.Shell.Presence.awayAutoReply.key,
                    text: $awayDraft,
                    axis: .vertical,
                    accessibilityIdentifier: "presence_away_message_input",
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
                )
                .lineLimit(3)
                // Bevel per-field adoption
                // (c1254): the presence busy
                // auto-reply well takes the
                // s2157
                // AccessibleLabeledTextField
                // opt-in (sunken, rimless,
                // bevelEnabled true, no
                // disabled gate on the
                // field itself), host on the
                // field control, caption
                // label outside the
                // overlay, per field not to
                // the form body. The s2063
                // gate keeps
                // non-skeuomorph packs
                // unchanged (host nil on
                // shipped packs, G-544-1);
                // the overlay is decorative
                // and hit-test-transparent,
                // label, binding, axis and
                // identifier untouched.
                AccessibleLabeledTextField(
                    L10n.Shell.Presence.busyAutoReply.key,
                    text: $busyDraft,
                    axis: .vertical,
                    accessibilityIdentifier: "presence_busy_message_input",
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
                )
                .lineLimit(3)
                AccessibleSwitchRow(
                    title: L10n.Shell.Presence.onlineAutoResponseToggle.localized(in: locale),
                    isOn: $onlineAutoResponseEnabled,
                    summary: L10n.Shell.Presence.onlineAutoResponseSummary.localized(in: locale),
                    accessibilityIdentifier: "presence_online_autoresponse_switch"
                )
                if onlineAutoResponseEnabled {
                    AccessibleLabeledTextField(
                        L10n.Shell.Presence.onlineAutoResponseMessage.key,
                        text: $onlineAutoResponseDraft,
                        axis: .vertical,
                        accessibilityIdentifier: "presence_online_message_input",
                        bevelEnabled: true,
                        bevelIsRectangular: theme.layout.cornerSmall == 0,
                        bevelCornerSmallPt: theme.layout.cornerSmall
                    )
                    .lineLimit(3)
                }
                AccessibleSwitchRow(
                    title: L10n.Shell.Presence.nonFriendAutoResponseToggle.localized(in: locale),
                    isOn: $nonFriendAutoResponseEnabled,
                    summary: L10n.Shell.Presence.nonFriendAutoResponseSummary.localized(in: locale),
                    accessibilityIdentifier: "presence_non_friend_autoresponse_switch"
                )
                if nonFriendAutoResponseEnabled {
                    AccessibleLabeledTextField(
                        L10n.Shell.Presence.nonFriendAutoResponseMessage.key,
                        text: $nonFriendAutoResponseDraft,
                        axis: .vertical,
                        accessibilityIdentifier: "presence_non_friend_message_input",
                        bevelEnabled: true,
                        bevelIsRectangular: theme.layout.cornerSmall == 0,
                        bevelCornerSmallPt: theme.layout.cornerSmall
                    )
                    .lineLimit(3)
                }
                AccessibleSwitchRow(
                    title: L10n.Shell.Presence.mutedAutoResponseToggle.localized(in: locale),
                    isOn: $mutedAutoResponseEnabled,
                    summary: L10n.Shell.Presence.mutedAutoResponseSummary.localized(in: locale),
                    accessibilityIdentifier: "presence_muted_autoresponse_switch"
                )
                if mutedAutoResponseEnabled {
                    AccessibleLabeledTextField(
                        L10n.Shell.Presence.mutedAutoResponseMessage.key,
                        text: $mutedAutoResponseDraft,
                        axis: .vertical,
                        accessibilityIdentifier: "presence_muted_message_input",
                        bevelEnabled: true,
                        bevelIsRectangular: theme.layout.cornerSmall == 0,
                        bevelCornerSmallPt: theme.layout.cornerSmall
                    )
                    .lineLimit(3)
                }
            }
            Section(L10n.Shell.Presence.idleAutoAwaySection.key) {
                Picker(L10n.Shell.Presence.autoAwayTimeout.key, selection: $autoAwayTimeout) {
                    ForEach(PresenceAutoAwayTimeoutPreset.allCases) { preset in
                        Text(autoAwayLabel(for: preset).key).tag(preset)
                    }
                }
                .accessibilityIdentifier("presence_auto_away_timeout_picker")
                AccessibleSwitchRow(
                    title: L10n.Shell.Presence.autoAwayOnBackground.localized(in: locale),
                    isOn: $autoAwayOnBackground,
                    summary: L10n.Shell.Presence.autoAwayOnBackgroundSummary.localized(in: locale),
                    accessibilityIdentifier: "presence_auto_away_background_switch"
                )
                Text(L10n.Shell.Presence.autoAwayFooter.key)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
            }
            Section(L10n.Shell.Presence.busyAutoDeclineSection.key) {
                AccessibleSwitchRow(
                    title: L10n.Shell.Presence.autoDeclineTeleportsWhenBusy.localized(in: locale),
                    isOn: $autoDeclineTp,
                    summary: L10n.Shell.Presence.automaticallyRefusesIncomingTeleportOffers.localized(in: locale),
                    accessibilityIdentifier: "presence_busy_decline_tp_switch"
                )
                AccessibleSwitchRow(
                    title: L10n.Shell.Presence.autoDeclineInventoryWhenBusy.localized(in: locale),
                    isOn: $autoDeclineInventory,
                    summary: L10n.Shell.Presence.automaticallyRefusesIncomingInventoryOffers.localized(in: locale),
                    accessibilityIdentifier: "presence_busy_decline_inventory_switch"
                )
                AccessibleSwitchRow(
                    title: L10n.Shell.Presence.autoDeclineFriendsWhenBusy.localized(in: locale),
                    isOn: $autoDeclineFriend,
                    summary: L10n.Shell.Presence.automaticallyRefusesIncomingFriendRequests.localized(in: locale),
                    accessibilityIdentifier: "presence_busy_decline_friend_switch"
                )
                AccessibleSwitchRow(
                    title: L10n.Shell.Presence.autoDeclineGroupInvitesWhenBusy.localized(in: locale),
                    isOn: $autoDeclineGroupInvite,
                    summary: L10n.Shell.Presence.automaticallyRefusesIncomingGroupInvites.localized(in: locale),
                    accessibilityIdentifier: "presence_busy_decline_group_invite_switch"
                )
                AccessibleSwitchRow(
                    title: L10n.Settings.sendTyping.localized(in: locale),
                    isOn: $sendTyping,
                    accessibilityIdentifier: "presence_send_typing_switch"
                )
                AccessibleSwitchRow(
                    title: typingLabels.playAnimationTitle,
                    isOn: $playTypingAnimation,
                    summary: typingLabels.playAnimationSummary(
                        on: playTypingAnimation
                    ),
                    accessibilityIdentifier: "presence_chat_play_typing_animation_switch"
                )
                AccessibleSwitchRow(
                    title: typingLabels.sendLocalTitle,
                    isOn: $sendLocalTyping,
                    summary: typingLabels.sendLocalSummary(
                        on: sendLocalTyping
                    ),
                    accessibilityIdentifier: "presence_chat_send_local_typing_switch"
                )
                AccessibleSwitchRow(
                    title: typingLabels.sendImTitle,
                    isOn: $sendImTyping,
                    summary: typingLabels.sendImSummary(
                        on: sendImTyping
                    ),
                    accessibilityIdentifier: "presence_chat_send_im_typing_switch"
                )
            }
        }
        .onChange(of: sendTyping) { _, enabled in
            socialChatStore.setSendTypingEnabled(enabled)
        }
        .onChange(of: playTypingAnimation) { _, _ in
            applyChatTypingPreferences()
        }
        .onChange(of: sendLocalTyping) { _, _ in
            applyChatTypingPreferences()
        }
        .onChange(of: sendImTyping) { _, _ in
            applyChatTypingPreferences()
        }
        .linkpointFormSurface()
        .navigationTitle(L10n.Shell.Ui.presenceAutoResponse.key)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !embeddedInNavigationStack {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.Common.close.key) { dismiss() }
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(L10n.Common.save.key) {
                    socialChatStore.updatePresenceSettings(
                        awayMessage: awayDraft,
                        busyMessage: busyDraft,
                        busyAutoDeclineTp: autoDeclineTp,
                        busyAutoDeclineInventory: autoDeclineInventory,
                        busyAutoDeclineFriend: autoDeclineFriend,
                        busyAutoDeclineGroupInvite: autoDeclineGroupInvite,
                        autoAwayTimeoutSeconds: autoAwayTimeout.rawValue,
                        autoAwayOnBackground: autoAwayOnBackground,
                        onlineAutoResponseEnabled: onlineAutoResponseEnabled,
                        onlineAutoResponseMessage: onlineAutoResponseDraft,
                        nonFriendAutoResponseEnabled: nonFriendAutoResponseEnabled,
                        nonFriendAutoResponseMessage: nonFriendAutoResponseDraft,
                        mutedAutoResponseEnabled: mutedAutoResponseEnabled,
                        mutedAutoResponseMessage: mutedAutoResponseDraft,
                        sendTyping: sendTyping
                    )
                    _ = OfflinePresenceOrderingPolicy.apply(
                        orderingConfig(from: socialChatStore.presenceConfig),
                        to: &orderingState
                    )
                    publishWidgetSnapshot(for: socialChatStore.presenceConfig.status)
                    dismiss()
                }
                .accessibilityIdentifier("presence_settings_save")
            }
        }
        .onAppear {
            OfflinePresenceOrderingPolicy.connect(&orderingState)
            _ = OfflinePresenceOrderingPolicy.apply(
                orderingConfig(from: socialChatStore.presenceConfig),
                to: &orderingState
            )
        }
    }

    private func statusButton(_ status: PresenceStatus) -> some View {
        let active = socialChatStore.presenceConfig.status == status
        return Button {
            socialChatStore.setPresenceStatus(status)
            var updated = socialChatStore.presenceConfig
            updated.status = status
            _ = OfflinePresenceOrderingPolicy.apply(orderingConfig(from: updated), to: &orderingState)
            publishWidgetSnapshot(for: status)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: status.systemImage)
                Text(status.shortLabel)
            }
            .linkpointFont(.subheadline)
            .fontWeight(active ? .semibold : .regular)
            .padding(.horizontal, 10)
            .frame(minHeight: 44)
            .background(
                active ? theme.scheme.primaryContainer.color : theme.scheme.surface.color,
                in: RoundedRectangle(cornerRadius: theme.layout.cornerMedium)
            )
            .foregroundStyle(active ? theme.scheme.onPrimaryContainer.color : theme.scheme.onSurface.color)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("presence_select_\(status.rawValue.lowercased())")
    }
}

/// The presence half of Android's `AltAccountSwitcherDialog`
/// (PresenceAndLogsUi.kt:572-683): a quick status picker + an
/// "Auto-Reply" button opening the full settings sheet. This
/// section is patched into `SavedAccountsSheet` (cycle 341)
/// above its saved-accounts list — the accounts half is NOT
/// duplicated here. The sheet-presentation state lives in the
/// sheet; this section only fires `onOpenSettings`.
struct AltSwitcherPresenceSection: View {
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(\.linkpointTheme) private var theme
    let onOpenSettings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L10n.Shell.Presence.presenceStatus.key)
                    .linkpointFont(.headline)
                    .linkpointHeading(.h2)
                Spacer()
                Button(action: onOpenSettings) {
                    HStack(spacing: 4) {
                        Image(systemName: "square.and.pencil")
                        Text(L10n.Shell.Design.autoReply.key)
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .linkpointTouchTarget()
                .accessibilityIdentifier("alt_dialog_edit_autoreply")
            }
            HStack(spacing: 6) {
                ForEach(PresenceStatus.allCases, id: \.self) { status in
                    let active = socialChatStore.presenceConfig.status == status
                    Button {
                        socialChatStore.setPresenceStatus(status)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: status.systemImage)
                            Text(status.shortLabel)
                        }
                        .linkpointFont(.subheadline)
                        .fontWeight(active ? .semibold : .regular)
                        .padding(.horizontal, 10)
                        .frame(minHeight: 44)
                        .background(
                            active ? theme.scheme.primaryContainer.color : theme.scheme.surface.color,
                            in: RoundedRectangle(cornerRadius: theme.layout.cornerMedium)
                        )
                        .foregroundStyle(active ? theme.scheme.onPrimaryContainer.color : theme.scheme.onSurface.color)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("alt_dialog_presence_\(status.rawValue.lowercased())")
                }
            }
        }
    }
}
