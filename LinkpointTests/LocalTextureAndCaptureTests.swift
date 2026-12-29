// Unit tests for LocalTextureRegistry, LocalOverrideTextureFetchSource,
// targeted GPU/pool eviction, MicPcmCaptureBuffer, and CameraTextureCaptureLogic.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class LocalTextureAndCaptureTests: XCTestCase {
    // MARK: - Helpers

    private func makeRgba(width: Int, height: Int, fill: UInt8 = 0xCC) -> Data {
        Data(repeating: fill, count: width * height * 4)
    }

    private func makeFace(textureId: UUID) -> FaceAppearance {
        FaceAppearance(
            textureId: textureId,
            color: [1, 1, 1, 1],
            repeatU: 1,
            repeatV: 1,
            glow: 0,
            offsetU: 0,
            offsetV: 0,
            rotation: 0,
            fullbright: false,
            bump: 0,
            shiny: 0,
            hasMedia: false,
            texGen: 0
        )
    }

    private final class RecordingTextureFetchSource: TextureFetchSource {
        var maxDimension: Int = 512
        var peekedIds: [UUID] = []
        var observedIds: [UUID] = []
        var releasedIds: [UUID] = []
        var remoteTextures: [UUID: PooledTextureData] = [:]

        func peek(id: UUID) -> PooledTextureData? {
            peekedIds.append(id)
            return remoteTextures[id]
        }

        func peekMip(id: UUID) -> PooledTextureData? {
            peekedIds.append(id)
            return remoteTextures[id]
        }

        func hasAny(id: UUID) -> Bool {
            remoteTextures[id] != nil
        }

        func release(id: UUID) {
            releasedIds.append(id)
        }

        func releaseMip(id: UUID) {
            releasedIds.append(id)
        }

        @discardableResult
        func observeFullAsync(
            id: UUID,
            targetMaxDimension: Int,
            highPriority: Bool,
            onReady: @escaping (PooledTextureData) -> Void,
            onFailed: @escaping () -> Void
        ) -> Bool {
            observedIds.append(id)
            if let data = remoteTextures[id] {
                onReady(data)
                return true
            }
            onFailed()
            return false
        }

        @discardableResult
        func observeMipAsync(
            id: UUID,
            targetMaxDimension: Int,
            onReady: @escaping (PooledTextureData) -> Void,
            onFailed: @escaping () -> Void
        ) -> Bool {
            observedIds.append(id)
            if let data = remoteTextures[id] {
                onReady(data)
                return true
            }
            onFailed()
            return false
        }
    }

    // MARK: - Synthetic UUID Namespace & Guards

    func testSyntheticUuidNamespaceAndGuards() throws {
        let registry = LocalTextureRegistry()
        let result = registry.register(
            displayName: "Brick",
            width: 64,
            height: 64,
            rgbaBytes: makeRgba(width: 64, height: 64),
            hasAlpha: false
        )
        let localId = try XCTUnwrap(result?.entry.id)
        let serverId = UUID()

        XCTAssertTrue(LocalTextureRegistry.isLocalTextureId(localId))
        XCTAssertFalse(LocalTextureRegistry.isLocalTextureId(serverId))
        XCTAssertFalse(LocalTextureRegistry.isLocalTextureId(FaceAppearance.nullId))
        XCTAssertFalse(LocalTextureRegistry.isLocalTextureId(FaceAppearance.blankId))

        let gltfWithLocal = "{\"images\":[{\"uri\":\"\(localId.uuidString.lowercased())\"}]}"
        let gltfClean = "{\"images\":[{\"uri\":\"\(serverId.uuidString.lowercased())\"}]}"
        XCTAssertTrue(LocalTextureRegistry.containsSyntheticUuid(in: gltfWithLocal))
        XCTAssertFalse(LocalTextureRegistry.containsSyntheticUuid(in: gltfClean))

        let pbrWithLocal = BuildStudioPbrEditorState(baseColorTextureId: localId, hasOverrides: true)
        let pbrClean = BuildStudioPbrEditorState(baseColorTextureId: serverId, hasOverrides: true)
        XCTAssertTrue(LocalTextureRegistry.containsSyntheticUuid(in: pbrWithLocal))
        XCTAssertFalse(LocalTextureRegistry.containsSyntheticUuid(in: pbrClean))
    }

    // MARK: - Registry Memory Bounds & Face Restore Tracking

    func testRegistryEnforcesEntryAndByteCapsAndRestoresFaces() throws {
        var evictedFaceRestores: [LocalTextureFaceRestore] = []
        let registry = LocalTextureRegistry(
            maxEntries: 2,
            maxTotalBytes: 64 * 64 * 4 * 2,
            onEvictedFaces: { evictedFaceRestores.append(contentsOf: $0) }
        )

        let first = registry.register(
            displayName: "One",
            width: 64,
            height: 64,
            rgbaBytes: makeRgba(width: 64, height: 64, fill: 0x11),
            hasAlpha: false
        )
        let firstId = try XCTUnwrap(first?.entry.id)
        let originalServerId = UUID()
        XCTAssertTrue(
            registry.bindFace(
                localId: 101,
                faceIndex: 2,
                localTextureId: firstId,
                originalServerTextureId: originalServerId
            )
        )

        let second = registry.register(
            displayName: "Two",
            width: 64,
            height: 64,
            rgbaBytes: makeRgba(width: 64, height: 64, fill: 0x22),
            hasAlpha: false
        )
        XCTAssertNotNil(second)
        XCTAssertEqual(registry.count, 2)

        // Third registration exceeds maxEntries=2 and must evict oldest ("One") + restore face 2.
        let third = registry.register(
            displayName: "Three",
            width: 64,
            height: 64,
            rgbaBytes: makeRgba(width: 64, height: 64, fill: 0x33),
            hasAlpha: false
        )
        XCTAssertEqual(third?.evictedTextureIds, [firstId])
        XCTAssertEqual(registry.count, 2)
        XCTAssertNil(registry.entry(for: firstId))
        XCTAssertEqual(
            evictedFaceRestores,
            [LocalTextureFaceRestore(localId: 101, faceIndex: 2, originalServerTextureId: originalServerId)]
        )

        // Aggressive memory trim clears everything.
        let trim = registry.trimMemory(aggressive: true)
        XCTAssertEqual(trim.evictedTextureIds.count, 2)
        XCTAssertEqual(registry.count, 0)
        XCTAssertEqual(registry.totalResidentBytes, 0)
    }

    func testRegistryRejectsNonPowerOfTwoOrMismatchedByteCount() {
        let registry = LocalTextureRegistry()
        XCTAssertNil(
            registry.register(
                displayName: "BadDim",
                width: 100,
                height: 100,
                rgbaBytes: makeRgba(width: 100, height: 100),
                hasAlpha: false
            )
        )
        XCTAssertNil(
            registry.register(
                displayName: "BadLen",
                width: 64,
                height: 64,
                rgbaBytes: Data(repeating: 0, count: 10),
                hasAlpha: false
            )
        )
        XCTAssertEqual(registry.count, 0)
    }

    // MARK: - ObjectImage Sanitization & Promotion

    func testSanitizeForSimulatorReplacesSyntheticUuidsWithOriginalServerUuid() throws {
        let registry = LocalTextureRegistry()
        let firstLocal = try XCTUnwrap(
            registry.register(
                displayName: "First",
                width: 64,
                height: 64,
                rgbaBytes: makeRgba(width: 64, height: 64),
                hasAlpha: false
            )?.entry.id
        )
        let secondLocal = try XCTUnwrap(
            registry.register(
                displayName: "Second",
                width: 64,
                height: 64,
                rgbaBytes: makeRgba(width: 64, height: 64),
                hasAlpha: false
            )?.entry.id
        )

        let originalDefaultServerId = UUID()
        let originalFace3ServerId = UUID()
        registry.bindFace(
            localId: 77,
            faceIndex: -1,
            localTextureId: firstLocal,
            originalServerTextureId: originalDefaultServerId
        )
        // Re-binding face 3 twice must preserve earliest original server UUID.
        registry.bindFace(
            localId: 77,
            faceIndex: 3,
            localTextureId: firstLocal,
            originalServerTextureId: originalFace3ServerId
        )
        registry.bindFace(
            localId: 77,
            faceIndex: 3,
            localTextureId: secondLocal,
            originalServerTextureId: firstLocal
        )

        let rawEntry = TextureEntry(
            defaultFace: makeFace(textureId: firstLocal),
            faces: [3: makeFace(textureId: secondLocal)]
        )
        XCTAssertTrue(LocalTextureRegistry.containsSyntheticUuid(in: rawEntry))

        let sanitized = registry.sanitizeForSimulator(localId: 77, textureEntry: rawEntry)
        XCTAssertFalse(LocalTextureRegistry.containsSyntheticUuid(in: sanitized))
        XCTAssertEqual(sanitized.defaultFace.textureId, originalDefaultServerId)
        XCTAssertEqual(sanitized.face(3).textureId, originalFace3ServerId)

        // Promote secondLocal to a confirmed server UUID.
        let uploadedServerId = UUID()
        let promotions = registry.promoteTexture(secondLocal, toServerAssetId: uploadedServerId)
        XCTAssertEqual(
            promotions,
            [LocalTextureFacePromotion(localId: 77, faceIndex: 3, serverAssetId: uploadedServerId)]
        )
        XCTAssertNil(registry.entry(for: secondLocal))
    }

    @MainActor
    func testPromoteLocalTextureRefusalKeepsEntryRevisionAndGpu() throws {
        // Session 1839: refused / unknown promotions are
        // no-ops (no GPU eviction, no revision bump); a
        // real promotion still consumes entry + bindings.
        let store = CommerceInventoryStore()
        var evicted: [Set<UUID>] = []
        store.onLocalTexturesEvicted = { evicted.append($0) }
        let entryId = try XCTUnwrap(
            store.registerLocalTexture(
                displayName: "Preview",
                width: 64,
                height: 64,
                rgbaBytes: makeRgba(width: 64, height: 64),
                hasAlpha: false
            )?.entry.id
        )
        XCTAssertTrue(
            store.applyLocalTextureToFace(
                localId: 77,
                faceIndex: 3,
                localTextureId: entryId,
                originalServerTextureId: UUID()
            )
        )
        let otherLocalId = try XCTUnwrap(
            store.registerLocalTexture(
                displayName: "Other",
                width: 64,
                height: 64,
                rgbaBytes: makeRgba(width: 64, height: 64),
                hasAlpha: false
            )?.entry.id
        )
        let revisionBefore = store.localTextureRevision
        // Server id in the synthetic local namespace: refused.
        XCTAssertTrue(
            store.promoteLocalTexture(entryId, toServerAssetId: otherLocalId).isEmpty
        )
        // Unknown local id: no-op.
        XCTAssertTrue(
            store.promoteLocalTexture(UUID(), toServerAssetId: UUID()).isEmpty
        )
        XCTAssertNotNil(store.localTextureRegistry.entry(for: entryId))
        XCTAssertEqual(store.localTextureRevision, revisionBefore)
        XCTAssertTrue(evicted.isEmpty)
        let promotions = store.promoteLocalTexture(entryId, toServerAssetId: UUID())
        XCTAssertEqual(promotions.count, 1)
        XCTAssertNil(store.localTextureRegistry.entry(for: entryId))
        XCTAssertEqual(evicted, [[entryId]])
    }

    // MARK: - LocalOverrideTextureFetchSource

    func testLocalOverrideTextureFetchSourceNeverForwardsSyntheticUuidsToNetwork() throws {
        let registry = LocalTextureRegistry()
        let wrapped = RecordingTextureFetchSource()
        let overrideSource = LocalOverrideTextureFetchSource(wrapped: wrapped, registry: registry)

        let localId = try XCTUnwrap(
            registry.register(
                displayName: "Grass",
                width: 64,
                height: 64,
                rgbaBytes: makeRgba(width: 64, height: 64, fill: 0x55),
                hasAlpha: false
            )?.entry.id
        )
        let remoteId = UUID()
        let remoteData = PooledTextureData(
            width: 64,
            height: 64,
            hasAlpha: false,
            levels: [makeRgba(width: 64, height: 64, fill: 0xAA)],
            isPreviewMip: false,
            targetMaxDimension: 64
        )
        wrapped.remoteTextures[remoteId] = remoteData

        // Local texture resolves synchronously without touching wrapped fetcher.
        XCTAssertTrue(overrideSource.hasAny(id: localId))
        XCTAssertNotNil(overrideSource.peek(id: localId))
        var receivedLocal: PooledTextureData?
        let observedLocal = overrideSource.observeFullAsync(
            id: localId,
            targetMaxDimension: 64,
            highPriority: true,
            onReady: { receivedLocal = $0 },
            onFailed: { XCTFail("Expected local texture to resolve") }
        )
        XCTAssertTrue(observedLocal)
        XCTAssertEqual(receivedLocal?.width, 64)
        XCTAssertTrue(wrapped.peekedIds.isEmpty)
        XCTAssertTrue(wrapped.observedIds.isEmpty)

        // Evicted synthetic UUID fails locally and is still NEVER forwarded to wrapped fetcher.
        registry.removeTexture(localId)
        var failedEvicted = false
        _ = overrideSource.observeFullAsync(
            id: localId,
            targetMaxDimension: 64,
            highPriority: true,
            onReady: { _ in XCTFail("Expected evicted local texture to fail") },
            onFailed: { failedEvicted = true }
        )
        XCTAssertTrue(failedEvicted)
        XCTAssertTrue(wrapped.observedIds.isEmpty)

        // Non-local remote UUID delegates to wrapped fetcher normally.
        XCTAssertEqual(overrideSource.peek(id: remoteId), remoteData)
        XCTAssertEqual(wrapped.peekedIds, [remoteId])
    }

    // MARK: - Targeted GPU & Pool Eviction

    func testTargetedPoolAndUploadDriverEvictionPreservesUnrelatedSceneTextures() throws {
        let registry = LocalTextureRegistry()
        let localId = try XCTUnwrap(
            registry.register(
                displayName: "LocalPatch",
                width: 64,
                height: 64,
                rgbaBytes: makeRgba(width: 64, height: 64),
                hasAlpha: false
            )?.entry.id
        )
        let sceneId = UUID()
        let wrapped = RecordingTextureFetchSource()
        wrapped.remoteTextures[sceneId] = PooledTextureData(
            width: 64,
            height: 64,
            hasAlpha: false,
            levels: [makeRgba(width: 64, height: 64, fill: 0x77)],
            isPreviewMip: false,
            targetMaxDimension: 64
        )
        let fetcher = LocalOverrideTextureFetchSource(wrapped: wrapped, registry: registry)
        let driver = WorldTextureUploadDriver<String>(
            maxTexturePoolBytes: 8 * 1024 * 1024,
            maxResidentGpuTextures: 16,
            maxGpuTextureUploadsPerFrame: 8
        )
        driver.isSceneActive = true

        _ = driver.resolveTexture(id: localId, fetcher: fetcher, priorityTier: 0, distanceSq: 1, targetMaxDimension: 64)
        _ = driver.resolveTexture(id: sceneId, fetcher: fetcher, priorityTier: 0, distanceSq: 1, targetMaxDimension: 64)
        driver.pumpAndUpload(
            fetcher: fetcher,
            canContinue: { true },
            createTexture: { width, height, _ in "gpu:\(width)x\(height)" }
        )

        XCTAssertNotNil(driver.gpuTextures[localId])
        XCTAssertNotNil(driver.gpuTextures[sceneId])

        var destroyedIds: [UUID] = []
        let evicted = driver.evictLocalTextures { id, _ in
            destroyedIds.append(id)
        }
        XCTAssertTrue(evicted.contains(localId))
        XCTAssertFalse(evicted.contains(sceneId))
        XCTAssertEqual(destroyedIds, [localId])
        XCTAssertNil(driver.gpuTextures[localId])
        XCTAssertNotNil(driver.gpuTextures[sceneId])
    }

    // MARK: - MicPcmCaptureBuffer & Camera Power-of-Two Sizing

    func testMicPcmCaptureBufferEnforces30SecondCapAndValidWavHeader() throws {
        let buffer = MicPcmCaptureBuffer(sampleRateHz: 44_100, maxDurationSec: 30.0)
        XCTAssertEqual(buffer.maxSamples, 1_323_000)

        let oneSecondChunk = [Int16](repeating: 4_096, count: 44_100)
        for _ in 0 ..< 30 {
            XCTAssertEqual(buffer.append(oneSecondChunk), 44_100)
        }
        XCTAssertTrue(buffer.isFull)
        XCTAssertEqual(buffer.sampleCount, 1_323_000)
        XCTAssertEqual(buffer.append(oneSecondChunk), 0)

        let rmsLevel = MicPcmCaptureBuffer.computeNormalizedLevel(oneSecondChunk)
        XCTAssertGreaterThan(rmsLevel, 0.0)
        XCTAssertLessThanOrEqual(rmsLevel, 1.0)
        XCTAssertEqual(MicPcmCaptureBuffer.computeNormalizedLevel([]), 0.0)

        let shortSamples: [Int16] = [0, 1_000, -1_000, 32_767, -32_768]
        let wavData = MicPcmCaptureBuffer.encodePcm16MonoToWav(shortSamples, sampleRateHz: 44_100)
        let header = try XCTUnwrap(MicPcmCaptureBuffer.parseWavHeader(wavData))
        XCTAssertEqual(header.audioFormat, 1)
        XCTAssertEqual(header.channelCount, 1)
        XCTAssertEqual(header.sampleRateHz, 44_100)
        XCTAssertEqual(header.byteRate, 88_200)
        XCTAssertEqual(header.blockAlign, 2)
        XCTAssertEqual(header.bitsPerSample, 16)
        XCTAssertEqual(header.dataSizeBytes, UInt32(shortSamples.count * 2))
        XCTAssertEqual(wavData.count, MicPcmCaptureBuffer.wavHeaderSizeBytes + shortSamples.count * 2)
    }

    func testCameraNearestPowerOfTwoDimension() {
        XCTAssertEqual(CameraTextureCaptureLogic.nearestPowerOfTwoDimension(32), 64)
        XCTAssertEqual(CameraTextureCaptureLogic.nearestPowerOfTwoDimension(200), 256)
        XCTAssertEqual(CameraTextureCaptureLogic.nearestPowerOfTwoDimension(512), 512)
        XCTAssertEqual(CameraTextureCaptureLogic.nearestPowerOfTwoDimension(900), 1024)
        XCTAssertEqual(CameraTextureCaptureLogic.nearestPowerOfTwoDimension(2048, maxDimension: 512), 512)
    }
}

// Session 2025: local RGBA isFullyTransparent
// (Android 1990ff57 numbers/semantics verbatim).
final class LocalTextureFullyTransparentTests: XCTestCase {
    private func solidRgba(
        width: Int, height: Int, alpha: UInt8
    ) -> Data {
        var data = Data()
        data.reserveCapacity(width * height * 4)
        for _ in 0 ..< (width * height) {
            data.append(contentsOf: [210, 160, 130, alpha])
        }
        return data
    }

    func testScanSemantics() {
        // All-zero alpha + hasAlpha: fully transparent
        // (classic alpha wearable BoM composite).
        XCTAssertTrue(LocalTextureRegistry
            .isRgbaFullyTransparent(
                solidRgba(width: 16, height: 16, alpha: 0),
                hasAlpha: true))
        // Zero alpha bytes but flag off: false.
        XCTAssertFalse(LocalTextureRegistry
            .isRgbaFullyTransparent(
                solidRgba(width: 16, height: 16, alpha: 0),
                hasAlpha: false))
        // Opaque: false regardless of flag.
        XCTAssertFalse(LocalTextureRegistry
            .isRgbaFullyTransparent(
                solidRgba(width: 16, height: 16, alpha: 255),
                hasAlpha: true))
        // Under one pixel: false.
        XCTAssertFalse(LocalTextureRegistry
            .isRgbaFullyTransparent(
                Data([0, 0, 0]), hasAlpha: true))
        XCTAssertFalse(LocalTextureRegistry
            .isRgbaFullyTransparent(
                Data(), hasAlpha: true))
    }

    func testSingleNonZeroAlphaPixelDefeatsScan() {
        var partial = solidRgba(width: 16, height: 16, alpha: 0)
        partial[(16 * 16 - 1) * 4 + 3] = 128
        XCTAssertFalse(LocalTextureRegistry
            .isRgbaFullyTransparent(partial, hasAlpha: true))
    }

    func testRegisterComputesVerdictOnEntryAndData() throws {
        let registry = LocalTextureRegistry()
        let clear = try XCTUnwrap(registry.register(
            displayName: "Clear Alpha BoM",
            width: 16, height: 16,
            rgbaBytes: solidRgba(width: 16, height: 16, alpha: 0),
            hasAlpha: true))
        XCTAssertTrue(clear.entry.hasAlpha)
        XCTAssertTrue(clear.entry.isFullyTransparent)
        XCTAssertTrue(clear.entry.textureData.isFullyTransparent)
        let resolved = try XCTUnwrap(
            registry.resolveTextureData(id: clear.entry.id))
        XCTAssertTrue(resolved.isFullyTransparent)

        let noFlag = try XCTUnwrap(registry.register(
            displayName: "Opaque Flagged Zero Alpha",
            width: 16, height: 16,
            rgbaBytes: solidRgba(width: 16, height: 16, alpha: 0),
            hasAlpha: false))
        XCTAssertFalse(noFlag.entry.isFullyTransparent)

        let opaque = try XCTUnwrap(registry.register(
            displayName: "Opaque Skin",
            width: 16, height: 16,
            rgbaBytes: solidRgba(
                width: 16, height: 16, alpha: 255),
            hasAlpha: true))
        XCTAssertFalse(opaque.entry.isFullyTransparent)
    }

    // MARK: - In-Place Hot-Reload (`updatePixels`) & BoM Channel Overrides

    func testUpdatePixelsIncrementsContentVersionPreservesBindingsAndEnforcesMemoryCaps() throws {
        // Cap allows 1 x 128x128 RGBA8 (65,536 bytes) plus 1 x 64x64 RGBA8 (16,384 bytes) = 81,920 bytes,
        // so upgrading the second entry from 64x64 to 128x128 must evict the first entry while protecting the edited entry.
        let registry = LocalTextureRegistry(
            maxEntries: 4,
            maxTotalBytes: 90_000
        )

        let older = try XCTUnwrap(
            registry.register(
                displayName: "Older",
                width: 64,
                height: 64,
                rgbaBytes: makeRgba(width: 64, height: 64, fill: 0x10),
                hasAlpha: false
            )
        )
        let edited = try XCTUnwrap(
            registry.register(
                displayName: "Head Tattoo",
                width: 64,
                height: 64,
                rgbaBytes: makeRgba(width: 64, height: 64, fill: 0x20),
                hasAlpha: true,
                pngBytes: Data([0x89, 0x50, 0x4E, 0x47])
            )
        )
        XCTAssertEqual(edited.entry.contentVersion, 1)

        let originalServerId = UUID()
        XCTAssertTrue(
            registry.bindFace(
                localId: 500,
                faceIndex: 1,
                localTextureId: edited.entry.id,
                originalServerTextureId: originalServerId
            )
        )
        XCTAssertTrue(
            registry.bindBomChannel(
                bakedSlot: BakedTextureChannel.head.teSlot,
                localTextureId: edited.entry.id
            )
        )

        // Growing edited entry to 128x128 (65,536 bytes) + older (16,384 bytes) + PNG exceeds 90,000 bytes -> evicts older, never edited.
        let updated = try XCTUnwrap(
            registry.updatePixels(
                localTextureId: edited.entry.id,
                width: 128,
                height: 128,
                rgbaBytes: makeRgba(width: 128, height: 128, fill: 0x7F),
                hasAlpha: true,
                pngBytes: Data(repeating: 0xAB, count: 16_000)
            )
        )

        XCTAssertEqual(updated.entry.id, edited.entry.id)
        XCTAssertEqual(updated.entry.displayName, "Head Tattoo")
        XCTAssertEqual(updated.entry.createdAtMs, edited.entry.createdAtMs)
        XCTAssertEqual(updated.entry.contentVersion, 2)
        XCTAssertEqual(updated.entry.width, 128)
        XCTAssertEqual(updated.entry.height, 128)
        XCTAssertEqual(updated.evictedTextureIds, [older.entry.id])
        XCTAssertNotNil(registry.entry(for: edited.entry.id))
        XCTAssertNil(registry.entry(for: older.entry.id))

        // Prim-face and BoM bindings are preserved in place across updatePixels.
        XCTAssertEqual(
            registry.bindingForFace(localId: 500, faceIndex: 1)?.localTextureId,
            edited.entry.id
        )
        XCTAssertEqual(
            registry.resolveBomOverride(bakedSlot: BakedTextureChannel.head.teSlot),
            edited.entry.id
        )

        // Invalid dimensions or byte counts are rejected without mutating the existing entry.
        XCTAssertNil(
            registry.updatePixels(
                localTextureId: edited.entry.id,
                width: 100,
                height: 100,
                rgbaBytes: makeRgba(width: 100, height: 100),
                hasAlpha: true
            )
        )
        XCTAssertEqual(registry.entry(for: edited.entry.id)?.contentVersion, 2)
    }

    func testBomChannelOverridesRestrictTo11BakedSlotsAndCleanupOnRemoveAndClear() throws {
        var clearedSlotsLog: [[Int]] = []
        let registry = LocalTextureRegistry(onClearedBomSlots: { clearedSlotsLog.append($0) })
        let entry = try XCTUnwrap(
            registry.register(
                displayName: "Skin Draft",
                width: 64,
                height: 64,
                rgbaBytes: makeRgba(width: 64, height: 64),
                hasAlpha: true
            )
        ).entry

        // Non-baked TE slot (e.g. wearable slot 0 or invalid 99) must be rejected.
        XCTAssertFalse(registry.bindBomChannel(bakedSlot: 0, localTextureId: entry.id))
        XCTAssertFalse(registry.bindBomChannel(bakedSlot: 99, localTextureId: entry.id))
        // Non-synthetic UUID must be rejected.
        XCTAssertFalse(registry.bindBomChannel(bakedSlot: BakedTextureChannel.head.teSlot, localTextureId: UUID()))

        // All 11 canonical BakedTextureChannel TE slots must bind and resolve cleanly.
        for channel in BakedTextureChannel.allCases {
            XCTAssertTrue(registry.bindBomChannel(bakedSlot: channel.teSlot, localTextureId: entry.id))
            XCTAssertEqual(registry.resolveBomOverride(bakedSlot: channel.teSlot), entry.id)
        }
        XCTAssertEqual(registry.bomBindingsForTexture(entry.id).count, 11)

        // Unbind a single slot.
        XCTAssertTrue(registry.unbindBomChannel(bakedSlot: BakedTextureChannel.head.teSlot))
        XCTAssertNil(registry.resolveBomOverride(bakedSlot: BakedTextureChannel.head.teSlot))
        XCTAssertEqual(registry.bomBindingsForTexture(entry.id).count, 10)

        // Clear removes all remaining BoM bindings and fires onClearedBomSlots.
        let clearedIds = registry.clear()
        XCTAssertEqual(clearedIds, [entry.id])
        XCTAssertTrue(registry.activeBomBindings.isEmpty)
        XCTAssertEqual(clearedSlotsLog.last?.count, 10)
    }

    func testAvatarAppearanceResolverPrioritizesClientOnlyBomOverride() throws {
        let registry = LocalTextureRegistry()
        let localId = try XCTUnwrap(
            registry.register(
                displayName: "Local Head",
                width: 64,
                height: 64,
                rgbaBytes: makeRgba(width: 64, height: 64),
                hasAlpha: true
            )
        ).entry.id
        XCTAssertTrue(registry.bindBomChannel(bakedSlot: AvatarTextureSlots.headBaked, localTextureId: localId))

        let serverBakedHead = UUID()
        let serverBakedUpper = UUID()
        let appearance = AvatarAppearanceSnapshot(
            stateBakedTextureIds: [
                AvatarTextureSlots.headBaked: serverBakedHead,
                AvatarTextureSlots.upperBaked: serverBakedUpper,
            ],
            animationIds: []
        )

        // Head resolves to client-only local override before server baked UUID.
        let resolvedHead = AvatarAppearanceResolver.resolveTexture(
            AvatarTextureSlots.bomHead,
            appearance: appearance,
            avatarFaceTextures: nil,
            localBomOverrideResolver: { slot in registry.resolveBomOverride(bakedSlot: slot) }
        )
        XCTAssertTrue(resolvedHead.isBom)
        XCTAssertEqual(resolvedHead.bomSlot, AvatarTextureSlots.headBaked)
        XCTAssertEqual(resolvedHead.textureId, localId)

        // Upper (not overridden) falls back to server baked UUID.
        let resolvedUpper = AvatarAppearanceResolver.resolveTexture(
            AvatarTextureSlots.bomUpper,
            appearance: appearance,
            avatarFaceTextures: nil,
            localBomOverrideResolver: { slot in registry.resolveBomOverride(bakedSlot: slot) }
        )
        XCTAssertTrue(resolvedUpper.isBom)
        XCTAssertEqual(resolvedUpper.textureId, serverBakedUpper)
    }

    // MARK: - StylusStrokeEngine & Hot-Reload Throttler

    func testStylusStrokeEnginePressureTiltPalmRejectionAndBoundedHistory() throws {
        let engine = StylusStrokeEngine(maxHistorySteps: 3)
        let config = SketchBrushConfig(colorArgb: 0xFFE6_3946, baseRadiusPx: 10, baseOpacity: 1.0, isEraser: false)

        // Pressure and tilt modulate radius and opacity smoothly.
        let lightVertical = StylusStrokeEngine.computeStrokePoint(
            sample: StylusPointerSample(x: 10, y: 10, pressure: 0.1, tilt: 0, toolType: .stylus),
            config: config
        )
        let heavyVertical = StylusStrokeEngine.computeStrokePoint(
            sample: StylusPointerSample(x: 20, y: 20, pressure: 1.0, tilt: 0, toolType: .stylus),
            config: config
        )
        let heavyTilted = StylusStrokeEngine.computeStrokePoint(
            sample: StylusPointerSample(x: 30, y: 30, pressure: 1.0, tilt: Float.pi / 3.0, toolType: .stylus),
            config: config
        )
        XCTAssertGreaterThan(heavyVertical.radiusPx, lightVertical.radiusPx)
        XCTAssertGreaterThan(heavyVertical.opacity, lightVertical.opacity)
        XCTAssertGreaterThan(heavyTilted.radiusPx, heavyVertical.radiusPx)
        XCTAssertLessThan(heavyTilted.opacity, heavyVertical.opacity)

        // Palm rejection: finger touches while stylus is down are rejected; after stylus lifts, finger pans/zooms.
        XCTAssertEqual(engine.routePointer(phase: .began, toolType: .stylus, pointerCount: 1), .draw)
        XCTAssertEqual(engine.routePointer(phase: .began, toolType: .finger, pointerCount: 2), .rejectPalm)
        XCTAssertEqual(engine.routePointer(phase: .ended, toolType: .stylus, pointerCount: 0), .draw)
        XCTAssertEqual(engine.routePointer(phase: .began, toolType: .finger, pointerCount: 1), .panZoom)

        // Hardware eraser & primary side button trigger effective eraser mode.
        XCTAssertTrue(
            StylusStrokeEngine.isEffectiveEraser(toolType: .eraser, isPrimaryButtonPressed: false, config: config)
        )
        XCTAssertTrue(
            StylusStrokeEngine.isEffectiveEraser(toolType: .stylus, isPrimaryButtonPressed: true, config: config)
        )

        // Bounded undo/redo history (cap = 3) and reversible clearAll.
        for idx in 0 ..< 5 {
            engine.beginStroke(
                sample: StylusPointerSample(x: Float(idx * 10), y: 10, pressure: 0.8, toolType: .stylus),
                config: config
            )
            _ = engine.appendSamples(
                [StylusPointerSample(x: Float(idx * 10 + 5), y: 15, pressure: 0.8, toolType: .stylus)],
                config: config
            )
            XCTAssertNotNil(engine.endStroke())
        }
        XCTAssertEqual(engine.committedStrokes.count, 3)
        XCTAssertTrue(engine.canUndo)
        XCTAssertFalse(engine.canRedo)

        XCTAssertTrue(engine.undo())
        XCTAssertEqual(engine.committedStrokes.count, 2)
        XCTAssertTrue(engine.canRedo)

        XCTAssertTrue(engine.redo())
        XCTAssertEqual(engine.committedStrokes.count, 3)

        XCTAssertTrue(engine.clearAll())
        XCTAssertEqual(engine.committedStrokes.count, 0)
        XCTAssertTrue(engine.undo())
        XCTAssertEqual(engine.committedStrokes.count, 3)
    }

    func testLocalTextureHotReloadThrottlerDebounceAndStrokeEndFlush() {
        var nowMs: Int64 = 1_000
        let throttler = LocalTextureHotReloadThrottler(minIntervalMs: 250, clockMs: { nowMs })

        XCTAssertFalse(throttler.shouldFlushMidStroke())
        throttler.markDirty()
        XCTAssertTrue(throttler.shouldFlushMidStroke())
        throttler.recordFlushed()

        throttler.markDirty()
        nowMs = 1_100
        XCTAssertFalse(throttler.shouldFlushMidStroke())
        XCTAssertTrue(throttler.shouldFlushOnStrokeEnd())

        nowMs = 1_250
        XCTAssertTrue(throttler.shouldFlushMidStroke())
        throttler.recordFlushed()
        XCTAssertFalse(throttler.shouldFlushOnStrokeEnd())

        throttler.recordFlushFailed()
        XCTAssertTrue(throttler.shouldFlushOnStrokeEnd())
    }

    // MARK: - SecondLifeUvTemplates

    func testSecondLifeUvTemplatesNormalizedPolylinesAndSlotMapping() {
        XCTAssertTrue(SecondLifeUvTemplates.polylines(for: .none).isEmpty)

        for overlay in [SecondLifeUvOverlay.head, .upper, .lower] {
            let polylines = SecondLifeUvTemplates.polylines(for: overlay)
            XCTAssertFalse(polylines.isEmpty, "Expected polylines for \(overlay)")
            for polyline in polylines {
                XCTAssertGreaterThanOrEqual(polyline.points.count, 2)
                for pt in polyline.points {
                    XCTAssertGreaterThanOrEqual(pt.u, 0)
                    XCTAssertLessThanOrEqual(pt.u, 1)
                    XCTAssertGreaterThanOrEqual(pt.v, 0)
                    XCTAssertLessThanOrEqual(pt.v, 1)
                }
            }
        }

        XCTAssertEqual(SecondLifeUvOverlay.fromBakedSlot(AvatarTextureSlots.headBaked), .head)
        XCTAssertEqual(SecondLifeUvOverlay.fromBakedSlot(AvatarTextureSlots.upperBaked), .upper)
        XCTAssertEqual(SecondLifeUvOverlay.fromBakedSlot(AvatarTextureSlots.lowerBaked), .lower)
        XCTAssertEqual(SecondLifeUvOverlay.fromBakedSlot(AvatarTextureSlots.eyesBaked), .none)
        XCTAssertEqual(SecondLifeUvOverlay.fromChannel(.head), .head)
        XCTAssertEqual(SecondLifeUvOverlay.fromChannel(.upper), .upper)
        XCTAssertEqual(SecondLifeUvOverlay.fromChannel(.lower), .lower)
        XCTAssertEqual(SecondLifeUvOverlay.fromChannel(.aux1), .none)
    }
}
