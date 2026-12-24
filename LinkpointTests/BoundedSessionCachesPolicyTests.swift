import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class BoundedSessionCachesPolicyTests: XCTestCase {
    func testExactCaps() {
        XCTAssertEqual(SessionCacheCaps.objectProperties, 4096)
        XCTAssertEqual(SessionCacheCaps.objectOwners, 4096)
        XCTAssertEqual(SessionCacheCaps.groupOwnedObjects, 4096)
        XCTAssertEqual(SessionCacheCaps.requestedObjectProps, 8192)
        XCTAssertEqual(SessionCacheCaps.landmarkAssets, 512)
        XCTAssertEqual(SessionCacheCaps.knownNames, 8192)
        XCTAssertEqual(SessionCacheCaps.requestedNames, 8192)
        XCTAssertEqual(SessionCacheCaps.groupNames, 2048)
        XCTAssertEqual(SessionCacheCaps.requestedGroupNames, 2048)
        XCTAssertEqual(SessionCacheCaps.animationCacheBytes,
                       8 * 1024 * 1024)
    }

    func testLruMapAccessOrderAndEviction() {
        let map = BoundedLruMap<Int, String>(maxEntries: 2)
        map.put(1, "one"); map.put(2, "two")
        XCTAssertEqual(map.get(1), "one")
        map.put(3, "three")
        XCTAssertNil(map.get(2))
        XCTAssertEqual(map.snapshot().map { $0.0 }, [1, 3])
        XCTAssertEqual(map.count, 2)
    }

    func testContainsKeyDoesNotRefresh() {
        let map = BoundedLruMap<Int, String>(maxEntries: 2)
        map.put(1, "one"); map.put(2, "two")
        XCTAssertTrue(map.containsKey(1))
        map.put(3, "three")
        XCTAssertFalse(map.containsKey(1))
        XCTAssertTrue(map.containsKey(2))
    }

    func testLruSetReAddRefreshes() {
        let set = BoundedLruSet<Int64>(maxEntries: 2)
        XCTAssertTrue(set.add(10))
        XCTAssertTrue(set.add(20))
        XCTAssertFalse(set.add(10))
        XCTAssertTrue(set.add(30))
        XCTAssertEqual(set.count, 2)
        XCTAssertEqual(set.snapshot(), [10, 30])
        XCTAssertFalse(set.contains(20))
    }

    func testZeroCapRetainsNothingAndClear() {
        let map = BoundedLruMap<Int, Int>(maxEntries: 0)
        map.put(1, 1)
        XCTAssertEqual(map.count, 0)
        let set = BoundedLruSet<Int>(maxEntries: 3)
        set.add(1); set.add(2); set.clear()
        XCTAssertEqual(set.count, 0)
        XCTAssertTrue(set.remove(9) == false)
    }

    func testEstimateAnimBytesExact() {
        let anim = AnimSizeInput(
            emoteNameLength: 5,
            joints: [(nameLength: 3, rotations: 2, positions: 1),
                     (nameLength: 0, rotations: 0, positions: 0)],
            constraints: [(sourceLength: 4, targetLength: 6)]
        )
        // 128+10 + (64+6+96+48) + 64 + (128+8+12) = 564
        XCTAssertEqual(
            BoundedSessionCachesPolicy.estimateAnimBytes(anim),
            564
        )
        let empty = AnimSizeInput(emoteNameLength: 0,
                                  joints: [], constraints: [])
        XCTAssertEqual(
            BoundedSessionCachesPolicy.estimateAnimBytes(empty),
            128
        )
    }

    func testAnimByteLruEviction() {
        let mib: Int64 = 1024 * 1024
        let entries: [(id: String, bytes: Int64)] = [
            (id: "old", bytes: 4 * mib),
            (id: "mid", bytes: 4 * mib),
            (id: "new", bytes: 4 * mib),
        ]
        XCTAssertEqual(
            BoundedSessionCachesPolicy.animEvictions(
                entriesLruFirst: entries
            ), ["old"]
        )
        XCTAssertEqual(
            BoundedSessionCachesPolicy.animEvictions(
                entriesLruFirst: [(id: "huge", bytes: 9 * mib)]
            ),
            ["huge"]
        )
        XCTAssertTrue(BoundedSessionCachesPolicy.animEvictions(
            entriesLruFirst: [(id: "a", bytes: mib)]
        ).isEmpty)
        XCTAssertTrue(BoundedSessionCachesPolicy
            .trimMemoryDrops(isFailure: false))
        XCTAssertFalse(BoundedSessionCachesPolicy
            .trimMemoryDrops(isFailure: true))
    }

    func testRegionEntryResetPreservesNames() {
        let region = BoundedSessionCachesPolicy.resetPlan(
            clearKnownNames: false
        )
        XCTAssertTrue(region.clearObjectProperties)
        XCTAssertTrue(region.clearObjectOwners)
        XCTAssertTrue(region.clearGroupOwnedObjects)
        XCTAssertTrue(region.clearRequestedObjectProps)
        XCTAssertFalse(region.clearKnownNames)
        XCTAssertFalse(region.clearGroupNames)
        XCTAssertFalse(region.clearLandmarkCache)
        let full = BoundedSessionCachesPolicy.resetPlan(
            clearKnownNames: true
        )
        XCTAssertTrue(full.clearKnownNames)
    }

    func testHintPruneRules() {
        typealias P = BoundedSessionCachesPolicy
        XCTAssertTrue(P.shouldPruneHints(
            hinted: [.srgb], residentFull: [.srgb],
            mediaResident: false, deferredThisFrame: false
        ))
        // Deferred frame retains (RGB565 restriction).
        XCTAssertFalse(P.shouldPruneHints(
            hinted: [.srgb], residentFull: [.srgb],
            mediaResident: false, deferredThisFrame: true
        ))
        // Preview only (not full) retains.
        XCTAssertFalse(P.shouldPruneHints(
            hinted: [.linear], residentFull: [],
            mediaResident: false, deferredThisFrame: false
        ))
        // One of two variants missing retains.
        XCTAssertFalse(P.shouldPruneHints(
            hinted: [.srgb, .linear], residentFull: [.srgb],
            mediaResident: false, deferredThisFrame: false
        ))
        XCTAssertTrue(P.shouldPruneHints(
            hinted: [.srgb, .linear],
            residentFull: [.srgb, .linear],
            mediaResident: false, deferredThisFrame: false
        ))
        XCTAssertTrue(P.shouldPruneHints(
            hinted: [.srgb], residentFull: [],
            mediaResident: true, deferredThisFrame: false
        ))
    }

    func testHintEvictionAndTrimTiming() {
        typealias P = BoundedSessionCachesPolicy
        XCTAssertFalse(P.shouldRemoveHintsOnEviction(
            residentVariants: [.linear]
        ))
        XCTAssertTrue(P.shouldRemoveHintsOnEviction(
            residentVariants: []
        ))
        XCTAssertTrue(P.shouldTrimNow(
            memoryWarning: true, sceneBackgrounded: false,
            touchActive: false
        ))
        XCTAssertFalse(P.shouldTrimNow(
            memoryWarning: true, sceneBackgrounded: false,
            touchActive: true
        ))
        XCTAssertFalse(P.shouldTrimNow(
            memoryWarning: false, sceneBackgrounded: false,
            touchActive: false
        ))
    }
}

final class CapabilityAssetRetryPolicyTests: XCTestCase {
    func testDelayDoublesToCap() {
        let policy = CapabilityAssetRetryPolicy()
        XCTAssertEqual(policy.retryDelayMs(attempts: 0), 30_000)
        XCTAssertEqual(policy.retryDelayMs(attempts: 1), 30_000)
        XCTAssertEqual(policy.retryDelayMs(attempts: 2), 60_000)
        XCTAssertEqual(policy.retryDelayMs(attempts: 3), 120_000)
        XCTAssertEqual(policy.retryDelayMs(attempts: 4), 240_000)
        XCTAssertEqual(policy.retryDelayMs(attempts: 5), 300_000)
        XCTAssertEqual(policy.retryDelayMs(attempts: 99), 300_000)
    }

    func testZeroAndOversizedBase() {
        XCTAssertEqual(
            CapabilityAssetRetryPolicy(retryAfterMs: 0)
                .retryDelayMs(attempts: 3), 0
        )
        XCTAssertEqual(
            CapabilityAssetRetryPolicy(retryAfterMs: -5)
                .retryDelayMs(attempts: 3), 0
        )
        let big = CapabilityAssetRetryPolicy(
            retryAfterMs: 400_000
        )
        XCTAssertEqual(big.retryDelayMs(attempts: 1), 400_000)
        XCTAssertEqual(big.retryDelayMs(attempts: 2), 400_000)
    }

    // s1827: Android 13c99ecc -- 404/410 cool down
    // like other failures; forceRetry always wins.
    func testMissingCoolsDownAndForceRetryBypasses() {
        let policy = CapabilityAssetRetryPolicy()
        for status in [404, 410] {
            XCTAssertTrue(
                CapabilityAssetRetryPolicy
                    .isMissingAssetStatus(status: status)
            )
            // During cooldown a plain request is held.
            XCTAssertFalse(policy.canRetry(
                status: status, forceRetry: false,
                failedAtMs: 10_000, attempts: 1,
                nowMs: 39_999
            ))
            // forceRetry bypasses even mid-cooldown.
            XCTAssertTrue(policy.canRetry(
                status: status, forceRetry: true,
                failedAtMs: 10_000, attempts: 1,
                nowMs: 10_001
            ))
            // After the cooldown a plain request retries.
            XCTAssertTrue(policy.canRetry(
                status: status, forceRetry: false,
                failedAtMs: 10_000, attempts: 1,
                nowMs: 40_000
            ))
        }
        XCTAssertFalse(
            CapabilityAssetRetryPolicy
                .isMissingAssetStatus(status: 500)
        )
        XCTAssertTrue(policy.canRetry(
            status: 500, forceRetry: true,
            failedAtMs: 999_999, attempts: 9,
            nowMs: 1_000_000
        ))
    }

    func testCooldownBoundaryAndAttempts() {
        let policy = CapabilityAssetRetryPolicy()
        XCTAssertTrue(policy.canRetry(
            status: nil, forceRetry: false,
            failedAtMs: nil, attempts: 0, nowMs: 0
        ))
        XCTAssertFalse(policy.canRetry(
            status: 503, forceRetry: false,
            failedAtMs: 10_000, attempts: 2,
            nowMs: 69_999
        ))
        XCTAssertTrue(policy.canRetry(
            status: 503, forceRetry: false,
            failedAtMs: 10_000, attempts: 2,
            nowMs: 70_000
        ))
        XCTAssertEqual(
            CapabilityAssetRetryPolicy.nextAttempts(
                previous: nil
            ), 1
        )
        XCTAssertEqual(
            CapabilityAssetRetryPolicy.nextAttempts(
                previous: 2
            ), 3
        )
    }

    // s1829: Android 13c99ecc decode-eviction /
    // cache-poisoning slice.
    func testDecodeFailureEvictsAndNeverPersists() {
        XCTAssertTrue(CapabilityAssetDecodePolicy
            .shouldPersistRawBytes(decodeSucceeded: true))
        XCTAssertFalse(CapabilityAssetDecodePolicy
            .shouldPersistRawBytes(decodeSucceeded: false))
        XCTAssertEqual(CapabilityAssetDecodePolicy
            .onDecodeFailure(source: .disk,
                             capabilityAvailable: true,
                             isCancellation: false),
            .evictAndRefetchOnce)
        XCTAssertEqual(CapabilityAssetDecodePolicy
            .onDecodeFailure(source: .disk,
                             capabilityAvailable: false,
                             isCancellation: false),
            .evictAndSurfaceError)
        XCTAssertEqual(CapabilityAssetDecodePolicy
            .onDecodeFailure(source: .download,
                             capabilityAvailable: true,
                             isCancellation: false),
            .evictWithoutPersisting)
        XCTAssertEqual(CapabilityAssetDecodePolicy
            .onDecodeFailure(source: .disk,
                             capabilityAvailable: true,
                             isCancellation: true),
            .surfaceWithoutEvicting)

        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let cache = DiskByteCache(directory: dir, maxBytes: 1024)
        cache.putImmediate(key: "mesh_a", data: Data([1, 2, 3]))
        cache.putImmediate(key: "mesh_b", data: Data([4, 5]))
        XCTAssertEqual(cache.removeKeys(
            ["mesh_a", "mesh_a", "mesh_missing"]
        ), 1)
        XCTAssertNil(cache.get(key: "mesh_a"))
        XCTAssertEqual(cache.get(key: "mesh_b"), Data([4, 5]))
        XCTAssertEqual(cache.bytesUsed(), 2)
        XCTAssertEqual(cache.entryCount(), 1)
    }
}

final class CapabilityAssetNullIdPolicyTests: XCTestCase {
    func testNullIdFailsClosedOnEveryAccess() {
        let nullId = CapabilityAssetNullIdPolicy.nullId
        XCTAssertTrue(
            CapabilityAssetNullIdPolicy.isNullId(nullId))
        XCTAssertFalse(CapabilityAssetNullIdPolicy
            .mayRequest(id: nullId))
        XCTAssertFalse(CapabilityAssetNullIdPolicy
            .mayRequest(id: nullId, forceRetry: true))
        XCTAssertFalse(CapabilityAssetNullIdPolicy
            .mayServePeek(id: nullId))
        XCTAssertFalse(CapabilityAssetNullIdPolicy
            .mayServeFailure(id: nullId))
    }

    func testRealIdPassesEveryAccess() {
        let id = UUID()
        XCTAssertFalse(
            CapabilityAssetNullIdPolicy.isNullId(id))
        XCTAssertTrue(CapabilityAssetNullIdPolicy
            .mayRequest(id: id))
        XCTAssertTrue(CapabilityAssetNullIdPolicy
            .mayRequest(id: id, forceRetry: true))
        XCTAssertTrue(CapabilityAssetNullIdPolicy
            .mayServePeek(id: id))
        XCTAssertTrue(CapabilityAssetNullIdPolicy
            .mayServeFailure(id: id))
    }
}

/// Mirror cycle 1025 (Android ee0d0f0f): bulk cache
/// snapshots never serve the null UUID.
final class Mirror1025NullSnapshotTests: XCTestCase {
    func testCompletedEntriesDropsOnlyNullId() {
        let ordinary = UUID(uuidString:
            "00000000-0000-0000-0000-000000001025")!
        let completed: [UUID: Int] = [
            CapabilityAssetNullIdPolicy.nullId: 1,
            AvatarTextureSlots.blankId: 2,
            AvatarTextureSlots.imgInvisible: 3,
            AvatarTextureSlots.bomHead: 4,
            ordinary: 5,
        ]
        XCTAssertEqual(
            CapabilityAssetNullIdPolicy
                .completedEntries(from: completed),
            [AvatarTextureSlots.blankId: 2,
             AvatarTextureSlots.imgInvisible: 3,
             AvatarTextureSlots.bomHead: 4,
             ordinary: 5])
        XCTAssertTrue(CapabilityAssetNullIdPolicy
            .completedEntries(from: [
                CapabilityAssetNullIdPolicy.nullId: 1
            ]).isEmpty)
        XCTAssertFalse(CapabilityAssetNullIdPolicy
            .mayServeInSnapshot(
                id: CapabilityAssetNullIdPolicy.nullId))
        XCTAssertTrue(CapabilityAssetNullIdPolicy
            .mayServeInSnapshot(id: ordinary))
    }

    func testCompletedRamIdsUnionDropsNullId() {
        let a = UUID(uuidString:
            "00000000-0000-0000-0000-000000001026")!
        let b = UUID(uuidString:
            "00000000-0000-0000-0000-000000001027")!
        XCTAssertEqual(
            CapabilityAssetNullIdPolicy.completedRamIds(
                headerIds: [
                    CapabilityAssetNullIdPolicy.nullId, a],
                opaqueIds: [
                    CapabilityAssetNullIdPolicy.nullId, a, b]),
            [a, b])
        XCTAssertTrue(CapabilityAssetNullIdPolicy
            .completedRamIds(
                headerIds: [
                    CapabilityAssetNullIdPolicy.nullId],
                opaqueIds: []).isEmpty)
    }
}

/// Session 1901 (Android 36950850): sentinel ids fail
/// closed on every LegacyMaterialFetcher path.
final class Session1901LegacyMaterialSentinelTests:
    XCTestCase {
    func testSentinelsRefusedOnEveryPath() {
        let sentinels = [
            CapabilityAssetNullIdPolicy.nullId,
            AvatarTextureSlots.blankId,
            AvatarTextureSlots.imgInvisible,
            AvatarTextureSlots.imgTransparent,
            AvatarTextureSlots.bomHead,
        ]
        for id in sentinels {
            XCTAssertTrue(CapabilityAssetSentinelPolicy
                .isSentinelLegacyMaterialId(id))
            XCTAssertFalse(CapabilityAssetSentinelPolicy
                .mayRequestLegacyMaterial(id: id))
            XCTAssertFalse(CapabilityAssetSentinelPolicy
                .mayServeLegacyMaterialPeek(id: id))
            XCTAssertFalse(CapabilityAssetSentinelPolicy
                .mayReportLegacyMaterialPending(id: id))
            XCTAssertFalse(CapabilityAssetSentinelPolicy
                .mayServeLegacyMaterialFailure(id: id))
            XCTAssertFalse(CapabilityAssetSentinelPolicy
                .mayStoreLegacyMaterial(id: id))
            XCTAssertFalse(CapabilityAssetSentinelPolicy
                .mayInvalidateLegacyMaterial(id: id))
        }
    }

    func testOrdinaryMaterialIdPassesEveryPath() {
        let ordinary = UUID(uuidString:
            "00000000-0000-0000-0000-000000001901")!
        XCTAssertFalse(CapabilityAssetSentinelPolicy
            .isSentinelLegacyMaterialId(ordinary))
        XCTAssertTrue(CapabilityAssetSentinelPolicy
            .mayRequestLegacyMaterial(id: ordinary))
        XCTAssertTrue(CapabilityAssetSentinelPolicy
            .mayServeLegacyMaterialPeek(id: ordinary))
        XCTAssertTrue(CapabilityAssetSentinelPolicy
            .mayReportLegacyMaterialPending(id: ordinary))
        XCTAssertTrue(CapabilityAssetSentinelPolicy
            .mayServeLegacyMaterialFailure(id: ordinary))
        XCTAssertTrue(CapabilityAssetSentinelPolicy
            .mayStoreLegacyMaterial(id: ordinary))
        XCTAssertTrue(CapabilityAssetSentinelPolicy
            .mayInvalidateLegacyMaterial(id: ordinary))
    }
}
