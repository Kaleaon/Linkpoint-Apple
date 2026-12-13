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
// - The simulator-side presence (AgentControl.AWAY + the
//   built-in Away/Busy animations) and the IM auto-reply
//   dispatch have no base surface on iOS yet (no presence
//   verb exists in linkpoint-base at f251ca87; U-67 in flight)
//   — the config is held + persisted in the shell, the policy
//   is a pure model with tests, and the send-on-receipt wiring
//   is a documented pending item, never faked as live.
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
    /// (`ANIM_AGENT_AWAY`) — carried for the future base
    /// surface that mirrors status to the simulator; unused
    /// by the shell today.
    static let awayAnimId = UUID(uuidString: "fd037134-85d4-f241-72c6-4f42164fedee")!

    /// Standard Second Life built-in Busy animation UUID
    /// (`ANIM_AGENT_BUSY`) — same, for the future base surface.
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

extension PresenceConfig {
    // s1127: synthesized Codable does not use property defaults
    // for missing keys — a partial/old blob failed the whole
    // decode and silently reset presence to Online defaults.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        status = try c.decodeIfPresent(PresenceStatus.self, forKey: .status) ?? .online
        awayMessage = try c.decodeIfPresent(String.self, forKey: .awayMessage)
            ?? Self.defaultAwayMessage
        busyMessage = try c.decodeIfPresent(String.self, forKey: .busyMessage)
            ?? Self.defaultBusyMessage
        busyAutoDeclineTp = try c.decodeIfPresent(Bool.self, forKey: .busyAutoDeclineTp) ?? true
    }
}

/// Editable presence configuration, persisted locally
/// (Android `PresenceConfig`, PresenceAndAo.kt:28-46).
struct PresenceConfig: Codable, Equatable {
    var status: PresenceStatus = .online
    var awayMessage: String = PresenceConfig.defaultAwayMessage
    var busyMessage: String = PresenceConfig.defaultBusyMessage
    var busyAutoDeclineTp: Bool = true

    private enum CodingKeys: String, CodingKey {
        case status, awayMessage, busyMessage, busyAutoDeclineTp
    }

    static let defaultAwayMessage =
        "I am currently away from my device and will reply when I return."
    static let defaultBusyMessage =
        "I am in Busy mode right now and cannot respond to messages."

    init(
        status: PresenceStatus = .online,
        awayMessage: String = PresenceConfig.defaultAwayMessage,
        busyMessage: String = PresenceConfig.defaultBusyMessage,
        busyAutoDeclineTp: Bool = true
    ) {
        self.status = status
        self.awayMessage = awayMessage
        self.busyMessage = busyMessage
        self.busyAutoDeclineTp = busyAutoDeclineTp
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.status = try container.decodeIfPresent(PresenceStatus.self, forKey: .status) ?? .online
        self.awayMessage = try container.decodeIfPresent(String.self, forKey: .awayMessage) ?? Self.defaultAwayMessage
        self.busyMessage = try container.decodeIfPresent(String.self, forKey: .busyMessage) ?? Self.defaultBusyMessage
        self.busyAutoDeclineTp = try container.decodeIfPresent(Bool.self, forKey: .busyAutoDeclineTp) ?? true
    }

    /// Android `activeAutoReplyText()`: nil when Online, else
    /// the message with a blank falling back to the default.
    func activeAutoReplyText() -> String? {
        switch status {
        case .online: return nil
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

#if canImport(UIKit)
    /// Compact presence indicator pill (Android
    /// `PresenceStatusChip`, PresenceAndLogsUi.kt:70-137): icon +
    /// label, coloured per status (Android ONLINE → primary,
    /// AWAY → tertiary, BUSY → error; iOS accent / orange / red),
    /// 44pt floor, tap opens the settings sheet. The Logs half of
    /// Android's ChatScreen header is NOT here — cycle 340's
    /// "Chat logs" button is its iOS form.
    struct PresenceStatusChip: View {
        @Environment(SocialChatStore.self) private var socialChatStore
        let onTap: () -> Void

        private var tint: Color {
            switch socialChatStore.presenceConfig.status {
            case .online: return .accentColor
            case .away: return .orange
            case .busy: return .red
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
                .background(tint.opacity(0.15), in: RoundedRectangle(cornerRadius: 10))
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(tint.opacity(0.55), lineWidth: 1)
                )
                .foregroundStyle(tint)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("presence_status_chip")
            .accessibilityLabel("Presence status \(socialChatStore.presenceConfig.status.label). Tap to change.")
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
        @Environment(SocialChatStore.self) private var socialChatStore
        @Environment(\.linkpointTheme) private var theme
        @Environment(\.dismiss) private var dismiss
        @Environment(\.locale) private var locale

        @State private var awayDraft: String
        @State private var busyDraft: String
        @State private var autoDeclineTp: Bool

        init(config: PresenceConfig) {
            _awayDraft = State(initialValue: config.awayMessage)
            _busyDraft = State(initialValue: config.busyMessage)
            _autoDeclineTp = State(initialValue: config.busyAutoDeclineTp)
        }

        var body: some View {
            NavigationStack {
                Form {
                    Section(L10n.Shell.Presence.currentStatus.key) {
                        HStack(spacing: 6) {
                            ForEach(PresenceStatus.allCases, id: \.self) { status in
                                statusButton(status)
                            }
                        }
                        .listRowBackground(Color.clear)
                        Text("Away and Busy send throttled IM auto-replies (at most once every 10 minutes per resident) and auto-decline teleports when enabled. Simulator Away/Busy animations await linkpoint-base presence verbs.")
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Section(L10n.Shell.Presence.autoReplyMessages.key) {
                        TextField(L10n.Shell.Presence.awayAutoReply.key, text: $awayDraft, axis: .vertical)
                            .lineLimit(3)
                            .accessibilityIdentifier("presence_away_message_input")
                            .accessibilityLabel(L10n.Shell.Presence.awayAutoReply.key)
                        TextField(L10n.Shell.Presence.busyAutoReply.key, text: $busyDraft, axis: .vertical)
                            .lineLimit(3)
                            .accessibilityIdentifier("presence_busy_message_input")
                            .accessibilityLabel(L10n.Shell.Presence.busyAutoReply.key)
                    }
                    Section {
                        AccessibleSwitchRow(
                            title: L10n.Shell.Presence.autoDeclineTeleportsWhenBusy.localized(in: locale),
                            isOn: $autoDeclineTp,
                            summary: L10n.Shell.Presence.automaticallyRefusesIncomingTeleportOffers.localized(in: locale),
                            accessibilityIdentifier: "presence_busy_decline_tp_switch"
                        )
                    }
                }
                .navigationTitle("Presence & Auto-Response")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(L10n.Common.close.key) { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L10n.Common.save.key) {
                            socialChatStore.updatePresenceSettings(
                                awayMessage: awayDraft,
                                busyMessage: busyDraft,
                                busyAutoDeclineTp: autoDeclineTp
                            )
                            dismiss()
                        }
                        .accessibilityIdentifier("presence_settings_save")
                    }
                }
            }
            .accessibilityIdentifier("presence_settings_dialog")
        }

        private func statusButton(_ status: PresenceStatus) -> some View {
            let active = socialChatStore.presenceConfig.status == status
            return Button {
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
                    in: RoundedRectangle(cornerRadius: 10)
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
                                in: RoundedRectangle(cornerRadius: 10)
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
#endif
