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
        XCTAssertTrue(viewportHost.contains("cockpit.poserAvailable = true"))
        XCTAssertFalse(viewportHost.contains("cockpit.poserAvailable = false"))
        XCTAssertTrue(viewportHost.contains("cameraDirectorStore.resolvedCinematicLook"))
        XCTAssertTrue(viewportHost.contains("cameraDirectorStore.studioLightState"))

        let dockedSession = try readRepoFile("Linkpoint/DockedSessionWindow.swift")
        XCTAssertTrue(dockedSession.contains("\"poser\", \"photo_tools\""))

        XCTAssertTrue(dockedPanels.contains("photo_tools_dof_toggle"))
        XCTAssertTrue(dockedPanels.contains("photo_tools_dof_focus_slider"))
        XCTAssertTrue(dockedPanels.contains("photo_tools_dof_fstop_slider"))
        XCTAssertTrue(dockedPanels.contains("photo_tools_studio_light_toggle"))
        XCTAssertTrue(dockedPanels.contains("photo_tools_studio_light_intensity_slider"))
        XCTAssertTrue(dockedPanels.contains("photo_tools_studio_light_temperature_slider"))

        let snapshotSheet = try readRepoFile("Linkpoint/SnapshotPreviewSheetView.swift")
        XCTAssertTrue(snapshotSheet.contains("snapshot_quick_look_toggle"))
        XCTAssertTrue(snapshotSheet.contains("snapshot_dof_toggle"))
        XCTAssertTrue(snapshotSheet.contains("snapshot_dof_focus_slider"))
        XCTAssertTrue(snapshotSheet.contains("snapshot_dof_fstop_slider"))
        XCTAssertTrue(snapshotSheet.contains("snapshot_studio_light_toggle"))

        let xcstrings = try readRepoFile("Linkpoint/Localizable.xcstrings")
        XCTAssertTrue(xcstrings.contains("Only grid-level EEP environment writes are pending in this build."))
        XCTAssertFalse(xcstrings.contains("Depth-of-field sliders and grid-level EEP environment writes are pending in this build."))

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

    // MARK: - Phototools Depth of Field & Thermal Gating

    @MainActor
    func testCinematicLookDepthOfFieldClampingAndThermalGating() {
        let store = CameraDirectorStore()
        var look = CinematicLookState()
        look.depthOfFieldEnabled = true
        look.focusDistanceMeters = 0.1
        look.fStop = 24.0
        store.updateCinematicLook(look)

        XCTAssertTrue(store.resolvedCinematicLook.depthOfFieldEnabled)
        XCTAssertEqual(store.resolvedCinematicLook.focusDistanceMeters, 0.5, accuracy: 0.0001)
        XCTAssertEqual(store.resolvedCinematicLook.fStop, 16.0, accuracy: 0.0001)

        let normalThermal = store.resolvedCinematicLook.applyingThermalPolicy(
            tier: .normal,
            batterySaverEnabled: false
        )
        XCTAssertTrue(normalThermal.effectiveDepthOfFieldEnabled)
        XCTAssertFalse(normalThermal.depthOfFieldThermalCapped)

        let throttledThermal = store.resolvedCinematicLook.applyingThermalPolicy(
            tier: .throttled,
            batterySaverEnabled: false
        )
        XCTAssertFalse(throttledThermal.effectiveDepthOfFieldEnabled)
        XCTAssertTrue(throttledThermal.depthOfFieldThermalCapped)

        let engine = BaseWorldRenderEngine(backend: .metal)
        engine.thermalTierOverride = .normal
        engine.batterySaverOverride = false
        engine.updateCinematicLook(store.resolvedCinematicLook)
        XCTAssertTrue(engine.effectiveDepthOfFieldEnabled)
        XCTAssertFalse(engine.isDepthOfFieldThermalCapped)

        engine.thermalTierOverride = .preThrottle
        engine.recomputeEffectiveDepthOfField()
        XCTAssertFalse(engine.effectiveDepthOfFieldEnabled)
        XCTAssertTrue(engine.isDepthOfFieldThermalCapped)
    }

    // MARK: - Client-Only Studio Light Merging & Budget Cap

    @MainActor
    func testStudioLightResolutionAndPunctualLightBudgetCap() {
        let store = CameraDirectorStore()
        var studio = StudioLightState()
        studio.enabled = true
        studio.intensity = 2.0
        studio.colorTemperatureKelvin = 3200
        studio.placement = .avatarKey
        store.updateStudioLight(studio)
        XCTAssertEqual(store.studioLightState, studio)

        let warmRgb = StudioLightState.kelvinToLinearRGB(3200)
        let coolRgb = StudioLightState.kelvinToLinearRGB(7500)
        XCTAssertGreaterThan(warmRgb.r, warmRgb.b)
        XCTAssertGreaterThan(coolRgb.b, warmRgb.b)

        let pose = WorldEngineCameraPose(
            eye: SIMD3<Float>(128, 124, 24),
            center: SIMD3<Float>(128, 128, 23.65),
            up: SIMD3<Float>(0, 0, 1),
            fovDegrees: 60
        )
        let avatarSpec = studio.resolveLightSpec(
            avatarPosition: SIMD3<Float>(128, 128, 22),
            avatarYaw: 0,
            cameraPose: pose
        )
        XCTAssertNotNil(avatarSpec)
        XCTAssertEqual(avatarSpec?.localId, StudioLightState.studioLightLocalId)

        var camStudio = studio
        camStudio.placement = .cameraKey
        let camSpec = camStudio.resolveLightSpec(
            avatarPosition: SIMD3<Float>(128, 128, 22),
            avatarYaw: 0,
            cameraPose: pose
        )
        XCTAssertNotNil(camSpec)
        XCTAssertNotEqual(avatarSpec?.position, camSpec?.position)

        // Respect localLightCountDefault (256) without starving world lights
        let worldLights: [FilamentLightSpec] = (1 ... localLightCountDefault).map { index in
            FilamentLightSpec(
                localId: Int64(index),
                isSpot: false,
                position: [Double(index), 0, 22],
                direction: nil,
                colorR: 1,
                colorG: 1,
                colorB: 1,
                colorA: 1,
                intensityCandela: 100,
                falloff: 10,
                lightFalloff: 0.5,
                radius: 5,
                spotInner: 0,
                spotOuter: 0,
                projectionTexture: nil
            )
        }
        let merged = StudioLightState.mergePunctualLights(
            worldLights: worldLights,
            studioLight: avatarSpec,
            maxCount: localLightCountDefault
        )
        XCTAssertEqual(merged.count, localLightCountDefault)
        XCTAssertEqual(merged.last?.localId, StudioLightState.studioLightLocalId)
        XCTAssertEqual(merged.first?.localId, 1)

        let engine = BaseWorldRenderEngine(backend: .metal)
        engine.updateStudioLight(studio)
        let engineLights = engine.effectivePunctualLights(worldLights: Array(worldLights.prefix(3)))
        XCTAssertEqual(engineLights.count, 4)
        XCTAssertTrue(engineLights.contains(where: { $0.localId == StudioLightState.studioLightLocalId }))
    }

    @MainActor
    func testLiveFovOverrideClampingPresetFallbackAndReset() {
        XCTAssertEqual(CameraDirectorStore.clampLiveFovDegrees(10.0), 25.0, accuracy: 1e-5)
        XCTAssertEqual(CameraDirectorStore.clampLiveFovDegrees(150.0), 110.0, accuracy: 1e-5)
        XCTAssertEqual(CameraDirectorStore.clampLiveFovDegrees(.nan), 60.0, accuracy: 1e-5)
        XCTAssertEqual(CameraDirectorStore.clampLiveFovDegrees(.infinity), 60.0, accuracy: 1e-5)
        XCTAssertEqual(CameraDirectorStore.clampLiveFovDegrees(-.infinity), 60.0, accuracy: 1e-5)

        let store = CameraDirectorStore()
        XCTAssertNil(store.liveFovOverrideDegrees)
        XCTAssertEqual(store.activePresetFovDegrees, 60.0, accuracy: 1e-3)
        XCTAssertEqual(store.effectiveLiveFovDegrees, 60.0, accuracy: 1e-3)

        // Apply a custom preset with a 45-degree FoV and verify fallback tracks it.
        let portraitPreset = CameraPresetValue(
            name: "Portrait",
            cameraOffset: CameraVec3(x: -2.0, y: 0.0, z: 0.5),
            focusOffset: .zero,
            fovRadians: 45.0 * (.pi / 180.0)
        )
        store.applyCoreCameraPresetSettings(
            CameraPresetSettingsValue(activeName: "Portrait", customs: [portraitPreset])
        )
        XCTAssertEqual(store.activePresetFovDegrees, 45.0, accuracy: 1e-3)
        XCTAssertEqual(store.effectiveLiveFovDegrees, 45.0, accuracy: 1e-3)

        // Live scrub overrides FoV without mutating saved preset settings.
        store.setLiveFovDegrees(32.5)
        XCTAssertEqual(store.liveFovOverrideDegrees ?? 0, 32.5, accuracy: 1e-5)
        XCTAssertEqual(store.effectiveLiveFovDegrees, 32.5, accuracy: 1e-5)
        XCTAssertEqual(store.cameraPresetSettings.activePreset().fovRadians, portraitPreset.fovRadians, accuracy: 1e-5)

        // Bounds are clamped to WorldRenderEngine projection limits [25, 110].
        store.setLiveFovDegrees(12.0)
        XCTAssertEqual(store.effectiveLiveFovDegrees, 25.0, accuracy: 1e-5)
        store.setLiveFovDegrees(140.0)
        XCTAssertEqual(store.effectiveLiveFovDegrees, 110.0, accuracy: 1e-5)

        let engine = BaseWorldRenderEngine(backend: .metal)
        engine.fovDegrees = store.effectiveLiveFovDegrees
        XCTAssertEqual(engine.cameraPose.fovDegrees, 110.0, accuracy: 1e-5)

        // Reset restores active preset FoV.
        store.resetLiveFovDegrees()
        XCTAssertNil(store.liveFovOverrideDegrees)
        XCTAssertEqual(store.effectiveLiveFovDegrees, 45.0, accuracy: 1e-3)

        // Logout clears any live session override.
        store.setLiveFovDegrees(85.0)
        store.resetForLogout()
        XCTAssertNil(store.liveFovOverrideDegrees)
    }

    @MainActor
    func testExposureAndToneMapperLiveResolutionAndReset() {
        let store = CameraDirectorStore()
        XCTAssertEqual(store.cinematicLookState, CinematicLookState())
        XCTAssertFalse(store.resolvedCinematicLook.gradeActive)
        XCTAssertFalse(store.resolvedCinematicLook.isActive)

        var look = store.cinematicLookState
        look.exposure = 1.25
        look.toneMapper = .filmic
        store.updateCinematicLook(look)
        XCTAssertEqual(store.resolvedCinematicLook.exposure, 1.25, accuracy: 1e-6)
        XCTAssertEqual(store.resolvedCinematicLook.toneMapper, .filmic)
        XCTAssertTrue(store.resolvedCinematicLook.gradeActive)
        XCTAssertTrue(store.resolvedCinematicLook.isActive)

        // Exposure clamps to [-2.5, 2.5] EV and non-finite inputs fall back to 0 EV.
        look.exposure = 4.0
        store.updateCinematicLook(look)
        XCTAssertEqual(store.resolvedCinematicLook.exposure, 2.5, accuracy: 1e-6)

        look.exposure = -5.0
        store.updateCinematicLook(look)
        XCTAssertEqual(store.resolvedCinematicLook.exposure, -2.5, accuracy: 1e-6)

        look.exposure = .nan
        store.updateCinematicLook(look)
        XCTAssertEqual(store.resolvedCinematicLook.exposure, 0.0, accuracy: 1e-6)

        // Reset restores neutral CinematicLookState.
        store.resetCinematicLook()
        XCTAssertEqual(store.cinematicLookState, CinematicLookState())
        XCTAssertEqual(store.resolvedCinematicLook.exposure, 0.0, accuracy: 1e-6)
        XCTAssertEqual(store.resolvedCinematicLook.toneMapper, .neutral)
        XCTAssertFalse(store.resolvedCinematicLook.gradeActive)
        XCTAssertFalse(store.resolvedCinematicLook.isActive)
    }

    @MainActor
    func testLocalSunPreviewSeedingPrecedenceAndRevert() {
        let store = RenderingSettingsStore()
        let baseline = store.resolvedEepSkyState
        XCTAssertNil(store.eepLocalPreview)
        XCTAssertEqual(store.quickPrefsSkyPreset, .region)
        XCTAssertEqual(baseline.sunAzimuthDegrees, 20.0, accuracy: 1e-4)
        XCTAssertEqual(baseline.sunElevationDegrees, 58.0, accuracy: 1e-4)

        // Seed from a non-region QuickSkyPreset and verify sun scrub preserves preset colors
        // while overriding only the scrubbed sun angle via local preview.
        store.applyQuickSkyPreset(.sunset)
        let sunsetResolved = store.resolvedEepSkyState
        store.updateLocalSunPreview(azimuthDegrees: 245.0)
        XCTAssertNotNil(store.eepLocalPreview)
        let afterAzimuth = store.resolvedEepSkyState
        XCTAssertEqual(afterAzimuth.sunAzimuthDegrees, 245.0, accuracy: 1e-4)
        XCTAssertEqual(afterAzimuth.sunElevationDegrees, sunsetResolved.sunElevationDegrees, accuracy: 1e-4)
        XCTAssertEqual(afterAzimuth.sunColor.x, sunsetResolved.sunColor.x, accuracy: 1e-3)
        XCTAssertEqual(afterAzimuth.horizonColor.x, sunsetResolved.horizonColor.x, accuracy: 1e-3)

        // Subsequent elevation scrub preserves previously scrubbed azimuth and clamps bounds.
        store.updateLocalSunPreview(elevationDegrees: 120.0)
        let afterHighEl = store.resolvedEepSkyState
        XCTAssertEqual(afterHighEl.sunAzimuthDegrees, 245.0, accuracy: 1e-4)
        XCTAssertEqual(afterHighEl.sunElevationDegrees, EepRanges.sunElevation.upperBound, accuracy: 1e-4)

        store.updateLocalSunPreview(azimuthDegrees: -30.0, elevationDegrees: -90.0)
        let afterLowBounds = store.resolvedEepSkyState
        XCTAssertEqual(afterLowBounds.sunAzimuthDegrees, EepRanges.sunAzimuth.lowerBound, accuracy: 1e-4)
        XCTAssertEqual(afterLowBounds.sunElevationDegrees, EepRanges.sunElevation.lowerBound, accuracy: 1e-4)

        // EepSkyResolver precedence: local preview > quick sky preset > region baseline.
        let resolvedViaResolver = EepSkyResolver.resolve(
            skyPreset: .midday,
            eepPreview: store.eepLocalPreview,
            waterSettings: store.waterFogSettings
        )
        XCTAssertEqual(resolvedViaResolver.sunAzimuthDegrees, EepRanges.sunAzimuth.lowerBound, accuracy: 1e-4)
        XCTAssertEqual(resolvedViaResolver.sunElevationDegrees, EepRanges.sunElevation.lowerBound, accuracy: 1e-4)

        // Reverting restores region baseline sky.
        store.applyQuickSkyPreset(.region)
        XCTAssertNil(store.eepLocalPreview)
        XCTAssertEqual(store.quickPrefsSkyPreset, .region)
        let reverted = store.resolvedEepSkyState
        XCTAssertEqual(reverted.sunAzimuthDegrees, baseline.sunAzimuthDegrees, accuracy: 1e-4)
        XCTAssertEqual(reverted.sunElevationDegrees, baseline.sunElevationDegrees, accuracy: 1e-4)
    }
}
