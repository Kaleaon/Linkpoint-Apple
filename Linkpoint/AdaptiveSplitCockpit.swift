// AdaptiveSplitCockpit.swift — Mirror cycle 348 (STAGED, not landed)
//
// The AdaptiveSplitCockpit half of the 4-new-packs NavChrome
// piece from Android `a60b1d1c` ("feat(viewer): add new UI layout
// packs and movement preferences", v2.0.0.106), remote Android
// head `d7557524`: `AdaptiveSplitCockpit.kt` (blob `d4f62ae9…`,
// 123 lines, re-pinned fresh this cycle, SHA recomputed locally
// and matched) — the `headerBg` NavChrome `when` (the file's
// ONLY NavChrome branch; the `a60b1d1c` diff is +3/−2,
// `c346-AdaptiveSplitCockpit.patch`) plus the pane tab model
// (`SplitCockpitPane`: Chat / Radar / Search / Outfits / Voice).
//
// What is NOT here (separation, D348-5):
// - The pane VIEW itself is queued: it mounts ChatScreen /
//   RadarScreen / AreaSearchPanel / OutfitsAppearanceScreen /
//   VoiceControlsSheet, and none of those five surfaces exists
//   on iOS yet (Chat has only the `ChatComposer` sheet, Radar
//   only `MinimapView`; Search / Outfits / Voice panels are
//   future pieces). Staging a pane view with five dead bodies
//   would ship promises without panels (cycle-347 Q4 rule).
//   This file stages the complete NavChrome scope for the
//   cockpit — the header background rule + the pane tab
//   metadata (labels, SF Symbols, testTags) — so the view
//   lands with its geometry already pinned.
// - iOS parameters: the split cockpit is a tablet/foldable
//   surface (Android: width >= 840 dp). On iOS that is an
//   iPad regular-width size class; the threshold is carried
//   here as `wideLayoutMinWidth` (840 pt) for the future view
//   to gate on. No DPad, no pointer — touch only.
//
// Landing: 338 → 339 → 340 → 341 → 342 → 343 → 344 → 346 → 347,
// then 348 (this leg). Blocked on Joe's s896 call.

import SwiftUI

/// Switchable docked supporting-pane tabs for tablets & foldables
/// (Android: `SplitCockpitPane`, `AdaptiveSplitCockpit.kt:47–53`).
/// Labels verbatim; icons are SF Symbols standing in for the
/// Material icons (D347-4 precedent — never a Material copy);
/// `testTag` is the Android testTag verbatim
/// (`split_pane_tab_<name>`, carried as
/// `accessibilityIdentifier` by the future view).
enum SplitCockpitPane: String, CaseIterable, Equatable {
    case chat
    case radar
    case search
    case outfits
    case voice

    /// Android's `label`, verbatim.
    var label: String {
        switch self {
        case .chat: return "Chat"
        case .radar: return "Radar"
        case .search: return "Search"
        case .outfits: return "Outfits"
        case .voice: return "Voice"
        }
    }

    /// SF Symbol for the tab icon (Android: Chat / Radar /
    /// Search / Checkroom / RecordVoiceOver).
    var systemImage: String {
        switch self {
        case .chat: return "message.fill"
        case .radar: return "radar"
        case .search: return "magnifyingglass"
        case .outfits: return "tshirt.fill"
        case .voice: return "mic.fill"
        }
    }

    var testTag: String {
        "split_pane_tab_\(rawValue)"
    }

    /// Canonical 10-pane policy counterpart (`SplitCockpitHeaderPolicy.Pane`, cycle 548).
    var headerPolicyPane: SplitCockpitHeaderPolicy.Pane {
        switch self {
        case .chat: return .chat
        case .radar: return .people
        case .search: return .search
        case .outfits: return .outfits
        case .voice: return .voice
        }
    }

    var destination: SplitCockpitHeaderPolicy.Destination {
        SplitCockpitHeaderPolicy.destination(for: headerPolicyPane)
    }

    var bodyPadding: Double {
        SplitCockpitHeaderPolicy.bodyPadding(for: headerPolicyPane)
    }

    func badgePlan(chatUnread: Int, peopleUnread: Int, isSelected: Bool) -> SplitCockpitHeaderPolicy.BadgePlan {
        SplitCockpitHeaderPolicy.badgePlan(
            for: headerPolicyPane,
            chatUnread: chatUnread,
            peopleUnread: peopleUnread,
            isSelected: isSelected
        )
    }
}

/// The NavChrome geometry for the adaptive split cockpit
/// (`AdaptiveSplitCockpit.kt:61–67`). The header background
/// is the file's only NavChrome-dependent value.
enum AdaptiveSplitCockpitGeometry {
    /// Android `testTag`s, verbatim.
    static let paneTestTag = "adaptive_split_cockpit_pane"
    static let collapseTestTag = "split_cockpit_collapse"
    static let collapseContentDescription = "Collapse side cockpit"

    /// The wide-layout threshold: the cockpit docks beside
    /// the live 3D view at widths >= 840 pt (Android:
    /// "Tablets & Foldables (>= 840dp)").
    static let wideLayoutMinWidth: CGFloat = 840

    static func reopenPlan(
        isZen: Bool,
        availableWidth: Double,
        cockpitEnabled: Bool
    ) -> SplitCockpitHeaderPolicy.ReopenPlan {
        SplitCockpitHeaderPolicy.reopenPlan(
            isZen: isZen,
            availableWidth: availableWidth,
            cockpitEnabled: cockpitEnabled
        )
    }

    static func areaSearchRoute(
        cockpitDocked: Bool,
        hasPaneOpener: Bool
    ) -> SplitCockpitHeaderPolicy.AreaSearchRoute {
        SplitCockpitHeaderPolicy.areaSearchRoute(
            cockpitDocked: cockpitDocked,
            hasPaneOpener: hasPaneOpener
        )
    }

    /// Android `headerBg` (AdaptiveSplitCockpit.kt:61–67).
    /// NEW in `a60b1d1c`: PIP_BOY joins BOTTOM_TERMINAL
    /// (background); LIQUID_GLASS + M3_EXPRESSIVE join
    /// ORBITAL_HUD (surfaceContainerHigh); STARGATE_COMMAND
    /// (surfaceContainerLow). LCARS takes `surface`; the
    /// default arm is surfaceContainerLow.
    static func headerBackground(navChrome: NavChrome, scheme: LinkpointScheme) -> LinkpointRGB {
        switch navChrome {
        case .lcarsSplitFrame:
            return scheme.surface
        case .bottomTerminal, .pipBoy:
            return scheme.background
        case .orbitalHud, .liquidGlass, .m3Expressive:
            return scheme.surfaceContainerHigh
        case .stargateCommand:
            return scheme.surfaceContainerLow
        default:
            return scheme.surfaceContainerLow
        }
    }
}
