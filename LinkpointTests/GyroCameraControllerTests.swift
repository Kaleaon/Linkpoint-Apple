// Mirror cycle 561 — XCTest mirror of Android
// GyroCameraControllerTest.kt (PR #487, merge 4d6b86a5) plus the
// CameraRig.applyGyroDelta contract and iOS sensitivity validation.
// Not executed here: no Xcode on this VM — UNVERIFIED-ON-APPLE,
// Appetize owed (G-561-2).

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class GyroCameraControllerTests: XCTestCase {
    func testOrientationRemappingConsistentAcrossAllOrientations() {
        for orientation in GyroInterfaceOrientation.allCases {
            var state = GyroCameraState()
            XCTAssertTrue(state.start(hasSensor: true))
            XCTAssertNil(state.process(
                rotationMatrix: deviceMatrix(yawOffset: 0, pitch: 0,
                                             orientation: orientation),
                orientation: orientation
            ),
            "baseline must not emit for \(orientation)")
            let delta = state.process(
                rotationMatrix: deviceMatrix(yawOffset: 0.20, pitch: 0.18,
                                             orientation: orientation),
                orientation: orientation
            )
            XCTAssertNotNil(delta, "expected one delta for \(orientation)")
            XCTAssertGreaterThan(delta?.deltaYaw ?? 0, 0.05,
                                 "pan left is +yaw for \(orientation)")
            XCTAssertGreaterThan(delta?.deltaPitch ?? 0, 0.04,
                                 "tilt up is +pitch for \(orientation)")

            let axis = GyroCameraPolicy.axes(for: orientation)
            let remapped = GyroCameraPolicy.remapMatrix(
                deviceMatrix(yawOffset: 0.20, pitch: 0.18,
                             orientation: orientation),
                axisX: axis.x, axisY: axis.y
            )
            XCTAssertNotNil(remapped)
            let sample = GyroCameraPolicy.extractYawPitch(remapped ?? [])
            XCTAssertEqual(sample.yawRad, Double.pi / 2 + 0.20, accuracy: 1e-9)
            XCTAssertEqual(sample.pitchRad, 0.18, accuracy: 1e-9)
        }
    }

    func testDeadzoneSuppressesTremorAndRecenterRebaselines() {
        var state = GyroCameraState()
        state.start(hasSensor: true)
        XCTAssertNil(state.process(
            rotationMatrix: deviceMatrix(yawOffset: 0, pitch: 0,
                                         orientation: .portrait),
            orientation: .portrait
        ))
        XCTAssertNil(state.process(
            rotationMatrix: deviceMatrix(yawOffset: 0.0005, pitch: -0.0005,
                                         orientation: .portrait),
            orientation: .portrait
        ), "sub-deadzone tremor suppressed")
        XCTAssertNotNil(state.process(
            rotationMatrix: deviceMatrix(yawOffset: 0.30, pitch: 0.15,
                                         orientation: .portrait),
            orientation: .portrait
        ))
        state.recenter()
        XCTAssertTrue(state.isAtReferencePose)
        XCTAssertNil(state.process(
            rotationMatrix: deviceMatrix(yawOffset: 0.30, pitch: 0.15,
                                         orientation: .portrait),
            orientation: .portrait
        ), "no jump after recenter")
    }

    func testOrientationChangeRebaselinesWithoutJump() {
        var state = GyroCameraState()
        state.start(hasSensor: true)
        XCTAssertNil(state.process(
            rotationMatrix: deviceMatrix(yawOffset: 0, pitch: 0,
                                         orientation: .portrait),
            orientation: .portrait
        ))
        XCTAssertNil(state.process(
            rotationMatrix: deviceMatrix(yawOffset: 0.5, pitch: 0.2,
                                         orientation: .landscapeRight),
            orientation: .landscapeRight
        ))
    }

    func testLifecycleIdempotentAndMissingSensorNeverTracks() {
        var state = GyroCameraState()
        XCTAssertFalse(state.start(hasSensor: false))
        XCTAssertFalse(state.isTracking)
        XCTAssertTrue(state.start(hasSensor: true))
        XCTAssertTrue(state.start(hasSensor: true))
        XCTAssertTrue(state.isTracking)
        state.stop()
        state.stop()
        XCTAssertFalse(state.isTracking)
        XCTAssertNil(state.process(
            rotationMatrix: deviceMatrix(yawOffset: 0.3, pitch: 0,
                                         orientation: .portrait),
            orientation: .portrait
        ), "stopped state emits nothing")
    }

    func testSensitivityValidationRejectsNonFiniteAndClamps() {
        XCTAssertEqual(GyroCameraPolicy.validatedSensitivity(.nan), 1.0)
        XCTAssertEqual(GyroCameraPolicy.validatedSensitivity(.infinity), 1.0)
        XCTAssertEqual(GyroCameraPolicy.validatedSensitivity(-.infinity), 1.0)
        XCTAssertEqual(GyroCameraPolicy.validatedSensitivity(0), 0.25)
        XCTAssertEqual(GyroCameraPolicy.validatedSensitivity(99), 2.0)
        XCTAssertEqual(GyroCameraPolicy.validatedSensitivity(1.5), 1.5)

        var state = GyroCameraState()
        state.setSensitivity(.nan)
        XCTAssertEqual(state.sensitivity, 1.0)
        state.setSensitivity(2.0)
        state.start(hasSensor: true)
        _ = state.process(rotationMatrix: deviceMatrix(
            yawOffset: 0, pitch: 0, orientation: .portrait
        ),
        orientation: .portrait)
        let delta = state.process(rotationMatrix: deviceMatrix(
            yawOffset: 0.20, pitch: 0, orientation: .portrait
        ),
        orientation: .portrait)
        // Smoothed 0.35 * 0.20 = 0.07 raw, doubled by sensitivity.
        XCTAssertEqual(delta?.deltaYaw ?? 0, 0.14, accuracy: 1e-9)
    }

    func testMalformedMatrixRejected() {
        var state = GyroCameraState()
        state.start(hasSensor: true)
        XCTAssertNil(state.process(rotationMatrix: [1, 0, 0],
                                   orientation: .portrait))
        XCTAssertNil(state.process(
            rotationMatrix: [Double](repeating: .nan, count: 9),
            orientation: .portrait
        ))
        XCTAssertNil(GyroCameraPolicy.remapMatrix(
            [Double](repeating: 0, count: 9), axisX: 1, axisY: 1
        ))
    }

    func testRigApplyGyroDeltaPitchLimitsAndFiniteGuard() {
        var rig = GyroCameraRigState()
        XCTAssertFalse(rig.applyGyroDelta(deltaYaw: .nan, deltaPitch: 0.1))
        XCTAssertFalse(rig.applyGyroDelta(deltaYaw: 0, deltaPitch: 0))
        XCTAssertEqual(rig.sitCameraClearCount, 0)
        // Orbit: pitch sign flips, floor -0.45.
        XCTAssertTrue(rig.applyGyroDelta(deltaYaw: 0.1, deltaPitch: 2.0))
        XCTAssertEqual(rig.yaw, 0.1, accuracy: 1e-12)
        XCTAssertEqual(rig.pitch, -0.45, accuracy: 1e-12)
        XCTAssertEqual(rig.sitCameraClearCount, 1)
        // Mouselook: pitch follows delta, ceiling 1.42.
        rig.isMouselook = true
        rig.pitch = 0
        XCTAssertTrue(rig.applyGyroDelta(deltaYaw: 0, deltaPitch: 2.0))
        XCTAssertEqual(rig.pitch, 1.42, accuracy: 1e-12)
    }

    func testPreferencesDefaultOffAndRoundTripValidated() throws {
        let suite = try XCTUnwrap(UserDefaults(suiteName: "gyro561-tests"))
        suite.removePersistentDomain(forName: "gyro561-tests")
        let loaded = GyroCameraPreferences.load(from: suite)
        XCTAssertFalse(loaded.enabled)
        XCTAssertEqual(loaded.sensitivity, 1.0)
        GyroCameraPreferences(enabled: true, sensitivity: 99).save(to: suite)
        let reloaded = GyroCameraPreferences.load(from: suite)
        XCTAssertTrue(reloaded.enabled)
        XCTAssertEqual(reloaded.sensitivity, 2.0)
        suite.removePersistentDomain(forName: "gyro561-tests")
    }

    func testTrackingAndRecenterGates() {
        XCTAssertTrue(GyroCameraPolicy.shouldTrack(
            isActive: true, enabled: true, stereoEnabled: false,
            sceneActive: true
        ))
        XCTAssertFalse(GyroCameraPolicy.shouldTrack(
            isActive: true, enabled: true, stereoEnabled: true,
            sceneActive: true
        ))
        XCTAssertFalse(GyroCameraPolicy.shouldTrack(
            isActive: true, enabled: true, stereoEnabled: false,
            sceneActive: false
        ))
        XCTAssertTrue(GyroCameraPolicy.shouldShowRecenter(
            enabled: true, stereoEnabled: false, hasSensor: true,
            phototoolsGyroActive: false
        ))
        XCTAssertFalse(GyroCameraPolicy.shouldShowRecenter(
            enabled: true, stereoEnabled: false, hasSensor: false,
            phototoolsGyroActive: false
        ))
        XCTAssertFalse(GyroCameraPolicy.shouldShowRecenter(
            enabled: true, stereoEnabled: false, hasSensor: true,
            phototoolsGyroActive: true
        ))
    }

    /// Device-frame matrix for a phone facing north (+Y) rotated by
    /// yawOffset/pitch in the given interface orientation; mirrors
    /// the Android test builder.
    private func deviceMatrix(yawOffset: Double, pitch: Double,
                              orientation: GyroInterfaceOrientation) -> [Double] {
        let yaw = Double.pi / 2 + yawOffset
        let fwd = (cos(yaw) * cos(pitch), sin(yaw) * cos(pitch), sin(pitch))
        let right = (sin(yaw), -cos(yaw), 0.0)
        let out = (-fwd.0, -fwd.1, -fwd.2)
        let up = (out.1 * right.2 - out.2 * right.1,
                  out.2 * right.0 - out.0 * right.2,
                  out.0 * right.1 - out.1 * right.0)
        let devX: (Double, Double, Double)
        let devY: (Double, Double, Double)
        switch orientation {
        case .landscapeRight:
            devX = up; devY = (-right.0, -right.1, -right.2)
        case .portraitUpsideDown:
            devX = (-right.0, -right.1, -right.2); devY = (-up.0, -up.1, -up.2)
        case .landscapeLeft:
            devX = (-up.0, -up.1, -up.2); devY = right
        case .portrait:
            devX = right; devY = up
        }
        return [devX.0, devY.0, out.0,
                devX.1, devY.1, out.1,
                devX.2, devY.2, out.2]
    }
}
