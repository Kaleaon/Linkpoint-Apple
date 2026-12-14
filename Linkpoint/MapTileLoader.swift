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
import SwiftUI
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

/// Async grid-aware map tile loader backed by `MapTileLRUCache`.
@MainActor
final class MapTileLoader: ObservableObject {
    typealias TileFetcher = @Sendable (URL) async throws -> Data

    /// Incremented whenever a tile finishes loading so SwiftUI views
    /// re-render newly arrived tiles without exposing raw cache internals.
    @Published private(set) var revision: Int = 0

    private let cache: MapTileLRUCache<MapTileEntry>
    private let sessionHolder: EndpointPolicySessionHolder
    private let customFetcher: TileFetcher?
    private var inFlight: [String: Task<Void, Never>] = [:]
    private(set) var isPaused: Bool = false

    var endpointSecurityPolicy: EndpointSecurityPolicy {
        sessionHolder.currentPolicy
    }

    /// Exposes the active ephemeral `URLSessionConfiguration` for unit tests.
    var sessionConfiguration: URLSessionConfiguration {
        sessionHolder.currentConfiguration
    }

    /// Exposes the active `URLSessionDelegate` for unit tests.
    var sessionDelegate: URLSessionDelegate? {
        sessionHolder.currentSession.delegate
    }

    init(
        maxEntries: Int = 64,
        endpointSecurityPolicy: EndpointSecurityPolicy = .publicOnly,
        fetcher: TileFetcher? = nil
    ) {
        self.cache = MapTileLRUCache<MapTileEntry>(maxEntries: maxEntries)
        self.sessionHolder = EndpointPolicySessionHolder(policy: endpointSecurityPolicy)
        self.customFetcher = fetcher
    }

    /// Updates the active grid's `EndpointSecurityPolicy`, cancelling in-flight
    /// requests, clearing cached tiles, and invalidating the previous `URLSession`.
    func updateEndpointSecurityPolicy(_ policy: EndpointSecurityPolicy) {
        guard policy != sessionHolder.currentPolicy else { return }
        cancelAllInFlight()
        cache.clear()
        sessionHolder.updatePolicy(policy)
        revision &+= 1
    }

    static func makeDefaultFetcher(sessionHolder: EndpointPolicySessionHolder) -> TileFetcher {
        { url in
            let (data, response) = try await sessionHolder.data(from: url)
            if let http = response as? HTTPURLResponse, !(200 ... 299).contains(http.statusCode) {
                throw URLError(.badServerResponse)
            }
            guard !data.isEmpty else { throw URLError(.zeroByteResource) }
            return data
        }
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
              ),
              case .loaded(let data) = cache.get(key) else {
            return nil
        }
        return data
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

    /// Number of entries currently stored in the bounded LRU cache.
    var cachedCount: Int { cache.size() }

    /// Number of active in-flight network tasks.
    var inFlightCount: Int { inFlight.count }

    /// Request a tile asynchronously if not already cached or in flight.
    /// Returns immediately without starting network work when paused,
    /// when `mapServerURL` is missing/invalid, or when coordinates are negative.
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
        if cache.get(urlString) != nil {
            return nil
        }
        if let existing = inFlight[urlString] {
            return existing
        }
        let fetcher = customFetcher ?? Self.makeDefaultFetcher(sessionHolder: sessionHolder)
        let task = Task { @MainActor [weak self] in
            defer { self?.inFlight.removeValue(forKey: urlString) }
            do {
                let data = try await fetcher(url)
                guard !Task.isCancelled, let self else { return }
                self.cache.put(urlString, .loaded(data))
                self.revision &+= 1
            } catch {
                guard !Task.isCancelled, let self else { return }
                self.cache.put(urlString, .failed)
                self.revision &+= 1
            }
        }
        inFlight[urlString] = task
        return task
    }

    /// Pause tile fetching and cancel all in-flight requests (e.g. on
    /// view disappear or app backgrounding).
    func pauseAndCancelInFlight() {
        isPaused = true
        cancelAllInFlight()
    }

    /// Resume tile fetching when a map/radar view becomes visible in the foreground.
    func resume() {
        isPaused = false
    }

    /// Cancel all in-flight fetches without clearing the cached tiles.
    func cancelAllInFlight() {
        for task in inFlight.values {
            task.cancel()
        }
        inFlight.removeAll()
    }

    /// Clear both cached tiles and in-flight requests (e.g. on logout or grid switch),
    /// invalidating the active `URLSession` so stale policies never persist.
    func clear() {
        cancelAllInFlight()
        cache.clear()
        sessionHolder.resetAndInvalidate(policy: endpointSecurityPolicy)
        revision &+= 1
    }
}
