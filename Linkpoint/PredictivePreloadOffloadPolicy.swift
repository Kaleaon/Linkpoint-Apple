// Linkpoint for iOS — predictive-preload offload/index policy
// (mirror cycle 435, STAGED behind the s896 execution-risk flag).
//
// Swift translation of Android PR77 merge
// 74c8420eb8b5c0303100fd5f3fb90d590f748a28 "Offload and spatially
// index PredictiveTexturePreloader off the UI thread" (11 files,
// +930/-163). This file is the pure, testable policy core; landing
// folds it into the existing PredictiveTexturePreloader.swift /
// SpatialOctree.swift / BackgroundFramePrepWorker.swift and the
// Metal texture cache — it is NOT a second preloader.
//
// iOS parameters (translation, never an Android copy):
// - One Metal renderer (no Filament/GLES pair): the warm-queue cap
//   is Android's Filament 48, not the GLES 128.
// - Serial DispatchQueue (userInitiated QoS) replaces the daemon
//   ExecutorService; overlap submissions are dropped, never queued.
// - App lifecycle: backgrounding/disable clears queued ids and
//   invalidates; no foreground-service analogue exists or is faked.
// - The scene source is @MainActor today (SessionBridgePreloadSource
//   snapshots base SceneStore). Off-thread planning therefore needs
//   an immutable indexed snapshot captured on the main actor, or
//   base indexed queries (avatars/bodyAttachmentsOf/
//   queryVisibleWorldObjects) that are safe off-thread — base is
//   U-67 in flight and untouched by this leg. Calling the current
//   @MainActor source from the worker queue would be a data race;
//   the landing must not do it.

import Foundation

// MARK: - Constants (Android PR77, verbatim)

enum PredictivePreloadOffload {
    /// Renderer schedule throttle: 100 ms between async submissions
    /// (both Android renderers: 100_000_000 ns).
    static let scheduleIntervalNs: UInt64 = 100_000_000
    /// Buffered newly-queued ids in the worker (MAX_QUEUED_PRELOAD_IDS).
    static let maxQueuedPreloadIds = 128
    /// iOS Metal warm-queue cap (Android Filament 48; GLES uses 128).
    static let maxPredictiveWarmQueue = 48
    /// Preview-mip warms per frame before spare-budget accounting.
    static let maxWarmPerFrame = 2
    /// Motion gates for the approach bonus / look-ahead.
    static let approachVelocityGateMps: Float = 0.4
    static let approachTurnGateDot: Float = 0.997
    /// Significant-move throttle halving gates.
    static let significantSpeedMps: Float = 1.5
    static let significantTurnDot: Float = 0.992
    /// Android test targets (not iOS measurements): UI-thread
    /// dispatch p95 < 0.1 ms at 15,000 objects; planPreloads median
    /// < 1.0 ms at 5,292 and 15,000 objects.
    static let dispatchP95TargetMs = 0.1
    static let planMedianTargetMs = 1.0
}

// MARK: - Thread-safe resident-full index (GpuTextures/GlesTextureCache)

/// Concurrent set of texture ids resident at full resolution (not a
/// preview mip), readable from the preload worker while the render
/// thread uploads/evicts. Android keeps this beside each texture
/// cache; iOS keeps one beside the Metal cache. Media textures count
/// as resident-full; eviction/prune remove the id only when no other
/// full-res copy (media or regular) remains.
final class ResidentFullTextureIndex {
    private let lock = NSLock()
    private var ids: Set<UUID> = []

    func isResidentFull(_ id: UUID) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return ids.contains(id)
    }

    /// Record an upload/upgrade: only non-preview uploads add.
    func noteUploaded(_ id: UUID, isPreviewMip: Bool) {
        guard !isPreviewMip else { return }
        lock.lock(); defer { lock.unlock() }
        ids.insert(id)
    }

    /// Media-frame replacement always counts as resident-full.
    func noteMediaResident(_ id: UUID) {
        lock.lock(); defer { lock.unlock() }
        ids.insert(id)
    }

    /// Regular-texture eviction: drop unless a media copy remains.
    func noteEvicted(_ id: UUID, mediaCopyRemains: Bool) {
        guard !mediaCopyRemains else { return }
        lock.lock(); defer { lock.unlock() }
        ids.remove(id)
    }

    /// Media prune: drop unless the regular copy is full-res
    /// (Android: `textures[id]?.isPreviewMip != false` removes).
    func noteMediaPruned(_ id: UUID, regularIsFullRes: Bool) {
        guard !regularIsFullRes else { return }
        lock.lock(); defer { lock.unlock() }
        ids.remove(id)
    }

    func clear() {
        lock.lock(); defer { lock.unlock() }
        ids.removeAll()
    }

    /// Test helper (Android markResidentFullForTest).
    func markResidentFullForTest(_ id: UUID, resident: Bool) {
        lock.lock(); defer { lock.unlock() }
        if resident { ids.insert(id) } else { ids.remove(id) }
    }
}

// MARK: - Worker preload queue (BackgroundFramePrepWorker delta)

/// Overlap-drop + bounded FIFO of newly queued preload ids.
/// `tryBegin` is the compare-and-set gate: a second submission
/// while a pass runs (or after shutdown) is dropped, never queued.
/// Results enqueue only while open and the preloader stays enabled;
/// the buffer evicts oldest past 128. Drain is FIFO, capped.
final class PredictivePreloadWorkerQueue {
    private let lock = NSLock()
    private var busy = false
    private var closed = false
    private var queued: [UUID] = []

    /// True when the caller may run a pass on the worker queue.
    func tryBegin() -> Bool {
        lock.lock(); defer { lock.unlock() }
        if closed || busy { return false }
        busy = true
        return true
    }

    /// Submission itself failed (executor rejected): release gate.
    func submissionFailed() { finish() }

    func finish() {
        lock.lock(); defer { lock.unlock() }
        busy = false
    }

    var isClosed: Bool {
        lock.lock(); defer { lock.unlock() }
        return closed
    }

    /// Buffer a finished pass's ids; no-op when closed/disabled.
    func enqueueResults(_ newIds: [UUID], preloaderEnabled: Bool) {
        lock.lock(); defer { lock.unlock() }
        guard !closed, preloaderEnabled else { return }
        for id in newIds {
            if queued.count >= PredictivePreloadOffload.maxQueuedPreloadIds {
                queued.removeFirst()
            }
            queued.append(id)
        }
    }

    func drain(maxCount: Int = PredictivePreloadOffload.maxQueuedPreloadIds) -> [UUID] {
        guard maxCount > 0 else { return [] }
        lock.lock(); defer { lock.unlock() }
        let count = min(maxCount, queued.count)
        let out = Array(queued.prefix(count))
        queued.removeFirst(count)
        return out
    }

    func clearQueued() {
        lock.lock(); defer { lock.unlock() }
        queued.removeAll()
    }

    /// invalidate() and shutdown() both clear buffered ids;
    /// shutdown also closes the gate permanently.
    func invalidate() { clearQueued() }

    func shutdown() {
        lock.lock(); defer { lock.unlock() }
        closed = true
        queued.removeAll()
    }
}

// MARK: - Renderer schedule / warm-queue policy

enum PredictivePreloadSchedulePolicy {
    /// Submit only when the budget allows, preloading is enabled,
    /// and 100 ms elapsed since the last submission. The timestamp
    /// updates on submission attempt (Android sets it before the
    /// worker call, so a dropped overlap still throttles).
    static func shouldSchedule(
        predictivePreloadsAllowed: Bool,
        enabled: Bool,
        nowNs: UInt64,
        lastScheduleNs: UInt64
    ) -> Bool {
        guard predictivePreloadsAllowed, enabled else { return false }
        return nowNs &- lastScheduleNs >= PredictivePreloadOffload.scheduleIntervalNs
    }

    /// Append drained ids to the warm ring, evicting oldest past cap.
    static func appendToWarmQueue(_ queue: inout [UUID], drained: [UUID], cap: Int) {
        for id in drained {
            if queue.count >= cap { queue.removeFirst() }
            queue.append(id)
        }
    }

    /// Spare warm budget: 2 minus streamer-warmed, floored at 0.
    static func maxWarm(streamerWarmed: Int) -> Int {
        max(PredictivePreloadOffload.maxWarmPerFrame - streamerWarmed, 0)
    }
}

// MARK: - Top-K cutoff (PredictiveTexturePreloader delta)

/// Upper-bound cutoff once `maxRequests` textures are queued, so
/// distant minimum-mip objects skip map/sort work. Exact Android
/// semantics: a new texture is rejected only when filled and its
/// score is strictly above the cutoff; equal scores pass. Merging
/// into an existing texture never updates the cutoff.
struct PredictiveTopKCutoff {
    let maxRequests: Int
    private var topScores: [Float]
    private(set) var filled = false
    private(set) var cutoffScore: Float = .infinity
    private var size = 0

    init(maxRequests: Int) {
        self.maxRequests = maxRequests
        self.topScores = [Float](repeating: 0, count: max(0, maxRequests))
    }

    func rejectsNewTexture(score: Float) -> Bool {
        filled && score > cutoffScore
    }

    /// World-object early-out: only minimum-mip (32) objects are
    /// skipped by score; larger targets still collect textures.
    func skipsWorldObject(score: Float, targetDim: Int, minPreloadMipDim: Int) -> Bool {
        filled && score > cutoffScore && targetDim == minPreloadMipDim
    }

    mutating func update(score: Float) {
        guard maxRequests > 0 else { return }
        if size < maxRequests {
            topScores[size] = score
            size += 1
            if size == maxRequests {
                cutoffScore = topScores.max() ?? .infinity
                filled = true
            }
        } else if score < cutoffScore {
            var replaced = false
            var maxVal: Float = -.infinity
            for i in 0 ..< maxRequests {
                if !replaced && topScores[i] == cutoffScore {
                    topScores[i] = score
                    replaced = true
                }
                if topScores[i] > maxVal { maxVal = topScores[i] }
            }
            cutoffScore = maxVal
        }
    }
}

// MARK: - Flat frustum planes (FrustumCuller delta)

/// 6 planes x 4 floats (nx, ny, nz, d); inside when
/// nx*x + ny*y + nz*z + d >= 0. Allocation-free sphere/AABB tests
/// over the flat array, replacing per-plane objects. Plane order
/// near, far, left, right, top, bottom (set-identical to before).
enum FlatFrustum {
    static let planeCount = 6
    static let floatCount = 24

    static func writePlane(
        into out: inout [Float], offset: Int,
        point: (Float, Float, Float), normal: (Float, Float, Float)
    ) {
        let len = sqrt(normal.0 * normal.0 + normal.1 * normal.1 + normal.2 * normal.2)
        let n: (Float, Float, Float) = len > 1e-6
            ? (normal.0 / len, normal.1 / len, normal.2 / len) : (1, 0, 0)
        out[offset] = n.0
        out[offset + 1] = n.1
        out[offset + 2] = n.2
        out[offset + 3] = -(n.0 * point.0 + n.1 * point.1 + n.2 * point.2)
    }

    static func intersectsSphere(
        planeData: [Float], cx: Float, cy: Float, cz: Float, radius: Float
    ) -> Bool {
        let negR = -max(0, radius)
        var i = 0
        while i < floatCount {
            if planeData[i] * cx + planeData[i + 1] * cy
                + planeData[i + 2] * cz + planeData[i + 3] < negR {
                return false
            }
            i += 4
        }
        return true
    }

    /// Positive p-vertex AABB test.
    static func intersectsAabb(
        planeData: [Float],
        minX: Float, minY: Float, minZ: Float,
        maxX: Float, maxY: Float, maxZ: Float
    ) -> Bool {
        var i = 0
        while i < floatCount {
            let nx = planeData[i], ny = planeData[i + 1], nz = planeData[i + 2]
            let px: Float = nx >= 0 ? maxX : minX
            let py: Float = ny >= 0 ? maxY : minY
            let pz: Float = nz >= 0 ? maxZ : minZ
            if nx * px + ny * py + nz * pz + planeData[i + 3] < 0 { return false }
            i += 4
        }
        return true
    }
}

// MARK: - Octree emit rule with exclude culler (SpatialOctree delta)

enum OctreeEmitPolicy {
    /// One entry's emit decision. Distance allows radius reach past
    /// max distance (maxDist + radius, no sqrt of maxDistSq). The
    /// include culler is skipped inside the near guard; the exclude
    /// culler (viewport frustum for preload queries) always applies
    /// and does not count as culled.
    static func shouldEmit(
        dx: Float, dy: Float, dz: Float, radius: Float,
        maxDistanceMeters: Float, nearGuardDistSq: Float,
        includeIntersects: Bool?, excludeIntersects: Bool?
    ) -> (emit: Bool, culled: Bool) {
        let d2 = dx * dx + dy * dy + dz * dz
        let maxDistSq = maxDistanceMeters * maxDistanceMeters
        if d2 > maxDistSq {
            let maxReach = maxDistanceMeters + radius
            if d2 > maxReach * maxReach { return (false, false) }
        }
        if let includeIntersects, d2 > nearGuardDistSq, !includeIntersects {
            return (false, true)
        }
        if let excludeIntersects, excludeIntersects {
            return (false, false)
        }
        return (true, false)
    }
}

// MARK: - Indexed query plan (no whole-scene snapshot)

/// The three spatial queries replacing scene.snapshot():
/// near-halo (unculled sphere, exclude viewport), outer frustum,
/// and optional look-ahead frustum — all excluding the viewport.
/// Avatars come from the avatar index; attachments from
/// bodyAttachmentsOf(owner), never a whole-scene attachment scan.
/// Dedupe order is near-halo, outer, look-ahead; outer/look-ahead
/// hits are guaranteed predictive, near-halo hits re-test.
enum IndexedPreloadQueryPlan {
    struct Query {
        let maxDistanceMeters: Float
        let hasIncludeCuller: Bool
        let excludesViewport: Bool
        let guaranteedPredictive: Bool
    }

    static func queries(
        nearHaloRadius: Float, outerFar: Float, hasLookAhead: Bool
    ) -> [Query] {
        var out = [
            Query(maxDistanceMeters: nearHaloRadius, hasIncludeCuller: false,
                  excludesViewport: true, guaranteedPredictive: false),
            Query(maxDistanceMeters: outerFar, hasIncludeCuller: true,
                  excludesViewport: true, guaranteedPredictive: true),
        ]
        if hasLookAhead {
            out.append(Query(maxDistanceMeters: outerFar, hasIncludeCuller: true,
                             excludesViewport: true, guaranteedPredictive: true))
        }
        return out
    }

    /// Merge query id lists in order, first occurrence wins. When
    /// look-ahead is inactive Android records only near-halo ids in
    /// the seen set (outer duplicates cannot occur from one query);
    /// the result is identical either way.
    static func dedupeInOrder(_ lists: [[Int64]]) -> [Int64] {
        var seen: Set<Int64> = []
        var out: [Int64] = []
        for list in lists {
            for id in list where seen.insert(id).inserted {
                out.append(id)
            }
        }
        return out
    }
}

// MARK: - Approach bonus gates

enum ApproachBonusPolicy {
    static func hasVelocity(speedMps: Float) -> Bool {
        speedMps >= PredictivePreloadOffload.approachVelocityGateMps
    }

    static func hasTurn(angularTurnDot: Float) -> Bool {
        angularTurnDot < PredictivePreloadOffload.approachTurnGateDot
    }

    /// Bonus is 0 with neither gate; velocity dot x18, turn dot x22,
    /// each clamped at 0 (Android verbatim weights).
    static func bonus(
        speedMps: Float, angularTurnDot: Float,
        velocityDot: Float, turnDot: Float
    ) -> Float {
        var bonus: Float = 0
        if hasVelocity(speedMps: speedMps) { bonus += max(0, velocityDot) * 18 }
        if hasTurn(angularTurnDot: angularTurnDot) { bonus += max(0, turnDot) * 22 }
        return bonus
    }
}

// MARK: - Thread-safe preloader state gate

/// Lock-guarded enabled/telemetry/throttle state so tick() may run
/// on the worker while the UI toggles enabled. Android locks only
/// state mutation (motion update, telemetry, reset, enabled copy);
/// planning and requestMip run outside the lock, and the queued
/// total accumulates after the pass, not per request.
final class PredictivePreloaderStateGate {
    private let lock = NSLock()
    private var enabledStorage = true
    private var lastPassMs: Int64 = 0
    private(set) var totalMipsQueued: Int64 = 0

    var enabled: Bool {
        get { lock.lock(); defer { lock.unlock() }; return enabledStorage }
        set { lock.lock(); defer { lock.unlock() }; enabledStorage = newValue }
    }

    /// Throttle decision + lastPass stamp, atomically. Significant
    /// move halves the interval; first pass (lastPass 0) never
    /// throttles. Returns true when the pass may proceed.
    func tryBeginPass(nowMs: Int64, minIntervalMs: Int64, significantMove: Bool) -> Bool {
        lock.lock(); defer { lock.unlock() }
        let effective = significantMove ? minIntervalMs / 2 : minIntervalMs
        if lastPassMs != 0 && nowMs - lastPassMs < effective { return false }
        lastPassMs = nowMs
        return true
    }

    static func isSignificantMove(speedMps: Float, angularTurnDot: Float) -> Bool {
        speedMps >= PredictivePreloadOffload.significantSpeedMps
            || angularTurnDot < PredictivePreloadOffload.significantTurnDot
    }

    func noteQueued(_ count: Int) {
        lock.lock(); defer { lock.unlock() }
        totalMipsQueued += Int64(count)
    }

    /// resetMotion also clears the throttle stamp.
    func resetMotion() {
        lock.lock(); defer { lock.unlock() }
        lastPassMs = 0
    }
}

// MARK: - Reactive preloading policy (mirror cycle 899)

// Android ReactivePreloadingPolicy (48767410, in
// 561982c6..e722bacb) centralised the effective
// predictive-preloading decision: saved preference
// AND not CONSTRAINED tier AND not effective battery
// saver AND not thermal protection AND not cellular
// data saver, without mutating the saved preference,
// plus the avatar-prefetch cap (constrained 8,
// default 24). iOS gated only on Data Saver
// (RenderingSettingsStore.effectivePredictive-
// PreloadingEnabled) and had no constrained cap.
// This seam is the iOS translation: plain Bool
// inputs the caller maps from its own tier/power/
// thermal/data-saver state (no tier type invented
// here), single-window lifecycle unchanged. Caller
// wiring in RenderingSettingsStore / prefetch timer
// still owed, disclosed; seam only, no caller claimed.
enum ReactivePreloadingPolicy {
    /// Android CONSTRAINED_PREFETCH_MAX_AVATARS.
    private static let constrainedPrefetchMaxAvatars = 8

    static func effectivePredictivePreloading(
        savedEnabled: Bool,
        isConstrainedTier: Bool,
        effectiveBatterySaver: Bool,
        thermalProtectionActive: Bool,
        dataSaverSuspends: Bool
    ) -> Bool {
        savedEnabled
            && !isConstrainedTier
            && !effectiveBatterySaver
            && !thermalProtectionActive
            && !dataSaverSuspends
    }

    static func avatarPrefetchMaxAvatars(
        isConstrainedTier: Bool
    ) -> Int {
        isConstrainedTier
            ? constrainedPrefetchMaxAvatars
            : BackgroundAssetCacheEngine.defaultPrefetchMaxAvatars
    }
}
