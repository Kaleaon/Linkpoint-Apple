// Mirror cycle 569 — XCTest vectors for DockedViewportPolicy
// (Android PR #531 docked viewport, iOS translation).
// UNVERIFIED-ON-APPLE until Xcode/Appetize runs them.

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class DockedViewportPolicyTests: XCTestCase {
    private let plain = DockedViewportGeometry(windowHeight: 800)

    func testHostClassification() {
        XCTAssertEqual(DockedWorldTool.quickPrefs.hostKind, .dockedViewport)
        XCTAssertEqual(DockedWorldTool.cameraControls.hostKind, .dockedViewport)
        // AO docks (cycle 572 alignment with Android head).
        XCTAssertEqual(DockedWorldTool.ao.hostKind, .dockedViewport)
        XCTAssertFalse(DockedWorldTool.ao.presentsScrim)
        // Animation Explorer docks non-modally without a scrim.
        XCTAssertEqual(DockedWorldTool.animationExplorer.hostKind, .dockedViewport)
        XCTAssertFalse(DockedWorldTool.animationExplorer.presentsScrim)
        for tool in [DockedWorldTool.toolsMenu, .voiceMixer,
                     .rlvaAudit, .lovenseControl] {
            XCTAssertEqual(tool.hostKind, .modalSheet, "\(tool)")
            XCTAssertTrue(tool.presentsScrim, "\(tool)")
        }
        for tool in DockedWorldTool.allCases where tool.hostKind == .dockedViewport {
            XCTAssertFalse(tool.presentsScrim, "\(tool)")
        }
    }

    func testDetentHeightsAt800() {
        XCTAssertEqual(DockedViewportPolicy.height(for: .peek, geometry: plain), 112)
        XCTAssertEqual(DockedViewportPolicy.height(for: .compact, geometry: plain), 288, accuracy: 0.001)
        XCTAssertEqual(DockedViewportPolicy.height(for: .expanded, geometry: plain), 448, accuracy: 0.001)
    }

    func testSafeAreaAndKeyboardReduceAvailable() {
        // 800 - 47 top - 34 bottom = 719 available.
        let notched = DockedViewportGeometry(
            windowHeight: 800, topSafeInset: 47, bottomSafeInset: 34
        )
        XCTAssertEqual(notched.availableHeight, 719)
        XCTAssertEqual(
            DockedViewportPolicy.height(for: .expanded, geometry: notched),
            719 * 0.56, accuracy: 0.001
        )
        // Keyboard (336) covers the home indicator: subtract
        // the larger, not both. 800 - 47 - 336 = 417.
        let keyboard = DockedViewportGeometry(
            windowHeight: 800, topSafeInset: 47,
            bottomSafeInset: 34, keyboardHeight: 336
        )
        XCTAssertEqual(keyboard.availableHeight, 417)
    }

    func testShortViewportCapsAndOrdering() {
        // Origin defect: expanded floor 240 of a 300 window.
        // Here expanded is capped to the available height and
        // ordering peek <= compact <= expanded always holds.
        for window in [200.0, 300.0, 400.0, 568.0, 1024.0] {
            let g = DockedViewportGeometry(windowHeight: window)
            let peek = DockedViewportPolicy.height(for: .peek, geometry: g)
            let compact = DockedViewportPolicy.height(for: .compact, geometry: g)
            let expanded = DockedViewportPolicy.height(for: .expanded, geometry: g)
            XCTAssertLessThanOrEqual(peek, compact, "\(window)")
            XCTAssertLessThanOrEqual(compact, expanded, "\(window)")
            XCTAssertLessThanOrEqual(expanded, window, "\(window)")
        }
        let short = DockedViewportGeometry(windowHeight: 300)
        XCTAssertEqual(DockedViewportPolicy.height(for: .expanded, geometry: short), 240)
        XCTAssertEqual(DockedViewportPolicy.height(for: .compact, geometry: short), 180)
    }

    func testNoGeometryFallback() {
        let zero = DockedViewportGeometry(windowHeight: 0)
        XCTAssertEqual(DockedViewportPolicy.height(for: .peek, geometry: zero), 112)
        XCTAssertEqual(DockedViewportPolicy.height(for: .compact, geometry: zero), 280)
        XCTAssertEqual(DockedViewportPolicy.height(for: .expanded, geometry: zero), 420)
        let nan = DockedViewportGeometry(windowHeight: .nan)
        XCTAssertEqual(DockedViewportPolicy.height(for: .expanded, geometry: nan), 420)
    }

    func testPeekFloorAndCap() {
        XCTAssertEqual(
            DockedViewportPolicy.height(for: .peek, geometry: plain, peekHeight: 10), 72
        )
        XCTAssertEqual(
            DockedViewportPolicy.height(for: .peek, geometry: plain, peekHeight: 500), 288, accuracy: 0.001
        )
        XCTAssertEqual(
            DockedViewportPolicy.height(for: .peek, geometry: plain, peekHeight: .nan), 72
        )
    }

    func testSlowReleaseSnapsToNearest() {
        XCTAssertEqual(DockedViewportPolicy.resolveSnapDetent(
            currentHeight: 150, velocityPointsPerSecond: 0, geometry: plain
        ), .peek)
        XCTAssertEqual(DockedViewportPolicy.resolveSnapDetent(
            currentHeight: 300, velocityPointsPerSecond: 0, geometry: plain
        ), .compact)
        XCTAssertEqual(DockedViewportPolicy.resolveSnapDetent(
            currentHeight: 410, velocityPointsPerSecond: 0, geometry: plain
        ), .expanded)
    }

    func testFlingSnap() {
        XCTAssertEqual(DockedViewportPolicy.resolveSnapDetent(
            currentHeight: 140, velocityPointsPerSecond: -900, geometry: plain
        ), .compact)
        XCTAssertEqual(DockedViewportPolicy.resolveSnapDetent(
            currentHeight: 290, velocityPointsPerSecond: -900, geometry: plain
        ), .expanded)
        XCTAssertEqual(DockedViewportPolicy.resolveSnapDetent(
            currentHeight: 420, velocityPointsPerSecond: 900, geometry: plain
        ), .compact)
        XCTAssertEqual(DockedViewportPolicy.resolveSnapDetent(
            currentHeight: 280, velocityPointsPerSecond: 900, geometry: plain
        ), .peek)
        // Exactly at threshold counts as a fling.
        XCTAssertEqual(DockedViewportPolicy.resolveSnapDetent(
            currentHeight: 140, velocityPointsPerSecond: -600, geometry: plain
        ), .compact)
    }

    func testNonFiniteSnapInputs() {
        XCTAssertEqual(DockedViewportPolicy.resolveSnapDetent(
            currentHeight: .nan, velocityPointsPerSecond: 0, geometry: plain
        ), .compact)
        XCTAssertEqual(DockedViewportPolicy.resolveSnapDetent(
            currentHeight: 150, velocityPointsPerSecond: .infinity,
            geometry: plain
        ), .peek)
    }

    func testTapCycleOrder() {
        XCTAssertEqual(DockedViewportDetent.peek.nextInCycle, .compact)
        XCTAssertEqual(DockedViewportDetent.compact.nextInCycle, .expanded)
        XCTAssertEqual(DockedViewportDetent.expanded.nextInCycle, .peek)
        XCTAssertEqual(DockedViewportDetent.peek.previousInCycle, .expanded)
    }

    func testTogglePeekAndChevronSync() {
        XCTAssertEqual(DockedViewportPolicy.togglePeek(
            current: .compact, lastNonPeekDetent: .compact
        ), .peek)
        XCTAssertEqual(DockedViewportPolicy.togglePeek(
            current: .peek, lastNonPeekDetent: .expanded
        ), .expanded)
        // No recorded non-peek detent: compact, not expanded.
        XCTAssertEqual(DockedViewportPolicy.togglePeek(
            current: .peek, lastNonPeekDetent: .peek
        ), .compact)
        XCTAssertTrue(DockedViewportPolicy.chevronPointsUp(detent: .peek))
        XCTAssertFalse(DockedViewportPolicy.chevronPointsUp(detent: .compact))
        XCTAssertFalse(DockedViewportPolicy.chevronPointsUp(detent: .expanded))
    }

    func testActionSheetCap() {
        XCTAssertEqual(DockedViewportPolicy.actionSheetMaxHeight(geometry: plain), 448, accuracy: 0.001)
        XCTAssertEqual(DockedViewportPolicy.actionSheetMaxHeight(
            geometry: DockedViewportGeometry(windowHeight: 300)
        ), 240)
        XCTAssertEqual(DockedViewportPolicy.actionSheetMaxHeight(
            geometry: DockedViewportGeometry(windowHeight: 0)
        ), 420)
        // Never taller than the available height.
        XCTAssertEqual(DockedViewportPolicy.actionSheetMaxHeight(
            geometry: DockedViewportGeometry(windowHeight: 200)
        ), 200)
    }

    func testHostPlan() {
        let plan = DockedViewportHostPlan.plan(
            tool: .cameraControls, detent: .compact, geometry: plain
        )
        XCTAssertEqual(plan.height, 288, accuracy: 0.001)
        XCTAssertEqual(plan.handleTouchHeight, 44)
        XCTAssertEqual(plan.indicatorDotCount, 3)
        XCTAssertFalse(plan.presentsScrim)
        XCTAssertTrue(plan.viewportRemainsInteractive)
        XCTAssertFalse(plan.chevronPointsUp)
        XCTAssertEqual(plan.accessibilityValue, "compact")
        let modal = DockedViewportHostPlan.plan(
            tool: .voiceMixer, detent: .peek, geometry: plain
        )
        XCTAssertTrue(modal.presentsScrim)
        XCTAssertFalse(modal.viewportRemainsInteractive)
        XCTAssertTrue(modal.chevronPointsUp)
    }

    // Cycle 573: AO docked-viewport convergence.
    func testAoLivePreviewAtEveryDetent() {
        XCTAssertTrue(DockedViewportPolicy.previewRemainsLive(tool: .ao))
        for detent in DockedViewportDetent.allCases {
            let plan = DockedViewportHostPlan.plan(
                tool: .ao, detent: detent, geometry: plain
            )
            XCTAssertFalse(plan.presentsScrim)
            XCTAssertTrue(plan.viewportRemainsInteractive)
            XCTAssertTrue(plan.previewRemainsLive)
        }
        XCTAssertFalse(DockedViewportPolicy.previewRemainsLive(tool: .voiceMixer))
    }

    func testEscapeCollapseIsTwoStage() {
        for trigger in [DockedCollapseTrigger.voiceOverEscape,
                        .hardwareEscapeKey, .chevronTap, .swipeDown] {
            XCTAssertTrue(trigger.isEscapeEquivalent)
            for detent in [DockedViewportDetent.compact, .expanded] {
                let plan = DockedViewportPolicy.collapsePlan(
                    tool: .ao, detent: detent, trigger: trigger
                )
                XCTAssertEqual(plan.outcome, .collapseToPeek)
                XCTAssertEqual(plan.resultingDetent, .peek)
                XCTAssertEqual(plan.focusReturn, .dockHandle)
                XCTAssertEqual(plan.voiceOverAnnouncement, "Docked panel, peek")
                XCTAssertTrue(plan.previewRemainsLive)
                XCTAssertTrue(plan.toolRemainsOpen)
            }
            let gone = DockedViewportPolicy.collapsePlan(
                tool: .ao, detent: .peek, trigger: trigger
            )
            XCTAssertEqual(gone.outcome, .dismissTool)
            XCTAssertNil(gone.resultingDetent)
            XCTAssertEqual(gone.focusReturn, .invokingControl)
            XCTAssertEqual(gone.voiceOverAnnouncement, "Panel closed")
            XCTAssertFalse(gone.previewRemainsLive)
            XCTAssertFalse(gone.toolRemainsOpen)
        }
    }

    func testCloseButtonDismissesInOneStepAndFocusFallback() {
        XCTAssertFalse(DockedCollapseTrigger.closeButton.isEscapeEquivalent)
        let plan = DockedViewportPolicy.collapsePlan(
            tool: .ao, detent: .expanded, trigger: .closeButton,
            invokingControlAvailable: false
        )
        XCTAssertEqual(plan.outcome, .dismissTool)
        XCTAssertEqual(plan.focusReturn, .viewport)
        let kept = DockedViewportPolicy.collapsePlan(
            tool: .ao, detent: .peek, trigger: .voiceOverEscape,
            invokingControlAvailable: false
        )
        XCTAssertEqual(kept.focusReturn, .viewport)
    }

    func testSwipeDismissOnlyFromPeek() {
        // Peek height at 800 is 112.
        XCTAssertTrue(DockedViewportPolicy.swipeDismisses(
            currentHeight: 40, velocityPointsPerSecond: 0, geometry: plain
        ))
        XCTAssertTrue(DockedViewportPolicy.swipeDismisses(
            currentHeight: 112, velocityPointsPerSecond: 600, geometry: plain
        ))
        XCTAssertFalse(DockedViewportPolicy.swipeDismisses(
            currentHeight: 112, velocityPointsPerSecond: 0, geometry: plain
        ))
        // A hard downward fling from expanded snaps, never dismisses.
        XCTAssertFalse(DockedViewportPolicy.swipeDismisses(
            currentHeight: 448, velocityPointsPerSecond: 2000, geometry: plain
        ))
        XCTAssertFalse(DockedViewportPolicy.swipeDismisses(
            currentHeight: .nan, velocityPointsPerSecond: 2000, geometry: plain
        ))
    }

    func testModalToolCollapse() {
        let esc = DockedViewportPolicy.collapsePlan(
            tool: .voiceMixer, detent: .compact, trigger: .hardwareEscapeKey
        )
        XCTAssertEqual(esc.outcome, .dismissTool)
        XCTAssertEqual(esc.focusReturn, .invokingControl)
        XCTAssertFalse(esc.previewRemainsLive)
        let swipe = DockedViewportPolicy.collapsePlan(
            tool: .voiceMixer, detent: .compact, trigger: .swipeDown
        )
        XCTAssertEqual(swipe.outcome, .noChange)
        XCTAssertTrue(swipe.toolRemainsOpen)
    }

    // Cycle 582: modal-only overlay gating (PR #645).
    func testDockedToolsAndCameraNeverGateOverlay() {
        for tool in DockedWorldTool.allCases
            where tool.hostKind == .dockedViewport {
            XCTAssertFalse(DockedViewportPolicy.overlayOpen(
                activeTool: tool, cameraControlsExpanded: true
            ),
            "\(tool)")
        }
        XCTAssertFalse(DockedViewportPolicy.overlayOpen(
            activeTool: nil, cameraControlsExpanded: true
        ))
        XCTAssertFalse(DockedViewportPolicy.overlayOpen(
            activeTool: nil, cameraControlsExpanded: false
        ))
    }

    func testModalToolsGateOverlay() {
        for tool in [DockedWorldTool.toolsMenu, .voiceMixer,
                     .rlvaAudit, .lovenseControl, .avatarHealth] {
            XCTAssertEqual(tool.hostKind, .modalSheet, "\(tool)")
            XCTAssertTrue(DockedViewportPolicy.overlayOpen(
                activeTool: tool, cameraControlsExpanded: false
            ),
            "\(tool)")
        }
    }

    func testEveryBlockingSurfaceGatesOverlay() {
        var variants: [ModalOverlaySurfaces] = []
        var s = ModalOverlaySurfaces(); s.selectedPick = true
        variants.append(s)
        s = ModalOverlaySurfaces(); s.sharedMediaTarget = true
        variants.append(s)
        s = ModalOverlaySurfaces(); s.hudMenuOpen = true
        variants.append(s)
        s = ModalOverlaySurfaces(); s.hudEditLayoutMode = true
        variants.append(s)
        s = ModalOverlaySurfaces(); s.chatMiniFeedExpanded = true
        variants.append(s)
        s = ModalOverlaySurfaces(); s.snapshotPreviewShown = true
        variants.append(s)
        s = ModalOverlaySurfaces(); s.capturing360 = true
        variants.append(s)
        s = ModalOverlaySurfaces(); s.pendingTeleportPrompt = true
        variants.append(s)
        s = ModalOverlaySurfaces()
        s.pendingChatCommandPrompt = true
        variants.append(s)
        s = ModalOverlaySurfaces(); s.groupInspectorShown = true
        variants.append(s)
        s = ModalOverlaySurfaces(); s.parcelInspectorShown = true
        variants.append(s)
        s = ModalOverlaySurfaces(); s.activeTeleport = true
        variants.append(s)
        s = ModalOverlaySurfaces(); s.activeError = true
        variants.append(s)
        XCTAssertEqual(variants.count, 13)
        for surface in variants {
            XCTAssertTrue(DockedViewportPolicy.overlayOpen(
                activeTool: .cameraControls,
                cameraControlsExpanded: true, surfaces: surface
            ))
        }
    }

    func testDockedPanelKeepsHardwareLocomotion() {
        let plan = DockedViewportPolicy.hardwareInputPlan(
            worldActive: true, viewportFocused: true,
            textInputFocused: false, activeTool: .quickPrefs,
            cameraControlsExpanded: true
        )
        XCTAssertFalse(plan.overlayOpen)
        XCTAssertTrue(plan.keyboardLocomotionAllowed)
        XCTAssertTrue(plan.gamepadLocomotionAllowed)
        XCTAssertTrue(plan.touchJoystickAllowed)
        XCTAssertFalse(plan.navigationKeysPassThrough)
    }

    func testPanelFocusPassesNavigationKeys() {
        // Focus inside the dock: keyboard locomotion off,
        // navigation keys pass through, gamepad and touch
        // joystick stay live (viewport-focus gate is
        // keyboard-only on iOS).
        let plan = DockedViewportPolicy.hardwareInputPlan(
            worldActive: true, viewportFocused: false,
            textInputFocused: false, activeTool: .ao,
            cameraControlsExpanded: false
        )
        XCTAssertFalse(plan.keyboardLocomotionAllowed)
        XCTAssertTrue(plan.navigationKeysPassThrough)
        XCTAssertTrue(plan.gamepadLocomotionAllowed)
        XCTAssertTrue(plan.touchJoystickAllowed)
    }

    func testTextFieldAndModalSuppressEverything() {
        let typing = DockedViewportPolicy.hardwareInputPlan(
            worldActive: true, viewportFocused: true,
            textInputFocused: true, activeTool: .cameraControls,
            cameraControlsExpanded: true
        )
        XCTAssertFalse(typing.overlayOpen)
        XCTAssertFalse(typing.keyboardLocomotionAllowed)
        XCTAssertFalse(typing.gamepadLocomotionAllowed)
        XCTAssertFalse(typing.touchJoystickAllowed)
        let modal = DockedViewportPolicy.hardwareInputPlan(
            worldActive: true, viewportFocused: true,
            textInputFocused: false, activeTool: .avatarHealth,
            cameraControlsExpanded: false
        )
        XCTAssertTrue(modal.overlayOpen)
        XCTAssertFalse(modal.keyboardLocomotionAllowed)
        XCTAssertFalse(modal.gamepadLocomotionAllowed)
        XCTAssertTrue(modal.navigationKeysPassThrough)
        let inactive = DockedViewportPolicy.hardwareInputPlan(
            worldActive: false, viewportFocused: true,
            textInputFocused: false, activeTool: nil,
            cameraControlsExpanded: false
        )
        XCTAssertFalse(inactive.gamepadLocomotionAllowed)
    }

    func testHeldAxesClearOnlyOnGateTransitions() {
        // Docked panel opening/closing: no transition.
        XCTAssertFalse(DockedViewportPolicy.shouldClearHeldAxes(
            previousOverlayOpen: false, overlayOpen: false,
            previousViewportFocused: true, viewportFocused: true,
            previousTextInputFocused: false,
            textInputFocused: false
        ))
        XCTAssertTrue(DockedViewportPolicy.shouldClearHeldAxes(
            previousOverlayOpen: false, overlayOpen: true,
            previousViewportFocused: true, viewportFocused: true,
            previousTextInputFocused: false,
            textInputFocused: false
        ))
        XCTAssertTrue(DockedViewportPolicy.shouldClearHeldAxes(
            previousOverlayOpen: false, overlayOpen: false,
            previousViewportFocused: true, viewportFocused: false,
            previousTextInputFocused: false,
            textInputFocused: false
        ))
        XCTAssertTrue(DockedViewportPolicy.shouldClearHeldAxes(
            previousOverlayOpen: false, overlayOpen: false,
            previousViewportFocused: true, viewportFocused: true,
            previousTextInputFocused: false,
            textInputFocused: true
        ))
        // Closing a modal never clears (already cleared).
        XCTAssertFalse(DockedViewportPolicy.shouldClearHeldAxes(
            previousOverlayOpen: true, overlayOpen: false,
            previousViewportFocused: true, viewportFocused: true,
            previousTextInputFocused: false,
            textInputFocused: false
        ))
    }

    // Cycle 1107: Android 4f80484a TERRAIN_SCULPT docked pin.
    func testTerrainSculptDocks1107() {
        XCTAssertEqual(DockedWorldTool.terrainSculpt.hostKind, .dockedViewport)
        XCTAssertFalse(DockedWorldTool.terrainSculpt.presentsScrim)
        XCTAssertTrue(DockedViewportPolicy.previewRemainsLive(tool: .terrainSculpt))
        XCTAssertFalse(DockedViewportPolicy.overlayOpen(
            activeTool: .terrainSculpt, cameraControlsExpanded: false
        ))
        let plan = DockedViewportHostPlan.plan(
            tool: .terrainSculpt, detent: .compact, geometry: plain
        )
        XCTAssertFalse(plan.presentsScrim)
        XCTAssertTrue(plan.viewportRemainsInteractive)
        XCTAssertEqual(plan.height, 288, accuracy: 0.001)
    }

    func testDockedAndModalSetsPinned1107() {
        XCTAssertEqual(DockedWorldTool.dockedViewportTools, [
            .quickPrefs, .cameraControls, .phototools, .eepEditor,
            .poser, .bodyShape, .buildStudio, .terrainSculpt,
            .places, .outfits, .scriptDebug,
            .ao, .animationExplorer,
        ])
        XCTAssertEqual(DockedWorldTool.modalSheetTools, [
            .toolsMenu, .voiceMixer, .rlvaAudit, .lovenseControl,
            .avatarHealth,
        ])
        XCTAssertTrue(DockedWorldTool.dockedViewportTools
            .isDisjoint(with: DockedWorldTool.modalSheetTools))
        XCTAssertEqual(
            DockedWorldTool.dockedViewportTools.count
                + DockedWorldTool.modalSheetTools.count,
            DockedWorldTool.allCases.count
        )
    }

    // Session 2013: Android pinned docked set completed.
    func testPlacesOutfitsScriptDebugDock2013() {
        for tool in [DockedWorldTool.places, .outfits, .scriptDebug] {
            XCTAssertEqual(tool.hostKind, .dockedViewport)
            XCTAssertFalse(tool.presentsScrim)
            XCTAssertTrue(
                DockedViewportPolicy.previewRemainsLive(tool: tool))
            XCTAssertFalse(DockedViewportPolicy.overlayOpen(
                activeTool: tool, cameraControlsExpanded: false
            ))
            let plan = DockedViewportHostPlan.plan(
                tool: tool, detent: .compact, geometry: plain
            )
            XCTAssertFalse(plan.presentsScrim)
            XCTAssertTrue(plan.viewportRemainsInteractive)
            XCTAssertEqual(plan.height, 288, accuracy: 0.001)
        }
        // Android's pinned twelve, plus cameraControls
        // (a separate flag on Android, a case here).
        XCTAssertEqual(DockedWorldTool.dockedViewportTools.count, 13)
        XCTAssertEqual(DockedWorldTool.allCases.count, 18)
    }
}
