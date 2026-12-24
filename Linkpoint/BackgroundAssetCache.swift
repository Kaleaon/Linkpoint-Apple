// Linkpoint for iOS — background asset cache: auto-purge policy + engine (mirror cycle 120).
//
// The Swift mirror of Android trunk commit 6bb511b5
// (`BackgroundAssetCache.kt`, 460 lines, + the `DiskByteCache.kt` upload
// hunks). This file is an EXTENSION LAYER on the existing cache mirror in
// `StreamingCache.swift` — it does NOT redefine `CacheBucket`,
// `DiskByteCache`, `AssetCacheManager`, or `CacheOverview` (those live
// there; cycle 120 extends them in place: the `GLTF_ASSETS` bucket,
// rebalanced weights, `purgePriority`, the write-behind hooks,
// `putImmediate`, `evictOldest` / `purgeOlderThan`, the `DiskSpacePolicy`
// state, and `autoPurgeIfNeeded`). New types defined here:
// `PurgeResult`, `PurgeReason`, `DiskSpacePolicy`, `AutoPurgeSummary`,
// `BackgroundCacheTelemetry`, `AvatarPrefetchHooks`, the engine, and the
// scene-source boundary.
//
// Engine responsibilities (trunk):
//  1. Async write-behind: offloads disk writes for all `AssetCacheManager`
//     buckets onto a dedicated IO queue while keeping in-flight payloads
//     readable in memory so decoding never stalls on filesystem I/O.
//  2. Automatic disk-space & high-water purging: monitors cumulative
//     writes and runs periodic sweeps invoking
//     `AssetCacheManager.autoPurgeIfNeeded` (45 s interval, 8 MiB
//     write-purge threshold, initial sweep on start).
//  3. Background avatar prefetching: watches scene updates and warms own
//     + nearby avatars' baked textures, BoM skin slots, rigged meshes,
//     glTF materials (+ PBR channel textures), and `.anim` clips.
//  4. glTF conversion disk cache: converted `.glb` / `.gltf` assets in
//     `AssetCacheManager.gltfAssets` keyed by content hash.
//
// Bridge boundary (deliberate): the engine operates on plain Swift value
// types (`AvatarPrefetchObject`, `AvatarAppearanceSnapshot`) supplied by a
// `BackgroundAssetSceneSource` the bridge implements from base types
// (`SimObject`, `AppearanceTextures`, `AvatarAnimationState`). Base
// interop spellings live in that one adapter, not in the engine —
// notably the trunk's `scene.avatarAppearance(fullId)` has no base
// equivalent: the bridge reads `session.appearances.appearance(agentId)`
// (`AvatarAppearanceStore`, base) and `session.appearances.animation(agentId)`
// (`AvatarAnimationState.signaled` keys are the anim ids), and resolves
// BoM sentinels through base `AppearanceTextures.resolveBakedTextureId`
// (magic ids match the trunk's `BOM_*` UUIDs exactly). The 11 baked-slot
// ints are the official `LLAvatarAppearanceDefines` face indices; the
// bridge maps them to base `BakedTexture` entries by magic id.
// `scene.attachmentRoot` likewise has no base method: the bridge walks
// the `parentId` chain to the avatar root.
//
// iOS lifecycle note: the engine stops on backgrounding (the trunk's
// coroutines have no iOS equivalent); the bridge restarts it on
// foreground. Writes already queued are flushed synchronously on stop.

import CryptoKit
import Foundation
import simd
#if canImport(linkpoint_base)
    import linkpoint_base
#endif

// MARK: - Purge types (new in cycle 120)

struct PurgeResult: Sendable {
    var filesRemoved: Int = 0
    var bytesFreed: Int64 = 0

    static func + (lhs: PurgeResult, rhs: PurgeResult) -> PurgeResult {
        PurgeResult(filesRemoved: lhs.filesRemoved + rhs.filesRemoved, bytesFreed: lhs.bytesFreed + rhs.bytesFreed)
    }

    static func += (lhs: inout PurgeResult, rhs: PurgeResult) {
        lhs = lhs + rhs
    }
}

enum PurgeReason: String, Sendable {
    case none = "NONE"
    case lowDiskSpace = "LOW_DISK_SPACE"
    case cacheHighWater = "CACHE_HIGH_WATER"
    case staleAge = "STALE_AGE"
    case manualMaintenance = "MANUAL_MAINTENANCE"
}

struct DiskSpacePolicy: Sendable {
    static let minFreeDiskMB: Int64 = 128
    static let defaultMinFreeDiskMB: Int64 = 512
    static let maxFreeDiskMB: Int64 = 4096
    static let defaultMaxAssetAgeMs: Int64 = 14 * 24 * 60 * 60 * 1000 // 14 days

    var minFreeDiskBytes: Int64 = defaultMinFreeDiskMB * AssetCacheManager.bytesPerMib
    var highWaterRatio: Float = 0.90
    var lowWaterRatio: Float = 0.75
    var maxAssetAgeMs: Int64 = defaultMaxAssetAgeMs
    var autoPurgeEnabled: Bool = true
}

struct AutoPurgeSummary: Sendable {
    var filesRemoved: Int = 0
    var bytesFreed: Int64 = 0
    var reason: PurgeReason = .none
    var timestampMs: Int64 = 0
    var diskPressureActive: Bool = false
}

// MARK: - DiskByteCache cycle-120 additions (hooks + timestamped writes + eviction results)

extension DiskByteCache {
    /// Invoked after a new entry is persisted so background monitors can schedule threshold checks.
    var onBytesWritten: ((Int64) -> Void)? {
        get { cycle120Hooks.onBytesWritten }
        set { cycle120Hooks.onBytesWritten = newValue }
    }

    /// Read-through hook for in-flight background writes not yet flushed to disk.
    var pendingReader: ((String) -> Data?)? {
        get { cycle120Hooks.pendingReader }
        set { cycle120Hooks.pendingReader = newValue }
    }

    /// Async write-behind hook; returns true when the write was accepted for background persistence.
    var backgroundWriter: ((String, Data, Int64) -> Bool)? {
        get { cycle120Hooks.backgroundWriter }
        set { cycle120Hooks.backgroundWriter = newValue }
    }
}

/// Per-instance cycle-120 hook storage for `DiskByteCache`.
/// (Stored properties cannot live in an extension; the existing class
/// holds this box — see `StreamingCache.swift`.)
final class DiskByteCacheCycle120Hooks {
    var onBytesWritten: ((Int64) -> Void)?
    var pendingReader: ((String) -> Data?)?
    var backgroundWriter: ((String, Data, Int64) -> Bool)?
}

// MARK: - AssetCacheManager cycle-120 additions (policy + auto-purge)

//
// These live in `StreamingCache.swift` on the class itself (they need its
// private providers); see `autoPurgeIfNeeded`,
// `purgeOldestAcrossBucketsLocked`, `diskSpacePolicy` /
// `setDiskSpacePolicy`, `allDiskCaches`, and `cycle120OverviewState`
// there. The per-instance policy state box is below.

/// Per-instance cycle-120 policy state for `AssetCacheManager`.
/// (Stored properties cannot live in an extension; the existing class
/// holds this box — see `StreamingCache.swift`.)
final class AssetCacheManagerCycle120State {
    var policy = DiskSpacePolicy()
    var totalAutoPurgedFiles: Int = 0
    var totalAutoPurgedBytes: Int64 = 0
    var lastAutoPurgeMs: Int64 = 0
    var lastPurgeReason: PurgeReason = .none
    let lock = NSLock()

    func withLock<T>(_ body: (AssetCacheManagerCycle120State) -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body(self)
    }
}

// MARK: - Engine telemetry & hooks

struct BackgroundCacheTelemetry {
    var running: Bool = false
    var pendingWrites: Int = 0
    /// Bytes held by pending background writes (mirror cycle
    /// 136, trunk MAX_PENDING_WRITE_BYTES cap — see
    /// `BackgroundAssetCacheEngine.maxPendingWriteBytes`).
    var pendingWriteBytes: Int64 = 0
    var completedWrites: Int64 = 0
    var bytesWrittenInBackground: Int64 = 0
    var avatarAssetsPrefetched: Int64 = 0
    var gltfAssetsCached: Int64 = 0
    var lastSweepMs: Int64 = 0
    var lastPurge: AutoPurgeSummary = AutoPurgeSummary()
}

/// Hooks allowing `BackgroundAssetCacheEngine` to proactively warm avatar
/// meshes, glTF PBR materials, textures, sculpts, and animations.
/// `peekMaterial` returns the material's channel textures as a Swift dict
/// (base-color first is the planner's job, not the hook's); the bridge
/// casts it from base `GltfMaterial.textures`.
/// `requestTextureMip` warms a texture at a REDUCED mip (mirror cycle
/// 136, trunk ViewerHost a3349b9a: the avatar prefetch calls
/// `requestMip(id, AVATAR_PRELOAD_MIP_DIM)` — 128 px — instead of a
/// full-resolution request, so off-screen avatars warm raw J2K into
/// the disk cache + a lightweight 128 px preview instead of decoding
/// full 512 px RGBA8 bitmaps into heap). The dimension is the caller's:
/// the engine passes `PredictiveTexturePreloader.avatarPreloadMipDim`
/// (128, the trunk's AVATAR_PRELOAD_MIP_DIM). A full-resolution request
/// must never be issued from the avatar prefetch path.
struct AvatarPrefetchHooks {
    var requestMesh: (UUID) -> Void = { _ in }
    var requestMaterial: (UUID) -> Void = { _ in }
    var peekMaterial: (UUID) -> [TextureSlot: UUID]? = { _ in nil }
    var requestTextureMip: (UUID, Int) -> Void = { _, _ in }
    var requestSculpt: (UUID) -> Void = { _ in }
    var requestAnim: (UUID) -> Void = { _ in }
}

// MARK: - Scene source (bridge adapter boundary)

/// One scene object, pre-resolved by the bridge from base `SimObject`.
/// Face texture ids are BoM-resolved (sentinels replaced with the owning
/// avatar's baked texture) and HUD attachments are already excluded by
/// the source — the engine trusts the source on both.
struct AvatarPrefetchObject {
    let localId: Int64
    let fullId: UUID?
    let parentId: Int64
    let isAvatar: Bool
    let worldPosition: SIMD3<Float>
    let attachmentPoint: Int
    /// Raw face texture ids for this object (default + explicit faces),
    /// BoM-resolved, null/blank/invisible/default already filtered out.
    let faceTextureIds: [UUID]
    /// Non-null per-face material asset ids.
    let materialIds: [UUID]
    let sculptAssetId: UUID?
    let sculptIsMesh: Bool
}

/// One avatar's appearance, pre-resolved by the bridge from base
/// `AvatarAppearanceStore` (`appearance(agentId)` + `animation(agentId)`).
/// `bakedTextureIds` keys are the trunk's 11 baked-slot ints
/// (HEAD/UPPER/LOWER/EYES/HAIR/SKIRT/LEFTARM/LEFTLEG/AUX1/AUX2/AUX3).
struct AvatarAppearanceSnapshot {
    let bakedTextureIds: [Int: UUID]
    /// Anim ids from `AvatarAnimationState.signaled` keys.
    let animations: [UUID]
}

protocol BackgroundAssetSceneSource: AnyObject {
    func snapshotObjects() -> [AvatarPrefetchObject]
    func sceneVersion() -> Int64
    func worldPosition(of localId: Int64) -> SIMD3<Float>?
    func attachmentRoot(of object: AvatarPrefetchObject) -> AvatarPrefetchObject?
    func object(localId: Int64) -> AvatarPrefetchObject?
    func avatarAppearance(for fullId: UUID) -> AvatarAppearanceSnapshot?
}

// MARK: - BackgroundAssetCacheEngine

/// Background caching, disk-space auto-purging, and avatar-asset warming
/// engine for glTF PBR assets, rigged meshes, animations, textures, and
/// general assets (trunk `BackgroundAssetCacheEngine`).
final class BackgroundAssetCacheEngine {
    static let defaultSweepIntervalMs: Int64 = 45_000
    static let defaultPrefetchPollMs: Int64 = 1_500
    static let defaultWritePurgeThresholdBytes: Int64 = 8 * 1024 * 1024
    static let maxPendingWriteQueue: Int = 128
    /// Cap on bytes held by pending background writes (mirror
    /// cycle 136, trunk `BackgroundAssetCacheEngine`
    /// MAX_PENDING_WRITE_BYTES = 12 MiB, a3349b9a): the queue
    /// count cap alone does not bound RAM — 128 pending glTF
    /// payloads could hold far more than 12 MiB. Enqueue refuses
    /// past this cap so the caller falls back to a synchronous
    /// write (the `DiskByteCache.backgroundWriter` contract).
    static let maxPendingWriteBytes: Int64 = 12 * 1024 * 1024
    static let defaultPrefetchMaxAvatars: Int = 24

    /// The 11 baked slots the prefetcher warms (trunk slot ints from
    /// `AvatarTextureSlots`: HEAD 8, UPPER 9, LOWER 10, EYES 11,
    /// SKIRT 12, HAIR 19, LEFTARM 20, LEFTLEG 21, AUX1 22, AUX2 23, AUX3 24).
    static let bakedSlotsToPrefetch: [Int] = [8, 9, 10, 11, 19, 12, 20, 21, 22, 23, 24]

    private struct PendingKey: Hashable { let bucket: CacheBucket; let key: String }
    private struct WriteRequest {
        let bucket: CacheBucket; let cache: DiskByteCache; let key: String; let data: Data; let timestampMs: Int64
    }

    private struct PrefetchConfig {
        let sceneProvider: () -> BackgroundAssetSceneSource?
        let selfIdProvider: () -> UUID?
        let hooks: AvatarPrefetchHooks
        let pollIntervalMs: Int64
        /// Live avatar cap, re-read every poll so a
        /// tier change applies without restarting the
        /// prefetcher (mirror cycle 901).
        let maxAvatarsProvider: () -> Int
    }

    private let cacheManager: AssetCacheManager
    private let sweepIntervalMs: Int64
    private let writePurgeThresholdBytes: Int64
    private let onOverviewChanged: ((CacheOverview) -> Void)?

    private let stateLock = NSLock()
    private let writerQueue = DispatchQueue(label: "linkpoint.bgcache.writer", qos: .utility)
    private let writerQueueKey = DispatchSpecificKey<Bool>()
    private var pendingWrites: [PendingKey: Data] = [:]
    /// Bytes held by `pendingWrites` (mirror cycle 136, trunk
    /// `pendingWriteBytes`): tracked alongside the map so the
    /// byte cap is enforced without summing the dict on every
    /// enqueue. Only ever touched under `stateLock`.
    private var pendingWriteBytes: Int64 = 0
    private var writeQueue: [WriteRequest] = []
    private var bytesSinceLastSweep: Int64 = 0
    private var completedWrites: Int64 = 0
    private var bytesWrittenTotal: Int64 = 0
    private var avatarPrefetchedTotal: Int64 = 0
    private var gltfCachedTotal: Int64 = 0
    private var writerLoopWakeupsStorage: Int64 = 0
    private var writerRunning: Bool = false
    private var isPaused: Bool = false
    private var pauseGeneration: UInt64 = 0
    private var monitorTimer: DispatchSourceTimer?
    private var prefetchTimer: DispatchSourceTimer?
    private var prefetchConfig: PrefetchConfig?
    private var lastPrefetchVersion: Int64 = -1

    private(set) var telemetry = BackgroundCacheTelemetry()
    var telemetryDidChange: ((BackgroundCacheTelemetry) -> Void)?

    /// Number of times `drainNextWrite()` executed on `writerQueue`.
    /// Exposed internally for idle-wakeup regression tests.
    var writerLoopWakeups: Int64 {
        stateLock.withLock { writerLoopWakeupsStorage }
    }

    /// The glTF asset bucket the uploader shares: `AssetUploadViews`
    /// passes it to the Collada→glTF converter so converted meshes
    /// land in the same content-hash-keyed cache the engine writes.
    /// (Run 131: `cacheManager` is private — the engine exposes just
    /// this bucket, not the whole manager.)
    var gltfAssets: DiskByteCache { cacheManager.gltfAssets }

    init(
        cacheManager: AssetCacheManager,
        sweepIntervalMs: Int64 = defaultSweepIntervalMs,
        writePurgeThresholdBytes: Int64 = defaultWritePurgeThresholdBytes,
        onOverviewChanged: ((CacheOverview) -> Void)? = nil
    ) {
        self.cacheManager = cacheManager
        self.sweepIntervalMs = sweepIntervalMs
        self.writePurgeThresholdBytes = writePurgeThresholdBytes
        self.onOverviewChanged = onOverviewChanged
        self.writerQueue.setSpecific(key: writerQueueKey, value: true)
    }

    /// Attach non-blocking write-behind hooks to every managed
    /// `DiskByteCache` and start the background writer and periodic
    /// disk-space auto-purge monitor.
    func start() {
        let shouldStart = stateLock.withLock { () -> Bool in
            guard !writerRunning, !isPaused else { return false }
            writerRunning = true
            isPaused = false
            attachCacheHooksLocked()
            return true
        }
        guard shouldStart else { return }

        startMonitorTimer()
        publishTelemetry(running: true)
    }

    /// Start a low-priority background loop watching `sceneProvider` for
    /// avatar/attachment arrivals and warming own + nearby avatars' assets.
    func startAvatarPrefetcher(
        sceneProvider: @escaping () -> BackgroundAssetSceneSource?,
        selfIdProvider: @escaping () -> UUID?,
        hooks: AvatarPrefetchHooks,
        pollIntervalMs: Int64 = defaultPrefetchPollMs,
        maxAvatarsProvider: @escaping () -> Int = {
            BackgroundAssetCacheEngine.defaultPrefetchMaxAvatars
        }
    ) {
        let config = PrefetchConfig(
            sceneProvider: sceneProvider,
            selfIdProvider: selfIdProvider,
            hooks: hooks,
            pollIntervalMs: pollIntervalMs,
            maxAvatarsProvider: maxAvatarsProvider
        )
        let shouldSchedule = stateLock.withLock { () -> Bool in
            prefetchConfig = config
            lastPrefetchVersion = -1
            return !isPaused
        }
        prefetchTimer?.cancel()
        prefetchTimer = nil
        if shouldSchedule {
            startPrefetchTimer(config: config)
        }
    }

    /// Proactively request assets for own avatar first and nearby avatars
    /// next. Returns the number of distinct asset requests issued.
    @discardableResult
    func prefetchAvatarAssets(
        scene: BackgroundAssetSceneSource,
        selfId: UUID?,
        hooks: AvatarPrefetchHooks,
        maxAvatars: Int = defaultPrefetchMaxAvatars
    ) -> Int {
        let all = scene.snapshotObjects()
        guard !all.isEmpty else { return 0 }

        var avatars: [AvatarPrefetchObject] = []
        var bodyAttachments: [Int64: [AvatarPrefetchObject]] = [:]
        for o in all {
            if o.isAvatar {
                avatars.append(o)
            } else {
                guard let root = scene.attachmentRoot(of: o) else { continue }
                if isHudAttachmentPoint(root.attachmentPoint) { continue }
                guard let owner = scene.object(localId: root.parentId), owner.isAvatar else { continue }
                bodyAttachments[owner.localId, default: []].append(o)
            }
        }
        guard !avatars.isEmpty else { return 0 }

        let selfObj = selfId.flatMap { id in avatars.first { $0.fullId == id } }
        let anchorPos = selfObj?.worldPosition ?? SIMD3<Float>(0, 0, 0)

        // Own avatar always goes first; nearby avatars sorted closest-first.
        let prioritized = avatars.sorted {
            let aSelf = selfId != nil && $0.fullId == selfId ? 0 : 1
            let bSelf = selfId != nil && $1.fullId == selfId ? 0 : 1
            if aSelf != bSelf { return aSelf < bSelf }
            let da = $0.worldPosition - anchorPos
            let db = $1.worldPosition - anchorPos
            return simd_length_squared(da) < simd_length_squared(db)
        }.prefix(max(0, maxAvatars))

        var seenMeshes = Set<UUID>()
        var seenMaterials = Set<UUID>()
        var seenTextures = Set<UUID>()
        var seenSculpts = Set<UUID>()
        var seenAnims = Set<UUID>()
        func warmTexture(_ id: UUID?) {
            // Texture sentinels name no fetchable asset of
            // any kind (Android 5161f206): the same set
            // gates every prefetch path below.
            guard let id,
                  !AvatarTextureSlots.isSentinelPrefetchAssetId(id),
                  !seenTextures.contains(id) else { return }
            seenTextures.insert(id)
            // Avatar prefetch warms at the reduced mip (mirror
            // cycle 136, trunk AVATAR_PRELOAD_MIP_DIM = 128) —
            // never a full-resolution request from this path.
            hooks.requestTextureMip(id, PredictiveTexturePreloader.avatarPreloadMipDim)
        }

        for avatar in prioritized {
            let appearance = avatar.fullId.flatMap { scene.avatarAppearance(for: $0) }

            // 1. Classic & BoM baked texture slots for this avatar.
            for slot in Self.bakedSlotsToPrefetch {
                warmTexture(appearance?.bakedTextureIds[slot])
            }

            // 2. Active `.anim` tracks driving this avatar's posture.
            if let appearance {
                // Sentinel anim ids name no .anim asset:
                // full prefetch set incl. blank/default
                // (Android 5161f206, widening 38c528d0).
                for animId in appearance.animations
                where !AvatarTextureSlots
                    .isSentinelPrefetchAssetId(animId) {
                    if seenAnims.insert(animId).inserted { hooks.requestAnim(animId) }
                }
            }

            // 3. Body attachments: rigged meshes, sculpts, glTF PBR materials, face textures.
            for att in bodyAttachments[avatar.localId] ?? [] {
                // Same full sentinel guard for attachment
                // sculpt/mesh ids (Android 5161f206).
                if let sculptId = att.sculptAssetId,
                   !AvatarTextureSlots
                       .isSentinelPrefetchAssetId(sculptId) {
                    if att.sculptIsMesh {
                        if seenMeshes.insert(sculptId).inserted { hooks.requestMesh(sculptId) }
                    } else {
                        if seenSculpts.insert(sculptId).inserted { hooks.requestSculpt(sculptId) }
                    }
                }

                for matId in att.materialIds {
                    // Sentinel material ids never fetch/peek;
                    // prefetch set adds default-avatar
                    // (Android 5161f206 over 790bde89).
                    if AvatarTextureSlots
                        .isSentinelPrefetchAssetId(matId) {
                        continue
                    }
                    if seenMaterials.insert(matId).inserted { hooks.requestMaterial(matId) }
                    if let mat = hooks.peekMaterial(matId) {
                        for texId in mat.values { warmTexture(texId) }
                    }
                }

                for rawId in att.faceTextureIds { warmTexture(rawId) }
            }
        }

        let totalRequested = seenMeshes.count + seenMaterials.count + seenTextures.count + seenSculpts.count + seenAnims.count
        if totalRequested > 0 {
            stateLock.withLock { avatarPrefetchedTotal += Int64(totalRequested) }
            publishTelemetry()
        }
        return totalRequested
    }

    /// Store a converted or downloaded glTF/GLB binary asset in
    /// `AssetCacheManager.gltfAssets` using non-blocking background persistence.
    func cacheGltfAsset(assetKey: String, payloadBytes: Data) {
        guard !payloadBytes.isEmpty else { return }
        cacheManager.gltfAssets.put(key: "gltf_asset_\(assetKey)", data: payloadBytes)
    }

    /// Retrieve a previously cached glTF/GLB binary asset from memory write-behind or disk.
    func getCachedGltfAsset(assetKey: String) -> Data? {
        cacheManager.gltfAssets.get(key: "gltf_asset_\(assetKey)")
    }

    /// Trigger an immediate background disk-space / high-water purge sweep.
    @discardableResult
    func runMaintenanceNow(forceSweep: Bool = true) -> AutoPurgeSummary {
        runSweepInternal(force: forceSweep)
    }

    /// Wait until all currently queued background writes have finished flushing to disk.
    func flushPendingWrites() {
        guard DispatchQueue.getSpecific(key: writerQueueKey) == nil else { return }
        writerQueue.sync {}
    }

    /// Pause periodic timers and async write-behind (e.g. when the app moves
    /// to `.background`). New writes fall back to synchronous disk persistence
    /// while already-queued `writerQueue` blocks drain before detaching
    /// `pendingReader`.
    func pause() {
        let (shouldPause, generation) = stateLock.withLock { () -> (Bool, UInt64) in
            guard writerRunning, !isPaused else { return (false, 0) }
            isPaused = true
            writerRunning = false
            pauseGeneration &+= 1
            detachBackgroundWriterHooksLocked()
            return (true, pauseGeneration)
        }
        guard shouldPause else { return }

        prefetchTimer?.cancel(); prefetchTimer = nil
        monitorTimer?.cancel(); monitorTimer = nil

        writerQueue.async { [weak self] in
            guard let self else { return }
            self.stateLock.withLock {
                guard self.isPaused, !self.writerRunning, self.pauseGeneration == generation else { return }
                self.detachPendingReaderHooksLocked()
            }
        }

        publishTelemetry(running: false)
    }

    /// Resume async write-behind hooks and periodic timers after `pause()`.
    /// No-op unless the engine is currently paused.
    func resume() {
        let (shouldResume, config) = stateLock.withLock { () -> (Bool, PrefetchConfig?) in
            guard isPaused else { return (false, nil) }
            isPaused = false
            writerRunning = true
            attachCacheHooksLocked()
            return (true, prefetchConfig)
        }
        guard shouldResume else { return }

        startMonitorTimer()
        if let config {
            startPrefetchTimer(config: config)
        }
        publishTelemetry(running: true)
    }

    /// Detach hooks and cancel background work cleanly.
    func stop() {
        stateLock.withLock {
            isPaused = false
            writerRunning = false
            pauseGeneration &+= 1
            detachCacheHooksLocked()
            pendingWrites.removeAll()
            pendingWriteBytes = 0
            writeQueue.removeAll()
            prefetchConfig = nil
        }
        prefetchTimer?.cancel(); prefetchTimer = nil
        monitorTimer?.cancel(); monitorTimer = nil
        publishTelemetry(running: false, pendingWrites: 0)
    }

    // MARK: - Private

    private func startMonitorTimer() {
        monitorTimer?.cancel()
        let monitor = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
        let intervalMs = max(1, Int(sweepIntervalMs))
        let leewayMs = min(5_000, max(100, intervalMs / 10))
        monitor.schedule(
            deadline: .now(),
            repeating: .milliseconds(intervalMs),
            leeway: .milliseconds(leewayMs)
        )
        monitor.setEventHandler { [weak self] in
            guard let self else { return }
            let force: Bool? = self.stateLock.withLock {
                guard self.writerRunning else { return nil }
                if self.bytesSinceLastSweep >= self.writePurgeThresholdBytes {
                    self.bytesSinceLastSweep = 0
                    return true
                }
                return false
            }
            guard let force else { return }
            _ = self.runSweepInternal(force: force)
        }
        monitor.resume()
        monitorTimer = monitor
    }

    private func startPrefetchTimer(config: PrefetchConfig) {
        prefetchTimer?.cancel()
        stateLock.withLock { lastPrefetchVersion = -1 }
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
        let intervalMs = max(1, Int(config.pollIntervalMs))
        let leewayMs = min(1_000, max(50, intervalMs / 5))
        timer.schedule(
            deadline: .now(),
            repeating: .milliseconds(intervalMs),
            leeway: .milliseconds(leewayMs)
        )
        timer.setEventHandler { [weak self] in
            guard let self, let scene = config.sceneProvider() else { return }
            let version = scene.sceneVersion()
            let shouldPrefetch = self.stateLock.withLock { () -> Bool in
                guard !self.isPaused, version != self.lastPrefetchVersion else { return false }
                self.lastPrefetchVersion = version
                return true
            }
            guard shouldPrefetch else { return }
            _ = self.prefetchAvatarAssets(
                scene: scene,
                selfId: config.selfIdProvider(),
                hooks: config.hooks,
                maxAvatars: config.maxAvatarsProvider()
            )
        }
        timer.resume()
        prefetchTimer = timer
    }

    private func attachCacheHooksLocked() {
        for (bucket, cache) in cacheManager.allDiskCaches() {
            cache.pendingReader = { [weak self] key in
                self?.stateLock.withLock { self?.pendingWrites[PendingKey(bucket: bucket, key: key)] }
            }
            cache.backgroundWriter = { [weak self] key, data, ts in
                self?.enqueueWrite(bucket: bucket, cache: cache, key: key, data: data, timestampMs: ts) ?? false
            }
        }
    }

    private func detachBackgroundWriterHooksLocked() {
        for (_, cache) in cacheManager.allDiskCaches() {
            cache.backgroundWriter = nil
        }
    }

    private func detachPendingReaderHooksLocked() {
        for (_, cache) in cacheManager.allDiskCaches() {
            cache.pendingReader = nil
        }
    }

    private func detachCacheHooksLocked() {
        for (_, cache) in cacheManager.allDiskCaches() {
            cache.pendingReader = nil
            cache.backgroundWriter = nil
        }
    }

    private func enqueueWrite(bucket: CacheBucket, cache: DiskByteCache, key: String, data: Data, timestampMs: Int64) -> Bool {
        let running = stateLock.withLock { writerRunning }
        guard running else { return false }
        let limit = cache.maxBytes()
        guard limit > 0, Int64(data.count) <= limit else { return false }
        let pk = PendingKey(bucket: bucket, key: key)
        let payloadSize = Int64(data.count)
        let accepted = stateLock.withLock { () -> Bool in
            guard writerRunning else { return false }
            guard writeQueue.count < Self.maxPendingWriteQueue else { return false }
            // Byte cap (mirror cycle 136, trunk
            // MAX_PENDING_WRITE_BYTES): a re-enqueue of the same
            // key replaces the pending payload, so the old size
            // comes off first — the trunk's `pendingWrites.put`
            // accounting, verbatim. Past the cap the write is
            // refused and the caller falls back to a synchronous
            // write; the queue count cap alone never bounds bytes.
            let previousSize = Int64(pendingWrites[pk]?.count ?? 0)
            guard pendingWriteBytes - previousSize + payloadSize <= Self.maxPendingWriteBytes else { return false }
            pendingWriteBytes += payloadSize - previousSize
            pendingWrites[pk] = data
            writeQueue.append(WriteRequest(bucket: bucket, cache: cache, key: key, data: data, timestampMs: timestampMs))
            writerQueue.async { [weak self] in
                self?.drainNextWrite()
            }
            return true
        }
        if accepted { publishTelemetry() }
        return accepted
    }

    private func drainNextWrite() {
        let req: WriteRequest? = stateLock.withLock {
            writerLoopWakeupsStorage += 1
            return writeQueue.isEmpty ? nil : writeQueue.removeFirst()
        }
        guard let req else { return }
        let pk = PendingKey(bucket: req.bucket, key: req.key)
        req.cache.putImmediate(key: req.key, data: req.data, timestampMs: req.timestampMs)
        stateLock.withLock {
            completedWrites += 1
            bytesWrittenTotal += Int64(req.data.count)
            if req.bucket == .gltfAssets { gltfCachedTotal += 1 }
            bytesSinceLastSweep += Int64(req.data.count)
            // Drop the pending marker only when it still
            // holds THIS payload (mirror cycle 136, trunk
            // `pendingWrites.remove(pk, req.data)`): a
            // re-enqueue of the same key leaves a newer
            // payload pending, and its bytes stay counted
            // until that request completes.
            if pendingWrites[pk] == req.data {
                pendingWrites.removeValue(forKey: pk)
                pendingWriteBytes = max(0, pendingWriteBytes - Int64(req.data.count))
            }
        }
        publishTelemetry()
    }

    private func runSweepInternal(force: Bool) -> AutoPurgeSummary {
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        let summary = cacheManager.autoPurgeIfNeeded(nowMs: now, forceSweep: force)
        let snapshot = stateLock.withLock { () -> BackgroundCacheTelemetry in
            telemetry.pendingWrites = pendingWrites.count
            telemetry.pendingWriteBytes = pendingWriteBytes
            telemetry.completedWrites = completedWrites
            telemetry.bytesWrittenInBackground = bytesWrittenTotal
            telemetry.avatarAssetsPrefetched = avatarPrefetchedTotal
            telemetry.gltfAssetsCached = gltfCachedTotal
            telemetry.lastSweepMs = now
            if summary.filesRemoved > 0 || summary.diskPressureActive != telemetry.lastPurge.diskPressureActive {
                telemetry.lastPurge = summary
            }
            return telemetry
        }
        telemetryDidChange?(snapshot)
        onOverviewChanged?(cacheManager.overview())
        return summary
    }

    private func publishTelemetry(running: Bool? = nil, pendingWrites: Int? = nil) {
        let snapshot = stateLock.withLock { () -> BackgroundCacheTelemetry in
            if let running { telemetry.running = running }
            telemetry.pendingWrites = pendingWrites ?? self.pendingWrites.count
            telemetry.pendingWriteBytes = self.pendingWriteBytes
            telemetry.completedWrites = completedWrites
            telemetry.bytesWrittenInBackground = bytesWrittenTotal
            telemetry.avatarAssetsPrefetched = avatarPrefetchedTotal
            telemetry.gltfAssetsCached = gltfCachedTotal
            return telemetry
        }
        telemetryDidChange?(snapshot)
    }

    /// Compute a deterministic SHA-256 hex cache key for local glTF /
    /// Collada inputs and options (trunk `contentHashKey`).
    static func contentHashKey(_ payload: Data, salt: String = "") -> String {
        var input = Data()
        if !salt.isEmpty {
            input.append(Data(salt.utf8))
            input.append(0)
        }
        input.append(payload)
        let digest = SHA256.hash(data: input)
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - AttachmentPoint HUD check

//
// Base `AttachmentPoint` is an enum with an instance `isHud` property;
// the trunk's static `AttachmentPoint.isHud(id)` spelling has no base
// equivalent, so the engine uses this free function over the same range
// (base `HUD_FIRST` 31 .. `HUD_LAST` 38).

/// True when the attachment point id is a HUD slot (31...38).
func isHudAttachmentPoint(_ pointId: Int) -> Bool {
    (31 ... 38).contains(pointId)
}
