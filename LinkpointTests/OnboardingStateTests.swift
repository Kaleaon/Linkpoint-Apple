// OnboardingStateTests.swift — Unit tests for first-run welcome persistence,
// launch gating policy, and 3D controls overlay visibility / replay rules.

#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif
import XCTest

final class OnboardingStateTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "OnboardingStateTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil
        super.tearDown()
    }

    // MARK: - OnboardingPreferences

    func testFirstRunWelcomePersistenceRoundTrip() {
        XCTAssertFalse(OnboardingPreferences.hasCompletedFirstRunWelcome(in: defaults))

        OnboardingPreferences.markFirstRunWelcomeCompleted(in: defaults)
        XCTAssertTrue(OnboardingPreferences.hasCompletedFirstRunWelcome(in: defaults))

        OnboardingPreferences.resetFirstRunWelcome(in: defaults)
        XCTAssertFalse(OnboardingPreferences.hasCompletedFirstRunWelcome(in: defaults))
    }

    func testWorldControlsOverlayPersistenceAndReplayReset() {
        XCTAssertFalse(OnboardingPreferences.hasCompletedWorldControlsOverlay(in: defaults))

        OnboardingPreferences.markWorldControlsOverlayCompleted(in: defaults)
        XCTAssertTrue(OnboardingPreferences.hasCompletedWorldControlsOverlay(in: defaults))

        OnboardingPreferences.resetWorldControlsOverlay(in: defaults)
        XCTAssertFalse(OnboardingPreferences.hasCompletedWorldControlsOverlay(in: defaults))
    }

    // MARK: - FirstRunWelcomeGatePolicy

    func testWelcomeGateTriggersOnlyOnCleanInstallWithoutBlockingFlows() {
        XCTAssertTrue(
            FirstRunWelcomeGatePolicy.shouldEnqueueWelcome(
                hasSavedProfiles: false,
                isAutoReconnecting: false,
                hasActiveShellSession: false,
                hasPendingLoginDestination: false,
                isLoginWorking: false,
                isExternalOverlayOpen: false,
                hasCompletedWelcome: false
            )
        )

        // Completed welcome suppresses subsequent launches.
        XCTAssertFalse(
            FirstRunWelcomeGatePolicy.shouldEnqueueWelcome(
                hasSavedProfiles: false,
                isAutoReconnecting: false,
                hasActiveShellSession: false,
                hasPendingLoginDestination: false,
                isLoginWorking: false,
                isExternalOverlayOpen: false,
                hasCompletedWelcome: true
            )
        )

        // Existing saved profiles suppress welcome.
        XCTAssertFalse(
            FirstRunWelcomeGatePolicy.shouldEnqueueWelcome(
                hasSavedProfiles: true,
                isAutoReconnecting: false,
                hasActiveShellSession: false,
                hasPendingLoginDestination: false,
                isLoginWorking: false,
                isExternalOverlayOpen: false,
                hasCompletedWelcome: false
            )
        )

        // Active auto-reconnect suppresses welcome.
        XCTAssertFalse(
            FirstRunWelcomeGatePolicy.shouldEnqueueWelcome(
                hasSavedProfiles: false,
                isAutoReconnecting: true,
                hasActiveShellSession: false,
                hasPendingLoginDestination: false,
                isLoginWorking: false,
                isExternalOverlayOpen: false,
                hasCompletedWelcome: false
            )
        )

        // External SLurl destination suppresses welcome.
        XCTAssertFalse(
            FirstRunWelcomeGatePolicy.shouldEnqueueWelcome(
                hasSavedProfiles: false,
                isAutoReconnecting: false,
                hasActiveShellSession: false,
                hasPendingLoginDestination: true,
                isLoginWorking: false,
                isExternalOverlayOpen: false,
                hasCompletedWelcome: false
            )
        )

        // Active shell session, login working, or external overlay suppresses welcome.
        XCTAssertFalse(
            FirstRunWelcomeGatePolicy.shouldEnqueueWelcome(
                hasSavedProfiles: false,
                isAutoReconnecting: false,
                hasActiveShellSession: true,
                hasPendingLoginDestination: false,
                isLoginWorking: false,
                isExternalOverlayOpen: false,
                hasCompletedWelcome: false
            )
        )
        XCTAssertFalse(
            FirstRunWelcomeGatePolicy.shouldEnqueueWelcome(
                hasSavedProfiles: false,
                isAutoReconnecting: false,
                hasActiveShellSession: false,
                hasPendingLoginDestination: false,
                isLoginWorking: true,
                isExternalOverlayOpen: false,
                hasCompletedWelcome: false
            )
        )
        XCTAssertFalse(
            FirstRunWelcomeGatePolicy.shouldEnqueueWelcome(
                hasSavedProfiles: false,
                isAutoReconnecting: false,
                hasActiveShellSession: false,
                hasPendingLoginDestination: false,
                isLoginWorking: false,
                isExternalOverlayOpen: true,
                hasCompletedWelcome: false
            )
        )
    }

    func testWelcomeGateCancelsOnSlurlOrAutoReconnectOrActiveSession() {
        XCTAssertFalse(
            FirstRunWelcomeGatePolicy.shouldCancelWelcome(
                isAutoReconnecting: false,
                hasActiveShellSession: false,
                hasPendingLoginDestination: false,
                isLoginWorking: false
            )
        )
        XCTAssertTrue(
            FirstRunWelcomeGatePolicy.shouldCancelWelcome(
                isAutoReconnecting: true,
                hasActiveShellSession: false,
                hasPendingLoginDestination: false,
                isLoginWorking: false
            )
        )
        XCTAssertTrue(
            FirstRunWelcomeGatePolicy.shouldCancelWelcome(
                isAutoReconnecting: false,
                hasActiveShellSession: false,
                hasPendingLoginDestination: true,
                isLoginWorking: false
            )
        )
        XCTAssertTrue(
            FirstRunWelcomeGatePolicy.shouldCancelWelcome(
                isAutoReconnecting: false,
                hasActiveShellSession: true,
                hasPendingLoginDestination: false,
                isLoginWorking: false
            )
        )
    }

    // MARK: - WorldControlsOverlayPolicy

    func testWorldControlsOverlayShowsOnceAndHidesInZenOrSnapshotCapture() {
        XCTAssertTrue(
            WorldControlsOverlayPolicy.shouldShowOverlay(
                hasCompletedOverlay: false,
                zenMode: false,
                suppressHudForSnapshotCapture: false,
                isDismissedForSession: false
            )
        )

        XCTAssertFalse(
            WorldControlsOverlayPolicy.shouldShowOverlay(
                hasCompletedOverlay: true,
                zenMode: false,
                suppressHudForSnapshotCapture: false,
                isDismissedForSession: false
            )
        )

        XCTAssertFalse(
            WorldControlsOverlayPolicy.shouldShowOverlay(
                hasCompletedOverlay: false,
                zenMode: true,
                suppressHudForSnapshotCapture: false,
                isDismissedForSession: false
            )
        )

        XCTAssertFalse(
            WorldControlsOverlayPolicy.shouldShowOverlay(
                hasCompletedOverlay: false,
                zenMode: false,
                suppressHudForSnapshotCapture: true,
                isDismissedForSession: false
            )
        )

        XCTAssertFalse(
            WorldControlsOverlayPolicy.shouldShowOverlay(
                hasCompletedOverlay: false,
                zenMode: false,
                suppressHudForSnapshotCapture: false,
                isDismissedForSession: true
            )
        )
    }

    // MARK: - SessionLifecycleStore Onboarding Hooks

    @MainActor
    func testLifecycleStoreAccountCreationHandoffAndReplayToken() {
        let store = SessionLifecycleStore(defaults: defaults)

        XCTAssertFalse(store.pendingAccountCreationRequest)
        XCTAssertFalse(store.consumeAccountCreationRequest())

        store.requestAccountCreationFromWelcome()
        XCTAssertTrue(store.pendingAccountCreationRequest)
        XCTAssertTrue(store.consumeAccountCreationRequest())
        XCTAssertFalse(store.pendingAccountCreationRequest)

        XCTAssertFalse(store.hasCompletedWorldControlsOverlay())
        store.markWorldControlsOverlayCompleted()
        XCTAssertTrue(store.hasCompletedWorldControlsOverlay())

        let initialToken = store.worldControlsOverlayReplayToken
        store.replayWorldControlsOverlay()
        XCTAssertFalse(store.hasCompletedWorldControlsOverlay())
        XCTAssertEqual(store.worldControlsOverlayReplayToken, initialToken + 1)
    }
}
