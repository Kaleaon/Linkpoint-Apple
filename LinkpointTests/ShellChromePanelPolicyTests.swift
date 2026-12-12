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
}
