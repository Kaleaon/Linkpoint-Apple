// BoundedImageFetchCoreTests.swift — Direct unit tests for BoundedImageFetchCore.

import Foundation
import XCTest
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

private actor FetchRecorder {
    private(set) var active = 0
    private(set) var peakActive = 0
    private(set) var requestedOrder: [String] = []
    private let delayNanoseconds: UInt64

    init(delayNanoseconds: UInt64 = 0) {
        self.delayNanoseconds = delayNanoseconds
    }

    func fetch(_ url: URL) async throws -> Data {
        requestedOrder.append(url.absoluteString)
        active += 1
        if active > peakActive {
            peakActive = active
        }
        defer { active -= 1 }
        if delayNanoseconds > 0 {
            try await Task.sleep(for: .nanoseconds(delayNanoseconds))
        }
        return Data("data-\(url.lastPathComponent)".utf8)
    }
}

private actor GatedFetcher {
    private var waiters: [String: CheckedContinuation<Data, Error>] = [:]
    private(set) var startedKeys: [String] = []
    private(set) var cancelledKeys: Set<String> = []
    private var activeCountWaiters: [(Int, CheckedContinuation<Void, Never>)] = []

    func fetch(_ url: URL) async throws -> Data {
        let key = url.absoluteString
        startedKeys.append(key)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                waiters[key] = continuation
                notifyActiveWaiters()
            }
        } onCancel: {
            Task { await self.handleCancel(key: key) }
        }
    }

    private func handleCancel(key: String) {
        cancelledKeys.insert(key)
        if let continuation = waiters.removeValue(forKey: key) {
            continuation.resume(throwing: CancellationError())
        }
    }

    func waitForActiveCount(_ target: Int) async {
        if waiters.count >= target { return }
        await withCheckedContinuation { continuation in
            activeCountWaiters.append((target, continuation))
        }
    }

    func finish(key: String, result: Result<Data, Error>) {
        if let continuation = waiters.removeValue(forKey: key) {
            continuation.resume(with: result)
        }
    }

    func releaseAll() {
        let pending = waiters
        waiters.removeAll()
        for (key, continuation) in pending {
            continuation.resume(returning: Data("released-\(key)".utf8))
        }
    }

    private func notifyActiveWaiters() {
        var remaining: [(Int, CheckedContinuation<Void, Never>)] = []
        for (target, continuation) in activeCountWaiters {
            if waiters.count >= target {
                continuation.resume()
            } else {
                remaining.append((target, continuation))
            }
        }
        activeCountWaiters = remaining
    }
}

/// Fetcher that deliberately ignores Task cancellation for the first call so
/// tests can verify generation-guarded task cleanup when a superseded task
/// finishes after a newer task for the same key is already in flight.
private actor GenerationRaceFetcher {
    private var callIndex = 0
    private var continuations: [Int: CheckedContinuation<Data, Error>] = [:]
    private var startWaiters: [Int: CheckedContinuation<Void, Never>] = [:]

    func fetch(_ url: URL) async throws -> Data {
        callIndex += 1
        let id = callIndex
        return try await withCheckedThrowingContinuation { continuation in
            continuations[id] = continuation
            if let waiter = startWaiters.removeValue(forKey: id) {
                waiter.resume()
            }
        }
    }

    func waitForStart(call id: Int) async {
        if continuations[id] != nil { return }
        await withCheckedContinuation { continuation in
            startWaiters[id] = continuation
        }
    }

    func complete(call id: Int, with result: Result<Data, Error>) {
        if let continuation = continuations.removeValue(forKey: id) {
            continuation.resume(with: result)
        }
    }
}

final class BoundedImageFetchCoreTests: XCTestCase {
    @MainActor
    private func waitUntilIdle(_ core: BoundedImageFetchCore, timeoutNanoseconds: UInt64 = 5_000_000_000) async {
        let step: UInt64 = 5_000_000
        var elapsed: UInt64 = 0
        while (core.inFlightCount > 0 || core.pendingCount > 0) && elapsed < timeoutNanoseconds {
            try? await Task.sleep(for: .nanoseconds(step))
            elapsed += step
        }
    }

    @MainActor
    func testBoundedConcurrencyAndFIFODraining() async throws {
        let recorder = FetchRecorder(delayNanoseconds: 10_000_000)
        let core = BoundedImageFetchCore(
            maxEntries: 16,
            maxFailedEntries: 16,
            maxConcurrentFetches: 2,
            fetcher: { url in
                try await recorder.fetch(url)
            }
        )

        var urls: [URL] = []
        for idx in 1 ... 6 {
            let url = try XCTUnwrap(URL(string: "https://cdn.example.com/\(idx).png"))
            urls.append(url)
            core.enqueue(key: url.absoluteString, url: url)
        }

        XCTAssertEqual(core.inFlightCount, 2)
        XCTAssertEqual(core.pendingCount, 4)

        await waitUntilIdle(core)

        let peak = await recorder.peakActive
        let order = await recorder.requestedOrder
        XCTAssertLessThanOrEqual(peak, 2)
        XCTAssertEqual(order, urls.map(\.absoluteString))
        XCTAssertEqual(core.cachedCount, 6)
        XCTAssertEqual(core.revision, 6)
    }

    @MainActor
    func testPositiveAndNegativeLRUCachingAndCancellationFiltering() async throws {
        actor AttemptCounter {
            private(set) var counts: [String: Int] = [:]
            func record(_ key: String) -> Int {
                let next = (counts[key] ?? 0) + 1
                counts[key] = next
                return next
            }
        }

        let counter = AttemptCounter()
        let core = BoundedImageFetchCore(
            maxEntries: 2,
            maxFailedEntries: 2,
            maxConcurrentFetches: 2,
            fetcher: { url in
                _ = await counter.record(url.absoluteString)
                switch url.lastPathComponent {
                case "fail1.png", "fail2.png", "fail3.png":
                    throw URLError(.badServerResponse)
                case "cancel-swift.png":
                    throw CancellationError()
                case "cancel-url.png":
                    throw URLError(.cancelled)
                default:
                    return Data("ok-\(url.lastPathComponent)".utf8)
                }
            }
        )

        let ok1 = try XCTUnwrap(URL(string: "https://cdn.example.com/ok1.png"))
        let ok2 = try XCTUnwrap(URL(string: "https://cdn.example.com/ok2.png"))
        let ok3 = try XCTUnwrap(URL(string: "https://cdn.example.com/ok3.png"))

        await core.enqueue(key: ok1.absoluteString, url: ok1)?.value
        await core.enqueue(key: ok2.absoluteString, url: ok2)?.value
        XCTAssertEqual(core.cachedCount, 2)
        // Touch ok1 so ok2 becomes the LRU eldest entry.
        XCTAssertEqual(core.cachedData(forKey: ok1.absoluteString), Data("ok-ok1.png".utf8))
        await core.enqueue(key: ok3.absoluteString, url: ok3)?.value
        XCTAssertEqual(core.cachedCount, 2)
        XCTAssertNotNil(core.cachedData(forKey: ok1.absoluteString))
        XCTAssertNil(core.cachedData(forKey: ok2.absoluteString))
        XCTAssertNotNil(core.cachedData(forKey: ok3.absoluteString))

        // Non-cancellation failures are negative-cached in a bounded LRU cache.
        let fail1 = try XCTUnwrap(URL(string: "https://cdn.example.com/fail1.png"))
        let fail2 = try XCTUnwrap(URL(string: "https://cdn.example.com/fail2.png"))
        let fail3 = try XCTUnwrap(URL(string: "https://cdn.example.com/fail3.png"))

        let revisionBeforeFailures = core.revision
        await core.enqueue(key: fail1.absoluteString, url: fail1)?.value
        XCTAssertEqual(core.failedCachedCount, 1)
        XCTAssertEqual(core.revision, revisionBeforeFailures)
        // Negative cache suppresses duplicate fetches.
        XCTAssertNil(core.enqueue(key: fail1.absoluteString, url: fail1))

        await core.enqueue(key: fail2.absoluteString, url: fail2)?.value
        await core.enqueue(key: fail3.absoluteString, url: fail3)?.value
        XCTAssertEqual(core.failedCachedCount, 2)
        // fail1 was evicted from the 2-entry negative cache, so it can be retried now.
        XCTAssertNotNil(core.enqueue(key: fail1.absoluteString, url: fail1))
        await waitUntilIdle(core)

        // CancellationError and URLError.cancelled must NOT populate failedCache or bump revision.
        let cancelSwift = try XCTUnwrap(URL(string: "https://cdn.example.com/cancel-swift.png"))
        let cancelURL = try XCTUnwrap(URL(string: "https://cdn.example.com/cancel-url.png"))
        let failedBeforeCancels = core.failedCachedCount
        await core.enqueue(key: cancelSwift.absoluteString, url: cancelSwift)?.value
        await core.enqueue(key: cancelURL.absoluteString, url: cancelURL)?.value
        XCTAssertEqual(core.failedCachedCount, failedBeforeCancels)
        XCTAssertEqual(core.revision, revisionBeforeFailures)
    }

    @MainActor
    func testPolicyChangeInvalidatesSessionClearsCachesAndNoOpsWhenUnchanged() async throws {
        let gate = GatedFetcher()
        let core = BoundedImageFetchCore(
            maxEntries: 4,
            maxFailedEntries: 4,
            maxConcurrentFetches: 2,
            endpointSecurityPolicy: .publicOnly,
            fetcher: { url in
                if url.lastPathComponent == "fail.png" {
                    throw URLError(.badServerResponse)
                }
                if url.lastPathComponent == "gated.png" {
                    return try await gate.fetch(url)
                }
                return Data("ok".utf8)
            }
        )

        let okURL = try XCTUnwrap(URL(string: "https://cdn.example.com/ok.png"))
        let failURL = try XCTUnwrap(URL(string: "https://cdn.example.com/fail.png"))
        let gatedURL = try XCTUnwrap(URL(string: "https://cdn.example.com/gated.png"))

        await core.enqueue(key: okURL.absoluteString, url: okURL)?.value
        await core.enqueue(key: failURL.absoluteString, url: failURL)?.value
        XCTAssertEqual(core.cachedCount, 1)
        XCTAssertEqual(core.failedCachedCount, 1)

        // Same-policy update must be a no-op.
        let revisionBeforeNoOp = core.revision
        core.updateEndpointSecurityPolicy(.publicOnly)
        XCTAssertEqual(core.cachedCount, 1)
        XCTAssertEqual(core.failedCachedCount, 1)
        XCTAssertEqual(core.revision, revisionBeforeNoOp)

        // Start a gated fetch, then switch policy.
        core.enqueue(key: gatedURL.absoluteString, url: gatedURL)
        await gate.waitForActiveCount(1)
        XCTAssertEqual(core.inFlightCount, 1)

        var callbackCount = 0
        core.onRevisionChange = { callbackCount += 1 }

        core.updateEndpointSecurityPolicy(.allowLocal)
        XCTAssertEqual(core.endpointSecurityPolicy, .allowLocal)
        XCTAssertEqual((core.sessionDelegate as? EndpointPolicyRedirectDelegate)?.policy, .allowLocal)
        XCTAssertEqual(core.inFlightCount, 0)
        XCTAssertEqual(core.pendingCount, 0)
        XCTAssertEqual(core.cachedCount, 0)
        XCTAssertEqual(core.failedCachedCount, 0)
        XCTAssertEqual(core.revision, revisionBeforeNoOp + 1)
        XCTAssertEqual(callbackCount, 1)

        await gate.releaseAll()
    }

    @MainActor
    func testGenerationGuardedTaskCleanupPreservesNewerInFlightTask() async throws {
        let raceFetcher = GenerationRaceFetcher()
        let core = BoundedImageFetchCore(
            maxEntries: 4,
            maxFailedEntries: 4,
            maxConcurrentFetches: 2,
            fetcher: { url in
                try await raceFetcher.fetch(url)
            }
        )

        let url = try XCTUnwrap(URL(string: "https://cdn.example.com/race.png"))
        let key = url.absoluteString

        // Start task 1 (generation 1) and wait until it enters the fetcher.
        let task1 = core.enqueue(key: key, url: url)
        await raceFetcher.waitForStart(call: 1)
        XCTAssertEqual(core.inFlightCount, 1)

        // Cancel in-flight work and immediately start task 2 (generation 2) for the same key.
        core.cancelAllInFlight()
        XCTAssertEqual(core.inFlightCount, 0)

        let task2 = core.enqueue(key: key, url: url)
        await raceFetcher.waitForStart(call: 2)
        XCTAssertEqual(core.inFlightCount, 1)

        // Complete stale task 1 with stale bytes (simulating a fetcher that ignores cancellation).
        await raceFetcher.complete(call: 1, with: .success(Data("stale-gen-1".utf8)))
        await task1?.value

        // Stale task 1 must NOT evict task 2 from inFlight or poison the cache.
        XCTAssertEqual(core.inFlightCount, 1)
        XCTAssertNil(core.cachedData(forKey: key))
        XCTAssertEqual(core.failedCachedCount, 0)

        // Now complete task 2 and verify fresh data lands cleanly.
        await raceFetcher.complete(call: 2, with: .success(Data("fresh-gen-2".utf8)))
        await task2?.value

        XCTAssertEqual(core.inFlightCount, 0)
        XCTAssertEqual(core.cachedData(forKey: key), Data("fresh-gen-2".utf8))
    }

    @MainActor
    func testSyncRequestsPrioritizationTieBreakingAndOffscreenCancellation() async throws {
        let gate = GatedFetcher()
        let core = BoundedImageFetchCore(
            maxEntries: 8,
            maxFailedEntries: 8,
            maxConcurrentFetches: 1,
            fetcher: { url in
                try await gate.fetch(url)
            }
        )

        let urlA = try XCTUnwrap(URL(string: "https://cdn.example.com/a.png"))
        let urlB = try XCTUnwrap(URL(string: "https://cdn.example.com/b.png"))
        let urlC = try XCTUnwrap(URL(string: "https://cdn.example.com/c.png"))
        let urlD = try XCTUnwrap(URL(string: "https://cdn.example.com/d.png"))

        // Initial sync: A starts immediately (priority 0), B (priority 5) and C (priority 10) queue.
        core.syncRequests(
            [
                BoundedImageFetchCore.PrioritizedRequest(key: urlA.absoluteString, url: urlA, priority: 0),
                BoundedImageFetchCore.PrioritizedRequest(key: urlB.absoluteString, url: urlB, priority: 5),
                BoundedImageFetchCore.PrioritizedRequest(key: urlC.absoluteString, url: urlC, priority: 10),
            ],
            sortByPriority: true
        )
        await gate.waitForActiveCount(1)
        XCTAssertEqual(core.inFlightCount, 1)
        XCTAssertEqual(core.pendingCount, 2)

        // Second sync: drop A (in-flight -> cancelled), keep B & C with equal priority (B must tie-break before C),
        // and add D with higher priority (priority 1 -> starts immediately after A is cancelled).
        core.syncRequests(
            [
                BoundedImageFetchCore.PrioritizedRequest(key: urlC.absoluteString, url: urlC, priority: 5),
                BoundedImageFetchCore.PrioritizedRequest(key: urlB.absoluteString, url: urlB, priority: 5),
                BoundedImageFetchCore.PrioritizedRequest(key: urlD.absoluteString, url: urlD, priority: 1),
            ],
            sortByPriority: true
        )
        await gate.waitForActiveCount(1)

        // Finish D -> B should start before C due to earlier enqueue sequence.
        await gate.finish(key: urlD.absoluteString, result: .success(Data("d".utf8)))
        await gate.waitForActiveCount(1)
        await gate.finish(key: urlB.absoluteString, result: .success(Data("b".utf8)))
        await gate.waitForActiveCount(1)
        await gate.finish(key: urlC.absoluteString, result: .success(Data("c".utf8)))
        await waitUntilIdle(core)

        let started = await gate.startedKeys
        let cancelled = await gate.cancelledKeys
        XCTAssertTrue(cancelled.contains(urlA.absoluteString))
        XCTAssertEqual(started, [
            urlA.absoluteString,
            urlD.absoluteString,
            urlB.absoluteString,
            urlC.absoluteString,
        ])
    }

    func testTimeoutConfigurationPreservedAcrossLoaders() async {
        await MainActor.run {
            let thumbnailLoader = DestinationThumbnailLoader()
            XCTAssertEqual(thumbnailLoader.sessionConfiguration.timeoutIntervalForRequest, 12)
            XCTAssertEqual(thumbnailLoader.sessionConfiguration.timeoutIntervalForResource, 20)

            let mapLoader = MapTileLoader()
            let defaultEphemeral = URLSessionConfiguration.ephemeral
            XCTAssertEqual(
                mapLoader.sessionConfiguration.timeoutIntervalForRequest,
                defaultEphemeral.timeoutIntervalForRequest
            )
            XCTAssertEqual(
                mapLoader.sessionConfiguration.timeoutIntervalForResource,
                defaultEphemeral.timeoutIntervalForResource
            )
        }
    }
}
