// LinkpointTests — Pure-Swift unit tests for FreezeFrameClock simulation gating,
// one-shot resume edge, and automatic-unfreeze policy.

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class FreezeFrameClockTests: XCTestCase {
    func testAdvanceWhenRunningAccumulatesElapsedAndEnvTime() {
        var clock = FreezeFrameClock()
        XCTAssertEqual(clock.elapsedSeconds, 0, accuracy: 1e-6)
        XCTAssertEqual(clock.envTimeSeconds, 0, accuracy: 1e-6)

        let dt1 = clock.advance(dtSeconds: 0.016, frozen: false)
        XCTAssertEqual(dt1, 0.016, accuracy: 1e-6)
        XCTAssertEqual(clock.elapsedSeconds, 0.016, accuracy: 1e-6)
        XCTAssertEqual(clock.envTimeSeconds, 0.016, accuracy: 1e-6)

        let dt2 = clock.advance(dtSeconds: 0.032, frozen: false)
        XCTAssertEqual(dt2, 0.032, accuracy: 1e-6)
        XCTAssertEqual(clock.elapsedSeconds, 0.048, accuracy: 1e-6)
        XCTAssertEqual(clock.envTimeSeconds, 0.048, accuracy: 1e-6)
    }

    func testAdvanceClampsNegativeAndNonFiniteDeltas() {
        var clock = FreezeFrameClock()
        XCTAssertEqual(clock.advance(dtSeconds: -0.5, frozen: false), 0, accuracy: 1e-6)
        XCTAssertEqual(clock.advance(dtSeconds: .nan, frozen: false), 0, accuracy: 1e-6)
        XCTAssertEqual(clock.advance(dtSeconds: .infinity, frozen: false), 0, accuracy: 1e-6)
        XCTAssertEqual(clock.elapsedSeconds, 0, accuracy: 1e-6)
        XCTAssertEqual(clock.envTimeSeconds, 0, accuracy: 1e-6)
    }

    func testAdvanceWhileFrozenReturnsZeroAndHoldsClocks() {
        var clock = FreezeFrameClock()
        _ = clock.advance(dtSeconds: 1.25, frozen: false)

        let frozenDt1 = clock.advance(dtSeconds: 0.016, frozen: true)
        let frozenDt2 = clock.advance(dtSeconds: 0.5, frozen: true)

        XCTAssertEqual(frozenDt1, 0, accuracy: 1e-6)
        XCTAssertEqual(frozenDt2, 0, accuracy: 1e-6)
        XCTAssertEqual(clock.elapsedSeconds, 1.25, accuracy: 1e-6)
        XCTAssertEqual(clock.envTimeSeconds, 1.25, accuracy: 1e-6)
    }

    func testConsumeResumeEdgeFiresExactlyOnceOnUnfreeze() {
        var clock = FreezeFrameClock()

        // Running without prior freeze -> false
        XCTAssertFalse(clock.consumeResumeEdge(frozen: false))

        // Enter frozen -> still false
        _ = clock.advance(dtSeconds: 0.016, frozen: true)
        XCTAssertFalse(clock.consumeResumeEdge(frozen: true))

        // Transition frozen -> running -> true once, then false
        XCTAssertTrue(clock.consumeResumeEdge(frozen: false))
        XCTAssertFalse(clock.consumeResumeEdge(frozen: false))

        // Second freeze/unfreeze cycle fires again exactly once
        XCTAssertFalse(clock.consumeResumeEdge(frozen: true))
        XCTAssertTrue(clock.consumeResumeEdge(frozen: false))
        XCTAssertFalse(clock.consumeResumeEdge(frozen: false))
    }

    func testShouldAutoUnfreezePolicyCoversAllSafetyTriggers() {
        XCTAssertFalse(FreezeFrameClock.shouldAutoUnfreeze())
        XCTAssertTrue(FreezeFrameClock.shouldAutoUnfreeze(regionChanged: true))
        XCTAssertTrue(FreezeFrameClock.shouldAutoUnfreeze(videoRecordingStarting: true))
        XCTAssertTrue(FreezeFrameClock.shouldAutoUnfreeze(teleportActive: true))
        XCTAssertTrue(FreezeFrameClock.shouldAutoUnfreeze(sessionDisconnected: true))
        XCTAssertTrue(
            FreezeFrameClock.shouldAutoUnfreeze(
                regionChanged: true,
                videoRecordingStarting: true,
                teleportActive: true,
                sessionDisconnected: true
            )
        )
    }
}
