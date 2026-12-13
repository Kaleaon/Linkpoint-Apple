// Linkpoint for iOS — Settings LOD section (design §6, mirror cycle 14).
//
// The Settings LOD section (SETTINGS · 4030) from the LOD UI spec
// (`lod-ui-spec.md`, Windows session 167, §3): the `lodFactor`
// slider, the DISABLED avatar LOD factor control, the draw-distance
// slider, and the `showLodDebug` toggle — one value, persisted in
// the shell settings store (`LodPreferences`), taking effect on the
// next frame with no relog.
//
// iOS PARAMETERS (translation, never a copy of WinUI 3):
// - There is no unified Settings screen in the iOS shell yet, so
//   this section lives as its own sheet from the connected view —
//   the same pattern as the Camera and Text Mode sheets. A unified
//   Settings screen is the follow-up that hosts this section under
//   its SETTINGS · 4030 heading.
// - Touch input, single-window phone/tablet form factor, safe areas:
//   sliders are full-width with large tap targets and Dynamic Type
//   text; the sheet dismisses by swipe-down, which discards nothing
//   — every change is saved immediately, so there is no draft to
//   lose (unlike the camera floater's edit-cancel draft).
// - The debug overlay (§4) is shown below the section while
//   `showLodDebug` is on — labelled as not attached to a live 3D
//   view, because there is no Filament world view yet. The 3D-view
//   GFX strip toggle (§4.1) does not exist on iOS yet; this
//   Settings toggle is the only control until it does.
//
// HONEST LINES (carried verbatim from the spec, not softened):
// - lodFactor cap 4.0 is a Linkpoint choice (O-LOD-UI-1 —
//   MAX_LOD_FACTOR unpinned), never viewer parity.
// - Avatar LOD: "Avatar LOD is not modelled yet" — the control is
//   DISABLED, its 0.5 default is shown but NOT persisted and NOT
//   wired to the mesh `lodFactor`.
// - Draw distance: "Distance cull only — frustum culling is a
//   later chunk" (G-LOD-6). Draw distance is NOT lodFactor
//   (K-LOD-2): it removes objects, lodFactor degrades them.
// - Telemetry verbosity does NOT toggle the overlay (spec §4.1).

import SwiftUI

/// Settings → LOD section (SETTINGS · 4030). Edits the bridge's
/// LOD preferences live: every change is clamped, persisted under
/// the logged-in account, and applied to the renderer on the next
/// frame — no relog, no rebuild.
struct LodSettingsView: View {
    @Environment(RenderingSettingsStore.self) private var renderingSettingsStore
    @State private var lodFactorDraft: Float = LodPreferences.defaultLodFactor
    @State private var drawDistanceDraft: Double = Double(LodPreferences.defaultDrawDistance)
    @State private var showLodDebugDraft: Bool = false

    var body: some View {
        Form {
                Section {
                    // lodFactor — RenderVolumeLODFactor (spec §3.1).
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("LOD factor")
                            Spacer()
                            Text(LodDebugFormat.lodFactorText(lodFactorDraft))
                                .linkpointFont(.body, monospacedDigit: true)
                                .accessibilityLabel("L O D factor \(LodDebugFormat.lodFactorText(lodFactorDraft))")
                        }
                        Slider(
                            value: $lodFactorDraft,
                            in: LodPreferences.minLodFactor...LodPreferences.maxLodFactor,
                            step: 0.01,
                            onEditingChanged: { _ in renderingSettingsStore.setLodFactor(lodFactorDraft) }
                        )
                        .accessibilityLabel("L O D factor")
                        .accessibilityValue(LodDebugFormat.lodFactorText(lodFactorDraft))
                        Text("Raises how long objects hold higher detail as you move away. Cap 4.0 is a Linkpoint choice — the viewer's upper clamp is unpinned.")
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Button("RESET") {
                        lodFactorDraft = LodPreferences.defaultLodFactor
                        renderingSettingsStore.setLodFactor(lodFactorDraft)
                    }
                    .accessibilityLabel("Reset L O D factor to 1.0")
                    // Avatar LOD factor (spec §3.2) — DISABLED until
                    // an avatar-LOD resolver exists. The 0.5 default
                    // is shown, NOT persisted, NOT wired to the mesh
                    // lodFactor.
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Avatar LOD factor")
                            Spacer()
                            Text(LodDebugFormat.lodFactorText(LodPreferences.defaultAvatarLodFactor))
                                .linkpointFont(.body, monospacedDigit: true)
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: .constant(Double(LodPreferences.defaultAvatarLodFactor)), in: 0.01...4.0)
                            .disabled(true)
                            .accessibilityLabel("Avatar L O D factor, disabled")
                        Text("Avatar LOD is not modelled yet — no avatar LOD resolver exists (design §6).")
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    // Draw distance (spec §3.3) — the trunk's
                    // distance cull, NOT lodFactor (K-LOD-2).
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Draw distance")
                            Spacer()
                            Text("\(Int(drawDistanceDraft)) m")
                                .linkpointFont(.body, monospacedDigit: true)
                                .accessibilityLabel("Draw distance \(Int(drawDistanceDraft)) metres")
                        }
                        Slider(
                            value: $drawDistanceDraft,
                            in: Double(LodPreferences.minDrawDistance)...Double(LodPreferences.maxDrawDistance),
                            step: 1,
                            onEditingChanged: { _ in renderingSettingsStore.setDrawDistance(Int(drawDistanceDraft)) }
                        )
                        .accessibilityLabel("Draw distance")
                        .accessibilityValue("\(Int(drawDistanceDraft)) metres")
                        Text("Distance cull only — frustum culling is a later chunk. Draw distance removes objects; LOD factor degrades them.")
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("LOD")
                } footer: {
                    Text("Settings · 4030. No Quality Preset, no texture-discards control, no per-object LOD override — the viewer has none of those for mesh LOD (spec §3.4).")
                }
                Section {
                    Toggle("Show LOD debug", isOn: $showLodDebugDraft)
                        .onChange(of: showLodDebugDraft) { _, newValue in
                            renderingSettingsStore.setShowLodDebug(newValue)
                        }
                        .accessibilityLabel("Show L O D debug overlay")
                    Text("A debug overlay, not a default HUD element. Telemetry verbosity does not toggle it — the two are independent.")
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                }
                if showLodDebugDraft {
                    Section {
                        LodDebugOverlayView()
                    } header: {
                        Text("LOD debug")
                    } footer: {
                        Text("The overlay is shown here until the Filament world view lands — it is not attached to a live 3D view yet.")
                    }
                }
            }
            .linkpointFormSurface()
            .linkpointFont(.body)
            .onAppear {
                // Load the live values into the draft — the bridge
                // owns the persisted prefs; the draft is display state
                // only, and every edit is saved immediately.
                lodFactorDraft = renderingSettingsStore.lodFactor
                drawDistanceDraft = Double(renderingSettingsStore.drawDistance)
                showLodDebugDraft = renderingSettingsStore.showLodDebug
            }
            .linkpointSheetChrome(title: "LOD Settings")
    }
}
