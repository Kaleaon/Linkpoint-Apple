// Linkpoint for iOS — flexible-prim deformation (mirror cycle 178).
//
// The Swift mirror of the `FlexibleParams` half of Android trunk
// `core/scene/DynamicPrimEffects.kt` at merge 81ff505b (PR #21 "Fix
// geometry and rendering parity gaps", v2.0.0.95), translated
// verbatim apart from Swift idioms. `TextureAnimParams`,
// `LegacyMaterialBridge` and `ExtendedMeshFlags` from the same file
// are NOT ported here — PR #21 touched only the flexi path, and
// those three ride their own cycles.
//
// PR #21 rule carried here: after bending a flexible prim's
// vertices, the face normals are RECOMPUTED from the deformed
// triangles (area-weighted, normalized; a vertex whose accumulated
// normal is degenerate falls back to its original normalized
// normal) instead of returning the input normals unchanged. Before
// the fix a bent flag kept its flat lighting; now the lighting
// follows the bend. The shared recompute lives in
// `GeometryNormals.recomputedNormals`, so the prim-volume builder
// and the flexi deformer use the identical rule.
//
// iOS parameters: pure geometry, no UI, no Metal. The bend spine
// is the prim's local +Z (`z in [-0.5, +0.5]`, anchored at the
// -0.5 base, free at the +0.5 tip), exactly as on Android.

import Foundation

/// Decoded `PARAMS_FLEXIBLE` (`0x10`) extra-param block (16 bytes)
/// for flexible prims (skirts, hair ribbons, curtains, flags).
struct FlexibleParams: Equatable, Sendable {
    static let minSoftness = 0
    static let maxSoftness = 3
    static let minGravity: Float = -10.0
    static let maxGravity: Float = 10.0
    static let minDrag: Float = 0.0
    static let maxDrag: Float = 10.0
    static let minWind: Float = 0.0
    static let maxWind: Float = 10.0
    static let minTension: Float = 0.0
    static let maxTension: Float = 10.0
    static let minForce: Float = -1.0
    static let maxForce: Float = 1.0

    static let `default` = FlexibleParams()

    var softness: Int = 2
    var gravity: Float = 0.3
    var drag: Float = 2.0
    var wind: Float = 0
    var tension: Float = 1.0
    var force: CameraVec3 = .zero

    /// Returns a copy with all fields clamped to Second Life simulator bounds.
    func clamped() -> FlexibleParams {
        func clampFloat(_ value: Float, min lo: Float, max hi: Float, fallback: Float) -> Float {
            guard value.isFinite else { return fallback }
            return min(max(value, lo), hi)
        }
        return FlexibleParams(
            softness: min(max(softness, Self.minSoftness), Self.maxSoftness),
            gravity: clampFloat(gravity, min: Self.minGravity, max: Self.maxGravity, fallback: 0.3),
            drag: clampFloat(drag, min: Self.minDrag, max: Self.maxDrag, fallback: 2.0),
            wind: clampFloat(wind, min: Self.minWind, max: Self.maxWind, fallback: 0.0),
            tension: clampFloat(tension, min: Self.minTension, max: Self.maxTension, fallback: 1.0),
            force: CameraVec3(
                x: clampFloat(force.x, min: Self.minForce, max: Self.maxForce, fallback: 0.0),
                y: clampFloat(force.y, min: Self.minForce, max: Self.maxForce, fallback: 0.0),
                z: clampFloat(force.z, min: Self.minForce, max: Self.maxForce, fallback: 0.0)
            )
        )
    }

    /// Encode the 16-byte little-endian `PARAMS_FLEXIBLE` (`0x10`) payload
    /// (symmetric inverse of `parse(bytes:)`), clamping fields to valid SL bounds first.
    func encode() -> [UInt8] {
        let c = clamped()
        let tensionQ = Int((c.tension * 10.0).rounded()) & 0x7F
        let dragQ = Int((c.drag * 10.0).rounded()) & 0x7F
        let gravityQ = min(max(Int(((c.gravity + 10.0) * 10.0).rounded()), 0), 200)
        let windQ = min(max(Int((c.wind * 10.0).rounded()), 0), 100)

        var out = [UInt8](repeating: 0, count: 16)
        out[0] = UInt8(((c.softness & 0x02) << 6) | tensionQ)
        out[1] = UInt8(((c.softness & 0x01) << 7) | dragQ)
        out[2] = UInt8(gravityQ)
        out[3] = UInt8(windQ)

        func writeF32(_ value: Float, at offset: Int) {
            let bits = value.bitPattern
            out[offset] = UInt8(bits & 0xFF)
            out[offset + 1] = UInt8((bits >> 8) & 0xFF)
            out[offset + 2] = UInt8((bits >> 16) & 0xFF)
            out[offset + 3] = UInt8((bits >> 24) & 0xFF)
        }
        writeF32(c.force.x, at: 4)
        writeF32(c.force.y, at: 8)
        writeF32(c.force.z, at: 12)
        return out
    }

    /// Wire layout (`LLTextureAnim` family — the flexible block is
    /// 16 bytes, little-endian): softness/tension/drag/gravity/wind
    /// packed in the first 4 bytes, then three f32 force components.
    static func parse(bytes: [UInt8]) -> FlexibleParams? {
        guard bytes.count >= 16 else { return nil }
        let b0 = Int(bytes[0])
        let b1 = Int(bytes[1])
        let b2 = Int(bytes[2])
        let b3 = Int(bytes[3])
        let softness = ((b0 & 0x80) >> 6) | ((b1 & 0x80) >> 7)
        let tension = Float(b0 & 0x7F) / 10
        let drag = Float(b1 & 0x7F) / 10
        let gravity = Float(b2) / 10 - 10
        let wind = Float(b3) / 10
        func f32(at offset: Int) -> Float {
            var bits: UInt32 = 0
            for i in 0 ..< 4 {
                bits |= UInt32(bytes[offset + i]) << (8 * i)
            }
            let v = Float(bitPattern: bits)
            return v.isFinite ? v : 0
        }
        return FlexibleParams(
            softness: softness, gravity: gravity, drag: drag,
            wind: wind, tension: tension,
            force: CameraVec3(x: f32(at: 4), y: f32(at: 8), z: f32(at: 12))
        )
    }

    /// Procedurally bend a prim's vertices along its local +Z spine
    /// (`z in [-0.5, +0.5]`, anchored at `-0.5` base, free at `+0.5`
    /// tip) using wind oscillation, gravity, and constant force
    /// scaled by `softness` and `tension`. Normals are recomputed
    /// from the deformed triangles (PR #21) — see the file header.
    func deformFace(
        _ face: MeshFace,
        timeSeconds: Float,
        windDir: CameraVec3 = CameraVec3(x: 0.6, y: 0.3, z: 0)
    ) -> MeshFace {
        let n = face.vertexCount
        guard n > 0 else { return face }
        var outPos = face.positions
        let flexScale = Float(min(max(softness, 0), 3) + 1) * 0.08 / max(tension, 0.25)
        let swayFreq = (1.6 + min(max(wind, 0), 5) * 0.7) / (1 + min(max(drag, 0), 10) * 0.15)
        let gust = sin(timeSeconds * swayFreq) * 0.65
            + sin(timeSeconds * swayFreq * 2.13 + 1.1) * 0.35

        let bendX = (windDir.x * wind * gust + force.x) * flexScale
        let bendY = (windDir.y * wind * gust + force.y) * flexScale
        let bendZ = (-gravity * 0.45 + force.z) * flexScale

        for v in 0 ..< n {
            let i = v * 3
            let z = outPos[i + 2]
            // Normalize local Z from base (-0.5) to tip (+0.5);
            // quadratic bend leaves anchor fixed.
            let t = min(max(z + 0.5, 0), 1)
            let bend = t * t
            outPos[i] += bendX * bend
            outPos[i + 1] += bendY * bend
            outPos[i + 2] += bendZ * bend * 0.5
        }
        let outNormals = GeometryNormals.recomputedNormals(
            positions: outPos, indices: face.indices,
            fallbackNormals: face.normals
        )
        return MeshFace(
            faceIndex: face.faceIndex,
            positions: outPos,
            normals: outNormals,
            uvs: face.uvs,
            indices: face.indices,
            skinWeights: face.skinWeights,
            skinJoints: face.skinJoints
        )
    }
}
