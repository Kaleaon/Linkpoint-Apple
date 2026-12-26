// Mirror cycle 1092 iOS tests — transient viewport clamping vs
// canonical floater rects (Android 1bd79f81, translated to iOS
// rotation / Split View / Stage Manager parameters).
// UNVERIFIED-ON-APPLE (no Xcode here).
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class FloaterViewportCanonicalTests: XCTestCase {
    private func makeWindow(
        saved: inout [LpLayoutState]
    ) -> DockedSessionWindow {
        let vp = LpViewport(widthPx: 1440, heightPx: 900)
        return DockedSessionWindow(
            initialState: LpLayoutModel.defaultState(
                "polished", viewport: vp
            ),
            panelBuilders: [:],
            onStateChange: { saved.append($0) }
        )
    }

    func testShrinkExpandRestoresCanonicalWithZeroSaves() {
        var saved: [LpLayoutState] = []
        let window = makeWindow(saved: &saved)
        let canonical = LpRect(
            xDp: 900, yDp: 420, widthDp: 460, heightDp: 380
        )
        window.floatPanel("inventory", rect: canonical)
        XCTAssertEqual(
            window.state.panels["inventory"]?.floatRectDp, canonical
        )
        let savesAfterFloat = saved.count
        window.updateViewport(LpViewport(widthPx: 412, heightPx: 915))
        let shrunk = window.state.panels["inventory"]?.floatRectDp
        XCTAssertNotNil(shrunk)
        XCTAssertLessThanOrEqual(
            (shrunk?.xDp ?? 0) + (shrunk?.widthDp ?? 0), 412
        )
        XCTAssertEqual(saved.count, savesAfterFloat)
        window.updateViewport(LpViewport(widthPx: 1440, heightPx: 900))
        XCTAssertEqual(
            window.state.panels["inventory"]?.floatRectDp, canonical
        )
        XCTAssertEqual(saved.count, savesAfterFloat)
    }

    func testGestureWhileShrunkPersistsCanonicalNotClamp() {
        var saved: [LpLayoutState] = []
        let window = makeWindow(saved: &saved)
        let canonical = LpRect(
            xDp: 900, yDp: 420, widthDp: 440, heightDp: 360
        )
        window.floatPanel("inventory", rect: canonical)
        window.updateViewport(LpViewport(widthPx: 412, heightPx: 915))
        window.toggleZen()
        XCTAssertEqual(
            saved.last?.panels["inventory"]?.floatRectDp, canonical
        )
        XCTAssertEqual(saved.last?.viewport.widthPx, 1440)
        XCTAssertEqual(saved.last?.viewport.heightPx, 900)
    }

    func testExplicitMoveWhileShrunkBecomesCanonical() {
        var saved: [LpLayoutState] = []
        let window = makeWindow(saved: &saved)
        window.floatPanel(
            "inventory",
            rect: LpRect(xDp: 900, yDp: 420, widthDp: 440, heightDp: 360)
        )
        window.updateViewport(LpViewport(widthPx: 412, heightPx: 915))
        let edited = LpRect(xDp: 24, yDp: 48, widthDp: 300, heightDp: 260)
        window.floatPanel("inventory", rect: edited)
        XCTAssertEqual(
            saved.last?.panels["inventory"]?.floatRectDp, edited
        )
        window.updateViewport(LpViewport(widthPx: 1440, heightPx: 900))
        XCTAssertEqual(
            window.state.panels["inventory"]?.floatRectDp, edited
        )
    }

    func testDockingDiscardsCanonicalRect() {
        var saved: [LpLayoutState] = []
        let window = makeWindow(saved: &saved)
        window.floatPanel(
            "inventory",
            rect: LpRect(xDp: 900, yDp: 420, widthDp: 440, heightDp: 360)
        )
        window.updateViewport(LpViewport(widthPx: 412, heightPx: 915))
        window.dockPanel("inventory", slot: .right)
        XCTAssertNil(saved.last?.panels["inventory"]?.floatRectDp)
        window.updateViewport(LpViewport(widthPx: 1440, heightPx: 900))
        XCTAssertNil(window.state.panels["inventory"]?.floatRectDp)
    }
}
