// Session 1422: XCTest for the TeleportRecoveryPolicy host
// wiring in TeleportStore (G-692-1). UNVERIFIED-ON-APPLE
// (no Xcode in this sandbox).
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class TeleportRecoveryHostTests: XCTestCase {
    @MainActor
    func testClientOfflineTeleportRaisesRecoverySheet() {
        let store = TeleportStore()
        store.teleportToRegion(name: "Ahern", x: 128, y: 128, z: 30)
        XCTAssertEqual(store.teleportRecovery.sheet?.code, .clientOffline)
        XCTAssertEqual(store.teleportRecovery.sheet?.region, "Ahern")
        XCTAssertEqual(store.teleportRecovery.sheet?.coordsText, "(128, 128, 30)")
        XCTAssertEqual(store.teleportRecovery.sheet?.attempt, 1)
        XCTAssertNil(store.teleportRecovery.sheet?.attemptLabel)
        XCTAssertEqual(store.teleportSession?.phase, .failed)
    }

    @MainActor
    func testDismissClearsSheetOnly() {
        let store = TeleportStore()
        store.teleportToRegion(name: "Ahern", x: 128, y: 128, z: 30)
        XCTAssertNotNil(store.teleportRecovery.sheet)
        store.dismissTeleportRecovery()
        XCTAssertNil(store.teleportRecovery.sheet)
        XCTAssertEqual(store.teleportSession?.phase, .failed)
    }

    @MainActor
    func testNewDispatchSupersedesSheet() {
        let store = TeleportStore()
        store.teleportToRegion(name: "Ahern", x: 128, y: 128, z: 30)
        XCTAssertNotNil(store.teleportRecovery.sheet)
        _ = store.startTeleportSession(destination: "Elsewhere")
        XCTAssertNil(store.teleportRecovery.sheet)
    }

    @MainActor
    func testHeldHealthDataAbsentWithoutMapBlocks() {
        let store = TeleportStore()
        XCTAssertNil(store.heldRegionHealthData(forRegion: "Ahern"))
    }

    @MainActor
    func testRegionHealthUnknownWithoutMapBlocks() {
        // Session 1446: no held map data, no badge verdict.
        let store = TeleportStore()
        XCTAssertEqual(store.regionHealth(forRegion: "Ahern"), .unknown)
        XCTAssertFalse(
            store.regionHealth(forRegion: "Ahern").showsDestinationBadge
        )
    }

    func testDestinationBadgeOnlyForProvenHealth() {
        XCTAssertTrue(TeleportRegionHealth.online.showsDestinationBadge)
        XCTAssertTrue(TeleportRegionHealth.full.showsDestinationBadge)
        XCTAssertTrue(TeleportRegionHealth.offline.showsDestinationBadge)
        XCTAssertFalse(TeleportRegionHealth.unknown.showsDestinationBadge)
    }

    func testFailureReasonsCoverEveryCode() {
        XCTAssertEqual(
            TeleportStore.teleportRecoveryFailureReason(.clientOffline),
            "Not connected to Second Life"
        )
        XCTAssertEqual(
            TeleportStore.teleportRecoveryFailureReason(.regionOffline),
            "Region is offline"
        )
        XCTAssertEqual(
            TeleportStore.teleportRecoveryFailureReason(.regionFull),
            "Destination region is full"
        )
        XCTAssertEqual(
            TeleportStore.teleportRecoveryFailureReason(.transferTimeout),
            "Teleport failed"
        )
        XCTAssertEqual(
            TeleportStore.teleportRecoveryFailureReason(.regionUnreachable),
            "Teleport failed"
        )
    }

    @MainActor
    func testClientOfflineRetryDoesNotDispatch() {
        let store = TeleportStore()
        store.teleportToRegion(name: "Ahern", x: 128, y: 128, z: 30)
        XCTAssertFalse(store.retryTeleportRecovery())
        XCTAssertEqual(store.teleportRecovery.sheet?.code, .clientOffline)
        XCTAssertEqual(store.teleportRecovery.sheet?.attempt, 1)
    }

    @MainActor
    func testClientOfflineHomeUnavailable() {
        let store = TeleportStore()
        store.teleportToRegion(name: "Ahern", x: 128, y: 128, z: 30)
        XCTAssertFalse(store.teleportHomeFromRecovery())
        XCTAssertNotNil(store.teleportRecovery.sheet)
    }

    @MainActor
    func testRetryIncrementsAttemptWhenRegionStillOffline() {
        let store = TeleportStore()
        store.bindSession(gridKey: "test-grid", name: "Tester")
        store.mergeMapBlocks([
            MapSearchTeleportPolicy.MapBlock(
                x: 1000,
                y: 1000,
                name: "Ahern",
                access: 254,
                waterHeight: 20,
                agents: 0
            ),
        ])
        store.teleportToRegion(name: "Ahern", x: 64, y: 32, z: 30)
        XCTAssertEqual(store.teleportRecovery.sheet?.code, .regionOffline)
        XCTAssertEqual(store.teleportRecovery.sheet?.attempt, 1)
        XCTAssertTrue(store.retryTeleportRecovery())
        XCTAssertEqual(store.teleportRecovery.sheet?.code, .regionOffline)
        XCTAssertEqual(store.teleportRecovery.sheet?.attempt, 2)
        XCTAssertEqual(store.teleportRecovery.sheet?.attemptLabel, "ATTEMPT #2")
        XCTAssertEqual(store.teleportRecovery.sheet?.coordsText, "(64, 32, 30)")
    }

    func testParseRecoveryCoords() {
        let parsed = TeleportStore.parseRecoveryCoords("(64, 32, 30)")
        XCTAssertEqual(parsed.x, 64)
        XCTAssertEqual(parsed.y, 32)
        XCTAssertEqual(parsed.z, 30)
        let absent = TeleportStore.parseRecoveryCoords(nil)
        XCTAssertEqual(absent.x, 128)
        XCTAssertEqual(absent.y, 128)
        XCTAssertEqual(absent.z, 30)
        let garbage = TeleportStore.parseRecoveryCoords("nowhere")
        XCTAssertEqual(garbage.x, 128)
    }

    func testGenuineFailureRecoveryCodeMapping() {
        XCTAssertEqual(
            TeleportRecoveryPolicy.recoveryCode(
                forClassifiedReasonCode: TeleportFailurePolicy.codeNoResponse
            ),
            .transferTimeout
        )
        XCTAssertEqual(
            TeleportRecoveryPolicy.recoveryCode(
                forClassifiedReasonCode: TeleportFailurePolicy.codeNoHost
            ),
            .regionUnreachable
        )
        XCTAssertEqual(
            TeleportRecoveryPolicy.recoveryCode(
                forClassifiedReasonCode: TeleportFailurePolicy.codeRegionFull
            ),
            .regionFull
        )
        XCTAssertNil(
            TeleportRecoveryPolicy.recoveryCode(
                forClassifiedReasonCode: TeleportFailurePolicy.codeAccessDenied
            )
        )
        XCTAssertNil(
            TeleportRecoveryPolicy.recoveryCode(
                forClassifiedReasonCode: nil
            )
        )
    }

    @MainActor
    func testCoreTeleportFailedRaisesRecoverySheetOnce() {
        let store = TeleportStore()
        let failed = TeleportSessionState(
            destination: "Ahern (64, 32, 30)",
            target: .namedRegion(
                regionName: "Ahern",
                x: 64,
                y: 32,
                z: 30
            ),
            phase: .failed,
            error: "no_response"
        )
        store.applyCoreTeleportSession(failed)
        XCTAssertEqual(store.teleportRecovery.sheet?.code, .transferTimeout)
        XCTAssertEqual(store.teleportRecovery.sheet?.region, "Ahern")
        XCTAssertEqual(store.teleportRecovery.sheet?.coordsText, "(64, 32, 30)")
        XCTAssertEqual(store.teleportRecovery.sheet?.attempt, 1)
        store.dismissTeleportRecovery()
        store.applyCoreTeleportSession(failed)
        XCTAssertNil(store.teleportRecovery.sheet)
    }

    @MainActor
    func testCoreAccessDeniedFailureRaisesNoSheet() {
        let store = TeleportStore()
        store.applyCoreTeleportSession(TeleportSessionState(
            destination: "Ahern (64, 32, 30)",
            target: .namedRegion(
                regionName: "Ahern",
                x: 64,
                y: 32,
                z: 30
            ),
            phase: .failed,
            error: "access_denied"
        ))
        XCTAssertNil(store.teleportRecovery.sheet)
        XCTAssertEqual(store.teleportSession?.phase, .failed)
    }
}
