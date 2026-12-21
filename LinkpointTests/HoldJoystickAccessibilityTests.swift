// Linkpoint for iOS — hold/joystick accessibility tests (cycle 511).
//
// Pins Android PR #372 (merge 871ed8f1) in iOS parameters:
// HoldActionAccessibility decisions, VirtualJoystickAccessibility
// key resolution / magnitudes / step pulse, VoiceOver action
// lists. UNVERIFIED-ON-APPLE until Appetize runs them.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class HoldJoystickAccessibilityTests: XCTestCase {
    // MARK: - Hold state machine

    func testHoldStartsOnceAndRepeatsAreIgnored() {
        var hold = HoldActionState()
        XCTAssertEqual(hold.press(.keyboard), .startHold)
        XCTAssertEqual(hold.press(.keyboard), .none)
        XCTAssertTrue(hold.isHeld)
    }

    func testReleaseFromOneSourceKeepsOtherSourceHeld() {
        var hold = HoldActionState()
        XCTAssertEqual(hold.press(.touch), .startHold)
        XCTAssertEqual(hold.press(.keyboard), .none)
        XCTAssertEqual(hold.release(.touch), .none)
        XCTAssertTrue(hold.isHeld)
        XCTAssertEqual(hold.release(.keyboard), .endHold)
        XCTAssertFalse(hold.isHeld)
    }

    func testReleaseIsIdempotent() {
        var hold = HoldActionState()
        XCTAssertEqual(hold.release(.touch), .none)
        _ = hold.press(.touch)
        XCTAssertEqual(hold.release(.touch), .endHold)
        XCTAssertEqual(hold.release(.touch), .none)
    }

    func testForceReleaseAllEndsAnyHoldOnce() {
        var hold = HoldActionState()
        XCTAssertEqual(hold.forceReleaseAll(), .none)
        _ = hold.press(.touch)
        _ = hold.press(.assistiveActivation)
        XCTAssertEqual(hold.forceReleaseAll(), .endHold)
        XCTAssertEqual(hold.forceReleaseAll(), .none)
        XCTAssertFalse(hold.isHeld)
    }

    func testActivationKeysAreSpaceAndReturnOnly() {
        XCTAssertEqual(HoldActivationKey.from(character: " "), .space)
        XCTAssertEqual(HoldActivationKey.from(character: "\r"), .returnKey)
        XCTAssertEqual(HoldActivationKey.from(character: "\n"), .returnKey)
        XCTAssertNil(HoldActivationKey.from(character: "\t"))
        XCTAssertNil(HoldActivationKey.from(character: "w"))
        XCTAssertTrue(HoldActionAccessibility.consumes(key: .space))
        XCTAssertFalse(HoldActionAccessibility.consumes(key: nil))
    }

    func testTargetFloorIs44PointsAndNeverLowered() {
        XCTAssertEqual(
            HoldActionAccessibility.sanitizedTargetDimension(30), 44
        )
        XCTAssertEqual(
            HoldActionAccessibility.sanitizedTargetDimension(64), 64
        )
        XCTAssertEqual(
            HoldActionAccessibility.sanitizedTargetDimension(.nan), 44
        )
        XCTAssertEqual(
            HoldActionAccessibility.sanitizedTargetDimension(-5), 44
        )
    }

    // MARK: - Joystick key mapping

    func testWasdAndArrowMapping() {
        XCTAssertEqual(JoystickDirection.from(character: "w"), .forward)
        XCTAssertEqual(JoystickDirection.from(character: "S"), .backward)
        XCTAssertEqual(JoystickDirection.from(character: "a"), .left)
        XCTAssertEqual(JoystickDirection.from(character: "D"), .right)
        XCTAssertNil(JoystickDirection.from(character: "q"))
        XCTAssertEqual(JoystickDirection.from(arrow: .up), .forward)
        XCTAssertEqual(JoystickDirection.from(arrow: .down), .backward)
        XCTAssertEqual(JoystickDirection.from(arrow: .left), .left)
        XCTAssertEqual(JoystickDirection.from(arrow: .right), .right)
    }

    func testResolveForwardWalkAndShiftRun() {
        let walk = VirtualJoystickAccessibility.resolveKeysState(
            pressedDirections: [.forward], horizontalMode: .turn,
            shiftHeld: false
        )
        XCTAssertEqual(walk.state.forwardDir, 1)
        XCTAssertFalse(walk.state.runDetent)
        XCTAssertTrue(walk.state.active)
        XCTAssertEqual(walk.knob.y, 0.65, accuracy: 0.0001)
        XCTAssertEqual(walk.knob.x, 0, accuracy: 0.0001)

        let run = VirtualJoystickAccessibility.resolveKeysState(
            pressedDirections: [.forward], horizontalMode: .turn,
            shiftHeld: true
        )
        XCTAssertTrue(run.state.runDetent)
        XCTAssertEqual(run.knob.y, 1.0, accuracy: 0.0001)
    }

    func testOpposingDirectionsCancelToNeutral() {
        let resolved = VirtualJoystickAccessibility.resolveKeysState(
            pressedDirections: [.forward, .backward, .left, .right],
            horizontalMode: .strafe, shiftHeld: true
        )
        XCTAssertEqual(resolved.state, .neutral)
        XCTAssertEqual(resolved.knob.x, 0, accuracy: 0.0001)
        XCTAssertEqual(resolved.knob.y, 0, accuracy: 0.0001)
    }

    func testTurnModeLeftIsPositiveTurnRate() {
        let resolved = VirtualJoystickAccessibility.resolveKeysState(
            pressedDirections: [.left], horizontalMode: .turn,
            shiftHeld: true
        )
        XCTAssertEqual(resolved.state.turnRate, 1)
        XCTAssertEqual(resolved.state.strafeDir, 0)
        // Shift alone with a pure turn is not a run detent.
        XCTAssertFalse(resolved.state.runDetent)
        XCTAssertEqual(resolved.knob.x, -0.65, accuracy: 0.0001)
    }

    func testStrafeModeRightIsNegativeStrafe() {
        let resolved = VirtualJoystickAccessibility.resolveKeysState(
            pressedDirections: [.right], horizontalMode: .strafe,
            shiftHeld: true
        )
        XCTAssertEqual(resolved.state.strafeDir, -1)
        XCTAssertEqual(resolved.state.turnRate, 0)
        XCTAssertTrue(resolved.state.runDetent)
        XCTAssertEqual(resolved.knob.x, 1.0, accuracy: 0.0001)
    }

    func testDiagonalForwardLeft() {
        let resolved = VirtualJoystickAccessibility.resolveKeysState(
            pressedDirections: [.forward, .left],
            horizontalMode: .strafe, shiftHeld: false
        )
        XCTAssertEqual(resolved.state.forwardDir, 1)
        XCTAssertEqual(resolved.state.strafeDir, 1)
        XCTAssertEqual(resolved.knob.x, -0.65, accuracy: 0.0001)
        XCTAssertEqual(resolved.knob.y, 0.65, accuracy: 0.0001)
    }

    // MARK: - VoiceOver actions + discrete step

    private var labels: VirtualJoystickActionLabels {
        VirtualJoystickActionLabels(
            moveForward: "Move forward", moveBackward: "Move backward",
            turnLeft: "Turn left", turnRight: "Turn right",
            strafeLeft: "Strafe left", strafeRight: "Strafe right",
            switchToDpad: "Switch to D-Pad"
        )
    }

    func testTurnActionsOrderAndLabels() {
        let actions = VirtualJoystickAccessibility.accessibilityActions(
            horizontalMode: .turn, labels: labels,
            offersSwitchToDpad: true
        )
        XCTAssertEqual(actions.map(\.label), [
            "Move forward", "Move backward", "Turn left",
            "Turn right", "Switch to D-Pad",
        ])
        XCTAssertEqual(actions.last?.action, .switchToDpad)
    }

    func testStrafeActionsWithoutSwitch() {
        let actions = VirtualJoystickAccessibility.accessibilityActions(
            horizontalMode: .strafe, labels: labels,
            offersSwitchToDpad: false
        )
        XCTAssertEqual(actions.map(\.label), [
            "Move forward", "Move backward", "Strafe left",
            "Strafe right",
        ])
        XCTAssertEqual(actions[2].action, .step(.left))
    }

    func testDiscreteStepIsWalkPulseState() {
        XCTAssertEqual(
            VirtualJoystickAccessibility.defaultStepPulseMs, 350
        )
        let step = VirtualJoystickAccessibility.discreteStepState(
            direction: .forward, horizontalMode: .turn
        )
        XCTAssertEqual(step.state.forwardDir, 1)
        XCTAssertFalse(step.state.runDetent)
        XCTAssertEqual(step.knob.y, 0.65, accuracy: 0.0001)
    }

    // MARK: - Tracked keyboard state

    func testKeyboardStateShiftOrderIndependentAndReset() {
        var keys = JoystickKeyboardState()
        keys.setShiftHeld(true)
        keys.keyDown(.forward)
        XCTAssertTrue(keys.resolve(horizontalMode: .turn).state.runDetent)
        keys.keyUp(.forward)
        XCTAssertEqual(
            keys.resolve(horizontalMode: .turn).state, .neutral
        )
        keys.keyDown(.left)
        keys.resetToNeutral()
        XCTAssertFalse(keys.shiftHeld)
        XCTAssertEqual(
            keys.resolve(horizontalMode: .turn).state, .neutral
        )
    }

    func testKeyboardStateDiagonalAndShiftToggle() {
        var keys = JoystickKeyboardState()
        keys.keyDown(.forward)
        keys.keyDown(.right)
        let walk = keys.resolve(horizontalMode: .strafe)
        XCTAssertEqual(walk.state.forwardDir, 1)
        XCTAssertEqual(walk.state.strafeDir, -1)
        XCTAssertFalse(walk.state.runDetent)
        XCTAssertEqual(walk.knob.x, 0.65, accuracy: 0.0001)
        XCTAssertEqual(walk.knob.y, 0.65, accuracy: 0.0001)

        keys.setShiftHeld(true)
        let run = keys.resolve(horizontalMode: .strafe)
        XCTAssertTrue(run.state.runDetent)
        XCTAssertEqual(run.knob.x, 1.0, accuracy: 0.0001)
        XCTAssertEqual(run.knob.y, 1.0, accuracy: 0.0001)

        keys.setShiftHeld(false)
        keys.keyUp(.forward)
        let strafeOnly = keys.resolve(horizontalMode: .strafe)
        XCTAssertEqual(strafeOnly.state.forwardDir, 0)
        XCTAssertEqual(strafeOnly.state.strafeDir, -1)
        XCTAssertFalse(strafeOnly.state.runDetent)

        keys.resetToNeutral()
        XCTAssertTrue(keys.pressedDirections.isEmpty)
        XCTAssertEqual(keys.resolve(horizontalMode: .strafe).state, .neutral)
    }
}
