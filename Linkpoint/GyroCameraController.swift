// Linkpoint for iOS — handheld gyro camera (mirror cycle 561).
//
// Swift translation of Android PR #487 (merge
// 4d6b86a5ef6d717b5b34014e34e2fb1596a3f75e): GyroCameraController.kt
// (rotation-vector sensor, display-rotation remap, deadzone +
// smoothing + recenter) + CameraRig.applyGyroDelta (mode-aware pitch
// limits) + WorldScreen HUD recenter chip gated on
// isActive && handheldGyroEnabled && !stereoEnabled, default off.
//
// iOS parameters (translation, never a copy of Android/macOS shell):
// CoreMotion CMDeviceMotion attitude (xArbitraryZVertical, the
// game-rotation-vector analogue: no magnetometer, Z vertical) on a
// touch, single-window phone/tablet shell; interface-orientation
// remap replaces Android Surface rotation; start/stop follows the
// SwiftUI scene lifecycle (active only); safe areas are the hosting
// HUD's job, the chip itself keeps a 44 pt touch target. Sensitivity
// is validated (finite, clamped) — an unvalidated preference value
// is never trusted. No protocol behaviour is invented here; deltas
// feed the existing camera rig path at wiring time (G-561-1).

import Foundation
#if canImport(SwiftUI)
    import SwiftUI
#endif
#if os(iOS)
    import CoreMotion
    import Observation
    import UIKit
#endif

/// Interface orientation, the iOS analogue of Android display rotation.
enum GyroInterfaceOrientation: String, CaseIterable, Equatable {
    case portrait
    case landscapeRight
    case portraitUpsideDown
    case landscapeLeft
}

struct GyroYawPitchSample: Equatable {
    var yawRad: Double
    var pitchRad: Double
    var horizontalMagnitude: Double
}

enum GyroCameraPolicy {
    /// Tremor deadzone (~0.086 deg), pinned from Android.
    static let deadzoneRad = 0.0015
    /// Exponential low-pass smoothing factor, pinned from Android.
    static let smoothingAlpha = 0.35
    /// Residual smoothed delta below this snaps to zero.
    static let settleEpsilonRad = 1e-4
    /// Maximum per-sample step (~20 deg) rejecting sensor glitches.
    static let maxStepRad = 0.35
    /// Below this horizontal magnitude, yaw freezes near zenith/nadir.
    static let zenithHorizontalEpsilon = 0.08

    static let defaultSensitivity = 1.0
    static let minSensitivity = 0.25
    static let maxSensitivity = 2.0

    /// A stored sensitivity is only honoured when finite; the result
    /// is always inside [minSensitivity, maxSensitivity].
    static func validatedSensitivity(_ raw: Double) -> Double {
        guard raw.isFinite else { return defaultSensitivity }
        return min(max(raw, minSensitivity), maxSensitivity)
    }

    /// WorldScreen gate: track only while the world is active, the
    /// preference is on, stereo/XR is off, and the scene is active.
    static func shouldTrack(isActive: Bool, enabled: Bool,
                            stereoEnabled: Bool, sceneActive: Bool) -> Bool {
        isActive && enabled && !stereoEnabled && sceneActive
    }

    /// HUD recenter chip visibility (Android: enabled && !stereo &&
    /// hasSensor && !phototoolsGyroActive).
    static func shouldShowRecenter(enabled: Bool, stereoEnabled: Bool,
                                   hasSensor: Bool,
                                   phototoolsGyroActive: Bool) -> Bool {
        enabled && !stereoEnabled && hasSensor && !phototoolsGyroActive
    }

    static func wrapAngleRad(_ angle: Double) -> Double {
        var a = angle
        while a > Double.pi { a -= 2 * Double.pi }
        while a < -Double.pi { a += 2 * Double.pi }
        return a
    }

    /// Axis pair (signed, 1-based) remapping device axes onto the
    /// interface frame, mirroring Android axesForDisplayRotation.
    static func axes(for orientation: GyroInterfaceOrientation) -> (x: Int, y: Int) {
        switch orientation {
        case .portrait: return (1, 2)
        case .landscapeRight: return (2, -1)
        case .portraitUpsideDown: return (-1, -2)
        case .landscapeLeft: return (-2, 1)
        }
    }

    /// Pure remap of a row-major 3x3 rotation matrix, matching
    /// Android SensorManager.remapCoordinateSystem axis semantics.
    /// Returns nil for malformed or non-finite input.
    static func remapMatrix(_ inR: [Double], axisX: Int, axisY: Int) -> [Double]? {
        guard inR.count >= 9, inR.allSatisfy({ $0.isFinite }) else { return nil }
        let xAxis = abs(axisX)
        let yAxis = abs(axisY)
        guard (1 ... 3).contains(xAxis), (1 ... 3).contains(yAxis), xAxis != yAxis else {
            return nil
        }
        let xSign = axisX < 0 ? -1.0 : 1.0
        let ySign = axisY < 0 ? -1.0 : 1.0
        let zAxis = 6 - xAxis - yAxis
        let cyclicSign = (xAxis % 3) + 1 == yAxis ? 1.0 : -1.0
        let zSign = xSign * ySign * cyclicSign
        let colForOriginal = [xAxis - 1, yAxis - 1, zAxis - 1]
        let signForOriginal = [xSign, ySign, zSign]
        var out = [Double](repeating: 0, count: 9)
        for row in 0 ..< 3 {
            for origCol in 0 ..< 3 {
                out[row * 3 + colForOriginal[origCol]] =
                    inR[row * 3 + origCol] * signForOriginal[origCol]
            }
        }
        return out
    }

    /// Second Life Z-up yaw/pitch from a screen-remapped matrix.
    /// Camera forward (0,0,-1) maps to (-R[2], -R[5], -R[8]);
    /// increasing yaw turns left (CCW around +Z), pitch tilts up.
    static func extractYawPitch(_ remapped: [Double]) -> GyroYawPitchSample {
        let fwdX = -remapped[2]
        let fwdY = -remapped[5]
        let fwdZ = -remapped[8]
        return GyroYawPitchSample(
            yawRad: atan2(fwdY, fwdX),
            pitchRad: asin(min(max(fwdZ, -1), 1)),
            horizontalMagnitude: hypot(fwdX, fwdY)
        )
    }
}

/// Pure, testable gyro state machine (Android GyroCameraController
/// core): baseline, deadzone, smoothing, clamp, recenter.
struct GyroCameraState: Equatable {
    private(set) var isTracking = false
    private(set) var hasSensor = false
    private(set) var sensitivity = GyroCameraPolicy.defaultSensitivity
    /// True while the current pose is the recenter reference pose.
    private(set) var isAtReferencePose = true

    private var lastYaw: Double?
    private var lastPitch: Double?
    private var lastOrientation: GyroInterfaceOrientation?
    private var smoothedDeltaYaw = 0.0
    private var smoothedDeltaPitch = 0.0

    mutating func setSensitivity(_ raw: Double) {
        sensitivity = GyroCameraPolicy.validatedSensitivity(raw)
    }

    /// Idempotent; a missing sensor never starts tracking.
    @discardableResult
    mutating func start(hasSensor: Bool) -> Bool {
        self.hasSensor = hasSensor
        guard hasSensor, !isTracking else { return isTracking }
        resetBaseline()
        isTracking = true
        return true
    }

    /// Idempotent; clears transient filter state.
    mutating func stop() {
        guard isTracking else { return }
        isTracking = false
        resetBaseline()
    }

    /// Zero the reference pose immediately; the next sample
    /// re-baselines instead of emitting a jump.
    mutating func recenter() {
        isAtReferencePose = true
        lastYaw = nil
        lastPitch = nil
        smoothedDeltaYaw = 0
        smoothedDeltaPitch = 0
    }

    private mutating func resetBaseline() {
        isAtReferencePose = true
        lastYaw = nil
        lastPitch = nil
        lastOrientation = nil
        smoothedDeltaYaw = 0
        smoothedDeltaPitch = 0
    }

    /// Feed one device-frame rotation matrix. Returns the smoothed,
    /// sensitivity-scaled, clamped (deltaYaw, deltaPitch) radians,
    /// or nil for baseline/deadzone/malformed samples.
    mutating func process(rotationMatrix: [Double],
                          orientation: GyroInterfaceOrientation)
        -> (deltaYaw: Double, deltaPitch: Double)? {
        guard isTracking else { return nil }
        let axis = GyroCameraPolicy.axes(for: orientation)
        guard let remapped = GyroCameraPolicy.remapMatrix(
            rotationMatrix, axisX: axis.x, axisY: axis.y
        ) else { return nil }

        if lastOrientation != orientation {
            // Orientation change re-baselines; never a spurious jump.
            lastOrientation = orientation
            isAtReferencePose = true
            lastYaw = nil
            lastPitch = nil
            smoothedDeltaYaw = 0
            smoothedDeltaPitch = 0
        }

        let sample = GyroCameraPolicy.extractYawPitch(remapped)
        guard sample.yawRad.isFinite, sample.pitchRad.isFinite else { return nil }
        let prevYaw = lastYaw
        let prevPitch = lastPitch
        lastYaw = sample.yawRad
        lastPitch = sample.pitchRad
        guard let prevYaw, let prevPitch else { return nil }

        let rawDeltaYaw = sample.horizontalMagnitude
            < GyroCameraPolicy.zenithHorizontalEpsilon
            ? 0 : GyroCameraPolicy.wrapAngleRad(sample.yawRad - prevYaw)
        let rawDeltaPitch = sample.pitchRad - prevPitch
        let deadzonedYaw = abs(rawDeltaYaw) < GyroCameraPolicy.deadzoneRad
            ? 0 : rawDeltaYaw
        let deadzonedPitch = abs(rawDeltaPitch) < GyroCameraPolicy.deadzoneRad
            ? 0 : rawDeltaPitch

        smoothedDeltaYaw += GyroCameraPolicy.smoothingAlpha
            * (deadzonedYaw - smoothedDeltaYaw)
        smoothedDeltaPitch += GyroCameraPolicy.smoothingAlpha
            * (deadzonedPitch - smoothedDeltaPitch)
        if abs(smoothedDeltaYaw) < GyroCameraPolicy.settleEpsilonRad {
            smoothedDeltaYaw = 0
        }
        if abs(smoothedDeltaPitch) < GyroCameraPolicy.settleEpsilonRad {
            smoothedDeltaPitch = 0
        }
        isAtReferencePose = smoothedDeltaYaw == 0 && smoothedDeltaPitch == 0

        let scaledYaw = smoothedDeltaYaw * sensitivity
        let scaledPitch = smoothedDeltaPitch * sensitivity
        let clampedYaw = min(max(scaledYaw, -GyroCameraPolicy.maxStepRad),
                             GyroCameraPolicy.maxStepRad)
        let clampedPitch = min(max(scaledPitch, -GyroCameraPolicy.maxStepRad),
                               GyroCameraPolicy.maxStepRad)
        guard clampedYaw != 0 || clampedPitch != 0 else { return nil }
        return (clampedYaw, clampedPitch)
    }
}

/// CameraRig.applyGyroDelta contract: finite-guarded incremental
/// yaw/pitch with mode-aware pitch limits; a nonzero delta clears
/// any sit-camera override (reported, applied by the live rig).
struct GyroCameraRigState: Equatable {
    var yaw = 0.0
    var pitch = 0.0
    var isMouselook = false
    private(set) var sitCameraClearCount = 0

    @discardableResult
    mutating func applyGyroDelta(deltaYaw: Double, deltaPitch: Double) -> Bool {
        guard deltaYaw.isFinite, deltaPitch.isFinite else { return false }
        guard deltaYaw != 0 || deltaPitch != 0 else { return false }
        sitCameraClearCount += 1
        yaw = GyroCameraPolicy.wrapAngleRad(yaw + deltaYaw)
        let signedPitchDelta = isMouselook ? deltaPitch : -deltaPitch
        let minPitch = isMouselook ? -1.42 : -0.45
        pitch = min(max(pitch + signedPitchDelta, minPitch), 1.42)
        return true
    }
}

/// Persisted preference: handheld gyro look, default off (Android
/// Prefs.handheldGyroEnabled), plus validated sensitivity.
struct GyroCameraPreferences: Equatable {
    var enabled = false
    var sensitivity = GyroCameraPolicy.defaultSensitivity

    static let enabledKey = "linkpoint.handheldGyro.enabled"
    static let sensitivityKey = "linkpoint.handheldGyro.sensitivity"

    static func load(from defaults: UserDefaults = .standard) -> GyroCameraPreferences {
        var prefs = GyroCameraPreferences()
        prefs.enabled = defaults.bool(forKey: enabledKey)
        if defaults.object(forKey: sensitivityKey) != nil {
            prefs.sensitivity = GyroCameraPolicy.validatedSensitivity(
                defaults.double(forKey: sensitivityKey)
            )
        }
        return prefs
    }

    func save(to defaults: UserDefaults = .standard) {
        defaults.set(enabled, forKey: Self.enabledKey)
        defaults.set(GyroCameraPolicy.validatedSensitivity(sensitivity),
                     forKey: Self.sensitivityKey)
    }
}

#if os(iOS)
    /// CoreMotion-backed controller. Gracefully unavailable when the
    /// device has no device-motion hardware (simulator included):
    /// hasSensor is false, start is a no-op, the HUD chip stays hidden.
    @Observable
    final class GyroCameraController {
        private(set) var isTracking = false
        @ObservationIgnored let hasSensor: Bool
        @ObservationIgnored var onGyroDelta: ((Double, Double) -> Void)?

        @ObservationIgnored private let motionManager: CMMotionManager
        @ObservationIgnored private let orientationProvider: () -> GyroInterfaceOrientation
        @ObservationIgnored private var state = GyroCameraState()

        init(motionManager: CMMotionManager = CMMotionManager(),
             sensitivity: Double = GyroCameraPolicy.defaultSensitivity,
             orientationProvider: @escaping () -> GyroInterfaceOrientation
                 = GyroCameraController.deviceOrientation) {
            self.motionManager = motionManager
            self.hasSensor = motionManager.isDeviceMotionAvailable
            self.orientationProvider = orientationProvider
            state.setSensitivity(sensitivity)
        }

        static func deviceOrientation() -> GyroInterfaceOrientation {
            // UIDevice landscapeLeft = interface landscapeRight and back.
            switch UIDevice.current.orientation {
            case .landscapeLeft: return .landscapeRight
            case .landscapeRight: return .landscapeLeft
            case .portraitUpsideDown: return .portraitUpsideDown
            default: return .portrait
            }
        }

        func setSensitivity(_ raw: Double) { state.setSensitivity(raw) }

        func startTracking() {
            guard state.start(hasSensor: hasSensor) else {
                isTracking = false
                return
            }
            guard !motionManager.isDeviceMotionActive else {
                isTracking = true
                return
            }
            motionManager.deviceMotionUpdateInterval = 1.0 / 60.0
            motionManager.startDeviceMotionUpdates(
                using: .xArbitraryZVertical, to: .main
            ) { [weak self] motion, _ in
                guard let self, let motion else { return }
                let m = motion.attitude.rotationMatrix
                let matrix = [m.m11, m.m12, m.m13,
                              m.m21, m.m22, m.m23,
                              m.m31, m.m32, m.m33]
                if let delta = self.state.process(
                    rotationMatrix: matrix, orientation: self.orientationProvider()
                ) {
                    self.onGyroDelta?(delta.deltaYaw, delta.deltaPitch)
                }
            }
            isTracking = true
        }

        func stopTracking() {
            state.stop()
            if motionManager.isDeviceMotionActive {
                motionManager.stopDeviceMotionUpdates()
            }
            isTracking = false
        }

        func recenter() { state.recenter() }

        /// Scene-lifecycle hook: track only while the scene is active
        /// and the WorldScreen gate (active && enabled && !stereo) holds.
        func syncTracking(isActive: Bool, enabled: Bool,
                          stereoEnabled: Bool, sceneActive: Bool) {
            if GyroCameraPolicy.shouldTrack(isActive: isActive, enabled: enabled,
                                            stereoEnabled: stereoEnabled,
                                            sceneActive: sceneActive) {
                startTracking()
            } else {
                stopTracking()
            }
        }
    }
#endif

#if canImport(SwiftUI)
    /// HUD recenter chip (Android world_gyro_recenter_chip). The hosting
    /// HUD owns safe-area placement; the chip keeps a 44 pt target and
    /// a VoiceOver label, and renders nothing when gated off.
    struct GyroRecenterChipView: View {
        var isVisible: Bool
        var action: () -> Void

        var body: some View {
            if isVisible {
                Button(action: action) {
                    Label(L10n.Shell.Ui.recenterGyro.key, systemImage: "gyroscope")
                        .linkpointFont(.footnote)
                        .padding(.horizontal, 10)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.Shell.Ui.recenterGyro.key)
                .accessibilityIdentifier("world_gyro_recenter_chip")
            }
        }
    }
#endif
