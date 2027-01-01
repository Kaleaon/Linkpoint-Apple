// ThemedToolChromeTests.swift — Mirror cycle 348 (STAGED, not landed)
//
// XCTest cases for the pure NavChrome geometry staged this
// cycle (`ThemedToolChrome.swift`, `WorldChatBarGeometry.swift`,
// `AdaptiveSplitCockpit.swift`). Every expectation is pinned
// from the Android source at `d7557524` (`ThemedToolChrome.kt`
// blob `f86fefbb…`, `WorldChatBar.kt` blob `dabd1dbf…`,
// `AdaptiveSplitCockpit.kt` blob `d4f62ae9…`); the independent
// vectors script (`test-vectors/c348-ios-navchrome-vectors.py`)
// re-implements the same tables from the Kotlin and must agree
// with this file. The SwiftUI views (`ThemedToolPanel` /
// `ThemedHudChip` / `ThemedSectionTitle`) are not hosted here —
// no Xcode in this sandbox — so they are verified by balance
// checks + review, not by these tests (see LANDING-NOTE §7).
//
// The default theme is the fixture; each test overrides only
// `layout.navChrome` (and reads `scheme` / `extra` from the
// same theme). Accent is the primary slot throughout, as in
// the Android call sites (`accentColor` defaults to
// `colorScheme.primary`).

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class ThemedToolChromeTests: XCTestCase {
    private func theme(for navChrome: NavChrome) -> LinkpointTheme {
        var theme = LinkpointTheme.default
        theme.layout.navChrome = navChrome
        return theme
    }

    private func headerColors(for navChrome: NavChrome) -> (theme: LinkpointTheme, pair: ChromeColorPair) {
        let theme = theme(for: navChrome)
        let pair = ThemedToolChromeGeometry.panelHeaderColors(
            navChrome: navChrome, accent: theme.scheme.primary, accentSlot: .primary,
            scheme: theme.scheme, extra: theme.extra
        )
        return (theme, pair)
    }

    private func chipColors(for navChrome: NavChrome, active: Bool) -> (theme: LinkpointTheme, pair: ChromeColorPair) {
        let theme = theme(for: navChrome)
        let pair = ThemedToolChromeGeometry.hudChipColors(
            active: active, accent: theme.scheme.primary, accentSlot: .primary,
            navChrome: navChrome, scheme: theme.scheme, extra: theme.extra
        )
        return (theme, pair)
    }

    // MARK: - Panel header colours

    func testPipBoyHeaderJoinsBottomTerminal() {
        let (_, pipBoy) = headerColors(for: .pipBoy)
        let (_, terminal) = headerColors(for: .bottomTerminal)
        XCTAssertEqual(pipBoy, terminal)
        let theme = theme(for: .pipBoy)
        XCTAssertEqual(pipBoy.background, ColorContrast.blend(theme.scheme.background, theme.scheme.primary, fraction: 0.14))
        XCTAssertGreaterThanOrEqual(ColorContrast.contrastRatio(pipBoy.foreground, pipBoy.background), ColorContrast.wcagAAText)
    }

    func testStargateHeaderBlendsSurfaceContainerLow() {
        let (theme, pair) = headerColors(for: .stargateCommand)
        XCTAssertEqual(pair.background, ColorContrast.blend(theme.scheme.surfaceContainerLow, theme.scheme.primary, fraction: 0.14))
        XCTAssertGreaterThanOrEqual(ColorContrast.contrastRatio(pair.foreground, pair.background), ColorContrast.wcagAAText)
    }

    func testLiquidGlassHeaderBlendsSurfaceContainerHigh() {
        let (theme, pair) = headerColors(for: .liquidGlass)
        XCTAssertEqual(pair.background, ColorContrast.blend(theme.scheme.surfaceContainerHigh, theme.scheme.primary, fraction: 0.10))
        XCTAssertEqual(pair, headerColors(for: .orbitalHud).pair)
        XCTAssertGreaterThanOrEqual(ColorContrast.contrastRatio(pair.foreground, pair.background), ColorContrast.wcagAAText)
    }

    func testM3HeaderIsPlainSurfaceContainerHigh() {
        let (theme, pair) = headerColors(for: .m3Expressive)
        XCTAssertEqual(pair.background, theme.scheme.surfaceContainerHigh)
        XCTAssertGreaterThanOrEqual(ColorContrast.contrastRatio(pair.foreground, pair.background), ColorContrast.wcagAAText)
    }

    func testPreExistingHeaderBranchesUnchanged() {
        XCTAssertEqual(headerColors(for: .lcarsSplitFrame).pair.background, theme(for: .lcarsSplitFrame).scheme.primary)
        XCTAssertEqual(headerColors(for: .topPivot).pair.background, theme(for: .topPivot).scheme.surface)
        XCTAssertEqual(headerColors(for: .bottomDock).pair.background, theme(for: .bottomDock).scheme.surfaceContainerHigh)
        XCTAssertEqual(headerColors(for: .leftRail).pair.background, theme(for: .leftRail).scheme.surfaceContainer)
        XCTAssertEqual(headerColors(for: .compactDock).pair.background, theme(for: .compactDock).scheme.surfaceContainer)
    }

    // MARK: - Panel shape / container / border / elevation

    func testPanelCornerRadiiNewPacks() {
        let theme = theme(for: .pipBoy)
        XCTAssertEqual(ThemedToolChromeGeometry.panelCornerRadii(navChrome: .pipBoy, pack: theme.layout), .uniform(2))
        XCTAssertEqual(ThemedToolChromeGeometry.panelCornerRadii(navChrome: .stargateCommand, pack: theme.layout), .uniform(6))
        XCTAssertEqual(ThemedToolChromeGeometry.panelCornerRadii(navChrome: .liquidGlass, pack: theme.layout), .uniform(theme.layout.cornerLarge))
        XCTAssertEqual(ThemedToolChromeGeometry.panelCornerRadii(navChrome: .m3Expressive, pack: theme.layout), .uniform(theme.layout.cornerLarge))
        XCTAssertEqual(ThemedToolChromeGeometry.panelCornerRadii(navChrome: .compactDock, pack: theme.layout), .uniform(theme.layout.cornerMedium))
        XCTAssertEqual(
            ThemedToolChromeGeometry.panelCornerRadii(navChrome: .lcarsSplitFrame, pack: theme.layout),
            ChromeCornerRadii(topLeading: 24, topTrailing: 10, bottomLeading: 24, bottomTrailing: 10)
        )
        XCTAssertEqual(ThemedToolChromeGeometry.panelCornerRadii(navChrome: .topPivot, pack: theme.layout), .rectangle)
    }

    func testPanelContainerFillNewPacks() {
        let theme = theme(for: .pipBoy)
        XCTAssertEqual(
            ThemedToolChromeGeometry.panelContainerFill(navChrome: .pipBoy, scheme: theme.scheme),
            ChromeFill(rgb: theme.scheme.background, alpha: 0.95)
        )
        XCTAssertEqual(
            ThemedToolChromeGeometry.panelContainerFill(navChrome: .stargateCommand, scheme: theme.scheme),
            ChromeFill(rgb: theme.scheme.surfaceContainerLow, alpha: 0.95)
        )
        XCTAssertEqual(
            ThemedToolChromeGeometry.panelContainerFill(navChrome: .liquidGlass, scheme: theme.scheme),
            ChromeFill(rgb: theme.scheme.surfaceContainerHigh, alpha: 0.85)
        )
        XCTAssertEqual(
            ThemedToolChromeGeometry.panelContainerFill(navChrome: .m3Expressive, scheme: theme.scheme),
            ChromeFill(rgb: theme.scheme.surfaceContainerHigh, alpha: 0.96)
        )
        XCTAssertEqual(
            ThemedToolChromeGeometry.panelContainerFill(navChrome: .lcarsSplitFrame, scheme: theme.scheme),
            ChromeFill(rgb: .black, alpha: 0.94)
        )
    }

    func testPanelBorderNewPacks() {
        let theme = theme(for: .pipBoy)
        XCTAssertEqual(
            ThemedToolChromeGeometry.panelBorder(navChrome: .pipBoy, accent: theme.scheme.primary, scheme: theme.scheme),
            ChromeBorder(width: 1.5, rgb: theme.scheme.primary, alpha: 0.85)
        )
        XCTAssertEqual(
            ThemedToolChromeGeometry.panelBorder(navChrome: .stargateCommand, accent: theme.scheme.primary, scheme: theme.scheme),
            ChromeBorder(width: 1.25, rgb: theme.scheme.primary, alpha: 0.65)
        )
        XCTAssertEqual(
            ThemedToolChromeGeometry.panelBorder(navChrome: .liquidGlass, accent: theme.scheme.primary, scheme: theme.scheme),
            ChromeBorder(width: 1, rgb: theme.scheme.onSurface, alpha: 0.24)
        )
        XCTAssertEqual(
            ThemedToolChromeGeometry.panelBorder(navChrome: .m3Expressive, accent: theme.scheme.primary, scheme: theme.scheme),
            ChromeBorder(width: 1, rgb: theme.scheme.outlineVariant, alpha: 0.5)
        )
        XCTAssertNil(ThemedToolChromeGeometry.panelBorder(navChrome: .lcarsSplitFrame, accent: theme.scheme.primary, scheme: theme.scheme))
        XCTAssertNil(ThemedToolChromeGeometry.panelBorder(navChrome: .topPivot, accent: theme.scheme.primary, scheme: theme.scheme))
        XCTAssertEqual(
            ThemedToolChromeGeometry.panelBorder(navChrome: .bottomTerminal, accent: theme.scheme.primary, scheme: theme.scheme),
            ChromeBorder(width: 1, rgb: theme.scheme.primary, alpha: 0.7)
        )
    }

    func testPanelElevatedSet() {
        for chrome: NavChrome in [.bottomDock, .orbitalHud, .liquidGlass, .m3Expressive] {
            XCTAssertTrue(ThemedToolChromeGeometry.panelIsElevated(navChrome: chrome), "\(chrome) must be elevated")
        }
        for chrome: NavChrome in [.topPivot, .lcarsSplitFrame, .bottomTerminal, .pipBoy, .stargateCommand, .leftRail, .bottomEditorial, .compactDock] {
            XCTAssertFalse(ThemedToolChromeGeometry.panelIsElevated(navChrome: chrome), "\(chrome) must not be elevated")
        }
    }

    // MARK: - HUD chip colours / shape / background / border

    func testActiveChipIsAccentFill() {
        let (theme, pair) = chipColors(for: .pipBoy, active: true)
        XCTAssertEqual(pair.background, theme.scheme.primary)
        XCTAssertGreaterThanOrEqual(ColorContrast.contrastRatio(pair.foreground, pair.background), ColorContrast.wcagAAText)
    }

    func testInactiveChipColorsNewPacks() {
        let (theme, pipBoy) = chipColors(for: .pipBoy, active: false)
        XCTAssertEqual(pipBoy.background, theme.scheme.background)
        XCTAssertEqual(pipBoy, chipColors(for: .bottomTerminal, active: false).pair)
        let (_, stargate) = chipColors(for: .stargateCommand, active: false)
        XCTAssertEqual(stargate.background, theme.scheme.surfaceContainerLow)
        XCTAssertEqual(stargate.foreground, ColorContrast.ensureMinContrast(fg: theme.scheme.onSurface, bg: theme.scheme.surfaceContainerLow))
        let (_, lcars) = chipColors(for: .lcarsSplitFrame, active: false)
        XCTAssertEqual(lcars.background, .black)
    }

    func testHudChipCornerRadiiNewPacks() {
        let theme = theme(for: .pipBoy)
        XCTAssertEqual(ThemedToolChromeGeometry.hudChipCornerRadii(navChrome: .pipBoy, pack: theme.layout), .uniform(2))
        XCTAssertEqual(ThemedToolChromeGeometry.hudChipCornerRadii(navChrome: .stargateCommand, pack: theme.layout), .uniform(4))
        XCTAssertTrue(ThemedToolChromeGeometry.hudChipCornerRadii(navChrome: .liquidGlass, pack: theme.layout).isPill)
        XCTAssertTrue(ThemedToolChromeGeometry.hudChipCornerRadii(navChrome: .m3Expressive, pack: theme.layout).isPill)
        XCTAssertTrue(ThemedToolChromeGeometry.hudChipCornerRadii(navChrome: .lcarsSplitFrame, pack: theme.layout).isPill)
        XCTAssertEqual(ThemedToolChromeGeometry.hudChipCornerRadii(navChrome: .compactDock, pack: theme.layout), .uniform(8))
        XCTAssertEqual(ThemedToolChromeGeometry.hudChipCornerRadii(navChrome: .topPivot, pack: theme.layout), .rectangle)
    }

    func testHudChipBackgroundNewPacks() {
        let theme = theme(for: .pipBoy)
        XCTAssertEqual(
            ThemedToolChromeGeometry.hudChipBackground(active: false, navChrome: .liquidGlass, scheme: theme.scheme, baseBackground: theme.scheme.surfaceContainerHigh),
            ChromeFill(rgb: theme.scheme.surfaceContainerHigh, alpha: 0.78)
        )
        XCTAssertEqual(
            ThemedToolChromeGeometry.hudChipBackground(active: false, navChrome: .stargateCommand, scheme: theme.scheme, baseBackground: theme.scheme.surfaceContainerLow),
            ChromeFill(rgb: theme.scheme.surfaceContainerLow, alpha: 0.88)
        )
        XCTAssertEqual(
            ThemedToolChromeGeometry.hudChipBackground(active: false, navChrome: .pipBoy, scheme: theme.scheme, baseBackground: theme.scheme.background),
            ChromeFill(rgb: theme.scheme.background, alpha: 0.88)
        )
        XCTAssertEqual(
            ThemedToolChromeGeometry.hudChipBackground(active: false, navChrome: .lcarsSplitFrame, scheme: theme.scheme, baseBackground: .black),
            ChromeFill(rgb: .black, alpha: 0.85)
        )
    }

    func testPanelContainerFillClampsAlphaToOpaqueWhenReduceTransparencyEnabled() {
        for chrome in NavChrome.allCases {
            let theme = theme(for: chrome)
            let translucent = ThemedToolChromeGeometry.panelContainerFill(
                navChrome: chrome,
                scheme: theme.scheme,
                reduceTransparency: false
            )
            let opaque = ThemedToolChromeGeometry.panelContainerFill(
                navChrome: chrome,
                scheme: theme.scheme,
                reduceTransparency: true
            )
            XCTAssertEqual(opaque.rgb, translucent.rgb, "RGB should stay unchanged for \(chrome)")
            XCTAssertEqual(opaque.alpha, 1.0, accuracy: 0.0001, "panelContainerFill alpha must be 1.0 for \(chrome) when reduceTransparency is true")
            XCTAssertLessThan(translucent.alpha, 1.0, "Default panelContainerFill alpha should remain translucent for \(chrome)")
        }
    }

    func testHudChipAndIconButtonBackgroundClampAlphaToOpaqueWhenReduceTransparencyEnabled() {
        for chrome in NavChrome.allCases {
            let theme = theme(for: chrome)
            let inactiveColors = ThemedToolChromeGeometry.hudChipColors(
                active: false,
                accent: theme.scheme.primary,
                accentSlot: .primary,
                navChrome: chrome,
                scheme: theme.scheme,
                extra: theme.extra
            )
            let translucentChip = ThemedToolChromeGeometry.hudChipBackground(
                active: false,
                navChrome: chrome,
                scheme: theme.scheme,
                baseBackground: inactiveColors.background,
                reduceTransparency: false
            )
            let opaqueChip = ThemedToolChromeGeometry.hudChipBackground(
                active: false,
                navChrome: chrome,
                scheme: theme.scheme,
                baseBackground: inactiveColors.background,
                reduceTransparency: true
            )
            XCTAssertEqual(opaqueChip.rgb, translucentChip.rgb, "Chip RGB should stay unchanged for \(chrome)")
            XCTAssertEqual(opaqueChip.alpha, 1.0, accuracy: 0.0001, "hudChipBackground alpha must be 1.0 for \(chrome) when reduceTransparency is true")
            XCTAssertLessThan(translucentChip.alpha, 1.0, "Default inactive hudChipBackground alpha should remain translucent for \(chrome)")

            let opaqueIcon = ThemedToolChromeGeometry.hudIconButtonBackground(
                active: false,
                navChrome: chrome,
                scheme: theme.scheme,
                baseBackground: inactiveColors.background,
                reduceTransparency: true
            )
            XCTAssertEqual(opaqueIcon, opaqueChip, "hudIconButtonBackground must match hudChipBackground for \(chrome)")
        }
    }

    func testHudChipBorderNewPacks() {
        let theme = theme(for: .pipBoy)
        XCTAssertEqual(
            ThemedToolChromeGeometry.hudChipBorder(navChrome: .pipBoy, accent: theme.scheme.primary, scheme: theme.scheme, active: true),
            ChromeBorder(width: 1.5, rgb: theme.scheme.primary, alpha: 1.0)
        )
        XCTAssertEqual(
            ThemedToolChromeGeometry.hudChipBorder(navChrome: .pipBoy, accent: theme.scheme.primary, scheme: theme.scheme, active: false),
            ChromeBorder(width: 1.5, rgb: theme.scheme.primary, alpha: 0.55)
        )
        XCTAssertEqual(
            ThemedToolChromeGeometry.hudChipBorder(navChrome: .stargateCommand, accent: theme.scheme.primary, scheme: theme.scheme, active: true),
            ChromeBorder(width: 1.25, rgb: theme.scheme.primary, alpha: 1.0)
        )
        XCTAssertEqual(
            ThemedToolChromeGeometry.hudChipBorder(navChrome: .liquidGlass, accent: theme.scheme.primary, scheme: theme.scheme, active: false),
            ChromeBorder(width: 1, rgb: theme.scheme.onSurface, alpha: 0.22)
        )
        XCTAssertEqual(
            ThemedToolChromeGeometry.hudChipBorder(navChrome: .m3Expressive, accent: theme.scheme.primary, scheme: theme.scheme, active: false),
            ChromeBorder(width: 1, rgb: theme.scheme.outlineVariant, alpha: 1.0)
        )
        XCTAssertNil(ThemedToolChromeGeometry.hudChipBorder(navChrome: .topPivot, accent: theme.scheme.primary, scheme: theme.scheme, active: false))
    }

    // MARK: - Chat bar geometry

    func testChatBarCornerRadiiNewPacks() {
        let theme = theme(for: .pipBoy)
        XCTAssertEqual(WorldChatBarGeometry.barCornerRadii(navChrome: .pipBoy, pack: theme.layout), .uniform(2))
        XCTAssertEqual(WorldChatBarGeometry.barCornerRadii(navChrome: .stargateCommand, pack: theme.layout), .uniform(4))
        XCTAssertTrue(WorldChatBarGeometry.barCornerRadii(navChrome: .liquidGlass, pack: theme.layout).isPill)
        XCTAssertEqual(WorldChatBarGeometry.barCornerRadii(navChrome: .m3Expressive, pack: theme.layout), .uniform(theme.layout.cornerLarge))
        XCTAssertEqual(
            WorldChatBarGeometry.barCornerRadii(navChrome: .lcarsSplitFrame, pack: theme.layout),
            ChromeCornerRadii(topLeading: 20, topTrailing: 10, bottomLeading: 20, bottomTrailing: 10)
        )
        XCTAssertEqual(WorldChatBarGeometry.barCornerRadii(navChrome: .compactDock, pack: theme.layout), .uniform(theme.layout.cornerMedium))
    }

    func testChatFeedCornerRadiiNewPacks() {
        let theme = theme(for: .pipBoy)
        XCTAssertEqual(WorldChatBarGeometry.feedCornerRadii(navChrome: .liquidGlass, pack: theme.layout), .uniform(24))
        XCTAssertEqual(WorldChatBarGeometry.feedCornerRadii(navChrome: .m3Expressive, pack: theme.layout), .uniform(20))
        XCTAssertEqual(WorldChatBarGeometry.feedCornerRadii(navChrome: .pipBoy, pack: theme.layout), .uniform(2))
        XCTAssertEqual(WorldChatBarGeometry.feedCornerRadii(navChrome: .stargateCommand, pack: theme.layout), .uniform(4))
        XCTAssertEqual(
            WorldChatBarGeometry.feedCornerRadii(navChrome: .lcarsSplitFrame, pack: theme.layout),
            ChromeCornerRadii(topLeading: 16, topTrailing: 8, bottomLeading: 8, bottomTrailing: 8)
        )
        XCTAssertEqual(WorldChatBarGeometry.feedCornerRadii(navChrome: .topPivot, pack: theme.layout), .rectangle)
        XCTAssertEqual(WorldChatBarGeometry.feedCornerRadii(navChrome: .bottomDock, pack: theme.layout), .uniform(theme.layout.cornerMedium))
    }

    func testChatBarContainerFillNewPacks() {
        let theme = theme(for: .pipBoy)
        XCTAssertEqual(
            WorldChatBarGeometry.containerFill(navChrome: .pipBoy, scheme: theme.scheme),
            ChromeFill(rgb: theme.scheme.background, alpha: 0.92)
        )
        XCTAssertEqual(
            WorldChatBarGeometry.containerFill(navChrome: .stargateCommand, scheme: theme.scheme),
            ChromeFill(rgb: theme.scheme.surfaceContainerLow, alpha: 0.92)
        )
        XCTAssertEqual(
            WorldChatBarGeometry.containerFill(navChrome: .liquidGlass, scheme: theme.scheme),
            ChromeFill(rgb: theme.scheme.surfaceContainerHigh, alpha: 0.80)
        )
        XCTAssertEqual(
            WorldChatBarGeometry.containerFill(navChrome: .m3Expressive, scheme: theme.scheme),
            ChromeFill(rgb: theme.scheme.surfaceContainerHigh, alpha: 0.90)
        )
        XCTAssertEqual(
            WorldChatBarGeometry.containerFill(navChrome: .lcarsSplitFrame, scheme: theme.scheme),
            ChromeFill(rgb: .black, alpha: 0.88)
        )
        XCTAssertEqual(
            WorldChatBarGeometry.containerFill(navChrome: .bottomDock, scheme: theme.scheme),
            ChromeFill(rgb: theme.scheme.surfaceContainer, alpha: 0.90)
        )
    }

    func testChatBarBorderNewPacks() {
        let theme = theme(for: .pipBoy)
        XCTAssertEqual(
            WorldChatBarGeometry.border(navChrome: .pipBoy, scheme: theme.scheme, focused: false),
            ChromeBorder(width: 1.25, rgb: theme.scheme.primary, alpha: 0.65)
        )
        XCTAssertEqual(
            WorldChatBarGeometry.border(navChrome: .pipBoy, scheme: theme.scheme, focused: true),
            ChromeBorder(width: 1.25, rgb: theme.scheme.primary, alpha: 1.0)
        )
        XCTAssertEqual(
            WorldChatBarGeometry.border(navChrome: .stargateCommand, scheme: theme.scheme, focused: false),
            ChromeBorder(width: 1.25, rgb: theme.scheme.primary, alpha: 0.55)
        )
        XCTAssertEqual(
            WorldChatBarGeometry.border(navChrome: .liquidGlass, scheme: theme.scheme, focused: false),
            ChromeBorder(width: 1, rgb: theme.scheme.onSurface, alpha: 0.24)
        )
        XCTAssertEqual(
            WorldChatBarGeometry.border(navChrome: .lcarsSplitFrame, scheme: theme.scheme, focused: false),
            ChromeBorder(width: 1.5, rgb: theme.scheme.secondary, alpha: 0.7)
        )
        XCTAssertEqual(
            WorldChatBarGeometry.border(navChrome: .bottomDock, scheme: theme.scheme, focused: false),
            ChromeBorder(width: 1, rgb: theme.scheme.outlineVariant, alpha: 0.75)
        )
    }

    func testChatBarElevationUnchangedSet() {
        XCTAssertEqual(WorldChatBarGeometry.tonalElevation(navChrome: .bottomDock), 4)
        XCTAssertEqual(WorldChatBarGeometry.tonalElevation(navChrome: .orbitalHud), 4)
        XCTAssertEqual(WorldChatBarGeometry.tonalElevation(navChrome: .liquidGlass), 0)
        XCTAssertEqual(WorldChatBarGeometry.tonalElevation(navChrome: .m3Expressive), 0)
        XCTAssertEqual(WorldChatBarGeometry.tonalElevation(navChrome: .pipBoy), 0)
    }

    func testChatRangeCycleAndLabels() {
        XCTAssertEqual(WorldChatRange.say.next(), .shout)
        XCTAssertEqual(WorldChatRange.shout.next(), .whisper)
        XCTAssertEqual(WorldChatRange.whisper.next(), .say)
        XCTAssertEqual(WorldChatRange.say.chatType, 1)
        XCTAssertEqual(WorldChatRange.shout.chatType, 2)
        XCTAssertEqual(WorldChatRange.whisper.chatType, 0)
        XCTAssertEqual(WorldChatRange.say.shortLabel, "Say")
        XCTAssertEqual(WorldChatRange.shout.shortLabel, "Shout")
        XCTAssertEqual(WorldChatRange.whisper.shortLabel, "Whisper")
        XCTAssertEqual(WorldChatRange.say.placeholder, "Say in local chat…")
        XCTAssertEqual(WorldChatRange.shout.placeholder, "Shout in local chat…")
        XCTAssertEqual(WorldChatRange.whisper.placeholder, "Whisper in local chat…")
    }

    func testChatRangeAccents() {
        let theme = theme(for: .pipBoy)
        XCTAssertEqual(
            WorldChatBarGeometry.rangeAccent(range: .say, scheme: theme.scheme),
            ChromeColorPair(foreground: theme.scheme.onPrimaryContainer, background: theme.scheme.primaryContainer)
        )
        XCTAssertEqual(
            WorldChatBarGeometry.rangeAccent(range: .shout, scheme: theme.scheme),
            ChromeColorPair(foreground: theme.scheme.onTertiaryContainer, background: theme.scheme.tertiaryContainer)
        )
        XCTAssertEqual(
            WorldChatBarGeometry.rangeAccent(range: .whisper, scheme: theme.scheme),
            ChromeColorPair(foreground: theme.scheme.onSecondaryContainer, background: theme.scheme.secondaryContainer)
        )
    }

    func testChatFeedConstants() {
        XCTAssertEqual(WorldChatBarGeometry.recentLineLimit, 12)
        XCTAssertEqual(WorldChatBarGeometry.feedMaxHeight, 144)
        XCTAssertEqual(WorldChatBarGeometry.emptyFeedText, "No nearby chat yet.")
        XCTAssertEqual(WorldChatBarGeometry.feedHeaderBackgroundAlpha, 0.35, accuracy: 0.001)
        XCTAssertEqual(WorldChatBarGeometry.barTestTag, "world_chat_bar")
        XCTAssertEqual(WorldChatBarGeometry.feedTestTag, "world_chat_feed")
        XCTAssertEqual(WorldChatBarGeometry.historyToggleTestTag, "world_chat_history_toggle")
        XCTAssertEqual(WorldChatBarGeometry.rangeToggleTestTag, "world_chat_range_toggle")
        XCTAssertEqual(WorldChatBarGeometry.inputTestTag, "world_chat_input")
        XCTAssertEqual(WorldChatBarGeometry.sendTestTag, "world_chat_send")
        XCTAssertEqual(WorldChatBarGeometry.openFullChatTestTag, "world_chat_open_full")
    }

    // MARK: - Adaptive split cockpit

    func testSplitHeaderBackgroundNewPacks() {
        let theme = theme(for: .pipBoy)
        XCTAssertEqual(AdaptiveSplitCockpitGeometry.headerBackground(navChrome: .pipBoy, scheme: theme.scheme), theme.scheme.background)
        XCTAssertEqual(AdaptiveSplitCockpitGeometry.headerBackground(navChrome: .stargateCommand, scheme: theme.scheme), theme.scheme.surfaceContainerLow)
        XCTAssertEqual(AdaptiveSplitCockpitGeometry.headerBackground(navChrome: .liquidGlass, scheme: theme.scheme), theme.scheme.surfaceContainerHigh)
        XCTAssertEqual(AdaptiveSplitCockpitGeometry.headerBackground(navChrome: .m3Expressive, scheme: theme.scheme), theme.scheme.surfaceContainerHigh)
        XCTAssertEqual(AdaptiveSplitCockpitGeometry.headerBackground(navChrome: .lcarsSplitFrame, scheme: theme.scheme), theme.scheme.surface)
        XCTAssertEqual(AdaptiveSplitCockpitGeometry.headerBackground(navChrome: .bottomDock, scheme: theme.scheme), theme.scheme.surfaceContainerLow)
    }

    func testSplitPaneTabs() {
        XCTAssertEqual(SplitCockpitPane.allCases.count, 5)
        XCTAssertEqual(SplitCockpitPane.chat.label, "Chat")
        XCTAssertEqual(SplitCockpitPane.radar.label, "Radar")
        XCTAssertEqual(SplitCockpitPane.search.label, "Search")
        XCTAssertEqual(SplitCockpitPane.outfits.label, "Outfits")
        XCTAssertEqual(SplitCockpitPane.voice.label, "Voice")
        XCTAssertEqual(SplitCockpitPane.chat.testTag, "split_pane_tab_chat")
        XCTAssertEqual(SplitCockpitPane.radar.testTag, "split_pane_tab_radar")
        XCTAssertEqual(SplitCockpitPane.search.testTag, "split_pane_tab_search")
        XCTAssertEqual(SplitCockpitPane.outfits.testTag, "split_pane_tab_outfits")
        XCTAssertEqual(SplitCockpitPane.voice.testTag, "split_pane_tab_voice")
        for pane in SplitCockpitPane.allCases {
            XCTAssertFalse(pane.systemImage.isEmpty, "\(pane) needs an SF Symbol")
        }
        XCTAssertEqual(AdaptiveSplitCockpitGeometry.paneTestTag, "adaptive_split_cockpit_pane")
        XCTAssertEqual(AdaptiveSplitCockpitGeometry.collapseTestTag, "split_cockpit_collapse")
        XCTAssertEqual(AdaptiveSplitCockpitGeometry.collapseContentDescription, "Collapse side cockpit")
        XCTAssertEqual(AdaptiveSplitCockpitGeometry.wideLayoutMinWidth, 840)
        XCTAssertGreaterThanOrEqual(AdaptiveSplitCockpitGeometry.minTouchTarget, 44)
    }

    func testSplitCockpitPaneWidthClamping() {
        XCTAssertEqual(AdaptiveSplitCockpitGeometry.paneWidth(for: 0), 0)
        XCTAssertEqual(AdaptiveSplitCockpitGeometry.paneWidth(for: -100), 0)

        // At 840 pt (36% = 302.4), clamps up to 320 pt while leaving 520 pt (> 50%) for 3D world.
        let atThreshold = AdaptiveSplitCockpitGeometry.paneWidth(for: 840)
        XCTAssertEqual(atThreshold, 320, accuracy: 0.01)
        XCTAssertGreaterThanOrEqual(840 - atThreshold, 420)

        // At 1024 pt (36% = 368.64), stays within [320, 420].
        let at1024 = AdaptiveSplitCockpitGeometry.paneWidth(for: 1024)
        XCTAssertEqual(at1024, 1024 * 0.36, accuracy: 0.01)
        XCTAssertGreaterThanOrEqual(at1024, AdaptiveSplitCockpitGeometry.minPaneWidth)
        XCTAssertLessThanOrEqual(at1024, AdaptiveSplitCockpitGeometry.maxPaneWidth)
        XCTAssertGreaterThanOrEqual(1024 - at1024, 512)

        // At 1194 pt and 1366 pt, clamps down to 420 pt max.
        XCTAssertEqual(AdaptiveSplitCockpitGeometry.paneWidth(for: 1194), 420, accuracy: 0.01)
        XCTAssertEqual(AdaptiveSplitCockpitGeometry.paneWidth(for: 1366), 420, accuracy: 0.01)

        // Even below 640 pt, never exceeds half of available width.
        let at500 = AdaptiveSplitCockpitGeometry.paneWidth(for: 500)
        XCTAssertLessThanOrEqual(at500, 250)
    }

    func testSplitCockpitStateTransitions() {
        var state = AdaptiveSplitCockpitState()
        XCTAssertEqual(state.selectedPane, .chat)
        XCTAssertEqual(state.visitedPanes, [.chat])
        XCTAssertTrue(state.isEnabled)
        XCTAssertTrue(state.isSplitVisible(isWorldTab: true, isZen: false, width: 1024))
        XCTAssertFalse(state.showsExpandControl(isWorldTab: true, isZen: false, width: 1024))

        // Lazy visited-pane accumulation across all five tabs.
        state.selectPane(.radar)
        XCTAssertEqual(state.selectedPane, .radar)
        XCTAssertEqual(state.visitedPanes, [.chat, .radar])

        state.selectPane(.search)
        state.selectPane(.outfits)
        state.selectPane(.voice)
        XCTAssertEqual(state.selectedPane, .voice)
        XCTAssertEqual(state.visitedPanes, Set(SplitCockpitPane.allCases))

        // Collapse hides split pane and shows expand control while preserving selection & visited panes.
        state.collapse()
        XCTAssertFalse(state.isEnabled)
        XCTAssertEqual(state.selectedPane, .voice)
        XCTAssertEqual(state.visitedPanes, Set(SplitCockpitPane.allCases))
        XCTAssertFalse(state.isSplitVisible(isWorldTab: true, isZen: false, width: 1024))
        XCTAssertTrue(state.showsExpandControl(isWorldTab: true, isZen: false, width: 1024))

        // Zen mode hides both split pane and expand control; leaving Zen restores collapsed state.
        XCTAssertFalse(state.isSplitVisible(isWorldTab: true, isZen: true, width: 1024))
        XCTAssertFalse(state.showsExpandControl(isWorldTab: true, isZen: true, width: 1024))
        XCTAssertTrue(state.showsExpandControl(isWorldTab: true, isZen: false, width: 1024))

        // Expanding restores split pane on the last selected pane.
        state.expand()
        XCTAssertTrue(state.isEnabled)
        XCTAssertEqual(state.selectedPane, .voice)
        XCTAssertTrue(state.isSplitVisible(isWorldTab: true, isZen: false, width: 1024))
        XCTAssertFalse(state.showsExpandControl(isWorldTab: true, isZen: false, width: 1024))

        // Zen mode while expanded hides cockpit and restores expanded state when turned off.
        XCTAssertFalse(state.isSplitVisible(isWorldTab: true, isZen: true, width: 1024))
        XCTAssertFalse(state.showsExpandControl(isWorldTab: true, isZen: true, width: 1024))
        XCTAssertTrue(state.isSplitVisible(isWorldTab: true, isZen: false, width: 1024))

        // Shrinking below 840 pt hides both split pane and expand control; growing back restores it.
        XCTAssertFalse(state.isSplitVisible(isWorldTab: true, isZen: false, width: 839))
        XCTAssertFalse(state.showsExpandControl(isWorldTab: true, isZen: false, width: 839))
        XCTAssertTrue(state.isSplitVisible(isWorldTab: true, isZen: false, width: 840))
        XCTAssertEqual(state.selectedPane, .voice)

        // Non-World tabs never show split cockpit or expand control.
        XCTAssertFalse(state.isSplitVisible(isWorldTab: false, isZen: false, width: 1024))
        XCTAssertFalse(state.showsExpandControl(isWorldTab: false, isZen: false, width: 1024))
    }

    // MARK: - Header-colour contrast floor (all 12 chromes)

    func testPanelHeaderContrastFloorAllChromes() {
        let chromes: [NavChrome] = [
            .bottomDock, .bottomTerminal, .lcarsSplitFrame, .topPivot,
            .leftRail, .bottomEditorial, .orbitalHud, .compactDock,
            .pipBoy, .stargateCommand, .liquidGlass, .m3Expressive,
        ]
        for chrome in chromes {
            let (_, pair) = headerColors(for: chrome)
            XCTAssertGreaterThanOrEqual(
                ColorContrast.contrastRatio(pair.foreground, pair.background),
                ColorContrast.wcagAAText,
                "\(chrome) panel header must meet WCAG AA text"
            )
        }
    }

    func testChipContrastFloorAllChromes() {
        let chromes: [NavChrome] = [
            .bottomDock, .bottomTerminal, .lcarsSplitFrame, .topPivot,
            .leftRail, .bottomEditorial, .orbitalHud, .compactDock,
            .pipBoy, .stargateCommand, .liquidGlass, .m3Expressive,
        ]
        for chrome in chromes {
            for active in [true, false] {
                let (_, pair) = chipColors(for: chrome, active: active)
                XCTAssertGreaterThanOrEqual(
                    ColorContrast.contrastRatio(pair.foreground, pair.background),
                    ColorContrast.wcagAAText,
                    "\(chrome) chip (active=\(active)) must meet WCAG AA text"
                )
            }
        }
    }

    // MARK: - HUD icon button geometry (all layout packs)

    func testHudIconButtonMinTouchTargetIs48Pt() {
        XCTAssertEqual(ThemedToolChromeGeometry.hudIconButtonMinSize, 48)
    }

    func testHudIconButtonGeometryMatchesChipAndMeetsContrastAcrossAllLayoutPacks() {
        for pack in LayoutPacks.all {
            let theme = LinkpointTheme.resolve(paletteKey: Palettes.default.key, layoutKey: pack.key)
            for active in [true, false] {
                let iconColors = ThemedToolChromeGeometry.hudIconButtonColors(
                    active: active,
                    accent: theme.scheme.primary,
                    accentSlot: .primary,
                    navChrome: pack.navChrome,
                    scheme: theme.scheme,
                    extra: theme.extra
                )
                let chipColors = ThemedToolChromeGeometry.hudChipColors(
                    active: active,
                    accent: theme.scheme.primary,
                    accentSlot: .primary,
                    navChrome: pack.navChrome,
                    scheme: theme.scheme,
                    extra: theme.extra
                )
                XCTAssertEqual(iconColors, chipColors, "\(pack.key) active=\(active) colors must match HUD chip")
                XCTAssertGreaterThanOrEqual(
                    ColorContrast.contrastRatio(iconColors.foreground, iconColors.background),
                    ColorContrast.wcagAAText,
                    "\(pack.key) icon button (active=\(active)) must meet WCAG AA text contrast"
                )
                XCTAssertEqual(
                    ThemedToolChromeGeometry.hudIconButtonBackground(
                        active: active,
                        navChrome: pack.navChrome,
                        scheme: theme.scheme,
                        baseBackground: iconColors.background
                    ),
                    ThemedToolChromeGeometry.hudChipBackground(
                        active: active,
                        navChrome: pack.navChrome,
                        scheme: theme.scheme,
                        baseBackground: chipColors.background
                    ),
                    "\(pack.key) active=\(active) background must match HUD chip"
                )
                XCTAssertEqual(
                    ThemedToolChromeGeometry.hudIconButtonCornerRadii(navChrome: pack.navChrome, pack: pack),
                    ThemedToolChromeGeometry.hudChipCornerRadii(navChrome: pack.navChrome, pack: pack),
                    "\(pack.key) corner radii must match HUD chip"
                )
                XCTAssertEqual(
                    ThemedToolChromeGeometry.hudIconButtonBorder(
                        navChrome: pack.navChrome,
                        accent: theme.scheme.primary,
                        scheme: theme.scheme,
                        active: active
                    ),
                    ThemedToolChromeGeometry.hudChipBorder(
                        navChrome: pack.navChrome,
                        accent: theme.scheme.primary,
                        scheme: theme.scheme,
                        active: active
                    ),
                    "\(pack.key) active=\(active) border must match HUD chip"
                )
            }
        }
    }
}

/// Session 1932: Android ce01e290 HUD icon button
/// bevel-rim forwarding (active depresses, explicit
/// border suppresses the duplicate rim).
final class HudIconButtonBevel1932Tests: XCTestCase {
    func testExplicitBorderRule1932() {
        typealias G = ThemedToolChromeGeometry
        XCTAssertFalse(G.shouldDrawHudIconButtonExplicitBorder(
            surfaceTreatment: .frosted, glassEnabled: true))
        XCTAssertTrue(G.shouldDrawHudIconButtonExplicitBorder(
            surfaceTreatment: .frosted, glassEnabled: false))
        for treatment in SurfaceTreatment.allCases
        where treatment != .frosted {
            XCTAssertTrue(G.shouldDrawHudIconButtonExplicitBorder(
                surfaceTreatment: treatment, glassEnabled: true))
        }
        XCTAssertTrue(G.shouldDrawHudIconButtonExplicitBorder(
            surfaceTreatment: nil, glassEnabled: true))
        // Recessed always draws, even frosted glass.
        XCTAssertTrue(G.hudIconButtonDrawExplicitBorder(
            recessed: true, surfaceTreatment: .frosted,
            glassEnabled: true))
        XCTAssertFalse(G.hudIconButtonDrawExplicitBorder(
            recessed: false, surfaceTreatment: .frosted,
            glassEnabled: true))
        // Hide-pad variant also needs recessed colours.
        XCTAssertTrue(G.hidePadButtonDrawExplicitBorder(
            drawExplicitBorder: true, hasRecessedColors: true))
        XCTAssertFalse(G.hidePadButtonDrawExplicitBorder(
            drawExplicitBorder: true, hasRecessedColors: false))
        XCTAssertFalse(G.hidePadButtonDrawExplicitBorder(
            drawExplicitBorder: false, hasRecessedColors: true))
    }

    func testHudBevelState1932() {
        typealias G = ThemedToolChromeGeometry
        let idle = G.hudIconButtonBevelState(
            active: false, drawExplicitBorder: true)
        XCTAssertTrue(idle.raised)
        XCTAssertFalse(idle.drawRim)
        XCTAssertTrue(idle.enabled)
        let active = G.hudIconButtonBevelState(
            active: true, drawExplicitBorder: true)
        XCTAssertFalse(active.raised)
        XCTAssertFalse(active.drawRim)
        let pressed = G.hudIconButtonBevelState(
            active: false, isPressed: true,
            drawExplicitBorder: false)
        XCTAssertFalse(pressed.raised)
        XCTAssertTrue(pressed.drawRim)
        let disabled = G.hudIconButtonBevelState(
            active: false, enabled: false,
            drawExplicitBorder: true)
        XCTAssertFalse(disabled.drawRim)
        XCTAssertFalse(disabled.enabled)
    }

    func testFilledTonalDefaults1932() {
        typealias G = ThemedToolChromeGeometry
        let idle = G.filledTonalIconButtonBevelState()
        XCTAssertTrue(idle.raised)
        XCTAssertTrue(idle.drawRim)
        XCTAssertTrue(idle.enabled)
        XCTAssertFalse(
            G.filledTonalIconButtonBevelState(active: true).raised)
        let noRim = G.filledTonalIconButtonBevelState(
            drawBevelRim: false)
        XCTAssertFalse(noRim.drawRim)
        XCTAssertTrue(noRim.raised)
        let disabled = G.filledTonalIconButtonBevelState(
            enabled: false, drawBevelRim: false)
        XCTAssertFalse(disabled.drawRim)
        XCTAssertFalse(disabled.enabled)
    }

    func testTopBarButtonBevelC1052() {
        typealias G = ThemedToolChromeGeometry
        // Skeuomorph: tactile bevel, rim always drawn,
        // corner floored at 8, raised only when idle.
        let idle = G.topBarButtonBevelState(
            forLayoutKey: "skeuomorph",
            selectedOrChecked: false, cornerSmall: 4)
        XCTAssertEqual(idle.chrome, .skeuomorphBevel)
        XCTAssertEqual(idle.cornerRadius, 8)
        XCTAssertTrue(idle.raised)
        XCTAssertTrue(idle.drawRim)
        let live = G.topBarButtonBevelState(
            forLayoutKey: "skeuomorph",
            selectedOrChecked: true, cornerSmall: 12)
        XCTAssertEqual(live.cornerRadius, 12)
        XCTAssertFalse(live.raised)
        XCTAssertTrue(live.drawRim)
        let pressed = G.topBarButtonBevelState(
            forLayoutKey: "skeuomorph",
            selectedOrChecked: false, isPressed: true,
            cornerSmall: 12)
        XCTAssertFalse(pressed.raised)
        // Retro packs keep retro chrome; pressed is
        // not sampled outside skeuomorph.
        for key in ["win95", "winamp"] {
            let retro = G.topBarButtonBevelState(
                forLayoutKey: key,
                selectedOrChecked: false, isPressed: true,
                cornerSmall: 4)
            XCTAssertEqual(retro.chrome, .retroBevel)
            XCTAssertTrue(retro.raised)
            XCTAssertFalse(retro.drawRim)
        }
        // Every other / unknown key: themed border.
        for key in ["orbital", "pipboy", nil] as [String?] {
            let plain = G.topBarButtonBevelState(
                forLayoutKey: key,
                selectedOrChecked: true, isPressed: true,
                cornerSmall: 4)
            XCTAssertEqual(plain.chrome, .themedBorder)
            XCTAssertFalse(plain.raised)
            XCTAssertFalse(plain.drawRim)
        }
    }

    func testTopBarButtonHostPlanC1054() {
        typealias G = ThemedToolChromeGeometry
        // Skeuomorph host: rim instead of explicit border,
        // depressed while selected or pressed.
        let idle = G.topBarButtonHostPlan(
            forLayoutKey: "skeuomorph",
            selectedOrChecked: false, cornerSmall: 4)
        XCTAssertEqual(idle.bevel.chrome, .skeuomorphBevel)
        XCTAssertTrue(idle.bevel.drawRim)
        XCTAssertTrue(idle.bevel.raised)
        XCTAssertFalse(idle.drawExplicitBorder)
        let live = G.topBarButtonHostPlan(
            forLayoutKey: "skeuomorph",
            selectedOrChecked: true, cornerSmall: 12)
        XCTAssertFalse(live.bevel.raised)
        XCTAssertFalse(live.drawExplicitBorder)
        let pressed = G.topBarButtonHostPlan(
            forLayoutKey: "skeuomorph",
            selectedOrChecked: false, isPressed: true,
            cornerSmall: 12)
        XCTAssertFalse(pressed.bevel.raised)
        // Retro and themed chrome: explicit border, no rim,
        // pressed never sampled outside skeuomorph.
        for key in ["win95", "winamp", "orbital", nil] as [String?] {
            let plan = G.topBarButtonHostPlan(
                forLayoutKey: key,
                selectedOrChecked: false, isPressed: true,
                cornerSmall: 4)
            XCTAssertTrue(plan.drawExplicitBorder, key ?? "nil")
            XCTAssertFalse(plan.bevel.drawRim, key ?? "nil")
            XCTAssertTrue(plan.bevel.raised, key ?? "nil")
        }
    }

    func testHudChipSubtitleForegroundOpaqueS1998() {
        typealias G = ThemedToolChromeGeometry
        XCTAssertEqual(G.hudChipSubtitleForegroundAlpha, 0.8)
        // Every chrome, active and inactive: the subtitle
        // verdict is an opaque colour meeting the AA text
        // floor against the chip background token (the
        // pre-s1998 alpha arm could fall below it over a
        // bright world showing through the fill).
        for chrome in NavChrome.allCases {
            for active in [true, false] {
                let (_, pair) = chipColors(for: chrome, active: active)
                let subtitle = G.hudChipSubtitleForeground(colors: pair)
                XCTAssertGreaterThanOrEqual(
                    ColorContrast.contrastRatio(subtitle, pair.background),
                    ColorContrast.wcagAAText,
                    "\(chrome) active=\(active)")
            }
        }
        // Hierarchy preserved where it already passes:
        // white on black composites to the 0.8 grey and is
        // returned untouched (contrast well above AA).
        let pair = ChromeColorPair(foreground: .white, background: .black)
        let subtitle = G.hudChipSubtitleForeground(colors: pair)
        XCTAssertEqual(subtitle.red, 0.8, accuracy: 0.0001)
        XCTAssertEqual(subtitle.green, 0.8, accuracy: 0.0001)
        XCTAssertEqual(subtitle.blue, 0.8, accuracy: 0.0001)
        // A dim composite that would fail AA is raised:
        // mid-grey on mid-grey cannot stay at the composite.
        let grey = LinkpointRGB(red: 0.5, green: 0.5, blue: 0.5)
        let flat = ChromeColorPair(foreground: grey, background: grey)
        let raised = G.hudChipSubtitleForeground(colors: flat)
        XCTAssertGreaterThanOrEqual(
            ColorContrast.contrastRatio(raised, grey),
            ColorContrast.wcagAAText)
    }

    // Session 2054: skeuomorph bevel enabled forwarding
    // (Android af6aef2a) + preview-card bevel (348f248f).
    func testSkeuomorphBevelEnabledForwardingSession2054() {
        typealias Policy = SkeuomorphBevelEnabledPolicy
        for surface in Policy.Surface.allCases {
            let on = Policy.bevelState(
                surface: surface, raised: true,
                drawRim: true, enabled: true
            )
            XCTAssertEqual(on.alphaScale, 1)
            XCTAssertTrue(on.raised)
            let off = Policy.bevelState(
                surface: surface, raised: false,
                drawRim: false, enabled: false
            )
            XCTAssertEqual(off.alphaScale, 0.38, accuracy: 0.0001)
            XCTAssertFalse(off.raised)
            XCTAssertFalse(off.drawRim)
            XCTAssertFalse(off.enabled)
        }
        XCTAssertEqual(Policy.Surface.allCases.count, 5)
    }

    func testSkeuomorphBevelPaletteAlphasSession2054() {
        typealias Policy = SkeuomorphBevelEnabledPolicy
        let raisedLight = Policy.paletteAlphas(
            isLight: true, raised: true, enabled: true
        )
        XCTAssertEqual(raisedLight.topSheen, 0.14, accuracy: 0.0001)
        XCTAssertEqual(raisedLight.bottomSheen, 0.08, accuracy: 0.0001)
        XCTAssertEqual(raisedLight.topArc, 0.42, accuracy: 0.0001)
        XCTAssertEqual(raisedLight.bottomArc, 0.24, accuracy: 0.0001)
        let sunkenDarkOff = Policy.paletteAlphas(
            isLight: false, raised: false, enabled: false
        )
        XCTAssertEqual(
            sunkenDarkOff.topSheen, 0.22 * 0.38, accuracy: 0.0001
        )
        XCTAssertEqual(
            sunkenDarkOff.bottomSheen, 0.06 * 0.38, accuracy: 0.0001
        )
        XCTAssertEqual(
            sunkenDarkOff.topArc, 0.40 * 0.38, accuracy: 0.0001
        )
        XCTAssertEqual(
            sunkenDarkOff.bottomArc, 0.14 * 0.38, accuracy: 0.0001
        )
    }

    func testSkeuomorphPreviewCardBevelSession2054() {
        typealias Policy = SkeuomorphBevelEnabledPolicy
        let card = Policy.previewCardBevel(
            chrome: .skeuomorphTactile,
            cornerMediumPt: 16, cardElevationPt: 3
        )
        XCTAssertTrue(card.appliesBevel)
        XCTAssertEqual(card.cornerRadiusPt, 16)
        XCTAssertTrue(card.raised)
        XCTAssertFalse(card.drawRim)
        XCTAssertEqual(card.shadowElevationPt, 3)
        for chrome in [PreviewCardChrome.standard, .brutalistFrame] {
            let other = Policy.previewCardBevel(
                chrome: chrome, cornerMediumPt: 16,
                cardElevationPt: 3
            )
            XCTAssertFalse(other.appliesBevel)
            XCTAssertEqual(other.shadowElevationPt, 3)
        }
        let garbage = Policy.previewCardBevel(
            chrome: .skeuomorphTactile,
            cornerMediumPt: .nan, cardElevationPt: -2
        )
        XCTAssertEqual(garbage.cornerRadiusPt, 0)
        XCTAssertEqual(garbage.shadowElevationPt, 0)
    }
}


/// Mirror cycle 1142: bevel high-contrast rim
/// forwarding (Android ec13f6c4) -- every one of
/// the five af6aef2a forwarding surfaces floors
/// its rim at max(controlBorderWidth, 2 pt) in
/// high contrast, keeps the 1 pt rim otherwise,
/// and zeroes the sheen alpha scale in HC even
/// when disabled.
final class SkeuomorphBevelHighContrastRimC1142Tests:
    XCTestCase
{
    func testRimFloorsAtTwoInHighContrast() {
        for surface in SkeuomorphBevelEnabledPolicy
            .Surface.allCases {
            let state = SkeuomorphBevelEnabledPolicy
                .bevelState(
                    surface: surface, raised: true,
                    drawRim: true, enabled: true,
                    highContrast: true,
                    controlBorderWidthPt: 1)
            XCTAssertEqual(state.rimWidthPt, 2,
                           "\(surface)")
            XCTAssertTrue(state.highContrast)
        }
    }

    func testRimKeepsWiderControlWidthInHighContrast() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy.rimWidthPt(
                highContrast: true,
                controlBorderWidthPt: 3.5),
            3.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy.rimWidthPt(
                highContrast: true,
                controlBorderWidthPt: .nan),
            2)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy.rimWidthPt(
                highContrast: true,
                controlBorderWidthPt: -4),
            2)
    }

    func testStandardRimAndAlphaScaleUnchanged() {
        let enabled = SkeuomorphBevelEnabledPolicy
            .bevelState(
                surface: .themedSurface, raised: false,
                drawRim: true, enabled: true,
                controlBorderWidthPt: 4)
        XCTAssertEqual(enabled.rimWidthPt, 1)
        XCTAssertEqual(enabled.alphaScale, 1)
        XCTAssertFalse(enabled.highContrast)
        let disabledHC = SkeuomorphBevelEnabledPolicy
            .bevelState(
                surface: .textFieldWell, raised: false,
                drawRim: true, enabled: false,
                highContrast: true)
        XCTAssertEqual(disabledHC.alphaScale, 0)
        let disabled = SkeuomorphBevelEnabledPolicy
            .bevelState(
                surface: .textFieldWell, raised: false,
                drawRim: true, enabled: false)
        XCTAssertEqual(disabled.alphaScale, 0.38)
        XCTAssertEqual(disabled.rimWidthPt, 1)
    }
}

/// Session 2062: bevel five-site host plan pins --
/// rim stroke gating, HC rim floor with zeroed
/// sheen, disabled scaling, garbage sanitising and
/// the decorative-only contract.
final class SkeuomorphBevelHostS2062Tests: XCTestCase {
    func testRimlessPlanDrawsNoRim() {
        let state = SkeuomorphBevelEnabledPolicy
            .bevelState(
                surface: .floaterCaptionButton,
                raised: true, drawRim: false,
                enabled: true)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                state: state, isLight: true,
                cornerRadiusPt: 8)
        XCTAssertFalse(plan.drawsRim)
        XCTAssertEqual(plan.rimWidthPt, 0)
        XCTAssertEqual(plan.cornerRadiusPt, 8)
        XCTAssertFalse(plan.hitTestingEnabled)
        XCTAssertTrue(plan.voiceOverHidden)
    }

    func testHighContrastRimFloorAndZeroSheen() {
        for surface in SkeuomorphBevelEnabledPolicy
            .Surface.allCases {
            let state = SkeuomorphBevelEnabledPolicy
                .bevelState(
                    surface: surface, raised: false,
                    drawRim: true, enabled: false,
                    highContrast: true,
                    controlBorderWidthPt: 1)
            let plan = SkeuomorphBevelEnabledPolicy
                .hostPlan(
                    state: state, isLight: false,
                    cornerRadiusPt: 6)
            XCTAssertTrue(plan.drawsRim, "\(surface)")
            XCTAssertEqual(plan.rimWidthPt, 2)
            XCTAssertEqual(plan.alphas.topSheen, 0)
            XCTAssertEqual(plan.alphas.bottomArc, 0)
        }
    }

    func testDisabledScalingAndGarbageCorner() {
        let state = SkeuomorphBevelEnabledPolicy
            .bevelState(
                surface: .segmentedSelector,
                raised: true, drawRim: true,
                enabled: false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                state: state, isLight: true,
                cornerRadiusPt: .nan)
        XCTAssertEqual(plan.rimWidthPt, 1)
        XCTAssertEqual(plan.cornerRadiusPt, 0)
        XCTAssertEqual(
            plan.alphas.topArc, 0.42 * 0.38,
            accuracy: 0.0001)
    }
}

/// Session 2063: bevel host gate pins -- only the
/// skeuomorph tactile pack bevels; retro win95/winamp
/// and every other/unknown key render unchanged.
final class SkeuomorphBevelHostGateS2063Tests: XCTestCase {
    private func state()
        -> SkeuomorphBevelEnabledPolicy.BevelState {
        SkeuomorphBevelEnabledPolicy.bevelState(
            surface: .themedSurface, raised: true,
            drawRim: true, enabled: true)
    }

    func testOnlySkeuomorphApplies() {
        XCTAssertTrue(SkeuomorphBevelEnabledPolicy
            .hostApplies(layoutKey: "skeuomorph"))
        for key in ["win95", "winamp", "brutalist",
                    "cyberpunk", "swiss"] {
            XCTAssertFalse(SkeuomorphBevelEnabledPolicy
                .hostApplies(layoutKey: key), "\(key)")
        }
    }

    func testUnknownAndNilKeysDoNotApply() {
        XCTAssertFalse(SkeuomorphBevelEnabledPolicy
            .hostApplies(layoutKey: nil))
        XCTAssertFalse(SkeuomorphBevelEnabledPolicy
            .hostApplies(layoutKey: "not_a_pack"))
        XCTAssertFalse(SkeuomorphBevelEnabledPolicy
            .hostApplies(layoutKey: ""))
    }

    func testGatedPlanNilOffSkeuomorph() {
        XCTAssertNil(SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "win95", state: state(),
                isLight: true, cornerRadiusPt: 8))
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state(),
                isLight: true, cornerRadiusPt: 8)
        XCTAssertEqual(plan?.surface, .themedSurface)
        XCTAssertEqual(plan?.rimWidthPt, 1)
        XCTAssertEqual(plan?.cornerRadiusPt, 8)
    }
}

/// Mirror cycle 1144: segmented-segment bevel host
/// pins (Android af6aef2a segmented arm).
final class SegmentedSegmentBevelHostC1144Tests:
    XCTestCase {
    func testRaisedOnlyUnselectedUnpressed() {
        let idle = SkeuomorphBevelEnabledPolicy
            .segmentedSegmentState(
                selected: false, isPressed: false,
                enabled: true)
        XCTAssertEqual(idle.surface, .segmentedSelector)
        XCTAssertTrue(idle.raised)
        XCTAssertTrue(idle.drawRim)
        XCTAssertEqual(idle.alphaScale, 1)
        for (selected, pressed) in
            [(true, false), (false, true), (true, true)] {
            let state = SkeuomorphBevelEnabledPolicy
                .segmentedSegmentState(
                    selected: selected,
                    isPressed: pressed, enabled: true)
            XCTAssertFalse(state.raised)
            XCTAssertTrue(state.drawRim)
        }
    }

    func testDisabledAndHighContrastAlpha() {
        let disabled = SkeuomorphBevelEnabledPolicy
            .segmentedSegmentState(
                selected: false, isPressed: false,
                enabled: false)
        XCTAssertEqual(disabled.alphaScale, 0.38,
                       accuracy: 1e-9)
        let hc = SkeuomorphBevelEnabledPolicy
            .segmentedSegmentState(
                selected: false, isPressed: false,
                enabled: false, highContrast: true,
                controlBorderWidthPt: 1)
        XCTAssertEqual(hc.alphaScale, 0)
        XCTAssertEqual(hc.rimWidthPt, 2)
    }

    func testCornerFloorEightPoints() {
        let policy = SkeuomorphBevelEnabledPolicy.self
        XCTAssertEqual(
            policy.segmentedSegmentCornerRadiusPt(
                cornerSmallPt: 4), 8)
        XCTAssertEqual(
            policy.segmentedSegmentCornerRadiusPt(
                cornerSmallPt: 12), 12)
        XCTAssertEqual(
            policy.segmentedSegmentCornerRadiusPt(
                cornerSmallPt: .nan), 8)
        XCTAssertEqual(
            policy.segmentedSegmentCornerRadiusPt(
                cornerSmallPt: -3), 8)
    }
}

/// Session 2064: floater caption bevel host pins --
/// the close-button call site is raised, rimmed and
/// always enabled; high contrast floors the rim and
/// zeroes the sheen (Android ec13f6c4).
final class SkeuomorphBevelCaptionHostS2064Tests:
    XCTestCase {
    func testCaptionPlanRaisedRimmedEnabled() {
        let state = SkeuomorphBevelEnabledPolicy
            .bevelState(
                surface: .floaterCaptionButton,
                raised: true, drawRim: true,
                enabled: true)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph",
                state: state, isLight: true,
                cornerRadiusPt: 6)
        XCTAssertEqual(
            plan?.surface, .floaterCaptionButton)
        XCTAssertEqual(plan?.drawsRim, true)
        XCTAssertEqual(plan?.rimWidthPt, 1)
        XCTAssertEqual(plan?.cornerRadiusPt, 6)
        XCTAssertEqual(plan?.hitTestingEnabled, false)
        XCTAssertEqual(plan?.voiceOverHidden, true)
        XCTAssertGreaterThan(
            plan?.alphas.topArc ?? 0, 0)
    }

    func testCaptionPlanHighContrast() {
        let state = SkeuomorphBevelEnabledPolicy
            .bevelState(
                surface: .floaterCaptionButton,
                raised: true, drawRim: true,
                enabled: true, highContrast: true,
                controlBorderWidthPt: 1)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph",
                state: state, isLight: false,
                cornerRadiusPt: 6)
        XCTAssertEqual(plan?.rimWidthPt, 2)
        XCTAssertEqual(plan?.alphas.topArc, 0)
        XCTAssertEqual(plan?.alphas.bottomArc, 0)
        XCTAssertNil(SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "win95", state: state,
                isLight: false, cornerRadiusPt: 6))
    }
}

/// Session 2065: desktop taskbar toggle bevel pins
/// -- raised only when inactive (Android af6aef2a
/// bevelRaised = !active), enabled forwarded so a
/// disabled dock toggle scales to 0.38, high
/// contrast zeroes the sheen and floors the rim.
final class SkeuomorphBevelTaskbarHostS2065Tests:
    XCTestCase {
    func testInactiveRaisedActiveSunken() {
        let inactive = SkeuomorphBevelEnabledPolicy
            .desktopTaskbarToggleState(
                active: false, enabled: true)
        XCTAssertEqual(
            inactive.surface, .desktopTaskbarToggle)
        XCTAssertTrue(inactive.raised)
        XCTAssertTrue(inactive.drawRim)
        XCTAssertEqual(inactive.alphaScale, 1)
        let active = SkeuomorphBevelEnabledPolicy
            .desktopTaskbarToggleState(
                active: true, enabled: true)
        XCTAssertFalse(active.raised)
        XCTAssertTrue(active.drawRim)
    }

    func testDisabledAndHighContrast() {
        let disabled = SkeuomorphBevelEnabledPolicy
            .desktopTaskbarToggleState(
                active: false, enabled: false)
        XCTAssertEqual(disabled.alphaScale, 0.38)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph",
                state: disabled, isLight: true,
                cornerRadiusPt: 4)
        XCTAssertEqual(plan?.cornerRadiusPt, 4)
        XCTAssertEqual(plan?.rimWidthPt, 1)
        XCTAssertEqual(plan?.hitTestingEnabled, false)
        XCTAssertEqual(plan?.voiceOverHidden, true)
        let hc = SkeuomorphBevelEnabledPolicy
            .desktopTaskbarToggleState(
                active: true, enabled: false,
                highContrast: true,
                controlBorderWidthPt: 1)
        XCTAssertEqual(hc.alphaScale, 0)
        XCTAssertEqual(hc.rimWidthPt, 2)
        XCTAssertNil(SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "win95", state: hc,
                isLight: true, cornerRadiusPt: 4))
    }
}

/// Session 2066: text-field-well bevel pins --
/// always sunken and rimless (Android af6aef2a
/// raised = false, drawRim = false), enabled
/// forwarded so a disabled field scales to 0.38,
/// corner cornerSmall floored at 8 pt or 0 when
/// rectangular, high contrast zeroes the sheen.
final class SkeuomorphBevelTextFieldWellS2066Tests:
    XCTestCase {
    func testWellSunkenRimless() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertFalse(state.raised)
        XCTAssertFalse(state.drawRim)
        XCTAssertEqual(state.alphaScale, 1)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph",
                state: state, isLight: true,
                cornerRadiusPt: 8)
        XCTAssertEqual(plan?.drawsRim, false)
        XCTAssertEqual(plan?.rimWidthPt, 0)
        XCTAssertEqual(plan?.hitTestingEnabled, false)
        XCTAssertEqual(plan?.voiceOverHidden, true)
    }

    func testWellCornerRadius() {
        let policy = SkeuomorphBevelEnabledPolicy.self
        XCTAssertEqual(
            policy.textFieldWellCornerRadiusPt(
                isRectangular: true, cornerSmallPt: 12),
            0)
        XCTAssertEqual(
            policy.textFieldWellCornerRadiusPt(
                isRectangular: false, cornerSmallPt: 4),
            8)
        XCTAssertEqual(
            policy.textFieldWellCornerRadiusPt(
                isRectangular: false, cornerSmallPt: 12),
            12)
        XCTAssertEqual(
            policy.textFieldWellCornerRadiusPt(
                isRectangular: false,
                cornerSmallPt: .infinity),
            8)
    }

    func testDisabledAndHighContrast() {
        let disabled = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: false)
        XCTAssertEqual(disabled.alphaScale, 0.38)
        let hc = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(
                enabled: false, highContrast: true,
                controlBorderWidthPt: 1)
        XCTAssertEqual(hc.alphaScale, 0)
        XCTAssertNil(SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "win95", state: hc,
                isLight: true, cornerRadiusPt: 8))
    }
}

final class SkeuomorphBevelThemedSurfaceS2067Tests:
    XCTestCase {
    func testSurfaceRaisedRimOnlyWithoutBorder() {
        let policy = SkeuomorphBevelEnabledPolicy.self
        let rimless = policy.themedSurfaceState(
            hasResolvedBorder: false, enabled: true)
        XCTAssertEqual(rimless.surface, .themedSurface)
        XCTAssertTrue(rimless.raised)
        XCTAssertTrue(rimless.drawRim)
        XCTAssertEqual(rimless.alphaScale, 1)
        let bordered = policy.themedSurfaceState(
            bevelRaised: false,
            hasResolvedBorder: true, enabled: true)
        XCTAssertFalse(bordered.raised)
        XCTAssertFalse(bordered.drawRim)
        let plan = policy.hostPlan(
            layoutKey: "skeuomorph",
            state: bordered, isLight: false,
            cornerRadiusPt: 12)
        XCTAssertEqual(plan?.drawsRim, false)
        XCTAssertEqual(plan?.rimWidthPt, 0)
        XCTAssertEqual(plan?.hitTestingEnabled, false)
        XCTAssertEqual(plan?.voiceOverHidden, true)
    }

    func testSurfaceCornerByRole() {
        let policy = SkeuomorphBevelEnabledPolicy.self
        func corner(
            _ role: TonalSurfaceBorderSuppressionPolicy
                .SurfaceRole,
            rectangular: Bool = false
        ) -> Double {
            policy.themedSurfaceCornerRadiusPt(
                role: role,
                isRectangular: rectangular,
                cornerSmallPt: 4,
                cornerMediumPt: 12,
                cornerLargePt: 20)
        }
        XCTAssertEqual(corner(.badge), 4)
        XCTAssertEqual(corner(.card), 12)
        XCTAssertEqual(corner(.tile), 12)
        XCTAssertEqual(corner(.panel), 20)
        XCTAssertEqual(corner(.viewportOverlay), 20)
        XCTAssertEqual(
            corner(.card, rectangular: true), 0)
        XCTAssertEqual(
            policy.themedSurfaceCornerRadiusPt(
                role: .card, isRectangular: false,
                cornerSmallPt: 4,
                cornerMediumPt: .infinity,
                cornerLargePt: 20),
            0)
    }

    func testDisabledAndHighContrast() {
        let policy = SkeuomorphBevelEnabledPolicy.self
        let disabled = policy.themedSurfaceState(
            hasResolvedBorder: false, enabled: false)
        XCTAssertEqual(disabled.alphaScale, 0.38)
        let hc = policy.themedSurfaceState(
            hasResolvedBorder: false, enabled: false,
            highContrast: true,
            controlBorderWidthPt: 1)
        XCTAssertEqual(hc.alphaScale, 0)
        XCTAssertEqual(hc.rimWidthPt, 2)
        XCTAssertNil(policy.hostPlan(
            layoutKey: "win95", state: hc,
            isLight: true, cornerRadiusPt: 12))
    }
}

/// Session 2138: bevel per-field adoption at the
/// language-picker search well. The s2063 gate is
/// key-keyed to the skeuomorph pack, which is not in
/// LayoutPacks.all yet (catch-up G-544-1), so every
/// shipped pack resolves a nil host plan and keeps
/// its existing well chrome; the skeuomorph key
/// resolves the sunken rimless plan at the floored
/// corner. Pins that reality so the adoption cannot
/// silently bevel another pack.
final class SkeuomorphBevelLanguagePickerS2138Tests:
    XCTestCase {
    func testGateNilForShippedPacks() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        for pack in LayoutPacks.all {
            XCTAssertNil(
                SkeuomorphBevelEnabledPolicy.hostPlan(
                    layoutKey: pack.key, state: state,
                    isLight: true,
                    cornerRadiusPt:
                        SkeuomorphBevelEnabledPolicy
                        .textFieldWellCornerRadiusPt(
                            isRectangular:
                                pack.cornerSmall == 0,
                            cornerSmallPt:
                                Double(pack.cornerSmall))),
                pack.key)
        }
    }

    func testSkeuomorphKeyResolvesWellPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true,
                cornerRadiusPt:
                    SkeuomorphBevelEnabledPolicy
                    .textFieldWellCornerRadiusPt(
                        isRectangular: false,
                        cornerSmallPt: 4))
        XCTAssertEqual(plan?.surface, .textFieldWell)
        XCTAssertEqual(plan?.drawsRim, false)
        XCTAssertEqual(plan?.cornerRadiusPt, 8)
        XCTAssertEqual(plan?.hitTestingEnabled, false)
        XCTAssertEqual(plan?.voiceOverHidden, true)
    }
}

/// Session 2139: bevel per-field adoption at the
/// grid-search well, second field after s2138's
/// language picker. Pins the two corner arms the
/// s2138 tests did not: a rectangular pack geometry
/// resolves a 0 pt corner even with a nonzero
/// cornerSmall, and a cornerSmall above the floor
/// passes through unchanged; the plan stays sunken
/// rimless (rim width 0) and decorative.
final class SkeuomorphBevelGridSearchS2139Tests:
    XCTestCase {
    func testRectangularGeometryZeroCorner() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false,
                cornerRadiusPt:
                    SkeuomorphBevelEnabledPolicy
                    .textFieldWellCornerRadiusPt(
                        isRectangular: true,
                        cornerSmallPt: 12))
        XCTAssertEqual(plan?.surface, .textFieldWell)
        XCTAssertEqual(plan?.cornerRadiusPt, 0)
        XCTAssertEqual(plan?.drawsRim, false)
        XCTAssertEqual(plan?.rimWidthPt, 0)
    }

    func testCornerAboveFloorPassesThrough() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true,
                cornerRadiusPt:
                    SkeuomorphBevelEnabledPolicy
                    .textFieldWellCornerRadiusPt(
                        isRectangular: false,
                        cornerSmallPt: 16))
        XCTAssertEqual(plan?.cornerRadiusPt, 16)
        XCTAssertEqual(plan?.hitTestingEnabled, false)
        XCTAssertEqual(plan?.voiceOverHidden, true)
        XCTAssertNil(
            SkeuomorphBevelEnabledPolicy.hostPlan(
                layoutKey: nil, state: state,
                isLight: true, cornerRadiusPt: 16))
    }
}

/// Session 2140: bevel per-field adoption at the
/// minimap waypoint X well, third field after
/// s2138/s2139. Pins the corner arms those tests
/// did not: a cornerSmall below the floor resolves
/// to 8 pt, a non-finite cornerSmall resolves to
/// the same floor, and the well state stays sunken
/// rimless with enabled forwarded.
final class SkeuomorphBevelWaypointXS2140Tests:
    XCTestCase {
    func testCornerBelowFloorResolvesToFloor() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        XCTAssertEqual(state.enabled, true)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false,
                cornerRadiusPt:
                    SkeuomorphBevelEnabledPolicy
                    .textFieldWellCornerRadiusPt(
                        isRectangular: false,
                        cornerSmallPt: 4))
        XCTAssertEqual(plan?.cornerRadiusPt, 8)
        XCTAssertEqual(plan?.drawsRim, false)
    }

    func testNonFiniteCornerResolvesToFloor() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: .infinity),
            8)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: .nan),
            8)
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertNil(
            SkeuomorphBevelEnabledPolicy.hostPlan(
                layoutKey: "polished", state: state,
                isLight: true, cornerRadiusPt: 8))
    }
}

/// Mirror cycle 1198: bevel per-field adoption at
/// the minimap waypoint Y well, fourth field after
/// s2138-s2140, completing the coordinate pair.
/// Pins the corner arms those tests did not: a
/// rectangular pack resolves to 0 pt even with a
/// large cornerSmall, an above-floor cornerSmall
/// passes through unchanged, and a light
/// skeuomorph plan is non-nil rimless.
final class SkeuomorphBevelWaypointYC1198Tests:
    XCTestCase {
    func testRectangularCornerResolvesToZero() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: true,
                    cornerSmallPt: 16),
            0)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: true,
                    cornerSmallPt: 0),
            0)
    }

    func testAboveFloorCornerPassesThrough() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 16),
            16)
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true,
                cornerRadiusPt:
                    SkeuomorphBevelEnabledPolicy
                    .textFieldWellCornerRadiusPt(
                        isRectangular: false,
                        cornerSmallPt: 16))
        XCTAssertEqual(plan?.cornerRadiusPt, 16)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2141: bevel per-field adoption at the
/// minimap SLurl destination well, fifth field
/// after s2138-c1198. Pins the corner arms those
/// tests did not: an exact-floor cornerSmall
/// stays at 8 pt, a negative cornerSmall resolves
/// to the floor, and a rectangular pack resolves
/// to 0 pt even with a non-finite cornerSmall
/// (rectangular is checked first).
final class SkeuomorphBevelSlurlDestinationS2141Tests:
    XCTestCase {
    func testExactFloorAndNegativeResolveToFloor() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 8),
            8)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: -4),
            8)
    }

    func testRectangularNonFiniteResolvesToZero() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: true,
                    cornerSmallPt: .nan),
            0)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: true,
                    cornerSmallPt: .infinity),
            0)
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
    }
}

/// Mirror cycle 1199: bevel per-field adoption at
/// the World Map quick-SLurl well, sixth field
/// after s2138-s2141. Pins the corner arms those
/// tests did not: a fractional cornerSmall just
/// below the floor resolves to 8 pt, a fractional
/// cornerSmall just above the floor passes through
/// unchanged, and an empty layout key resolves a
/// nil host plan like every non-skeuomorph key.
final class SkeuomorphBevelWorldMapSlurlC1199Tests:
    XCTestCase {
    func testFractionalCornerAroundFloor() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 7.999),
            8)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 8.5),
            8.5)
    }

    func testEmptyLayoutKeyResolvesNilPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        XCTAssertNil(
            SkeuomorphBevelEnabledPolicy.hostPlan(
                layoutKey: "", state: state,
                isLight: false, cornerRadiusPt: 8.5))
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 8.5)
        XCTAssertEqual(plan?.cornerRadiusPt, 8.5)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2142: bevel per-field adoption at the
/// Places SLurl well, seventh field after
/// s2138-c1199. Pins the exact-floor and large
/// corner arms, plus the disabled state resolving
/// a rimless sunken light plan.
final class SkeuomorphBevelPlacesSlurlS2142Tests:
    XCTestCase {
    func testExactFloorAndLargeCorner() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 8),
            8)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 24),
            24)
    }

    func testDisabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: false)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 24)
        XCTAssertEqual(plan?.cornerRadiusPt, 24)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1200: bevel per-field adoption
/// at the Places landmark search well, eighth
/// field after s2138-s2142. Pins the below-floor
/// and rectangular corner arms, plus the enabled
/// state resolving a rimless sunken light plan.
final class SkeuomorphBevelLandmarkSearchC1200Tests:
    XCTestCase {
    func testBelowFloorAndRectangularCorner() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 4),
            8)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: true,
                    cornerSmallPt: 12),
            0)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 8)
        XCTAssertEqual(plan?.cornerRadiusPt, 8)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2143: bevel per-field adoption at
/// the Places directory search well, ninth
/// field after s2138-c1200. Pins the
/// above-floor and non-finite corner arms,
/// plus the enabled state resolving a
/// rimless sunken dark plan.
final class SkeuomorphBevelDirectorySearchS2143Tests:
    XCTestCase {
    func testAboveFloorAndNonFiniteCorner() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 16),
            16)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: .nan),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 16)
        XCTAssertEqual(plan?.cornerRadiusPt, 16)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2144: bevel per-field adoption at
/// the Places history search well, tenth
/// field after s2138-s2143. Pins the
/// fractional below-floor and negative-
/// infinity corner arms, plus the enabled
/// state resolving a rimless sunken light
/// plan.
final class SkeuomorphBevelHistorySearchS2144Tests:
    XCTestCase {
    func testFractionalAndNegativeInfinityCorner() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 7.5),
            8)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: -.infinity),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 12)
        XCTAssertEqual(plan?.cornerRadiusPt, 12)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1201: bevel per-field adoption
/// at the Places create-landmark name well,
/// eleventh field after s2138-s2144. Pins the
/// non-finite and rectangular corner arms, plus
/// the enabled state resolving a rimless sunken
/// dark plan at an above-floor corner.
final class SkeuomorphBevelCreateLandmarkNameC1201Tests:
    XCTestCase {
    func testNonFiniteAndRectangularCorner() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: .infinity),
            8)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: true,
                    cornerSmallPt: 20),
            0)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 20)
        XCTAssertEqual(plan?.cornerRadiusPt, 20)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2145: bevel per-field adoption at
/// the Places create-landmark description
/// well, twelfth field after s2138-s2144 and
/// c1201. Pins the NaN and below-floor corner
/// arms, plus the enabled state resolving a
/// rimless sunken light plan.
final class SkeuomorphBevelLandmarkDescS2145Tests:
    XCTestCase {
    func testNaNAndBelowFloorCorner() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: .nan),
            8)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 2),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 16)
        XCTAssertEqual(plan?.cornerRadiusPt, 16)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1202: bevel per-field
/// adoption at the inline transcript
/// search well, thirteenth field after
/// s2138-s2145 and c1201. Pins the
/// rectangular and infinity corner arms,
/// plus the enabled state resolving a
/// rimless sunken dark plan.
final class SkeuomorphBevelTranscriptC1202Tests:
    XCTestCase {
    func testRectangularAndInfinityCorner() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: true,
                    cornerSmallPt: 16),
            0)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: .infinity),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 8)
        XCTAssertEqual(plan?.cornerRadiusPt, 8)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2146: bevel per-field adoption at
/// the IM inbox filter well, fourteenth field
/// after s2138-s2145, c1201 and c1202. Pins
/// the fractional above-floor and negative
/// corner arms, plus the enabled state
/// resolving a rimless sunken light plan.
final class SkeuomorphBevelImInboxS2146Tests:
    XCTestCase {
    func testFractionalAndNegativeCorner() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 9.5),
            9.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: -3),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 10)
        XCTAssertEqual(plan?.cornerRadiusPt, 10)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2147: bevel per-field adoption at
/// the inventory search well, fifteenth field
/// after s2138-s2146, c1201 and c1202. Pins
/// the fractional above-floor and below-floor
/// corner arms, plus the enabled state
/// resolving a rimless sunken dark plan.
final class SkeuomorphBevelInventorySearchS2147Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 12.25),
            12.25)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 7.25),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 12)
        XCTAssertEqual(plan?.cornerRadiusPt, 12)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1203: bevel per-field adoption
/// at the inventory destination filter well,
/// sixteenth field after s2138-s2147, c1201
/// and c1202. Pins the fractional above-floor
/// and below-floor corner arms, plus the
/// enabled state resolving a rimless sunken
/// light plan.
final class SkeuomorphBevelInventoryDestinationC1203Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 13.5),
            13.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 6.5),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 14)
        XCTAssertEqual(plan?.cornerRadiusPt, 14)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2148: bevel per-field adoption
/// at the chat-log history search well,
/// seventeenth field after s2138-s2147 and
/// c1201-c1203. Pins the fractional
/// above-floor and below-floor corner
/// arms, plus the enabled state resolving
/// a rimless sunken dark plan.
final class SkeuomorphBevelChatLogSearchS2148Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 15.5),
            15.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 4.5),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 18)
        XCTAssertEqual(plan?.cornerRadiusPt, 18)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1204: bevel per-field adoption
/// at the people search well, eighteenth field
/// after s2138-s2148 and c1201-c1203. Pins the
/// fractional above-floor and below-floor
/// corner arms, plus the enabled state
/// resolving a rimless sunken light plan.
final class SkeuomorphBevelPeopleSearchC1204Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 16.5),
            16.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 5.5),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 12)
        XCTAssertEqual(plan?.cornerRadiusPt, 12)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1205: bevel per-field adoption
/// at the contents filter well, nineteenth
/// field after s2138-s2148 and c1201-c1204.
/// Pins the fractional above-floor and
/// below-floor corner arms, plus the enabled
/// state resolving a rimless sunken dark plan.
final class SkeuomorphBevelContentsFilterC1205Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 17.5),
            17.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 6.5),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 14)
        XCTAssertEqual(plan?.cornerRadiusPt, 14)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1206: bevel per-field adoption
/// at the mute/blacklist search well, twentieth
/// field after s2138-s2148 and c1201-c1205.
/// Pins the fractional above-floor and
/// below-floor corner arms, plus the enabled
/// state resolving a rimless sunken light plan.
final class SkeuomorphBevelMuteBlacklistSearchC1206Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 18.5),
            18.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 5.5),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 16)
        XCTAssertEqual(plan?.cornerRadiusPt, 16)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2149: bevel per-field adoption at
/// the experiences search well, twenty-first
/// field after s2138-s2148 and c1201-c1206.
/// Pins the fractional above-floor and
/// below-floor corner arms, plus the enabled
/// state resolving a rimless sunken dark plan.
final class SkeuomorphBevelExperiencesSearchS2149Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 19.5),
            19.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 4.5),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 18)
        XCTAssertEqual(plan?.cornerRadiusPt, 18)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2150: bevel per-field adoption at
/// the outfits add-item search well,
/// twenty-second field after s2138-s2149 and
/// c1201-c1206. Pins the fractional
/// above-floor and below-floor corner arms,
/// plus the enabled state resolving a rimless
/// sunken light plan.
final class SkeuomorphBevelOutfitsAddItemSearchS2150Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 21.5),
            21.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 3.5),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 20)
        XCTAssertEqual(plan?.cornerRadiusPt, 20)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1207: bevel per-field
/// adoption at the outfit lookbook search
/// well, twenty-third field after
/// s2138-s2150 and c1201-c1206. Pins the
/// fractional above-floor and below-floor
/// corner arms, plus the enabled state
/// resolving a rimless sunken dark plan.
final class SkeuomorphBevelOutfitLookbookSearchC1207Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 23.5),
            23.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 2.5),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 22)
        XCTAssertEqual(plan?.cornerRadiusPt, 22)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2151: bevel per-field adoption
/// at the group info members search well,
/// twenty-fourth field after s2138-s2150
/// and c1201-c1207. Pins the fractional
/// above-floor and below-floor corner
/// arms, plus the enabled state resolving
/// a rimless sunken light plan.
final class SkeuomorphBevelGroupInfoMembersSearchS2151Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 25.5),
            25.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 1.5),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 24)
        XCTAssertEqual(plan?.cornerRadiusPt, 24)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2152: bevel per-field adoption
/// at the More hub search well
/// (more_hub_search_field) -- fractional
/// corner arms, plus the enabled state
/// resolving a rimless sunken dark plan.
final class SkeuomorphBevelMoreHubSearchS2152Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 27.5),
            27.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 0.5),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 26)
        XCTAssertEqual(plan?.cornerRadiusPt, 26)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2157: bevel per-field adoption
/// at the avatar render exceptions search
/// well (avatar_render_exceptions_search_field)
/// via the AccessibleLabeledTextField
/// opt-in -- fractional corner arms, plus
/// the enabled state resolving a rimless
/// sunken light plan.
final class SkeuomorphBevelAvatarRenderExceptionsSearchS2157Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 29.5),
            29.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 0.25),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 28)
        XCTAssertEqual(plan?.cornerRadiusPt, 28)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2158: bevel per-field adoption
/// at the abuse report abuser name well
/// (abuse_report_abuser_name_field) via
/// the AccessibleLabeledTextField opt-in
/// -- fractional corner arms, plus the
/// enabled state resolving a rimless
/// sunken dark plan.
final class SkeuomorphBevelAbuseReportAbuserNameS2158Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 31.5),
            31.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 0.75),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 30)
        XCTAssertEqual(plan?.cornerRadiusPt, 30)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1210: bevel per-field
/// adoption at the abuse report abuser
/// UUID well
/// (abuse_report_abuser_uuid_field) via
/// the AccessibleLabeledTextField opt-in
/// -- fractional corner arms, plus the
/// enabled state resolving a rimless
/// sunken light plan.
final class SkeuomorphBevelAbuseReportAbuserUuidC1210Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 33.5),
            33.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 1.25),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 32)
        XCTAssertEqual(plan?.cornerRadiusPt, 32)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2159: bevel per-field
/// adoption at the abuse report object
/// name well
/// (abuse_report_object_name_field) via
/// the AccessibleLabeledTextField opt-in
/// -- fractional corner arms, plus the
/// enabled state resolving a rimless
/// sunken dark plan.
final class SkeuomorphBevelAbuseReportObjectNameS2159Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 35.5),
            35.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 2.25),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 34)
        XCTAssertEqual(plan?.cornerRadiusPt, 34)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2160: bevel per-field
/// adoption at the abuse report object
/// UUID well
/// (abuse_report_object_uuid_field) via
/// the AccessibleLabeledTextField opt-in
/// -- fractional corner arms, plus the
/// enabled state resolving a rimless
/// sunken light plan.
final class SkeuomorphBevelAbuseReportObjectUuidS2160Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 37.5),
            37.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 3.25),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 36)
        XCTAssertEqual(plan?.cornerRadiusPt, 36)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1211: bevel per-field
/// adoption at the abuse report region
/// well (abuse_report_region_field) via
/// the AccessibleLabeledTextField opt-in
/// -- fractional corner arms, plus the
/// enabled state resolving a rimless
/// sunken dark plan.
final class SkeuomorphBevelAbuseReportRegionC1211Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 39.5),
            39.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 4.25),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 38)
        XCTAssertEqual(plan?.cornerRadiusPt, 38)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2161: bevel per-field
/// adoption at the abuse report summary
/// well (abuse_report_summary_field) via
/// the AccessibleLabeledTextField opt-in
/// -- fractional corner arms, plus the
/// enabled state resolving a rimless
/// sunken light plan.
final class SkeuomorphBevelAbuseReportSummaryS2161Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 41.5),
            41.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 5.25),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 40)
        XCTAssertEqual(plan?.cornerRadiusPt, 40)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1212: bevel per-field
/// adoption at the camera preset name
/// well via the AccessibleLabeledTextField
/// opt-in -- fractional corner arms, plus
/// the enabled state resolving a rimless
/// sunken dark plan.
final class SkeuomorphBevelCameraPresetNameC1212Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 42.5),
            42.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 6.25),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 41)
        XCTAssertEqual(plan?.cornerRadiusPt, 41)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2162: bevel per-field
/// adoption at the resident profile
/// notes well via the
/// AccessibleLabeledTextField opt-in
/// -- fractional corner arms, plus
/// the enabled state resolving a
/// rimless sunken light plan.
final class SkeuomorphBevelResidentProfileNotesS2162Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 43.5),
            43.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 7.25),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 42)
        XCTAssertEqual(plan?.cornerRadiusPt, 42)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1213: bevel per-field
/// adoption at the profile editor
/// about well via the
/// AccessibleLabeledTextField opt-in
/// -- fractional corner arms, plus
/// the enabled state resolving a
/// rimless sunken dark plan.
final class SkeuomorphBevelProfileEditorAboutC1213Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 44.5),
            44.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 7.75),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 43)
        XCTAssertEqual(plan?.cornerRadiusPt, 43)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2163: bevel per-field
/// adoption at the profile editor
/// first-life well via the
/// AccessibleLabeledTextField opt-in
/// -- fractional corner arms, plus
/// the enabled state resolving a
/// rimless sunken light plan.
final class SkeuomorphBevelProfileEditorFirstLifeS2163Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 45.5),
            45.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 6.75),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 44)
        XCTAssertEqual(plan?.cornerRadiusPt, 44)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2164: bevel per-field
/// adoption at the profile editor
/// web URL well via the
/// AccessibleLabeledTextField opt-in
/// -- fractional corner arms, plus
/// the enabled state resolving a
/// rimless sunken dark plan.
final class SkeuomorphBevelProfileEditorWebUrlS2164Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 47.5),
            47.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 7.75),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 46)
        XCTAssertEqual(plan?.cornerRadiusPt, 46)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1214: bevel
/// per-field adoption at the pick
/// editor name well via the
/// AccessibleLabeledTextField opt-in
/// -- fractional corner arms, plus
/// the enabled state resolving a
/// rimless sunken dark plan.
final class SkeuomorphBevelPickEditorNameC1214Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 48.5),
            48.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 7.75),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 47)
        XCTAssertEqual(plan?.cornerRadiusPt, 47)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2165: bevel per-field
/// adoption at the pick editor
/// description well via the
/// AccessibleLabeledTextField opt-in
/// -- fractional corner arms, plus
/// the enabled state resolving a
/// rimless sunken light plan.
final class SkeuomorphBevelPickEditorDescriptionS2165Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 49.5),
            49.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 6.75),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 48)
        XCTAssertEqual(plan?.cornerRadiusPt, 48)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1215: bevel
/// per-field adoption at the
/// classified editor name well via
/// the AccessibleLabeledTextField
/// opt-in -- fractional corner
/// arms, plus the enabled state
/// resolving a rimless sunken
/// dark plan.
final class SkeuomorphBevelClassifiedEditorNameC1215Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 50.5),
            50.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 5.75),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 49)
        XCTAssertEqual(plan?.cornerRadiusPt, 49)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2166: bevel per-field
/// adoption at the classified
/// editor description well via
/// the AccessibleLabeledTextField
/// opt-in -- fractional corner
/// arms, plus the enabled state
/// resolving a rimless sunken
/// light plan.
final class SkeuomorphBevelClassifiedEditorDescriptionS2166Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 51.5),
            51.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 4.75),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 50)
        XCTAssertEqual(plan?.cornerRadiusPt, 50)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2167: bevel per-field
/// adoption at the classified
/// editor price well via the
/// AccessibleLabeledTextField
/// opt-in -- fractional corner
/// arms, plus the enabled state
/// resolving a rimless sunken
/// dark plan.
final class SkeuomorphBevelClassifiedEditorPriceS2167Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 53.5),
            53.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 3.75),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 52)
        XCTAssertEqual(plan?.cornerRadiusPt, 52)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1216: bevel
/// per-field adoption at the
/// estate message well via the
/// AccessibleLabeledTextField
/// opt-in -- fractional corner
/// arms, plus the disabled state
/// (authority-gated field)
/// resolving a rimless sunken
/// light plan.
final class SkeuomorphBevelEstateMessageC1216Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 47.5),
            47.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 2.25),
            8)
    }

    func testDisabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: false)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 47)
        XCTAssertEqual(plan?.cornerRadiusPt, 47)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session s2168: bevel
/// per-field adoption at the
/// region estate kick resident
/// UUID well
/// (region_estate_kick_uuid_input),
/// forty-fourth per-field field
/// and nineteenth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// enabled forwarded from the
/// authority/capability gate
/// that disables the field.
/// Pins the fractional
/// above-floor (49.5 passthrough)
/// and below-floor (1.75 -> 8)
/// corner arms and the disabled
/// state resolving a rimless
/// sunken dark plan at corner 48.
final class SkeuomorphBevelKickResidentUuidS2168Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 49.5),
            49.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 1.75),
            8)
    }

    func testDisabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: false)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 48)
        XCTAssertEqual(plan?.cornerRadiusPt, 48)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1217: bevel
/// per-field adoption at the
/// region estate access-add
/// UUID well
/// (region_estate_access_add_input),
/// forty-fifth per-field field
/// and twentieth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// enabled forwarded from the
/// authority/capability gate
/// that conditionally renders
/// the field. Pins the
/// fractional above-floor
/// (51.5 passthrough) and
/// below-floor (0.75 -> 8)
/// corner arms and the
/// gate-off state resolving a
/// rimless sunken dark plan
/// at corner 50.
final class SkeuomorphBevelAccessAddUuidC1217Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 51.5),
            51.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 0.75),
            8)
    }

    func testGateOffStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: false)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 50)
        XCTAssertEqual(plan?.cornerRadiusPt, 50)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session s2169: bevel
/// per-field adoption at the
/// region estate top-objects
/// filter well
/// (region_estate_top_objects_filter_input),
/// forty-sixth per-field field
/// and twenty-first
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// enabled forwarded with no
/// disabled gate on the field.
/// Pins the fractional
/// above-floor (55.5
/// passthrough) and below-floor
/// (3.25 -> 8) corner arms and
/// the enabled state resolving
/// a rimless sunken light plan
/// at corner 54.
final class SkeuomorphBevelTopObjectsFilterS2169Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 55.5),
            55.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 3.25),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 54)
        XCTAssertEqual(plan?.cornerRadiusPt, 54)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session s2170: bevel
/// per-field adoption at the
/// asset upload name well
/// (upload_name_input),
/// forty-seventh per-field field
/// and twenty-second
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// enabled forwarded from the
/// selection/uploading disabled
/// gate. Pins the fractional
/// above-floor (57.5
/// passthrough) and below-floor
/// (2.75 -> 8) corner arms and
/// the disabled state resolving
/// a rimless sunken dark plan
/// at corner 56.
final class SkeuomorphBevelUploadNameS2170Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 57.5),
            57.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 2.75),
            8)
    }

    func testDisabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: false)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 56)
        XCTAssertEqual(plan?.cornerRadiusPt, 56)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror c1218: bevel
/// per-field adoption at the
/// asset upload description
/// well (upload_desc_input),
/// forty-eighth per-field field
/// and twenty-third
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// enabled forwarded from the
/// uploading disabled gate.
/// Pins the fractional
/// above-floor (58.5
/// passthrough) and below-floor
/// (1.75 -> 8) corner arms and
/// the disabled state resolving
/// a rimless sunken light plan
/// at corner 57.
final class SkeuomorphBevelUploadDescC1218Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 58.5),
            58.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 1.75),
            8)
    }

    func testDisabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: false)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 57)
        XCTAssertEqual(plan?.cornerRadiusPt, 57)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session s2171: bevel
/// per-field adoption at the
/// build legacy texture Repeat U
/// well (build_legacy_repeat_u),
/// forty-ninth per-field field
/// and twenty-fourth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// enabled true (no disabled
/// gate on the field). Pins the
/// fractional above-floor (59.5
/// passthrough) and below-floor
/// (1.25 -> 8) corner arms and
/// the enabled state resolving
/// a rimless sunken light plan
/// at corner 58.
final class SkeuomorphBevelBuildRepeatUS2171Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 59.5),
            59.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 1.25),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 58)
        XCTAssertEqual(plan?.cornerRadiusPt, 58)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session s2172: bevel
/// per-field adoption at the
/// build legacy texture Repeat V
/// well (build_legacy_repeat_v),
/// fiftieth per-field field
/// and twenty-fifth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// enabled true (no disabled
/// gate on the field). Pins the
/// fractional above-floor (61.5
/// passthrough) and below-floor
/// (1.75 -> 8) corner arms and
/// the enabled state resolving
/// a rimless sunken dark plan
/// at corner 60.
final class SkeuomorphBevelBuildRepeatVS2172Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 61.5),
            61.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 1.75),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 60)
        XCTAssertEqual(plan?.cornerRadiusPt, 60)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror c1219: bevel
/// per-field adoption at the
/// calendar composer event
/// title well
/// (calendar_composer_title_field),
/// fifty-first per-field field
/// and twenty-sixth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// enabled true (no disabled
/// gate on the field). Pins the
/// fractional above-floor (63.5
/// passthrough) and below-floor
/// (2.75 -> 8) corner arms and
/// the enabled state resolving
/// a rimless sunken light plan
/// at corner 62.
final class SkeuomorphBevelCalendarTitleC1219Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 63.5),
            63.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 2.75),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 62)
        XCTAssertEqual(plan?.cornerRadiusPt, 62)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session s2173: bevel
/// per-field adoption at the
/// calendar composer location
/// well
/// (calendar_composer_location_field),
/// fifty-second per-field field
/// and twenty-seventh
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// enabled true (no disabled
/// gate on the field). Pins the
/// fractional above-floor (65.5
/// passthrough) and below-floor
/// (3.25 -> 8) corner arms and
/// the enabled state resolving
/// a rimless sunken dark plan
/// at corner 64.
final class SkeuomorphBevelCalendarLocationS2173Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 65.5),
            65.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 3.25),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 64)
        XCTAssertEqual(plan?.cornerRadiusPt, 64)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror c1220: bevel
/// per-field adoption at the
/// calendar composer notes
/// well
/// (calendar_composer_notes_field),
/// fifty-third per-field field
/// and twenty-eighth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// enabled true (no disabled
/// gate on the field). Pins the
/// fractional above-floor (49.75
/// passthrough) and below-floor
/// (1.25 -> 8) corner arms and
/// the enabled state resolving
/// a rimless sunken light plan
/// at corner 51.
final class SkeuomorphBevelCalendarNotesC1220Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 49.75),
            49.75)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 1.25),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 51)
        XCTAssertEqual(plan?.cornerRadiusPt, 51)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session s2174: bevel
/// per-field adoption at the
/// BuildStudio PBR texture slot
/// manual UUID well, fifty-fourth
/// per-field field and
/// twenty-ninth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled forwarded from
/// the pbrControlsEnabled gate.
/// Pins the fractional
/// above-floor (67.5 passthrough)
/// and below-floor (2.75 -> 8)
/// corner arms and the disabled
/// state resolving a rimless
/// sunken dark plan at corner 66.
final class SkeuomorphBevelPbrTextureUuidS2174Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 67.5),
            67.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 2.75),
            8)
    }

    func testDisabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: false)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 66)
        XCTAssertEqual(plan?.cornerRadiusPt, 66)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror c1221: bevel
/// per-field adoption at the
/// BuildStudio shared
/// asset-selector manual UUID
/// well, fifty-fifth per-field
/// field and thirtieth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true (no
/// disabled gate). Pins the
/// fractional above-floor
/// (71.25 passthrough) and
/// below-floor (3.25 -> 8)
/// corner arms and the enabled
/// state resolving a rimless
/// sunken light plan at
/// corner 69.
final class SkeuomorphBevelManualUuidC1221Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 71.25),
            71.25)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 3.25),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 69)
        XCTAssertEqual(plan?.cornerRadiusPt, 69)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session s2175: bevel
/// per-field adoption at the
/// BuildStudio general object
/// name well, fifty-sixth
/// per-field field and
/// thirty-first
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled forwarded from
/// the canEdit gate. Pins the
/// fractional above-floor
/// (73.5 passthrough) and
/// below-floor (4.75 -> 8)
/// corner arms and the
/// disabled state resolving a
/// rimless sunken dark plan at
/// corner 72.
final class SkeuomorphBevelGeneralNameS2175Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 73.5),
            73.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 4.75),
            8)
    }

    func testDisabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: false)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 72)
        XCTAssertEqual(plan?.cornerRadiusPt, 72)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session s2176: bevel
/// per-field adoption at the
/// BuildStudio general object
/// description well,
/// fifty-seventh per-field
/// field and thirty-second
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled forwarded from
/// the canEdit gate. Pins the
/// fractional above-floor
/// (75.5 passthrough) and
/// below-floor (3.75 -> 8)
/// corner arms and the
/// disabled state resolving a
/// rimless sunken light plan
/// at corner 74.
final class SkeuomorphBevelGeneralDescriptionS2176Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 75.5),
            75.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 3.75),
            8)
    }

    func testDisabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: false)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 74)
        XCTAssertEqual(plan?.cornerRadiusPt, 74)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1222: bevel
/// per-field adoption at the
/// BuildStudio general sale
/// price well, fifty-eighth
/// per-field field and
/// thirty-third
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled forwarded from
/// the canEdit gate. Pins the
/// fractional above-floor
/// (82.25 passthrough) and
/// below-floor (4.5 -> 8)
/// corner arms and the
/// disabled state resolving a
/// rimless sunken light plan
/// at corner 81.
final class SkeuomorphBevelGeneralSalePriceC1222Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 82.25),
            82.25)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 4.5),
            8)
    }

    func testDisabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: false)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 81)
        XCTAssertEqual(plan?.cornerRadiusPt, 81)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session s2177: bevel
/// per-field adoption at the
/// BuildStudio vector triple X
/// well, fifty-ninth per-field
/// field and thirty-fourth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true (no
/// disabled gate on the row).
/// Pins the fractional
/// above-floor (88.75
/// passthrough) and below-floor
/// (5.25 -> 8) corner arms and
/// the disabled state resolving
/// a rimless sunken dark plan
/// at corner 87.
final class SkeuomorphBevelVectorTripleXS2177Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 88.75),
            88.75)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 5.25),
            8)
    }

    func testDisabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: false)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 87)
        XCTAssertEqual(plan?.cornerRadiusPt, 87)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror c1223: bevel
/// per-field adoption at the
/// BuildStudio vector triple Y
/// well, sixtieth per-field
/// field and thirty-fifth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true (no
/// disabled gate on the row).
/// Pins the fractional
/// above-floor (91.5
/// passthrough) and below-floor
/// (6.75 -> 8) corner arms and
/// the enabled state resolving
/// a rimless sunken dark plan
/// at corner 90.
final class SkeuomorphBevelVectorTripleYC1223Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 91.5),
            91.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 6.75),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 90)
        XCTAssertEqual(plan?.cornerRadiusPt, 90)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session s2178: bevel
/// per-field adoption at the
/// BuildStudio vector triple Z
/// well, sixty-first per-field
/// field and thirty-sixth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true (no
/// disabled gate on the row),
/// completing the labeled
/// fields in
/// BuildStudioSheetView. Pins
/// the fractional above-floor
/// (92.75 passthrough) and
/// below-floor (4.25 -> 8)
/// corner arms and the enabled
/// state resolving a rimless
/// sunken light plan at
/// corner 91.
final class SkeuomorphBevelVectorTripleZS2178Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 92.75),
            92.75)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 4.25),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 91)
        XCTAssertEqual(plan?.cornerRadiusPt, 91)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session s2179: bevel
/// per-field adoption at the
/// auto-replace new-list name
/// well, sixty-second
/// per-field field and
/// thirty-seventh
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true (no
/// disabled gate on the
/// field). Pins the fractional
/// above-floor (94.75
/// passthrough) and
/// below-floor (5.75 -> 8)
/// corner arms and the enabled
/// state resolving a rimless
/// sunken dark plan at
/// corner 93.
final class SkeuomorphBevelAutoReplaceListNameS2179Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 94.75),
            94.75)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 5.75),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 93)
        XCTAssertEqual(plan?.cornerRadiusPt, 93)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session s2180: bevel
/// per-field adoption at the
/// auto-replace entry keyword
/// well, sixty-third
/// per-field field and
/// thirty-eighth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true (no
/// disabled gate on the
/// field). Pins the fractional
/// above-floor (96.75
/// passthrough) and
/// below-floor (6.75 -> 8)
/// corner arms and the enabled
/// state resolving a rimless
/// sunken light plan at
/// corner 95.
final class SkeuomorphBevelAutoReplaceKeywordS2180Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 96.75),
            96.75)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 6.75),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 95)
        XCTAssertEqual(plan?.cornerRadiusPt, 95)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session s2181: bevel
/// per-field adoption at the
/// auto-replace entry
/// replacement well,
/// sixty-fourth per-field
/// field and thirty-ninth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true (no
/// disabled gate on the
/// field). Pins the fractional
/// above-floor (98.75
/// passthrough) and
/// below-floor (7.75 -> 8)
/// corner arms and the enabled
/// state resolving a rimless
/// sunken dark plan at
/// corner 97.
final class SkeuomorphBevelAutoReplaceReplacementS2181Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 98.75),
            98.75)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 7.75),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 97)
        XCTAssertEqual(plan?.cornerRadiusPt, 97)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1224 iOS leg:
/// bevel per-field adoption at
/// the AO new-set-name well,
/// sixty-fifth per-field field
/// and fortieth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true (no
/// disabled gate on the
/// field). Pins the fractional
/// above-floor (99.75
/// passthrough) and
/// below-floor (6.75 -> 8)
/// corner arms and the enabled
/// state resolving a rimless
/// sunken dark plan at
/// corner 98.
final class SkeuomorphBevelAoNewSetNameC1224Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 99.75),
            99.75)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 6.75),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 98)
        XCTAssertEqual(plan?.cornerRadiusPt, 98)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2182: bevel per-field
/// adoption at the AO
/// animation-name well,
/// sixty-sixth per-field field
/// and forty-first
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true (no
/// disabled gate on the
/// field). Pins the fractional
/// above-floor (100.75
/// passthrough) and
/// below-floor (5.75 -> 8)
/// corner arms and the enabled
/// state resolving a rimless
/// sunken light plan at
/// corner 99.
final class SkeuomorphBevelAoAnimationNameS2182Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 100.75),
            100.75)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 5.75),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 99)
        XCTAssertEqual(plan?.cornerRadiusPt, 99)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1225: bevel
/// per-field adoption at the AO
/// asset-UUID well,
/// sixty-seventh per-field field
/// and forty-second
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true (no
/// disabled gate on the
/// field). Pins the fractional
/// above-floor (103.75
/// passthrough) and
/// below-floor (2.75 -> 8)
/// corner arms and the enabled
/// state resolving a rimless
/// sunken light plan at
/// corner 96.
final class SkeuomorphBevelAoAssetUuidC1225Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 103.75),
            103.75)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 2.75),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 96)
        XCTAssertEqual(plan?.cornerRadiusPt, 96)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2183: bevel per-field
/// adoption at the contact
/// set-name well,
/// sixty-eighth per-field field
/// and forty-third
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true (no
/// disabled gate on the
/// field). Pins the fractional
/// above-floor (105.75
/// passthrough) and
/// below-floor (3.75 -> 8)
/// corner arms and the enabled
/// state resolving a rimless
/// sunken dark plan at
/// corner 104.
final class SkeuomorphBevelContactSetNameS2183Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 105.75),
            105.75)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 3.75),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 104)
        XCTAssertEqual(plan?.cornerRadiusPt, 104)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror c1226: bevel per-field
/// adoption at the resident
/// local-alias well,
/// sixty-ninth per-field field
/// and forty-fourth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true (no
/// disabled gate on the
/// field). Pins the fractional
/// above-floor (107.75
/// passthrough) and
/// below-floor (4.75 -> 8)
/// corner arms and the enabled
/// state resolving a rimless
/// sunken light plan at
/// corner 106.
final class SkeuomorphBevelContactAliasC1226Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 107.75),
            107.75)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 4.75),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 106)
        XCTAssertEqual(plan?.cornerRadiusPt, 106)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2184: bevel per-field
/// adoption at the contact
/// editor resident-name well,
/// seventieth per-field field
/// and forty-fifth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true (no
/// disabled gate on the
/// field). Pins the fractional
/// above-floor (109.75
/// passthrough) and
/// below-floor (6.25 -> 8)
/// corner arms and the enabled
/// state resolving a rimless
/// sunken dark plan at
/// corner 108.
final class SkeuomorphBevelContactEditorNameS2184Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 109.75),
            109.75)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 6.25),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 108)
        XCTAssertEqual(plan?.cornerRadiusPt, 108)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2185: bevel per-field
/// adoption at the contact
/// editor resident-UUID well,
/// seventy-first per-field
/// field and forty-sixth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true (no
/// disabled gate on the
/// field). Pins the fractional
/// above-floor (111.25
/// passthrough) and
/// below-floor (5.25 -> 8)
/// corner arms and the enabled
/// state resolving a rimless
/// sunken light plan at
/// corner 110.
final class SkeuomorphBevelContactEditorUuidS2185Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 111.25),
            111.25)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 5.25),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 110)
        XCTAssertEqual(plan?.cornerRadiusPt, 110)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1227: bevel
/// per-field adoption at the
/// contact editor SLURL well,
/// seventy-second per-field
/// field and forty-seventh
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true (no
/// disabled gate on the
/// field). Pins the fractional
/// above-floor (113.75
/// passthrough) and
/// below-floor (3.25 -> 8)
/// corner arms and the enabled
/// state resolving a rimless
/// sunken dark plan at
/// corner 112.
final class SkeuomorphBevelContactEditorSlurlC1227Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 113.75),
            113.75)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 3.25),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 112)
        XCTAssertEqual(plan?.cornerRadiusPt, 112)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2186: bevel
/// per-field adoption at the
/// contact editor notes well,
/// seventy-third per-field
/// field and forty-eighth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true (no
/// disabled gate on the
/// field). Pins the fractional
/// above-floor (115.25
/// passthrough) and
/// below-floor (4.75 -> 8)
/// corner arms and the enabled
/// state resolving a rimless
/// sunken light plan at
/// corner 114.
final class SkeuomorphBevelContactEditorNotesS2186Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 115.25),
            115.25)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 4.75),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 114)
        XCTAssertEqual(plan?.cornerRadiusPt, 114)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1228: bevel
/// per-field adoption at the
/// custom theme name well,
/// seventy-fourth per-field
/// field and forty-ninth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true (no
/// disabled gate on the
/// field). Pins the fractional
/// above-floor (117.75
/// passthrough) and
/// below-floor (3.75 -> 8)
/// corner arms and the enabled
/// state resolving a rimless
/// sunken dark plan at
/// corner 116.
final class SkeuomorphBevelCustomThemeNameC1228Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 117.75),
            117.75)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 3.75),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 116)
        XCTAssertEqual(plan?.cornerRadiusPt, 116)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2187: bevel
/// per-field adoption at the
/// diagnostics endpoint
/// override well, seventy-fifth
/// per-field field and fiftieth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true (no
/// disabled gate on the
/// field). Pins the fractional
/// above-floor (119.75
/// passthrough) and
/// below-floor (5.25 -> 8)
/// corner arms and the enabled
/// state resolving a rimless
/// sunken light plan at
/// corner 118.
final class SkeuomorphBevelDiagnosticsEndpointS2187Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 119.75),
            119.75)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 5.25),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 118)
        XCTAssertEqual(plan?.cornerRadiusPt, 118)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2188: bevel
/// per-field adoption at the
/// manual report title well,
/// seventy-sixth per-field
/// field and fifty-first
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true (no
/// disabled gate on the
/// field). Pins the fractional
/// above-floor (121.75
/// passthrough) and
/// below-floor (6.25 -> 8)
/// corner arms and the enabled
/// state resolving a rimless
/// sunken dark plan at
/// corner 120.
final class SkeuomorphBevelManualReportTitleS2188Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 121.75),
            121.75)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 6.25),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 120)
        XCTAssertEqual(plan?.cornerRadiusPt, 120)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1229: bevel
/// per-field adoption at the
/// Director new-track name
/// well, seventy-seventh
/// per-field field and
/// fifty-second
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true (no
/// disabled gate on the
/// field). Pins the fractional
/// above-floor (123.75
/// passthrough) and
/// below-floor (7.25 -> 8)
/// corner arms and the enabled
/// state resolving a rimless
/// sunken light plan at
/// corner 122.
final class SkeuomorphBevelDirectorNewTrackNameC1229Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 123.75),
            123.75)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 7.25),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 122)
        XCTAssertEqual(plan?.cornerRadiusPt, 122)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2189: bevel
/// per-field adoption at the
/// Director key-color well,
/// seventy-eighth per-field
/// field and fifty-third
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true (no
/// disabled gate on the
/// field). Pins the fractional
/// above-floor (125.75
/// passthrough) and
/// below-floor (6.75 -> 8)
/// corner arms and the enabled
/// state resolving a rimless
/// sunken dark plan at
/// corner 124.
final class SkeuomorphBevelDirectorKeyColorS2189Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 125.75),
            125.75)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 6.75),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 124)
        XCTAssertEqual(plan?.cornerRadiusPt, 124)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1230: bevel
/// per-field adoption at the
/// gesture-editor description
/// well, seventy-ninth
/// per-field field and
/// fifty-fourth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled forwarded from
/// item.canOwnerModify. Pins
/// the fractional above-floor
/// (129.75 passthrough) and
/// below-floor (5.75 -> 8)
/// corner arms and the
/// disabled state resolving a
/// rimless sunken light plan
/// at corner 128.
final class SkeuomorphBevelGestureDescriptionC1230Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 129.75),
            129.75)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 5.75),
            8)
    }

    func testDisabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: false)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 128)
        XCTAssertEqual(plan?.cornerRadiusPt, 128)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2190: bevel
/// per-field adoption at the
/// gesture-editor trigger
/// well, eightieth per-field
/// field and fifty-fifth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled forwarded
/// from item.canOwnerModify.
/// Pins the fractional
/// above-floor and
/// below-floor corner arms
/// and the enabled state
/// resolving a rimless sunken
/// dark plan at corner 130.
final class SkeuomorphBevelGestureTriggerS2190Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 131.75),
            131.75)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 4.75),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 130)
        XCTAssertEqual(plan?.cornerRadiusPt, 130)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2191: bevel
/// per-field adoption at the
/// gesture-editor replace-with
/// well, eighty-first
/// per-field field and
/// fifty-sixth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled forwarded
/// from item.canOwnerModify.
/// Pins the fractional
/// above-floor and
/// below-floor corner arms
/// and the disabled state
/// resolving a rimless sunken
/// light plan at corner 132.
final class SkeuomorphBevelGestureReplaceWithS2191Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 133.75),
            133.75)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 3.75),
            8)
    }

    func testDisabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: false)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 132)
        XCTAssertEqual(plan?.cornerRadiusPt, 132)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1231: bevel
/// per-field adoption at the
/// gesture-editor animation
/// step asset-name well,
/// eighty-second per-field
/// field and fifty-seventh
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled forwarded
/// from item.canOwnerModify.
/// Pins the fractional
/// above-floor and
/// below-floor corner arms
/// and the enabled state
/// resolving a rimless sunken
/// dark plan at corner 134.
final class SkeuomorphBevelGestureAnimationStepNameC1231Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 135.75),
            135.75)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 2.75),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 134)
        XCTAssertEqual(plan?.cornerRadiusPt, 134)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2192: bevel
/// per-field adoption at the
/// gesture-editor animation
/// step asset-id well,
/// eighty-third per-field
/// field and fifty-eighth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled forwarded
/// from item.canOwnerModify.
/// Pins the fractional
/// above-floor and
/// below-floor corner arms
/// and the disabled state
/// resolving a rimless sunken
/// light plan at corner 136.
final class SkeuomorphBevelGestureAnimationStepAssetIdS2192Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 137.75),
            137.75)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 1.75),
            8)
    }

    func testDisabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: false)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 136)
        XCTAssertEqual(plan?.cornerRadiusPt, 136)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1232: bevel
/// per-field adoption at the
/// gesture-editor sound step
/// asset-name well,
/// eighty-fourth per-field
/// field and fifty-ninth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled forwarded
/// from item.canOwnerModify.
/// Pins the fractional
/// above-floor and
/// below-floor corner arms
/// and the enabled state
/// resolving a rimless sunken
/// dark plan at corner 138.
final class SkeuomorphBevelGestureSoundStepAssetNameC1232Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 139.75),
            139.75)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 0.75),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 138)
        XCTAssertEqual(plan?.cornerRadiusPt, 138)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2193: bevel
/// per-field adoption at the
/// gesture-editor sound step
/// asset-id well,
/// eighty-fifth per-field
/// field and sixtieth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled forwarded
/// from item.canOwnerModify.
/// Pins the fractional
/// above-floor and
/// below-floor corner arms
/// and the disabled state
/// resolving a rimless sunken
/// light plan at corner 140.
final class SkeuomorphBevelGestureSoundStepAssetIdS2193Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 141.75),
            141.75)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 2.25),
            8)
    }

    func testDisabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: false)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 140)
        XCTAssertEqual(plan?.cornerRadiusPt, 140)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2194: bevel
/// per-field adoption at the
/// gesture-editor chat step
/// message well,
/// eighty-sixth per-field
/// field and sixty-first
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled forwarded
/// from item.canOwnerModify.
/// Pins the fractional
/// above-floor and
/// below-floor corner arms
/// and the enabled state
/// resolving a rimless sunken
/// dark plan at corner 142.
final class SkeuomorphBevelGestureChatStepMessageS2194Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 143.75),
            143.75)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 1.25),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 142)
        XCTAssertEqual(plan?.cornerRadiusPt, 142)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1233: bevel
/// per-field adoption at the
/// gesture-editor wait step
/// seconds well,
/// eighty-seventh per-field
/// field and sixty-second
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled forwarded
/// from item.canOwnerModify.
/// Pins the fractional
/// above-floor and
/// below-floor corner arms
/// and the disabled state
/// resolving a rimless sunken
/// light plan at corner 144.
final class SkeuomorphBevelGestureWaitStepSecondsC1233Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 145.75),
            145.75)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 2.75),
            8)
    }

    func testDisabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: false)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 144)
        XCTAssertEqual(plan?.cornerRadiusPt, 144)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2195: bevel
/// per-field adoption at the
/// grid-search filter
/// max-price well,
/// eighty-eighth per-field
/// field and sixty-third /
/// sixty-fourth
/// AccessibleLabeledTextField
/// bevel opt-in call sites
/// (same logical field in
/// both platform branches),
/// bevelEnabled true (no
/// disabled gate). Pins the
/// fractional above-floor and
/// below-floor corner arms
/// and the enabled state
/// resolving a rimless sunken
/// dark plan at corner 146.
final class SkeuomorphBevelGridSearchFilterMaxPriceS2195Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 147.75),
            147.75)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 3.25),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 146)
        XCTAssertEqual(plan?.cornerRadiusPt, 146)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1234: bevel
/// per-field adoption at the
/// grid-search filter
/// min-area well,
/// eighty-ninth per-field
/// field and sixty-fifth /
/// sixty-sixth
/// AccessibleLabeledTextField
/// bevel opt-in call sites
/// (same logical field in
/// both platform branches),
/// bevelEnabled true (no
/// disabled gate). Pins the
/// fractional above-floor and
/// below-floor corner arms
/// and the enabled state
/// resolving a rimless sunken
/// dark plan at corner 148.
final class SkeuomorphBevelGridSearchFilterMinAreaC1234Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 149.25),
            149.25)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 1.75),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 148)
        XCTAssertEqual(plan?.cornerRadiusPt, 148)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2196: bevel
/// per-field adoption at the
/// group-notice composer
/// subject well, ninetieth
/// per-field field and
/// sixty-seventh
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true (no
/// disabled gate). Pins the
/// fractional above-floor and
/// below-floor corner arms
/// and the enabled state
/// resolving a rimless sunken
/// light plan at corner 150.
final class SkeuomorphBevelGroupNoticeSubjectS2196Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 150.75),
            150.75)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 0.25),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 150)
        XCTAssertEqual(plan?.cornerRadiusPt, 150)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2197: bevel
/// per-field adoption at the
/// group-notice composer
/// message well, ninety-first
/// per-field field and
/// sixty-eighth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true (no
/// disabled gate). Pins the
/// fractional above-floor and
/// below-floor corner arms
/// and the enabled state
/// resolving a rimless sunken
/// dark plan at corner 152.
final class SkeuomorphBevelGroupNoticeMessageS2197Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 152.75),
            152.75)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 0.75),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 152)
        XCTAssertEqual(plan?.cornerRadiusPt, 152)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1235: bevel
/// per-field adoption at the
/// group charter well,
/// ninety-second per-field
/// field and sixty-ninth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true (no
/// disabled gate). Pins the
/// fractional above-floor and
/// below-floor corner arms
/// and the enabled state
/// resolving a rimless sunken
/// light plan at corner 154.
final class SkeuomorphBevelGroupCharterC1235Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 154.75),
            154.75)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 1.25),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 154)
        XCTAssertEqual(plan?.cornerRadiusPt, 154)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2198: bevel
/// per-field adoption at the
/// group membership fee well,
/// ninety-third per-field
/// field and seventieth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true (no
/// disabled gate). Pins the
/// fractional above-floor and
/// below-floor corner arms
/// and the enabled state
/// resolving a rimless sunken
/// dark plan at corner 156.
final class SkeuomorphBevelGroupFeeS2198Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 156.75),
            156.75)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 0.5),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 156)
        XCTAssertEqual(plan?.cornerRadiusPt, 156)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1236: bevel
/// per-field adoption at the
/// group land contribution
/// well, ninety-fourth
/// per-field field and
/// seventy-first
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true (no
/// disabled gate). Pins the
/// fractional above-floor and
/// below-floor corner arms
/// and the enabled state
/// resolving a rimless sunken
/// light plan at corner 158.
final class SkeuomorphBevelGroupContributionC1236Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 158.75),
            158.75)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 2.5),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 158)
        XCTAssertEqual(plan?.cornerRadiusPt, 158)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2199: bevel
/// per-field adoption at the
/// group batch-invite UUID
/// well, ninety-fifth
/// per-field field and
/// seventy-second
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true (no
/// disabled gate). Pins the
/// fractional above-floor and
/// below-floor corner arms
/// and the enabled state
/// resolving a rimless sunken
/// dark plan at corner 160.
final class SkeuomorphBevelGroupBatchInviteUuidS2199Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 160.75),
            160.75)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 3.5),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 160)
        XCTAssertEqual(plan?.cornerRadiusPt, 160)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2200: bevel
/// per-field adoption at the
/// group role name well,
/// ninety-sixth per-field
/// field and seventy-third
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled forwarded
/// from canEditProperties &&
/// isConnected. Pins the
/// fractional above-floor and
/// below-floor corner arms
/// and the disabled state
/// resolving a rimless sunken
/// light plan at corner 162.
final class SkeuomorphBevelGroupRoleNameS2200Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 162.75),
            162.75)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 4.5),
            8)
    }

    func testDisabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: false)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 162)
        XCTAssertEqual(plan?.cornerRadiusPt, 162)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1237: bevel
/// per-field adoption at the
/// group role title well,
/// ninety-seventh per-field
/// field and seventy-fourth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled forwarded
/// from canEditProperties &&
/// isConnected. Pins the
/// fractional above-floor and
/// below-floor corner arms
/// and the disabled state
/// resolving a rimless sunken
/// dark plan at corner 164.
final class SkeuomorphBevelGroupRoleTitleC1237Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 164.75),
            164.75)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 6.5),
            8)
    }

    func testDisabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: false)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 164)
        XCTAssertEqual(plan?.cornerRadiusPt, 164)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2201: bevel
/// per-field adoption at the
/// group role description
/// well, ninety-eighth
/// per-field field and
/// seventy-fifth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled forwarded
/// from canEditProperties &&
/// isConnected. Pins the
/// fractional above-floor and
/// below-floor corner arms
/// and the disabled state
/// resolving a rimless sunken
/// light plan at corner 166.
final class SkeuomorphBevelGroupRoleDescriptionS2201Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 166.75),
            166.75)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 5.5),
            8)
    }

    func testDisabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: false)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 166)
        XCTAssertEqual(plan?.cornerRadiusPt, 166)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2202: bevel
/// per-field adoption at the
/// group ban UUID well,
/// ninety-ninth per-field
/// field and seventy-sixth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true with no
/// disabled gate on the
/// field. Pins the fractional
/// above-floor and
/// below-floor corner arms
/// and the enabled state
/// resolving a rimless sunken
/// dark plan at corner 168.
final class SkeuomorphBevelGroupBanUuidS2202Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 168.75),
            168.75)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 7.5),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 168)
        XCTAssertEqual(plan?.cornerRadiusPt, 168)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2203: bevel
/// per-field adoption at the
/// HUD macro name well,
/// hundredth per-field field
/// and seventy-seventh
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true with no
/// disabled gate on the
/// field. Pins the fractional
/// above-floor and
/// below-floor corner arms
/// and the enabled state
/// resolving a rimless sunken
/// light plan at corner 170.
final class SkeuomorphBevelHudMacroNameS2203Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 170.75),
            170.75)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 7.75),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 170)
        XCTAssertEqual(plan?.cornerRadiusPt, 170)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1238: bevel
/// per-field adoption at the
/// link-manager picker search
/// well, one hundred first
/// per-field field and
/// seventy-eighth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true with no
/// disabled gate on the
/// field. Pins the fractional
/// above-floor and
/// below-floor corner arms
/// and the enabled state
/// resolving a rimless sunken
/// dark plan at corner 172.
final class SkeuomorphBevelLinkManagerPickerSearchC1238Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 172.75),
            172.75)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 3.25),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 172)
        XCTAssertEqual(plan?.cornerRadiusPt, 172)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2204: bevel
/// per-field adoption at the
/// notecard title well, one
/// hundred second per-field
/// field and seventy-ninth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled forwarded
/// from !saving matching the
/// disabled gate. Pins the
/// fractional above-floor and
/// below-floor corner arms
/// and the disabled state
/// resolving a rimless sunken
/// light plan at corner 174.
final class SkeuomorphBevelNotecardTitleS2204Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 174.75),
            174.75)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 6.25),
            8)
    }

    func testDisabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: false)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 174)
        XCTAssertEqual(plan?.cornerRadiusPt, 174)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1239: bevel
/// per-field adoption at the
/// LSL editor find well, one
/// hundred third per-field
/// field and eightieth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true with no
/// disabled gate. Pins the
/// fractional above-floor and
/// below-floor corner arms
/// and the enabled state
/// resolving a rimless sunken
/// dark plan at corner 176.
final class SkeuomorphBevelLslFindC1239Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 176.75),
            176.75)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 7.25),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 176)
        XCTAssertEqual(plan?.cornerRadiusPt, 176)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2205: bevel
/// per-field adoption at the
/// LSL editor replace well,
/// one hundred fourth
/// per-field field and
/// eighty-first
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled forwarded
/// from canEditText. Pins the
/// fractional above-floor and
/// below-floor corner arms
/// and the disabled state
/// resolving a rimless sunken
/// light plan at corner 178.
final class SkeuomorphBevelLslReplaceS2205Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 178.75),
            178.75)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 5.25),
            8)
    }

    func testDisabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: false)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 178)
        XCTAssertEqual(plan?.cornerRadiusPt, 178)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2206: bevel
/// per-field adoption at the
/// LSL editor go-to-line well,
/// one hundred fifth
/// per-field field and
/// eighty-second
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true with no
/// disabled gate. Pins the
/// fractional above-floor and
/// below-floor corner arms
/// and the enabled state
/// resolving a rimless sunken
/// dark plan at corner 180.
final class SkeuomorphBevelLslGoToLineS2206Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 180.75),
            180.75)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 4.25),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 180)
        XCTAssertEqual(plan?.cornerRadiusPt, 180)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1240: bevel
/// per-field adoption at the
/// Linden payment custom-amount
/// well, one hundred sixth
/// per-field field and
/// eighty-third
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true with no
/// disabled gate. Pins the
/// fractional above-floor and
/// below-floor corner arms
/// and the enabled state
/// resolving a rimless sunken
/// light plan at corner 182.
final class SkeuomorphBevelPaymentCustomAmountC1240Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 182.75),
            182.75)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 3.25),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 182)
        XCTAssertEqual(plan?.cornerRadiusPt, 182)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// s2207: bevel per-field
/// adoption at the Linden
/// payment note well, one
/// hundred seventh per-field
/// field and eighty-fourth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true with no
/// disabled gate. Pins the
/// fractional above-floor and
/// below-floor corner arms
/// and the enabled state
/// resolving a rimless sunken
/// dark plan at corner 184.
final class SkeuomorphBevelPaymentNoteS2207Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 184.75),
            184.75)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 1.5),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 184)
        XCTAssertEqual(plan?.cornerRadiusPt, 184)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1241: bevel
/// per-field adoption at the
/// Linden payment history
/// search well, one hundred
/// eighth per-field field and
/// eighty-fifth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true with no
/// disabled gate. Pins the
/// fractional above-floor and
/// below-floor corner arms
/// and the enabled state
/// resolving a rimless sunken
/// light plan at corner 186.
final class SkeuomorphBevelHistorySearchC1241Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 186.25),
            186.25)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 2.5),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 186)
        XCTAssertEqual(plan?.cornerRadiusPt, 186)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2208: bevel per-field
/// adoption at the reconnect
/// authenticator-code well, one
/// hundred ninth per-field field
/// and eighty-sixth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled forwarded from
/// !isReconnecting. Pins the
/// fractional above-floor and
/// below-floor corner arms and
/// the disabled state resolving
/// a rimless sunken dark plan
/// at corner 188.
final class SkeuomorphBevelReconnectMfaS2208Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 188.25),
            188.25)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 3.5),
            8)
    }

    func testDisabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: false)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 188)
        XCTAssertEqual(plan?.cornerRadiusPt, 188)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2209: bevel per-field
/// adoption at the macro command
/// prefix well, one hundred tenth
/// per-field field and
/// eighty-seventh
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true with no
/// disabled gate. Pins the
/// fractional above-floor and
/// below-floor corner arms and
/// the enabled state resolving a
/// rimless sunken light plan at
/// corner 190.
final class SkeuomorphBevelMacroCommandPrefixS2209Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 190.25),
            190.25)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 4.5),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 190)
        XCTAssertEqual(plan?.cornerRadiusPt, 190)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1242 (iOS): bevel
/// per-field adoption at the macro
/// script file name well, one
/// hundred eleventh per-field
/// field and eighty-eighth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true with no
/// disabled gate. Pins the
/// fractional above-floor and
/// below-floor corner arms and
/// the enabled state resolving a
/// rimless sunken dark plan at
/// corner 192.
final class SkeuomorphBevelMacroScriptFileNameC1242Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 192.25),
            192.25)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 5.5),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 192)
        XCTAssertEqual(plan?.cornerRadiusPt, 192)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2210 (iOS): bevel
/// per-field adoption at the macro
/// LSL prefix well, one hundred
/// twelfth per-field field and
/// eighty-ninth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true with no
/// disabled gate. Pins the
/// fractional above-floor and
/// below-floor corner arms and
/// the enabled state resolving a
/// rimless sunken light plan at
/// corner 194.
final class SkeuomorphBevelMacroLslPrefixS2210Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 194.25),
            194.25)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 6.5),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 194)
        XCTAssertEqual(plan?.cornerRadiusPt, 194)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1243 (iOS):
/// bevel per-field adoption at
/// the marketplace associate
/// listing ID well, one hundred
/// thirteenth per-field field
/// and ninetieth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true with no
/// disabled gate. Pins the
/// fractional above-floor and
/// below-floor corner arms and
/// the enabled state resolving a
/// rimless sunken dark plan at
/// corner 196.
final class SkeuomorphBevelMarketplaceAssociateIdC1243Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 196.25),
            196.25)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 4.75),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 196)
        XCTAssertEqual(plan?.cornerRadiusPt, 196)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session s2211: bevel
/// per-field adoption at the
/// marketplace create-folder
/// name well, one hundred
/// fourteenth per-field field
/// and ninety-first
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true with no
/// disabled gate. Pins the
/// fractional above-floor and
/// below-floor corner arms and
/// the enabled state resolving a
/// rimless sunken light plan at
/// corner 198.
final class SkeuomorphBevelMarketplaceCreateFolderNameS2211Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 198.25),
            198.25)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 5.75),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 198)
        XCTAssertEqual(plan?.cornerRadiusPt, 198)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session s2212: bevel
/// per-field adoption at the
/// add-mute-entry name well,
/// one hundred fifteenth
/// per-field field and
/// ninety-second
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true with no
/// disabled gate. Pins the
/// fractional above-floor and
/// below-floor corner arms and
/// the enabled state resolving a
/// rimless sunken dark plan at
/// corner 199.
final class SkeuomorphBevelAddMuteEntryNameS2212Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 199.25),
            199.25)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 6.75),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 199)
        XCTAssertEqual(plan?.cornerRadiusPt, 199)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1244 (iOS):
/// bevel per-field adoption at
/// the add-mute-entry UUID
/// well, one hundred sixteenth
/// per-field field and
/// ninety-third
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true with no
/// disabled gate. Pins the
/// fractional above-floor and
/// below-floor corner arms and
/// the enabled state resolving a
/// rimless sunken light plan at
/// corner 200.
final class SkeuomorphBevelAddMuteEntryUuidC1244Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 200.25),
            200.25)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 7.25),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 200)
        XCTAssertEqual(plan?.cornerRadiusPt, 200)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2213: bevel
/// per-field adoption at the
/// add-blacklist asset/object
/// UUID well, one hundred
/// seventeenth per-field field
/// and ninety-fourth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true with no
/// disabled gate. Pins the
/// fractional above-floor and
/// below-floor corner arms and
/// the enabled state resolving a
/// rimless sunken dark plan at
/// corner 201.
final class SkeuomorphBevelAddBlacklistUuidS2213Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 201.25),
            201.25)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 5.75),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 201)
        XCTAssertEqual(plan?.cornerRadiusPt, 201)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2214: bevel
/// per-field adoption at the
/// add-blacklist label well,
/// one hundred eighteenth
/// per-field field and
/// ninety-fifth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true with no
/// disabled gate. Pins the
/// fractional above-floor and
/// below-floor corner arms and
/// the enabled state resolving a
/// rimless sunken light plan at
/// corner 203.
final class SkeuomorphBevelAddBlacklistLabelS2214Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 203.25),
            203.25)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 4.75),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 203)
        XCTAssertEqual(plan?.cornerRadiusPt, 203)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1245: bevel
/// per-field adoption at the
/// omnifilter new-rule-set name
/// well, one hundred nineteenth
/// per-field field and
/// ninety-sixth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true with no
/// disabled gate. Pins the
/// fractional above-floor and
/// below-floor corner arms and
/// the enabled state resolving a
/// rimless sunken dark plan at
/// corner 204.
final class SkeuomorphBevelOmnifilterNewSetNameC1245Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 204.25),
            204.25)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 3.75),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 204)
        XCTAssertEqual(plan?.cornerRadiusPt, 204)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2215: bevel
/// per-field adoption at the
/// omnifilter rule-editor name
/// well, one hundred twentieth
/// per-field field and
/// ninety-seventh
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true with no
/// disabled gate. Pins the
/// fractional above-floor and
/// below-floor corner arms and
/// the enabled state resolving a
/// rimless sunken light plan at
/// corner 205.
final class SkeuomorphBevelOmnifilterRuleNameS2215Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 205.25),
            205.25)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 2.75),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 205)
        XCTAssertEqual(plan?.cornerRadiusPt, 205)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1246: bevel
/// per-field adoption at the
/// omnifilter rule-editor sender
/// well, one hundred
/// twenty-first per-field field
/// and ninety-eighth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true with no
/// disabled gate. Pins the
/// fractional above-floor and
/// below-floor corner arms and
/// the enabled state resolving a
/// rimless sunken light plan at
/// corner 206.
final class SkeuomorphBevelOmnifilterSenderC1246Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 206.25),
            206.25)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 1.75),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 206)
        XCTAssertEqual(plan?.cornerRadiusPt, 206)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2216: bevel
/// per-field adoption at the
/// omnifilter rule-editor content
/// well, one hundred
/// twenty-second per-field field
/// and ninety-ninth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true with no
/// disabled gate. Pins the
/// fractional above-floor and
/// below-floor corner arms and
/// the enabled state resolving a
/// rimless sunken dark plan at
/// corner 207.
final class SkeuomorphBevelOmnifilterContentS2216Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 207.25),
            207.25)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 0.75),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 207)
        XCTAssertEqual(plan?.cornerRadiusPt, 207)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2217: bevel
/// per-field adoption at the
/// omnifilter rule-editor region
/// well, one hundred
/// twenty-third per-field field
/// and one hundredth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true with no
/// disabled gate. Pins the
/// fractional above-floor and
/// below-floor corner arms and
/// the enabled state resolving a
/// rimless sunken light plan at
/// corner 208.
final class SkeuomorphBevelOmnifilterRegionS2217Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 208.25),
            208.25)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 1.25),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 208)
        XCTAssertEqual(plan?.cornerRadiusPt, 208)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1247: bevel
/// per-field adoption at the
/// omnifilter rule-editor
/// owner-UUID well, one hundred
/// twenty-fourth per-field field
/// and one hundred first
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true with no
/// disabled gate. Pins the
/// fractional above-floor and
/// below-floor corner arms and
/// the enabled state resolving a
/// rimless sunken dark plan at
/// corner 209.
final class SkeuomorphBevelOmnifilterOwnerUuidC1247Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 209.25),
            209.25)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 2.25),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 209)
        XCTAssertEqual(plan?.cornerRadiusPt, 209)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2218: bevel
/// per-field adoption at the
/// omnifilter rule-editor
/// replacement-text well, one
/// hundred twenty-fifth
/// per-field field and one
/// hundred second
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true with no
/// disabled gate. Pins the
/// fractional above-floor and
/// below-floor corner arms and
/// the enabled state resolving a
/// rimless sunken light plan at
/// corner 210.
final class SkeuomorphBevelOmnifilterReplacementS2218Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 210.25),
            210.25)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 3.25),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 210)
        XCTAssertEqual(plan?.cornerRadiusPt, 210)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror c1248: bevel
/// per-field adoption at the
/// omnifilter rule-editor
/// button-label well, one
/// hundred twenty-sixth
/// per-field field and one
/// hundred third
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true with no
/// disabled gate. Pins the
/// fractional above-floor and
/// below-floor corner arms and
/// the enabled state resolving a
/// rimless sunken dark plan at
/// corner 211.
final class SkeuomorphBevelOmnifilterButtonLabelC1248Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 211.25),
            211.25)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 4.25),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 211)
        XCTAssertEqual(plan?.cornerRadiusPt, 211)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2219: bevel
/// per-field adoption at the
/// omnifilter rule-editor
/// reply-text well, one
/// hundred twenty-seventh
/// per-field field and one
/// hundred fourth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true with no
/// disabled gate. Pins the
/// fractional above-floor and
/// below-floor corner arms and
/// the enabled state resolving a
/// rimless sunken light plan at
/// corner 212.
final class SkeuomorphBevelOmnifilterReplyTextS2219Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 212.25),
            212.25)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 5.25),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 212)
        XCTAssertEqual(plan?.cornerRadiusPt, 212)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2220: bevel
/// per-field adoption at the
/// omnifilter import-as
/// rule-set name well, one
/// hundred twenty-eighth
/// per-field field and one
/// hundred fifth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true with no
/// disabled gate. Pins the
/// fractional above-floor and
/// below-floor corner arms and
/// the enabled state resolving a
/// rimless sunken dark plan at
/// corner 214.
final class SkeuomorphBevelOmnifilterImportAsS2220Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 214.25),
            214.25)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 6.25),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 214)
        XCTAssertEqual(plan?.cornerRadiusPt, 214)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1249: bevel
/// per-field adoption at the
/// outfit lookbook save-as
/// name well, one hundred
/// twenty-ninth per-field
/// field and one hundred
/// sixth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true with no
/// disabled gate. Pins the
/// fractional above-floor and
/// below-floor corner arms and
/// the enabled state resolving a
/// rimless sunken light plan at
/// corner 215.
final class SkeuomorphBevelOutfitLookbookSaveNameC1249Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 215.25),
            215.25)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 7.25),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 215)
        XCTAssertEqual(plan?.cornerRadiusPt, 215)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1250: bevel
/// per-field adoption at the
/// parcel experiences
/// add-by-UUID well, one
/// hundred thirtieth per-field
/// field and one hundred
/// seventh
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true with no
/// disabled gate. Pins the
/// fractional above-floor and
/// below-floor corner arms and
/// the enabled state resolving a
/// rimless sunken dark plan at
/// corner 217.
final class SkeuomorphBevelParcelExperiencesAddC1250Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 217.25),
            217.25)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 6.25),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 217)
        XCTAssertEqual(plan?.cornerRadiusPt, 217)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2221: bevel
/// per-field adoption at the
/// parcel name well, one
/// hundred thirty-first
/// per-field field and one
/// hundred eighth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true with no
/// disabled gate. Pins the
/// fractional above-floor and
/// below-floor corner arms and
/// the enabled state resolving a
/// rimless sunken light plan at
/// corner 218.
final class SkeuomorphBevelParcelNameS2221Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 218.25),
            218.25)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 5.25),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 218)
        XCTAssertEqual(plan?.cornerRadiusPt, 218)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1251: bevel
/// per-field adoption at the
/// parcel description well,
/// one hundred thirty-second
/// per-field field and one
/// hundred ninth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true with no
/// disabled gate. Pins the
/// fractional above-floor and
/// below-floor corner arms and
/// the enabled state resolving a
/// rimless sunken dark plan at
/// corner 219.
final class SkeuomorphBevelParcelDescriptionC1251Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 219.25),
            219.25)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 4.25),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 219)
        XCTAssertEqual(plan?.cornerRadiusPt, 219)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2222: bevel
/// per-field adoption at the
/// parcel audio stream URL
/// well, one hundred
/// thirty-third per-field
/// field and one hundred
/// tenth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true with no
/// disabled gate. Pins the
/// fractional above-floor and
/// below-floor corner arms and
/// the enabled state resolving a
/// rimless sunken light plan at
/// corner 220.
final class SkeuomorphBevelParcelAudioStreamUrlS2222Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 220.25),
            220.25)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 3.25),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 220)
        XCTAssertEqual(plan?.cornerRadiusPt, 220)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1252: bevel
/// per-field adoption at the
/// parcel media URL well, one
/// hundred thirty-fourth
/// per-field field and one
/// hundred eleventh
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true with no
/// disabled gate. Pins the
/// fractional above-floor and
/// below-floor corner arms and
/// the enabled state resolving a
/// rimless sunken dark plan at
/// corner 221.
final class SkeuomorphBevelParcelMediaUrlC1252Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 221.25),
            221.25)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 2.25),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 221)
        XCTAssertEqual(plan?.cornerRadiusPt, 221)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2223: bevel
/// per-field adoption at the
/// parcel access list resident
/// UUID well, one hundred
/// thirty-fifth per-field
/// field and one hundred
/// twelfth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true with no
/// disabled gate. Pins the
/// fractional above-floor and
/// below-floor corner arms and
/// the enabled state resolving a
/// rimless sunken light plan at
/// corner 222.
final class SkeuomorphBevelParcelResidentUuidS2223Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 222.25),
            222.25)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 1.25),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 222)
        XCTAssertEqual(plan?.cornerRadiusPt, 222)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2224: bevel
/// per-field adoption at the
/// parcel access list display
/// name well, one hundred
/// thirty-sixth per-field
/// field and one hundred
/// thirteenth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true with no
/// disabled gate. Pins the
/// fractional above-floor and
/// below-floor corner arms and
/// the enabled state resolving a
/// rimless sunken dark plan at
/// corner 223.
final class SkeuomorphBevelParcelDisplayNameS2224Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 223.25),
            223.25)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 0.25),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 223)
        XCTAssertEqual(plan?.cornerRadiusPt, 223)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1253: bevel
/// per-field adoption at the
/// presence away auto-reply
/// well, one hundred
/// thirty-seventh per-field
/// field and one hundred
/// fourteenth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true with no
/// disabled gate, vertical
/// axis. Pins the fractional
/// above-floor and below-floor
/// corner arms and the enabled
/// state resolving a rimless
/// sunken light plan at corner
/// 224.
final class SkeuomorphBevelPresenceAwayC1253Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 224.25),
            224.25)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 7.75),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 224)
        XCTAssertEqual(plan?.cornerRadiusPt, 224)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1254: bevel
/// per-field adoption at the
/// presence busy auto-reply
/// well, one hundred
/// thirty-eighth per-field
/// field and one hundred
/// fifteenth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true with no
/// disabled gate, vertical
/// axis. Pins the fractional
/// above-floor and below-floor
/// corner arms and the enabled
/// state resolving a rimless
/// sunken dark plan at corner
/// 225.
final class SkeuomorphBevelPresenceBusyC1254Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 225.25),
            225.25)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 6.75),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 225)
        XCTAssertEqual(plan?.cornerRadiusPt, 225)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2225: bevel
/// per-field adoption at the
/// quick prefs hover height
/// well, one hundred
/// thirty-ninth per-field
/// field and one hundred
/// sixteenth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true with no
/// disabled gate. Pins the
/// fractional above-floor and
/// below-floor corner arms and
/// the enabled state resolving
/// a rimless sunken light plan
/// at corner 226.
final class SkeuomorphBevelQuickPrefsHoverS2225Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 226.25),
            226.25)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 5.75),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 226)
        XCTAssertEqual(plan?.cornerRadiusPt, 226)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2226: bevel
/// per-field adoption at the
/// routine builder name well,
/// one hundred fortieth
/// per-field field and one
/// hundred seventeenth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true with no
/// disabled gate. Pins the
/// fractional above-floor and
/// below-floor corner arms and
/// the enabled state resolving
/// a rimless sunken dark plan
/// at corner 227.
final class SkeuomorphBevelRoutineBuilderNameS2226Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 227.25),
            227.25)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 4.75),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 227)
        XCTAssertEqual(plan?.cornerRadiusPt, 227)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1255: bevel
/// per-field adoption at the
/// routine builder outfit
/// well, one hundred
/// forty-first per-field field
/// and one hundred eighteenth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true with no
/// disabled gate. Pins the
/// fractional above-floor and
/// below-floor corner arms and
/// the enabled state resolving
/// a rimless sunken dark plan
/// at corner 228.
final class SkeuomorphBevelRoutineBuilderOutfitC1255Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 228.25),
            228.25)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 3.75),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 228)
        XCTAssertEqual(plan?.cornerRadiusPt, 228)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session s2227: bevel
/// per-field adoption at the
/// routine builder AO-set
/// well, one hundred
/// forty-second per-field field
/// and one hundred nineteenth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true with no
/// disabled gate. Pins the
/// fractional above-floor and
/// below-floor corner arms and
/// the enabled state resolving
/// a rimless sunken light plan
/// at corner 229.
final class SkeuomorphBevelRoutineBuilderAoSetS2227Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 229.25),
            229.25)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 2.75),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 229)
        XCTAssertEqual(plan?.cornerRadiusPt, 229)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1256: bevel
/// per-field adoption at the
/// routine builder landmark
/// well, one hundred
/// forty-third per-field field
/// and one hundred twentieth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true with no
/// disabled gate. Pins the
/// fractional above-floor and
/// below-floor corner arms and
/// the enabled state resolving
/// a rimless sunken dark plan
/// at corner 230.
final class SkeuomorphBevelRoutineBuilderLandmarkC1256Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 230.25),
            230.25)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 1.75),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 230)
        XCTAssertEqual(plan?.cornerRadiusPt, 230)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2228: bevel
/// per-field adoption at the
/// routine builder HUD-macro
/// well, one hundred
/// forty-fourth per-field
/// field and one hundred
/// twenty-first
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true with no
/// disabled gate. Pins the
/// fractional above-floor and
/// below-floor corner arms and
/// the enabled state resolving
/// a rimless sunken light plan
/// at corner 231.
final class SkeuomorphBevelRoutineBuilderHudMacroS2228Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 231.25),
            231.25)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 0.75),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 231)
        XCTAssertEqual(plan?.cornerRadiusPt, 231)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2229: bevel
/// per-field adoption at the
/// rule editor name well, one
/// hundred forty-fifth
/// per-field field and one
/// hundred twenty-second
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true with no
/// disabled gate. Pins the
/// fractional above-floor and
/// below-floor corner arms and
/// the enabled state resolving
/// a rimless sunken dark plan
/// at corner 232.
final class SkeuomorphBevelRuleEditorNameS2229Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 232.25),
            232.25)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 1.75),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 232)
        XCTAssertEqual(plan?.cornerRadiusPt, 232)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1257: bevel
/// per-field adoption at the
/// rule editor match well, one
/// hundred forty-sixth
/// per-field field and one
/// hundred twenty-third
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true with no
/// disabled gate. Pins the
/// fractional above-floor and
/// below-floor corner arms and
/// the enabled state resolving
/// a rimless sunken dark plan
/// at corner 233.
final class SkeuomorphBevelRuleEditorMatchC1257Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 233.5),
            233.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 2.25),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 233)
        XCTAssertEqual(plan?.cornerRadiusPt, 233)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2230: bevel
/// per-field adoption at the
/// shape studio save-as name
/// well, one hundred
/// forty-seventh per-field
/// field and one hundred
/// twenty-fourth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true with no
/// disabled gate. Pins the
/// fractional above-floor and
/// below-floor corner arms and
/// the enabled state resolving
/// a rimless sunken light plan
/// at corner 234.
final class SkeuomorphBevelShapeStudioSaveAsNameS2230Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 234.5),
            234.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 1.25),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 234)
        XCTAssertEqual(plan?.cornerRadiusPt, 234)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1258: bevel
/// per-field adoption at the
/// shape studio save-as
/// description well, one
/// hundred forty-eighth
/// per-field field and one
/// hundred twenty-fifth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true with no
/// disabled gate. Pins the
/// fractional above-floor and
/// below-floor corner arms and
/// the enabled state resolving
/// a rimless sunken dark plan
/// at corner 235.
final class SkeuomorphBevelShapeStudioSaveAsDescriptionC1258Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 235.5),
            235.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 3.25),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 235)
        XCTAssertEqual(plan?.cornerRadiusPt, 235)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2231: bevel
/// per-field adoption at the
/// sound settings keyword
/// list well, one hundred
/// forty-ninth per-field
/// field and one hundred
/// twenty-sixth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled forwarding
/// the keyword-alert enabled
/// gate. Pins the fractional
/// above-floor and
/// below-floor corner arms
/// and the enabled state
/// resolving a rimless sunken
/// light plan at corner 236.
final class SkeuomorphBevelSoundSettingsKeywordListS2231Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 236.5),
            236.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 2.75),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 236)
        XCTAssertEqual(plan?.cornerRadiusPt, 236)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2232: bevel
/// per-field adoption at the
/// sound settings keyword
/// preview well, one hundred
/// fiftieth per-field field
/// and one hundred
/// twenty-seventh
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true (no
/// disabled gate). Pins the
/// fractional above-floor and
/// below-floor corner arms
/// and the enabled state
/// resolving a rimless sunken
/// dark plan at corner 237.
final class SkeuomorphBevelSoundSettingsKeywordPreviewS2232Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 237.5),
            237.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 1.75),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 237)
        XCTAssertEqual(plan?.cornerRadiusPt, 237)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1259: bevel
/// per-field adoption at the
/// sound settings media
/// filter allowed-domain
/// well, one hundred
/// fifty-first per-field
/// field and one hundred
/// twenty-eighth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true (no
/// disabled gate). Pins the
/// fractional above-floor and
/// below-floor corner arms
/// and the enabled state
/// resolving a rimless sunken
/// dark plan at corner 238.
final class SkeuomorphBevelSoundSettingsMediaFilterAllowedDomainC1259Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 238.5),
            238.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 2.75),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 238)
        XCTAssertEqual(plan?.cornerRadiusPt, 238)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2233: bevel
/// per-field adoption at the
/// sound settings media
/// filter blocked-domain
/// well, one hundred
/// fifty-second per-field
/// field and one hundred
/// twenty-ninth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true (no
/// disabled gate). Pins the
/// fractional above-floor and
/// below-floor corner arms
/// and the enabled state
/// resolving a rimless sunken
/// light plan at corner 239.
final class SkeuomorphBevelSoundSettingsMediaFilterBlockedDomainS2233Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 239.5),
            239.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 1.75),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 239)
        XCTAssertEqual(plan?.cornerRadiusPt, 239)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1260: bevel
/// per-field adoption at the
/// sound settings shared
/// media allowed-domain
/// well, one hundred
/// fifty-third per-field
/// field and one hundred
/// thirtieth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true (no
/// disabled gate). Pins the
/// fractional above-floor and
/// below-floor corner arms
/// and the enabled state
/// resolving a rimless sunken
/// dark plan at corner 240.
final class SkeuomorphBevelSoundSettingsSharedMediaAllowedDomainC1260Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 240.5),
            240.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 2.25),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 240)
        XCTAssertEqual(plan?.cornerRadiusPt, 240)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2234: bevel
/// per-field adoption at the
/// sound settings shared
/// media blocked-domain
/// well, one hundred
/// fifty-fourth per-field
/// field and one hundred
/// thirty-first
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true (no
/// disabled gate). Pins the
/// fractional above-floor and
/// below-floor corner arms
/// and the enabled state
/// resolving a rimless sunken
/// light plan at corner 241.
final class SkeuomorphBevelSoundSettingsSharedMediaBlockedDomainS2234Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 241.5),
            241.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 2.75),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 241)
        XCTAssertEqual(plan?.cornerRadiusPt, 241)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2235: bevel
/// per-field adoption at the
/// text mode landmark name
/// well, one hundred
/// fifty-fifth per-field
/// field and one hundred
/// thirty-second
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true (no
/// disabled gate). Pins the
/// fractional above-floor and
/// below-floor corner arms
/// and the enabled state
/// resolving a rimless sunken
/// dark plan at corner 242.
final class SkeuomorphBevelTextModeLandmarkNameS2235Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 242.5),
            242.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 3.75),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 242)
        XCTAssertEqual(plan?.cornerRadiusPt, 242)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1261: bevel
/// per-field adoption at the
/// text mode landmark
/// description well, one
/// hundred fifty-sixth
/// per-field field and one
/// hundred thirty-third
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true (no
/// disabled gate). Pins the
/// fractional above-floor and
/// below-floor corner arms
/// and the enabled state
/// resolving a rimless sunken
/// light plan at corner 243.
final class SkeuomorphBevelTextModeLandmarkDescriptionC1261Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 243.5),
            243.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 4.25),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 243)
        XCTAssertEqual(plan?.cornerRadiusPt, 243)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session s2236: bevel
/// per-field adoption at the
/// area search query well, one
/// hundred fifty-seventh
/// per-field field and one
/// hundred thirty-fourth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true (no
/// disabled gate). Pins the
/// fractional above-floor and
/// below-floor corner arms
/// and the enabled state
/// resolving a rimless sunken
/// dark plan at corner 244.
final class SkeuomorphBevelAreaSearchQueryS2236Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 244.5),
            244.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 4.75),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 244)
        XCTAssertEqual(plan?.cornerRadiusPt, 244)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror c1262: bevel
/// per-field adoption at the
/// area search min-price
/// well, one hundred
/// fifty-eighth per-field
/// field and one hundred
/// thirty-fifth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true (no
/// disabled gate). Pins the
/// fractional above-floor and
/// below-floor corner arms
/// and the enabled state
/// resolving a rimless sunken
/// light plan at corner 245.
final class SkeuomorphBevelAreaSearchMinPriceC1262Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 245.5),
            245.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 5.25),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 245)
        XCTAssertEqual(plan?.cornerRadiusPt, 245)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session s2237: bevel
/// per-field adoption at the
/// area search max-price
/// well, one hundred
/// fifty-ninth per-field
/// field and one hundred
/// thirty-sixth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true (no
/// disabled gate). Pins the
/// fractional above-floor and
/// below-floor corner arms
/// and the enabled state
/// resolving a rimless sunken
/// dark plan at corner 246.
final class SkeuomorphBevelAreaSearchMaxPriceS2237Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 246.5),
            246.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 6.25),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 246)
        XCTAssertEqual(plan?.cornerRadiusPt, 246)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session s2238: bevel
/// per-field adoption at the
/// area search min-distance
/// well, one hundred
/// sixtieth per-field
/// field and one hundred
/// thirty-seventh
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true (no
/// disabled gate). Pins the
/// fractional above-floor and
/// below-floor corner arms
/// and the enabled state
/// resolving a rimless sunken
/// light plan at corner 247.
final class SkeuomorphBevelAreaSearchMinDistanceS2238Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 247.5),
            247.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 7.25),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 247)
        XCTAssertEqual(plan?.cornerRadiusPt, 247)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1263: bevel
/// per-field adoption at the
/// area search max-distance
/// well, one hundred
/// sixty-first per-field
/// field and one hundred
/// thirty-eighth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true (no
/// disabled gate). Pins the
/// fractional above-floor and
/// below-floor corner arms
/// and the enabled state
/// resolving a rimless sunken
/// dark plan at corner 248.
final class SkeuomorphBevelAreaSearchMaxDistanceC1263Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 248.5),
            248.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 6.75),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 248)
        XCTAssertEqual(plan?.cornerRadiusPt, 248)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2239: bevel
/// per-field adoption at the
/// poser custom preset name
/// well, one hundred
/// sixty-second per-field
/// field and one hundred
/// thirty-ninth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true (no
/// disabled gate). Pins the
/// fractional above-floor and
/// below-floor corner arms
/// and the enabled state
/// resolving a rimless sunken
/// light plan at corner 249.
final class SkeuomorphBevelPoserCustomPresetNameS2239Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 249.5),
            249.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 7.75),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 249)
        XCTAssertEqual(plan?.cornerRadiusPt, 249)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1264: bevel
/// per-field adoption at the
/// poser pose name well, one
/// hundred sixty-third
/// per-field field and one
/// hundred fortieth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true (no
/// disabled gate). Pins the
/// fractional above-floor and
/// below-floor corner arms
/// and the enabled state
/// resolving a rimless sunken
/// dark plan at corner 250.
final class SkeuomorphBevelPoserPoseNameC1264Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 250.5),
            250.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 7.5),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 250)
        XCTAssertEqual(plan?.cornerRadiusPt, 250)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2240: bevel
/// per-field adoption at the
/// hover height well, one
/// hundred sixty-fourth
/// per-field field and one
/// hundred forty-first
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true (no
/// disabled gate). Pins the
/// fractional above-floor and
/// below-floor corner arms
/// and the enabled state
/// resolving a rimless sunken
/// light plan at corner 251.
final class SkeuomorphBevelHoverHeightS2240Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 251.5),
            251.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 7.25),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 251)
        XCTAssertEqual(plan?.cornerRadiusPt, 251)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2241: bevel
/// per-field adoption at the
/// landmark name well, one
/// hundred sixty-fifth
/// per-field field and one
/// hundred forty-second
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true (no
/// disabled gate). Pins the
/// fractional above-floor and
/// below-floor corner arms
/// and the enabled state
/// resolving a rimless sunken
/// dark plan at corner 252.
final class SkeuomorphBevelLandmarkNameS2241Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 252.5),
            252.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 3.25),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 252)
        XCTAssertEqual(plan?.cornerRadiusPt, 252)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1265: bevel
/// per-field adoption at the
/// landmark description well,
/// one hundred sixty-sixth
/// per-field field and one
/// hundred forty-third
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true (no
/// disabled gate). Pins the
/// fractional above-floor and
/// below-floor corner arms
/// and the enabled state
/// resolving a rimless sunken
/// light plan at corner 253.
final class SkeuomorphBevelLandmarkDescriptionC1265Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 253.5),
            253.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 3.75),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 253)
        XCTAssertEqual(plan?.cornerRadiusPt, 253)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2242: bevel
/// per-field adoption at the
/// destination guide search
/// well, one hundred
/// sixty-seventh per-field
/// field and one hundred
/// forty-fourth
/// AccessibleLabeledTextField
/// bevel opt-in call site,
/// bevelEnabled true (no
/// disabled gate). Pins the
/// fractional above-floor and
/// below-floor corner arms
/// and the enabled state
/// resolving a rimless sunken
/// dark plan at corner 254.
final class SkeuomorphBevelDestinationGuideSearchS2242Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 254.5),
            254.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 4.25),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 254)
        XCTAssertEqual(plan?.cornerRadiusPt, 254)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1266: bevel
/// per-field adoption at the
/// abuse report coordinate
/// wells, one hundred
/// sixty-eighth per-field
/// adoption site and first
/// plain-TextField census
/// gap after the labeled
/// census completed at 144
/// opt-in call sites.
/// Enabled true (no disabled
/// gate). Pins the fractional
/// above-floor and
/// below-floor corner arms
/// and the enabled state
/// resolving a rimless sunken
/// light plan at corner 255.
final class SkeuomorphBevelAbuseReportCoordinateC1266Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 255.5),
            255.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 5.25),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 255)
        XCTAssertEqual(plan?.cornerRadiusPt, 255)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2243: bevel
/// per-field adoption at the
/// radar IM field, one hundred
/// sixty-ninth per-field
/// adoption site and second
/// plain-TextField census gap
/// after the labeled census
/// completed at 144 opt-in
/// call sites. Enabled
/// forwards the disabled gate
/// (disabledReason == nil).
/// Pins the fractional
/// above-floor and
/// below-floor corner arms
/// and the disabled state
/// resolving a rimless sunken
/// dark plan at corner 256.
final class SkeuomorphBevelRadarImS2243Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 256.5),
            256.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 4.75),
            8)
    }

    func testDisabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: false)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 256)
        XCTAssertEqual(plan?.cornerRadiusPt, 256)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1267: bevel
/// per-field adoption at the
/// local chat input field, one
/// hundred seventieth
/// per-field adoption site and
/// third plain-TextField
/// census gap after the
/// labeled census completed at
/// 144 opt-in call sites. No
/// disabled gate, enabled
/// true. Pins the fractional
/// above-floor and
/// below-floor corner arms
/// and the enabled state
/// resolving a rimless sunken
/// light plan at corner 257.
final class SkeuomorphBevelLocalChatInputC1267Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 257.5),
            257.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 3.25),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 257)
        XCTAssertEqual(plan?.cornerRadiusPt, 257)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2244: bevel
/// per-field adoption at the
/// local chat custom channel
/// field, one hundred
/// seventy-first per-field
/// adoption site and fourth
/// plain-TextField census gap
/// after the labeled census
/// completed at 144 opt-in
/// call sites. No disabled
/// gate on the field, enabled
/// true. Pins the fractional
/// above-floor and
/// below-floor corner arms
/// and the enabled state
/// resolving a rimless sunken
/// dark plan at corner 258.
final class SkeuomorphBevelLocalChatCustomChannelS2244Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 258.5),
            258.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 2.25),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 258)
        XCTAssertEqual(plan?.cornerRadiusPt, 258)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2245: bevel
/// per-field adoption at the
/// crash-report notes field,
/// one hundred seventy-second
/// per-field adoption site and
/// fifth plain-TextField
/// census gap after the
/// labeled census completed
/// at 144 opt-in call sites.
/// Enabled forwarded from the
/// disabled gate
/// (sendNotice == nil). Pins
/// the fractional above-floor
/// and below-floor corner
/// arms and the disabled
/// state resolving a rimless
/// sunken light plan at
/// corner 259.
final class SkeuomorphBevelCrashNotesS2245Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 259.5),
            259.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 3.5),
            8)
    }

    func testDisabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: false)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 259)
        XCTAssertEqual(plan?.cornerRadiusPt, 259)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1268: bevel
/// per-field adoption at the
/// EEP preset name field, one
/// hundred seventy-third
/// per-field adoption site and
/// sixth plain-TextField
/// census gap after the
/// labeled census completed
/// at 144 opt-in call sites.
/// No disabled gate on the
/// field, enabled true. Pins
/// the fractional above-floor
/// and below-floor corner
/// arms and the enabled state
/// resolving a rimless sunken
/// dark plan at corner 260.
final class SkeuomorphBevelEepPresetNameC1268Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 260.5),
            260.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 4.25),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 260)
        XCTAssertEqual(plan?.cornerRadiusPt, 260)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2246: bevel
/// per-field adoption at the
/// inventory picker search
/// field, one hundred
/// seventy-fourth per-field
/// adoption site and seventh
/// plain-TextField census
/// gap after the labeled
/// census completed at 144
/// opt-in call sites.
/// Enabled true, no disabled
/// gate. Pins the fractional
/// above-floor and
/// below-floor corner arms
/// and the enabled state
/// resolving a rimless
/// sunken light plan at
/// corner 261.
final class SkeuomorphBevelInventoryPickerSearchS2246Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 261.5),
            261.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 5.75),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 261)
        XCTAssertEqual(plan?.cornerRadiusPt, 261)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1269: bevel
/// per-field adoption at the
/// Director focus-distance
/// field, one hundred seventy-
/// fifth per-field adoption
/// site and eighth plain-
/// TextField census gap after
/// the labeled census completed
/// at 144 opt-in call sites.
/// Enabled true, no disabled
/// gate. Pins the fractional
/// above-floor and below-floor
/// corner arms and the enabled
/// state resolving a rimless
/// sunken dark plan at corner
/// 262.
final class SkeuomorphBevelDirectorFocusDistanceC1269Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 262.5),
            262.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 6.25),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 262)
        XCTAssertEqual(plan?.cornerRadiusPt, 262)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2247: bevel per-
/// field adoption at the
/// inventory properties name
/// field, one hundred seventy-
/// sixth per-field adoption
/// site and ninth plain-
/// TextField census gap after
/// the labeled census completed
/// at 144 opt-in call sites.
/// Enabled true, edit-gated by
/// rendering, no disabled gate.
/// Pins the fractional above-
/// floor and below-floor corner
/// arms and the enabled state
/// resolving a rimless sunken
/// light plan at corner 263.
final class SkeuomorphBevelInventoryPropertiesNameS2247Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 263.5),
            263.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 4.5),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 263)
        XCTAssertEqual(plan?.cornerRadiusPt, 263)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1270: bevel
/// per-field adoption at the
/// inventory properties
/// description field, one
/// hundred seventy-seventh
/// per-field adoption site and
/// tenth plain-TextField census
/// gap after the labeled census
/// completed at 144 opt-in call
/// sites. Enabled true, edit-
/// gated by rendering, no
/// disabled gate. Pins the
/// fractional above-floor and
/// below-floor corner arms and
/// the enabled state resolving
/// a rimless sunken dark plan
/// at corner 264.
final class SkeuomorphBevelInventoryPropertiesDescriptionC1270Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 264.5),
            264.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 5.5),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 264)
        XCTAssertEqual(plan?.cornerRadiusPt, 264)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2248: bevel per-
/// field adoption at the
/// inventory properties sale
/// price field, one hundred
/// seventy-eighth per-field
/// adoption site and eleventh
/// plain-TextField census gap
/// after the labeled census
/// completed at 144 opt-in call
/// sites. Enabled forwarded
/// from canEditPermissionsAnd-
/// Sale, matching the disabled
/// gate. Pins the fractional
/// above-floor and below-floor
/// corner arms and the disabled
/// state resolving a rimless
/// sunken light plan at corner
/// 265.
final class SkeuomorphBevelInventoryPropertiesSalePriceS2248Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 265.5),
            265.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 6.5),
            8)
    }

    func testDisabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: false)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 265)
        XCTAssertEqual(plan?.cornerRadiusPt, 265)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2249: bevel per-
/// field adoption at the abuse
/// report details editor, one
/// hundred seventy-ninth per-
/// field adoption site and
/// twelfth plain-field census
/// gap after the labeled census
/// completed at 144 opt-in call
/// sites. Enabled true, no
/// disabled gate. Pins the
/// fractional above-floor and
/// below-floor corner arms and
/// the enabled state resolving
/// a rimless sunken dark plan
/// at corner 266.
final class SkeuomorphBevelAbuseReportDetailsS2249Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 266.5),
            266.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 7.25),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 266)
        XCTAssertEqual(plan?.cornerRadiusPt, 266)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1271: bevel
/// per-field adoption at the
/// manual report detail editor,
/// one hundred eightieth
/// per-field adoption site and
/// thirteenth plain-field
/// census gap after the labeled
/// census completed at 144
/// opt-in call sites. Enabled
/// true, no disabled gate. Pins
/// the fractional above-floor
/// and below-floor corner arms
/// and the enabled state
/// resolving a rimless sunken
/// light plan at corner 267.
final class SkeuomorphBevelManualReportDetailC1271Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 267.5),
            267.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 6.75),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 267)
        XCTAssertEqual(plan?.cornerRadiusPt, 267)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2250: bevel
/// per-field adoption at the
/// notecard editor body editor,
/// one hundred eighty-first
/// per-field adoption site and
/// fourteenth plain-field
/// census gap after the labeled
/// census completed at 144
/// opt-in call sites. Enabled
/// forwarded from !saving,
/// matching the disabled gate.
/// Pins the fractional
/// above-floor and below-floor
/// corner arms and the disabled
/// state resolving a rimless
/// sunken dark plan at corner
/// 268.
final class SkeuomorphBevelNotecardBodyS2250Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 268.5),
            268.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 7.75),
            8)
    }

    func testDisabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: false)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 268)
        XCTAssertEqual(plan?.cornerRadiusPt, 268)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1272: bevel
/// per-field adoption at the
/// spend guardrails daily cap
/// field, one hundred eighty-
/// second per-field adoption
/// site and fifteenth plain-
/// field census gap after the
/// labeled census completed at
/// 144 opt-in call sites.
/// Enabled forwarded from
/// accountScope != nil, matching
/// the disabled gate. Pins the
/// fractional above-floor and
/// below-floor corner arms and
/// the enabled state resolving
/// a rimless sunken light plan
/// at corner 269.
final class SkeuomorphBevelSpendDailyCapC1272Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 269.5),
            269.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 6.25),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 269)
        XCTAssertEqual(plan?.cornerRadiusPt, 269)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2251: bevel
/// per-field adoption at the
/// spend guardrails single-
/// payment limit field, one
/// hundred eighty-third per-
/// field adoption site and
/// sixteenth plain-field census
/// gap after the labeled census
/// completed at 144 opt-in call
/// sites. Enabled forwarded from
/// accountScope != nil, matching
/// the disabled gate. Pins the
/// fractional above-floor and
/// below-floor corner arms and
/// the disabled state resolving
/// a rimless sunken dark plan
/// at corner 270.
final class SkeuomorphBevelSpendSingleLimitS2251Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 270.5),
            270.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 5.75),
            8)
    }

    func testDisabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: false)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 270)
        XCTAssertEqual(plan?.cornerRadiusPt, 270)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1273: bevel
/// per-field adoption at the
/// spend guardrails duplicate-
/// window field, one hundred
/// eighty-fourth per-field
/// adoption site and seventeenth
/// plain-field census gap after
/// the labeled census completed
/// at 144 opt-in call sites.
/// Enabled forwarded from
/// accountScope != nil, matching
/// the disabled gate. Pins the
/// fractional above-floor and
/// below-floor corner arms and
/// the enabled state resolving
/// a rimless sunken light plan
/// at corner 271.
final class SkeuomorphBevelSpendDuplicateWindowC1273Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 271.5),
            271.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 4.75),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 271)
        XCTAssertEqual(plan?.cornerRadiusPt, 271)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2252: bevel
/// per-field adoption at the
/// inventory filter date hours
/// field, one hundred eighty-
/// fifth per-field adoption
/// site and eighteenth plain-
/// field census gap after the
/// labeled census completed at
/// 144 opt-in call sites.
/// Enabled forwarded from
/// !filterState.dateFilter
/// .sinceLogoff, matching the
/// row disabled gate. Pins the
/// fractional above-floor and
/// below-floor corner arms and
/// the disabled state resolving
/// a rimless sunken dark plan
/// at corner 272.
final class SkeuomorphBevelInventoryFilterHoursS2252Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 272.5),
            272.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 3.75),
            8)
    }

    func testDisabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: false)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 272)
        XCTAssertEqual(plan?.cornerRadiusPt, 272)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2253: bevel
/// per-field adoption at the
/// inventory filter date days
/// field, one hundred eighty-
/// sixth per-field adoption
/// site and nineteenth plain-
/// field census gap after the
/// labeled census completed at
/// 144 opt-in call sites.
/// Enabled forwarded from
/// !filterState.dateFilter
/// .sinceLogoff, matching the
/// row disabled gate. Pins the
/// fractional above-floor and
/// below-floor corner arms and
/// the enabled state resolving
/// a rimless sunken light plan
/// at corner 273.
final class SkeuomorphBevelInventoryFilterDaysS2253Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 273.5),
            273.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 2.75),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 273)
        XCTAssertEqual(plan?.cornerRadiusPt, 273)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2254: bevel
/// per-field adoption at the
/// login custom-grid name
/// field, one hundred eighty-
/// seventh per-field adoption
/// site and twentieth plain-
/// field census gap after the
/// labeled census completed at
/// 144 opt-in call sites.
/// Enabled forwarded from
/// !working &&
/// !fetchingGridInfo, matching
/// the disabled gate. Pins the
/// fractional above-floor and
/// below-floor corner arms and
/// the disabled state resolving
/// a rimless sunken dark plan
/// at corner 274.
final class SkeuomorphBevelLoginCustomGridNameS2254Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 274.5),
            274.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 1.75),
            8)
    }

    func testDisabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: false)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 274)
        XCTAssertEqual(plan?.cornerRadiusPt, 274)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1274: bevel
/// per-field adoption at the
/// login custom-grid URI field,
/// one hundred eighty-eighth
/// per-field adoption site and
/// twenty-first plain-field
/// census gap after the labeled
/// census completed at 144
/// opt-in call sites. Enabled
/// forwarded from !working &&
/// !fetchingGridInfo, matching
/// the disabled gate. Pins the
/// fractional above-floor and
/// below-floor corner arms and
/// the enabled state resolving
/// a rimless sunken light plan
/// at corner 275.
final class SkeuomorphBevelLoginCustomGridUriC1274Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 275.5),
            275.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 0.75),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 275)
        XCTAssertEqual(plan?.cornerRadiusPt, 275)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2255: bevel
/// per-field adoption at the
/// login avatar-name field,
/// one hundred eighty-ninth
/// per-field adoption site and
/// twenty-second plain-field
/// census gap after the labeled
/// census completed at 144
/// opt-in call sites. Enabled
/// forwarded from !working,
/// matching the disabled gate.
/// Pins the fractional
/// above-floor and below-floor
/// corner arms and the disabled
/// state resolving a rimless
/// sunken dark plan at corner
/// 276.
final class SkeuomorphBevelLoginAvatarNameS2255Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 276.5),
            276.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 0.25),
            8)
    }

    func testDisabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: false)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 276)
        XCTAssertEqual(plan?.cornerRadiusPt, 276)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror cycle 1275: bevel
/// per-field adoption at the
/// login password field, one
/// hundred ninetieth per-field
/// adoption site and twenty-
/// third plain-field census gap
/// after the labeled census
/// completed at 144 opt-in call
/// sites. Enabled forwarded
/// from !working, matching the
/// disabled gate. Pins the
/// fractional above-floor and
/// below-floor corner arms and
/// the enabled state resolving
/// a rimless sunken light plan
/// at corner 277.
final class SkeuomorphBevelLoginPasswordC1275Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 277.5),
            277.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 1.25),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 277)
        XCTAssertEqual(plan?.cornerRadiusPt, 277)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2256: bevel
/// per-field adoption at the
/// login MFA authenticator-
/// code field, one hundred
/// ninety-first per-field
/// adoption site and twenty-
/// fourth plain-field census
/// gap after the labeled
/// census completed at 144
/// opt-in call sites. Enabled
/// forwarded from !working,
/// matching the disabled
/// gate. Pins the fractional
/// above-floor and below-
/// floor corner arms and the
/// disabled state resolving a
/// rimless sunken dark plan
/// at corner 278.
final class SkeuomorphBevelLoginMfaS2256Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 278.5),
            278.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 2.25),
            8)
    }

    func testDisabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: false)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 278)
        XCTAssertEqual(plan?.cornerRadiusPt, 278)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Session 2257: bevel
/// per-field adoption at the
/// login custom-start field,
/// one hundred ninety-second
/// per-field adoption site
/// and twenty-fifth plain-
/// field census gap after the
/// labeled census completed
/// at 144 opt-in call sites.
/// Enabled forwarded from
/// !working, matching the
/// disabled gate. Pins the
/// fractional above-floor and
/// below-floor corner arms
/// and the enabled state
/// resolving a rimless sunken
/// light plan at corner 279.
final class SkeuomorphBevelLoginCustomStartS2257Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 279.5),
            279.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 3.25),
            8)
    }

    func testEnabledStateLightPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: true, cornerRadiusPt: 279)
        XCTAssertEqual(plan?.cornerRadiusPt, 279)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Mirror c1276: bevel
/// per-field adoption at the
/// macro console script
/// editor, one hundred
/// ninety-third per-field
/// adoption site and
/// twenty-sixth plain-field
/// census gap after the
/// labeled census completed
/// at 144 opt-in call sites.
/// No disabled gate, enabled
/// true. Pins the fractional
/// above-floor and below-
/// floor corner arms and the
/// enabled state resolving a
/// rimless sunken dark plan
/// at corner 280.
final class SkeuomorphBevelMacroScriptEditorC1276Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 280.5),
            280.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 4.25),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 280)
        XCTAssertEqual(plan?.cornerRadiusPt, 280)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}

/// Rotation 2027-01-01:
/// bevel per-field adoption at
/// the macro command-line
/// field, one hundred ninety-
/// fourth per-field adoption
/// site and twenty-seventh
/// plain-field census gap
/// after the labeled census
/// completed at 144 opt-in
/// call sites. No disabled
/// gate, enabled true. Pins
/// the fractional above-floor
/// and below-floor corner
/// arms and the enabled state
/// resolving a rimless sunken
/// dark plan at corner 287.
final class SkeuomorphBevelMacroCommandLineRot20270101Tests:
    XCTestCase {
    func testFractionalCornerArms() {
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 287.5),
            287.5)
        XCTAssertEqual(
            SkeuomorphBevelEnabledPolicy
                .textFieldWellCornerRadiusPt(
                    isRectangular: false,
                    cornerSmallPt: 3.75),
            8)
    }

    func testEnabledStateDarkPlan() {
        let state = SkeuomorphBevelEnabledPolicy
            .textFieldWellState(enabled: true)
        XCTAssertEqual(state.surface, .textFieldWell)
        XCTAssertEqual(state.raised, false)
        XCTAssertEqual(state.drawRim, false)
        let plan = SkeuomorphBevelEnabledPolicy
            .hostPlan(
                layoutKey: "skeuomorph", state: state,
                isLight: false, cornerRadiusPt: 287)
        XCTAssertEqual(plan?.cornerRadiusPt, 287)
        XCTAssertEqual(plan?.drawsRim, false)
    }
}
