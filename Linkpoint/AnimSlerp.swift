// Linkpoint for iOS — .anim rotation slerp (mirror cycle 133, design §14).
//
// Swift-side mirror of the trunk's KeyframeAnim.slerpQuat / nlerpQuat
// (Linkpoint-Android remote main 8b9d7f38, "fix(core): slerp .anim
// rotation interpolation instead of nlerp", parent 9ef900e7,
// committed 2026-12-04T13:54:23Z): spherical linear interpolation
// between unit quaternions — the interpolation the official viewer
// (LLKeyframeMotion) uses for .anim rotation keys, giving constant
// angular velocity between keys. The previous normalized lerp ran
// fast near the keys and slow mid-span; the difference is small per
// key but accumulates across a multi-key track.
//
// Operates on CameraQuat (CameraPresets.swift) — the tree's quat
// type, the Swift mirror of core Quat. No new quat type.
//
// NOT the Director's interpolation: DirectorSampler.nlerp stays the
// pinned camera-path default (D66.11 — rotation is nlerp between the
// segment's keyframe rotations); this file is the .anim surface only.
// The two nlerps differ on purpose: the trunk's nlerpQuat returns
// Quat.IDENTITY on a degenerate (len <= 1e-6) lerp, while the
// Director's returns the input — each surface keeps its own, and
// nothing in this file touches DirectorSampler.swift or
// DirectorPlayback.swift.
//
// No .anim player exists on iOS yet (no AnimDecoder /
// AnimationPlayer); sampleRotation + blendRotations are the seam
// the player lands on: sampleRotation mirrors
// KeyframeAnim.sampleRotation (binary search, span guard, alpha
// clamp, slerp), blendRotations mirrors AnimationPlayer's
// blend-accumulation loop (remaining-weight take, first
// contribution from identity, later ones ratio-blended).
//
// No Xcode compile — Apple proof pending.

import Foundation

/// One rotation key of a .anim joint track — the trunk's
/// KeyframeAnim.RotKey (time + rotation), as the seam for the
/// future .anim decoder.
struct AnimRotKey: Equatable {
    var time: Float
    var rotation: CameraQuat
}

/// One weighted rotation contribution to a player blend — the
/// trunk AnimationPlayer's per-animation JointRotContrib (rot +
/// weight) after ease-in/out, in priority order (the trunk sorts
/// by priority descending before the loop). Weights are the
/// already-eased per-animation weights; the loop spends them
/// against `remaining` exactly like the trunk.
struct AnimBlendContribution: Equatable {
    var rotation: CameraQuat
    var weight: Float
}

enum AnimSlerp {

    /// Fallback threshold, pinned from the trunk: dot > 1 - 1e-6
    /// means near-identical, where sin(theta) ~ 0 would divide by ~0.
    static let nearIdenticalDot: Float = 1 - 1e-6

    /// Spherical linear interpolation between unit quaternions
    /// [a] and [b] — the trunk's KeyframeAnim.slerpQuat, verbatim.
    /// Shortest arc (negates [b] when the dot is negative, since q
    /// and -q are the same rotation); falls back to [nlerp] when
    /// near-identical.
    static func slerp(_ a: CameraQuat, _ b: CameraQuat, _ t: Float) -> CameraQuat {
        var bx = b.x; var by = b.y; var bz = b.z; var bw = b.w
        var dot = a.x * bx + a.y * by + a.z * bz + a.w * bw
        if dot < 0 {
            bx = -bx; by = -by; bz = -bz; bw = -bw
            dot = -dot
        }
        if dot > nearIdenticalDot {
            return nlerp(a, CameraQuat(x: bx, y: by, z: bz, w: bw), t)
        }
        let theta = acos(min(max(dot, -1), 1))
        let sinTheta = sin(theta)
        let w0 = sin((1 - t) * theta) / sinTheta
        let w1 = sin(t * theta) / sinTheta
        return CameraQuat(
            x: a.x * w0 + bx * w1,
            y: a.y * w0 + by * w1,
            z: a.z * w0 + bz * w1,
            w: a.w * w0 + bw * w1
        )
    }

    /// Normalized lerp between unit quaternions — the trunk's
    /// KeyframeAnim.nlerpQuat, verbatim: the near-identical
    /// fallback for [slerp], not a general interpolator.
    /// Degenerate (len <= 1e-6) returns .identity — the trunk's
    /// rule, NOT the Director's (DirectorSampler.nlerp returns
    /// the input there; that surface is untouched).
    static func nlerp(_ a: CameraQuat, _ b: CameraQuat, _ t: Float) -> CameraQuat {
        var bx = b.x; var by = b.y; var bz = b.z; var bw = b.w
        let dot = a.x * bx + a.y * by + a.z * bz + a.w * bw
        if dot < 0 {
            bx = -bx; by = -by; bz = -bz; bw = -bw
        }
        let omt = 1 - t
        let x = a.x * omt + bx * t
        let y = a.y * omt + by * t
        let z = a.z * omt + bz * t
        let w = a.w * omt + bw * t
        let len = sqrt(x * x + y * y + z * z + w * w)
        if len > 1e-6 {
            return CameraQuat(x: x / len, y: y / len, z: z / len, w: w / len)
        }
        return .identity
    }

    /// Interpolated rotation for [keys] at timeline time [t] —
    /// the trunk's KeyframeAnim.sampleRotation, verbatim: empty
    /// returns nil; one key or t at/below the first key returns
    /// the first rotation; t at/above the last returns the last;
    /// otherwise binary-search the bracketing pair, span <= 1e-6
    /// returns the later rotation, else slerp at the clamped alpha.
    static func sampleRotation(keys: [AnimRotKey], t: Float) -> CameraQuat? {
        guard !keys.isEmpty else { return nil }
        if keys.count == 1 || t <= keys.first!.time { return keys.first!.rotation }
        if t >= keys.last!.time { return keys.last!.rotation }
        var lo = 0
        var hi = keys.count - 1
        while lo + 1 < hi {
            let mid = (lo + hi) / 2
            if keys[mid].time <= t { lo = mid } else { hi = mid }
        }
        let a = keys[lo]
        let b = keys[hi]
        let span = b.time - a.time
        if span <= 1e-6 { return b.rotation }
        let alpha = min(max((t - a.time) / span, 0), 1)
        return slerp(a.rotation, b.rotation, alpha)
    }

    /// Blends [contributions] (priority order, already-eased
    /// weights) into one rotation — the trunk AnimationPlayer's
    /// blend-accumulation loop, verbatim: each contribution takes
    /// take = weight * remaining (clamped to [0, remaining]); the
    /// first spends from identity, later ones blend at
    /// ratio = take / (totalApplied + take); stops when remaining
    /// <= 1e-4. Empty contributions return .identity.
    static func blendRotations(_ contributions: [AnimBlendContribution]) -> CameraQuat {
        var acc = CameraQuat.identity
        var totalApplied: Float = 0
        var remaining: Float = 1
        for c in contributions {
            if remaining <= 1e-4 { break }
            let take = min(max(c.weight * remaining, 0), remaining)
            if totalApplied <= 1e-4 {
                acc = slerp(.identity, c.rotation, take)
            } else {
                let ratio = take / (totalApplied + take)
                acc = slerp(acc, c.rotation, ratio)
            }
            totalApplied += take
            remaining -= take
        }
        return acc
    }
}
