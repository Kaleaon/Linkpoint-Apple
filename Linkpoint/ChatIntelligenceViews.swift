// Linkpoint for Apple — SwiftUI components for the two-tier on-device chat
// catch-up digest card, smart-reply chip strip, per-thread opt-out menu, and
// NotificationsSettingsView intelligence controls.

import SwiftUI

/// Collapsible, optionally dismissible catch-up digest card shown above an IM,
/// group chat, or retained post-disconnect transcript.
struct ChatCatchUpDigestCard: View {
    let state: ChatDigestUiState
    var isRetainedThread: Bool = false
    let onToggleExpanded: () -> Void
    var onDismiss: (() -> Void)?
    var onOpenSlurl: ((String) -> Void)?
    var accessibilityPrefix: String = "chat_digest_card"

    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @State private var showMentions = false
    @State private var showSlurls = false

    private var messageCount: Int {
        switch state {
        case .loading(let unreadCount):
            return unreadCount
        case .ready(_, let unreadCount, _):
            return unreadCount
        }
    }

    private var headerText: String {
        let key = isRetainedThread
            ? L10n.Shell.ChatAi.digestRetainedHeader
            : L10n.Shell.ChatAi.digestHeader
        return key.formatted(in: locale, ["count": "\(messageCount)"])
    }

    private var tierSubtitle: String {
        switch state {
        case .loading:
            return L10n.Shell.ChatAi.digestLoading.localized(in: locale)
        case .ready(let digest, _, _):
            switch digest.tier {
            case .appleIntelligence:
                return L10n.Shell.ChatAi.tierAppleIntelligence.localized(in: locale)
            case .extractiveFallback:
                return L10n.Shell.ChatAi.tierExtractive.localized(in: locale)
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            headerRow
            if case .ready(let digest, _, let expanded) = state, expanded {
                bulletsSection(digest)
                if !digest.mentions.isEmpty || !digest.slurls.isEmpty {
                    badgesSection(digest)
                }
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(theme.scheme.surfaceContainer.color)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(theme.scheme.outlineVariant.color, lineWidth: 1)
        )
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .accessibilityIdentifier(accessibilityPrefix)
    }

    private var headerRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "sparkles")
                .linkpointFont(.subheadline)
                .foregroundStyle(theme.scheme.primary.color)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: headerText)
                    .linkpointFont(.subheadline)
                    .fontWeight(.semibold)
                    .lineLimit(1)
                Text(verbatim: tierSubtitle)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .accessibilityIdentifier("\(accessibilityPrefix)_tier")
            }

            Spacer(minLength: 4)

            if case .ready(_, _, let expanded) = state {
                Button(action: onToggleExpanded) {
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .linkpointFont(.subheadline)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.linkpointFocusableCircle)
                .accessibilityLabel(
                    expanded
                        ? L10n.Shell.ChatAi.digestCollapseA11y.key
                        : L10n.Shell.ChatAi.digestExpandA11y.key
                )
                .accessibilityIdentifier("\(accessibilityPrefix)_toggle")
            }

            if let onDismiss {
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .linkpointFont(.subheadline)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.linkpointFocusableCircle)
                .accessibilityLabel(L10n.Shell.ChatAi.digestDismissA11y.key)
                .accessibilityIdentifier("\(accessibilityPrefix)_dismiss")
            }
        }
    }

    private func bulletsSection(_ digest: ChatDigestResult) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(digest.bullets.enumerated()), id: \.offset) { index, bullet in
                Text(verbatim: "• \(bullet)")
                    .linkpointFont(.callout)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("\(accessibilityPrefix)_bullet_\(index)")
            }
        }
        .accessibilityIdentifier("\(accessibilityPrefix)_body")
    }

    private func badgesSection(_ digest: ChatDigestResult) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if !digest.mentions.isEmpty {
                    Button {
                        showMentions.toggle()
                    } label: {
                        Text(
                            verbatim: L10n.Shell.ChatAi.digestMentionsBadge.formatted(
                                in: locale,
                                ["count": "\(digest.mentions.count)"]
                            )
                        )
                        .linkpointFont(.caption)
                        .padding(.horizontal, 10)
                        .frame(minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityIdentifier("\(accessibilityPrefix)_mentions_chip")
                }

                if !digest.slurls.isEmpty {
                    Button {
                        showSlurls.toggle()
                    } label: {
                        Text(
                            verbatim: L10n.Shell.ChatAi.digestSlurlsBadge.formatted(
                                in: locale,
                                ["count": "\(digest.slurls.count)"]
                            )
                        )
                        .linkpointFont(.caption)
                        .padding(.horizontal, 10)
                        .frame(minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityIdentifier("\(accessibilityPrefix)_slurls_chip")
                }
            }

            if showMentions && !digest.mentions.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.Shell.ChatAi.digestMentionsTitle.key)
                        .linkpointFont(.caption)
                        .fontWeight(.semibold)
                        .foregroundStyle(.secondary)
                    ForEach(Array(digest.mentions.enumerated()), id: \.offset) { index, mention in
                        Text(verbatim: mention)
                            .linkpointFont(.caption)
                            .foregroundStyle(.primary)
                            .accessibilityIdentifier("\(accessibilityPrefix)_mention_\(index)")
                    }
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(theme.scheme.secondaryContainer.color.opacity(0.35))
                )
            }

            if showSlurls && !digest.slurls.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.Shell.ChatAi.digestSlurlsTitle.key)
                        .linkpointFont(.caption)
                        .fontWeight(.semibold)
                        .foregroundStyle(.secondary)
                    ForEach(Array(digest.slurls.enumerated()), id: \.offset) { index, slurl in
                        if let onOpenSlurl {
                            Button {
                                onOpenSlurl(slurl)
                            } label: {
                                HStack(spacing: 6) {
                                    Text(verbatim: slurl)
                                        .linkpointFont(.caption)
                                        .underline()
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                    Spacer(minLength: 4)
                                    Image(systemName: "arrow.up.forward.square")
                                        .linkpointFont(.caption)
                                        .accessibilityHidden(true)
                                }
                                .frame(minHeight: 44)
                            }
                            .buttonStyle(.linkpointFocusable)
                            .foregroundStyle(theme.scheme.primary.color)
                            .accessibilityLabel(L10n.Shell.ChatAi.digestOpenSlurlA11y.key)
                            .accessibilityIdentifier("\(accessibilityPrefix)_slurl_\(index)")
                        } else {
                            Text(verbatim: slurl)
                                .linkpointFont(.caption)
                                .foregroundStyle(.primary)
                                .lineLimit(2)
                                .accessibilityIdentifier("\(accessibilityPrefix)_slurl_\(index)")
                        }
                    }
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(theme.scheme.tertiaryContainer.color.opacity(0.35))
                )
            }
        }
    }
}

/// Horizontal strip of up to 3 contextual smart-reply chips shown above
/// `ChatMessageComposerView`. Each chip meets the 44 pt minimum touch target.
struct SmartReplyChipStrip: View {
    let suggestions: [String]
    let onSelect: (String) -> Void

    @Environment(\.locale) private var locale

    var body: some View {
        if !suggestions.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(
                        Array(suggestions.prefix(ChatIntelligenceDefaults.defaultMaxSuggestions).enumerated()),
                        id: \.offset
                    ) { index, reply in
                        Button {
                            onSelect(reply)
                        } label: {
                            Text(verbatim: reply)
                                .linkpointFont(.callout)
                                .lineLimit(1)
                                .padding(.horizontal, 12)
                                .frame(minHeight: 44)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.regular)
                        .accessibilityLabel(
                            L10n.Shell.ChatAi.smartReplySendA11y.formatted(
                                in: locale,
                                ["reply": reply]
                            )
                        )
                        .accessibilityIdentifier("chat_smart_reply_chip_\(index)")
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
            }
            .accessibilityLabel(L10n.Shell.ChatAi.smartReplyStripA11y.key)
            .accessibilityIdentifier("chat_smart_reply_strip")
        }
    }
}

/// Per-thread opt-out menu item for IM and group chat headers.
struct ChatIntelligenceThreadOptOutButton: View {
    let threadKey: String

    @Environment(ChatIntelligenceController.self) private var chatIntelligence

    private var isOptedOut: Bool {
        chatIntelligence.isThreadOptedOut(threadKey)
    }

    var body: some View {
        Button {
            chatIntelligence.setThreadOptOut(threadKey: threadKey, optedOut: !isOptedOut)
        } label: {
            Label(
                isOptedOut
                    ? L10n.Shell.ChatAi.threadOptOutEnable.key
                    : L10n.Shell.ChatAi.threadOptOutDisable.key,
                systemImage: isOptedOut ? "sparkles" : "eye.slash"
            )
        }
        .accessibilityIdentifier("chat_ai_thread_opt_out_button")
    }
}

/// On-Device Chat Intelligence settings section embedded in `NotificationsSettingsView`.
struct ChatIntelligenceSettingsSection: View {
    @Environment(\.locale) private var locale
    @Environment(ChatIntelligenceController.self) private var chatIntelligence
    @State private var cacheClearedNotice = false

    private var capabilityText: String {
        switch chatIntelligence.capabilityStatus {
        case .available:
            return L10n.Shell.ChatAi.capabilityAvailable.localized(in: locale)
        case .modelNotReady:
            return L10n.Shell.ChatAi.capabilityModelNotReady.localized(in: locale)
        case .unavailable:
            return L10n.Shell.ChatAi.capabilityUnavailable.localized(in: locale)
        case .disabledBySetting:
            return L10n.Shell.ChatAi.capabilityDisabled.localized(in: locale)
        }
    }

    var body: some View {
        Section {
            AccessibleSwitchRow(
                title: L10n.Shell.ChatAi.settingsDigestsTitle.localized(in: locale),
                isOn: Binding(
                    get: { chatIntelligence.preferences.digestsEnabled },
                    set: { chatIntelligence.setDigestsEnabled($0) }
                ),
                summary: (chatIntelligence.preferences.digestsEnabled
                    ? L10n.Shell.ChatAi.settingsDigestsSummaryOn
                    : L10n.Shell.ChatAi.settingsDigestsSummaryOff).localized(in: locale),
                accessibilityIdentifier: "settings_chat_ai_digests_toggle"
            )

            AccessibleSwitchRow(
                title: L10n.Shell.ChatAi.settingsSmartRepliesTitle.localized(in: locale),
                isOn: Binding(
                    get: { chatIntelligence.preferences.smartRepliesEnabled },
                    set: { chatIntelligence.setSmartRepliesEnabled($0) }
                ),
                summary: (chatIntelligence.preferences.smartRepliesEnabled
                    ? L10n.Shell.ChatAi.settingsSmartRepliesSummaryOn
                    : L10n.Shell.ChatAi.settingsSmartRepliesSummaryOff).localized(in: locale),
                accessibilityIdentifier: "settings_chat_ai_smart_replies_toggle"
            )

            AccessibleSwitchRow(
                title: L10n.Shell.ChatAi.settingsTier1Title.localized(in: locale),
                isOn: Binding(
                    get: { chatIntelligence.preferences.tier1EnhancementEnabled },
                    set: { chatIntelligence.setTier1EnhancementEnabled($0) }
                ),
                summary: (chatIntelligence.preferences.tier1EnhancementEnabled
                    ? L10n.Shell.ChatAi.settingsTier1SummaryOn
                    : L10n.Shell.ChatAi.settingsTier1SummaryOff).localized(in: locale),
                accessibilityIdentifier: "settings_chat_ai_tier1_toggle"
            )

            AccessibleLabeledSlider(
                label: L10n.Shell.ChatAi.settingsThresholdTitle.localized(in: locale),
                value: Binding(
                    get: { Double(chatIntelligence.preferences.unreadThreshold) },
                    set: { chatIntelligence.setUnreadThreshold(Int($0.rounded())) }
                ),
                range: Double(UnreadSliceCapture.minUnreadThreshold) ... Double(UnreadSliceCapture.maxUnreadThreshold),
                step: 1,
                summary: L10n.Shell.ChatAi.settingsThresholdSummary.localized(in: locale),
                accessibilityIdentifier: "settings_chat_ai_threshold_slider",
                formatValue: { value in
                    L10n.Shell.ChatAi.settingsThresholdValue.formatted(
                        in: locale,
                        ["count": "\(Int(value.rounded()))"]
                    )
                }
            )

            HStack {
                Text(L10n.Shell.ChatAi.settingsCapabilityTitle.key)
                    .linkpointFont(.body)
                Spacer()
                Text(verbatim: capabilityText)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
            }
            .frame(minHeight: BackgroundSessionPolicy.minTouchTargetPt)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("settings_chat_ai_capability_status")

            Button {
                chatIntelligence.clearCache()
                cacheClearedNotice = true
            } label: {
                HStack {
                    Text(L10n.Shell.ChatAi.settingsClearCache.key)
                        .linkpointFont(.body)
                    Spacer()
                    if cacheClearedNotice {
                        Text(L10n.Shell.ChatAi.settingsClearCacheDone.key)
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(minHeight: BackgroundSessionPolicy.minTouchTargetPt)
            }
            .accessibilityIdentifier("settings_chat_ai_clear_cache_button")

            if !chatIntelligence.preferences.optedOutThreadKeys.isEmpty {
                Button {
                    chatIntelligence.clearAllOptedOutThreads()
                } label: {
                    Text(
                        verbatim: L10n.Shell.ChatAi.settingsResetOptOuts.formatted(
                            in: locale,
                            ["count": "\(chatIntelligence.preferences.optedOutThreadKeys.count)"]
                        )
                    )
                    .linkpointFont(.body)
                    .frame(maxWidth: .infinity, minHeight: BackgroundSessionPolicy.minTouchTargetPt, alignment: .leading)
                }
                .accessibilityIdentifier("settings_chat_ai_reset_opt_outs_button")
            }
        } header: {
            Text(L10n.Shell.ChatAi.settingsSectionTitle.key)
        } footer: {
            Text(L10n.Shell.ChatAi.settingsSectionFooter.key)
        }
        .onAppear {
            cacheClearedNotice = false
            chatIntelligence.refreshCapabilityStatus()
        }
    }
}
