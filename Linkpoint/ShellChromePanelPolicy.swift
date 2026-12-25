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
    /// All 17 packs, Android LayoutPacks order is not assumed;
    /// this is the iOS NavChrome declaration order.
    static let allNavChrome: [NavChrome] = [
        .bottomDock, .bottomTerminal, .lcarsSplitFrame, .topPivot,
        .leftRail, .bottomEditorial, .orbitalHud, .compactDock,
        .pipBoy, .stargateCommand, .liquidGlass, .winampClassic,
        .win95Classic, .frutigerAero, .pspXmb, .macAqua,
        .m3Expressive,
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
        case .bottomTerminal, .pipBoy: containerAlpha = 0.95
        case .stargateCommand: containerAlpha = 0.95
        case .topPivot: containerAlpha = 0.97
        case .winampClassic: containerAlpha = 0.96
        case .win95Classic: containerAlpha = 0.98
        case .frutigerAero: containerAlpha = 0.86
        case .pspXmb: containerAlpha = 0.82
        case .macAqua: containerAlpha = 0.96
        case .orbitalHud: containerAlpha = 0.89
        case .liquidGlass: containerAlpha = 0
        case .m3Expressive: containerAlpha = 0.96
        case .compactDock: containerAlpha = 0.94
        case .bottomDock: containerAlpha = 0.92
        case .leftRail, .bottomEditorial: containerAlpha = 0.96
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
