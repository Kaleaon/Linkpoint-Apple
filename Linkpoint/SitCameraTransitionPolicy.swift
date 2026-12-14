import Foundation

// MARK: - Sit-camera clearing on camera transitions

// (mirror cycle 549, Android PR #403)
//
// Origin: Linkpoint-Android PR #403 "Clear sit camera on
// mode, preset, custom angle, and bookmark transitions"
// (merge dfc728a056, head 5b657651155cdb7504b6589c9b59d7c0
// c5cc7109, 2 files +160/-0: CameraRig.kt +9 clearSitCamera
// calls, CameraRigCouplingTest.kt +151). It is the only
// substantive user-facing Android landing since cycle 548
// closed (the rest of aaf71c41...518cac30 is CI/tooling);
// the linkpoint-base burst to be4b4163 is shared-core work
// the shells consume, not a shell contract to re-mirror.
// Apple head ef693ae9 (Filament Metal viewport + typed
// localization + base-pin/TestFlight merges) does not carry
// this: CameraRigCouplingPolicy still records sit-camera
// wiring as separate catch-up and has no sit fields.
//
// Android semantics mirrored, as one bounded contract:
//  * A simulator sit camera (AvatarSitResponse eye/at
//    offsets plus the live seat frame origin/rotation)
//    overrides only the ORBIT pose; a zero at-offset looks
//    at the avatar head, a missing frame origin falls back
//    to the avatar position, a missing frame rotation
//    leaves offsets unrotated.
//  * applySitCamera: forceMouselook clears any override
//    and enters mouselook; a non-zero offset pair installs
//    the override in ORBIT; both-zero clears.
//  * PR #403: EVERY deliberate camera transition clears
//    the override first — focusOn, enterMovementFollow,
//    enterCameraOnlyOrbit, enterCameraOnlyPan,
//    toggleMouselook (enter AND exit), cycleMode,
//    snapToPreset, snapToCustomAngle, applyBookmark — so
//    a later return to ORBIT resolves the fresh orbit
//    pose, never the stale seat pose. (orbit/zoom/pan
//    already cleared before #403; they stay clearing.)
//
// iOS translation — touch, single-window phone/tablet,
// safe areas/notch, strict scene lifecycle; never the
// Android or macOS shell: the override is session-only
// value state. It is never persisted, never restored
// after relaunch or scene reconnect, and a backgrounded
// scene does not resurrect a cleared override; the host
// re-applies it only from a fresh AvatarSitResponse.
// Touch drag/pinch route through the same clearing
// transitions as the on-screen camera controls, so a
// gesture and a button can never disagree about whether
// the seat pose still owns the camera.
//
// Credited, not duplicated: CameraRigCouplingPolicy /
// CameraRigCouplingState (modes, presets, custom angles,
// touch drag, zoom), CameraBookmarkPolicy (bookmark
// model + ORBIT/MOUSELOOK/FOCUS/FREE_PAN wire modes),
// CameraPresets (CameraVec3/CameraQuat math).
//
// Defects not copied: Android clears sit state inside
// toggleMouselook even when the toggle is a no-op for the
// user (here the clear is explicit in the outcome, so the
// host can announce it); non-finite offsets from the wire
// would poison the pose (rejected here); a partial frame
// update (origin without rotation) silently mixing seat
// generations (frame updates are atomic here);
// source-string contract tests.

/// Pure policy for PR #403's sit-camera clearing contract.
enum SitCameraTransitionPolicy {
    // MARK: Sit override value

    /// Simulator-supplied sit camera. All four fields clear
    /// together — there is no partial override state.
    struct Override: Equatable {
        var eyeOffset: CameraVec3
        var atOffset: CameraVec3
        var frameOrigin: CameraVec3?
        var frameRotation: CameraQuat?

        /// Android installs only when at least one offset is
        /// non-zero; both-zero means "no sit camera".
        var isInstallable: Bool {
            eyeOffset != .zero || atOffset != .zero
        }

        var isFinite: Bool {
            [eyeOffset, atOffset].allSatisfy(Self.isFinite)
                && (frameOrigin.map(Self.isFinite) ?? true)
                && (frameRotation.map(Self.isFinite) ?? true)
        }

        private static func isFinite(_ v: CameraVec3) -> Bool {
            v.x.isFinite && v.y.isFinite && v.z.isFinite
        }

        private static func isFinite(_ q: CameraQuat) -> Bool {
            q.x.isFinite && q.y.isFinite && q.z.isFinite && q.w.isFinite
        }
    }

    /// Which pose owns the camera after a decision.
    enum PoseSource: String, Equatable {
        case sitOverride
        case freshOrbit
        case modePose
    }

    // MARK: Transitions

    /// Every deliberate camera transition. All of them
    /// clear the sit override (PR #403); the associated
    /// values only decide the resulting mode.
    enum Transition: Equatable {
        case focusOn
        case enterMovementFollow
        case enterCameraOnlyOrbit
        case enterCameraOnlyPan
        case toggleMouselook
        case cycleMode
        case snapToPreset(CameraSnapPreset)
        case snapToCustomAngle(CameraSnapAngle)
        case applyBookmark(CameraBookmarkMode)
        // Pre-#403 clearing gestures, kept in the same table
        // so touch and buttons share one decision point.
        case orbitDrag
        case pinchZoom
        case panDrag

        var label: String {
            switch self {
            case .focusOn: return "Focus"
            case .enterMovementFollow: return "Follow"
            case .enterCameraOnlyOrbit: return "Free Orbit"
            case .enterCameraOnlyPan: return "Camera Pan"
            case .toggleMouselook: return "Mouselook"
            case .cycleMode: return "Cycle Camera Mode"
            case .snapToPreset(let preset): return preset.label
            case .snapToCustomAngle: return "Custom Angle"
            case .applyBookmark: return "Camera Bookmark"
            case .orbitDrag: return "Orbit"
            case .pinchZoom: return "Zoom"
            case .panDrag: return "Pan"
            }
        }
    }

    struct Outcome: Equatable {
        /// Always nil after a transition — stated, not implied.
        var override: Override?
        var mode: CameraRigMode
        var clearedOverride: Bool
        var poseSource: PoseSource
        /// VoiceOver announcement for the camera change;
        /// nil when nothing user-visible changed.
        var announcement: String?
    }

    /// Resulting mode for a transition from `current`.
    /// Mode mapping mirrors CameraRigCouplingState; preset
    /// and custom-angle snaps stay in follow (the coupling
    /// state owns yaw/pitch/distance), bookmarks restore
    /// their stored wire mode.
    static func resultingMode(
        for transition: Transition,
        from current: CameraRigMode
    ) -> CameraRigMode {
        switch transition {
        case .focusOn, .enterCameraOnlyOrbit:
            return .freeOrbit
        case .enterMovementFollow, .snapToPreset, .snapToCustomAngle:
            return .follow
        case .enterCameraOnlyPan, .panDrag:
            return .cameraPan
        case .toggleMouselook:
            return current == .mouselook ? .follow : .mouselook
        case .cycleMode:
            switch current {
            case .follow: return .freeOrbit
            case .freeOrbit: return .cameraPan
            case .cameraPan: return .mouselook
            case .mouselook: return .follow
            }
        case .applyBookmark(let bookmarkMode):
            switch bookmarkMode {
            case .orbit: return .follow
            case .mouselook: return .mouselook
            case .focus: return .freeOrbit
            case .freePan: return .cameraPan
            }
        case .orbitDrag, .pinchZoom:
            return current
        }
    }

    /// Apply one deliberate transition: the sit override
    /// clears first, unconditionally (PR #403), even when
    /// the resulting mode is the mode already active.
    static func apply(
        _ transition: Transition,
        currentMode: CameraRigMode,
        override: Override?
    ) -> Outcome {
        let mode = resultingMode(for: transition, from: currentMode)
        let cleared = override != nil
        let announcement: String?
        if cleared {
            announcement = "Sit camera cleared. \(transition.label)."
        } else if mode != currentMode {
            announcement = "\(mode.label)."
        } else {
            announcement = nil
        }
        return Outcome(
            override: nil,
            mode: mode,
            clearedOverride: cleared,
            poseSource: mode == .follow ? .freshOrbit : .modePose,
            announcement: announcement
        )
    }

    // MARK: Installing / updating the override

    enum InstallOutcome: Equatable {
        case installed(Override)
        case forcedMouselook
        case cleared
        case rejectedNonFinite
    }

    /// Android applySitCamera, with non-finite wire values
    /// rejected instead of poisoning the pose.
    static func install(
        eyeOffset: CameraVec3,
        atOffset: CameraVec3,
        forceMouselook: Bool
    ) -> InstallOutcome {
        if forceMouselook { return .forcedMouselook }
        let candidate = Override(
            eyeOffset: eyeOffset, atOffset: atOffset,
            frameOrigin: nil, frameRotation: nil
        )
        if !candidate.isFinite { return .rejectedNonFinite }
        if !candidate.isInstallable { return .cleared }
        return .installed(candidate)
    }

    /// Live seat frame update. Atomic: origin and rotation
    /// move together, and only while an override is live —
    /// a late frame for a cleared seat never resurrects it.
    static func updateFrame(
        _ override: Override?,
        origin: CameraVec3?,
        rotation: CameraQuat?
    ) -> Override? {
        guard var live = override else { return nil }
        if let origin, !Override.isFiniteValue(origin) { return live }
        if let rotation, !Override.isFiniteValue(rotation) { return live }
        live.frameOrigin = origin
        live.frameRotation = rotation
        return live
    }

    // MARK: Pose resolution

    struct Pose: Equatable {
        var eye: CameraVec3
        var center: CameraVec3
        var source: PoseSource
    }

    /// Sit pose when an installable override owns follow
    /// mode; otherwise nil and the caller resolves its
    /// fresh orbit/mode pose. Zero at-offset looks at the
    /// head; missing frame origin falls back to the avatar
    /// position; missing rotation leaves offsets unrotated.
    static func sitPose(
        override: Override?,
        mode: CameraRigMode,
        avatarPosition: CameraVec3,
        headPosition: CameraVec3
    ) -> Pose? {
        guard mode == .follow, let override,
              override.isInstallable, override.isFinite else {
            return nil
        }
        let origin = override.frameOrigin ?? avatarPosition
        let eye = origin + rotated(override.eyeOffset, by: override.frameRotation)
        let center: CameraVec3
        if override.atOffset == .zero {
            center = headPosition
        } else {
            center = origin + rotated(override.atOffset, by: override.frameRotation)
        }
        return Pose(eye: eye, center: center, source: .sitOverride)
    }

    private static func rotated(
        _ v: CameraVec3,
        by rotation: CameraQuat?
    ) -> CameraVec3 {
        guard let rotation else { return v }
        return rotation.rotate(v)
    }

    // MARK: iOS lifecycle

    /// The override is session-only: never persisted, and
    /// scene backgrounding/reconnect never restores one.
    /// Only a fresh AvatarSitResponse installs it again.
    static func overrideAfterSceneReconnect() -> Override? { nil }

    static let persistsOverride = false
}

extension SitCameraTransitionPolicy.Override {
    static func isFiniteValue(_ v: CameraVec3) -> Bool {
        v.x.isFinite && v.y.isFinite && v.z.isFinite
    }

    static func isFiniteValue(_ q: CameraQuat) -> Bool {
        q.x.isFinite && q.y.isFinite && q.z.isFinite && q.w.isFinite
    }
}
