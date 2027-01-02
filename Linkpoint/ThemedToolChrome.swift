// ThemedToolChrome.swift — Mirror cycle 348 (STAGED, not landed)
//
// The 4-new-packs NavChrome piece from Android `a60b1d1c`
// ("feat(viewer): add new UI layout packs and movement preferences",
// v2.0.0.106), remote Android head `d7557524`:
// `ThemedToolChrome.kt` (blob `f86fefbb…`, 891 lines, re-pinned
// fresh this cycle, SHA recomputed locally and matched) —
// `ThemedToolPanel` + `ThemedHudChip` + `ThemedSectionTitle` +
// `panelHeaderColors` + `hudChipColors`, with the four new
// NavChrome branches (PIP_BOY / STARGATE_COMMAND / LIQUID_GLASS /
// M3_EXPRESSIVE) pinned exactly from the `a60b1d1c` diff
// (parent `cea65f1a`, `c346-ThemedToolChrome.patch`, +127/−17).
//
// iOS parameters (D348-1…D348-12, see LANDING-NOTE.md §6):
// - Full-switch port, not diff-only: this component does not
//   exist on iOS at all (no ThemedToolPanel / ThemedHudChip in
//   the 350-entry live tree at `22510a82`), so it must be
//   exhaustive over all 12 NavChrome cases. The 4 new branches
//   are the cycle-348 scope; the 8 pre-existing branches are
//   ported from the same `d7557524` file so the component is
//   usable under every pack. The login headers/containers + CRT
//   overlay are a separate queued piece (different call sites,
//   not this component).
// - dp → pt 1:1 (cycle-347 precedent: 48 dp → 48 pt).
// - Colours come from `@Environment(\.linkpointTheme)` — the
//   live `LinkpointTheme` (Theme.swift), never hardcoded.
// - The accent is a `LinkpointTheme.LinkpointAccent` slot, resolved through
//   `LinkpointTheme.onColor(for:)` — never a colour-equality
//   match (Theme.swift's own rule; Swift has no cheap
//   Color-identity for the slots).
// - No movement, no session verbs, no forward/back path: this
//   file is pure chrome/geometry. Nothing here calls
//   `setMovement`, touches a joystick, or changes a style.
//
// Landing: 338 → 339 → 340 → 341 → 342 → 343 → 344 → 346 → 347,
// then 348 (this leg). Blocked on Joe's s896 call. The
// cycle-347 staged files adopt this component through the two
// staged patches (`WorldCockpit.swift.patch`,
// `WorldToolsMenu.swift.patch`), applied after 347 lands.
//
// Exhaustiveness (s1106): NavChrome has 17 cases; the 5 classic-skin
// chromes (winamp/win95/frutiger/psp/macAqua, cycle 370) were missing
// from panelHeaderColors/panelCornerRadii/panelContainerFill/
// panelBorder/hudChipCornerRadii. Retro two take rectangle/nil-border
// (bevel frame) arms, glossy three join the liquidGlass/orbital arms,
// container alphas + border widths + elevated set from
// ShellChromePanelPolicy (PR #122). Android HEAD delegates these
// tables to LookResolver - full migration is queued (s1103 note).

import SwiftUI

// MARK: - Geometry model (pure, testable — no View code below this line owns state)

// MARK: Corner radii

/// Per-corner radii, in points. Android's `RoundedCornerShape`
/// with four values maps to topLeading / topTrailing /
/// bottomLeading / bottomTrailing (RTL-aware, same order as
/// SwiftUI's `UnevenRoundedRectangle`).
struct ChromeCornerRadii: Equatable {
    var topLeading: CGFloat
    var topTrailing: CGFloat
    var bottomLeading: CGFloat
    var bottomTrailing: CGFloat

    static let rectangle = ChromeCornerRadii(topLeading: 0, topTrailing: 0, bottomLeading: 0, bottomTrailing: 0)

    static func uniform(_ radius: CGFloat) -> ChromeCornerRadii {
        ChromeCornerRadii(topLeading: radius, topTrailing: radius, bottomLeading: radius, bottomTrailing: radius)
    }

    /// Android's `RoundedCornerShape(999.dp)` — a full pill.
    static let pill = ChromeCornerRadii.uniform(999)

    var isRectangle: Bool {
        topLeading == 0 && topTrailing == 0 && bottomLeading == 0 && bottomTrailing == 0
    }

    var isPill: Bool {
        topLeading >= 999 && topTrailing >= 999 && bottomLeading >= 999 && bottomTrailing >= 999
    }

    var isUniform: Bool {
        topLeading == topTrailing && topTrailing == bottomLeading && bottomLeading == bottomTrailing
    }

    /// The SwiftUI shape for these radii. `UnevenRoundedRectangle`
    /// needs iOS 16+; the app targets iOS 17.
    func shape() -> AnyChromeShape {
        if isRectangle { return AnyChromeShape(Rectangle()) }
        if isPill { return AnyChromeShape(Capsule()) }
        if isUniform { return AnyChromeShape(RoundedRectangle(cornerRadius: topLeading)) }
        return AnyChromeShape(UnevenRoundedRectangle(
            topLeadingRadius: topLeading,
            bottomLeadingRadius: bottomLeading,
            bottomTrailingRadius: bottomTrailing,
            topTrailingRadius: topTrailing
        ))
    }
}

/// Type-erased `InsettableShape` so chrome can pick Rectangle /
/// RoundedRectangle / UnevenRoundedRectangle / Capsule at runtime
/// and pass the shape into inset focus rings (`strokeBorder`).
struct AnyChromeShape: InsettableShape {
    private let pathBuilder: (CGRect, CGFloat) -> Path
    private var insetAmount: CGFloat = 0

    init<S: InsettableShape>(_ shape: S) {
        pathBuilder = { rect, inset in
            shape.inset(by: inset).path(in: rect)
        }
    }

    private init(pathBuilder: @escaping (CGRect, CGFloat) -> Path, insetAmount: CGFloat) {
        self.pathBuilder = pathBuilder
        self.insetAmount = insetAmount
    }

    func path(in rect: CGRect) -> Path {
        pathBuilder(rect, insetAmount)
    }

    func inset(by amount: CGFloat) -> AnyChromeShape {
        AnyChromeShape(pathBuilder: pathBuilder, insetAmount: insetAmount + amount)
    }
}

// MARK: Colour pairs

/// An opaque colour + alpha fill. Android's
/// `Color.copy(alpha = …)` is a (base, alpha) pair; SwiftUI
/// renders it as `base.color.opacity(alpha)`.
struct ChromeFill: Equatable {
    var rgb: LinkpointRGB
    var alpha: Double

    var color: Color { rgb.color.opacity(alpha) }
}

/// A border stroke: width in points + (colour, alpha).
/// `nil` where Android returns no border.
struct ChromeBorder: Equatable {
    var width: CGFloat
    var rgb: LinkpointRGB
    var alpha: Double

    var color: Color { rgb.color.opacity(alpha) }
}

/// A (foreground, background) pair — the return shape of both
/// `panelHeaderColors` and `hudChipColors` on Android.
struct ChromeColorPair: Equatable {
    var foreground: LinkpointRGB
    var background: LinkpointRGB
}

// MARK: Geometry tables

/// The pure NavChrome geometry for `ThemedToolPanel` /
/// `ThemedHudChip` / `ThemedSectionTitle`. Every function is a
/// direct translation of the matching `when (pack.navChrome)`
/// in `ThemedToolChrome.kt` at `d7557524`; the 4-new-packs
/// branches are marked NEW below. `pack` supplies the per-pack
/// corner radii (`cornerMedium` / `cornerLarge`); `scheme` /
/// `extra` supply the palette slots; `accent` is the resolved
/// accent RGB and `accentSlot` the slot it came from (for the
/// matched on-colour — see `matchedOnColor`).
enum ThemedToolChromeGeometry {
    /// Android's `activeAccentForeground`, factored so the pure
    /// geometry can use it without a theme instance: the matched
    /// on-colour is exactly `LinkpointTheme.onColor(for:)` —
    /// same switch, same fallback (`onPrimary` for primary and
    /// any custom accent). See Theme.swift's `onColor(for:)`.
    static func matchedOnColor(
        for accentSlot: LinkpointTheme.LinkpointAccent,
        scheme: LinkpointScheme,
        extra: LinkpointExtraColors
    ) -> LinkpointRGB {
        switch accentSlot {
        case .secondary: return scheme.onSecondary
        case .tertiary: return scheme.onTertiary
        case .error: return scheme.onError
        case .ok: return extra.onOk
        case .warn: return extra.onWarn
        case .info: return extra.onInfo
        case .badge: return extra.onBadge
        case .primary, .custom: return scheme.onPrimary
        }
    }

    /// Android's `activeAccentForeground(accent, colorScheme,
    /// extra)`: keep the matched on-colour when it meets
    /// WCAG AA on the accent fill, else `onSurface`, else
    /// adjust the preferred colour until it does.
    static func activeAccentForeground(
        accent: LinkpointRGB,
        accentSlot: LinkpointTheme.LinkpointAccent,
        scheme: LinkpointScheme,
        extra: LinkpointExtraColors
    ) -> LinkpointRGB {
        ColorContrast.bestOnColor(
            container: accent,
            preferred: matchedOnColor(for: accentSlot, scheme: scheme, extra: extra),
            alternate: scheme.onSurface
        )
    }

    /// Android `panelHeaderColors` (ThemedToolChrome.kt:96–134).
    /// NEW in `a60b1d1c`: PIP_BOY joins BOTTOM_TERMINAL;
    /// STARGATE_COMMAND, LIQUID_GLASS, M3_EXPRESSIVE added.
    static func panelHeaderColors(
        navChrome: NavChrome,
        accent: LinkpointRGB,
        accentSlot: LinkpointTheme.LinkpointAccent,
        scheme: LinkpointScheme,
        extra: LinkpointExtraColors
    ) -> ChromeColorPair {
        switch navChrome {
        case .lcarsSplitFrame:
            let bg = accent
            return ChromeColorPair(
                foreground: activeAccentForeground(accent: bg, accentSlot: accentSlot, scheme: scheme, extra: extra),
                background: bg
            )
        case .bottomTerminal, .pipBoy, .cyberpunk:
            let bg = ColorContrast.blend(scheme.background, accent, fraction: 0.14)
            return ChromeColorPair(
                foreground: ColorContrast.ensureMinContrast(fg: accent, bg: bg),
                background: bg
            )
        case .stargateCommand:
            let bg = ColorContrast.blend(scheme.surfaceContainerLow, accent, fraction: 0.14)
            return ChromeColorPair(
                foreground: ColorContrast.ensureMinContrast(fg: accent, bg: bg),
                background: bg
            )
        case .orbitalHud, .liquidGlass, .frutigerAero, .pspXmb, .macAqua, .skeuomorph:
            let bg = ColorContrast.blend(scheme.surfaceContainerHigh, accent, fraction: 0.10)
            return ChromeColorPair(
                foreground: ColorContrast.ensureMinContrast(fg: scheme.onSurface, bg: bg),
                background: bg
            )
        case .m3Expressive:
            let bg = scheme.surfaceContainerHigh
            return ChromeColorPair(
                foreground: ColorContrast.ensureMinContrast(fg: scheme.onSurface, bg: bg),
                background: bg
            )
        case .topPivot, .brutalist:
            let bg = scheme.surface
            return ChromeColorPair(
                foreground: ColorContrast.ensureMinContrast(fg: scheme.onSurface, bg: bg),
                background: bg
            )
        case .bottomDock:
            let bg = scheme.surfaceContainerHigh
            return ChromeColorPair(
                foreground: ColorContrast.ensureMinContrast(fg: scheme.onSurface, bg: bg),
                background: bg
            )
        case .leftRail, .bottomEditorial, .compactDock, .winampClassic, .win95Classic, .swissGrid:
            let bg = scheme.surfaceContainer
            return ChromeColorPair(
                foreground: ColorContrast.ensureMinContrast(fg: scheme.onSurface, bg: bg),
                background: bg
            )
        }
    }

    /// Android `ThemedToolPanel` shape `when`
    /// (ThemedToolChrome.kt:152–164). NEW: PIP_BOY joins
    /// BOTTOM_TERMINAL (2 pt); STARGATE_COMMAND joins
    /// LEFT_RAIL (6 pt); LIQUID_GLASS + M3_EXPRESSIVE join
    /// ORBITAL_HUD (`cornerLarge`).
    static func panelCornerRadii(navChrome: NavChrome, pack: LayoutPack) -> ChromeCornerRadii {
        switch navChrome {
        case .topPivot, .winampClassic, .win95Classic, .swissGrid, .brutalist:
            return .rectangle
        case .lcarsSplitFrame:
            return ChromeCornerRadii(topLeading: 24, topTrailing: 10, bottomLeading: 24, bottomTrailing: 10)
        case .bottomTerminal, .pipBoy, .bottomEditorial, .cyberpunk:
            return .uniform(2)
        case .leftRail, .stargateCommand:
            return .uniform(6)
        case .orbitalHud, .liquidGlass, .m3Expressive, .bottomDock, .frutigerAero, .macAqua, .skeuomorph:
            return .uniform(pack.cornerLarge)
        case .compactDock, .pspXmb:
            return .uniform(pack.cornerMedium)
        }
    }

    /// Android `ThemedToolPanel` `containerColor` `when`
    /// (ThemedToolChrome.kt:166–178). NEW: PIP_BOY joins
    /// BOTTOM_TERMINAL (background α0.95); STARGATE_COMMAND
    /// (surfaceContainerLow α0.95); LIQUID_GLASS
    /// (surfaceContainerHigh α0.85); M3_EXPRESSIVE
    /// (surfaceContainerHigh α0.96).
    static func panelContainerFill(
        navChrome: NavChrome,
        scheme: LinkpointScheme,
        reduceTransparency: Bool = false
    ) -> ChromeFill {
        let base: ChromeFill
        switch navChrome {
        case .lcarsSplitFrame:
            base = ChromeFill(rgb: .black, alpha: 0.94)
        case .bottomTerminal, .pipBoy, .cyberpunk:
            base = ChromeFill(rgb: scheme.background, alpha: 0.95)
        case .stargateCommand:
            base = ChromeFill(rgb: scheme.surfaceContainerLow, alpha: 0.95)
        case .topPivot, .brutalist:
            base = ChromeFill(rgb: scheme.surface, alpha: 0.97)
        case .orbitalHud:
            base = ChromeFill(rgb: scheme.surfaceContainerHigh, alpha: 0.89)
        case .liquidGlass:
            base = ChromeFill(rgb: scheme.surfaceContainerHigh, alpha: 0.85)
        case .m3Expressive:
            base = ChromeFill(rgb: scheme.surfaceContainerHigh, alpha: 0.96)
        case .compactDock:
            base = ChromeFill(rgb: scheme.surfaceContainer, alpha: 0.94)
        case .bottomDock:
            base = ChromeFill(rgb: scheme.surfaceContainerHigh, alpha: 0.92)
        case .leftRail, .bottomEditorial, .swissGrid:
            base = ChromeFill(rgb: scheme.surfaceContainer, alpha: 0.96)
        case .winampClassic:
            base = ChromeFill(rgb: scheme.surfaceContainerHighest, alpha: 0.96)
        case .win95Classic:
            base = ChromeFill(rgb: scheme.surface, alpha: 0.98)
        case .frutigerAero:
            base = ChromeFill(rgb: scheme.surfaceContainerHigh, alpha: 0.86)
        case .pspXmb:
            base = ChromeFill(rgb: scheme.surfaceContainerHigh, alpha: 0.82)
        case .macAqua, .skeuomorph:
            base = ChromeFill(rgb: scheme.surfaceContainerHigh, alpha: 0.96)
        }
        return reduceTransparency ? ChromeFill(rgb: base.rgb, alpha: 1.0) : base
    }

    /// Android `ThemedToolPanel` `border` `when`
    /// (ThemedToolChrome.kt:180–193). NEW: PIP_BOY
    /// (1.5 pt, accent α0.85); STARGATE_COMMAND (1.25 pt,
    /// accent α0.65); LIQUID_GLASS (1 pt, onSurface α0.24);
    /// M3_EXPRESSIVE (1 pt, outlineVariant α0.5).
    static func panelBorder(
        navChrome: NavChrome,
        accent: LinkpointRGB,
        scheme: LinkpointScheme
    ) -> ChromeBorder? {
        switch navChrome {
        case .bottomTerminal, .cyberpunk:
            return ChromeBorder(width: 1, rgb: accent, alpha: 0.7)
        case .pipBoy:
            return ChromeBorder(width: 1.5, rgb: accent, alpha: 0.85)
        case .stargateCommand:
            return ChromeBorder(width: 1.25, rgb: accent, alpha: 0.65)
        case .orbitalHud:
            return ChromeBorder(width: 1, rgb: accent, alpha: 0.48)
        case .liquidGlass:
            return ChromeBorder(width: 1, rgb: scheme.onSurface, alpha: 0.24)
        case .m3Expressive, .frutigerAero, .macAqua, .skeuomorph:
            return ChromeBorder(width: 1, rgb: scheme.outlineVariant, alpha: 0.5)
        case .compactDock, .pspXmb:
            return ChromeBorder(width: 0.75, rgb: scheme.outlineVariant, alpha: 0.65)
        case .leftRail, .bottomEditorial, .swissGrid, .brutalist:
            return ChromeBorder(width: 1, rgb: scheme.outlineVariant, alpha: 1.0)
        case .bottomDock:
            return ChromeBorder(width: 1, rgb: scheme.outlineVariant, alpha: 0.55)
        case .lcarsSplitFrame, .topPivot, .winampClassic, .win95Classic:
            return nil
        }
    }

    /// Android's `elevatedChrome` (ThemedToolChrome.kt:195–198):
    /// BOTTOM_DOCK / ORBITAL_HUD / LIQUID_GLASS / M3_EXPRESSIVE
    /// get tonalElevation 6 dp + shadowElevation 8 dp. NEW:
    /// LIQUID_GLASS + M3_EXPRESSIVE join the set. iOS has no
    /// tonal elevation; the view renders it as a soft shadow
    /// (see `ThemedToolPanel`, D348-10).
    static func panelIsElevated(navChrome: NavChrome) -> Bool {
        switch navChrome {
        case .bottomDock, .orbitalHud, .liquidGlass, .m3Expressive, .frutigerAero, .macAqua:
            return true
        default:
            return false
        }
    }

    /// Android `hudChipColors` (ThemedToolChrome.kt:699–727).
    /// NEW: PIP_BOY joins BOTTOM_TERMINAL (inactive fg/bg);
    /// STARGATE_COMMAND added (inactive onSurface on
    /// surfaceContainerLow). The active branch is unchanged.
    static func hudChipColors(
        active: Bool,
        accent: LinkpointRGB,
        accentSlot: LinkpointTheme.LinkpointAccent,
        navChrome: NavChrome,
        scheme: LinkpointScheme,
        extra: LinkpointExtraColors
    ) -> ChromeColorPair {
        if active {
            let bg = accent
            return ChromeColorPair(
                foreground: activeAccentForeground(accent: bg, accentSlot: accentSlot, scheme: scheme, extra: extra),
                background: bg
            )
        }
        switch navChrome {
        case .lcarsSplitFrame:
            return ChromeColorPair(
                foreground: ColorContrast.ensureMinContrast(fg: accent, bg: .black),
                background: .black
            )
        case .bottomTerminal, .pipBoy:
            return ChromeColorPair(
                foreground: ColorContrast.ensureMinContrast(fg: accent, bg: scheme.background),
                background: scheme.background
            )
        case .stargateCommand:
            return ChromeColorPair(
                foreground: ColorContrast.ensureMinContrast(fg: scheme.onSurface, bg: scheme.surfaceContainerLow),
                background: scheme.surfaceContainerLow
            )
        default:
            return ChromeColorPair(
                foreground: ColorContrast.ensureMinContrast(fg: scheme.onSurface, bg: scheme.surfaceContainerHigh),
                background: scheme.surfaceContainerHigh
            )
        }
    }

    /// Session 1998 (iOS): opaque HUD chip subtitle
    /// foreground. Android `28376d3b` replaced alpha-dimmed
    /// foregrounds (disabled undo `onSurfaceVariant` at
    /// 0.5, HUD overflow chevron `onSurface` at 0.78) with
    /// opaque tokens, and `17262523` kept tightening the
    /// semantic-token guardrail; the iOS chip subtitle was
    /// still `foreground.opacity(0.8)`, so its contrast
    /// depended on whatever showed through the translucent
    /// chip fill. The subtitle hierarchy is preserved as an
    /// OPAQUE composite of the chip foreground at the same
    /// 0.8 weight over the chip background token, then
    /// raised to the AA text floor against that background
    /// -- no alpha reaches the renderer. Caveat, shared
    /// with `hudChipColors`: the verdict is against the
    /// opaque background token, while the rendered fill is
    /// translucent over the world (reduce-transparency
    /// hosts render it opaque).
    static let hudChipSubtitleForegroundAlpha: Double = 0.8

    static func hudChipSubtitleForeground(
        colors: ChromeColorPair
    ) -> LinkpointRGB {
        let dimmed = ColorContrast.compositeOver(
            colors.foreground,
            alpha: hudChipSubtitleForegroundAlpha,
            over: colors.background)
        return ColorContrast.ensureMinContrast(
            fg: dimmed, bg: colors.background)
    }

    /// Android `ThemedHudChip` shape `when`
    /// (ThemedToolChrome.kt:737–747). NEW: LIQUID_GLASS +
    /// M3_EXPRESSIVE join the pill set; PIP_BOY joins
    /// BOTTOM_TERMINAL (2 pt); STARGATE_COMMAND joins
    /// LEFT_RAIL / BOTTOM_EDITORIAL (4 pt).
    static func hudChipCornerRadii(navChrome: NavChrome, pack: LayoutPack) -> ChromeCornerRadii {
        switch navChrome {
        case .topPivot, .winampClassic, .win95Classic, .swissGrid, .brutalist:
            return .rectangle
        case .lcarsSplitFrame, .orbitalHud, .bottomDock, .liquidGlass, .m3Expressive, .frutigerAero, .macAqua:
            return .pill
        case .pspXmb, .skeuomorph:
            return .uniform(pack.cornerSmall)
        case .bottomTerminal, .pipBoy, .cyberpunk:
            return .uniform(2)
        case .leftRail, .bottomEditorial, .stargateCommand:
            return .uniform(4)
        case .compactDock:
            return .uniform(8)
        }
    }

    /// Android `ThemedHudChip` inactive background `when`
    /// (ThemedToolChrome.kt:755–765). NEW: PIP_BOY joins
    /// BOTTOM_TERMINAL (background α0.88); STARGATE_COMMAND
    /// (surfaceContainerLow α0.88); LIQUID_GLASS
    /// (surfaceContainerHigh α0.78). The active background is
    /// the accent itself (`hudChipColors`, active branch).
    static func hudChipBackground(
        active: Bool,
        navChrome: NavChrome,
        scheme: LinkpointScheme,
        baseBackground: LinkpointRGB,
        reduceTransparency: Bool = false
    ) -> ChromeFill {
        if active { return ChromeFill(rgb: baseBackground, alpha: 1.0) }
        let base: ChromeFill
        switch navChrome {
        case .lcarsSplitFrame:
            base = ChromeFill(rgb: .black, alpha: 0.85)
        case .bottomTerminal, .pipBoy:
            base = ChromeFill(rgb: scheme.background, alpha: 0.88)
        case .stargateCommand:
            base = ChromeFill(rgb: scheme.surfaceContainerLow, alpha: 0.88)
        case .liquidGlass:
            base = ChromeFill(rgb: scheme.surfaceContainerHigh, alpha: 0.78)
        case .orbitalHud:
            base = ChromeFill(rgb: scheme.surfaceContainerHigh, alpha: 0.82)
        default:
            base = ChromeFill(rgb: scheme.surfaceContainerHigh, alpha: 0.86)
        }
        return reduceTransparency ? ChromeFill(rgb: base.rgb, alpha: 1.0) : base
    }

    /// Android `ThemedHudChip` border `when`
    /// (ThemedToolChrome.kt:766–778). NEW: PIP_BOY (1.5 pt,
    /// accent when active else accent α0.55); STARGATE_COMMAND
    /// (1.25 pt); LIQUID_GLASS (1 pt, onSurface α0.22 when
    /// inactive); M3_EXPRESSIVE (1 pt). `nil` only for
    /// TOP_PIVOT.
    static func hudChipBorder(
        navChrome: NavChrome,
        accent: LinkpointRGB,
        scheme: LinkpointScheme,
        active: Bool
    ) -> ChromeBorder? {
        switch navChrome {
        case .bottomTerminal, .cyberpunk:
            return ChromeBorder(width: 1, rgb: active ? accent : scheme.outlineVariant, alpha: 1.0)
        case .pipBoy:
            return ChromeBorder(width: 1.5, rgb: accent, alpha: active ? 1.0 : 0.55)
        case .stargateCommand:
            return ChromeBorder(width: 1.25, rgb: active ? accent : scheme.outlineVariant, alpha: 1.0)
        case .orbitalHud:
            return ChromeBorder(width: 1, rgb: active ? accent : scheme.outlineVariant, alpha: 1.0)
        case .liquidGlass:
            return ChromeBorder(width: 1, rgb: active ? accent : scheme.onSurface, alpha: active ? 1.0 : 0.22)
        case .m3Expressive, .frutigerAero, .macAqua, .skeuomorph:
            return ChromeBorder(width: 1, rgb: active ? accent : scheme.outlineVariant, alpha: 1.0)
        case .lcarsSplitFrame:
            return ChromeBorder(width: 1.5, rgb: accent, alpha: 1.0)
        case .leftRail, .bottomEditorial, .swissGrid, .brutalist:
            return ChromeBorder(width: 1, rgb: scheme.outlineVariant, alpha: 1.0)
        case .compactDock, .pspXmb:
            return ChromeBorder(width: 0.75, rgb: active ? accent : scheme.outlineVariant, alpha: 1.0)
        case .bottomDock:
            return ChromeBorder(width: 1, rgb: active ? accent : scheme.outlineVariant, alpha: 1.0)
        case .topPivot, .winampClassic, .win95Classic:
            // Classic-skin grouping per ShellChromePanelPolicy
            // (PR #122): retro chromes carry no panel border.
            return nil
        }
    }

    // MARK: HUD icon button geometry (shares HUD chip chrome tokens)

    /// Minimum touch target for icon-only 3D HUD buttons (48 pt floor).
    static let hudIconButtonMinSize: CGFloat = 48

    static func hudIconButtonColors(
        active: Bool,
        accent: LinkpointRGB,
        accentSlot: LinkpointTheme.LinkpointAccent,
        navChrome: NavChrome,
        scheme: LinkpointScheme,
        extra: LinkpointExtraColors
    ) -> ChromeColorPair {
        hudChipColors(
            active: active,
            accent: accent,
            accentSlot: accentSlot,
            navChrome: navChrome,
            scheme: scheme,
            extra: extra
        )
    }

    static func hudIconButtonCornerRadii(navChrome: NavChrome, pack: LayoutPack) -> ChromeCornerRadii {
        hudChipCornerRadii(navChrome: navChrome, pack: pack)
    }

    static func hudIconButtonBackground(
        active: Bool,
        navChrome: NavChrome,
        scheme: LinkpointScheme,
        baseBackground: LinkpointRGB,
        reduceTransparency: Bool = false
    ) -> ChromeFill {
        hudChipBackground(
            active: active,
            navChrome: navChrome,
            scheme: scheme,
            baseBackground: baseBackground,
            reduceTransparency: reduceTransparency
        )
    }

    static func hudIconButtonBorder(
        navChrome: NavChrome,
        accent: LinkpointRGB,
        scheme: LinkpointScheme,
        active: Bool
    ) -> ChromeBorder? {
        hudChipBorder(
            navChrome: navChrome,
            accent: accent,
            scheme: scheme,
            active: active
        )
    }

    // MARK: HUD icon button bevel rim (Android ce01e290)

    /// Android `shouldDrawHudIconButtonExplicitBorder`:
    /// every treatment draws the explicit border except
    /// frosted glass while glass effects are enabled.
    /// An unknown layout key resolves to no treatment
    /// on iOS and is not frosted, so it draws.
    static func shouldDrawHudIconButtonExplicitBorder(
        surfaceTreatment: SurfaceTreatment?,
        glassEnabled: Bool
    ) -> Bool {
        !(surfaceTreatment == .frosted && glassEnabled)
    }

    /// Android `resolveHudIconButtonTokens`: a recessed
    /// HUD icon button always draws its explicit border;
    /// otherwise the treatment rule above decides.
    static func hudIconButtonDrawExplicitBorder(
        recessed: Bool,
        surfaceTreatment: SurfaceTreatment?,
        glassEnabled: Bool
    ) -> Bool {
        recessed || shouldDrawHudIconButtonExplicitBorder(
            surfaceTreatment: surfaceTreatment,
            glassEnabled: glassEnabled
        )
    }

    /// Android movement-pad hide button (ce01e290): its
    /// explicit border needs recessed colours as well,
    /// so the bevel rim is only suppressed then.
    static func hidePadButtonDrawExplicitBorder(
        drawExplicitBorder: Bool,
        hasRecessedColors: Bool
    ) -> Bool {
        drawExplicitBorder && hasRecessedColors
    }

    /// The skeuomorph tactile-bevel inputs Android
    /// ce01e290 forwards into `roundedTactileBevel`.
    struct HudIconButtonBevelState: Equatable {
        /// Depressed while active or pressed.
        let raised: Bool
        /// Suppressed when an explicit border already
        /// rims the button, so the rim is never doubled.
        let drawRim: Bool
        let enabled: Bool
    }

    /// Android `ThemedHudIconButton` forwarding:
    /// `active` depresses the bevel and the explicit
    /// border suppresses the duplicate bevel rim.
    /// Strafe and always-run toggles pass their live
    /// state as `active` at the host call site.
    static func hudIconButtonBevelState(
        active: Bool,
        isPressed: Bool = false,
        enabled: Bool = true,
        drawExplicitBorder: Bool
    ) -> HudIconButtonBevelState {
        HudIconButtonBevelState(
            raised: !active && !isPressed,
            drawRim: !drawExplicitBorder,
            enabled: enabled
        )
    }

    /// Android `ThemedFilledTonalIconButton` defaults
    /// (ce01e290): inactive, rim drawn, enabled; an
    /// explicit `drawBevelRim: false` suppresses it.
    // MARK: Top-bar button bevel (Android fc961073)

    /// Which chrome a top-bar toggle button wears.
    /// Android Root voice button and AccessibleControls
    /// master-mute button share one `when`: retro bevel
    /// first, then skeuomorph tactile bevel, else the
    /// themed border. The two bevels never both apply
    /// (win95/winamp vs skeuomorph packs), but the
    /// order is pinned as Android writes it.
    enum TopBarButtonChrome: Equatable {
        case retroBevel
        case skeuomorphBevel
        case themedBorder
    }

    /// Skeuomorph-branch inputs Android fc961073
    /// forwards into `roundedTactileBevel` for the
    /// top-bar voice / master-mute buttons. Unlike
    /// the HUD icon button above, no explicit border
    /// is drawn in this branch, so the bevel rim is
    /// always drawn (rim colour is the button's
    /// border colour, supplied by the host).
    struct TopBarButtonBevelState: Equatable {
        let chrome: TopBarButtonChrome
        /// `cornerSmall` floored at 8.
        let cornerRadius: Double
        /// Depressed while selected/checked (voice
        /// live, audio muted) or pressed. Android
        /// only samples pressed state under
        /// skeuomorph, so a stray pressed flag on
        /// other chrome never depresses.
        let raised: Bool
        let drawRim: Bool
    }

    static func topBarButtonBevelState(
        forLayoutKey key: String?,
        selectedOrChecked: Bool,
        isPressed: Bool = false,
        cornerSmall: Double
    ) -> TopBarButtonBevelState {
        let chrome: TopBarButtonChrome
        if SurfaceChromePolicy.usesRetroBevelChrome(
            forLayoutKey: key
        ) {
            chrome = .retroBevel
        } else if SurfaceChromePolicy
            .usesSkeuomorphTactileBevel(forLayoutKey: key)
        {
            chrome = .skeuomorphBevel
        } else {
            chrome = .themedBorder
        }
        let pressed = chrome == .skeuomorphBevel && isPressed
        return TopBarButtonBevelState(
            chrome: chrome,
            cornerRadius: max(cornerSmall, 8),
            raised: !selectedOrChecked && !pressed,
            drawRim: chrome == .skeuomorphBevel
        )
    }

    /// Host wiring for the top-bar bevel (c1054): the
    /// skeuomorph branch draws its bevel rim instead of
    /// an explicit border (never both, so the rim is
    /// not doubled); retro and themed-border chrome
    /// keep the explicit themed border and no rim.
    struct TopBarButtonHostPlan: Equatable {
        let bevel: TopBarButtonBevelState
        let drawExplicitBorder: Bool
    }

    static func topBarButtonHostPlan(
        forLayoutKey key: String?,
        selectedOrChecked: Bool,
        isPressed: Bool = false,
        cornerSmall: Double
    ) -> TopBarButtonHostPlan {
        let bevel = topBarButtonBevelState(
            forLayoutKey: key,
            selectedOrChecked: selectedOrChecked,
            isPressed: isPressed,
            cornerSmall: cornerSmall
        )
        return TopBarButtonHostPlan(
            bevel: bevel,
            drawExplicitBorder: bevel.chrome != .skeuomorphBevel
        )
    }

    static func filledTonalIconButtonBevelState(
        active: Bool = false,
        isPressed: Bool = false,
        enabled: Bool = true,
        drawBevelRim: Bool = true
    ) -> HudIconButtonBevelState {
        HudIconButtonBevelState(
            raised: !active && !isPressed,
            drawRim: drawBevelRim,
            enabled: enabled
        )
    }
}

// MARK: - Theme helpers

extension LinkpointTheme {
    /// The RGB for an accent slot — the colour side of
    /// `onColor(for:)`. Primary and custom fall back to
    /// `primary`, exactly as Android's `activeAccentForeground`
    /// prefers `onPrimary` for those slots.
    func accentRGB(for slot: LinkpointTheme.LinkpointAccent) -> LinkpointRGB {
        switch slot {
        case .primary, .custom: return scheme.primary
        case .secondary: return scheme.secondary
        case .tertiary: return scheme.tertiary
        case .error: return scheme.error
        case .ok: return extra.ok
        case .warn: return extra.warn
        case .info: return extra.info
        case .badge: return extra.badge
        }
    }
}

// MARK: - Views

/// Shared theme-aware tool chrome: every floating panel,
/// drawer, sheet, pill, and HUD widget adapts natively to all
/// 12 Linkpoint Layout Packs and all Ktheme palettes without a
/// single hardcoded colour.
///
/// Font mapping (Android → SwiftUI): labelLarge → `.callout`,
/// labelMedium → `.subheadline`, labelSmall → `.caption`,
/// titleSmall → `.subheadline`, titleMedium → `.headline`,
/// titleLarge → `.title2`, headlineSmall → `.title3`,
/// bodyMedium → `.body`. Letter-spacing values are the
/// hardcoded tracking from the Kotlin headers (1.6 / 1.4 /
/// 1.1 / 1.2 sp); only `ThemedSectionTitle` uses the pack's
/// `headerLetterSpacing`.
///
/// `headerActions` (Android's optional header slot) is NOT
/// ported: no call site in scope passes one (D348-11).
/// The panel is unmounted by its host — it owns no session.
struct ThemedToolPanel<HeaderActions: View, Content: View>: View {
    @Environment(\.locale) private var locale
    var title: String
    var subtitle: String?
    var accentSlot: LinkpointTheme.LinkpointAccent = .primary
    var overflowActions: [ReflowOverflowAction] = []
    var onOverflowAction: ((String) -> Void)?
    var scrollableBody: Bool = false
    var hasNestedVerticalScroller: Bool = false
    var onClose: (() -> Void)?
    var closeTestTag: String?
    var showBody: Bool = true
    @ViewBuilder var headerActions: HeaderActions
    @ViewBuilder var content: Content

    init(
        title: String,
        subtitle: String? = nil,
        accentSlot: LinkpointTheme.LinkpointAccent = .primary,
        overflowActions: [ReflowOverflowAction] = [],
        onOverflowAction: ((String) -> Void)? = nil,
        scrollableBody: Bool = false,
        hasNestedVerticalScroller: Bool = false,
        onClose: (() -> Void)? = nil,
        closeTestTag: String? = nil,
        showBody: Bool = true,
        @ViewBuilder headerActions: () -> HeaderActions,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.subtitle = subtitle
        self.accentSlot = accentSlot
        self.overflowActions = overflowActions
        self.onOverflowAction = onOverflowAction
        self.scrollableBody = scrollableBody
        self.hasNestedVerticalScroller = hasNestedVerticalScroller
        self.onClose = onClose
        self.closeTestTag = closeTestTag
        self.showBody = showBody
        self.headerActions = headerActions()
        self.content = content()
    }

    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointHighContrast) private var highContrast
    @Environment(\.linkpointColourblindPreset) private var colourblindPreset
    @Environment(\.linkpointReduceTransparency) private var reduceTransparency
    @Environment(\.linkpointTextScale) private var textScale
    @State private var measuredWidth: CGFloat = 0
    @FocusState private var isHeaderFocused: Bool
    @AccessibilityFocusState private var isHeaderAccessibilityFocused: Bool

    private var pack: LayoutPack { theme.layout }
    private var scheme: LinkpointScheme { theme.scheme }
    private var accent: LinkpointRGB { theme.accentRGB(for: accentSlot) }

    private var header: ChromeColorPair {
        ThemedToolChromeGeometry.panelHeaderColors(
            navChrome: pack.navChrome, accent: accent, accentSlot: accentSlot,
            scheme: scheme, extra: theme.extra
        )
    }

    private var fill: ChromeFill {
        ThemedToolChromeGeometry.panelContainerFill(
            navChrome: pack.navChrome,
            scheme: scheme,
            reduceTransparency: reduceTransparency || !theme.glassEffectsEnabled
        )
    }

    private var border: ChromeBorder? {
        ThemedToolChromeGeometry.panelBorder(navChrome: pack.navChrome, accent: accent, scheme: scheme)
    }

    private var radii: ChromeCornerRadii {
        ThemedToolChromeGeometry.panelCornerRadii(navChrome: pack.navChrome, pack: pack)
    }

    private var panelChromeStyle: PanelChromeStyle {
        ShellChromePanelPolicy.panelChromeStyle(navChrome: pack.navChrome)
    }

    var body: some View {
        let shape = radii.shape()
        Group {
            switch pack.navChrome {
            case .lcarsSplitFrame: lcarsBranch
            case .bottomTerminal, .pipBoy, .brutalist, .cyberpunk: terminalBranch
            case .topPivot: topPivotBranch
            case .leftRail, .swissGrid: leftRailBranch
            case .bottomEditorial: editorialBranch
            case .orbitalHud: orbitalBranch
            case .compactDock: compactDockBranch
            case .stargateCommand: stargateBranch
            case .bottomDock, .liquidGlass, .m3Expressive,
                 .winampClassic, .win95Classic, .frutigerAero,
                 .pspXmb, .macAqua, .skeuomorph: dockBranch
                // Classic skins take the generic dock layout for now;
                // header colours/fill/border/radii above are already
                // per-chrome. Dedicated classic branches ride the
                // queued Android LookResolver migration.
            }
        }
        .background {
            GeometryReader { proxy in
                Color.clear
                    .onAppear { measuredWidth = proxy.size.width }
                    .onChange(of: proxy.size.width) { _, width in
                        measuredWidth = width
                    }
            }
        }
        .background(fill.color, in: shape)
        .overlay {
            if let border {
                shape.stroke(border.color, lineWidth: border.width)
            }
        }
        .clipShape(shape)
        .shadow(
            color: .black.opacity(0.18),
            radius: ThemedToolChromeGeometry.panelIsElevated(navChrome: pack.navChrome) ? 8 : 0,
            x: 0, y: 4
        )
        .onAppear {
            isHeaderAccessibilityFocused = true
        }
    }

    // MARK: Header pieces

    /// Header action strip driven by `ReflowOverflowPolicy`: keeps primary
    /// actions inline and collapses secondary actions into an overflow Menu
    /// on compact widths or large Dynamic Type scales (44pt touch floor).
    @ViewBuilder
    private func headerActionControls(tint: Color) -> some View {
        if !overflowActions.isEmpty {
            let collapsed = ReflowOverflowPolicy.shouldCollapseHeaderActions(
                availableWidth: Double(measuredWidth),
                textScale: Double(textScale)
            )
            let partition = ReflowOverflowPolicy.partition(overflowActions, collapsed: collapsed)
            HStack(spacing: theme.spacing(.micro)) {
                ForEach(partition.inline, id: \.identifier) { action in
                    Button(role: action.isDestructive ? .destructive : nil) {
                        onOverflowAction?(action.identifier)
                    } label: {
                        Text(LocalizedStringKey(action.titleKey))
                            .linkpointFont(.caption)
                            .foregroundStyle(
                                action.isDestructive
                                    ? theme.statusColor(.error, colourblindPreset: colourblindPreset, highContrast: highContrast)
                                    : tint
                            )
                            .linkpointPadding(.horizontal, .cozy)
                            .frame(minWidth: ReflowOverflowPolicy.minTouchTarget,
                                   minHeight: ReflowOverflowPolicy.minTouchTarget)
                    }
                    .buttonStyle(LinkpointFocusableButtonStyle())
                    .disabled(!action.isEnabled)
                    .accessibilityIdentifier(action.identifier)
                }
                if partition.showsOverflowTrigger {
                    Menu {
                        ForEach(partition.overflow, id: \.identifier) { action in
                            Button(role: action.isDestructive ? .destructive : nil) {
                                onOverflowAction?(action.identifier)
                            } label: {
                                Text(LocalizedStringKey(action.titleKey))
                            }
                            .disabled(!action.isEnabled)
                            .accessibilityIdentifier(action.identifier)
                        }
                    } label: {
                        Image(systemName: LinkpointIcons.Action.moreVertical.systemName)
                            .linkpointFont(18)
                            .foregroundStyle(tint)
                            .frame(minWidth: ReflowOverflowPolicy.minTouchTarget,
                                   minHeight: ReflowOverflowPolicy.minTouchTarget)
                    }
                    .accessibilityLabel(L10n.Shell.Ui.moreActions.key)
                    .accessibilityIdentifier("tool_panel_overflow_menu")
                }
            }
        }
    }

    /// The 48 pt close button, testTag `tool_panel_close`
    /// (Android: `tool_panel_close`, 48 dp min). `tint` is the
    /// per-branch close colour from the Kotlin.
    private func closeButton(tint: Color) -> some View {
        HStack(spacing: theme.spacing(.micro)) {
            headerActionControls(tint: tint)
            if let onClose {
                let minTarget = max(48, CGFloat(panelChromeStyle.closeTouchTarget))
                Button(action: onClose) {
                    Image(systemName: LinkpointIcons.Action.close.systemName)
                        .linkpointFont(CGFloat(panelChromeStyle.closeIconSize ?? 18))
                        .foregroundStyle(tint)
                }
                .frame(minWidth: minTarget, minHeight: minTarget)
                // Session 2064: bevel host call site
                // (floater caption button, Android
                // af6aef2a). Raised with rim, always
                // enabled (close is never disabled);
                // the s2063 gate makes this a no-op off
                // the skeuomorph pack, so other packs'
                // caption chrome is unchanged. Overlay
                // is decorative: hit testing and the
                // VoiceOver label/identifier below are
                // untouched, 48 pt target preserved.
                .skeuomorphBevelHost(
                    surface: .floaterCaptionButton,
                    raised: true,
                    drawRim: true,
                    enabled: true,
                    cornerRadius: pack.cornerSmall)
                .accessibilityIdentifier(closeTestTag ?? PanelChromeStyle.closeIdentifier)
                .accessibilityLabel(L10n.Shell.Ui.close.formatted(in: locale, ["v1": "\(title)"]))
            }
        }
    }

    private func titleText(_ text: String, style: LinkpointTextStyle, weight: Font.Weight = .regular, tracking: CGFloat = 0) -> some View {
        let headerFocused = FocusRingPolicy.resolvedHeaderFocus(
            keyboardFocused: isHeaderFocused,
            accessibilityFocused: isHeaderAccessibilityFocused
        )
        return Text(text)
            .linkpointFont(style)
            .fontWeight(weight)
            .tracking(tracking)
            .foregroundStyle(header.foreground.color)
            .lineLimit(ReflowOverflowPolicy.titleLineLimit)
            .focusable()
            .focusEffectDisabled()
            .focused($isHeaderFocused)
            .accessibilityFocused($isHeaderAccessibilityFocused)
            .linkpointFocusableHeader(
                isFocused: headerFocused,
                shape: RoundedRectangle(
                    cornerRadius: FocusRingPolicy.headerFocusCornerRadius(
                        layoutCornerSmall: pack.cornerSmall
                    )
                )
            )
    }

    private func subtitleText(_ text: String, style: LinkpointTextStyle = .caption, color: Color? = nil, uppercase: Bool = false) -> some View {
        Text(uppercase ? text.uppercased() : text)
            .linkpointFont(style)
            .foregroundStyle(color ?? scheme.onSurfaceVariant.color)
            .lineLimit(ReflowOverflowPolicy.summaryLineLimit)
    }

    /// The content column every branch ends in (padding /
    /// spacing are the branch's own, from the Kotlin).
    @ViewBuilder
    private func contentColumn(horizontal: CGFloat, vertical: CGFloat, spacing: CGFloat) -> some View {
        let scrollPlan = ReflowOverflowPolicy.panelScrollPlan(
            scrollableBody: scrollableBody,
            hasNestedVerticalScroller: hasNestedVerticalScroller,
            hasHorizontalStrip: false
        )
        let column = VStack(alignment: .leading, spacing: spacing) {
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, horizontal)
        .padding(.vertical, vertical)

        if scrollPlan == .singleVertical || scrollPlan == .flattenNested {
            ScrollView(.vertical) {
                column
            }
        } else {
            column
        }
    }

    // MARK: Branches (one per Android `when` arm)

    /// LCARS: elbow spine + top sweep bar. Spine weights
    /// 1.4 / 0.6 / 0.8 over the column height (minus 6 pt
    /// spacing), topStart radius 20 on the accent block,
    /// bottomStart 20 on the tertiary block.
    private var lcarsBranch: some View {
        HStack(spacing: theme.spacing(.none)) {
            GeometryReader { proxy in
                let total = max(proxy.size.height - 6, 0)
                VStack(spacing: theme.spacing(.micro)) {
                    UnevenRoundedRectangle(topLeadingRadius: 20, bottomLeadingRadius: 0, bottomTrailingRadius: 0, topTrailingRadius: 0)
                        .fill(accent.color)
                        .frame(height: total * 1.4 / 2.8)
                    Rectangle()
                        .fill(scheme.secondary.color)
                        .frame(height: total * 0.6 / 2.8)
                    UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: 20, bottomTrailingRadius: 0, topTrailingRadius: 0)
                        .fill(scheme.tertiary.color)
                        .frame(height: total * 0.8 / 2.8)
                }
                .linkpointPadding(.vertical, .micro)
            }
            .frame(width: 14)
            VStack(alignment: .leading, spacing: theme.spacing(.none)) {
                HStack {
                    // T-6: the LCARS title is uppercased AT RENDER
                    // TIME by the branch itself (`title.uppercase()`),
                    // not via the pack flag — the two must not be
                    // conflated.
                    titleText(title.uppercased(), style: .callout, weight: .bold, tracking: 1.6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    headerActions
                    closeButton(tint: header.foreground.color)
                }
                .linkpointPadding(.horizontal, .regular)
                .linkpointPadding(.vertical, .compact)
                .background(accent.color)
                if showBody {
                    if let subtitle {
                        subtitleText(subtitle.uppercased(), style: .caption, color: scheme.secondary.color)
                            .tracking(1.2)
                            .linkpointPadding(.horizontal, .regular)
                            .linkpointPadding(.vertical, .micro)
                    }
                    contentColumn(horizontal: 12, vertical: 12, spacing: 8)
                }
            }
        }
    }

    /// BOTTOM_TERMINAL + PIP_BOY: "[ TITLE ]" on an accent
    /// wash, divider, "// subtitle". PIP_BOY adds the 2 pt
    /// accent strip on top (the only difference between the
    /// two arms).
    private var terminalBranch: some View {
        VStack(alignment: .leading, spacing: theme.spacing(.none)) {
            if pack.navChrome == .pipBoy {
                Rectangle()
                    .fill(accent.color)
                    .frame(height: 2)
            }
            HStack {
                // T-6: "[ TITLE ]" uppercases at render time
                // (`"[ ${title.uppercase()} ]"`), not via the pack flag.
                titleText("[ \(title.uppercased()) ]", style: .callout, tracking: 1.1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                headerActions
                closeButton(tint: header.foreground.color)
            }
            .linkpointPadding(.horizontal, .regular)
            .linkpointPadding(.vertical, .compact)
            .background(accent.color.opacity(0.14))
            if showBody {
                Divider()
                    .background(accent.color.opacity(0.5))
                if let subtitle {
                    subtitleText("// \(subtitle)")
                        .linkpointPadding(.horizontal, .regular)
                        .linkpointPadding(.vertical, .micro)
                }
                contentColumn(horizontal: 10, vertical: 10, spacing: 8)
            }
        }
    }

    /// TOP_PIVOT (Metro): flat tile, 4 pt accent strip,
    /// lowercase light oversized title. The subtitle colour is
    /// the accent contrast-checked against the surface.
    private var topPivotBranch: some View {
        VStack(alignment: .leading, spacing: theme.spacing(.none)) {
            Rectangle()
                .fill(accent.color)
                .frame(height: 4)
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: theme.spacing(.none)) {
                    titleText(title.lowercased(), style: .title3, weight: .light)
                    if let subtitle {
                        subtitleText(
                            subtitle,
                            color: ColorContrast.ensureMinContrast(fg: accent, bg: scheme.surface).color
                        )
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                headerActions
                closeButton(tint: header.foreground.color)
            }
            .linkpointPadding(.leading, .comfortable)
            .linkpointPadding(.trailing, .compact)
            .linkpointPadding(.top, .regular)
            .linkpointPadding(.bottom, .micro)
            if showBody {
                contentColumn(horizontal: 14, vertical: 10, spacing: 10)
            }
        }
    }

    /// LEFT_RAIL (Art Deco): 3 pt accent rule + tracked
    /// uppercase header. The close button tints
    /// onSurfaceVariant, as in the Kotlin.
    private var leftRailBranch: some View {
        HStack(spacing: theme.spacing(.none)) {
            Rectangle()
                .fill(accent.color)
                .frame(width: 3)
            VStack(alignment: .leading, spacing: theme.spacing(.none)) {
                HStack {
                    VStack(alignment: .leading, spacing: theme.spacing(.none)) {
                        // T-6: uppercased at render time by the branch.
                        titleText(title.uppercased(), style: .callout, tracking: 1.4)
                        if let subtitle {
                            subtitleText(subtitle)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    headerActions
                    closeButton(tint: scheme.onSurfaceVariant.color)
                }
                .linkpointPadding(.leading, .regular)
                .linkpointPadding(.trailing, .compact)
                .linkpointPadding(.top, .cozy)
                .linkpointPadding(.bottom, .compact)
                if showBody {
                    Divider()
                        .background(scheme.outlineVariant.color)
                    contentColumn(horizontal: 12, vertical: 12, spacing: 8)
                }
            }
        }
    }

    /// BOTTOM_EDITORIAL (Press): titleLarge masthead + double
    /// hairline rule (1.5 pt onSurface α0.7, then 2 pt gap,
    /// then 0.5 pt outlineVariant). The Kotlin comment says
    /// "serif masthead" but sets no serif typeface in code —
    /// no serif font is applied here either.
    private var editorialBranch: some View {
        VStack(alignment: .leading, spacing: theme.spacing(.none)) {
            HStack {
                VStack(alignment: .leading, spacing: theme.spacing(.none)) {
                    titleText(title, style: .title2)
                    if let subtitle {
                        subtitleText(subtitle)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                headerActions
                closeButton(tint: header.foreground.color)
            }
            .linkpointPadding(.leading, .comfortable)
            .linkpointPadding(.trailing, .compact)
            .linkpointPadding(.top, .regular)
            .linkpointPadding(.bottom, .compact)
            if showBody {
                Divider()
                    .background(scheme.onSurface.color.opacity(0.7))
                    .frame(height: 1.5)
                Spacer()
                    .frame(height: 2)
                Divider()
                    .background(scheme.outlineVariant.color)
                    .frame(height: 0.5)
                contentColumn(horizontal: 14, vertical: 14, spacing: 10)
            }
        }
    }

    /// ORBITAL_HUD: glowing orbital dot + tracked uppercase
    /// title. The subtitle / close tint is the accent
    /// contrast-checked against the blended header bg.
    private var orbitalBranch: some View {
        let orbitalHeaderBg = ColorContrast.blend(scheme.surfaceContainerHigh, accent, fraction: 0.10)
        let orbitalAccentFg = ColorContrast.ensureMinContrast(fg: accent, bg: orbitalHeaderBg)
        return VStack(alignment: .leading, spacing: theme.spacing(.none)) {
            HStack(spacing: theme.spacing(.cozy)) {
                Circle()
                    .fill(accent.color)
                    .frame(width: 10, height: 10)
                VStack(alignment: .leading, spacing: theme.spacing(.none)) {
                    // T-6: uppercased at render time by the branch.
                    titleText(title.uppercased(), style: .subheadline, tracking: 1.1)
                    if let subtitle {
                        subtitleText(subtitle, color: orbitalAccentFg.color)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                headerActions
                closeButton(tint: orbitalAccentFg.color)
            }
            .linkpointPadding(.leading, .comfortable)
            .linkpointPadding(.trailing, .cozy)
            .linkpointPadding(.top, .regular)
            .linkpointPadding(.bottom, .cozy)
            .background(accent.color.opacity(0.10))
            if showBody {
                Divider()
                    .background(accent.color.opacity(0.35))
                contentColumn(horizontal: 14, vertical: 14, spacing: 10)
            }
        }
    }

    /// COMPACT_DOCK: tight spatial header for maximum canvas
    /// visibility. Close button tints onSurfaceVariant.
    private var compactDockBranch: some View {
        VStack(alignment: .leading, spacing: theme.spacing(.none)) {
            HStack {
                VStack(alignment: .leading, spacing: theme.spacing(.none)) {
                    titleText(title, style: .subheadline)
                    if let subtitle {
                        subtitleText(subtitle)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                headerActions
                closeButton(tint: scheme.onSurfaceVariant.color)
            }
            .linkpointPadding(.leading, .regular)
            .linkpointPadding(.trailing, .compact)
            .linkpointPadding(.top, .cozy)
            .linkpointPadding(.bottom, .compact)
            if showBody {
                Divider()
                    .background(scheme.outlineVariant.color.opacity(0.45))
                contentColumn(horizontal: 10, vertical: 10, spacing: 8)
            }
        }
    }

    /// STARGATE_COMMAND: angular chevron header band — 14×6
    /// accent block, bold tracked uppercase title, 1.25 pt
    /// divider at accent α0.55. Subtitle is uppercased.
    private var stargateBranch: some View {
        VStack(alignment: .leading, spacing: theme.spacing(.none)) {
            HStack(spacing: theme.spacing(.cozy)) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(accent.color)
                    .frame(width: 14, height: 6)
                VStack(alignment: .leading, spacing: theme.spacing(.none)) {
                    // T-6: title AND subtitle uppercase at render
                    // time by the branch (`title.uppercase()` /
                    // `subtitle.uppercase()`), not via the pack flag.
                    titleText(title.uppercased(), style: .callout, weight: .bold, tracking: 1.4)
                    if let subtitle {
                        subtitleText(subtitle, uppercase: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                headerActions
                closeButton(tint: header.foreground.color)
            }
            .linkpointPadding(.leading, .regular)
            .linkpointPadding(.trailing, .compact)
            .linkpointPadding(.top, .cozy)
            .linkpointPadding(.bottom, .compact)
            .background(accent.color.opacity(0.14))
            if showBody {
                Divider()
                    .background(accent.color.opacity(0.55))
                    .frame(height: 1.25)
                contentColumn(horizontal: 12, vertical: 12, spacing: 8)
            }
        }
    }

    /// BOTTOM_DOCK / LIQUID_GLASS / M3_EXPRESSIVE: sculpted
    /// rounded card with a crisp header. M3_EXPRESSIVE adds
    /// the 4×22 accent bar + 10 pt spacer and a bold title —
    /// the only differences between the three arms.
    private var dockBranch: some View {
        VStack(alignment: .leading, spacing: theme.spacing(.none)) {
            HStack {
                if pack.navChrome == .m3Expressive {
                    Capsule()
                        .fill(accent.color)
                        .frame(width: 4, height: 22)
                    Spacer()
                        .frame(width: 10)
                }
                VStack(alignment: .leading, spacing: theme.spacing(.none)) {
                    titleText(
                        title,
                        style: .headline,
                        weight: pack.navChrome == .m3Expressive ? .bold : .regular
                    )
                    if let subtitle {
                        subtitleText(subtitle)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                headerActions
                closeButton(tint: scheme.onSurfaceVariant.color)
            }
            .linkpointPadding(.leading, .relaxed)
            .linkpointPadding(.trailing, .cozy)
            .linkpointPadding(.top, .regular)
            .linkpointPadding(.bottom, .cozy)
            if showBody {
                Divider()
                    .background(scheme.outlineVariant.color.opacity(0.45))
                contentColumn(horizontal: 14, vertical: 14, spacing: 10)
            }
        }
    }
}

extension ThemedToolPanel where HeaderActions == EmptyView {
    init(
        title: String,
        subtitle: String? = nil,
        accentSlot: LinkpointTheme.LinkpointAccent = .primary,
        overflowActions: [ReflowOverflowAction] = [],
        onOverflowAction: ((String) -> Void)? = nil,
        scrollableBody: Bool = false,
        hasNestedVerticalScroller: Bool = false,
        onClose: (() -> Void)? = nil,
        closeTestTag: String? = nil,
        showBody: Bool = true,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.subtitle = subtitle
        self.accentSlot = accentSlot
        self.overflowActions = overflowActions
        self.onOverflowAction = onOverflowAction
        self.scrollableBody = scrollableBody
        self.hasNestedVerticalScroller = hasNestedVerticalScroller
        self.onClose = onClose
        self.closeTestTag = closeTestTag
        self.showBody = showBody
        self.headerActions = EmptyView()
        self.content = content()
    }
}

// MARK: - ThemedHudChipLabel

/// Visual label for a theme-adapted HUD chip (reused by `ThemedHudChip`
/// and SwiftUI `Menu` labels such as the worn-HUD selector) so every chip
/// and menu button shares identical `ThemedToolChromeGeometry` colors,
/// borders, and corner radii.
struct ThemedHudChipLabel: View {
    var label: String
    var subtitle: String?
    var systemImage: String?
    var active: Bool = false
    var accentSlot: LinkpointTheme.LinkpointAccent = .primary
    var minHeight: CGFloat = AccessibleControlsDefaults.minControlRowHeight
    var minWidth: CGFloat = AccessibleControlsDefaults.minControlRowHeight
    var badgePlan: SplitCockpitHeaderPolicy.BadgePlan?

    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointReduceTransparency) private var reduceTransparency

    private var pack: LayoutPack { theme.layout }
    private var scheme: LinkpointScheme { theme.scheme }
    private var accent: LinkpointRGB { theme.accentRGB(for: accentSlot) }

    var body: some View {
        let colors = ThemedToolChromeGeometry.hudChipColors(
            active: active, accent: accent, accentSlot: accentSlot,
            navChrome: pack.navChrome, scheme: scheme, extra: theme.extra
        )
        let bg = ThemedToolChromeGeometry.hudChipBackground(
            active: active, navChrome: pack.navChrome, scheme: scheme,
            baseBackground: colors.background,
            reduceTransparency: reduceTransparency || !theme.glassEffectsEnabled
        )
        let subtitleForeground = ThemedToolChromeGeometry
            .hudChipSubtitleForeground(colors: colors)
        let radii = ThemedToolChromeGeometry.hudChipCornerRadii(navChrome: pack.navChrome, pack: pack)
        let shape = radii.shape()
        let border = ThemedToolChromeGeometry.hudChipBorder(
            navChrome: pack.navChrome, accent: accent, scheme: scheme, active: active
        )
        let displayLabel = pack.uppercaseHeaders ? label.uppercased() : label
        HStack(spacing: theme.spacing(.compact)) {
            if let systemImage {
                Image(systemName: systemImage)
                    .linkpointFont(16)
                    .foregroundStyle(colors.foreground.color)
            }
            VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
                Text(displayLabel)
                    .linkpointFont(.callout)
                    .fontWeight(active || pack.navChrome == .lcarsSplitFrame ? .bold : .semibold)
                    .tracking(pack.uppercaseHeaders ? 0.9 : 0)
                    .foregroundStyle(colors.foreground.color)
                    .lineLimit(1)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .linkpointFont(.caption2)
                        .foregroundStyle(subtitleForeground.color)
                        .lineLimit(1)
                }
            }
            if let badge = badgePlan,
               SplitCockpitHeaderPolicy.chipHasTrailingBadge(badge),
               let badgeLabel = badge.label {
                let badgeBg = badge.usesSelectedColors
                    ? scheme.primary.color
                    : scheme.primaryContainer.color
                let badgeFg = badge.usesSelectedColors
                    ? scheme.onPrimary.color
                    : scheme.onPrimaryContainer.color
                Text(badgeLabel)
                    .linkpointFont(.caption2, weight: .bold)
                    .foregroundStyle(badgeFg)
                    .padding(.horizontal, CGFloat(badge.horizontalPadding))
                    .padding(.vertical, CGFloat(badge.verticalPadding))
                    .frame(
                        minWidth: CGFloat(badge.minSize),
                        minHeight: CGFloat(badge.minSize)
                    )
                    .background(badgeBg, in: Capsule())
                    .accessibilityIdentifier(badge.identifier)
                    .accessibilityHidden(badge.pillHiddenFromAccessibility)
            }
        }
        .linkpointPadding(.horizontal, .regular)
        .linkpointPadding(.vertical, .cozy)
        .frame(
            minWidth: AccessibleControlsDefaults.resolvedControlMinHeight(minWidth),
            minHeight: AccessibleControlsDefaults.resolvedControlMinHeight(minHeight)
        )
        .background(bg.color, in: shape)
        .overlay {
            if let border {
                shape.stroke(border.color, lineWidth: border.width)
            }
        }
        .clipShape(shape)
    }
}

// MARK: - ThemedHudChip

/// Theme-adapted compact action pill/tile for the 3D HUD
/// cockpit and toolbars — Android's `ThemedHudChip`.
///
/// The chip itself enforces the touch-target floor on both
/// axes (Android `1318afbb` moved its 48x48dp minimum into
/// `ThemedHudChip`); iOS parameters are 44x44pt (D90.1 HIG
/// floor, not 48dp), resolved in `ThemedHudChipLabel` so no
/// call site can shrink a chip below it.
/// The label uppercases when the pack does
/// (`uppercaseHeaders`); the haptic is iOS sensory feedback —
/// `.selection` for a selected/tab chip, a light impact
/// otherwise (D348-12; Android fires CHIP_TAP /
/// SELECTION_TICK through `rememberHapticPerformer`).
struct ThemedHudChip: View {
    var label: String
    var subtitle: String?
    var systemImage: String?
    var active: Bool = false
    var accentSlot: LinkpointTheme.LinkpointAccent = .primary
    /// When non-nil the chip is selectable (Android's
    /// `selected` param): the `isSelected` trait is set and
    /// the tap haptic is `.selection`.
    var selected: Bool?
    /// Optional trailing unread badge pill driven by
    /// `SplitCockpitHeaderPolicy.badgePlan`.
    var badgePlan: SplitCockpitHeaderPolicy.BadgePlan?
    var accessibilityId: String
    var accessibilityValue: String?
    var onTap: () -> Void

    @Environment(\.linkpointTheme) private var theme
    @State private var tapCount = 0

    private var isActive: Bool { selected ?? active }

    var body: some View {
        let shape = ThemedToolChromeGeometry.hudChipCornerRadii(
            navChrome: theme.layout.navChrome,
            pack: theme.layout
        ).shape()
        Button {
            tapCount += 1
            onTap()
        } label: {
            ThemedHudChipLabel(
                label: label,
                subtitle: subtitle,
                systemImage: systemImage,
                active: isActive,
                accentSlot: accentSlot,
                badgePlan: badgePlan
            )
        }
        .buttonStyle(LinkpointFocusableButtonStyle(shape: shape))
        .accessibilityIdentifier(accessibilityId)
        .accessibilityValue(accessibilityValue ?? badgePlan?.accessibilityValue ?? "")
        .accessibilityAddTraits(selected == nil ? [] : (isActive ? [.isSelected] : []))
        .gatedSensoryFeedback(
            selected == nil ? .impact(weight: .light) : .selection,
            trigger: tapCount
        )
    }
}

// MARK: - ThemedHudIconButton

/// Icon-only theme-adapted button for 3D HUD controls (zoom, hover
/// steppers, HUD scale, Zen toggle, movement-style toggle). Reuses
/// `ThemedToolChromeGeometry` colors, borders, and corner radii with
/// a 48 pt minimum touch target.
struct ThemedHudIconButton: View {
    var systemImage: String
    var accessibilityLabel: String
    var accessibilityId: String
    var accessibilityValue: String?
    var active: Bool = false
    var accentSlot: LinkpointTheme.LinkpointAccent = .primary
    var selected: Bool?
    var iconSize: CGFloat = 18
    var minSize: CGFloat = ThemedToolChromeGeometry.hudIconButtonMinSize
    var onTap: () -> Void

    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointReduceTransparency) private var reduceTransparency
    @State private var tapCount = 0

    private var pack: LayoutPack { theme.layout }
    private var scheme: LinkpointScheme { theme.scheme }
    private var accent: LinkpointRGB { theme.accentRGB(for: accentSlot) }
    private var isActive: Bool { selected ?? active }

    var body: some View {
        let colors = ThemedToolChromeGeometry.hudIconButtonColors(
            active: isActive, accent: accent, accentSlot: accentSlot,
            navChrome: pack.navChrome, scheme: scheme, extra: theme.extra
        )
        let bg = ThemedToolChromeGeometry.hudIconButtonBackground(
            active: isActive, navChrome: pack.navChrome, scheme: scheme,
            baseBackground: colors.background,
            reduceTransparency: reduceTransparency || !theme.glassEffectsEnabled
        )
        let radii = ThemedToolChromeGeometry.hudIconButtonCornerRadii(navChrome: pack.navChrome, pack: pack)
        let shape = radii.shape()
        let border = ThemedToolChromeGeometry.hudIconButtonBorder(
            navChrome: pack.navChrome, accent: accent, scheme: scheme, active: isActive
        )
        Button {
            tapCount += 1
            onTap()
        } label: {
            Image(systemName: systemImage)
                .linkpointFont(iconSize)
                .foregroundStyle(colors.foreground.color)
                .frame(minWidth: minSize, minHeight: minSize)
                .background(bg.color, in: shape)
                .overlay {
                    if let border {
                        shape.stroke(border.color, lineWidth: border.width)
                    }
                }
                .clipShape(shape)
        }
        .buttonStyle(LinkpointFocusableButtonStyle(shape: shape))
        .accessibilityLabel(accessibilityLabel)
        .accessibilityValue(accessibilityValue ?? "")
        .accessibilityIdentifier(accessibilityId)
        .accessibilityAddTraits(selected == nil ? [] : (isActive ? [.isSelected] : []))
        .gatedSensoryFeedback(
            selected == nil ? .impact(weight: .light) : .selection,
            trigger: tapCount
        )
    }
}

// MARK: - ThemedTopBarIconButton

/// Top-bar toggle icon button (voice-live / master-mute
/// class, Android fc961073 host wiring c1054). Touch
/// single-window iOS host: 48 pt target, selected trait
/// mirrors `selectedOrChecked`, press is sampled with a
/// zero-distance drag (WorldMovementPad precedent) so
/// the skeuomorph bevel depresses under the finger and
/// while selected. Layout key and `cornerSmall` come
/// from the live theme pack; no macOS chrome is copied.
struct ThemedTopBarIconButton: View {
    var systemImage: String
    var accessibilityLabel: String
    var accessibilityId: String
    var accessibilityValue: String?
    var selectedOrChecked: Bool = false
    var accentSlot: LinkpointTheme.LinkpointAccent = .primary
    var iconSize: CGFloat = 18
    var minSize: CGFloat = ThemedToolChromeGeometry.hudIconButtonMinSize
    var onTap: () -> Void

    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointReduceTransparency) private var reduceTransparency
    @State private var isPressed = false
    @State private var tapCount = 0

    var body: some View {
        let pack = theme.layout
        let scheme = theme.scheme
        let accent = theme.accentRGB(for: accentSlot)
        let plan = ThemedToolChromeGeometry.topBarButtonHostPlan(
            forLayoutKey: pack.key,
            selectedOrChecked: selectedOrChecked,
            isPressed: isPressed,
            cornerSmall: Double(pack.cornerSmall)
        )
        let colors = ThemedToolChromeGeometry.hudIconButtonColors(
            active: selectedOrChecked, accent: accent,
            accentSlot: accentSlot, navChrome: pack.navChrome,
            scheme: scheme, extra: theme.extra
        )
        let bg = ThemedToolChromeGeometry.hudIconButtonBackground(
            active: selectedOrChecked, navChrome: pack.navChrome,
            scheme: scheme, baseBackground: colors.background,
            reduceTransparency: reduceTransparency || !theme.glassEffectsEnabled
        )
        let shape = plan.bevel.chrome == .skeuomorphBevel
            ? ChromeCornerRadii.uniform(CGFloat(plan.bevel.cornerRadius)).shape()
            : ThemedToolChromeGeometry.hudIconButtonCornerRadii(
                navChrome: pack.navChrome, pack: pack).shape()
        let border = plan.drawExplicitBorder
            ? ThemedToolChromeGeometry.hudIconButtonBorder(
                navChrome: pack.navChrome, accent: accent,
                scheme: scheme, active: selectedOrChecked)
            : nil
        Button {
            tapCount += 1
            onTap()
        } label: {
            Image(systemName: systemImage)
                .linkpointFont(iconSize)
                .foregroundStyle(colors.foreground.color)
                .frame(minWidth: minSize, minHeight: minSize)
                .background(bg.color, in: shape)
                .overlay {
                    if let border {
                        shape.stroke(border.color, lineWidth: border.width)
                    } else if plan.bevel.drawRim {
                        shape.stroke(
                            scheme.outline.color,
                            lineWidth: plan.bevel.raised ? 1 : 2)
                    }
                }
                .clipShape(shape)
        }
        .buttonStyle(LinkpointFocusableButtonStyle(shape: shape))
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in isPressed = true }
                .onEnded { _ in isPressed = false }
        )
        .accessibilityLabel(accessibilityLabel)
        .accessibilityValue(accessibilityValue ?? "")
        .accessibilityIdentifier(accessibilityId)
        .accessibilityAddTraits(selectedOrChecked ? [.isSelected] : [])
        .gatedSensoryFeedback(.selection, trigger: tapCount)
    }
}

// MARK: - ThemedSectionTitle

/// Theme-adapted section divider label inside tool panels and
/// settings screens — Android's `ThemedSectionTitle`.
/// The per-chrome glyph is part of the contract: LCARS gets
/// an 18×8 secondary pill, ORBITAL_HUD a 10 pt primary dot,
/// LEFT_RAIL a 3×14 primary bar, BOTTOM_TERMINAL a ">"
/// prefix; BOTTOM_EDITORIAL gains a divider underneath.
/// New packs add no glyph of their own — they share the
/// default (plain tracked label, primary colour).
struct ThemedSectionTitle: View {
    var title: String

    @Environment(\.linkpointTheme) private var theme

    private var pack: LayoutPack { theme.layout }
    private var scheme: LinkpointScheme { theme.scheme }

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing(.none)) {
            HStack(spacing: theme.spacing(.cozy)) {
                switch pack.navChrome {
                case .lcarsSplitFrame:
                    Capsule()
                        .fill(scheme.secondary.color)
                        .frame(width: 18, height: 8)
                case .orbitalHud:
                    Circle()
                        .fill(scheme.primary.color)
                        .frame(width: 10, height: 10)
                case .leftRail:
                    Rectangle()
                        .fill(scheme.primary.color)
                        .frame(width: 3, height: 14)
                case .bottomTerminal:
                    DirectionalIcon(.chevronForward)
                        .linkpointFont(.callout)
                        .foregroundStyle(scheme.primary.color)
                        .accessibilityHidden(true)
                default:
                    EmptyView()
                }
                Text(theme.header(title))
                    .linkpointFont(.callout)
                    .tracking(pack.headerLetterSpacing)
                    .foregroundStyle(sectionColor)
            }
            if pack.navChrome == .bottomEditorial {
                Spacer()
                    .frame(height: 4)
                Divider()
                    .background(scheme.outlineVariant.color)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    /// LCARS → secondary, BOTTOM_TERMINAL → primary, else
    /// primary (Android's `when` has the same three arms).
    private var sectionColor: Color {
        switch pack.navChrome {
        case .lcarsSplitFrame: return scheme.secondary.color
        case .bottomTerminal: return scheme.primary.color
        default: return scheme.primary.color
        }
    }
}

/// Session 2054: Android af6aef2a + 348f248f (queued
/// skeuomorph bevel pair; Android head unchanged
/// 7d6bc1e3) -- enabled state forwarded to every
/// skeuomorph bevel modifier, and the Theme Studio
/// preview card gains the tactile bevel plus shadow
/// elevation. Android af6aef2a forwards `enabled`
/// at five call sites that previously defaulted it
/// true: floater caption button, desktop taskbar
/// toggle, segmented selector, themed surface and
/// the text-field well. The bevel palette
/// (resolveRoundedTactileBevelPalette) scales every
/// sheen/arc alpha by 0.38 when disabled, 1 when
/// enabled, with raised/sunken arms swapping
/// highlight and shadow. Android 348f248f: the
/// SKEUOMORPH_TACTILE preview card alone gets
/// roundedTactileBevel(cornerMedium, raised,
/// drawRim false) and shadowElevation equal to its
/// tonal elevation; other preview chromes keep
/// their existing modifier. iOS translation: pure
/// policy -- disabled is never conveyed by bevel
/// alpha alone (the host keeps its disabled
/// content colours and VoiceOver disabled trait),
/// and the 44 pt touch geometry is untouched.
enum SkeuomorphBevelEnabledPolicy {
    /// Android af6aef2a forwarding sites, in commit
    /// order.
    enum Surface: Equatable, CaseIterable {
        case floaterCaptionButton
        case desktopTaskbarToggle
        case segmentedSelector
        case themedSurface
        case textFieldWell
    }

    /// Bevel inputs after enabled forwarding: the
    /// caller's raised/rim verdicts pass through
    /// unchanged; only the palette alpha scale
    /// reacts to enabled.
    struct BevelState: Equatable {
        let surface: Surface
        let raised: Bool
        let drawRim: Bool
        let enabled: Bool
        let alphaScale: Double
        /// Mirror cycle 1142 (Android ec13f6c4 rim
        /// arm): high contrast forwarded to every
        /// forwarding surface, and the rim width the
        /// host strokes when `drawRim` is true.
        let highContrast: Bool
        let rimWidthPt: Double
    }

    /// Android ec13f6c4: the bevel rim is 1 dp
    /// normally; in high contrast it floors at
    /// `max(controlBorderWidth, 2 dp)` so the edge
    /// survives the suppressed sheen. Garbage
    /// control widths sanitise to the 2 pt floor,
    /// never below it.
    static func rimWidthPt(
        highContrast: Bool,
        controlBorderWidthPt: Double
    ) -> Double {
        let bevel = GeneratedDesignTokens.TactileBevel.self
        guard highContrast else { return bevel.normalRimWidthPt }
        let control = controlBorderWidthPt.isFinite
            ? max(controlBorderWidthPt, 0) : 0
        return max(control, bevel.highContrastRimWidthFloorPt)
    }

    static func bevelState(
        surface: Surface,
        raised: Bool,
        drawRim: Bool,
        enabled: Bool,
        highContrast: Bool = false,
        controlBorderWidthPt: Double = 1
    ) -> BevelState {
        let bevel = GeneratedDesignTokens.TactileBevel.self
        return BevelState(
            surface: surface,
            raised: raised,
            drawRim: drawRim,
            enabled: enabled,
            // Android ec13f6c4: HC alpha scale 0
            // wins over the disabled 0.38.
            alphaScale: highContrast
                ? bevel.highContrastAlphaScale
                : (enabled ? 1 : bevel.disabledAlphaScale),
            highContrast: highContrast,
            rimWidthPt: rimWidthPt(
                highContrast: highContrast,
                controlBorderWidthPt:
                    controlBorderWidthPt)
        )
    }

    /// Android resolveRoundedTactileBevelPalette
    /// alphas verbatim: raised puts highlight on
    /// top, sunken puts shadow on top; disabled
    /// scales all four by 0.38.
    struct PaletteAlphas: Equatable {
        let topSheen: Double
        let bottomSheen: Double
        let topArc: Double
        let bottomArc: Double
    }

    static func paletteAlphas(
        isLight: Bool,
        raised: Bool,
        enabled: Bool,
        highContrast: Bool = false
    ) -> PaletteAlphas {
        let bevel = GeneratedDesignTokens.TactileBevel.self
        // Android ec13f6c4: high contrast suppresses
        // decorative sheen/arcs entirely (alpha 0);
        // non-HC unchanged, incl. disabled 0.38.
        let scale = highContrast
            ? bevel.highContrastAlphaScale
            : (enabled ? 1.0 : bevel.disabledAlphaScale)
        if raised {
            return PaletteAlphas(
                topSheen: (isLight ? bevel.raisedLightTopSheen : bevel.raisedDarkTopSheen) * scale,
                bottomSheen: (isLight ? bevel.raisedLightBottomSheen : bevel.raisedDarkBottomSheen) * scale,
                topArc: (isLight ? bevel.raisedLightTopArc : bevel.raisedDarkTopArc) * scale,
                bottomArc: (isLight ? bevel.raisedLightBottomArc : bevel.raisedDarkBottomArc) * scale
            )
        }
        return PaletteAlphas(
            topSheen: (isLight ? bevel.sunkenLightTopSheen : bevel.sunkenDarkTopSheen) * scale,
            bottomSheen: (isLight ? bevel.sunkenLightBottomSheen : bevel.sunkenDarkBottomSheen) * scale,
            topArc: (isLight ? bevel.sunkenLightTopArc : bevel.sunkenDarkTopArc) * scale,
            bottomArc: (isLight ? bevel.sunkenLightBottomArc : bevel.sunkenDarkBottomArc) * scale
        )
    }

    /// Android 348f248f preview-card arm: only the
    /// skeuomorph tactile chrome bevels (raised,
    /// rimless, cornerMedium); shadow elevation
    /// equals tonal elevation for the card.
    struct PreviewCardBevel: Equatable {
        let appliesBevel: Bool
        let cornerRadiusPt: Double
        let raised: Bool
        let drawRim: Bool
        let shadowElevationPt: Double
    }

    private static func sanitised(_ value: Double) -> Double {
        value.isFinite ? max(value, 0) : 0
    }

    static func previewCardBevel(
        chrome: PreviewCardChrome?,
        cornerMediumPt: Double,
        cardElevationPt: Double
    ) -> PreviewCardBevel {
        let elevation = sanitised(cardElevationPt)
        guard chrome == .skeuomorphTactile else {
            return PreviewCardBevel(
                appliesBevel: false,
                cornerRadiusPt: 0,
                raised: false,
                drawRim: false,
                shadowElevationPt: elevation
            )
        }
        return PreviewCardBevel(
            appliesBevel: true,
            cornerRadiusPt: sanitised(cornerMediumPt),
            raised: true,
            drawRim: false,
            shadowElevationPt: elevation
        )
    }
}

// MARK: - Skeuomorph bevel five-site host (s2062)

/// Session 2062: host stroke adoption for the five
/// af6aef2a forwarding surfaces. The s2054 policy and
/// the c1142 HC rim width were hostless on iOS -- no
/// view stroked `rimWidthPt` or drew the palette
/// sheen/arcs outside the preview card. This host
/// bundles the verdict into a pure plan, then draws
/// it as a decorative overlay: sheen fill and arc
/// stroke from `paletteAlphas` (zero under high
/// contrast, 0.38-scaled when disabled), plus the
/// rim stroke at `rimWidthPt` when `drawRim` is
/// true (1 pt standard, floored at
/// `max(controlBorderWidth, 2 pt)` under HC, so the
/// edge survives the suppressed sheen -- Android
/// ec13f6c4). iOS parameters: hit testing and
/// VoiceOver pass through to the host control, the
/// host keeps its disabled content colours and
/// trait (bevel alpha never conveys disabled alone),
/// and 44 pt touch geometry / safe areas are
/// untouched. Callers at the five sites pass their
/// surface, raised/drawRim/enabled verdicts and
/// corner radius; high contrast, control border
/// width and light/dark come from the live theme.
extension SkeuomorphBevelEnabledPolicy {
    struct HostPlan: Equatable {
        let surface: Surface
        let drawsRim: Bool
        let rimWidthPt: Double
        let cornerRadiusPt: Double
        let alphas: PaletteAlphas
        /// Decorative only, pinned in the plan so a
        /// host cannot accidentally make the bevel
        /// interactive or VoiceOver-visible.
        let hitTestingEnabled: Bool
        let voiceOverHidden: Bool
    }

    /// Session 2063: the bevel host applies only on
    /// the skeuomorph tactile pack (Android
    /// `usesSkeuomorphTactileBevel`, key-keyed bevel
    /// surface on skeuomorph only; win95/winamp retro
    /// bevel is a different family). The s2062
    /// modifier drew the overlay unconditionally, so
    /// any call-site adoption would have beveled
    /// every pack; this gate is the prerequisite for
    /// adopting at the five forwarding sites.
    static func hostApplies(layoutKey: String?) -> Bool {
        SurfaceChromePolicy
            .usesSkeuomorphTactileBevel(
                forLayoutKey: layoutKey)
    }

    /// Gated host plan: nil off the skeuomorph pack,
    /// so hosts render their existing chrome
    /// unchanged (border, fill, focus ring) and the
    /// bevel never doubles another family's edge.
    static func hostPlan(
        layoutKey: String?,
        state: BevelState,
        isLight: Bool,
        cornerRadiusPt: Double
    ) -> HostPlan? {
        guard hostApplies(layoutKey: layoutKey)
        else { return nil }
        return hostPlan(
            state: state,
            isLight: isLight,
            cornerRadiusPt: cornerRadiusPt)
    }

    static func hostPlan(
        state: BevelState,
        isLight: Bool,
        cornerRadiusPt: Double
    ) -> HostPlan {
        HostPlan(
            surface: state.surface,
            drawsRim: state.drawRim,
            rimWidthPt: state.drawRim
                ? sanitised(state.rimWidthPt) : 0,
            cornerRadiusPt: sanitised(cornerRadiusPt),
            alphas: paletteAlphas(
                isLight: isLight,
                raised: state.raised,
                enabled: state.enabled,
                highContrast: state.highContrast),
            hitTestingEnabled: false,
            voiceOverHidden: true
        )
    }
}

/// Decorative bevel overlay drawn from a `HostPlan`.
struct SkeuomorphBevelHostOverlay: View {
    var plan: SkeuomorphBevelEnabledPolicy.HostPlan
    var rimColor: Color

    var body: some View {
        let shape = RoundedRectangle(
            cornerRadius: CGFloat(plan.cornerRadiusPt))
        ZStack {
            shape.fill(
                LinearGradient(
                    colors: [
                        LinkpointBevelTokens.highlight(
                            opacity: plan.alphas.topSheen),
                        LinkpointBevelTokens.shadow(
                            opacity: plan.alphas.bottomSheen),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            shape.stroke(
                LinearGradient(
                    colors: [
                        LinkpointBevelTokens.highlight(
                            opacity: plan.alphas.topArc),
                        LinkpointBevelTokens.shadow(
                            opacity: plan.alphas.bottomArc),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                lineWidth: 1
            )
            if plan.drawsRim {
                shape.stroke(
                    rimColor,
                    lineWidth: CGFloat(plan.rimWidthPt))
            }
        }
        .allowsHitTesting(plan.hitTestingEnabled)
        .accessibilityHidden(plan.voiceOverHidden)
    }
}

private struct SkeuomorphBevelHostModifier: ViewModifier {
    var surface: SkeuomorphBevelEnabledPolicy.Surface
    var raised: Bool
    var drawRim: Bool
    var enabled: Bool
    var cornerRadius: CGFloat

    @Environment(\.linkpointTheme) private var theme

    @ViewBuilder
    func body(content: Content) -> some View {
        let state = SkeuomorphBevelEnabledPolicy
            .bevelState(
                surface: surface,
                raised: raised,
                drawRim: drawRim,
                enabled: enabled,
                highContrast: theme.highContrast,
                controlBorderWidthPt:
                    Double(theme.controlBorderWidth))
        if let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: theme.layout.key,
                state: state,
                isLight: theme.extra.isLight,
                cornerRadiusPt: Double(cornerRadius)) {
            content.overlay {
                SkeuomorphBevelHostOverlay(
                    plan: plan,
                    rimColor: theme.scheme.outline.color)
            }
        } else {
            content
        }
    }
}

extension View {
    /// Adopts the skeuomorph bevel host at one of the
    /// five af6aef2a forwarding surfaces (floater
    /// caption button, desktop taskbar toggle,
    /// segmented selector, themed surface, text-field
    /// well). The caller owns layout, background and
    /// clipping; this only strokes the bevel overlay.
    func skeuomorphBevelHost(
        surface: SkeuomorphBevelEnabledPolicy.Surface,
        raised: Bool,
        drawRim: Bool,
        enabled: Bool,
        cornerRadius: CGFloat
    ) -> some View {
        modifier(SkeuomorphBevelHostModifier(
            surface: surface,
            raised: raised,
            drawRim: drawRim,
            enabled: enabled,
            cornerRadius: cornerRadius))
    }
}

// Mirror cycle 1144: segmented-segment bevel host
// adoption (Android af6aef2a ThemedSegmentedSelector
// arm). The bevel is per segment, never on the whole
// selector bar: raised only when the segment is
// neither selected nor pressed, rim always drawn,
// corner is the pack cornerSmall floored at 8 pt,
// and enabled forwards so a disabled selector's
// bevel palette scales to 0.38 (high contrast 0
// still wins, c1142). The s2063 gate keeps every
// non-skeuomorph pack rendering its existing chrome
// unchanged. iOS parameters: touch press state and
// point radii on the single-window shell; the
// 44 pt segment touch target is the caller's and
// is not shrunk by the overlay. UNVERIFIED-ON-APPLE.
extension SkeuomorphBevelEnabledPolicy {
    /// Android af6aef2a segmented arm verbatim:
    /// `raised = !selected && !isSegmentPressed`,
    /// `drawRim = true`, `enabled` forwarded.
    static func segmentedSegmentState(
        selected: Bool,
        isPressed: Bool,
        enabled: Bool,
        highContrast: Bool = false,
        controlBorderWidthPt: Double = 1
    ) -> BevelState {
        bevelState(
            surface: .segmentedSelector,
            raised: !selected && !isPressed,
            drawRim: true,
            enabled: enabled,
            highContrast: highContrast,
            controlBorderWidthPt:
                controlBorderWidthPt)
    }

    /// Android `layout.cornerSmall.coerceAtLeast(8.dp)`
    /// in iOS points; non-finite input resolves to
    /// the 8 pt floor, never an unbounded radius.
    static func segmentedSegmentCornerRadiusPt(
        cornerSmallPt: Double
    ) -> Double {
        guard cornerSmallPt.isFinite else { return 8 }
        return max(cornerSmallPt, 8)
    }
}

extension View {
    /// Adopt the skeuomorph bevel host on one
    /// segmented-selector segment. Apply per
    /// segment, not to the selector bar; off the
    /// skeuomorph pack this is a no-op (s2063 gate).
    func segmentedSegmentBevelHost(
        selected: Bool,
        isPressed: Bool,
        enabled: Bool,
        cornerSmallPt: CGFloat
    ) -> some View {
        skeuomorphBevelHost(
            surface: .segmentedSelector,
            raised: !selected && !isPressed,
            drawRim: true,
            enabled: enabled,
            cornerRadius: CGFloat(
                SkeuomorphBevelEnabledPolicy
                    .segmentedSegmentCornerRadiusPt(
                        cornerSmallPt:
                            Double(cornerSmallPt))))
    }
}

// Session 2065: desktop-taskbar-toggle bevel host
// adoption (Android af6aef2a DesktopTaskbarToggle-
// Button arm: bevelRaised = !active, enabled
// forwarded). Active toggles read sunken, inactive
// raised; rim always drawn at the control's existing
// 4 pt corner (the iOS taskbar pill shape), disabled
// palette scales to 0.38 (high contrast 0 wins,
// c1142). The s2063 gate keeps every non-skeuomorph
// pack rendering its existing chrome unchanged.
// iOS parameters: applied per toggle (cam-HUD and
// dock buttons in DesktopTaskbarView), never to the
// whole bar or the floater window pills; the 40 pt
// hit frame, VoiceOver selected trait and disabled
// trait are the caller's and untouched by the
// decorative overlay. UNVERIFIED-ON-APPLE.
extension SkeuomorphBevelEnabledPolicy {
    /// Android af6aef2a taskbar arm verbatim:
    /// `bevelRaised = !active`, `enabled` forwarded.
    static func desktopTaskbarToggleState(
        active: Bool,
        enabled: Bool,
        highContrast: Bool = false,
        controlBorderWidthPt: Double = 1
    ) -> BevelState {
        bevelState(
            surface: .desktopTaskbarToggle,
            raised: !active,
            drawRim: true,
            enabled: enabled,
            highContrast: highContrast,
            controlBorderWidthPt:
                controlBorderWidthPt)
    }
}

extension View {
    /// Adopt the skeuomorph bevel host on one desktop
    /// taskbar toggle. Apply per toggle, not to the
    /// taskbar; off the skeuomorph pack this is a
    /// no-op (s2063 gate).
    func desktopTaskbarToggleBevelHost(
        active: Bool,
        enabled: Bool
    ) -> some View {
        skeuomorphBevelHost(
            surface: .desktopTaskbarToggle,
            raised: !active,
            drawRim: true,
            enabled: enabled,
            cornerRadius: 4)
    }
}

// Session 2066: text-field-well bevel host adoption
// (Android af6aef2a ThemedTextFields arm:
// roundedTactileBevel(cornerRadius = wellCornerRadius,
// raised = false, drawRim = false, enabled forwarded)
// inside themedTextFieldChromeModifier, after the
// recessed-well brush). The well always reads sunken
// and rimless -- the field's own border/focus ring
// stays the edge -- and the corner is cornerSmall
// floored at 8 pt, or 0 for a rectangular field
// shape. Disabled palette scales to 0.38 (high
// contrast 0 wins, c1142); the s2063 gate keeps every
// non-skeuomorph pack on its existing field chrome.
// iOS has no single themed text-field shell yet, so
// this lands the host modifier for field call sites
// to adopt per field (never the whole form/sheet);
// keyboard, focus, VoiceOver label/error traits and
// the 44 pt field height are the caller's and
// untouched by the decorative overlay, which is
// hit-test-transparent so text entry is never
// blocked. UNVERIFIED-ON-APPLE.
extension SkeuomorphBevelEnabledPolicy {
    /// Android af6aef2a text-field arm verbatim:
    /// `raised = false`, `drawRim = false`,
    /// `enabled` forwarded.
    static func textFieldWellState(
        enabled: Bool,
        highContrast: Bool = false,
        controlBorderWidthPt: Double = 1
    ) -> BevelState {
        bevelState(
            surface: .textFieldWell,
            raised: false,
            drawRim: false,
            enabled: enabled,
            highContrast: highContrast,
            controlBorderWidthPt:
                controlBorderWidthPt)
    }

    /// Android wellCornerRadius: 0 for a rectangular
    /// resolved shape, else
    /// `layout.cornerSmall.coerceAtLeast(8.dp)` in
    /// iOS points; non-finite cornerSmall resolves
    /// to the 8 pt floor.
    static func textFieldWellCornerRadiusPt(
        isRectangular: Bool,
        cornerSmallPt: Double
    ) -> Double {
        if isRectangular { return 0 }
        guard cornerSmallPt.isFinite else { return 8 }
        return max(cornerSmallPt, 8)
    }
}

extension View {
    /// Adopt the skeuomorph bevel host on one text
    /// field's well. Apply per field, not to the
    /// form; off the skeuomorph pack this is a
    /// no-op (s2063 gate).
    func textFieldWellBevelHost(
        enabled: Bool,
        isRectangular: Bool = false,
        cornerSmallPt: CGFloat
    ) -> some View {
        skeuomorphBevelHost(
            surface: .textFieldWell,
            raised: false,
            drawRim: false,
            enabled: enabled,
            cornerRadius: CGFloat(
                SkeuomorphBevelEnabledPolicy
                    .textFieldWellCornerRadiusPt(
                        isRectangular: isRectangular,
                        cornerSmallPt:
                            Double(cornerSmallPt))))
    }
}

// Session 2067: themed-surface bevel host adoption,
// the last of the five af6aef2a forwarding sites
// (Android ThemedSurface: themedSurfaceTreatment(...,
// drawRim = resolvedSurfaceColors.border == null,
// bevelRaised = bevelRaised, enabled = enabled)).
// bevelRaised is the caller's verdict (Android
// default true; sunken surfaces pass false), the rim
// strokes only when the surface resolved no border of
// its own so the bevel never doubles an edge, and
// enabled forwards so a disabled surface's palette
// scales to 0.38 (high contrast 0 wins, c1142). The
// corner is Android's role geometry
// (resolveThemedSurfaceCornerGeometry): 0 for a
// rectangular shape, cornerSmall for badge,
// cornerLarge for panel/viewport overlay,
// cornerMedium otherwise. The s2063 gate keeps every
// non-skeuomorph pack on its existing surface chrome.
// iOS parameters: apply per surface, never to the
// sheet/window hosting it; content, VoiceOver
// grouping and any 44 pt interactive target inside
// are the caller's and untouched by the decorative
// hit-test-transparent overlay. UNVERIFIED-ON-APPLE.
extension SkeuomorphBevelEnabledPolicy {
    /// Android af6aef2a themed-surface arm verbatim:
    /// `bevelRaised` caller verdict (default raised),
    /// `drawRim = border == null`, `enabled`
    /// forwarded.
    static func themedSurfaceState(
        bevelRaised: Bool = true,
        hasResolvedBorder: Bool,
        enabled: Bool,
        highContrast: Bool = false,
        controlBorderWidthPt: Double = 1
    ) -> BevelState {
        bevelState(
            surface: .themedSurface,
            raised: bevelRaised,
            drawRim: !hasResolvedBorder,
            enabled: enabled,
            highContrast: highContrast,
            controlBorderWidthPt:
                controlBorderWidthPt)
    }

    /// Android resolveThemedSurfaceCornerGeometry
    /// default arm in iOS points: rectangle 0, badge
    /// cornerSmall, panel/viewport overlay
    /// cornerLarge, else cornerMedium; non-finite or
    /// negative pack corners sanitise to 0, never an
    /// unbounded radius.
    static func themedSurfaceCornerRadiusPt(
        role: TonalSurfaceBorderSuppressionPolicy
            .SurfaceRole,
        isRectangular: Bool,
        cornerSmallPt: Double,
        cornerMediumPt: Double,
        cornerLargePt: Double
    ) -> Double {
        if isRectangular { return 0 }
        let corner: Double
        switch role {
        case .badge:
            corner = cornerSmallPt
        case .panel, .viewportOverlay:
            corner = cornerLargePt
        case .card, .tile:
            corner = cornerMediumPt
        }
        return corner.isFinite ? max(corner, 0) : 0
    }
}

extension View {
    /// Adopt the skeuomorph bevel host on one themed
    /// surface. Apply per surface, not to its host
    /// sheet; off the skeuomorph pack this is a
    /// no-op (s2063 gate).
    func themedSurfaceBevelHost(
        bevelRaised: Bool = true,
        hasResolvedBorder: Bool,
        enabled: Bool,
        role: TonalSurfaceBorderSuppressionPolicy
            .SurfaceRole = .card,
        isRectangular: Bool = false,
        cornerSmallPt: CGFloat,
        cornerMediumPt: CGFloat,
        cornerLargePt: CGFloat
    ) -> some View {
        skeuomorphBevelHost(
            surface: .themedSurface,
            raised: bevelRaised,
            drawRim: !hasResolvedBorder,
            enabled: enabled,
            cornerRadius: CGFloat(
                SkeuomorphBevelEnabledPolicy
                    .themedSurfaceCornerRadiusPt(
                        role: role,
                        isRectangular: isRectangular,
                        cornerSmallPt:
                            Double(cornerSmallPt),
                        cornerMediumPt:
                            Double(cornerMediumPt),
                        cornerLargePt:
                            Double(cornerLargePt))))
    }
}
