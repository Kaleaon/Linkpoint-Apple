// Mirror cycle 437 (STAGED) — XCTest for SwapChainLifecyclePolicy.
// Mirrors Android SwapChainLifecycleTest (8 tests) in iOS terms.
// Apple proof pending: no Xcode in this sandbox.

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

private final class FakeSwapChain {
    let name: String
    init(_ name: String) { self.name = name }
}

final class SwapChainLifecyclePolicyTests: XCTestCase {
    private var flushResult = true
    private var flushTimeouts: [Int64] = []
    private var destroyed: [FakeSwapChain] = []
    private var scheduledDelays: [Int64] = []
    private var cancelCalls = 0

    private func makePolicy() -> SwapChainLifecyclePolicy<FakeSwapChain> {
        SwapChainLifecyclePolicy(
            flushAndWait: { [self] timeout in
                flushTimeouts.append(timeout)
                return flushResult
            },
            destroySwapChain: { [self] chain in destroyed.append(chain) },
            scheduleDeferredDrain: { [self] delay in
                scheduledDelays.append(delay)
            },
            cancelDeferredDrain: { [self] in cancelCalls += 1 }
        )
    }

    func testSurfaceDestroyedDestroysSynchronouslyWhenFlushSucceeds() {
        let policy = makePolicy()
        let chain = FakeSwapChain("win")
        policy.onSurfaceCreated { chain }
        XCTAssertTrue(policy.onSurfaceDestroyed())
        XCTAssertNil(policy.windowSwapChain)
        XCTAssertEqual(destroyed.map(\.name), ["win"])
        XCTAssertEqual(flushTimeouts,
                       [SwapChainLifecycle.surfaceDestroyFlushTimeoutNs])
        XCTAssertEqual(policy.pendingDestroyCount, 0)
        XCTAssertTrue(scheduledDelays.isEmpty)
    }

    func testSurfaceDestroyedDefersWhenBackendStalled() {
        let policy = makePolicy()
        let chain = FakeSwapChain("win")
        policy.onSurfaceCreated { chain }
        flushResult = false
        XCTAssertFalse(policy.onSurfaceDestroyed())
        XCTAssertNil(policy.windowSwapChain)
        XCTAssertTrue(destroyed.isEmpty)
        XCTAssertEqual(policy.pendingDestroyCount, 1)
        XCTAssertEqual(scheduledDelays, [SwapChainLifecycle.retryDelayMs])
        XCTAssertEqual(policy.drainPending(), 0)
        XCTAssertEqual(scheduledDelays.count, 2)
        flushResult = true
        XCTAssertEqual(policy.drainPending(), 1)
        XCTAssertEqual(destroyed.map(\.name), ["win"])
        XCTAssertFalse(policy.hasPendingDestroy)
        XCTAssertEqual(cancelCalls, 1)
    }

    func testRapidDestroyAndCreateWhileStalledPreservesFIFO() {
        let policy = makePolicy()
        let first = FakeSwapChain("sc1")
        let second = FakeSwapChain("sc2")
        policy.onSurfaceCreated { first }
        flushResult = false
        XCTAssertFalse(policy.onSurfaceDestroyed())
        policy.onSurfaceCreated { second }
        XCTAssertTrue(policy.windowSwapChain === second)
        XCTAssertEqual(policy.pendingDestroyCount, 1)
        XCTAssertFalse(policy.onSurfaceDestroyed())
        XCTAssertNil(policy.windowSwapChain)
        XCTAssertEqual(policy.pendingDestroyCount, 2)
        XCTAssertTrue(destroyed.isEmpty)
        flushResult = true
        XCTAssertEqual(policy.drainPending(), 2)
        XCTAssertEqual(destroyed.map(\.name), ["sc1", "sc2"])
        XCTAssertEqual(policy.pendingDestroyCount, 0)
    }

    func testDuplicateSurfaceCreatedRetiresPreviousWindowChain() {
        let policy = makePolicy()
        let first = FakeSwapChain("sc1")
        let second = FakeSwapChain("sc2")
        policy.onSurfaceCreated { first }
        policy.onSurfaceCreated { second }
        XCTAssertTrue(policy.windowSwapChain === second)
        XCTAssertEqual(destroyed.map(\.name), ["sc1"])
    }

    func testHeadlessCreatedLazilyOnlyWhenWindowAbsent() {
        let policy = makePolicy()
        let window = FakeSwapChain("win1")
        let headless = FakeSwapChain("headless-1")
        let secondWindow = FakeSwapChain("win2")
        policy.onSurfaceCreated { window }
        XCTAssertNil(policy.ensureHeadlessSwapChain { headless })
        XCTAssertTrue(policy.onSurfaceDestroyed())
        XCTAssertEqual(destroyed.map(\.name), ["win1"])
        XCTAssertTrue(policy.ensureHeadlessSwapChain { headless } === headless)
        XCTAssertTrue(policy.headlessSwapChain === headless)
        flushResult = false
        policy.onSurfaceCreated { secondWindow }
        XCTAssertTrue(policy.windowSwapChain === secondWindow)
        XCTAssertNil(policy.headlessSwapChain)
        XCTAssertEqual(policy.pendingDestroyCount, 1)
        flushResult = true
        XCTAssertEqual(policy.drainPending(), 1)
        XCTAssertEqual(destroyed.map(\.name), ["win1", "headless-1"])
    }

    func testDestroyAllCancelsAndDestroysEverything() {
        let policy = makePolicy()
        let first = FakeSwapChain("sc1")
        let headless = FakeSwapChain("headless")
        let second = FakeSwapChain("sc2")
        policy.onSurfaceCreated { first }
        flushResult = false
        XCTAssertFalse(policy.onSurfaceDestroyed())
        _ = policy.ensureHeadlessSwapChain { headless }
        policy.onSurfaceCreated { second }
        // Headless moved to pending when second was created stalled.
        XCTAssertEqual(policy.pendingDestroyCount, 2)
        policy.destroyAll()
        XCTAssertEqual(cancelCalls, 1)
        XCTAssertNil(policy.windowSwapChain)
        XCTAssertNil(policy.headlessSwapChain)
        XCTAssertEqual(policy.pendingDestroyCount, 0)
        XCTAssertEqual(Set(destroyed.map(\.name)),
                       Set(["sc1", "headless", "sc2"]))
        XCTAssertEqual(destroyed.count, 3)
    }

    func testDefaultTimeoutWellBelowFiveSecondThreshold() {
        XCTAssertGreaterThan(
            SwapChainLifecycle.surfaceDestroyFlushTimeoutNs, 0
        )
        XCTAssertLessThanOrEqual(
            SwapChainLifecycle.surfaceDestroyFlushTimeoutNs, 2_500_000_000
        )
        XCTAssertEqual(SwapChainLifecycle.probeFlushTimeoutNs, 2_000_000)
        XCTAssertEqual(SwapChainLifecycle.retryDelayMs, 50)
    }

    func testFrameGateDecisions() {
        XCTAssertFalse(SwapChainFrameGate.shouldRunFrame(
            started: false, destroyed: false
        ))
        XCTAssertFalse(SwapChainFrameGate.shouldRunFrame(
            started: true, destroyed: true
        ))
        XCTAssertTrue(SwapChainFrameGate.shouldRunFrame(
            started: true, destroyed: false
        ))
        XCTAssertTrue(SwapChainFrameGate.notifyAdaptiveVsyncOnSkippedFrame(
            adaptiveVsync: true, batterySaverEnabled: false,
            cubemapCaptureActive: false
        ))
        XCTAssertFalse(SwapChainFrameGate.notifyAdaptiveVsyncOnSkippedFrame(
            adaptiveVsync: true, batterySaverEnabled: true,
            cubemapCaptureActive: false
        ))
        XCTAssertFalse(SwapChainFrameGate.notifyAdaptiveVsyncOnSkippedFrame(
            adaptiveVsync: true, batterySaverEnabled: false,
            cubemapCaptureActive: true
        ))
        XCTAssertEqual(SwapChainFrameGate.headlessWarmupDt(
            lastWarmupNs: 0, frameNs: 123
        ), 0.05)
        XCTAssertEqual(SwapChainFrameGate.windowFrameDt(
            lastFrameNs: 0, frameNs: 123
        ), 0.016)
    }
}
