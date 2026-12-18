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
#if canImport(UIKit)
    import UIKit
#elseif canImport(AppKit)
    import AppKit
#endif

/// Result of a tile fetch attempt.
enum MapTileEntry: Equatable {
    case loaded(Data)
    case failed
}

/// Async grid-aware map tile loader backed by `MapTileLRUCache` with bounded
/// concurrency, center-first prioritization, viewport-scoped cancellation, and
/// a separate bounded negative cache for failed tiles.
@MainActor
@Observable
final class MapTileLoader {
    typealias TileFetcher = BoundedImageFetchCore.DataFetcher

    static let defaultMaxEntries = 256
    static let defaultMaxFailedEntries = 512
    static let defaultMaxConcurrentFetches = 6

    /// Incremented whenever a tile finishes loading (or on clear) so SwiftUI
    /// views re-render newly arrived tiles without redundant redraws on cancel.
    private(set) var revision: Int = 0

    let maxConcurrentFetches: Int

    @ObservationIgnored private let core: BoundedImageFetchCore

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
            fetcher: fetcher
        )
        self.core.onRevisionChange = { [weak self] in
            self?.revision &+= 1
        }
    }

    /// Updates the active grid's `EndpointSecurityPolicy`, cancelling in-flight
    /// requests, clearing cached tiles, and invalidating the previous `URLSession`.
    func updateEndpointSecurityPolicy(_ policy: EndpointSecurityPolicy) {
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
        guard let key = Self.cacheKey(
            x: x,
            y: y,
            mapServerURL: mapServerURL,
            zoomLevel: zoomLevel,
            policy: endpointSecurityPolicy
        ) else {
            return nil
        }
        return core.cachedData(forKey: key)
    }

    #if canImport(UIKit) || canImport(AppKit)
        /// Synchronous read of a cached tile decoded as `PlatformImage` for SwiftUI rendering.
        func cachedImage(x: Int, y: Int, mapServerURL: String?, zoomLevel: Int = 1) -> PlatformImage? {
            guard let data = cachedData(x: x, y: y, mapServerURL: mapServerURL, zoomLevel: zoomLevel) else {
                return nil
            }
            return PlatformImage(data: data)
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
        guard let urlString = MapSearchTeleportPolicy.tileURL(
                  x: x,
                  y: y,
                  mapServerURL: mapServerURL,
                  zoomLevel: zoomLevel,
                  policy: policy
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

        var requests: [BoundedImageFetchCore.PrioritizedRequest] = []
        requests.reserveCapacity(coordinates.count)

        let policy = endpointSecurityPolicy
        for coord in coordinates {
            guard let key = MapSearchTeleportPolicy.tileURL(
                      x: coord.x,
                      y: coord.y,
                      mapServerURL: mapServerURL,
                      zoomLevel: zoomLevel,
                      policy: policy
                  ),
                  let url = try? policy.validateUrl(key) else {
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
        core.pauseAndCancelInFlight()
    }

    /// Resume tile fetching when a map/radar view becomes visible in the foreground.
    func resume() {
        core.resume()
    }

    /// Cancel all in-flight and queued fetches without clearing cached tiles.
    func cancelAllInFlight() {
        core.cancelAllInFlight()
    }

    /// Clear cached tiles, negative cache, and all in-flight/queued requests
    /// (e.g. on logout or grid switch), invalidating the active `URLSession`
    /// so stale policies never persist.
    func clear() {
        core.clear()
    }

    private static func squaredDistance(tileX: Int, tileY: Int, center: (x: Float, y: Float)) -> Float {
        let dx = Float(tileX) + 0.5 - center.x
        let dy = Float(tileY) + 0.5 - center.y
        return dx * dx + dy * dy
    }
}
