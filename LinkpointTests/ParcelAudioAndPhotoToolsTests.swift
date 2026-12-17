import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class ParcelAudioAndPhotoToolsTests: XCTestCase {
    // MARK: - URL Validation

    func testParcelStreamURLValidatorAcceptsHttpAndHttpsOnly() {
        let http = ParcelAudioStreamURLValidator.validatedStreamURL(from: "http://radio.example.com:8000/stream")
        XCTAssertEqual(http?.absoluteString, "http://radio.example.com:8000/stream")

        let https = ParcelAudioStreamURLValidator.validatedStreamURL(from: "  HTTPS://stream.example.org/live.mp3 \n")
        XCTAssertEqual(https?.scheme?.lowercased(), "https")
        XCTAssertEqual(https?.host, "stream.example.org")

        XCTAssertNil(ParcelAudioStreamURLValidator.validatedStreamURL(from: nil))
        XCTAssertNil(ParcelAudioStreamURLValidator.validatedStreamURL(from: ""))
        XCTAssertNil(ParcelAudioStreamURLValidator.validatedStreamURL(from: "   "))
        XCTAssertNil(ParcelAudioStreamURLValidator.validatedStreamURL(from: "file:///etc/passwd"))
        XCTAssertNil(ParcelAudioStreamURLValidator.validatedStreamURL(from: "ftp://files.example.com/music.mp3"))
        XCTAssertNil(ParcelAudioStreamURLValidator.validatedStreamURL(from: "javascript:alert(1)"))
        XCTAssertNil(ParcelAudioStreamURLValidator.validatedStreamURL(from: "rtsp://stream.example.com/audio"))
        XCTAssertNil(ParcelAudioStreamURLValidator.validatedStreamURL(from: "https://"))
    }

    // MARK: - Effective Parcel Stream Gain

    func testEffectiveParcelStreamGainClampingAndMuteOverride() {
        XCTAssertEqual(SoundAudioSettings.default.effectiveParcelStreamGain, 0.7, accuracy: 1e-6)

        let scaled = SoundAudioSettings(
            mainMuted: false,
            mainVolume: 0.5,
            voiceVolume: 1.0,
            parcelStreamVolume: 0.6,
            earsAtCamera: true
        )
        XCTAssertEqual(scaled.effectiveParcelStreamGain, 0.3, accuracy: 1e-6)

        var muted = scaled
        muted.mainMuted = true
        XCTAssertEqual(muted.effectiveParcelStreamGain, 0.0, accuracy: 1e-6)

        let outOfRange = SoundAudioSettings(
            mainMuted: false,
            mainVolume: 2.5,
            voiceVolume: 1.0,
            parcelStreamVolume: 1.8,
            earsAtCamera: true
        )
        XCTAssertEqual(outOfRange.effectiveParcelStreamGain, 1.0, accuracy: 1e-6)

        let negative = SoundAudioSettings(
            mainMuted: false,
            mainVolume: 0.8,
            voiceVolume: 1.0,
            parcelStreamVolume: -0.4,
            earsAtCamera: true
        )
        XCTAssertEqual(negative.effectiveParcelStreamGain, 0.0, accuracy: 1e-6)

        let nonFinite = SoundAudioSettings(
            mainMuted: false,
            mainVolume: .nan,
            voiceVolume: 1.0,
            parcelStreamVolume: .infinity,
            earsAtCamera: true
        )
        XCTAssertEqual(nonFinite.effectiveParcelStreamGain, 0.7, accuracy: 1e-6)
    }

    // MARK: - Parcel URL Transition Handling

    func testParcelURLTransitionsStartSwitchAndStopCleanly() {
        var machine = ParcelAudioStreamStateMachine()
        let urlA = URL(string: "https://stream.example.com/a.mp3")!
        let urlB = URL(string: "http://stream.example.com/b.mp3")!

        // Updating parcel URL while playback is disabled does not start playback.
        XCTAssertEqual(machine.updateParcelMusicUrl(urlA.absoluteString), .none)
        XCTAssertEqual(machine.playbackState, .stopped)

        // Enabling playback loads and plays the active parcel stream.
        XCTAssertEqual(machine.setPlaybackEnabled(true), .loadAndPlay(urlA))
        XCTAssertEqual(machine.playbackState, .buffering(url: urlA.absoluteString))

        machine.noteBackendStatus(.playing)
        XCTAssertEqual(machine.playbackState, .playing(url: urlA.absoluteString))

        // Re-reporting the same parcel URL is a no-op (no stutter).
        XCTAssertEqual(machine.updateParcelMusicUrl(urlA.absoluteString), .none)
        XCTAssertEqual(machine.playbackState, .playing(url: urlA.absoluteString))

        // Crossing into a parcel with a different URL switches immediately.
        XCTAssertEqual(machine.updateParcelMusicUrl(urlB.absoluteString), .loadAndPlay(urlB))
        XCTAssertEqual(machine.playbackState, .buffering(url: urlB.absoluteString))

        // Crossing into a parcel with no stream stops and releases AVPlayer.
        XCTAssertEqual(machine.updateParcelMusicUrl(nil), .stopAndRelease)
        XCTAssertEqual(machine.playbackState, .stopped)
        XCTAssertTrue(machine.playbackEnabled)

        // Crossing into a parcel with an invalid scheme reports error without loading.
        XCTAssertEqual(machine.updateParcelMusicUrl("ftp://invalid.example.com/a.mp3"), .none)
        XCTAssertTrue(machine.playbackState.isError)

        // Crossing into a parcel with a valid URL resumes automatically.
        XCTAssertEqual(machine.updateParcelMusicUrl(urlA.absoluteString), .loadAndPlay(urlA))
        XCTAssertEqual(machine.playbackState, .buffering(url: urlA.absoluteString))

        // Session disconnect stops and releases immediately and disables playback.
        XCTAssertEqual(machine.handleSessionDisconnected(), .stopAndRelease)
        XCTAssertEqual(machine.playbackState, .stopped)
        XCTAssertFalse(machine.playbackEnabled)
    }

    // MARK: - Voice & Interruption Pause/Resume Transitions

    func testVoiceActivationPausesAndResumesParcelAudio() {
        var machine = ParcelAudioStreamStateMachine()
        let urlA = URL(string: "https://stream.example.com/voice-test.mp3")!
        let urlB = URL(string: "https://stream.example.com/new-parcel.mp3")!

        _ = machine.updateParcelMusicUrl(urlA.absoluteString)
        XCTAssertEqual(machine.setPlaybackEnabled(true), .loadAndPlay(urlA))
        machine.noteBackendStatus(.playing)

        // Voice activates -> pause immediately.
        XCTAssertEqual(machine.setVoiceActive(true), .pause)
        XCTAssertEqual(machine.playbackState, .pausedForVoice(url: urlA.absoluteString))
        XCTAssertTrue(machine.playbackState.isPausedBySystem)

        // Voice ends while playback still enabled -> resume existing stream.
        XCTAssertEqual(machine.setVoiceActive(false), .play)
        XCTAssertEqual(machine.playbackState, .playing(url: urlA.absoluteString))

        // Voice activates again, user crosses parcel during call, then voice ends -> load new URL.
        XCTAssertEqual(machine.setVoiceActive(true), .pause)
        XCTAssertEqual(machine.updateParcelMusicUrl(urlB.absoluteString), .stopAndRelease)
        XCTAssertEqual(machine.playbackState, .pausedForVoice(url: urlB.absoluteString))
        XCTAssertEqual(machine.setVoiceActive(false), .loadAndPlay(urlB))
        XCTAssertEqual(machine.playbackState, .buffering(url: urlB.absoluteString))

        // If user disables playback while paused for voice, leaving voice stays stopped.
        XCTAssertEqual(machine.setVoiceActive(true), .pause)
        XCTAssertEqual(machine.setPlaybackEnabled(false), .stopAndRelease)
        XCTAssertEqual(machine.setVoiceActive(false), .none)
        XCTAssertEqual(machine.playbackState, .stopped)
    }

    func testAudioInterruptionRespectsShouldResumeFlag() {
        var machine = ParcelAudioStreamStateMachine()
        let url = URL(string: "https://stream.example.com/interrupt.mp3")!

        _ = machine.updateParcelMusicUrl(url.absoluteString)
        XCTAssertEqual(machine.setPlaybackEnabled(true), .loadAndPlay(url))
        machine.noteBackendStatus(.playing)

        // Resumable interruption pauses then resumes.
        XCTAssertEqual(machine.setAudioInterrupted(true), .pause)
        XCTAssertEqual(machine.playbackState, .pausedForInterruption(url: url.absoluteString))
        XCTAssertEqual(machine.setAudioInterrupted(false, shouldResume: true), .play)
        XCTAssertEqual(machine.playbackState, .playing(url: url.absoluteString))

        // Non-resumable interruption stops and does not auto-resume.
        XCTAssertEqual(machine.setAudioInterrupted(true), .pause)
        XCTAssertEqual(machine.setAudioInterrupted(false, shouldResume: false), .stopAndRelease)
        XCTAssertFalse(machine.playbackEnabled)
        XCTAssertEqual(machine.playbackState, .stopped)
    }

    // MARK: - Viewport Photo Tools Wiring on RenderingSettingsStore

    @MainActor
    func testRenderingSettingsStoreViewportPhotoToolsBindingAndLogoutCleanup() {
        let store = RenderingSettingsStore()
        XCTAssertFalse(store.viewportPhotoToolsAvailable)
        XCTAssertFalse(store.requestOpenEepEnvironmentStudio())
        XCTAssertFalse(store.requestCaptureViewportSnapshot())

        var eepOpenCount = 0
        var snapshotCaptureCount = 0
        store.bindViewportPhotoToolActions(
            onOpenEepStudio: { eepOpenCount += 1 },
            onCaptureSnapshot: { snapshotCaptureCount += 1 }
        )
        XCTAssertTrue(store.viewportPhotoToolsAvailable)
        XCTAssertTrue(store.requestOpenEepEnvironmentStudio())
        XCTAssertTrue(store.requestCaptureViewportSnapshot())
        XCTAssertEqual(eepOpenCount, 1)
        XCTAssertEqual(snapshotCaptureCount, 1)

        store.resetForLogout()
        XCTAssertFalse(store.viewportPhotoToolsAvailable)
        XCTAssertFalse(store.requestOpenEepEnvironmentStudio())
        XCTAssertFalse(store.requestCaptureViewportSnapshot())
    }

    // MARK: - Static Source & Manifest Audits

    private static var repositoryRootDirectory: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private func readRepoFile(_ relativePath: String) throws -> String {
        let url = Self.repositoryRootDirectory.appendingPathComponent(relativePath)
        return try String(contentsOf: url, encoding: .utf8)
    }

    func testParcelAudioAndPhotoToolsWiringInViewsAndManifests() throws {
        let soundSettings = try readRepoFile("Linkpoint/SoundSettingsView.swift")
        XCTAssertFalse(soundSettings.contains("sound_settings_parcel_stream_unavailable"))
        XCTAssertTrue(soundSettings.contains("sound_settings_parcel_stream_toggle"))
        XCTAssertTrue(soundSettings.contains("sound_settings_parcel_stream_status"))
        XCTAssertTrue(soundSettings.contains("setParcelStreamVolume"))

        let parcelInfo = try readRepoFile("Linkpoint/ParcelInfoView.swift")
        XCTAssertTrue(parcelInfo.contains("parcel_audio_play_pause_button"))
        XCTAssertTrue(parcelInfo.contains("parcel_audio_mute_button"))
        XCTAssertTrue(parcelInfo.contains("parcel_audio_status_label"))
        XCTAssertTrue(parcelInfo.contains("parcel_audio_stream_volume"))
        XCTAssertFalse(parcelInfo.contains("parcel_audio_play_button"))
        XCTAssertFalse(parcelInfo.contains("parcel_audio_stop_button"))
        XCTAssertFalse(parcelInfo.contains("parcel_audio_stream_status"))
        XCTAssertFalse(parcelInfo.contains("parcelStreamCoordinatorControlsSection"))

        let sessionBridge = try readRepoFile("Linkpoint/SessionBridge.swift")
        XCTAssertFalse(sessionBridge.contains("ParcelAudioStreamCoordinator"))
        XCTAssertFalse(sessionBridge.contains("parcelAudioCoordinator"))

        let dockedPanels = try readRepoFile("Linkpoint/DockedPanelHostViews.swift")
        XCTAssertTrue(dockedPanels.contains("photo_tools_open_eep_studio_button"))
        XCTAssertTrue(dockedPanels.contains("photo_tools_capture_snapshot_button"))
        XCTAssertFalse(dockedPanels.contains("\"photo_tools_capture_snapshot\""))
        XCTAssertFalse(dockedPanels.contains("\"photo_tools_open_eep\""))
        XCTAssertTrue(dockedPanels.contains("savedPresets: renderingSettingsStore.eepPresets"))
        XCTAssertTrue(dockedPanels.contains("onStopAllAnimations:"))
        XCTAssertFalse(dockedPanels.contains("WindLight sky overrides"))

        let aoSettings = try readRepoFile("Linkpoint/ClientAoSettings.swift")
        XCTAssertTrue(aoSettings.contains("ao_stop_all_animations_button"))
        XCTAssertTrue(aoSettings.contains("L10n.Shell.Docked.stopAllAnimations.key"))

        let viewportHost = try readRepoFile("Linkpoint/WorldViewportHostView.swift")
        XCTAssertTrue(viewportHost.contains("cockpit.poserAvailable = false"))
        XCTAssertFalse(viewportHost.contains("cockpit.poserAvailable = true"))

        let outfitsView = try readRepoFile("Linkpoint/OutfitsView.swift")
        XCTAssertFalse(outfitsView.contains("BodyShapeEditorPolicy.shapeCategories"))
        XCTAssertFalse(outfitsView.contains("outfits_body_shape_capability_notice"))

        let inventoryView = try readRepoFile("Linkpoint/InventoryView.swift")
        XCTAssertTrue(inventoryView.contains("L10n.Shell.InventoryExt.giveItemUnavailable.key"))

        let commerceStore = try readRepoFile("Linkpoint/CommerceInventoryStore.swift")
        XCTAssertTrue(commerceStore.contains("L10n.Shell.InventoryExt.giveItemUnavailable"))
        XCTAssertTrue(commerceStore.contains("L10n.Shell.Outfits.bodyShapeSaveUnavailable"))
        XCTAssertFalse(commerceStore.contains("requires the linkpoint-base giveInventoryItem"))
        XCTAssertFalse(commerceStore.contains("requires the linkpoint-base saveWornShape"))

        let packageManifest = try readRepoFile("Package.swift")
        XCTAssertTrue(packageManifest.contains("\"ParcelAudioPlayerController.swift\""))
        XCTAssertFalse(packageManifest.contains("\"ParcelAudioStreamCoordinator.swift\""))
        XCTAssertFalse(packageManifest.contains("\"ParcelAudioStreamPolicy.swift\""))

        let pbxproj = try readRepoFile("Linkpoint/Linkpoint.xcodeproj/project.pbxproj")
        XCTAssertTrue(pbxproj.contains("ParcelAudioStreamPolicy.swift in Sources"))
        XCTAssertTrue(pbxproj.contains("ParcelAudioPlayerController.swift in Sources"))
        XCTAssertFalse(pbxproj.contains("ParcelAudioStreamCoordinator.swift"))
        XCTAssertTrue(pbxproj.contains("ParcelAudioAndPhotoToolsTests.swift in Sources"))
    }
}
