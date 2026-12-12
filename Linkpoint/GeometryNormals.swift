// Linkpoint for iOS — geometry normal helpers (mirror cycle 178).
//
// The Swift mirror of the normal-transform rules Android PR #21
// ("Fix geometry and rendering parity gaps", merge 81ff505b,
// `GlesShaderLibrary.kt` + `DynamicPrimEffects.kt`) landed on
// Linkpoint-Android main as v2.0.0.95.
//
// Two rules, both pure math, both shared by the prim-volume builder
// (`PrimVolume.swift`) and the flexible-prim deformer
// (`DynamicPrimEffects.swift`):
//   1. INVERSE-TRANSPOSE NORMAL TRANSFORM — a normal must be
//      transformed by the inverse transpose of the model matrix, not
//      by the matrix itself. With a non-uniform scale (or any shear)
//      the plain `mat3(model) * normal` skews the lighting. The
//      GLSL helper Android added is ported verbatim below
//      (`transformNormal`), including the determinant-sign term that
//      keeps normals outward under a mirror (negative-determinant)
//      transform. On iOS there is no Metal world view yet (O116.5),
//      so there is no shader to patch — the Metal vertex shader
//      MUST use this same transform (not `float3x3(model) * normal`)
//      when that view lands. Until then the CPU-side users are the
//      prim-volume builder and the flexi deformer.
//   2. AREA-WEIGHTED NORMAL RECOMPUTE — after vertices move, normals
//      are recomputed from the deformed triangles (cross products
//      accumulated per vertex, then normalized); a vertex whose
//      accumulated normal is degenerate falls back to its original
//      normalized normal. `WaterPrimRender`'s water-surface rule
//      (faces with local scaled normal z > 0.5) reads face normals,
//      so on a flexible water-marked prim it now sees deformed
//      normals — the correct shape, not a regression (s460 audit).

import Foundation

/// Geometry normal math shared by the prim-volume builder and the
/// flexible-prim deformer. Pure functions, no platform state.
enum GeometryNormals {
    /// Transform a normal by the inverse transpose of a 4x4
    /// column-major matrix (16 floats, `m[col * 4 + row]`), returning
    /// a unit normal. This is Android PR #21's GLSL
    /// `transformNormal` ported verbatim:
    ///   x/y/z are the matrix's first three columns; the cofactor
    ///   rows are `cross(y, z)`, `cross(z, x)`, `cross(x, y)`; the
    ///   determinant sign keeps the result outward under a mirror.
    ///   One deliberate deviation: where the GLSL `sign()` yields 0
    ///   for a singular matrix (determinant exactly 0, inverse
    ///   transpose undefined), this uses +1, so the cofactor
    ///   direction survives instead of collapsing to a zero normal.
    /// A result shorter than 1e-5 falls back to +Z (the d6a4cc1c
    /// `transformedLength > 1e-5` guard), matching the builder's
    /// degenerate-normal rule.
    static func transformNormal(matrix m: [Float], normal: CameraVec3) -> CameraVec3 {
        guard m.count >= 12 else { return normal.normalized() }
        let x = CameraVec3(x: m[0], y: m[1], z: m[2])
        let y = CameraVec3(x: m[4], y: m[5], z: m[6])
        let z = CameraVec3(x: m[8], y: m[9], z: m[10])
        let detSign: Float = (x.dot(y.cross(z)) >= 0) ? 1 : -1
        let out = CameraVec3(
            x: detSign * (y.cross(z).x * normal.x + z.cross(x).x * normal.y + x.cross(y).x * normal.z),
            y: detSign * (y.cross(z).y * normal.x + z.cross(x).y * normal.y + x.cross(y).y * normal.z),
            z: detSign * (y.cross(z).z * normal.x + z.cross(x).z * normal.y + x.cross(y).z * normal.z)
        )
        let transformedLength = out.length()
        return transformedLength > 1e-5 ? out * (1 / transformedLength) : CameraVec3(x: 0, y: 0, z: 1)
    }

    /// Recompute per-vertex normals from triangles: accumulate each
    /// triangle's (unnormalized) cross-product normal into its three
    /// vertices, then normalize. A vertex whose accumulated normal is
    /// degenerate (length <= 1e-12) keeps its fallback normal
    /// (normalized; a missing/short fallback becomes +Z). Indices are
    /// consumed in triples; out-of-range indices are skipped.
    /// This is the PR #21 `DynamicPrimEffects` recompute, factored
    /// out so the prim-volume builder's `Builder.build` uses the
    /// identical rule.
    static func recomputedNormals(
        positions: [Float],
        indices: [Int],
        fallbackNormals: [Float]
    ) -> [Float] {
        let n = positions.count / 3
        var out = [Float](repeating: 0, count: n * 3)
        var t = 0
        while t + 2 < indices.count {
            let ia = indices[t], ib = indices[t + 1], ic = indices[t + 2]
            if (0 ..< n).contains(ia) && (0 ..< n).contains(ib) && (0 ..< n).contains(ic) {
                let a = ia * 3, b = ib * 3, c = ic * 3
                let ab = CameraVec3(
                    x: positions[b] - positions[a],
                    y: positions[b + 1] - positions[a + 1],
                    z: positions[b + 2] - positions[a + 2]
                )
                let ac = CameraVec3(
                    x: positions[c] - positions[a],
                    y: positions[c + 1] - positions[a + 1],
                    z: positions[c + 2] - positions[a + 2]
                )
                let nrm = ab.cross(ac)
                for q in [a, b, c] {
                    out[q] += nrm.x
                    out[q + 1] += nrm.y
                    out[q + 2] += nrm.z
                }
            }
            t += 3
        }
        for v in 0 ..< n {
            let i = v * 3
            let len = sqrt(out[i] * out[i] + out[i + 1] * out[i + 1] + out[i + 2] * out[i + 2])
            if len > 1e-12 {
                out[i] /= len
                out[i + 1] /= len
                out[i + 2] /= len
            } else {
                let fx = i < fallbackNormals.count ? fallbackNormals[i] : 0
                let fy = (i + 1) < fallbackNormals.count ? fallbackNormals[i + 1] : 0
                let fz = (i + 2) < fallbackNormals.count ? fallbackNormals[i + 2] : 1
                let flen = max(sqrt(fx * fx + fy * fy + fz * fz), 1e-12)
                out[i] = fx / flen
                out[i + 1] = fy / flen
                out[i + 2] = fz / flen
            }
        }
        return out
    }
}
