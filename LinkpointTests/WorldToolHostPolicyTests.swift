// Mirror cycle 534 (iOS): world-tool docked/modal host split
// contract. UNVERIFIED-ON-APPLE.

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class WorldToolHostPolicyTests: XCTestCase {
    typealias P = WorldToolHostPolicy

    func testClassificationAccountsForEveryTool() {
        let docked: Set<WorldTool> = [
            .bodyShape, .phototools, .eepEditor, .poser, .buildStudio, .animationExplorer,
        ]
        let modal: Set<WorldTool> = [
            .toolsMenu, .quickPrefs, .ao, .voiceMixer,
            .rlvaAudit, .lovenseControl, .avatarHealth,
        ]
        XCTAssertEqual(WorldTool.none.presentationMode, .none)
        for tool in docked {
            XCTAssertEqual(tool.presentationMode, .dockedViewport, "\(tool)")
        }
        for tool in modal {
            XCTAssertEqual(tool.presentationMode, .modalSheet, "\(tool)")
        }
        XCTAssertEqual(
            WorldTool.allCases.count, 1 + docked.count + modal.count
        )
    }

    func testDockedHostIsNonModalAndHidesChat() {
        let r = P.resolve(tool: .phototools, context: .init())
        XCTAssertEqual(r.host, .dockedViewport)
        XCTAssertNil(r.suspension)
        XCTAssertFalse(r.scrimShown)
        XCTAssertTrue(r.viewportTouchPassesThrough)
        XCTAssertFalse(r.chatBarShown)
    }

    func testModalHostShowsScrimAndBlocksViewport() {
        let r = P.resolve(tool: .quickPrefs, context: .init())
        XCTAssertEqual(r.host, .modalSheet)
        XCTAssertTrue(r.scrimShown)
        XCTAssertFalse(r.viewportTouchPassesThrough)
        XCTAssertTrue(r.chatBarShown)
    }

    func testNoToolHostsNothingAndKeepsChat() {
        let r = P.resolve(tool: .none, context: .init())
        XCTAssertEqual(r.host, .none)
        XCTAssertNil(r.suspension)
        XCTAssertTrue(r.chatBarShown)
    }

    func testSuspensionsRetainToolButPauseHosting() {
        var ctx = WorldToolHostContext()
        ctx.zenMode = true
        var r = P.resolve(tool: .poser, context: ctx)
        XCTAssertEqual(r.host, .none)
        XCTAssertEqual(r.suspension, .zenMode)

        ctx = WorldToolHostContext()
        ctx.pickPresent = true
        r = P.resolve(tool: .toolsMenu, context: ctx)
        XCTAssertEqual(r.host, .none)
        XCTAssertEqual(r.suspension, .pickPresent)

        ctx = WorldToolHostContext()
        ctx.snapshotPreview = true
        r = P.resolve(tool: .bodyShape, context: ctx)
        XCTAssertEqual(r.host, .none)
        XCTAssertEqual(r.suspension, .snapshotPreview)
    }

    func testSuspendedDockDoesNotHideChatBar() {
        // Origin defect 1: chat hid on presentationMode alone.
        var ctx = WorldToolHostContext()
        ctx.pickPresent = true
        let r = P.resolve(tool: .buildStudio, context: ctx)
        XCTAssertEqual(r.host, .none)
        XCTAssertTrue(r.chatBarShown)
    }

    func testSplitCockpitVoiceMixerPresentsNoEmptySheet() {
        var ctx = WorldToolHostContext()
        ctx.splitCockpitDocked = true
        let r = P.resolve(tool: .voiceMixer, context: ctx)
        XCTAssertEqual(r.host, .none)
        XCTAssertEqual(r.suspension, .splitCockpitOwnsVoice)
        // Other modal tools are unaffected by the split cockpit.
        let other = P.resolve(tool: .ao, context: ctx)
        XCTAssertEqual(other.host, .modalSheet)
    }

    func testTransitionReplacesHostWithoutStacking() {
        let r = P.resolveTransition(
            from: .phototools, to: .toolsMenu, context: .init()
        )
        XCTAssertEqual(r.host, .modalSheet)
        let closed = P.resolveTransition(
            from: .phototools, to: .none, context: .init()
        )
        XCTAssertEqual(closed.host, .none)
        XCTAssertTrue(closed.chatBarShown)
    }

    func testDockMaxHeightViewportRelative() {
        XCTAssertEqual(
            P.dockMaxHeight(viewportHeight: 800), 448, accuracy: 0.001
        )
        // Short viewport: 240 floor applies while it fits.
        XCTAssertEqual(
            P.dockMaxHeight(viewportHeight: 360), 240, accuracy: 0.001
        )
    }

    func testDockMaxHeightNeverExceedsAvailable() {
        // Origin defect 2: max(0.56H, 240) overflowed short
        // landscape and ignored keyboard/safe area.
        XCTAssertEqual(
            P.dockMaxHeight(viewportHeight: 200), 200, accuracy: 0.001
        )
        XCTAssertEqual(
            P.dockMaxHeight(
                viewportHeight: 800, safeAreaBottom: 34,
                keyboardHeight: 400
            ),
            366, accuracy: 0.001
        )
        XCTAssertEqual(P.dockMaxHeight(viewportHeight: 0), 0)
        XCTAssertEqual(
            P.dockMaxHeight(viewportHeight: 800, keyboardHeight: 900), 0
        )
    }

    func testDockWidthCappedAndPadded() {
        XCTAssertEqual(P.dockWidth(viewportWidth: 390), 366, accuracy: 0.001)
        XCTAssertEqual(P.dockWidth(viewportWidth: 1024), 560, accuracy: 0.001)
        XCTAssertEqual(P.dockWidth(viewportWidth: 0), 0)
    }

    func testSystemDialogMaxHeight() {
        XCTAssertEqual(
            P.systemDialogMaxHeight(windowHeight: 800), 520, accuracy: 0.001
        )
        XCTAssertEqual(
            P.systemDialogMaxHeight(windowHeight: 300), 240, accuracy: 0.001
        )
        XCTAssertEqual(
            P.systemDialogMaxHeight(windowHeight: 200), 200, accuracy: 0.001
        )
        XCTAssertEqual(
            P.systemDialogMaxHeight(windowHeight: 0), 480, accuracy: 0.001
        )
        XCTAssertEqual(
            P.systemDialogMaxHeight(
                windowHeight: 800, keyboardHeight: 500
            ),
            300, accuracy: 0.001
        )
    }

    func testEmbeddedChromeIsFlatButRetainsHeader() {
        let c = WorldToolChrome.resolve(
            embeddedInSheet: true, standaloneOuterPadding: 16
        )
        XCTAssertFalse(c.outerSurface)
        XCTAssertFalse(c.outerBorder)
        XCTAssertFalse(c.outerShadow)
        XCTAssertEqual(c.outerPadding, 0)
        XCTAssertTrue(c.headerShown)
        XCTAssertTrue(c.paneTitleRetained)
        XCTAssertTrue(c.headerFocusRetained)
        XCTAssertTrue(c.scrollableBody)
        XCTAssertTrue(c.hostBoundedBody)
        XCTAssertFalse(c.panelDragPillShown)
    }

    func testStandaloneChromeKeepsSurfaceAndBoundedBody() {
        let c = WorldToolChrome.resolve(
            embeddedInSheet: false, standaloneOuterPadding: 16
        )
        XCTAssertTrue(c.outerSurface)
        XCTAssertEqual(c.outerPadding, 16)
        // Origin defect 5: standalone bodies stay host-bounded.
        XCTAssertTrue(c.scrollableBody)
        XCTAssertTrue(c.hostBoundedBody)
    }

    func testCloseLabelOverrideAndFallback() {
        XCTAssertEqual(
            WorldToolChrome.closeLabel(title: "Poser", override: nil),
            "Close Poser"
        )
        XCTAssertEqual(
            WorldToolChrome.closeLabel(
                title: "Body Shape", override: "Close sheet"
            ),
            "Close sheet"
        )
        XCTAssertEqual(
            WorldToolChrome.closeLabel(title: "Poser", override: "  "),
            "Close Poser"
        )
    }

    func testEveryInsetSurfaceAvoidsKeyboardAndSafeArea() {
        XCTAssertEqual(WorldToolInsetSurface.allCases.count, 5)
        for surface in WorldToolInsetSurface.allCases {
            XCTAssertTrue(surface.requiresKeyboardAvoidance, "\(surface)")
            XCTAssertTrue(surface.requiresBottomSafeArea, "\(surface)")
        }
    }

    func testCollapseContractForEveryDockedTool() {
        // Origin defect 4: EEP had no toggle; all docked do here.
        for tool in WorldTool.allCases
            where tool.presentationMode == .dockedViewport {
            let expanded = WorldToolCollapse.resolve(
                tool: tool, collapsed: false
            )
            XCTAssertEqual(expanded?.bodyShown, true, "\(tool)")
            XCTAssertEqual(
                expanded?.toggleLabel, "Collapse tool panel", "\(tool)"
            )
            let collapsed = WorldToolCollapse.resolve(
                tool: tool, collapsed: true
            )
            XCTAssertEqual(collapsed?.bodyShown, false, "\(tool)")
            XCTAssertEqual(collapsed?.headerShown, true, "\(tool)")
            XCTAssertEqual(
                collapsed?.toggleLabel, "Expand tool panel", "\(tool)"
            )
            XCTAssertGreaterThanOrEqual(
                collapsed?.toggleMinTarget ?? 0, 44, "\(tool)"
            )
            XCTAssertEqual(
                collapsed?.dragPillAccessibilityHidden, true, "\(tool)"
            )
        }
        XCTAssertNil(
            WorldToolCollapse.resolve(tool: .toolsMenu, collapsed: false)
        )
        XCTAssertNil(
            WorldToolCollapse.resolve(tool: .none, collapsed: false)
        )
    }

    func testCollapseStorageKeysArePerTool() {
        let keys = WorldTool.allCases.map(\.collapseStorageKey)
        XCTAssertEqual(Set(keys).count, keys.count)
    }
}
