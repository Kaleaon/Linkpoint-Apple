// Linkpoint for iOS — camera preset view (U-61, design §14).
//
// The camera preset picker over a connected session: the six
// value-pinned built-ins (Front / Side / Rear + Penny Patton
// over-the-shoulder L/C/R), the user's custom presets, save /
// apply / delete / reset, and the LEAP `getCamera` read-out,
// surfaced read-only. This is the camera PIECE, not the camera
// floater — the floater (with its FoV slider) is the follow-up;
// FoV is shown read-only here and never edited.
//
// iOS parameters honoured:
// - Touch-first: every preset is a large touch row; the custom
//   offsets take numeric steppers (a picker's honest equivalent
//   of a 3D drag — there is no Filament camera to drag yet).
// - Single-window: presented as a sheet over the connected view,
//   like the /lua console and the text-mode view.
// - Safe areas: a List inside a NavigationStack lays out inside
//   the safe area (notch / Dynamic Island / Home indicator) by
//   default; nothing here extends under it.
// - VoiceOver: every button is a labelled text button; preset rows
//   carry explicit accessibility labels naming the preset and
//   whether it is active.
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

struct CameraView: View {
    @EnvironmentObject private var bridge: SessionBridge
    @Environment(\.dismiss) private var dismiss

    @State private var newPresetName = ""
    @State private var newCameraX: Double = -3.0
    @State private var newCameraY: Double = 0
    @State private var newCameraZ: Double = 0.75
    @State private var newFocusX: Double = 1.0
    @State private var newFocusY: Double = 0
    @State private var newFocusZ: Double = 1.0
    @State private var status: String?

    /// All presets the picker shows: the six built-ins first, then
    /// the user's customs in file order. A custom sharing a
    /// built-in's name replaces that built-in (the official Save
    /// floater permits it) — the row shows the custom's values.
    private var shownPresets: [CameraPresetValue] {
        let settings = bridge.cameraPresetSettings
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

    private var isCustomName: Bool {
        bridge.cameraPresetSettings.customs.contains { $0.name == newPresetName }
    }

    var body: some View {
        NavigationStack {
            List {
                presetsSection
                saveSection
                resetSection
                leapSection
                if let status {
                    Section {
                        Text(status)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Camera")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Refresh") { refresh() }
                        .accessibilityLabel("Refresh camera presets and the camera read-out")
                }
            }
            .onAppear { refresh() }
        }
    }

    // MARK: - Presets

    private var presetsSection: some View {
        Section {
            ForEach(shownPresets) { preset in
                HStack {
                    VStack(alignment: .leading) {
                        Text(preset.name)
                            .font(.body)
                        Text(presetSummary(preset))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if preset.name == bridge.cameraPresetSettings.activeName {
                        Text("Active")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .accessibilityLabel("\(preset.name), active preset")
                    }
                    Button("Apply") {
                        apply(preset)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Apply preset \(preset.name)")
                }
            }
        } header: {
            Text("Camera presets")
        } footer: {
            // The FoV slider lives in the camera floater — the
            // follow-up, not this chunk. FoV is shown per preset
            // (read-only) above; it is never edited here.
            Text("Presets resolve against your avatar: the camera sits behind, beside, or in front of you and looks at the focus point. FoV is shown, not edited — the slider comes with the camera floater.")
        }
    }

    // MARK: - Save a custom preset

    private var saveSection: some View {
        Section {
            TextField("Preset name", text: $newPresetName)
                .accessibilityLabel("New preset name")
            Stepper("Camera X \(newCameraX, specifier: "%.2f")", value: $newCameraX, in: -10...10, step: 0.1)
            Stepper("Camera Y \(newCameraY, specifier: "%.2f")", value: $newCameraY, in: -10...10, step: 0.1)
            Stepper("Camera Z \(newCameraZ, specifier: "%.2f")", value: $newCameraZ, in: -10...10, step: 0.1)
            Stepper("Focus X \(newFocusX, specifier: "%.2f")", value: $newFocusX, in: -10...10, step: 0.1)
            Stepper("Focus Y \(newFocusY, specifier: "%.2f")", value: $newFocusY, in: -10...10, step: 0.1)
            Stepper("Focus Z \(newFocusZ, specifier: "%.2f")", value: $newFocusZ, in: -10...10, step: 0.1)
            Button("Save preset") {
                saveCustom()
            }
            .buttonStyle(.bordered)
            .disabled(newPresetName.trimmingCharacters(in: .whitespaces).isEmpty)
            .accessibilityLabel("Save custom preset")
            Button("Copy active preset into the form") {
                copyActiveIntoForm()
            }
            .accessibilityLabel("Copy the active preset's offsets into the save form")
            // Built-ins cannot be deleted — only customs, and only
            // from here, by exact name. Reset (below) restores a
            // replaced built-in.
            if isCustomName {
                Button("Delete custom preset \"\(newPresetName)\"", role: .destructive) {
                    deleteCustom()
                }
                .accessibilityLabel("Delete custom preset \(newPresetName)")
            }
        } header: {
            Text("Save a custom preset")
        } footer: {
            Text("Offsets are in your avatar's frame: X is forward (negative is behind you), Y is side (positive is left), Z is up. Saving under a built-in's name replaces it — Reset restores it. The file is per account; the format is the core's `# linkpoint-camera-presets v1`.")
        }
    }

    // MARK: - Reset

    private var resetSection: some View {
        Section {
            Button("Reset to defaults", role: .destructive) {
                bridge.resetCameraPresets()
                refresh()
                status = "Presets reset — Rear View active, custom presets removed."
            }
            .accessibilityLabel("Reset camera presets to defaults")
        } footer: {
            Text("Reset restores Rear View as the active preset and drops every custom preset.")
        }
    }

    // MARK: - LEAP read-out (read-only)

    private var leapSection: some View {
        Section {
            if let reply = bridge.leapCameraReply {
                Text("Position \(formatVec(reply.position))")
                    .font(.caption)
                    .monospaced()
                Text("Rotation \(formatQuat(reply.rotation))")
                    .font(.caption)
                    .monospaced()
                Text("FoV \(reply.fov, specifier: "%.4f") rad (\(reply.fov * 180 / .pi, specifier: "%.1f")°)")
                    .font(.caption)
                    .monospaced()
                Text("Focus \(formatVec(reply.focusPosition))")
                    .font(.caption)
                    .monospaced()
            } else {
                Text("No camera state yet — apply a preset first.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Camera read-out (LEAP getCamera)")
        } footer: {
            Text("The official viewer's LLAgent/getCamera reply, read-only: position, rotation, field of view, and focus in agent coordinates. The LEAP transport itself does not exist in this shell — this is the read-out, not a live script channel.")
        }
    }

    // MARK: - Actions

    private func presetSummary(_ preset: CameraPresetValue) -> String {
        let c = preset.cameraOffset
        let f = preset.focusOffset
        let degrees = preset.fovRadians * 180 / .pi
        return "Camera (\(c.x, specifier: "%.2f"), \(c.y, specifier: "%.2f"), \(c.z, specifier: "%.2f")) · Focus (\(f.x, specifier: "%.2f"), \(f.y, specifier: "%.2f"), \(f.z, specifier: "%.2f")) · FoV \(degrees, specifier: "%.0f")°"
    }

    private func formatVec(_ v: [Double]) -> String {
        guard v.count == 3 else { return "(—)" }
        return String(format: "(%.2f, %.2f, %.2f)", v[0], v[1], v[2])
    }

    private func formatQuat(_ q: [Double]) -> String {
        guard q.count == 4 else { return "(—)" }
        return String(format: "(%.3f, %.3f, %.3f, %.3f)", q[0], q[1], q[2], q[3])
    }

    private func apply(_ preset: CameraPresetValue) {
        if bridge.applyCameraPreset(preset.name) {
            refresh()
            status = "Applied \"\(preset.name)\"."
        } else {
            status = "No camera preset named \"\(preset.name)\"."
        }
    }

    private func saveCustom() {
        let name = newPresetName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        let preset = CameraPresetValue(
            name: name,
            cameraOffset: CameraVec3(x: Float(newCameraX), y: Float(newCameraY), z: Float(newCameraZ)),
            focusOffset: CameraVec3(x: Float(newFocusX), y: Float(newFocusY), z: Float(newFocusZ))
        )
        if bridge.saveCameraPreset(preset) {
            refresh()
            status = "Saved \"\(name)\"."
        } else {
            status = "Could not save \"\(name)\"."
        }
    }

    private func deleteCustom() {
        let name = newPresetName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        if bridge.deleteCameraPreset(name) {
            newPresetName = ""
            refresh()
            status = "Deleted \"\(name)\"."
        } else {
            status = "Built-in presets can't be deleted — Reset restores the defaults."
        }
    }

    private func copyActiveIntoForm() {
        let active = bridge.cameraPresetSettings.activePreset()
        newPresetName = active.name
        newCameraX = Double(active.cameraOffset.x)
        newCameraY = Double(active.cameraOffset.y)
        newCameraZ = Double(active.cameraOffset.z)
        newFocusX = Double(active.focusOffset.x)
        newFocusY = Double(active.focusOffset.y)
        newFocusZ = Double(active.focusOffset.z)
    }

    private func refresh() {
        bridge.refreshCameraState()
        // Keep the save form honest: when it is untouched, it
        // defaults to the active preset's values (the Rear View
        // numbers at first open).
        if newPresetName.isEmpty {
            let active = bridge.cameraPresetSettings.activePreset()
            newCameraX = Double(active.cameraOffset.x)
            newCameraY = Double(active.cameraOffset.y)
            newCameraZ = Double(active.cameraOffset.z)
            newFocusX = Double(active.focusOffset.x)
            newFocusY = Double(active.focusOffset.y)
            newFocusZ = Double(active.focusOffset.z)
        }
    }
}
