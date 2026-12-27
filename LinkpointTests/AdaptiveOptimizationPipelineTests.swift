import Foundation
import simd
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Mirror cycle 185 — Android c6c98df0 ("feat(graphics): add
/// atmospheric aurora and god rays"), the adaptive-optimization
/// pipeline remainder (cycle 181 mirrored the aurora/god-rays half).
///
/// The trunk tests mirrored here:
/// - `AdaptiveOptimizationPipelineTest` (governor hysteresis +
///   battery saver; queue ordering / dedup / budget; background
///   prep worker; indexed-vs-flat culler agreement)
/// - `SpatialOctreeAndSceneIndexTest` (octree insert / move /
///   overflow / remove; J2K distance target; RGB565 packing + GPU
///   mip-pyramid bytes)
/// - `SharedRenderResourcePoolTest` (preview/full promotion, no
///   downgrade, top-down duplicate independence, LRU eviction,
///   trim; async visible-before-prefetch streaming + GPU drain)
///
/// Two Android tests have NO iOS mirror, deliberately:
/// - The GLES retained-draw-cache / ES3-UBO source test is an
///   OpenGL ES backend test; iOS has one renderer (Filament on
///   Metal) and no GLES backend.
/// - The "both engines and host wire the pool" source test reads
///   `ViewerHost` / `WorldRenderer` / `GlesWorldRenderer`; the iOS
///   Metal world view (O116.5) does not exist yet, so there is no
///   wiring to assert. The wiring is specified in
///   docs/MIRROR-CYCLE-185.md as a renderer-leg follow-up.
///
/// The async streaming test runs against `TestFetchSource` below,
/// which decodes synchronously in memory — it proves ordering,
/// staging, and budgeting, not J2K decoding (no iOS J2K decoder
/// exists yet).
final class AdaptiveOptimizationPipelineTests: XCTestCase {
    // MARK: - Governor

    func testGovernorStepsDownAndRecoversWithHysteresisAndBatterySaver() {
        let gov = AdaptiveFrameGovernor(
            stepDownThresholdFrames: 4, stepUpThresholdFrames: 6
        )
        XCTAssertEqual(gov.currentSnapshot.tier, .full)

        // Slow frames above the 60 FPS budget push FULL -> BALANCED.
        for _ in 0 ..< 8 {
            gov.recordFrameTimeNanos(
                28_000_000, targetFps: 60, batterySaverEnabled: false
            )
        }
        XCTAssertEqual(gov.currentSnapshot.tier, .balanced)

        // Ten more slow frames push BALANCED -> CONSERVE.
        for _ in 0 ..< 10 {
            gov.recordFrameTimeNanos(
                28_000_000, targetFps: 60, batterySaverEnabled: false
            )
        }
        XCTAssertEqual(gov.currentSnapshot.tier, .conserve)
        XCTAssertTrue(gov.currentSnapshot.preferCompactOpaqueRgb565)
        XCTAssertFalse(gov.currentSnapshot.predictivePreloadsAllowed)

        // Fast frames (< 78% of 16.67 ms) recover CONSERVE -> BALANCED.
        for _ in 0 ..< 16 {
            gov.recordFrameTimeNanos(
                8_000_000, targetFps: 60, batterySaverEnabled: false
            )
        }
        XCTAssertEqual(gov.currentSnapshot.tier, .balanced)

        // Twenty more fast frames recover BALANCED -> FULL.
        for _ in 0 ..< 20 {
            gov.recordFrameTimeNanos(
                8_000_000, targetFps: 60, batterySaverEnabled: false
            )
        }
        XCTAssertEqual(gov.currentSnapshot.tier, .full)
        XCTAssertFalse(gov.currentSnapshot.preferCompactOpaqueRgb565)

        // Battery saver forces immediate CONSERVE.
        let saver = gov.recordFrameTimeNanos(
            8_000_000, targetFps: 30, batterySaverEnabled: true
        )
        XCTAssertEqual(saver.tier, .conserve)
        XCTAssertFalse(saver.predictivePreloadsAllowed)
    }

    func testGovernorBudgetTableMatchesAndroidNumbers() {
        let gov = AdaptiveFrameGovernor()
        let full = gov.currentSnapshot
        XCTAssertEqual(full.uploadTimeBudgetNs, 4_000_000)
        XCTAssertEqual(full.maxUploadsPerFrame, 8)
        XCTAssertEqual(full.maxPreloadUploadsPerFrame, 4)
        XCTAssertEqual(full.maxUploadBytesPerFrame, 4 * 1024 * 1024)
        XCTAssertEqual(full.maxCreatePerSync, 28)
        XCTAssertEqual(full.lodScaleMultiplier, 1.0)
        XCTAssertEqual(full.maxParticles, 1536)
        XCTAssertEqual(full.particleStepDivisor, 1)
        XCTAssertEqual(full.distantDiscardBoost, 0)
    }

    // MARK: - Priority queue

    func testQueueOrdersByTierAndDistanceDedupesAndHonorsBudget() {
        let queue = PriorityTextureLoadQueue()
        let idFar = UUID()
        let idNear = UUID()
        let idSelf = UUID()
        let idOtherAv = UUID()

        queue.enqueue(
            id: idFar, priorityTier: TexturePriorityTier.worldDistant,
            distanceSq: 900, targetMaxDimension: 128
        )
        queue.enqueue(
            id: idNear, priorityTier: TexturePriorityTier.worldNear,
            distanceSq: 25, targetMaxDimension: 512
        )
        queue.enqueue(
            id: idOtherAv,
            priorityTier: TexturePriorityTier.otherAvatarOrHud,
            distanceSq: 64, targetMaxDimension: 512
        )
        queue.enqueue(
            id: idSelf, priorityTier: TexturePriorityTier.selfAvatar,
            distanceSq: 4, targetMaxDimension: 512
        )
        // Promote idFar to a higher tier and closer distance; the
        // stale entry is skipped on drain.
        queue.enqueue(
            id: idFar, priorityTier: TexturePriorityTier.worldNear,
            distanceSq: 9, targetMaxDimension: 512
        )

        XCTAssertEqual(queue.pendingCount, 4)

        var drained: [UUID] = []
        let count = queue.drainBudgeted(
            maxItems: 3,
            shouldContinue: { true },
            consumer: { req in
                drained.append(req.id)
                return true
            }
        )
        XCTAssertEqual(count, 3)
        XCTAssertEqual(drained, [idSelf, idOtherAv, idFar])
        XCTAssertEqual(queue.pendingCount, 1)

        let last = queue.pollNext()
        XCTAssertNotNil(last)
        XCTAssertEqual(last?.id, idNear)
        XCTAssertEqual(queue.pendingCount, 0)
    }

    // MARK: - Octree

    func testOctreeInsertsUpdatesAcrossOctantsQueriesFrustumHandlesOverflowAndRemoves() {
        let tree = SpatialOctree()
        tree.upsert(id: 1, center: SIMD3<Float>(128, 128, 25), radius: 1.5)
        tree.upsert(id: 2, center: SIMD3<Float>(128, 150, 25), radius: 1.5)
        tree.upsert(id: 3, center: SIMD3<Float>(128, 80, 25), radius: 1.5)
        tree.upsert(id: 4, center: SIMD3<Float>(128, 240, 25), radius: 1.5)
        tree.upsert(id: 5, center: SIMD3<Float>(5000, 5000, 5000), radius: 2)
        tree.upsert(id: 6, center: SIMD3<Float>(128, 95, 25), radius: 1.5)

        XCTAssertEqual(tree.size, 6)

        let culler = FrustumCuller.fromCamera(
            pose: CameraPose(
                eye: SIMD3<Float>(128, 120, 25),
                center: SIMD3<Float>(128, 150, 25),
                up: SIMD3<Float>(0, 0, 1),
                fovYDegrees: 60
            ),
            aspect: 1.5, near: 0.1, far: 45
        )

        var out: [Int64] = []
        var culled = 0
        tree.query(
            camera: SIMD3<Float>(128, 120, 25), maxDistanceMeters: 45,
            culler: culler, outIds: &out, onCulled: { culled += $0 }
        )
        XCTAssertTrue(out.contains(1))
        XCTAssertTrue(out.contains(2))
        XCTAssertFalse(out.contains(3))
        XCTAssertFalse(out.contains(4))
        XCTAssertFalse(out.contains(5))
        XCTAssertFalse(out.contains(6))
        XCTAssertGreaterThanOrEqual(culled, 2)

        // Move object 4 close into the frustum; the tree re-indexes.
        tree.upsert(id: 4, center: SIMD3<Float>(128, 132, 25), radius: 1.5)
        out.removeAll()
        tree.query(
            camera: SIMD3<Float>(128, 120, 25), maxDistanceMeters: 45,
            culler: culler, outIds: &out
        )
        XCTAssertTrue(out.contains(4))

        // Move the overflow object within the region and remove it.
        tree.upsert(id: 5, center: SIMD3<Float>(128, 135, 25), radius: 2)
        out.removeAll()
        tree.query(
            camera: SIMD3<Float>(128, 120, 25), maxDistanceMeters: 45,
            culler: culler, outIds: &out
        )
        XCTAssertTrue(out.contains(5))

        tree.remove(id: 5)
        XCTAssertEqual(tree.size, 5)
        out.removeAll()
        tree.query(
            camera: SIMD3<Float>(128, 120, 25), maxDistanceMeters: 45,
            culler: culler, outIds: &out
        )
        XCTAssertFalse(out.contains(5))
    }

    // MARK: - J2K distance target + RGB565 + mip bytes

    func testJ2kDistanceTargetDimensionStepsDownCleanlyAndPreservesCloseAvatars() {
        let nearAvatar = TextureDistancePolicy.recommendedTargetDimension(
            distanceMeters: 18, boundingRadiusMeters: 0.8,
            maxDimension: 512, discardBoost: 2,
            isAvatarOrAttachment: true
        )
        XCTAssertEqual(nearAvatar, 512)

        let closeProp = TextureDistancePolicy.recommendedTargetDimension(
            distanceMeters: 8, boundingRadiusMeters: 1,
            maxDimension: 512, discardBoost: 0,
            isAvatarOrAttachment: false
        )
        XCTAssertEqual(closeProp, 512)

        let midProp = TextureDistancePolicy.recommendedTargetDimension(
            distanceMeters: 30, boundingRadiusMeters: 1,
            maxDimension: 512, discardBoost: 0,
            isAvatarOrAttachment: false
        )
        XCTAssertEqual(midProp, 256)

        let farSmallUnderPressure =
            TextureDistancePolicy.recommendedTargetDimension(
                distanceMeters: 100, boundingRadiusMeters: 1,
                maxDimension: 512, discardBoost: 2,
                isAvatarOrAttachment: false
            )
        XCTAssertLessThanOrEqual(farSmallUnderPressure, 64)
    }

    func testRgb565PackingAndGpuMipPyramidByteAccountingMatchHardwareMipmaps() {
        let rgba: [UInt8] = [
            255, 0, 0, 255, // pure red -> 0xF800
            0, 255, 0, 255, // pure green -> 0x07E0
            0, 0, 255, 255, // pure blue -> 0x001F
            255, 255, 255, 255, // white -> 0xFFFF
        ]
        let packed = TexturePixelPacking.packRgb565(rgba: rgba)
        XCTAssertEqual(packed.count, 8)
        func u16(_ idx: Int) -> UInt16 {
            UInt16(packed[idx * 2])
                | (UInt16(packed[idx * 2 + 1]) << 8)
        }
        XCTAssertEqual(u16(0), 0xF800)
        XCTAssertEqual(u16(1), 0x07E0)
        XCTAssertEqual(u16(2), 0x001F)
        XCTAssertEqual(u16(3), 0xFFFF)

        // 4x4 texture with a single CPU base level still accounts
        // the full 4x4 + 2x2 + 1x1 GPU pyramid = (16+4+1)*4 = 84 bytes.
        let singleLevel = PooledTextureData(
            width: 4, height: 4, hasAlpha: false,
            levels: [Data(count: 4 * 4 * 4)],
            isPreviewMip: false, targetMaxDimension: 4
        )
        XCTAssertEqual(singleLevel.expectedGpuMipLevels(), 3)
        XCTAssertEqual(singleLevel.gpuBytes(), 84)
    }

    func testTopDownLevel0FlipsRows() {
        // 2x2 RGBA, bottom-up storage: row 0 (bottom) first.
        let bottomUp = Data([
            10, 11, 12, 13, 14, 15, 16, 17,
            20, 21, 22, 23, 24, 25, 26, 27,
        ])
        let topDown = TexturePixelPacking.topDownLevel0(
            rgba: bottomUp, width: 2, height: 2
        )
        XCTAssertEqual([UInt8](topDown), [
            20, 21, 22, 23, 24, 25, 26, 27,
            10, 11, 12, 13, 14, 15, 16, 17,
        ])
    }

    // MARK: - Pool

    private func sampleTexture(
        dim: Int, fill: UInt8, preview: Bool = false
    ) -> PooledTextureData {
        PooledTextureData(
            width: dim, height: dim, hasAlpha: false,
            levels: [Data(repeating: fill, count: dim * dim * 4)],
            isPreviewMip: preview, targetMaxDimension: dim
        )
    }

    private func sampleTriangleFace(faceIndex: Int = 0) -> MeshFace {
        MeshFace(
            faceIndex: faceIndex,
            positions: [0, 0, 0, 1, 0, 0, 0, 1, 0],
            normals: [0, 0, 1, 0, 0, 1, 0, 0, 1],
            uvs: [0, 0, 1, 0, 0, 1],
            indices: [0, 1, 2],
            skinWeights: [1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0],
            skinJoints: [0, 0, 0, 0, 1, 0, 0, 0, 2, 0, 0, 0]
        )
    }

    func testTexturePoolProtectsFullResFromPreviewDowngradeAndDuplicatesTopDownSlab() {
        let pool = SharedRenderResourcePool(
            maxTexturePoolBytes: 256 * 1024,
            maxGeometryPoolBytes: 256 * 1024
        )
        let id = UUID(uuidString: "AAAAAAAA-AAAA-AAAA-AAAA-AAAAAAAAAAAA")!

        XCTAssertNil(pool.getTexture(id: id))
        XCTAssertEqual(pool.textureMisses, 1)

        let preview = sampleTexture(dim: 8, fill: 0x11, preview: true)
        pool.putTexture(id: id, data: preview)
        let gotPreview = pool.getTexture(id: id)
        XCTAssertNotNil(gotPreview)
        XCTAssertEqual(gotPreview?.data, preview)
        XCTAssertTrue(gotPreview?.data.isPreviewMip == true)
        XCTAssertEqual(pool.textureHits, 1)

        // Full-res replaces the preview mip in place.
        let full = sampleTexture(dim: 32, fill: 0x22, preview: false)
        pool.putTexture(id: id, data: full)
        let gotFull = pool.getTexture(id: id)
        XCTAssertNotNil(gotFull)
        XCTAssertEqual(gotFull?.data, full)
        XCTAssertFalse(gotFull?.data.isPreviewMip == true)

        // A subsequent preview mip must NEVER downgrade full-res.
        pool.putTexture(
            id: id, data: sampleTexture(dim: 4, fill: 0x33, preview: true)
        )
        XCTAssertEqual(pool.getTexture(id: id)?.data, full)

        // Attach a top-down slab (simulating the Metal upload) and
        // confirm duplicated copies stay independent.
        let topDown = Data(full.levels[0])
        pool.attachMetalTopDownLevel0(
            id: id, expectedData: full, slab: topDown
        )

        let dup1 = pool.getTexture(id: id)?.duplicateMetalTopDownLevel0()
        let dup2 = pool.getTexture(id: id)?.duplicateMetalTopDownLevel0()
        XCTAssertNotNil(dup1)
        XCTAssertNotNil(dup2)
        XCTAssertEqual(dup1?.count, full.levels[0].count)
        var consumed = dup1
        consumed?.removeAll() // Simulate Metal consuming dup1.
        XCTAssertEqual(dup2?.count, full.levels[0].count)
    }

    func testTexturePoolEvictsLeastRecentlyUsedAndHonorsTrimMemory() {
        // Each 16x16 RGBA texture = 1024 pixel bytes + 128 overhead
        // = 1152 bytes.
        let pool = SharedRenderResourcePool(
            maxTexturePoolBytes: 2500,
            maxGeometryPoolBytes: 64 * 1024
        )
        let idA = UUID(uuidString: "00000001-0000-0000-0000-000000000001")!
        let idB = UUID(uuidString: "00000002-0000-0000-0000-000000000002")!
        let idC = UUID(uuidString: "00000003-0000-0000-0000-000000000003")!

        pool.putTexture(id: idA, data: sampleTexture(dim: 16, fill: 1))
        pool.putTexture(id: idB, data: sampleTexture(dim: 16, fill: 2))
        // Touch idA so idB becomes the least recently used entry.
        XCTAssertNotNil(pool.getTexture(id: idA))

        pool.putTexture(id: idC, data: sampleTexture(dim: 16, fill: 3))
        XCTAssertLessThanOrEqual(pool.texturePoolBytes, 2500)
        XCTAssertNotNil(pool.peekTexture(id: idA),
                        "Recently used idA must remain cached")
        XCTAssertNil(pool.peekTexture(id: idB),
                     "Least recently used idB must be evicted")
        XCTAssertNotNil(pool.peekTexture(id: idC),
                        "Newly inserted idC must be cached")

        // Gentle trim targets 50% of budget (1250 bytes -> retains
        // 1 texture).
        pool.trimMemory(aggressive: false)
        XCTAssertLessThanOrEqual(pool.texturePoolBytes, 1250)
        XCTAssertEqual(pool.textureCount, 1)

        // Aggressive trim empties all pools cleanly.
        pool.trimMemory(aggressive: true)
        XCTAssertEqual(pool.textureCount, 0)
        XCTAssertEqual(pool.texturePoolBytes, 0)
    }

    func testGeometryPoolReusesTessellationAndPackedSlabsAcrossBackendSwaps() {
        let pool = SharedRenderResourcePool(
            maxTexturePoolBytes: 1024 * 1024,
            maxGeometryPoolBytes: 1024 * 1024
        )
        let params = PrimParams()
        let key = SharedGeometryKey.prim(params: params, mirrorMask: 0)

        // 1. First build tessellates once and attaches packed Metal
        //    vertex/index slabs.
        var buildInvocations = 0
        let faces = pool.getOrPutFaces(key: key) {
            buildInvocations += 1
            return [sampleTriangleFace()]
        }!
        XCTAssertEqual(buildInvocations, 1)
        let metalPacked = faces.map { face in
            PackedMetalMeshFace(
                faceIndex: face.faceIndex,
                vertexCount: face.vertexCount,
                indexCount: face.indices.count,
                isGpuSkinned: false,
                useUint32Indices: false,
                vertexData: Data(count: face.vertexCount * 28),
                skinData: nil,
                indexData: Data(count: face.indices.count * 2),
                boundsCenter: SIMD3<Float>(0, 0, 0),
                boundsHalfExtents: SIMD3<Float>(0.5, 0.5, 0.5)
            )
        }
        XCTAssertFalse(metalPacked.isEmpty)
        pool.attachMetalPacked(key: key, faces: faces, packed: metalPacked)

        // 2. A later lookup reuses the CPU faces and both packed
        //    sets without rebuilding.
        let entryAgain = pool.getGeometry(key: key)
        XCTAssertNotNil(entryAgain)
        XCTAssertEqual(entryAgain?.faces.count, faces.count)
        XCTAssertEqual(entryAgain?.faces.first?.faceIndex,
                       faces.first?.faceIndex)
        XCTAssertNotNil(entryAgain?.currentMetalPacked())
        pool.recordPackedHit()
        XCTAssertEqual(
            pool.getGeometry(key: key)?.currentMetalPacked()?.count,
            metalPacked.count
        )
        pool.recordPackedHit()

        // Trying getOrPutFaces again never re-invokes the builder.
        pool.getOrPutFaces(key: key) {
            buildInvocations += 1
            XCTFail("Should not rebuild cached geometry")
            return nil
        }
        XCTAssertEqual(buildInvocations, 1)
        XCTAssertEqual(pool.stats().packedHits, 2)

        // A rigged attachment key also retains packed Metal buffers.
        let riggedKey = SharedGeometryKey.riggedMesh(
            assetId: UUID(), lod: "high_lod", maxBoneIndex: 31
        )
        let riggedFace = sampleTriangleFace()
        let riggedPacked = [PackedMetalMeshFace(
            faceIndex: riggedFace.faceIndex,
            vertexCount: riggedFace.vertexCount,
            indexCount: riggedFace.indices.count,
            isGpuSkinned: true,
            useUint32Indices: false,
            vertexData: Data(count: riggedFace.vertexCount * 28),
            skinData: Data(count: riggedFace.vertexCount * 8),
            indexData: Data(count: riggedFace.indices.count * 2),
            boundsCenter: SIMD3<Float>(0, 0, 0),
            boundsHalfExtents: SIMD3<Float>(0.5, 0.5, 0.5)
        )]
        pool.attachMetalPacked(
            key: riggedKey, faces: [riggedFace], packed: riggedPacked
        )
        let retrievedRigged = pool.getGeometry(key: riggedKey)?
            .currentMetalPacked()
        XCTAssertNotNil(retrievedRigged)
        XCTAssertTrue(retrievedRigged?.single?.isGpuSkinned == true)

        pool.clear()
        XCTAssertEqual(pool.geometryCount, 0)
        XCTAssertEqual(pool.geometryPoolBytes, 0)
    }

    // MARK: - Culler (flat vs indexed)

    private func cullerTestIndex() -> SceneStore {
        let index = SceneStore()
        let identity = simd_quatf(angle: 0, axis: SIMD3<Float>(0, 0, 1))
        index.upsert(SceneCullObject(
            localId: 10, fullId: UUID(), isAvatar: true, parentId: nil,
            attachmentPoint: nil, isHud: false,
            position: SIMD3<Float>(128, 128, 25), rotation: identity,
            scale: SIMD3<Float>(0.45, 0.6, 1.8), sculptKind: .prim
        ))
        index.upsert(SceneCullObject(
            localId: 11, fullId: UUID(), isAvatar: false, parentId: 10,
            attachmentPoint: 1, isHud: true,
            position: SIMD3<Float>(0, 0, 0), rotation: identity,
            scale: SIMD3<Float>(0.2, 0.2, 0.2), sculptKind: .prim
        ))
        index.upsert(SceneCullObject(
            localId: 12, fullId: UUID(), isAvatar: false, parentId: 10,
            attachmentPoint: 5, isHud: false,
            position: SIMD3<Float>(0, 0, 0), rotation: identity,
            scale: SIMD3<Float>(0.4, 0.4, 0.5), sculptKind: .prim
        ))
        index.upsert(SceneCullObject(
            localId: 20, fullId: UUID(), isAvatar: false, parentId: nil,
            attachmentPoint: nil, isHud: false,
            position: SIMD3<Float>(128, 136, 25), rotation: identity,
            scale: SIMD3<Float>(2, 2, 2), sculptKind: .prim
        ))
        index.upsert(SceneCullObject(
            localId: 21, fullId: UUID(), isAvatar: false, parentId: nil,
            attachmentPoint: nil, isHud: false,
            position: SIMD3<Float>(128, 90, 25), rotation: identity,
            scale: SIMD3<Float>(2, 2, 2), sculptKind: .prim
        ))
        return index
    }

    func testIndexedSceneCullerMatchesFlatCollectCandidates() {
        let index = cullerTestIndex()
        let camera = SIMD3<Float>(128, 120, 25)
        let culler = FrustumCuller.fromCamera(
            pose: CameraPose(
                eye: camera,
                center: SIMD3<Float>(128, 140, 25),
                up: SIMD3<Float>(0, 0, 1),
                fovYDegrees: 60
            ),
            aspect: 1.5, near: 0.1, far: 64
        )
        let filter = SceneCullFilter.allowAll
        let all = [10, 11, 12, 20, 21].compactMap { index.object(localId: $0) }

        let flat = SharedSceneCuller.collectCandidates(
            objects: all, index: index, camera: camera,
            drawDistanceMeters: 64, culler: culler, filter: filter,
            selfLocalId: 10, isMouselook: false,
            waterHiddenLocalIds: [], isJellyDolled: { _ in false }
        )
        let indexed = SharedSceneCuller.collectCandidates(
            index: index, camera: camera, drawDistanceMeters: 64,
            culler: culler, filter: filter, selfLocalId: 10,
            isMouselook: false, waterHiddenLocalIds: [],
            isJellyDolled: { _ in false }
        )

        // Same candidates (order between equal (tier, distSq) ties is
        // the sort's, so compare as sets), same counts. Expected:
        // self avatar 10 + chest attachment 12 + near prim 20; the
        // HUD 11 is skipped, the behind prim 21 is frustum-culled.
        XCTAssertEqual(
            flat.candidates.map { $0.object.localId }.sorted(),
            indexed.candidates.map { $0.object.localId }.sorted()
        )
        XCTAssertEqual(
            flat.candidates.map { $0.object.localId }.sorted(),
            [10, 12, 20]
        )
        XCTAssertEqual(flat.avatarsCount, indexed.avatarsCount)
        XCTAssertEqual(flat.attachmentsCount, indexed.attachmentsCount)
        XCTAssertEqual(flat.avatarsCount, 1)
        XCTAssertEqual(flat.attachmentsCount, 1)
    }

    private func makeCullObject(
        localId: Int64,
        isAvatar: Bool = false,
        parentId: Int64? = nil,
        attachmentPoint: Int? = nil,
        isHud: Bool = false,
        position: SIMD3<Float> = SIMD3<Float>(128, 128, 25),
        scale: SIMD3<Float> = SIMD3<Float>(1, 1, 1)
    ) -> SceneCullObject {
        let identity = simd_quatf(angle: 0, axis: SIMD3<Float>(0, 0, 1))
        return SceneCullObject(
            localId: localId, fullId: UUID(), isAvatar: isAvatar,
            parentId: parentId, attachmentPoint: attachmentPoint,
            isHud: isHud, position: position, rotation: identity,
            scale: scale, sculptKind: .prim
        )
    }

    func testOctreeIndexSecondaryIndexesHandleOutOfOrderAndLinkedAttachments() {
        let index = SceneStore()

        // Insert linked child first, then attachment root, then HUD root + child,
        // and finally the owning avatar.
        let linkedChild = makeCullObject(
            localId: 103, parentId: 102, attachmentPoint: nil, isHud: false
        )
        let attachRoot = makeCullObject(
            localId: 102, parentId: 100, attachmentPoint: 5, isHud: false
        )
        let hudChild = makeCullObject(
            localId: 105, parentId: 104, attachmentPoint: nil, isHud: false
        )
        let hudRoot = makeCullObject(
            localId: 104, parentId: 100, attachmentPoint: 31, isHud: true
        )
        let avatar = makeCullObject(
            localId: 100, isAvatar: true,
            position: SIMD3<Float>(128, 128, 25)
        )
        let worldPrim = makeCullObject(
            localId: 200, position: SIMD3<Float>(128, 134, 25)
        )

        index.upsert(linkedChild)
        index.upsert(attachRoot)
        index.upsert(hudChild)
        index.upsert(hudRoot)
        index.upsert(avatar)
        index.upsert(worldPrim)

        XCTAssertEqual(index.avatars().map { $0.localId }, [100])
        XCTAssertEqual(
            index.bodyAttachments(of: 100).map { $0.localId }.sorted(),
            [102, 103]
        )
        XCTAssertTrue(index.bodyAttachments(of: 999).isEmpty)

        let all = [linkedChild, attachRoot, hudChild, hudRoot, avatar, worldPrim]
        let camera = SIMD3<Float>(128, 120, 25)
        let flat = SharedSceneCuller.collectCandidates(
            objects: all, index: index, camera: camera,
            drawDistanceMeters: 64, culler: nil, filter: .allowAll,
            selfLocalId: 100, isMouselook: false,
            waterHiddenLocalIds: [], isJellyDolled: { _ in false }
        )
        let indexed = SharedSceneCuller.collectCandidates(
            index: index, camera: camera, drawDistanceMeters: 64,
            culler: nil, filter: .allowAll, selfLocalId: 100,
            isMouselook: false, waterHiddenLocalIds: [],
            isJellyDolled: { _ in false }
        )

        XCTAssertEqual(
            flat.candidates.map { $0.object.localId }.sorted(),
            indexed.candidates.map { $0.object.localId }.sorted()
        )
        XCTAssertEqual(
            indexed.candidates.map { $0.object.localId }.sorted(),
            [100, 102, 103, 200]
        )
        XCTAssertEqual(flat.avatarsCount, indexed.avatarsCount)
        XCTAssertEqual(flat.attachmentsCount, indexed.attachmentsCount)
        XCTAssertEqual(flat.culledCount, indexed.culledCount)
        XCTAssertEqual(flat.culledAvatarIds, indexed.culledAvatarIds)
    }

    func testOctreeIndexSecondaryIndexesHandleReparentingFlagTogglesRemoveAndClear() {
        let index = SceneStore()
        let av1 = makeCullObject(localId: 1, isAvatar: true)
        let av2 = makeCullObject(localId: 2, isAvatar: true)
        let attRoot = makeCullObject(
            localId: 10, parentId: 1, attachmentPoint: 5, isHud: false
        )
        let attChild = makeCullObject(
            localId: 11, parentId: 10, attachmentPoint: nil, isHud: false
        )

        index.upsert(av1)
        index.upsert(av2)
        index.upsert(attRoot)
        index.upsert(attChild)

        XCTAssertEqual(index.avatars().map { $0.localId }.sorted(), [1, 2])
        XCTAssertEqual(
            index.bodyAttachments(of: 1).map { $0.localId }.sorted(),
            [10, 11]
        )
        XCTAssertTrue(index.bodyAttachments(of: 2).isEmpty)

        // Re-parent attachment root from avatar 1 to avatar 2.
        index.upsert(makeCullObject(
            localId: 10, parentId: 2, attachmentPoint: 5, isHud: false
        ))
        XCTAssertTrue(index.bodyAttachments(of: 1).isEmpty)
        XCTAssertEqual(
            index.bodyAttachments(of: 2).map { $0.localId }.sorted(),
            [10, 11]
        )

        // Toggle isHud true -> excludes root and its linked child.
        index.upsert(makeCullObject(
            localId: 10, parentId: 2, attachmentPoint: 31, isHud: true
        ))
        XCTAssertTrue(index.bodyAttachments(of: 2).isEmpty)

        // Toggle isHud back to false -> restores root and linked child.
        index.upsert(makeCullObject(
            localId: 10, parentId: 2, attachmentPoint: 5, isHud: false
        ))
        XCTAssertEqual(
            index.bodyAttachments(of: 2).map { $0.localId }.sorted(),
            [10, 11]
        )

        // Toggle isAvatar false -> true on object 10, then back to attachment.
        index.upsert(makeCullObject(
            localId: 10, isAvatar: true, parentId: nil, attachmentPoint: nil,
            isHud: false
        ))
        XCTAssertEqual(index.avatars().map { $0.localId }.sorted(), [1, 2, 10])
        XCTAssertTrue(index.bodyAttachments(of: 2).isEmpty)

        index.upsert(makeCullObject(
            localId: 10, isAvatar: false, parentId: 2, attachmentPoint: 5,
            isHud: false
        ))
        XCTAssertEqual(index.avatars().map { $0.localId }.sorted(), [1, 2])
        XCTAssertEqual(
            index.bodyAttachments(of: 2).map { $0.localId }.sorted(),
            [10, 11]
        )

        // Remove linked child, then root, then avatar, then non-existent id.
        index.remove(localId: 11)
        XCTAssertEqual(index.bodyAttachments(of: 2).map { $0.localId }, [10])

        index.remove(localId: 10)
        XCTAssertTrue(index.bodyAttachments(of: 2).isEmpty)

        index.remove(localId: 1)
        XCTAssertEqual(index.avatars().map { $0.localId }, [2])

        let versionBeforeNoOpRemove = index.version
        index.remove(localId: 9999)
        XCTAssertEqual(index.version, versionBeforeNoOpRemove)

        // Clear resets both secondary indexes and increments version.
        let versionBeforeClear = index.version
        index.clear()
        XCTAssertEqual(index.objectCount, 0)
        XCTAssertTrue(index.avatars().isEmpty)
        XCTAssertTrue(index.bodyAttachments(of: 2).isEmpty)
        XCTAssertGreaterThan(index.version, versionBeforeClear)
    }

    func testOctreeIndexPass1ScalesWithAvatarsAndAttachmentsNotWorldSize() {
        let avatarCount = 100
        let smallWorldCount = 200
        let denseWorldCount = 10_000

        func buildScene(worldCount: Int) -> (SceneStore, [SceneCullObject]) {
            let index = SceneStore()
            var all: [SceneCullObject] = []
            all.reserveCapacity(avatarCount * 3 + worldCount)
            var nextId: Int64 = 1

            for i in 0 ..< avatarCount {
                let avId = nextId; nextId += 1
                let rootId = nextId; nextId += 1
                let childId = nextId; nextId += 1
                let x = Float(110 + (i % 10) * 4)
                let y = Float(125 + (i / 10) * 4)
                let av = makeCullObject(
                    localId: avId, isAvatar: true,
                    position: SIMD3<Float>(x, y, 25)
                )
                let root = makeCullObject(
                    localId: rootId, parentId: avId,
                    attachmentPoint: 5, isHud: false
                )
                let child = makeCullObject(
                    localId: childId, parentId: rootId,
                    attachmentPoint: nil, isHud: false
                )
                index.upsert(av)
                index.upsert(root)
                index.upsert(child)
                all.append(av)
                all.append(root)
                all.append(child)
            }

            for j in 0 ..< worldCount {
                let primId = nextId; nextId += 1
                let x = Float((j % 100) * 2)
                let y = Float(((j / 100) % 100) * 2)
                let prim = makeCullObject(
                    localId: primId,
                    position: SIMD3<Float>(x, y, 25)
                )
                index.upsert(prim)
                all.append(prim)
            }
            return (index, all)
        }

        let (smallIndex, _) = buildScene(worldCount: smallWorldCount)
        let (denseIndex, denseAll) = buildScene(worldCount: denseWorldCount)

        // Verify exact parity on the dense 10,300-object scene.
        let camera = SIMD3<Float>(128, 120, 25)
        let flat = SharedSceneCuller.collectCandidates(
            objects: denseAll, index: denseIndex, camera: camera,
            drawDistanceMeters: 64, culler: nil, filter: .allowAll,
            selfLocalId: 1, isMouselook: false,
            waterHiddenLocalIds: [], isJellyDolled: { _ in false }
        )
        let indexed = SharedSceneCuller.collectCandidates(
            index: denseIndex, camera: camera, drawDistanceMeters: 64,
            culler: nil, filter: .allowAll, selfLocalId: 1,
            isMouselook: false, waterHiddenLocalIds: [],
            isJellyDolled: { _ in false }
        )

        XCTAssertEqual(indexed.avatarsCount, avatarCount)
        XCTAssertEqual(indexed.attachmentsCount, avatarCount * 2)
        XCTAssertEqual(flat.avatarsCount, indexed.avatarsCount)
        XCTAssertEqual(flat.attachmentsCount, indexed.attachmentsCount)
        XCTAssertEqual(flat.culledCount, indexed.culledCount)
        XCTAssertEqual(flat.culledAvatarIds, indexed.culledAvatarIds)
        XCTAssertEqual(
            flat.candidates.map { $0.object.localId }.sorted(),
            indexed.candidates.map { $0.object.localId }.sorted()
        )

        // Measure Pass 1 (avatars() + bodyAttachments(of:) per avatar) across
        // 20 iterations on both the 500-object and 10,300-object scenes.
        // With O(A + K_att) secondary indexes, adding 50x more world prims
        // does not increase Pass 1 work.
        let iterations = 20

        func measurePass1(_ index: SceneStore) -> (TimeInterval, Int) {
            let start = ProcessInfo.processInfo.systemUptime
            var totalAttachments = 0
            for _ in 0 ..< iterations {
                for av in index.avatars() {
                    totalAttachments += index.bodyAttachments(of: av.localId).count
                }
            }
            return (ProcessInfo.processInfo.systemUptime - start, totalAttachments)
        }

        // Warmup
        _ = measurePass1(smallIndex)
        _ = measurePass1(denseIndex)

        let (smallDuration, smallAttTotal) = measurePass1(smallIndex)
        let (denseDuration, denseAttTotal) = measurePass1(denseIndex)

        XCTAssertEqual(smallAttTotal, iterations * avatarCount * 2)
        XCTAssertEqual(denseAttTotal, iterations * avatarCount * 2)
        // A 20x larger total scene (10,300 vs 500 objects) would take ~20x
        // longer under the O(A * N) scan; with secondary indexes both stay
        // nearly identical (generous 6x / 50ms ceiling to avoid CI jitter).
        XCTAssertLessThan(
            denseDuration, max(smallDuration * 6.0, 0.05),
            "Dense Pass 1 (\(denseDuration)s) scaled unexpectedly vs small Pass 1 (\(smallDuration)s)"
        )
    }

    // MARK: - Background prep worker

    func testBackgroundFramePrepWorkerPreparesOffThreadCandidatesAndInvalidatesCleanly() {
        let index = SceneStore()
        let identity = simd_quatf(angle: 0, axis: SIMD3<Float>(0, 0, 1))
        index.upsert(SceneCullObject(
            localId: 1, fullId: UUID(), isAvatar: false, parentId: nil,
            attachmentPoint: nil, isHud: false,
            position: SIMD3<Float>(128, 130, 25), rotation: identity,
            scale: SIMD3<Float>(1, 1, 1), sculptKind: .prim
        ))
        let worker = BackgroundFramePrepWorker()
        defer { worker.shutdown() }

        let camera = SIMD3<Float>(128, 120, 25)
        let filter = SceneCullFilter.allowAll
        let culler = FrustumCuller.fromCamera(
            pose: CameraPose(
                eye: camera,
                center: SIMD3<Float>(128, 140, 25),
                up: SIMD3<Float>(0, 0, 1),
                fovYDegrees: 60
            ),
            aspect: 1.5, near: 0.1, far: 64
        )
        worker.schedule(
            index: index, camera: camera, drawDistanceMeters: 64,
            culler: culler, filter: filter, selfLocalId: nil,
            isMouselook: false, waterHiddenLocalIds: [],
            isJellyDolledSnapshot: []
        )

        var consumed: SceneCullingResult?
        let deadline = Date().addingTimeInterval(3)
        while consumed == nil && Date() < deadline {
            consumed = worker.consumeIfFresh(
                sceneVersion: index.version, camera: camera,
                drawDistanceMeters: 64, isMouselook: false,
                filter: filter, selfLocalId: nil
            )
            if consumed == nil {
                Thread.sleep(forTimeInterval: 0.01)
            }
        }
        XCTAssertNotNil(consumed,
                        "Expected background prep worker to finish within timeout")
        XCTAssertEqual(consumed?.candidates.map { $0.object.localId }, [1])

        // A subsequent consume without reschedule returns nil.
        XCTAssertNil(worker.consumeIfFresh(
            sceneVersion: index.version, camera: camera,
            drawDistanceMeters: 64, isMouselook: false,
            filter: filter, selfLocalId: nil
        ))
    }

    // MARK: - Local light budgeter

    private struct TestLight {
        let id: Int64
        let position: SIMD3<Float>
        let radius: Float
        let intensity: Float
    }

    func testLocalLightBudgeterSelectsNearestBrightestWithinRange() {
        let lights = [
            TestLight(id: 1, position: SIMD3<Float>(10, 0, 0),
                      radius: 5, intensity: 1.0),
            TestLight(id: 2, position: SIMD3<Float>(5, 0, 0),
                      radius: 2, intensity: 2.0),
            TestLight(id: 3, position: SIMD3<Float>(50, 0, 0),
                      radius: 10, intensity: 1.0),
            TestLight(id: 4, position: SIMD3<Float>(3, 0, 0),
                      radius: 0.01, intensity: 5.0),
            TestLight(id: 5, position: SIMD3<Float>(200, 0, 0),
                      radius: 5, intensity: 1.0),
        ]
        // Light 4 is skipped (radius <= 0.05); light 5 is out of
        // range (200 m > 64 + 5); light 2 scores best
        // ((25 - 2) / 2 = 11.5), then light 1 ((100 - 12.5) / 1).
        let top = LocalLightBudgeter.selectTopLights(
            candidates: lights, cameraPos: SIMD3<Float>(0, 0, 0),
            maxLights: 2, maxRangeMeters: 64,
            idOf: { $0.id }, posOf: { $0.position },
            radiusOf: { $0.radius }, intensityOf: { $0.intensity }
        )
        XCTAssertEqual(top.map { $0.id }, [2, 1])
    }

    // MARK: - Async texture streaming

    /// In-memory fetch source for the streaming test: `observe*`
    /// calls RECORD their callbacks instead of decoding inline, and
    /// the test fires them explicitly with `fireAll()`. A real
    /// decoder completes asynchronously, never inside `pump` — this
    /// keeps the dispatch-order assertions deterministic. The test
    /// proves ordering / staging / budgeting, not J2K decode.
    private final class TestFetchSource: TextureFetchSource {
        var maxDimension = 128
        var full: [UUID: PooledTextureData] = [:]
        var mips: [UUID: PooledTextureData] = [:]
        private var pendingFull: [(UUID, (PooledTextureData) -> Void)] = []
        private var pendingMip: [(UUID, (PooledTextureData) -> Void)] = []

        func peek(id: UUID) -> PooledTextureData? { nil }
        func peekMip(id: UUID) -> PooledTextureData? { nil }
        func hasAny(id: UUID) -> Bool { false }
        func release(id: UUID) {}
        func releaseMip(id: UUID) {}

        func observeFullAsync(
            id: UUID, targetMaxDimension: Int, highPriority: Bool,
            onReady: @escaping (PooledTextureData) -> Void,
            onFailed: @escaping () -> Void
        ) -> Bool {
            guard full[id] != nil else {
                onFailed()
                return false
            }
            pendingFull.append((id, onReady))
            return true
        }

        func observeMipAsync(
            id: UUID, targetMaxDimension: Int,
            onReady: @escaping (PooledTextureData) -> Void,
            onFailed: @escaping () -> Void
        ) -> Bool {
            guard mips[id] != nil else {
                onFailed()
                return false
            }
            pendingMip.append((id, onReady))
            return true
        }

        /// Fire all recorded decodes in dispatch order (mips before
        /// their full decode for the same id, as recorded).
        func fireAll() {
            let mipsToFire = pendingMip
            let fullToFire = pendingFull
            pendingMip.removeAll()
            pendingFull.removeAll()
            for (id, callback) in mipsToFire {
                if let data = mips[id] { callback(data) }
            }
            for (id, callback) in fullToFire {
                if let data = full[id] { callback(data) }
            }
        }
    }

    private func testTextureData(
        dim: Int, preview: Bool
    ) -> PooledTextureData {
        PooledTextureData(
            width: dim, height: dim, hasAlpha: false,
            levels: [Data(count: dim * dim * 4)],
            isPreviewMip: preview, targetMaxDimension: dim
        )
    }

    func testAsyncTextureStreamingPrioritizesVisibleTexturesAheadOfPrefetchesAndStagesTopDownSlab() {
        let fetcher = TestFetchSource()
        let prefetchId = UUID(uuidString: "11111111-0000-0000-0000-000000000001")!
        let worldNearId = UUID(uuidString: "22222222-0000-0000-0000-000000000002")!
        let selfAvatarId = UUID(uuidString: "33333333-0000-0000-0000-000000000003")!
        fetcher.full[selfAvatarId] = testTextureData(dim: 128, preview: false)
        fetcher.mips[selfAvatarId] = testTextureData(dim: 32, preview: true)
        fetcher.full[worldNearId] = testTextureData(dim: 64, preview: false)
        fetcher.mips[prefetchId] = testTextureData(dim: 32, preview: true)

        let pool = SharedRenderResourcePool(
            maxTexturePoolBytes: 4 * 1024 * 1024,
            maxGeometryPoolBytes: 1024 * 1024
        )
        defer { pool.shutdown() }

        // Enqueue the outer-frustum prefetch first, then near world,
        // then the self avatar.
        XCTAssertTrue(pool.prefetchTextureMipAsync(
            fetcher: fetcher, id: prefetchId, targetMaxDimension: 32,
            prepareTopDownSlab: true
        ))
        XCTAssertNil(pool.requestTextureAsync(
            fetcher: fetcher, id: worldNearId,
            priorityTier: TexturePriorityTier.worldNear, distanceSq: 25,
            targetMaxDimension: 64, highPriority: false,
            prepareTopDownSlab: true
        ))
        XCTAssertNil(pool.requestTextureAsync(
            fetcher: fetcher, id: selfAvatarId,
            priorityTier: TexturePriorityTier.selfAvatar, distanceSq: 1,
            targetMaxDimension: 128, highPriority: true,
            prepareTopDownSlab: true
        ))
        XCTAssertGreaterThanOrEqual(pool.stats().streamingQueued, 3)

        // Dispatch step 1: cap maxDispatches = 1 to verify strict
        // priority ordering (self avatar wins).
        XCTAssertEqual(
            pool.pumpAsyncStreams(
                fetcher: fetcher, maxDispatches: 1,
                prepareTopDownSlab: true
            ),
            1
        )
        XCTAssertEqual(pool.streamState(id: selfAvatarId), .streaming)

        // Fire the self-avatar decodes (mip, then full).
        fetcher.fireAll()

        // Dispatch the remaining streams (worldNear + prefetch).
        let more = pool.pumpAsyncStreams(
            fetcher: fetcher, maxDispatches: 8, prepareTopDownSlab: true
        )
        XCTAssertGreaterThanOrEqual(more, 2)

        // Fire the remaining decodes.
        fetcher.fireAll()

        // Wait up to 5 s for async staging + off-thread top-down
        // buffer prep to pool all three.
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline {
            if pool.peekTexture(id: selfAvatarId) != nil
                && pool.peekTexture(id: worldNearId) != nil
                && pool.peekTexture(id: prefetchId) != nil
                && pool.stats().readyForGpuCount >= 3 {
                break
            }
            Thread.sleep(forTimeInterval: 0.015)
        }

        let selfEntry = pool.peekTexture(id: selfAvatarId)
        let nearEntry = pool.peekTexture(id: worldNearId)
        let preEntry = pool.peekTexture(id: prefetchId)
        XCTAssertNotNil(selfEntry, "Self avatar texture must be pooled")
        XCTAssertNotNil(nearEntry, "World near texture must be pooled")
        XCTAssertNotNil(preEntry, "Prefetch mip texture must be pooled")
        XCTAssertFalse(selfEntry?.data.isPreviewMip == true)
        XCTAssertFalse(nearEntry?.data.isPreviewMip == true)
        XCTAssertTrue(preEntry?.data.isPreviewMip == true)
        XCTAssertNotNil(
            selfEntry?.metalTopDownLevel0,
            "Metal top-down level-0 slab must be pre-built off-thread"
        )
        XCTAssertNotNil(
            preEntry?.metalTopDownLevel0,
            "Metal top-down level-0 slab must be pre-built off-thread"
        )

        // Drain strictly visible tiers first (<= world distant);
        // the prefetch stays queued.
        var visibleUploadOrder: [UUID] = []
        let visibleDrained = pool.textureStreamer.drainReadyForGpu(
            maxItems: 8,
            maxPriorityTier: TexturePriorityTier.worldDistant,
            shouldContinue: { true },
            consumer: { req, _ in
                visibleUploadOrder.append(req.id)
                return true
            }
        )
        XCTAssertEqual(visibleDrained, 2)
        XCTAssertEqual(visibleUploadOrder, [selfAvatarId, worldNearId])
        XCTAssertFalse(visibleUploadOrder.contains(prefetchId),
                       "Prefetch must not preempt visible GPU drain")
        XCTAssertEqual(pool.stats().readyForGpuCount, 1)

        // Drain the spare-budget prefetch tier afterwards.
        var prefetchOrder: [UUID] = []
        let preDrained = pool.textureStreamer.drainReadyForGpu(
            maxItems: 4,
            maxPriorityTier: TexturePriorityTier.previewMip,
            shouldContinue: { true },
            consumer: { req, _ in
                prefetchOrder.append(req.id)
                return true
            }
        )
        XCTAssertEqual(preDrained, 1)
        XCTAssertEqual(prefetchOrder, [prefetchId])
        XCTAssertGreaterThanOrEqual(pool.stats().asyncStreamsCompleted, 2)
        XCTAssertEqual(pool.stats().asyncPrefetchesCompleted, 1)
    }

    func testNullUuidTextureFailsClosedWithoutQueueOrTrack() {
        // Session 1865: Android TextureFetcher @3ca3c75c
        // null-UUID fail-closed, iOS streamer seam.
        let fetcher = TestFetchSource()
        let nullId = TextureFetcherNullIdPolicy.nullId
        fetcher.full[nullId] = testTextureData(dim: 128, preview: false)
        fetcher.mips[nullId] = testTextureData(dim: 32, preview: true)
        let pool = SharedRenderResourcePool(
            maxTexturePoolBytes: 4 * 1024 * 1024,
            maxGeometryPoolBytes: 1024 * 1024
        )
        defer { pool.shutdown() }
        XCTAssertNil(pool.requestTextureAsync(
            fetcher: fetcher, id: nullId,
            priorityTier: TexturePriorityTier.selfAvatar, distanceSq: 1,
            targetMaxDimension: 128, highPriority: true
        ))
        XCTAssertFalse(pool.prefetchTextureMipAsync(
            fetcher: fetcher, id: nullId, targetMaxDimension: 32
        ))
        XCTAssertNil(pool.streamState(id: nullId))
        XCTAssertEqual(pool.stats().streamingQueued, 0)
        XCTAssertNil(pool.peekTexture(id: nullId))
        XCTAssertFalse(TextureFetcherNullIdPolicy.mayRequest(id: nullId))
        XCTAssertFalse(TextureFetcherNullIdPolicy.mayServePeek(id: nullId))
        XCTAssertFalse(TextureFetcherNullIdPolicy.mayReportState(id: nullId))
        let nearNull = UUID(
            uuidString: "00000000-0000-0000-0000-000000000001")!
        XCTAssertTrue(TextureFetcherNullIdPolicy.mayRequest(id: nearNull))
        XCTAssertTrue(pool.prefetchTextureMipAsync(
            fetcher: fetcher, id: nearNull, targetMaxDimension: 32
        ))
    }

    func testNullUuidPoolEntriesFailClosed996() {
        // Cycle 996: Android SharedRenderResourcePool
        // @d1a8b84d null-UUID fail-closed, iOS pool seam.
        let nullId = SharedRenderPoolNullIdPolicy.nullId
        let pool = SharedRenderResourcePool(
            maxTexturePoolBytes: 1024 * 1024,
            maxGeometryPoolBytes: 1024 * 1024
        )
        defer { pool.shutdown() }
        let data = sampleTexture(dim: 8, fill: 0x22)
        let candidate = pool.putTexture(
            id: nullId, data: data,
            metalTopDownLevel0: Data(count: 16)
        )
        XCTAssertEqual(candidate.id, nullId)
        XCTAssertEqual(pool.textureCount, 0)
        XCTAssertEqual(pool.texturePoolBytes, 0)
        XCTAssertNil(pool.getTexture(id: nullId))
        XCTAssertNil(pool.peekTexture(id: nullId))
        XCTAssertEqual(pool.textureHits, 0)
        XCTAssertEqual(pool.textureMisses, 0)
        pool.attachMetalTopDownLevel0(
            id: nullId, expectedData: data, slab: Data(count: 16)
        )
        XCTAssertEqual(pool.textureCount, 0)
        XCTAssertNil(pool.streamState(id: nullId))
        let nullKeys: [SharedGeometryKey] = [
            .mesh(assetId: nullId, lod: "high", mirrorMask: 0),
            .sculpt(assetId: nullId, type: 1, mirrorMask: 0),
            .riggedMesh(
                assetId: nullId, lod: "high", maxBoneIndex: 31
            ),
        ]
        for key in nullKeys {
            XCTAssertTrue(
                SharedRenderPoolNullIdPolicy
                    .isNonFetchableGeometryKey(key)
            )
            let entry = pool.putGeometry(
                key: key, faces: [sampleTriangleFace()]
            )
            XCTAssertEqual(entry.faces.count, 1)
            XCTAssertNil(pool.getGeometry(key: key))
        }
        XCTAssertEqual(pool.geometryCount, 0)
        XCTAssertEqual(pool.geometryPoolBytes, 0)
        XCTAssertEqual(pool.geometryHits, 0)
        XCTAssertEqual(pool.geometryMisses, 0)
        let primKey = SharedGeometryKey.prim(
            params: PrimParams(), mirrorMask: 0
        )
        XCTAssertFalse(
            SharedRenderPoolNullIdPolicy
                .isNonFetchableGeometryKey(primKey)
        )
        pool.putGeometry(
            key: primKey, faces: [sampleTriangleFace()]
        )
        XCTAssertNotNil(pool.getGeometry(key: primKey))
        let nearNull = UUID(
            uuidString: "00000000-0000-0000-0000-000000000001")!
        pool.putTexture(id: nearNull, data: data)
        XCTAssertNotNil(pool.getTexture(id: nearNull))
        XCTAssertEqual(pool.textureCount, 1)
    }

    func testBoMSentinelTextureStreamingFailsClosed1894() {
        // Session 1894: Android a59b5124 refuses BoM
        // sentinel ids in shared texture streaming
        // queues exactly like the null UUID.
        let bomId = AvatarTextureSlots.bomHead
        let fetcher = TestFetchSource()
        fetcher.full[bomId] = testTextureData(dim: 128, preview: false)
        let pool = SharedRenderResourcePool(
            maxTexturePoolBytes: 1024 * 1024,
            maxGeometryPoolBytes: 1024 * 1024
        )
        defer { pool.shutdown() }
        let data = sampleTexture(dim: 8, fill: 0x33)
        let candidate = pool.putTexture(id: bomId, data: data)
        XCTAssertEqual(candidate.id, bomId)
        XCTAssertEqual(pool.textureCount, 0)
        XCTAssertNil(pool.getTexture(id: bomId))
        XCTAssertNil(pool.peekTexture(id: bomId))
        XCTAssertNil(pool.requestTextureAsync(
            fetcher: fetcher, id: bomId,
            priorityTier: TexturePriorityTier.selfAvatar,
            distanceSq: 1, targetMaxDimension: 128,
            highPriority: true
        ))
        XCTAssertFalse(pool.prefetchTextureMipAsync(
            fetcher: fetcher, id: bomId, targetMaxDimension: 32
        ))
        XCTAssertFalse(pool.enqueueReadyForGpuIfPooled(
            id: bomId,
            priorityTier: TexturePriorityTier.selfAvatar,
            distanceSq: 1
        ))
        XCTAssertNil(pool.streamState(id: bomId))
        XCTAssertEqual(pool.stats().streamingQueued, 0)
        XCTAssertFalse(TextureFetcherNullIdPolicy.mayRequest(id: bomId))
        XCTAssertFalse(TextureFetcherNullIdPolicy.mayServePeek(id: bomId))
        XCTAssertFalse(TextureFetcherNullIdPolicy.mayReportState(id: bomId))
        // Session 1897 (Android 26a3c533): geometry keys
        // follow the texture rule - BoM-asset Mesh/
        // Sculpt/RiggedMesh keys never pool or serve.
        let bomGeometryKeys: [SharedGeometryKey] = [
            .mesh(
                assetId: AvatarTextureSlots.bomHead,
                lod: "high", mirrorMask: 0
            ),
            .sculpt(
                assetId: AvatarTextureSlots.bomUpper,
                type: 1, mirrorMask: 0
            ),
            .riggedMesh(
                assetId: bomId, lod: "high",
                maxBoneIndex: 31
            ),
        ]
        for key in bomGeometryKeys {
            XCTAssertTrue(
                SharedRenderPoolNullIdPolicy
                    .isNonFetchableGeometryKey(key)
            )
            let entry = pool.putGeometry(
                key: key, faces: [sampleTriangleFace()]
            )
            XCTAssertEqual(entry.faces.count, 1)
            XCTAssertNil(pool.getGeometry(key: key))
        }
        var builds = 0
        let built = pool.getOrPutFaces(
            key: bomGeometryKeys[0]
        ) {
            builds += 1
            return [sampleTriangleFace()]
        }
        XCTAssertEqual(built?.count, 1)
        XCTAssertEqual(builds, 1)
        XCTAssertEqual(pool.geometryCount, 0)
        XCTAssertEqual(pool.geometryPoolBytes, 0)
        XCTAssertEqual(pool.geometryHits, 0)
        XCTAssertEqual(pool.geometryMisses, 0)
        let nearNull = UUID(
            uuidString: "00000000-0000-0000-0000-000000000001")!
        XCTAssertTrue(TextureFetcherNullIdPolicy.mayRequest(id: nearNull))
        pool.putTexture(id: nearNull, data: data)
        XCTAssertNotNil(pool.getTexture(id: nearNull))
    }

    func testLuminanceBumpRefusesNullBomInvisible997() {
        // Cycle 997: Android efc36121 refuses null / BoM /
        // invisible diffuse ids for legacy luminance bumps.
        XCTAssertTrue(LegacySurfaceMaterial
            .isDisallowedLuminanceBumpDiffuseId(
                AvatarTextureSlots.nullId))
        XCTAssertTrue(LegacySurfaceMaterial
            .isDisallowedLuminanceBumpDiffuseId(
                AvatarTextureSlots.bomHead))
        XCTAssertTrue(LegacySurfaceMaterial
            .isDisallowedLuminanceBumpDiffuseId(
                AvatarTextureSlots.bomAux3))
        XCTAssertTrue(LegacySurfaceMaterial
            .isDisallowedLuminanceBumpDiffuseId(
                AvatarTextureSlots.imgInvisible))
        let nearNull = UUID(
            uuidString: "00000000-0000-0000-0000-000000000001")!
        XCTAssertFalse(LegacySurfaceMaterial
            .isDisallowedLuminanceBumpDiffuseId(nearNull))
        // Session 1910 (Android 23aeefa6): transparent
        // joins the disallowed set; blank and
        // default-avatar are real fetchable textures,
        // so their luminance bump stays allowed.
        XCTAssertTrue(LegacySurfaceMaterial
            .isDisallowedLuminanceBumpDiffuseId(
                AvatarTextureSlots.imgTransparent))
        XCTAssertFalse(LegacySurfaceMaterial
            .isDisallowedLuminanceBumpDiffuseId(
                FaceAppearance.blankId))
        XCTAssertFalse(LegacySurfaceMaterial
            .isDisallowedLuminanceBumpDiffuseId(
                AvatarTextureSlots.imgDefaultAvatar))

        final class BumpBox {}
        var lookups: [UUID] = []
        let rgba = Data(count: 16 * 16 * 4)
        let cache = LegacyBumpCacheCore<BumpBox>(
            maxLuminanceEntries: 4,
            lookupDiffuse: { id in
                lookups.append(id)
                return (width: 16, height: 16,
                        rgbaBytes: rgba, isTopDown: true)
            },
            uploadNormal: { _ in BumpBox() },
            retireLive: { _ in },
            destroyImmediately: { _ in }
        )
        for sentinel in [AvatarTextureSlots.nullId,
                         AvatarTextureSlots.bomHead,
                         AvatarTextureSlots.imgInvisible,
                         AvatarTextureSlots.imgTransparent] {
            XCTAssertNil(cache.getOrCreate(
                bumpiness: LegacySurfaceMaterial.bumpBrightness,
                diffuseTextureId: sentinel))
            XCTAssertNil(cache.getOrCreate(
                bumpiness: LegacySurfaceMaterial.bumpDarkness,
                diffuseTextureId: sentinel))
        }
        XCTAssertTrue(lookups.isEmpty)
        XCTAssertEqual(cache.luminanceCount, 0)
        // An ordinary diffuse id still resolves and caches.
        XCTAssertNotNil(cache.getOrCreate(
            bumpiness: LegacySurfaceMaterial.bumpBrightness,
            diffuseTextureId: nearNull))
        XCTAssertEqual(lookups, [nearNull])
        XCTAssertEqual(cache.luminanceCount, 1)
        // Blank / default-avatar diffuse ids resolve
        // and cache like ordinary textures (1910).
        for allowed in [FaceAppearance.blankId,
                        AvatarTextureSlots.imgDefaultAvatar] {
            XCTAssertNotNil(cache.getOrCreate(
                bumpiness: LegacySurfaceMaterial.bumpBrightness,
                diffuseTextureId: allowed))
        }
        XCTAssertEqual(lookups, [
            nearNull,
            FaceAppearance.blankId,
            AvatarTextureSlots.imgDefaultAvatar,
        ])
        XCTAssertEqual(cache.luminanceCount, 3)
        // Procedural presets never consult the diffuse id.
        XCTAssertNotNil(cache.getOrCreate(
            bumpiness: LegacySurfaceMaterial.bumpBricks,
            diffuseTextureId: AvatarTextureSlots.nullId))
        XCTAssertEqual(cache.proceduralCount, 1)
    }

    func testSplitSpecularRefusesSentinelSourceIds1868() {
        // Session 1868: Android 95b6e7de refuses null / BoM /
        // invisible split-specular source ids in either slot;
        // IMG_TRANSPARENT joins IMG_INVISIBLE (Android
        // isInvisibleTexture), which also widens the cycle
        // 997 luminance-bump predicate.
        let ordinary = UUID(
            uuidString: "11111111-2222-3333-4444-555555555555")!
        let sentinels = [
            AvatarTextureSlots.nullId,
            AvatarTextureSlots.bomHead,
            AvatarTextureSlots.imgInvisible,
            AvatarTextureSlots.imgTransparent,
        ]
        XCTAssertEqual(
            AvatarTextureSlots.imgTransparent.uuidString.lowercased(),
            "8dcd4a48-2d37-4909-9f78-f7a9eb4ef903")
        for sentinel in sentinels {
            XCTAssertTrue(SplitSpecularSentinelPolicy
                .isDisallowedSplitSpecularTextureId(sentinel))
            XCTAssertTrue(SplitSpecularSentinelPolicy
                .hasDisallowedTextureId(
                    specularTextureId: sentinel,
                    specularColorTextureId: ordinary))
            XCTAssertTrue(SplitSpecularSentinelPolicy
                .hasDisallowedTextureId(
                    specularTextureId: ordinary,
                    specularColorTextureId: sentinel))
            XCTAssertFalse(SplitSpecularSentinelPolicy.mayPack(
                specularTextureId: sentinel,
                specularColorTextureId: ordinary))
            XCTAssertFalse(SplitSpecularSentinelPolicy.mayUpload(
                specularTextureId: ordinary,
                specularColorTextureId: sentinel))
            XCTAssertTrue(LegacySurfaceMaterial
                .isDisallowedLuminanceBumpDiffuseId(sentinel))
        }
        XCTAssertFalse(SplitSpecularSentinelPolicy
            .isDisallowedSplitSpecularTextureId(ordinary))
        XCTAssertTrue(SplitSpecularSentinelPolicy.mayPack(
            specularTextureId: ordinary,
            specularColorTextureId: ordinary))
        XCTAssertTrue(SplitSpecularSentinelPolicy.mayUpload(
            specularTextureId: ordinary,
            specularColorTextureId: ordinary))
        // Mirror cycle 1032 (Android a35df814): blank and
        // default-avatar are real fetchable textures, so
        // packing/uploading a split-specular source from
        // them stays allowed in either slot, matching the
        // luminance-bump caches' disallowed set. Transparent
        // refusal above was already pinned (session 1868).
        for allowed in [
            FaceAppearance.blankId,
            AvatarTextureSlots.imgDefaultAvatar,
        ] {
            XCTAssertFalse(SplitSpecularSentinelPolicy
                .isDisallowedSplitSpecularTextureId(allowed))
            XCTAssertFalse(SplitSpecularSentinelPolicy
                .hasDisallowedTextureId(
                    specularTextureId: allowed,
                    specularColorTextureId: ordinary))
            XCTAssertTrue(SplitSpecularSentinelPolicy.mayPack(
                specularTextureId: allowed,
                specularColorTextureId: ordinary))
            XCTAssertTrue(SplitSpecularSentinelPolicy.mayUpload(
                specularTextureId: ordinary,
                specularColorTextureId: allowed))
        }
        XCTAssertTrue(SplitSpecularSentinelPolicy.mayPack(
            specularTextureId: FaceAppearance.blankId,
            specularColorTextureId:
                AvatarTextureSlots.imgDefaultAvatar))
        XCTAssertTrue(AvatarTextureSlots.isInvisibleTexture(
            AvatarTextureSlots.imgTransparent))
        XCTAssertFalse(AvatarTextureSlots.isInvisibleTexture(ordinary))
        XCTAssertTrue(AvatarTextureSlots.isBomSentinel(
            AvatarTextureSlots.bomAux3))
        XCTAssertFalse(AvatarTextureSlots.isBomSentinel(ordinary))
    }
}

private extension Array {
    /// The single element, or nil when the array does not hold
    /// exactly one (test helper, mirrors Kotlin's `single()`).
    var single: Element? {
        count == 1 ? first : nil
    }
}

/// Mirror cycle 999 (iOS): terrain + material sentinel refusal
/// (Android 363989aa terrain, 790bde89 MaterialFetcher).
final class Mirror999SentinelTests: XCTestCase {
    private var sentinels: [UUID] {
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

    func test999SentinelMaterialIdsRefused() {
        let ordinary = UUID(uuidString:
            "00000000-0000-0000-0000-000000000007")!
        for id in sentinels {
            XCTAssertTrue(
                AvatarTextureSlots.isSentinelMaterialId(id), "\(id)")
            XCTAssertNil(
                AvatarTextureSlots.resolveUnownedTextureId(id), "\(id)")
        }
        XCTAssertNil(AvatarTextureSlots.resolveUnownedTextureId(nil))
        XCTAssertFalse(AvatarTextureSlots.isSentinelMaterialId(ordinary))
        XCTAssertEqual(
            AvatarTextureSlots.resolveUnownedTextureId(ordinary), ordinary)
    }

    func test999TerrainLayerSentinelsFailClosed() {
        let ordinary = UUID(uuidString:
            "00000000-0000-0000-0000-000000000385")!
        let sentinelLayer = WorldTerrainLayerPbrMetadata(
            diffuseTextureId: AvatarTextureSlots.bomHead,
            normalTextureId: AvatarTextureSlots.imgInvisible,
            metallicRoughnessTextureId: AvatarTextureSlots.blankId)
        XCTAssertNil(sentinelLayer.diffuseTextureId)
        XCTAssertNil(sentinelLayer.normalTextureId)
        XCTAssertNil(sentinelLayer.metallicRoughnessTextureId)
        let ordinaryLayer = WorldTerrainLayerPbrMetadata(
            diffuseTextureId: ordinary,
            normalTextureId: ordinary,
            metallicRoughnessTextureId: ordinary)
        XCTAssertEqual(ordinaryLayer.diffuseTextureId, ordinary)
        XCTAssertEqual(ordinaryLayer.normalTextureId, ordinary)
        XCTAssertEqual(ordinaryLayer.metallicRoughnessTextureId, ordinary)
    }
}

// Session 1888 (Android 38c528d0): avatar prefetch
// skips sentinel mesh/sculpt/material/anim ids.
// Android vectors verbatim (bomUpper/invisible);
// material was already guarded wider on iOS
// (isSentinelMaterialId), anim + sculpt/mesh were
// null-only. Blank sculpt stays requested, matching
// Android's null/invisible/BoM-only guard.
final class Session1888PrefetchSentinelTests: XCTestCase {
    private final class Scene: BackgroundAssetSceneSource {
        let selfId = UUID(
            uuidString: "40000000-0000-0000-0000-000000000001")!
        let bom = UUID(
            uuidString: "ae2de45c-d252-50b8-5c6e-19f39ce79317")!
        let invisible = UUID(
            uuidString: "38b86f85-2575-52a9-a531-23108d8da837")!
        let blank = UUID(
            uuidString: "5748decc-f629-461c-9a36-a35a221fe21f")!
        let realMesh = UUID(
            uuidString: "40000000-0000-0000-0000-000000000002")!
        let realMaterial = UUID(
            uuidString: "40000000-0000-0000-0000-000000000003")!
        let realAnim = UUID(
            uuidString: "40000000-0000-0000-0000-000000000004")!

        private func object(
            _ localId: Int64,
            parentId: Int64,
            isAvatar: Bool = false,
            materialIds: [UUID] = [],
            sculptAssetId: UUID? = nil,
            sculptIsMesh: Bool = false
        ) -> AvatarPrefetchObject {
            AvatarPrefetchObject(
                localId: localId,
                fullId: isAvatar ? selfId : nil,
                parentId: parentId,
                isAvatar: isAvatar,
                worldPosition: SIMD3<Float>(100, 100, 25),
                attachmentPoint: 1,
                faceTextureIds: [],
                materialIds: materialIds,
                sculptAssetId: sculptAssetId,
                sculptIsMesh: sculptIsMesh
            )
        }

        func snapshotObjects() -> [AvatarPrefetchObject] {
            [
                object(1, parentId: 0, isAvatar: true),
                object(
                    10, parentId: 1,
                    materialIds: [bom, invisible, realMaterial],
                    sculptAssetId: bom, sculptIsMesh: true
                ),
                object(11, parentId: 1, sculptAssetId: invisible),
                object(
                    12, parentId: 1,
                    sculptAssetId: realMesh, sculptIsMesh: true
                ),
                object(13, parentId: 1, sculptAssetId: blank),
            ]
        }

        func sceneVersion() -> Int64 { 1 }
        func worldPosition(of localId: Int64) -> SIMD3<Float>? {
            nil
        }
        func attachmentRoot(
            of object: AvatarPrefetchObject
        ) -> AvatarPrefetchObject? { object }
        func object(localId: Int64) -> AvatarPrefetchObject? {
            localId == 1
                ? object(1, parentId: 0, isAvatar: true) : nil
        }
        func avatarAppearance(
            for fullId: UUID
        ) -> AvatarAppearanceSnapshot? {
            AvatarAppearanceSnapshot(
                bakedTextureIds: [:],
                animations: [
                    bom, invisible,
                    UUID(uuidString:
                        "00000000-0000-0000-0000-000000000000")!,
                    realAnim,
                ]
            )
        }
    }

    func testPrefetchSkipsSentinelMeshSculptMaterialAnim() {
        let scene = Scene()
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent(
                "linkpoint-prefetch-sentinel-\(UUID().uuidString)"
            )
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let engine = BackgroundAssetCacheEngine(
            cacheManager: AssetCacheManager(
                rootDir: tempDir,
                totalLimitBytes: 64 * 1024 * 1024
            )
        )
        var meshes = Set<UUID>()
        var sculpts = Set<UUID>()
        var materials = Set<UUID>()
        var anims = Set<UUID>()
        var hooks = AvatarPrefetchHooks()
        hooks.requestMesh = { meshes.insert($0) }
        hooks.requestSculpt = { sculpts.insert($0) }
        hooks.requestMaterial = { materials.insert($0) }
        hooks.requestAnim = { anims.insert($0) }
        engine.prefetchAvatarAssets(
            scene: scene, selfId: scene.selfId,
            hooks: hooks, maxAvatars: 2
        )
        XCTAssertEqual(meshes, [scene.realMesh])
        XCTAssertEqual(sculpts, [scene.blank])
        XCTAssertEqual(materials, [scene.realMaterial])
        XCTAssertEqual(anims, [scene.realAnim])
    }
}

/// Mirror cycle 1020 (iOS): BoM sentinel ids refused in
/// coordinator asset paths (Android a471e4b1), translated
/// to the iOS streamer ready-for-GPU queue seams.
final class Mirror1020BomCoordinatorTests: XCTestCase {
    func testBomSentinelRefusedInReadyQueueAndVisibleTrack() {
        let pool = SharedRenderResourcePool(
            maxTexturePoolBytes: 256 * 1024,
            maxGeometryPoolBytes: 256 * 1024
        )
        defer { pool.shutdown() }
        let streamer = pool.textureStreamer
        for bomId in [AvatarTextureSlots.bomHead,
                      AvatarTextureSlots.bomUpper,
                      TextureFetcherNullIdPolicy.nullId] {
            streamer.enqueueReadyForGpuBounded(
                id: bomId,
                priorityTier: TexturePriorityTier.worldNear,
                distanceSq: 1, targetMaxDimension: 128,
                highPriority: false, entryBytes: 1024
            )
            streamer.requeueReadyForGpu(
                PriorityTextureLoadQueue.Request(
                    id: bomId,
                    priorityTier: TexturePriorityTier.worldNear,
                    distanceSq: 1, targetMaxDimension: 128,
                    highPriority: false, generation: 1
                )
            )
            XCTAssertFalse(streamer.isVisibleTrack(id: bomId))
            XCTAssertNil(streamer.peekReadyEntry(id: bomId))
        }
        XCTAssertEqual(streamer.stats().readyForGpuCount, 0)
        // Ordinary ids still queue (Android rule).
        let ordinary = UUID(
            uuidString: "00000000-0000-0000-0000-000000000007")!
        streamer.enqueueReadyForGpuBounded(
            id: ordinary,
            priorityTier: TexturePriorityTier.worldNear,
            distanceSq: 1, targetMaxDimension: 128,
            highPriority: false, entryBytes: 1024
        )
        XCTAssertEqual(streamer.stats().readyForGpuCount, 1)
        // Blank/invisible stay fetchable.
        for kept in [AvatarTextureSlots.blankId,
                     AvatarTextureSlots.imgInvisible] {
            XCTAssertTrue(
                TextureFetcherNullIdPolicy.mayRequest(id: kept))
        }
    }
}

/// Mirror cycle 1023 (iOS): sentinel ids fail closed in
/// streamer tracks and GPU queue (Android 45efb21d).
final class Mirror1023BomStreamerQueueTests: XCTestCase {
    func testSentinelReadsRequeueAndPollFailClosed() {
        let pool = SharedRenderResourcePool(
            maxTexturePoolBytes: 256 * 1024,
            maxGeometryPoolBytes: 256 * 1024
        )
        defer { pool.shutdown() }
        let streamer = pool.textureStreamer
        for bomId in [AvatarTextureSlots.bomHead,
                      AvatarTextureSlots.bomUpper,
                      TextureFetcherNullIdPolicy.nullId] {
            XCTAssertNil(streamer.streamState(id: bomId))
            XCTAssertFalse(streamer.isVisibleTrack(id: bomId))
            XCTAssertNil(streamer.peekReadyEntry(id: bomId))
            streamer.requeueReadyForGpu(
                PriorityTextureLoadQueue.Request(
                    id: bomId,
                    priorityTier: TexturePriorityTier.worldNear,
                    distanceSq: 1, targetMaxDimension: 128,
                    highPriority: false, generation: 1
                )
            )
        }
        XCTAssertNil(streamer.pollNextReadyForGpu())
        XCTAssertEqual(streamer.readyForGpuBytes, 0)
        XCTAssertEqual(streamer.stats().readyForGpuCount, 0)
        // Ordinary ids still queue and poll back out.
        let ordinary = UUID(
            uuidString: "00000000-0000-0000-0000-000000000007")!
        streamer.enqueueReadyForGpuBounded(
            id: ordinary,
            priorityTier: TexturePriorityTier.worldNear,
            distanceSq: 1, targetMaxDimension: 128,
            highPriority: false, entryBytes: 1024
        )
        XCTAssertEqual(
            streamer.pollNextReadyForGpu()?.id, ordinary)
        XCTAssertEqual(streamer.readyForGpuBytes, 0)
    }
}

/// Session 1899: the load queue itself refuses sentinel
/// ids (Android c0700d21), not just its guarded callers.
final class Session1899BomLoadQueueTests: XCTestCase {
    func testQueueRefusesSentinelIdsRealIdStillQueues() {
        let queue = PriorityTextureLoadQueue()
        for sentinel in [AvatarTextureSlots.bomUpper,
                         TextureFetcherNullIdPolicy.nullId] {
            queue.enqueue(
                id: sentinel,
                priorityTier: TexturePriorityTier.worldNear,
                distanceSq: 1, targetMaxDimension: 128
            )
        }
        XCTAssertEqual(queue.pendingCount, 0)
        XCTAssertNil(queue.pollNext())
        // Android's real-id vector still queues and polls.
        let realId = UUID(
            uuidString: "11111111-2222-3333-4444-555555555555")!
        queue.enqueue(
            id: realId,
            priorityTier: TexturePriorityTier.worldNear,
            distanceSq: 1, targetMaxDimension: 128
        )
        XCTAssertEqual(queue.pendingCount, 1)
        XCTAssertEqual(queue.pollNext()?.id, realId)
        XCTAssertEqual(queue.pendingCount, 0)
        // Removal paths stay unguarded: a sentinel remove
        // is a harmless no-op, never a trap.
        XCTAssertNil(queue.remove(
            id: AvatarTextureSlots.bomUpper))
    }
}

// MARK: - Mirror cycle 1027 prefetch sentinels

final class Mirror1027PrefetchSentinelTests: XCTestCase {
    private typealias S = AvatarTextureSlots

    func testFullSentinelSetRefusedForEveryKind() {
        let sentinels: [UUID] = [
            S.nullId, S.blankId, S.imgInvisible,
            S.imgTransparent, S.imgDefaultAvatar,
        ] + Array(S.bomUUIDToSlot.keys)
        XCTAssertEqual(S.bomUUIDToSlot.count, 11)
        for id in sentinels {
            XCTAssertTrue(
                S.isSentinelPrefetchAssetId(id), "\(id)")
        }
    }

    func testRealIdsPassAndMaterialPredicateWidened() {
        let real = UUID(
            uuidString: "11111111-2222-3333-4444-555555555555")!
        XCTAssertFalse(S.isSentinelPrefetchAssetId(real))
        // Session 1904 (Android fcd9f46c): default-avatar
        // joined the shared material predicate itself, so
        // mesh/material/sculpt fetchers refuse it too and
        // the prefetch set coincides with the material set.
        XCTAssertTrue(
            S.isSentinelMaterialId(S.imgDefaultAvatar))
        XCTAssertTrue(S.isSentinelMaterialId(S.blankId))
        XCTAssertNil(
            S.resolveUnownedTextureId(S.imgDefaultAvatar))
    }
}

final class TerrainHiZOcclusionGate2040Tests: XCTestCase {
    private typealias Policy = TerrainHiZOcclusionGatePolicy

    func testHiddenTerrainAndMissingSnapshotNeverRasterize() {
        // Android 41b49fb4: showTerrain=false behind a hill.
        XCTAssertEqual(Policy.verdict(
            showTerrain: false, hasSnapshot: true,
            cameraXM: 128, cameraYM: 80, cameraZM: 25,
            surfaceHeightM: 20), .skipHiddenTerrain)
        XCTAssertEqual(Policy.verdict(
            showTerrain: true, hasSnapshot: false,
            cameraXM: 128, cameraYM: 80, cameraZM: 25,
            surfaceHeightM: nil), .skipNoSnapshot)
    }

    func testUndergroundAndGrazingCamerasSkipTerrain() {
        // Flat 20 m terrain; underground eye z=10, grazing
        // eye z=20+margin=21 (Android test vectors).
        for z in [Float(10), 20, 21] {
            XCTAssertEqual(Policy.verdict(
                showTerrain: true, hasSnapshot: true,
                cameraXM: 128, cameraYM: 80, cameraZM: z,
                surfaceHeightM: 20),
                .skipUndergroundOrGrazing)
        }
        XCTAssertEqual(Policy.verdict(
            showTerrain: true, hasSnapshot: true,
            cameraXM: 128, cameraYM: 80, cameraZM: 25,
            surfaceHeightM: 20), .rasterizeTerrain)
    }

    func testOutOfBoundsAndGarbagePreserveTerrain() {
        // Camera south of the region: distant hill occludes.
        XCTAssertEqual(Policy.verdict(
            showTerrain: true, hasSnapshot: true,
            cameraXM: 128, cameraYM: -10, cameraZM: 25,
            surfaceHeightM: 20), .rasterizeTerrain)
        XCTAssertEqual(Policy.verdict(
            showTerrain: true, hasSnapshot: true,
            cameraXM: 256, cameraYM: 80, cameraZM: 10,
            surfaceHeightM: 20), .rasterizeTerrain)
        for surface in [Float?.none, .nan, .infinity] {
            XCTAssertEqual(Policy.verdict(
                showTerrain: true, hasSnapshot: true,
                cameraXM: 128, cameraYM: 80, cameraZM: 10,
                surfaceHeightM: surface), .rasterizeTerrain)
        }
        XCTAssertEqual(Policy.verdict(
            showTerrain: true, hasSnapshot: true,
            cameraXM: .nan, cameraYM: 80, cameraZM: 10,
            surfaceHeightM: 20), .rasterizeTerrain)
    }

    func testRasterizerCellGuardAndroidVectors() {
        // 32x32 grid, 19.5 m cells, hill rows 15-16.
        var terrain = [Float](
            repeating: 19.5, count: 32 * 32)
        for gy in 15...16 {
            for gx in 12...19 {
                terrain[gy * 32 + gx] = 44.5
            }
        }
        XCTAssertTrue(Policy.rasterizerSkipsTerrain(
            terrainMinHeights: terrain,
            cameraXM: 128, cameraYM: 80, cameraZM: 10))
        XCTAssertFalse(Policy.rasterizerSkipsTerrain(
            terrainMinHeights: terrain,
            cameraXM: 128, cameraYM: 80, cameraZM: 25))
        // Outside the grid preserves terrain.
        XCTAssertFalse(Policy.rasterizerSkipsTerrain(
            terrainMinHeights: terrain,
            cameraXM: 128, cameraYM: -10, cameraZM: 25))
        // Unloaded (NaN) camera cell preserves terrain.
        terrain[10 * 32 + 16] = .nan
        XCTAssertFalse(Policy.rasterizerSkipsTerrain(
            terrainMinHeights: terrain,
            cameraXM: 128, cameraYM: 80, cameraZM: 10))
        // Garbage inputs preserve terrain.
        XCTAssertFalse(Policy.rasterizerSkipsTerrain(
            terrainMinHeights: terrain,
            cameraXM: .nan, cameraYM: 80, cameraZM: 10))
        XCTAssertFalse(Policy.rasterizerSkipsTerrain(
            terrainMinHeights: [],
            cameraXM: 128, cameraYM: 80, cameraZM: 10))
    }

    func testAndroidConstants() {
        XCTAssertEqual(Policy.regionSizeM, 256)
        XCTAssertEqual(Policy.occlusionGridDim, 32)
        XCTAssertEqual(Policy.occlusionCellSizeM, 8)
        XCTAssertEqual(Policy.occlusionSafetyMarginM, 0.5)
        XCTAssertEqual(Policy.occlusionSkirtDepthM, 64)
        XCTAssertEqual(Policy.occlusionCameraMarginM, 1)
    }
}
