import Foundation
import XCTest
#if canImport(LinkpointCore)
@testable import LinkpointCore
#else
@testable import Linkpoint
#endif

final class VoiceMixerAndAudioSettingsTests: XCTestCase {

    func testSpeakerGainClampsAndFormats() {
        XCTAssertEqual(VoiceSpeakerGain.clamp(-0.5), 0.0)
        XCTAssertEqual(VoiceSpeakerGain.clamp(1.0), 1.0)
        XCTAssertEqual(VoiceSpeakerGain.clamp(3.5), 2.0)
        XCTAssertEqual(VoiceSpeakerGain.clamp(.nan), 1.0)
        XCTAssertEqual(VoiceSpeakerGain.clamp(.infinity), 1.0)
        XCTAssertEqual(VoiceSpeakerGain.percent(for: 0.75), 75)
        XCTAssertEqual(VoiceSpeakerGain.percent(for: 1.5), 150)
    }

    func testSoundAudioSettingsDefaultsClampingAndPersistence() {
        let suiteName = "linkpoint.sound.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        XCTAssertEqual(SoundAudioSettingsStore.load(defaults: defaults), .default)

        let custom = SoundAudioSettings(
            masterMuted: true,
            masterVolume: 1.8,
            voiceVolume: -0.2,
            parcelStreamVolume: 0.45,
            earsAtCamera: false
        )
        SoundAudioSettingsStore.save(custom, defaults: defaults)
        let loaded = SoundAudioSettingsStore.load(defaults: defaults)
        XCTAssertTrue(loaded.masterMuted)
        XCTAssertEqual(loaded.masterVolume, 1.0, accuracy: 1e-6)
        XCTAssertEqual(loaded.voiceVolume, 0.0, accuracy: 1e-6)
        XCTAssertEqual(loaded.parcelStreamVolume, 0.45, accuracy: 1e-6)
        XCTAssertFalse(loaded.earsAtCamera)
    }

    func testEffectiveVoiceOutputGainAndMuteCalculation() {
        XCTAssertEqual(SoundAudioSettings.default.effectiveVoiceOutputGain, 1.0, accuracy: 1e-6)
        XCTAssertTrue(SoundAudioSettings.default.remoteVoiceTracksEnabled)

        let scaled = SoundAudioSettings(
            masterMuted: false,
            masterVolume: 0.5,
            voiceVolume: 0.4,
            parcelStreamVolume: 0.7,
            earsAtCamera: true
        )
        XCTAssertEqual(scaled.effectiveVoiceOutputGain, 0.2, accuracy: 1e-6)
        XCTAssertTrue(scaled.remoteVoiceTracksEnabled)

        var muted = scaled
        muted.masterMuted = true
        XCTAssertEqual(muted.effectiveVoiceOutputGain, 0.0, accuracy: 1e-6)
        XCTAssertFalse(muted.remoteVoiceTracksEnabled)

        let outOfRange = SoundAudioSettings(
            masterMuted: false,
            masterVolume: 2.5,
            voiceVolume: -0.3,
            parcelStreamVolume: 0.7,
            earsAtCamera: true
        )
        XCTAssertEqual(outOfRange.effectiveVoiceOutputGain, 0.0, accuracy: 1e-6)

        let nonFinite = SoundAudioSettings(
            masterMuted: false,
            masterVolume: .nan,
            voiceVolume: .infinity,
            parcelStreamVolume: 0.7,
            earsAtCamera: true
        )
        XCTAssertEqual(nonFinite.effectiveVoiceOutputGain, 1.0, accuracy: 1e-6)
    }

    func testRemoteOutputGainClamping() {
        XCTAssertEqual(SoundAudioSettings.clampRemoteOutputGain(-1.0), 0.0, accuracy: 1e-6)
        XCTAssertEqual(SoundAudioSettings.clampRemoteOutputGain(0.0), 0.0, accuracy: 1e-6)
        XCTAssertEqual(SoundAudioSettings.clampRemoteOutputGain(0.65), 0.65, accuracy: 1e-6)
        XCTAssertEqual(SoundAudioSettings.clampRemoteOutputGain(10.0), 10.0, accuracy: 1e-6)
        XCTAssertEqual(SoundAudioSettings.clampRemoteOutputGain(15.0), 10.0, accuracy: 1e-6)
        XCTAssertEqual(SoundAudioSettings.clampRemoteOutputGain(.nan), 1.0, accuracy: 1e-6)
        XCTAssertEqual(SoundAudioSettings.clampRemoteOutputGain(.infinity), 1.0, accuracy: 1e-6)
    }

    func testWebRtcContractMatchesVoiceParityRtcConfig() {
        XCTAssertEqual(
            WebRtcAdapterContract.requiredSdpSemantics,
            VoiceParityPolicy.RtcConfig.sdpSemantics
        )
        XCTAssertEqual(
            WebRtcAdapterContract.requiredBundlePolicy,
            VoiceParityPolicy.RtcConfig.bundlePolicy
        )
        XCTAssertEqual(
            WebRtcAdapterContract.requiredRtcpMuxPolicy,
            VoiceParityPolicy.RtcConfig.rtcpMuxPolicy
        )
        XCTAssertEqual(
            WebRtcAdapterContract.requiredContinualGatheringPolicy,
            VoiceParityPolicy.RtcConfig.continualGatheringPolicy
        )
        XCTAssertEqual(
            WebRtcAdapterContract.microphoneTrackId,
            VoiceParityPolicy.audioTrackId
        )
        XCTAssertEqual(
            WebRtcAdapterContract.microphoneStreamId,
            VoiceParityPolicy.audioStreamId
        )
        XCTAssertEqual(VoiceEngineContract.backgroundAudioDecision, "foreground-only")
    }
}
