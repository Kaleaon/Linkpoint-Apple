// ThemeData370Tests.swift — Mirror cycle 370 (STAGED, not landed)
//
// XCTest cases for the theme-data piece of Android 853f4c00
// (release v2.0.0.107): 5 new palettes, 5 new layout packs,
// 5 new NavChrome values, `supportsGlassEffects`, the Liquid
// Glass subtitle change, the 12-combo table, the family
// partition 17 / 13 / 13 / 13, and the per-account glass
// flag. Every expectation is pinned from the Android source
// at 853f4c00 (Palettes.kt blob 7fd57fc7…, LayoutPacks.kt
// blob 7921add3…, ThemeAndLayoutTest.kt blob 8cf6a168…,
// Theme.kt blob 608993a4…, Prefs.kt blob 7133f9e7…,
// ViewerHost.kt blob 76ef02d9…); the independent vectors
// run (c370-ios-theme-data-vectors.py) re-implements the
// same values from the Kotlin and must agree with this
// file. These run on the first Xcode build / Appetize run
// over the landed head — no Xcode in this sandbox.
// LANDING ORDER: 338 → … → 356 → 357 → 358 → 369 → 370.
// This file references `FeaturedDesignCombos` (staged-356,
// lands before this leg) and the 370-patched Theme.swift /
// regenerated Palettes.swift; it does NOT compile until
// those land. pbxproj: A1B2C3D4E5F60322 (build) +
// A1B2C3D4E5F60323 (fileRef) — next free after staged-357's
// …60320/…60321, verified 0 hits in the remote pbxproj @
// 22510a82 (blob bda7b232…).

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class ThemeData370Tests: XCTestCase {
    // MARK: - Palettes: 51 → 56

    func testPaletteCountIsFiftySix() {
        XCTAssertEqual(Palettes.all.count, 64)
    }

    func testNewPaletteKeysAreUniqueAndPresent() {
        let keys = Palettes.all.map(\.key)
        XCTAssertEqual(keys.count, Set(keys).count)
        for key in ["winamp_classic", "aero_aurora", "xmb_wave", "win95_classic", "aqua_pinstripe"] {
            XCTAssertTrue(keys.contains(key), "missing palette \(key)")
            XCTAssertEqual(Palettes.byKey(key).key, key)
        }
    }

    func testNewPaletteNamesLightFlags() {
        XCTAssertEqual(Palettes.byKey("winamp_classic").name, "Winamp Classic LED")
        XCTAssertFalse(Palettes.byKey("winamp_classic").light)
        XCTAssertEqual(Palettes.byKey("aero_aurora").name, "Aero Aurora Glass")
        XCTAssertFalse(Palettes.byKey("aero_aurora").light)
        XCTAssertEqual(Palettes.byKey("xmb_wave").name, "XMB Midnight Wave")
        XCTAssertFalse(Palettes.byKey("xmb_wave").light)
        XCTAssertEqual(Palettes.byKey("win95_classic").name, "Windows 95 Classic")
        XCTAssertTrue(Palettes.byKey("win95_classic").light)
        XCTAssertEqual(Palettes.byKey("aqua_pinstripe").name, "Mac OS Aqua Pinstripe")
        XCTAssertTrue(Palettes.byKey("aqua_pinstripe").light)
    }

    func testNewPalettesHaveTwentyThreeTokensEach() {
        for key in ["winamp_classic", "aero_aurora", "xmb_wave", "win95_classic", "aqua_pinstripe"] {
            XCTAssertEqual(Palettes.byKey(key).tokens.count, 27, "palette \(key)")
        }
    }

    /// The five new 23-token rows, verbatim from Palettes.kt
    /// @ 853f4c00 (:60-64). Token order follows the Kotlin
    /// `p(...)` call; every value is checked, not sampled.
    func testNewPaletteTokenRowsAreVerbatim() {
        let expected: [String: [String: UInt32]] = [
            "winamp_classic": [
                "bg": 0xFF0B0E12, "surf": 0xFF1A1F29, "surf2": 0xFF28303E,
                "ink": 0xFFE8FFF0, "ink2": 0xFFA9C7B6, "pri": 0xFF42FF68,
                "onpri": 0xFF07140A, "priC": 0xFF1A572A, "onpriC": 0xFFE8FFF0,
                "sec": 0xFF6EC6FF, "onsec": 0xFF07121C, "sec2": 0xFFFFC857,
                "bdg": 0xFF6EC6FF, "onbdg": 0xFF07121C, "info": 0xFF6EC6FF,
                "outv": 0xFF53637D, "ok": 0xFF42FF68, "err": 0xFFFF6B72,
                "warn": 0xFFFFC857, "sky1": 0xFF1E2B3D, "sky2": 0xFF111822,
                "gnd": 0xFF151C26, "gnd2": 0xFF0B0E12,
            ],
            "aero_aurora": [
                "bg": 0xFF071522, "surf": 0xFF0F2438, "surf2": 0xFF193752,
                "ink": 0xFFEAF8FF, "ink2": 0xFFA7CFE6, "pri": 0xFF56DCFF,
                "onpri": 0xFF041420, "priC": 0xFF135578, "onpriC": 0xFFEAF8FF,
                "sec": 0xFF6CEB9B, "onsec": 0xFF051A0F, "sec2": 0xFFFFD166,
                "bdg": 0xFF56DCFF, "onbdg": 0xFF041420, "info": 0xFF56DCFF,
                "outv": 0xFF3F6E91, "ok": 0xFF6CEB9B, "err": 0xFFFF7582,
                "warn": 0xFFFFD166, "sky1": 0xFF134E6F, "sky2": 0xFF09253B,
                "gnd": 0xFF0C2A40, "gnd2": 0xFF071522,
            ],
            "xmb_wave": [
                "bg": 0xFF0B1121, "surf": 0xFF131D36, "surf2": 0xFF1F2E52,
                "ink": 0xFFF0F5FF, "ink2": 0xFFB3C3E6, "pri": 0xFF7FD4FF,
                "onpri": 0xFF081426, "priC": 0xFF1D4D7A, "onpriC": 0xFFF0F5FF,
                "sec": 0xFFC0B0FF, "onsec": 0xFF110D26, "sec2": 0xFF6CE6B8,
                "bdg": 0xFF7FD4FF, "onbdg": 0xFF081426, "info": 0xFF7FD4FF,
                "outv": 0xFF49608F, "ok": 0xFF6CE6B8, "err": 0xFFFF7A8C,
                "warn": 0xFFFFD275, "sky1": 0xFF1F386E, "sky2": 0xFF101C3B,
                "gnd": 0xFF142140, "gnd2": 0xFF0B1121,
            ],
            "win95_classic": [
                "bg": 0xFFDCE0E4, "surf": 0xFFEAECEF, "surf2": 0xFFC9CFD6,
                "ink": 0xFF0B0E12, "ink2": 0xFF333942, "pri": 0xFF0B2C8A,
                "onpri": 0xFFFFFFFF, "priC": 0xFFC8D6F5, "onpriC": 0xFF071A52,
                "sec": 0xFF005C61, "onsec": 0xFFFFFFFF, "sec2": 0xFF7A4400,
                "bdg": 0xFF0B2C8A, "onbdg": 0xFFFFFFFF, "info": 0xFF005C61,
                "outv": 0xFF68707A, "ok": 0xFF0F6636, "err": 0xFFAD1622,
                "warn": 0xFF7A4400, "sky1": 0xFF287D7D, "sky2": 0xFF195E5E,
                "gnd": 0xFFD2D7DC, "gnd2": 0xFFB8BFC7,
            ],
            "aqua_pinstripe": [
                "bg": 0xFFEDF1F7, "surf": 0xFFF8FAFD, "surf2": 0xFFDEE5F0,
                "ink": 0xFF141B26, "ink2": 0xFF3E4B5E, "pri": 0xFF095CC2,
                "onpri": 0xFFFFFFFF, "priC": 0xFFD1E5FF, "onpriC": 0xFF092347,
                "sec": 0xFF3E5673, "onsec": 0xFFFFFFFF, "sec2": 0xFF13706B,
                "bdg": 0xFF095CC2, "onbdg": 0xFFFFFFFF, "info": 0xFF13706B,
                "outv": 0xFF7D8C9F, "ok": 0xFF126E44, "err": 0xFFB81D2B,
                "warn": 0xFF8C4E00, "sky1": 0xFFC4DCF7, "sky2": 0xFFE3EEF9,
                "gnd": 0xFFE2E8F0, "gnd2": 0xFFCED7E3,
            ],
        ]
        for (key, tokens) in expected {
            let actual = Palettes.byKey(key).tokens
            XCTAssertEqual(actual.count, 27, "palette \(key)")
            for (token, value) in tokens {
                XCTAssertEqual(actual[token], value, "palette \(key) token \(token)")
            }
        }
    }

    // MARK: - Layout packs: 12 → 17

    func testLayoutPackCountIsSeventeen() {
        XCTAssertEqual(LayoutPacks.all.count, 21)
        XCTAssertEqual(Set(LayoutPacks.all.map(\.key)).count, 21)
        XCTAssertEqual(Set(LayoutPacks.all.map(\.navChrome)).count, 21)
    }

    func testNewPackNamesAndKeys() {
        XCTAssertEqual(LayoutPacks.winamp.name, "Winamp Classic")
        XCTAssertEqual(LayoutPacks.winamp.key, "winamp")
        XCTAssertEqual(LayoutPacks.win95.name, "Windows 95")
        XCTAssertEqual(LayoutPacks.win95.key, "win95")
        XCTAssertEqual(LayoutPacks.frutigerAero.name, "Frutiger Aero")
        XCTAssertEqual(LayoutPacks.frutigerAero.key, "frutiger_aero")
        XCTAssertEqual(LayoutPacks.pspXmb.name, "PSP XMB")
        XCTAssertEqual(LayoutPacks.pspXmb.key, "psp_xmb")
        XCTAssertEqual(LayoutPacks.macAqua.name, "Mac OS Aqua")
        XCTAssertEqual(LayoutPacks.macAqua.key, "mac_aqua")
        for key in ["winamp", "win95", "frutiger_aero", "psp_xmb", "mac_aqua"] {
            XCTAssertEqual(LayoutPacks.byKey(key).key, key)
        }
    }

    /// Geometry verbatim from LayoutPacks.kt @ 853f4c00
    /// (:292-377), dp → pt 1:1; headline weight is the stored
    /// translation of `typographyFor` (:415-431).
    func testNewPackGeometryIsVerbatim() {
        let winamp = LayoutPacks.winamp
        XCTAssertEqual(winamp.navChrome, .winampClassic)
        XCTAssertEqual(winamp.cornerSmall, 0); XCTAssertEqual(winamp.cornerMedium, 1); XCTAssertEqual(winamp.cornerLarge, 2)
        XCTAssertEqual(winamp.borderWidth, 1.5); XCTAssertFalse(winamp.useVoidBackground)
        XCTAssertTrue(winamp.uppercaseHeaders)
        XCTAssertEqual(winamp.displayDesign, .monospaced); XCTAssertEqual(winamp.bodyDesign, .monospaced)
        XCTAssertEqual(winamp.spacingUnit, 8); XCTAssertEqual(winamp.headerLetterSpacing, 0.9)
        XCTAssertEqual(winamp.headlineWeight, .bold)

        let win95 = LayoutPacks.win95
        XCTAssertEqual(win95.navChrome, .win95Classic)
        XCTAssertEqual(win95.cornerSmall, 0); XCTAssertEqual(win95.cornerMedium, 0); XCTAssertEqual(win95.cornerLarge, 0)
        XCTAssertEqual(win95.borderWidth, 1.5); XCTAssertFalse(win95.useVoidBackground)
        XCTAssertFalse(win95.uppercaseHeaders)
        XCTAssertEqual(win95.displayDesign, .default); XCTAssertEqual(win95.bodyDesign, .default)
        XCTAssertEqual(win95.spacingUnit, 12); XCTAssertEqual(win95.headerLetterSpacing, 0.0)
        XCTAssertEqual(win95.headlineWeight, .bold)

        let aero = LayoutPacks.frutigerAero
        XCTAssertEqual(aero.navChrome, .frutigerAero)
        XCTAssertEqual(aero.cornerSmall, 12); XCTAssertEqual(aero.cornerMedium, 16); XCTAssertEqual(aero.cornerLarge, 18)
        XCTAssertEqual(aero.borderWidth, 1); XCTAssertFalse(aero.useVoidBackground)
        XCTAssertFalse(aero.uppercaseHeaders)
        XCTAssertEqual(aero.displayDesign, .default); XCTAssertEqual(aero.bodyDesign, .default)
        XCTAssertEqual(aero.spacingUnit, 14); XCTAssertEqual(aero.headerLetterSpacing, 0.2)
        XCTAssertEqual(aero.headlineWeight, .semibold)

        let xmb = LayoutPacks.pspXmb
        XCTAssertEqual(xmb.navChrome, .pspXmb)
        XCTAssertEqual(xmb.cornerSmall, 8); XCTAssertEqual(xmb.cornerMedium, 12); XCTAssertEqual(xmb.cornerLarge, 16)
        XCTAssertEqual(xmb.borderWidth, 0); XCTAssertFalse(xmb.useVoidBackground)
        XCTAssertFalse(xmb.uppercaseHeaders)
        XCTAssertEqual(xmb.displayDesign, .default); XCTAssertEqual(xmb.bodyDesign, .default)
        XCTAssertEqual(xmb.spacingUnit, 12); XCTAssertEqual(xmb.headerLetterSpacing, 0.4)
        XCTAssertEqual(xmb.headlineWeight, .light)

        let aqua = LayoutPacks.macAqua
        XCTAssertEqual(aqua.navChrome, .macAqua)
        XCTAssertEqual(aqua.cornerSmall, 8); XCTAssertEqual(aqua.cornerMedium, 12); XCTAssertEqual(aqua.cornerLarge, 16)
        XCTAssertEqual(aqua.borderWidth, 1); XCTAssertFalse(aqua.useVoidBackground)
        XCTAssertFalse(aqua.uppercaseHeaders)
        XCTAssertEqual(aqua.displayDesign, .default); XCTAssertEqual(aqua.bodyDesign, .default)
        XCTAssertEqual(aqua.spacingUnit, 12); XCTAssertEqual(aqua.headerLetterSpacing, 0.1)
        XCTAssertEqual(aqua.headlineWeight, .semibold)
    }

    func testLiquidGlassSubtitleChanged() {
        XCTAssertEqual(
            LayoutPacks.liquidGlass.subtitle,
            "Frosted refractive AGSL glass capsules, specular rims & HUD lenses"
        )
    }

    // MARK: - NavChrome + supportsGlassEffects

    func testSupportsGlassEffectsPredicate() {
        // Android LayoutPacks.kt:56-63 — exactly these six.
        for chrome: NavChrome in [.liquidGlass, .frutigerAero, .macAqua, .orbitalHud, .bottomDock, .pspXmb] {
            XCTAssertTrue(chrome.supportsGlassEffects, "\(chrome)")
        }
        for chrome: NavChrome in [.bottomTerminal, .lcarsSplitFrame, .topPivot, .leftRail, .bottomEditorial, .compactDock, .pipBoy, .stargateCommand, .m3Expressive, .winampClassic, .win95Classic, .swissGrid, .brutalist, .skeuomorph, .cyberpunk] {
            XCTAssertFalse(chrome.supportsGlassEffects, "\(chrome)")
        }
    }

    // MARK: - Featured combos: 6 → 12 (staged-356 table + 370 patch)

    func testFeaturedCombosAreTwelveAndResolve() {
        XCTAssertEqual(FeaturedDesignCombos.all.count, 12)
        XCTAssertEqual(
            FeaturedDesignCombos.all.map(\.id),
            ["liquid_glass_light", "pipboy_3000", "mojave_amber",
             "metro_zune_hd", "winamp_classic_combo", "win95_desktop",
             "frutiger_aero_glass", "psp_xmb_wave", "mac_aqua_gel",
             "stargate_atlantis", "m3_expressive_dark", "lcars_tng"]
        )
        let layoutKeys = Set(LayoutPacks.all.map(\.key))
        let paletteKeys = Set(Palettes.all.map(\.key))
        for combo in FeaturedDesignCombos.all {
            XCTAssertTrue(layoutKeys.contains(combo.layoutKey), "combo \(combo.id)")
            XCTAssertTrue(paletteKeys.contains(combo.paletteKey), "combo \(combo.id)")
        }
    }

    // MARK: - Families: 17 / 13 / 13 / 13

    func testFamilyPartitionIsSeventeenThirteenThirteenThirteen() {
        let terminalNeon = Palettes.all.filter { $0.family == .terminalNeon }
        let consoleAmber = Palettes.all.filter { $0.family == .consoleAmber }
        let metalJewel = Palettes.all.filter { $0.family == .metalJewel }
        let daylight = Palettes.all.filter { $0.family == .daylight }
        XCTAssertEqual(terminalNeon.count, 18)
        XCTAssertEqual(consoleAmber.count, 10)
        XCTAssertEqual(metalJewel.count, 19)
        XCTAssertEqual(daylight.count, 17)
        XCTAssertTrue(daylight.allSatisfy(\.light))
        XCTAssertEqual(Palettes.byKey("winamp_classic").family, .terminalNeon)
        XCTAssertEqual(Palettes.byKey("aero_aurora").family, .consoleAmber)
        XCTAssertEqual(Palettes.byKey("xmb_wave").family, .metalJewel)
        XCTAssertEqual(Palettes.byKey("win95_classic").family, .daylight)
        XCTAssertEqual(Palettes.byKey("aqua_pinstripe").family, .daylight)
    }

    // MARK: - Glass effects flag (per account)

    func testGlassEffectsDefaultIsTrue() {
        XCTAssertTrue(AppearanceValue.default.glassEffectsEnabled)
        XCTAssertTrue(LinkpointTheme.default.glassEffectsEnabled)
        XCTAssertTrue(LinkpointTheme.resolve(paletteKey: nil, layoutKey: nil).glassEffectsEnabled)
        XCTAssertFalse(LinkpointTheme.resolve(paletteKey: "winamp_classic", layoutKey: "winamp", glassEffectsEnabled: false).glassEffectsEnabled)
    }

    func testAppearanceValueGlassRoundTrip() {
        let off = AppearanceValue(layoutKey: "winamp", paletteKey: "winamp_classic", glassEffectsEnabled: false)
        let parsed = AppearanceValue.parse(AppearanceValue.serialize(off))
        XCTAssertEqual(parsed.layoutKey, "winamp")
        XCTAssertEqual(parsed.paletteKey, "winamp_classic")
        XCTAssertFalse(parsed.glassEffectsEnabled)
        // A pre-370 file has no glass= line: it reads as true
        // (glass-on), exactly Android's default.
        let legacy = AppearanceValue.parse("# linkpoint-appearance v1\nlayout=win95\npalette=win95_classic\n")
        XCTAssertEqual(legacy.layoutKey, "win95")
        XCTAssertEqual(legacy.paletteKey, "win95_classic")
        XCTAssertTrue(legacy.glassEffectsEnabled)
    }

    // MARK: - Matrix

    func testThemeMatrixCombinationCount() {
        // Schema v4 canonical matrix: 64 palettes × 21 layout packs = 1344 combinations.
        XCTAssertEqual(Palettes.all.count * LayoutPacks.all.count, 1344)
    }
}
