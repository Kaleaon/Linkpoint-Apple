// Linkpoint for iOS — contrast-verified two-colour focus ring.
//
// Mirror cycle 510: Android PR #368 "feat(a11y): add
// contrast-verified focus ring tokens and shared focus modifiers",
// merge 5486102b2ab66db7e2cfcf6103d881f7788db06b, feature head
// 13bc4bb0ebc32449e103e09c225f732cb58b524c, base
// 3b4a2710b35d61ae411377778a2ab1db1a2e4e68 (17 files +341/-75).
// The Android slice: ResolvedLook.focusRingColor /
// focusRingHaloColor resolved in LookResolver.resolveFocusRingPair,
// Modifier.linkpointFocusRing / linkpointFocusable /
// linkpointFocusableHeader in AccessibleControls, SkinSlider thumb
// rings, three canvas call sites, four header call sites, and
// contrast + bare-focusable guardrail tests. (The PR also carries
// two unrelated core test files, AppearanceBakingPipelineTest and
// TextureCompressionTest — branch drift, not mirrored here.)
//
// Prior iOS credit (not re-mirrored): ColorContrast and
// LinkpointRGB in Theme.swift already transliterate Android's
// contrast math; AccessibleControls.linkpointHeading already pairs
// the .isHeader trait with a heading level; ThemedToolChromeGeometry
// .panelHeaderColors already resolves the header background per
// NavChrome; LiveRegionsPanelFocusPolicy (cycle 497) already owns
// the panel focus transfer/restore decision. No focus-ring surface
// existed in this repo before this cycle.
//
// iOS translation (touch, single-window phone/tablet, safe areas,
// strict lifecycle; never a macOS or Android copy):
// - There is no ResolvedLook on iOS. The three Android surfaces map
//   to the iOS scheme slots that play the same roles: cardSurface
//   -> scheme.surface, panelSurface -> scheme.surfaceContainerHigh,
//   headerBackground -> panelHeaderColors(...).background for the
//   active NavChrome, preferred -> scheme.primary (Android prefers
//   colorScheme.primary). Tokens resolve on demand from the
//   environment theme instead of being stored on a look object.
// - There is no InteractionSource / collectIsFocusedAsState. The
//   caller owns focus (@FocusState for keyboard / Switch Control /
//   Full Keyboard Access, @AccessibilityFocusState where a panel
//   header takes VoiceOver focus) and passes `isFocused` in. This
//   modifier only draws; it never takes focus, moves VoiceOver
//   focus, or resizes its host, so safe-area and single-window
//   layout are untouched. VoiceOver's own focus rectangle remains
//   the system's — this ring is the visible indicator for the
//   focus states iOS does not draw for custom surfaces.
// - Android draws with drawWithContent + a centred Stroke, which
//   spills half the halo outside the bounds and can clip inside
//   fixed-height rows. Here both strokes are strokeBorder (inset
//   by construction): the halo is ring+2*halo wide centred
//   halo+ring/2 inside the edge, the ring is inset by halo so the
//   two centres coincide, leaving exactly `halo` points of halo
//   visible on each side of the ring and nothing outside the
//   bounds. Overlay only — zero layout shift, as on Android.
// - Widths are points, defaulting to Android's 2 dp ring / 1 dp
//   halo (WCAG 2.2 SC 2.4.13's 2 px perimeter floor).
//
// Defects in the Android shape NOT copied:
// - The two-colour guarantee is only palette-deep on Android.
//   resolveFocusRingPair can return a pair where BOTH colours are
//   under 3:1 against a surface: preferred mid-grey (0.46), white
//   card, 0.70-grey panel, black header gives ring 0.46-grey /
//   white halo, and max(contrast vs panel) is 2.18:1 — the
//   palette x pack test never sees that surface triple. Here the
//   Android result is verified against all three invariants and,
//   when it fails, replaced by the black/white pair ordered so the
//   ring contrasts the card most; that pair holds max >= 4.58:1
//   against ANY surface and 21:1 ring-vs-halo, so the guarantee
//   is unconditional. The fallback never fires when Android's
//   pair already satisfies the invariants (hue is preserved).
// - Ring/halo widths were unsanitised: a zero, negative, or NaN
//   width silently produced an invisible or invalid indicator.
//   Here non-finite widths fall back to the defaults and finite
//   widths are floored at the Android defaults (the indicator can
//   be strengthened, never weakened below the WCAG floor) and
//   capped so a caller cannot paint over the control.
//
// Live wiring is NOT claimed: applying the ring to iOS slider
// thumbs, canvases (radar/minimap/texture preview), and panel
// headers, plus a bare-focusable guardrail over the iOS tree, is
// follow-up once call sites own @FocusState. UNVERIFIED-ON-APPLE:
// no Xcode on this VM; Appetize proof owed.

import SwiftUI

/// The resolved two-colour focus indicator (Android
/// `focusRingColor` + `focusRingHaloColor`).
struct FocusRingTokens: Equatable {
    var ring: LinkpointRGB
    var halo: LinkpointRGB
}

enum FocusRingPolicy {
    /// WCAG 2.2 SC 1.4.11 non-text contrast floor for the
    /// indicator against its surface (Android WCAG_AA_CHROME).
    static let minSurfaceRatio = 3.0
    /// Android anchors the ring on the card at AA text contrast
    /// when no single colour satisfies all three surfaces.
    static let cardAnchorRatio = 4.5
    /// Android resolves the halo toward this ratio against the
    /// ring (best-effort; mid-luminance rings cap near 4.58:1).
    static let haloTargetRatio = 9.0
    /// Android's 2 dp primary ring / 1 dp halo, in points.
    static let defaultRingWidth = 2.0
    static let defaultHaloWidth = 1.0
    static let maxRingWidth = 8.0
    static let maxHaloWidth = 4.0
    /// Default rounded-rectangle corner radius used by Linkpoint chrome.
    static let defaultCornerRadius: CGFloat = 8

    /// Android `LookResolver.resolveFocusRingPair`, verbatim in
    /// decision order, plus the unconditional-guarantee fallback
    /// described in the header. Invariants of the result:
    /// ring vs card >= 3:1, halo vs ring >= 3:1, and for every
    /// surface max(ring, halo) >= 3:1.
    static func resolve(
        preferred: LinkpointRGB,
        cardSurface: LinkpointRGB,
        panelSurface: LinkpointRGB,
        headerBackground: LinkpointRGB
    ) -> FocusRingTokens {
        let surfaces = [cardSurface, panelSurface, headerBackground]
        let allSatisfied = ColorContrast.ensureMinContrastAgainstAll(
            preferred, backgrounds: surfaces, minRatio: minSurfaceRatio
        )
        let ring: LinkpointRGB
        if surfaces.allSatisfy({
            ColorContrast.contrastRatio(allSatisfied, $0) >= minSurfaceRatio
        }) {
            ring = allSatisfied
        } else {
            // Surfaces span dark + accent/light extremes (LCARS /
            // Win95 sweep headers): anchor on the card at 4.5:1
            // and let the halo carry the other surfaces (C40).
            ring = ColorContrast.ensureMinContrast(
                fg: preferred, bg: cardSurface, minRatio: cardAnchorRatio
            )
        }
        let halo = ColorContrast.ensureMinContrast(
            fg: cardSurface, bg: ring, minRatio: haloTargetRatio
        )
        let tokens = FocusRingTokens(ring: ring, halo: halo)
        if meetsGuarantee(tokens, cardSurface: cardSurface, surfaces: surfaces) {
            return tokens
        }
        // Android's pair can leave a surface under 3:1 against
        // both colours (see header). Black/white ordered by card
        // contrast cannot: ring vs card >= 4.58:1, halo vs ring
        // 21:1, max vs any surface >= 4.58:1.
        let blackOnCard = ColorContrast.contrastRatio(.black, cardSurface)
        let whiteOnCard = ColorContrast.contrastRatio(.white, cardSurface)
        return blackOnCard >= whiteOnCard
            ? FocusRingTokens(ring: .black, halo: .white)
            : FocusRingTokens(ring: .white, halo: .black)
    }

    /// The three invariants, checked exactly as the Android
    /// contract test states them.
    static func meetsGuarantee(
        _ tokens: FocusRingTokens,
        cardSurface: LinkpointRGB,
        surfaces: [LinkpointRGB]
    ) -> Bool {
        guard ColorContrast.contrastRatio(tokens.ring, cardSurface) >= minSurfaceRatio,
              ColorContrast.contrastRatio(tokens.halo, tokens.ring) >= minSurfaceRatio
        else { return false }
        return surfaces.allSatisfy { surface in
            max(ColorContrast.contrastRatio(tokens.ring, surface),
                ColorContrast.contrastRatio(tokens.halo, surface)) >= minSurfaceRatio
        }
    }

    /// Resolve against the active iOS theme (surface mapping in
    /// the header). Pure: same theme in, same tokens out.
    static func resolve(theme: LinkpointTheme) -> FocusRingTokens {
        let header = ThemedToolChromeGeometry.panelHeaderColors(
            navChrome: theme.layout.navChrome,
            accent: theme.scheme.primary,
            accentSlot: .primary,
            scheme: theme.scheme,
            extra: theme.extra
        )
        return resolve(
            preferred: theme.scheme.primary,
            cardSurface: theme.scheme.surface,
            panelSurface: theme.scheme.surfaceContainerHigh,
            headerBackground: header.background
        )
    }

    /// Sanitised stroke widths: non-finite -> default, finite
    /// floored at the Android defaults and capped (see header).
    static func sanitizedWidths(
        ringWidth: Double,
        haloWidth: Double
    ) -> (ring: Double, halo: Double) {
        let ring = ringWidth.isFinite
            ? min(max(ringWidth, defaultRingWidth), maxRingWidth)
            : defaultRingWidth
        let halo = haloWidth.isFinite
            ? min(max(haloWidth, defaultHaloWidth), maxHaloWidth)
            : defaultHaloWidth
        return (ring, halo)
    }

    /// Total inset halo stroke width (`ring + 2 * halo`) after
    /// sanitisation so `halo` points remain visible on each side
    /// of the primary ring (WCAG 2.2 SC 2.4.13 / Technique C40).
    static func totalStrokeWidth(
        ringWidth: Double = defaultRingWidth,
        haloWidth: Double = defaultHaloWidth
    ) -> Double {
        let widths = sanitizedWidths(ringWidth: ringWidth, haloWidth: haloWidth)
        return widths.ring + 2 * widths.halo
    }

    /// Combines hardware-keyboard (`@FocusState`) and VoiceOver /
    /// Switch Control (`@AccessibilityFocusState`) focus into a
    /// single indicator visibility decision for panel headers.
    static func resolvedHeaderFocus(
        keyboardFocused: Bool,
        accessibilityFocused: Bool
    ) -> Bool {
        keyboardFocused || accessibilityFocused
    }

    /// WCAG Failure F78 guardrail: system focus effects may only be
    /// suppressed when `linkpointFocusRing` renders in the same control.
    static func shouldSuppressSystemFocusEffect(rendersCustomFocusRing: Bool) -> Bool {
        rendersCustomFocusRing
    }

    /// Android `FOCUSABLE_HEADER_FOCUS_SHAPE`: the compact
    /// 4 pt rounded shape a header caller may explicitly
    /// opt into instead of inheriting the layout shape
    /// (Android `d98fc7a6`).
    static let compactHeaderCornerRadius: CGFloat = 4

    /// Header focus-ring corner radius (mirror cycle
    /// 1098, Android `d98fc7a6`): with no explicit
    /// override the ring delegates to the layout pack's
    /// tile shape -- `cornerSmall` here, so sharp packs
    /// (Metro / Press / Winamp / Win95, cornerSmall 0)
    /// get a rectangular ring and LCARS inherits its
    /// 12 pt tile radius -- instead of the previous
    /// fixed 8 pt for every pack. An explicit finite
    /// override (e.g. `compactHeaderCornerRadius`) wins;
    /// a non-finite override is ignored and delegation
    /// resumes. Negative radii clamp to 0; a non-finite
    /// layout value falls back to `defaultCornerRadius`.
    /// The ring is an inset overlay, so a large inherited
    /// radius never clips the title glyphs themselves.
    static func headerFocusCornerRadius(
        layoutCornerSmall: CGFloat,
        explicitOverride: CGFloat? = nil
    ) -> CGFloat {
        if let explicitOverride, explicitOverride.isFinite {
            return max(explicitOverride, 0)
        }
        guard layoutCornerSmall.isFinite else {
            return defaultCornerRadius
        }
        return max(layoutCornerSmall, 0)
    }

    /// Android `FOCUSABLE_HEADER_HORIZONTAL_PADDING` /
    /// `FOCUSABLE_HEADER_VERTICAL_PADDING`: the content
    /// padding inside a focusable header's ring.
    static let focusableHeaderHorizontalPadding: CGFloat = 6
    static let focusableHeaderVerticalPadding: CGFloat = 4

    /// Total heading inset budget per side (mirror cycle
    /// 1101, Android `2f76d674`): a sheet column already
    /// applying screen padding must not stack the full
    /// header padding on top -- at narrow widths that
    /// crushed the heading text below the sheet inner
    /// width. The header only gets what remains of the
    /// 16 pt budget, capped at the default header
    /// padding and floored at 0. A non-finite screen
    /// padding means the budget is unknown, so the full
    /// default header padding applies. iOS parameters:
    /// whole points, leading/trailing symmetric, safe
    /// area stays the host sheet's own inset and is not
    /// counted in this budget.
    static let headingInsetBudgetPt: CGFloat = 16

    static func headingHorizontalPadding(
        screenPaddingPt: CGFloat
    ) -> CGFloat {
        guard screenPaddingPt.isFinite else {
            return focusableHeaderHorizontalPadding
        }
        return min(
            max(headingInsetBudgetPt - screenPaddingPt, 0),
            focusableHeaderHorizontalPadding
        )
    }

    /// Sanitises an explicit header content padding:
    /// non-finite falls back to the supplied default,
    /// negative clamps to 0.
    static func sanitizedHeaderPadding(
        _ padding: CGFloat,
        default fallback: CGFloat
    ) -> CGFloat {
        guard padding.isFinite else { return fallback }
        return max(padding, 0)
    }

    /// Android `FocusRingStyle` as the header padding
    /// resolver needs it (s2022). iOS has no resolved-look
    /// focus-ring style producer yet; the host passes the
    /// style it resolved, unknown looks pass `.solid`.
    enum HeaderFocusRingStyle: Equatable {
        case solid
        case dotted
    }

    /// Android `focusableHeaderContentPadding` (89af5df2,
    /// "Reserve the full inward dotted focus halo on
    /// header text"): the halo reaches its full stroke
    /// width (ring + 2 * halo, 4 pt at the defaults) plus,
    /// for a dotted ring, the style's extra inset inward
    /// from the edge. Reserve that clearance on all four
    /// sides without changing the normal solid-ring
    /// padding (6 horizontal / 4 vertical) or smaller
    /// explicit caller overrides, which stay the caller's
    /// choice via `sanitizedHeaderPadding`. Retro OS is
    /// dotted with a 2 pt extra inset, so its vertical
    /// padding rises 4 -> 6 while horizontal stays 6;
    /// a solid ring ignores the extra inset entirely.
    /// A non-finite or negative extra inset sanitises to
    /// 0 (Android `coerceAtLeast(0.dp)`), and ring/halo
    /// widths go through `totalStrokeWidth` sanitisation.
    /// Leading/trailing symmetric, so RTL needs no arm.
    /// UNVERIFIED-ON-APPLE.
    static func focusableHeaderContentPadding(
        style: HeaderFocusRingStyle,
        extraInsetPt: CGFloat,
        ringWidth: Double = defaultRingWidth,
        haloWidth: Double = defaultHaloWidth
    ) -> (horizontal: CGFloat, vertical: CGFloat) {
        let extra: CGFloat = style == .dotted
            && extraInsetPt.isFinite && extraInsetPt > 0
            ? extraInsetPt : 0
        let clearance = CGFloat(totalStrokeWidth(
            ringWidth: ringWidth, haloWidth: haloWidth
        )) + extra
        return (
            horizontal: max(
                focusableHeaderHorizontalPadding, clearance),
            vertical: max(
                focusableHeaderVerticalPadding, clearance)
        )
    }
}

/// Draws the two-colour ring as an inset overlay when the caller
/// reports focus. Android `Modifier.linkpointFocusRing`.
struct LinkpointFocusRingModifier<ShapeType: InsettableShape>: ViewModifier {
    @Environment(\.linkpointTheme) private var theme

    var isFocused: Bool
    var shape: ShapeType
    var ringWidth: Double = FocusRingPolicy.defaultRingWidth
    var haloWidth: Double = FocusRingPolicy.defaultHaloWidth

    func body(content: Content) -> some View {
        let widths = FocusRingPolicy.sanitizedWidths(
            ringWidth: ringWidth, haloWidth: haloWidth
        )
        let tokens = FocusRingPolicy.resolve(theme: theme)
        return content.overlay {
            if isFocused {
                ZStack {
                    shape.strokeBorder(
                        tokens.halo.color,
                        lineWidth: CGFloat(widths.ring + 2 * widths.halo)
                    )
                    shape.inset(by: CGFloat(widths.halo)).strokeBorder(
                        tokens.ring.color,
                        lineWidth: CGFloat(widths.ring)
                    )
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
    }
}

extension View {
    /// Visible two-colour focus indicator for a custom surface
    /// whose focus the caller tracks (Android
    /// `linkpointFocusRing` / `linkpointFocusable`; iOS focus
    /// ownership stays with the caller's @FocusState).
    func linkpointFocusRing<ShapeType: InsettableShape>(
        isFocused: Bool,
        shape: ShapeType,
        ringWidth: Double = FocusRingPolicy.defaultRingWidth,
        haloWidth: Double = FocusRingPolicy.defaultHaloWidth
    ) -> some View {
        modifier(LinkpointFocusRingModifier(
            isFocused: isFocused, shape: shape,
            ringWidth: ringWidth, haloWidth: haloWidth
        ))
    }

    /// Rounded-rectangle convenience (8 pt, the panel corner the
    /// iOS chrome already uses).
    func linkpointFocusRing(
        isFocused: Bool,
        ringWidth: Double = FocusRingPolicy.defaultRingWidth,
        haloWidth: Double = FocusRingPolicy.defaultHaloWidth
    ) -> some View {
        linkpointFocusRing(
            isFocused: isFocused,
            shape: RoundedRectangle(cornerRadius: 8), // linkpoint-theme-opt-out: default focus ring shape
            ringWidth: ringWidth, haloWidth: haloWidth
        )
    }

    /// Focus-managed panel/overlay heading: the ring plus the
    /// existing heading semantics (Android
    /// `linkpointFocusableHeader`; the FocusRequester half is the
    /// caller's @AccessibilityFocusState on iOS).
    func linkpointFocusableHeader<ShapeType: InsettableShape>(
        isFocused: Bool,
        shape: ShapeType,
        level: AccessibilityHeadingLevel = .h2,
        ringWidth: Double = FocusRingPolicy.defaultRingWidth,
        haloWidth: Double = FocusRingPolicy.defaultHaloWidth,
        horizontalContentPadding: CGFloat =
            FocusRingPolicy.focusableHeaderHorizontalPadding,
        verticalContentPadding: CGFloat =
            FocusRingPolicy.focusableHeaderVerticalPadding
    ) -> some View {
        padding(
            .horizontal,
            FocusRingPolicy.sanitizedHeaderPadding(
                horizontalContentPadding,
                default: FocusRingPolicy
                    .focusableHeaderHorizontalPadding
            )
        )
        .padding(
            .vertical,
            FocusRingPolicy.sanitizedHeaderPadding(
                verticalContentPadding,
                default: FocusRingPolicy
                    .focusableHeaderVerticalPadding
            )
        )
        .linkpointFocusRing(
            isFocused: isFocused, shape: shape,
            ringWidth: ringWidth, haloWidth: haloWidth
        )
        .linkpointHeading(level)
    }

    /// Rounded-rectangle convenience for `linkpointFocusableHeader`.
    func linkpointFocusableHeader(
        isFocused: Bool,
        level: AccessibilityHeadingLevel = .h2,
        ringWidth: Double = FocusRingPolicy.defaultRingWidth,
        haloWidth: Double = FocusRingPolicy.defaultHaloWidth,
        horizontalContentPadding: CGFloat =
            FocusRingPolicy.focusableHeaderHorizontalPadding,
        verticalContentPadding: CGFloat =
            FocusRingPolicy.focusableHeaderVerticalPadding
    ) -> some View {
        linkpointFocusableHeader(
            isFocused: isFocused,
            shape: RoundedRectangle(cornerRadius: FocusRingPolicy.defaultCornerRadius),
            level: level, ringWidth: ringWidth, haloWidth: haloWidth,
            horizontalContentPadding: horizontalContentPadding,
            verticalContentPadding: verticalContentPadding
        )
    }

    /// Makes a custom non-native surface (such as radar, minimap,
    /// or texture preview) keyboard-focusable with an internal
    /// `@FocusState`, suppresses duplicate system outlines, and
    /// draws the contrast-verified two-colour focus ring
    /// (WCAG 2.2 SC 2.4.7, SC 1.4.11, SC 2.4.13; Techniques C40, G195).
    func linkpointFocusableSurface<ShapeType: InsettableShape>(
        shape: ShapeType,
        ringWidth: Double = FocusRingPolicy.defaultRingWidth,
        haloWidth: Double = FocusRingPolicy.defaultHaloWidth
    ) -> some View {
        modifier(LinkpointFocusableSurfaceModifier(
            shape: shape,
            ringWidth: ringWidth,
            haloWidth: haloWidth
        ))
    }

    /// Rounded-rectangle convenience for `linkpointFocusableSurface`.
    func linkpointFocusableSurface(
        cornerRadius: CGFloat = FocusRingPolicy.defaultCornerRadius,
        ringWidth: Double = FocusRingPolicy.defaultRingWidth,
        haloWidth: Double = FocusRingPolicy.defaultHaloWidth
    ) -> some View {
        linkpointFocusableSurface(
            shape: RoundedRectangle(cornerRadius: cornerRadius),
            ringWidth: ringWidth,
            haloWidth: haloWidth
        )
    }
}

/// Reusable `ButtonStyle` replacement for `.buttonStyle(.plain)` on
/// custom-styled buttons, chips, and shell tabs. Encapsulates
/// `@FocusState` inside a child view, disables the duplicate system
/// focus effect (Failure F78-safe because `linkpointFocusRing` always
/// renders here), and draws the inset two-colour indicator using
/// Techniques C40 and G195.
struct LinkpointFocusableButtonStyle<ShapeType: InsettableShape>: ButtonStyle {
    var shape: ShapeType
    var ringWidth: Double = FocusRingPolicy.defaultRingWidth
    var haloWidth: Double = FocusRingPolicy.defaultHaloWidth

    func makeBody(configuration: Configuration) -> some View {
        LinkpointFocusableButtonBody(
            configuration: configuration,
            shape: shape,
            ringWidth: ringWidth,
            haloWidth: haloWidth
        )
    }
}

extension LinkpointFocusableButtonStyle where ShapeType == RoundedRectangle {
    init(
        cornerRadius: CGFloat = FocusRingPolicy.defaultCornerRadius,
        ringWidth: Double = FocusRingPolicy.defaultRingWidth,
        haloWidth: Double = FocusRingPolicy.defaultHaloWidth
    ) {
        shape = RoundedRectangle(cornerRadius: cornerRadius)
        self.ringWidth = ringWidth
        self.haloWidth = haloWidth
    }
}

extension ButtonStyle where Self == LinkpointFocusableButtonStyle<RoundedRectangle> {
    /// Default rounded-rectangle (`8 pt`) focusable button style replacement for `.plain`.
    static var linkpointFocusable: Self {
        LinkpointFocusableButtonStyle()
    }

    /// Rounded-rectangle focusable button style with a custom corner radius and optional ring/halo widths.
    static func linkpointFocusable(
        cornerRadius: CGFloat = FocusRingPolicy.defaultCornerRadius,
        ringWidth: Double = FocusRingPolicy.defaultRingWidth,
        haloWidth: Double = FocusRingPolicy.defaultHaloWidth
    ) -> Self {
        LinkpointFocusableButtonStyle(
            cornerRadius: cornerRadius,
            ringWidth: ringWidth,
            haloWidth: haloWidth
        )
    }
}

extension ButtonStyle where Self == LinkpointFocusableButtonStyle<Capsule> {
    /// Capsule focusable button style for pills and filter chips.
    static var linkpointFocusableCapsule: Self {
        LinkpointFocusableButtonStyle(shape: Capsule())
    }

    /// Capsule focusable button style with custom ring/halo widths.
    static func linkpointFocusableCapsule(
        ringWidth: Double = FocusRingPolicy.defaultRingWidth,
        haloWidth: Double = FocusRingPolicy.defaultHaloWidth
    ) -> Self {
        LinkpointFocusableButtonStyle(
            shape: Capsule(),
            ringWidth: ringWidth,
            haloWidth: haloWidth
        )
    }
}

extension ButtonStyle where Self == LinkpointFocusableButtonStyle<Circle> {
    /// Circle focusable button style for circular icon buttons and swatches.
    static var linkpointFocusableCircle: Self {
        LinkpointFocusableButtonStyle(shape: Circle())
    }

    /// Circle focusable button style with custom ring/halo widths.
    static func linkpointFocusableCircle(
        ringWidth: Double = FocusRingPolicy.defaultRingWidth,
        haloWidth: Double = FocusRingPolicy.defaultHaloWidth
    ) -> Self {
        LinkpointFocusableButtonStyle(
            shape: Circle(),
            ringWidth: ringWidth,
            haloWidth: haloWidth
        )
    }
}

extension ButtonStyle where Self == LinkpointFocusableButtonStyle<Rectangle> {
    /// Rectangle focusable button style for full-bleed rows and square segments.
    static var linkpointFocusableRectangle: Self {
        LinkpointFocusableButtonStyle(shape: Rectangle())
    }

    /// Rectangle focusable button style with custom ring/halo widths.
    static func linkpointFocusableRectangle(
        ringWidth: Double = FocusRingPolicy.defaultRingWidth,
        haloWidth: Double = FocusRingPolicy.defaultHaloWidth
    ) -> Self {
        LinkpointFocusableButtonStyle(
            shape: Rectangle(),
            ringWidth: ringWidth,
            haloWidth: haloWidth
        )
    }
}

private struct LinkpointFocusableButtonBody<ShapeType: InsettableShape>: View {
    let configuration: ButtonStyle.Configuration
    let shape: ShapeType
    let ringWidth: Double
    let haloWidth: Double
    @FocusState private var isFocused: Bool

    var body: some View {
        configuration.label
            .focusEffectDisabled(
                FocusRingPolicy.shouldSuppressSystemFocusEffect(rendersCustomFocusRing: true)
            )
            .focused($isFocused)
            .linkpointFocusRing(
                isFocused: isFocused,
                shape: shape,
                ringWidth: ringWidth,
                haloWidth: haloWidth
            )
    }
}

/// ViewModifier backing `View.linkpointFocusableSurface(shape:)`:
/// makes a custom non-native surface focusable, owns its
/// `@FocusState`, suppresses duplicate system outlines, and draws
/// the inset two-colour focus ring with zero layout shift.
struct LinkpointFocusableSurfaceModifier<ShapeType: InsettableShape>: ViewModifier {
    var shape: ShapeType
    var ringWidth: Double = FocusRingPolicy.defaultRingWidth
    var haloWidth: Double = FocusRingPolicy.defaultHaloWidth
    @FocusState private var isFocused: Bool

    func body(content: Content) -> some View {
        content
            .focusable()
            .focusEffectDisabled(
                FocusRingPolicy.shouldSuppressSystemFocusEffect(rendersCustomFocusRing: true)
            )
            .focused($isFocused)
            .linkpointFocusRing(
                isFocused: isFocused,
                shape: shape,
                ringWidth: ringWidth,
                haloWidth: haloWidth
            )
    }
}
