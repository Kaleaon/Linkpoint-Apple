// Linkpoint for iOS — CameraRig coupling policy (mirror cycle 415, STAGED).
//
// Swift translation of the CameraRig chunk of Android
// 96331384cc0617617a6f7446fd00bb86f71b55bb (parent fe51689d):
// core CameraRig.kt +313/-25 (blob da8e7a237b66d9926728f17baab2adbe127241b5)
// + new CameraRigCouplingTest.kt +233 (blob
// c0ed596d31b80edffe975249a2ea60a27cf6347f). This closes the contract
// half of cycle 414's gap G-414-1 (414 staged the sky world-domain
// half and pinned CameraRig-96331384.kt; coupling was deferred).
//
// iOS parameters (translation, never a copy of Android/macOS shell):
// touch single-finger drag in a single-window SwiftUI viewport, safe
// areas handled by the shell; this file is pure value-type policy —
// no UIKit/SwiftUI, no Filament/Metal calls. The shell feeds drag
// deltas in points (Android feeds px; the 0.006/0.004 rad-per-unit
// gains are pinned verbatim — TODO(first-Xcode-build): confirm point
// vs px feel on device, do not silently rescale). Avatar heading
// dispatch goes through the existing session/movement path at
// landing; resolveMovementStep only decides, it never sends.
// Distinct from live CameraModeValue (CameraPresets.swift, preset
// mirror) — landing maps follow<->thirdPerson, mouselook<->mouselook,
// freeOrbit<->orbit, cameraPan<->flycam; do not merge the enums
// without that mapping review.

//
// Mirror cycle 504: Android PR #324 (merge fad2e07f, feature
// b81f166e5b22724d9d080a19e2242627731d46e1) normalized CameraRig
// pitch: orbit(deltaPitch:) now means "tilt look up" in every mode
// (stored pitch sign flips outside mouselook), touch drag feeds a
// single -deltaY gain, and crossing the mouselook boundary in
// either direction negates+clamps pitch exactly once, centrally
// in the mode setter — helpers no longer hand-convert (the old
// double-negation / missed-path class). Raw restore (copyPose /
// restoreRawPose, the copyFrom/applyBookmark analogue) bypasses
// the setter so persisted mode+pitch round-trip unflipped, and
// captureCustomAngle negates mouselook pitch into orbit space.
// iOS translation: same value-type policy, touch points, no
// mouse capture; direct `mode =` assignment now converts too,
// matching Android's PhototoolsDrawer direct-mutation path.
// Defects not copied: non-finite pitch/deltas are guarded here
// (Android coerceIn on NaN is unspecified); Android zoom-accum,
// sit-camera and bookmark wiring remain separate catch-up.

import Foundation

/// Android `CameraMode` after 96331384: labels renamed, coupling added.
enum CameraRigMode: String, CaseIterable, Equatable {
    /// Locked behind the avatar's head; turning turns the avatar.
    case follow
    /// First-person at the head; turning turns the avatar.
    case mouselook
    /// Camera-only orbit; never moves/turns the avatar.
    case freeOrbit
    /// Camera-only pan; dragging pans, avatar untouched.
    case cameraPan

    var label: String {
        switch self {
        case .follow: return "Follow"
        case .mouselook: return "Mouselook"
        case .freeOrbit: return "Free Orbit"
        case .cameraPan: return "Camera Pan"
        }
    }

    /// True when turning the camera turns the avatar heading in lockstep.
    var couplesAvatarHeading: Bool { self == .follow || self == .mouselook }
}

/// Android `CameraSnapPreset`: deterministic, relative to avatar yaw.
enum CameraSnapPreset: String, CaseIterable, Equatable {
    case behind, shoulder, front, left, right, overhead

    var label: String { rawValue.capitalized }
    var yawOffsetRad: Float {
        switch self {
        case .behind, .overhead: return 0
        case .shoulder: return 0.24
        case .front: return Float.pi
        case .left: return Float.pi / 2
        case .right: return -Float.pi / 2
        }
    }

    var pitchRad: Float {
        switch self {
        case .behind: return CameraRigCouplingPolicy.defaultPitch
        case .shoulder, .left, .right: return 0.18
        case .front: return 0.14
        case .overhead: return 1.15
        }
    }

    var distanceMeters: Float {
        switch self {
        case .behind: return CameraRigCouplingPolicy.defaultDistance
        case .shoulder: return 3.2
        case .front: return 3.8
        case .left, .right: return 4.6
        case .overhead: return 12.0
        }
    }

    var decouplesAvatar: Bool {
        switch self {
        case .front, .left, .right: return true
        case .behind, .shoulder, .overhead: return false
        }
    }
}

/// Android `CameraSnapAngle`: user-saved angle, `yaw|pitch|dist|0/1`.
struct CameraSnapAngle: Equatable {
    var yawOffsetRad: Float
    var pitchRad: Float
    var distanceMeters: Float
    var decouplesAvatar: Bool

    func serialize() -> String {
        "\(yawOffsetRad)|\(pitchRad)|\(distanceMeters)|\(decouplesAvatar ? 1 : 0)"
    }

    static func parse(_ raw: String?, constraintsDisabled: Bool = false) -> CameraSnapAngle? {
        guard let raw, !raw.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        let parts = raw.trimmingCharacters(in: .whitespaces)
            .split(separator: "|", omittingEmptySubsequences: false)
        guard parts.count == 4,
              let yaw = Float(parts[0]), yaw.isFinite,
              let pitch = Float(parts[1]), pitch.isFinite,
              let dist = Float(parts[2]), dist.isFinite else { return nil }
        let decouples: Bool
        switch parts[3] {
        case "1", "true": decouples = true
        case "0", "false": decouples = false
        default: return nil
        }
        let maxDistance = CameraRigCouplingPolicy.effectiveMaxDistance(
            constraintsDisabled: constraintsDisabled
        )
        return CameraSnapAngle(
            yawOffsetRad: CameraRigCouplingPolicy.wrapAngle(yaw),
            pitchRad: min(max(pitch, -0.45), 1.42),
            distanceMeters: min(max(dist, CameraRigCouplingPolicy.minDistance),
                                maxDistance),
            decouplesAvatar: decouples
        )
    }
}

/// Android `CameraMovementStep`: pure per-tick dispatch decision.
struct CameraMovementStep: Equatable {
    var shouldDispatch: Bool
    var avatarYaw: Float
    var effectiveTurn: Int
}

struct CameraRigOffset: Equatable {
    var x: Float = 0
    var y: Float = 0
    var z: Float = 0
    static let zero = CameraRigOffset()
}

/// Value-type mirror of the coupling-relevant CameraRig state.
/// Pose resolution (resolveMono/stereo/cubemap) is NOT in this chunk
/// — it stays with the renderer leg / base (see LANDING-NOTE gap).
struct CameraRigCouplingState: Equatable {
    private var _mode: CameraRigMode = .follow
    /// Setting mode across the mouselook boundary negates pitch
    /// (orbit pitch is elevation, mouselook pitch is look angle)
    /// and clamps to the destination range, exactly once.
    /// Same-mode assignment is a no-op (idempotent re-entry).
    var mode: CameraRigMode {
        get { _mode }
        set {
            let prev = _mode
            guard prev != newValue else { return }
            _mode = newValue
            let safePitch = pitch.isFinite ? pitch : 0
            if prev == .mouselook {
                pitch = min(max(-safePitch, -0.45), 1.42)
            } else if newValue == .mouselook {
                pitch = min(max(-safePitch, -1.2), 1.2)
            }
        }
    }

    var yaw: Float = 0
    var pitch: Float = CameraRigCouplingPolicy.defaultPitch
    var distance: Float = CameraRigCouplingPolicy.defaultDistance
    var hasFocusTarget = false
    var focusTarget: CameraVec3?
    var freeOffset = CameraRigOffset.zero
    /// Relative yaw kept in coupled follow (0 = directly behind head).
    var lockedYawOffset: Float = 0
    /// When true, lifts the camera distance ceiling from 64 m to 512 m.
    var disableCameraConstraints = false
    /// Session-only simulator sit camera override (cycle 549, PR #403).
    var sitOverride: SitCameraTransitionPolicy.Override?
    /// Active RLVa `@camdistmin`/`@camzoommin` floor in meters (`nil` = unrestricted).
    var rlvaMinDistanceMeters: Float?
    /// Active RLVa `@camdistmax`/`@camzoommax` ceiling in meters (`nil` = unrestricted).
    var rlvaMaxDistanceMeters: Float?
    /// Last VoiceOver announcement emitted by a sit-camera transition.
    private(set) var lastSitCameraAnnouncement: String?

    static func == (lhs: CameraRigCouplingState, rhs: CameraRigCouplingState) -> Bool {
        lhs._mode == rhs._mode
            && lhs.yaw == rhs.yaw
            && lhs.pitch == rhs.pitch
            && lhs.distance == rhs.distance
            && lhs.hasFocusTarget == rhs.hasFocusTarget
            && lhs.focusTarget == rhs.focusTarget
            && lhs.freeOffset == rhs.freeOffset
            && lhs.lockedYawOffset == rhs.lockedYawOffset
            && lhs.disableCameraConstraints == rhs.disableCameraConstraints
            && lhs.sitOverride == rhs.sitOverride
            && lhs.rlvaMinDistanceMeters == rhs.rlvaMinDistanceMeters
            && lhs.rlvaMaxDistanceMeters == rhs.rlvaMaxDistanceMeters
    }

    /// Raw init: mode+pitch are stored verbatim (no boundary
    /// conversion), for persisted/bookmark restore.
    init(mode: CameraRigMode = .follow, yaw: Float = 0,
         pitch: Float = CameraRigCouplingPolicy.defaultPitch,
         distance: Float = CameraRigCouplingPolicy.defaultDistance,
         hasFocusTarget: Bool = false,
         focusTarget: CameraVec3? = nil,
         freeOffset: CameraRigOffset = .zero,
         lockedYawOffset: Float = 0,
         disableCameraConstraints: Bool = false,
         sitOverride: SitCameraTransitionPolicy.Override? = nil,
         rlvaMinDistanceMeters: Float? = nil,
         rlvaMaxDistanceMeters: Float? = nil) {
        _mode = mode
        self.yaw = yaw
        self.pitch = pitch
        self.distance = distance
        self.hasFocusTarget = hasFocusTarget
        self.focusTarget = focusTarget
        self.freeOffset = freeOffset
        self.lockedYawOffset = lockedYawOffset
        self.disableCameraConstraints = disableCameraConstraints
        self.sitOverride = sitOverride
        self.rlvaMinDistanceMeters = rlvaMinDistanceMeters
        self.rlvaMaxDistanceMeters = rlvaMaxDistanceMeters
    }

    /// Updates active RLVa camera distance limits and immediately re-clamps
    /// distance and mouselook eligibility via `RlvaCameraClampPolicy`.
    mutating func applyRlvaCameraDistanceLimits(minMeters: Float?, maxMeters: Float?) {
        rlvaMinDistanceMeters = minMeters
        rlvaMaxDistanceMeters = maxMeters
        let effectiveMax = RlvaCameraClampPolicy.effectiveMax(
            maxLimit: maxMeters,
            rigMax: CameraRigCouplingPolicy.maxDistance
        )
        let allowsMouselook = RlvaCameraClampPolicy.allowsMouselookEntry(
            minLimit: minMeters,
            rigMin: CameraRigCouplingPolicy.minDistance
        )
        if mode == .mouselook {
            if !allowsMouselook,
               let exitDist = RlvaCameraClampPolicy.mouselookExitDistance(
                   minLimit: minMeters,
                   maxLimit: maxMeters,
                   rigMin: CameraRigCouplingPolicy.minDistance,
                   rigMax: CameraRigCouplingPolicy.maxDistance
               ) {
                mode = .follow
                lockedYawOffset = 0
                distance = exitDist
            }
            return
        }
        distance = clampDistance(distance)
        if effectiveMax <= 0.05 && allowsMouselook {
            mode = .mouselook
            lockedYawOffset = 0
        }
    }

    private func clampDistance(
        _ candidate: Float,
        constraintsDisabled: Bool? = nil
    ) -> Float {
        RlvaCameraClampPolicy.clamp(
            candidate,
            minLimit: rlvaMinDistanceMeters,
            maxLimit: rlvaMaxDistanceMeters,
            rigMin: CameraRigCouplingPolicy.minDistance,
            rigMax: CameraRigCouplingPolicy.effectiveMaxDistance(
                constraintsDisabled: constraintsDisabled ?? disableCameraConstraints
            )
        )
    }

    private var canEnterMouselook: Bool {
        RlvaCameraClampPolicy.allowsMouselookEntry(
            minLimit: rlvaMinDistanceMeters,
            rigMin: CameraRigCouplingPolicy.minDistance
        )
    }

    private var mouselookExitDistance: Float? {
        RlvaCameraClampPolicy.mouselookExitDistance(
            minLimit: rlvaMinDistanceMeters,
            maxLimit: rlvaMaxDistanceMeters,
            rigMin: CameraRigCouplingPolicy.minDistance,
            rigMax: CameraRigCouplingPolicy.maxDistance
        )
    }

    @discardableResult
    mutating func applySitCamera(
        eyeOffset: CameraVec3,
        atOffset: CameraVec3,
        forceMouselook: Bool
    ) -> SitCameraTransitionPolicy.InstallOutcome {
        let outcome = SitCameraTransitionPolicy.install(
            eyeOffset: eyeOffset,
            atOffset: atOffset,
            forceMouselook: forceMouselook
        )
        switch outcome {
        case .installed(let override):
            sitOverride = override
            mode = .follow
        case .forcedMouselook:
            sitOverride = nil
            mode = .mouselook
        case .cleared:
            sitOverride = nil
        case .rejectedNonFinite:
            break
        }
        return outcome
    }

    mutating func updateSitCameraFrame(origin: CameraVec3?, rotation: CameraQuat?) {
        sitOverride = SitCameraTransitionPolicy.updateFrame(
            sitOverride,
            origin: origin,
            rotation: rotation
        )
    }

    mutating func clearSitCameraForSceneReconnect() {
        sitOverride = SitCameraTransitionPolicy.overrideAfterSceneReconnect()
    }

    @discardableResult
    private mutating func clearSitOverride(
        for transition: SitCameraTransitionPolicy.Transition
    ) -> SitCameraTransitionPolicy.Outcome {
        let outcome = SitCameraTransitionPolicy.apply(
            transition,
            currentMode: mode,
            override: sitOverride
        )
        sitOverride = outcome.override
        lastSitCameraAnnouncement = outcome.announcement
        return outcome
    }

    /// Positive deltaPitch tilts the look direction up in every
    /// mode; stored pitch therefore moves opposite outside
    /// mouselook. Non-finite components are ignored, not stored.
    mutating func orbit(deltaYaw: Float, deltaPitch: Float) {
        clearSitOverride(for: .orbitDrag)
        if deltaYaw.isFinite {
            yaw = CameraRigCouplingPolicy.wrapAngle(yaw + deltaYaw)
        }
        guard deltaPitch.isFinite, pitch.isFinite else { return }
        let signedDelta = mode == .mouselook ? deltaPitch : -deltaPitch
        let minPitch: Float = mode == .mouselook ? -1.42 : -0.45
        pitch = min(max(pitch + signedDelta, minPitch), 1.42)
    }

    /// Single-finger drag: cameraPan pans (yaw untouched), else orbits.
    /// Pan right/up basis matches Android pan() — shell applies offset.
    mutating func handleTouchDrag(deltaX: Float, deltaY: Float) {
        if deltaX == 0 && deltaY == 0 { return }
        if mode == .cameraPan {
            clearSitOverride(for: .panDrag)
            let panScale = min(max(distance * 0.0022, 0.006), 0.09)
            let deltaRight = -deltaX * panScale
            let deltaUp = deltaY * panScale
            let rightX = sin(yaw), rightY = -cos(yaw)
            freeOffset = CameraRigOffset(
                x: freeOffset.x + rightX * deltaRight,
                y: freeOffset.y + rightY * deltaRight,
                z: freeOffset.z + deltaUp
            )
        } else {
            // One gain for all modes: drag up (deltaY < 0) looks up.
            orbit(deltaYaw: -deltaX * 0.006, deltaPitch: -deltaY * 0.004)
        }
    }

    mutating func zoom(deltaMeters: Float, constraintsDisabled: Bool? = nil) {
        guard deltaMeters.isFinite else { return }
        clearSitOverride(for: .pinchZoom)
        if mode == .mouselook {
            if deltaMeters > 0.2, let exitDist = mouselookExitDistance {
                mode = .follow
                lockedYawOffset = 0
                distance = exitDist
            }
            return
        }
        let maxDistance = CameraRigCouplingPolicy.effectiveMaxDistance(
            constraintsDisabled: constraintsDisabled ?? self.disableCameraConstraints
        )
        let baseDistance = distance.isFinite ? distance : CameraRigCouplingPolicy.defaultDistance
        distance = clampDistance(baseDistance + deltaMeters, constraintsDisabled: constraintsDisabled)
        let effectiveMin = RlvaCameraClampPolicy.effectiveMin(
            minLimit: rlvaMinDistanceMeters,
            maxLimit: rlvaMaxDistanceMeters,
            rigMin: CameraRigCouplingPolicy.minDistance,
            rigMax: maxDistance
        )
        if distance <= effectiveMin + 0.05
            && deltaMeters < 0 && mode == .follow && canEnterMouselook {
            mode = .mouselook
            lockedYawOffset = 0
        }
    }

    /// Focuses the camera rig on an arbitrary world-space target point in `.freeOrbit` mode.
    /// Computes `freeOffset` relative to the avatar's head reference point so
    /// `WorldCameraMath.resolveCameraPose` centers on `(targetX, targetY, targetZ)`.
    mutating func focusOnWorldPoint(
        targetX: Float,
        targetY: Float,
        targetZ: Float,
        avatarX: Float,
        avatarY: Float,
        avatarZ: Float,
        avatarHeadHeight: Float = CameraRigCouplingPolicy.defaultAvatarHeadHeight,
        viewingDistance: Float = CameraRigCouplingPolicy.defaultFocusDistance,
        constraintsDisabled: Bool? = nil
    ) {
        guard targetX.isFinite, targetY.isFinite, targetZ.isFinite,
              avatarX.isFinite, avatarY.isFinite, avatarZ.isFinite,
              avatarHeadHeight.isFinite, viewingDistance.isFinite else { return }
        clearSitOverride(for: .focusOn)
        mode = .freeOrbit
        hasFocusTarget = true
        focusTarget = nil
        lockedYawOffset = 0
        let dx = targetX - avatarX
        let dy = targetY - avatarY
        freeOffset = CameraRigOffset(
            x: dx,
            y: dy,
            z: targetZ - (avatarZ + avatarHeadHeight)
        )
        if hypot(dx, dy) > 1e-3 {
            yaw = CameraRigCouplingPolicy.wrapAngle(atan2(dy, dx))
        }
        pitch = CameraRigCouplingPolicy.defaultPitch
        let maxDistance = CameraRigCouplingPolicy.effectiveMaxDistance(
            constraintsDisabled: constraintsDisabled ?? self.disableCameraConstraints
        )
        distance = min(max(viewingDistance, CameraRigCouplingPolicy.minDistance), maxDistance)
    }

    /// Clears any active focus target and resets `freeOffset` (used on region switch).
    mutating func clearFocusTarget(avatarYaw: Float? = nil) {
        let wasFocused = hasFocusTarget
        hasFocusTarget = false
        focusTarget = nil
        freeOffset = .zero
        if wasFocused {
            mode = .follow
            lockedYawOffset = 0
            if let avatarYaw {
                yaw = CameraRigCouplingPolicy.wrapAngle(avatarYaw)
            }
        }
    }

    mutating func focusOn(
        target: CameraVec3,
        distance: Float = CameraRigCouplingPolicy.defaultFocusDistance
    ) {
        guard target.x.isFinite, target.y.isFinite, target.z.isFinite else { return }
        clearSitOverride(for: .focusOn)
        mode = .freeOrbit
        hasFocusTarget = true
        focusTarget = target
        freeOffset = .zero
        lockedYawOffset = 0
        if distance.isFinite {
            let maxDistance = CameraRigCouplingPolicy.effectiveMaxDistance(
                constraintsDisabled: disableCameraConstraints
            )
            self.distance = min(
                max(distance, CameraRigCouplingPolicy.minDistance),
                maxDistance
            )
        }
    }

    mutating func enterMovementFollow(avatarYaw: Float) {
        clearSitOverride(for: .enterMovementFollow)
        if mode == .mouselook, mouselookExitDistance == nil {
            return
        }
        mode = .follow
        hasFocusTarget = false
        focusTarget = nil
        freeOffset = .zero
        lockedYawOffset = 0
        yaw = CameraRigCouplingPolicy.wrapAngle(avatarYaw)
        distance = clampDistance(distance)
    }

    mutating func enterCameraOnlyOrbit() {
        clearSitOverride(for: .enterCameraOnlyOrbit)
        if mode == .mouselook, mouselookExitDistance == nil {
            return
        }
        mode = .freeOrbit
        hasFocusTarget = false
        focusTarget = nil
        freeOffset = .zero
        distance = clampDistance(distance)
    }

    mutating func enterCameraOnlyPan() {
        clearSitOverride(for: .enterCameraOnlyPan)
        if mode == .mouselook, mouselookExitDistance == nil {
            return
        }
        if mode != .cameraPan {
            mode = .cameraPan
            hasFocusTarget = false
            focusTarget = nil
            freeOffset = .zero
        }
        distance = clampDistance(distance)
    }

    mutating func toggleMouselook() {
        clearSitOverride(for: .toggleMouselook)
        if mode == .mouselook {
            guard mouselookExitDistance != nil else { return }
            mode = .follow
            lockedYawOffset = 0
            hasFocusTarget = false
            focusTarget = nil
            freeOffset = .zero
            distance = clampDistance(max(distance, 4.5))
        } else {
            guard canEnterMouselook else {
                distance = clampDistance(distance)
                return
            }
            mode = .mouselook
            lockedYawOffset = 0
            hasFocusTarget = false
            focusTarget = nil
            freeOffset = .zero
        }
    }

    /// Cycle order after 96331384: follow -> freeOrbit -> cameraPan
    /// -> mouselook -> follow (mouselook no longer second).
    mutating func cycleMode(avatarYaw: Float? = nil) {
        clearSitOverride(for: .cycleMode)
        switch mode {
        case .follow:
            mode = .freeOrbit
        case .freeOrbit:
            mode = .cameraPan
        case .cameraPan:
            if canEnterMouselook {
                mode = .mouselook
            } else {
                mode = .follow
                distance = clampDistance(distance)
            }
        case .mouselook:
            if let exitDist = mouselookExitDistance {
                mode = .follow
                distance = exitDist
            }
        }
        hasFocusTarget = false
        focusTarget = nil
        freeOffset = .zero
        if mode == .follow || mode == .mouselook {
            lockedYawOffset = 0
            if let avatarYaw { yaw = CameraRigCouplingPolicy.wrapAngle(avatarYaw) }
        }
    }

    mutating func snapToPreset(
        _ preset: CameraSnapPreset,
        avatarYaw: Float,
        constraintsDisabled: Bool? = nil
    ) {
        clearSitOverride(for: .snapToPreset(preset))
        if mode == .mouselook, mouselookExitDistance == nil {
            return
        }
        hasFocusTarget = false
        focusTarget = nil
        freeOffset = .zero
        if preset.decouplesAvatar {
            mode = .freeOrbit
            lockedYawOffset = 0
        } else {
            mode = .follow
            lockedYawOffset = preset.yawOffsetRad
        }
        yaw = CameraRigCouplingPolicy.wrapAngle(avatarYaw + preset.yawOffsetRad)
        pitch = min(max(preset.pitchRad, -0.45), 1.42)
        distance = clampDistance(preset.distanceMeters, constraintsDisabled: constraintsDisabled)
    }

    mutating func snapToCustomAngle(
        _ angle: CameraSnapAngle,
        avatarYaw: Float,
        constraintsDisabled: Bool? = nil
    ) {
        clearSitOverride(for: .snapToCustomAngle(angle))
        if mode == .mouselook, mouselookExitDistance == nil {
            return
        }
        hasFocusTarget = false
        focusTarget = nil
        freeOffset = .zero
        if angle.decouplesAvatar {
            mode = .freeOrbit
            lockedYawOffset = 0
        } else {
            mode = .follow
            lockedYawOffset = CameraRigCouplingPolicy.wrapAngle(angle.yawOffsetRad)
        }
        let safeDistance = angle.distanceMeters.isFinite
            ? angle.distanceMeters
            : CameraRigCouplingPolicy.defaultDistance
        yaw = CameraRigCouplingPolicy.wrapAngle(avatarYaw + angle.yawOffsetRad)
        pitch = min(max(angle.pitchRad, -0.45), 1.42)
        distance = clampDistance(safeDistance, constraintsDisabled: constraintsDisabled)
    }

    func captureCustomAngle(
        avatarYaw: Float,
        constraintsDisabled: Bool? = nil
    ) -> CameraSnapAngle {
        // Snap angles live in orbit space; negate mouselook pitch
        // so snapToCustomAngle restores the same look direction.
        let orbitPitch = mode == .mouselook ? -pitch : pitch
        let maxDistance = CameraRigCouplingPolicy.effectiveMaxDistance(
            constraintsDisabled: constraintsDisabled ?? self.disableCameraConstraints
        )
        let safeDistance = distance.isFinite ? distance : CameraRigCouplingPolicy.defaultDistance
        return CameraSnapAngle(
            yawOffsetRad: CameraRigCouplingPolicy.wrapAngle(yaw - avatarYaw),
            pitchRad: min(max(orbitPitch, -0.45), 1.42),
            distanceMeters: min(max(safeDistance,
                                    CameraRigCouplingPolicy.minDistance),
                                maxDistance),
            decouplesAvatar: !mode.couplesAvatarHeading
        )
    }

    /// Pan in cameraPan (entering it converts pitch via the mode
    /// setter); right/up basis matches handleTouchDrag's pan.
    mutating func pan(deltaRight: Float, deltaUp: Float) {
        guard deltaRight.isFinite, deltaUp.isFinite else { return }
        clearSitOverride(for: .panDrag)
        if mode != .cameraPan {
            mode = .cameraPan
            freeOffset = .zero
        }
        let rightX = sin(yaw), rightY = -cos(yaw)
        freeOffset = CameraRigOffset(
            x: freeOffset.x + rightX * deltaRight,
            y: freeOffset.y + rightY * deltaRight,
            z: freeOffset.z + deltaUp
        )
    }

    /// Raw copy (Android copyFrom analogue): no pitch conversion.
    mutating func copyPose(from other: CameraRigCouplingState) {
        _mode = other.mode
        yaw = other.yaw
        pitch = other.pitch
        distance = other.distance
        hasFocusTarget = other.hasFocusTarget
        focusTarget = other.focusTarget
        freeOffset = other.freeOffset
        lockedYawOffset = other.lockedYawOffset
        disableCameraConstraints = other.disableCameraConstraints
        sitOverride = other.sitOverride
        rlvaMinDistanceMeters = other.rlvaMinDistanceMeters
        rlvaMaxDistanceMeters = other.rlvaMaxDistanceMeters
    }

    /// Raw persisted-pose restore (applyBookmark analogue).
    mutating func restoreRawPose(mode: CameraRigMode, yaw: Float,
                                 pitch: Float, distance: Float) {
        let bookmarkMode: CameraBookmarkMode
        switch mode {
        case .follow: bookmarkMode = .orbit
        case .mouselook: bookmarkMode = .mouselook
        case .freeOrbit: bookmarkMode = .focus
        case .cameraPan: bookmarkMode = .freePan
        }
        clearSitOverride(for: .applyBookmark(bookmarkMode))
        if mode == .mouselook && !canEnterMouselook {
            _mode = .follow
        } else if _mode == .mouselook && mode != .mouselook && mouselookExitDistance == nil {
            _mode = .mouselook
        } else {
            _mode = mode
        }
        self.yaw = yaw
        self.pitch = pitch
        self.distance = clampDistance(distance)
    }

    func avatarHeadingForMovement(currentAvatarYaw: Float) -> Float {
        mode.couplesAvatarHeading
            ? CameraRigCouplingPolicy.wrapAngle(yaw - lockedYawOffset)
            : CameraRigCouplingPolicy.wrapAngle(currentAvatarYaw)
    }

    mutating func resetToDefault(avatarYaw: Float? = nil) {
        clearSitOverride(for: .enterMovementFollow)
        if mode == .mouselook, mouselookExitDistance == nil {
            return
        }
        mode = .follow
        hasFocusTarget = false
        focusTarget = nil
        freeOffset = .zero
        lockedYawOffset = 0
        distance = clampDistance(CameraRigCouplingPolicy.defaultDistance)
        pitch = CameraRigCouplingPolicy.defaultPitch
        if let avatarYaw { yaw = CameraRigCouplingPolicy.wrapAngle(avatarYaw) }
    }
}

enum CameraRigCouplingPolicy {
    static let minDistance: Float = 1.2
    static let maxDistance: Float = 64
    /// Finite ceiling when Disable Camera Constraints is enabled (matches `WorldRenderQualityConfig` 512 m max draw distance).
    static let unconstrainedMaxDistance: Float = 512
    static let defaultDistance: Float = 7.5
    static let defaultFocusDistance: Float = 2.6
    static let defaultAvatarHeadHeight: Float = 1.65
    static let defaultPitch: Float = 0.32

    static func effectiveMaxDistance(constraintsDisabled: Bool) -> Float {
        constraintsDisabled ? unconstrainedMaxDistance : maxDistance
    }

    /// Wrap radians into (-pi, pi]; non-finite -> 0 (Android pin).
    static func wrapAngle(_ radians: Float) -> Float {
        if !radians.isFinite { return 0 }
        let twoPi = Float.pi * 2
        var a = (radians + Float.pi).truncatingRemainder(dividingBy: twoPi)
        if a < 0 { a += twoPi }
        return a - Float.pi
    }

    /// Android resolveMovementStep, verbatim thresholds: yaw-change
    /// 0.02 rad with movement input else 0.03; explicit turn wins;
    /// coupled turn pulse emits +/-1 while heading changes (autoPilot
    /// idle only), then one turn=0 settle dispatch; camera-only modes
    /// never alter avatarYaw and never dispatch on camera motion.
    static func resolveMovementStep(
        mode: CameraRigMode, cameraYaw: Float, lockedYawOffset: Float,
        currentAvatarYaw: Float, lastDispatchedAvatarYaw: Float,
        hasMovementInput: Bool, explicitTurn: Int, stateChanged: Bool,
        moveRefreshDue: Bool, autoPilotIdle: Bool,
        cameraTurnPulseActive: Bool
    ) -> CameraMovementStep {
        let coupled = mode.couplesAvatarHeading
        let targetAvatarYaw = coupled
            ? wrapAngle(cameraYaw - lockedYawOffset)
            : wrapAngle(currentAvatarYaw)
        let yawDelta = wrapAngle(targetAvatarYaw - lastDispatchedAvatarYaw)
        let yawThreshold: Float = hasMovementInput ? 0.02 : 0.03
        let avatarYawChanged = coupled && abs(yawDelta) > yawThreshold
        let effectiveTurn: Int
        if explicitTurn != 0 {
            effectiveTurn = explicitTurn
        } else if avatarYawChanged && autoPilotIdle {
            effectiveTurn = yawDelta > 0 ? 1 : -1
        } else {
            effectiveTurn = 0
        }
        let turnSettled = !avatarYawChanged && !hasMovementInput && cameraTurnPulseActive
        let shouldDispatch = stateChanged
            || (hasMovementInput && (moveRefreshDue || avatarYawChanged))
            || (avatarYawChanged && autoPilotIdle)
            || turnSettled
        return CameraMovementStep(shouldDispatch: shouldDispatch,
                                  avatarYaw: targetAvatarYaw,
                                  effectiveTurn: effectiveTurn)
    }
}
