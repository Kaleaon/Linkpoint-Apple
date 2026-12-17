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
}
