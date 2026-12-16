// Linkpoint for iOS — procedural prim geometry (mirror cycle 178).
//
// The Swift mirror of Android trunk `core/scene/PrimVolume.kt` at
// merge 81ff505b (PR #21 "Fix geometry and rendering parity gaps",
// Aurora Viewer comparison, v2.0.0.95), translated verbatim apart
// from Swift idioms (`[Float]` for `FloatArray`, tuples for
// `Triple`, `Set` + `sorted()` for `sortedSetOf`). `MeshFace` is
// reused from `MeshAssetDiagnostics.swift` — it is the same trunk
// type, not redefined here.
//
// PR #21 rules carried in this port (the mirror target):
//   * `pathCurve` 0x30 is an ALTERNATING circle2 path: even path
//     steps are offset +0.5 in Z, odd steps -0.5, so the ring weaves
//     across the prim axis (sphere-like shapes). 0x20 stays a plain
//     circle; anything else is a line.
//   * Circular paths apply `radiusOffset` (the ring radius tapers
//     from `r0 * (1 + offset)` at the start to `r0 * (1 - offset)`
//     at the end, one-sided by sign), `skew` (a Z shift of
//     `(t - 0.5) * skew` along the path) and `shearX`/`shearY`
//     (shear of the ring centre by the radius).
//   * `closedRing` is strict: a circular path only closes when the
//     path is full AND radius offset, skew, tapers and twist span
//     are all ~zero AND (for circle2) `pathScaleX >= 0.99`.
//   * Open path ends are capped INCLUDING cut half-circle (sphere)
//     profiles — previously those were left open. A cut sphere now
//     gets end caps on faces 0 and m+1.
//   * Normals come from `GeometryNormals.recomputedNormals`, the
//     same area-weighted triangle rule PR #21 added to the flexi
//     deformer, so prim and flexi normals agree.
//
// NOT ported: nothing — the whole builder is here. The circular-path
// hole-size mapping remains an approximation (torus proportion), as
// on Android. Profile cuts on a half-circle profile still do not
// get their own end faces (per the Android KDoc).
//
// iOS parameters: this is pure geometry — no UI, no Metal, no
// shaders. It feeds the mesh supply the Metal world view will
// consume when it lands (O116.5); the GLES shaders PR #21 touched
// are Android/OpenGL-specific and are NOT copied — Metal uses
// `GeometryNormals.transformNormal` instead.

import Foundation

/// Shape parameters of a prim, already scaled to their natural
/// units — the Swift mirror of trunk `PrimParams` (`Objects.kt`).
struct PrimParams: Equatable {
    /// 0x10 line, 0x20 circle, 0x30 alternating circle2, other
    /// values are treated as a line.
    var pathCurve: Int = 0x10
    /// Low nibble: 0 circle, 1 square, 2 isosceles triangle,
    /// 3 equilateral, 4 right triangle, 5 half circle. High nibble:
    /// hole shape.
    var profileCurve: Int = 1
    var pathBegin: Float = 0
    var pathEnd: Float = 1
    var pathScaleX: Float = 1
    var pathScaleY: Float = 1
    var shearX: Float = 0
    var shearY: Float = 0
    var twist: Float = 0
    var twistBegin: Float = 0
    var radiusOffset: Float = 0
    var taperX: Float = 0
    var taperY: Float = 0
    var revolutions: Float = 1
    var skew: Float = 0
    var profileBegin: Float = 0
    var profileEnd: Float = 1
    var profileHollow: Float = 0
}

/// A built prim mesh: one `MeshFace` per SL face. Unit space —
/// multiply by the object scale to place it.
final class PrimMesh: Equatable {
    let faces: [MeshFace]
    let skin: MeshSkin?

    init(faces: [MeshFace], skin: MeshSkin? = nil) {
        self.faces = faces
        self.skin = skin
    }

    static func == (lhs: PrimMesh, rhs: PrimMesh) -> Bool {
        lhs === rhs || (lhs.faces == rhs.faces && lhs.skin == rhs.skin)
    }

    /// Axis-aligned bounds as (minX, minY, minZ, maxX, maxY, maxZ),
    /// or nil when empty.
    func bounds() -> [Float]? {
        var any = false
        var b: [Float] = [
            Float.greatestFiniteMagnitude, Float.greatestFiniteMagnitude,
            Float.greatestFiniteMagnitude,
            -Float.greatestFiniteMagnitude, -Float.greatestFiniteMagnitude,
            -Float.greatestFiniteMagnitude,
        ]
        for f in faces {
            for i in 0 ..< f.vertexCount {
                any = true
                for a in 0 ..< 3 {
                    let v = f.positions[i * 3 + a]
                    if v < b[a] { b[a] = v }
                    if v > b[a + 3] { b[a + 3] = v }
                }
            }
        }
        return any ? b : nil
    }

    /// One `MeshFace` per triangle, each with a fresh sequential
    /// faceIndex and indices (0, 1, 2). The mesh/sculpt supply needs
    /// this: one `LlMesh` submesh face — and `Sculpt.build`'s single
    /// grid face even more so — spans the whole shape, so a per-face
    /// mean normal is meaningless there; the triangle is the unit
    /// whose normal points up or not (water-prims-format.md §4).
    /// The sequential indices are triangle ids, NOT the source SL
    /// face numbers — `WaterPrimRender` treats them as the surface
    /// units, and nothing downstream reads them as SL faces (face-0
    /// colour comes from the `TextureEntry`, hiding is by localId).
    /// Skin joints/weights are dropped: a water plan is computed on
    /// the bind pose, and rigged water is out of scope. Triangles
    /// with an out-of-range index are dropped (the decoders already
    /// filter, this is defence in depth); degenerate (zero-area)
    /// triangles are kept — they contribute no area to a footprint
    /// and their vertices are real mesh vertices.
    func triangulated() -> PrimMesh {
        var estimatedTriangles = 0
        for face in faces {
            let count = face.indices.isEmpty ? face.vertexCount : face.indices.count
            estimatedTriangles += count / 3
        }
        var out: [MeshFace] = []
        out.reserveCapacity(estimatedTriangles)
        var next = 0
        for face in faces {
            let vCount = face.vertexCount
            if face.indices.isEmpty {
                var i = 0
                while i + 2 < vCount {
                    let a = i, b = i + 1, c = i + 2
                    let hasUvs = a * 2 + 1 < face.uvs.count
                        && b * 2 + 1 < face.uvs.count
                        && c * 2 + 1 < face.uvs.count
                    let uvs: [Float] = hasUvs ? [
                        face.uvs[a * 2], face.uvs[a * 2 + 1],
                        face.uvs[b * 2], face.uvs[b * 2 + 1],
                        face.uvs[c * 2], face.uvs[c * 2 + 1],
                    ] : []
                    out.append(MeshFace(
                        faceIndex: next,
                        positions: [
                            face.positions[a * 3], face.positions[a * 3 + 1], face.positions[a * 3 + 2],
                            face.positions[b * 3], face.positions[b * 3 + 1], face.positions[b * 3 + 2],
                            face.positions[c * 3], face.positions[c * 3 + 1], face.positions[c * 3 + 2],
                        ],
                        normals: [
                            face.normals[a * 3], face.normals[a * 3 + 1], face.normals[a * 3 + 2],
                            face.normals[b * 3], face.normals[b * 3 + 1], face.normals[b * 3 + 2],
                            face.normals[c * 3], face.normals[c * 3 + 1], face.normals[c * 3 + 2],
                        ],
                        uvs: uvs,
                        indices: [0, 1, 2]
                    ))
                    next += 1
                    i += 3
                }
            } else {
                let idx = face.indices
                var i = 0
                while i + 2 < idx.count {
                    let a = idx[i], b = idx[i + 1], c = idx[i + 2]
                    if a >= 0 && a < vCount
                        && b >= 0 && b < vCount
                        && c >= 0 && c < vCount {
                        let hasUvs = a * 2 + 1 < face.uvs.count
                            && b * 2 + 1 < face.uvs.count
                            && c * 2 + 1 < face.uvs.count
                        let uvs: [Float] = hasUvs ? [
                            face.uvs[a * 2], face.uvs[a * 2 + 1],
                            face.uvs[b * 2], face.uvs[b * 2 + 1],
                            face.uvs[c * 2], face.uvs[c * 2 + 1],
                        ] : []
                        out.append(MeshFace(
                            faceIndex: next,
                            positions: [
                                face.positions[a * 3], face.positions[a * 3 + 1], face.positions[a * 3 + 2],
                                face.positions[b * 3], face.positions[b * 3 + 1], face.positions[b * 3 + 2],
                                face.positions[c * 3], face.positions[c * 3 + 1], face.positions[c * 3 + 2],
                            ],
                            normals: [
                                face.normals[a * 3], face.normals[a * 3 + 1], face.normals[a * 3 + 2],
                                face.normals[b * 3], face.normals[b * 3 + 1], face.normals[b * 3 + 2],
                                face.normals[c * 3], face.normals[c * 3 + 1], face.normals[c * 3 + 2],
                            ],
                            uvs: uvs,
                            indices: [0, 1, 2]
                        ))
                        next += 1
                    }
                    i += 3
                }
            }
        }
        return PrimMesh(faces: out)
    }
}

/// Builds prim geometry the way Second Life defines it: a 2D
/// profile (circle, square, triangle, half circle) swept along a
/// path (line or circle), with cuts, hollow, twist, taper, top
/// size, shear and revolutions. Faces are numbered 0 top, 1..m
/// outer sides, m+1 bottom, then inner side and profile cuts.
///
/// The circular-path hole-size mapping remains an approximation.
/// Profile cuts on a half-circle (sphere) profile still do not get
/// their own end faces.
enum PrimVolume {
    private struct V2 {
        var x: Float
        var y: Float
    }

    private struct Loop {
        /// Points of the loop.
        var pts: [V2]
        /// Face index of the segment leaving point j (towards j+1,
        /// wrapping for closed loops).
        var face: [Int]
        /// Whether point j blends smoothly between its two segments.
        var smooth: [Bool]
        var closed: Bool
    }

    private struct Step {
        var ox: Float; var oy: Float; var oz: Float
        var xx: Float; var xy: Float; var xz: Float
        var yx: Float; var yy: Float; var yz: Float
        var sx: Float; var sy: Float
        var twist: Float
        var t: Float
    }

    private struct Profile {
        var loops: [Loop]
        var outerFaces: Int
        var hollow: Bool
        var open: Bool
        var halfCircle: Bool
    }

    // ---- profile shapes ----

    private static func polygon(_ kind: Int) -> [V2]? {
        switch kind {
        case 1: return [V2(x: -0.5, y: -0.5), V2(x: 0.5, y: -0.5), V2(x: 0.5, y: 0.5), V2(x: -0.5, y: 0.5)]
        case 2: return [V2(x: -0.5, y: -0.5), V2(x: 0.5, y: -0.5), V2(x: 0, y: 0.5)]
        case 3: return [V2(x: -0.5, y: -0.433), V2(x: 0.5, y: -0.433), V2(x: 0, y: 0.433)]
        case 4: return [V2(x: -0.5, y: -0.5), V2(x: 0.5, y: -0.5), V2(x: -0.5, y: 0.5)]
        default: return nil // 0 circle, 5 half circle
        }
    }

    private static func cum(_ poly: [V2]) -> [Float] {
        var c = [Float](repeating: 0, count: poly.count + 1)
        for i in poly.indices {
            let a = poly[i]
            let b = poly[(i + 1) % poly.count]
            c[i + 1] = c[i] + sqrt((b.x - a.x) * (b.x - a.x) + (b.y - a.y) * (b.y - a.y))
        }
        return c
    }

    private static func pointAt(_ kind: Int, _ s: Float) -> V2 {
        guard let poly = polygon(kind) else {
            if kind == 5 {
                let a = (-0.5 + s) * Float.pi
                return V2(x: 0.5 * cos(a), y: 0.5 * sin(a))
            }
            let a = 2 * Float.pi * s
            return V2(x: 0.5 * cos(a), y: 0.5 * sin(a))
        }
        let c = cum(poly)
        let d = s * c.last!
        var i = 0
        while i < poly.count - 1 && d > c[i + 1] { i += 1 }
        let seg = c[i + 1] - c[i]
        let f = seg > 0 ? min(max((d - c[i]) / seg, 0), 1) : 0
        let a = poly[i]
        let b = poly[(i + 1) % poly.count]
        return V2(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f)
    }

    private static func edgeAt(_ kind: Int, _ s: Float) -> Int {
        guard let poly = polygon(kind) else { return 0 }
        let c = cum(poly)
        let d = s * c.last!
        var i = 0
        while i < poly.count - 1 && d >= c[i + 1] - 1e-6 { i += 1 }
        return i
    }

    private static func corners(_ kind: Int) -> [Float] {
        guard let poly = polygon(kind) else { return [] }
        let c = cum(poly)
        return (0 ..< poly.count).map { c[$0] / c.last! }
    }

    // ---- profile loops ----

    private static func profile(_ p: PrimParams, detail: Int) -> Profile {
        let kind = p.profileCurve & 0x0F
        let holeKind: Int
        switch p.profileCurve & 0xF0 {
        case 0x10: holeKind = 0
        case 0x20: holeKind = 1
        case 0x30: holeKind = 2
        default: holeKind = kind
        }
        let b = min(max(p.profileBegin, 0), 0.99)
        let e = min(max(p.profileEnd, b + 0.01), 1)
        let poly = polygon(kind)
        let m = poly?.count ?? 1
        let full = b <= 1e-4 && e >= 0.9999

        if kind == 5 {
            let n = max(3, Int(ceil(Double(detail) / 2.0 * Double(e - b))) + 1)
            let pts = (0 ..< n).map { pointAt(5, b + (e - b) * Float($0) / Float(n - 1)) }
            return Profile(
                loops: [Loop(pts: pts, face: [Int](repeating: 1, count: n),
                             smooth: (0 ..< n).map { $0 >= 1 && $0 < n - 1 }, closed: false)],
                outerFaces: 1, hollow: false, open: true, halfCircle: true
            )
        }

        let hollowAmt = p.profileHollow > 0.001 ? min(max(p.profileHollow, 0), 0.95) : 0
        // Sample parameters along the perimeter: ends, corners of
        // either shape, and arc samples for circles.
        var ss: Set<Float> = [b, e]
        for c in corners(kind) where c > b + 1e-5 && c < e - 1e-5 { ss.insert(c) }
        if hollowAmt > 0 {
            for c in corners(holeKind) where c > b + 1e-5 && c < e - 1e-5 { ss.insert(c) }
        }
        if kind == 0 || (hollowAmt > 0 && holeKind == 0) {
            let n = max(2, Int(ceil(Double(detail) * Double(e - b))))
            for i in 1 ..< n { ss.insert(b + (e - b) * Float(i) / Float(n)) }
        }
        var sList = ss.sorted()
        if full { sList = Array(sList.dropLast()) } // closed loop: do not repeat the first point

        let outer = sList.map { pointAt(kind, $0) }
        let outerCorners = corners(kind)
        func edgeFace(_ s0: Float, _ s1: Float) -> Int {
            1 + (poly == nil ? 0 : edgeAt(kind, (s0 + s1) / 2))
        }
        let nSeg = full ? sList.count : sList.count - 1
        var outerFace = [Int](repeating: 0, count: sList.count)
        for j in sList.indices {
            outerFace[j] = j < nSeg
                ? edgeFace(sList[j], j + 1 < sList.count ? sList[j + 1] : e)
                : 0
        }
        func smoothOuter(_ j: Int) -> Bool {
            let s = sList[j]
            if !full && (j == 0 || j == sList.count - 1) { return false }
            return poly == nil || !outerCorners.contains { abs($0 - s) < 1e-5 }
        }
        let innerFaceId = m + 2
        let cutA = m + 3
        let cutB = m + 4

        if hollowAmt <= 0 {
            if full {
                return Profile(
                    loops: [Loop(pts: outer, face: outerFace,
                                 smooth: (0 ..< outer.count).map { smoothOuter($0) }, closed: true)],
                    outerFaces: m, hollow: false, open: false, halfCircle: false
                )
            }
            // Pie: centre point plus the arc, closed through the
            // centre; the two straight edges are the cut faces.
            let pts = [V2(x: 0, y: 0)] + outer
            var face = [Int](repeating: 0, count: pts.count)
            face[0] = cutA
            for j in outer.indices {
                face[j + 1] = j < outer.count - 1 ? outerFace[j] : cutB
            }
            let smooth = (0 ..< pts.count).map { $0 != 0 && smoothOuter($0 - 1) }
            return Profile(
                loops: [Loop(pts: pts, face: face, smooth: smooth, closed: true)],
                outerFaces: m, hollow: false, open: true, halfCircle: false
            )
        }

        let holeSc = hollowAmt
        let inner = sList.map { s in pointAt(holeKind, s) }.map { V2(x: $0.x * holeSc, y: $0.y * holeSc) }
        func smoothInner(_ j: Int) -> Bool {
            if !full && (j == 0 || j == sList.count - 1) { return false }
            return holeKind == 0 || !corners(holeKind).contains { abs($0 - sList[j]) < 1e-5 }
        }
        if full {
            let rev = inner.reversed()
            return Profile(
                loops: [
                    Loop(pts: outer, face: outerFace,
                         smooth: (0 ..< outer.count).map { smoothOuter($0) }, closed: true),
                    Loop(pts: Array(rev), face: [Int](repeating: innerFaceId, count: rev.count),
                         smooth: (0 ..< rev.count).map { smoothInner(rev.count - 1 - $0) }, closed: true),
                ],
                outerFaces: m, hollow: true, open: false, halfCircle: false
            )
        }
        // Open and hollow: outer arc forward, a cut edge, inner arc
        // backward, a cut edge back to the start.
        let pts = outer + inner.reversed()
        let k = outer.count
        var face = [Int](repeating: 0, count: pts.count)
        for j in 0 ..< (k - 1) { face[j] = outerFace[j] }
        face[k - 1] = cutB
        for j in k ..< (pts.count - 1) { face[j] = innerFaceId }
        face[pts.count - 1] = cutA
        let smooth = (0 ..< pts.count).map { j in
            j < k ? smoothOuter(j) : smoothInner(pts.count - 1 - j)
        }
        return Profile(
            loops: [Loop(pts: pts, face: face, smooth: smooth, closed: true)],
            outerFaces: m, hollow: true, open: true, halfCircle: false
        )
    }

    // ---- paths ----

    private static func taperScale(_ taper: Float, _ t: Float) -> Float {
        if taper >= 0 {
            return 1 + (1 - taper - 1) * t
        }
        return (1 + taper) + (1 - (1 + taper)) * t
    }

    private static func path(_ p: PrimParams, kind: Int, halfCircle: Bool, detail: Int)
        -> (steps: [Step], closedRing: Bool, isCirclePath: Bool) {
        let b = min(max(p.pathBegin, 0), 0.99)
        let e = min(max(p.pathEnd, b + 0.01), 1)
        let twistSpan = abs(p.twist - p.twistBegin) * Float.pi
        let circle2 = (p.pathCurve & 0xF0) == 0x30
        let circle = (p.pathCurve & 0xF0) == 0x20 || circle2
        if !circle {
            let n = 2 + min(Int(ceil(Double(twistSpan) / (Double.pi / 12))), 48)
            let steps = (0 ..< n).map { k -> Step in
                let t = b + (e - b) * Float(k) / Float(n - 1)
                return Step(
                    // Mirror cycle 551 (Android PR #545): linear
                    // shear is centred on the path midpoint, and
                    // top-size (pathScale) enters through the same
                    // taper curve as taperX/taperY instead of a
                    // plain lerp, so scale and taper compose.
                    ox: p.shearX * (t - 0.5), oy: p.shearY * (t - 0.5), oz: t - 0.5,
                    xx: 1, xy: 0, xz: 0, yx: 0, yy: 1, yz: 0,
                    sx: taperScale(1 - p.pathScaleX, t) * taperScale(p.taperX, t),
                    sy: taperScale(1 - p.pathScaleY, t) * taperScale(p.taperY, t),
                    twist: (p.twistBegin + (p.twist - p.twistBegin) * t) * Float.pi,
                    t: t
                )
            }
            return (steps, false, false)
        }
        let rev = min(max(p.revolutions, 1), 4)
        let n = max(3, Int(ceil(Double(detail) * Double(rev) * Double(e - b))) + 1)
        let tubeX: Float
        let tubeY: Float
        let r0: Float
        if halfCircle {
            tubeX = p.pathScaleX
            tubeY = p.pathScaleY
            r0 = 0
        } else {
            // Torus proportion: default hole size (1.0, 0.25) gives a
            // ring of outer radius 0.5 and tube radius 0.16.
            tubeX = min(max(0.32 * p.pathScaleX, 0.02), 1)
            tubeY = min(max(1.28 * p.pathScaleY, 0.02), 1)
            r0 = 0.5 - tubeX / 2
        }
        let radiusStart = r0 * (p.radiusOffset < 0 ? 1 + p.radiusOffset : 1)
        let radiusEnd = r0 * (p.radiusOffset > 0 ? 1 - p.radiusOffset : 1)
        let steps = (0 ..< n).map { k -> Step in
            let t = b + (e - b) * Float(k) / Float(n - 1)
            let a = 2 * Float.pi * rev * t
            let c = cos(a)
            let s = sin(a)
            let radius = radiusStart + (radiusEnd - radiusStart) * t
            let alternateOffset: Float
            if circle2 && k % 2 == 0 {
                alternateOffset = 0.5
            } else if circle2 {
                alternateOffset = -0.5
            } else {
                alternateOffset = 0
            }
            return Step(
                ox: radius * c + p.shearY * radius * s,
                oy: radius * s,
                oz: (t - 0.5) * p.skew + p.shearX * radius * s + alternateOffset,
                xx: c, xy: s, xz: 0, yx: 0, yy: 0, yz: 1,
                sx: tubeX * taperScale(p.taperX, t),
                sy: tubeY * taperScale(p.taperY, t),
                twist: (p.twistBegin + (p.twist - p.twistBegin) * t) * Float.pi,
                t: t
            )
        }
        let closedRing =
            b <= 1e-4 && e >= 0.9999 && abs(rev - 1) < 1e-3 &&
            abs(p.radiusOffset) < 1e-3 && abs(p.skew) < 1e-3 &&
            abs(p.taperX) < 1e-3 && abs(p.taperY) < 1e-3 &&
            abs(p.twist - p.twistBegin) < 1e-3 && (!circle2 || p.pathScaleX >= 0.99)
        return (steps, closedRing, true)
    }

    // ---- assembly ----

    private final class Builder {
        var pos: [Float] = []
        var uv: [Float] = []
        var idx: [Int] = []

        var vertexCount: Int { pos.count / 3 }

        func add(_ x: Float, _ y: Float, _ z: Float, _ u: Float, _ v: Float) -> Int {
            pos.append(x)
            pos.append(y)
            pos.append(z)
            uv.append(u)
            uv.append(v)
            return vertexCount - 1
        }

        func tri(_ a: Int, _ b: Int, _ c: Int) {
            idx.append(a)
            idx.append(b)
            idx.append(c)
        }

        func build(index: Int) -> MeshFace {
            let p = pos
            let n = GeometryNormals.recomputedNormals(
                positions: p, indices: idx, fallbackNormals: []
            )
            return MeshFace(
                faceIndex: index, positions: p, normals: n,
                uvs: uv, indices: idx
            )
        }
    }

    private static func place(_ s: Step, _ x: Float, _ y: Float) -> (Float, Float, Float) {
        let cx = x * s.sx
        let cy = y * s.sy
        let c = cos(s.twist)
        let sn = sin(s.twist)
        let rx = cx * c - cy * sn
        let ry = cx * sn + cy * c
        return (
            s.ox + s.xx * rx + s.yx * ry,
            s.oy + s.xy * rx + s.yy * ry,
            s.oz + s.xz * rx + s.yz * ry
        )
    }

    static func build(params: PrimParams, detail: Int = 24) -> PrimMesh {
        let prof = profile(params, detail: detail)
        let (steps, closedRing, isCirclePath) = path(
            params, kind: params.profileCurve & 0x0F,
            halfCircle: prof.halfCircle, detail: detail
        )
        let rows = steps.count
        var faces: [Int: Builder] = [:]
        func face(_ i: Int) -> Builder {
            if let b = faces[i] { return b }
            let b = Builder()
            faces[i] = b
            return b
        }

        for loop in prof.loops {
            let n = loop.pts.count
            let segCount = loop.closed ? n : n - 1
            // Group consecutive segments into runs that share
            // vertices (smooth joins) and have one face index.
            var j = 0
            while j < segCount {
                var end = j
                while end + 1 < segCount && loop.smooth[(end + 1) % n]
                    && loop.face[end + 1] == loop.face[j] { end += 1 }
                let fb = face(loop.face[j])
                let cols = end - j + 2
                // Cumulative profile length for u (or v on circular
                // paths so poles/latitude run vertically).
                var lens = [Float](repeating: 0, count: cols)
                for c in 1 ..< cols {
                    let a = loop.pts[(j + c - 1) % n]
                    let b = loop.pts[(j + c) % n]
                    lens[c] = lens[c - 1] + sqrt((b.x - a.x) * (b.x - a.x) + (b.y - a.y) * (b.y - a.y))
                }
                let total = lens.last! > 0 ? lens.last! : 1
                let base = fb.vertexCount
                for c in 0 ..< cols {
                    let pt = loop.pts[(j + c) % n]
                    let profFrac = lens[c] / total
                    for k in 0 ..< rows {
                        let q = place(steps[k], pt.x, pt.y)
                        let u = isCirclePath ? steps[k].t : profFrac
                        let v = isCirclePath ? profFrac : steps[k].t
                        _ = fb.add(q.0, q.1, q.2, u, v)
                    }
                }
                for c in 0 ..< (cols - 1) {
                    for k in 0 ..< (rows - 1) {
                        let a = base + c * rows + k
                        let bq = base + (c + 1) * rows + k
                        let cq = base + (c + 1) * rows + k + 1
                        let d = base + c * rows + k + 1
                        if isCirclePath {
                            fb.tri(a, cq, bq)
                            fb.tri(a, d, cq)
                        } else {
                            fb.tri(a, bq, cq)
                            fb.tri(a, cq, d)
                        }
                    }
                }
                j = end + 1
            }
        }

        // Close open path ends, including cut half-circle profiles.
        if !closedRing {
            let m = prof.outerFaces
            for (faceIdx, k, up) in [(0, rows - 1, true), (m + 1, 0, false)] {
                let outwardUp = isCirclePath ? !up : up
                let fb = face(faceIdx)
                let step = steps[k]
                let ring = prof.loops[0]
                func addPt(_ pt: V2) -> Int {
                    let q = place(step, pt.x, pt.y)
                    return fb.add(q.0, q.1, q.2, pt.x + 0.5, pt.y + 0.5)
                }
                if !prof.hollow {
                    let centre = (prof.open && !prof.halfCircle) ? ring.pts[0] : V2(x: 0, y: 0)
                    let c = addPt(centre)
                    let start = (prof.open && !prof.halfCircle) ? 1 : 0
                    let ids = (start ..< ring.pts.count).map { addPt(ring.pts[$0]) }
                    let last = (ring.closed && !prof.open) ? ids.count : ids.count - 1
                    for i in 0 ..< last {
                        let a = ids[i]
                        let b = ids[(i + 1) % ids.count]
                        if outwardUp { fb.tri(c, a, b) } else { fb.tri(c, b, a) }
                    }
                } else if !prof.open {
                    let o = prof.loops[0].pts.map { addPt($0) }
                    let inn = prof.loops[1].pts.reversed().map { addPt($0) }
                    for i in o.indices {
                        let i2 = (i + 1) % o.count
                        if outwardUp {
                            fb.tri(o[i], o[i2], inn[i2])
                            fb.tri(o[i], inn[i2], inn[i])
                        } else {
                            fb.tri(o[i], inn[i2], o[i2])
                            fb.tri(o[i], inn[i], inn[i2])
                        }
                    }
                } else {
                    let all = ring.pts
                    let half = all.count / 2
                    let o = (0 ..< half).map { addPt(all[$0]) }
                    let inn = stride(from: all.count - 1, through: half, by: -1).map { addPt(all[$0]) }
                    for i in 0 ..< (half - 1) {
                        if outwardUp {
                            fb.tri(o[i], o[i + 1], inn[i + 1])
                            fb.tri(o[i], inn[i + 1], inn[i])
                        } else {
                            fb.tri(o[i], inn[i + 1], o[i + 1])
                            fb.tri(o[i], inn[i], inn[i + 1])
                        }
                    }
                }
            }
        }

        // Close the seam of a full circular smooth face so lighting
        // is continuous there.
        let out = faces.keys.sorted().compactMap { i -> MeshFace? in
            guard let b = faces[i] else { return nil }
            let f = b.build(index: i)
            return f.indices.isEmpty ? nil : f
        }
        return PrimMesh(faces: out)
    }
}
