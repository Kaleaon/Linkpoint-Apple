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

    /// Staged values — what Apply will save. Seeded from
    /// the bridge on appear and whenever the saved
    /// settings change; edits here touch nothing until
    /// Apply.
    @State private var stagedTextScale: AccessibilityTextScale = .system
    @State private var stagedColourblind: AccessibilityColourblindPreset = .off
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
                    Picker("Text size", selection: $stagedTextScale) {
                        ForEach(AccessibilityTextScale.allCases, id: \.self) { scale in
                            Text(scale.displayName).tag(scale)
                        }
                    }
                    .accessibilityLabel("Text size")
                    Text("System follows this device's Dynamic Type. Large and Extra Large apply the shell multiplier on top of it — body text 16 pt renders at \(effectiveSize(base: 16)) pt at your pick.")
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("Text size")
                        .accessibilityAddTraits(.isHeader)
                }

                Section {
                    Picker("Colourblind preset", selection: $stagedColourblind) {
                        ForEach(AccessibilityColourblindPreset.allCases, id: \.self) { preset in
                            Text(preset.displayName).tag(preset)
                        }
                    }
                    .accessibilityLabel("Colourblind preset")
                    Text("One Okabe-Ito cue mapping for every preset — cues are recoloured, never filtered. This shell has no chat screen yet, so no cue is recoloured in this build; the preset is saved and chat name colours will use it when the chat screen lands.")
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("Colourblind preset")
                        .accessibilityAddTraits(.isHeader)
                }

                Section {
                    AccessibleSwitchRow(
                        title: "High contrast",
                        isOn: .constant(false),
                        summary: "High-contrast theme arrives with the Ktheme mint.",
                        enabled: false,
                        accessibilityLabelOverride: "High contrast (unavailable)"
                    )
                } header: {
                    Text("High contrast")
                        .accessibilityAddTraits(.isHeader)
                }

                Section {
                    AccessibleSwitchRow(
                        title: "Reduce motion",
                        isOn: $stagedReduceMotion,
                        summary: "On: UI transitions become crossfades — no parallax, no camera bob. Interaction feedback still shows. The 0.2 s light fade is a light, not UI motion, and is unchanged."
                    )
                } header: {
                    Text("Reduce motion")
                        .accessibilityAddTraits(.isHeader)
                }

                Section {
                    NavigationLink("Remap keys & buttons") {
                        AccessibilityRemapView()
                    }
                    .accessibilityLabel("Remap keys and buttons")
                    Text("Keyboard table with a hold/toggle column and a conflict banner. Rebinding a key needs the keyboard/controller input path — that wiring is a follow-up; hold/toggle choices save now.")
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("Input remapping")
                        .accessibilityAddTraits(.isHeader)
                }

                Section {
                    Text("Active preset “\(cameraDirectorStore.cameraPresetSettings.activePreset().name)” — field of view \(String(format: "%.1f", activeFovDegrees))°.")
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                    AccessibleSwitchRow(
                        title: "Reset to Standard (60°) on Apply",
                        isOn: $stagedResetFovToStandard,
                        summary: "Standard is the official 60° field of view. Narrow is not offered until the camera-preset range pins its value.",
                        enabled: !fovAlreadyStandard,
                        accessibilityLabelOverride: "Reset field of view to Standard on Apply"
                    )
                } header: {
                    Text("Comfort field of view")
                        .accessibilityAddTraits(.isHeader)
                }

                Section {
                    Text("Live captions unavailable — the voice engine has no audio tap. iOS Live Captions (in iOS Settings > Accessibility) covers calls.")
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("Live captions")
                        .accessibilityAddTraits(.isHeader)
                }

                Section {
                    Text("Screen reader: VoiceOver reads native controls. For a text-only session, enable Text Mode — the text client is the screen-reader half (U-60).")
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("Screen reader")
                        .accessibilityAddTraits(.isHeader)
                }

                Section {
                    // APPLY (D-LANG-3 pattern): the section's
                    // own button, never piggybacked on any SAVE
                    // CHANGES. The pickers + toggles above are
                    // staged until here.
                    Button("Apply") {
                        applyStaged()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!hasStagedChange)
                    .accessibilityLabel("Apply accessibility settings")
                    Text("Saved for this account. The grid is told when the U-74 base half lands — there is no session push in this build.")
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                    if let statusLine {
                        AccessibleStatusBanner(statusLine, role: statusIsError ? .error : .status)
                    }
                }
            }
            .linkpointFormSurface()
            .linkpointFont(.body)
            .navigationTitle("Accessibility")
            .toolbar {
                if !embeddedInNavigationStack {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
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
            highContrast: renderingSettingsStore.accessibilitySettings.highContrast,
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
}

/// The input remap editor: the Avatar-mode keyboard table
/// with a hold/toggle column and a conflict banner. The
/// table + hold/toggle choices are LIVE as editor (they
/// persist on Apply); key rebind capture waits on the
/// GameController / UIKeyCommand input path — no capture
/// button is shipped that cannot capture.
struct AccessibilityRemapView: View {
    @Environment(RenderingSettingsStore.self) private var renderingSettingsStore

    /// The staged table — what Apply will save. Seeded
    /// from the bridge on appear and whenever the saved
    /// table changes.
    @State private var stagedTable: AccessibilityRemapTable = .default
    /// The transient Apply status line, or nil before the
    /// first Apply.
    @State private var statusLine: String?
    @State private var statusIsError = false

    /// The staged table's conflicts (action-vs-action —
    /// one key, two actions). Apply is blocked while any
    /// conflict stands: the file is never written with a
    /// conflict in it.
    private var conflicts: [(key: String, labels: [String])] {
        stagedTable.conflicts()
    }

    var body: some View {
        Form {
            if let first = conflicts.first {
                Section {
                    AccessibleStatusBanner(
                        "“\(first.key)” is bound to \(first.labels.joined(separator: "” and “")) — the first action keeps the key and the other is unbound. Nothing is saved while a conflict stands.",
                        role: .warning
                    )
                        Button("Replace — unbind \(first.labels.dropFirst().joined(separator: " and "))") {
                            replaceConflict(first)
                        }
                        .accessibilityLabel("Replace — unbind the other action")
                        Text("Swap (exchange the two bindings) arrives with key capture — it needs the rebound action's previous key to exchange, and there is no capture yet.")
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                    } header: {
                        Text("Conflict")
                            .accessibilityAddTraits(.isHeader)
                    }
                }

                Section {
                    Text("Live hardware keyboard and game controller rebinding is available in Settings → Controls. This legacy Accessibility remap table still saves hold/toggle choices per account.")
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                    ForEach(AccessibilityRemapAction.avatarActions, id: \.label) { action in
                        HStack {
                            Text(action.label)
                                .linkpointFont(.body)
                            Spacer()
                            Text(stagedTable.key(for: action) ?? "Unbound")
                                .linkpointFont(.body)
                                .foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("\(action.label), bound to \(stagedTable.key(for: action) ?? "nothing")")
                        if action.toggleable {
                            Picker("Hold or toggle", selection: bindingForHoldToggle(action)) {
                                Text("Hold").tag(AccessibilityHoldToggle.hold)
                                Text("Toggle").tag(AccessibilityHoldToggle.toggle)
                            }
                            .pickerStyle(.segmented)
                            .accessibilityLabel("\(action.label) hold or toggle")
                        } else {
                            Text("Hold only")
                                .linkpointFont(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("Keyboard — Avatar mode")
                        .accessibilityAddTraits(.isHeader)
                }

                Section {
                    Button("Apply") {
                        applyStaged()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!conflicts.isEmpty || stagedTable == renderingSettingsStore.remapTable)
                    .accessibilityLabel("Apply remap table")
                    Text("Saved for this account, in the input mappings file. The effect waits on the keyboard/controller input path.")
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                    if let statusLine {
                        AccessibleStatusBanner(statusLine, role: statusIsError ? .error : .status)
                    }
                }
            }
            .linkpointFormSurface()
            .linkpointFont(.body)
            .navigationTitle("Remap keys & buttons")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                stagedTable = renderingSettingsStore.remapTable
            }
            .onChange(of: renderingSettingsStore.remapTable) { _, _ in
                stagedTable = renderingSettingsStore.remapTable
            }
    }

    /// A binding for one action's hold/toggle picker that
    /// writes into the staged table.
    private func bindingForHoldToggle(
        _ action: AccessibilityRemapAction
    ) -> Binding<AccessibilityHoldToggle> {
        Binding(
            get: { stagedTable.holdToggle(for: action) },
            set: { choice in
                stagedTable = stagedTable.withHoldToggle(choice, for: action)
            }
        )
    }

    /// Replace: the first action keeps the key; every
    /// other action on it is unbound ("steal the key").
    private func replaceConflict(_ conflict: (key: String, labels: [String])) {
        for label in conflict.labels.dropFirst() {
            guard let action = AccessibilityRemapAction.avatarActions.first(where: { $0.label == label }) else { continue }
            stagedTable = stagedTable.withKey(nil, for: action)
        }
    }

    /// Apply the staged table: write the mappings file
    /// through the bridge. Blocked while a conflict stands
    /// (the button disables then, so this is a second
    /// guard, not the only one).
    private func applyStaged() {
        guard conflicts.isEmpty else {
            statusIsError = true
            statusLine = "Resolve the key conflict first — nothing is saved while two actions share a key."
            return
        }
        if renderingSettingsStore.applyRemapTable(stagedTable) {
            statusIsError = false
            statusLine = "Remap table saved for this account."
        } else {
            statusIsError = true
            statusLine = "Could not save the remap table."
        }
    }
}
