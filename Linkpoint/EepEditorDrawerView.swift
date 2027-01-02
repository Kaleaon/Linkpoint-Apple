// EepEditorDrawerView.swift — Native SwiftUI non-blocking translucent
// EEP Environment Studio side drawer anchored over the 3D viewport.

import SwiftUI

/// Non-blocking EEP Environment Studio side drawer supporting live Sky, Water,
/// and Day Cycle tuning over the 3D viewport, compact header peek collapse,
/// safe text-input focus isolation, guarded Parcel/Region grid apply with
/// confirmation alerts, and clean Revert back to region environment.
struct EepEditorDrawerView: View {
    @Binding var sessionState: EepEditorSessionState
    var worldInput: WorldInputController?
    var savedPresets: [EepPresetRecord] = []
    var onPreviewLocal: (EepLocalPreviewPayload) -> Void = { _ in }
    var onRevert: () -> Void = {}
    var onApplyToGrid: (EepGridApplyScope, EepDraftState) -> Void = { _, _ in }
    var onSaveAsset: (EepDraftState) -> Void = { _ in }
    var onSaveLocalPreset: ((EepDraftState) -> Void)?
    var onApplyPreset: (EepPresetRecord) -> Void = { _ in }
    var onDeletePreset: (EepPresetRecord) -> Void = { _ in }
    var onClose: () -> Void = {}

    @Environment(\.linkpointTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @FocusState private var isAssetNameFocused: Bool
    @State private var activeConfirmation: EepGridApplyConfirmation?

    var body: some View {
        let radii = ThemedToolChromeGeometry.panelCornerRadii(
            navChrome: theme.layout.navChrome,
            pack: theme.layout
        )
        let shape = radii.shape()

        ThemedToolPanel(
            title: "EEP Environment Studio",
            subtitle: sessionState.subtitle,
            accentSlot: .primary,
            onClose: {
                clearAssetFocus()
                onClose()
            },
            closeTestTag: "eep_close_button",
            showBody: !sessionState.isCollapsed,
            headerActions: {
                peekToggleButton
            },
            content: {
                tabBar
                scrollableControls
                Divider()
                localPresetsSection
                statusFeedback
                Divider()
                actionFooter
            }
        )
        .background(
            theme.translucentSurfaceStyle(.ultraThinMaterial, reduceTransparency: reduceTransparency),
            in: shape
        )
        .accessibilityIdentifier("eep_editor_drawer")
        .onChange(of: isAssetNameFocused) { _, focused in
            worldInput?.textInputFocused = focused
        }
        .onDisappear {
            clearAssetFocus()
            sessionState.pauseDayCyclePlayback()
        }
        .task(id: sessionState.isPlayingDayCycle) {
            guard sessionState.isPlayingDayCycle else { return }
            while !Task.isCancelled && sessionState.isPlayingDayCycle {
                try? await Task.sleep(nanoseconds: 100_000_000)
                guard !Task.isCancelled && sessionState.isPlayingDayCycle else { break }
                let payload = sessionState.stepDayCycle(by: 1.0 / 120.0)
                onPreviewLocal(payload)
            }
        }
        .alert(
            activeConfirmation?.title ?? "Apply EEP Environment?",
            isPresented: Binding(
                get: { activeConfirmation != nil },
                set: { presented in
                    if !presented {
                        activeConfirmation = nil
                        sessionState.cancelPendingGridApply()
                    }
                }
            ),
            presenting: activeConfirmation
        ) { confirmation in
            Button(L10n.Common.cancel.key, role: .cancel) {
                activeConfirmation = nil
                sessionState.cancelPendingGridApply()
            }
            .accessibilityIdentifier("eep_confirm_cancel")

            Button(L10n.Shell.Common.apply.key, role: .destructive) {
                let scope = confirmation.scope
                let snapshot = sessionState.draft
                activeConfirmation = nil
                onApplyToGrid(scope, snapshot)
            }
            .accessibilityIdentifier("eep_confirm_apply")
        } message: { confirmation in
            Text(confirmation.message)
        }
    }

    // MARK: - Header Peek / Collapse Toggle

    private var headerForegroundColor: Color {
        ThemedToolChromeGeometry.panelHeaderColors(
            navChrome: theme.layout.navChrome,
            accent: theme.accentRGB(for: .primary),
            accentSlot: .primary,
            scheme: theme.scheme,
            extra: theme.extra
        ).foreground.color
    }

    private var peekToggleButton: some View {
        Button {
            clearAssetFocus()
            sessionState.togglePeek()
        } label: {
            Image(systemName: sessionState.isCollapsed ? "eye.slash" : "eye")
                .linkpointFont(17)
                .foregroundStyle(headerForegroundColor)
        }
        .frame(minWidth: 48, minHeight: 48)
        .accessibilityLabel(
            sessionState.isCollapsed
                ? "Expand EEP Environment Studio"
                : "Collapse EEP Environment Studio to peek at viewport"
        )
        .accessibilityIdentifier("eep_peek_toggle")
    }

    // MARK: - Tab Picker

    private var tabBar: some View {
        HStack(spacing: theme.spacing(.compact)) {
            ForEach(EepEditorTab.allCases, id: \.self) { tab in
                ThemedHudChip(
                    label: tab.label,
                    systemImage: tab.systemImage,
                    active: sessionState.activeTab == tab,
                    selected: sessionState.activeTab == tab,
                    accessibilityId: tab.accessibilityIdentifier,
                    onTap: {
                        clearAssetFocus()
                        sessionState.activeTab = tab
                    }
                )
                .frame(maxWidth: .infinity, minHeight: 44)
            }
        }
    }

    // MARK: - Scrollable Body

    private var scrollableControls: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: theme.spacing(.regular)) {
                switch sessionState.activeTab {
                case .sky:
                    skyTabContent
                case .water:
                    waterTabContent
                case .dayCycle:
                    dayCycleTabContent
                }
            }
            .linkpointPadding(.vertical, .micro)
        }
        .frame(maxHeight: 280)
    }

    // MARK: - Sky Tab (17 Sliders)

    @ViewBuilder
    private var skyTabContent: some View {
        ThemedSectionTitle(title: "Sun & Moon Geometry")
        eepSlider(
            label: L10n.Shell.Ui.eepSliderSunAzimuth.localized(in: locale),
            value: \.sunAzimuth,
            range: EepRanges.sunAzimuth,
            formatted: { "\(Int($0.rounded()))°" },
            accessibilityId: "eep_sun_az"
        )
        eepSlider(
            label: L10n.Shell.Ui.eepSliderSunElevation.localized(in: locale),
            value: \.sunElevation,
            range: EepRanges.sunElevation,
            formatted: { "\(Int($0.rounded()))°" },
            accessibilityId: "eep_sun_el"
        )
        eepSlider(
            label: L10n.Shell.Ui.eepSliderMoonBrightness.localized(in: locale),
            value: \.moonBrightness,
            range: EepRanges.moonBrightness,
            formatted: Self.formatTwoDecimals,
            accessibilityId: "eep_moon_bright"
        )
        eepSlider(
            label: L10n.Shell.Ui.eepSliderStarBrightness.localized(in: locale),
            value: \.starBrightness,
            range: EepRanges.starBrightness,
            formatted: { "\(Int($0.rounded()))" },
            accessibilityId: "eep_star_bright"
        )

        Divider()
        ThemedSectionTitle(title: "Sunlight & Horizon Colors")
        eepSlider(
            label: L10n.Shell.Ui.eepSliderSunlightRed.localized(in: locale),
            value: \.sunlightR,
            range: EepRanges.sunlightChannel,
            formatted: Self.formatTwoDecimals,
            accessibilityId: "eep_sun_r"
        )
        eepSlider(
            label: L10n.Shell.Ui.eepSliderSunlightGreen.localized(in: locale),
            value: \.sunlightG,
            range: EepRanges.sunlightChannel,
            formatted: Self.formatTwoDecimals,
            accessibilityId: "eep_sun_g"
        )
        eepSlider(
            label: L10n.Shell.Ui.eepSliderSunlightBlue.localized(in: locale),
            value: \.sunlightB,
            range: EepRanges.sunlightChannel,
            formatted: Self.formatTwoDecimals,
            accessibilityId: "eep_sun_b"
        )
        eepSlider(
            label: L10n.Shell.Ui.eepSliderAmbientLight.localized(in: locale),
            value: \.ambientLevel,
            range: EepRanges.unit,
            formatted: Self.formatTwoDecimals,
            accessibilityId: "eep_ambient"
        )
        eepSlider(
            label: L10n.Shell.Ui.eepSliderHorizonRed.localized(in: locale),
            value: \.blueHorizonR,
            range: EepRanges.horizonChannel,
            formatted: Self.formatTwoDecimals,
            accessibilityId: "eep_hor_r"
        )
        eepSlider(
            label: L10n.Shell.Ui.eepSliderHorizonGreen.localized(in: locale),
            value: \.blueHorizonG,
            range: EepRanges.horizonChannel,
            formatted: Self.formatTwoDecimals,
            accessibilityId: "eep_hor_g"
        )
        eepSlider(
            label: L10n.Shell.Ui.eepSliderHorizonBlue.localized(in: locale),
            value: \.blueHorizonB,
            range: EepRanges.horizonChannel,
            formatted: Self.formatTwoDecimals,
            accessibilityId: "eep_hor_b"
        )

        Divider()
        ThemedSectionTitle(title: "Atmosphere, Clouds & IBL")
        eepSlider(
            label: L10n.Shell.Ui.eepSliderHazeHorizon.localized(in: locale),
            value: \.hazeHorizon,
            range: EepRanges.hazeHorizon,
            formatted: Self.formatTwoDecimals,
            accessibilityId: "eep_haze_hor"
        )
        eepSlider(
            label: L10n.Shell.Ui.eepSliderHazeDensity.localized(in: locale),
            value: \.hazeDensity,
            range: EepRanges.hazeDensity,
            formatted: Self.formatTwoDecimals,
            accessibilityId: "eep_haze_den"
        )
        eepSlider(
            label: L10n.Shell.Ui.eepSliderCloudCoverage.localized(in: locale),
            value: \.cloudShadow,
            range: EepRanges.unit,
            formatted: Self.formatTwoDecimals,
            accessibilityId: "eep_cloud_cov"
        )
        eepSlider(
            label: L10n.Shell.Ui.eepSliderCloudScale.localized(in: locale),
            value: \.cloudScale,
            range: EepRanges.cloudScale,
            formatted: Self.formatTwoDecimals,
            accessibilityId: "eep_cloud_scale"
        )
        eepSlider(
            label: L10n.Shell.Ui.eepSliderSkyGamma.localized(in: locale),
            value: \.gamma,
            range: EepRanges.gamma,
            formatted: Self.formatTwoDecimals,
            accessibilityId: "eep_gamma"
        )
        eepSlider(
            label: L10n.Shell.Ui.eepSliderProbeAmbiance.localized(in: locale),
            value: \.probeAmbiance,
            range: EepRanges.probeAmbiance,
            formatted: Self.formatTwoDecimals,
            accessibilityId: "eep_probe_amb"
        )
    }

    // MARK: - Water Tab (9 Sliders)

    @ViewBuilder
    private var waterTabContent: some View {
        ThemedSectionTitle(title: "Water Absorption & Fog")
        eepSlider(
            label: L10n.Shell.Ui.eepSliderWaterFogRed.localized(in: locale),
            value: \.fogR,
            range: EepRanges.unit,
            formatted: Self.formatTwoDecimals,
            accessibilityId: "eep_water_r"
        )
        eepSlider(
            label: L10n.Shell.Ui.eepSliderWaterFogGreen.localized(in: locale),
            value: \.fogG,
            range: EepRanges.unit,
            formatted: Self.formatTwoDecimals,
            accessibilityId: "eep_water_g"
        )
        eepSlider(
            label: L10n.Shell.Ui.eepSliderWaterFogBlue.localized(in: locale),
            value: \.fogB,
            range: EepRanges.unit,
            formatted: Self.formatTwoDecimals,
            accessibilityId: "eep_water_b"
        )
        eepSlider(
            label: L10n.Shell.Ui.eepSliderFogDensity.localized(in: locale),
            value: \.waterFogDensity,
            range: EepRanges.waterFogDensity,
            formatted: Self.formatTwoDecimals,
            accessibilityId: "eep_water_den"
        )
        eepSlider(
            label: L10n.Shell.Ui.eepSliderUnderwaterFogMod.localized(in: locale),
            value: \.underwaterFogMod,
            range: EepRanges.underwaterFogMod,
            formatted: Self.formatTwoDecimals,
            accessibilityId: "eep_underwater_mod"
        )

        Divider()
        ThemedSectionTitle(title: "Surface Reflections & Waves")
        eepSlider(
            label: L10n.Shell.Ui.eepSliderFresnelScale.localized(in: locale),
            value: \.fresnelScale,
            range: EepRanges.unit,
            formatted: Self.formatTwoDecimals,
            accessibilityId: "eep_fresnel_scale"
        )
        eepSlider(
            label: L10n.Shell.Ui.eepSliderFresnelOffset.localized(in: locale),
            value: \.fresnelOffset,
            range: EepRanges.unit,
            formatted: Self.formatTwoDecimals,
            accessibilityId: "eep_fresnel_off"
        )
        eepSlider(
            label: L10n.Shell.Ui.eepSliderBlurMultiplier.localized(in: locale),
            value: \.blurMultiplier,
            range: EepRanges.blurMultiplier,
            formatted: Self.formatTwoDecimals,
            accessibilityId: "eep_blur_mult"
        )
        eepSlider(
            label: L10n.Shell.Ui.eepSliderWaveSpeed.localized(in: locale),
            value: \.waveSpeed,
            range: EepRanges.waveSpeed,
            formatted: Self.formatTwoDecimals,
            accessibilityId: "eep_wave_speed"
        )
    }

    // MARK: - Day Cycle Tab

    @ViewBuilder
    private var dayCycleTabContent: some View {
        let selectedTrack = sessionState.draft.selectedDayCycleTrack
        let trackKeyframes = sessionState.draft.dayCycle.keyframes(for: selectedTrack)
        let selectedKeyframe = sessionState.draft.selectedKeyframeId.flatMap { id in
            sessionState.draft.dayCycle.keyframe(id: id, on: selectedTrack)
        }
        let matchingKeyframePresets = savedPresets.filter {
            $0.target == selectedTrack.expectedPresetTarget
        }
        let matchingTrackPresets = savedPresets.filter {
            $0.target == .dayCycle || $0.target == selectedTrack.expectedPresetTarget
        }

        ThemedSectionTitle(title: "Day Cycle Mode & Scrubber")
        HStack(spacing: theme.spacing(.cozy)) {
            ThemedHudChip(
                label: "Fixed Sky/Water",
                active: !sessionState.draft.useFourPhaseCycle,
                selected: !sessionState.draft.useFourPhaseCycle,
                accessibilityId: "eep_mode_fixed",
                onTap: {
                    sessionState.pauseDayCyclePlayback()
                    let payload = sessionState.updateDraftAndPreview { $0.useFourPhaseCycle = false }
                    onPreviewLocal(payload)
                }
            )
            .frame(maxWidth: .infinity, minHeight: 44)

            ThemedHudChip(
                label: L10n.Shell.Ui.eepDayCycleModeFiveTrack.localized(in: locale),
                active: sessionState.draft.useFourPhaseCycle,
                selected: sessionState.draft.useFourPhaseCycle,
                accessibilityId: "eep_mode_daycycle",
                onTap: {
                    let payload = sessionState.updateDraftAndPreview { $0.useFourPhaseCycle = true }
                    onPreviewLocal(payload)
                }
            )
            .frame(maxWidth: .infinity, minHeight: 44)
        }

        // Five selectable altitude tracks: Water + Sky 1..4
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: theme.spacing(.compact)) {
                ForEach(EepDayCycleTrack.allCases) { track in
                    let isSelected = selectedTrack == track
                    ThemedHudChip(
                        label: "\(track.label) · \(track.altitudeBandLabel)",
                        active: isSelected,
                        selected: isSelected,
                        accessibilityId: track.accessibilityIdentifier,
                        onTap: {
                            clearAssetFocus()
                            if let payload = sessionState.selectDayCycleTrack(track) {
                                onPreviewLocal(payload)
                            }
                        }
                    )
                    .frame(minHeight: 44)
                }
            }
        }
        .accessibilityIdentifier("eep_daycycle_track_tabs")

        // Interactive keyframe timeline with draggable markers (0.0...1.0)
        VStack(alignment: .leading, spacing: theme.spacing(.compact)) {
            HStack {
                Text(
                    L10n.Shell.Ui.eepDayCycleFramesCount.formatted(
                        in: locale,
                        [
                            "count": "\(sessionState.draft.dayCycle.totalFrameCount)",
                            "max": "\(EepDayCycleLimits.frameMax)",
                        ]
                    )
                )
                .linkpointFont(.caption)
                .foregroundStyle(
                    sessionState.draft.dayCycle.isAtFrameLimit
                        ? theme.scheme.error.color
                        : .secondary
                )
                .accessibilityIdentifier("eep_daycycle_frame_count")

                Spacer()

                Text(EepDraftState.formatCycleHour(sessionState.draft.timeOfDayFraction))
                    .linkpointFont(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("eep_daycycle_playhead_time")
            }

            dayCycleTimelineBar(
                trackKeyframes: trackKeyframes,
                selectedKeyframeId: selectedKeyframe?.id
            )
        }

        if let feedback = sessionState.dayCycleInlineFeedback {
            Text(feedback)
                .linkpointFont(.footnote)
                .foregroundStyle(theme.scheme.error.color)
                .accessibilityIdentifier("eep_daycycle_feedback")
        }

        if let selectedKeyframe {
            AccessibleLabeledSlider(
                label: L10n.Shell.Ui.eepDayCycleKeyframePosition.localized(in: locale),
                value: Binding(
                    get: { selectedKeyframe.timeFraction },
                    set: { next in
                        if let payload = sessionState.moveDayCycleKeyframe(
                            id: selectedKeyframe.id,
                            to: next
                        ) {
                            onPreviewLocal(payload)
                        }
                    }
                ),
                range: EepRanges.unit,
                unit: .multiplier,
                formattedValueOverride: EepDraftState.formatCycleHour(selectedKeyframe.timeFraction)
            )
            .accessibilityIdentifier("eep_keyframe_time_slider")
        }

        // Keyframe actions: Add, Delete, Load Preset
        HStack(spacing: theme.spacing(.compact)) {
            Button {
                clearAssetFocus()
                if let payload = sessionState.addDayCycleKeyframe() {
                    onPreviewLocal(payload)
                }
            } label: {
                Label(L10n.Shell.Ui.eepDayCycleAddKeyframe.key, systemImage: "plus.circle")
                    .linkpointFont(.caption)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.bordered)
            .disabled(sessionState.draft.dayCycle.isAtFrameLimit)
            .accessibilityIdentifier("eep_keyframe_add")

            Button {
                clearAssetFocus()
                if let payload = sessionState.deleteSelectedDayCycleKeyframe() {
                    onPreviewLocal(payload)
                }
            } label: {
                Label(L10n.Shell.Ui.eepDayCycleDeleteKeyframe.key, systemImage: "minus.circle")
                    .linkpointFont(.caption)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.bordered)
            .disabled(selectedKeyframe == nil)
            .accessibilityIdentifier("eep_keyframe_delete")

            Menu {
                if matchingKeyframePresets.isEmpty {
                    Text(L10n.Shell.Ui.eepDayCycleNoMatchingPresets.key)
                } else {
                    ForEach(matchingKeyframePresets) { preset in
                        Button(preset.name) {
                            clearAssetFocus()
                            if let payload = sessionState.loadPresetIntoSelectedKeyframe(preset) {
                                onPreviewLocal(payload)
                            }
                        }
                    }
                }
            } label: {
                Label(L10n.Shell.Ui.eepDayCycleLoadKeyframePreset.key, systemImage: "tray.and.arrow.down")
                    .linkpointFont(.caption)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.bordered)
            .disabled(selectedKeyframe == nil)
            .accessibilityIdentifier("eep_keyframe_load_preset")
        }

        // Track actions: Clone, Load, Clear
        HStack(spacing: theme.spacing(.compact)) {
            Menu {
                ForEach(EepDayCycleTrack.skyTracks.filter { $0 != selectedTrack }) { sourceTrack in
                    Button {
                        clearAssetFocus()
                        if let payload = sessionState.cloneDayCycleTrack(
                            from: sourceTrack,
                            to: selectedTrack
                        ) {
                            onPreviewLocal(payload)
                        }
                    } label: {
                        Text(
                            L10n.Shell.Ui.eepDayCycleCloneFromTrack.formatted(
                                in: locale,
                                ["track": "\(sourceTrack.label) (\(sourceTrack.altitudeBandLabel))"]
                            )
                        )
                    }
                }
            } label: {
                Label(L10n.Shell.Ui.eepDayCycleCloneTrack.key, systemImage: "doc.on.doc")
                    .linkpointFont(.caption)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.bordered)
            .disabled(selectedTrack.isWater)
            .accessibilityIdentifier("eep_track_clone")

            Menu {
                if matchingTrackPresets.isEmpty {
                    Text(L10n.Shell.Ui.eepDayCycleNoMatchingPresets.key)
                } else {
                    ForEach(matchingTrackPresets) { preset in
                        Button(preset.name) {
                            clearAssetFocus()
                            if let payload = sessionState.loadPresetIntoSelectedTrack(preset) {
                                onPreviewLocal(payload)
                            }
                        }
                    }
                }
            } label: {
                Label(L10n.Shell.Ui.eepDayCycleLoadTrack.key, systemImage: "square.and.arrow.down.on.square")
                    .linkpointFont(.caption)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("eep_track_load")

            Button {
                clearAssetFocus()
                let payload = sessionState.clearSelectedDayCycleTrack()
                onPreviewLocal(payload)
            } label: {
                Label(L10n.Shell.Ui.eepDayCycleClearTrack.key, systemImage: "trash")
                    .linkpointFont(.caption)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.bordered)
            .disabled(trackKeyframes.isEmpty)
            .accessibilityIdentifier("eep_track_clear")
        }

        // Transport controls: Step Back, Play/Pause, Step Forward
        HStack(spacing: theme.spacing(.cozy)) {
            Button {
                clearAssetFocus()
                sessionState.pauseDayCyclePlayback()
                let payload = sessionState.stepDayCycle(by: -EepDayCycleLimits.defaultPlaybackStepFraction)
                onPreviewLocal(payload)
            } label: {
                Label(L10n.Shell.Ui.eepDayCycleStepBack.key, systemImage: "backward.frame.fill")
                    .linkpointFont(.caption)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("eep_daycycle_step_back")

            Button {
                clearAssetFocus()
                if let payload = sessionState.toggleDayCyclePlayback() {
                    onPreviewLocal(payload)
                }
            } label: {
                Label(
                    sessionState.isPlayingDayCycle
                        ? L10n.Shell.Ui.eepDayCyclePause.key
                        : L10n.Shell.Ui.eepDayCyclePlay.key,
                    systemImage: sessionState.isPlayingDayCycle ? "pause.fill" : "play.fill"
                )
                .linkpointFont(.caption)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("eep_daycycle_play_pause")

            Button {
                clearAssetFocus()
                sessionState.pauseDayCyclePlayback()
                let payload = sessionState.stepDayCycle(by: EepDayCycleLimits.defaultPlaybackStepFraction)
                onPreviewLocal(payload)
            } label: {
                Label(L10n.Shell.Ui.eepDayCycleStepForward.key, systemImage: "forward.frame.fill")
                    .linkpointFont(.caption)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("eep_daycycle_step_forward")
        }

        AccessibleLabeledSlider(
            label: L10n.Shell.Ui.timeOfDayScrub.localized(in: locale),
            value: Binding(
                get: { sessionState.draft.timeOfDayFraction },
                set: { next in
                    let payload = sessionState.updateDraftAndPreview { $0.updateTimeOfDayFraction(next) }
                    onPreviewLocal(payload)
                }
            ),
            range: EepRanges.unit,
            unit: .multiplier,
            formattedValueOverride: EepDraftState.formatCycleHour(sessionState.draft.timeOfDayFraction)
        )
        .accessibilityIdentifier("eep_day_scrub")

        AccessibleLabeledSlider(
            label: L10n.Shell.Ui.dayLength.localized(in: locale),
            value: Binding(
                get: { sessionState.draft.dayLengthHours },
                set: { next in
                    if let payload = sessionState.updateDayLengthHours(next) {
                        onPreviewLocal(payload)
                    }
                }
            ),
            range: EepRanges.dayLengthHours,
            unit: .integer,
            formattedValueOverride: AppLocalization.string(
                "shell.ui.eep_slider_day_length_hours",
                locale: locale,
                placeholders: ["hours": "\(Int(sessionState.draft.dayLengthHours.rounded()))"]
            )
        )
        .accessibilityIdentifier("eep_day_length")
    }

    private func dayCycleTimelineBar(
        trackKeyframes: [EepDayCycleKeyframe],
        selectedKeyframeId: String?
    ) -> some View {
        GeometryReader { geometry in
            let width = max(geometry.size.width, 1.0)
            let playheadX = CGFloat(EepRanges.clamp(sessionState.draft.timeOfDayFraction, to: EepRanges.unit)) * width

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.secondary.opacity(0.25))
                    .frame(height: 8)
                    .frame(maxWidth: .infinity)

                Rectangle()
                    .fill(theme.scheme.primary.color)
                    .frame(width: 2, height: 28)
                    .offset(x: min(max(playheadX - 1, 0), width - 2))

                ForEach(Array(trackKeyframes.enumerated()), id: \.element.id) { index, keyframe in
                    let isSelected = keyframe.id == selectedKeyframeId
                    let markerX = CGFloat(EepRanges.clamp(keyframe.timeFraction, to: EepRanges.unit)) * width
                    let clampedX = min(max(markerX - 22, 0), max(width - 44, 0))

                    Button {
                        clearAssetFocus()
                        if let payload = sessionState.selectDayCycleKeyframe(id: keyframe.id) {
                            onPreviewLocal(payload)
                        }
                    } label: {
                        Circle()
                            .fill(isSelected ? theme.scheme.primary.color : Color.primary.opacity(0.85))
                            .frame(width: isSelected ? 16 : 12, height: isSelected ? 16 : 12)
                            .overlay(
                                Circle()
                                    .stroke(theme.scheme.onPrimary.color, lineWidth: isSelected ? 2 : 1)
                            )
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.linkpointFocusableCircle)
                    .offset(x: clampedX)
                    .gesture(
                        DragGesture(
                            minimumDistance: 2,
                            coordinateSpace: .named("eep_daycycle_timeline_space")
                        )
                        .onChanged { value in
                            let fraction = Float(value.location.x / width)
                            if let payload = sessionState.moveDayCycleKeyframe(
                                id: keyframe.id,
                                to: fraction
                            ) {
                                onPreviewLocal(payload)
                            }
                        }
                    )
                    .accessibilityLabel(
                        L10n.Shell.Ui.eepDayCycleKeyframeMarkerA11y.formatted(
                            in: locale,
                            ["time": EepDraftState.formatCycleHour(keyframe.timeFraction)]
                        )
                    )
                    .accessibilityIdentifier("eep_keyframe_marker_\(index)")
                }
            }
            .coordinateSpace(name: "eep_daycycle_timeline_space")
            .frame(height: 44)
        }
        .frame(height: 44)
        .accessibilityIdentifier("eep_daycycle_timeline")
    }

    // MARK: - Shared Local Presets Section

    @ViewBuilder
    private var localPresetsSection: some View {
        VStack(alignment: .leading, spacing: theme.spacing(.cozy)) {
            ThemedSectionTitle(title: "Local Presets")

            HStack(alignment: .bottom, spacing: theme.spacing(.cozy)) {
                AccessibleLabeledField(
                    "Preset Name",
                    accessibilityLabel: "Preset name",
                    accessibilityIdentifier: "eep_asset_name_input"
                ) {
                    TextField(
                        L10n.Shell.Ui.presetName.key,
                        text: Binding(
                            get: { sessionState.draft.assetName },
                            set: { sessionState.draft.setAssetName($0) }
                        )
                    )
                    .textFieldStyle(.roundedBorder)
                    .linkpointFont(.body)
                    .focusEffectDisabled()
                    .focused($isAssetNameFocused)
                    .linkpointFocusRing(isFocused: isAssetNameFocused)
                    // Bevel per-field
                    // adoption (c1268): the
                    // EEP preset name field
                    // takes the s2066
                    // text-field bevel host
                    // (sunken, rimless),
                    // applied on the field
                    // control. Sixth
                    // plain-TextField census
                    // gap after the labeled
                    // census completed at
                    // 144 opt-in call sites
                    // (s2245 crash notes
                    // fifth; AO rename alert
                    // field deferred, system
                    // alert chrome). No
                    // disabled gate on this
                    // field (the save
                    // buttons' own gates are
                    // separate), so enabled
                    // is true; theme env
                    // already present in
                    // EepEditorDrawerView.
                    // The s2063 gate keeps
                    // non-skeuomorph packs
                    // unchanged (host nil
                    // on shipped packs,
                    // G-544-1); the overlay
                    // is decorative and
                    // hit-test-transparent,
                    // label, binding, style,
                    // font, focus and
                    // accessibility
                    // untouched.
                    .textFieldWellBevelHost(
                        enabled: true,
                        isRectangular: theme.layout.cornerSmall == 0,
                        cornerSmallPt: theme.layout.cornerSmall)
                }

                Button {
                    clearAssetFocus()
                    if let onSaveLocalPreset {
                        onSaveLocalPreset(sessionState.draft)
                    } else {
                        onSaveAsset(sessionState.draft)
                    }
                } label: {
                    Label(L10n.Shell.Ui.savePreset.key, systemImage: "square.and.arrow.down")
                        .linkpointFont(.callout)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .frame(minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .disabled(sessionState.isWorking)
                .accessibilityIdentifier("eep_save_preset_button")
            }

            Button {
                clearAssetFocus()
                onSaveAsset(sessionState.draft)
            } label: {
                Label(L10n.Shell.Ui.saveToInventory.key, systemImage: "tray.and.arrow.up")
                    .linkpointFont(.callout)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.bordered)
            .disabled(
                !sessionState.isConnected
                    || sessionState.isWorking
                    || !sessionState.supportsInventoryAssetUpload
            )
            .accessibilityIdentifier("eep_save_inventory_asset_button")

            HStack(spacing: theme.spacing(.compact)) {
                ForEach(EepSaveAssetTarget.allCases, id: \.self) { target in
                    ThemedHudChip(
                        label: target.label,
                        active: sessionState.draft.saveTarget == target,
                        selected: sessionState.draft.saveTarget == target,
                        accessibilityId: "eep_save_target_\(target.rawValue)",
                        onTap: {
                            sessionState.draft.saveTarget = target
                        }
                    )
                    .frame(maxWidth: .infinity)
                    .linkpointTouchTarget()
                }
            }

            if !savedPresets.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: theme.spacing(.compact)) {
                        ForEach(savedPresets) { preset in
                            HStack(spacing: theme.spacing(.micro)) {
                                Button {
                                    clearAssetFocus()
                                    onApplyPreset(preset)
                                } label: {
                                    HStack(spacing: theme.spacing(.micro)) {
                                        Text(preset.name)
                                            .linkpointFont(.footnote)
                                            .lineLimit(1)
                                        Text("· \(preset.target.label)")
                                            .linkpointFont(.caption2)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                    .linkpointTouchTarget()
                                }
                                .buttonStyle(.bordered)
                                .accessibilityLabel(L10n.Shell.Ui.applyPreset.formatted(in: locale, ["v1": "\(preset.target.label)", "v2": "\(preset.name)"]))
                                .accessibilityIdentifier("eep_preset_apply_\(preset.id)")

                                Button {
                                    clearAssetFocus()
                                    onDeletePreset(preset)
                                } label: {
                                    Image(systemName: "trash")
                                        .linkpointFont(.footnote)
                                        .linkpointTouchTarget()
                                }
                                .buttonStyle(.bordered)
                                .tint(theme.scheme.error.color)
                                .accessibilityLabel(L10n.Shell.Ui.deletePreset.formatted(in: locale, ["v1": "\(preset.name)"]))
                                .accessibilityIdentifier("eep_preset_delete_\(preset.id)")
                            }
                        }
                    }
                }
                .accessibilityIdentifier("eep_saved_presets_picker")
            }
        }
    }

    // MARK: - Status & Action Footer

    @ViewBuilder
    private var statusFeedback: some View {
        if sessionState.isWorking {
            AccessibleLoadingRow(AppLocalization.string("eep.syncing", locale: locale), font: .footnote)
        }
        if let error = sessionState.errorMessage {
            Text(error)
                .linkpointFont(.footnote)
                .foregroundStyle(theme.scheme.error.color)
                .accessibilityIdentifier("eep_error_message")
        }
        if let status = sessionState.localizedStatusMessage(in: locale) {
            Text(status)
                .linkpointFont(.footnote)
                .foregroundStyle(theme.scheme.primary.color)
                .accessibilityIdentifier("eep_status_message")
        }
    }

    private var actionFooter: some View {
        let minTouchHeight = CGFloat(EepSettingsPolicy.minTouchTargetPoints)
        return VStack(spacing: theme.spacing(.cozy)) {
            HStack(spacing: theme.spacing(.cozy)) {
                Button {
                    clearAssetFocus()
                    let decision = EepSettingsPolicy.applyDecision(
                        kind: .dayCycle,
                        target: .parcel(localID: 1),
                        rlvaCanSetEnvironmentBeforeFetch: sessionState.canApplyToParcel,
                        rlvaCanSetEnvironmentAfterFetch: sessionState.canApplyToParcel,
                        connected: sessionState.canApplyToParcel,
                        confirmed: false
                    )
                    if decision == .needsConfirmation,
                       let confirmation = sessionState.requestGridApply(.parcel) {
                        activeConfirmation = confirmation
                    }
                } label: {
                    Label(L10n.Shell.Ui.applyToParcel.key, systemImage: "mappin.and.ellipse")
                        .linkpointFont(.callout)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .frame(maxWidth: .infinity, minHeight: minTouchHeight)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!sessionState.canApplyToParcel)
                .accessibilityIdentifier("eep_apply_parcel")

                Button {
                    clearAssetFocus()
                    let decision = EepSettingsPolicy.applyDecision(
                        kind: .dayCycle,
                        target: .region,
                        rlvaCanSetEnvironmentBeforeFetch: sessionState.canApplyToRegion,
                        rlvaCanSetEnvironmentAfterFetch: sessionState.canApplyToRegion,
                        connected: sessionState.canApplyToRegion,
                        confirmed: false
                    )
                    if decision == .needsConfirmation,
                       let confirmation = sessionState.requestGridApply(.region) {
                        activeConfirmation = confirmation
                    }
                } label: {
                    Label(L10n.Shell.Ui.applyToRegion.key, systemImage: "globe")
                        .linkpointFont(.callout)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .frame(maxWidth: .infinity, minHeight: minTouchHeight)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!sessionState.canApplyToRegion)
                .accessibilityIdentifier("eep_apply_region")
            }

            if !sessionState.supportsParcelGridApply && !sessionState.supportsRegionGridApply {
                Text(LocalizedStringKey("eep.grid_apply_unavailable_note"))
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("eep_grid_apply_unavailable_note")
            }

            Button {
                clearAssetFocus()
                onRevert()
            } label: {
                Label(L10n.Shell.Ui.revert.key, systemImage: "arrow.counterclockwise")
                    .linkpointFont(.callout)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.bordered)
            .disabled(!sessionState.canRevert)
            .accessibilityIdentifier("eep_revert_local")
        }
    }

    // MARK: - Helpers

    private func eepSlider(
        label: String,
        value keyPath: WritableKeyPath<EepDraftState, Float>,
        range: ClosedRange<Float>,
        formatted: (Float) -> String,
        accessibilityId: String
    ) -> some View {
        let currentValue = sessionState.draft[keyPath: keyPath]
        return AccessibleLabeledSlider(
            label: label,
            value: Binding(
                get: { sessionState.draft[keyPath: keyPath] },
                set: { next in
                    let activeTab = sessionState.activeTab
                    let payload = sessionState.updateDraftAndPreview { draft in
                        draft[keyPath: keyPath] = EepRanges.clamp(next, to: range)
                        draft.syncSelectedKeyframeFromSliders(for: activeTab)
                    }
                    onPreviewLocal(payload)
                }
            ),
            range: range,
            unit: .multiplier,
            formattedValueOverride: formatted(currentValue)
        )
        .accessibilityIdentifier(accessibilityId)
    }

    private func clearAssetFocus() {
        isAssetNameFocused = false
        worldInput?.textInputFocused = false
    }

    private static func formatTwoDecimals(_ value: Float) -> String {
        String(format: "%.2f", value)
    }
}
