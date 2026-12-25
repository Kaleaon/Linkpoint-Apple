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
            mainMuted: true,
            mainVolume: 1.8,
            voiceVolume: -0.2,
            parcelStreamVolume: 0.45,
            earsAtCamera: false,
            sfxVolume: 0.65,
            headTrackedSpatialAudio: false,
            ambientVolume: 0.35,
            uiVolume: 0.9
        )
        SoundAudioSettingsStore.save(custom, defaults: defaults)
        let loaded = SoundAudioSettingsStore.load(defaults: defaults)
        XCTAssertTrue(loaded.mainMuted)
        XCTAssertEqual(loaded.mainVolume, 1.0, accuracy: 1e-6)
        XCTAssertEqual(loaded.voiceVolume, 0.0, accuracy: 1e-6)
        XCTAssertEqual(loaded.parcelStreamVolume, 0.45, accuracy: 1e-6)
        XCTAssertEqual(loaded.sfxVolume, 0.65, accuracy: 1e-6)
        XCTAssertEqual(loaded.ambientVolume, 0.35, accuracy: 1e-6)
        XCTAssertEqual(loaded.uiVolume, 0.9, accuracy: 1e-6)
        XCTAssertFalse(loaded.earsAtCamera)
        XCTAssertFalse(loaded.headTrackedSpatialAudioEnabled)
        XCTAssertEqual(
            defaults.object(forKey: HeadTrackedSpatialAudioPolicy.preferenceKey) as? Bool,
            false
        )
    }

    func testEffectiveInWorldAudioChannelGainsAndMuteSilencing() {
        let def = SoundAudioSettings.default
        XCTAssertEqual(def.effectiveSfxGain, 1.0, accuracy: 1e-6)
        XCTAssertEqual(def.effectiveAmbientGain, 0.7, accuracy: 1e-6)
        XCTAssertEqual(def.effectiveUiGain, 0.7, accuracy: 1e-6)
        XCTAssertTrue(def.headTrackedSpatialAudioEnabled)

        let scaled = SoundAudioSettings(
            mainMuted: false,
            mainVolume: 0.5,
            voiceVolume: 0.8,
            parcelStreamVolume: 0.6,
            earsAtCamera: true,
            sfxVolume: 0.8,
            headTrackedSpatialAudio: true,
            ambientVolume: 0.4,
            uiVolume: 0.6
        )
        XCTAssertEqual(scaled.effectiveSfxGain, 0.4, accuracy: 1e-6)
        XCTAssertEqual(scaled.effectiveAmbientGain, 0.2, accuracy: 1e-6)
        XCTAssertEqual(scaled.effectiveUiGain, 0.6, accuracy: 1e-6)

        var muted = scaled
        muted.mainMuted = true
        XCTAssertEqual(muted.effectiveSfxGain, 0.0, accuracy: 1e-6)
        XCTAssertEqual(muted.effectiveAmbientGain, 0.0, accuracy: 1e-6)
        XCTAssertEqual(muted.effectiveUiGain, 0.6, accuracy: 1e-6)
        XCTAssertEqual(muted.effectiveParcelStreamGain, 0.0, accuracy: 1e-6)
        XCTAssertEqual(muted.effectiveVoiceOutputGain, 0.0, accuracy: 1e-6)

        let nonFinite = SoundAudioSettings(
            mainMuted: false,
            mainVolume: 1.0,
            voiceVolume: 1.0,
            parcelStreamVolume: 0.7,
            earsAtCamera: true,
            sfxVolume: .nan,
            ambientVolume: .infinity,
            uiVolume: -.infinity
        )
        XCTAssertEqual(nonFinite.effectiveSfxGain, SoundAudioSettings.default.sfxVolume, accuracy: 1e-6)
        XCTAssertEqual(nonFinite.effectiveAmbientGain, SoundAudioSettings.default.ambientVolume, accuracy: 1e-6)
        XCTAssertEqual(nonFinite.effectiveUiGain, SoundAudioSettings.default.uiVolume, accuracy: 1e-6)
    }

    func testEffectiveVoiceOutputGainAndMuteCalculation() {
        XCTAssertEqual(SoundAudioSettings.default.effectiveVoiceOutputGain, 1.0, accuracy: 1e-6)
        XCTAssertTrue(SoundAudioSettings.default.remoteVoiceTracksEnabled)

        let scaled = SoundAudioSettings(
            mainMuted: false,
            mainVolume: 0.5,
            voiceVolume: 0.4,
            parcelStreamVolume: 0.7,
            earsAtCamera: true
        )
        XCTAssertEqual(scaled.effectiveVoiceOutputGain, 0.2, accuracy: 1e-6)
        XCTAssertTrue(scaled.remoteVoiceTracksEnabled)

        var muted = scaled
        muted.mainMuted = true
        XCTAssertEqual(muted.effectiveVoiceOutputGain, 0.0, accuracy: 1e-6)
        XCTAssertFalse(muted.remoteVoiceTracksEnabled)

        let outOfRange = SoundAudioSettings(
            mainMuted: false,
            mainVolume: 2.5,
            voiceVolume: -0.3,
            parcelStreamVolume: 0.7,
            earsAtCamera: true
        )
        XCTAssertEqual(outOfRange.effectiveVoiceOutputGain, 0.0, accuracy: 1e-6)

        let nonFinite = SoundAudioSettings(
            mainMuted: false,
            mainVolume: .nan,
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
        XCTAssertEqual(VoiceEngineContract.backgroundAudioDecision, "active-call-audio")
    }

    // MARK: - Shared Voice Components Static Audit

    private static var repositoryRootDirectory: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private static var linkpointSourceDirectory: URL {
        repositoryRootDirectory.appendingPathComponent("Linkpoint", isDirectory: true)
    }

    private func readRepoFile(_ relativePath: String) throws -> String {
        let url = Self.repositoryRootDirectory.appendingPathComponent(relativePath)
        return try String(contentsOf: url, encoding: .utf8)
    }

    private func allLinkpointSwiftSources() throws -> [(name: String, content: String)] {
        let entries = try FileManager.default.contentsOfDirectory(
            at: Self.linkpointSourceDirectory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )
        return try entries
            .filter { $0.pathExtension == "swift" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .map { (name: $0.lastPathComponent, content: try String(contentsOf: $0, encoding: .utf8)) }
    }

    func testSharedVoiceComponentsDefineAccessibleProcessingAndModerationPrimitives() throws {
        let shared = try readRepoFile("Linkpoint/VoiceSharedComponents.swift")

        XCTAssertTrue(shared.contains("struct VoiceProcessingSectionView"))
        XCTAssertTrue(shared.contains("AccessibleSwitchRow"))
        XCTAssertTrue(shared.contains("AccessibleLabeledSlider"))
        XCTAssertTrue(shared.contains("formattedValueOverride:"))
        XCTAssertTrue(shared.contains(".accessibilityAddTraits(.isHeader)"))

        XCTAssertTrue(shared.contains("struct VoiceModerationMenuItems"))
        XCTAssertTrue(shared.contains("struct VoiceModerationMenuButton"))
        XCTAssertTrue(shared.contains("struct VoiceParticipantRowView"))
        XCTAssertTrue(shared.contains("AccessibleActionRow"))
        XCTAssertTrue(shared.contains("AccessibleControlsDefaults.minControlRowHeight"))
        XCTAssertTrue(shared.contains("ellipsis.circle"))
        XCTAssertTrue(shared.contains(".accessibilityLabel(L10n.Shell.Voice.moderationOptions.key)"))
        XCTAssertTrue(shared.contains(".accessibilityHint("))
        XCTAssertTrue(shared.contains("isVoiceModerator"))
        XCTAssertTrue(shared.contains(".contextMenu"))

        XCTAssertTrue(shared.contains("L10n.Shell.Voice.muteForMeOnly.key"))
        XCTAssertTrue(shared.contains("L10n.Shell.Voice.unmuteForMe.key"))
        XCTAssertTrue(shared.contains("L10n.Shell.Voice.muteVoice.key"))
        XCTAssertTrue(shared.contains("L10n.Shell.Voice.unmuteVoice.key"))
        XCTAssertTrue(shared.contains("L10n.Shell.Voice.muteAllVoices.key"))
        XCTAssertTrue(shared.contains("L10n.Shell.Voice.unmuteAllVoices.key"))
    }

    func testAllVoiceViewsUseSharedVoiceProcessingSectionWithZeroDuplicateSteppers() throws {
        let soundSettings = try readRepoFile("Linkpoint/SoundSettingsView.swift")
        let voiceMixer = try readRepoFile("Linkpoint/VoiceMixerView.swift")
        let voiceModeration = try readRepoFile("Linkpoint/VoiceModerationView.swift")

        XCTAssertTrue(soundSettings.contains("VoiceProcessingSectionView("))
        XCTAssertTrue(voiceMixer.contains("VoiceProcessingSectionView"))
        XCTAssertTrue(voiceModeration.contains("VoiceProcessingSectionView("))

        // Preserve existing accessibility identifiers across voice views.
        XCTAssertTrue(soundSettings.contains("sound_settings_open_voice_mixer"))
        XCTAssertTrue(voiceMixer.contains("voice_mixer_open_sound_settings"))
        XCTAssertTrue(voiceMixer.contains("voice_mixer_leave_button"))
        XCTAssertTrue(voiceMixer.contains("voice_mixer_join_spatial_button"))
        XCTAssertTrue(voiceMixer.contains("voice_mixer_mute_button"))
        XCTAssertTrue(voiceModeration.contains("voice_sheet_leave_button"))
        XCTAssertTrue(voiceModeration.contains("voice_sheet_join_button"))
        XCTAssertTrue(voiceModeration.contains("voice_sheet_mute_button"))
        XCTAssertTrue(voiceModeration.contains("voice_sheet_ptt_button"))

        // Verify zero duplicate "Noise suppression:" steppers across Linkpoint/.
        let sources = try allLinkpointSwiftSources()
        XCTAssertFalse(sources.isEmpty)
        for source in sources {
            XCTAssertFalse(
                source.content.contains("Noise suppression:"),
                "\(source.name) must not contain a bare 'Noise suppression:' stepper; use VoiceProcessingSectionView"
            )
        }
    }

    func testVoiceViewsUseSharedParticipantRowWithNoContextMenuOnlyModeration() throws {
        let voiceMixer = try readRepoFile("Linkpoint/VoiceMixerView.swift")
        let voiceModeration = try readRepoFile("Linkpoint/VoiceModerationView.swift")

        XCTAssertTrue(voiceMixer.contains("VoiceParticipantRowView(row: row, showMixerControls: true)"))
        XCTAssertTrue(voiceModeration.contains("VoiceParticipantRowView(row: row)"))

        XCTAssertFalse(voiceMixer.contains("private struct VoiceMixerParticipantRow"))
        XCTAssertFalse(voiceModeration.contains("private struct VoiceParticipantRowView"))

        // Guard against context-menu-only moderation rows anywhere under Linkpoint/.
        let sources = try allLinkpointSwiftSources()
        for source in sources where source.name != "VoiceSharedComponents.swift" {
            let hasModerationContextMenu = source.content.contains(".contextMenu")
                && source.content.contains("Moderation options")
            XCTAssertFalse(
                hasModerationContextMenu,
                "\(source.name) must not define an inline context-menu-only moderation row; use VoiceParticipantRowView"
            )
        }
    }

    func testVoiceSharedComponentsRegisteredInManifests() throws {
        let packageManifest = try readRepoFile("Package.swift")
        XCTAssertTrue(
            packageManifest.contains("\"VoiceSharedComponents.swift\""),
            "Package.swift must exclude VoiceSharedComponents.swift from LinkpointCore"
        )

        let pbxproj = try readRepoFile("Linkpoint/Linkpoint.xcodeproj/project.pbxproj")
        XCTAssertTrue(pbxproj.contains("VoiceSharedComponents.swift in Sources"))
        XCTAssertTrue(pbxproj.contains("path = VoiceSharedComponents.swift;"))
    }

    func testParticipantStateKeyPrecedenceMirror801() {
        func row(speaking: Bool, muted: Bool) -> VoiceParticipantRow {
            VoiceParticipantRow(
                id: "801",
                displayName: "Resident",
                level: 0.5,
                speaking: speaking,
                muted: muted
            )
        }
        // Android 9d549ec1: muted wins, then speaking, else silent.
        XCTAssertEqual(row(speaking: true, muted: true).participantStateKey, .voiceBadgeMuted)
        XCTAssertEqual(row(speaking: false, muted: true).participantStateKey, .voiceBadgeMuted)
        XCTAssertEqual(row(speaking: true, muted: false).participantStateKey, .voiceBadgeSpeaking)
        XCTAssertEqual(row(speaking: false, muted: false).participantStateKey, .voiceBadgeSilent)
        XCTAssertEqual(AppLocalization.CoreKey.voiceBadgeMuted.rawValue, "voice.badge.muted")
        XCTAssertEqual(AppLocalization.CoreKey.voiceBadgeSpeaking.rawValue, "voice.badge.speaking")
        XCTAssertEqual(AppLocalization.CoreKey.voiceBadgeSilent.rawValue, "voice.badge.silent")
    }

    func testLiveMixerSliderTouchWrapper1065() {
        let plan = LiveMixerSliderTouchPolicy.plan(sourceKey: "parcel-stream")
        XCTAssertEqual(plan.wrapperIdentifier, "live_mixer_slider_parcel-stream")
        XCTAssertEqual(plan.wrapperMinHeightPt, 48)
        XCTAssertEqual(plan.sliderMinHeightPt, 48)
        XCTAssertTrue(plan.sliderCenteredInWrapper)
        XCTAssertTrue(plan.semanticsOnSlider)
    }

    func testLiveMixerSliderBlankKey1065() {
        XCTAssertNil(LiveMixerSliderTouchPolicy.plan(sourceKey: "").wrapperIdentifier)
        XCTAssertNil(LiveMixerSliderTouchPolicy.plan(sourceKey: "  ").wrapperIdentifier)
        XCTAssertEqual(
            LiveMixerSliderTouchPolicy.plan(sourceKey: " voice ").wrapperIdentifier,
            "live_mixer_slider_voice")
    }
}
