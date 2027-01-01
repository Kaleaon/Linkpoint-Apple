// Mirror cycle 468 (iOS): pure policy mirror of Android PR #122
// (merge 34ca9f657e12c16ea4b6c12e98e3ae0d9ef0a3cf, feature head
// 6e7104717337a0f3e78217bec73da70e23eae13c, 9 files
// +2249/-2702): ShellChromeState extraction (Root.kt) so every
// shell (ClassicAppShells / DesignPackShells) takes one state
// value instead of 12 repeated parameters, and ThemedToolPanel
// collapsed to a single skeleton driven by a resolved
// PanelChromeStyle token table (panelChromeStyle) across all 17
// NavChrome layout packs, pinned by ThemedToolPanelStyleTest.
//
// iOS translation (never an Android Compose or macOS copy):
// Swift value types for a touch, single-window phone/tablet
// shell. Android's SnackbarHostState/ViewerHost handles do not
// travel — the host owns session/snackbar and passes only the
// display strings + action closures. isWide is the horizontal
// size class (regular == tablet / landscape phone), never a
// desktop window width. Panels respect safe-area insets
// (notch / home indicator) supplied by the host view, and the
// close affordance keeps a 44 pt minimum touch target even
// where Android pins a 13/18 dp icon. No panel work runs in
// the background: shells are pure functions of this state.
// UNVERIFIED-ON-APPLE: no Xcode on the Linux VM; Appetize owed.
import Foundation

// MARK: - ShellChromeState (Root.kt extraction)

/// One immutable shell-chrome value handed to every iOS shell,
/// mirroring Android `ShellChromeState` field-for-field minus
/// the Compose/host handles (snack, host) that stay host-owned.
struct ShellChromeState {
    var title: String
    var subtitle: String
    var balance: String
    var selectedTab: DesignPackTab
    /// Horizontal size class == .regular (tablet / wide phone).
    var isWide: Bool
    /// Host-supplied safe-area insets (points); chrome pads by
    /// these instead of assuming a notch-free rectangle.
    var safeAreaTop: Double = 0
    var safeAreaBottom: Double = 0
    var onSelectTab: (DesignPackTab) -> Void
    var onOpenBalance: () -> Void
    var onOpenMyProfile: () -> Void
    var onOpenAppearance: () -> Void
    var onLogout: () -> Void

    /// Header top padding: base chrome padding plus the notch /
    /// status-bar inset the host reported.
    var headerTopPadding: Double { 8 + max(0, safeAreaTop) }
    /// Bottom dock padding above the home indicator.
    var dockBottomPadding: Double { 8 + max(0, safeAreaBottom) }
}

// MARK: - PanelChromeStyle tokens (ThemedToolChrome.kt)

enum PanelSpineStyle: Equatable { case none, lcarsElbow, artDecoRule }

enum PanelLeadingBadge: Equatable {
    case none, orbitalDot, stargateChevron, winampBar
    case macAquaTrafficLights, m3Pill, pspDot
}

enum PanelDividerStyle: Equatable { case none, single, doubleEditorial }

enum PanelSubtitlePlacement: Equatable { case inHeader, belowHeader }

enum PanelCloseStyle: Equatable { case iconButton, beveledSquare }

/// Resolved per-NavChrome visual tokens for the single-skeleton
/// ThemedToolPanel — the colour/typography-free half of Android
/// `PanelChromeStyle` (colours stay resolved from the live
/// LinkpointScheme by the view, as ThemedToolChrome already
/// does). Lengths are points, numerically equal to Android dp.
struct PanelChromeStyle: Equatable {
    var isRectangleShape: Bool
    /// Container fill alpha (Android containerColor alpha);
    /// 0 == fully transparent (Liquid Glass).
    var containerAlpha: Double
    /// Border stroke width in points, nil == no border.
    var borderWidth: Double?
    var elevatedChrome: Bool
    var topStripHeight: Double = 0
    var spine: PanelSpineStyle = .none
    var leadingBadge: PanelLeadingBadge = .none
    var subtitlePlacement: PanelSubtitlePlacement = .inHeader
    var divider: PanelDividerStyle = .single
    var closeStyle: PanelCloseStyle = .iconButton
    /// Pinned close-icon size; nil == platform default (24).
    var closeIconSize: Double?

    /// iOS touch floor: the tappable close target is never
    /// smaller than 44 pt, whatever icon size the pack pins.
    var closeTouchTarget: Double { max(44, closeIconSize ?? 24) }
    /// Accessibility identifier, Android testTag verbatim.
    static let closeIdentifier = "tool_panel_close"
}

enum ShellChromePanelPolicy {
    /// All 21 packs in iOS NavChrome declaration order.
    static let allNavChrome: [NavChrome] = [
        .bottomDock, .bottomTerminal, .lcarsSplitFrame, .topPivot,
        .leftRail, .bottomEditorial, .orbitalHud, .compactDock,
        .pipBoy, .stargateCommand, .liquidGlass, .winampClassic,
        .win95Classic, .frutigerAero, .pspXmb, .macAqua,
        .m3Expressive, .swissGrid, .brutalist, .skeuomorph,
        .cyberpunk,
    ]

    /// panelChromeStyle(pack:) token resolution, exact values
    /// from PR #122 (container alphas, border widths, close
    /// icon sizes, decorations pinned by its style test).
    static func panelChromeStyle(navChrome: NavChrome) -> PanelChromeStyle {
        let rectangle: Bool
        switch navChrome {
        case .topPivot, .winampClassic, .win95Classic:
            rectangle = true
        default:
            rectangle = false
        }

        let containerAlpha: Double
        switch navChrome {
        case .lcarsSplitFrame: containerAlpha = 0.94
        case .bottomTerminal, .pipBoy, .cyberpunk: containerAlpha = 0.95
        case .stargateCommand: containerAlpha = 0.95
        case .topPivot, .brutalist: containerAlpha = 0.97
        case .winampClassic: containerAlpha = 0.96
        case .win95Classic: containerAlpha = 0.98
        case .frutigerAero: containerAlpha = 0.86
        case .pspXmb: containerAlpha = 0.82
        case .macAqua, .skeuomorph: containerAlpha = 0.96
        case .orbitalHud: containerAlpha = 0.89
        case .liquidGlass: containerAlpha = 0
        case .m3Expressive: containerAlpha = 0.96
        case .compactDock: containerAlpha = 0.94
        case .bottomDock: containerAlpha = 0.92
        case .leftRail, .bottomEditorial, .swissGrid: containerAlpha = 0.96
        }

        let borderWidth: Double?
        switch navChrome {
        case .lcarsSplitFrame, .topPivot, .winampClassic,
             .win95Classic, .liquidGlass:
            borderWidth = nil
        case .pspXmb, .compactDock:
            borderWidth = 0.75
        case .stargateCommand:
            borderWidth = 1.25
        default:
            borderWidth = 1
        }

        // Android elevatedChrome (ThemedToolChrome.kt:268-272):
        // BOTTOM_DOCK || ORBITAL_HUD || FRUTIGER_AERO ||
        // MAC_AQUA || M3_EXPRESSIVE — exactly these five.
        let elevated: Bool
        switch navChrome {
        case .bottomDock, .orbitalHud, .frutigerAero,
             .macAqua, .m3Expressive:
            elevated = true
        default:
            elevated = false
        }

        let spine: PanelSpineStyle
        switch navChrome {
        case .lcarsSplitFrame: spine = .lcarsElbow
        case .leftRail: spine = .artDecoRule
        default: spine = .none
        }

        let badge: PanelLeadingBadge
        switch navChrome {
        case .orbitalHud: badge = .orbitalDot
        case .stargateCommand: badge = .stargateChevron
        case .winampClassic: badge = .winampBar
        case .macAqua: badge = .macAquaTrafficLights
        case .m3Expressive: badge = .m3Pill
        case .pspXmb: badge = .pspDot
        default: badge = .none
        }

        let divider: PanelDividerStyle
        switch navChrome {
        case .bottomEditorial: divider = .doubleEditorial
        case .lcarsSplitFrame, .topPivot, .win95Classic:
            divider = .none
        default: divider = .single
        }

        let subtitle: PanelSubtitlePlacement
        switch navChrome {
        case .lcarsSplitFrame, .bottomTerminal, .pipBoy,
             .winampClassic:
            subtitle = .belowHeader
        default:
            subtitle = .inHeader
        }

        let topStrip: Double
        switch navChrome {
        case .topPivot: topStrip = 4
        case .pipBoy: topStrip = 2
        default: topStrip = 0
        }

        let closeStyle: PanelCloseStyle
        let closeIconSize: Double?
        switch navChrome {
        case .winampClassic, .win95Classic:
            closeStyle = .beveledSquare
            closeIconSize = 13
        case .lcarsSplitFrame, .bottomTerminal, .pipBoy,
             .leftRail, .compactDock, .stargateCommand, .macAqua:
            closeStyle = .iconButton
            closeIconSize = 18
        default:
            closeStyle = .iconButton
            closeIconSize = nil
        }

        return PanelChromeStyle(
            isRectangleShape: rectangle,
            containerAlpha: containerAlpha,
            borderWidth: borderWidth,
            elevatedChrome: elevated,
            topStripHeight: topStrip,
            spine: spine,
            leadingBadge: badge,
            subtitlePlacement: subtitle,
            divider: divider,
            closeStyle: closeStyle,
            closeIconSize: closeIconSize
        )
    }
}

// MARK: - Frame-owned outer border (Android e9a43334)

/// Corner-frame decoration a pack paints on shared chrome
/// surfaces, Android `SurfaceCornerFrame` exact five cases.
/// iOS has no cyberpunk NavChrome yet, so no pack resolves to
/// `cyberpunkCornerTicks` today; the case is kept so the table
/// stays exhaustive when that pack lands.
enum SurfaceCornerFrame: Equatable, CaseIterable {
    case none
    case pipBoyBrackets
    case stargateTacticalFrame
    case cyberpunkCornerTicks
    case artDecoSteppedFrame

    /// Whether this frame owns the outer perimeter stroke, so
    /// the default flat surface border is suppressed instead of
    /// double-drawing (Android `ownsOuterBorder`): only the
    /// Stargate tactical and Art Deco stepped frames own it;
    /// Pip-Boy brackets and Cyberpunk ticks decorate corners
    /// inside the flat border and keep it.
    var ownsOuterBorder: Bool {
        switch self {
        case .stargateTacticalFrame, .artDecoSteppedFrame:
            return true
        case .none, .pipBoyBrackets, .cyberpunkCornerTicks:
            return false
        }
    }
}

/// HUD border outcome when a frame owns the perimeter
/// (Android `resolveHudSurfaceBorderPolicy` frame branch):
/// no rim colour is painted, rim width stays 1 pt.
struct HudFrameBorderPolicy: Equatable {
    /// Flat surface border width; nil == suppressed.
    var surfaceBorderWidth: Double?
    var hasRimBorder: Bool
    var rimBorderWidth: Double
}

extension ShellChromePanelPolicy {
    /// Android `toolPanelChromeFor(navChrome).surfaceCornerFrame`
    /// for the 17 iOS packs: Stargate Command, Left Rail
    /// (Art Deco) and Pip-Boy are the only framed packs.
    static func surfaceCornerFrame(navChrome: NavChrome) -> SurfaceCornerFrame {
        switch navChrome {
        case .stargateCommand: return .stargateTacticalFrame
        case .leftRail: return .artDecoSteppedFrame
        case .pipBoy: return .pipBoyBrackets
        default: return .none
        }
    }

    /// Android `ToolPanelChromeTokens.frameOwnsOuterBorder`.
    /// Before e9a43334 only Stargate suppressed the flat
    /// border; Art Deco (Left Rail) now does too, which is
    /// the behaviour change this mirror carries.
    static func frameOwnsOuterBorder(navChrome: NavChrome) -> Bool {
        surfaceCornerFrame(navChrome: navChrome).ownsOuterBorder
    }

    /// Android `resolveChromeSurfaceBorder`, width-only iOS
    /// form: nil when the frame owns the perimeter or the
    /// frosted shader paints it, otherwise the caller's
    /// border width passes through untouched (including nil).
    static func chromeSurfaceBorderWidth(
        navChrome: NavChrome,
        borderWidth: Double?,
        frosted: Bool = false
    ) -> Double? {
        if frameOwnsOuterBorder(navChrome: navChrome) || frosted {
            return nil
        }
        return borderWidth
    }

    /// Android HUD frame branch: nil when the pack's frame
    /// does not own the border (caller falls through to the
    /// remaining HUD rules). Stargate suppresses the flat
    /// surface border outright; Art Deco keeps the caller's
    /// override width (the old Left Rail branch) while still
    /// dropping the rim.
    static func hudFrameBorderPolicy(
        navChrome: NavChrome,
        borderOverrideWidth: Double?
    ) -> HudFrameBorderPolicy? {
        let frame = surfaceCornerFrame(navChrome: navChrome)
        guard frame.ownsOuterBorder else { return nil }
        return HudFrameBorderPolicy(
            surfaceBorderWidth: frame == .stargateTacticalFrame
                ? nil : borderOverrideWidth,
            hasRimBorder: false,
            rimBorderWidth: 1
        )
    }
}

/// Mirror cycle 1068 (iOS): Android ae1678ac changed the
/// Stargate chevron strip in DesktopMenuTelemetryStrip from
/// an exact `.height(10.dp)` to `.heightIn(min = 10.dp)` --
/// 10 is a floor, never a clamp, so larger type / taller
/// chevron content grows the strip instead of being clipped
/// (the queued "stargate strip exact 10" item). iOS
/// translation: the host applies `frame(minHeight:)` with
/// this floor inside the safe area of the single-window
/// touch shell, never `frame(height: 10)`; the strip is
/// decorative chrome (no touch target of its own -- the
/// readout beside it carries the label), so no 44 pt floor
/// applies to the strip itself. Garbage intrinsic heights
/// (nil / NaN / infinite / non-positive) resolve to the
/// floor, matching a strip with no measured content yet.
enum StargateChevronStripHeightPolicy {
    static let minHeightPt: Double = 10

    /// Resolved strip height: intrinsic content height when
    /// it exceeds the floor, otherwise the floor itself.
    static func resolvedHeightPt(intrinsicPt: Double?) -> Double {
        guard let intrinsicPt, intrinsicPt.isFinite,
              intrinsicPt > minHeightPt else {
            return minHeightPt
        }
        return intrinsicPt
    }
}

/// Mirror cycle 1121 (iOS): Android 08bbf96e made Groups a
/// first-class primary navigation destination -- the canonical
/// model grew 12 -> 13 destinations (Groups after Radar,
/// telemetry bucket PEOPLE, compat More subscreen GROUPS,
/// LCARS code 04-GRP, route name GROUPS), while the compact
/// phone bar stays 6 items: Groups is wide-only by default and
/// reaches the compact bar only by an opt-in Settings pin that
/// swaps out one swappable slot (Friends/Map/Inventory/Chat,
/// default Map), never by growing the bar. iOS translation:
/// pure value policy for the touch, single-window shell -- the
/// host renders allItems in the regular-width rail/pivot and
/// resolveCompactItems in the compact bottom bar inside the
/// safe area, each item keeping its 44 pt touch target; the
/// pin choice persists host-side (UserDefaults) and arrives
/// here as a route string, so a stale/garbage persisted value
/// fails closed to the default 6 instead of a 7-item bar or a
/// duplicated Groups. UNVERIFIED-ON-APPLE.
enum PrimaryNavDestination: String, CaseIterable {
    case chat, friends, radar, groups, map, world, inventory
    case outfits, objects, parcel, transactions, muteList, more

    var label: String {
        switch self {
        case .chat: return "Chat"
        case .friends: return "Friends"
        case .radar: return "Radar"
        case .groups: return "Groups"
        case .map: return "Map"
        case .world: return "3D View"
        case .inventory: return "Inventory"
        case .outfits: return "Outfits"
        case .objects: return "Objects"
        case .parcel: return "Parcel"
        case .transactions: return "Transactions"
        case .muteList: return "Mute List"
        case .more: return "More"
        }
    }

    /// Android testTagKey (Friends keeps the legacy "people").
    var testTagKey: String {
        switch self {
        case .friends: return "people"
        case .muteList: return "mute_list"
        default: return rawValue
        }
    }

    var isCompactPrimary: Bool {
        switch self {
        case .chat, .friends, .map, .world, .more:
            return true
        case .radar, .groups, .inventory, .outfits, .objects, .parcel,
             .transactions, .muteList:
            return false
        }
    }

    /// Canonical 5-bucket telemetry tab name.
    var telemetryTabName: String {
        switch self {
        case .chat: return "CHAT"
        case .friends, .radar, .groups: return "PEOPLE"
        case .map: return "MAP"
        case .world: return "WORLD"
        case .inventory, .outfits, .objects, .parcel,
             .transactions, .muteList, .more:
            return "MORE"
        }
    }

    /// Wide-rail secondary -> More subscreen identifier.
    var compatMoreSubscreen: String? {
        switch self {
        case .groups: return "GROUPS"
        case .outfits: return "OUTFITS"
        case .objects: return "AREA_SEARCH"
        case .parcel: return "PARCEL"
        case .transactions: return "TRANSACTIONS"
        case .muteList: return "BLOCKED"
        case .chat, .friends, .radar, .map, .world,
             .inventory, .more:
            return nil
        }
    }

    /// Destination-keyed LCARS spine code, never positional.
    var lcarsCode: String {
        switch self {
        case .chat: return "01-CHT"
        case .friends: return "02-FRN"
        case .radar: return "03-RDR"
        case .groups: return "04-GRP"
        case .map: return "05-MAP"
        case .world: return "06-WRL"
        case .inventory: return "07-INV"
        case .outfits: return "08-OTF"
        case .objects: return "09-OBJ"
        case .parcel: return "10-PRC"
        case .transactions: return "11-L$"
        case .muteList: return "12-MUT"
        case .more: return "13-SYS"
        }
    }

    /// Projects a wide-only destination onto the active
    /// compact bar (Friends for Radar only while Friends is
    /// still present; More otherwise, incl. Groups unpinned
    /// and Radar after Friends was swapped out for Groups).
    func compactSelection(
        in compactItems: [PrimaryNavDestination]
            = GroupsPrimaryNavigationPolicy.compactItems
    ) -> PrimaryNavDestination {
        if compactItems.contains(self) { return self }
        if self == .radar && compactItems.contains(.friends) {
            return .friends
        }
        return .more
    }
}

enum GroupsPrimaryNavigationPolicy {
    /// All 13 destinations in full catalog order (for LCARS codes & customization).
    static let allItems: [PrimaryNavDestination] =
        PrimaryNavDestination.allCases

    /// Canonical 5-item wide-rail projection (`navigation-taxonomy.v1.json` `wideRailIds`).
    static let wideRailItems: [PrimaryNavDestination] =
        [.chat, .friends, .map, .world, .more]

    /// Canonical 5-item compact bottom-bar projection (`navigation-taxonomy.v1.json` `compactTabIds`).
    static let compactItems: [PrimaryNavDestination] =
        allItems.filter { $0.isCompactPrimary }

    /// Compact slots Groups may replace when pinned.
    static let compactSwappableSlots: [PrimaryNavDestination] =
        [.friends, .map, .chat]

    static let defaultGroupsSwapSlot: PrimaryNavDestination = .map

    /// Opt-in pin: swap Groups into the chosen slot in place,
    /// keeping exactly 6 items. Nil / non-swappable (incl.
    /// Groups itself, World, More) fails closed to default.
    static func resolveCompactItems(
        groupsReplacedSlot: PrimaryNavDestination?
    ) -> [PrimaryNavDestination] {
        guard let slot = groupsReplacedSlot,
              compactSwappableSlots.contains(slot) else {
            return compactItems
        }
        return compactItems.map { $0 == slot ? .groups : $0 }
    }

    /// Host entry point from the persisted pin route string;
    /// empty / unknown values mean unpinned (default bar).
    static func resolveCompactItems(
        persistedSlotRoute: String?
    ) -> [PrimaryNavDestination] {
        resolveCompactItems(
            groupsReplacedSlot: persistedSlotRoute
                .flatMap { fromRouteName($0) })
    }

    /// Canonical names plus legacy telemetry / MCP aliases.
    static func fromRouteName(
        _ raw: String
    ) -> PrimaryNavDestination? {
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased() {
        case "PEOPLE", "FRIENDS": return .friends
        case "GROUPS": return .groups
        case "BLOCKED", "MUTED", "MUTE_LIST": return .muteList
        case "AREA_SEARCH", "OBJECTS": return .objects
        case "L$", "WALLET", "TRANSACTIONS": return .transactions
        default:
            return allItems.first {
                $0.rawValue.uppercased()
                    == raw.trimmingCharacters(
                        in: .whitespacesAndNewlines).uppercased()
                    || $0.testTagKey.uppercased()
                    == raw.trimmingCharacters(
                        in: .whitespacesAndNewlines).uppercased()
            }
        }
    }
}

/// Brutalist compact nav-tab borders + aligned spacing
/// (Android debf561a, PR #6098). Every compact tab -- active
/// and inactive alike -- carries a structural outline border:
/// the look's panel border when present, otherwise a
/// `borderStroke(outline, chromeRuleWidth)` fallback, where
/// the rule width is the layout border width or 1 pt when the
/// pack declares none (`resolveShellRuleWidth`). For the
/// Brutalist box card the panel border is present exactly
/// when borderWidth > 0 and carries that width, so the tab
/// border is 1 pt in the shipped pack either way. The tab
/// row arrangement is the same spaced arrangement whether
/// the bar scrolls or not: quarter list spacing clamped to
/// 0...4 pt (previously the non-scroll row packed flush).
/// Bar content padding is quarter spacing-unit clamped to
/// the density micro spacing. Host adoption (SwiftUI tab
/// surface stroke + row spacing) is owed; this pins the
/// numbers. UNVERIFIED-ON-APPLE.
enum BrutalistCompactNavTabPolicy {
    private static func sanitised(_ value: Double) -> Double {
        value.isFinite ? value : 0
    }

    /// `resolveShellRuleWidth`: positive layout border width
    /// wins, otherwise the fallback (1 pt shipped).
    static func ruleWidthPt(
        layoutBorderWidthPt: Double,
        fallbackPt: Double = 1
    ) -> Double {
        let width = sanitised(layoutBorderWidthPt)
        if width > 0 { return width }
        let fallback = sanitised(fallbackPt)
        return fallback > 0 ? fallback : 1
    }

    /// Border width for one compact tab. `active` is taken
    /// explicitly because Android's contract is that it does
    /// not matter: selected (primary fill) and unselected
    /// (surface fill) tabs both render the outline.
    static func tabBorderWidthPt(
        active: Bool,
        panelBorderWidthPt: Double?,
        layoutBorderWidthPt: Double
    ) -> Double {
        _ = active
        if let panel = panelBorderWidthPt {
            let width = sanitised(panel)
            if width > 0 { return width }
        }
        return ruleWidthPt(
            layoutBorderWidthPt: layoutBorderWidthPt)
    }

    /// Aligned tab spacing for the scrollable and the
    /// non-scrollable compact bar alike.
    static func tabSpacingPt(
        listSpacingPt: Double,
        scrollable: Bool
    ) -> Double {
        _ = scrollable
        return min(max(sanitised(listSpacingPt) * 0.25, 0), 4)
    }

    /// Compact bar horizontal content padding.
    static func contentHorizontalPaddingPt(
        spacingUnitPt: Double,
        microSpacingPt: Double
    ) -> Double {
        let cap = max(sanitised(microSpacingPt), 0)
        return min(max(sanitised(spacingUnitPt) * 0.25, 0), cap)
    }
}
