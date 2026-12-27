// Linkpoint for iOS — virtual touch joystick tests (mirror cycle 338).
//
// Pins Android `a60b1d1c` (`VirtualTouchJoystick.kt`, blob `f45ae911…`;
// `SavedAccountProfiles.kt` lines 5–28, blob `9863ad16…`; `Prefs.kt`,
// blob `10a46f9e…`) in iOS parameters:
// - `VirtualJoystickMath.resolve` vectors: deadzone 0.18, run
//   threshold 0.82, TURN/STRAFE semantics, clamping, zero radius.
// - The two enums' `fromKey` defaults (null/unknown → DPAD / TURN).
// - `MovementPreferences` round-trips under the Android keys verbatim.
// - The `WorldInputController.setTouchJoystick` fold into
//   `WorldInputAxes` (gates, hardware priority, `clearHeld` reset).
// The SwiftUI view itself (`VirtualTouchJoystick`) is a first-build
// pin — no host exists for it in `swift test`; its geometry is the
// same constants the math vectors pin here.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class VirtualTouchJoystickTests: XCTestCase {
    // MARK: - VirtualJoystickMath.resolve

    func testResolveZeroRadiusIsNeutral() {
        let (state, norm) = VirtualJoystickMath.resolve(
            dx: 10, dy: 10, maxRadius: 0, horizontalMode: .turn
        )
        XCTAssertEqual(state, .neutral)
        XCTAssertEqual(norm.x, 0, accuracy: 0.0001)
        XCTAssertEqual(norm.y, 0, accuracy: 0.0001)
    }

    func testResolveCenterIsActiveNeutral() {
        let (state, norm) = VirtualJoystickMath.resolve(
            dx: 0, dy: 0, maxRadius: 100, horizontalMode: .turn
        )
        XCTAssertTrue(state.active)
        XCTAssertEqual(state.forwardDir, 0)
        XCTAssertEqual(state.strafeDir, 0)
        XCTAssertEqual(state.turnRate, 0, accuracy: 0.0001)
        XCTAssertFalse(state.runDetent)
        XCTAssertEqual(norm.x, 0, accuracy: 0.0001)
        XCTAssertEqual(norm.y, 0, accuracy: 0.0001)
    }

    func testResolveInsideDeadzoneIsActiveNeutralWithNorm() {
        // mag 0.10 < deadzone 0.18 — NEUTRAL(active=true), knob follows.
        let (state, norm) = VirtualJoystickMath.resolve(
            dx: 10, dy: 0, maxRadius: 100, horizontalMode: .turn
        )
        XCTAssertTrue(state.active)
        XCTAssertEqual(state, TouchJoystickState.copyForTest(active: true))
        XCTAssertEqual(norm.x, 0.10, accuracy: 0.0001)
        XCTAssertEqual(norm.y, 0, accuracy: 0.0001)
    }

    func testResolveDeadzoneEdgeYieldsZeroTurn() {
        // mag exactly 0.18 — past the deadzone branch, but the shaped
        // turn is ((0.18 − 0.18) / 0.82) = 0.
        let (state, _) = VirtualJoystickMath.resolve(
            dx: 18, dy: 0, maxRadius: 100, horizontalMode: .turn
        )
        XCTAssertTrue(state.active)
        XCTAssertEqual(state.forwardDir, 0)
        XCTAssertEqual(state.turnRate, 0, accuracy: 0.0001)
        XCTAssertFalse(state.runDetent)
    }

    func testResolveFullForwardRuns() {
        // Up = positive forward; mag 1 ≥ 0.82 with forwardDir != 0.
        let (state, norm) = VirtualJoystickMath.resolve(
            dx: 0, dy: -100, maxRadius: 100, horizontalMode: .turn
        )
        XCTAssertEqual(state.forwardDir, 1)
        XCTAssertEqual(state.turnRate, 0, accuracy: 0.0001)
        XCTAssertTrue(state.runDetent)
        XCTAssertEqual(norm.y, 1, accuracy: 0.0001)
    }

    func testResolveFullBackwardRuns() {
        let (state, _) = VirtualJoystickMath.resolve(
            dx: 0, dy: 100, maxRadius: 100, horizontalMode: .turn
        )
        XCTAssertEqual(state.forwardDir, -1)
        XCTAssertTrue(state.runDetent)
    }

    func testResolveTurnModeRightIsNegativeRate() {
        // Drag right → turnRate −1 (positive turn = left / CCW).
        let (state, _) = VirtualJoystickMath.resolve(
            dx: 100, dy: 0, maxRadius: 100, horizontalMode: .turn
        )
        XCTAssertEqual(state.turnRate, -1, accuracy: 0.0001)
        XCTAssertEqual(state.strafeDir, 0)
        XCTAssertFalse(state.runDetent)
    }

    func testResolveTurnModeLeftIsPositiveRate() {
        let (state, _) = VirtualJoystickMath.resolve(
            dx: -100, dy: 0, maxRadius: 100, horizontalMode: .turn
        )
        XCTAssertEqual(state.turnRate, 1, accuracy: 0.0001)
        XCTAssertEqual(state.strafeDir, 0)
    }

    func testResolveStrafeModeRightIsMinusOne() {
        let (state, _) = VirtualJoystickMath.resolve(
            dx: 100, dy: 0, maxRadius: 100, horizontalMode: .strafe
        )
        XCTAssertEqual(state.strafeDir, -1)
        XCTAssertEqual(state.turnRate, 0, accuracy: 0.0001)
        // Full deflection with a strafe dir IS a run detent —
        // Android's rule counts strafeDir, not only forwardDir.
        XCTAssertTrue(state.runDetent)
    }

    func testResolveStrafeModeLeftIsPlusOne() {
        let (state, _) = VirtualJoystickMath.resolve(
            dx: -100, dy: 0, maxRadius: 100, horizontalMode: .strafe
        )
        XCTAssertEqual(state.strafeDir, 1)
        XCTAssertEqual(state.turnRate, 0, accuracy: 0.0001)
        XCTAssertTrue(state.runDetent)
    }

    func testResolveClampsBeyondRadius() {
        // 3× the radius clamps to full deflection; no forward/strafe
        // means no run detent even at mag 1.
        let (state, norm) = VirtualJoystickMath.resolve(
            dx: 300, dy: 0, maxRadius: 100, horizontalMode: .turn
        )
        XCTAssertEqual(norm.x, 1, accuracy: 0.0001)
        XCTAssertEqual(state.turnRate, -1, accuracy: 0.0001)
        XCTAssertFalse(state.runDetent)
    }

    func testResolveRunThresholdEdge() {
        // mag exactly 0.82 with forward → run detent; 0.81 → none.
        let (at, _) = VirtualJoystickMath.resolve(
            dx: 0, dy: -82, maxRadius: 100, horizontalMode: .turn
        )
        XCTAssertTrue(at.runDetent)
        let (below, _) = VirtualJoystickMath.resolve(
            dx: 0, dy: -81, maxRadius: 100, horizontalMode: .turn
        )
        XCTAssertFalse(below.runDetent)
        XCTAssertEqual(below.forwardDir, 1)
    }

    func testResolveDiagonalTurnShapes() {
        // (0.5, 0.5): mag 0.7071, forward 1, radial turn shaped
        // effectiveMag 0.6428 x horizRatio 0.5255 = 0.33785,
        // negative (drag right) (Android cb9b009b).
        let (state, norm) = VirtualJoystickMath.resolve(
            dx: 50, dy: -50, maxRadius: 100, horizontalMode: .turn
        )
        XCTAssertEqual(norm.x, 0.5, accuracy: 0.0001)
        XCTAssertEqual(norm.y, 0.5, accuracy: 0.0001)
        XCTAssertEqual(state.forwardDir, 1)
        XCTAssertEqual(state.turnRate, -0.33785, accuracy: 0.0001)
        XCTAssertFalse(state.runDetent)
    }

    func testResolvePureHorizontalNeverRuns() {
        // No forward/strafe dir → no run detent at any magnitude.
        let (state, _) = VirtualJoystickMath.resolve(
            dx: 50, dy: 0, maxRadius: 100, horizontalMode: .turn
        )
        XCTAssertEqual(state.turnRate, -0.39024, accuracy: 0.0001)
        XCTAssertFalse(state.runDetent)
    }

    func testResolveStrafeForwardHasNoTurnRate() {
        let (state, _) = VirtualJoystickMath.resolve(
            dx: -50, dy: -50, maxRadius: 100, horizontalMode: .strafe
        )
        XCTAssertEqual(state.forwardDir, 1)
        XCTAssertEqual(state.strafeDir, 1)
        XCTAssertEqual(state.turnRate, 0, accuracy: 0.0001)
        XCTAssertFalse(state.runDetent)
    }

    func testResolveHonoursCustomDeadzoneAndThreshold() {
        // deadzone 0.10, run threshold 0.50: (0.3, 0) shapes to
        // (0.3 − 0.1) / 0.9 = 0.2222.
        let (state, _) = VirtualJoystickMath.resolve(
            dx: 30, dy: 0, maxRadius: 100, horizontalMode: .turn,
            deadzone: 0.10, runThreshold: 0.50
        )
        XCTAssertEqual(state.turnRate, -0.22222, accuracy: 0.0001)
    }

    func testConstantsMatchAndroid() {
        XCTAssertEqual(VirtualJoystickMath.defaultDeadzone, 0.18, accuracy: 0.0001)
        XCTAssertEqual(VirtualJoystickMath.defaultRunThreshold, 0.82, accuracy: 0.0001)
        XCTAssertEqual(VirtualJoystickMath.axisDirectionThreshold, 0.3827, accuracy: 0.0001)
    }

    // Android cb9b009b vectors (MobileDailyDriverTest): 45-degree
    // diagonal |dx| = |dy| = 15 on radius 100, mag 0.2121 in
    // [0.18, 0.255) — per-axis deadzone crossings missed both axes.
    func testResolveSmallDiagonalPastRadialDeadzone() {
        let (turnFR, normFR) = VirtualJoystickMath.resolve(
            dx: 15, dy: -15, maxRadius: 100, horizontalMode: .turn
        )
        XCTAssertTrue(turnFR.active)
        XCTAssertEqual(turnFR.forwardDir, 1)
        XCTAssertEqual(turnFR.strafeDir, 0)
        XCTAssertLessThan(turnFR.turnRate, -0.01)
        XCTAssertEqual(normFR.x, 0.15, accuracy: 0.0001)
        XCTAssertEqual(normFR.y, 0.15, accuracy: 0.0001)

        let (turnBL, _) = VirtualJoystickMath.resolve(
            dx: -15, dy: 15, maxRadius: 100, horizontalMode: .turn
        )
        XCTAssertTrue(turnBL.active)
        XCTAssertEqual(turnBL.forwardDir, -1)
        XCTAssertGreaterThan(turnBL.turnRate, 0.01)

        let (strafeFL, _) = VirtualJoystickMath.resolve(
            dx: -15, dy: -15, maxRadius: 100, horizontalMode: .strafe
        )
        XCTAssertEqual(strafeFL.forwardDir, 1)
        XCTAssertEqual(strafeFL.strafeDir, 1)
        XCTAssertEqual(strafeFL.turnRate, 0, accuracy: 0.0001)

        let (strafeBR, _) = VirtualJoystickMath.resolve(
            dx: 15, dy: 15, maxRadius: 100, horizontalMode: .strafe
        )
        XCTAssertEqual(strafeBR.forwardDir, -1)
        XCTAssertEqual(strafeBR.strafeDir, -1)
        XCTAssertEqual(strafeBR.turnRate, 0, accuracy: 0.0001)
    }

    func testResolveNearCardinalDragsStayClean() {
        // Within 22.5 degrees of straight up (dirX ~0.196 < 0.3827):
        // pure forward, no turn or strafe.
        let (nearUpTurn, _) = VirtualJoystickMath.resolve(
            dx: 10, dy: -50, maxRadius: 100, horizontalMode: .turn
        )
        XCTAssertEqual(nearUpTurn.forwardDir, 1)
        XCTAssertEqual(nearUpTurn.strafeDir, 0)
        XCTAssertEqual(nearUpTurn.turnRate, 0, accuracy: 0.0001)

        let (nearUpStrafe, _) = VirtualJoystickMath.resolve(
            dx: -10, dy: -50, maxRadius: 100, horizontalMode: .strafe
        )
        XCTAssertEqual(nearUpStrafe.forwardDir, 1)
        XCTAssertEqual(nearUpStrafe.strafeDir, 0)

        // Near-horizontal: pure turn, no forward.
        let (nearRightTurn, _) = VirtualJoystickMath.resolve(
            dx: 50, dy: -10, maxRadius: 100, horizontalMode: .turn
        )
        XCTAssertEqual(nearRightTurn.forwardDir, 0)
        XCTAssertLessThan(nearRightTurn.turnRate, -0.3)
    }

    func testResolveZeroDeadzoneAtOriginIsNeutralNoNaN() {
        let (state, norm) = VirtualJoystickMath.resolve(
            dx: 0, dy: 0, maxRadius: 100, horizontalMode: .turn, deadzone: 0
        )
        XCTAssertTrue(state.active)
        XCTAssertEqual(state.forwardDir, 0)
        XCTAssertEqual(state.strafeDir, 0)
        XCTAssertEqual(state.turnRate, 0, accuracy: 0.0001)
        XCTAssertFalse(state.turnRate.isNaN)
        XCTAssertFalse(state.runDetent)
        XCTAssertEqual(norm.x, 0, accuracy: 0.0001)
        XCTAssertEqual(norm.y, 0, accuracy: 0.0001)
    }

    // MARK: - Enums (fromKey)

    func testMovementControlStyleFromKey() {
        XCTAssertEqual(MovementControlStyle.fromKey(nil), .dpad)
        XCTAssertEqual(MovementControlStyle.fromKey(""), .dpad)
        XCTAssertEqual(MovementControlStyle.fromKey("bogus"), .dpad)
        XCTAssertEqual(MovementControlStyle.fromKey("DPAD"), .dpad)
        XCTAssertEqual(MovementControlStyle.fromKey("JOYSTICK"), .joystick)
        XCTAssertEqual(MovementControlStyle.fromKey("joystick"), .joystick)
        XCTAssertEqual(MovementControlStyle.fromKey("  Joystick  "), .joystick)
    }

    func testJoystickHorizontalModeFromKey() {
        XCTAssertEqual(JoystickHorizontalMode.fromKey(nil), .turn)
        XCTAssertEqual(JoystickHorizontalMode.fromKey(""), .turn)
        XCTAssertEqual(JoystickHorizontalMode.fromKey("bogus"), .turn)
        XCTAssertEqual(JoystickHorizontalMode.fromKey("TURN"), .turn)
        XCTAssertEqual(JoystickHorizontalMode.fromKey("STRAFE"), .strafe)
        XCTAssertEqual(JoystickHorizontalMode.fromKey("strafe"), .strafe)
        XCTAssertEqual(JoystickHorizontalMode.fromKey("  Strafe  "), .strafe)
    }

    func testEnumLabelsMatchAndroid() {
        XCTAssertEqual(MovementControlStyle.dpad.label, "D-Pad")
        XCTAssertEqual(MovementControlStyle.dpad.shortLabel, "D-Pad")
        XCTAssertEqual(MovementControlStyle.joystick.label, "Touch Joystick")
        XCTAssertEqual(MovementControlStyle.joystick.shortLabel, "Joystick")
        XCTAssertEqual(JoystickHorizontalMode.turn.label, "Turn Left / Right")
        XCTAssertEqual(JoystickHorizontalMode.strafe.label, "Strafe Left / Right")
    }

    // MARK: - MovementPreferences (UserDefaults, Android keys verbatim)

    private var testDefaults: UserDefaults {
        UserDefaults(suiteName: "linkpoint-cycle338-joystick-tests")!
    }

    override func tearDown() {
        testDefaults.removePersistentDomain(forName: "linkpoint-cycle338-joystick-tests")
        super.tearDown()
    }

    func testPreferencesDefaultsAreDpadAndTurn() {
        XCTAssertEqual(MovementPreferences.controlStyle(in: testDefaults), .dpad)
        XCTAssertEqual(MovementPreferences.horizontalMode(in: testDefaults), .turn)
    }

    func testPreferencesRoundTrip() {
        MovementPreferences.setControlStyle(.joystick, in: testDefaults)
        MovementPreferences.setHorizontalMode(.strafe, in: testDefaults)
        XCTAssertEqual(testDefaults.string(forKey: "movement_control_style"), "JOYSTICK")
        XCTAssertEqual(testDefaults.string(forKey: "joystick_horizontal_mode"), "STRAFE")
        XCTAssertEqual(MovementPreferences.controlStyle(in: testDefaults), .joystick)
        XCTAssertEqual(MovementPreferences.horizontalMode(in: testDefaults), .strafe)
    }

    func testPreferencesUnknownStoredValueFallsBackToDefault() {
        testDefaults.set("BOGUS", forKey: "movement_control_style")
        testDefaults.set("BOGUS", forKey: "joystick_horizontal_mode")
        XCTAssertEqual(MovementPreferences.controlStyle(in: testDefaults), .dpad)
        XCTAssertEqual(MovementPreferences.horizontalMode(in: testDefaults), .turn)
    }

    // MARK: - WorldInputController.setTouchJoystick fold

    private func liveController() -> WorldInputController {
        let controller = WorldInputController()
        controller.worldActive = true
        return controller
    }

    func testSetTouchJoystickFeedsAxes() {
        let controller = liveController()
        XCTAssertTrue(controller.setTouchJoystick(TouchJoystickState(
            forwardDir: 1, strafeDir: 0, turnRate: 0.5,
            runDetent: true, active: true
        )))
        XCTAssertEqual(controller.axes.moveForward, 1, accuracy: 0.0001)
        XCTAssertEqual(controller.axes.moveStrafe, 0, accuracy: 0.0001)
        XCTAssertEqual(controller.axes.turnYaw, 0.5, accuracy: 0.0001)
        XCTAssertTrue(controller.axes.runDetent)
    }

    func testSetTouchJoystickStrafeFeedsMoveStrafe() {
        let controller = liveController()
        XCTAssertTrue(controller.setTouchJoystick(TouchJoystickState(
            forwardDir: 0, strafeDir: -1, turnRate: 0,
            runDetent: false, active: true
        )))
        XCTAssertEqual(controller.axes.moveStrafe, -1, accuracy: 0.0001)
        XCTAssertEqual(controller.axes.moveForward, 0, accuracy: 0.0001)
        XCTAssertFalse(controller.axes.runDetent)
    }

    func testSetTouchJoystickNeutralClearsAxes() {
        let controller = liveController()
        _ = controller.setTouchJoystick(TouchJoystickState(
            forwardDir: 1, strafeDir: 0, turnRate: 0.5,
            runDetent: true, active: true
        ))
        XCTAssertTrue(controller.axes.hasMotion)
        _ = controller.setTouchJoystick(.neutral)
        XCTAssertEqual(controller.axes.moveForward, 0, accuracy: 0.0001)
        XCTAssertEqual(controller.axes.moveStrafe, 0, accuracy: 0.0001)
        XCTAssertEqual(controller.axes.turnYaw, 0, accuracy: 0.0001)
        XCTAssertFalse(controller.axes.runDetent)
        XCTAssertFalse(controller.axes.hasMotion)
    }

    func testSetTouchJoystickGatedWhenWorldInactive() {
        let controller = WorldInputController() // worldActive false
        XCTAssertFalse(controller.setTouchJoystick(TouchJoystickState(
            forwardDir: 1, strafeDir: 0, turnRate: 0,
            runDetent: false, active: true
        )))
        XCTAssertEqual(controller.axes.moveForward, 0, accuracy: 0.0001)
    }

    func testSetTouchJoystickGatedWhenOverlayOpen() {
        let controller = liveController()
        controller.overlayOpen = true
        XCTAssertFalse(controller.setTouchJoystick(TouchJoystickState(
            forwardDir: 1, strafeDir: 0, turnRate: 0,
            runDetent: false, active: true
        )))
        XCTAssertEqual(controller.axes.moveForward, 0, accuracy: 0.0001)
    }

    func testSetTouchJoystickGatedWhileTyping() {
        let controller = liveController()
        controller.textInputFocused = true
        XCTAssertFalse(controller.setTouchJoystick(TouchJoystickState(
            forwardDir: 1, strafeDir: 0, turnRate: 0,
            runDetent: false, active: true
        )))
        XCTAssertEqual(controller.axes.moveForward, 0, accuracy: 0.0001)
    }

    func testSetTouchJoystickNeedsNoViewportFocus() {
        // The viewport-focus gate is keyboard-only (D78.4) — the pad
        // is a direct viewport gesture, like a gamepad.
        let controller = liveController()
        controller.viewportFocused = false
        XCTAssertTrue(controller.setTouchJoystick(TouchJoystickState(
            forwardDir: 1, strafeDir: 0, turnRate: 0,
            runDetent: false, active: true
        )))
        XCTAssertEqual(controller.axes.moveForward, 1, accuracy: 0.0001)
    }

    func testClearHeldResetsJoystickState() {
        let controller = liveController()
        _ = controller.setTouchJoystick(TouchJoystickState(
            forwardDir: 1, strafeDir: 0, turnRate: 0.5,
            runDetent: true, active: true
        ))
        controller.clearHeld()
        XCTAssertEqual(controller.axes.moveForward, 0, accuracy: 0.0001)
        XCTAssertEqual(controller.axes.turnYaw, 0, accuracy: 0.0001)
        XCTAssertFalse(controller.axes.runDetent)
    }

    func testHardwareHeldKeyWinsOverJoystick() {
        // Android's tick: hwFwd != 0 ? hwFwd : touchFwd.
        let controller = liveController()
        controller.viewportFocused = true
        XCTAssertTrue(controller.dispatchKeyDirect(.w, down: true))
        XCTAssertEqual(controller.axes.moveForward, 1, accuracy: 0.0001)
        // Joystick pushing backward must not override the held W.
        _ = controller.setTouchJoystick(TouchJoystickState(
            forwardDir: -1, strafeDir: 0, turnRate: 0,
            runDetent: false, active: true
        ))
        XCTAssertEqual(controller.axes.moveForward, 1, accuracy: 0.0001)
        // Releasing W reveals the joystick's backward push.
        XCTAssertTrue(controller.dispatchKeyDirect(.w, down: false))
        XCTAssertEqual(controller.axes.moveForward, -1, accuracy: 0.0001)
    }

    func testHeldTurnWinsOverJoystickTurnRate() {
        let controller = liveController()
        controller.viewportFocused = true
        XCTAssertTrue(controller.dispatchKeyDirect(.a, down: true))
        XCTAssertEqual(controller.axes.turnYaw, 1, accuracy: 0.0001)
        _ = controller.setTouchJoystick(TouchJoystickState(
            forwardDir: 0, strafeDir: 0, turnRate: -0.5,
            runDetent: false, active: true
        ))
        XCTAssertEqual(controller.axes.turnYaw, 1, accuracy: 0.0001)
        XCTAssertTrue(controller.dispatchKeyDirect(.a, down: false))
        XCTAssertEqual(controller.axes.turnYaw, -0.5, accuracy: 0.0001)
    }

    // MARK: - Preference-gated haptics

    func testHapticsGateSuppressesFeedbackWhenPreferenceDisabled() {
        var prefs = GraphicsRenderPreferences.default
        XCTAssertTrue(prefs.hapticFeedbackEnabled)
        XCTAssertTrue(
            HapticsGate.shouldTrigger(
                hapticsEnabled: prefs.hapticFeedbackEnabled,
                oldValue: 0,
                newValue: 1
            )
        )

        prefs.hapticFeedbackEnabled = false
        XCTAssertFalse(
            HapticsGate.shouldTrigger(
                hapticsEnabled: prefs.hapticFeedbackEnabled,
                oldValue: 0,
                newValue: 1
            )
        )
        XCTAssertFalse(
            HapticsGate.shouldTrigger(
                hapticsEnabled: true,
                oldValue: 2,
                newValue: 2
            )
        )
    }

    #if !canImport(LinkpointCore) && canImport(UIKit)
        @MainActor
        func testWorldInputSettingsControlStyleChangeResetsJoystickToNeutral() {
            let controller = liveController()
            _ = controller.setTouchJoystick(TouchJoystickState(
                forwardDir: 1, strafeDir: 0, turnRate: -0.5,
                runDetent: true, active: true
            ))
            XCTAssertEqual(controller.axes.moveForward, 1, accuracy: 0.0001)

            var routedStyle: MovementControlStyle?
            let settingsView = WorldInputSettingsView(
                controller: controller,
                onControlStyleChange: { next in
                    routedStyle = next
                    controller.setTouchJoystick(.neutral)
                }
            )
            settingsView.applyControlStyleChange(.dpad)

            XCTAssertEqual(routedStyle, .dpad)
            XCTAssertEqual(controller.touchJoystickState, .neutral)
            XCTAssertEqual(controller.axes.moveForward, 0, accuracy: 0.0001)
            XCTAssertEqual(controller.axes.turnYaw, 0, accuracy: 0.0001)
            XCTAssertFalse(controller.axes.runDetent)
        }

        @MainActor
        func testWorldInputSettingsFallbackControlStyleResetClearsJoystick() {
            let controller = liveController()
            _ = controller.setTouchJoystick(TouchJoystickState(
                forwardDir: 1, strafeDir: 1, turnRate: 0,
                runDetent: true, active: true
            ))
            XCTAssertEqual(controller.axes.moveForward, 1, accuracy: 0.0001)

            let settingsView = WorldInputSettingsView(controller: controller)
            settingsView.applyControlStyleChange(.dpad)

            XCTAssertEqual(controller.touchJoystickState, .neutral)
            XCTAssertEqual(controller.axes.moveForward, 0, accuracy: 0.0001)
            XCTAssertEqual(controller.axes.moveStrafe, 0, accuracy: 0.0001)
            XCTAssertFalse(controller.axes.runDetent)
        }
    #endif
}

// MARK: - Test-only helper

private extension TouchJoystickState {
    /// Build the deadzone-branch state (NEUTRAL with active=true)
    /// without reaching into the file's private `copy(active:)`.
    static func copyForTest(active: Bool) -> TouchJoystickState {
        TouchJoystickState(
            forwardDir: 0, strafeDir: 0, turnRate: 0,
            runDetent: false, active: active
        )
    }
}
