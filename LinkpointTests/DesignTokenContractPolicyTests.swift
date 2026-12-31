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
        XCTAssertEqual(DesignTokenContractPolicy.schemaVersion, 4)
        XCTAssertEqual(DesignTokenContractPolicy.totalPaletteCount, 64)
        XCTAssertEqual(DesignTokenContractPolicy.canonicalPaletteKeys.count, 64)
        XCTAssertEqual(DesignTokenContractPolicy.extensionPaletteKeys.count, 0)
        XCTAssertEqual(DesignTokenContractPolicy.totalLayoutCount, 21)
        XCTAssertEqual(DesignTokenContractPolicy.canonicalLayoutKeys.count, 21)
        XCTAssertEqual(DesignTokenContractPolicy.extensionLayoutKeys.count, 0)
        XCTAssertEqual(DesignTokenContractPolicy.familyTotals.values.reduce(0, +), 64)
        XCTAssertEqual(Set(DesignTokenContractPolicy.canonicalPaletteKeys)
            .intersection(DesignTokenContractPolicy.extensionPaletteKeys).count, 0)
        XCTAssertEqual(Palettes.all.count, 64)
        XCTAssertEqual(LayoutPacks.all.count, 21)
    }

    func testIosGapIsZero() {
        XCTAssertTrue(DesignTokenContractPolicy.iosMissingPaletteKeys.isEmpty)
        XCTAssertTrue(DesignTokenContractPolicy.iosMissingLayoutKeys.isEmpty)
        XCTAssertEqual(64 - DesignTokenContractPolicy.iosMissingPaletteKeys.count,
                       DesignTokenContractPolicy.iosPresentPaletteCount)
        XCTAssertEqual(21 - DesignTokenContractPolicy.iosMissingLayoutKeys.count,
                       DesignTokenContractPolicy.iosPresentLayoutCount)
        XCTAssertTrue(DesignTokenContractPolicy.isPresentOnIosPalette("vaporwave"))
        XCTAssertTrue(DesignTokenContractPolicy.isPresentOnIosPalette("bauhaus"))
        XCTAssertTrue(DesignTokenContractPolicy.isPresentOnIosPalette("ink"))
        XCTAssertTrue(DesignTokenContractPolicy.isPresentOnIosLayout("swiss"))
        XCTAssertTrue(DesignTokenContractPolicy.isPresentOnIosLayout("brutalist"))
        XCTAssertTrue(DesignTokenContractPolicy.isPresentOnIosLayout("skeuomorph"))
        XCTAssertTrue(DesignTokenContractPolicy.isPresentOnIosLayout("cyberpunk"))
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
        XCTAssertTrue(DesignTokenContractPolicy.isCanonicalLayout("polished"))
        XCTAssertTrue(DesignTokenContractPolicy.isCanonicalPalette("pipboy"))
        XCTAssertTrue(DesignTokenContractPolicy.isCanonicalPalette("cyberv"))
    }

    func testExplicitSurfaceTokensAndForceVoidPrecedence() {
        let ink = Palettes.byKey("ink")
        XCTAssertEqual(ink.surfaceTokens.count, 7)
        let normalScheme = buildLinkpointScheme(palette: ink, layout: LayoutPacks.terminal)
        XCTAssertEqual(normalScheme.surfaceContainer, ink.surfaceColor("surfaceContainer"))
        XCTAssertEqual(normalScheme.surfaceContainerLowest, ink.surfaceColor("surfaceContainerLowest"))

        let voidScheme = buildLinkpointScheme(palette: ink, layout: LayoutPacks.lcars)
        XCTAssertEqual(voidScheme.background, .black)
        XCTAssertEqual(voidScheme.surfaceContainer, LinkpointRGB(hex: 0xFF0E0E14))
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
