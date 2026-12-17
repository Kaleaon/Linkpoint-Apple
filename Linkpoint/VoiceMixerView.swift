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
    @Environment(\.locale) private var locale
    @Environment(VoiceStore.self) private var voiceStore
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.linkpointSheetPresentationContext) private var sheetPresentationContext
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointColourblindPreset) private var colourblindPreset
    @Environment(\.linkpointHighContrast) private var highContrast
    @State private var showingSoundSettings = false

    private var liveMicrophoneColor: Color {
        AccessibilityCueColors.resolvedColor(
            for: .speaking,
            preset: colourblindPreset,
            fallback: theme.extra.ok,
            against: theme.scheme.surface,
            highContrast: highContrast || theme.highContrast
        )
    }

    /// The mute toggle is disabled only in listen-only mode
    /// without microphone permission; the active container
    /// dims its outline in the same state.
    private var microphoneToggleEnabled: Bool {
        !(voiceStore.voiceListenOnly && voiceStore.voiceMicrophonePermissionDenied)
    }

    var body: some View {
        NavigationStack {
            List {
                incomingCallSection
                selfModeratorSection
                voiceChannelSection
                residentCallSection
                groupVoiceSection
                nearbySpeakersSection
                moderationSection
                voiceProcessingSection
            }
            .linkpointFormSurface()
            .linkpointFont(.body)
            .navigationTitle(AppLocalization.string(.voiceMixerTitle, locale: locale))
            .toolbar {
                if SheetChromeModifier.shouldShowDismissButton(
                    override: nil,
                    environment: sheetPresentationContext
                ) {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(AppLocalization.string(.commonDone, locale: locale)) { dismiss() }
                    }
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
    private var incomingCallSection: some View {
        if let incoming = voiceStore.ringingIncomingCall {
            Section(AppLocalization.string(.voiceSectionIncomingCall, locale: locale)) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Image(systemName: "phone.arrow.down.left.fill")
                            .foregroundStyle(.green)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(incoming.label)
                                .linkpointFont(.headline)
                            Text(incoming.isGroupCall ? "Incoming group voice call" : "Incoming 1-on-1 voice call")
                                .linkpointFont(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }

                    HStack(spacing: 12) {
                        Button {
                            voiceStore.acceptIncomingVoiceCall(callId: incoming.callId)
                        } label: {
                            Label(AppLocalization.string(.voiceActionAccept, locale: locale), systemImage: "phone.fill")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.green)
                        .accessibilityIdentifier("voice_mixer_accept_call_button")

                        Button(role: .destructive) {
                            voiceStore.rejectIncomingVoiceCall(callId: incoming.callId)
                        } label: {
                            Label(
                                AppLocalization.string(.voiceActionReject, locale: locale),
                                systemImage: "phone.down.fill"
                            )
                            .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("voice_mixer_reject_call_button")
                    }
                }
                .padding(.vertical, 4)
                .accessibilityIdentifier("voice_mixer_ringing_card")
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
                .themedIconButtonActiveContainer(
                    .make(
                        checked: !voiceStore.microphoneMuted,
                        enabled: microphoneToggleEnabled
                    ),
                    tint: liveMicrophoneColor
                )
            }
            .tint(voiceStore.microphoneMuted ? theme.scheme.onSurfaceVariant.color : liveMicrophoneColor)
            .disabled(!microphoneToggleEnabled)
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

    private var callableResidents: [(id: UUID, name: String, subtitle: String)] {
        var seen = Set<UUID>()
        var result: [(id: UUID, name: String, subtitle: String)] = []
        for friend in socialChatStore.friendsList where friend.online && seen.insert(friend.id).inserted {
            result.append((id: friend.id, name: friend.name, subtitle: "Online friend"))
        }
        for resident in socialChatStore.nearbyResidents where seen.insert(resident.id).inserted {
            let distance = resident.distanceMetres.map { "\(Int($0.rounded())) m away" } ?? "Nearby"
            result.append((id: resident.id, name: resident.name, subtitle: distance))
        }
        return result
    }

    @ViewBuilder
    private var residentCallSection: some View {
        let residents = callableResidents
        if !residents.isEmpty {
            Section(AppLocalization.string(.voiceSectionOneOnOneCalls, locale: locale)) {
                ForEach(residents, id: \.id) { resident in
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(resident.name)
                                .linkpointFont(.body)
                                .lineLimit(1)
                            Text(resident.subtitle)
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button {
                            voiceStore.callResident(agentId: resident.id, residentName: resident.name)
                        } label: {
                            Label(AppLocalization.string(.voiceActionCall, locale: locale), systemImage: "phone.fill")
                                .frame(minWidth: 44, minHeight: 44)
                        }
                        .buttonStyle(.bordered)
                        .disabled(voiceStore.voiceConnecting || !voiceStore.voiceAvailability.permitsJoin)
                        .accessibilityIdentifier("voice_mixer_call_resident_\(resident.id.uuidString)")
                        .accessibilityLabel(
                            AppLocalization.string(
                                .friendsActionCallA11y,
                                locale: locale,
                                placeholders: ["name": resident.name]
                            )
                        )
                    }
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
