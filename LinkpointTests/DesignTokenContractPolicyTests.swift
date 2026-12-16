// Mirror cycle 478 (iOS): Android PR #235 design-token codegen
// contract. Behaviour tests only; UNVERIFIED-ON-APPLE, Appetize owed.
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
    @testable import LinkpointTestContracts
#else
    @testable import Linkpoint
#endif

final class DesignTokenContractPolicyTests: XCTestCase {
    func testCatalogueCounts() {
        XCTAssertEqual(DesignTokenContractPolicy.totalPaletteCount, 62)
        XCTAssertEqual(DesignTokenContractPolicy.canonicalPaletteKeys.count, 43)
        XCTAssertEqual(DesignTokenContractPolicy.extensionPaletteKeys.count, 19)
        XCTAssertEqual(DesignTokenContractPolicy.totalLayoutCount, 21)
        XCTAssertEqual(DesignTokenContractPolicy.canonicalLayoutKeys.count, 13)
        XCTAssertEqual(DesignTokenContractPolicy.extensionLayoutKeys.count, 8)
        XCTAssertEqual(DesignTokenContractPolicy.familyTotals.values.reduce(0, +), 62)
        XCTAssertEqual(Set(DesignTokenContractPolicy.canonicalPaletteKeys)
            .intersection(DesignTokenContractPolicy.extensionPaletteKeys).count, 0)
    }

    func testIosGapIsExact() {
        XCTAssertEqual(DesignTokenContractPolicy.iosMissingPaletteKeys,
                       ["vaporwave", "retro_os", "cassette", "bauhaus",
                        "midcentury", "vaulttec"])
        XCTAssertEqual(DesignTokenContractPolicy.iosMissingLayoutKeys,
                       ["swiss", "brutalist", "skeuomorph", "cyberpunk"])
        XCTAssertEqual(62 - DesignTokenContractPolicy.iosMissingPaletteKeys.count,
                       DesignTokenContractPolicy.iosPresentPaletteCount)
        XCTAssertEqual(21 - DesignTokenContractPolicy.iosMissingLayoutKeys.count,
                       DesignTokenContractPolicy.iosPresentLayoutCount)
        XCTAssertFalse(DesignTokenContractPolicy.isPresentOnIosPalette("vaporwave"))
        XCTAssertTrue(DesignTokenContractPolicy.isPresentOnIosPalette("ink"))
        XCTAssertFalse(DesignTokenContractPolicy.isPresentOnIosLayout("swiss"))
    }

    func testAliasResolutionAndFallbacks() {
        XCTAssertEqual(DesignTokenContractPolicy.resolveLayoutKey("art_deco"), "rule_rail")
        XCTAssertEqual(DesignTokenContractPolicy.resolveLayoutKey("modern_glass"), "liquid_glass")
        XCTAssertEqual(DesignTokenContractPolicy.resolveLayoutKey("material3"), "m3_expressive")
        XCTAssertEqual(DesignTokenContractPolicy.resolvePaletteKey("pipboy"), "pipboy_green")
        XCTAssertNil(DesignTokenContractPolicy.resolveLayoutKey("unknown"))
        XCTAssertNil(DesignTokenContractPolicy.resolvePaletteKey(nil))
        XCTAssertNil(DesignTokenContractPolicy.resolvePaletteKey("  "))
        XCTAssertEqual(DesignTokenContractPolicy.layoutKeyOrDefault("unknown"), "polished")
        XCTAssertEqual(DesignTokenContractPolicy.paletteKeyOrDefault(nil), "ink")
        XCTAssertTrue(DesignTokenContractPolicy.isCanonicalLayout("art_deco"))
        XCTAssertFalse(DesignTokenContractPolicy.isCanonicalLayout("polished"))
        XCTAssertTrue(DesignTokenContractPolicy.isCanonicalPalette("pipboy"))
        XCTAssertFalse(DesignTokenContractPolicy.isCanonicalPalette("cyberv"))
    }

    func testSurfacePrecedence() {
        XCTAssertEqual(DesignTokenContractPolicy.surfaceTokenOrder.count, 7)
        for token in DesignTokenContractPolicy.surfaceTokenOrder {
            XCTAssertEqual(DesignTokenContractPolicy.surfaceSource(
                token: token, forceVoid: true, hasExplicit: true,
                effectiveLight: false
            ), .voidOverride)
            XCTAssertEqual(DesignTokenContractPolicy.surfaceSource(
                token: token, forceVoid: false, hasExplicit: true,
                effectiveLight: false
            ), .explicit)
        }
        XCTAssertEqual(DesignTokenContractPolicy.surfaceSource(
            token: "surfaceContainerLow", forceVoid: false,
            hasExplicit: false, effectiveLight: false
        ), .derivedBlendLow)
        XCTAssertEqual(DesignTokenContractPolicy.surfaceSource(
            token: "surfaceBright", forceVoid: false,
            hasExplicit: false, effectiveLight: true
        ), .derivedWhite)
        XCTAssertNil(DesignTokenContractPolicy.surfaceSource(
            token: "bogus", forceVoid: false, hasExplicit: false,
            effectiveLight: false
        ))
    }

    func testTokenFixesAndDrift() {
        XCTAssertEqual(DesignTokenContractPolicy.ruleRailCornerPt, 0)
        XCTAssertTrue(DesignTokenContractPolicy.pressBodyFontIsSerif)
        XCTAssertEqual(DesignTokenContractPolicy.newCanonicalLayoutNames["swiss"],
                       "Swiss Grid")
        XCTAssertEqual(DesignTokenContractPolicy.driftVerdict(
            generatedMatchesSnapshot: true, file: "x.swift"
        ), .inSync)
        XCTAssertEqual(DesignTokenContractPolicy.driftVerdict(
            generatedMatchesSnapshot: false, file: "x.swift"
        ),
        .drifted(file: "x.swift"))
    }
}
