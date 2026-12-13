// Linkpoint for iOS — adaptive frame-time governor (mirror cycle 185).
//
// The Swift mirror of Android trunk `AdaptiveFrameGovernor.kt`
// (commit c6c98df0, "feat(graphics): add atmospheric aurora and god
// rays", ancestor of remote head 12562dbd) — the pipeline remainder
// after cycle 181 mirrored the aurora/god-rays half. Cycle 185
// mirrors ONLY the adaptive-optimization pipeline; the aurora files
// are not touched here.
//
// What it is: a closed-loop governor targeting 60 FPS (or 30 FPS
// under Battery Saver) that steps a per-frame budget snapshot down
// through FULL -> BALANCED -> CONSERVE on sustained overload and
// back up on sustained headroom, with asymmetric hysteresis so a
// dense region tightens upload milliseconds, object-build bursts,
// particle budgets, LOD factor and distant J2K discard bias before
// it drops frames, and restores full quality cleanly when headroom
// returns. Numbers are the Android numbers verbatim — EMA alpha
// 0.14, pressure 1.08x target, relax 0.78x target, 10 frames to
// step down, 45 to step up, and the per-tier budget table below.
//
// iOS parameters (translation, never an Android copy):
// - This governor is NOT the cycle-142 `AdaptiveQualityController`
//   (DeltaFPS preset ladder, 24/55 FPS thresholds, 6 low / 20 high
//   samples). That controller steps the user's graphics preset; this
//   governor steps per-frame budgets inside one frame. The two
//   compose: the governor keeps frames smooth, the preset ladder
//   steps down only on sustained low FPS. Neither replaces the
//   other, and neither reads the other's state.
// - Threading (D142.9): main-thread confined, exactly like
//   `AdaptiveQualitySession` — NOT synchronised. The Metal world
//   view (O116.5) must feed samples from the main thread when it
//   wires the feed; until then nothing calls it and the snapshot
//   stays at FULL. No frame rate is guessed, no sampler is
//   fabricated.
// - Feed cadence: `recordFrameDurationNanos` is the primary seam
//   (one call per presented frame from the Metal view's frame
//   loop). `recordFpsSample` is the ~2/sec fallback that shares the
//   `SessionBridge.feedAdaptiveFpsSample` cadence — at 2/sec the
//   hysteresis counts SAMPLES, so a step down takes ~5 s of
//   sustained overload and a step up ~22.5 s; the renderer leg
//   should prefer the per-frame call (step down ~167 ms at 60 FPS)
//   and treat the FPS-sample path as a coarse fallback.
// - Battery Saver forces CONSERVE immediately, same as Android.
//
// HONEST LINES:
// - No Xcode compile on this VM — Apple proof pending. Verified by
//   `vectors.py` swift_balance only, plus the XCTest goldens in
//   `AdaptiveOptimizationPipelineTests` (same numbers as Android's
//   `AdaptiveOptimizationPipelineTest`).
// - The Metal world view does not exist yet (O116.5), so NOTHING
//   feeds frame durations today; the session arms at FULL and the
//   snapshot never moves. The status line / diagnostics must say so.

import Foundation

/// Budget tier of the adaptive frame governor. Levels match
/// Android's `BudgetTier` exactly (0 Full, 1 Balanced, 2 Conserve).
enum AdaptiveBudgetTier: Int, Equatable {
    case full = 0
    case balanced = 1
    case conserve = 2

    var label: String {
        switch self {
        case .full: return "Full"
        case .balanced: return "Balanced"
        case .conserve: return "Conserve"
        }
    }
}

/// One resolved per-frame budget. Field for field the Android
/// `BudgetSnapshot`; the per-tier numbers are the Android table
/// verbatim.
struct AdaptiveBudgetSnapshot: Equatable {
    var tier: AdaptiveBudgetTier
    var emaFrameTimeMs: Float
    var targetFrameTimeMs: Float
    /// Nanoseconds of texture-upload time allowed this frame.
    var uploadTimeBudgetNs: Int64
    var maxUploadsPerFrame: Int
    var maxPreloadUploadsPerFrame: Int
    var maxUploadBytesPerFrame: Int64
    var maxCreatePerSync: Int
    var lodScaleMultiplier: Float
    var maxParticles: Int
    var particleStepDivisor: Int
    /// Extra J2K wavelet discard levels for distant textures.
    var distantDiscardBoost: Int
    var preferCompactOpaqueRgb565: Bool
    var predictivePreloadsAllowed: Bool
}

/// Closed-loop adaptive frame-time governor (Android
/// `AdaptiveFrameGovernor`, verbatim numbers).
///
/// Main-thread confined (D142.9): `recordFrameTimeNanos` and
/// `recordFrameDurationNanos` must be called from one thread (the
/// main thread) — this class holds no lock, matching
/// `AdaptiveQualitySession`.
final class AdaptiveFrameGovernor {
    static let emaAlpha: Float = 0.14
    static let pressureRatio: Float = 1.08
    static let relaxRatio: Float = 0.78
    static let defaultStepDownFrames = 10
    static let defaultStepUpFrames = 45

    private let stepDownThresholdFrames: Int
    private let stepUpThresholdFrames: Int

    private var currentTier: AdaptiveBudgetTier = .full
    private var emaFrameMs: Float = 16.0
    private var overloadedFrames = 0
    private var healthyFrames = 0

    /// The resolved snapshot for the upcoming frame.
    private(set) var currentSnapshot: AdaptiveBudgetSnapshot

    init(stepDownThresholdFrames: Int = defaultStepDownFrames,
         stepUpThresholdFrames: Int = defaultStepUpFrames) {
        self.stepDownThresholdFrames = stepDownThresholdFrames
        self.stepUpThresholdFrames = stepUpThresholdFrames
        self.currentSnapshot = AdaptiveFrameGovernor.snapshot(
            for: .full, emaMs: 16.0, targetMs: 16.67
        )
    }

    func reset() {
        currentTier = .full
        emaFrameMs = 16.0
        overloadedFrames = 0
        healthyFrames = 0
        currentSnapshot = AdaptiveFrameGovernor.snapshot(
            for: .full, emaMs: 16.0, targetMs: 16.67
        )
    }

    /// Record the latest measured frame interval (nanoseconds)
    /// against `targetFps` and return the resolved snapshot for the
    /// upcoming frame. Samples outside 1 ns .. 250 ms are ignored
    /// for the EMA (Android rule) but still resolve a snapshot.
    @discardableResult
    func recordFrameTimeNanos(
        _ frameDurationNanos: Int64,
        targetFps: Float,
        batterySaverEnabled: Bool
    ) -> AdaptiveBudgetSnapshot {
        let safeTargetFps = min(max(targetFps, 24), 144)
        let targetMs: Float = 1000 / safeTargetFps
        if frameDurationNanos >= 1 && frameDurationNanos <= 250_000_000 {
            let sampleMs = Float(frameDurationNanos) / 1_000_000
            emaFrameMs = emaFrameMs * (1 - AdaptiveFrameGovernor.emaAlpha)
                + sampleMs * AdaptiveFrameGovernor.emaAlpha
        }

        if batterySaverEnabled {
            // Battery Saver forces CONSERVE budgets immediately.
            currentTier = .conserve
            overloadedFrames = 0
            healthyFrames = 0
            let snap = AdaptiveFrameGovernor.snapshot(
                for: currentTier, emaMs: emaFrameMs, targetMs: targetMs
            )
            currentSnapshot = snap
            return snap
        }

        let pressureThresholdMs = targetMs * AdaptiveFrameGovernor.pressureRatio
        let relaxThresholdMs = targetMs * AdaptiveFrameGovernor.relaxRatio

        if emaFrameMs > pressureThresholdMs {
            overloadedFrames += 1
            healthyFrames = 0
            if overloadedFrames >= stepDownThresholdFrames
                && currentTier != .conserve {
                currentTier = currentTier == .full ? .balanced : .conserve
                overloadedFrames = 0
            }
        } else if emaFrameMs < relaxThresholdMs {
            healthyFrames += 1
            overloadedFrames = 0
            if healthyFrames >= stepUpThresholdFrames
                && currentTier != .full {
                currentTier = currentTier == .conserve ? .balanced : .full
                healthyFrames = 0
            }
        } else {
            overloadedFrames = max(overloadedFrames - 1, 0)
            healthyFrames = max(healthyFrames - 1, 0)
        }

        let snap = AdaptiveFrameGovernor.snapshot(
            for: currentTier, emaMs: emaFrameMs, targetMs: targetMs
        )
        currentSnapshot = snap
        return snap
    }

    /// Per-frame feed for the Metal world view's frame loop: the
    /// frame interval in seconds (e.g. from `CADisplayLink`
    /// timestamps), converted to nanoseconds. Main thread only.
    @discardableResult
    func recordFrameDurationSeconds(
        _ seconds: Double,
        targetFps: Float,
        batterySaverEnabled: Bool
    ) -> AdaptiveBudgetSnapshot {
        let nanos = Int64((seconds * 1_000_000_000).rounded())
        return recordFrameTimeNanos(
            nanos, targetFps: targetFps,
            batterySaverEnabled: batterySaverEnabled
        )
    }

    /// ~2/sec fallback feed sharing the
    /// `SessionBridge.feedAdaptiveFpsSample` cadence: one FPS sample
    /// becomes one frame-duration sample (1000 / fps ms). Coarse —
    /// see the header note on hysteresis latency at this cadence.
    /// Main thread only.
    @discardableResult
    func recordFpsSample(
        _ fps: Int,
        targetFps: Float,
        batterySaverEnabled: Bool
    ) -> AdaptiveBudgetSnapshot {
        guard fps > 0 else {
            return recordFrameTimeNanos(
                0, targetFps: targetFps,
                batterySaverEnabled: batterySaverEnabled
            )
        }
        let nanos = Int64(1_000_000_000 / fps)
        return recordFrameTimeNanos(
            nanos, targetFps: targetFps,
            batterySaverEnabled: batterySaverEnabled
        )
    }

    private static func snapshot(
        for tier: AdaptiveBudgetTier,
        emaMs: Float,
        targetMs: Float
    ) -> AdaptiveBudgetSnapshot {
        switch tier {
        case .full:
            return AdaptiveBudgetSnapshot(
                tier: tier,
                emaFrameTimeMs: emaMs,
                targetFrameTimeMs: targetMs,
                uploadTimeBudgetNs: 4_000_000,
                maxUploadsPerFrame: 8,
                maxPreloadUploadsPerFrame: 4,
                maxUploadBytesPerFrame: 4 * 1024 * 1024,
                maxCreatePerSync: 28,
                lodScaleMultiplier: 1.0,
                maxParticles: 1536,
                particleStepDivisor: 1,
                distantDiscardBoost: 0,
                preferCompactOpaqueRgb565: false,
                predictivePreloadsAllowed: true
            )
        case .balanced:
            return AdaptiveBudgetSnapshot(
                tier: tier,
                emaFrameTimeMs: emaMs,
                targetFrameTimeMs: targetMs,
                uploadTimeBudgetNs: 1_800_000,
                maxUploadsPerFrame: 4,
                maxPreloadUploadsPerFrame: 2,
                maxUploadBytesPerFrame: 2 * 1024 * 1024,
                maxCreatePerSync: 14,
                lodScaleMultiplier: 0.84,
                maxParticles: 768,
                particleStepDivisor: 2,
                distantDiscardBoost: 1,
                preferCompactOpaqueRgb565: false,
                predictivePreloadsAllowed: true
            )
        case .conserve:
            return AdaptiveBudgetSnapshot(
                tier: tier,
                emaFrameTimeMs: emaMs,
                targetFrameTimeMs: targetMs,
                uploadTimeBudgetNs: 900_000,
                maxUploadsPerFrame: 2,
                maxPreloadUploadsPerFrame: 0,
                maxUploadBytesPerFrame: 1 * 1024 * 1024,
                maxCreatePerSync: 8,
                lodScaleMultiplier: 0.68,
                maxParticles: 384,
                particleStepDivisor: 3,
                distantDiscardBoost: 2,
                preferCompactOpaqueRgb565: true,
                predictivePreloadsAllowed: false
            )
        }
    }
}
