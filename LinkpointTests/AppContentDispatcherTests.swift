// AppContentDispatcherTests.swift — Mirror cycle 357 (STAGED, not landed)
//
// 20 XCTest cases pinning the iOS `activeContent` dispatcher
// (AppContentDispatcher.swift): the six-arm table, the wide
// rule, the shell-context builder, and the mount-input
// defaults. The view itself is not rendered here — no Xcode
// run on this VM (Apple proof pending); the pure statics are
// what these tests pin, and the vectors re-check the arm
// table against Android `Root.kt` independently.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class AppContentDispatcherTests: XCTestCase {
    // MARK: - Tab inventory (staged-353 DesignPackTab)

    func testTabCountIsTwelveWideAndSixCompact() {
        XCTAssertEqual(DesignPackTab.allCases.count, 12)
        XCTAssertEqual(DesignPackTab.wideRailTabs.count, 5)
        XCTAssertEqual(DesignPackTab.compactTabs.count, 5)
    }

    func testTabLabels() {
        XCTAssertEqual(DesignPackTab.chat.label, "Chat")
        XCTAssertEqual(DesignPackTab.people.label, "Friends")
        XCTAssertEqual(DesignPackTab.radar.label, "Radar")
        XCTAssertEqual(DesignPackTab.map.label, "Map")
        XCTAssertEqual(DesignPackTab.world.label, "3D View")
        XCTAssertEqual(DesignPackTab.inventory.label, "Inventory")
        XCTAssertEqual(DesignPackTab.outfits.label, "Outfits")
        XCTAssertEqual(DesignPackTab.objects.label, "Objects")
        XCTAssertEqual(DesignPackTab.parcel.label, "Parcel")
        XCTAssertEqual(DesignPackTab.transactions.label, "Transactions")
        XCTAssertEqual(DesignPackTab.muteList.label, "Mute List")
        XCTAssertEqual(DesignPackTab.more.label, "More")
    }

    func testTabSystemImagesNonEmpty() {
        for tab in DesignPackTab.allCases {
            XCTAssertFalse(tab.systemImage.isEmpty, "\(tab) has no SF Symbol")
        }
        XCTAssertEqual(DesignPackTab.radar.systemImage, "antenna.radiowaves.left.and.right")
        XCTAssertEqual(DesignPackTab.more.systemImage, "ellipsis")
    }

    // MARK: - Arm table (Android Root.kt:261-280)

    func testScreenKindChat() {
        XCTAssertEqual(AppContentDispatcher.screenKind(for: .chat), .chat)
    }

    func testScreenKindPeople() {
        XCTAssertEqual(AppContentDispatcher.screenKind(for: .people), .people)
    }

    func testScreenKindRadar() {
        XCTAssertEqual(AppContentDispatcher.screenKind(for: .radar), .radar)
    }

    func testScreenKindMap() {
        XCTAssertEqual(AppContentDispatcher.screenKind(for: .map), .map)
    }

    func testScreenKindWorld() {
        XCTAssertEqual(AppContentDispatcher.screenKind(for: .world), .world)
    }

    func testScreenKindWideRailDestinations() {
        XCTAssertEqual(AppContentDispatcher.screenKind(for: .inventory), .inventory)
        XCTAssertEqual(AppContentDispatcher.screenKind(for: .outfits), .outfits)
        XCTAssertEqual(AppContentDispatcher.screenKind(for: .objects), .objects)
        XCTAssertEqual(AppContentDispatcher.screenKind(for: .parcel), .parcel)
        XCTAssertEqual(AppContentDispatcher.screenKind(for: .transactions), .transactions)
        XCTAssertEqual(AppContentDispatcher.screenKind(for: .muteList), .muteList)
    }

    func testScreenKindMore() {
        XCTAssertEqual(AppContentDispatcher.screenKind(for: .more), .more)
    }

    func testScreenKindCoversEveryTab() {
        // Every tab maps to exactly one arm — no tab falls
        // through, no arm is unreachable.
        let kinds = DesignPackTab.allCases.map { AppContentDispatcher.screenKind(for: $0) }
        XCTAssertEqual(kinds.count, 12)
        XCTAssertEqual(Set(kinds).count, 12)
    }

    // MARK: - Wide rule (Android Root.kt:302, maxWidth >= 680.dp)

    func testIsWideAtThreshold() {
        XCTAssertFalse(AppContentDispatcher.isWide(width: 679))
        XCTAssertFalse(AppContentDispatcher.isWide(width: 679.9))
        XCTAssertTrue(AppContentDispatcher.isWide(width: 680))
        XCTAssertTrue(AppContentDispatcher.isWide(width: 681))
        XCTAssertFalse(AppContentDispatcher.isWide(width: 0))
    }

    func testWideThresholdMatchesShellDispatch() {
        XCTAssertEqual(DesignPackShellDispatch.wideWidthThreshold, 680)
        XCTAssertTrue(AppContentDispatcher.isWide(width: DesignPackShellDispatch.wideWidthThreshold))
        XCTAssertFalse(AppContentDispatcher.isWide(width: DesignPackShellDispatch.wideWidthThreshold - 0.1))
    }

    // MARK: - Shell framing (D-MOUNT-4: legacy chromes bare)

    func testShellKindNilForLegacyChrome() {
        // Legacy chromes render the content bare until their
        // shells are ported — the dispatcher must not force a
        // design-pack shell onto them.
        XCTAssertNil(DesignPackShellDispatch.shellKind(for: .lcarsSplitFrame))
        XCTAssertNil(DesignPackShellDispatch.shellKind(for: .orbitalHud))
        XCTAssertNil(DesignPackShellDispatch.shellKind(for: .leftRail))
        XCTAssertNil(DesignPackShellDispatch.shellKind(for: .bottomTerminal))
        XCTAssertNil(DesignPackShellDispatch.shellKind(for: .bottomEditorial))
    }

    func testShellKindNonNilForFourPacks() {
        XCTAssertEqual(DesignPackShellDispatch.shellKind(for: .pipBoy), .pipBoy)
        XCTAssertEqual(DesignPackShellDispatch.shellKind(for: .stargateCommand), .stargateCommand)
        XCTAssertEqual(DesignPackShellDispatch.shellKind(for: .liquidGlass), .liquidGlass)
        XCTAssertEqual(DesignPackShellDispatch.shellKind(for: .m3Expressive), .m3Expressive)
    }

    // MARK: - Shell-context builder

    private func shellInputs() -> AppContentShellInputs {
        AppContentShellInputs(title: "Title", subtitle: "Sub", balance: "L$1,000")
    }

    func testMakeShellContextPassesDispatcherFacts() {
        let context = AppContentDispatcher.makeShellContext(
            shell: shellInputs(),
            selectedTab: .radar,
            isWide: true,
            presenceStatus: .away
        )
        XCTAssertEqual(context.selectedTab, .radar)
        XCTAssertTrue(context.isWide)
        XCTAssertEqual(context.presenceStatus, .away)
        XCTAssertEqual(context.title, "Title")
        XCTAssertEqual(context.subtitle, "Sub")
        XCTAssertEqual(context.balance, "L$1,000")
    }

    func testMakeShellContextHonestDefaults() {
        // Presence has NO default anywhere in the chain; the
        // rest default to the honest "unknown" values (D353-9).
        let context = AppContentDispatcher.makeShellContext(
            shell: shellInputs(),
            selectedTab: .chat,
            isWide: false,
            presenceStatus: .online
        )
        XCTAssertFalse(context.isWide)
        XCTAssertFalse(context.canGoBack)
        XCTAssertFalse(context.canGoForward)
        XCTAssertEqual(context.savedAccountCount, 0)
        XCTAssertEqual(context.accountLabel, "Resident")
        XCTAssertEqual(context.gridLabel, "—")
    }

    func testMakeShellContextOnSelectTabDefaultIsNoop() {
        // The default callback must not crash and must not
        // switch anything on its own — the view supplies the
        // real switch.
        let context = AppContentDispatcher.makeShellContext(
            shell: shellInputs(),
            selectedTab: .chat,
            isWide: false,
            presenceStatus: .busy
        )
        context.onSelectTab(.more)
    }

    // MARK: - Mount inputs

    func testRadarMountInputsDefaults() {
        let inputs = RadarMountInputs()
        XCTAssertEqual(inputs.yawDegrees, 0)
        XCTAssertEqual(inputs.selfPoint, CGPoint(x: 0.5, y: 0.5))
        XCTAssertFalse(inputs.showMapBackdrop)
    }

    func testMoreMountInputsCarriesPresence() {
        let inputs = MoreMountInputs(accountLabel: "Resident (Agni)", presenceStatus: .busy)
        XCTAssertEqual(inputs.accountLabel, "Resident (Agni)")
        XCTAssertEqual(inputs.presenceStatus, .busy)
        XCTAssertEqual(inputs.presenceStatus.label, "Busy (Do Not Disturb)")
    }

    func testShellInputsDefaults() {
        let inputs = AppContentShellInputs(title: "T", subtitle: "S", balance: "L$0")
        XCTAssertFalse(inputs.canGoBack)
        XCTAssertFalse(inputs.canGoForward)
        XCTAssertEqual(inputs.savedAccountCount, 0)
        XCTAssertEqual(inputs.accountLabel, "Resident")
        XCTAssertEqual(inputs.gridLabel, "—")
        XCTAssertFalse(inputs.isKeyboardVisible)
    }

    func testFormattedBalanceNeverInventsValue() {
        XCTAssertEqual(AppContentDispatcher.formattedBalance(nil), "L$ —")
        XCTAssertEqual(AppContentDispatcher.formattedBalance(0), "L$ 0")
        XCTAssertEqual(AppContentDispatcher.formattedBalance(1250), "L$ 1250")
    }

    func testHeaderTitleFallsBackToLinkpoint() {
        XCTAssertEqual(AppContentDispatcher.headerTitle(regionName: nil), "Linkpoint")
        XCTAssertEqual(AppContentDispatcher.headerTitle(regionName: ""), "Linkpoint")
        XCTAssertEqual(AppContentDispatcher.headerTitle(regionName: "   "), "Linkpoint")
        XCTAssertEqual(AppContentDispatcher.headerTitle(regionName: "Welcome Island"), "Welcome Island")
    }

    // MARK: - Keyboard visibility

    func testKeyboardVisibilityTransitions() {
        XCTAssertTrue(
            AppContentDispatcher.nextKeyboardVisibility(current: false, event: .willShow)
        )
        XCTAssertTrue(
            AppContentDispatcher.nextKeyboardVisibility(current: true, event: .willShow)
        )
        XCTAssertFalse(
            AppContentDispatcher.nextKeyboardVisibility(current: true, event: .willHide)
        )
        XCTAssertFalse(
            AppContentDispatcher.nextKeyboardVisibility(current: false, event: .willHide)
        )
        XCTAssertFalse(
            AppContentDispatcher.nextKeyboardVisibility(current: true, event: .hostDidDisappear)
        )
        XCTAssertFalse(
            AppContentDispatcher.nextKeyboardVisibility(current: false, event: .hostDidDisappear)
        )
    }

    func testMakeShellContextPropagatesKeyboardVisibility() {
        var visibleInputs = shellInputs()
        visibleInputs.isKeyboardVisible = true
        let visibleContext = AppContentDispatcher.makeShellContext(
            shell: visibleInputs,
            selectedTab: .chat,
            isWide: false,
            presenceStatus: .online
        )
        XCTAssertTrue(visibleContext.isKeyboardVisible)

        var hiddenInputs = shellInputs()
        hiddenInputs.isKeyboardVisible = false
        let hiddenContext = AppContentDispatcher.makeShellContext(
            shell: hiddenInputs,
            selectedTab: .chat,
            isWide: false,
            presenceStatus: .online
        )
        XCTAssertFalse(hiddenContext.isKeyboardVisible)
    }

    func testSessionShellHostObservesKeyboardVisibility() throws {
        let sourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Linkpoint", isDirectory: true)
            .appendingPathComponent("LinkpointApp.swift")
        let source = try String(contentsOf: sourceURL, encoding: .utf8)

        let hostStart = try XCTUnwrap(source.range(of: "struct SessionShellHost: View"))
        let hostTail = String(source[hostStart.lowerBound...])
        XCTAssertTrue(
            hostTail.contains("@State private var isKeyboardVisible = false"),
            "SessionShellHost must track keyboard visibility in @State"
        )
        XCTAssertTrue(
            hostTail.contains("isKeyboardVisible: isKeyboardVisible,"),
            "SessionShellHost.shellInputs must pass isKeyboardVisible state"
        )
        XCTAssertFalse(
            hostTail.contains("isKeyboardVisible: false,"),
            "SessionShellHost.shellInputs must not hardcode isKeyboardVisible: false"
        )
        XCTAssertTrue(
            source.contains("UIResponder.keyboardWillShowNotification"),
            "LinkpointApp.swift must observe UIResponder.keyboardWillShowNotification"
        )
        XCTAssertTrue(
            source.contains("UIResponder.keyboardWillHideNotification"),
            "LinkpointApp.swift must observe UIResponder.keyboardWillHideNotification"
        )
        XCTAssertTrue(
            hostTail.contains("event: .hostDidDisappear"),
            "SessionShellHost must reset keyboard visibility on disappear"
        )
    }
}

final class DeclutterSlice5HeaderCollapseTests: XCTestCase {
    func testCollapseBelow840IndependentOfWide() {
        // 680-839 is wide for split layout yet collapsed
        // for header actions (Android c383a0f6).
        XCTAssertTrue(AppContentDispatcher.isWide(width: 720))
        XCTAssertTrue(AppContentDispatcher
            .collapseSecondaryHeaderActions(
                width: 720, textScale: 1.0
            ))
        XCTAssertTrue(AppContentDispatcher
            .collapseSecondaryHeaderActions(
                width: 839, textScale: 1.0
            ))
        XCTAssertFalse(AppContentDispatcher
            .collapseSecondaryHeaderActions(
                width: 840, textScale: 1.0
            ))
        XCTAssertFalse(AppContentDispatcher
            .collapseSecondaryHeaderActions(
                width: 1280, textScale: 1.15
            ))
        XCTAssertTrue(AppContentDispatcher
            .collapseSecondaryHeaderActions(
                width: 840, textScale: 2.0
            ))
    }
}
