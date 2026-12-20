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
enum SplitCockpitPane: String, CaseIterable, Equatable, Hashable, Identifiable {
    case chat
    case radar
    case search
    case outfits
    case voice

    var id: String { rawValue }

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

    /// Cross-pane inventory drag sources exist only while
    /// the cockpit is docked at wide width (cycle 702,
    /// Android PR #1252); compact layouts keep tap and
    /// long-press workflows.
    static func inventoryDragEnabled(
        availableWidth: Double,
        isMultiSelectMode: Bool,
        busy: Bool
    ) -> Bool {
        CockpitDragDropPolicy.dragEnabled(
            inSplitCockpit: availableWidth
                >= Double(wideLayoutMinWidth),
            isMultiSelectMode: isMultiSelectMode,
            busy: busy
        )
    }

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

    /// Safe width bounds for the docked trailing cockpit pane so the
    /// 3D world always retains at least half of the viewport.
    static let minPaneWidth: CGFloat = 320
    static let maxPaneWidth: CGFloat = 420
    static let preferredPaneFraction: CGFloat = CGFloat(RootMcpNavPolicy.splitPaneWeight)
    static let minTouchTarget: CGFloat = 44

    /// Clamps the trailing cockpit pane width to `[minPaneWidth, maxPaneWidth]`
    /// targeting `preferredPaneFraction` (36%) while guaranteeing the 3D world
    /// retains at least half of `availableWidth`.
    static func paneWidth(for availableWidth: CGFloat) -> CGFloat {
        guard availableWidth > 0 else { return 0 }
        let halfViewport = availableWidth * 0.5
        let upperBound = min(maxPaneWidth, halfViewport)
        let lowerBound = min(minPaneWidth, upperBound)
        let ideal = availableWidth * preferredPaneFraction
        return min(max(ideal, lowerBound), upperBound)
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

/// Pure-Swift state model for the collapsible iPad split cockpit so
/// `LinkpointCore` and `swift test` verify tab switching, lazy visited-pane
/// tracking, collapse/expand, Zen hiding, and threshold transitions on macOS.
struct AdaptiveSplitCockpitState: Equatable {
    var selectedPane: SplitCockpitPane
    var visitedPanes: Set<SplitCockpitPane>
    var isEnabled: Bool

    init(
        selectedPane: SplitCockpitPane = .chat,
        isEnabled: Bool = true
    ) {
        self.selectedPane = selectedPane
        self.visitedPanes = [selectedPane]
        self.isEnabled = isEnabled
    }

    mutating func selectPane(_ pane: SplitCockpitPane) {
        selectedPane = pane
        visitedPanes.insert(pane)
    }

    mutating func collapse() {
        isEnabled = false
    }

    mutating func expand() {
        isEnabled = true
        visitedPanes.insert(selectedPane)
    }

    func isSplitVisible(isWorldTab: Bool, isZen: Bool, width: CGFloat) -> Bool {
        RootMcpNavPolicy.useSplitCockpit(
            isWorldTab: isWorldTab,
            isZen: isZen,
            width: Double(width),
            enabled: isEnabled
        )
    }

    func showsExpandControl(isWorldTab: Bool, isZen: Bool, width: CGFloat) -> Bool {
        RootMcpNavPolicy.showsSplitExpand(
            isWorldTab: isWorldTab,
            isZen: isZen,
            width: Double(width),
            enabled: isEnabled
        )
    }
}

// s1385: pane view is platform-neutral SwiftUI (no UIKit API; arm
// views ungated/app-target) and AppContentDispatcherView (both app
// targets since s1385) mounts it — gate on !SWIFT_PACKAGE, not
// UIKit (7847567a Appetize macOS job 153459829885; c666 precedent).
#if !SWIFT_PACKAGE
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
            case .regionEstate:
                RegionEstateView()
            case .sound:
                SoundSettingsView()
            }
        }
    }

    /// Collapsible trailing side cockpit docked beside the live 3D world on
    /// iPad viewports >= 840 pt. Mounts Chat, Radar, Search, Outfits, and Voice
    /// with lazy visited-pane preservation and themed design-pack header chrome.
    struct AdaptiveSplitCockpitView: View {
        @Environment(\.linkpointTheme) private var theme

        @Binding var state: AdaptiveSplitCockpitState
        var layout: LayoutPack
        var radar: RadarMountInputs = RadarMountInputs()

        var body: some View {
            HStack(spacing: 0) {
                Rectangle()
                    .fill(theme.scheme.outlineVariant.color.opacity(0.6))
                    .frame(width: 1)
                    .ignoresSafeArea(edges: .vertical)

                VStack(spacing: 0) {
                    headerBar
                    Divider()
                    paneContent
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .background(theme.scheme.surface.color)
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(AdaptiveSplitCockpitGeometry.paneTestTag)
        }

        private var headerBar: some View {
            HStack(spacing: 2) {
                ForEach(SplitCockpitPane.allCases) { pane in
                    paneTabButton(pane)
                }

                Button {
                    state.collapse()
                } label: {
                    Image(systemName: "sidebar.right")
                        .linkpointFont(.callout, weight: .semibold)
                        .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                        .frame(
                            minWidth: AdaptiveSplitCockpitGeometry.minTouchTarget,
                            minHeight: AdaptiveSplitCockpitGeometry.minTouchTarget
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(AdaptiveSplitCockpitGeometry.collapseContentDescription)
                .accessibilityIdentifier(AdaptiveSplitCockpitGeometry.collapseTestTag)
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 4)
            .background(
                AdaptiveSplitCockpitGeometry.headerBackground(
                    navChrome: layout.navChrome,
                    scheme: theme.scheme
                ).color
            )
        }

        private func paneTabButton(_ pane: SplitCockpitPane) -> some View {
            let isSelected = state.selectedPane == pane
            return Button {
                state.selectPane(pane)
            } label: {
                VStack(spacing: 2) {
                    Image(systemName: pane.systemImage)
                        .linkpointFont(.caption, weight: isSelected ? .semibold : .regular)
                    Text(pane.label)
                        .linkpointFont(.caption2, weight: isSelected ? .semibold : .regular)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .foregroundStyle(
                    isSelected
                        ? theme.scheme.primary.color
                        : theme.scheme.onSurfaceVariant.color
                )
                .frame(
                    minWidth: AdaptiveSplitCockpitGeometry.minTouchTarget,
                    maxWidth: .infinity,
                    minHeight: AdaptiveSplitCockpitGeometry.minTouchTarget
                )
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(
                            isSelected
                                ? theme.scheme.primaryContainer.color.opacity(0.45)
                                : Color.clear
                        )
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(pane.label)
            .accessibilityIdentifier(pane.testTag)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
        }

        @ViewBuilder
        private var paneContent: some View {
            ZStack {
                if state.visitedPanes.contains(.chat) {
                    ChatScreenView()
                        .opacity(state.selectedPane == .chat ? 1 : 0)
                        .allowsHitTesting(state.selectedPane == .chat)
                        .accessibilityHidden(state.selectedPane != .chat)
                }
                if state.visitedPanes.contains(.radar) {
                    RadarScreenView(layout: layout, inputs: radar)
                        .opacity(state.selectedPane == .radar ? 1 : 0)
                        .allowsHitTesting(state.selectedPane == .radar)
                        .accessibilityHidden(state.selectedPane != .radar)
                }
                if state.visitedPanes.contains(.search) {
                    GridSearchView()
                        .opacity(state.selectedPane == .search ? 1 : 0)
                        .allowsHitTesting(state.selectedPane == .search)
                        .accessibilityHidden(state.selectedPane != .search)
                }
                if state.visitedPanes.contains(.outfits) {
                    OutfitsView()
                        .opacity(state.selectedPane == .outfits ? 1 : 0)
                        .allowsHitTesting(state.selectedPane == .outfits)
                        .accessibilityHidden(state.selectedPane != .outfits)
                }
                if state.visitedPanes.contains(.voice) {
                    VoiceMixerView()
                        .opacity(state.selectedPane == .voice ? 1 : 0)
                        .allowsHitTesting(state.selectedPane == .voice)
                        .accessibilityHidden(state.selectedPane != .voice)
                }
            }
        }
    }
#endif
