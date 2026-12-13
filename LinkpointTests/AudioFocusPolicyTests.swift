// Mirror cycle 520 — AudioFocusPolicy XCTest (Android PR #387
// audio-focus arbitration, iOS AVAudioSession translation).
// UNVERIFIED-ON-APPLE until Appetize runs on the landing head.

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class AudioFocusPolicyTests: XCTestCase {
    func testVoiceDucksParcelMediaAtPointTwo() {
        var arbiter = AudioFocusArbiter()
        _ = arbiter.setMediaWanted(true)
        let actions = arbiter.requestVoice(owner: "voice")
        XCTAssertEqual(actions, [.activateVoiceSession, .duckParcelStreams])
        XCTAssertEqual(arbiter.mediaState, .ducked)
        XCTAssertEqual(arbiter.mediaState.volumeScale, 0.2, accuracy: 0.0001)
        XCTAssertFalse(arbiter.voiceSuspended)
    }

    func testMediaWantedDuringVoiceNeverRequestsMediaSession() {
        var arbiter = AudioFocusArbiter()
        _ = arbiter.requestVoice(owner: "voice")
        let actions = arbiter.setMediaWanted(true)
        XCTAssertEqual(actions, [.duckParcelStreams])
        XCTAssertEqual(arbiter.mediaState, .ducked)
    }

    func testNormalVoiceEndRestoresMediaExternalLossParksIt() {
        var arbiter = AudioFocusArbiter()
        _ = arbiter.setMediaWanted(true)
        _ = arbiter.requestVoice(owner: "voice")
        XCTAssertEqual(arbiter.endVoice(owner: "voice", externalLoss: false),
                       [.activateMediaSession, .restoreParcelStreams])
        XCTAssertEqual(arbiter.mediaState, .gained)

        _ = arbiter.requestVoice(owner: "voice")
        XCTAssertEqual(arbiter.endVoice(owner: "voice", externalLoss: true),
                       [.pauseParcelStreams])
        XCTAssertEqual(arbiter.mediaState, .paused)
        XCTAssertEqual(arbiter.suspension, .interruptionNeedsRecovery)
    }

    func testDeniedVoiceActivationRestoresMedia() {
        var arbiter = AudioFocusArbiter()
        _ = arbiter.setMediaWanted(true)
        _ = arbiter.requestVoice(owner: "voice")
        XCTAssertEqual(arbiter.voiceActivationDenied(owner: "voice"),
                       [.activateMediaSession, .restoreParcelStreams])
        XCTAssertEqual(arbiter.mediaState, .gained)
        XCTAssertFalse(arbiter.voiceActive)
    }

    func testNonOwnerCannotEndVoice() {
        var arbiter = AudioFocusArbiter()
        _ = arbiter.requestVoice(owner: "voice")
        XCTAssertEqual(arbiter.endVoice(owner: "other", externalLoss: false), [])
        XCTAssertTrue(arbiter.voiceActive)
    }

    func testInterruptionShouldResumeReactivatesWithoutItParks() {
        var arbiter = AudioFocusArbiter()
        _ = arbiter.setMediaWanted(true)
        _ = arbiter.requestVoice(owner: "voice")
        XCTAssertEqual(arbiter.interruptionBegan(),
                       [.suspendMicrophone, .pauseParcelStreams])
        XCTAssertTrue(arbiter.voiceSuspended)
        XCTAssertEqual(arbiter.interruptionEnded(shouldResume: false), [])
        XCTAssertEqual(arbiter.suspension, .interruptionNeedsRecovery)
        XCTAssertEqual(arbiter.explicitRecovery(),
                       [.activateVoiceSession, .resumeMicrophone, .duckParcelStreams])
        XCTAssertFalse(arbiter.voiceSuspended)

        _ = arbiter.interruptionBegan()
        XCTAssertEqual(arbiter.interruptionEnded(shouldResume: true),
                       [.activateVoiceSession, .resumeMicrophone, .duckParcelStreams])
        XCTAssertEqual(arbiter.mediaState, .ducked)
    }

    func testRouteLossPausesAndNewDeviceNeverAutoResumes() {
        var arbiter = AudioFocusArbiter()
        _ = arbiter.setMediaWanted(true)
        XCTAssertEqual(arbiter.routeOldDeviceUnavailable(), [.pauseParcelStreams])
        XCTAssertEqual(arbiter.mediaState, .paused)
        XCTAssertEqual(arbiter.routeNewDeviceAvailable(), [])
        XCTAssertEqual(arbiter.mediaState, .paused)
        XCTAssertEqual(arbiter.explicitRecovery(),
                       [.activateMediaSession, .restoreParcelStreams])
    }

    func testMuteReconcileNeverUnmutesManualOrModerator() {
        func muted(suspended: Bool, moderator: Bool = false,
                   pttEnabled: Bool = false, pttActive: Bool = false,
                   openMicMuted: Bool = false) -> Bool {
            AudioFocusPolicy.reconciledMicrophoneMuted(
                suspended: suspended, listenOnly: false,
                moderatorMuted: moderator, hasMicrophoneCapture: true,
                connected: true, pttEnabled: pttEnabled,
                pttActive: pttActive, openMicMuted: openMicMuted
            )
        }
        XCTAssertTrue(muted(suspended: true))
        XCTAssertFalse(muted(suspended: false))
        XCTAssertTrue(muted(suspended: false, moderator: true))
        XCTAssertTrue(muted(suspended: false, openMicMuted: true))
        XCTAssertTrue(muted(suspended: false, pttEnabled: true, pttActive: false))
        XCTAssertFalse(muted(suspended: false, pttEnabled: true, pttActive: true))
    }

    func testSessionDescriptorsAndBackgroundRule() {
        XCTAssertEqual(AudioFocusPolicy.voiceSession.category, "playAndRecord")
        XCTAssertEqual(AudioFocusPolicy.voiceSession.mode, "voiceChat")
        XCTAssertTrue(AudioFocusPolicy.voiceSession.options.contains("duckOthers"))
        XCTAssertEqual(AudioFocusPolicy.mediaSession.category, "playback")
        XCTAssertEqual(AudioFocusPolicy.backgroundSuspension(hasAudioBackgroundMode: true), .none)
        XCTAssertEqual(AudioFocusPolicy.backgroundSuspension(hasAudioBackgroundMode: false), .interruption)
    }

    func testStaleGenerationDroppedAndReleaseIdempotent() {
        var arbiter = AudioFocusArbiter()
        _ = arbiter.setMediaWanted(true)
        let stale = arbiter.generation
        _ = arbiter.requestVoice(owner: "voice")
        XCTAssertFalse(arbiter.acceptsCallback(generation: stale))
        XCTAssertTrue(arbiter.acceptsCallback(generation: arbiter.generation))
        XCTAssertEqual(arbiter.release(), [.deactivateNotifyOthers])
        XCTAssertEqual(arbiter.release(), [])
        XCTAssertEqual(arbiter.mediaState, .gained)
    }
}
