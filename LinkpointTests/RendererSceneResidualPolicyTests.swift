// RendererSceneResidualPolicyTests.swift — STAGED mirror cycle 448
// (iOS leg). Android 5959400e sub-chunk D residual only.
// UNVERIFIED-ON-APPLE: no Xcode here; runs at landing + Appetize.

#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif
import XCTest

final class RendererSceneResidualPolicyTests: XCTestCase {
    func testHudScaleClampSigned() {
        XCTAssertEqual(HudPickD448.clampedScaleComponent(0), 1e-4)
        XCTAssertEqual(HudPickD448.clampedScaleComponent(5e-5), 1e-4)
        XCTAssertEqual(HudPickD448.clampedScaleComponent(-5e-5), -1e-4)
        XCTAssertEqual(HudPickD448.clampedScaleComponent(2.5), 2.5)
        XCTAssertEqual(HudPickD448.clampedScaleComponent(-2.5), -2.5)
    }

    func testHudBarycentricUvAndFallback() {
        let uv = HudPickD448.barycentricUv(bu: 0, bv: 0, uv0: (0.2, 0.3),
                                           uv1: (1, 0), uv2: (0, 1), uvsValid: true)
        XCTAssertEqual(uv.u, 0.2, accuracy: 1e-6)
        XCTAssertEqual(uv.v, 0.3, accuracy: 1e-6)
        let fb = HudPickD448.barycentricUv(bu: 1.5, bv: -0.5, uv0: (9, 9),
                                           uv1: (9, 9), uv2: (9, 9), uvsValid: false)
        XCTAssertEqual(fb.u, 1)
        XCTAssertEqual(fb.v, 0)
        XCTAssertEqual(HudPickD448.depth(hudPos: Vec3D448(3.5, 0, 0),
                                         origin: Vec3D448(1, 0, 0)), 2.5)
    }

    func testLlMeshWholeTriangleValidation() {
        XCTAssertEqual(LlMeshD448.validTriangles(indices: [0, 1, 9, 0, 1, 2],
                                                 vertexCount: 4), [0, 1, 2])
        XCTAssertEqual(LlMeshD448.validTriangles(indices: [0, 9, 1, 2, 3, 0],
                                                 vertexCount: 4), [2, 3, 0])
        XCTAssertTrue(LlMeshD448.altInverseBindAccepted(validAltCount: 3, nameCount: 3))
        XCTAssertFalse(LlMeshD448.altInverseBindAccepted(validAltCount: 2, nameCount: 3))
        XCTAssertTrue(LlMeshD448.faceSkipped(vertexCount: 0))
    }

    func testLlMeshNormalDecode() {
        // u16 cannot encode exact 0 (32768 -> +1.53e-5/component,
        // length 2.6e-5 > 1e-6): mid normals normalize to the
        // diagonal; the (0,0,1) fallback is unreachable from u16.
        let mid = LlMeshD448.decodeNormal(u16x: 32768, u16y: 32768, u16z: 32768)
        XCTAssertEqual(mid.x, 0.5773503, accuracy: 1e-6)
        XCTAssertEqual(mid.z, 0.5773503, accuracy: 1e-6)
        let n = LlMeshD448.decodeNormal(u16x: 65535, u16y: 65535, u16z: 32768)
        let len = (n.x * n.x + n.y * n.y + n.z * n.z).squareRoot()
        XCTAssertEqual(len, 1, accuracy: 1e-5)
        XCTAssertFalse(LlMeshD448.encodedNormalsUsable(byteCount: 23, vertexCount: 4))
    }

    func testSceneStoreVisitedTraversal() {
        let kids: [Int64: [Int64]] = [1: [2], 2: [1, 3], 3: [2]]
        XCTAssertEqual(SceneStoreD448.collectSubtree(rootId: 1, childrenByParent: kids,
                                                     existing: [1, 2, 3]), [1, 2, 3])
        XCTAssertEqual(SceneStoreD448.orphanRemovalOrder(initialChildren: [],
                                                         childrenByParent: kids), [])
        var chain: [Int64: [Int64]] = [:]
        for i in 2 ..< 30 { chain[Int64(i)] = [Int64(i + 1)] }
        XCTAssertEqual(SceneStoreD448.orphanRemovalOrder(initialChildren: [2],
                                                         childrenByParent: chain),
                       Array(2 ... 10).map(Int64.init))
    }

    func testWorldPickerHalfExtents() {
        XCTAssertEqual(WorldPickerD448.halfExtents(isAvatar: false, isRigged: true,
                                                   scale: Vec3D448(9, 9, 9),
                                                   shearX: 0, shearY: 0, radiusOffset: 0),
                       Vec3D448(1.5, 1.5, 1.8))
        XCTAssertEqual(WorldPickerD448.halfExtents(isAvatar: true, isRigged: false,
                                                   scale: Vec3D448(0, 0, 9),
                                                   shearX: 0, shearY: 0, radiusOffset: 0),
                       Vec3D448(0.32, 0.38, 2.0))
        XCTAssertEqual(WorldPickerD448.pad(shearX: 0.01, shearY: 0, radiusOffset: 0), 0.65)
        XCTAssertEqual(WorldPickerD448.pad(shearX: 0, shearY: 0, radiusOffset: 0), 0.5)
        XCTAssertEqual(WorldPickerD448.triScale(providerSaysRigged: true,
                                                scale: Vec3D448(2, 3, 4)), Vec3D448(1, 1, 1))
    }

    func testRiggedMeshObjectGate() {
        XCTAssertTrue(RendererPickD448.isRiggedMeshObject(
            isAvatar: false, isPrim: true, isMeshSculpt: true, isBodyAttach: true,
            isAnimesh: false, decodedPresent: true, hasSkin: true, anyFaceRigged: true
        ))
        XCTAssertFalse(RendererPickD448.isRiggedMeshObject(
            isAvatar: false, isPrim: true, isMeshSculpt: true, isBodyAttach: false,
            isAnimesh: false, decodedPresent: true, hasSkin: true, anyFaceRigged: true
        ))
        XCTAssertEqual(RendererPickD448.pickTransformKind(
            hasAttachRoot: true, isHudAttach: true, ownerIsAvatar: true,
            isRigged: true, ownerTransformPresent: true
        ), "nil")
        XCTAssertEqual(RendererPickD448.pickTransformKind(
            hasAttachRoot: true, isHudAttach: false, ownerIsAvatar: true,
            isRigged: false, ownerTransformPresent: true
        ), "boneAnchored")
    }

    func testSkinPickHeightClamps() {
        XCTAssertEqual(RendererPickD448.skinPickHeight(hasSkin: true, anyFaceRigged: true,
                                                       ownerHeight: 1.9, isAnimesh: false,
                                                       objectScaleZ: 9), 1.9)
        XCTAssertEqual(RendererPickD448.skinPickHeight(hasSkin: true, anyFaceRigged: true,
                                                       ownerHeight: nil, isAnimesh: true,
                                                       objectScaleZ: 9), 3)
        XCTAssertNil(RendererPickD448.skinPickHeight(hasSkin: true, anyFaceRigged: true,
                                                     ownerHeight: nil, isAnimesh: false,
                                                     objectScaleZ: 2))
    }

    func testFaceIndexNotLoopIndex() {
        XCTAssertEqual(RendererFaceIndexD448.mediaTextureId(
            mediaIds: ["m0", "NULL", "m2"], faceIndex: 2, nullId: "NULL"
        ), "m2")
        XCTAssertNil(RendererFaceIndexD448.mediaTextureId(
            mediaIds: ["m0", "NULL"], faceIndex: 1, nullId: "NULL"
        ))
        XCTAssertEqual(RendererFaceIndexD448.bakedSlot(faceToBakedSlot: [0: "HEAD_BAKED"],
                                                       faceIndex: 7), "UPPER_BAKED")
        XCTAssertEqual(RendererFaceIndexD448.priority(hud: false,
                                                      appliedShaderPaths: ["prim_lit"]),
                       "PRIORITY_OPAQUE_WORLD")
        XCTAssertNil(RendererFaceIndexD448.priority(hud: true,
                                                    appliedShaderPaths: ["prim_blend"]))
    }

    func testHudRendererFailureVsIncomplete() {
        XCTAssertTrue(HudRendererD448.marksIncomplete(hasSculpt: false, isMeshSculpt: false,
                                                      meshFailurePresent: false,
                                                      sculptFailurePresent: false))
        XCTAssertFalse(HudRendererD448.marksIncomplete(hasSculpt: true, isMeshSculpt: true,
                                                       meshFailurePresent: true,
                                                       sculptFailurePresent: false))
        XCTAssertTrue(HudRendererD448.marksIncomplete(hasSculpt: true, isMeshSculpt: false,
                                                      meshFailurePresent: true,
                                                      sculptFailurePresent: false))
        XCTAssertEqual(HudRendererD448.appearancesCount(faceIndices: [-3, -1]), 1)
        XCTAssertEqual(HudRendererD448.appearancesCount(faceIndices: []), 0)
    }

    func testMetalSkinningNormalizeOrIdentity() {
        XCTAssertTrue(MetalSkinningD448.usesIdentity(weights: [0, 0, 0, 0]))
        XCTAssertTrue(MetalSkinningD448.usesIdentity(weights: [1e-5, 0, 0, 0]))
        XCTAssertEqual(MetalSkinningD448.normalizedWeights([0.25, 0.25, 0, 0]),
                       [0.5, 0.5, 0, 0])
        XCTAssertEqual(MetalSkinningD448.jointIndex(999, maxBones: 64), 63)
        let identity: [Float] = [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]
        XCTAssertEqual(MetalSkinningD448.skinMatrix(bones: [identity], weights: [0]),
                       identity)
    }

    func testModelsResidual() {
        XCTAssertFalse(ModelsResidualD448.canGoBack(backStackCount: 0))
        XCTAssertTrue(ModelsResidualD448.canGoForward(forwardStackCount: 1))
        XCTAssertFalse(ModelsResidualD448.recentAffectsNavigation())
    }
}
