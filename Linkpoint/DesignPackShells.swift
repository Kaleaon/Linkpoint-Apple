// Linkpoint for iOS — design-pack shells + Root dispatch + CRT riders (mirror cycle 353, R5).
//
// STAGED ONLY — the s896 execution-risk flag is still unresolved
// (fifteenth consecutive flag-blocked iOS leg). This file is NOT in
// the repo tree; it lands only when the flag lifts, in landing order
// 338 → … → 352 → 353 (see LANDING-NOTE.md in this directory).
//
// R5 is the fifth and LAST bounded piece of the §1c remainder of
// Android commit a60b1d1c ("feat(viewer): add new UI layout packs
// and movement preferences", v2.0.0.106):
//   - DesignPackShells.kt — NEW file, +991/−0, blob
//     81229d7db40b39538e3f6b672070401302a99d48 (991 lines, 46,558 B)
//   - Root.kt — +340/−41, head blob
//     18fa1635f1171abffbc2b5e452f6180025ac969a (2,401 lines),
//     parent blob 11a3bd14b40b4e5e97cb753623b5e0200623df77
//     (2,102 lines); 9 hunks.
//
// What R5 IS on Android (pinned from the diff, never the working
// tree — local HEAD 3616dcf is NOT on the a60b1d1c line):
//   1. CrtScanlineOverlay (DesignPackShells.kt:45) — the CRT
//      scanline + phosphor-vignette overlay itself.
//   2. Four new shells: PipBoyConsoleShell, StargateCommandShell,
//      LiquidGlassShell, M3ExpressiveShell (DesignPackShells.kt).
//   3. Root dispatch: Main() gains four NavChrome arms routing
//      PIP_BOY / STARGATE_COMMAND / LIQUID_GLASS / M3_EXPRESSIVE
//      to those shells (Root.kt:439+); the other eight chromes keep
//      their pre-existing shells — NOT part of R5.
//   4. HeaderActionIcons reworked into three anchors (balance pill,
//      Theme & Layout button, unified Account Hub) with the
//      teleport-history buttons moved from the top bar into the hub
//      sheet (Root.kt:593+); private → internal for
//      HeaderActionIcons / rememberImeVisible /
//      keyboardSafeScaffoldBody so the shells can call them.
//   5. CRT host-pref wiring: LinkpointApp collects
//      host.crtEffectsEnabled into LinkpointTheme
//      (Root.kt:76,81); Prefs default TRUE ("crt_effects_enabled"),
//      ViewerHost.crtEffectsEnabled StateFlow + setCrtEffectsEnabled,
//      LinkpointTheme crtEffectsEnabled param default true,
//      LocalCrtEffectsEnabled default true (Theme.kt:56).
//
// What R5 is NOT: it consumes NONE of R1–R4 — zero
// SettingsThemeStyle / AppearancePicker / PeopleScreens /
// MoreScreens references in DesignPackShells.kt, and zero in the
// Root.kt added lines (grep-verified). The shells style themselves
// from raw MaterialTheme / LocalLinkpoint values, same finding as
// R3. R5 also touches NO forward/back movement dispatch — the only
// "forward" strings are the teleport-history buttons (moved, not
// changed) and a "typography-forward" comment; no setMovement /
// WorldInput / joystick anywhere in either file.
//
// iOS translation rules followed here (DIFFERENT PARAMETERS —
// iOS ≠ macOS, never a copy): touch input, single-window
// phone/tablet, safe areas from the host sheet, no Android
// Scaffold/NavigationRail/NavigationBar (rebuilt as plain SwiftUI
// rows + columns with the same geometry), no Material shapes
// (fixed CGFloat radii), no FlowRow (three presence chips fit one
// HStack), keyboard visibility as an explicit host parameter
// (Android's rememberImeVisible has no SwiftUI equivalent in this
// file). Colours are scheme roles only — never ARGB, never a hex
// literal (Android's own test forbids Color(0x...) in this file).
//
// Dependencies (land before 353): staged-352 MorePresenceStatus +
// MoreSectionTitleView (this file reuses both); live NavChrome /
// LayoutPack / LinkpointTheme (Theme.swift). No other staged file
// is referenced. The four shells + dispatch host are UNMOUNTED —
// iOS has no Main() host (LinkpointApp → ContentView →
// DockedSessionHost; see D353-3).
//
// CRT reconciliation (D353-1, closes D350-1 / D351-1 / D352-1):
// ONE rule on iOS now — default TRUE everywhere, exactly matching
// Android's three defaults (Prefs true, Theme param true, Local
// true). CrtEffectsPreference (UserDefaults "crt_effects_enabled",
// default true) is the host pref; CrtEffectsEnabledKey is the
// environment value (default true); CrtScanlineOverlayView reads
// the environment unless given an explicit value. The staged-350
// card badge default (false) and staged-351 view default (false)
// flip to the pref at LANDING — this file does not edit them.

import Observation
import SwiftUI

// MARK: - §0. Tabs

/// The twelve canonical root destinations — matching
/// `navigation-taxonomy.v1.json` (`wideRailIds`) for wide rails,
/// with `compactTabs` projecting the six compact-dock primaries
/// (`chat`, `people`, `radar`, `map`, `world`, `more`).
enum DesignPackTab: String, CaseIterable {
    case chat
    case people
    case radar
    case map
    case world
    case inventory
    case outfits
    case objects
    case parcel
    case transactions
    case muteList
    case more

    var label: String {
        switch self {
        case .chat: return "Chat"
        case .people: return "Friends"
        case .radar: return "Radar"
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

    var labelKey: String {
        switch self {
        case .chat: return "tab_chat"
        case .people: return "tab_people"
        case .radar: return "tab_radar"
        case .map: return "tab_map"
        case .world: return "tab_world"
        case .inventory: return "tab_inventory"
        case .outfits: return "tab_outfits"
        case .objects: return "tab_objects"
        case .parcel: return "tab_parcel"
        case .transactions: return "tab_transactions"
        case .muteList: return "tab_mute_list"
        case .more: return "tab_more"
        }
    }

    func localizedLabel(in locale: Locale) -> String {
        AppLocalization.string(labelKey, locale: locale)
    }

    /// Canonical icon key in `icon-registry.v1.json`.
    var canonicalIcon: CanonicalIcon {
        switch self {
        case .chat: return .chat
        case .people: return .friends
        case .radar: return .radar
        case .map: return .worldMap
        case .world: return .world3D
        case .inventory: return .inventoryTab
        case .outfits: return .outfit
        case .objects: return .objectsTab
        case .parcel: return .parcelPin
        case .transactions: return .transactions
        case .muteList: return .muteList
        case .more: return .more
        }
    }

    /// SF Symbol for the tab icon, backed by `CanonicalIcon`.
    var systemImage: String {
        canonicalIcon.sfSymbolName
    }

    /// Whether this destination appears in the 5-item canonical compact bottom dock.
    var isCompactPrimary: Bool {
        switch self {
        case .chat, .people, .map, .world, .more:
            return true
        case .radar, .inventory, .outfits, .objects, .parcel, .transactions, .muteList:
            return false
        }
    }

    /// The five canonical wide-rail destinations (`navigation-taxonomy.v1.json` `wideRailIds`).
    static var wideRailTabs: [DesignPackTab] {
        [.chat, .people, .map, .world, .more]
    }

    /// The five canonical compact-dock destinations (`navigation-taxonomy.v1.json` `compactTabIds`).
    static var compactTabs: [DesignPackTab] {
        allCases.filter(\.isCompactPrimary)
    }

    /// Projects wide-rail-only destinations to `.more` when rendered in a compact dock.
    var compactSelection: DesignPackTab {
        isCompactPrimary ? self : .more
    }

    /// Accessibility identifier for one tab button — Android
    /// `nav_tab_<name>` testTag (DesignPackShells.kt, all shells).
    var identifier: String { "nav_tab_\(rawValue)" }
}

// MARK: - §1. CRT scanline overlay

/// Pure geometry + alphas for the CRT overlay —
/// Android `CrtScanlineOverlay` (DesignPackShells.kt:45-108).
/// All numbers verbatim; colours are resolved by the view from the
/// live theme (light vs dark via `theme.extra.isLight`).
enum CrtScanlineOverlayStyle {
    /// Horizontal lines every 3 pt, 1 pt stroke.
    static let lineStep: CGFloat = 3
    static let lineWidth: CGFloat = 1

    /// Light UI: line = primary @ 0.045; dark UI: line = black @ 0.14.
    static let lightLineAlpha: CGFloat = 0.045
    static let darkLineAlpha: CGFloat = 0.14

    /// Phosphor glow: primary @ 0.03 (light) / 0.045 (dark).
    static let lightGlowAlpha: CGFloat = 0.03
    static let darkGlowAlpha: CGFloat = 0.045

    /// Bezel vignette: onSurface @ 0.06 (light) / black @ 0.22 (dark).
    static let lightVignetteAlpha: CGFloat = 0.06
    static let darkVignetteAlpha: CGFloat = 0.22

    /// Radial gradient stops: glow at 0.0, clear at 0.68, vignette
    /// at 1.0; centre (0.5w, 0.45h); radius = max(w, h) * 0.78.
    static let clearStop: CGFloat = 0.68
    static let gradientCenterX: CGFloat = 0.5
    static let gradientCenterY: CGFloat = 0.45
    static let radiusFactor: CGFloat = 0.78

    /// Android testTag (LinkpointDesignExpansionTest asserts it).
    static let overlayIdentifier = "pipboy_crt_scanline_overlay"

    /// Line y-positions for a canvas of the given height — the
    /// `while (y < size.height) { drawLine; y += stepPx }` loop.
    static func lineYs(forHeight height: CGFloat) -> [CGFloat] {
        guard height > 0 else { return [] }
        var ys: [CGFloat] = []
        var y: CGFloat = 0
        while y < height {
            ys.append(y)
            y += lineStep
        }
        return ys
    }
}

/// The CRT phosphor scanline + subtle vignette overlay — Android
/// `CrtScanlineOverlay` (DesignPackShells.kt:45). Non-blocking and
/// pointer-transparent (a pure Canvas draw, no hit testing).
/// `enabled` defaults to the environment value, exactly like
/// Android's `enabled: Boolean = LocalCrtEffectsEnabled.current`.
struct CrtScanlineOverlayView: View {
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.crtEffectsEnabled) private var environmentEnabled

    /// Explicit override; nil reads the environment (default true).
    var enabled: Bool?

    private var isEnabled: Bool { enabled ?? environmentEnabled }

    var body: some View {
        if isEnabled {
            Canvas { context, size in
                let scheme = theme.scheme
                let isLight = theme.extra.isLight
                let lineColor = (isLight ? scheme.primary.color : .black)
                    .opacity(isLight
                        ? CrtScanlineOverlayStyle.lightLineAlpha
                        : CrtScanlineOverlayStyle.darkLineAlpha)
                let glowColor = scheme.primary.color.opacity(isLight
                    ? CrtScanlineOverlayStyle.lightGlowAlpha
                    : CrtScanlineOverlayStyle.darkGlowAlpha)
                let vignetteColor = (isLight ? scheme.onSurface.color : .black)
                    .opacity(isLight
                        ? CrtScanlineOverlayStyle.lightVignetteAlpha
                        : CrtScanlineOverlayStyle.darkVignetteAlpha)
                for y in CrtScanlineOverlayStyle.lineYs(forHeight: size.height) {
                    var path = Path()
                    path.move(to: CGPoint(x: 0, y: y))
                    path.addLine(to: CGPoint(x: size.width, y: y))
                    context.stroke(
                        path,
                        with: .color(lineColor),
                        lineWidth: CrtScanlineOverlayStyle.lineWidth
                    )
                }
                let radius = max(size.width, size.height)
                    * CrtScanlineOverlayStyle.radiusFactor
                if radius > 1 {
                    let center = CGPoint(
                        x: size.width * CrtScanlineOverlayStyle.gradientCenterX,
                        y: size.height * CrtScanlineOverlayStyle.gradientCenterY
                    )
                    let gradient = Gradient(stops: [
                        .init(color: glowColor, location: 0),
                        .init(color: .clear, location: CrtScanlineOverlayStyle.clearStop),
                        .init(color: vignetteColor, location: 1),
                    ])
                    context.fill(
                        Path(CGRect(origin: .zero, size: size)),
                        with: .radialGradient(
                            gradient, center: center,
                            startRadius: 0, endRadius: radius
                        )
                    )
                }
            }
            .allowsHitTesting(false)
            .accessibilityIdentifier(CrtScanlineOverlayStyle.overlayIdentifier)
        }
    }
}

/// The CRT host preference — Android `Prefs.crtEffectsEnabled`
/// (Prefs.kt:26, default TRUE) + `ViewerHost.crtEffectsEnabled` /
/// `setCrtEffectsEnabled` (ViewerHost.kt:345,939). UserDefaults key
/// verbatim ("crt_effects_enabled"); default true, matching all
/// three Android defaults. This is the pref D350-1 / D351-1 /
/// D352-1 waited for: at landing, LinkpointApp reads
/// `CrtEffectsPreference.shared.isEnabled` into the
/// `crtEffectsEnabled` environment value (the Root.kt:76,81 wiring)
/// and passes it to the staged-350 preview card.
@Observable
final class CrtEffectsPreference {
    static let userDefaultsKey = "crt_effects_enabled"
    static let defaultValue = true

    static let shared = CrtEffectsPreference()

    var isEnabled: Bool {
        didSet { defaults.set(isEnabled, forKey: Self.userDefaultsKey) }
    }

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.isEnabled = defaults.object(forKey: Self.userDefaultsKey)
            as? Bool ?? Self.defaultValue
    }
}

/// The environment value carrying the CRT pref down the view tree —
/// Android `LocalCrtEffectsEnabled` (Theme.kt:56, default true).
private struct CrtEffectsEnabledKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    var crtEffectsEnabled: Bool {
        get { self[CrtEffectsEnabledKey.self] }
        set { self[CrtEffectsEnabledKey.self] = newValue }
    }
}

// MARK: - §2. Shell style tables

/// Pip-Boy console shell geometry — Android `PipBoyConsoleShell`
/// + `PipBoyTelemetryCell` (DesignPackShells.kt:115-373). All
/// numbers verbatim (dp → pt 1:1); colours are scheme roles.
enum PipBoyShellStyle {
    static let railWidth: CGFloat = 118
    static let railVerticalPadding: CGFloat = 8
    static let railHorizontalPadding: CGFloat = 6
    static let tabSpacing: CGFloat = 4
    static let headerHorizontalPadding: CGFloat = 6
    static let headerVerticalPadding: CGFloat = 4
    static let dividerThickness: CGFloat = 1.5
    static let dividerAlpha: CGFloat = 0.7
    static let verticalDividerAlpha: CGFloat = 0.65
    static let tabMinHeight: CGFloat = 48
    static let tabCornerRadius: CGFloat = 2
    static let tabHorizontalPadding: CGFloat = 8
    static let tabVerticalPadding: CGFloat = 8
    static let tabIconSize: CGFloat = 16
    static let tabIconTextSpacing: CGFloat = 6
    static let activeBackgroundAlpha: CGFloat = 0.65
    static let activeBorderWidth: CGFloat = 1.5
    static let inactiveBorderWidth: CGFloat = 0.75
    static let inactiveBorderAlpha: CGFloat = 0.45
    static let topBarHorizontalPadding: CGFloat = 10
    static let topBarTrailingPadding: CGFloat = 4
    static let topBarTopPadding: CGFloat = 4
    static let topBarBottomPadding: CGFloat = 2
    /// Notched top-tab bar (mobile): notch rise 4 pt, tab min
    /// 56 × 48, baseline 1.5 pt @ 0.75, tab letter-spacing 1.1.
    static let topTabMinWidth: CGFloat = 56
    static let topTabMinHeight: CGFloat = 48
    static let topTabHorizontalPadding: CGFloat = 10
    static let topTabVerticalPadding: CGFloat = 10
    static let notchTop: CGFloat = 4
    static let topTabLetterSpacing: CGFloat = 1.1
    static let topTabBaselineAlpha: CGFloat = 0.75
    static let wideDividerAlpha: CGFloat = 0.7
    /// Bottom telemetry bar (mobile, keyboard hidden): divider
    /// 1.5 @ 0.8, row padding h8 / v6, cell spacing 6.
    static let telemetryDividerThickness: CGFloat = 1.5
    static let telemetryDividerAlpha: CGFloat = 0.8
    static let telemetryHorizontalPadding: CGFloat = 8
    static let telemetryVerticalPadding: CGFloat = 6
    static let telemetrySpacing: CGFloat = 6
    /// Telemetry cell: primaryContainer @ 0.28, 1 pt border
    /// primary @ 0.45, corner 2, padding h8 / v5.
    static let cellBackgroundAlpha: CGFloat = 0.28
    static let cellBorderWidth: CGFloat = 1
    static let cellBorderAlpha: CGFloat = 0.45
    static let cellCornerRadius: CGFloat = 2
    static let cellHorizontalPadding: CGFloat = 8
    static let cellVerticalPadding: CGFloat = 5
    /// Rail telemetry block (Android ef97aa45): POS,
    /// LINK gauge, L$ and CRT cells stack label over
    /// value at full rail width so long values
    /// (128,128,24 / 255,255,4096) never overflow
    /// beside their label. Fixed chrome budget:
    /// header label 28, telemetry block 168 (was
    /// 128 before stacking), each scaled by font
    /// scale; stacked cell padding h6 / v3, row
    /// cell padding v4 (Android PipBoyTelemetryCell).
    static let railHeaderLabelHeight: CGFloat = 28
    static let railTelemetryBlockHeight: CGFloat = 168
    static let stackedCellHorizontalPadding: CGFloat = 6
    static let stackedCellVerticalPadding: CGFloat = 3
    static let rowCellVerticalPadding: CGFloat = 4
    /// Rail cells in Android order; LINK is the
    /// gauge cell, the rest stacked text cells.
    static let railTelemetryLabels = ["POS", "LINK", "L$", "CRT"]

    /// Vertical padding for a telemetry cell by form.
    static func cellVerticalPadding(stacked: Bool) -> CGFloat {
        stacked ? stackedCellVerticalPadding
            : rowCellVerticalPadding
    }

    /// Fixed rail chrome heights at a font scale:
    /// header 28 x scale, telemetry 168 x scale +
    /// divider + 2 x base gap (Android budget
    /// contract). Non-finite/negative inputs
    /// sanitise to scale 1 / zero extras.
    static func railChromeHeights(
        fontScale: CGFloat,
        divider: CGFloat,
        baseGap: CGFloat
    ) -> (header: CGFloat, telemetry: CGFloat) {
        let scale = fontScale.isFinite && fontScale > 0
            ? fontScale : 1
        let div = divider.isFinite ? max(divider, 0) : 0
        let gap = baseGap.isFinite ? max(baseGap, 0) : 0
        return (
            header: railHeaderLabelHeight * scale,
            telemetry: railTelemetryBlockHeight * scale
                + div + gap * 2
        )
    }

    static let railHeaderText = "[ PIP-OS ]"
    static let rootIdentifier = "shell_pipboy_root"
    static let railIdentifier = "shell_pipboy_rail"
    static let topTabsIdentifier = "shell_pipboy_top_tabs"
    static let telemetryBarIdentifier = "shell_pipboy_telemetry_bar"
    static let railTelemetryIdentifier =
        "shell_pipboy_rail_telemetry"
    /// Rail base gap fed to the dock solver:
    /// the tab spacing (Android clamps its
    /// panel-gap half into 2...6; 4 is in range).
    static let railBaseGap: CGFloat = 4

    /// Title is bracketed: "[ $title ]" (DesignPackShells.kt:229).
    static func bracketedTitle(_ title: String) -> String { "[ \(title) ]" }
}

/// Stargate Command shell geometry — Android
/// `StargateCommandShell` + `StargateChevronStrip`
/// (DesignPackShells.kt:379-~595). All numbers verbatim.
enum StargateShellStyle {
    static let railWidth: CGFloat = 96
    static let railVerticalPadding: CGFloat = 8
    static let railHorizontalPadding: CGFloat = 6
    static let tabSpacing: CGFloat = 6
    static let headerLetterSpacing: CGFloat = 2
    static let dividerThickness: CGFloat = 1.25
    static let railDividerAlpha: CGFloat = 0.55
    static let verticalDividerAlpha: CGFloat = 0.45
    static let tabMinHeight: CGFloat = 52
    static let tabCornerRadius: CGFloat = 4
    static let activeBackgroundAlpha: CGFloat = 0.72
    static let activeBorderWidth: CGFloat = 1.5
    static let inactiveBorderWidth: CGFloat = 1
    static let inactiveBorderAlpha: CGFloat = 0.6
    static let tabIconSize: CGFloat = 18
    /// 7-chevron telemetry strip: 10 pt high, 6 pt gaps, 4 pt tip
    /// (at most 25% of the segment width).
    static let chevronStripHeight: CGFloat = 10
    static let chevronCount = 7
    static let chevronGap: CGFloat = 6
    static let chevronTip: CGFloat = 4
    static let chevronTipMaxFraction: CGFloat = 0.25
    static let chevronMinSegmentWidth: CGFloat = 8
    /// Locked chevron = primary; engaged = secondary @ 0.7;
    /// idle = outlineVariant @ 0.45.
    static let chevronEngagedAlpha: CGFloat = 0.7
    static let chevronIdleAlpha: CGFloat = 0.45
    static let titleLetterSpacing: CGFloat = 1.4
    static let topBarHorizontalPadding: CGFloat = 12
    static let topBarTrailingPadding: CGFloat = 4
    static let topBarTopPadding: CGFloat = 2
    static let topBarBottomPadding: CGFloat = 6
    /// Bottom dock (mobile, keyboard hidden): divider 1.25 @ 0.5,
    /// row padding h6 / v4, tab spacing 4, tab min 52, corner 4,
    /// active bg @ 0.65, borders 1.25 / 0.75 @ 0.4, indicator bar
    /// 18 wide when active else 8, 2.5 high, icon 18, label 9 pt.
    static let dockDividerThickness: CGFloat = 1.25
    static let dockDividerAlpha: CGFloat = 0.5
    static let dockHorizontalPadding: CGFloat = 6
    static let dockVerticalPadding: CGFloat = 4
    static let dockTabSpacing: CGFloat = 4
    static let dockTabMinHeight: CGFloat = 52
    static let dockTabCornerRadius: CGFloat = 4
    static let dockActiveBackgroundAlpha: CGFloat = 0.65
    static let dockActiveBorderWidth: CGFloat = 1.25
    static let dockInactiveBorderWidth: CGFloat = 0.75
    static let dockInactiveBorderAlpha: CGFloat = 0.4
    static let dockIndicatorActiveWidth: CGFloat = 18
    static let dockIndicatorInactiveWidth: CGFloat = 8
    static let dockIndicatorHeight: CGFloat = 2.5
    static let dockIconSize: CGFloat = 18
    static let dockLabelFontSize: CGFloat = 9

    static let railHeaderText = "SGC"
    static let rootIdentifier = "shell_stargate_root"
    static let railIdentifier = "shell_stargate_rail"
    static let dockIdentifier = "shell_stargate_dock"

    /// Chevron state for strip position `index` against the
    /// active (selected-tab) index — locked / engaged / idle.
    enum ChevronState { case locked, engaged, idle }
    static func chevronState(index: Int, activeIndex: Int) -> ChevronState {
        if index == activeIndex { return .locked }
        if index < activeIndex { return .engaged }
        return .idle
    }

    /// One chevron segment width for a strip of the given total
    /// width — `(total - gap * (count - 1)) / count`, at least 8.
    static func segmentWidth(totalWidth: CGFloat) -> CGFloat {
        let count = CGFloat(chevronCount)
        return max(
            (totalWidth - chevronGap * (count - 1)) / count,
            chevronMinSegmentWidth
        )
    }

    /// Subtitle line: "CHEVRON n · SUBTITLE"
    /// (DesignPackShells.kt, Stargate top bar).
    static func chevronSubtitle(activeIndex: Int, subtitle: String) -> String {
        "CHEVRON \(activeIndex + 1) · \(subtitle.uppercased())"
    }
}

/// Liquid Glass shell geometry — Android `LiquidGlassShell`
/// (DesignPackShells.kt:~600-820). All numbers verbatim.
enum LiquidGlassShellStyle {
    /// Specular rim: vertical gradient onSurface @ 0.26 →
    /// primary @ 0.18.
    static let rimTopAlpha: CGFloat = 0.26
    static let rimBottomAlpha: CGFloat = 0.18
    /// Wide rail capsule: corner 28, surfaceContainerHigh @ 0.84,
    /// 1 pt rim border, elevation 6, width 84, padding
    /// start 10 / top 10 / bottom 10, column padding v12 / h6,
    /// tab spacing 6.
    static let railWidth: CGFloat = 84
    static let railCornerRadius: CGFloat = 28
    static let railSurfaceAlpha: CGFloat = 0.84
    static let railBorderWidth: CGFloat = 1
    static let railElevation: CGFloat = 6
    static let railPadding: CGFloat = 10
    static let railColumnVerticalPadding: CGFloat = 12
    static let railColumnHorizontalPadding: CGFloat = 6
    static let railTabSpacing: CGFloat = 6
    /// Rail pill: corner 20, active bg primaryContainer @ 0.85,
    /// min height 52, padding v6 / h4, icon 20.
    static let pillCornerRadius: CGFloat = 20
    static let pillActiveBackgroundAlpha: CGFloat = 0.85
    static let pillMinHeight: CGFloat = 52
    static let pillVerticalPadding: CGFloat = 6
    static let pillHorizontalPadding: CGFloat = 4
    static let pillIconSize: CGFloat = 20
    /// Top canopy: corner 24, surfaceContainerHigh @ 0.86,
    /// elevation 4, padding h10 / v6, row padding start 16 /
    /// end 6 / top 4 / bottom 4.
    static let canopyCornerRadius: CGFloat = 24
    static let canopySurfaceAlpha: CGFloat = 0.86
    static let canopyElevation: CGFloat = 4
    static let canopyHorizontalPadding: CGFloat = 10
    static let canopyVerticalPadding: CGFloat = 6
    static let canopyRowStartPadding: CGFloat = 16
    static let canopyRowEndPadding: CGFloat = 6
    static let canopyRowVerticalPadding: CGFloat = 4
    /// Bottom dock island: corner 28, surfaceContainerHigh @ 0.88,
    /// elevation 6, padding h10 / v6, row padding h6 / v5,
    /// tab spacing 2, pill corner 22, min height 48, icon 19,
    /// label 10 pt.
    static let dockCornerRadius: CGFloat = 28
    static let dockSurfaceAlpha: CGFloat = 0.88
    static let dockElevation: CGFloat = 6
    static let dockHorizontalPadding: CGFloat = 10
    static let dockVerticalPadding: CGFloat = 6
    static let dockRowHorizontalPadding: CGFloat = 6
    static let dockRowVerticalPadding: CGFloat = 5
    static let dockTabSpacing: CGFloat = 2
    static let dockPillCornerRadius: CGFloat = 22
    static let dockPillMinHeight: CGFloat = 48
    static let dockPillIconSize: CGFloat = 19
    static let dockPillLabelFontSize: CGFloat = 10

    static let rootIdentifier = "shell_liquid_glass_root"
    static let railIdentifier = "shell_liquid_glass_rail"
    static let dockIdentifier = "shell_liquid_glass_dock"
}

/// Material 3 Expressive shell geometry — Android
/// `M3ExpressiveShell` (DesignPackShells.kt:~830-991).
/// NavigationRail / NavigationBar are rebuilt as plain SwiftUI
/// rows with the same geometry — no Material components on iOS.
enum M3ShellStyle {
    /// Content surface: 24 pt top corners, background colour.
    static let contentTopCornerRadius: CGFloat = 24
    /// Rail top spacer 8; dock NavigationBar elevation 4.
    static let railTopSpacing: CGFloat = 8
    static let dockElevation: CGFloat = 4

    static let rootIdentifier = "shell_m3_expressive_root"
    static let railIdentifier = "shell_m3_expressive_rail"
    static let dockIdentifier = "shell_m3_expressive_dock"
}

// MARK: - §3. Presence chip

/// The presence quick-switch chip — Android `ThemedHudChip`
/// (ThemedToolChrome.kt:724) as used by the Account Hub presence
/// strip (Root.kt:765+). Shape / inactive background / border for
/// the four new packs only; the eight old chromes keep their own
/// rules (not part of R5). Label casing follows the pack
/// (`uppercaseHeaders`), via `theme.header(_:)`.
enum DesignPackPresenceChipStyle {
    /// PIP_BOY 2 / STARGATE 4 / LIQUID 999 / M3 999.
    static func cornerRadius(for chrome: NavChrome) -> CGFloat {
        switch chrome {
        case .pipBoy: return 2
        case .stargateCommand: return 4
        case .liquidGlass, .m3Expressive: return 999
        default: return 4
        }
    }

    /// Inactive background alpha: PIP_BOY background @ 0.88,
    /// STARGATE surfaceContainerLow @ 0.88, LIQUID
    /// surfaceContainerHigh @ 0.78, M3 surfaceContainerHigh @ 0.86.
    static func inactiveBackgroundAlpha(for chrome: NavChrome) -> CGFloat {
        switch chrome {
        case .pipBoy, .stargateCommand: return 0.88
        case .liquidGlass: return 0.78
        case .m3Expressive: return 0.86
        default: return 0.86
        }
    }

    /// Border width: PIP_BOY 1.5 / STARGATE 1.25 / LIQUID 1 / M3 1.
    static func borderWidth(for chrome: NavChrome) -> CGFloat {
        switch chrome {
        case .pipBoy: return 1.5
        case .stargateCommand: return 1.25
        case .liquidGlass, .m3Expressive: return 1
        default: return 1
        }
    }

    /// Inactive border alpha against the accent (PIP_BOY 0.55) or
    /// the outlineVariant / onSurface role — Android's
    /// `hudChipColors` inactive branch (ThemedToolChrome.kt:691):
    /// PIP_BOY accent vs background, STARGATE onSurface vs
    /// surfaceContainerLow, LIQUID + M3 onSurface vs
    /// surfaceContainerHigh.
    enum BorderRole { case accentFaded, outlineVariant, onSurfaceFaded }
    static func inactiveBorderRole(for chrome: NavChrome) -> BorderRole {
        switch chrome {
        case .pipBoy: return .accentFaded
        case .stargateCommand: return .outlineVariant
        case .liquidGlass: return .onSurfaceFaded
        case .m3Expressive: return .outlineVariant
        default: return .outlineVariant
        }
    }
}

extension MorePresenceStatus {
    /// Android `PresenceStatus.shortLabel`
    /// (`core/tools/PresenceAndAo.kt:10`): "Online" / "Away" /
    /// "Busy" — the chip label, shorter than `.label`
    /// ("Busy (Do Not Disturb)"). Defined here (not in
    /// staged-352) because only the Account Hub chips use it.
    var shortLabel: String {
        switch self {
        case .online: return "Online"
        case .away: return "Away"
        case .busy: return "Busy"
        }
    }
}

/// One presence chip in the Account Hub strip. Active chips take
/// the accent background with the matched on-colour
/// (`theme.onColor(for: .primary)` — the iOS form of Android's
/// `activeAccentForeground`); inactive chips follow
/// `DesignPackPresenceChipStyle`.
struct DesignPackPresenceChip: View {
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointReduceTransparency) private var reduceTransparency

    let status: MorePresenceStatus
    let isActive: Bool
    let onSelect: () -> Void

    /// Presence icon — Android `PresenceStatus.icon()`
    /// (PresenceAndLogsUi.kt:60): ONLINE CheckCircle, AWAY
    /// Schedule, BUSY DoNotDisturbOn.
    static func systemImage(for status: MorePresenceStatus) -> String {
        switch status {
        case .online: return "checkmark.circle.fill"
        case .away: return "clock.fill"
        case .busy: return "minus.circle.fill"
        }
    }

    var body: some View {
        let chrome = theme.layout.navChrome
        let scheme = theme.scheme
        let opaqueSurfaces = reduceTransparency || !theme.glassEffectsEnabled
        let inactiveAlpha = theme.resolvedSurfaceAlpha(
            DesignPackPresenceChipStyle.inactiveBackgroundAlpha(for: chrome),
            reduceTransparency: reduceTransparency
        )
        let background: Color = isActive
            ? scheme.primary.color
            : {
                switch chrome {
                case .pipBoy: return scheme.background.color.opacity(inactiveAlpha)
                case .stargateCommand: return scheme.surfaceContainerLow.color.opacity(inactiveAlpha)
                default: return scheme.surfaceContainerHigh.color.opacity(inactiveAlpha)
                }
            }()
        let foreground: Color = isActive
            ? theme.onColor(for: .primary).color
            : {
                switch chrome {
                case .pipBoy: return scheme.primary.color
                default: return scheme.onSurface.color
                }
            }()
        let borderColor: Color = {
            if isActive { return scheme.primary.color }
            switch DesignPackPresenceChipStyle.inactiveBorderRole(for: chrome) {
            case .accentFaded:
                return opaqueSurfaces ? scheme.primary.color : scheme.primary.color.opacity(0.55)
            case .outlineVariant:
                return scheme.outlineVariant.color
            case .onSurfaceFaded:
                return opaqueSurfaces ? scheme.outlineVariant.color : scheme.onSurface.color.opacity(0.22)
            }
        }()
        Button(action: onSelect) {
            HStack(spacing: theme.spacing(.micro)) {
                Image(systemName: Self.systemImage(for: status))
                    .linkpointFont(14)
                Text(theme.header(status.shortLabel))
                    .linkpointFont(13, weight: .medium, design: theme.layout.bodyDesign)
            }
            .linkpointPadding(.horizontal, .regular)
            .linkpointPadding(.vertical, .compact)
            .foregroundStyle(foreground)
            .background(background)
            .clipShape(RoundedRectangle(
                cornerRadius: DesignPackPresenceChipStyle.cornerRadius(for: chrome)
            ))
            .overlay {
                RoundedRectangle(
                    cornerRadius: DesignPackPresenceChipStyle.cornerRadius(for: chrome)
                )
                .stroke(
                    borderColor,
                    lineWidth: DesignPackPresenceChipStyle.borderWidth(for: chrome)
                )
            }
        }
        .buttonStyle(LinkpointFocusableButtonStyle(
            cornerRadius: DesignPackPresenceChipStyle.cornerRadius(for: chrome)
        ))
        .linkpointSelectableControl(
            label: status.shortLabel,
            isSelected: isActive,
            identifier: "account_hub_presence_\(status.rawValue)"
        )
    }
}

// MARK: - §4. Header actions + Account Hub

/// The shared header-action row — Android `HeaderActionIcons`
/// (Root.kt:593+, reworked in R5, now internal). Three anchors:
/// (1) compact L$ balance pill, (2) Theme & Layout button,
/// (3) unified Account Hub button (avatar + presence dot).
/// The teleport-history buttons live in the hub sheet now, NOT in
/// the top bar — Android moved them there in this same commit
/// (DeclutterUiContractTest pins the placement).
///
/// The hub needs session state iOS does not have live yet, so
/// every session fact arrives as an explicit host parameter with
/// NO default (D352-2 pattern): `presenceStatus`, the teleport
/// flags, the saved-account count, the account/grid labels. The
/// host supplies the real values once base lands presenceConfig
/// (standing gap) and SessionBridge exposes teleport history /
/// saved accounts. Alt-account switching and presence settings
/// are callbacks — `AltAccountSwitcherDialog` /
/// `PresenceSettingsDialog` have no iOS equivalent yet (D353-4).
struct DesignPackHeaderActions: View {
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(SessionModalCoordinator.self) private var modalCoordinator: SessionModalCoordinator?
    @Environment(\.linkpointDifferentiateWithoutColor) private var differentiateWithoutColor
    @Environment(\.scenePhase) private var scenePhase

    let balance: String
    let presenceStatus: MorePresenceStatus
    let canGoBack: Bool
    let canGoForward: Bool
    let savedAccountCount: Int
    let accountLabel: String
    let gridLabel: String
    var voiceHostPresent: Bool = false
    var collapseSecondaryHeaderActions: Bool = false
    var voiceInputs: SplitCockpitHeaderPolicy.VoiceInputs = .init()
    let onOpenBalance: () -> Void
    let onOpenAppearance: () -> Void
    let onOpenMyProfile: () -> Void
    let onLogout: () -> Void
    let onSelectPresence: (MorePresenceStatus) -> Void
    let onTeleportBack: () -> Void
    let onTeleportForward: () -> Void
    let onOpenAltSwitcher: () -> Void
    let onOpenPresenceSettings: () -> Void

    /// Presence dot: 9 pt, 1.5 pt border in the surface colour
    /// (Root.kt:689).
    static let presenceDotSize: CGFloat = 9
    static let presenceDotBorderWidth: CGFloat = 1.5

    var body: some View {
        let scheme = theme.scheme
        let voicePlan = SplitCockpitHeaderPolicy.voiceHeaderPlan(
            hostPresent: voiceHostPresent,
            collapseSecondary: collapseSecondaryHeaderActions,
            inputs: voiceInputs
        )
        HStack(spacing: theme.spacing(.micro)) {
            if voicePlan.placement == .inlineButton {
                voiceInlineButton(plan: voicePlan, scheme: scheme)
            }

            // Anchor 1: compact L$ balance pill — primaryContainer
            // @ 0.55, 1 pt border primary @ 0.5, row padding
            // h10 / v5, labelLarge semibold primary, 44 pt min touch target.
            Button(action: onOpenBalance) {
                Text(balance)
                    .linkpointFont(14, weight: .semibold, design: theme.layout.bodyDesign)
                    .foregroundStyle(scheme.primary.color)
                    .linkpointPadding(.horizontal, .regular)
                    .linkpointPadding(.vertical, .compact)
                    .background(scheme.primaryContainer.color.opacity(0.55))
                    .clipShape(Capsule())
                    .overlay {
                        Capsule().stroke(scheme.primary.color.opacity(0.5), lineWidth: 1)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("topbar_balance_pill")
            .accessibilityLabel(AppLocalization.string(.chromeTopbarBalanceA11y, locale: locale))

            // Anchor 2: Theme & Layout selector. Declutter
            // slice 5: collapsed headers move it (and the
            // account hub) into the overflow menu below.
            if !collapseSecondaryHeaderActions {
                Button(action: onOpenAppearance) {
                    Image(systemName: LinkpointIcons.System.themeStudio.systemName)
                        .linkpointFont(18)
                        .foregroundStyle(scheme.onSurfaceVariant.color)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("topbar_appearance_button")
                .accessibilityLabel(AppLocalization.string(.chromeTopbarAppearanceA11y, locale: locale))
            }

            if collapseSecondaryHeaderActions
                || voicePlan.placement == .overflowMenuItem {
                Menu {
                    if collapseSecondaryHeaderActions {
                        Button(action: onOpenAppearance) {
                            Label(
                                AppLocalization.string(
                                    .chromeTopbarAppearanceA11y,
                                    locale: locale
                                ),
                                systemImage: LinkpointIcons.System.themeStudio.systemName
                            )
                        }
                        .accessibilityIdentifier(
                            "topbar_appearance_button"
                        )
                    }
                    if voicePlan.placement
                        == .overflowMenuItem {
                        Button {
                            modalCoordinator?.present(
                                .voiceControls(voicePlan)
                            )
                        } label: {
                            Label(
                                voicePlan.menuItemLabel,
                                systemImage: voicePlan.icon.systemImage
                            )
                        }
                        .accessibilityIdentifier(
                            voicePlan.menuItemIdentifier
                        )
                    }
                    if collapseSecondaryHeaderActions {
                        Button {
                            modalCoordinator?.present(
                                .accountHub
                            )
                        } label: {
                            Label(
                                AppLocalization.string(
                                    .chromeTopbarAccountMenuA11y,
                                    locale: locale,
                                    placeholders: [
                                        "status":
                                            presenceStatus.label,
                                    ]
                                ),
                                systemImage: LinkpointIcons.Avatar.accountCircle.systemName
                            )
                        }
                        .accessibilityIdentifier(
                            "topbar_account_hub_button"
                        )
                    }
                } label: {
                    Image(systemName: LinkpointIcons.Action.moreVertical.systemName)
                        .linkpointFont(18)
                        .foregroundStyle(scheme.onSurfaceVariant.color)
                        .frame(
                            minWidth: CGFloat(voicePlan.minTarget),
                            minHeight: CGFloat(voicePlan.minTarget)
                        )
                        .contentShape(Rectangle())
                }
                .accessibilityIdentifier("topbar_overflow_menu_button")
                .accessibilityLabel(AppLocalization.string(.chromeTopbarMoreActionsA11y, locale: locale))
            }

            // Anchor 3: unified Account Hub — avatar icon + shape-encoded
            if !collapseSecondaryHeaderActions {
                // presence indicator; the sheet holds profile, presence,
                // teleport history, alts, and Log Out.
                Button {
                    modalCoordinator?.present(.accountHub)
                } label: {
                    HStack(spacing: theme.spacing(.micro)) {
                        ZStack(alignment: .bottomTrailing) {
                            Image(systemName: LinkpointIcons.Avatar.accountCircle.systemName)
                                .linkpointFont(22)
                                .foregroundStyle(scheme.onSurfaceVariant.color)
                            MorePresenceIndicator(
                                status: presenceStatus,
                                size: Self.presenceDotSize,
                                borderWidth: Self.presenceDotBorderWidth,
                                surfaceColor: scheme.surface.color
                            )
                        }
                        if differentiateWithoutColor {
                            Text(presenceStatus.shortLabel)
                                .linkpointFont(.caption2, weight: .semibold)
                                .foregroundStyle(scheme.onSurface.color)
                                .linkpointPadding(.horizontal, .compact)
                                .linkpointPadding(.vertical, .micro)
                                .background(scheme.surfaceContainerHigh.color, in: Capsule())
                                .overlay {
                                    Capsule().stroke(scheme.outlineVariant.color, lineWidth: 1)
                                }
                                .accessibilityHidden(true)
                        }
                    }
                    .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("topbar_account_hub_button")
                .accessibilityLabel(
                    AppLocalization.string(
                        .chromeTopbarAccountMenuA11y,
                        locale: locale,
                        placeholders: ["status": presenceStatus.label]
                    )
                )
            }
        }
        .onChange(of: voiceHostPresent) { _, present in
            if !SplitCockpitHeaderPolicy.voiceSheetStaysOpen(
                hostPresent: present,
                sceneActive: scenePhase == .active
            ) {
                modalCoordinator?.dismissIfActive { modal in
                    if case .voiceControls = modal { return true }
                    return false
                }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if !SplitCockpitHeaderPolicy.voiceSheetStaysOpen(
                hostPresent: voiceHostPresent,
                sceneActive: phase == .active
            ) {
                modalCoordinator?.dismissIfActive { modal in
                    if case .voiceControls = modal { return true }
                    return false
                }
            }
        }
    }

    private func voiceInlineButton(
        plan: SplitCockpitHeaderPolicy.VoiceHeaderPlan,
        scheme: LinkpointScheme
    ) -> some View {
        let colors = voiceToneColors(for: plan.tone, scheme: scheme)
        return Button {
            modalCoordinator?.present(.voiceControls(plan))
        } label: {
            HStack(spacing: theme.spacing(.micro)) {
                Image(systemName: plan.icon.systemImage)
                    .linkpointFont(.footnote, weight: .semibold)
                Text(plan.label)
                    .linkpointFont(.footnote, weight: .semibold, design: theme.layout.bodyDesign)
                    .accessibleLineLimit(1)
            }
            .foregroundStyle(colors.foreground)
            .linkpointPadding(.horizontal, .regular)
            .linkpointPadding(.vertical, .compact)
            .background(colors.background, in: Capsule())
            .overlay {
                Capsule().stroke(colors.border, lineWidth: 1)
            }
            .frame(minWidth: CGFloat(plan.minTarget), minHeight: CGFloat(plan.minTarget))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(plan.buttonIdentifier)
        .accessibilityLabel(plan.accessibilityLabel)
        .accessibilityValue(SplitCockpitHeaderPolicy.voiceLabel(voiceInputs))
    }

    private func voiceToneColors(
        for tone: SplitCockpitHeaderPolicy.VoiceTone,
        scheme: LinkpointScheme
    ) -> (background: Color, border: Color, foreground: Color) {
        switch tone {
        case .live:
            return (
                scheme.primaryContainer.color,
                scheme.primary.color,
                scheme.onPrimaryContainer.color
            )
        case .failed:
            return (
                scheme.errorContainer.color,
                scheme.error.color,
                scheme.onErrorContainer.color
            )
        case .neutral:
            return (
                scheme.surface.color,
                scheme.outlineVariant.color,
                scheme.onSurfaceVariant.color
            )
        }
    }
}

/// The Account Hub sheet — Android `HeaderActionIcons`'s
/// ModalBottomSheet (Root.kt:700+, `account_hub_sheet`).
/// Resident header, presence quick-switch strip, teleport history
/// (only when Back/Forward is available), Switch Alt row, Log Out
/// footer. All session facts are host parameters (see
/// `DesignPackHeaderActions`).
struct AccountHubSheet: View {
    @Environment(\.linkpointTheme) private var theme

    let balance: String
    let presenceStatus: MorePresenceStatus
    let canGoBack: Bool
    let canGoForward: Bool
    let savedAccountCount: Int
    let accountLabel: String
    let gridLabel: String
    let onOpenMyProfile: () -> Void
    let onLogout: () -> Void
    let onSelectPresence: (MorePresenceStatus) -> Void
    let onTeleportBack: () -> Void
    let onTeleportForward: () -> Void
    let onOpenAltSwitcher: () -> Void
    let onOpenPresenceSettings: () -> Void

    /// Resident avatar 38 pt, presence dot 11 pt, 1.5 pt border
    /// in surfaceContainerLow; sheet padding h16 / bottom 24;
    /// section spacing 12; action min height 48.
    static let avatarSize: CGFloat = 38
    static let sheetDotSize: CGFloat = 11
    static let sheetDotBorderWidth: CGFloat = 1.5
    static let sheetHorizontalPadding: CGFloat = 16
    static let sheetBottomPadding: CGFloat = 24
    static let sectionSpacing: CGFloat = 12
    static let actionMinHeight: CGFloat = 48
    static let altRowBackgroundAlpha: CGFloat = 0.65
    static let logoutBorderAlpha: CGFloat = 0.65

    private var showsTeleportHistory: Bool { canGoBack || canGoForward }

    var body: some View {
        let scheme = theme.scheme
        let layout = theme.layout
        ScrollView {
            VStack(alignment: .leading, spacing: Self.sectionSpacing) {
                // Resident header: avatar + dot, name, and
                // "gridLabel · status · balance".
                AccessibleAdaptiveStack(
                    horizontalAlignment: .center,
                    verticalAlignment: .leading,
                    spacing: 10
                ) {
                    HStack(spacing: theme.spacing(.regular)) {
                        ZStack(alignment: .bottomTrailing) {
                            Image(systemName: LinkpointIcons.Avatar.accountCircle.systemName)
                                .linkpointFont(Self.avatarSize)
                                .foregroundStyle(scheme.primary.color)
                            MorePresenceIndicator(
                                status: presenceStatus,
                                size: Self.sheetDotSize,
                                borderWidth: Self.sheetDotBorderWidth,
                                surfaceColor: scheme.surfaceContainerLow.color
                            )
                        }
                        VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
                            Text(accountLabel)
                                .linkpointHeading(.h1)
                                .linkpointFont(16, weight: .semibold, design: layout.displayDesign)
                                .foregroundStyle(scheme.onSurface.color)
                                .accessibleLineLimit(1)
                            Text("\(gridLabel) · \(presenceStatus.label) · \(balance)")
                                .linkpointFont(12, weight: .regular, design: layout.bodyDesign)
                                .foregroundStyle(scheme.onSurfaceVariant.color)
                                .accessibleLineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Button(action: onOpenMyProfile) {
                        Text(L10n.Shell.Design.myProfile.key)
                            .linkpointFont(14, weight: .medium, design: layout.bodyDesign)
                            .linkpointPadding(.horizontal, .regular)
                            .frame(minHeight: Self.actionMinHeight)
                    }
                    .background(scheme.primaryContainer.color)
                    .foregroundStyle(scheme.onPrimaryContainer.color)
                    .clipShape(RoundedRectangle(cornerRadius: layout.cornerSmall))
                    .accessibilityIdentifier("topbar_my_profile_button")
                }

                // Presence quick-switch strip.
                AccessibleAdaptiveStack(
                    horizontalAlignment: .center,
                    verticalAlignment: .leading,
                    spacing: 8
                ) {
                    MoreSectionTitleView(title: "Presence")
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button(action: onOpenPresenceSettings) {
                        HStack(spacing: theme.spacing(.micro)) {
                            Image(systemName: LinkpointIcons.Action.edit.systemName)
                                .linkpointFont(16)
                            Text(L10n.Shell.Design.autoReply.key)
                                .linkpointFont(14, weight: .medium, design: layout.bodyDesign)
                        }
                        .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(scheme.primary.color)
                    .accessibilityIdentifier("account_hub_autoreply_button")
                }
                AccessibleAdaptiveStack(
                    horizontalAlignment: .center,
                    verticalAlignment: .leading,
                    spacing: 6
                ) {
                    ForEach(MorePresenceStatus.allCases, id: \.self) { status in
                        DesignPackPresenceChip(
                            status: status,
                            isActive: presenceStatus == status,
                            onSelect: { onSelectPresence(status) }
                        )
                    }
                }

                // Teleport History — only when Back/Forward is available.
                if showsTeleportHistory {
                    MoreSectionTitleView(title: "Teleport History")
                    AccessibleAdaptiveStack(
                        horizontalAlignment: .center,
                        verticalAlignment: .leading,
                        spacing: 8
                    ) {
                        Button(action: onTeleportBack) {
                            HStack(spacing: theme.spacing(.compact)) {
                                Image(systemName: LinkpointIcons.Nav.back.systemName)
                                    .linkpointFont(18)
                                Text(L10n.Shell.Design.tpBack.key)
                                    .linkpointFont(14, weight: .medium, design: layout.bodyDesign)
                            }
                            .frame(maxWidth: .infinity, minHeight: Self.actionMinHeight)
                        }
                        .disabled(!canGoBack)
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("topbar_teleport_back_button")
                        Button(action: onTeleportForward) {
                            HStack(spacing: theme.spacing(.compact)) {
                                Text(L10n.Shell.Design.tpForward.key)
                                    .linkpointFont(14, weight: .medium, design: layout.bodyDesign)
                                Image(systemName: LinkpointIcons.Nav.forward.systemName)
                                    .linkpointFont(18)
                            }
                            .frame(maxWidth: .infinity, minHeight: Self.actionMinHeight)
                        }
                        .disabled(!canGoForward)
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("topbar_teleport_forward_button")
                    }
                }

                // Switch Alt & Quick Actions.
                Button(action: onOpenAltSwitcher) {
                    HStack(spacing: theme.spacing(.regular)) {
                        Image(systemName: LinkpointIcons.Status.loading.systemName)
                            .linkpointFont(18)
                            .foregroundStyle(scheme.primary.color)
                        VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
                            Text(L10n.Shell.Design.switchAltAccount.key)
                                .linkpointFont(15, weight: .medium, design: layout.bodyDesign)
                                .foregroundStyle(scheme.onSurface.color)
                            Text(savedAccountCount > 1
                                ? "\(savedAccountCount) saved accounts ready"
                                : "Manage saved accounts & instant switching")
                                .linkpointFont(12, weight: .regular, design: layout.bodyDesign)
                                .foregroundStyle(scheme.onSurfaceVariant.color)
                        }
                        Spacer()
                    }
                    .linkpointPadding(.regular)
                }
                .buttonStyle(.plain)
                .background(scheme.surfaceContainerHigh.color.opacity(Self.altRowBackgroundAlpha))
                .clipShape(RoundedRectangle(cornerRadius: layout.cornerMedium))
                .overlay {
                    RoundedRectangle(cornerRadius: layout.cornerMedium)
                        .stroke(
                            scheme.outlineVariant.color.opacity(0.5),
                            // Interactive row: floored at
                            // controlBorderWidth (c1085), so a
                            // borderless pack still outlines it.
                            lineWidth: theme.borderStrokeWidth(
                                requested: layout.borderWidth)
                        )
                }
                .accessibilityIdentifier("topbar_alt_switcher_button")

                Divider()
                    .background(scheme.outlineVariant.color.opacity(0.5))

                // Separated safe Log Out footer — never beside Theme.
                Button(action: onLogout) {
                    HStack(spacing: theme.spacing(.cozy)) {
                        DirectionalIcon(.signOut)
                            .linkpointFont(18)
                        Text(L10n.Shell.Design.logOut.key)
                            .linkpointFont(15, weight: .medium, design: layout.bodyDesign)
                    }
                    .frame(maxWidth: .infinity, minHeight: Self.actionMinHeight)
                }
                .buttonStyle(.plain)
                .foregroundStyle(scheme.error.color)
                .overlay {
                    RoundedRectangle(cornerRadius: layout.cornerSmall)
                        .stroke(
                            scheme.error.color.opacity(Self.logoutBorderAlpha),
                            lineWidth: 1
                        )
                }
                .accessibilityIdentifier("topbar_logout_button")
            }
            .padding(.horizontal, Self.sheetHorizontalPadding)
            .padding(.bottom, Self.sheetBottomPadding)
        }
        .background(scheme.surfaceContainerLow.color)
        .accessibilityIdentifier("account_hub_sheet")
    }
}

// MARK: - §5. Shell context

/// Everything a design-pack shell needs from its host — the iOS
/// form of the shared parameter list every Android shell takes
/// (`title` / `subtitle` / `balance` / `selectedTab` / `isWide` /
/// `snack` / `host` / callbacks / `content`). Android's `snack`
/// (SnackbarHostState) has no iOS equivalent in this file — the
/// host owns transient messages; `isKeyboardVisible` replaces
/// Android's `rememberImeVisible()` (the host reads keyboard
/// notifications). Session facts default to the honest "unknown"
/// values (presence has NO default — the host must supply it, the
/// D352-2 rule — so it is the one required field).
struct DesignPackShellContext {
    var title: String
    var subtitle: String
    var balance: String
    var selectedTab: DesignPackTab
    var isWide: Bool
    var isKeyboardVisible: Bool = false
    var presenceStatus: MorePresenceStatus
    var canGoBack: Bool = false
    var canGoForward: Bool = false
    var savedAccountCount: Int = 0
    var accountLabel: String = "Resident"
    var gridLabel: String = "—"
    var voiceHostPresent: Bool = false
    var collapseSecondaryHeaderActions: Bool = false
    var voiceInputs: SplitCockpitHeaderPolicy.VoiceInputs = .init()
    var onSelectTab: (DesignPackTab) -> Void = { _ in }
    var onOpenBalance: () -> Void = {}
    var onOpenMyProfile: () -> Void = {}
    var onOpenAppearance: () -> Void = {}
    var onLogout: () -> Void = {}
    var onSelectPresence: (MorePresenceStatus) -> Void = { _ in }
    var onTeleportBack: () -> Void = {}
    var onTeleportForward: () -> Void = {}
    var onOpenAltSwitcher: () -> Void = {}
    var onOpenPresenceSettings: () -> Void = {}
}

extension DesignPackHeaderActions {
    /// Build the header actions from a shell context.
    init(context: DesignPackShellContext) {
        self.init(
            balance: context.balance,
            presenceStatus: context.presenceStatus,
            canGoBack: context.canGoBack,
            canGoForward: context.canGoForward,
            savedAccountCount: context.savedAccountCount,
            accountLabel: context.accountLabel,
            gridLabel: context.gridLabel,
            voiceHostPresent: context.voiceHostPresent,
            collapseSecondaryHeaderActions: context.collapseSecondaryHeaderActions,
            voiceInputs: context.voiceInputs,
            onOpenBalance: context.onOpenBalance,
            onOpenAppearance: context.onOpenAppearance,
            onOpenMyProfile: context.onOpenMyProfile,
            onLogout: context.onLogout,
            onSelectPresence: context.onSelectPresence,
            onTeleportBack: context.onTeleportBack,
            onTeleportForward: context.onTeleportForward,
            onOpenAltSwitcher: context.onOpenAltSwitcher,
            onOpenPresenceSettings: context.onOpenPresenceSettings
        )
    }
}

// MARK: - §6. Pip-Boy console shell

/// The U-shaped notch border of the active mobile top tab —
/// Android's `drawBehind` notch (DesignPackShells.kt:270-290):
/// left, top, and right rising borders, 1.5 pt, top 4 pt down.
private struct PipBoyNotchBorder: Shape {
    func path(in rect: CGRect) -> Path {
        let s = PipBoyShellStyle.dividerThickness
        let topY = PipBoyShellStyle.notchTop
        var path = Path()
        path.move(to: CGPoint(x: s / 2, y: rect.height))
        path.addLine(to: CGPoint(x: s / 2, y: topY))
        path.addLine(to: CGPoint(x: rect.width, y: topY))
        path.addLine(to: CGPoint(x: rect.width - s / 2, y: topY))
        path.addLine(to: CGPoint(x: rect.width - s / 2, y: rect.height))
        return path
    }
}

/// Pip-Boy wrist-console CRT shell — Android
/// `PipBoyConsoleShell` (DesignPackShells.kt:115-343). Wide =
/// 118 pt left rail ("[ PIP-OS ]", tabs, divider); narrow =
/// notched top tab bar. Bottom telemetry bar (TAB / BAL / STAT)
/// only when narrow and the keyboard is hidden. The CRT overlay
/// rides on top whenever the environment enables it (D353-1).
struct PipBoyConsoleShellView<Content: View>: View {
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.crtEffectsEnabled) private var crtEnabled
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTextScale)
    private var textScale

    let context: DesignPackShellContext
    @ViewBuilder let content: () -> Content

    private var telemetryStat: String {
        // Android uppercases unconditionally here
        // (DesignPackShells.kt:329,331), not via the pack rule.
        context.presenceStatus.label.uppercased()
    }

    var body: some View {
        // GeometryReader is safe-area-bounded by
        // default on iOS, so the measured height
        // is the rail height the dock solver
        // budgets against (minus rail padding).
        GeometryReader { proxy in
            let placement =
                CompressedRailItemLayoutPolicy
                .pipBoyTelemetryPlacement(
                    isWide: context.isWide,
                    keyboardVisible:
                        context.isKeyboardVisible,
                    availableRailHeightPt: max(
                        proxy.size.height
                            - PipBoyShellStyle
                            .railVerticalPadding * 2,
                        0),
                    baseGapPt:
                        PipBoyShellStyle.railBaseGap,
                    dividerThicknessPt:
                        PipBoyShellStyle
                        .dividerThickness,
                    fontScale: textScale,
                    itemCount:
                        DesignPackTab.allCases.count)
            ZStack {
                HStack(spacing: theme.spacing(.none)) {
                    if context.isWide {
                        rail(docked: placement == .rail)
                    }
                    mainColumn(placement: placement)
                }
                CrtScanlineOverlayView(
                    enabled: crtEnabled)
                    .allowsHitTesting(false)
            }
        }
        .background(theme.scheme.background.color)
        .accessibilityIdentifier(
            PipBoyShellStyle.rootIdentifier)
    }

    // Split out of `body` (Appetize 48952366622): the single
    // expression exceeded the type-checker's time budget.
    private func rail(docked: Bool) -> some View {
        let scheme = theme.scheme
        let layout = theme.layout
        return Group {
            VStack(alignment: .leading, spacing: PipBoyShellStyle.tabSpacing) {
                Text(PipBoyShellStyle.railHeaderText)
                    .linkpointHeading(.h2)
                    .linkpointFont(12, weight: .bold, design: layout.displayDesign)
                    .foregroundStyle(scheme.primary.color)
                    .padding(.horizontal, PipBoyShellStyle.headerHorizontalPadding)
                    .padding(.vertical, PipBoyShellStyle.headerVerticalPadding)
                Divider()
                    .background(scheme.primary.color.opacity(PipBoyShellStyle.dividerAlpha))
                    .frame(height: PipBoyShellStyle.dividerThickness)
                ForEach(DesignPackTab.allCases, id: \.self) { tab in
                    let active = context.selectedTab == tab
                    Button {
                        context.onSelectTab(tab)
                    } label: {
                        HStack(spacing: PipBoyShellStyle.tabIconTextSpacing) {
                            Image(systemName: tab.systemImage)
                                .linkpointFont(PipBoyShellStyle.tabIconSize)
                            Text(theme.header(tab.localizedLabel(in: locale)))
                                .linkpointFont(11, weight: active ? .bold : .medium, design: layout.bodyDesign)
                                .accessibleLineLimit(1)
                        }
                        .foregroundStyle(active ? scheme.primary.color : scheme.onSurfaceVariant.color)
                        .frame(maxWidth: .infinity, minHeight: PipBoyShellStyle.tabMinHeight, alignment: .leading)
                        .padding(.horizontal, PipBoyShellStyle.tabHorizontalPadding)
                        .padding(.vertical, PipBoyShellStyle.tabVerticalPadding)
                        .background(active
                            ? scheme.primaryContainer.color.opacity(PipBoyShellStyle.activeBackgroundAlpha)
                            : .clear)
                        .clipShape(RoundedRectangle(cornerRadius: PipBoyShellStyle.tabCornerRadius))
                        .overlay {
                            RoundedRectangle(cornerRadius: PipBoyShellStyle.tabCornerRadius)
                                .stroke(
                                    active ? scheme.primary.color : scheme.outlineVariant.color.opacity(PipBoyShellStyle.inactiveBorderAlpha),
                                    lineWidth: active ? PipBoyShellStyle.activeBorderWidth : PipBoyShellStyle.inactiveBorderWidth
                                )
                        }
                    }
                    .modifier(TabInteractiveBorderHostModifier(
                        layout: layout, cornerRadius: PipBoyShellStyle.tabCornerRadius,
                        strokeColor: scheme.outline.color))
                    .buttonStyle(LinkpointFocusableButtonStyle(cornerRadius: PipBoyShellStyle.tabCornerRadius))
                    .linkpointSelectableControl(
                        label: tab.localizedLabel(in: locale),
                        isSelected: active,
                        identifier: tab.identifier
                    )
                }
                if docked {
                    Divider()
                        .background(
                            scheme.primary.color.opacity(
                                PipBoyShellStyle
                                    .dividerAlpha))
                        .frame(
                            height: PipBoyShellStyle
                                .dividerThickness)
                    // Stacked rail telemetry (Android
                    // PipBoyRailTelemetryBlock form):
                    // the same TAB/BAL/STAT cells the
                    // bottom bar shows, label over
                    // value at full rail width. POS/
                    // LINK producers do not exist in
                    // the iOS shell context yet, so no
                    // values are invented for them.
                    VStack(
                        spacing: PipBoyShellStyle
                            .tabSpacing
                    ) {
                        PipBoyTelemetryCellView(
                            label: "TAB",
                            value: context.selectedTab
                                .localizedLabel(
                                    in: locale)
                                .uppercased(),
                            stacked: true)
                        PipBoyTelemetryCellView(
                            label: "BAL",
                            value: context.balance,
                            stacked: true)
                        PipBoyTelemetryCellView(
                            label: "STAT",
                            value: telemetryStat,
                            stacked: true)
                    }
                    .accessibilityIdentifier(
                        PipBoyShellStyle
                            .railTelemetryIdentifier)
                }
                Spacer()
            }
            .frame(width: PipBoyShellStyle.railWidth)
            .padding(.vertical, PipBoyShellStyle.railVerticalPadding)
            .padding(.horizontal, PipBoyShellStyle.railHorizontalPadding)
            .background(scheme.surface.color)
            .accessibilityIdentifier(PipBoyShellStyle.railIdentifier)
            Divider()
                .background(scheme.primary.color.opacity(PipBoyShellStyle.verticalDividerAlpha))
                .frame(width: PipBoyShellStyle.dividerThickness)
        }
    }

    private func mainColumn(
        placement: CompressedRailItemLayoutPolicy
            .PipBoyTelemetryPlacement
    ) -> some View {
        let scheme = theme.scheme
        let layout = theme.layout
        return VStack(spacing: theme.spacing(.none)) {
            // Top phosphor bezel hairline + status row.
            VStack(spacing: theme.spacing(.none)) {
                Divider()
                    .background(scheme.primary.color)
                    .frame(height: PipBoyShellStyle.dividerThickness)
                AccessibleAdaptiveStack(
                    horizontalAlignment: .center,
                    verticalAlignment: .leading,
                    spacing: 8
                ) {
                    VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
                        Text(PipBoyShellStyle.bracketedTitle(context.title))
                            .linkpointHeading(.h1)
                            .linkpointFont(16, weight: .bold, design: layout.displayDesign)
                            .foregroundStyle(scheme.primary.color)
                            .accessibleLineLimit(1)
                        if !context.subtitle.isEmpty {
                            Text(theme.header(context.subtitle))
                                .linkpointFont(11, weight: .regular, design: layout.bodyDesign)
                                .foregroundStyle(scheme.onSurfaceVariant.color)
                                .accessibleLineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    DesignPackHeaderActions(context: context)
                }
                .padding(.leading, PipBoyShellStyle.topBarHorizontalPadding)
                .padding(.trailing, PipBoyShellStyle.topBarTrailingPadding)
                .padding(.top, PipBoyShellStyle.topBarTopPadding)
                .padding(.bottom, PipBoyShellStyle.topBarBottomPadding)
                // Notched top tab bar (narrow) or hairline (wide).
                if !context.isWide {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .bottom, spacing: theme.spacing(.micro)) {
                            ForEach(DesignPackTab.compactTabs, id: \.self) { tab in
                                let active = context.selectedTab.compactSelection == tab
                                Button {
                                    context.onSelectTab(tab)
                                } label: {
                                    Text(theme.header(tab.localizedLabel(in: locale)))
                                        .linkpointFont(12, weight: active ? .bold : .medium, design: layout.bodyDesign)
                                        .tracking(PipBoyShellStyle.topTabLetterSpacing)
                                        .foregroundStyle(active ? scheme.primary.color : scheme.onSurfaceVariant.color)
                                        .accessibleLineLimit(1)
                                        .padding(.horizontal, PipBoyShellStyle.topTabHorizontalPadding)
                                        .padding(.vertical, PipBoyShellStyle.topTabVerticalPadding)
                                        .frame(minWidth: PipBoyShellStyle.topTabMinWidth, minHeight: PipBoyShellStyle.topTabMinHeight)
                                        .background(active ? scheme.background.color : .clear)
                                        .overlay {
                                            if active {
                                                PipBoyNotchBorder()
                                                    .stroke(scheme.primary.color, lineWidth: PipBoyShellStyle.dividerThickness)
                                            }
                                        }
                                }
                                .modifier(TabInteractiveBorderHostModifier(
                                    layout: layout, cornerRadius: 0,
                                    strokeColor: scheme.outline.color))
                                .buttonStyle(LinkpointFocusableButtonStyle(shape: Rectangle()))
                                .linkpointSelectableControl(
                                    label: tab.localizedLabel(in: locale),
                                    isSelected: active,
                                    identifier: tab.identifier
                                )
                            }
                        }
                    }
                    .background(alignment: .bottom) {
                        Divider()
                            .background(scheme.primary.color.opacity(PipBoyShellStyle.topTabBaselineAlpha))
                            .frame(height: PipBoyShellStyle.dividerThickness)
                    }
                    .accessibilityIdentifier(PipBoyShellStyle.topTabsIdentifier)
                } else {
                    Divider()
                        .background(scheme.primary.color.opacity(PipBoyShellStyle.wideDividerAlpha))
                        .frame(height: PipBoyShellStyle.dividerThickness)
                }
            }
            .background(scheme.surface.color)

            content()
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Bottom segmented telemetry bar: only
            // when the placement verdict leaves the
            // cells here (narrow, or a wide rail too
            // short to dock without scroll). Docked
            // or keyboard-hidden shows no bottom bar,
            // so telemetry never renders twice.
            if placement == .bottomBar {
                VStack(spacing: theme.spacing(.none)) {
                    Divider()
                        .background(scheme.primary.color.opacity(PipBoyShellStyle.telemetryDividerAlpha))
                        .frame(height: PipBoyShellStyle.telemetryDividerThickness)
                    AccessibleAdaptiveStack(
                        horizontalAlignment: .center,
                        verticalAlignment: .leading,
                        spacing: PipBoyShellStyle.telemetrySpacing
                    ) {
                        PipBoyTelemetryCellView(
                            label: "TAB",
                            value: context.selectedTab.localizedLabel(in: locale).uppercased()
                        )
                        PipBoyTelemetryCellView(label: "BAL", value: context.balance)
                        PipBoyTelemetryCellView(label: "STAT", value: telemetryStat)
                    }
                    .padding(.horizontal, PipBoyShellStyle.telemetryHorizontalPadding)
                    .padding(.vertical, PipBoyShellStyle.telemetryVerticalPadding)
                }
                .background(scheme.surface.color)
                .accessibilityIdentifier(SplitCockpitHeaderPolicy.pipBoyTelemetryIdentifier)
            }
        }
    }
}

/// One telemetry cell — Android `PipBoyTelemetryCell`
/// (DesignPackShells.kt:345): primaryContainer @ 0.28, 1 pt
/// border primary @ 0.45, corner 2, padding h8 / v5.
private struct PipBoyTelemetryCellView: View {
    @Environment(\.linkpointTheme) private var theme
    let label: String
    let value: String
    /// Android ef97aa45 stacked rail form: label over
    /// value, both leading/full-width, single line,
    /// so long rail values cannot overflow.
    var stacked: Bool = false

    var body: some View {
        let scheme = theme.scheme
        if stacked {
            VStack(alignment: .leading, spacing: theme.spacing(.none)) {
                Text(label)
                    .linkpointFont(
                        11, weight: .regular,
                        design: theme.layout.bodyDesign)
                    .foregroundStyle(
                        scheme.onSurfaceVariant.color)
                    .accessibleLineLimit(1)
                    .frame(
                        maxWidth: .infinity,
                        alignment: .leading)
                Text(value)
                    .linkpointFont(
                        11, weight: .bold,
                        design: theme.layout.bodyDesign)
                    .foregroundStyle(scheme.primary.color)
                    .accessibleLineLimit(1)
                    .frame(
                        maxWidth: .infinity,
                        alignment: .leading)
            }
            .frame(maxWidth: .infinity)
            .padding(
                .horizontal,
                PipBoyShellStyle.stackedCellHorizontalPadding)
            .padding(
                .vertical,
                PipBoyShellStyle.cellVerticalPadding(
                    stacked: true))
            .background(
                scheme.primaryContainer.color.opacity(
                    PipBoyShellStyle.cellBackgroundAlpha))
            .clipShape(RoundedRectangle(
                cornerRadius: PipBoyShellStyle.cellCornerRadius))
            .overlay {
                RoundedRectangle(
                    cornerRadius:
                        PipBoyShellStyle.cellCornerRadius)
                    .stroke(
                        scheme.primary.color.opacity(
                            PipBoyShellStyle.cellBorderAlpha),
                        lineWidth:
                            PipBoyShellStyle.cellBorderWidth)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(label), \(value)")
        } else {
        AccessibleAdaptiveStack(
            horizontalAlignment: .center,
            verticalAlignment: .leading,
            spacing: 4,
            verticalSpacing: 2
        ) {
            Text(label)
                .linkpointFont(11, weight: .regular, design: theme.layout.bodyDesign)
                .foregroundStyle(scheme.onSurfaceVariant.color)
                .accessibleLineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(value)
                .linkpointFont(11, weight: .bold, design: theme.layout.bodyDesign)
                .foregroundStyle(scheme.primary.color)
                .accessibleLineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, PipBoyShellStyle.cellHorizontalPadding)
        .padding(.vertical, PipBoyShellStyle.cellVerticalPadding)
        .background(scheme.primaryContainer.color.opacity(PipBoyShellStyle.cellBackgroundAlpha))
        .clipShape(RoundedRectangle(cornerRadius: PipBoyShellStyle.cellCornerRadius))
        .overlay {
            RoundedRectangle(cornerRadius: PipBoyShellStyle.cellCornerRadius)
                .stroke(
                    scheme.primary.color.opacity(PipBoyShellStyle.cellBorderAlpha),
                    lineWidth: PipBoyShellStyle.cellBorderWidth
                )
        }
        }
    }
}

// MARK: - §7. Stargate Command shell

/// Stargate Command shell — Android `StargateCommandShell`
/// (DesignPackShells.kt:379-~595). Wide = 96 pt left rail
/// ("SGC", tabs, divider); narrow = 7-chevron telemetry strip
/// across the top edge + bottom dock. No CRT overlay on this
/// shell (Android applies it only in the Pip-Boy shell).
struct StargateCommandShellView<Content: View>: View {
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.locale) private var locale

    let context: DesignPackShellContext
    @ViewBuilder let content: () -> Content

    private var activeChevronIndex: Int {
        // Android: selectedTab.ordinal coerced into 0...6.
        min(max(context.selectedTab.ordinal, 0), StargateShellStyle.chevronCount - 1)
    }

    var body: some View {
        let scheme = theme.scheme
        let layout = theme.layout
        HStack(spacing: theme.spacing(.none)) {
            if context.isWide {
                VStack(spacing: StargateShellStyle.tabSpacing) {
                    Text(StargateShellStyle.railHeaderText)
                        .linkpointHeading(.h2)
                        .linkpointFont(15, weight: .bold, design: layout.displayDesign)
                        .tracking(StargateShellStyle.headerLetterSpacing)
                        .foregroundStyle(scheme.primary.color)
                    Divider()
                        .background(scheme.primary.color.opacity(StargateShellStyle.railDividerAlpha))
                        .frame(height: 1)
                    ForEach(DesignPackTab.allCases, id: \.self) { tab in
                        let active = context.selectedTab == tab
                        Button {
                            context.onSelectTab(tab)
                        } label: {
                            VStack(spacing: theme.spacing(.micro)) {
                                Image(systemName: tab.systemImage)
                                    .linkpointFont(StargateShellStyle.tabIconSize)
                                Text(theme.header(tab.localizedLabel(in: locale)))
                                    .linkpointFont(11, weight: active ? .bold : .medium, design: layout.bodyDesign)
                                    .accessibleLineLimit(1)
                            }
                            .foregroundStyle(active ? scheme.primary.color : scheme.onSurfaceVariant.color)
                            .frame(maxWidth: .infinity, minHeight: StargateShellStyle.tabMinHeight)
                            .linkpointPadding(.vertical, .compact)
                            .linkpointPadding(.horizontal, .micro)
                            .background(active
                                ? scheme.primaryContainer.color.opacity(StargateShellStyle.activeBackgroundAlpha)
                                : scheme.surfaceContainer.color)
                            .clipShape(RoundedRectangle(cornerRadius: StargateShellStyle.tabCornerRadius))
                            .overlay {
                                RoundedRectangle(cornerRadius: StargateShellStyle.tabCornerRadius)
                                    .stroke(
                                        active ? scheme.primary.color : scheme.outlineVariant.color.opacity(StargateShellStyle.inactiveBorderAlpha),
                                        lineWidth: active ? StargateShellStyle.activeBorderWidth : StargateShellStyle.inactiveBorderWidth
                                    )
                            }
                        }
                        .modifier(TabInteractiveBorderHostModifier(
                            layout: layout, cornerRadius: StargateShellStyle.tabCornerRadius,
                            strokeColor: scheme.outline.color))
                        .buttonStyle(LinkpointFocusableButtonStyle(cornerRadius: StargateShellStyle.tabCornerRadius))
                        .linkpointSelectableControl(
                            label: tab.localizedLabel(in: locale),
                            isSelected: active,
                            identifier: tab.identifier
                        )
                    }
                    Spacer()
                }
                .frame(width: StargateShellStyle.railWidth)
                .padding(.vertical, StargateShellStyle.railVerticalPadding)
                .padding(.horizontal, StargateShellStyle.railHorizontalPadding)
                .background(scheme.surfaceContainerLow.color)
                .accessibilityIdentifier(StargateShellStyle.railIdentifier)
                Divider()
                    .background(scheme.primary.color.opacity(StargateShellStyle.verticalDividerAlpha))
                    .frame(width: StargateShellStyle.dividerThickness)
            }

            VStack(spacing: theme.spacing(.none)) {
                VStack(spacing: theme.spacing(.none)) {
                    // 7-chevron telemetry strip across the top edge.
                    StargateChevronStripView(activeChevron: activeChevronIndex)
                        .frame(height: StargateShellStyle.chevronStripHeight)
                        .linkpointPadding(.horizontal, .regular)
                        .linkpointPadding(.vertical, .micro)
                    AccessibleAdaptiveStack(
                        horizontalAlignment: .center,
                        verticalAlignment: .leading,
                        spacing: 8
                    ) {
                        VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
                            Text(context.title)
                                .linkpointHeading(.h1)
                                .linkpointFont(16, weight: .bold, design: layout.displayDesign)
                                .tracking(StargateShellStyle.titleLetterSpacing)
                                .foregroundStyle(scheme.primary.color)
                                .accessibleLineLimit(1)
                            if !context.subtitle.isEmpty {
                                Text(StargateShellStyle.chevronSubtitle(
                                    activeIndex: activeChevronIndex,
                                    subtitle: context.subtitle
                                ))
                                .linkpointFont(11, weight: .regular, design: layout.bodyDesign)
                                .foregroundStyle(scheme.onSurfaceVariant.color)
                                .accessibleLineLimit(1)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        DesignPackHeaderActions(context: context)
                    }
                    .padding(.leading, StargateShellStyle.topBarHorizontalPadding)
                    .padding(.trailing, StargateShellStyle.topBarTrailingPadding)
                    .padding(.top, StargateShellStyle.topBarTopPadding)
                    .padding(.bottom, StargateShellStyle.topBarBottomPadding)
                    Divider()
                        .background(scheme.primary.color.opacity(StargateShellStyle.railDividerAlpha))
                        .frame(height: StargateShellStyle.dividerThickness)
                }
                .background(scheme.surfaceContainerLow.color)

                content()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                // Bottom dock (narrow, keyboard hidden).
                if !context.isWide && !context.isKeyboardVisible {
                    VStack(spacing: theme.spacing(.none)) {
                        Divider()
                            .background(scheme.primary.color.opacity(StargateShellStyle.dockDividerAlpha))
                            .frame(height: StargateShellStyle.dockDividerThickness)
                        HStack(spacing: StargateShellStyle.dockTabSpacing) {
                            ForEach(DesignPackTab.compactTabs, id: \.self) { tab in
                                let active = context.selectedTab.compactSelection == tab
                                Button {
                                    context.onSelectTab(tab)
                                } label: {
                                    VStack(spacing: theme.spacing(.micro)) {
                                        Rectangle()
                                            .fill(active ? scheme.primary.color : scheme.outlineVariant.color.opacity(StargateShellStyle.dockInactiveBorderAlpha))
                                            .frame(
                                                width: active ? StargateShellStyle.dockIndicatorActiveWidth : StargateShellStyle.dockIndicatorInactiveWidth,
                                                height: StargateShellStyle.dockIndicatorHeight
                                            )
                                        Image(systemName: tab.systemImage)
                                            .linkpointFont(StargateShellStyle.dockIconSize)
                                        Text(theme.header(tab.localizedLabel(in: locale)))
                                            .linkpointFont(StargateShellStyle.dockLabelFontSize, weight: active ? .bold : .medium, design: layout.bodyDesign)
                                            .accessibleLineLimit(1)
                                    }
                                    .foregroundStyle(active ? scheme.primary.color : scheme.onSurfaceVariant.color)
                                    .frame(maxWidth: .infinity, minHeight: StargateShellStyle.dockTabMinHeight)
                                    .linkpointPadding(.vertical, .compact)
                                    .linkpointPadding(.horizontal, .micro)
                                    .background(active
                                        ? scheme.primaryContainer.color.opacity(StargateShellStyle.dockActiveBackgroundAlpha)
                                        : .clear)
                                    .clipShape(RoundedRectangle(cornerRadius: StargateShellStyle.dockTabCornerRadius))
                                    .overlay {
                                        RoundedRectangle(cornerRadius: StargateShellStyle.dockTabCornerRadius)
                                            .stroke(
                                                active ? scheme.primary.color : scheme.outlineVariant.color.opacity(StargateShellStyle.dockInactiveBorderAlpha),
                                                lineWidth: active ? StargateShellStyle.dockActiveBorderWidth : StargateShellStyle.dockInactiveBorderWidth
                                            )
                                    }
                                }
                                .modifier(TabInteractiveBorderHostModifier(
                                    layout: layout, cornerRadius: StargateShellStyle.dockTabCornerRadius,
                                    strokeColor: scheme.outline.color))
                                .buttonStyle(LinkpointFocusableButtonStyle(cornerRadius: StargateShellStyle.dockTabCornerRadius))
                                .linkpointSelectableControl(
                                    label: tab.localizedLabel(in: locale),
                                    isSelected: active,
                                    identifier: tab.identifier
                                )
                            }
                        }
                        .padding(.horizontal, StargateShellStyle.dockHorizontalPadding)
                        .padding(.vertical, StargateShellStyle.dockVerticalPadding)
                    }
                    .background(scheme.surfaceContainerLow.color)
                    .accessibilityIdentifier(StargateShellStyle.dockIdentifier)
                }
            }
        }
        .background(scheme.background.color)
        .accessibilityIdentifier(StargateShellStyle.rootIdentifier)
    }
}

/// The 7-chevron strip — Android `StargateChevronStrip`
/// (DesignPackShells.kt): 7 segments, 6 pt gaps, 4 pt tip (at
/// most 25% of the segment width); locked = primary, engaged =
/// secondary @ 0.7, idle = outlineVariant @ 0.45.
private struct StargateChevronStripView: View {
    @Environment(\.linkpointTheme) private var theme
    let activeChevron: Int

    var body: some View {
        let scheme = theme.scheme
        Canvas { context, size in
            let count = StargateShellStyle.chevronCount
            let gap = StargateShellStyle.chevronGap
            let segmentWidth = StargateShellStyle.segmentWidth(totalWidth: size.width)
            let tip = min(
                StargateShellStyle.chevronTip,
                segmentWidth * StargateShellStyle.chevronTipMaxFraction
            )
            for i in 0 ..< count {
                let left = CGFloat(i) * (segmentWidth + gap)
                let state = StargateShellStyle.chevronState(index: i, activeIndex: activeChevron)
                let color: Color = {
                    switch state {
                    case .locked: return scheme.primary.color
                    case .engaged: return scheme.secondary.color.opacity(StargateShellStyle.chevronEngagedAlpha)
                    case .idle: return scheme.outlineVariant.color.opacity(StargateShellStyle.chevronIdleAlpha)
                    }
                }()
                var path = Path()
                path.move(to: CGPoint(x: left + tip, y: 0))
                path.addLine(to: CGPoint(x: left + segmentWidth - tip, y: 0))
                path.addLine(to: CGPoint(x: left + segmentWidth, y: size.height))
                path.addLine(to: CGPoint(x: left, y: size.height))
                path.closeSubpath()
                context.fill(path, with: .color(color))
            }
        }
    }
}

extension DesignPackTab {
    /// Tab ordinal in canonical wide-rail order.
    var ordinal: Int {
        Self.allCases.firstIndex(of: self) ?? 0
    }
}

// MARK: - §8. Liquid Glass shell

/// Liquid Glass shell — Android `LiquidGlassShell`
/// (DesignPackShells.kt:~600-820). Wide = 84 pt floating frosted
/// capsule rail; narrow = floating capsule top canopy + bottom
/// navigation island. Specular rim = vertical gradient
/// onSurface @ 0.26 → primary @ 0.18. Android tonal/shadow
/// elevation (4 / 6) is rendered as a soft black shadow of the
/// same radius — the value is recorded in the style table.
struct LiquidGlassShellView<Content: View>: View {
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointReduceTransparency) private var reduceTransparency
    @Environment(\.locale) private var locale

    let context: DesignPackShellContext
    @ViewBuilder let content: () -> Content

    private var prefersOpaqueSurfaces: Bool {
        reduceTransparency || !theme.glassEffectsEnabled
    }

    private var rimGradient: LinearGradient {
        let scheme = theme.scheme
        return LinearGradient(
            colors: [
                scheme.onSurface.color.opacity(LiquidGlassShellStyle.rimTopAlpha),
                scheme.primary.color.opacity(LiquidGlassShellStyle.rimBottomAlpha),
            ],
            startPoint: .top, endPoint: .bottom
        )
    }

    private var rimStrokeStyle: AnyShapeStyle {
        prefersOpaqueSurfaces
            ? AnyShapeStyle(theme.scheme.outlineVariant.color)
            : AnyShapeStyle(rimGradient)
    }

    private var rimBorderWidth: CGFloat {
        prefersOpaqueSurfaces
            ? max(theme.effectiveCardBorderWidth, LiquidGlassShellStyle.railBorderWidth)
            : LiquidGlassShellStyle.railBorderWidth
    }

    var body: some View {
        let scheme = theme.scheme
        let layout = theme.layout
        HStack(spacing: theme.spacing(.none)) {
            if context.isWide {
                VStack(spacing: theme.spacing(.none)) {
                    VStack(spacing: LiquidGlassShellStyle.railTabSpacing) {
                        ForEach(DesignPackTab.allCases, id: \.self) { tab in
                            let active = context.selectedTab == tab
                            Button {
                                context.onSelectTab(tab)
                            } label: {
                                VStack(spacing: theme.spacing(.micro)) {
                                    Image(systemName: tab.systemImage)
                                        .linkpointFont(LiquidGlassShellStyle.pillIconSize)
                                    Text(tab.localizedLabel(in: locale))
                                        .linkpointFont(11, weight: active ? .semibold : .regular, design: layout.bodyDesign)
                                        .accessibleLineLimit(1)
                                }
                                .foregroundStyle(active ? scheme.onPrimaryContainer.color : scheme.onSurfaceVariant.color)
                                .frame(maxWidth: .infinity, minHeight: LiquidGlassShellStyle.pillMinHeight)
                                .padding(.vertical, LiquidGlassShellStyle.pillVerticalPadding)
                                .padding(.horizontal, LiquidGlassShellStyle.pillHorizontalPadding)
                                .background(active
                                    ? scheme.primaryContainer.color.opacity(
                                        theme.resolvedSurfaceAlpha(
                                            LiquidGlassShellStyle.pillActiveBackgroundAlpha,
                                            reduceTransparency: reduceTransparency
                                        )
                                    )
                                    : .clear)
                                .clipShape(RoundedRectangle(cornerRadius: LiquidGlassShellStyle.pillCornerRadius))
                            }
                            .modifier(TabInteractiveBorderHostModifier(
                                layout: layout, cornerRadius: LiquidGlassShellStyle.pillCornerRadius,
                                strokeColor: scheme.outline.color))
                            .buttonStyle(LinkpointFocusableButtonStyle(cornerRadius: LiquidGlassShellStyle.pillCornerRadius))
                            .linkpointSelectableControl(
                                label: tab.localizedLabel(in: locale),
                                isSelected: active,
                                identifier: tab.identifier
                            )
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.vertical, LiquidGlassShellStyle.railColumnVerticalPadding)
                    .padding(.horizontal, LiquidGlassShellStyle.railColumnHorizontalPadding)
                }
                .frame(width: LiquidGlassShellStyle.railWidth)
                .background(
                    scheme.surfaceContainerHigh.color.opacity(
                        theme.resolvedSurfaceAlpha(
                            LiquidGlassShellStyle.railSurfaceAlpha,
                            reduceTransparency: reduceTransparency
                        )
                    )
                )
                .clipShape(RoundedRectangle(cornerRadius: LiquidGlassShellStyle.railCornerRadius))
                .overlay {
                    RoundedRectangle(cornerRadius: LiquidGlassShellStyle.railCornerRadius)
                        .stroke(rimStrokeStyle, lineWidth: rimBorderWidth)
                }
                .shadow(color: .black.opacity(0.18), radius: LiquidGlassShellStyle.railElevation, x: 0, y: 3)
                .padding(.leading, LiquidGlassShellStyle.railPadding)
                .padding(.top, LiquidGlassShellStyle.railPadding)
                .padding(.bottom, LiquidGlassShellStyle.railPadding)
                .accessibilityIdentifier(LiquidGlassShellStyle.railIdentifier)
            }

            VStack(spacing: theme.spacing(.none)) {
                // Floating frosted capsule canopy.
                AccessibleAdaptiveStack(
                    horizontalAlignment: .center,
                    verticalAlignment: .leading,
                    spacing: 8
                ) {
                    VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
                        Text(context.title)
                            .linkpointHeading(.h1)
                            .linkpointFont(16, weight: .semibold, design: layout.displayDesign)
                            .foregroundStyle(scheme.onSurface.color)
                            .accessibleLineLimit(1)
                        if !context.subtitle.isEmpty {
                            Text(context.subtitle)
                                .linkpointFont(11, weight: .regular, design: layout.bodyDesign)
                                .foregroundStyle(scheme.onSurfaceVariant.color)
                                .accessibleLineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    DesignPackHeaderActions(context: context)
                }
                .padding(.leading, LiquidGlassShellStyle.canopyRowStartPadding)
                .padding(.trailing, LiquidGlassShellStyle.canopyRowEndPadding)
                .padding(.vertical, LiquidGlassShellStyle.canopyRowVerticalPadding)
                .background(
                    scheme.surfaceContainerHigh.color.opacity(
                        theme.resolvedSurfaceAlpha(
                            LiquidGlassShellStyle.canopySurfaceAlpha,
                            reduceTransparency: reduceTransparency
                        )
                    )
                )
                .clipShape(RoundedRectangle(cornerRadius: LiquidGlassShellStyle.canopyCornerRadius))
                .overlay {
                    RoundedRectangle(cornerRadius: LiquidGlassShellStyle.canopyCornerRadius)
                        .stroke(rimStrokeStyle, lineWidth: rimBorderWidth)
                }
                .shadow(color: .black.opacity(0.18), radius: LiquidGlassShellStyle.canopyElevation, x: 0, y: 3)
                .padding(.horizontal, LiquidGlassShellStyle.canopyHorizontalPadding)
                .padding(.vertical, LiquidGlassShellStyle.canopyVerticalPadding)

                content()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                // Bottom navigation island (narrow, keyboard hidden).
                if !context.isWide && !context.isKeyboardVisible {
                    HStack(spacing: LiquidGlassShellStyle.dockTabSpacing) {
                        ForEach(DesignPackTab.compactTabs, id: \.self) { tab in
                            let active = context.selectedTab.compactSelection == tab
                            Button {
                                context.onSelectTab(tab)
                            } label: {
                                VStack(spacing: theme.spacing(.micro)) {
                                    Image(systemName: tab.systemImage)
                                        .linkpointFont(LiquidGlassShellStyle.dockPillIconSize)
                                    Text(tab.localizedLabel(in: locale))
                                        .linkpointFont(LiquidGlassShellStyle.dockPillLabelFontSize, weight: active ? .semibold : .regular, design: layout.bodyDesign)
                                        .accessibleLineLimit(1)
                                }
                                .foregroundStyle(active ? scheme.onPrimaryContainer.color : scheme.onSurfaceVariant.color)
                                .frame(maxWidth: .infinity, minHeight: LiquidGlassShellStyle.dockPillMinHeight)
                                .linkpointPadding(.vertical, .compact)
                                .linkpointPadding(.horizontal, .micro)
                                .background(active
                                    ? scheme.primaryContainer.color.opacity(
                                        theme.resolvedSurfaceAlpha(
                                            LiquidGlassShellStyle.pillActiveBackgroundAlpha,
                                            reduceTransparency: reduceTransparency
                                        )
                                    )
                                    : .clear)
                                .clipShape(RoundedRectangle(cornerRadius: LiquidGlassShellStyle.dockPillCornerRadius))
                            }
                            .modifier(TabInteractiveBorderHostModifier(
                                layout: layout, cornerRadius: LiquidGlassShellStyle.dockPillCornerRadius,
                                strokeColor: scheme.outline.color))
                            .buttonStyle(LinkpointFocusableButtonStyle(cornerRadius: LiquidGlassShellStyle.dockPillCornerRadius))
                            .linkpointSelectableControl(
                                label: tab.localizedLabel(in: locale),
                                isSelected: active,
                                identifier: tab.identifier
                            )
                        }
                    }
                    .padding(.horizontal, LiquidGlassShellStyle.dockRowHorizontalPadding)
                    .padding(.vertical, LiquidGlassShellStyle.dockRowVerticalPadding)
                    .background(
                        scheme.surfaceContainerHigh.color.opacity(
                            theme.resolvedSurfaceAlpha(
                                LiquidGlassShellStyle.dockSurfaceAlpha,
                                reduceTransparency: reduceTransparency
                            )
                        )
                    )
                    .clipShape(RoundedRectangle(cornerRadius: LiquidGlassShellStyle.dockCornerRadius))
                    .overlay {
                        RoundedRectangle(cornerRadius: LiquidGlassShellStyle.dockCornerRadius)
                            .stroke(rimStrokeStyle, lineWidth: rimBorderWidth)
                    }
                    .shadow(color: .black.opacity(0.18), radius: LiquidGlassShellStyle.dockElevation, x: 0, y: 3)
                    .padding(.horizontal, LiquidGlassShellStyle.dockHorizontalPadding)
                    .padding(.vertical, LiquidGlassShellStyle.dockVerticalPadding)
                    .accessibilityIdentifier(LiquidGlassShellStyle.dockIdentifier)
                }
            }
        }
        .background(scheme.background.color)
        .accessibilityIdentifier(LiquidGlassShellStyle.rootIdentifier)
    }
}

// MARK: - §9. Material 3 Expressive shell

/// Material 3 Expressive shell — Android `M3ExpressiveShell`
/// (DesignPackShells.kt:~830-991). NavigationRail / NavigationBar
/// are rebuilt as plain SwiftUI columns / rows with the same
/// geometry: rail in surfaceContainer, items with a pill indicator
/// (primaryContainer, onPrimaryContainer icon, primary label when
/// active); dock in surfaceContainerHigh with elevation 4; content
/// on a background surface with 24 pt top corners. Title is
/// titleLarge bold; subtitle labelSmall primary semibold.
/// Mirror cycle 1077: tab interactive-border
/// host. Press is sampled with a zero-distance
/// drag (ThemedTopBarIconButton precedent) for
/// touch; hover covers iPad pointer/trackpad.
/// The stroke is an inset overlay, so showing
/// or hiding it never shifts layout, and it
/// never intercepts touches. Whether it may
/// stroke at all is TabInteractiveBorderPolicy
/// (s1969/s1970): fill-only packs (metro /
/// rule_rail / press / win95 / winamp in the
/// default shell) stay borderless here too.
/// Single-window iOS chrome; no macOS copy.
/// UNVERIFIED-ON-APPLE.
struct TabInteractiveBorderHostModifier: ViewModifier {
    let layout: LayoutPack
    let cornerRadius: CGFloat
    let strokeColor: Color

    @State private var isPressed = false
    @State private var isHovered = false

    func body(content: Content) -> some View {
        content
            .overlay {
                if TabInteractiveBorderPolicy
                    .hostShouldStroke(
                        surface: .tab,
                        layout: layout,
                        isPressed: isPressed,
                        isHovered: isHovered) {
                    RoundedRectangle(
                        cornerRadius: cornerRadius)
                        .strokeBorder(
                            strokeColor.opacity(0.65),
                            lineWidth: 1)
                        .allowsHitTesting(false)
                }
            }
            .onHover { isHovered = $0 }
            .simultaneousGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in isPressed = true }
                    .onEnded { _ in isPressed = false }
            )
    }
}

struct M3ExpressiveShellView<Content: View>: View {
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.locale) private var locale

    let context: DesignPackShellContext
    @ViewBuilder let content: () -> Content

    private func railItem(
        _ tab: DesignPackTab,
        isCompressed: Bool
    ) -> some View {
        let scheme = theme.scheme
        let layout = theme.layout
        let active = context.selectedTab == tab
        return Button {
            context.onSelectTab(tab)
        } label: {
            VStack(spacing: CompressedRailItemLayoutPolicy
                .verticalSpacingPt(
                    isCompressed: isCompressed,
                    microSpacingPt: 4)) {
                Image(systemName: tab.systemImage)
                    .linkpointFont(CompressedRailItemLayoutPolicy
                        .iconSizePt(isCompressed: isCompressed))
                    .foregroundStyle(active ? scheme.onPrimaryContainer.color : scheme.onSurfaceVariant.color)
                    .frame(maxWidth: .infinity)
                    .linkpointPadding(.vertical, .compact)
                    .background(active ? scheme.primaryContainer.color : .clear)
                    .clipShape(Capsule())
                Text(tab.localizedLabel(in: locale))
                    .linkpointFont(12, weight: active ? .bold : .medium, design: layout.bodyDesign)
                    .foregroundStyle(active ? scheme.primary.color : scheme.onSurfaceVariant.color)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .accessibleLineLimit(CompressedRailItemLayoutPolicy
                        .labelMaxLines(isCompressed: isCompressed))
            }
            .linkpointPadding(.vertical, .compact)
            .padding(.horizontal, isCompressed
                ? CompressedRailItemLayoutPolicy
                    .horizontalPaddingPt(
                        isCompressed: true, microSpacingPt: 4)
                : 8)
        }
        .modifier(TabInteractiveBorderHostModifier(
            layout: layout, cornerRadius: 12,
            strokeColor: scheme.outline.color))
        .buttonStyle(LinkpointFocusableButtonStyle(cornerRadius: 12))
        .linkpointSelectableControl(
            label: tab.localizedLabel(in: locale),
            isSelected: active,
            identifier: tab.identifier
        )
    }

    private func dockItem(_ tab: DesignPackTab) -> some View {
        let scheme = theme.scheme
        let layout = theme.layout
        let active = context.selectedTab.compactSelection == tab
        return Button {
            context.onSelectTab(tab)
        } label: {
            VStack(spacing: theme.spacing(.micro)) {
                Image(systemName: tab.systemImage)
                    .linkpointFont(20)
                    .foregroundStyle(active ? scheme.onPrimaryContainer.color : scheme.onSurfaceVariant.color)
                    .frame(maxWidth: .infinity)
                    .linkpointPadding(.vertical, .compact)
                    .background(active ? scheme.primaryContainer.color : .clear)
                    .clipShape(Capsule())
                Text(tab.localizedLabel(in: locale))
                    .linkpointFont(11, weight: active ? .bold : .medium, design: layout.bodyDesign)
                    .foregroundStyle(active ? scheme.primary.color : scheme.onSurfaceVariant.color)
                    .accessibleLineLimit(1)
            }
            .linkpointPadding(.vertical, .compact)
            .linkpointPadding(.horizontal, .micro)
        }
        .modifier(TabInteractiveBorderHostModifier(
            layout: layout, cornerRadius: 12,
            strokeColor: scheme.outline.color))
        .buttonStyle(LinkpointFocusableButtonStyle(cornerRadius: 12))
        .linkpointSelectableControl(
            label: tab.localizedLabel(in: locale),
            isSelected: active,
            identifier: tab.identifier
        )
    }

    var body: some View {
        let scheme = theme.scheme
        let layout = theme.layout
        HStack(spacing: theme.spacing(.none)) {
            if context.isWide {
                GeometryReader { proxy in
                    let compressed = CompressedRailItemLayoutPolicy
                        .isCompressed(
                            availableHeight: proxy.size.height,
                            itemCount: DesignPackTab.allCases.count,
                            itemMinHeight: 64,
                            topSpacing: M3ShellStyle.railTopSpacing,
                            itemSpacing: 4)
                    VStack(spacing: theme.spacing(.micro)) {
                        Spacer()
                            .frame(height: M3ShellStyle.railTopSpacing)
                        ForEach(DesignPackTab.allCases, id: \.self) {
                            railItem($0, isCompressed: compressed)
                        }
                        Spacer()
                    }
                    .frame(width: 80, height: proxy.size.height)
                }
                .frame(width: 80)
                .background(scheme.surfaceContainer.color)
                .accessibilityIdentifier(M3ShellStyle.railIdentifier)
            }

            VStack(spacing: theme.spacing(.none)) {
                // Top app bar.
                AccessibleAdaptiveStack(
                    horizontalAlignment: .center,
                    verticalAlignment: .leading,
                    spacing: 8
                ) {
                    VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
                        Text(context.title)
                            .linkpointHeading(.h1)
                            .linkpointFont(22, weight: .bold, design: layout.displayDesign)
                            .foregroundStyle(scheme.onSurface.color)
                            .accessibleLineLimit(1)
                        if !context.subtitle.isEmpty {
                            Text(context.subtitle)
                                .linkpointFont(11, weight: .semibold, design: layout.bodyDesign)
                                .foregroundStyle(scheme.primary.color)
                                .accessibleLineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    DesignPackHeaderActions(context: context)
                }
                .linkpointPadding(.horizontal, .relaxed)
                .linkpointPadding(.vertical, .cozy)
                .background(scheme.surfaceContainerLow.color)

                // Content on a background surface with 24 pt top corners.
                content()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(scheme.background.color)
                    .clipShape(
                        UnevenRoundedRectangle(
                            topLeadingRadius: M3ShellStyle.contentTopCornerRadius,
                            topTrailingRadius: M3ShellStyle.contentTopCornerRadius
                        )
                    )

                // Bottom navigation bar (narrow, keyboard hidden).
                if !context.isWide && !context.isKeyboardVisible {
                    HStack(spacing: theme.spacing(.none)) {
                        ForEach(DesignPackTab.compactTabs, id: \.self) { dockItem($0) }
                    }
                    .linkpointPadding(.horizontal, .cozy)
                    .linkpointPadding(.vertical, .micro)
                    .background(scheme.surfaceContainerHigh.color)
                    .shadow(color: .black.opacity(0.18), radius: M3ShellStyle.dockElevation, x: 0, y: -2)
                    .accessibilityIdentifier(M3ShellStyle.dockIdentifier)
                }
            }
        }
        .background(scheme.surfaceContainerLow.color)
        .accessibilityIdentifier(M3ShellStyle.rootIdentifier)
    }
}

// MARK: - §9b. Default fallback tab/rail shell

/// Geometry and accessibility identifiers for the default iOS
/// fallback shell used by all 13 non-design-pack `NavChrome`
/// values (including the default `polished` / `.bottomDock` pack).
enum DefaultTabShellStyle {
    static let railWidth: CGFloat = 80
    static let railTopSpacing: CGFloat = 8
    static let tabMinHeight: CGFloat = 48
    static let tabIconSize: CGFloat = 20
    static let tabLabelFontSize: CGFloat = 11
    static let rootIdentifier = "shell_default_root"
    static let railIdentifier = "shell_default_rail"
    static let dockIdentifier = "shell_default_dock"
}

/// Default iOS tab/rail shell for layout packs whose `NavChrome`
/// does not have a dedicated design-pack shell (`polished`,
/// `terminal`, `lcars`, `metro`, `ruleRail`, `press`, `orbital`,
/// `compact`, `winamp`, `win95`, `frutigerAero`, `pspXmb`,
/// `macAqua`). Renders the top header (`DesignPackHeaderActions`),
/// the active content slot, and either a bottom tab bar
/// (`width < 680` pt) or a leading navigation rail (`width >= 680`
/// pt), respecting iOS safe areas and 44 pt+ touch targets.
struct DefaultTabShellView<Content: View>: View {
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.locale) private var locale

    let context: DesignPackShellContext
    @ViewBuilder let content: () -> Content

    private func railItem(
        _ tab: DesignPackTab,
        isCompressed: Bool
    ) -> some View {
        let scheme = theme.scheme
        let layout = theme.layout
        let active = context.selectedTab == tab
        return Button {
            context.onSelectTab(tab)
        } label: {
            VStack(spacing: CompressedRailItemLayoutPolicy
                .verticalSpacingPt(
                    isCompressed: isCompressed,
                    microSpacingPt: 4)) {
                Image(systemName: tab.systemImage)
                    .linkpointFont(CompressedRailItemLayoutPolicy
                        .iconSizePt(isCompressed: isCompressed))
                    .foregroundStyle(active ? scheme.onPrimaryContainer.color : scheme.onSurfaceVariant.color)
                    .frame(maxWidth: .infinity)
                    .linkpointPadding(.vertical, .compact)
                    .background(active ? scheme.primaryContainer.color : .clear)
                    .clipShape(Capsule())
                Text(tab.localizedLabel(in: locale))
                    .linkpointFont(
                        DefaultTabShellStyle.tabLabelFontSize,
                        weight: active ? .semibold : .regular,
                        design: layout.bodyDesign
                    )
                    .foregroundStyle(active ? scheme.primary.color : scheme.onSurfaceVariant.color)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .accessibleLineLimit(CompressedRailItemLayoutPolicy
                        .labelMaxLines(isCompressed: isCompressed))
            }
            .frame(maxWidth: .infinity, minHeight: DefaultTabShellStyle.tabMinHeight)
            .padding(.horizontal, isCompressed
                ? CompressedRailItemLayoutPolicy
                    .horizontalPaddingPt(
                        isCompressed: true, microSpacingPt: 4)
                : 6)
            .linkpointPadding(.vertical, .micro)
            .contentShape(Rectangle())
        }
        .modifier(TabInteractiveBorderHostModifier(
            layout: layout, cornerRadius: 10,
            strokeColor: scheme.outline.color))
        .buttonStyle(LinkpointFocusableButtonStyle(cornerRadius: 10))
        .linkpointSelectableControl(
            label: tab.localizedLabel(in: locale),
            isSelected: active,
            identifier: tab.identifier
        )
    }

    private func dockItem(_ tab: DesignPackTab) -> some View {
        let scheme = theme.scheme
        let layout = theme.layout
        let active = context.selectedTab.compactSelection == tab
        return Button {
            context.onSelectTab(tab)
        } label: {
            VStack(spacing: theme.spacing(.micro)) {
                Image(systemName: tab.systemImage)
                    .linkpointFont(DefaultTabShellStyle.tabIconSize)
                    .foregroundStyle(active ? scheme.onPrimaryContainer.color : scheme.onSurfaceVariant.color)
                    .frame(maxWidth: .infinity)
                    .linkpointPadding(.vertical, .micro)
                    .background(active ? scheme.primaryContainer.color : .clear)
                    .clipShape(Capsule())
                Text(tab.localizedLabel(in: locale))
                    .linkpointFont(
                        DefaultTabShellStyle.tabLabelFontSize,
                        weight: active ? .semibold : .regular,
                        design: layout.bodyDesign
                    )
                    .foregroundStyle(active ? scheme.primary.color : scheme.onSurfaceVariant.color)
                    .accessibleLineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: DefaultTabShellStyle.tabMinHeight)
            .linkpointPadding(.horizontal, .micro)
            .linkpointPadding(.vertical, .micro)
            .contentShape(Rectangle())
        }
        .modifier(TabInteractiveBorderHostModifier(
            layout: layout, cornerRadius: 10,
            strokeColor: scheme.outline.color))
        .buttonStyle(LinkpointFocusableButtonStyle(cornerRadius: 10))
        .linkpointSelectableControl(
            label: tab.localizedLabel(in: locale),
            isSelected: active,
            identifier: tab.identifier
        )
    }

    var body: some View {
        let scheme = theme.scheme
        let layout = theme.layout
        HStack(spacing: theme.spacing(.none)) {
            if context.isWide {
                GeometryReader { proxy in
                    let compressed = CompressedRailItemLayoutPolicy
                        .isCompressed(
                            availableHeight: proxy.size.height,
                            itemCount: DesignPackTab.allCases.count,
                            itemMinHeight: DefaultTabShellStyle
                                .tabMinHeight + 8,
                            topSpacing: DefaultTabShellStyle
                                .railTopSpacing,
                            itemSpacing: 4)
                    VStack(spacing: theme.spacing(.micro)) {
                        Spacer()
                            .frame(height: DefaultTabShellStyle.railTopSpacing)
                        ForEach(DesignPackTab.allCases, id: \.self) {
                            railItem($0, isCompressed: compressed)
                        }
                        Spacer()
                    }
                    .frame(
                        width: DefaultTabShellStyle.railWidth,
                        height: proxy.size.height)
                }
                .frame(width: DefaultTabShellStyle.railWidth)
                .background(scheme.surfaceContainer.color)
                .overlay(alignment: .trailing) {
                    Rectangle()
                        .fill(scheme.outlineVariant.color.opacity(0.45))
                        .frame(width: 1)
                }
                .accessibilityIdentifier(DefaultTabShellStyle.railIdentifier)
            }

            VStack(spacing: theme.spacing(.none)) {
                let isWin95 = layout.navChrome == .win95Classic
                let menuBarPlan = SplitCockpitHeaderPolicy.win95MenuBarTextPlan
                AccessibleAdaptiveStack(
                    horizontalAlignment: .center,
                    verticalAlignment: .leading,
                    spacing: 8
                ) {
                    VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
                        Text(theme.header(context.title))
                            .linkpointHeading(.h1)
                            .linkpointFont(.title3, weight: layout.headlineWeight)
                            .foregroundStyle(scheme.onSurface.color)
                            .accessibleLineLimit(isWin95 ? menuBarPlan.maxLines : 1)
                            .truncationMode(isWin95 ? (menuBarPlan.truncatesTail ? .tail : .middle) : .tail)
                        if !context.subtitle.isEmpty {
                            Text(context.subtitle)
                                .linkpointFont(.caption, weight: .medium)
                                .foregroundStyle(scheme.onSurfaceVariant.color)
                                .accessibleLineLimit(isWin95 ? menuBarPlan.maxLines : 1)
                                .truncationMode(isWin95 ? (menuBarPlan.truncatesTail ? .tail : .middle) : .tail)
                        }
                    }
                    .frame(
                        minWidth: isWin95 ? CGFloat(menuBarPlan.minWidth) : nil,
                        maxWidth: .infinity,
                        alignment: .leading
                    )
                    .layoutPriority(isWin95 && menuBarPlan.yieldsToHeaderActions ? 0 : 1)
                    DesignPackHeaderActions(context: context)
                        .fixedSize(horizontal: true, vertical: false)
                        .layoutPriority(1)
                }
                .linkpointPadding(.horizontal, .relaxed)
                .linkpointPadding(.vertical, .compact)
                .background(scheme.surfaceContainerLow.color)
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(scheme.outlineVariant.color.opacity(0.45))
                        .frame(height: 1)
                }

                content()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(scheme.background.color)

                if !context.isWide && !context.isKeyboardVisible {
                    HStack(spacing: theme.spacing(.none)) {
                        ForEach(DesignPackTab.compactTabs, id: \.self) { dockItem($0) }
                    }
                    .linkpointPadding(.horizontal, .compact)
                    .linkpointPadding(.vertical, .micro)
                    .background(scheme.surfaceContainerHigh.color)
                    .overlay(alignment: .top) {
                        Rectangle()
                            .fill(scheme.outlineVariant.color.opacity(0.45))
                            .frame(height: 1)
                    }
                    .accessibilityIdentifier(DefaultTabShellStyle.dockIdentifier)
                }
            }
        }
        .background(scheme.surfaceContainerLow.color)
        .accessibilityIdentifier(DefaultTabShellStyle.rootIdentifier)
    }
}

// MARK: - §9c. Adaptive fallback shell

/// Pure, testable geometry and mode constants for
/// `AdaptiveFallbackShellView` — frames the 13 `NavChrome` styles
/// whose bespoke shells have not been ported to iOS yet so no
/// layout pack ever renders an unframed bare screen.
enum AdaptiveFallbackShellStyle {
    enum NavigationChromeMode: Equatable {
        case bottomDock
        case sideRail
    }

    static let rootIdentifier = "shell_adaptive_fallback_root"
    static let headerIdentifier = "shell_adaptive_fallback_header"
    static let railIdentifier = "shell_adaptive_fallback_rail"
    static let dockIdentifier = "shell_adaptive_fallback_dock"

    static let railWidth: CGFloat = 84
    /// Minimum touch target height/width across dock, rail, and header controls.
    static let tabMinTouchTarget: CGFloat = 44
    static let tabIconSize: CGFloat = 19
    static let tabLabelFontSize: CGFloat = 11
    static let headerTitleFontSize: CGFloat = 18
    static let headerSubtitleFontSize: CGFloat = 12

    static func navigationMode(isWide: Bool) -> NavigationChromeMode {
        isWide ? .sideRail : .bottomDock
    }

    static func showsBottomDock(isWide: Bool, isKeyboardVisible: Bool) -> Bool {
        !isWide && !isKeyboardVisible
    }

    static func usesFallbackShell(for chrome: NavChrome) -> Bool {
        DesignPackShellDispatch.shellKind(for: chrome) == nil
    }
}

/// Universal themed navigation shell for all `NavChrome` values
/// where `DesignPackShellDispatch.shellKind(for:)` returns `nil`.
/// Renders `DesignPackHeaderActions` in a top bar, a bottom dock
/// below 680 pt, and a side rail at or above 680 pt using
/// `theme.layout` and `theme.scheme` tokens with 44 pt minimum
/// touch targets and full safe-area compliance.
struct AdaptiveFallbackShellView<Content: View>: View {
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.locale) private var locale

    let context: DesignPackShellContext
    @ViewBuilder let content: () -> Content

    private func tabButton(_ tab: DesignPackTab, isRail: Bool) -> some View {
        let scheme = theme.scheme
        let layout = theme.layout
        let active = isRail ? (context.selectedTab == tab) : (context.selectedTab.compactSelection == tab)
        let cornerRadius = max(layout.cornerSmall, 6)
        return Button {
            context.onSelectTab(tab)
        } label: {
            VStack(spacing: theme.spacing(.micro)) {
                Image(systemName: tab.systemImage)
                    .linkpointFont(AdaptiveFallbackShellStyle.tabIconSize)
                Text(theme.header(tab.localizedLabel(in: locale)))
                    .linkpointFont(
                        AdaptiveFallbackShellStyle.tabLabelFontSize,
                        weight: active ? .semibold : .medium,
                        design: layout.bodyDesign
                    )
                    .accessibleLineLimit(1)
            }
            .foregroundStyle(active ? scheme.onPrimaryContainer.color : scheme.onSurfaceVariant.color)
            .frame(
                maxWidth: .infinity,
                minHeight: AdaptiveFallbackShellStyle.tabMinTouchTarget
            )
            .padding(.vertical, isRail ? 6 : 4)
            .padding(.horizontal, isRail ? 6 : 2)
            .background(active ? scheme.primaryContainer.color : .clear)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius)
                    .stroke(
                        active ? scheme.primary.color.opacity(0.45) : .clear,
                        // Active tab floored (HC 2 pt); inactive
                        // .clear stroke exempt, geometry reserved.
                        lineWidth: theme.borderStrokeWidth(
                            requested: layout.borderWidth,
                            isTransparent: !active)
                    )
            }
            .contentShape(Rectangle())
        }
        .modifier(TabInteractiveBorderHostModifier(
            layout: layout, cornerRadius: cornerRadius,
            strokeColor: scheme.outline.color))
        .buttonStyle(LinkpointFocusableButtonStyle(cornerRadius: cornerRadius))
        .linkpointSelectableControl(
            label: tab.localizedLabel(in: locale),
            isSelected: active,
            identifier: tab.identifier
        )
    }

    var body: some View {
        let scheme = theme.scheme
        let layout = theme.layout
        let strokeWidth = max(layout.borderWidth, 0.5)
        HStack(spacing: theme.spacing(.none)) {
            if AdaptiveFallbackShellStyle.navigationMode(isWide: context.isWide) == .sideRail {
                VStack(spacing: theme.spacing(.compact)) {
                    ForEach(DesignPackTab.allCases, id: \.self) { tab in
                        tabButton(tab, isRail: true)
                    }
                    Spacer(minLength: 0)
                }
                .linkpointPadding(.horizontal, .compact)
                .linkpointPadding(.vertical, .cozy)
                .frame(width: AdaptiveFallbackShellStyle.railWidth)
                .background(scheme.surfaceContainer.color)
                .overlay(alignment: .trailing) {
                    Rectangle()
                        .fill(scheme.outlineVariant.color.opacity(0.6))
                        .frame(width: strokeWidth)
                }
                .accessibilityIdentifier(AdaptiveFallbackShellStyle.railIdentifier)
            }

            VStack(spacing: theme.spacing(.none)) {
                // Top header bar.
                let isWin95 = layout.navChrome == .win95Classic
                let menuBarPlan = SplitCockpitHeaderPolicy.win95MenuBarTextPlan
                AccessibleAdaptiveStack(
                    horizontalAlignment: .center,
                    verticalAlignment: .leading,
                    spacing: 8
                ) {
                    VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
                        Text(theme.header(context.title))
                            .linkpointHeading(.h1)
                            .linkpointFont(
                                AdaptiveFallbackShellStyle.headerTitleFontSize,
                                weight: layout.headlineWeight,
                                design: layout.displayDesign
                            )
                            .tracking(layout.headerLetterSpacing)
                            .foregroundStyle(scheme.onSurface.color)
                            .accessibleLineLimit(isWin95 ? menuBarPlan.maxLines : 1)
                            .truncationMode(isWin95 ? (menuBarPlan.truncatesTail ? .tail : .middle) : .tail)
                        if !context.subtitle.isEmpty {
                            Text(context.subtitle)
                                .linkpointFont(
                                    AdaptiveFallbackShellStyle.headerSubtitleFontSize,
                                    weight: .regular,
                                    design: layout.bodyDesign
                                )
                                .foregroundStyle(scheme.onSurfaceVariant.color)
                                .accessibleLineLimit(isWin95 ? menuBarPlan.maxLines : 1)
                                .truncationMode(isWin95 ? (menuBarPlan.truncatesTail ? .tail : .middle) : .tail)
                        }
                    }
                    .frame(
                        minWidth: isWin95 ? CGFloat(menuBarPlan.minWidth) : nil,
                        maxWidth: .infinity,
                        alignment: .leading
                    )
                    .layoutPriority(isWin95 && menuBarPlan.yieldsToHeaderActions ? 0 : 1)
                    DesignPackHeaderActions(context: context)
                        .fixedSize(horizontal: true, vertical: false)
                        .layoutPriority(1)
                }
                .padding(.horizontal, layout.spacingUnit)
                .linkpointPadding(.vertical, .compact)
                .background(scheme.surfaceContainerLow.color)
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(scheme.outlineVariant.color.opacity(0.6))
                        .frame(height: strokeWidth)
                }
                .accessibilityIdentifier(AdaptiveFallbackShellStyle.headerIdentifier)

                // Active tab content.
                content()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(scheme.background.color)

                // Bottom navigation dock (narrow screens when keyboard is hidden).
                if AdaptiveFallbackShellStyle.showsBottomDock(
                    isWide: context.isWide,
                    isKeyboardVisible: context.isKeyboardVisible
                ) {
                    HStack(spacing: theme.spacing(.micro)) {
                        ForEach(DesignPackTab.compactTabs, id: \.self) { tab in
                            tabButton(tab, isRail: false)
                        }
                    }
                    .linkpointPadding(.horizontal, .cozy)
                    .linkpointPadding(.vertical, .compact)
                    .background(scheme.surfaceContainerHigh.color)
                    .overlay(alignment: .top) {
                        Rectangle()
                            .fill(scheme.outlineVariant.color.opacity(0.6))
                            .frame(height: strokeWidth)
                    }
                    .accessibilityIdentifier(AdaptiveFallbackShellStyle.dockIdentifier)
                }
            }
        }
        .background(scheme.background.color)
        .accessibilityIdentifier(AdaptiveFallbackShellStyle.rootIdentifier)
    }
}

// MARK: - §10. Root dispatch

/// Which dedicated shell a navigation chrome routes to — covers all
/// 21 canonical v4 `NavChrome` cases with bespoke Apple shells.
enum DesignPackShellKind: String, CaseIterable {
    case bottomDock
    case bottomTerminal
    case lcarsSplitFrame
    case topPivot
    case leftRail
    case bottomEditorial
    case orbitalHud
    case compactDock
    case pipBoy
    case stargateCommand
    case liquidGlass
    case winampClassic
    case win95Classic
    case frutigerAero
    case pspXmb
    case macAqua
    case m3Expressive
    case swissGrid
    case brutalist
    case skeuomorph
    case cyberpunk
}

enum DesignPackShellDispatch {
    /// Wide layout threshold — Android `isWide = maxWidth >= 680.dp`
    /// (Root.kt:302). The host measures its own width against this.
    static let wideWidthThreshold: CGFloat = 680

    static func shellKind(for chrome: NavChrome) -> DesignPackShellKind? {
        switch chrome {
        case .bottomDock: return .bottomDock
        case .bottomTerminal: return .bottomTerminal
        case .lcarsSplitFrame: return .lcarsSplitFrame
        case .topPivot: return .topPivot
        case .leftRail: return .leftRail
        case .bottomEditorial: return .bottomEditorial
        case .orbitalHud: return .orbitalHud
        case .compactDock: return .compactDock
        case .pipBoy: return .pipBoy
        case .stargateCommand: return .stargateCommand
        case .liquidGlass: return .liquidGlass
        case .winampClassic: return .winampClassic
        case .win95Classic: return .win95Classic
        case .frutigerAero: return .frutigerAero
        case .pspXmb: return .pspXmb
        case .macAqua: return .macAqua
        case .m3Expressive: return .m3Expressive
        case .swissGrid: return .swissGrid
        case .brutalist: return .brutalist
        case .skeuomorph: return .skeuomorph
        case .cyberpunk: return .cyberpunk
        }
    }
}

/// The Root-dispatch equivalent in iOS parameters: renders the
/// dedicated shell for every canonical v4 layout pack around the
/// host's content.
struct DesignPackShellHost<Content: View>: View {
    let layout: LayoutPack
    let context: DesignPackShellContext
    @ViewBuilder let content: () -> Content

    var body: some View {
        switch DesignPackShellDispatch.shellKind(for: layout.navChrome) {
        case .bottomDock:
            PolishedDockShellView(context: context, content: content)
        case .bottomTerminal:
            TerminalCommandShellView(context: context, content: content)
        case .lcarsSplitFrame:
            LcarsSplitFrameShellView(context: context, content: content)
        case .topPivot:
            MetroTopPivotShellView(context: context, content: content)
        case .leftRail:
            ArtDecoLeftRailShellView(context: context, content: content)
        case .bottomEditorial:
            PressEditorialShellView(context: context, content: content)
        case .orbitalHud:
            OrbitalHudShellView(context: context, content: content)
        case .compactDock:
            CompactDockShellView(context: context, content: content)
        case .pipBoy:
            PipBoyConsoleShellView(context: context, content: content)
        case .stargateCommand:
            StargateCommandShellView(context: context, content: content)
        case .liquidGlass:
            LiquidGlassShellView(context: context, content: content)
        case .winampClassic:
            WinampClassicShellView(context: context, content: content)
        case .win95Classic:
            Win95ClassicShellView(context: context, content: content)
        case .frutigerAero:
            FrutigerAeroShellView(context: context, content: content)
        case .pspXmb:
            PspXmbShellView(context: context, content: content)
        case .macAqua:
            MacAquaShellView(context: context, content: content)
        case .m3Expressive:
            M3ExpressiveShellView(context: context, content: content)
        case .swissGrid:
            SwissGridShellView(context: context, content: content)
        case .brutalist:
            BrutalistShellView(context: context, content: content)
        case .skeuomorph:
            SkeuomorphShellView(context: context, content: content)
        case .cyberpunk:
            CyberpunkShellView(context: context, content: content)
        case nil:
            DefaultTabShellView(context: context, content: content)
        }
    }
}

// MARK: - §11. Dedicated canonical layout pack shells

/// Structural chrome specification for the 17 canonical v4 pack shells
/// outside the 4 R5 shells (`PipBoy`, `Stargate`, `LiquidGlass`, `M3Expressive`).
struct CanonicalPackShellChromeSpec: Equatable {
    enum NavigationPlacement: Equatable {
        case bottomBar
        case topPivotBar
        case floatingCapsuleDock
        case lcarsElbowFrame
        case beveledTaskbar
        case editorialIndexStrip
        case commandBar
        case persistentRailPreferred
    }

    enum IndicatorStyle: Equatable {
        case pill
        case underline
        case asymmetricLcars
        case beveledBox
        case hardBorderBox
        case glowCapsule
        case softRounded
    }

    enum HeaderDecoration: Equatable {
        case standard
        case lcarsSweep
        case win95Titlebar
        case winampLed
        case macAquaTrafficLights
        case editorialMasthead
        case terminalRule
        case brutalistRule
        case cyberpunkHud
        case aeroGloss
        case orbitalCanopy
        case xmbMinimal
    }

    var rootIdentifier: String
    var headerIdentifier: String
    var railIdentifier: String
    var dockIdentifier: String
    var navigationPlacement: NavigationPlacement
    var indicatorStyle: IndicatorStyle
    var headerDecoration: HeaderDecoration
    var railWidth: CGFloat
    var borderWidth: CGFloat
    var headerPrefix: String?
    var useVoidBackdrop: Bool
}

/// Shared HIG-compliant frame that renders each canonical pack's distinct
/// navigation chrome, indicator geometry, header decoration, 44pt+ touch
/// targets, safe-area insets, and WCAG contrast tokens.
private struct CanonicalPackShellFrame<Content: View>: View {
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.locale) private var locale

    let spec: CanonicalPackShellChromeSpec
    let context: DesignPackShellContext
    @ViewBuilder let content: () -> Content

    private var indicatorCornerRadius: CGFloat {
        let navR = theme.layout.navIndicatorRadius
        return min(max(navR.topStart, navR.topEnd), 24)
    }

    private func tabForeground(active: Bool) -> Color {
        let scheme = theme.scheme
        switch spec.indicatorStyle {
        case .underline:
            return active ? scheme.primary.color : scheme.onSurfaceVariant.color
        case .asymmetricLcars:
            return active ? scheme.onPrimary.color : scheme.onSurfaceVariant.color
        case .hardBorderBox:
            return active ? scheme.primary.color : scheme.onSurface.color
        default:
            return active ? scheme.onPrimaryContainer.color : scheme.onSurfaceVariant.color
        }
    }

    @ViewBuilder
    private func tabBackground(active: Bool) -> some View {
        let scheme = theme.scheme
        let navR = theme.layout.navIndicatorRadius
        switch spec.indicatorStyle {
        case .pill:
            Capsule()
                .fill(active ? scheme.primaryContainer.color : .clear)
        case .underline:
            VStack(spacing: theme.spacing(.none)) {
                Spacer(minLength: 0)
                Rectangle()
                    .fill(active ? scheme.primary.color : .clear)
                    .frame(height: 3)
            }
        case .asymmetricLcars:
            UnevenRoundedRectangle(
                topLeadingRadius: min(navR.topStart, 18),
                bottomLeadingRadius: min(navR.bottomStart, 18),
                bottomTrailingRadius: min(navR.bottomEnd, 18),
                topTrailingRadius: min(navR.topEnd, 18)
            )
            .fill(active ? scheme.primary.color : scheme.surfaceContainerHigh.color.opacity(0.65))
        case .beveledBox:
            Rectangle()
                .fill(active ? scheme.primaryContainer.color : scheme.surfaceContainer.color)
                .overlay {
                    Rectangle()
                        .stroke(
                            active ? scheme.primary.color : scheme.outlineVariant.color,
                            lineWidth: theme.borderStrokeWidth(
                                requested: max(spec.borderWidth, 1),
                                isTransparent: false
                            )
                        )
                }
        case .hardBorderBox:
            Rectangle()
                .fill(active ? scheme.primaryContainer.color : .clear)
                .overlay {
                    Rectangle()
                        .stroke(
                            active ? scheme.primary.color : scheme.outlineVariant.color,
                            lineWidth: theme.borderStrokeWidth(
                                requested: max(spec.borderWidth, 1),
                                isTransparent: !active
                            )
                        )
                }
        case .glowCapsule:
            Capsule()
                .fill(active ? scheme.primaryContainer.color : .clear)
                .overlay {
                    Capsule()
                        .stroke(
                            active ? scheme.primary.color.opacity(0.75) : .clear,
                            lineWidth: theme.borderStrokeWidth(
                                requested: 1,
                                isTransparent: !active
                            )
                        )
                }
        case .softRounded:
            RoundedRectangle(cornerRadius: indicatorCornerRadius)
                .fill(active ? scheme.primaryContainer.color : .clear)
        }
    }

    private func railButton(_ tab: DesignPackTab, isCompressed: Bool) -> some View {
        let scheme = theme.scheme
        let layout = theme.layout
        let active = context.selectedTab == tab
        let focusRadius = indicatorCornerRadius
        return Button {
            context.onSelectTab(tab)
        } label: {
            VStack(spacing: CompressedRailItemLayoutPolicy.verticalSpacingPt(
                isCompressed: isCompressed,
                microSpacingPt: 3
            )) {
                Image(systemName: tab.systemImage)
                    .linkpointFont(CompressedRailItemLayoutPolicy.iconSizePt(isCompressed: isCompressed))
                Text(theme.header(tab.localizedLabel(in: locale)))
                    .linkpointFont(
                        11,
                        weight: active ? .bold : .medium,
                        design: layout.bodyDesign
                    )
                    .multilineTextAlignment(.center)
                    .accessibleLineLimit(CompressedRailItemLayoutPolicy.labelMaxLines(isCompressed: isCompressed))
            }
            .foregroundStyle(tabForeground(active: active))
            .frame(maxWidth: .infinity, minHeight: 48)
            .padding(.horizontal, isCompressed ? 4 : 6)
            .linkpointPadding(.vertical, .micro)
            .background { tabBackground(active: active) }
            .contentShape(Rectangle())
        }
        .modifier(TabInteractiveBorderHostModifier(
            layout: layout,
            cornerRadius: focusRadius,
            strokeColor: scheme.outline.color
        ))
        .buttonStyle(LinkpointFocusableButtonStyle(cornerRadius: focusRadius))
        .linkpointSelectableControl(
            label: tab.localizedLabel(in: locale),
            isSelected: active,
            identifier: tab.identifier
        )
    }

    private func dockButton(_ tab: DesignPackTab) -> some View {
        let scheme = theme.scheme
        let layout = theme.layout
        let active = context.selectedTab.compactSelection == tab
        let focusRadius = indicatorCornerRadius
        return Button {
            context.onSelectTab(tab)
        } label: {
            VStack(spacing: theme.spacing(.micro)) {
                Image(systemName: tab.systemImage)
                    .linkpointFont(18)
                Text(theme.header(tab.localizedLabel(in: locale)))
                    .linkpointFont(
                        10,
                        weight: active ? .bold : .medium,
                        design: layout.bodyDesign
                    )
                    .accessibleLineLimit(1)
            }
            .foregroundStyle(tabForeground(active: active))
            .frame(maxWidth: .infinity, minHeight: 48)
            .linkpointPadding(.horizontal, .micro)
            .linkpointPadding(.vertical, .micro)
            .background { tabBackground(active: active) }
            .contentShape(Rectangle())
        }
        .modifier(TabInteractiveBorderHostModifier(
            layout: layout,
            cornerRadius: focusRadius,
            strokeColor: scheme.outline.color
        ))
        .buttonStyle(LinkpointFocusableButtonStyle(cornerRadius: focusRadius))
        .linkpointSelectableControl(
            label: tab.localizedLabel(in: locale),
            isSelected: active,
            identifier: tab.identifier
        )
    }

    @ViewBuilder
    private var headerBar: some View {
        let scheme = theme.scheme
        let layout = theme.layout
        let isWin95 = layout.navChrome == .win95Classic
        let menuBarPlan = SplitCockpitHeaderPolicy.win95MenuBarTextPlan
        let displayTitle = (spec.headerPrefix ?? "") + theme.header(context.title)

        VStack(spacing: theme.spacing(.none)) {
            AccessibleAdaptiveStack(
                horizontalAlignment: .center,
                verticalAlignment: .leading,
                spacing: 8
            ) {
                HStack(spacing: theme.spacing(.cozy)) {
                    if spec.headerDecoration == .macAquaTrafficLights {
                        HStack(spacing: theme.spacing(.compact)) {
                            Circle().fill(scheme.error.color).frame(width: 10, height: 10)
                            Circle().fill(scheme.tertiary.color).frame(width: 10, height: 10)
                            Circle().fill(scheme.primary.color).frame(width: 10, height: 10)
                        }
                        .accessibilityHidden(true)
                    } else if spec.headerDecoration == .lcarsSweep {
                        UnevenRoundedRectangle(
                            topLeadingRadius: 12,
                            bottomLeadingRadius: 12,
                            bottomTrailingRadius: 2,
                            topTrailingRadius: 2
                        )
                        .fill(scheme.primary.color)
                        .frame(width: 18, height: 24)
                        .accessibilityHidden(true)
                    } else if spec.headerDecoration == .cyberpunkHud {
                        Rectangle()
                            .fill(scheme.primary.color)
                            .frame(width: 4, height: 22)
                            .accessibilityHidden(true)
                    }

                    VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
                        Text(displayTitle)
                            .linkpointHeading(.h1)
                            .linkpointFont(
                                spec.headerDecoration == .editorialMasthead ? 20 : 18,
                                weight: layout.headlineWeight,
                                design: layout.displayDesign
                            )
                            .tracking(layout.headerLetterSpacing)
                            .foregroundStyle(
                                spec.headerDecoration == .win95Titlebar
                                    ? scheme.onPrimary.color
                                    : scheme.onSurface.color
                            )
                            .accessibleLineLimit(isWin95 ? menuBarPlan.maxLines : 1)
                            .truncationMode(isWin95 ? (menuBarPlan.truncatesTail ? .tail : .middle) : .tail)
                        if !context.subtitle.isEmpty {
                            Text(context.subtitle)
                                .linkpointFont(11, weight: .medium, design: layout.bodyDesign)
                                .foregroundStyle(
                                    spec.headerDecoration == .win95Titlebar
                                        ? scheme.onPrimary.color.opacity(0.85)
                                        : scheme.onSurfaceVariant.color
                                )
                                .accessibleLineLimit(isWin95 ? menuBarPlan.maxLines : 1)
                                .truncationMode(isWin95 ? (menuBarPlan.truncatesTail ? .tail : .middle) : .tail)
                        }
                    }
                    .frame(
                        minWidth: isWin95 ? CGFloat(menuBarPlan.minWidth) : nil,
                        maxWidth: .infinity,
                        alignment: .leading
                    )
                    .layoutPriority(isWin95 && menuBarPlan.yieldsToHeaderActions ? 0 : 1)
                }

                DesignPackHeaderActions(context: context)
                    .fixedSize(horizontal: true, vertical: false)
                    .layoutPriority(1)
            }
            .padding(.horizontal, layout.spacingUnit)
            .linkpointPadding(.vertical, .compact)
            .background(
                spec.headerDecoration == .win95Titlebar
                    ? scheme.primary.color
                    : (spec.headerDecoration == .orbitalCanopy
                        ? scheme.surfaceContainerHigh.color.opacity(0.92)
                        : scheme.surfaceContainerLow.color)
            )

            if spec.headerDecoration == .winampLed {
                HStack(spacing: theme.spacing(.micro)) {
                    ForEach(0 ..< 12, id: \.self) { index in
                        Rectangle()
                            .fill(index % 3 == 0 ? scheme.primary.color : scheme.tertiary.color.opacity(0.65))
                            .frame(height: 3)
                    }
                }
                .linkpointPadding(.horizontal, .regular)
                .linkpointPadding(.vertical, .micro)
                .background(scheme.surfaceContainerLowest.color)
                .accessibilityHidden(true)
            }

            Rectangle()
                .fill(
                    spec.headerDecoration == .brutalistRule || spec.headerDecoration == .cyberpunkHud
                        ? scheme.primary.color.opacity(0.7)
                        : scheme.outlineVariant.color.opacity(0.6)
                )
                .frame(height: max(spec.borderWidth, 0.5))
        }
        .accessibilityIdentifier(spec.headerIdentifier)
    }

    @ViewBuilder
    private var topPivotStrip: some View {
        let scheme = theme.scheme
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: theme.spacing(.compact)) {
                ForEach(DesignPackTab.compactTabs, id: \.self) { tab in
                    dockButton(tab)
                        .frame(minWidth: 72)
                }
            }
            .linkpointPadding(.horizontal, .regular)
            .linkpointPadding(.vertical, .micro)
        }
        .background(scheme.surfaceContainer.color)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(scheme.outlineVariant.color.opacity(0.5))
                .frame(height: max(spec.borderWidth, 0.5))
        }
        .accessibilityIdentifier(spec.dockIdentifier)
    }

    @ViewBuilder
    private var bottomDockBar: some View {
        let scheme = theme.scheme
        let isFloating = spec.navigationPlacement == .floatingCapsuleDock
        HStack(spacing: isFloating ? 4 : 2) {
            ForEach(DesignPackTab.compactTabs, id: \.self) { tab in
                dockButton(tab)
            }
        }
        .padding(.horizontal, isFloating ? 10 : 6)
        .linkpointPadding(.vertical, .micro)
        .background(
            spec.navigationPlacement == .beveledTaskbar
                ? scheme.surfaceContainerHighest.color
                : scheme.surfaceContainerHigh.color
        )
        .clipShape(RoundedRectangle(cornerRadius: isFloating ? min(theme.layout.cornerLarge, 24) : 0))
        .overlay {
            if isFloating {
                RoundedRectangle(cornerRadius: min(theme.layout.cornerLarge, 24))
                    .stroke(scheme.outlineVariant.color.opacity(0.55), lineWidth: max(spec.borderWidth, 0.75))
            }
        }
        .overlay(alignment: .top) {
            if !isFloating {
                Rectangle()
                    .fill(
                        spec.navigationPlacement == .commandBar || spec.headerDecoration == .brutalistRule
                            ? scheme.primary.color.opacity(0.65)
                            : scheme.outlineVariant.color.opacity(0.6)
                    )
                    .frame(height: max(spec.borderWidth, 0.5))
            }
        }
        .padding(.horizontal, isFloating ? 10 : 0)
        .padding(.bottom, isFloating ? 6 : 0)
        .accessibilityIdentifier(spec.dockIdentifier)
    }

    var body: some View {
        let scheme = theme.scheme
        let showRail = context.isWide
        let showTopPivot = !context.isWide && spec.navigationPlacement == .topPivotBar
        let showBottomDock = !context.isWide && !context.isKeyboardVisible && !showTopPivot

        HStack(spacing: theme.spacing(.none)) {
            if showRail {
                GeometryReader { proxy in
                    let compressed = CompressedRailItemLayoutPolicy.isCompressed(
                        availableHeight: proxy.size.height,
                        itemCount: DesignPackTab.allCases.count,
                        itemMinHeight: 56,
                        topSpacing: 8,
                        itemSpacing: 4
                    )
                    VStack(spacing: theme.spacing(.micro)) {
                        Spacer().frame(height: 8)
                        ForEach(DesignPackTab.allCases, id: \.self) { tab in
                            railButton(tab, isCompressed: compressed)
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(width: spec.railWidth, height: proxy.size.height)
                }
                .frame(width: spec.railWidth)
                .background(spec.useVoidBackdrop ? scheme.surfaceContainerLowest.color : scheme.surfaceContainer.color)
                .overlay(alignment: .trailing) {
                    Rectangle()
                        .fill(
                            spec.headerDecoration == .lcarsSweep || spec.headerDecoration == .brutalistRule
                                ? scheme.primary.color.opacity(0.75)
                                : scheme.outlineVariant.color.opacity(0.6)
                        )
                        .frame(width: max(spec.borderWidth, 1))
                }
                .accessibilityIdentifier(spec.railIdentifier)
            }

            VStack(spacing: theme.spacing(.none)) {
                headerBar
                if showTopPivot {
                    topPivotStrip
                }
                content()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(scheme.background.color)
                if showBottomDock {
                    bottomDockBar
                }
            }
        }
        .background(spec.useVoidBackdrop ? scheme.background.color : scheme.surfaceContainerLow.color)
        .accessibilityIdentifier(spec.rootIdentifier)
    }
}

/// Dedicated shell for `polished` (`.bottomDock`).
struct PolishedDockShellView<Content: View>: View {
    let context: DesignPackShellContext
    @ViewBuilder let content: () -> Content

    static let spec = CanonicalPackShellChromeSpec(
        rootIdentifier: "shell_polished_root",
        headerIdentifier: "shell_polished_header",
        railIdentifier: "shell_polished_rail",
        dockIdentifier: "shell_polished_dock",
        navigationPlacement: .floatingCapsuleDock,
        indicatorStyle: .softRounded,
        headerDecoration: .standard,
        railWidth: 80,
        borderWidth: 1,
        headerPrefix: nil,
        useVoidBackdrop: false
    )

    var body: some View {
        CanonicalPackShellFrame(spec: Self.spec, context: context, content: content)
    }
}

/// Dedicated shell for `terminal` (`.bottomTerminal`).
struct TerminalCommandShellView<Content: View>: View {
    let context: DesignPackShellContext
    @ViewBuilder let content: () -> Content

    static let spec = CanonicalPackShellChromeSpec(
        rootIdentifier: "shell_terminal_root",
        headerIdentifier: "shell_terminal_header",
        railIdentifier: "shell_terminal_rail",
        dockIdentifier: "shell_terminal_dock",
        navigationPlacement: .commandBar,
        indicatorStyle: .hardBorderBox,
        headerDecoration: .terminalRule,
        railWidth: 84,
        borderWidth: 1,
        headerPrefix: "> ",
        useVoidBackdrop: false
    )

    var body: some View {
        CanonicalPackShellFrame(spec: Self.spec, context: context, content: content)
    }
}

/// Dedicated shell for `lcars` (`.lcarsSplitFrame`).
struct LcarsSplitFrameShellView<Content: View>: View {
    let context: DesignPackShellContext
    @ViewBuilder let content: () -> Content

    static let spec = CanonicalPackShellChromeSpec(
        rootIdentifier: "shell_lcars_root",
        headerIdentifier: "shell_lcars_header",
        railIdentifier: "shell_lcars_rail",
        dockIdentifier: "shell_lcars_dock",
        navigationPlacement: .lcarsElbowFrame,
        indicatorStyle: .asymmetricLcars,
        headerDecoration: .lcarsSweep,
        railWidth: 96,
        borderWidth: 2,
        headerPrefix: nil,
        useVoidBackdrop: true
    )

    var body: some View {
        CanonicalPackShellFrame(spec: Self.spec, context: context, content: content)
    }
}

/// Dedicated shell for `metro` (`.topPivot`).
struct MetroTopPivotShellView<Content: View>: View {
    let context: DesignPackShellContext
    @ViewBuilder let content: () -> Content

    static let spec = CanonicalPackShellChromeSpec(
        rootIdentifier: "shell_metro_root",
        headerIdentifier: "shell_metro_header",
        railIdentifier: "shell_metro_rail",
        dockIdentifier: "shell_metro_dock",
        navigationPlacement: .topPivotBar,
        indicatorStyle: .underline,
        headerDecoration: .standard,
        railWidth: 80,
        borderWidth: 0.5,
        headerPrefix: nil,
        useVoidBackdrop: true
    )

    var body: some View {
        CanonicalPackShellFrame(spec: Self.spec, context: context, content: content)
    }
}

/// Dedicated shell for `rule_rail` (`.leftRail`, Art Deco).
struct ArtDecoLeftRailShellView<Content: View>: View {
    let context: DesignPackShellContext
    @ViewBuilder let content: () -> Content

    static let spec = CanonicalPackShellChromeSpec(
        rootIdentifier: "shell_art_deco_root",
        headerIdentifier: "shell_art_deco_header",
        railIdentifier: "shell_art_deco_rail",
        dockIdentifier: "shell_art_deco_dock",
        navigationPlacement: .persistentRailPreferred,
        indicatorStyle: .underline,
        headerDecoration: .standard,
        railWidth: 84,
        borderWidth: 1,
        headerPrefix: nil,
        useVoidBackdrop: false
    )

    var body: some View {
        CanonicalPackShellFrame(spec: Self.spec, context: context, content: content)
    }
}

/// Dedicated shell for `press` (`.bottomEditorial`).
struct PressEditorialShellView<Content: View>: View {
    let context: DesignPackShellContext
    @ViewBuilder let content: () -> Content

    static let spec = CanonicalPackShellChromeSpec(
        rootIdentifier: "shell_press_root",
        headerIdentifier: "shell_press_header",
        railIdentifier: "shell_press_rail",
        dockIdentifier: "shell_press_dock",
        navigationPlacement: .editorialIndexStrip,
        indicatorStyle: .underline,
        headerDecoration: .editorialMasthead,
        railWidth: 84,
        borderWidth: 1,
        headerPrefix: nil,
        useVoidBackdrop: false
    )

    var body: some View {
        CanonicalPackShellFrame(spec: Self.spec, context: context, content: content)
    }
}

/// Dedicated shell for `orbital` (`.orbitalHud`).
struct OrbitalHudShellView<Content: View>: View {
    let context: DesignPackShellContext
    @ViewBuilder let content: () -> Content

    static let spec = CanonicalPackShellChromeSpec(
        rootIdentifier: "shell_orbital_root",
        headerIdentifier: "shell_orbital_header",
        railIdentifier: "shell_orbital_rail",
        dockIdentifier: "shell_orbital_dock",
        navigationPlacement: .floatingCapsuleDock,
        indicatorStyle: .glowCapsule,
        headerDecoration: .orbitalCanopy,
        railWidth: 80,
        borderWidth: 1,
        headerPrefix: nil,
        useVoidBackdrop: false
    )

    var body: some View {
        CanonicalPackShellFrame(spec: Self.spec, context: context, content: content)
    }
}

/// Dedicated shell for `compact` (`.compactDock`).
struct CompactDockShellView<Content: View>: View {
    let context: DesignPackShellContext
    @ViewBuilder let content: () -> Content

    static let spec = CanonicalPackShellChromeSpec(
        rootIdentifier: "shell_compact_root",
        headerIdentifier: "shell_compact_header",
        railIdentifier: "shell_compact_rail",
        dockIdentifier: "shell_compact_dock",
        navigationPlacement: .bottomBar,
        indicatorStyle: .softRounded,
        headerDecoration: .standard,
        railWidth: 68,
        borderWidth: 0.75,
        headerPrefix: nil,
        useVoidBackdrop: false
    )

    var body: some View {
        CanonicalPackShellFrame(spec: Self.spec, context: context, content: content)
    }
}

/// Dedicated shell for `winamp` (`.winampClassic`).
struct WinampClassicShellView<Content: View>: View {
    let context: DesignPackShellContext
    @ViewBuilder let content: () -> Content

    static let spec = CanonicalPackShellChromeSpec(
        rootIdentifier: "shell_winamp_root",
        headerIdentifier: "shell_winamp_header",
        railIdentifier: "shell_winamp_rail",
        dockIdentifier: "shell_winamp_dock",
        navigationPlacement: .beveledTaskbar,
        indicatorStyle: .beveledBox,
        headerDecoration: .winampLed,
        railWidth: 84,
        borderWidth: 1.5,
        headerPrefix: nil,
        useVoidBackdrop: false
    )

    var body: some View {
        CanonicalPackShellFrame(spec: Self.spec, context: context, content: content)
    }
}

/// Dedicated shell for `win95` (`.win95Classic`).
struct Win95ClassicShellView<Content: View>: View {
    let context: DesignPackShellContext
    @ViewBuilder let content: () -> Content

    static let spec = CanonicalPackShellChromeSpec(
        rootIdentifier: "shell_win95_root",
        headerIdentifier: "shell_win95_header",
        railIdentifier: "shell_win95_rail",
        dockIdentifier: "shell_win95_dock",
        navigationPlacement: .beveledTaskbar,
        indicatorStyle: .beveledBox,
        headerDecoration: .win95Titlebar,
        railWidth: 84,
        borderWidth: 1.5,
        headerPrefix: nil,
        useVoidBackdrop: false
    )

    var body: some View {
        CanonicalPackShellFrame(spec: Self.spec, context: context, content: content)
    }
}

/// Dedicated shell for `frutiger_aero` (`.frutigerAero`).
struct FrutigerAeroShellView<Content: View>: View {
    let context: DesignPackShellContext
    @ViewBuilder let content: () -> Content

    static let spec = CanonicalPackShellChromeSpec(
        rootIdentifier: "shell_frutiger_aero_root",
        headerIdentifier: "shell_frutiger_aero_header",
        railIdentifier: "shell_frutiger_aero_rail",
        dockIdentifier: "shell_frutiger_aero_dock",
        navigationPlacement: .floatingCapsuleDock,
        indicatorStyle: .glowCapsule,
        headerDecoration: .aeroGloss,
        railWidth: 82,
        borderWidth: 1,
        headerPrefix: nil,
        useVoidBackdrop: false
    )

    var body: some View {
        CanonicalPackShellFrame(spec: Self.spec, context: context, content: content)
    }
}

/// Dedicated shell for `psp_xmb` (`.pspXmb`).
struct PspXmbShellView<Content: View>: View {
    let context: DesignPackShellContext
    @ViewBuilder let content: () -> Content

    static let spec = CanonicalPackShellChromeSpec(
        rootIdentifier: "shell_psp_xmb_root",
        headerIdentifier: "shell_psp_xmb_header",
        railIdentifier: "shell_psp_xmb_rail",
        dockIdentifier: "shell_psp_xmb_dock",
        navigationPlacement: .bottomBar,
        indicatorStyle: .glowCapsule,
        headerDecoration: .xmbMinimal,
        railWidth: 80,
        borderWidth: 0.75,
        headerPrefix: nil,
        useVoidBackdrop: false
    )

    var body: some View {
        CanonicalPackShellFrame(spec: Self.spec, context: context, content: content)
    }
}

/// Dedicated shell for `mac_aqua` (`.macAqua`).
struct MacAquaShellView<Content: View>: View {
    let context: DesignPackShellContext
    @ViewBuilder let content: () -> Content

    static let spec = CanonicalPackShellChromeSpec(
        rootIdentifier: "shell_mac_aqua_root",
        headerIdentifier: "shell_mac_aqua_header",
        railIdentifier: "shell_mac_aqua_rail",
        dockIdentifier: "shell_mac_aqua_dock",
        navigationPlacement: .floatingCapsuleDock,
        indicatorStyle: .pill,
        headerDecoration: .macAquaTrafficLights,
        railWidth: 82,
        borderWidth: 1,
        headerPrefix: nil,
        useVoidBackdrop: false
    )

    var body: some View {
        CanonicalPackShellFrame(spec: Self.spec, context: context, content: content)
    }
}

/// Dedicated shell for `swiss` (`.swissGrid`).
struct SwissGridShellView<Content: View>: View {
    let context: DesignPackShellContext
    @ViewBuilder let content: () -> Content

    static let spec = CanonicalPackShellChromeSpec(
        rootIdentifier: "shell_swiss_grid_root",
        headerIdentifier: "shell_swiss_grid_header",
        railIdentifier: "shell_swiss_grid_rail",
        dockIdentifier: "shell_swiss_grid_dock",
        navigationPlacement: .persistentRailPreferred,
        indicatorStyle: .underline,
        headerDecoration: .standard,
        railWidth: 84,
        borderWidth: 1,
        headerPrefix: nil,
        useVoidBackdrop: false
    )

    var body: some View {
        CanonicalPackShellFrame(spec: Self.spec, context: context, content: content)
    }
}

/// Dedicated shell for `brutalist` (`.brutalist`).
struct BrutalistShellView<Content: View>: View {
    let context: DesignPackShellContext
    @ViewBuilder let content: () -> Content

    static let spec = CanonicalPackShellChromeSpec(
        rootIdentifier: "shell_brutalist_root",
        headerIdentifier: "shell_brutalist_header",
        railIdentifier: "shell_brutalist_rail",
        dockIdentifier: "shell_brutalist_dock",
        navigationPlacement: .commandBar,
        indicatorStyle: .hardBorderBox,
        headerDecoration: .brutalistRule,
        railWidth: 84,
        borderWidth: 1,
        headerPrefix: "// ",
        useVoidBackdrop: false
    )

    var body: some View {
        CanonicalPackShellFrame(spec: Self.spec, context: context, content: content)
    }
}

/// Dedicated shell for `skeuomorph` (`.skeuomorph`).
struct SkeuomorphShellView<Content: View>: View {
    let context: DesignPackShellContext
    @ViewBuilder let content: () -> Content

    static let spec = CanonicalPackShellChromeSpec(
        rootIdentifier: "shell_skeuomorph_root",
        headerIdentifier: "shell_skeuomorph_header",
        railIdentifier: "shell_skeuomorph_rail",
        dockIdentifier: "shell_skeuomorph_dock",
        navigationPlacement: .bottomBar,
        indicatorStyle: .softRounded,
        headerDecoration: .standard,
        railWidth: 82,
        borderWidth: 1,
        headerPrefix: nil,
        useVoidBackdrop: false
    )

    var body: some View {
        CanonicalPackShellFrame(spec: Self.spec, context: context, content: content)
    }
}

/// Dedicated shell for `cyberpunk` (`.cyberpunk`).
struct CyberpunkShellView<Content: View>: View {
    let context: DesignPackShellContext
    @ViewBuilder let content: () -> Content

    static let spec = CanonicalPackShellChromeSpec(
        rootIdentifier: "shell_cyberpunk_root",
        headerIdentifier: "shell_cyberpunk_header",
        railIdentifier: "shell_cyberpunk_rail",
        dockIdentifier: "shell_cyberpunk_dock",
        navigationPlacement: .commandBar,
        indicatorStyle: .hardBorderBox,
        headerDecoration: .cyberpunkHud,
        railWidth: 84,
        borderWidth: 1,
        headerPrefix: ":: ",
        useVoidBackdrop: false
    )

    var body: some View {
        CanonicalPackShellFrame(spec: Self.spec, context: context, content: content)
    }
}
