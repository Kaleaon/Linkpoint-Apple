// Linkpoint for iOS — SwapChain lifecycle policy
// (mirror cycle 437, STAGED behind the s896 execution-risk flag).
//
// Swift translation of Android PR81 merge
// 9737634631e44c7aa0b0292ea4123ee982c18e0c "fix(world): prevent ANR
// in WorldRenderer.surfaceDestroyed via bounded SwapChain teardown
// and beginFrame gating" (3 files, +638/-179, shell-only, zero
// core/base). Pure, testable policy core; landing wires it to the
// iOS Filament/Metal renderer — the shell has no live CAMetalLayer
// SwapChain wiring yet, so none is faked here.
//
// iOS parameters (translation, never an Android copy):
// - No SurfaceHolder / ANR threshold: the analogues are the single
//   window's scene disconnect, SwiftUI view dismantle, and
//   CAMetalLayer detach, plus willResignActive / didEnterBackground
//   under strict lifecycle limits — Metal work must not be
//   submitted from the background, so the CADisplayLink stops and
//   the window SwapChain retires through this same bounded path.
// - Filament destroySwapChain flushes unbounded on every platform;
//   the bounded flushAndWait probe, immediate clear, FIFO deferred
//   queue, and 50 ms main-runloop retry carry over verbatim. The
//   retained SwapChain keeps its CAMetalLayer/drawable alive until
//   destruction, the analogue of Android's ANativeWindow retain.
// - Touch / safe areas: a bounds/safe-area change that recreates
//   the layer goes through onSurfaceCreated, which retires any
//   stale window/headless chain first; rotation never submits a
//   frame to a cleared chain because the clear is immediate.
// - Headless 1x1 warmup chain: foreground-only on iOS (no
//   background GPU execution); ensure/retire semantics verbatim.
// - beginFrame gating verbatim: update() and frame counting happen
//   only inside a successful beginFrame, endFrame always runs
//   (defer), and a skipped frame enqueues no uploads.

import Foundation

enum SwapChainLifecycle {
    /// Bounded flush budget on surface/layer teardown (1.2 s,
    /// well below Android's 5 s ANR line; on iOS it bounds the
    /// scene-disconnect / backgrounding path the same way).
    static let surfaceDestroyFlushTimeoutNs: Int64 = 1_200_000_000
    /// Short probe for headless retirement / deferred drains (2 ms).
    static let probeFlushTimeoutNs: Int64 = 2_000_000
    /// Main-runloop retry cadence while the backend is stalled.
    static let retryDelayMs: Int64 = 50
}

/// Bounded SwapChain creation / teardown / deferred reclamation.
/// All calls on the Filament engine thread (the main thread).
final class SwapChainLifecyclePolicy<Chain: AnyObject> {
    private let flushAndWait: (Int64) -> Bool
    private let destroySwapChain: (Chain) -> Void
    private let scheduleDeferredDrain: (Int64) -> Void
    private let cancelDeferredDrain: () -> Void
    private let surfaceDestroyFlushTimeoutNs: Int64
    private let probeFlushTimeoutNs: Int64
    private let retryDelayMs: Int64

    private(set) var windowSwapChain: Chain?
    private(set) var headlessSwapChain: Chain?
    private var pendingDestroy: [Chain] = []
    private var drainScheduled = false

    var pendingDestroyCount: Int { pendingDestroy.count }
    var hasPendingDestroy: Bool { !pendingDestroy.isEmpty }

    init(
        flushAndWait: @escaping (Int64) -> Bool,
        destroySwapChain: @escaping (Chain) -> Void,
        scheduleDeferredDrain: @escaping (Int64) -> Void = { _ in },
        cancelDeferredDrain: @escaping () -> Void = {},
        surfaceDestroyFlushTimeoutNs: Int64 =
            SwapChainLifecycle.surfaceDestroyFlushTimeoutNs,
        probeFlushTimeoutNs: Int64 =
            SwapChainLifecycle.probeFlushTimeoutNs,
        retryDelayMs: Int64 = SwapChainLifecycle.retryDelayMs
    ) {
        self.flushAndWait = flushAndWait
        self.destroySwapChain = destroySwapChain
        self.scheduleDeferredDrain = scheduleDeferredDrain
        self.cancelDeferredDrain = cancelDeferredDrain
        self.surfaceDestroyFlushTimeoutNs = surfaceDestroyFlushTimeoutNs
        self.probeFlushTimeoutNs = probeFlushTimeoutNs
        self.retryDelayMs = retryDelayMs
    }

    /// Layer attach / scene connect: retire headless and any stale
    /// window chain (bounded), opportunistically drain pending,
    /// then create the new window chain.
    @discardableResult
    func onSurfaceCreated(createWindowSwapChain: () -> Chain) -> Chain {
        retireHeadlessSwapChain()
        if let previous = windowSwapChain {
            windowSwapChain = nil
            _ = retireSwapChain(previous, surfaceDestroyFlushTimeoutNs)
        }
        if !pendingDestroy.isEmpty {
            _ = drainPending(probeFlushTimeoutNs)
        }
        let created = createWindowSwapChain()
        windowSwapChain = created
        return created
    }

    /// Layer detach / scene disconnect / backgrounding: clear the
    /// window chain immediately so no future frame targets it.
    /// True if destroyed synchronously (or none active), false if
    /// deferred behind a stalled backend.
    @discardableResult
    func onSurfaceDestroyed() -> Bool {
        guard let current = windowSwapChain else { return true }
        windowSwapChain = nil
        return retireSwapChain(current, surfaceDestroyFlushTimeoutNs)
    }

    /// Lazy 1x1 headless chain for foreground warmup; nil while a
    /// window chain is active or creation fails.
    func ensureHeadlessSwapChain(
        createHeadlessSwapChain: () -> Chain?
    ) -> Chain? {
        if windowSwapChain != nil { return nil }
        if let existing = headlessSwapChain { return existing }
        let created = createHeadlessSwapChain()
        headlessSwapChain = created
        return created
    }

    @discardableResult
    func retireHeadlessSwapChain() -> Bool {
        guard let current = headlessSwapChain else { return true }
        headlessSwapChain = nil
        return retireSwapChain(current, probeFlushTimeoutNs)
    }

    /// Reclaim deferred chains FIFO; returns how many were
    /// destroyed. A failed probe reschedules the retry.
    @discardableResult
    func drainPending(_ timeoutNs: Int64? = nil) -> Int {
        drainScheduled = false
        if pendingDestroy.isEmpty { return 0 }
        if !flushAndWait(timeoutNs ?? probeFlushTimeoutNs) {
            scheduleDrainIfNeeded()
            return 0
        }
        var destroyedCount = 0
        while !pendingDestroy.isEmpty {
            destroySwapChain(pendingDestroy.removeFirst())
            destroyedCount += 1
        }
        cancelDeferredDrain()
        return destroyedCount
    }

    /// Final teardown after the engine's own flushAndWait:
    /// cancel retries, destroy headless, window, then pending FIFO.
    func destroyAll() {
        cancelDeferredDrain()
        drainScheduled = false
        if let headless = headlessSwapChain { destroySwapChain(headless) }
        headlessSwapChain = nil
        if let window = windowSwapChain { destroySwapChain(window) }
        windowSwapChain = nil
        while !pendingDestroy.isEmpty {
            destroySwapChain(pendingDestroy.removeFirst())
        }
    }

    private func retireSwapChain(_ chain: Chain, _ timeoutNs: Int64) -> Bool {
        // Never jump the FIFO queue: if anything is already
        // pending, this chain queues behind it without a probe.
        if pendingDestroy.isEmpty && flushAndWait(timeoutNs) {
            destroySwapChain(chain)
            return true
        }
        pendingDestroy.append(chain)
        scheduleDrainIfNeeded()
        return false
    }

    private func scheduleDrainIfNeeded() {
        if !drainScheduled && !pendingDestroy.isEmpty {
            drainScheduled = true
            scheduleDeferredDrain(retryDelayMs)
        }
    }
}

/// beginFrame gating decisions from Android WorldRenderer.doFrame.
enum SwapChainFrameGate {
    /// Frame loop entry: nothing runs before start or after destroy.
    static func shouldRunFrame(started: Bool, destroyed: Bool) -> Bool {
        started && !destroyed
    }

    /// A skipped beginFrame (backend busy) must not run update(),
    /// must not count as a rendered frame, and enqueues no uploads;
    /// adaptive vsync is notified only in adaptive mode with the
    /// battery saver off and no cubemap capture override.
    static func notifyAdaptiveVsyncOnSkippedFrame(
        adaptiveVsync: Bool,
        batterySaverEnabled: Bool,
        cubemapCaptureActive: Bool
    ) -> Bool {
        adaptiveVsync && !batterySaverEnabled && !cubemapCaptureActive
    }

    /// Headless warmup delta: first pump 0.05 s, then clamped
    /// 0...0.25 s. Window frame delta: first frame 0.016 s, then
    /// clamped 0...0.1 s. (Verbatim Android constants.)
    static func headlessWarmupDt(lastWarmupNs: Int64, frameNs: Int64) -> Float {
        if lastWarmupNs == 0 { return 0.05 }
        return min(max(Float(frameNs - lastWarmupNs) / 1e9, 0), 0.25)
    }

    static func windowFrameDt(lastFrameNs: Int64, frameNs: Int64) -> Float {
        if lastFrameNs == 0 { return 0.016 }
        return min(max(Float(frameNs - lastFrameNs) / 1e9, 0), 0.1)
    }
}
