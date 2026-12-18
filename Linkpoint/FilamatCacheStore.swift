// Linkpoint for iOS — bounded on-device `.filamat` cache.
//
// Session 1496, bounded-stores remainder from Android
// 5726655a ("Bound app-private stores and register them in
// AssetCacheManager"): the MobileMaterialCompiler slice.
// Android compiles `.mat` source on-device with
// filamat-android and caches the binaries in
// `noBackupFilesDir/filamat_cache`, bounded by a
// DeviceTier cap (16 MiB default / 6 MiB constrained),
// registered as the priority-2 external contributor, with
// stale-version pruning, oldest-first budget enforcement,
// and `.tmp`-first low-disk reclaim.
//
// iOS has no material compiler yet — the 20 `.filamat`
// bundles ship precompiled in the app bundle
// (FilamentMaterialCatalog) — so this store is the bounded
// cache half of that contract, ready for a compiler or a
// downloaded-materials path to write into: same directory
// name, same caps, same contributor id and priority, same
// eviction order. Nothing writes here yet, so on a current
// install the directory does not exist, the contributor
// reports zero bytes, and reclaim is a no-op; registering
// it now means the accounting is already correct the day
// a writer lands, instead of a cache growing uncounted
// until someone remembers to register it.
//
// Semantics mirror Android's MobileMaterialCompiler:
// - `updateMaxCacheBytes` clamps at zero and enforces
//   immediately (Android enforces when a context is
//   provided; the store always has its directory, so it
//   always enforces). A zero cap disables budget
//   enforcement, matching Android's `maxCacheBytes <= 0`
//   early return — it does not mean "delete everything".
// - Budget enforcement counts `.filamat` files only and
//   evicts oldest-modified first (name breaks ties),
//   never the just-written protected file.
// - Reclaim deletes leftover `.tmp` files first, then
//   oldest `.filamat` binaries, until the requested bytes
//   are freed.
// - Stale pruning deletes `.tmp` files and `.filamat`
//   files whose name lacks the active
//   `_<target>_v<version>_` marker, then enforces.
// - A cache read touches the file's modification time,
//   so eviction order is least-recently-used, as on
//   Android (setLastModified on hit).
// - `totalBytes` counts every regular file in the
//   directory, matching Android `cacheSizeBytes`.

import Foundation

enum FilamatCacheStoreError: Error, Equatable {
    /// Store/read names must be a plain `<name>.filamat`
    /// file name — no path separators, no traversal.
    case invalidFileName(String)
}

/// Thread-safe bounded `.filamat` disk cache (Android
/// `MobileMaterialCompiler` cache half, iOS terms).
final class FilamatCacheStore: @unchecked Sendable {
    /// Android `CACHE_DIR_NAME`.
    static let directoryName = "filamat_cache"
    /// Android `DEFAULT_MAX_CACHE_BYTES` / DeviceTier
    /// `DEFAULT_FILAMAT_CACHE_MAX_BYTES`.
    static let defaultMaxBytes: Int64 = 16 * 1024 * 1024
    /// Android DeviceTier
    /// `CONSTRAINED_FILAMAT_CACHE_MAX_BYTES`.
    static let constrainedMaxBytes: Int64 = 6 * 1024 * 1024
    /// Android ViewerHost contributor purge priority:
    /// reclaimed ahead of lookbook (3), bug reports (4)
    /// and chat logs (5).
    static let purgePriority = 2

    /// The app-wide cache. Creating it does not create
    /// the directory; that happens on first write.
    static let shared = FilamatCacheStore(
        directory: defaultDirectory()
    )

    /// Application Support / Linkpoint / filamat_cache —
    /// the iOS analogue of Android's no-backup files dir:
    /// app-private, not user-visible, and excluded from
    /// the managed CacheBucket directories.
    static func defaultDirectory(
        fileManager: FileManager = .default
    ) -> URL {
        let base = fileManager.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? fileManager.temporaryDirectory
        return base
            .appendingPathComponent("Linkpoint", isDirectory: true)
            .appendingPathComponent(directoryName, isDirectory: true)
    }

    /// Deterministic cache file name, Android
    /// `cacheFileName` shape:
    /// `<name>_<target>_v<version>_<hash>.filamat`, so
    /// binaries for different targets/versions/sources
    /// never collide or evict each other by name. The
    /// caller supplies the source hash (Android hashes
    /// version + target + `.mat` source); components are
    /// sanitised to `[A-Za-z0-9._-]` so a hostile material
    /// name cannot escape the cache directory.
    static func cacheFileName(
        name: String,
        targetTag: String,
        filamentVersion: String,
        sourceHash: String
    ) -> String {
        let safeName = sanitised(name, fallback: "material")
        let safeTarget = sanitised(
            targetTag.lowercased(),
            fallback: "metal"
        )
        let safeVersion = sanitised(filamentVersion, fallback: "0")
        let safeHash = sanitised(
            sourceHash.lowercased(),
            fallback: "0"
        )
        return "\(safeName)_\(safeTarget)_v\(safeVersion)"
            + "_\(safeHash).filamat"
    }

    private static func sanitised(
        _ value: String,
        fallback: String
    ) -> String {
        let allowed = CharacterSet.alphanumerics
            .union(CharacterSet(charactersIn: "-_."))
        let cleaned = value.unicodeScalars
            .map { allowed.contains($0) ? Character($0) : "_" }
        let result = String(cleaned)
            .trimmingCharacters(in: CharacterSet(charactersIn: "._"))
        return result.isEmpty ? fallback : result
    }

    let directory: URL
    private let fileManager: FileManager
    private let lock = NSRecursiveLock()
    private var effectiveMaxBytes: Int64

    init(
        directory: URL,
        maxBytes: Int64 = FilamatCacheStore.defaultMaxBytes,
        fileManager: FileManager = .default
    ) {
        self.directory = directory
        self.effectiveMaxBytes = max(0, maxBytes)
        self.fileManager = fileManager
    }

    /// The effective byte cap (Android `maxCacheBytes`).
    var maxCacheBytes: Int64 {
        lock.withLock { effectiveMaxBytes }
    }

    /// Update the tier-scaled cap in place and enforce it
    /// immediately. Negative values clamp to zero, which
    /// disables enforcement (see header).
    func updateMaxCacheBytes(_ newMaxBytes: Int64) {
        lock.withLock {
            effectiveMaxBytes = max(0, newMaxBytes)
            _ = enforceBudgetLocked(protectedFileName: nil)
        }
    }

    /// Bytes used by every regular file in the cache
    /// directory (Android `cacheSizeBytes`); zero when
    /// the directory does not exist yet.
    func totalBytes() -> Int64 {
        lock.withLock {
            entriesLocked().reduce(0) { $0 + $1.size }
        }
    }

    /// Write one compiled material into the cache:
    /// unique `.tmp` sibling, rename into place, then
    /// enforce the budget with the new file protected
    /// (Android `writeCacheAtomically` +
    /// `enforceCacheBudget(protectedFile:)`).
    @discardableResult
    func store(_ data: Data, fileName: String) throws -> URL {
        guard Self.isValidCacheFileName(fileName) else {
            throw FilamatCacheStoreError.invalidFileName(fileName)
        }
        return try lock.withLock {
            try fileManager.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
            let destination = directory
                .appendingPathComponent(fileName)
            let temporary = directory.appendingPathComponent(
                "\(fileName).\(UUID().uuidString).tmp"
            )
            do {
                try data.write(to: temporary, options: [.atomic])
                if fileManager.fileExists(atPath: destination.path) {
                    _ = try fileManager.replaceItemAt(
                        destination,
                        withItemAt: temporary
                    )
                } else {
                    try fileManager.moveItem(
                        at: temporary,
                        to: destination
                    )
                }
            } catch {
                try? fileManager.removeItem(at: temporary)
                throw error
            }
            _ = enforceBudgetLocked(protectedFileName: fileName)
            return destination
        }
    }

    /// Read a cached material, touching its modification
    /// time so budget eviction stays least-recently-used.
    /// Nil when absent or the name is not a cache name.
    func data(fileName: String) -> Data? {
        guard Self.isValidCacheFileName(fileName) else {
            return nil
        }
        return lock.withLock {
            let url = directory.appendingPathComponent(fileName)
            guard let data = try? Data(contentsOf: url) else {
                return nil
            }
            try? fileManager.setAttributes(
                [.modificationDate: Date()],
                ofItemAtPath: url.path
            )
            return data
        }
    }

    /// Delete every file in the cache directory (Android
    /// `clearCache`). Returns the number deleted.
    @discardableResult
    func clearCache() -> Int {
        lock.withLock {
            var deleted = 0
            for entry in entriesLocked() {
                if (try? fileManager.removeItem(at: entry.url)) != nil {
                    deleted += 1
                }
            }
            return deleted
        }
    }

    /// Prune `.tmp` leftovers and `.filamat` files that do
    /// not carry the active `_<target>_v<version>_` marker,
    /// then enforce the budget (Android `pruneStaleCache`).
    /// Returns the number deleted.
    @discardableResult
    func pruneStale(
        activeTargetTag: String,
        filamentVersion: String
    ) -> Int {
        let marker = "_\(activeTargetTag.lowercased())"
            + "_v\(filamentVersion)_"
        return lock.withLock {
            var deleted = 0
            for entry in entriesLocked() {
                let isStale = entry.name.hasSuffix(".tmp")
                    || (entry.name.hasSuffix(".filamat")
                        && !entry.name.contains(marker))
                if isStale,
                   (try? fileManager.removeItem(at: entry.url)) != nil {
                    deleted += 1
                }
            }
            deleted += enforceBudgetLocked(protectedFileName: nil)
            return deleted
        }
    }

    /// Enforce the byte cap now, evicting oldest
    /// `.filamat` files first. Returns the number deleted.
    @discardableResult
    func enforceBudget() -> Int {
        lock.withLock {
            enforceBudgetLocked(protectedFileName: nil)
        }
    }

    /// Reclaim up to `bytesToFree` for a low-disk sweep:
    /// `.tmp` leftovers first, then oldest `.filamat`
    /// binaries (Android `reclaimCacheBytes`).
    func reclaimBytes(_ bytesToFree: Int64) -> PurgeResult {
        guard bytesToFree > 0 else { return PurgeResult() }
        return lock.withLock {
            let entries = entriesLocked()
            let ordered = entries.filter {
                $0.name.hasSuffix(".tmp")
            } + entries.filter {
                $0.name.hasSuffix(".filamat")
            }
            var filesRemoved = 0
            var bytesFreed: Int64 = 0
            for entry in ordered {
                if bytesFreed >= bytesToFree { break }
                if (try? fileManager.removeItem(at: entry.url)) != nil {
                    filesRemoved += 1
                    bytesFreed += entry.size
                }
            }
            return PurgeResult(
                filesRemoved: filesRemoved,
                bytesFreed: bytesFreed
            )
        }
    }

    /// The priority-2 external contributor for
    /// `AssetCacheManager` (Android ViewerHost list,
    /// s1495 registration). Providers run off the
    /// manager's locks; the store's own lock makes them
    /// safe from any queue.
    func externalStorageContributor() -> ExternalStorageContributor {
        ExternalStorageContributor(
            id: AssetCacheManager.contributorFilamatCache,
            purgePriority: Self.purgePriority,
            bytesUsedProvider: { [self] in totalBytes() },
            reclaimer: { [self] bytesToFree in
                reclaimBytes(bytesToFree)
            }
        )
    }

    static func isValidCacheFileName(_ fileName: String) -> Bool {
        fileName.hasSuffix(".filamat")
            && !fileName.contains("/")
            && !fileName.contains("\\")
            && fileName != ".filamat"
            && !fileName.hasPrefix(".")
    }

    // MARK: - Internals (call with `lock` held)

    private struct Entry {
        let url: URL
        let name: String
        let size: Int64
        let modified: Date
    }

    /// Regular files in the directory, oldest first
    /// (modification time, then name — Android's
    /// comparator). Empty when the directory is absent.
    private func entriesLocked() -> [Entry] {
        let keys: [URLResourceKey] = [
            .isRegularFileKey,
            .fileSizeKey,
            .contentModificationDateKey,
        ]
        guard let urls = try? fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: keys
        ) else {
            return []
        }
        var entries: [Entry] = []
        for url in urls {
            guard let values = try? url.resourceValues(
                forKeys: Set(keys)
            ), values.isRegularFile == true else {
                continue
            }
            entries.append(
                Entry(
                    url: url,
                    name: url.lastPathComponent,
                    size: Int64(max(0, values.fileSize ?? 0)),
                    modified: values.contentModificationDate
                        ?? .distantPast
                )
            )
        }
        return entries.sorted {
            if $0.modified != $1.modified {
                return $0.modified < $1.modified
            }
            return $0.name < $1.name
        }
    }

    private func enforceBudgetLocked(
        protectedFileName: String?
    ) -> Int {
        let cap = effectiveMaxBytes
        guard cap > 0 else { return 0 }
        let filamat = entriesLocked().filter {
            $0.name.hasSuffix(".filamat")
        }
        var total = filamat.reduce(0) { $0 + $1.size }
        guard total > cap else { return 0 }
        var deleted = 0
        for entry in filamat where entry.name != protectedFileName {
            if total <= cap { break }
            if (try? fileManager.removeItem(at: entry.url)) != nil {
                total = max(0, total - entry.size)
                deleted += 1
            }
        }
        return deleted
    }
}
