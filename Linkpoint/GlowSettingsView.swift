// Linkpoint for iOS — Settings GLOW / BLOOM section (E-5, design §6,
// mirror cycle 45).
//
// The Settings → Graphics glow / bloom toggle from the Android trunk
// (`MoreScreens.kt` Settings screen, session 256, over the viewer's
// `RenderGlow`), translated into iOS parameters (never a copy of the
// Compose code): a single Toggle in a sheet from the connected view
// — the same sheet-per-section pattern as Camera / Text Mode / LOD /
// Shadow detail, because there is no unified Settings screen in the
// iOS shell yet (session 361 F361.10). SwiftUI Toggle (touch input,
// 44 pt target, no keyboard path needed); single-window phone/tablet
// form factor; safe areas handled by the NavigationStack; the sheet
// dismisses by swipe-down, which discards nothing — there is no
// draft, because the tap writes the value at once.
//
// LIVE ROW (not the U-68 disabled shape): the setting is persisted
// globally (`GlowPreferences`, one fixed `linkpoint.glowOn` key in
// UserDefaults — the interim convention, scope UNDECIDED per
// O-LOD-UI-4) and the bridge holds it as published state, so a tap
// persists it immediately (`SessionBridge.setGlowOn`) and the next
// glow sync re-resolves the bloom options. There is no save button
// and nothing staged: the row IS the control.
//
// The toggle is the ONLY glow control: the other eleven
// `RenderGlow*` settings stay fixed at their viewer defaults
// (`GlowSettings`) — no width knob, no noise path, no minLuminance
// control (see `Glow.swift`: each is inert or has no Filament
// analogue, and the viewer never reads `RenderGlowMinLuminance`).
//
// HONEST LINES (carried verbatim from the trunk, not softened):
// - Off restores the post-processing-off view: the trunk's
//   materials already output display-ready colour, so nothing else
//   changes when glow is off.
// - On applies Filament's built-in bloom with the 1.0 threshold —
//   it blooms ANY pixel over 1.0, not only glowing faces, while the
//   viewer blooms only the glow alpha (auto-glow inert at the
//   defaults). In practice the threshold fires on glowing faces
//   because the materials stay ≤ 1.0 without the `uGlow` additive;
//   on-device tuning is owed, not faked.
// - No Filament world view exists yet — the toggle is stored now
//   and the sync decision is computed per frame, but no bloom is
//   rendered until the Metal world view lands. The live state below
//   is the sync's resolved options, not a rendered bloom.
//
// PERSISTENCE — DECIDED (Apple loop session 407, ~20:40 CST;
// implemented in the staged files by mirror cycle 46): GLOBAL AS
// INTERIM — one fixed `linkpoint.glowOn` key, scope UNDECIDED
// (O-LOD-UI-4), matching the Android trunk (`Prefs.glowOn`),
// macOS (`linkpoint.glowSettings`) and Windows (single `glowOn`
// property). The cycle-45 brief's per-account direction is
// superseded by that landed evidence. The view does not care
// either way — it only talks to the bridge.

import SwiftUI

/// Settings → GRAPHICS → GLOW / BLOOM sub-section (E-5). Live row:
/// a tap writes the global value at once
/// (`bridge.setGlowOn`) and the next glow sync re-resolves the
/// bloom options. On: "Glowing faces bloom — bright faces soften
/// into the scene". Off: "Off — no bloom post-processing".
struct GlowSettingsView: View {
    @Environment(RenderingSettingsStore.self) private var renderingSettingsStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    AccessibleSwitchRow(
                        title: "Glow / bloom",
                        isOn: Binding(
                            get: { renderingSettingsStore.glowOn },
                            set: { renderingSettingsStore.setGlowOn($0) }
                        ),
                        summary: renderingSettingsStore.glowOn
                            ? "Glowing faces bloom — bright faces soften into the scene"
                            : "Off — no bloom post-processing"
                    )
                } header: {
                    Text("Graphics")
                        .accessibilityAddTraits(.isHeader)
                } footer: {
                    // The honest mismatch, in the user's face, not
                    // in a doc: the bloom threshold fires on any
                    // pixel over 1.0, not only glowing faces. The
                    // materials stay at or below 1.0 without glow,
                    // so in practice this blooms glowing faces —
                    // on-device tuning is still owed.
                    Text("Bloom fires on any pixel brighter than 1.0 — in practice, glowing faces. The viewer's own glow pass is alpha-driven; Filament has no equivalent, so the threshold is the selection mechanism.")
                }
            }
            .navigationTitle("Glow / bloom")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
    }
}
