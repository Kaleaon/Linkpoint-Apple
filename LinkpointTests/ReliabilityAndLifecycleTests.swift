import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class ReliabilityAndLifecycleTests: XCTestCase {
    // MARK: - PendingDestructiveAction

    func testPendingDestructiveActionRunsMutationOnlyOnConfirm() {
        var confirmedCount = 0
        let action = PendingDestructiveAction(
            title: "Clear all controller bindings?",
            message: "This unbinds all 16 controller buttons.",
            confirmLabel: "Clear Pad",
            confirmAccessibilityLabel: "Clear all controller bindings",
            onConfirm: { confirmedCount += 1 }
        )

        XCTAssertEqual(action.title, "Clear all controller bindings?")
        XCTAssertEqual(action.confirmLabel, "Clear Pad")
        XCTAssertEqual(action.cancelLabel, "Cancel")
        XCTAssertEqual(action.confirmAccessibilityLabel, "Clear all controller bindings")
        XCTAssertEqual(action.cancelAccessibilityLabel, "Cancel")
        XCTAssertEqual(confirmedCount, 0)

        action.confirm()
        XCTAssertEqual(confirmedCount, 1)
    }

    func testPendingDestructiveActionPolicyBridgeForLogoutRemoveAndSwitch() {
        var logoutCount = 0
        let logoutAction = PendingDestructiveAction.fromPolicy(.logout) {
            logoutCount += 1
        }
        XCTAssertEqual(logoutAction.title, "Log Out?")
        XCTAssertEqual(logoutAction.confirmLabel, "Log Out")
        XCTAssertEqual(logoutAction.cancelLabel, "Cancel")
        XCTAssertEqual(logoutAction.confirmAccessibilityIdentifier, "topbar_logout_confirm")
        XCTAssertEqual(logoutAction.cancelAccessibilityIdentifier, "confirm_destructive_dismiss")
        XCTAssertEqual(logoutCount, 0)
        logoutAction.confirm()
        XCTAssertEqual(logoutCount, 1)

        var removeCount = 0
        let removeAction = PendingDestructiveAction.fromPolicy(
            .removeSavedAccount,
            name: "Ada Resident",
            secondary: "Example OpenSim"
        ) {
            removeCount += 1
        }
        XCTAssertEqual(removeAction.title, "Remove Saved Account?")
        XCTAssertTrue(removeAction.message.contains("Ada Resident"))
        XCTAssertTrue(removeAction.message.contains("Example OpenSim"))
        XCTAssertFalse(removeAction.message.localizedCaseInsensitiveContains("keystore"))
        XCTAssertEqual(removeAction.confirmAccessibilityIdentifier, "alt_remove_confirm")
        XCTAssertEqual(removeCount, 0)
        removeAction.confirm()
        XCTAssertEqual(removeCount, 1)

        var switchCount = 0
        let switchAction = PendingDestructiveAction.switchSavedAccount(
            name: "Alt Resident",
            gridLabel: "Example OpenSim"
        ) {
            switchCount += 1
        }
        XCTAssertEqual(switchAction.title, "Switch Account?")
        XCTAssertTrue(switchAction.message.contains("Alt Resident"))
        XCTAssertTrue(switchAction.message.contains("Example OpenSim"))
        XCTAssertEqual(switchAction.confirmLabel, "Switch Account")
        XCTAssertEqual(switchAction.confirmAccessibilityIdentifier, "alt_switch_confirm")
        XCTAssertEqual(switchCount, 0)
        switchAction.confirm()
        XCTAssertEqual(switchCount, 1)
    }

    func testPendingDestructiveActionPolicyBridgeForGridPasswordAoAndThemeResets() {
        var gridDeleted = false
        let gridAction = PendingDestructiveAction.fromPolicy(.deleteCustomGrid, name: "OSGrid") {
            gridDeleted = true
        }
        XCTAssertEqual(gridAction.title, "Delete Custom Grid?")
        XCTAssertTrue(gridAction.message.contains("OSGrid"))
        XCTAssertEqual(gridAction.confirmAccessibilityIdentifier, "login_delete_custom_grid_confirm")
        XCTAssertFalse(gridDeleted)
        gridAction.confirm()
        XCTAssertTrue(gridDeleted)

        var passwordCleared = false
        let passwordAction = PendingDestructiveAction.fromPolicy(
            .clearSavedPasswords,
            name: "Ada Resident",
            secondary: "Second Life"
        ) {
            passwordCleared = true
        }
        XCTAssertEqual(passwordAction.title, "Clear Saved Password?")
        XCTAssertTrue(passwordAction.message.contains("Ada Resident"))
        XCTAssertEqual(passwordAction.confirmAccessibilityIdentifier, "login_clear_saved_password_confirm")
        XCTAssertFalse(passwordCleared)
        passwordAction.confirm()
        XCTAssertTrue(passwordCleared)

        var aoSetDeleted = false
        let aoSetAction = PendingDestructiveAction.fromPolicy(.deleteAoSet, name: "Combat") {
            aoSetDeleted = true
        }
        XCTAssertEqual(aoSetAction.title, "Delete AO Set?")
        XCTAssertTrue(aoSetAction.message.contains("Combat"))
        XCTAssertEqual(aoSetAction.confirmAccessibilityIdentifier, "ao_delete_set_confirm")
        XCTAssertFalse(aoSetDeleted)
        aoSetAction.confirm()
        XCTAssertTrue(aoSetDeleted)

        var aoReset = false
        let aoResetAction = PendingDestructiveAction.fromPolicy(.resetAoDefaults) {
            aoReset = true
        }
        XCTAssertEqual(aoResetAction.title, "Reset Animation Overrider?")
        XCTAssertEqual(aoResetAction.confirmAccessibilityIdentifier, "ao_reset_defaults_confirm")
        XCTAssertFalse(aoReset)
        aoResetAction.confirm()
        XCTAssertTrue(aoReset)

        var themeReset = false
        let themeResetAction = PendingDestructiveAction.fromPolicy(.resetCustomTheme) {
            themeReset = true
        }
        XCTAssertEqual(themeResetAction.title, "Reset Custom Theme?")
        XCTAssertEqual(themeResetAction.confirmAccessibilityIdentifier, "custom_theme_reset_confirm")
        XCTAssertFalse(themeReset)
        themeResetAction.confirm()
        XCTAssertTrue(themeReset)
    }

    func testPendingDestructiveActionPolicyBridgeForSevenGatedDestructiveControls() {
        var clearedDestinations = false
        let clearDestinations = PendingDestructiveAction.fromPolicy(.clearLoginDestinationHistory) {
            clearedDestinations = true
        }
        XCTAssertEqual(clearDestinations.confirmAccessibilityIdentifier, "privacy_clear_login_destinations_confirm")
        XCTAssertEqual(clearDestinations.cancelAccessibilityIdentifier, "confirm_destructive_dismiss")
        XCTAssertEqual(clearDestinations.cancelAccessibilityLabel, "Cancel")
        XCTAssertFalse(clearedDestinations)
        clearDestinations.confirm()
        XCTAssertTrue(clearedDestinations)

        var clearedGridWeb = false
        let clearGridWeb = PendingDestructiveAction.fromPolicy(.clearGridWebData, name: "second-life") {
            clearedGridWeb = true
        }
        XCTAssertEqual(clearGridWeb.confirmAccessibilityIdentifier, "sound_settings_shared_media_clear_grid_data_confirm")
        XCTAssertTrue(clearGridWeb.message.contains("second-life"))
        XCTAssertFalse(clearedGridWeb)
        clearGridWeb.confirm()
        XCTAssertTrue(clearedGridWeb)

        var rotatedMcpToken = false
        let rotateToken = PendingDestructiveAction.fromPolicy(.rotateMcpToken) {
            rotatedMcpToken = true
        }
        XCTAssertEqual(rotateToken.confirmAccessibilityIdentifier, "mcp_rotate_token_confirm")
        XCTAssertFalse(rotatedMcpToken)
        rotateToken.confirm()
        XCTAssertTrue(rotatedMcpToken)

        var resetGuardrails = false
        let resetSpend = PendingDestructiveAction.fromPolicy(.resetSpendGuardrails) {
            resetGuardrails = true
        }
        XCTAssertEqual(resetSpend.confirmAccessibilityIdentifier, "spend_guardrails_reset_confirm")
        XCTAssertFalse(resetGuardrails)
        resetSpend.confirm()
        XCTAssertTrue(resetGuardrails)

        var unlinkedPrims = false
        let unlinkAction = PendingDestructiveAction.fromPolicy(.unlinkSelectedPrims, name: "House", count: 4) {
            unlinkedPrims = true
        }
        XCTAssertEqual(unlinkAction.confirmAccessibilityIdentifier, "build_obj_unlink_confirm")
        XCTAssertTrue(unlinkAction.message.contains("4 selected prims"))
        XCTAssertFalse(unlinkedPrims)
        unlinkAction.confirm()
        XCTAssertTrue(unlinkedPrims)

        var resetAllPoser = false
        let poserReset = PendingDestructiveAction.fromPolicy(.resetAllPoserOverrides) {
            resetAllPoser = true
        }
        XCTAssertEqual(poserReset.confirmAccessibilityIdentifier, "poser_reset_all_confirm")
        XCTAssertFalse(resetAllPoser)
        poserReset.confirm()
        XCTAssertTrue(resetAllPoser)

        var mutedResident = false
        let muteAction = PendingDestructiveAction.fromPolicy(.muteResident, name: "Alice Resident") {
            mutedResident = true
        }
        XCTAssertEqual(muteAction.confirmAccessibilityIdentifier, "radar_mute_resident_confirm")
        XCTAssertTrue(muteAction.message.contains("Alice Resident"))
        XCTAssertFalse(mutedResident)
        muteAction.confirm()
        XCTAssertTrue(mutedResident)

        var derenderedAvatar = false
        let derenderAction = PendingDestructiveAction.fromPolicy(.derenderAvatar, name: "Bob Resident") {
            derenderedAvatar = true
        }
        XCTAssertEqual(derenderAction.confirmAccessibilityIdentifier, "radar_derender_avatar_confirm")
        XCTAssertTrue(derenderAction.message.contains("Bob Resident"))
        XCTAssertFalse(derenderedAvatar)
        derenderAction.confirm()
        XCTAssertTrue(derenderedAvatar)
    }

    // MARK: - ActionErrorFeedbackState

    @MainActor
    func testActionErrorFeedbackStateShowRetryAndDismiss() {
        let feedback = ActionErrorFeedbackState()
        XCTAssertFalse(feedback.hasError)
        XCTAssertFalse(feedback.canRetry)
        XCTAssertNil(feedback.currentError)

        var retryCount = 0
        feedback.show(
            "Could not send message.",
            retryLabel: "Try Again",
            accessibilityIdentifier: "chat_send_error",
            onRetry: { retryCount += 1 }
        )

        XCTAssertTrue(feedback.hasError)
        XCTAssertTrue(feedback.canRetry)
        XCTAssertEqual(feedback.currentError?.message, "Could not send message.")
        XCTAssertEqual(feedback.currentError?.retryLabel, "Try Again")
        XCTAssertEqual(feedback.currentError?.accessibilityIdentifier, "chat_send_error")

        feedback.retry()
        XCTAssertEqual(retryCount, 1)

        feedback.dismiss()
        XCTAssertFalse(feedback.hasError)
        XCTAssertFalse(feedback.canRetry)
        XCTAssertNil(feedback.currentError)

        feedback.retry()
        XCTAssertEqual(retryCount, 1)
    }

    // MARK: - BridgeLifecycleCoordinator

    func testLifecycleCoordinatorNoActionWhenDisconnected() {
        var coordinator = BridgeLifecycleCoordinator()
        let bgTime = Date(timeIntervalSince1970: 1_000)
        coordinator.recordBackground(at: bgTime)

        let action = coordinator.reconcileForeground(
            health: .init(
                isConnectedState: false,
                hasLiveSession: false,
                hasActiveSessionSignals: false
            ),
            now: Date(timeIntervalSince1970: 1_030)
        )

        XCTAssertEqual(action, .noAction)
        XCTAssertNil(coordinator.lastBackgroundedAt)
    }

    func testLifecycleCoordinatorRefreshesMirrorsWhenLiveSessionActive() {
        var coordinator = BridgeLifecycleCoordinator(staleBackgroundThreshold: 180)
        let bgTime = Date(timeIntervalSince1970: 2_000)
        coordinator.recordBackground(at: bgTime)

        let action = coordinator.reconcileForeground(
            health: .init(
                isConnectedState: true,
                hasLiveSession: true,
                hasActiveSessionSignals: true
            ),
            now: Date(timeIntervalSince1970: 2_045)
        )

        XCTAssertEqual(action, .refreshMirrors)
    }

    func testLifecycleCoordinatorTransitionsToIdleWhenSessionMissing() {
        var coordinator = BridgeLifecycleCoordinator()
        coordinator.recordBackground(at: Date(timeIntervalSince1970: 3_000))

        let action = coordinator.reconcileForeground(
            health: .init(
                isConnectedState: true,
                hasLiveSession: false,
                hasActiveSessionSignals: false
            ),
            now: Date(timeIntervalSince1970: 3_010)
        )

        XCTAssertEqual(
            action,
            .transitionToIdle(notice: BridgeLifecycleCoordinator.droppedSessionNotice)
        )
    }

    func testLifecycleCoordinatorTransitionsToIdleAfterStaleSuspensionWithoutSignals() {
        var coordinator = BridgeLifecycleCoordinator(staleBackgroundThreshold: 120)
        coordinator.recordBackground(at: Date(timeIntervalSince1970: 4_000))

        let action = coordinator.reconcileForeground(
            health: .init(
                isConnectedState: true,
                hasLiveSession: true,
                hasActiveSessionSignals: false
            ),
            now: Date(timeIntervalSince1970: 4_125)
        )

        XCTAssertEqual(
            action,
            .transitionToIdle(notice: BridgeLifecycleCoordinator.expiredSessionNotice)
        )
    }

    // MARK: - TeleportSessionStore shell-stamped SLurl failure preservation

    func testShouldPreserveShellStampedFailedSessionWhenCoreIsNil() {
        let store = TeleportSessionStore()
        let started = store.startTeleportSession(destination: "Ahern (128, 128, 30)")
        XCTAssertFalse(TeleportSessionStore.shouldPreserveWhenCoreIsNil(started))

        store.failTeleportSession(
            reason: "SLurl region teleport is not yet supported by the core protocol library.",
            attemptId: started.attemptId
        )
        XCTAssertEqual(store.session?.phase, .failed)
        XCTAssertGreaterThan(store.session?.attemptId ?? 0, 0)
        XCTAssertTrue(TeleportSessionStore.shouldPreserveWhenCoreIsNil(store.session))
    }

    func testShouldNotPreserveCoreOriginatingOrCompletedSessionsWhenCoreIsNil() {
        let coreFailed = TeleportSessionState(
            active: true,
            destination: "Ahern",
            phase: .failed,
            stepPercent: 25,
            statusText: "Teleport failed",
            error: "Region offline",
            attemptId: 0
        )
        XCTAssertFalse(TeleportSessionStore.shouldPreserveWhenCoreIsNil(coreFailed))

        let store = TeleportSessionStore()
        _ = store.startTeleportSession(destination: "Home")
        store.completeTeleportSession(regionName: "HomeRegion")
        XCTAssertFalse(TeleportSessionStore.shouldPreserveWhenCoreIsNil(store.session))
        XCTAssertFalse(TeleportSessionStore.shouldPreserveWhenCoreIsNil(nil))
    }
}
