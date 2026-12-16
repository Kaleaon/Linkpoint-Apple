// Linkpoint for iOS — Sound, voice & media settings view (`MoreScreen.sound`).
//
// Exposes master audio toggles/volumes, spatial ears-at-camera toggle,
// per-account voice processing controls (persisted via
// `VoiceProcessingSettingsStore` and triggering mid-session audio track swap),
// and direct entry to `VoiceMixerView`.

import SwiftUI
#if canImport(UIKit)
    import UIKit
#endif

struct SoundSettingsView: View {
    var embeddedInNavigationStack: Bool = false
    @Environment(VoiceStore.self) private var voiceStore
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @State private var showingVoiceMixer = false

    var body: some View {
        if embeddedInNavigationStack {
            settingsList
        } else {
            NavigationStack {
                settingsList
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(L10n.Shell.Common.done.key) { dismiss() }
                        }
                    }
            }
        }
    }

    private var settingsList: some View {
        List {
            // Direct entry to VoiceMixerView
            Section(L10n.Shell.Sound.voiceSection.key) {
                Button {
                    showingVoiceMixer = true
                } label: {
                    HStack {
                        Label(L10n.Shell.Sound.openVoiceMixer.key, systemImage: "waveform")
                        Spacer()
                        Text(
                            voiceStore.voiceConnected
                                ? voiceStore.voiceChannelLabel
                                : L10n.Shell.Sound.disconnected.localized(in: locale)
                        )
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                    }
                }
                .accessibilityIdentifier("sound_settings_open_voice_mixer")

                HStack {
                    Text(L10n.Shell.Sound.microphone.key)
                    Spacer()
                    Text(
                        voiceStore.microphoneMuted
                            ? L10n.Shell.Sound.muted.key
                            : L10n.Shell.Sound.live.key
                    )
                    .linkpointFont(.footnote)
                    .foregroundStyle(voiceStore.microphoneMuted ? Color.secondary : Color.green)
                }
            }

            // Master audio toggles and volume sliders
            Section(L10n.Shell.Sound.masterAudio.key) {
                AccessibleSwitchRow(
                    title: L10n.Shell.Sound.muteAllAudio.localized(in: locale),
                    isOn: Binding(
                        get: { voiceStore.soundAudioSettings.mainMuted },
                        set: { muted in
                            voiceStore.setMainMuted(muted)
                            UiInteractionCuePlayer.shared
                                .playMasterMute(
                                    nextMuted: muted,
                                    settings: voiceStore.soundAudioSettings
                                )
                        }
                    )
                )

                AccessibleLabeledSlider(
                    label: L10n.Shell.Sound.masterVolume.localized(in: locale),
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
                    label: L10n.Shell.Sound.voiceVolume.localized(in: locale),
                    value: Binding(
                        get: { voiceStore.soundAudioSettings.voiceVolume },
                        set: { voiceStore.setVoiceVolume($0) }
                    ),
                    range: 0.0 ... 1.0,
                    step: 0.05,
                    unit: .percent,
                    enabled: !voiceStore.soundAudioSettings.mainMuted
                )

                AccessibleLabeledSlider(
                    label: L10n.Shell.Sound.sfxVolume.localized(in: locale),
                    value: Binding(
                        get: { voiceStore.soundAudioSettings.sfxVolume },
                        set: { voiceStore.setSfxVolume($0) }
                    ),
                    range: 0.0 ... 1.0,
                    step: 0.05,
                    unit: .percent,
                    enabled: !voiceStore.soundAudioSettings.mainMuted
                )
                .accessibilityIdentifier("sound_settings_sfx_volume")

                AccessibleLabeledSlider(
                    label: L10n.Shell.Sound.ambientVolume.localized(in: locale),
                    value: Binding(
                        get: { voiceStore.soundAudioSettings.ambientVolume },
                        set: { voiceStore.setAmbientVolume($0) }
                    ),
                    range: 0.0 ... 1.0,
                    step: 0.05,
                    unit: .percent,
                    enabled: !voiceStore.soundAudioSettings.mainMuted
                )
                .accessibilityIdentifier("sound_settings_ambient_volume")

                AccessibleLabeledSlider(
                    label: L10n.Shell.Sound.gestureVolume.localized(in: locale),
                    value: Binding(
                        get: { voiceStore.soundAudioSettings.gestureVolume },
                        set: { voiceStore.setGestureVolume($0) }
                    ),
                    range: 0.0 ... 1.0,
                    step: 0.05,
                    unit: .percent,
                    enabled: !voiceStore.soundAudioSettings.mainMuted
                )
                .accessibilityIdentifier("sound_settings_gesture_volume")

                AccessibleSwitchRow(
                    title: L10n.Shell.Sound.parcelMusicStream.localized(in: locale),
                    isOn: Binding(
                        get: { voiceStore.soundAudioSettings.parcelStreamEnabled },
                        set: { enabled in
                            voiceStore.setParcelStreamEnabled(enabled)
                            voiceStore.setParcelAudioEnabled(enabled)
                        }
                    )
                )
                .accessibilityIdentifier("sound_settings_parcel_stream_toggle")

                HStack {
                    Text(L10n.Shell.Sound.streamStatus.key)
                    Spacer()
                    Text(parcelStreamStatusText)
                        .linkpointFont(.footnote)
                        .foregroundStyle(parcelStreamStatusColor)
                }
                .accessibilityIdentifier("sound_settings_parcel_stream_status")
                AccessibleLabeledSlider(
                    label: L10n.Shell.Sound.parcelMediaStream.localized(in: locale),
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

                AccessibleSwitchRow(
                    title: L10n.Shell.Sound.spatialEarsAtCamera.localized(in: locale),
                    isOn: Binding(
                        get: { voiceStore.soundAudioSettings.earsAtCamera },
                        set: { voiceStore.setEarsAtCamera($0) }
                    )
                )

                AccessibleSwitchRow(
                    title: L10n.Shell.Sound.uiSounds
                        .localized(in: locale),
                    isOn: Binding(
                        get: { voiceStore.soundAudioSettings.uiSoundsOn },
                        set: { voiceStore.setUiSoundsOn($0) }
                    )
                )
                .accessibilityIdentifier("sound_settings_ui_sounds_toggle")

                AccessibleSwitchRow(
                    title: L10n.Shell.Sound.uiInteractionSounds
                        .localized(in: locale),
                    isOn: Binding(
                        get: {
                            voiceStore.soundAudioSettings
                                .uiInteractionSoundsOn
                        },
                        set: { voiceStore.setUiInteractionSoundsOn($0) }
                    ),
                    enabled: UiInteractionCuePolicy
                        .interactionRowEnabled(
                            settings: voiceStore.soundAudioSettings
                        )
                )
                .accessibilityIdentifier(
                    "sound_settings_ui_interaction_sounds_toggle"
                )
            }

            // In-world head-tracked spatial audio toggle, route chip, and status summary
            Section(L10n.Shell.Sound.spatialAudioSection.key) {
                AccessibleSwitchRow(
                    title: L10n.Shell.Sound.headTrackedSpatialAudio.localized(in: locale),
                    isOn: Binding(
                        get: { voiceStore.soundAudioSettings.headTrackedSpatialAudio },
                        set: { voiceStore.setHeadTrackedSpatialAudio($0) }
                    )
                )
                .accessibilityIdentifier(HeadTrackedSpatialAudioPolicy.toggleIdentifier)

                HStack {
                    Text(L10n.Shell.Sound.spatialRouteStatus.key)
                    Spacer()
                    Text(voiceStore.spatialAudioRouteChip.label)
                        .linkpointFont(.caption)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(
                            voiceStore.spatialAudioRouteChip == .spatializer51
                                ? Color.green.opacity(0.18)
                                : Color.secondary.opacity(0.18)
                        )
                        .foregroundStyle(
                            voiceStore.spatialAudioRouteChip == .spatializer51
                                ? Color.green
                                : Color.secondary
                        )
                        .clipShape(Capsule())
                        .accessibilityIdentifier("sound_settings_spatial_route_chip")
                }

                Text(voiceStore.spatialAudioSummary.englishDefault)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("sound_settings_spatial_route_summary")
            }

            // Voice processing settings (persisted per account + mid-session track swap)
            VoiceProcessingSectionView(
                footerText: L10n.Shell.Sound.voiceProcessingFooter.localized(in: locale)
            )
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .navigationTitle(MoreScreen.sound.label)
        .onChange(of: voiceStore.latestSpatialAudioAnnouncement) { _, announcement in
            guard let announcement else { return }
            #if canImport(UIKit)
                UIAccessibility.post(notification: .announcement, argument: announcement.text)
            #endif
        }
        .sheet(isPresented: $showingVoiceMixer) {
            VoiceMixerView()
                .linkpointScreenSurface()
        }
    }

    private var parcelStreamStatusText: String {
        if voiceStore.parcelAudioStreamState == .stopped,
           ParcelAudioStreamURLValidator.validatedStreamURL(from: teleportStore.currentParcel?.musicUrl) == nil {
            return "No parcel stream"
        }
        return voiceStore.parcelAudioStreamState.statusLabel
    }

    private var parcelStreamStatusColor: Color {
        switch voiceStore.parcelAudioStreamState {
        case .playing:
            return .green
        case .error:
            return .red
        case .stopped, .buffering, .pausedForVoice, .pausedForInterruption:
            return .secondary
        }
    }
}
