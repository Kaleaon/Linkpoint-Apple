// Linkpoint for iOS — Director track model (U-66, design §14).
//
// Swift-side mirror of the base `DirectorTrack` / `DirectorKeyframe` /
// `DirectorLockTarget` / `DirectorLens` / `DirectorIsolation`
// (core/scene/Director.kt, base remote main 63b2ca34 — the U-66 core
// landing, record 7336281c). The core owns the track model, the
// validation rules, the pace model and the D66.1–D66.24 decisions;
// the shell mirrors them in Swift so the timeline sheet, the
// keyframe capture and the playback controls work without a
// round-trip through Kotlin types on every frame, and drives the
// live camera through the bridge's `driveCamera(to:)` until the
// C-ABI Director verbs land.
//
// Decisions carried verbatim from the landing record:
// - D66.1 positions are GLOBAL — region coordinates are never stored.
// - D66.2 per-keyframe lock targets. D66.3 DoF is track-level (the
//   lens). D66.4 a lock steers rotation only. D66.5 persistence per
//   the `linkpoint-pose` precedent (see DirectorPersistence.swift).
// - D66.8 the RLVa gate (`DirectorGateDecision`, allow-all until
//   U-42) is checked at start AND per scrub/lock AND per playback
//   tick — the player in DirectorPlayback.swift does the checking,
//   this file only carries the decision type.
// - D66.11 uniform Catmull-Rom (see DirectorSampler.swift).
// - D66.12 pace: a segment's duration IS the time to the next
//   keyframe. D66.20 a time edit moves only that keyframe (the two
//   adjacent durations adjust; later keyframes do NOT move).
// - D66.23 the duration/time invariant: pace edits rewrite
//   durations and re-derive times; time edits rewrite times and
//   re-derive durations. D66.24 `addKeyframe` places at the
//   keyframe's own time (the playhead capture); silently re-timing
//   a capture to the end duplicated the last keyframe's time and
//   failed validation — never do that again.
// - D66.16 keyframe capture shares the U-65 CmdLine `pos|focus|
//   roll` spec (`toCameraSpec` / `parseCameraSpec` below).
// - D66.21 playback frames are mode Flycam. D66.22 publish stops
//   playback (the bridge's `directorSetTrack` stops first).
//
// Scope guards (landing record): a local camera tool — never moves
// the avatar, never sends the track/playback state to the grid,
// never shows another avatar's name for a lock target; recording
// is local capture only. U-72 (replay) is separate — do not build
// it here.
//
// Naming: the `Value` suffix follows the CameraPresets.swift
// convention — the framework exports `linkpoint_base.DirectorTrack`
// etc. once the XCFramework is linked, so the Swift mirrors are
// `DirectorTrackValue` and friends, never bare `DirectorTrack`.
//
// KOTLIN/NATIVE INTEROP — CONFIRM AT FIRST XCODE BUILD
// (UNVERIFIED-ON-APPLE): this file is pure Swift and needs no
// framework types. The bridge's conversions (SessionBridge) DO
// touch the framework when the `lp_director_*` C-ABI verbs land
// (D66.19, proposed-only — no such symbols exist yet); until then
// the Swift player drives the camera through `updateCameraState`,
// never faking a core call.
//
// Honest limits (never faked, never invented):
// - The lock resolver has no scene to resolve against yet — the
//   player plays a locked segment FREE when the target cannot be
//   resolved (core spec §6.3: a missing target never aborts), and
//   the bridge's resolver returns nil until the nearby/scene feed
//   exists. The lock target is stored on the keyframe for the core
//   machine once the C-ABI lands.
// - Catmull-Rom tangent weighting by segment duration is
//   unverified (G-U66-5); the uniform form is the pinned default.
// - The timeline strip + window, in-world path drawing, format
//   bars + rule-of-thirds overlay, green-screen key color, and
//   free-camera + photo-window integration are follow-up (the
//   overlay and the path drawing need the 3D view); this chunk is
//   the model + sampler + player + persistence + timeline sheet +
//   recorder seam.

import Foundation

// MARK: - Roll-aware camera math (mirror of core/scene/Camera.kt)

extension CameraQuat {
    /// Hamilton product — the core `Quat.times` formula, verbatim.
    static func * (a: CameraQuat, b: CameraQuat) -> CameraQuat {
        CameraQuat(
            x: a.w * b.x + a.x * b.w + a.y * b.z - a.z * b.y,
            y: a.w * b.y - a.x * b.z + a.y * b.w + a.z * b.x,
            z: a.w * b.z + a.x * b.y - a.y * b.x + a.z * b.w,
            w: a.w * b.w - a.x * b.x - a.y * b.y - a.z * b.z
        )
    }

    /// Rotation of `angle` radians about `axis` (need not be unit
    /// length) — the core `Quat.aroundAxis`, verbatim.
    static func aroundAxis(_ axis: CameraVec3, angle: Float) -> CameraQuat {
        let a = axis.normalized()
        let s = sin(angle / 2)
        return CameraQuat(x: a.x * s, y: a.y * s, z: a.z * s, w: cos(angle / 2))
    }

    /// The zero-roll look-at with `rollRadians` composed onto it
    /// (U-66, F368.4): a roll quaternion about the view forward
    /// axis, applied after the look-at. Roll 0 reproduces `lookAt`
    /// exactly. The roll never changes the forward direction.
    static func lookAt(eye: CameraVec3, target: CameraVec3, rollRadians: Float) -> CameraQuat {
        let base = lookAt(eye: eye, target: target)
        if rollRadians == 0 { return base }
        let forward = base.rotate(CameraVec3(x: 1, y: 0, z: 0))
        return aroundAxis(forward, angle: rollRadians) * base
    }

    /// The roll of this rotation around its view-forward axis, in
    /// radians (D66.15): the angle between the world-up projected
    /// onto the plane perpendicular to the forward direction and
    /// this rotation's own up projected the same way. Positive =
    /// right-hand rotation about the forward axis. Round-trips
    /// `lookAt(eye:target:roll:)` for non-vertical views.
    func rollRadians() -> Float {
        let forward = rotate(CameraVec3(x: 1, y: 0, z: 0)).normalized()
        let up = rotate(CameraVec3(x: 0, y: 0, z: 1))
        let worldUp: CameraVec3 = abs(forward.z) > 0.999
            ? CameraVec3(x: 0, y: 1, z: 0) : CameraVec3(x: 0, y: 0, z: 1)
        let ref = (worldUp - forward * forward.dot(worldUp)).normalized()
        let measured = (up - forward * forward.dot(up)).normalized()
        let cross = ref.cross(measured)
        return atan2(cross.dot(forward), ref.dot(measured))
    }

    /// This rotation with `rollRadians` composed onto it — the view
    /// turns around its own forward axis.
    func withRoll(_ rollRadians: Float) -> CameraQuat {
        if rollRadians == 0 { return self }
        let forward = rotate(CameraVec3(x: 1, y: 0, z: 0))
        return CameraQuat.aroundAxis(forward, angle: rollRadians) * self
    }
}

extension CameraStateValue {
    /// This state with `rollRadians` composed onto its rotation
    /// (U-66): position, focus and fov are unchanged.
    func withRoll(_ rollRadians: Float) -> CameraStateValue {
        if rollRadians == 0 { return self }
        return CameraStateValue(
            position: position,
            rotation: rotation.withRoll(rollRadians),
            focus: focus,
            fovRadians: fovRadians,
            mode: mode
        )
    }

    /// This state's roll around its view-forward axis, in radians
    /// (U-66; 0 for a zero-roll look-at).
    func rollRadians() -> Float { rotation.rollRadians() }
}

// MARK: - Track enums

/// Path interpolation between keyframes — the Swift mirror of core
/// `DirectorCurve`.
enum DirectorCurveValue: String, Equatable {
    /// Catmull-Rom on the timeline's own spacing (default).
    case catmullRom = "catmull_rom"
    /// Straight lines between keyframes.
    case straight = "straight"
}

/// Picture formats — the Swift mirror of core `DirectorFormat`.
/// The aspect ratio is the stored value; bar geometry is the
/// shell's (the overlay needs the 3D view).
enum DirectorFormatValue: String, Equatable, CaseIterable {
    case sixteenNine = "16:9"
    case oneEightFive = "1.85:1"
    case twoOne = "2:1"
    case twoThreeNine = "2.39:1"
    case fourThree = "4:3"
    case oneOne = "1:1"
    case nineSixteen = "9:16"

    var aspect: Double {
        switch self {
        case .sixteenNine: return 16.0 / 9.0
        case .oneEightFive: return 1.85
        case .twoOne: return 2.0
        case .twoThreeNine: return 2.39
        case .fourThree: return 4.0 / 3.0
        case .oneOne: return 1.0
        case .nineSixteen: return 9.0 / 16.0
        }
    }

    var labelKey: L10nKey {
        switch self {
        case .sixteenNine: return L10n.Shell.Typed.EnumLabel.directorFormat16x9
        case .oneEightFive: return L10n.Shell.Typed.EnumLabel.directorFormat185x1
        case .twoOne: return L10n.Shell.Typed.EnumLabel.directorFormat2x1
        case .twoThreeNine: return L10n.Shell.Typed.EnumLabel.directorFormat239x1
        case .fourThree: return L10n.Shell.Typed.EnumLabel.directorFormat4x3
        case .oneOne: return L10n.Shell.Typed.EnumLabel.directorFormat1x1
        case .nineSixteen: return L10n.Shell.Typed.EnumLabel.directorFormat9x16
        }
    }
}

/// A lock target's joint — the Swift mirror of core
/// `DirectorJoint`; bone names pinned from `AvatarSkeleton`.
enum DirectorJointValue: String, Equatable, CaseIterable {
    case head
    case neck
    case chest
    case pelvis
    case handLeft = "hand_left"
    case handRight = "hand_right"

    var boneName: String {
        switch self {
        case .head: return "mHead"
        case .neck: return "mNeck"
        case .chest: return "mChest"
        case .pelvis: return "mPelvis"
        case .handLeft: return "mWristLeft"
        case .handRight: return "mWristRight"
        }
    }

    var labelKey: L10nKey {
        switch self {
        case .head: return L10n.Shell.Typed.EnumLabel.directorJointHead
        case .neck: return L10n.Shell.Typed.EnumLabel.directorJointNeck
        case .chest: return L10n.Shell.Typed.EnumLabel.directorJointChest
        case .pelvis: return L10n.Shell.Typed.EnumLabel.directorJointPelvis
        case .handLeft: return L10n.Shell.Typed.EnumLabel.directorJointHandLeft
        case .handRight: return L10n.Shell.Typed.EnumLabel.directorJointHandRight
        }
    }
}

/// Where the track's lens focuses — the Swift mirror of core
/// `DirectorFocusMode`.
enum DirectorFocusModeValue: String, Equatable {
    /// Focus follows the active lock target (falls back to the
    /// lens focus distance with no lock).
    case lockTarget = "lock_target"
    /// Focus at a fixed distance in metres.
    case distance = "distance"
}

/// Isolation mode — the Swift mirror of core
/// `DirectorIsolationMode`. M3-gated: the core carries it for
/// round-trip, never applies it; neither does this shell yet.
enum DirectorIsolationModeValue: String, Equatable {
    case everything
    case selfOnly = "self_only"
    case chosen
}

/// The isolation background — the Swift mirror of core
/// `DirectorBackground`.
enum DirectorBackgroundValue: String, Equatable {
    case live
    case flat
}

// MARK: - Lens + isolation

/// The track's lens (D66.3): the Director's own lens extends
/// U-53's PhotoTools, it does not duplicate it. Null = shell
/// default in both cases — no number is invented here.
struct DirectorLensValue: Equatable {
    var aperture: Float?
    var focusMode: DirectorFocusModeValue
    var focusDistance: Float?

    init(
        aperture: Float? = nil,
        focusMode: DirectorFocusModeValue = .lockTarget,
        focusDistance: Float? = nil
    ) {
        self.aperture = aperture
        self.focusMode = focusMode
        self.focusDistance = focusDistance
    }
}

/// Isolation, stored in the track for round-trip: everything, our
/// avatar alone, or chosen avatars/objects, on a live or flat
/// background with a key color (green first). Targets are UUIDs,
/// never names (D-U66-10). Application is the M3 renderer's, not
/// the shell's.
struct DirectorIsolationValue: Equatable {
    var mode: DirectorIsolationModeValue
    var targets: [String]
    var background: DirectorBackgroundValue
    var keyColor: String

    init(
        mode: DirectorIsolationModeValue = .everything,
        targets: [String] = [],
        background: DirectorBackgroundValue = .live,
        keyColor: String = "#00FF00"
    ) {
        self.mode = mode
        self.targets = targets
        self.background = background
        self.keyColor = keyColor
    }
}

// MARK: - Lock target

/// A lock target: a joint of our avatar or another, or an object,
/// taken from the camera's focus. A worn body counts as its wearer
/// (resolved by the session, not by a name lookup). No name is ever
/// shown for the target (D-U66-10).
struct DirectorLockTargetValue: Equatable {
    enum Kind: String, Equatable {
        case avatar
        case object

        var labelKey: L10nKey {
            switch self {
            case .avatar: return L10n.Shell.Typed.EnumLabel.directorLockAvatar
            case .object: return L10n.Shell.Typed.EnumLabel.directorLockObject
            }
        }
    }

    var kind: Kind
    var id: String
    /// The joint, avatar targets only; null for objects.
    var joint: DirectorJointValue?

    /// Well-formed: an avatar target carries a joint, an object
    /// target carries none.
    func isWellFormed() -> Bool {
        switch kind {
        case .avatar: return joint != nil
        case .object: return joint == nil
        }
    }
}

// MARK: - Keyframe

/// One keyframe: the view at `timeSeconds` — position (GLOBAL),
/// full rotation WITH roll, view angle. `durationSeconds` is the
/// time from this keyframe to the next (the LAST keyframe's
/// duration is ignored — no following segment); `stop` makes the
/// camera hold here until the user resumes; `lock` is the optional
/// per-keyframe lock target.
struct DirectorKeyframeValue: Equatable, Identifiable {
    var id: String
    var timeSeconds: Double
    var position: CameraVec3
    var rotation: CameraQuat
    var fovRadians: Float
    var durationSeconds: Double
    var stop: Bool
    var lock: DirectorLockTargetValue?

    init(
        id: String = UUID().uuidString,
        timeSeconds: Double,
        position: CameraVec3,
        rotation: CameraQuat,
        fovRadians: Float = DirectorKeyframeValue.defaultFovRadians,
        durationSeconds: Double = DirectorKeyframeValue.defaultSegmentSeconds,
        stop: Bool = false,
        lock: DirectorLockTargetValue? = nil
    ) {
        self.id = id
        self.timeSeconds = timeSeconds
        self.position = position
        self.rotation = rotation
        self.fovRadians = fovRadians
        self.durationSeconds = durationSeconds
        self.stop = stop
        self.lock = lock
    }

    /// Keyframes added in a row are 3 s apart.
    static let defaultSegmentSeconds: Double = 3.0
    /// The default view angle — the official `CameraAngle`, 60°.
    static let defaultFovRadians: Float = CameraPresetValue.defaultFovRadians

    /// The view-forward direction (+X through the rotation).
    func forward() -> CameraVec3 {
        rotation.rotate(CameraVec3(x: 1, y: 0, z: 0))
    }

    /// The focus point at `focusDistance` metres along the view.
    func focusAt(_ focusDistance: Float) -> CameraVec3 {
        position + forward() * focusDistance
    }

    /// The keyframe as a U-65 CmdLine `pos|focus|roll` spec
    /// (D66.16, F368.5): the capture operation shared with
    /// `cpcampos` / `pstcampos`. The focus is the view at
    /// `focusDistance`; the roll is the keyframe rotation's roll
    /// around the view axis.
    func toCameraSpec(focusDistance: Float) -> String {
        let focus = focusAt(focusDistance)
        return DirectorKeyframeValue.formatCameraSpec(
            position: position, focus: focus, roll: rotation.rollRadians()
        )
    }

    /// Captures the current view: position, full rotation with
    /// roll, view angle (F368.5).
    static func fromCameraState(
        _ state: CameraStateValue,
        timeSeconds: Double,
        durationSeconds: Double = defaultSegmentSeconds
    ) -> DirectorKeyframeValue {
        DirectorKeyframeValue(
            timeSeconds: timeSeconds,
            position: state.position,
            rotation: state.rotation,
            fovRadians: state.fovRadians,
            durationSeconds: durationSeconds
        )
    }

    /// Parses a U-65 CmdLine `pos|focus|roll` spec into a keyframe
    /// (D66.16): position + focus give the view direction, the roll
    /// composes onto it; the view angle is the caller's (the spec
    /// carries no fov). Null when the spec is malformed.
    static func fromCameraSpec(
        position: CameraVec3,
        focus: CameraVec3,
        roll: Float,
        timeSeconds: Double,
        durationSeconds: Double = defaultSegmentSeconds,
        fovRadians: Float = defaultFovRadians
    ) -> DirectorKeyframeValue {
        DirectorKeyframeValue(
            timeSeconds: timeSeconds,
            position: position,
            rotation: CameraQuat.lookAt(eye: position, target: focus, rollRadians: roll),
            fovRadians: fovRadians,
            durationSeconds: durationSeconds
        )
    }

    /// The U-65 CmdLine `pos|focus|roll` parse rule
    /// (`CmdLine.parseCameraSpec`): exactly three `|` parts, each
    /// vector three comma-separated floats, the roll a float.
    /// Returns the parsed triple, or nil when malformed.
    static func parseCameraSpec(_ spec: String) -> (position: CameraVec3, focus: CameraVec3, roll: Float)? {
        let parts = spec.split(separator: "|", omittingEmptySubsequences: false)
        guard parts.count == 3 else { return nil }
        func vec(_ s: Substring) -> CameraVec3? {
            let p = s.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            guard p.count == 3,
                  let x = Float(p[0]), let y = Float(p[1]), let z = Float(p[2]) else { return nil }
            return CameraVec3(x: x, y: y, z: z)
        }
        guard let position = vec(parts[0]), let focus = vec(parts[1]) else { return nil }
        let rollText = parts[2].trimmingCharacters(in: .whitespaces)
        guard let roll = Float(rollText) else { return nil }
        return (position, focus, roll)
    }

    /// The U-65 CmdLine `pos|focus|roll` format rule
    /// (`CmdLine.formatCameraSpec`): `x,y,z|x,y,z|roll`, each float
    /// printed with a trailing `.0` stripped.
    static func formatCameraSpec(position: CameraVec3, focus: CameraVec3, roll: Float) -> String {
        func fmt(_ v: CameraVec3) -> String {
            "\(formatFloat(v.x)),\(formatFloat(v.y)),\(formatFloat(v.z))"
        }
        return "\(fmt(position))|\(fmt(focus))|\(formatFloat(roll))"
    }

    /// The core `formatFloat`: Kotlin `Float.toString()` with a
    /// trailing `.0` stripped.
    static func formatFloat(_ v: Float) -> String {
        let s = "\(v)"
        return s.hasSuffix(".0") ? String(s.dropLast(2)) : s
    }
}

// MARK: - RLVa gate

/// The RLVa gate decision for a Director action (D66.8) — the
/// Swift mirror of core `EnforcementDecision` (`MacroEngine.kt`).
enum DirectorGateDecision: Equatable {
    case allow
    case deny(reason: String)
}

/// The gate itself: a closure the player calls with the action
/// name (`director-playback`, `director-scrub`, `director-lock`).
/// Allow-all until U-42 plugs the real gate in — the closure is
/// replaceable, the default is never a silent deny.
typealias DirectorGate = (String) -> DirectorGateDecision

// MARK: - Track

/// A Director track: the saved sequence. Keyframes are ordered by
/// `timeSeconds` ascending; the first is always at 0.
struct DirectorTrackValue: Equatable {
    var name: String
    var keyframes: [DirectorKeyframeValue]
    var curve: DirectorCurveValue
    var evenSpeed: Bool
    /// Ease the time parameter on the first/last segment (default
    /// OFF — no source pins a default).
    var smoothStartEnd: Bool
    var format: DirectorFormatValue
    var lens: DirectorLensValue
    var isolation: DirectorIsolationValue

    init(
        name: String,
        keyframes: [DirectorKeyframeValue] = [],
        curve: DirectorCurveValue = .catmullRom,
        evenSpeed: Bool = false,
        smoothStartEnd: Bool = false,
        format: DirectorFormatValue = .sixteenNine,
        lens: DirectorLensValue = DirectorLensValue(),
        isolation: DirectorIsolationValue = DirectorIsolationValue()
    ) {
        self.name = name
        self.keyframes = keyframes
        self.curve = curve
        self.evenSpeed = evenSpeed
        self.smoothStartEnd = smoothStartEnd
        self.format = format
        self.lens = lens
        self.isolation = isolation
    }

    /// View angle range: the window's 30°–120° slider.
    static let minFovRadians: Float = Float(30.0 * Double.pi / 180.0)
    static let maxFovRadians: Float = Float(120.0 * Double.pi / 180.0)

    /// Number of segments (keyframe pairs); 0 for an empty or
    /// single-keyframe track.
    func segmentCount() -> Int { max(0, keyframes.count - 1) }

    /// Total duration: the sum of the traversal durations of all
    /// segments (D66.12). The last keyframe's duration is ignored
    /// (no following segment); an indefinite stop hold adds
    /// nothing — it is not a duration.
    func totalDuration() -> Double {
        keyframes.dropLast().reduce(0.0) { $0 + $1.durationSeconds }
    }

    /// True when the segment starting at keyframe `index` is held:
    /// the camera stops on its keyframe.
    func isStopSegment(_ index: Int) -> Bool {
        index >= 0 && index < keyframes.count && keyframes[index].stop
    }

    /// The path length of segment `index` (sampled polyline; exact
    /// for straight lines).
    func segmentLength(_ index: Int) -> Double {
        DirectorSampler.segmentLength(track: self, index: index)
    }

    /// The segment's mean speed: length ÷ duration (0 when the
    /// duration is 0).
    func meanSpeed(_ index: Int) -> Double {
        guard index >= 0 && index < segmentCount() else { return 0.0 }
        let d = keyframes[index].durationSeconds
        return d > 0.0 ? segmentLength(index) / d : 0.0
    }

    /// Validation (the shell enforces the same rules at publish —
    /// `lp_director_set_track` returns LP_INVALID_ARGUMENT on a
    /// malformed track, once that verb exists). Empty is legal (an
    /// empty track plays nothing). Returns every error found, in
    /// check order — the strings are the core's, verbatim.
    func validate() -> [String] {
        var errors: [String] = []
        if name.trimmingCharacters(in: .whitespaces).isEmpty {
            errors.append("track name is blank")
        }
        if keyframes.isEmpty { return errors }
        if keyframes[0].timeSeconds != 0.0 {
            errors.append("first keyframe must be at 0")
        }
        for i in keyframes.indices {
            let kf = keyframes[i]
            if i > 0 && kf.timeSeconds <= keyframes[i - 1].timeSeconds {
                errors.append("keyframe \(i) time \(kf.timeSeconds) is not after \(keyframes[i - 1].timeSeconds)")
            }
            if i < keyframes.count - 1 && kf.durationSeconds <= 0.0 {
                errors.append("keyframe \(i) duration \(kf.durationSeconds) must be > 0")
            }
            // D66.23: a segment's duration IS the time to the next
            // keyframe — the sampler paces on times, the total sums
            // durations; a disagreement makes the track incoherent.
            if i < keyframes.count - 1 {
                let gap = keyframes[i + 1].timeSeconds - kf.timeSeconds
                if abs(kf.durationSeconds - gap) > 1e-6 {
                    errors.append("keyframe \(i) duration \(kf.durationSeconds) does not match the time to the next keyframe \(gap)")
                }
            }
            if kf.fovRadians < DirectorTrackValue.minFovRadians || kf.fovRadians > DirectorTrackValue.maxFovRadians {
                errors.append("keyframe \(i) fov \(kf.fovRadians) outside 30..120 degrees")
            }
            if !kf.position.isFinite() {
                errors.append("keyframe \(i) position is not finite")
            }
            if !kf.rotation.isFinite() {
                errors.append("keyframe \(i) rotation is not finite")
            }
            let lenSq = kf.rotation.x * kf.rotation.x + kf.rotation.y * kf.rotation.y
                + kf.rotation.z * kf.rotation.z + kf.rotation.w * kf.rotation.w
            if lenSq < 0.999 || lenSq > 1.001 {
                errors.append("keyframe \(i) rotation is not a unit quaternion")
            }
            if let lock = kf.lock, !lock.isWellFormed() {
                errors.append("keyframe \(i) lock is malformed")
            }
        }
        return errors
    }

    /// True when `validate` finds nothing.
    func isValid() -> Bool { validate().isEmpty }

    /// Sets segment `index`'s duration to `seconds` and moves all
    /// LATER keyframes with it. No-op outside 0..<segmentCount or
    /// for seconds ≤ 0.
    func withSegmentDuration(_ index: Int, seconds: Double) -> DirectorTrackValue {
        guard index >= 0 && index < segmentCount() && seconds > 0.0 else { return self }
        let delta = seconds - keyframes[index].durationSeconds
        if delta == 0.0 { return self }
        var out = self
        out.keyframes = keyframes.enumerated().map { i, kf in
            if i == index { return kf.with(durationSeconds: seconds) }
            if i > index { return kf.with(timeSeconds: kf.timeSeconds + delta) }
            return kf
        }
        return out
    }

    /// Stretches the total duration to `seconds`, every segment
    /// alike. No-op for seconds ≤ 0 or a zero total duration.
    /// D66.23: the times move with the durations.
    func withTotalDuration(_ seconds: Double) -> DirectorTrackValue {
        let total = totalDuration()
        guard seconds > 0.0 && total > 0.0 else { return self }
        let factor = seconds / total
        let scaled = keyframes.enumerated().map { i, kf in
            i < keyframes.count - 1
                ? kf.with(durationSeconds: kf.durationSeconds * factor) : kf
        }
        var out = self
        out.keyframes = DirectorTrackValue.timesFromDurations(scaled)
        return out
    }

    /// Even speed: the whole path at one speed — total length ÷
    /// total duration — rewriting every segment duration. Turning
    /// it OFF leaves the durations as they are (the pre-even
    /// durations are a shell undo step). Zero-length segments keep
    /// their duration (no speed is definable for them).
    /// D66.23: the times move with the durations.
    func withEvenSpeed(_ enabled: Bool) -> DirectorTrackValue {
        var out = self
        out.evenSpeed = enabled
        guard enabled && segmentCount() > 0 else { return out }
        let total = totalDuration()
        guard total > 0.0 else { return out }
        let length = (0 ..< segmentCount()).reduce(0.0) { $0 + segmentLength($1) }
        guard length > 0.0 else { return out }
        let speed = length / total
        let even = keyframes.enumerated().map { i, kf in
            if i < keyframes.count - 1 {
                let segLen = segmentLength(i)
                return segLen > 0.0 ? kf.with(durationSeconds: segLen / speed) : kf
            }
            return kf
        }
        out.keyframes = DirectorTrackValue.timesFromDurations(even)
        return out
    }

    /// Moves keyframe `index` to `seconds` (D66.20 — the decided
    /// reading of the spec's ambiguous "editing time moves later
    /// keyframes with it": the drag clamp "never past a neighbour"
    /// only makes sense when the neighbours stay put). The keyframe
    /// moves only; the two adjacent segment durations adjust
    /// (preceding grows, following shrinks by the same delta);
    /// later keyframes do NOT move. Only a SEGMENT DURATION edit
    /// moves the tail. The first keyframe stays at 0; a move is
    /// clamped to (previous time, next time).
    func withKeyframeTime(_ index: Int, seconds: Double) -> DirectorTrackValue {
        guard index >= 0 && index < keyframes.count else { return self }
        guard index != 0 else { return self }
        let prev = keyframes[index - 1].timeSeconds
        let next = index + 1 < keyframes.count ? keyframes[index + 1].timeSeconds : nil
        let clamped = min(max(seconds, prev + 1e-6), next.map { $0 - 1e-6 } ?? Double.greatestFiniteMagnitude)
        let old = keyframes[index].timeSeconds
        guard clamped != old else { return self }
        var out = self
        out.keyframes = keyframes.enumerated().map { i, kf in
            if i == index - 1 {
                return kf.with(durationSeconds: clamped - prev)
            }
            if i == index {
                return kf.with(
                    timeSeconds: clamped,
                    durationSeconds: next.map { $0 - clamped } ?? kf.durationSeconds
                )
            }
            return kf
        }
        return out
    }

    /// Replaces the keyframe with `keyframe.id` (durations
    /// re-derived from times — D66.23 — when the replacement moves
    /// it).
    func withKeyframe(_ keyframe: DirectorKeyframeValue) -> DirectorTrackValue {
        guard let idx = keyframes.firstIndex(where: { $0.id == keyframe.id }) else { return self }
        var out = self
        let replaced = keyframes.enumerated().map { i, kf in i == idx ? keyframe : kf }
        out.keyframes = DirectorTrackValue.durationsFromTimes(replaced)
        return out
    }

    /// Adds a keyframe at `atSeconds`, or at the keyframe's own
    /// time when it is set (> 0), or 3 s after the last (row-add
    /// spacing) when neither is given (D66.24 — the keyframe's own
    /// time is the playhead capture; silently re-timing a capture
    /// to the end duplicated the last keyframe's time and failed
    /// validation).
    func addKeyframe(_ keyframe: DirectorKeyframeValue, atSeconds: Double? = nil) -> DirectorTrackValue {
        let t: Double
        if let at = atSeconds {
            t = at
        } else if keyframe.timeSeconds > 0.0 {
            t = keyframe.timeSeconds
        } else if let last = keyframes.last {
            t = last.timeSeconds + last.durationSeconds
        } else {
            t = 0.0
        }
        let placed = keyframe.with(timeSeconds: t)
        let all = (keyframes + [placed]).sorted { $0.timeSeconds < $1.timeSeconds }
        // D66.23: inserting between two keyframes splits their
        // segment — the two adjacent durations become the two new
        // time gaps.
        var out = self
        out.keyframes = DirectorTrackValue.durationsFromTimes(all)
        return out
    }

    /// Deletes the keyframe with `id`; deleting the first moves
    /// time 0 to the next keyframe.
    func withoutKeyframe(id: String) -> DirectorTrackValue {
        let remaining = keyframes.filter { $0.id != id }
        guard remaining.count != keyframes.count else { return self }
        var shifted = remaining
        if !remaining.isEmpty, keyframes.first?.id == id {
            let delta = remaining[0].timeSeconds
            shifted = remaining.map { $0.with(timeSeconds: $0.timeSeconds - delta) }
        }
        // D66.23: deleting a middle keyframe merges its two
        // segments — the predecessor's duration becomes the merged
        // gap.
        var out = self
        out.keyframes = DirectorTrackValue.durationsFromTimes(shifted)
        return out
    }

    /// D66.23 — the duration/time invariant: re-derives every time
    /// from the durations (cumulative from 0 — pace edits that
    /// rewrite durations).
    static func timesFromDurations(_ kfs: [DirectorKeyframeValue]) -> [DirectorKeyframeValue] {
        var t = 0.0
        return kfs.enumerated().map { i, kf in
            let out = kf.with(timeSeconds: t)
            if i < kfs.count - 1 { t += kf.durationSeconds }
            return out
        }
    }

    /// D66.23 — re-derives every non-last duration from the times
    /// (edits that move keyframes).
    static func durationsFromTimes(_ kfs: [DirectorKeyframeValue]) -> [DirectorKeyframeValue] {
        kfs.enumerated().map { i, kf in
            i < kfs.count - 1
                ? kf.with(durationSeconds: kfs[i + 1].timeSeconds - kf.timeSeconds) : kf
        }
    }
}

private extension CameraVec3 {
    /// True when every component is finite.
    func isFinite() -> Bool {
        x.isFinite && y.isFinite && z.isFinite
    }
}

private extension CameraQuat {
    /// True when every component is finite.
    func isFinite() -> Bool {
        x.isFinite && y.isFinite && z.isFinite && w.isFinite
    }
}

private extension DirectorKeyframeValue {
    /// A copy with selected fields replaced (value-type `copy`
    /// helper — Swift structs have no Kotlin `copy`).
    func with(
        timeSeconds: Double? = nil,
        durationSeconds: Double? = nil
    ) -> DirectorKeyframeValue {
        DirectorKeyframeValue(
            id: id,
            timeSeconds: timeSeconds ?? self.timeSeconds,
            position: position,
            rotation: rotation,
            fovRadians: fovRadians,
            durationSeconds: durationSeconds ?? self.durationSeconds,
            stop: stop,
            lock: lock
        )
    }
}
