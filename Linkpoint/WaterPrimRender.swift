// Killer Frost water prims — render decision (mirror cycle 85;
// Android 0fb524a8, WaterPrimRender.kt,
// blob 25b95048834809fa9a4f62c6737adf11ead38f1a, +254 lines;
// test goldens: WaterPrimRenderTest.kt,
// blob 95ff7ed248f7035b6221f45d1e912315211d6964, +189 lines,
// 13/13 on Android) + draw half (mirror cycle 87; Android
// 7e523fd1, WaterPrimRender.kt,
// blob d1707145450f1a3ef612094c7f8d4a8ff076b11a, +42/−5;
// test goldens: WaterPrimRenderTest.kt,
// blob 96518a16cf9718d60605822b4cc63e3c7ad70dab, +53 lines,
// 4 new tests).
//
// The pure render decision for a marked prim, computed from the
// prim's transform + params, its parsed `WaterPrimSettings`, and the
// region/parcel EEP water the settings fall back to. The app
// renderer (`WaterPrimRenderer.swift`) consumes
// `WaterPrimPlan.water`: it hides the marked prim's own faces,
// draws water on the surface faces at `waterLevel`, and — for an
// untortured yaw-only box (`isFiniteBox`) — draws the finite water
// box with visible side walls down to the prim's bottom. The prim
// itself stays in the scene graph for picking (touch/edit/
// right-click still hit it); only its faces are hidden.
//
// Draw-half note (cycle 87): the trunk's draw half does NOT draw
// the finite-box side walls — its commit message says so
// explicitly ("Not done here, by design: finite-box side walls
// (water.mat flattens z)"). The side walls are the cycle-88
// piece (Android b8e4fb27): `wallGeometry` below builds them from
// the mesh's LOCAL bounds (not the world AABB, which is wider
// than a yaw-rotated box), bottom to the plan's water level, with
// outward normals and 0..1 UVs; `WaterPrimResolvedParams`
// gains `wallAlpha` (face-0 alpha); the renderer draws one
// `prim_blend` entity per finite-box prim (`WaterPrimRenderer`
// wall seam), tinted with the face-0 colour/alpha and fogged by
// the prim's own water. The design doc (§4) describes the finite
// box with visible side walls — the trunk deferred the draw to
// b8e4fb27, not the rule.
//
// The displacer cuts are the cycle-89 piece (Android
// dedb0723): `displacerCut` below resolves a displacer prim to
// a world-space footprint + Z range, `cutsForLevel` picks the
// cuts straddling one water level (largest first, capped at
// `maxDisplacers`), and the renderers take REGION/BOTH cuts
// for the region water and PRIMS/BOTH cuts for prim water. The
// displacer prim's own faces stay drawn and it stays pickable;
// sculpt/mesh displacers resolve through the same supply as
// sculpt/mesh water (cycle 104) — their cut is bounds-based,
// so the triangulated mesh works for them too.
//
// The mesh handed in is the prim's local-frame geometry
// (`PrimVolume.build` for parametric prims on the trunk, the
// triangulated LlMesh/Sculpt supply for mesh/sculpt prims —
// cycle 104, Android 3b0b7c70: `WaterPrimMesh.triangulated()`
// below, one face per triangle, so the per-face surface test
// works per triangle; one LlMesh submesh face, and a sculpt
// map's single grid face even more so, spans the whole shape).
// The surface/level math here is shape-agnostic once the mesh
// arrives. Only the finite-box rule stays parametric (a
// mesh/sculpt prim's default params would false-positive as an
// untortured box, and its shape is the asset, not the
// parametric volume).
//
// "Scaled normal" (spec §4) is the face normal transformed by the
// inverse-transpose of the prim's (diagonal) scale — the geometrically
// correct normal transform for non-uniform scale — then normalised; a
// face is a surface face when that z exceeds 0.5
// (`WaterPrim.isSurfaceFace`). For uniform scale this reduces to the
// raw local normal. The water level is the top (max world Z) of the
// surface faces' vertices.
//
// "Camera inside" (spec §4, best-effort) is [isEyeInsideVolume]:
// the eye is in the prim's water when it is inside the closed mesh
// (ray parity) and below the water level. The app renderer swaps
// that prim's surface to the underwater variant (underwater.mat
// with the prim's own fog) while the eye is inside, unless the
// description sets `U0` (cycle 92, Android 84017d51).
//
// Unverified until a device/CI run proves it: no Filament entity
// exists for a water prim yet, so nothing on screen changes from
// this file alone.
//
// iOS notes:
// - `CameraVec3` / `CameraQuat` (CameraPresets.swift) are reused as
//   the `Vec3` / `Quat` mirrors — the trunk's `Quat.rotate` formula
//   is the one `CameraQuat.rotate` ports verbatim.
// - `WaterPrimObjectInput` carries the plan inputs as Swift values so
//   `planFor` stays decoupled from the base `SimObject` export
//   spellings (TODO(first-Xcode-build): pin `text`, `params`,
//   `textures`, `sculpt`, `hasFlexible` on the exported base object).
// - `WaterPrimEepWater.defaultWater` pins the TRUNK's
//   `Env.DEFAULT_WATER` at 0fb524a8 (normal scale 1.75, normal map
//   822ded49-…; see BF-85-1: the base-seed copy is stale — scale 2.0
//   and no normal map — so the shell pins the trunk values, not
//   base-seed's).
// - `WaterPrimMesh.unitBox()` / `.unitCylinder()` supply the
//   parametric box/cylinder meshes in `PrimVolume.build` face order
//   (0 top, 1...m sides, m+1 bottom) until the `PrimVolume` port
//   lands; they are NOT a general mesh supply. Cycle 87 adds the
//   per-face `indices` (fan triangulation for the caps, quad
//   triangulation for the sides) so `surfaceFootprint` can emit the
//   de-indexed triangle soup the renderer draws; an empty index
//   list falls back to vertex order, exactly as the trunk does.

import Foundation

/// The trunk's `PrimParams` (base `Objects.kt:6`) — the prim's
/// profile/path torture parameters, with the trunk defaults.
struct WaterPrimParams: Equatable {
    /// 0x10 line, 0x20 circle, 0x30 circle2 (sphere-like).
    var pathCurve: Int = 0x10
    /// Low nibble: 0 circle, 1 square, 2 isosceles triangle,
    /// 3 equilateral, 4 right triangle, 5 half circle.
    /// High nibble: hole shape.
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

/// Geometry for one face of a prim, in the prim's unit space
/// (multiply by the object scale to place it) — the trunk's
/// `MeshFace`, minus the rigging fields (water prims are never
/// rigged) and the UV arrays (the decision needs positions and
/// normals only). `indices` triangulates the face (fan for the
/// caps, quads for the sides); empty means vertex order, exactly
/// as the trunk's `surfaceFootprint` falls back.
struct WaterPrimMeshFace: Equatable {
    var faceIndex: Int
    /// Flat xyz triples, one per vertex.
    var positions: [Float]
    /// Flat xyz triples, one per vertex (unit length).
    var normals: [Float]
    /// Triangle indices into the vertex list, or [] for vertex order.
    var indices: [Int] = []

    var vertexCount: Int { positions.count / 3 }
}

/// A prim's local-frame mesh — the trunk's `PrimMesh`.
struct WaterPrimMesh: Equatable {
    var faces: [WaterPrimMeshFace]

    /// Axis-aligned bounds as (minX, minY, minZ, maxX, maxY, maxZ),
    /// or nil when empty.
    func bounds() -> [Float]? {
        var any = false
        var b: [Float] = [.greatestFiniteMagnitude, .greatestFiniteMagnitude, .greatestFiniteMagnitude,
                          -.greatestFiniteMagnitude, -.greatestFiniteMagnitude, -.greatestFiniteMagnitude]
        for face in faces {
            for i in 0..<face.vertexCount {
                any = true
                for a in 0..<3 {
                    let v = face.positions[i * 3 + a]
                    if v < b[a] { b[a] = v }
                    if v > b[a + 3] { b[a + 3] = v }
                }
            }
        }
        return any ? b : nil
    }

    /// One face per triangle, each with a fresh sequential
    /// faceIndex and indices (0, 1, 2) — the trunk's
    /// `PrimMesh.triangulated()` (cycle 104, Android 3b0b7c70).
    /// The mesh/sculpt supply needs this: one LlMesh submesh
    /// face — and `Sculpt.build`'s single grid face even more
    /// so — spans the whole shape, so a per-face mean normal is
    /// meaningless there; the triangle is the unit whose normal
    /// points up or not (water-prims-format.md §4).
    /// The sequential ids are triangle ids, NOT the source SL face numbers.
    /// `WaterPrimRender` treats them as the surface units, and
    /// nothing downstream reads them as SL faces (face-0 colour
    /// comes from the texture entry, hiding is by localId).
    /// Skin joints/weights are dropped: a water
    /// plan is computed on the bind pose, and rigged water is out
    /// of scope. The iOS face carries no uvs (the decision needs
    /// positions and normals only), so only positions + normals
    /// are copied here. Triangles with an out-of-range index are
    /// dropped (the decoders already filter, this is defence in
    /// depth); degenerate (zero-area) triangles are kept — they
    /// contribute no area to a footprint and their vertices are
    /// real mesh vertices. An empty index list falls back to
    /// vertex order, exactly as the trunk does.
    func triangulated() -> WaterPrimMesh {
        var estimatedTriangles = 0
        for face in faces {
            let count = face.indices.isEmpty ? face.vertexCount : face.indices.count
            estimatedTriangles += count / 3
        }
        var out: [WaterPrimMeshFace] = []
        out.reserveCapacity(estimatedTriangles)
        var next = 0
        for face in faces {
            let vCount = face.vertexCount
            if face.indices.isEmpty {
                var i = 0
                while i + 2 < vCount {
                    let a = i
                    let b = i + 1
                    let c = i + 2
                    out.append(WaterPrimMeshFace(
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
                        indices: [0, 1, 2]))
                    next += 1
                    i += 3
                }
            } else {
                let idx = face.indices
                var i = 0
                while i + 2 < idx.count {
                    let a = idx[i]
                    let b = idx[i + 1]
                    let c = idx[i + 2]
                    if a >= 0 && a < vCount
                        && b >= 0 && b < vCount
                        && c >= 0 && c < vCount {
                        out.append(WaterPrimMeshFace(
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
                            indices: [0, 1, 2]))
                        next += 1
                    }
                    i += 3
                }
            }
        }
        return WaterPrimMesh(faces: out)
    }

    /// The unit box `PrimVolume.build` emits for default params:
    /// face 0 top cap (centre + 4 corners, +Z normals), faces 1–4
    /// the sides (y−, x+, y+, x−), face 5 bottom cap. Local space
    /// is ±0.5 on every axis.
    static func unitBox() -> WaterPrimMesh {
        let top: [Float] = [0, 0, 0.5, -0.5, -0.5, 0.5, 0.5, -0.5, 0.5, 0.5, 0.5, 0.5, -0.5, 0.5, 0.5]
        let topN: [Float] = [0, 0, 1, 0, 0, 1, 0, 0, 1, 0, 0, 1, 0, 0, 1]
        let bottom: [Float] = [0, 0, -0.5, -0.5, -0.5, -0.5, -0.5, 0.5, -0.5, 0.5, 0.5, -0.5, 0.5, -0.5, -0.5]
        let bottomN: [Float] = [0, 0, -1, 0, 0, -1, 0, 0, -1, 0, 0, -1, 0, 0, -1]
        func side(_ quad: [Float], _ n: [Float]) -> ([Float], [Float]) {
            (quad, [n[0], n[1], n[2], n[0], n[1], n[2], n[0], n[1], n[2], n[0], n[1], n[2]])
        }
        // Sides in PrimVolume edge order: y− (edge 0), x+ (edge 1),
        // y+ (edge 2), x− (edge 3); each quad is the two profile
        // points swept z −0.5 → +0.5.
        let (s1p, s1n) = side([-0.5, -0.5, -0.5, 0.5, -0.5, -0.5, 0.5, -0.5, 0.5, -0.5, -0.5, 0.5], [0, -1, 0])
        let (s2p, s2n) = side([0.5, -0.5, -0.5, 0.5, 0.5, -0.5, 0.5, 0.5, 0.5, 0.5, -0.5, 0.5], [1, 0, 0])
        let (s3p, s3n) = side([0.5, 0.5, -0.5, -0.5, 0.5, -0.5, -0.5, 0.5, 0.5, 0.5, 0.5, 0.5], [0, 1, 0])
        let (s4p, s4n) = side([-0.5, 0.5, -0.5, -0.5, -0.5, -0.5, -0.5, -0.5, 0.5, -0.5, 0.5, 0.5], [-1, 0, 0])
        return WaterPrimMesh(faces: [
            WaterPrimMeshFace(faceIndex: 0, positions: top, normals: topN,
                              indices: [0, 1, 2, 0, 2, 3, 0, 3, 4]),
            WaterPrimMeshFace(faceIndex: 1, positions: s1p, normals: s1n,
                              indices: [0, 1, 2, 0, 2, 3]),
            WaterPrimMeshFace(faceIndex: 2, positions: s2p, normals: s2n,
                              indices: [0, 1, 2, 0, 2, 3]),
            WaterPrimMeshFace(faceIndex: 3, positions: s3p, normals: s3n,
                              indices: [0, 1, 2, 0, 2, 3]),
            WaterPrimMeshFace(faceIndex: 4, positions: s4p, normals: s4n,
                              indices: [0, 1, 2, 0, 2, 3]),
            WaterPrimMeshFace(faceIndex: 5, positions: bottom, normals: bottomN,
                              indices: [0, 1, 2, 0, 2, 3, 0, 3, 4]),
        ])
    }

    /// The unit cylinder `PrimVolume.build` emits for
    /// `profileCurve = 0` at detail 24: face 0 top cap (centre + 24
    /// ring points, +Z normals), face 1 the single smooth outer
    /// side, face 2 bottom cap.
    static func unitCylinder(segments: Int = 24) -> WaterPrimMesh {
        var top: [Float] = [0, 0, 0.5]
        var topN: [Float] = [0, 0, 1]
        var bottom: [Float] = [0, 0, -0.5]
        var bottomN: [Float] = [0, 0, -1]
        var side: [Float] = []
        var sideN: [Float] = []
        for i in 0..<segments {
            let a = 2 * Float.pi * Float(i) / Float(segments)
            let x = 0.5 * cos(a)
            let y = 0.5 * sin(a)
            top += [x, y, 0.5]
            topN += [0, 0, 1]
            bottom += [x, y, -0.5]
            bottomN += [0, 0, -1]
            side += [x, y, -0.5, x, y, 0.5]
            sideN += [cos(a), sin(a), 0, cos(a), sin(a), 0]
        }
        // Fan triangulation for the caps (centre + ring), quad
        // triangulation for the side (vertex pairs per segment).
        var topIdx: [Int] = []
        var bottomIdx: [Int] = []
        for i in 1..<segments {
            topIdx += [0, i, i + 1]
            bottomIdx += [0, i, i + 1]
        }
        topIdx += [0, segments, 1]
        bottomIdx += [0, segments, 1]
        var sideIdx: [Int] = []
        for i in 0..<segments {
            let j = (i + 1) % segments
            sideIdx += [2 * i, 2 * i + 1, 2 * j + 1, 2 * i, 2 * j + 1, 2 * j]
        }
        return WaterPrimMesh(faces: [
            WaterPrimMeshFace(faceIndex: 0, positions: top, normals: topN, indices: topIdx),
            WaterPrimMeshFace(faceIndex: 1, positions: side, normals: sideN, indices: sideIdx),
            WaterPrimMeshFace(faceIndex: 2, positions: bottom, normals: bottomN, indices: bottomIdx),
        ])
    }
}

/// The region/parcel EEP water fields `resolveParams` falls back
/// to — the trunk's `Water` (`Environment.kt:60` at 0fb524a8).
struct WaterPrimEepWater: Equatable {
    var fogMod: Double
    var normalScale: [Double]
    var wave1Direction: [Double]
    var wave2Direction: [Double]
    var fresnelScale: Double
    var fresnelOffset: Double
    var scaleAbove: Double
    var scaleBelow: Double
    var blurMultiplier: Double
    var normalMap: UUID

    /// The trunk's `Env.DEFAULT_WATER` at 0fb524a8
    /// (LLSettingsWater::defaults, `llsettingswater.cpp:87-115`).
    static let defaultWater = WaterPrimEepWater(
        fogMod: 0.25,
        normalScale: [1.75, 1.75, 1.75],
        wave1Direction: [1.04999, -0.42],
        wave2Direction: [1.10999, -1.16],
        fresnelScale: 0.3999,
        fresnelOffset: 0.5,
        scaleAbove: 0.0299,
        scaleBelow: 0.2,
        blurMultiplier: 0.04,
        normalMap: UUID(uuidString: "822ded49-9a6c-f61c-cb89-6df54f42cdf4")!
    )
}

/// Effective water parameters for one prim: the description tokens
/// win where present, everything else falls back to the
/// region/parcel EEP water. Colour and clarity always come from
/// face 0 (spec §2). The renderer-specific keys S/W/O are
/// consumed by WaterPrimRenderer via WaterPrimWind (time scale
/// on uTime, wind speed/rotation on the wave directions,
/// cycle 94, Android 1e424b26); T is consumed as uTurbulence
/// (small-wave boost in water.mat, both paths, cycle 96,
/// Android 20ed5243); Y is consumed as uDynamicWaves
/// (wave-time gate in water.mat, both paths — Y = 0 freezes
/// the wave field, cycle 105, Android e32ae6d3);
/// C is consumed as uCaustics (surface-caustic shimmer
/// on the refracted colour in water.mat, from the
/// wave-field normal, cycle 109, Android 73c9bdb6);
/// V is consumed as uVolumetric (sun-direction brightening
/// of the underwater fog in underwater.mat — the surface
/// does not consume V, cycle 111, Android 09a2beda);
/// R/D/P/a/b are resolved by WaterPrimRefraction into the
/// refraction plan the screen-sample pass will consume —
/// water.mat has no consumer for them yet (the trunk has
/// no screen sample), and they are recorded here so the
/// renderer can grow into them without a second parse.
struct WaterPrimResolvedParams: Equatable {
    var colour: WaterPrimRgb
    /// Face-0 alpha (spec §2): the wall colour's alpha — the plain
    /// prim's own side faces, as other viewers see them (cycle 88,
    /// Android b8e4fb27 — `ResolvedWaterParams.wallAlpha`).
    var wallAlpha: Float
    var clarity: Float
    var fogDensity: Float
    var fogModifier: Float
    var waveletNormalScale: [Float]
    var largeWaveDirection: [Float]
    var smallWaveDirection: [Float]
    var fresnelScale: Float
    var fresnelOffset: Float
    var refractionAbove: Float
    var refractionBelow: Float
    var blurMultiplier: Float
    var normalMapId: UUID
    var refractionMode: WaterPrimRefractionMode?
    var refractionDepth: Float?
    var dispersion: Float?
    var windSpeed: Float?
    var windRotation: Float?
    var turbulence: Float?
    var timeScale: Float?
    var caustics: Float?
    var volumetricLighting: Bool?
    var dynamicWaves: Bool?
    var underwaterEffect: Bool?
}

/// The `planFor` inputs, as Swift values (see the file header on
/// why this is not the base `SimObject` itself).
struct WaterPrimObjectInput {
    var objectId: UUID?
    var scale: CameraVec3
    var position: CameraVec3
    var rotation: CameraQuat
    var params: WaterPrimParams
    /// The prim carries ANY sculpt (map or mesh — trunk
    /// `obj.sculpt != null`). Cycles 87–103 this gated the whole
    /// plan (any sculpt prim was `.notWater`); cycle 104 it gates
    /// only the finite-box rule — a mesh/sculpt prim reaches the
    /// plan with the triangulated LlMesh/Sculpt supply, and its
    /// default params would false-positive as an untortured box.
    /// The world view also reads it to choose the supply
    /// (`WaterPrimMeshSupply`) over `PrimVolume.build`.
    var hasSculpt: Bool
    var isFlexible: Bool
    /// Face-0 RGBA (each 0...1), or nil when the object has no
    /// texture entry yet.
    var face0Color: [Float]?

    init(objectId: UUID? = nil,
         scale: CameraVec3 = CameraVec3(x: 0.5, y: 0.5, z: 0.5),
         position: CameraVec3 = .zero,
         rotation: CameraQuat = .identity,
         params: WaterPrimParams = WaterPrimParams(),
         hasSculpt: Bool = false,
         isFlexible: Bool = false,
         face0Color: [Float]? = nil) {
        self.objectId = objectId
        self.scale = scale
        self.position = position
        self.rotation = rotation
        self.params = params
        self.hasSculpt = hasSculpt
        self.isFlexible = isFlexible
        self.face0Color = face0Color
    }
}

/// The render plan for a marked prim.
enum WaterPrimPlan: Equatable {
    /// Not a water prim (unmarked, or no surface faces).
    case notWater
    /// A displacer, not water: it cuts region water / water prims.
    case displacer(cut: WaterPrimDisplacerCut, wakeStrength: Float?)
    case water(
        objectId: UUID?,
        /// Face indices whose scaled normal z > 0.5 (local frame) — SL face
        /// numbers for parametric prims, per-triangle ids for the
        /// triangulated mesh/sculpt supply.
        surfaceFaceIndices: [Int],
        /// World Z of the top of the surface faces.
        waterLevel: Float,
        params: WaterPrimResolvedParams,
        /// Untortured box rotated only around the vertical axis.
        isFiniteBox: Bool,
        /// World-space AABB (minX, minY, minZ, maxX, maxY, maxZ);
        /// only for a finite box.
        boxBounds: [Float]?,
        /// The prim flexes; the level is from the undeformed mesh
        /// until the flexi deform lands.
        isFlexible: Bool
    )
}

enum WaterPrimRender {
    private static let eps: Float = 1e-4

    /// The render plan for a marked prim. `mesh` is the prim's
    /// local-frame geometry: `PrimVolume.build` for parametric
    /// prims, the triangulated LlMesh/Sculpt supply for
    /// mesh/sculpt prims (the caller resolves the asset first; a
    /// mesh whose asset has not arrived yet is planned on a later
    /// sync, not here). `worldPosition` / `worldRotation` are the
    /// prim's region-space transform — for a root prim they are the
    /// object's own position/rotation; for a child prim the caller
    /// must resolve the linkset chain first, because the object
    /// fields are parent-relative.
    static func planFor(
        _ input: WaterPrimObjectInput,
        settings: WaterPrimSettings,
        mesh: WaterPrimMesh,
        eep: WaterPrimEepWater,
        worldPosition: CameraVec3? = nil,
        worldRotation: CameraQuat? = nil
    ) -> WaterPrimPlan {
        if settings.isDisplacer {
            return .displacer(cut: settings.displacerCut, wakeStrength: settings.wakeStrength)
        }
        // Mesh/sculpt prims reach here with the triangulated supply (the
        // caller hands in WaterPrimMesh.triangulated() of the LlMesh faces /
        // sculpt-map grid face), so the surface math below applies to them
        // exactly as to parametric prims. Only the finite-box rule stays
        // parametric: a mesh/sculpt prim's params are defaults, which would
        // false-positive as an untortured box, and its shape is the asset,
        // not the parametric volume.
        let surface = surfaceFaceIndices(mesh: mesh, scale: input.scale)
        if surface.isEmpty { return .notWater }
        let position = worldPosition ?? input.position
        let rotation = worldRotation ?? input.rotation
        let level = waterLevel(mesh: mesh, surfaceFaces: surface, scale: input.scale,
                               worldPosition: position, worldRotation: rotation)
        let finiteBox = !input.hasSculpt && isUntorturedBox(input.params) && isYawOnly(rotation)
        let bounds = finiteBox
            ? worldBounds(mesh: mesh, scale: input.scale, worldPosition: position, worldRotation: rotation)
            : nil
        return .water(
            objectId: input.objectId,
            surfaceFaceIndices: surface,
            waterLevel: level,
            params: resolveParams(settings: settings, eep: eep, face0Color: input.face0Color),
            isFiniteBox: finiteBox,
            boxBounds: bounds,
            isFlexible: input.isFlexible
        )
    }

    /// Untortured box: square profile (low nibble 1, no hole), line
    /// path, everything else at default.
    static func isUntorturedBox(_ p: WaterPrimParams) -> Bool {
        p.pathCurve == 0x10 && p.profileCurve == 1
            && p.pathBegin == 0 && p.pathEnd == 1
            && p.pathScaleX == 1 && p.pathScaleY == 1
            && p.shearX == 0 && p.shearY == 0
            && p.twist == 0 && p.twistBegin == 0
            && p.radiusOffset == 0
            && p.taperX == 0 && p.taperY == 0
            && p.revolutions == 1 && p.skew == 0
            && p.profileBegin == 0 && p.profileEnd == 1 && p.profileHollow == 0
    }

    /// True when the rotation is about the vertical (Z) axis only.
    static func isYawOnly(_ q: CameraQuat) -> Bool {
        abs(q.x) < eps && abs(q.y) < eps
    }

    /// Face indices whose scaled (inverse-transpose) mean normal has
    /// z > 0.5.
    static func surfaceFaceIndices(mesh: WaterPrimMesh, scale: CameraVec3) -> [Int] {
        var out: [Int] = []
        for face in mesh.faces {
            guard let n = meanNormal(face) else { continue }
            let scaled = scaledNormal(n, scale: scale)
            if WaterPrim.isSurfaceFace(scaled.z) { out.append(face.faceIndex) }
        }
        return out
    }

    /// Max world Z over the vertices of the given faces.
    static func waterLevel(
        mesh: WaterPrimMesh,
        surfaceFaces: [Int],
        scale: CameraVec3,
        worldPosition: CameraVec3,
        worldRotation: CameraQuat
    ) -> Float {
        let wanted = Set(surfaceFaces)
        var top = -Float.greatestFiniteMagnitude
        for face in mesh.faces where wanted.contains(face.faceIndex) {
            for i in 0..<face.vertexCount {
                let local = CameraVec3(x: face.positions[i * 3], y: face.positions[i * 3 + 1], z: face.positions[i * 3 + 2])
                let world = worldPosition + worldRotation.rotate(scaled(local, scale: scale))
                if world.z > top { top = world.z }
            }
        }
        return top
    }

    /// World-space XY footprint of the water surface, as a
    /// de-indexed triangle soup at z = 0 — the trunk's
    /// `SurfaceGeometry` (cycle 87, 7e523fd1).
    struct WaterPrimSurfaceGeometry: Equatable {
        /// Flat xyz triples, one per triangle vertex (z is 0).
        var positions: [Float]
        /// Triangle-vertex count (`positions.count / 3`).
        var indexCount: Int
    }

    /// The surface faces' triangles in world space, projected to
    /// the XY plane at z = 0: the water material's vertex stage
    /// lifts every vertex to the plan's `waterLevel`, so the mesh
    /// carries world XY only and the entity transform stays
    /// identity (the region water quad works the same way). A
    /// tilted top face projects to its footprint — the water
    /// surface is flat at the plan's level by the spec's rule,
    /// whatever the prim's tilt; overlapping projected triangles
    /// blend like the region water's single quad. Empty indices
    /// fall back to the face's vertex order. A non-`.water` plan
    /// yields an empty geometry.
    static func surfaceFootprint(
        plan: WaterPrimPlan,
        mesh: WaterPrimMesh,
        worldPosition: CameraVec3,
        worldRotation: CameraQuat,
        scale: CameraVec3
    ) -> WaterPrimSurfaceGeometry {
        guard case let .water(_, surfaceFaceIndices: wanted, _, _, _, _, _) = plan else {
            return WaterPrimSurfaceGeometry(positions: [], indexCount: 0)
        }
        let wantedSet = Set(wanted)
        var positions: [Float] = []
        for face in mesh.faces where wantedSet.contains(face.faceIndex) {
            let idx = face.indices.isEmpty ? Array(0..<face.vertexCount) : face.indices
            for vi in idx where vi >= 0 && (vi * 3 + 2) < face.positions.count {
                let local = CameraVec3(x: face.positions[vi * 3],
                                       y: face.positions[vi * 3 + 1],
                                       z: face.positions[vi * 3 + 2])
                let world = worldPosition + worldRotation.rotate(scaled(local, scale: scale))
                positions += [world.x, world.y, 0]
            }
        }
        return WaterPrimSurfaceGeometry(positions: positions, indexCount: positions.count / 3)
    }

    /// The four side walls of a finite water box, as a de-indexed
    /// triangle soup in world space — the trunk's `WallGeometry`
    /// (cycle 88, Android b8e4fb27). `indexCount` is a VERTEX
    /// count (`positions.count / 3`), not an index count — the
    /// same naming trap as `WaterPrimSurfaceGeometry.indexCount`
    /// (T87-4).
    struct WaterPrimWallGeometry: Equatable {
        /// Flat xyz triples, one per triangle vertex.
        var positions: [Float]
        /// Flat xyz triples, one per triangle vertex (unit length,
        /// horizontal — z is 0).
        var normals: [Float]
        /// Flat uv pairs, one per triangle vertex (0..1).
        var uvs: [Float]
        /// Triangle-vertex count (`positions.count / 3`).
        var indexCount: Int

        static let empty = WaterPrimWallGeometry(positions: [], normals: [], uvs: [], indexCount: 0)
    }

    /// The side walls of a finite water box (spec §4: "visible
    /// side walls"): the four vertical faces of the box, from its
    /// bottom to the water level, in world space. Only
    /// `.water` plans with `isFiniteBox` have walls — any other
    /// shape returns an empty geometry (indexCount 0): non-finite
    /// plans, pitched boxes and cylinders get no walls.
    ///
    /// The walls are built from the mesh's LOCAL bounds, NOT the
    /// plan's world AABB: a yaw-rotated box's AABB is wider than
    /// the box itself, so AABB walls would float outside the prim.
    /// Each wall is two triangles (6 vertices, 24 total); the top
    /// edge sits at the plan's water level and the bottom edge at
    /// the box's world-space bottom; UVs run 0..1 across each wall
    /// and 0 at the bottom to 1 at the top. Normals point outward
    /// from the box centre, so the lighting stays right under a
    /// mirrored (negative-scale) box too. Walls whose width or
    /// height is ~0 are skipped — they are invisible anyway — and
    /// a box whose bottom is at or above its water level (a
    /// mirrored box) has no walls at all.
    static func wallGeometry(
        plan: WaterPrimPlan,
        mesh: WaterPrimMesh,
        worldPosition: CameraVec3,
        worldRotation: CameraQuat,
        scale: CameraVec3
    ) -> WaterPrimWallGeometry {
        guard case let .water(_, _, waterLevel: topZ, _, isFiniteBox: finite, _, _) = plan,
              finite else { return .empty }
        guard let b = mesh.bounds() else { return .empty }
        let bottomZ = worldPosition.z + b[2] * scale.z
        if bottomZ >= topZ { return .empty }
        // Footprint corners in world space (yaw-only rotation
        // leaves z alone, so the corners are computed at local
        // z = 0 and take their z from bottomZ/topZ):
        // (minX,minY), (maxX,minY), (maxX,maxY), (minX,maxY).
        // The full world rotation is applied (T87-5: wave dirs
        // rotate by the FULL world rotation, not yaw only) — for
        // a finite box the rotation is yaw-only anyway.
        let corners: [(Float, Float)] = [
            (b[0], b[1]), (b[3], b[1]), (b[3], b[4]), (b[0], b[4]),
        ]
        var footprint: [CameraVec3] = []
        for (lx, ly) in corners {
            let w = worldPosition + worldRotation.rotate(
                CameraVec3(x: lx * scale.x, y: ly * scale.y, z: 0))
            footprint.append(CameraVec3(x: w.x, y: w.y, z: 0))
        }
        let cx = footprint.map { $0.x }.reduce(0, +) / 4
        let cy = footprint.map { $0.y }.reduce(0, +) / 4
        // Walls as (from, to) footprint pairs for the bottom edge,
        // ordered so the quad is CCW seen from outside: y=min
        // (fp0→fp1), y=max (fp2→fp3), x=max (fp1→fp2), x=min
        // (fp3→fp0). Each wall's four vertices are (from,bottom),
        // (to,bottom), (to,top), (from,top).
        let walls = [(0, 1), (2, 3), (1, 2), (3, 0)]
        var positions: [Float] = []
        var normals: [Float] = []
        var uvs: [Float] = []
        for (from, to) in walls {
            let c0 = footprint[from]
            let c1 = footprint[to]
            // Skip a degenerate wall (zero width): it has no
            // visible area and its outward normal would be
            // undefined.
            let wdx = c1.x - c0.x
            let wdy = c1.y - c0.y
            if wdx * wdx + wdy * wdy < 1e-12 { continue }
            let midX = (c0.x + c1.x) / 2
            let midY = (c0.y + c1.y) / 2
            var nx = midX - cx
            var ny = midY - cy
            let len = (nx * nx + ny * ny).squareRoot()
            if len < 1e-6 { continue }
            nx /= len
            ny /= len
            // (bottom-left, bottom-right, top-right, top-left) as
            // (bl, br, tr, tl); triangles (bl, br, tr) + (bl, tr, tl).
            let verts: [(Float, Float, Float)] = [
                (c0.x, c0.y, bottomZ), (c1.x, c1.y, bottomZ),
                (c1.x, c1.y, topZ), (c0.x, c0.y, topZ),
            ]
            let vertUvs: [(Float, Float)] = [(0, 0), (1, 0), (1, 1), (0, 1)]
            for vi in [0, 1, 2, 0, 2, 3] {
                let v = verts[vi]
                positions += [v.0, v.1, v.2]
                normals += [nx, ny, 0]
                uvs += [vertUvs[vi].0, vertUvs[vi].1]
            }
        }
        return WaterPrimWallGeometry(
            positions: positions, normals: normals, uvs: uvs,
            indexCount: positions.count / 3)
    }

    /// Water.mat carries this many displacer slots
    /// (`uDisplacerRect0..3`, spec §3 `d`/`x`/`k`).
    static let maxDisplacers = 4

    /// One displacer cut, resolved to world space: the prim's
    /// world-space XY footprint as an AABB (minX, minY, maxX,
    /// maxY), its world Z range, what it cuts, and its wake
    /// strength (spec §3, `d`/`x`/`k`).
    ///
    /// The footprint is the world AABB of the prim's mesh bounds
    /// — for a yaw-rotated box that is wider than the box itself,
    /// so the cut covers a slightly larger rectangle than the prim
    /// (same caveat as `Plan.Water.boxBounds`; the walls in
    /// `wallGeometry` are built from the true corners instead).
    /// The cut applies to a water surface at level L only when
    /// the prim's Z range straddles L (`zMin < L < zMax`): a hull
    /// sitting in the water cuts it, a prim floating above it or
    /// sunk below it does not. The displacer prim's own faces
    /// stay drawn — it is a normal prim, not water — and it stays
    /// pickable.
    struct WaterPrimDisplacerCutGeometry: Equatable {
        /// World XY AABB as (minX, minY, maxX, maxY).
        var rect: [Float]
        var zMin: Float
        var zMax: Float
        var cut: WaterPrimDisplacerCut
        /// Wake strength `k` (spec §3, 0..10); 0 when the
        /// description has no `k`.
        var wakeStrength: Float
    }

    /// World-space cut geometry for a displacer prim, or nil
    /// when the prim has no usable bounds.
    static func displacerCut(
        input: WaterPrimObjectInput,
        settings: WaterPrimSettings,
        mesh: WaterPrimMesh,
        worldPosition: CameraVec3? = nil,
        worldRotation: CameraQuat? = nil
    ) -> WaterPrimDisplacerCutGeometry? {
        let position = worldPosition ?? input.position
        let rotation = worldRotation ?? input.rotation
        guard let b = worldBounds(
            mesh: mesh, scale: input.scale,
            worldPosition: position, worldRotation: rotation) else { return nil }
        return WaterPrimDisplacerCutGeometry(
            rect: [b[0], b[1], b[3], b[4]],
            zMin: b[2], zMax: b[5],
            cut: settings.displacerCut,
            wakeStrength: settings.wakeStrength ?? 0)
    }

    /// The displacers that cut the water surface at `waterLevel`,
    /// most significant first (largest footprint area), capped at
    /// `max` (`maxDisplacers` — the water.mat uniform slots).
    /// `want` is the water kind: REGION takes cuts of
    /// REGION/BOTH, PRIMS takes PRIMS/BOTH (BOTH and NONE are not
    /// valid `want` values and match nothing). A displacer counts
    /// only when its Z range straddles the level.
    static func cutsForLevel(
        cuts: [WaterPrimDisplacerCutGeometry],
        waterLevel: Float,
        want: WaterPrimDisplacerCut,
        max: Int = maxDisplacers
    ) -> [WaterPrimDisplacerCutGeometry] {
        cuts.filter { c in
            (want == .region && (c.cut == .region || c.cut == .both))
                || (want == .prims && (c.cut == .prims || c.cut == .both))
        }.filter { $0.zMin < waterLevel && $0.zMax > waterLevel }
            .sorted { a, b in
                (a.rect[2] - a.rect[0]) * (a.rect[3] - a.rect[1])
                    > (b.rect[2] - b.rect[0]) * (b.rect[3] - b.rect[1])
            }
            .prefix(max).map { $0 }
    }

    /// Best-effort "camera inside" test (spec §4): is the eye inside this
    /// prim's water volume — inside the closed mesh (ray parity) and below
    /// the water level? The ray is cast from the eye along one fixed tilted
    /// direction and the triangle crossings counted (Möller–Trumbore); an
    /// odd count means inside. The tilt keeps the ray off the axis-aligned
    /// face planes and away from shared edges, where a ray through an edge
    /// would count twice and flip the parity — the spec marks the whole
    /// test best-effort, and a hollow prim's core correctly reads as
    /// outside (the ray crosses the inner wall and the outer wall).
    /// The eye at or above the level is never inside, whatever the mesh
    /// says — the water only fills up to the level.
    /// (Cycle 92, Android 84017d51 — the trunk's
    /// `WaterPrimRender.isEyeInsideVolume`, verbatim.)
    static func isEyeInsideVolume(
        mesh: WaterPrimMesh,
        eye: CameraVec3,
        waterLevel: Float,
        worldPosition: CameraVec3,
        worldRotation: CameraQuat,
        scale: CameraVec3,
        localBounds: [Float]? = nil
    ) -> Bool {
        if eye.z >= waterLevel { return false }
        if abs(scale.x) < 1e-6 || abs(scale.y) < 1e-6 || abs(scale.z) < 1e-6 { return false }

        // Transform eye and ray direction into the prim's local space once.
        // Keep `localDir` unnormalized so the ray parameter `t` stays in world
        // meters and `t > 1e-4` remains mathematically identical to world space.
        let invScale = CameraVec3(x: 1 / scale.x, y: 1 / scale.y, z: 1 / scale.z)
        let relEye = worldRotation.unrotate(eye - worldPosition)
        let localEye = CameraVec3(
            x: relEye.x * invScale.x,
            y: relEye.y * invScale.y,
            z: relEye.z * invScale.z
        )

        guard let b = localBounds ?? mesh.bounds(), b.count >= 6 else { return false }
        if localEye.x < b[0] || localEye.x > b[3]
            || localEye.y < b[1] || localEye.y > b[4]
            || localEye.z < b[2] || localEye.z > b[5] {
            return false
        }

        let worldDir = CameraVec3(x: 1, y: 0.317, z: 0.113).normalized()
        let rotDir = worldRotation.unrotate(worldDir)
        let localDir = CameraVec3(
            x: rotDir.x * invScale.x,
            y: rotDir.y * invScale.y,
            z: rotDir.z * invScale.z
        )

        var crossings = 0
        for face in mesh.faces {
            let positions = face.positions
            let vCount = face.vertexCount
            if face.indices.isEmpty {
                var i = 0
                while i + 2 < vCount {
                    let a = CameraVec3(x: positions[i * 3], y: positions[i * 3 + 1], z: positions[i * 3 + 2])
                    let bIdx = i + 1
                    let b = CameraVec3(x: positions[bIdx * 3], y: positions[bIdx * 3 + 1], z: positions[bIdx * 3 + 2])
                    let cIdx = i + 2
                    let c = CameraVec3(x: positions[cIdx * 3], y: positions[cIdx * 3 + 1], z: positions[cIdx * 3 + 2])
                    if rayHitsTriangle(origin: localEye, dir: localDir, a: a, b: b, c: c) { crossings += 1 }
                    i += 3
                }
            } else {
                let idx = face.indices
                var i = 0
                while i + 2 < idx.count {
                    let ai = idx[i]
                    let bi = idx[i + 1]
                    let ci = idx[i + 2]
                    if ai >= 0 && ai < vCount && bi >= 0 && bi < vCount && ci >= 0 && ci < vCount {
                        let a = CameraVec3(x: positions[ai * 3], y: positions[ai * 3 + 1], z: positions[ai * 3 + 2])
                        let b = CameraVec3(x: positions[bi * 3], y: positions[bi * 3 + 1], z: positions[bi * 3 + 2])
                        let c = CameraVec3(x: positions[ci * 3], y: positions[ci * 3 + 1], z: positions[ci * 3 + 2])
                        if rayHitsTriangle(origin: localEye, dir: localDir, a: a, b: b, c: c) { crossings += 1 }
                    }
                    i += 3
                }
            }
        }
        return crossings % 2 == 1
    }

    /// Möller–Trumbore: does the ray from `origin` along `dir` hit the
    /// triangle `a`/`b`/`c` ahead of the origin?
    private static func rayHitsTriangle(
        origin: CameraVec3, dir: CameraVec3,
        a: CameraVec3, b: CameraVec3, c: CameraVec3
    ) -> Bool {
        let e1 = b - a
        let e2 = c - a
        let p = dir.cross(e2)
        let det = e1.dot(p)
        if abs(det) < 1e-8 { return false }
        let invDet = 1 / det
        let t = origin - a
        let u = t.dot(p) * invDet
        if u < 0 || u > 1 { return false }
        let q = t.cross(e1)
        let v = dir.dot(q) * invDet
        if v < 0 || u + v > 1 { return false }
        return e2.dot(q) * invDet > 1e-4
    }

    /// One mesh vertex in world space (local → scaled → rotated →
    /// translated).
    private static func worldVertex(
        face: WaterPrimMeshFace, vi: Int, scale: CameraVec3,
        worldPosition: CameraVec3, worldRotation: CameraQuat
    ) -> CameraVec3 {
        let local = CameraVec3(x: face.positions[vi * 3],
                               y: face.positions[vi * 3 + 1],
                               z: face.positions[vi * 3 + 2])
        return worldPosition + worldRotation.rotate(scaled(local, scale: scale))
    }

    /// World-space AABB of the mesh: the 8 corners of the local
    /// bounds, scaled, rotated, translated.
    static func worldBounds(
        mesh: WaterPrimMesh,
        scale: CameraVec3,
        worldPosition: CameraVec3,
        worldRotation: CameraQuat
    ) -> [Float]? {
        guard let b = mesh.bounds() else { return nil }
        var minX = Float.greatestFiniteMagnitude
        var minY = Float.greatestFiniteMagnitude
        var minZ = Float.greatestFiniteMagnitude
        var maxX = -Float.greatestFiniteMagnitude
        var maxY = -Float.greatestFiniteMagnitude
        var maxZ = -Float.greatestFiniteMagnitude
        for cx in 0...1 {
            for cy in 0...1 {
                for cz in 0...1 {
                    let local = CameraVec3(
                        x: cx == 0 ? b[0] : b[3],
                        y: cy == 0 ? b[1] : b[4],
                        z: cz == 0 ? b[2] : b[5]
                    )
                    let w = worldPosition + worldRotation.rotate(scaled(local, scale: scale))
                    if w.x < minX { minX = w.x }
                    if w.y < minY { minY = w.y }
                    if w.z < minZ { minZ = w.z }
                    if w.x > maxX { maxX = w.x }
                    if w.y > maxY { maxY = w.y }
                    if w.z > maxZ { maxZ = w.z }
                }
            }
        }
        return [minX, minY, minZ, maxX, maxY, maxZ]
    }

    /// Description tokens over EEP water; colour/clarity from face 0
    /// (spec §2–§3).
    static func resolveParams(
        settings: WaterPrimSettings,
        eep: WaterPrimEepWater,
        face0Color: [Float]?
    ) -> WaterPrimResolvedParams {
        let clarity = WaterPrim.clarityFromEntry(face0Color)
        return WaterPrimResolvedParams(
            colour: WaterPrim.faceZeroRgb(face0Color),
            wallAlpha: WaterPrim.faceZeroAlpha(face0Color),
            clarity: clarity,
            fogDensity: WaterPrim.fogDensityFromClarity(clarity),
            fogModifier: Float(settings.underwaterFogModifier ?? Float(eep.fogMod)),
            waveletNormalScale: settings.waveletNormalScale ?? eep.normalScale.map { Float($0) },
            largeWaveDirection: settings.largeWaveDirection ?? eep.wave1Direction.map { Float($0) },
            smallWaveDirection: settings.smallWaveDirection ?? eep.wave2Direction.map { Float($0) },
            fresnelScale: settings.fresnel?[safe: 0] ?? Float(eep.fresnelScale),
            fresnelOffset: settings.fresnel?[safe: 1] ?? Float(eep.fresnelOffset),
            refractionAbove: settings.refractionAbove ?? Float(eep.scaleAbove),
            refractionBelow: settings.refractionBelow ?? Float(eep.scaleBelow),
            blurMultiplier: settings.blurMultiplier ?? Float(eep.blurMultiplier),
            normalMapId: settings.normalMapId ?? eep.normalMap,
            refractionMode: settings.refractionMode,
            refractionDepth: settings.refractionDepth,
            dispersion: settings.dispersion,
            windSpeed: settings.windSpeed,
            windRotation: settings.windRotation,
            turbulence: settings.turbulence,
            timeScale: settings.timeScale,
            caustics: settings.caustics,
            volumetricLighting: settings.volumetricLighting,
            dynamicWaves: settings.dynamicWaves,
            underwaterEffect: settings.underwaterEffect
        )
    }

    /// Mean of the face's vertex normals, or nil when the face has
    /// no vertices. Summed in Float, as on the trunk: a smooth
    /// cylinder side sums to a ~1e-7 residue (not the (0,0,1)
    /// fallback), so it is correctly NOT a surface face.
    private static func meanNormal(_ face: WaterPrimMeshFace) -> CameraVec3? {
        guard face.vertexCount > 0 else { return nil }
        var x: Float = 0
        var y: Float = 0
        var z: Float = 0
        for i in 0..<face.vertexCount {
            x += face.normals[i * 3]
            y += face.normals[i * 3 + 1]
            z += face.normals[i * 3 + 2]
        }
        return CameraVec3(x: x, y: y, z: z).normalized()
    }

    /// Inverse-transpose normal transform for a diagonal scale
    /// (guarded against a zero axis).
    private static func scaledNormal(_ n: CameraVec3, scale: CameraVec3) -> CameraVec3 {
        let sx: Float = abs(scale.x) < 1e-6 ? 1e-6 : scale.x
        let sy: Float = abs(scale.y) < 1e-6 ? 1e-6 : scale.y
        let sz: Float = abs(scale.z) < 1e-6 ? 1e-6 : scale.z
        return CameraVec3(x: n.x / sx, y: n.y / sy, z: n.z / sz).normalized()
    }

    private static func scaled(_ v: CameraVec3, scale: CameraVec3) -> CameraVec3 {
        CameraVec3(x: v.x * scale.x, y: v.y * scale.y, z: v.z * scale.z)
    }
}

private extension Array {
    /// Safe index (the trunk's `getOrNull`).
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
