import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Pure-Swift unit tests for on-device WebRTC voice live captions:
/// `AccessibilityCaptionsMode` serialization, `VoiceCaptionPcmRingBuffer` framing
/// and resampling, `VoiceLiveCaptionController` authorization/rolling restarts/
/// speaker attribution/locale switching/interruption recovery, error mapping,
/// and `VoiceStore` integration.
final class VoiceLiveCaptionTests: XCTestCase {
    // MARK: - Fake recognizer client

    private final class FakeVoiceCaptionRecognizerClient: VoiceCaptionRecognizerClient {
        var supportedLocales: Set<String> = ["en", "en_US", "fr", "fr_FR", "ja", "ja_JP"]
        var authStatus: VoiceCaptionAuthorizationStatus = .authorized
        var pendingAuthCompletion: (@Sendable (VoiceCaptionAuthorizationStatus) -> Void)?
        var authRequestCount: Int = 0
        var startedLocales: [String] = []
        var stopCount: Int = 0
        var releaseCount: Int = 0
        weak var activeDelegate: (any VoiceCaptionRecognizerDelegate)?

        func isOnDeviceSupported(for locale: Locale) -> Bool {
            supportedLocales.contains(locale.identifier)
        }

        func authorizationStatus() -> VoiceCaptionAuthorizationStatus {
            authStatus
        }

        func requestAuthorization(_ completion: @escaping @Sendable (VoiceCaptionAuthorizationStatus) -> Void) {
            authRequestCount += 1
            pendingAuthCompletion = completion
        }

        func start(
            locale: Locale,
            ringBuffer: VoiceCaptionPcmRingBuffer,
            delegate: any VoiceCaptionRecognizerDelegate
        ) {
            _ = ringBuffer
            startedLocales.append(locale.identifier)
            activeDelegate = delegate
        }

        func stop() {
            stopCount += 1
        }

        func release() {
            releaseCount += 1
        }
    }

    // MARK: - AccessibilityCaptionsMode serialization & fail-safe parsing

    func testAccessibilityCaptionsModeRoundTripsOffOnDeviceAndLegacyUnavailable() {
        let onDevice = AccessibilitySettingsValue(captionsMode: .onDevice)
        XCTAssertTrue(onDevice.captionsMode.isInAppEnabled)
        let serializedOn = onDevice.serialize()
        XCTAssertTrue(serializedOn.contains("captions_mode=on_device\n"))
        XCTAssertEqual(AccessibilitySettingsValue.parse(serializedOn).captionsMode, .onDevice)

        let off = AccessibilitySettingsValue(captionsMode: .off)
        XCTAssertFalse(off.captionsMode.isInAppEnabled)
        let serializedOff = off.serialize()
        XCTAssertTrue(serializedOff.contains("captions_mode=off\n"))
        XCTAssertEqual(AccessibilitySettingsValue.parse(serializedOff).captionsMode, .off)

        let legacyUnavailable = AccessibilitySettingsValue(captionsMode: .unavailable)
        XCTAssertFalse(legacyUnavailable.captionsMode.isInAppEnabled)
        let serializedLegacy = legacyUnavailable.serialize()
        XCTAssertTrue(serializedLegacy.contains("captions_mode=unavailable\n"))
        XCTAssertEqual(AccessibilitySettingsValue.parse(serializedLegacy).captionsMode, .unavailable)
    }

    func testAccessibilityCaptionsModeFailSafeDefaults() {
        XCTAssertEqual(AccessibilitySettingsValue.default.captionsMode, .off)
        XCTAssertEqual(AccessibilitySettingsValue.parse(nil).captionsMode, .off)
        XCTAssertEqual(AccessibilitySettingsValue.parse("captions_mode=bogus_mode\n").captionsMode, .off)
        XCTAssertEqual(AccessibilitySettingsValue.parse("captions_mode=unavailable\n").captionsMode, .unavailable)
        XCTAssertEqual(AccessibilitySettingsValue.parse("captions_mode=on_device\n").captionsMode, .onDevice)
    }

    // MARK: - VoiceCaptionPcmRingBuffer framing, wrap-around, overflow, and resampling

    func testRingBufferWriteDrainAndWrapAround() {
        let ring = VoiceCaptionPcmRingBuffer(capacityBytes: 16) // 8 Int16 samples
        let first: [Int16] = [100, 200, 300, 400, 500]
        XCTAssertEqual(ring.writePcm16Samples(first, sampleRate: 16_000, channelCount: 1), 10)
        XCTAssertEqual(ring.availableBytes, 10)

        let drained1 = ring.drainMono16kHz(maxSourceBytes: 6)
        XCTAssertEqual(drained1, [100, 200, 300])
        XCTAssertEqual(ring.availableBytes, 4)

        // Write 6 more samples (12 bytes) -> wraps around the 16-byte ring cleanly.
        let second: [Int16] = [600, 700, 800, 900, 1000, 1100]
        XCTAssertEqual(ring.writePcm16Samples(second, sampleRate: 16_000, channelCount: 1), 12)
        XCTAssertEqual(ring.availableBytes, 16)
        XCTAssertEqual(ring.droppedBytes, 0)

        let drained2 = ring.drainMono16kHz(maxSourceBytes: 16)
        XCTAssertEqual(drained2, [400, 500, 600, 700, 800, 900, 1000, 1100])
    }

    func testRingBufferOverflowDropsOldestSamplesWithoutBlocking() {
        let ring = VoiceCaptionPcmRingBuffer(capacityBytes: 8) // 4 Int16 samples
        let samples: [Int16] = [1, 2, 3, 4, 5, 6]
        let accepted = ring.writePcm16Samples(samples, sampleRate: 16_000, channelCount: 1)
        XCTAssertEqual(accepted, 8)
        XCTAssertEqual(ring.droppedBytes, 4)
        XCTAssertEqual(ring.drainMono16kHz(maxSourceBytes: 8), [3, 4, 5, 6])
    }

    func testRingBufferDownmixes48kHzStereoTo16kHzMono() {
        // 6 stereo frames at 48 kHz -> 2 mono frames at 16 kHz.
        let stereo48k: [Int16] = [
            1000, 3000, // avg 2000
            1000, 3000,
            1000, 3000,
            4000, 6000, // avg 5000
            4000, 6000,
            4000, 6000,
        ]
        let mono16k = VoiceCaptionPcmRingBuffer.convertToMono16kHz(
            samples: stereo48k,
            sampleRate: 48_000,
            channelCount: 2
        )
        XCTAssertEqual(mono16k.count, 2)
        XCTAssertEqual(mono16k[0], 2000)
        XCTAssertEqual(mono16k[1], 5000)
    }

    func testRingBufferClosePreventsFurtherWritesUntilReset() {
        let ring = VoiceCaptionPcmRingBuffer(capacityBytes: 32)
        ring.close()
        XCTAssertTrue(ring.isClosed)
        XCTAssertEqual(ring.writePcm16Samples([10, 20], sampleRate: 16_000, channelCount: 1), 0)

        ring.reset()
        XCTAssertFalse(ring.isClosed)
        XCTAssertEqual(ring.writePcm16Samples([10, 20], sampleRate: 16_000, channelCount: 1), 4)
    }

    // MARK: - Authorization, tap gating, speaker attribution, rolling restart, locale switch

    func testFirstTimeAuthorizationRequestsOnceAndStartsWhenGranted() {
        let fake = FakeVoiceCaptionRecognizerClient()
        fake.authStatus = .notDetermined
        var tapEvents: [Bool] = []
        let controller = VoiceLiveCaptionController(
            recognizerClient: fake,
            setAudioTap: { enabled, _ in tapEvents.append(enabled) },
            initialLocale: Locale(identifier: "en_US")
        )

        controller.onVoiceSessionStateChanged(.connected)
        controller.setEnabled(true)

        XCTAssertEqual(fake.authRequestCount, 1)
        XCTAssertFalse(controller.currentState.active)
        XCTAssertTrue(tapEvents.isEmpty)

        // User grants permission -> pipeline activates.
        fake.authStatus = .authorized
        fake.pendingAuthCompletion?(.authorized)

        XCTAssertTrue(controller.currentState.active)
        XCTAssertNil(controller.currentState.error)
        XCTAssertEqual(tapEvents, [true])
        XCTAssertEqual(fake.startedLocales, ["en_US"])
    }

    func testPermissionDeniedSurfacesTypedErrorWithoutStartingTap() {
        let fake = FakeVoiceCaptionRecognizerClient()
        fake.authStatus = .denied
        var tapEnabled = false
        let controller = VoiceLiveCaptionController(
            recognizerClient: fake,
            setAudioTap: { enabled, _ in tapEnabled = enabled },
            initialLocale: Locale(identifier: "en_US")
        )

        controller.onVoiceSessionStateChanged(.connected)
        controller.setEnabled(true)

        XCTAssertFalse(controller.currentState.active)
        XCTAssertFalse(tapEnabled)
        XCTAssertEqual(controller.currentState.error, .permissionDenied)
    }

    func testSpeakerAttributionExcludesLocalAgentAndAppliesHoldWindow() {
        let fake = FakeVoiceCaptionRecognizerClient()
        var now = Date(timeIntervalSince1970: 1_700_000_000)
        let controller = VoiceLiveCaptionController(
            recognizerClient: fake,
            setAudioTap: { _, _ in },
            localAgentIdProvider: { "local-uuid" },
            initialLocale: Locale(identifier: "en_US"),
            speakerHoldSeconds: 2.5,
            clock: { now }
        )

        controller.onVoiceSessionStateChanged(.connected)
        controller.setEnabled(true)

        controller.onParticipantsUpdated([
            VoiceParticipantRow(id: "local-uuid", displayName: "Me", level: 0.95, speaking: true, muted: false),
            VoiceParticipantRow(id: "remote-1", displayName: "Alice Resident", level: 0.4, speaking: true, muted: false),
            VoiceParticipantRow(id: "remote-2", displayName: "Bob Resident", level: 0.8, speaking: true, muted: false),
        ])

        fake.activeDelegate?.recognizerDidEmitPartial("Hello everyone")
        XCTAssertEqual(controller.currentState.partialSegment?.speakerName, "Bob Resident")
        XCTAssertEqual(controller.currentState.activeSpeakerName, "Bob Resident")

        // Speakers go silent; within 2.5s hold window, final caption still attributes to Bob.
        now = now.addingTimeInterval(1.5)
        controller.onParticipantsUpdated([
            VoiceParticipantRow(id: "remote-2", displayName: "Bob Resident", level: 0.0, speaking: false, muted: false),
        ])
        fake.activeDelegate?.recognizerDidEmitFinal("Hello everyone!")
        XCTAssertEqual(controller.currentState.segments.count, 1)
        XCTAssertEqual(controller.currentState.segments[0].speakerName, "Bob Resident")
        XCTAssertEqual(controller.currentState.segments[0].text, "Hello everyone!")

        // Past 2.5s hold window, speaker falls back to unknown dash.
        now = now.addingTimeInterval(3.0)
        fake.activeDelegate?.recognizerDidEmitFinal("Anyone there?")
        XCTAssertEqual(controller.currentState.segments.count, 2)
        XCTAssertEqual(controller.currentState.segments[1].speakerName, VoiceLiveCaptionController.unknownSpeakerLabel)
    }

    func testRollingSessionRestartCommitsPartialAndPreservesTranscript() {
        let fake = FakeVoiceCaptionRecognizerClient()
        let controller = VoiceLiveCaptionController(
            recognizerClient: fake,
            setAudioTap: { _, _ in },
            initialLocale: Locale(identifier: "en_US")
        )

        controller.onVoiceSessionStateChanged(.connected)
        controller.setEnabled(true)
        controller.onParticipantsUpdated([
            VoiceParticipantRow(id: "remote-1", displayName: "Maya", level: 0.7, speaking: true, muted: false),
        ])

        fake.activeDelegate?.recognizerDidEmitFinal("First line")
        fake.activeDelegate?.recognizerDidEmitPartial("Second line in progress")

        // Simulate 50-second rolling restart before Apple's 60-second limit.
        fake.activeDelegate?.recognizerDidRequestRollingRestart()

        let state = controller.currentState
        XCTAssertTrue(state.active)
        XCTAssertNil(state.partialSegment)
        XCTAssertEqual(state.segments.map(\.text), ["First line", "Second line in progress"])
        XCTAssertEqual(fake.startedLocales, ["en_US", "en_US"])
        XCTAssertEqual(fake.stopCount, 1)
    }

    func testMidCallLocaleSwitchRestartsRecognizerAndHandlesUnsupportedOfflineLocale() {
        let fake = FakeVoiceCaptionRecognizerClient()
        let controller = VoiceLiveCaptionController(
            recognizerClient: fake,
            setAudioTap: { _, _ in },
            initialLocale: Locale(identifier: "en_US")
        )

        controller.onVoiceSessionStateChanged(.connected)
        controller.setEnabled(true)
        fake.activeDelegate?.recognizerDidEmitFinal("Welcome")

        // Switch to supported French locale mid-call.
        controller.updateLocale(Locale(identifier: "fr_FR"))
        XCTAssertTrue(controller.currentState.active)
        XCTAssertNil(controller.currentState.error)
        XCTAssertEqual(fake.startedLocales, ["en_US", "fr_FR"])
        XCTAssertEqual(controller.currentState.segments.map(\.text), ["Welcome"])

        // Switch to a locale without an offline model -> surfaces `.languageUnavailable`.
        controller.updateLocale(Locale(identifier: "ar"))
        XCTAssertFalse(controller.currentState.active)
        XCTAssertEqual(controller.currentState.error, .languageUnavailable)
    }

    func testAudioInterruptionPausesAndRecoversAutomatically() {
        let fake = FakeVoiceCaptionRecognizerClient()
        var tapEvents: [Bool] = []
        let controller = VoiceLiveCaptionController(
            recognizerClient: fake,
            setAudioTap: { enabled, _ in tapEvents.append(enabled) },
            initialLocale: Locale(identifier: "en_US")
        )

        controller.onVoiceSessionStateChanged(.connected)
        controller.setEnabled(true)
        XCTAssertTrue(controller.currentState.active)

        controller.onAudioInterruptionChanged(true)
        XCTAssertFalse(controller.currentState.active)
        XCTAssertEqual(controller.currentState.error, .audioInterrupted)
        XCTAssertEqual(tapEvents.last, false)

        controller.onAudioInterruptionChanged(false)
        XCTAssertTrue(controller.currentState.active)
        XCTAssertNil(controller.currentState.error)
        XCTAssertEqual(tapEvents.last, true)
    }

    func testTranscriptFormattingVisibleLinesAndResetOnVoiceLeave() {
        let fake = FakeVoiceCaptionRecognizerClient()
        let fixedDate = Date(timeIntervalSince1970: 3661) // 01:01:01 UTC
        let controller = VoiceLiveCaptionController(
            recognizerClient: fake,
            setAudioTap: { _, _ in },
            initialLocale: Locale(identifier: "en_US"),
            clock: { fixedDate }
        )

        controller.onVoiceSessionStateChanged(.connected)
        controller.setEnabled(true)
        controller.onParticipantsUpdated([
            VoiceParticipantRow(id: "remote-1", displayName: "Kai", level: 0.6, speaking: true, muted: false),
        ])

        fake.activeDelegate?.recognizerDidEmitFinal("Line one")
        fake.activeDelegate?.recognizerDidEmitFinal("Line two")
        fake.activeDelegate?.recognizerDidEmitPartial("Line three")

        let state = controller.currentState
        XCTAssertTrue(state.hasTranscript)
        XCTAssertEqual(state.visibleLines(maxLines: 2).map(\.text), ["Line two", "Line three"])

        let utc = TimeZone(secondsFromGMT: 0) ?? .current
        let formatted = state.formatTranscript(timeZone: utc)
        XCTAssertEqual(
            formatted,
            "[01:01:01] Kai: Line one\n[01:01:01] Kai: Line two\n[01:01:01] Kai: Line three"
        )

        controller.resetForVoiceLeave()
        XCTAssertFalse(controller.currentState.active)
        XCTAssertFalse(controller.currentState.hasTranscript)
        XCTAssertTrue(controller.currentState.segments.isEmpty)
        XCTAssertNil(controller.currentState.partialSegment)
    }

    func testSpeechErrorMapperAndLocalizationKeys() {
        let silence = VoiceCaptionErrorMapper.mapSpeechError(domain: "kAFAssistantErrorDomain", code: 1110)
        XCTAssertTrue(silence.recoverable)

        let offlineMissing = VoiceCaptionErrorMapper.mapSpeechError(domain: "kAFAssistantErrorDomain", code: 1101)
        XCTAssertEqual(offlineMissing.error, .languageUnavailable)
        XCTAssertFalse(offlineMissing.recoverable)

        let busy = VoiceCaptionErrorMapper.mapSpeechError(domain: "kAFAssistantErrorDomain", code: 209)
        XCTAssertEqual(busy.error, .recognizerBusy)
        XCTAssertFalse(busy.recoverable)

        let audio = VoiceCaptionErrorMapper.mapSpeechError(domain: "kAFAssistantErrorDomain", code: 300)
        XCTAssertEqual(audio.error, .audioInterrupted)
        XCTAssertFalse(audio.recoverable)

        let denied = VoiceCaptionErrorMapper.mapSpeechError(domain: "SFSpeechErrorDomain", code: 2)
        XCTAssertEqual(denied.error, .permissionDenied)
        XCTAssertFalse(denied.recoverable)

        // Every VoiceCaptionError case maps to a non-empty localization key.
        for error in VoiceCaptionError.allCases {
            XCTAssertFalse(error.localizationKey.rawValue.isEmpty)
        }
    }

    @MainActor
    func testVoiceStoreClearsCaptionTranscriptWhenLeavingVoice() {
        let store = VoiceStore()
        var state = VoiceCaptionState(supported: true, enabled: true, active: true)
        state.segments = [
            VoiceCaptionSegment(
                id: 1,
                speakerId: "r1",
                speakerName: "Ari",
                text: "Hello",
                timestamp: Date(timeIntervalSince1970: 0),
                isFinal: true
            ),
        ]
        store.applyVoiceCaptionState(state)
        XCTAssertTrue(store.voiceCaptionState.hasTranscript)

        store.leaveVoice(userInitiated: true)
        XCTAssertFalse(store.voiceCaptionState.active)
        XCTAssertFalse(store.voiceCaptionState.hasTranscript)
    }
}
