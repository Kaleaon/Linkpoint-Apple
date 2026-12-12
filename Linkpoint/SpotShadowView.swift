// Linkpoint for iOS — Settings SHADOW DETAIL section (E-3, design §6, mirror cycle 25).
//
// The Settings · 4030 GRAPHICS SHADOW DETAIL sub-section from the
// Android trunk (`MoreScreens.kt` Settings screen, sessions
// 241/242, over the viewer's `RenderShadowDetail`), translated
// into iOS parameters (never a copy of the Compose code): the
// three levels under their viewer labels (0 None / 1 Sun/Moon /
// 2 Sun/Moon + Projectors) in a sheet from the connected view —
// the same sheet-per-section pattern as Camera / Text Mode / LOD
// / Voice moderation / Privacy / Motion Smoothing / Language,
// because there is no unified Settings screen in the iOS shell
// yet (session 361 F361.10). SwiftUI Picker, no UIKit; the sheet
// dismisses by swipe-down, which discards nothing — there is no
// draft, because the tap writes the value at once.
//
// LIVE ROWS (not the U-68 disabled shape): the setting is global
// (`UserDefaults`, `linkpoint.shadowDetail` — the viewer's
// `RenderShadowDetail` is viewer-wide, not per-account) and the
// bridge holds it as published state, so a tap persists it
// immediately (`SessionBridge.setShadowDetail`) and the next
// light sync re-selects the ≤ 2 shadow winners. There is no save
// button and nothing staged: the row IS the control.
//
// HONEST LINES (carried verbatim from the trunk, not softened):
// - Level 1 "Sun/Moon" enables the sun's 4-split shadow map
//   (mirror cycle 40, E-7 — `SunShadow.swift` resolves the
//   options and the bridge's `syncSunShadow` decides re-apply;
//   the Filament Metal application is the renderer remainder).
// - Spot shadows arrive with the 3D view (M3): the setting is
//   stored now and the sync decision is computed per frame, but
//   no Filament shadow map exists yet — there is no world view
//   to apply the `castShadows` the sync issues. The live count
//   below is the sync's winner set, not a rendered map.
// - A slot change snaps — the viewer's `PROJECTOR_SHADOW_FADE`
//   cross-fade has no Filament analogue. `LightFade` still fades
//   the light's intensity; only the shadow appears/disappears
//   with the slot.

import SwiftUI

/// Settings → GRAPHICS → SHADOW DETAIL sub-section
/// (SETTINGS · 4030, E-3 spot shadows). Live rows: a tap writes
/// the global value at once (`bridge.setShadowDetail`) and the
/// next light sync re-selects the ≤ 2 winners. Level 1 enables
/// the sun's 4-split shadow map and its row says so.
struct SpotShadowView: View {
    @Environment(RenderingSettingsStore.self) private var renderingSettingsStore

    var body: some View {
        Form {
            Section {
                ShadowDetailPicker()
            } header: {
                Text("SHADOW DETAIL")
                    .accessibilityAddTraits(.isHeader)
            } footer: {
                Text("The viewer's RenderShadowDetail — 0 None, 1 Sun/Moon, 2 Sun/Moon + Projectors. Spot shadows run at 2; level 1 enables the sun's 4-split shadow map. Takes effect on the next environment sync, no restart.")
                    .linkpointFont(.footnote)
            }
            Section {
                SpotShadowMapsStatusView()
            } header: {
                Text("SHADOW MAPS")
                    .accessibilityAddTraits(.isHeader)
            } footer: {
                if let options = renderingSettingsStore.sunShadowOptions {
                    Text("Sun shadows \(renderingSettingsStore.sunShadowsActive ? "on" : "off") — 4-split map \(options.mapSize)×\(options.mapSize), fractions \(options.splitFractions.map { String(format: "%.3f", $0) }.joined(separator: ", ")). The environment dome (sky / water / clouds / stars) never casts or receives.")
                        .linkpointFont(.footnote)
                } else {
                    Text("Sun shadows apply at the next environment sync — the 4-split map is resolved there. The environment dome (sky / water / clouds / stars) never casts or receives.")
                        .linkpointFont(.footnote)
                }
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .linkpointSheetChrome(title: "Shadow Detail")
    }
}

/// Shared inline shadow-detail picker used by both `SpotShadowView`
/// and `GraphicsSettingsView`.
struct ShadowDetailPicker: View {
    @Environment(RenderingSettingsStore.self) private var renderingSettingsStore

    var body: some View {
        // The three levels under their viewer labels,
        // in viewer order — the rows are verbatim from
        // `shadowDetailLevels`, never paraphrased here.
        Picker("Shadow detail", selection: Binding(
            get: { renderingSettingsStore.shadowDetail },
            set: { renderingSettingsStore.setShadowDetail($0) }
        )) {
            ForEach(shadowDetailLevels, id: \.value) { level in
                VStack(alignment: .leading, spacing: 2) {
                    Text(level.label)
                        .linkpointFont(.body)
                    Text(level.note)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                }
                .tag(level.value)
            }
        }
        .pickerStyle(.inline)
        .accessibilityLabel("Shadow detail")
        .accessibilityIdentifier("settings_shadow_detail_picker")
    }
}

/// Shared spot-shadow winner readout used by both `SpotShadowView`
/// and `GraphicsSettingsView`.
struct SpotShadowMapsStatusView: View {
    @Environment(RenderingSettingsStore.self) private var renderingSettingsStore

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Spot shadow maps in use")
                .linkpointFont(.headline)
                .linkpointHeading(.h3)
            Text("\(renderingSettingsStore.spotShadowWinners.count) of \(maxSpotShadows) — the ≤ 2 winning spots by projected pixel area, gated on shadow detail ≥ 2. The count is the sync's winner set; no Filament shadow map exists yet, because there is no 3D view to apply the castShadows the sync issues — spot shadows arrive with the 3D view (M3).")
                .linkpointFont(.footnote)
                .foregroundStyle(.secondary)
            Text("Slot changes snap — the viewer's PROJECTOR_SHADOW_FADE cross-fade has no Filament analogue. LightFade still fades the light's intensity; only the shadow appears or disappears with the slot.")
                .linkpointFont(.footnote)
                .foregroundStyle(.secondary)
        }
    }
}
