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
enum CacheBucket: String, CaseIterable {
    case sounds = "sounds"
    case streaming = "streaming"
    case textures = "textures"
    case meshesAssets = "meshes_assets"
    case gltfAssets = "gltf_assets"
    case downloads = "downloads"

    /// The directory name under the cache root (trunk
    /// `dirName`).
    var dirName: String { rawValue }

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
struct BucketStats: Equatable {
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
struct CacheOverview: Equatable {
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
final class DiskByteCache {
    /// One cached entry as the store sees it.
    struct Entry {
        let fileName: String
        let sizeBytes: Int64
        var lastAccessMs: Int64
    }

    /// The stats snapshot (trunk `StatsSnapshot`).
    struct StatsSnapshot: Equatable {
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
    /// The trunk's `@Volatile var enabled`.
    var enabled: Bool

    /// Recursive lock: public methods hold it; private `*Locked`
    /// helpers assume it (the engine's IO thread writes while the
    /// main actor reads).
    private let lock = NSRecursiveLock()

    /// Cycle-120 write-behind hook storage (see
    /// `BackgroundAssetCache.swift` for the accessors).
    let cycle120Hooks = DiskByteCacheCycle120Hooks()

    private var entries: [String: Entry] = [:]
    /// Access order, least-recently-used first. `get` moves the
    /// key to the end; eviction takes from the front. Swift
    /// dictionaries are unordered, so the order lives here
    /// (the trunk gets it free from LinkedHashMap accessOrder).
    private var order: [String] = []

    init(directory: URL, maxBytes: Int64, enabled: Bool = true) {
        self.dir = directory
        self.maxBytesValue = max(0, maxBytes)
        self.enabled = enabled
        lock.withLock {
            scanDirectoryLocked()
            _ = trimToSizeLocked(maxBytesValue)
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
                enabled: enabled
            )
        }
    }

    func setMaxBytes(_ newMaxBytes: Int64) {
        lock.withLock {
            maxBytesValue = max(0, newMaxBytes)
            _ = trimToSizeLocked(maxBytesValue)
        }
    }

    /// Move the store to a new directory, optionally clearing
    /// the previous one. A move to the same path is a no-op
    /// (trunk `switchDirectory`).
    func switchDirectory(_ newDir: URL, clearPreviousDir: Bool = true) {
        lock.withLock {
            guard dir.path != newDir.path else { return }
            let oldDir = dir
            if clearPreviousDir {
                DiskByteCache.deleteDirectoryContents(oldDir)
            }
            dir = newDir
            entries.removeAll()
            order.removeAll()
            bytesUsedValue = 0
            scanDirectoryLocked()
            _ = trimToSizeLocked(maxBytesValue)
        }
    }

    /// The cached bytes for `key`, or nil on a miss / when
    /// disabled / when the file is gone or unreadable. A hit
    /// refreshes the entry's last-access time AND the file's
    /// modification date, so restarts preserve approximate
    /// recency (trunk `get`). Cycle 120: an in-flight
    /// background write (via `pendingReader`) counts as a hit
    /// and is returned before touching disk.
    func get(key: String) -> Data? {
        guard enabled else { return nil }
        if let pending = cycle120Hooks.pendingReader?(key) {
            lock.withLock { hits += 1 }
            return pending
        }
        return lock.withLock {
            let fileName = DiskByteCache.hashedFileName(key: key)
            guard let entry = entries[fileName] else {
                misses += 1
                return nil
            }
            let file = dir.appendingPathComponent(fileName)
            guard FileManager.default.fileExists(atPath: file.path) else {
                removeEntry(fileName: fileName, sizeBytes: entry.sizeBytes)
                misses += 1
                return nil
            }
            do {
                let data = try Data(contentsOf: file)
                let now = Date()
                entries[fileName]?.lastAccessMs = Int64(now.timeIntervalSince1970 * 1000)
                touch(fileName: fileName)
                try? FileManager.default.setAttributes(
                    [.modificationDate: now], ofItemAtPath: file.path
                )
                hits += 1
                return data
            } catch {
                removeEntry(fileName: fileName, sizeBytes: entry.sizeBytes)
                try? FileManager.default.removeItem(at: file)
                misses += 1
                return nil
            }
        }
    }

    /// True when the key has a live file on disk. A stale entry
    /// (file gone) is dropped and counts as absent (trunk
    /// `contains` — it does NOT count a hit or a miss).
    /// Cycle 120: an in-flight background write counts as present.
    func contains(key: String) -> Bool {
        guard enabled else { return false }
        if cycle120Hooks.pendingReader?(key) != nil { return true }
        return lock.withLock {
            let fileName = DiskByteCache.hashedFileName(key: key)
            guard let entry = entries[fileName] else { return false }
            let file = dir.appendingPathComponent(fileName)
            guard FileManager.default.fileExists(atPath: file.path) else {
                removeEntry(fileName: fileName, sizeBytes: entry.sizeBytes)
                return false
            }
            return true
        }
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
        var written = false
        var size: Int64 = 0
        lock.withLock {
            (written, size) = writeEntryLocked(key: key, data: data, timestampMs: timestampMs, preTrim: true)
        }
        if written { cycle120Hooks.onBytesWritten?(size) }
    }

    /// Synchronous disk write used directly or by
    /// `BackgroundAssetCacheEngine`'s IO worker (trunk
    /// `putImmediate`). Unlike `put`, it does NOT pre-trim: it
    /// writes, then trims to the limit.
    func putImmediate(key: String, data: Data, timestampMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)) {
        guard enabled, !data.isEmpty else { return }
        var written = false
        var size: Int64 = 0
        lock.withLock {
            (written, size) = writeEntryLocked(key: key, data: data, timestampMs: timestampMs, preTrim: false)
        }
        if written { cycle120Hooks.onBytesWritten?(size) }
    }

    /// Shared write path. `preTrim` is the pre-existing `put`
    /// rule (trim LRU entries BEFORE writing so the incoming
    /// entry fits); `putImmediate` follows the trunk shape
    /// (write, then trim to the limit). Called with the lock held.
    private func writeEntryLocked(key: String, data: Data, timestampMs: Int64, preTrim: Bool) -> (Bool, Int64) {
        let size = Int64(data.count)
        let fileName = DiskByteCache.hashedFileName(key: key)
        guard maxBytesValue > 0, size <= maxBytesValue else { return (false, size) }
        try? FileManager.default.createDirectory(
            at: dir, withIntermediateDirectories: true
        )
        guard FileManager.default.fileExists(atPath: dir.path) else { return (false, size) }

        if let old = entries.removeValue(forKey: fileName) {
            bytesUsedValue = max(0, bytesUsedValue - old.sizeBytes)
            order.removeAll { $0 == fileName }
        }
        if preTrim { _ = trimToSizeLocked(max(0, maxBytesValue - size)) }

        let target = dir.appendingPathComponent(fileName)
        let tmp = dir.appendingPathComponent(fileName + ".tmp")
        do {
            try data.write(to: tmp, options: [.atomic])
            if FileManager.default.fileExists(atPath: target.path) {
                try FileManager.default.removeItem(at: target)
            }
            do {
                try FileManager.default.moveItem(at: tmp, to: target)
            } catch {
                // The trunk falls back to copy-then-delete when
                // the rename fails; same here.
                try FileManager.default.copyItem(at: tmp, to: target)
                try? FileManager.default.removeItem(at: tmp)
            }
            let date = Date(timeIntervalSince1970: TimeInterval(timestampMs) / 1000)
            try? FileManager.default.setAttributes(
                [.modificationDate: date], ofItemAtPath: target.path
            )
            entries[fileName] = Entry(
                fileName: fileName, sizeBytes: size, lastAccessMs: timestampMs
            )
            order.append(fileName)
            bytesUsedValue += size
            _ = trimToSizeLocked(maxBytesValue)
            return (true, size)
        } catch {
            try? FileManager.default.removeItem(at: tmp)
            return (false, size)
        }
    }

    /// Trim least-recently-used entries until usage fits
    /// `targetBytes` (trunk `trimToSize`). Cycle 120: returns
    /// the `PurgeResult` the auto-purge accounting needs.
    func trimToSize(_ targetBytes: Int64) -> PurgeResult {
        lock.withLock { trimToSizeLocked(max(0, targetBytes)) }
    }

    /// Evict the least-recently-used entries until at least
    /// `bytesToFree` bytes have been reclaimed (trunk
    /// `evictOldest`, cycle 120).
    func evictOldest(_ bytesToFree: Int64) -> PurgeResult {
        guard bytesToFree > 0 else { return PurgeResult() }
        return lock.withLock {
            let target = max(0, bytesUsedValue - bytesToFree)
            return trimToSizeLocked(target)
        }
    }

    /// Purge entries whose last-access timestamp is strictly
    /// older than `cutoffEpochMs` (trunk `purgeOlderThan`,
    /// cycle 120).
    func purgeOlderThan(_ cutoffEpochMs: Int64) -> PurgeResult {
        guard cutoffEpochMs > 0 else { return PurgeResult() }
        return lock.withLock {
            var removed = 0
            var freed: Int64 = 0
            for (name, entry) in entries where entry.lastAccessMs < cutoffEpochMs {
                try? FileManager.default.removeItem(at: dir.appendingPathComponent(name))
                bytesUsedValue = max(0, bytesUsedValue - entry.sizeBytes)
                removed += 1
                freed += entry.sizeBytes
                entries.removeValue(forKey: name)
                order.removeAll { $0 == name }
            }
            return PurgeResult(filesRemoved: removed, bytesFreed: freed)
        }
    }

    /// Drop every entry and reset hits/misses to zero (trunk
    /// `clear`).
    func clear() {
        lock.withLock {
            entries.removeAll()
            order.removeAll()
            bytesUsedValue = 0
            hits = 0
            misses = 0
            DiskByteCache.deleteDirectoryContents(dir)
        }
    }

    // MARK: - Private

    private func touch(fileName: String) {
        order.removeAll { $0 == fileName }
        order.append(fileName)
    }

    private func removeEntry(fileName: String, sizeBytes: Int64) {
        entries.removeValue(forKey: fileName)
        order.removeAll { $0 == fileName }
        bytesUsedValue = max(0, bytesUsedValue - sizeBytes)
    }

    private func scanDirectoryLocked() {
        entries.removeAll()
        order.removeAll()
        bytesUsedValue = 0
        let fm = FileManager.default
        if !fm.fileExists(atPath: dir.path) {
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            return
        }
        guard let files = try? fm.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey]
        )
        else { return }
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
        // Oldest last-modified first, so the access-order list
        // evicts oldest first (trunk `scanDirectoryLocked`).
        scanned.sort { $0.lastAccessMs < $1.lastAccessMs }
        for entry in scanned {
            entries[entry.fileName] = entry
            order.append(entry.fileName)
            bytesUsedValue += entry.sizeBytes
        }
    }

    private func trimToSizeLocked(_ limit: Int64) -> PurgeResult {
        guard bytesUsedValue > limit else { return PurgeResult() }
        var removed = 0
        var freed: Int64 = 0
        var evictedCount = 0
        while bytesUsedValue > limit, evictedCount < order.count {
            let oldest = order[evictedCount]
            evictedCount += 1
            guard let entry = entries.removeValue(forKey: oldest) else { continue }
            try? FileManager.default.removeItem(
                at: dir.appendingPathComponent(oldest)
            )
            bytesUsedValue = max(0, bytesUsedValue - entry.sizeBytes)
            removed += 1
            freed += entry.sizeBytes
        }
        if evictedCount > 0 {
            order.removeFirst(evictedCount)
        }
        return PurgeResult(filesRemoved: removed, bytesFreed: freed)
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
final class AssetCacheManager {
    static let bytesPerMib: Int64 = 1024 * 1024
    static let bytesPerGib: Int64 = 1024 * 1024 * 1024
    static let minTotalCacheMb: Int = 256
    static let defaultTotalCacheMb: Int = 2048 // 2 GiB
    static let maxTotalCacheMb: Int = 100 * 1024 // 100 GiB = 102,400 MiB
    static let maxTotalCacheBytes: Int64 = 100 * bytesPerGib // 107,374,182,400 bytes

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

    func rootDirectory() -> URL { rootDir }
    func totalLimitBytes() -> Int64 { totalLimitBytesValue }

    func setTotalLimitMb(_ limitMb: Int) {
        setTotalLimitBytes(
            Int64(min(max(limitMb, 0), Self.maxTotalCacheMb)) * Self.bytesPerMib
        )
    }

    func setTotalLimitBytes(_ bytes: Int64) {
        totalLimitBytesValue = min(max(0, bytes), Self.maxTotalCacheBytes)
        recomputeLimits()
    }

    func isBucketEnabled(_ bucket: CacheBucket) -> Bool {
        bucketEnabled[bucket] ?? true
    }

    func setBucketEnabled(_ bucket: CacheBucket, enabled: Bool) {
        bucketEnabled[bucket] = enabled
        diskCacheFor(bucket)?.enabled = enabled
        recomputeLimits()
    }

    /// Move the whole cache tree to a new root, optionally
    /// clearing the old one. iOS has no external-storage
    /// location (D75.3), so there is no `externalLocation`
    /// flag — the overview always reports `false`.
    func configureLocation(_ newRootDir: URL, clearOldLocation: Bool = true) {
        guard rootDir.path != newRootDir.path else { return }
        try? FileManager.default.createDirectory(
            at: newRootDir, withIntermediateDirectories: true
        )
        let oldRoot = rootDir
        rootDir = newRootDir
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

    func bucketLimitBytes(_ bucket: CacheBucket) -> Int64 {
        Self.computeBucketLimitBytes(
            bucket,
            totalLimitBytes: totalLimitBytesValue,
            bucketEnabled: bucketEnabled
        )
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

    func overview() -> CacheOverview {
        let buckets = CacheBucket.allCases.map { bucket -> BucketStats in
            let disk = diskCacheFor(bucket)?.statsSnapshot()
            let extBytes = max(0, externalBytesProvider(bucket))
            let extCount = max(0, externalEntryCountProvider(bucket))
            return BucketStats(
                bucket: bucket,
                bytesUsed: (disk?.bytesUsed ?? 0) + extBytes,
                limitBytes: bucketLimitBytes(bucket),
                entryCount: (disk?.entryCount ?? 0) + extCount,
                hits: disk?.hits ?? 0,
                misses: disk?.misses ?? 0,
                enabled: bucketEnabled[bucket] ?? true
            )
        }
        let totalUsed = buckets.reduce(0) { $0 + $1.bytesUsed }
        let freeDisk = max(0, freeSpaceProvider(rootDir))
        let purgeState = cycle120OverviewState()
        return CacheOverview(
            totalBytesUsed: totalUsed,
            totalLimitBytes: totalLimitBytesValue,
            freeDiskBytes: freeDisk,
            externalLocation: false,
            rootPath: rootDir.path,
            buckets: buckets,
            minFreeDiskBytes: purgeState.minFreeDiskBytes,
            autoPurgeEnabled: purgeState.autoPurgeEnabled,
            diskPressureActive: purgeState.diskPressureActive,
            totalAutoPurgedFiles: purgeState.totalAutoPurgedFiles,
            totalAutoPurgedBytes: purgeState.totalAutoPurgedBytes,
            lastAutoPurgeMs: purgeState.lastAutoPurgeMs,
            lastPurgeReason: purgeState.lastPurgeReason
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
            let highWaterBytes = Int64(Double(totalLimitBytesValue) * Double(currentPolicy.highWaterRatio))
            let lowWaterBytes = Int64(Double(totalLimitBytesValue) * Double(currentPolicy.lowWaterRatio))
            if totalLimitBytesValue > 0 && (totalUsedNow > highWaterBytes || (forceSweep && totalUsedNow > lowWaterBytes)) {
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

    /// The cycle-120 `overview()` fields, from the policy state.
    func cycle120OverviewState() -> (minFreeDiskBytes: Int64, autoPurgeEnabled: Bool, diskPressureActive: Bool, totalAutoPurgedFiles: Int, totalAutoPurgedBytes: Int64, lastAutoPurgeMs: Int64, lastPurgeReason: PurgeReason) {
        cycle120PolicyState.withLock { state in
            let freeDisk = queryFreeDiskBytesLocked()
            return (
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
        let overflow = max(0, totalBytesUsedLocked() - totalLimitBytesValue)
        guard overflow > 0 else { return }
        _ = purgeOldestAcrossBucketsLocked(overflow)
    }

    private func totalBytesUsedLocked() -> Int64 {
        CacheBucket.allCases.reduce(0) { sum, bucket in
            sum + (diskCacheFor(bucket)?.bytesUsed() ?? 0) + max(0, externalBytesProvider(bucket))
        }
    }

    private func queryFreeDiskBytesLocked() -> Int64 {
        max(0, freeSpaceProvider(rootDir))
    }

    // MARK: - Private

    private func recomputeLimits() {
        sounds.setMaxBytes(bucketLimitBytes(.sounds))
        textures.setMaxBytes(bucketLimitBytes(.textures))
        meshesAssets.setMaxBytes(bucketLimitBytes(.meshesAssets))
        gltfAssets.setMaxBytes(bucketLimitBytes(.gltfAssets))
        downloads.setMaxBytes(bucketLimitBytes(.downloads))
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
struct CachePreferences: Codable, Equatable {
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

    private static let prefsDomain = "cache"

    /// One key per account: the grid key and the avatar name
    /// the bridge logged in with. No password or token ever
    /// lives here — the cache holds asset bytes only (D75.4).
    static func prefsKey(gridKey: String, name: String) -> String {
        AccountUserDefaults.key(domain: prefsDomain, gridKey: gridKey, name: name)
    }

    /// Load the stored preferences for an account, or the
    /// defaults when nothing was ever stored. A stored value
    /// outside its range is clamped, never trusted as-is.
    static func load(gridKey: String, name: String, defaults: UserDefaults = .standard) -> CachePreferences {
        AccountUserDefaults.loadJSON(
            CachePreferences.self,
            domain: prefsDomain,
            gridKey: gridKey,
            name: name,
            defaultValue: .default,
            defaults: defaults
        ).clamped()
    }

    /// Store these preferences for an account.
    func save(gridKey: String, name: String, defaults: UserDefaults = .standard) {
        AccountUserDefaults.saveJSON(
            self,
            domain: Self.prefsDomain,
            gridKey: gridKey,
            name: name,
            defaults: defaults
        )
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
        var root = caches
            .appendingPathComponent("LinkpointCache")
            .appendingPathComponent(accountKey)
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
    /// dropped, capped at 64 characters. A grid key or name
    /// that sanitises to nothing becomes "anonymous" — the
    /// cache still works, it just shares the anonymous root.
    static func accountKey(gridKey: String, name: String) -> String {
        let raw = "\(gridKey):\(name)".lowercased()
        var kept = raw.map { ch -> Character in
            if ch == " " { return "_" }
            if ch.isLetter || ch.isNumber || ch == "_" || ch == "-" || ch == "." { return ch }
            return "_"
        }
        if kept.count > 64 { kept = Array(kept.prefix(64)) }
        let key = String(kept).trimmingCharacters(in: CharacterSet(charactersIn: "_"))
        return key.isEmpty ? "anonymous" : key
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
