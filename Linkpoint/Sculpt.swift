// Linkpoint for iOS — sculpt-map geometry (mirror cycle 551).
//
// The Swift mirror of Android PR #545 (merge dbd057fc, head
// f28d38c6 "Fix sculpt seam wrapping, invert winding, and linear
// prim taper/shear"), Sculpt.kt half. iOS had no sculpt builder at
// all before this cycle; the PrimVolume.swift linear-path half of
// the same PR lands alongside.
//
// Rules carried in this port:
//   * Each texel's R, G, B is a point's X, Y, Z in -0.5...0.5;
//     rows run from the bottom of the image upward, columns run
//     around the shape. Types: 1 sphere, 2 torus, 3 plane,
//     4 cylinder. 0x40 inverts, 0x80 mirrors across X.
//   * Mirror/invert flip the TRIANGLE WINDING (reverse =
//     mirror XOR invert); they do NOT reverse the sampled column
//     order. The pre-#545 code reversed sampling, which tore the
//     seam and flipped UVs.
//   * Wrapping types (all but plane in X, torus also in Y) get a
//     duplicated seam column/row copying the first column/row's
//     positions when the sampled edges do not already coincide
//     (within 0.02), so the wrap quad spans the real gap with
//     continuous UVs instead of stretching across the shape.
//     When the edges do coincide, no duplicate is added.
//   * Seam and sphere-pole normals are averaged across the
//     coincident vertices so lighting does not crack at the seam.
//
// Defects not copied: Android indexes image.data without checking
// width/height/components or data length, so a truncated decode
// crashes. Here an invalid image yields an empty face. Degenerate
// normals fall back to +Z via GeometryNormals instead of zero.
//
// iOS parameters: pure geometry, no UI/Metal. The decoded-pixel
// input is a plain struct so the J2K/texture supply can feed it
// without this file depending on a decoder; wiring that supply
// into SessionBridge is the recorded catch-up.

import Foundation

/// Decoded sculpt-map pixels, top row first (as J2K delivers).
struct SculptImage: Equatable {
    var width: Int
    var height: Int
    /// Components per texel (3 = RGB, 4 = RGBA; fewer repeats the
    /// last component, matching Android).
    var components: Int
    var data: [UInt8]
}

enum Sculpt {
    private static let grid = 32
    private static let seamEpsilon: Float = 0.02

    static func build(image: SculptImage, sculptType: Int) -> MeshFace {
        let empty = MeshFace(faceIndex: 0, positions: [], normals: [], uvs: [], indices: [])
        let w = image.width
        let h = image.height
        let ch = image.components
        guard w > 0, h > 0, ch > 0, image.data.count >= w * h * ch else {
            return empty
        }
        let baseType = sculptType & 7
        let mirror = sculptType & 0x80 != 0
        let invert = sculptType & 0x40 != 0
        let reverse = mirror != invert
        let columns = max(2, min(grid, w))
        let rows = max(2, min(grid, h))
        var sampled = [Float](repeating: 0, count: columns * rows * 3)
        for y in 0 ..< rows {
            let imageRow = h - 1 - Int((Float(y) * Float(h - 1) / Float(rows - 1)).rounded())
            for x in 0 ..< columns {
                let col = Int((Float(x) * Float(w - 1) / Float(columns - 1)).rounded())
                let p = (imageRow * w + col) * ch
                func s(_ k: Int) -> Float {
                    Float(image.data[p + min(k, ch - 1)]) / 255 - 0.5
                }
                let v = y * columns + x
                sampled[v * 3] = (mirror ? -1 : 1) * s(0)
                sampled[v * 3 + 1] = s(1)
                sampled[v * 3 + 2] = s(2)
            }
        }
        let wrapsX = baseType != 3
        let wrapsY = baseType == 2
        let seamX = wrapsX && sameColumn(sampled, columns: columns, rows: rows)
        let seamY = wrapsY && sameRow(sampled, columns: columns, rows: rows)
        let outCols = wrapsX && !seamX ? columns + 1 : columns
        let outRows = wrapsY && !seamY ? rows + 1 : rows
        var pos = [Float](repeating: 0, count: outCols * outRows * 3)
        var uv = [Float](repeating: 0, count: outCols * outRows * 2)
        for y in 0 ..< outRows {
            let srcY = y == rows ? 0 : y
            for x in 0 ..< outCols {
                let srcX = x == columns ? 0 : x
                let src = (srcY * columns + srcX) * 3
                let dst = y * outCols + x
                pos[dst * 3] = sampled[src]
                pos[dst * 3 + 1] = sampled[src + 1]
                pos[dst * 3 + 2] = sampled[src + 2]
                uv[dst * 2] = Float(x) / Float(outCols - 1)
                uv[dst * 2 + 1] = Float(y) / Float(outRows - 1)
            }
        }
        var index: [Int] = []
        index.reserveCapacity((outCols - 1) * (outRows - 1) * 6)
        for y in 0 ..< (outRows - 1) {
            for x in 0 ..< (outCols - 1) {
                let a = y * outCols + x
                let b = a + 1
                let c = (y + 1) * outCols + x
                let d = c + 1
                if reverse {
                    index += [a, c, b, b, c, d]
                } else {
                    index += [a, b, c, b, d, c]
                }
            }
        }
        var fallback = [Float](repeating: 0, count: pos.count)
        for v in 0 ..< (pos.count / 3) {
            fallback[v * 3 + 2] = 1
        }
        var normals = GeometryNormals.recomputedNormals(
            positions: pos, indices: index, fallbackNormals: fallback
        )
        func average(_ list: [Int]) {
            var sum: [Float] = [0, 0, 0]
            for v in list {
                for k in 0 ..< 3 {
                    sum[k] += normals[v * 3 + k]
                }
            }
            let len = sqrt(sum[0] * sum[0] + sum[1] * sum[1] + sum[2] * sum[2])
            guard len >= 1e-9 else { return }
            for v in list {
                for k in 0 ..< 3 {
                    normals[v * 3 + k] = sum[k] / len
                }
            }
        }
        if wrapsX {
            for y in 0 ..< outRows {
                let left = y * outCols
                let right = left + outCols - 1
                if sameVertex(pos, left, right) {
                    average([left, right])
                }
            }
        }
        if wrapsY {
            let lastRow = (outRows - 1) * outCols
            for x in 0 ..< outCols where sameVertex(pos, x, lastRow + x) {
                average([x, lastRow + x])
            }
        }
        if baseType == 1 {
            for row in [0, outRows - 1] {
                let first = row * outCols
                var spread: Float = 0
                for k in 0 ..< 3 {
                    var lo = Float.greatestFiniteMagnitude
                    var hi = -Float.greatestFiniteMagnitude
                    for x in 0 ..< outCols {
                        let v = pos[(first + x) * 3 + k]
                        lo = min(lo, v)
                        hi = max(hi, v)
                    }
                    spread = max(spread, hi - lo)
                }
                if spread < seamEpsilon {
                    average(Array(first ..< (first + outCols)))
                }
            }
        }
        return MeshFace(faceIndex: 0, positions: pos, normals: normals, uvs: uv, indices: index)
    }

    private static func sameVertex(_ pos: [Float], _ a: Int, _ b: Int) -> Bool {
        let dx = pos[a * 3] - pos[b * 3]
        let dy = pos[a * 3 + 1] - pos[b * 3 + 1]
        let dz = pos[a * 3 + 2] - pos[b * 3 + 2]
        return sqrt(dx * dx + dy * dy + dz * dz) <= seamEpsilon
    }

    private static func sameColumn(_ pos: [Float], columns: Int, rows: Int) -> Bool {
        for y in 0 ..< rows where !sameVertex(pos, y * columns, y * columns + columns - 1) {
            return false
        }
        return true
    }

    private static func sameRow(_ pos: [Float], columns: Int, rows: Int) -> Bool {
        let lastRow = (rows - 1) * columns
        for x in 0 ..< columns where !sameVertex(pos, x, lastRow + x) {
            return false
        }
        return true
    }
}

/// Session 1870 (Android 38736071): sculpt-map sentinel
/// refusal, the SculptFetcher seam. Built-in
/// invisible/default-avatar textures (default-avatar
/// added session 1904, Android fcd9f46c) and Bakes on
/// Mesh sentinels can never be a sculpt map: fetching
/// one would decode an alpha/bake/placeholder texture
/// into garbage geometry and tombstone the failure.
/// The blank texture stays fetchable because
/// it is a real texture asset; the null UUID is refused
/// by the cache layer beneath (Android
/// CapabilityAssetCache), folded into may* here so a
/// future iOS SculptFetcher conformer refuses at its
/// own boundary. iOS has no SculptFetcher type yet --
/// WaterPrimMeshSupply is the live supply seam and
/// consumes this policy.
enum SculptSentinelPolicy {
    static func isSentinelSculptId(_ id: UUID) -> Bool {
        AvatarTextureSlots.isInvisibleTexture(id)
            || id == AvatarTextureSlots.imgDefaultAvatar
            || AvatarTextureSlots.isBomSentinel(id)
    }

    static func mayRequest(_ id: UUID) -> Bool {
        id != AvatarTextureSlots.nullId && !isSentinelSculptId(id)
    }

    static func mayServePeek(_ id: UUID) -> Bool { mayRequest(id) }

    static func mayServeFailure(_ id: UUID) -> Bool { mayRequest(id) }

    /// Session 1900 (Android 94f1341e loadedSculpts):
    /// the bulk snapshot seam fails closed the same
    /// way - a legacy poisoned sentinel entry never
    /// reaches snapshot consumers. Blank stays served
    /// (real texture asset); null/invisible/default-
    /// avatar/BoM do not.
    static func mayServeInSnapshot(_ id: UUID) -> Bool {
        mayRequest(id)
    }

    /// Filter a completed-entries snapshot to the ids
    /// the per-id peek/request/failure paths would
    /// serve. Generic over the decoded image type so
    /// the future iOS SculptFetcher cache can hand its
    /// completed entries straight through.
    static func loadedSculpts<Value>(
        from completed: [UUID: Value]
    ) -> [UUID: Value] {
        completed.filter { mayServeInSnapshot($0.key) }
    }
}
