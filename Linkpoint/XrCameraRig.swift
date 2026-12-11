// Linkpoint for iOS — XR camera rig: per-eye view + projection math
// (U-33, mirror cycle 71; design §9, session 274).
//
// The pure-Swift mirror of the Android trunk's
// `core/.../xr/XrCameraRig.kt` (Linkpoint-Android session 274,
// Dec 2, 2026 — UNCOMMITTED on the trunk at mirror time: local
// working tree only, blob SHA pinned in the cycle-71 vectors;
// cycle 72 re-verifies against the landed trunk). Design §9 is
// the authority; the trunk file is the cross-check, not the pin.
//
// Conventions (the trunk's own, pinned here so the native bridge
// and the Filament stereo views agree with the flat world instead
// of inventing a second one):
// - SL world, z-up, metres. Identity head orientation looks along
//   +X with up +Z — the orbit camera's convention (WorldRenderer:
//   yaw 0 = +X, lookAt up (0, 0, 1)).
// - Orientation is a quaternion [x, y, z, w], the same convention
//   as Environment.directionFrom, which rotates +X.
// - forward = q·(1,0,0), up = q·(0,0,1), right = q·(0,1,0);
//   (forward, right, up) is right-handed (forward × right = up).
// - Left eye is head − (IPD/2)·right, right eye head + (IPD/2)·right;
//   eye target = eye position + forward — the exact triple Filament's
//   Camera.lookAt(eye, target, up) takes.
// - The live path uses the per-eye poses from xrLocateViews verbatim
//   (the runtime already applies the wearer's IPD); the IPD-derived
//   split here exists for the flat fallback and for procedural poses
//   only. Default IPD 0.064 m is the trunk fallback only.
// - Projection is the standard asymmetric frustum in OpenGL clip
//   convention (near → NDC z −1, far → +1), row-major [Double] 16.
//
// NAME COLLISION PIN — read before the first Xcode build: if this
// seam ever lands in linkpoint-base commonMain, the core's Kotlin
// `XrCameraRig` / `XrEye` / `EyeView` / `XrFov` WILL be exported
// into Swift under exactly these names when the base XCFramework is
// linked, and these shell types must be renamed or prefixed first.
// The seam is trunk-only today (no base XR surface exists), so the
// trunk names stand here — the same pin the cycle-70 VoiceEngine
// file carries for the voice engine.
//
// TRANSLATION NOTES (Kotlin → Swift, deliberate):
// - `DoubleArray` → `[Double]`; `object XrCameraRig` → a caseless
//   enum namespace (the Swift form of a Kotlin object).
// - Kotlin `require` → Swift `precondition`: the house form for a
//   programmer-error contract in this repo (EnvironmentLight,
//   PunctualLight, WaterGlint all mirror trunk `require` this way).
//   A violated precondition traps where Kotlin's require throws —
//   the contract ("never call with these inputs") is identical,
//   the failure mode is the Swift one.
// - No ARKit / RealityKit anywhere: the iOS XR runtime question is
//   NOT decided, and this file must not decide it. No native code,
//   no loader, no device leg — the seam only.

import Foundation

/// Per-eye view + projection math for the Phase 6 OpenXR spike.
/// Pure Swift, no Apple XR framework imports, no native code.
enum XrCameraRig {
    /// Trunk fallback IPD (m) — used only when the runtime supplies
    /// no per-eye poses.
    static let defaultIPDMeters: Double = 0.064

    enum XrEye {
        case left
        case right
    }

    /// One eye's `lookAt` triple, ready for a Filament camera.
    struct EyeView: Equatable {
        /// Eye position, SL world metres, z-up.
        let eye: [Double]
        /// Eye position + forward — the lookAt target.
        let target: [Double]
        /// The eye's up vector (q·(0,0,1)).
        let up: [Double]
    }

    /// Per-eye field of view from the runtime (`XrFovf`): angles in
    /// radians; left/down are negative.
    struct XrFov {
        let angleLeft: Double
        let angleRight: Double
        let angleUp: Double
        let angleDown: Double
    }

    /// Rotates `v` by the quaternion `q` ([x, y, z, w]); `q` is
    /// normalised first, so a non-unit quaternion still rotates
    /// correctly, and a zero-norm quaternion is the identity. Agrees
    /// with `Environment.directionFrom` on +X (checked in the
    /// cycle-71 vectors, T5).
    static func rotateVector(_ q: [Double], _ v: [Double]) -> [Double] {
        precondition(q.count == 4, "quaternion must have 4 components")
        precondition(v.count == 3, "vector must have 3 components")
        precondition(
            q.allSatisfy { $0.isFinite } && v.allSatisfy { $0.isFinite },
            "non-finite quaternion/vector"
        )
        let n = sqrt(q.reduce(0.0) { $0 + $1 * $1 })
        if n < 1e-9 { return v }
        let x = q[0] / n
        let y = q[1] / n
        let z = q[2] / n
        let w = q[3] / n
        // v' = v + w·t + q.xyz × t, t = 2·(q.xyz × v).
        let tx = 2.0 * (y * v[2] - z * v[1])
        let ty = 2.0 * (z * v[0] - x * v[2])
        let tz = 2.0 * (x * v[1] - y * v[0])
        return [
            v[0] + w * tx + (y * tz - z * ty),
            v[1] + w * ty + (z * tx - x * tz),
            v[2] + w * tz + (x * ty - y * tx),
        ]
    }

    /// One eye's view from a head pose. `headPosition` is metres in
    /// SL world, `headOrientation` a [x, y, z, w] quaternion.
    /// `ipdMeters` must be ≥ 0.
    static func eyeView(
        headPosition: [Double],
        headOrientation: [Double],
        eye: XrEye,
        ipdMeters: Double = defaultIPDMeters
    ) -> EyeView {
        precondition(headPosition.count == 3, "head position must have 3 components")
        precondition(headOrientation.count == 4, "head orientation must have 4 components")
        precondition(
            headPosition.allSatisfy { $0.isFinite }
                && headOrientation.allSatisfy { $0.isFinite },
            "non-finite head pose"
        )
        precondition(ipdMeters.isFinite && ipdMeters >= 0.0, "IPD must be finite and >= 0")
        let forward = rotateVector(headOrientation, [1.0, 0.0, 0.0])
        let up = rotateVector(headOrientation, [0.0, 0.0, 1.0])
        let right = rotateVector(headOrientation, [0.0, 1.0, 0.0])
        let half = ipdMeters / 2.0
        let sign = (eye == .left) ? -1.0 : 1.0
        let eyePos = (0 ..< 3).map { headPosition[$0] + sign * half * right[$0] }
        let target = (0 ..< 3).map { eyePos[$0] + forward[$0] }
        return EyeView(eye: eyePos, target: target, up: up)
    }

    /// Flat mode (no session): both eyes take the orbit camera's
    /// eye/target/up, so XR is a second presentation of the one world.
    static func flatEyeViews(
        eye: [Double],
        target: [Double],
        up: [Double]
    ) -> (EyeView, EyeView) {
        precondition(
            eye.count == 3 && target.count == 3 && up.count == 3,
            "flat eye/target/up must have 3 components each"
        )
        precondition(
            eye.allSatisfy { $0.isFinite }
                && target.allSatisfy { $0.isFinite }
                && up.allSatisfy { $0.isFinite },
            "non-finite flat camera"
        )
        let view = EyeView(eye: eye, target: target, up: up)
        return (view, view)
    }

    /// Asymmetric-frustum projection from a runtime per-eye FOV plus
    /// near/far (both > 0, far > near). Row-major 4×4, OpenGL clip
    /// convention.
    static func fovToProjection(fov: XrFov, near: Double, far: Double) -> [Double] {
        precondition(
            fov.angleLeft.isFinite && fov.angleRight.isFinite
                && fov.angleUp.isFinite && fov.angleDown.isFinite,
            "non-finite FOV"
        )
        precondition(
            near > 0.0 && near.isFinite && far > near && far.isFinite,
            "need 0 < near < far"
        )
        let left = near * tan(fov.angleLeft)
        let right = near * tan(fov.angleRight)
        let bottom = near * tan(fov.angleDown)
        let top = near * tan(fov.angleUp)
        precondition(right > left && top > bottom, "FOV must span a non-empty frustum")
        return frustum(left: left, right: right, bottom: bottom, top: top, near: near, far: far)
    }

    /// Symmetric projection from a vertical FOV (radians) + aspect —
    /// the flat world's shape (WorldRenderer uses 60° vertical). The
    /// rig never re-derives the flat camera's projection; this is the
    /// per-eye symmetric fallback only.
    static func symmetricProjection(
        verticalFovRadians: Double,
        aspect: Double,
        near: Double,
        far: Double
    ) -> [Double] {
        precondition(
            verticalFovRadians > 0.0 && verticalFovRadians < Double.pi
                && verticalFovRadians.isFinite,
            "vertical FOV must be in (0, PI)"
        )
        precondition(aspect > 0.0 && aspect.isFinite, "aspect must be > 0")
        precondition(
            near > 0.0 && near.isFinite && far > near && far.isFinite,
            "need 0 < near < far"
        )
        let top = near * tan(verticalFovRadians / 2.0)
        let right = top * aspect
        return frustum(left: -right, right: right, bottom: -top, top: top, near: near, far: far)
    }

    private static func frustum(
        left: Double,
        right: Double,
        bottom: Double,
        top: Double,
        near: Double,
        far: Double
    ) -> [Double] {
        var m = [Double](repeating: 0.0, count: 16)
        m[0] = 2.0 * near / (right - left)
        m[2] = (right + left) / (right - left)
        m[5] = 2.0 * near / (top - bottom)
        m[6] = (top + bottom) / (top - bottom)
        m[10] = -(far + near) / (far - near)
        m[11] = -2.0 * far * near / (far - near)
        m[14] = -1.0
        return m
    }

    /// Projects a view-space point through row-major `m` to NDC
    /// (divides by w).
    static func project(_ m: [Double], x: Double, y: Double, z: Double) -> [Double] {
        precondition(m.count == 16, "projection matrix must have 16 components")
        let w = m[12] * x + m[13] * y + m[14] * z + m[15]
        precondition(w != 0.0 && w.isFinite, "projection w is 0")
        return [
            (m[0] * x + m[1] * y + m[2] * z + m[3]) / w,
            (m[4] * x + m[5] * y + m[6] * z + m[7]) / w,
            (m[8] * x + m[9] * y + m[10] * z + m[11]) / w,
        ]
    }
}
