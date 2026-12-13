// Mirror cycle 528 (iOS): behaviour tests for PR #347 measured
// HUD slots. UNVERIFIED-ON-APPLE: no Xcode on this VM.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class HudMeasuredSlotPolicyTests: XCTestCase {
    func testThresholds() {
        XCTAssertTrue(HudMeasuredSlot.isCompactPhone(viewportWidth: 599))
        XCTAssertFalse(HudMeasuredSlot.isCompactPhone(viewportWidth: 600))
        XCTAssertTrue(HudMeasuredSlot.usesNarrowActionRows(viewportWidth: 429))
        XCTAssertFalse(HudMeasuredSlot.usesNarrowActionRows(viewportWidth: 430))
        XCTAssertTrue(HudMeasuredSlot.usesCompactMinimap(viewportWidth: 419))
        XCTAssertFalse(HudMeasuredSlot.usesCompactChatBar(viewportWidth: 420))
    }

    func testTopStartEndPaddingFloorsAndMeasures() {
        XCTAssertEqual(HudMeasuredSlot.topStartEndPadding(measuredTopEndWidth: 0), 64)
        XCTAssertEqual(HudMeasuredSlot.topStartEndPadding(measuredTopEndWidth: 168), 176)
        XCTAssertEqual(HudMeasuredSlot.topStartEndPadding(measuredTopEndWidth: .nan), 64)
    }

    func testMinimapSizeCompactVsStandard() {
        let compact = HudMeasuredSlot.minimapSize(viewportWidth: 390)
        XCTAssertEqual(compact.width, 168); XCTAssertEqual(compact.canvas, 140)
        let wide = HudMeasuredSlot.minimapSize(viewportWidth: 768)
        XCTAssertEqual(wide.width, 196); XCTAssertEqual(wide.canvas, 160)
    }

    func testMinimapBannerOffsetOnlyCompactActive() {
        XCTAssertEqual(HudMeasuredSlot.minimapTopClearance(
            hudTopClearance: 66, measuredBannerHeight: 56,
            isCompactPhone: true, bannerActive: true
        ), 130)
        XCTAssertEqual(HudMeasuredSlot.minimapTopClearance(
            hudTopClearance: 66, measuredBannerHeight: 10,
            isCompactPhone: true, bannerActive: true
        ), 122)
        XCTAssertEqual(HudMeasuredSlot.minimapTopClearance(
            hudTopClearance: 66, measuredBannerHeight: 56,
            isCompactPhone: false, bannerActive: true
        ), 66)
        XCTAssertEqual(HudMeasuredSlot.minimapTopClearance(
            hudTopClearance: 66, measuredBannerHeight: 56,
            isCompactPhone: true, bannerActive: false
        ), 66)
    }

    func testBottomCenterBandAboveClusters() {
        XCTAssertEqual(HudMeasuredSlot.bottomCenterBandBottomPadding(
            hudBottomClearance: 70, measuredMovementPadHeight: 168,
            measuredActionClusterHeight: 102, isCompactPhone: true,
            bottomClustersVisible: true
        ), 246)
        XCTAssertEqual(HudMeasuredSlot.bottomCenterBandBottomPadding(
            hudBottomClearance: 70, measuredMovementPadHeight: 168,
            measuredActionClusterHeight: 102, isCompactPhone: false,
            bottomClustersVisible: true
        ), 70)
    }

    func testCompactChatInputWidth360() {
        XCTAssertEqual(HudMeasuredSlot.chatBarInputWidth(viewportWidth: 360), 182)
        XCTAssertGreaterThanOrEqual(
            HudMeasuredSlot.chatBarInputWidth(viewportWidth: 360), 180
        )
        XCTAssertEqual(HudMeasuredSlot.chatBarInputWidth(viewportWidth: 390), 212)
        XCTAssertEqual(HudMeasuredSlot.chatBarInputWidth(viewportWidth: 100), 0)
    }

    func testTopSolverNoOverlapPhoneViewports() throws {
        for (w, h) in [(360.0, 780.0), (390.0, 844.0), (412.0, 915.0)] {
            let g = HudMeasuredSlotLayout.solveTopSlots(
                viewportWidth: w, viewportHeight: h,
                mcpKillSwitchVisible: true, bannerActive: true,
                minimapVisible: true
            )
            let start = try XCTUnwrap(g.topStartBounds)
            let banner = try XCTUnwrap(g.bannerBounds)
            let minimap = try XCTUnwrap(g.minimapBounds)
            XCTAssertFalse(start.overlaps(g.topEndBounds))
            XCTAssertEqual(start.horizontalGap(to: g.topEndBounds), 8, accuracy: 0.001)
            XCTAssertFalse(banner.overlaps(minimap))
            XCTAssertEqual(banner.verticalGap(to: minimap), 8, accuracy: 0.001)
            XCTAssertEqual(minimap.width, 168)
        }
    }

    func testTopSolverZenAndSafeArea() {
        let g = HudMeasuredSlotLayout.solveTopSlots(
            viewportWidth: 390, viewportHeight: 844, safeAreaTop: 47,
            zenMode: true, minimapVisible: true
        )
        XCTAssertNil(g.topStartBounds)
        XCTAssertNil(g.minimapBounds)
        XCTAssertEqual(g.topEndBounds.top, 55)
        XCTAssertEqual(g.topEndBounds.width, 160)
    }

    func testBottomSolverPlacementsAndStandBand() throws {
        for placement in ThumbstickPlacement.allCases {
            let g = HudMeasuredSlotLayout.solveBottomSlots(
                viewportWidth: 390, viewportHeight: 844,
                placement: placement, isSeated: true, hasWornHud: true
            )
            XCTAssertTrue(g.compactActionRows)
            XCTAssertFalse(g.movementPadBounds.overlaps(g.actionClusterBounds))
            let stand = try XCTUnwrap(g.standButtonBounds)
            XCTAssertFalse(stand.overlaps(g.movementPadBounds))
            XCTAssertFalse(stand.overlaps(g.actionClusterBounds))
            XCTAssertFalse(stand.overlaps(try XCTUnwrap(g.chatBarBounds)))
            XCTAssertEqual(stand.height, 48)
        }
        let right = HudMeasuredSlotLayout.solveBottomSlots(
            viewportWidth: 390, viewportHeight: 844, placement: .right
        )
        XCTAssertGreaterThan(right.movementPadBounds.left,
                             right.actionClusterBounds.left)
    }

    func testBottomSolverDpadAndAutoHide() {
        let dpad = HudMeasuredSlotLayout.solveBottomSlots(
            viewportWidth: 412, viewportHeight: 915, useDpad: true
        )
        XCTAssertEqual(dpad.movementPadBounds.width, 152)
        XCTAssertEqual(dpad.movementPadBounds.height, 208)
        let hidden = HudMeasuredSlotLayout.solveBottomSlots(
            viewportWidth: 390, viewportHeight: 844,
            placement: .autoHide, movementPadRevealed: false
        )
        XCTAssertEqual(hidden.movementPadBounds.width, 48)
    }

    func testBottomSafeAreaAndWideRows() throws {
        let g = HudMeasuredSlotLayout.solveBottomSlots(
            viewportWidth: 768, viewportHeight: 1024, safeAreaBottom: 20
        )
        XCTAssertFalse(g.compactActionRows)
        XCTAssertEqual(try XCTUnwrap(g.chatBarBounds).bottom, 998)
        XCTAssertEqual(g.movementPadBounds.bottom, 1024 - 90)
    }

    func testDegenerateInputsStayInsideViewport() {
        let top = HudMeasuredSlotLayout.solveTopSlots(
            viewportWidth: 120, viewportHeight: 200,
            mcpKillSwitchVisible: true, bannerActive: true,
            minimapVisible: true
        )
        for rect in [top.topStartBounds, top.bannerBounds, top.minimapBounds]
            .compactMap({ $0 }) + [top.topEndBounds] {
            XCTAssertGreaterThanOrEqual(rect.left, 0)
            XCTAssertLessThanOrEqual(rect.right, 120)
            XCTAssertLessThanOrEqual(rect.left, rect.right)
        }
        let bottom = HudMeasuredSlotLayout.solveBottomSlots(
            viewportWidth: .nan, viewportHeight: -10, isSeated: true
        )
        XCTAssertEqual(bottom.movementPadBounds.width, 0)
        XCTAssertEqual(HudMeasuredSlot.chatBarInputWidth(viewportWidth: .infinity), 0)
    }
}
