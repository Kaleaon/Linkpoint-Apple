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
