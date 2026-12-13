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
import UIKit

struct VoiceMixerView: View {
    @Environment(VoiceStore.self) private var voiceStore
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(\.dismiss) private var dismiss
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
    private var selfModeratorSection: some View {
                // Self-moderator-mute banner (VoiceEvent.SelfModeratorMuted):
                // carries NO moderator name (O-B8.12-7) and never re-enables mic.
                if let notice = voiceStore.selfModeratorMutedNotice {
                    Section {
                        HStack(alignment: .top) {
                            Text(notice)
                                .linkpointFont(.callout)
                            Spacer()
                            Button("Dismiss") {
                                voiceStore.dismissSelfModeratorMuteNotice()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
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
                                Text("Listen-only")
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
                            Text(status)
                                .linkpointFont(.footnote)
                                .foregroundStyle(.secondary)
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
                    .tint(voiceStore.microphoneMuted ? .secondary : .green)
                    .disabled(voiceStore.voiceListenOnly && voiceStore.voiceMicrophonePermissionDenied)
                    .accessibilityIdentifier("voice_mixer_mute_button")

                    // Shared hold-to-talk control
                    VoicePushToTalkControl(fullWidth: true)

                    if voiceStore.voiceMicrophonePermissionDenied {
                        HStack {
                            Text("Microphone access is off in iOS Settings. Voice runs in listen-only mode.")
                                .linkpointFont(.footnote)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("Settings") {
                                if let url = URL(string: UIApplication.openSettingsURLString) {
                                    UIApplication.shared.open(url)
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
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
                                .disabled(voiceStore.voiceConnecting || !voiceStore.voiceAvailability.permitsJoin)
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
                        Text(moderationStatus)
                            .linkpointFont(.callout)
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
