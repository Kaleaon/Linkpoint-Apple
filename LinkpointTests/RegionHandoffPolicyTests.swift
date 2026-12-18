// Mirror cycle 735 (iOS): XCTest for the region-handoff
// deduplication policy (Android 4fb2c978 cross-back fix).
// UNVERIFIED-ON-APPLE (no Xcode in this sandbox).
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class RegionHandoffPolicyTests: XCTestCase {
    private let targetA = RegionHandoffTarget(
        ip: "10.0.0.1", port: 13000, seedCapability: "seed-a"
    )
    private let targetB = RegionHandoffTarget(
        ip: "10.0.0.2", port: 13001, seedCapability: "seed-b"
    )

    private func startedToken(
        _ decision: RegionHandoffDecision,
        file: StaticString = #filePath,
        line: UInt = #line
    ) -> (token: RegionHandoffToken, cancelledPrior: RegionHandoffTarget?) {
        guard case let .started(token, cancelledPrior) = decision else {
            XCTFail("expected started, got \(decision)", file: file, line: line)
            return (
                RegionHandoffToken(target: targetA, generation: -1, resetGeneration: -1),
                nil
            )
        }
        return (token, cancelledPrior)
    }

    func testDuplicateInFlightSuppressedAcrossTransportsAndKinds() {
        var policy = RegionHandoffPolicy()
        policy.recordActiveDestination(targetA)
        _ = startedToken(policy.submit(
            target: targetB, kind: .crossedRegion, transport: .udp
        ))
        XCTAssertEqual(
            policy.submit(target: targetB, kind: .teleportFinish, transport: .eventQueue),
            .suppressed(reason: .inFlight)
        )
        XCTAssertEqual(policy.inFlightDestination, targetB)
        XCTAssertEqual(policy.activeDestination, targetA)
    }

    func testAlreadyActiveSuppressedOnlyWhenNothingInFlight() {
        var policy = RegionHandoffPolicy()
        policy.recordActiveDestination(targetA)
        XCTAssertEqual(
            policy.submit(target: targetA, kind: .crossedRegion, transport: .udp),
            .suppressed(reason: .alreadyActive)
        )
        XCTAssertNil(policy.inFlightDestination)
    }

    /// The Android 4fb2c978 contract: crossing back to the
    /// recorded active origin while the handoff away from it
    /// is still in flight must start (cancelling the
    /// superseded handoff), or the session is stranded because
    /// the reliable packet is never redelivered.
    func testCrossBackToActiveOriginWhileInFlightStarts() {
        var policy = RegionHandoffPolicy()
        policy.recordActiveDestination(targetA)
        let first = startedToken(policy.submit(
            target: targetB, kind: .crossedRegion, transport: .udp
        ))
        XCTAssertNil(first.cancelledPrior)

        let crossBack = startedToken(policy.submit(
            target: targetA, kind: .crossedRegion, transport: .eventQueue
        ))
        XCTAssertEqual(crossBack.cancelledPrior, targetB)
        XCTAssertEqual(policy.inFlightDestination, targetA)

        // The superseded attempt completing late (cancelled)
        // must not clear the cross-back slot or record B.
        policy.complete(token: first.token, succeeded: false)
        XCTAssertEqual(policy.inFlightDestination, targetA)
        XCTAssertEqual(policy.activeDestination, targetA)

        policy.complete(token: crossBack.token, succeeded: true)
        XCTAssertNil(policy.inFlightDestination)
        XCTAssertEqual(policy.activeDestination, targetA)

        // Late duplicate after completion is already-active.
        XCTAssertEqual(
            policy.submit(target: targetA, kind: .teleportFinish, transport: .udp),
            .suppressed(reason: .alreadyActive)
        )
    }

    func testFailedHandoffClearsOwnSlotSoRetryProceeds() {
        var policy = RegionHandoffPolicy()
        policy.recordActiveDestination(targetA)
        let first = startedToken(policy.submit(
            target: targetB, kind: .teleportFinish, transport: .eventQueue
        ))
        policy.complete(token: first.token, succeeded: false)
        XCTAssertNil(policy.inFlightDestination)
        XCTAssertEqual(policy.activeDestination, targetA)

        let retry = startedToken(policy.submit(
            target: targetB, kind: .teleportFinish, transport: .udp
        ))
        XCTAssertNil(retry.cancelledPrior)
        policy.complete(token: retry.token, succeeded: true)
        XCTAssertEqual(policy.activeDestination, targetB)
    }

    func testStaleClearNeverTouchesNewerSlot() {
        var policy = RegionHandoffPolicy()
        policy.recordActiveDestination(targetA)
        let first = startedToken(policy.submit(
            target: targetB, kind: .crossedRegion, transport: .udp
        ))
        let second = startedToken(policy.submit(
            target: targetA, kind: .crossedRegion, transport: .udp
        ))
        policy.clearInFlight(token: first.token)
        XCTAssertEqual(policy.inFlightDestination, targetA)
        policy.clearInFlight(token: second.token)
        XCTAssertNil(policy.inFlightDestination)
    }

    func testResetStaleCompletionDoesNotResurrect() {
        var policy = RegionHandoffPolicy()
        policy.recordActiveDestination(targetA)
        let first = startedToken(policy.submit(
            target: targetB, kind: .crossedRegion, transport: .udp
        ))
        XCTAssertEqual(policy.reset(), targetB)
        XCTAssertNil(policy.activeDestination)
        XCTAssertNil(policy.inFlightDestination)

        policy.complete(token: first.token, succeeded: true)
        XCTAssertNil(policy.activeDestination)
        XCTAssertNil(policy.inFlightDestination)

        // A fresh handoff after reset proceeds normally.
        let fresh = startedToken(policy.submit(
            target: targetB, kind: .crossedRegion, transport: .udp
        ))
        policy.complete(token: fresh.token, succeeded: true)
        XCTAssertEqual(policy.activeDestination, targetB)
    }

    func testDifferentSeedCapabilityIsDifferentDestination() {
        var policy = RegionHandoffPolicy()
        policy.recordActiveDestination(targetA)
        let reseeded = RegionHandoffTarget(
            ip: targetA.ip, port: targetA.port, seedCapability: "seed-a2"
        )
        let decision = startedToken(policy.submit(
            target: reseeded, kind: .teleportFinish, transport: .eventQueue
        ))
        XCTAssertNil(decision.cancelledPrior)
        XCTAssertEqual(policy.inFlightDestination, reseeded)
    }

    /// Session 1502 host wiring: TeleportStore owns the
    /// policy, suppresses arrivals with no active session,
    /// and bind/logout resets keep stale completions from
    /// resurrecting an active destination.
    @MainActor
    func testTeleportStoreHostOwnsPolicyAcrossSessionBoundary() {
        let store = TeleportStore()
        XCTAssertEqual(
            store.submitRegionHandoff(
                target: targetB, kind: .crossedRegion, transport: .udp
            ),
            .suppressed(reason: .noActiveSession)
        )
        store.recordRegionHandoffActiveDestination(targetA)
        XCTAssertNil(store.regionHandoffActiveDestination)

        store.bindSession(gridKey: "test-grid", name: "Tester")
        store.recordRegionHandoffActiveDestination(targetA)
        XCTAssertEqual(store.regionHandoffActiveDestination, targetA)
        let started = startedToken(store.submitRegionHandoff(
            target: targetB, kind: .teleportFinish, transport: .eventQueue
        ))
        XCTAssertNil(started.cancelledPrior)
        XCTAssertEqual(store.regionHandoffInFlightDestination, targetB)
        XCTAssertEqual(
            store.submitRegionHandoff(
                target: targetB, kind: .crossedRegion, transport: .udp
            ),
            .suppressed(reason: .inFlight)
        )

        store.resetForLogout()
        XCTAssertNil(store.regionHandoffActiveDestination)
        XCTAssertNil(store.regionHandoffInFlightDestination)
        store.completeRegionHandoff(token: started.token, succeeded: true)
        XCTAssertNil(store.regionHandoffActiveDestination)
        XCTAssertEqual(
            store.submitRegionHandoff(
                target: targetB, kind: .crossedRegion, transport: .udp
            ),
            .suppressed(reason: .noActiveSession)
        )
    }
}
