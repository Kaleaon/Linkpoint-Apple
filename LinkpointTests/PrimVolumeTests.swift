import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Mirror cycle 178 — geometry and rendering parity (Android PR #21,
/// merge 81ff505b, v2.0.0.95). The GLES shader half of the trunk
/// commit has no iOS target (iOS is Metal, and there is no Metal
/// world view yet — O116.5); these tests cover the iOS translation:
/// prim-volume path construction (circle2, circular-path offsets /
/// shear, cut-sphere caps), the flexi normal recompute, the
/// inverse-transpose normal transform, and the unknown-joint
/// skinning fallback. The Android tests mirrored are
/// `PrimVolumeTest` (circle2 / radius-offset-skew / cut-sphere),
/// `ViewerParityTest` (flex normals), and `RiggedMeshTest`
/// (unknown-joint fallback).
final class PrimVolumeTests: XCTestCase {
    private func near(_ a: Float, _ b: Float, _ tol: Float = 1e-3) {
        XCTAssertEqual(a, b, accuracy: tol)
    }

    // MARK: - PrimVolume path construction (trunk `PrimVolumeTest`)

    func testCircle2AlternatesItsPathAcrossThePrimAxis() {
        let circle = PrimVolume.build(params: PrimParams(pathCurve: 0x20)).bounds()!
        let circle2 = PrimVolume.build(params: PrimParams(pathCurve: 0x30)).bounds()!
        XCTAssertEqual(circle[0], circle2[0], accuracy: 1e-3)
        XCTAssertEqual(circle[1], circle2[1], accuracy: 1e-3)
        XCTAssertEqual(circle[3], circle2[3], accuracy: 1e-3)
        XCTAssertEqual(circle[4], circle2[4], accuracy: 1e-3)
        XCTAssertTrue(
            circle2[2] < circle[2] - 0.4 && circle2[5] > circle[5] + 0.4,
            "circle2 should alternate between opposite path offsets"
        )
    }

    func testCircularPathAppliesRadiusOffsetAndSkew() {
        let baseline = PrimVolume.build(params: PrimParams(pathCurve: 0x20, profileCurve: 0))
            .faces.first { $0.faceIndex == 1 }!
        let offset = PrimVolume.build(params: PrimParams(
            pathCurve: 0x20, profileCurve: 0, radiusOffset: 0.5
        ))
        .faces.first { $0.faceIndex == 1 }!
        let unskewedBounds = PrimVolume.build(params: PrimParams(pathCurve: 0x20, profileCurve: 0))
            .bounds()!
        let skew = PrimVolume.build(params: PrimParams(
            pathCurve: 0x20, profileCurve: 0, skew: 0.4
        )).bounds()!
        let shear = PrimVolume.build(params: PrimParams(
            pathCurve: 0x20, profileCurve: 0, shearX: 0.4, shearY: -0.3
        ))
        .faces.first { $0.faceIndex == 1 }!
        XCTAssertFalse(
            baseline.positions.elementsEqual(offset.positions),
            "radius offset should change the path radius over its length"
        )
        XCTAssertFalse(
            baseline.positions.elementsEqual(shear.positions),
            "circular-path shear should change path vertices"
        )
        near(skew[2], unskewedBounds[2] - 0.2)
        near(skew[5], unskewedBounds[5] + 0.2)
    }

    func testCutSpherePathGetsEndCaps() {
        let mesh = PrimVolume.build(params: PrimParams(
            pathCurve: 0x20, profileCurve: 5, pathBegin: 0.25, pathEnd: 0.75
        ))
        XCTAssertTrue(mesh.faces.contains { $0.faceIndex == 0 && !$0.indices.isEmpty })
        XCTAssertTrue(mesh.faces.contains { $0.faceIndex == 2 && !$0.indices.isEmpty })
    }

    func testDefaultBoxBuildsTopSideAndBottomFaces() {
        let mesh = PrimVolume.build(params: PrimParams())
        XCTAssertTrue(mesh.faces.contains { $0.faceIndex == 0 && !$0.indices.isEmpty })
        XCTAssertTrue(mesh.faces.contains { $0.faceIndex == 1 && !$0.indices.isEmpty })
        let b = mesh.bounds()!
        near(b[0], -0.5)
        near(b[3], 0.5)
        near(b[2], -0.5)
        near(b[5], 0.5)
    }

    // MARK: - PrimMesh.triangulated()

    func testTriangulatedFallsBackToVertexOrderWhenIndicesEmpty() {
        let face = MeshFace(
            faceIndex: 7,
            positions: [
                0, 0, 0, 1, 0, 0, 0, 1, 0,
                0, 0, 1, 1, 0, 1, 0, 1, 1,
            ],
            normals: [
                0, 0, 1, 0, 0, 1, 0, 0, 1,
                0, 0, -1, 0, 0, -1, 0, 0, -1,
            ],
            uvs: [
                0, 0, 1, 0, 0, 1,
                0.2, 0.3, 0.4, 0.5, 0.6, 0.7,
            ],
            indices: []
        )
        let tri = PrimMesh(faces: [face]).triangulated()
        XCTAssertEqual(tri.faces.count, 2)
        XCTAssertEqual(tri.faces[0].faceIndex, 0)
        XCTAssertEqual(tri.faces[1].faceIndex, 1)
        XCTAssertEqual(tri.faces[0].indices, [0, 1, 2])
        XCTAssertEqual(tri.faces[1].indices, [0, 1, 2])
        XCTAssertEqual(tri.faces[0].positions, [0, 0, 0, 1, 0, 0, 0, 1, 0])
        XCTAssertEqual(tri.faces[1].positions, [0, 0, 1, 1, 0, 1, 0, 1, 1])
        XCTAssertEqual(tri.faces[0].uvs, [0, 0, 1, 0, 0, 1])
        XCTAssertEqual(tri.faces[1].uvs, [0.2, 0.3, 0.4, 0.5, 0.6, 0.7])
    }

    func testTriangulatedFiltersOutOfRangeIndicesAndAssignsSequentialFaceIndices() {
        let faceA = MeshFace(
            faceIndex: 5,
            positions: [0, 0, 0, 1, 0, 0, 0, 1, 0],
            normals: [0, 0, 1, 0, 0, 1, 0, 0, 1],
            uvs: [0, 0, 1, 0, 0, 1],
            indices: [-1, 0, 1, 0, 1, 2, 0, 1, 3]
        )
        let faceB = MeshFace(
            faceIndex: 9,
            positions: [0, 0, 1, 1, 0, 1, 1, 1, 1, 0, 1, 1],
            normals: [0, 0, 1, 0, 0, 1, 0, 0, 1, 0, 0, 1],
            uvs: [0, 0, 1, 0, 1, 1, 0, 1],
            indices: [0, 1, 2, 0, 2, 3]
        )
        let tri = PrimMesh(faces: [faceA, faceB]).triangulated()
        XCTAssertEqual(tri.faces.count, 3)
        XCTAssertEqual(tri.faces.map { $0.faceIndex }, [0, 1, 2])
        for face in tri.faces {
            XCTAssertEqual(face.indices, [0, 1, 2])
            XCTAssertEqual(face.vertexCount, 3)
        }
    }

    func testTriangulatedHandlesEmptyAndTruncatedUvsWithoutCrashing() {
        let noUvsFace = MeshFace(
            faceIndex: 0,
            positions: [0, 0, 0, 1, 0, 0, 0, 1, 0],
            normals: [0, 0, 1, 0, 0, 1, 0, 0, 1],
            uvs: [],
            indices: [0, 1, 2]
        )
        let truncatedUvsFace = MeshFace(
            faceIndex: 1,
            positions: [0, 0, 1, 1, 0, 1, 1, 1, 1, 0, 1, 1],
            normals: [0, 0, 1, 0, 0, 1, 0, 0, 1, 0, 0, 1],
            uvs: [0, 0, 1, 0, 1, 1],
            indices: [0, 1, 2, 0, 2, 3]
        )
        let tri = PrimMesh(faces: [noUvsFace, truncatedUvsFace]).triangulated()
        XCTAssertEqual(tri.faces.count, 3)
        XCTAssertEqual(tri.faces.map { $0.faceIndex }, [0, 1, 2])
        XCTAssertTrue(tri.faces[0].uvs.isEmpty)
        XCTAssertEqual(tri.faces[1].uvs, [0, 0, 1, 0, 1, 1])
        XCTAssertTrue(tri.faces[2].uvs.isEmpty)
    }

    // MARK: - Flexible prims (trunk `ViewerParityTest`)

    func testFlexDeformationRecomputesNormals() {
        let face = PrimVolume.build(params: PrimParams())
            .faces.first { $0.faceIndex == 1 }!
        let flex = FlexibleParams(wind: 2.0)
        let deformed = flex.deformFace(face, timeSeconds: 1.2)
        XCTAssertFalse(
            face.normals.elementsEqual(deformed.normals),
            "flex deformation must update the lighting normals"
        )
        XCTAssertFalse(
            face.positions.elementsEqual(deformed.positions),
            "flex deformation must move vertices"
        )
        for i in 0 ..< deformed.vertexCount {
            let x = deformed.normals[i * 3]
            let y = deformed.normals[i * 3 + 1]
            let z = deformed.normals[i * 3 + 2]
            XCTAssertEqual(1, sqrt(x * x + y * y + z * z), accuracy: 1e-4)
        }
    }

    func testFlexDeformFaceKeepsSkinDataAndIndices() {
        let face = PrimVolume.build(params: PrimParams())
            .faces.first { $0.faceIndex == 1 }!
        let deformed = FlexibleParams().deformFace(face, timeSeconds: 0.5)
        XCTAssertEqual(face.faceIndex, deformed.faceIndex)
        XCTAssertEqual(face.indices, deformed.indices)
        XCTAssertEqual(face.uvs, deformed.uvs)
        XCTAssertEqual(face.vertexCount, deformed.vertexCount)
    }

    // MARK: - Skinning fallback (trunk `RiggedMeshTest`)

    func testUnknownJointFallbackRetainsItsInverseBindTransform() {
        let skin = MeshSkin(
            jointNames: ["custom_unknown_bone"],
            bindShape: MeshSkinner.translation(0.3, -0.2, 0.1),
            inverseBind: [MeshSkinner.translation(0.4, 0.1, -0.05)],
            pelvisOffset: nil
        )
        let pelvis = MeshSkinner.translation(0, 0, 1.5)
        let palette = MeshSkinner.unknownJointPaletteMatrix(
            skin: skin, pelvisMatrix: pelvis, jointIndex: 0
        )
        XCTAssertEqual(0.7, palette[12], accuracy: 1e-5)
        XCTAssertEqual(-0.1, palette[13], accuracy: 1e-5)
        XCTAssertEqual(pelvis[14] + 0.05, palette[14], accuracy: 1e-5)
    }

    // MARK: - Inverse-transpose normal transform (trunk `GlesEngineTest`)

    func testInverseTransposeNormalTransformUnderNonUniformScale() {
        // diag(2, 1, 1): the plain mat3 transform would keep the
        // normal at 45 degrees; the inverse transpose (diag 0.5, 1,
        // 1) tilts it toward +Y.
        let scale: [Float] = [
            2, 0, 0, 0,
            0, 1, 0, 0,
            0, 0, 1, 0,
            0, 0, 0, 1,
        ]
        let n = CameraVec3(x: 1, y: 1, z: 0).normalized()
        let out = GeometryNormals.transformNormal(matrix: scale, normal: n)
        XCTAssertEqual(0.4472, out.x, accuracy: 1e-3)
        XCTAssertEqual(0.8944, out.y, accuracy: 1e-3)
        XCTAssertEqual(0, out.z, accuracy: 1e-3)
    }

    func testInverseTransposeNormalTransformKeepsNormalsOutwardUnderMirror() {
        // diag(-1, 1, 1): a mirror must not flip the normal inward;
        // the determinant-sign term keeps (0, 0, 1) pointing +Z.
        let mirror: [Float] = [
            -1, 0, 0, 0,
            0, 1, 0, 0,
            0, 0, 1, 0,
            0, 0, 0, 1,
        ]
        let out = GeometryNormals.transformNormal(
            matrix: mirror, normal: CameraVec3(x: 0, y: 0, z: 1)
        )
        XCTAssertEqual(0, out.x, accuracy: 1e-5)
        XCTAssertEqual(0, out.y, accuracy: 1e-5)
        XCTAssertEqual(1, out.z, accuracy: 1e-5)
    }

    func testInverseTransposeNormalTransformIsIdentityOnIdentity() {
        let identity: [Float] = [
            1, 0, 0, 0,
            0, 1, 0, 0,
            0, 0, 1, 0,
            0, 0, 0, 1,
        ]
        let n = CameraVec3(x: 0.2, y: -0.5, z: 0.8).normalized()
        let out = GeometryNormals.transformNormal(matrix: identity, normal: n)
        XCTAssertEqual(n.x, out.x, accuracy: 1e-5)
        XCTAssertEqual(n.y, out.y, accuracy: 1e-5)
        XCTAssertEqual(n.z, out.z, accuracy: 1e-5)
    }

    func testInverseTransposeNormalTransformSubEpsilonFallsBackToPositiveZ() {
        // d6a4cc1c mirror of GlesEngineTest :165 ("transformedLength >
        // 1e-5"): a uniform 1e-3 scale shrinks the transformed normal
        // to length 1e-6 — above the old 1e-12 guard (which would
        // normalize it to (0.7071, 0.7071, 0)) but below the 1e-5
        // guard, so it must fall back to +Z.
        let tiny: [Float] = [
            1e-3, 0, 0, 0,
            0, 1e-3, 0, 0,
            0, 0, 1e-3, 0,
            0, 0, 0, 1,
        ]
        let n = CameraVec3(x: 1, y: 1, z: 0).normalized()
        let out = GeometryNormals.transformNormal(matrix: tiny, normal: n)
        XCTAssertEqual(0, out.x, accuracy: 1e-5)
        XCTAssertEqual(0, out.y, accuracy: 1e-5)
        XCTAssertEqual(1, out.z, accuracy: 1e-5)
    }
}
