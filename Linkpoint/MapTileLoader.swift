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

/// Async grid-aware map tile loader backed by `MapTileLRUCache` with bounded
/// concurrency, center-first prioritization, viewport-scoped cancellation, and
/// a separate bounded negative cache for failed tiles.
@MainActor
@Observable
final class MapTileLoader {
    typealias TileFetcher = @Sendable (URL) async throws -> Data

    static let defaultMaxEntries = 256
    static let defaultMaxFailedEntries = 512
    static let defaultMaxConcurrentFetches = 6

    private struct ActiveTask {
        let id: UInt64
        let task: Task<Void, Never>
    }

    private struct PendingTile {
        let key: String
        let url: URL
        let x: Int
        let y: Int
        var priority: Float
        let sequence: UInt64
    }

    /// Incremented whenever a tile finishes loading (or on clear) so SwiftUI
    /// views re-render newly arrived tiles without redundant redraws on cancel.
    private(set) var revision: Int = 0

    let maxConcurrentFetches: Int

    @ObservationIgnored private let cache: MapTileLRUCache<MapTileEntry>
    @ObservationIgnored private let failedCache: MapTileLRUCache<Bool>
    @ObservationIgnored private let sessionHolder: EndpointPolicySessionHolder
    @ObservationIgnored private let customFetcher: TileFetcher?
    @ObservationIgnored private var inFlight: [String: ActiveTask] = [:]
    @ObservationIgnored private var pendingQueue: [PendingTile] = []
    @ObservationIgnored private var pendingKeys: Set<String> = []
    @ObservationIgnored private var nextTaskID: UInt64 = 0
    @ObservationIgnored private var nextPendingSequence: UInt64 = 0
    @ObservationIgnored private(set) var isPaused: Bool = false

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
        maxEntries: Int = MapTileLoader.defaultMaxEntries,
        maxFailedEntries: Int = MapTileLoader.defaultMaxFailedEntries,
        maxConcurrentFetches: Int = MapTileLoader.defaultMaxConcurrentFetches,
        endpointSecurityPolicy: EndpointSecurityPolicy = .publicOnly,
        fetcher: TileFetcher? = nil
    ) {
        self.cache = MapTileLRUCache<MapTileEntry>(maxEntries: max(1, maxEntries))
        self.failedCache = MapTileLRUCache<Bool>(maxEntries: max(1, maxFailedEntries))
        self.maxConcurrentFetches = max(1, maxConcurrentFetches)
        self.sessionHolder = EndpointPolicySessionHolder(policy: endpointSecurityPolicy)
        self.customFetcher = fetcher
    }

    /// Updates the active grid's `EndpointSecurityPolicy`, cancelling in-flight
    /// requests, clearing cached tiles, and invalidating the previous `URLSession`.
    func updateEndpointSecurityPolicy(_ policy: EndpointSecurityPolicy) {
        guard policy != sessionHolder.currentPolicy else { return }
        cancelAllInFlight()
        cache.clear()
        failedCache.clear()
        sessionHolder.updatePolicy(policy)
        revision &+= 1
    }

    static func makeDefaultFetcher(sessionHolder: EndpointPolicySessionHolder) -> TileFetcher {
        { url in
            let (data, response) = try await sessionHolder.boundedData(
                from: url,
                maxResponseBytes: HttpResponseCapPolicy.maxTextureResponseBytes
            )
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

    /// Number of loaded tile entries currently stored in the bounded LRU cache.
    var cachedCount: Int { cache.size() }

    /// Number of failed tile keys currently stored in the bounded negative cache.
    var failedCachedCount: Int { failedCache.size() }

    /// Number of active in-flight network tasks.
    var inFlightCount: Int { inFlight.count }

    /// Number of queued tile requests waiting for an available concurrency slot.
    var pendingCount: Int { pendingQueue.count }

    /// Request a single tile asynchronously if not already cached, negative-cached,
    /// in flight, or queued. Respects `maxConcurrentFetches` by enqueuing overflow
    /// work into `pendingQueue`.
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
        if cache.get(urlString) != nil || failedCache.get(urlString) != nil {
            return nil
        }
        if let existing = inFlight[urlString] {
            return existing.task
        }
        if pendingKeys.contains(urlString) {
            return nil
        }
        if inFlight.count < maxConcurrentFetches {
            return startFetch(key: urlString, url: url)
        }
        enqueuePending(key: urlString, url: url, x: x, y: y, priority: Float.greatestFiniteMagnitude)
        return nil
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

        var activeKeys: Set<String> = []
        var candidates: [(key: String, url: URL, x: Int, y: Int)] = []
        activeKeys.reserveCapacity(coordinates.count)
        candidates.reserveCapacity(coordinates.count)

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
            if activeKeys.insert(key).inserted {
                candidates.append((key: key, url: url, x: coord.x, y: coord.y))
            }
        }

        // Cancel in-flight fetches that moved outside the active viewport.
        let offscreenInFlightKeys = inFlight.keys.filter { !activeKeys.contains($0) }
        for key in offscreenInFlightKeys {
            if let active = inFlight.removeValue(forKey: key) {
                active.task.cancel()
            }
        }

        // Drop queued entries that moved outside the active viewport.
        if !pendingQueue.isEmpty {
            pendingQueue.removeAll { !activeKeys.contains($0.key) }
            pendingKeys = Set(pendingQueue.map(\.key))
        }

        // Update priorities on remaining queued tiles when a viewport center is provided.
        if let center {
            for index in pendingQueue.indices {
                pendingQueue[index].priority = Self.squaredDistance(
                    tileX: pendingQueue[index].x,
                    tileY: pendingQueue[index].y,
                    center: center
                )
            }
        }

        // Enqueue visible tiles that are neither cached, negative-cached, in flight, nor queued.
        for candidate in candidates {
            if cache.get(candidate.key) != nil || failedCache.get(candidate.key) != nil {
                continue
            }
            if inFlight[candidate.key] != nil || pendingKeys.contains(candidate.key) {
                continue
            }
            let priority = center.map {
                Self.squaredDistance(tileX: candidate.x, tileY: candidate.y, center: $0)
            } ?? 0
            enqueuePending(
                key: candidate.key,
                url: candidate.url,
                x: candidate.x,
                y: candidate.y,
                priority: priority
            )
        }

        if center != nil, pendingQueue.count > 1 {
            pendingQueue.sort { lhs, rhs in
                if lhs.priority != rhs.priority {
                    return lhs.priority < rhs.priority
                }
                return lhs.sequence < rhs.sequence
            }
        }

        drainPendingQueue()
    }

    /// Pause tile fetching and cancel all in-flight and queued requests (e.g. on
    /// view disappear or app backgrounding).
    func pauseAndCancelInFlight() {
        isPaused = true
        cancelAllInFlight()
    }

    /// Resume tile fetching when a map/radar view becomes visible in the foreground.
    func resume() {
        isPaused = false
    }

    /// Cancel all in-flight and queued fetches without clearing cached tiles.
    func cancelAllInFlight() {
        for active in inFlight.values {
            active.task.cancel()
        }
        inFlight.removeAll()
        pendingQueue.removeAll()
        pendingKeys.removeAll()
    }

    /// Clear cached tiles, negative cache, and all in-flight/queued requests
    /// (e.g. on logout or grid switch), invalidating the active `URLSession`
    /// so stale policies never persist.
    func clear() {
        cancelAllInFlight()
        cache.clear()
        failedCache.clear()
        sessionHolder.resetAndInvalidate(policy: endpointSecurityPolicy)
        revision &+= 1
    }

    private static func squaredDistance(tileX: Int, tileY: Int, center: (x: Float, y: Float)) -> Float {
        let dx = Float(tileX) + 0.5 - center.x
        let dy = Float(tileY) + 0.5 - center.y
        return dx * dx + dy * dy
    }

    private func enqueuePending(key: String, url: URL, x: Int, y: Int, priority: Float) {
        nextPendingSequence &+= 1
        pendingQueue.append(PendingTile(
            key: key,
            url: url,
            x: x,
            y: y,
            priority: priority,
            sequence: nextPendingSequence
        ))
        pendingKeys.insert(key)
    }

    private func drainPendingQueue() {
        guard !isPaused else { return }
        while inFlight.count < maxConcurrentFetches, !pendingQueue.isEmpty {
            let next = pendingQueue.removeFirst()
            pendingKeys.remove(next.key)
            if cache.get(next.key) != nil || failedCache.get(next.key) != nil || inFlight[next.key] != nil {
                continue
            }
            startFetch(key: next.key, url: next.url)
        }
    }

    @discardableResult
    private func startFetch(key: String, url: URL) -> Task<Void, Never> {
        nextTaskID &+= 1
        let taskID = nextTaskID
        let fetcher = customFetcher ?? Self.makeDefaultFetcher(sessionHolder: sessionHolder)
        let task = Task { @MainActor [weak self] in
            defer {
                if let self {
                    if self.inFlight[key]?.id == taskID {
                        self.inFlight.removeValue(forKey: key)
                    }
                    self.drainPendingQueue()
                }
            }
            do {
                let data = try await fetcher(url)
                guard !Task.isCancelled, let self else { return }
                self.cache.put(key, .loaded(data))
                self.revision &+= 1
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, let self else { return }
                if let urlError = error as? URLError, urlError.code == .cancelled {
                    return
                }
                self.failedCache.put(key, true)
            }
        }
        inFlight[key] = ActiveTask(id: taskID, task: task)
        return task
    }
}
