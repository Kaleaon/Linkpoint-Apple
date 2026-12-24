// Linkpoint for iOS — streaming cache infrastructure (mirror cycle 75).
//
// Swift translation of the Android trunk landing on
// Linkpoint-Android remote main 5de41303 (2026-12-02T20:00:31Z,
// tree d08e7ac7bb9aa3ccaa54d99bafe6a410260e466c):
//   core/.../cache/DiskByteCache.kt (blob 0ae170833c200305af9f8d3477d3a0a13a421f20)
//   core/.../cache/CachingHttp.kt   (blob 1e0033cb7486c2e4ef0fcef51283ba382c9d4092)
//   app/.../data/StreamingCacheController.kt (blob 7460de598d56fa43e34bc6c4b06826334ee32483)
//   app/.../ui/CacheSettingsSection.kt       (blob 0c2370d55a29970a13cc76b34faa2b68a9b58918)
// plus the cache integration hunks in SoundFetcher.kt /
// AssetFetcher.kt / TextureData.kt / ViewerSession.kt / Prefs.kt
// (cache keys + the cap-nil guard, below).
//
// SCOPE GUARD (cycle 75): 5de41303's diff also overlaps the
// unmirrored PR #1 custom-grids / PR #2 mute-list-sync work
// (Prefs, Login, AccountKey, Messages, Models, Wire,
// ViewerSession mute paths) and the 4917ec97 stream-reliability
// work. NONE of that is mirrored here — only the streaming-cache
// surface: DiskByteCache + AssetCacheManager + CachingHttp +
// StreamingCacheController + the Cache settings section + the
// cache integration (fetch keys + cap-nil guard). The
// credentials half of CacheAndCredentialsTest
// (passwordStorageKey / custom-grid keys) is PR #1 spillover and
// is NOT mirrored. NotecardParser.kt (blob 0f007bd17ab12a1304d5346e3d1fc12336a7cd79)
// is separate spillover (notecard text parsing + SLurl
// extraction), inventoried only — not mirrored this cycle.
//
// iOS PARAMETERS (translation, never a copy of Android, never
// macOS code):
// - Touch input, single-window phone/tablet form factor, safe
//   areas / notch, strict app lifecycle and background limits,
//   iOS entitlements / sandbox — so the cache lives in the iOS
//   Caches directory (never Documents, never iCloud-backed),
//   every cached byte is marked excluded-from-backup, no
//   background download work happens while suspended, and the
//   memory-warning path (didReceiveMemoryWarning) can evict the
//   in-memory layer without touching the persistent store.
// - Per-account isolation (this leg's requirement — the trunk
//   root is one app-wide cache dir shared by every account):
//   the root is Caches/LinkpointCache/<accountKey>/, where the
//   account key is the sanitized grid key + avatar name. Two
//   accounts never share cached bytes on this shell. D75.1.
// - No Media3 / OkHttp / Coil on iOS: the streaming segment
//   cache, the HTTP response cache and the image cache are all
//   DiskByteCache instances owned by StreamingCacheController
//   (see that file). The AVPlayer / URLSession integration
//   waits on the stream player landing — the controller
//   exposes the caches, it does not fake a player. D75.2.
// - No external-storage location on iOS (the Android settings
//   section's "Store Caches in App-Private External Storage"
//   toggle has no iOS equivalent): the Caches directory is the
//   only location, and the toggle is NOT mirrored. D75.3.
// - Credentials are NEVER cached: CachingHttp refuses any
//   request carrying an Authorization header (an iOS hardening
//   the trunk rule does not have), and no password, token,
//   session key or circuit code is ever written through a
//   DiskByteCache. The saved-passwords panel of the Android
//   settings section (AES-GCM Keystore) is NOT mirrored —
//   Keychain-backed saved passwords are a later chunk. D75.4.
//
// BASE FOLLOW-UP (recorded, NOT claimed — U-67 is in flight in
// base-seed and the Windows-loop Session 2 flag still blocks
// base-seed ops): base-seed has NO cache surface today (no
// DiskByteCache / CachingHttp hits). DiskByteCache + CachingHttp
// are pure-Kotlin, platform-agnostic except for File, and
// belong in linkpoint-base commonMain as a shared package —
// the trunk's core/cache/ is the shape to lift. No WORK-QUEUE
// claim is made this cycle; the follow-up is recorded here and
// in docs/STREAMING-CACHE-IOS.md.
//
// WHAT THIS FILE IS (and is not):
// - `DiskByteCache` is the pure policy + store: LRU eviction,
//   atomic `.tmp` -> `.dat` writes, SHA-256 hex file names,
//   scan-on-init that deletes stray `.tmp` files and trims to
//   size. Foundation + CryptoKit only, no UIKit, no Filament.
// - `AssetCacheManager` owns the four DiskByteCache buckets
//   and the streaming bucket's external (controller-owned)
//   accounting, exactly the trunk's weight split.
// - `CachePreferences` is the persisted settings model
//   (UserDefaults JSON blob per grid + avatar name — the same
//   store pattern as LodPreferences / AnimeshPreferences).
// - `CacheFetchKey` pins the fetcher cache-key scheme
//   ("sound_<uuid>", "tex_<id>", ...) and the cap-nil guard
//   the fetchers apply. No iOS sound / asset / texture fetcher
//   exists yet — the keys are the contract those fetchers will
//   consume when they land (the AssetStreaming `.pendingBase`
//   pattern), never a live fetch path today.
// - Threading: plain classes with no synchronisation, like
//   GpuTextureStore — SessionBridge touches them only from
//   @MainActor, and the renderer remainder owns serialisation
//   when a render-thread caller arrives.
//
// Test vectors: docs/STREAMING-CACHE-IOS.md §Test vectors —
// `vectors.py` (the fixed Apple vectors script, cycle-75
// content).

#if canImport(CryptoKit)
    import CryptoKit
#endif
#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import Glibc
#endif
import Foundation

/// The six persistent disk cache buckets (trunk
/// `CacheBucket`, DiskByteCache.kt). The weight is the bucket's
/// share of the total limit among the buckets currently
/// enabled; disabling a bucket reallocates its share to the
/// rest (T3). The streaming bucket has no DiskByteCache of its
/// own in the trunk (Media3 SimpleCache) — on iOS its bytes
/// are the controller-owned segment cache, counted through the
/// manager's external providers (D75.2).
///
/// Cycle 120 rebalances the weights (trunk 6bb511b5): sounds
/// 0.08, streaming 0.20, textures 0.30, meshes/assets 0.20,
/// glTF 0.15, downloads 0.07 — still summing to exactly 1.0
/// (T2) — and adds `purgePriority`: lower numbers are purged
/// first when disk space is tight so avatar glTF/meshes/
/// textures survive longest (GLTF_ASSETS is the most protected).
enum CacheBucket: String, CaseIterable, Sendable {
    case sounds = "sounds"
    case streaming = "streaming"
    case textures = "textures"
    case meshesAssets = "meshes_assets"
    case gltfAssets = "gltf_assets"
    case downloads = "downloads"

    /// The directory name under the cache root (trunk
    /// `dirName`).
    var dirName: String { rawValue }

    /// Corresponding global-quota bucket (cycle 584).
    var quotaBucket: CacheQuotaBucket {
        switch self {
        case .downloads: return .downloads
        case .sounds: return .sounds
        case .streaming: return .streaming
        case .meshesAssets: return .meshesAssets
        case .textures: return .textures
        case .gltfAssets: return .gltfAssets
        }
    }

    /// The settings-section label (trunk `label`).
    var label: String {
        switch self {
        case .sounds: return "Local Sounds"
        case .streaming: return "Streaming Media"
        case .textures: return "Textures"
        case .meshesAssets: return "Meshes, Anims & Assets"
        case .gltfAssets: return "glTF & PBR Assets"
        case .downloads: return "Additional Downloads"
        }
    }

    /// The settings-section description (trunk `description`).
    var description: String {
        switch self {
        case .sounds: return "Ogg Vorbis 3D object, gesture, trigger & ambient loop sounds"
        case .streaming: return "Parcel audio/video streams, HLS segments & media buffers"
        case .textures: return "Compressed J2C/JP2 scene, avatar, sky & UI textures"
        case .meshesAssets: return "Rigged meshes, sculpt maps, animations, notecards & gestures"
        case .gltfAssets: return "glTF 2.0 PBR materials, converted .glb/.gltf models & avatar PBR data"
        case .downloads: return "Map tiles, playlists, web images & general HTTP asset downloads"
        }
    }

    /// The budget weight (trunk `weight`): sounds 0.08,
    /// streaming 0.20, textures 0.30, meshes/assets 0.20,
    /// glTF 0.15, downloads 0.07. The weights sum to exactly
    /// 1.0 (T2).
    var weight: Double {
        switch self {
        case .sounds: return 0.08
        case .streaming: return 0.20
        case .textures: return 0.30
        case .meshesAssets: return 0.20
        case .gltfAssets: return 0.15
        case .downloads: return 0.07
        }
    }

    /// Lower numbers are purged first when disk space is tight
    /// (trunk `purgePriority`, cycle 120).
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
}

/// One bucket's accounting line (trunk `BucketStats`).
struct BucketStats: Equatable, Sendable {
    let bucket: CacheBucket
    let bytesUsed: Int64
    let limitBytes: Int64
    let entryCount: Int
    let hits: Int64
    let misses: Int64
    let enabled: Bool
}

/// The whole-cache overview (trunk `CacheOverview`).
/// Cycle 120 adds the auto-purge fields (trunk `CacheOverview`
/// gains `minFreeDiskBytes`, `autoPurgeEnabled`,
/// `diskPressureActive`, `totalAutoPurgedFiles`,
/// `totalAutoPurgedBytes`, `lastAutoPurgeMs`, `lastPurgeReason`).
struct CacheOverview: Equatable, Sendable {
    let totalBytesUsed: Int64
    let totalLimitBytes: Int64
    let freeDiskBytes: Int64
    let externalLocation: Bool
    let rootPath: String
    let buckets: [BucketStats]
    var minFreeDiskBytes: Int64 = DiskSpacePolicy.defaultMinFreeDiskMB * AssetCacheManager.bytesPerMib
    var autoPurgeEnabled: Bool = true
    var diskPressureActive: Bool = false
    var totalAutoPurgedFiles: Int = 0
    var totalAutoPurgedBytes: Int64 = 0
    var lastAutoPurgeMs: Int64 = 0
    var lastPurgeReason: PurgeReason = .none
    /// Session 1495: app-private stores registered as
    /// external contributors (Android
    /// `externalContributorBytes`), keyed by contributor
    /// id. Deliberately NOT folded into `totalBytesUsed`:
    /// Android reports shared contributor bytes beside the
    /// active-grid bucket total, and each store already
    /// enforces its own DeviceTier cap (s1493-s1494).
    var externalContributorBytes: [String: Int64] = [:]
    var externalContributorsTotalBytes: Int64 = 0
}

/// App-private storage outside the `CacheBucket`
/// directories (Android `ExternalStorageContributor`,
/// 5726655a): the bounded chat-log, outfit-lookbook and
/// bug-report stores, and the filamat cache (s1496;
/// no iOS material compiler writes there yet).
/// The manager includes
/// contributors in the overview and reclaims from them
/// ahead of the managed buckets during low-disk and
/// global-budget sweeps (Android tier 2a). Providers and
/// reclaimers run off the manager's locks and must never
/// call back into the manager.
struct ExternalStorageContributor {
    let id: String
    /// Lower values are reclaimed first (Android
    /// `purgePriority`: filamat 2, lookbook 3, bug
    /// reports 4, chat logs 5).
    let purgePriority: Int
    /// Shared bytes not attributable to one grid.
    let bytesUsedProvider: () -> Int64
    let reclaimer: (Int64) -> PurgeResult
    /// Optional per-grid bytes, merged into the
    /// contributor's overview total (Android
    /// `perGridBytesProvider`; chat logs use it there).
    let perGridBytesProvider: () -> [String: Int64]

    init(
        id: String,
        purgePriority: Int = 0,
        bytesUsedProvider: @escaping () -> Int64,
        reclaimer: @escaping (Int64) -> PurgeResult = { _ in PurgeResult() },
        perGridBytesProvider: @escaping () -> [String: Int64] = { [:] }
    ) {
        self.id = id
        self.purgePriority = purgePriority
        self.bytesUsedProvider = bytesUsedProvider
        self.reclaimer = reclaimer
        self.perGridBytesProvider = perGridBytesProvider
    }
}

/// Run `body` on the main actor synchronously. The
/// lookbook store is `@MainActor`, but contributor
/// reclaim can be invoked from a background purge;
/// dispatching to main (instead of assuming isolation)
/// keeps that safe. Callers must not hold a lock the
/// main thread may be waiting on.
func linkpointOnMainSync<T>(_ body: @MainActor () -> T) -> T {
    if Thread.isMainThread {
        return MainActor.assumeIsolated(body)
    }
    return DispatchQueue.main.sync {
        MainActor.assumeIsolated(body)
    }
}

/// Thread-safe persistent LRU disk cache backed by atomic
/// `.tmp` -> `.dat` file writes — the Swift mirror of the
/// trunk's `DiskByteCache`. Cycle 120 adds a recursive lock
/// (the trunk synchronizes on its lock; the background cache
/// engine writes from its IO thread while the UI reads on the
/// main actor) plus the write-behind hooks (`onBytesWritten`,
/// `pendingReader`, `backgroundWriter`), timestamped writes
/// (`putImmediate`), and `PurgeResult`-returning eviction.
///
/// Rules, verbatim from the trunk:
/// - File names are the SHA-256 hex of the UTF-8 key + ".dat"
///   (T7). Keys never appear on disk.
/// - `get` on a disabled cache returns nil and counts a miss
///   only when enabled (the trunk returns nil before touching
///   the map when disabled — no hit/miss recorded).
/// - `put` refuses empty data, refuses when disabled, refuses
///   when the limit is 0 or the entry alone exceeds it, and
///   trims least-recently-used entries BEFORE writing so the
///   incoming entry fits.
/// - A missing file for a known entry drops the entry and
///   counts a miss; a read failure deletes the file and drops
///   the entry.
/// - `clear` resets hits/misses to zero (the trunk resets
///   them; T3 pins it).
/// - Init scans the directory: stray `.tmp` files are deleted,
///   non-`.dat` files ignored, entries inserted oldest
///   last-modified first so eviction order is LRU.
final class DiskByteCache: @unchecked Sendable {
    /// One cached entry as the store sees it.
    struct Entry {
        let fileName: String
        let sizeBytes: Int64
        var lastAccessMs: Int64
    }

    /// Intrusive doubly-linked list node for O(1) LRU touch/eviction.
    private final class LruNode {
        var entry: Entry
        var prev: LruNode?
        var next: LruNode?

        init(entry: Entry) {
            self.entry = entry
        }
    }

    /// Cooldown between on-disk modification-date updates on cache hits (60 s).
    private static let mtimeTouchCooldownMs: Int64 = 60_000

    /// The stats snapshot (trunk `StatsSnapshot`).
    struct StatsSnapshot: Equatable, Sendable {
        let bytesUsed: Int64
        let limitBytes: Int64
        let entryCount: Int
        let hits: Int64
        let misses: Int64
        let enabled: Bool
    }

    private var dir: URL
    private var maxBytesValue: Int64
    private var bytesUsedValue: Int64 = 0
    private var hits: Int64 = 0
    private var misses: Int64 = 0
    private var enabledValue: Bool
    /// Monotonic generation incremented on `clear()` and `switchDirectory()` so
    /// in-flight writes outside the lock cannot resurrect stale entries.
    private var generation: UInt64 = 0

    /// The trunk's `@Volatile var enabled`, synchronized under the metadata lock.
    var enabled: Bool {
        get { lock.withLock { enabledValue } }
        set { lock.withLock { enabledValue = newValue } }
    }

    /// Metadata lock: protects only in-memory index, LRU list, counters,
    /// `dir`, `enabledValue`, and `generation`. Never held across disk I/O.
    private let lock = NSRecursiveLock()

    /// Cycle-120 write-behind hook storage (see
    /// `BackgroundAssetCache.swift` for the accessors).
    let cycle120Hooks = DiskByteCacheCycle120Hooks()

    private var entries: [String: LruNode] = [:]
    /// Intrusive LRU doubly-linked list: `lruHead` is least-recently-used
    /// (evicted first), `lruTail` is most-recently-used.
    private var lruHead: LruNode?
    private var lruTail: LruNode?

    init(directory: URL, maxBytes: Int64, enabled: Bool = true) {
        self.dir = directory
        self.maxBytesValue = max(0, maxBytes)
        self.enabledValue = enabled
        let scanned = DiskByteCache.scanDirectory(directory)
        let evictedURLs: [URL] = lock.withLock {
            loadScannedLocked(scanned)
            return trimToSizeLocked(maxBytesValue).evictedURLs
        }
        DiskByteCache.removeFiles(evictedURLs)
    }

    deinit {
        lock.withLock {
            clearNodesLocked()
        }
    }

    func directory() -> URL { lock.withLock { dir } }
    func maxBytes() -> Int64 { lock.withLock { maxBytesValue } }
    func bytesUsed() -> Int64 { lock.withLock { bytesUsedValue } }
    func entryCount() -> Int { lock.withLock { entries.count } }

    func statsSnapshot() -> StatsSnapshot {
        lock.withLock {
            StatsSnapshot(
                bytesUsed: bytesUsedValue, limitBytes: maxBytesValue,
                entryCount: entries.count, hits: hits, misses: misses,
                enabled: enabledValue
            )
        }
    }

    func setMaxBytes(_ newMaxBytes: Int64) {
        let evictedURLs: [URL] = lock.withLock {
            maxBytesValue = max(0, newMaxBytes)
            return trimToSizeLocked(maxBytesValue).evictedURLs
        }
        DiskByteCache.removeFiles(evictedURLs)
    }

    /// Move the store to a new directory, optionally clearing
    /// the previous one. A move to the same path is a no-op
    /// (trunk `switchDirectory`).
    func switchDirectory(_ newDir: URL, clearPreviousDir: Bool = true) {
        let transition: (oldDir: URL, generation: UInt64)? = lock.withLock {
            guard dir.path != newDir.path else { return nil }
            let oldDir = dir
            dir = newDir
            generation &+= 1
            clearNodesLocked()
            bytesUsedValue = 0
            return (oldDir, generation)
        }
        guard let (oldDir, capturedGen) = transition else { return }
        if clearPreviousDir {
            DiskByteCache.deleteDirectoryContents(oldDir)
        }
        let scanned = DiskByteCache.scanDirectory(newDir)
        let evictedURLs: [URL] = lock.withLock {
            guard generation == capturedGen, dir.path == newDir.path else { return [] }
            loadScannedLocked(scanned, skipExisting: true)
            return trimToSizeLocked(maxBytesValue).evictedURLs
        }
        DiskByteCache.removeFiles(evictedURLs)
    }

    /// The cached bytes for `key`, or nil on a miss / when
    /// disabled / when the file is gone or unreadable. A hit
    /// refreshes the entry's last-access time AND (after a 60s
    /// cooldown) the file's modification date outside the lock,
    /// so restarts preserve approximate recency (trunk `get`).
    /// Cycle 120: an in-flight background write (via `pendingReader`)
    /// counts as a hit and is returned before touching disk.
    func get(key: String) -> Data? {
        guard enabled else { return nil }
        if let pending = cycle120Hooks.pendingReader?(key) {
            lock.withLock { hits += 1 }
            return pending
        }
        let fileName = DiskByteCache.hashedFileName(key: key)
        let lookup: (file: URL, node: LruNode, generation: UInt64)? = lock.withLock {
            guard enabledValue else { return nil }
            guard let node = entries[fileName] else {
                misses += 1
                return nil
            }
            return (dir.appendingPathComponent(fileName), node, generation)
        }
        guard let (file, node, capturedGen) = lookup else { return nil }

        let data: Data
        do {
            data = try Data(contentsOf: file)
        } catch {
            let shouldRemoveFile: Bool = lock.withLock {
                misses += 1
                guard generation == capturedGen, entries[fileName] === node else {
                    return false
                }
                removeNodeLocked(node)
                return true
            }
            if shouldRemoveFile {
                try? FileManager.default.removeItem(at: file)
            }
            return nil
        }

        let now = Date()
        let nowMs = Int64(now.timeIntervalSince1970 * 1000)
        let shouldTouchMtime: Bool = lock.withLock {
            hits += 1
            guard generation == capturedGen, entries[fileName] === node else {
                return false
            }
            let previousAccessMs = node.entry.lastAccessMs
            node.entry.lastAccessMs = nowMs
            moveToTailLocked(node)
            return (nowMs - previousAccessMs) > Self.mtimeTouchCooldownMs
        }
        if shouldTouchMtime {
            try? FileManager.default.setAttributes(
                [.modificationDate: now], ofItemAtPath: file.path
            )
        }
        return data
    }

    /// True when the key has a live file on disk. A stale entry
    /// (file gone) is dropped and counts as absent (trunk
    /// `contains` — it does NOT count a hit or a miss).
    /// Cycle 120: an in-flight background write counts as present.
    func contains(key: String) -> Bool {
        guard enabled else { return false }
        if cycle120Hooks.pendingReader?(key) != nil { return true }
        let fileName = DiskByteCache.hashedFileName(key: key)
        let lookup: (file: URL, node: LruNode, generation: UInt64)? = lock.withLock {
            guard enabledValue else { return nil }
            guard let node = entries[fileName] else { return nil }
            return (dir.appendingPathComponent(fileName), node, generation)
        }
        guard let (file, node, capturedGen) = lookup else { return false }
        if FileManager.default.fileExists(atPath: file.path) {
            return true
        }
        lock.withLock {
            guard generation == capturedGen, entries[fileName] === node else { return }
            removeNodeLocked(node)
        }
        return false
    }

    /// Store `data` under `key`, evicting LRU entries first so
    /// the incoming entry fits. Empty data, a disabled cache, a
    /// zero limit, or an entry larger than the whole limit are
    /// all refused silently (trunk `put`). Cycle 120: routes via
    /// `backgroundWriter` when the engine has attached one.
    func put(key: String, data: Data) {
        put(key: key, data: data, timestampMs: Int64(Date().timeIntervalSince1970 * 1000))
    }

    /// Timestamped `put` (trunk `put(key, data, timestampMs)`):
    /// the entry's modification date is the given timestamp, so
    /// the engine's write-behind preserves the original write time.
    /// Keeps the pre-existing `put` rule: trims LRU entries
    /// BEFORE writing so the incoming entry fits.
    func put(key: String, data: Data, timestampMs: Int64) {
        guard enabled, !data.isEmpty else { return }
        if let writer = cycle120Hooks.backgroundWriter, writer(key, data, timestampMs) { return }
        let (written, size) = writeEntry(key: key, data: data, timestampMs: timestampMs, preTrim: true)
        if written { cycle120Hooks.onBytesWritten?(size) }
    }

    /// Synchronous disk write used directly or by
    /// `BackgroundAssetCacheEngine`'s IO worker (trunk
    /// `putImmediate`). Unlike `put`, it does NOT pre-trim: it
    /// writes, then trims to the limit.
    func putImmediate(key: String, data: Data, timestampMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)) {
        guard enabled, !data.isEmpty else { return }
        let (written, size) = writeEntry(key: key, data: data, timestampMs: timestampMs, preTrim: false)
        if written { cycle120Hooks.onBytesWritten?(size) }
    }

    /// Shared write path with all disk I/O performed outside the metadata lock.
    /// `preTrim` is the pre-existing `put` rule (trim LRU entries BEFORE writing
    /// so the incoming entry fits); `putImmediate` follows the trunk shape
    /// (write, then trim to the limit).
    private func writeEntry(key: String, data: Data, timestampMs: Int64, preTrim: Bool) -> (Bool, Int64) {
        let size = Int64(data.count)
        let fileName = DiskByteCache.hashedFileName(key: key)
        let preflight: (targetDir: URL, generation: UInt64, preTrimEvictedURLs: [URL])? = lock.withLock {
            guard enabledValue, maxBytesValue > 0, size <= maxBytesValue else { return nil }
            var preEvicted: [URL] = []
            if preTrim {
                preEvicted = trimToSizeLocked(max(0, maxBytesValue - size), excluding: fileName).evictedURLs
            }
            return (dir, generation, preEvicted)
        }
        guard let (targetDir, capturedGen, preTrimEvictedURLs) = preflight else { return (false, size) }
        DiskByteCache.removeFiles(preTrimEvictedURLs)

        let fm = FileManager.default
        try? fm.createDirectory(at: targetDir, withIntermediateDirectories: true)
        guard fm.fileExists(atPath: targetDir.path) else { return (false, size) }

        let target = targetDir.appendingPathComponent(fileName)
        let tmp = targetDir.appendingPathComponent("\(fileName).\(UUID().uuidString).tmp")
        do {
            // Write directly without `.atomic` — the unique temp file is
            // atomically renamed into place below, avoiding double-atomic I/O.
            try data.write(to: tmp, options: [])
            let date = Date(timeIntervalSince1970: TimeInterval(timestampMs) / 1000)
            try? fm.setAttributes([.modificationDate: date], ofItemAtPath: tmp.path)
        } catch {
            try? fm.removeItem(at: tmp)
            return (false, size)
        }

        // Discard stale in-flight writes before replacing the target file if
        // `clear()` or `switchDirectory()` advanced `generation` while writing.
        let stillValidBeforeReplace: Bool = lock.withLock {
            generation == capturedGen
                && dir.path == targetDir.path
                && enabledValue
                && maxBytesValue > 0
                && size <= maxBytesValue
        }
        guard stillValidBeforeReplace else {
            try? fm.removeItem(at: tmp)
            return (false, size)
        }

        do {
            try DiskByteCache.atomicReplace(from: tmp, to: target)
        } catch {
            try? fm.removeItem(at: tmp)
            return (false, size)
        }

        let commit: (committed: Bool, evictedURLs: [URL], removeStaleTarget: Bool) = lock.withLock {
            guard generation == capturedGen,
                  dir.path == targetDir.path,
                  enabledValue,
                  maxBytesValue > 0,
                  size <= maxBytesValue
            else {
                let targetOwnedByCurrentDir = (dir.path == targetDir.path && entries[fileName] != nil)
                return (false, [], !targetOwnedByCurrentDir)
            }
            if let old = entries.removeValue(forKey: fileName) {
                unlinkNodeLocked(old)
                bytesUsedValue = max(0, bytesUsedValue - old.entry.sizeBytes)
            }
            let node = LruNode(entry: Entry(
                fileName: fileName, sizeBytes: size, lastAccessMs: timestampMs
            ))
            entries[fileName] = node
            appendNodeLocked(node)
            bytesUsedValue += size
            let evicted = trimToSizeLocked(maxBytesValue).evictedURLs
            return (true, evicted, false)
        }
        guard commit.committed else {
            try? fm.removeItem(at: tmp)
            if commit.removeStaleTarget {
                try? fm.removeItem(at: target)
            }
            return (false, size)
        }
        DiskByteCache.removeFiles(commit.evictedURLs)
        return (true, size)
    }

    /// Trim least-recently-used entries until usage fits
    /// `targetBytes` (trunk `trimToSize`). Cycle 120: returns
    /// the `PurgeResult` the auto-purge accounting needs.
    func trimToSize(_ targetBytes: Int64) -> PurgeResult {
        let (result, evictedURLs) = lock.withLock {
            trimToSizeLocked(max(0, targetBytes))
        }
        DiskByteCache.removeFiles(evictedURLs)
        return result
    }

    /// Evict the least-recently-used entries until at least
    /// `bytesToFree` bytes have been reclaimed (trunk
    /// `evictOldest`, cycle 120).
    func evictOldest(_ bytesToFree: Int64) -> PurgeResult {
        guard bytesToFree > 0 else { return PurgeResult() }
        let (result, evictedURLs) = lock.withLock {
            let target = max(0, bytesUsedValue - bytesToFree)
            return trimToSizeLocked(target)
        }
        DiskByteCache.removeFiles(evictedURLs)
        return result
    }

    /// Purge entries whose last-access timestamp is strictly
    /// older than `cutoffEpochMs` (trunk `purgeOlderThan`,
    /// cycle 120). Runs in O(N) total / O(1) per entry.
    func purgeOlderThan(_ cutoffEpochMs: Int64) -> PurgeResult {
        guard cutoffEpochMs > 0 else { return PurgeResult() }
        let (result, evictedURLs): (PurgeResult, [URL]) = lock.withLock {
            var removed = 0
            var freed: Int64 = 0
            var urls: [URL] = []
            var node = lruHead
            while let current = node {
                node = current.next
                if current.entry.lastAccessMs < cutoffEpochMs {
                    unlinkNodeLocked(current)
                    entries.removeValue(forKey: current.entry.fileName)
                    bytesUsedValue = max(0, bytesUsedValue - current.entry.sizeBytes)
                    removed += 1
                    freed += current.entry.sizeBytes
                    urls.append(dir.appendingPathComponent(current.entry.fileName))
                }
            }
            return (PurgeResult(filesRemoved: removed, bytesFreed: freed), urls)
        }
        DiskByteCache.removeFiles(evictedURLs)
        return result
    }

    /// Evict specific keys (Android `DiskByteCache.removeKeys`,
    /// 13c99ecc): the decode-failure path drops poisoned raw
    /// bytes so the next request refetches instead of
    /// re-decoding the same entry forever. Entries detach
    /// under the lock, files delete outside it; duplicate and
    /// unknown keys are tolerated (an orphan file with no
    /// index entry is still deleted). Eviction runs even
    /// while disabled -- poison must not resurface when the
    /// bucket is re-enabled. Returns index entries removed.
    /// A write already queued in the cycle-120 background
    /// writer can still land after eviction; callers evict
    /// after the failed decode, when no write is pending.
    @discardableResult
    func removeKeys(_ keys: [String]) -> Int {
        let (removed, urls): (Int, [URL]) = lock.withLock {
            var seen: Set<String> = []
            var urls: [URL] = []
            var removed = 0
            for key in keys {
                let fileName = DiskByteCache.hashedFileName(key: key)
                guard seen.insert(fileName).inserted else { continue }
                if let node = entries[fileName] {
                    removeNodeLocked(node)
                    removed += 1
                }
                urls.append(dir.appendingPathComponent(fileName))
            }
            return (removed, urls)
        }
        DiskByteCache.removeFiles(urls)
        return removed
    }

    /// Drop every entry and reset hits/misses to zero (trunk
    /// `clear`). Detaches entries and advances `generation`
    /// under the lock, then deletes detached files outside the lock.
    func clear() {
        let evictedURLs: [URL] = lock.withLock {
            var urls: [URL] = []
            urls.reserveCapacity(entries.count)
            var node = lruHead
            while let current = node {
                urls.append(dir.appendingPathComponent(current.entry.fileName))
                node = current.next
            }
            clearNodesLocked()
            bytesUsedValue = 0
            hits = 0
            misses = 0
            generation &+= 1
            return urls
        }
        DiskByteCache.removeFiles(evictedURLs)
    }

    // MARK: - Private

    private func appendNodeLocked(_ node: LruNode) {
        node.prev = lruTail
        node.next = nil
        if let tail = lruTail {
            tail.next = node
        } else {
            lruHead = node
        }
        lruTail = node
    }

    private func unlinkNodeLocked(_ node: LruNode) {
        let prev = node.prev
        let next = node.next
        if let prev {
            prev.next = next
        } else if lruHead === node {
            lruHead = next
        }
        if let next {
            next.prev = prev
        } else if lruTail === node {
            lruTail = prev
        }
        node.prev = nil
        node.next = nil
    }

    private func moveToTailLocked(_ node: LruNode) {
        guard lruTail !== node else { return }
        unlinkNodeLocked(node)
        appendNodeLocked(node)
    }

    private func removeNodeLocked(_ node: LruNode) {
        unlinkNodeLocked(node)
        entries.removeValue(forKey: node.entry.fileName)
        bytesUsedValue = max(0, bytesUsedValue - node.entry.sizeBytes)
    }

    private func clearNodesLocked() {
        var node = lruHead
        while let current = node {
            node = current.next
            current.prev = nil
            current.next = nil
        }
        lruHead = nil
        lruTail = nil
        entries.removeAll()
    }

    private func loadScannedLocked(_ scanned: [Entry], skipExisting: Bool = false) {
        for entry in scanned {
            if skipExisting, entries[entry.fileName] != nil {
                continue
            }
            if let old = entries.removeValue(forKey: entry.fileName) {
                unlinkNodeLocked(old)
                bytesUsedValue = max(0, bytesUsedValue - old.entry.sizeBytes)
            }
            let node = LruNode(entry: entry)
            entries[entry.fileName] = node
            appendNodeLocked(node)
            bytesUsedValue += entry.sizeBytes
        }
    }

    private func trimToSizeLocked(
        _ limit: Int64,
        excluding excludedFileName: String? = nil
    ) -> (result: PurgeResult, evictedURLs: [URL]) {
        let excludedSize = excludedFileName.flatMap { entries[$0]?.entry.sizeBytes } ?? 0
        var effectiveUsed = max(0, bytesUsedValue - excludedSize)
        guard effectiveUsed > limit else { return (PurgeResult(), []) }
        var removed = 0
        var freed: Int64 = 0
        var evictedURLs: [URL] = []
        var cursor = lruHead
        while effectiveUsed > limit, let current = cursor {
            cursor = current.next
            if let excludedFileName, current.entry.fileName == excludedFileName {
                continue
            }
            unlinkNodeLocked(current)
            entries.removeValue(forKey: current.entry.fileName)
            bytesUsedValue = max(0, bytesUsedValue - current.entry.sizeBytes)
            effectiveUsed = max(0, effectiveUsed - current.entry.sizeBytes)
            removed += 1
            freed += current.entry.sizeBytes
            evictedURLs.append(dir.appendingPathComponent(current.entry.fileName))
        }
        return (PurgeResult(filesRemoved: removed, bytesFreed: freed), evictedURLs)
    }

    /// Scan `directory` on disk outside the metadata lock, deleting stray
    /// `.tmp` files and returning `.dat` entries sorted oldest-first.
    private static func scanDirectory(_ directory: URL) -> [Entry] {
        let fm = FileManager.default
        if !fm.fileExists(atPath: directory.path) {
            try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
            return []
        }
        guard let files = try? fm.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey]
        )
        else { return [] }
        var scanned: [Entry] = []
        for file in files {
            guard file.lastPathComponent.hasSuffix(".dat") else {
                if file.lastPathComponent.hasSuffix(".tmp") {
                    try? fm.removeItem(at: file)
                }
                continue
            }
            let values = try? file.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            let size = Int64(values?.fileSize ?? 0)
            let mtime = values?.contentModificationDate ?? Date.distantPast
            scanned.append(Entry(
                fileName: file.lastPathComponent, sizeBytes: max(0, size),
                lastAccessMs: Int64(mtime.timeIntervalSince1970 * 1000)
            ))
        }
        // Oldest last-modified first, so the LRU list evicts oldest first.
        scanned.sort { $0.lastAccessMs < $1.lastAccessMs }
        return scanned
    }

    private static func removeFiles(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        let fm = FileManager.default
        for url in urls {
            try? fm.removeItem(at: url)
        }
    }

    private static func atomicReplace(from source: URL, to destination: URL) throws {
        #if canImport(Darwin)
            if Darwin.rename(source.path, destination.path) == 0 {
                return
            }
        #elseif canImport(Glibc)
            if Glibc.rename(source.path, destination.path) == 0 {
                return
            }
        #endif
        let fm = FileManager.default
        do {
            _ = try fm.replaceItemAt(destination, withItemAt: source)
        } catch {
            if fm.fileExists(atPath: destination.path) {
                try? fm.removeItem(at: destination)
            }
            try fm.copyItem(at: source, to: destination)
            try? fm.removeItem(at: source)
        }
    }

    /// The on-disk file name for a key: SHA-256 hex of the
    /// UTF-8 key + ".dat" (trunk `hashedFileName`). Keys never
    /// appear on disk; two keys never collide in practice.
    static func hashedFileName(key: String) -> String {
        #if canImport(CryptoKit)
            let digest = SHA256.hash(data: Data(key.utf8))
            return digest.map { String(format: "%02x", $0) }.joined() + ".dat"
        #else
            return AutoBugReporter.sha256Bytes(Data(key.utf8)).map { String(format: "%02x", $0) }.joined() + ".dat"
        #endif
    }

    /// Delete every child of a directory (files and
    /// subdirectories), leaving the directory itself (trunk
    /// `deleteDirectoryContents`).
    static func deleteDirectoryContents(_ dir: URL) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: dir.path) else { return }
        guard let children = try? fm.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: nil
        )
        else { return }
        for child in children {
            try? fm.removeItem(at: child)
        }
    }
}

/// Coordinates all persistent disk cache buckets (trunk
/// `AssetCacheManager`, up to 100 GiB total). The four
/// DiskByteCache buckets live here; the streaming bucket's
/// bytes are owned by the StreamingCacheController and counted
/// through the external providers (the trunk's
/// `externalBytesProvider` / `externalClearer` shape, D75.2).
final class AssetCacheManager: @unchecked Sendable {
    static let bytesPerMib: Int64 = 1024 * 1024
    static let bytesPerGib: Int64 = 1024 * 1024 * 1024
    static let minTotalCacheMb: Int = 256
    static let defaultTotalCacheMb: Int = 2048 // 2 GiB
    static let maxTotalCacheMb: Int = 100 * 1024 // 100 GiB = 102,400 MiB
    static let maxTotalCacheBytes: Int64 = 100 * bytesPerGib // 107,374,182,400 bytes

    /// External contributor ids, verbatim from Android
    /// `AssetCacheManager` (5726655a). The webview and
    /// translation contributors predate that change on
    /// Android and have no iOS store yet; filamat is
    /// registered by FilamatCacheStore (s1496).
    static let contributorWebViewProfiles = "webview_profiles"
    static let contributorTranslationModels = "translation_models"
    static let contributorFilamatCache = "filamat_cache"
    static let contributorOutfitLookbook = "outfit_lookbook"
    static let contributorBugReports = "bug_reports"
    static let contributorChatLogs = "chat_logs"

    private let configLock = NSLock()
    private var rootDir: URL
    private var totalLimitBytesValue: Int64
    private var bucketEnabled: [CacheBucket: Bool] = [:]

    let sounds: DiskByteCache
    let textures: DiskByteCache
    let meshesAssets: DiskByteCache
    /// Cycle 120: glTF 2.0 PBR materials, converted .glb/.gltf
    /// models & avatar PBR data (purgePriority 5 — most protected).
    let gltfAssets: DiskByteCache
    let downloads: DiskByteCache

    /// Cycle-120 auto-purge policy state (see
    /// `BackgroundAssetCache.swift` for the box type).
    let cycle120PolicyState = AssetCacheManagerCycle120State()

    /// Registered external contributors (s1495), guarded
    /// by `configLock`; providers/reclaimers are always
    /// invoked on a snapshot taken under the lock, never
    /// while holding it.
    private var externalContributors: [ExternalStorageContributor] = []

    private let externalBytesProvider: (CacheBucket) -> Int64
    private let externalEntryCountProvider: (CacheBucket) -> Int
    private let externalClearer: (CacheBucket) -> Void
    private let freeSpaceProvider: (URL) -> Int64

    init(
        rootDir: URL,
        totalLimitBytes: Int64 = Int64(defaultTotalCacheMb) * bytesPerMib,
        bucketEnabled: [CacheBucket: Bool] = [:],
        externalBytesProvider: @escaping (CacheBucket) -> Int64 = { _ in 0 },
        externalEntryCountProvider: @escaping (CacheBucket) -> Int = { _ in 0 },
        externalClearer: @escaping (CacheBucket) -> Void = { _ in },
        externalContributors: [ExternalStorageContributor] = [],
        freeSpaceProvider: @escaping (URL) -> Int64 = { dir in
            (try? FileManager.default.attributesOfFileSystem(forPath: dir.path))?[.systemFreeSize] as? Int64 ?? 0
        }
    ) {
        self.rootDir = rootDir
        try? FileManager.default.createDirectory(
            at: rootDir, withIntermediateDirectories: true
        )
        let clampedTotalLimitBytes = min(max(0, totalLimitBytes), Self.maxTotalCacheBytes)
        self.totalLimitBytesValue = clampedTotalLimitBytes
        self.externalBytesProvider = externalBytesProvider
        self.externalEntryCountProvider = externalEntryCountProvider
        self.externalClearer = externalClearer
        self.freeSpaceProvider = freeSpaceProvider
        for contributor in externalContributors {
            self.externalContributors.removeAll { $0.id == contributor.id }
            self.externalContributors.append(contributor)
        }
        var resolvedBucketEnabled: [CacheBucket: Bool] = [:]
        for bucket in CacheBucket.allCases {
            resolvedBucketEnabled[bucket] = bucketEnabled[bucket] ?? true
        }
        self.bucketEnabled = resolvedBucketEnabled
        self.sounds = DiskByteCache(
            directory: rootDir.appendingPathComponent(CacheBucket.sounds.dirName),
            maxBytes: Self.computeBucketLimitBytes(
                .sounds,
                totalLimitBytes: clampedTotalLimitBytes,
                bucketEnabled: resolvedBucketEnabled
            ),
            enabled: resolvedBucketEnabled[.sounds] ?? true
        )
        self.textures = DiskByteCache(
            directory: rootDir.appendingPathComponent(CacheBucket.textures.dirName),
            maxBytes: Self.computeBucketLimitBytes(
                .textures,
                totalLimitBytes: clampedTotalLimitBytes,
                bucketEnabled: resolvedBucketEnabled
            ),
            enabled: resolvedBucketEnabled[.textures] ?? true
        )
        self.meshesAssets = DiskByteCache(
            directory: rootDir.appendingPathComponent(CacheBucket.meshesAssets.dirName),
            maxBytes: Self.computeBucketLimitBytes(
                .meshesAssets,
                totalLimitBytes: clampedTotalLimitBytes,
                bucketEnabled: resolvedBucketEnabled
            ),
            enabled: resolvedBucketEnabled[.meshesAssets] ?? true
        )
        self.gltfAssets = DiskByteCache(
            directory: rootDir.appendingPathComponent(CacheBucket.gltfAssets.dirName),
            maxBytes: Self.computeBucketLimitBytes(
                .gltfAssets,
                totalLimitBytes: clampedTotalLimitBytes,
                bucketEnabled: resolvedBucketEnabled
            ),
            enabled: resolvedBucketEnabled[.gltfAssets] ?? true
        )
        self.downloads = DiskByteCache(
            directory: rootDir.appendingPathComponent(CacheBucket.downloads.dirName),
            maxBytes: Self.computeBucketLimitBytes(
                .downloads,
                totalLimitBytes: clampedTotalLimitBytes,
                bucketEnabled: resolvedBucketEnabled
            ),
            enabled: resolvedBucketEnabled[.downloads] ?? true
        )
    }

    func rootDirectory() -> URL {
        configLock.withLock { rootDir }
    }

    func totalLimitBytes() -> Int64 {
        configLock.withLock { totalLimitBytesValue }
    }

    func setTotalLimitMb(_ limitMb: Int) {
        setTotalLimitBytes(
            Int64(min(max(limitMb, 0), Self.maxTotalCacheMb)) * Self.bytesPerMib
        )
    }

    func setTotalLimitBytes(_ bytes: Int64) {
        configLock.withLock {
            totalLimitBytesValue = min(max(0, bytes), Self.maxTotalCacheBytes)
        }
        recomputeLimits()
    }

    func isBucketEnabled(_ bucket: CacheBucket) -> Bool {
        configLock.withLock { bucketEnabled[bucket] ?? true }
    }

    func setBucketEnabled(_ bucket: CacheBucket, enabled: Bool) {
        configLock.withLock {
            bucketEnabled[bucket] = enabled
        }
        diskCacheFor(bucket)?.enabled = enabled
        recomputeLimits()
    }

    /// Atomically update the total limit and all per-bucket enabled flags,
    /// propagating `DiskByteCache.enabled` and recomputing per-bucket limits
    /// once instead of once per property.
    func applyPreferences(totalLimitBytes: Int64, bucketEnabled newBucketEnabled: [CacheBucket: Bool]) {
        let clampedTotal = min(max(0, totalLimitBytes), Self.maxTotalCacheBytes)
        let resolved: [CacheBucket: Bool] = configLock.withLock {
            totalLimitBytesValue = clampedTotal
            for bucket in CacheBucket.allCases {
                bucketEnabled[bucket] = newBucketEnabled[bucket] ?? true
            }
            return bucketEnabled
        }
        for bucket in CacheBucket.allCases {
            diskCacheFor(bucket)?.enabled = resolved[bucket] ?? true
        }
        recomputeLimits()
    }

    /// Move the whole cache tree to a new root, optionally
    /// clearing the old one. iOS has no external-storage
    /// location (D75.3), so there is no `externalLocation`
    /// flag — the overview always reports `false`.
    func configureLocation(_ newRootDir: URL, clearOldLocation: Bool = true) {
        let oldRoot: URL? = configLock.withLock {
            guard rootDir.path != newRootDir.path else { return nil }
            let previous = rootDir
            rootDir = newRootDir
            return previous
        }
        guard let oldRoot else { return }
        try? FileManager.default.createDirectory(
            at: newRootDir, withIntermediateDirectories: true
        )
        sounds.switchDirectory(
            newRootDir.appendingPathComponent(CacheBucket.sounds.dirName),
            clearPreviousDir: clearOldLocation
        )
        textures.switchDirectory(
            newRootDir.appendingPathComponent(CacheBucket.textures.dirName),
            clearPreviousDir: clearOldLocation
        )
        meshesAssets.switchDirectory(
            newRootDir.appendingPathComponent(CacheBucket.meshesAssets.dirName),
            clearPreviousDir: clearOldLocation
        )
        gltfAssets.switchDirectory(
            newRootDir.appendingPathComponent(CacheBucket.gltfAssets.dirName),
            clearPreviousDir: clearOldLocation
        )
        downloads.switchDirectory(
            newRootDir.appendingPathComponent(CacheBucket.downloads.dirName),
            clearPreviousDir: clearOldLocation
        )
        if clearOldLocation {
            try? FileManager.default.removeItem(at: oldRoot)
        }
        recomputeLimits()
    }

    func bucketLimitBytes(_ bucket: CacheBucket) -> Int64 {
        let (limit, enabledMap) = configLock.withLock { (totalLimitBytesValue, bucketEnabled) }
        return Self.computeBucketLimitBytes(bucket, totalLimitBytes: limit, bucketEnabled: enabledMap)
    }

    static func computeBucketLimitBytes(
        _ bucket: CacheBucket,
        totalLimitBytes: Int64,
        bucketEnabled: [CacheBucket: Bool]
    ) -> Int64 {
        if bucketEnabled[bucket] == false || totalLimitBytes <= 0 { return 0 }
        let activeWeight = CacheBucket.allCases
            .filter { bucketEnabled[$0] != false }
            .reduce(0.0) { $0 + $1.weight }
        guard activeWeight > 0 else { return 0 }
        let raw = (Double(totalLimitBytes) * bucket.weight) / activeWeight
        return min(max(Int64(raw.rounded(.toNearestOrAwayFromZero)), 0), totalLimitBytes)
    }

    func clearBucket(_ bucket: CacheBucket) {
        diskCacheFor(bucket)?.clear()
        externalClearer(bucket)
        recomputeLimits()
    }

    func clearAll() {
        sounds.clear()
        textures.clear()
        meshesAssets.clear()
        gltfAssets.clear()
        downloads.clear()
        for bucket in CacheBucket.allCases { externalClearer(bucket) }
        recomputeLimits()
    }

    // MARK: - External storage contributors (s1495)

    /// Register (or replace, by id) an external
    /// contributor. Re-registering the same id is how
    /// the host refreshes owners after a scene rebuild;
    /// it never double-counts (Android builds the list
    /// once in ViewerHost, iOS managers are recreated
    /// per account, so registration is a method here).
    func registerExternalContributor(
        _ contributor: ExternalStorageContributor
    ) {
        configLock.withLock {
            externalContributors.removeAll { $0.id == contributor.id }
            externalContributors.append(contributor)
        }
    }

    func unregisterExternalContributor(id: String) {
        configLock.withLock {
            externalContributors.removeAll { $0.id == id }
        }
    }

    /// Registered ids in reclaim order (purgePriority,
    /// then id for a stable tie-break Android's
    /// sortedBy leaves to list order).
    var registeredExternalContributorIds: [String] {
        externalContributorSnapshot().map(\.id)
    }

    private func externalContributorSnapshot() -> [ExternalStorageContributor] {
        configLock.withLock { externalContributors }
            .sorted {
                ($0.purgePriority, $0.id) < ($1.purgePriority, $1.id)
            }
    }

    /// Per-contributor bytes (shared + per-grid), clamped
    /// at zero like Android's overview merge.
    func externalContributorBytes() -> [String: Int64] {
        var result: [String: Int64] = [:]
        for contributor in externalContributorSnapshot() {
            var total = max(0, contributor.bytesUsedProvider())
            for bytes in contributor.perGridBytesProvider().values {
                total += max(0, bytes)
            }
            result[contributor.id] = total
        }
        return result
    }

    func externalContributorsTotalBytes() -> Int64 {
        externalContributorBytes().values.reduce(0, +)
    }

    /// Reclaim up to `bytesToFree` from contributors in
    /// purgePriority order, each asked only for the
    /// remaining need (Android
    /// `reclaimExternalStorageContributors`).
    @discardableResult
    func reclaimExternalStorageContributors(
        _ bytesToFree: Int64
    ) -> PurgeResult {
        guard bytesToFree > 0 else { return PurgeResult() }
        var remaining = bytesToFree
        var total = PurgeResult()
        for contributor in externalContributorSnapshot() {
            guard remaining > 0 else { break }
            let res = contributor.reclaimer(remaining)
            let freed = max(0, res.bytesFreed)
            if freed > 0 || res.filesRemoved > 0 {
                total += PurgeResult(
                    filesRemoved: max(0, res.filesRemoved),
                    bytesFreed: freed
                )
                remaining = max(0, remaining - freed)
            }
        }
        return total
    }

    func overview() -> CacheOverview {
        let (currentRoot, currentLimit, enabledMap) = configLock.withLock {
            (rootDir, totalLimitBytesValue, bucketEnabled)
        }
        let buckets = CacheBucket.allCases.map { bucket -> BucketStats in
            let disk = diskCacheFor(bucket)?.statsSnapshot()
            let extBytes = max(0, externalBytesProvider(bucket))
            let extCount = max(0, externalEntryCountProvider(bucket))
            return BucketStats(
                bucket: bucket,
                bytesUsed: (disk?.bytesUsed ?? 0) + extBytes,
                limitBytes: Self.computeBucketLimitBytes(
                    bucket, totalLimitBytes: currentLimit, bucketEnabled: enabledMap
                ),
                entryCount: (disk?.entryCount ?? 0) + extCount,
                hits: disk?.hits ?? 0,
                misses: disk?.misses ?? 0,
                enabled: enabledMap[bucket] ?? true
            )
        }
        let totalUsed = buckets.reduce(0) { $0 + $1.bytesUsed }
        let contributorBytes = externalContributorBytes()
        let freeDisk = max(0, freeSpaceProvider(currentRoot))
        let purgeState = cycle120OverviewState(freeDiskBytes: freeDisk)
        return CacheOverview(
            totalBytesUsed: totalUsed,
            totalLimitBytes: currentLimit,
            freeDiskBytes: freeDisk,
            externalLocation: false,
            rootPath: currentRoot.path,
            buckets: buckets,
            minFreeDiskBytes: purgeState.minFreeDiskBytes,
            autoPurgeEnabled: purgeState.autoPurgeEnabled,
            diskPressureActive: purgeState.diskPressureActive,
            totalAutoPurgedFiles: purgeState.totalAutoPurgedFiles,
            totalAutoPurgedBytes: purgeState.totalAutoPurgedBytes,
            lastAutoPurgeMs: purgeState.lastAutoPurgeMs,
            lastPurgeReason: purgeState.lastPurgeReason,
            externalContributorBytes: contributorBytes,
            externalContributorsTotalBytes: contributorBytes.values.reduce(0, +)
        )
    }

    // MARK: - Cycle 120: auto-purge policy (trunk `DiskSpacePolicy` + `autoPurgeIfNeeded`)

    /// All file-backed buckets in the trunk's `allDiskCaches()` order
    /// (DOWNLOADS, SOUNDS, MESHES_ASSETS, TEXTURES, GLTF_ASSETS).
    func allDiskCaches() -> [(CacheBucket, DiskByteCache)] {
        [
            (.downloads, downloads),
            (.sounds, sounds),
            (.meshesAssets, meshesAssets),
            (.textures, textures),
            (.gltfAssets, gltfAssets),
        ]
    }

    func diskSpacePolicy() -> DiskSpacePolicy {
        cycle120PolicyState.withLock { $0.policy }
    }

    func setDiskSpacePolicy(_ newPolicy: DiskSpacePolicy) {
        cycle120PolicyState.withLock { state in
            var p = newPolicy
            p.minFreeDiskBytes = max(0, p.minFreeDiskBytes)
            p.highWaterRatio = min(0.99, max(0.50, p.highWaterRatio))
            p.lowWaterRatio = min(max(0.25, p.lowWaterRatio), p.highWaterRatio)
            p.maxAssetAgeMs = max(0, p.maxAssetAgeMs)
            state.policy = p
        }
    }

    /// Evaluate disk headroom, global cache high-water threshold, and max
    /// asset age, purging the oldest assets in avatar-preserving priority
    /// order when any threshold is crossed.
    ///
    /// Eviction order preserves avatar-critical caches (`GLTF_ASSETS`
    /// and `TEXTURES`) longest, reclaiming `DOWNLOADS`, `SOUNDS`, and
    /// older `MESHES_ASSETS` first.
    func autoPurgeIfNeeded(nowMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000), forceSweep: Bool = false) -> AutoPurgeSummary {
        cycle120PolicyState.withLock { state in
            let currentPolicy = state.policy
            let freeDisk = queryFreeDiskBytesLocked()
            let diskPressure = currentPolicy.minFreeDiskBytes > 0 && freeDisk < currentPolicy.minFreeDiskBytes
            guard currentPolicy.autoPurgeEnabled || forceSweep else {
                return AutoPurgeSummary(diskPressureActive: diskPressure)
            }

            var reclaimed = PurgeResult()
            var reason = PurgeReason.none

            // 1. Stale age sweep: evict untouched assets older than maxAssetAgeMs across all buckets.
            if currentPolicy.maxAssetAgeMs > 0 {
                let cutoff = nowMs - currentPolicy.maxAssetAgeMs
                if cutoff > 0 {
                    for (_, cache) in allDiskCaches() {
                        reclaimed += cache.purgeOlderThan(cutoff)
                    }
                    if reclaimed.filesRemoved > 0 { reason = .staleAge }
                }
            }

            // 2. Low free disk space: reclaim enough to restore minFree + 1/6 headroom (capped 128 MiB).
            let afterAgeFreeDisk = queryFreeDiskBytesLocked()
            let liveFreeDisk = max(afterAgeFreeDisk, freeDisk + reclaimed.bytesFreed)
            if currentPolicy.minFreeDiskBytes > 0 && liveFreeDisk < currentPolicy.minFreeDiskBytes {
                let safetyHeadroom = min(currentPolicy.minFreeDiskBytes / 6, 128 * AssetCacheManager.bytesPerMib)
                let bytesNeeded = max(0, currentPolicy.minFreeDiskBytes + safetyHeadroom - liveFreeDisk)
                let freedForDisk = purgeOldestAcrossBucketsLocked(bytesNeeded)
                reclaimed += freedForDisk
                if freedForDisk.filesRemoved > 0 { reason = .lowDiskSpace }
            }

            // 3. Cache budget high-water: trim oldest assets down to
            //    lowWater when usage reaches highWater (or on a forced
            //    sweep above lowWater).
            let totalUsedNow = totalBytesUsedLocked()
            let currentTotalLimit = totalLimitBytes()
            let highWaterBytes = Int64(Double(currentTotalLimit) * Double(currentPolicy.highWaterRatio))
            let lowWaterBytes = Int64(Double(currentTotalLimit) * Double(currentPolicy.lowWaterRatio))
            if currentTotalLimit > 0 && (totalUsedNow > highWaterBytes || (forceSweep && totalUsedNow > lowWaterBytes)) {
                let overflow = max(0, totalUsedNow - lowWaterBytes)
                let freedForBudget = purgeOldestAcrossBucketsLocked(overflow)
                reclaimed += freedForBudget
                if freedForBudget.filesRemoved > 0 && reason != .lowDiskSpace {
                    reason = (forceSweep && totalUsedNow <= highWaterBytes) ? .manualMaintenance : .cacheHighWater
                }
            }

            if reclaimed.filesRemoved > 0 {
                state.totalAutoPurgedFiles += reclaimed.filesRemoved
                state.totalAutoPurgedBytes += reclaimed.bytesFreed
                state.lastAutoPurgeMs = nowMs
                state.lastPurgeReason = reason
            }

            let finalFree = max(queryFreeDiskBytesLocked(), freeDisk + reclaimed.bytesFreed)
            return AutoPurgeSummary(
                filesRemoved: reclaimed.filesRemoved,
                bytesFreed: reclaimed.bytesFreed,
                reason: reason,
                timestampMs: reclaimed.filesRemoved > 0 ? nowMs : 0,
                diskPressureActive: currentPolicy.minFreeDiskBytes > 0 && finalFree < currentPolicy.minFreeDiskBytes
            )
        }
    }

    /// Reclaim `bytesToFree` oldest-first across buckets in
    /// purge-priority order (lowest first), protecting hot avatar
    /// glTF & textures longest (trunk
    /// `purgeOldestAcrossBucketsLocked`).
    func purgeOldestAcrossBucketsLocked(_ bytesToFree: Int64) -> PurgeResult {
        guard bytesToFree > 0 else { return PurgeResult() }
        var remaining = bytesToFree
        var total = PurgeResult()
        // Android tier 2a (s1495): registered app-private
        // stores reclaim ahead of the managed buckets,
        // in contributor purgePriority order. With none
        // registered this is a no-op and the bucket order
        // below is exactly as before.
        let contributorFreed =
            reclaimExternalStorageContributors(remaining)
        total += contributorFreed
        remaining = max(0, remaining - contributorFreed.bytesFreed)
        guard remaining > 0 else { return total }
        let ordered = allDiskCaches().sorted { $0.0.purgePriority < $1.0.purgePriority }
        for (_, cache) in ordered {
            guard remaining > 0 else { break }
            let used = cache.bytesUsed()
            guard used > 0 else { continue }
            let take = min(used, remaining)
            let res = cache.evictOldest(take)
            total += res
            remaining = max(0, remaining - res.bytesFreed)
        }
        return total
    }

    /// Compute the global multi-grid quota sweep plan across the active
    /// cache and inactive grids (cycle 584).
    func planGlobalQuotaSweep(
        inactiveGrids: [InactiveGridInfo],
        activeGridKey: String,
        sceneActive: Bool,
        forceSweep: Bool = false
    ) -> GlobalQuotaSweepPlan {
        let inactive = GlobalCacheQuotaPolicy.orderedInactiveGrids(
            inactiveGrids,
            activeGridKey: activeGridKey
        )
        let inactiveBytes = inactive.reduce(Int64(0)) { $0 + max($1.bytesUsed, 0) }
        let policy = diskSpacePolicy()
        let activeBytes = cycle120PolicyState.withLock { _ in totalBytesUsedLocked() }
        return GlobalCacheQuotaPolicy.sweepPlan(
            allGridsBytesUsed: activeBytes + inactiveBytes,
            totalLimitBytes: totalLimitBytes(),
            highWaterRatio: Double(policy.highWaterRatio),
            lowWaterRatio: Double(policy.lowWaterRatio),
            forceSweep: forceSweep,
            sceneActive: sceneActive
        )
    }

    /// Split the downloads bucket budget into non-overlapping thirds
    /// (managed, HTTP, Coil) under the global cache quota policy (cycle 584).
    func downloadsBudgetSplit(downloadsEnabled: Bool) -> DownloadsBudgetSplit {
        GlobalCacheQuotaPolicy.downloadsSplit(
            totalDownloadsBytes: downloads.maxBytes(),
            downloadsEnabled: downloadsEnabled
        )
    }

    /// The cycle-120 `overview()` fields, from the policy state.
    /// Accepts a precomputed `freeDiskBytes` queried outside the policy lock
    /// so `overview()` only invokes `freeSpaceProvider` once per snapshot.
    func cycle120OverviewState(freeDiskBytes: Int64? = nil) -> (minFreeDiskBytes: Int64, autoPurgeEnabled: Bool, diskPressureActive: Bool, totalAutoPurgedFiles: Int, totalAutoPurgedBytes: Int64, lastAutoPurgeMs: Int64, lastPurgeReason: PurgeReason) {
        let freeDisk = max(0, freeDiskBytes ?? queryFreeDiskBytesLocked())
        return cycle120PolicyState.withLock { state in
            (
                minFreeDiskBytes: state.policy.minFreeDiskBytes,
                autoPurgeEnabled: state.policy.autoPurgeEnabled,
                diskPressureActive: state.policy.minFreeDiskBytes > 0 && freeDisk < state.policy.minFreeDiskBytes,
                totalAutoPurgedFiles: state.totalAutoPurgedFiles,
                totalAutoPurgedBytes: state.totalAutoPurgedBytes,
                lastAutoPurgeMs: state.lastAutoPurgeMs,
                lastPurgeReason: state.lastPurgeReason
            )
        }
    }

    /// Enforce the global budget (trunk `enforceGlobalBudget`,
    /// cycle-120 shape): recompute per-bucket limits, then reclaim
    /// the overflow oldest-first in purge-priority order. (Pre-120
    /// trimmed the largest-used buckets first; the trunk replaced
    /// that with the avatar-preserving order in 6bb511b5.)
    func enforceGlobalBudget() {
        recomputeLimits()
        // Android counts contributors in the global
        // overflow (allGridsTotalBytesUsed); the reclaim
        // itself then takes contributors first (tier 2a).
        let overflow = max(
            0,
            totalBytesUsedLocked()
                + externalContributorsTotalBytes()
                - totalLimitBytes()
        )
        guard overflow > 0 else { return }
        _ = purgeOldestAcrossBucketsLocked(overflow)
    }

    private func totalBytesUsedLocked() -> Int64 {
        CacheBucket.allCases.reduce(0) { sum, bucket in
            sum + (diskCacheFor(bucket)?.bytesUsed() ?? 0) + max(0, externalBytesProvider(bucket))
        }
    }

    private func queryFreeDiskBytesLocked() -> Int64 {
        max(0, freeSpaceProvider(rootDirectory()))
    }

    // MARK: - Private

    private func recomputeLimits() {
        let (limit, enabledMap) = configLock.withLock { (totalLimitBytesValue, bucketEnabled) }
        sounds.setMaxBytes(Self.computeBucketLimitBytes(.sounds, totalLimitBytes: limit, bucketEnabled: enabledMap))
        textures.setMaxBytes(Self.computeBucketLimitBytes(.textures, totalLimitBytes: limit, bucketEnabled: enabledMap))
        meshesAssets.setMaxBytes(Self.computeBucketLimitBytes(.meshesAssets, totalLimitBytes: limit, bucketEnabled: enabledMap))
        gltfAssets.setMaxBytes(Self.computeBucketLimitBytes(.gltfAssets, totalLimitBytes: limit, bucketEnabled: enabledMap))
        downloads.setMaxBytes(Self.computeBucketLimitBytes(.downloads, totalLimitBytes: limit, bucketEnabled: enabledMap))
    }

    private func diskCacheFor(_ bucket: CacheBucket) -> DiskByteCache? {
        switch bucket {
        case .sounds: return sounds
        case .textures: return textures
        case .meshesAssets: return meshesAssets
        case .gltfAssets: return gltfAssets
        case .downloads: return downloads
        case .streaming: return nil
        }
    }

    /// Human-readable byte count (trunk `formatBytes`): GB
    /// with 2 decimals, MB with 1, KB with 0, bytes plain.
    /// "1073741824 B" never appears — 1 GiB formats "1.00 GB".
    static func formatBytes(_ bytes: Int64) -> String {
        let v = max(0, bytes)
        if v >= bytesPerGib {
            return String(format: "%.2f GB", Double(v) / Double(bytesPerGib))
        } else if v >= bytesPerMib {
            return String(format: "%.1f MB", Double(v) / Double(bytesPerMib))
        } else if v >= 1024 {
            return String(format: "%.0f KB", Double(v) / 1024.0)
        } else {
            return "\(v) B"
        }
    }

    /// Human-readable budget (trunk `formatMbBudget`): exact
    /// GiB as "N GB", other GiB-scale values with 1 decimal,
    /// below 1 GiB as "N MB".
    static func formatMbBudget(_ mb: Int) -> String {
        if mb >= 1024 && mb % 1024 == 0 {
            return "\(mb / 1024) GB"
        } else if mb >= 1024 {
            return String(format: "%.1f GB", Double(mb) / 1024.0)
        } else {
            return "\(mb) MB"
        }
    }
}

/// The persisted cache settings (trunk `Prefs.cacheTotalLimitMb`
/// + `cacheLocationExternal` + per-bucket flags, minus the
/// external-location flag — D75.3). One JSON blob per grid +
/// avatar name in UserDefaults, the shell's settings-store
/// pattern (LodPreferences). `isEnabled` is the iOS global
/// enable/disable: when false the bridge applies a 0-byte total
/// limit, so every bucket refuses puts and reports 0.
struct CachePreferences: Codable, Equatable, Sendable, AccountJSONPreferences {
    var totalLimitMb: Int
    var isEnabled: Bool
    var bucketEnabled: [String: Bool]

    static let defaultTotalLimitMb: Int = AssetCacheManager.defaultTotalCacheMb

    static let `default` = CachePreferences(
        totalLimitMb: defaultTotalLimitMb,
        isEnabled: true,
        bucketEnabled: Dictionary(
            uniqueKeysWithValues: CacheBucket.allCases.map { ($0.dirName, true) }
        )
    )

    /// Clamp every field: the total limit to 256–102,400 MiB,
    /// unknown bucket keys dropped, missing buckets default on.
    func clamped() -> CachePreferences {
        var enabled = bucketEnabled
        for bucket in CacheBucket.allCases where enabled[bucket.dirName] == nil {
            enabled[bucket.dirName] = true
        }
        enabled = enabled.filter { CacheBucket(rawValue: $0.key) != nil }
        return CachePreferences(
            totalLimitMb: min(max(totalLimitMb,
                                  AssetCacheManager.minTotalCacheMb),
                              AssetCacheManager.maxTotalCacheMb),
            isEnabled: isEnabled,
            bucketEnabled: enabled
        )
    }

    func isBucketEnabled(_ bucket: CacheBucket) -> Bool {
        bucketEnabled[bucket.dirName] ?? true
    }

    // MARK: - Per-account persistence (UserDefaults)

    static let prefsDomain = "cache"

    func normalizedForPersistence() -> CachePreferences {
        clamped()
    }
}

/// The on-disk cache root (iOS Caches directory — never
/// Documents, never iCloud-backed). Every cached byte is
/// marked excluded-from-backup, so a device backup never
/// carries the cache and a restore never resurrects stale
/// asset bytes.
enum CacheDirectory {
    /// The per-account cache root:
    /// Caches/LinkpointCache/<accountKey>/. The account key
    /// keeps two accounts' cached bytes apart (D75.1); the
    /// trunk root is one app-wide dir shared by every account.
    static func rootURL(accountKey: String) -> URL {
        let caches = FileManager.default.urls(
            for: .cachesDirectory, in: .userDomainMask
        ).first!
        let baseDir = caches.appendingPathComponent("LinkpointCache", isDirectory: true)
        let safeKey = sanitizeAccountKey(accountKey)
        let candidate = baseDir.appendingPathComponent(safeKey, isDirectory: true)
        var root = AccountFileStore.isContained(candidate, within: baseDir)
            ? candidate
            : baseDir.appendingPathComponent("anonymous", isDirectory: true)
        try? FileManager.default.createDirectory(
            at: root, withIntermediateDirectories: true
        )
        #if !os(Linux)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? root.setResourceValues(values)
        #endif
        return root
    }

    /// The account key for a grid + avatar name: lowercased,
    /// spaces to underscores, anything outside [a-z0-9_.-]
    /// replaced with `_`, capped at 64 characters. A grid key or
    /// name that sanitises to nothing or only dots becomes
    /// "anonymous" — the cache still works, it just shares the
    /// anonymous root.
    static func accountKey(gridKey: String, name: String) -> String {
        sanitizeAccountKey("\(gridKey):\(name)")
    }

    private static func sanitizeAccountKey(_ raw: String) -> String {
        var kept = raw.lowercased().map { ch -> Character in
            if ch == " " { return "_" }
            if ch.isLetter || ch.isNumber || ch == "_" || ch == "-" || ch == "." { return ch }
            return "_"
        }
        if kept.count > 64 { kept = Array(kept.prefix(64)) }
        let key = String(kept).trimmingCharacters(in: CharacterSet(charactersIn: "_"))
        if key.trimmingCharacters(in: CharacterSet(charactersIn: ".")).isEmpty {
            return "anonymous"
        }
        return key
    }

    /// Free bytes on the volume holding the Caches directory
    /// (the settings sheet's "Free space" row).
    static func freeDiskBytes() -> Int64 {
        guard let caches = FileManager.default.urls(
            for: .cachesDirectory, in: .userDomainMask
        ).first
        else { return 0 }
        return (try? FileManager.default.attributesOfFileSystem(forPath: caches.path))?[.systemFreeSize] as? Int64 ?? 0
    }
}

/// The fetcher cache-key scheme + the cap-nil guard (trunk
/// SoundFetcher / AssetFetcher / TextureData / ViewerSession).
/// No iOS fetcher exists yet — these keys are the contract
/// those fetchers will consume when they land, and the guard
/// is the rule they will apply (the AssetStreaming
/// `.pendingBase` pattern). The keys are stable across
/// sessions: a relogin does not re-download what is already
/// on disk.
enum CacheFetchKey {
    static func soundKey(for id: UUID) -> String { "sound_\(id.uuidString)" }
    static func textureKey(for id: UUID) -> String { "tex_\(id.uuidString)" }
    static func meshKey(for id: UUID) -> String { "mesh_\(id.uuidString)" }
    static func materialKey(for id: UUID) -> String { "mat_\(id.uuidString)" }
    static func sculptKey(for id: UUID) -> String { "sculpt_\(id.uuidString)" }
    static func gestureKey(for id: UUID) -> String { "gesture_\(id.uuidString)" }
    static func notecardKey(for id: UUID) -> String { "notecard_\(id.uuidString)" }

    /// The cap-nil guard (trunk `if (cap == null &&
    /// diskCache?.contains(cacheKey) != true) return`): a
    /// fetcher may start a download only when the capability
    /// is known OR the bytes are already on disk. With no
    /// capability and nothing cached, the fetcher waits —
    /// it never fires a capability-less HTTP request.
    static func fetchAllowed(capabilityKnown: Bool, diskContains: Bool) -> Bool {
        capabilityKnown || diskContains
    }
}

/// Coalesces off-main-actor `AssetCacheManager.overview()` refreshes and
/// precomputed background sweep publications so `@MainActor` never blocks on
/// cache locks or filesystem calls and older snapshots cannot overwrite newer ones.
@MainActor
final class CacheOverviewRefreshCoordinator {
    private var sequence: UInt64 = 0
    private var activeTask: Task<Void, Never>?

    func refresh(
        manager: AssetCacheManager?,
        isCurrentManager: @escaping @MainActor (AssetCacheManager) -> Bool,
        apply: @escaping @MainActor (CacheOverview?) -> Void
    ) {
        sequence &+= 1
        let currentSeq = sequence
        activeTask?.cancel()
        guard let manager else {
            activeTask = nil
            apply(nil)
            return
        }
        activeTask = Task.detached(priority: .utility) { [weak self, manager] in
            guard !Task.isCancelled else { return }
            let snapshot = manager.overview()
            await MainActor.run { [weak self] in
                guard let self,
                      self.sequence == currentSeq,
                      isCurrentManager(manager)
                else { return }
                apply(snapshot)
            }
        }
    }

    func publishPrecomputed(
        _ overview: CacheOverview,
        from manager: AssetCacheManager,
        isCurrentManager: @escaping @MainActor (AssetCacheManager) -> Bool,
        apply: @escaping @MainActor (CacheOverview?) -> Void
    ) {
        guard isCurrentManager(manager) else { return }
        sequence &+= 1
        activeTask?.cancel()
        activeTask = nil
        apply(overview)
    }

    func reset() {
        sequence &+= 1
        activeTask?.cancel()
        activeTask = nil
    }
}

/// Serializes off-main-actor cache initialization, preference reconfiguration,
/// and clear operations at `.utility` priority so `@MainActor` never blocks on
/// directory scans, sorts, or file unlinks. Rapid preference updates coalesce
/// cleanly while logout or session switches cancel pending work and discard
/// stale completions.
@MainActor
final class CacheOperationsCoordinator {
    private struct PendingOperation {
        let generation: UInt64
        let coalesceKey: String?
        let work: @Sendable () -> Void
    }

    private let workerQueue = DispatchQueue(label: "linkpoint.cache.operations", qos: .utility)
    private var generation: UInt64 = 0
    private var isRunning: Bool = false
    private var pendingOperations: [PendingOperation] = []
    private var idleContinuations: [CheckedContinuation<Void, Never>] = []

    /// Enqueue an off-main-actor operation on the serial `.utility` queue.
    /// When `coalesceKey` is non-nil and the tail pending operation shares the
    /// same key and generation, the superseded pending operation is replaced in place.
    func enqueue<Result: Sendable>(
        coalesceKey: String? = nil,
        operation: @escaping @Sendable () -> Result,
        onComplete: @escaping @MainActor (Result) -> Void
    ) {
        let capturedGeneration = generation
        let work: @Sendable () -> Void = { [weak self] in
            let result = operation()
            Task { @MainActor [weak self] in
                guard let self else { return }
                if self.generation == capturedGeneration {
                    onComplete(result)
                }
                self.finishCurrentAndDrainNext()
            }
        }
        let item = PendingOperation(
            generation: capturedGeneration,
            coalesceKey: coalesceKey,
            work: work
        )
        if let coalesceKey,
           let lastIndex = pendingOperations.indices.last,
           pendingOperations[lastIndex].coalesceKey == coalesceKey,
           pendingOperations[lastIndex].generation == capturedGeneration {
            pendingOperations[lastIndex] = item
        } else {
            pendingOperations.append(item)
        }
        drainIfIdle()
    }

    /// Increment the coordinator generation and drop all queued operations that
    /// have not started yet. Any currently running operation's completion is
    /// discarded once it finishes.
    func cancelPending() {
        generation &+= 1
        pendingOperations.removeAll()
    }

    /// Await completion of all currently active and queued operations.
    func waitUntilIdle() async {
        guard isRunning || !pendingOperations.isEmpty else { return }
        await withCheckedContinuation { continuation in
            idleContinuations.append(continuation)
        }
    }

    private func drainIfIdle() {
        guard !isRunning else { return }
        guard !pendingOperations.isEmpty else {
            resumeIdleWaiters()
            return
        }
        let next = pendingOperations.removeFirst()
        isRunning = true
        workerQueue.async {
            next.work()
        }
    }

    private func finishCurrentAndDrainNext() {
        isRunning = false
        drainIfIdle()
    }

    private func resumeIdleWaiters() {
        guard !idleContinuations.isEmpty else { return }
        let waiters = idleContinuations
        idleContinuations.removeAll()
        for waiter in waiters {
            waiter.resume()
        }
    }
}

// Session 1713 (iOS): capability-asset failure cooldown
// + exponential backoff policy, mirroring Android
// fc9b5cef (CapabilityAssetCache). iOS has no
// CapabilityAssetCache production caller yet (asset
// fetch lives behind the base bridge), so this is the
// pure policy seam that caller will consume -- no
// live fetch path is claimed. Semantics match Android
// exactly: 30 s base, doubling per recorded transient
// attempt, 300 s cap (cap rises to a larger configured
// base), zero base disables the cooldown, and a
// missing failure record always allows the retry.
// Session 1827 (Android 13c99ecc): HTTP 404/410 are
// NOT permanent -- they cool down like other failures
// and forceRetry always bypasses, so an asset the grid
// later creates (or a region re-entry with a fresh
// cap) is not missing for the whole session. The
// caller owns the bounded failure table: record
// nextAttempts on any cacheable failure (404/410
// included), clear the record on success or cache
// clear/reset.
struct CapabilityAssetRetryPolicy: Equatable {
    static let defaultRetryAfterMs: Int64 = 30_000
    static let maxRetryAfterMs: Int64 = 300_000

    var retryAfterMs: Int64 = defaultRetryAfterMs

    func retryDelayMs(attempts: Int) -> Int64 {
        let base = max(retryAfterMs, 0)
        if base == 0 { return 0 }
        let cap = max(Self.maxRetryAfterMs, base)
        let shift = min(max(attempts - 1, 0), 30)
        let factor = Int64(1) << shift
        return base > cap / factor
            ? cap
            : min(base * factor, cap)
    }

    /// 404/410 classification only -- since s1827 it
    /// carries no permanence; see canRetry.
    static func isMissingAssetStatus(
        status: Int?
    ) -> Bool {
        status == 404 || status == 410
    }

    func canRetry(
        status: Int?,
        forceRetry: Bool,
        failedAtMs: Int64?,
        attempts: Int,
        nowMs: Int64
    ) -> Bool {
        // s1827: forceRetry always wins, 404/410
        // included; otherwise every status (missing
        // included) waits out the same cooldown.
        _ = status
        if forceRetry { return true }
        guard let failedAtMs else { return true }
        return nowMs - failedAtMs
            >= retryDelayMs(attempts: attempts)
    }

    static func nextAttempts(
        previous: Int?
    ) -> Int {
        (previous ?? 0) + 1
    }
}

// Session 1829 (Android 13c99ecc): decode-failure /
// cache-poisoning policy for capability assets. Raw
// bytes reach the disk cache ONLY after a successful
// decode; a disk-sourced decode failure evicts the
// entry (DiskByteCache.removeKeys) and refetches from
// the network once when a capability is available
// (otherwise the decode error surfaces, entry still
// evicted); a download-sourced decode failure evicts
// any RAM/disk raw copy and never persists. Cancellation
// is not a decode failure and never evicts (Android
// rethrows CancellationException untouched). iOS still
// has no CapabilityAssetCache production caller, so
// this is the policy seam that caller consumes.
enum CapabilityAssetDecodePolicy {
    enum Source: Equatable {
        case disk
        case download
    }

    enum Action: Equatable {
        case evictAndRefetchOnce
        case evictAndSurfaceError
        case evictWithoutPersisting
        case surfaceWithoutEvicting
    }

    static func shouldPersistRawBytes(
        decodeSucceeded: Bool
    ) -> Bool {
        decodeSucceeded
    }

    static func onDecodeFailure(
        source: Source,
        capabilityAvailable: Bool,
        isCancellation: Bool
    ) -> Action {
        if isCancellation { return .surfaceWithoutEvicting }
        switch source {
        case .disk:
            return capabilityAvailable
                ? .evictAndRefetchOnce
                : .evictAndSurfaceError
        case .download:
            return .evictWithoutPersisting
        }
    }
}

// Mirror cycle 993 (Android 11e281be): null-UUID
// fail-closed policy for capability assets. The null
// UUID names no asset; callers pass it as "no asset",
// so a capability cache must never fetch, cache, or
// record a failure for it, and must never serve a
// poisoned null-id entry through peek/failure.
// Android enforces this inside CapabilityAssetCache
// (requestWithOutcome, forceRetry included, plus
// peek/failure); iOS still has no CapabilityAssetCache
// production caller, so -- like the retry (s1827) and
// decode (s1829) policies above -- this is the policy
// seam that caller consumes. forceRetry never
// overrides the refusal.
enum CapabilityAssetNullIdPolicy {
    static let nullId = UUID(
        uuidString: "00000000-0000-0000-0000-000000000000"
    )!

    static func isNullId(_ id: UUID) -> Bool {
        id == nullId
    }

    /// Request gate: false for the null id, so no
    /// fetch is issued and no cache/failure entry is
    /// created. forceRetry does not reopen it.
    static func mayRequest(
        id: UUID,
        forceRetry: Bool = false
    ) -> Bool {
        _ = forceRetry
        return !isNullId(id)
    }

    /// Peek gate: a poisoned null-id entry is never
    /// served, even if one somehow exists.
    static func mayServePeek(id: UUID) -> Bool {
        !isNullId(id)
    }

    /// Failure gate: no recorded failure is served
    /// for the null id.
    static func mayServeFailure(id: UUID) -> Bool {
        !isNullId(id)
    }

    // Mirror cycle 1025 (Android ee0d0f0f): bulk
    // snapshots fail closed for the null UUID.
    // Per-id request/peek/failure already refuse it
    // and the fetcher layer filters texture
    // sentinels, but the generic bulk snapshots
    // underneath served a poisoned null-id entry to
    // snapshot consumers. Only the null UUID is
    // dropped here -- blank/invisible/BoM filtering
    // stays at the fetcher layer that knows those
    // ids, exactly as Android scopes it.

    /// Snapshot gate: a poisoned null-id entry is
    /// never served in a bulk snapshot either.
    static func mayServeInSnapshot(id: UUID) -> Bool {
        !isNullId(id)
    }

    /// CapabilityAssetCache.completedEntries()
    /// translation: completed entries with any
    /// null-id entry removed; every other id,
    /// sentinel textures included, passes through
    /// for the fetcher layer to judge.
    static func completedEntries<Value>(
        from completed: [UUID: Value]
    ) -> [UUID: Value] {
        completed.filter { mayServeInSnapshot(id: $0.key) }
    }

    /// MeshSliceDownloader.completedRamIds()
    /// translation: union of RAM header and opaque
    /// mesh ids, null UUID removed so no snapshot
    /// consumer receives a mesh id every per-id
    /// path refuses. Removal/clear stay unguarded.
    static func completedRamIds(
        headerIds: Set<UUID>,
        opaqueIds: Set<UUID>
    ) -> Set<UUID> {
        headerIds.union(opaqueIds)
            .filter { mayServeInSnapshot(id: $0) }
    }
}

// Session 1871 (Android 4bf5604c): sentinel texture
// ids fail closed in the Anim, Settings, and Sound
// fetchers. CapabilityAssetCache refused only the
// null UUID (c993 policy above); an animation or
// settings slot carrying the blank, built-in
// invisible, or a Bakes on Mesh sentinel enqueued a
// doomed ViewerAsset download and failure tombstone
// and could serve a poisoned entry. Session 1905
// (Android 01ca0ca5) adds the default-avatar texture
// UUID to the Anim/Settings predicates; iOS inherits
// it here because isSentinelId delegates to
// isSentinelMaterialId, widened in session 1904 --
// pinned by the s1871 sentinel list, no second
// predicate to drift. iOS has no
// AnimFetcher / SettingsAssetFetcher type yet (asset
// fetch lives behind the base bridge), so this is
// the policy seam those conformers consume, beside
// the retry (s1827), decode (s1829), and null-id
// (c993) policies. The live iOS seams consume it
// today: EepSettingsPolicy.isUsableAssetID (settings)
// and WorldSoundAssetPipeline (sound). forceRetry
// never overrides the refusal.
enum CapabilityAssetSentinelPolicy {
    static func isSentinelId(_ id: UUID) -> Bool {
        AvatarTextureSlots.isSentinelMaterialId(id)
    }

    /// Request gate: false for every sentinel, so no
    /// fetch is issued and no cache/failure entry is
    /// created. forceRetry does not reopen it.
    static func mayRequest(
        id: UUID,
        forceRetry: Bool = false
    ) -> Bool {
        _ = forceRetry
        return !isSentinelId(id)
    }

    /// Fetch gate: a sentinel fetch fails before any
    /// capability or disk lookup.
    static func mayFetch(id: UUID) -> Bool {
        !isSentinelId(id)
    }

    /// Peek gate: a poisoned sentinel entry is never
    /// served, even if one somehow exists.
    static func mayServePeek(id: UUID) -> Bool {
        !isSentinelId(id)
    }

    /// Failure gate: no recorded failure is served
    /// for a sentinel id.
    static func mayServeFailure(id: UUID) -> Bool {
        !isSentinelId(id)
    }

    // Session 1873 (Android 1200901f): raw .oxp
    // export fetches. iOS has no raw-export fetcher
    // yet, so this is the policy seam that fetcher
    // consumes, gated BEFORE any disk-cache serve or
    // HTTP/UDP fetch (a poisoned sentinel cache entry
    // must never be served either). The texture rule
    // is deliberately narrower than mayFetch: the
    // blank, built-in invisible, and transparent
    // textures are real texture assets a face can
    // legitimately carry, so they stay fetchable for
    // texture export; only the null UUID and Bakes
    // on Mesh sentinels name no texture asset.
    // Non-texture export refuses the full sentinel
    // set, matching the notecard/landmark/LSL paths
    // (s1872).

    /// Android fetchRawAssetBytesForExport
    /// texture-typed asset types, verbatim.
    static let rawExportTextureAssetTypes: Set<Int> =
        [0, 12, 15, 18, 19]

    /// Raw texture export gate: false only for the
    /// null UUID and BoM sentinels.
    static func mayFetchRawTextureForExport(
        id: UUID
    ) -> Bool {
        !CapabilityAssetNullIdPolicy.isNullId(id)
            && !AvatarTextureSlots.isBomSentinel(id)
    }

    /// Raw asset export gate by asset type:
    /// texture-typed slots use the narrower texture
    /// rule; every other type (sound, notecard,
    /// script, animation, material, ...) refuses
    /// the full sentinel set.
    static func mayFetchRawAssetForExport(
        id: UUID,
        assetType: Int
    ) -> Bool {
        if rawExportTextureAssetTypes.contains(assetType) {
            return mayFetchRawTextureForExport(id: id)
        }
        return mayFetch(id: id)
    }

    // Session 1874 (Android 1a6b296c): .oxp export
    // audit collection. Android's OxpExportCoordinator
    // filtered only the null UUID when collecting PBR
    // material ids, legacy Blinn-Phong material ids,
    // embedded material textures, and referenced
    // face/light/sculpt textures, so a blank/invisible/
    // BoM sentinel in a material slot was audited (and
    // could be prefetched or sent to RenderMaterials)
    // as a real material, and a BoM sentinel in a
    // texture slot audited as a missing/blocked texture
    // though it names no asset. iOS has no
    // OxpExportCoordinator yet, so this is the policy
    // seam that coordinator consumes, beside the
    // raw-export fetch gates above (s1873): material
    // slots refuse the full sentinel set at
    // collection/audit/prefetch/legacy resolution,
    // texture slots refuse null/BoM while blank,
    // built-in invisible, and transparent stay
    // auditable and bundled, and an inventory record
    // claiming a BoM sentinel (or the null UUID) never
    // indexes as an eligibility match -- blank and
    // invisible inventory records still index, exactly
    // as Android's inventoryByAssetId.

    /// Material-slot audit gate: false for the full
    /// sentinel set (null/blank/invisible/transparent/
    /// BoM), so no sentinel material is collected,
    /// audited, prefetched, or legacy-resolved.
    static func mayAuditMaterialId(_ id: UUID) -> Bool {
        !isSentinelId(id)
    }

    /// Texture-slot audit gate: false only for the
    /// null UUID and BoM sentinels; blank, invisible,
    /// and transparent textures stay auditable.
    static func mayAuditTextureId(_ id: UUID) -> Bool {
        mayFetchRawTextureForExport(id: id)
    }

    /// Inventory-index gate for export eligibility:
    /// a record claiming any sentinel asset (null,
    /// blank, invisible, transparent, or BoM) never
    /// indexes as a match. Session 1875 (Android
    /// 27ad84c5) widened this from null/BoM only: a
    /// poisoned inventory record claiming a sentinel
    /// must not verify creator ownership for export.
    static func mayIndexInventoryAssetIdForExport(
        _ id: UUID
    ) -> Bool {
        !isSentinelId(id)
    }

    /// PBR/legacy material ids to audit or resolve:
    /// sentinel-filtered, de-duplicated, first-seen
    /// order preserved (Android distinct()).
    static func auditableMaterialIds(
        _ ids: [UUID]
    ) -> [UUID] {
        var seen = Set<UUID>()
        return ids.filter {
            mayAuditMaterialId($0) && seen.insert($0).inserted
        }
    }

    /// Referenced/embedded texture ids to audit and
    /// bundle: null/BoM filtered, de-duplicated,
    /// first-seen order preserved.
    static func auditableTextureIds(
        _ ids: [UUID]
    ) -> [UUID] {
        var seen = Set<UUID>()
        return ids.filter {
            mayAuditTextureId($0) && seen.insert($0).inserted
        }
    }

    // Session 1875 (Android 27ad84c5): sentinel
    // task-asset ids are masked and sentinel task or
    // item ids are refused. Android's
    // fetchTaskAssetBytes sent its task, item, owner,
    // and asset ids unchecked, and callers choosing
    // between a ViewerAsset fetch and the task
    // transfer treated only the null UUID as masked,
    // so a sentinel asset id failed the ViewerAsset
    // fetch instead of falling back. iOS has no
    // fetchTaskAssetBytes, BulkScriptRecompiler, or
    // OxpExportCoordinator yet, so this is the policy
    // seam those ports consume, gated BEFORE any
    // TransferRequest is sent. The live iOS seam
    // consuming it today is CommerceInventoryStore's
    // notecard-save readable-asset check, which
    // treated only the null UUID as unreadable.

    /// A readable (ViewerAsset-fetchable) asset id:
    /// nil for a missing id and for every sentinel,
    /// which is masked exactly as when the simulator
    /// masks the asset UUID to the null UUID.
    static func readableAssetId(_ id: UUID?) -> UUID? {
        guard let id, mayFetch(id: id) else { return nil }
        return id
    }

    /// Session 1877 (Android 60efefd2): the
    /// `new_asset` id from a script/notecard save,
    /// masked exactly like the null UUID when it is
    /// a blank/invisible/transparent/BoM sentinel.
    /// A sentinel names no readable text asset, so
    /// it must never be cached under a sentinel
    /// script/notecard key, stamped onto the
    /// inventory/task item, or handed back as the
    /// new asset id; callers fall back to refresh.
    /// Texture uploads do not use this: blank and
    /// invisible are real texture assets there.
    static func newTextAssetIdAfterSave(
        _ id: UUID?
    ) -> UUID? {
        readableAssetId(id)
    }

    // Mirror cycle 1005 (Android 5d5a7f98): sentinel
    // ids in an asset-upload completion reply are
    // masked exactly like the null UUID. A BoM
    // `new_asset` names no minted asset on any
    // upload, and a blank/invisible/transparent
    // `new_asset` names none on a non-texture
    // upload; blank/invisible/transparent stay
    // real on texture uploads, where they name
    // real texture assets. Any sentinel
    // `new_inventory_item` names no minted item.
    // The surviving real id fills both roles (the
    // existing missing-id fallback); a reply with
    // both ids sentinel resolves to nil and the
    // caller fails it like a reply returning
    // neither, so a sentinel is never inserted
    // into inventory or handed back as the result.
    static func uploadCompletionAssetId(
        _ id: UUID?,
        assetType: String
    ) -> UUID? {
        guard let id,
              !CapabilityAssetNullIdPolicy.isNullId(id),
              !AvatarTextureSlots.isBomSentinel(id)
        else { return nil }
        if assetType != "texture" && isSentinelId(id) {
            return nil
        }
        return id
    }

    static func uploadCompletionItemId(
        _ id: UUID?
    ) -> UUID? {
        readableAssetId(id)
    }

    static func resolvedUploadCompletion(
        assetId: UUID?,
        itemId: UUID?,
        assetType: String
    ) -> (assetId: UUID, inventoryItemId: UUID)? {
        let asset = uploadCompletionAssetId(
            assetId, assetType: assetType)
        let item = uploadCompletionItemId(itemId)
        guard let resolved = asset ?? item else {
            return nil
        }
        return (assetId: asset ?? resolved,
                inventoryItemId: item ?? resolved)
    }

    // Session 1878 (Android d89a4e53): BoM sentinel
    // ids in a legacy baked-texture upload reply are
    // masked exactly like the null UUID. Android's
    // uploadLegacyBakedTexture normalized only the
    // null UUID in the UploadBakedTexture completion
    // reply, so an IMG_USE_BAKED_* sentinel returned
    // as new_asset/asset_id was committed as the
    // baked layer id (AgentSetAppearance +
    // lastBakedTextures) with its bake hash cached:
    // the layer rendered the BoM placeholder and
    // never re-uploaded. iOS has no legacy
    // baked-upload client yet, so this is the policy
    // seam that port consumes, beside the cycle-1005
    // upload-completion masking above: a BoM (or
    // null/missing) new_asset falls back to asset_id,
    // a BoM/null asset_id falls through to the UDP
    // upload, and the UDP fallback's returned id gets
    // the same guard -- nil means commit nothing and
    // cache no bake hash. Blank/invisible/transparent
    // stay real texture assets, as on texture
    // uploads (the texture rule, not the full
    // sentinel set).

    /// UploadBakedTexture completion id: the first
    /// of new_asset / asset_id that names a minted
    /// bake; nil when both are missing, null, or BoM
    /// sentinels, so the caller runs the UDP upload
    /// instead of committing a sentinel layer.
    static func legacyBakedTextureUploadId(
        newAsset: UUID?,
        assetId: UUID?
    ) -> UUID? {
        uploadCompletionAssetId(
            newAsset, assetType: "texture")
            ?? uploadCompletionAssetId(
                assetId, assetType: "texture")
    }

    /// UDP baked-upload fallback id: nil for a
    /// missing, null, or BoM sentinel return, so no
    /// sentinel is committed as the baked layer or
    /// cached under its bake hash; blank/invisible/
    /// transparent remain committable texture ids.
    static func legacyBakedTextureUdpUploadId(
        _ id: UUID?
    ) -> UUID? {
        uploadCompletionAssetId(id, assetType: "texture")
    }

    // Session 1881 (Android aaaafdc8): a BoM sentinel
    // names no parcel/pick/classified snapshot or
    // group insignia texture, so it masks exactly
    // like the null UUID at every iOS model layer
    // (inbound profile/directory replies and the
    // outbound pick/classified/group-edit drafts
    // below). Blank/invisible/transparent stay real
    // textures (the texture rule, not the full
    // sentinel set). iOS ParcelEditDraftPolicy has
    // no snapshot/media id fields, so there is no
    // parcel-draft layer to mask here.

    /// Snapshot/insignia texture id: nil for a
    /// missing, null, or BoM sentinel id.
    static func snapshotOrInsigniaId(
        _ id: UUID?
    ) -> UUID? {
        uploadCompletionAssetId(id, assetType: "texture")
    }

    // Session 1882 (Android c033b24f): the same
    // texture rule for profile / First Life image
    // ids -- a BoM sentinel names no profile photo,
    // so it masks like the null UUID inbound
    // (AvatarPropertiesReply-shaped details) and
    // outbound (profile update encode), while
    // blank/invisible stay real.

    /// Profile/FL image texture id: nil for a
    /// missing, null, or BoM sentinel id.
    static func profileImageId(
        _ id: UUID?
    ) -> UUID? {
        snapshotOrInsigniaId(id)
    }

    // Mirror cycle 1009 (Android 2b0c3d87): the
    // same texture rule for MapBlockReply map-tile
    // and ScriptDialog image ids -- a BoM sentinel
    // names no region map tile or dialog texture,
    // so it masks like the null UUID at the model
    // layer, while blank/invisible stay real.
    // Transfer correlation ids (ImageData /
    // ImagePacket / rebake / cached texture) are
    // not display textures and stay untouched,
    // exactly as on Android.

    /// Map-tile / script-dialog image texture id:
    /// nil for a missing, null, or BoM sentinel id.
    static func mapOrDialogImageId(
        _ id: UUID?
    ) -> UUID? {
        snapshotOrInsigniaId(id)
    }

    // Session 1883 (Android 9d6f706d): the same
    // texture rule for the ParcelMediaUpdate /
    // ParcelPropertiesUpdate MediaID -- a BoM
    // sentinel names no parcel media texture, so
    // it masks like the null UUID inbound and
    // outbound, while blank/invisible stay real.
    // The wire parse/encode live in linkpoint-base
    // (base-owned, owed there); this is the iOS
    // model-layer guard every parcel snapshot
    // construction passes through.

    /// Parcel media texture id: nil for a
    /// missing, null, or BoM sentinel id.
    static func parcelMediaId(
        _ id: UUID?
    ) -> UUID? {
        snapshotOrInsigniaId(id)
    }

    // Session 1884 (Android 53ca28ba): the same
    // texture rule for the GetExperienceInfo
    // logo/logo_id -- a BoM sentinel names no
    // experience logo texture, so it masks like
    // the null UUID, while blank/invisible stay
    // real. Masked at ExperienceProfile init, so
    // inbound parse and outbound UpdateExperience
    // encode both pass through it.

    /// Experience logo texture id: nil for a
    /// missing, null, or BoM sentinel id.
    static func experienceLogoId(
        _ id: UUID?
    ) -> UUID? {
        snapshotOrInsigniaId(id)
    }

    // Session 1885 (Android 8b2d9b3c): the same
    // texture rule for RegionHandshake terrain
    // ids -- a BoM sentinel names no terrain
    // detail texture or PBR terrain material, so
    // it masks like the null UUID, while
    // blank/invisible stay real. Android masks at
    // the handshake parse (detail list entries
    // become the null UUID; material list entries
    // become null, i.e. legacy diffuse). The iOS
    // handshake parse lives in linkpoint-base
    // (base-owned, owed there) and
    // WorldTerrainLayerPbrMetadata already fails
    // closed stricter at render resolution
    // (resolveUnownedTextureId); this is the
    // model-layer guard the base-gateway terrain
    // population passes through, so a sentinel
    // never reaches fetch/render as a terrain id.

    /// Terrain detail texture id: the null UUID
    /// for a BoM sentinel id; every other id
    /// (including blank/invisible and the null
    /// UUID itself) passes through unchanged,
    /// matching Android's non-optional detail
    /// list.
    static func terrainDetailTextureId(
        _ id: UUID
    ) -> UUID {
        AvatarTextureSlots.isBomSentinel(id)
            ? CapabilityAssetNullIdPolicy.nullId
            : id
    }

    /// Terrain detail texture ids, masked per
    /// entry in handshake order.
    static func terrainDetailTextureIds(
        _ ids: [UUID]
    ) -> [UUID] {
        ids.map(terrainDetailTextureId)
    }

    // Session 1886 (Android 79f7e0c9): the same
    // texture rule for EEP sky/water texture ids
    // (cloud/bloom/moon/rainbow/halo, water
    // normal/transparent, and the sun disc) -- a
    // BoM sentinel names no sky/water texture, so
    // it masks like the null UUID, while
    // blank/invisible stay real. Android masks in
    // Env.normalizeSky/normalizeWater (fallback ids
    // take the viewer default; the sun id takes
    // null, i.e. no disc). The iOS EEP settings
    // parse lives in linkpoint-base (base-owned,
    // owed there); EepSettingsPolicy is fetch-plan
    // only. This is the model-layer guard the
    // base-gateway environment population passes
    // through, so a sentinel never reaches
    // fetch/bind as a sky/water texture id.

    /// EEP sky/water texture id with a viewer
    /// default: the fallback for a missing, null,
    /// or BoM sentinel id; blank/invisible stay
    /// real. Covers cloud/bloom/moon/rainbow/halo
    /// and water normal/transparent.
    static func environmentTextureId(
        _ id: UUID?,
        fallback: UUID
    ) -> UUID {
        snapshotOrInsigniaId(id) ?? fallback
    }

    /// EEP sun texture id: nil (no disc) for a
    /// missing, null, or BoM sentinel id;
    /// blank/invisible stay real.
    static func environmentSunTextureId(
        _ id: UUID?
    ) -> UUID? {
        snapshotOrInsigniaId(id)
    }

    /// PBR terrain material id: nil for a
    /// missing, null, or BoM sentinel id (legacy
    /// diffuse); blank/invisible stay real.
    static func terrainMaterialId(
        _ id: UUID?
    ) -> UUID? {
        snapshotOrInsigniaId(id)
    }

    /// PBR terrain material ids, masked per entry
    /// in handshake order.
    static func terrainMaterialIds(
        _ ids: [UUID]
    ) -> [UUID?] {
        ids.map { terrainMaterialId($0) }
    }

    /// Task-transfer refusal, checked before
    /// connecting: a sentinel task or item id can
    /// never name a task prim or task-inventory item.
    /// Messages verbatim Android; task checked first.
    static func taskTransferRefusal(
        taskId: UUID,
        itemId: UUID
    ) -> String? {
        if isSentinelId(taskId) {
            return "This task item has no readable task ID."
        }
        if isSentinelId(itemId) {
            return "This task item has no readable item ID."
        }
        return nil
    }

    /// Transfer owner: a missing or sentinel owner
    /// falls back to the agent, like a null or
    /// masked owner.
    static func effectiveTaskOwnerId(
        ownerId: UUID?,
        agentId: UUID
    ) -> UUID {
        readableAssetId(ownerId) ?? agentId
    }

    /// Transfer asset id: a missing or sentinel
    /// asset id is masked to the null UUID; the
    /// transfer is identified by task + item.
    static func effectiveTaskAssetId(
        assetId: UUID?
    ) -> UUID {
        readableAssetId(assetId)
            ?? CapabilityAssetNullIdPolicy.nullId
    }

    /// Export bundle key for task content: the
    /// readable asset id, or the item id when the
    /// asset id is missing or sentinel -- never a
    /// sentinel.
    static func bundledContentAssetId(
        assetId: UUID?,
        itemId: UUID
    ) -> UUID {
        readableAssetId(assetId) ?? itemId
    }

    /// How task content bytes are fetched (Android
    /// OxpExportCoordinator.fetchContentBytes).
    enum TaskContentFetchRoute: Equatable {
        case taskTransfer
        case rawAsset(UUID)
        case none
    }

    /// A masked asset id routes through the task
    /// transfer for every content type, as do
    /// scripts and notecards with a readable task;
    /// a sentinel task or item id can never be
    /// transferred, so only a readable asset id may
    /// still be raw-fetched then. If the transfer
    /// returns nothing, the caller falls back to
    /// the raw fetch when the asset id is readable,
    /// exactly as Android.
    static func taskContentFetchRoute(
        taskId: UUID?,
        itemId: UUID,
        assetId: UUID?,
        isScript: Bool,
        isNotecard: Bool
    ) -> TaskContentFetchRoute {
        let readable = readableAssetId(assetId)
        if let taskId,
           taskTransferRefusal(
               taskId: taskId, itemId: itemId) == nil,
           readable == nil || isScript || isNotecard {
            return .taskTransfer
        }
        if let readable {
            return .rawAsset(readable)
        }
        return .none
    }

    // Mirror cycle 1004 iOS leg (Android 4e1a8ef9):
    // sentinel script asset ids refused in the editor
    // load mode and the LSL include resolver. Android
    // widened LslScriptEditorLogic.isMaskedOrMissingAssetId
    // from null-only to null/blank/invisible/transparent/
    // BoM (session 1908: default-avatar too, Android
    // d4599db8), so a sentinel task script loads via task
    // transfer and a sentinel inventory script fails
    // closed instead of ViewerAsset-fetching a texture
    // sentinel; InventoryLslIncludeResolver likewise
    // refuses a sentinel asset id without fetching or
    // caching under the sentinel key. iOS has no LSL
    // script editor or include resolver yet, so this is
    // the policy seam those ports consume, beside the
    // s1875 task-asset seam in CapabilityAssetSentinelPolicy
    // (Linkpoint/StreamingCache.swift): append the members
    // below inside that enum, before its closing brace.
    // iOS parameters: the future editor is a single-window
    // touch sheet; resolve the load mode once at sheet
    // presentation (no polling, no background fetch under
    // iOS lifecycle limits), keep the sheet inside the
    // safe area, and surface missingAssetError / the
    // include refusal in-sheet -- never a ViewerAsset
    // fetch of a sentinel, never boilerplate injected
    // over a masked existing script.


    /// Android isMaskedOrMissingAssetId: nil, the null
    /// UUID, blank, built-in invisible/transparent,
    /// default-avatar, and BoM sentinels name no
    /// readable script asset (Android d4599db8 added
    /// default-avatar to the editor, bulk-recompiler,
    /// and include-resolver gates; here it arrives via
    /// readableAssetId -> isSentinelId ->
    /// isSentinelMaterialId, widened in session 1904).
    /// Exactly readableAssetId == nil (s1875), so the
    /// editor, include resolver, bulk recompiler, and
    /// task-transfer seams can never disagree on the
    /// sentinel set. Texture/thumbnail paths keep
    /// default-avatar as a real texture.
    static func isMaskedOrMissingScriptAssetId(
        _ assetId: UUID?
    ) -> Bool {
        readableAssetId(assetId) == nil
    }

    /// How the script editor loads source (Android
    /// LslScriptLoadMode). viewerAsset carries the
    /// readable id, so a sentinel can never reach a
    /// ViewerAsset fetch through this seam.
    enum ScriptEditorLoadMode: Equatable {
        /// Explicitly created brand-new script item;
        /// seed with the default LSL source.
        case newScriptTemplate
        /// Non-modifiable task script; do not fetch
        /// source or inject boilerplate.
        case taskRestrictedReadOnly
        /// Existing script with a readable asset id;
        /// fetch via ViewerAsset.
        case viewerAsset(UUID)
        /// Existing modifiable task script with a
        /// masked asset id; fetch via task transfer.
        case taskTransfer
        /// Existing non-task script whose asset id is
        /// missing/masked; fail closed, no boilerplate.
        case missingAssetError
    }

    /// Android resolveLoadMode, precedence verbatim:
    /// new-script template first, then read-only task
    /// restriction, then a readable asset id, then
    /// task transfer for a masked task script, else
    /// fail closed.
    static func scriptEditorLoadMode(
        isTaskScript: Bool,
        assetId: UUID?,
        isNewScript: Bool = false,
        readOnly: Bool = false
    ) -> ScriptEditorLoadMode {
        if isNewScript && !readOnly {
            return .newScriptTemplate
        }
        if isTaskScript && readOnly {
            return .taskRestrictedReadOnly
        }
        if let readable = readableAssetId(assetId) {
            return .viewerAsset(readable)
        }
        if isTaskScript {
            return .taskTransfer
        }
        return .missingAssetError
    }

    /// LSL include refusal (Android
    /// InventoryLslIncludeResolver): a matched
    /// inventory script whose asset id is missing or
    /// sentinel fails closed with Android's verbatim
    /// message; the caller must not fetch it and must
    /// not cache anything under the sentinel key.
    /// Nil when the asset id is readable and the
    /// include may be fetched (and cached by that id).
    static func lslIncludeRefusal(
        itemName: String,
        assetId: UUID?
    ) -> String? {
        guard isMaskedOrMissingScriptAssetId(assetId)
        else { return nil }
        return "Inventory script \"\(itemName)\""
            + " has no readable asset ID"
    }

    // Session 1901 (Android 36950850): sentinel ids
    // fail closed in LegacyMaterialFetcher. The glTF
    // MaterialFetcher already refused the full
    // sentinel set, but the legacy (Blinn-Phong)
    // fetcher refused only the null UUID, so a legacy
    // material slot carrying a blank, invisible, or
    // BoM texture sentinel (corrupt or hand-edited
    // prim data) enqueued a doomed RenderMaterials
    // fetch, cached the result or a failure tombstone
    // for it, and put() stored a material under the
    // sentinel id. iOS has no LegacyMaterialFetcher
    // type yet (legacy resolution lives behind the
    // base bridge), so this is the policy seam that
    // fetcher consumes, beside the s1871 sentinel
    // policy it extends: every per-id path --
    // peek/isPending/failure/put/invalidate/request --
    // refuses the full set, invalidate included
    // exactly as Android scopes it (a poisoned entry
    // is never served, so refusing its invalidation
    // changes nothing observable). The sentinel set
    // is isSentinelId verbatim: null, blank, built-in
    // invisible/transparent/default-avatar, BoM
    // (default-avatar inherited since session 1904;
    // named here session 1906, Android 890fdbc).

    /// Android isSentinelLegacyMaterialId: the null
    /// and blank UUIDs, built-in invisible and
    /// default-avatar textures, and Bakes on Mesh
    /// sentinels can never name a legacy material.
    static func isSentinelLegacyMaterialId(
        _ id: UUID
    ) -> Bool {
        isSentinelId(id)
    }

    /// Request gate: false for every sentinel, so no
    /// RenderMaterials fetch is issued and no
    /// cache/failure entry is created.
    static func mayRequestLegacyMaterial(
        id: UUID
    ) -> Bool {
        !isSentinelLegacyMaterialId(id)
    }

    /// Peek gate: a poisoned sentinel entry is never
    /// served, even if one somehow exists.
    static func mayServeLegacyMaterialPeek(
        id: UUID
    ) -> Bool {
        !isSentinelLegacyMaterialId(id)
    }

    /// Pending gate: a sentinel is never reported
    /// queued or in flight.
    static func mayReportLegacyMaterialPending(
        id: UUID
    ) -> Bool {
        !isSentinelLegacyMaterialId(id)
    }

    /// Failure gate: no recorded failure is served
    /// for a sentinel id.
    static func mayServeLegacyMaterialFailure(
        id: UUID
    ) -> Bool {
        !isSentinelLegacyMaterialId(id)
    }

    /// Put gate: a material is never stored under a
    /// sentinel id (Android put() early-return).
    static func mayStoreLegacyMaterial(
        id: UUID
    ) -> Bool {
        !isSentinelLegacyMaterialId(id)
    }

    /// Invalidate gate: Android invalidate() also
    /// early-returns for sentinels; the poisoned
    /// entry it would remove is unservable anyway.
    static func mayInvalidateLegacyMaterial(
        id: UUID
    ) -> Bool {
        !isSentinelLegacyMaterialId(id)
    }
}
