// Linkpoint for iOS — background frame-prep worker (mirror cycle 185).
//
// The Swift mirror of Android trunk `BackgroundFramePrepWorker.kt`
// (commit c6c98df0, ancestor of remote head 12562dbd) — the pipeline
// remainder after cycle 181 mirrored the aurora/god-rays half.
//
// Single-thread background scene preparation worker: offloads the
// octree frustum cull and candidate sort from the frame loop so
// dense regions keep smooth frame pacing, while the latest prepared
// snapshot swaps onto the render thread for the next frame.
//
// iOS parameters (translation, never an Android copy):
// - Android's single-thread daemon `ExecutorService` becomes one
//   serial `DispatchQueue` ("linkpoint.frame-prep",
//   user-initiated QoS). There is no daemon-thread concept on iOS
//   and no explicit executor shutdown: `shutdown()` marks the
//   worker closed and drops the latest snapshot; the queue itself
//   is reclaimed with the worker. iOS background limits apply —
//   when the app backgrounds, prep pauses with the process; the
//   render thread falls back to a synchronous cull on the next
//   foreground frame (the Metal view's job, O116.5).
// - The worker schedules against a `SceneCullIndex` (see
//   `SharedSceneCuller.swift`), not Android's `SceneStore` — iOS
//   has no scene store yet. The jelly-doll set arrives as a plain
//   `Set<Int64>` snapshot, copied at schedule time so the background
//   job never reads mutating session state.
// - The prepared snapshot is valid only while the scene version
//   and the camera cell match (1.5 m tolerance squared, Android's
//   2.25 m^2 default); a stale snapshot is dropped, never drawn.
// - Threading: `busy` / `latest` / `closed` are `NSLock`-guarded.
//   The cull itself runs on the worker queue; the render thread
//   only ever reads the latest snapshot.
//
// HONEST LINES:
// - No Xcode compile on this VM — Apple proof pending. Verified by
//   `vectors.py` swift_balance only, plus the XCTest goldens in
//   `AdaptiveOptimizationPipelineTests` (schedule -> consume within
//   timeout -> single candidate; second consume nil — same vectors
//   as Android's `AdaptiveOptimizationPipelineTest`).
// - The Metal world view does not exist yet (O116.5); nothing
//   schedules prep today. The worker is the seam the view calls.

import Foundation
import simd

/// Background frame-prep worker (Android
/// `BackgroundFramePrepWorker`, verbatim semantics).
final class BackgroundFramePrepWorker {
    /// One prepared scene snapshot, ready to swap onto the render
    /// thread when the scene version and camera cell still match.
    struct PreparedScene {
        let sceneVersion: Int64
        let camera: SIMD3<Float>
        let drawDistanceMeters: Float
        let isMouselook: Bool
        let filter: SceneCullFilter
        let selfLocalId: Int64?
        let culling: SceneCullingResult

        /// True when this snapshot still describes the current scene
        /// and camera cell (1.5 m tolerance, Android default).
        /// The filter comparison covers `isolatedLocalId` only:
        /// `SceneCullFilter` carries a `shouldDraw` closure, so it
        /// has no equality — the renderer leg must invalidate on
        /// filter changes, not rely on this match.
        func matches(
            sceneVersion: Int64,
            camera: SIMD3<Float>,
            drawDistanceMeters: Float,
            isMouselook: Bool,
            filter: SceneCullFilter,
            selfLocalId: Int64?,
            toleranceMetersSq: Float = 2.25
        ) -> Bool {
            if self.sceneVersion != sceneVersion { return false }
            if self.drawDistanceMeters != drawDistanceMeters { return false }
            if self.isMouselook != isMouselook { return false }
            if self.filter.isolatedLocalId != filter.isolatedLocalId {
                return false
            }
            if self.selfLocalId != selfLocalId { return false }
            let dx = self.camera.x - camera.x
            let dy = self.camera.y - camera.y
            let dz = self.camera.z - camera.z
            return (dx * dx + dy * dy + dz * dz) <= toleranceMetersSq
        }
    }

    private let workerQueue: DispatchQueue
    private let lock = NSLock()
    private var busy = false
    private var closed = false
    private var latest: PreparedScene?

    init(queueLabel: String = "linkpoint.frame-prep") {
        self.workerQueue = DispatchQueue(
            label: queueLabel, qos: .userInitiated
        )
    }

    /// Submit an async octree culling job if idle; drops duplicate
    /// overlapping work. The water-hidden set is copied at schedule
    /// time; the jelly-doll set arrives as an immutable snapshot.
    func schedule(
        index: SceneCullIndex,
        camera: SIMD3<Float>,
        drawDistanceMeters: Float,
        culler: FrustumCuller?,
        filter: SceneCullFilter,
        selfLocalId: Int64?,
        isMouselook: Bool,
        waterHiddenLocalIds: Set<Int64>,
        isJellyDolledSnapshot: Set<Int64>
    ) {
        lock.lock()
        if closed || busy {
            lock.unlock()
            return
        }
        busy = true
        lock.unlock()

        let versionAtStart = index.version
        let hiddenCopy = waterHiddenLocalIds
        workerQueue.async { [weak self] in
            guard let self = self else { return }
            defer {
                self.lock.lock()
                self.busy = false
                self.lock.unlock()
            }
            self.lock.lock()
            let isClosed = self.closed
            self.lock.unlock()
            if isClosed { return }
            let result = SharedSceneCuller.collectCandidates(
                index: index,
                camera: camera,
                drawDistanceMeters: drawDistanceMeters,
                culler: culler,
                filter: filter,
                selfLocalId: selfLocalId,
                isMouselook: isMouselook,
                waterHiddenLocalIds: hiddenCopy,
                isJellyDolled: { id in isJellyDolledSnapshot.contains(id) }
            )
            self.lock.lock()
            if !self.closed {
                self.latest = PreparedScene(
                    sceneVersion: versionAtStart,
                    camera: camera,
                    drawDistanceMeters: drawDistanceMeters,
                    isMouselook: isMouselook,
                    filter: filter,
                    selfLocalId: selfLocalId,
                    culling: result
                )
            }
            self.lock.unlock()
        }
    }

    /// Consume and clear the latest prepared result if it matches
    /// the current scene & camera cell.
    func consumeIfFresh(
        sceneVersion: Int64,
        camera: SIMD3<Float>,
        drawDistanceMeters: Float,
        isMouselook: Bool,
        filter: SceneCullFilter,
        selfLocalId: Int64?
    ) -> SceneCullingResult? {
        lock.lock(); defer { lock.unlock() }
        guard let snap = latest else { return nil }
        guard snap.matches(
            sceneVersion: sceneVersion, camera: camera,
            drawDistanceMeters: drawDistanceMeters,
            isMouselook: isMouselook, filter: filter,
            selfLocalId: selfLocalId
        ) else { return nil }
        latest = nil
        return snap.culling
    }

    func invalidate() {
        lock.lock(); defer { lock.unlock() }
        latest = nil
    }

    /// Mark closed and drop the latest snapshot. In-flight jobs
    /// finish harmlessly and discard their result.
    func shutdown() {
        lock.lock(); defer { lock.unlock() }
        closed = true
        latest = nil
    }
}
