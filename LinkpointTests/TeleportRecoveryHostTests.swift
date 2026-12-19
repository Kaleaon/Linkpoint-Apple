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
    func testSaturatingRoundedIntNeverTraps() {
        // Session 1458: Int(Double) trapped on the
        // retry fallback for a saturated SLurl
        // coordinate and on unclamped waypoint /
        // radar label coordinates.
        XCTAssertEqual(TeleportStore.saturatingRoundedInt(127.6), 128)
        XCTAssertEqual(TeleportStore.saturatingRoundedInt(127.4), 127)
        XCTAssertEqual(TeleportStore.saturatingRoundedInt(1e30), Int.max)
        XCTAssertEqual(TeleportStore.saturatingRoundedInt(-1e30), Int.min)
        XCTAssertEqual(TeleportStore.saturatingRoundedInt(.nan), 0)
        XCTAssertEqual(TeleportStore.saturatingRoundedInt(.infinity), Int.max)
        XCTAssertEqual(TeleportStore.saturatingRoundedInt(-.infinity), Int.min)
        XCTAssertEqual(TeleportStore.saturatingRoundedInt(255), 255)
    }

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

    @MainActor
    func testWaterBlockIsUnknownNotOffline() {
        // Mirror cycle 712 (Android 0b99ce42): access 255 /
        // blank name proves neither online nor offline.
        let store = TeleportStore()
        store.mergeMapBlocks([
            MapSearchTeleportPolicy.MapBlock(
                x: 1000,
                y: 1000,
                name: "Ahern",
                access: 255,
                waterHeight: 20,
                agents: 0
            ),
        ])
        XCTAssertEqual(store.regionHealth(forRegion: "Ahern"), .unknown)
        XCTAssertEqual(store.regionHealth(forRegion: ""), .unknown)
        XCTAssertFalse(
            store.regionHealth(forRegion: "Ahern").showsDestinationBadge
        )
    }

    @MainActor
    func testFreshHeldBlockVerdictsAndStaleDecay() {
        let store = TeleportStore()
        store.mergeMapBlocks([
            MapSearchTeleportPolicy.MapBlock(
                x: 1000,
                y: 1000,
                name: "Ahern",
                access: 13,
                waterHeight: 20,
                agents: 5
            ),
            MapSearchTeleportPolicy.MapBlock(
                x: 1001,
                y: 1000,
                name: "Offline",
                access: 254,
                waterHeight: 20,
                agents: 0
            ),
        ])
        XCTAssertEqual(store.regionHealth(forRegion: "Ahern"), .online)
        XCTAssertEqual(store.regionHealth(forRegion: "Offline"), .offline)
        let stale = Date().addingTimeInterval(121)
        XCTAssertEqual(
            store.regionHealth(forRegion: "Ahern", now: stale),
            .unknown
        )
    }

    @MainActor
    func testHistoryHealthKeyedByRegionHandleNotName() {
        // Same name at two grid positions: each handle gets
        // its own block's verdict, and a handle with no held
        // block stays unknown despite the name matching.
        let store = TeleportStore()
        store.mergeMapBlocks([
            MapSearchTeleportPolicy.MapBlock(
                x: 1000,
                y: 1000,
                name: "Ahern",
                access: 13,
                waterHeight: 20,
                agents: 5
            ),
            MapSearchTeleportPolicy.MapBlock(
                x: 1001,
                y: 1000,
                name: "Ahern",
                access: 254,
                waterHeight: 20,
                agents: 0
            ),
        ])
        let onlineHandle = Int64(bitPattern:
            MapSearchTeleportPolicy.regionHandle(gridX: 1000, gridY: 1000))
        let offlineHandle = Int64(bitPattern:
            MapSearchTeleportPolicy.regionHandle(gridX: 1001, gridY: 1000))
        let unheldHandle = Int64(bitPattern:
            MapSearchTeleportPolicy.regionHandle(gridX: 1002, gridY: 1000))
        XCTAssertEqual(
            store.regionHealth(
                forRegionHandle: onlineHandle,
                regionName: "Ahern"
            ),
            .online
        )
        XCTAssertEqual(
            store.regionHealth(
                forRegionHandle: offlineHandle,
                regionName: "Ahern"
            ),
            .offline
        )
        XCTAssertEqual(
            store.regionHealth(
                forRegionHandle: unheldHandle,
                regionName: "Ahern"
            ),
            .unknown
        )
    }

    @MainActor
    func testRejectedMergeDoesNotRefreshFreshness() {
        let store = TeleportStore()
        store.mergeMapBlocks([
            MapSearchTeleportPolicy.MapBlock(
                x: 1000,
                y: 1000,
                name: "Ahern",
                access: 13,
                waterHeight: 20,
                agents: 5
            ),
        ])
        let fetchedAt = store.worldMapBlocksUpdatedAt
        XCTAssertNotNil(fetchedAt)
        store.mergeMapBlocks([
            MapSearchTeleportPolicy.MapBlock(
                x: 0,
                y: 0,
                name: "",
                access: 255,
                waterHeight: 20,
                agents: 0
            ),
        ])
        XCTAssertEqual(store.worldMapBlocksUpdatedAt, fetchedAt)
    }

    @MainActor
    func testBindSessionResetsMapBlockFreshness() {
        let store = TeleportStore()
        store.mergeMapBlocks([
            MapSearchTeleportPolicy.MapBlock(
                x: 1000,
                y: 1000,
                name: "Ahern",
                access: 13,
                waterHeight: 20,
                agents: 5
            ),
        ])
        XCTAssertNotNil(store.worldMapBlocksUpdatedAt)
        store.bindSession(gridKey: "test-grid", name: "Tester")
        XCTAssertNil(store.worldMapBlocksUpdatedAt)
        XCTAssertEqual(store.regionHealth(forRegion: "Ahern"), .unknown)
    }

    @MainActor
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

    @MainActor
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
