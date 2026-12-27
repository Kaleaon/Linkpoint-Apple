// Linkpoint for iOS — Accessibility settings (U-74).
//
// Each control persists immediately through
// `RenderingSettingsStore.applyAccessibilitySettings(_:)`
// (write-then-update: failed writes leave the stored value
// intact and surface a localized error banner). Pushed inside
// `UnifiedSettingsHubView` (`embeddedInNavigationStack: true`)
// and also presentable standalone as a sheet
// (`embeddedInNavigationStack: false`).
//
// Rows (Windows spec §2, iOS reading — see
// docs/ACCESSIBILITY-IOS.md for the decisions):
// - Text size: System / Large / Extra Large (LIVE;
//   multiplier applied on top of Dynamic Type — D-A11Y-1).
// - Colourblind preset: Off / Protanopia / Deuteranopia /
//   Tritanopia (LIVE; Okabe-Ito cue mapping — D-A11Y-2).
// - High contrast: LIVE toggle (boosts contrast across
//   every palette and also follows iOS Increase Contrast —
//   D-A11Y-3).
// - Reduce motion: LIVE toggle, UI half (D-A11Y-4).
// - Input remapping: navigation row directly to
//   `WorldInputSettingsView` (Controls) with live keyboard
//   and game controller rebinding.
// - Comfort field of view: active preset's fov in degrees
//   with an immediate action button to reset to Standard
//   (60°); Narrow is not offered until its value is pinned.
// - Live captions: handoff button to Apple system Live
//   Captions settings, never an in-app toggle (D-A11Y-5).
// - Screen reader: informational text, no toggle
//   (D-A11Y-6).
//
// Every control carries a localized VoiceOver label and a
// minimum 48 pt touch target.

import SwiftUI
#if canImport(UIKit)
    import UIKit
#endif

/// The Accessibility settings surface: persists each preference
/// immediately (write-then-update), routes Input Remapping
/// directly to `WorldInputSettingsView` (Controls), and resets
/// Comfort Field of View in one tap. Reached from Settings
/// (embedded) or from standalone sheets (pre-login / connected).
struct AccessibilitySettingsView: View {
    var embeddedInNavigationStack: Bool = false
    @Environment(CameraDirectorStore.self) private var cameraDirectorStore
    @Environment(RenderingSettingsStore.self) private var renderingSettingsStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.openURL) private var openURL

    private struct StatusFeedback: Equatable {
        let key: L10nKey
        let role: AccessibleStatusBannerRole
    }

    @State private var settingsFeedback: StatusFeedback?
    @State private var fovFeedback: StatusFeedback?

    /// The active camera preset's field of view in degrees
    /// (the row shows the stored `fov=` value — Windows
    /// spec §2.5).
    private var activeFovDegrees: Double {
        Double(cameraDirectorStore.cameraPresetSettings.activePreset().fovRadians) * 180.0 / Double.pi
    }

    /// Whether the active preset already sits at Standard
    /// (60°) — the reset button disables then.
    private var fovAlreadyStandard: Bool {
        abs(cameraDirectorStore.cameraPresetSettings.activePreset().fovRadians
            - CameraPresetValue.defaultFovRadians) < 0.001
    }

    private var textScaleBinding: Binding<AccessibilityTextScale> {
        Binding(
            get: { renderingSettingsStore.accessibilitySettings.textScale },
            set: { next in
                var updated = renderingSettingsStore.accessibilitySettings
                guard updated.textScale != next else { return }
                updated.textScale = next
                persistAccessibilitySettings(updated)
            }
        )
    }

    private var colourblindBinding: Binding<AccessibilityColourblindPreset> {
        Binding(
            get: { renderingSettingsStore.accessibilitySettings.colourblind },
            set: { next in
                var updated = renderingSettingsStore.accessibilitySettings
                guard updated.colourblind != next else { return }
                updated.colourblind = next
                persistAccessibilitySettings(updated)
            }
        )
    }

    private var highContrastBinding: Binding<Bool> {
        Binding(
            get: { renderingSettingsStore.accessibilitySettings.highContrast },
            set: { next in
                var updated = renderingSettingsStore.accessibilitySettings
                guard updated.highContrast != next else { return }
                updated.highContrast = next
                persistAccessibilitySettings(updated)
            }
        )
    }

    private var reduceMotionBinding: Binding<Bool> {
        Binding(
            get: { renderingSettingsStore.accessibilitySettings.reduceMotion },
            set: { next in
                var updated = renderingSettingsStore.accessibilitySettings
                guard updated.reduceMotion != next else { return }
                updated.reduceMotion = next
                persistAccessibilitySettings(updated)
            }
        )
    }

    private var liveCaptionsBinding: Binding<Bool> {
        Binding(
            get: { renderingSettingsStore.accessibilitySettings.captionsMode.isInAppEnabled },
            set: { next in
                var updated = renderingSettingsStore.accessibilitySettings
                let nextMode: AccessibilityCaptionsMode = next ? .onDevice : .off
                guard updated.captionsMode != nextMode else { return }
                updated.captionsMode = nextMode
                persistAccessibilitySettings(updated)
            }
        )
    }

    var body: some View {
        content
            .linkpointSheetChrome(
                title: L10n.Shell.Connected.accessibility,
                embeddedInNavigationStack: embeddedInNavigationStack
            )
    }

    private var content: some View {
        Form {
            if let settingsFeedback {
                Section {
                    // Mirror cycle 1158: ThemedInline
                    // adoption, accessibility settings
                    // feedback (first of two sites in
                    // this file, one per slice). The
                    // dynamic role (.status saved /
                    // .error save-failed) resolves via
                    // the adoption plan: neutral polite
                    // / error assertive, no bottom
                    // action; incumbent default font
                    // .footnote made explicit (host
                    // default is .subheadline); no
                    // identifier existed; FOV feedback
                    // sibling below untouched.
                    let settingsPlan =
                        ThemedInlineStatusBannerPolicy
                        .adoptionPlan(
                            for: settingsFeedback.role,
                            hasBottomAction: false)
                    ThemedInlineStatusBanner(
                        message:
                            settingsFeedback.key.localized(in: locale),
                        tone: settingsPlan.tone,
                        announcementOverride:
                            settingsPlan
                            .announcementOverride,
                        font: .footnote
                    )
                }
            }

            Section {
                Picker(L10n.Shell.Accessibility.textSize.key, selection: textScaleBinding) {
                    ForEach(AccessibilityTextScale.allCases, id: \.self) { scale in
                        Text(textScaleTitleKey(scale).key).tag(scale)
                    }
                }
                .frame(minHeight: 48)
                .accessibilityLabel(L10n.Shell.Accessibility.textSize.key)
                Text(AppLocalization.string("accessibility.text_size_note", locale: locale, placeholders: ["size": "\(effectiveSize(base: 16))"]))
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
            } header: {
                Text(L10n.Shell.Accessibility.textSize.key)
                    .accessibilityAddTraits(.isHeader)
            }

            Section {
                Picker(L10n.Shell.Accessibility.colourblindPreset.key, selection: colourblindBinding) {
                    ForEach(AccessibilityColourblindPreset.allCases, id: \.self) { preset in
                        Text(colourblindTitleKey(preset).key).tag(preset)
                    }
                }
                .frame(minHeight: 48)
                .accessibilityLabel(L10n.Shell.Accessibility.colourblindPreset.key)
                Text(L10n.Shell.Accessibility.oneOkabeItoCueMapping.key)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
            } header: {
                Text(L10n.Shell.Accessibility.colourblindPreset.key)
                    .accessibilityAddTraits(.isHeader)
            }

            Section {
                AccessibleSwitchRow(
                    title: L10n.Shell.Accessibility.highContrast.localized(in: locale),
                    isOn: highContrastBinding,
                    summary: L10n.Shell.Accessibility.highContrastThemeArrivesWith.localized(in: locale)
                )
                .frame(minHeight: 48)
            } header: {
                Text(L10n.Shell.Accessibility.highContrast.key)
                    .accessibilityAddTraits(.isHeader)
            }

            Section {
                AccessibleSwitchRow(
                    title: L10n.Shell.Accessibility.reduceMotion.localized(in: locale),
                    isOn: reduceMotionBinding,
                    summary: L10n.Shell.Accessibility.onUiTransitionsBecomeCrossfades.localized(in: locale)
                )
                .frame(minHeight: 48)
            } header: {
                Text(L10n.Shell.Accessibility.reduceMotion.key)
                    .accessibilityAddTraits(.isHeader)
            }

            Section {
                NavigationLink {
                    WorldInputSettingsView(
                        controller: renderingSettingsStore.worldInputController,
                        onChange: { next in
                            _ = renderingSettingsStore.applyWorldInputConfig(next)
                        },
                        onControlStyleChange: { next in
                            renderingSettingsStore.setMovementControlStyle(next)
                        }
                    )
                } label: {
                    Text(L10n.Shell.Accessibility.remapKeysAndButtons.key)
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                }
                .accessibilityLabel(L10n.Shell.Accessibility.remapKeysAndButtonsA11y.key)
                .accessibilityHint(L10n.Shell.Accessibility.inputRemappingControlsNote.key)
                Text(L10n.Shell.Accessibility.inputRemappingControlsNote.key)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
            } header: {
                Text(L10n.Shell.Accessibility.inputRemapping.key)
                    .accessibilityAddTraits(.isHeader)
            }

            Section {
                Text(AppLocalization.string("accessibility.active_preset_fov", locale: locale, placeholders: ["preset": cameraDirectorStore.cameraPresetSettings.activePreset().name, "fov": String(format: "%.1f", activeFovDegrees)]))
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                Button(L10n.Shell.Accessibility.resetFovToStandard.key) {
                    resetComfortFovToStandard()
                }
                .buttonStyle(.bordered)
                .frame(minHeight: 48)
                .disabled(fovAlreadyStandard)
                .accessibilityLabel(L10n.Shell.Accessibility.resetFovToStandardA11y.key)
                Text(L10n.Shell.Accessibility.standardIsTheOfficial60.key)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                if let fovFeedback {
                    // Session 2085: ThemedInline
                    // adoption, FOV feedback (last
                    // site in this file). Dynamic
                    // role (.status applied/offline/
                    // already/no-account, .error
                    // save-failed) resolves via the
                    // adoption plan: neutral polite
                    // / error assertive, no bottom
                    // action; incumbent default
                    // font .footnote made explicit
                    // (host default is
                    // .subheadline); no identifier
                    // existed.
                    let fovPlan =
                        ThemedInlineStatusBannerPolicy
                        .adoptionPlan(
                            for: fovFeedback.role,
                            hasBottomAction: false)
                    ThemedInlineStatusBanner(
                        message:
                            fovFeedback.key.localized(in: locale),
                        tone: fovPlan.tone,
                        announcementOverride:
                            fovPlan
                            .announcementOverride,
                        font: .footnote
                    )
                }
            } header: {
                Text(L10n.Shell.Accessibility.comfortFieldOfView.key)
                    .accessibilityAddTraits(.isHeader)
            }

            Section {
                AccessibleSwitchRow(
                    title: L10n.Shell.Voice.liveCaptionsTitle.localized(in: locale),
                    isOn: liveCaptionsBinding,
                    summary: L10n.Shell.Voice.liveCaptionsSubtitle.localized(in: locale)
                )
                .frame(minHeight: 48)
                .accessibilityIdentifier("accessibility_live_captions_toggle")
                Text(L10n.Shell.Accessibility.liveCaptionsAppleNote.key)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                Button {
                    openSystemLiveCaptionsSettings()
                } label: {
                    Label(L10n.Shell.Accessibility.openLiveCaptionsSettings.key, systemImage: "captions.bubble")
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                }
                .accessibilityLabel(L10n.Shell.Accessibility.openLiveCaptionsSettings.key)
                .accessibilityHint(L10n.Shell.Accessibility.openLiveCaptionsSettingsHint.key)
                .accessibilityIdentifier("accessibility_open_live_captions_button")
            } header: {
                Text(L10n.Shell.Accessibility.liveCaptions.key)
                    .accessibilityAddTraits(.isHeader)
            }

            Section {
                Text(L10n.Shell.Accessibility.screenReaderVoiceoverReadsNative.key)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
            } header: {
                Text(L10n.Shell.Accessibility.screenReader.key)
                    .accessibilityAddTraits(.isHeader)
            }

            Section {
                Text(L10n.Shell.Accessibility.savedForThisAccountThe.key)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
    }

    /// Persist a preference change immediately using write-then-update:
    /// if the disk write fails, `renderingSettingsStore.accessibilitySettings`
    /// keeps the prior saved value and an error banner is shown.
    private func persistAccessibilitySettings(_ next: AccessibilitySettingsValue) {
        switch renderingSettingsStore.applyAccessibilitySettings(next) {
        case .saved:
            settingsFeedback = StatusFeedback(
                key: L10n.Shell.Accessibility.statusSaved,
                role: .status
            )
        case .saveFailed:
            settingsFeedback = StatusFeedback(
                key: L10n.Shell.Accessibility.statusSaveFailed,
                role: .error
            )
        }
    }

    /// Reset the active camera preset's field of view to Standard (60°)
    /// immediately through `CameraDirectorStore`.
    private func resetComfortFovToStandard() {
        switch cameraDirectorStore.applyComfortFovStandard() {
        case .applied:
            fovFeedback = StatusFeedback(
                key: L10n.Shell.Accessibility.fovStatusApplied,
                role: .status
            )
        case .savedOffline:
            fovFeedback = StatusFeedback(
                key: L10n.Shell.Accessibility.fovStatusSavedOffline,
                role: .status
            )
        case .alreadyStandard:
            fovFeedback = StatusFeedback(
                key: L10n.Shell.Accessibility.fovStatusAlreadyStandard,
                role: .status
            )
        case .noAccount:
            fovFeedback = StatusFeedback(
                key: L10n.Shell.Accessibility.fovStatusNoAccount,
                role: .status
            )
        case .saveFailed:
            fovFeedback = StatusFeedback(
                key: L10n.Shell.Accessibility.fovStatusSaveFailed,
                role: .error
            )
        }
    }

    private func textScaleTitleKey(_ scale: AccessibilityTextScale) -> L10nKey {
        switch scale {
        case .system: return L10n.Shell.Accessibility.textScaleSystem
        case .large: return L10n.Shell.Accessibility.textScaleLarge
        case .extraLarge: return L10n.Shell.Accessibility.textScaleExtraLarge
        }
    }

    private func colourblindTitleKey(_ preset: AccessibilityColourblindPreset) -> L10nKey {
        switch preset {
        case .off: return L10n.Shell.Accessibility.colourblindOff
        case .protan: return L10n.Shell.Accessibility.colourblindProtan
        case .deutan: return L10n.Shell.Accessibility.colourblindDeutan
        case .tritan: return L10n.Shell.Accessibility.colourblindTritan
        }
    }

    /// The effective size of a base point size at the
    /// active text scale (T2/T3: 16 pt → 20.0 / 24.0 pt).
    /// One decimal, like the spec's computed vectors.
    private func effectiveSize(base: Double) -> String {
        String(format: "%.1f", base * renderingSettingsStore.accessibilitySettings.textScale.multiplier)
    }

    /// Opens the platform's system Accessibility / Live Captions settings.
    private func openSystemLiveCaptionsSettings() {
        #if os(macOS)
            if let url = URL(string: "x-apple.systempreferences:com.apple.Accessibility-Settings.extension?Captioning") {
                openURL(url)
            }
        #elseif canImport(UIKit)
            if let url = URL(string: UIApplication.openSettingsURLString) {
                openURL(url)
            }
        #endif
    }
}
