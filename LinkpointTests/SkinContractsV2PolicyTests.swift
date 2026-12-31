import SwiftUI
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class SkinContractsV2PolicyTests: XCTestCase {
    func testControlProfileEnumsCoverAll96VariantsAnd3ChamferModes() {
        XCTAssertEqual(ChamferMode.allCases.count, 3)
        XCTAssertEqual(SliderTrackStyle.allCases.count, 7)
        XCTAssertEqual(SwitchControlStyle.allCases.count, 20)
        XCTAssertEqual(CheckboxControlStyle.allCases.count, 20)
        XCTAssertEqual(RadioControlStyle.allCases.count, 20)
        XCTAssertEqual(SliderThumbStyle.allCases.count, 19)
        XCTAssertEqual(SkinProgressStyle.allCases.count, 10)

        let totalVariants =
            SliderTrackStyle.allCases.count
                + SwitchControlStyle.allCases.count
                + CheckboxControlStyle.allCases.count
                + RadioControlStyle.allCases.count
                + SliderThumbStyle.allCases.count
                + SkinProgressStyle.allCases.count
        XCTAssertEqual(totalVariants, 96)
    }

    func testAll21CanonicalLayoutPacksResolveExpectedControlProfileAndChamferMode() {
        let expectedPacks: [(key: String, chamfer: ChamferMode, profile: SkinControlProfile)] = [
            ("polished", .none, .dockDefault),
            (
                "press",
                .none,
                SkinControlProfile(
                    switchStyle: .editorialRule,
                    checkboxStyle: .editorialRule,
                    radioStyle: .editorialSquare,
                    sliderThumbStyle: .editorialMarker,
                    sliderTrackStyle: .hairline,
                    progressStyle: .hairlineRule
                )
            ),
            (
                "terminal",
                .none,
                SkinControlProfile(
                    switchStyle: .terminalBracket,
                    checkboxStyle: .terminalBox,
                    radioStyle: .terminalRing,
                    sliderThumbStyle: .terminalBlock,
                    sliderTrackStyle: .segmentedBlocks,
                    progressStyle: .segmentedBlocks
                )
            ),
            ("brutalist", .none, .brutalist),
            (
                "compact",
                .none,
                SkinControlProfile(
                    switchStyle: .compactCapsule,
                    checkboxStyle: .compactRounded,
                    radioStyle: .compactRing,
                    sliderThumbStyle: .compactDot,
                    sliderTrackStyle: .rounded,
                    progressStyle: .softRounded
                )
            ),
            ("cyberpunk", .asymmetricTwoCorner, .cyberpunk),
            (
                "frutiger_aero",
                .none,
                SkinControlProfile(
                    switchStyle: .aeroGloss,
                    checkboxStyle: .aeroGloss,
                    radioStyle: .aeroGloss,
                    sliderThumbStyle: .aquaOrb,
                    sliderTrackStyle: .rounded,
                    progressStyle: .glassSpecular
                )
            ),
            (
                "lcars",
                .none,
                SkinControlProfile(
                    switchStyle: .lcarsPill,
                    checkboxStyle: .lcarsPill,
                    radioStyle: .lcarsPill,
                    sliderThumbStyle: .lcarsPill,
                    sliderTrackStyle: .segmentedPills,
                    progressStyle: .segmentedPills
                )
            ),
            (
                "rule_rail",
                .none,
                SkinControlProfile(
                    switchStyle: .artDecoDiamond,
                    checkboxStyle: .artDecoDiamond,
                    radioStyle: .artDecoDiamond,
                    sliderThumbStyle: .artDecoDiamond,
                    sliderTrackStyle: .hairline,
                    progressStyle: .hairlineRule
                )
            ),
            (
                "liquid_glass",
                .none,
                SkinControlProfile(
                    switchStyle: .frostedGlass,
                    checkboxStyle: .frostedGlass,
                    radioStyle: .frostedGlass,
                    sliderThumbStyle: .frostedGlass,
                    sliderTrackStyle: .rounded,
                    progressStyle: .glassSpecular
                )
            ),
            (
                "m3_expressive",
                .none,
                SkinControlProfile(
                    switchStyle: .m3ExpressivePill,
                    checkboxStyle: .m3ExpressiveBox,
                    radioStyle: .m3ExpressiveRing,
                    sliderThumbStyle: .m3ExpressiveBar,
                    sliderTrackStyle: .rounded,
                    progressStyle: .softRounded
                )
            ),
            (
                "mac_aqua",
                .none,
                SkinControlProfile(
                    switchStyle: .aquaGel,
                    checkboxStyle: .aquaGel,
                    radioStyle: .aquaGel,
                    sliderThumbStyle: .aquaOrb,
                    sliderTrackStyle: .rounded,
                    progressStyle: .macAquaGel
                )
            ),
            (
                "orbital",
                .none,
                SkinControlProfile(
                    switchStyle: .orbitalBeacon,
                    checkboxStyle: .orbitalBeacon,
                    radioStyle: .orbitalBeacon,
                    sliderThumbStyle: .orbitalBeacon,
                    sliderTrackStyle: .rounded,
                    progressStyle: .glassSpecular
                )
            ),
            (
                "pipboy",
                .none,
                SkinControlProfile(
                    switchStyle: .terminalBracket,
                    checkboxStyle: .terminalBox,
                    radioStyle: .terminalRing,
                    sliderThumbStyle: .terminalBlock,
                    sliderTrackStyle: .segmentedBlocks,
                    progressStyle: .segmentedBlocks
                )
            ),
            (
                "psp_xmb",
                .none,
                SkinControlProfile(
                    switchStyle: .xmbLine,
                    checkboxStyle: .xmbGlow,
                    radioStyle: .xmbRing,
                    sliderThumbStyle: .xmbOrb,
                    sliderTrackStyle: .rounded,
                    progressStyle: .glassSpecular
                )
            ),
            ("skeuomorph", .none, .skeuomorph),
            (
                "stargate",
                .symmetricFourCorner,
                SkinControlProfile(
                    switchStyle: .stargateChamfer,
                    checkboxStyle: .stargateChamfer,
                    radioStyle: .stargateChamfer,
                    sliderThumbStyle: .stargateChamfer,
                    sliderTrackStyle: .chamfered,
                    progressStyle: .chamferedHud
                )
            ),
            ("swiss", .none, .swissGrid),
            (
                "metro",
                .none,
                SkinControlProfile(
                    switchStyle: .metroBlock,
                    checkboxStyle: .metroSquare,
                    radioStyle: .metroRing,
                    sliderThumbStyle: .metroBar,
                    sliderTrackStyle: .sharp,
                    progressStyle: .sharpBlock
                )
            ),
            (
                "win95",
                .none,
                SkinControlProfile(
                    switchStyle: .win95Bevel,
                    checkboxStyle: .win95Inset,
                    radioStyle: .win95Inset,
                    sliderThumbStyle: .win95Bevel,
                    sliderTrackStyle: .sharp,
                    progressStyle: .retroBevel
                )
            ),
            (
                "winamp",
                .none,
                SkinControlProfile(
                    switchStyle: .winampLed,
                    checkboxStyle: .winampLed,
                    radioStyle: .winampLed,
                    sliderThumbStyle: .winampFader,
                    sliderTrackStyle: .sharp,
                    progressStyle: .retroBevel
                )
            ),
        ]

        XCTAssertEqual(expectedPacks.count, 21)
        for entry in expectedPacks {
            XCTAssertEqual(
                SkinControlProfile.resolve(forLayoutKey: entry.key, highContrast: false),
                entry.profile,
                "Unexpected controlProfile for \(entry.key)"
            )
            XCTAssertEqual(
                ChamferMode.forLayoutKey(entry.key),
                entry.chamfer,
                "Unexpected chamferMode for \(entry.key)"
            )
        }

        // Verify every shipped LayoutPack exposes matching controlProfile and chamferMode
        for pack in LayoutPacks.all {
            XCTAssertEqual(
                pack.controlProfile,
                SkinControlProfile.resolve(forLayoutKey: pack.key, highContrast: false)
            )
            XCTAssertEqual(pack.chamferMode, ChamferMode.forLayoutKey(pack.key, card: pack.semanticLook.card))
        }
    }

    func testLiquidGlassHighContrastDowngradesFrostedControlsToDock() {
        let standard = LayoutPacks.liquidGlass.controlProfile(highContrast: false)
        XCTAssertEqual(standard.switchStyle, .frostedGlass)
        XCTAssertEqual(standard.checkboxStyle, .frostedGlass)
        XCTAssertEqual(standard.radioStyle, .frostedGlass)
        XCTAssertEqual(standard.sliderThumbStyle, .frostedGlass)
        XCTAssertEqual(standard.sliderTrackStyle, .rounded)
        XCTAssertEqual(standard.progressStyle, .glassSpecular)

        let highContrast = LayoutPacks.liquidGlass.controlProfile(highContrast: true)
        XCTAssertEqual(highContrast, .dockDefault)
        XCTAssertEqual(
            SkinControlProfile.resolve(forLayoutKey: "modern_glass", highContrast: true),
            .dockDefault
        )
    }

    func testChamferCutBoundsAndFloaterBorderWidthOverload() {
        XCTAssertEqual(ChamferMode.asymmetricTwoCorner.cutSizePt(for: .card), 8)
        XCTAssertEqual(ChamferMode.asymmetricTwoCorner.cutSizePt(for: .tile), 8)
        XCTAssertEqual(ChamferMode.asymmetricTwoCorner.cutSizePt(for: .feed), 8)
        XCTAssertEqual(ChamferMode.asymmetricTwoCorner.cutSizePt(for: .panel), 8)
        XCTAssertEqual(ChamferMode.asymmetricTwoCorner.cutSizePt(for: .badge), 4)

        XCTAssertEqual(ChamferMode.symmetricFourCorner.cutSizePt(for: .card), 6)
        XCTAssertEqual(ChamferMode.symmetricFourCorner.cutSizePt(for: .tile), 5)
        XCTAssertEqual(ChamferMode.symmetricFourCorner.cutSizePt(for: .feed), 6)
        XCTAssertEqual(ChamferMode.symmetricFourCorner.cutSizePt(for: .panel), 8)
        XCTAssertEqual(ChamferMode.symmetricFourCorner.cutSizePt(for: .badge), 4)
        XCTAssertEqual(ChamferMode.none.cutSizePt(for: .card), 0)

        XCTAssertEqual(
            ChamferMode.cornerTickStrokeWidthPt(
                baseWidthPt: 0.5,
                controlBorderWidthPt: 1,
                highContrast: false
            ),
            1
        )
        XCTAssertEqual(
            ChamferMode.cornerTickStrokeWidthPt(
                baseWidthPt: 0.5,
                controlBorderWidthPt: 1,
                highContrast: true
            ),
            2
        )

        XCTAssertEqual(
            HighContrastOverlayBorderPolicy.floaterBorderWidthPt(
                windowChromeBorderWidthPt: 1,
                isSweepDesk: false,
                chamferMode: .asymmetricTwoCorner,
                isBorderlessTonal: false,
                highContrast: true
            ),
            1.25
        )
        XCTAssertEqual(
            HighContrastOverlayBorderPolicy.floaterBorderWidthPt(
                windowChromeBorderWidthPt: 1,
                isSweepDesk: false,
                chamferMode: .none,
                isBorderlessTonal: false,
                highContrast: true
            ),
            2
        )
    }

    func testControlBorderWidthPolicySubsumesCompactDockAndEditorialRadioFloors() {
        XCTAssertEqual(ControlBorderWidthPolicy.baseMinWidthPt, 1)
        XCTAssertEqual(ControlBorderWidthPolicy.highContrastMinWidthPt, 2)
        XCTAssertEqual(ControlBorderWidthPolicy.resolve(controlBorderWidthPt: 0.5), 1)
        XCTAssertEqual(ControlBorderWidthPolicy.resolve(controlBorderWidthPt: 1, highContrast: true), 2)
        XCTAssertEqual(ControlBorderWidthPolicy.resolve(controlBorderWidthPt: 1, baseWidthPt: 1.5), 1.5)

        XCTAssertEqual(
            ControlBorderWidthPolicy.editorialRadioBorderWidthPt(
                controlBorderWidthPt: 1,
                selected: true
            ),
            1.5
        )
        XCTAssertEqual(
            ControlBorderWidthPolicy.editorialRadioBorderWidthPt(
                controlBorderWidthPt: 1,
                selected: false
            ),
            1
        )
        XCTAssertEqual(
            ControlBorderWidthPolicy.editorialRadioBorderWidthPt(
                controlBorderWidthPt: 1,
                selected: true,
                highContrast: true
            ),
            2
        )

        XCTAssertEqual(ControlBorderWidthPolicy.segmentedBlockCornerRadiusPt(for: .bottomTerminal), 2)
        XCTAssertEqual(ControlBorderWidthPolicy.segmentedBlockCornerRadiusPt(for: .pipBoy), 0)
        XCTAssertEqual(ControlBorderWidthPolicy.segmentedBlockStrokeWidthPt(controlBorderWidthPt: 0.5), 1)
        XCTAssertEqual(
            ControlBorderWidthPolicy.segmentedBlockStrokeWidthPt(
                controlBorderWidthPt: 1,
                highContrast: true
            ),
            2
        )

        let compact = ControlBorderWidthPolicy.compactDockWidths(
            controlBorderWidthPt: 1,
            radioSelected: true
        )
        let legacy = CompactDockControlBorderPolicy.widths(
            controlBorderWidthPt: 1,
            radioSelected: true
        )
        XCTAssertEqual(compact.switchPt, legacy.switchPt)
        XCTAssertEqual(compact.checkboxPt, legacy.checkboxPt)
        XCTAssertEqual(compact.radioPt, legacy.radioPt)
        XCTAssertEqual(compact.sliderThumbPt, legacy.sliderThumbPt)
    }

    func testSearchInputPresetPolicyAndThemedSearchTextFieldDefaults() {
        XCTAssertTrue(SearchInputPresetPolicy.singleLineDefault)
        XCTAssertEqual(SearchInputPresetPolicy.submitAction, "search")
        XCTAssertEqual(SearchInputPresetPolicy.resolveUnspecifiedActionTo, "search")
        XCTAssertTrue(SearchInputPresetPolicy.defaultDismissesKeyboard)
        XCTAssertTrue(SearchInputPresetPolicy.defaultClearsFocus)
        XCTAssertTrue(SearchInputPresetPolicy.defaultPreservesQuery)
        XCTAssertTrue(SearchInputPresetPolicy.supportsCustomOnSearch)

        XCTAssertEqual(
            SearchInputPresetPolicy.resolveSubmitOutcome(hasCustomOnSearch: false),
            .dismissKeyboardAndClearFocus
        )
        XCTAssertEqual(
            SearchInputPresetPolicy.resolveSubmitOutcome(hasCustomOnSearch: true),
            .invokeCustomOnSearch
        )

        var query = ""
        let binding = Binding(get: { query }, set: { query = $0 })
        let field = ThemedSearchTextField("Search", text: binding)
        XCTAssertTrue(field.singleLine)
        XCTAssertNil(field.onSearch)
    }
}
