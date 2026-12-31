// Linkpoint for iOS — layout packs + theme support (mirror cycle 35).
//
// The Swift mirror of Linkpoint-Android commit 4c7ea6f7 ("feat:
// implement configurable layout packs and theme support", +2988/−312,
// 19 files): the 12 layout packs (LayoutPacks.kt), the WCAG contrast
// math (ColorContrast.kt), the 51 Ktheme colour packs (Palettes.kt —
// see Palettes.swift, generated, never retyped), the scheme builders
// (Theme.kt), the Appearance picker (AppearancePicker.kt) and the
// persisted layout/palette keys (Prefs.kt `layoutKey` / `paletteKey`).
//
// iOS parameters honoured (translation, never an Android copy):
// - Touch input, single-window phone/tablet form factor: the picker
//   is a SwiftUI sheet (AppearanceView) off the ConnectedView button
//   list and the LoginView button row — the same sheet-per-section
//   pattern as Camera / Text Mode / LOD. Safe areas / notch are the
//   sheet's own. There is no bottom-sheet / ModalBottomSheet on iOS;
//   the sheet IS the equivalent surface.
// - SwiftUI, not Material 3: the scheme slots are LinkpointRGB values
//   applied through a SwiftUI environment theme, not a MaterialTheme.
//   Corner radii, fonts and spacing come from the pack; the nav
//   chrome (bottom dock / terminal bar / LCARS split-frame / top
//   pivot / left rail / editorial strip) is a SwiftUI wireframe
//   preview in the picker until the world view lands real nav
//   shells — the full nav-shell restyle is follow-up (G-LAY-2).
// - Per-account persistence (the brief's iOS parameter): the
//   layout + palette live in a per-account file
//   (`linkpoint/appearance/<grid>_<name>/appearance.txt`, the
//   LanguagePreferenceStore pattern), NOT in viewer-wide
//   UserDefaults. This DIVERGES from Android, where layoutKey /
//   paletteKey are viewer-wide SharedPreferences — on iOS, switching
//   accounts switches appearance, and a remembered account's stored
//   appearance governs from launch (the U-63 pre-login rule). A
//   pre-login change with no remembered account is held pending for
//   the next login (the pendingPreLoginLanguage pattern).
// - The catalogue is the Android LANDED one (12 packs × 51 palettes =
//   612 combinations), not the design site's 9 × 37 = 333: the design
//   site's frutiger_aero / art_deco / material3 / cyberpunk packs have
//   no app pack, and rule_rail is app-only (see docs/LAYOUT-PACKS-IOS.md).
//   Do NOT invent a pack or palette the Android commit does not define.
//
// UNVERIFIED-ON-APPLE: no Xcode, macOS SDK or iOS simulator exists
// on the Linux VM where this was written. TODO(first-Xcode-build)
// pins: the sheet renders, the theme applies live on login +
// connected, the wireframe previews draw, the per-account file
// round-trips on a real device.

import SwiftUI

/// One opaque RGB colour, channels 0...1 (sRGB — the same space
/// Compose's `Color(0xFF…)` uses, so the catalogue hex values map
/// 1:1). No alpha: every catalogue token is opaque, and the
/// contrast math forces opacity the same way the core does.
struct LinkpointRGB: Equatable {
    var red: Double
    var green: Double
    var blue: Double

    init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    /// From a 0xAARRGGBB token (the alpha byte is ignored — all
    /// catalogue tokens are 0xFF…).
    init(hex: UInt32) {
        red = Double((hex >> 16) & 0xFF) / 255.0
        green = Double((hex >> 8) & 0xFF) / 255.0
        blue = Double(hex & 0xFF) / 255.0
    }

    var color: Color { Color(red: red, green: green, blue: blue) }

    static let white = LinkpointRGB(red: 1, green: 1, blue: 1)
    static let black = LinkpointRGB(red: 0, green: 0, blue: 0)
}

/// WCAG 2.1 contrast and hue-preserving colour adjustment — a direct
/// transliteration of Android's ColorContrast.kt (design §7), so the
/// iOS contrast matrix and the Android one agree bit-for-bit on the
/// same inputs. Pure math, no framework calls.
enum ColorContrast {
    static let wcagAAText = 4.5
    static let wcagAAChrome = 3.0
    static let wcagAAAText = 7.0
    static let wcagHighContrastChrome = 4.5

    private static func linearize(_ channel: Double) -> Double {
        let c = min(max(channel, 0), 1)
        return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }

    /// Relative luminance per WCAG 2.1 (0.0 black .. 1.0 white).
    static func relativeLuminance(_ color: LinkpointRGB) -> Double {
        0.2126 * linearize(color.red) +
            0.7152 * linearize(color.green) +
            0.0722 * linearize(color.blue)
    }

    /// Contrast ratio in [1.0, 21.0] between two opaque colours.
    static func contrastRatio(_ a: LinkpointRGB, _ b: LinkpointRGB) -> Double {
        let la = relativeLuminance(a)
        let lb = relativeLuminance(b)
        let hi = max(la, lb)
        let lo = min(la, lb)
        return (hi + 0.05) / (lo + 0.05)
    }

    /// Blend `a` toward `b` by `fraction` in [0, 1].
    static func blend(_ a: LinkpointRGB, _ b: LinkpointRGB, fraction: Double) -> LinkpointRGB {
        let f = min(max(fraction, 0), 1)
        return LinkpointRGB(
            red: a.red + (b.red - a.red) * f,
            green: a.green + (b.green - a.green) * f,
            blue: a.blue + (b.blue - a.blue) * f
        )
    }

    /// Adjust `fg` in lightness (blending toward white or black to
    /// preserve hue) until its contrast ratio against `bg` is at
    /// least `minRatio`. Returns `fg` untouched if it already meets
    /// `minRatio`.
    static func ensureMinContrast(
        fg: LinkpointRGB, bg: LinkpointRGB, minRatio: Double = wcagAAText
    ) -> LinkpointRGB {
        if contrastRatio(fg, bg) >= minRatio { return fg }
        let bgLum = relativeLuminance(bg)
        let towardWhite = searchToward(fg, .white, bg, minRatio)
        let towardBlack = searchToward(fg, .black, bg, minRatio)
        let preferLight = bgLum < 0.35
        let primaryCandidate = preferLight ? towardWhite : towardBlack
        let fallbackCandidate = preferLight ? towardBlack : towardWhite
        if let primaryCandidate { return primaryCandidate }
        if let fallbackCandidate { return fallbackCandidate }
        // Neither direction reached minRatio (e.g. mid-grey bg with
        // a high threshold): pick maximum contrast.
        return contrastRatio(.white, bg) >= contrastRatio(.black, bg) ? .white : .black
    }

    /// Adjust `fg` so it meets `minRatio` against BOTH `bg1` and
    /// `bg2` (e.g. screen `bg` and elevated `surf`), preserving hue
    /// where possible.
    static func ensureMinContrastAgainstBoth(
        _ fg: LinkpointRGB, bg1: LinkpointRGB, bg2: LinkpointRGB,
        minRatio: Double = wcagAAText
    ) -> LinkpointRGB {
        if contrastRatio(fg, bg1) >= minRatio && contrastRatio(fg, bg2) >= minRatio {
            return fg
        }
        let avgLum = (relativeLuminance(bg1) + relativeLuminance(bg2)) / 2.0
        let towardWhite = searchTowardBoth(fg, .white, bg1, bg2, minRatio)
        let towardBlack = searchTowardBoth(fg, .black, bg1, bg2, minRatio)
        let preferLight = avgLum < 0.35
        let primaryCandidate = preferLight ? towardWhite : towardBlack
        let fallbackCandidate = preferLight ? towardBlack : towardWhite
        if let primaryCandidate { return primaryCandidate }
        if let fallbackCandidate { return fallbackCandidate }
        let whiteMin = min(contrastRatio(.white, bg1), contrastRatio(.white, bg2))
        let blackMin = min(contrastRatio(.black, bg1), contrastRatio(.black, bg2))
        return whiteMin >= blackMin ? .white : .black
    }

    /// Adjust `fg` so it meets `minRatio` against every surface in
    /// `backgrounds`, preserving hue where possible by searching
    /// lightness toward white or black.
    static func ensureMinContrastAgainstAll(
        _ fg: LinkpointRGB,
        backgrounds: [LinkpointRGB],
        minRatio: Double = wcagAAText
    ) -> LinkpointRGB {
        if backgrounds.isEmpty || backgrounds.allSatisfy({ contrastRatio(fg, $0) >= minRatio }) {
            return fg
        }
        let avgLum = backgrounds.reduce(0.0) { $0 + relativeLuminance($1) } / Double(backgrounds.count)
        let towardWhite = searchTowardAll(fg, .white, backgrounds, minRatio)
        let towardBlack = searchTowardAll(fg, .black, backgrounds, minRatio)
        let preferLight = avgLum < 0.35
        let primaryCandidate = preferLight ? towardWhite : towardBlack
        let fallbackCandidate = preferLight ? towardBlack : towardWhite
        if let primaryCandidate { return primaryCandidate }
        if let fallbackCandidate { return fallbackCandidate }
        let whiteMin = backgrounds.map { contrastRatio(.white, $0) }.min() ?? 1.0
        let blackMin = backgrounds.map { contrastRatio(.black, $0) }.min() ?? 1.0
        return whiteMin >= blackMin ? .white : .black
    }

    /// Composite a `tintAlpha` tint of `fg` over `surface` and
    /// adjust `fg` in lightness until it meets `minRatio` against
    /// the composited capsule background (WCAG 1.4.3 / G18).
    static func ensureMinContrastOnTintedSurface(
        fg: LinkpointRGB,
        surface: LinkpointRGB,
        tintAlpha: Double = 0.15,
        minRatio: Double = wcagAAText
    ) -> LinkpointRGB {
        let tintedBackground = blend(surface, fg, fraction: tintAlpha)
        return ensureMinContrast(fg: fg, bg: tintedBackground, minRatio: minRatio)
    }

    /// Picks the best legible foreground on `container`: keeps
    /// `preferred` if it meets `minRatio`, otherwise tries
    /// `alternate`, otherwise adjusts `preferred` via
    /// `ensureMinContrast`.
    static func bestOnColor(
        container: LinkpointRGB, preferred: LinkpointRGB,
        alternate: LinkpointRGB? = nil, minRatio: Double = wcagAAText
    ) -> LinkpointRGB {
        if contrastRatio(preferred, container) >= minRatio { return preferred }
        if let alternate, contrastRatio(alternate, container) >= minRatio {
            return alternate
        }
        return ensureMinContrast(fg: preferred, bg: container, minRatio: minRatio)
    }

    /// Frutiger Aero upper specular gloss peak weight for a base
    /// luminance (Android ColorContrast.aeroGlossUpperPeak):
    /// dark surfaces cap at 0.14, mid-tones dip to 0.05 so
    /// saturated fills do not cross the white/black dead zone,
    /// light surfaces cap at 0.22.
    static func aeroGlossUpperPeak(baseLuminance: Double) -> Double {
        func smoothstep(_ edge0: Double, _ edge1: Double, _ value: Double) -> Double {
            let t = min(max((value - edge0) / (edge1 - edge0), 0), 1)
            return t * t * (3.0 - 2.0 * t)
        }
        if baseLuminance < 0.20 {
            let factor = smoothstep(0.04, 0.14, baseLuminance)
            return 0.14 + (0.05 - 0.14) * factor
        }
        let factor = smoothstep(0.20, 0.50, baseLuminance)
        return 0.05 + (0.22 - 0.05) * factor
    }

    /// Worst-case opaque surface across the upper specular gloss
    /// band: base blended toward highlight at the peak weight.
    static func aeroGlossCompositedSurface(
        base: LinkpointRGB, highlight: LinkpointRGB
    ) -> LinkpointRGB {
        blend(
            base, highlight,
            fraction: aeroGlossUpperPeak(
                baseLuminance: relativeLuminance(base)
            )
        )
    }

    /// Best legible foreground on a glossed container: keeps
    /// `preferred` (else `alternate`) only if it meets
    /// `minRatio` against BOTH the unglossed base and the
    /// peak-glossed surface, otherwise adjusts `preferred`
    /// against both (Android bestOnGlossedColor).
    static func bestOnGlossedColor(
        base: LinkpointRGB, highlight: LinkpointRGB,
        preferred: LinkpointRGB, alternate: LinkpointRGB? = nil,
        minRatio: Double = wcagAAText
    ) -> LinkpointRGB {
        let glossed = aeroGlossCompositedSurface(
            base: base, highlight: highlight
        )
        if contrastRatio(preferred, base) >= minRatio,
            contrastRatio(preferred, glossed) >= minRatio {
            return preferred
        }
        if let alternate,
            contrastRatio(alternate, base) >= minRatio,
            contrastRatio(alternate, glossed) >= minRatio {
            return alternate
        }
        return ensureMinContrastAgainstBoth(
            preferred, bg1: base, bg2: glossed, minRatio: minRatio
        )
    }

    private static func searchToward(
        _ fg: LinkpointRGB, _ target: LinkpointRGB, _ bg: LinkpointRGB, _ minRatio: Double
    ) -> LinkpointRGB? {
        if contrastRatio(target, bg) < minRatio { return nil }
        var lo = 0.0
        var hi = 1.0
        for _ in 0 ..< 16 {
            let mid = (lo + hi) * 0.5
            let c = blend(fg, target, fraction: mid)
            if contrastRatio(c, bg) >= minRatio { hi = mid } else { lo = mid }
        }
        return blend(fg, target, fraction: hi)
    }

    private static func searchTowardBoth(
        _ fg: LinkpointRGB, _ target: LinkpointRGB,
        _ bg1: LinkpointRGB, _ bg2: LinkpointRGB, _ minRatio: Double
    ) -> LinkpointRGB? {
        if contrastRatio(target, bg1) < minRatio || contrastRatio(target, bg2) < minRatio {
            return nil
        }
        var lo = 0.0
        var hi = 1.0
        for _ in 0 ..< 16 {
            let mid = (lo + hi) * 0.5
            let c = blend(fg, target, fraction: mid)
            if contrastRatio(c, bg1) >= minRatio && contrastRatio(c, bg2) >= minRatio {
                hi = mid
            } else {
                lo = mid
            }
        }
        return blend(fg, target, fraction: hi)
    }

    /// Source-over composite of `foreground` at `alpha` over an
    /// opaque `background` (Android ColorContrast.compositeOver;
    /// LinkpointRGB is opaque, so alpha rides separately).
    static func compositeOver(
        _ foreground: LinkpointRGB, alpha: Double,
        over background: LinkpointRGB
    ) -> LinkpointRGB {
        blend(background, foreground, fraction: alpha.isFinite ? alpha : 0)
    }

    /// Contrast of `foreground` at `alpha` composited over
    /// `background`, against that background (Android
    /// compositedContrastRatio, s1983).
    static func compositedContrastRatio(
        _ foreground: LinkpointRGB, alpha: Double,
        over background: LinkpointRGB
    ) -> Double {
        contrastRatio(
            compositeOver(foreground, alpha: alpha, over: background),
            background)
    }

    private static func searchTowardAll(
        _ fg: LinkpointRGB, _ target: LinkpointRGB,
        _ backgrounds: [LinkpointRGB], _ minRatio: Double
    ) -> LinkpointRGB? {
        if !backgrounds.allSatisfy({ contrastRatio(target, $0) >= minRatio }) {
            return nil
        }
        var lo = 0.0
        var hi = 1.0
        for _ in 0 ..< 16 {
            let mid = (lo + hi) * 0.5
            let c = blend(fg, target, fraction: mid)
            if backgrounds.allSatisfy({ contrastRatio(c, $0) >= minRatio }) {
                hi = mid
            } else {
                lo = mid
            }
        }
        return blend(fg, target, fraction: hi)
    }
}

/// HUD overlay border/content colour with its resolved alpha
/// (LinkpointRGB itself is opaque).
struct HudOverlayResolvedColor: Equatable {
    var color: LinkpointRGB
    var alpha: Double
}

/// Android HudOverlayThemeColors border/content contract
/// (3ccb4b4e, s1983): clamp the base colour against the HUD
/// surface composited over worst-case black/white scenes, then
/// escalate translucent alpha in 0.05 steps until the
/// composited contrast meets the active floor. High contrast
/// raises the floors (text 7.0, chrome 4.5) and forces opaque;
/// glass-off forces opaque; the recessed variant targets
/// chrome+0.15 outside high contrast. iOS had no HUD overlay
/// colour resolver at all before this; hosts supply the pack
/// hudOverlayBorderAlpha/surface tokens (not yet in the iOS
/// ResolvedLook) and apply `alpha` in SwiftUI.
enum HudOverlayBorderPolicy {
    static func backgrounds(
        surface: LinkpointRGB, surfaceAlpha: Double
    ) -> [LinkpointRGB] {
        if surfaceAlpha >= 1 { return [surface] }
        return [
            ColorContrast.compositeOver(surface, alpha: surfaceAlpha, over: .black),
            ColorContrast.compositeOver(surface, alpha: surfaceAlpha, over: .white),
        ]
    }

    static func content(
        base: LinkpointRGB, surface: LinkpointRGB,
        surfaceAlpha: Double, highContrast: Bool
    ) -> LinkpointRGB {
        ColorContrast.ensureMinContrastAgainstAll(
            base,
            backgrounds: backgrounds(surface: surface, surfaceAlpha: surfaceAlpha),
            minRatio: highContrast
                ? ColorContrast.wcagAAAText : ColorContrast.wcagAAText)
    }

    static func border(
        base: LinkpointRGB, requestedAlpha: Double,
        minAlpha: Double? = nil, surface: LinkpointRGB,
        surfaceAlpha: Double, highContrast: Bool,
        glassEnabled: Bool = true, recessed: Bool = false
    ) -> HudOverlayResolvedColor {
        let bgs = backgrounds(surface: surface, surfaceAlpha: surfaceAlpha)
        let target = highContrast
            ? ColorContrast.wcagHighContrastChrome
            : ColorContrast.wcagAAChrome + (recessed ? 0.15 : 0)
        let clamped = ColorContrast.ensureMinContrastAgainstAll(
            base, backgrounds: bgs, minRatio: target)
        let requested = requestedAlpha.isFinite ? requestedAlpha : 0
        var alpha: Double
        if highContrast || (!recessed && !glassEnabled) {
            alpha = 1
        } else if recessed {
            alpha = min(max(requested, 0), 1)
        } else {
            let floor = (minAlpha?.isFinite == true) ? minAlpha! : requested
            alpha = min(max(max(requested, floor), 0), 1)
        }
        while alpha < 1 {
            if bgs.allSatisfy({
                ColorContrast.compositedContrastRatio(
                    clamped, alpha: alpha, over: $0) >= target
            }) {
                return HudOverlayResolvedColor(color: clamped, alpha: alpha)
            }
            alpha = min(alpha + 0.05, 1)
        }
        return HudOverlayResolvedColor(color: clamped, alpha: 1)
    }
}

/// Structural navigation chrome for a layout pack — the Android
/// NavChrome enum, same twelve cases, same meanings.
enum NavChrome: Equatable, CaseIterable {
    /// Floating rounded glass/pill bottom dock (swaps to side rail on wide screens).
    case bottomDock
    /// 1dp wireframe monospace terminal command bar (swaps to wireframe rail on wide screens).
    case bottomTerminal
    /// Authentic LCARS split-frame elbow spine on a pure-black void.
    case lcarsSplitFrame
    /// Bold oversized flat header + horizontally scrollable Metro top pivot bar.
    case topPivot
    /// Persistent architectural left rail with crisp hairline vertical/horizontal rules.
    case leftRail
    /// Serif masthead top bar with editorial rules + ruled bottom index strip.
    case bottomEditorial
    /// Floating translucent canopy + glowing capsule dock tailored for 3D cockpit immersion.
    case orbitalHud
    /// Ultra-slim spatial dock/rail with compact spacing to maximize 3D viewport space.
    case compactDock
    /// Retro-futuristic Pip-Boy CRT wrist console with notched top tabs, monospace telemetry, and optional scanlines.
    case pipBoy
    /// Stargate Command chevron console with 7-chevron telemetry strip and angular tactical framing.
    case stargateCommand
    /// Translucent floating Liquid Glass capsule dock with AGSL refractive shaders and frosted panels.
    case liquidGlass
    /// Classic Winamp beveled gunmetal player with sunken LED readout, live spectrum EQ, and transport dock.
    case winampClassic
    /// Authentic Windows 95/98 chiseled 3D beveled desktop chrome with titlebars and bottom Start taskbar.
    case win95Classic
    /// Late-2000s Frutiger Aero glossy wet-glass panels, 48% specular horizon reflection, and glowing orb taskbar.
    case frutigerAero
    /// PlayStation PSP XMB minimalist cross-media bar floating over animated undulating silk wave ribbons.
    case pspXmb
    /// Classic Mac OS X Aqua brushed pinstripe chrome, left traffic-light gel controls, and floating glass dock.
    case macAqua
    /// Bold Material Design 3 Expressive geometry with high-contrast pill indicators and expressive typography.
    case m3Expressive
    /// Strict Swiss Grid left rail with zero corner radius, grotesque typography, and hairline rules.
    case swissGrid
    /// Raw 1dp sharp Brutalist grid with hard borders, monospace display headers, and exposed structure.
    case brutalist
    /// Soft tactile Skeuomorph rounded chrome with filled segmented controls and physical depth.
    case skeuomorph
    /// Chamfered neon Cyberpunk HUD frame with zero-radius cuts and tactical telemetry chrome.
    case cyberpunk
}

extension NavChrome {
    /// True when this layout pack utilizes frosted backdrop blur, refractive AGSL shaders, or animated glass atmosphere — the Android `NavChrome.supportsGlassEffects()` (LayoutPacks.kt:55-63).
    var supportsGlassEffects: Bool {
        switch self {
        case .liquidGlass, .frutigerAero, .macAqua, .orbitalHud, .bottomDock, .pspXmb:
            return true
        default:
            return false
        }
    }
}

/// Four-corner navigation indicator radii (in pt) from canonical-tokens.json v4,
/// preserving asymmetric shapes such as LCARS.
struct NavIndicatorRadius: Equatable {
    var topStart: CGFloat
    var topEnd: CGFloat
    var bottomEnd: CGFloat
    var bottomStart: CGFloat

    static func uniform(_ radius: CGFloat) -> NavIndicatorRadius {
        NavIndicatorRadius(
            topStart: radius,
            topEnd: radius,
            bottomEnd: radius,
            bottomStart: radius
        )
    }
}

/// Canonical v4 corner geometry profile for a layout pack.
enum CornerProfile: String, Equatable, CaseIterable {
    case sharp
    case rounded
    case pilled
}

/// Canonical v4 spacing density profile for a layout pack.
enum DensityProfile: String, Equatable, CaseIterable {
    case compact
    case standard
    case comfortable
}

/// Immutable structural geometry & typography contract for a layout
/// pack — the Android LayoutPack data class, same fields, same
/// values. Any of the 21 layout packs pairs orthogonally with any of
/// the 64 Ktheme palettes (design §7: geometry ⊥ colour).
struct LayoutPack: Equatable {
    var key: String
    var name: String
    var subtitle: String
    var navChrome: NavChrome
    var cornerSmall: CGFloat
    var cornerMedium: CGFloat
    var cornerLarge: CGFloat
    var borderWidth: CGFloat
    var useVoidBackground: Bool
    var uppercaseHeaders: Bool
    var displayDesign: Font.Design
    var bodyDesign: Font.Design
    var spacingUnit: CGFloat
    var headerLetterSpacing: CGFloat
    /// Headline weight per Android's `typographyFor`: TOP_PIVOT / PSP_XMB →
    /// light, LCARS_SPLIT_FRAME / BOTTOM_TERMINAL / ORBITAL_HUD /
    /// PIP_BOY / STARGATE_COMMAND / M3_EXPRESSIVE / WINAMP_CLASSIC /
    /// WIN95_CLASSIC / BRUTALIST / CYBERPUNK → bold,
    /// BOTTOM_EDITORIAL / LIQUID_GLASS and the rest → semibold.
    var headlineWeight: Font.Weight
    var navIndicatorRadius: NavIndicatorRadius
    var cornerProfile: CornerProfile
    var densityProfile: DensityProfile
    var motionProfile: MotionProfile

    init(
        key: String,
        name: String,
        subtitle: String,
        navChrome: NavChrome,
        cornerSmall: CGFloat,
        cornerMedium: CGFloat,
        cornerLarge: CGFloat,
        borderWidth: CGFloat,
        useVoidBackground: Bool,
        uppercaseHeaders: Bool,
        displayDesign: Font.Design,
        bodyDesign: Font.Design,
        spacingUnit: CGFloat,
        headerLetterSpacing: CGFloat,
        headlineWeight: Font.Weight,
        navIndicatorRadius: NavIndicatorRadius = .uniform(0),
        cornerProfile: CornerProfile = .rounded,
        densityProfile: DensityProfile = .standard,
        motionProfile: MotionProfile? = nil
    ) {
        self.key = key
        self.name = name
        self.subtitle = subtitle
        self.navChrome = navChrome
        self.cornerSmall = cornerSmall
        self.cornerMedium = cornerMedium
        self.cornerLarge = cornerLarge
        self.borderWidth = borderWidth
        self.useVoidBackground = useVoidBackground
        self.uppercaseHeaders = uppercaseHeaders
        self.displayDesign = displayDesign
        self.bodyDesign = bodyDesign
        self.spacingUnit = spacingUnit
        self.headerLetterSpacing = headerLetterSpacing
        self.headlineWeight = headlineWeight
        self.navIndicatorRadius = navIndicatorRadius
        self.cornerProfile = cornerProfile
        self.densityProfile = densityProfile
        self.motionProfile = motionProfile ?? MotionTokenPolicy.motionProfile(forLayoutKey: key)
    }

    /// Semantic look tokens for this layout pack (cycle 544).
    var semanticLook: LayoutLook {
        let canonicalKey = SemanticLookPrimitivesPolicy.resolveCanonicalKey(key) ?? key
        if let match = SemanticLookPrimitivesPolicy.canonicalLooks.first(where: { $0.key == canonicalKey }) {
            return match.look
        }
        return LayoutLook(head: .stack, card: .soft, seg: .fill, chips: true, gap: Double(spacingUnit))
    }

    /// Android shadowPolicy for this pack (mirror
    /// cycle 919); win95/winamp bevel frames drive
    /// the sheet plan's 2 pt border.
    var shadowPolicy: ShadowPolicy {
        SemanticLookPrimitivesPolicy
            .shadowPolicy(forKey: key)
    }

    /// Density tokens for this pack (session 2012):
    /// Android densityTokensFor(layout,
    /// compactDensityEnabled) resolved by canonical
    /// pack key, since LayoutPack carries no
    /// densityProfile and its spacingUnit drifts
    /// from canonical. Nil only for a key outside
    /// the canonical 21 (never for shipped packs).
    func densityTokens(
        compactDensityEnabled: Bool = false
    ) -> DensityTokenPolicy.Tokens? {
        DensityTokenPolicy.tokens(
            forLayoutKey: key,
            compactDensityEnabled: compactDensityEnabled)
    }

    /// Resolved progress-track shape token for this layout pack (cycle 581).
    var progressTrackShape: ProgressTrackTokensPolicy.TrackShape {
        ProgressTrackTokensPolicy.progressTrackShape(
            card: semanticLook.card,
            cornerSmall: Double(cornerSmall)
        )
    }

    /// Typed chamfer geometry policy for this layout pack (`skin-contracts.v2.json`).
    var chamferMode: ChamferMode {
        ChamferMode.forLayoutKey(key, card: semanticLook.card)
    }

    /// Resolved interactive control profile for this layout pack (`skin-contracts.v2.json`).
    var controlProfile: SkinControlProfile {
        controlProfile(highContrast: false)
    }

    /// Resolved interactive control profile for this layout pack with high-contrast downgrade support.
    func controlProfile(highContrast: Bool) -> SkinControlProfile {
        SkinControlProfile.resolve(for: navChrome, highContrast: highContrast)
    }

    /// Resolves a semantic spacing role against this pack's `spacingUnit`.
    func spacing(_ role: LinkpointSpacingRole) -> CGFloat {
        role.value(in: self)
    }

    /// Resolves a semantic corner role against this pack's corner tokens.
    func cornerRadius(_ role: LinkpointCornerRole) -> CGFloat {
        role.radius(in: self)
    }

    /// Returns a `RoundedRectangle` sized to the pack's corner radius for `role`.
    func roundedRectangle(
        _ role: LinkpointCornerRole,
        style: RoundedCornerStyle = .continuous
    ) -> RoundedRectangle {
        RoundedRectangle(cornerRadius: role.radius(in: self), style: style)
    }
}

/// Semantic corner-radius roles backed by `LayoutPack.cornerSmall`,
/// `cornerMedium`, and `cornerLarge`.
enum LinkpointCornerRole: Equatable, Hashable, CaseIterable {
    /// Small containers: chips, badges, inline tags, compact controls (`layout.cornerSmall`).
    case small
    /// Standard containers: cards, input wells, panels (`layout.cornerMedium`).
    case medium
    /// Prominent containers: sheets, hero cards, floating overlays (`layout.cornerLarge`).
    case large

    func radius(in layout: LayoutPack) -> CGFloat {
        switch self {
        case .small: return layout.cornerSmall
        case .medium: return layout.cornerMedium
        case .large: return layout.cornerLarge
        }
    }
}

/// Semantic spacing and padding roles backed by `LayoutPack.spacingUnit`.
enum LinkpointSpacingRole: Equatable, Hashable, CaseIterable {
    /// Zero gap (`0`).
    case none
    /// Tight micro gap (`spacingUnit * 0.25`: 3pt @ 12, 2.5pt @ 10, 2pt @ 8).
    case micro
    /// Compact gap between tightly paired elements (`spacingUnit * 0.5`: 6pt @ 12, 5pt @ 10, 4pt @ 8).
    case compact
    /// Cozy gap for chips, badges, and dense controls (`spacingUnit * 0.75`: 9pt @ 12, 7.5pt @ 10, 6pt @ 8).
    case cozy
    /// Base layout unit (`spacingUnit`: 12pt @ 12, 10pt @ 10, 8pt @ 8).
    case regular
    /// Comfortable card/section padding (`spacingUnit * 1.25`: 15pt @ 12, 12.5pt @ 10, 10pt @ 8).
    case comfortable
    /// Generous section separation (`spacingUnit * 1.5`: 18pt @ 12, 15pt @ 10, 12pt @ 8).
    case relaxed
    /// Spacious container/empty-state inset (`spacingUnit * 2.0`: 24pt @ 12, 20pt @ 10, 16pt @ 8).
    case spacious

    var multiplier: CGFloat {
        switch self {
        case .none: return 0
        case .micro: return 0.25
        case .compact: return 0.5
        case .cozy: return 0.75
        case .regular: return 1.0
        case .comfortable: return 1.25
        case .relaxed: return 1.5
        case .spacious: return 2.0
        }
    }

    func value(in layout: LayoutPack) -> CGFloat {
        let unit = layout.spacingUnit.isFinite ? max(layout.spacingUnit, 0) : 0
        return unit * multiplier
    }
}

// BEGIN GENERATED: LayoutPacks (do not edit by hand — run python3 scripts/generate-design-tokens.py)
enum LayoutPacks {
    static let terminal = LayoutPack(
        key: "terminal",
        name: "Terminal",
        subtitle: "Sharp 2dp wireframes, monospace telemetry, command bar",
        navChrome: .bottomTerminal,
        cornerSmall: 4, cornerMedium: 4, cornerLarge: 8,
        borderWidth: 1,
        useVoidBackground: false,
        uppercaseHeaders: true,
        displayDesign: .monospaced, bodyDesign: .monospaced,
        spacingUnit: 12,
        headerLetterSpacing: 1.2,
        headlineWeight: .bold,
        navIndicatorRadius: NavIndicatorRadius(topStart: 4, topEnd: 4, bottomEnd: 4, bottomStart: 4),
        cornerProfile: .sharp,
        densityProfile: .standard,
        motionProfile: .standard
    )

    static let pipBoy = LayoutPack(
        key: "pipboy",
        name: "Pip-Boy",
        subtitle: "CRT wrist console, notched tabs, scanlines & telemetry bar",
        navChrome: .pipBoy,
        cornerSmall: 2, cornerMedium: 2, cornerLarge: 2,
        borderWidth: 1.5,
        useVoidBackground: false,
        uppercaseHeaders: true,
        displayDesign: .monospaced, bodyDesign: .monospaced,
        spacingUnit: 12,
        headerLetterSpacing: 1.3,
        headlineWeight: .bold,
        navIndicatorRadius: NavIndicatorRadius(topStart: 2, topEnd: 2, bottomEnd: 2, bottomStart: 2),
        cornerProfile: .sharp,
        densityProfile: .standard,
        motionProfile: .standard
    )

    static let win95 = LayoutPack(
        key: "win95",
        name: "Windows 95",
        subtitle: "Chiseled 3D beveled frames, classic titlebars & Start taskbar",
        navChrome: .win95Classic,
        cornerSmall: 0, cornerMedium: 0, cornerLarge: 0,
        borderWidth: 1.5,
        useVoidBackground: false,
        uppercaseHeaders: false,
        displayDesign: .default, bodyDesign: .default,
        spacingUnit: 12,
        headerLetterSpacing: 0,
        headlineWeight: .bold,
        navIndicatorRadius: NavIndicatorRadius(topStart: 0, topEnd: 0, bottomEnd: 0, bottomStart: 0),
        cornerProfile: .sharp,
        densityProfile: .standard,
        motionProfile: .standard
    )

    static let swiss = LayoutPack(
        key: "swiss",
        name: "Swiss Grid",
        subtitle: "Strict left rail, zero corner radius, grotesque type & hairline rules",
        navChrome: .swissGrid,
        cornerSmall: 0, cornerMedium: 0, cornerLarge: 0,
        borderWidth: 1,
        useVoidBackground: false,
        uppercaseHeaders: false,
        displayDesign: .default, bodyDesign: .default,
        spacingUnit: 16,
        headerLetterSpacing: 0.2,
        headlineWeight: .semibold,
        navIndicatorRadius: NavIndicatorRadius(topStart: 0, topEnd: 0, bottomEnd: 0, bottomStart: 0),
        cornerProfile: .sharp,
        densityProfile: .comfortable,
        motionProfile: .standard
    )

    static let brutalist = LayoutPack(
        key: "brutalist",
        name: "Brutalist",
        subtitle: "Raw 1dp sharp grid, hard borders, mono display & exposed structure",
        navChrome: .brutalist,
        cornerSmall: 0, cornerMedium: 0, cornerLarge: 0,
        borderWidth: 1,
        useVoidBackground: false,
        uppercaseHeaders: true,
        displayDesign: .monospaced, bodyDesign: .default,
        spacingUnit: 8,
        headerLetterSpacing: 0,
        headlineWeight: .bold,
        navIndicatorRadius: NavIndicatorRadius(topStart: 0, topEnd: 0, bottomEnd: 0, bottomStart: 0),
        cornerProfile: .sharp,
        densityProfile: .compact,
        motionProfile: .standard
    )

    static let skeuomorph = LayoutPack(
        key: "skeuomorph",
        name: "Skeuomorph",
        subtitle: "Soft tactile rounded chrome, filled segmented controls & physical depth",
        navChrome: .skeuomorph,
        cornerSmall: 10, cornerMedium: 12, cornerLarge: 18,
        borderWidth: 1,
        useVoidBackground: false,
        uppercaseHeaders: false,
        displayDesign: .default, bodyDesign: .default,
        spacingUnit: 12,
        headerLetterSpacing: 0.1,
        headlineWeight: .semibold,
        navIndicatorRadius: NavIndicatorRadius(topStart: 8, topEnd: 8, bottomEnd: 8, bottomStart: 8),
        cornerProfile: .rounded,
        densityProfile: .standard,
        motionProfile: .standard
    )

    static let lcars = LayoutPack(
        key: "lcars",
        name: "LCARS",
        subtitle: "LCARS split-frame elbow rail on pure-black void",
        navChrome: .lcarsSplitFrame,
        cornerSmall: 999, cornerMedium: 22, cornerLarge: 28,
        borderWidth: 0,
        useVoidBackground: true,
        uppercaseHeaders: true,
        displayDesign: .default, bodyDesign: .default,
        spacingUnit: 10,
        headerLetterSpacing: 1.5,
        headlineWeight: .bold,
        navIndicatorRadius: NavIndicatorRadius(topStart: 0, topEnd: 999, bottomEnd: 999, bottomStart: 0),
        cornerProfile: .pilled,
        densityProfile: .compact,
        motionProfile: .standard
    )

    static let metro = LayoutPack(
        key: "metro",
        name: "Metro",
        subtitle: "Flat 0dp tiles, oversized typography, top pivot strip",
        navChrome: .topPivot,
        cornerSmall: 0, cornerMedium: 0, cornerLarge: 0,
        borderWidth: 0,
        useVoidBackground: true,
        uppercaseHeaders: false,
        displayDesign: .default, bodyDesign: .default,
        spacingUnit: 14,
        headerLetterSpacing: -0.25,
        headlineWeight: .light,
        navIndicatorRadius: NavIndicatorRadius(topStart: 0, topEnd: 0, bottomEnd: 0, bottomStart: 0),
        cornerProfile: .sharp,
        densityProfile: .compact,
        motionProfile: .standard
    )

    static let frutigerAero = LayoutPack(
        key: "frutiger_aero",
        name: "Frutiger Aero",
        subtitle: "Glossy wet-glass sheen, aurora glow & Vista/7 luminous dock",
        navChrome: .frutigerAero,
        cornerSmall: 12, cornerMedium: 16, cornerLarge: 18,
        borderWidth: 1,
        useVoidBackground: false,
        uppercaseHeaders: false,
        displayDesign: .default, bodyDesign: .default,
        spacingUnit: 14,
        headerLetterSpacing: 0.2,
        headlineWeight: .semibold,
        navIndicatorRadius: NavIndicatorRadius(topStart: 12, topEnd: 12, bottomEnd: 12, bottomStart: 12),
        cornerProfile: .rounded,
        densityProfile: .comfortable,
        motionProfile: .standard
    )

    static let ruleRail = LayoutPack(
        key: "rule_rail",
        name: "Art Deco",
        subtitle: "Architectural side rail, fine hairline rules, sharp 0dp corners",
        navChrome: .leftRail,
        cornerSmall: 0, cornerMedium: 0, cornerLarge: 0,
        borderWidth: 1,
        useVoidBackground: false,
        uppercaseHeaders: true,
        displayDesign: .default, bodyDesign: .default,
        spacingUnit: 11,
        headerLetterSpacing: 1.4,
        headlineWeight: .semibold,
        navIndicatorRadius: NavIndicatorRadius(topStart: 0, topEnd: 0, bottomEnd: 0, bottomStart: 0),
        cornerProfile: .sharp,
        densityProfile: .compact,
        motionProfile: .standard
    )

    static let press = LayoutPack(
        key: "press",
        name: "Press",
        subtitle: "Editorial serif body, ink hairlines, ruled index bar",
        navChrome: .bottomEditorial,
        cornerSmall: 2, cornerMedium: 3, cornerLarge: 6,
        borderWidth: 1,
        useVoidBackground: false,
        uppercaseHeaders: false,
        displayDesign: .default, bodyDesign: .serif,
        spacingUnit: 14,
        headerLetterSpacing: 0.4,
        headlineWeight: .semibold,
        navIndicatorRadius: NavIndicatorRadius(topStart: 2, topEnd: 2, bottomEnd: 2, bottomStart: 2),
        cornerProfile: .sharp,
        densityProfile: .compact,
        motionProfile: .standard
    )

    static let liquidGlass = LayoutPack(
        key: "liquid_glass",
        name: "Liquid Glass",
        subtitle: "Frosted refractive AGSL glass capsules, specular rims & HUD lenses",
        navChrome: .liquidGlass,
        cornerSmall: 14, cornerMedium: 18, cornerLarge: 22,
        borderWidth: 1,
        useVoidBackground: false,
        uppercaseHeaders: false,
        displayDesign: .default, bodyDesign: .default,
        spacingUnit: 14,
        headerLetterSpacing: 0.15,
        headlineWeight: .semibold,
        navIndicatorRadius: NavIndicatorRadius(topStart: 14, topEnd: 14, bottomEnd: 14, bottomStart: 14),
        cornerProfile: .rounded,
        densityProfile: .comfortable,
        motionProfile: .expressive
    )

    static let m3Expressive = LayoutPack(
        key: "m3_expressive",
        name: "Material 3 Expressive",
        subtitle: "Bold pill indicators, expressive type & tactile M3 depth",
        navChrome: .m3Expressive,
        cornerSmall: 12, cornerMedium: 16, cornerLarge: 24,
        borderWidth: 1,
        useVoidBackground: false,
        uppercaseHeaders: false,
        displayDesign: .default, bodyDesign: .default,
        spacingUnit: 14,
        headerLetterSpacing: 0.1,
        headlineWeight: .bold,
        navIndicatorRadius: NavIndicatorRadius(topStart: 999, topEnd: 999, bottomEnd: 999, bottomStart: 999),
        cornerProfile: .rounded,
        densityProfile: .comfortable,
        motionProfile: .standard
    )

    static let cyberpunk = LayoutPack(
        key: "cyberpunk",
        name: "Cyberpunk",
        subtitle: "Wireframe borders, chamfered cuts & HUD telemetry rail",
        navChrome: .cyberpunk,
        cornerSmall: 0, cornerMedium: 0, cornerLarge: 0,
        borderWidth: 1,
        useVoidBackground: false,
        uppercaseHeaders: true,
        displayDesign: .monospaced, bodyDesign: .monospaced,
        spacingUnit: 10,
        headerLetterSpacing: 1.2,
        headlineWeight: .bold,
        navIndicatorRadius: NavIndicatorRadius(topStart: 0, topEnd: 0, bottomEnd: 0, bottomStart: 0),
        cornerProfile: .sharp,
        densityProfile: .compact,
        motionProfile: .expressive
    )

    static let polished = LayoutPack(
        key: "polished",
        name: "Polished / Glass",
        subtitle: "Rounded glass dock, soft surfaces, and airy comfortable spacing",
        navChrome: .bottomDock,
        cornerSmall: 10, cornerMedium: 16, cornerLarge: 22,
        borderWidth: 1,
        useVoidBackground: false,
        uppercaseHeaders: false,
        displayDesign: .default, bodyDesign: .default,
        spacingUnit: 14,
        headerLetterSpacing: 0.2,
        headlineWeight: .semibold,
        navIndicatorRadius: NavIndicatorRadius(topStart: 12, topEnd: 12, bottomEnd: 12, bottomStart: 12),
        cornerProfile: .rounded,
        densityProfile: .comfortable,
        motionProfile: .standard
    )

    static let orbital = LayoutPack(
        key: "orbital",
        name: "Orbital HUD",
        subtitle: "Floating translucent canopy, capsule chips, and wide 3D viewport",
        navChrome: .orbitalHud,
        cornerSmall: 14, cornerMedium: 20, cornerLarge: 26,
        borderWidth: 1,
        useVoidBackground: false,
        uppercaseHeaders: true,
        displayDesign: .default, bodyDesign: .default,
        spacingUnit: 12,
        headerLetterSpacing: 0.8,
        headlineWeight: .bold,
        navIndicatorRadius: NavIndicatorRadius(topStart: 999, topEnd: 999, bottomEnd: 999, bottomStart: 999),
        cornerProfile: .pilled,
        densityProfile: .standard,
        motionProfile: .expressive
    )

    static let compact = LayoutPack(
        key: "compact",
        name: "Compact Dock",
        subtitle: "Ultra-slim spatial dock and rail with tight chrome for maximum world area",
        navChrome: .compactDock,
        cornerSmall: 6, cornerMedium: 10, cornerLarge: 14,
        borderWidth: 1,
        useVoidBackground: false,
        uppercaseHeaders: false,
        displayDesign: .default, bodyDesign: .default,
        spacingUnit: 10,
        headerLetterSpacing: 0.2,
        headlineWeight: .semibold,
        navIndicatorRadius: NavIndicatorRadius(topStart: 6, topEnd: 6, bottomEnd: 6, bottomStart: 6),
        cornerProfile: .rounded,
        densityProfile: .compact,
        motionProfile: .standard
    )

    static let stargate = LayoutPack(
        key: "stargate",
        name: "Stargate Command",
        subtitle: "7-chevron telemetry strip, angular chamfered frames, and tactical sweep dock",
        navChrome: .stargateCommand,
        cornerSmall: 4, cornerMedium: 6, cornerLarge: 10,
        borderWidth: 1,
        useVoidBackground: false,
        uppercaseHeaders: true,
        displayDesign: .default, bodyDesign: .default,
        spacingUnit: 10,
        headerLetterSpacing: 1.2,
        headlineWeight: .bold,
        navIndicatorRadius: NavIndicatorRadius(topStart: 4, topEnd: 4, bottomEnd: 4, bottomStart: 4),
        cornerProfile: .sharp,
        densityProfile: .compact,
        motionProfile: .expressive
    )

    static let winamp = LayoutPack(
        key: "winamp",
        name: "Winamp Classic",
        subtitle: "3D beveled audio chassis with compact monospaced readout and transport dock",
        navChrome: .winampClassic,
        cornerSmall: 0, cornerMedium: 1, cornerLarge: 2,
        borderWidth: 1.5,
        useVoidBackground: false,
        uppercaseHeaders: true,
        displayDesign: .monospaced, bodyDesign: .monospaced,
        spacingUnit: 8,
        headerLetterSpacing: 0.9,
        headlineWeight: .bold,
        navIndicatorRadius: NavIndicatorRadius(topStart: 0, topEnd: 0, bottomEnd: 0, bottomStart: 0),
        cornerProfile: .sharp,
        densityProfile: .compact,
        motionProfile: .standard
    )

    static let pspXmb = LayoutPack(
        key: "psp_xmb",
        name: "PSP XMB",
        subtitle: "Cross-Media icon bar floating over serene wave ribbons with pivot headers",
        navChrome: .pspXmb,
        cornerSmall: 8, cornerMedium: 12, cornerLarge: 16,
        borderWidth: 0,
        useVoidBackground: false,
        uppercaseHeaders: false,
        displayDesign: .default, bodyDesign: .default,
        spacingUnit: 12,
        headerLetterSpacing: 0.4,
        headlineWeight: .light,
        navIndicatorRadius: NavIndicatorRadius(topStart: 8, topEnd: 8, bottomEnd: 8, bottomStart: 8),
        cornerProfile: .rounded,
        densityProfile: .standard,
        motionProfile: .expressive
    )

    static let macAqua = LayoutPack(
        key: "mac_aqua",
        name: "Mac OS Aqua",
        subtitle: "Brushed pinstripe chrome, liquid-gel controls, and floating glass dock",
        navChrome: .macAqua,
        cornerSmall: 8, cornerMedium: 12, cornerLarge: 16,
        borderWidth: 1,
        useVoidBackground: false,
        uppercaseHeaders: false,
        displayDesign: .default, bodyDesign: .default,
        spacingUnit: 12,
        headerLetterSpacing: 0.1,
        headlineWeight: .semibold,
        navIndicatorRadius: NavIndicatorRadius(topStart: 10, topEnd: 10, bottomEnd: 10, bottomStart: 10),
        cornerProfile: .rounded,
        densityProfile: .standard,
        motionProfile: .standard
    )

    /// Backward-compatible layout key aliases from canonical-tokens.json.
    static let layoutAliases: [String: String] = [
        "art-deco": "rule_rail",
        "art_deco": "rule_rail",
        "frutiger-aero": "frutiger_aero",
        "glass": "frutiger_aero",
        "ink-terminal-modern": "terminal",
        "mac-aqua": "mac_aqua",
        "material3": "m3_expressive",
        "modern-glass": "liquid_glass",
        "modern_glass": "liquid_glass",
        "psp-xmb": "psp_xmb",
        "retro-os": "win95",
        "retro_os": "win95",
        "rules": "rule_rail",
        "sweep": "lcars",
        "tiles": "metro",
        "windows-phone-metro": "metro",
    ]

    static let all: [LayoutPack] = [
        terminal,
        pipBoy,
        win95,
        swiss,
        brutalist,
        skeuomorph,
        lcars,
        metro,
        frutigerAero,
        ruleRail,
        press,
        liquidGlass,
        m3Expressive,
        cyberpunk,
        polished,
        orbital,
        compact,
        stargate,
        winamp,
        pspXmb,
        macAqua,
    ]
    static let `default`: LayoutPack = polished

    static func byKey(_ key: String?) -> LayoutPack {
        guard let key else { return `default` }
        let trimmed = key.trimmingCharacters(in: .whitespaces)
        let resolved = layoutAliases[trimmed] ?? SemanticLookPrimitivesPolicy.canonicalAliases[trimmed] ?? trimmed
        return all.first { $0.key == resolved } ?? `default`
    }
}
// END GENERATED: LayoutPacks

/// Palette families per NEW-VERSION-DESIGN.md §7 — the Android
/// PaletteFamily enum, same four families + All.
enum PaletteFamily: String, CaseIterable {
    case all
    case terminalNeon
    case consoleAmber
    case metalJewel
    case daylight

    var label: String {
        switch self {
        case .all: return "All"
        case .terminalNeon: return "Terminal & Neon"
        case .consoleAmber: return "Console & Amber"
        case .metalJewel: return "Metal & Jewel"
        case .daylight: return "Daylight"
        }
    }

    /// The trunk test-tag name (`preset_group_toggle_<name>`) —
    /// the enum case in snake_case, matching Android's
    /// `PaletteFamily.name.lowercase()`.
    var tagName: String {
        switch self {
        case .all: return "all"
        case .terminalNeon: return "terminal_neon"
        case .consoleAmber: return "console_amber"
        case .metalJewel: return "metal_jewel"
        case .daylight: return "daylight"
        }
    }

    /// The preset-group tagline — the Android
    /// `SettingsThemeStyle.presetGroupTagline` strings, verbatim
    /// (mirror cycle 115: collapsible preset groups).
    var tagline: String {
        switch self {
        case .all: return "All curated colour packs across every preset group"
        case .terminalNeon: return "High-contrast telemetry, phosphor & neon dark themes"
        case .consoleAmber: return "LCARS, warm amber, crimson & tactical command palettes"
        case .metalJewel: return "Deep jewel tones paired with gold, silver, bronze & platinum"
        case .daylight: return "High-legibility paper, aero, civic & glacial light themes"
        }
    }

    /// The catalogued tagline key — Android 007b91f0
    /// `presetGroupTaglineRes`, mirror cycle 875.
    var taglineKey: L10nKey {
        switch self {
        case .all: return L10n.Shell.Appearance.paletteTaglineAll
        case .terminalNeon:
            return L10n.Shell.Appearance.paletteTaglineTerminalNeon
        case .consoleAmber:
            return L10n.Shell.Appearance.paletteTaglineConsoleAmber
        case .metalJewel:
            return L10n.Shell.Appearance.paletteTaglineMetalJewel
        case .daylight:
            return L10n.Shell.Appearance.paletteTaglineDaylight
        }
    }

    /// Tagline in the in-app locale, English degradation
    /// when the catalog lookup misses (empty/raw key).
    func localizedTagline(locale: Locale) -> String {
        let resolved = taglineKey.localized(in: locale)
        if resolved.isEmpty || resolved == taglineKey.rawValue {
            return tagline
        }
        return resolved
    }

    /// The preset-group render order — the trunk
    /// `PRESET_GROUP_ORDER`: Terminal & Neon, Console & Amber,
    /// Metal & Jewel, Daylight (`.all` is the filter, never a
    /// group; it renders all four in this order).
    static let presetGroupOrder: [PaletteFamily] = [
        .terminalNeon, .consoleAmber, .metalJewel, .daylight,
    ]
}

/// Metallic gradient stops from Ktheme palette effects metadata.
struct PaletteMetallicGradient: Equatable {
    var base: UInt32
    var highlight: UInt32
    var shadow: UInt32
    var shimmer: UInt32
}

/// Metallic sheen metadata from canonical-tokens.json v4.
struct PaletteMetallicEffect: Equatable {
    var enabled: Bool
    var variant: String
    var gradient: PaletteMetallicGradient?
    var intensity: Double
}

/// Elevation shadow metadata from canonical-tokens.json v4.
struct PaletteShadowEffect: Equatable {
    var enabled: Bool
    var elevation: Double
    var blur: Double
    var color: String
}

/// Frosted backdrop blur metadata from canonical-tokens.json v4.
struct PaletteBlurEffect: Equatable {
    var enabled: Bool
    var radius: Double
}

/// Shimmer sweep metadata from canonical-tokens.json v4.
struct PaletteShimmerEffect: Equatable {
    var enabled: Bool
    var speed: Double
    var intensity: Double
    var angle: Double
}

/// Gradient stop from canonical-tokens.json v4.
struct PaletteGradientStop: Equatable {
    var offset: Double
    var color: UInt32
}

/// Surface gradient metadata from canonical-tokens.json v4.
struct PaletteGradientEffect: Equatable {
    var enabled: Bool
    var angle: Double
    var stops: [PaletteGradientStop]
}

/// Screen/surface overlay metadata from canonical-tokens.json v4.
struct PaletteOverlayEffect: Equatable {
    var enabled: Bool
    var color: UInt32
    var opacity: Double
    var blendMode: String
}

/// Ktheme per-palette visual effects metadata from canonical-tokens.json v4.
struct PaletteEffects: Equatable {
    var metallic: PaletteMetallicEffect?
    var shadows: PaletteShadowEffect?
    var blur: PaletteBlurEffect?
    var shimmer: PaletteShimmerEffect?
    var gradients: PaletteGradientEffect?
    var overlays: PaletteOverlayEffect?

    init(
        metallic: PaletteMetallicEffect? = nil,
        shadows: PaletteShadowEffect? = nil,
        blur: PaletteBlurEffect? = nil,
        shimmer: PaletteShimmerEffect? = nil,
        gradients: PaletteGradientEffect? = nil,
        overlays: PaletteOverlayEffect? = nil
    ) {
        self.metallic = metallic
        self.shadows = shadows
        self.blur = blur
        self.shimmer = shimmer
        self.gradients = gradients
        self.overlays = overlays
    }
}

/// One Ktheme colour pack — the Android PaletteDef class: key,
/// name, light flag, note, token map (0xAARRGGBB), explicit M3
/// surface tokens, and Ktheme effects metadata.
struct PaletteDef: Equatable {
    var key: String
    var name: String
    var light: Bool
    var note: String
    var tokens: [String: UInt32]
    var canonicalFamily: PaletteFamily?
    var surfaceTokens: [String: UInt32]
    var effects: PaletteEffects

    init(
        key: String,
        name: String,
        light: Bool,
        note: String,
        tokens: [String: UInt32],
        canonicalFamily: PaletteFamily? = nil,
        surfaceTokens: [String: UInt32] = [:],
        effects: PaletteEffects = PaletteEffects()
    ) {
        self.key = key
        self.name = name
        self.light = light
        self.note = note
        self.tokens = tokens
        self.canonicalFamily = canonicalFamily
        self.surfaceTokens = surfaceTokens
        self.effects = effects
    }

    /// The token as an RGB colour (missing token → black — the
    /// catalogue is pinned complete by the vectors, so this is a
    /// fail-safe, never a normal path).
    func color(_ token: String) -> LinkpointRGB {
        LinkpointRGB(hex: tokens[token] ?? 0xFF000000)
    }

    /// The token as an RGB colour when explicitly present in `tokens`.
    func optionalColor(_ token: String) -> LinkpointRGB? {
        tokens[token].map(LinkpointRGB.init(hex:))
    }

    /// Explicit M3 tonal surface token when present in `surfaceTokens`.
    func surfaceColor(_ token: String) -> LinkpointRGB? {
        surfaceTokens[token].map(LinkpointRGB.init(hex:))
    }

    /// Palette family from canonical-tokens.json when available, falling back
    /// to key/polarity classification for synthetic or custom palettes.
    var family: PaletteFamily {
        if let canonicalFamily {
            return canonicalFamily
        }
        if light { return .daylight }
        if ["ink", "metro", "noir", "aurora", "slatec", "cyberv", "phosphor", "metro_cyan", "metro_zune", "metro_magenta", "material_design_dark", "liquid_glass_dark", "pipboy_green", "pipboy_blue", "pipboy_white", "synthwave", "cyber_ice", "winamp_classic", "vaporwave", "vaulttec"].contains(key) {
            return .terminalNeon
        }
        if ["lcars", "amber", "crimson", "obsidian_copper", "lcars_tng", "lcars_blue", "stargate_atlantis", "stargate_sg1", "forest", "royalb", "pipboy_amber", "lcars_picard", "stargate_destiny", "aero_aurora", "cassette"].contains(key) {
            return .consoleAmber
        }
        return .metalJewel
    }
}

/// The resolved colour scheme for one palette × layout pair — the
/// Material 3 slots Android's `buildLinkpointColorScheme` fills,
/// as RGB values. Every slot is set (no Material default purple /
/// grey bleed); text pairs are WCAG-enforced by the builder.
struct LinkpointScheme: Equatable {
    var primary: LinkpointRGB
    var onPrimary: LinkpointRGB
    var primaryContainer: LinkpointRGB
    var onPrimaryContainer: LinkpointRGB
    var inversePrimary: LinkpointRGB
    var secondary: LinkpointRGB
    var onSecondary: LinkpointRGB
    var secondaryContainer: LinkpointRGB
    var onSecondaryContainer: LinkpointRGB
    var tertiary: LinkpointRGB
    var onTertiary: LinkpointRGB
    var tertiaryContainer: LinkpointRGB
    var onTertiaryContainer: LinkpointRGB
    var background: LinkpointRGB
    var onBackground: LinkpointRGB
    var surface: LinkpointRGB
    var onSurface: LinkpointRGB
    var surfaceVariant: LinkpointRGB
    var onSurfaceVariant: LinkpointRGB
    var surfaceTint: LinkpointRGB
    var inverseSurface: LinkpointRGB
    var inverseOnSurface: LinkpointRGB
    var error: LinkpointRGB
    var onError: LinkpointRGB
    var errorContainer: LinkpointRGB
    var onErrorContainer: LinkpointRGB
    var outline: LinkpointRGB
    var outlineVariant: LinkpointRGB
    var scrim: LinkpointRGB
    var surfaceBright: LinkpointRGB
    var surfaceDim: LinkpointRGB
    var surfaceContainerLowest: LinkpointRGB
    var surfaceContainerLow: LinkpointRGB
    var surfaceContainer: LinkpointRGB
    var surfaceContainerHigh: LinkpointRGB
    var surfaceContainerHighest: LinkpointRGB
}

/// Android `ContainerTone` (Theme.kt:232-237): semantic
/// container families backed by AA-verified pairs.
enum ContainerTone: Equatable {
    case primary, secondary, tertiary, error
}

/// A translucent container tint: `color` at `alpha` over
/// the sheet backdrop (LinkpointRGB itself stays opaque).
struct SubtleContainerTint: Equatable {
    var color: LinkpointRGB
    var alpha: Double
}

/// Android `ContrastSafeContainerColors`
/// (Theme.kt:340-345): an opaque container/content
/// pair verified at >= 4.5:1 WCAG 2.1 AA contrast.
/// LinkpointRGB carries no alpha, so opacity is
/// structural here -- a host cannot accidentally
/// render this pair translucent.
struct ContrastSafeContainerColors: Equatable {
    var container: LinkpointRGB
    var content: LinkpointRGB
}

extension LinkpointScheme {
    /// Android `ColorScheme.opaqueContainerColors`
    /// (Theme.kt:351-375, read live at f9218c0a):
    /// the tone's container/on-container pair at
    /// full opacity, for high-emphasis surfaces
    /// (active shell tabs, alert banners, status
    /// cards, badges) -- and, since Android
    /// fe1e84c6, the script-dialog modal controls
    /// under wireframe HUD chrome. Distinct from
    /// `subtleContainerTint`, which is the
    /// translucent arm for non-wireframe packs.
    func opaqueContainerColors(
        tone: ContainerTone
    ) -> ContrastSafeContainerColors {
        switch tone {
        case .primary:
            return ContrastSafeContainerColors(
                container: primaryContainer,
                content: onPrimaryContainer)
        case .secondary:
            return ContrastSafeContainerColors(
                container: secondaryContainer,
                content: onSecondaryContainer)
        case .tertiary:
            return ContrastSafeContainerColors(
                container: tertiaryContainer,
                content: onTertiaryContainer)
        case .error:
            return ContrastSafeContainerColors(
                container: errorContainer,
                content: onErrorContainer)
        }
    }

    /// Android `MAX_SUBTLE_CONTAINER_TINT_ALPHA` (Theme.kt:229).
    static let maxSubtleContainerTintAlpha = 0.22

    /// Android `ColorScheme.subtleContainerTint`
    /// (Theme.kt:280-324, read live @5b5ac291): the tone's
    /// container colour at up to 0.22 alpha, binary-searched
    /// down (10 rounds) until every tone foreground keeps
    /// WCAG AA text contrast over both `surface` and
    /// `surfaceContainerHigh` backdrops. Compositing over
    /// an opaque backdrop is `blend(backdrop, base, alpha)`.
    func subtleContainerTint(
        tone: ContainerTone,
        alpha: Double = LinkpointScheme.maxSubtleContainerTintAlpha
    ) -> SubtleContainerTint {
        let base: LinkpointRGB
        let foregrounds: [LinkpointRGB]
        switch tone {
        case .primary:
            base = primaryContainer
            foregrounds = [onSurface, onSurfaceVariant, primary]
        case .secondary:
            base = secondaryContainer
            foregrounds = [onSurface, onSurfaceVariant, primary, secondary]
        case .tertiary:
            base = tertiaryContainer
            foregrounds = [onSurface, onSurfaceVariant, primary, tertiary]
        case .error:
            base = errorContainer
            foregrounds = [onSurface, onSurfaceVariant, primary, error]
        }
        let capped = min(max(alpha, 0), Self.maxSubtleContainerTintAlpha)
        if capped <= 0 {
            return SubtleContainerTint(color: base, alpha: 0)
        }
        let backdrops = [surface, surfaceContainerHigh]
        func meetsAA(_ candidate: Double) -> Bool {
            backdrops.allSatisfy { backdrop in
                let composited = ColorContrast.blend(
                    backdrop, base, fraction: candidate
                )
                return foregrounds.allSatisfy {
                    ColorContrast.contrastRatio($0, composited)
                        >= ColorContrast.wcagAAText
                }
            }
        }
        if meetsAA(capped) {
            return SubtleContainerTint(color: base, alpha: capped)
        }
        var lo = 0.0
        var hi = capped
        for _ in 0 ..< 10 {
            let mid = (lo + hi) * 0.5
            if meetsAA(mid) { lo = mid } else { hi = mid }
        }
        return SubtleContainerTint(color: base, alpha: lo)
    }
}

/// The extra tokens a palette carries beyond the scheme — the
/// Android LinkpointColors class, same fields.
struct LinkpointExtraColors: Equatable {
    var ok: LinkpointRGB
    var warn: LinkpointRGB
    var info: LinkpointRGB
    var sky1: LinkpointRGB
    var sky2: LinkpointRGB
    var ground: LinkpointRGB
    var ground2: LinkpointRGB
    var badge: LinkpointRGB
    var onBadge: LinkpointRGB
    var onOk: LinkpointRGB
    var onWarn: LinkpointRGB
    var onInfo: LinkpointRGB
    var mutedOnSurface: LinkpointRGB
    var isLight: Bool
}

/// Pure, unit-testable scheme builder for any palette × layout pair
/// — a direct transliteration of Android's
/// `buildLinkpointColorScheme` (Theme.kt). Maps every slot and
/// enforces WCAG 2.1 contrast automatically via ColorContrast
/// (design §7). A layout with `useVoidBackground` forces the pure
/// black void (bg black, surf 0E0E14, surf2 1A1A24) and dark bar
/// polarity regardless of palette polarity.
/// Ensures high-contrast surfaces have enough luminance headroom against the
/// opposite extreme (`.white` for dark themes, `.black` for light themes) so
/// 7.0:1 text tokens and 15%-tinted capsules always reach WCAG AAA while
/// preserving the palette's hue.
private func highContrastSurface(
    _ surface: LinkpointRGB,
    effectiveLight: Bool,
    headroom: Double
) -> LinkpointRGB {
    let extreme: LinkpointRGB = effectiveLight ? .black : .white
    return ColorContrast.ensureMinContrast(fg: surface, bg: extreme, minRatio: headroom)
}

func buildLinkpointScheme(
    palette: PaletteDef,
    layout: LayoutPack = LayoutPacks.default,
    highContrast: Bool = false
) -> LinkpointScheme {
    let forceVoid = layout.useVoidBackground
    let effectiveLight = palette.light && !forceVoid
    let textMinRatio = highContrast ? ColorContrast.wcagAAAText : ColorContrast.wcagAAText
    let chromeMinRatio = highContrast ? ColorContrast.wcagHighContrastChrome : ColorContrast.wcagAAChrome

    let baseBg: LinkpointRGB = forceVoid ? .black : palette.color("bg")
    let baseSurf: LinkpointRGB = forceVoid ? LinkpointRGB(hex: 0xFF0E0E14) : palette.color("surf")
    let baseSurf2: LinkpointRGB = forceVoid ? LinkpointRGB(hex: 0xFF1A1A24) : palette.color("surf2")
    let rawBg: LinkpointRGB = highContrast
        ? highContrastSurface(baseBg, effectiveLight: effectiveLight, headroom: 10.5)
        : baseBg
    let rawSurf: LinkpointRGB = highContrast
        ? highContrastSurface(baseSurf, effectiveLight: effectiveLight, headroom: 10.5)
        : baseSurf
    let rawSurf2: LinkpointRGB = highContrast
        ? highContrastSurface(baseSurf2, effectiveLight: effectiveLight, headroom: 8.0)
        : baseSurf2
    func resolveExplicitSurface(_ token: String, fallback: LinkpointRGB, headroom: Double) -> LinkpointRGB {
        if forceVoid { return fallback }
        guard let explicit = palette.surfaceColor(token) else { return fallback }
        return highContrast
            ? highContrastSurface(explicit, effectiveLight: effectiveLight, headroom: headroom)
            : explicit
    }

    let derivedSurfLow = ColorContrast.blend(rawBg, rawSurf, fraction: 0.55)
    let surfLow = resolveExplicitSurface("surfaceContainerLow", fallback: derivedSurfLow, headroom: 10.5)
    let surfDefault = resolveExplicitSurface("surfaceContainer", fallback: rawSurf, headroom: 10.5)
    let surfHigh = resolveExplicitSurface("surfaceContainerHigh", fallback: rawSurf2, headroom: 8.0)
    let accentSurfaces = [rawBg, rawSurf, surfLow, rawSurf2, surfHigh]

    let rawInk: LinkpointRGB = (forceVoid && palette.light)
        ? LinkpointRGB(hex: 0xFFF4F6FA) : palette.color("ink")
    let rawInk2: LinkpointRGB = (forceVoid && palette.light)
        ? LinkpointRGB(hex: 0xFFC2C9D6) : palette.color("ink2")

    let ink = ColorContrast.ensureMinContrastAgainstBoth(
        rawInk, bg1: rawBg, bg2: rawSurf, minRatio: textMinRatio
    )
    let ink2 = ColorContrast.ensureMinContrastAgainstBoth(
        rawInk2, bg1: rawBg, bg2: rawSurf, minRatio: textMinRatio
    )

    let pri = ColorContrast.ensureMinContrastAgainstAll(
        palette.color("pri"), backgrounds: accentSurfaces, minRatio: textMinRatio
    )
    let onPri = ColorContrast.bestOnColor(
        container: pri, preferred: palette.color("onpri"), alternate: ink, minRatio: textMinRatio
    )

    let rawPriC: LinkpointRGB = (forceVoid && palette.light)
        ? ColorContrast.blend(pri, rawBg, fraction: 0.72) : palette.color("priC")
    let onPriC = ColorContrast.bestOnColor(
        container: rawPriC, preferred: palette.color("onpriC"), alternate: ink, minRatio: textMinRatio
    )

    let sec = ColorContrast.ensureMinContrastAgainstAll(
        palette.color("sec"), backgrounds: accentSurfaces, minRatio: textMinRatio
    )
    let onSec = ColorContrast.bestOnColor(
        container: sec, preferred: palette.color("onsec"), alternate: ink, minRatio: textMinRatio
    )

    let secContainer: LinkpointRGB = effectiveLight
        ? ColorContrast.blend(sec, rawSurf, fraction: 0.76)
        : ColorContrast.blend(sec, rawSurf2, fraction: 0.65)
    let onSecContainer = ColorContrast.bestOnColor(
        container: secContainer, preferred: ink, alternate: rawBg, minRatio: textMinRatio
    )

    let tert = ColorContrast.ensureMinContrastAgainstAll(
        palette.color("sec2"), backgrounds: accentSurfaces, minRatio: textMinRatio
    )
    let onTert = ColorContrast.bestOnColor(
        container: tert, preferred: rawBg, alternate: ink, minRatio: textMinRatio
    )

    let tertContainer: LinkpointRGB = effectiveLight
        ? ColorContrast.blend(tert, rawSurf, fraction: 0.78)
        : ColorContrast.blend(tert, rawSurf2, fraction: 0.68)
    let onTertContainer = ColorContrast.bestOnColor(
        container: tertContainer, preferred: ink, alternate: rawBg, minRatio: textMinRatio
    )

    let err = ColorContrast.ensureMinContrastAgainstBoth(
        palette.color("err"), bg1: rawBg, bg2: rawSurf, minRatio: textMinRatio
    )
    let preferredOnErr = palette.optionalColor("onerr") ?? (effectiveLight ? .white : rawBg)
    let onErr = ColorContrast.bestOnColor(
        container: err, preferred: preferredOnErr, alternate: ink, minRatio: textMinRatio
    )
    let errContainer: LinkpointRGB = effectiveLight
        ? ColorContrast.blend(err, .white, fraction: 0.84)
        : ColorContrast.blend(err, rawBg, fraction: 0.72)
    let onErrContainer = ColorContrast.bestOnColor(
        container: errContainer, preferred: ink, alternate: err, minRatio: textMinRatio
    )

    let rawOutv: LinkpointRGB = forceVoid
        ? ColorContrast.blend(pri, rawSurf2, fraction: 0.55) : palette.color("outv")
    let outv = ColorContrast.ensureMinContrastAgainstAll(
        rawOutv, backgrounds: [rawBg, rawSurf, surfLow], minRatio: chromeMinRatio
    )

    let derivedSurfLowest: LinkpointRGB = effectiveLight ? .white : rawBg
    let derivedSurfHighest: LinkpointRGB = effectiveLight
        ? ColorContrast.blend(rawSurf2, ink, fraction: 0.08)
        : ColorContrast.blend(rawSurf2, ink, fraction: 0.10)
    let derivedSurfDim: LinkpointRGB = effectiveLight
        ? ColorContrast.blend(rawBg, ink, fraction: 0.06) : rawBg
    let derivedSurfBright: LinkpointRGB = effectiveLight ? .white : derivedSurfHighest

    let surfLowest = resolveExplicitSurface("surfaceContainerLowest", fallback: derivedSurfLowest, headroom: 10.5)
    let surfHighest = resolveExplicitSurface("surfaceContainerHighest", fallback: derivedSurfHighest, headroom: 8.0)
    let surfDim = resolveExplicitSurface("surfaceDim", fallback: derivedSurfDim, headroom: 10.5)
    let surfBright = resolveExplicitSurface("surfaceBright", fallback: derivedSurfBright, headroom: 8.0)

    let inverseSurface = ink
    let inverseOnSurface = ColorContrast.bestOnColor(
        container: inverseSurface, preferred: rawBg, alternate: rawSurf, minRatio: textMinRatio
    )
    let inversePrimary = ColorContrast.ensureMinContrast(
        fg: pri, bg: inverseSurface, minRatio: chromeMinRatio
    )

    return LinkpointScheme(
        primary: pri,
        onPrimary: onPri,
        primaryContainer: rawPriC,
        onPrimaryContainer: onPriC,
        inversePrimary: inversePrimary,
        secondary: sec,
        onSecondary: onSec,
        secondaryContainer: secContainer,
        onSecondaryContainer: onSecContainer,
        tertiary: tert,
        onTertiary: onTert,
        tertiaryContainer: tertContainer,
        onTertiaryContainer: onTertContainer,
        background: rawBg,
        onBackground: ink,
        surface: rawSurf,
        onSurface: ink,
        surfaceVariant: rawSurf2,
        onSurfaceVariant: ink2,
        surfaceTint: pri,
        inverseSurface: inverseSurface,
        inverseOnSurface: inverseOnSurface,
        error: err,
        onError: onErr,
        errorContainer: errContainer,
        onErrorContainer: onErrContainer,
        outline: ink2,
        outlineVariant: outv,
        scrim: .black,
        surfaceBright: surfBright,
        surfaceDim: surfDim,
        surfaceContainerLowest: surfLowest,
        surfaceContainerLow: surfLow,
        surfaceContainer: surfDefault,
        surfaceContainerHigh: surfHigh,
        surfaceContainerHighest: surfHighest
    )
}

/// Pure, unit-testable extra-tokens builder — a direct
/// transliteration of Android's `buildLinkpointExtraColors`.
/// Cycle 81 (PR #7 follow-up) lands the `1440e2c4` status-token
/// pass: `ok`/`warn`/`info`/`badge` are enforced to 3.0 chrome
/// against the elevated panel container `surf2`
/// (`surfaceContainerHigh`) as well as `bg` and `surf` — three
/// surfaces, not two. The enforcement is sequential, exactly as
/// Android's `statusToken` does it: `ensureMinContrastAgainstBoth`
/// over bg/surf first, then `ensureMinContrast` over surf2.
func buildLinkpointExtraColors(
    palette: PaletteDef,
    layout: LayoutPack = LayoutPacks.default,
    highContrast: Bool = false
) -> LinkpointExtraColors {
    let forceVoid = layout.useVoidBackground
    let effectiveLight = palette.light && !forceVoid
    let textMinRatio = highContrast ? ColorContrast.wcagAAAText : ColorContrast.wcagAAText
    let baseBg: LinkpointRGB = forceVoid ? .black : palette.color("bg")
    let baseSurf: LinkpointRGB = forceVoid ? LinkpointRGB(hex: 0xFF0E0E14) : palette.color("surf")
    // The elevated panel container (== the scheme's
    // surfaceContainerHigh): status tokens are drawn as text and
    // accents on tool-panel containers, not only on bg/surf, so
    // they must hold chrome contrast against this third surface too.
    let baseSurf2: LinkpointRGB = forceVoid ? LinkpointRGB(hex: 0xFF1A1A24) : palette.color("surf2")
    let bg: LinkpointRGB = highContrast
        ? highContrastSurface(baseBg, effectiveLight: effectiveLight, headroom: 10.5)
        : baseBg
    let surf: LinkpointRGB = highContrast
        ? highContrastSurface(baseSurf, effectiveLight: effectiveLight, headroom: 10.5)
        : baseSurf
    let surf2: LinkpointRGB = highContrast
        ? highContrastSurface(baseSurf2, effectiveLight: effectiveLight, headroom: 8.0)
        : baseSurf2
    let surfLow = ColorContrast.blend(bg, surf, fraction: 0.55)
    let statusSurfaces = [bg, surf, surfLow, surf2]
    let ink = ColorContrast.ensureMinContrastAgainstBoth(
        (forceVoid && palette.light) ? LinkpointRGB(hex: 0xFFF4F6FA) : palette.color("ink"),
        bg1: bg, bg2: surf, minRatio: textMinRatio
    )
    let ink2 = ColorContrast.ensureMinContrastAgainstBoth(
        (forceVoid && palette.light) ? LinkpointRGB(hex: 0xFFC2C9D6) : palette.color("ink2"),
        bg1: bg, bg2: surf, minRatio: textMinRatio
    )

    func statusToken(_ raw: LinkpointRGB) -> LinkpointRGB {
        ColorContrast.ensureMinContrastAgainstAll(
            raw, backgrounds: statusSurfaces, minRatio: textMinRatio
        )
    }
    let ok = statusToken(palette.color("ok"))
    let warn = statusToken(palette.color("warn"))
    let info = statusToken(palette.color("info"))
    let badge = statusToken(palette.color("bdg"))
    let onBadge = ColorContrast.bestOnColor(
        container: badge, preferred: palette.color("onbdg"), alternate: ink, minRatio: textMinRatio
    )
    let onOk = ColorContrast.bestOnColor(
        container: ok, preferred: palette.optionalColor("onok") ?? bg, alternate: ink, minRatio: textMinRatio
    )
    let onWarn = ColorContrast.bestOnColor(
        container: warn, preferred: palette.optionalColor("onwarn") ?? bg, alternate: ink, minRatio: textMinRatio
    )
    let onInfo = ColorContrast.bestOnColor(
        container: info, preferred: bg, alternate: ink, minRatio: textMinRatio
    )
    let mutedOnSurface = ColorContrast.ensureMinContrastAgainstAll(
        palette.optionalColor("muted") ?? ColorContrast.blend(ink2, surf, fraction: 0.20),
        backgrounds: statusSurfaces,
        minRatio: textMinRatio
    )

    return LinkpointExtraColors(
        ok: ok,
        warn: warn,
        info: info,
        sky1: palette.color("sky1"),
        sky2: palette.color("sky2"),
        ground: palette.color("gnd"),
        ground2: palette.color("gnd2"),
        badge: badge,
        onBadge: onBadge,
        onOk: onOk,
        onWarn: onWarn,
        onInfo: onInfo,
        mutedOnSurface: mutedOnSurface,
        isLight: effectiveLight
    )
}

/// Semantic status roles for status text, icons, presence dots, borders,
/// tinted containers, and prominent status controls.
enum LinkpointStatusRole: String, CaseIterable, Equatable, Hashable {
    case positive
    case warning
    case error
    case neutral
}

/// Contrast-verified color bundle for a semantic status role on a theme surface.
struct LinkpointStatusTokens: Equatable {
    /// Foreground color for status text (>= 4.5:1 AA, >= 7.0:1 AAA in high contrast).
    let foreground: LinkpointRGB
    /// Non-text color for icons, dots, and borders (>= 3.0:1 AA, >= 4.5:1 AAA in high contrast).
    let chrome: LinkpointRGB
    /// Tinted container background composited over the surface.
    let containerBackground: LinkpointRGB
    /// Foreground color for text inside the tinted container (>= 4.5:1 AA, >= 7.0:1 AAA in high contrast).
    let containerForeground: LinkpointRGB
    /// Border color for the tinted container (>= 3.0:1 AA, >= 4.5:1 AAA against surface and container).
    let containerBorder: LinkpointRGB
    /// High-contrast foreground color for text drawn on a solid `foreground` fill.
    let onSolid: LinkpointRGB
}

/// One resolved theme: palette + layout + their built scheme and
/// extra tokens. The bridge publishes the current theme; views read
/// it from the environment.
struct LinkpointTheme: Equatable {
    var palette: PaletteDef
    var layout: LayoutPack
    var scheme: LinkpointScheme
    var extra: LinkpointExtraColors
    /// Whether Liquid Glass AGSL refractive shaders, frosted blur, and animated silk-wave effects are enabled — the Android `LocalGlassEffectsEnabled` (Theme.kt:58-60). Default true, matching Android; the bridge publishes the per-account stored value.
    var glassEffectsEnabled: Bool
    /// Whether WCAG 2.2 AAA high-contrast boost (7.0:1 text, 4.5:1 chrome, >= 2.0 pt card borders) is active.
    var highContrast: Bool = false

    static let `default` = resolve(paletteKey: nil, layoutKey: nil)

    static func resolve(
        paletteKey: String?,
        layoutKey: String?,
        glassEffectsEnabled: Bool = true,
        highContrast: Bool = false,
        customTheme: CustomTheme? = nil
    ) -> LinkpointTheme {
        let basePalette = Palettes.byKey(paletteKey)
        let palette = CustomThemeCodec.mergeWithPalette(base: basePalette, customTheme: customTheme)
        let layout = LayoutPacks.byKey(layoutKey)
        return LinkpointTheme(
            palette: palette,
            layout: layout,
            scheme: buildLinkpointScheme(palette: palette, layout: layout, highContrast: highContrast),
            extra: buildLinkpointExtraColors(palette: palette, layout: layout, highContrast: highContrast),
            glassEffectsEnabled: glassEffectsEnabled,
            highContrast: highContrast
        )
    }

    /// Card outline stroke width: raises thin hairlines to at least 2.0 pt in high-contrast mode.
    var effectiveCardBorderWidth: CGFloat {
        highContrast ? max(layout.borderWidth, 2.0) : layout.borderWidth
    }

    /// Resolves a semantic spacing role against the active layout pack's `spacingUnit`.
    func spacing(_ role: LinkpointSpacingRole) -> CGFloat {
        layout.spacing(role)
    }

    /// Resolves a semantic corner role against the active layout pack.
    func cornerRadius(_ role: LinkpointCornerRole) -> CGFloat {
        layout.cornerRadius(role)
    }

    /// Returns a `RoundedRectangle` sized to the active layout pack's corner radius for `role`.
    func roundedRectangle(
        _ role: LinkpointCornerRole,
        style: RoundedCornerStyle = .continuous
    ) -> RoundedRectangle {
        layout.roundedRectangle(role, style: style)
    }

    /// Interactive-control border floor (Android 2248411f:
    /// `controlBorderWidth = layout.borderWidth.coerceAtLeast(
    /// if (highContrast) 2.dp else 1.dp)`). Borderless packs
    /// (borderWidth 0) and hairline packs (0.75) therefore still
    /// draw a visible touch-control outline; non-interactive
    /// card/separator hairlines keep `effectiveCardBorderWidth`
    /// / their own widths and are not floored by this token.
    var controlBorderWidth: CGFloat {
        let packWidth = layout.borderWidth.isFinite
            ? layout.borderWidth : 0
        return max(packWidth, highContrast ? 2.0 : 1.0)
    }

    /// Width for an interactive border stroke (Android
    /// `ResolvedLook.borderStroke(enforceMinWidth = true)`):
    /// a non-transparent stroke is clamped to at least
    /// `controlBorderWidth` so it cannot collapse to 0 in a
    /// borderless pack. A transparent stroke (an inactive
    /// tab's `.clear` overlay reserving its geometry) and an
    /// explicit `enforceMinWidth: false` opt-out (the Metro
    /// top-pivot 0.5 pt tile hairline) keep the requested
    /// width verbatim. Non-finite requests resolve to 0
    /// before the floor, never to an unbounded stroke.
    func borderStrokeWidth(
        requested: CGFloat,
        isTransparent: Bool = false,
        enforceMinWidth: Bool = true
    ) -> CGFloat {
        let width = requested.isFinite ? requested : 0
        guard enforceMinWidth, !isTransparent else { return width }
        return max(width, controlBorderWidth)
    }

    /// Resolves a translucent SwiftUI material to an opaque themed surface
    /// whenever Apple Reduce Transparency or disabled glass effects are active.
    func translucentSurfaceStyle(
        _ material: Material,
        reduceTransparency: Bool
    ) -> AnyShapeStyle {
        if reduceTransparency || !glassEffectsEnabled {
            return AnyShapeStyle(scheme.surface.color)
        }
        return AnyShapeStyle(material)
    }

    /// Resolves a SwiftUI `.bar` background to an opaque themed surface
    /// whenever Apple Reduce Transparency or disabled glass effects are active.
    func translucentBarStyle(
        reduceTransparency: Bool
    ) -> AnyShapeStyle {
        if reduceTransparency || !glassEffectsEnabled {
            return AnyShapeStyle(scheme.surface.color)
        }
        return AnyShapeStyle(Material.bar)
    }

    /// Resolves a translucent surface alpha to `1.0` (fully opaque) whenever
    /// Apple Reduce Transparency or disabled glass effects are active.
    func resolvedSurfaceAlpha(
        _ alpha: Double,
        reduceTransparency: Bool
    ) -> Double {
        if reduceTransparency || !glassEffectsEnabled {
            return 1.0
        }
        return min(max(alpha, 0.0), 1.0)
    }

    /// Resolves a translucent scrim fill color to an opaque fill whenever
    /// Apple Reduce Transparency or disabled glass effects are active.
    func scrimSurfaceColor(
        _ rgb: LinkpointRGB,
        opacity: Double,
        reduceTransparency: Bool
    ) -> Color {
        rgb.color.opacity(
            resolvedSurfaceAlpha(opacity, reduceTransparency: reduceTransparency)
        )
    }

    /// The accent slots a matched on-colour can be resolved for —
    /// the Android `ThemedToolChrome.onColorFor` mapping, as an enum
    /// instead of a colour-equality match (Swift has no cheap
    /// `Color`-identity for these slots, and an enum cannot be
    /// misread). Primary and any custom accent fall back to
    /// `onPrimary`, exactly as Android does.
    enum LinkpointAccent {
        case primary
        case secondary
        case tertiary
        case error
        case ok
        case warn
        case info
        case badge
        /// Any accent that is none of the slots above.
        case custom
    }

    /// A section header in the pack's casing (uppercase packs
    /// shout; the rest use the text as written).
    func header(_ text: String) -> String {
        layout.uppercaseHeaders ? text.uppercased() : text
    }

    /// The accent for one preset group — the Android
    /// `SettingsThemeStyle.presetGroupAccent` mapping, verbatim
    /// (mirror cycle 115: collapsible preset groups): All and
    /// Console & Amber take the primary, Terminal & Neon the
    /// extra `info` token, Metal & Jewel the tertiary, Daylight
    /// the secondary.
    func presetGroupAccent(_ family: PaletteFamily) -> LinkpointRGB {
        switch family {
        case .all: return scheme.primary
        case .terminalNeon: return extra.info
        case .consoleAmber: return scheme.primary
        case .metalJewel: return scheme.tertiary
        case .daylight: return scheme.secondary
        }
    }

    /// Returns a WCAG AA (4.5:1) — or AAA (7.0:1) in high-contrast mode —
    /// legible foreground for a capsule tinted with `accent` at `alpha` over `surface`.
    func tintedCapsuleForeground(
        _ accent: LinkpointRGB,
        on surface: LinkpointRGB,
        alpha: Double = 0.15
    ) -> LinkpointRGB {
        ColorContrast.ensureMinContrastOnTintedSurface(
            fg: accent,
            surface: surface,
            tintAlpha: alpha,
            minRatio: highContrast ? ColorContrast.wcagAAAText : ColorContrast.wcagAAText
        )
    }

    /// The foreground token the theme pairs with `accent` when it
    /// is one of the scheme's or Linkpoint's accent slots
    /// (secondary / tertiary / error / ok / warn / info / badge).
    /// Falls back to `onPrimary` for the primary slot and any
    /// custom accent. Never put `onPrimary` over a non-primary
    /// accent: pre-`1440e2c4` the worst case was 1.73:1 (onPrimary
    /// vs tertiary at 90% alpha); the matched colour holds ≥3.92:1
    /// at 90% alpha and ≥4.5:1 solid. Call sites: HUD-chip active
    /// labels and tool-panel (LCARS) titles — the iOS equivalents
    /// of Android's `ThemedHudChip` / `ThemedToolPanel`.
    func onColor(for accent: LinkpointAccent) -> LinkpointRGB {
        switch accent {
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

    /// Composite a translucent `accent` fill (default 0.15 alpha) over
    /// `base` (default `scheme.surface`) to obtain the effective opaque
    /// capsule background colour.
    func tintedCapsuleBackground(
        for accent: LinkpointRGB,
        alpha: Double = 0.15,
        over base: LinkpointRGB? = nil
    ) -> LinkpointRGB {
        ColorContrast.blend(base ?? scheme.surface, accent, fraction: alpha)
    }

    /// Legible foreground colour for text drawn over a tinted capsule
    /// (`accent` at `alpha` over `scheme.surface`), clamped to WCAG AA
    /// normal text (4.5:1) — or AAA (7.0:1) in high-contrast mode —
    /// via `ColorContrast.ensureMinContrast`.
    func tintedCapsuleForeground(
        for accent: LinkpointRGB,
        alpha: Double = 0.15,
        over base: LinkpointRGB? = nil
    ) -> LinkpointRGB {
        let effectiveBg = tintedCapsuleBackground(for: accent, alpha: alpha, over: base)
        return ColorContrast.ensureMinContrast(
            fg: accent,
            bg: effectiveBg,
            minRatio: highContrast ? ColorContrast.wcagAAAText : ColorContrast.wcagAAText
        )
    }

    /// Resolves contrast-clamped semantic status tokens for `role`, applying
    /// Okabe-Ito colourblind remapping when `colourblindPreset` is active and
    /// enforcing WCAG AA (4.5:1 text / 3.0:1 chrome) or AAA high-contrast
    /// (7.0:1 text / 4.5:1 chrome) against `surface` and tinted containers.
    func statusTokens(
        for role: LinkpointStatusRole,
        colourblindPreset: AccessibilityColourblindPreset = .off,
        highContrast: Bool? = nil,
        on surface: LinkpointRGB? = nil,
        containerAlpha: Double = 0.15
    ) -> LinkpointStatusTokens {
        let effectiveHighContrast = self.highContrast || (highContrast ?? false)
        let targetSurface = surface ?? scheme.surface
        let textMinRatio = effectiveHighContrast ? ColorContrast.wcagAAAText : ColorContrast.wcagAAText
        let chromeMinRatio = effectiveHighContrast ? ColorContrast.wcagHighContrastChrome : ColorContrast.wcagAAChrome

        let baseToken: LinkpointRGB
        switch role {
        case .positive: baseToken = extra.ok
        case .warning: baseToken = extra.warn
        case .error: baseToken = scheme.error
        case .neutral: baseToken = scheme.onSurfaceVariant
        }

        let rawAccent = AccessibilityCueColors.statusRGB(for: role, preset: colourblindPreset) ?? baseToken
        let foreground = ColorContrast.ensureMinContrast(
            fg: rawAccent,
            bg: targetSurface,
            minRatio: textMinRatio
        )
        let chrome = ColorContrast.ensureMinContrast(
            fg: rawAccent,
            bg: targetSurface,
            minRatio: chromeMinRatio
        )
        let containerBackground = tintedCapsuleBackground(
            for: foreground,
            alpha: containerAlpha,
            over: targetSurface
        )
        let baseContainerForeground = tintedCapsuleForeground(
            for: foreground,
            alpha: containerAlpha,
            over: targetSurface
        )
        let containerForeground = ColorContrast.ensureMinContrast(
            fg: baseContainerForeground,
            bg: containerBackground,
            minRatio: textMinRatio
        )
        let containerBorder = ColorContrast.ensureMinContrastAgainstBoth(
            foreground,
            bg1: targetSurface,
            bg2: containerBackground,
            minRatio: chromeMinRatio
        )
        let onSolid = ColorContrast.bestOnColor(
            container: foreground,
            preferred: scheme.background,
            alternate: scheme.onSurface,
            minRatio: textMinRatio
        )

        return LinkpointStatusTokens(
            foreground: foreground,
            chrome: chrome,
            containerBackground: containerBackground,
            containerForeground: containerForeground,
            containerBorder: containerBorder,
            onSolid: onSolid
        )
    }

    /// Resolved foreground `Color` for status text (>= 4.5:1 AA, >= 7.0:1 AAA in high contrast).
    func statusColor(
        _ role: LinkpointStatusRole,
        colourblindPreset: AccessibilityColourblindPreset = .off,
        highContrast: Bool? = nil,
        on surface: LinkpointRGB? = nil
    ) -> Color {
        statusTokens(
            for: role,
            colourblindPreset: colourblindPreset,
            highContrast: highContrast,
            on: surface
        ).foreground.color
    }

    /// Resolved non-text `Color` for status icons, dots, and borders (>= 3.0:1 AA, >= 4.5:1 AAA in high contrast).
    func statusChromeColor(
        _ role: LinkpointStatusRole,
        colourblindPreset: AccessibilityColourblindPreset = .off,
        highContrast: Bool? = nil,
        on surface: LinkpointRGB? = nil
    ) -> Color {
        statusTokens(
            for: role,
            colourblindPreset: colourblindPreset,
            highContrast: highContrast,
            on: surface
        ).chrome.color
    }

    /// Shared cartographic palette for map canvases (`MinimapView` and
    /// `WorldMapView`), keeping water fallbacks, overlay ink, scrim badges,
    /// and marker chrome contrast-checked from one source of truth.
    var mapCartographicPalette: MapCartographicPalette {
        // Mirror cycle 722: Android e1ec2cc6 derivation. Water is
        // sky2 blended toward info; every ink/background pair is
        // enforced to WCAG AA text at derivation time. iOS has no
        // overlayScrim/onOverlayScrim tokens, so the scheme scrim
        // is the overlay backdrop and bestOnColor picks the ink
        // (preferred, alternate, then ensured).
        // Mirror cycle 725: Android 28f2ea74. Map labels render the
        // scrim translucently over arbitrary tiles, so the scrim is
        // deepened/lightened until an ink can be AA against the
        // rendered composite, and the ink is ensured against the
        // opaque scrim plus both tile-extreme composites -- AA
        // against the stored pair alone collapses over a bright
        // tile showing through.
        // Session 1934 (Android 84248b52): high contrast raises
        // the overlay text floor to 7.0:1, matching LookResolver
        // and ThemedControlStateTokens; the flag previously
        // reached the scheme/extra builders but not this
        // derivation, whose floors stayed at WCAG AA. The water
        // chrome accent already sits at 4.5:1, the high-contrast
        // chrome floor, so it needs no raise.
        let textFloor = highContrast
            ? ColorContrast.wcagAAAText : ColorContrast.wcagAAText
        let waterRGB = ColorContrast.blend(extra.sky2, extra.info, fraction: 0.35)
        let overlayScrimRGB = MapCartographicPalette.labelScrim(
            scheme.scrim, minRatio: textFloor
        )
        let preferredInk = ColorContrast.bestOnColor(
            container: overlayScrimRGB,
            preferred: scheme.onSurface,
            alternate: scheme.inverseOnSurface,
            minRatio: textFloor
        )
        let overlayInk = ColorContrast.ensureMinContrastAgainstAll(
            preferredInk,
            backgrounds: [
                overlayScrimRGB,
                MapCartographicPalette.scrimComposite(
                    scrim: overlayScrimRGB, tile: .black
                ),
                MapCartographicPalette.scrimComposite(
                    scrim: overlayScrimRGB, tile: .white
                ),
            ],
            minRatio: textFloor
        )
        return MapCartographicPalette(
            waterRGB: waterRGB,
            waterChromeAccentRGB: ColorContrast.ensureMinContrast(
                fg: extra.onInfo, bg: waterRGB, minRatio: ColorContrast.wcagAAText
            ),
            overlayScrimRGB: overlayScrimRGB,
            overlayInk: overlayInk,
            badgeForeground: ColorContrast.ensureMinContrast(
                fg: extra.onBadge, bg: extra.badge, minRatio: textFloor
            ),
            badgeBackgroundRGB: extra.badge,
            badgeBackground: extra.badge.color
        )
    }
}

/// Cartographic palette tokens shared by `MinimapView` and `WorldMapView`.
struct MapCartographicPalette: Equatable {
    /// Cartographic water fallback derived from the active theme's sky/scrim
    /// tokens so tile-unavailable grids stay readable across light and dark palettes.
    let waterRGB: LinkpointRGB

    /// Label/accent ink legible on `waterRGB` (WCAG AA text).
    let waterChromeAccentRGB: LinkpointRGB

    /// Alpha at which map label scrims are drawn over tiles
    /// (Android `MAP_LABEL_SCRIM_ALPHA`, mirror cycle 725).
    /// Single-sourced so derivation enforces ink contrast against
    /// exactly the composite the labels render.
    static let labelScrimAlpha = 0.78

    /// Opaque chrome backdrop drawn over map tiles; label hosts
    /// apply `labelScrimAlpha` at use. Derived by `labelScrim(_:)`
    /// so an AA ink exists against the rendered composite.
    let overlayScrimRGB: LinkpointRGB

    /// High-contrast ink over `overlayScrimRGB` at `labelScrimAlpha`
    /// over any tile (>= 4.5:1 against the opaque scrim and both
    /// tile-extreme composites, >= 7.0:1 in high-contrast mode).
    let overlayInk: LinkpointRGB

    /// `scrim` at label alpha composited over an opaque `tile`.
    static func scrimComposite(
        scrim: LinkpointRGB, tile: LinkpointRGB
    ) -> LinkpointRGB {
        ColorContrast.blend(tile, scrim, fraction: labelScrimAlpha)
    }

    /// Returns `rawScrim` deepened toward black (lightened toward
    /// white for a light scrim) only as far as needed for the
    /// extreme ink (white on a dark scrim, black on a light one)
    /// to meet `minRatio` against the worst-case label composite:
    /// a white tile showing through a dark scrim, or a black tile
    /// through a light one. A mid-luminance scrim admits no ink
    /// that meets the floor against both tile extremes at label
    /// alpha, so the scrim itself must move; scrims that already
    /// admit it are returned untouched. `minRatio` defaults to
    /// WCAG AA text; high-contrast derivation passes 7.0
    /// (session 1934, Android 84248b52).
    static func labelScrim(
        _ rawScrim: LinkpointRGB,
        minRatio: Double = ColorContrast.wcagAAText
    ) -> LinkpointRGB {
        let darkScrim = ColorContrast.relativeLuminance(rawScrim) <= 0.35
        let extremeInk: LinkpointRGB = darkScrim ? .white : .black
        let worstTile: LinkpointRGB = darkScrim ? .white : .black
        func passes(_ candidate: LinkpointRGB) -> Bool {
            ColorContrast.contrastRatio(
                extremeInk,
                scrimComposite(scrim: candidate, tile: worstTile)
            ) >= minRatio
        }
        if passes(rawScrim) { return rawScrim }
        let target: LinkpointRGB = darkScrim ? .black : .white
        var lo = 0.0
        var hi = 1.0
        for _ in 0 ..< 24 {
            let mid = (lo + hi) * 0.5
            if passes(ColorContrast.blend(rawScrim, target, fraction: mid)) {
                hi = mid
            } else {
                lo = mid
            }
        }
        return ColorContrast.blend(rawScrim, target, fraction: hi)
    }

    /// WCAG AA foreground for badge labels, on `badgeBackgroundRGB`.
    let badgeForeground: LinkpointRGB

    /// Opaque badge fill (e.g. the world-map YOU badge).
    let badgeBackgroundRGB: LinkpointRGB

    /// Badge fill as a SwiftUI colour for canvas callout labels.
    let badgeBackground: Color

    /// Contrast-checks a marker or pin accent against `waterRGB` using the
    /// WCAG AA non-text UI threshold (3.0:1).
    func waterChromeAccent(_ accent: LinkpointRGB) -> LinkpointRGB {
        ColorContrast.ensureMinContrast(
            fg: accent,
            bg: waterRGB,
            minRatio: ColorContrast.wcagAAChrome
        )
    }
}

/// Caches the most recently resolved `LinkpointTheme` for a
/// `(paletteKey, layoutKey, glassEffectsEnabled, highContrast)` tuple so repeated
/// reads avoid recomputing WCAG 2.1 contrast math.
struct LinkpointThemeCache {
    private var cachedPaletteKey: String
    private var cachedLayoutKey: String
    private var cachedGlassEffectsEnabled: Bool
    private var cachedHighContrast: Bool
    private var cachedCustomTheme: CustomTheme?
    private(set) var theme: LinkpointTheme
    private(set) var resolveCount: Int = 1

    init(
        paletteKey: String = AppearanceValue.default.paletteKey,
        layoutKey: String = AppearanceValue.default.layoutKey,
        glassEffectsEnabled: Bool = AppearanceValue.default.glassEffectsEnabled,
        highContrast: Bool = false,
        customTheme: CustomTheme? = nil
    ) {
        self.cachedPaletteKey = paletteKey
        self.cachedLayoutKey = layoutKey
        self.cachedGlassEffectsEnabled = glassEffectsEnabled
        self.cachedHighContrast = highContrast
        self.cachedCustomTheme = customTheme
        self.theme = LinkpointTheme.resolve(
            paletteKey: paletteKey,
            layoutKey: layoutKey,
            glassEffectsEnabled: glassEffectsEnabled,
            highContrast: highContrast,
            customTheme: customTheme
        )
    }

    /// Returns the cached theme when keys are unchanged, or resolves
    /// and caches a new theme when any key differs.
    @discardableResult
    mutating func resolve(
        paletteKey: String,
        layoutKey: String,
        glassEffectsEnabled: Bool = true,
        highContrast: Bool = false,
        customTheme: CustomTheme? = nil
    ) -> LinkpointTheme {
        if cachedPaletteKey == paletteKey
            && cachedLayoutKey == layoutKey
            && cachedGlassEffectsEnabled == glassEffectsEnabled
            && cachedHighContrast == highContrast
            && cachedCustomTheme == customTheme {
            return theme
        }
        cachedPaletteKey = paletteKey
        cachedLayoutKey = layoutKey
        cachedGlassEffectsEnabled = glassEffectsEnabled
        cachedHighContrast = highContrast
        cachedCustomTheme = customTheme
        resolveCount += 1
        theme = LinkpointTheme.resolve(
            paletteKey: paletteKey,
            layoutKey: layoutKey,
            glassEffectsEnabled: glassEffectsEnabled,
            highContrast: highContrast,
            customTheme: customTheme
        )
        return theme
    }
}

private struct LinkpointThemeKey: EnvironmentKey {
    static let defaultValue: LinkpointTheme = .default
}

private struct HapticsEnabledKey: EnvironmentKey {
    static let defaultValue: Bool = true
}

extension EnvironmentValues {
    var linkpointTheme: LinkpointTheme {
        get { self[LinkpointThemeKey.self] }
        set { self[LinkpointThemeKey.self] = newValue }
    }

    var hapticsEnabled: Bool {
        get { self[HapticsEnabledKey.self] }
        set { self[HapticsEnabledKey.self] = newValue }
    }
}

/// Pure predicate backing `View.gatedSensoryFeedback(_:trigger:)` so
/// haptic gating can be unit-tested without a SwiftUI host.
enum HapticsGate {
    static func shouldTrigger<T: Equatable>(
        hapticsEnabled: Bool,
        oldValue: T,
        newValue: T
    ) -> Bool {
        hapticsEnabled && oldValue != newValue
    }
}

private struct GatedSensoryFeedbackModifier<T: Equatable>: ViewModifier {
    let feedback: SensoryFeedback
    let trigger: T

    @Environment(\.hapticsEnabled) private var hapticsEnabled

    func body(content: Content) -> some View {
        content.sensoryFeedback(feedback, trigger: trigger) { oldValue, newValue in
            HapticsGate.shouldTrigger(
                hapticsEnabled: hapticsEnabled,
                oldValue: oldValue,
                newValue: newValue
            )
        }
    }
}

extension View {
    /// Plays SwiftUI `.sensoryFeedback` only when `@Environment(\.hapticsEnabled)`
    /// is true and `trigger` changed.
    func gatedSensoryFeedback<T: Equatable>(
        _ feedback: SensoryFeedback,
        trigger: T
    ) -> some View {
        modifier(GatedSensoryFeedbackModifier(feedback: feedback, trigger: trigger))
    }
}

// MARK: - Shared themed surface modifiers

extension View {
    /// Applies the active `LinkpointTheme` screen canvas:
    /// themed background, contrasting foreground, primary accent
    /// tint, and light/dark color scheme polarity.
    func linkpointScreenSurface() -> some View {
        modifier(LinkpointScreenSurfaceModifier())
    }

    /// Applies the active `LinkpointTheme` surface to native
    /// SwiftUI `Form` and `List` containers: hides the default
    /// grouped scroll background, paints the themed canvas and
    /// list-row surfaces, sets foreground contrast and primary
    /// tint, and aligns light/dark color scheme polarity.
    func linkpointFormSurface() -> some View {
        modifier(LinkpointFormSurfaceModifier())
    }

    /// Applies the active `LinkpointTheme` card container style:
    /// themed surface fill, contrasting foreground, layout-pack
    /// corner radius and hairline outline, and primary tint.
    func linkpointCardSurface(cornerRadius: CGFloat? = nil) -> some View {
        modifier(LinkpointCardSurfaceModifier(cornerRadius: cornerRadius, cornerRole: .medium))
    }

    /// Applies the active `LinkpointTheme` card container style using a semantic
    /// `LinkpointCornerRole` (`small`, `medium`, or `large`) instead of a raw radius.
    func linkpointCardSurface(cornerRole: LinkpointCornerRole) -> some View {
        modifier(LinkpointCardSurfaceModifier(cornerRadius: nil, cornerRole: cornerRole))
    }

    /// Applies the active `LinkpointTheme` card container style using a semantic
    /// `LinkpointCornerRole` (`.small`, `.medium`, or `.large`).
    func linkpointCardSurface(_ corner: LinkpointCornerRole) -> some View {
        modifier(LinkpointCardSurfaceModifier(cornerRadius: nil, cornerRole: corner))
    }

    /// Applies themed padding on `edges` using a semantic `LinkpointSpacingRole`
    /// resolved from `@Environment(\.linkpointTheme)`.
    func linkpointPadding(
        _ edges: Edge.Set = .all,
        _ role: LinkpointSpacingRole = .regular
    ) -> some View {
        modifier(LinkpointPaddingModifier(edges: edges, role: role))
    }

    /// Applies themed uniform padding on all edges using a semantic
    /// `LinkpointSpacingRole` resolved from `@Environment(\.linkpointTheme)`.
    func linkpointPadding(_ role: LinkpointSpacingRole) -> some View {
        modifier(LinkpointPaddingModifier(edges: .all, role: role))
    }

    /// Applies asymmetric horizontal and vertical themed padding using semantic
    /// `LinkpointSpacingRole` tokens resolved from `@Environment(\.linkpointTheme)`.
    func linkpointPadding(
        horizontal: LinkpointSpacingRole,
        vertical: LinkpointSpacingRole
    ) -> some View {
        modifier(LinkpointSymmetricPaddingModifier(horizontal: horizontal, vertical: vertical))
    }

    /// Clips the view to a `RoundedRectangle` whose corner radius is resolved
    /// from `@Environment(\.linkpointTheme)` for `role`.
    func linkpointCornerClip(
        _ role: LinkpointCornerRole = .medium,
        style: RoundedCornerStyle = .continuous
    ) -> some View {
        modifier(LinkpointCornerClipModifier(role: role, style: style))
    }

    /// Paints a background fill clipped to the active layout pack's corner shape
    /// for `role`.
    func linkpointCornerBackground<S: ShapeStyle>(
        _ style: S,
        cornerRole role: LinkpointCornerRole = .medium,
        cornerStyle: RoundedCornerStyle = .continuous
    ) -> some View {
        modifier(LinkpointCornerBackgroundModifier(fill: style, role: role, cornerStyle: cornerStyle))
    }

    /// Draws a rounded border stroke using the active layout pack's corner radius
    /// for `role`.
    func linkpointCornerBorder<S: ShapeStyle>(
        _ style: S,
        cornerRole role: LinkpointCornerRole = .medium,
        lineWidth: CGFloat? = nil,
        cornerStyle: RoundedCornerStyle = .continuous
    ) -> some View {
        modifier(
            LinkpointCornerBorderModifier(
                stroke: style,
                role: role,
                lineWidth: lineWidth,
                cornerStyle: cornerStyle
            )
        )
    }
}

private struct LinkpointPaddingModifier: ViewModifier {
    @Environment(\.linkpointTheme) private var theme
    let edges: Edge.Set
    let role: LinkpointSpacingRole

    func body(content: Content) -> some View {
        content.padding(edges, theme.spacing(role))
    }
}

private struct LinkpointSymmetricPaddingModifier: ViewModifier {
    @Environment(\.linkpointTheme) private var theme
    let horizontal: LinkpointSpacingRole
    let vertical: LinkpointSpacingRole

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, theme.spacing(horizontal))
            .padding(.vertical, theme.spacing(vertical))
    }
}

private struct LinkpointCornerClipModifier: ViewModifier {
    @Environment(\.linkpointTheme) private var theme
    let role: LinkpointCornerRole
    let style: RoundedCornerStyle

    func body(content: Content) -> some View {
        content.clipShape(theme.roundedRectangle(role, style: style))
    }
}

private struct LinkpointCornerBackgroundModifier<S: ShapeStyle>: ViewModifier {
    @Environment(\.linkpointTheme) private var theme
    let fill: S
    let role: LinkpointCornerRole
    let cornerStyle: RoundedCornerStyle

    func body(content: Content) -> some View {
        content.background(fill, in: theme.roundedRectangle(role, style: cornerStyle))
    }
}

private struct LinkpointCornerBorderModifier<S: ShapeStyle>: ViewModifier {
    @Environment(\.linkpointTheme) private var theme
    let stroke: S
    let role: LinkpointCornerRole
    let lineWidth: CGFloat?
    let cornerStyle: RoundedCornerStyle

    func body(content: Content) -> some View {
        content.overlay {
            theme.roundedRectangle(role, style: cornerStyle)
                .strokeBorder(stroke, lineWidth: lineWidth ?? theme.effectiveCardBorderWidth)
        }
    }
}

private struct LinkpointScreenSurfaceModifier: ViewModifier {
    @Environment(\.linkpointTheme) private var theme

    func body(content: Content) -> some View {
        content
            .background(theme.scheme.background.color, ignoresSafeAreaEdges: .all)
            .foregroundStyle(theme.scheme.onSurface.color)
            .tint(theme.scheme.primary.color)
            .preferredColorScheme(theme.extra.isLight ? .light : .dark)
    }
}

private struct LinkpointFormSurfaceModifier: ViewModifier {
    @Environment(\.linkpointTheme) private var theme

    func body(content: Content) -> some View {
        content
            .scrollContentBackground(.hidden)
            .background(theme.scheme.background.color)
            .listRowBackground(theme.scheme.surface.color)
            .foregroundStyle(theme.scheme.onSurface.color)
            .tint(theme.scheme.primary.color)
            .preferredColorScheme(theme.extra.isLight ? .light : .dark)
    }
}

private struct LinkpointCardSurfaceModifier: ViewModifier {
    @Environment(\.linkpointTheme) private var theme
    let cornerRadius: CGFloat?
    let cornerRole: LinkpointCornerRole

    func body(content: Content) -> some View {
        let radius = cornerRadius ?? theme.cornerRadius(cornerRole)
        content
            .foregroundStyle(theme.scheme.onSurface.color)
            .background(theme.scheme.surface.color, in: RoundedRectangle(cornerRadius: radius))
            .overlay {
                RoundedRectangle(cornerRadius: radius)
                    .strokeBorder(theme.scheme.outlineVariant.color, lineWidth: theme.effectiveCardBorderWidth)
            }
            .tint(theme.scheme.primary.color)
    }
}

/// The stored appearance: a layout key + a palette key. Unknown
/// keys normalise to the defaults at parse time (via `byKey`), so
/// a published value is always a real pack / palette.
struct AppearanceValue: Equatable {
    var layoutKey: String
    var paletteKey: String
    /// Whether glass effects are enabled for this account — the Android `Prefs.glassEffectsEnabled` (Prefs.kt:29-32). Default true; missing `glass=` line in an old file reads as true.
    var glassEffectsEnabled: Bool
    /// Compact v1 custom theme JSON persisted under `custom_theme_v1`, or nil when using a built-in palette directly.
    var customThemeJson: String?

    init(
        layoutKey: String,
        paletteKey: String,
        glassEffectsEnabled: Bool,
        customThemeJson: String? = nil
    ) {
        self.layoutKey = layoutKey
        self.paletteKey = paletteKey
        self.glassEffectsEnabled = glassEffectsEnabled
        self.customThemeJson = customThemeJson
    }

    static let `default` = AppearanceValue(
        layoutKey: LayoutPacks.default.key,
        paletteKey: Palettes.default.key,
        glassEffectsEnabled: true,
        customThemeJson: nil
    )

    /// The file header line.
    static let fileHeader = "# linkpoint-appearance v1"

    /// Key name used for per-account custom theme persistence.
    static let customThemeStorageKey = "custom_theme_v1"

    /// Serialize as v1 file text.
    static func serialize(_ value: AppearanceValue) -> String {
        var lines = [
            fileHeader,
            "layout=\(value.layoutKey)",
            "palette=\(value.paletteKey)",
            "glass=\(value.glassEffectsEnabled)",
        ]
        if let rawJson = value.customThemeJson,
           let validated = CustomThemeCodec.parsePersistedOrNull(rawJson) {
            let compact = CustomThemeCodec.toJsonString(validated, pretty: false)
                .replacingOccurrences(of: "\n", with: "")
                .replacingOccurrences(of: "\r", with: "")
            lines.append("\(customThemeStorageKey)=\(compact)")
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// Parse v1 file text. Returns the defaults when the text is
    /// nil, undecodable, or missing a key. Tolerant: unknown lines
    /// are ignored, so a future v1 extension never breaks an old
    /// reader; an unknown key falls back to the default pack /
    /// palette, never to a broken theme. A missing `glass=` line
    /// reads as true (glass-on), matching Android's default.
    static func parse(_ text: String?) -> AppearanceValue {
        guard let text else { return `default` }
        var layoutKey: String?
        var paletteKey: String?
        var glassEffectsEnabled = true
        var customThemeJson: String?
        let customPrefix = "\(customThemeStorageKey)="
        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("layout=") {
                layoutKey = String(line.dropFirst("layout=".count))
                    .trimmingCharacters(in: .whitespaces)
            } else if line.hasPrefix("palette=") {
                paletteKey = String(line.dropFirst("palette=".count))
                    .trimmingCharacters(in: .whitespaces)
            } else if line.hasPrefix("glass=") {
                glassEffectsEnabled = String(line.dropFirst("glass=".count))
                    .trimmingCharacters(in: .whitespaces) != "false"
            } else if line.hasPrefix(customPrefix) {
                let rawJson = String(line.dropFirst(customPrefix.count))
                    .trimmingCharacters(in: .whitespaces)
                if let validated = CustomThemeCodec.parsePersistedOrNull(rawJson) {
                    customThemeJson = CustomThemeCodec.toJsonString(validated, pretty: false)
                }
            }
        }
        return AppearanceValue(
            layoutKey: LayoutPacks.byKey(layoutKey).key,
            paletteKey: Palettes.byKey(paletteKey).key,
            glassEffectsEnabled: glassEffectsEnabled,
            customThemeJson: customThemeJson
        )
    }
}

/// The per-account appearance file — the LanguagePreferenceStore
/// pattern: Application Support `linkpoint/appearance/<grid>_<name>/`,
/// one `appearance.txt` per account, sanitized account pieces, atomic
/// writes. The shell owns the file; the catalogue lives in code.
enum AppearanceStore: AccountTextFileStore {
    /// Subdirectory under `Application Support/linkpoint/`.
    static let category = "appearance"

    /// The file name inside the account directory. The format
    /// version lives inside the file (`# linkpoint-appearance
    /// v1`), not in the name — a v2 format, if one ever lands,
    /// reuses this file.
    static let fileName = "appearance.txt"
}

// MARK: - Themed control state tokens (s1931)

// Session 1931: high-contrast routing for control
// state tokens (Android 4c747669). Android found
// five surfaces resolving ThemedControlStateTokens
// directly without LocalHighContrastEnabled, so
// their disabled alpha and contrast floors stayed
// at standard values in high-contrast mode, and
// routed them through the remembering resolver
// that also reads the flag. iOS had no equivalent
// token type at all: the switch/checkbox/radio/
// slider rows and the cache-purge row rely on
// native dimming and .secondary, with no shared
// disabled alpha or floor table. This is that
// table, Android-exact, plus the routing rule:
// resolve from theme OR environment high contrast,
// never from neither. Host wiring (applying the
// alpha/floors in the five rows without double-
// dimming native controls) is queued.
// UNVERIFIED-ON-APPLE.

struct ThemedControlStateTokens: Equatable {
    /// Android DISABLED_ALPHA.
    static let standardDisabledAlpha = 0.45
    /// Android HIGH_CONTRAST_DISABLED_ALPHA.
    static let highContrastDisabledAlpha = 0.65
    /// Android DISABLED_BORDER_MIN_CONTRAST.
    static let standardDisabledBorderFloor = 2.0
    /// Android state-layer overlay alphas.
    static let hoverOverlayAlpha = 0.10
    static let pressedOverlayAlpha = 0.16
    static let draggedOverlayAlpha = 0.20

    /// The five surfaces Android 4c747669 rerouted,
    /// plus the two default-token surfaces Android
    /// dd9c3b1a fixed (mirror cycle 1048); iOS host
    /// wiring owes all seven.
    enum Surface: String, CaseIterable, Equatable {
        case switchIndicator
        case checkboxIndicator
        case radioIndicator
        case slider
        case cachePurgeActionRow
        case radialPieSlice
        case hairlineChipTab
    }

    let highContrast: Bool
    let disabledAlpha: Double
    let textFloor: Double
    let chromeFloor: Double
    let disabledBorderFloor: Double
    let disabledContentFloor: Double

    static func resolve(highContrast: Bool) -> ThemedControlStateTokens {
        ThemedControlStateTokens(
            highContrast: highContrast,
            disabledAlpha: highContrast
                ? highContrastDisabledAlpha
                : standardDisabledAlpha,
            textFloor: highContrast
                ? ColorContrast.wcagAAAText
                : ColorContrast.wcagAAText,
            chromeFloor: highContrast
                ? ColorContrast.wcagHighContrastChrome
                : ColorContrast.wcagAAChrome,
            disabledBorderFloor: highContrast
                ? ColorContrast.wcagHighContrastChrome
                : standardDisabledBorderFloor,
            disabledContentFloor: highContrast
                ? ColorContrast.wcagHighContrastChrome
                : ColorContrast.wcagAAChrome
        )
    }

    /// The 4c747669 routing rule: a surface must
    /// resolve with the effective flag (theme or
    /// environment), never silently standard.
    static func resolve(
        themeHighContrast: Bool,
        environmentHighContrast: Bool
    ) -> ThemedControlStateTokens {
        resolve(highContrast: themeHighContrast || environmentHighContrast)
    }

    /// Opacity for a control in the given state;
    /// enabled controls are never dimmed.
    func opacity(enabled: Bool) -> Double {
        enabled ? 1.0 : disabledAlpha
    }
}

// MARK: - Radial / hairline default state tokens
// (mirror cycle 1048)

// Android dd9c3b1a: resolveRadialPieSliceColors and
// resolveHairlineChipTabTokens built their default
// ThemedControlStateTokens without the high-contrast
// flag, so a caller relying on the default silently
// got standard disabled alpha and contrast floors in
// high-contrast mode. Android added a highContrast
// parameter feeding the default-token resolver; an
// explicitly passed token set still wins. iOS has no
// radial pie menu or hairline chip tab surface yet
// (tree audit at c2f1458f: no such files), so this is
// the seam those hosts must call: the default-token
// rule itself, Android-exact, with named entry points
// for both surfaces. Hosts must pass the effective
// flag (theme OR linkpointHighContrast environment,
// per s1931); omitting it is the standard-mode
// default, never a high-contrast shortcut. Note the
// Android commit adds the parameter but updates no
// caller, so its hosts still owe the flag pass.
// UNVERIFIED-ON-APPLE.

extension ThemedControlStateTokens {
    /// Android dd9c3b1a default-token rule: explicit
    /// tokens win; otherwise resolve honouring the
    /// caller's high-contrast flag.
    static func defaultTokens(
        highContrast: Bool = false,
        explicit: ThemedControlStateTokens? = nil
    ) -> ThemedControlStateTokens {
        explicit ?? resolve(highContrast: highContrast)
    }

    /// Radial pie slice colours' default tokens.
    static func radialPieSliceTokens(
        highContrast: Bool = false,
        explicit: ThemedControlStateTokens? = nil
    ) -> ThemedControlStateTokens {
        defaultTokens(
            highContrast: highContrast,
            explicit: explicit
        )
    }

    /// Hairline chip tab tokens' default tokens.
    static func hairlineChipTabTokens(
        highContrast: Bool = false,
        explicit: ThemedControlStateTokens? = nil
    ) -> ThemedControlStateTokens {
        defaultTokens(
            highContrast: highContrast,
            explicit: explicit
        )
    }
}

// MARK: - Themed clickable surface disabled colours
// (session 1988)
//
// Android resolveThemedClickableSurfaceColors
// (ThemedClickableSurfaceState.kt), with 05baf9da:
// when the backdrop is unspecified, contrastBg is
// unspecified too -- disabled content/border take
// plain alpha dimming, never a contrast floor
// computed against the container colour itself
// (pre-05baf9da an opaque container became its own
// contrast background, so dimming differed by
// whether the caller happened to pass a backdrop).
// With a backdrop, container/content/border blend
// toward it at the token disabled alpha and content
// /border are raised to their floors (content
// WCAG AA chrome 3.0 / HC 4.5, border 2.0 / HC 4.5,
// via ThemedControlStateTokens). iOS had the tokens
// (s1931) but no surface resolver (code search 0);
// hosts pass the effective high-contrast flag and
// the opaque backdrop they actually render over, or
// nil when unknown -- nil must not be replaced by a
// guessed surface. Transparent is black at alpha 0,
// matching Compose Color.Transparent. Non-finite
// alphas sanitise to 0 (iOS guard; Android feeds
// finite). UNVERIFIED-ON-APPLE.

enum ThemedClickableSurfaceDisabledPolicy {
    struct SurfaceColor: Equatable {
        let rgb: LinkpointRGB
        let alpha: Double
        static let transparent = SurfaceColor(
            rgb: .black, alpha: 0)
        var isTransparent: Bool {
            alpha == 0 && rgb == .black
        }
    }

    struct Colors: Equatable {
        let container: SurfaceColor
        let content: SurfaceColor
        let border: SurfaceColor?
    }

    private static func sanitisedAlpha(
        _ alpha: Double
    ) -> Double {
        alpha.isFinite ? min(max(alpha, 0), 1) : 0
    }

    static func resolve(
        enabled: Bool,
        container: SurfaceColor,
        content: SurfaceColor,
        border: SurfaceColor?,
        highContrast: Bool = false,
        backdrop: LinkpointRGB? = nil
    ) -> Colors {
        if enabled {
            return Colors(
                container: container,
                content: content,
                border: border)
        }
        let tokens = ThemedControlStateTokens.resolve(
            highContrast: highContrast)
        let disabledAlpha = tokens.disabledAlpha
        let containerAlpha = sanitisedAlpha(container.alpha)
        let dimmedContainer: SurfaceColor
        if container.isTransparent {
            dimmedContainer = .transparent
        } else if let backdrop {
            let baseOpaque = containerAlpha < 1
                ? ColorContrast.blend(
                    backdrop, container.rgb,
                    fraction: containerAlpha)
                : container.rgb
            dimmedContainer = SurfaceColor(
                rgb: ColorContrast.blend(
                    backdrop, baseOpaque,
                    fraction: disabledAlpha),
                alpha: 1)
        } else {
            dimmedContainer = SurfaceColor(
                rgb: container.rgb,
                alpha: containerAlpha * disabledAlpha)
        }
        // Android 05baf9da: unspecified backdrop means
        // no contrast background at all.
        let contrastBg: LinkpointRGB?
        if let backdrop {
            if !dimmedContainer.isTransparent
                && dimmedContainer.alpha >= 1 {
                contrastBg = dimmedContainer.rgb
            } else if !dimmedContainer.isTransparent {
                contrastBg = ColorContrast.blend(
                    backdrop, dimmedContainer.rgb,
                    fraction: dimmedContainer.alpha)
            } else {
                contrastBg = backdrop
            }
        } else {
            contrastBg = nil
        }
        func dimmed(
            _ color: SurfaceColor, floor: Double
        ) -> SurfaceColor {
            if let contrastBg {
                return SurfaceColor(
                    rgb: ColorContrast.ensureMinContrast(
                        fg: ColorContrast.blend(
                            contrastBg, color.rgb,
                            fraction: disabledAlpha),
                        bg: contrastBg,
                        minRatio: floor),
                    alpha: 1)
            }
            return SurfaceColor(
                rgb: color.rgb,
                alpha: sanitisedAlpha(color.alpha)
                    * disabledAlpha)
        }
        return Colors(
            container: dimmedContainer,
            content: dimmed(
                content, floor: tokens.disabledContentFloor),
            border: border.map {
                dimmed($0, floor: tokens.disabledBorderFloor)
            })
    }
}

// MARK: - Frosted radial pie high-contrast floors
// (mirror cycle 1050)

// Android a5f1b0d6: resolveRadialPieSliceColors accepted
// highContrast but its frosted branch kept AA floors (text
// 4.5 / chrome 3.0), unlike the 7.0/4.5 high-contrast floors
// in ThemedControlStateTokens. It raised the frosted
// inactive text/chrome floors and passed
// minTextContrast=textFloor to resolveLiquidGlassTint so
// the composite envelope is deepened enough to support the
// raised text floor for the anchor ink (raising the ensure
// floor alone against an AA-only envelope could fall back
// to a worse extreme). Gloss/Pip-Boy branches unchanged.
//
// iOS has no radial pie host, liquid-glass tint resolver, or
// composite-envelope builder yet (code search at 2c3ed9f7:
// liquidGlassTint/compositeEnvelope/liquidGlassForeground/
// liquidGlassRimBorder all 0), so this is the pure seam the
// touch pie host must call, in iOS parameters: the host
// passes the effective high-contrast flag (theme OR
// linkpointHighContrast environment, per s1931), builds the
// frosted envelope over the safe-area-aware pie backdrop,
// and MUST deepen that envelope with
// tintMinTextContrast(highContrast:) before resolving --
// resolving against an AA-only envelope is the Android bug
// class, not a supported shortcut. Glass-off keeps the
// Android inactive pair: onSurface stroke at 0.16 alpha,
// onSurface text. UNVERIFIED-ON-APPLE.

enum FrostedRadialPieContrastPolicy {
    /// Android inactive stroke alpha when glass is off.
    static let glassOffStrokeAlpha = 0.16

    struct InactiveColors: Equatable {
        let stroke: LinkpointRGB
        let strokeAlpha: Double
        let text: LinkpointRGB
    }

    static func textFloor(highContrast: Bool) -> Double {
        highContrast
            ? ColorContrast.wcagAAAText
            : ColorContrast.wcagAAText
    }

    static func chromeFloor(highContrast: Bool) -> Double {
        highContrast
            ? ColorContrast.wcagHighContrastChrome
            : ColorContrast.wcagAAChrome
    }

    /// The minTextContrast the host must pass to its
    /// liquid-glass tint resolver so the composite
    /// envelope can support the text floor.
    static func tintMinTextContrast(
        highContrast: Bool
    ) -> Double {
        textFloor(highContrast: highContrast)
    }

    /// Frosted inactive slice colours. `envelope` is the
    /// host-built composite envelope, already deepened at
    /// `tintMinTextContrast(highContrast:)`; it must be
    /// non-empty when glass is enabled.
    static func resolveInactive(
        envelope: [LinkpointRGB],
        rimBorder: LinkpointRGB,
        foreground: LinkpointRGB,
        onSurface: LinkpointRGB,
        glassEnabled: Bool,
        highContrast: Bool
    ) -> InactiveColors {
        guard glassEnabled else {
            return InactiveColors(
                stroke: onSurface,
                strokeAlpha: glassOffStrokeAlpha,
                text: onSurface
            )
        }
        return InactiveColors(
            stroke: ColorContrast.ensureMinContrastAgainstAll(
                rimBorder,
                backgrounds: envelope,
                minRatio: chromeFloor(highContrast: highContrast)
            ),
            strokeAlpha: 1.0,
            text: ColorContrast.ensureMinContrastAgainstAll(
                foreground,
                backgrounds: envelope,
                minRatio: textFloor(highContrast: highContrast)
            )
        )
    }
}

// MARK: - Gloss / Pip-Boy radial pie high-contrast floors
// (session 1937, mirror cycle 1051 spec)

// Android b4571eaf: resolveRadialPieSliceColors raised the
// gloss and Pip-Boy branches to the same high-contrast floors
// the frosted branch got in a5f1b0d6 (text 7.0 / chrome 4.5,
// AA 4.5 / 3.0 otherwise). Gloss active/inactive label ink
// goes through bestOnGlossedColor at textFloor (base AND
// peak-glossed surface); Pip-Boy strokes ensure chromeFloor
// against all six slice backdrops (inactive opaque/black/
// white, then active opaque/black/white) while active text
// ensures textFloor against the active partition only and
// inactive text against the inactive partition only.
// Disabled colours: c1062 resolveGlossDisabled
// (Android 34a1346d) supersedes the token-only rule.
//
// iOS has no radial pie host or gloss/Pip-Boy tint builders
// yet, so this is the pure seam that host must call: it
// passes the effective high-contrast flag (theme OR
// linkpointHighContrast environment -- Android's live caller
// still omits it, the c1051 defect iOS must not copy),
// supplies opaque gloss bases + highlight and the six
// host-composited Pip-Boy backdrops in Android order, and
// applies disabled tokens itself. The gloss outer rim is
// NOT raised to chromeFloor on Android; that gap is flagged,
// not silently fixed here. UNVERIFIED-ON-APPLE.

enum GlossPipBoyRadialPieContrastPolicy {
    struct PipBoyColors: Equatable {
        let activeStroke: LinkpointRGB
        let inactiveStroke: LinkpointRGB
        let activeText: LinkpointRGB
        let inactiveText: LinkpointRGB
    }

    /// Shared floors: one definition, via the frosted policy.
    static func textFloor(highContrast: Bool) -> Double {
        FrostedRadialPieContrastPolicy.textFloor(
            highContrast: highContrast
        )
    }

    static func chromeFloor(highContrast: Bool) -> Double {
        FrostedRadialPieContrastPolicy.chromeFloor(
            highContrast: highContrast
        )
    }

    /// Gloss slice label ink at the text floor. Active slices
    /// prefer onPrimaryContainer (alternate onSurface);
    /// inactive slices swap the pair -- the host passes the
    /// pair in that order.
    static func resolveGlossText(
        base: LinkpointRGB, highlight: LinkpointRGB,
        preferred: LinkpointRGB, alternate: LinkpointRGB?,
        highContrast: Bool
    ) -> LinkpointRGB {
        ColorContrast.bestOnGlossedColor(
            base: base, highlight: highlight,
            preferred: preferred, alternate: alternate,
            minRatio: textFloor(highContrast: highContrast)
        )
    }

    /// Pip-Boy slice strokes and label ink. `backdrops` is
    /// Android's six in order: inactive opaque, inactive over
    /// black, inactive over white, active opaque, active over
    /// black, active over white. A malformed count falls back
    /// to ensuring every colour against every backdrop rather
    /// than trusting a partition that is not there.
    static func resolvePipBoy(
        backdrops: [LinkpointRGB],
        activeStroke: LinkpointRGB,
        inactiveStroke: LinkpointRGB,
        activeText: LinkpointRGB,
        inactiveText: LinkpointRGB,
        highContrast: Bool
    ) -> PipBoyColors {
        let chrome = chromeFloor(highContrast: highContrast)
        let text = textFloor(highContrast: highContrast)
        let inactiveBackdrops = backdrops.count == 6
            ? Array(backdrops[0 ..< 3]) : backdrops
        let activeBackdrops = backdrops.count == 6
            ? Array(backdrops[3 ..< 6]) : backdrops
        return PipBoyColors(
            activeStroke: ColorContrast.ensureMinContrastAgainstAll(
                activeStroke, backgrounds: backdrops, minRatio: chrome
            ),
            inactiveStroke: ColorContrast.ensureMinContrastAgainstAll(
                inactiveStroke, backgrounds: backdrops, minRatio: chrome
            ),
            activeText: ColorContrast.ensureMinContrastAgainstAll(
                activeText, backgrounds: activeBackdrops, minRatio: text
            ),
            inactiveText: ColorContrast.ensureMinContrastAgainstAll(
                inactiveText, backgrounds: inactiveBackdrops,
                minRatio: text
            )
        )
    }
}

// MARK: - Radial pie token-carried high contrast
// (session 1940, Android 8be52dca)

// Android wave-24b (8be52dca) closed the silent-drop
// hole in resolveRadialPieSliceColors: callers may
// pass pre-resolved high-contrast
// ThemedControlStateTokens without repeating the
// flag, so the slice floors now use
// effectiveHighContrast = highContrast ||
// stateTokens.highContrast (text 7.0 / chrome 4.5
// when either is set, AA 4.5 / 3.0 otherwise), and
// the tokens type itself gained the carried flag.
// iOS tokens already carry highContrast (s1931), but
// the frosted (c1050) and gloss/Pip-Boy (s1937) pie
// policies took the bare flag only -- a pie host
// passing HC tokens while omitting the flag would
// silently drop to AA floors, the exact Android bug
// class. These token-taking overloads are the seam
// that host must call; the bare-flag forms remain
// for hosts with no token set. Note Android's live
// caller now also passes the flag (remember keys
// include highContrast), so the c1051 caller-omission
// defect is fixed upstream, not copied here.
// UNVERIFIED-ON-APPLE.

extension FrostedRadialPieContrastPolicy {
    /// Android 8be52dca: the flag OR the tokens'
    /// carried flag; neither may silently drop.
    static func effectiveHighContrast(
        highContrast: Bool,
        stateTokens: ThemedControlStateTokens
    ) -> Bool {
        highContrast || stateTokens.highContrast
    }

    static func textFloor(
        highContrast: Bool,
        stateTokens: ThemedControlStateTokens
    ) -> Double {
        textFloor(highContrast: effectiveHighContrast(
            highContrast: highContrast,
            stateTokens: stateTokens
        ))
    }

    static func chromeFloor(
        highContrast: Bool,
        stateTokens: ThemedControlStateTokens
    ) -> Double {
        chromeFloor(highContrast: effectiveHighContrast(
            highContrast: highContrast,
            stateTokens: stateTokens
        ))
    }

    /// Envelope deepening follows the effective flag
    /// too: HC tokens deepen at the HC text floor
    /// even when the bare flag is omitted.
    static func tintMinTextContrast(
        highContrast: Bool,
        stateTokens: ThemedControlStateTokens
    ) -> Double {
        textFloor(
            highContrast: highContrast,
            stateTokens: stateTokens
        )
    }

    static func resolveInactive(
        envelope: [LinkpointRGB],
        rimBorder: LinkpointRGB,
        foreground: LinkpointRGB,
        onSurface: LinkpointRGB,
        glassEnabled: Bool,
        highContrast: Bool,
        stateTokens: ThemedControlStateTokens
    ) -> InactiveColors {
        resolveInactive(
            envelope: envelope,
            rimBorder: rimBorder,
            foreground: foreground,
            onSurface: onSurface,
            glassEnabled: glassEnabled,
            highContrast: effectiveHighContrast(
                highContrast: highContrast,
                stateTokens: stateTokens
            )
        )
    }
}

extension GlossPipBoyRadialPieContrastPolicy {
    static func textFloor(
        highContrast: Bool,
        stateTokens: ThemedControlStateTokens
    ) -> Double {
        FrostedRadialPieContrastPolicy.textFloor(
            highContrast: highContrast,
            stateTokens: stateTokens
        )
    }

    static func chromeFloor(
        highContrast: Bool,
        stateTokens: ThemedControlStateTokens
    ) -> Double {
        FrostedRadialPieContrastPolicy.chromeFloor(
            highContrast: highContrast,
            stateTokens: stateTokens
        )
    }

    static func resolveGlossText(
        base: LinkpointRGB, highlight: LinkpointRGB,
        preferred: LinkpointRGB, alternate: LinkpointRGB?,
        highContrast: Bool,
        stateTokens: ThemedControlStateTokens
    ) -> LinkpointRGB {
        resolveGlossText(
            base: base, highlight: highlight,
            preferred: preferred, alternate: alternate,
            highContrast: FrostedRadialPieContrastPolicy
                .effectiveHighContrast(
                    highContrast: highContrast,
                    stateTokens: stateTokens
                )
        )
    }

    static func resolvePipBoy(
        backdrops: [LinkpointRGB],
        activeStroke: LinkpointRGB,
        inactiveStroke: LinkpointRGB,
        activeText: LinkpointRGB,
        inactiveText: LinkpointRGB,
        highContrast: Bool,
        stateTokens: ThemedControlStateTokens
    ) -> PipBoyColors {
        resolvePipBoy(
            backdrops: backdrops,
            activeStroke: activeStroke,
            inactiveStroke: inactiveStroke,
            activeText: activeText,
            inactiveText: inactiveText,
            highContrast: FrostedRadialPieContrastPolicy
                .effectiveHighContrast(
                    highContrast: highContrast,
                    stateTokens: stateTokens
                )
        )
    }
}

// MARK: - High-contrast gloss fill shift
// (session 1944, Android d4b29220)
//
// Android wave-28: in high contrast a mid-luminance
// gloss fill cannot reach the 7:1 text floor with ANY
// foreground (black needs fill luminance >= 0.30,
// white <= 0.10), so resolveRadialPieSliceColors now
// shifts the active/inactive gloss fills (c1062:
// the disabled fill too, Android 34a1346d) away
// from whichever endpoint (black/white) already
// contrasts better, by the smallest blend that makes
// 7:1 reachable. No-op outside high contrast and for
// fills already reachable. iOS LinkpointRGB is opaque,
// so Android's alpha preservation has no analogue.
// Host order: shift the fill first, then pass the
// shifted fill as `base` to resolveGlossText; shifting
// after text resolution would strand the ink.
// UNVERIFIED-ON-APPLE.

extension GlossPipBoyRadialPieContrastPolicy {
    static func highContrastGlossFill(
        _ fill: LinkpointRGB, highContrast: Bool
    ) -> LinkpointRGB {
        if !highContrast { return fill }
        let whiteRatio = ColorContrast.contrastRatio(
            .white, fill
        )
        let blackRatio = ColorContrast.contrastRatio(
            .black, fill
        )
        if max(whiteRatio, blackRatio)
            >= ColorContrast.wcagAAAText {
            return fill
        }
        let endpoint: LinkpointRGB =
            whiteRatio >= blackRatio ? .white : .black
        let away: LinkpointRGB =
            endpoint == .white ? .black : .white
        var lo = 0.0
        var hi = 1.0
        for _ in 0 ..< 24 {
            let mid = (lo + hi) / 2.0
            let candidate = ColorContrast.blend(
                fill, away, fraction: mid
            )
            if ColorContrast.contrastRatio(
                endpoint, candidate
            ) >= ColorContrast.wcagAAAText {
                hi = mid
            } else {
                lo = mid
            }
        }
        return ColorContrast.blend(fill, away, fraction: hi)
    }

    /// Token-carried form (s1940 rule): HC tokens shift
    /// the fill even when the bare flag is omitted.
    static func highContrastGlossFill(
        _ fill: LinkpointRGB,
        highContrast: Bool,
        stateTokens: ThemedControlStateTokens
    ) -> LinkpointRGB {
        highContrastGlossFill(
            fill,
            highContrast: FrostedRadialPieContrastPolicy
                .effectiveHighContrast(
                    highContrast: highContrast,
                    stateTokens: stateTokens
                )
        )
    }
}

// MARK: - High-contrast gloss disabled slice
// (mirror cycle 1062, Android 34a1346d)

// Android 34a1346d closed the c1057/s1944 gap:
// highContrastGlossFill covered the active/inactive
// gloss fills but not disabledFill, and disabledText
// stayed the raw hudDisabledContentColor token, so
// disabled pie text was unpinned below the 7:1
// high-contrast floor. Now the disabled fill gets the
// same fill shift and, in high contrast only, disabled
// text calibrates via bestOnGlossedColor (preferred =
// disabled content token, alternate = onSurface) at
// textFloor against the SHIFTED fill. Non-high-contrast
// disabled colours are unchanged. iOS seam: the touch
// pie host passes its glossed disabled container base,
// highlight, disabled content colour and onSurface;
// disabled stroke stays the host's token colour, as on
// Android. UNVERIFIED-ON-APPLE.

extension GlossPipBoyRadialPieContrastPolicy {
    struct DisabledColors: Equatable {
        let fill: LinkpointRGB
        let text: LinkpointRGB
    }

    static func resolveGlossDisabled(
        base: LinkpointRGB, highlight: LinkpointRGB,
        disabledContent: LinkpointRGB,
        onSurface: LinkpointRGB,
        highContrast: Bool
    ) -> DisabledColors {
        let fill = highContrastGlossFill(
            base, highContrast: highContrast
        )
        guard highContrast else {
            return DisabledColors(
                fill: fill, text: disabledContent
            )
        }
        return DisabledColors(
            fill: fill,
            text: ColorContrast.bestOnGlossedColor(
                base: fill, highlight: highlight,
                preferred: disabledContent,
                alternate: onSurface,
                minRatio: textFloor(
                    highContrast: highContrast
                )
            )
        )
    }

    /// Token-carried form (s1940 rule): HC tokens
    /// calibrate the disabled slice even when the bare
    /// flag is omitted (Android effectiveHighContrast).
    static func resolveGlossDisabled(
        base: LinkpointRGB, highlight: LinkpointRGB,
        disabledContent: LinkpointRGB,
        onSurface: LinkpointRGB,
        highContrast: Bool,
        stateTokens: ThemedControlStateTokens
    ) -> DisabledColors {
        resolveGlossDisabled(
            base: base, highlight: highlight,
            disabledContent: disabledContent,
            onSurface: onSurface,
            highContrast: FrostedRadialPieContrastPolicy
                .effectiveHighContrast(
                    highContrast: highContrast,
                    stateTokens: stateTokens
                )
        )
    }
}

// MARK: - Themed surface caller border (session 1956)

/// Android wave43 (`a9360ba4`,
/// `ThemedControlStateTokens.kt` `resolveThemedSurfacePolicy`):
/// the backdrop policy's `callerBorder` changed from the raw
/// `effectiveBorder` to
/// `if (effectiveBorder != null) style.border else null`.
/// Presence follows the effective (post-suppression,
/// container-aware) caller border, but the VALUE is the
/// policy-resolved style border (the metro policy border wins
/// over the caller's raw stroke). No effective border means
/// nil even when the style carries a border — that border
/// reaches the surface through the default-border path, not
/// the caller path.
///
/// Flagged, not hidden: an effective border whose style border
/// resolves nil loses caller presence downstream (Android
/// behaviour, preserved here so hosts see the same contract).
enum ThemedSurfaceCallerBorderPolicy {
    static func resolve<Border>(
        effectiveBorder: Border?,
        styleBorder: Border?
    ) -> Border? {
        effectiveBorder == nil ? nil : styleBorder
    }
}

// MARK: - Interactive border stroke (mirror cycle 1069)

/// Android `ae1678ac` last arm + `ResolvedLook.borderStroke`
/// / `resolveInteractiveBorderColor` (LookResolver.kt):
/// the Pip-Boy chat row now calls
/// `look.borderStroke(..., enforceContrast = false)`,
/// which short-circuits and returns the exact pinned
/// token colour instead of contrast-clamping its alpha.
/// The s1957 chat-row plan already names that route
/// (`exactToken` vs `contrastClamped`); this policy is
/// the generic host seam behind it, so a host never
/// re-derives the short-circuit or the clamp defaults.
///
/// Contract, in Android order:
/// - `enforceContrast == false`, a transparent colour,
///   or an unspecified colour preserves the colour
///   EXACTLY (no alpha raise, no lightness clamp).
///   iOS `LinkpointRGB` is opaque and cannot represent
///   transparent/unspecified, so the host declares the
///   kind; a specified colour is the normal case.
/// - Otherwise the border is clamped to WCAG AA chrome
///   (`ColorContrast.wcagAAChrome`, 3.0:1) against, in
///   order, the resolved extra backgrounds (container
///   first, then extras, normalised/distinct host-side)
///   when any survive, then card-contrast surface, then
///   panel surface; with no extras, just the last two.
///   `hasContainer` / `hasExtraBackgrounds` are
///   post-normalisation presence: Android drops
///   transparent/unspecified/zero-alpha extras and
///   extras equal to the card/panel surfaces before
///   this ordering, and the host owns that filtering
///   (its surfaces are host values).
/// - `clampOpaque` defaults to true exactly when a
///   container or extra backgrounds were supplied;
///   an explicit host value wins either way.
/// - Second pass: when resolved extras exist and the
///   first clamp still misses 3.0:1 against an extra,
///   Android re-resolves against the extras alone --
///   but only when opaque clamping is on or the border
///   is translucent, and never for a zero-alpha border.
///   Garbage alpha (NaN) makes every comparison false,
///   so no retry: preserved, not sanitised.
enum InteractiveBorderStrokePolicy {
    enum ColorKind: Equatable {
        case specified
        case transparent
        case unspecified
    }

    enum Background: Equatable {
        case resolvedExtras
        case cardContrastSurface
        case panelSurface
    }

    struct Plan: Equatable {
        let preserveExactColor: Bool
        let minRatio: Double
        let clampOpaque: Bool
        let backgrounds: [Background]
    }

    static func plan(
        enforceContrast: Bool = true,
        colorKind: ColorKind = .specified,
        hasContainer: Bool = false,
        hasExtraBackgrounds: Bool = false,
        clampOpaque: Bool? = nil
    ) -> Plan {
        let hasExtras = hasContainer || hasExtraBackgrounds
        return Plan(
            preserveExactColor: !enforceContrast
                || colorKind != .specified,
            minRatio: ColorContrast.wcagAAChrome,
            clampOpaque: clampOpaque ?? hasExtras,
            backgrounds: hasExtras
                ? [.resolvedExtras, .cardContrastSurface,
                   .panelSurface]
                : [.cardContrastSurface, .panelSurface]
        )
    }

    static func shouldRetryExtrasOnly(
        hasResolvedExtras: Bool,
        clampOpaque: Bool,
        colorAlpha: Double,
        anyExtraBelowMinRatio: Bool
    ) -> Bool {
        hasResolvedExtras
            && (clampOpaque || colorAlpha < 1)
            && colorAlpha > 0
            && anyExtraBelowMinRatio
    }
}

// MARK: - Themed surface border clamp passes (s1997)

/// Android `8dfd313f` (test-only) modelled the two
/// border-clamp passes a caller border actually goes
/// through, and iOS had no seam for the composition
/// (only the single-clamp c1069 plan above):
/// 1. Policy pass (`resolveContainerAwareCallerBorder`
///    in ThemedControlStateTokens.kt): a solid caller
///    stroke clamps against the RAW resolved container
///    with `clampOpaque = true` only when the container
///    was explicit (supplied and survived resolution
///    unchanged); a caller `borderColor` becomes a
///    stroke against that same raw container with
///    `clampOpaque = hasExplicitContainerColor`. A
///    non-solid stroke, and a solid stroke without an
///    explicit container, pass through unchanged. A
///    stroke takes precedence over `borderColor`.
/// 2. Style pass (`resolveThemedSurfaceStyle` in
///    ThemedControls.kt): the surviving solid stroke
///    (or, on a direct style call, `borderColor`)
///    clamps AGAIN with `clampOpaque = true`, now
///    against the contrast backdrop: transparent
///    container -> scheme surface, translucent ->
///    container composited over surface, opaque ->
///    the container itself. For translucent
///    VIEWPORT_OVERLAY containers this second pass can
///    raise border alpha a step (Android retro_os x
///    metro: 159 -> 160/255) -- modelling only pass 1
///    under-clamps, which is the defect 8dfd313f
///    pinned. Garbage alpha (NaN) fails the `< 1`
///    test, so the backdrop is the container itself:
///    preserved, not sanitised.
/// Suppression (flat/sharp-bevel/rule routing, host
/// resolved) drops the caller border in both passes;
/// the resolved border is then the role default when
/// `useDefaultBorder`, else none. No caller border
/// resolves the same way. Hosts feed kinds/flags;
/// colours stay host values. UNVERIFIED-ON-APPLE.
enum ThemedSurfaceBorderClampPolicy {
    enum CallerBorder: Equatable {
        case none
        case solidStroke
        case nonSolidStroke
        case borderColor
    }

    enum Backdrop: Equatable {
        case rawResolvedContainer
        case surface
        case containerCompositedOverSurface
        case containerItself
    }

    enum Outcome: Equatable {
        case clampedCallerBorder
        case callerStrokeUnchanged
        case defaultBorder
        case noBorder
    }

    struct Pass: Equatable {
        let clampOpaque: Bool
        let backdrop: Backdrop
    }

    struct Plan: Equatable {
        let outcome: Outcome
        let policyPass: Pass?
        let stylePass: Pass?
    }

    static func contrastBackdrop(
        containerIsTransparent: Bool,
        containerAlpha: Double
    ) -> Backdrop {
        if containerIsTransparent { return .surface }
        if containerAlpha < 1 {
            return .containerCompositedOverSurface
        }
        return .containerItself
    }

    static func plan(
        callerBorder: CallerBorder,
        hasExplicitContainer: Bool,
        containerIsTransparent: Bool,
        containerAlpha: Double,
        suppressCallerBorder: Bool = false,
        useDefaultBorder: Bool = true,
        viaPolicy: Bool = true
    ) -> Plan {
        if suppressCallerBorder || callerBorder == .none {
            return Plan(
                outcome: useDefaultBorder
                    ? .defaultBorder : .noBorder,
                policyPass: nil, stylePass: nil)
        }
        if callerBorder == .nonSolidStroke {
            return Plan(
                outcome: .callerStrokeUnchanged,
                policyPass: nil, stylePass: nil)
        }
        let stylePass = Pass(
            clampOpaque: true,
            backdrop: contrastBackdrop(
                containerIsTransparent:
                    containerIsTransparent,
                containerAlpha: containerAlpha))
        let policyPass: Pass?
        if !viaPolicy {
            policyPass = nil
        } else if callerBorder == .solidStroke {
            policyPass = hasExplicitContainer
                ? Pass(clampOpaque: true,
                       backdrop: .rawResolvedContainer)
                : nil
        } else {
            policyPass = Pass(
                clampOpaque: hasExplicitContainer,
                backdrop: .rawResolvedContainer)
        }
        return Plan(
            outcome: .clampedCallerBorder,
            policyPass: policyPass, stylePass: stylePass)
    }
}

/// Session 1969 (iOS): tab / segmented-item / chip
/// interactive hover-press border gate, mirroring
/// Android PR #5143 (`shouldDrawInteractiveBorder
/// ForTabStyle` + the ThemedChip `drawBorder =
/// false` arm). Borderless editorial styles
/// (SegStyle.text / .pivot) and beveled chrome
/// themes rely on fill-only state overlays, so
/// pointer interaction never paints a four-sided
/// box border around hairline or beveled tabs;
/// only the filled segmented style strokes, and
/// only when neither bevel family is active.
/// Chips never stroke an interactive border at
/// all (Android also re-shapes the chip overlay
/// to its hairline tokens; the shape itself is a
/// host value on iOS). The segmented selector
/// takes the same gate as the tab bar -- Android
/// #5143 wired the selector's interactive state
/// through this exact predicate, so the two
/// surfaces can never drift apart.
///
/// iOS parameters: hover exists only with a
/// pointer (iPad trackpad/mouse); on touch the
/// same gate governs the press overlay. Single
/// window, safe-area chrome; no macOS window
/// copy. Host wiring -- tab/segmented/chip hosts
/// consulting this gate before stroking their
/// hover/press overlay -- stays owed, never
/// faked. UNVERIFIED-ON-APPLE.
enum TabInteractiveBorderPolicy {
    enum Surface: Equatable {
        case tab
        case segmentedItem
        case chip
    }

    static func shouldDraw(
        surface: Surface,
        segStyle: SegStyle,
        isRetroBevel: Bool,
        isSkeuomorphBevel: Bool
    ) -> Bool {
        switch surface {
        case .chip:
            return false
        case .tab, .segmentedItem:
            return segStyle == .fill
                && !isRetroBevel
                && !isSkeuomorphBevel
        }
    }
}


/// Session 1970: host resolver for the s1969 gate.
/// Tab / segmented / chip hosts hold a LayoutPack,
/// not raw style flags, so the derivation lives
/// here once: seg style from the pack's semantic
/// look (canonical table, extension packs take
/// semanticLook's fill fallback), retro bevel
/// from the structural nav chrome (Android
/// usesRetroBevelChrome is bevel surface on the
/// win95/winamp nav chromes; iOS carries those
/// chromes directly), skeuomorph tactile bevel
/// from the key-keyed SurfaceChromePolicy helper
/// (that pack is not shipped on iOS yet, so the
/// arm is inert until it lands -- kept so the
/// gate is complete when it does). No iOS view
/// strokes a hover overlay yet (onHover search:
/// tests only), so this is the seam hosts
/// consult, not a claim a host already does.
/// UNVERIFIED-ON-APPLE.
extension TabInteractiveBorderPolicy {
    static func shouldDraw(
        surface: Surface,
        layout: LayoutPack
    ) -> Bool {
        shouldDraw(
            surface: surface,
            segStyle: layout.semanticLook.seg,
            isRetroBevel: layout.navChrome
                == .win95Classic
                || layout.navChrome == .winampClassic,
            isSkeuomorphBevel: SurfaceChromePolicy
                .usesSkeuomorphTactileBevel(
                    forLayoutKey: layout.key))
    }

    /// Mirror cycle 1077 host decision: the
    /// interactive border strokes only while the
    /// tab / segmented item is actually pressed
    /// (touch) or hovered (iPad pointer), and
    /// only where the s1969/s1970 gate allows a
    /// border at all. Idle, borderless-editorial,
    /// retro/skeuomorph-bevel, and chip surfaces
    /// stay fill-only; the keyboard focus ring
    /// is a separate indicator and never routes
    /// through here.
    static func hostShouldStroke(
        surface: Surface,
        layout: LayoutPack,
        isPressed: Bool,
        isHovered: Bool
    ) -> Bool {
        shouldDraw(surface: surface, layout: layout)
            && (isPressed || isHovered)
    }
}

// MARK: - Segmented bar fit-or-scroll widths (s1984)

/// Android segmented-bar widths. `widths` is
/// `computeSegmentedBarWidthsPx` (b40805ca) verbatim:
/// segments that fit expand to fill the tray, overflow
/// keeps intrinsic widths. Since Android 8da3b522 the
/// scroll layout no longer calls it: fill-distributing
/// leftover width made compact tabs wider than standard
/// ones (smaller outer padding/spacing left more to
/// distribute), inverting density monotonicity.
/// Scrollable bars therefore keep intrinsic,
/// density-scaled widths via `scrollLayoutWidths`.
/// iOS parameters: whole points (host rounds measured
/// intrinsic widths, Dynamic Type included, before
/// calling); the 44 pt minimum tab height is a separate
/// host floor, never traded against width here. Pivot
/// style is excluded on Android and stays excluded.
enum SegmentedBarWidthPolicy {
    /// Android `useFitOrScrollLayout`: scroll mode only,
    /// never the pivot style.
    static func usesFitOrScrollLayout(
        isScrollMode: Bool, styleIsPivot: Bool
    ) -> Bool {
        isScrollMode && !styleIsPivot
    }

    /// Android scroll-layout minimum segment width
    /// (`64.dp.roundToPx()`), whole points.
    static let minSegmentWidth = 64

    /// Android 8da3b522 scroll-layout target widths:
    /// intrinsic widths floored at `minSegmentWidth`,
    /// leftover tray width never distributed, so a
    /// compact-density bar can never render wider tabs
    /// than a standard-density one. This is the
    /// explicitly-scrollable arm of `fitOrScrollWidths`;
    /// the tray width and spacing do not enter it.
    static func scrollLayoutWidths(
        intrinsicWidths: [Int]
    ) -> [Int] {
        intrinsicWidths.map { max($0, minSegmentWidth) }
    }

    /// Android 2f76d674 fit-or-scroll verdict. Intrinsic
    /// widths are floored at `minSegmentWidth` first.
    /// Explicitly scrollable bars keep those floored
    /// widths (leftover never distributed, density
    /// monotonicity preserved). Bars that only scroll
    /// because the panel is narrow are fill bars: when
    /// the floored segments fit the measured inner tray
    /// width they fill it via `widths`, and on overflow
    /// `widths` returns them unchanged so scrolling
    /// preserves full labels. An unmeasured (nil) or
    /// non-positive tray never fills.
    static func fitOrScrollWidths(
        intrinsicWidths: [Int],
        availableInnerWidth: Int?,
        spacing: Int,
        explicitlyScrollable: Bool
    ) -> [Int] {
        let floored = scrollLayoutWidths(
            intrinsicWidths: intrinsicWidths)
        guard !explicitlyScrollable,
              let availableInnerWidth,
              availableInnerWidth > 0
        else { return floored }
        return widths(
            intrinsicWidths: floored,
            availableWidth: availableInnerWidth,
            spacing: spacing)
    }

    static func widths(
        intrinsicWidths: [Int],
        availableWidth: Int,
        spacing: Int
    ) -> [Int] {
        if intrinsicWidths.isEmpty { return [] }
        if availableWidth <= 0 { return intrinsicWidths }
        let count = intrinsicWidths.count
        let totalSpacing = max(spacing, 0) * (count - 1)
        let contentAvailable = availableWidth - totalSpacing
        let totalIntrinsic = intrinsicWidths.reduce(0, +)
        if contentAvailable <= 0
            || totalIntrinsic >= contentAvailable {
            return intrinsicWidths
        }
        let baseEqual = contentAvailable / count
        let equalRemainder = contentAvailable % count
        // Android 7934b5fd: reserve the remainder
        // points for labels that cannot fit in
        // baseEqual first; spend any discretionary
        // remainder on leading slots to retain stable
        // ordering. The old leading-slots-first split
        // could leave a later label one point short
        // of its intrinsic width and fall through to
        // the uneven-fill arm even though a balanced
        // allocation existed.
        let maxEqual = baseEqual
            + (equalRemainder > 0 ? 1 : 0)
        let requiredRemainder = intrinsicWidths
            .filter { $0 > baseEqual }.count
        if requiredRemainder <= equalRemainder
            && intrinsicWidths.allSatisfy({
                $0 <= maxEqual
            }) {
            var discretionaryRemainder =
                equalRemainder - requiredRemainder
            return intrinsicWidths.map { intrinsic in
                if intrinsic > baseEqual {
                    return baseEqual + 1
                }
                if discretionaryRemainder > 0 {
                    discretionaryRemainder -= 1
                    return baseEqual + 1
                }
                return baseEqual
            }
        }
        let extra = contentAvailable - totalIntrinsic
        let extraPerItem = extra / count
        let extraRemainder = extra % count
        return intrinsicWidths.enumerated().map { index, width in
            width + extraPerItem
                + (index < extraRemainder ? 1 : 0)
        }
    }
}

// MARK: - Segmented label frosted-host scope (s2007)

/// Android 2f76d674 (`ThemedSegmentedSubViewBar`): the
/// segmented bar's `labelProvider` runs inside the
/// frosted-host scope the selector will render in, so
/// labels composed there observe
/// `LocalFrostedBackdropHost = true` on frosted fill
/// packs. The selector itself is nested back under the
/// caller's host value so it still applies its own
/// liquid-glass container instead of treating itself as
/// nested. Options and selector share that provider
/// scope: snapshot reads in the label/enabled providers
/// subscribe the shared scope, so the selector
/// recomposes with fresh options when they change
/// (evaluating options in a scope the selector is
/// outside of left stale enabled state).
///
/// iOS has no frosted-backdrop environment value yet
/// (code search `FrostedBackdrop` = 0 at 6a2e6a8a), so
/// this is the scope verdict the segmented host must
/// consume when it publishes one: evaluate the label
/// provider under `labelScopeFrostedHost`, render the
/// selector under `selectorScopeFrostedHost` (the
/// caller's value, verbatim), and keep both in the
/// same view-update scope so provider reads (e.g. a
/// caller-side locked state) invalidate the selector
/// with the options. Reduce Transparency is not part
/// of the Android verdict; the material layer resolves
/// it separately (`translucentSurfaceStyle`), exactly
/// as Android's glass container does downstream.
enum SegmentedLabelFrostedHostPolicy {
    /// Android `labelFrostedHost`, verbatim:
    /// `inFrostedHost || (navChrome != PIP_BOY &&
    /// seg == FILL && surfaceTreatment == FROSTED &&
    /// glassEnabled)`. An unknown surface treatment
    /// (nil) never promotes the label scope.
    static func labelScopeFrostedHost(
        callerInFrostedHost: Bool,
        navChromeIsPipBoy: Bool,
        seg: SegStyle,
        surfaceTreatment: SurfaceTreatment?,
        glassEffectsEnabled: Bool
    ) -> Bool {
        callerInFrostedHost
            || (!navChromeIsPipBoy
                && seg == .fill
                && surfaceTreatment == .frosted
                && glassEffectsEnabled)
    }

    /// Keyed convenience over the s1768
    /// `SurfaceChromePolicy` table: unknown/nil layout
    /// keys resolve a nil treatment and never promote.
    static func labelScopeFrostedHost(
        callerInFrostedHost: Bool,
        layoutKey: String?,
        navChromeIsPipBoy: Bool,
        seg: SegStyle,
        glassEffectsEnabled: Bool
    ) -> Bool {
        labelScopeFrostedHost(
            callerInFrostedHost: callerInFrostedHost,
            navChromeIsPipBoy: navChromeIsPipBoy,
            seg: seg,
            surfaceTreatment: SurfaceChromePolicy
                .surfaceTreatment(forLayoutKey: layoutKey),
            glassEffectsEnabled: glassEffectsEnabled)
    }

    /// The selector renders under the caller's host
    /// value, never the promoted label value, so it
    /// applies its own liquid-glass container instead
    /// of treating itself as nested in a frosted host.
    static func selectorScopeFrostedHost(
        callerInFrostedHost: Bool
    ) -> Bool {
        callerInFrostedHost
    }
}

// Mirror cycle 1104: segmented frosted-host wiring
// (queued by s2007). The host publishes the label
// scope through the environment so label subtrees
// observe a frosted backdrop, while the selector
// subtree is re-nested under the caller's original
// value and applies its own liquid-glass container,
// matching Android 2f76d674. iOS parameters: a
// SwiftUI environment value on the single-window
// touch shell; no macOS window/menu state involved.
private struct FrostedBackdropHostKey: EnvironmentKey {
    static let defaultValue: Bool = false
}

extension EnvironmentValues {
    /// Whether this subtree renders inside a frosted
    /// backdrop host. Defaults to false; only a
    /// segmented label scope (or an explicit caller
    /// host) promotes it.
    var frostedBackdropHost: Bool {
        get { self[FrostedBackdropHostKey.self] }
        set { self[FrostedBackdropHostKey.self] = newValue }
    }
}

/// The two scopes one segmented host publishes: the
/// promoted label scope and the caller-verbatim
/// selector scope. They differ exactly when the
/// frosted fill pack promotes the labels.
struct SegmentedFrostedHostScopes: Equatable {
    let label: Bool
    let selector: Bool
}

extension SegmentedLabelFrostedHostPolicy {
    static func scopes(
        callerInFrostedHost: Bool,
        navChrome: NavChrome,
        seg: SegStyle,
        surfaceTreatment: SurfaceTreatment?,
        glassEffectsEnabled: Bool
    ) -> SegmentedFrostedHostScopes {
        SegmentedFrostedHostScopes(
            label: labelScopeFrostedHost(
                callerInFrostedHost: callerInFrostedHost,
                navChromeIsPipBoy: navChrome == .pipBoy,
                seg: seg,
                surfaceTreatment: surfaceTreatment,
                glassEffectsEnabled: glassEffectsEnabled),
            selector: selectorScopeFrostedHost(
                callerInFrostedHost: callerInFrostedHost))
    }

    static func scopes(
        callerInFrostedHost: Bool,
        layoutKey: String?,
        navChrome: NavChrome,
        seg: SegStyle,
        glassEffectsEnabled: Bool
    ) -> SegmentedFrostedHostScopes {
        scopes(
            callerInFrostedHost: callerInFrostedHost,
            navChrome: navChrome,
            seg: seg,
            surfaceTreatment: SurfaceChromePolicy
                .surfaceTreatment(forLayoutKey: layoutKey),
            glassEffectsEnabled: glassEffectsEnabled)
    }
}

private struct SegmentedLabelFrostedHostModifier:
    ViewModifier {
    let navChrome: NavChrome
    let seg: SegStyle
    let surfaceTreatment: SurfaceTreatment?
    let glassEffectsEnabled: Bool

    @Environment(\.frostedBackdropHost)
    private var callerInFrostedHost

    func body(content: Content) -> some View {
        content.environment(
            \.frostedBackdropHost,
            SegmentedLabelFrostedHostPolicy.scopes(
                callerInFrostedHost: callerInFrostedHost,
                navChrome: navChrome,
                seg: seg,
                surfaceTreatment: surfaceTreatment,
                glassEffectsEnabled: glassEffectsEnabled
            ).label)
    }
}

extension View {
    /// Publish the segmented label scope to this
    /// subtree. Apply to the label provider only, in
    /// the same view-update scope as the selector;
    /// the caller value is read from the environment
    /// above this modifier, before promotion.
    func segmentedLabelFrostedHost(
        navChrome: NavChrome,
        seg: SegStyle,
        surfaceTreatment: SurfaceTreatment?,
        glassEffectsEnabled: Bool
    ) -> some View {
        modifier(SegmentedLabelFrostedHostModifier(
            navChrome: navChrome,
            seg: seg,
            surfaceTreatment: surfaceTreatment,
            glassEffectsEnabled: glassEffectsEnabled))
    }

    /// Re-nest the selector under the caller's
    /// original host value, captured above the label
    /// scope, so it never mistakes the promoted label
    /// scope for its own frosted host.
    func segmentedSelectorFrostedHost(
        callerInFrostedHost: Bool
    ) -> some View {
        environment(
            \.frostedBackdropHost,
            SegmentedLabelFrostedHostPolicy
                .selectorScopeFrostedHost(
                    callerInFrostedHost:
                        callerInFrostedHost))
    }
}

// Mirror cycle 1116: Compact Dock control border
// widths honour the resolved controlBorderWidth
// (Android 29a2f275 / 974e2642, SkinNativeControls
// compact switch/checkbox/radio/slider-thumb). The
// switch track takes controlBorderWidth verbatim;
// checkbox, radio and slider thumb keep their
// baseline floors (1.25, radio 1.75 selected /
// 1.25 unselected) and rise with it, so high
// contrast (controlBorderWidth 2) and custom pack
// widths (3) widen every compact control border
// instead of only some. Input is the RESOLVED
// token (LinkpointTheme.controlBorderWidth, already
// floored at 1 / 2 high-contrast); a non-finite or
// sub-floor input resolves to the 1 pt producer
// floor, never to an invisible or unbounded stroke.
// iOS hosts are native Toggle / SF-symbol rows
// today (AccessibleControls), so this is the policy
// seam a custom compact indicator host consumes;
// touch targets stay 44 pt regardless of stroke.
// UNVERIFIED-ON-APPLE.
/// Shared control border width floor policy (`skin-contracts.v2.json`),
/// subsuming `CompactDockControlBorderPolicy` and mirroring Android's
/// `resolveSkinControlBorderWidth`, `resolveEditorialRadioBorderWidth`,
/// and `resolveSegmentedBlock*` helpers. Pure Swift with no UIKit dependency.
enum ControlBorderWidthPolicy {
    static let baseMinWidthPt: Double = 1
    static let highContrastMinWidthPt: Double = 2
    static let editorialRadioSelectedMinWidthPt: Double = 1.5
    static let chamferFloaterMinWidthPt: Double = 1.25
    static let segmentedBlockTerminalCornerRadiusPt: Double = 2
    static let segmentedBlockDefaultCornerRadiusPt: Double = 0

    struct CompactDockWidths: Equatable {
        let switchPt: Double
        let checkboxPt: Double
        let radioPt: Double
        let sliderThumbPt: Double
    }

    static func sanitisedControlBorderWidthPt(
        _ controlBorderWidthPt: Double,
        highContrast: Bool = false
    ) -> Double {
        let floor = highContrast ? highContrastMinWidthPt : baseMinWidthPt
        guard controlBorderWidthPt.isFinite else { return floor }
        return max(controlBorderWidthPt, floor)
    }

    /// Mirrors Android `resolveSkinControlBorderWidth(resolved, baseWidth)`.
    static func resolve(
        controlBorderWidthPt: Double,
        baseWidthPt: Double = baseMinWidthPt,
        highContrast: Bool = false
    ) -> Double {
        let resolved = sanitisedControlBorderWidthPt(
            controlBorderWidthPt,
            highContrast: highContrast
        )
        let safeBase = baseWidthPt.isFinite ? max(baseWidthPt, 0) : baseMinWidthPt
        return max(resolved, safeBase)
    }

    /// Mirrors Android `resolveEditorialRadioBorderWidth(resolved, selected)`.
    static func editorialRadioBorderWidthPt(
        controlBorderWidthPt: Double,
        selected: Bool,
        highContrast: Bool = false
    ) -> Double {
        let resolved = sanitisedControlBorderWidthPt(
            controlBorderWidthPt,
            highContrast: highContrast
        )
        return selected
            ? max(resolved, editorialRadioSelectedMinWidthPt)
            : resolved
    }

    /// Mirrors Android `resolveSegmentedBlockCornerRadius(resolved)`.
    static func segmentedBlockCornerRadiusPt(for navChrome: NavChrome) -> Double {
        navChrome == .bottomTerminal
            ? segmentedBlockTerminalCornerRadiusPt
            : segmentedBlockDefaultCornerRadiusPt
    }

    /// Mirrors Android `resolveSegmentedBlockStrokeWidth(resolved)`.
    static func segmentedBlockStrokeWidthPt(
        controlBorderWidthPt: Double,
        highContrast: Bool = false
    ) -> Double {
        sanitisedControlBorderWidthPt(
            controlBorderWidthPt,
            highContrast: highContrast
        )
    }

    /// Subsumed compact-dock control border width floors (1 / 1.25 / 1.75 selected radio).
    static func compactDockWidths(
        controlBorderWidthPt: Double,
        radioSelected: Bool,
        highContrast: Bool = false
    ) -> CompactDockWidths {
        let resolved = sanitisedControlBorderWidthPt(
            controlBorderWidthPt,
            highContrast: highContrast
        )
        return CompactDockWidths(
            switchPt: resolved,
            checkboxPt: max(resolved, 1.25),
            radioPt: max(resolved, radioSelected ? 1.75 : 1.25),
            sliderThumbPt: max(resolved, 1.25)
        )
    }
}

enum CompactDockControlBorderPolicy {
    struct Widths: Equatable {
        let switchPt: Double
        let checkboxPt: Double
        let radioPt: Double
        let sliderThumbPt: Double
    }

    static func widths(
        controlBorderWidthPt: Double,
        radioSelected: Bool
    ) -> Widths {
        let w = ControlBorderWidthPolicy.compactDockWidths(
            controlBorderWidthPt: controlBorderWidthPt,
            radioSelected: radioSelected
        )
        return Widths(
            switchPt: w.switchPt,
            checkboxPt: w.checkboxPt,
            radioPt: w.radioPt,
            sliderThumbPt: w.sliderThumbPt
        )
    }
}

// MARK: - Themed tab-row / button high-contrast floors (c1118)

/// Android 7aa9bb7e: `resolveThemedTabRowStyle` and the gloss
/// primary/tonal arms of `resolveThemedButtonColors` stopped
/// hardcoding WCAG AA (4.5 text / 3.0 chrome) and now propagate
/// `textFloor(highContrast)` (7.0 in HC) / `chromeFloor` (4.5
/// in HC). iOS had the floor helpers (FrostedRadialPieContrast-
/// Policy) and gloss/frosted pie consumers, but no tab-row or
/// button resolver seam, so a themed tab row / gloss button
/// host had nowhere to get HC-correct colours. This is that
/// seam, in iOS parameters: one single-window tab row inside
/// the safe area (above the home indicator), touch labels,
/// `highContrast` fed from the accessibility setting /
/// Increase Contrast, no hover or keyboard-focus colour arm.
/// The host supplies resolved look colours and, for frosted,
/// the composite envelope (nested host+inset envelopes are
/// concatenated by the host, exactly as Android builds
/// `nestedEnvelope`); container/divider geometry, indicator
/// and shapes stay host-owned. UNVERIFIED-ON-APPLE.
enum ThemedTabRowButtonContrastPolicy {
    struct TabRowColors: Equatable {
        let content: LinkpointRGB
        let unselectedContent: LinkpointRGB
        let divider: LinkpointRGB
    }

    enum TabRowSurface {
        /// Frosted treatment: every colour must clear its
        /// floor against every envelope surface.
        case frostedEnvelope([LinkpointRGB])
        /// Gloss treatment with the specular highlight.
        case gloss(highlight: LinkpointRGB)
        /// Standard treatment on the opaque container.
        case plain
    }

    static func textFloor(highContrast: Bool) -> Double {
        FrostedRadialPieContrastPolicy.textFloor(
            highContrast: highContrast)
    }

    static func chromeFloor(highContrast: Bool) -> Double {
        FrostedRadialPieContrastPolicy.chromeFloor(
            highContrast: highContrast)
    }

    static func tabRowColors(
        surface: TabRowSurface,
        container: LinkpointRGB,
        content: LinkpointRGB,
        unselectedContent: LinkpointRGB,
        divider: LinkpointRGB,
        alternateContent: LinkpointRGB,
        highContrast: Bool
    ) -> TabRowColors {
        let text = textFloor(highContrast: highContrast)
        let chrome = chromeFloor(highContrast: highContrast)
        switch surface {
        case .frostedEnvelope(let envelope):
            return TabRowColors(
                content: ColorContrast.ensureMinContrastAgainstAll(
                    content, backgrounds: envelope, minRatio: text),
                unselectedContent:
                    ColorContrast.ensureMinContrastAgainstAll(
                        unselectedContent, backgrounds: envelope,
                        minRatio: text),
                divider: ColorContrast.ensureMinContrastAgainstAll(
                    divider, backgrounds: envelope, minRatio: chrome))
        case .gloss(let highlight):
            let glossed = ColorContrast.aeroGlossCompositedSurface(
                base: container, highlight: highlight)
            return TabRowColors(
                content: ColorContrast.bestOnGlossedColor(
                    base: container, highlight: highlight,
                    preferred: content, alternate: alternateContent,
                    minRatio: text),
                unselectedContent: ColorContrast.bestOnGlossedColor(
                    base: container, highlight: highlight,
                    preferred: unselectedContent,
                    alternate: alternateContent, minRatio: text),
                divider: ColorContrast.ensureMinContrastAgainstBoth(
                    divider, bg1: container, bg2: glossed,
                    minRatio: chrome))
        case .plain:
            // Divider passthrough is Android-verbatim: the plain
            // arm returns dividerStyle.color unensured (the
            // divider producer owns its floor there). Flagged,
            // not silently "fixed" here, so parity stays
            // auditable; pivot/text tab styles likewise bypass
            // this resolver on Android and must arrive floored.
            return TabRowColors(
                content: ColorContrast.ensureMinContrast(
                    fg: content, bg: container, minRatio: text),
                unselectedContent: ColorContrast.ensureMinContrast(
                    fg: unselectedContent, bg: container,
                    minRatio: text),
                divider: divider)
        }
    }

    /// Gloss primary/tonal button content (Android
    /// `resolveThemedButtonColors`): gloss buttons resolve
    /// through `bestOnGlossedColor` at the HC text floor;
    /// non-gloss buttons keep the look colour untouched
    /// (producer-floored), exactly as Android.
    static func buttonContent(
        container: LinkpointRGB,
        highlight: LinkpointRGB,
        preferred: LinkpointRGB,
        alternate: LinkpointRGB,
        highContrast: Bool,
        isGloss: Bool
    ) -> LinkpointRGB {
        guard isGloss else { return preferred }
        return ColorContrast.bestOnGlossedColor(
            base: container, highlight: highlight,
            preferred: preferred, alternate: alternate,
            minRatio: textFloor(highContrast: highContrast))
    }
}

// MARK: - Themed surface backdrop rim (s2027)

/// Android 5439c43c: `resolveThemedSurfaceBackdropPolicy`
/// hardcoded WCAG AA chrome (3.0) for the frosted rim border;
/// it now takes `highContrast` and uses
/// `chromeFloor(highContrast)` (4.5 in HC) at both rim sites,
/// with both in-file callers passing `look.highContrast`.
/// iOS had no backdrop-rim seam at all (search backdropRim /
/// surfaceBackdrop: 0), so a frosted card/surface host had
/// nowhere to get an HC-correct rim. This is that seam, in
/// iOS parameters: single-window surface inside the safe
/// area, touch host, `highContrast` fed from Increase
/// Contrast, Reduce Transparency / glass-effects gating and
/// the liquid-glass composite envelope supplied by the host
/// (iOS has no liquidGlassTint/envelope producer yet; the
/// host concatenates contrastRef + envelope exactly as
/// Android builds its background list). Caller-border
/// routing mirrors Android: on a frosted shader surface a
/// solid caller border becomes the rim (colour + width) and
/// the surface border is suppressed; a non-solid caller
/// border is not routed and not suppressed. Width is
/// sanitised (non-finite / non-positive -> 1 pt default).
/// UNVERIFIED-ON-APPLE.
enum ThemedSurfaceBackdropRimPolicy {
    struct Rim: Equatable {
        let color: LinkpointRGB
        let widthPt: Double
        let suppressSurfaceBorder: Bool
    }

    static func chromeFloor(highContrast: Bool) -> Double {
        FrostedRadialPieContrastPolicy.chromeFloor(
            highContrast: highContrast)
    }

    /// Android `defaultFrostedRimBorderColor`: frosted
    /// ensures `outlineVariant` against contrastRef plus
    /// the whole composite envelope; every other treatment
    /// ensures against contrastRef alone. Both at the
    /// chrome floor, never hardcoded AA.
    static func defaultRimBorderColor(
        isFrosted: Bool,
        outlineVariant: LinkpointRGB,
        contrastRef: LinkpointRGB,
        frostedEnvelope: [LinkpointRGB],
        highContrast: Bool
    ) -> LinkpointRGB {
        let floor = chromeFloor(highContrast: highContrast)
        if isFrosted {
            return ColorContrast.ensureMinContrastAgainstAll(
                outlineVariant,
                backgrounds: [contrastRef] + frostedEnvelope,
                minRatio: floor)
        }
        return ColorContrast.ensureMinContrast(
            fg: outlineVariant, bg: contrastRef, minRatio: floor)
    }

    /// Android rim routing (`routeCallerBorderToFrostedRim`
    /// + the frosted arms of `surfaceBorder`).
    static func rim(
        isFrostedShader: Bool,
        callerBorderPresent: Bool,
        callerSolidColor: LinkpointRGB?,
        callerBorderWidthPt: Double?,
        defaultColor: LinkpointRGB
    ) -> Rim {
        let routed = isFrostedShader && callerBorderPresent
            && callerSolidColor != nil
        let suppress = isFrostedShader
            && (!callerBorderPresent || callerSolidColor != nil)
        let width: Double
        if routed, let callerBorderWidthPt,
           callerBorderWidthPt.isFinite, callerBorderWidthPt > 0 {
            width = callerBorderWidthPt
        } else {
            width = 1
        }
        return Rim(
            color: routed ? callerSolidColor! : defaultColor,
            widthPt: width,
            suppressSurfaceBorder: suppress)
    }
}

// MARK: - Themed enabled-state alpha (s2028)

/// Android 2a687b26: `themedEnabledState` became
/// composition-aware -- a null explicit alpha resolves
/// `LocalHighContrastEnabled` at measure time
/// (HIGH_CONTRAST_DISABLED_ALPHA 0.65 in HC, else
/// DISABLED_ALPHA 0.45), an explicit alpha still wins,
/// and enabled content is never dimmed. The same commit
/// gave `resolveSkinSliderAlpha(enabled, highContrast)`
/// and the Mac Aqua segmented-tab gel disabled arm the
/// HC alpha plus a raised floor (WCAG AA text 4.5 in
/// HC, AA chrome 3.0 otherwise); switch/checkbox/radio
/// indicators and the tool-panel close button moved to
/// `stateTokens.disabledAlpha`. iOS had the s1931 token
/// table but no enabled-state/slider/gel entry point
/// (search themedEnabledState / skinSliderAlpha /
/// MacAquaGel: 0), so hosts could still hardcode 0.45.
/// This is that seam, iOS parameters: the host feeds
/// effective high contrast (theme OR Increase Contrast
/// environment, per s1931), applies the opacity without
/// double-dimming native controls, and keeps semantics,
/// focus rings and 44 pt touch targets unchanged.
/// Explicit overrides are sanitised: finite values clamp
/// to 0...1, garbage falls back to the resolved alpha
/// (Android trusts its Float; iOS hosts pass Doubles
/// from layout math). UNVERIFIED-ON-APPLE.
enum ThemedEnabledStatePolicy {
    /// Android `resolveThemedDisabledAlpha`.
    static func resolveDisabledAlpha(
        highContrast: Bool
    ) -> Double {
        highContrast
            ? ThemedControlStateTokens.highContrastDisabledAlpha
            : ThemedControlStateTokens.standardDisabledAlpha
    }

    /// Android `Modifier.themedEnabledState`: enabled
    /// is never dimmed (even with an explicit alpha);
    /// disabled uses the explicit alpha when given,
    /// else resolves high contrast.
    static func opacity(
        enabled: Bool,
        highContrast: Bool,
        explicitDisabledAlpha: Double? = nil
    ) -> Double {
        if enabled { return 1 }
        if let explicitDisabledAlpha,
           explicitDisabledAlpha.isFinite {
            return min(max(explicitDisabledAlpha, 0), 1)
        }
        return resolveDisabledAlpha(highContrast: highContrast)
    }

    /// Android `resolveSkinSliderAlpha`.
    static func sliderAlpha(
        enabled: Bool,
        highContrast: Bool
    ) -> Double {
        opacity(enabled: enabled, highContrast: highContrast)
    }

    /// Android Mac Aqua segmented-tab gel disabled arm:
    /// blend alpha and foreground floor both raise in
    /// high contrast; enabled tabs take neither.
    struct SegmentedTabGelDisabled: Equatable {
        let blendAlpha: Double
        let minContrastRatio: Double
    }

    static func segmentedTabGelDisabled(
        highContrast: Bool
    ) -> SegmentedTabGelDisabled {
        SegmentedTabGelDisabled(
            blendAlpha: resolveDisabledAlpha(
                highContrast: highContrast),
            minContrastRatio: highContrast
                ? ColorContrast.wcagAAText
                : ColorContrast.wcagAAChrome)
    }
}

// MARK: - HUD chip background routing (mirror cycle 1119)

// Android 086d66bb pinned the disabled inactive
// frosted-chip fallback: when glass is off or the chip
// sits inside a frosted backdrop host, a disabled chip
// takes the calibrated opaque hudDisabledContainerColor
// token (contrast-floored), NOT the enabled inactive
// container faded to 0.38 alpha. The routing is
// hudChipBackgroundColor + hudChipUsesShaderBackdrop
// (ThemedHudChipResolvers.kt): shader-backdrop chips
// (frosted inactive with glass outside a frosted host,
// Frutiger Aero always, Mac Aqua active) render
// transparent over the shader; otherwise disabled
// chips take the disabled container, enabled active
// chips their active base, enabled inactive CAP chips
// the scheme background at hudChipInactiveAlpha, and
// other enabled inactive chips chipInactiveContainer
// at hudChipInactiveAlpha. iOS had no HUD chip
// background resolver and no hudDisabledContainer
// token (search 0/0 at d1ba8c5f), so the host supplies
// the calibrated disabled container colour (producer
// owed, like the frosted envelope) and this policy
// pins the routing plus the no-fade rule: the disabled
// colour is forced opaque and never alpha-scaled.
// Touch HUD chips over the safe-area-aware world view;
// no macOS parameters. UNVERIFIED-ON-APPLE.

enum ThemedHudChipBackgroundPolicy {
    typealias SurfaceColor =
        ThemedClickableSurfaceDisabledPolicy.SurfaceColor

    /// Android `hudChipUsesShaderBackdrop`, verbatim.
    static func usesShaderBackdrop(
        surfaceTreatment: SurfaceTreatment?,
        navChrome: NavChrome,
        isActive: Bool,
        glassEnabled: Bool = true,
        inFrostedBackdropHost: Bool = false
    ) -> Bool {
        if surfaceTreatment == .frosted && !isActive
            && glassEnabled && !inFrostedBackdropHost {
            return true
        }
        if navChrome == .frutigerAero { return true }
        if navChrome == .macAqua && isActive { return true }
        return false
    }

    private static func sanitisedAlpha(
        _ alpha: Double
    ) -> Double {
        alpha.isFinite ? min(max(alpha, 0), 1) : 0
    }

    /// Android `hudChipBackgroundColor`. Colours are
    /// host-resolved look/scheme values; `isCapCard`
    /// is Android `look.card == CardStyle.CAP`.
    static func background(
        surfaceTreatment: SurfaceTreatment?,
        navChrome: NavChrome,
        isActive: Bool,
        enabled: Bool,
        glassEnabled: Bool = true,
        inFrostedBackdropHost: Bool = false,
        activeBase: SurfaceColor,
        hudDisabledContainer: LinkpointRGB,
        isCapCard: Bool,
        schemeBackground: LinkpointRGB,
        chipInactiveContainer: LinkpointRGB,
        hudChipInactiveAlpha: Double
    ) -> SurfaceColor {
        if usesShaderBackdrop(
            surfaceTreatment: surfaceTreatment,
            navChrome: navChrome,
            isActive: isActive,
            glassEnabled: glassEnabled,
            inFrostedBackdropHost: inFrostedBackdropHost
        ) {
            return .transparent
        }
        if !enabled {
            // 086d66bb: calibrated opaque token, never a
            // 0.38 fade of the enabled fallback.
            return SurfaceColor(
                rgb: hudDisabledContainer, alpha: 1)
        }
        if isActive { return activeBase }
        let alpha = sanitisedAlpha(hudChipInactiveAlpha)
        return SurfaceColor(
            rgb: isCapCard
                ? schemeBackground : chipInactiveContainer,
            alpha: alpha)
    }
}

// MARK: - Liquid Glass chrome high-contrast envelope
// (session 2030, Android a4ac5b2a)
//
// Android resolveLiquidGlassChromeTokens
// (ResolvedLiquidGlassChromeTokens.kt): the five
// liquidGlass* chrome tokens ensure against a composite
// envelope (opaque surfaceContainerHigh + frosted card
// envelope + section/rail/top-bar/dock tint envelopes).
// In high contrast the envelope COLLAPSES to opaque
// surfaceContainerHigh alone, so all five tokens meet
// the elevated floors (text 7.0 / chrome 4.5) across
// every palette; resolving the raised floors against
// the full translucent envelope could fall back to a
// worse extreme (the a5f1b0d6 bug class).
//
// iOS has no liquid-glass tint/composite-envelope
// producer yet, so the host passes its built envelope
// in; this seam owns the collapse rule, the floors,
// and the five ensures. The host envelope is ignored
// wholesale in high contrast -- never merged, never
// sampled. Active-pill border ensures against opaque
// primaryContainer in both modes (Android verbatim).
// UNVERIFIED-ON-APPLE.

enum LiquidGlassChromeContrastPolicy {
    struct Tokens: Equatable {
        let foreground: LinkpointRGB
        let secondaryForeground: LinkpointRGB
        let accentForeground: LinkpointRGB
        let rimBorder: LinkpointRGB
        let activePillBorder: LinkpointRGB
    }

    static func textFloor(highContrast: Bool) -> Double {
        highContrast
            ? ColorContrast.wcagAAAText
            : ColorContrast.wcagAAText
    }

    static func chromeFloor(highContrast: Bool) -> Double {
        highContrast
            ? ColorContrast.wcagHighContrastChrome
            : ColorContrast.wcagAAChrome
    }

    /// The envelope the five tokens ensure against.
    /// High contrast: opaque `surfaceContainerHigh`
    /// only. Otherwise the opaque base first, then the
    /// host-built frosted/tint envelope in host order.
    /// Never empty, so an ensure can never vacuously
    /// pass against no backdrop.
    static func envelope(
        surfaceContainerHigh: LinkpointRGB,
        hostEnvelope: [LinkpointRGB],
        highContrast: Bool
    ) -> [LinkpointRGB] {
        if highContrast {
            return [surfaceContainerHigh]
        }
        return [surfaceContainerHigh] + hostEnvelope
    }

    static func resolve(
        onSurface: LinkpointRGB,
        onSurfaceVariant: LinkpointRGB,
        primary: LinkpointRGB,
        outlineVariant: LinkpointRGB,
        surfaceContainerHigh: LinkpointRGB,
        primaryContainer: LinkpointRGB,
        hostEnvelope: [LinkpointRGB],
        highContrast: Bool
    ) -> Tokens {
        let backdrops = envelope(
            surfaceContainerHigh: surfaceContainerHigh,
            hostEnvelope: hostEnvelope,
            highContrast: highContrast)
        let text = textFloor(highContrast: highContrast)
        let chrome = chromeFloor(
            highContrast: highContrast)
        return Tokens(
            foreground:
                ColorContrast.ensureMinContrastAgainstAll(
                    onSurface, backgrounds: backdrops,
                    minRatio: text),
            secondaryForeground:
                ColorContrast.ensureMinContrastAgainstAll(
                    onSurfaceVariant,
                    backgrounds: backdrops,
                    minRatio: text),
            accentForeground:
                ColorContrast.ensureMinContrastAgainstAll(
                    primary, backgrounds: backdrops,
                    minRatio: text),
            rimBorder:
                ColorContrast.ensureMinContrastAgainstAll(
                    outlineVariant,
                    backgrounds: backdrops,
                    minRatio: chrome),
            activePillBorder:
                ColorContrast.ensureMinContrast(
                    fg: outlineVariant,
                    bg: primaryContainer,
                    minRatio: chrome))
    }
}

// MARK: - Capsule endcap inset (session 2039)

/// Android 903839ef: inner content of a full-pill
/// (999 radius) frosted capsule bar must clear the
/// semicircular endcaps, or leading/trailing items
/// clip into the arc. Only liquidGlass + orbitalHud
/// use frosted capsule corners (Android
/// usesFrostedCapsuleFloaterCorners); other glass
/// chromes (frutigerAero/macAqua/bottomDock/pspXmb)
/// keep their base padding untouched.
enum CapsuleEndcapInsetPolicy {
    static func usesFrostedCapsuleCorners(
        navChrome: NavChrome
    ) -> Bool {
        navChrome == .liquidGlass
            || navChrome == .orbitalHud
    }

    /// Minimum horizontal inset at vertical inset
    /// `verticalPaddingPt` inside a capsule bar of
    /// total height `barHeightPt`: radius
    /// r = height/2, v clamped to 0...r, clearance
    /// r - sqrt(v * (2r - v)) rounded up to whole
    /// points. Non-positive or non-finite height
    /// resolves 0; garbage vertical padding
    /// sanitises to 0 (full-radius clearance).
    static func endcapHorizontalInsetPt(
        barHeightPt: Double,
        verticalPaddingPt: Double = 0
    ) -> Double {
        guard barHeightPt.isFinite, barHeightPt > 0
        else { return 0 }
        let radius = barHeightPt / 2
        let v = verticalPaddingPt.isFinite
            ? min(max(verticalPaddingPt, 0), radius)
            : 0
        let span = (v * (2 * radius - v)).squareRoot()
        return max(radius - span, 0).rounded(.up)
    }

    /// Row padding for a capsule bar: at least the
    /// endcap clearance, never below the caller's
    /// base padding. Non-capsule chromes return the
    /// (sanitised) base unchanged.
    static func barHorizontalPaddingPt(
        navChrome: NavChrome,
        basePaddingPt: Double,
        barHeightPt: Double,
        verticalPaddingPt: Double = 0
    ) -> Double {
        let base = basePaddingPt.isFinite
            ? max(basePaddingPt, 0) : 0
        guard usesFrostedCapsuleCorners(
            navChrome: navChrome)
        else { return base }
        return max(
            base,
            endcapHorizontalInsetPt(
                barHeightPt: barHeightPt,
                verticalPaddingPt: verticalPaddingPt))
    }
}

// Session 2043: Frutiger Aero native-control gloss gate
// (Android e56655cb FrutigerAeroNativeControls.kt).
// Gloss only when the surface treatment is GLOSS, high
// contrast is off, and glass is enabled; HC / glass-off
// controls are fully opaque and every border/thumb/check
// colour is calibrated against the opaque base AND the
// peak-glossed surface (unchecked borders also against
// the host surface). Caller feeds the resolved scheme,
// specular highlight and control tokens; rendering the
// switch/checkbox/radio (44pt targets, VoiceOver) is
// the host's. UNVERIFIED-ON-APPLE.

/// A control fill colour with its render alpha
/// (LinkpointRGB itself stays opaque).
struct FrutigerAeroControlTint: Equatable {
    var color: LinkpointRGB
    var alpha: Double
}

struct FrutigerAeroSwitchColors: Equatable {
    var useGloss: Bool
    var trackTint: FrutigerAeroControlTint
    var trackBorder: LinkpointRGB
    var thumbTopFill: LinkpointRGB
    var thumbBottomFill: LinkpointRGB
    var thumbBorder: LinkpointRGB
}

struct FrutigerAeroCheckboxColors: Equatable {
    var useGloss: Bool
    var boxTint: FrutigerAeroControlTint
    var boxBorder: LinkpointRGB
    var checkTint: LinkpointRGB
}

struct FrutigerAeroRadioColors: Equatable {
    var useGloss: Bool
    var ringTint: FrutigerAeroControlTint
    var ringBorder: LinkpointRGB
    var dotColor: LinkpointRGB
}

enum FrutigerAeroControlPolicy {
    static let switchUncheckedAlpha = 0.78
    static let checkboxUncheckedAlpha = 0.72
    static let radioUnselectedAlpha = 0.75

    static func useGloss(
        surfaceTreatment: SurfaceTreatment?,
        highContrast: Bool,
        glassEnabled: Bool
    ) -> Bool {
        surfaceTreatment == .gloss
            && !highContrast && glassEnabled
    }

    static func chromeFloor(highContrast: Bool) -> Double {
        highContrast
            ? ColorContrast.wcagHighContrastChrome
            : ColorContrast.wcagAAChrome
    }

    static func textFloor(highContrast: Bool) -> Double {
        highContrast
            ? ColorContrast.wcagAAAText
            : ColorContrast.wcagAAText
    }

    private static func opaqueBase(
        active: Bool, scheme: LinkpointScheme
    ) -> LinkpointRGB {
        active ? scheme.primary
            : scheme.surfaceContainerHighest
    }

    private static func glossed(
        _ base: LinkpointRGB, useGloss: Bool,
        highlight: LinkpointRGB
    ) -> LinkpointRGB {
        useGloss
            ? ColorContrast.aeroGlossCompositedSurface(
                base: base, highlight: highlight)
            : base
    }

    private static func border(
        controlBorder: LinkpointRGB, active: Bool,
        base: LinkpointRGB, glossedBase: LinkpointRGB,
        scheme: LinkpointScheme, floor: Double
    ) -> LinkpointRGB {
        if active {
            return ColorContrast
                .ensureMinContrastAgainstBoth(
                    controlBorder, bg1: base,
                    bg2: glossedBase, minRatio: floor)
        }
        return ColorContrast.ensureMinContrastAgainstAll(
            controlBorder,
            backgrounds: [base, glossedBase, scheme.surface],
            minRatio: floor)
    }

    static func switchColors(
        surfaceTreatment: SurfaceTreatment?,
        highContrast: Bool, glassEnabled: Bool,
        scheme: LinkpointScheme,
        specularHighlight: LinkpointRGB,
        controlBorder: LinkpointRGB,
        controlThumbOn: LinkpointRGB,
        controlThumbOff: LinkpointRGB,
        checked: Bool
    ) -> FrutigerAeroSwitchColors {
        let gloss = useGloss(
            surfaceTreatment: surfaceTreatment,
            highContrast: highContrast,
            glassEnabled: glassEnabled)
        let floor = chromeFloor(highContrast: highContrast)
        let base = opaqueBase(active: checked, scheme: scheme)
        let glossedBase = glossed(
            base, useGloss: gloss, highlight: specularHighlight)
        let preferredTop = gloss
            ? specularHighlight
            : (checked ? controlThumbOn : controlThumbOff)
        let thumbTop = ColorContrast
            .ensureMinContrastAgainstBoth(
                preferredTop, bg1: base, bg2: glossedBase,
                minRatio: floor)
        let thumbBottom = gloss
            ? ColorContrast.ensureMinContrastAgainstBoth(
                scheme.surfaceContainerHigh, bg1: base,
                bg2: glossedBase, minRatio: floor)
            : thumbTop
        return FrutigerAeroSwitchColors(
            useGloss: gloss,
            trackTint: FrutigerAeroControlTint(
                color: base,
                alpha: gloss && !checked
                    ? switchUncheckedAlpha : 1),
            trackBorder: border(
                controlBorder: controlBorder,
                active: checked, base: base,
                glossedBase: glossedBase, scheme: scheme,
                floor: floor),
            thumbTopFill: thumbTop,
            thumbBottomFill: thumbBottom,
            thumbBorder: ColorContrast
                .ensureMinContrastAgainstBoth(
                    gloss ? specularHighlight : controlBorder,
                    bg1: base, bg2: glossedBase,
                    minRatio: floor))
    }

    static func checkboxColors(
        surfaceTreatment: SurfaceTreatment?,
        highContrast: Bool, glassEnabled: Bool,
        scheme: LinkpointScheme,
        specularHighlight: LinkpointRGB,
        controlBorder: LinkpointRGB,
        checked: Bool
    ) -> FrutigerAeroCheckboxColors {
        let gloss = useGloss(
            surfaceTreatment: surfaceTreatment,
            highContrast: highContrast,
            glassEnabled: glassEnabled)
        let base = opaqueBase(active: checked, scheme: scheme)
        let glossedBase = glossed(
            base, useGloss: gloss, highlight: specularHighlight)
        return FrutigerAeroCheckboxColors(
            useGloss: gloss,
            boxTint: FrutigerAeroControlTint(
                color: base,
                alpha: gloss && !checked
                    ? checkboxUncheckedAlpha : 1),
            boxBorder: border(
                controlBorder: controlBorder,
                active: checked, base: base,
                glossedBase: glossedBase, scheme: scheme,
                floor: chromeFloor(
                    highContrast: highContrast)),
            checkTint: ColorContrast.bestOnGlossedColor(
                base: base, highlight: specularHighlight,
                preferred: scheme.onPrimary,
                alternate: scheme.onSurface,
                minRatio: textFloor(
                    highContrast: highContrast)))
    }

    static func radioColors(
        surfaceTreatment: SurfaceTreatment?,
        highContrast: Bool, glassEnabled: Bool,
        scheme: LinkpointScheme,
        specularHighlight: LinkpointRGB,
        controlBorder: LinkpointRGB,
        selected: Bool
    ) -> FrutigerAeroRadioColors {
        let gloss = useGloss(
            surfaceTreatment: surfaceTreatment,
            highContrast: highContrast,
            glassEnabled: glassEnabled)
        let base = opaqueBase(active: selected, scheme: scheme)
        let glossedBase = glossed(
            base, useGloss: gloss, highlight: specularHighlight)
        return FrutigerAeroRadioColors(
            useGloss: gloss,
            ringTint: FrutigerAeroControlTint(
                color: base,
                alpha: gloss && !selected
                    ? radioUnselectedAlpha : 1),
            ringBorder: border(
                controlBorder: controlBorder,
                active: selected, base: base,
                glossedBase: glossedBase, scheme: scheme,
                floor: chromeFloor(
                    highContrast: highContrast)),
            dotColor: ColorContrast.bestOnGlossedColor(
                base: base, highlight: specularHighlight,
                preferred: scheme.onPrimary,
                alternate: scheme.onSurface,
                minRatio: textFloor(
                    highContrast: highContrast)))
    }
}

/// Feedback / notification card chrome (Android
/// f369bfd3, FeedbackCardChrome.kt): one shared resolver
/// for state blocks, inline status banners and
/// notification cards. Brutalist enforces opaque
/// control-width card + icon-box borders calibrated to
/// the chrome floor (3.0, 4.5 in high contrast) against
/// the container and card/panel surfaces, an opaque
/// flat icon-box fill, an icon tint at the text floor
/// (4.5, 7.0 in high contrast), and monospace
/// letter-spaced headers, uppercased when the look
/// uppercases labels. Non-Brutalist packs keep the
/// subtle 0.14-alpha icon-box fill, no icon-box border,
/// the accent as icon tint and unmodified titles; the
/// card border follows Android's gate (drawn unless a
/// border is required and the look carries none).
/// LinkpointRGB is opaque, so alpha rides beside each
/// colour. Host adoption (state/banner/notification
/// surfaces) is owed; this pins the tokens.
/// UNVERIFIED-ON-APPLE.
enum FeedbackCardChromePolicy {
    struct Border: Equatable {
        var color: LinkpointRGB
        var alpha: Double
        var widthPt: Double
    }

    struct Chrome: Equatable {
        var border: Border?
        var iconBoxContainer: LinkpointRGB
        var iconBoxAlpha: Double
        var iconBoxBorder: Border?
        var iconTint: LinkpointRGB
        var iconTintAlpha: Double
        var headerUsesMono: Bool
        var headerLetterSpacing: Double?
        var headerUppercase: Bool
    }

    static let nonBrutalistIconBoxAlpha = 0.14

    static func textFloor(highContrast: Bool) -> Double {
        highContrast
            ? ColorContrast.wcagAAAText
            : ColorContrast.wcagAAText
    }

    static func chromeFloor(highContrast: Bool) -> Double {
        highContrast
            ? ColorContrast.wcagHighContrastChrome
            : ColorContrast.wcagAAChrome
    }

    /// Android `formatTitle`: uppercases only under a
    /// Brutalist look whose labels uppercase. The locale
    /// is explicit (Environment locale at the host),
    /// never the process default.
    static func formatTitle(
        _ title: String,
        chrome: Chrome,
        locale: Locale
    ) -> String {
        chrome.headerUppercase
            ? title.uppercased(with: locale) : title
    }

    private static func sanitisedAlpha(
        _ alpha: Double
    ) -> Double {
        alpha.isFinite ? min(max(alpha, 0), 1) : 0
    }

    private static func controlWidth(
        _ widthPt: Double,
        highContrast: Bool
    ) -> Double {
        widthPt.isFinite && widthPt > 0
            ? widthPt : (highContrast ? 2 : 1)
    }

    /// Android `resolveInteractiveBorderColor` with
    /// `clampOpaque`: calibrate against the container /
    /// extra backgrounds plus the card-contrast and
    /// panel surfaces at the chrome floor; if the
    /// combined calibration still misses an extra
    /// background, recalibrate against the extras alone.
    private static func calibratedBorderColor(
        _ color: LinkpointRGB,
        containerColor: LinkpointRGB?,
        extraBackgrounds: [LinkpointRGB],
        cardSurface: LinkpointRGB,
        cardContrastSurface: LinkpointRGB,
        panelSurface: LinkpointRGB,
        highContrast: Bool
    ) -> LinkpointRGB {
        var extras: [LinkpointRGB] = []
        var candidates: [LinkpointRGB] = []
        if let containerColor {
            candidates.append(containerColor)
        }
        candidates.append(contentsOf: extraBackgrounds)
        for candidate in candidates
        where candidate != cardSurface
            && candidate != cardContrastSurface
            && candidate != panelSurface
            && !extras.contains(candidate) {
            extras.append(candidate)
        }
        let floor = chromeFloor(highContrast: highContrast)
        let backgrounds = extras
            + [cardContrastSurface, panelSurface]
        let resolved = ColorContrast
            .ensureMinContrastAgainstAll(
                color, backgrounds: backgrounds,
                minRatio: floor)
        if !extras.isEmpty && extras.contains(where: {
            ColorContrast.contrastRatio(resolved, $0) < floor
        }) {
            return ColorContrast
                .ensureMinContrastAgainstAll(
                    color, backgrounds: extras,
                    minRatio: floor)
        }
        return resolved
    }

    static func resolve(
        isBrutalist: Bool,
        accent: LinkpointRGB,
        accentAlpha: Double = 1,
        isActive: Bool = true,
        outlineVariant: LinkpointRGB,
        surfaceContainerLowest: LinkpointRGB,
        containerColor: LinkpointRGB? = nil,
        extraBackgrounds: [LinkpointRGB] = [],
        cardSurface: LinkpointRGB,
        cardContrastSurface: LinkpointRGB,
        panelSurface: LinkpointRGB,
        controlBorderWidthPt: Double,
        highContrast: Bool,
        uppercaseLabels: Bool,
        headerLetterSpacing: Double,
        cardBorderPresent: Bool,
        requireCardBorder: Bool = true,
        nonBrutalistBorderColor: LinkpointRGB? = nil,
        nonBrutalistBorderAlpha: Double? = nil,
        nonBrutalistBorderWidthPt: Double? = nil
    ) -> Chrome {
        let width = controlWidth(
            controlBorderWidthPt,
            highContrast: highContrast)
        if isBrutalist {
            // A transparent accent falls back to the
            // opaque outline variant; any other accent
            // is forced opaque.
            let opaqueAccent = sanitisedAlpha(accentAlpha) <= 0
                ? outlineVariant : accent
            let rawBorder = isActive
                ? opaqueAccent : outlineVariant
            let border = Border(
                color: calibratedBorderColor(
                    rawBorder,
                    containerColor: containerColor,
                    extraBackgrounds: extraBackgrounds,
                    cardSurface: cardSurface,
                    cardContrastSurface: cardContrastSurface,
                    panelSurface: panelSurface,
                    highContrast: highContrast),
                alpha: 1,
                widthPt: width)
            var iconExtras: [LinkpointRGB] = []
            if let containerColor {
                iconExtras.append(containerColor)
            }
            iconExtras.append(contentsOf: extraBackgrounds)
            let iconBoxBorder = Border(
                color: calibratedBorderColor(
                    rawBorder,
                    containerColor: surfaceContainerLowest,
                    extraBackgrounds: iconExtras,
                    cardSurface: cardSurface,
                    cardContrastSurface: cardContrastSurface,
                    panelSurface: panelSurface,
                    highContrast: highContrast),
                alpha: 1,
                widthPt: width)
            return Chrome(
                border: border,
                iconBoxContainer: surfaceContainerLowest,
                iconBoxAlpha: 1,
                iconBoxBorder: iconBoxBorder,
                iconTint: ColorContrast.ensureMinContrast(
                    fg: opaqueAccent,
                    bg: surfaceContainerLowest,
                    minRatio: textFloor(
                        highContrast: highContrast)),
                iconTintAlpha: 1,
                headerUsesMono: true,
                headerLetterSpacing:
                    headerLetterSpacing.isFinite
                        ? headerLetterSpacing : 0,
                headerUppercase: uppercaseLabels)
        }
        let border: Border?
        if !requireCardBorder || cardBorderPresent {
            let color = nonBrutalistBorderColor
                ?? (isActive ? accent : outlineVariant)
            let alpha = sanitisedAlpha(
                nonBrutalistBorderAlpha
                    ?? (nonBrutalistBorderColor != nil
                        ? 1
                        : (isActive ? accentAlpha : 1)))
            // Android borderStroke() calibrates when
            // high contrast clamps opaque or the stroke
            // is translucent; alpha itself is preserved.
            let calibrated = highContrast || alpha < 1
                ? calibratedBorderColor(
                    color,
                    containerColor: nil,
                    extraBackgrounds: [],
                    cardSurface: cardSurface,
                    cardContrastSurface: cardContrastSurface,
                    panelSurface: panelSurface,
                    highContrast: highContrast)
                : color
            let requested = nonBrutalistBorderWidthPt
                .flatMap { $0.isFinite ? $0 : nil }
                ?? width
            border = Border(
                color: calibrated,
                alpha: alpha,
                widthPt: alpha <= 0
                    ? requested : max(requested, width))
        } else {
            border = nil
        }
        return Chrome(
            border: border,
            iconBoxContainer: accent,
            iconBoxAlpha: nonBrutalistIconBoxAlpha,
            iconBoxBorder: nil,
            iconTint: accent,
            iconTintAlpha: sanitisedAlpha(accentAlpha),
            headerUsesMono: false,
            headerLetterSpacing: nil,
            headerUppercase: false)
    }
}

/// Brutalist radial HUD tokens (Android 34585a59):
/// the virtual joystick and radial pie menu enforce
/// opaque fills/strokes and the look's button shape
/// (rectangle under Brutalist) for capture/focus rings
/// instead of the circle + translucent defaults every
/// other pack keeps. iOS has no NavChrome.brutalist,
/// ChromeProfile, RadialHudStyle or hudOverlay alpha
/// tokens in ResolvedLook yet, so hosts pass those
/// verdicts in; this pins the shared decisions and
/// alphas. Stroke colours themselves calibrate through
/// HudOverlayBorderPolicy at minAlpha 1 (active base
/// onPrimaryContainer over the active fill, inactive
/// base outlineVariant over the inactive fill), with
/// an extra chrome-floor recalibration when effective
/// high contrast is on but the look itself is not.
/// Host adoption (joystick capture ring + fills, pie
/// slice focus/strokes) is owed. UNVERIFIED-ON-APPLE.
enum BrutalistRadialHudPolicy {
    static let joystickBaseFillIdleAlpha = 0.80
    static let joystickBaseFillPressedAlpha = 0.88
    static let joystickIdleKnobFillAlpha = 0.94
    static let pieActiveStrokeSubtleAlpha = 0.28
    static let pieInactiveStrokeSubtleAlpha = 0.16

    /// Android `navChrome == BRUTALIST ||
    /// chromeProfile == BRUTALIST`, either arm alone.
    static func isBrutalist(
        navChromeIsBrutalist: Bool,
        chromeProfileIsBrutalist: Bool
    ) -> Bool {
        navChromeIsBrutalist || chromeProfileIsBrutalist
    }

    /// Joystick capture ring: button shape under
    /// Cyberpunk octagon or Brutalist, circle else.
    static func joystickCaptureUsesButtonShape(
        radialHudIsCyberpunkOctagon: Bool,
        navChromeIsBrutalist: Bool,
        chromeProfileIsBrutalist: Bool
    ) -> Bool {
        radialHudIsCyberpunkOctagon || isBrutalist(
            navChromeIsBrutalist: navChromeIsBrutalist,
            chromeProfileIsBrutalist:
                chromeProfileIsBrutalist)
    }

    /// Pie slice focus ring: button shape under
    /// Pip-Boy, Cyberpunk octagon or Brutalist;
    /// Stargate and the rest keep the circle.
    static func pieSliceFocusUsesButtonShape(
        navChromeIsPipBoy: Bool,
        radialHudIsCyberpunkOctagon: Bool,
        navChromeIsBrutalist: Bool,
        chromeProfileIsBrutalist: Bool
    ) -> Bool {
        navChromeIsPipBoy
            || joystickCaptureUsesButtonShape(
                radialHudIsCyberpunkOctagon:
                    radialHudIsCyberpunkOctagon,
                navChromeIsBrutalist:
                    navChromeIsBrutalist,
                chromeProfileIsBrutalist:
                    chromeProfileIsBrutalist)
    }

    /// Android `hudOverlaySurfaceAlpha >= 1f`; a
    /// non-finite token compares false, as in Kotlin.
    static func hasOpaqueHudSurface(
        hudOverlaySurfaceAlpha: Double
    ) -> Bool {
        hudOverlaySurfaceAlpha >= 1
    }

    /// Joystick base fill alpha: opaque whenever the
    /// caller already forces an opaque base (frosted /
    /// Aero gloss / Aqua porcelain without glass) or
    /// the HUD surface token is opaque; else pressed
    /// 0.88 / idle 0.80, preserved for other packs.
    static func joystickBaseFillAlpha(
        opaqueBaseFill: Bool,
        hudOverlaySurfaceAlpha: Double,
        isPressed: Bool
    ) -> Double {
        if opaqueBaseFill || hasOpaqueHudSurface(
            hudOverlaySurfaceAlpha:
                hudOverlaySurfaceAlpha) {
            return 1
        }
        return isPressed
            ? joystickBaseFillPressedAlpha
            : joystickBaseFillIdleAlpha
    }

    /// Idle knob fill alpha: opaque under an opaque
    /// HUD surface or the reduced-effects Aero/Aqua
    /// fallback, else 0.94. Run-detent and pressed
    /// knob colours are the host's, unchanged.
    static func joystickIdleKnobFillAlpha(
        hudOverlaySurfaceAlpha: Double,
        opaqueFallback: Bool = false
    ) -> Double {
        if hasOpaqueHudSurface(
            hudOverlaySurfaceAlpha:
                hudOverlaySurfaceAlpha)
            || opaqueFallback {
            return 1
        }
        return joystickIdleKnobFillAlpha
    }

    /// Pie strokes go opaque-calibrated under
    /// Brutalist, or under any non-frosted look whose
    /// HUD border token is already opaque.
    static func pieUsesOpaqueHudBorders(
        isBrutalist: Bool,
        isFrostedSurface: Bool,
        hudOverlayBorderAlpha: Double
    ) -> Bool {
        isBrutalist
            || (!isFrostedSurface
                && hudOverlayBorderAlpha >= 1)
    }

    enum PieStroke: Equatable {
        /// Frosted rim calibrated against the frosted
        /// envelope; alpha is the calibrator's.
        case frostedCalibrated
        /// HudOverlayBorderPolicy at minAlpha 1.
        case opaqueCalibrated
        /// Legacy translucent stroke, alpha pinned.
        case subtle(alpha: Double)
    }

    static func pieActiveStroke(
        useOpaqueHudBorders: Bool
    ) -> PieStroke {
        useOpaqueHudBorders
            ? .opaqueCalibrated
            : .subtle(alpha: pieActiveStrokeSubtleAlpha)
    }

    /// Frosted glass wins over the opaque-border arm
    /// for the inactive stroke, exactly as Android's
    /// when-ordering.
    static func pieInactiveStroke(
        useFrostedGlass: Bool,
        useOpaqueHudBorders: Bool
    ) -> PieStroke {
        if useFrostedGlass { return .frostedCalibrated }
        return useOpaqueHudBorders
            ? .opaqueCalibrated
            : .subtle(
                alpha: pieInactiveStrokeSubtleAlpha)
    }

    /// Extra chrome-floor recalibration (alpha forced
    /// back to 1 after) only when effective high
    /// contrast exceeds the look's own.
    static func pieStrokeNeedsHighContrastRecalibration(
        effectiveHighContrast: Bool,
        lookHighContrast: Bool
    ) -> Bool {
        effectiveHighContrast && !lookHighContrast
    }

    /// Inactive slice fill alpha: frosted without
    /// glass forces opaque; otherwise the HUD surface
    /// token passes through, clamped finite.
    static func pieInactiveFillAlpha(
        isFrostedSurface: Bool,
        glassEnabled: Bool,
        hudOverlaySurfaceAlpha: Double
    ) -> Double {
        if isFrostedSurface && !glassEnabled {
            return 1
        }
        guard hudOverlaySurfaceAlpha.isFinite else {
            return 0
        }
        return min(max(hudOverlaySurfaceAlpha, 0), 1)
    }
}

/// Mirror cycle 1136: Android 375c8595 (newest genuine
/// delta in d040b0e0..d69543ec) -- high-contrast border
/// scaling for floaters, viewport hover tooltips and
/// rounded slider tracks. Before that commit only the
/// tonal arm scaled: a non-tonal tooltip stayed 1 dp and
/// a non-tonal floater kept its window-chrome width in
/// high contrast, and the rounded slider track outline
/// was a fixed hairline. Now high contrast always wins
/// (controlBorderWidth, floored at 2 pt), tonal keeps
/// its borderless standard-contrast arm, and every
/// other arm keeps its standard width. iOS translation:
/// pure pt policy for the touch shell -- tooltip and
/// floater hosts stroke with these widths inside their
/// existing safe-area / 44 pt touch geometry, which the
/// border width never changes; no hover-only reveal is
/// introduced (the tooltip arm only sizes a border for
/// a surface the host already presents).
enum HighContrastOverlayBorderPolicy {
    private static func sanitised(_ value: Double) -> Double {
        value.isFinite ? max(value, 0) : 0
    }

    /// Android resolveViewportHoverTooltipFrameStyle
    /// borderWidthDp (both frame arms): high contrast ->
    /// controlBorderWidth; tonal standard -> 0; else 1.
    /// A garbage control width still floors at the 2 pt
    /// high-contrast minimum LinkpointTheme guarantees.
    static func tooltipBorderWidthPt(
        card: CardStyle,
        highContrast: Bool,
        controlBorderWidthPt: Double
    ) -> Double {
        if highContrast {
            return max(sanitised(controlBorderWidthPt), 2)
        }
        return card == .tonal ? 0 : 1
    }

    /// Android resolveFloaterChromeInternal borderWidth (`ChamferMode`-aware):
    /// sweep-desk keeps its window-chrome width floored at 0,
    /// chamfer frames floor at 1.25, borderless tonal is 0,
    /// high contrast floors at 2, and the standard arm floors at 1.
    static func floaterBorderWidthPt(
        windowChromeBorderWidthPt: Double,
        isSweepDesk: Bool,
        chamferMode: ChamferMode,
        isBorderlessTonal: Bool,
        highContrast: Bool
    ) -> Double {
        let width = sanitised(windowChromeBorderWidthPt)
        if isSweepDesk { return width }
        if chamferMode.isChamfered {
            return max(width, ControlBorderWidthPolicy.chamferFloaterMinWidthPt)
        }
        if isBorderlessTonal { return 0 }
        if highContrast { return max(width, 2) }
        return max(width, 1)
    }

    /// Backward-compatible boolean overload delegating to the `ChamferMode` resolver.
    static func floaterBorderWidthPt(
        windowChromeBorderWidthPt: Double,
        isSweepDesk: Bool,
        isChamferFrame: Bool,
        isBorderlessTonal: Bool,
        highContrast: Bool
    ) -> Double {
        floaterBorderWidthPt(
            windowChromeBorderWidthPt: windowChromeBorderWidthPt,
            isSweepDesk: isSweepDesk,
            chamferMode: isChamferFrame ? .symmetricFourCorner : .none,
            isBorderlessTonal: isBorderlessTonal,
            highContrast: highContrast
        )
    }

    /// Android resolveRoundedSliderTrackStrokeWidth:
    /// high contrast -> controlBorderWidth, else 1.
    static func roundedSliderTrackStrokeWidthPt(
        highContrast: Bool,
        controlBorderWidthPt: Double
    ) -> Double {
        highContrast
            ? max(sanitised(controlBorderWidthPt), 2)
            : 1
    }

    struct RoundedSliderStrokeGeometry: Equatable {
        var strokeWidthPt: Double
        var insetPt: Double
        var innerWidthPt: Double
        var innerHeightPt: Double
        var cornerRadiusPt: Double
        var isVisible: Bool
    }

    /// Android SkinSlider rounded-track draw: the stroke
    /// clamps to the smaller track dimension, the rect
    /// insets by half the stroke, inner size floors at
    /// 0, the corner radius shrinks by half the stroke
    /// floored at 0, and a zero stroke draws nothing.
    static func roundedSliderStrokeGeometry(
        trackWidthPt: Double,
        trackHeightPt: Double,
        cornerRadiusPt: Double,
        highContrast: Bool,
        controlBorderWidthPt: Double
    ) -> RoundedSliderStrokeGeometry {
        let width = sanitised(trackWidthPt)
        let height = sanitised(trackHeightPt)
        let stroke = min(
            roundedSliderTrackStrokeWidthPt(
                highContrast: highContrast,
                controlBorderWidthPt: controlBorderWidthPt
            ),
            min(width, height)
        )
        return RoundedSliderStrokeGeometry(
            strokeWidthPt: stroke,
            insetPt: stroke / 2,
            innerWidthPt: max(width - stroke, 0),
            innerHeightPt: max(height - stroke, 0),
            cornerRadiusPt: max(
                sanitised(cornerRadiusPt) - stroke / 2, 0
            ),
            isVisible: stroke > 0
        )
    }
}

/// Session 2053: Android 3005a24c (queued tonal arm;
/// newest Android 7d6bc1e3 ExperiencesScreen raw-error
/// audited already-iOS -- s2052 store keeps only fixed
/// capability strings + core_error_generic key, so no
/// raw text reaches the hub/profile banner) --
/// centralised M3 tonal border suppression. Android
/// shouldSuppressTonalSurfaceBorder: a default-routed
/// solid (or absent) caller border is suppressed only
/// for the tonal card at standard contrast;
/// high contrast, a caller opting out of the default
/// border, rule-border routing opted out, and
/// non-solid brush (gradient) borders all preserve
/// the border. The role routing suppresses card,
/// tile, badge and panel surfaces and never a
/// viewport overlay. iOS translation: pure policy
/// for the touch shell -- suppression only removes a
/// stroke inside the host's existing safe-area / 44 pt
/// touch geometry, which it never changes; no
/// hover-only reveal is introduced.
enum TonalSurfaceBorderSuppressionPolicy {
    /// Android ThemedSurfaceRole cases this arm routes.
    enum SurfaceRole: Equatable, CaseIterable {
        case card, tile, badge, panel, viewportOverlay
    }

    /// Android caller BorderStroke shape: absent, a
    /// SolidColor brush, or any non-solid brush.
    enum CallerBorder: Equatable, CaseIterable {
        case none, solid, nonSolidBrush
    }

    private static func sanitised(_ value: Double) -> Double {
        value.isFinite ? max(value, 0) : 0
    }

    /// Android shouldSuppressTonalSurfaceBorder,
    /// verbatim arm order.
    static func shouldSuppressTonalSurfaceBorder(
        card: CardStyle,
        highContrast: Bool,
        useDefaultBorder: Bool,
        allowRuleBorderRouting: Bool = true,
        callerBorder: CallerBorder
    ) -> Bool {
        useDefaultBorder
            && allowRuleBorderRouting
            && card == .tonal
            && !highContrast
            && callerBorder != .nonSolidBrush
    }

    /// The tonal arm of Android
    /// shouldSuppressSurfaceRoleBorder: card, tile,
    /// badge and panel route through the tonal
    /// predicate; a viewport overlay never suppresses
    /// on this arm. (The flat/rule arms of the Android
    /// role router are separate policies, not folded
    /// in here.)
    static func tonalArmSuppresses(
        role: SurfaceRole,
        card: CardStyle,
        highContrast: Bool,
        useDefaultBorder: Bool,
        allowRuleBorderRouting: Bool = true,
        callerBorder: CallerBorder
    ) -> Bool {
        if role == .viewportOverlay { return false }
        return shouldSuppressTonalSurfaceBorder(
            card: card,
            highContrast: highContrast,
            useDefaultBorder: useDefaultBorder,
            allowRuleBorderRouting: allowRuleBorderRouting,
            callerBorder: callerBorder
        )
    }

    /// Caller border width after the tonal arm:
    /// suppressed surfaces stroke nothing; every
    /// preserved arm keeps the caller's sanitised
    /// width (high-contrast floors stay with
    /// HighContrastOverlayBorderPolicy / the host).
    static func effectiveCallerBorderWidthPt(
        role: SurfaceRole,
        card: CardStyle,
        highContrast: Bool,
        useDefaultBorder: Bool,
        allowRuleBorderRouting: Bool = true,
        callerBorder: CallerBorder,
        callerBorderWidthPt: Double
    ) -> Double {
        if tonalArmSuppresses(
            role: role,
            card: card,
            highContrast: highContrast,
            useDefaultBorder: useDefaultBorder,
            allowRuleBorderRouting: allowRuleBorderRouting,
            callerBorder: callerBorder
        ) {
            return 0
        }
        return sanitised(callerBorderWidthPt)
    }
}

/// Mirror cycle 1137: the direct-control arms of
/// Android 3005a24c that s2053's surface policy left
/// owed. Controls bypassing the surface policy
/// (master-audio mute, dropdown selector, inline text
/// field, command-palette search, texture console,
/// parcel audio, reader typography toggle,
/// teleport-history trigger/panel) resolve their border
/// through the same borderless-tonal gate; an expanded
/// or listening tonal control signals state with the
/// secondary-container fill and its on-colour instead
/// of a border. iOS translation: pure pt policy for
/// the touch shell -- hosts apply it inside the single
/// window's safe areas, border removal never shrinks
/// the 44 pt touch target, expanded state is
/// touch/VoiceOver state (never hover), and Increase
/// Contrast feeds `highContrast`. Surface-role
/// suppression itself is s2053's
/// TonalSurfaceBorderSuppressionPolicy, not duplicated
/// here. UNVERIFIED-ON-APPLE.
enum TonalDirectControlBorderPolicy {
    enum ContainerTone {
        case input, secondaryContainer, surfaceContainer
    }

    enum ContentTone {
        case inputText, onSecondaryContainer
        case onSurface, onSurfaceVariant
    }

    struct ActiveStateStyle: Equatable {
        var container: ContainerTone
        var primaryContent: ContentTone
        var secondaryContent: ContentTone
        var showsBorder: Bool
    }

    private static func sanitised(_ value: Double) -> Double {
        value.isFinite ? max(value, 0) : 0
    }

    static func isBorderlessTonal(
        card: CardStyle, highContrast: Bool
    ) -> Bool {
        TonalSurfaceBorderSuppressionPolicy
            .shouldSuppressTonalSurfaceBorder(
                card: card, highContrast: highContrast,
                useDefaultBorder: true, callerBorder: .none)
    }

    /// Direct-control gate: borderless tonal resolves
    /// to no border. The reader typography toggle
    /// additionally drops its border on a sharp bevel,
    /// in any contrast.
    static func directControlBorderWidthPt(
        card: CardStyle,
        highContrast: Bool,
        standardWidthPt: Double,
        isSharpBevel: Bool = false
    ) -> Double? {
        if isSharpBevel
            || isBorderlessTonal(
                card: card, highContrast: highContrast) {
            return nil
        }
        return sanitised(standardWidthPt)
    }

    /// Android `resolveLinkpointInlineTextFieldBorder`:
    /// an explicit caller border wins even on tonal;
    /// otherwise tonal standard contrast is borderless
    /// (the 3005a24c fix: high contrast keeps the
    /// border the old tonal-only arm dropped).
    static func inlineTextFieldBorderWidthPt(
        card: CardStyle,
        highContrast: Bool,
        explicitWidthPt: Double?,
        standardWidthPt: Double
    ) -> Double? {
        if let explicitWidthPt {
            return sanitised(explicitWidthPt)
        }
        return directControlBorderWidthPt(
            card: card, highContrast: highContrast,
            standardWidthPt: standardWidthPt)
    }

    /// Android `ThemedDropdownSelector`: expanded tonal
    /// fills secondaryContainer with
    /// onSecondaryContainer content and no border; a
    /// disabled selector keeps the variant content
    /// colour even expanded.
    static func dropdownSelectorStyle(
        expanded: Bool,
        enabled: Bool,
        card: CardStyle,
        highContrast: Bool
    ) -> ActiveStateStyle {
        let tonalExpanded = expanded && isBorderlessTonal(
            card: card, highContrast: highContrast)
        return ActiveStateStyle(
            container: tonalExpanded
                ? .secondaryContainer : .input,
            primaryContent: !enabled
                ? .onSurfaceVariant
                : (tonalExpanded
                    ? .onSecondaryContainer : .inputText),
            secondaryContent: tonalExpanded
                ? .onSecondaryContainer : .onSurfaceVariant,
            showsBorder: !isBorderlessTonal(
                card: card, highContrast: highContrast))
    }

    /// Texture-console sort menu: expanded tonal fills
    /// secondaryContainer, otherwise surfaceContainer.
    static func sortMenuStyle(
        expanded: Bool,
        card: CardStyle,
        highContrast: Bool
    ) -> ActiveStateStyle {
        let tonalExpanded = expanded && isBorderlessTonal(
            card: card, highContrast: highContrast)
        return ActiveStateStyle(
            container: tonalExpanded
                ? .secondaryContainer : .surfaceContainer,
            primaryContent: tonalExpanded
                ? .onSecondaryContainer : .onSurface,
            secondaryContent: tonalExpanded
                ? .onSecondaryContainer : .onSurfaceVariant,
            showsBorder: !isBorderlessTonal(
                card: card, highContrast: highContrast))
    }

    /// Command-palette search bar: listening tonal
    /// fills secondaryContainer; the border gate is
    /// the direct-control gate in every state.
    static func commandPaletteSearchStyle(
        isListening: Bool,
        card: CardStyle,
        highContrast: Bool
    ) -> ActiveStateStyle {
        let tonalListening = isListening
            && isBorderlessTonal(
                card: card, highContrast: highContrast)
        return ActiveStateStyle(
            container: tonalListening
                ? .secondaryContainer : .input,
            primaryContent: tonalListening
                ? .onSecondaryContainer : .inputText,
            secondaryContent: tonalListening
                ? .onSecondaryContainer : .onSurfaceVariant,
            showsBorder: !isBorderlessTonal(
                card: card, highContrast: highContrast))
    }

    /// Estate terrain swatch opt-out: a selected
    /// swatch disables rule-border routing so its
    /// primary selection border survives tonal
    /// suppression.
    static func selectedSwatchAllowRuleBorderRouting(
        isSelected: Bool
    ) -> Bool {
        !isSelected
    }
}

/// Compact-viewport header folding (mirror cycle 1138,
/// Android 997bee73 WindowPosture predicates). On a
/// compact-height container the search/filter header
/// folds into the scrolling list as its first row
/// instead of pinning above it, so short landscape /
/// split-view heights keep list rows visible; large
/// Dynamic Type scales fold/stack the same way.
/// iOS parameters: heights/widths are points AFTER
/// safe-area insets (host subtracts notch/home
/// indicator), `nil` means unspecified (host has not
/// measured yet), folding never shrinks the 44pt
/// touch targets inside the header, and VoiceOver
/// order is unchanged (header row precedes results).
/// Hosts owed: settings/debug/IM-inbox list hosts
/// consume these verdicts; policy only this cycle.
enum CompactHeaderFoldPolicy {
    static let footerFoldMinHeightPt: Double = 420
    static let searchHeaderFoldMinHeightPt: Double = 480
    static let debugFilterStackMinWidthPt: Double = 400
    static let debugRowValueStackMinWidthPt: Double = 360
    static let largeFontCollapseScaleThreshold: Double = 1.5

    /// Non-finite scale degrades to 1.0; negative
    /// clamps to 0 (Android safeScale verbatim).
    static func safeFontScale(_ scale: Double) -> Double {
        scale.isFinite ? max(scale, 0) : 1.0
    }

    private static func isBelow(
        _ valuePt: Double?, _ thresholdPt: Double
    ) -> Bool {
        guard let valuePt, valuePt.isFinite else {
            return false
        }
        return valuePt < thresholdPt
    }

    /// Settings footer folds into the list below
    /// 420pt or at font scale >= 1.5.
    static func shouldFoldSettingsFooterIntoList(
        availableHeightPt: Double?,
        effectiveFontScale: Double
    ) -> Bool {
        isBelow(availableHeightPt, footerFoldMinHeightPt)
            || safeFontScale(effectiveFontScale)
                >= largeFontCollapseScaleThreshold
    }

    /// Search/filter header folds into the list
    /// below 480pt or at font scale >= 1.5.
    static func shouldFoldSearchFilterHeaderIntoList(
        availableHeightPt: Double?,
        effectiveFontScale: Double
    ) -> Bool {
        isBelow(
            availableHeightPt,
            searchHeaderFoldMinHeightPt)
            || safeFontScale(effectiveFontScale)
                >= largeFontCollapseScaleThreshold
    }

    /// Debug "Changed only" toggle stacks below the
    /// chip strip under 400pt width or large type.
    static func shouldStackDebugFilterToggle(
        availableWidthPt: Double?,
        effectiveFontScale: Double
    ) -> Bool {
        isBelow(availableWidthPt, debugFilterStackMinWidthPt)
            || safeFontScale(effectiveFontScale)
                >= largeFontCollapseScaleThreshold
    }

    /// Debug setting value stacks below its key
    /// under 360pt width or large type.
    static func shouldStackDebugSettingValue(
        availableWidthPt: Double?,
        effectiveFontScale: Double
    ) -> Bool {
        isBelow(
            availableWidthPt,
            debugRowValueStackMinWidthPt)
            || safeFontScale(effectiveFontScale)
                >= largeFontCollapseScaleThreshold
    }
}

// Session 2068: tonal direct-control border host
// adoption (Android 3005a24c direct-control arms via
// the c1137 TonalDirectControlBorderPolicy). The
// policy was hostless: no view resolved its border
// through the borderless-tonal gate. This host
// strokes the control outline only when the policy
// returns a width -- tonal standard contrast (and a
// sharp-bevel reader toggle in any contrast) renders
// the content unchanged, so no border is doubled or
// invented, and high contrast keeps the border the
// old tonal-only arm dropped. The inline-text-field
// arm keeps Android's explicit-border-wins rule.
// iOS parameters: card style and high contrast come
// from the live theme (layout semantic look +
// Increase Contrast), the standard width is the
// theme controlBorderWidth floor, and the overlay is
// decorative -- hit testing and VoiceOver grouping
// stay the caller's, and border removal never
// shrinks the 44 pt touch target. Named call sites
// (master-audio mute, dropdown, command palette,
// parcel audio, teleport history) adopt per control;
// bulk/proxy/quick-edit/texture-console phone sheets
// have no iOS host view yet and are not invented
// here. UNVERIFIED-ON-APPLE.
extension TonalDirectControlBorderPolicy {
    /// Host verdict for one direct control: the
    /// border width to stroke (nil = borderless),
    /// sanitised corner, and the decorative-overlay
    /// pins every host inherits.
    struct HostPlan: Equatable {
        let borderWidthPt: Double?
        let cornerRadiusPt: Double
        let hitTestingEnabled: Bool
        let voiceOverHidden: Bool

        var drawsBorder: Bool { borderWidthPt != nil }
    }

    private static func hostPlan(
        borderWidthPt: Double?,
        cornerRadiusPt: Double
    ) -> HostPlan {
        HostPlan(
            borderWidthPt: borderWidthPt,
            cornerRadiusPt: cornerRadiusPt.isFinite
                ? max(cornerRadiusPt, 0) : 0,
            hitTestingEnabled: false,
            voiceOverHidden: true)
    }

    /// Direct-control arm (mute, dropdown, command
    /// palette, parcel audio, reader toggle,
    /// teleport history): borderless tonal, or a
    /// sharp bevel in any contrast, strokes nothing.
    static func directControlHostPlan(
        card: CardStyle,
        highContrast: Bool,
        standardWidthPt: Double,
        isSharpBevel: Bool = false,
        cornerRadiusPt: Double
    ) -> HostPlan {
        hostPlan(
            borderWidthPt: directControlBorderWidthPt(
                card: card,
                highContrast: highContrast,
                standardWidthPt: standardWidthPt,
                isSharpBevel: isSharpBevel),
            cornerRadiusPt: cornerRadiusPt)
    }

    /// Inline-text-field arm: an explicit caller
    /// border wins even on tonal; otherwise the
    /// direct-control gate decides.
    static func inlineTextFieldHostPlan(
        card: CardStyle,
        highContrast: Bool,
        explicitWidthPt: Double?,
        standardWidthPt: Double,
        cornerRadiusPt: Double
    ) -> HostPlan {
        hostPlan(
            borderWidthPt: inlineTextFieldBorderWidthPt(
                card: card,
                highContrast: highContrast,
                explicitWidthPt: explicitWidthPt,
                standardWidthPt: standardWidthPt),
            cornerRadiusPt: cornerRadiusPt)
    }
}

private struct TonalDirectControlBorderHostModifier:
    ViewModifier {
    enum Kind {
        case direct(isSharpBevel: Bool)
        case inlineTextField(explicitWidthPt: Double?)
    }

    var kind: Kind
    var cornerRadius: CGFloat

    @Environment(\.linkpointTheme) private var theme

    private var plan: TonalDirectControlBorderPolicy
        .HostPlan {
        let card = theme.layout.semanticLook.card
        let standard = Double(theme.controlBorderWidth)
        switch kind {
        case .direct(let isSharpBevel):
            return TonalDirectControlBorderPolicy
                .directControlHostPlan(
                    card: card,
                    highContrast: theme.highContrast,
                    standardWidthPt: standard,
                    isSharpBevel: isSharpBevel,
                    cornerRadiusPt: Double(cornerRadius))
        case .inlineTextField(let explicitWidthPt):
            return TonalDirectControlBorderPolicy
                .inlineTextFieldHostPlan(
                    card: card,
                    highContrast: theme.highContrast,
                    explicitWidthPt: explicitWidthPt,
                    standardWidthPt: standard,
                    cornerRadiusPt: Double(cornerRadius))
        }
    }

    @ViewBuilder
    func body(content: Content) -> some View {
        if let width = plan.borderWidthPt {
            content.overlay {
                RoundedRectangle(
                    cornerRadius: CGFloat(
                        plan.cornerRadiusPt))
                    .stroke(
                        theme.scheme.outline.color,
                        lineWidth: CGFloat(width))
                    .allowsHitTesting(
                        plan.hitTestingEnabled)
                    .accessibilityHidden(
                        plan.voiceOverHidden)
            }
        } else {
            content
        }
    }
}

extension View {
    /// Adopt the tonal direct-control border host on
    /// one control. Borderless tonal (or sharp bevel)
    /// leaves the control unchanged; every other pack
    /// strokes the outline at the theme control
    /// border width. Apply per control, never to its
    /// hosting sheet.
    func tonalDirectControlBorderHost(
        cornerRadius: CGFloat,
        isSharpBevel: Bool = false
    ) -> some View {
        modifier(TonalDirectControlBorderHostModifier(
            kind: .direct(isSharpBevel: isSharpBevel),
            cornerRadius: cornerRadius))
    }

    /// Inline-text-field arm of the tonal
    /// direct-control border host: an explicit caller
    /// border width wins even on tonal.
    func tonalInlineTextFieldBorderHost(
        cornerRadius: CGFloat,
        explicitBorderWidthPt: CGFloat? = nil
    ) -> some View {
        modifier(TonalDirectControlBorderHostModifier(
            kind: .inlineTextField(
                explicitWidthPt: explicitBorderWidthPt
                    .map(Double.init)),
            cornerRadius: cornerRadius))
    }
}

// MARK: - skin-contracts.v2 Policy Mirrors (ChamferMode, SkinControlProfile, ThemedSearchTextField)

/// Typed chamfer geometry policy mirroring `docs/skin-contracts.v2.json`
/// and Android `LookTokenModels.ChamferMode`.
enum ChamferMode: String, Equatable, Hashable, CaseIterable {
    case none = "NONE"
    case symmetricFourCorner = "SYMMETRIC_FOUR_CORNER"
    case asymmetricTwoCorner = "ASYMMETRIC_TWO_CORNER"

    var isChamfered: Bool {
        self != .none
    }

    enum SurfaceRole: String, Equatable, Hashable, CaseIterable {
        case card = "CARD"
        case tile = "TILE"
        case feed = "FEED"
        case panel = "PANEL"
        case badge = "BADGE"
    }

    /// Canonical chamfer cut size in points matching `skin-contracts.v2.json#chamferGeometry.cutBoundsDp`.
    func cutSizePt(for role: SurfaceRole) -> Double {
        switch self {
        case .none:
            return 0
        case .asymmetricTwoCorner:
            switch role {
            case .card, .tile, .feed, .panel:
                return 8
            case .badge:
                return 4
            }
        case .symmetricFourCorner:
            switch role {
            case .card, .feed:
                return 6
            case .tile:
                return 5
            case .panel:
                return 8
            case .badge:
                return 4
            }
        }
    }

    /// Resolves chamfer corner-tick stroke floor (`1.0` base, `2.0` high-contrast).
    static func cornerTickStrokeWidthPt(
        baseWidthPt: Double,
        controlBorderWidthPt: Double,
        highContrast: Bool
    ) -> Double {
        let resolvedBorder = ControlBorderWidthPolicy.sanitisedControlBorderWidthPt(
            controlBorderWidthPt,
            highContrast: highContrast
        )
        let safeBase = baseWidthPt.isFinite ? max(baseWidthPt, 0) : resolvedBorder
        return max(safeBase, resolvedBorder)
    }

    /// Resolves `ChamferMode` for any of the 21 canonical layout pack keys or aliases.
    static func forLayoutKey(_ key: String, card: CardStyle? = nil) -> ChamferMode {
        let trimmed = key.trimmingCharacters(in: .whitespaces)
        let canonical = SemanticLookPrimitivesPolicy.canonicalAliases[trimmed] ?? trimmed
        if canonical == "cyberpunk" {
            return .asymmetricTwoCorner
        }
        if canonical == "stargate" {
            return .symmetricFourCorner
        }
        if let card, card == .chamfer {
            return .symmetricFourCorner
        }
        return .none
    }
}

/// Semantic slider track geometry (`skin-contracts.v2.json`, 7 variants).
enum SliderTrackStyle: String, Equatable, Hashable, CaseIterable {
    case rounded = "ROUNDED"
    case sharp = "SHARP"
    case hairline = "HAIRLINE"
    case tactileGroove = "TACTILE_GROOVE"
    case chamfered = "CHAMFERED"
    case segmentedBlocks = "SEGMENTED_BLOCKS"
    case segmentedPills = "SEGMENTED_PILLS"
}

/// Semantic switch indicator style (`skin-contracts.v2.json`, 20 variants).
enum SwitchControlStyle: String, Equatable, Hashable, CaseIterable {
    case terminalBracket = "TERMINAL_BRACKET"
    case metroBlock = "METRO_BLOCK"
    case lcarsPill = "LCARS_PILL"
    case stargateChamfer = "STARGATE_CHAMFER"
    case winampLed = "WINAMP_LED"
    case win95Bevel = "WIN95_BEVEL"
    case aquaGel = "AQUA_GEL"
    case frostedGlass = "FROSTED_GLASS"
    case aeroGloss = "AERO_GLOSS"
    case xmbLine = "XMB_LINE"
    case swissHairline = "SWISS_HAIRLINE"
    case brutalistBlock = "BRUTALIST_BLOCK"
    case skeuomorphGroove = "SKEUOMORPH_GROOVE"
    case cyberpunkHud = "CYBERPUNK_HUD"
    case artDecoDiamond = "ART_DECO_DIAMOND"
    case editorialRule = "EDITORIAL_RULE"
    case orbitalBeacon = "ORBITAL_BEACON"
    case compactCapsule = "COMPACT_CAPSULE"
    case m3ExpressivePill = "M3_EXPRESSIVE_PILL"
    case dockPill = "DOCK_PILL"
}

/// Semantic checkbox indicator style (`skin-contracts.v2.json`, 20 variants).
enum CheckboxControlStyle: String, Equatable, Hashable, CaseIterable {
    case terminalBox = "TERMINAL_BOX"
    case metroSquare = "METRO_SQUARE"
    case lcarsPill = "LCARS_PILL"
    case stargateChamfer = "STARGATE_CHAMFER"
    case win95Inset = "WIN95_INSET"
    case winampLed = "WINAMP_LED"
    case aquaGel = "AQUA_GEL"
    case frostedGlass = "FROSTED_GLASS"
    case aeroGloss = "AERO_GLOSS"
    case artDecoDiamond = "ART_DECO_DIAMOND"
    case xmbGlow = "XMB_GLOW"
    case swissHairline = "SWISS_HAIRLINE"
    case brutalistBlock = "BRUTALIST_BLOCK"
    case skeuomorphWell = "SKEUOMORPH_WELL"
    case cyberpunkHud = "CYBERPUNK_HUD"
    case editorialRule = "EDITORIAL_RULE"
    case orbitalBeacon = "ORBITAL_BEACON"
    case compactRounded = "COMPACT_ROUNDED"
    case m3ExpressiveBox = "M3_EXPRESSIVE_BOX"
    case dockRounded = "DOCK_ROUNDED"
}

/// Semantic radio indicator style (`skin-contracts.v2.json`, 20 variants).
enum RadioControlStyle: String, Equatable, Hashable, CaseIterable {
    case terminalRing = "TERMINAL_RING"
    case metroRing = "METRO_RING"
    case lcarsPill = "LCARS_PILL"
    case stargateChamfer = "STARGATE_CHAMFER"
    case win95Inset = "WIN95_INSET"
    case winampLed = "WINAMP_LED"
    case aquaGel = "AQUA_GEL"
    case frostedGlass = "FROSTED_GLASS"
    case aeroGloss = "AERO_GLOSS"
    case artDecoDiamond = "ART_DECO_DIAMOND"
    case xmbRing = "XMB_RING"
    case swissSquare = "SWISS_SQUARE"
    case brutalistSquare = "BRUTALIST_SQUARE"
    case skeuomorphWell = "SKEUOMORPH_WELL"
    case cyberpunkHud = "CYBERPUNK_HUD"
    case editorialSquare = "EDITORIAL_SQUARE"
    case orbitalBeacon = "ORBITAL_BEACON"
    case compactRing = "COMPACT_RING"
    case m3ExpressiveRing = "M3_EXPRESSIVE_RING"
    case dockRing = "DOCK_RING"
}

/// Semantic slider thumb style (`skin-contracts.v2.json`, 19 variants).
enum SliderThumbStyle: String, Equatable, Hashable, CaseIterable {
    case terminalBlock = "TERMINAL_BLOCK"
    case metroBar = "METRO_BAR"
    case lcarsPill = "LCARS_PILL"
    case stargateChamfer = "STARGATE_CHAMFER"
    case winampFader = "WINAMP_FADER"
    case win95Bevel = "WIN95_BEVEL"
    case aquaOrb = "AQUA_ORB"
    case frostedGlass = "FROSTED_GLASS"
    case xmbOrb = "XMB_ORB"
    case artDecoDiamond = "ART_DECO_DIAMOND"
    case editorialMarker = "EDITORIAL_MARKER"
    case m3ExpressiveBar = "M3_EXPRESSIVE_BAR"
    case swissBar = "SWISS_BAR"
    case brutalistBlock = "BRUTALIST_BLOCK"
    case skeuomorphKnob = "SKEUOMORPH_KNOB"
    case cyberpunkHud = "CYBERPUNK_HUD"
    case orbitalBeacon = "ORBITAL_BEACON"
    case compactDot = "COMPACT_DOT"
    case dockOrb = "DOCK_ORB"
}

/// Semantic progress indicator style (`skin-contracts.v2.json`, 10 variants).
enum SkinProgressStyle: String, Equatable, Hashable, CaseIterable {
    case retroBevel = "RETRO_BEVEL"
    case macAquaGel = "MAC_AQUA_GEL"
    case skeuomorphGroove = "SKEUOMORPH_GROOVE"
    case segmentedBlocks = "SEGMENTED_BLOCKS"
    case segmentedPills = "SEGMENTED_PILLS"
    case chamferedHud = "CHAMFERED_HUD"
    case hairlineRule = "HAIRLINE_RULE"
    case sharpBlock = "SHARP_BLOCK"
    case glassSpecular = "GLASS_SPECULAR"
    case softRounded = "SOFT_ROUNDED"
}

/// Exhaustive 6-axis interactive control profile mirroring `docs/skin-contracts.v2.json`
/// and Android `LookControlAndSegmentResolver.resolveControlProfile`.
struct SkinControlProfile: Equatable, Hashable {
    let switchStyle: SwitchControlStyle
    let checkboxStyle: CheckboxControlStyle
    let radioStyle: RadioControlStyle
    let sliderThumbStyle: SliderThumbStyle
    let sliderTrackStyle: SliderTrackStyle
    let progressStyle: SkinProgressStyle

    static let dockDefault = SkinControlProfile(
        switchStyle: .dockPill,
        checkboxStyle: .dockRounded,
        radioStyle: .dockRing,
        sliderThumbStyle: .dockOrb,
        sliderTrackStyle: .rounded,
        progressStyle: .softRounded
    )

    static let swissGrid = SkinControlProfile(
        switchStyle: .swissHairline,
        checkboxStyle: .swissHairline,
        radioStyle: .swissSquare,
        sliderThumbStyle: .swissBar,
        sliderTrackStyle: .hairline,
        progressStyle: .hairlineRule
    )

    static let brutalist = SkinControlProfile(
        switchStyle: .brutalistBlock,
        checkboxStyle: .brutalistBlock,
        radioStyle: .brutalistSquare,
        sliderThumbStyle: .brutalistBlock,
        sliderTrackStyle: .sharp,
        progressStyle: .sharpBlock
    )

    static let skeuomorph = SkinControlProfile(
        switchStyle: .skeuomorphGroove,
        checkboxStyle: .skeuomorphWell,
        radioStyle: .skeuomorphWell,
        sliderThumbStyle: .skeuomorphKnob,
        sliderTrackStyle: .tactileGroove,
        progressStyle: .skeuomorphGroove
    )

    static let cyberpunk = SkinControlProfile(
        switchStyle: .cyberpunkHud,
        checkboxStyle: .cyberpunkHud,
        radioStyle: .cyberpunkHud,
        sliderThumbStyle: .cyberpunkHud,
        sliderTrackStyle: .chamfered,
        progressStyle: .chamferedHud
    )

    /// Exhaustive resolver for every shipped Apple `NavChrome` case, including the
    /// `LIQUID_GLASS` high-contrast frosted downgrade to opaque dock controls.
    static func resolve(
        for navChrome: NavChrome,
        highContrast: Bool = false
    ) -> SkinControlProfile {
        switch navChrome {
        case .pipBoy, .bottomTerminal:
            return SkinControlProfile(
                switchStyle: .terminalBracket,
                checkboxStyle: .terminalBox,
                radioStyle: .terminalRing,
                sliderThumbStyle: .terminalBlock,
                sliderTrackStyle: .segmentedBlocks,
                progressStyle: .segmentedBlocks
            )
        case .topPivot:
            return SkinControlProfile(
                switchStyle: .metroBlock,
                checkboxStyle: .metroSquare,
                radioStyle: .metroRing,
                sliderThumbStyle: .metroBar,
                sliderTrackStyle: .sharp,
                progressStyle: .sharpBlock
            )
        case .lcarsSplitFrame:
            return SkinControlProfile(
                switchStyle: .lcarsPill,
                checkboxStyle: .lcarsPill,
                radioStyle: .lcarsPill,
                sliderThumbStyle: .lcarsPill,
                sliderTrackStyle: .segmentedPills,
                progressStyle: .segmentedPills
            )
        case .stargateCommand:
            return SkinControlProfile(
                switchStyle: .stargateChamfer,
                checkboxStyle: .stargateChamfer,
                radioStyle: .stargateChamfer,
                sliderThumbStyle: .stargateChamfer,
                sliderTrackStyle: .chamfered,
                progressStyle: .chamferedHud
            )
        case .winampClassic:
            return SkinControlProfile(
                switchStyle: .winampLed,
                checkboxStyle: .winampLed,
                radioStyle: .winampLed,
                sliderThumbStyle: .winampFader,
                sliderTrackStyle: .sharp,
                progressStyle: .retroBevel
            )
        case .win95Classic:
            return SkinControlProfile(
                switchStyle: .win95Bevel,
                checkboxStyle: .win95Inset,
                radioStyle: .win95Inset,
                sliderThumbStyle: .win95Bevel,
                sliderTrackStyle: .sharp,
                progressStyle: .retroBevel
            )
        case .frutigerAero:
            return SkinControlProfile(
                switchStyle: .aeroGloss,
                checkboxStyle: .aeroGloss,
                radioStyle: .aeroGloss,
                sliderThumbStyle: .aquaOrb,
                sliderTrackStyle: .rounded,
                progressStyle: .glassSpecular
            )
        case .macAqua:
            return SkinControlProfile(
                switchStyle: .aquaGel,
                checkboxStyle: .aquaGel,
                radioStyle: .aquaGel,
                sliderThumbStyle: .aquaOrb,
                sliderTrackStyle: .rounded,
                progressStyle: .macAquaGel
            )
        case .liquidGlass:
            if highContrast {
                return .dockDefault
            }
            return SkinControlProfile(
                switchStyle: .frostedGlass,
                checkboxStyle: .frostedGlass,
                radioStyle: .frostedGlass,
                sliderThumbStyle: .frostedGlass,
                sliderTrackStyle: .rounded,
                progressStyle: .glassSpecular
            )
        case .pspXmb:
            return SkinControlProfile(
                switchStyle: .xmbLine,
                checkboxStyle: .xmbGlow,
                radioStyle: .xmbRing,
                sliderThumbStyle: .xmbOrb,
                sliderTrackStyle: .rounded,
                progressStyle: .glassSpecular
            )
        case .leftRail:
            return SkinControlProfile(
                switchStyle: .artDecoDiamond,
                checkboxStyle: .artDecoDiamond,
                radioStyle: .artDecoDiamond,
                sliderThumbStyle: .artDecoDiamond,
                sliderTrackStyle: .hairline,
                progressStyle: .hairlineRule
            )
        case .bottomEditorial:
            return SkinControlProfile(
                switchStyle: .editorialRule,
                checkboxStyle: .editorialRule,
                radioStyle: .editorialSquare,
                sliderThumbStyle: .editorialMarker,
                sliderTrackStyle: .hairline,
                progressStyle: .hairlineRule
            )
        case .orbitalHud:
            return SkinControlProfile(
                switchStyle: .orbitalBeacon,
                checkboxStyle: .orbitalBeacon,
                radioStyle: .orbitalBeacon,
                sliderThumbStyle: .orbitalBeacon,
                sliderTrackStyle: .rounded,
                progressStyle: .glassSpecular
            )
        case .compactDock:
            return SkinControlProfile(
                switchStyle: .compactCapsule,
                checkboxStyle: .compactRounded,
                radioStyle: .compactRing,
                sliderThumbStyle: .compactDot,
                sliderTrackStyle: .rounded,
                progressStyle: .softRounded
            )
        case .m3Expressive:
            return SkinControlProfile(
                switchStyle: .m3ExpressivePill,
                checkboxStyle: .m3ExpressiveBox,
                radioStyle: .m3ExpressiveRing,
                sliderThumbStyle: .m3ExpressiveBar,
                sliderTrackStyle: .rounded,
                progressStyle: .softRounded
            )
        case .bottomDock:
            return .dockDefault
        }
    }

    /// Resolves `SkinControlProfile` for all 21 canonical layout pack keys (and aliases),
    /// including the 4 canonical packs not yet shipped as iOS `NavChrome` cases
    /// (`swiss`, `brutalist`, `skeuomorph`, `cyberpunk`).
    static func resolve(
        forLayoutKey key: String,
        highContrast: Bool = false
    ) -> SkinControlProfile {
        let trimmed = key.trimmingCharacters(in: .whitespaces)
        let canonical = SemanticLookPrimitivesPolicy.canonicalAliases[trimmed] ?? trimmed
        switch canonical {
        case "swiss":
            return .swissGrid
        case "brutalist":
            return .brutalist
        case "skeuomorph":
            return .skeuomorph
        case "cyberpunk":
            return .cyberpunk
        default:
            return resolve(
                for: LayoutPacks.byKey(canonical).navChrome,
                highContrast: highContrast
            )
        }
    }
}

/// Pure-Swift behavioral contract for `ThemedSearchTextField`
/// (`skin-contracts.v2.json#searchInputPreset`).
enum SearchInputPresetPolicy {
    static let singleLineDefault = true
    static let submitAction = "search"
    static let resolveUnspecifiedActionTo = "search"
    static let defaultDismissesKeyboard = true
    static let defaultClearsFocus = true
    static let defaultPreservesQuery = true
    static let supportsCustomOnSearch = true

    enum SubmitOutcome: Equatable {
        case invokeCustomOnSearch
        case dismissKeyboardAndClearFocus
    }

    static func resolveSubmitOutcome(hasCustomOnSearch: Bool) -> SubmitOutcome {
        hasCustomOnSearch ? .invokeCustomOnSearch : .dismissKeyboardAndClearFocus
    }
}

/// SwiftUI search input preset mirroring Android `ThemedSearchTextField`
/// (`skin-contracts.v2.json#searchInputPreset`): single-line by default,
/// `.search` submit label, clears focus / dismisses the keyboard when
/// `onSearch` is `nil`, or invokes the caller's custom `onSearch` hook.
struct ThemedSearchTextField: View {
    let prompt: String
    @Binding var text: String
    let singleLine: Bool
    let onSearch: (() -> Void)?

    @FocusState private var isFocused: Bool

    init(
        _ prompt: String,
        text: Binding<String>,
        singleLine: Bool = SearchInputPresetPolicy.singleLineDefault,
        onSearch: (() -> Void)? = nil
    ) {
        self.prompt = prompt
        _text = text
        self.singleLine = singleLine
        self.onSearch = onSearch
    }

    var body: some View {
        TextField(prompt, text: $text)
            .lineLimit(singleLine ? 1 : nil)
            .submitLabel(.search)
            .focused($isFocused)
            .onSubmit {
                switch SearchInputPresetPolicy.resolveSubmitOutcome(
                    hasCustomOnSearch: onSearch != nil
                ) {
                case .invokeCustomOnSearch:
                    onSearch?()
                case .dismissKeyboardAndClearFocus:
                    isFocused = false
                }
            }
    }
}
