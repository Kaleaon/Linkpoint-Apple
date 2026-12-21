import Foundation

// Mirror cycle 583 (iOS): HUD overlay layout settings.
//
// Android 764e98e0 (direct commit on c2e179b2, titled
// "add HUD overlay layout settings and padding
// configuration"; the same commit also carries BoM layer
// manager, stream cleartext, chat and voice changes —
// queued, not folded into this bounded chunk):
// persisted global HUD scale 0.50...1.75 and horizontal /
// top / bottom edge padding 0...0.30, four padding
// presets, per-edge sliders in 0.02 steps, scale slider
// in 0.05 steps, reset, custom-preset badge, 2D cockpit
// extra insets (padding * 80, max 24), and worn-HUD
// anchor padding in the fit matrix + pick ray so render
// and touch picking move together. Global scale
// multiplies each HUD's per-HUD scale; identical global
// layout updates are a no-op with no revision bump.
//
// iOS parameters: SwiftUI single window, touch first.
// Extra insets ADD to the safe area (notch / Dynamic
// Island / home indicator are never replaced by user
// padding), control targets stay at the 44 pt HIG floor
// regardless of HUD scale, Dynamic Type text is not
// scaled by the HUD scale, and renderer sync defers
// while the scene is not active. Filament/Metal fit and
// picking consume the same anchor plan (live wiring
// owed, G-583-1). Prior credit: HudMeasuredSlotPolicy
// and HudSlotCoordinatorPolicy own measured-slot /
// safe-area clearance; this policy owns only the user
// global scale + edge-padding layer above them.
//
// Defects not copied: Android anchorViewPosition lets
// a NaN aspect/anchor propagate into the matrix, and
// preset lookup does not trim. Both are hardened here
// without changing any in-range value; isDefault reads
// the normalized settings so it always describes the
// effective layout.

enum HudOverlayPaddingPreset: String, CaseIterable, Equatable {
    case none
    case compact
    case comfortable
    case safeInset = "safe_inset"

    var horizontalPadding: Double {
        switch self {
        case .none: return 0
        case .compact: return 0.04
        case .comfortable: return 0.08
        case .safeInset: return 0.14
        }
    }

    var topPadding: Double {
        switch self {
        case .none: return 0
        case .compact: return 0.06
        case .comfortable: return 0.12
        case .safeInset: return 0.18
        }
    }

    var bottomPadding: Double {
        switch self {
        case .none: return 0
        case .compact: return 0.08
        case .comfortable: return 0.16
        case .safeInset: return 0.22
        }
    }

    static func fromKey(_ key: String?) -> HudOverlayPaddingPreset? {
        guard let key else { return nil }
        let cleaned = key.trimmingCharacters(
            in: .whitespacesAndNewlines
        ).lowercased()
        return allCases.first { $0.rawValue == cleaned }
    }
}

struct HudOverlayLayoutSettings: Equatable {
    static let defaultGlobalScale = 1.0
    static let minGlobalScale = 0.50
    static let maxGlobalScale = 1.75
    static let defaultPadding = 0.0
    static let maxPadding = 0.30
    /// Renderer-side hard cap (Android HudLayout).
    static let maxEdgePadding = 0.35
    static let overlayPointMultiplier = 80.0
    static let epsilon = 0.001
    static let presetMatchTolerance = 0.006
    static let scaleStep = 0.05
    static let paddingStep = 0.02
    /// Slider step counts between the endpoints.
    static let scaleSliderSteps = 24
    static let paddingSliderSteps = 14
    static let `default` = HudOverlayLayoutSettings()

    var globalScale = defaultGlobalScale
    var horizontalPadding = defaultPadding
    var topPadding = defaultPadding
    var bottomPadding = defaultPadding

    static func clampPadding(_ value: Double) -> Double {
        guard value.isFinite else { return defaultPadding }
        return min(max(value, 0), min(maxPadding, maxEdgePadding))
    }

    var normalized: HudOverlayLayoutSettings {
        HudOverlayLayoutSettings(
            globalScale: globalScale.isFinite
                ? min(max(globalScale, Self.minGlobalScale),
                      Self.maxGlobalScale)
                : Self.defaultGlobalScale,
            horizontalPadding: Self.clampPadding(horizontalPadding),
            topPadding: Self.clampPadding(topPadding),
            bottomPadding: Self.clampPadding(bottomPadding)
        )
    }

    var isDefault: Bool {
        let n = normalized
        return abs(n.globalScale - Self.defaultGlobalScale)
            < Self.epsilon
            && n.horizontalPadding < Self.epsilon
            && n.topPadding < Self.epsilon
            && n.bottomPadding < Self.epsilon
    }

    var globalScalePercent: Int {
        Int((normalized.globalScale * 100).rounded())
    }

    var horizontalPaddingPercent: Int {
        Int((normalized.horizontalPadding * 100).rounded())
    }

    var topPaddingPercent: Int {
        Int((normalized.topPadding * 100).rounded())
    }

    var bottomPaddingPercent: Int {
        Int((normalized.bottomPadding * 100).rounded())
    }

    /// Extra 2D cockpit inset in points, 0...24, added
    /// on top of the safe area by `cockpitInsets`.
    var overlayExtraHorizontalInsetPoints: Int {
        Int((normalized.horizontalPadding
                * Self.overlayPointMultiplier).rounded())
    }

    var overlayExtraTopInsetPoints: Int {
        Int((normalized.topPadding
                * Self.overlayPointMultiplier).rounded())
    }

    var overlayExtraBottomInsetPoints: Int {
        Int((normalized.bottomPadding
                * Self.overlayPointMultiplier).rounded())
    }

    func matchingPreset() -> HudOverlayPaddingPreset? {
        let n = normalized
        return HudOverlayPaddingPreset.allCases.first { preset in
            abs(n.horizontalPadding - preset.horizontalPadding)
                <= Self.presetMatchTolerance
                && abs(n.topPadding - preset.topPadding)
                <= Self.presetMatchTolerance
                && abs(n.bottomPadding - preset.bottomPadding)
                <= Self.presetMatchTolerance
        }
    }

    /// Preset changes padding only; scale is preserved.
    func withPreset(
        _ preset: HudOverlayPaddingPreset
    ) -> HudOverlayLayoutSettings {
        var next = normalized
        next.horizontalPadding = preset.horizontalPadding
        next.topPadding = preset.topPadding
        next.bottomPadding = preset.bottomPadding
        return next
    }

    /// Snap a slider value to its step grid, then clamp.
    static func snappedScale(_ value: Double) -> Double {
        guard value.isFinite else { return defaultGlobalScale }
        let snapped = (value / scaleStep).rounded() * scaleStep
        return min(max(snapped, minGlobalScale), maxGlobalScale)
    }

    static func snappedPadding(_ value: Double) -> Double {
        guard value.isFinite else { return defaultPadding }
        return clampPadding(
            (value / paddingStep).rounded() * paddingStep
        )
    }
}

/// Safe-area insets the 2D cockpit must honour: system
/// safe area plus the user's extra padding, never less
/// than the safe area alone.
struct HudCockpitInsets: Equatable {
    var leading: Double
    var trailing: Double
    var top: Double
    var bottom: Double
}

struct HudOverlayAnchor: Equatable {
    var viewX: Double
    var viewY: Double
}

/// Per-HUD transform after the global layer is applied;
/// the same padding feeds fit matrix and pick ray.
struct HudGlobalLayoutTransform: Equatable {
    var scaleFactor: Double
    var paddingH: Double
    var paddingTop: Double
    var paddingBottom: Double
}

struct HudOverlayControlsPlan: Equatable {
    var activePreset: HudOverlayPaddingPreset?
    var showsCustomBadge: Bool
    var resetEnabled: Bool
    var scaleRange: ClosedRange<Double>
    var paddingRange: ClosedRange<Double>
    var scaleStep: Double
    var paddingStep: Double
    /// HIG floor; HUD scale never shrinks targets.
    var minimumTargetPoints: Double
    /// Dynamic Type follows the system, not HUD scale.
    var scalesControlText: Bool
    var previewAnimated: Bool
}

struct HudOverlayPreviewPlan: Equatable {
    /// Inset fractions of the schematic viewport.
    var horizontalInsetFraction: Double
    var topInsetFraction: Double
    var bottomInsetFraction: Double
    var scalePercent: Int
}

struct HudOverlayUpdatePlan: Equatable {
    var settings: HudOverlayLayoutSettings
    var changed: Bool
    /// Persist even when backgrounded; renderer sync
    /// waits for an active scene.
    var persist: Bool
    var syncRendererNow: Bool
    var revisionBump: Bool
}

enum HudOverlayLayoutPolicy {
    /// UserDefaults keys, matching Android's pref names.
    static let scaleKey = "hud_global_scale"
    static let horizontalPaddingKey = "hud_padding_horizontal"
    static let topPaddingKey = "hud_padding_top"
    static let bottomPaddingKey = "hud_padding_bottom"

    private static func cleanInset(_ value: Double) -> Double {
        value.isFinite ? max(value, 0) : 0
    }

    static func cockpitInsets(
        settings: HudOverlayLayoutSettings,
        safeAreaLeading: Double,
        safeAreaTrailing: Double,
        safeAreaTop: Double,
        safeAreaBottom: Double
    ) -> HudCockpitInsets {
        let n = settings.normalized
        let horizontal = Double(n.overlayExtraHorizontalInsetPoints)
        return HudCockpitInsets(
            leading: cleanInset(safeAreaLeading) + horizontal,
            trailing: cleanInset(safeAreaTrailing) + horizontal,
            top: cleanInset(safeAreaTop)
                + Double(n.overlayExtraTopInsetPoints),
            bottom: cleanInset(safeAreaBottom)
                + Double(n.overlayExtraBottomInsetPoints)
        )
    }

    /// Orthographic anchor for a HUD attachment point
    /// (anchorY, anchorZ), x in [-aspect, aspect],
    /// y in [-1, 1]. Zero padding reduces exactly to
    /// (-anchorY * aspect, anchorZ). Edge anchors move
    /// inward; a centred HUD recentres by
    /// bottom - top padding. Identical values must feed
    /// the Metal fit matrix and the touch pick ray.
    static func anchorViewPosition(
        anchorY: Double,
        anchorZ: Double,
        aspect: Double = 1,
        settings: HudOverlayLayoutSettings = .default
    ) -> HudOverlayAnchor {
        let safeAspect = aspect.isFinite && aspect > 0
            ? max(aspect, 0.1) : 1
        let y = anchorY.isFinite ? anchorY : 0
        let z = anchorZ.isFinite ? anchorZ : 0
        let n = settings.normalized
        let paddingH = min(n.horizontalPadding,
                           HudOverlayLayoutSettings.maxEdgePadding)
        let paddingTop = min(n.topPadding,
                             HudOverlayLayoutSettings.maxEdgePadding)
        let paddingBottom = min(
            n.bottomPadding, HudOverlayLayoutSettings.maxEdgePadding
        )
        let viewX: Double
        if y > 0 {
            viewX = (-y + 2 * paddingH) * safeAspect
        } else if y < 0 {
            viewX = (-y - 2 * paddingH) * safeAspect
        } else {
            viewX = 0
        }
        let viewY: Double
        if z > 0 {
            viewY = z - 2 * paddingTop
        } else if z < 0 {
            viewY = z + 2 * paddingBottom
        } else {
            viewY = paddingBottom - paddingTop
        }
        return HudOverlayAnchor(viewX: viewX, viewY: viewY)
    }

    /// Global scale multiplies the per-HUD scale; a
    /// non-finite per-HUD scale falls back to 1 so one
    /// corrupt HUD cannot poison every transform.
    static func transform(
        perHudScale: Double,
        settings: HudOverlayLayoutSettings
    ) -> HudGlobalLayoutTransform {
        let n = settings.normalized
        let perHud = perHudScale.isFinite ? perHudScale : 1
        return HudGlobalLayoutTransform(
            scaleFactor: perHud * n.globalScale,
            paddingH: n.horizontalPadding,
            paddingTop: n.topPadding,
            paddingBottom: n.bottomPadding
        )
    }

    static func controlsPlan(
        settings: HudOverlayLayoutSettings,
        reduceMotion: Bool
    ) -> HudOverlayControlsPlan {
        let preset = settings.matchingPreset()
        return HudOverlayControlsPlan(
            activePreset: preset,
            showsCustomBadge: preset == nil,
            resetEnabled: !settings.isDefault,
            scaleRange: HudOverlayLayoutSettings.minGlobalScale
                ... HudOverlayLayoutSettings.maxGlobalScale,
            paddingRange: 0 ... HudOverlayLayoutSettings.maxPadding,
            scaleStep: HudOverlayLayoutSettings.scaleStep,
            paddingStep: HudOverlayLayoutSettings.paddingStep,
            minimumTargetPoints: 44,
            scalesControlText: false,
            previewAnimated: !reduceMotion
        )
    }

    static func previewPlan(
        settings: HudOverlayLayoutSettings
    ) -> HudOverlayPreviewPlan {
        let n = settings.normalized
        return HudOverlayPreviewPlan(
            horizontalInsetFraction: n.horizontalPadding,
            topInsetFraction: n.topPadding,
            bottomInsetFraction: n.bottomPadding,
            scalePercent: n.globalScalePercent
        )
    }

    /// No-op updates neither persist nor bump the layout
    /// revision (Android setGlobalLayout semantics).
    static func updatePlan(
        current: HudOverlayLayoutSettings,
        next: HudOverlayLayoutSettings,
        sceneActive: Bool
    ) -> HudOverlayUpdatePlan {
        let normalizedNext = next.normalized
        let changed = normalizedNext != current.normalized
        return HudOverlayUpdatePlan(
            settings: normalizedNext,
            changed: changed,
            persist: changed,
            syncRendererNow: changed && sceneActive,
            revisionBump: changed
        )
    }
}

// Mirror cycle 850 (iOS): per-cluster 2D HUD visibility.
//
// Android 2679861b ("Persist Zen mode and add
// per-cluster 2D HUD visibility toggles", in the
// 382c0ad3..8cdf35fa sweep): HudClusterVisibilitySettings
// unifies six clusters -- Top Essentials Bar, Movement
// Pad, Action Cluster, Bottom Chat Bar (all default
// visible), Mini-Map and Performance overlays
// (performance monitor / render stats / lag meter, all
// default hidden, legacy keys minimap_visible /
// performance_monitor_enabled / show_render_stats /
// show_lag_meter preserved). New keys
// hud_show_top_essentials_bar / hud_show_movement_pad /
// hud_show_action_cluster / hud_show_bottom_chat_bar.
// Show All restores only the four primary clusters and
// preserves opt-in Mini-Map/Performance flags; the
// Performance toggle enables render stats when no
// performance overlay is on, and disabling clears all
// three. Zen persistence itself already exists on iOS
// (layout-pack zen); this slice is the visibility model
// plus Quick-Prefs toggles. Gating the live cockpit
// clusters on these flags and the hud_visibility_*
// catalog x11 remain queued -- labels below are the
// Android English strings verbatim, policy-ready.
//
// iOS parameters: single-window SwiftUI sheet toggles,
// 44 pt row floor, UserDefaults persistence matching
// the HUD layout keys above; hidden clusters never
// shrink the safe area (notch/home indicator unchanged).

struct HudClusterVisibilitySettings: Equatable {
    var showTopEssentialsBar: Bool = true
    var showMovementPad: Bool = true
    var showActionCluster: Bool = true
    var showBottomChatBar: Bool = true
    var showMiniMap: Bool = false
    var performanceMonitorEnabled: Bool = false
    var showRenderStats: Bool = false
    var showLagMeter: Bool = false

    static let `default` = HudClusterVisibilitySettings()

    var showPerformanceOverlays: Bool {
        performanceMonitorEnabled || showRenderStats
            || showLagMeter
    }

    var allPrimaryClustersVisible: Bool {
        showTopEssentialsBar && showMovementPad
            && showActionCluster && showBottomChatBar
    }

    var hasHiddenPrimaryClusters: Bool {
        !allPrimaryClustersVisible
    }

    var isDefault: Bool { self == .default }

    /// Show All: primary clusters back, opt-in flags kept.
    func withAllPrimaryClustersShown()
        -> HudClusterVisibilitySettings {
        var next = self
        next.showTopEssentialsBar = true
        next.showMovementPad = true
        next.showActionCluster = true
        next.showBottomChatBar = true
        return next
    }

    /// Android setPerformanceOverlaysVisible semantics.
    func withPerformanceOverlays(
        _ enabled: Bool
    ) -> HudClusterVisibilitySettings {
        var next = self
        if enabled {
            if !showPerformanceOverlays {
                next.showRenderStats = true
            }
        } else {
            next.performanceMonitorEnabled = false
            next.showRenderStats = false
            next.showLagMeter = false
        }
        return next
    }
}

enum HudClusterVisibilityPolicy {
    static let topEssentialsBarKey =
        "hud_show_top_essentials_bar"
    static let movementPadKey = "hud_show_movement_pad"
    static let actionClusterKey =
        "hud_show_action_cluster"
    static let bottomChatBarKey =
        "hud_show_bottom_chat_bar"
    static let miniMapKey = "minimap_visible"
    static let performanceMonitorKey =
        "performance_monitor_enabled"
    static let renderStatsKey = "show_render_stats"
    static let lagMeterKey = "show_lag_meter"

    /// Missing keys fall back to first-launch defaults;
    /// a stored false for a primary cluster is honoured.
    static func decode(
        _ stored: (String) -> Bool?
    ) -> HudClusterVisibilitySettings {
        let d = HudClusterVisibilitySettings.default
        return HudClusterVisibilitySettings(
            showTopEssentialsBar: stored(topEssentialsBarKey)
                ?? d.showTopEssentialsBar,
            showMovementPad: stored(movementPadKey)
                ?? d.showMovementPad,
            showActionCluster: stored(actionClusterKey)
                ?? d.showActionCluster,
            showBottomChatBar: stored(bottomChatBarKey)
                ?? d.showBottomChatBar,
            showMiniMap: stored(miniMapKey)
                ?? d.showMiniMap,
            performanceMonitorEnabled: stored(performanceMonitorKey)
                ?? d.performanceMonitorEnabled,
            showRenderStats: stored(renderStatsKey)
                ?? d.showRenderStats,
            showLagMeter: stored(lagMeterKey)
                ?? d.showLagMeter
        )
    }
}

/// Android hud_visibility_* verbatim (2679861b), catalog
/// x11 landed s1682; per-field degradation as in
/// MicRecorderLabels.
struct HudClusterVisibilityLabels: Equatable {
    var sectionTitle = "2D HUD Visibility"
    var topBarTitle = "Top Essentials Bar"
    var topBarSummary =
        "Audio, Voice, Quick Prefs, and Tools pills"
    var movementPadTitle = "Movement Pad"
    var movementPadSummary =
        "On-screen joystick or directional buttons"
    var actionClusterTitle = "Action Cluster"
    var actionClusterSummary =
        "Fly, Camera, and worn HUD controls"
    var bottomChatBarTitle = "Bottom Chat Bar"
    var bottomChatBarSummary =
        "Local chat composer and quick history"
    var miniMapTitle = "Mini-Map"
    var miniMapSummary =
        "Floating 3D region mini-map overlay"
    var performanceTitle = "Performance Overlays"
    var performanceSummary =
        "Render stats, FPS monitor, and lag meter"
    var showAll = "Show All HUD"

    static let english = HudClusterVisibilityLabels()

    static func localized(in locale: Locale)
        -> HudClusterVisibilityLabels {
        resolve { $0.localized(in: locale) }
    }

    static func resolve(
        localized: (L10nKey) -> String
    ) -> HudClusterVisibilityLabels {
        typealias K = L10n.Shell.QuickPrefs
        return HudClusterVisibilityLabels(
            sectionTitle: plain(
                localized(K.hudVisibilitySectionTitle),
                key: K.hudVisibilitySectionTitle
            )
                ?? english.sectionTitle,
            topBarTitle: plain(
                localized(K.hudVisibilityTopBarTitle),
                key: K.hudVisibilityTopBarTitle
            )
                ?? english.topBarTitle,
            topBarSummary: plain(
                localized(K.hudVisibilityTopBarSummary),
                key: K.hudVisibilityTopBarSummary
            )
                ?? english.topBarSummary,
            movementPadTitle: plain(
                localized(K.hudVisibilityMovementPadTitle),
                key: K.hudVisibilityMovementPadTitle
            )
                ?? english.movementPadTitle,
            movementPadSummary: plain(
                localized(K.hudVisibilityMovementPadSummary),
                key: K.hudVisibilityMovementPadSummary
            )
                ?? english.movementPadSummary,
            actionClusterTitle: plain(
                localized(K.hudVisibilityActionClusterTitle),
                key: K.hudVisibilityActionClusterTitle
            )
                ?? english.actionClusterTitle,
            actionClusterSummary: plain(
                localized(K.hudVisibilityActionClusterSummary),
                key: K.hudVisibilityActionClusterSummary
            )
                ?? english.actionClusterSummary,
            bottomChatBarTitle: plain(
                localized(K.hudVisibilityBottomChatBarTitle),
                key: K.hudVisibilityBottomChatBarTitle
            )
                ?? english.bottomChatBarTitle,
            bottomChatBarSummary: plain(
                localized(K.hudVisibilityBottomChatBarSummary),
                key: K.hudVisibilityBottomChatBarSummary
            )
                ?? english.bottomChatBarSummary,
            miniMapTitle: plain(
                localized(K.hudVisibilityMinimapTitle),
                key: K.hudVisibilityMinimapTitle
            )
                ?? english.miniMapTitle,
            miniMapSummary: plain(
                localized(K.hudVisibilityMinimapSummary),
                key: K.hudVisibilityMinimapSummary
            )
                ?? english.miniMapSummary,
            performanceTitle: plain(
                localized(K.hudVisibilityPerformanceTitle),
                key: K.hudVisibilityPerformanceTitle
            )
                ?? english.performanceTitle,
            performanceSummary: plain(
                localized(K.hudVisibilityPerformanceSummary),
                key: K.hudVisibilityPerformanceSummary
            )
                ?? english.performanceSummary,
            showAll: plain(
                localized(K.hudVisibilityShowAllButton),
                key: K.hudVisibilityShowAllButton
            )
                ?? english.showAll
        )
    }

    private static func plain(
        _ value: String, key: L10nKey
    ) -> String? {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty,
              trimmed != key.rawValue,
              !trimmed.contains("%"),
              !trimmed.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters
                      .contains($0)
              })
        else { return nil }
        return trimmed
    }
}

// Mirror cycle 853 (iOS): gate the live cockpit
// clusters on HudClusterVisibilitySettings (c850) + restore chip.
// Origin: Android 2679861b per-cluster HUD visibility, whose live
// gating is zen-first (chat bar: !zen && pick == nil &&
// showBottomChatBar; top column: !zen && (showTopEssentialsBar ||
// stats)). iOS landed the settings model + QuickPrefs toggles
// (c850 8bffcf9c) and the hud_visibility_* catalog x11 (s1682
// a62d8259), but nothing consumes the flags in the cockpit yet --
// that consumption, plus an escape-hatch restore chip, is the
// c850/s1682 catch-up this policy closes (staged c852 under
// the s1684 lock, landed c853). Policy seam only: live mounts
// and chip rendering are the next wiring chunk.
//
// iOS parameters (translation, not copy): single-window touch
// cockpit, no menu bar to recover hidden chrome from -- so when
// any primary cluster is flag-hidden outside zen, a 44 pt restore
// chip (label: existing hud_visibility show-all string, no new
// catalog keys) stays reachable in the safe area; tapping it is
// Show All (primaries back, opt-in Mini-Map/Performance kept).
// Zen suppresses clusters AND the chip: zen has its own exit
// surface and must not be fought by a restore affordance. A pick
// (object/avatar selection) suppresses only the bottom chat bar,
// exactly as Android, and never counts as a hidden primary for
// the chip. Hidden clusters never shrink the safe area.

struct HudCockpitGatePlan: Equatable {
    var showTopEssentialsBar: Bool
    var showMovementPad: Bool
    var showActionCluster: Bool
    var showBottomChatBar: Bool
    var showMiniMap: Bool
    var showPerformanceOverlays: Bool
    var restoreChipVisible: Bool
    var hiddenPrimaryCount: Int
}

enum HudCockpitGatePolicy {
    /// Minimum restore-chip touch target (iOS 44 pt floor).
    static let restoreChipMinHeight: Double = 44

    static func plan(
        settings: HudClusterVisibilitySettings,
        zenActive: Bool,
        pickActive: Bool
    ) -> HudCockpitGatePlan {
        let hiddenPrimaryCount = [
            settings.showTopEssentialsBar,
            settings.showMovementPad,
            settings.showActionCluster,
            settings.showBottomChatBar,
        ].filter { !$0 }.count
        guard !zenActive else {
            return HudCockpitGatePlan(
                showTopEssentialsBar: false,
                showMovementPad: false,
                showActionCluster: false,
                showBottomChatBar: false,
                showMiniMap: false,
                showPerformanceOverlays: false,
                restoreChipVisible: false,
                hiddenPrimaryCount: hiddenPrimaryCount
            )
        }
        return HudCockpitGatePlan(
            showTopEssentialsBar: settings.showTopEssentialsBar,
            showMovementPad: settings.showMovementPad,
            showActionCluster: settings.showActionCluster,
            showBottomChatBar: settings.showBottomChatBar
                && !pickActive,
            showMiniMap: settings.showMiniMap,
            showPerformanceOverlays: settings.showPerformanceOverlays,
            restoreChipVisible: hiddenPrimaryCount > 0,
            hiddenPrimaryCount: hiddenPrimaryCount
        )
    }

    /// Restore-chip tap == Show All: primary clusters back,
    /// opt-in Mini-Map/Performance flags preserved (c850
    /// withAllPrimaryClustersShown semantics, Android
    /// showAllHudClusters).
    static func applyingRestore(
        to settings: HudClusterVisibilitySettings
    ) -> HudClusterVisibilitySettings {
        settings.withAllPrimaryClustersShown()
    }
}

// Mirror cycle 855 (iOS): live Mini-Map cockpit mount.
// The opt-in hud_show_minimap flag (c850) fed the gate
// plan (c853/s1686) and WorldHudSlotArchitecture already
// decided zen/sheet/pick suppression, but nothing in the
// host ever mounted on either signal -- the flag was
// dead. This policy is the single mount decision: the
// gate plan AND the slot architecture AND not capturing
// a snapshot. iOS parameters: single window, safe-area
// top-trailing chip at the 44 pt touch floor opening
// the minimap sheet; mirror c857 replaced the chip
// with the 256 pt corner canvas overlay (D-U79-2),
// expand button keeping the sheet one tap away.
struct HudMiniMapMountPlan: Equatable {
    var mounted: Bool
    var chipMinHeight: Double
    var canvasSide: Double
}

enum HudMiniMapMountPolicy {
    static let chipMinHeight: Double = 44
    /// D-U79-2 corner canvas side (256 pt design
    /// square over the 3D view).
    static let canvasSide: Double = 256

    /// iOS parameters: the 256 pt square never
    /// exceeds the safe-area width minus the
    /// host's 8 pt horizontal padding each side;
    /// non-finite width means unconstrained.
    static func canvasSide(
        availableWidth: Double
    ) -> Double {
        guard availableWidth.isFinite else {
            return canvasSide
        }
        return min(
            canvasSide,
            max(0, availableWidth - 16)
        )
    }

    static func plan(
        gateShowMiniMap: Bool,
        slotOverlayAllowed: Bool,
        suppressForSnapshotCapture: Bool,
        availableWidth: Double = .infinity
    ) -> HudMiniMapMountPlan {
        HudMiniMapMountPlan(
            mounted: gateShowMiniMap
                && slotOverlayAllowed
                && !suppressForSnapshotCapture,
            chipMinHeight: chipMinHeight,
            canvasSide: canvasSide(
                availableWidth: availableWidth
            )
        )
    }
}

// Session 1695 (iOS): HUD posture progressive
// disclosure (Android 624b7af2, PR #2420 HUD chrome
// clusters; mirror c860 stage landed). Standing on
// the ground, Jump/Crouch/Sit collapse behind one
// expander so the default action cluster is
// single-row; flying auto-expands the vertical row;
// seated shows the Sit/stand row without an
// expander. iOS parameters: single-window safe-area
// touch cluster, >=44pt expander, VoiceOver expanded/
// collapsed state via existing a11y_state_* labels.
// No live Jump/Crouch/Sit cluster view exists on iOS
// yet (WorldMovementPad is D-pad + run toggle only),
// so this lands the decision policy + tests; the
// cluster view binding world_posture_controls_cd
// x11 is owed with that view, never faked here.
struct HudPostureDisclosurePlan: Equatable {
    var showExpander: Bool
    var showVerticalRow: Bool
    var showSitChip: Bool
    var expanderMinHeight: Double
}

enum HudPostureDisclosurePolicy {
    static let expanderMinHeight: Double = 44

    static func plan(
        isSeated: Bool,
        isFlying: Bool,
        isGroundSitting: Bool,
        postureExpanded: Bool
    ) -> HudPostureDisclosurePlan {
        HudPostureDisclosurePlan(
            showExpander: !isSeated && !isFlying,
            showVerticalRow: !isSeated
                && (isFlying || postureExpanded),
            showSitChip: !isGroundSitting && !isFlying
                && (isSeated || postureExpanded),
            expanderMinHeight: expanderMinHeight
        )
    }
}
