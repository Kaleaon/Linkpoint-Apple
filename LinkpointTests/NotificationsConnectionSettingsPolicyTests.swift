// XCTest goldens for
// NotificationsConnectionSettingsPolicy.swift (mirror
// cycle 545, Android PR #383 split Notifications and
// Connection panels with drawer shortcut).
// UNVERIFIED-ON-APPLE: no Xcode on this VM; goldens
// cross-checked by python replica.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class NotificationsConnectionSettingsPolicyTests: XCTestCase {
    private typealias P = NotificationsConnectionSettingsPolicy

    func testSectionRolesOrderAndNewRoles() {
        XCTAssertEqual(SettingsSectionRole.allCases, [
            .overview, .appearance, .notifications,
            .connectivity, .graphics, .controls, .advanced,
        ])
    }

    func testAccentTableNewRolesPerFamily() {
        XCTAssertEqual(P.sectionAccent(role: .notifications,
                                       family: .terminalNeon), .info)
        XCTAssertEqual(P.sectionAccent(role: .connectivity,
                                       family: .terminalNeon), .secondary)
        XCTAssertEqual(P.sectionAccent(role: .notifications,
                                       family: .consoleAmber), .info)
        XCTAssertEqual(P.sectionAccent(role: .connectivity,
                                       family: .consoleAmber), .ok)
        XCTAssertEqual(P.sectionAccent(role: .notifications,
                                       family: .metalJewel), .info)
        XCTAssertEqual(P.sectionAccent(role: .connectivity,
                                       family: .metalJewel), .secondary)
        XCTAssertEqual(P.sectionAccent(role: .notifications,
                                       family: .daylight), .tertiary)
        XCTAssertEqual(P.sectionAccent(role: .connectivity,
                                       family: .daylight), .info)
        // DAYLIGHT and ALL share a branch on Android.
        for role in SettingsSectionRole.allCases {
            XCTAssertEqual(P.sectionAccent(role: role, family: .all),
                           P.sectionAccent(role: role, family: .daylight))
        }
    }

    func testPanelKeysPreservedAndOrdered() {
        XCTAssertEqual(SettingsPanelKey.notifications.rawValue,
                       "settings_notifications_panel")
        XCTAssertEqual(SettingsPanelKey.connection.rawValue,
                       "settings_connection_panel")
        XCTAssertEqual(SettingsPanelKey.graphics.rawValue,
                       "settings_graphics_panel")
        XCTAssertEqual(P.orderedPanels,
                       [.notifications, .connection, .graphics])
        // Index derived by key identity, never hardcoded.
        XCTAssertEqual(P.panelIndex(for: .notifications), 0)
        XCTAssertEqual(P.panelIndex(for: .connection), 1)
        XCTAssertEqual(P.panelIndex(for: .graphics), 2)
        XCTAssertEqual(SettingsPanelKey.notifications.role, .notifications)
        XCTAssertEqual(SettingsPanelKey.connection.role, .connectivity)
    }

    func testControlPanelMembershipAndGraphicsIsolation() {
        XCTAssertEqual(SettingsControl.notifyWorldAlerts.panel,
                       .notifications)
        XCTAssertEqual(SettingsControl.autoReconnect.panel, .connection)
        XCTAssertEqual(SettingsControl.keepWifiOn.panel, .connection)
        XCTAssertEqual(SettingsControl.batteryOptimization.panel,
                       .connection)
        // Keep 3D World Ready deliberately stays in Graphics.
        XCTAssertEqual(SettingsControl.keepWorldBackground.panel,
                       .graphics)
        XCTAssertTrue(P.graphicsPanelIsIsolated([.keepWorldBackground]))
        XCTAssertFalse(P.graphicsPanelIsIsolated(
            [.keepWorldBackground, .notifyPrivateIM]
        ))
        XCTAssertFalse(P.graphicsPanelIsIsolated([.autoReconnect]))
    }

    func testIdentifiersPreserved() {
        XCTAssertEqual(SettingsControl.autoReconnect.identifier,
                       "settings_auto_reconnect_toggle")
        XCTAssertEqual(SettingsControl.keepWifiOn.identifier,
                       "settings_keep_wifi_on_toggle")
        XCTAssertEqual(SettingsControl.batteryOptimization.identifier,
                       "settings_battery_optimization_row")
        XCTAssertEqual(SettingsControl.keepWorldBackground.identifier,
                       "settings_keep_world_background_toggle")
        XCTAssertEqual(NotificationCategorySetting.allCases.count, 4)
        XCTAssertEqual(
            NotificationCategorySetting.worldAlerts.toggleIdentifier,
            "settings_notify_world_alerts_toggle"
        )
        XCTAssertEqual(
            NotificationCategorySetting.privateIM.androidChannelButtonTag,
            "settings_notify_private_im_channel_button"
        )
    }

    func testActiveCountAndSubtitlePluralKeysOnActive() {
        XCTAssertEqual(P.activeCategoryCount([:]), 0)
        XCTAssertEqual(P.activeCategoryCount(
            [.privateIM: true, .worldAlerts: true,
             .localChat: false]
        ), 2)
        XCTAssertEqual(P.notificationsSubtitle(active: 0),
                       "0 of 4 channels active")
        // Singular keys on active count (Android defect
        // passed TOTAL as quantity; not copied).
        XCTAssertEqual(P.notificationsSubtitle(active: 1),
                       "1 of 4 channel active")
        XCTAssertEqual(P.notificationsSubtitle(active: 4),
                       "4 of 4 channels active")
        XCTAssertEqual(P.notificationsSubtitle(active: 9),
                       "4 of 4 channels active")
    }

    func testConnectionSubtitleAndPowerResolution() {
        XCTAssertEqual(IOSBackgroundPowerStatus.resolve(
            lowPowerMode: false, backgroundRefreshEnabled: true
        ),
        .unrestricted)
        XCTAssertEqual(IOSBackgroundPowerStatus.resolve(
            lowPowerMode: true, backgroundRefreshEnabled: true
        ),
        .lowPowerMode)
        XCTAssertEqual(IOSBackgroundPowerStatus.resolve(
            lowPowerMode: false, backgroundRefreshEnabled: false
        ),
        .backgroundRefreshOff)
        XCTAssertEqual(P.connectionSubtitle(autoReconnect: true,
                                            power: .unrestricted),
                       "Auto-reconnect on · Background Unrestricted")
        XCTAssertEqual(P.connectionSubtitle(autoReconnect: false,
                                            power: .lowPowerMode),
                       "Auto-reconnect off · Low Power Mode")
    }

    func testDrawerGearGateTargetAndEffects() {
        XCTAssertTrue(P.drawerGearVisible(hasHandler: true))
        XCTAssertFalse(P.drawerGearVisible(hasHandler: false))
        XCTAssertEqual(P.drawerGearTargetPt, 48)
        XCTAssertEqual(P.drawerGearIdentifier,
                       "notification_drawer_settings")
        XCTAssertEqual(P.drawerCloseIdentifier,
                       "notification_drawer_close")
        XCTAssertEqual(P.drawerGearLabel, "Notification settings")
        XCTAssertEqual(P.drawerGearEffects(), [
            .closeDrawer, .armScrollTarget, .requestSettings,
            .switchToMoreDestination,
        ])
    }

    func testScrollTargetOneShotAndUnknownKey() {
        var request = P.ScrollTargetRequest(
            key: "settings_notifications_panel"
        )
        XCTAssertEqual(request.consume(), .notifications)
        XCTAssertNil(request.consume())
        var unknown = P.ScrollTargetRequest(key: "settings_nope")
        XCTAssertNil(unknown.consume())
        XCTAssertNil(unknown.pendingKey)
        var empty = P.ScrollTargetRequest(key: nil)
        XCTAssertNil(empty.consume())
    }

    func testPowerRefreshOnlyOnSceneActive() {
        XCTAssertTrue(P.shouldRefreshPowerStatus(
            sceneBecameActive: true
        ))
        XCTAssertFalse(P.shouldRefreshPowerStatus(
            sceneBecameActive: false
        ))
    }
}

final class NotificationTonePolicy1033Tests: XCTestCase {
    func testNormalizeTriState1033() {
        XCTAssertNil(NotificationTonePolicy.normalize(nil))
        XCTAssertNil(NotificationTonePolicy.normalize("  "))
        XCTAssertEqual(
            NotificationTonePolicy.normalize(" Silent "),
            "silent")
        XCTAssertEqual(
            NotificationTonePolicy.normalize(" chime.caf "),
            "chime.caf")
        XCTAssertTrue(NotificationTonePolicy.isSilent("SILENT"))
        XCTAssertFalse(NotificationTonePolicy.isSilent(nil))
    }

    func testResolveFallbacks1033() {
        var checkerCalls = 0
        let readable: (String) -> Bool = { _ in
            checkerCalls += 1
            return true
        }
        XCTAssertEqual(
            NotificationTonePolicy.resolve(
                stored: nil, isReadable: readable),
            .systemDefault)
        XCTAssertEqual(
            NotificationTonePolicy.resolve(
                stored: "silent", isReadable: readable),
            .silent)
        XCTAssertEqual(checkerCalls, 0)
        XCTAssertEqual(
            NotificationTonePolicy.resolve(
                stored: "chime.caf", isReadable: readable),
            .custom(fileName: "chime.caf"))
        XCTAssertEqual(
            NotificationTonePolicy.resolve(
                stored: "gone.caf", isReadable: { _ in false }),
            .systemDefault)
    }

    func testUnsupportedCustomNames1033() {
        for name in [
            "https://example.com/tone.caf",
            "content://media/tone.caf",
            "Sounds/chime.caf",
            "chime.ogg",
            ".caf",
            "chime",
        ] {
            XCTAssertFalse(
                NotificationTonePolicy
                    .isSupportedCustomName(name), name)
            XCTAssertEqual(
                NotificationTonePolicy.resolve(
                    stored: name, isReadable: { _ in true }),
                .systemDefault, name)
        }
        XCTAssertTrue(
            NotificationTonePolicy
                .isSupportedCustomName("alert.WAV"))
    }
}

// Mirror cycle 1112: Android 43191549 pause-replay
// OS-check dedup, iOS gate translation.
final class OsNotificationCheckGateTests: XCTestCase {
    func testInitialPairChecksExactlyOnce() {
        var gate = OsNotificationCheckGate()
        XCTAssertTrue(gate.claimCheck())
        gate.recordCheckResult(true)
        XCTAssertFalse(gate.claimCheck())
        XCTAssertTrue(gate.displayedEnabled(
            initialEnabled: false))
    }

    func testPauseReplayRetainsResult() {
        var gate = OsNotificationCheckGate()
        XCTAssertTrue(gate.claimCheck())
        gate.recordCheckResult(true)
        // Effect/scene restart replays the same pair:
        // no second check, no reset to initial.
        XCTAssertFalse(gate.claimCheck())
        XCTAssertTrue(gate.displayedEnabled(
            initialEnabled: false))
    }

    func testFutureResumeChecksOnceMore() {
        var gate = OsNotificationCheckGate()
        XCTAssertTrue(gate.claimCheck())
        gate.recordCheckResult(false)
        gate.noteSceneBecameActive(
            isRegistrationCatchUp: true)
        XCTAssertFalse(gate.claimCheck())
        gate.noteSceneBecameActive(
            isRegistrationCatchUp: false)
        XCTAssertTrue(gate.claimCheck())
        XCTAssertFalse(gate.claimCheck())
        gate.recordCheckResult(true)
        XCTAssertTrue(gate.displayedEnabled(
            initialEnabled: false))
    }

    func testPermissionResultFormsNewPair() {
        var gate = OsNotificationCheckGate()
        XCTAssertTrue(gate.claimCheck())
        gate.recordCheckResult(false)
        gate.notePermissionResult()
        XCTAssertTrue(gate.claimCheck())
        XCTAssertFalse(gate.claimCheck())
    }

    func testInitialShowsOnlyBeforeFirstResult() {
        let gate = OsNotificationCheckGate()
        XCTAssertFalse(gate.displayedEnabled(
            initialEnabled: false))
        XCTAssertTrue(gate.displayedEnabled(
            initialEnabled: true))
    }
}
