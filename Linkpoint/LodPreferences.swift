// Linkpoint for iOS — mesh LOD preferences (design §6, mirror cycle 14).
//
// The shell-side LOD settings for the LOD UI spec
// (`lod-ui-spec.md`, Windows session 167): the three persisted prefs
// of the Settings LOD section (SETTINGS · 4030) — `renderVolumeLodFactor`,
// `drawDistance`, `showLodDebug`. This file is the model + the mapping
// only; the settings UI that edits these values is `LodSettingsView.swift`.
//
// VIEWER VALUES, verbatim from the spec (design §6 / official viewer):
// - `RenderVolumeLODFactor` defaults to 1.0 (`settings.xml:10285-10294`),
//   clamped ≥ 0.01 in `llappviewer.cpp:570`. MAX_LOD_FACTOR is UNPINNED
//   (O-LOD-UI-1) — until it is pinned the slider caps at 4.0 and the cap
//   is labelled a Linkpoint choice, never viewer parity.
// - `RenderAvatarLODFactor` = 0.5 (raw read, design §6) has NO trunk
//   model — no avatar LOD exists in `MeshLod`. The avatar control is
//   shown DISABLED with the honest line and its 0.5 default is NOT
//   persisted and NOT wired to the mesh `lodFactor` (K-LOD-2 is about
//   draw distance, but the same conflation rule applies: avatar LOD
//   and mesh LOD are separate viewer prefs with separate defaults).
// - Draw distance defaults to 192 (the trunk's MAX_DISTANCE); the
//   16–512 m slider range is a Linkpoint choice until the viewer's
//   draw-distance pref is pinned (G-LOD-9). Draw distance is NOT
//   `lodFactor` (K-LOD-2): it removes objects, `lodFactor` degrades them.
//
// Persistence follows the shell's settings-store pattern (the same as
// `AnimeshPreferences` / `MacroPreferences` / `TextModePreferences`):
// one JSON blob per grid + avatar name in UserDefaults. Whether the
// LOD prefs are per-machine or per-account is UNDECIDED (O-LOD-UI-4)
// — the per-account key shape is the shell's existing store, not a
// decision of the scope question; if Joe decides per-machine, only
// the key changes, not the values.
//
// The histogram and the selected-object readout are session state,
// never persisted: on logout they are gone, and on the next login the
// overlay starts at "—" until the first frame (spec §7).

import Foundation

/// The shell's mesh LOD preferences: the three persisted prefs of the
/// Settings LOD section, in Swift types.
struct LodPreferences: Codable, Equatable {
    /// `RenderVolumeLODFactor` — the multiplier on
    /// `(lodFactor * radius) / distance`. Viewer default 1.0.
    var lodFactor: Float
    /// Draw distance in metres — the trunk's distance cull. Default 192.
    var drawDistance: Int
    /// Show the LOD debug overlay on the 3D view. Default off.
    var showLodDebug: Bool

    /// `RenderVolumeLODFactor` default, reconciled with
    /// `WorldRenderOptimization.defaultLodFactor` (1.25x) so
    /// `GraphicsRenderPreferences` is the single source of truth.
    static let defaultLodFactor: Float = WorldRenderOptimization.defaultLodFactor
    /// Minimum `RenderVolumeLODFactor`, aligned with
    /// `WorldRenderOptimization.minLodFactor` (0.5x).
    static let minLodFactor: Float = WorldRenderOptimization.minLodFactor
    /// Slider cap for `lodFactor` until MAX_LOD_FACTOR is pinned
    /// (O-LOD-UI-1). A LINKPOINT CHOICE, never presented as viewer
    /// parity — the viewer's upper clamp is unpinned.
    static let maxLodFactor: Float = WorldRenderOptimization.maxLodFactor
    /// The viewer's `RenderAvatarLODFactor` default, shown on the
    /// DISABLED avatar control only. NOT persisted, NOT wired to the
    /// mesh `lodFactor` — avatar LOD is not modelled yet.
    static let defaultAvatarLodFactor: Float = 0.5
    /// Draw-distance default, reconciled with
    /// `WorldRenderOptimization.defaultDrawDistanceMeters` (128 m).
    static let defaultDrawDistance: Int = Int(WorldRenderOptimization.defaultDrawDistanceMeters)
    /// Draw-distance slider minimum, aligned with
    /// `WorldRenderOptimization.minDrawDistanceMeters` (32 m).
    static let minDrawDistance: Int = Int(WorldRenderOptimization.minDrawDistanceMeters)
    /// Draw-distance slider maximum, aligned with
    /// `WorldRenderOptimization.maxDrawDistanceMeters` (512 m).
    static let maxDrawDistance: Int = Int(WorldRenderOptimization.maxDrawDistanceMeters)

    /// The reconciled defaults (1.25x LOD, 128 m draw distance).
    static let `default` = LodPreferences(
        lodFactor: defaultLodFactor,
        drawDistance: defaultDrawDistance,
        showLodDebug: false
    )

    /// Reconcile LOD preferences against `GraphicsRenderPreferences` as
    /// the single source of truth for `lodFactor` and `drawDistance`,
    /// preserving the shell-only `showLodDebug` flag.
    static func reconciled(
        with graphics: GraphicsRenderPreferences,
        showLodDebug: Bool
    ) -> LodPreferences {
        let clampedGraphics = graphics.clamped()
        return LodPreferences(
            lodFactor: clampedGraphics.lodFactor,
            drawDistance: Int(clampedGraphics.drawDistanceMeters.rounded()),
            showLodDebug: showLodDebug
        ).clamped()
    }

    /// Clamp every field into its valid range: `lodFactor` to
    /// 0.01–4.0 (the 4.0 cap is the Linkpoint choice, O-LOD-UI-1),
    /// `drawDistance` to 16–512 m.
    func clamped() -> LodPreferences {
        LodPreferences(
            lodFactor: min(max(lodFactor, Self.minLodFactor), Self.maxLodFactor),
            drawDistance: min(max(drawDistance, Self.minDrawDistance), Self.maxDrawDistance),
            showLodDebug: showLodDebug
        )
    }

    init(lodFactor: Float, drawDistance: Int, showLodDebug: Bool) {
        self.lodFactor = lodFactor
        self.drawDistance = drawDistance
        self.showLodDebug = showLodDebug
    }

    // MARK: - Per-account persistence (UserDefaults)

    private static let prefsDomain = "lod"

    /// One key per account: the grid key and the avatar name the
    /// bridge logged in with. No password or token ever lives here.
    /// The per-account shape is the shell's existing settings store,
    /// NOT a decision of the open scope question (O-LOD-UI-4).
    static func prefsKey(gridKey: String, name: String) -> String {
        AccountUserDefaults.key(domain: prefsDomain, gridKey: gridKey, name: name)
    }

    /// Load the stored preferences for an account, or the viewer
    /// defaults when nothing was ever stored. A stored value outside
    /// its range is clamped, never trusted as-is.
    static func load(gridKey: String, name: String, defaults: UserDefaults = .standard) -> LodPreferences {
        AccountUserDefaults.loadJSON(
            LodPreferences.self,
            domain: prefsDomain,
            gridKey: gridKey,
            name: name,
            defaultValue: .default,
            defaults: defaults
        ).clamped()
    }

    /// Store these preferences for an account.
    func save(gridKey: String, name: String, defaults: UserDefaults = .standard) {
        AccountUserDefaults.saveJSON(
            self,
            domain: Self.prefsDomain,
            gridKey: gridKey,
            name: name,
            defaults: defaults
        )
    }
}
