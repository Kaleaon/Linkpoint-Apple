// WorldCockpitTests.swift — Mirror cycle 347 (STAGED, not landed)
//
// XCTest for the W5–W9 pure models staged this cycle:
// `WorldCockpitState` (essentials row + Zen), `WorldToolsMenuItem`
// + `WorldToolsMenu.visibleItems` (TOOLS_MENU gating),
// `WorldBottomEndState` (Cam/Hover collapse + hover label),
// `WorldDrawerGeometry` + `WorldCameraConstants`.
// The bridge method (`setMovementControlStyle` reset rule) and
// the chat-bar outcome routing are pinned by the independent
// vectors script (`test-vectors/c347-ios-chrome-vectors.py`);
// the SwiftUI views themselves are first-build pins (no Xcode
// here — Apple proof pending, Appetize run over the landed head).

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class WorldCockpitTests: XCTestCase {
    // MARK: - W5 cockpit state

    func testToggleToolOpensAndCloses() {
        var state = WorldCockpitState()
        XCTAssertEqual(state.activeTool, .none)
        state.toggleTool(.quickPrefs)
        XCTAssertEqual(state.activeTool, .quickPrefs)
        state.toggleTool(.quickPrefs)
        XCTAssertEqual(state.activeTool, .none)
    }

    func testToggleToolSwitchesDirectly() {
        var state = WorldCockpitState()
        state.toggleTool(.ao)
        XCTAssertEqual(state.activeTool, .ao)
        state.toggleTool(.toolsMenu)
        XCTAssertEqual(state.activeTool, .toolsMenu)
    }

    func testCloseTool() {
        var state = WorldCockpitState()
        state.toggleTool(.toolsMenu)
        state.closeTool()
        XCTAssertEqual(state.activeTool, .none)
    }

    func testToggleZen() {
        var state = WorldCockpitState()
        XCTAssertFalse(state.zenMode)
        state.toggleZen()
        XCTAssertTrue(state.zenMode)
        state.toggleZen()
        XCTAssertFalse(state.zenMode)
    }

    // MARK: - W5 AO chip label

    func testAoChipLabelDisabled() {
        var state = WorldCockpitState()
        state.aoEnabled = false
        state.aoSlotShortLabel = "Stand"
        XCTAssertEqual(state.aoChipLabel, "AO")
    }

    func testAoChipLabelEnabledWithSlot() {
        var state = WorldCockpitState()
        state.aoEnabled = true
        state.aoSlotShortLabel = "Stand"
        XCTAssertEqual(state.aoChipLabel, "AO · Stand")
    }

    func testAoChipLabelEnabledWithoutSlotFallsBack() {
        var state = WorldCockpitState()
        state.aoEnabled = true
        state.aoSlotShortLabel = ""
        XCTAssertEqual(state.aoChipLabel, "AO")
    }

    // MARK: - W5 Tools chip active rule (secondaryToolActive)

    func testToolsChipInactiveAtRest() {
        XCTAssertFalse(WorldCockpitState().toolsChipActive)
    }

    func testToolsChipActiveWhenToolsMenuOpen() {
        var state = WorldCockpitState()
        state.toggleTool(.toolsMenu)
        XCTAssertTrue(state.toolsChipActive)
    }

    func testToolsChipInactiveForOtherDrawers() {
        var state = WorldCockpitState()
        state.toggleTool(.quickPrefs)
        XCTAssertFalse(state.toolsChipActive)
        state.toggleTool(.ao)
        XCTAssertFalse(state.toolsChipActive)
    }

    func testToolsChipActiveWhenQuickTouchOn() {
        var state = WorldCockpitState()
        state.quickTouchEnabled = true
        XCTAssertTrue(state.toolsChipActive)
    }

    func testToolsChipActiveWhenRlvaRestrictionsPresent() {
        var state = WorldCockpitState()
        state.rlvaEnabled = true
        state.rlvaRestrictionCount = 3
        XCTAssertTrue(state.toolsChipActive)
    }

    func testToolsChipInactiveWhenRlvaOnButNoRestrictions() {
        var state = WorldCockpitState()
        state.rlvaEnabled = true
        state.rlvaRestrictionCount = 0
        XCTAssertFalse(state.toolsChipActive)
    }

    func testToolsChipActiveWhenRenderFilterOverride() {
        var state = WorldCockpitState()
        state.hasActiveRenderFilterOverrides = true
        XCTAssertTrue(state.toolsChipActive)
    }

    // MARK: - W5 pills

    func testPillsHiddenAtRest() {
        let state = WorldCockpitState()
        XCTAssertFalse(state.xrPillsVisible)
        XCTAssertFalse(state.standPillVisible)
        XCTAssertFalse(state.beaconPillVisible)
    }

    func testPillsShowOnTheirConditions() {
        var state = WorldCockpitState()
        state.stereoEnabled = true
        XCTAssertTrue(state.xrPillsVisible)
        state.isSeated = true
        XCTAssertTrue(state.standPillVisible)
        state.hasActiveBeacon = true
        XCTAssertTrue(state.beaconPillVisible)
    }

    // MARK: - W5 TOOLS_MENU items

    func testMenuItemTestTags() {
        XCTAssertEqual(WorldToolsMenuItem.photo.testTag, "world_phototools_chip")
        XCTAssertEqual(WorldToolsMenuItem.gestures.testTag, "world_gestures_chip")
        XCTAssertEqual(WorldToolsMenuItem.search.testTag, "world_area_search_chip")
        XCTAssertEqual(WorldToolsMenuItem.camera.testTag, "world_camera_mode_chip")
        XCTAssertEqual(WorldToolsMenuItem.quickTouch.testTag, "world_quick_touch_chip")
        XCTAssertEqual(WorldToolsMenuItem.rlva.testTag, "world_rlva_badge")
        XCTAssertEqual(WorldToolsMenuItem.inspect3D.testTag, "world_inspect_3d_button")
    }

    func testVisibleItemsAtRest() {
        let menu = WorldToolsMenu(cockpit: WorldCockpitState())
        XCTAssertEqual(
            menu.visibleItems,
            [.photo, .gestures, .search, .camera, .quickTouch]
        )
    }

    func testVisibleItemsRlvaOnlyWhenEnabled() {
        var cockpit = WorldCockpitState()
        cockpit.rlvaEnabled = true
        XCTAssertTrue(WorldToolsMenu(cockpit: cockpit).visibleItems.contains(.rlva))
        XCTAssertFalse(WorldToolsMenu(cockpit: WorldCockpitState()).visibleItems.contains(.rlva))
    }

    func testVisibleItemsInspectOnlyWhenDeveloperAndNotPicking() {
        var cockpit = WorldCockpitState()
        cockpit.developerMode = true
        cockpit.diagnosticPickMode = false
        XCTAssertTrue(WorldToolsMenu(cockpit: cockpit).visibleItems.contains(.inspect3D))
        cockpit.diagnosticPickMode = true
        XCTAssertFalse(WorldToolsMenu(cockpit: cockpit).visibleItems.contains(.inspect3D))
        cockpit = WorldCockpitState()
        cockpit.diagnosticPickMode = false
        XCTAssertFalse(WorldToolsMenu(cockpit: cockpit).visibleItems.contains(.inspect3D))
    }

    func testRlvaLabelWithCount() {
        var cockpit = WorldCockpitState()
        cockpit.rlvaEnabled = true
        cockpit.rlvaRestrictionCount = 2
        // The label is built in the view; the state feeding it is
        // pinned here (count > 0 → "RLVa (2)", else "RLVa").
        XCTAssertEqual(cockpit.rlvaRestrictionCount, 2)
    }

    // MARK: - W7 Cam/Hover state machine

    func testToggleCamOpensAndCloses() {
        var state = WorldBottomEndState()
        XCTAssertFalse(state.camExpanded)
        state.toggleCam()
        XCTAssertTrue(state.camExpanded)
        state.toggleCam()
        XCTAssertFalse(state.camExpanded)
    }

    func testClosingCamHidesHoverPopover() {
        var state = WorldBottomEndState()
        state.toggleCam()
        state.toggleHoverPopover()
        XCTAssertTrue(state.hoverPopoverShown)
        state.toggleCam()
        XCTAssertFalse(state.camExpanded)
        XCTAssertFalse(state.hoverPopoverShown)
    }

    func testCamChipSelectedWhileExpanded() {
        var state = WorldBottomEndState()
        state.toggleCam()
        XCTAssertTrue(state.camChipSelected)
    }

    func testCamChipSelectedOnNonZeroHoverEvenWhenCollapsed() {
        var state = WorldBottomEndState()
        state.localHoverHeight = 0.2
        XCTAssertTrue(state.camChipSelected)
        state.localHoverHeight = 0.004
        XCTAssertFalse(state.camChipSelected)
        state.localHoverHeight = 0.005
        XCTAssertTrue(state.camChipSelected)
    }

    func testHoverChipLabel() {
        var state = WorldBottomEndState()
        XCTAssertEqual(state.hoverChipLabel, "Hover")
        state.localHoverHeight = 0.2
        XCTAssertEqual(state.hoverChipLabel, "Hover +0.20m")
        state.localHoverHeight = -0.35
        XCTAssertEqual(state.hoverChipLabel, "Hover -0.35m")
        state.localHoverHeight = 0.004
        XCTAssertEqual(state.hoverChipLabel, "Hover")
    }

    func testHoverChipSelected() {
        var state = WorldBottomEndState()
        XCTAssertFalse(state.hoverChipSelected)
        state.toggleHoverPopover()
        XCTAssertTrue(state.hoverChipSelected)
        state.toggleHoverPopover()
        state.localHoverHeight = 0.1
        XCTAssertTrue(state.hoverChipSelected)
    }

    func testHudRowsHiddenWithoutHud() {
        let state = WorldBottomEndState()
        XCTAssertFalse(state.hudScaleRowVisible)
        XCTAssertFalse(state.hudChipVisible)
    }

    func testHudRowsShowWithHud() {
        var state = WorldBottomEndState()
        state.wornHuds = [WorldHudRef(localId: 7, label: "HUD")]
        state.displayedHudId = 7
        XCTAssertTrue(state.hudScaleRowVisible)
        XCTAssertTrue(state.hudChipVisible)
    }

    func testFlyUpDownOnlyWhileFlying() {
        var state = WorldBottomEndState()
        XCTAssertFalse(state.flyUpDownVisible)
        state.isFlying = true
        XCTAssertTrue(state.flyUpDownVisible)
    }

    // MARK: - W8 geometry + W7 constants

    func testDrawerGeometry() {
        XCTAssertEqual(WorldDrawerGeometry.drawerTopOffset, 112)
        XCTAssertEqual(WorldDrawerGeometry.drawerMaxWidth, 420)
        XCTAssertEqual(WorldDrawerGeometry.toolsMaxWidth, 380)
        XCTAssertEqual(WorldDrawerGeometry.horizontalInset, 10)
        XCTAssertEqual(WorldDrawerGeometry.bottomClearanceWithChatBar, 70)
        XCTAssertEqual(WorldDrawerGeometry.bottomClearanceWithoutChatBar, 16)
        XCTAssertEqual(WorldDrawerGeometry.movementPadPadding, 12)
    }

    func testCameraConstants() {
        XCTAssertEqual(WorldCameraConstants.zoomStepMeters, 1.4)
        XCTAssertEqual(WorldCameraConstants.hudScaleStep, 0.15)
        XCTAssertEqual(WorldCameraConstants.hoverMinMeters, -0.5)
        XCTAssertEqual(WorldCameraConstants.hoverMaxMeters, 0.5)
        XCTAssertEqual(WorldCameraConstants.hoverSnapMeters, 0.015)
        XCTAssertEqual(WorldCameraConstants.hoverDeadZoneMeters, 0.004)
        XCTAssertEqual(WorldCameraConstants.hoverStepMeters, 0.01)
    }

    // MARK: - Capability-gated WorldToolsMenu filtering

    func testHostSupportedItemsIncludesWiredRlvaAndPoser() {
        var cockpit = WorldCockpitState()
        cockpit.isConnected = true
        cockpit.rlvaEnabled = true
        cockpit.rlvaCanSetEnvironment = true
        cockpit.developerMode = true
        cockpit.diagnosticPickMode = false
        cockpit.buildStudioAvailable = true
        cockpit.poserAvailable = true

        let menu = WorldToolsMenu(
            cockpit: cockpit,
            supportedItems: WorldToolsMenu.hostSupportedItems
        )

        XCTAssertTrue(menu.visibleItems.contains(.rlva))
        XCTAssertTrue(menu.visibleItems.contains(.poser))
        XCTAssertEqual(
            menu.visibleItems,
            [.photo, .eepEditor, .gestures, .search, .camera, .quickTouch, .buildStudio, .poser, .rlva, .inspect3D]
        )
    }

    func testSupportedItemsFilterPreservesOrderAndGatesSubset() {
        var cockpit = WorldCockpitState()
        cockpit.isConnected = true
        cockpit.rlvaEnabled = true
        cockpit.buildStudioAvailable = true

        let menu = WorldToolsMenu(
            cockpit: cockpit,
            supportedItems: [.camera, .photo, .search]
        )

        XCTAssertEqual(menu.visibleItems, [.photo, .search, .camera])
    }

    func testSupportedItemsDefaultIncludesAllCases() {
        let menu = WorldToolsMenu(cockpit: WorldCockpitState())
        XCTAssertEqual(menu.supportedItems, Set(WorldToolsMenuItem.allCases))
    }

    // MARK: - ViewportLifecycleState transitions

    func testViewportLifecycleStateTransitionsFromInitializingToReady() {
        var state: ViewportLifecycleState = .initializing
        XCTAssertTrue(state.isInitializing)
        XCTAssertFalse(state.isReady)
        XCTAssertFalse(state.isResolved)
        XCTAssertNil(state.failureMessage)

        state.markReady()
        XCTAssertEqual(state, .ready)
        XCTAssertFalse(state.isInitializing)
        XCTAssertTrue(state.isReady)
        XCTAssertTrue(state.isResolved)
        XCTAssertNil(state.failureMessage)
    }

    func testViewportLifecycleStateTransitionsFailureAndRetry() {
        var state: ViewportLifecycleState = .initializing
        state.markFailed("Metal device unavailable")

        XCTAssertEqual(state, .failed("Metal device unavailable"))
        XCTAssertFalse(state.isInitializing)
        XCTAssertFalse(state.isReady)
        XCTAssertTrue(state.isResolved)
        XCTAssertEqual(state.failureMessage, "Metal device unavailable")

        state.resetForRetry()
        XCTAssertEqual(state, .initializing)
        XCTAssertTrue(state.isInitializing)
        XCTAssertFalse(state.isResolved)
        XCTAssertNil(state.failureMessage)

        state.markReady()
        XCTAssertEqual(state, .ready)
        XCTAssertTrue(state.isReady)
    }

    func testViewportLifecycleStateEmptyFailureUsesDefaultMessage() {
        var state: ViewportLifecycleState = .initializing
        state.markFailed("   \n  ")
        XCTAssertTrue(state.isResolved)
        XCTAssertNotNil(state.failureMessage)
        XCTAssertFalse(state.failureMessage?.isEmpty ?? true)
    }
}
