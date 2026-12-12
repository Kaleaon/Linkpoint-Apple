// XCTest goldens for SystemDialogPolicy.swift (mirror
// cycle 470, Android PR #236 merge 5fd69719), mirroring
// Android SystemDialogAndCsubTest.
// UNVERIFIED-ON-APPLE: no Xcode on the Linux VM.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class SystemDialogPolicyTests: XCTestCase {
    private func alert(id: String, title: String, body: String = "",
                       kind: NotificationKind = .simulatorAlert,
                       status: NotificationStatus = .unread) -> NotificationRecord {
        NotificationRecord(id: id, category: .alerts, kind: kind,
                           title: title, body: body, timestampMs: 0,
                           status: status)
    }

    func testRegionRestartDetectorIdentifiesRestartAndShutdownAlertsOnly() {
        XCTAssertTrue(RegionRestartAlertDetector.isRegionRestartAlert(
            alert(id: "a", title: "Region restart in 5 minutes")
        ))
        XCTAssertTrue(RegionRestartAlertDetector.isRegionRestartAlert(
            alert(id: "b", title: "Simulator", body: "Shutting down for maintenance")
        ))
        XCTAssertTrue(RegionRestartAlertDetector.isRegionRestartAlert(
            alert(id: "c", title: "Rolling restart scheduled")
        ))
        XCTAssertFalse(RegionRestartAlertDetector.isRegionRestartAlert(
            alert(id: "d", title: "Welcome to the region")
        ))
        XCTAssertFalse(RegionRestartAlertDetector.isRegionRestartAlert(
            alert(id: "e", title: "Region restart", kind: .offer)
        ))
        XCTAssertEqual(RegionRestartAlertDetector.restartPatterns.count, 12)
    }

    func testQueuePrioritizesAllEightMomentsDeterministically() {
        let queue = SystemDialogQueueBuilder.buildQueue(
            scriptPermissions: [
                ScriptPermissionMomentInput(id: "std", requiresCaution: false),
                ScriptPermissionMomentInput(id: "caution", requiresCaution: true),
            ],
            notifications: [
                alert(id: "general", title: "Estate notice"),
                alert(id: "restart", title: "Region will restart in 2 minutes"),
                alert(id: "read-restart", title: "Region restart", status: .read),
            ],
            offers: [
                OfferMomentInput(id: "inv", isTeleport: false),
                OfferMomentInput(id: "lure", isTeleport: true),
            ],
            paymentTargetId: "pay",
            dialogIds: ["dlg"],
            doNotDisturb: false
        )
        XCTAssertEqual(queue.map(\.priority), [0, 1, 2, 3, 4, 5, 6, 7])
        XCTAssertEqual(queue.first, .cautionScriptPermission(id: "caution"))
        XCTAssertEqual(queue.last, .scriptDialogPrompt(id: "dlg"))
        XCTAssertEqual(SystemDialogQueueBuilder.queueBadgeText(queueCount: 8), "+7")
        XCTAssertNil(SystemDialogQueueBuilder.queueBadgeText(queueCount: 1))
    }

    func testDoNotDisturbAndZenSuppressNonUrgentOnly() {
        for zen in [false, true] {
            let queue = SystemDialogQueueBuilder.buildQueue(
                scriptPermissions: [
                    ScriptPermissionMomentInput(id: "std", requiresCaution: false),
                    ScriptPermissionMomentInput(id: "caution", requiresCaution: true),
                ],
                notifications: [
                    alert(id: "general", title: "Estate notice"),
                    alert(id: "restart", title: "Simulator is restarting"),
                ],
                offers: [OfferMomentInput(id: "lure", isTeleport: true)],
                paymentTargetId: "pay",
                dialogIds: ["dlg"],
                doNotDisturb: !zen, isZen: zen
            )
            XCTAssertEqual(queue.map(\.priority), [0, 1, 3])
            XCTAssertTrue(queue.allSatisfy(\.bypassesDoNotDisturb))
        }
    }

    func testCsubRegistryDefaultsSelectRejectReset() {
        let registry = ScreenSubViewRegistry()
        XCTAssertEqual(registry.activeSubView(ScreenSubViewRegistry.screenChat), "local")
        XCTAssertEqual(registry.activeSubView(ScreenSubViewRegistry.screenPeople), "all")
        XCTAssertEqual(registry.activeSubView(ScreenSubViewRegistry.screenRadar), "nearby")
        XCTAssertEqual(registry.activeSubView(ScreenSubViewRegistry.screenMap), "region")
        XCTAssertEqual(registry.activeSubView(ScreenSubViewRegistry.screenWorld), "cam")
        XCTAssertEqual(registry.activeSubView(ScreenSubViewRegistry.screenOutfits), "outfits")
        XCTAssertEqual(registry.activeSubView(ScreenSubViewRegistry.screenBuild), "create")
        XCTAssertEqual(registry.entriesFor("build").count, 6)
        XCTAssertEqual(registry.entriesFor("NOPE").count, 0)

        registry.select(ScreenSubViewRegistry.screenChat, "group")
        registry.select(ScreenSubViewRegistry.screenOutfits, "shape")
        registry.select(ScreenSubViewRegistry.screenWorld, "gfx")
        XCTAssertEqual(registry.activeSubViews[ScreenSubViewRegistry.screenChat], "group")
        XCTAssertEqual(registry.activeSubViews[ScreenSubViewRegistry.screenOutfits], "shape")
        XCTAssertEqual(registry.activeSubViews[ScreenSubViewRegistry.screenWorld], "gfx")

        registry.select(ScreenSubViewRegistry.screenChat, "nonexistent")
        XCTAssertEqual(registry.activeSubView(ScreenSubViewRegistry.screenChat), "group")

        registry.reset()
        XCTAssertEqual(registry.activeSubView(ScreenSubViewRegistry.screenChat), "local")
        XCTAssertEqual(registry.activeSubView(ScreenSubViewRegistry.screenOutfits), "outfits")
        XCTAssertEqual(registry.activeSubView(ScreenSubViewRegistry.screenWorld), "cam")
    }

    func testSheetPresentationRule() {
        XCTAssertEqual(SystemDialogSheetPolicy.presentation(head: nil), .none)
        XCTAssertEqual(
            SystemDialogSheetPolicy.presentation(
                head: .cautionScriptPermission(id: "c")
            ), .cautionModal
        )
        XCTAssertEqual(
            SystemDialogSheetPolicy.presentation(
                head: .regionRestartAlert(id: "r")
            ), .bottomSheet
        )
        XCTAssertEqual(SystemDialogSheetPolicy.minTouchTargetPt, 48)
    }
}
