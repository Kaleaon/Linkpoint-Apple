// Linkpoint for iOS — Sound, voice & media settings view (`MoreScreen.sound`).
//
// Exposes master audio toggles/volumes, spatial ears-at-camera toggle,
// per-account voice processing controls (persisted via
// `VoiceProcessingSettingsStore` and triggering mid-session audio track swap),
// and direct entry to `VoiceMixerView`.

import SwiftUI

struct SoundSettingsView: View {
    var embeddedInNavigationStack: Bool = false
    @Environment(VoiceStore.self) private var voiceStore
    @Environment(\.dismiss) private var dismiss
    @State private var showingVoiceMixer = false

    var body: some View {
        if embeddedInNavigationStack {
            settingsList
        } else {
            NavigationStack {
                settingsList
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { dismiss() }
                        }
                    }
            }
        }
    }

    private var settingsList: some View {
        List {
            // Direct entry to VoiceMixerView
            Section("Voice") {
                Button {
                    showingVoiceMixer = true
                } label: {
                    HStack {
                        Label("Open Voice Mixer", systemImage: "waveform")
                        Spacer()
                        Text(voiceStore.voiceConnected ? voiceStore.voiceChannelLabel : "Disconnected")
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityIdentifier("sound_settings_open_voice_mixer")

                HStack {
                    Text("Microphone")
                    Spacer()
                    Text(voiceStore.microphoneMuted ? "Muted" : "Live")
                        .linkpointFont(.footnote)
                        .foregroundStyle(voiceStore.microphoneMuted ? Color.secondary : Color.green)
                }
            }

            // Master audio toggles and volume sliders
            Section("Master audio") {
                AccessibleSwitchRow(title: "Mute all audio", isOn: Binding(
                    get: { voiceStore.soundAudioSettings.mainMuted },
                    set: { voiceStore.setMainMuted($0) }
                ))

                AccessibleLabeledSlider(
                    label: "Master volume",
                    value: Binding(
                        get: { voiceStore.soundAudioSettings.mainVolume },
                        set: { voiceStore.setMainVolume($0) }
                    ),
                    range: 0.0 ... 1.0,
                    step: 0.05,
                    unit: .percent,
                    enabled: !voiceStore.soundAudioSettings.mainMuted
                )

                AccessibleLabeledSlider(
                    label: "Voice volume",
                    value: Binding(
                        get: { voiceStore.soundAudioSettings.voiceVolume },
                        set: { voiceStore.setVoiceVolume($0) }
                    ),
                    range: 0.0 ... 1.0,
                    step: 0.05,
                    unit: .percent,
                    enabled: !voiceStore.soundAudioSettings.mainMuted
                )

                AccessibleSwitchRow(
                    title: "Parcel music stream",
                    isOn: Binding(
                        get: { voiceStore.soundAudioSettings.parcelStreamEnabled },
                        set: { voiceStore.setParcelStreamEnabled($0) }
                    )
                )
                .accessibilityIdentifier("sound_settings_parcel_stream_toggle")

                AccessibleLabeledSlider(
                    label: "Parcel music volume",
                    value: Binding(
                        get: { voiceStore.soundAudioSettings.parcelStreamVolume },
                        set: { voiceStore.setParcelStreamVolume($0) }
                    ),
                    range: 0.0 ... 1.0,
                    step: 0.05,
                    unit: .percent,
                    enabled: !voiceStore.soundAudioSettings.mainMuted
                        && voiceStore.soundAudioSettings.parcelStreamEnabled
                )
                .accessibilityIdentifier("sound_settings_parcel_stream_volume")

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Parcel music status")
                        Spacer()
                        Text(voiceStore.parcelStreamSnapshot.statusLabel)
                            .linkpointFont(.caption, weight: .semibold)
                            .foregroundStyle(
                                voiceStore.parcelStreamSnapshot.errorMessage != nil
                                    ? Color.red
                                    : (voiceStore.parcelStreamSnapshot.state == .playing ? Color.green : Color.secondary)
                            )
                    }
                    if let errorMessage = voiceStore.parcelStreamSnapshot.errorMessage {
                        Text(errorMessage)
                            .linkpointFont(.footnote)
                            .foregroundStyle(Color.red)
                    } else if let url = voiceStore.parcelStreamSnapshot.rawURL,
                              !url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text(url)
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("sound_settings_parcel_stream_status")

                AccessibleSwitchRow(title: "Spatial ears at camera", isOn: Binding(
                    get: { voiceStore.soundAudioSettings.earsAtCamera },
                    set: { voiceStore.setEarsAtCamera($0) }
                ))
            }

            // Voice processing settings (persisted per account + mid-session track swap)
            VoiceProcessingSectionView(
                footerText: "Settings are saved per account and applied immediately during active WebRTC voice calls."
            )
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .navigationTitle(MoreScreen.sound.label)
        .sheet(isPresented: $showingVoiceMixer) {
            VoiceMixerView()
                .linkpointScreenSurface()
        }
    }
}
