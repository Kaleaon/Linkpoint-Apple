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


    func testRegionRestartCountdownClassificationHardening() {
        // Param region + explicit seconds win over current.
        XCTAssertEqual(
            RegionRestartCountdownPolicy.classify(
                RegionRestartAlertInput(
                    title: "Region restart",
                    body: "Restarting soon",
                    params: ["region_name": "Beta",
                             "restart_seconds": "300",
                             "time": "9"],
                    currentRegionName: "Alpha")),
            .restarting(regionName: "Beta", durationSeconds: 300))
        // Generic key is last resort only.
        XCTAssertEqual(
            RegionRestartCountdownPolicy.classify(
                RegionRestartAlertInput(
                    title: "Simulator will restart",
                    body: "",
                    params: ["countdown": "90"],
                    currentRegionName: "Alpha")),
            .restarting(regionName: "Alpha", durationSeconds: 90))
        // Negative / unbounded durations are unknown, not now.
        for raw in ["-5", "999999", "inf", "nan"] {
            XCTAssertEqual(
                RegionRestartCountdownPolicy.classify(
                    RegionRestartAlertInput(
                        title: "Region restart", body: "",
                        params: ["restart_seconds": raw])),
                .restarting(regionName: nil, durationSeconds: nil),
                raw)
        }
        // Text composites and clock forms.
        XCTAssertEqual(
            RegionRestartCountdownPolicy.classify(
                RegionRestartAlertInput(
                    title: "Region: Beta will restart in 4:30",
                    body: "")),
            .restarting(regionName: "beta", durationSeconds: 270))
        XCTAssertEqual(
            RegionRestartCountdownPolicy.classify(
                RegionRestartAlertInput(
                    title: "Region restart in 1h 5m", body: "")),
            .restarting(regionName: nil, durationSeconds: 3900))
        // Broad shutdown phrasing and object senders: none.
        XCTAssertEqual(
            RegionRestartCountdownPolicy.classify(
                RegionRestartAlertInput(
                    title: "Shutting down", body: "going down for tea")),
            .none)
        XCTAssertEqual(
            RegionRestartCountdownPolicy.classify(
                RegionRestartAlertInput(
                    title: "Region restart in 5 minutes", body: "",
                    senderIsObject: true)),
            .none)
        // Cancellation checked before restart, named region kept.
        XCTAssertEqual(
            RegionRestartCountdownPolicy.classify(
                RegionRestartAlertInput(
                    title: "Region restart cancelled", body: "",
                    params: ["region_name": "Beta"],
                    currentRegionName: "Alpha")),
            .cancelled(regionName: "Beta"))
    }

    func testRegionRestartStateMachineRegionBinding() {
        let active = RegionRestartState(
            regionName: "Alpha", restartAtMs: 301_000,
            rawMessage: "restart", notificationId: "n1")
        // Same-region follow-up updates the same notification.
        XCTAssertEqual(
            RegionRestartStateMachine.apply(
                current: active,
                classification: .restarting(
                    regionName: "alpha", durationSeconds: 120),
                notificationId: "n2", rawMessage: "again",
                nowMs: 1_000, modal: true),
            .updated(RegionRestartState(
                regionName: "alpha", restartAtMs: 121_000,
                rawMessage: "again", notificationId: "n1",
                modal: true)))
        // Another region supersedes; its cancellation cannot
        // clear Alpha, Alpha's own cancellation can.
        if case .superseded(let previous, let state) =
            RegionRestartStateMachine.apply(
                current: active,
                classification: .restarting(
                    regionName: "Beta", durationSeconds: 60),
                notificationId: "n3", rawMessage: "beta",
                nowMs: 1_000) {
            XCTAssertEqual(previous, "n1")
            XCTAssertEqual(state.notificationId, "n3")
        } else { XCTFail("expected superseded") }
        XCTAssertEqual(
            RegionRestartStateMachine.apply(
                current: active,
                classification: .cancelled(regionName: "Beta"),
                notificationId: "n4", rawMessage: "",
                nowMs: 1_000),
            .none)
        XCTAssertEqual(
            RegionRestartStateMachine.apply(
                current: active,
                classification: .cancelled(regionName: nil),
                notificationId: "n5", rawMessage: "",
                nowMs: 1_000),
            .cleared(notificationId: "n1", reason: .cancelled))
        XCTAssertEqual(
            RegionRestartStateMachine.handshake(
                current: active, regionName: "Alpha"), .none)
        XCTAssertEqual(
            RegionRestartStateMachine.handshake(
                current: active, regionName: "Beta"),
            .cleared(notificationId: "n1", reason: .leftRegion))
        XCTAssertEqual(
            RegionRestartStateMachine.disconnect(current: active),
            .cleared(notificationId: "n1", reason: .disconnected))
        // Mirror c743 (Android 17b7da91): handshake into
        // the restarting region keeps the warning even
        // when the previous region differs, any case.
        XCTAssertEqual(
            RegionRestartStateMachine.handshake(
                current: active, regionName: " ALPHA ",
                previousRegionName: "Testville",
                newRegionId: "id-a",
                previousRegionId: "id-a"), .none)
        // Blank restart name: vs-previous still clears
        // on a genuine move, keeps on a re-handshake.
        let unnamed = RegionRestartState(
            regionName: " ", restartAtMs: nil,
            rawMessage: "restart", notificationId: "n9")
        XCTAssertEqual(
            RegionRestartStateMachine.handshake(
                current: unnamed, regionName: "Beta",
                previousRegionName: "Alpha",
                newRegionId: nil, previousRegionId: nil),
            .cleared(notificationId: "n9",
                     reason: .leftRegion))
        XCTAssertEqual(
            RegionRestartStateMachine.handshake(
                current: unnamed, regionName: "alpha",
                previousRegionName: "Alpha",
                newRegionId: nil, previousRegionId: nil),
            .none)
        // Blank handshake name is no evidence of a move;
        // a changed region id clears even same-named.
        XCTAssertEqual(
            RegionRestartStateMachine.handshake(
                current: active, regionName: "  ",
                previousRegionName: "Testville",
                newRegionId: nil, previousRegionId: nil),
            .none)
        XCTAssertEqual(
            RegionRestartStateMachine.handshake(
                current: active, regionName: "Alpha",
                previousRegionName: "Alpha",
                newRegionId: "ID-B",
                previousRegionId: "id-a"),
            .cleared(notificationId: "n1",
                     reason: .leftRegion))
        // Countdown ceil / unknown / format.
        XCTAssertEqual(RegionRestartCountdownPolicy
            .remainingSeconds(restartAtMs: 301_000, nowMs: 1_500), 300)
        XCTAssertNil(RegionRestartCountdownPolicy
            .remainingSeconds(restartAtMs: nil, nowMs: 0))
        XCTAssertEqual(RegionRestartCountdownPolicy
            .countdownText(remainingSeconds: 3905), "1:05:05")
        XCTAssertEqual(RegionRestartCountdownPolicy
            .countdownText(remainingSeconds: 65), "1:05")
        XCTAssertFalse(RegionRestartCountdownPolicy.announcesPerTick)
    }

    func testRegionRestartEvacuationLandmarksAndActions() {
        let landmarks = RegionRestartEvacuationPolicy
            .evacuationLandmarks([
                RegionRestartLandmark(
                    itemId: "link", assetId: "A1",
                    label: "Link label", isLink: true),
                RegionRestartLandmark(
                    itemId: "fav", assetId: "a1",
                    label: "Favourite label", isFavourite: true),
                RegionRestartLandmark(
                    itemId: "null", assetId:
                        RegionRestartEvacuationPolicy.nullAssetId,
                    label: "Null"),
                RegionRestartLandmark(
                    itemId: "plain", assetId: "A2", label: "Plain"),
                RegionRestartLandmark(
                    itemId: "plain", assetId: "A3", label: "Dupe"),
            ])
        XCTAssertEqual(landmarks.map(\.itemId), ["fav", "plain"])
        XCTAssertEqual(landmarks.first?.label, "Favourite label")
        let state = RegionRestartState(
            regionName: "Alpha", restartAtMs: nil,
            rawMessage: "", notificationId: "n1")
        // Strict id binding: stale card is a no-op.
        XCTAssertFalse(RegionRestartEvacuationPolicy.actionPlan(
            action: .teleportHome, state: state,
            notificationId: "stale", connected: true,
            surface: .sheet).enabled)
        // Teleports are connected-gated; sheet stay marks
        // read and keeps the card, card actions dismiss.
        XCTAssertFalse(RegionRestartEvacuationPolicy.actionPlan(
            action: .teleportLandmark(itemId: "fav"), state: state,
            notificationId: "n1", connected: false,
            surface: .sheet).enabled)
        XCTAssertEqual(RegionRestartEvacuationPolicy.actionPlan(
            action: .stay, state: state, notificationId: "n1",
            connected: true, surface: .sheet),
            .init(enabled: true, markRead: true, dismissCard: false))
        XCTAssertEqual(RegionRestartEvacuationPolicy.actionPlan(
            action: .teleportHome, state: state,
            notificationId: "n1", connected: true,
            surface: .notificationCard),
            .init(enabled: true, markRead: true, dismissCard: true))
    }
}
