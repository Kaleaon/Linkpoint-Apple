import Foundation
@testable import LinkpointCore
import XCTest

final class SkinContractsV2ComplianceTests: XCTestCase {
    private func loadJSONResource(named name: String) throws -> [String: Any] {
        guard let url = Bundle.module.url(forResource: name, withExtension: "json") else {
            XCTFail("Missing bundled resource \(name).json")
            return [:]
        }
        let data = try Data(contentsOf: url)
        let parsed = try JSONSerialization.jsonObject(with: data)
        return try XCTUnwrap(parsed as? [String: Any])
    }

    func testGeneratedDensityTokensMatchCanonicalSchemaV7() throws {
        let bundle = try loadJSONResource(named: "canonical-tokens")
        XCTAssertEqual(bundle["schemaVersion"] as? Int, GeneratedDesignTokens.schemaVersion)
        XCTAssertEqual(bundle["sourceCommit"] as? String, GeneratedDesignTokens.sourceCommit)
        XCTAssertEqual(bundle["contentHash"] as? String, GeneratedDesignTokens.contentHash)

        let density = try XCTUnwrap(bundle["densityTokens"] as? [String: Any])
        XCTAssertEqual(density["minTouchTarget"] as? Double, GeneratedDesignTokens.Density.minTouchTargetPt)

        let tiers = try XCTUnwrap(density["tiers"] as? [String: [String: Any]])
        let pairs: [(String, DensityTokenPolicy.Profile)] = [
            ("COMPACT", .compact),
            ("STANDARD", .standard),
            ("COMFORTABLE", .comfortable),
        ]
        for (tierName, profile) in pairs {
            let expected = try XCTUnwrap(tiers[tierName])
            let actual = DensityTokenPolicy.tokens(profile: profile)
            XCTAssertEqual(actual.controlHorizontalPaddingPt, expected["controlHorizontalPadding"] as? Double)
            XCTAssertEqual(actual.controlVerticalPaddingPt, expected["controlVerticalPadding"] as? Double)
            XCTAssertEqual(actual.textButtonHorizontalPaddingPt, expected["textButtonHorizontalPadding"] as? Double)
            XCTAssertEqual(actual.menuItemHorizontalPaddingPt, expected["menuItemHorizontalPadding"] as? Double)
            XCTAssertEqual(actual.menuItemVerticalPaddingPt, expected["menuItemVerticalPadding"] as? Double)
            XCTAssertEqual(actual.rowVerticalPaddingPt, expected["rowVerticalPadding"] as? Double)
            XCTAssertEqual(actual.microSpacingPt, expected["microSpacing"] as? Double)
            XCTAssertEqual(actual.compactSpacingPt, expected["compactSpacing"] as? Double)
            XCTAssertEqual(actual.listSpacingPt, expected["listSpacing"] as? Double)
            XCTAssertEqual(actual.screenPaddingPt, expected["screenPadding"] as? Double)
            XCTAssertEqual(actual.cardPaddingPt, expected["cardPadding"] as? Double)
            XCTAssertEqual(actual.sectionSpacingPt, expected["sectionSpacing"] as? Double)
            XCTAssertEqual(actual.minTouchTargetPt, expected["minTouchTarget"] as? Double)
            XCTAssertEqual(actual.hudChipHorizontalPaddingPt, expected["hudChipHorizontalPadding"] as? Double)
            XCTAssertEqual(actual.hudChipIconGapPt, expected["hudChipIconGap"] as? Double)
        }
    }

    func testGeneratedTactileBevelTokensMatchCanonicalSchemaV7() throws {
        let bundle = try loadJSONResource(named: "canonical-tokens")
        let bevel = try XCTUnwrap(bundle["tactileBevel"] as? [String: Any])

        XCTAssertEqual(bevel["disabledAlphaScale"] as? Double, GeneratedDesignTokens.TactileBevel.disabledAlphaScale)
        XCTAssertEqual(
            bevel["highContrastAlphaScale"] as? Double,
            GeneratedDesignTokens.TactileBevel.highContrastAlphaScale
        )
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy.rimWidthPt(highContrast: false, controlBorderWidthPt: 1),
            bevel["normalRimWidth"] as? Double
        )
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy.rimWidthPt(highContrast: true, controlBorderWidthPt: 1),
            bevel["highContrastRimWidthFloor"] as? Double
        )

        let raised = try XCTUnwrap(bevel["raised"] as? [String: [String: Any]])
        let raisedLight = try XCTUnwrap(raised["light"])
        let alphas = SkeuomorphBevelEnabledPolicy.paletteAlphas(
            isLight: true,
            raised: true,
            enabled: true,
            highContrast: false
        )
        XCTAssertEqual(alphas.topSheen, raisedLight["topSheen"] as? Double ?? -1, accuracy: 1e-9)
        XCTAssertEqual(alphas.bottomSheen, raisedLight["bottomSheen"] as? Double ?? -1, accuracy: 1e-9)
        XCTAssertEqual(alphas.topArc, raisedLight["topArc"] as? Double ?? -1, accuracy: 1e-9)
        XCTAssertEqual(alphas.bottomArc, raisedLight["bottomArc"] as? Double ?? -1, accuracy: 1e-9)
    }

    func testSkinContractsV2InvariantsHold() throws {
        let tokens = try loadJSONResource(named: "canonical-tokens")
        let v2 = try loadJSONResource(named: "skin-contracts.v2")

        XCTAssertEqual(v2["schemaVersion"] as? Int, 2)
        XCTAssertEqual(v2["sourceCommit"] as? String, tokens["sourceCommit"] as? String)

        let banner = try XCTUnwrap(v2["inlineStatusBanner"] as? [String: Any])
        let tones = try XCTUnwrap(banner["tones"] as? [String: Any])
        XCTAssertEqual(Set(tones.keys), ["ERROR", "WARNING", "POSITIVE", "PRIMARY", "NEUTRAL"])

        let surfaces = try XCTUnwrap(
            (v2["tactileBevelSurfaces"] as? [String: Any])?["forwardingSurfaces"] as? [[String: Any]]
        )
        XCTAssertEqual(surfaces.count, SkeuomorphBevelEnabledPolicy.Surface.allCases.count)

        let contrast = try XCTUnwrap(v2["themeContrastPolicies"] as? [String: [String: Any]])
        XCTAssertEqual(contrast["macAqua"]?["highContrastTextFloor"] as? Double, 7.0)
        XCTAssertEqual(contrast["macAqua"]?["highContrastChromeFloor"] as? Double, 4.5)

        let semantics = try XCTUnwrap(v2["controlSemantics"] as? [String: [String: Any]])
        XCTAssertEqual(semantics["themedButtonStateSemantics"]?["checkedAndSelectedMutuallyExclusive"] as? Bool, true)
        XCTAssertEqual(semantics["themedTextFieldErrorPolicy"]?["errorIsColorOnly"] as? Bool, false)

        let layouts = try XCTUnwrap(v2["adaptiveLayouts"] as? [String: [String: Any]])
        XCTAssertEqual(layouts["adaptiveSplitCockpit"]?["wideLayoutMinWidth"] as? Double, 840.0)
        XCTAssertEqual(layouts["adaptiveSplitCockpit"]?["minPaneWidth"] as? Double, 320.0)
        XCTAssertEqual(layouts["adaptiveSplitCockpit"]?["maxPaneWidth"] as? Double, 420.0)
    }
}
