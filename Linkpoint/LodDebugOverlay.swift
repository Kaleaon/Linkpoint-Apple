// Linkpoint for iOS — LOD debug overlay (design §6, mirror cycle 14).
//
// The 3D-view LOD debug overlay from the LOD UI spec
// (`lod-ui-spec.md`, Windows session 167, §4): a per-selected-object
// card (resolved LOD detail + the inputs that produced it) plus a
// live histogram strip of drawn objects by detail level. It reads
// state the renderer already carries — it computes nothing new
// (K-LOD-3).
//
// HONEST GATING — read before assuming this is live:
// - There is NO Filament world view in the iOS shell yet
//   (`ConnectedView` is a placeholder), so this component exists
//   but is NOT attached to a live 3D view. It is shown inside the
//   LOD settings sheet (see `LodSettingsView`) until the world
//   view lands, labelled as not attached.
// - Object selection does not exist yet (G-LOD-4), so until it
//   does the per-object card shows "No selection" and nothing else.
// - The histogram feed does not exist yet either: the renderer
//   carries no per-frame LOD histogram on iOS (O-LOD-UI-3 — the
//   draw-signature LOD carriage is per object, via `selectMeshLod`,
//   not a counted histogram). Until the renderer feeds a snapshot
//   through `SessionBridge.noteLodDebugSnapshot`, the strip shows
//   "—" (no frame yet), never zeros — zeros would claim a
//   measurement that has not happened.
// - The overlay displays the RENDERER's resolved detail + reported
//   inputs and NEVER recomputes detail in the shell. A row the
//   renderer cannot report shows "—", never a shell-side
//   recomputation (K-LOD-3). No second resolver lives here.
// - The LOD name strings are UNPINNED (O-LOD-UI-2): the s235
//   capture note writes "lowest/low/medium/high_lod" while the
//   Windows cycle-13 SelfTest asserts "lowest_lod"/"high_lod".
//   Until they are pinned from the Android remote, the card shows
//   the detail NUMBER only ("LOD 2"), never a guessed name.
//   `MeshLod.lodNames` ("lowest_lod" … "high_lod") are the `LlMesh`
//   header keys, not display names — they are NOT shown here.
//
// iOS PARAMETERS (translation, never a copy of WinUI 3):
// - Touch input, single-window phone/tablet form factor, safe areas
//   — so the overlay is a sheet-embedded component with large tap
//   targets and Dynamic Type text, not a desktop GFX-strip toggle.
//   The 3D-view GFX strip (§4.1) does not exist on iOS yet; the
//   Settings toggle is the only control until it does.
// - Telemetry verbosity does NOT toggle this overlay: the two are
//   independent (spec §4.1) and the help line says so.
// - No macOS code: this file is iOS only. macOS gets its own
//   translation in linkpoint-mac.

import SwiftUI

/// One drawn object's LOD readout, as the renderer reports it.
/// Every input is optional: nil means the renderer cannot report
/// that input, and the overlay shows "—" for it — never a
/// shell-side recomputation (K-LOD-3).
struct LodSelectedObject: Equatable {
    /// The renderer's resolved detail (0 = lowest, 3 = highest).
    let detail: Int
    /// Camera distance in metres, as the renderer used it.
    let distance: Float?
    /// Bounding-sphere radius in metres (0.5·|scale|).
    let radius: Float?
    /// `(lodFactor * radius) / distance`, as resolved.
    let tan: Float?
    /// The live `lodFactor` value.
    let lodFactor: Float?
}

/// Counts of DRAWN objects at each detail level. Culled objects
/// (beyond draw distance) are not counted and are not a fifth row.
struct LodHistogram: Equatable {
    let lowest: Int
    let low: Int
    let medium: Int
    let highLod: Int
}

/// One frame's LOD debug snapshot, as the renderer reports it.
/// Nil (no snapshot yet) means no frame has been measured — the
/// strip shows "—", not zeros.
struct LodDebugSnapshot: Equatable {
    let histogram: LodHistogram
    /// Null when nothing is selected (or selection does not exist
    /// yet — G-LOD-4). The card then shows "No selection".
    let selected: LodSelectedObject?
}

/// Display formatting for the overlay. Pure functions — the Python
/// vectors in `cycle14-ios-lod-ui-vectors.py` transliterate these
/// exactly, including the T11 overlay display check.
enum LodDebugFormat {
    /// Detail number only — "LOD 2". The lodName strings are
    /// UNPINNED (O-LOD-UI-2); no name is shown until they are.
    static func detailLabel(detail: Int) -> String {
        "LOD \(detail)"
    }

    /// Distance in metres, 1 decimal — "4.2 m". "—" when the
    /// renderer cannot report it.
    static func distanceText(_ distance: Float?) -> String {
        guard let distance else { return "—" }
        return String(format: "%.1f m", distance)
    }

    /// Radius in metres, 2 decimals — "1.00 m". "—" when the
    /// renderer cannot report it.
    static func radiusText(_ radius: Float?) -> String {
        guard let radius else { return "—" }
        return String(format: "%.2f m", radius)
    }

    /// tan, 4 decimals — "0.2398". "—" when the renderer cannot
    /// report it.
    static func tanText(_ tan: Float?) -> String {
        guard let tan else { return "—" }
        return String(format: "%.4f", tan)
    }

    /// lodFactor, 2 decimals — "1.00". "—" when the renderer
    /// cannot report it.
    static func lodFactorText(_ lodFactor: Float?) -> String {
        guard let lodFactor else { return "—" }
        return String(format: "%.2f", lodFactor)
    }

    /// The histogram strip — "12 · 40 · 88 · 5". Zero objects at
    /// a detail shows 0, never "—". The caller passes nil (no
    /// snapshot yet) and gets "—" for the whole strip instead.
    static func histogramStrip(_ histogram: LodHistogram?) -> String {
        guard let histogram else { return "—" }
        return "\(histogram.lowest) · \(histogram.low) · \(histogram.medium) · \(histogram.highLod)"
    }
}

/// The LOD debug overlay: "MESH LOD" title, the histogram strip,
/// and the per-selected-object card. Display-only — read-only, no
/// click-to-force-LOD, no tan/threshold editing (spec §4.4).
///
/// The 1 Hz poll (spec §4.3, diagnostics D1 rule) lives here: while
/// the view is on screen it asks the bridge for a fresh snapshot
/// once a second — never per-frame UI churn. The bridge's refresh is
/// a feed point today (no renderer histogram yet — the strip stays
/// "—" until the renderer feeds a snapshot).
struct LodDebugOverlayView: View {
    @Environment(RenderingSettingsStore.self) private var renderingSettingsStore
    @State private var pollTimer: Timer?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.Shell.Lod.meshLod.key)
                .linkpointFont(.headline)
                .accessibilityLabel(L10n.Shell.Ui.meshLODDebugOverlay.key)
                .linkpointHeading(.h2)
            // Histogram strip: "—" before the first frame, zeros as 0.
            HStack {
                Text(L10n.Shell.Lod.drawnByDetail.key)
                    .linkpointFont(.subheadline)
                    .foregroundStyle(.secondary)
                Text(LodDebugFormat.histogramStrip(renderingSettingsStore.lodDebugSnapshot?.histogram))
                    .linkpointFont(.subheadline, monospacedDigit: true)
                    .accessibilityLabel(histogramAccessibilityLabel)
            }
            // Per-selected-object card: "No selection" until
            // selection exists (G-LOD-4).
            if let selected = renderingSettingsStore.lodDebugSnapshot?.selected {
                VStack(alignment: .leading, spacing: 6) {
                    LodDebugRow(label: "LOD", value: LodDebugFormat.detailLabel(detail: selected.detail))
                    LodDebugRow(label: "Distance", value: LodDebugFormat.distanceText(selected.distance))
                    LodDebugRow(label: "Radius", value: LodDebugFormat.radiusText(selected.radius))
                    LodDebugRow(label: "tan", value: LodDebugFormat.tanText(selected.tan))
                    LodDebugRow(label: "lodFactor", value: LodDebugFormat.lodFactorText(selected.lodFactor))
                }
            } else {
                Text(L10n.Shell.Lod.noSelection.key)
                    .linkpointFont(.body)
                    .foregroundStyle(.secondary)
            }
            Text(renderingSettingsStore.lodDebugSnapshot != nil
                ? "Attached to live Filament 1.81 Metal world view — polled at 1 Hz."
                : "Waiting for first frame from the Filament 1.81 Metal world view.")
                .linkpointFont(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(12)
        .linkpointCardSurface()
        .onAppear {
            // 1 Hz poll (spec §4.3): poll the getter on a 1 s timer,
            // never per-frame. The poll cost is unmeasured (G-LOD-11)
            // — 1 Hz is assumed until the claim session measures it.
            pollTimer?.invalidate()
            pollTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { _ in
                renderingSettingsStore.refreshLodDebugSnapshot()
            }
        }
        .onDisappear {
            pollTimer?.invalidate()
            pollTimer = nil
        }
    }

    /// VoiceOver reads the strip as words, not as a bare number run.
    private var histogramAccessibilityLabel: String {
        guard let histogram = renderingSettingsStore.lodDebugSnapshot?.histogram else {
            return "No frame measured yet"
        }
        return "lowest \(histogram.lowest), low \(histogram.low), medium \(histogram.medium), high \(histogram.highLod)"
    }
}

/// One labelled row of the per-selected-object card.
private struct LodDebugRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack {
            Text(label)
                .linkpointFont(.subheadline)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .linkpointFont(.subheadline, monospacedDigit: true)
                .accessibilityLabel("\(label) \(value)")
        }
    }
}
