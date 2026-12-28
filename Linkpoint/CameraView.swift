// Linkpoint for iOS — camera preset view + camera floater (U-61, design §14).
//
// The camera preset picker AND the camera floater over a connected
// session, in one sheet: the six value-pinned built-ins (Front /
// Side / Rear + Penny Patton over-the-shoulder L/C/R), the user's
// custom presets, save / apply / delete / reset, the zoom + FoV
// sliders as preset editors, the current-pose readout, the mode
// row, and the LEAP `getCamera` read-out, surfaced read-only.
//
// Cycle 9 landed the picker (FoV shown read-only, never edited).
// Mirror cycle 11 lands the floater half: the sliders edit the
// SELECTED preset's zoomFraction + fovRadians in memory; Save
// persists the draft as a custom (Save & Apply persists it and
// applies it); Discard restores the saved values.
//
// Control map — the Windows UI spec
// (~/workspace/goals/linkpoint-viewer-for-windows-continual-development/hidden_files/u61-camera-presets-ui-spec.md,
// session 160) translated to iOS parameters, never copied:
// - WinUI child Window (non-modal, owned by the session window) → a
//   SwiftUI sheet over the connected view, like the /lua console and
//   the text-mode view. iOS is single-window; there is no child
//   window.
// - ListView single-select → a List whose rows tap to SELECT for
//   editing (loading the draft) and carry a per-row Apply button.
//   Selecting never makes a preset active; Apply does.
// - ContentDialog name prompt → the save form's TextField (the
//   name is typed in the sheet, not in a dialog).
// - Esc discards unsaved slider edits → iOS has no Esc. The
//   translation, recorded explicitly: the draft lives only in this
//   view's @State and is NEVER written until Save, so swiping the
//   sheet down discards it implicitly; the in-sheet "Discard edits"
//   button restores the selected preset's saved values without
//   leaving the sheet. Both paths leave the file untouched.
// - Save-replace confirm (WinUI K9 deviation) → a SwiftUI .alert
//   when saving over a built-in's name with no custom of that name
//   yet; the official floater permits the replace silently, the
//   shell confirms because the replace is silent in the file.
// - Mode switching (contract-only in the Windows M2) → display-only
//   here too: the mode row shows the live mode and the switcher is
//   disabled with the honest line (Mouselook/Flycam need the 3D
//   view; Orbit is U-66). No mode is ever guessed — "—" until the
//   first real camera state arrives.
// - Pose readout "—" until the first real arrival: the readout
//   renders bridge.cameraState, nil until refreshCameraState()
//   returns a state. No fabricated origin pose.
//
// iOS parameters honoured:
// - Touch-first: every preset is a large touch row; the zoom + FoV
//   sliders are the touch editors (a picker's honest equivalent of
//   a 3D drag — there is no Filament camera to drag yet).
// - Single-window: presented as a sheet over the connected view.
// - Safe areas: a List inside a NavigationStack lays out inside
//   the safe area (notch / Dynamic Island / Home indicator) by
//   default; nothing here extends under it.
// - VoiceOver: every button is a labelled text button; preset rows
//   carry explicit accessibility labels naming the preset and
//   whether it is active or selected; both sliders carry labels
//   with their current values.
// - No background execution: apply/save/delete/reset all run while
//   the app is foregrounded; nothing here starts background work.
//
// The lists are pulled snapshots, refreshed on appear and by the
// Refresh button — a live StateFlow collector is the follow-up
// (same standing item as the voice gate's `refreshVoiceAvailability`
// and the text mode's pull snapshots). Every verb is a no-op while
// disconnected; this view only exists while the bridge reports a
// connected session.

import SwiftUI

/// The slider ranges for the floater's zoom + FoV editors — ONE
/// named constant, so the range is re-pinned in exactly one place.
///
/// OPEN (O-U61-UI-3, Windows spec §12 G15 / §13): the official /
/// Catznip slider ranges are NOT in the pinned sources — these
/// bounds are a provisional bracket only, chosen to hold every
/// pinned value with margin (zoom 0.90322577953338623, FoV 60°),
/// and are NOT a grounded value. Pin them from Catznip R13 or
/// `llfloatercamerapresets.cpp` at the follow-up; until then the
/// preset's saved values are the truth, never the bracket. A saved
/// value outside the bracket is clamped into the DRAFT on load and
/// the status line says so — the file is never rewritten by a load.
enum CameraFloaterSliderRanges {
    /// zoomFraction editor bracket (the preset-file value, NOT the
    /// 0.9 settings default — see the Windows spec K4).
    static let zoomFraction: ClosedRange<Double> = 0.0 ... 2.0
    /// FoV editor bracket, in degrees (the slider writes radians;
    /// the label renders degrees, 1 decimal — no degree-round-trip
    /// loss).
    static let fovDegrees: ClosedRange<Double> = 10.0 ... 120.0
}

struct CameraView: View {
    var embeddedInNavigationStack: Bool = false
    @Environment(CameraDirectorStore.self) private var cameraDirectorStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(RenderingSettingsStore.self) private var renderingSettingsStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointHighContrast) private var highContrast
    @Environment(\.linkpointColourblindPreset) private var colourblindPreset

    @State private var newPresetName = ""
    @State private var newCameraX: Double = -3.0
    @State private var newCameraY: Double = 0
    @State private var newCameraZ: Double = 0.75
    @State private var newFocusX: Double = 1.0
    @State private var newFocusY: Double = 0
    @State private var newFocusZ: Double = 1.0
    @State private var status: String?

    // MARK: - Floater editor state (mirror cycle 11)

    /// The preset the sliders edit. Nil until the first appear,
    /// when it defaults to the active preset.
    @State private var selectedPresetName: String?
    /// Draft zoomFraction for the selected preset (slider value).
    @State private var draftZoomFraction: Double = Double(CameraPresetValue.defaultZoomFraction)
    /// Draft FoV for the selected preset, in degrees (the slider
    /// writes radians into the draft preset — see draftPreset()).
    @State private var draftFovDegrees: Double = 60.0
    /// True once a slider has moved off the selected preset's
    /// saved values and the draft has not been saved or discarded.
    @State private var hasUnsavedEdits = false
    /// Set when a saved value was clamped into the draft on load
    /// (the provisional bracket, not the file, is the limit).
    @State private var draftClampedNote: String?
    /// The save-replace confirmation: saving a draft over a
    /// built-in's name asks first (WinUI K9, translated).
    @State private var showingReplaceConfirm = false
    /// True when the pending confirmed save should also apply.
    @State private var pendingSaveShouldApply = false
    @State private var pendingDestructiveAction: PendingDestructiveAction?

    /// All presets the picker shows: the six built-ins first, then
    /// the user's customs in file order. A custom sharing a
    /// built-in's name replaces that built-in (the official Save
    /// floater permits it) — the row shows the custom's values.
    private var shownPresets: [CameraPresetValue] {
        let settings = cameraDirectorStore.cameraPresetSettings
        var shown = CameraPresetValue.builtIns
        for custom in settings.customs {
            if let index = shown.firstIndex(where: { $0.name == custom.name }) {
                shown[index] = custom
            } else {
                shown.append(custom)
            }
        }
        return shown
    }

    /// The preset the sliders edit — the selected preset, or the
    /// active preset before anything is selected.
    private var selectedPreset: CameraPresetValue {
        if let name = selectedPresetName,
           let preset = shownPresets.first(where: { $0.name == name }) {
            return preset
        }
        return cameraDirectorStore.cameraPresetSettings.activePreset()
    }

    private var isCustomName: Bool {
        cameraDirectorStore.cameraPresetSettings.customs.contains { $0.name == newPresetName }
    }

    /// The draft preset: the selected preset's offsets with the
    /// sliders' zoom + FoV. Built only from saved values + draft
    /// edits — never from the live camera state.
    private var draftPreset: CameraPresetValue {
        CameraPresetValue(
            name: selectedPreset.name,
            cameraOffset: selectedPreset.cameraOffset,
            focusOffset: selectedPreset.focusOffset,
            fovRadians: Float(draftFovDegrees * .pi / 180),
            offsetScale: selectedPreset.offsetScale,
            zoomFraction: Float(draftZoomFraction)
        )
    }

    var body: some View {
        cameraContent
            .linkpointSheetChrome(
                title: L10n.Shell.Connected.camera,
                embeddedInNavigationStack: embeddedInNavigationStack
            )
            .destructiveConfirmation($pendingDestructiveAction)
    }

    private var cameraContent: some View {
        List {
            if let cameraError = lifecycleStore.cameraErrorNotice {
                Section(LocalizedStringKey("shell.notice.error_title")) {
                    HStack(alignment: .top, spacing: 12) {
                        Text(cameraError.message)
                            .linkpointFont(.footnote)
                            .foregroundStyle(theme.statusColor(.error, colourblindPreset: colourblindPreset, highContrast: highContrast))
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Button(LocalizedStringKey("common.dismiss")) {
                            lifecycleStore.dismissViewerNotices(in: .camera)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .linkpointTouchTarget()
                        .accessibilityLabel(Text(LocalizedStringKey("notices.dismiss")))
                    }
                    .accessibilityIdentifier("camera_inline_error")
                }
            }
            presetsSection
            editorSection
            poseSection
            modeSection
            saveSection
            resetSection
            leapSection
            if let status {
                Section {
                    Text(status)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                        .linkpointPoliteStatus(status)
                }
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(L10n.Shell.Common.refresh.key) { refresh() }
                    .accessibilityLabel(L10n.Shell.Ui.refreshCameraPresetsAndTheCamera.key)
            }
        }
        .onAppear { refresh() }
        .alert(
            L10n.Shell.Ui.replace.formatted(in: locale, ["v1": "\(selectedPreset.name)"]),
            isPresented: $showingReplaceConfirm
        ) {
            Button(L10n.Shell.Camera.replace.key, role: .destructive) {
                saveDraftConfirmed(applyAfter: pendingSaveShouldApply)
            }
            Button(L10n.Common.cancel.key, role: .cancel) {}
        } message: {
            // The official Save floater replaces a built-in
            // silently; this shell confirms, because the
            // replace is silent in the file and destroys the
            // built-in's values until Reset.
            Text(L10n.Shell.Camera.savingUnderABuiltIn.key)
        }
    }

    // MARK: - Presets

    private var presetsSection: some View {
        Section {
            ForEach(shownPresets) { preset in
                AccessibleActionRow(
                    accessibilityLabel: accessibilityLabel(for: preset),
                    action: { selectPreset(preset) },
                    secondaryActionName: "Apply",
                    secondaryAccessibilityLabel: "Apply preset \(preset.name)",
                    secondaryUsesBorderedStyle: true,
                    secondaryAction: { apply(preset) },
                    content: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(preset.name)
                                    .linkpointFont(.body)
                                Text(presetSummary(preset))
                                    .linkpointFont(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 8)
                            if preset.name == cameraDirectorStore.cameraPresetSettings.activeName {
                                Text(L10n.Shell.Common.active.key)
                                    .linkpointFont(.caption)
                                    .foregroundStyle(.secondary)
                                    .accessibilityHidden(true)
                            }
                            if preset.name == selectedPreset.name {
                                Text(L10n.Shell.Camera.editing.key)
                                    .linkpointFont(.caption)
                                    .foregroundStyle(.secondary)
                                    .accessibilityHidden(true)
                            }
                        }
                    },
                    secondaryLabel: {
                        Text(L10n.Shell.Common.apply.key)
                    }
                )
            }
        } header: {
            Text(L10n.Shell.Camera.cameraPresets.key)
                .accessibilityAddTraits(.isHeader)
        } footer: {
            Text(L10n.Shell.Camera.tapAPresetToEdit.key)
                .linkpointFont(.footnote)
        }
    }

    private func accessibilityLabel(for preset: CameraPresetValue) -> String {
        var label = preset.name
        if preset.name == cameraDirectorStore.cameraPresetSettings.activeName {
            label += ", active preset"
        }
        if preset.name == selectedPreset.name {
            label += ", selected for editing"
        }
        return label
    }

    // MARK: - Floater editors (zoom + FoV sliders)

    private var editorSection: some View {
        Section {
            Text(AppLocalization.string("camera.editing_preset", locale: locale, placeholders: ["name": selectedPreset.name]))
                .linkpointFont(.headline)
                .accessibilityLabel(L10n.Shell.Ui.editingPreset.formatted(in: locale, ["v1": "\(selectedPreset.name)"]))
                .linkpointHeading(.h2)
            if hasUnsavedEdits {
                Text(L10n.Shell.Camera.unsavedEditsSavePersistsThem.key)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
            }
            if let note = draftClampedNote {
                Text(note)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
            }
            AccessibleLabeledSlider(
                label: L10n.Shell.Camera.zoom.localized(in: locale),
                value: $draftZoomFraction,
                range: CameraFloaterSliderRanges.zoomFraction,
                step: 0.001,
                accessibilityHint: "Edits the selected preset's zoom fraction. Save persists it.",
                onEditingChanged: { _ in
                    hasUnsavedEdits = true
                },
                formatValue: { AccessibleControlsDefaults.formatDecimal(Double($0), places: 3) }
            )
            AccessibleLabeledSlider(
                label: L10n.Shell.Camera.fieldOfView.localized(in: locale),
                value: $draftFovDegrees,
                range: CameraFloaterSliderRanges.fovDegrees,
                step: 0.1,
                accessibilityHint: "Edits the selected preset's field of view. Save persists it.",
                onEditingChanged: { _ in
                    hasUnsavedEdits = true
                },
                formatValue: { AccessibleControlsDefaults.formatDegreesDecimal(Double($0)) }
            )
            Button(L10n.Common.save.key) {
                saveDraft(applyAfter: false)
            }
            .buttonStyle(.bordered)
            .disabled(!hasUnsavedEdits)
            .accessibilityLabel(L10n.Shell.Ui.saveEditedPreset.formatted(in: locale, ["v1": "\(selectedPreset.name)"]))
            Button(L10n.Shell.Camera.saveApply.key) {
                saveDraft(applyAfter: true)
            }
            .buttonStyle(.bordered)
            .disabled(!hasUnsavedEdits)
            .accessibilityLabel(L10n.Shell.Ui.saveAndApplyEditedPreset.formatted(in: locale, ["v1": "\(selectedPreset.name)"]))
            Button(L10n.Shell.Camera.discardEdits.key, role: .destructive) {
                discardEdits()
            }
            .disabled(!hasUnsavedEdits)
            .accessibilityLabel(L10n.Shell.Ui.discardUnsavedSliderEditsFor.formatted(in: locale, ["v1": "\(selectedPreset.name)"]))
        } header: {
            Text(L10n.Shell.Camera.presetEditor.key)
                .accessibilityAddTraits(.isHeader)
        } footer: {
            // Edit-cancel, iOS translation of the Windows spec's Esc
            // snap (K10): there is no Esc on iOS. The draft lives
            // only in this view's state and is never written until
            // Save, so swiping the sheet down discards it; Discard
            // restores the saved values without leaving the sheet.
            // Selecting another preset also discards unsaved edits
            // — no silent save, no dirty-check dialog.
            // Zoom slider writes preset-file zoomFraction (not the 0.9 settings
            // default); slider ranges live in CameraFloaterSliderRanges.
            Text(LocalizedStringKey("camera.editor.footer"))
                .linkpointFont(.footnote)
        }
    }

    // MARK: - Current pose (read-only)

    private var poseSection: some View {
        Section {
            if let state = cameraDirectorStore.cameraState {
                Text(AppLocalization.string("camera.label.position_value", locale: locale, placeholders: ["value": formatVec3(state.position)]))
                    .linkpointFont(.caption)
                    .monospaced()
                Text(AppLocalization.string("camera.label.focus_value", locale: locale, placeholders: ["value": formatVec3(state.focus)]))
                    .linkpointFont(.caption)
                    .monospaced()
                Text(AppLocalization.string("camera.label.fov_value", locale: locale, placeholders: ["rad": String(format: "%.4f", state.fovRadians), "deg": String(format: "%.1f", state.fovRadians * 180 / .pi)]))
                    .linkpointFont(.caption)
                    .monospaced()
                Text(AppLocalization.string("camera.label.mode_value", locale: locale, placeholders: ["value": modeText(state.mode)]))
                    .linkpointFont(.caption)
                    .monospaced()
            } else {
                // No fabricated origin pose: "—" until the first
                // real camera state arrives (Windows spec T8).
                Text(L10n.Shell.Camera.position.key)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
                Text(L10n.Shell.Camera.focus.key)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
                Text(L10n.Shell.Camera.fov.key)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
                Text(L10n.Shell.Camera.mode.key)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text(L10n.Shell.Camera.currentPose.key)
                .accessibilityAddTraits(.isHeader)
        } footer: {
            // Shown as-is from avatar root; head-height refinement
            // (mThirdPersonHeadOffset) is M3 work.
            Text(LocalizedStringKey("camera.pose.footer"))
                .linkpointFont(.footnote)
        }
    }

    // MARK: - Mode row (live camera mode switcher)

    private var modeSection: some View {
        Section {
            Text(AppLocalization.string("camera.label.mode_value", locale: locale, placeholders: ["value": cameraDirectorStore.cameraState.map { modeText($0.mode) } ?? "—"]))
                .linkpointFont(.body)
                .accessibilityLabel(L10n.Shell.Ui.cameraMode.formatted(in: locale, ["v1": "\(cameraDirectorStore.cameraState.map { modeText($0.mode) } ?? "unknown")"]))
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 110), spacing: 8)],
                alignment: .leading,
                spacing: 8
            ) {
                ForEach(CameraModeValue.allCases, id: \.self) { mode in
                    let isSelected = cameraDirectorStore.cameraState?.mode == mode
                    let rigLabel = WorldViewportActionCoordinator.cameraRigMode(from: mode).label
                    modeButton(mode: mode, label: rigLabel, isSelected: isSelected)
                }
            }
            AccessibleSwitchRow(
                title: L10n.Shell.QuickPrefs.disableCameraConstraints.localized(in: locale),
                isOn: Binding(
                    get: { renderingSettingsStore.disableCameraConstraints },
                    set: { renderingSettingsStore.setDisableCameraConstraints($0) }
                ),
                accessibilityIdentifier: "camera_disable_camera_constraints"
            )
        } header: {
            Text(L10n.Shell.Camera.cameraMode.key)
                .accessibilityAddTraits(.isHeader)
        } footer: {
            Text(LocalizedStringKey("camera.mode.footer"))
                .linkpointFont(.footnote)
        }
    }

    @ViewBuilder
    private func modeButton(mode: CameraModeValue, label: String, isSelected: Bool) -> some View {
        let action: () -> Void = {
            let result = cameraDirectorStore.selectCameraMode(mode)
            status = result.announcement ?? "Camera mode set to \(result.hudLabel)."
        }
        if isSelected {
            Button(label, action: action)
                .buttonStyle(.borderedProminent)
                .frame(maxWidth: .infinity, minHeight: 44)
                .accessibilityLabel(L10n.Shell.Ui.cameraMode2.formatted(in: locale, ["v1": "\(label)"]))
                .accessibilityAddTraits(.isSelected)
                .accessibilityIdentifier("camera_mode_\(mode.rawValue)_button")
        } else {
            Button(label, action: action)
                .buttonStyle(.bordered)
                .frame(maxWidth: .infinity, minHeight: 44)
                .accessibilityLabel(L10n.Shell.Ui.cameraMode2.formatted(in: locale, ["v1": "\(label)"]))
                .accessibilityIdentifier("camera_mode_\(mode.rawValue)_button")
        }
    }

    // MARK: - Save a custom preset

    private var saveSection: some View {
        Section {
            // Bevel per-field adoption
            // (c1212): the camera preset
            // name well takes the s2157
            // AccessibleLabeledTextField
            // opt-in (sunken, rimless,
            // enabled forwarded -- this
            // field is never disabled),
            // host on the field control
            // inside the min-height frame,
            // caption label outside the
            // overlay, per field not to
            // the form. The s2063 gate
            // keeps non-skeuomorph packs
            // unchanged (host nil on
            // shipped packs, G-544-1);
            // the overlay is decorative
            // and hit-test-transparent,
            // steppers and save/delete
            // actions below untouched.
            AccessibleLabeledTextField(
                L10n.Shell.Camera.presetName.key,
                text: $newPresetName,
                bevelEnabled: true,
                bevelIsRectangular: theme.layout.cornerSmall == 0,
                bevelCornerSmallPt: theme.layout.cornerSmall
            )
            Stepper(L10n.Shell.Ui.cameraX.formatted(in: locale, ["v1": String(format: "%.2f", newCameraX)]), value: $newCameraX, in: -10 ... 10, step: 0.1)
            Stepper(L10n.Shell.Ui.cameraY.formatted(in: locale, ["v1": String(format: "%.2f", newCameraY)]), value: $newCameraY, in: -10 ... 10, step: 0.1)
            Stepper(L10n.Shell.Ui.cameraZ.formatted(in: locale, ["v1": String(format: "%.2f", newCameraZ)]), value: $newCameraZ, in: -10 ... 10, step: 0.1)
            Stepper(L10n.Shell.Ui.focusX.formatted(in: locale, ["v1": String(format: "%.2f", newFocusX)]), value: $newFocusX, in: -10 ... 10, step: 0.1)
            Stepper(L10n.Shell.Ui.focusY.formatted(in: locale, ["v1": String(format: "%.2f", newFocusY)]), value: $newFocusY, in: -10 ... 10, step: 0.1)
            Stepper(L10n.Shell.Ui.focusZ.formatted(in: locale, ["v1": String(format: "%.2f", newFocusZ)]), value: $newFocusZ, in: -10 ... 10, step: 0.1)
            Button(L10n.Shell.Camera.savePreset.key) {
                saveCustom()
            }
            .buttonStyle(.bordered)
            .disabled(newPresetName.trimmingCharacters(in: .whitespaces).isEmpty)
            .accessibilityLabel(L10n.Shell.Ui.saveCustomPreset.key)
            Button(L10n.Shell.Camera.copyActivePresetIntoThe.key) {
                copyActiveIntoForm()
            }
            .accessibilityLabel(L10n.Shell.Ui.copyTheActivePresetSOffsets.key)
            // Built-ins cannot be deleted — only customs, and only
            // from here, by exact name. Reset (below) restores a
            // replaced built-in.
            if isCustomName {
                Button(L10n.Shell.Ui.deleteCustomPreset.formatted(in: locale, ["v1": "\(newPresetName)"]), role: .destructive) {
                    deleteCustom()
                }
                .accessibilityLabel(L10n.Shell.Ui.deleteCustomPreset2.formatted(in: locale, ["v1": "\(newPresetName)"]))
            }
        } header: {
            Text(L10n.Shell.Camera.saveACustomPreset.key)
                .accessibilityAddTraits(.isHeader)
        } footer: {
            // Per-account file using `# linkpoint-camera-presets v1`.
            Text(LocalizedStringKey("camera.presets.storage_footer"))
                .linkpointFont(.footnote)
        }
    }

    // MARK: - Reset

    private var resetSection: some View {
        Section {
            Button(L10n.Shell.Camera.resetToDefaults.key, role: .destructive) {
                pendingDestructiveAction = PendingDestructiveAction(
                    title: "Reset camera presets to defaults?",
                    message: "This restores Rear View as the active preset and permanently deletes all custom camera presets.",
                    confirmLabel: "Reset",
                    confirmAccessibilityLabel: "Reset camera presets to defaults",
                    onConfirm: {
                        cameraDirectorStore.resetCameraPresets()
                        refresh()
                        status = "Presets reset — Rear View active, custom presets removed."
                    }
                )
            }
            .accessibilityLabel(L10n.Shell.Ui.resetCameraPresetsToDefaults.key)
        } footer: {
            Text(L10n.Shell.Camera.resetRestoresRearViewAs.key)
        }
    }

    // MARK: - LEAP read-out (read-only)

    private var leapSection: some View {
        Section {
            if let reply = cameraDirectorStore.leapCameraReply {
                Text(AppLocalization.string("camera.label.position_value", locale: locale, placeholders: ["value": formatVec(reply.position)]))
                    .linkpointFont(.caption)
                    .monospaced()
                Text(AppLocalization.string("camera.label.rotation_value", locale: locale, placeholders: ["value": formatQuat(reply.rotation)]))
                    .linkpointFont(.caption)
                    .monospaced()
                Text(AppLocalization.string("camera.label.fov_value", locale: locale, placeholders: ["rad": String(format: "%.4f", reply.fov), "deg": String(format: "%.1f", reply.fov * 180 / .pi)]))
                    .linkpointFont(.caption)
                    .monospaced()
                Text(AppLocalization.string("camera.label.focus_value", locale: locale, placeholders: ["value": formatVec(reply.focusPosition)]))
                    .linkpointFont(.caption)
                    .monospaced()
                Text(L10n.Shell.Camera.leapGetcameraReadOnlyNo.key)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text(L10n.Shell.Camera.noCameraStateYetApply.key)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text(L10n.Shell.Camera.cameraReadOutLeapGetcamera.key)
                .accessibilityAddTraits(.isHeader)
        } footer: {
            // Mirrors LLAgent/getCamera reply; LEAP transport is not wired in this shell.
            Text(LocalizedStringKey("camera.script_readout.footer"))
                .linkpointFont(.footnote)
        }
    }

    // MARK: - Actions

    private func presetSummary(_ preset: CameraPresetValue) -> String {
        let c = preset.cameraOffset
        let f = preset.focusOffset
        let degrees = preset.fovRadians * 180 / .pi
        let cam = String(format: "(%.2f, %.2f, %.2f)", c.x, c.y, c.z)
        let foc = String(format: "(%.2f, %.2f, %.2f)", f.x, f.y, f.z)
        return "Camera \(cam) · Focus \(foc) · FoV \(String(format: "%.0f", degrees))°"
    }

    private func formatVec(_ v: [Double]) -> String {
        guard v.count == 3 else { return "(—)" }
        return String(format: "(%.2f, %.2f, %.2f)", v[0], v[1], v[2])
    }

    private func formatVec3(_ v: CameraVec3) -> String {
        String(format: "(%.2f, %.2f, %.2f)", v.x, v.y, v.z)
    }

    private func formatQuat(_ q: [Double]) -> String {
        guard q.count == 4 else { return "(—)" }
        return String(format: "(%.3f, %.3f, %.3f, %.3f)", q[0], q[1], q[2], q[3])
    }

    private func modeText(_ mode: CameraModeValue) -> String {
        switch mode {
        case .thirdPerson: return "Third Person"
        case .mouselook: return "Mouselook"
        case .flycam: return "Flycam"
        case .orbit: return "Orbit"
        }
    }

    private func apply(_ preset: CameraPresetValue) {
        if cameraDirectorStore.applyCameraPreset(preset.name) {
            lifecycleStore.dismissViewerNotices(in: .camera)
            refresh()
            status = "Applied \"\(preset.name)\"."
        } else {
            status = ViewerNoticeKey.cameraPresetNotFound.localizedMessage(
                locale: locale,
                substitutions: ["name": preset.name]
            )
        }
    }

    /// Select a preset for slider editing: loads its saved values
    /// into the draft and discards any unsaved edits on the
    /// previously selected preset (no silent save — the floater is
    /// a preset editor, not a document).
    private func selectPreset(_ preset: CameraPresetValue) {
        selectedPresetName = preset.name
        loadDraft(for: preset)
        status = nil
    }

    /// Loads a preset's saved values into the draft. A saved value
    /// outside the provisional slider bracket is clamped into the
    /// draft and the status line says so — the file is never
    /// rewritten by a load.
    private func loadDraft(for preset: CameraPresetValue) {
        let zoom = Double(preset.zoomFraction)
        let fov = Double(preset.fovRadians) * 180 / .pi
        draftClampedNote = nil
        if !CameraFloaterSliderRanges.zoomFraction.contains(zoom) {
            let clampedZoom = min(max(zoom, CameraFloaterSliderRanges.zoomFraction.lowerBound), CameraFloaterSliderRanges.zoomFraction.upperBound)
            draftClampedNote = "Zoom \(String(format: "%.3f", zoom)) is outside the slider range — clamped to \(String(format: "%.3f", clampedZoom)). The saved file is unchanged until you save."
        }
        if !CameraFloaterSliderRanges.fovDegrees.contains(fov) {
            let clamped = min(max(fov, CameraFloaterSliderRanges.fovDegrees.lowerBound), CameraFloaterSliderRanges.fovDegrees.upperBound)
            let note = "FoV \(String(format: "%.1f", fov))° is outside the slider range — clamped to \(String(format: "%.1f", clamped))°. The saved file is unchanged until you save."
            draftClampedNote = draftClampedNote.map { $0 + " " + note } ?? note
        }
        draftZoomFraction = min(max(zoom, CameraFloaterSliderRanges.zoomFraction.lowerBound), CameraFloaterSliderRanges.zoomFraction.upperBound)
        draftFovDegrees = min(max(fov, CameraFloaterSliderRanges.fovDegrees.lowerBound), CameraFloaterSliderRanges.fovDegrees.upperBound)
        hasUnsavedEdits = false
    }

    /// Restores the selected preset's saved values into the draft
    /// (edit-cancel without leaving the sheet).
    private func discardEdits() {
        loadDraft(for: selectedPreset)
        status = "Edits discarded — \"\(selectedPreset.name)\" is back to its saved values."
    }

    /// Saves the draft as a custom under the selected preset's
    /// name. Saving over a built-in with no custom of that name
    /// yet asks for confirmation first (the alert); the confirmed
    /// path is saveDraftConfirmed. When `applyAfter` is true the
    /// saved preset is also applied, so slider edits reach the
    /// live camera through save + apply.
    private func saveDraft(applyAfter: Bool) {
        let isBuiltIn = CameraPresetValue.builtInByName(selectedPreset.name) != nil
        let hasCustom = cameraDirectorStore.cameraPresetSettings.customs.contains { $0.name == selectedPreset.name }
        if isBuiltIn && !hasCustom {
            pendingSaveShouldApply = applyAfter
            showingReplaceConfirm = true
            return
        }
        saveDraftConfirmed(applyAfter: applyAfter)
    }

    private func saveDraftConfirmed(applyAfter: Bool) {
        let preset = draftPreset
        if applyAfter {
            if cameraDirectorStore.saveAndApplyCameraPreset(preset) {
                refresh()
                hasUnsavedEdits = false
                status = "Saved and applied \"\(preset.name)\"."
            } else {
                status = "Could not save \"\(preset.name)\"."
            }
        } else if cameraDirectorStore.saveCameraPreset(preset) {
            refresh()
            hasUnsavedEdits = false
            status = "Saved \"\(preset.name)\"."
        } else {
            status = "Could not save \"\(preset.name)\"."
        }
    }

    private func saveCustom() {
        let name = newPresetName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else {
            lifecycleStore.consumeViewerNotice(key: .cameraPresetNeedsName)
            status = ViewerNoticeKey.cameraPresetNeedsName.localizedMessage(locale: locale)
            return
        }
        let preset = CameraPresetValue(
            name: name,
            cameraOffset: CameraVec3(x: Float(newCameraX), y: Float(newCameraY), z: Float(newCameraZ)),
            focusOffset: CameraVec3(x: Float(newFocusX), y: Float(newFocusY), z: Float(newFocusZ))
        )
        if cameraDirectorStore.saveCameraPreset(preset) {
            lifecycleStore.dismissViewerNotices(in: .camera)
            refresh()
            status = "Saved \"\(name)\"."
        } else {
            status = "Could not save \"\(name)\"."
        }
    }

    private func deleteCustom() {
        let name = newPresetName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        if cameraDirectorStore.deleteCameraPreset(name) {
            lifecycleStore.dismissViewerNotices(in: .camera)
            newPresetName = ""
            refresh()
            status = "Deleted \"\(name)\"."
        } else {
            status = ViewerNoticeKey.cameraPresetBuiltinLocked.localizedMessage(locale: locale)
        }
    }

    private func copyActiveIntoForm() {
        let active = cameraDirectorStore.cameraPresetSettings.activePreset()
        newPresetName = active.name
        newCameraX = Double(active.cameraOffset.x)
        newCameraY = Double(active.cameraOffset.y)
        newCameraZ = Double(active.cameraOffset.z)
        newFocusX = Double(active.focusOffset.x)
        newFocusY = Double(active.focusOffset.y)
        newFocusZ = Double(active.focusOffset.z)
    }

    private func refresh() {
        cameraDirectorStore.refreshCameraState()
        // Keep the save form honest: when it is untouched, it
        // defaults to the active preset's values (the Rear View
        // numbers at first open).
        if newPresetName.isEmpty {
            let active = cameraDirectorStore.cameraPresetSettings.activePreset()
            newCameraX = Double(active.cameraOffset.x)
            newCameraY = Double(active.cameraOffset.y)
            newCameraZ = Double(active.cameraOffset.z)
            newFocusX = Double(active.focusOffset.x)
            newFocusY = Double(active.focusOffset.y)
            newFocusZ = Double(active.focusOffset.z)
        }
        // First appear: the editor defaults to the active preset.
        // Never clobber an in-progress draft on later refreshes.
        if selectedPresetName == nil {
            selectedPresetName = cameraDirectorStore.cameraPresetSettings.activeName
            loadDraft(for: cameraDirectorStore.cameraPresetSettings.activePreset())
        }
    }
}

// MARK: - CameraModeValue cases for the mode row

extension CameraModeValue: CaseIterable {
    static var allCases: [CameraModeValue] {
        [.thirdPerson, .mouselook, .flycam, .orbit]
    }
}
