import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class ParcelAudioStreamPolicyTests: XCTestCase {
    // MARK: - URL Validation

    func testValidatesHttpAndHttpsStreamURLs() {
        let httpResult = ParcelAudioStreamPolicy.validateStreamURL("  http://stream.club.example:8000/live  ")
        XCTAssertEqual(httpResult, .valid(URL(string: "http://stream.club.example:8000/live")!))

        let httpsResult = ParcelAudioStreamPolicy.validateStreamURL("https://radio.secondlife.example/mount.mp3")
        XCTAssertEqual(httpsResult, .valid(URL(string: "https://radio.secondlife.example/mount.mp3")!))

        let uppercaseScheme = ParcelAudioStreamPolicy.validateStreamURL("HTTP://198.51.100.42:8080/;stream.mp3")
        XCTAssertEqual(uppercaseScheme, .valid(URL(string: "HTTP://198.51.100.42:8080/;stream.mp3")!))
    }

    func testRejectsEmptyAndUnsupportedOrMalformedStreamURLs() {
        XCTAssertEqual(ParcelAudioStreamPolicy.validateStreamURL(nil), .empty)
        XCTAssertEqual(ParcelAudioStreamPolicy.validateStreamURL("   \n\t "), .empty)

        if case .invalid(let reason) = ParcelAudioStreamPolicy.validateStreamURL("file:///tmp/audio.mp3") {
            XCTAssertTrue(reason.contains("HTTP"))
        } else {
            XCTFail("Expected file:// URL to be rejected")
        }

        if case .invalid(let reason) = ParcelAudioStreamPolicy.validateStreamURL("secondlife://Ahern/128/128/25") {
            XCTAssertTrue(reason.contains("HTTP"))
        } else {
            XCTFail("Expected secondlife:// URL to be rejected")
        }

        if case .invalid(let reason) = ParcelAudioStreamPolicy.validateStreamURL("http:///no-host") {
            XCTAssertTrue(reason.lowercased().contains("host"))
        } else {
            XCTFail("Expected hostless URL to be rejected")
        }

        if case .invalid = ParcelAudioStreamPolicy.validateStreamURL("not a url at all") {
            // Expected
        } else {
            XCTFail("Expected malformed URL to be rejected")
        }
    }

    // MARK: - Volume Math & Settings Persistence

    func testEffectiveVolumeCombinesMasterParcelVolumeAndMediaScale() {
        let settings = SoundAudioSettings(
            mainMuted: false,
            mainVolume: 0.8,
            voiceVolume: 1.0,
            parcelStreamVolume: 0.5,
            earsAtCamera: true,
            parcelStreamEnabled: true
        )

        XCTAssertEqual(
            ParcelAudioStreamPolicy.effectiveVolume(settings: settings, mediaState: .gained),
            0.4,
            accuracy: 0.0001
        )
        XCTAssertEqual(
            ParcelAudioStreamPolicy.effectiveVolume(settings: settings, mediaState: .ducked),
            0.08,
            accuracy: 0.0001
        )
        XCTAssertEqual(
            ParcelAudioStreamPolicy.effectiveVolume(settings: settings, mediaState: .paused),
            0.0,
            accuracy: 0.0001
        )

        var muted = settings
        muted.mainMuted = true
        XCTAssertEqual(muted.effectiveParcelStreamVolume(mediaState: .gained), 0.0, accuracy: 0.0001)

        var disabled = settings
        disabled.parcelStreamEnabled = false
        XCTAssertEqual(disabled.effectiveParcelStreamVolume(mediaState: .gained), 0.0, accuracy: 0.0001)

        let nonFinite = SoundAudioSettings(
            mainMuted: false,
            mainVolume: .nan,
            voiceVolume: 1.0,
            parcelStreamVolume: .infinity,
            earsAtCamera: true,
            parcelStreamEnabled: true
        )
        XCTAssertEqual(nonFinite.effectiveParcelStreamVolume(mediaState: .gained), 0.7, accuracy: 0.0001)
    }

    func testParcelStreamEnabledPersistsInSoundAudioSettingsStore() {
        let suiteName = "linkpoint.parcel.stream.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        XCTAssertTrue(SoundAudioSettingsStore.load(defaults: defaults).parcelStreamEnabled)

        var updated = SoundAudioSettings.default
        updated.parcelStreamEnabled = false
        updated.parcelStreamVolume = 0.35
        SoundAudioSettingsStore.save(updated, defaults: defaults)

        let loaded = SoundAudioSettingsStore.load(defaults: defaults)
        XCTAssertFalse(loaded.parcelStreamEnabled)
        XCTAssertEqual(loaded.parcelStreamVolume, 0.35, accuracy: 0.0001)
    }

    // MARK: - State Machine Transitions & AudioFocusArbiter Integration

    func testEnteringClubParcelStartsPlaybackAndClearingURLStopsCleanly() {
        var machine = ParcelAudioStreamStateMachine(settings: .default)
        let streamURL = URL(string: "http://club.example:8000/dj")!

        let startCommands = machine.updateParcelStream(rawURL: streamURL.absoluteString)
        XCTAssertEqual(
            startCommands,
            [
                .setMediaFocusWanted(true),
                .setVolume(0.7),
                .loadAndPlay(streamURL),
            ]
        )
        XCTAssertEqual(machine.state, .loading)

        // Same URL metadata refresh must not restart playback.
        XCTAssertEqual(machine.updateParcelStream(rawURL: "  http://club.example:8000/dj  "), [])

        machine.handlePlayerPlaybackEvent(.playing, generation: machine.generation)
        XCTAssertEqual(machine.state, .playing)
        XCTAssertEqual(machine.snapshot.statusLabel, "Playing")
        XCTAssertTrue(machine.snapshot.canPause)
        XCTAssertFalse(machine.snapshot.canPlay)

        let stopCommands = machine.updateParcelStream(rawURL: nil)
        XCTAssertEqual(stopCommands, [.stopAndClearItem, .setMediaFocusWanted(false)])
        XCTAssertEqual(machine.state, .idle)
        XCTAssertEqual(machine.snapshot.statusLabel, "No parcel stream")
    }

    func testVoiceDuckingAndRestorationWithAudioFocusArbiter() {
        var arbiter = AudioFocusArbiter()
        var machine = ParcelAudioStreamStateMachine(
            settings: SoundAudioSettings(
                mainMuted: false,
                mainVolume: 1.0,
                voiceVolume: 1.0,
                parcelStreamVolume: 0.5,
                earsAtCamera: true,
                parcelStreamEnabled: true
            )
        )

        // 1. Enter club parcel -> media focus gained at 1.0 scale (volume 0.5).
        _ = machine.updateParcelStream(rawURL: "https://club.example/live.mp3")
        let mediaActions = arbiter.setMediaWanted(true)
        XCTAssertEqual(mediaActions, [.activateMediaSession, .restoreParcelStreams])
        machine.handlePlayerPlaybackEvent(.playing, generation: machine.generation)
        XCTAssertEqual(machine.snapshot.effectiveVolume, 0.5, accuracy: 0.0001)

        // 2. Join WebRTC voice -> arbiter ducks parcel streams to 0.2 (volume 0.1).
        let voiceActions = arbiter.requestVoice(owner: "webrtc.voice")
        XCTAssertEqual(voiceActions, [.activateVoiceSession, .duckParcelStreams])
        XCTAssertEqual(arbiter.mediaState, .ducked)
        let duckCommands = machine.applyFocusState(
            mediaState: arbiter.mediaState,
            suspension: arbiter.suspension
        )
        XCTAssertEqual(duckCommands, [.setVolume(0.1)])
        XCTAssertTrue(machine.snapshot.isDucked)
        XCTAssertEqual(machine.snapshot.statusLabel, "Playing (ducked)")

        // 3. End WebRTC voice -> arbiter restores media session & volume 0.5.
        let endVoiceActions = arbiter.endVoice(owner: "webrtc.voice", externalLoss: false)
        XCTAssertEqual(endVoiceActions, [.activateMediaSession, .restoreParcelStreams])
        XCTAssertEqual(arbiter.mediaState, .gained)
        let restoreCommands = machine.applyFocusState(
            mediaState: arbiter.mediaState,
            suspension: arbiter.suspension
        )
        XCTAssertEqual(restoreCommands, [.setVolume(0.5)])
        XCTAssertFalse(machine.snapshot.isDucked)
        XCTAssertEqual(machine.snapshot.statusLabel, "Playing")

        // 4. Leave parcel -> both voice and media inactive -> deactivateNotifyOthers.
        _ = machine.updateParcelStream(rawURL: nil)
        XCTAssertEqual(arbiter.setMediaWanted(false), [.deactivateNotifyOthers])
    }

    func testInterruptionAndRouteLossPauseUntilExplicitRecoveryOnPlayTap() {
        var arbiter = AudioFocusArbiter()
        var machine = ParcelAudioStreamStateMachine(settings: .default)

        _ = machine.updateParcelStream(rawURL: "http://radio.example:8000/stream")
        _ = arbiter.setMediaWanted(true)
        machine.handlePlayerPlaybackEvent(.playing, generation: machine.generation)

        // Interruption began -> pause playback.
        XCTAssertEqual(arbiter.interruptionBegan(), [.pauseParcelStreams])
        XCTAssertEqual(
            machine.applyFocusState(mediaState: arbiter.mediaState, suspension: arbiter.suspension),
            [.pausePlayback, .setVolume(0.0)]
        )
        XCTAssertEqual(machine.state, .paused)

        // Interruption ended without shouldResume -> stays paused until explicit recovery.
        XCTAssertEqual(arbiter.interruptionEnded(shouldResume: false), [])
        XCTAssertEqual(arbiter.suspension, .interruptionNeedsRecovery)
        _ = machine.applyFocusState(mediaState: arbiter.mediaState, suspension: arbiter.suspension)
        XCTAssertEqual(machine.state, .paused)
        XCTAssertTrue(machine.snapshot.isSuspendedByFocusLoss)

        // User taps Play -> invokes explicitRecovery() and resumes.
        let playCommands = machine.play()
        XCTAssertTrue(playCommands.contains(.requestExplicitFocusRecovery))
        XCTAssertEqual(arbiter.explicitRecovery(), [.activateMediaSession, .restoreParcelStreams])
        XCTAssertEqual(arbiter.mediaState, .gained)

        // Headset unplugged -> pauses; plugging back in never auto-resumes.
        XCTAssertEqual(arbiter.routeOldDeviceUnavailable(), [.pauseParcelStreams])
        XCTAssertEqual(
            machine.applyFocusState(mediaState: arbiter.mediaState, suspension: arbiter.suspension),
            [.pausePlayback, .setVolume(0.0)]
        )
        XCTAssertEqual(machine.snapshot.statusLabel, "Paused (audio output disconnected)")
        XCTAssertEqual(arbiter.routeNewDeviceAvailable(), [])
        XCTAssertEqual(arbiter.mediaState, .paused)

        // Explicit Play triggers recovery again.
        let routeRecoverCommands = machine.play()
        XCTAssertTrue(routeRecoverCommands.contains(.requestExplicitFocusRecovery))
        XCTAssertEqual(arbiter.explicitRecovery(), [.activateMediaSession, .restoreParcelStreams])
    }

    func testStalePlayerCallbackGenerationIsDropped() {
        var machine = ParcelAudioStreamStateMachine(settings: .default)
        _ = machine.updateParcelStream(rawURL: "http://first.example:8000/a")
        let staleGeneration = machine.generation

        _ = machine.updateParcelStream(rawURL: "http://second.example:8000/b")
        XCTAssertFalse(machine.acceptsCallback(generation: staleGeneration))
        XCTAssertTrue(machine.acceptsCallback(generation: machine.generation))

        // Stale failure from first URL must not fail the second URL.
        machine.handlePlayerPlaybackEvent(.failed("Old stream timed out"), generation: staleGeneration)
        XCTAssertEqual(machine.state, .loading)
        XCTAssertNil(machine.snapshot.errorMessage)
    }

    func testInvalidStreamSurfacesErrorWithoutCrashing() {
        var machine = ParcelAudioStreamStateMachine(settings: .default)
        let commands = machine.updateParcelStream(rawURL: "ftp://unsupported.example/music.mp3")
        XCTAssertEqual(commands, [.stopAndClearItem, .setMediaFocusWanted(false)])
        XCTAssertNotNil(machine.snapshot.errorMessage)
        XCTAssertEqual(machine.snapshot.statusLabel, "Unavailable")
    }

    // MARK: - Static Manifest & Wiring Audit

    private static var repositoryRootDirectory: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private func readRepoFile(_ relativePath: String) throws -> String {
        let url = Self.repositoryRootDirectory.appendingPathComponent(relativePath)
        return try String(contentsOf: url, encoding: .utf8)
    }

    func testManifestsInfoPlistAndViewsAreWired() throws {
        let packageSwift = try readRepoFile("Package.swift")
        XCTAssertTrue(packageSwift.contains("\"ParcelAudioStreamPlayer.swift\""))
        XCTAssertFalse(packageSwift.contains("\"ParcelAudioStreamPolicy.swift\""))

        let infoPlist = try readRepoFile("Linkpoint/Info.plist")
        XCTAssertTrue(infoPlist.contains("<key>NSAllowsArbitraryLoadsForMedia</key>"))
        XCTAssertFalse(infoPlist.contains("<key>NSAllowsArbitraryLoads</key>"))

        let soundSettingsView = try readRepoFile("Linkpoint/SoundSettingsView.swift")
        XCTAssertFalse(soundSettingsView.contains("sound_settings_parcel_stream_unavailable"))
        XCTAssertTrue(soundSettingsView.contains("sound_settings_parcel_stream_toggle"))
        XCTAssertTrue(soundSettingsView.contains("sound_settings_parcel_stream_volume"))
        XCTAssertTrue(soundSettingsView.contains("sound_settings_parcel_stream_status"))
        XCTAssertTrue(soundSettingsView.contains("setParcelStreamVolume"))

        let parcelInfoView = try readRepoFile("Linkpoint/ParcelInfoView.swift")
        XCTAssertTrue(parcelInfoView.contains("parcel_audio_stream_toggle_button"))
        XCTAssertTrue(parcelInfoView.contains("infoRow(\"Parcel Media\", value: mediaUrl)"))

        let pbxproj = try readRepoFile("Linkpoint/Linkpoint.xcodeproj/project.pbxproj")
        XCTAssertTrue(pbxproj.contains("ParcelAudioStreamPolicy.swift in Sources"))
        XCTAssertTrue(pbxproj.contains("ParcelAudioStreamPlayer.swift in Sources"))
        XCTAssertTrue(pbxproj.contains("ParcelAudioStreamPolicyTests.swift in Sources"))
    }
}
