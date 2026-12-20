// XCTest goldens for OverlayAlertAccessibilityPolicy.swift (mirror
// cycle 539, Android PR #358 overlay pane semantics + alert toast
// live regions). UNVERIFIED-ON-APPLE: no Xcode on this VM; goldens
// cross-checked by python replica.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class OverlayAlertAccessibilityPolicyTests: XCTestCase {
    private func alertRecord(
        id: String = "alert-1",
        title: String = "Simulator Alert",
        body: String = "Welcome to Ahern.",
        requiresCaution: Bool = false,
        modal: Bool = false,
        kind: NotificationKind = .simulatorAlert
    ) -> NotificationRecord {
        NotificationRecord(
            id: id, category: .alerts, kind: kind,
            title: title, body: body,
            timestampMs: 1_700_000_000_000,
            requiresCaution: requiresCaution, modal: modal
        )
    }

    // MARK: Overlay panes

    func testPaneDefaultsMatchAndroidSurfaces() {
        XCTAssertEqual(OverlayPaneKind.places.defaultTitle, "Places")
        XCTAssertEqual(
            OverlayPaneKind.snapshotPreview.defaultTitle, "Snapshot Preview"
        )
        XCTAssertEqual(
            OverlayPaneKind.notifications.defaultTitle, "Notifications"
        )
        XCTAssertEqual(
            OverlayPaneKind.quickPrefs.defaultTitle, "Quick Preferences"
        )
        XCTAssertEqual(
            OverlayPaneKind.ao.defaultTitle, "Animation Override"
        )
        XCTAssertEqual(
            OverlayPaneKind.toolsMenu.defaultTitle, "World Tools"
        )
        XCTAssertEqual(
            OverlayPaneKind.eepEditor.defaultTitle, "Environment Editor"
        )
        XCTAssertEqual(OverlayPaneKind.allCases.count, 7)
    }

    func testPaneTitleTrimsLocalizedAndFallsBackOnBlank() {
        XCTAssertEqual(
            OverlayAlertAccessibilityPolicy.paneTitle(
                kind: .places, localizedTitle: "  Orte  "
            ), "Orte"
        )
        XCTAssertEqual(
            OverlayAlertAccessibilityPolicy.paneTitle(
                kind: .places, localizedTitle: "   "
            ), "Places"
        )
        XCTAssertEqual(
            OverlayAlertAccessibilityPolicy.paneTitle(
                kind: .notifications, localizedTitle: nil
            ), "Notifications"
        )
    }

    func testPaneSemanticsContainWithoutClearingDescendants() {
        for kind in OverlayPaneKind.allCases {
            let semantics = OverlayAlertAccessibilityPolicy
                .paneSemantics(kind: kind)
            XCTAssertEqual(semantics.title, kind.defaultTitle)
            XCTAssertTrue(semantics.containsDescendants)
            XCTAssertFalse(semantics.clearsDescendantSemantics)
            XCTAssertEqual(semantics.openAnnouncementPriority, .polite)
        }
    }

    func testPaneLayoutCapsTranslatedFromAndroid() {
        XCTAssertEqual(OverlayPaneKind.places.maxWidthPoints, 420)
        XCTAssertEqual(OverlayPaneKind.places.widthFraction, 0.90)
        XCTAssertEqual(OverlayPaneKind.notifications.maxWidthPoints, 420)
        XCTAssertEqual(OverlayPaneKind.notifications.widthFraction, 0.88)
        XCTAssertEqual(OverlayPaneKind.snapshotPreview.maxWidthPoints, 520)
        XCTAssertEqual(OverlayPaneKind.snapshotPreview.widthFraction, 1.0)
        XCTAssertEqual(OverlayPaneKind.quickPrefs.maxWidthPoints, 420)
        XCTAssertEqual(OverlayPaneKind.quickPrefs.widthFraction, 0.90)
        XCTAssertEqual(OverlayPaneKind.ao.maxWidthPoints, 420)
        XCTAssertEqual(OverlayPaneKind.ao.widthFraction, 0.90)
        XCTAssertEqual(OverlayPaneKind.toolsMenu.maxWidthPoints, 380)
        XCTAssertEqual(OverlayPaneKind.toolsMenu.widthFraction, 0.90)
        XCTAssertEqual(OverlayPaneKind.eepEditor.maxWidthPoints, 400)
        XCTAssertEqual(OverlayPaneKind.eepEditor.widthFraction, 0.88)
    }

    func testSortPrioritiesPaneBelowToastsAssertiveHighest() {
        XCTAssertLessThan(
            OverlayAlertAccessibilityPolicy.paneSortPriority,
            OverlayAlertAccessibilityPolicy.politeToastSortPriority
        )
        XCTAssertLessThan(
            OverlayAlertAccessibilityPolicy.politeToastSortPriority,
            OverlayAlertAccessibilityPolicy.assertiveToastSortPriority
        )
    }

    // MARK: Toast classification

    func testRoutineToastIsPoliteAndQueues() {
        let record = alertRecord(body: "Parcel music stream updated.")
        XCTAssertFalse(
            OverlayAlertAccessibilityPolicy.isCriticalOrErrorAlert(record)
        )
        XCTAssertEqual(
            OverlayAlertAccessibilityPolicy.toastPriority(for: record),
            .polite
        )
        let announcement = OverlayAlertAccessibilityPolicy
            .toastAnnouncement(for: record)
        XCTAssertEqual(announcement?.queueBehindSpeech, true)
        XCTAssertEqual(announcement?.isCriticalOrError, false)
    }

    func testCautionToastIsAssertive() {
        let record = alertRecord(
            title: "Security Warning",
            body: "Script requested debit permission.",
            requiresCaution: true
        )
        XCTAssertTrue(
            OverlayAlertAccessibilityPolicy.isCriticalOrErrorAlert(record)
        )
        XCTAssertEqual(
            OverlayAlertAccessibilityPolicy.toastPriority(for: record),
            .assertive
        )
        XCTAssertEqual(
            OverlayAlertAccessibilityPolicy
                .toastAnnouncement(for: record)?.queueBehindSpeech, false
        )
    }

    func testModalToastIsAssertive() {
        let record = alertRecord(
            title: "Estate Alert", body: "Urgent estate notice.",
            modal: true
        )
        XCTAssertTrue(
            OverlayAlertAccessibilityPolicy.isCriticalOrErrorAlert(record)
        )
    }

    func testRegionRestartToastIsAssertive() {
        let record = alertRecord(
            body: "This region will restart in 5 minutes."
        )
        XCTAssertTrue(
            OverlayAlertAccessibilityPolicy.isCriticalOrErrorAlert(record)
        )
        XCTAssertEqual(
            OverlayAlertAccessibilityPolicy.toastPriority(for: record),
            .assertive
        )
    }

    func testRestartWordingOnNonSimulatorKindStaysPolite() {
        // RegionRestartAlertDetector only fires for simulator alerts;
        // a script dialog quoting restart text is not critical.
        let record = alertRecord(
            body: "This region will restart in 5 minutes.",
            kind: .scriptDialog
        )
        XCTAssertFalse(
            OverlayAlertAccessibilityPolicy.isCriticalOrErrorAlert(record)
        )
    }

    // MARK: Toast text composition

    func testToastTextJoinsTitleAndBody() {
        XCTAssertEqual(
            OverlayAlertAccessibilityPolicy.toastText(for: alertRecord()),
            "Simulator Alert. Welcome to Ahern."
        )
        XCTAssertEqual(
            OverlayAlertAccessibilityPolicy.toastText(
                for: alertRecord(title: "Alert!", body: "Body.")
            ),
            "Alert! Body."
        )
        XCTAssertEqual(
            OverlayAlertAccessibilityPolicy.toastText(
                for: alertRecord(title: "  T  ", body: "  B  ")
            ), "T. B"
        )
    }

    func testToastTextDropsBlankAndDuplicateParts() {
        XCTAssertEqual(
            OverlayAlertAccessibilityPolicy.toastText(
                for: alertRecord(body: "")
            ), "Simulator Alert"
        )
        XCTAssertEqual(
            OverlayAlertAccessibilityPolicy.toastText(
                for: alertRecord(title: "", body: "Only body.")
            ),
            "Only body."
        )
        XCTAssertEqual(
            OverlayAlertAccessibilityPolicy.toastText(
                for: alertRecord(title: "Same", body: "Same")
            ), "Same"
        )
        XCTAssertNil(
            OverlayAlertAccessibilityPolicy.toastText(
                for: alertRecord(title: " ", body: "")
            )
        )
        XCTAssertNil(
            OverlayAlertAccessibilityPolicy.toastAnnouncement(
                for: alertRecord(title: "", body: "")
            )
        )
    }

    // MARK: Re-announce gate

    func testGateSuppressesExactRerenderOnly() {
        var gate = AlertToastAnnouncementGate()
        let record = alertRecord()
        XCTAssertNotNil(gate.announcement(for: record))
        XCTAssertNil(gate.announcement(for: record))
        // New record, identical wording: announces again.
        XCTAssertNotNil(gate.announcement(for: alertRecord(id: "alert-2")))
    }

    func testGateReannouncesOnEscalationAndAfterReset() {
        var gate = AlertToastAnnouncementGate()
        XCTAssertEqual(
            gate.announcement(for: alertRecord())?.priority, .polite
        )
        // Same id+text escalating to caution re-announces assertively.
        XCTAssertEqual(
            gate.announcement(for: alertRecord(requiresCaution: true))?
                .priority, .assertive
        )
        XCTAssertNil(
            gate.announcement(for: alertRecord(requiresCaution: true))
        )
        gate.reset()
        XCTAssertNotNil(
            gate.announcement(for: alertRecord(requiresCaution: true))
        )
    }

    func testGateIgnoresBlankRecordWithoutPoisoningState() {
        var gate = AlertToastAnnouncementGate()
        XCTAssertNil(gate.announcement(
            for: alertRecord(id: "blank", title: "", body: "")
        ))
        XCTAssertNil(gate.lastRecordId)
        XCTAssertNotNil(gate.announcement(for: alertRecord()))
    }
}
