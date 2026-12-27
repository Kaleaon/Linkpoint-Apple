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

import SwiftUI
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
                        ColorContrast.wcagAAText,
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
            ColorContrast.wcagAAText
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
                    ColorContrast.wcagAAText,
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

    func testHighContrastMeetsWcagAAATextAndChromeAcrossAllPalettesAndLayouts() {
        XCTAssertEqual(ColorContrast.wcagAAAText, 7.0)
        XCTAssertEqual(ColorContrast.wcagHighContrastChrome, 4.5)
        for palette in Palettes.all {
            for layout in LayoutPacks.all {
                let theme = LinkpointTheme.resolve(
                    paletteKey: palette.key,
                    layoutKey: layout.key,
                    highContrast: true
                )
                XCTAssertTrue(theme.highContrast)
                XCTAssertGreaterThanOrEqual(
                    theme.effectiveCardBorderWidth,
                    2.0,
                    "effectiveCardBorderWidth failed for \(palette.key) + \(layout.key)"
                )

                let textTokens: [(String, LinkpointRGB)] = [
                    ("onBackground", theme.scheme.onBackground),
                    ("onSurface", theme.scheme.onSurface),
                    ("onSurfaceVariant", theme.scheme.onSurfaceVariant),
                    ("primary", theme.scheme.primary),
                    ("secondary", theme.scheme.secondary),
                    ("tertiary", theme.scheme.tertiary),
                    ("error", theme.scheme.error),
                ]
                for (name, token) in textTokens {
                    let vsBg = ColorContrast.contrastRatio(token, theme.scheme.background)
                    let vsSurf = ColorContrast.contrastRatio(token, theme.scheme.surface)
                    XCTAssertGreaterThanOrEqual(
                        vsBg,
                        ColorContrast.wcagAAAText,
                        "High-contrast \(name) vs background failed for \(palette.key) + \(layout.key): \(vsBg)"
                    )
                    XCTAssertGreaterThanOrEqual(
                        vsSurf,
                        ColorContrast.wcagAAAText,
                        "High-contrast \(name) vs surface failed for \(palette.key) + \(layout.key): \(vsSurf)"
                    )
                }

                let outvVsBg = ColorContrast.contrastRatio(theme.scheme.outlineVariant, theme.scheme.background)
                let outvVsSurf = ColorContrast.contrastRatio(theme.scheme.outlineVariant, theme.scheme.surface)
                XCTAssertGreaterThanOrEqual(
                    outvVsBg,
                    ColorContrast.wcagHighContrastChrome,
                    "High-contrast outlineVariant vs background failed for \(palette.key) + \(layout.key): \(outvVsBg)"
                )
                XCTAssertGreaterThanOrEqual(
                    outvVsSurf,
                    ColorContrast.wcagHighContrastChrome,
                    "High-contrast outlineVariant vs surface failed for \(palette.key) + \(layout.key): \(outvVsSurf)"
                )

                let capsuleBg = theme.tintedCapsuleBackground(for: theme.scheme.primary)
                let capsuleFg = theme.tintedCapsuleForeground(for: theme.scheme.primary)
                let capsuleRatio = ColorContrast.contrastRatio(capsuleFg, capsuleBg)
                XCTAssertGreaterThanOrEqual(
                    capsuleRatio,
                    ColorContrast.wcagAAAText,
                    "High-contrast tintedCapsuleForeground failed for \(palette.key) + \(layout.key): \(capsuleRatio)"
                )
            }
        }
    }

    func testLinkpointThemeCacheInvalidatesOnHighContrastChange() {
        var cache = LinkpointThemeCache(
            paletteKey: "clean_slate",
            layoutKey: "polished",
            glassEffectsEnabled: true,
            highContrast: false
        )
        XCTAssertEqual(cache.resolveCount, 1)
        XCTAssertFalse(cache.theme.highContrast)

        _ = cache.resolve(
            paletteKey: "clean_slate",
            layoutKey: "polished",
            glassEffectsEnabled: true,
            highContrast: false
        )
        XCTAssertEqual(cache.resolveCount, 1)

        let boosted = cache.resolve(
            paletteKey: "clean_slate",
            layoutKey: "polished",
            glassEffectsEnabled: true,
            highContrast: true
        )
        XCTAssertEqual(cache.resolveCount, 2)
        XCTAssertTrue(boosted.highContrast)
    }

    @MainActor
    func testRenderingSettingsStoreRefreshesThemeOnHighContrastChanges() {
        let store = RenderingSettingsStore()
        XCTAssertFalse(store.effectiveHighContrast)
        XCTAssertFalse(store.appearanceTheme.highContrast)

        store.setSystemHighContrast(true)
        XCTAssertTrue(store.effectiveHighContrast)
        XCTAssertTrue(store.appearanceTheme.highContrast)

        store.setSystemHighContrast(false)
        XCTAssertFalse(store.effectiveHighContrast)
        XCTAssertFalse(store.appearanceTheme.highContrast)

        let outcome = store.applyAccessibilitySettings(
            AccessibilitySettingsValue(highContrast: true)
        )
        XCTAssertEqual(outcome, .saved)
        XCTAssertTrue(store.effectiveHighContrast)
        XCTAssertTrue(store.appearanceTheme.highContrast)

        _ = store.applyAccessibilitySettings(
            AccessibilitySettingsValue(highContrast: false)
        )
        XCTAssertFalse(store.effectiveHighContrast)
        XCTAssertFalse(store.appearanceTheme.highContrast)
    }

    @MainActor
    func testRenderingSettingsStoreReduceTransparencyOverridesGlassEffects() {
        let store = RenderingSettingsStore()
        XCTAssertTrue(store.glassEffectsEnabled)
        XCTAssertFalse(store.systemReduceTransparency)
        XCTAssertTrue(store.effectiveGlassEffectsEnabled)
        XCTAssertTrue(store.appearanceTheme.glassEffectsEnabled)

        store.setSystemReduceTransparency(true)
        XCTAssertTrue(store.systemReduceTransparency)
        XCTAssertTrue(store.glassEffectsEnabled)
        XCTAssertFalse(store.effectiveGlassEffectsEnabled)
        XCTAssertFalse(store.appearanceTheme.glassEffectsEnabled)
        XCTAssertFalse(store.effectiveHighContrast)

        // Turning per-account glass effects on while Reduce Transparency is active stays opaque.
        store.setGlassEffectsEnabled(true)
        XCTAssertFalse(store.effectiveGlassEffectsEnabled)
        XCTAssertFalse(store.appearanceTheme.glassEffectsEnabled)

        // Clearing system Reduce Transparency restores glass effects without affecting High Contrast.
        store.setSystemReduceTransparency(false)
        XCTAssertFalse(store.systemReduceTransparency)
        XCTAssertTrue(store.effectiveGlassEffectsEnabled)
        XCTAssertTrue(store.appearanceTheme.glassEffectsEnabled)
    }

    func testAccessibilityCueColorsClampContrastAndHostList() {
        let darkSurface = LinkpointRGB(hex: 0xFF101A1C)
        let lightSurface = LinkpointRGB(hex: 0xFFF7F8FA)
        let fallback = LinkpointRGB(hex: 0xFF6CFF9A)

        for cue: AccessibilityCue in [.chatOther, .chatSelf, .chatObject, .speaking, .voiceLevel] {
            XCTAssertNil(AccessibilityCueColors.rgb(for: cue, preset: .off))
            for preset: AccessibilityColourblindPreset in [.protan, .deutan, .tritan] {
                XCTAssertNotNil(AccessibilityCueColors.rgb(for: cue, preset: preset))
                for surface in [darkSurface, lightSurface] {
                    let aaColor = AccessibilityCueColors.resolvedRGB(
                        for: cue,
                        preset: preset,
                        fallback: fallback,
                        against: surface,
                        highContrast: false
                    )
                    XCTAssertGreaterThanOrEqual(
                        ColorContrast.contrastRatio(aaColor, surface),
                        ColorContrast.wcagAAText
                    )
                    let aaaColor = AccessibilityCueColors.resolvedRGB(
                        for: cue,
                        preset: preset,
                        fallback: fallback,
                        against: surface,
                        highContrast: true
                    )
                    XCTAssertGreaterThanOrEqual(
                        ColorContrast.contrastRatio(aaaColor, surface),
                        ColorContrast.wcagAAAText
                    )
                }
            }
        }

        for expectedCue: AccessibilityCue in [
            .minimap, .radarFriend, .radarStranger,
            .chatOther, .chatSelf, .chatObject,
            .speaking, .voiceLevel,
        ] {
            XCTAssertTrue(
                AccessibilityCueColors.m2CuesWithIOSHost.contains(expectedCue),
                "Missing \(expectedCue) from m2CuesWithIOSHost"
            )
        }
    }

    func testAccessibilityEnvironmentKeysAndEffectiveHighContrast() {
        XCTAssertFalse(AccessibilitySettingsValue.effectiveHighContrast(inApp: false, systemIncreasedContrast: false))
        XCTAssertTrue(AccessibilitySettingsValue.effectiveHighContrast(inApp: true, systemIncreasedContrast: false))
        XCTAssertTrue(AccessibilitySettingsValue.effectiveHighContrast(inApp: false, systemIncreasedContrast: true))
        XCTAssertTrue(AccessibilitySettingsValue.effectiveHighContrast(inApp: true, systemIncreasedContrast: true))

        var env = EnvironmentValues()
        XCTAssertFalse(env.linkpointHighContrast)
        XCTAssertEqual(env.linkpointColourblindPreset, .off)
        XCTAssertFalse(env.linkpointDifferentiateWithoutColor)

        env.linkpointHighContrast = true
        env.linkpointColourblindPreset = .deutan
        env.linkpointDifferentiateWithoutColor = true

        XCTAssertTrue(env.linkpointHighContrast)
        XCTAssertEqual(env.linkpointColourblindPreset, .deutan)
        XCTAssertTrue(env.linkpointDifferentiateWithoutColor)
    }

    func testMapLabelScrimMidLuminanceStillYieldsAaComposite() {
        // Mirror cycle 725 (Android 28f2ea74): no ink is AA against
        // a mid-grey scrim at label alpha over both a black and a
        // white tile, so derivation must move the scrim itself.
        XCTAssertEqual(MapCartographicPalette.labelScrimAlpha, 0.78)
        // Mid grey admits no AA ink over both tile extremes
        // (white fails over a white tile, black over a black
        // one), so derivation must move the scrim itself.
        let raw = LinkpointRGB(hex: 0xFF808080)
        let scrim = MapCartographicPalette.labelScrim(raw)
        XCTAssertNotEqual(scrim, raw)
        for tile in [LinkpointRGB.black, LinkpointRGB.white] {
            let composite = MapCartographicPalette.scrimComposite(
                scrim: scrim, tile: tile
            )
            XCTAssertGreaterThanOrEqual(
                ColorContrast.contrastRatio(.white, composite),
                ColorContrast.wcagAAText
            )
        }
        // A light grey already admits black ink at AA over
        // both composites, so it is returned untouched
        // (session 1574: the earlier B0-must-move expectation
        // was arithmetically wrong -- black is 6.0:1 over the
        // black-tile composite and 11.7:1 over the white).
        let light = LinkpointRGB(hex: 0xFFB0B0B0)
        XCTAssertEqual(MapCartographicPalette.labelScrim(light), light)
        for tile in [LinkpointRGB.black, LinkpointRGB.white] {
            let composite = MapCartographicPalette.scrimComposite(
                scrim: light, tile: tile
            )
            XCTAssertGreaterThanOrEqual(
                ColorContrast.contrastRatio(.black, composite),
                ColorContrast.wcagAAText
            )
        }
        // Scrims that already admit an AA ink are returned untouched.
        XCTAssertEqual(
            MapCartographicPalette.labelScrim(.black), LinkpointRGB.black
        )
        XCTAssertEqual(
            MapCartographicPalette.labelScrim(.white), LinkpointRGB.white
        )
    }

    func testMapCartographicPaletteMeetsWcagContrastAcrossAllPalettesAndLayouts() {
        for palette in Palettes.all {
            for layout in LayoutPacks.all {
                let theme = LinkpointTheme.resolve(paletteKey: palette.key, layoutKey: layout.key)
                let mapPalette = theme.mapCartographicPalette

                let expectedWater = ColorContrast.blend(
                    theme.extra.sky2,
                    theme.extra.info,
                    fraction: 0.35
                )
                XCTAssertEqual(
                    mapPalette.waterRGB,
                    expectedWater,
                    "mapCartographicPalette.waterRGB mismatch for \(palette.key) + \(layout.key)"
                )

                let overlayRatio = ColorContrast.contrastRatio(mapPalette.overlayInk, mapPalette.overlayScrimRGB)
                XCTAssertGreaterThanOrEqual(
                    overlayRatio,
                    ColorContrast.wcagAAText,
                    "mapCartographicPalette.overlayInk vs overlayScrimRGB failed for \(palette.key) + \(layout.key): \(overlayRatio)"
                )

                // Mirror cycle 725: labels render the scrim at
                // labelScrimAlpha over arbitrary tiles, so the ink
                // must stay AA against both tile-extreme composites.
                for tile in [LinkpointRGB.black, LinkpointRGB.white] {
                    let composite = MapCartographicPalette.scrimComposite(
                        scrim: mapPalette.overlayScrimRGB, tile: tile
                    )
                    let compositeRatio = ColorContrast.contrastRatio(
                        mapPalette.overlayInk, composite
                    )
                    XCTAssertGreaterThanOrEqual(
                        compositeRatio,
                        ColorContrast.wcagAAText,
                        "mapCartographicPalette.overlayInk vs scrim composite failed for \(palette.key) + \(layout.key): \(compositeRatio)"
                    )
                }

                let badgeRatio = ColorContrast.contrastRatio(mapPalette.badgeForeground, mapPalette.badgeBackgroundRGB)
                XCTAssertGreaterThanOrEqual(
                    badgeRatio,
                    ColorContrast.wcagAAText,
                    "mapCartographicPalette.badgeForeground vs badgeBackgroundRGB failed for \(palette.key) + \(layout.key): \(badgeRatio)"
                )

                let waterAccentRatio = ColorContrast.contrastRatio(
                    mapPalette.waterChromeAccentRGB, mapPalette.waterRGB
                )
                XCTAssertGreaterThanOrEqual(
                    waterAccentRatio,
                    ColorContrast.wcagAAText,
                    "mapCartographicPalette.waterChromeAccentRGB vs waterRGB failed for \(palette.key) + \(layout.key): \(waterAccentRatio)"
                )

                let warnAccent = mapPalette.waterChromeAccent(theme.extra.warn)
                let warnRatio = ColorContrast.contrastRatio(warnAccent, mapPalette.waterRGB)
                XCTAssertGreaterThanOrEqual(
                    warnRatio,
                    ColorContrast.wcagAAChrome,
                    "mapCartographicPalette.waterChromeAccent(warn) failed for \(palette.key) + \(layout.key): \(warnRatio)"
                )

                let errorAccent = mapPalette.waterChromeAccent(theme.scheme.error)
                let errorRatio = ColorContrast.contrastRatio(errorAccent, mapPalette.waterRGB)
                XCTAssertGreaterThanOrEqual(
                    errorRatio,
                    ColorContrast.wcagAAChrome,
                    "mapCartographicPalette.waterChromeAccent(error) failed for \(palette.key) + \(layout.key): \(errorRatio)"
                )
            }
        }
    }

    func testSemanticStatusTokensMeetWcagAAAndAAAContrastAcrossAllPalettesAndPresets() {
        for palette in Palettes.all {
            for highContrast in [false, true] {
                let theme = LinkpointTheme.resolve(
                    paletteKey: palette.key,
                    layoutKey: LayoutPacks.default.key,
                    highContrast: highContrast
                )
                let expectedTextMin = highContrast ? ColorContrast.wcagAAAText : ColorContrast.wcagAAText
                let expectedChromeMin = highContrast ? ColorContrast.wcagHighContrastChrome : ColorContrast.wcagAAChrome

                for preset in AccessibilityColourblindPreset.allCases {
                    for role in LinkpointStatusRole.allCases {
                        let tokens = theme.statusTokens(
                            for: role,
                            colourblindPreset: preset,
                            highContrast: highContrast
                        )
                        let tag = "\(palette.key) hc=\(highContrast) preset=\(preset.rawValue) role=\(role.rawValue)"

                        let fgRatio = ColorContrast.contrastRatio(tokens.foreground, theme.scheme.surface)
                        XCTAssertGreaterThanOrEqual(
                            fgRatio,
                            expectedTextMin,
                            "statusTokens.foreground failed for \(tag): \(fgRatio)"
                        )

                        let chromeRatio = ColorContrast.contrastRatio(tokens.chrome, theme.scheme.surface)
                        XCTAssertGreaterThanOrEqual(
                            chromeRatio,
                            expectedChromeMin,
                            "statusTokens.chrome failed for \(tag): \(chromeRatio)"
                        )

                        let containerFgRatio = ColorContrast.contrastRatio(
                            tokens.containerForeground,
                            tokens.containerBackground
                        )
                        XCTAssertGreaterThanOrEqual(
                            containerFgRatio,
                            expectedTextMin,
                            "statusTokens.containerForeground failed for \(tag): \(containerFgRatio)"
                        )

                        let borderSurfaceRatio = ColorContrast.contrastRatio(
                            tokens.containerBorder,
                            theme.scheme.surface
                        )
                        XCTAssertGreaterThanOrEqual(
                            borderSurfaceRatio,
                            expectedChromeMin,
                            "statusTokens.containerBorder vs surface failed for \(tag): \(borderSurfaceRatio)"
                        )

                        let borderContainerRatio = ColorContrast.contrastRatio(
                            tokens.containerBorder,
                            tokens.containerBackground
                        )
                        XCTAssertGreaterThanOrEqual(
                            borderContainerRatio,
                            expectedChromeMin,
                            "statusTokens.containerBorder vs container failed for \(tag): \(borderContainerRatio)"
                        )

                        let onSolidRatio = ColorContrast.contrastRatio(tokens.onSolid, tokens.foreground)
                        XCTAssertGreaterThanOrEqual(
                            onSolidRatio,
                            expectedTextMin,
                            "statusTokens.onSolid failed for \(tag): \(onSolidRatio)"
                        )
                    }
                }
            }
        }
    }

    func testSemanticStatusOkabeItoRemappingAppliesToStatusRolesAndPreservesNeutral() {
        for role in LinkpointStatusRole.allCases {
            XCTAssertNil(AccessibilityCueColors.statusRGB(for: role, preset: .off))
        }
        for preset in AccessibilityColourblindPreset.allCases where preset != .off {
            XCTAssertEqual(
                AccessibilityCueColors.statusRGB(for: .positive, preset: preset),
                LinkpointRGB(hex: 0xFF009E73)
            )
            XCTAssertEqual(
                AccessibilityCueColors.statusRGB(for: .warning, preset: preset),
                LinkpointRGB(hex: 0xFFE69F00)
            )
            XCTAssertEqual(
                AccessibilityCueColors.statusRGB(for: .error, preset: preset),
                LinkpointRGB(hex: 0xFFD55E00)
            )
            XCTAssertNil(AccessibilityCueColors.statusRGB(for: .neutral, preset: preset))
        }
    }

    func testStatusBadgeColorsHonorHighContrastAndColourblindPresetsAcrossAllPalettes() {
        for palette in Palettes.all {
            let theme = LinkpointTheme.resolve(
                paletteKey: palette.key,
                layoutKey: LayoutPacks.default.key,
                highContrast: true
            )
            for preset in AccessibilityColourblindPreset.allCases {
                for tone in StatusBadgeTone.allCases {
                    let colors = AccessibleControlsDefaults.resolveStatusBadgeColors(
                        tone: tone,
                        surface: theme.scheme.surface,
                        surfaceVariant: theme.scheme.surfaceVariant,
                        onSurface: theme.scheme.onSurface,
                        onSurfaceVariant: theme.scheme.onSurfaceVariant,
                        primary: theme.scheme.primary,
                        error: theme.scheme.error,
                        ok: theme.extra.ok,
                        warn: theme.extra.warn,
                        outlineVariant: theme.scheme.outlineVariant,
                        highContrast: true,
                        colourblindPreset: preset
                    )
                    let tag = "\(palette.key) preset=\(preset.rawValue) tone=\(tone)"
                    XCTAssertGreaterThanOrEqual(
                        ColorContrast.contrastRatio(colors.textTint, colors.effectiveBackground),
                        ColorContrast.wcagAAAText,
                        "High-contrast badge textTint failed for \(tag)"
                    )
                    XCTAssertGreaterThanOrEqual(
                        ColorContrast.contrastRatio(colors.iconTint, colors.effectiveBackground),
                        ColorContrast.wcagHighContrastChrome,
                        "High-contrast badge iconTint failed for \(tag)"
                    )
                    XCTAssertGreaterThanOrEqual(
                        ColorContrast.contrastRatio(colors.borderColor, theme.scheme.surface),
                        ColorContrast.wcagHighContrastChrome,
                        "High-contrast badge border vs surface failed for \(tag)"
                    )
                    XCTAssertGreaterThanOrEqual(
                        ColorContrast.contrastRatio(colors.borderColor, colors.effectiveBackground),
                        ColorContrast.wcagHighContrastChrome,
                        "High-contrast badge border vs container failed for \(tag)"
                    )
                }
            }
        }
    }

    func testResolvedSurfaceAlphaReturnsOpaqueWhenReduceTransparencyOrGlassDisabled() {
        let glassEnabledTheme = LinkpointTheme.resolve(
            paletteKey: nil,
            layoutKey: nil,
            glassEffectsEnabled: true
        )
        let glassDisabledTheme = LinkpointTheme.resolve(
            paletteKey: nil,
            layoutKey: nil,
            glassEffectsEnabled: false
        )

        XCTAssertEqual(
            glassEnabledTheme.resolvedSurfaceAlpha(0.78, reduceTransparency: false),
            0.78,
            accuracy: 0.0001
        )
        XCTAssertEqual(
            glassEnabledTheme.resolvedSurfaceAlpha(0.78, reduceTransparency: true),
            1.0,
            accuracy: 0.0001
        )
        XCTAssertEqual(
            glassDisabledTheme.resolvedSurfaceAlpha(0.78, reduceTransparency: false),
            1.0,
            accuracy: 0.0001
        )
        XCTAssertEqual(
            glassDisabledTheme.resolvedSurfaceAlpha(0.65, reduceTransparency: true),
            1.0,
            accuracy: 0.0001
        )
    }

    func testOpaqueBarAndScrimSurfaceHelpersMeetWcagAAContrastAcrossAllPalettesAndLayouts() {
        for palette in Palettes.all {
            for layout in LayoutPacks.all {
                let glassTheme = LinkpointTheme.resolve(
                    paletteKey: palette.key,
                    layoutKey: layout.key,
                    glassEffectsEnabled: true
                )
                let opaqueTheme = LinkpointTheme.resolve(
                    paletteKey: palette.key,
                    layoutKey: layout.key,
                    glassEffectsEnabled: false
                )

                // Exercise translucentBarStyle and scrimSurfaceColor under both modes.
                _ = glassTheme.translucentBarStyle(reduceTransparency: false)
                _ = glassTheme.translucentBarStyle(reduceTransparency: true)
                _ = opaqueTheme.translucentBarStyle(reduceTransparency: false)

                let mapPalette = opaqueTheme.mapCartographicPalette
                _ = glassTheme.scrimSurfaceColor(
                    mapPalette.overlayScrimRGB,
                    opacity: MapCartographicPalette.labelScrimAlpha,
                    reduceTransparency: false
                )
                _ = glassTheme.scrimSurfaceColor(
                    mapPalette.overlayScrimRGB,
                    opacity: MapCartographicPalette.labelScrimAlpha,
                    reduceTransparency: true
                )
                _ = opaqueTheme.scrimSurfaceColor(
                    opaqueTheme.scheme.scrim,
                    opacity: 0.65,
                    reduceTransparency: false
                )

                XCTAssertEqual(
                    glassTheme.resolvedSurfaceAlpha(MapCartographicPalette.labelScrimAlpha, reduceTransparency: true),
                    1.0,
                    accuracy: 0.0001
                )
                XCTAssertEqual(
                    opaqueTheme.resolvedSurfaceAlpha(0.65, reduceTransparency: false),
                    1.0,
                    accuracy: 0.0001
                )

                // Opaque bar fallback uses scheme.surface with scheme.onSurface text (WCAG 2.2 SC 1.4.3).
                let barTextRatio = ColorContrast.contrastRatio(
                    opaqueTheme.scheme.onSurface,
                    opaqueTheme.scheme.surface
                )
                XCTAssertGreaterThanOrEqual(
                    barTextRatio,
                    ColorContrast.wcagAAText,
                    "Opaque bar text contrast failed for \(palette.key) + \(layout.key): \(barTextRatio)"
                )

                // Opaque scrim fallback renders overlayScrimRGB at alpha 1.0 under overlayInk (WCAG 2.2 SC 1.4.3).
                let scrimTextRatio = ColorContrast.contrastRatio(
                    mapPalette.overlayInk,
                    mapPalette.overlayScrimRGB
                )
                XCTAssertGreaterThanOrEqual(
                    scrimTextRatio,
                    ColorContrast.wcagAAText,
                    "Opaque map scrim text contrast failed for \(palette.key) + \(layout.key): \(scrimTextRatio)"
                )

                // Opaque LiquidGlass rim stroke uses outlineVariant against surfaceContainerHigh (WCAG 2.2 SC 1.4.11).
                let rimContrastRatio = ColorContrast.contrastRatio(
                    opaqueTheme.scheme.outlineVariant,
                    opaqueTheme.scheme.surface
                )
                XCTAssertGreaterThanOrEqual(
                    rimContrastRatio,
                    ColorContrast.wcagAAChrome,
                    "Opaque outlineVariant contrast failed for \(palette.key) + \(layout.key): \(rimContrastRatio)"
                )
            }
        }
    }
}

final class PaletteTaglineLocalizationTests: XCTestCase {
    func testEnglishTaglinesMatchAndroid() {
        let en = Locale(identifier: "en")
        for family in PaletteFamily.allCases {
            XCTAssertEqual(family.localizedTagline(locale: en), family.tagline)
            XCTAssertFalse(family.localizedTagline(locale: en).isEmpty)
        }
        XCTAssertEqual(
            PaletteFamily.all.localizedTagline(locale: en),
            "All curated colour packs across every preset group"
        )
        XCTAssertEqual(
            PaletteFamily.daylight.localizedTagline(locale: en),
            "High-legibility paper, aero, civic & glacial light themes"
        )
    }

    func testTaglineKeysAreCataloguedAndDistinct() {
        let keys = [
            L10n.Shell.Appearance.paletteTaglineAll,
            L10n.Shell.Appearance.paletteTaglineTerminalNeon,
            L10n.Shell.Appearance.paletteTaglineConsoleAmber,
            L10n.Shell.Appearance.paletteTaglineMetalJewel,
            L10n.Shell.Appearance.paletteTaglineDaylight,
        ]
        XCTAssertEqual(Set(keys.map(\.rawValue)).count, 5)
        for key in keys {
            XCTAssertTrue(key.rawValue.hasPrefix(
                "settings_settings_theme_style_tagline_"
            ))
            XCTAssertTrue(L10n.Shell.Appearance.allKeys.contains(key))
        }
        XCTAssertEqual(
            Set(PaletteFamily.allCases.map(\.tagline)).count, 5
        )
    }
}

final class ThemedControlStateTokens1931Tests: XCTestCase {
    func testStandardTokensMatchAndroid() {
        let tokens = ThemedControlStateTokens.resolve(highContrast: false)
        XCTAssertFalse(tokens.highContrast)
        XCTAssertEqual(tokens.disabledAlpha, 0.45, accuracy: 0.0001)
        XCTAssertEqual(tokens.textFloor, 4.5, accuracy: 0.0001)
        XCTAssertEqual(tokens.chromeFloor, 3.0, accuracy: 0.0001)
        XCTAssertEqual(tokens.disabledBorderFloor, 2.0, accuracy: 0.0001)
        XCTAssertEqual(tokens.disabledContentFloor, 3.0, accuracy: 0.0001)
        XCTAssertEqual(tokens.opacity(enabled: true), 1.0, accuracy: 0.0001)
        XCTAssertEqual(tokens.opacity(enabled: false), 0.45, accuracy: 0.0001)
    }

    func testHighContrastTokensMatchAndroid() {
        let tokens = ThemedControlStateTokens.resolve(highContrast: true)
        XCTAssertTrue(tokens.highContrast)
        XCTAssertEqual(tokens.disabledAlpha, 0.65, accuracy: 0.0001)
        XCTAssertEqual(tokens.textFloor, 7.0, accuracy: 0.0001)
        XCTAssertEqual(tokens.chromeFloor, 4.5, accuracy: 0.0001)
        XCTAssertEqual(tokens.disabledBorderFloor, 4.5, accuracy: 0.0001)
        XCTAssertEqual(tokens.disabledContentFloor, 4.5, accuracy: 0.0001)
        XCTAssertEqual(tokens.opacity(enabled: false), 0.65, accuracy: 0.0001)
    }

    func testRoutingUsesThemeOrEnvironmentFlag() {
        XCTAssertFalse(
            ThemedControlStateTokens.resolve(
                themeHighContrast: false,
                environmentHighContrast: false
            ).highContrast
        )
        XCTAssertTrue(
            ThemedControlStateTokens.resolve(
                themeHighContrast: true,
                environmentHighContrast: false
            ).highContrast
        )
        XCTAssertTrue(
            ThemedControlStateTokens.resolve(
                themeHighContrast: false,
                environmentHighContrast: true
            ).highContrast
        )
        XCTAssertEqual(
            ThemedControlStateTokens.Surface.allCases.count, 7
        )
        XCTAssertEqual(ThemedControlStateTokens.hoverOverlayAlpha, 0.10, accuracy: 0.0001)
        XCTAssertEqual(ThemedControlStateTokens.pressedOverlayAlpha, 0.16, accuracy: 0.0001)
        XCTAssertEqual(ThemedControlStateTokens.draggedOverlayAlpha, 0.20, accuracy: 0.0001)
    }
}

final class Mirror1048RadialHairlineDefaultTokenTests: XCTestCase {
    func testRadialDefaultHonoursHighContrast() {
        XCTAssertEqual(
            ThemedControlStateTokens.radialPieSliceTokens(
                highContrast: true
            ),
            ThemedControlStateTokens.resolve(highContrast: true)
        )
        XCTAssertEqual(
            ThemedControlStateTokens.radialPieSliceTokens(),
            ThemedControlStateTokens.resolve(highContrast: false)
        )
        XCTAssertNotEqual(
            ThemedControlStateTokens.radialPieSliceTokens(
                highContrast: true
            ),
            ThemedControlStateTokens.radialPieSliceTokens()
        )
    }

    func testHairlineDefaultHonoursHighContrast() {
        XCTAssertEqual(
            ThemedControlStateTokens.hairlineChipTabTokens(
                highContrast: true
            ),
            ThemedControlStateTokens.resolve(highContrast: true)
        )
        XCTAssertEqual(
            ThemedControlStateTokens.hairlineChipTabTokens(),
            ThemedControlStateTokens.resolve(highContrast: false)
        )
        XCTAssertEqual(
            ThemedControlStateTokens.hairlineChipTabTokens(
                highContrast: true
            ).disabledAlpha,
            0.65,
            accuracy: 0.0001
        )
    }

    func testExplicitTokensWinOverDefault() {
        let explicit = ThemedControlStateTokens.resolve(
            highContrast: false
        )
        XCTAssertEqual(
            ThemedControlStateTokens.radialPieSliceTokens(
                highContrast: true,
                explicit: explicit
            ),
            explicit
        )
        XCTAssertEqual(
            ThemedControlStateTokens.hairlineChipTabTokens(
                highContrast: true,
                explicit: explicit
            ),
            explicit
        )
        XCTAssertTrue(
            ThemedControlStateTokens.Surface.allCases
                .contains(.radialPieSlice)
        )
        XCTAssertTrue(
            ThemedControlStateTokens.Surface.allCases
                .contains(.hairlineChipTab)
        )
    }

    // Session 1934 (Android 84248b52): high contrast raises the
    // map overlay text floor to 7.0:1. The scrim derivation moves
    // the scrim until the extreme ink meets the floor against the
    // worst tile composite, so a passing ink exists by
    // construction across every palette and layout.
    func testMapOverlayInkMeetsHighContrastFloorAcrossAllPalettesAndLayouts1934() {
        for palette in Palettes.all {
            for layout in LayoutPacks.all {
                let theme = LinkpointTheme.resolve(
                    paletteKey: palette.key,
                    layoutKey: layout.key,
                    highContrast: true
                )
                let mapPalette = theme.mapCartographicPalette
                for background in [
                    mapPalette.overlayScrimRGB,
                    MapCartographicPalette.scrimComposite(
                        scrim: mapPalette.overlayScrimRGB, tile: .black
                    ),
                    MapCartographicPalette.scrimComposite(
                        scrim: mapPalette.overlayScrimRGB, tile: .white
                    ),
                ] {
                    XCTAssertGreaterThanOrEqual(
                        ColorContrast.contrastRatio(
                            mapPalette.overlayInk, background
                        ),
                        ColorContrast.wcagAAAText,
                        "overlayInk HC floor failed for \(palette.key) + \(layout.key)"
                    )
                }
            }
        }
    }

    func testLabelScrimHighContrastFloorDeepensFurther1934() {
        // Mid grey: the 7.0 floor must move the scrim at least as
        // far as the AA floor, and the extreme ink must then meet
        // 7.0 against both tile-extreme composites.
        let raw = LinkpointRGB(hex: 0xFF808080)
        let aaScrim = MapCartographicPalette.labelScrim(raw)
        let hcScrim = MapCartographicPalette.labelScrim(
            raw, minRatio: ColorContrast.wcagAAAText
        )
        XCTAssertLessThanOrEqual(
            ColorContrast.relativeLuminance(hcScrim),
            ColorContrast.relativeLuminance(aaScrim)
        )
        for tile in [LinkpointRGB.black, LinkpointRGB.white] {
            let composite = MapCartographicPalette.scrimComposite(
                scrim: hcScrim, tile: tile
            )
            XCTAssertGreaterThanOrEqual(
                ColorContrast.contrastRatio(.white, composite),
                ColorContrast.wcagAAAText
            )
        }
        // Scrims already admitting a 7.0 extreme ink are untouched.
        XCTAssertEqual(
            MapCartographicPalette.labelScrim(
                .black, minRatio: ColorContrast.wcagAAAText
            ),
            LinkpointRGB.black
        )
        XCTAssertEqual(
            MapCartographicPalette.labelScrim(
                .white, minRatio: ColorContrast.wcagAAAText
            ),
            LinkpointRGB.white
        )
    }

    func testFrostedRadialPieFloors1050() {
        XCTAssertEqual(
            FrostedRadialPieContrastPolicy.textFloor(
                highContrast: true
            ),
            ColorContrast.wcagAAAText
        )
        XCTAssertEqual(
            FrostedRadialPieContrastPolicy.textFloor(
                highContrast: false
            ),
            ColorContrast.wcagAAText
        )
        XCTAssertEqual(
            FrostedRadialPieContrastPolicy.chromeFloor(
                highContrast: true
            ),
            ColorContrast.wcagHighContrastChrome
        )
        XCTAssertEqual(
            FrostedRadialPieContrastPolicy.chromeFloor(
                highContrast: false
            ),
            ColorContrast.wcagAAChrome
        )
        // The tint envelope must be deepened at the same
        // floor the text is ensured against.
        for highContrast in [true, false] {
            XCTAssertEqual(
                FrostedRadialPieContrastPolicy
                    .tintMinTextContrast(
                        highContrast: highContrast
                    ),
                FrostedRadialPieContrastPolicy.textFloor(
                    highContrast: highContrast
                )
            )
        }
    }

    func testFrostedRadialPieInactiveHighContrast1050() {
        let envelope = [
            LinkpointRGB(hex: 0xFF101418),
            LinkpointRGB(hex: 0xFF1A2027),
        ]
        let rim = LinkpointRGB(hex: 0xFF808080)
        let foreground = LinkpointRGB(hex: 0xFF9A9A9A)
        let onSurface = LinkpointRGB(hex: 0xFFE8E8E8)
        let hc = FrostedRadialPieContrastPolicy
            .resolveInactive(
                envelope: envelope,
                rimBorder: rim,
                foreground: foreground,
                onSurface: onSurface,
                glassEnabled: true,
                highContrast: true
            )
        XCTAssertEqual(hc.strokeAlpha, 1.0)
        for bg in envelope {
            XCTAssertGreaterThanOrEqual(
                ColorContrast.contrastRatio(hc.stroke, bg),
                ColorContrast.wcagHighContrastChrome - 0.01
            )
            XCTAssertGreaterThanOrEqual(
                ColorContrast.contrastRatio(hc.text, bg),
                ColorContrast.wcagAAAText - 0.01
            )
        }
        let standard = FrostedRadialPieContrastPolicy
            .resolveInactive(
                envelope: envelope,
                rimBorder: rim,
                foreground: foreground,
                onSurface: onSurface,
                glassEnabled: true,
                highContrast: false
            )
        for bg in envelope {
            XCTAssertGreaterThanOrEqual(
                ColorContrast.contrastRatio(standard.stroke, bg),
                ColorContrast.wcagAAChrome - 0.01
            )
            XCTAssertGreaterThanOrEqual(
                ColorContrast.contrastRatio(standard.text, bg),
                ColorContrast.wcagAAText - 0.01
            )
        }
        // Glass off: Android inactive pair, floors unused.
        let off = FrostedRadialPieContrastPolicy
            .resolveInactive(
                envelope: envelope,
                rimBorder: rim,
                foreground: foreground,
                onSurface: onSurface,
                glassEnabled: false,
                highContrast: true
            )
        XCTAssertEqual(off.stroke, onSurface)
        XCTAssertEqual(off.strokeAlpha, 0.16)
        XCTAssertEqual(off.text, onSurface)
    }

    func testGlossPipBoyRadialPieHighContrast1937() {
        // Floors are the shared frosted definition.
        XCTAssertEqual(
            GlossPipBoyRadialPieContrastPolicy.textFloor(
                highContrast: true
            ),
            ColorContrast.wcagAAAText
        )
        XCTAssertEqual(
            GlossPipBoyRadialPieContrastPolicy.chromeFloor(
                highContrast: true
            ),
            ColorContrast.wcagHighContrastChrome
        )
        XCTAssertEqual(
            GlossPipBoyRadialPieContrastPolicy.textFloor(
                highContrast: false
            ),
            ColorContrast.wcagAAText
        )
        // Gloss ink clears 7.0 against base AND peak gloss.
        let base = LinkpointRGB(hex: 0xFF10202E)
        let highlight = LinkpointRGB.white
        let glossed = ColorContrast.aeroGlossCompositedSurface(
            base: base, highlight: highlight
        )
        let ink = GlossPipBoyRadialPieContrastPolicy
            .resolveGlossText(
                base: base, highlight: highlight,
                preferred: LinkpointRGB(hex: 0xFF808080),
                alternate: LinkpointRGB(hex: 0xFF9A9A9A),
                highContrast: true
            )
        XCTAssertGreaterThanOrEqual(
            ColorContrast.contrastRatio(ink, base),
            ColorContrast.wcagAAAText - 0.01
        )
        XCTAssertGreaterThanOrEqual(
            ColorContrast.contrastRatio(ink, glossed),
            ColorContrast.wcagAAAText - 0.01
        )
        // Pip-Boy: strokes 4.5 against all six backdrops,
        // text 7.0 against its own partition.
        let backdrops = [
            LinkpointRGB(hex: 0xFF0A140A),
            LinkpointRGB.black,
            LinkpointRGB(hex: 0xFF1A2A1A),
            LinkpointRGB(hex: 0xFF123012),
            LinkpointRGB(hex: 0xFF0A200A),
            LinkpointRGB(hex: 0xFF1E3A1E),
        ]
        let pip = GlossPipBoyRadialPieContrastPolicy
            .resolvePipBoy(
                backdrops: backdrops,
                activeStroke: LinkpointRGB(hex: 0xFF3A7A3A),
                inactiveStroke: LinkpointRGB(hex: 0xFF2E5E2E),
                activeText: LinkpointRGB(hex: 0xFF7AB87A),
                inactiveText: LinkpointRGB(hex: 0xFF6AA86A),
                highContrast: true
            )
        for bg in backdrops {
            XCTAssertGreaterThanOrEqual(
                ColorContrast.contrastRatio(pip.activeStroke, bg),
                ColorContrast.wcagHighContrastChrome - 0.01
            )
            XCTAssertGreaterThanOrEqual(
                ColorContrast.contrastRatio(pip.inactiveStroke, bg),
                ColorContrast.wcagHighContrastChrome - 0.01
            )
        }
        for bg in backdrops[3 ..< 6] {
            XCTAssertGreaterThanOrEqual(
                ColorContrast.contrastRatio(pip.activeText, bg),
                ColorContrast.wcagAAAText - 0.01
            )
        }
        for bg in backdrops[0 ..< 3] {
            XCTAssertGreaterThanOrEqual(
                ColorContrast.contrastRatio(pip.inactiveText, bg),
                ColorContrast.wcagAAAText - 0.01
            )
        }
    }

    func testRadialPieTokenCarriedHighContrast1940() {
        // Android 8be52dca: effective flag is the bare
        // flag OR the tokens' carried flag, for every
        // pie branch, so HC tokens alone never drop
        // the floors to AA.
        let hcTokens = ThemedControlStateTokens.resolve(
            highContrast: true
        )
        let standardTokens = ThemedControlStateTokens
            .resolve(highContrast: false)
        for (flag, tokens, expected) in [
            (false, standardTokens, false),
            (false, hcTokens, true),
            (true, standardTokens, true),
            (true, hcTokens, true),
        ] {
            XCTAssertEqual(
                FrostedRadialPieContrastPolicy
                    .effectiveHighContrast(
                        highContrast: flag,
                        stateTokens: tokens
                    ),
                expected
            )
            XCTAssertEqual(
                FrostedRadialPieContrastPolicy.textFloor(
                    highContrast: flag, stateTokens: tokens
                ),
                expected
                    ? ColorContrast.wcagAAAText
                    : ColorContrast.wcagAAText
            )
            XCTAssertEqual(
                GlossPipBoyRadialPieContrastPolicy
                    .chromeFloor(
                        highContrast: flag,
                        stateTokens: tokens
                    ),
                expected
                    ? ColorContrast.wcagHighContrastChrome
                    : ColorContrast.wcagAAChrome
            )
            XCTAssertEqual(
                FrostedRadialPieContrastPolicy
                    .tintMinTextContrast(
                        highContrast: flag,
                        stateTokens: tokens
                    ),
                FrostedRadialPieContrastPolicy.textFloor(
                    highContrast: flag, stateTokens: tokens
                )
            )
        }
        // HC tokens with the bare flag omitted resolve
        // frosted inactive colours at the HC floors.
        let envelope = [
            LinkpointRGB(hex: 0xFF101418),
            LinkpointRGB(hex: 0xFF1A2027),
        ]
        let inactive = FrostedRadialPieContrastPolicy
            .resolveInactive(
                envelope: envelope,
                rimBorder: LinkpointRGB(hex: 0xFF808080),
                foreground: LinkpointRGB(hex: 0xFF9A9A9A),
                onSurface: LinkpointRGB(hex: 0xFFE8E8E8),
                glassEnabled: true,
                highContrast: false,
                stateTokens: hcTokens
            )
        for bg in envelope {
            XCTAssertGreaterThanOrEqual(
                ColorContrast.contrastRatio(
                    inactive.stroke, bg
                ),
                ColorContrast.wcagHighContrastChrome - 0.01
            )
            XCTAssertGreaterThanOrEqual(
                ColorContrast.contrastRatio(
                    inactive.text, bg
                ),
                ColorContrast.wcagAAAText - 0.01
            )
        }
        // Same for Pip-Boy strokes via HC tokens only.
        let backdrops = [
            LinkpointRGB(hex: 0xFF0A140A),
            LinkpointRGB.black,
            LinkpointRGB(hex: 0xFF1A2A1A),
            LinkpointRGB(hex: 0xFF123012),
            LinkpointRGB(hex: 0xFF0A200A),
            LinkpointRGB(hex: 0xFF1E3A1E),
        ]
        let pip = GlossPipBoyRadialPieContrastPolicy
            .resolvePipBoy(
                backdrops: backdrops,
                activeStroke: LinkpointRGB(hex: 0xFF3A7A3A),
                inactiveStroke: LinkpointRGB(
                    hex: 0xFF2E5E2E
                ),
                activeText: LinkpointRGB(hex: 0xFF7AB87A),
                inactiveText: LinkpointRGB(
                    hex: 0xFF6AA86A
                ),
                highContrast: false,
                stateTokens: hcTokens
            )
        for bg in backdrops {
            XCTAssertGreaterThanOrEqual(
                ColorContrast.contrastRatio(
                    pip.activeStroke, bg
                ),
                ColorContrast.wcagHighContrastChrome - 0.01
            )
        }
    }

    func testHighContrastGlossFill1944() {
        typealias G = GlossPipBoyRadialPieContrastPolicy
        let grey = LinkpointRGB(red: 0.5, green: 0.5, blue: 0.5)
        // Mid grey is in the dead zone: neither endpoint
        // reaches 7:1 before the shift.
        XCTAssertLessThan(
            max(
                ColorContrast.contrastRatio(.white, grey),
                ColorContrast.contrastRatio(.black, grey)
            ),
            ColorContrast.wcagAAAText
        )
        // No-op outside high contrast.
        let unshifted = G.highContrastGlossFill(
            grey, highContrast: false
        )
        XCTAssertEqual(unshifted.red, grey.red)
        XCTAssertEqual(unshifted.green, grey.green)
        XCTAssertEqual(unshifted.blue, grey.blue)
        // HC: black already contrasts better, so the fill
        // lightens just enough for black ink at 7:1.
        let shifted = G.highContrastGlossFill(
            grey, highContrast: true
        )
        XCTAssertGreaterThan(shifted.red, grey.red)
        XCTAssertGreaterThanOrEqual(
            ColorContrast.contrastRatio(.black, shifted),
            ColorContrast.wcagAAAText - 0.01
        )
        // Already-reachable fills are untouched.
        for fill in [LinkpointRGB.black, .white] {
            let out = G.highContrastGlossFill(
                fill, highContrast: true
            )
            XCTAssertEqual(out.red, fill.red)
            XCTAssertEqual(out.green, fill.green)
            XCTAssertEqual(out.blue, fill.blue)
        }
        // Saturated mid fill also becomes reachable.
        let red = LinkpointRGB(red: 0.8, green: 0.2, blue: 0.2)
        let shiftedRed = G.highContrastGlossFill(
            red, highContrast: true
        )
        XCTAssertGreaterThanOrEqual(
            max(
                ColorContrast.contrastRatio(
                    .white, shiftedRed
                ),
                ColorContrast.contrastRatio(
                    .black, shiftedRed
                )
            ),
            ColorContrast.wcagAAAText - 0.01
        )
        // HC tokens shift even with the bare flag omitted.
        let hcTokens = ThemedControlStateTokens.resolve(
            highContrast: true
        )
        let viaTokens = G.highContrastGlossFill(
            grey, highContrast: false, stateTokens: hcTokens
        )
        XCTAssertEqual(viaTokens.red, shifted.red)
    }

    func testGlossDisabledHighContrast1062() {
        typealias G = GlossPipBoyRadialPieContrastPolicy
        let grey = LinkpointRGB(red: 0.5, green: 0.5, blue: 0.5)
        let content = LinkpointRGB(
            red: 0.45, green: 0.45, blue: 0.45
        )
        // Non-HC: disabled colours unchanged (Android
        // 34a1346d keeps the token pair outside HC).
        let standard = G.resolveGlossDisabled(
            base: grey, highlight: .white,
            disabledContent: content, onSurface: .black,
            highContrast: false
        )
        XCTAssertEqual(standard.fill.red, grey.red)
        XCTAssertEqual(standard.text.red, content.red)
        // HC: fill shifts (lightens for black ink) and
        // disabled text reaches 7:1 against the shifted
        // fill AND its peak-glossed surface.
        let hc = G.resolveGlossDisabled(
            base: grey, highlight: .white,
            disabledContent: content, onSurface: .black,
            highContrast: true
        )
        XCTAssertGreaterThan(hc.fill.red, grey.red)
        XCTAssertGreaterThanOrEqual(
            ColorContrast.contrastRatio(hc.text, hc.fill),
            ColorContrast.wcagAAAText - 0.01
        )
        let glossed = ColorContrast
            .aeroGlossCompositedSurface(
                base: hc.fill, highlight: .white
            )
        XCTAssertGreaterThanOrEqual(
            ColorContrast.contrastRatio(hc.text, glossed),
            ColorContrast.wcagAAAText - 0.01
        )
        // Already-reachable fill untouched, text still
        // calibrated to the floor in HC.
        let onBlack = G.resolveGlossDisabled(
            base: .black, highlight: .white,
            disabledContent: LinkpointRGB(
                red: 0.3, green: 0.3, blue: 0.3
            ),
            onSurface: .white,
            highContrast: true
        )
        XCTAssertEqual(onBlack.fill.red, 0)
        XCTAssertGreaterThanOrEqual(
            ColorContrast.contrastRatio(
                onBlack.text, onBlack.fill
            ),
            ColorContrast.wcagAAAText - 0.01
        )
        // HC tokens calibrate even with bare flag omitted.
        let hcTokens = ThemedControlStateTokens.resolve(
            highContrast: true
        )
        let viaTokens = G.resolveGlossDisabled(
            base: grey, highlight: .white,
            disabledContent: content, onSurface: .black,
            highContrast: false, stateTokens: hcTokens
        )
        XCTAssertEqual(viaTokens.fill.red, hc.fill.red)
        XCTAssertEqual(viaTokens.text.red, hc.text.red)
    }

    // Mirror cycle 1085 (Android 2248411f): interactive
    // borderStroke width is floored at controlBorderWidth
    // (>= 1 pt, >= 2 pt high contrast); transparent strokes
    // and explicit opt-outs keep the requested width.
    func testBorderStrokeWidthFloor1085() {
        for layout in LayoutPacks.all {
            let theme = LinkpointTheme.resolve(
                paletteKey: nil, layoutKey: layout.key)
            XCTAssertGreaterThanOrEqual(
                theme.controlBorderWidth, 1, layout.key)
            XCTAssertEqual(
                theme.borderStrokeWidth(requested: 0),
                theme.controlBorderWidth, layout.key)
            let hc = LinkpointTheme.resolve(
                paletteKey: nil, layoutKey: layout.key,
                highContrast: true)
            XCTAssertGreaterThanOrEqual(
                hc.controlBorderWidth, 2, layout.key)
            XCTAssertEqual(
                hc.borderStrokeWidth(requested: 0.75), 2, layout.key)
        }
        let theme = LinkpointTheme.default
        XCTAssertEqual(
            theme.borderStrokeWidth(
                requested: 0.5, isTransparent: true), 0.5)
        XCTAssertEqual(
            theme.borderStrokeWidth(
                requested: 0.5, enforceMinWidth: false), 0.5)
        XCTAssertEqual(theme.borderStrokeWidth(requested: 3), 3)
        XCTAssertEqual(
            theme.borderStrokeWidth(requested: -1),
            theme.controlBorderWidth)
        XCTAssertEqual(
            theme.borderStrokeWidth(requested: .nan),
            theme.controlBorderWidth)
        XCTAssertEqual(
            theme.borderStrokeWidth(
                requested: .infinity, isTransparent: true), 0)
    }

    func testHudOverlayBorderAlphaEscalation1983() {
        let surface = LinkpointRGB(red: 0.9, green: 0.9, blue: 0.9)
        let border = HudOverlayBorderPolicy.border(
            base: .black, requestedAlpha: 0.3, surface: surface,
            surfaceAlpha: 0.95, highContrast: false)
        XCTAssertGreaterThan(border.alpha, 0.3)
        XCTAssertLessThanOrEqual(border.alpha, 1)
        for bg in HudOverlayBorderPolicy.backgrounds(
            surface: surface, surfaceAlpha: 0.95) {
            XCTAssertGreaterThanOrEqual(
                ColorContrast.compositedContrastRatio(
                    border.color, alpha: border.alpha, over: bg),
                ColorContrast.wcagAAChrome)
        }
        // High contrast and glass-off force opaque.
        XCTAssertEqual(
            HudOverlayBorderPolicy.border(
                base: .black, requestedAlpha: 0.3, surface: surface,
                surfaceAlpha: 0.95, highContrast: true).alpha, 1)
        XCTAssertEqual(
            HudOverlayBorderPolicy.border(
                base: .black, requestedAlpha: 0.3, surface: surface,
                surfaceAlpha: 0.95, highContrast: false,
                glassEnabled: false).alpha, 1)
        // Recessed targets chrome+0.15: never a lower alpha.
        let recessed = HudOverlayBorderPolicy.border(
            base: .black, requestedAlpha: 0.3, surface: surface,
            surfaceAlpha: 0.95, highContrast: false, recessed: true)
        XCTAssertGreaterThanOrEqual(recessed.alpha, border.alpha)
        // Already-opaque surface: single background, no scene split.
        XCTAssertEqual(
            HudOverlayBorderPolicy.backgrounds(
                surface: surface, surfaceAlpha: 1).count, 1)
        // Content floor: HC result meets 7:1 on both scenes.
        let content = HudOverlayBorderPolicy.content(
            base: LinkpointRGB(red: 0.5, green: 0.5, blue: 0.5),
            surface: surface, surfaceAlpha: 0.95, highContrast: true)
        for bg in HudOverlayBorderPolicy.backgrounds(
            surface: surface, surfaceAlpha: 0.95) {
            XCTAssertGreaterThanOrEqual(
                ColorContrast.contrastRatio(content, bg),
                ColorContrast.wcagAAAText)
        }
        // Non-finite requested alpha never propagates.
        let nanBorder = HudOverlayBorderPolicy.border(
            base: .black, requestedAlpha: .nan, surface: surface,
            surfaceAlpha: 0.95, highContrast: false)
        XCTAssertTrue(nanBorder.alpha.isFinite)
        XCTAssertGreaterThan(nanBorder.alpha, 0)
    }
}

final class ThemedClickableSurfaceDisabledPolicyTests: XCTestCase {
    private typealias Policy =
        ThemedClickableSurfaceDisabledPolicy
    private typealias SC = Policy.SurfaceColor

    func testEnabledPassesThrough() {
        let colors = Policy.resolve(
            enabled: true,
            container: SC(rgb: .white, alpha: 1),
            content: SC(rgb: .black, alpha: 1),
            border: SC(rgb: .black, alpha: 0.5),
            backdrop: .white)
        XCTAssertEqual(colors.container.alpha, 1)
        XCTAssertEqual(colors.content.rgb, .black)
        XCTAssertEqual(colors.border?.alpha, 0.5)
    }

    // Android 05baf9da: unspecified backdrop means
    // plain alpha dimming, even for an opaque
    // container -- no self-referential floor.
    func testUnspecifiedBackdropDimsByAlphaOnly() {
        let colors = Policy.resolve(
            enabled: false,
            container: SC(rgb: .white, alpha: 1),
            content: SC(rgb: .black, alpha: 1),
            border: SC(rgb: .black, alpha: 0.8))
        XCTAssertEqual(
            colors.container.alpha, 0.45, accuracy: 0.0001)
        XCTAssertEqual(colors.content.rgb, .black)
        XCTAssertEqual(
            colors.content.alpha, 0.45, accuracy: 0.0001)
        XCTAssertEqual(
            colors.border?.alpha ?? -1, 0.36,
            accuracy: 0.0001)
    }

    func testBackdropBlendsAndFloorsContent() {
        let colors = Policy.resolve(
            enabled: false,
            container: SC(rgb: .white, alpha: 1),
            content: SC(rgb: .black, alpha: 1),
            border: nil,
            backdrop: .white)
        // Container blends toward backdrop: stays white,
        // opaque. Content blends to 0.55 grey then the
        // 3.0 chrome floor holds it there or darker.
        XCTAssertEqual(colors.container.rgb, .white)
        XCTAssertEqual(colors.container.alpha, 1)
        XCTAssertEqual(colors.content.alpha, 1)
        XCTAssertGreaterThanOrEqual(
            ColorContrast.contrastRatio(
                colors.content.rgb, .white),
            ColorContrast.wcagAAChrome)
        XCTAssertLessThan(colors.content.rgb.red, 1)
        XCTAssertNil(colors.border)
    }

    func testTransparentContainerUsesBackdrop() {
        let colors = Policy.resolve(
            enabled: false,
            container: .transparent,
            content: SC(rgb: .white, alpha: 1),
            border: nil,
            backdrop: .black)
        XCTAssertTrue(colors.container.isTransparent)
        XCTAssertEqual(colors.content.alpha, 1)
        XCTAssertGreaterThanOrEqual(
            ColorContrast.contrastRatio(
                colors.content.rgb, .black),
            ColorContrast.wcagAAChrome)
    }

    func testHighContrastAlphaAndFloor() {
        let colors = Policy.resolve(
            enabled: false,
            container: SC(rgb: .white, alpha: 1),
            content: SC(rgb: .black, alpha: 1),
            border: nil,
            highContrast: true)
        XCTAssertEqual(
            colors.content.alpha, 0.65, accuracy: 0.0001)
        let floored = Policy.resolve(
            enabled: false,
            container: SC(rgb: .white, alpha: 1),
            content: SC(
                rgb: LinkpointRGB(
                    red: 0.9, green: 0.9, blue: 0.9),
                alpha: 1),
            border: nil,
            highContrast: true,
            backdrop: .white)
        XCTAssertGreaterThanOrEqual(
            ColorContrast.contrastRatio(
                floored.content.rgb, floored.container.rgb),
            ColorContrast.wcagHighContrastChrome)
    }
}

// Mirror cycle 1116: Compact Dock HC border widths
// (Android 29a2f275 / 974e2642 test numbers verbatim).
final class CompactDockControlBorderPolicyTests: XCTestCase {
    private typealias P = CompactDockControlBorderPolicy

    func testDefaultContrastBaselinesUnchanged() {
        // controlBorderWidth 1: switch 1, checkbox 1.25,
        // radio 1.75 selected / 1.25 unselected,
        // slider thumb 1.25.
        XCTAssertEqual(
            P.widths(controlBorderWidthPt: 1,
                     radioSelected: true),
            .init(switchPt: 1, checkboxPt: 1.25,
                  radioPt: 1.75, sliderThumbPt: 1.25))
        XCTAssertEqual(
            P.widths(controlBorderWidthPt: 1,
                     radioSelected: false),
            .init(switchPt: 1, checkboxPt: 1.25,
                  radioPt: 1.25, sliderThumbPt: 1.25))
    }

    func testHighContrastWidensEveryControl() {
        // controlBorderWidth 2 (high contrast): all 2,
        // both radio states.
        for selected in [true, false] {
            XCTAssertEqual(
                P.widths(controlBorderWidthPt: 2,
                         radioSelected: selected),
                .init(switchPt: 2, checkboxPt: 2,
                      radioPt: 2, sliderThumbPt: 2))
        }
    }

    func testCustomPackWidthWidensEveryControl() {
        // Custom pack borderWidth 3: all 3.
        for selected in [true, false] {
            XCTAssertEqual(
                P.widths(controlBorderWidthPt: 3,
                         radioSelected: selected),
                .init(switchPt: 3, checkboxPt: 3,
                      radioPt: 3, sliderThumbPt: 3))
        }
    }

    func testGarbageInputResolvesToProducerFloor() {
        for bad in [Double.nan, .infinity, -2, 0, 0.5] {
            XCTAssertEqual(
                P.widths(controlBorderWidthPt: bad,
                         radioSelected: true),
                .init(switchPt: 1, checkboxPt: 1.25,
                      radioPt: 1.75, sliderThumbPt: 1.25))
        }
    }
}

final class ThemedTabRowButtonContrastPolicyTests: XCTestCase {
    private typealias P = ThemedTabRowButtonContrastPolicy
    private let white = LinkpointRGB(red: 1, green: 1, blue: 1)
    private let black = LinkpointRGB(red: 0, green: 0, blue: 0)
    // ~5.3:1 on white: clears AA text, fails HC text.
    private let midGrey = LinkpointRGB(red: 0.42, green: 0.42, blue: 0.42)
    // ~3.5:1 on white: clears AA chrome, fails HC chrome.
    private let lightGrey = LinkpointRGB(red: 0.55, green: 0.55, blue: 0.55)

    func testFloorsPropagateHighContrast() {
        XCTAssertEqual(P.textFloor(highContrast: false), 4.5)
        XCTAssertEqual(P.textFloor(highContrast: true), 7.0)
        XCTAssertEqual(P.chromeFloor(highContrast: false), 3.0)
        XCTAssertEqual(P.chromeFloor(highContrast: true), 4.5)
    }

    func testPlainTabRowKeepsAaColourButRaisesInHighContrast() {
        let aa = P.tabRowColors(
            surface: .plain, container: white, content: midGrey,
            unselectedContent: midGrey, divider: lightGrey,
            alternateContent: black, highContrast: false)
        XCTAssertEqual(aa.content, midGrey)
        let hc = P.tabRowColors(
            surface: .plain, container: white, content: midGrey,
            unselectedContent: midGrey, divider: lightGrey,
            alternateContent: black, highContrast: true)
        XCTAssertGreaterThanOrEqual(
            ColorContrast.contrastRatio(hc.content, white), 7.0)
        XCTAssertGreaterThanOrEqual(
            ColorContrast.contrastRatio(hc.unselectedContent, white), 7.0)
        // Plain divider passthrough pinned (Android-verbatim).
        XCTAssertEqual(hc.divider, lightGrey)
    }

    func testFrostedEnvelopeAppliesTextAndChromeFloors() {
        let envelope = [white, LinkpointRGB(red: 0.9, green: 0.9, blue: 0.9)]
        let hc = P.tabRowColors(
            surface: .frostedEnvelope(envelope), container: white,
            content: midGrey, unselectedContent: midGrey,
            divider: lightGrey, alternateContent: black,
            highContrast: true)
        for bg in envelope {
            XCTAssertGreaterThanOrEqual(
                ColorContrast.contrastRatio(hc.content, bg), 7.0)
            XCTAssertGreaterThanOrEqual(
                ColorContrast.contrastRatio(hc.divider, bg), 4.5)
        }
    }

    func testGlossTabRowAndButtonUseHighContrastTextFloor() {
        let aa = P.tabRowColors(
            surface: .gloss(highlight: white), container: white,
            content: midGrey, unselectedContent: midGrey,
            divider: lightGrey, alternateContent: black,
            highContrast: false)
        XCTAssertEqual(aa.content, midGrey)
        let hc = P.tabRowColors(
            surface: .gloss(highlight: white), container: white,
            content: midGrey, unselectedContent: midGrey,
            divider: lightGrey, alternateContent: black,
            highContrast: true)
        XCTAssertEqual(hc.content, black)
        XCTAssertGreaterThanOrEqual(
            ColorContrast.contrastRatio(hc.divider, white), 4.5)
        XCTAssertEqual(
            P.buttonContent(
                container: white, highlight: white, preferred: midGrey,
                alternate: black, highContrast: false, isGloss: true),
            midGrey)
        XCTAssertEqual(
            P.buttonContent(
                container: white, highlight: white, preferred: midGrey,
                alternate: black, highContrast: true, isGloss: true),
            black)
    }

    func testNonGlossButtonContentPassesThrough() {
        for hc in [false, true] {
            XCTAssertEqual(
                P.buttonContent(
                    container: white, highlight: white,
                    preferred: midGrey, alternate: black,
                    highContrast: hc, isGloss: false),
                midGrey)
        }
    }
}

final class ThemedSurfaceBackdropRimPolicyTests: XCTestCase {
    private typealias P = ThemedSurfaceBackdropRimPolicy
    private let white = LinkpointRGB(red: 1, green: 1, blue: 1)
    private let black = LinkpointRGB(red: 0, green: 0, blue: 0)
    // ~3.5:1 on white: clears AA chrome, fails HC chrome.
    private let lightGrey = LinkpointRGB(red: 0.55, green: 0.55, blue: 0.55)

    func testNonFrostedRimKeepsAaColourButRaisesInHighContrast() {
        let aa = P.defaultRimBorderColor(
            isFrosted: false, outlineVariant: lightGrey,
            contrastRef: white, frostedEnvelope: [],
            highContrast: false)
        XCTAssertEqual(aa, lightGrey)
        let hc = P.defaultRimBorderColor(
            isFrosted: false, outlineVariant: lightGrey,
            contrastRef: white, frostedEnvelope: [],
            highContrast: true)
        XCTAssertGreaterThanOrEqual(
            ColorContrast.contrastRatio(hc, white), 4.5)
    }

    func testFrostedRimClearsChromeFloorAgainstWholeEnvelope() {
        let envelope = [white, LinkpointRGB(red: 0.9, green: 0.9, blue: 0.9)]
        let hc = P.defaultRimBorderColor(
            isFrosted: true, outlineVariant: lightGrey,
            contrastRef: white, frostedEnvelope: envelope,
            highContrast: true)
        for bg in [white] + envelope {
            XCTAssertGreaterThanOrEqual(
                ColorContrast.contrastRatio(hc, bg), 4.5)
        }
        // AA frosted still ensures at 3.0, not unfloored.
        let aa = P.defaultRimBorderColor(
            isFrosted: true, outlineVariant: white,
            contrastRef: white, frostedEnvelope: envelope,
            highContrast: false)
        XCTAssertGreaterThanOrEqual(
            ColorContrast.contrastRatio(aa, white), 3.0)
    }

    func testCallerBorderRoutesToRimOnlyOnFrostedShader() {
        let routed = P.rim(
            isFrostedShader: true, callerBorderPresent: true,
            callerSolidColor: black, callerBorderWidthPt: 2.5,
            defaultColor: lightGrey)
        XCTAssertEqual(routed.color, black)
        XCTAssertEqual(routed.widthPt, 2.5)
        XCTAssertTrue(routed.suppressSurfaceBorder)
        let plain = P.rim(
            isFrostedShader: false, callerBorderPresent: true,
            callerSolidColor: black, callerBorderWidthPt: 2.5,
            defaultColor: lightGrey)
        XCTAssertEqual(plain.color, lightGrey)
        XCTAssertEqual(plain.widthPt, 1)
        XCTAssertFalse(plain.suppressSurfaceBorder)
    }

    func testFrostedNoCallerSuppressesAndNonSolidDoesNot() {
        let none = P.rim(
            isFrostedShader: true, callerBorderPresent: false,
            callerSolidColor: nil, callerBorderWidthPt: nil,
            defaultColor: lightGrey)
        XCTAssertEqual(none.color, lightGrey)
        XCTAssertEqual(none.widthPt, 1)
        XCTAssertTrue(none.suppressSurfaceBorder)
        let gradient = P.rim(
            isFrostedShader: true, callerBorderPresent: true,
            callerSolidColor: nil, callerBorderWidthPt: 3,
            defaultColor: lightGrey)
        XCTAssertEqual(gradient.color, lightGrey)
        XCTAssertFalse(gradient.suppressSurfaceBorder)
    }

    func testGarbageCallerWidthFallsBackToOnePoint() {
        for bad in [Double.nan, .infinity, 0.0, -2.0] {
            let rim = P.rim(
                isFrostedShader: true, callerBorderPresent: true,
                callerSolidColor: black, callerBorderWidthPt: bad,
                defaultColor: lightGrey)
            XCTAssertEqual(rim.widthPt, 1)
        }
    }
}

final class ThemedEnabledStatePolicyTests: XCTestCase {
    private typealias P = ThemedEnabledStatePolicy

    func testEnabledNeverDimmedEvenInHighContrast() {
        XCTAssertEqual(P.opacity(enabled: true, highContrast: false), 1)
        XCTAssertEqual(P.opacity(enabled: true, highContrast: true), 1)
        XCTAssertEqual(
            P.opacity(
                enabled: true, highContrast: true,
                explicitDisabledAlpha: 0.2), 1)
        XCTAssertEqual(P.sliderAlpha(enabled: true, highContrast: true), 1)
    }

    func testDisabledAlphaResolvesHighContrast() {
        // Android LookTokenAndControlContractTest numbers.
        XCTAssertEqual(P.opacity(enabled: false, highContrast: false), 0.45)
        XCTAssertEqual(P.opacity(enabled: false, highContrast: true), 0.65)
        XCTAssertEqual(P.sliderAlpha(enabled: false, highContrast: false), 0.45)
        XCTAssertEqual(P.sliderAlpha(enabled: false, highContrast: true), 0.65)
        XCTAssertEqual(P.resolveDisabledAlpha(highContrast: true), 0.65)
    }

    func testExplicitAlphaWinsAndIsSanitised() {
        XCTAssertEqual(
            P.opacity(
                enabled: false, highContrast: true,
                explicitDisabledAlpha: 0.3), 0.3)
        XCTAssertEqual(
            P.opacity(
                enabled: false, highContrast: false,
                explicitDisabledAlpha: 1.4), 1)
        XCTAssertEqual(
            P.opacity(
                enabled: false, highContrast: false,
                explicitDisabledAlpha: -0.2), 0)
        for bad in [Double.nan, .infinity, -.infinity] {
            XCTAssertEqual(
                P.opacity(
                    enabled: false, highContrast: true,
                    explicitDisabledAlpha: bad), 0.65)
        }
    }

    func testSegmentedTabGelDisabledRaisesInHighContrast() {
        let standard = P.segmentedTabGelDisabled(highContrast: false)
        XCTAssertEqual(standard.blendAlpha, 0.45)
        XCTAssertEqual(standard.minContrastRatio, 3.0)
        let hc = P.segmentedTabGelDisabled(highContrast: true)
        XCTAssertEqual(hc.blendAlpha, 0.65)
        XCTAssertEqual(hc.minContrastRatio, 4.5)
    }
}

final class ThemedHudChipBackgroundPolicyTests: XCTestCase {
    private typealias P = ThemedHudChipBackgroundPolicy
    private typealias C =
        ThemedClickableSurfaceDisabledPolicy.SurfaceColor

    private func bg(
        treatment: SurfaceTreatment? = nil,
        chrome: NavChrome = .topPivot,
        active: Bool = false,
        enabled: Bool = true,
        glass: Bool = true,
        host: Bool = false,
        cap: Bool = false,
        inactiveAlpha: Double = 0.8
    ) -> C {
        P.background(
            surfaceTreatment: treatment,
            navChrome: chrome,
            isActive: active,
            enabled: enabled,
            glassEnabled: glass,
            inFrostedBackdropHost: host,
            activeBase: C(rgb: .white, alpha: 1),
            hudDisabledContainer: LinkpointRGB(
                red: 0.2, green: 0.2, blue: 0.2),
            isCapCard: cap,
            schemeBackground: .black,
            chipInactiveContainer: LinkpointRGB(
                red: 0.5, green: 0.5, blue: 0.5),
            hudChipInactiveAlpha: inactiveAlpha)
    }

    func testShaderBackdropIsTransparent() {
        XCTAssertEqual(
            bg(treatment: .frosted), .transparent)
        XCTAssertEqual(
            bg(chrome: .frutigerAero, enabled: false),
            .transparent)
        XCTAssertEqual(
            bg(chrome: .macAqua, active: true,
               enabled: false),
            .transparent)
    }

    func testDisabledFallbackIsOpaqueTokenNotFade() {
        // Android 086d66bb: glass off / frosted host.
        for result in [
            bg(treatment: .frosted, enabled: false,
               glass: false),
            bg(treatment: .frosted, enabled: false,
               host: true),
            bg(chrome: .macAqua, enabled: false),
        ] {
            XCTAssertEqual(result.alpha, 1)
            XCTAssertEqual(
                result.rgb,
                LinkpointRGB(red: 0.2, green: 0.2, blue: 0.2))
            XCTAssertNotEqual(result.alpha, 0.8 * 0.38)
        }
    }

    func testEnabledArms() {
        XCTAssertEqual(bg(active: true).rgb, .white)
        XCTAssertEqual(bg(cap: true).rgb, .black)
        XCTAssertEqual(bg(cap: true).alpha, 0.8)
        XCTAssertEqual(
            bg().rgb,
            LinkpointRGB(red: 0.5, green: 0.5, blue: 0.5))
        XCTAssertEqual(bg(inactiveAlpha: .nan).alpha, 0)
        XCTAssertEqual(bg(inactiveAlpha: 2).alpha, 1)
    }
}

// Session 2030: Liquid Glass chrome HC envelope
// collapse (Android a4ac5b2a).
final class LiquidGlassChromeContrastPolicyTests:
    XCTestCase {
    private typealias P = LiquidGlassChromeContrastPolicy

    private func grey(_ v: Double) -> LinkpointRGB {
        LinkpointRGB(red: v, green: v, blue: v)
    }

    func testFloors() {
        XCTAssertEqual(P.textFloor(highContrast: true), 7.0)
        XCTAssertEqual(P.chromeFloor(highContrast: true), 4.5)
        XCTAssertEqual(P.textFloor(highContrast: false), 4.5)
        XCTAssertEqual(P.chromeFloor(highContrast: false), 3.0)
    }

    func testHighContrastEnvelopeCollapsesToOpaqueBase() {
        let base = grey(0.12)
        XCTAssertEqual(
            P.envelope(
                surfaceContainerHigh: base,
                hostEnvelope: [.white, .black, grey(0.5)],
                highContrast: true),
            [base])
    }

    func testStandardEnvelopeIsBaseThenHostOrder() {
        let base = grey(0.12)
        XCTAssertEqual(
            P.envelope(
                surfaceContainerHigh: base,
                hostEnvelope: [grey(0.3), grey(0.2)],
                highContrast: false),
            [base, grey(0.3), grey(0.2)])
        // Empty host envelope still yields the opaque
        // base: ensures never pass vacuously.
        XCTAssertEqual(
            P.envelope(
                surfaceContainerHigh: base,
                hostEnvelope: [], highContrast: false),
            [base])
    }

    func testHighContrastResolveMeetsFloorsDespiteHostileEnvelope() {
        let base = grey(0.12)
        let tokens = P.resolve(
            onSurface: grey(0.55),
            onSurfaceVariant: grey(0.5),
            primary: LinkpointRGB(
                red: 0.3, green: 0.45, blue: 0.8),
            outlineVariant: grey(0.4),
            surfaceContainerHigh: base,
            primaryContainer: grey(0.2),
            hostEnvelope: [.white, .black],
            highContrast: true)
        for fg in [tokens.foreground,
                   tokens.secondaryForeground,
                   tokens.accentForeground] {
            XCTAssertGreaterThanOrEqual(
                ColorContrast.contrastRatio(fg, base),
                7.0 - 0.001)
        }
        XCTAssertGreaterThanOrEqual(
            ColorContrast.contrastRatio(
                tokens.rimBorder, base),
            4.5 - 0.001)
        XCTAssertGreaterThanOrEqual(
            ColorContrast.contrastRatio(
                tokens.activePillBorder, grey(0.2)),
            4.5 - 0.001)
    }

    func testStandardResolveMeetsAaFloorsOnBase() {
        let base = grey(0.12)
        let tokens = P.resolve(
            onSurface: grey(0.55),
            onSurfaceVariant: grey(0.5),
            primary: grey(0.6),
            outlineVariant: grey(0.4),
            surfaceContainerHigh: base,
            primaryContainer: grey(0.2),
            hostEnvelope: [],
            highContrast: false)
        XCTAssertGreaterThanOrEqual(
            ColorContrast.contrastRatio(
                tokens.foreground, base), 4.5 - 0.001)
        XCTAssertGreaterThanOrEqual(
            ColorContrast.contrastRatio(
                tokens.rimBorder, base), 3.0 - 0.001)
    }

    // Session 2043: Frutiger Aero control gloss gate
    // (Android e56655cb).
    private func aeroScheme2043() -> LinkpointScheme {
        let black = LinkpointRGB.black
        let white = LinkpointRGB.white
        return LinkpointScheme(
            primary: black, onPrimary: white,
            primaryContainer: white,
            onPrimaryContainer: black,
            inversePrimary: white, secondary: black,
            onSecondary: white, secondaryContainer: white,
            onSecondaryContainer: black, tertiary: black,
            onTertiary: white, tertiaryContainer: white,
            onTertiaryContainer: black, background: white,
            onBackground: black, surface: white,
            onSurface: black, surfaceVariant: white,
            onSurfaceVariant: black, surfaceTint: black,
            inverseSurface: black, inverseOnSurface: white,
            error: black, onError: white,
            errorContainer: white, onErrorContainer: black,
            outline: black, outlineVariant: black,
            scrim: black, surfaceBright: white,
            surfaceDim: white, surfaceContainerLowest: white,
            surfaceContainerLow: white,
            surfaceContainer: white,
            surfaceContainerHigh: white,
            surfaceContainerHighest: white)
    }

    func testFrutigerAeroGlossGate2043() {
        typealias P = FrutigerAeroControlPolicy
        XCTAssertTrue(P.useGloss(
            surfaceTreatment: .gloss, highContrast: false,
            glassEnabled: true))
        XCTAssertFalse(P.useGloss(
            surfaceTreatment: .gloss, highContrast: true,
            glassEnabled: true))
        XCTAssertFalse(P.useGloss(
            surfaceTreatment: .gloss, highContrast: false,
            glassEnabled: false))
        XCTAssertFalse(P.useGloss(
            surfaceTreatment: .frosted, highContrast: false,
            glassEnabled: true))
        XCTAssertFalse(P.useGloss(
            surfaceTreatment: nil, highContrast: false,
            glassEnabled: true))
        XCTAssertEqual(P.chromeFloor(highContrast: true), 4.5)
        XCTAssertEqual(P.chromeFloor(highContrast: false), 3.0)
        XCTAssertEqual(P.textFloor(highContrast: true), 7.0)
        XCTAssertEqual(P.textFloor(highContrast: false), 4.5)
    }

    func testFrutigerAeroUncheckedAlphas2043() {
        typealias P = FrutigerAeroControlPolicy
        let scheme = aeroScheme2043()
        let grey = LinkpointRGB(
            red: 0.5, green: 0.5, blue: 0.5)
        let sw = P.switchColors(
            surfaceTreatment: .gloss, highContrast: false,
            glassEnabled: true, scheme: scheme,
            specularHighlight: .white, controlBorder: grey,
            controlThumbOn: .white, controlThumbOff: grey,
            checked: false)
        XCTAssertTrue(sw.useGloss)
        XCTAssertEqual(sw.trackTint.alpha, 0.78)
        let cb = P.checkboxColors(
            surfaceTreatment: .gloss, highContrast: false,
            glassEnabled: true, scheme: scheme,
            specularHighlight: .white, controlBorder: grey,
            checked: false)
        XCTAssertEqual(cb.boxTint.alpha, 0.72)
        let ra = P.radioColors(
            surfaceTreatment: .gloss, highContrast: false,
            glassEnabled: true, scheme: scheme,
            specularHighlight: .white, controlBorder: grey,
            selected: false)
        XCTAssertEqual(ra.ringTint.alpha, 0.75)
        // Checked and HC arms are fully opaque.
        let on = P.switchColors(
            surfaceTreatment: .gloss, highContrast: false,
            glassEnabled: true, scheme: scheme,
            specularHighlight: .white, controlBorder: grey,
            controlThumbOn: .white, controlThumbOff: grey,
            checked: true)
        XCTAssertEqual(on.trackTint.alpha, 1)
        XCTAssertEqual(on.trackTint.color, scheme.primary)
        let hc = P.checkboxColors(
            surfaceTreatment: .gloss, highContrast: true,
            glassEnabled: true, scheme: scheme,
            specularHighlight: .white, controlBorder: grey,
            checked: false)
        XCTAssertFalse(hc.useGloss)
        XCTAssertEqual(hc.boxTint.alpha, 1)
    }

    func testFrutigerAeroCalibratedFills2043() {
        typealias P = FrutigerAeroControlPolicy
        let scheme = aeroScheme2043()
        let grey = LinkpointRGB(
            red: 0.5, green: 0.5, blue: 0.5)
        // No gloss: thumb bottom is the top fill verbatim.
        let flat = P.switchColors(
            surfaceTreatment: .gloss, highContrast: true,
            glassEnabled: true, scheme: scheme,
            specularHighlight: .white, controlBorder: grey,
            controlThumbOn: .white, controlThumbOff: grey,
            checked: true)
        XCTAssertEqual(
            flat.thumbBottomFill, flat.thumbTopFill)
        XCTAssertGreaterThanOrEqual(
            ColorContrast.contrastRatio(
                flat.thumbTopFill, scheme.primary),
            4.5 - 0.001)
        XCTAssertGreaterThanOrEqual(
            ColorContrast.contrastRatio(
                flat.trackBorder, scheme.primary),
            4.5 - 0.001)
        // HC check tint meets the 7.0 text floor on the
        // primary base and its peak-glossed surface.
        let cb = P.checkboxColors(
            surfaceTreatment: .gloss, highContrast: true,
            glassEnabled: true, scheme: scheme,
            specularHighlight: .white, controlBorder: grey,
            checked: true)
        let glossed = ColorContrast
            .aeroGlossCompositedSurface(
                base: scheme.primary, highlight: .white)
        XCTAssertGreaterThanOrEqual(
            ColorContrast.contrastRatio(
                cb.checkTint, scheme.primary), 7.0 - 0.001)
        XCTAssertGreaterThanOrEqual(
            ColorContrast.contrastRatio(
                cb.checkTint, glossed), 7.0 - 0.001)
    }

    func testFeedbackCardChromeBrutalistTokens() {
        // Session 2050 (Android f369bfd3).
        typealias P = FeedbackCardChromePolicy
        let accent = LinkpointRGB(
            red: 0.8, green: 0.2, blue: 0.2)
        let outline = LinkpointRGB(
            red: 0.5, green: 0.5, blue: 0.5)
        let lowest = LinkpointRGB(
            red: 1, green: 1, blue: 1)
        let container = LinkpointRGB(
            red: 0.95, green: 0.9, blue: 0.9)
        let card = LinkpointRGB(
            red: 0.97, green: 0.97, blue: 0.97)
        let panel = LinkpointRGB(
            red: 0.93, green: 0.93, blue: 0.93)
        for highContrast in [false, true] {
            let chrome = P.resolve(
                isBrutalist: true, accent: accent,
                outlineVariant: outline,
                surfaceContainerLowest: lowest,
                containerColor: container,
                cardSurface: card,
                cardContrastSurface: card,
                panelSurface: panel,
                controlBorderWidthPt: highContrast ? 2 : 1,
                highContrast: highContrast,
                uppercaseLabels: true,
                headerLetterSpacing: 1.2,
                cardBorderPresent: true)
            let chromeFloor = highContrast ? 4.5 : 3.0
            let textFloor = highContrast ? 7.0 : 4.5
            XCTAssertEqual(
                chrome.border?.widthPt,
                highContrast ? 2 : 1)
            XCTAssertEqual(chrome.border?.alpha, 1)
            XCTAssertEqual(chrome.iconBoxAlpha, 1)
            XCTAssertEqual(chrome.iconBoxContainer, lowest)
            XCTAssertEqual(
                chrome.iconBoxBorder?.widthPt,
                highContrast ? 2 : 1)
            XCTAssertEqual(chrome.iconBoxBorder?.alpha, 1)
            XCTAssertEqual(chrome.iconTintAlpha, 1)
            if let border = chrome.border {
                XCTAssertGreaterThanOrEqual(
                    ColorContrast.contrastRatio(
                        border.color, container),
                    chromeFloor - 0.001)
            } else {
                XCTFail("Brutalist border must exist")
            }
            if let iconBorder = chrome.iconBoxBorder {
                XCTAssertGreaterThanOrEqual(
                    ColorContrast.contrastRatio(
                        iconBorder.color, lowest),
                    chromeFloor - 0.001)
            } else {
                XCTFail("Brutalist icon border must exist")
            }
            XCTAssertGreaterThanOrEqual(
                ColorContrast.contrastRatio(
                    chrome.iconTint, lowest),
                textFloor - 0.001)
            XCTAssertTrue(chrome.headerUsesMono)
            XCTAssertEqual(chrome.headerLetterSpacing, 1.2)
            XCTAssertTrue(chrome.headerUppercase)
            XCTAssertEqual(
                P.formatTitle(
                    "Region Offline", chrome: chrome,
                    locale: Locale(identifier: "en_US")),
                "REGION OFFLINE")
        }
        // Transparent accent falls back to outline;
        // inactive cards border in outline variant.
        let fallback = P.resolve(
            isBrutalist: true, accent: accent,
            accentAlpha: 0, isActive: false,
            outlineVariant: outline,
            surfaceContainerLowest: lowest,
            cardSurface: card, cardContrastSurface: card,
            panelSurface: panel, controlBorderWidthPt: 1,
            highContrast: false, uppercaseLabels: false,
            headerLetterSpacing: 0, cardBorderPresent: true)
        XCTAssertFalse(fallback.headerUppercase)
        XCTAssertEqual(
            P.formatTitle(
                "Region Offline", chrome: fallback,
                locale: Locale(identifier: "en_US")),
            "Region Offline")
        XCTAssertGreaterThanOrEqual(
            ColorContrast.contrastRatio(
                fallback.iconTint, lowest), 4.5 - 0.001)
    }

    func testFeedbackCardChromeNonBrutalistTokens() {
        typealias P = FeedbackCardChromePolicy
        let accent = LinkpointRGB(
            red: 0.2, green: 0.4, blue: 0.9)
        let outline = LinkpointRGB(
            red: 0.5, green: 0.5, blue: 0.5)
        let lowest = LinkpointRGB(
            red: 1, green: 1, blue: 1)
        let card = LinkpointRGB(
            red: 0.97, green: 0.97, blue: 0.97)
        let panel = LinkpointRGB(
            red: 0.93, green: 0.93, blue: 0.93)
        func resolve(
            cardBorderPresent: Bool,
            requireCardBorder: Bool = true
        ) -> P.Chrome {
            P.resolve(
                isBrutalist: false, accent: accent,
                outlineVariant: outline,
                surfaceContainerLowest: lowest,
                cardSurface: card,
                cardContrastSurface: card,
                panelSurface: panel,
                controlBorderWidthPt: 1,
                highContrast: false,
                uppercaseLabels: true,
                headerLetterSpacing: 1.2,
                cardBorderPresent: cardBorderPresent,
                requireCardBorder: requireCardBorder,
                nonBrutalistBorderColor: accent,
                nonBrutalistBorderAlpha: 0.45,
                nonBrutalistBorderWidthPt: 0.5)
        }
        let chrome = resolve(cardBorderPresent: true)
        XCTAssertEqual(chrome.iconBoxContainer, accent)
        XCTAssertEqual(chrome.iconBoxAlpha, 0.14)
        XCTAssertNil(chrome.iconBoxBorder)
        XCTAssertEqual(chrome.iconTint, accent)
        XCTAssertFalse(chrome.headerUsesMono)
        XCTAssertNil(chrome.headerLetterSpacing)
        XCTAssertFalse(chrome.headerUppercase)
        // Caller alpha preserved, width floored at the
        // control width.
        XCTAssertEqual(chrome.border?.alpha, 0.45)
        XCTAssertEqual(chrome.border?.widthPt, 1)
        // Required border + borderless look: no border.
        XCTAssertNil(
            resolve(cardBorderPresent: false).border)
        // Not required: border drawn anyway.
        XCTAssertNotNil(resolve(
            cardBorderPresent: false,
            requireCardBorder: false).border)
    }

    func testBrutalistRadialHudShapes() {
        // Session 2051 (Android 34585a59).
        typealias P = BrutalistRadialHudPolicy
        // Either Brutalist arm alone takes the button
        // shape (rectangle) for both rings.
        for (nav, profile) in [
            (true, false), (false, true), (true, true),
        ] {
            XCTAssertTrue(P.joystickCaptureUsesButtonShape(
                radialHudIsCyberpunkOctagon: false,
                navChromeIsBrutalist: nav,
                chromeProfileIsBrutalist: profile))
            XCTAssertTrue(P.pieSliceFocusUsesButtonShape(
                navChromeIsPipBoy: false,
                radialHudIsCyberpunkOctagon: false,
                navChromeIsBrutalist: nav,
                chromeProfileIsBrutalist: profile))
        }
        // Cyberpunk octagon keeps the button shape;
        // Pip-Boy only for pie slices, not joystick.
        XCTAssertTrue(P.joystickCaptureUsesButtonShape(
            radialHudIsCyberpunkOctagon: true,
            navChromeIsBrutalist: false,
            chromeProfileIsBrutalist: false))
        XCTAssertFalse(P.joystickCaptureUsesButtonShape(
            radialHudIsCyberpunkOctagon: false,
            navChromeIsBrutalist: false,
            chromeProfileIsBrutalist: false))
        XCTAssertTrue(P.pieSliceFocusUsesButtonShape(
            navChromeIsPipBoy: true,
            radialHudIsCyberpunkOctagon: false,
            navChromeIsBrutalist: false,
            chromeProfileIsBrutalist: false))
        // Stargate / polished / glass packs: circle.
        XCTAssertFalse(P.pieSliceFocusUsesButtonShape(
            navChromeIsPipBoy: false,
            radialHudIsCyberpunkOctagon: false,
            navChromeIsBrutalist: false,
            chromeProfileIsBrutalist: false))
    }

    func testBrutalistRadialHudJoystickAlphas() {
        typealias P = BrutalistRadialHudPolicy
        // Opaque HUD surface: base + idle knob opaque,
        // idle and pressed alike.
        for pressed in [false, true] {
            XCTAssertEqual(P.joystickBaseFillAlpha(
                opaqueBaseFill: false,
                hudOverlaySurfaceAlpha: 1,
                isPressed: pressed), 1)
        }
        XCTAssertEqual(P.joystickIdleKnobFillAlpha(
            hudOverlaySurfaceAlpha: 1), 1)
        XCTAssertEqual(P.joystickIdleKnobFillAlpha(
            hudOverlaySurfaceAlpha: 0.5,
            opaqueFallback: true), 1)
        // Caller-forced opaque base wins on its own.
        XCTAssertEqual(P.joystickBaseFillAlpha(
            opaqueBaseFill: true,
            hudOverlaySurfaceAlpha: 0.5,
            isPressed: false), 1)
        // Non-Brutalist packs preserve legacy alphas.
        XCTAssertEqual(P.joystickBaseFillAlpha(
            opaqueBaseFill: false,
            hudOverlaySurfaceAlpha: 0.5,
            isPressed: false), 0.80)
        XCTAssertEqual(P.joystickBaseFillAlpha(
            opaqueBaseFill: false,
            hudOverlaySurfaceAlpha: 0.5,
            isPressed: true), 0.88)
        XCTAssertEqual(P.joystickIdleKnobFillAlpha(
            hudOverlaySurfaceAlpha: 0.5), 0.94)
        // Non-finite token is not opaque (Kotlin >=).
        XCTAssertFalse(P.hasOpaqueHudSurface(
            hudOverlaySurfaceAlpha: .nan))
        XCTAssertEqual(P.joystickIdleKnobFillAlpha(
            hudOverlaySurfaceAlpha: .nan), 0.94)
    }

    func testBrutalistRadialHudPieStrokes() {
        typealias P = BrutalistRadialHudPolicy
        XCTAssertTrue(P.pieUsesOpaqueHudBorders(
            isBrutalist: true, isFrostedSurface: true,
            hudOverlayBorderAlpha: 0.2))
        XCTAssertTrue(P.pieUsesOpaqueHudBorders(
            isBrutalist: false, isFrostedSurface: false,
            hudOverlayBorderAlpha: 1))
        XCTAssertFalse(P.pieUsesOpaqueHudBorders(
            isBrutalist: false, isFrostedSurface: true,
            hudOverlayBorderAlpha: 1))
        XCTAssertFalse(P.pieUsesOpaqueHudBorders(
            isBrutalist: false, isFrostedSurface: false,
            hudOverlayBorderAlpha: 0.5))
        XCTAssertEqual(P.pieActiveStroke(
            useOpaqueHudBorders: true),
            .opaqueCalibrated)
        XCTAssertEqual(P.pieActiveStroke(
            useOpaqueHudBorders: false),
            .subtle(alpha: 0.28))
        // Frosted inactive stroke wins over opaque.
        XCTAssertEqual(P.pieInactiveStroke(
            useFrostedGlass: true,
            useOpaqueHudBorders: true),
            .frostedCalibrated)
        XCTAssertEqual(P.pieInactiveStroke(
            useFrostedGlass: false,
            useOpaqueHudBorders: true),
            .opaqueCalibrated)
        XCTAssertEqual(P.pieInactiveStroke(
            useFrostedGlass: false,
            useOpaqueHudBorders: false),
            .subtle(alpha: 0.16))
        XCTAssertTrue(
            P.pieStrokeNeedsHighContrastRecalibration(
                effectiveHighContrast: true,
                lookHighContrast: false))
        XCTAssertFalse(
            P.pieStrokeNeedsHighContrastRecalibration(
                effectiveHighContrast: true,
                lookHighContrast: true))
        XCTAssertFalse(
            P.pieStrokeNeedsHighContrastRecalibration(
                effectiveHighContrast: false,
                lookHighContrast: false))
        XCTAssertEqual(P.pieInactiveFillAlpha(
            isFrostedSurface: true, glassEnabled: false,
            hudOverlaySurfaceAlpha: 0.5), 1)
        XCTAssertEqual(P.pieInactiveFillAlpha(
            isFrostedSurface: true, glassEnabled: true,
            hudOverlaySurfaceAlpha: 0.5), 0.5)
        XCTAssertEqual(P.pieInactiveFillAlpha(
            isFrostedSurface: false, glassEnabled: true,
            hudOverlaySurfaceAlpha: .nan), 0)
    }
}

// MARK: - Mirror cycle 1136: HC overlay borders

final class Cycle1136HighContrastOverlayBorderTests: XCTestCase {
    func testTooltipBorderScalesInHighContrastEveryCard() {
        // Android 375c8595 vectors: standard 1 (tonal 0),
        // high contrast controlBorderWidth 2 for tonal
        // and non-tonal alike.
        for card in CardStyle.allCases {
            XCTAssertEqual(
                HighContrastOverlayBorderPolicy
                    .tooltipBorderWidthPt(
                        card: card, highContrast: false,
                        controlBorderWidthPt: 1
                    ),
                card == .tonal ? 0 : 1
            )
            XCTAssertEqual(
                HighContrastOverlayBorderPolicy
                    .tooltipBorderWidthPt(
                        card: card, highContrast: true,
                        controlBorderWidthPt: 2
                    ),
                2
            )
        }
        XCTAssertEqual(
            HighContrastOverlayBorderPolicy
                .tooltipBorderWidthPt(
                    card: .soft, highContrast: true,
                    controlBorderWidthPt: .nan
                ),
            2
        )
    }

    func testFloaterBorderArmOrderAndHighContrastFloor() {
        func floater(
            _ width: Double, sweep: Bool = false,
            chamfer: Bool = false, borderless: Bool = false,
            hc: Bool = false
        ) -> Double {
            HighContrastOverlayBorderPolicy
                .floaterBorderWidthPt(
                    windowChromeBorderWidthPt: width,
                    isSweepDesk: sweep,
                    isChamferFrame: chamfer,
                    isBorderlessTonal: borderless,
                    highContrast: hc
                )
        }
        XCTAssertEqual(floater(1), 1)
        XCTAssertEqual(floater(0.5), 1)
        XCTAssertEqual(floater(1, hc: true), 2)
        XCTAssertEqual(floater(3, hc: true), 3)
        XCTAssertEqual(floater(0, sweep: true, hc: true), 0)
        XCTAssertEqual(floater(1, chamfer: true, hc: true), 1.25)
        XCTAssertEqual(
            floater(2, borderless: true, hc: true), 0
        )
        XCTAssertEqual(floater(.infinity, hc: true), 2)
    }

    func testRoundedSliderStrokeAndGeometry() {
        XCTAssertEqual(
            HighContrastOverlayBorderPolicy
                .roundedSliderTrackStrokeWidthPt(
                    highContrast: false,
                    controlBorderWidthPt: 1
                ),
            1
        )
        XCTAssertEqual(
            HighContrastOverlayBorderPolicy
                .roundedSliderTrackStrokeWidthPt(
                    highContrast: true,
                    controlBorderWidthPt: 2
                ),
            2
        )
        let geo = HighContrastOverlayBorderPolicy
            .roundedSliderStrokeGeometry(
                trackWidthPt: 100, trackHeightPt: 8,
                cornerRadiusPt: 4, highContrast: true,
                controlBorderWidthPt: 2
            )
        XCTAssertEqual(geo.strokeWidthPt, 2)
        XCTAssertEqual(geo.insetPt, 1)
        XCTAssertEqual(geo.innerWidthPt, 98)
        XCTAssertEqual(geo.innerHeightPt, 6)
        XCTAssertEqual(geo.cornerRadiusPt, 3)
        XCTAssertTrue(geo.isVisible)
        let clamped = HighContrastOverlayBorderPolicy
            .roundedSliderStrokeGeometry(
                trackWidthPt: 100, trackHeightPt: 1.5,
                cornerRadiusPt: 0.5, highContrast: true,
                controlBorderWidthPt: 2
            )
        XCTAssertEqual(clamped.strokeWidthPt, 1.5)
        XCTAssertEqual(clamped.innerHeightPt, 0)
        XCTAssertEqual(clamped.cornerRadiusPt, 0)
        let empty = HighContrastOverlayBorderPolicy
            .roundedSliderStrokeGeometry(
                trackWidthPt: 0, trackHeightPt: 8,
                cornerRadiusPt: 4, highContrast: false,
                controlBorderWidthPt: 1
            )
        XCTAssertFalse(empty.isVisible)
    }
}

// MARK: - Session 2053: tonal border suppression

final class Session2053TonalBorderSuppressionTests: XCTestCase {
    private typealias Policy = TonalSurfaceBorderSuppressionPolicy

    func testTonalPredicateArmOrder() {
        // Android 3005a24c vectors: tonal + default +
        // routing + standard contrast suppresses an
        // absent or solid caller border.
        for border in [Policy.CallerBorder.none, .solid] {
            XCTAssertTrue(Policy.shouldSuppressTonalSurfaceBorder(
                card: .tonal, highContrast: false,
                useDefaultBorder: true, callerBorder: border
            ))
        }
        // Every opt-out preserves the border.
        XCTAssertFalse(Policy.shouldSuppressTonalSurfaceBorder(
            card: .tonal, highContrast: true,
            useDefaultBorder: true, callerBorder: .solid
        ))
        XCTAssertFalse(Policy.shouldSuppressTonalSurfaceBorder(
            card: .tonal, highContrast: false,
            useDefaultBorder: false, callerBorder: .solid
        ))
        XCTAssertFalse(Policy.shouldSuppressTonalSurfaceBorder(
            card: .tonal, highContrast: false,
            useDefaultBorder: true,
            allowRuleBorderRouting: false,
            callerBorder: .solid
        ))
        XCTAssertFalse(Policy.shouldSuppressTonalSurfaceBorder(
            card: .tonal, highContrast: false,
            useDefaultBorder: true,
            callerBorder: .nonSolidBrush
        ))
        for card in CardStyle.allCases where card != .tonal {
            XCTAssertFalse(Policy.shouldSuppressTonalSurfaceBorder(
                card: card, highContrast: false,
                useDefaultBorder: true, callerBorder: .solid
            ))
        }
    }

    func testRoleRoutingAndViewportOverlay() {
        for role in [Policy.SurfaceRole.card, .tile, .badge, .panel] {
            XCTAssertTrue(Policy.tonalArmSuppresses(
                role: role, card: .tonal,
                highContrast: false, useDefaultBorder: true,
                callerBorder: .solid
            ))
            XCTAssertFalse(Policy.tonalArmSuppresses(
                role: role, card: .tonal,
                highContrast: true, useDefaultBorder: true,
                callerBorder: .solid
            ))
        }
        XCTAssertFalse(Policy.tonalArmSuppresses(
            role: .viewportOverlay, card: .tonal,
            highContrast: false, useDefaultBorder: true,
            callerBorder: .solid
        ))
    }

    func testEffectiveCallerBorderWidth() {
        XCTAssertEqual(Policy.effectiveCallerBorderWidthPt(
            role: .card, card: .tonal, highContrast: false,
            useDefaultBorder: true, callerBorder: .solid,
            callerBorderWidthPt: 1
        ), 0)
        XCTAssertEqual(Policy.effectiveCallerBorderWidthPt(
            role: .viewportOverlay, card: .tonal,
            highContrast: false, useDefaultBorder: true,
            callerBorder: .solid, callerBorderWidthPt: 1
        ), 1)
        XCTAssertEqual(Policy.effectiveCallerBorderWidthPt(
            role: .panel, card: .tonal, highContrast: true,
            useDefaultBorder: true, callerBorder: .solid,
            callerBorderWidthPt: 2
        ), 2)
        XCTAssertEqual(Policy.effectiveCallerBorderWidthPt(
            role: .badge, card: .soft, highContrast: false,
            useDefaultBorder: true,
            callerBorder: .nonSolidBrush,
            callerBorderWidthPt: .nan
        ), 0)
        XCTAssertEqual(Policy.effectiveCallerBorderWidthPt(
            role: .tile, card: .soft, highContrast: false,
            useDefaultBorder: true, callerBorder: .solid,
            callerBorderWidthPt: -3
        ), 0)
    }

    func testCycle1137TonalDirectControlBorder() {
        typealias P = TonalDirectControlBorderPolicy
        XCTAssertTrue(P.isBorderlessTonal(
            card: .tonal, highContrast: false))
        XCTAssertFalse(P.isBorderlessTonal(
            card: .tonal, highContrast: true))
        XCTAssertNil(P.directControlBorderWidthPt(
            card: .tonal, highContrast: false,
            standardWidthPt: 1))
        XCTAssertEqual(P.directControlBorderWidthPt(
            card: .tonal, highContrast: true,
            standardWidthPt: 2), 2)
        XCTAssertNil(P.directControlBorderWidthPt(
            card: .box, highContrast: true,
            standardWidthPt: 2, isSharpBevel: true))
        XCTAssertEqual(P.inlineTextFieldBorderWidthPt(
            card: .tonal, highContrast: false,
            explicitWidthPt: 1.5, standardWidthPt: 1), 1.5)
        XCTAssertNil(P.inlineTextFieldBorderWidthPt(
            card: .tonal, highContrast: false,
            explicitWidthPt: nil, standardWidthPt: 1))
        XCTAssertEqual(P.inlineTextFieldBorderWidthPt(
            card: .tonal, highContrast: true,
            explicitWidthPt: nil, standardWidthPt: 2), 2)
        let expanded = P.dropdownSelectorStyle(
            expanded: true, enabled: true, card: .tonal,
            highContrast: false)
        XCTAssertEqual(expanded.container, .secondaryContainer)
        XCTAssertEqual(
            expanded.primaryContent, .onSecondaryContainer)
        XCTAssertFalse(expanded.showsBorder)
        let disabled = P.dropdownSelectorStyle(
            expanded: true, enabled: false, card: .tonal,
            highContrast: false)
        XCTAssertEqual(
            disabled.primaryContent, .onSurfaceVariant)
        let sort = P.sortMenuStyle(
            expanded: false, card: .tonal,
            highContrast: false)
        XCTAssertEqual(sort.container, .surfaceContainer)
        XCTAssertEqual(sort.primaryContent, .onSurface)
        let listening = P.commandPaletteSearchStyle(
            isListening: true, card: .tonal,
            highContrast: false)
        XCTAssertEqual(
            listening.container, .secondaryContainer)
        XCTAssertFalse(P.selectedSwatchAllowRuleBorderRouting(
            isSelected: true))
        XCTAssertTrue(P.selectedSwatchAllowRuleBorderRouting(
            isSelected: false))
    }
}

final class CompactHeaderFoldPolicyTests: XCTestCase {
    private typealias P = CompactHeaderFoldPolicy

    func testSearchHeaderFoldThresholds() {
        XCTAssertTrue(P.shouldFoldSearchFilterHeaderIntoList(
            availableHeightPt: 479, effectiveFontScale: 1.0))
        XCTAssertFalse(P.shouldFoldSearchFilterHeaderIntoList(
            availableHeightPt: 480, effectiveFontScale: 1.0))
        XCTAssertTrue(P.shouldFoldSearchFilterHeaderIntoList(
            availableHeightPt: 891, effectiveFontScale: 1.5))
        XCTAssertFalse(P.shouldFoldSearchFilterHeaderIntoList(
            availableHeightPt: nil, effectiveFontScale: 1.0))
        XCTAssertTrue(P.shouldFoldSearchFilterHeaderIntoList(
            availableHeightPt: nil, effectiveFontScale: 1.5))
        XCTAssertFalse(P.shouldFoldSearchFilterHeaderIntoList(
            availableHeightPt: 891, effectiveFontScale: .nan))
        XCTAssertFalse(P.shouldFoldSearchFilterHeaderIntoList(
            availableHeightPt: 891,
            effectiveFontScale: .infinity))
    }

    func testFooterFoldAndDebugStacking() {
        XCTAssertTrue(P.shouldFoldSettingsFooterIntoList(
            availableHeightPt: 419, effectiveFontScale: 1.0))
        XCTAssertFalse(P.shouldFoldSettingsFooterIntoList(
            availableHeightPt: 420, effectiveFontScale: 1.0))
        XCTAssertTrue(P.shouldStackDebugFilterToggle(
            availableWidthPt: 360, effectiveFontScale: 1.0))
        XCTAssertFalse(P.shouldStackDebugSettingValue(
            availableWidthPt: 360, effectiveFontScale: 1.0))
        XCTAssertFalse(P.shouldStackDebugFilterToggle(
            availableWidthPt: 400, effectiveFontScale: 1.0))
        XCTAssertTrue(P.shouldStackDebugSettingValue(
            availableWidthPt: 640, effectiveFontScale: 2.0))
        XCTAssertFalse(P.shouldStackDebugFilterToggle(
            availableWidthPt: nil, effectiveFontScale: 1.0))
        XCTAssertFalse(P.shouldStackDebugSettingValue(
            availableWidthPt: 480, effectiveFontScale: .nan))
    }
}

/// Session 2058: ViewerNotice banner host adoption of
/// FeedbackCardChromePolicy (Android f369bfd3 inline
/// banner arm). Pins the host's exact resolve inputs:
/// non-Brutalist accent border at 0.45 alpha only when
/// the pack carries a card border, 0.14 icon-box fill,
/// no icon-box border, unmodified title; Brutalist
/// opaque border + icon-box border + mono header.
final class FeedbackCardBannerHostS2058Tests: XCTestCase {
    private typealias P = FeedbackCardChromePolicy

    private func resolve(
        isBrutalist: Bool, cardBorderPresent: Bool
    ) -> P.Chrome {
        P.resolve(
            isBrutalist: isBrutalist,
            accent: LinkpointRGB(red: 0.8, green: 0.1, blue: 0.1),
            isActive: true,
            outlineVariant:
                LinkpointRGB(red: 0.5, green: 0.5, blue: 0.5),
            surfaceContainerLowest:
                LinkpointRGB(red: 1, green: 1, blue: 1),
            containerColor:
                LinkpointRGB(red: 0.95, green: 0.85, blue: 0.85),
            cardSurface: LinkpointRGB(red: 1, green: 1, blue: 1),
            cardContrastSurface:
                LinkpointRGB(red: 0.9, green: 0.9, blue: 0.9),
            panelSurface:
                LinkpointRGB(red: 0.92, green: 0.92, blue: 0.92),
            controlBorderWidthPt: 1,
            highContrast: false,
            uppercaseLabels: true,
            headerLetterSpacing: 1.2,
            cardBorderPresent: cardBorderPresent,
            nonBrutalistBorderColor:
                LinkpointRGB(red: 0.8, green: 0.1, blue: 0.1),
            nonBrutalistBorderAlpha: 0.45)
    }

    func testNonBrutalistBannerChrome() {
        let chrome = resolve(
            isBrutalist: false, cardBorderPresent: true)
        XCTAssertEqual(chrome.border?.alpha, 0.45)
        XCTAssertEqual(chrome.iconBoxAlpha, 0.14)
        XCTAssertNil(chrome.iconBoxBorder)
        XCTAssertFalse(chrome.headerUsesMono)
        XCTAssertEqual(
            P.formatTitle(
                "Disconnected", chrome: chrome,
                locale: Locale(identifier: "en_US")),
            "Disconnected")
    }

    func testBorderlessPackDropsBannerBorder() {
        let chrome = resolve(
            isBrutalist: false, cardBorderPresent: false)
        XCTAssertNil(chrome.border)
    }

    func testBrutalistBannerChrome() {
        let chrome = resolve(
            isBrutalist: true, cardBorderPresent: false)
        XCTAssertEqual(chrome.border?.alpha, 1)
        XCTAssertNotNil(chrome.iconBoxBorder)
        XCTAssertEqual(chrome.iconBoxAlpha, 1)
        XCTAssertTrue(chrome.headerUsesMono)
        XCTAssertEqual(
            P.formatTitle(
                "Disconnected", chrome: chrome,
                locale: Locale(identifier: "en_US")),
            "DISCONNECTED")
    }
}

/// Session 2059: notification-card host adoption of
/// FeedbackCardChromePolicy (Android f369bfd3
/// resolveNotificationCardSurfaceStyle arm, border
/// only). Pins the host's exact resolve inputs:
/// active caution error / unread primary / history
/// outlineVariant, requireCardBorder false so a
/// borderless pack still borders, 0.5 pt history
/// width floored at the control width, Brutalist
/// inactive-accent opaque outline border.
final class FeedbackCardNotificationHostS2059Tests:
    XCTestCase
{
    private typealias P = FeedbackCardChromePolicy

    private func resolve(
        isBrutalist: Bool, accent: LinkpointRGB,
        hasActiveAccent: Bool, widthPt: Double
    ) -> P.Chrome {
        P.resolve(
            isBrutalist: isBrutalist,
            accent: accent,
            isActive: hasActiveAccent,
            outlineVariant:
                LinkpointRGB(red: 0.5, green: 0.5, blue: 0.5),
            surfaceContainerLowest:
                LinkpointRGB(red: 1, green: 1, blue: 1),
            containerColor:
                LinkpointRGB(red: 0.95, green: 0.85, blue: 0.85),
            cardSurface: LinkpointRGB(red: 1, green: 1, blue: 1),
            cardContrastSurface:
                LinkpointRGB(red: 0.9, green: 0.9, blue: 0.9),
            panelSurface:
                LinkpointRGB(red: 0.92, green: 0.92, blue: 0.92),
            controlBorderWidthPt: 1,
            highContrast: false,
            uppercaseLabels: true,
            headerLetterSpacing: 1.2,
            cardBorderPresent: false,
            requireCardBorder: false,
            nonBrutalistBorderColor: accent,
            nonBrutalistBorderAlpha: 1,
            nonBrutalistBorderWidthPt: widthPt)
    }

    func testActiveCautionAndUnreadBorders() {
        let error = LinkpointRGB(red: 0.8, green: 0.1, blue: 0.1)
        let caution = resolve(
            isBrutalist: false, accent: error,
            hasActiveAccent: true, widthPt: 1)
        XCTAssertEqual(caution.border?.alpha, 1)
        XCTAssertEqual(caution.border?.widthPt, 1)
        let primary = LinkpointRGB(red: 0.1, green: 0.2, blue: 0.8)
        let unread = resolve(
            isBrutalist: false, accent: primary,
            hasActiveAccent: true, widthPt: 1)
        XCTAssertNotNil(unread.border)
        XCTAssertEqual(unread.border?.alpha, 1)
    }

    func testHistoryBorderWidthFloorsAtControlWidth() {
        let outline = LinkpointRGB(red: 0.5, green: 0.5, blue: 0.5)
        let history = resolve(
            isBrutalist: false, accent: outline,
            hasActiveAccent: false, widthPt: 0.5)
        XCTAssertNotNil(history.border)
        XCTAssertEqual(history.border?.widthPt, 1)
    }

    func testBrutalistInactiveAccentOpaqueBorder() {
        let outline = LinkpointRGB(red: 0.5, green: 0.5, blue: 0.5)
        let chrome = resolve(
            isBrutalist: true, accent: outline,
            hasActiveAccent: false, widthPt: 0.5)
        XCTAssertEqual(chrome.border?.alpha, 1)
        XCTAssertEqual(chrome.border?.widthPt, 1)
        XCTAssertNotNil(chrome.iconBoxBorder)
    }
}


/// Session 2060: state-block host gating pins
/// (Android LinkpointStateBlock f369bfd3 arm): only
/// error is active, the feedback border applies only
/// to error/Brutalist, and the accent bar covers
/// error/offline/stale -- never empty/loading.
final class FeedbackCardStateBlockHostS2060Tests:
    XCTestCase
{
    func testOnlyErrorIsActive() {
        for kind in StateBlockKind.allCases {
            XCTAssertEqual(
                LinkpointStateBlockChromePolicy
                    .isActive(kind: kind),
                kind == .error, "\(kind)")
        }
    }

    func testFeedbackBorderGating() {
        for kind in StateBlockKind.allCases {
            XCTAssertEqual(
                LinkpointStateBlockChromePolicy
                    .feedbackBorderApplies(
                        kind: kind, isBrutalist: false),
                kind == .error, "\(kind)")
            XCTAssertTrue(
                LinkpointStateBlockChromePolicy
                    .feedbackBorderApplies(
                        kind: kind, isBrutalist: true),
                "\(kind)")
        }
    }

    func testAccentBarKinds() {
        XCTAssertTrue(LinkpointStateBlockChromePolicy
            .accentBarApplies(kind: .error))
        XCTAssertTrue(LinkpointStateBlockChromePolicy
            .accentBarApplies(kind: .offline))
        XCTAssertTrue(LinkpointStateBlockChromePolicy
            .accentBarApplies(kind: .stale))
        XCTAssertFalse(LinkpointStateBlockChromePolicy
            .accentBarApplies(kind: .empty))
        XCTAssertFalse(LinkpointStateBlockChromePolicy
            .accentBarApplies(kind: .loading))
    }
}

/// Session 2061: AsyncLoadStateView state-block
/// adoption pins -- kind mapping, retry pairing, and
/// rejection fallback (blank message / blank retry
/// label never produce a plan).
final class AsyncLoadStateBlockS2061Tests: XCTestCase {
    func testKindMapping() {
        XCTAssertEqual(
            AsyncLoadStateBlockPolicy
                .blockKind(for: .loading), .loading)
        XCTAssertEqual(
            AsyncLoadStateBlockPolicy
                .blockKind(for: .timedOut), .error)
        XCTAssertEqual(
            AsyncLoadStateBlockPolicy
                .blockKind(for: .error), .error)
        for kind in [AsyncStateKind.idle, .loaded, .empty] {
            XCTAssertNil(AsyncLoadStateBlockPolicy
                .blockKind(for: kind), "\(kind)")
        }
    }

    func testRetryOnlyOnRetryableArmsWithHandler() {
        let error = AsyncLoadStateBlockPolicy.plan(
            kind: .error, message: "Failed.",
            retryLabel: "Retry", hasRetryHandler: true,
            reduceMotion: false, sceneActive: true)
        XCTAssertEqual(error?.primaryActionLabel, "Retry")
        XCTAssertEqual(error?.kind, .error)
        let noHandler = AsyncLoadStateBlockPolicy.plan(
            kind: .timedOut, message: "Timed out.",
            retryLabel: "Retry", hasRetryHandler: false,
            reduceMotion: false, sceneActive: true)
        XCTAssertNil(noHandler?.primaryActionLabel)
        let loading = AsyncLoadStateBlockPolicy.plan(
            kind: .loading, message: "Loading.",
            retryLabel: "Retry", hasRetryHandler: true,
            reduceMotion: false, sceneActive: true)
        XCTAssertNil(loading?.primaryActionLabel)
        XCTAssertEqual(
            loading?.showsIndeterminateLoader, true)
    }

    func testBlankInputsRejectPlan() {
        XCTAssertNil(AsyncLoadStateBlockPolicy.plan(
            kind: .error, message: "  ",
            retryLabel: "Retry", hasRetryHandler: true,
            reduceMotion: false, sceneActive: true))
        XCTAssertNil(AsyncLoadStateBlockPolicy.plan(
            kind: .error, message: "Failed.",
            retryLabel: " ", hasRetryHandler: true,
            reduceMotion: false, sceneActive: true))
        XCTAssertNil(AsyncLoadStateBlockPolicy.plan(
            kind: .empty, message: "Nothing.",
            retryLabel: "Retry", hasRetryHandler: true,
            reduceMotion: false, sceneActive: true))
    }
}

final class TonalDirectControlBorderHostS2068Tests:
    XCTestCase {
    func testTonalStandardIsBorderless() {
        let policy = TonalDirectControlBorderPolicy.self
        let plan = policy.directControlHostPlan(
            card: .tonal, highContrast: false,
            standardWidthPt: 1, cornerRadiusPt: 8)
        XCTAssertNil(plan.borderWidthPt)
        XCTAssertFalse(plan.drawsBorder)
        XCTAssertEqual(plan.cornerRadiusPt, 8)
        XCTAssertFalse(plan.hitTestingEnabled)
        XCTAssertTrue(plan.voiceOverHidden)
    }

    func testHighContrastAndSharpBevelArms() {
        let policy = TonalDirectControlBorderPolicy.self
        let hc = policy.directControlHostPlan(
            card: .tonal, highContrast: true,
            standardWidthPt: 2, cornerRadiusPt: 8)
        XCTAssertEqual(hc.borderWidthPt, 2)
        XCTAssertTrue(hc.drawsBorder)
        let sharp = policy.directControlHostPlan(
            card: .soft, highContrast: true,
            standardWidthPt: 2, isSharpBevel: true,
            cornerRadiusPt: .infinity)
        XCTAssertNil(sharp.borderWidthPt)
        XCTAssertEqual(sharp.cornerRadiusPt, 0)
        let soft = policy.directControlHostPlan(
            card: .soft, highContrast: false,
            standardWidthPt: -3, cornerRadiusPt: -4)
        XCTAssertEqual(soft.borderWidthPt, 0)
        XCTAssertEqual(soft.cornerRadiusPt, 0)
    }

    func testInlineExplicitBorderWinsOnTonal() {
        let policy = TonalDirectControlBorderPolicy.self
        let explicit = policy.inlineTextFieldHostPlan(
            card: .tonal, highContrast: false,
            explicitWidthPt: 1.5,
            standardWidthPt: 1, cornerRadiusPt: 6)
        XCTAssertEqual(explicit.borderWidthPt, 1.5)
        let gated = policy.inlineTextFieldHostPlan(
            card: .tonal, highContrast: false,
            explicitWidthPt: nil,
            standardWidthPt: 1, cornerRadiusPt: 6)
        XCTAssertNil(gated.borderWidthPt)
        let hc = policy.inlineTextFieldHostPlan(
            card: .tonal, highContrast: true,
            explicitWidthPt: nil,
            standardWidthPt: 2, cornerRadiusPt: 6)
        XCTAssertEqual(hc.borderWidthPt, 2)
    }
}
