// LoginPackChromeTests.swift — Mirror cycle 358 (STAGED, not landed)
//
// 22 XCTest cases pinning the cycle-358 login pack chrome
// (LoginPackChrome.swift) against the Android source
// (LoginScreen.kt at a60b1d1c, blob
// 1c75ea8fae77a5dd0171a593657753d2eeff7c86): header strings,
// header geometry, container geometry, arm mapping for all 12
// NavChrome cases, accessibility identifiers, and the
// Pip-Boy-only CRT mount rule.
//
// NOT executed here — no Xcode on this VM. Apple proof pending:
// these run over the landed head on Appetize, like the
// cycle-234 D220 proof (run 159, GREEN).

#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif
import XCTest

final class LoginPackChromeTests: XCTestCase {
    // MARK: - Header strings (LoginScreen.kt:342,348,383,395,408)

    func testPipBoyTitle() {
        XCTAssertEqual(LoginPackChromeSpec.pipBoyTitle, "[ LINKPOINT OS // SIGN IN ]")
    }

    func testPipBoyCrtBadges() {
        XCTAssertEqual(LoginPackChromeSpec.pipBoyCrtOnBadge, "CRT:ON")
        XCTAssertEqual(LoginPackChromeSpec.pipBoyCrtOffBadge, "CRT:OFF")
    }

    func testStargateTitle() {
        XCTAssertEqual(LoginPackChromeSpec.stargateTitle, "SGC DIALING CONSOLE // GRID LINK")
    }

    func testLiquidGlassTitle() {
        XCTAssertEqual(LoginPackChromeSpec.liquidGlassTitle, "Liquid Glass · Grid Access")
    }

    func testM3ExpressiveTitle() {
        XCTAssertEqual(LoginPackChromeSpec.m3ExpressiveTitle, "EXPRESSIVE VIEWER")
    }

    // MARK: - Header geometry (LoginScreen.kt:327-413)

    func testHeaderStackSpacing() {
        XCTAssertEqual(LoginPackChromeSpec.headerStackSpacing, 6)
    }

    func testPipBoyDivider() {
        XCTAssertEqual(LoginPackChromeSpec.pipBoyDividerThickness, 1.5)
        XCTAssertEqual(LoginPackChromeSpec.pipBoyDividerAlpha, 0.72, accuracy: 0.001)
    }

    func testStargateChevronRow() {
        XCTAssertEqual(LoginPackChromeSpec.stargateChevronCount, 7)
        XCTAssertEqual(LoginPackChromeSpec.stargateChevronSpacing, 4)
        XCTAssertEqual(LoginPackChromeSpec.stargateChevronCentreHeight, 6)
        XCTAssertEqual(LoginPackChromeSpec.stargateChevronHeight, 4)
        XCTAssertEqual(LoginPackChromeSpec.stargateChevronCornerRadius, 1)
        // Primary at idx 0 / 3 / 6 — the centre chevron (idx 3)
        // is both primary AND the tall one.
        XCTAssertEqual(LoginPackChromeSpec.stargatePrimaryChevronIndices, [0, 3, 6])
        XCTAssertTrue(LoginPackChromeSpec.stargatePrimaryChevronIndices.contains(3))
        XCTAssertEqual(LoginPackChromeSpec.stargateSecondaryChevronAlpha, 0.55, accuracy: 0.001)
    }

    func testPillHeaderGeometry() {
        XCTAssertEqual(LoginPackChromeSpec.pillHeaderCornerRadius, 999)
        XCTAssertEqual(LoginPackChromeSpec.pillHeaderHorizontalPadding, 12)
        XCTAssertEqual(LoginPackChromeSpec.pillHeaderVerticalPadding, 4)
        XCTAssertEqual(LoginPackChromeSpec.liquidGlassPillFillAlpha, 0.52, accuracy: 0.001)
        XCTAssertEqual(LoginPackChromeSpec.liquidGlassPillBorderWidth, 1)
        XCTAssertEqual(LoginPackChromeSpec.liquidGlassPillBorderAlpha, 0.18, accuracy: 0.001)
    }

    // MARK: - Container geometry (LoginScreen.kt:840-900)

    func testContainerInnerSpacing() {
        XCTAssertEqual(LoginPackChromeSpec.containerInnerSpacing, 12)
    }

    func testPipBoyContainer() {
        XCTAssertEqual(LoginPackChromeSpec.pipBoyContainerCornerRadius, 3)
        XCTAssertEqual(LoginPackChromeSpec.pipBoyContainerBorderWidth, 1.5)
        XCTAssertEqual(LoginPackChromeSpec.pipBoyContainerBorderAlpha, 0.78, accuracy: 0.001)
        XCTAssertEqual(LoginPackChromeSpec.pipBoyContainerPadding, 20)
    }

    func testStargateContainer() {
        XCTAssertEqual(LoginPackChromeSpec.stargateContainerCornerRadius, 4)
        XCTAssertEqual(LoginPackChromeSpec.stargateContainerBorderWidth, 1.5)
        XCTAssertEqual(LoginPackChromeSpec.stargateContainerBorderAlpha, 0.60, accuracy: 0.001)
        XCTAssertEqual(LoginPackChromeSpec.stargateContainerPadding, 20)
    }

    func testLiquidGlassContainer() {
        XCTAssertEqual(LoginPackChromeSpec.liquidGlassContainerCornerRadius, 28)
        XCTAssertEqual(LoginPackChromeSpec.liquidGlassContainerBorderWidth, 1)
        XCTAssertEqual(LoginPackChromeSpec.liquidGlassContainerBorderAlpha, 0.22, accuracy: 0.001)
        XCTAssertEqual(LoginPackChromeSpec.liquidGlassContainerPadding, 22)
        XCTAssertEqual(LoginPackChromeSpec.liquidGlassContainerFillAlpha, 0.86, accuracy: 0.001)
    }

    func testM3ExpressiveContainer() {
        XCTAssertEqual(LoginPackChromeSpec.m3ExpressiveContainerCornerRadius, 24)
        XCTAssertEqual(LoginPackChromeSpec.m3ExpressiveContainerBorderWidth, 1)
        XCTAssertEqual(LoginPackChromeSpec.m3ExpressiveContainerBorderAlpha, 0.75, accuracy: 0.001)
        XCTAssertEqual(LoginPackChromeSpec.m3ExpressiveContainerPadding, 22)
    }

    // MARK: - Arm mapping (all 12 NavChrome cases)

    func testHeaderArmForNewPacks() {
        XCTAssertEqual(LoginPackChromeArm.headerArm(for: .pipBoy), .pipBoy)
        XCTAssertEqual(LoginPackChromeArm.headerArm(for: .stargateCommand), .stargateCommand)
        XCTAssertEqual(LoginPackChromeArm.headerArm(for: .liquidGlass), .liquidGlass)
        XCTAssertEqual(LoginPackChromeArm.headerArm(for: .m3Expressive), .m3Expressive)
    }

    func testHeaderArmForLegacyChromes() {
        // The eight legacy chromes keep their existing header —
        // the header view renders EmptyView for every one of them.
        for chrome: NavChrome in [.bottomDock, .bottomTerminal, .lcarsSplitFrame,
                                  .topPivot, .leftRail, .bottomEditorial,
                                  .orbitalHud, .compactDock] {
            XCTAssertEqual(LoginPackChromeArm.headerArm(for: chrome), .legacy,
                           "legacy chrome \(chrome) must map to .legacy")
        }
    }

    func testAllTwelveChromesMapped() {
        // LayoutPacks.all carries all 12 packs; every one maps to
        // exactly one arm, and exactly four map to a new-pack arm.
        let arms = LayoutPacks.all.map { LoginPackChromeArm.headerArm(for: $0.navChrome) }
        XCTAssertEqual(arms.count, 12)
        XCTAssertEqual(arms.filter { $0 != .legacy }.count, 4)
        XCTAssertEqual(arms.filter { $0 == .legacy }.count, 8)
    }

    // MARK: - Accessibility identifiers (Android testTags)

    func testHeaderIdentifiersMatchAndroidTestTags() {
        XCTAssertEqual(LoginPackChromeSpec.pipBoyHeaderIdentifier, "login_header_pipboy")
        XCTAssertEqual(LoginPackChromeSpec.stargateHeaderIdentifier, "login_header_stargate")
        XCTAssertEqual(LoginPackChromeSpec.liquidGlassHeaderIdentifier, "login_header_liquid_glass")
        XCTAssertEqual(LoginPackChromeSpec.m3ExpressiveHeaderIdentifier, "login_header_m3_expressive")
    }

    func testHeaderIdentifiersAreUnique() {
        let ids = [LoginPackChromeSpec.pipBoyHeaderIdentifier,
                   LoginPackChromeSpec.stargateHeaderIdentifier,
                   LoginPackChromeSpec.liquidGlassHeaderIdentifier,
                   LoginPackChromeSpec.m3ExpressiveHeaderIdentifier]
        XCTAssertEqual(Set(ids).count, ids.count)
    }

    // MARK: - CRT mount rule (LoginScreen.kt:1082, cycle-353 reconciliation)

    func testCrtMountsForPipBoyOnly() {
        XCTAssertTrue(LoginPackChromeSpec.mountsCrtOverlay(for: .pipBoy))
        for chrome: NavChrome in [.bottomDock, .bottomTerminal, .lcarsSplitFrame,
                                  .topPivot, .leftRail, .bottomEditorial,
                                  .orbitalHud, .compactDock, .stargateCommand,
                                  .liquidGlass, .m3Expressive] {
            XCTAssertFalse(LoginPackChromeSpec.mountsCrtOverlay(for: chrome),
                           "CRT must not mount for \(chrome)")
        }
    }

    // MARK: - Scope guards (cycle-358 brief)

    func testContainerPaddingPairs() {
        // PIP_BOY / STARGATE share 20; LIQUID_GLASS / M3 share 22.
        XCTAssertEqual(LoginPackChromeSpec.pipBoyContainerPadding,
                       LoginPackChromeSpec.stargateContainerPadding)
        XCTAssertEqual(LoginPackChromeSpec.liquidGlassContainerPadding,
                       LoginPackChromeSpec.m3ExpressiveContainerPadding)
        XCTAssertNotEqual(LoginPackChromeSpec.pipBoyContainerPadding,
                          LoginPackChromeSpec.liquidGlassContainerPadding)
    }

    func testPipBoyAndStargateBorderWidthsMatch() {
        // Both new terminal-style packs use a 1.5 border; both
        // glass/expressive packs use 1.
        XCTAssertEqual(LoginPackChromeSpec.pipBoyContainerBorderWidth,
                       LoginPackChromeSpec.stargateContainerBorderWidth)
        XCTAssertEqual(LoginPackChromeSpec.liquidGlassContainerBorderWidth,
                       LoginPackChromeSpec.m3ExpressiveContainerBorderWidth)
    }
}
