import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Unit tests, parity tests, and repeatable scaling microbenchmarks for
/// `IndexedLRU`, `SharedRenderResourcePool`, and `GpuTextureStore`.
final class IndexedLRUCacheTests: XCTestCase {
    // MARK: - IndexedLRU core behavior

    func testIndexedLRUInsertTouchRemoveAndFreeSlotReuse() {
        var lru = IndexedLRU<String>()
        XCTAssertTrue(lru.isEmpty)
        XCTAssertEqual(lru.count, 0)
        XCTAssertNil(lru.oldestKey)
        XCTAssertNil(lru.newestKey)

        lru.insertOrTouch("a")
        lru.insertOrTouch("b")
        lru.insertOrTouch("c")
        XCTAssertEqual(Array(lru), ["a", "b", "c"])
        XCTAssertEqual(lru.oldestKey, "a")
        XCTAssertEqual(lru.newestKey, "c")

        // Touch head -> moves to tail.
        XCTAssertTrue(lru.touch("a"))
        XCTAssertEqual(Array(lru), ["b", "c", "a"])
        XCTAssertEqual(lru.oldestKey, "b")
        XCTAssertEqual(lru.newestKey, "a")

        // Touch tail -> no-op.
        XCTAssertTrue(lru.touch("a"))
        XCTAssertEqual(Array(lru), ["b", "c", "a"])

        // Touch middle -> moves to tail.
        XCTAssertTrue(lru.touch("c"))
        XCTAssertEqual(Array(lru), ["b", "a", "c"])

        // Touch missing -> returns false, leaves order intact.
        XCTAssertFalse(lru.touch("missing"))
        XCTAssertEqual(Array(lru), ["b", "a", "c"])

        // Remove middle, head, tail and reuse freed slots.
        XCTAssertTrue(lru.remove("a"))
        XCTAssertFalse(lru.contains("a"))
        XCTAssertEqual(Array(lru), ["b", "c"])

        lru.insertOrTouch("d")
        lru.insertOrTouch("e")
        XCTAssertEqual(Array(lru), ["b", "c", "d", "e"])
        XCTAssertEqual(lru.count, 4)

        // Evict oldest while skipping protected key "c".
        var evicted: [String] = []
        lru.evictOldest { key in
            if key == "c" { return .skip }
            if evicted.count == 2 { return .stop }
            evicted.append(key)
            return .remove
        }
        XCTAssertEqual(evicted, ["b", "d"])
        XCTAssertEqual(Array(lru), ["c", "e"])

        lru.removeAll()
        XCTAssertTrue(lru.isEmpty)
        XCTAssertEqual(Array(lru), [])
        XCTAssertNil(lru.oldestKey)
        XCTAssertNil(lru.newestKey)
    }

    // MARK: - SharedRenderResourcePool eviction & protectKey semantics

    private func makeTexture(dim: Int, fill: UInt8, preview: Bool = false) -> PooledTextureData {
        PooledTextureData(
            width: dim,
            height: dim,
            hasAlpha: true,
            levels: [Data(repeating: fill, count: dim * dim * 4)],
            isPreviewMip: preview,
            targetMaxDimension: dim
        )
    }

    private func makeFace(vertexCount: Int = 64) -> MeshFace {
        MeshFace(
            faceIndex: 0,
            positions: Array(repeating: 0, count: vertexCount * 3),
            normals: Array(repeating: 1, count: vertexCount * 3),
            uvs: Array(repeating: 0, count: vertexCount * 2),
            indices: Array(0 ..< vertexCount),
            skinWeights: nil,
            skinJoints: nil
        )
    }

    func testSharedPoolProtectsKeyDuringSlabAttachAndReplacement() {
        // Each 16x16 RGBA texture = 1024 + 128 = 1152 bytes.
        let pool = SharedRenderResourcePool(
            maxTexturePoolBytes: 2500,
            maxGeometryPoolBytes: 4096
        )
        let idA = UUID()
        let idB = UUID()

        let texA = makeTexture(dim: 16, fill: 1)
        let texB = makeTexture(dim: 16, fill: 2)
        pool.putTexture(id: idA, data: texA)
        pool.putTexture(id: idB, data: texB)
        // idA is oldest, idB is newest.
        // Attaching a 1024-byte top-down slab to idA pushes total to 3328 > 2500.
        // idA is protected, so idB (even though newer) must be evicted instead of idA.
        pool.attachMetalTopDownLevel0(
            id: idA,
            expectedData: texA,
            slab: Data(repeating: 0xAA, count: 1024)
        )
        XCTAssertNotNil(pool.peekTexture(id: idA), "Protected idA must survive eviction")
        XCTAssertNil(pool.peekTexture(id: idB), "Unprotected idB must be evicted")
        XCTAssertLessThanOrEqual(pool.texturePoolBytes, 2500)
    }

    func testSharedPoolGeometryLRUEvictionAndTrim() {
        let face = makeFace()
        let singleBytes = SharedRenderResourcePool.estimateGeometryBytes([face])
        // Budget fits 2 entries, not 3.
        let pool = SharedRenderResourcePool(
            maxTexturePoolBytes: 4096,
            maxGeometryPoolBytes: singleBytes * 2 + 16
        )
        let k1 = SharedGeometryKey.mesh(assetId: UUID(), lod: "high_lod", mirrorMask: 0)
        let k2 = SharedGeometryKey.mesh(assetId: UUID(), lod: "high_lod", mirrorMask: 0)
        let k3 = SharedGeometryKey.mesh(assetId: UUID(), lod: "high_lod", mirrorMask: 0)

        pool.putGeometry(key: k1, faces: [face])
        pool.putGeometry(key: k2, faces: [face])
        // Touch k1 so k2 becomes LRU.
        XCTAssertNotNil(pool.getGeometry(key: k1))
        pool.putGeometry(key: k3, faces: [face])

        XCTAssertNotNil(pool.getGeometry(key: k1), "Recently used k1 must remain")
        XCTAssertNil(pool.getGeometry(key: k2), "LRU k2 must be evicted")
        XCTAssertNotNil(pool.getGeometry(key: k3), "Newly inserted k3 must remain")

        // Gentle trim halves budget -> retains only the single most-recently-used entry.
        pool.trimMemory(aggressive: false)
        XCTAssertEqual(pool.geometryCount, 1)
        XCTAssertLessThanOrEqual(pool.geometryPoolBytes, pool.maxGeometryPoolBytes / 2)

        pool.trimMemory(aggressive: true)
        XCTAssertEqual(pool.geometryCount, 0)
        XCTAssertEqual(pool.geometryPoolBytes, 0)
    }

    // MARK: - GpuTextureStore parity with TextureEviction.selectVictims

    /// Reference shadow model backed directly by `TextureEviction.selectVictims`
    /// with deterministic insertion/touch order for tie-breaking parity checks.
    private final class ReferenceGpuTextureModel {
        var budgetBytes: Int64
        var frame: Int64 = 0
        var usedThisFrame: Set<UUID> = []
        /// Maintained in ascending (lastUsedFrame, touchSeq) order.
        var entries: [TextureEviction.Entry] = []

        init(budgetBytes: Int64) {
            self.budgetBytes = budgetBytes
        }

        func beginFrame() {
            usedThisFrame.removeAll()
            frame += 1
        }

        func markUsed(id: UUID) {
            guard let idx = entries.firstIndex(where: { $0.id == id }) else { return }
            let existing = entries.remove(at: idx)
            entries.append(TextureEviction.Entry(id: id, bytes: existing.bytes, lastUsedFrame: frame))
            usedThisFrame.insert(id)
        }

        func noteUpload(id: UUID, levelSizes: [Int]) -> [UUID] {
            let incoming = TextureEviction.gpuBytes(levelSizes: levelSizes)
            let victims = TextureEviction.selectVictims(
                entries: entries,
                incomingBytes: incoming,
                budgetBytes: budgetBytes,
                usedThisFrame: usedThisFrame
            )
            let victimSet = Set(victims)
            entries.removeAll { victimSet.contains($0.id) }
            entries.removeAll { $0.id == id }
            entries.append(TextureEviction.Entry(id: id, bytes: incoming, lastUsedFrame: frame))
            usedThisFrame.insert(id)
            return victims
        }

        func evictAllUnusedThisFrame() -> [UUID] {
            let victims = entries
                .filter { !usedThisFrame.contains($0.id) }
                .sorted { $0.lastUsedFrame < $1.lastUsedFrame }
                .map(\.id)
            let victimSet = Set(victims)
            entries.removeAll { victimSet.contains($0.id) }
            return victims
        }

        var totalBytes: Int64 {
            entries.reduce(0) { $0 + $1.bytes }
        }
    }

    func testGpuTextureStoreParityAcrossReuploadsSameFrameTiesOversizedAndMemoryWarnings() {
        let store = GpuTextureStore()
        store.budgetBytes = 1000
        let ref = ReferenceGpuTextureModel(budgetBytes: 1000)

        let t1 = UUID()
        let t2 = UUID()
        let t3 = UUID()
        let t4 = UUID()
        let t5 = UUID()
        let huge = UUID()

        // Frame 1: upload t1 (300) and t2 (300) in the same frame (same-frame tie).
        store.beginFrame(); ref.beginFrame()
        XCTAssertEqual(store.noteUpload(id: t1, levelSizes: [300]), ref.noteUpload(id: t1, levelSizes: [300]))
        XCTAssertEqual(store.noteUpload(id: t2, levelSizes: [300]), ref.noteUpload(id: t2, levelSizes: [300]))
        XCTAssertEqual(store.textureBytesUsed, ref.totalBytes)

        // Frame 1 re-upload of t1 with larger size (350): must not double-count bytesUsed
        // and must move t1 after t2 in LRU order.
        XCTAssertEqual(store.noteUpload(id: t1, levelSizes: [350]), ref.noteUpload(id: t1, levelSizes: [350]))
        XCTAssertEqual(store.textureBytesUsed, ref.totalBytes)
        XCTAssertEqual(store.textureBytesUsed, 650)

        // Frame 2: upload t3 (300) -> total 950 <= 1000 (under-budget fast path).
        store.beginFrame(); ref.beginFrame()
        XCTAssertEqual(store.noteUpload(id: t3, levelSizes: [300]), ref.noteUpload(id: t3, levelSizes: [300]))
        XCTAssertEqual(store.textureBytesUsed, ref.totalBytes)

        // Frame 3: upload t4 (200) -> over by 150. t2 and t1 were both last used in frame 1,
        // and t2 is older than re-uploaded t1, so t2 must be evicted first.
        store.beginFrame(); ref.beginFrame()
        let ev1 = store.noteUpload(id: t4, levelSizes: [200])
        let refEv1 = ref.noteUpload(id: t4, levelSizes: [200])
        XCTAssertEqual(ev1, [t2])
        XCTAssertEqual(ev1, refEv1)
        XCTAssertEqual(store.textureBytesUsed, ref.totalBytes)

        // Frame 4: mark t1 used, then upload oversized texture (1500 > 1000 budget).
        // Every unused texture (t3 from frame 2, t4 from frame 3) must be evicted in
        // oldest-first order; t1 (usedThisFrame) must survive; huge is admitted.
        store.beginFrame(); ref.beginFrame()
        store.markUsed(id: t1); ref.markUsed(id: t1)
        let evHuge = store.noteUpload(id: huge, levelSizes: [1500])
        let refEvHuge = ref.noteUpload(id: huge, levelSizes: [1500])
        XCTAssertEqual(evHuge, [t3, t4])
        XCTAssertEqual(evHuge, refEvHuge)
        XCTAssertEqual(store.textureBytesUsed, ref.totalBytes)

        // Frame 5: upload t5 (100) -> over budget; evicts t1 (frame 4) and huge (frame 4)
        // in oldest-first order (t1 was touched before huge).
        store.beginFrame(); ref.beginFrame()
        let ev5 = store.noteUpload(id: t5, levelSizes: [100])
        let refEv5 = ref.noteUpload(id: t5, levelSizes: [100])
        XCTAssertEqual(ev5, [t1, huge])
        XCTAssertEqual(ev5, refEv5)
        XCTAssertEqual(store.textureBytesUsed, ref.totalBytes)

        // Frame 6: populate multiple frames, mark one used, then trigger memory warning.
        store.beginFrame(); ref.beginFrame()
        _ = store.noteUpload(id: t1, levelSizes: [200]); _ = ref.noteUpload(id: t1, levelSizes: [200])
        store.beginFrame(); ref.beginFrame()
        _ = store.noteUpload(id: t2, levelSizes: [200]); _ = ref.noteUpload(id: t2, levelSizes: [200])
        store.beginFrame(); ref.beginFrame()
        store.markUsed(id: t1); ref.markUsed(id: t1)
        let warnEvicted = store.evictAllUnusedThisFrame()
        let refWarnEvicted = ref.evictAllUnusedThisFrame()
        XCTAssertEqual(warnEvicted, [t5, t2])
        XCTAssertEqual(warnEvicted, refWarnEvicted)
        XCTAssertEqual(store.textureBytesUsed, ref.totalBytes)
        XCTAssertEqual(store.textureCount, 1)
    }

    // MARK: - Repeatable O(1) Scaling Microbenchmark

    private func elapsedNs(_ body: () -> Void) -> Double {
        let start = DispatchTime.now().uptimeNanoseconds
        body()
        let end = DispatchTime.now().uptimeNanoseconds
        return Double(end &- start)
    }

    /// Baseline O(N) array-scan LRU mimicking the pre-change `SharedRenderResourcePool`
    /// hot path so the benchmark records concrete before-and-after timings.
    private func measureLinearPoolHitNs(residentCount: Int, ops: Int) -> Double {
        var order: [UUID] = (0 ..< residentCount).map { _ in UUID() }
        // Warm up
        let target = order[0]
        order.removeAll { $0 == target }
        order.append(target)

        return elapsedNs {
            for i in 0 ..< ops {
                let key = order[i % min(16, residentCount)]
                order.removeAll { $0 == key }
                order.append(key)
            }
        } / Double(ops)
    }

    /// Current O(1) `SharedRenderResourcePool` cache hit + budget-eviction latency.
    private func measureIndexedPoolOpsNs(residentCount: Int, ops: Int) -> Double {
        let tex = makeTexture(dim: 4, fill: 0x42)
        let entryBytes = SharedRenderResourcePool.estimateTextureBytes(tex)
        let pool = SharedRenderResourcePool(
            maxTexturePoolBytes: entryBytes * Int64(residentCount),
            maxGeometryPoolBytes: 64 * 1024
        )
        let ids: [UUID] = (0 ..< residentCount).map { _ in UUID() }
        for id in ids {
            pool.putTexture(id: id, data: tex)
        }
        // Warm up
        _ = pool.getTexture(id: ids[0])

        let hitNs = elapsedNs {
            for i in 0 ..< ops {
                _ = pool.getTexture(id: ids[i % residentCount])
            }
        }
        // Also exercise O(1) budget evictions (1 eviction per put at full budget).
        let extraIds: [UUID] = (0 ..< ops).map { _ in UUID() }
        let evictNs = elapsedNs {
            for id in extraIds {
                pool.putTexture(id: id, data: tex)
            }
        }
        return (hitNs + evictNs) / Double(ops * 2)
    }

    /// Current O(1) `GpuTextureStore` over-budget upload + eviction latency.
    private func measureGpuStoreUploadNs(residentCount: Int, ops: Int) -> Double {
        let store = GpuTextureStore()
        // Allow residentCount entries of 100 bytes each.
        store.budgetBytes = Int64(residentCount) * 100
        let ids: [UUID] = (0 ..< residentCount).map { _ in UUID() }
        store.beginFrame()
        for id in ids {
            store.noteUpload(id: id, levelSizes: [100])
        }
        // Advance frame so all residentCount entries are eligible for eviction,
        // and advance frame every residentCount/2 uploads so usedThisFrame never
        // saturates the entire resident set at small N.
        let frameStride = max(residentCount / 2, 1)
        let incomingIds: [UUID] = (0 ..< ops).map { _ in UUID() }
        store.beginFrame()
        return elapsedNs {
            for (i, id) in incomingIds.enumerated() {
                if i > 0 && i % frameStride == 0 {
                    store.beginFrame()
                }
                store.noteUpload(id: id, levelSizes: [100])
            }
        } / Double(ops)
    }

    func testIndexedLRUScalingBenchmarkAt100_1000_4000Entries() {
        let sizes = [100, 1_000, 4_000]
        let ops = 400
        var poolPerOpNs: [Int: Double] = [:]
        var storePerOpNs: [Int: Double] = [:]
        var baselinePerOpNs: [Int: Double] = [:]

        // Best-of-3 (min) per size: a single 400-op wall-clock sample flakes
        // under parallel runner load (57.7us/op observed vs a 31.2us threshold
        // on an O(1) store); the min keeps the scaling guard honest, since a
        // linear scan still regresses ~40x in its best sample.
        for n in sizes {
            baselinePerOpNs[n] = (0 ..< 3).map { _ in measureLinearPoolHitNs(residentCount: n, ops: ops) }.min() ?? 0
            poolPerOpNs[n] = (0 ..< 3).map { _ in measureIndexedPoolOpsNs(residentCount: n, ops: ops) }.min() ?? 0
            storePerOpNs[n] = (0 ..< 3).map { _ in measureGpuStoreUploadNs(residentCount: n, ops: ops) }.min() ?? 0
        }

        // Record before-and-after timings in test output for visibility.
        for n in sizes {
            let before = String(format: "%.0f", baselinePerOpNs[n] ?? 0)
            let poolAfter = String(format: "%.0f", poolPerOpNs[n] ?? 0)
            let storeAfter = String(format: "%.0f", storePerOpNs[n] ?? 0)
            print("[IndexedLRU Benchmark] N=\(n): baseline_linear=\(before)ns/op, pool_indexed=\(poolAfter)ns/op, gpu_store_indexed=\(storeAfter)ns/op")
        }

        // Scaling regression guard: N grows 40x from 100 to 4,000.
        // An O(1) implementation stays well below a 10x ratio (allowing generous
        // headroom for debug builds and CPU cache hierarchy effects), whereas an
        // O(N) linear scan or O(N log N) sort would regress by ~40x+.
        let pool100 = max(poolPerOpNs[100] ?? 1, 1_000)
        let pool4000 = poolPerOpNs[4_000] ?? 0
        XCTAssertLessThan(
            pool4000,
            pool100 * 10.0,
            "SharedRenderResourcePool per-op latency scaled super-constantly from N=100 (\(pool100)ns) to N=4000 (\(pool4000)ns)"
        )

        let store100 = max(storePerOpNs[100] ?? 1, 1_000)
        let store4000 = storePerOpNs[4_000] ?? 0
        XCTAssertLessThan(
            store4000,
            store100 * 10.0,
            "GpuTextureStore per-op latency scaled super-constantly from N=100 (\(store100)ns) to N=4000 (\(store4000)ns)"
        )
    }

    func testFlushGatedEvictionDefersOnTimeoutAndRetries() {
        let store = GpuTextureStore()
        let keep = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
        let drop1 = UUID(uuidString: "22222222-3333-4444-5555-666666666666")!
        let drop2 = UUID(uuidString: "33333333-4444-5555-6666-777777777777")!
        for id in [drop1, drop2, keep] {
            store.noteUpload(id: id, levelSizes: [100])
        }
        store.beginFrame()
        store.markUsed(id: keep)
        var flushes = 0
        let deferred = store.evictAllUnusedThisFrame(flushAndWait: {
            flushes += 1
            return false
        })
        XCTAssertEqual(deferred, [])
        XCTAssertEqual(flushes, 1)
        XCTAssertEqual(store.textureCount, 3)
        XCTAssertEqual(store.textureBytesUsed, 300)
        let evicted = store.evictAllUnusedThisFrame(flushAndWait: { true })
        XCTAssertEqual(evicted, [drop1, drop2])
        XCTAssertEqual(store.textureCount, 1)
        XCTAssertEqual(store.textureBytesUsed, 100)
        // No victims left: the flush is not even attempted.
        let none = store.evictAllUnusedThisFrame(flushAndWait: {
            flushes += 1
            return false
        })
        XCTAssertEqual(none, [])
        XCTAssertEqual(flushes, 1)
        // Budget trigger: same deferral, accounting preserved.
        store.budgetBytes = 50
        let budgetDeferred = store.evictFor(incomingBytes: 0,
                                            flushAndWait: { false })
        XCTAssertEqual(budgetDeferred, [])
        XCTAssertEqual(store.textureCount, 1)
        store.beginFrame()
        let budgetEvicted = store.evictFor(incomingBytes: 0,
                                           flushAndWait: { true })
        XCTAssertEqual(budgetEvicted, [keep])
        XCTAssertEqual(store.textureCount, 0)
    }

    func testPipelineFlushGatedEvictionDestroyLoop() {
        let store = GpuTextureStore()
        let keep = UUID(
            uuidString: "11111111-2222-3333-4444-555555555555"
        )!
        let drop = UUID(
            uuidString: "22222222-3333-4444-5555-666666666666"
        )!
        store.noteUpload(id: drop, levelSizes: [100])
        store.noteUpload(id: keep, levelSizes: [100])
        let pipeline = FilamentWorldPipeline(
            sceneStore: SceneStore(), gpuTextures: store
        )
        store.beginFrame()
        store.markUsed(id: keep)
        var destroyed: [UUID] = []
        var flushes = 0
        // Flush timeout: nothing destroyed, accounting kept.
        let deferred = pipeline.evictUnusedTextures(
            flushAndWait: {
                flushes += 1
                return false
            },
            destroy: { destroyed.append($0) }
        )
        XCTAssertEqual(deferred, [])
        XCTAssertEqual(destroyed, [])
        XCTAssertEqual(store.textureCount, 2)
        // Flush succeeds: unused texture destroyed in order,
        // the texture used this frame stays resident.
        let evicted = pipeline.evictUnusedTextures(
            flushAndWait: { true },
            destroy: { destroyed.append($0) }
        )
        XCTAssertEqual(evicted, [drop])
        XCTAssertEqual(destroyed, [drop])
        XCTAssertEqual(store.textureCount, 1)
        // No victims left: the flush is not even attempted.
        let none = pipeline.evictUnusedTextures(
            flushAndWait: {
                flushes += 1
                return false
            },
            destroy: { destroyed.append($0) }
        )
        XCTAssertEqual(none, [])
        XCTAssertEqual(flushes, 1)
    }
}

/// Mirror cycle 1021 (Android 859c4e17): BoM sentinel
/// ids must not be LRU-touched or admitted by the GPU
/// texture store; blank/invisible stay resident.
final class Mirror1021BomGpuStoreTests: XCTestCase {
    func testBomAndNullNeverAdmittedOrProtected() {
        let store = GpuTextureStore()
        store.budgetBytes = 1000
        XCTAssertEqual(
            store.noteUpload(
                id: AvatarTextureSlots.bomHead,
                levelSizes: [100]
            ), []
        )
        XCTAssertEqual(
            store.noteUpload(
                id: AvatarTextureSlots.nullId,
                levelSizes: [100]
            ), []
        )
        XCTAssertEqual(store.textureCount, 0)
        XCTAssertEqual(store.textureBytesUsed, 0)
        // Blank/invisible are real fetchable textures.
        _ = store.noteUpload(
            id: AvatarTextureSlots.blankId,
            levelSizes: [100]
        )
        _ = store.noteUpload(
            id: AvatarTextureSlots.imgInvisible,
            levelSizes: [100]
        )
        XCTAssertEqual(store.textureCount, 2)
        // Ordinary markUsed still protects this frame;
        // BoM/null markUsed protects nothing.
        store.beginFrame()
        store.markUsed(id: AvatarTextureSlots.bomHead)
        store.markUsed(id: AvatarTextureSlots.nullId)
        store.markUsed(id: AvatarTextureSlots.blankId)
        XCTAssertEqual(
            store.evictAllUnusedThisFrame(),
            [AvatarTextureSlots.imgInvisible]
        )
        XCTAssertEqual(store.textureCount, 1)
    }
}

/// Session 1896 (Android c074f03a): active-frame
/// protection must not shield stale null/BoM asset
/// entries; blank/invisible/ordinary stay protected.
final class Session1896ActiveProtectTests: XCTestCase {
    func testSentinelActiveIdsAreNeverProtected() {
        let ordinary = UUID()
        let active: Set<UUID> = [
            AvatarTextureSlots.bomHead,
            AvatarTextureSlots.nullId,
            AvatarTextureSlots.blankId,
            AvatarTextureSlots.imgInvisible,
            ordinary,
        ]
        XCTAssertFalse(
            SharedRenderPoolNullIdPolicy
                .isActiveFrameProtected(
                    AvatarTextureSlots.bomHead,
                    activeIds: active
                )
        )
        XCTAssertFalse(
            SharedRenderPoolNullIdPolicy
                .isActiveFrameProtected(
                    AvatarTextureSlots.nullId,
                    activeIds: active
                )
        )
        XCTAssertTrue(
            SharedRenderPoolNullIdPolicy
                .isActiveFrameProtected(
                    AvatarTextureSlots.blankId,
                    activeIds: active
                )
        )
        XCTAssertTrue(
            SharedRenderPoolNullIdPolicy
                .isActiveFrameProtected(
                    AvatarTextureSlots.imgInvisible,
                    activeIds: active
                )
        )
        XCTAssertTrue(
            SharedRenderPoolNullIdPolicy
                .isActiveFrameProtected(
                    ordinary, activeIds: active
                )
        )
        XCTAssertFalse(
            SharedRenderPoolNullIdPolicy
                .isActiveFrameProtected(
                    UUID(), activeIds: active
                )
        )
    }
}
