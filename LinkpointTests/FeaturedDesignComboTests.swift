// FeaturedDesignComboTests.swift — Mirror cycle 356 (STAGED, not landed)
//
// XCTest cases for the pure model in `FeaturedDesignCombo.swift`
// (`FeaturedDesignCombos.all` / `combo(withId:)` / `comboTitle` /
// `isSelected` / `chipSwatchTokens`). Every expectation is pinned from
// the Android source at `d7557524` (`LayoutPacks.kt` blob
// `3d6acd37…`, `Palettes.kt` blob `7c14e8c3…`,
// `SettingsThemeStyle.kt` blob `28b87d21…`); the independent
// vectors run (see LANDING-NOTE §9) re-implements the same values
// from the Kotlin and must agree with this file. The SwiftUI views
// (`FeaturedDesignCombosStrip`, `FeaturedDesignComboChip`) are not
// hosted here — no Xcode in this sandbox; these run on the first
// Xcode build / Appetize run over the landed head.

import XCTest
#if canImport(LinkpointCore)
@testable import LinkpointCore
#else
@testable import Linkpoint
#endif

final class FeaturedDesignComboTests: XCTestCase {

    // MARK: - The table itself

    func testCountIsTwelve() {
        XCTAssertEqual(FeaturedDesignCombos.all.count, 12)
    }

    func testCatalogueOrder() {
        XCTAssertEqual(
            FeaturedDesignCombos.all.map(\.id),
            ["liquid_glass_light", "pipboy_3000", "mojave_amber",
             "metro_zune_hd", "winamp_classic_combo", "win95_desktop",
             "frutiger_aero_glass", "psp_xmb_wave", "mac_aqua_gel",
             "stargate_atlantis", "m3_expressive_dark", "lcars_tng"])
    }

    func testLabelsVerbatim() {
        XCTAssertEqual(
            FeaturedDesignCombos.all.map(\.label),
            ["Liquid Glass", "Pip-Boy 3000", "Mojave Amber",
             "Zune Metro", "Winamp 2.x", "Windows 95",
             "Frutiger Aero", "PSP XMB", "Mac OS Aqua",
             "Stargate Atlantis", "M3 Expressive", "LCARS TNG"])
    }

    // MARK: - Resolution against the live iOS tables

    func testLayoutKeysResolve() {
        // Every combo's layout key resolves through byKey to
        // itself — the byKey fallback (polished) never fires.
        for combo in FeaturedDesignCombos.all {
            XCTAssertEqual(
                LayoutPacks.byKey(combo.layoutKey).key, combo.layoutKey,
                "combo \(combo.id)")
        }
    }

    func testPaletteKeysResolve() {
        // Every combo's palette key resolves through byKey to
        // itself — the byKey fallback (ink) never fires.
        for combo in FeaturedDesignCombos.all {
            XCTAssertEqual(
                Palettes.byKey(combo.paletteKey).key, combo.paletteKey,
                "combo \(combo.id)")
        }
    }

    func testLayoutKeysInSeventeenPacks() {
        XCTAssertEqual(LayoutPacks.all.count, 17)
        let keys = Set(LayoutPacks.all.map(\.key))
        for combo in FeaturedDesignCombos.all {
            XCTAssertTrue(keys.contains(combo.layoutKey), "combo \(combo.id)")
        }
    }

    func testPaletteKeysInFiftySixPalettes() {
        XCTAssertEqual(Palettes.all.count, 56)
        let keys = Set(Palettes.all.map(\.key))
        for combo in FeaturedDesignCombos.all {
            XCTAssertTrue(keys.contains(combo.paletteKey), "combo \(combo.id)")
        }
    }

    func testTwoCombosSharePipBoyLayout() {
        // pipboy_3000 + mojave_amber share the "pipboy" pack and
        // differ only in palette — the trunk table's only shared
        // layout.
        let pipBoyCombos = FeaturedDesignCombos.all.filter { $0.layoutKey == "pipboy" }
        XCTAssertEqual(pipBoyCombos.map(\.id), ["pipboy_3000", "mojave_amber"])
        XCTAssertEqual(
            pipBoyCombos.map(\.paletteKey), ["pipboy_green", "pipboy_amber"])
    }

    // MARK: - Lookup + fallbacks (pinned from source)

    func testComboWithIdKnown() {
        let combo = FeaturedDesignCombos.combo(withId: "lcars_tng")
        XCTAssertEqual(combo?.label, "LCARS TNG")
        XCTAssertEqual(combo?.layoutKey, "lcars")
        XCTAssertEqual(combo?.paletteKey, "lcars_tng")
    }

    func testComboWithIdUnknownReturnsNil() {
        // The trunk has no combo-by-id lookup at all, so an
        // unknown id returns nil and the caller applies nothing —
        // never a silent wrong combo.
        XCTAssertNil(FeaturedDesignCombos.combo(withId: "nope"))
        XCTAssertNil(FeaturedDesignCombos.combo(withId: ""))
        // A pack key is NOT a combo id.
        XCTAssertNil(FeaturedDesignCombos.combo(withId: "pipboy"))
    }

    func testLayoutFallbackIsPolished() {
        // `LayoutPacks.byKey` falls back to DEFAULT = POLISHED
        // (`LayoutPacks.kt:276,288`); a palette key is not a pack
        // key, so it falls back too — the namespaces stay separate.
        XCTAssertEqual(LayoutPacks.byKey("pipboy_green").key, "polished")
        XCTAssertEqual(LayoutPacks.byKey("nope").key, "polished")
        XCTAssertEqual(LayoutPacks.byKey(nil).key, "polished")
    }

    func testPaletteFallbackIsInk() {
        // `Palettes.byKey` falls back to the first palette (`ink`
        // — `Palettes.kt:61`); a pack key is not a palette key.
        XCTAssertEqual(Palettes.byKey("pipboy").key, "ink")
        XCTAssertEqual(Palettes.byKey("nope").key, "ink")
        XCTAssertEqual(Palettes.byKey(nil).key, "ink")
    }

    func testLiquidGlassNamespacesSeparate() {
        // `liquid_glass` is BOTH a pack key and a palette key —
        // separate tables, separate lookups, different meanings.
        let pack = LayoutPacks.byKey("liquid_glass")
        XCTAssertEqual(pack.navChrome, .liquidGlass)
        XCTAssertFalse(pack.uppercaseHeaders)
        let palette = Palettes.byKey("liquid_glass")
        XCTAssertEqual(palette.key, "liquid_glass")
        XCTAssertTrue(palette.light)
        XCTAssertEqual(palette.name, "Liquid Glass")
    }

    // MARK: - Title rule (formatTitle, SettingsThemeStyle.kt:83-84)

    func testComboTitleUppercasesForPipBoy() throws {
        let combo = try XCTUnwrap(FeaturedDesignCombos.combo(withId: "pipboy_3000"))
        XCTAssertEqual(
            FeaturedDesignCombos.comboTitle(combo, activeLayout: LayoutPacks.pipBoy),
            "PIP-BOY 3000")
    }

    func testComboTitleLeavesLiquidGlassAsIs() throws {
        let combo = try XCTUnwrap(FeaturedDesignCombos.combo(withId: "liquid_glass_light"))
        XCTAssertEqual(
            FeaturedDesignCombos.comboTitle(combo, activeLayout: LayoutPacks.liquidGlass),
            "Liquid Glass")
    }

    func testComboTitleUppercasesForStargate() throws {
        let combo = try XCTUnwrap(FeaturedDesignCombos.combo(withId: "stargate_atlantis"))
        XCTAssertEqual(
            FeaturedDesignCombos.comboTitle(combo, activeLayout: LayoutPacks.stargate),
            "STARGATE ATLANTIS")
    }

    func testComboTitleFollowsActiveLayoutNotComboLayout() throws {
        // The title casing follows the ACTIVE layout, not the
        // combo's own: the same Pip-Boy combo reads uppercased
        // under a PIP_BOY sheet and as-written under Liquid Glass.
        let combo = try XCTUnwrap(FeaturedDesignCombos.combo(withId: "pipboy_3000"))
        XCTAssertEqual(
            FeaturedDesignCombos.comboTitle(combo, activeLayout: LayoutPacks.liquidGlass),
            "Pip-Boy 3000")
    }

    // MARK: - Selection rule (AppearancePicker.kt:377)

    func testIsSelectedBothKeys() throws {
        let combo = try XCTUnwrap(FeaturedDesignCombos.combo(withId: "lcars_tng"))
        XCTAssertTrue(FeaturedDesignCombos.isSelected(
            combo, currentLayoutKey: "lcars", currentPaletteKey: "lcars_tng"))
    }

    func testIsSelectedLayoutOnly() throws {
        let combo = try XCTUnwrap(FeaturedDesignCombos.combo(withId: "lcars_tng"))
        XCTAssertFalse(FeaturedDesignCombos.isSelected(
            combo, currentLayoutKey: "lcars", currentPaletteKey: "ink"))
    }

    func testIsSelectedPaletteOnly() throws {
        let combo = try XCTUnwrap(FeaturedDesignCombos.combo(withId: "lcars_tng"))
        XCTAssertFalse(FeaturedDesignCombos.isSelected(
            combo, currentLayoutKey: "polished", currentPaletteKey: "lcars_tng"))
    }

    func testIsSelectedNeither() throws {
        let combo = try XCTUnwrap(FeaturedDesignCombos.combo(withId: "lcars_tng"))
        XCTAssertFalse(FeaturedDesignCombos.isSelected(
            combo, currentLayoutKey: "polished", currentPaletteKey: "ink"))
    }

    // MARK: - Swatch tokens (AppearancePicker.kt:399-408)

    func testChipSwatchTokens() {
        XCTAssertEqual(FeaturedDesignCombos.chipSwatchTokens, ["bg", "pri", "sec"])
    }
}
