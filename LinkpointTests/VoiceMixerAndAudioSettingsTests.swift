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
        XCTAssertEqual(VoiceEngineContract.backgroundAudioDecision, "active-call-audio")
    }
}
