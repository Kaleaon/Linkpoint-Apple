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
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(SharedMediaStore.self) private var sharedMediaStore
    @Environment(ParcelMediaFilterStore.self) private var parcelMediaFilterStore
    @Environment(NetworkDataSaverMonitor.self) private var dataSaverMonitor
    @Environment(ParcelAudioPlayerController.self) private var parcelAudioPlayer
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointHighContrast) private var highContrast
    @Environment(\.linkpointColourblindPreset) private var colourblindPreset
    @State private var showingVoiceMixer = false
    @State private var showingSoundExplorer = false
    @State private var previousSpatialStatus: HeadTrackedSpatialAudioPolicy.Status?
    @State private var spatialAnnouncementText: String?
    @State private var newAllowedDomainInput = ""
    @State private var newBlockedDomainInput = ""
    @State private var sharedMediaStatusMessage: String?
    @State private var newMediaFilterAllowedDomainInput = ""
    @State private var newMediaFilterBlockedDomainInput = ""
    @State private var mediaFilterStatusMessage: String?
    @State private var pendingDestructiveAction: PendingDestructiveAction?
    @State private var keywordPreviewSample =
        "Hey, are you coming to the event tonight?"

    var body: some View {
        settingsList
            .linkpointSheetChrome(
                verbatimTitle: MoreScreen.sound.label,
                embeddedInNavigationStack: embeddedInNavigationStack
            )
            .destructiveConfirmation($pendingDestructiveAction)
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

                Button {
                    showingSoundExplorer = true
                } label: {
                    HStack {
                        Label(L10n.Shell.Sound.openSoundExplorer.key, systemImage: "speaker.wave.3.fill")
                        Spacer()
                        Text("\(voiceStore.soundExplorerEntries.count)")
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityIdentifier("sound_settings_open_sound_explorer")

                HStack {
                    Text(L10n.Shell.Sound.microphone.key)
                    Spacer()
                    Text(
                        voiceStore.microphoneMuted
                            ? L10n.Shell.Sound.muted.key
                            : L10n.Shell.Sound.live.key
                    )
                    .linkpointFont(.footnote)
                    .foregroundStyle(voiceStore.microphoneMuted ? Color.secondary : theme.extra.ok.color)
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

                if let nowPlayingText = parcelAudioPlayer.streamMetadata.displayText {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(L10n.Shell.Ao.nowPlaying.key)
                        Spacer()
                        Text(nowPlayingText)
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.trailing)
                            .lineLimit(2)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(parcelAudioPlayer.streamMetadata.accessibilityDescription ?? nowPlayingText)
                    .accessibilityIdentifier("sound_settings_parcel_stream_now_playing")
                }

                if isParcelAudioPausedForDataSaver {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.Shell.Sound.dataSaverPausedTitle.key)
                                .linkpointFont(.subheadline)
                            Text(
                                L10n.Shell.Sound.dataSaverPausedDetail.formatted(
                                    in: locale,
                                    ["reason": dataSaverMonitor.triggerReason.shortTriggerLabel]
                                )
                            )
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(L10n.Shell.Sound.dataSaverPlayAnyway.key) {
                            dataSaverMonitor.setParcelAudioPlayAnywayOverride(true)
                        }
                        .buttonStyle(.borderedProminent)
                        .frame(minHeight: CellularDataSaverPolicy.minTouchTargetPt)
                        .accessibilityLabel(L10n.Shell.Sound.dataSaverPlayAnywayAccessibility.key)
                        .accessibilityIdentifier("sound_settings_parcel_stream_play_anyway")
                    }
                    .frame(minHeight: CellularDataSaverPolicy.minTouchTargetPt)
                } else if dataSaverMonitor.isDataSaverActive,
                          voiceStore.soundAudioSettings.parcelStreamEnabled,
                          dataSaverMonitor.parcelAudioPlayAnywayOverride {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.Shell.Sound.dataSaverOverrideTitle.key)
                                .linkpointFont(.subheadline)
                            Text(L10n.Shell.Sound.dataSaverOverrideDetail.key)
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(L10n.Shell.Sound.dataSaverRepause.key) {
                            dataSaverMonitor.setParcelAudioPlayAnywayOverride(false)
                        }
                        .buttonStyle(.bordered)
                        .frame(minHeight: CellularDataSaverPolicy.minTouchTargetPt)
                        .accessibilityLabel(L10n.Shell.Sound.dataSaverRepauseAccessibility.key)
                        .accessibilityIdentifier("sound_settings_parcel_stream_repause")
                    }
                    .frame(minHeight: CellularDataSaverPolicy.minTouchTargetPt)
                }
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

                AccessibleLabeledSlider(
                    label: L10n.Shell.Sound.effectsVolume
                        .localized(in: locale),
                    value: Binding(
                        get: { voiceStore.soundAudioSettings.effectsVolume },
                        set: { voiceStore.setEffectsVolume($0) }
                    ),
                    range: 0.0 ... 1.0,
                    step: 0.05,
                    unit: .percent,
                    enabled: !voiceStore.soundAudioSettings.mainMuted
                )
                .accessibilityIdentifier("sound_settings_effects_volume")

                AccessibleSwitchRow(
                    title: L10n.Shell.Sound.uiSounds
                        .localized(in: locale),
                    isOn: Binding(
                        get: { voiceStore.soundAudioSettings.uiSoundsOn },
                        set: { voiceStore.setUiSoundsOn($0) }
                    )
                )
                .accessibilityIdentifier("sound_settings_ui_sounds_toggle")

                AccessibleLabeledSlider(
                    label: L10n.Shell.Sound.uiVolume
                        .localized(in: locale),
                    value: Binding(
                        get: { voiceStore.soundAudioSettings.uiVolume },
                        set: { voiceStore.setUiVolume($0) }
                    ),
                    range: 0.0 ... 1.0,
                    step: 0.05,
                    unit: .percent,
                    enabled: voiceStore.soundAudioSettings.effectiveUiOn
                )
                .accessibilityIdentifier("sound_settings_ui_volume")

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

            // Native spoken readout (TTS) settings & hands-free controls
            spokenReadoutSection

            // Keyword alerts (session 1513): matcher,
            // persistence and chat-router cue landed in
            // sessions 1510-1512; this section is the
            // switch that can finally turn them on.
            keywordAlertSection

            // Head-tracked 3D spatial audio (AVAudioEnvironmentNode HRTFHQ / D627 Appendix C.8)
            Section(L10n.Shell.Sound.spatialAudioSection.localized(in: locale)) {
                AccessibleSwitchRow(
                    title: L10n.Shell.Sound.headTrackedSpatialAudio
                        .localized(in: locale),
                    isOn: Binding(
                        get: { voiceStore.soundAudioSettings.headTrackedSpatialAudio },
                        set: { voiceStore.setHeadTrackedSpatialAudio($0) }
                    )
                )
                .accessibilityIdentifier(HeadTrackedSpatialAudioPolicy.toggleIdentifier)

                HStack {
                    Text(L10n.Shell.Sound.spatialRoute.localized(in: locale))
                    Spacer()
                    let chip = HeadTrackedSpatialAudioPolicy.routeChip(
                        for: voiceStore.spatialAudioStatus
                    )
                    AccessibleStatusBadge(
                        label: chip.label,
                        tone: chip == .spatializer51 ? .positive : .neutral
                    )
                    .accessibilityIdentifier("sound_settings_spatial_route_chip")
                }

                Text(
                    localizedSpatialSummary(
                        for: voiceStore.spatialAudioStatus
                    )
                )
                .linkpointFont(.footnote)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("sound_settings_spatial_status_summary")
                .linkpointPoliteStatus(
                    voiceStore.lastSpatialAudioAnnouncement?.text ?? spatialAnnouncementText
                )
            }

            // Dedicated Parcel Media Filter preferences & domain lists
            parcelMediaFilterSection

            // Shared Media (Media on a Prim) preferences & domain filtering
            sharedMediaSection

            // Voice processing settings (persisted per account + mid-session track swap)
            VoiceProcessingSectionView(
                footerText: L10n.Shell.Sound.voiceProcessingFooter.localized(in: locale)
            )
        }
        .onAppear {
            previousSpatialStatus = voiceStore.spatialAudioStatus
        }
        .onChange(of: voiceStore.spatialAudioStatus) { _, newStatus in
            if let announcement = HeadTrackedSpatialAudioPolicy.announcement(
                for: newStatus,
                previous: previousSpatialStatus
            ) {
                spatialAnnouncementText = announcement.text
            }
            previousSpatialStatus = newStatus
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .navigationTitle(MoreScreen.sound.label)
        .onChange(of: voiceStore.latestSpatialAudioAnnouncement) { _, announcement in
            guard let announcement else { return }
            LinkpointAccessibilityAnnouncer.announcePolite(
                announcement.text,
                speechLanguageTag: LocalePackCatalogPolicy.speechLanguageTag(for: locale)
            )
        }
        .sheet(isPresented: $showingVoiceMixer) {
            VoiceMixerView()
                .linkpointScreenSurface()
        }
        .sheet(isPresented: $showingSoundExplorer) {
            SoundExplorerView()
                .linkpointScreenSurface()
        }
    }

    // Keyword-alert settings (session 1513; catalog
    // keys completed session 1516, machine-quality
    // translations, native review owed).
    private var keywordAlertSection: some View {
        Section(L10n.Shell.Sound.keywordAlerts.key) {
            AccessibleSwitchRow(
                title: L10n.Shell.Sound.keywordAlerts.localized(in: locale),
                isOn: keywordBinding(\.enabled),
                summary: L10n.Shell.Sound.keywordAlertsSummary.localized(in: locale)
            )
            .accessibilityIdentifier(
                "sound_settings_keyword_alerts_toggle"
            )

            // Bevel per-field
            // adoption (s2231): the
            // sound settings keyword
            // list well takes the
            // s2157
            // AccessibleLabeledTextField
            // opt-in (sunken,
            // rimless), host on the
            // field control, caption
            // label outside the
            // overlay, per field not
            // to the form body.
            // bevelEnabled forwards
            // the keyword-alert
            // enabled gate that also
            // drives the field's
            // disabled modifier, so
            // the well dims with the
            // field. The s2063 gate
            // keeps non-skeuomorph
            // packs unchanged (host
            // nil on shipped packs,
            // G-544-1); the overlay
            // is decorative and
            // hit-test-transparent,
            // label, binding, axis
            // and identifier
            // untouched.
            AccessibleLabeledTextField(
                L10n.Shell.Sound.keywordList.key,
                text: keywordBinding(\.rawKeywords),
                prompt: L10n.Shell.Sound.keywordListPrompt.key,
                axis: .vertical,
                accessibilityIdentifier: "sound_settings_keyword_alerts_list",
                bevelEnabled: voiceStore.keywordAlertConfig.enabled,
                bevelIsRectangular: theme.layout.cornerSmall == 0,
                bevelCornerSmallPt: theme.layout.cornerSmall
            )
            .disabled(!voiceStore.keywordAlertConfig.enabled)

            AccessibleSwitchRow(
                title: L10n.Shell.Sound.keywordIncludeAvatarName.localized(in: locale),
                isOn: keywordBinding(\.includeAvatarName),
                enabled: voiceStore.keywordAlertConfig.enabled
            )
            .accessibilityIdentifier(
                "sound_settings_keyword_alerts_avatar_name"
            )

            AccessibleSwitchRow(
                title: L10n.Shell.Sound.keywordWholeWordsOnly.localized(in: locale),
                isOn: keywordBinding(\.wholeWordsOnly),
                enabled: voiceStore.keywordAlertConfig.enabled
            )
            .accessibilityIdentifier(
                "sound_settings_keyword_alerts_whole_words"
            )

            AccessibleSwitchRow(
                title: L10n.Shell.Sound.keywordWatchNearbyChat.localized(in: locale),
                isOn: keywordBinding(\.watchLocalChat),
                enabled: voiceStore.keywordAlertConfig.enabled
            )
            .accessibilityIdentifier(
                "sound_settings_keyword_alerts_watch_local"
            )

            AccessibleSwitchRow(
                title: L10n.Shell.Sound.keywordWatchPrivateMessages.localized(in: locale),
                isOn: keywordBinding(\.watchPrivateIm),
                enabled: voiceStore.keywordAlertConfig.enabled
            )
            .accessibilityIdentifier(
                "sound_settings_keyword_alerts_watch_private"
            )

            AccessibleSwitchRow(
                title: L10n.Shell.Sound.keywordWatchGroupChat.localized(in: locale),
                isOn: keywordBinding(\.watchGroupChat),
                enabled: voiceStore.keywordAlertConfig.enabled
            )
            .accessibilityIdentifier(
                "sound_settings_keyword_alerts_watch_group"
            )

            Picker(
                L10n.Shell.Sound.keywordHighlightStyle.key,
                selection: keywordBinding(\.highlightStyle)
            ) {
                ForEach(
                    KeywordHighlightStyle.allCases,
                    id: \.self
                ) { style in
                    Text(keywordStyleLabel(style).key)
                        .tag(style)
                }
            }
            .accessibilityIdentifier(
                "sound_settings_keyword_alerts_style"
            )
            .disabled(!voiceStore.keywordAlertConfig.enabled)

            // Bevel per-field
            // adoption (s2232): the
            // sound settings keyword
            // preview well takes the
            // s2157
            // AccessibleLabeledTextField
            // opt-in (sunken,
            // rimless), host on the
            // field control, caption
            // label outside the
            // overlay, per field not
            // to the form body.
            // bevelEnabled is true:
            // the preview field has
            // no disabled gate. The
            // s2063 gate keeps
            // non-skeuomorph packs
            // unchanged (host nil on
            // shipped packs,
            // G-544-1); the overlay
            // is decorative and
            // hit-test-transparent,
            // label, binding, prompt
            // and identifier
            // untouched.
            AccessibleLabeledTextField(
                L10n.Shell.Sound.keywordPreviewMessage.key,
                text: $keywordPreviewSample,
                prompt: L10n.Shell.Sound.keywordPreviewPrompt.key,
                accessibilityIdentifier: "sound_settings_keyword_alerts_preview_input",
                bevelEnabled: true,
                bevelIsRectangular: theme.layout.cornerSmall == 0,
                bevelCornerSmallPt: theme.layout.cornerSmall
            )

            Text(keywordPreviewText)
                .linkpointFont(.footnote)
                .accessibilityIdentifier(
                    "sound_settings_keyword_alerts_preview"
                )

            if !keywordPreviewSegments.contains(
                where: { $0.isMatch }
            ) {
                Text(L10n.Shell.Sound.keywordNoPreviewMatches.key)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// Two-way binding into one keyword-alert config
    /// field, persisted through `VoiceStore` on
    /// every change like the sound settings above.
    private func keywordBinding<Value>(
        _ keyPath: WritableKeyPath<KeywordAlertConfig, Value>
    ) -> Binding<Value> {
        Binding(
            get: {
                voiceStore.keywordAlertConfig[keyPath: keyPath]
            },
            set: { value in
                var next = voiceStore.keywordAlertConfig
                next[keyPath: keyPath] = value
                voiceStore.updateKeywordAlertConfig(next)
            }
        )
    }

    private func keywordStyleLabel(
        _ style: KeywordHighlightStyle
    ) -> L10nKey {
        switch style {
        case .amber: return L10n.Shell.Sound.keywordStyleAmber
        case .primary: return L10n.Shell.Sound.keywordStylePrimary
        case .tertiary: return L10n.Shell.Sound.keywordStyleTertiary
        case .error: return L10n.Shell.Sound.keywordStyleError
        }
    }

    private var keywordHighlightColor: Color {
        KeywordChatHighlightRendering.color(
            for: voiceStore.keywordAlertConfig.highlightStyle,
            theme: theme,
            colourblindPreset: colourblindPreset,
            highContrast: highContrast
        )
    }

    private var keywordPreviewSegments: [KeywordPreviewSegment] {
        let matcher = KeywordAlertMatcher.compile(
            config: voiceStore.keywordAlertConfig,
            avatarName: lifecycleStore.signedInDisplayName
        )
        return KeywordAlertPreviewPolicy.segments(
            text: keywordPreviewSample,
            spans: matcher.findMatchesForPreview(
                keywordPreviewSample
            )
        )
    }

    private var keywordPreviewText: AttributedString {
        var result = AttributedString()
        for segment in keywordPreviewSegments {
            var part = AttributedString(segment.text)
            if segment.isMatch {
                part.font = .footnote.bold()
                part.foregroundColor = keywordHighlightColor
            }
            result += part
        }
        return result
    }

    private var parcelMediaFilterSection: some View {
        Section(L10n.Shell.MediaFilter.sectionTitle.key) {
            AccessibleSwitchRow(
                title: L10n.Shell.MediaFilter.toggleTitle.localized(in: locale),
                isOn: Binding(
                    get: { parcelMediaFilterStore.preferences.isEnabled },
                    set: { parcelMediaFilterStore.setEnabled($0) }
                ),
                summary: L10n.Shell.MediaFilter.toggleSummary.localized(in: locale)
            )
            .accessibilityIdentifier("sound_settings_media_filter_toggle")

            VStack(alignment: .leading, spacing: 8) {
                // Bevel per-field
                // adoption (c1259): the
                // sound settings media
                // filter allowed-domain
                // well takes the s2157
                // AccessibleLabeledTextField
                // opt-in (sunken,
                // rimless), host on the
                // field control, caption
                // label outside the
                // overlay, per field not
                // to the form body.
                // bevelEnabled is true:
                // the allowed-domain
                // field has no disabled
                // gate. The s2063 gate
                // keeps non-skeuomorph
                // packs unchanged (host
                // nil on shipped packs,
                // G-544-1); the overlay
                // is decorative and
                // hit-test-transparent,
                // label, binding, prompt
                // and identifier
                // untouched.
                AccessibleLabeledTextField(
                    L10n.Shell.MediaFilter.allowedDomainLabel.key,
                    text: $newMediaFilterAllowedDomainInput,
                    prompt: L10n.Shell.MediaFilter.allowedDomainPrompt.key,
                    accessibilityIdentifier: "sound_settings_media_filter_allow_input",
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
                )
                Button(L10n.Shell.MediaFilter.addAllowed.key) {
                    if parcelMediaFilterStore.addAllowedDomain(newMediaFilterAllowedDomainInput) {
                        newMediaFilterAllowedDomainInput = ""
                        mediaFilterStatusMessage = L10n.Shell.MediaFilter.statusAddedAllowed
                            .localized(in: locale)
                    } else {
                        mediaFilterStatusMessage = L10n.Shell.MediaFilter.statusInvalidPattern
                            .localized(in: locale)
                    }
                }
                .buttonStyle(.bordered)
                .frame(minHeight: 44)
                .accessibilityIdentifier("sound_settings_media_filter_add_allowed")

                ForEach(parcelMediaFilterStore.preferences.allowedDomains, id: \.self) { pattern in
                    HStack {
                        Text(pattern)
                            .linkpointFont(.footnote)
                        Spacer()
                        Button(L10n.Shell.Common.remove.key, role: .destructive) {
                            parcelMediaFilterStore.removeAllowedDomain(pattern)
                        }
                        .buttonStyle(.bordered)
                        .frame(minHeight: 44)
                        .accessibilityLabel(
                            L10n.Shell.MediaFilter.removeAllowedA11y.formatted(
                                in: locale,
                                values: ["pattern": pattern]
                            )
                        )
                    }
                }
            }
            .padding(.vertical, 4)

            VStack(alignment: .leading, spacing: 8) {
                // Bevel per-field
                // adoption (s2233): the
                // sound settings media
                // filter blocked-domain
                // well takes the s2157
                // AccessibleLabeledTextField
                // opt-in (sunken,
                // rimless), host on the
                // field control, caption
                // label outside the
                // overlay, per field not
                // to the form body.
                // bevelEnabled is true:
                // the blocked-domain
                // field has no disabled
                // gate. The s2063 gate
                // keeps non-skeuomorph
                // packs unchanged (host
                // nil on shipped packs,
                // G-544-1); the overlay
                // is decorative and
                // hit-test-transparent,
                // label, binding, prompt
                // and identifier
                // untouched.
                AccessibleLabeledTextField(
                    L10n.Shell.MediaFilter.blockedDomainLabel.key,
                    text: $newMediaFilterBlockedDomainInput,
                    prompt: L10n.Shell.MediaFilter.blockedDomainPrompt.key,
                    accessibilityIdentifier: "sound_settings_media_filter_block_input",
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
                )
                Button(L10n.Shell.MediaFilter.addBlocked.key) {
                    if parcelMediaFilterStore.addBlockedDomain(newMediaFilterBlockedDomainInput) {
                        newMediaFilterBlockedDomainInput = ""
                        mediaFilterStatusMessage = L10n.Shell.MediaFilter.statusAddedBlocked
                            .localized(in: locale)
                    } else {
                        mediaFilterStatusMessage = L10n.Shell.MediaFilter.statusInvalidPattern
                            .localized(in: locale)
                    }
                }
                .buttonStyle(.bordered)
                .frame(minHeight: 44)
                .accessibilityIdentifier("sound_settings_media_filter_add_blocked")

                ForEach(parcelMediaFilterStore.preferences.blockedDomains, id: \.self) { pattern in
                    HStack {
                        Text(pattern)
                            .linkpointFont(.footnote)
                        Spacer()
                        Button(L10n.Shell.Common.remove.key, role: .destructive) {
                            parcelMediaFilterStore.removeBlockedDomain(pattern)
                        }
                        .buttonStyle(.bordered)
                        .frame(minHeight: 44)
                        .accessibilityLabel(
                            L10n.Shell.MediaFilter.removeBlockedA11y.formatted(
                                in: locale,
                                values: ["pattern": pattern]
                            )
                        )
                    }
                }
            }
            .padding(.vertical, 4)

            HStack {
                Text(
                    L10n.Shell.MediaFilter.sessionDecisionsSummary.formatted(
                        in: locale,
                        values: ["count": "\(parcelMediaFilterStore.sessionDecisionCount)"]
                    )
                )
                .linkpointFont(.footnote)
                .foregroundStyle(.secondary)
                Spacer()
                Button(L10n.Shell.MediaFilter.clearSession.key, role: .destructive) {
                    parcelMediaFilterStore.clearSessionDecisions()
                    mediaFilterStatusMessage = L10n.Shell.MediaFilter.statusClearedSession
                        .localized(in: locale)
                }
                .buttonStyle(.bordered)
                .frame(minHeight: 44)
                .disabled(parcelMediaFilterStore.sessionDecisionCount == 0)
                .accessibilityLabel(L10n.Shell.MediaFilter.clearSessionA11y.key)
                .accessibilityIdentifier("sound_settings_media_filter_clear_session")
            }

            if let mediaFilterStatusMessage {
                Text(mediaFilterStatusMessage)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                    .linkpointPoliteStatus(mediaFilterStatusMessage)
            }
        }
    }

    private var sharedMediaSection: some View {
        Section(L10n.Settings.sharedMedia.key) {
            AccessibleSwitchRow(
                title: L10n.Settings.sharedMedia.localized(in: locale),
                isOn: Binding(
                    get: { sharedMediaStore.preferences.enabled },
                    set: { sharedMediaStore.setEnabled($0) }
                )
            )
            .accessibilityIdentifier("sound_settings_shared_media_toggle")

            AccessibleSwitchRow(
                title: L10n.Settings.autoplayMedia.localized(in: locale),
                isOn: Binding(
                    get: { sharedMediaStore.preferences.autoplayEnabled },
                    set: { sharedMediaStore.setAutoplayEnabled($0) }
                ),
                enabled: sharedMediaStore.preferences.enabled
            )
            .accessibilityIdentifier("sound_settings_shared_media_autoplay_toggle")

            VStack(alignment: .leading, spacing: 8) {
                // Bevel per-field
                // adoption (c1260): the
                // sound settings shared
                // media allowed-domain
                // well takes the s2157
                // AccessibleLabeledTextField
                // opt-in (sunken,
                // rimless), host on the
                // field control, caption
                // label outside the
                // overlay, per field not
                // to the form body.
                // bevelEnabled is true:
                // the allowed-domain
                // field has no disabled
                // gate. The s2063 gate
                // keeps non-skeuomorph
                // packs unchanged (host
                // nil on shipped packs,
                // G-544-1); the overlay
                // is decorative and
                // hit-test-transparent,
                // label, binding, prompt
                // and identifier
                // untouched.
                AccessibleLabeledTextField(
                    "Allowed domain pattern",
                    text: $newAllowedDomainInput,
                    prompt: "e.g. *.example.com",
                    accessibilityIdentifier: "sound_settings_shared_media_allow_input",
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
                )
                Button(L10n.Shell.SharedMedia.addAllowedDomain.key) {
                    if sharedMediaStore.addAllowedDomain(newAllowedDomainInput) {
                        newAllowedDomainInput = ""
                        sharedMediaStatusMessage = "Added allowed Shared Media domain."
                    } else {
                        sharedMediaStatusMessage = "Enter a valid, unique domain pattern."
                    }
                }
                .buttonStyle(.bordered)
                .frame(minHeight: 44)
                .accessibilityIdentifier("sound_settings_shared_media_add_allowed")

                ForEach(sharedMediaStore.preferences.allowedDomains, id: \.self) { pattern in
                    HStack {
                        Text(pattern)
                            .linkpointFont(.footnote)
                        Spacer()
                        Button(L10n.Shell.Common.remove.key, role: .destructive) {
                            sharedMediaStore.removeAllowedDomain(pattern)
                        }
                        .buttonStyle(.bordered)
                        .frame(minHeight: 44)
                    }
                }
            }
            .padding(.vertical, 4)

            VStack(alignment: .leading, spacing: 8) {
                // Bevel per-field
                // adoption (s2234): the
                // sound settings shared
                // media blocked-domain
                // well takes the s2157
                // AccessibleLabeledTextField
                // opt-in (sunken,
                // rimless), host on the
                // field control, caption
                // label outside the
                // overlay, per field not
                // to the form body.
                // bevelEnabled is true:
                // the blocked-domain
                // field has no disabled
                // gate. The s2063 gate
                // keeps non-skeuomorph
                // packs unchanged (host
                // nil on shipped packs,
                // G-544-1); the overlay
                // is decorative and
                // hit-test-transparent,
                // label, binding, prompt
                // and identifier
                // untouched.
                AccessibleLabeledTextField(
                    "Blocked domain pattern",
                    text: $newBlockedDomainInput,
                    prompt: "e.g. tracker.example",
                    accessibilityIdentifier: "sound_settings_shared_media_block_input",
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
                )
                Button(L10n.Shell.SharedMedia.addBlockedDomain.key) {
                    if sharedMediaStore.addBlockedDomain(newBlockedDomainInput) {
                        newBlockedDomainInput = ""
                        sharedMediaStatusMessage = "Added blocked Shared Media domain."
                    } else {
                        sharedMediaStatusMessage = "Enter a valid, unique domain pattern."
                    }
                }
                .buttonStyle(.bordered)
                .frame(minHeight: 44)
                .accessibilityIdentifier("sound_settings_shared_media_add_blocked")

                ForEach(sharedMediaStore.preferences.blockedDomains, id: \.self) { pattern in
                    HStack {
                        Text(pattern)
                            .linkpointFont(.footnote)
                        Spacer()
                        Button(L10n.Shell.Common.remove.key, role: .destructive) {
                            sharedMediaStore.removeBlockedDomain(pattern)
                        }
                        .buttonStyle(.bordered)
                        .frame(minHeight: 44)
                    }
                }
            }
            .padding(.vertical, 4)

            Button(L10n.Shell.SharedMedia.clearGridWebData.key, role: .destructive) {
                let gridKey = lifecycleStore.lastGridKey ?? GridWebDataStorePolicy.defaultKey
                let sanitizedGridKey = GridWebDataStorePolicy.sanitize(gridKey)
                pendingDestructiveAction = PendingDestructiveAction.fromPolicy(
                    .clearGridWebData,
                    name: sanitizedGridKey
                ) {
                    let actions = sharedMediaStore.clearGrid(gridKey)
                    GridWebStoreWebKitExecutor.execute(actions)
                    sharedMediaStatusMessage = "Cleared isolated web data for \(sanitizedGridKey)."
                }
            }
            .frame(minHeight: 44)
            .accessibilityIdentifier("sound_settings_shared_media_clear_grid_data")

            if let sharedMediaStatusMessage {
                Text(sharedMediaStatusMessage)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                    .linkpointPoliteStatus(sharedMediaStatusMessage)
            }
        }
    }

    private var isParcelAudioPausedForDataSaver: Bool {
        guard voiceStore.soundAudioSettings.parcelStreamEnabled else {
            return false
        }
        return parcelAudioPlayer.isPausedByDataSaver
            || (dataSaverMonitor.isDataSaverActive
                && !dataSaverMonitor.parcelAudioPlayAnywayOverride)
    }

    private var parcelStreamStatusText: String {
        if isParcelAudioPausedForDataSaver {
            let reason = parcelAudioPlayer.dataSaverPauseReason ?? dataSaverMonitor.triggerReason.shortTriggerLabel
            return "Paused by Data Saver (\(reason))"
        }
        return parcelAudioPlayer.playbackState.localizedStatusLabel(
            enabled: voiceStore.soundAudioSettings.parcelStreamEnabled
                && !voiceStore.soundAudioSettings.mainMuted,
            labels: ParcelStreamStatusLabels(
                offMuted: L10n.Shell.Sound.streamStatusOffMuted
                    .localized(in: locale),
                couldNotPlay: L10n.Shell.Sound.streamStatusCouldNotPlay
                    .localized(in: locale),
                connecting: L10n.Shell.Sound.streamStatusConnecting
                    .localized(in: locale),
                playing: L10n.Shell.Sound.streamStatusPlaying
                    .localized(in: locale),
                paused: L10n.Shell.Sound.streamStatusPaused
                    .localized(in: locale),
                idle: L10n.Shell.Sound.streamStatusIdle
                    .localized(in: locale),
                messageLabels: ParcelStreamMessageLabels(
                    resolving: L10n.Shell.Sound.streamResolving
                        .localized(in: locale),
                    reconnecting: L10n.Shell.Sound.streamReconnecting
                        .localized(in: locale),
                    offlineHttp: L10n.Shell.Sound.streamOfflineHttp
                        .localized(in: locale),
                    accessDeniedHttp: L10n.Shell.Sound.streamAccessDeniedHttp
                        .localized(in: locale),
                    unavailableHttp: L10n.Shell.Sound.streamUnavailableHttp
                        .localized(in: locale),
                    blockedNonPublic: L10n.Shell.Sound.streamBlockedNonPublic
                        .localized(in: locale),
                    blockedPolicy: L10n.Shell.Sound.streamBlockedPolicy
                        .localized(in: locale),
                    noPlayableUrl: L10n.Shell.Sound.streamNoPlayableUrl
                        .localized(in: locale),
                    unsupportedUrl: L10n.Shell.Sound.streamUnsupportedUrl
                        .localized(in: locale),
                    errorDetail: L10n.Shell.Sound.streamErrorDetail
                        .localized(in: locale),
                    statusWrapper: L10n.Shell.Sound.streamStatusWrapper
                        .localized(in: locale)
                )
            )
        )
    }

    private var parcelStreamStatusColor: Color {
        if isParcelAudioPausedForDataSaver {
            return theme.statusColor(.warning, colourblindPreset: colourblindPreset, highContrast: highContrast)
        }
        switch parcelAudioPlayer.playbackState {
        case .playing:
            return theme.statusColor(.positive, colourblindPreset: colourblindPreset, highContrast: highContrast)
        case .ducked, .awaitingConsent:
            return theme.statusColor(.warning, colourblindPreset: colourblindPreset, highContrast: highContrast)
        case .blocked, .failed:
            return theme.statusColor(.error, colourblindPreset: colourblindPreset, highContrast: highContrast)
        case .idle, .stopped, .loading, .pausedByFocus:
            return theme.statusColor(.neutral, colourblindPreset: colourblindPreset, highContrast: highContrast)
        }
    }

    private var spokenReadoutSection: some View {
        let settings = voiceStore.soundAudioSettings
        let readoutState = voiceStore.spokenReadoutState
        let controlsEnabled = !settings.mainMuted && settings.spokenReadoutEnabled

        return Section(L10n.Shell.Sound.spokenReadoutSection.key) {
            AccessibleSwitchRow(
                title: L10n.Shell.Sound.spokenReadoutEnable.localized(in: locale),
                summary: L10n.Shell.Sound.spokenReadoutSummary.localized(in: locale),
                isOn: Binding(
                    get: { settings.spokenReadoutEnabled },
                    set: { voiceStore.setSpokenReadoutEnabled($0) }
                )
            )
            .accessibilityIdentifier("sound_settings_spoken_readout_toggle")

            if readoutState.isEngineDegraded {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .linkpointFont(.subheadline)
                        .foregroundStyle(
                            theme.statusColor(
                                .warning,
                                colourblindPreset: colourblindPreset,
                                highContrast: highContrast
                            )
                        )
                        .accessibilityHidden(true)
                    Text(
                        readoutState.engineStatus == .languageMissing
                            ? L10n.Shell.Sound.spokenReadoutLanguageMissing.localized(in: locale)
                            : L10n.Shell.Sound.spokenReadoutEngineUnavailable.localized(in: locale)
                    )
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 4)
                .accessibilityIdentifier("sound_settings_spoken_readout_voice_warning")
            }

            AccessibleLabeledSlider(
                label: L10n.Shell.Sound.spokenReadoutVolume.localized(in: locale),
                value: Binding(
                    get: { settings.spokenReadoutVolume },
                    set: { voiceStore.setSpokenReadoutVolume($0) }
                ),
                range: 0.0 ... 1.0,
                step: 0.05,
                unit: .percent,
                enabled: controlsEnabled
            )
            .accessibilityIdentifier("sound_settings_spoken_readout_volume")

            AccessibleLabeledSlider(
                label: L10n.Shell.Sound.spokenReadoutRate.localized(in: locale),
                value: Binding(
                    get: { settings.spokenReadoutRate },
                    set: { voiceStore.setSpokenReadoutRate($0) }
                ),
                range: SoundAudioSettings.spokenReadoutRateRange,
                step: 0.05,
                enabled: controlsEnabled,
                formatValue: { rate in
                    String(format: "%.2fx", locale: Locale(identifier: "en_US_POSIX"), rate)
                }
            )
            .accessibilityIdentifier("sound_settings_spoken_readout_rate")

            AccessibleSwitchRow(
                title: L10n.Shell.Sound.spokenReadoutHeadsetOnly.localized(in: locale),
                isOn: Binding(
                    get: { settings.spokenReadoutHeadsetOnly },
                    set: { voiceStore.setSpokenReadoutHeadsetOnly($0) }
                ),
                enabled: settings.spokenReadoutEnabled
            )
            .accessibilityIdentifier("sound_settings_spoken_readout_headset_only")

            VStack(alignment: .leading, spacing: 8) {
                Text(L10n.Shell.Sound.spokenReadoutChannels.key)
                    .linkpointFont(.footnote, weight: .semibold)
                    .foregroundStyle(.secondary)

                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 120), spacing: 8)],
                    alignment: .leading,
                    spacing: 8
                ) {
                    ForEach(SpokenReadoutChannel.allCases, id: \.self) { channel in
                        let isChannelOn = settings.isSpokenReadoutChannelEnabled(channel)
                        Button {
                            voiceStore.setSpokenReadoutChannelEnabled(channel, enabled: !isChannelOn)
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: isChannelOn ? "checkmark.circle.fill" : "circle")
                                    .linkpointFont(.footnote)
                                    .accessibilityHidden(true)
                                Text(spokenReadoutChannelLabel(channel))
                                    .linkpointFont(.footnote, weight: .medium)
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .padding(.horizontal, 8)
                        }
                        .buttonStyle(.bordered)
                        .tint(isChannelOn ? .accentColor : .secondary)
                        .disabled(!settings.spokenReadoutEnabled)
                        .accessibilityAddTraits(isChannelOn ? .isSelected : [])
                        .accessibilityIdentifier("sound_settings_spoken_readout_channel_\(channel.rawValue)")
                    }
                }
            }
            .padding(.vertical, 4)

            HStack(spacing: 12) {
                Button {
                    voiceStore.skipSpokenReadout()
                } label: {
                    Label(L10n.Shell.Sound.spokenReadoutSkip.key, systemImage: "forward.end.fill")
                        .linkpointFont(.footnote, weight: .semibold)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .disabled(!settings.spokenReadoutEnabled || (!readoutState.isSpeaking && readoutState.queueDepth == 0))
                .accessibilityIdentifier("sound_settings_spoken_readout_skip")

                Button {
                    voiceStore.toggleSpokenReadoutMuted()
                } label: {
                    Label(
                        readoutState.isMuted
                            ? L10n.Shell.Sound.spokenReadoutUnmute.key
                            : L10n.Shell.Sound.spokenReadoutMute.key,
                        systemImage: readoutState.isMuted ? "speaker.wave.2.fill" : "speaker.slash.fill"
                    )
                    .linkpointFont(.footnote, weight: .semibold)
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .tint(
                    readoutState.isMuted
                        ? theme.statusColor(
                            .warning,
                            colourblindPreset: colourblindPreset,
                            highContrast: highContrast
                        )
                        : .accentColor
                )
                .disabled(!settings.spokenReadoutEnabled)
                .accessibilityIdentifier("sound_settings_spoken_readout_mute")
            }
            .padding(.vertical, 2)
        }
    }

    private func spokenReadoutChannelLabel(_ channel: SpokenReadoutChannel) -> String {
        switch channel {
        case .localChat:
            return L10n.Shell.Sound.spokenReadoutChannelLocalChat.localized(in: locale)
        case .privateIm:
            return L10n.Shell.Sound.spokenReadoutChannelPrivateIm.localized(in: locale)
        case .groupChat:
            return L10n.Shell.Sound.spokenReadoutChannelGroupChat.localized(in: locale)
        case .radarAlerts:
            return L10n.Shell.Sound.spokenReadoutChannelRadarAlerts.localized(in: locale)
        case .scriptDialogs:
            return L10n.Shell.Sound.spokenReadoutChannelScriptDialogs.localized(in: locale)
        }
    }

    private func localizedSpatialSummary(
        for status: HeadTrackedSpatialAudioPolicy.Status
    ) -> String {
        switch HeadTrackedSpatialAudioPolicy.summary(for: status) {
        case .unsupported:
            return L10n.Shell.Sound.spatialStatusUnsupported.localized(in: locale)
        case .disabledHeadphonesReady:
            return L10n.Shell.Sound.spatialStatusDisabledHeadphonesReady.localized(in: locale)
        case .disabled:
            return L10n.Shell.Sound.spatialStatusDisabled.localized(in: locale)
        case .active:
            return L10n.Shell.Sound.spatialStatusActive.localized(in: locale)
        case .systemOff:
            return L10n.Shell.Sound.spatialStatusSystemOff.localized(in: locale)
        case .waitingForHeadphones:
            return L10n.Shell.Sound.spatialStatusNoHeadTracker.localized(in: locale)
        }
    }
}
