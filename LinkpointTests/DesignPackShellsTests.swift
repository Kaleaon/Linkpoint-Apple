// DesignPackShells tests — mirror cycle 353 (R5), iOS leg, STAGED.
//
// Pins the R5 iOS translation against Android commit a60b1d1c:
// DesignPackShells.kt (blob 81229d7d…) + the Root.kt +340/−41
// dispatch. Mirrors the Android source-text tests where they pin
// values (LinkpointDesignExpansionTest.designPackShellsExpose… /
// rootAndHostWireCrtPreference… / DeclutterUiContractTest) as
// value tests on the Swift tables, plus the dispatch model.
// Runs only once the staged files land (needs the Linkpoint
// target + staged-349..352 files in the tree).

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class DesignPackShellsTests: XCTestCase {
    // MARK: - §0. Tabs

    func testTabsAreSixInTrunkOrder() {
        XCTAssertEqual(DesignPackTab.allCases.count, 6)
        XCTAssertEqual(
            DesignPackTab.allCases.map(\.rawValue),
            ["chat", "people", "radar", "map", "world", "more"]
        )
    }

    func testTabLabelsAreVerbatim() {
        XCTAssertEqual(
            DesignPackTab.allCases.map(\.label),
            ["Chat", "People", "Radar", "Map", "World", "More"]
        )
    }

    func testTabSymbolsAreDistinctAndPinned() {
        XCTAssertEqual(
            DesignPackTab.allCases.map(\.systemImage),
            ["message.fill", "person.2.fill",
             "antenna.radiowaves.left.and.right", "map.fill",
             "cube.fill", "ellipsis"]
        )
    }

    func testTabIdentifiersMirrorAndroidTestTags() {
        XCTAssertEqual(DesignPackTab.chat.identifier, "nav_tab_chat")
        XCTAssertEqual(DesignPackTab.more.identifier, "nav_tab_more")
    }

    func testTabOrdinalsMatchAndroidEnumOrder() {
        XCTAssertEqual(DesignPackTab.chat.ordinal, 0)
        XCTAssertEqual(DesignPackTab.people.ordinal, 1)
        XCTAssertEqual(DesignPackTab.radar.ordinal, 2)
        XCTAssertEqual(DesignPackTab.map.ordinal, 3)
        XCTAssertEqual(DesignPackTab.world.ordinal, 4)
        XCTAssertEqual(DesignPackTab.more.ordinal, 5)
    }

    // MARK: - §1. CRT overlay

    func testCrtLineGeometry() {
        XCTAssertEqual(CrtScanlineOverlayStyle.lineStep, 3)
        XCTAssertEqual(CrtScanlineOverlayStyle.lineWidth, 1)
        XCTAssertEqual(CrtScanlineOverlayStyle.lineYs(forHeight: 10), [0, 3, 6, 9])
        XCTAssertEqual(CrtScanlineOverlayStyle.lineYs(forHeight: 3), [0])
        XCTAssertEqual(CrtScanlineOverlayStyle.lineYs(forHeight: 0), [])
    }

    func testCrtAlphasAreVerbatim() {
        XCTAssertEqual(CrtScanlineOverlayStyle.lightLineAlpha, 0.045)
        XCTAssertEqual(CrtScanlineOverlayStyle.darkLineAlpha, 0.14)
        XCTAssertEqual(CrtScanlineOverlayStyle.lightGlowAlpha, 0.03)
        XCTAssertEqual(CrtScanlineOverlayStyle.darkGlowAlpha, 0.045)
        XCTAssertEqual(CrtScanlineOverlayStyle.lightVignetteAlpha, 0.06)
        XCTAssertEqual(CrtScanlineOverlayStyle.darkVignetteAlpha, 0.22)
    }

    func testCrtGradientGeometry() {
        XCTAssertEqual(CrtScanlineOverlayStyle.clearStop, 0.68)
        XCTAssertEqual(CrtScanlineOverlayStyle.gradientCenterX, 0.5)
        XCTAssertEqual(CrtScanlineOverlayStyle.gradientCenterY, 0.45)
        XCTAssertEqual(CrtScanlineOverlayStyle.radiusFactor, 0.78)
        XCTAssertEqual(
            CrtScanlineOverlayStyle.overlayIdentifier,
            "pipboy_crt_scanline_overlay"
        )
    }

    func testCrtPreferenceDefaultsTrueAndPersists() {
        XCTAssertEqual(CrtEffectsPreference.userDefaultsKey, "crt_effects_enabled")
        XCTAssertTrue(CrtEffectsPreference.defaultValue)
        let suite = UserDefaults(suiteName: "test-crt-\(UUID().uuidString)")!
        let pref = CrtEffectsPreference(defaults: suite)
        XCTAssertTrue(pref.isEnabled)
        pref.isEnabled = false
        XCTAssertFalse(suite.bool(forKey: CrtEffectsPreference.userDefaultsKey))
        XCTAssertFalse(CrtEffectsPreference(defaults: suite).isEnabled)
    }

    // MARK: - §2. Pip-Boy style

    func testPipBoyRailGeometry() {
        XCTAssertEqual(PipBoyShellStyle.railWidth, 118)
        XCTAssertEqual(PipBoyShellStyle.railVerticalPadding, 8)
        XCTAssertEqual(PipBoyShellStyle.railHorizontalPadding, 6)
        XCTAssertEqual(PipBoyShellStyle.tabSpacing, 4)
        XCTAssertEqual(PipBoyShellStyle.dividerThickness, 1.5)
        XCTAssertEqual(PipBoyShellStyle.dividerAlpha, 0.7)
        XCTAssertEqual(PipBoyShellStyle.railHeaderText, "[ PIP-OS ]")
    }

    func testPipBoyTabGeometry() {
        XCTAssertEqual(PipBoyShellStyle.tabMinHeight, 48)
        XCTAssertEqual(PipBoyShellStyle.tabCornerRadius, 2)
        XCTAssertEqual(PipBoyShellStyle.activeBackgroundAlpha, 0.65)
        XCTAssertEqual(PipBoyShellStyle.activeBorderWidth, 1.5)
        XCTAssertEqual(PipBoyShellStyle.inactiveBorderWidth, 0.75)
        XCTAssertEqual(PipBoyShellStyle.inactiveBorderAlpha, 0.45)
        XCTAssertEqual(PipBoyShellStyle.tabIconSize, 16)
    }

    func testPipBoyTopTabNotchGeometry() {
        XCTAssertEqual(PipBoyShellStyle.topTabMinWidth, 56)
        XCTAssertEqual(PipBoyShellStyle.topTabMinHeight, 48)
        XCTAssertEqual(PipBoyShellStyle.notchTop, 4)
        XCTAssertEqual(PipBoyShellStyle.topTabLetterSpacing, 1.1)
        XCTAssertEqual(PipBoyShellStyle.topTabBaselineAlpha, 0.75)
    }

    func testPipBoyTelemetryCellGeometry() {
        XCTAssertEqual(PipBoyShellStyle.telemetryDividerThickness, 1.5)
        XCTAssertEqual(PipBoyShellStyle.telemetryDividerAlpha, 0.8)
        XCTAssertEqual(PipBoyShellStyle.cellBackgroundAlpha, 0.28)
        XCTAssertEqual(PipBoyShellStyle.cellBorderWidth, 1)
        XCTAssertEqual(PipBoyShellStyle.cellBorderAlpha, 0.45)
        XCTAssertEqual(PipBoyShellStyle.cellCornerRadius, 2)
    }

    func testPipBoyTitleIsBracketed() {
        XCTAssertEqual(PipBoyShellStyle.bracketedTitle("World"), "[ World ]")
        XCTAssertEqual(PipBoyShellStyle.rootIdentifier, "shell_pipboy_root")
        XCTAssertEqual(PipBoyShellStyle.railIdentifier, "shell_pipboy_rail")
        XCTAssertEqual(PipBoyShellStyle.topTabsIdentifier, "shell_pipboy_top_tabs")
        XCTAssertEqual(
            PipBoyShellStyle.telemetryBarIdentifier, "shell_pipboy_telemetry_bar"
        )
    }

    // MARK: - §2. Stargate style

    func testStargateRailGeometry() {
        XCTAssertEqual(StargateShellStyle.railWidth, 96)
        XCTAssertEqual(StargateShellStyle.tabMinHeight, 52)
        XCTAssertEqual(StargateShellStyle.tabCornerRadius, 4)
        XCTAssertEqual(StargateShellStyle.activeBackgroundAlpha, 0.72)
        XCTAssertEqual(StargateShellStyle.headerLetterSpacing, 2)
        XCTAssertEqual(StargateShellStyle.railHeaderText, "SGC")
    }

    func testStargateChevronStripGeometry() {
        XCTAssertEqual(StargateShellStyle.chevronStripHeight, 10)
        XCTAssertEqual(StargateShellStyle.chevronCount, 7)
        XCTAssertEqual(StargateShellStyle.chevronGap, 6)
        XCTAssertEqual(StargateShellStyle.chevronTip, 4)
        XCTAssertEqual(StargateShellStyle.chevronTipMaxFraction, 0.25)
        XCTAssertEqual(
            StargateShellStyle.segmentWidth(totalWidth: 100),
            64.0 / 7.0, accuracy: 0.001
        )
        XCTAssertEqual(StargateShellStyle.segmentWidth(totalWidth: 10), 8)
    }

    func testStargateChevronStates() {
        XCTAssertEqual(
            StargateShellStyle.chevronState(index: 2, activeIndex: 2), .locked
        )
        XCTAssertEqual(
            StargateShellStyle.chevronState(index: 0, activeIndex: 2), .engaged
        )
        XCTAssertEqual(
            StargateShellStyle.chevronState(index: 5, activeIndex: 2), .idle
        )
        XCTAssertEqual(StargateShellStyle.chevronEngagedAlpha, 0.7)
        XCTAssertEqual(StargateShellStyle.chevronIdleAlpha, 0.45)
    }

    func testStargateSubtitleAndDock() {
        XCTAssertEqual(
            StargateShellStyle.chevronSubtitle(activeIndex: 0, subtitle: "World"),
            "CHEVRON 1 · WORLD"
        )
        XCTAssertEqual(StargateShellStyle.dockIndicatorActiveWidth, 18)
        XCTAssertEqual(StargateShellStyle.dockIndicatorInactiveWidth, 8)
        XCTAssertEqual(StargateShellStyle.dockIndicatorHeight, 2.5)
        XCTAssertEqual(StargateShellStyle.dockIconSize, 18)
        XCTAssertEqual(StargateShellStyle.dockLabelFontSize, 9)
        XCTAssertEqual(StargateShellStyle.rootIdentifier, "shell_stargate_root")
        XCTAssertEqual(StargateShellStyle.dockIdentifier, "shell_stargate_dock")
    }

    // MARK: - §2. Liquid Glass + M3 style

    func testLiquidGlassGeometry() {
        XCTAssertEqual(LiquidGlassShellStyle.railWidth, 84)
        XCTAssertEqual(LiquidGlassShellStyle.railCornerRadius, 28)
        XCTAssertEqual(LiquidGlassShellStyle.railSurfaceAlpha, 0.84)
        XCTAssertEqual(LiquidGlassShellStyle.pillCornerRadius, 20)
        XCTAssertEqual(LiquidGlassShellStyle.pillActiveBackgroundAlpha, 0.85)
        XCTAssertEqual(LiquidGlassShellStyle.canopyCornerRadius, 24)
        XCTAssertEqual(LiquidGlassShellStyle.canopySurfaceAlpha, 0.86)
        XCTAssertEqual(LiquidGlassShellStyle.dockCornerRadius, 28)
        XCTAssertEqual(LiquidGlassShellStyle.dockSurfaceAlpha, 0.88)
        XCTAssertEqual(LiquidGlassShellStyle.rimTopAlpha, 0.26)
        XCTAssertEqual(LiquidGlassShellStyle.rimBottomAlpha, 0.18)
        XCTAssertEqual(LiquidGlassShellStyle.dockPillCornerRadius, 22)
        XCTAssertEqual(LiquidGlassShellStyle.dockPillIconSize, 19)
        XCTAssertEqual(LiquidGlassShellStyle.dockPillLabelFontSize, 10)
        XCTAssertEqual(LiquidGlassShellStyle.rootIdentifier, "shell_liquid_glass_root")
    }

    func testM3Geometry() {
        XCTAssertEqual(M3ShellStyle.contentTopCornerRadius, 24)
        XCTAssertEqual(M3ShellStyle.railTopSpacing, 8)
        XCTAssertEqual(M3ShellStyle.dockElevation, 4)
        XCTAssertEqual(M3ShellStyle.rootIdentifier, "shell_m3_expressive_root")
        XCTAssertEqual(M3ShellStyle.railIdentifier, "shell_m3_expressive_rail")
        XCTAssertEqual(M3ShellStyle.dockIdentifier, "shell_m3_expressive_dock")
    }

    // MARK: - §3. Presence chip

    func testPresenceChipCornerRadii() {
        XCTAssertEqual(DesignPackPresenceChipStyle.cornerRadius(for: .pipBoy), 2)
        XCTAssertEqual(
            DesignPackPresenceChipStyle.cornerRadius(for: .stargateCommand), 4
        )
        XCTAssertEqual(
            DesignPackPresenceChipStyle.cornerRadius(for: .liquidGlass), 999
        )
        XCTAssertEqual(
            DesignPackPresenceChipStyle.cornerRadius(for: .m3Expressive), 999
        )
    }

    func testPresenceChipBorders() {
        XCTAssertEqual(DesignPackPresenceChipStyle.borderWidth(for: .pipBoy), 1.5)
        XCTAssertEqual(
            DesignPackPresenceChipStyle.borderWidth(for: .stargateCommand), 1.25
        )
        XCTAssertEqual(
            DesignPackPresenceChipStyle.borderWidth(for: .liquidGlass), 1
        )
        XCTAssertEqual(
            DesignPackPresenceChipStyle.borderWidth(for: .m3Expressive), 1
        )
    }

    func testPresenceChipInactiveBackgroundAlphas() {
        XCTAssertEqual(
            DesignPackPresenceChipStyle.inactiveBackgroundAlpha(for: .pipBoy), 0.88
        )
        XCTAssertEqual(
            DesignPackPresenceChipStyle.inactiveBackgroundAlpha(for: .stargateCommand), 0.88
        )
        XCTAssertEqual(
            DesignPackPresenceChipStyle.inactiveBackgroundAlpha(for: .liquidGlass), 0.78
        )
        XCTAssertEqual(
            DesignPackPresenceChipStyle.inactiveBackgroundAlpha(for: .m3Expressive), 0.86
        )
    }

    func testPresenceChipIconsAndShortLabels() {
        XCTAssertEqual(
            DesignPackPresenceChip.systemImage(for: .online), "checkmark.circle.fill"
        )
        XCTAssertEqual(
            DesignPackPresenceChip.systemImage(for: .away), "clock.fill"
        )
        XCTAssertEqual(
            DesignPackPresenceChip.systemImage(for: .busy), "minus.circle.fill"
        )
        XCTAssertEqual(MorePresenceStatus.online.shortLabel, "Online")
        XCTAssertEqual(MorePresenceStatus.away.shortLabel, "Away")
        XCTAssertEqual(MorePresenceStatus.busy.shortLabel, "Busy")
        XCTAssertEqual(MorePresenceStatus.busy.label, "Busy (Do Not Disturb)")
    }

    func testPresenceIndicatorShapesAreDistinct() {
        XCTAssertEqual(MorePresenceStatus.online.indicatorSystemImage, "circle.fill")
        XCTAssertEqual(MorePresenceStatus.away.indicatorSystemImage, "moon.fill")
        XCTAssertEqual(MorePresenceStatus.busy.indicatorSystemImage, "minus.circle.fill")
        let shapes = Set(MorePresenceStatus.allCases.map(\.indicatorSystemImage))
        XCTAssertEqual(shapes.count, MorePresenceStatus.allCases.count)
    }

    // MARK: - §4. Header actions + Account Hub

    func testHeaderActionConstants() {
        XCTAssertEqual(DesignPackHeaderActions.presenceDotSize, 9)
        XCTAssertEqual(DesignPackHeaderActions.presenceDotBorderWidth, 1.5)
        XCTAssertEqual(AccountHubSheet.avatarSize, 38)
        XCTAssertEqual(AccountHubSheet.sheetDotSize, 11)
        XCTAssertEqual(AccountHubSheet.actionMinHeight, 48)
        XCTAssertEqual(AccountHubSheet.altRowBackgroundAlpha, 0.65)
        XCTAssertEqual(AccountHubSheet.logoutBorderAlpha, 0.65)
        XCTAssertEqual(AccountHubSheet.sheetHorizontalPadding, 16)
        XCTAssertEqual(AccountHubSheet.sheetBottomPadding, 24)
    }

    // MARK: - §10. Dispatch

    func testDispatchRoutesAllFourNewChromes() {
        XCTAssertEqual(
            DesignPackShellDispatch.shellKind(for: .pipBoy), .pipBoy
        )
        XCTAssertEqual(
            DesignPackShellDispatch.shellKind(for: .stargateCommand), .stargateCommand
        )
        XCTAssertEqual(
            DesignPackShellDispatch.shellKind(for: .liquidGlass), .liquidGlass
        )
        XCTAssertEqual(
            DesignPackShellDispatch.shellKind(for: .m3Expressive), .m3Expressive
        )
    }

    func testDispatchLeavesTheEightOldChromesLegacy() {
        for chrome: NavChrome in [
            .bottomDock, .bottomTerminal, .lcarsSplitFrame, .topPivot,
            .leftRail, .bottomEditorial, .orbitalHud, .compactDock,
        ] {
            XCTAssertNil(
                DesignPackShellDispatch.shellKind(for: chrome),
                "\(chrome) must stay legacy in R5"
            )
        }
    }

    func testWideWidthThreshold() {
        XCTAssertEqual(DesignPackShellDispatch.wideWidthThreshold, 680)
    }

    func testDefaultTabShellStyleGeometryAndIdentifiers() {
        XCTAssertEqual(DefaultTabShellStyle.railWidth, 80)
        XCTAssertGreaterThanOrEqual(DefaultTabShellStyle.tabMinHeight, 44)
        XCTAssertEqual(DefaultTabShellStyle.rootIdentifier, "shell_default_root")
        XCTAssertEqual(DefaultTabShellStyle.railIdentifier, "shell_default_rail")
        XCTAssertEqual(DefaultTabShellStyle.dockIdentifier, "shell_default_dock")
    }

    func testAllThirteenNonDesignPackChromesFallbackToDefaultShell() {
        let nonDesignPackChromes: [NavChrome] = [
            .bottomDock, .bottomTerminal, .lcarsSplitFrame, .topPivot,
            .leftRail, .bottomEditorial, .orbitalHud, .compactDock,
            .winampClassic, .win95Classic, .frutigerAero, .pspXmb, .macAqua,
        ]
        XCTAssertEqual(nonDesignPackChromes.count, 13)
        for chrome in nonDesignPackChromes {
            XCTAssertNil(
                DesignPackShellDispatch.shellKind(for: chrome),
                "\(chrome) should route to DefaultTabShellView via nil shellKind"
            )
        }
        XCTAssertNil(DesignPackShellDispatch.shellKind(for: LayoutPacks.default.navChrome))
    }

    // MARK: - §11. Adaptive fallback shell

    func testAdaptiveFallbackShellConstantsAndTouchTargets() {
        XCTAssertEqual(AdaptiveFallbackShellStyle.rootIdentifier, "shell_adaptive_fallback_root")
        XCTAssertEqual(AdaptiveFallbackShellStyle.headerIdentifier, "shell_adaptive_fallback_header")
        XCTAssertEqual(AdaptiveFallbackShellStyle.railIdentifier, "shell_adaptive_fallback_rail")
        XCTAssertEqual(AdaptiveFallbackShellStyle.dockIdentifier, "shell_adaptive_fallback_dock")
        XCTAssertGreaterThanOrEqual(AdaptiveFallbackShellStyle.tabMinTouchTarget, 44)
        XCTAssertGreaterThanOrEqual(AdaptiveFallbackShellStyle.railWidth, 64)
    }

    func testAdaptiveFallbackShellNavigationModeAndDockVisibility() {
        XCTAssertEqual(AdaptiveFallbackShellStyle.navigationMode(isWide: false), .bottomDock)
        XCTAssertEqual(AdaptiveFallbackShellStyle.navigationMode(isWide: true), .sideRail)
        XCTAssertTrue(AdaptiveFallbackShellStyle.showsBottomDock(isWide: false, isKeyboardVisible: false))
        XCTAssertFalse(AdaptiveFallbackShellStyle.showsBottomDock(isWide: false, isKeyboardVisible: true))
        XCTAssertFalse(AdaptiveFallbackShellStyle.showsBottomDock(isWide: true, isKeyboardVisible: false))
        XCTAssertFalse(AdaptiveFallbackShellStyle.showsBottomDock(isWide: true, isKeyboardVisible: true))
    }

    func testAdaptiveFallbackShellCoversAllThirteenNonBespokeChromes() {
        let fallbackChromes: [NavChrome] = [
            .bottomDock, .bottomTerminal, .lcarsSplitFrame, .topPivot,
            .leftRail, .bottomEditorial, .orbitalHud, .compactDock,
            .winampClassic, .win95Classic, .frutigerAero, .pspXmb, .macAqua,
        ]
        XCTAssertEqual(fallbackChromes.count, 13)
        for chrome in fallbackChromes {
            XCTAssertTrue(
                AdaptiveFallbackShellStyle.usesFallbackShell(for: chrome),
                "\(chrome) should render via AdaptiveFallbackShellView"
            )
        }
        let bespokeChromes: [NavChrome] = [
            .pipBoy, .stargateCommand, .liquidGlass, .m3Expressive,
        ]
        for chrome in bespokeChromes {
            XCTAssertFalse(
                AdaptiveFallbackShellStyle.usesFallbackShell(for: chrome),
                "\(chrome) must continue using its bespoke shell"
            )
        }
    }

    // MARK: - §12. CRT hit-testing policy

    func testCrtOverlayAndPipBoyMountDisableHitTesting() throws {
        let sourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Linkpoint", isDirectory: true)
            .appendingPathComponent("DesignPackShells.swift")
        let source = try String(contentsOf: sourceURL, encoding: .utf8)

        let crtStart = try XCTUnwrap(source.range(of: "struct CrtScanlineOverlayView: View"))
        let crtEnd = try XCTUnwrap(source.range(of: "final class CrtEffectsPreference: ObservableObject"))
        let crtBlock = String(source[crtStart.lowerBound ..< crtEnd.lowerBound])
        XCTAssertTrue(
            crtBlock.contains(".allowsHitTesting(false)"),
            "CrtScanlineOverlayView must disable hit-testing on its Canvas"
        )

        let pipBoyStart = try XCTUnwrap(source.range(of: "struct PipBoyConsoleShellView<Content: View>: View"))
        let pipBoyEnd = try XCTUnwrap(source.range(of: "private var rail: some View"))
        let pipBoyBody = String(source[pipBoyStart.lowerBound ..< pipBoyEnd.lowerBound])
        XCTAssertTrue(
            pipBoyBody.contains("CrtScanlineOverlayView(enabled: crtEnabled)\n                .allowsHitTesting(false)"),
            "PipBoyConsoleShellView must apply .allowsHitTesting(false) to CrtScanlineOverlayView"
        )
    }
}
