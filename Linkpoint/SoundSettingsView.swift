// Linkpoint for iOS — Sound, voice & media settings view (`MoreScreen.sound`).
//
// Exposes master audio toggles/volumes, spatial ears-at-camera toggle,
// per-account voice processing controls (persisted via
// `VoiceProcessingSettingsStore` and triggering mid-session audio track swap),
// and direct entry to `VoiceMixerView`.

import SwiftUI

struct SoundSettingsView: View {
    var embeddedInNavigationStack: Bool = false
    @Environment(SessionBridge.self) private var bridge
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
                            Text(bridge.voiceConnected ? bridge.voiceChannelLabel : "Disconnected")
                                .linkpointFont(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityIdentifier("sound_settings_open_voice_mixer")

                    HStack {
                        Text("Microphone")
                        Spacer()
                        Text(bridge.microphoneMuted ? "Muted" : "Live")
                            .linkpointFont(.footnote)
                            .foregroundStyle(bridge.microphoneMuted ? .secondary : .green)
                    }
                }

                // Master audio toggles and volume sliders
                Section("Master audio") {
                    AccessibleSwitchRow(title: "Mute all audio", isOn: Binding(
                        get: { bridge.soundAudioSettings.masterMuted },
                        set: { bridge.setMasterMuted($0) }
                    ))

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Master volume")
                            Spacer()
                            Text("\(Int((bridge.soundAudioSettings.masterVolume * 100).rounded()))%")
                                .linkpointFont(.caption, monospacedDigit: true)
                                .foregroundStyle(.secondary)
                        }
                        Slider(
                            value: Binding(
                                get: { bridge.soundAudioSettings.masterVolume },
                                set: { bridge.setMasterVolume($0) }
                            ),
                            in: 0.0...1.0,
                            step: 0.05
                        )
                        .disabled(bridge.soundAudioSettings.masterMuted)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Voice volume")
                            Spacer()
                            Text("\(Int((bridge.soundAudioSettings.voiceVolume * 100).rounded()))%")
                                .linkpointFont(.caption, monospacedDigit: true)
                                .foregroundStyle(.secondary)
                        }
                        Slider(
                            value: Binding(
                                get: { bridge.soundAudioSettings.voiceVolume },
                                set: { bridge.setVoiceVolume($0) }
                            ),
                            in: 0.0...1.0,
                            step: 0.05
                        )
                        .disabled(bridge.soundAudioSettings.masterMuted)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Parcel media stream")
                            Spacer()
                            Text("\(Int((bridge.soundAudioSettings.parcelStreamVolume * 100).rounded()))%")
                                .linkpointFont(.caption, monospacedDigit: true)
                                .foregroundStyle(.secondary)
                        }
                        Slider(
                            value: Binding(
                                get: { bridge.soundAudioSettings.parcelStreamVolume },
                                set: { bridge.setParcelStreamVolume($0) }
                            ),
                            in: 0.0...1.0,
                            step: 0.05
                        )
                        .disabled(bridge.soundAudioSettings.masterMuted)
                    }

                    AccessibleSwitchRow(title: "Spatial ears at camera", isOn: Binding(
                        get: { bridge.soundAudioSettings.earsAtCamera },
                        set: { bridge.setEarsAtCamera($0) }
                    ))
                }

                // Voice processing settings (persisted per account + mid-session track swap)
                Section("Voice processing") {
                    AccessibleSwitchRow(title: "Echo cancellation", isOn: Binding(
                        get: { bridge.voiceProcessingSettings.echoCancellation },
                        set: { bridge.setEchoCancellation($0) }
                    ))
                    AccessibleSwitchRow(title: "Automatic gain control", isOn: Binding(
                        get: { bridge.voiceProcessingSettings.automaticGainControl },
                        set: { bridge.setAutomaticGainControl($0) }
                    ))
                    Stepper(
                        "Noise suppression: \(bridge.voiceProcessingSettings.noiseSuppressionName)",
                        value: Binding(
                            get: { bridge.voiceProcessingSettings.noiseSuppressionLevel },
                            set: { bridge.setNoiseSuppressionLevel($0) }
                        ),
                        in: VoiceProcessingSettingsValue.nsNone...VoiceProcessingSettingsValue.nsVeryHigh
                    )
                    Text("Settings are saved per account and applied immediately during active WebRTC voice calls.")
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .linkpointFormSurface()
            .linkpointFont(.body)
            .navigationTitle(MoreScreen.sound.label)
            .sheet(isPresented: $showingVoiceMixer) {
                VoiceMixerView()
                    .environment(bridge)
                    .linkpointScreenSurface()
            }
    }
}
