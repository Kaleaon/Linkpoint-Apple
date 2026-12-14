import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class GlobalCacheQuotaPolicyTests: XCTestCase {
    private func file(_ bucket: CacheQuotaBucket?,
                      _ path: String, _ mtime: Int64,
                      _ bytes: Int64) -> InactiveGridFile {
        InactiveGridFile(gridName: "g1", bucket: bucket,
                         path: path, lastModifiedMs: mtime,
                         bytes: bytes)
    }

    func testPurgeOrderAndSubdirs() {
        XCTAssertEqual(CacheQuotaBucket.purgeOrder,
                       [.downloads, .sounds, .streaming,
                        .meshesAssets, .textures, .gltfAssets])
        XCTAssertEqual(CacheQuotaBucket.downloads.inactiveSubdirs,
                       ["downloads", "downloads_http",
                        "downloads_coil"])
        XCTAssertEqual(CacheQuotaBucket.sounds.inactiveSubdirs,
                       ["sounds", "sound_stage"])
        XCTAssertTrue(CacheQuotaBucket.downloads
            .hasExternalReclaimer)
        XCTAssertTrue(CacheQuotaBucket.streaming
            .hasExternalReclaimer)
        XCTAssertFalse(CacheQuotaBucket.textures
            .hasExternalReclaimer)
    }

    func testInactiveGridOrderingExcludesActive() {
        let grids = [
            InactiveGridInfo(name: "active", lastModifiedMs: 1,
                             bytesUsed: 9),
            InactiveGridInfo(name: "b", lastModifiedMs: 50,
                             bytesUsed: 1),
            InactiveGridInfo(name: "a", lastModifiedMs: 50,
                             bytesUsed: 1),
            InactiveGridInfo(name: "old", lastModifiedMs: 10,
                             bytesUsed: 1),
        ]
        XCTAssertEqual(
            GlobalCacheQuotaPolicy.orderedInactiveGrids(
                grids, activeGridKey: "active"
            ).map { $0.name },
            ["old", "a", "b"]
        )
    }

    func testInactiveFileOrderingExtrasLast() {
        let files = [
            file(nil, "extra", 1, 10),
            file(.textures, "tex", 1, 10),
            file(.downloads, "dl-new", 90, 10),
            file(.downloads, "dl-old", 5, 10),
            file(.sounds, "snd", 1, 10),
        ]
        XCTAssertEqual(
            GlobalCacheQuotaPolicy.orderedInactiveFiles(files)
                .map { $0.path },
            ["dl-old", "dl-new", "snd", "tex", "extra"]
        )
    }

    func testStaleAndOldestSelection() {
        let files = [file(.downloads, "a", 10, 100),
                     file(.downloads, "b", 20, 100),
                     file(.downloads, "c", 30, 100)]
        XCTAssertEqual(
            GlobalCacheQuotaPolicy.staleFiles(files, cutoffMs: 20)
                .map { $0.path }, ["a"]
        )
        XCTAssertTrue(GlobalCacheQuotaPolicy
            .staleFiles(files, cutoffMs: 0).isEmpty)
        let ordered = GlobalCacheQuotaPolicy
            .orderedInactiveFiles(files)
        XCTAssertEqual(
            GlobalCacheQuotaPolicy.oldestSelection(
                ordered, bytesToFree: 150
            ).map { $0.path },
            ["a", "b"]
        )
        XCTAssertTrue(GlobalCacheQuotaPolicy.oldestSelection(
            ordered, bytesToFree: 0
        ).isEmpty)
        XCTAssertTrue(GlobalCacheQuotaPolicy
            .invalidatesInactiveSummary(
                CachePurgeResult(filesRemoved: 1, bytesFreed: 5)
            ))
        XCTAssertFalse(GlobalCacheQuotaPolicy
            .invalidatesInactiveSummary(CachePurgeResult()))
    }

    func testDownloadsSplitThirdsAndFloor() {
        let mib: Int64 = 1024 * 1024
        let split = GlobalCacheQuotaPolicy.downloadsSplit(
            totalDownloadsBytes: 90 * mib, downloadsEnabled: true
        )
        XCTAssertEqual(split.managedBytes, 30 * mib)
        XCTAssertEqual(split.httpBytes, 30 * mib)
        XCTAssertEqual(split.coilBytes, 30 * mib)
        XCTAssertEqual(split.managedBytes + split.httpBytes
            + split.coilBytes, 90 * mib)
        // Remainder lands in managed: 100 = 34 + 33 + 33.
        let odd = GlobalCacheQuotaPolicy.downloadsSplit(
            totalDownloadsBytes: 100 * mib, downloadsEnabled: true
        )
        XCTAssertEqual(odd.managedBytes, 34_952_534)
        XCTAssertEqual(odd.httpBytes, 34_952_533)
        // Share under 1 MiB floor -> external 0.
        let small = GlobalCacheQuotaPolicy.downloadsSplit(
            totalDownloadsBytes: 2 * mib, downloadsEnabled: true
        )
        XCTAssertEqual(small.httpBytes, 0)
        XCTAssertEqual(small.coilBytes, 0)
        let off = GlobalCacheQuotaPolicy.downloadsSplit(
            totalDownloadsBytes: 90 * mib, downloadsEnabled: false
        )
        XCTAssertEqual(off.httpBytes, 0)
        XCTAssertEqual(off.managedBytes, 30 * mib)
    }

    func testTieredPlanOrderAndCaps() {
        let plan = GlobalCacheQuotaPolicy.tieredPlan(
            bytesToFree: 1000, inactiveGridBytes: 400,
            externalBytes: [.downloads: 300, .streaming: 300,
                            .textures: 999],
            managedBytes: 500
        )
        XCTAssertEqual(plan.tier1InactiveBytes, 400)
        XCTAssertEqual(plan.tier2External.count, 2)
        XCTAssertEqual(plan.tier2External[0].bucket, .downloads)
        XCTAssertEqual(plan.tier2External[0].bytes, 300)
        XCTAssertEqual(plan.tier2External[1].bucket, .streaming)
        XCTAssertEqual(plan.tier2External[1].bytes, 300)
        XCTAssertEqual(plan.tier3ManagedBytes, 0)
        XCTAssertEqual(plan.totalPlanned, 1000)
        // Coil-style clear-all is capped at remaining need.
        XCTAssertEqual(GlobalCacheQuotaPolicy
            .cappedExternalReclaim(availableBytes: 9999,
                                   remainingBytes: 120), 120)
        // Shortfall is honest, never over-planned.
        let short = GlobalCacheQuotaPolicy.tieredPlan(
            bytesToFree: 1000, inactiveGridBytes: 10,
            externalBytes: [:], managedBytes: 20
        )
        XCTAssertEqual(short.totalPlanned, 30)
    }

    func testSweepPlanGlobalQuota() {
        let over = GlobalCacheQuotaPolicy.sweepPlan(
            allGridsBytesUsed: 950, totalLimitBytes: 1000,
            highWaterRatio: 0.9, lowWaterRatio: 0.75,
            forceSweep: false, sceneActive: true
        )
        XCTAssertEqual(over.highWaterBytes, 900)
        XCTAssertEqual(over.lowWaterBytes, 750)
        XCTAssertEqual(over.reclaimBytes, 200)
        XCTAssertTrue(over.runNow)
        let under = GlobalCacheQuotaPolicy.sweepPlan(
            allGridsBytesUsed: 800, totalLimitBytes: 1000,
            highWaterRatio: 0.9, lowWaterRatio: 0.75,
            forceSweep: false, sceneActive: true
        )
        XCTAssertEqual(under.reclaimBytes, 0)
        let forced = GlobalCacheQuotaPolicy.sweepPlan(
            allGridsBytesUsed: 800, totalLimitBytes: 1000,
            highWaterRatio: 0.9, lowWaterRatio: 0.75,
            forceSweep: true, sceneActive: false
        )
        XCTAssertEqual(forced.reclaimBytes, 50)
        XCTAssertFalse(forced.runNow)
        XCTAssertTrue(forced.deferToBackgroundTask)
        // enforceGlobalBudget variant: ratios 1/1.
        let enforce = GlobalCacheQuotaPolicy.sweepPlan(
            allGridsBytesUsed: 1200, totalLimitBytes: 1000,
            highWaterRatio: 1, lowWaterRatio: 1,
            forceSweep: true, sceneActive: true
        )
        XCTAssertEqual(enforce.reclaimBytes, 200)
    }

    func testLowDiskNeed() {
        let mib: Int64 = 1024 * 1024
        // headroom = min(600/6,128) MiB = 100 MiB.
        XCTAssertEqual(GlobalCacheQuotaPolicy.lowDiskBytesNeeded(
            minFreeDiskBytes: 600 * mib,
            liveFreeDiskBytes: 500 * mib
        ), 200 * mib)
        // headroom capped at 128 MiB.
        XCTAssertEqual(GlobalCacheQuotaPolicy.lowDiskBytesNeeded(
            minFreeDiskBytes: 6000 * mib,
            liveFreeDiskBytes: 5900 * mib
        ), 228 * mib)
        XCTAssertEqual(GlobalCacheQuotaPolicy.lowDiskBytesNeeded(
            minFreeDiskBytes: 600 * mib,
            liveFreeDiskBytes: 700 * mib
        ), 0)
    }

    func testStreamingPlanAndKeyOrder() {
        XCTAssertEqual(GlobalCacheQuotaPolicy.streamingPlan(
            bytesToFree: 10, cacheActive: true,
            mediaSessionActive: true
        ).mode, .keyEviction)
        XCTAssertEqual(GlobalCacheQuotaPolicy.streamingPlan(
            bytesToFree: 10, cacheActive: false,
            mediaSessionActive: true
        ).mode, .deferredMediaActive)
        XCTAssertEqual(GlobalCacheQuotaPolicy.streamingPlan(
            bytesToFree: 10, cacheActive: false,
            mediaSessionActive: false
        ).mode, .directoryTrim)
        XCTAssertEqual(GlobalCacheQuotaPolicy.streamingPlan(
            bytesToFree: 0, cacheActive: true,
            mediaSessionActive: false
        ).mode, .none)
        XCTAssertEqual(
            GlobalCacheQuotaPolicy.orderedStreamingKeys([
                (key: "new", oldestTouchMs: 90, spanCount: 1),
                (key: "empty", oldestTouchMs: nil, spanCount: 0),
                (key: "old", oldestTouchMs: 5, spanCount: 3),
            ]), ["old", "new", "empty"]
        )
    }

    func testWriteSweepTriggerCarriesOvershoot() {
        var trigger = WriteSweepTrigger()
        let mib: Int64 = 1024 * 1024
        XCTAssertFalse(trigger.recordPersistedBytes(0))
        XCTAssertFalse(trigger.recordPersistedBytes(5 * mib))
        XCTAssertTrue(trigger.recordPersistedBytes(4 * mib))
        XCTAssertEqual(trigger.bytesSinceLastSweep, mib)
        XCTAssertFalse(GlobalCacheQuotaPolicy
            .gridSwitchSweepForce())
        let sum = CachePurgeResult(filesRemoved: 2, bytesFreed: 7)
            + CachePurgeResult(filesRemoved: 3, bytesFreed: 8)
        XCTAssertEqual(sum.filesRemoved, 5)
        XCTAssertEqual(sum.bytesFreed, 15)
    }
}
