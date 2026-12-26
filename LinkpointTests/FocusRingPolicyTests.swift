// Mirror cycle 510 — XCTest mirror of Android PR #368 focus-ring
// token / shared focus modifier semantics.
// Not executed: no Xcode on this VM — Apple proof pending.

import SwiftUI
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class FocusRingPolicyTests: XCTestCase {
    private func grey(_ channel: Double) -> LinkpointRGB {
        LinkpointRGB(red: channel, green: channel, blue: channel)
    }

    private func assertGuarantee(
        _ tokens: FocusRingTokens,
        card: LinkpointRGB,
        panel: LinkpointRGB,
        header: LinkpointRGB,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertGreaterThanOrEqual(
            ColorContrast.contrastRatio(tokens.ring, card), 3.0, file: file, line: line
        )
        XCTAssertGreaterThanOrEqual(
            ColorContrast.contrastRatio(tokens.halo, tokens.ring), 3.0, file: file, line: line
        )
        for surface in [card, panel, header] {
            XCTAssertGreaterThanOrEqual(
                max(ColorContrast.contrastRatio(tokens.ring, surface),
                    ColorContrast.contrastRatio(tokens.halo, surface)),
                3.0, file: file, line: line
            )
        }
    }

    /// A preferred colour already satisfying every surface is kept
    /// untouched (hue preservation), and the halo is the card
    /// colour when it already clears the ring.
    func testPreferredKeptWhenAlreadyContrastSafe() {
        let tokens = FocusRingPolicy.resolve(
            preferred: .black, cardSurface: .white,
            panelSurface: grey(0.9), headerBackground: .white
        )
        XCTAssertEqual(tokens.ring, .black)
        XCTAssertEqual(tokens.halo, .white)
        assertGuarantee(tokens, card: .white, panel: grey(0.9), header: .white)
    }

    /// A preferred colour too close to the surfaces is adjusted
    /// until the ring clears all three (Android allSatisfied path).
    func testPreferredAdjustedToClearAllSurfaces() {
        let card = grey(0.95)
        let panel = grey(0.9)
        let header = grey(0.85)
        let tokens = FocusRingPolicy.resolve(
            preferred: grey(0.8), cardSurface: card,
            panelSurface: panel, headerBackground: header
        )
        XCTAssertNotEqual(tokens.ring, grey(0.8))
        for surface in [card, panel, header] {
            XCTAssertGreaterThanOrEqual(
                ColorContrast.contrastRatio(tokens.ring, surface), 3.0
            )
        }
        assertGuarantee(tokens, card: card, panel: panel, header: header)
    }

    /// Surfaces spanning extremes (white card, black header) take
    /// the card-anchored branch: ring holds 4.5:1 on the card and
    /// the pair still guarantees every surface.
    func testExtremeSurfacesAnchorOnCard() {
        let tokens = FocusRingPolicy.resolve(
            preferred: LinkpointRGB(red: 0.9, green: 0.4, blue: 0.1),
            cardSurface: .white, panelSurface: grey(0.5),
            headerBackground: .black
        )
        XCTAssertGreaterThanOrEqual(
            ColorContrast.contrastRatio(tokens.ring, .white), 4.49
        )
        assertGuarantee(
            tokens, card: .white, panel: grey(0.5), header: .black
        )
    }

    /// The Android defect, pinned: preferred 0.46-grey, white
    /// card, 0.70-grey panel, black header makes Android return
    /// ring 0.46-grey / white halo with max contrast vs the panel
    /// of 2.18:1. Here the verified fallback must fire instead.
    func testAndroidGuaranteeHoleFallsBackToBlackWhite() {
        let tokens = FocusRingPolicy.resolve(
            preferred: grey(0.46), cardSurface: .white,
            panelSurface: grey(0.70), headerBackground: .black
        )
        XCTAssertEqual(tokens.ring, .black)
        XCTAssertEqual(tokens.halo, .white)
        assertGuarantee(
            tokens, card: .white, panel: grey(0.70), header: .black
        )
    }

    /// The fallback orders by card contrast: on a black card the
    /// ring is white, never the colour that vanishes into it.
    func testFallbackOrdersRingByCardContrast() {
        let tokens = FocusRingPolicy.resolve(
            preferred: grey(0.54), cardSurface: .black,
            panelSurface: grey(0.30), headerBackground: .white
        )
        // Either Android's pair already guarantees (then it is
        // kept), or the fallback fires white-on-black. In both
        // cases the ring must clear the black card.
        XCTAssertGreaterThanOrEqual(
            ColorContrast.contrastRatio(tokens.ring, .black), 3.0
        )
        assertGuarantee(
            tokens, card: .black, panel: grey(0.30), header: .white
        )
    }

    /// Halo always clears the ring by 3:1 even when the 9:1
    /// target is unreachable (mid-luminance ring caps near
    /// 4.58:1 — best of black/white).
    func testHaloClearsRingWhenNineToOneUnreachable() {
        let tokens = FocusRingPolicy.resolve(
            preferred: grey(0.46), cardSurface: .black,
            panelSurface: .black, headerBackground: .black
        )
        XCTAssertGreaterThanOrEqual(
            ColorContrast.contrastRatio(tokens.halo, tokens.ring), 3.0
        )
        assertGuarantee(
            tokens, card: .black, panel: .black, header: .black
        )
    }

    /// Every palette x layout pack the iOS catalogue ships: the
    /// theme-resolved tokens guarantee card, panel, and the
    /// NavChrome header background (the Android 1,302-combination
    /// contract, over the iOS catalogue).
    func testEveryPaletteAndLayoutGuaranteesSurfaces() {
        var combinations = 0
        for palette in Palettes.all {
            for layout in LayoutPacks.all {
                let theme = LinkpointTheme.resolve(
                    paletteKey: palette.key, layoutKey: layout.key
                )
                let header = ThemedToolChromeGeometry.panelHeaderColors(
                    navChrome: layout.navChrome,
                    accent: theme.scheme.primary,
                    accentSlot: .primary,
                    scheme: theme.scheme,
                    extra: theme.extra
                )
                let tokens = FocusRingPolicy.resolve(theme: theme)
                assertGuarantee(
                    tokens,
                    card: theme.scheme.surface,
                    panel: theme.scheme.surfaceContainerHigh,
                    header: header.background
                )
                combinations += 1
            }
        }
        XCTAssertEqual(combinations, Palettes.all.count * LayoutPacks.all.count)
        XCTAssertGreaterThan(combinations, 0)
    }

    /// Theme resolution is deterministic (pure function of the
    /// theme, no stored state to drift).
    func testThemeResolutionIsDeterministic() {
        let theme = LinkpointTheme.resolve(paletteKey: nil, layoutKey: nil)
        XCTAssertEqual(
            FocusRingPolicy.resolve(theme: theme),
            FocusRingPolicy.resolve(theme: theme)
        )
    }

    /// Width sanitisation: defaults are Android's 2/1, weaker or
    /// invalid widths cannot make the indicator invisible, and
    /// oversized widths are capped.
    func testSanitizedWidths() {
        var widths = FocusRingPolicy.sanitizedWidths(ringWidth: 2, haloWidth: 1)
        XCTAssertEqual(widths.ring, 2)
        XCTAssertEqual(widths.halo, 1)

        widths = FocusRingPolicy.sanitizedWidths(ringWidth: 3.5, haloWidth: 2)
        XCTAssertEqual(widths.ring, 3.5)
        XCTAssertEqual(widths.halo, 2)

        for invalid in [0.0, -1.0, 0.5] {
            widths = FocusRingPolicy.sanitizedWidths(
                ringWidth: invalid, haloWidth: invalid
            )
            XCTAssertEqual(widths.ring, FocusRingPolicy.defaultRingWidth)
            XCTAssertEqual(widths.halo, FocusRingPolicy.defaultHaloWidth)
        }
        for invalid in [Double.nan, Double.infinity, -Double.infinity] {
            widths = FocusRingPolicy.sanitizedWidths(
                ringWidth: invalid, haloWidth: invalid
            )
            XCTAssertEqual(widths.ring, FocusRingPolicy.defaultRingWidth)
            XCTAssertEqual(widths.halo, FocusRingPolicy.defaultHaloWidth)
        }

        widths = FocusRingPolicy.sanitizedWidths(ringWidth: 100, haloWidth: 100)
        XCTAssertEqual(widths.ring, FocusRingPolicy.maxRingWidth)
        XCTAssertEqual(widths.halo, FocusRingPolicy.maxHaloWidth)
    }

    /// meetsGuarantee rejects the exact Android hole pair and
    /// accepts a sound pair (the verifier itself is pinned).
    func testMeetsGuaranteeVerifier() {
        let hole = FocusRingTokens(ring: grey(0.46), halo: .white)
        XCTAssertFalse(FocusRingPolicy.meetsGuarantee(
            hole, cardSurface: .white,
            surfaces: [.white, grey(0.70), .black]
        ))
        let sound = FocusRingTokens(ring: .black, halo: .white)
        XCTAssertTrue(FocusRingPolicy.meetsGuarantee(
            sound, cardSurface: .white,
            surfaces: [.white, grey(0.70), .black]
        ))
    }

    /// Total halo stroke width equals sanitized ring + 2 * halo
    /// so `halo` points remain visible on both sides of the ring.
    func testTotalStrokeWidthMatchesSanitizedRingAndHalo() {
        XCTAssertEqual(FocusRingPolicy.totalStrokeWidth(), 4.0)
        XCTAssertEqual(FocusRingPolicy.totalStrokeWidth(ringWidth: 3.0, haloWidth: 1.5), 6.0)
        XCTAssertEqual(FocusRingPolicy.totalStrokeWidth(ringWidth: -2.0, haloWidth: 0.0), 4.0)
        XCTAssertEqual(FocusRingPolicy.totalStrokeWidth(ringWidth: .nan, haloWidth: .infinity), 4.0)
        XCTAssertEqual(
            FocusRingPolicy.totalStrokeWidth(ringWidth: 100.0, haloWidth: 100.0),
            FocusRingPolicy.maxRingWidth + 2 * FocusRingPolicy.maxHaloWidth
        )
    }

    /// Panel header focus resolves true when either keyboard
    /// (`@FocusState`) or VoiceOver (`@AccessibilityFocusState`)
    /// focus is active, and false only when both are inactive.
    func testResolvedHeaderFocusCombinesKeyboardAndAccessibilityFocus() {
        XCTAssertFalse(FocusRingPolicy.resolvedHeaderFocus(keyboardFocused: false, accessibilityFocused: false))
        XCTAssertTrue(FocusRingPolicy.resolvedHeaderFocus(keyboardFocused: true, accessibilityFocused: false))
        XCTAssertTrue(FocusRingPolicy.resolvedHeaderFocus(keyboardFocused: false, accessibilityFocused: true))
        XCTAssertTrue(FocusRingPolicy.resolvedHeaderFocus(keyboardFocused: true, accessibilityFocused: true))
    }

    /// WCAG Failure F78 guardrail: system focus effects may only be
    /// suppressed when `linkpointFocusRing` renders in the same control.
    func testShouldSuppressSystemFocusEffectRequiresCustomRing() {
        XCTAssertTrue(FocusRingPolicy.shouldSuppressSystemFocusEffect(rendersCustomFocusRing: true))
        XCTAssertFalse(FocusRingPolicy.shouldSuppressSystemFocusEffect(rendersCustomFocusRing: false))
    }

    /// Shared focus wrappers initialize cleanly on macOS SwiftPM
    /// with default WCAG widths and custom shapes/radii.
    func testSharedFocusWrappersUseDefaultWidths() {
        let defaultButtonStyle = LinkpointFocusableButtonStyle()
        XCTAssertEqual(defaultButtonStyle.ringWidth, FocusRingPolicy.defaultRingWidth)
        XCTAssertEqual(defaultButtonStyle.haloWidth, FocusRingPolicy.defaultHaloWidth)

        let capsuleButtonStyle = LinkpointFocusableButtonStyle(
            shape: Capsule(),
            ringWidth: 3.0,
            haloWidth: 1.5
        )
        XCTAssertEqual(capsuleButtonStyle.ringWidth, 3.0)
        XCTAssertEqual(capsuleButtonStyle.haloWidth, 1.5)

        let surfaceModifier = LinkpointFocusableSurfaceModifier(
            shape: RoundedRectangle(cornerRadius: 12)
        )
        XCTAssertEqual(surfaceModifier.ringWidth, FocusRingPolicy.defaultRingWidth)
        XCTAssertEqual(surfaceModifier.haloWidth, FocusRingPolicy.defaultHaloWidth)
        XCTAssertEqual(FocusRingPolicy.defaultCornerRadius, 8)
    }

    private func resolveButtonStyle<S: ButtonStyle>(_ style: S) -> S {
        style
    }

    /// Static `ButtonStyle` shorthands resolve cleanly for rounded rectangle,
    /// capsule, circle, and rectangle shapes with default and custom widths.
    func testFocusableButtonStyleShorthands() {
        let defaultRounded: LinkpointFocusableButtonStyle<RoundedRectangle> = resolveButtonStyle(
            .linkpointFocusable
        )
        XCTAssertEqual(defaultRounded.shape.cornerSize.width, FocusRingPolicy.defaultCornerRadius)
        XCTAssertEqual(defaultRounded.shape.cornerSize.height, FocusRingPolicy.defaultCornerRadius)
        XCTAssertEqual(defaultRounded.ringWidth, FocusRingPolicy.defaultRingWidth)
        XCTAssertEqual(defaultRounded.haloWidth, FocusRingPolicy.defaultHaloWidth)

        let customRounded: LinkpointFocusableButtonStyle<RoundedRectangle> = resolveButtonStyle(
            .linkpointFocusable(cornerRadius: 12, ringWidth: 3.0, haloWidth: 1.5)
        )
        XCTAssertEqual(customRounded.shape.cornerSize.width, 12)
        XCTAssertEqual(customRounded.shape.cornerSize.height, 12)
        XCTAssertEqual(customRounded.ringWidth, 3.0)
        XCTAssertEqual(customRounded.haloWidth, 1.5)

        let defaultCapsule: LinkpointFocusableButtonStyle<Capsule> = resolveButtonStyle(
            .linkpointFocusableCapsule
        )
        XCTAssertEqual(defaultCapsule.ringWidth, FocusRingPolicy.defaultRingWidth)
        XCTAssertEqual(defaultCapsule.haloWidth, FocusRingPolicy.defaultHaloWidth)

        let customCapsule: LinkpointFocusableButtonStyle<Capsule> = resolveButtonStyle(
            .linkpointFocusableCapsule(ringWidth: 2.5, haloWidth: 1.25)
        )
        XCTAssertEqual(customCapsule.ringWidth, 2.5)
        XCTAssertEqual(customCapsule.haloWidth, 1.25)

        let defaultCircle: LinkpointFocusableButtonStyle<Circle> = resolveButtonStyle(
            .linkpointFocusableCircle
        )
        XCTAssertEqual(defaultCircle.ringWidth, FocusRingPolicy.defaultRingWidth)
        XCTAssertEqual(defaultCircle.haloWidth, FocusRingPolicy.defaultHaloWidth)

        let customCircle: LinkpointFocusableButtonStyle<Circle> = resolveButtonStyle(
            .linkpointFocusableCircle(ringWidth: 3.0, haloWidth: 2.0)
        )
        XCTAssertEqual(customCircle.ringWidth, 3.0)
        XCTAssertEqual(customCircle.haloWidth, 2.0)

        let defaultRectangle: LinkpointFocusableButtonStyle<Rectangle> = resolveButtonStyle(
            .linkpointFocusableRectangle
        )
        XCTAssertEqual(defaultRectangle.ringWidth, FocusRingPolicy.defaultRingWidth)
        XCTAssertEqual(defaultRectangle.haloWidth, FocusRingPolicy.defaultHaloWidth)

        let customRectangle: LinkpointFocusableButtonStyle<Rectangle> = resolveButtonStyle(
            .linkpointFocusableRectangle(ringWidth: 4.0, haloWidth: 1.5)
        )
        XCTAssertEqual(customRectangle.ringWidth, 4.0)
        XCTAssertEqual(customRectangle.haloWidth, 1.5)
    }

    /// Mirror cycle 1098 (Android d98fc7a6): header ring
    /// delegates to the layout tile shape by default.
    func testHeaderFocusRadiusDelegatesToLayoutCornerSmall() {
        XCTAssertEqual(
            FocusRingPolicy.headerFocusCornerRadius(layoutCornerSmall: 0), 0
        )
        XCTAssertEqual(
            FocusRingPolicy.headerFocusCornerRadius(layoutCornerSmall: 12), 12
        )
        XCTAssertEqual(
            FocusRingPolicy.headerFocusCornerRadius(layoutCornerSmall: 2), 2
        )
        for layout in LayoutPacks.all {
            XCTAssertEqual(
                FocusRingPolicy.headerFocusCornerRadius(
                    layoutCornerSmall: layout.cornerSmall
                ),
                layout.cornerSmall
            )
        }
    }

    func testHeaderFocusRadiusExplicitCompactOverrideWins() {
        XCTAssertEqual(FocusRingPolicy.compactHeaderCornerRadius, 4)
        XCTAssertEqual(
            FocusRingPolicy.headerFocusCornerRadius(
                layoutCornerSmall: 12,
                explicitOverride: FocusRingPolicy.compactHeaderCornerRadius
            ),
            4
        )
        XCTAssertEqual(
            FocusRingPolicy.headerFocusCornerRadius(
                layoutCornerSmall: 0, explicitOverride: 4
            ),
            4
        )
    }

    func testHeaderFocusRadiusSanitisesBadValues() {
        XCTAssertEqual(
            FocusRingPolicy.headerFocusCornerRadius(layoutCornerSmall: .nan),
            FocusRingPolicy.defaultCornerRadius
        )
        XCTAssertEqual(
            FocusRingPolicy.headerFocusCornerRadius(layoutCornerSmall: .infinity),
            FocusRingPolicy.defaultCornerRadius
        )
        XCTAssertEqual(
            FocusRingPolicy.headerFocusCornerRadius(layoutCornerSmall: -3), 0
        )
        XCTAssertEqual(
            FocusRingPolicy.headerFocusCornerRadius(
                layoutCornerSmall: 12, explicitOverride: .nan
            ),
            12
        )
        XCTAssertEqual(
            FocusRingPolicy.headerFocusCornerRadius(
                layoutCornerSmall: 12, explicitOverride: -1
            ),
            0
        )
    }

    func testHeadingHorizontalPaddingBudget() {
        XCTAssertEqual(
            FocusRingPolicy.headingHorizontalPadding(screenPaddingPt: 0), 6
        )
        XCTAssertEqual(
            FocusRingPolicy.headingHorizontalPadding(screenPaddingPt: 10), 6
        )
        XCTAssertEqual(
            FocusRingPolicy.headingHorizontalPadding(screenPaddingPt: 12), 4
        )
        XCTAssertEqual(
            FocusRingPolicy.headingHorizontalPadding(screenPaddingPt: 16), 0
        )
        XCTAssertEqual(
            FocusRingPolicy.headingHorizontalPadding(screenPaddingPt: 20), 0
        )
        XCTAssertEqual(
            FocusRingPolicy.headingHorizontalPadding(screenPaddingPt: -4), 6
        )
    }

    func testHeadingHorizontalPaddingSanitisesBadValues() {
        XCTAssertEqual(
            FocusRingPolicy.headingHorizontalPadding(screenPaddingPt: .nan), 6
        )
        XCTAssertEqual(
            FocusRingPolicy.headingHorizontalPadding(
                screenPaddingPt: .infinity
            ), 6
        )
        XCTAssertEqual(FocusRingPolicy.headingInsetBudgetPt, 16)
        XCTAssertEqual(FocusRingPolicy.focusableHeaderHorizontalPadding, 6)
        XCTAssertEqual(FocusRingPolicy.focusableHeaderVerticalPadding, 4)
        XCTAssertEqual(
            FocusRingPolicy.sanitizedHeaderPadding(.nan, default: 6), 6
        )
        XCTAssertEqual(
            FocusRingPolicy.sanitizedHeaderPadding(-2, default: 6), 0
        )
        XCTAssertEqual(
            FocusRingPolicy.sanitizedHeaderPadding(3, default: 6), 3
        )
    }

    // s2022: Android 89af5df2 dotted-halo header padding.
    func testFocusableHeaderDottedHaloPaddingS2022() {
        typealias P = FocusRingPolicy
        // Solid ring ignores the extra inset: 6 / 4.
        var pad = P.focusableHeaderContentPadding(
            style: .solid, extraInsetPt: 2)
        XCTAssertEqual(pad.horizontal, 6)
        XCTAssertEqual(pad.vertical, 4)
        // Retro OS dotted, 2 pt extra inset: clearance
        // 4 + 2 = 6 on every side (Android test numbers).
        pad = P.focusableHeaderContentPadding(
            style: .dotted, extraInsetPt: 2)
        XCTAssertEqual(pad.horizontal, 6)
        XCTAssertEqual(pad.vertical, 6)
        // Dotted with no extra inset keeps solid padding.
        pad = P.focusableHeaderContentPadding(
            style: .dotted, extraInsetPt: 0)
        XCTAssertEqual(pad.horizontal, 6)
        XCTAssertEqual(pad.vertical, 4)
        // A larger dotted inset raises both axes.
        pad = P.focusableHeaderContentPadding(
            style: .dotted, extraInsetPt: 5)
        XCTAssertEqual(pad.horizontal, 9)
        XCTAssertEqual(pad.vertical, 9)
        // Garbage extra inset sanitises to 0.
        for bad in [CGFloat.nan, .infinity, -3] {
            pad = P.focusableHeaderContentPadding(
                style: .dotted, extraInsetPt: bad)
            XCTAssertEqual(pad.horizontal, 6)
            XCTAssertEqual(pad.vertical, 4)
        }
        // Wider custom stroke is reserved in full:
        // ring 3 + 2 * halo 1.5 = 6 clearance.
        pad = P.focusableHeaderContentPadding(
            style: .solid, extraInsetPt: 0,
            ringWidth: 3, haloWidth: 1.5)
        XCTAssertEqual(pad.horizontal, 6)
        XCTAssertEqual(pad.vertical, 6)
    }
}
