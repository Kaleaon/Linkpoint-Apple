// SettingsThemeStyleTests.swift — Mirror cycle 349 (STAGED, not landed)
//
// XCTest cases for the pure style tables in
// `SettingsThemeStyle.swift`. Every expectation is pinned from the
// Android source at `d7557524` (`SettingsThemeStyle.kt` blob
// `28b87d21…`, `LayoutPacks.kt` blob `3d6acd37…`); the independent
// vectors script (`test-vectors/c349-ios-settingsthemestyle-vectors.py`)
// re-implements the same tables from the Kotlin and must agree
// with this file. The SwiftUI views (`PresetGroupHeaderStrip` in
// `AppearanceViews.swift`, `clipToSettingsShape`) are not hosted
// here — no Xcode in this sandbox; these run on the first Xcode
// build / Appetize run over the landed head.

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class SettingsThemeStyleTests: XCTestCase {
    // MARK: - listSpacing (SettingsThemeStyle.kt:86)

    func testListSpacingEveryPackAtLeastEight() {
        // The trunk test's own floor: listSpacing >= 8 for all packs.
        for layout in LayoutPacks.all {
            XCTAssertGreaterThanOrEqual(
                SettingsThemeStyle.listSpacing(layout), 8,
                "listSpacing floor failed for \(layout.key)"
            )
        }
    }

    func testListSpacingExactPerPack() {
        let expected: [String: CGFloat] = [
            "polished": 14, "terminal": 10, "lcars": 12,
            "metro": 14, "rule_rail": 12, "press": 14,
            "orbital": 12, "compact": 10,
            "pipboy": 10, "stargate": 12,
            "liquid_glass": 14, "m3_expressive": 14,
            "winamp": 10, "win95": 10,
            "frutiger_aero": 14, "psp_xmb": 14, "mac_aqua": 14,
            "swiss": 12, "brutalist": 10, "skeuomorph": 14, "cyberpunk": 10,
        ]
        XCTAssertEqual(Set(expected.keys), Set(LayoutPacks.all.map(\.key)))
        for layout in LayoutPacks.all {
            XCTAssertEqual(
                SettingsThemeStyle.listSpacing(layout), expected[layout.key],
                "listSpacing wrong for \(layout.key)"
            )
        }
    }

    func testListSpacingFourNewPacks() {
        XCTAssertEqual(SettingsThemeStyle.listSpacing(LayoutPacks.pipBoy), 10)
        XCTAssertEqual(SettingsThemeStyle.listSpacing(LayoutPacks.stargate), 12)
        XCTAssertEqual(SettingsThemeStyle.listSpacing(LayoutPacks.liquidGlass), 14)
        XCTAssertEqual(SettingsThemeStyle.listSpacing(LayoutPacks.m3Expressive), 14)
    }

    // MARK: - buttonShape (SettingsThemeStyle.kt:95)

    func testButtonShapeExactPerPack() {
        let expected: [String: SettingsShape] = [
            "polished": .rounded(10), // cornerSmall — BOTTOM_DOCK arm
            "terminal": .rounded(2), "lcars": .pill,
            "metro": .rectangle, "rule_rail": .rounded(4),
            "press": .rounded(2), "orbital": .pill,
            "compact": .rounded(8),
            "pipboy": .rounded(2), "stargate": .rounded(4),
            "liquid_glass": .pill, "m3_expressive": .pill,
            "winamp": .rectangle, "win95": .rectangle,
            "frutiger_aero": .pill, "psp_xmb": .rounded(8), "mac_aqua": .pill,
            "swiss": .rectangle, "brutalist": .rectangle,
            "skeuomorph": .rounded(10), "cyberpunk": .rounded(2),
        ]
        for layout in LayoutPacks.all {
            XCTAssertEqual(
                SettingsThemeStyle.buttonShape(layout), expected[layout.key],
                "buttonShape wrong for \(layout.key)"
            )
        }
    }

    func testButtonShapeFourNewPacks() {
        XCTAssertEqual(SettingsThemeStyle.buttonShape(LayoutPacks.pipBoy), .rounded(2))
        XCTAssertEqual(SettingsThemeStyle.buttonShape(LayoutPacks.stargate), .rounded(4))
        XCTAssertEqual(SettingsThemeStyle.buttonShape(LayoutPacks.liquidGlass), .pill)
        XCTAssertEqual(SettingsThemeStyle.buttonShape(LayoutPacks.m3Expressive), .pill)
    }

    func testButtonShapeBottomDockFollowsCornerSmall() {
        // The BOTTOM_DOCK arm is RoundedCornerShape(layout.cornerSmall),
        // not a constant: POLISHED cornerSmall is 10 on both sides.
        XCTAssertEqual(LayoutPacks.polished.cornerSmall, 10)
        XCTAssertEqual(
            SettingsThemeStyle.buttonShape(LayoutPacks.polished),
            .rounded(LayoutPacks.polished.cornerSmall)
        )
    }

    // MARK: - badgeShape (SettingsThemeStyle.kt:109)

    func testBadgeShapeExactPerPack() {
        let expected: [String: SettingsShape] = [
            "polished": .pill, "terminal": .rounded(2),
            "lcars": .pill, "metro": .rectangle,
            "rule_rail": .rounded(4), "press": .rounded(2),
            "orbital": .pill, "compact": .rounded(6),
            "pipboy": .rounded(2), "stargate": .rounded(4),
            "liquid_glass": .pill, "m3_expressive": .pill,
            "winamp": .rectangle, "win95": .rectangle,
            "frutiger_aero": .pill, "psp_xmb": .pill, "mac_aqua": .pill,
            "swiss": .rectangle, "brutalist": .rectangle,
            "skeuomorph": .rounded(4), "cyberpunk": .rounded(2),
        ]
        for layout in LayoutPacks.all {
            XCTAssertEqual(
                SettingsThemeStyle.badgeShape(layout), expected[layout.key],
                "badgeShape wrong for \(layout.key)"
            )
        }
    }

    func testBadgeShapeFourNewPacks() {
        XCTAssertEqual(SettingsThemeStyle.badgeShape(LayoutPacks.pipBoy), .rounded(2))
        XCTAssertEqual(SettingsThemeStyle.badgeShape(LayoutPacks.stargate), .rounded(4))
        XCTAssertEqual(SettingsThemeStyle.badgeShape(LayoutPacks.liquidGlass), .pill)
        XCTAssertEqual(SettingsThemeStyle.badgeShape(LayoutPacks.m3Expressive), .pill)
    }

    func testBadgeShapeDiffersFromButtonShapeOnlyWhereAndroidSays() {
        // buttonShape vs badgeShape differ on POLISHED (rounded 10 vs pill),
        // COMPACT (8 vs 6), and PSP_XMB (rounded 8 vs pill).
        // The two tables agree everywhere else.
        let differing = LayoutPacks.all.filter {
            SettingsThemeStyle.buttonShape($0) != SettingsThemeStyle.badgeShape($0)
        }.map(\.key)
        XCTAssertEqual(Set(differing), ["polished", "compact", "psp_xmb", "skeuomorph"])
    }

    // MARK: - headerMark (SettingsThemeStyle.kt:320-350)

    func testHeaderMarkExactPerPack() {
        let expected: [String: PresetGroupHeaderMark] = [
            "polished": .shapedSquare(size: 10, shape: .pill),
            "terminal": .text("::"),
            "lcars": .pillBar(width: 22, height: 10),
            "metro": .shapedSquare(size: 10, shape: .rectangle),
            "rule_rail": .verticalBar(width: 3, height: 16),
            "press": .verticalBar(width: 3, height: 16),
            "orbital": .shapedSquare(size: 10, shape: .pill),
            "compact": .shapedSquare(size: 10, shape: .rounded(6)),
            "pipboy": .text("[::]"),
            "stargate": .roundedBar(width: 14, height: 6, cornerRadius: 2),
            "liquid_glass": .shapedSquare(size: 10, shape: .pill),
            "m3_expressive": .shapedSquare(size: 10, shape: .pill),
            "winamp": .shapedSquare(size: 10, shape: .rectangle),
            "win95": .shapedSquare(size: 10, shape: .rectangle),
            "frutiger_aero": .shapedSquare(size: 10, shape: .pill),
            "psp_xmb": .shapedSquare(size: 10, shape: .pill),
            "mac_aqua": .shapedSquare(size: 10, shape: .pill),
            "swiss": .verticalBar(width: 3, height: 16),
            "brutalist": .shapedSquare(size: 10, shape: .rectangle),
            "skeuomorph": .shapedSquare(size: 10, shape: .rounded(4)),
            "cyberpunk": .shapedSquare(size: 10, shape: .rounded(2)),
        ]
        for layout in LayoutPacks.all {
            XCTAssertEqual(
                SettingsThemeStyle.headerMark(for: layout), expected[layout.key],
                "headerMark wrong for \(layout.key)"
            )
        }
    }

    func testHeaderMarkFourNewPacks() {
        XCTAssertEqual(
            SettingsThemeStyle.headerMark(for: LayoutPacks.pipBoy), .text("[::]")
        )
        XCTAssertEqual(
            SettingsThemeStyle.headerMark(for: LayoutPacks.stargate),
            .roundedBar(width: 14, height: 6, cornerRadius: 2)
        )
        XCTAssertEqual(
            SettingsThemeStyle.headerMark(for: LayoutPacks.liquidGlass),
            .shapedSquare(size: 10, shape: .pill)
        )
        XCTAssertEqual(
            SettingsThemeStyle.headerMark(for: LayoutPacks.m3Expressive),
            .shapedSquare(size: 10, shape: .pill)
        )
    }

    func testHeaderMarkPipBoyDiffersFromTerminal() {
        // The one-character trap: PIP_BOY is "[::]", TERMINAL is "::".
        XCTAssertNotEqual(
            SettingsThemeStyle.headerMark(for: LayoutPacks.pipBoy),
            SettingsThemeStyle.headerMark(for: LayoutPacks.terminal)
        )
    }

    func testHeaderMarkElseArmUsesBadgeShape() {
        // Every else-chrome mark's shape IS its badgeShape.
        for layout in LayoutPacks.all {
            if case .shapedSquare(let size, let shape) =
                SettingsThemeStyle.headerMark(for: layout) {
                XCTAssertEqual(size, 10)
                XCTAssertEqual(shape, SettingsThemeStyle.badgeShape(layout))
            }
        }
    }

    func testCornerRadiusForHeight() {
        // The preview-swatch radius helper: pill is half the height.
        XCTAssertEqual(SettingsShape.rectangle.cornerRadius(forHeight: 8), 0)
        XCTAssertEqual(SettingsShape.rounded(6).cornerRadius(forHeight: 8), 6)
        XCTAssertEqual(SettingsShape.pill.cornerRadius(forHeight: 8), 4)
        XCTAssertEqual(SettingsShape.pill.cornerRadius(forHeight: 10), 5)
    }

    func testHeaderMarkStargateBarIsNotTheLcarsPill() {
        XCTAssertNotEqual(
            SettingsThemeStyle.headerMark(for: LayoutPacks.stargate),
            SettingsThemeStyle.headerMark(for: LayoutPacks.lcars)
        )
    }

    // MARK: - Semantic button shape (Android 24849b84)

    func testSoftCardPillGateIsCornerProfileNotCornerSize() {
        // Android 24849b84 vectors: polished (SOFT, cornerSmall
        // 10, ROUNDED) is rounded 10, not a pill; orbital
        // (SOFT, PILLED) and mac_aqua (SOFT, Mac Aqua chrome)
        // stay pills; psp_xmb (SOFT, cornerSmall 8) rounded 8.
        XCTAssertEqual(
            SemanticButtonShapePolicy.buttonShape(for: LayoutPacks.polished),
            .rounded(10))
        XCTAssertEqual(
            SemanticButtonShapePolicy.buttonShape(for: LayoutPacks.orbital),
            .pill)
        XCTAssertEqual(
            SemanticButtonShapePolicy.buttonShape(for: LayoutPacks.macAqua),
            .pill)
        XCTAssertEqual(
            SemanticButtonShapePolicy.buttonShape(for: LayoutPacks.pspXmb),
            .rounded(8))
        // A large cornerSmall alone never pills a soft card.
        XCTAssertEqual(
            SemanticButtonShapePolicy.buttonShape(
                card: .soft, navChrome: .bottomDock,
                cornerSmall: 14, cornerMedium: 20,
                cornerProfile: .rounded),
            .rounded(14))
        // The 8 pt floor still applies below it.
        XCTAssertEqual(
            SemanticButtonShapePolicy.buttonShape(
                card: .soft, navChrome: .bottomDock,
                cornerSmall: 2, cornerMedium: 6,
                cornerProfile: .rounded),
            .rounded(8))
    }

    func testCornerProfileCanonicalTable() {
        XCTAssertEqual(CornerProfile.forLayoutKey("orbital"), .pilled)
        XCTAssertEqual(CornerProfile.forLayoutKey("lcars"), .pilled)
        XCTAssertEqual(CornerProfile.forLayoutKey("polished"), .rounded)
        XCTAssertEqual(CornerProfile.forLayoutKey("mac_aqua"), .rounded)
        XCTAssertEqual(CornerProfile.forLayoutKey("win95"), .sharp)
        XCTAssertEqual(CornerProfile.forLayoutKey("metro"), .sharp)
        // Unknown keys take the Android ROUNDED default.
        XCTAssertEqual(CornerProfile.forLayoutKey("no_such_pack"), .rounded)
    }

    func testSemanticButtonShapeOtherCardArms() {
        func shape(
            _ card: CardStyle, _ chrome: NavChrome = .bottomDock,
            _ small: CGFloat, _ medium: CGFloat = 16
        ) -> SemanticButtonShape {
            SemanticButtonShapePolicy.buttonShape(
                card: card, navChrome: chrome,
                cornerSmall: small, cornerMedium: medium,
                cornerProfile: .rounded)
        }
        XCTAssertEqual(shape(.flat, .topPivot, 0), .rectangle)
        XCTAssertEqual(shape(.cap, .lcarsSplitFrame, 999), .pill)
        XCTAssertEqual(shape(.tonal, .m3Expressive, 12), .pill)
        XCTAssertEqual(shape(.chamfer, .stargateCommand, 4), .cut(4))
        XCTAssertEqual(shape(.chamfer, .stargateCommand, 0), .cut(4))
        XCTAssertEqual(shape(.box, .compactDock, 6), .rounded(6))
        XCTAssertEqual(shape(.box, .bottomTerminal, 0), .rectangle)
        XCTAssertEqual(shape(.crt, .pipBoy, 2), .rounded(2))
        XCTAssertEqual(shape(.rule, .leftRail, 4), .rounded(4))
        XCTAssertEqual(shape(.quiet, .bottomEditorial, 0), .rectangle)
        // Sharp bevel (zero corner) is a rectangle; a rounded
        // bevel floors at 8.
        XCTAssertEqual(shape(.bevel, .win95Classic, 0, 0), .rectangle)
        XCTAssertEqual(shape(.bevel, .bottomDock, 10), .rounded(10))
        XCTAssertEqual(shape(.bevel, .bottomDock, 4), .rounded(8))
        // Gloss pills except on Frutiger Aero chrome.
        XCTAssertEqual(shape(.gloss, .frutigerAero, 12), .rounded(12))
        XCTAssertEqual(shape(.gloss, .bottomDock, 12), .pill)
        // Frosted floors at 10.
        XCTAssertEqual(shape(.frosted, .liquidGlass, 16), .rounded(16))
        XCTAssertEqual(shape(.frosted, .liquidGlass, 4), .rounded(10))
        // Garbage corners sanitise to the zero arm.
        XCTAssertEqual(shape(.box, .bottomDock, .nan), .rectangle)
        XCTAssertEqual(shape(.soft, .bottomDock, -3), .rounded(8))
    }
}
