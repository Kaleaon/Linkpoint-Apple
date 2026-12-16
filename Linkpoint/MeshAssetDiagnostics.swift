// Linkpoint for iOS — mesh asset diagnostics (mirror cycle 120).
//
// The Swift mirror of Android trunk commit 6bb511b5
// (`MeshAssetDiagnostics.kt`, 644 lines), upload-path portion only:
// `analyzeFace` + `analyzeAsset` (+ the report types and the 3x3
// determinant). These are what the upload pipeline consumes — the
// converter result and `prepareDirectGltfMesh` both carry a
// `MeshAssetDiagnosticReport`, and the pipeline card's banner reads
// `diagnostics.isHealthy` / `anomalies[].label`.
//
// NOT ported here (follow-up O120-D1): `analyzeDecodedMesh` (needs the
// base `LlMesh.Decoded` type, which has no iOS mirror yet),
// `scanSceneAndLoadedAssets` (scene-scan over MeshFetcher/SculptFetcher),
// `formatMarkdownReport`. Those ride the diagnostics follow-up, not the
// upload cycle.
//
// Thresholds are verbatim from the trunk: winding mismatch dot < -0.15,
// inward-centroid dot < -0.15, `hasReversedNormals` ratio > 0.25,
// `hasInvertedUvs` ratio > 0.50, UV signed area
// `(u1-u0)*(v2-v0) - (v1-v0)*(u2-u0)`, extreme UV |u| > 100,
// degenerate normal length² < 1e-6, determinant < -1e-6.

import Foundation
import simd
#if canImport(linkpoint_base)
    import linkpoint_base
#endif

enum MeshAssetSourceKind: String {
    case llmesh = "LLMESH"
    case sculpt = "SCULPT"
    case primVolume = "PRIM_VOLUME"
    case avatarBody = "AVATAR_BODY"

    var label: String {
        switch self {
        case .llmesh: return "LLMesh Asset"
        case .sculpt: return "Sculpt Map"
        case .primVolume: return "Procedural Prim"
        case .avatarBody: return "Avatar Body Rig"
        }
    }
}

enum MeshAnomalyType: String, CaseIterable {
    case reversedNormals = "REVERSED_NORMALS"
    case degenerateNormals = "DEGENERATE_NORMALS"
    case invertedUvCoords = "INVERTED_UV_COORDS"
    case outOfRangeUvs = "OUT_OF_RANGE_UVS"
    case negativeObjectScale = "NEGATIVE_OBJECT_SCALE"
    case negativeBindShapeDeterminant = "NEGATIVE_BIND_SHAPE_DETERMINANT"
    case negativeInverseBindDeterminant = "NEGATIVE_INVERSE_BIND_DETERMINANT"
    case negativeTextureEntryRepeats = "NEGATIVE_TEXTURE_ENTRY_REPEATS"

    var label: String {
        switch self {
        case .reversedNormals: return "Reversed Normals / Winding"
        case .degenerateNormals: return "Zero or Non-Finite Normals"
        case .invertedUvCoords: return "Inverted UV Winding (Mirrored UVs)"
        case .outOfRangeUvs: return "Non-Finite or Extreme UV Coordinates"
        case .negativeObjectScale: return "Negative Object Scale"
        case .negativeBindShapeDeterminant: return "Negative Bind-Shape Matrix Scale"
        case .negativeInverseBindDeterminant: return "Negative Joint Inverse-Bind Scale"
        case .negativeTextureEntryRepeats: return "Inverted TextureEntry UV Repeats"
        }
    }
}

/// One face of a decoded mesh (trunk `MeshFace`). The rig fields are the
/// skin weights/joints when the mesh is skinned; the diagnostics only
/// reads the first five.
struct MeshFace: Equatable {
    let faceIndex: Int
    let positions: [Float]
    let normals: [Float]
    let uvs: [Float]
    let indices: [Int]
    let skinWeights: [Float]?
    let skinJoints: [Int]?

    init(
        faceIndex: Int,
        positions: [Float],
        normals: [Float],
        uvs: [Float],
        indices: [Int],
        skinWeights: [Float]? = nil,
        skinJoints: [Int]? = nil
    ) {
        self.faceIndex = faceIndex
        self.positions = positions
        self.normals = normals
        self.uvs = uvs
        self.indices = indices
        self.skinWeights = skinWeights
        self.skinJoints = skinJoints
    }

    var vertexCount: Int { positions.count / 3 }
}

/// The rig of a skinned mesh (trunk `LlMesh.MeshSkin`). Matrices are 16
/// floats in column-major order, as the official viewer reads them.
/// `unknownJoints` is carried, not computed: the trunk filters
/// `AvatarSkeleton.isKnown`, which has no iOS mirror yet — the
/// avatar-system cycle owns it (follow-up O120-D1).
struct MeshSkin: Equatable {
    let jointNames: [String]
    let bindShape: [Float]
    let inverseBind: [[Float]]
    let altInverseBind: [[Float]]?
    let pelvisOffset: Float?
    let unknownJoints: [String]

    init(
        jointNames: [String],
        bindShape: [Float],
        inverseBind: [[Float]],
        altInverseBind: [[Float]]? = nil,
        pelvisOffset: Float? = nil,
        unknownJoints: [String] = []
    ) {
        self.jointNames = jointNames
        self.bindShape = bindShape
        self.inverseBind = inverseBind
        self.altInverseBind = altInverseBind
        self.pelvisOffset = pelvisOffset
        self.unknownJoints = unknownJoints
    }
}

struct MeshFaceMetadataReport {
    let faceIndex: Int
    let vertexCount: Int
    let triangleCount: Int
    let degenerateTriangleCount: Int
    let boundsMin: [Float]
    let boundsMax: [Float]
    let uvMin: [Float]
    let uvMax: [Float]
    /// Triangles where stored vertex normals oppose the right-handed geometric face normal (dot < -0.15).
    let windingMismatchTriangleCount: Int
    /// Triangles whose normals point inward toward the face centroid rather than outward.
    let inwardCentroidTriangleCount: Int
    /// Effective reversed-normal ratio in 0..1 across valid triangles.
    let reversedNormalRatio: Float
    let zeroOrNaNNormalCount: Int
    /// Triangles where 2D UV signed area ((u1-u0)*(v2-v0) - (v1-v0)*(u2-u0)) is negative.
    let invertedUvTriangleCount: Int
    let zeroAreaUvTriangleCount: Int
    /// Fraction of UV-mapped triangles with negative 2D UV winding area (0..1).
    let invertedUvRatio: Float
    let nonFiniteOrExtremeUvCount: Int

    var hasReversedNormals: Bool { reversedNormalRatio > 0.25 }
    var hasInvertedUvs: Bool { invertedUvRatio > 0.50 }
}

struct MeshAssetDiagnosticReport {
    let assetId: String
    let name: String
    let sourceKind: MeshAssetSourceKind
    let lod: String
    let localId: Int64?
    let objectScale: SIMD3<Float>
    let hasNegativeObjectScale: Bool
    let bindShapeDeterminant: Float?
    let negativeInverseBindJoints: [String]
    let unknownRigJoints: [String]
    let sculptMirrored: Bool
    let sculptInverted: Bool
    let negativeTextureRepeatFaces: [Int]
    let totalVertices: Int
    let totalTriangles: Int
    let faceReports: [MeshFaceMetadataReport]
    let anomalies: [MeshAnomalyType]
    let summaryMessage: String

    var isHealthy: Bool { anomalies.isEmpty }

    var hasReversedNormals: Bool {
        anomalies.contains(.reversedNormals) || anomalies.contains(.degenerateNormals)
    }

    var hasInvertedUvs: Bool {
        anomalies.contains(.invertedUvCoords) || anomalies.contains(.outOfRangeUvs)
            || anomalies.contains(.negativeTextureEntryRepeats)
    }

    var hasNegativeScaling: Bool {
        anomalies.contains(.negativeObjectScale) || anomalies.contains(.negativeBindShapeDeterminant)
            || anomalies.contains(.negativeInverseBindDeterminant)
    }
}

/// Diagnostic scanner for 3D mesh assets (LLMesh, sculpt maps, procedural
/// prims, and avatar body rigs) — trunk `MeshAssetDiagnostics`, upload path.
enum MeshAssetDiagnostics {
    /// Upper-left 3x3 determinant of a 16-float column-major 4x4 matrix.
    /// A negative value means the transform contains an odd number of
    /// negative scale axes (reflection / inside-out flip).
    static func determinant3x3FromMat4(_ m: [Float]) -> Float {
        guard m.count >= 11 else { return 1 }
        let m00 = m[0], m01 = m[4], m02 = m[8]
        let m10 = m[1], m11 = m[5], m12 = m[9]
        let m20 = m[2], m21 = m[6], m22 = m[10]
        return m00 * (m11 * m22 - m12 * m21)
            - m01 * (m10 * m22 - m12 * m20)
            + m02 * (m10 * m21 - m11 * m20)
    }

    /// Analyze a single `MeshFace` for normal orientation, winding
    /// consistency, and UV coordinate integrity.
    static func analyzeFace(_ face: MeshFace, meshCentroid: [Float]? = nil) -> MeshFaceMetadataReport {
        let vCount = face.vertexCount
        let pos = face.positions
        let nrm = face.normals
        let uvs = face.uvs
        let idx = face.indices

        var bMin: [Float] = [Float.infinity, Float.infinity, Float.infinity]
        var bMax: [Float] = [-Float.infinity, -Float.infinity, -Float.infinity]
        var uMin: [Float] = [Float.infinity, Float.infinity]
        var uMax: [Float] = [-Float.infinity, -Float.infinity]

        var zeroOrNaNNormals = 0
        var nonFiniteOrExtremeUvs = 0
        var cx: Float = 0, cy: Float = 0, cz: Float = 0

        for v in 0 ..< vCount {
            let px = pos[v * 3], py = pos[v * 3 + 1], pz = pos[v * 3 + 2]
            if px.isFinite && py.isFinite && pz.isFinite {
                bMin[0] = min(bMin[0], px); bMin[1] = min(bMin[1], py); bMin[2] = min(bMin[2], pz)
                bMax[0] = max(bMax[0], px); bMax[1] = max(bMax[1], py); bMax[2] = max(bMax[2], pz)
                cx += px; cy += py; cz += pz
            }

            if v * 3 + 2 < nrm.count {
                let nx = nrm[v * 3], ny = nrm[v * 3 + 1], nz = nrm[v * 3 + 2]
                if !nx.isFinite || !ny.isFinite || !nz.isFinite {
                    zeroOrNaNNormals += 1
                } else if nx * nx + ny * ny + nz * nz < 1e-6 {
                    zeroOrNaNNormals += 1
                }
            } else {
                zeroOrNaNNormals += 1
            }

            if v * 2 + 1 < uvs.count {
                let u = uvs[v * 2], w = uvs[v * 2 + 1]
                if !u.isFinite || !w.isFinite || abs(u) > 100 || abs(w) > 100 {
                    nonFiniteOrExtremeUvs += 1
                } else {
                    uMin[0] = min(uMin[0], u); uMin[1] = min(uMin[1], w)
                    uMax[0] = max(uMax[0], u); uMax[1] = max(uMax[1], w)
                }
            }
        }

        if vCount == 0 {
            bMin = [0, 0, 0]; bMax = [0, 0, 0]
            uMin = [0, 0]; uMax = [0, 0]
        } else {
            cx /= Float(vCount); cy /= Float(vCount); cz /= Float(vCount)
        }
        let refCx = meshCentroid?.count ?? 0 > 0 ? meshCentroid![0] : cx
        let refCy = meshCentroid?.count ?? 0 > 1 ? meshCentroid![1] : cy
        let refCz = meshCentroid?.count ?? 0 > 2 ? meshCentroid![2] : cz

        let triCount = idx.count / 3
        var degenerateTris = 0
        var windingMismatchTris = 0
        var inwardCentroidTris = 0
        var radialCheckedTris = 0
        var invertedUvTris = 0
        var zeroAreaUvTris = 0

        var t = 0
        while t + 2 < idx.count {
            let i0 = idx[t], i1 = idx[t + 1], i2 = idx[t + 2]
            t += 3
            guard (0 ..< vCount).contains(i0), (0 ..< vCount).contains(i1), (0 ..< vCount).contains(i2) else {
                degenerateTris += 1
                continue
            }
            let ax = pos[i0 * 3], ay = pos[i0 * 3 + 1], az = pos[i0 * 3 + 2]
            let bx = pos[i1 * 3], by = pos[i1 * 3 + 1], bz = pos[i1 * 3 + 2]
            let dx = pos[i2 * 3], dy = pos[i2 * 3 + 1], dz = pos[i2 * 3 + 2]

            let abx = bx - ax, aby = by - ay, abz = bz - az
            let acx = dx - ax, acy = dy - ay, acz = dz - az
            let gnx = aby * acz - abz * acy
            let gny = abz * acx - abx * acz
            let gnz = abx * acy - aby * acx
            let gLen = sqrt(gnx * gnx + gny * gny + gnz * gnz)
            if gLen <= 1e-10 || !gLen.isFinite {
                degenerateTris += 1
            } else {
                let ngX = gnx / gLen, ngY = gny / gLen, ngZ = gnz / gLen
                if i0 * 3 + 2 < nrm.count && i1 * 3 + 2 < nrm.count && i2 * 3 + 2 < nrm.count {
                    let snx = nrm[i0 * 3] + nrm[i1 * 3] + nrm[i2 * 3]
                    let sny = nrm[i0 * 3 + 1] + nrm[i1 * 3 + 1] + nrm[i2 * 3 + 1]
                    let snz = nrm[i0 * 3 + 2] + nrm[i1 * 3 + 2] + nrm[i2 * 3 + 2]
                    let sLen = sqrt(snx * snx + sny * sny + snz * snz)
                    if sLen > 1e-6 {
                        let nsX = snx / sLen, nsY = sny / sLen, nsZ = snz / sLen
                        let windingDot = nsX * ngX + nsY * ngY + nsZ * ngZ
                        if windingDot < -0.15 { windingMismatchTris += 1 }
                        let tcx = (ax + bx + dx) / 3 - refCx
                        let tcy = (ay + by + dy) / 3 - refCy
                        let tcz = (az + bz + dz) / 3 - refCz
                        let rLen = sqrt(tcx * tcx + tcy * tcy + tcz * tcz)
                        if rLen > 1e-4 {
                            radialCheckedTris += 1
                            let radialDot = (tcx * nsX + tcy * nsY + tcz * nsZ) / rLen
                            if radialDot < -0.15 { inwardCentroidTris += 1 }
                        }
                    }
                }
            }

            if i0 * 2 + 1 < uvs.count && i1 * 2 + 1 < uvs.count && i2 * 2 + 1 < uvs.count {
                let u0 = uvs[i0 * 2], v0 = uvs[i0 * 2 + 1]
                let u1 = uvs[i1 * 2], v1 = uvs[i1 * 2 + 1]
                let u2 = uvs[i2 * 2], v2 = uvs[i2 * 2 + 1]
                let uvCross = (u1 - u0) * (v2 - v0) - (v1 - v0) * (u2 - u0)
                if abs(uvCross) <= 1e-8 || !uvCross.isFinite {
                    zeroAreaUvTris += 1
                } else if uvCross < 0 {
                    invertedUvTris += 1
                }
            }
        }

        let validTris = max(1, triCount - degenerateTris)
        let windingMismatchRatio = Float(windingMismatchTris) / Float(validTris)
        let inwardRatio = radialCheckedTris > 0 ? Float(inwardCentroidTris) / Float(radialCheckedTris) : 0
        // Flag reversed normals if stored normals oppose triangle winding OR if
        // the majority (>75%) of triangles point inward toward the centroid
        // (when both winding and normals were flipped together).
        let effectiveReversedNormalRatio = inwardRatio > 0.75
            ? max(windingMismatchRatio, inwardRatio) : windingMismatchRatio

        let validUvTris = max(1, triCount - zeroAreaUvTris)
        let invertedUvRatio = triCount > zeroAreaUvTris
            ? Float(invertedUvTris) / Float(validUvTris) : 0

        if !uMin[0].isFinite { uMin = [0, 0]; uMax = [0, 0] }

        return MeshFaceMetadataReport(
            faceIndex: face.faceIndex,
            vertexCount: vCount,
            triangleCount: triCount,
            degenerateTriangleCount: degenerateTris,
            boundsMin: bMin,
            boundsMax: bMax,
            uvMin: uMin,
            uvMax: uMax,
            windingMismatchTriangleCount: windingMismatchTris,
            inwardCentroidTriangleCount: inwardCentroidTris,
            reversedNormalRatio: effectiveReversedNormalRatio,
            zeroOrNaNNormalCount: zeroOrNaNNormals,
            invertedUvTriangleCount: invertedUvTris,
            zeroAreaUvTriangleCount: zeroAreaUvTris,
            invertedUvRatio: invertedUvRatio,
            nonFiniteOrExtremeUvCount: nonFiniteOrExtremeUvs
        )
    }

    /// Analyze any multi-face 3D asset (LLMesh, Sculpt, PrimVolume, or AvatarBodyMesh).
    static func analyzeAsset(
        assetId: String,
        name: String,
        sourceKind: MeshAssetSourceKind,
        lod: String,
        faces: [MeshFace],
        skin: MeshSkin? = nil,
        localId: Int64? = nil,
        objectScale: SIMD3<Float> = SIMD3<Float>(1, 1, 1),
        textures: TextureEntry? = nil,
        sculptType: Int = 0
    ) -> MeshAssetDiagnosticReport {
        // Compute global mesh centroid across all faces for outward-normal validation.
        var sumX: Float = 0, sumY: Float = 0, sumZ: Float = 0
        var totalVerts = 0
        for f in faces {
            for v in 0 ..< f.vertexCount {
                let px = f.positions[v * 3], py = f.positions[v * 3 + 1], pz = f.positions[v * 3 + 2]
                if px.isFinite && py.isFinite && pz.isFinite {
                    sumX += px; sumY += py; sumZ += pz
                    totalVerts += 1
                }
            }
        }
        let centroid: [Float]? = totalVerts > 0
            ? [sumX / Float(totalVerts), sumY / Float(totalVerts), sumZ / Float(totalVerts)] : nil

        let faceReports = faces.map { analyzeFace($0, meshCentroid: centroid) }
        let totalTriangles = faceReports.reduce(0) { $0 + $1.triangleCount }

        let hasNegativeScale = objectScale.x <= 0 || objectScale.y <= 0 || objectScale.z <= 0
        let bindDet = skin.map { determinant3x3FromMat4($0.bindShape) }
        var negInvBindJoints: [String] = []
        if let skin {
            for i in skin.jointNames.indices {
                guard i < skin.inverseBind.count else { continue }
                if determinant3x3FromMat4(skin.inverseBind[i]) < -1e-6 {
                    negInvBindJoints.append(skin.jointNames[i])
                }
            }
        }

        var negTexFaces: [Int] = []
        if let textures {
            for f in faces {
                let app = textures.face(faceIndex: Int32(f.faceIndex))
                if app.repeatU < 0 || app.repeatV < 0 {
                    negTexFaces.append(f.faceIndex)
                }
            }
        }

        var anomalies: [MeshAnomalyType] = []
        if faceReports.contains(where: { $0.hasReversedNormals }) { anomalies.append(.reversedNormals) }
        if faceReports.contains(where: { $0.zeroOrNaNNormalCount > 0 }) { anomalies.append(.degenerateNormals) }
        if faceReports.contains(where: { $0.hasInvertedUvs }) { anomalies.append(.invertedUvCoords) }
        if faceReports.contains(where: { $0.nonFiniteOrExtremeUvCount > 0 }) { anomalies.append(.outOfRangeUvs) }
        if hasNegativeScale { anomalies.append(.negativeObjectScale) }
        if let bindDet, bindDet < -1e-6 { anomalies.append(.negativeBindShapeDeterminant) }
        if !negInvBindJoints.isEmpty { anomalies.append(.negativeInverseBindDeterminant) }
        if !negTexFaces.isEmpty { anomalies.append(.negativeTextureEntryRepeats) }

        let summary: String
        if anomalies.isEmpty {
            summary = "OK · \(faces.count) face(s), \(totalVerts) verts, \(totalTriangles) tris — normals outward, UVs consistent, positive scale"
        } else {
            summary = anomalies.map { $0.label }.joined(separator: " · ")
        }

        return MeshAssetDiagnosticReport(
            assetId: assetId,
            name: name,
            sourceKind: sourceKind,
            lod: lod,
            localId: localId,
            objectScale: objectScale,
            hasNegativeObjectScale: hasNegativeScale,
            bindShapeDeterminant: bindDet,
            negativeInverseBindJoints: negInvBindJoints,
            unknownRigJoints: skin?.unknownJoints ?? [],
            sculptMirrored: (sculptType & 0x80) != 0,
            sculptInverted: (sculptType & 0x40) != 0,
            negativeTextureRepeatFaces: negTexFaces,
            totalVertices: totalVerts,
            totalTriangles: totalTriangles,
            faceReports: faceReports,
            anomalies: anomalies,
            summaryMessage: summary
        )
    }
}
