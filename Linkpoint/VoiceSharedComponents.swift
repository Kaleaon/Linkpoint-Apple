// Linkpoint for iOS — shared accessible voice processing and moderation views.
//
// Consumed by `SoundSettingsView`, `VoiceMixerView`, and `VoiceModerationView`
// so every voice screen exposes consistent VoiceOver section headings,
// accessible labeled sliders, 44pt personal mute targets, and a visible
// 44x44pt moderation menu alongside the long-press context menu.
//
// Moderation guardrails preserved:
// - D-VMM-3: moderation controls are hidden (not disabled) when `!voiceStore.isVoiceModerator`.
// - D-VMM-4: all four moderator verbs are always offered without toggle state.
// - D-VMM-5: personal mute buttons remain separate from moderator actions.

import SwiftUI

/// Shared "Voice processing" settings section reading `VoiceStore` from the
/// environment. Supports optional footer copy and an optional trailing slot
/// for screen-specific actions (such as `VoiceMixerView`'s link to
/// `SoundSettingsView`).
struct VoiceProcessingSectionView<TrailingContent: View>: View {
    @Environment(\.locale) private var locale
    @Environment(VoiceStore.self) private var voiceStore
    let footerText: String?
    private let trailingContent: TrailingContent

    init(
        footerText: String? = nil,
        @ViewBuilder trailingContent: () -> TrailingContent
    ) {
        self.footerText = footerText
        self.trailingContent = trailingContent()
    }

    var body: some View {
        Section {
            // Mirror cycle 90 (PR #12): native-Toggle accessible switch rows
            // (44pt floor, combined label + value) and labeled slider with
            // named noise-suppression levels.
            AccessibleSwitchRow(title: L10n.Shell.Ui.echoCancellation.localized(in: locale), isOn: Binding(
                get: { voiceStore.voiceProcessingSettings.echoCancellation },
                set: { voiceStore.setEchoCancellation($0) }
            ))
            AccessibleSwitchRow(title: L10n.Shell.Ui.automaticGainControl.localized(in: locale), isOn: Binding(
                get: { voiceStore.voiceProcessingSettings.automaticGainControl },
                set: { voiceStore.setAutomaticGainControl($0) }
            ))
            AccessibleLabeledSlider(
                label: L10n.Shell.Ui.noiseSuppression.localized(in: locale),
                value: Binding<Float>(
                    get: { Float(voiceStore.voiceProcessingSettings.noiseSuppressionLevel) },
                    set: { voiceStore.setNoiseSuppressionLevel(Int($0.rounded())) }
                ),
                range: Float(VoiceProcessingSettingsValue.nsNone) ... Float(VoiceProcessingSettingsValue.nsVeryHigh),
                unit: .integer,
                step: 1,
                formattedValueOverride: voiceStore.voiceProcessingSettings.noiseSuppressionName
            )
            trailingContent
            if let footerText {
                Text(footerText)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text(LocalizedStringKey("shell.voice.voice_processing"))
                .accessibilityAddTraits(.isHeader)
        }
    }
}

extension VoiceProcessingSectionView where TrailingContent == EmptyView {
    init(footerText: String? = nil) {
        self.init(footerText: footerText) {
            EmptyView()
        }
    }
}

/// Shared moderator menu items for a voice participant (D-VMM-4: all four
/// moderator verbs are always offered without toggle state; the trust-rank
/// header is display-only).
struct VoiceModerationMenuItems: View {
    @Environment(VoiceStore.self) private var voiceStore
    let row: VoiceParticipantRow

    /// The row's trust rank for the menu header — display-only.
    private var rankLabel: String {
        voiceStore.trustRankLabel(for: row.id)
    }

    var body: some View {
        Text("\(row.displayName) — \(rankLabel)")
        Button(L10n.Shell.Voice.muteVoice.key) {
            voiceStore.moderateMute(agentId: row.id, displayName: row.displayName)
        }
        Button(L10n.Shell.Voice.unmuteVoice.key) {
            voiceStore.moderateUnmute(agentId: row.id, displayName: row.displayName)
        }
        Divider()
        Button(L10n.Shell.Voice.muteAllVoices.key) {
            voiceStore.moderateMuteAll()
        }
        Button(L10n.Shell.Voice.unmuteAllVoices.key) {
            voiceStore.moderateUnmuteAll()
        }
    }
}

/// Visible 44x44pt moderation `Menu` button gated on `voiceStore.isVoiceModerator`
/// (D-VMM-3: present ONLY when the local user is a moderator right now, never
/// disabled or greyed out when absent).
struct VoiceModerationMenuButton: View {
    @Environment(\.locale) private var locale
    @Environment(VoiceStore.self) private var voiceStore
    let row: VoiceParticipantRow

    var body: some View {
        if voiceStore.isVoiceModerator {
            Menu {
                VoiceModerationMenuItems(row: row)
            } label: {
                Image(systemName: "ellipsis.circle")
                    .frame(
                        minWidth: AccessibleControlsDefaults.minControlRowHeight,
                        minHeight: AccessibleControlsDefaults.minControlRowHeight
                    )
            }
            .accessibilityLabel(L10n.Shell.Voice.moderationOptions.key)
            .accessibilityHint(L10n.Shell.Ui.opensModeratorVoiceControlsForAnd.formatted(in: locale, ["v1": "\(row.displayName)"]))
        }
    }
}

/// Shared voice participant row supporting both the compact moderation layout
/// (`VoiceModerationView`, `showMixerControls == false`) and the per-speaker
/// mixer layout (`VoiceMixerView`, `showMixerControls == true`).
struct VoiceParticipantRowView: View {
    @Environment(\.locale) private var locale
    @Environment(VoiceStore.self) private var voiceStore
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointColourblindPreset) private var colourblindPreset
    @Environment(\.linkpointHighContrast) private var highContrast
    let row: VoiceParticipantRow
    var showMixerControls: Bool = false

    private var effectiveHighContrast: Bool {
        highContrast || theme.highContrast
    }

    private var speakingCueColor: Color {
        AccessibilityCueColors.resolvedColor(
            for: .speaking,
            preset: colourblindPreset,
            fallback: theme.extra.ok,
            against: theme.scheme.surface,
            highContrast: effectiveHighContrast
        )
    }

    private var voiceLevelCueColor: Color {
        AccessibilityCueColors.resolvedColor(
            for: .voiceLevel,
            preset: colourblindPreset,
            fallback: theme.extra.ok,
            against: theme.scheme.surface,
            highContrast: effectiveHighContrast
        )
    }

    private var gainBinding: Binding<Float> {
        Binding(
            get: { voiceStore.peerGain(for: row.id) },
            set: { voiceStore.setPeerGain(agentId: row.id, gain: $0) }
        )
    }

    @ViewBuilder
    private var personalMuteButtons: some View {
        // Personal mute (D-VMM-5): separate row buttons, never inside
        // "Moderation options". Plain buttons without toggle state (D-VMM-4).
        Button(L10n.Shell.Voice.muteForMeOnly.key) {
            voiceStore.setPeerMuted(agentId: row.id, muted: true)
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
        Button(L10n.Shell.Voice.unmuteForMe.key) {
            voiceStore.setPeerMuted(agentId: row.id, muted: false)
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
    }

    var body: some View {
        AccessibleActionRow {
            if showMixerControls {
                mixerRowContent
            } else {
                compactRowContent
            }
        }
        // Moderation context menu (long-press on iOS): present ONLY when the
        // local user is currently a moderator (D-VMM-3).
        .contextMenu {
            if voiceStore.isVoiceModerator {
                Menu(L10n.Shell.Voice.moderationOptions.key) {
                    VoiceModerationMenuItems(row: row)
                }
            }
        }
    }

    private var compactRowContent: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(row.displayName)
                    .linkpointFont(.body)
                HStack(spacing: 8) {
                    if let speaking = row.speakingText {
                        Text(speaking)
                            .linkpointFont(.caption)
                            .foregroundStyle(speakingCueColor)
                    }
                    Text(AppLocalization.string("voice.level_percent", locale: locale, placeholders: ["percent": "\(row.levelPercent)"]))
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                    if let muted = row.mutedTag {
                        Text(muted)
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Spacer()
            personalMuteButtons
            VoiceModerationMenuButton(row: row)
        }
    }

    private var mixerRowContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Image(systemName: row.speaking ? "waveform" : "person.fill")
                            .foregroundStyle(row.speaking ? speakingCueColor : theme.scheme.onSurfaceVariant.color)
                        Text(row.displayName)
                            .linkpointFont(.body, weight: .medium)
                    }
                    HStack(spacing: 8) {
                        if let speaking = row.speakingText {
                            Text(speaking)
                                .linkpointFont(.caption)
                                .foregroundStyle(speakingCueColor)
                        }
                        Text(AppLocalization.string("voice.level_percent", locale: locale, placeholders: ["percent": "\(row.levelPercent)"]))
                            .linkpointFont(.caption)
                            .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                        if let muted = row.mutedTag {
                            Text(muted)
                                .linkpointFont(.caption)
                                .foregroundStyle(theme.extra.warn.color)
                        }
                    }
                }
                Spacer()
            }

            // Speaking level meter
            AccessibleDeterminateProgressView(
                label: "Speaking level for \(row.displayName)",
                value: Double(min(max(row.level, 0), 1)),
                total: 1.0,
                valueText: "\(row.levelPercent)%",
                announce: false
            )
            .tint(row.speaking ? voiceLevelCueColor : theme.scheme.onSurfaceVariant.color)

            // Per-speaker volume slider (server-side gain map, 0%–200%)
            AccessibleLabeledSlider(
                label: L10n.Shell.Ui.volume.localized(in: locale),
                value: gainBinding,
                range: VoiceSpeakerGain.minGain ... VoiceSpeakerGain.maxGain,
                step: 0.05,
                accessibilityLabelOverride: "Volume for \(row.displayName)",
                formatValue: { "\(VoiceSpeakerGain.percent(for: $0))%" }
            )

            // Personal mute buttons (44pt min height) + visible moderator menu
            HStack(spacing: 8) {
                personalMuteButtons
                Spacer(minLength: 0)
                VoiceModerationMenuButton(row: row)
            }
        }
        .padding(.vertical, 4)
    }
}
