// Linkpoint for iOS — priority texture-load queue (mirror cycle 185).
//
// The Swift mirror of Android trunk `PriorityTextureLoadQueue.kt`
// (commit c6c98df0, ancestor of remote head 12562dbd) — the pipeline
// remainder after cycle 181 mirrored the aurora/god-rays half.
//
// Lumiya `GLLoadQueue`-inspired deduplicated priority queue for
// texture uploads and upgrades: GPU uploads stay deterministic and
// stutter-free on dense regions by always draining the closest,
// highest-tier textures first (self avatar -> nearby avatars/HUDs
// -> near prims -> distant world -> predictive preview mips) within
// the frame's time and byte budget.
//
// iOS parameters (translation, never an Android copy):
// - Android's `java.util.PriorityQueue` has no Swift equivalent, so
//   the heap is a hand-rolled binary min-heap over an array, ordered
//   by the same key: (priorityTier, distanceSq, generation). The
//   merge-on-enqueue rules, the stale-generation skip on poll, and
//   the drain-outside-the-lock discipline are verbatim.
// - Threading: `NSLock`-guarded (the queue is touched from the
//   render thread and the streamer worker). The consumer closure in
//   `drainBudgeted` runs OUTSIDE the lock, so it can safely trigger
//   Metal texture uploads.
// - IDs are `UUID` (Foundation), same as Android.
//
// HONEST LINES:
// - No Xcode compile on this VM — Apple proof pending. Verified by
//   `vectors.py` swift_balance only, plus the XCTest goldens in
//   `AdaptiveOptimizationPipelineTests` (same ordering /
//   dedup / budget vectors as Android's
//   `AdaptiveOptimizationPipelineTest`).

import Foundation

/// Texture streaming priority tiers (Android
/// `PriorityTextureLoadQueue` companion constants, verbatim).
enum TexturePriorityTier {
    static let selfAvatar = 0
    static let otherAvatarOrHud = 1
    static let worldNear = 2
    static let worldDistant = 3
    static let previewMip = 4
}

/// Deduplicated priority queue for texture uploads and upgrades.
final class PriorityTextureLoadQueue {
    /// One queued upload request. Ordered by tier, then distance
    /// squared, then generation (oldest first on ties).
    struct Request: Comparable {
        let id: UUID
        let priorityTier: Int
        let distanceSq: Float
        let targetMaxDimension: Int
        let highPriority: Bool
        let generation: Int64

        static func < (lhs: Request, rhs: Request) -> Bool {
            if lhs.priorityTier != rhs.priorityTier {
                return lhs.priorityTier < rhs.priorityTier
            }
            if lhs.distanceSq != rhs.distanceSq {
                return lhs.distanceSq < rhs.distanceSq
            }
            return lhs.generation < rhs.generation
        }

        static func == (lhs: Request, rhs: Request) -> Bool {
            lhs.id == rhs.id && lhs.generation == rhs.generation
        }
    }

    private let lock = NSLock()
    /// Binary min-heap of requests (stale generations included;
    /// skipped on poll).
    private var heap: [Request] = []
    private var latestById: [UUID: Request] = [:]
    private var nextGeneration: Int64 = 1

    var pendingCount: Int {
        lock.lock(); defer { lock.unlock() }
        return latestById.count
    }

    /// Enqueue (or merge with) a request for `id`. A re-enqueue is
    /// ignored when the live request is already at least as urgent
    /// (tier <=, distance within 15%, target dimension >=); otherwise
    /// the live request takes the best tier, the largest target
    /// dimension, and the OR of the high-priority flags.
    func enqueue(
        id: UUID,
        priorityTier: Int,
        distanceSq: Float,
        targetMaxDimension: Int,
        highPriority: Bool? = nil
    ) {
        // Session 1899 (Android c0700d21): the queue itself
        // refuses null/BoM sentinel ids, not just its
        // guarded callers, so no direct enqueue can count,
        // merge, or drain one. Blank/invisible stay queued.
        if TextureFetcherNullIdPolicy
            .isNonFetchableTextureId(id) { return }
        let safeDistSq: Float =
            distanceSq.isFinite && distanceSq >= 0 ? distanceSq : 0
        let high = highPriority
            ?? (priorityTier <= TexturePriorityTier.otherAvatarOrHud)
        lock.lock(); defer { lock.unlock() }
        let existing = latestById[id]
        if let live = existing,
           live.priorityTier <= priorityTier,
           live.distanceSq <= safeDistSq * 1.15,
           live.targetMaxDimension >= targetMaxDimension {
            return
        }
        let gen = nextGeneration
        nextGeneration += 1
        let mergedTier = existing.map { min($0.priorityTier, priorityTier) }
            ?? priorityTier
        let mergedTarget = existing.map {
            max($0.targetMaxDimension, targetMaxDimension)
        } ?? targetMaxDimension
        let mergedHigh = high || (existing?.highPriority == true)
        let req = Request(
            id: id, priorityTier: mergedTier, distanceSq: safeDistSq,
            targetMaxDimension: mergedTarget, highPriority: mergedHigh,
            generation: gen
        )
        latestById[id] = req
        heapPush(req)
    }

    func clear() {
        lock.lock(); defer { lock.unlock() }
        heap.removeAll()
        latestById.removeAll()
    }

    /// Remove a queued request by `id`, returning the removed live request if present.
    /// Any stale copies left in the binary heap are skipped lazily on `pollNext`.
    @discardableResult
    func remove(id: UUID) -> Request? {
        lock.lock(); defer { lock.unlock() }
        return latestById.removeValue(forKey: id)
    }

    /// Remove and return the lowest-priority live request (highest tier, farthest
    /// distanceSq, oldest generation), optionally protecting `excludeId`.
    func pollLowestPriority(excludeId: UUID? = nil) -> Request? {
        lock.lock(); defer { lock.unlock() }
        var victim: Request?
        for req in latestById.values where req.id != excludeId {
            if let current = victim {
                let candidatePolicy = UploadedCpuEvictionPolicy.ReadyRequest(
                    id: req.id.uuidString,
                    priorityTier: req.priorityTier,
                    distanceSq: req.distanceSq,
                    generation: req.generation,
                    entryBytes: 0,
                    isActive: false
                )
                let currentPolicy = UploadedCpuEvictionPolicy.ReadyRequest(
                    id: current.id.uuidString,
                    priorityTier: current.priorityTier,
                    distanceSq: current.distanceSq,
                    generation: current.generation,
                    entryBytes: 0,
                    isActive: false
                )
                if UploadedCpuEvictionPolicy.isLowerPriority(candidatePolicy, than: currentPolicy) {
                    victim = req
                }
            } else {
                victim = req
            }
        }
        guard let victim else { return nil }
        latestById.removeValue(forKey: victim.id)
        return victim
    }

    /// Pop highest-priority requests up to `maxItems` while
    /// `shouldContinue` returns true. The consumer runs outside the
    /// queue lock; returning false stops draining (e.g. an upload
    /// hit the byte cap). Returns the number of requests consumed.
    @discardableResult
    func drainBudgeted(
        maxItems: Int,
        maxPriorityTier: Int = Int.max,
        shouldContinue: () -> Bool,
        consumer: (Request) -> Bool
    ) -> Int {
        guard maxItems > 0 else { return 0 }
        var processed = 0
        while processed < maxItems && shouldContinue() {
            guard let next = pollNext(maxPriorityTier: maxPriorityTier)
            else { break }
            processed += 1
            if !consumer(next) { break }
        }
        return processed
    }

    /// Pop the single highest-priority live request at or below
    /// `maxPriorityTier`, skipping stale generations left in the
    /// heap by merged re-enqueues.
    func pollNext(maxPriorityTier: Int = Int.max) -> Request? {
        lock.lock(); defer { lock.unlock() }
        while !heap.isEmpty {
            guard let head = heap.first else { return nil }
            let current = latestById[head.id]
            if current == nil || current?.generation != head.generation {
                _ = heapPop()
                continue
            }
            // Legacy poisoned entry: drop it before the
            // tier gate so it cannot head-of-line block,
            // and never hand it to a consumer.
            if TextureFetcherNullIdPolicy
                .isNonFetchableTextureId(head.id) {
                _ = heapPop()
                latestById.removeValue(forKey: head.id)
                continue
            }
            if head.priorityTier > maxPriorityTier { return nil }
            _ = heapPop()
            latestById.removeValue(forKey: head.id)
            return head
        }
        return nil
    }

    /// Cancel any pending requests matching `ids` without clearing unrelated entries.
    func remove(ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        lock.lock()
        for id in ids {
            latestById.removeValue(forKey: id)
        }
        lock.unlock()
    }

    // MARK: - Binary min-heap (lock held by callers)

    private func heapPush(_ req: Request) {
        heap.append(req)
        var i = heap.count - 1
        while i > 0 {
            let parent = (i - 1) / 2
            if heap[i] < heap[parent] {
                heap.swapAt(i, parent)
                i = parent
            } else {
                break
            }
        }
    }

    private func heapPop() -> Request? {
        guard !heap.isEmpty else { return nil }
        let top = heap[0]
        if heap.count == 1 {
            heap.removeLast()
            return top
        }
        heap[0] = heap.removeLast()
        var i = 0
        while true {
            let left = i * 2 + 1
            let right = left + 1
            var smallest = i
            if left < heap.count && heap[left] < heap[smallest] {
                smallest = left
            }
            if right < heap.count && heap[right] < heap[smallest] {
                smallest = right
            }
            if smallest == i { break }
            heap.swapAt(i, smallest)
            i = smallest
        }
        return top
    }
}
