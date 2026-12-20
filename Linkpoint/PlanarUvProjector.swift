// Shared Second Life planar texture coordinate projection (`TEX_GEN_PLANAR`).
//
// Projects unit-prim object-space vertex positions scaled by prim dimensions onto the face's
// right-handed tangent (U) and bitangent (V) axes derived from the inverse-scale-transformed
// outward normal, matching Second Life `LLFace::getGeometryVolume` planar texgen rules.
// Free of UIKit and Metal imports so it compiles and tests in SwiftPM (`LinkpointCore`).

import Foundation
import simd

/// Compact cache key capturing whether any prim face uses `TEX_GEN_PLANAR` and the prim's
/// absolute dimensions so geometry caches share buffers when non-planar (`nil`) and rebuild
/// cleanly whenever `texGen` or scale changes on planar prims.
struct PlanarUvCacheKey: Equatable, Hashable {
    let defaultPlanar: Bool
    let explicitPlanarHash: Int
    let scaleXBits: UInt32
    let scaleYBits: UInt32
    let scaleZBits: UInt32
}

enum PlanarUvProjector {
    static let texGenMask: Int = 0x03
    static let texGenDefault: Int = 0
    static let texGenPlanar: Int = 1

    /// Second Life planar texgen scale factor: unit prim vertices live in `[-0.5, 0.5]`, so
    /// multiplying `dot(pos * scale, axis)` by `2.0` maps a default `0.5m` prim face with wire
    /// `repeat = 1.0` to `[0, 1]` and wire `repeat = 0.5` to 1.0 repeat per meter.
    static let planarUvScale: Float = 2.0

    private static let capNormalZThreshold: Float = 0.9999
    private static let minScaleEpsilon: Float = 1e-6
    private static let minNormLenSq: Float = 1e-12

    /// True when `texGen` selects planar texture coordinate generation (`TEX_GEN_PLANAR`).
    static func isPlanar(texGen: Int) -> Bool {
        (texGen & texGenMask) == texGenPlanar
    }

    /// True when `appearance` selects planar texture coordinate generation (`TEX_GEN_PLANAR`).
    static func isPlanar(_ appearance: WorldPrimFaceAppearance?) -> Bool {
        guard let appearance else { return false }
        return isPlanar(texGen: appearance.texGen)
    }

    /// True when any face appearance in `faceAppearances` uses `TEX_GEN_PLANAR`.
    static func hasAnyPlanarFace(_ faceAppearances: [Int: WorldPrimFaceAppearance]) -> Bool {
        faceAppearances.values.contains { isPlanar($0) }
    }

    /// Returns `nil` when no face uses planar mapping (preserving full geometry sharing for
    /// `TEX_GEN_DEFAULT` prims), or a deterministic `PlanarUvCacheKey`.
    static func cacheKey(
        faceAppearances: [Int: WorldPrimFaceAppearance],
        scale: SIMD3<Float>
    ) -> PlanarUvCacheKey? {
        guard hasAnyPlanarFace(faceAppearances) else { return nil }
        var explicitHash = 0
        for faceIndex in faceAppearances.keys.sorted() {
            let facePlanar = isPlanar(faceAppearances[faceIndex])
            if facePlanar {
                explicitHash = explicitHash &* 31 &+ faceIndex &* 7 &+ 1
            }
        }
        return PlanarUvCacheKey(
            defaultPlanar: false,
            explicitPlanarHash: explicitHash,
            scaleXBits: canonicalAbsScale(scale.x).bitPattern,
            scaleYBits: canonicalAbsScale(scale.y).bitPattern,
            scaleZBits: canonicalAbsScale(scale.z).bitPattern
        )
    }

    /// Applies planar UV projection to any submesh in `submeshes` whose face appearance specifies
    /// `TEX_GEN_PLANAR`. Returns `submeshes` unchanged when no face uses planar mapping.
    static func applyIfNeeded(
        submeshes: [WorldBuiltSubmesh],
        scale: SIMD3<Float>,
        faceAppearances: [Int: WorldPrimFaceAppearance]
    ) -> [WorldBuiltSubmesh] {
        guard !submeshes.isEmpty, hasAnyPlanarFace(faceAppearances) else { return submeshes }
        var anyChanged = false
        var out: [WorldBuiltSubmesh] = []
        out.reserveCapacity(submeshes.count)
        for submesh in submeshes {
            if isPlanar(faceAppearances[submesh.faceIndex]) {
                out.append(projectSubmesh(submesh, scale: scale))
                anyChanged = true
            } else {
                out.append(submesh)
            }
        }
        return anyChanged ? out : submeshes
    }

    /// Computes a copy of `submesh` whose vertex UVs are replaced with Second Life planar
    /// texture coordinates for a prim of dimensions `scale`.
    static func projectSubmesh(_ submesh: WorldBuiltSubmesh, scale: SIMD3<Float>) -> WorldBuiltSubmesh {
        guard !submesh.vertices.isEmpty else { return submesh }
        let sx = canonicalAbsScale(scale.x)
        let sy = canonicalAbsScale(scale.y)
        let sz = canonicalAbsScale(scale.z)
        var projectedVertices = submesh.vertices
        for i in projectedVertices.indices {
            let v = projectedVertices[i]
            let p = SIMD3<Float>(v.position.x * sx, v.position.y * sy, v.position.z * sz)
            let (uAxis, vAxis) = computePlanarBasis(normal: v.normal, scale: SIMD3<Float>(sx, sy, sz))
            let uCoord = simd_dot(p, uAxis) * planarUvScale + 0.5
            let vCoord = simd_dot(p, vAxis) * planarUvScale + 0.5
            projectedVertices[i].uv = SIMD2<Float>(uCoord, vCoord)
        }
        return WorldBuiltSubmesh(
            faceIndex: submesh.faceIndex,
            vertices: projectedVertices,
            indices: submesh.indices
        )
    }

    /// Computes the orthonormal right-handed planar tangent (`uAxis`) and bitangent (`vAxis`)
    /// axes for a vertex with unit-space `normal` on a prim of absolute dimensions `scale`.
    static func computePlanarBasis(
        normal: SIMD3<Float>,
        scale: SIMD3<Float>
    ) -> (uAxis: SIMD3<Float>, vAxis: SIMD3<Float>) {
        let invSx: Float = scale.x > minScaleEpsilon ? 1.0 / scale.x : 1.0
        let invSy: Float = scale.y > minScaleEpsilon ? 1.0 / scale.y : 1.0
        let invSz: Float = scale.z > minScaleEpsilon ? 1.0 / scale.z : 1.0
        var sn = SIMD3<Float>(normal.x * invSx, normal.y * invSy, normal.z * invSz)
        let nLenSq = simd_length_squared(sn)
        if nLenSq > minNormLenSq && nLenSq.isFinite {
            sn /= sqrt(nLenSq)
        } else {
            sn = SIMD3<Float>(0, 0, 1)
        }

        if abs(sn.z) < capNormalZThreshold {
            let uxRaw = -sn.y
            let uyRaw = sn.x
            let uLenSq = uxRaw * uxRaw + uyRaw * uyRaw
            let invULen: Float = uLenSq > minNormLenSq ? 1.0 / sqrt(uLenSq) : 1.0
            let ux = uxRaw * invULen
            let uy = uyRaw * invULen
            let uAxis = SIMD3<Float>(ux, uy, 0)
            let vAxis = SIMD3<Float>(-sn.z * uy, sn.z * ux, sn.x * uy - sn.y * ux)
            return (uAxis, vAxis)
        } else {
            let uAxis = SIMD3<Float>(1, 0, 0)
            let vAxis = SIMD3<Float>(0, sn.z >= 0 ? 1 : -1, 0)
            return (uAxis, vAxis)
        }
    }

    /// Pure-Swift mirror of Second Life's TextureEntry UV transform (`teUv` in Filament shaders).
    static func applyTextureEntryTransform(
        uv: SIMD2<Float>,
        repeatU: Float,
        repeatV: Float,
        offsetU: Float,
        offsetV: Float,
        rotation: Float
    ) -> SIMD2<Float> {
        let cu = uv.x - 0.5
        let cv = uv.y - 0.5
        let cs = cos(rotation)
        let sn = sin(rotation)
        let ru = cu * cs - cv * sn
        let rv = cu * sn + cv * cs
        return SIMD2<Float>(ru * repeatU + 0.5 + offsetU, rv * repeatV + 0.5 + offsetV)
    }

    private static func canonicalAbsScale(_ value: Float) -> Float {
        guard value.isFinite else { return 0 }
        let a = abs(value)
        return a == 0 ? 0 : a
    }
}
