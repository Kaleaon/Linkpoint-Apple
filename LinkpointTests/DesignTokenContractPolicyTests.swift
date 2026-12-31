// Schema v6 design-token contract & runtime parity tests.
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
    @testable import LinkpointTestContracts
#else
    @testable import Linkpoint
#endif

final class DesignTokenContractPolicyTests: XCTestCase {
    func testCatalogueCounts() {
        XCTAssertEqual(DesignTokenContractPolicy.schemaVersion, 6)
        XCTAssertEqual(DesignTokenContractPolicy.totalPaletteCount, 64)
        XCTAssertEqual(DesignTokenContractPolicy.canonicalPaletteKeys.count, 64)
        XCTAssertEqual(DesignTokenContractPolicy.extensionPaletteKeys.count, 0)
        XCTAssertEqual(DesignTokenContractPolicy.totalLayoutCount, 21)
        XCTAssertEqual(DesignTokenContractPolicy.canonicalLayoutKeys.count, 21)
        XCTAssertEqual(DesignTokenContractPolicy.extensionLayoutKeys.count, 0)
        XCTAssertEqual(DesignTokenContractPolicy.familyTotals.values.reduce(0, +), 64)
        XCTAssertEqual(Palettes.all.count, 64)
        XCTAssertEqual(LayoutPacks.all.count, 21)
        XCTAssertEqual(Palettes.all.map(\.key), DesignTokenContractPolicy.canonicalPaletteKeys)
        XCTAssertEqual(LayoutPacks.all.map(\.key), DesignTokenContractPolicy.canonicalLayoutKeys)
    }

    func testIosParityHasZeroGap() {
        XCTAssertTrue(DesignTokenContractPolicy.iosMissingPaletteKeys.isEmpty)
        XCTAssertTrue(DesignTokenContractPolicy.iosMissingLayoutKeys.isEmpty)
        XCTAssertEqual(DesignTokenContractPolicy.iosPresentPaletteCount, 64)
        XCTAssertEqual(DesignTokenContractPolicy.iosPresentLayoutCount, 21)
        for key in ["vaporwave", "retro_os", "cassette", "bauhaus", "midcentury", "vaulttec", "lcars_blue", "metro_magenta"] {
            XCTAssertTrue(DesignTokenContractPolicy.isPresentOnIosPalette(key))
            XCTAssertEqual(Palettes.byKey(key).key, key)
        }
        for key in ["swiss", "brutalist", "skeuomorph", "cyberpunk"] {
            XCTAssertTrue(DesignTokenContractPolicy.isPresentOnIosLayout(key))
            XCTAssertEqual(LayoutPacks.byKey(key).key, key)
        }
    }

    func testAliasResolutionAndFallbacks() {
        XCTAssertEqual(DesignTokenContractPolicy.resolveLayoutKey("art_deco"), "rule_rail")
        XCTAssertEqual(DesignTokenContractPolicy.resolveLayoutKey("modern_glass"), "liquid_glass")
        XCTAssertEqual(DesignTokenContractPolicy.resolveLayoutKey("material3"), "m3_expressive")
        XCTAssertEqual(DesignTokenContractPolicy.resolvePaletteKey("pipboy"), "pipboy_green")
        XCTAssertEqual(Palettes.byKey("pipboy").key, "pipboy_green")
        XCTAssertEqual(Palettes.byKey("ink-terminal-modern").key, "ink")
        XCTAssertEqual(LayoutPacks.byKey("art_deco").key, "rule_rail")
        XCTAssertEqual(LayoutPacks.byKey("retro-os").key, "win95")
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
        XCTAssertNotNil(ink.surfaceTokens)
        let normalScheme = buildLinkpointScheme(palette: ink, layout: LayoutPacks.terminal)
        XCTAssertEqual(normalScheme.surfaceContainer, ink.surfaceColor("surfaceContainer"))
        XCTAssertEqual(normalScheme.surfaceContainerLowest, ink.surfaceColor("surfaceContainerLowest"))

        let voidScheme = buildLinkpointScheme(palette: ink, layout: LayoutPacks.lcars)
        XCTAssertEqual(voidScheme.background, .black)
        XCTAssertEqual(voidScheme.surfaceContainer, LinkpointRGB(hex: 0xFF0E0E14))
    }

    func testSurfacePrecedenceAndExplicitSurfaceTokens() {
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

        // Every generated canonical palette carries explicit M3 surfaceTokens.
        for palette in Palettes.all {
            let explicit = try? XCTUnwrap(palette.surfaceTokens, "missing surfaceTokens on \(palette.key)")
            XCTAssertNotNil(explicit)
            let scheme = buildLinkpointScheme(palette: palette, layout: LayoutPacks.polished)
            if let explicit {
                XCTAssertEqual(scheme.surfaceDim, LinkpointRGB(argb: explicit.surfaceDim))
                XCTAssertEqual(scheme.surfaceContainerLowest, LinkpointRGB(argb: explicit.surfaceContainerLowest))
                XCTAssertEqual(scheme.surfaceContainerLow, LinkpointRGB(argb: explicit.surfaceContainerLow))
                XCTAssertEqual(scheme.surfaceContainer, LinkpointRGB(argb: explicit.surfaceContainer))
                XCTAssertEqual(scheme.surfaceContainerHigh, LinkpointRGB(argb: explicit.surfaceContainerHigh))
                XCTAssertEqual(scheme.surfaceContainerHighest, LinkpointRGB(argb: explicit.surfaceContainerHighest))
                XCTAssertEqual(scheme.surfaceBright, LinkpointRGB(argb: explicit.surfaceBright))
            }
        }
    }

    func testSkeuomorphBevelActivatesOnCanonicalSkeuomorphPack() {
        let pack = LayoutPacks.skeuomorph
        XCTAssertEqual(pack.key, "skeuomorph")
        XCTAssertEqual(pack.navChrome, .skeuomorph)
        let state = SkeuomorphBevelEnabledPolicy.liveState(
            layoutKey: pack.key,
            reduceTransparency: false,
            highContrast: false,
            isLight: false
        )
        let plan = SkeuomorphBevelEnabledPolicy.hostPlan(
            for: .textFieldWell,
            state: state,
            cornerRadiusPt: Double(pack.cornerSmall)
        )
        XCTAssertNotNil(plan)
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
