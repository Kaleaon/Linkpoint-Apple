// Mirror cycle 415 (STAGED) — XCTest mirror of Android
// CameraRigCouplingTest.kt (96331384, blob c0ed596d). Not executed:
// no Xcode on this VM — Apple proof pending. The resolveMono
// eye-behind-head assertions are omitted (pose resolution is not in
// this staged chunk; see LANDING-NOTE) — everything else mirrors.

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class CameraRigCouplingPolicyTests: XCTestCase {
    func testFollowTurnsAvatarOnDragThenSettlesThenIdle() {
        var rig = CameraRigCouplingState()
        rig.enterMovementFollow(avatarYaw: 0)
        XCTAssertEqual(rig.mode, .follow)
        XCTAssertTrue(rig.mode.couplesAvatarHeading)
        XCTAssertEqual(rig.lockedYawOffset, 0, accuracy: 1e-5)

        rig.handleTouchDrag(deltaX: -60, deltaY: 0)
        XCTAssertGreaterThan(rig.yaw, 0.2)

        let turn = CameraRigCouplingPolicy.resolveMovementStep(
            mode: rig.mode, cameraYaw: rig.yaw,
            lockedYawOffset: rig.lockedYawOffset, currentAvatarYaw: 0,
            lastDispatchedAvatarYaw: 0, hasMovementInput: false,
            explicitTurn: 0, stateChanged: false, moveRefreshDue: false,
            autoPilotIdle: true, cameraTurnPulseActive: false
        )
        XCTAssertTrue(turn.shouldDispatch)
        XCTAssertEqual(turn.avatarYaw, rig.yaw, accuracy: 1e-4)
        XCTAssertEqual(turn.effectiveTurn, 1)

        let settle = CameraRigCouplingPolicy.resolveMovementStep(
            mode: rig.mode, cameraYaw: rig.yaw,
            lockedYawOffset: rig.lockedYawOffset,
            currentAvatarYaw: turn.avatarYaw,
            lastDispatchedAvatarYaw: turn.avatarYaw,
            hasMovementInput: false, explicitTurn: 0,
            stateChanged: false, moveRefreshDue: false,
            autoPilotIdle: true, cameraTurnPulseActive: true
        )
        XCTAssertTrue(settle.shouldDispatch)
        XCTAssertEqual(settle.effectiveTurn, 0)

        let idle = CameraRigCouplingPolicy.resolveMovementStep(
            mode: rig.mode, cameraYaw: rig.yaw,
            lockedYawOffset: rig.lockedYawOffset,
            currentAvatarYaw: turn.avatarYaw,
            lastDispatchedAvatarYaw: turn.avatarYaw,
            hasMovementInput: false, explicitTurn: 0,
            stateChanged: false, moveRefreshDue: false,
            autoPilotIdle: true, cameraTurnPulseActive: false
        )
        XCTAssertFalse(idle.shouldDispatch)
        XCTAssertEqual(idle.effectiveTurn, 0)
    }

    func testCameraOnlyPanAndOrbitNeverTurnAvatar() {
        var rig = CameraRigCouplingState()
        let avatarYaw: Float = 0.75
        rig.enterMovementFollow(avatarYaw: avatarYaw)
        rig.enterCameraOnlyPan()
        XCTAssertEqual(rig.mode, .cameraPan)
        XCTAssertFalse(rig.mode.couplesAvatarHeading)
        let yawBefore = rig.yaw
        rig.handleTouchDrag(deltaX: 120, deltaY: -80)
        XCTAssertEqual(rig.yaw, yawBefore, accuracy: 1e-5)
        XCTAssertTrue(abs(rig.freeOffset.x) > 1e-3 || abs(rig.freeOffset.y) > 1e-3)
        XCTAssertGreaterThan(abs(rig.freeOffset.z), 1e-3)

        let panStep = CameraRigCouplingPolicy.resolveMovementStep(
            mode: rig.mode, cameraYaw: rig.yaw,
            lockedYawOffset: rig.lockedYawOffset,
            currentAvatarYaw: avatarYaw,
            lastDispatchedAvatarYaw: avatarYaw, hasMovementInput: false,
            explicitTurn: 0, stateChanged: false, moveRefreshDue: false,
            autoPilotIdle: true, cameraTurnPulseActive: false
        )
        XCTAssertFalse(panStep.shouldDispatch)
        XCTAssertEqual(panStep.effectiveTurn, 0)
        XCTAssertEqual(panStep.avatarYaw, avatarYaw, accuracy: 1e-5)

        rig.enterCameraOnlyOrbit()
        XCTAssertEqual(rig.mode, .freeOrbit)
        rig.handleTouchDrag(deltaX: -200, deltaY: 40)
        XCTAssertGreaterThan(
            abs(CameraRigCouplingPolicy.wrapAngle(rig.yaw - avatarYaw)), 0.5
        )
        XCTAssertEqual(rig.avatarHeadingForMovement(currentAvatarYaw: avatarYaw),
                       avatarYaw, accuracy: 1e-5)
    }

    func testSnapPresetsDeterministicAndDecoupling() {
        var rig = CameraRigCouplingState()
        let avatarYaw: Float = 1.0
        rig.snapToPreset(.front, avatarYaw: avatarYaw)
        let frontYaw = rig.yaw
        XCTAssertEqual(rig.mode, .freeOrbit)
        XCTAssertEqual(frontYaw,
                       CameraRigCouplingPolicy.wrapAngle(avatarYaw + Float.pi),
                       accuracy: 1e-4)
        rig.snapToPreset(.front, avatarYaw: avatarYaw)
        XCTAssertEqual(rig.yaw, frontYaw, accuracy: 1e-5)

        rig.snapToPreset(.left, avatarYaw: avatarYaw)
        XCTAssertEqual(rig.mode, .freeOrbit)
        rig.snapToPreset(.right, avatarYaw: avatarYaw)
        XCTAssertEqual(rig.mode, .freeOrbit)

        rig.snapToPreset(.shoulder, avatarYaw: avatarYaw)
        XCTAssertEqual(rig.mode, .follow)
        XCTAssertEqual(rig.avatarHeadingForMovement(currentAvatarYaw: avatarYaw),
                       avatarYaw, accuracy: 1e-4)

        rig.snapToPreset(.overhead, avatarYaw: avatarYaw)
        XCTAssertEqual(rig.mode, .follow)
        XCTAssertEqual(rig.distance, 12.0, accuracy: 1e-4)

        rig.resetToDefault(avatarYaw: avatarYaw)
        XCTAssertEqual(rig.mode, .follow)
        XCTAssertEqual(rig.yaw, avatarYaw, accuracy: 1e-4)
        XCTAssertEqual(rig.lockedYawOffset, 0, accuracy: 1e-5)
        XCTAssertEqual(rig.pitch, CameraRigCouplingPolicy.defaultPitch, accuracy: 1e-4)
        XCTAssertEqual(rig.distance, CameraRigCouplingPolicy.defaultDistance, accuracy: 1e-4)
        XCTAssertEqual(rig.freeOffset, .zero)
    }

    func testCustomSnapAngleRoundTripAndMalformed() {
        var rig = CameraRigCouplingState()
        let avatarYaw: Float = -0.6
        rig.enterCameraOnlyOrbit()
        rig.yaw = CameraRigCouplingPolicy.wrapAngle(avatarYaw + 1.25)
        rig.pitch = 0.55
        rig.distance = 9.25
        let captured = rig.captureCustomAngle(avatarYaw: avatarYaw)
        let parsed = CameraSnapAngle.parse(captured.serialize())
        XCTAssertNotNil(parsed)
        XCTAssertEqual(parsed?.yawOffsetRad ?? 0, captured.yawOffsetRad, accuracy: 1e-4)
        XCTAssertEqual(parsed?.decouplesAvatar, captured.decouplesAvatar)

        rig.resetToDefault(avatarYaw: 2.0)
        rig.snapToCustomAngle(parsed!, avatarYaw: 2.0)
        XCTAssertEqual(rig.mode, .freeOrbit)
        XCTAssertEqual(rig.yaw,
                       CameraRigCouplingPolicy.wrapAngle(2.0 + 1.25),
                       accuracy: 1e-4)

        XCTAssertNil(CameraSnapAngle.parse(""))
        XCTAssertNil(CameraSnapAngle.parse("bad|data"))
        XCTAssertNil(CameraSnapAngle.parse("NaN|0.2|5.0|1"))
        XCTAssertNil(CameraSnapAngle.parse("0.2|0.2|5.0|maybe"))
        let clamped = CameraSnapAngle.parse("0.0|9.0|500.0|0")
        XCTAssertEqual(clamped?.pitchRad ?? 0, 1.42, accuracy: 1e-4)
        XCTAssertEqual(clamped?.distanceMeters ?? 0,
                       CameraRigCouplingPolicy.maxDistance, accuracy: 1e-4)
        XCTAssertEqual(clamped?.decouplesAvatar, false)
    }

    // Mirror cycle 504 — Android PR #324 pitch normalization.
    func testOrbitDeltaPitchTiltsUpInEveryMode() {
        for target in CameraRigMode.allCases {
            var rig = CameraRigCouplingState(mode: target, pitch: 0)
            rig.orbit(deltaYaw: 0, deltaPitch: 0.2)
            if target == .mouselook {
                XCTAssertEqual(rig.pitch, 0.2, accuracy: 1e-5)
            } else {
                XCTAssertEqual(rig.pitch, -0.2, accuracy: 1e-5)
            }
        }
        var follow = CameraRigCouplingState(mode: .follow, pitch: 0.2)
        follow.orbit(deltaYaw: 0, deltaPitch: 0.1)
        XCTAssertEqual(follow.pitch, 0.1, accuracy: 1e-5)
        follow.orbit(deltaYaw: 0, deltaPitch: 5)
        XCTAssertEqual(follow.pitch, -0.45, accuracy: 1e-5)
        follow.orbit(deltaYaw: 0, deltaPitch: -5)
        XCTAssertEqual(follow.pitch, 1.42, accuracy: 1e-5)
        follow.mode = .mouselook
        XCTAssertEqual(follow.pitch, -1.2, accuracy: 1e-5)
        follow.orbit(deltaYaw: 0, deltaPitch: -5)
        XCTAssertEqual(follow.pitch, -1.42, accuracy: 1e-5)
    }

    func testTouchDragUpLooksUpInOrbitAndMouselook() {
        for target in [CameraRigMode.follow, .freeOrbit, .mouselook] {
            var rig = CameraRigCouplingState(mode: target, pitch: 0)
            rig.handleTouchDrag(deltaX: 0, deltaY: -60)
            // deltaPitch = +0.24; stored sign flips outside mouselook.
            XCTAssertEqual(rig.pitch, target == .mouselook ? 0.24 : -0.24,
                           accuracy: 1e-5)
        }
    }

    func testModeTransitionsNegateAndClampExactlyOnce() {
        var rig = CameraRigCouplingState(mode: .follow, pitch: 0.32)
        rig.mode = .mouselook
        XCTAssertEqual(rig.pitch, -0.32, accuracy: 1e-5)
        rig.mode = .mouselook
        XCTAssertEqual(rig.pitch, -0.32, accuracy: 1e-5)
        rig.mode = .follow
        XCTAssertEqual(rig.pitch, 0.32, accuracy: 1e-5)
        rig.pitch = 1.4
        rig.mode = .mouselook
        XCTAssertEqual(rig.pitch, -1.2, accuracy: 1e-5)
        rig.pitch = 0.9
        rig.mode = .follow
        XCTAssertEqual(rig.pitch, -0.45, accuracy: 1e-5)
        // Non-mouselook to non-mouselook never flips.
        rig.pitch = 0.32
        rig.mode = .freeOrbit
        XCTAssertEqual(rig.pitch, 0.32, accuracy: 1e-5)
        rig.mode = .cameraPan
        XCTAssertEqual(rig.pitch, 0.32, accuracy: 1e-5)
    }

    func testTransitionHelpersDoNotDoubleNegate() {
        var rig = CameraRigCouplingState(mode: .follow, pitch: 0.32,
                                         distance: CameraRigCouplingPolicy.minDistance)
        rig.zoom(deltaMeters: -0.5)
        XCTAssertEqual(rig.mode, .mouselook)
        XCTAssertEqual(rig.pitch, -0.32, accuracy: 1e-5)
        rig.zoom(deltaMeters: 0.5)
        XCTAssertEqual(rig.mode, .follow)
        XCTAssertEqual(rig.pitch, 0.32, accuracy: 1e-5)

        rig = CameraRigCouplingState(mode: .mouselook, pitch: -0.32)
        rig.pan(deltaRight: 0.5, deltaUp: 0)
        XCTAssertEqual(rig.mode, .cameraPan)
        XCTAssertEqual(rig.pitch, 0.32, accuracy: 1e-5)

        rig = CameraRigCouplingState(mode: .mouselook, pitch: -0.32)
        rig.enterMovementFollow(avatarYaw: 0.4)
        XCTAssertEqual(rig.mode, .follow)
        XCTAssertEqual(rig.pitch, 0.32, accuracy: 1e-5)

        rig = CameraRigCouplingState(mode: .mouselook, pitch: -0.32)
        rig.enterCameraOnlyOrbit()
        XCTAssertEqual(rig.mode, .freeOrbit)
        XCTAssertEqual(rig.pitch, 0.32, accuracy: 1e-5)

        rig = CameraRigCouplingState(mode: .mouselook, pitch: -0.32)
        rig.enterCameraOnlyPan()
        XCTAssertEqual(rig.mode, .cameraPan)
        XCTAssertEqual(rig.pitch, 0.32, accuracy: 1e-5)

        rig.cycleMode()
        XCTAssertEqual(rig.mode, .mouselook)
        XCTAssertEqual(rig.pitch, -0.32, accuracy: 1e-5)
        rig.cycleMode()
        XCTAssertEqual(rig.mode, .follow)
        XCTAssertEqual(rig.pitch, 0.32, accuracy: 1e-5)

        rig = CameraRigCouplingState(mode: .follow, pitch: 0.32)
        rig.toggleMouselook()
        XCTAssertEqual(rig.pitch, -0.32, accuracy: 1e-5)
        rig.toggleMouselook()
        XCTAssertEqual(rig.pitch, 0.32, accuracy: 1e-5)
    }

    func testRawRestoreAndCaptureCustomAngle() {
        var dst = CameraRigCouplingState(mode: .follow, pitch: 0.5)
        dst.copyPose(from: CameraRigCouplingState(mode: .mouselook, pitch: -0.32))
        XCTAssertEqual(dst.mode, .mouselook)
        XCTAssertEqual(dst.pitch, -0.32, accuracy: 1e-5)
        dst.restoreRawPose(mode: .follow, yaw: 0.2, pitch: 0.38, distance: 5)
        XCTAssertEqual(dst.mode, .follow)
        XCTAssertEqual(dst.pitch, 0.38, accuracy: 1e-5)
        dst.restoreRawPose(mode: .mouselook, yaw: 0.2, pitch: -0.38, distance: 2)
        XCTAssertEqual(dst.pitch, -0.38, accuracy: 1e-5)

        let ml = CameraRigCouplingState(mode: .mouselook, yaw: 0.5, pitch: -0.35)
        let captured = ml.captureCustomAngle(avatarYaw: 0.5)
        XCTAssertEqual(captured.pitchRad, 0.35, accuracy: 1e-5)
        XCTAssertFalse(captured.decouplesAvatar)
        var restored = CameraRigCouplingState()
        restored.snapToCustomAngle(captured, avatarYaw: 0.5)
        XCTAssertEqual(restored.mode, .follow)
        XCTAssertEqual(restored.pitch, 0.35, accuracy: 1e-5)
    }

    func testNonFinitePitchAndDeltasGuarded() {
        var rig = CameraRigCouplingState(mode: .follow, pitch: 0.32)
        rig.orbit(deltaYaw: .nan, deltaPitch: .infinity)
        XCTAssertEqual(rig.pitch, 0.32, accuracy: 1e-5)
        XCTAssertTrue(rig.yaw.isFinite)
        rig.pitch = .nan
        rig.mode = .mouselook
        XCTAssertEqual(rig.pitch, 0, accuracy: 1e-5)
    }

    func testDisableCameraConstraintsLiftsDistanceClampTo512Meters() {
        XCTAssertEqual(
            CameraRigCouplingPolicy.effectiveMaxDistance(constraintsDisabled: false),
            CameraRigCouplingPolicy.maxDistance,
            accuracy: 1e-5
        )
        XCTAssertEqual(
            CameraRigCouplingPolicy.effectiveMaxDistance(constraintsDisabled: true),
            CameraRigCouplingPolicy.unconstrainedMaxDistance,
            accuracy: 1e-5
        )
        XCTAssertEqual(CameraRigCouplingPolicy.unconstrainedMaxDistance, 512, accuracy: 1e-5)

        // Default constrained zoom clamps at 64 m.
        var rig = CameraRigCouplingState(mode: .freeOrbit, distance: 10)
        rig.zoom(deltaMeters: 200)
        XCTAssertEqual(rig.distance, CameraRigCouplingPolicy.maxDistance, accuracy: 1e-4)

        // Unconstrained zoom reaches up to 512 m and clamps beyond 512 m.
        rig.zoom(deltaMeters: 200, constraintsDisabled: true)
        XCTAssertEqual(rig.distance, 264, accuracy: 1e-4)
        rig.zoom(deltaMeters: 1000, constraintsDisabled: true)
        XCTAssertEqual(rig.distance, 512, accuracy: 1e-4)

        // Capture, serialize, parse, and snap custom angle preserve 250 m when unconstrained,
        // and clamp to 64 m when constrained.
        rig.distance = 250
        let unconstrainedCapture = rig.captureCustomAngle(avatarYaw: 0, constraintsDisabled: true)
        XCTAssertEqual(unconstrainedCapture.distanceMeters, 250, accuracy: 1e-4)
        let constrainedCapture = rig.captureCustomAngle(avatarYaw: 0, constraintsDisabled: false)
        XCTAssertEqual(constrainedCapture.distanceMeters, 64, accuracy: 1e-4)

        let parsedUnconstrained = CameraSnapAngle.parse(
            unconstrainedCapture.serialize(),
            constraintsDisabled: true
        )
        XCTAssertEqual(parsedUnconstrained?.distanceMeters ?? 0, 250, accuracy: 1e-4)
        let parsedClamped = CameraSnapAngle.parse("0.0|0.2|900.0|1", constraintsDisabled: true)
        XCTAssertEqual(parsedClamped?.distanceMeters ?? 0, 512, accuracy: 1e-4)
        let parsedDefault = CameraSnapAngle.parse("0.0|0.2|900.0|1")
        XCTAssertEqual(parsedDefault?.distanceMeters ?? 0, 64, accuracy: 1e-4)

        var restored = CameraRigCouplingState()
        restored.snapToCustomAngle(unconstrainedCapture, avatarYaw: 0, constraintsDisabled: true)
        XCTAssertEqual(restored.distance, 250, accuracy: 1e-4)
        restored.snapToCustomAngle(unconstrainedCapture, avatarYaw: 0, constraintsDisabled: false)
        XCTAssertEqual(restored.distance, 64, accuracy: 1e-4)

        // Re-enabling constraints while zoomed past 64 m clamps cleanly on the next zoom step.
        rig.distance = 300
        rig.zoom(deltaMeters: 0, constraintsDisabled: false)
        XCTAssertEqual(rig.distance, 64, accuracy: 1e-4)

        // Non-finite zoom deltas and distances never produce NaN.
        rig.distance = 120
        rig.zoom(deltaMeters: .nan, constraintsDisabled: true)
        rig.zoom(deltaMeters: .infinity, constraintsDisabled: true)
        XCTAssertEqual(rig.distance, 120, accuracy: 1e-4)
        rig.distance = .nan
        rig.zoom(deltaMeters: 5, constraintsDisabled: true)
        XCTAssertEqual(rig.distance, CameraRigCouplingPolicy.defaultDistance + 5, accuracy: 1e-4)

        // resetToDefault always returns to defaultDistance (7.5 m) behind the avatar.
        rig.distance = 400
        rig.resetToDefault(avatarYaw: 0.5)
        XCTAssertEqual(rig.mode, .follow)
        XCTAssertEqual(rig.distance, CameraRigCouplingPolicy.defaultDistance, accuracy: 1e-4)
        XCTAssertEqual(rig.distance, 7.5, accuracy: 1e-4)
    }

    func testFocusOnWorldPointAndClearingTransitions() {
        var rig = CameraRigCouplingState(mode: .follow, yaw: 0, pitch: 0.32, distance: 7.5)
        rig.focusOnWorldPoint(
            targetX: 150,
            targetY: 140,
            targetZ: 30,
            avatarX: 128,
            avatarY: 128,
            avatarZ: 25,
            avatarHeadHeight: 1.65
        )
        XCTAssertEqual(rig.mode, .freeOrbit)
        XCTAssertTrue(rig.hasFocusTarget)
        XCTAssertEqual(rig.freeOffset.x, 22, accuracy: 1e-4)
        XCTAssertEqual(rig.freeOffset.y, 12, accuracy: 1e-4)
        XCTAssertEqual(rig.freeOffset.z, 3.35, accuracy: 1e-4)
        XCTAssertEqual(rig.distance, CameraRigCouplingPolicy.defaultFocusDistance, accuracy: 1e-4)

        // Non-finite target is ignored without corrupting state.
        rig.focusOnWorldPoint(
            targetX: .nan,
            targetY: 0,
            targetZ: 0,
            avatarX: 128,
            avatarY: 128,
            avatarZ: 25
        )
        XCTAssertTrue(rig.hasFocusTarget)
        XCTAssertEqual(rig.freeOffset.x, 22, accuracy: 1e-4)

        // Movement follow clears focus and resets freeOffset.
        rig.enterMovementFollow(avatarYaw: 0.5)
        XCTAssertEqual(rig.mode, .follow)
        XCTAssertFalse(rig.hasFocusTarget)
        XCTAssertEqual(rig.freeOffset, .zero)

        // Region-change clear also clears focus and resets freeOffset.
        rig.focusOnWorldPoint(
            targetX: 160,
            targetY: 160,
            targetZ: 40,
            avatarX: 128,
            avatarY: 128,
            avatarZ: 25
        )
        XCTAssertTrue(rig.hasFocusTarget)
        rig.clearFocusTarget(avatarYaw: 1.0)
        XCTAssertEqual(rig.mode, .follow)
        XCTAssertFalse(rig.hasFocusTarget)
        XCTAssertEqual(rig.freeOffset, .zero)
    }
}
