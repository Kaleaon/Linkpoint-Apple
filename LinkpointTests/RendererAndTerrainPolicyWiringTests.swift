// Linkpoint for iOS — Unit tests for wired Metal renderer, resource pool,
// grounded local-world terrain, and unified shape editor policies.

@testable import LinkpointCore
import XCTest

final class RendererAndTerrainPolicyWiringTests: XCTestCase {
    // MARK: - TextureCompressionPolicy wiring

    private struct ValidStubBlockCompressor: TextureBlockCompressor {
        func compressMipChain(
            rgbaTopDown: [UInt8],
            width: Int,
            height: Int,
            format: TexturePixelFormat
        ) -> [[UInt8]]? {
            var levels: [[UInt8]] = []
            var w = max(width, 1)
            var h = max(height, 1)
            while true {
                let bytes = Int(format.mipLevelBytes(width: w, height: h))
                levels.append([UInt8](repeating: 0xAA, count: bytes))
                if w <= 1 && h <= 1 { break }
                w = max(w / 2, 1)
                h = max(h / 2, 1)
            }
            return levels
        }
    }

    private struct TruncatedStubBlockCompressor: TextureBlockCompressor {
        func compressMipChain(
            rgbaTopDown: [UInt8],
            width: Int,
            height: Int,
            format: TexturePixelFormat
        ) -> [[UInt8]]? {
            [[0x01, 0x02]]
        }
    }

    func testPooledTextureDataUsesFormatAwareGpuBytes() {
        let base = Data(count: 16 * 16 * 4)
        let rgba = PooledTextureData(
            width: 16, height: 16, hasAlpha: false,
            levels: [base], isPreviewMip: false, targetMaxDimension: 16,
            pixelFormat: .rgba8
        )
        let astc = PooledTextureData(
            width: 16, height: 16, hasAlpha: false,
            levels: [base], isPreviewMip: false, targetMaxDimension: 16,
            pixelFormat: .astc4x4
        )
        let etc2Rgb = PooledTextureData(
            width: 16, height: 16, hasAlpha: false,
            levels: [base], isPreviewMip: false, targetMaxDimension: 16,
            pixelFormat: .etc2Rgb8
        )

        XCTAssertEqual(rgba.expectedGpuMipLevels(), 5)
        XCTAssertEqual(
            rgba.gpuBytes(),
            TextureCompressionBytes.gpuBytes(width: 16, height: 16, format: .rgba8)
        )
        XCTAssertEqual(
            astc.gpuBytes(),
            TextureCompressionBytes.gpuBytes(width: 16, height: 16, format: .astc4x4)
        )
        XCTAssertEqual(
            etc2Rgb.gpuBytes(),
            TextureCompressionBytes.gpuBytes(width: 16, height: 16, format: .etc2Rgb8)
        )
        XCTAssertLessThan(astc.gpuBytes(), rgba.gpuBytes())
        XCTAssertLessThan(etc2Rgb.gpuBytes(), astc.gpuBytes())
    }

    func testUploadDriverPreparesValidatedCompressedUploadAndFallsBackOnInvalidOutput() {
        let profile = TextureCompressionProfile.select { $0 == .astc4x4 }
        let driver = WorldTextureUploadDriver<Int>(
            compressionProfile: profile,
            blockCompressor: ValidStubBlockCompressor()
        )
        let id = UUID()
        let rgba = Data(count: 8 * 8 * 4)
        let data = PooledTextureData(
            width: 8, height: 8, hasAlpha: true,
            levels: [rgba], isPreviewMip: false, targetMaxDimension: 8
        )
        let entry = driver.resourcePool.putTexture(id: id, data: data)

        let prepared = driver.prepareCompressedUpload(entry: entry, rgbaTopDown: rgba)
        XCTAssertEqual(prepared.format, .astc4x4)
        XCTAssertEqual(prepared.levels.count, TextureCompressionBytes.mipLevelCount(width: 8, height: 8))
        XCTAssertEqual(prepared.gpuBytes, TextureCompressionBytes.gpuBytes(width: 8, height: 8, format: .astc4x4))

        driver.blockCompressor = TruncatedStubBlockCompressor()
        let fallback = driver.prepareCompressedUpload(entry: entry, rgbaTopDown: rgba)
        XCTAssertEqual(fallback.format, .rgba8)
        XCTAssertEqual(fallback.levels.count, 1)
        XCTAssertEqual(fallback.gpuBytes, TextureCompressionBytes.gpuBytes(width: 8, height: 8, format: .rgba8))
    }

    // MARK: - UploadedCpuEvictionPolicy wiring

    func testPriorityQueueRemoveAndPollLowestPriority() {
        let queue = PriorityTextureLoadQueue()
        let selfAvatarId = UUID()
        let nearId = UUID()
        let distantId = UUID()

        queue.enqueue(
            id: selfAvatarId,
            priorityTier: TexturePriorityTier.selfAvatar,
            distanceSq: 1,
            targetMaxDimension: 512,
            highPriority: true
        )
        queue.enqueue(
            id: nearId,
            priorityTier: TexturePriorityTier.worldNear,
            distanceSq: 16,
            targetMaxDimension: 512,
            highPriority: false
        )
        queue.enqueue(
            id: distantId,
            priorityTier: TexturePriorityTier.worldDistant,
            distanceSq: 400,
            targetMaxDimension: 256,
            highPriority: false
        )

        let victim = queue.pollLowestPriority(excludeId: selfAvatarId)
        XCTAssertEqual(victim?.id, distantId)
        XCTAssertEqual(queue.pendingCount, 2)

        let removed = queue.remove(id: nearId)
        XCTAssertEqual(removed?.id, nearId)
        XCTAssertEqual(queue.pendingCount, 1)
    }

    func testPoolPinRetainsAndUnpinnedConsumesTextureAndGeometry() {
        let pool = SharedRenderResourcePool(
            maxTexturePoolBytes: 64 * 1024,
            maxGeometryPoolBytes: 64 * 1024,
            maxRiggedGeometryPoolBytes: 16 * 1024
        )
        let texId = UUID()
        let texData = PooledTextureData(
            width: 8, height: 8, hasAlpha: false,
            levels: [Data(count: 8 * 8 * 4)],
            isPreviewMip: false, targetMaxDimension: 8
        )
        _ = pool.putTexture(id: texId, data: texData)

        pool.beginRetainForReuploadPin()
        XCTAssertTrue(pool.isRetainForReuploadPinned)
        XCTAssertFalse(pool.consumeAfterGpuUpload(id: texId))
        XCTAssertNotNil(pool.peekTexture(id: texId))

        pool.endRetainForReuploadPin()
        XCTAssertFalse(pool.isRetainForReuploadPinned)
        XCTAssertTrue(pool.consumeAfterGpuUpload(id: texId))
        XCTAssertNil(pool.peekTexture(id: texId))
        XCTAssertEqual(pool.texturePoolBytes, 0)

        let key = SharedGeometryKey.riggedMesh(assetId: UUID(), lod: "high", maxBoneIndex: 12)
        let face = MeshFace(
            positions: [0, 0, 0, 1, 0, 0, 0, 1, 0],
            normals: [0, 0, 1, 0, 0, 1, 0, 0, 1],
            uvs: [0, 0, 1, 0, 0, 1],
            indices: [0, 1, 2]
        )
        let packed = PackedMetalMeshFace(
            faceIndex: 0,
            vertexCount: 3,
            indexCount: 3,
            isGpuSkinned: true,
            useUint32Indices: false,
            vertexData: Data(count: 256),
            skinData: Data(count: 128),
            indexData: Data(count: 12),
            boundsCenter: .zero,
            boundsHalfExtents: SIMD3<Float>(1, 1, 1)
        )
        _ = pool.putGeometry(key: key, faces: [face], metalPacked: [packed])
        XCTAssertTrue(pool.consumeGeometryAfterGpuUpload(key: key, keepCpuFacesForSkinning: true))
        let kept = pool.getGeometry(key: key)
        XCTAssertNotNil(kept)
        XCTAssertNil(kept?.currentMetalPacked())
        XCTAssertTrue(pool.consumeGeometryAfterGpuUpload(key: key, keepCpuFacesForSkinning: false))
        XCTAssertNil(pool.getGeometry(key: key))
    }

    func testReadyForGpuQueueBoundsEvictLowestPriorityAndExposeStats() {
        let pool = SharedRenderResourcePool(maxTexturePoolBytes: 64 * 1024)
        pool.textureStreamer.maxReadyForGpuBytes = 4 * 1024

        let distantId = UUID()
        let selfAvatarId = UUID()
        let slab = Data(count: 3 * 1024)
        let texData = PooledTextureData(
            width: 32, height: 24, hasAlpha: false,
            levels: [slab], isPreviewMip: false, targetMaxDimension: 32
        )
        _ = pool.putTexture(id: distantId, data: texData)
        _ = pool.putTexture(id: selfAvatarId, data: texData)

        XCTAssertTrue(
            pool.enqueueReadyForGpuIfPooled(
                id: distantId,
                priorityTier: TexturePriorityTier.worldDistant,
                distanceSq: 500
            )
        )
        XCTAssertTrue(
            pool.enqueueReadyForGpuIfPooled(
                id: selfAvatarId,
                priorityTier: TexturePriorityTier.selfAvatar,
                distanceSq: 1
            )
        )

        XCTAssertNil(pool.peekTexture(id: distantId))
        XCTAssertNotNil(pool.peekTexture(id: selfAvatarId))
        XCTAssertLessThanOrEqual(pool.stats().readyForGpuBytes, 4 * 1024)
        XCTAssertEqual(pool.stats().readyForGpuCount, 1)
    }

    // MARK: - RendererCrashSafetyPolicy wiring

    func testVramBudgetCapsAtFortyPercentOfCallerUnifiedMemoryBudget() {
        let pool = SharedRenderResourcePool()
        // 512 MB unified memory budget -> 40% = 204 MB -> texture cap 102 MB, geometry cap 68 MB
        let budgetBytes: Int64 = 512 * 1024 * 1024
        pool.updateVramBudgetMb(1024, memoryBudgetBytes: budgetBytes)
        let expectedEffective = effectiveVramBudgetMb(requestedMb: 1024, memoryBudgetBytes: budgetBytes)
        XCTAssertEqual(expectedEffective, 204)
        XCTAssertEqual(
            pool.maxTexturePoolBytes,
            Int64(RenderPoolBudgetSplit.textureCapMb(effectiveMb: expectedEffective)) * 1024 * 1024
        )
        XCTAssertEqual(
            pool.maxGeometryPoolBytes,
            Int64(RenderPoolBudgetSplit.geometryCapMb(effectiveMb: expectedEffective)) * 1024 * 1024
        )
    }

    func testMaterialRetirementAndRefusalLogGate() {
        var retired: [Int64] = [10, 20, 30, 0]
        var destroyed: [Int64] = []
        let reclaimed = MaterialRetirementLogic.reclaimUnused(
            retired: &retired,
            activeNativeObjects: [20],
            nativeObjectOf: { $0 },
            onDestroy: { handle in
                if handle == 30 { return false }
                destroyed.append(handle)
                return true
            }
        )
        XCTAssertEqual(reclaimed, 1)
        XCTAssertEqual(destroyed, [10])
        XCTAssertEqual(retired, [20, 30])

        var gate = DestroyRefusalLogGate()
        XCTAssertTrue(gate.shouldLogRefusal())
        XCTAssertFalse(gate.shouldLogRefusal())
    }

    // MARK: - SceneDirtyMotionPolicy wiring

    func testSceneDirtyMotionSplitAndOverflow() {
        var split = SceneDirtyMotionPolicy.VersionSplit()
        let motionOnly = SceneDirtyMotionPolicy.packetIsStructural(
            hasFull: false, hasRemovedKilled: false, hasTextureBearingMotion: false
        )
        XCTAssertFalse(motionOnly)
        split.applyPacket(structuralChanged: motionOnly)
        XCTAssertEqual(split.version, 1)
        XCTAssertEqual(split.structuralVersion, 0)

        let queue = SceneDirtyMotionPolicy.BoundedMotionQueue(maxIds: 2)
        queue.addAll([1, 2])
        XCTAssertEqual(
            SceneDirtyMotionPolicy.filamentFrame(
                structuralChanged: false,
                forceSync: false,
                motionOverflowed: false,
                motionCount: queue.drain().localIds.count,
                syncGateAllows: true
            ),
            .patchMotion
        )

        queue.addAll([1, 2, 3])
        let overflowBatch = queue.drain()
        XCTAssertTrue(overflowBatch.overflowed)
        XCTAssertEqual(
            SceneDirtyMotionPolicy.filamentFrame(
                structuralChanged: false,
                forceSync: false,
                motionOverflowed: overflowBatch.overflowed,
                motionCount: overflowBatch.localIds.count,
                syncGateAllows: true
            ),
            .structuralSync
        )
    }

    // MARK: - FilamentUploadGradingPolicy wiring

    func testFilamentUploadGradingPolicyValidationAndNeutralFallback() {
        XCTAssertEqual(
            FilamentUploadGradingPolicy.toneMapper(for: .neutral),
            "ToneMapper.Linear"
        )
        let seamSource = """
        // filament-deprecation-suppress
        // PixelBufferDescriptor seam
        """
        let rendererSource = """
        let mapper = "ToneMapper.Linear"
        builder.toneMapper(.linear)
        func destroy() {
            view.colorGrading = nil
            destroyColorGrading(on: mainView)
            destroyView(mainView)
        }
        """
        let issues = FilamentUploadGradingPolicy.validate(
            sources: [
                FilamentUploadGradingPolicy.seamFileName: seamSource,
                "FilamentWorldRenderEngine.swift": rendererSource,
            ],
            rendererFile: "FilamentWorldRenderEngine.swift"
        )
        XCTAssertTrue(issues.isEmpty)
    }

    // MARK: - LocalWorldGroundedTerrainPolicy wiring

    func testLocalRegionGroundedSessionDeterminismAndSceneActiveGate() {
        let samplerA = LocalRegion.TerrainSampler(seed: 42, baseHeight: 24, amplitude: 5, octaves: 4)
        let samplerB = LocalRegion.TerrainSampler(seed: 42, baseHeight: 24, amplitude: 5, octaves: 4)
        XCTAssertEqual(samplerA.heightAt(x: 12.5, y: 88.25), samplerB.heightAt(x: 12.5, y: 88.25))

        var session = LocalRegion.GroundedSession(
            planetRadius: 512.0,
            terrainSampler: samplerA,
            initialDirection: .up,
            isSceneActive: true
        )
        let walked = session.tick(
            tangentMove: LocalWorldGroundedTerrainPolicy.Vec3(x: 4.0, y: 0, z: 0),
            jump: false,
            fly: false,
            dtSeconds: 1.0 / 60.0
        )
        XCTAssertTrue(walked.grounded)
        XCTAssertEqual(walked.radialVelocity, 0)

        let jumped = session.tick(
            tangentMove: .zero,
            jump: true,
            fly: false,
            dtSeconds: 1.0 / 60.0
        )
        XCTAssertFalse(jumped.grounded)
        XCTAssertGreaterThan(jumped.radialVelocity, 0)

        let flying = session.tick(
            tangentMove: LocalWorldGroundedTerrainPolicy.Vec3(x: 2.0, y: 0, z: 0),
            jump: false,
            fly: true,
            dtSeconds: 1.0 / 60.0
        )
        XCTAssertFalse(flying.grounded)

        session.isSceneActive = false
        let paused = session.tick(
            tangentMove: LocalWorldGroundedTerrainPolicy.Vec3(x: 10.0, y: 0, z: 0),
            jump: false,
            fly: false,
            dtSeconds: 0.05
        )
        XCTAssertEqual(paused, flying)
    }

    // MARK: - UnifiedShapeEditorPolicy wiring

    func testUnifiedShapeEditorStateLoadFailureAndRevisionCounter() {
        var state = UnifiedShapeEditorState()
        state.onWearableLoading(slotCode: UnifiedShapeEditorPolicy.shapeTypeCode)
        state.onWearableLoadFailed(slotCode: UnifiedShapeEditorPolicy.shapeTypeCode, reason: "timeout")

        XCTAssertFalse(
            UnifiedShapeEditorPolicy.canSaveInPlace(
                loadState: state.loadState(slotCode: UnifiedShapeEditorPolicy.shapeTypeCode),
                slotDirty: true,
                canModify: true,
                hasRequiredCap: true,
                saving: false,
                syncActive: false
            )
        )
        let recovery = UnifiedShapeEditorPolicy.loadFailureRecovery(
            loadState: state.loadState(slotCode: UnifiedShapeEditorPolicy.shapeTypeCode)
        )
        XCTAssertTrue(recovery.showBanner)
        XCTAssertTrue(recovery.retry)
        XCTAssertTrue(recovery.saveAsCopy)

        var counter = RevisionCounter()
        counter.bumpIfChanged(false)
        XCTAssertEqual(counter.value, 0)
        counter.bumpIfChanged(true)
        XCTAssertEqual(counter.value, 1)
        counter.observeCompletion(5)
        counter.observeCompletion(3)
        XCTAssertEqual(counter.value, 5)
    }
}
