// Linkpoint for iOS — mesh skinning palette, unknown-joint rule
// (mirror cycle 178).
//
// The Swift mirror of the PR #21 half of Android trunk
// `MeshSkinner.palette` (`core/scene/AvatarRig.kt`, merge 81ff505b,
// v2.0.0.95) — the unknown/custom-joint fallback only.
//
// PR #21 rule: an unknown/custom joint used to fall back to
// `pelvis * bindShape` — parenting the custom joint rigidly to the
// pelvis in bind pose, which collapsed its vertices onto the pelvis
// transform and lost the mesh's authored bind pose. It now falls
// back to the pelvis while RETAINING its inverse-bind transform:
// `pelvis * inverseBind[j] * bindShape`, so its vertices remain in
// the mesh's authored bind pose.
//
// SCOPE: only the fallback is ported here, as a pure function over
// the pelvis matrix the caller supplies. The full palette (known
// joints via `AvatarPose.pelvisMatrix()` + rest scale + pelvis
// offset) is NOT ported — iOS has no `AvatarPose` mirror yet (the
// avatar-system cycle owns it; `MeshSkin` here carries the trunk
// fields, see `MeshAssetDiagnostics.swift`). When that mirror lands,
// this file is where the known-joint branch goes, using the same
// `mul4` below.
//
// Matrices are 16 floats in column-major order (`m[col * 4 + row]`)
// — the same convention as the trunk and as
// `MeshAssetDiagnostics.determinant3x3FromMat4`.

import Foundation

/// Joint-palette math for skinned meshes. Pure functions, no
/// platform state.
enum MeshSkinner {
    /// Column-major 4x4 multiply: `mul4(a, b)` is the matrix that
    /// applies `b` first, then `a` — the trunk `mul4` convention.
    /// Pure translations compose additively, which is what the
    /// fallback test pins.
    static func mul4(_ a: [Float], _ b: [Float]) -> [Float] {
        precondition(a.count >= 16 && b.count >= 16, "mul4 needs 16-float matrices")
        var out = [Float](repeating: 0, count: 16)
        for col in 0 ..< 4 {
            for row in 0 ..< 4 {
                var sum: Float = 0
                for k in 0 ..< 4 {
                    sum += a[k * 4 + row] * b[col * 4 + k]
                }
                out[col * 4 + row] = sum
            }
        }
        return out
    }

    /// A 16-float column-major translation matrix.
    static func translation(_ x: Float, _ y: Float, _ z: Float) -> [Float] {
        [1, 0, 0, 0,
         0, 1, 0, 0,
         0, 0, 1, 0,
         x, y, z, 1]
    }

    /// A 16-float column-major rotation matrix built from a `PoserQuat`.
    static func rotation(from q: PoserQuat) -> [Float] {
        let len = sqrt(q.x * q.x + q.y * q.y + q.z * q.z + q.w * q.w)
        guard len > 1e-6 else {
            return [1, 0, 0, 0,
                    0, 1, 0, 0,
                    0, 0, 1, 0,
                    0, 0, 0, 1]
        }
        let x = q.x / len
        let y = q.y / len
        let z = q.z / len
        let w = q.w / len

        let xx = x * x
        let yy = y * y
        let zz = z * z
        let xy = x * y
        let xz = x * z
        let yz = y * z
        let wx = w * x
        let wy = w * y
        let wz = w * z

        return [
            1 - 2 * (yy + zz), 2 * (xy + wz), 2 * (xz - wy), 0,
            2 * (xy - wz), 1 - 2 * (xx + zz), 2 * (yz + wx), 0,
            2 * (xz + wy), 2 * (yz - wx), 1 - 2 * (xx + yy), 0,
            0, 0, 0, 1,
        ]
    }

    /// The PR #21 unknown-joint fallback palette matrix for joint
    /// `j`: `pelvis * inverseBind[j] * bindShape`. The caller
    /// supplies the current pelvis matrix (from the pose); the skin
    /// supplies the authored bind data. `j` must index
    /// `skin.inverseBind`.
    static func unknownJointPaletteMatrix(
        skin: MeshSkin,
        pelvisMatrix: [Float],
        jointIndex j: Int
    ) -> [Float] {
        mul4(pelvisMatrix, mul4(skin.inverseBind[j], skin.bindShape))
    }
}
