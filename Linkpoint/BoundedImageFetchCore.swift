// BoundedImageFetchCore.swift — Shared bounded HTTP image fetch, LRU cache,
// negative cache, and cancellation engine for LinkpointCore image loaders.

import Foundation
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
#if canImport(ImageIO) && (canImport(UIKit) || canImport(AppKit))
    import CoreGraphics
    import ImageIO
#endif

/// Shared `@MainActor` engine for bounded HTTP image downloads, positive and
/// negative `MapTileLRUCache` storage, `EndpointPolicySessionHolder` lifecycle
/// management, and generation-guarded task cancellation.
///
/// Supports both FIFO queuing (`enqueue`) and priority-sorted viewport
/// reconciliation (`syncRequests`) with stable sequence tie-breaking.
@MainActor
final class BoundedImageFetchCore {
    typealias DataFetcher = @Sendable (URL) async throws -> Data

    private struct CachedEntry {
        let data: Data
        #if canImport(ImageIO) && (canImport(UIKit) || canImport(AppKit))
            let image: PlatformImage?
        #endif
    }

    struct PrioritizedRequest {
        let key: String
        let url: URL
        let priority: Float

        init(key: String, url: URL, priority: Float = 0) {
            self.key = key
            self.url = url
            self.priority = priority
        }
    }

    private struct ActiveTask {
        let id: UInt64
        let task: Task<Void, Never>
    }

    private struct PendingRequest {
        let key: String
        let url: URL
        var priority: Float
        let sequence: UInt64
    }

    let maxConcurrentFetches: Int

    /// Incremented whenever a fetch completes with data, on `clear()`, or on
    /// `updateEndpointSecurityPolicy(_:)` when the policy changes.
    private(set) var revision: Int = 0

    /// Optional callback invoked on `@MainActor` whenever `revision` changes so
    /// `@Observable` wrapper loaders can bump or coalesce their tracked `revision`.
    var onRevisionChange: (() -> Void)?

    /// Optional callback invoked on `@MainActor` when both `inFlight` and
    /// `pendingQueue` become empty after a task finishes.
    var onIdle: (() -> Void)?

    /// Optional test hook invoked whenever off-main image decoding runs,
    /// passing `Thread.isMainThread` so benchmarks can assert off-main execution.
    var onImageDecode: (@Sendable (Bool) -> Void)?

    private let cache: MapTileLRUCache<CachedEntry>
    private let failedCache: MapTileLRUCache<Bool>
    private let sessionHolder: EndpointPolicySessionHolder
    private let customFetcher: DataFetcher?
    private let decodeImagesOffMain: Bool
    private var inFlight: [String: ActiveTask] = [:]
    private var pendingQueue: [PendingRequest] = []
    private var pendingKeys: Set<String> = []
    private var nextTaskID: UInt64 = 0
    private var nextPendingSequence: UInt64 = 0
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

    var cachedCount: Int { cache.size() }
    var failedCachedCount: Int { failedCache.size() }
    var inFlightCount: Int { inFlight.count }
    var pendingCount: Int { pendingQueue.count }

    init(
        maxEntries: Int,
        maxFailedEntries: Int,
        maxConcurrentFetches: Int,
        endpointSecurityPolicy: EndpointSecurityPolicy = .publicOnly,
        timeoutIntervalForRequest: TimeInterval? = nil,
        timeoutIntervalForResource: TimeInterval? = nil,
        decodeImagesOffMain: Bool = false,
        fetcher: DataFetcher? = nil
    ) {
        self.cache = MapTileLRUCache<CachedEntry>(maxEntries: max(1, maxEntries))
        self.failedCache = MapTileLRUCache<Bool>(maxEntries: max(1, maxFailedEntries))
        self.maxConcurrentFetches = max(1, maxConcurrentFetches)
        self.sessionHolder = EndpointPolicySessionHolder(
            policy: endpointSecurityPolicy,
            timeoutIntervalForRequest: timeoutIntervalForRequest,
            timeoutIntervalForResource: timeoutIntervalForResource
        )
        self.decodeImagesOffMain = decodeImagesOffMain
        self.customFetcher = fetcher
    }

    static func makeDefaultFetcher(sessionHolder: EndpointPolicySessionHolder) -> DataFetcher {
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

    func cachedData(forKey key: String) -> Data? {
        cache.get(key)?.data
    }

    #if canImport(ImageIO) && (canImport(UIKit) || canImport(AppKit))
        /// O(1) lookup of a pre-decoded `PlatformImage` stored alongside raw `Data`.
        /// Performs zero main-thread decoding.
        func cachedImage(forKey key: String) -> PlatformImage? {
            cache.get(key)?.image
        }
    #endif

    /// Updates the active `EndpointSecurityPolicy`, cancelling in-flight and
    /// queued requests, clearing positive and negative caches, invalidating the
    /// previous `URLSession`, and notifying observers when the policy changed.
    func updateEndpointSecurityPolicy(_ policy: EndpointSecurityPolicy) {
        guard policy != sessionHolder.currentPolicy else { return }
        cancelAllInFlight()
        cache.clear()
        failedCache.clear()
        sessionHolder.updatePolicy(policy)
        notifyRevisionChanged()
    }

    /// Enqueues a single fetch request if not paused, cached, negative-cached,
    /// in flight, or already queued. Starts immediately when a concurrency slot
    /// is available; otherwise appends to the pending queue in FIFO order.
    @discardableResult
    func enqueue(
        key: String,
        url: URL,
        priority: Float = Float.greatestFiniteMagnitude
    ) -> Task<Void, Never>? {
        guard !isPaused else { return nil }
        if cache.get(key) != nil || failedCache.get(key) != nil {
            return nil
        }
        if let existing = inFlight[key] {
            return existing.task
        }
        if pendingKeys.contains(key) {
            return nil
        }
        if inFlight.count < maxConcurrentFetches {
            return startFetch(key: key, url: url)
        }
        enqueuePending(key: key, url: url, priority: priority)
        return nil
    }

    /// Reconciles active and queued fetches against `requests`: cancels
    /// in-flight tasks whose keys are absent, drops queued entries whose keys
    /// are absent, updates remaining queued priorities and sorts by
    /// `(priority, sequence)` when `sortByPriority` is true, and drains free
    /// concurrency slots.
    func syncRequests(_ requests: [PrioritizedRequest], sortByPriority: Bool) {
        guard !isPaused else { return }

        var activeKeys: Set<String> = []
        var priorityByKey: [String: Float] = [:]
        var candidates: [PrioritizedRequest] = []
        activeKeys.reserveCapacity(requests.count)
        candidates.reserveCapacity(requests.count)
        if sortByPriority {
            priorityByKey.reserveCapacity(requests.count)
        }

        for request in requests where activeKeys.insert(request.key).inserted {
            candidates.append(request)
            if sortByPriority {
                priorityByKey[request.key] = request.priority
            }
        }

        // Cancel in-flight fetches that moved outside the active key set.
        let offscreenInFlightKeys = inFlight.keys.filter { !activeKeys.contains($0) }
        for key in offscreenInFlightKeys {
            if let active = inFlight.removeValue(forKey: key) {
                active.task.cancel()
            }
        }

        // Drop queued entries that moved outside the active key set.
        if !pendingQueue.isEmpty {
            pendingQueue.removeAll { !activeKeys.contains($0.key) }
            pendingKeys = Set(pendingQueue.map(\.key))
        }

        // Update priorities on remaining queued items when sorting by priority.
        if sortByPriority {
            for index in pendingQueue.indices {
                if let updatedPriority = priorityByKey[pendingQueue[index].key] {
                    pendingQueue[index].priority = updatedPriority
                }
            }
        }

        // Enqueue visible requests that are neither cached, negative-cached, in flight, nor queued.
        for candidate in candidates {
            if cache.get(candidate.key) != nil || failedCache.get(candidate.key) != nil {
                continue
            }
            if inFlight[candidate.key] != nil || pendingKeys.contains(candidate.key) {
                continue
            }
            enqueuePending(key: candidate.key, url: candidate.url, priority: candidate.priority)
        }

        if sortByPriority, pendingQueue.count > 1 {
            pendingQueue.sort { lhs, rhs in
                if lhs.priority != rhs.priority {
                    return lhs.priority < rhs.priority
                }
                return lhs.sequence < rhs.sequence
            }
        }

        drainPendingQueue()
    }

    func pauseAndCancelInFlight() {
        isPaused = true
        cancelAllInFlight()
    }

    func resume() {
        isPaused = false
    }

    func cancelAllInFlight() {
        for active in inFlight.values {
            active.task.cancel()
        }
        inFlight.removeAll()
        pendingQueue.removeAll()
        pendingKeys.removeAll()
    }

    func clear() {
        cancelAllInFlight()
        cache.clear()
        failedCache.clear()
        sessionHolder.resetAndInvalidate(policy: endpointSecurityPolicy)
        notifyRevisionChanged()
    }

    private func notifyRevisionChanged() {
        revision &+= 1
        onRevisionChange?()
    }

    private func enqueuePending(key: String, url: URL, priority: Float) {
        nextPendingSequence &+= 1
        pendingQueue.append(PendingRequest(
            key: key,
            url: url,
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
        let shouldDecodeOffMain = decodeImagesOffMain
        let decodeHook = onImageDecode
        let task = Task { @MainActor [weak self] in
            var removedFromInFlight = false
            defer {
                if let self {
                    if !removedFromInFlight, self.inFlight[key]?.id == taskID {
                        self.inFlight.removeValue(forKey: key)
                    }
                    self.drainPendingQueue()
                    if self.inFlight.isEmpty, self.pendingQueue.isEmpty {
                        self.onIdle?()
                    }
                }
            }
            do {
                let data = try await fetcher(url)
                guard !Task.isCancelled, let self, self.inFlight[key]?.id == taskID else { return }
                #if canImport(ImageIO) && (canImport(UIKit) || canImport(AppKit))
                    let platformImage: PlatformImage?
                    if shouldDecodeOffMain {
                        let cgImage = await MapTileImageDecoder.decodeCGImageOffMain(
                            from: data,
                            onDecode: decodeHook
                        )
                        guard !Task.isCancelled, self.inFlight[key]?.id == taskID else { return }
                        platformImage = cgImage.map(MapTileImageDecoder.makePlatformImage(from:))
                    } else {
                        platformImage = nil
                    }
                    self.cache.put(key, CachedEntry(data: data, image: platformImage))
                #else
                    _ = shouldDecodeOffMain
                    _ = decodeHook
                    self.cache.put(key, CachedEntry(data: data))
                #endif
                self.inFlight.removeValue(forKey: key)
                removedFromInFlight = true
                self.drainPendingQueue()
                self.notifyRevisionChanged()
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, let self, self.inFlight[key]?.id == taskID else { return }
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
