// Linkpoint for Apple — Shared frame pacing telemetry, process footprint sampler,
// and deterministic schemaVersion = 1 JSON diagnostics formatter.
//
// Pure Swift inside `LinkpointCore` (no UIKit, SwiftUI, or `linkpoint_base`
// imports) so `swift build` and `swift test` run cleanly on both macOS and Linux.
// Mirrors Linkpoint-Android `FramePacingTelemetry.kt` and
// `SceneDiagnosticsFormatter.toJson` (`SceneDiagnostics.kt:L360-L398`, `L808-L949`).

#if canImport(Darwin)
    import Darwin
#endif
import Foundation

// MARK: - FramePerformanceTelemetry (Cross-Platform Data Contract)

/// Rolling frame pacing, phase timing, draw-load, and GPU/process memory
/// telemetry published into `SceneDiagnosticsSnapshot` and `schemaVersion = 1`
/// JSON diagnostics exports.
struct FramePerformanceTelemetry: Equatable, Sendable {
    static let unmeasuredPssMb: Int = -1
    static let sourceFrameMetrics: String = "frame_metrics"
    static let sourceRenderLoopFallback: String = "render_loop_fallback"

    var fps: Int = 0
    var targetFps: Int = 60
    var meanFrameMs: Float = 0
    var p50FrameMs: Float = 0
    var p95FrameMs: Float = 0
    var p99FrameMs: Float = 0
    var jankFrames: Int = 0
    var sampleCount: Int = 0
    var uiToSwapMs: Float = 0
    var source: String = FramePerformanceTelemetry.sourceRenderLoopFallback
    var syncPhaseMs: Float = 0
    var avatarSkinPhaseMs: Float = 0
    var uiPhaseMs: Float = 0
    var swapPhaseMs: Float = 0
    var drawCalls: Int = 0
    var triangleCount: Int = 0
    var kTris: Float = 0
    var textureMemoryMb: Int = 0
    var geometryMemoryMb: Int = 0
    var shadowBufferMemoryMb: Int = 0
    var trackedGpuMemoryMb: Int = 0
    /// Native / app physical footprint in MB, or `-1` when unmeasured.
    var nativePssMb: Int = FramePerformanceTelemetry.unmeasuredPssMb
    /// Graphics footprint in MB, or `-1` when unmeasured.
    var graphicsPssMb: Int = FramePerformanceTelemetry.unmeasuredPssMb
    /// Total process physical footprint in MB, or `-1` when unmeasured.
    var totalPssMb: Int = FramePerformanceTelemetry.unmeasuredPssMb

    init(
        fps: Int = 0,
        targetFps: Int = 60,
        meanFrameMs: Float = 0,
        p50FrameMs: Float = 0,
        p95FrameMs: Float = 0,
        p99FrameMs: Float = 0,
        jankFrames: Int = 0,
        sampleCount: Int = 0,
        uiToSwapMs: Float = 0,
        source: String = FramePerformanceTelemetry.sourceRenderLoopFallback,
        syncPhaseMs: Float = 0,
        avatarSkinPhaseMs: Float = 0,
        uiPhaseMs: Float = 0,
        swapPhaseMs: Float = 0,
        drawCalls: Int = 0,
        triangleCount: Int = 0,
        kTris: Float? = nil,
        textureMemoryMb: Int = 0,
        geometryMemoryMb: Int = 0,
        shadowBufferMemoryMb: Int = 0,
        trackedGpuMemoryMb: Int? = nil,
        nativePssMb: Int = FramePerformanceTelemetry.unmeasuredPssMb,
        graphicsPssMb: Int = FramePerformanceTelemetry.unmeasuredPssMb,
        totalPssMb: Int = FramePerformanceTelemetry.unmeasuredPssMb
    ) {
        self.fps = fps
        self.targetFps = targetFps
        self.meanFrameMs = meanFrameMs
        self.p50FrameMs = p50FrameMs
        self.p95FrameMs = p95FrameMs
        self.p99FrameMs = p99FrameMs
        self.jankFrames = jankFrames
        self.sampleCount = sampleCount
        self.uiToSwapMs = uiToSwapMs
        self.source = source
        self.syncPhaseMs = syncPhaseMs
        self.avatarSkinPhaseMs = avatarSkinPhaseMs
        self.uiPhaseMs = uiPhaseMs
        self.swapPhaseMs = swapPhaseMs
        self.drawCalls = drawCalls
        self.triangleCount = triangleCount
        self.kTris = kTris ?? (Float(triangleCount) / 1000.0)
        self.textureMemoryMb = textureMemoryMb
        self.geometryMemoryMb = geometryMemoryMb
        self.shadowBufferMemoryMb = shadowBufferMemoryMb
        self.trackedGpuMemoryMb = trackedGpuMemoryMb ?? (textureMemoryMb + geometryMemoryMb + shadowBufferMemoryMb)
        self.nativePssMb = nativePssMb
        self.graphicsPssMb = graphicsPssMb
        self.totalPssMb = totalPssMb
    }
}

// MARK: - FramePacingTelemetry (Zero-Allocation 120-Frame Ring Buffer)

/// Shared rolling-window frame pacing, subsystem phase timing, draw-load, and
/// unified memory telemetry collector used by both `MetalWorldRenderEngine` and
/// `FilamentWorldRenderEngine`.
///
/// Uses pre-allocated fixed-capacity ring buffers and a scratch sort buffer so
/// hot-path per-frame recording and percentile calculation perform zero heap
/// allocations.
final class FramePacingTelemetry {
    static let defaultWindowSize: Int = 120
    static let minWindowSize: Int = 16
    static let maxWindowSize: Int = 600
    static let defaultFrameMetricsStaleNanos: Int64 = 3_000_000_000
    static let unmeasuredKb: Int = -1
    private static let bytesPerMb: Double = 1024.0 * 1024.0
    private static let nanosPerMs: Double = 1_000_000.0

    /// Immutable snapshot computed from the current rolling window.
    struct Snapshot: Equatable, Sendable {
        var p50FrameMs: Float = 0
        var p95FrameMs: Float = 0
        var p99FrameMs: Float = 0
        var meanFrameMs: Float = 0
        var jankFrames: Int = 0
        var sampleCount: Int = 0
        var uiToSwapMs: Float = 0
        var frameMetricsActive: Bool = false
        var syncPhaseMs: Float = 0
        var avatarSkinPhaseMs: Float = 0
        var uiPhaseMs: Float = 0
        var swapPhaseMs: Float = 0
        var drawCalls: Int = 0
        var triangleCount: Int = 0
        var textureMemoryBytes: Int64 = 0
        var geometryMemoryBytes: Int64 = 0
        var shadowBufferMemoryBytes: Int64 = 0
        var trackedGpuMemoryMb: Int = 0
        var textureMemoryMb: Int = 0
        var geometryMemoryMb: Int = 0
        var shadowBufferMemoryMb: Int = 0
        var nativePssMb: Int = FramePerformanceTelemetry.unmeasuredPssMb
        var graphicsPssMb: Int = FramePerformanceTelemetry.unmeasuredPssMb
        var totalPssMb: Int = FramePerformanceTelemetry.unmeasuredPssMb

        var kTris: Float {
            Float(triangleCount) / 1000.0
        }
    }

    let capacity: Int
    private let frameMetricsStaleTimeoutNanos: Int64
    private let lock = NSLock()

    // Primary ring buffer populated by GPU/display completion metrics (MTLCommandBuffer / CADisplayLink).
    private var fmDurationsNs: [Int64]
    private var fmUiToSwapNs: [Int64]
    private var fmJankFlags: [Bool]
    private var fmHead: Int = 0
    private var fmCount: Int = 0
    private var fmLastSampleNanos: Int64 = 0

    // Fallback ring buffer populated by render-loop frame timestamps.
    private var loopDurationsNs: [Int64]
    private var loopJankFlags: [Bool]
    private var loopHead: Int = 0
    private var loopCount: Int = 0

    // Subsystem phase ring buffers populated by render-loop timing probes.
    private var syncPhaseNs: [Int64]
    private var avatarSkinPhaseNs: [Int64]
    private var uiPhaseNs: [Int64]
    private var swapPhaseNs: [Int64]
    private var phaseHead: Int = 0
    private var phaseCount: Int = 0

    // Pre-allocated scratch buffer for sorting percentiles with zero heap allocations.
    private var sortScratchNs: [Int64]

    // Latest draw load (zero-allocation primitive fields).
    private var latestDrawCalls: Int = 0
    private var latestTriangleCount: Int = 0

    // Latest unified GPU memory accounting (bytes).
    private var latestTextureBytes: Int64 = 0
    private var latestGeometryBytes: Int64 = 0
    private var latestShadowBufferBytes: Int64 = 0

    // Latest throttled off-thread process memory footprint readings in KiB (-1 = unmeasured).
    private var latestNativePssKb: Int = FramePacingTelemetry.unmeasuredKb
    private var latestGraphicsPssKb: Int = FramePacingTelemetry.unmeasuredKb
    private var latestTotalPssKb: Int = FramePacingTelemetry.unmeasuredKb

    init(
        windowSize: Int = FramePacingTelemetry.defaultWindowSize,
        frameMetricsStaleTimeoutNanos: Int64 = FramePacingTelemetry.defaultFrameMetricsStaleNanos
    ) {
        let clamped = min(max(windowSize, Self.minWindowSize), Self.maxWindowSize)
        capacity = clamped
        self.frameMetricsStaleTimeoutNanos = max(frameMetricsStaleTimeoutNanos, 1)
        fmDurationsNs = Array(repeating: 0, count: clamped)
        fmUiToSwapNs = Array(repeating: 0, count: clamped)
        fmJankFlags = Array(repeating: false, count: clamped)
        loopDurationsNs = Array(repeating: 0, count: clamped)
        loopJankFlags = Array(repeating: false, count: clamped)
        syncPhaseNs = Array(repeating: 0, count: clamped)
        avatarSkinPhaseNs = Array(repeating: 0, count: clamped)
        uiPhaseNs = Array(repeating: 0, count: clamped)
        swapPhaseNs = Array(repeating: 0, count: clamped)
        sortScratchNs = Array(repeating: 0, count: clamped)
    }

    /// Records a compositor/GPU-timed frame sample (e.g. from `MTLCommandBuffer`
    /// completion timestamps). Performs zero heap allocations.
    func recordFrameMetricsSample(
        totalDurationNanos: Int64,
        uiToSwapNanos: Int64,
        jank: Bool,
        sampleTimestampNanos: Int64
    ) {
        guard totalDurationNanos > 0 else { return }
        let safeUiToSwap = max(uiToSwapNanos, 0)
        lock.lock()
        fmDurationsNs[fmHead] = totalDurationNanos
        fmUiToSwapNs[fmHead] = safeUiToSwap
        fmJankFlags[fmHead] = jank
        fmHead = (fmHead + 1) % capacity
        if fmCount < capacity {
            fmCount += 1
        }
        fmLastSampleNanos = sampleTimestampNanos
        lock.unlock()
    }

    /// Records a rendered frame from the render loop along with subsystem phase
    /// timings, draw load, and unified GPU memory counters. Performs zero heap
    /// allocations.
    func recordRenderLoopFrame(
        frameDurationNanos: Int64,
        deadlineMissed: Bool,
        syncNanos: Int64,
        avatarSkinNanos: Int64,
        uiNanos: Int64,
        swapNanos: Int64,
        drawCalls: Int,
        triangleCount: Int,
        textureBytes: Int64,
        geometryBytes: Int64,
        shadowBufferBytes: Int64
    ) {
        let safeDuration = max(frameDurationNanos, 0)
        let safeSync = max(syncNanos, 0)
        let safeSkin = max(avatarSkinNanos, 0)
        let safeUi = max(uiNanos, 0)
        let safeSwap = max(swapNanos, 0)
        lock.lock()
        if safeDuration > 0 {
            loopDurationsNs[loopHead] = safeDuration
            loopJankFlags[loopHead] = deadlineMissed
            loopHead = (loopHead + 1) % capacity
            if loopCount < capacity {
                loopCount += 1
            }
        }
        syncPhaseNs[phaseHead] = safeSync
        avatarSkinPhaseNs[phaseHead] = safeSkin
        uiPhaseNs[phaseHead] = safeUi
        swapPhaseNs[phaseHead] = safeSwap
        phaseHead = (phaseHead + 1) % capacity
        if phaseCount < capacity {
            phaseCount += 1
        }
        latestDrawCalls = max(drawCalls, 0)
        latestTriangleCount = max(triangleCount, 0)
        latestTextureBytes = max(textureBytes, 0)
        latestGeometryBytes = max(geometryBytes, 0)
        latestShadowBufferBytes = max(shadowBufferBytes, 0)
        lock.unlock()
    }

    /// Updates tracked GPU memory residency metrics without recording a render
    /// frame duration sample.
    func recordGpuMemory(
        textureBytes: Int64,
        geometryBytes: Int64,
        shadowBufferBytes: Int64
    ) {
        lock.lock()
        latestTextureBytes = max(textureBytes, 0)
        latestGeometryBytes = max(geometryBytes, 0)
        latestShadowBufferBytes = max(shadowBufferBytes, 0)
        lock.unlock()
    }

    /// Records a skipped frame when the backend declines `beginFrame` under GPU
    /// backpressure. Always counts as a jank frame in the fallback ring buffer.
    func recordSkippedFrame(
        targetFrameIntervalNanos: Int64,
        workNanos: Int64 = 0
    ) {
        let duration = max(max(targetFrameIntervalNanos, 1), max(workNanos, 0))
        lock.lock()
        loopDurationsNs[loopHead] = duration
        loopJankFlags[loopHead] = true
        loopHead = (loopHead + 1) % capacity
        if loopCount < capacity {
            loopCount += 1
        }
        lock.unlock()
    }

    /// Updates cached process memory readings in KiB from an off-render-thread
    /// `task_vm_info` poll. Pass `-1` for any unmeasured field.
    func updateProcessMemoryPssKb(
        nativePssKb: Int,
        graphicsPssKb: Int,
        totalPssKb: Int
    ) {
        lock.lock()
        latestNativePssKb = nativePssKb >= 0 ? nativePssKb : Self.unmeasuredKb
        latestGraphicsPssKb = graphicsPssKb >= 0 ? graphicsPssKb : Self.unmeasuredKb
        latestTotalPssKb = totalPssKb >= 0 ? totalPssKb : Self.unmeasuredKb
        lock.unlock()
    }

    /// Clears rolling frame and phase ring buffers on lifecycle transitions
    /// (`pause`/`stop`/`tearDown`), preserving the latest off-thread memory
    /// footprint sample so memory telemetry stays available.
    func resetWindow() {
        lock.lock()
        fmHead = 0
        fmCount = 0
        fmLastSampleNanos = 0
        loopHead = 0
        loopCount = 0
        phaseHead = 0
        phaseCount = 0
        latestDrawCalls = 0
        latestTriangleCount = 0
        lock.unlock()
    }

    /// Computes an immutable `Snapshot` of the current rolling window.
    /// Pass `nowNanos` to detect whether frame-metrics samples have gone stale
    /// and fall back cleanly to render-loop timestamps.
    func snapshot(nowNanos: Int64 = Int64(DispatchTime.now().uptimeNanoseconds)) -> Snapshot {
        lock.lock()
        defer { lock.unlock() }

        let useFrameMetrics = fmCount > 0
            && (fmLastSampleNanos == 0
                || nowNanos <= fmLastSampleNanos
                || (nowNanos - fmLastSampleNanos) <= frameMetricsStaleTimeoutNanos)

        let count: Int
        let uiToSwapMs: Float
        let meanMsValue: Float
        var jankCount = 0

        if useFrameMetrics {
            count = fmCount
            uiToSwapMs = Self.meanMs(fmUiToSwapNs, count: fmCount)
            meanMsValue = Self.meanMs(fmDurationsNs, count: fmCount)
            for idx in 0 ..< count {
                sortScratchNs[idx] = fmDurationsNs[idx]
                if fmJankFlags[idx] {
                    jankCount += 1
                }
            }
        } else {
            count = loopCount
            uiToSwapMs = 0
            meanMsValue = Self.meanMs(loopDurationsNs, count: loopCount)
            for idx in 0 ..< count {
                sortScratchNs[idx] = loopDurationsNs[idx]
                if loopJankFlags[idx] {
                    jankCount += 1
                }
            }
        }

        let p50Ms: Float
        let p95Ms: Float
        let p99Ms: Float
        if count > 0 {
            Self.sortInPlace(&sortScratchNs, count: count)
            p50Ms = Self.percentileMs(sortScratchNs, count: count, quantile: 0.50)
            p95Ms = Self.percentileMs(sortScratchNs, count: count, quantile: 0.95)
            p99Ms = Self.percentileMs(sortScratchNs, count: count, quantile: 0.99)
        } else {
            p50Ms = 0
            p95Ms = 0
            p99Ms = 0
        }

        let texMb = Self.bytesToMb(latestTextureBytes)
        let geomMb = Self.bytesToMb(latestGeometryBytes)
        let shadowMb = Self.bytesToMb(latestShadowBufferBytes)
        let trackedGpuMb = Self.bytesToMb(latestTextureBytes + latestGeometryBytes + latestShadowBufferBytes)

        return Snapshot(
            p50FrameMs: p50Ms,
            p95FrameMs: p95Ms,
            p99FrameMs: p99Ms,
            meanFrameMs: meanMsValue,
            jankFrames: jankCount,
            sampleCount: count,
            uiToSwapMs: uiToSwapMs,
            frameMetricsActive: useFrameMetrics,
            syncPhaseMs: Self.meanMs(syncPhaseNs, count: phaseCount),
            avatarSkinPhaseMs: Self.meanMs(avatarSkinPhaseNs, count: phaseCount),
            uiPhaseMs: Self.meanMs(uiPhaseNs, count: phaseCount),
            swapPhaseMs: Self.meanMs(swapPhaseNs, count: phaseCount),
            drawCalls: latestDrawCalls,
            triangleCount: latestTriangleCount,
            textureMemoryBytes: latestTextureBytes,
            geometryMemoryBytes: latestGeometryBytes,
            shadowBufferMemoryBytes: latestShadowBufferBytes,
            trackedGpuMemoryMb: trackedGpuMb,
            textureMemoryMb: texMb,
            geometryMemoryMb: geomMb,
            shadowBufferMemoryMb: shadowMb,
            nativePssMb: Self.kbToMbOrUnmeasured(latestNativePssKb),
            graphicsPssMb: Self.kbToMbOrUnmeasured(latestGraphicsPssKb),
            totalPssMb: Self.kbToMbOrUnmeasured(latestTotalPssKb)
        )
    }

    /// Converts the current rolling window into a `FramePerformanceTelemetry`
    /// payload for `SceneDiagnosticsSnapshot` and `schemaVersion = 1` JSON export.
    func toDiagnosticsTelemetry(
        fps: Int,
        targetFps: Int,
        meanFrameMs: Float? = nil,
        nowNanos: Int64 = Int64(DispatchTime.now().uptimeNanoseconds)
    ) -> FramePerformanceTelemetry {
        let snap = snapshot(nowNanos: nowNanos)
        let resolvedMeanMs = meanFrameMs ?? snap.meanFrameMs
        return FramePerformanceTelemetry(
            fps: fps,
            targetFps: targetFps,
            meanFrameMs: resolvedMeanMs,
            p50FrameMs: snap.p50FrameMs,
            p95FrameMs: snap.p95FrameMs,
            p99FrameMs: snap.p99FrameMs,
            jankFrames: snap.jankFrames,
            sampleCount: snap.sampleCount,
            uiToSwapMs: snap.uiToSwapMs,
            source: snap.frameMetricsActive
                ? FramePerformanceTelemetry.sourceFrameMetrics
                : FramePerformanceTelemetry.sourceRenderLoopFallback,
            syncPhaseMs: snap.syncPhaseMs,
            avatarSkinPhaseMs: snap.avatarSkinPhaseMs,
            uiPhaseMs: snap.uiPhaseMs,
            swapPhaseMs: snap.swapPhaseMs,
            drawCalls: snap.drawCalls,
            triangleCount: snap.triangleCount,
            kTris: snap.kTris,
            textureMemoryMb: snap.textureMemoryMb,
            geometryMemoryMb: snap.geometryMemoryMb,
            shadowBufferMemoryMb: snap.shadowBufferMemoryMb,
            trackedGpuMemoryMb: snap.trackedGpuMemoryMb,
            nativePssMb: snap.nativePssMb,
            graphicsPssMb: snap.graphicsPssMb,
            totalPssMb: snap.totalPssMb
        )
    }

    // MARK: - Zero-Allocation Sorting & Math Helpers

    /// In-place allocation-free heapsort for `values[0 ..< count]`.
    private static func sortInPlace(_ values: inout [Int64], count: Int) {
        guard count > 1 else { return }
        if count <= 32 {
            for i in 1 ..< count {
                let key = values[i]
                var j = i - 1
                while j >= 0 && values[j] > key {
                    values[j + 1] = values[j]
                    j -= 1
                }
                values[j + 1] = key
            }
            return
        }

        func siftDown(_ arr: inout [Int64], start: Int, end: Int) {
            var root = start
            while root * 2 + 1 <= end {
                let child = root * 2 + 1
                var swapIdx = root
                if arr[swapIdx] < arr[child] {
                    swapIdx = child
                }
                if child + 1 <= end && arr[swapIdx] < arr[child + 1] {
                    swapIdx = child + 1
                }
                if swapIdx == root {
                    return
                }
                arr.swapAt(root, swapIdx)
                root = swapIdx
            }
        }

        var start = (count - 2) / 2
        while start >= 0 {
            siftDown(&values, start: start, end: count - 1)
            if start == 0 { break }
            start -= 1
        }
        var end = count - 1
        while end > 0 {
            values.swapAt(end, 0)
            end -= 1
            siftDown(&values, start: 0, end: end)
        }
    }

    private static func percentileMs(_ sortedNanos: [Int64], count: Int, quantile: Double) -> Float {
        guard count > 0 else { return 0 }
        let rawRank = Int(ceil(quantile * Double(count)))
        let index = min(max(rawRank, 1), count) - 1
        return max(Float(Double(sortedNanos[index]) / nanosPerMs), 0)
    }

    private static func meanMs(_ values: [Int64], count: Int) -> Float {
        guard count > 0 else { return 0 }
        var sum: Int64 = 0
        for idx in 0 ..< count {
            sum &+= values[idx]
        }
        return max(Float(Double(sum) / (Double(count) * nanosPerMs)), 0)
    }

    private static func bytesToMb(_ bytes: Int64) -> Int {
        guard bytes > 0 else { return 0 }
        return Int((Double(bytes) / bytesPerMb).rounded())
    }

    private static func kbToMbOrUnmeasured(_ kb: Int) -> Int {
        guard kb >= 0 else { return FramePerformanceTelemetry.unmeasuredPssMb }
        return Int((Double(kb) / 1024.0).rounded())
    }
}

// MARK: - Throttled Off-Thread Darwin Process Memory Sampler

/// Throttled (default 2-second) off-render-thread process physical footprint
/// sampler backed by Darwin `task_vm_info` (`phys_footprint`). Never blocks
/// the render thread.
final class ProcessMemoryFootprintSampler {
    static let defaultPollIntervalNanos: Int64 = 2_000_000_000

    private let pollIntervalNanos: Int64
    private let lock = NSLock()
    private var lastPollNanos: Int64 = 0
    private var pollInFlight: Bool = false
    private let queue = DispatchQueue(label: "app.linkpoint.telemetry.memory", qos: .utility)

    init(pollIntervalNanos: Int64 = ProcessMemoryFootprintSampler.defaultPollIntervalNanos) {
        self.pollIntervalNanos = max(pollIntervalNanos, 1)
    }

    /// Triggers an asynchronous off-thread memory sample if at least
    /// `pollIntervalNanos` have elapsed since the previous poll.
    func pollIfNeeded(
        nowNanos: Int64 = Int64(DispatchTime.now().uptimeNanoseconds),
        telemetry: FramePacingTelemetry
    ) {
        lock.lock()
        let shouldPoll = !pollInFlight
            && (lastPollNanos == 0 || nowNanos < lastPollNanos || (nowNanos - lastPollNanos) >= pollIntervalNanos)
        if shouldPoll {
            pollInFlight = true
            lastPollNanos = nowNanos
        }
        lock.unlock()

        guard shouldPoll else { return }
        queue.async { [weak self, weak telemetry] in
            defer {
                self?.lock.lock()
                self?.pollInFlight = false
                self?.lock.unlock()
            }
            guard let telemetry, let footprintBytes = Self.readPhysicalFootprintBytes() else {
                return
            }
            let totalKb = Self.bytesToKiB(footprintBytes)
            telemetry.updateProcessMemoryPssKb(
                nativePssKb: totalKb,
                graphicsPssKb: FramePacingTelemetry.unmeasuredKb,
                totalPssKb: totalKb
            )
        }
    }

    static func bytesToKiB(_ bytes: UInt64) -> Int {
        let kib = bytes / 1024
        return Int(min(kib, UInt64(Int.max)))
    }

    /// Reads the current process's physical footprint in bytes via Darwin
    /// `task_info(mach_task_self_, TASK_VM_INFO, ...)`. Returns `nil` on
    /// non-Darwin platforms or if the kernel query fails.
    static func readPhysicalFootprintBytes() -> UInt64? {
        #if canImport(Darwin)
            var info = task_vm_info_data_t()
            var count = mach_msg_type_number_t(
                MemoryLayout<task_vm_info_data_t>.stride / MemoryLayout<natural_t>.stride
            )
            let result: kern_return_t = withUnsafeMutablePointer(to: &info) { infoPtr in
                infoPtr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                    task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), intPtr, &count)
                }
            }
            guard result == KERN_SUCCESS else { return nil }
            return info.phys_footprint
        #else
            return nil
        #endif
    }
}

// MARK: - Deterministic schemaVersion = 1 JSON Diagnostics Formatter

/// Serializes `SceneDiagnosticsSnapshot` into deterministic, redacted,
/// versioned JSON (`schemaVersion = 1`) matching Linkpoint-Android's
/// `SceneDiagnosticsFormatter.toJson` contract (`SceneDiagnostics.kt:L808-L949`).
enum SceneDiagnosticsFormatter {
    static let jsonSchemaVersion: Int = 1

    private static func cleanFloat(_ value: Float) -> Float {
        value.isFinite ? value : 0
    }

    private static func cleanString(_ value: String) -> String {
        ReportRedactor.redact(value)
    }

    private static func iso8601UtcString(timestampMs: Int64) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let date = Date(timeIntervalSince1970: Double(timestampMs) / 1_000.0)
        return formatter.string(from: date)
    }

    /// Serializes `snapshot` into deterministic, sorted-key, redacted JSON.
    ///
    /// - Scrubs all strings through `ReportRedactor` and gates `regionName`
    ///   through `RlvaUiGateDecision.telemetryRegionName`.
    /// - Serializes unmeasured memory values (`< 0`) and absent optional
    ///   sections explicitly as JSON `null` to match Android's `explicitNulls = true`.
    static func toJson(
        snapshot: SceneDiagnosticsSnapshot,
        regionName: String = "",
        hideLocation: Bool = false,
        timestampMs: Int64 = Int64(Date().timeIntervalSince1970 * 1_000.0),
        waterHeight: Float = 20.0,
        cameraMode: String = "default",
        fovDegrees: Float = 60.0,
        drawDistanceMeters: Float = 128.0,
        cameraEye: (Float, Float, Float) = (0, 0, 0),
        cameraLookAt: (Float, Float, Float) = (0, 0, 0),
        prettyPrint: Bool = true
    ) -> String {
        let gatedRegion = RlvaUiGateDecision.telemetryRegionName(
            regionName,
            hideLocation: hideLocation
        )

        let pipelineDto = snapshot.pipelineTelemetry.map { pt in
            JsonRenderPipelineTelemetry(
                backendLabel: cleanString(pt.backendLabel),
                postProcessingEnabled: pt.postProcessingEnabled,
                toneMapping: cleanString(pt.toneMapping),
                bloomEnabled: pt.bloomEnabled,
                bloomStrength: cleanFloat(pt.bloomStrength),
                bloomLevels: pt.bloomLevels,
                bloomHighlightClamp: cleanFloat(pt.bloomHighlightClamp),
                viewFogEnabled: pt.viewFogEnabled,
                viewFogIblColor: pt.viewFogIblColor,
                dynamicResolutionEnabled: pt.dynamicResolutionEnabled,
                maxRenderScalePercent: pt.maxRenderScalePercent,
                auroraSkyActive: pt.auroraSkyActive,
                godRaysActive: pt.godRaysActive,
                godRaysStrength: cleanFloat(pt.godRaysStrength),
                refractionPassActive: pt.refractionPassActive,
                shaderVariantsWarmed: 0,
                shaderVariantsScheduled: 0
            )
        }

        let frameTelemetryDto = snapshot.frameTelemetry.map { ft in
            JsonFramePerformanceTelemetry(
                fps: ft.fps,
                targetFps: ft.targetFps,
                meanFrameMs: cleanFloat(ft.meanFrameMs),
                percentiles: JsonFramePercentiles(
                    p50Ms: cleanFloat(ft.p50FrameMs),
                    p95Ms: cleanFloat(ft.p95FrameMs),
                    p99Ms: cleanFloat(ft.p99FrameMs)
                ),
                jankFrames: ft.jankFrames,
                sampleCount: ft.sampleCount,
                uiToSwapMs: cleanFloat(ft.uiToSwapMs),
                source: cleanString(ft.source),
                phases: JsonFramePhases(
                    syncMs: cleanFloat(ft.syncPhaseMs),
                    avatarSkinMs: cleanFloat(ft.avatarSkinPhaseMs),
                    uiMs: cleanFloat(ft.uiPhaseMs),
                    swapMs: cleanFloat(ft.swapPhaseMs)
                ),
                drawLoad: JsonDrawLoad(
                    drawCalls: ft.drawCalls,
                    triangleCount: ft.triangleCount,
                    kTris: cleanFloat(ft.kTris)
                ),
                memory: JsonMemoryAccounting(
                    textureMb: ft.textureMemoryMb,
                    geometryMb: ft.geometryMemoryMb,
                    shadowBufferMb: ft.shadowBufferMemoryMb,
                    trackedGpuMb: ft.trackedGpuMemoryMb,
                    nativePssMb: ft.nativePssMb >= 0 ? ft.nativePssMb : nil,
                    graphicsPssMb: ft.graphicsPssMb >= 0 ? ft.graphicsPssMb : nil,
                    totalPssMb: ft.totalPssMb >= 0 ? ft.totalPssMb : nil
                )
            )
        }

        let report = JsonSceneDiagnosticsReport(
            schemaVersion: jsonSchemaVersion,
            timestampMs: timestampMs,
            timestampUtc: iso8601UtcString(timestampMs: timestampMs),
            regionName: cleanString(gatedRegion),
            waterHeight: cleanFloat(waterHeight),
            camera: JsonCameraState(
                mode: cleanString(cameraMode),
                fovDegrees: cleanFloat(fovDegrees),
                drawDistanceMeters: cleanFloat(drawDistanceMeters),
                eye: JsonVec3(
                    x: cleanFloat(cameraEye.0),
                    y: cleanFloat(cameraEye.1),
                    z: cleanFloat(cameraEye.2)
                ),
                lookAt: JsonVec3(
                    x: cleanFloat(cameraLookAt.0),
                    y: cleanFloat(cameraLookAt.1),
                    z: cleanFloat(cameraLookAt.2)
                )
            ),
            counts: JsonSceneCounts(
                drawn: snapshot.drawn,
                inSightTotal: snapshot.drawn + snapshot.culled,
                regionObjects: snapshot.objectsInRegion,
                avatars: snapshot.avatars,
                attachments: 0,
                particles: 0,
                lights: 0
            ),
            environment: JsonEnvironmentLayers(
                skyEnabled: true,
                cloudsActive: false,
                starsActive: false,
                terrainActive: true,
                waterActive: true
            ),
            pipeline: pipelineDto,
            frameTelemetry: frameTelemetryDto,
            thermalGovernor: nil,
            materialStatuses: [],
            labelSummary: [],
            objects: []
        )

        let encoder = JSONEncoder()
        if prettyPrint {
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        } else {
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        }
        guard let data = try? encoder.encode(report),
              let json = String(data: data, encoding: .utf8) else {
            return "{\"schemaVersion\":\(jsonSchemaVersion)}"
        }
        return json
    }

    // MARK: - Schema v1 JSON DTOs (explicit null encoding)

    private struct JsonVec3: Encodable {
        let x: Float
        let y: Float
        let z: Float
    }

    private struct JsonCameraState: Encodable {
        let mode: String
        let fovDegrees: Float
        let drawDistanceMeters: Float
        let eye: JsonVec3
        let lookAt: JsonVec3
    }

    private struct JsonSceneCounts: Encodable {
        let drawn: Int
        let inSightTotal: Int
        let regionObjects: Int
        let avatars: Int
        let attachments: Int
        let particles: Int
        let lights: Int
    }

    private struct JsonEnvironmentLayers: Encodable {
        let skyEnabled: Bool
        let cloudsActive: Bool
        let starsActive: Bool
        let terrainActive: Bool
        let waterActive: Bool
    }

    private struct JsonRenderPipelineTelemetry: Encodable {
        let backendLabel: String
        let postProcessingEnabled: Bool
        let toneMapping: String
        let bloomEnabled: Bool
        let bloomStrength: Float
        let bloomLevels: Int
        let bloomHighlightClamp: Float
        let viewFogEnabled: Bool
        let viewFogIblColor: Bool
        let dynamicResolutionEnabled: Bool
        let maxRenderScalePercent: Int
        let auroraSkyActive: Bool
        let godRaysActive: Bool
        let godRaysStrength: Float
        let refractionPassActive: Bool
        let shaderVariantsWarmed: Int
        let shaderVariantsScheduled: Int
    }

    private struct JsonFramePercentiles: Encodable {
        let p50Ms: Float
        let p95Ms: Float
        let p99Ms: Float
    }

    private struct JsonFramePhases: Encodable {
        let syncMs: Float
        let avatarSkinMs: Float
        let uiMs: Float
        let swapMs: Float
    }

    private struct JsonDrawLoad: Encodable {
        let drawCalls: Int
        let triangleCount: Int
        let kTris: Float
    }

    private struct JsonMemoryAccounting: Encodable {
        let textureMb: Int
        let geometryMb: Int
        let shadowBufferMb: Int
        let trackedGpuMb: Int
        let nativePssMb: Int?
        let graphicsPssMb: Int?
        let totalPssMb: Int?

        enum CodingKeys: String, CodingKey {
            case textureMb
            case geometryMb
            case shadowBufferMb
            case trackedGpuMb
            case nativePssMb
            case graphicsPssMb
            case totalPssMb
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(textureMb, forKey: .textureMb)
            try container.encode(geometryMb, forKey: .geometryMb)
            try container.encode(shadowBufferMb, forKey: .shadowBufferMb)
            try container.encode(trackedGpuMb, forKey: .trackedGpuMb)
            if let nativePssMb {
                try container.encode(nativePssMb, forKey: .nativePssMb)
            } else {
                try container.encodeNil(forKey: .nativePssMb)
            }
            if let graphicsPssMb {
                try container.encode(graphicsPssMb, forKey: .graphicsPssMb)
            } else {
                try container.encodeNil(forKey: .graphicsPssMb)
            }
            if let totalPssMb {
                try container.encode(totalPssMb, forKey: .totalPssMb)
            } else {
                try container.encodeNil(forKey: .totalPssMb)
            }
        }
    }

    private struct JsonFramePerformanceTelemetry: Encodable {
        let fps: Int
        let targetFps: Int
        let meanFrameMs: Float
        let percentiles: JsonFramePercentiles
        let jankFrames: Int
        let sampleCount: Int
        let uiToSwapMs: Float
        let source: String
        let phases: JsonFramePhases
        let drawLoad: JsonDrawLoad
        let memory: JsonMemoryAccounting
    }

    private struct JsonMaterialStatus: Encodable {
        let name: String
        let source: String
        let sizeBytes: Int
        let compileMs: Int64
        let error: String?
    }

    private struct JsonLabelCount: Encodable {
        let tag: String
        let count: Int
    }

    private struct JsonSceneObject: Encodable {
        let localId: Int64
        let fullId: String?
        let displayName: String
        let category: String
        let renderState: String
        let distanceMeters: Float
        let screenFillPercent: Float
        let inFrustum: Bool
        let cameraInsideBounds: Bool
        let geometryKind: String
        let lod: String?
        let skinningMode: String
        let suspectScore: Int
        let labels: [String]
        let faceCount: Int
    }

    private struct JsonThermalGovernorTelemetry: Encodable {
        let budgetTier: String
        let emaFrameTimeMs: Float
        let targetFrameTimeMs: Float
        let thermalPressure: String
        let thermalHeadroom: Float?
        let thermalHeadroomTier: String
        let effectiveBatterySaver: Bool
        let androidGameMode: String
        let preferPowerEfficiency: Bool
        let gpuOverloaded: Bool
    }

    private struct JsonSceneDiagnosticsReport: Encodable {
        let schemaVersion: Int
        let timestampMs: Int64
        let timestampUtc: String
        let regionName: String
        let waterHeight: Float
        let camera: JsonCameraState
        let counts: JsonSceneCounts
        let environment: JsonEnvironmentLayers
        let pipeline: JsonRenderPipelineTelemetry?
        let frameTelemetry: JsonFramePerformanceTelemetry?
        let thermalGovernor: JsonThermalGovernorTelemetry?
        let materialStatuses: [JsonMaterialStatus]
        let labelSummary: [JsonLabelCount]
        let objects: [JsonSceneObject]

        enum CodingKeys: String, CodingKey {
            case schemaVersion
            case timestampMs
            case timestampUtc
            case regionName
            case waterHeight
            case camera
            case counts
            case environment
            case pipeline
            case frameTelemetry
            case thermalGovernor
            case materialStatuses
            case labelSummary
            case objects
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(schemaVersion, forKey: .schemaVersion)
            try container.encode(timestampMs, forKey: .timestampMs)
            try container.encode(timestampUtc, forKey: .timestampUtc)
            try container.encode(regionName, forKey: .regionName)
            try container.encode(waterHeight, forKey: .waterHeight)
            try container.encode(camera, forKey: .camera)
            try container.encode(counts, forKey: .counts)
            try container.encode(environment, forKey: .environment)
            if let pipeline {
                try container.encode(pipeline, forKey: .pipeline)
            } else {
                try container.encodeNil(forKey: .pipeline)
            }
            if let frameTelemetry {
                try container.encode(frameTelemetry, forKey: .frameTelemetry)
            } else {
                try container.encodeNil(forKey: .frameTelemetry)
            }
            if let thermalGovernor {
                try container.encode(thermalGovernor, forKey: .thermalGovernor)
            } else {
                try container.encodeNil(forKey: .thermalGovernor)
            }
            try container.encode(materialStatuses, forKey: .materialStatuses)
            try container.encode(labelSummary, forKey: .labelSummary)
            try container.encode(objects, forKey: .objects)
        }
    }
}
