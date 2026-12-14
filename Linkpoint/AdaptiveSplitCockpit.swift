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

extension SplitCockpitHeaderPolicy.Pane {
    var systemImage: String {
        switch self {
        case .chat: return "message.fill"
        case .people: return "person.2.fill"
        case .inventory: return "shippingbox.fill"
        case .map: return "map.fill"
        case .search: return "magnifyingglass"
        case .outfits: return "tshirt.fill"
        case .voice: return "mic.fill"
        case .objects: return "cube.fill"
        case .parcel: return "house.fill"
        case .sound: return "speaker.wave.2.fill"
        }
    }
}

#if canImport(UIKit)
    /// Docked ten-pane split-cockpit side panel for wide iPad layouts
    /// (`>= 840 pt`, non-zen). Routes all ten `SplitCockpitHeaderPolicy.Pane`
    /// cases via `SplitCockpitHeaderPolicy.destination(for:)`, displays
    /// unread badges on Chat and People tabs via `ThemedHudChip`, and styles
    /// the header with `AdaptiveSplitCockpitGeometry.headerBackground`.
    struct AdaptiveSplitCockpitPaneView: View {
        @Environment(\.linkpointTheme) private var theme

        @Binding var selectedPane: SplitCockpitHeaderPolicy.Pane
        var chatUnread: Int = 0
        var peopleUnread: Int = 0
        var onCollapse: () -> Void

        var body: some View {
            let scheme = theme.scheme
            let headerBg = AdaptiveSplitCockpitGeometry.headerBackground(
                navChrome: theme.layout.navChrome,
                scheme: scheme
            )
            VStack(spacing: 0) {
                HStack(spacing: 6) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(SplitCockpitHeaderPolicy.Pane.allCases, id: \.self) { pane in
                                let isSelected = selectedPane == pane
                                let badge = SplitCockpitHeaderPolicy.badgePlan(
                                    for: pane,
                                    chatUnread: chatUnread,
                                    peopleUnread: peopleUnread,
                                    isSelected: isSelected
                                )
                                ThemedHudChip(
                                    label: pane.label,
                                    systemImage: pane.systemImage,
                                    selected: isSelected,
                                    badgePlan: badge,
                                    accessibilityId: pane.tabIdentifier,
                                    onTap: {
                                        selectedPane = pane
                                    }
                                )
                                .frame(minHeight: 48)
                            }
                        }
                        .padding(.vertical, 4)
                    }

                    Button(action: onCollapse) {
                        Image(systemName: "sidebar.right")
                            .linkpointFont(18)
                            .foregroundStyle(scheme.onSurfaceVariant.color)
                            .frame(minWidth: 48, minHeight: 48)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(AdaptiveSplitCockpitGeometry.collapseContentDescription)
                    .accessibilityIdentifier(AdaptiveSplitCockpitGeometry.collapseTestTag)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(headerBg.color)

                Divider()
                    .background(scheme.outlineVariant.color.opacity(0.5))

                paneContent(for: selectedPane)
                    .padding(CGFloat(SplitCockpitHeaderPolicy.bodyPadding(for: selectedPane)))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(scheme.background.color)
            }
            .background(scheme.surface.color)
            .accessibilityIdentifier(AdaptiveSplitCockpitGeometry.paneTestTag)
        }

        @ViewBuilder
        private func paneContent(for pane: SplitCockpitHeaderPolicy.Pane) -> some View {
            switch SplitCockpitHeaderPolicy.destination(for: pane) {
            case .chat:
                ChatScreenView()
            case .peopleHub:
                FriendsScreenView()
            case .inventory:
                InventoryView()
            case .map:
                MapTabView()
            case .gridSearch:
                GridSearchView()
            case .outfitsAppearance:
                OutfitsView()
            case .voiceControls:
                VoiceMixerView()
            case .areaSearch:
                DockedAreaSearchPanelHost()
            case .parcelAdmin:
                ParcelInfoView()
            case .sound:
                SoundSettingsView()
            }
        }
    }
#endif
