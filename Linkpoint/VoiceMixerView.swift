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
            .navigationTitle("Voice Mixer")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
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
            Section("Incoming call") {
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
                            Label("Accept", systemImage: "phone.fill")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.green)
                        .accessibilityIdentifier("voice_mixer_accept_call_button")

                        Button(role: .destructive) {
                            voiceStore.rejectIncomingVoiceCall(callId: incoming.callId)
                        } label: {
                            Label("Reject", systemImage: "phone.down.fill")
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
                    Button("Dismiss") {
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
        Section("Voice channel") {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Label(
                        voiceStore.voiceConnected ? voiceStore.voiceChannelLabel : "Not connected",
                        systemImage: voiceStore.voiceConnected ? "waveform.circle.fill" : "waveform.circle"
                    )
                    .linkpointFont(.headline)
                    Spacer()
                    if voiceStore.voiceListenOnly {
                        Text(LocalizedStringKey("voice.mixer.listen_only"))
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
                            voiceStore.voiceConnecting ? "Cancel join" : "Leave voice",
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
                        Label("Join spatial voice", systemImage: "mic.fill")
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
                        voiceStore.microphoneMuted ? "Microphone muted" : "Microphone live",
                        systemImage: voiceStore.microphoneMuted ? "mic.slash.fill" : "mic.fill"
                    )
                    Spacer()
                    Text(voiceStore.microphoneMuted ? "Unmute" : "Mute")
                        .linkpointFont(.subheadline, weight: .semibold)
                }
                .frame(minHeight: 44)
            }
            .tint(voiceStore.microphoneMuted ? theme.scheme.onSurfaceVariant.color : liveMicrophoneColor)
            .disabled(voiceStore.voiceListenOnly && voiceStore.voiceMicrophonePermissionDenied)
            .accessibilityIdentifier("voice_mixer_mute_button")

            // Shared hold-to-talk control
            VoicePushToTalkControl(fullWidth: true)

            if voiceStore.voiceMicrophonePermissionDenied {
                HStack {
                    AccessibleStatusBanner(
                        AppLocalization.string("voice.mixer.mic_denied_note", locale: locale),
                        role: .warning,
                        font: .footnote
                    )
                    Spacer()
                    Button("Settings") {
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
            Section("1-on-1 calls") {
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
                            Label("Call", systemImage: "phone.fill")
                                .frame(minWidth: 44, minHeight: 44)
                        }
                        .buttonStyle(.bordered)
                        .disabled(voiceStore.voiceConnecting || !voiceStore.voiceAvailability.permitsJoin)
                        .accessibilityIdentifier("voice_mixer_call_resident_\(resident.id.uuidString)")
                        .accessibilityLabel("Call \(resident.name)")
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var groupVoiceSection: some View {
        // Group voice join (multi-agent channels)
        if !socialChatStore.groupMemberships.isEmpty {
            Section("Group voice") {
                ForEach(socialChatStore.groupMemberships) { group in
                    HStack {
                        Text(group.name)
                            .linkpointFont(.body)
                        Spacer()
                        Button("Join") {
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
        Section("Nearby speakers") {
            if voiceStore.voiceParticipants.isEmpty {
                Text(
                    voiceStore.voiceConnected
                        ? "No other speakers in voice range right now."
                        : "Join spatial or group voice to see active speakers and adjust volumes."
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
            Section("Moderation") {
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
                Label("All sound & audio settings", systemImage: "speaker.wave.2.fill")
            }
            .accessibilityIdentifier("voice_mixer_open_sound_settings")
        }
    }
}
