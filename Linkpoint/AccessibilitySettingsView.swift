// Linkpoint for iOS — Accessibility sheet (U-74, mirror
// cycle 43).
//
// The Settings ACCESSIBILITY section in iOS parameters:
// the M2 rows of the Windows reference spec §2, staged
// behind the section's own APPLY button (the D-LANG-3
// pattern — nothing is written until Apply), in its own
// sheet — there is no unified Settings screen in the iOS
// shell yet (session 361 F361.10), so this section lives
// as its own sheet, the same pattern as Language /
// Privacy / Camera / Text Mode.
//
// Rows (Windows spec §2, iOS reading — see
// docs/ACCESSIBILITY-IOS.md for the decisions):
// - Text size: System / Large / Extra Large (LIVE as
//   editor; the multiplier is stored + defined —
//   D-A11Y-1; app-wide rendering adoption is O-U74-IOS-1).
// - Colourblind preset: Off / Protanopia / Deuteranopia /
//   Tritanopia (LIVE as editor; the cue resolver is tested
//   — D-A11Y-2; no M2 cue host exists on iOS yet).
// - High contrast: visible-but-DISABLED with the honest
//   line; no file is written while disabled (D-A11Y-3).
// - Reduce motion: LIVE toggle, UI half (D-A11Y-4).
// - Input remapping: navigation row to the remap editor
//   (table + hold↔toggle LIVE; rebind capture pending the
//   input path — D-A11Y-8).
// - Comfort field of view: the active preset's fov in
//   degrees + reset to Standard (60°) on Apply (D-A11Y-7);
//   Narrow is not offered until its value is pinned.
// - Live captions: honest-unavailable text, never a toggle
//   (D-A11Y-5).
// - Screen reader: informational text, no toggle
//   (D-A11Y-6).
//
// Every control carries a VoiceOver label (T20 audit).
// No session push in v1 (D-A11Y-10) — the status line
// says so instead of pretending the grid was told.
//
// UNVERIFIED-ON-APPLE: no Xcode compile here.

import SwiftUI
#if canImport(UIKit)
    import UIKit
#endif

/// The Accessibility sheet: the U-74 rows, staged behind
/// the section's own Apply button. Reached from the
/// connected view's Accessibility button (post-login) and
/// from the login screen's Accessibility button (pre-login
/// — the per-account file needs the remembered account, or
/// the value is held pending for the next login).
struct AccessibilitySettingsView: View {
    var embeddedInNavigationStack: Bool = false
    @Environment(CameraDirectorStore.self) private var cameraDirectorStore
    @Environment(RenderingSettingsStore.self) private var renderingSettingsStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.openURL) private var openURL

    /// Staged values — what Apply will save. Seeded from
    /// the bridge on appear and whenever the saved
    /// settings change; edits here touch nothing until
    /// Apply.
    @State private var stagedTextScale: AccessibilityTextScale = .system
    @State private var stagedColourblind: AccessibilityColourblindPreset = .off
    @State private var stagedHighContrast = false
    @State private var stagedReduceMotion = false
    /// Whether Apply resets the active preset's field of
    /// view to Standard (60°). Staged, not immediate.
    @State private var stagedResetFovToStandard = false
    /// The transient Apply status line, or nil before the
    /// first Apply. A failed write reports here and the
    /// session value is unchanged.
    @State private var statusLine: String?
    @State private var statusIsError = false

    /// True when the staged values differ from the saved
    /// settings, or a field-of-view reset is staged — the
    /// only state in which Apply does work. Disabled
    /// otherwise: an unchanged Apply would rewrite the
    /// same file for nothing.
    private var hasStagedChange: Bool {
        stagedTextScale != renderingSettingsStore.accessibilitySettings.textScale
            || stagedColourblind != renderingSettingsStore.accessibilitySettings.colourblind
            || stagedHighContrast != renderingSettingsStore.accessibilitySettings.highContrast
            || stagedReduceMotion != renderingSettingsStore.accessibilitySettings.reduceMotion
            || stagedResetFovToStandard
    }

    /// The active camera preset's field of view in degrees
    /// (the row shows the stored `fov=` value — Windows
    /// spec §2.5).
    private var activeFovDegrees: Double {
        Double(cameraDirectorStore.cameraPresetSettings.activePreset().fovRadians) * 180.0 / Double.pi
    }

    /// Whether the active preset already sits at Standard
    /// (60°) — the reset button stages nothing then.
    private var fovAlreadyStandard: Bool {
        abs(cameraDirectorStore.cameraPresetSettings.activePreset().fovRadians
            - CameraPresetValue.defaultFovRadians) < 0.001
    }

    var body: some View {
        if embeddedInNavigationStack {
            content
        } else {
            NavigationStack {
                content
            }
        }
    }

    private var content: some View {
        Form {
            Section {
                Picker(L10n.Shell.Accessibility.textSize.key, selection: $stagedTextScale) {
                    ForEach(AccessibilityTextScale.allCases, id: \.self) { scale in
                        Text(scale.displayName).tag(scale)
                    }
                }
                .accessibilityLabel(L10n.Shell.Accessibility.textSize.key)
                Text(AppLocalization.string("accessibility.text_size_note", locale: locale, placeholders: ["size": "\(effectiveSize(base: 16))"]))
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
            } header: {
                Text(L10n.Shell.Accessibility.textSize.key)
                    .accessibilityAddTraits(.isHeader)
            }

            Section {
                Picker(L10n.Shell.Accessibility.colourblindPreset.key, selection: $stagedColourblind) {
                    ForEach(AccessibilityColourblindPreset.allCases, id: \.self) { preset in
                        Text(preset.displayName).tag(preset)
                    }
                }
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
                    isOn: $stagedHighContrast,
                    summary: L10n.Shell.Accessibility.highContrastThemeArrivesWith.localized(in: locale)
                )
            } header: {
                Text(L10n.Shell.Accessibility.highContrast.key)
                    .accessibilityAddTraits(.isHeader)
            }

            Section {
                AccessibleSwitchRow(
                    title: L10n.Shell.Accessibility.reduceMotion.localized(in: locale),
                    isOn: $stagedReduceMotion,
                    summary: L10n.Shell.Accessibility.onUiTransitionsBecomeCrossfades.localized(in: locale)
                )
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
                    Text("Controls & Keybindings")
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                }
                .accessibilityLabel("Controls and keybindings")
                .accessibilityHint("Opens live keyboard and game controller remapping with Hold or Toggle movement controls.")
                Text("Customize keyboard chords, game controller bindings, and Hold or Toggle movement latching.")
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
                AccessibleSwitchRow(
                    title: L10n.Shell.Accessibility.resetToStandard60On.localized(in: locale),
                    isOn: $stagedResetFovToStandard,
                    summary: L10n.Shell.Accessibility.standardIsTheOfficial60.localized(in: locale),
                    enabled: !fovAlreadyStandard,
                    accessibilityLabelOverride: "Reset field of view to Standard on Apply"
                )
            } header: {
                Text(L10n.Shell.Accessibility.comfortFieldOfView.key)
                    .accessibilityAddTraits(.isHeader)
            }

            Section {
                Text("Linkpoint spatial voice works with Apple system Live Captions. Enable Live Captions in system Accessibility settings to caption voice chat automatically.")
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                Button {
                    openSystemLiveCaptionsSettings()
                } label: {
                    Label("Open Apple Live Captions Settings", systemImage: "captions.bubble")
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                }
                .accessibilityLabel("Open Apple Live Captions Settings")
                .accessibilityHint("Opens system Accessibility settings where Apple Live Captions can be enabled.")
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
                // APPLY (D-LANG-3 pattern): the section's
                // own button, never piggybacked on any SAVE
                // CHANGES. The pickers + toggles above are
                // staged until here.
                Button(L10n.Shell.Common.apply.key) {
                    applyStaged()
                }
                .buttonStyle(.borderedProminent)
                .disabled(!hasStagedChange)
                .accessibilityLabel("Apply accessibility settings")
                Text(L10n.Shell.Accessibility.savedForThisAccountThe.key)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                if let statusLine {
                    AccessibleStatusBanner(statusLine, role: statusIsError ? .error : .status)
                }
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .navigationTitle(L10n.Shell.Connected.accessibility.key)
        .toolbar {
            if !embeddedInNavigationStack {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.Shell.Common.done.key) { dismiss() }
                }
            }
        }
        .onAppear {
            seedStaged()
        }
        .onChange(of: renderingSettingsStore.accessibilitySettings) { _, _ in
            seedStaged()
        }
    }

    /// Seed the staged values from the saved settings — on
    /// appear, and whenever the saved settings change (an
    /// Apply, a login load). Staging never overwrites the
    /// saved value; it only follows it. The field-of-view
    /// reset is never seeded — it is a one-shot staged
    /// action, cleared by Apply.
    private func seedStaged() {
        stagedTextScale = renderingSettingsStore.accessibilitySettings.textScale
        stagedColourblind = renderingSettingsStore.accessibilitySettings.colourblind
        stagedHighContrast = renderingSettingsStore.accessibilitySettings.highContrast
        stagedReduceMotion = renderingSettingsStore.accessibilitySettings.reduceMotion
    }

    /// Apply the staged values: write-then-update through
    /// the bridge (the file persists FIRST; a failed write
    /// stops before the session value changes). The
    /// field-of-view reset rides the same Apply through
    /// the existing camera path.
    private func applyStaged() {
        let staged = AccessibilitySettingsValue(
            textScale: stagedTextScale,
            colourblind: stagedColourblind,
            highContrast: stagedHighContrast,
            reduceMotion: stagedReduceMotion,
            captionsMode: .unavailable
        )
        switch renderingSettingsStore.applyAccessibilitySettings(staged) {
        case .saved:
            break
        case .saveFailed:
            statusIsError = true
            statusLine = "Could not save the accessibility settings."
            return
        }
        if stagedResetFovToStandard {
            switch cameraDirectorStore.applyComfortFovStandard() {
            case .applied:
                statusIsError = false
                statusLine = "Accessibility settings saved for this account — field of view reset to Standard (60°)."
            case .savedOffline:
                statusIsError = false
                statusLine = "Accessibility settings saved for this account — field of view reset to Standard (60°), applied when you connect."
            case .alreadyStandard:
                statusIsError = false
                statusLine = "Accessibility settings saved for this account — the field of view was already Standard."
            case .noAccount:
                statusIsError = false
                statusLine = "Accessibility settings saved for this account — no account to reset the field of view for yet."
            case .saveFailed:
                statusIsError = true
                statusLine = "Accessibility settings saved, but the field-of-view reset could not be saved."
                stagedResetFovToStandard = false
                return
            }
        } else {
            statusIsError = false
            statusLine = "Accessibility settings saved for this account."
        }
        stagedResetFovToStandard = false
    }

    /// The effective size of a base point size at the
    /// staged text scale (T2/T3: 16 pt → 20.0 / 24.0 pt).
    /// One decimal, like the spec's computed vectors.
    private func effectiveSize(base: Double) -> String {
        String(format: "%.1f", base * stagedTextScale.multiplier)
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
