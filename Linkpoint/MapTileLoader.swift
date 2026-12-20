// MapTileLoader.swift — Async grid-aware map tile loader + LRU cache.
//
// Uses `MapSearchTeleportPolicy.tileURL` (sanitized via
// `MapSearchTeleportPolicy.sanitizeMapServerBase`) so tiles load ONLY
// from a valid grid-supplied `map-server-url` and NEVER fall back to
// Second Life tile hosts on OpenSim or local grids.
//
// Background fetches are forbidden: callers call `cancelAll()` on view
// disappear or when the app leaves `.active`.

import Foundation
import Observation
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
#if canImport(ImageIO) && (canImport(UIKit) || canImport(AppKit))
    import CoreGraphics
    import ImageIO
#endif
#if canImport(UIKit)
    import UIKit
#elseif canImport(AppKit)
    import AppKit
#endif

#if canImport(ImageIO) && (canImport(UIKit) || canImport(AppKit))
    /// Shared nonisolated `ImageIO` decoder for map tiles. Decompresses encoded
    /// bytes eagerly into a `Sendable` `CGImage` off `@MainActor` so SwiftUI
    /// render passes never stall on synchronous `PlatformImage(data:)` decoding.
    enum MapTileImageDecoder {
        /// Decodes encoded image bytes into an eagerly decompressed `CGImage`
        /// via `ImageIO` (`kCGImageSourceShouldCacheImmediately: true`).
        nonisolated static func decodeCGImage(
            from data: Data,
            onDecode: (@Sendable (Bool) -> Void)? = nil
        ) -> CGImage? {
            onDecode?(Thread.isMainThread)
            guard !data.isEmpty,
                  let source = CGImageSourceCreateWithData(data as CFData, nil) else {
                return nil
            }
            let options: [CFString: Any] = [
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceShouldCache: true,
            ]
            guard let cgImage = CGImageSourceCreateImageAtIndex(source, 0, options as CFDictionary),
                  cgImage.width > 0,
                  cgImage.height > 0 else {
                return nil
            }
            return cgImage
        }

        /// Decodes encoded image bytes on a background task off `@MainActor`,
        /// propagating cooperative task cancellation immediately.
        nonisolated static func decodeCGImageOffMain(
            from data: Data,
            onDecode: (@Sendable (Bool) -> Void)? = nil
        ) async -> CGImage? {
            guard !Task.isCancelled, !data.isEmpty else { return nil }
            let decodeTask = Task.detached(priority: .userInitiated) { () -> CGImage? in
                guard !Task.isCancelled else { return nil }
                return decodeCGImage(from: data, onDecode: onDecode)
            }
            return await withTaskCancellationHandler {
                await decodeTask.value
            } onCancel: {
                decodeTask.cancel()
            }
        }

        /// Converts a pre-decoded `CGImage` into `PlatformImage` on `@MainActor`.
        @MainActor
        static func makePlatformImage(from cgImage: CGImage) -> PlatformImage {
            #if canImport(UIKit)
                return UIImage(cgImage: cgImage)
            #else
                return NSImage(
                    cgImage: cgImage,
                    size: NSSize(width: cgImage.width, height: cgImage.height)
                )
            #endif
        }
    }
#endif

/// Result of a tile fetch attempt.
enum MapTileEntry: Equatable {
    #if canImport(ImageIO) && (canImport(UIKit) || canImport(AppKit))
        case loaded(Data, PlatformImage?)
    #else
        case loaded(Data)
    #endif
    case failed
}

/// Async grid-aware map tile loader backed by `MapTileLRUCache` with bounded
/// concurrency, center-first prioritization, viewport-scoped cancellation,
/// off-main `ImageIO` decoding, frame-coalesced `revision` updates, and
/// a separate bounded negative cache for failed tiles.
@MainActor
@Observable
final class MapTileLoader {
    typealias TileFetcher = BoundedImageFetchCore.DataFetcher

    private struct CachedSanitizedBase {
        let rawURL: String
        let policy: EndpointSecurityPolicy
        let sanitized: String?
    }

    static let defaultMaxEntries = 256
    static let defaultMaxFailedEntries = 512
    static let defaultMaxConcurrentFetches = 6
    static let defaultRevisionCoalesceNanoseconds: UInt64 = 16_000_000

    /// Incremented when tiles finish loading (coalesced per 16 ms frame window
    /// during bursts, immediate on single-tile completion or clear) so SwiftUI
    /// views re-render newly arrived tiles without redundant redraws on cancel.
    private(set) var revision: Int = 0

    let maxConcurrentFetches: Int

    @ObservationIgnored private let core: BoundedImageFetchCore
    @ObservationIgnored private var cachedSanitizedBase: CachedSanitizedBase?
    @ObservationIgnored private var hasPendingRevision: Bool = false
    @ObservationIgnored private var revisionCoalesceTask: Task<Void, Never>?
    @ObservationIgnored var revisionCoalesceNanoseconds: UInt64 = MapTileLoader.defaultRevisionCoalesceNanoseconds

    /// Optional test hook forwarding off-main decode thread observations from `core`.
    var onImageDecode: (@Sendable (Bool) -> Void)? {
        get { core.onImageDecode }
        set { core.onImageDecode = newValue }
    }

    var isPaused: Bool { core.isPaused }

    var endpointSecurityPolicy: EndpointSecurityPolicy {
        core.endpointSecurityPolicy
    }

    /// Exposes the active ephemeral `URLSessionConfiguration` for unit tests.
    var sessionConfiguration: URLSessionConfiguration {
        core.sessionConfiguration
    }

    /// Exposes the active `URLSessionDelegate` for unit tests.
    var sessionDelegate: URLSessionDelegate? {
        core.sessionDelegate
    }

    init(
        maxEntries: Int = MapTileLoader.defaultMaxEntries,
        maxFailedEntries: Int = MapTileLoader.defaultMaxFailedEntries,
        maxConcurrentFetches: Int = MapTileLoader.defaultMaxConcurrentFetches,
        endpointSecurityPolicy: EndpointSecurityPolicy = .publicOnly,
        fetcher: TileFetcher? = nil
    ) {
        let clampedConcurrency = max(1, maxConcurrentFetches)
        self.maxConcurrentFetches = clampedConcurrency
        self.core = BoundedImageFetchCore(
            maxEntries: maxEntries,
            maxFailedEntries: maxFailedEntries,
            maxConcurrentFetches: clampedConcurrency,
            endpointSecurityPolicy: endpointSecurityPolicy,
            decodeImagesOffMain: true,
            fetcher: fetcher
        )
        self.core.onRevisionChange = { [weak self] in
            self?.handleCoreRevisionChange()
        }
        self.core.onIdle = { [weak self] in
            self?.flushPendingRevisionIfNeeded()
        }
    }

    /// Updates the active grid's `EndpointSecurityPolicy`, cancelling in-flight
    /// requests, clearing cached tiles, and invalidating the previous `URLSession`.
    func updateEndpointSecurityPolicy(_ policy: EndpointSecurityPolicy) {
        cachedSanitizedBase = nil
        cancelRevisionCoalesce()
        core.updateEndpointSecurityPolicy(policy)
    }

    static func makeDefaultFetcher(sessionHolder: EndpointPolicySessionHolder) -> TileFetcher {
        BoundedImageFetchCore.makeDefaultFetcher(sessionHolder: sessionHolder)
    }

    /// Cache key incorporating sanitized host, zoom, and grid coords.
    static func cacheKey(
        x: Int,
        y: Int,
        mapServerURL: String?,
        zoomLevel: Int = 1,
        policy: EndpointSecurityPolicy = .publicOnly
    ) -> String? {
        MapSearchTeleportPolicy.tileURL(
            x: x,
            y: y,
            mapServerURL: mapServerURL,
            zoomLevel: zoomLevel,
            policy: policy
        )
    }

    /// Synchronous read of cached tile image bytes, or nil if not yet loaded / failed / invalid URL.
    func cachedData(x: Int, y: Int, mapServerURL: String?, zoomLevel: Int = 1) -> Data? {
        guard let key = resolvedCacheKey(x: x, y: y, mapServerURL: mapServerURL, zoomLevel: zoomLevel) else {
            return nil
        }
        return core.cachedData(forKey: key)
    }

    #if canImport(UIKit) || canImport(AppKit)
        /// Synchronous O(1) read of a pre-decoded `PlatformImage` for SwiftUI rendering.
        /// Performs zero main-thread image decoding and returns `nil` when bytes are
        /// not yet loaded, failed, or not decodable.
        func cachedImage(x: Int, y: Int, mapServerURL: String?, zoomLevel: Int = 1) -> PlatformImage? {
            guard let key = resolvedCacheKey(x: x, y: y, mapServerURL: mapServerURL, zoomLevel: zoomLevel) else {
                return nil
            }
            #if canImport(ImageIO)
                return core.cachedImage(forKey: key)
            #else
                return nil
            #endif
        }
    #endif

    /// Number of loaded tile entries currently stored in the bounded LRU cache.
    var cachedCount: Int { core.cachedCount }

    /// Number of failed tile keys currently stored in the bounded negative cache.
    var failedCachedCount: Int { core.failedCachedCount }

    /// Number of active in-flight network tasks.
    var inFlightCount: Int { core.inFlightCount }

    /// Number of queued tile requests waiting for an available concurrency slot.
    var pendingCount: Int { core.pendingCount }

    /// Request a single tile asynchronously if not already cached, negative-cached,
    /// in flight, or queued. Respects `maxConcurrentFetches` by enqueuing overflow
    /// work into the pending queue.
    @discardableResult
    func requestTile(x: Int, y: Int, mapServerURL: String?, zoomLevel: Int = 1) -> Task<Void, Never>? {
        guard !isPaused else { return nil }
        let policy = endpointSecurityPolicy
        guard let urlString = resolvedCacheKey(
                  x: x,
                  y: y,
                  mapServerURL: mapServerURL,
                  zoomLevel: zoomLevel
              ),
              let url = try? policy.validateUrl(urlString) else {
            return nil
        }
        return core.enqueue(key: urlString, url: url)
    }

    /// Reconcile active and queued tile fetches against the currently visible
    /// viewport coordinates. Cancels off-screen active tasks, drops off-screen
    /// queued entries, preserves in-flight fetches for tiles that remain visible,
    /// and prioritizes pending tiles by squared grid distance from `center`.
    func syncVisibleTiles(
        coordinates: [(x: Int, y: Int)],
        center: (x: Float, y: Float)? = nil,
        mapServerURL: String?,
        zoomLevel: Int = 1
    ) {
        guard !isPaused else { return }

        let policy = endpointSecurityPolicy
        guard let sanitizedBase = sanitizedBaseURL(for: mapServerURL, policy: policy) else {
            core.syncRequests([], sortByPriority: center != nil)
            return
        }

        let clampedZoom = min(8, max(1, zoomLevel))
        let step = 1 << (clampedZoom - 1)

        var requests: [BoundedImageFetchCore.PrioritizedRequest] = []
        requests.reserveCapacity(coordinates.count)

        for coord in coordinates {
            guard coord.x >= 0, coord.y >= 0 else { continue }
            let alignedX = (coord.x / step) * step
            let alignedY = (coord.y / step) * step
            let key = "\(sanitizedBase)/map-\(clampedZoom)-\(alignedX)-\(alignedY)-objects.jpg"
            guard let url = try? policy.validateUrl(key) else {
                continue
            }
            let priority = center.map {
                Self.squaredDistance(tileX: coord.x, tileY: coord.y, center: $0)
            } ?? 0
            requests.append(BoundedImageFetchCore.PrioritizedRequest(
                key: key,
                url: url,
                priority: priority
            ))
        }

        core.syncRequests(requests, sortByPriority: center != nil)
    }

    /// Pause tile fetching and cancel all in-flight and queued requests (e.g. on
    /// view disappear or app backgrounding).
    func pauseAndCancelInFlight() {
        cancelRevisionCoalesce()
        core.pauseAndCancelInFlight()
    }

    /// Resume tile fetching when a map/radar view becomes visible in the foreground.
    func resume() {
        core.resume()
    }

    /// Cancel all in-flight and queued fetches without clearing cached tiles.
    func cancelAllInFlight() {
        cancelRevisionCoalesce()
        core.cancelAllInFlight()
    }

    /// Clear cached tiles, negative cache, and all in-flight/queued requests
    /// (e.g. on logout or grid switch), invalidating the active `URLSession`
    /// so stale policies never persist.
    func clear() {
        cachedSanitizedBase = nil
        cancelRevisionCoalesce()
        core.clear()
    }

    private func sanitizedBaseURL(for mapServerURL: String?, policy: EndpointSecurityPolicy) -> String? {
        guard let raw = mapServerURL else { return nil }
        if let cached = cachedSanitizedBase, cached.rawURL == raw, cached.policy == policy {
            return cached.sanitized
        }
        let sanitized = MapSearchTeleportPolicy.sanitizeMapServerBase(raw, policy: policy)
        cachedSanitizedBase = CachedSanitizedBase(rawURL: raw, policy: policy, sanitized: sanitized)
        return sanitized
    }

    private func resolvedCacheKey(x: Int, y: Int, mapServerURL: String?, zoomLevel: Int) -> String? {
        guard x >= 0, y >= 0,
              let base = sanitizedBaseURL(for: mapServerURL, policy: endpointSecurityPolicy) else {
            return nil
        }
        let clampedZoom = min(8, max(1, zoomLevel))
        let step = 1 << (clampedZoom - 1)
        let alignedX = (x / step) * step
        let alignedY = (y / step) * step
        return "\(base)/map-\(clampedZoom)-\(alignedX)-\(alignedY)-objects.jpg"
    }

    private func handleCoreRevisionChange() {
        if core.inFlightCount == 0, core.pendingCount == 0 {
            flushRevisionImmediately()
            return
        }
        hasPendingRevision = true
        guard revisionCoalesceTask == nil else { return }
        let delay = revisionCoalesceNanoseconds
        revisionCoalesceTask = Task { @MainActor [weak self] in
            if delay > 0 {
                try? await Task.sleep(for: .nanoseconds(delay))
            }
            guard !Task.isCancelled, let self else { return }
            self.revisionCoalesceTask = nil
            if self.hasPendingRevision {
                self.hasPendingRevision = false
                self.revision &+= 1
            }
        }
    }

    private func flushPendingRevisionIfNeeded() {
        guard hasPendingRevision else { return }
        flushRevisionImmediately()
    }

    private func flushRevisionImmediately() {
        revisionCoalesceTask?.cancel()
        revisionCoalesceTask = nil
        hasPendingRevision = false
        revision &+= 1
    }

    private func cancelRevisionCoalesce() {
        revisionCoalesceTask?.cancel()
        revisionCoalesceTask = nil
        hasPendingRevision = false
    }

    private static func squaredDistance(tileX: Int, tileY: Int, center: (x: Float, y: Float)) -> Float {
        let dx = Float(tileX) + 0.5 - center.x
        let dy = Float(tileY) + 0.5 - center.y
        return dx * dx + dy * dy
    }
}
