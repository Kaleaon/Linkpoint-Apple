// Linkpoint for iOS — streaming cache controller (mirror cycle 75).
//
// Swift translation of the trunk's `StreamingCacheController`
// (Linkpoint-Android remote main 5de41303,
// app/.../data/StreamingCacheController.kt, blob
// 7460de598d56fa43e34bc6c4b06826334ee32483). It owns the
// Android-native persistent caches for streaming media and
// additional downloads; this file is the iOS translation of
// that ownership shape.
//
// iOS PARAMETERS (translation, never a copy of Android, never
// macOS code):
// - No Media3 SimpleCache / OkHttp Cache / Coil DiskCache on
//   iOS. All three stores are DiskByteCache instances under
//   the per-account cache root (D75.1):
//     streaming      → <root>/streaming      (HLS segments,
//                      finite stream buffers; LRU, min 1 MiB)
//     downloads_http → <root>/downloads_http (playlists,
//                      downloads, map tiles; 1/3 of the
//                      downloads limit, min 1 MiB)
//     downloads_coil → <root>/downloads_coil (web images;
//                      1/3 of the downloads limit, min 1 MiB)
//   The split is the trunk's `rebuildDownloadClientsLocked`
//   rule, verbatim: httpBytes = downloads/3, coilBytes =
//   downloads/3, each built only at or above MIN 1 MiB.
// - No stream player exists in this shell yet, so there is no
//   AVPlayer / Media3 data-source factory to build: the
//   controller exposes the segment cache + the finite-stream
//   rule (`shouldCacheStreamResponse`) and the image cache,
//   and the player consumes them when it lands (the
//   AssetStreaming `.pendingBase` pattern). Nothing here fakes
//   a playing stream. D75.2.
// - Infinite SHOUTcast / Icecast streams bypass the segment
//   cache cleanly (trunk rule): only finite responses — a
//   known Content-Length, not chunked, not flagged infinite —
//   are ever written (D75.5). A stream that never ends would
//   otherwise grow the cache without bound.
// - Timeouts (trunk direct client: connect 12 s, read 20 s):
//   URLSession has no connect timeout, so the iOS mapping is
//   `timeoutIntervalForRequest` 20 s (the read timeout) and
//   `timeoutIntervalForResource` 120 s (the whole transfer);
//   the 12 s connect figure is recorded here as the trunk
//   value with no URLSession equivalent. D75.6.
// - Segment writes are chunked at 2 MiB (trunk
//   `CacheDataSink` fragment size) — the controller never
//   holds a whole unbounded stream in memory to write it.
//
// Test vectors: docs/STREAMING-CACHE-IOS.md §Test vectors —
// `vectors.py` (R1 downloads-split + finite-stream goldens).

import Foundation
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// Owns the iOS persistent caches for streaming media and
/// additional downloads (trunk `StreamingCacheController`).
/// The caches live under the per-account root the caller
/// passes in; `reconfigure` moves / resizes / enables them
/// the way the trunk's does. No player is attached — see the
/// file header (D75.2).
final class StreamingCacheController: @unchecked Sendable {
    static let streamingDir = "streaming"
    static let httpCacheDir = "downloads_http"
    static let imageCacheDir = "downloads_coil"

    /// The trunk's minimum SimpleCache size (1 MiB): a
    /// streaming limit below this disables the segment cache
    /// rather than building a useless one.
    static let minSimpleCacheBytes: Int64 = 1 * 1024 * 1024
    /// The trunk's minimum download-cache size (1 MiB per
    /// store): a downloads third below this builds no store.
    static let minDownloadCacheBytes: Int64 = 1 * 1024 * 1024
    /// The trunk's cache-write fragment size (2 MiB).
    static let fragmentSizeBytes: Int64 = 2 * 1024 * 1024
    /// The trunk direct client's connect timeout (12 s) — no
    /// URLSession equivalent; recorded, not applied (D75.6).
    static let connectTimeoutSeconds: TimeInterval = 12
    /// The trunk direct client's read timeout (20 s) — applied
    /// as `timeoutIntervalForRequest`.
    static let readTimeoutSeconds: TimeInterval = 20
    /// The whole-transfer timeout for a cacheable download
    /// (iOS mapping of the trunk's client shape, D75.6).
    static let resourceTimeoutSeconds: TimeInterval = 120

    private let stateLock = NSLock()
    private var rootDir: URL
    private var streamingLimitBytes: Int64
    private var downloadsLimitBytes: Int64
    private var streamingEnabled: Bool
    private var downloadsEnabled: Bool

    private var segmentCache: DiskByteCache?
    private var httpCache: DiskByteCache?
    private var imageCache: DiskByteCache?

    /// The streaming segment cache, or nil when streaming is
    /// disabled / the limit is below the 1 MiB minimum.
    var streamingCache: DiskByteCache? { stateLock.withLock { segmentCache } }
    /// The downloads HTTP response cache (nil when disabled or
    /// the downloads third is below 1 MiB).
    var downloadsHttpCache: DiskByteCache? { stateLock.withLock { httpCache } }
    /// The web-image cache (nil when disabled or the downloads
    /// third is below 1 MiB).
    var downloadsImageCache: DiskByteCache? { stateLock.withLock { imageCache } }

    init(
        rootDir: URL,
        streamingLimitBytes: Int64,
        downloadsLimitBytes: Int64,
        streamingEnabled: Bool = true,
        downloadsEnabled: Bool = true
    ) {
        self.rootDir = rootDir
        self.streamingLimitBytes = max(0, streamingLimitBytes)
        self.downloadsLimitBytes = max(0, downloadsLimitBytes)
        self.streamingEnabled = streamingEnabled
        self.downloadsEnabled = downloadsEnabled
        stateLock.withLock {
            rebuildSegmentCacheLocked()
            rebuildDownloadCachesLocked()
        }
    }

    /// Re-point / resize / enable the caches (trunk
    /// `reconfigure`). A root change drops the old caches
    /// without deleting the old directory (the trunk releases
    /// the SimpleCache with `deleteDir = false` on reconfigure;
    /// the bytes stay on disk under the old account root).
    /// When `rootDir` is unchanged and a store stays enabled at
    /// or above its 1 MiB minimum, `setMaxBytes` is called in
    /// place to avoid redundant directory rescans.
    func reconfigure(
        newRootDir: URL,
        newStreamingLimitBytes: Int64,
        newDownloadsLimitBytes: Int64,
        newStreamingEnabled: Bool,
        newDownloadsEnabled: Bool
    ) {
        stateLock.withLock {
            let clampedStreaming = max(0, newStreamingLimitBytes)
            let clampedDownloads = max(0, newDownloadsLimitBytes)
            let rootChanged = rootDir.path != newRootDir.path
            let streamingChanged = rootChanged
                || streamingLimitBytes != clampedStreaming
                || streamingEnabled != newStreamingEnabled
            let downloadsChanged = rootChanged
                || downloadsLimitBytes != clampedDownloads
                || downloadsEnabled != newDownloadsEnabled
            rootDir = newRootDir
            streamingLimitBytes = clampedStreaming
            downloadsLimitBytes = clampedDownloads
            streamingEnabled = newStreamingEnabled
            downloadsEnabled = newDownloadsEnabled
            if streamingChanged {
                updateSegmentCacheLocked(rootChanged: rootChanged)
            }
            if downloadsChanged {
                updateDownloadCachesLocked(rootChanged: rootChanged)
            }
        }
    }

    /// The cache key for a stream URL (the segment cache is a
    /// DiskByteCache, so the key is hashed to a SHA-256 file
    /// name on write — the URL never appears on disk).
    func segmentCacheKey(for url: URL) -> String {
        "stream_\(url.absoluteString)"
    }

    /// The finite-stream rule (trunk: infinite SHOUTcast /
    /// Icecast streams bypass unbounded writes cleanly): only
    /// a response with a known, positive Content-Length, not
    /// chunked, and not flagged infinite is ever written to
    /// the segment cache. D75.5.
    static func shouldCacheStreamResponse(
        contentLength: Int64?,
        transferEncodingChunked: Bool,
        isInfinite: Bool
    ) -> Bool {
        guard let length = contentLength, length > 0 else { return false }
        guard !transferEncodingChunked, !isInfinite else { return false }
        return true
    }

    /// A URLSession configured like the trunk's direct client
    /// (D75.6): ephemeral, 20 s request timeout, 120 s
    /// resource timeout. No double HTTP body caching on media
    /// chunks — the session itself caches nothing; the segment
    /// cache is the only store.
    func makeDirectSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = Self.readTimeoutSeconds
        config.timeoutIntervalForResource = Self.resourceTimeoutSeconds
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: config)
    }

    /// Streaming bytes used: the live segment cache's usage,
    /// else the streaming directory's size on disk (trunk
    /// `streamingBytesUsed`).
    func streamingBytesUsed() -> Int64 {
        let (cache, dir) = stateLock.withLock {
            (segmentCache, rootDir.appendingPathComponent(Self.streamingDir))
        }
        if let cache { return cache.bytesUsed() }
        return StreamingCacheController.directorySizeBytes(dir)
    }

    /// Downloads bytes used: the HTTP + image caches' usage
    /// (trunk `downloadsExtraBytesUsed`).
    func downloadsExtraBytesUsed() -> Int64 {
        let (http, image, httpDir, imageDir) = stateLock.withLock {
            (
                httpCache,
                imageCache,
                rootDir.appendingPathComponent(Self.httpCacheDir),
                rootDir.appendingPathComponent(Self.imageCacheDir)
            )
        }
        let httpBytes = http?.bytesUsed()
            ?? StreamingCacheController.directorySizeBytes(httpDir)
        let imageBytes = image?.bytesUsed()
            ?? StreamingCacheController.directorySizeBytes(imageDir)
        return httpBytes + imageBytes
    }

    /// Clear the streaming segment cache (trunk
    /// `clearStreamingCache`): drop the cache and delete the
    /// directory contents.
    func clearStreamingCache() {
        stateLock.withLock {
            segmentCache = nil
            DiskByteCache.deleteDirectoryContents(
                rootDir.appendingPathComponent(Self.streamingDir)
            )
            rebuildSegmentCacheLocked()
        }
    }

    /// Clear the downloads caches (trunk
    /// `clearDownloadsExtraCache`): drop both stores, delete
    /// both directories' contents, rebuild.
    func clearDownloadsExtraCache() {
        stateLock.withLock {
            httpCache = nil
            imageCache = nil
            DiskByteCache.deleteDirectoryContents(
                rootDir.appendingPathComponent(Self.httpCacheDir)
            )
            DiskByteCache.deleteDirectoryContents(
                rootDir.appendingPathComponent(Self.imageCacheDir)
            )
            rebuildDownloadCachesLocked()
        }
    }

    /// Release the caches (trunk `release`): drop the
    /// references without deleting any directory. DiskByteCache
    /// has no close — dropping the reference is the whole
    /// release on iOS.
    func release() {
        stateLock.withLock {
            segmentCache = nil
            httpCache = nil
            imageCache = nil
        }
    }

    // MARK: - Private

    private func rebuildSegmentCacheLocked() {
        segmentCache = nil
        updateSegmentCacheLocked(rootChanged: true)
    }

    private func updateSegmentCacheLocked(rootChanged: Bool) {
        guard streamingEnabled, streamingLimitBytes >= Self.minSimpleCacheBytes else {
            segmentCache = nil
            return
        }
        if !rootChanged, let existing = segmentCache {
            existing.setMaxBytes(streamingLimitBytes)
            return
        }
        segmentCache = DiskByteCache(
            directory: rootDir.appendingPathComponent(Self.streamingDir),
            maxBytes: streamingLimitBytes
        )
    }

    /// The trunk's `rebuildDownloadClientsLocked` split:
    /// httpBytes = downloads/3, coilBytes = downloads/3, each
    /// built only at or above the 1 MiB minimum. The remaining
    /// third is unallocated headroom (the trunk builds the same
    /// two thirds and leaves the rest).
    private func rebuildDownloadCachesLocked() {
        httpCache = nil
        imageCache = nil
        updateDownloadCachesLocked(rootChanged: true)
    }

    private func updateDownloadCachesLocked(rootChanged: Bool) {
        let httpBytes = downloadsEnabled ? downloadsLimitBytes / 3 : 0
        let imageBytes = downloadsEnabled ? downloadsLimitBytes / 3 : 0

        if httpBytes >= Self.minDownloadCacheBytes {
            if !rootChanged, let existing = httpCache {
                existing.setMaxBytes(httpBytes)
            } else {
                httpCache = DiskByteCache(
                    directory: rootDir.appendingPathComponent(Self.httpCacheDir),
                    maxBytes: httpBytes
                )
            }
        } else {
            httpCache = nil
        }

        if imageBytes >= Self.minDownloadCacheBytes {
            if !rootChanged, let existing = imageCache {
                existing.setMaxBytes(imageBytes)
            } else {
                imageCache = DiskByteCache(
                    directory: rootDir.appendingPathComponent(Self.imageCacheDir),
                    maxBytes: imageBytes
                )
            }
        } else {
            imageCache = nil
        }
    }

    static func directorySizeBytes(_ dir: URL) -> Int64 {
        guard FileManager.default.fileExists(atPath: dir.path) else { return 0 }
        var total: Int64 = 0
        guard let enumerator = FileManager.default.enumerator(
            at: dir, includingPropertiesForKeys: [.fileSizeKey]
        )
        else { return 0 }
        for case let file as URL in enumerator {
            let size = (try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
            total += Int64(max(0, size))
        }
        return total
    }
}
