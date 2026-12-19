// Unit tests for native AVAudioEnvironmentNode spatial audio engine wiring,
// background audio suspension & foreground resume transitions, macOS media
// observer parity, SoundAudioSettings channel clamping/persistence, and
// VoiceStore spatial/channel mutators.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

private final class BackgroundSuspendMockBackend: AudioSessionFocusBackend {
    var events: [String] = []

    func activateVoiceSession(managedByCallKit: Bool) -> Bool {
        events.append("activateVoice(callKit:\(managedByCallKit))")
        return true
    }

    func activateMediaSession() -> Bool {
        events.append("activateMedia")
        return true
    }

    func deactivateSessionNotifyOthers() {
        events.append("deactivateNotifyOthers")
    }
}

final class SpatialAudioAndBackgroundSuspendTests: XCTestCase {
    // MARK: - Background Suspend & Foreground Resume Transitions

    func testBackgroundWithoutVoicePausesParcelMediaAndDeactivatesSession() {
        let backend = BackgroundSuspendMockBackend()
        let coordinator = AudioFocusCoordinatorCore(backend: backend)
        var mediaUpdates: [(MediaAudioState, AudioSuspensionReason)] = []
        coordinator.onMediaAudioStateChanged = { state, reason in
            mediaUpdates.append((state, reason))
        }

        coordinator.setMediaWanted(true)
        XCTAssertEqual(coordinator.mediaState, .gained)
        XCTAssertEqual(backend.events, ["activateMedia"])

        // Enter background without an active voice call -> pause parcel media & deactivate session
        let bgActions = coordinator.enterBackground(hasAudioBackgroundMode: false)
        XCTAssertEqual(bgActions, [.pauseParcelStreams, .deactivateNotifyOthers])
        XCTAssertEqual(coordinator.mediaState, .paused)
        XCTAssertEqual(coordinator.suspension, .backgrounded)
        XCTAssertEqual(mediaUpdates.last?.0, .paused)
        XCTAssertEqual(mediaUpdates.last?.1, .backgrounded)
        XCTAssertEqual(backend.events.last, "deactivateNotifyOthers")

        // Return to foreground -> clear background suspension & resume parcel media
        let fgActions = coordinator.returnToForeground()
        XCTAssertEqual(fgActions, [.activateMediaSession, .restoreParcelStreams])
        XCTAssertEqual(coordinator.mediaState, .gained)
        XCTAssertEqual(coordinator.suspension, .none)
        XCTAssertEqual(mediaUpdates.last?.0, .gained)
        XCTAssertEqual(mediaUpdates.last?.1, .some(.none))
        XCTAssertEqual(backend.events.last, "activateMedia")
    }

    func testBackgroundDuringActiveVoiceKeepsVoiceAliveAndSuspendsParcelMedia() {
        let backend = BackgroundSuspendMockBackend()
        let coordinator = AudioFocusCoordinatorCore(backend: backend)

        coordinator.setMediaWanted(true)
        coordinator.requestVoice(managedByCallKit: false)
        XCTAssertTrue(coordinator.voiceActive)
        XCTAssertEqual(coordinator.mediaState, .ducked)
        backend.events.removeAll()

        // Active voice call holds UIBackgroundModes audio: keep voice alive, pause parcel music
        let bgActions = coordinator.enterBackground(hasAudioBackgroundMode: true)
        XCTAssertEqual(bgActions, [.pauseParcelStreams])
        XCTAssertTrue(coordinator.voiceActive)
        XCTAssertFalse(coordinator.voiceSuspended)
        XCTAssertEqual(coordinator.mediaState, .paused)
        XCTAssertTrue(backend.events.isEmpty)

        // Returning to foreground restores parcel music ducked under the active voice call
        let fgActions = coordinator.returnToForeground()
        XCTAssertEqual(fgActions, [.duckParcelStreams])
        XCTAssertEqual(coordinator.mediaState, .ducked)
    }

    func testBackgroundWithoutAudioBackgroundModeSuspendsVoiceAndDeactivates() {
        let backend = BackgroundSuspendMockBackend()
        let coordinator = AudioFocusCoordinatorCore(backend: backend)

        coordinator.setMediaWanted(true)
        coordinator.requestVoice(managedByCallKit: false)
        backend.events.removeAll()

        let bgActions = coordinator.enterBackground(hasAudioBackgroundMode: false)
        XCTAssertEqual(bgActions, [.suspendMicrophone, .pauseParcelStreams, .deactivateNotifyOthers])
        XCTAssertTrue(coordinator.voiceSuspended)
        XCTAssertEqual(coordinator.suspension, .backgrounded)
        XCTAssertEqual(backend.events, ["deactivateNotifyOthers"])

        let fgActions = coordinator.returnToForeground()
        XCTAssertEqual(fgActions, [.activateVoiceSession, .resumeMicrophone, .duckParcelStreams])
        XCTAssertFalse(coordinator.voiceSuspended)
        XCTAssertEqual(coordinator.mediaState, .ducked)
    }

    func testForegroundDoesNotClearExternalInterruption() {
        let backend = BackgroundSuspendMockBackend()
        let coordinator = AudioFocusCoordinatorCore(backend: backend)

        coordinator.setMediaWanted(true)
        coordinator.interruptionBegan()
        XCTAssertEqual(coordinator.suspension, .interruption)

        // Backgrounding while externally interrupted preserves the external interruption
        _ = coordinator.enterBackground(hasAudioBackgroundMode: false)
        XCTAssertEqual(coordinator.suspension, .interruption)

        // Returning to foreground must NOT resume while external interruption holds
        let fgActions = coordinator.returnToForeground()
        XCTAssertTrue(fgActions.isEmpty)
        XCTAssertEqual(coordinator.mediaState, .paused)
        XCTAssertEqual(coordinator.suspension, .interruption)
    }

    func testBackgroundedParcelPlaybackStatusLabels() {
        XCTAssertEqual(
            ParcelAudioPlaybackState.pausedByFocus(.backgrounded).statusLabel,
            "Paused (Background)"
        )
        let modelState = ParcelAudioState(
            streamURL: "https://stream.example.com/live.mp3",
            status: .suspended(.backgrounded),
            mediaAudioState: .paused,
            suspensionReason: .backgrounded,
            effectiveVolume: 0.0,
            userRequestedPlayback: true
        )
        XCTAssertFalse(modelState.needsRecovery)
        XCTAssertEqual(modelState.statusLabel, "Paused (Background)")
    }

    // MARK: - SoundAudioSettings Clamping, Effective Gains & Persistence

    func testSoundAudioSettingsChannelClampingAndPersistence() {
        let suiteName = "SpatialAudioAndBackgroundSuspendTests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            XCTFail("Failed to create isolated UserDefaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let defaultsLoaded = SoundAudioSettingsStore.load(defaults: defaults)
        XCTAssertTrue(defaultsLoaded.headTrackedSpatialAudio)
        XCTAssertEqual(defaultsLoaded.ambientVolume, 0.7, accuracy: 1e-6)
        XCTAssertEqual(defaultsLoaded.uiVolume, 0.7, accuracy: 1e-6)
        XCTAssertEqual(defaultsLoaded.effectsVolume, 0.8, accuracy: 1e-6)

        let extreme = SoundAudioSettings(
            mainMuted: false,
            mainVolume: 0.5,
            voiceVolume: 1.0,
            parcelStreamVolume: 0.7,
            earsAtCamera: true,
            headTrackedSpatialAudio: false,
            ambientVolume: 1.5,
            uiVolume: -0.4,
            effectsVolume: .nan
        )
        let clamped = extreme.clamped()
        XCTAssertFalse(clamped.headTrackedSpatialAudio)
        XCTAssertEqual(clamped.ambientVolume, 1.0, accuracy: 1e-6)
        XCTAssertEqual(clamped.uiVolume, 0.0, accuracy: 1e-6)
        XCTAssertEqual(clamped.effectsVolume, SoundAudioSettings.default.effectsVolume, accuracy: 1e-6)

        XCTAssertEqual(clamped.effectiveAmbientGain, 0.5, accuracy: 1e-6)
        XCTAssertEqual(clamped.effectiveUiGain, 0.0, accuracy: 1e-6)
        XCTAssertEqual(clamped.effectiveEffectsGain, 0.4, accuracy: 1e-6)

        SoundAudioSettingsStore.save(extreme, defaults: defaults)
        XCTAssertEqual(
            defaults.object(forKey: HeadTrackedSpatialAudioPolicy.preferenceKey) as? Bool,
            false
        )
        let reloaded = SoundAudioSettingsStore.load(defaults: defaults)
        XCTAssertEqual(reloaded, clamped)
    }

    func testEffectiveChannelGainsRespectMasterMuteAndUiToggle() {
        var settings = SoundAudioSettings.default
        settings.mainMuted = true
        settings.uiSoundsOn = true
        settings.uiVolume = 0.6
        settings.ambientVolume = 0.8
        settings.effectsVolume = 0.9

        // Master mute silences ambient and world effects, but keeps UI cues audible.
        XCTAssertEqual(settings.effectiveAmbientGain, 0.0, accuracy: 1e-6)
        XCTAssertEqual(settings.effectiveEffectsGain, 0.0, accuracy: 1e-6)
        XCTAssertEqual(settings.effectiveUiGain, 0.6, accuracy: 1e-6)

        settings.uiSoundsOn = false
        XCTAssertEqual(settings.effectiveUiGain, 0.0, accuracy: 1e-6)
    }

    // MARK: - VoiceStore Spatial & Channel Mutators

    @MainActor
    func testVoiceStoreForwardsSpatialAndChannelMutations() {
        let store = VoiceStore()
        var applied: [SoundAudioSettings] = []
        store.onApplySoundAudioSettings = { applied.append($0) }

        store.setHeadTrackedSpatialAudio(false)
        store.setAmbientVolume(0.35)
        store.setUiVolume(0.45)
        store.setEffectsVolume(0.65)

        XCTAssertFalse(store.soundAudioSettings.headTrackedSpatialAudio)
        XCTAssertEqual(store.soundAudioSettings.ambientVolume, 0.35, accuracy: 1e-6)
        XCTAssertEqual(store.soundAudioSettings.uiVolume, 0.45, accuracy: 1e-6)
        XCTAssertEqual(store.soundAudioSettings.effectsVolume, 0.65, accuracy: 1e-6)
        XCTAssertEqual(applied.count, 4)

        let activeStatus = HeadTrackedSpatialAudioPolicy.Status(
            osSupportsHeadTracking: true,
            headTrackerAvailable: true,
            motionAuthorized: true,
            routeIsHeadphones: true,
            userPreferenceEnabled: true,
            spatializerAvailable: true,
            systemSpatialEnabled: true
        )
        store.applySpatialAudioStatus(activeStatus)
        XCTAssertTrue(store.spatialAudioStatus.isActive)
        XCTAssertEqual(
            HeadTrackedSpatialAudioPolicy.routeChip(for: store.spatialAudioStatus),
            .spatializer51
        )
    }

    // MARK: - Spatial Voice Admission & Static Wiring Guardrails

    func testSpatialVoiceAdmissionCapsAtEightAndPreservesOverflowOnStereo() {
        let candidates = (1 ... 12).map { idx in
            HeadTrackedSpatialAudioPolicy.VoiceCandidate(
                channel: idx,
                attenuation: Float(idx) / 12.0
            )
        }
        let result = HeadTrackedSpatialAudioPolicy.admitSpatialVoices(candidates)
        XCTAssertEqual(result.spatial.count, 8)
        XCTAssertEqual(result.spatial, [12, 11, 10, 9, 8, 7, 6, 5])
        XCTAssertEqual(result.stereo, [4, 3, 2, 1])
    }

    private static var repositoryRootDirectory: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private func readRepoFile(_ relativePath: String) throws -> String {
        let url = Self.repositoryRootDirectory.appendingPathComponent(relativePath)
        return try String(contentsOf: url, encoding: .utf8)
    }

    func testInfoPlistManifestAndRuntimeWiringContracts() throws {
        let infoPlist = try readRepoFile("Linkpoint/Info.plist")
        XCTAssertTrue(infoPlist.contains("<key>NSMotionUsageDescription</key>"))
        XCTAssertTrue(infoPlist.contains("<key>UIBackgroundModes</key>"))
        XCTAssertTrue(infoPlist.contains("<string>audio</string>"))

        let coordinator = try readRepoFile("Linkpoint/AvAudioSessionCoordinator.swift")
        XCTAssertTrue(coordinator.contains("func handleSceneDidEnterBackground("))
        XCTAssertTrue(coordinator.contains("func handleSceneDidBecomeActive()"))
        XCTAssertTrue(coordinator.contains("installCoreAudioObserversLocked()"))
        XCTAssertTrue(coordinator.contains("NSWorkspace.willSleepNotification"))
        XCTAssertTrue(coordinator.contains("NSWorkspace.didWakeNotification"))

        let bridge = try readRepoFile("Linkpoint/SessionBridge.swift")
        XCTAssertTrue(bridge.contains("private lazy var inWorldAudioEngine = InWorldAudioEngine("))
        XCTAssertTrue(bridge.contains("inWorldAudioEngine.handleScenePhaseChanged(isForeground: false)"))
        XCTAssertTrue(bridge.contains("inWorldAudioEngine.handleScenePhaseChanged(isForeground: true)"))
        XCTAssertTrue(bridge.contains("parcelAudioPlayer.suspendForBackground()"))
        XCTAssertTrue(bridge.contains("parcelAudioPlayer.resumeFromBackground()"))
        XCTAssertTrue(bridge.contains("audioSessionCoordinator.handleSceneDidEnterBackground("))
        XCTAssertTrue(bridge.contains("audioSessionCoordinator.handleSceneDidBecomeActive()"))
        XCTAssertFalse(bridge.contains("InWorldSpatialAudioEngine"))
        XCTAssertFalse(bridge.contains("InWorldSoundCoordinator"))
        XCTAssertFalse(bridge.contains("WorldSoundEngine"))
        XCTAssertFalse(bridge.contains("ParcelAudioStreamCoordinator"))
        XCTAssertFalse(bridge.contains("startWorldSoundCollectors"))

        let settingsView = try readRepoFile("Linkpoint/SoundSettingsView.swift")
        XCTAssertTrue(settingsView.contains("HeadTrackedSpatialAudioPolicy.toggleIdentifier"))
        XCTAssertTrue(settingsView.contains("HeadTrackedSpatialAudioPolicy.routeChip"))
        XCTAssertTrue(settingsView.contains("HeadTrackedSpatialAudioPolicy.summary"))
        XCTAssertTrue(settingsView.contains(".linkpointPoliteStatus("))
        XCTAssertTrue(settingsView.contains("setAmbientVolume"))
        XCTAssertTrue(settingsView.contains("setEffectsVolume"))
        XCTAssertTrue(settingsView.contains("setUiVolume"))

        let packageManifest = try readRepoFile("Package.swift")
        XCTAssertTrue(packageManifest.contains("\"InWorldAudioEngine.swift\""))
        XCTAssertFalse(packageManifest.contains("\"InWorldSpatialAudioEngine.swift\""))
        XCTAssertFalse(packageManifest.contains("\"WorldSoundEngine.swift\""))

        let pbxproj = try readRepoFile("Linkpoint/Linkpoint.xcodeproj/project.pbxproj")
        XCTAssertTrue(pbxproj.contains("InWorldAudioEngine.swift in Sources"))
        XCTAssertFalse(pbxproj.contains("InWorldSpatialAudioEngine.swift in Sources"))
        XCTAssertFalse(pbxproj.contains("/* WorldSoundEngine.swift in Sources"))
        XCTAssertTrue(pbxproj.contains("SpatialAudioAndBackgroundSuspendTests.swift in Sources"))
    }
}
