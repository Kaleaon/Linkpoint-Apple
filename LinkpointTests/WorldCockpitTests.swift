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
        state.toggleTool(.places)
        XCTAssertFalse(state.toolsChipActive)
    }

    func testPlacesToolTogglesAndSwitchesCleanly() {
        var state = WorldCockpitState()
        XCTAssertEqual(state.activeTool, .none)

        state.toggleTool(.places)
        XCTAssertEqual(state.activeTool, .places)
        XCTAssertFalse(state.toolsChipActive)

        state.toggleTool(.places)
        XCTAssertEqual(state.activeTool, .none)

        state.toggleTool(.places)
        state.toggleTool(.quickPrefs)
        XCTAssertEqual(state.activeTool, .quickPrefs)

        state.toggleTool(.places)
        XCTAssertEqual(state.activeTool, .places)
        state.closeTool()
        XCTAssertEqual(state.activeTool, .none)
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
        XCTAssertEqual(WorldToolsMenuItem.highlightTransparent.testTag, "world_highlight_transparent_chip")
        XCTAssertEqual(WorldToolsMenuItem.beacons.testTag, "world_beacons_chip")
        XCTAssertEqual(WorldToolsMenuItem.rlva.testTag, "world_rlva_badge")
        XCTAssertEqual(WorldToolsMenuItem.inspect3D.testTag, "world_inspect_3d_button")
    }

    func testVisibleItemsAtRest() {
        let menu = WorldToolsMenu(cockpit: WorldCockpitState())
        XCTAssertEqual(
            menu.visibleItems,
            [.photo, .gestures, .search, .camera, .quickTouch, .pictureInPicture, .highlightTransparent, .beacons]
        )
    }

    // Cycle 1108: script-debug docked host wiring.
    func testScriptDebugDockedHost1108() {
        var state = WorldCockpitState()
        XCTAssertFalse(state.scriptDebugAvailable)
        XCTAssertFalse(
            WorldToolsMenu(cockpit: state).visibleItems
                .contains(.scriptDebug)
        )
        state.scriptDebugAvailable = true
        XCTAssertTrue(
            WorldToolsMenu(cockpit: state).visibleItems
                .contains(.scriptDebug)
        )
        XCTAssertTrue(
            WorldToolsMenu.hostSupportedItems.contains(.scriptDebug)
        )
        XCTAssertEqual(
            WorldToolsMenuItem.scriptDebug.testTag,
            "world_script_debug_chip"
        )
        XCTAssertEqual(WorldToolsMenuItem.scriptDebug.label, "Script Debug")
        state.toggleTool(.scriptDebug)
        XCTAssertEqual(state.activeTool, .scriptDebug)
        XCTAssertTrue(state.toolsChipActive)
        state.toggleTool(.scriptDebug)
        XCTAssertEqual(state.activeTool, .none)
        XCTAssertFalse(state.toolsChipActive)
        let resolution = WorldViewportActionCoordinator
            .resolveToolsMenuAction(
                item: .scriptDebug,
                selectedPick: nil,
                canOpenEepEditor: false
            )
        XCTAssertEqual(resolution.action, .openDockedScriptDebug)
        XCTAssertEqual(OverlayPaneKind.scriptDebug.defaultTitle, "Script Debug")
        XCTAssertEqual(OverlayPaneKind.scriptDebug.maxWidthPoints, 420)
        XCTAssertEqual(OverlayPaneKind.scriptDebug.widthFraction, 0.90)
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
        XCTAssertEqual(state.hoverChipLabel(locale: Locale(identifier: "en_US")), "Hover")
        state.localHoverHeight = 0.2
        XCTAssertEqual(state.hoverChipLabel(locale: Locale(identifier: "en_US")), "Hover +0.20m")
        state.localHoverHeight = -0.35
        XCTAssertEqual(state.hoverChipLabel(locale: Locale(identifier: "en_US")), "Hover -0.35m")
        state.localHoverHeight = 0.004
        XCTAssertEqual(state.hoverChipLabel(locale: Locale(identifier: "en_US")), "Hover")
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

    func testHudRowsHiddenUnderRlvaShowHud() {
        var state = WorldBottomEndState()
        state.wornHuds = [WorldHudRef(localId: 7, label: "HUD")]
        state.displayedHudId = 7
        state.showAllHuds = true
        state.rlvaHudHidden = true
        XCTAssertFalse(state.hudScaleRowVisible)
        XCTAssertFalse(state.hudChipVisible)
        state.rlvaHudHidden = false
        XCTAssertTrue(state.hudScaleRowVisible)
        XCTAssertTrue(state.hudChipVisible)
    }

    func testFlyUpDownOnlyWhileFlying() {
        var state = WorldBottomEndState()
        XCTAssertFalse(state.flyUpDownVisible)
        state.isFlying = true
        XCTAssertTrue(state.flyUpDownVisible)
    }

    func testHudFrontBadgeAndBringToFrontRequireMultipleVisibleHuds() {
        var state = WorldBottomEndState()
        state.wornHuds = [
            WorldHudRef(localId: 10, label: "HUD A"),
            WorldHudRef(localId: 20, label: "HUD B"),
        ]
        state.visibleHudIds = [10]
        state.frontHudId = 10
        XCTAssertFalse(state.hasMultipleVisibleHuds)
        XCTAssertFalse(state.isHudFront(10))
        XCTAssertFalse(state.canBringHudToFront(20))

        state.visibleHudIds = [10, 20]
        state.frontHudId = 20
        XCTAssertTrue(state.hasMultipleVisibleHuds)
        XCTAssertFalse(state.isHudFront(10))
        XCTAssertTrue(state.canBringHudToFront(10))
        XCTAssertTrue(state.isHudFront(20))
        XCTAssertFalse(state.canBringHudToFront(20))

        state.rlvaHudHidden = true
        XCTAssertFalse(state.hasMultipleVisibleHuds)
        XCTAssertFalse(state.isHudFront(20))
        XCTAssertFalse(state.canBringHudToFront(10))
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
        XCTAssertEqual(WorldCameraConstants.hoverMinMeters, -3.0)
        XCTAssertEqual(WorldCameraConstants.hoverMaxMeters, 3.0)
        XCTAssertEqual(WorldCameraConstants.hoverMinMeters, HoverHeightSyncPolicy.hoverMin)
        XCTAssertEqual(WorldCameraConstants.hoverMaxMeters, HoverHeightSyncPolicy.hoverMax)
        XCTAssertEqual(WorldCameraConstants.hoverSnapMeters, 0.015)
        XCTAssertEqual(WorldCameraConstants.hoverDeadZoneMeters, 0.004)
        XCTAssertEqual(WorldCameraConstants.hoverStepMeters, 0.01)
    }

    // MARK: - Canonical HUD SF Symbols

    func testWorldHudSymbolsCanonicalAssignmentsAndUniqueness() {
        XCTAssertEqual(WorldHudSymbols.zoomOut, "minus.magnifyingglass")
        XCTAssertEqual(WorldHudSymbols.zoomIn, "plus.magnifyingglass")
        XCTAssertEqual(WorldHudSymbols.search, "magnifyingglass")
        XCTAssertEqual(WorldHudSymbols.camera, "video.fill")
        XCTAssertEqual(WorldHudSymbols.switchToDPad, "dpad.fill")
        XCTAssertEqual(WorldHudSymbols.switchToJoystick, "gamecontroller.fill")
        XCTAssertEqual(
            Set(WorldHudSymbols.distinctCoreSymbols).count,
            WorldHudSymbols.distinctCoreSymbols.count,
            "Core HUD SF Symbols must be mutually distinct"
        )
        XCTAssertEqual(WorldToolsMenuItem.search.systemImage, WorldHudSymbols.search)
        XCTAssertEqual(WorldToolsMenuItem.camera.systemImage, WorldHudSymbols.camera)
        XCTAssertNotEqual(WorldToolsMenuItem.camera.systemImage, WorldHudSymbols.switchToDPad)
        XCTAssertNotEqual(WorldToolsMenuItem.search.systemImage, WorldHudSymbols.zoomOut)
        XCTAssertNotEqual(WorldToolsMenuItem.search.systemImage, WorldHudSymbols.zoomIn)
    }

    // MARK: - Hover slider draft sync

    func testHoverDraftSyncUpdatesFromExternalStateWhenNotEditing() {
        var sync = WorldHoverDraftSync()
        sync.syncFromState(1.75)
        XCTAssertEqual(sync.draft, 1.75, accuracy: 0.0001)
        sync.syncFromState(4.2)
        XCTAssertEqual(sync.draft, Double(WorldCameraConstants.hoverMaxMeters), accuracy: 0.0001)
        sync.syncFromState(-4.2)
        XCTAssertEqual(sync.draft, Double(WorldCameraConstants.hoverMinMeters), accuracy: 0.0001)
        XCTAssertEqual(WorldHoverDraftSync.clamped(.nan), 0, accuracy: 0.0001)
        XCTAssertEqual(WorldHoverDraftSync.clamped(.infinity), 0, accuracy: 0.0001)
        XCTAssertEqual(WorldHoverDraftSync.snapped(.nan), 0, accuracy: 0.0001)
    }

    func testHoverDraftSyncNumericInputMillimeterPrecision() {
        var sync = WorldHoverDraftSync()
        let applied = sync.applyNumericInput("-2.145")
        XCTAssertEqual(applied ?? 0, -2.145, accuracy: 0.0001)
        XCTAssertEqual(sync.draft, -2.145, accuracy: 0.0001)
        XCTAssertFalse(sync.isEditing)

        let clamped = sync.applyNumericInput("5.5")
        XCTAssertEqual(clamped ?? 0, 3.0, accuracy: 0.0001)
        XCTAssertNil(sync.applyNumericInput("NaN"))
        XCTAssertNil(sync.applyNumericInput("infinity"))
        XCTAssertNil(sync.applyNumericInput("abc"))
    }

    func testHoverDraftSyncDoesNotClobberActiveDrag() {
        var sync = WorldHoverDraftSync(draft: 0.18, isEditing: true)
        sync.syncFromState(-0.20)
        XCTAssertEqual(sync.draft, 0.18, accuracy: 0.0001)
        XCTAssertTrue(sync.isEditing)
    }

    func testHoverDraftSyncStepperAndResetUpdateDraftImmediately() {
        var sync = WorldHoverDraftSync(draft: 0.10, isEditing: false)
        let steppedUp = sync.applyStep(delta: WorldCameraConstants.hoverStepMeters, from: 0.10)
        XCTAssertEqual(steppedUp, 0.11, accuracy: 0.0001)
        XCTAssertEqual(sync.draft, 0.11, accuracy: 0.0001)
        XCTAssertFalse(sync.isEditing)

        let steppedDown = sync.applyStep(delta: -WorldCameraConstants.hoverStepMeters, from: steppedUp)
        XCTAssertEqual(steppedDown, 0.10, accuracy: 0.0001)
        XCTAssertEqual(sync.draft, 0.10, accuracy: 0.0001)

        let resetValue = sync.applyReset()
        XCTAssertEqual(resetValue, 0, accuracy: 0.0001)
        XCTAssertEqual(sync.draft, 0, accuracy: 0.0001)
    }

    func testHoverDraftSyncCommitDragSnapsNearZero() {
        var nearZero = WorldHoverDraftSync(draft: 0.01, isEditing: true)
        let snappedZero = nearZero.commitDrag()
        XCTAssertEqual(snappedZero, 0, accuracy: 0.0001)
        XCTAssertEqual(nearZero.draft, 0, accuracy: 0.0001)
        XCTAssertFalse(nearZero.isEditing)

        var outsideSnap = WorldHoverDraftSync(draft: -0.22, isEditing: true)
        let preserved = outsideSnap.commitDrag()
        XCTAssertEqual(preserved, -0.22, accuracy: 0.0001)
        XCTAssertEqual(outsideSnap.draft, -0.22, accuracy: 0.0001)
        XCTAssertFalse(outsideSnap.isEditing)
    }

    // MARK: - Capability-gated WorldToolsMenu filtering

    func testHostSupportedItemsIncludesWiredRlvaAndHidesPoserByDefault() {
        var cockpit = WorldCockpitState()
        cockpit.isConnected = true
        cockpit.rlvaEnabled = true
        cockpit.rlvaCanSetEnvironment = true
        cockpit.developerMode = true
        cockpit.diagnosticPickMode = false
        cockpit.buildStudioAvailable = true

        let defaultMenu = WorldToolsMenu(
            cockpit: cockpit,
            supportedItems: WorldToolsMenu.hostSupportedItems
        )

        XCTAssertFalse(cockpit.poserAvailable)
        XCTAssertTrue(defaultMenu.visibleItems.contains(.rlva))
        XCTAssertFalse(defaultMenu.visibleItems.contains(.poser))
        XCTAssertEqual(
            defaultMenu.visibleItems,
            [.photo, .eepEditor, .gestures, .search, .camera, .quickTouch, .pictureInPicture, .buildStudio, .rlva, .inspect3D]
        )

        cockpit.poserAvailable = true
        let poserEnabledMenu = WorldToolsMenu(
            cockpit: cockpit,
            supportedItems: WorldToolsMenu.hostSupportedItems
        )
        XCTAssertTrue(poserEnabledMenu.visibleItems.contains(.poser))
        XCTAssertEqual(
            poserEnabledMenu.visibleItems,
            [.photo, .eepEditor, .gestures, .search, .camera, .quickTouch, .pictureInPicture, .buildStudio, .poser, .rlva, .inspect3D]
        )
    }

    func testPoserChipCarriesLocalPreviewSubtitle() {
        XCTAssertEqual(WorldToolsMenuItem.poser.label, "Poser")
        XCTAssertEqual(WorldToolsMenuItem.poser.subtitle, "Local preview")
        XCTAssertNil(WorldToolsMenuItem.photo.subtitle)
        XCTAssertNil(WorldToolsMenuItem.camera.subtitle)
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

final class HudPostureClusterWiringTests: XCTestCase {
    func testStandingDefaultCollapsesToExpander() {
        let state = WorldBottomEndState()
        XCTAssertTrue(state.posturePlan.showExpander)
        XCTAssertFalse(state.flyUpDownVisible)
        XCTAssertFalse(state.posturePlan.showSitChip)
    }

    func testExpandedStandingShowsVerticalAndSit() {
        var state = WorldBottomEndState()
        state.togglePostureExpanded()
        XCTAssertTrue(state.postureExpanded)
        XCTAssertTrue(state.flyUpDownVisible)
        XCTAssertTrue(state.posturePlan.showSitChip)
    }

    func testFlyingAutoExpandsAndSeatedShowsSit() {
        var flying = WorldBottomEndState()
        flying.isFlying = true
        XCTAssertFalse(flying.posturePlan.showExpander)
        XCTAssertTrue(flying.flyUpDownVisible)
        XCTAssertFalse(flying.posturePlan.showSitChip)
        var seated = WorldBottomEndState()
        seated.isSeated = true
        XCTAssertFalse(seated.posturePlan.showExpander)
        XCTAssertFalse(seated.flyUpDownVisible)
        XCTAssertTrue(seated.posturePlan.showSitChip)
        var ground = WorldBottomEndState()
        ground.isGroundSitting = true
        ground.postureExpanded = true
        XCTAssertFalse(ground.posturePlan.showSitChip)
    }
}

final class PostureControlsCatalogTests: XCTestCase {
    func testCatalogKeyRegistered() {
        XCTAssertEqual(
            L10n.Shell.QuickPrefs.postureControlsCd.rawValue,
            "world_posture_controls_cd"
        )
        XCTAssertTrue(
            L10n.Shell.QuickPrefs.allKeys.contains(
                L10n.Shell.QuickPrefs.postureControlsCd
            )
        )
    }
}

// Session 1794: posture chip enable/lock state.
final class PostureChipState1794Tests: XCTestCase {
    func testUnfedClusterSitDisabled() {
        var state = WorldBottomEndState()
        state.postureExpanded = true
        XCTAssertTrue(state.posturePlan.showSitChip)
        XCTAssertFalse(state.postureChipEnabled)
        XCTAssertFalse(state.postureChipRlvaLocked)
        state.isConnected = true
        XCTAssertTrue(state.postureChipEnabled)
    }

    func testRlvaLockedAndSeatedStand() {
        var state = WorldBottomEndState()
        state.isConnected = true
        state.rlvaRunSitRestrictions =
            RlvaRunSitLockPolicy.Restrictions(
                sitGroundLocked: true
            )
        XCTAssertFalse(state.postureChipEnabled)
        XCTAssertTrue(state.postureChipRlvaLocked)
        state.isSeated = true
        XCTAssertTrue(state.postureChipEnabled)
        XCTAssertFalse(state.postureChipRlvaLocked)
    }
}
