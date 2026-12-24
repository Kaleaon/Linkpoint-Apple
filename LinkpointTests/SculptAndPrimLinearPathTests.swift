import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Mirror cycle 551 — Android PR #545 (merge dbd057fc, head
/// f28d38c6): sculpt seam wrapping / invert winding, and linear
/// prim taper/shear. UNVERIFIED-ON-APPLE until Xcode/Appetize runs
/// these.
final class SculptAndPrimLinearPathTests: XCTestCase {
    /// 4x2 RGB image whose left/right edge columns differ.
    private func openEdgeImage() -> SculptImage {
        var data: [UInt8] = []
        for row in 0 ..< 2 {
            for col in 0 ..< 4 {
                data += [UInt8(col * 60), UInt8(row * 200), 128]
            }
        }
        return SculptImage(width: 4, height: 2, components: 3, data: data)
    }

    func testCylinderDuplicatesSeamColumnWhenEdgesDiffer() {
        let face = Sculpt.build(image: openEdgeImage(), sculptType: 4)
        // 4 sampled columns + 1 duplicated seam column, 2 rows.
        XCTAssertEqual(face.vertexCount, 10)
        XCTAssertEqual(face.indices.count, 4 * 1 * 6)
        // Duplicated seam vertex copies first column position, u=1.
        XCTAssertEqual(face.positions[4 * 3], face.positions[0], accuracy: 1e-6)
        XCTAssertEqual(face.uvs[4 * 2], 1, accuracy: 1e-6)
        XCTAssertEqual(face.uvs[0], 0, accuracy: 1e-6)
    }

    func testCoincidentEdgesGetNoDuplicateSeamColumn() {
        var image = openEdgeImage()
        // Make last column identical to first in both rows.
        for row in 0 ..< 2 {
            let first = (row * 4) * 3
            let last = (row * 4 + 3) * 3
            for k in 0 ..< 3 {
                image.data[last + k] = image.data[first + k]
            }
        }
        let face = Sculpt.build(image: image, sculptType: 4)
        XCTAssertEqual(face.vertexCount, 8)
    }

    func testPlaneDoesNotWrap() {
        let face = Sculpt.build(image: openEdgeImage(), sculptType: 3)
        XCTAssertEqual(face.vertexCount, 8)
        XCTAssertEqual(face.indices.count, 3 * 1 * 6)
    }

    func testTorusWrapsBothAxes() {
        let face = Sculpt.build(image: openEdgeImage(), sculptType: 2)
        // +1 seam column and +1 seam row: 5 x 3.
        XCTAssertEqual(face.vertexCount, 15)
    }

    func testInvertFlipsWindingNotSampling() {
        let normal = Sculpt.build(image: openEdgeImage(), sculptType: 3)
        let inverted = Sculpt.build(image: openEdgeImage(), sculptType: 3 | 0x40)
        XCTAssertEqual(normal.positions, inverted.positions)
        XCTAssertEqual(Array(normal.indices.prefix(3)), [0, 1, 4])
        XCTAssertEqual(Array(inverted.indices.prefix(3)), [0, 4, 1])
    }

    func testMirrorNegatesXAndFlipsWinding() {
        let normal = Sculpt.build(image: openEdgeImage(), sculptType: 3)
        let mirrored = Sculpt.build(image: openEdgeImage(), sculptType: 3 | 0x80)
        XCTAssertEqual(mirrored.positions[0], -normal.positions[0], accuracy: 1e-6)
        XCTAssertEqual(Array(mirrored.indices.prefix(3)), [0, 4, 1])
        // Mirror + invert cancel: winding back to normal.
        let both = Sculpt.build(image: openEdgeImage(), sculptType: 3 | 0x80 | 0x40)
        XCTAssertEqual(Array(both.indices.prefix(3)), [0, 1, 4])
    }

    func testInvalidImageYieldsEmptyFaceInsteadOfCrashing() {
        let truncated = SculptImage(width: 4, height: 4, components: 3, data: [1, 2, 3])
        XCTAssertEqual(Sculpt.build(image: truncated, sculptType: 1).vertexCount, 0)
        let zero = SculptImage(width: 0, height: 0, components: 0, data: [])
        XCTAssertEqual(Sculpt.build(image: zero, sculptType: 1).vertexCount, 0)
    }

    func testLinearShearIsCentredOnPathMidpoint() {
        let bounds = PrimVolume.build(params: PrimParams(shearX: 0.4)).bounds()!
        // Centred shear: x extent symmetric about 0.
        XCTAssertEqual(bounds[0], -bounds[3], accuracy: 1e-3)
        XCTAssertEqual(bounds[3], 0.7, accuracy: 1e-3)
    }

    func testLinearTopSizeComposesThroughTaperCurve() {
        // pathScaleX 0.5 alone: top face half-width 0.5 * 0.5 = 0.25.
        let scaled = PrimVolume.build(params: PrimParams(pathScaleX: 0.5))
        let top = scaled.faces.first { $0.faceIndex == 0 }!
        let topHalf = (0 ..< top.vertexCount).map { abs(top.positions[$0 * 3]) }.max()!
        XCTAssertEqual(topHalf, 0.25, accuracy: 1e-3)
        // Adding taperX 0.5 multiplies again: 0.5 * 0.5 * 0.5.
        let both = PrimVolume.build(params: PrimParams(pathScaleX: 0.5, taperX: 0.5))
        let bothTop = both.faces.first { $0.faceIndex == 0 }!
        let bothHalf = (0 ..< bothTop.vertexCount).map { abs(bothTop.positions[$0 * 3]) }.max()!
        XCTAssertEqual(bothHalf, 0.125, accuracy: 1e-3)
    }

    func testSupplySculptTextureFeedsWaterPrimMeshSupplyAndWorldPrimGeometryBuilder() {
        let supply = WaterPrimMeshSupply()
        let assetId = UUID()
        let width = 8
        let height = 8
        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        for y in 0 ..< height {
            for x in 0 ..< width {
                let idx = (y * width + x) * 4
                rgba[idx] = UInt8((x * 255) / (width - 1))
                rgba[idx + 1] = UInt8((y * 255) / (height - 1))
                rgba[idx + 2] = 192
                rgba[idx + 3] = 255
            }
        }
        let textureData = PooledTextureData(
            width: width,
            height: height,
            hasAlpha: true,
            levels: [Data(rgba)],
            isPreviewMip: false,
            targetMaxDimension: 128
        )
        XCTAssertTrue(supply.supplySculptTexture(assetId: assetId, textureData: textureData, sculptType: 1))
        XCTAssertFalse(supply.hasFailed(assetId: assetId))
        let mesh = supply.peek(assetId: assetId)
        XCTAssertNotNil(mesh)
        XCTAssertEqual(mesh?.faces.count, 1)

        let prim = WorldRenderPrim(
            localId: 42,
            name: "SculptPrim",
            position: SIMD3<Float>(0, 0, 20),
            sculptAssetId: assetId,
            sculptKind: .other,
            sculptType: 1
        )
        let submeshes = WorldPrimGeometryBuilder.buildSubmeshes(for: prim, meshSupply: supply)
        XCTAssertEqual(submeshes.count, 1)
        // Sculpt type 1 wraps in X and the fixture's first/last
        // columns differ, so the seam column is duplicated:
        // (width + 1) x height vertices.
        XCTAssertEqual(submeshes[0].vertices.count, (width + 1) * height)
        XCTAssertGreaterThan(submeshes[0].indices.count, 36)
    }

    func testSupplySculptTextureMarksInvalidPayloadFailed() {
        let supply = WaterPrimMeshSupply()
        let assetId = UUID()
        let badData = PooledTextureData(
            width: 8,
            height: 8,
            hasAlpha: true,
            levels: [Data([1, 2, 3])],
            isPreviewMip: false,
            targetMaxDimension: 128
        )
        XCTAssertFalse(supply.supplySculptTexture(assetId: assetId, textureData: badData, sculptType: 1))
        XCTAssertTrue(supply.hasFailed(assetId: assetId))
        XCTAssertNil(supply.peek(assetId: assetId))
    }
}

/// Session 1870 (Android 38736071): mesh + sculpt
/// sentinel texture ids fail closed.
final class Session1870SentinelTests: XCTestCase {
    private var meshSentinels: [UUID] {
        [
            AvatarTextureSlots.nullId,
            AvatarTextureSlots.blankId,
            AvatarTextureSlots.imgInvisible,
            AvatarTextureSlots.imgTransparent,
            AvatarTextureSlots.imgDefaultAvatar,
            AvatarTextureSlots.bomHead,
            AvatarTextureSlots.bomAux3,
        ]
    }

    func test1870MeshStoreRefusesSentinelIds() {
        let store = MeshLodStore()
        let record = DecodedMeshRecord(
            lod: "high_lod", triangleCount: 1, vertexCount: 3)
        for id in meshSentinels {
            XCTAssertFalse(store.request(id: id))
            store.noteDownloaded(id: id)
            store.noteDecoded(id: id, lod: "high_lod", record: record)
            store.noteFailed(
                id: id, error: NSError(domain: "t", code: 1))
            XCTAssertNil(store.peek(id: id))
            XCTAssertNil(store.failure(id: id))
        }
        XCTAssertEqual(store.downloadCount, 0)
        XCTAssertEqual(store.decodedCount, 0)
        XCTAssertEqual(store.failedCount, 0)
        let ordinary = UUID(uuidString:
            "00000000-0000-0000-0000-000000000387")!
        XCTAssertTrue(store.request(id: ordinary))
        store.noteDecoded(id: ordinary, lod: "high_lod", record: record)
        XCTAssertEqual(store.peek(id: ordinary), record)
    }

    func test1870SculptPolicyRefusesInvisibleDefaultAndBoM() {
        for id in [AvatarTextureSlots.imgInvisible,
                   AvatarTextureSlots.imgTransparent,
                   AvatarTextureSlots.imgDefaultAvatar,
                   AvatarTextureSlots.bomHead,
                   AvatarTextureSlots.bomAux3] {
            XCTAssertTrue(SculptSentinelPolicy.isSentinelSculptId(id))
            XCTAssertFalse(SculptSentinelPolicy.mayRequest(id))
            XCTAssertFalse(SculptSentinelPolicy.mayServePeek(id))
            XCTAssertFalse(SculptSentinelPolicy.mayServeFailure(id))
        }
        // Blank is a real texture asset: fetchable sculpt.
        XCTAssertFalse(SculptSentinelPolicy.isSentinelSculptId(
            AvatarTextureSlots.blankId))
        XCTAssertTrue(SculptSentinelPolicy.mayRequest(
            AvatarTextureSlots.blankId))
        XCTAssertFalse(SculptSentinelPolicy.mayRequest(
            AvatarTextureSlots.nullId))
    }

    func test1870WaterSupplyRefusesCommonSentinels() {
        let supply = WaterPrimMeshSupply()
        for id in meshSentinels where id != AvatarTextureSlots.blankId {
            XCTAssertFalse(supply.request(assetId: id))
            supply.noteSupplied(assetId: id, mesh: PrimMesh(faces: []))
            supply.noteFailed(assetId: id)
            XCTAssertNil(supply.peek(assetId: id))
            XCTAssertNil(supply.peekTriangulated(assetId: id))
            XCTAssertNil(supply.revision(for: id))
            XCTAssertFalse(supply.hasFailed(assetId: id))
            XCTAssertFalse(supply.hasRequested(assetId: id))
        }
        XCTAssertEqual(supply.suppliedCount, 0)
        XCTAssertEqual(supply.failedCount, 0)
        XCTAssertEqual(supply.requestedCount, 0)
        // Blank stays requestable as a sculpt map.
        XCTAssertTrue(supply.request(
            assetId: AvatarTextureSlots.blankId))
    }
}

/// Session 1900 (Android 94f1341e): bulk loadedMeshes /
/// loadedSculpts snapshots fail closed for sentinel ids.
final class Session1900SnapshotSentinelTests: XCTestCase {
    func testLoadedMeshesSnapshotServesNoSentinel() {
        let store = MeshLodStore()
        let record = DecodedMeshRecord(
            lod: "high_lod", triangleCount: 1, vertexCount: 3)
        for id in [AvatarTextureSlots.nullId,
                   AvatarTextureSlots.blankId,
                   AvatarTextureSlots.imgInvisible,
                   AvatarTextureSlots.imgTransparent,
                   AvatarTextureSlots.imgDefaultAvatar,
                   AvatarTextureSlots.bomHead,
                   AvatarTextureSlots.bomAux3] {
            store.noteDecoded(id: id, lod: "high_lod", record: record)
        }
        XCTAssertTrue(store.loadedMeshes().isEmpty)
        let ordinary = UUID(uuidString:
            "00000000-0000-0000-0000-000000000387")!
        store.noteDecoded(
            id: ordinary, lod: "high_lod", record: record)
        XCTAssertEqual(
            store.loadedMeshes(),
            [MeshLodKey(assetId: ordinary, lod: "high_lod"): record])
    }

    func testLoadedSculptsSnapshotFiltersSentinelsKeepsBlank() {
        let ordinary = UUID(uuidString:
            "00000000-0000-0000-0000-000000000387")!
        let completed: [UUID: Int] = [
            AvatarTextureSlots.nullId: 1,
            AvatarTextureSlots.imgInvisible: 2,
            AvatarTextureSlots.imgTransparent: 3,
            AvatarTextureSlots.bomHead: 4,
            AvatarTextureSlots.bomAux3: 5,
            AvatarTextureSlots.blankId: 6,
            ordinary: 7,
            AvatarTextureSlots.imgDefaultAvatar: 8,
        ]
        XCTAssertEqual(
            SculptSentinelPolicy.loadedSculpts(from: completed),
            [AvatarTextureSlots.blankId: 6, ordinary: 7])
        XCTAssertFalse(SculptSentinelPolicy.mayServeInSnapshot(
            AvatarTextureSlots.nullId))
        XCTAssertTrue(SculptSentinelPolicy.mayServeInSnapshot(
            AvatarTextureSlots.blankId))
    }
}
