// Linkpoint for iOS — centralized 3D math helpers
// (mirror cycle 459, landed cycle 460).
//
// Swift translation of Android PR #116 feature commit
// 4ea36fc33a9aefff9769a6c751c0cd491179becc
// "Centralize 3D math helpers in core/scene/Math.kt"
// (22 files, +423/-382, parent
// abbdd3dd77388387cfc8e0e6d4cbae73919d3254; read exactly
// via PAT gh.py, STATUS 200). Android deleted the local
// dot/cross/normalize/conjugate/smoothstep/composeTRS/
// computeNormals copies in 20 call-site files and routed
// them through core/scene/Math.kt + new MathTest (171
// lines, 6 tests). This file is the iOS central home;
// names are namespaced (SceneMath.*) because the iOS
// tree already has CameraVec3, GlowVec3, Vec3D448,
// VoiceParityPolicy.Vec3 and SIMD3<Float> helpers —
// landing rewires those call sites, it does not add a
// second global Vec3/Quat.
//
// iOS parameters ONLY: touch/single-window/safe-area/
// lifecycle/entitlements are unaffected (pure math, no
// UI, no state); Swift + Filament-Metal shell over
// linkpoint-base iosArm64/iosSimulatorArm64 XCFramework.
// NOT a macOS copy. Landed cycle 460 on
// Kaleaon/Linkpoint-Apple main (parent 9e790263);
// AuroraAtmosphere.smoothstep, Collada normalize/
// computeNormals (+Y fallback) and MeshUploadEncoder
// computeNormals (+Z fallback) rewired through here,
// wrappers preserved. No Xcode here: Apple proof
// pending, UNVERIFIED-ON-APPLE.
//
// Exact Android contract mirrored:
// - Vec3.normalized(eps=1e-12, fallback=(0,0,1)):
//   length > eps (strict) divides, else fallback.
//   Call sites pass eps 1e-6 fallback +X (renderer,
//   CameraRig, FrustumCuller, PredictiveTexture-
//   Preloader, WorldPicker) or eps 1e-5 (Aurora with
//   per-axis fallbacks +X/+Z/-Y/+Z, SharedScene-
//   Diagnostics +X).
// - Quat.normalized(eps=1e-6, fallback=IDENTITY);
//   conjugate/inverse = (-x,-y,-z,w) (unit quats).
// - smoothstep: equal edges -> x < edge0 ? 0 : 1
//   (no NaN); else t clamped [0,1], t*t*(3-2t).
//   Replaces AuroraAtmosphere/Glow local copies.
// - composeTrsMatrix: column-major T*R*diag(sx,sy,sz)
//   into out[16], returned; scalar, Vec3+Quat+per-axis
//   and Vec3+Quat+uniform (default scale 1) overloads.
//   Swift: `into:` is inout (value semantics — no
//   assertSame identity as in Kotlin).
// - normalizeVec3Array: packed xyz triples in place,
//   eps=1e-12, fallback +Z; trailing partial triple
//   untouched (while i+2 < count).
// - computeSmoothNormals: area-weighted (unnormalized
//   cross accumulated per vertex), out-of-range index
//   triangles skipped, eps=1e-12 fallback +Z;
//   AvatarBodyMesh passes eps 1e-8, Collada passes
//   fallback +Y, DynamicPrimEffects passes
//   fallbackNormals (per-vertex previous normals,
//   themselves normalized with length floored at eps,
//   missing components from fallback).

import Foundation
import simd

public enum SceneMath {
    public struct Vec3: Equatable {
        public var x: Float
        public var y: Float
        public var z: Float
        public init(_ x: Float, _ y: Float, _ z: Float) {
            self.x = x; self.y = y; self.z = z
        }

        public static let zero = Vec3(0, 0, 0)
        public static func + (a: Vec3, b: Vec3) -> Vec3 {
            Vec3(a.x + b.x, a.y + b.y, a.z + b.z)
        }

        public static func - (a: Vec3, b: Vec3) -> Vec3 {
            Vec3(a.x - b.x, a.y - b.y, a.z - b.z)
        }

        public static func * (a: Vec3, s: Float) -> Vec3 {
            Vec3(a.x * s, a.y * s, a.z * s)
        }

        public func dot(_ o: Vec3) -> Float {
            x * o.x + y * o.y + z * o.z
        }

        public func cross(_ o: Vec3) -> Vec3 {
            Vec3(y * o.z - z * o.y,
                 z * o.x - x * o.z,
                 x * o.y - y * o.x)
        }

        public func length() -> Float { sqrt(dot(self)) }
        public func normalized(
            eps: Float = 1e-12,
            fallback: Vec3 = Vec3(0, 0, 1)
        ) -> Vec3 {
            let l = length()
            return l > eps ? Vec3(x / l, y / l, z / l) : fallback
        }
    }

    public struct Quat: Equatable {
        public var x: Float
        public var y: Float
        public var z: Float
        public var w: Float
        public init(_ x: Float, _ y: Float, _ z: Float, _ w: Float) {
            self.x = x; self.y = y; self.z = z; self.w = w
        }

        public static let identity = Quat(0, 0, 0, 1)
        public func conjugate() -> Quat { Quat(-x, -y, -z, w) }
        /// Inverse rotation; rotations here are unit
        /// quaternions, so the conjugate is the inverse.
        public func inverse() -> Quat { conjugate() }
        public func normalized(
            eps: Float = 1e-6,
            fallback: Quat = .identity
        ) -> Quat {
            let l = sqrt(x * x + y * y + z * z + w * w)
            return l > eps
                ? Quat(x / l, y / l, z / l, w / l) : fallback
        }

        public static func aroundZ(_ angle: Float) -> Quat {
            Quat(0, 0, sin(angle / 2), cos(angle / 2))
        }
    }

    /// Normalize a `SIMD3<Float>`, returning `fallback` when
    /// `simd_length(v) <= eps`.
    public static func normalized(
        _ v: SIMD3<Float>,
        eps: Float = 1e-6,
        fallback: SIMD3<Float> = SIMD3<Float>(1, 0, 0)
    ) -> SIMD3<Float> {
        let len = simd_length(v)
        return len > eps ? v / len : fallback
    }

    /// Normalize a 3-element `[Double]` vector, returning `fallback`
    /// when length `<= eps` (or `v.count < 3`).
    public static func normalized(
        _ v: [Double],
        eps: Double = 1e-12,
        fallback: [Double] = [0, 0, 1]
    ) -> [Double] {
        guard v.count >= 3 else { return fallback }
        let len = sqrt(v[0] * v[0] + v[1] * v[1] + v[2] * v[2])
        return len > eps ? [v[0] / len, v[1] / len, v[2] / len] : fallback
    }

    /// Smooth Hermite interpolation 0...1 across
    /// [edge0, edge1], guarding equal edges.
    public static func smoothstep(
        _ edge0: Float, _ edge1: Float, _ x: Float
    ) -> Float {
        if edge0 == edge1 { return x < edge0 ? 0 : 1 }
        let t = min(max((x - edge0) / (edge1 - edge0), 0), 1)
        return t * t * (3 - 2 * t)
    }

    /// Column-major 4x4 T * R * diag(sx, sy, sz).
    public static func composeTrsMatrix(
        px: Float, py: Float, pz: Float,
        qx: Float, qy: Float, qz: Float, qw: Float,
        sx: Float, sy: Float, sz: Float,
        into out: inout [Float]
    ) {
        precondition(out.count >= 16, "composeTrsMatrix needs 16")
        let xx = qx * qx, yy = qy * qy, zz = qz * qz
        let xy = qx * qy, xz = qx * qz, yz = qy * qz
        let wx = qw * qx, wy = qw * qy, wz = qw * qz
        out[0] = (1 - 2 * (yy + zz)) * sx
        out[1] = 2 * (xy + wz) * sx
        out[2] = 2 * (xz - wy) * sx
        out[3] = 0
        out[4] = 2 * (xy - wz) * sy
        out[5] = (1 - 2 * (xx + zz)) * sy
        out[6] = 2 * (yz + wx) * sy
        out[7] = 0
        out[8] = 2 * (xz + wy) * sz
        out[9] = 2 * (yz - wx) * sz
        out[10] = (1 - 2 * (xx + yy)) * sz
        out[11] = 0
        out[12] = px
        out[13] = py
        out[14] = pz
        out[15] = 1
    }

    public static func composeTrsMatrix(
        position: Vec3, rotation: Quat,
        sx: Float, sy: Float, sz: Float,
        into out: inout [Float]
    ) {
        composeTrsMatrix(
            px: position.x, py: position.y, pz: position.z,
            qx: rotation.x, qy: rotation.y,
            qz: rotation.z, qw: rotation.w,
            sx: sx, sy: sy, sz: sz, into: &out
        )
    }

    public static func composeTrsMatrix(
        position: Vec3, rotation: Quat, scale: Float = 1,
        into out: inout [Float]
    ) {
        composeTrsMatrix(
            position: position, rotation: rotation,
            sx: scale, sy: scale, sz: scale, into: &out
        )
    }

    /// Normalize packed (x, y, z) vectors in place,
    /// replacing near-zero vectors with fallback.
    public static func normalizeVec3Array(
        _ vectors: inout [Float],
        eps: Float = 1e-12,
        fallback: Vec3 = Vec3(0, 0, 1)
    ) {
        var i = 0
        while i + 2 < vectors.count {
            let x = vectors[i], y = vectors[i + 1], z = vectors[i + 2]
            let len = sqrt(x * x + y * y + z * z)
            if len > eps {
                vectors[i] = x / len
                vectors[i + 1] = y / len
                vectors[i + 2] = z / len
            } else {
                vectors[i] = fallback.x
                vectors[i + 1] = fallback.y
                vectors[i + 2] = fallback.z
            }
            i += 3
        }
    }

    /// Area-weighted smooth vertex normals for triangle
    /// indices over packed positions.
    public static func computeSmoothNormals(
        positions: [Float],
        indices: [Int],
        eps: Float = 1e-12,
        fallback: Vec3 = Vec3(0, 0, 1),
        fallbackNormals: [Float]? = nil
    ) -> [Float] {
        let vertexCount = positions.count / 3
        var normals = [Float](repeating: 0, count: positions.count)
        var i = 0
        while i + 2 < indices.count {
            let ia = indices[i], ib = indices[i + 1], ic = indices[i + 2]
            if (0 ..< vertexCount).contains(ia),
               (0 ..< vertexCount).contains(ib),
               (0 ..< vertexCount).contains(ic) {
                let a = ia * 3, b = ib * 3, c = ic * 3
                let ux = positions[b] - positions[a]
                let uy = positions[b + 1] - positions[a + 1]
                let uz = positions[b + 2] - positions[a + 2]
                let vx = positions[c] - positions[a]
                let vy = positions[c + 1] - positions[a + 1]
                let vz = positions[c + 2] - positions[a + 2]
                let nx = uy * vz - uz * vy
                let ny = uz * vx - ux * vz
                let nz = ux * vy - uy * vx
                normals[a] += nx; normals[a + 1] += ny; normals[a + 2] += nz
                normals[b] += nx; normals[b + 1] += ny; normals[b + 2] += nz
                normals[c] += nx; normals[c + 1] += ny; normals[c + 2] += nz
            }
            i += 3
        }
        guard let fallbackNormals else {
            normalizeVec3Array(&normals, eps: eps, fallback: fallback)
            return normals
        }
        var k = 0
        while k + 2 < normals.count {
            let x = normals[k], y = normals[k + 1], z = normals[k + 2]
            let len = sqrt(x * x + y * y + z * z)
            if len > eps {
                normals[k] = x / len
                normals[k + 1] = y / len
                normals[k + 2] = z / len
            } else {
                let fx = k < fallbackNormals.count
                    ? fallbackNormals[k] : fallback.x
                let fy = k + 1 < fallbackNormals.count
                    ? fallbackNormals[k + 1] : fallback.y
                let fz = k + 2 < fallbackNormals.count
                    ? fallbackNormals[k + 2] : fallback.z
                let fLen = max(sqrt(fx * fx + fy * fy + fz * fz), eps)
                normals[k] = fx / fLen
                normals[k + 1] = fy / fLen
                normals[k + 2] = fz / fLen
            }
            k += 3
        }
        return normals
    }
}
