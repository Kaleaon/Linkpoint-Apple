import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

@MainActor
final class ParcelAudioAndLiveGatewaysTests: XCTestCase {
    // MARK: - ParcelAudioPolicy & ParcelAudioState

    func testParcelAudioPolicySanitizesStreamURLs() {
        XCTAssertNil(ParcelAudioPolicy.sanitizedStreamURL(nil))
        XCTAssertNil(ParcelAudioPolicy.sanitizedStreamURL(""))
        XCTAssertNil(ParcelAudioPolicy.sanitizedStreamURL("   "))
        XCTAssertNil(ParcelAudioPolicy.sanitizedStreamURL("ftp://radio.example.org/stream"))
        XCTAssertNil(ParcelAudioPolicy.sanitizedStreamURL("javascript:alert(1)"))

        let http = ParcelAudioPolicy.sanitizedStreamURL("  http://stream.example.org:8000/live.mp3  ")
        XCTAssertEqual(http?.absoluteString, "http://stream.example.org:8000/live.mp3")

        let https = ParcelAudioPolicy.sanitizedStreamURL("https://radio.secondlife.example/chill")
        XCTAssertEqual(https?.absoluteString, "https://radio.secondlife.example/chill")
    }

    func testParcelAudioPolicyComputesEffectiveVolumeWithDuckingAndMute() {
        let settings = SoundAudioSettings(
            mainMuted: false,
            mainVolume: 0.8,
            voiceVolume: 1.0,
            parcelStreamVolume: 0.5,
            earsAtCamera: true,
            parcelStreamEnabled: true
        )
        XCTAssertEqual(
            ParcelAudioPolicy.effectiveVolume(settings: settings, mediaState: .gained),
            0.4,
            accuracy: 1e-5
        )
        XCTAssertEqual(
            settings.effectiveParcelStreamVolume(mediaState: .ducked),
            0.08,
            accuracy: 1e-5
        )
        XCTAssertEqual(
            settings.effectiveParcelStreamVolume(mediaState: .paused),
            0.0,
            accuracy: 1e-5
        )

        var muted = settings
        muted.mainMuted = true
        XCTAssertEqual(
            muted.effectiveParcelStreamVolume(mediaState: .gained),
            0.0,
            accuracy: 1e-5
        )
    }

    func testParcelAudioStateRecoveryAndStatusLabels() {
        let idle = ParcelAudioState.idle
        XCTAssertFalse(idle.hasStream)
        XCTAssertFalse(idle.isPlaying)
        XCTAssertFalse(idle.needsRecovery)

        let ducked = ParcelAudioState(
            streamURL: "https://radio.example.org/stream",
            status: .playing,
            mediaAudioState: .ducked,
            suspensionReason: .none,
            effectiveVolume: 0.14,
            userRequestedPlayback: true
        )
        XCTAssertTrue(ducked.hasStream)
        XCTAssertTrue(ducked.isPlaying)
        XCTAssertTrue(ducked.isDucked)
        XCTAssertFalse(ducked.needsRecovery)
        XCTAssertTrue(ducked.statusLabel.contains("Ducked"))

        let unplugged = ParcelAudioState(
            streamURL: "https://radio.example.org/stream",
            status: .suspended(.routeDeviceLost),
            mediaAudioState: .paused,
            suspensionReason: .routeDeviceLost,
            effectiveVolume: 0.0,
            userRequestedPlayback: true
        )
        XCTAssertFalse(unplugged.isPlaying)
        XCTAssertTrue(unplugged.needsRecovery)
        XCTAssertTrue(unplugged.statusLabel.contains("Headset Unplugged"))
    }

    func testParseIcyStreamTitleStandardArtistAndTitle() {
        let parsed = ParcelAudioPolicy.parseIcyStreamTitle("Daft Punk - Digital Love")
        XCTAssertEqual(parsed.artist, "Daft Punk")
        XCTAssertEqual(parsed.trackTitle, "Digital Love")
        XCTAssertEqual(parsed.rawStreamTitle, "Daft Punk - Digital Love")
        XCTAssertNil(parsed.stationName)
        XCTAssertTrue(parsed.hasTrackInfo)
        XCTAssertEqual(parsed.displayText, "Daft Punk \u{2014} Digital Love")
        XCTAssertEqual(parsed.accessibilityDescription, "Now playing: Digital Love by Daft Punk")
    }

    func testParseIcyStreamTitleSingleFieldAndExtraHyphens() {
        let titleOnly = ParcelAudioPolicy.parseIcyStreamTitle("Ambient Live Mix")
        XCTAssertNil(titleOnly.artist)
        XCTAssertEqual(titleOnly.trackTitle, "Ambient Live Mix")
        XCTAssertEqual(titleOnly.rawStreamTitle, "Ambient Live Mix")
        XCTAssertEqual(titleOnly.displayText, "Ambient Live Mix")
        XCTAssertEqual(titleOnly.accessibilityDescription, "Now playing: Ambient Live Mix")

        let hyphenInTitleOnly = ParcelAudioPolicy.parseIcyStreamTitle("Lo-Fi Chill Beats")
        XCTAssertNil(hyphenInTitleOnly.artist)
        XCTAssertEqual(hyphenInTitleOnly.trackTitle, "Lo-Fi Chill Beats")

        let extraHyphens = ParcelAudioPolicy.parseIcyStreamTitle(
            "Jean-Michel Jarre - Oxygene - Part IV",
            stationName: "  Club Synth Radio  "
        )
        XCTAssertEqual(extraHyphens.artist, "Jean-Michel Jarre")
        XCTAssertEqual(extraHyphens.trackTitle, "Oxygene - Part IV")
        XCTAssertEqual(extraHyphens.stationName, "Club Synth Radio")
        XCTAssertEqual(extraHyphens.rawStreamTitle, "Jean-Michel Jarre - Oxygene - Part IV")
    }

    func testParseIcyStreamTitleEmptyAndWhitespaceTrimming() {
        XCTAssertEqual(ParcelAudioPolicy.parseIcyStreamTitle(nil), .empty)
        XCTAssertEqual(ParcelAudioPolicy.parseIcyStreamTitle(""), .empty)
        XCTAssertEqual(ParcelAudioPolicy.parseIcyStreamTitle("   \t\n  "), .empty)
        XCTAssertFalse(ParcelAudioPolicy.parseIcyStreamTitle("   ").hasTrackInfo)
        XCTAssertNil(ParcelAudioPolicy.parseIcyStreamTitle("   ").displayText)
        XCTAssertNil(ParcelAudioPolicy.parseIcyStreamTitle("   ").accessibilityDescription)

        let padded = ParcelAudioPolicy.parseIcyStreamTitle("  Boards of Canada  -  Roygbiv  ")
        XCTAssertEqual(padded.artist, "Boards of Canada")
        XCTAssertEqual(padded.trackTitle, "Roygbiv")
        XCTAssertEqual(padded.rawStreamTitle, "Boards of Canada  -  Roygbiv")
    }

    func testResolveStreamMetadataSeparateFieldsAndVoiceStoreReset() {
        let separate = ParcelAudioPolicy.resolveStreamMetadata(
            rawStreamTitle: nil,
            title: "  Midnight City ",
            artist: " M83  ",
            stationName: "Nightwave FM"
        )
        XCTAssertEqual(separate.artist, "M83")
        XCTAssertEqual(separate.trackTitle, "Midnight City")
        XCTAssertEqual(separate.stationName, "Nightwave FM")
        XCTAssertEqual(separate.rawStreamTitle, "M83 - Midnight City")

        let state = ParcelAudioState(
            streamURL: "https://radio.example.org/stream",
            status: .playing,
            mediaAudioState: .gained,
            suspensionReason: .none,
            effectiveVolume: 0.8,
            userRequestedPlayback: true,
            trackTitle: separate.trackTitle,
            artist: separate.artist,
            stationName: separate.stationName,
            rawStreamTitle: separate.rawStreamTitle
        )
        XCTAssertEqual(state.streamMetadata, separate)
        XCTAssertEqual(
            state.streamMetadata.accessibilityDescription,
            "Now playing: Midnight City by M83"
        )

        let store = VoiceStore()
        store.applyParcelAudioState(state)
        XCTAssertEqual(store.parcelAudioState.trackTitle, "Midnight City")
        XCTAssertEqual(store.parcelAudioState.artist, "M83")
        store.resetForLogout()
        XCTAssertNil(store.parcelAudioState.trackTitle)
        XCTAssertNil(store.parcelAudioState.artist)
        XCTAssertEqual(store.parcelAudioState.streamMetadata, .empty)
    }

    // MARK: - ParcelAdminGateway & TeleportStore ParcelSaveSyncWait

    private final class MockParcelAdminGateway: ParcelAdminGateway {
        var capabilityStatus: CapabilityAvailability { .available }
        var propertiesCalls = 0
        var accessListCalls = 0
        var returnCalls = 0

        func updateParcelProperties(
            _ request: ParcelPropertiesUpdateRequest,
            authority: ParcelAdminAuthorityContext,
            hasSession: Bool
        ) -> ParcelAdminGatewayOutcome {
            guard authority.canPerform(request.requiredAction) else { return .notAuthorized }
            guard hasSession else { return .failed("Not connected") }
            propertiesCalls += 1
            return .sent
        }

        func updateParcelAccessList(
            _ request: ParcelAccessListUpdateRequest,
            authority: ParcelAdminAuthorityContext,
            hasSession: Bool
        ) -> ParcelAdminGatewayOutcome {
            guard authority.canPerform(request.requiredAction) else { return .notAuthorized }
            guard hasSession else { return .failed("Not connected") }
            accessListCalls += 1
            return .sent
        }

        func returnParcelObjects(
            _ request: ParcelReturnObjectsRequest,
            authority: ParcelAdminAuthorityContext,
            hasSession: Bool
        ) -> ParcelAdminGatewayOutcome {
            guard authority.canPerform(request.mode.requiredAction) else { return .notAuthorized }
            guard hasSession else { return .failed("Not connected") }
            returnCalls += 1
            return .sent
        }
    }

    func testParcelAdminGatewayGatesUnauthorizedVisitorAndSelectiveGroupOfficer() {
        let gateway = MockParcelAdminGateway()
        let ownerId = UUID()
        let visitorId = UUID()
        let groupId = UUID()
        let parcel = ParcelAdminParcel(
            localId: 42,
            ownerId: groupId,
            groupId: groupId,
            isGroupOwned: true
        )

        // Visitor is blocked from all mutations.
        let visitorAuth = ParcelAdminAuthorityContext(parcel: parcel, selfId: visitorId, groups: [])
        let propReq = ParcelPropertiesUpdateRequest(
            parcelLocalId: 42,
            name: "New Name",
            descriptionText: "Desc",
            musicUrl: "https://radio.example.org/live",
            mediaUrl: ""
        )
        XCTAssertEqual(
            gateway.updateParcelProperties(propReq, authority: visitorAuth, hasSession: true),
            .notAuthorized
        )
        XCTAssertEqual(gateway.propertiesCalls, 0)

        // Group officer with only landChangeIdentity cannot return objects or edit ban list.
        let officerAuth = ParcelAdminAuthorityContext(
            parcel: parcel,
            selfId: ownerId,
            groups: [ParcelAdminGroup(id: groupId, powers: ParcelGroupPowers.landChangeIdentity.rawValue)]
        )
        XCTAssertEqual(
            gateway.updateParcelProperties(propReq, authority: officerAuth, hasSession: true),
            .sent
        )
        XCTAssertEqual(gateway.propertiesCalls, 1)

        let banReq = ParcelAccessListUpdateRequest(parcelLocalId: 42, isBanList: true, entryIds: [visitorId])
        XCTAssertEqual(
            gateway.updateParcelAccessList(banReq, authority: officerAuth, hasSession: true),
            .notAuthorized
        )
        XCTAssertEqual(gateway.accessListCalls, 0)

        let returnReq = ParcelReturnObjectsRequest(parcelLocalId: 42, mode: .nonGroup)
        XCTAssertEqual(
            gateway.returnParcelObjects(returnReq, authority: officerAuth, hasSession: true),
            .notAuthorized
        )
        XCTAssertEqual(gateway.returnCalls, 0)
    }

    func testTeleportStoreParcelSaveSyncWaitConfirmsSameParcelAndTimesOutAtFiveSeconds() {
        let store = TeleportStore()
        let ownerId = UUID()
        let parcel = ParcelSnapshot(localId: 7, name: "Home", ownerId: ownerId)
        store.applyParcelInfo(parcel, nowMonotonic: 100.0)
        store.saveParcelPropertiesHandler = { _, _ in .sent }

        let auth = ParcelAdminAuthorityContext(
            parcel: parcel.adminParcel,
            selfId: ownerId,
            groups: []
        )
        let request = ParcelPropertiesUpdateRequest(
            parcelLocalId: 7,
            name: "Updated Home",
            descriptionText: "",
            musicUrl: "",
            mediaUrl: ""
        )

        let outcome = store.saveParcelProperties(request, authority: auth, nowMonotonic: 100.0)
        XCTAssertEqual(outcome, .sent)
        XCTAssertTrue(store.parcelAdminSaving)
        XCTAssertEqual(store.parcelAdminStatusMessage, ParcelAdminGatingPolicy.savingMessage)

        // Different parcel update does NOT confirm parcel 7's wait.
        store.applyParcelInfo(ParcelSnapshot(localId: 99, name: "Other", ownerId: ownerId), nowMonotonic: 101.0)
        XCTAssertTrue(store.parcelAdminSaving)

        // Same parcel update before 5.0s confirms.
        store.applyParcelInfo(ParcelSnapshot(localId: 7, name: "Updated Home", ownerId: ownerId), nowMonotonic: 102.0)
        XCTAssertFalse(store.parcelAdminSaving)
        XCTAssertEqual(store.parcelAdminStatusMessage, ParcelAdminGatingPolicy.savedMessage)

        // Start a second save and let the 5.0s monotonic deadline elapse.
        _ = store.saveParcelProperties(request, authority: auth, nowMonotonic: 200.0)
        XCTAssertTrue(store.parcelAdminSaving)
        store.checkParcelSaveWaitTimeout(nowMonotonic: 205.0)
        XCTAssertFalse(store.parcelAdminSaving)
        XCTAssertEqual(store.parcelAdminStatusMessage, ParcelAdminGatingPolicy.saveTimeoutMessage)
    }

    func testVoiceStoreParcelAudioControlsAndLogoutReset() {
        let store = VoiceStore()
        var played = 0
        var paused = 0
        var recovered = 0
        store.onPlayParcelAudio = { played += 1 }
        store.onPauseParcelAudio = { paused += 1 }
        store.onRecoverParcelAudio = { recovered += 1 }

        store.playParcelAudio()
        store.pauseParcelAudio()
        store.recoverParcelAudio()
        XCTAssertEqual(played, 1)
        XCTAssertEqual(paused, 1)
        XCTAssertEqual(recovered, 1)

        store.applyParcelAudioState(
            ParcelAudioState(
                streamURL: "https://radio.example.org/stream",
                status: .playing,
                mediaAudioState: .gained,
                suspensionReason: .none,
                effectiveVolume: 0.7,
                userRequestedPlayback: true
            )
        )
        XCTAssertTrue(store.parcelAudioState.isPlaying)

        store.resetForLogout()
        XCTAssertEqual(store.parcelAudioState, .idle)
    }

    // MARK: - Static Wiring & Guardrail Audits

    private static var repositoryRootDirectory: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private func readRepoFile(_ relativePath: String) throws -> String {
        let url = Self.repositoryRootDirectory.appendingPathComponent(relativePath)
        return try String(contentsOf: url, encoding: .utf8)
    }

    func testSoundSettingsAndParcelInfoViewsWireAudioAndGatedAdmin() throws {
        let soundSettings = try readRepoFile("Linkpoint/SoundSettingsView.swift")
        XCTAssertTrue(soundSettings.contains("setParcelStreamVolume"))
        XCTAssertTrue(soundSettings.contains("sound_settings_parcel_stream_volume"))
        XCTAssertFalse(soundSettings.contains("sound_settings_parcel_stream_unavailable"))

        let parcelInfo = try readRepoFile("Linkpoint/ParcelInfoView.swift")
        XCTAssertTrue(parcelInfo.contains("parcel_audio_play_pause_button"))
        XCTAssertTrue(parcelInfo.contains("parcel_audio_recover_button"))
        XCTAssertTrue(parcelInfo.contains("ParcelAdminGatingPolicy.authority"))
        XCTAssertTrue(parcelInfo.contains("canPerform("))
        XCTAssertTrue(parcelInfo.contains(".confirmationDialog("))

        let sessionBridge = try readRepoFile("Linkpoint/SessionBridge.swift")
        XCTAssertTrue(sessionBridge.contains("LinkpointBaseDirectorySearchGateway"))
        XCTAssertTrue(sessionBridge.contains("LinkpointBaseParcelAdminGateway"))
        XCTAssertTrue(sessionBridge.contains("ParcelAudioPlayer"))
        XCTAssertTrue(sessionBridge.contains("releaseAllAudioFocus()"))
        XCTAssertFalse(sessionBridge.contains("LiveAssetStreamingGateway"))
        XCTAssertFalse(sessionBridge.contains("performLiveDirectorySearch"))
        XCTAssertFalse(sessionBridge.contains("performLiveJoinGroup"))
        XCTAssertFalse(sessionBridge.contains("performLiveActivateGroupTag"))

        let audioCoordinator = try readRepoFile("Linkpoint/AvAudioSessionCoordinator.swift")
        XCTAssertTrue(audioCoordinator.contains("AudioFocusArbiter"))
        XCTAssertTrue(audioCoordinator.contains("routeOldDeviceUnavailable"))
    }

    func testDockedParcelHostAndSessionBridgeCreatorWriteWiring() throws {
        let dockedHosts = try readRepoFile("Linkpoint/DockedPanelHostViews.swift")
        XCTAssertTrue(dockedHosts.contains("struct DockedParcelPanelHost"))
        XCTAssertTrue(dockedHosts.contains("ParcelInfoView()"))
        XCTAssertTrue(dockedHosts.contains("poser_slider_pitch"))
        XCTAssertTrue(dockedHosts.contains("applyDockedEepToGrid"))
        XCTAssertTrue(dockedHosts.contains("EepGridApplyCoordinator.applyToGrid"))
        XCTAssertTrue(dockedHosts.contains("saveEepInventoryAsset"))

        let sessionBridge = try readRepoFile("Linkpoint/SessionBridge.swift")
        XCTAssertTrue(sessionBridge.contains("teleportStore.saveParcelPropertiesHandler"))
        XCTAssertTrue(sessionBridge.contains("teleportStore.updateParcelAccessListHandler"))
        XCTAssertTrue(sessionBridge.contains("teleportStore.returnParcelObjectsHandler"))
        XCTAssertTrue(sessionBridge.contains("renderingSettingsStore.onApplyEepToGrid"))
        XCTAssertTrue(sessionBridge.contains("renderingSettingsStore.onSaveEepInventoryAsset"))
        XCTAssertTrue(sessionBridge.contains("commerceInventoryStore.onApplyLegacyObjectTexture"))
        XCTAssertTrue(sessionBridge.contains("commerceInventoryStore.onCommitPbrMaterialBatch"))
    }

    @MainActor
    func testParcelSnapshotPassEligibilityAndTeleportStoreBuyParcelPass() {
        let eligibleParcel = ParcelSnapshot(
            localId: 77,
            name: "Club Atrium",
            flags: ParcelFlags.usePassList,
            passPrice: 150,
            passHours: 2.5
        )
        XCTAssertTrue(eligibleParcel.usesPassList)
        XCTAssertTrue(eligibleParcel.canBuyPass)
        XCTAssertEqual(eligibleParcel.formattedPassDuration, "2h 30m")

        let noPassParcel = ParcelSnapshot(
            localId: 78,
            name: "Open Plaza",
            flags: 0,
            passPrice: 150,
            passHours: 1.0
        )
        XCTAssertFalse(noPassParcel.usesPassList)
        XCTAssertFalse(noPassParcel.canBuyPass)

        let store = TeleportStore()
        let request = ParcelBuyPassRequest(parcelLocalId: 77, passPrice: 150, passHours: 2.5)

        // Disconnected session fails cleanly.
        let disconnected = store.buyParcelPass(request)
        if case .failed = disconnected {
            // Expected
        } else {
            XCTFail("Expected .failed when disconnected, got \(disconnected)")
        }

        // Connected session without buyParcelPass capability returns .unsupported.
        store.setSessionConnected(true)
        store.applyParcelCapabilities(LinkpointBaseCapabilities(buyParcelPass: false))
        let unsupported = store.buyParcelPass(request)
        if case .unsupported = unsupported {
            // Expected
        } else {
            XCTFail("Expected .unsupported when buyParcelPass capability is false, got \(unsupported)")
        }

        // Connected session with capability and wired handler dispatches the request.
        var capturedRequest: ParcelBuyPassRequest?
        store.applyParcelCapabilities(LinkpointBaseCapabilities(buyParcelPass: true))
        store.buyParcelPassHandler = { req in
            capturedRequest = req
            return .sent
        }
        XCTAssertTrue(store.supportsParcelMutation)
        XCTAssertEqual(store.buyParcelPass(request), .sent)
        XCTAssertEqual(capturedRequest, request)
    }
}
