// Linkpoint — Shared SwiftUI optics, exposure/tone mapping, sun position,
// depth-of-field, and local studio light controls used across Docked Photo Tools
// and iOS/macOS Snapshot Preview quick look.

import Foundation
import SwiftUI

// MARK: - Thermal Resolution Helper

@MainActor
func resolvedPhotoToolsThermalResolution(
    for cameraDirectorStore: CameraDirectorStore
) -> CinematicLookThermalResolution {
    cameraDirectorStore.resolvedCinematicLook.applyingThermalPolicy(
        tier: ThermalHeadroomPolicy.tier(thermalState: ProcessInfo.processInfo.thermalState),
        batterySaverEnabled: ProcessInfo.processInfo.isLowPowerModeEnabled
    )
}

// MARK: - Accessibility Identifier Bundles

struct CameraOpticsControlIdentifiers {
    let fovSlider: String
    let resetButton: String

    init(
        fovSlider: String,
        resetButton: String
    ) {
        self.fovSlider = fovSlider
        self.resetButton = resetButton
    }
}

struct ExposureToneMappingControlIdentifiers {
    let exposureSlider: String
    let toneMapperPicker: String
    let resetButton: String

    init(
        exposureSlider: String,
        toneMapperPicker: String,
        resetButton: String
    ) {
        self.exposureSlider = exposureSlider
        self.toneMapperPicker = toneMapperPicker
        self.resetButton = resetButton
    }
}

struct SunPositionControlIdentifiers {
    let azimuthSlider: String
    let elevationSlider: String
    let revertButton: String

    init(
        azimuthSlider: String,
        elevationSlider: String,
        revertButton: String
    ) {
        self.azimuthSlider = azimuthSlider
        self.elevationSlider = elevationSlider
        self.revertButton = revertButton
    }
}

struct DepthOfFieldControlIdentifiers {
    let toggle: String
    let thermalNotice: String?
    let focusModePrefix: String?
    let focusLockButton: String?
    let liveFocusReadout: String?
    let focusSlider: String
    let fStopSlider: String

    init(
        toggle: String,
        thermalNotice: String? = nil,
        focusModePrefix: String? = nil,
        focusLockButton: String? = nil,
        liveFocusReadout: String? = nil,
        focusSlider: String,
        fStopSlider: String
    ) {
        self.toggle = toggle
        self.thermalNotice = thermalNotice
        self.focusModePrefix = focusModePrefix
        self.focusLockButton = focusLockButton
        self.liveFocusReadout = liveFocusReadout
        self.focusSlider = focusSlider
        self.fStopSlider = fStopSlider
    }
}

struct StudioLightControlIdentifiers {
    let toggle: String
    let intensitySlider: String?
    let temperatureSlider: String?
    let presetPrefix: String?

    init(
        toggle: String,
        intensitySlider: String? = nil,
        temperatureSlider: String? = nil,
        presetPrefix: String? = nil
    ) {
        self.toggle = toggle
        self.intensitySlider = intensitySlider
        self.temperatureSlider = temperatureSlider
        self.presetPrefix = presetPrefix
    }
}

// MARK: - Shared Camera Optics Controls

struct CameraOpticsControlsContent: View {
    @Environment(\.locale) private var locale
    @Environment(CameraDirectorStore.self) private var cameraDirectorStore

    let identifiers: CameraOpticsControlIdentifiers
    var minTouchTarget: CGFloat?

    private var effectiveTouchTarget: CGFloat {
        max(minTouchTarget ?? AccessibleControlsDefaults.minControlRowHeight, AccessibleControlsDefaults.minControlRowHeight)
    }

    var body: some View {
        AccessibleLabeledSlider(
            label: L10n.Shell.Camera.fieldOfView.localized(in: locale),
            value: Binding<Float>(
                get: { cameraDirectorStore.effectiveLiveFovDegrees },
                set: { next in
                    cameraDirectorStore.setLiveFovDegrees(next)
                }
            ),
            range: CameraDirectorStore.liveFovDegreesRange,
            unit: .degrees,
            accessibilityIdentifier: identifiers.fovSlider
        )

        Button {
            cameraDirectorStore.resetLiveFovDegrees()
        } label: {
            Label(L10n.Shell.Docked.photoToolsOpticsReset.key, systemImage: "arrow.counterclockwise")
                .frame(maxWidth: .infinity, minHeight: effectiveTouchTarget, alignment: .leading)
        }
        .disabled(cameraDirectorStore.liveFovOverrideDegrees == nil)
        .accessibilityIdentifier(identifiers.resetButton)
    }
}

// MARK: - Shared Exposure & Tone Mapping Controls

struct ExposureToneMappingControlsContent: View {
    @Environment(\.locale) private var locale
    @Environment(CameraDirectorStore.self) private var cameraDirectorStore

    let identifiers: ExposureToneMappingControlIdentifiers
    var minTouchTarget: CGFloat?

    private var effectiveTouchTarget: CGFloat {
        max(minTouchTarget ?? AccessibleControlsDefaults.minControlRowHeight, AccessibleControlsDefaults.minControlRowHeight)
    }

    var body: some View {
        AccessibleLabeledSlider(
            label: L10n.Shell.Docked.photoToolsExposure.localized(in: locale),
            value: Binding<Double>(
                get: { cameraDirectorStore.cinematicLookState.exposure },
                set: { next in
                    var updated = cameraDirectorStore.cinematicLookState
                    updated.exposure = next
                    cameraDirectorStore.updateCinematicLook(updated)
                }
            ),
            range: -2.5 ... 2.5,
            accessibilityIdentifier: identifiers.exposureSlider,
            formatValue: { value in
                if abs(value) < 0.005 {
                    return "0.00 EV"
                }
                return String(format: "%+.2f EV", locale: Locale(identifier: "en_US"), value)
            }
        )

        Picker(
            L10n.Shell.Docked.photoToolsToneMapper.localized(in: locale),
            selection: Binding<ToneMapperCurve>(
                get: { cameraDirectorStore.cinematicLookState.toneMapper },
                set: { next in
                    var updated = cameraDirectorStore.cinematicLookState
                    updated.toneMapper = next
                    cameraDirectorStore.updateCinematicLook(updated)
                }
            )
        ) {
            ForEach(ToneMapperCurve.allCases, id: \.self) { curve in
                Text(curve.label)
                    .tag(curve)
            }
        }
        .frame(minHeight: effectiveTouchTarget)
        .accessibilityIdentifier(identifiers.toneMapperPicker)

        Button {
            cameraDirectorStore.resetCinematicLook()
        } label: {
            Label(L10n.Shell.Docked.photoToolsGradingReset.key, systemImage: "arrow.counterclockwise")
                .frame(maxWidth: .infinity, minHeight: effectiveTouchTarget, alignment: .leading)
        }
        .disabled(cameraDirectorStore.cinematicLookState == CinematicLookState())
        .accessibilityIdentifier(identifiers.resetButton)
    }
}

// MARK: - Shared Sun Position Controls

struct SunPositionControlsContent: View {
    @Environment(\.locale) private var locale
    @Environment(RenderingSettingsStore.self) private var renderingSettingsStore

    let identifiers: SunPositionControlIdentifiers
    var minTouchTarget: CGFloat?
    var onRevert: (() -> Void)?

    private var effectiveTouchTarget: CGFloat {
        max(minTouchTarget ?? AccessibleControlsDefaults.minControlRowHeight, AccessibleControlsDefaults.minControlRowHeight)
    }

    private var hasActiveLocalSkyOverride: Bool {
        renderingSettingsStore.eepLocalPreview != nil
            || renderingSettingsStore.quickPrefsSkyPreset != .region
    }

    var body: some View {
        AccessibleLabeledSlider(
            label: L10n.Shell.Ui.eepSliderSunAzimuth.localized(in: locale),
            value: Binding<Float>(
                get: { renderingSettingsStore.resolvedEepSkyState.sunAzimuthDegrees },
                set: { next in
                    renderingSettingsStore.updateLocalSunPreview(azimuthDegrees: next)
                }
            ),
            range: EepRanges.sunAzimuth,
            unit: .degrees,
            accessibilityIdentifier: identifiers.azimuthSlider
        )

        AccessibleLabeledSlider(
            label: L10n.Shell.Ui.eepSliderSunElevation.localized(in: locale),
            value: Binding<Float>(
                get: { renderingSettingsStore.resolvedEepSkyState.sunElevationDegrees },
                set: { next in
                    renderingSettingsStore.updateLocalSunPreview(elevationDegrees: next)
                }
            ),
            range: EepRanges.sunElevation,
            unit: .degrees,
            accessibilityIdentifier: identifiers.elevationSlider
        )

        Button {
            if let onRevert {
                onRevert()
            } else {
                renderingSettingsStore.applyQuickSkyPreset(.region)
            }
        } label: {
            Label(L10n.Shell.Docked.photoToolsSunRevert.key, systemImage: "arrow.counterclockwise")
                .frame(maxWidth: .infinity, minHeight: effectiveTouchTarget, alignment: .leading)
        }
        .disabled(!hasActiveLocalSkyOverride)
        .accessibilityIdentifier(identifiers.revertButton)
    }
}

// MARK: - Shared Depth of Field Controls

struct DepthOfFieldControlsContent: View {
    @Environment(\.locale) private var locale
    @Environment(CameraDirectorStore.self) private var cameraDirectorStore
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointHighContrast) private var highContrast
    @Environment(\.linkpointColourblindPreset) private var colourblindPreset

    let identifiers: DepthOfFieldControlIdentifiers
    var minTouchTarget: CGFloat?
    var thermalNoticeFont: LinkpointTextStyle = .footnote
    var thermalNoticeMinHeight: CGFloat?
    var showThermalNotice: Bool = true

    var body: some View {
        let lookState = cameraDirectorStore.cinematicLookState
        let displayedFocusMeters = lookState.dofFocusMode == .auto
            ? cameraDirectorStore.liveDofFocusDistanceMeters
            : lookState.focusDistanceMeters
        let isLocked = lookState.dofFocusMode == .locked

        AccessibleSwitchRow(
            title: L10n.Shell.Docked.photoToolsDofTitle.localized(in: locale),
            isOn: Binding(
                get: { lookState.depthOfFieldEnabled },
                set: { next in
                    var updated = cameraDirectorStore.cinematicLookState
                    updated.depthOfFieldEnabled = next
                    cameraDirectorStore.updateCinematicLook(updated)
                }
            ),
            accessibilityIdentifier: identifiers.toggle
        )
        .frame(minHeight: minTouchTarget)

        if showThermalNotice,
           resolvedPhotoToolsThermalResolution(for: cameraDirectorStore).depthOfFieldThermalCapped {
            thermalNoticeRow
        }

        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(DofFocusMode.allCases) { mode in
                    AccessibleFilterChip(
                        label: focusModeLabel(for: mode),
                        isSelected: lookState.dofFocusMode == mode
                    ) {
                        cameraDirectorStore.setDofFocusMode(mode)
                    }
                    .disabled(!lookState.depthOfFieldEnabled)
                    .accessibilityIdentifier("\(identifiers.focusModePrefix ?? "")\(mode.rawValue)")
                }
            }
            .padding(.vertical, 2)
        }

        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.Shell.Docked.photoToolsDofLiveFocus.key)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
                Text(String(format: "%.1f m", locale: Locale(identifier: "en_US"), displayedFocusMeters))
                    .linkpointFont(.subheadline)
                    .fontWeight(.semibold)
                    .accessibilityIdentifier(identifiers.liveFocusReadout ?? "")
            }
            Spacer()
            Button {
                cameraDirectorStore.toggleDofFocusLock()
            } label: {
                Label(
                    isLocked
                        ? L10n.Shell.Docked.photoToolsDofFocusUnlock.localized(in: locale)
                        : L10n.Shell.Docked.photoToolsDofFocusLock.localized(in: locale),
                    systemImage: isLocked ? "lock.fill" : "lock.open"
                )
                .linkpointFont(.subheadline)
                .padding(.horizontal, 12)
                .frame(minHeight: minTouchTarget)
            }
            .buttonStyle(.bordered)
            .tint(isLocked ? .accentColor : .secondary)
            .disabled(!lookState.depthOfFieldEnabled)
            .accessibilityIdentifier(identifiers.focusLockButton ?? "")
        }

        AccessibleLabeledSlider(
            label: L10n.Shell.Docked.photoToolsDofFocusDistance.localized(in: locale),
            value: Binding(
                get: {
                    cameraDirectorStore.cinematicLookState.dofFocusMode == .auto
                        ? cameraDirectorStore.liveDofFocusDistanceMeters
                        : cameraDirectorStore.cinematicLookState.focusDistanceMeters
                },
                set: { next in
                    cameraDirectorStore.setManualDofFocusDistance(next)
                }
            ),
            range: CinematicLookState.minFocusDistanceMeters ... CinematicLookState.maxFocusDistanceMeters,
            unit: .meters,
            enabled: lookState.depthOfFieldEnabled,
            accessibilityIdentifier: identifiers.focusSlider
        )

        AccessibleLabeledSlider(
            label: L10n.Shell.Docked.photoToolsDofAperture.localized(in: locale),
            value: Binding(
                get: { cameraDirectorStore.cinematicLookState.fStop },
                set: { next in
                    var updated = cameraDirectorStore.cinematicLookState
                    updated.fStop = next
                    cameraDirectorStore.updateCinematicLook(updated)
                }
            ),
            range: 1.4 ... 16.0,
            enabled: lookState.depthOfFieldEnabled,
            accessibilityIdentifier: identifiers.fStopSlider,
            formatValue: { value in
                String(format: "f/%.1f", locale: Locale(identifier: "en_US"), value)
            }
        )
    }

    private func focusModeLabel(for mode: DofFocusMode) -> String {
        switch mode {
        case .auto:
            return L10n.Shell.Docked.photoToolsDofModeAuto.localized(in: locale)
        case .locked:
            return L10n.Shell.Docked.photoToolsDofModeLocked.localized(in: locale)
        case .manual:
            return L10n.Shell.Docked.photoToolsDofModeManual.localized(in: locale)
        }
    }

    @ViewBuilder
    private var thermalNoticeRow: some View {
        let content = HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(theme.statusChromeColor(.warning, colourblindPreset: colourblindPreset, highContrast: highContrast))
                .accessibilityHidden(true)
            Text(L10n.Shell.Docked.photoToolsDofThermalNotice.key)
                .linkpointFont(thermalNoticeFont)
                .foregroundStyle(.secondary)
        }
        if let thermalNoticeMinHeight {
            content
                .frame(minHeight: thermalNoticeMinHeight, alignment: .leading)
                .accessibilityIdentifier(identifiers.thermalNotice ?? "")
        } else {
            content
                .accessibilityIdentifier(identifiers.thermalNotice ?? "")
        }
    }
}

// MARK: - Shared Studio Light Controls

struct StudioLightControlsContent: View {
    @Environment(\.locale) private var locale
    @Environment(CameraDirectorStore.self) private var cameraDirectorStore

    let identifiers: StudioLightControlIdentifiers
    let studioLightToggleTitle: L10nKey
    var studioLightToggleSummary: L10nKey?
    var minTouchTarget: CGFloat?
    var showStudioLightDetails: Bool = true

    var body: some View {
        let studioLight = cameraDirectorStore.studioLightState

        AccessibleSwitchRow(
            title: studioLightToggleTitle.localized(in: locale),
            isOn: Binding(
                get: { studioLight.enabled },
                set: { next in
                    var updated = cameraDirectorStore.studioLightState
                    updated.enabled = next
                    cameraDirectorStore.updateStudioLight(updated)
                }
            ),
            summary: studioLightToggleSummary?.localized(in: locale),
            accessibilityIdentifier: identifiers.toggle
        )
        .frame(minHeight: minTouchTarget)

        if showStudioLightDetails {
            AccessibleLabeledSlider(
                label: L10n.Shell.Docked.photoToolsStudioLightIntensity.localized(in: locale),
                value: Binding(
                    get: { cameraDirectorStore.studioLightState.intensity },
                    set: { next in
                        var updated = cameraDirectorStore.studioLightState
                        updated.intensity = next
                        cameraDirectorStore.updateStudioLight(updated)
                    }
                ),
                range: StudioLightState.minIntensity ... StudioLightState.maxIntensity,
                unit: .multiplier,
                enabled: studioLight.enabled,
                accessibilityIdentifier: identifiers.intensitySlider
            )

            AccessibleLabeledSlider(
                label: L10n.Shell.Docked.photoToolsStudioLightColorTemp.localized(in: locale),
                value: Binding(
                    get: { cameraDirectorStore.studioLightState.colorTemperatureKelvin },
                    set: { next in
                        var updated = cameraDirectorStore.studioLightState
                        updated.colorTemperatureKelvin = next
                        cameraDirectorStore.updateStudioLight(updated)
                    }
                ),
                range: StudioLightState.minTemperatureKelvin ... StudioLightState.maxTemperatureKelvin,
                enabled: studioLight.enabled,
                accessibilityIdentifier: identifiers.temperatureSlider,
                formatValue: { value in
                    "\(Int(value.rounded())) K"
                }
            )

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(StudioLightPlacementPreset.allCases) { preset in
                        AccessibleFilterChip(
                            label: preset.label,
                            isSelected: studioLight.placement == preset,
                            minHeight: minTouchTarget
                        ) {
                            var updated = cameraDirectorStore.studioLightState
                            updated.placement = preset
                            cameraDirectorStore.updateStudioLight(updated)
                        }
                        .disabled(!studioLight.enabled)
                        .accessibilityIdentifier("\(identifiers.presetPrefix ?? "")\(preset.rawValue)")
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }
}
