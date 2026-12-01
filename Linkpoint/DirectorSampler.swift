// Linkpoint for iOS — Director sampler (U-66, design §14).
//
// Swift-side mirror of the base `DirectorSampler`
// (core/scene/DirectorSampler.kt, base remote main 63b2ca34).
// Pure Catmull-Rom on the timeline's own spacing, plus the
// straight-line option.
//
// Per-segment parameter u = (t − t0)/(t1 − t0) with the uniform CR
// formula on segment-local u (D66.11 — whether Aurora weights
// tangents by segment duration is unverified, G-U66-5; the uniform
// form is the pinned default). Rotation is nlerp between the
// segment's keyframe rotations at the same u. With
// `smoothStartEnd` the time parameter is eased (smoothstep) on the
// first/last segment only.
//
// The sampler is pure time → frame: stop holds live in the player
// (DirectorPlayback.swift), which maps wall time to track time
// and pauses at stops.

import Foundation

/// One sampled view: the camera state of record at a track time.
struct DirectorFrameValue: Equatable {
    var position: CameraVec3
    var rotation: CameraQuat
    /// The focus point (lock target when locked, else position +
    /// forward × resolved focus distance).
    var focus: CameraVec3
    var fovRadians: Float
    /// The resolved focus distance in metres (lock-target distance
    /// when locked, else the lens value).
    var focusDistance: Float?
    /// The lock target active at this frame, if any.
    var lock: DirectorLockTargetValue?
    /// The camera state this frame publishes (mode Flycam — a free
    /// path camera, D66.21).
    var cameraState: CameraStateValue
}

enum DirectorSampler {

    /// Focus distance used when the track lens carries none (shell
    /// default unresolved in core).
    static let defaultFocusDistanceMetres: Float = 10

    /// Samples `track` at `timeSeconds` (clamped to
    /// [0, totalDuration]). `resolveLock` maps a lock target to
    /// its current world position, or nil when it is gone.
    static func sampleAt(
        track: DirectorTrackValue,
        timeSeconds: Double,
        resolveLock: (DirectorLockTargetValue) -> CameraVec3? = { _ in nil }
    ) -> DirectorFrameValue? {
        let kfs = track.keyframes
        guard !kfs.isEmpty else { return nil }
        if kfs.count == 1 {
            let kf = kfs[0]
            return frameAt(track: track, keyframe: kf, rotation: kf.rotation, fovRadians: kf.fovRadians, resolveLock: resolveLock)
        }
        let total = track.totalDuration()
        let t = min(max(timeSeconds, 0.0), total)
        // The segment containing t (the last segment at exactly total).
        var seg = 0
        while seg < track.segmentCount() - 1 && t >= kfs[seg + 1].timeSeconds {
            seg += 1
        }
        let k0 = kfs[seg]
        let k1 = kfs[seg + 1]
        let span = k1.timeSeconds - k0.timeSeconds
        var u = span > 0.0 ? (t - k0.timeSeconds) / span : 0.0
        if track.smoothStartEnd && (seg == 0 || seg == track.segmentCount() - 1) {
            u = smoothstep(u)
        }
        let position: CameraVec3
        switch track.curve {
        case .straight:
            position = lerpVec(k0.position, k1.position, Float(u))
        case .catmullRom:
            let p0 = seg - 1 >= 0 ? kfs[seg - 1].position : k0.position
            let p3 = seg + 2 < kfs.count ? kfs[seg + 2].position : k1.position
            position = catmullRom(p0, k0.position, k1.position, p3, Float(u))
        }
        let rotation = nlerp(k0.rotation, k1.rotation, Float(u))
        let fov = k0.fovRadians + (k1.fovRadians - k0.fovRadians) * Float(u)
        let frameKeyframe = DirectorKeyframeValue(
            id: UUID().uuidString,
            timeSeconds: t,
            position: position,
            rotation: rotation,
            fovRadians: fov,
            durationSeconds: 0.0,
            lock: k0.lock
        )
        return frameAt(track: track, keyframe: frameKeyframe, rotation: rotation, fovRadians: fov, resolveLock: resolveLock)
    }

    /// The path length of segment `index` (sampled polyline, 16
    /// steps; exact for straight lines — the polyline collapses to
    /// the chord).
    static func segmentLength(track: DirectorTrackValue, index: Int) -> Double {
        guard index >= 0 && index < track.segmentCount() else { return 0.0 }
        let kfs = track.keyframes
        let k0 = kfs[index]
        let k1 = kfs[index + 1]
        let steps = 16
        var length = 0.0
        var prev = k0.position
        for s in 1...steps {
            let u = Float(s) / Float(steps)
            let p: CameraVec3
            switch track.curve {
            case .straight:
                p = lerpVec(k0.position, k1.position, u)
            case .catmullRom:
                let p0 = index - 1 >= 0 ? kfs[index - 1].position : k0.position
                let p3 = index + 2 < kfs.count ? kfs[index + 2].position : k1.position
                p = catmullRom(p0, k0.position, k1.position, p3, u)
            }
            length += Double((p - prev).length())
            prev = p
        }
        return length
    }

    /// The standard uniform Catmull-Rom point at `u` in [0, 1]
    /// through P1 → P2 with neighbours P0, P3:
    /// 0.5 × [(2P1) + (−P0+P2)u + (2P0−5P1+4P2−P3)u² +
    /// (−P0+3P1−3P2+P3)u³].
    static func catmullRom(
        _ p0: CameraVec3, _ p1: CameraVec3, _ p2: CameraVec3, _ p3: CameraVec3,
        _ u: Float
    ) -> CameraVec3 {
        let u2 = u * u
        let u3 = u2 * u
        return CameraVec3(
            x: 0.5 * ((2 * p1.x) + (-p0.x + p2.x) * u + (2 * p0.x - 5 * p1.x + 4 * p2.x - p3.x) * u2 + (-p0.x + 3 * p1.x - 3 * p2.x + p3.x) * u3),
            y: 0.5 * ((2 * p1.y) + (-p0.y + p2.y) * u + (2 * p0.y - 5 * p1.y + 4 * p2.y - p3.y) * u2 + (-p0.y + 3 * p1.y - 3 * p2.y + p3.y) * u3),
            z: 0.5 * ((2 * p1.z) + (-p0.z + p2.z) * u + (2 * p0.z - 5 * p1.z + 4 * p2.z - p3.z) * u2 + (-p0.z + 3 * p1.z - 3 * p2.z + p3.z) * u3)
        )
    }

    /// Normalized lerp between unit quaternions (antipodal-safe:
    /// the short way round).
    static func nlerp(_ a: CameraQuat, _ b: CameraQuat, _ t: Float) -> CameraQuat {
        let bb: CameraQuat
        if a.x * b.x + a.y * b.y + a.z * b.z + a.w * b.w < 0 {
            bb = CameraQuat(x: -b.x, y: -b.y, z: -b.z, w: -b.w)
        } else {
            bb = b
        }
        let x = a.x + (bb.x - a.x) * t
        let y = a.y + (bb.y - a.y) * t
        let z = a.z + (bb.z - a.z) * t
        let w = a.w + (bb.w - a.w) * t
        let len = sqrt(x * x + y * y + z * z + w * w)
        if len > 1e-6 {
            return CameraQuat(x: x / len, y: y / len, z: z / len, w: w / len)
        }
        return a
    }

    private static func lerpVec(_ a: CameraVec3, _ b: CameraVec3, _ t: Float) -> CameraVec3 {
        CameraVec3(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t, z: a.z + (b.z - a.z) * t)
    }

    private static func smoothstep(_ u: Double) -> Double {
        let c = min(max(u, 0.0), 1.0)
        return c * c * (3.0 - 2.0 * c)
    }

    /// Builds the frame for a sampled keyframe view: the focus is
    /// the lock target's position when locked (D66.13), else
    /// position + forward × resolved focus distance (the lens
    /// value; null = shell default, carried through unresolved).
    private static func frameAt(
        track: DirectorTrackValue,
        keyframe kf: DirectorKeyframeValue,
        rotation: CameraQuat,
        fovRadians: Float,
        resolveLock: (DirectorLockTargetValue) -> CameraVec3?
    ) -> DirectorFrameValue {
        let lock = kf.lock
        let lockPos = lock.map { resolveLock($0) } ?? nil
        let focus: CameraVec3
        let focusDistance: Float?
        if let lock = lock, let lockPos = lockPos {
            focus = lockPos
            focusDistance = (lockPos - kf.position).length()
        } else {
            let d = track.lens.focusDistance
            let forward = kf.rotation.rotate(CameraVec3(x: 1, y: 0, z: 0))
            if let d = d {
                focus = kf.position + forward * d
            } else {
                focus = kf.position + forward * defaultFocusDistanceMetres
            }
            focusDistance = d
        }
        return DirectorFrameValue(
            position: kf.position,
            rotation: rotation,
            focus: focus,
            fovRadians: fovRadians,
            focusDistance: focusDistance,
            lock: lockPos != nil ? lock : nil,
            cameraState: CameraStateValue(
                position: kf.position,
                rotation: rotation,
                focus: focus,
                fovRadians: fovRadians,
                mode: .flycam
            )
        )
    }
}
