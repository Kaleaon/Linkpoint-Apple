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
            "CRT PAUSED")
        XCTAssertEqual(
            labels.glassBadge(enabled: false, paused: true),
            "GLASS PAUSED")
        XCTAssertEqual(
            labels.paletteContentDescription(light: true),
            "Light palette")
        XCTAssertEqual(
            labels.paletteContentDescription(light: false),
            "Dark palette")
    }

    func testTypedKeys() {
        XCTAssertEqual(
            L10n.Shell.Appearance.modeLight.rawValue,
            "settings_appearance_mode_light")
        XCTAssertEqual(
            L10n.Shell.Appearance.badgeGlassPaused.rawValue,
            "settings_appearance_badge_glass_paused")
        XCTAssertEqual(
            L10n.Shell.Appearance.effectsPausedNote.rawValue,
            "settings_appearance_effects_paused_note")
    }
}
