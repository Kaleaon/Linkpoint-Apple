// Killer Frost water prims — render decision (mirror cycle 85;
// Android 0fb524a8, WaterPrimRender.kt,
// blob 25b95048834809fa9a4f62c6737adf11ead38f1a, +254 lines;
// test goldens: WaterPrimRenderTest.kt,
// blob 95ff7ed248f7035b6221f45d1e912315211d6964, +189 lines,
// 13/13 on Android).
//
// The pure render decision for a marked prim, computed from the
// prim's transform + params, its parsed `WaterPrimSettings`, and the
// region/parcel EEP water the settings fall back to. The app
// renderer consumes `WaterPrimPlan.water`: it hides the marked
// prim's own faces, draws water on the surface faces at
// `waterLevel`, and — for an untortured yaw-only box
// (`isFiniteBox`) — draws the finite water box with visible side
// walls down to the prim's bottom. The prim itself stays in the
// scene graph for picking (touch/edit/right-click still hit it);
// only its faces are hidden.
//
// The mesh handed in is the prim's local-frame geometry
// (`PrimVolume.build` for parametric prims on the trunk). Mesh/sculpt
// prims are `.notWater` for now: the spec says any shape works, but
// supplying a mesh as a `PrimMesh` needs the LlMesh→PrimMesh
// conversion, which is a follow-up — the surface/level math here is
// shape-agnostic once the mesh arrives.
//
// "Scaled normal" (spec §4) is the face normal transformed by the
// inverse-transpose of the prim's (diagonal) scale — the geometrically
// correct normal transform for non-uniform scale — then normalised; a
// face is a surface face when that z exceeds 0.5
// (`WaterPrim.isSurfaceFace`). For uniform scale this reduces to the
// raw local normal. The water level is the top (max world Z) of the
// surface faces' vertices.
//
// "Camera inside" (ray parity against the mesh) is NOT computed here:
// the trunk has no per-prim underwater path yet, and the spec marks
// it best-effort. It belongs with the underwater renderer work, not
// this decision module.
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
//   lands; they are NOT a general mesh supply.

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
/// rigged) and the UV/index arrays (the decision needs positions
/// and normals only).
struct WaterPrimMeshFace {
    var faceIndex: Int
    /// Flat xyz triples, one per vertex.
    var positions: [Float]
    /// Flat xyz triples, one per vertex (unit length).
    var normals: [Float]

    var vertexCount: Int { positions.count / 3 }
}

/// A prim's local-frame mesh — the trunk's `PrimMesh`.
struct WaterPrimMesh {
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
            WaterPrimMeshFace(faceIndex: 0, positions: top, normals: topN),
            WaterPrimMeshFace(faceIndex: 1, positions: s1p, normals: s1n),
            WaterPrimMeshFace(faceIndex: 2, positions: s2p, normals: s2n),
            WaterPrimMeshFace(faceIndex: 3, positions: s3p, normals: s3n),
            WaterPrimMeshFace(faceIndex: 4, positions: s4p, normals: s4n),
            WaterPrimMeshFace(faceIndex: 5, positions: bottom, normals: bottomN),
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
        return WaterPrimMesh(faces: [
            WaterPrimMeshFace(faceIndex: 0, positions: top, normals: topN),
            WaterPrimMeshFace(faceIndex: 1, positions: side, normals: sideN),
            WaterPrimMeshFace(faceIndex: 2, positions: bottom, normals: bottomN),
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
/// face 0 (spec §2). The renderer-specific keys (R/D/P/W/O/T/S/
/// C/V/Y/U) pass through as-is; the trunk water.mat does not
/// consume them yet — they are recorded here so the renderer can
/// grow into them without a second parse.
struct WaterPrimResolvedParams: Equatable {
    var colour: WaterPrimRgb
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
    /// The prim's sculpt kind is MESH (sculpt type 5) — mesh/sculpt
    /// prims are `.notWater` until the LlMesh→PrimMesh supply lands.
    var isMeshSculpt: Bool
    var isFlexible: Bool
    /// Face-0 RGBA (each 0...1), or nil when the object has no
    /// texture entry yet.
    var face0Color: [Float]?

    init(objectId: UUID? = nil,
         scale: CameraVec3 = CameraVec3(x: 0.5, y: 0.5, z: 0.5),
         position: CameraVec3 = .zero,
         rotation: CameraQuat = .identity,
         params: WaterPrimParams = WaterPrimParams(),
         isMeshSculpt: Bool = false,
         isFlexible: Bool = false,
         face0Color: [Float]? = nil) {
        self.objectId = objectId
        self.scale = scale
        self.position = position
        self.rotation = rotation
        self.params = params
        self.isMeshSculpt = isMeshSculpt
        self.isFlexible = isFlexible
        self.face0Color = face0Color
    }
}

/// The render plan for a marked prim.
enum WaterPrimPlan: Equatable {
    /// Not a water prim (unmarked, mesh/sculpt, or no surface faces).
    case notWater
    /// A displacer, not water: it cuts region water / water prims.
    case displacer(cut: WaterPrimDisplacerCut, wakeStrength: Float?)
    case water(
        objectId: UUID?,
        /// Face indices whose scaled normal z > 0.5 (local frame).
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

    /// The render plan for a marked prim. `worldPosition` /
    /// `worldRotation` are the prim's region-space transform — for a
    /// root prim they are the object's own position/rotation; for a
    /// child prim the caller must resolve the linkset chain first,
    /// because the object fields are parent-relative.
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
        // Mesh/sculpt prims: the surface math is shape-agnostic, but
        // this module only receives parametric-prim meshes today.
        if input.isMeshSculpt { return .notWater }
        let surface = surfaceFaceIndices(mesh: mesh, scale: input.scale)
        if surface.isEmpty { return .notWater }
        let position = worldPosition ?? input.position
        let rotation = worldRotation ?? input.rotation
        let level = waterLevel(mesh: mesh, surfaceFaces: surface, scale: input.scale,
                               worldPosition: position, worldRotation: rotation)
        let finiteBox = isUntorturedBox(input.params) && isYawOnly(rotation)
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
