// Linkpoint for iOS — WCAG 2.2 AA theme contrast & color-scheme polarity audit tests.
//
// Exhaustively checks every Palette × LayoutPack combination (56 × 17 = 952)
// for:
//  - `outlineVariant` non-text UI component contrast (>= 3.0:1 against both
//    `background` and `surface`, WCAG 2.2 SC 1.4.11).
//  - `tintedCapsuleForeground(for:)` text contrast (>= 4.5:1 against
//    `tintedCapsuleBackground(for:)`, WCAG 2.2 SC 1.4.3) for primary,
//    secondary, tertiary, info, and every preset-group accent.
//  - `onWarn` text contrast (>= 4.5:1 against `warn`).
//  - `extra.isLight` polarity matching `layout.useVoidBackground ? false : palette.light`
//    so `.preferredColorScheme(extra.isLight ? .light : .dark)` stays aligned
//    with the resolved theme surface.

import XCTest
#if canImport(LinkpointCore)
@testable import LinkpointCore
#else
@testable import Linkpoint
#endif

final class ThemeContrastAuditTests: XCTestCase {

    func testOutlineVariantMeetsWcagAAChromeAcrossAllPalettesAndLayouts() {
        for palette in Palettes.all {
            for layout in LayoutPacks.all {
                let theme = LinkpointTheme.resolve(paletteKey: palette.key, layoutKey: layout.key)
                let vsBg = ColorContrast.contrastRatio(theme.scheme.outlineVariant, theme.scheme.background)
                let vsSurf = ColorContrast.contrastRatio(theme.scheme.outlineVariant, theme.scheme.surface)
                XCTAssertGreaterThanOrEqual(
                    vsBg,
                    ColorContrast.wcagAAChrome,
                    "outlineVariant vs background failed for \(palette.key) + \(layout.key): \(vsBg)"
                )
                XCTAssertGreaterThanOrEqual(
                    vsSurf,
                    ColorContrast.wcagAAChrome,
                    "outlineVariant vs surface failed for \(palette.key) + \(layout.key): \(vsSurf)"
                )
            }
        }
    }

    func testTintedCapsuleForegroundMeetsWcagAANormalTextAcrossAllPalettesAndLayouts() {
        for palette in Palettes.all {
            for layout in LayoutPacks.all {
                let theme = LinkpointTheme.resolve(paletteKey: palette.key, layoutKey: layout.key)
                var accents: [(String, LinkpointRGB)] = [
                    ("primary", theme.scheme.primary),
                    ("secondary", theme.scheme.secondary),
                    ("tertiary", theme.scheme.tertiary),
                    ("info", theme.extra.info),
                ]
                for family in PaletteFamily.presetGroupOrder {
                    accents.append(("family:\(family.rawValue)", theme.presetGroupAccent(family)))
                }
                for (name, accent) in accents {
                    let capsuleBg = theme.tintedCapsuleBackground(for: accent)
                    let capsuleFg = theme.tintedCapsuleForeground(for: accent)
                    let ratio = ColorContrast.contrastRatio(capsuleFg, capsuleBg)
                    XCTAssertGreaterThanOrEqual(
                        ratio,
                        ColorContrast.wcagAANormalText,
                        "tintedCapsuleForeground(\(name)) failed for \(palette.key) + \(layout.key): \(ratio)"
                    )
                }
            }
        }
    }

    func testTintedCapsuleForegroundPreservesAlreadyCompliantAccent() {
        let theme = LinkpointTheme.resolve(paletteKey: "clean_slate", layoutKey: "polished")
        let strongAccent = theme.scheme.onSurface
        let capsuleBg = theme.tintedCapsuleBackground(for: strongAccent)
        XCTAssertGreaterThanOrEqual(
            ColorContrast.contrastRatio(strongAccent, capsuleBg),
            ColorContrast.wcagAANormalText
        )
        XCTAssertEqual(theme.tintedCapsuleForeground(for: strongAccent), strongAccent)
    }

    func testOnWarnMeetsWcagAANormalTextAcrossAllPalettesAndLayouts() {
        for palette in Palettes.all {
            for layout in LayoutPacks.all {
                let theme = LinkpointTheme.resolve(paletteKey: palette.key, layoutKey: layout.key)
                let ratio = ColorContrast.contrastRatio(theme.extra.onWarn, theme.extra.warn)
                XCTAssertGreaterThanOrEqual(
                    ratio,
                    ColorContrast.wcagAANormalText,
                    "onWarn vs warn failed for \(palette.key) + \(layout.key): \(ratio)"
                )
            }
        }
    }

    func testExtraIsLightPolarityMatchesPaletteAndVoidBackgroundRules() {
        for palette in Palettes.all {
            for layout in LayoutPacks.all {
                let theme = LinkpointTheme.resolve(paletteKey: palette.key, layoutKey: layout.key)
                let expectedLight = layout.useVoidBackground ? false : palette.light
                XCTAssertEqual(
                    theme.extra.isLight,
                    expectedLight,
                    "extra.isLight mismatch for \(palette.key) + \(layout.key)"
                )
            }
        }
    }
}
