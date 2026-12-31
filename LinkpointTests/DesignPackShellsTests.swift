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

    func testTabsAreTwelveWideAndSixCompactInCanonicalOrder() {
        XCTAssertEqual(DesignPackTab.allCases.count, 12)
        XCTAssertEqual(
            DesignPackTab.allCases.map(\.rawValue),
            ["chat", "people", "radar", "map", "world",
             "inventory", "outfits", "objects", "parcel",
             "transactions", "muteList", "more"]
        )
        XCTAssertEqual(DesignPackTab.wideRailTabs.count, 5)
        XCTAssertEqual(
            DesignPackTab.wideRailTabs.map(\.rawValue),
            ["chat", "people", "map", "world", "more"]
        )
        XCTAssertEqual(DesignPackTab.compactTabs.count, 5)
        XCTAssertEqual(
            DesignPackTab.compactTabs.map(\.rawValue),
            ["chat", "people", "map", "world", "more"]
        )
    }

    func testTabLabelsAreVerbatim() {
        XCTAssertEqual(
            DesignPackTab.allCases.map(\.label),
            ["Chat", "Friends", "Radar", "Map", "3D View",
             "Inventory", "Outfits", "Objects", "Parcel",
             "Transactions", "Mute List", "More"]
        )
    }

    func testTabSymbolsAreDistinctAndPinned() {
        XCTAssertEqual(
            DesignPackTab.allCases.map(\.systemImage),
            ["message.fill", "person.2.fill",
             "antenna.radiowaves.left.and.right", "map.fill",
             "cube.fill", "archivebox.fill", "tshirt.fill",
             "cube.transparent.fill", "mappin.and.ellipse",
             "dollarsign.circle.fill", "speaker.slash.fill",
             "ellipsis"]
        )
    }

    func testTabIdentifiersMirrorAndroidTestTags() {
        XCTAssertEqual(DesignPackTab.chat.identifier, "nav_tab_chat")
        XCTAssertEqual(DesignPackTab.inventory.identifier, "nav_tab_inventory")
        XCTAssertEqual(DesignPackTab.more.identifier, "nav_tab_more")
    }

    func testTabOrdinalsMatchCanonicalWideRailOrder() {
        XCTAssertEqual(DesignPackTab.chat.ordinal, 0)
        XCTAssertEqual(DesignPackTab.people.ordinal, 1)
        XCTAssertEqual(DesignPackTab.radar.ordinal, 2)
        XCTAssertEqual(DesignPackTab.map.ordinal, 3)
        XCTAssertEqual(DesignPackTab.world.ordinal, 4)
        XCTAssertEqual(DesignPackTab.inventory.ordinal, 5)
        XCTAssertEqual(DesignPackTab.outfits.ordinal, 6)
        XCTAssertEqual(DesignPackTab.objects.ordinal, 7)
        XCTAssertEqual(DesignPackTab.parcel.ordinal, 8)
        XCTAssertEqual(DesignPackTab.transactions.ordinal, 9)
        XCTAssertEqual(DesignPackTab.muteList.ordinal, 10)
        XCTAssertEqual(DesignPackTab.more.ordinal, 11)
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

    // Session 1928: stacked rail telemetry (ef97aa45).
    func testPipBoyRailTelemetryStacked1928() {
        XCTAssertEqual(PipBoyShellStyle.railHeaderLabelHeight, 28)
        XCTAssertEqual(
            PipBoyShellStyle.railTelemetryBlockHeight, 168)
        XCTAssertEqual(
            PipBoyShellStyle.railTelemetryLabels,
            ["POS", "LINK", "L$", "CRT"])
        XCTAssertEqual(
            PipBoyShellStyle.cellVerticalPadding(stacked: true), 3)
        XCTAssertEqual(
            PipBoyShellStyle.cellVerticalPadding(stacked: false), 4)
        XCTAssertEqual(
            PipBoyShellStyle.stackedCellHorizontalPadding, 6)
    }

    func testPipBoyRailChromeHeights1928() {
        let at1 = PipBoyShellStyle.railChromeHeights(
            fontScale: 1, divider: 1.5, baseGap: 4)
        XCTAssertEqual(at1.header, 28)
        XCTAssertEqual(at1.telemetry, 168 + 1.5 + 8)
        let at2 = PipBoyShellStyle.railChromeHeights(
            fontScale: 2, divider: 1.5, baseGap: 4)
        XCTAssertEqual(at2.header, 56)
        XCTAssertEqual(at2.telemetry, 336 + 1.5 + 8)
        // Non-finite/negative inputs sanitise.
        let bad = PipBoyShellStyle.railChromeHeights(
            fontScale: .nan, divider: -2, baseGap: .infinity)
        XCTAssertEqual(bad.header, 28)
        XCTAssertEqual(bad.telemetry, 168)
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

    // MARK: - §12. CRT hit-testing & shell accessibility policy

    private func designPackShellsSource() throws -> String {
        let sourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Linkpoint", isDirectory: true)
            .appendingPathComponent("DesignPackShells.swift")
        return try String(contentsOf: sourceURL, encoding: .utf8)
    }

    private func sliceBlock(
        in source: String,
        from startMarker: String,
        to endMarker: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws -> String {
        let start = try XCTUnwrap(
            source.range(of: startMarker),
            "Missing start marker: \(startMarker)",
            file: file,
            line: line
        )
        let end = try XCTUnwrap(
            source[start.lowerBound...].range(of: endMarker),
            "Missing end marker: \(endMarker)",
            file: file,
            line: line
        )
        return String(source[start.lowerBound ..< end.lowerBound])
    }

    private func assertBlockContains(
        _ block: String,
        _ token: String,
        _ message: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertTrue(block.contains(token), message, file: file, line: line)
    }

    private func occurrenceCount(of token: String, in block: String) -> Int {
        block.components(separatedBy: token).count - 1
    }

    func testCrtOverlayAndPipBoyMountDisableHitTesting() throws {
        let source = try designPackShellsSource()

        let crtBlock = try sliceBlock(
            in: source,
            from: "struct CrtScanlineOverlayView: View",
            to: "final class CrtEffectsPreference {"
        )
        assertBlockContains(
            crtBlock,
            ".allowsHitTesting(false)",
            "CrtScanlineOverlayView must disable hit-testing on its Canvas"
        )

        let pipBoyBody = try sliceBlock(
            in: source,
            from: "struct PipBoyConsoleShellView<Content: View>: View",
            to: "private var rail: some View"
        )
        assertBlockContains(
            pipBoyBody,
            "CrtScanlineOverlayView(enabled: crtEnabled)\n                .allowsHitTesting(false)",
            "PipBoyConsoleShellView must apply .allowsHitTesting(false) to CrtScanlineOverlayView"
        )
    }

    func testAllShellsAndPresenceChipApplySelectableControlAndHeadingModifiers() throws {
        let source = try designPackShellsSource()

        let presenceChip = try sliceBlock(
            in: source,
            from: "struct DesignPackPresenceChip: View",
            to: "// MARK: - §4. Header actions + Account Hub"
        )
        assertBlockContains(
            presenceChip,
            ".linkpointSelectableControl(",
            "DesignPackPresenceChip must use .linkpointSelectableControl"
        )
        assertBlockContains(
            presenceChip,
            "label: status.shortLabel",
            "DesignPackPresenceChip must expose status.shortLabel as its spoken label"
        )
        assertBlockContains(
            presenceChip,
            "isSelected: isActive",
            "DesignPackPresenceChip must map isActive to .isSelected"
        )
        assertBlockContains(
            presenceChip,
            "identifier: \"account_hub_presence_\\(status.rawValue)\"",
            "DesignPackPresenceChip must preserve its accessibility identifier"
        )

        let accountHub = try sliceBlock(
            in: source,
            from: "struct AccountHubSheet: View",
            to: "// MARK: - §5. Shell context"
        )
        assertBlockContains(
            accountHub,
            "Text(accountLabel)\n                            .linkpointHeading(.h1)",
            "AccountHubSheet must apply .linkpointHeading(.h1) to Text(accountLabel)"
        )

        let dualButtonShells: [(name: String, start: String, end: String, requiresRailH2: Bool)] = [
            (
                "PipBoyConsoleShellView",
                "struct PipBoyConsoleShellView<Content: View>: View",
                "private struct PipBoyTelemetryCellView: View",
                true
            ),
            (
                "StargateCommandShellView",
                "struct StargateCommandShellView<Content: View>: View",
                "private struct StargateChevronStripView: View",
                true
            ),
            (
                "LiquidGlassShellView",
                "struct LiquidGlassShellView<Content: View>: View",
                "// MARK: - §9. Material 3 Expressive shell",
                false
            ),
            (
                "M3ExpressiveShellView",
                "struct M3ExpressiveShellView<Content: View>: View",
                "// MARK: - §9b. Default fallback tab/rail shell",
                false
            ),
            (
                "DefaultTabShellView",
                "struct DefaultTabShellView<Content: View>: View",
                "// MARK: - §9c. Adaptive fallback shell",
                false
            ),
        ]

        for shell in dualButtonShells {
            let block = try sliceBlock(in: source, from: shell.start, to: shell.end)
            XCTAssertGreaterThanOrEqual(
                occurrenceCount(of: ".linkpointSelectableControl(", in: block),
                2,
                "\(shell.name) must apply .linkpointSelectableControl to both rail and dock/top tab buttons"
            )
            assertBlockContains(
                block,
                ".linkpointHeading(.h1)",
                "\(shell.name) must apply .linkpointHeading(.h1) to its screen title"
            )
            if shell.requiresRailH2 {
                assertBlockContains(
                    block,
                    ".linkpointHeading(.h2)",
                    "\(shell.name) must apply .linkpointHeading(.h2) to its wide-mode rail header"
                )
            }
        }

        let adaptiveFallback = try sliceBlock(
            in: source,
            from: "struct AdaptiveFallbackShellView<Content: View>: View",
            to: "// MARK: - §10. Root dispatch"
        )
        XCTAssertGreaterThanOrEqual(
            occurrenceCount(of: ".linkpointSelectableControl(", in: adaptiveFallback),
            1,
            "AdaptiveFallbackShellView must apply .linkpointSelectableControl to its shared tabButton"
        )
        assertBlockContains(
            adaptiveFallback,
            ".linkpointHeading(.h1)",
            "AdaptiveFallbackShellView must apply .linkpointHeading(.h1) to its screen title"
        )
    }
}
