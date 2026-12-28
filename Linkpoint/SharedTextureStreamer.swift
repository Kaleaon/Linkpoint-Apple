// Linkpoint for iOS — shared texture streamer (mirror cycle 185).
//
// The Swift mirror of Android trunk `SharedTextureStreamer.kt`
// (commit c6c98df0, ancestor of remote head 12562dbd) — the pipeline
// remainder after cycle 181 mirrored the aurora/god-rays half.
//
// Coordinates asynchronous background texture decoding, off-thread
// pixel buffer preparation, and priority-based pre-fetching for
// `SharedRenderResourcePool`. Strictly orders visible viewport
// textures (self avatar -> other avatars/HUDs -> near world ->
// distant world) ahead of outer-frustum predictive pre-fetches
// (preview mips), and stages decoded entries into a priority
// ready-for-GPU queue so the Metal uploader draws visible textures
// before the frame's draw calls.
//
// iOS parameters (translation, never an Android copy):
// - Android's `TextureFetcher` (base `core/image`, J2K decode +
//   HTTP fetch) has NO iOS equivalent yet: no J2K decoder, no
//   capability-asset texture fetch on iOS. The streamer therefore
//   depends on the `TextureFetchSource` protocol below — the surface
//   the asset-fetch leg provides. The streamer itself never fetches
//   bytes; it orders, dispatches, stages, and counts. Do not fake a
//   fetcher here: until one exists, `pumpAsyncStreams` dispatches
//   into a source that reports "not started" and the tracks stay
//   QUEUED (recorded as pending, never as streamed).
// - Android's single-thread `ExecutorService` becomes one serial
//   `DispatchQueue` ("linkpoint.texture-stream", user-initiated
//   QoS). iOS background limits apply: when the app backgrounds,
//   the queue suspends with the process — streaming pauses, it
//   does not hold a background task. The renderer leg must drain
//   `readyForGpu` from the main thread before presenting.
// - Android's `ByteBuffer` top-down slab is `Data` here (see
//   `TexturePixelPacking.topDownLevel0`); `Data` is copy-on-write,
//   so staged slabs need no cursor discipline.
// - Threading: track state is `NSLock`-guarded; the two priority
//   queues carry their own locks; decode completion funnels back
//   through the serial worker queue so pool writes serialize.
//
// HONEST LINES:
// - No Xcode compile on this VM — Apple proof pending. Verified by
//   `vectors.py` swift_balance only, plus the XCTest goldens in
//   `AdaptiveOptimizationPipelineTests` (priority dispatch order,
//   visible-before-prefetch GPU drain — same vectors as Android's
//   `SharedRenderResourcePoolTest`, against a test fetch source
//   that decodes synchronously; the real J2K fetch source is
//   pending).
// - The async J2K decode path is unproven on iOS: no decoder, no
//   live fetch. What this file proves is ordering, staging, and
//   budgeting — the decode itself is the fetch source's job.

import Foundation

/// Lifecycle state of a texture managed by
/// `SharedTextureStreamer` (Android `TextureStreamState`).
enum TextureStreamState: Equatable {
    case queued
    case streaming
    case pooledPreview
    case pooledFull
    case failed
}

/// Snapshot of async streaming & priority pre-fetch activity.
struct SharedTextureStreamerStats {
    let queuedCount: Int
    let activeCount: Int
    let readyForGpuCount: Int
    let readyForGpuBytes: Int64
    let asyncStreamsCompleted: Int64
    let asyncPrefetchesCompleted: Int64
    let failedStreams: Int64
}

/// The texture fetch surface the streamer dispatches into
/// (Android `TextureFetcher`, subset used by the streamer).
/// PENDING: no iOS implementation exists yet. A conforming source
/// decodes J2K (or serves the memory cache) and reports readiness
/// through the callbacks; returning false from an `observe*` call
/// means "could not start" and the track stays QUEUED.
protocol TextureFetchSource: AnyObject {
    /// Maximum decode dimension this source serves.
    var maxDimension: Int { get }
    /// A finished full decode already in memory, if any.
    func peek(id: UUID) -> PooledTextureData?
    /// A finished preview mip already in memory, if any.
    func peekMip(id: UUID) -> PooledTextureData?
    /// True when any decode (full or mip) is already cached.
    func hasAny(id: UUID) -> Bool
    func release(id: UUID)
    func releaseMip(id: UUID)
    /// Start an async full decode; false when it could not start.
    @discardableResult
    func observeFullAsync(
        id: UUID,
        targetMaxDimension: Int,
        highPriority: Bool,
        onReady: @escaping (PooledTextureData) -> Void,
        onFailed: @escaping () -> Void
    ) -> Bool
    /// Start an async preview-mip decode; false when it could not start.
    @discardableResult
    func observeMipAsync(
        id: UUID,
        targetMaxDimension: Int,
        onReady: @escaping (PooledTextureData) -> Void,
        onFailed: @escaping () -> Void
    ) -> Bool
}

/// Asynchronous texture streaming & priority pre-fetch coordinator
/// for `SharedRenderResourcePool` (Android
/// `SharedTextureStreamer`, verbatim ordering rules).
final class SharedTextureStreamer {
    static let defaultMaxDispatches = 16
    static let defaultMaxConcurrentPrefetchActive = 6

    private final class StreamTrack {
        let id: UUID
        var priorityTier: Int
        var distanceSq: Float
        var targetMaxDimension: Int
        var highPriority: Bool
        var prepareTopDownSlab: Bool
        var isPrefetchOnly: Bool
        var status: TextureStreamState
        var activeDispatchedDim: Int = 0

        init(
            id: UUID, priorityTier: Int, distanceSq: Float,
            targetMaxDimension: Int, highPriority: Bool,
            prepareTopDownSlab: Bool, isPrefetchOnly: Bool,
            status: TextureStreamState
        ) {
            self.id = id
            self.priorityTier = priorityTier
            self.distanceSq = distanceSq
            self.targetMaxDimension = targetMaxDimension
            self.highPriority = highPriority
            self.prepareTopDownSlab = prepareTopDownSlab
            self.isPrefetchOnly = isPrefetchOnly
            self.status = status
        }
    }

    /// The pool owns this streamer; the pool always outlives it.
    private unowned let pool: SharedRenderResourcePool
    private let workerQueue = DispatchQueue(
        label: "linkpoint.texture-stream", qos: .userInitiated
    )
    private var closed = false

    private let stateLock = NSLock()
    private let pendingQueue = PriorityTextureLoadQueue()
    private let readyForGpuQueue = PriorityTextureLoadQueue()
    private var tracks: [UUID: StreamTrack] = [:]
    private var activeIds = Set<UUID>()
    private var readyForGpuEntryBytes: [UUID: Int64] = [:]
    private var _readyForGpuBytes: Int64 = 0
    private var _maxReadyForGpuBytes: Int64 = UploadedCpuEvictionPolicy.defaultMaxReadyForGpuBytes

    private var completedStreams: Int64 = 0
    private var completedPrefetches: Int64 = 0
    private var failedCount: Int64 = 0

    /// Maximum cumulative bytes allowed in the ready-for-GPU upload queue.
    var maxReadyForGpuBytes: Int64 {
        get {
            stateLock.lock(); defer { stateLock.unlock() }
            return _maxReadyForGpuBytes
        }
        set {
            stateLock.lock(); defer { stateLock.unlock() }
            _maxReadyForGpuBytes = newValue
        }
    }

    /// Current cumulative tracked bytes queued for GPU upload.
    var readyForGpuBytes: Int64 {
        stateLock.lock(); defer { stateLock.unlock() }
        return _readyForGpuBytes
    }

    /// Called on the worker queue when a texture lands in the pool.
    var onTexturePooled: ((UUID, SharedTextureEntry) -> Void)?

    init(pool: SharedRenderResourcePool) {
        self.pool = pool
    }

    func streamState(id: UUID) -> TextureStreamState? {
        if TextureFetcherNullIdPolicy
            .isNonFetchableTextureId(id) { return nil }
        stateLock.lock(); defer { stateLock.unlock() }
        return tracks[id]?.status
    }

    /// Request a texture stream for a visible (or soon-to-be-drawn)
    /// object. Returns an already-pooled entry immediately if
    /// present (which may be a lower-resolution preview mip while a
    /// higher-resolution decode continues asynchronously).
    @discardableResult
    func requestStreamAsync(
        fetcher: TextureFetchSource,
        id: UUID,
        priorityTier: Int,
        distanceSq: Float,
        targetMaxDimension: Int? = nil,
        highPriority: Bool? = nil,
        prepareTopDownSlab: Bool = false,
        enqueueGpuUploadIfPooled: Bool = false
    ) -> SharedTextureEntry? {
        // Android TextureFetcher null-UUID fail-closed
        // (3ca3c75c) + BoM sentinel (a59b5124, s1894):
        // no pool/fetcher/track/queue touch.
        if TextureFetcherNullIdPolicy
            .isNonFetchableTextureId(id) { return nil }
        let safeTarget = clampTarget(
            targetMaxDimension ?? fetcher.maxDimension,
            fetcher: fetcher
        )
        let safeDistSq: Float =
            distanceSq.isFinite && distanceSq >= 0 ? distanceSq : 0
        let high = highPriority
            ?? (priorityTier <= TexturePriorityTier.otherAvatarOrHud)

        var currentPooled = pool.peekTexture(id: id)
        if let pooled = currentPooled,
           !pooled.data.isPreviewMip
           && pooled.data.targetMaxDimension >= safeTarget {
            if prepareTopDownSlab && pooled.metalTopDownLevel0 == nil {
                scheduleTopDownPreparation(id: id, data: pooled.data)
            }
            if enqueueGpuUploadIfPooled {
                enqueueReadyForGpuBounded(
                    id: id, priorityTier: priorityTier,
                    distanceSq: safeDistSq,
                    targetMaxDimension: pooled.data.targetMaxDimension,
                    highPriority: high,
                    entryBytes: pooled.totalBytes
                )
            }
            setStatus(id: id, status: .pooledFull)
            return pool.getTexture(id: id)
        }

        // Non-blocking check if the fetcher already finished
        // decoding in memory.
        if let alreadyFull = fetcher.peek(id: id),
           !alreadyFull.isPreviewMip
           && alreadyFull.targetMaxDimension >= safeTarget {
            let topDown = prepareTopDownSlab
                ? Self.makeTopDownLevel0(alreadyFull) : nil
            let stored = pool.putTexture(
                id: id, data: alreadyFull, metalTopDownLevel0: topDown
            )
            if pool.peekTexture(id: id)?.data == alreadyFull {
                fetcher.release(id: id)
            }
            setStatus(id: id, status: .pooledFull)
            if enqueueGpuUploadIfPooled {
                enqueueReadyForGpuBounded(
                    id: id, priorityTier: priorityTier,
                    distanceSq: safeDistSq,
                    targetMaxDimension: alreadyFull.targetMaxDimension,
                    highPriority: high,
                    entryBytes: stored.totalBytes
                )
            }
            incrementCompletedStreams()
            return stored
        }

        if let existingPooled = currentPooled, enqueueGpuUploadIfPooled {
            enqueueReadyForGpuBounded(
                id: id, priorityTier: priorityTier,
                distanceSq: safeDistSq,
                targetMaxDimension: existingPooled.data.targetMaxDimension,
                highPriority: high,
                entryBytes: existingPooled.totalBytes
            )
        } else if currentPooled == nil,
                  let mip = fetcher.peekMip(id: id) {
            let mipTopDown = prepareTopDownSlab
                ? Self.makeTopDownLevel0(mip) : nil
            let storedMip = pool.putTexture(
                id: id, data: mip, metalTopDownLevel0: mipTopDown
            )
            if pool.peekTexture(id: id)?.data == mip {
                fetcher.releaseMip(id: id)
            }
            if enqueueGpuUploadIfPooled {
                enqueueReadyForGpuBounded(
                    id: id, priorityTier: priorityTier,
                    distanceSq: safeDistSq,
                    targetMaxDimension: mip.targetMaxDimension,
                    highPriority: high,
                    entryBytes: storedMip.totalBytes
                )
            }
            currentPooled = storedMip
        }

        stateLock.lock()
        if let existingTrack = tracks[id] {
            if existingTrack.status == .failed {
                stateLock.unlock()
                return currentPooled
            }
            let upgradedNeed = safeTarget > existingTrack.targetMaxDimension
                || priorityTier < existingTrack.priorityTier
                || existingTrack.isPrefetchOnly
            existingTrack.priorityTier = min(
                existingTrack.priorityTier, priorityTier
            )
            existingTrack.distanceSq = min(
                existingTrack.distanceSq, safeDistSq
            )
            existingTrack.targetMaxDimension = max(
                existingTrack.targetMaxDimension, safeTarget
            )
            existingTrack.highPriority =
                existingTrack.highPriority || high
            existingTrack.prepareTopDownSlab =
                existingTrack.prepareTopDownSlab || prepareTopDownSlab
            existingTrack.isPrefetchOnly = false
            if !upgradedNeed && existingTrack.status == .streaming
                && existingTrack.activeDispatchedDim >= safeTarget {
                stateLock.unlock()
                return currentPooled
            }
            if existingTrack.status == .streaming
                && existingTrack.activeDispatchedDim
                >= existingTrack.targetMaxDimension {
                stateLock.unlock()
                return currentPooled
            }
            existingTrack.status = .queued
        } else {
            tracks[id] = StreamTrack(
                id: id, priorityTier: priorityTier,
                distanceSq: safeDistSq, targetMaxDimension: safeTarget,
                highPriority: high, prepareTopDownSlab: prepareTopDownSlab,
                isPrefetchOnly: false,
                status: currentPooled?.data.isPreviewMip == true
                    ? .pooledPreview : .queued
            )
        }
        stateLock.unlock()
        pendingQueue.enqueue(
            id: id, priorityTier: priorityTier, distanceSq: safeDistSq,
            targetMaxDimension: safeTarget, highPriority: high
        )
        return currentPooled
    }

    /// Enqueue a lower-priority predictive mip pre-fetch for an
    /// object approaching the viewport. Returns true if newly
    /// queued (never duplicates active/pooled entries or preempts
    /// visible textures).
    @discardableResult
    func prefetchMipAsync(
        fetcher: TextureFetchSource,
        id: UUID,
        targetMaxDimension: Int = TextureDistancePolicy.defaultPreloadMipDimension,
        priorityScore: Float = 0,
        prepareTopDownSlab: Bool = false
    ) -> Bool {
        if TextureFetcherNullIdPolicy
            .isNonFetchableTextureId(id) { return false }
        if pool.peekTexture(id: id) != nil { return false }
        stateLock.lock()
        if tracks[id] != nil {
            stateLock.unlock()
            return false
        }
        stateLock.unlock()
        if fetcher.hasAny(id: id) { return false }
        let safeTarget = clampTarget(targetMaxDimension, fetcher: fetcher)
        let safeScore: Float =
            priorityScore.isFinite && priorityScore >= 0
                ? priorityScore : 0
        stateLock.lock()
        tracks[id] = StreamTrack(
            id: id, priorityTier: TexturePriorityTier.previewMip,
            distanceSq: safeScore, targetMaxDimension: safeTarget,
            highPriority: false, prepareTopDownSlab: prepareTopDownSlab,
            isPrefetchOnly: true, status: .queued
        )
        stateLock.unlock()
        pendingQueue.enqueue(
            id: id, priorityTier: TexturePriorityTier.previewMip,
            distanceSq: safeScore, targetMaxDimension: safeTarget,
            highPriority: false
        )
        return true
    }

    /// Dispatch queued async texture decodes in strict priority
    /// order. Visible requirements (tier <= world distant) always
    /// dispatch ahead of predictive pre-fetches; outer-frustum
    /// pre-fetches pause when `maxConcurrentPrefetchActive`
    /// streams are already in flight so viewport textures never
    /// contend with background preloads.
    @discardableResult
    func pumpAsyncStreams(
        fetcher: TextureFetchSource,
        maxDispatches: Int = defaultMaxDispatches,
        maxConcurrentPrefetchActive: Int = defaultMaxConcurrentPrefetchActive,
        prepareTopDownSlab: Bool = false
    ) -> Int {
        guard maxDispatches > 0 else { return 0 }
        var dispatched = 0
        while dispatched < maxDispatches {
            if UploadedCpuEvictionPolicy.dispatchBlocked(
                readyBytes: readyForGpuBytes,
                maxReady: maxReadyForGpuBytes
            ) {
                break
            }
            guard let req = pendingQueue.pollNext() else { break }
            // Mirror cycle 1023 (Android 45efb21d): a
            // legacy sentinel request queued before the
            // request/prefetch guards is dropped here -
            // no fetcher dispatch, no streaming status,
            // no dispatch-budget spend.
            if TextureFetcherNullIdPolicy
                .isNonFetchableTextureId(req.id) {
                stateLock.lock()
                tracks.removeValue(forKey: req.id)
                activeIds.remove(req.id)
                stateLock.unlock()
                continue
            }
            let isPrefetchTier =
                req.priorityTier >= TexturePriorityTier.previewMip
            if isPrefetchTier && activeCount() >= maxConcurrentPrefetchActive {
                pendingQueue.enqueue(
                    id: req.id, priorityTier: req.priorityTier,
                    distanceSq: req.distanceSq,
                    targetMaxDimension: req.targetMaxDimension,
                    highPriority: req.highPriority
                )
                break
            }
            let track = track(for: req.id)
            let wantTopDown = prepareTopDownSlab
                || (track?.prepareTopDownSlab == true)
            let pooled = pool.peekTexture(id: req.id)
            if let pooled = pooled, !pooled.data.isPreviewMip
                && pooled.data.targetMaxDimension >= req.targetMaxDimension {
                setStatus(id: req.id, status: .pooledFull)
                if wantTopDown && pooled.metalTopDownLevel0 == nil {
                    scheduleTopDownPreparation(id: req.id, data: pooled.data)
                }
                enqueueReadyForGpuBounded(
                    id: req.id, priorityTier: req.priorityTier,
                    distanceSq: req.distanceSq,
                    targetMaxDimension: pooled.data.targetMaxDimension,
                    highPriority: req.highPriority,
                    entryBytes: pooled.totalBytes
                )
                continue
            }
            if isPrefetchTier && pooled != nil {
                setStatus(
                    id: req.id,
                    status: pooled!.data.isPreviewMip
                        ? .pooledPreview : .pooledFull
                )
                continue
            }
            if let track = track,
               track.status == .streaming
               && track.activeDispatchedDim >= req.targetMaxDimension {
                continue
            }

            if let track = track {
                stateLock.lock()
                track.status = .streaming
                track.activeDispatchedDim = req.targetMaxDimension
                track.prepareTopDownSlab = wantTopDown
                stateLock.unlock()
            }
            addActive(id: req.id)

            let started: Bool
            if isPrefetchTier {
                started = fetcher.observeMipAsync(
                    id: req.id, targetMaxDimension: req.targetMaxDimension,
                    onReady: { [weak self] decoded in
                        self?.onDecodedReady(
                            fetcher: fetcher, req: req, decoded: decoded,
                            wantTopDown: wantTopDown, isPrefetch: true
                        )
                    },
                    onFailed: { [weak self] in
                        self?.onStreamFailed(id: req.id)
                    }
                )
            } else {
                if req.highPriority && pooled == nil
                    && !fetcher.hasAny(id: req.id) {
                    _ = fetcher.observeMipAsync(
                        id: req.id,
                        targetMaxDimension: min(
                            TextureDistancePolicy.avatarPreloadMipDimension,
                            req.targetMaxDimension
                        ),
                        onReady: { [weak self] mipDecoded in
                            self?.onDecodedReady(
                                fetcher: fetcher, req: req,
                                decoded: mipDecoded, wantTopDown: wantTopDown,
                                isPrefetch: false
                            )
                        },
                        onFailed: {}
                    )
                }
                started = fetcher.observeFullAsync(
                    id: req.id, targetMaxDimension: req.targetMaxDimension,
                    highPriority: req.highPriority,
                    onReady: { [weak self] decoded in
                        self?.onDecodedReady(
                            fetcher: fetcher, req: req, decoded: decoded,
                            wantTopDown: wantTopDown, isPrefetch: false
                        )
                    },
                    onFailed: { [weak self] in
                        self?.onStreamFailed(id: req.id)
                    }
                )
            }
            if started {
                dispatched += 1
            } else {
                removeActive(id: req.id)
                setStatus(id: req.id, status: .queued)
            }
        }
        return dispatched
    }

    /// Promote an already-pooled texture into the GPU upload queue
    /// if present in RAM.
    @discardableResult
    func enqueueReadyForGpuIfPooled(
        id: UUID, priorityTier: Int, distanceSq: Float,
        highPriority: Bool? = nil
    ) -> Bool {
        // Android a59b5124: never queue a BoM/null id
        // for GPU upload, even if a legacy entry pooled.
        if TextureFetcherNullIdPolicy
            .isNonFetchableTextureId(id) { return false }
        guard let entry = pool.peekTexture(id: id) else { return false }
        enqueueReadyForGpuBounded(
            id: id, priorityTier: priorityTier, distanceSq: distanceSq,
            targetMaxDimension: entry.data.targetMaxDimension,
            highPriority: highPriority
                ?? (priorityTier <= TexturePriorityTier.otherAvatarOrHud),
            entryBytes: entry.totalBytes
        )
        return true
    }

    /// Enqueue a decoded texture for GPU upload while keeping cumulative
    /// ready-for-GPU bytes bounded by `maxReadyForGpuBytes`. Lowest-priority
    /// unread entries (excluding `id`) are evicted from the queue and pool.
    func enqueueReadyForGpuBounded(
        id: UUID,
        priorityTier: Int,
        distanceSq: Float,
        targetMaxDimension: Int,
        highPriority: Bool,
        entryBytes: Int64
    ) {
        // Mirror cycle 1020 (Android a471e4b1): the
        // coordinator ready/failed-event and residency
        // paths refuse BoM sentinel ids; iOS has no
        // cache-coordinator type, so its ready-for-GPU
        // queue entry refuses null/BoM here, covering
        // completion-path and requeue callers alike.
        // Media textures are not keyed through this
        // queue, so no media exception is needed.
        if TextureFetcherNullIdPolicy
            .isNonFetchableTextureId(id) { return }
        readyForGpuQueue.enqueue(
            id: id,
            priorityTier: priorityTier,
            distanceSq: distanceSq,
            targetMaxDimension: targetMaxDimension,
            highPriority: highPriority
        )
        var evictedIds: [UUID] = []
        stateLock.lock()
        let safeBytes = max(entryBytes, 0)
        let prevBytes = readyForGpuEntryBytes[id] ?? 0
        readyForGpuEntryBytes[id] = safeBytes
        _readyForGpuBytes = max(_readyForGpuBytes - prevBytes + safeBytes, 0)
        let cap = UploadedCpuEvictionPolicy.coercedCap(_maxReadyForGpuBytes)
        while _readyForGpuBytes > cap {
            guard let victim = readyForGpuQueue.pollLowestPriority(excludeId: id) else {
                break
            }
            let victimBytes = readyForGpuEntryBytes.removeValue(forKey: victim.id) ?? 0
            _readyForGpuBytes = UploadedCpuEvictionPolicy.clampedSubtract(
                _readyForGpuBytes, victimBytes
            )
            if !activeIds.contains(victim.id) {
                tracks.removeValue(forKey: victim.id)
            }
            evictedIds.append(victim.id)
        }
        stateLock.unlock()
        for victimId in evictedIds {
            _ = pool.evictUnpinnedTexture(id: victimId)
        }
    }

    /// Whether decoded textures should stay pooled across GPU upload.
    var shouldRetainCpuCopyOnUpload: Bool {
        UploadedCpuEvictionPolicy.shouldPoolOnUpload(
            pinned: pool.isRetainForReuploadPinned
        )
    }

    /// Evaluates a bounded ready-queue step through `UploadedCpuEvictionPolicy.enqueueReadyBounded`.
    static func simulateBoundedReadyEnqueue(
        queue: [UploadedCpuEvictionPolicy.ReadyRequest],
        trackedBytes: Int64,
        newRequest: UploadedCpuEvictionPolicy.ReadyRequest,
        maxReadyForGpuBytes: Int64
    ) -> (queue: [UploadedCpuEvictionPolicy.ReadyRequest], trackedBytes: Int64, evicted: [UploadedCpuEvictionPolicy.ReadyRequest]) {
        UploadedCpuEvictionPolicy.enqueueReadyBounded(
            queue: queue,
            trackedBytes: trackedBytes,
            newRequest: newRequest,
            maxReadyForGpuBytes: maxReadyForGpuBytes
        )
    }

    /// Notify the streamer that a texture's CPU copy was consumed after GPU
    /// upload so its queue/byte accounting and inactive track are cleaned up.
    func onTextureConsumed(id: UUID) {
        _ = readyForGpuQueue.remove(id: id)
        stateLock.lock()
        if let tracked = readyForGpuEntryBytes.removeValue(forKey: id) {
            _readyForGpuBytes = UploadedCpuEvictionPolicy.clampedSubtract(
                _readyForGpuBytes, tracked
            )
        }
        if !activeIds.contains(id) {
            tracks.removeValue(forKey: id)
        }
        stateLock.unlock()
    }

    /// Drain decoded pooled textures waiting for GPU upload in
    /// strict (priorityTier, distanceSq) order within the caller's
    /// budget. The consumer runs outside locks on the Metal thread.
    @discardableResult
    func drainReadyForGpu(
        maxItems: Int,
        maxPriorityTier: Int = TexturePriorityTier.previewMip,
        shouldContinue: () -> Bool,
        consumer: (PriorityTextureLoadQueue.Request, SharedTextureEntry) -> Bool
    ) -> Int {
        guard maxItems > 0 else { return 0 }
        var uploaded = 0
        while uploaded < maxItems && shouldContinue() {
            guard let req = pollNextReadyForGpu(
                maxPriorityTier: maxPriorityTier
            ) else { break }
            guard let entry = pool.peekTexture(id: req.id) else { continue }
            uploaded += 1
            if !consumer(req, entry) { break }
        }
        return uploaded
    }

    func pollNextReadyForGpu(
        maxPriorityTier: Int = TexturePriorityTier.previewMip
    ) -> PriorityTextureLoadQueue.Request? {
        // Mirror cycle 1023 (Android 45efb21d): poll
        // drops legacy sentinel requests (untracking
        // their ready bytes) instead of handing them
        // to the GPU upload consumer.
        while true {
            guard let req = readyForGpuQueue.pollNext(
                maxPriorityTier: maxPriorityTier
            ) else { return nil }
            stateLock.lock()
            if let tracked = readyForGpuEntryBytes
                .removeValue(forKey: req.id) {
                _readyForGpuBytes = UploadedCpuEvictionPolicy
                    .clampedSubtract(_readyForGpuBytes, tracked)
            }
            stateLock.unlock()
            if !TextureFetcherNullIdPolicy
                .isNonFetchableTextureId(req.id) {
                return req
            }
        }
    }

    func requeueReadyForGpu(_ req: PriorityTextureLoadQueue.Request) {
        if TextureFetcherNullIdPolicy
            .isNonFetchableTextureId(req.id) { return }
        let entryBytes = pool.peekTexture(id: req.id)?.totalBytes ?? 0
        enqueueReadyForGpuBounded(
            id: req.id, priorityTier: req.priorityTier,
            distanceSq: req.distanceSq,
            targetMaxDimension: req.targetMaxDimension,
            highPriority: req.highPriority,
            entryBytes: entryBytes
        )
    }

    func isVisibleTrack(id: UUID) -> Bool {
        // Mirror cycle 1020: a legacy BoM/null track
        // never reports as a live visible residency.
        if TextureFetcherNullIdPolicy
            .isNonFetchableTextureId(id) { return false }
        stateLock.lock(); defer { stateLock.unlock() }
        return tracks[id].map { !$0.isPrefetchOnly } ?? false
    }

    func peekReadyEntry(id: UUID) -> SharedTextureEntry? {
        pool.peekTexture(id: id)
    }

    func evictTracks(_ ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        pendingQueue.remove(ids: ids)
        readyForGpuQueue.remove(ids: ids)
        stateLock.lock()
        for id in ids {
            tracks.removeValue(forKey: id)
            activeIds.remove(id)
            if let tracked = readyForGpuEntryBytes.removeValue(forKey: id) {
                _readyForGpuBytes = UploadedCpuEvictionPolicy.clampedSubtract(
                    _readyForGpuBytes, tracked
                )
            }
        }
        stateLock.unlock()
    }

    func clear() {
        pendingQueue.clear()
        readyForGpuQueue.clear()
        stateLock.lock()
        tracks.removeAll()
        activeIds.removeAll()
        readyForGpuEntryBytes.removeAll()
        _readyForGpuBytes = 0
        stateLock.unlock()
    }

    func shutdown() {
        stateLock.lock()
        closed = true
        stateLock.unlock()
        clear()
    }

    func stats() -> SharedTextureStreamerStats {
        SharedTextureStreamerStats(
            queuedCount: pendingQueue.pendingCount,
            activeCount: activeCount(),
            readyForGpuCount: readyForGpuQueue.pendingCount,
            readyForGpuBytes: readyForGpuBytes,
            asyncStreamsCompleted: completedStreamsCount(),
            asyncPrefetchesCompleted: completedPrefetchesCount(),
            failedStreams: failedStreamsCount()
        )
    }

    // MARK: - Private

    private func onDecodedReady(
        fetcher: TextureFetchSource,
        req: PriorityTextureLoadQueue.Request,
        decoded: PooledTextureData,
        wantTopDown: Bool,
        isPrefetch: Bool
    ) {
        // Mirror cycle 1023 (Android 45efb21d): a
        // sentinel completion never pools, releases,
        // counts, queues, or fires onTexturePooled.
        if TextureFetcherNullIdPolicy
            .isNonFetchableTextureId(req.id) { return }
        submitOffThread { [weak self] in
            guard let self = self else { return }
            let topDown = wantTopDown ? Self.makeTopDownLevel0(decoded) : nil
            let stored = self.pool.putTexture(
                id: req.id, data: decoded, metalTopDownLevel0: topDown
            )
            if self.pool.peekTexture(id: req.id)?.data == decoded {
                if decoded.isPreviewMip {
                    fetcher.releaseMip(id: req.id)
                } else {
                    fetcher.release(id: req.id)
                }
            }
            self.stateLock.lock()
            if let t = self.tracks[req.id] {
                let latestFull = !stored.data.isPreviewMip
                t.status = latestFull ? .pooledFull : .pooledPreview
                if !decoded.isPreviewMip {
                    self.activeIds.remove(req.id)
                }
            } else if !decoded.isPreviewMip {
                self.activeIds.remove(req.id)
            }
            if isPrefetch {
                self.activeIds.remove(req.id)
                self.completedPrefetches += 1
            } else {
                self.completedStreams += 1
            }
            let currentTrack = self.tracks[req.id]
            let effectiveTier = currentTrack?.priorityTier ?? req.priorityTier
            let effectiveDistSq = currentTrack?.distanceSq ?? req.distanceSq
            let effectiveHighPrio = currentTrack?.highPriority ?? req.highPriority
            self.stateLock.unlock()
            self.enqueueReadyForGpuBounded(
                id: req.id, priorityTier: effectiveTier,
                distanceSq: effectiveDistSq,
                targetMaxDimension: decoded.targetMaxDimension,
                highPriority: effectiveHighPrio,
                entryBytes: stored.totalBytes
            )
            self.onTexturePooled?(req.id, stored)
        }
    }

    private func onStreamFailed(id: UUID) {
        // Mirror cycle 1023 (Android 45efb21d).
        if TextureFetcherNullIdPolicy
            .isNonFetchableTextureId(id) { return }
        stateLock.lock()
        activeIds.remove(id)
        tracks[id]?.status = .failed
        failedCount += 1
        stateLock.unlock()
    }

    private func scheduleTopDownPreparation(
        id: UUID, data: PooledTextureData
    ) {
        submitOffThread { [weak self] in
            guard let self = self else { return }
            guard let existing = self.pool.peekTexture(id: id) else { return }
            guard existing.data == data else { return }
            guard existing.metalTopDownLevel0 == nil else { return }
            guard let slab = Self.makeTopDownLevel0(data) else { return }
            self.pool.attachMetalTopDownLevel0(
                id: id, expectedData: data, slab: slab
            )
        }
    }

    private func submitOffThread(_ task: @escaping () -> Void) {
        stateLock.lock()
        let isClosed = closed
        stateLock.unlock()
        if isClosed {
            task()
        } else {
            workerQueue.async(execute: task)
        }
    }

    private static func makeTopDownLevel0(
        _ data: PooledTextureData
    ) -> Data? {
        guard let base = data.levels.first else { return nil }
        return TexturePixelPacking.topDownLevel0(
            rgba: base, width: data.width, height: data.height
        )
    }

    private func clampTarget(
        _ target: Int, fetcher: TextureFetchSource
    ) -> Int {
        let floor = min(
            TextureDistancePolicy.minPreloadMipDimension,
            fetcher.maxDimension
        )
        let ceiling = max(fetcher.maxDimension, 1)
        return min(max(target, floor), ceiling)
    }

    private func track(for id: UUID) -> StreamTrack? {
        stateLock.lock(); defer { stateLock.unlock() }
        return tracks[id]
    }

    private func setStatus(id: UUID, status: TextureStreamState) {
        stateLock.lock(); defer { stateLock.unlock() }
        tracks[id]?.status = status
    }

    private func addActive(id: UUID) {
        stateLock.lock(); defer { stateLock.unlock() }
        activeIds.insert(id)
    }

    private func removeActive(id: UUID) {
        stateLock.lock(); defer { stateLock.unlock() }
        activeIds.remove(id)
    }

    private func activeCount() -> Int {
        stateLock.lock(); defer { stateLock.unlock() }
        return activeIds.count
    }

    private func incrementCompletedStreams() {
        stateLock.lock(); defer { stateLock.unlock() }
        completedStreams += 1
    }

    private func completedStreamsCount() -> Int64 {
        stateLock.lock(); defer { stateLock.unlock() }
        return completedStreams
    }

    private func completedPrefetchesCount() -> Int64 {
        stateLock.lock(); defer { stateLock.unlock() }
        return completedPrefetches
    }

    private func failedStreamsCount() -> Int64 {
        stateLock.lock(); defer { stateLock.unlock() }
        return failedCount
    }
}

// MARK: - TextureFetcher null-UUID fail-closed (session 1865)
//
// Android TextureFetcher @3ca3c75c: the null UUID
// (FaceAppearance.NULL_ID) fails closed at every entry
// point -- request / requestForDistance /
// requestAvatarProgressive / requestMip / observeFullAsync
// / observeMipAsync return false, awaitTexture / peek /
// peekMip / peekBest / failure / requestedTargetDimension
// return nil, hasAny returns false, and no HTTP fetch or
// cache entry is created. iOS has no TextureFetcher yet;
// its seam is TextureFetchSource + SharedTextureStreamer
// above. The streamer guards its own entry points
// (requestStreamAsync nil, prefetchMipAsync false,
// streamState nil, before any pool/fetcher/track/queue
// touch, so a null id can never be queued or dispatched);
// this policy is the gate a TextureFetchSource conformer
// applies at peek/peekMip/hasAny/observe* when the real
// J2K fetch source lands. Near-null ids are unaffected.
enum TextureFetcherNullIdPolicy {
    static let nullId = CapabilityAssetNullIdPolicy.nullId

    static func isNullId(_ id: UUID) -> Bool {
        CapabilityAssetNullIdPolicy.isNullId(id)
    }

    /// Session 1894 (Android a59b5124): BoM sentinel
    /// ids fail closed exactly like the null UUID in
    /// the shared texture streaming queues and fetcher
    /// peeks; blank/invisible stay fetchable.
    static func isNonFetchableTextureId(
        _ id: UUID
    ) -> Bool {
        isNullId(id)
            || AvatarTextureSlots.isBomSentinel(id)
    }

    /// Request/observe gate: false for the null id, so
    /// no fetch starts and no cache entry is created.
    static func mayRequest(id: UUID) -> Bool {
        !isNonFetchableTextureId(id)
    }

    /// Peek gate (full + preview mip): a poisoned
    /// null-id entry is never served.
    static func mayServePeek(id: UUID) -> Bool {
        !isNonFetchableTextureId(id)
    }

    /// hasAny/failure/requestedTargetDimension gate:
    /// false/nil for the null id, never a recorded
    /// failure or target.
    static func mayReportState(id: UUID) -> Bool {
        !isNonFetchableTextureId(id)
    }
}
