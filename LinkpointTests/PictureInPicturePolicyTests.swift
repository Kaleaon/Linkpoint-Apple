// Mirror cycle 513 — PiP policy vectors (Android PR #390).
// UNVERIFIED-ON-APPLE: no Xcode here, Appetize owed.
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class PictureInPicturePolicyTests: XCTestCase {
    typealias P = PictureInPicturePolicy

    func testEligibilityMatrix() {
        XCTAssertTrue(P.isEligible(connectionState: .connected, activeTab: .world,
                                   settingEnabled: true, deviceSupported: true,
                                   hasSampleBufferSource: true))
        XCTAssertTrue(P.isEligible(connectionState: .reconnecting, activeTab: .world,
                                   settingEnabled: true, deviceSupported: true,
                                   hasSampleBufferSource: true))
        for state in [P.ConnectionState.disconnected, .connecting, .loggingOut] {
            XCTAssertFalse(P.isEligible(connectionState: state, activeTab: .world,
                                        settingEnabled: true, deviceSupported: true,
                                        hasSampleBufferSource: true))
        }
        XCTAssertFalse(P.isEligible(connectionState: .connected, activeTab: .chat,
                                    settingEnabled: true, deviceSupported: true,
                                    hasSampleBufferSource: true))
        XCTAssertFalse(P.isEligible(connectionState: .connected, activeTab: .world,
                                    settingEnabled: false, deviceSupported: true,
                                    hasSampleBufferSource: true))
        XCTAssertFalse(P.isEligible(connectionState: .connected, activeTab: .world,
                                    settingEnabled: true, deviceSupported: false,
                                    hasSampleBufferSource: true))
        // No sample-buffer feed yet: never eligible, never faked.
        XCTAssertFalse(P.isEligible(connectionState: .connected, activeTab: .world,
                                    settingEnabled: true, deviceSupported: true,
                                    hasSampleBufferSource: false))
    }

    func testDefaultsAndAspect() {
        XCTAssertEqual(P.settingKey, "picture_in_picture_enabled")
        XCTAssertFalse(P.settingDefaultEnabled)
        XCTAssertEqual(P.aspectRatioNumerator, 16)
        XCTAssertEqual(P.aspectRatioDenominator, 9)
        XCTAssertEqual(P.preferredContentHeight(forWidth: 320), 180, accuracy: 0.001)
        XCTAssertEqual(P.preferredContentHeight(forWidth: 0), 0)
        XCTAssertTrue(P.autoStartArmed(eligible: true))
        XCTAssertFalse(P.autoStartArmed(eligible: false))
    }

    func testShouldRenderViewport() {
        XCTAssertTrue(P.shouldRenderViewport(isActiveTab: true, scenePhase: .active,
                                             isInPictureInPicture: false))
        XCTAssertTrue(P.shouldRenderViewport(isActiveTab: true, scenePhase: .background,
                                             isInPictureInPicture: true))
        XCTAssertFalse(P.shouldRenderViewport(isActiveTab: true, scenePhase: .background,
                                              isInPictureInPicture: false))
        XCTAssertFalse(P.shouldRenderViewport(isActiveTab: true, scenePhase: .inactive,
                                              isInPictureInPicture: false))
        XCTAssertFalse(P.shouldRenderViewport(isActiveTab: false, scenePhase: .active,
                                              isInPictureInPicture: true))
    }

    func testChromePlan() {
        let pip = P.chromePlan(isInPictureInPicture: true)
        XCTAssertFalse(pip.showNavigation)
        XCTAssertFalse(pip.showBannersAndToasts)
        XCTAssertFalse(pip.presentDialogs)
        XCTAssertFalse(pip.showHudOverlays)
        XCTAssertTrue(pip.retainPendingDialogs)
        let full = P.chromePlan(isInPictureInPicture: false)
        XCTAssertTrue(full.showNavigation && full.presentDialogs && full.showHudOverlays)
    }

    func testRenderCaps() {
        XCTAssertNil(P.renderCaps(isInPictureInPicture: false))
        let caps = P.renderCaps(isInPictureInPicture: true)
        XCTAssertEqual(caps?.targetFps, 30)
        XCTAssertEqual(caps?.minScale, 0.50)
        XCTAssertEqual(caps?.maxScale, 0.65)
        XCTAssertEqual(caps?.highQualityUpscaling, false)
        XCTAssertEqual(caps?.capOptionalPostFx, true)
        XCTAssertEqual(caps?.pauseWornHud, true)
        XCTAssertEqual(caps?.inputEnabled, false)
        // Composition never loosens a stricter thermal cap.
        XCTAssertEqual(P.composedMaxScale(pipMax: 0.65, otherMax: 0.50), 0.50)
        XCTAssertEqual(P.composedMaxScale(pipMax: 0.65, otherMax: 0.90), 0.65)
        XCTAssertEqual(P.composedMaxScale(pipMax: nil, otherMax: 0.90), 0.90)
    }

    func testForegroundTrackerSuppressesAgentPauseInPip() {
        var tracker = P.ForegroundTracker()
        XCTAssertFalse(tracker.appInForeground)
        XCTAssertTrue(tracker.agentPauseAllowed)
        XCTAssertEqual(tracker.sceneBecameVisible(), true)
        XCTAssertNil(tracker.sceneBecameVisible())
        XCTAssertEqual(tracker.setPictureInPicture(true), nil)
        XCTAssertNil(tracker.sceneBecameHidden())
        XCTAssertNil(tracker.sceneBecameHidden())
        // Scene gone but PiP visible: still foreground, no pause.
        XCTAssertTrue(tracker.appInForeground)
        XCTAssertFalse(tracker.agentPauseAllowed)
        XCTAssertEqual(tracker.setPictureInPicture(false), false)
        XCTAssertTrue(tracker.agentPauseAllowed)
        XCTAssertNil(tracker.sceneBecameHidden())
    }

    func testSessionEntryExitExactlyOnce() {
        var session = P.Session()
        XCTAssertEqual(session.didStart(), .entered(haltMovement: true, clearHeldInput: true))
        XCTAssertEqual(session.didStart(), .none)
        XCTAssertEqual(session.haltMovementCount, 1)
        XCTAssertEqual(session.eligibilityChanged(eligible: true), .none)
        XCTAssertEqual(session.eligibilityChanged(eligible: false), .stopPictureInPicture)
        XCTAssertEqual(session.didStop(), .exited(restoreChrome: true))
        XCTAssertEqual(session.didStop(), .none)
        XCTAssertEqual(session.eligibilityChanged(eligible: false), .none)
    }

    func testControlPlanAndToggleRow() {
        let plan = P.controlPlan(voiceMuted: true)
        XCTAssertTrue(plan.systemRestoreAvailable)
        XCTAssertTrue(plan.systemCloseAvailable)
        XCTAssertFalse(plan.customMuteActionAvailable)
        XCTAssertEqual(plan.muteLabel, "Unmute voice")
        XCTAssertEqual(P.controlPlan(voiceMuted: false).muteLabel, "Mute voice")
        XCTAssertEqual(plan.fullscreenLabel, "Full screen")
        XCTAssertEqual(P.toggleRow.title, "Picture-in-Picture Mode")
        XCTAssertEqual(P.toggleRow.testTag, "settings_pip_mode_toggle")
        XCTAssertEqual(P.toggleRow.key, P.settingKey)
    }
}
