import Foundation

// Mirror cycle 584 (iOS): global multi-grid cache quota
// with tiered cross-grid and media purging.
//
// Android PR #677, merge 3bce7eca0055df315963410839052bc
// 54916dd97 (head 16ebc536), newest substantive landing
// in 764e98e0..3bce7eca. Unshipped: latest release
// v2.0.0.574 predates the merge. Semantics:
//  * The global quota (totalLimitBytes) is evaluated
//    against the sum across ALL visited grids, not just
//    the active grid, for low-disk, high/low-water and
//    enforceGlobalBudget sweeps.
//  * Reclaim is three-tier: (1) inactive grids,
//    least-recently-modified grid first, files in
//    CacheBucket.purgePriority order (downloads incl.
//    downloads_http/downloads_coil, sounds incl.
//    sound_stage, streaming, meshes, textures, glTF),
//    unclaimed extra files last, oldest first within a
//    bucket; (2) active-grid external caches in
//    purgePriority order (only downloads + streaming
//    have external reclaimers); (3) active managed
//    buckets only if tiers 1-2 fall short.
//  * Stale sweep deletes inactive-grid files older than
//    the cutoff before active buckets; any inactive
//    deletion invalidates the inactive-grid summary.
//  * Downloads budget splits in non-overlapping thirds:
//    managed gets total - 2*(total/3), http and coil get
//    total/3 each, each external share 0 when disabled
//    or below the 1 MiB floor (fixes 166.7% overallocation).
//  * Streaming reclaim: active cache evicts keys by
//    oldest last-touch (span count credited); inactive
//    directory trim defers while a media session plays.
//  * Every persisted write (queued or synchronous
//    fallback) feeds an 8 MiB sweep trigger;
//    requestSweep(force:) schedules non-blocking, and a
//    grid switch requests a non-forced sweep.
//
// iOS parameters: caches live in the purgeable Caches
// directory (system may reclaim under storage pressure,
// so plans never assume bytes survive), single window,
// sweep execution defers to a background task when the
// scene is inactive, and no cache work blocks touch.
// Prior credit: StreamingCache.swift and
// BackgroundAssetCache.swift already own purgePriority
// ordering and onBytesWritten plumbing; this policy is
// only the global-quota / tiering layer above them.
//
// Defects not copied: Android coil reclaim clear()s the
// whole cache ignoring the byte target (capped here at
// the remaining need), and its write-sweep accumulator
// resets to zero discarding overshoot (carried here).

enum CacheQuotaBucket: String, CaseIterable, Equatable {
    case downloads
    case sounds
    case streaming
    case meshesAssets
    case textures
    case gltfAssets

    /// Android CacheBucket.purgePriority order.
    var purgePriority: Int {
        switch self {
        case .downloads: return 0
        case .sounds: return 1
        case .streaming: return 2
        case .meshesAssets: return 3
        case .textures: return 4
        case .gltfAssets: return 5
        }
    }

    static var purgeOrder: [CacheQuotaBucket] {
        allCases.sorted { $0.purgePriority < $1.purgePriority }
    }

    /// Subdirectories claimed by this bucket inside an
    /// inactive grid directory.
    var inactiveSubdirs: [String] {
        switch self {
        case .downloads:
            return ["downloads", "downloads_http", "downloads_coil"]
        case .sounds:
            return ["sounds", "sound_stage"]
        case .streaming:
            return ["streaming"]
        case .meshesAssets:
            return ["meshes_assets"]
        case .textures:
            return ["textures"]
        case .gltfAssets:
            return ["gltf_assets"]
        }
    }

    /// Only downloads and streaming have external
    /// (non-managed) caches on the active grid.
    var hasExternalReclaimer: Bool {
        self == .downloads || self == .streaming
    }
}

struct CachePurgeResult: Equatable {
    var filesRemoved = 0
    var bytesFreed: Int64 = 0

    static func + (lhs: CachePurgeResult,
                   rhs: CachePurgeResult) -> CachePurgeResult {
        CachePurgeResult(
            filesRemoved: lhs.filesRemoved + rhs.filesRemoved,
            bytesFreed: lhs.bytesFreed + rhs.bytesFreed
        )
    }
}

struct InactiveGridInfo: Equatable {
    var name: String
    /// Latest file mtime in the grid, or the directory
    /// mtime when the grid holds no files.
    var lastModifiedMs: Int64
    var bytesUsed: Int64
}

struct InactiveGridFile: Equatable {
    var gridName: String
    var bucket: CacheQuotaBucket?
    var path: String
    var lastModifiedMs: Int64
    var bytes: Int64
}

struct DownloadsBudgetSplit: Equatable {
    var managedBytes: Int64
    var httpBytes: Int64
    var coilBytes: Int64
}

struct TieredReclaimPlan: Equatable {
    var tier1InactiveBytes: Int64
    /// Per-bucket external targets, purgePriority order.
    var tier2External: [(bucket: CacheQuotaBucket, bytes: Int64)]
    var tier3ManagedBytes: Int64
    var totalPlanned: Int64

    static func == (lhs: TieredReclaimPlan,
                    rhs: TieredReclaimPlan) -> Bool {
        lhs.tier1InactiveBytes == rhs.tier1InactiveBytes
            && lhs.tier3ManagedBytes == rhs.tier3ManagedBytes
            && lhs.totalPlanned == rhs.totalPlanned
            && lhs.tier2External.count == rhs.tier2External.count
            && zip(lhs.tier2External, rhs.tier2External)
            .allSatisfy { $0.bucket == $1.bucket
                && $0.bytes == $1.bytes
            }
    }
}

struct GlobalQuotaSweepPlan: Equatable {
    var allGridsBytesUsed: Int64
    var totalLimitBytes: Int64
    var highWaterBytes: Int64
    var lowWaterBytes: Int64
    /// Bytes the tiered pipeline must reclaim, 0 = none.
    var reclaimBytes: Int64
    var forced: Bool
    /// iOS: run now only while scene-active; otherwise
    /// hand to a background task, never block touch.
    var runNow: Bool
    var deferToBackgroundTask: Bool
}

struct StreamingReclaimPlan: Equatable {
    enum Mode: Equatable {
        case keyEviction
        case directoryTrim
        case deferredMediaActive
        case none
    }

    var mode: Mode
    var bytesToFree: Int64
}

struct WriteSweepTrigger: Equatable {
    var bytesSinceLastSweep: Int64 = 0
    static let thresholdBytes: Int64 = 8 * 1024 * 1024

    /// Feed one persisted write; returns true when a
    /// non-forced sweep should be requested. Overshoot
    /// past the threshold is carried, not discarded.
    mutating func recordPersistedBytes(_ bytes: Int64) -> Bool {
        guard bytes > 0 else { return false }
        bytesSinceLastSweep += bytes
        guard bytesSinceLastSweep >= Self.thresholdBytes
        else { return false }
        bytesSinceLastSweep -= Self.thresholdBytes
        return true
    }
}

enum GlobalCacheQuotaPolicy {
    static let minDownloadCacheBytes: Int64 = 1024 * 1024
    static let gridsDirName = "grids"

    /// Inactive grids, least-recently-modified first,
    /// name tie-break; the active grid is excluded even
    /// if the caller included it.
    static func orderedInactiveGrids(
        _ grids: [InactiveGridInfo],
        activeGridKey: String
    ) -> [InactiveGridInfo] {
        grids.filter { $0.name != activeGridKey }
            .sorted {
                $0.lastModifiedMs != $1.lastModifiedMs
                    ? $0.lastModifiedMs < $1.lastModifiedMs
                    : $0.name < $1.name
            }
    }

    /// Files of one inactive grid in deletion order:
    /// bucket purgePriority, oldest first inside each
    /// bucket, unclaimed extras last (oldest first).
    static func orderedInactiveFiles(
        _ files: [InactiveGridFile]
    ) -> [InactiveGridFile] {
        files.sorted { a, b in
            let pa = a.bucket?.purgePriority ?? Int.max
            let pb = b.bucket?.purgePriority ?? Int.max
            if pa != pb { return pa < pb }
            if a.lastModifiedMs != b.lastModifiedMs {
                return a.lastModifiedMs < b.lastModifiedMs
            }
            return a.path < b.path
        }
    }

    /// Stale selection: strictly older than the cutoff;
    /// a non-positive cutoff disables the sweep.
    static func staleFiles(
        _ files: [InactiveGridFile],
        cutoffMs: Int64
    ) -> [InactiveGridFile] {
        guard cutoffMs > 0 else { return [] }
        return orderedInactiveFiles(files)
            .filter { $0.lastModifiedMs < cutoffMs }
    }

    /// Oldest-first selection covering at least
    /// bytesToFree (last file may overshoot, matching
    /// Android delete-until-remaining<=0).
    static func oldestSelection(
        _ ordered: [InactiveGridFile],
        bytesToFree: Int64
    ) -> [InactiveGridFile] {
        guard bytesToFree > 0 else { return [] }
        var remaining = bytesToFree
        var picked: [InactiveGridFile] = []
        for file in ordered {
            if remaining <= 0 { break }
            picked.append(file)
            remaining -= max(file.bytes, 0)
        }
        return picked
    }

    /// Any inactive-grid deletion invalidates the cached
    /// inactive summary.
    static func invalidatesInactiveSummary(
        _ result: CachePurgeResult
    ) -> Bool {
        result.filesRemoved > 0
    }

    /// Downloads thirds: managed = total - 2*(total/3);
    /// http/coil shares are 0 when disabled or under the
    /// 1 MiB floor. Combined cap never exceeds total.
    static func downloadsSplit(
        totalDownloadsBytes: Int64,
        downloadsEnabled: Bool
    ) -> DownloadsBudgetSplit {
        guard totalDownloadsBytes > 0 else {
            return DownloadsBudgetSplit(
                managedBytes: 0, httpBytes: 0, coilBytes: 0
            )
        }
        let share = totalDownloadsBytes / 3
        let external = downloadsEnabled
            && share >= minDownloadCacheBytes ? share : 0
        return DownloadsBudgetSplit(
            managedBytes: max(totalDownloadsBytes - share * 2, 0),
            httpBytes: external,
            coilBytes: external
        )
    }

    /// Cap one external reclaim at the remaining need;
    /// Android's coil clear-all is not copied.
    static func cappedExternalReclaim(
        availableBytes: Int64,
        remainingBytes: Int64
    ) -> Int64 {
        min(max(availableBytes, 0), max(remainingBytes, 0))
    }

    /// Three-tier allocation against known capacities.
    static func tieredPlan(
        bytesToFree: Int64,
        inactiveGridBytes: Int64,
        externalBytes: [CacheQuotaBucket: Int64],
        managedBytes: Int64
    ) -> TieredReclaimPlan {
        var remaining = max(bytesToFree, 0)
        let tier1 = min(max(inactiveGridBytes, 0), remaining)
        remaining -= tier1
        var tier2: [(bucket: CacheQuotaBucket, bytes: Int64)] = []
        for bucket in CacheQuotaBucket.purgeOrder
            where bucket.hasExternalReclaimer && remaining > 0 {
            let take = cappedExternalReclaim(
                availableBytes: externalBytes[bucket] ?? 0,
                remainingBytes: remaining
            )
            if take > 0 {
                tier2.append((bucket: bucket, bytes: take))
                remaining -= take
            }
        }
        let tier3 = min(max(managedBytes, 0), remaining)
        remaining -= tier3
        return TieredReclaimPlan(
            tier1InactiveBytes: tier1,
            tier2External: tier2,
            tier3ManagedBytes: tier3,
            totalPlanned: max(bytesToFree, 0) - remaining
        )
    }

    /// Global sweep decision: all-grids usage vs quota.
    /// Reclaim to low water when over high water, or
    /// when forced and over low water; enforceGlobalBudget
    /// is the forced-to-limit variant (ratios 1/1).
    static func sweepPlan(
        allGridsBytesUsed: Int64,
        totalLimitBytes: Int64,
        highWaterRatio: Double,
        lowWaterRatio: Double,
        forceSweep: Bool,
        sceneActive: Bool
    ) -> GlobalQuotaSweepPlan {
        let used = max(allGridsBytesUsed, 0)
        let limit = max(totalLimitBytes, 0)
        func water(_ ratio: Double) -> Int64 {
            guard limit > 0, ratio.isFinite else { return 0 }
            return Int64((Double(limit) * ratio).rounded())
        }
        let high = water(highWaterRatio)
        let low = water(lowWaterRatio)
        var reclaim: Int64 = 0
        if limit > 0 && (used > high || (forceSweep && used > low)) {
            reclaim = max(used - low, 0)
        }
        return GlobalQuotaSweepPlan(
            allGridsBytesUsed: used,
            totalLimitBytes: limit,
            highWaterBytes: high,
            lowWaterBytes: low,
            reclaimBytes: reclaim,
            forced: forceSweep,
            runNow: reclaim > 0 && sceneActive,
            deferToBackgroundTask: reclaim > 0 && !sceneActive
        )
    }

    /// Low-disk need: min-free plus headroom
    /// min(minFree/6, 128 MiB), minus live free space.
    static func lowDiskBytesNeeded(
        minFreeDiskBytes: Int64,
        liveFreeDiskBytes: Int64
    ) -> Int64 {
        guard minFreeDiskBytes > 0,
              liveFreeDiskBytes < minFreeDiskBytes
        else { return 0 }
        let headroom = min(minFreeDiskBytes / 6,
                           128 * 1024 * 1024)
        return max(minFreeDiskBytes + headroom
            - max(liveFreeDiskBytes, 0), 0)
    }

    /// Streaming: key eviction while the cache is
    /// active; directory trim only when inactive AND no
    /// media session is playing.
    static func streamingPlan(
        bytesToFree: Int64,
        cacheActive: Bool,
        mediaSessionActive: Bool
    ) -> StreamingReclaimPlan {
        guard bytesToFree > 0 else {
            return StreamingReclaimPlan(mode: .none, bytesToFree: 0)
        }
        if cacheActive {
            return StreamingReclaimPlan(
                mode: .keyEviction, bytesToFree: bytesToFree
            )
        }
        if mediaSessionActive {
            return StreamingReclaimPlan(
                mode: .deferredMediaActive, bytesToFree: 0
            )
        }
        return StreamingReclaimPlan(
            mode: .directoryTrim, bytesToFree: bytesToFree
        )
    }

    /// Streaming keys ordered by oldest last-touch;
    /// keys with no spans sort last (Long.MAX_VALUE).
    static func orderedStreamingKeys(
        _ keys: [(key: String, oldestTouchMs: Int64?,
                  spanCount: Int)]
    ) -> [String] {
        keys.sorted {
            let a = $0.oldestTouchMs ?? Int64.max
            let b = $1.oldestTouchMs ?? Int64.max
            return a != b ? a < b : $0.key < $1.key
        }.map { $0.key }
    }

    /// Grid switch requests a non-forced sweep.
    static func gridSwitchSweepForce() -> Bool { false }
}
