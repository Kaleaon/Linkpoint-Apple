// Linkpoint for iOS — unified WebRTC voice mixer & moderation view.
//
// Opened from `ConnectedView`, `DockedSessionHost` ("voice"),
// `WorldEssentialsCockpit` ("Voice"), and `SoundSettingsView`.
//
// Guardrails honoured:
// - Single-source reactive mute: observes `bridge.microphoneMuted` directly
//   with no per-view copy (`VoiceParityPolicy`).
// - Moderation separation (D-VMM-3 / D-VMM-4 / D-VMM-5): personal mute
//   ("Mute for me only" / "Unmute for me") and per-speaker volume sliders
//   stay on the participant row; moderator actions live ONLY inside the
//   "Moderation options" menu (visible 44x44pt button + context menu),
//   shown ONLY when `voiceStore.isVoiceModerator`.
// - Listen-only recovery: clearly surfaces listen-only mode when iOS
//   microphone permission is denied, with a direct link to iOS Settings.

import SwiftUI

struct VoiceMixerView: View {
    @Environment(VoiceStore.self) private var voiceStore
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @State private var showingSoundSettings = false

    var body: some View {
        NavigationStack {
            List {
                selfModeratorSection
                voiceChannelSection
                groupVoiceSection
                nearbySpeakersSection
                moderationSection
                voiceProcessingSection
            }
            .linkpointFormSurface()
            .linkpointFont(.body)
            .navigationTitle(AppLocalization.string(.voiceMixerTitle, locale: locale))
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(AppLocalization.string(.commonDone, locale: locale)) { dismiss() }
                }
            }
            .sheet(isPresented: $showingSoundSettings) {
                SoundSettingsView()
                    .linkpointScreenSurface()
            }
            .onAppear {
                // D-VMM-6: refresh moderation eligibility fresh every time the
                // mixer opens (availability and participants stream reactively).
                voiceStore.refreshModerationContext()
            }
        }
    }

    @ViewBuilder
    private var selfModeratorSection: some View {
        // Self-moderator-mute banner (VoiceEvent.SelfModeratorMuted):
        // carries NO moderator name (O-B8.12-7) and never re-enables mic.
        if let notice = voiceStore.selfModeratorMutedNotice {
            Section {
                HStack(alignment: .top) {
                    AccessibleStatusBanner(notice, role: .warning, font: .callout)
                    Spacer()
                    Button(AppLocalization.string(.commonDismiss, locale: locale)) {
                        voiceStore.dismissSelfModeratorMuteNotice()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .linkpointTouchTarget()
                }
            }
        }
    }

    @ViewBuilder
    private var voiceChannelSection: some View {
        // Voice channel connection & reactive mute controls.
        Section(AppLocalization.string(.voiceSectionChannel, locale: locale)) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Label(
                        voiceStore.voiceConnected
                            ? voiceStore.voiceChannelLabel
                            : AppLocalization.string(.voiceStatusNotConnected, locale: locale),
                        systemImage: voiceStore.voiceConnected ? "waveform.circle.fill" : "waveform.circle"
                    )
                    .linkpointFont(.headline)
                    Spacer()
                    if voiceStore.voiceListenOnly {
                        Text(AppLocalization.string(.voiceBadgeListenOnly, locale: locale))
                            .linkpointFont(.caption, weight: .semibold)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.orange.opacity(0.18))
                            .clipShape(Capsule())
                    }
                }

                Text(voiceStore.voiceAvailability.statusText)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)

                if let status = voiceStore.voiceStatusMessage {
                    AccessibleStatusBanner(status, role: .status, font: .footnote)
                }
            }

            // Join / Leave controls
            HStack(spacing: 10) {
                if voiceStore.voiceConnected || voiceStore.voiceConnecting {
                    Button(role: .destructive) {
                        voiceStore.leaveVoice(userInitiated: true)
                    } label: {
                        Label(
                            AppLocalization.string(
                                voiceStore.voiceConnecting ? .voiceActionCancelJoin : .voiceActionLeave,
                                locale: locale
                            ),
                            systemImage: "phone.down.fill"
                        )
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("voice_mixer_leave_button")
                } else {
                    Button {
                        voiceStore.joinSpatialVoice()
                    } label: {
                        Label(AppLocalization.string(.voiceActionJoinSpatial, locale: locale), systemImage: "mic.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .frame(minHeight: 44)
                    .disabled(!voiceStore.voiceAvailability.permitsJoin)
                    .accessibilityIdentifier("voice_mixer_join_spatial_button")
                }
            }

            // Single-source reactive mute button observing voiceStore.microphoneMuted
            Button {
                voiceStore.toggleMicrophoneMute()
            } label: {
                HStack {
                    Label(
                        AppLocalization.string(
                            voiceStore.microphoneMuted ? .voiceMicMuted : .voiceMicLive,
                            locale: locale
                        ),
                        systemImage: voiceStore.microphoneMuted ? "mic.slash.fill" : "mic.fill"
                    )
                    Spacer()
                    Text(
                        AppLocalization.string(
                            voiceStore.microphoneMuted ? .voiceActionUnmute : .voiceActionMute,
                            locale: locale
                        )
                    )
                    .linkpointFont(.subheadline, weight: .semibold)
                }
                .frame(minHeight: 44)
            }
            .tint(voiceStore.microphoneMuted ? .secondary : .green)
            .disabled(voiceStore.voiceListenOnly && voiceStore.voiceMicrophonePermissionDenied)
            .accessibilityIdentifier("voice_mixer_mute_button")

            // Shared hold-to-talk control
            VoicePushToTalkControl(fullWidth: true)

            if voiceStore.voiceMicrophonePermissionDenied {
                HStack {
                    AccessibleStatusBanner(
                        AppLocalization.string(.voicePermissionDeniedNotice, locale: locale),
                        role: .warning,
                        font: .footnote
                    )
                    Spacer()
                    Button(AppLocalization.string(.screenSettings, locale: locale)) {
                        PlatformBridge.openAppSettings()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .linkpointTouchTarget()
                }
            }
        }
    }

    @ViewBuilder
    private var groupVoiceSection: some View {
        // Group voice join (multi-agent channels)
        if !socialChatStore.groupMemberships.isEmpty {
            Section(AppLocalization.string(.voiceSectionGroup, locale: locale)) {
                ForEach(socialChatStore.groupMemberships) { group in
                    HStack {
                        Text(group.name)
                            .linkpointFont(.body)
                        Spacer()
                        Button(AppLocalization.string(.shellGroupsJoin, locale: locale)) {
                            voiceStore.joinGroupVoice(groupId: group.id.uuidString, groupName: group.name)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .linkpointTouchTarget()
                        .disabled(voiceStore.voiceConnecting || !voiceStore.voiceAvailability.permitsJoin)
                        .linkpointEntityActionLabel(action: "Join", entity: group.name, fallbackEntity: "group")
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var nearbySpeakersSection: some View {
        // Nearby speakers with speaking meters, per-speaker gain sliders,
        // personal mute buttons, and separated moderator context menu.
        Section(AppLocalization.string(.voiceSectionNearbySpeakers, locale: locale)) {
            if voiceStore.voiceParticipants.isEmpty {
                Text(
                    AppLocalization.string(
                        voiceStore.voiceConnected ? .voiceEmptyNoSpeakers : .voiceEmptyJoinPrompt,
                        locale: locale
                    )
                )
                .linkpointFont(.footnote)
                .foregroundStyle(.secondary)
            } else {
                ForEach(voiceStore.voiceParticipants) { row in
                    VoiceParticipantRowView(row: row, showMixerControls: true)
                }
            }
        }
    }

    @ViewBuilder
    private var moderationSection: some View {
        // Embedded moderation status line (D-VMM-7)
        if let moderationStatus = voiceStore.voiceModerationStatus {
            Section(AppLocalization.string(.voiceSectionModeration, locale: locale)) {
                AccessibleStatusBanner(moderationStatus, role: .status, font: .callout)
            }
        }
    }

    @ViewBuilder
    private var voiceProcessingSection: some View {
        // Quick voice-processing settings + SoundSettingsView entry
        VoiceProcessingSectionView {
            Button {
                showingSoundSettings = true
            } label: {
                Label(
                    AppLocalization.string(.voiceActionAllSoundSettings, locale: locale),
                    systemImage: "speaker.wave.2.fill"
                )
            }
            .accessibilityIdentifier("voice_mixer_open_sound_settings")
        }
    }
}
