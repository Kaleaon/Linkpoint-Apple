// Mirror cycle 484 (iOS): behaviour tests for the PR #278
// slot-managed HUD policy. Mirrors Android
// WorldHudSlotArchitectureTest's behavioural assertions without
// its source-string contracts. UNVERIFIED-ON-APPLE.

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class WorldHudSlotArchitecturePolicyTests: XCTestCase {
    func testThumbstickPlacementRoundTripsAndDefaultsToLeft() {
        XCTAssertEqual(ThumbstickPlacement.fromKey("left"), .left)
        XCTAssertEqual(ThumbstickPlacement.fromKey("right"), .right)
        XCTAssertEqual(ThumbstickPlacement.fromKey("auto_hide"), .autoHide)
        XCTAssertEqual(ThumbstickPlacement.fromKey(" AUTO_HIDE "), .autoHide)
        XCTAssertEqual(ThumbstickPlacement.fromKey(nil), .left)
        XCTAssertEqual(ThumbstickPlacement.fromKey("unknown"), .left)
        XCTAssertEqual(ThumbstickPlacement.defaultsKey, "thumbstick_placement")
        XCTAssertEqual(ThumbstickPlacement.autoHide.label, "Auto-Hide")
        XCTAssertEqual(ThumbstickPlacement.autoHide.shortLabel, "Auto")
        XCTAssertEqual(ThumbstickPlacement.right.quickPrefsIdentifier,
                       "quick_prefs_thumbstick_right")
    }

    func testSlotLayoutMirrorsBottomCorners() {
        let left = WorldHudSlotLayout.resolve(.left)
        XCTAssertEqual(left.movementPadCorner, .bottomLeading)
        XCTAssertEqual(left.camFlyCorner, .bottomTrailing)
        XCTAssertFalse(left.autoHideWhenIdle)

        let right = WorldHudSlotLayout.resolve(.right)
        XCTAssertEqual(right.movementPadCorner, .bottomTrailing)
        XCTAssertEqual(right.camFlyCorner, .bottomLeading)
        XCTAssertFalse(right.autoHideWhenIdle)

        let auto = WorldHudSlotLayout.resolve(.autoHide)
        XCTAssertEqual(auto.movementPadCorner, .bottomLeading)
        XCTAssertEqual(auto.camFlyCorner, .bottomTrailing)
        XCTAssertTrue(auto.autoHideWhenIdle)
    }

    func testAutoHideRevealResets() {
        var state = MovementPadRevealState(placement: .autoHide)
        XCTAssertFalse(state.padVisible)
        XCTAssertTrue(state.revealButtonVisible)
        state.reveal()
        XCTAssertTrue(state.padVisible)
        XCTAssertTrue(state.hideButtonVisible)
        state.resetTransient()
        XCTAssertFalse(state.padVisible)
        state.reveal()
        state.setPlacement(.right)
        XCTAssertTrue(state.padVisible)
        XCTAssertFalse(state.revealButtonVisible)
    }

    func testChromeCoverageEstimateWithinFifteenPercentOnPhone() {
        let coverage = WorldHudSlotLayout.defaultChromeCoverageFraction(
            viewportWidth: 390, viewportHeight: 844
        )
        XCTAssertLessThanOrEqual(coverage, 0.15)
        XCTAssertEqual(WorldHudSlotLayout.defaultChromeCoverageFraction(
            viewportWidth: 0, viewportHeight: 844
        ), 1)
        XCTAssertEqual(WorldHudSlotLayout.joystickDiameter(viewportWidth: 390), 112)
        XCTAssertEqual(WorldHudSlotLayout.joystickDiameter(viewportWidth: 834), 136)
    }

    func testBannerQueuePriorityAndGates() {
        XCTAssertNil(WorldHudBannerQueue.selectHighestPriority(TopCenterBannerInputs()))

        var input = TopCenterBannerInputs()
        input.mcpApprovalPending = true
        input.lovenseEnabled = true
        input.lovenseConsentPending = true
        input.renderFallbackVisible = true
        input.autopilotActive = true
        input.captureStatus = "Saved"
        XCTAssertEqual(WorldHudBannerQueue.selectHighestPriority(input), .mcpApproval)

        input.hudEditLayoutMode = true
        input.displayedHudPresent = true
        XCTAssertEqual(WorldHudBannerQueue.selectHighestPriority(input), .hudAdjust)

        // Zen suppresses everything except MCP approval.
        input.zenMode = true
        XCTAssertEqual(WorldHudBannerQueue.selectHighestPriority(input), .mcpApproval)
        input.mcpApprovalPending = false
        XCTAssertNil(WorldHudBannerQueue.selectHighestPriority(input))

        // DND suppresses Lovense consent; blank capture is no banner.
        var lovense = TopCenterBannerInputs()
        lovense.lovenseEnabled = true
        lovense.lovenseConsentPending = true
        lovense.doNotDisturb = true
        lovense.captureStatus = "  "
        XCTAssertNil(WorldHudBannerQueue.selectHighestPriority(lovense))
    }

    func testSheetAndMinimapRules() {
        XCTAssertTrue(WorldHudSlotArchitecture.safeAreaInsetsUnconditional)
        XCTAssertFalse(WorldHudSlotArchitecture.sheetPresentable(zenMode: true, pickPresent: false))
        XCTAssertFalse(WorldHudSlotArchitecture.sheetPresentable(zenMode: false, pickPresent: true))
        XCTAssertTrue(WorldHudSlotArchitecture.sheetPresentable(zenMode: false, pickPresent: false))

        let expanded = WorldHudSlotArchitecture.anySheetOrPickExpanded(
            camControlsExpanded: false, activeToolPresent: true,
            pickPresent: false, sharedMediaPresent: false
        )
        XCTAssertTrue(expanded)
        XCTAssertFalse(WorldHudSlotArchitecture.showMinimap(
            zenMode: false, anySheetOrPickExpanded: expanded
        ))
        XCTAssertTrue(WorldHudSlotArchitecture.showMinimap(
            zenMode: false, anySheetOrPickExpanded: false
        ))
        XCTAssertFalse(WorldHudSlotArchitecture.showMinimap(
            zenMode: true, anySheetOrPickExpanded: false
        ))
        XCTAssertEqual(WorldHudSlotArchitecture.bottomClearance(chatBarVisible: true), 70)
        XCTAssertEqual(WorldHudSlotArchitecture.bottomClearance(chatBarVisible: false), 16)
    }

    func testToolsSheetCategoriesAndConditionals() {
        let plain = WorldToolsSheetModel.visibleItems(WorldToolsVisibility())
        XCTAssertEqual(plain.filter { $0.section == .safetyAndIntegrations }.count, 0)
        XCTAssertEqual(plain.filter { $0.section == .openInMore }.map(\.moreDestination),
                       [.gestures, .areaSearch, .mcpAgent, .diagnostics])
        XCTAssertFalse(plain.contains { $0.identifier == "world_inspect_3d_button" })
        XCTAssertFalse(plain.contains { $0.identifier == "world_camera_mode_chip" })
        XCTAssertFalse(plain.contains { $0.identifier == "world_stand_up_chip" })

        var v = WorldToolsVisibility()
        v.developerMode = true
        v.rlvaEnabled = true
        v.rlvaRestrictionCount = 3
        v.lovenseEnabled = true
        v.lovensePanicStopped = true
        v.mcpKillSwitchEngaged = true
        v.poserEnabled = true
        let items = WorldToolsSheetModel.visibleItems(v)
        let safety = items.filter { $0.section == .safetyAndIntegrations }
        XCTAssertEqual(safety.map(\.label),
                       ["RLVa (3)", "Lovense · Paused", "Panic Stop", "Kill Switch"])
        XCTAssertTrue(items.contains { $0.identifier == "world_inspect_3d_button" })
        XCTAssertTrue(items.contains { $0.label == "Poser · ON" })
        XCTAssertTrue(v.hasSafetyIntegrations)
    }

    func testCamSheetHoverAndQuickPrefs() {
        XCTAssertEqual(CamSheetModel.sections,
                       ["Camera Mode", "Angle Presets", "Zoom & Pitch", "Hover Height"])
        XCTAssertEqual(CamSheetModel.snappedHover(0.01), 0)
        XCTAssertEqual(CamSheetModel.snappedHover(0.9), 0.5)
        XCTAssertFalse(CamSheetModel.hoverResetEnabled(0.004))
        XCTAssertTrue(CamSheetModel.hoverResetEnabled(0.01))
        XCTAssertEqual(CamSheetModel.steppedHover(0.10, direction: 1), 0.11, accuracy: 1e-9)
        XCTAssertEqual(CamSheetModel.bookmarkIdentifiers(bookmarkIds: ["a"]),
                       ["world_cam_bookmark_a"])
        XCTAssertEqual(QuickPrefsModel.retainedSections.count, 4)
        XCTAssertTrue(QuickPrefsModel.subtitle.contains("Thumbstick"))
    }
}
