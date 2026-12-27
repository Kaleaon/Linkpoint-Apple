// AppearancePreviewTests.swift — Mirror cycle 350 (STAGED, not landed)
//
// XCTest cases for the pure helpers in `AppearancePreview.swift`
// (`LiveDesignPreviewCard.previewTitle` / `cardBorderWidth` /
// `badgeLabels`). Every expectation is pinned from the Android
// source at `d7557524` (`AppearancePicker.kt` blob `5e08c1e3…`,
// `LiveDesignPreviewCard` :273-356); the independent vectors
// script (`test-vectors/c350-ios-appearancepreview-vectors.py`)
// re-implements the same values from the Kotlin and must agree
// with this file. The SwiftUI views (`LiveDesignPreviewCard`,
// `LayoutWireframePreview` arms) are not hosted here — no Xcode
// in this sandbox; these run on the first Xcode build / Appetize
// run over the landed head.

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class AppearancePreviewTests: XCTestCase {
    private var darkInk: PaletteDef {
        // key "ink" is in the Terminal & Neon set
        // (`Theme.swift`: `PaletteDef.family`); dark, so the
        // second badge is "Dark" for non-PIP_BOY chromes.
        PaletteDef(key: "ink", name: "Ink", light: false, note: "", tokens: [:])
    }

    private var lightDay: PaletteDef {
        // Light palettes are always the Daylight family.
        PaletteDef(key: "day_test", name: "Day", light: true, note: "", tokens: [:])
    }

    private func zeroBorderLayout() -> LayoutPack {
        LayoutPack(
            key: "zero_border_test",
            name: "Zero Border",
            subtitle: "Synthetic test pack",
            navChrome: .bottomDock,
            cornerSmall: 6, cornerMedium: 10, cornerLarge: 14,
            borderWidth: 0,
            useVoidBackground: false,
            uppercaseHeaders: false,
            displayDesign: .default, bodyDesign: .default,
            spacingUnit: 8,
            headerLetterSpacing: 0.2,
            headlineWeight: .semibold
        )
    }

    // MARK: - previewTitle (AppearancePicker.kt:313-317 + SettingsThemeStyle.kt:83-84)

    func testPreviewTitlePipBoyBracketedAndUppercased() {
        // PIP_BOY brackets the title AND uppercases it
        // (`uppercaseHeaders` is true for the Pip-Boy pack).
        XCTAssertEqual(
            LiveDesignPreviewCard.previewTitle(layout: LayoutPacks.pipBoy, palette: darkInk),
            "[ PIP-BOY · INK ]"
        )
    }

    func testPreviewTitleStargateUppercasedNotBracketed() {
        // STARGATE uppercases (`uppercaseHeaders` true) but does
        // not bracket — only PIP_BOY brackets.
        XCTAssertEqual(
            LiveDesignPreviewCard.previewTitle(layout: LayoutPacks.stargate, palette: darkInk),
            "STARGATE COMMAND · INK"
        )
    }

    func testPreviewTitleLiquidGlassNotUppercased() {
        // LIQUID_GLASS keeps its case (`uppercaseHeaders` false).
        XCTAssertEqual(
            LiveDesignPreviewCard.previewTitle(layout: LayoutPacks.liquidGlass, palette: darkInk),
            "Liquid Glass · Ink"
        )
    }

    func testPreviewTitleM3NotUppercased() {
        XCTAssertEqual(
            LiveDesignPreviewCard.previewTitle(layout: LayoutPacks.m3Expressive, palette: darkInk),
            "Material 3 Expressive · Ink"
        )
    }

    // MARK: - badgeLabels (AppearancePicker.kt:336-346)

    func testBadgeLabelsPipBoyCrtOff() {
        XCTAssertEqual(
            LiveDesignPreviewCard.badgeLabels(
                layout: LayoutPacks.pipBoy, palette: darkInk, crtEffectsEnabled: false
            ),
            ["Terminal & Neon", "Canonical", "CRT OFF"]
        )
    }

    func testBadgeLabelsPipBoyCrtOn() {
        XCTAssertEqual(
            LiveDesignPreviewCard.badgeLabels(
                layout: LayoutPacks.pipBoy, palette: darkInk, crtEffectsEnabled: true
            ),
            ["Terminal & Neon", "Canonical", "CRT ON"]
        )
    }

    func testBadgeLabelsNonPipBoyDark() {
        XCTAssertEqual(
            LiveDesignPreviewCard.badgeLabels(
                layout: LayoutPacks.stargate, palette: darkInk, crtEffectsEnabled: false
            ),
            ["Terminal & Neon", "Dark"]
        )
    }

    func testBadgeLabelsNonPipBoyDaylight() {
        // A light palette is the Daylight family AND the Daylight
        // badge — both labels read "Daylight".
        XCTAssertEqual(
            LiveDesignPreviewCard.badgeLabels(
                layout: LayoutPacks.liquidGlass, palette: lightDay, crtEffectsEnabled: false
            ),
            ["Daylight", "Canonical", "Daylight"]
        )
    }

    func testBadgeLabelsCanonicalCountForEveryPack() {
        // Mirror cycle 794: canonical packs carry the extra
        // Canonical badge between family and CRT/Daylight.
        for layout in LayoutPacks.all {
            let labels = LiveDesignPreviewCard.badgeLabels(
                layout: layout, palette: darkInk, crtEffectsEnabled: false
            )
            let expected = LiveDesignPreviewCard.isCanonicalLayout(layout) ? 3 : 2
            XCTAssertEqual(
                labels.count, expected,
                "badgeLabels count for \(layout.key)"
            )
            XCTAssertEqual(
                labels.contains("Canonical"),
                LiveDesignPreviewCard.isCanonicalLayout(layout),
                "Canonical badge presence for \(layout.key)"
            )
        }
    }

    // MARK: - cardBorderWidth (AppearancePicker.kt:288)

    func testCardBorderWidthFloorsAtOne() {
        // `borderWidth.coerceAtLeast(1.dp)`: a zero-width pack
        // still draws a 1 pt border.
        XCTAssertEqual(
            LiveDesignPreviewCard.cardBorderWidth(layout: zeroBorderLayout()), 1
        )
    }

    func testCardBorderWidthKeepsPackWidth() {
        // PIP_BOY 1.5 and LIQUID_GLASS 1 are kept verbatim.
        XCTAssertEqual(
            LiveDesignPreviewCard.cardBorderWidth(layout: LayoutPacks.pipBoy), 1.5
        )
        XCTAssertEqual(
            LiveDesignPreviewCard.cardBorderWidth(layout: LayoutPacks.liquidGlass), 1
        )
    }
}

final class AppearanceStatusLabelsTests: XCTestCase {
    func testEnglishDefaultsMatchAndroid() {
        let labels = AppearanceStatusLabels()
        XCTAssertEqual(labels.mode(light: true), "Light")
        XCTAssertEqual(labels.mode(light: false), "Dark")
        XCTAssertEqual(labels.crtStatus(enabled: true), "CRT On")
        XCTAssertEqual(labels.crtStatus(enabled: false), "CRT Off")
        XCTAssertEqual(labels.crtBadge(enabled: true), "CRT ON")
        XCTAssertEqual(labels.crtBadge(enabled: false), "CRT OFF")
        XCTAssertEqual(
            labels.crtBadge(enabled: true, paused: true),
            "CRT PAUSED"
        )
        XCTAssertEqual(
            labels.glassBadge(enabled: false, paused: true),
            "GLASS PAUSED"
        )
        XCTAssertEqual(
            labels.paletteContentDescription(light: true),
            "Light palette"
        )
        XCTAssertEqual(
            labels.paletteContentDescription(light: false),
            "Dark palette"
        )
    }

    func testTypedKeys() {
        XCTAssertEqual(
            L10n.Shell.Appearance.modeLight.rawValue,
            "settings_appearance_mode_light"
        )
        XCTAssertEqual(
            L10n.Shell.Appearance.badgeGlassPaused.rawValue,
            "settings_appearance_badge_glass_paused"
        )
        XCTAssertEqual(
            L10n.Shell.Appearance.effectsPausedNote.rawValue,
            "settings_appearance_effects_paused_note"
        )
    }
}

final class LayoutPackTileChromePolicyTests: XCTestCase {
    private func whiteScheme() -> LinkpointScheme {
        LinkpointScheme(
            primary: .white,
            onPrimary: .white,
            primaryContainer: .white,
            onPrimaryContainer: .white,
            inversePrimary: .white,
            secondary: .white,
            onSecondary: .white,
            secondaryContainer: .white,
            onSecondaryContainer: .white,
            tertiary: .white,
            onTertiary: .white,
            tertiaryContainer: .white,
            onTertiaryContainer: .white,
            background: .white,
            onBackground: .white,
            surface: .white,
            onSurface: .white,
            surfaceVariant: .white,
            onSurfaceVariant: .white,
            surfaceTint: .white,
            inverseSurface: .white,
            inverseOnSurface: .white,
            error: .white,
            onError: .white,
            errorContainer: .white,
            onErrorContainer: .white,
            outline: .white,
            outlineVariant: .white,
            scrim: .white,
            surfaceBright: .white,
            surfaceDim: .white,
            surfaceContainerLowest: .white,
            surfaceContainerLow: .white,
            surfaceContainer: .white,
            surfaceContainerHigh: .white,
            surfaceContainerHighest: .white
        )
    }

    func testTileBorderWidthFollowsActiveLayout() {
        // Selected always 2, even under Metro top-pivot.
        XCTAssertEqual(
            LayoutPackTileChromePolicy.borderWidth(
                selected: true, activeLayout: LayoutPacks.metro
            ), 2
        )
        // Unselected under active Metro: 0.5 hairline.
        XCTAssertEqual(
            LayoutPackTileChromePolicy.borderWidth(
                selected: false, activeLayout: LayoutPacks.metro
            ), 0.5
        )
        // Active LCARS border 0 floors at 1; Pip-Boy 1.5 kept.
        XCTAssertEqual(
            LayoutPackTileChromePolicy.borderWidth(
                selected: false, activeLayout: LayoutPacks.lcars
            ), 1
        )
        XCTAssertEqual(
            LayoutPackTileChromePolicy.borderWidth(
                selected: false, activeLayout: LayoutPacks.pipBoy
            ), 1.5
        )
    }

    func testSubtleTintCapsAlphaAndHonoursZero() {
        var scheme = whiteScheme()
        scheme.primaryContainer = .black
        scheme.onSurface = .black
        scheme.onSurfaceVariant = .black
        scheme.primary = .black
        // Black ink over a 0.22 black tint on white stays AA,
        // so the cap itself is returned; asking for more
        // still caps at Android's 0.22.
        XCTAssertEqual(
            scheme.subtleContainerTint(tone: .primary).alpha,
            0.22, accuracy: 0.0001
        )
        XCTAssertEqual(
            scheme.subtleContainerTint(tone: .primary, alpha: 1).alpha,
            0.22, accuracy: 0.0001
        )
        XCTAssertEqual(
            scheme.subtleContainerTint(tone: .primary, alpha: 0).alpha, 0
        )
        XCTAssertEqual(
            scheme.subtleContainerTint(tone: .primary, alpha: -1).alpha, 0
        )
    }

    func testSubtleTintSearchesDownWhenAAFails() {
        // White ink on white backdrops never meets AA at any
        // tint alpha, so the 10-round search lands on 0 --
        // the tile keeps its backdrop, never unreadable ink.
        var scheme = whiteScheme()
        scheme.primaryContainer = .black
        let tint = scheme.subtleContainerTint(tone: .primary)
        XCTAssertEqual(tint.alpha, 0, accuracy: 0.001)
        XCTAssertEqual(tint.color, LinkpointRGB.black)
    }

    func testSelectedTileTintOnlyWhenSelected() {
        var scheme = whiteScheme()
        scheme.primaryContainer = .black
        scheme.onSurface = .black
        scheme.onSurfaceVariant = .black
        scheme.primary = .black
        XCTAssertNil(
            LayoutPackTileChromePolicy.selectedContainerTint(
                selected: false, scheme: scheme
            )
        )
        XCTAssertEqual(
            LayoutPackTileChromePolicy.selectedContainerTint(
                selected: true, scheme: scheme
            )?.alpha ?? -1,
            0.22, accuracy: 0.0001
        )
    }

    // Mirror cycle 1139: bevel preview-card host plan
    // (Android 348f248f, s2054 policy).
    private func bevelLayout(
        key: String, cornerMedium: CGFloat
    ) -> LayoutPack {
        LayoutPack(
            key: key,
            name: "Bevel Test",
            subtitle: "Synthetic test pack",
            navChrome: .bottomDock,
            cornerSmall: 6, cornerMedium: cornerMedium,
            cornerLarge: 14,
            borderWidth: 1,
            useVoidBackground: false,
            uppercaseHeaders: false,
            displayDesign: .default, bodyDesign: .default,
            spacingUnit: 8,
            headerLetterSpacing: 0.2,
            headlineWeight: .semibold
        )
    }

    func testPreviewCardBevelPlanSkeuomorphCycle1139() {
        let plan = LiveDesignPreviewCard
            .previewCardBevelPlan(
                layout: bevelLayout(
                    key: "skeuomorph", cornerMedium: 16
                )
            )
        XCTAssertTrue(plan.appliesBevel)
        XCTAssertEqual(plan.cornerRadiusPt, 16)
        XCTAssertTrue(plan.raised)
        XCTAssertFalse(plan.drawRim)
        XCTAssertEqual(plan.shadowElevationPt, 2)
        let sharp = LiveDesignPreviewCard
            .previewCardBevelPlan(
                layout: bevelLayout(
                    key: "skeuomorph", cornerMedium: 0
                )
            )
        XCTAssertTrue(sharp.appliesBevel)
        XCTAssertEqual(sharp.cornerRadiusPt, 0)
        XCTAssertEqual(sharp.shadowElevationPt, 0)
    }

    func testPreviewCardBevelPlanOtherChromeCycle1139() {
        for key in ["brutalist", "compact",
                    "unknown_pack"] {
            let plan = LiveDesignPreviewCard
                .previewCardBevelPlan(
                    layout: bevelLayout(
                        key: key, cornerMedium: 16
                    )
                )
            XCTAssertFalse(plan.appliesBevel, key)
            XCTAssertEqual(plan.shadowElevationPt, 0, key)
        }
    }

    // Session 2057: stargate/cyberpunk preview
    // elevation (Android AppearancePicker gate +
    // resolveCardShadowElevation CHAMFER/ELEVATED 2;
    // cyberpunk cornerMedium 0 still elevates).
    func testPreviewCardElevationStargateCyberpunkS2057() {
        for (key, corner) in [("stargate", CGFloat(6)),
                              ("cyberpunk", CGFloat(0)),
                              ("cyberpunk", CGFloat(16))] {
            let plan = LiveDesignPreviewCard
                .previewCardBevelPlan(
                    layout: bevelLayout(
                        key: key, cornerMedium: corner
                    )
                )
            XCTAssertFalse(plan.appliesBevel, key)
            XCTAssertEqual(plan.shadowElevationPt, 2, key)
        }
    }

    // Mirror cycle 1141: preview HC zeroing
    // (Android ec13f6c4). HC drops shadow to 0 for
    // skeuomorph/stargate/cyberpunk, bevel plan and
    // corner unchanged; non-HC unchanged; palette
    // sheen alphas zero in HC, disabled 0.38 kept.
    func testPreviewCardHighContrastZeroingCycle1141() {
        for (key, corner) in [("skeuomorph", CGFloat(16)),
                              ("stargate", CGFloat(6)),
                              ("cyberpunk", CGFloat(0))] {
            let hc = LiveDesignPreviewCard
                .previewCardBevelPlan(
                    layout: bevelLayout(
                        key: key, cornerMedium: corner
                    ),
                    highContrast: true
                )
            XCTAssertEqual(hc.shadowElevationPt, 0, key)
            let normal = LiveDesignPreviewCard
                .previewCardBevelPlan(
                    layout: bevelLayout(
                        key: key, cornerMedium: corner
                    )
                )
            XCTAssertEqual(normal.shadowElevationPt, 2, key)
            XCTAssertEqual(
                hc.appliesBevel, normal.appliesBevel, key
            )
            XCTAssertEqual(
                hc.cornerRadiusPt, normal.cornerRadiusPt, key
            )
        }
        let hcAlphas = SkeuomorphBevelEnabledPolicy
            .paletteAlphas(
                isLight: true, raised: true, enabled: true,
                highContrast: true
            )
        XCTAssertEqual(hcAlphas.topSheen, 0)
        XCTAssertEqual(hcAlphas.bottomSheen, 0)
        XCTAssertEqual(hcAlphas.topArc, 0)
        XCTAssertEqual(hcAlphas.bottomArc, 0)
        let disabled = SkeuomorphBevelEnabledPolicy
            .paletteAlphas(
                isLight: true, raised: true, enabled: false
            )
        XCTAssertEqual(
            disabled.topArc, 0.42 * 0.38, accuracy: 0.0001
        )
    }
}
