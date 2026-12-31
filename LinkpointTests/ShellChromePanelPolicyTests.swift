// XCTest goldens for ShellChromePanelPolicy.swift (mirror
// cycle 468, Android PR #122 merge 34ca9f65 / head 6e710471).
// Token matrix mirrors ThemedToolPanelStyleTest exactly;
// ShellChromeState + safe-area / 44 pt touch floor are the iOS
// translation. UNVERIFIED-ON-APPLE: no Xcode on the Linux VM.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class ShellChromePanelPolicyTests: XCTestCase {
    typealias P = ShellChromePanelPolicy

    func testAll17PacksResolve() {
        XCTAssertEqual(P.allNavChrome.count, 17)
        for chrome in P.allNavChrome {
            let style = P.panelChromeStyle(navChrome: chrome)
            XCTAssertGreaterThanOrEqual(style.containerAlpha, 0)
            XCTAssertLessThanOrEqual(style.containerAlpha, 1)
        }
    }

    func testCloseButtonMatrix() {
        for chrome in P.allNavChrome {
            let style = P.panelChromeStyle(navChrome: chrome)
            switch chrome {
            case .winampClassic, .win95Classic:
                XCTAssertEqual(style.closeStyle, .beveledSquare)
                XCTAssertEqual(style.closeIconSize, 13)
            case .lcarsSplitFrame, .bottomTerminal, .pipBoy,
                 .leftRail, .compactDock, .stargateCommand,
                 .macAqua:
                XCTAssertEqual(style.closeStyle, .iconButton)
                XCTAssertEqual(style.closeIconSize, 18)
            default:
                XCTAssertEqual(style.closeStyle, .iconButton)
                XCTAssertNil(style.closeIconSize)
            }
            // iOS touch floor regardless of pinned icon size.
            XCTAssertEqual(style.closeTouchTarget, 44)
        }
        XCTAssertEqual(PanelChromeStyle.closeIdentifier,
                       "tool_panel_close")
    }

    func testDecorationMatrix() {
        for chrome in P.allNavChrome {
            let s = P.panelChromeStyle(navChrome: chrome)
            switch chrome {
            case .lcarsSplitFrame:
                XCTAssertEqual(s.spine, .lcarsElbow)
                XCTAssertEqual(s.divider, .none)
                XCTAssertEqual(s.subtitlePlacement, .belowHeader)
            case .leftRail:
                XCTAssertEqual(s.spine, .artDecoRule)
            case .bottomEditorial:
                XCTAssertEqual(s.divider, .doubleEditorial)
            case .topPivot:
                XCTAssertEqual(s.divider, .none)
                XCTAssertEqual(s.topStripHeight, 4)
                XCTAssertTrue(s.isRectangleShape)
            case .win95Classic:
                XCTAssertEqual(s.divider, .none)
                XCTAssertTrue(s.isRectangleShape)
            case .pipBoy:
                XCTAssertEqual(s.topStripHeight, 2)
                XCTAssertEqual(s.subtitlePlacement, .belowHeader)
            case .orbitalHud:
                XCTAssertEqual(s.leadingBadge, .orbitalDot)
            case .stargateCommand:
                XCTAssertEqual(s.leadingBadge, .stargateChevron)
                XCTAssertEqual(s.borderWidth, 1.25)
            case .winampClassic:
                XCTAssertEqual(s.leadingBadge, .winampBar)
                XCTAssertEqual(s.subtitlePlacement, .belowHeader)
                XCTAssertTrue(s.isRectangleShape)
            case .macAqua:
                XCTAssertEqual(s.leadingBadge,
                               .macAquaTrafficLights)
            case .m3Expressive:
                XCTAssertEqual(s.leadingBadge, .m3Pill)
            case .pspXmb:
                XCTAssertEqual(s.leadingBadge, .pspDot)
                XCTAssertEqual(s.borderWidth, 0.75)
                XCTAssertEqual(s.containerAlpha, 0.82, accuracy: 1e-9)
            case .liquidGlass:
                XCTAssertEqual(s.containerAlpha, 0, accuracy: 1e-9)
                XCTAssertNil(s.borderWidth)
            default:
                break
            }
        }
    }

    func testElevatedExactlyFivePacks() {
        let elevated = P.allNavChrome.filter {
            P.panelChromeStyle(navChrome: $0).elevatedChrome
        }
        XCTAssertEqual(elevated.count, 5)
    }

    func testShellChromeStateSafeAreaPadding() {
        var selected: DesignPackTab?
        let state = ShellChromeState(
            title: "Haven", subtitle: "Resident",
            balance: "L$1,000", selectedTab: .world,
            isWide: false, safeAreaTop: 47, safeAreaBottom: 34,
            onSelectTab: { selected = $0 },
            onOpenBalance: {}, onOpenMyProfile: {},
            onOpenAppearance: {}, onLogout: {}
        )
        XCTAssertEqual(state.headerTopPadding, 55, accuracy: 1e-9)
        XCTAssertEqual(state.dockBottomPadding, 42, accuracy: 1e-9)
        state.onSelectTab(.chat)
        XCTAssertEqual(selected, .chat)
        XCTAssertEqual(state.selectedTab, .world)
    }

    func testTeleportHistoryEntrySingleDefinition() {
        // Cycle 468 dedup: RadarParity's duplicate struct was
        // removed; the public Mcp contract serves both callers
        // with identical memberwise labels.
        let entry = TeleportHistoryEntry(
            regionName: "Haven", regionHandle: 100,
            x: 128, y: 128, z: 30, timestampMs: 1_700_000_000_000
        )
        var history = TeleportHistoryState()
        history.recordDeparture(entry)
        XCTAssertTrue(history.canGoBack)
        XCTAssertEqual(history.stepBack(current: nil), entry)
    }

    // Mirror cycle 1044: frame-owned outer border
    // (Android e9a43334).
    func testSurfaceCornerFrameTable1044() {
        XCTAssertEqual(SurfaceCornerFrame.allCases.count, 5)
        XCTAssertEqual(P.surfaceCornerFrame(navChrome: .stargateCommand),
                       .stargateTacticalFrame)
        XCTAssertEqual(P.surfaceCornerFrame(navChrome: .leftRail),
                       .artDecoSteppedFrame)
        XCTAssertEqual(P.surfaceCornerFrame(navChrome: .pipBoy),
                       .pipBoyBrackets)
        for chrome in P.allNavChrome
        where ![.stargateCommand, .leftRail, .pipBoy].contains(chrome) {
            XCTAssertEqual(P.surfaceCornerFrame(navChrome: chrome), .none)
        }
        XCTAssertTrue(SurfaceCornerFrame.stargateTacticalFrame.ownsOuterBorder)
        XCTAssertTrue(SurfaceCornerFrame.artDecoSteppedFrame.ownsOuterBorder)
        XCTAssertFalse(SurfaceCornerFrame.none.ownsOuterBorder)
        XCTAssertFalse(SurfaceCornerFrame.pipBoyBrackets.ownsOuterBorder)
        XCTAssertFalse(SurfaceCornerFrame.cyberpunkCornerTicks.ownsOuterBorder)
        let owners = P.allNavChrome.filter { P.frameOwnsOuterBorder(navChrome: $0) }
        XCTAssertEqual(Set(owners), [.stargateCommand, .leftRail])
    }

    func testChromeSurfaceBorderSuppression1044() {
        // Frame-owned packs drop the flat border (Art Deco is
        // the e9a43334 change; Stargate already did).
        XCTAssertNil(P.chromeSurfaceBorderWidth(navChrome: .stargateCommand,
                                                borderWidth: 1.25))
        XCTAssertNil(P.chromeSurfaceBorderWidth(navChrome: .leftRail,
                                                borderWidth: 1))
        // Pip-Boy brackets keep the flat border.
        XCTAssertEqual(P.chromeSurfaceBorderWidth(navChrome: .pipBoy,
                                                  borderWidth: 1), 1)
        XCTAssertEqual(P.chromeSurfaceBorderWidth(navChrome: .bottomDock,
                                                  borderWidth: 0.75), 0.75)
        XCTAssertNil(P.chromeSurfaceBorderWidth(navChrome: .bottomDock,
                                                borderWidth: nil))
        // Frosted shader perimeter suppresses on any pack.
        XCTAssertNil(P.chromeSurfaceBorderWidth(navChrome: .bottomDock,
                                                borderWidth: 1, frosted: true))
    }

    func testHudFrameBorderPolicy1044() {
        XCTAssertEqual(
            P.hudFrameBorderPolicy(navChrome: .stargateCommand,
                                   borderOverrideWidth: 2),
            HudFrameBorderPolicy(surfaceBorderWidth: nil,
                                 hasRimBorder: false, rimBorderWidth: 1))
        XCTAssertEqual(
            P.hudFrameBorderPolicy(navChrome: .leftRail,
                                   borderOverrideWidth: 2),
            HudFrameBorderPolicy(surfaceBorderWidth: 2,
                                 hasRimBorder: false, rimBorderWidth: 1))
        XCTAssertEqual(
            P.hudFrameBorderPolicy(navChrome: .leftRail,
                                   borderOverrideWidth: nil),
            HudFrameBorderPolicy(surfaceBorderWidth: nil,
                                 hasRimBorder: false, rimBorderWidth: 1))
        // Non-owning packs fall through to the other HUD rules.
        XCTAssertNil(P.hudFrameBorderPolicy(navChrome: .pipBoy,
                                            borderOverrideWidth: 2))
        XCTAssertNil(P.hudFrameBorderPolicy(navChrome: .bottomDock,
                                            borderOverrideWidth: 2))
    }

    func testStargateChevronStripHeightFloor1068() {
        typealias S = StargateChevronStripHeightPolicy
        XCTAssertEqual(S.minHeightPt, 10)
        // No / garbage intrinsic height: floor, not zero.
        XCTAssertEqual(S.resolvedHeightPt(intrinsicPt: nil), 10)
        XCTAssertEqual(S.resolvedHeightPt(intrinsicPt: 0), 10)
        XCTAssertEqual(S.resolvedHeightPt(intrinsicPt: -4), 10)
        XCTAssertEqual(S.resolvedHeightPt(intrinsicPt: .nan), 10)
        XCTAssertEqual(S.resolvedHeightPt(intrinsicPt: .infinity), 10)
        // At / below the floor stays at the floor.
        XCTAssertEqual(S.resolvedHeightPt(intrinsicPt: 6), 10)
        XCTAssertEqual(S.resolvedHeightPt(intrinsicPt: 10), 10)
        // Taller content (larger type) grows, never clipped
        // to an exact 10 (Android heightIn(min = 10.dp)).
        XCTAssertEqual(S.resolvedHeightPt(intrinsicPt: 14), 14)
        XCTAssertEqual(S.resolvedHeightPt(intrinsicPt: 27.5), 27.5)
    }

    // Mirror cycle 1121: Groups primary nav (Android 08bbf96e).
    func testGroupsPrimaryNavCatalog1121() {
        typealias G = GroupsPrimaryNavigationPolicy
        XCTAssertEqual(G.allItems.count, 13)
        XCTAssertEqual(G.allItems[3], .groups)
        XCTAssertEqual(PrimaryNavDestination.groups.label, "Groups")
        XCTAssertEqual(PrimaryNavDestination.groups.testTagKey, "groups")
        XCTAssertEqual(PrimaryNavDestination.friends.testTagKey, "people")
        XCTAssertFalse(PrimaryNavDestination.groups.isCompactPrimary)
        XCTAssertEqual(PrimaryNavDestination.groups.telemetryTabName, "PEOPLE")
        XCTAssertEqual(PrimaryNavDestination.groups.compatMoreSubscreen, "GROUPS")
        XCTAssertEqual(PrimaryNavDestination.groups.lcarsCode, "04-GRP")
        XCTAssertEqual(PrimaryNavDestination.more.lcarsCode, "13-SYS")
        XCTAssertEqual(Set(G.allItems.map { $0.lcarsCode }).count, 13)
    }

    func testGroupsCompactPinSwap1121() {
        typealias G = GroupsPrimaryNavigationPolicy
        XCTAssertEqual(G.wideRailItems,
                       [.chat, .friends, .map, .world, .more])
        XCTAssertEqual(G.compactItems,
                       [.chat, .friends, .map, .world, .more])
        XCTAssertEqual(G.compactSwappableSlots,
                       [.friends, .map, .chat])
        XCTAssertEqual(G.defaultGroupsSwapSlot, .map)
        // Default pin swaps Map out, bar stays exactly 5.
        XCTAssertEqual(G.resolveCompactItems(groupsReplacedSlot: .map),
                       [.chat, .friends, .groups, .world, .more])
        XCTAssertEqual(G.resolveCompactItems(groupsReplacedSlot: .friends),
                       [.chat, .groups, .map, .world, .more])
        // Nil / non-swappable / Groups itself fail closed.
        for slot in [nil, .groups, .world, .more, .radar] as [PrimaryNavDestination?] {
            XCTAssertEqual(G.resolveCompactItems(groupsReplacedSlot: slot),
                           G.compactItems)
        }
        // Persisted route strings: valid pin, garbage unpinned.
        XCTAssertEqual(G.resolveCompactItems(persistedSlotRoute: " MAP "),
                       G.resolveCompactItems(groupsReplacedSlot: .map))
        XCTAssertEqual(G.resolveCompactItems(persistedSlotRoute: ""),
                       G.compactItems)
        XCTAssertEqual(G.resolveCompactItems(persistedSlotRoute: "bogus"),
                       G.compactItems)
        XCTAssertEqual(G.resolveCompactItems(persistedSlotRoute: nil),
                       G.compactItems)
    }

    func testGroupsCompactSelectionAndRoutes1121() {
        typealias G = GroupsPrimaryNavigationPolicy
        // Unpinned Groups and other wide-only items land on More;
        // Radar lands on Friends while Friends is present.
        XCTAssertEqual(PrimaryNavDestination.groups.compactSelection(), .more)
        XCTAssertEqual(PrimaryNavDestination.radar.compactSelection(), .friends)
        XCTAssertEqual(PrimaryNavDestination.outfits.compactSelection(), .more)
        let pinned = G.resolveCompactItems(groupsReplacedSlot: .friends)
        XCTAssertEqual(PrimaryNavDestination.groups.compactSelection(in: pinned),
                       .groups)
        // Friends swapped out: Radar must not select a missing tab.
        XCTAssertEqual(PrimaryNavDestination.radar.compactSelection(in: pinned),
                       .more)
        XCTAssertEqual(G.fromRouteName(" groups "), .groups)
        XCTAssertEqual(G.fromRouteName("PEOPLE"), .friends)
        XCTAssertEqual(G.fromRouteName("mute_list"), .muteList)
        XCTAssertEqual(G.fromRouteName("L$"), .transactions)
        XCTAssertNil(G.fromRouteName(""))
        XCTAssertNil(G.fromRouteName("nope"))
    }
}

// MARK: - Capsule endcap inset (session 2039)

final class CapsuleEndcapInset2039Tests: XCTestCase {
    private typealias Policy = CapsuleEndcapInsetPolicy

    func testOnlyLiquidGlassAndOrbitalAreCapsule() {
        XCTAssertTrue(Policy.usesFrostedCapsuleCorners(
            navChrome: .liquidGlass))
        XCTAssertTrue(Policy.usesFrostedCapsuleCorners(
            navChrome: .orbitalHud))
        // Glass, but not capsule-cornered.
        for chrome in [NavChrome.frutigerAero, .macAqua,
                       .bottomDock, .pspXmb, .win95Classic] {
            XCTAssertFalse(
                Policy.usesFrostedCapsuleCorners(
                    navChrome: chrome), "\(chrome)")
        }
    }

    func testEndcapInsetAndroidVectors() {
        // v=0: full radius. v=2: r - sqrt(2(2r-2)) ceil.
        XCTAssertEqual(Policy.endcapHorizontalInsetPt(
            barHeightPt: 48), 24)
        XCTAssertEqual(Policy.endcapHorizontalInsetPt(
            barHeightPt: 48, verticalPaddingPt: 2), 15)
        XCTAssertEqual(Policy.endcapHorizontalInsetPt(
            barHeightPt: 52), 26)
        XCTAssertEqual(Policy.endcapHorizontalInsetPt(
            barHeightPt: 60, verticalPaddingPt: 2), 20)
        XCTAssertEqual(Policy.endcapHorizontalInsetPt(
            barHeightPt: 64, verticalPaddingPt: 2), 21)
        // At/past the centreline the arc is cleared.
        XCTAssertEqual(Policy.endcapHorizontalInsetPt(
            barHeightPt: 56, verticalPaddingPt: 28), 0)
        XCTAssertEqual(Policy.endcapHorizontalInsetPt(
            barHeightPt: 56, verticalPaddingPt: 99), 0)
    }

    func testEndcapInsetGarbageSanitised() {
        XCTAssertEqual(Policy.endcapHorizontalInsetPt(
            barHeightPt: 0), 0)
        XCTAssertEqual(Policy.endcapHorizontalInsetPt(
            barHeightPt: -48), 0)
        XCTAssertEqual(Policy.endcapHorizontalInsetPt(
            barHeightPt: .nan), 0)
        XCTAssertEqual(Policy.endcapHorizontalInsetPt(
            barHeightPt: 48, verticalPaddingPt: .nan), 24)
        XCTAssertEqual(Policy.endcapHorizontalInsetPt(
            barHeightPt: 48, verticalPaddingPt: -3), 24)
    }

    func testBarPaddingRouting() {
        // Capsule: clearance wins over a small base,
        // a larger base is never shrunk.
        XCTAssertEqual(Policy.barHorizontalPaddingPt(
            navChrome: .liquidGlass, basePaddingPt: 12,
            barHeightPt: 48), 24)
        XCTAssertEqual(Policy.barHorizontalPaddingPt(
            navChrome: .orbitalHud, basePaddingPt: 30,
            barHeightPt: 48), 30)
        XCTAssertEqual(Policy.barHorizontalPaddingPt(
            navChrome: .liquidGlass, basePaddingPt: 12,
            barHeightPt: 48, verticalPaddingPt: 2), 15)
        // Non-capsule packs retain base padding.
        for chrome in [NavChrome.bottomDock, .macAqua,
                       .win95Classic, .stargateCommand] {
            XCTAssertEqual(Policy.barHorizontalPaddingPt(
                navChrome: chrome, basePaddingPt: 12,
                barHeightPt: 48), 12, "\(chrome)")
        }
        XCTAssertEqual(Policy.barHorizontalPaddingPt(
            navChrome: .liquidGlass, basePaddingPt: .nan,
            barHeightPt: 48), 24)
    }
}

final class BrutalistCompactNavTab2048Tests: XCTestCase {
    private typealias Policy = BrutalistCompactNavTabPolicy

    func testEveryTabBorderedActiveAndInactive() {
        // Shipped Brutalist pack: 1 pt panel border present.
        for active in [true, false] {
            XCTAssertEqual(Policy.tabBorderWidthPt(
                active: active, panelBorderWidthPt: 1,
                layoutBorderWidthPt: 1), 1)
            // No panel border (borderWidth 0): the
            // borderStroke fallback still outlines at 1 pt.
            XCTAssertEqual(Policy.tabBorderWidthPt(
                active: active, panelBorderWidthPt: nil,
                layoutBorderWidthPt: 0), 1)
        }
        // A declared wider border flows through both arms.
        XCTAssertEqual(Policy.tabBorderWidthPt(
            active: true, panelBorderWidthPt: 2,
            layoutBorderWidthPt: 2), 2)
        XCTAssertEqual(Policy.tabBorderWidthPt(
            active: false, panelBorderWidthPt: nil,
            layoutBorderWidthPt: 2), 2)
        // Garbage never drops the outline.
        XCTAssertEqual(Policy.tabBorderWidthPt(
            active: false, panelBorderWidthPt: .nan,
            layoutBorderWidthPt: .nan), 1)
        XCTAssertEqual(Policy.ruleWidthPt(
            layoutBorderWidthPt: -3), 1)
    }

    func testAlignedTabSpacing() {
        // Same arrangement scrollable or not: quarter list
        // spacing clamped to 0...4.
        for scrollable in [true, false] {
            XCTAssertEqual(Policy.tabSpacingPt(
                listSpacingPt: 8, scrollable: scrollable), 2)
            XCTAssertEqual(Policy.tabSpacingPt(
                listSpacingPt: 32, scrollable: scrollable), 4)
            XCTAssertEqual(Policy.tabSpacingPt(
                listSpacingPt: 0, scrollable: scrollable), 0)
            XCTAssertEqual(Policy.tabSpacingPt(
                listSpacingPt: .nan, scrollable: scrollable), 0)
        }
    }

    func testContentPadding() {
        XCTAssertEqual(Policy.contentHorizontalPaddingPt(
            spacingUnitPt: 16, microSpacingPt: 2), 2)
        XCTAssertEqual(Policy.contentHorizontalPaddingPt(
            spacingUnitPt: 4, microSpacingPt: 2), 1)
        XCTAssertEqual(Policy.contentHorizontalPaddingPt(
            spacingUnitPt: .nan, microSpacingPt: 2), 0)
        XCTAssertEqual(Policy.contentHorizontalPaddingPt(
            spacingUnitPt: 16, microSpacingPt: -1), 0)
    }
}
