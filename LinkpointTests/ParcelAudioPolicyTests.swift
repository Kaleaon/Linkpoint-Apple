// Unit tests for ParcelAudioPolicy: volume scaling math, AudioFocusArbiter
// transitions with AudioFocusCoordinatorCore (AvAudioSessionCoordinator),
// EndpointSecurityPolicy stream/media URL filtering, and manifest/UI checks.

import Foundation
import XCTest
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

private final class MockAudioSessionFocusBackend: AudioSessionFocusBackend {
    var voiceActivationShouldSucceed = true
    var mediaActivationShouldSucceed = true
    var events: [String] = []

    func activateVoiceSession(managedByCallKit: Bool) -> Bool {
        events.append("activateVoice(callKit:\(managedByCallKit))")
        return voiceActivationShouldSucceed
    }

    func activateMediaSession() -> Bool {
        events.append("activateMedia")
        return mediaActivationShouldSucceed
    }

    func deactivateSessionNotifyOthers() {
        events.append("deactivateNotifyOthers")
    }
}

final class ParcelAudioPolicyTests: XCTestCase {
    // MARK: - Volume Scaling Math

    func testEffectiveParcelStreamVolumeScalesAndDucks() {
        let settings = SoundAudioSettings(
            mainMuted: false,
            mainVolume: 0.8,
            voiceVolume: 1.0,
            parcelStreamVolume: 0.5,
            earsAtCamera: true,
            parcelStreamEnabled: true
        )

        XCTAssertEqual(
            settings.effectiveParcelStreamVolume(mediaState: .gained),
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
        XCTAssertEqual(
            settings.effectiveParcelStreamVolume(mediaState: .gained, parcelMuted: true),
            0.0,
            accuracy: 1e-5
        )
    }

    func testEffectiveParcelStreamVolumeRespectsMasterMuteAndClamping() {
        var muted = SoundAudioSettings.default
        muted.mainMuted = true
        XCTAssertEqual(muted.effectiveParcelStreamVolume(mediaState: .gained), 0.0, accuracy: 1e-5)

        let outOfRange = SoundAudioSettings(
            mainMuted: false,
            mainVolume: 2.5,
            voiceVolume: 1.0,
            parcelStreamVolume: 1.8,
            earsAtCamera: true,
            parcelStreamEnabled: true
        )
        XCTAssertEqual(outOfRange.effectiveParcelStreamVolume(mediaState: .gained), 1.0, accuracy: 1e-5)
        XCTAssertEqual(outOfRange.effectiveParcelStreamVolume(mediaState: .ducked), 0.2, accuracy: 1e-5)

        let negative = SoundAudioSettings(
            mainMuted: false,
            mainVolume: 0.5,
            voiceVolume: 1.0,
            parcelStreamVolume: -0.4,
            earsAtCamera: true,
            parcelStreamEnabled: true
        )
        XCTAssertEqual(negative.effectiveParcelStreamVolume(mediaState: .gained), 0.0, accuracy: 1e-5)

        let nonFinite = SoundAudioSettings(
            mainMuted: false,
            mainVolume: .nan,
            voiceVolume: 1.0,
            parcelStreamVolume: .infinity,
            earsAtCamera: true,
            parcelStreamEnabled: true
        )
        // Non-finite values fall back to default (mainVolume=1.0, parcelStreamVolume=0.7).
        XCTAssertEqual(nonFinite.effectiveParcelStreamVolume(mediaState: .gained), 0.7, accuracy: 1e-5)
    }

    // MARK: - AudioFocusArbiter + Coordinator Core Transitions

    func testVoiceCallDucksParcelAudioAndEndingVoiceRestoresFullVolume() {
        let backend = MockAudioSessionFocusBackend()
        let coordinator = AudioFocusCoordinatorCore(backend: backend)
        var mediaUpdates: [(MediaAudioState, AudioSuspensionReason)] = []
        coordinator.onMediaAudioStateChanged = { state, reason in
            mediaUpdates.append((state, reason))
        }

        coordinator.setMediaWanted(true)
        XCTAssertEqual(coordinator.mediaState, .gained)
        XCTAssertEqual(backend.events, ["activateMedia"])
        XCTAssertEqual(mediaUpdates.last?.0, .gained)

        coordinator.requestVoice(managedByCallKit: false)
        XCTAssertEqual(coordinator.mediaState, .ducked)
        XCTAssertEqual(coordinator.mediaState.volumeScale, 0.2, accuracy: 1e-5)
        XCTAssertEqual(backend.events.last, "activateVoice(callKit:false)")
        XCTAssertEqual(mediaUpdates.last?.0, .ducked)

        coordinator.endVoice()
        XCTAssertEqual(coordinator.mediaState, .gained)
        XCTAssertEqual(coordinator.mediaState.volumeScale, 1.0, accuracy: 1e-5)
        XCTAssertEqual(backend.events.last, "activateMedia")
        XCTAssertEqual(mediaUpdates.last?.0, .gained)

        coordinator.setMediaWanted(false)
        XCTAssertEqual(backend.events.last, "deactivateNotifyOthers")
        XCTAssertFalse(coordinator.hasActiveAudio)
    }

    func testDeniedVoiceActivationRestoresParcelMediaInsteadOfLeavingDucked() {
        let backend = MockAudioSessionFocusBackend()
        backend.voiceActivationShouldSucceed = false
        let coordinator = AudioFocusCoordinatorCore(backend: backend)

        coordinator.setMediaWanted(true)
        coordinator.requestVoice(managedByCallKit: false)

        XCTAssertFalse(coordinator.voiceActive)
        XCTAssertEqual(coordinator.mediaState, .gained)
        XCTAssertEqual(coordinator.suspension, .activationDenied)
        XCTAssertEqual(backend.events, ["activateMedia", "activateVoice(callKit:false)", "activateMedia"])
    }

    func testInterruptionAndRouteDisconnectPauseWithoutUnwantedAutoResume() {
        let backend = MockAudioSessionFocusBackend()
        let coordinator = AudioFocusCoordinatorCore(backend: backend)
        var mediaStates: [MediaAudioState] = []
        coordinator.onMediaAudioStateChanged = { state, _ in
            mediaStates.append(state)
        }

        coordinator.setMediaWanted(true)
        XCTAssertEqual(coordinator.mediaState, .gained)

        // External phone call begins -> paused
        coordinator.interruptionBegan()
        XCTAssertEqual(coordinator.mediaState, .paused)
        XCTAssertEqual(coordinator.suspension, .interruption)
        XCTAssertEqual(mediaStates.last, .paused)

        // Interruption ends with shouldResume=false -> parked, no auto-resume
        let endActions = coordinator.interruptionEnded(shouldResume: false)
        XCTAssertTrue(endActions.isEmpty)
        XCTAssertEqual(coordinator.mediaState, .paused)
        XCTAssertEqual(coordinator.suspension, .interruptionNeedsRecovery)

        // Explicit user recovery resumes playback
        coordinator.explicitRecovery()
        XCTAssertEqual(coordinator.mediaState, .gained)
        XCTAssertEqual(coordinator.suspension, .none)

        // Headphone disconnect pauses playback; new device does NOT auto-resume
        coordinator.routeOldDeviceUnavailable()
        XCTAssertEqual(coordinator.mediaState, .paused)
        XCTAssertEqual(coordinator.suspension, .routeDeviceLost)

        let newDeviceActions = coordinator.routeNewDeviceAvailable()
        XCTAssertTrue(newDeviceActions.isEmpty)
        XCTAssertEqual(coordinator.mediaState, .paused)

        // Interruption ending with shouldResume=true resumes cleanly
        coordinator.explicitRecovery()
        coordinator.interruptionBegan()
        coordinator.interruptionEnded(shouldResume: true)
        XCTAssertEqual(coordinator.mediaState, .gained)
        XCTAssertEqual(coordinator.suspension, .none)

        // Release is idempotent and deactivates audio session once
        let firstRelease = coordinator.release()
        let secondRelease = coordinator.release()
        XCTAssertEqual(firstRelease, [.deactivateNotifyOthers])
        XCTAssertTrue(secondRelease.isEmpty)
    }

    // MARK: - EndpointSecurityPolicy Stream & Media URL Filtering

    func testParcelStreamUrlValidationEnforcesPolicyAndStrictAts() {
        XCTAssertEqual(ParcelStreamUrlValidation.validate(nil, policy: .publicOnly), .empty)
        XCTAssertEqual(ParcelStreamUrlValidation.validate("   ", policy: .publicOnly), .empty)

        // Valid HTTPS public stream passes
        if case .allowed(let url) = ParcelStreamUrlValidation.validate(
            "https://stream.venue.example.com:8443/live.mp3",
            policy: .publicOnly
        ) {
            XCTAssertEqual(url.host, "stream.venue.example.com")
        } else {
            XCTFail("Expected valid HTTPS stream URL to be allowed")
        }

        // Cleartext scope (Android c5d75e2c): plain HTTP on a
        // public non-grid stream host plays under the media-only
        // ATS exception, under either policy.
        for policy in [EndpointSecurityPolicy.publicOnly, EndpointSecurityPolicy.allowLocal] {
            if case .allowed(let url) = ParcelStreamUrlValidation.validate(
                "http://radio.example.com:8000/stream",
                policy: policy
            ) {
                XCTAssertEqual(url.host, "radio.example.com")
            } else {
                XCTFail("Expected public cleartext HTTP stream to be allowed")
            }
        }
        XCTAssertTrue(EndpointSecurityPolicy.isParcelMediaUrlAllowed("http://peace.str3am.com:8000/stream"))
        XCTAssertTrue(EndpointSecurityPolicy.isParcelMediaUrlAllowed("http://93.184.216.34:8000/stream"))
        XCTAssertTrue(EndpointSecurityPolicy.isParcelMediaUrlAllowed("https://streams.example.org/live"))
        XCTAssertTrue(EndpointSecurityPolicy.isParcelMediaUrlAllowed("https://viewer-splash.secondlife.com/x"))

        // Cleartext to Linden Lab grid hosts stays blocked;
        // non-public targets stay blocked on either scheme.
        for gridUrl in [
            "http://login.agni.lindenlab.com/stream",
            "http://secondlife.com/stream",
            "http://agni.lindenlab.com/stream",
        ] {
            XCTAssertFalse(EndpointSecurityPolicy.isParcelMediaUrlAllowed(gridUrl), gridUrl)
            if case .blockedCleartextAts(let host, let message) = ParcelStreamUrlValidation.validate(
                gridUrl,
                policy: .publicOnly
            ) {
                XCTAssertTrue(message.contains("public non-grid"), message)
                XCTAssertFalse(host.isEmpty)
            } else {
                XCTFail("Expected cleartext grid stream to be blocked: \(gridUrl)")
            }
        }
        for privateUrl in [
            "http://127.0.0.1:8000/stream",
            "http://192.168.1.10/stream",
            "http://localhost/stream",
            "ftp://streams.example.org/live",
        ] {
            XCTAssertFalse(EndpointSecurityPolicy.isParcelMediaUrlAllowed(privateUrl), privateUrl)
        }

        // Loopback HTTP is blocked under publicOnly but allowed under allowLocal
        if case .blocked = ParcelStreamUrlValidation.validate(
            "http://127.0.0.1:8000/local.mp3",
            policy: .publicOnly
        ) {
            // Expected
        } else {
            XCTFail("Expected loopback stream to be blocked under publicOnly")
        }

        if case .allowed(let localUrl) = ParcelStreamUrlValidation.validate(
            "http://127.0.0.1:8000/local.mp3",
            policy: .allowLocal
        ) {
            XCTAssertEqual(localUrl.host, "127.0.0.1")
        } else {
            XCTFail("Expected loopback HTTP stream to be allowed under allowLocal")
        }

        // Private IP, userinfo, and non-HTTP schemes are blocked under publicOnly
        for badUrl in [
            "https://10.0.0.5/stream.mp3",
            "https://192.168.1.20/stream.mp3",
            "https://user:pass@stream.example.com/live.mp3",
            "file:///etc/passwd",
        ] {
            if case .blocked = ParcelStreamUrlValidation.validate(badUrl, policy: .publicOnly) {
                // Expected
            } else {
                XCTFail("Expected '\(badUrl)' to be blocked")
            }
        }
    }

    func testParcelMediaUrlValidationEnforcesHttpsNoUserinfoAndHostPolicy() {
        XCTAssertEqual(ParcelMediaUrlValidation.validate(nil, policy: .publicOnly), .empty)

        if case .allowed(let url, let host) = ParcelMediaUrlValidation.validate(
            "https://events.example.org/schedule?room=main",
            policy: .publicOnly
        ) {
            XCTAssertEqual(url.scheme, "https")
            XCTAssertEqual(host, "events.example.org")
        } else {
            XCTFail("Expected valid HTTPS media URL to be allowed")
        }

        // Cleartext HTTP blocked with actionable message
        if case .blocked(let reason) = ParcelMediaUrlValidation.validate(
            "http://events.example.org/schedule",
            policy: .publicOnly
        ) {
            XCTAssertTrue(reason.contains("HTTPS"))
        } else {
            XCTFail("Expected cleartext HTTP media URL to be blocked")
        }

        // Embedded userinfo blocked
        if case .blocked(let reason) = ParcelMediaUrlValidation.validate(
            "https://alice:secret@events.example.org/schedule",
            policy: .publicOnly
        ) {
            XCTAssertTrue(
                reason.localizedCaseInsensitiveContains("userinfo")
                    || reason.localizedCaseInsensitiveContains("credentials")
            )
        } else {
            XCTFail("Expected userinfo media URL to be blocked")
        }

        // Disallowed private/loopback hosts blocked under publicOnly
        for privateUrl in [
            "https://127.0.0.1/admin",
            "https://localhost/admin",
            "https://192.168.1.1/router",
            "https://10.0.0.1/internal",
            "javascript:alert(1)",
        ] {
            if case .blocked(let reason) = ParcelMediaUrlValidation.validate(privateUrl, policy: .publicOnly) {
                XCTAssertFalse(reason.isEmpty)
            } else {
                XCTFail("Expected '\(privateUrl)' to be blocked")
            }
        }
    }

    // MARK: - Static Manifest, UI & ATS Guardrails

    private static var repositoryRootDirectory: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private func readRepoFile(_ relativePath: String) throws -> String {
        let url = Self.repositoryRootDirectory.appendingPathComponent(relativePath)
        return try String(contentsOf: url, encoding: .utf8)
    }

    func testSoundSettingsAndParcelInfoViewsWireParcelAudioAndSafeMediaHandoff() throws {
        let soundSettings = try readRepoFile("Linkpoint/SoundSettingsView.swift")
        XCTAssertTrue(soundSettings.contains("L10n.Shell.Sound.parcelMediaStream"))
        XCTAssertTrue(soundSettings.contains("setParcelStreamVolume"))
        XCTAssertFalse(soundSettings.contains("sound_settings_parcel_stream_unavailable"))

        let parcelInfo = try readRepoFile("Linkpoint/ParcelInfoView.swift")
        for needle in [
            "SFSafariViewController",
            "ParcelMediaUrlValidation",
            "parcel_audio_play_pause_button",
            "parcel_audio_mute_button",
            "parcel_media_open_button",
        ] {
            XCTAssertTrue(parcelInfo.contains(needle), "Expected ParcelInfoView.swift to contain \(needle)")
        }

        let infoPlist = try readRepoFile("Linkpoint/Info.plist")
        // Media-only ATS exception for parcel streams; the
        // general arbitrary-loads key must never appear.
        XCTAssertTrue(infoPlist.contains("<key>NSAllowsArbitraryLoadsForMedia</key>"))
        XCTAssertFalse(infoPlist.contains("<key>NSAllowsArbitraryLoads</key>"))
        XCTAssertFalse(infoPlist.contains("NSAllowsArbitraryLoadsInWebContent"))
        XCTAssertTrue(infoPlist.contains("<string>audio</string>"))
    }

    func testParcelStreamEnabledPersistsAndGatesEffectiveVolume() {
        let suiteName = "ParcelAudioPolicyTests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            XCTFail("Failed to create isolated UserDefaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let fresh = SoundAudioSettingsStore.load(defaults: defaults)
        XCTAssertFalse(fresh.parcelStreamEnabled)
        XCTAssertEqual(fresh.effectiveParcelStreamVolume(mediaState: .gained), 0.0, accuracy: 0.0001)

        var enabled = SoundAudioSettings.default
        enabled.parcelStreamEnabled = true
        XCTAssertEqual(
            enabled.effectiveParcelStreamVolume(mediaState: .gained),
            SoundAudioSettings.default.parcelStreamVolume,
            accuracy: 0.0001
        )

        SoundAudioSettingsStore.save(enabled, defaults: defaults)
        let loadedEnabled = SoundAudioSettingsStore.load(defaults: defaults)
        XCTAssertTrue(loadedEnabled.parcelStreamEnabled)
        XCTAssertEqual(
            loadedEnabled.effectiveParcelStreamVolume(mediaState: .gained),
            SoundAudioSettings.default.parcelStreamVolume,
            accuracy: 0.0001
        )

        var disabled = loadedEnabled
        disabled.parcelStreamEnabled = false
        SoundAudioSettingsStore.save(disabled, defaults: defaults)
        let loadedDisabled = SoundAudioSettingsStore.load(defaults: defaults)
        XCTAssertFalse(loadedDisabled.parcelStreamEnabled)
        XCTAssertEqual(loadedDisabled.effectiveParcelStreamVolume(mediaState: .gained), 0.0, accuracy: 0.0001)
    }

    func testParcelAudioHudControlPolicyVisibilityAndStates() {
        XCTAssertEqual(ParcelAudioHudControlPolicy.accessibilityIdentifier, "world_parcel_audio_control")
        XCTAssertGreaterThanOrEqual(ParcelAudioHudControlPolicy.minTouchTargetPt, 48.0)

        let idleWithoutStream = ParcelAudioHudControlPolicy.presentation(
            playbackState: .idle,
            hasValidatedStream: false,
            isParcelMuted: false,
            mainMuted: false,
            activeStreamOnly: false
        )
        XCTAssertFalse(idleWithoutStream.isVisible)
        XCTAssertFalse(idleWithoutStream.isActive)

        let stoppedWithStreamNormalHud = ParcelAudioHudControlPolicy.presentation(
            playbackState: .stopped,
            hasValidatedStream: true,
            isParcelMuted: false,
            mainMuted: false,
            activeStreamOnly: false
        )
        XCTAssertTrue(stoppedWithStreamNormalHud.isVisible)
        XCTAssertFalse(stoppedWithStreamNormalHud.isActive)
        XCTAssertTrue(stoppedWithStreamNormalHud.nextStreamEnabled)
        XCTAssertEqual(stoppedWithStreamNormalHud.systemImage, "play.circle.fill")

        let stoppedWithStreamZenOrShell = ParcelAudioHudControlPolicy.presentation(
            playbackState: .stopped,
            hasValidatedStream: true,
            isParcelMuted: false,
            mainMuted: false,
            activeStreamOnly: true
        )
        XCTAssertFalse(stoppedWithStreamZenOrShell.isVisible)

        let playingZenOrShell = ParcelAudioHudControlPolicy.presentation(
            playbackState: .playing,
            hasValidatedStream: true,
            isParcelMuted: false,
            mainMuted: false,
            activeStreamOnly: true
        )
        XCTAssertTrue(playingZenOrShell.isVisible)
        XCTAssertTrue(playingZenOrShell.isActive)
        XCTAssertFalse(playingZenOrShell.isConnecting)
        XCTAssertFalse(playingZenOrShell.isEffectivelyMuted)
        XCTAssertFalse(playingZenOrShell.nextStreamEnabled)
        XCTAssertEqual(playingZenOrShell.systemImage, "stop.circle.fill")

        let loadingMuted = ParcelAudioHudControlPolicy.presentation(
            playbackState: .loading,
            hasValidatedStream: true,
            isParcelMuted: true,
            mainMuted: false,
            activeStreamOnly: true
        )
        XCTAssertTrue(loadingMuted.isVisible)
        XCTAssertTrue(loadingMuted.isActive)
        XCTAssertTrue(loadingMuted.isConnecting)
        XCTAssertTrue(loadingMuted.isEffectivelyMuted)
        XCTAssertFalse(loadingMuted.nextStreamEnabled)
        XCTAssertEqual(loadingMuted.systemImage, "speaker.slash.fill")
    }

    func testParcelStreamStatusLabelsMirrorAndroidPrecedence() {
        let labels = ParcelStreamStatusLabels(
            offMuted: "OFF",
            couldNotPlay: "ERR",
            connecting: "CONN",
            playing: "PLAY",
            paused: "PAUSE",
            idle: "IDLE"
        )
        // Disabled wins over every state (Android !enabled first).
        XCTAssertEqual(
            ParcelAudioPlaybackState.playing
                .localizedStatusLabel(enabled: false, labels: labels),
            "OFF"
        )
        XCTAssertEqual(
            ParcelAudioPlaybackState.idle
                .localizedStatusLabel(enabled: true, labels: labels),
            "IDLE"
        )
        XCTAssertEqual(
            ParcelAudioPlaybackState.loading
                .localizedStatusLabel(enabled: true, labels: labels),
            "CONN"
        )
        XCTAssertEqual(
            ParcelAudioPlaybackState.playing
                .localizedStatusLabel(enabled: true, labels: labels),
            "PLAY"
        )
        XCTAssertEqual(
            ParcelAudioPlaybackState.stopped
                .localizedStatusLabel(enabled: true, labels: labels),
            "PAUSE"
        )
        XCTAssertEqual(
            ParcelAudioPlaybackState.pausedByFocus(.none)
                .localizedStatusLabel(enabled: true, labels: labels),
            "PAUSE"
        )
        // Error message wins; empty message falls back (Android ?:).
        XCTAssertEqual(
            ParcelAudioPlaybackState.failed("boom")
                .localizedStatusLabel(enabled: true, labels: labels),
            "boom"
        )
        XCTAssertEqual(
            ParcelAudioPlaybackState.failed("  ")
                .localizedStatusLabel(enabled: true, labels: labels),
            "ERR"
        )
        XCTAssertEqual(
            ParcelAudioPlaybackState.blocked("")
                .localizedStatusLabel(enabled: true, labels: labels),
            "ERR"
        )
        // Detailed iOS-only states keep their English detail label.
        XCTAssertEqual(
            ParcelAudioPlaybackState.ducked
                .localizedStatusLabel(enabled: true, labels: labels),
            "Playing (Ducked for Voice)"
        )
        XCTAssertEqual(
            ParcelAudioPlaybackState.pausedByFocus(.backgrounded)
                .localizedStatusLabel(enabled: true, labels: labels),
            "Paused (Background)"
        )
    }

    // MARK: - Parcel Stream Redirect Guardrails

    private func makeRedirectResponse(
        url: String,
        statusCode: Int,
        location: String
    ) -> HTTPURLResponse {
        HTTPURLResponse(
            url: URL(string: url)!,
            statusCode: statusCode,
            httpVersion: "HTTP/1.1",
            headerFields: ["Location": location]
        )!
    }

    func testParcelStreamValidateRedirectHopBlocksUnsafeTargetsAndAllowsPublicStreams() throws {
        let publicHttpStart = URL(string: "http://radio1.example.com:8000/stream")!
        let publicHttpsStart = URL(string: "https://radio1.example.com:8443/stream")!

        // Loopback, RFC 1918, and cleartext Linden Lab grid hosts are blocked.
        for blockedTarget in [
            "http://127.0.0.1:8000/stream",
            "http://192.168.1.10/stream",
            "http://login.agni.lindenlab.com/stream",
            "http://secondlife.com/stream",
        ] {
            XCTAssertThrowsError(
                try ParcelStreamUrlValidation.validateRedirectHop(
                    status: 302,
                    current: publicHttpStart,
                    location: blockedTarget,
                    redirectsSoFar: 0,
                    policy: .publicOnly
                ),
                "Expected redirect to '\(blockedTarget)' to be blocked"
            ) { error in
                XCTAssertTrue(error is EndpointBlockedError)
            }
        }

        // Cleartext redirects to Linden Lab grid hosts stay blocked even under .allowLocal.
        for gridTarget in [
            "http://login.agni.lindenlab.com/stream",
            "http://secondlife.com/stream",
        ] {
            XCTAssertThrowsError(
                try ParcelStreamUrlValidation.validateRedirectHop(
                    status: 302,
                    current: URL(string: "http://127.0.0.1:9000/stream")!,
                    location: gridTarget,
                    redirectsSoFar: 0,
                    policy: .allowLocal
                ),
                "Expected cleartext grid redirect '\(gridTarget)' to be blocked under .allowLocal"
            )
        }

        // HTTPS-to-HTTP downgrade is blocked even to a public non-grid stream host.
        XCTAssertThrowsError(
            try ParcelStreamUrlValidation.validateRedirectHop(
                status: 302,
                current: publicHttpsStart,
                location: "http://radio2.example.com:8000/stream",
                redirectsSoFar: 0,
                policy: .publicOnly
            )
        ) { error in
            XCTAssertTrue(error is EndpointBlockedError)
        }

        // Redirects between public non-grid HTTP stream hosts are allowed across 301/302/303/307/308.
        for status in [301, 302, 303, 307, 308] {
            let decision = try ParcelStreamUrlValidation.validateRedirectHop(
                status: status,
                current: publicHttpStart,
                location: "http://radio2.example.com:8000/live",
                redirectsSoFar: 0,
                policy: .publicOnly
            )
            XCTAssertEqual(decision.nextUrl.absoluteString, "http://radio2.example.com:8000/live")
            XCTAssertTrue(decision.stripSensitiveHeaders)
        }

        // Same-host redirect keeps sensitive headers; HTTP->HTTPS upgrade is permitted.
        let sameHostDecision = try ParcelStreamUrlValidation.validateRedirectHop(
            status: 302,
            current: publicHttpStart,
            location: "https://radio1.example.com:8443/live",
            redirectsSoFar: 0,
            policy: .publicOnly
        )
        XCTAssertEqual(sameHostDecision.nextUrl.absoluteString, "https://radio1.example.com:8443/live")
        XCTAssertFalse(sameHostDecision.stripSensitiveHeaders)

        // Local-to-local redirect is allowed under .allowLocal.
        let localDecision = try ParcelStreamUrlValidation.validateRedirectHop(
            status: 302,
            current: URL(string: "http://127.0.0.1:9000/start")!,
            location: "http://127.0.0.1:9000/live",
            redirectsSoFar: 0,
            policy: .allowLocal
        )
        XCTAssertEqual(localDecision.nextUrl.absoluteString, "http://127.0.0.1:9000/live")

        // Enforces EndpointSecurityPolicy.maxRedirects (5).
        let fifthHop = try ParcelStreamUrlValidation.validateRedirectHop(
            status: 302,
            current: publicHttpStart,
            location: "http://radio2.example.com:8000/hop5",
            redirectsSoFar: EndpointSecurityPolicy.maxRedirects - 1,
            policy: .publicOnly
        )
        XCTAssertEqual(fifthHop.nextUrl.absoluteString, "http://radio2.example.com:8000/hop5")

        XCTAssertThrowsError(
            try ParcelStreamUrlValidation.validateRedirectHop(
                status: 302,
                current: publicHttpStart,
                location: "http://radio2.example.com:8000/hop6",
                redirectsSoFar: EndpointSecurityPolicy.maxRedirects,
                policy: .publicOnly
            )
        ) { error in
            XCTAssertTrue(error is EndpointBlockedError)
        }
    }

    func testEndpointPolicyRedirectDelegateEnforcesParcelMediaValidatorHeadersAndMaxHops() {
        let policy = EndpointSecurityPolicy.publicOnly
        let parcelValidator: EndpointPolicyRedirectDelegate.TargetUrlValidator = { nextUrl in
            if case .allowed = ParcelStreamUrlValidation.validate(
                nextUrl.absoluteString,
                policy: policy
            ) {
                return true
            }
            return false
        }
        let delegate = EndpointPolicyRedirectDelegate(
            policy: policy,
            targetUrlValidator: parcelValidator
        )

        let httpInitial = URLRequest(url: URL(string: "http://radio1.example.com:8000/stream")!)
        let httpsInitial = URLRequest(url: URL(string: "https://radio1.example.com:8443/stream")!)

        // Blocks loopback, RFC 1918, and cleartext Linden Lab grid redirects.
        for (index, blockedTarget) in [
            "http://127.0.0.1:8000/stream",
            "http://192.168.1.10/stream",
            "http://login.agni.lindenlab.com/stream",
            "http://secondlife.com/stream",
        ].enumerated() {
            let response = makeRedirectResponse(
                url: "http://radio1.example.com:8000/stream",
                statusCode: 302,
                location: blockedTarget
            )
            let nextRequest = URLRequest(url: URL(string: blockedTarget)!)
            XCTAssertNil(
                delegate.resolveRedirect(
                    taskIdentifier: 100 + index,
                    response: response,
                    originalRequest: httpInitial,
                    newRequest: nextRequest
                ),
                "Expected redirect delegate to block '\(blockedTarget)'"
            )
        }

        // Blocks HTTPS-to-HTTP downgrade.
        let downgradeResponse = makeRedirectResponse(
            url: "https://radio1.example.com:8443/stream",
            statusCode: 302,
            location: "http://radio2.example.com:8000/stream"
        )
        let downgradeRequest = URLRequest(url: URL(string: "http://radio2.example.com:8000/stream")!)
        XCTAssertNil(
            delegate.resolveRedirect(
                taskIdentifier: 200,
                response: downgradeResponse,
                originalRequest: httpsInitial,
                newRequest: downgradeRequest
            )
        )

        // Allows public non-grid HTTP redirect and strips sensitive headers across hosts.
        var publicNext = URLRequest(url: URL(string: "http://radio2.example.com:8000/live")!)
        publicNext.setValue("Bearer secret-token", forHTTPHeaderField: "Authorization")
        publicNext.setValue("session=abc", forHTTPHeaderField: "Cookie")
        publicNext.setValue("Basic proxy-secret", forHTTPHeaderField: "Proxy-Authorization")
        publicNext.setValue("audio/mpeg", forHTTPHeaderField: "Accept")
        let publicResponse = makeRedirectResponse(
            url: "http://radio1.example.com:8000/stream",
            statusCode: 302,
            location: "http://radio2.example.com:8000/live"
        )
        let sanitized = delegate.resolveRedirect(
            taskIdentifier: 300,
            response: publicResponse,
            originalRequest: httpInitial,
            newRequest: publicNext
        )
        XCTAssertEqual(sanitized?.url?.absoluteString, "http://radio2.example.com:8000/live")
        XCTAssertNil(sanitized?.value(forHTTPHeaderField: "Authorization"))
        XCTAssertNil(sanitized?.value(forHTTPHeaderField: "Cookie"))
        XCTAssertNil(sanitized?.value(forHTTPHeaderField: "Proxy-Authorization"))
        XCTAssertEqual(sanitized?.value(forHTTPHeaderField: "Accept"), "audio/mpeg")

        // Stops after EndpointSecurityPolicy.maxRedirects (5) redirects.
        let hopResponse = makeRedirectResponse(
            url: "http://radio1.example.com:8000/hop",
            statusCode: 302,
            location: "http://radio2.example.com:8000/hop-next"
        )
        let hopRequest = URLRequest(url: URL(string: "http://radio2.example.com:8000/hop-next")!)
        for hop in 0 ..< EndpointSecurityPolicy.maxRedirects {
            XCTAssertNotNil(
                delegate.resolveRedirect(
                    taskIdentifier: 400,
                    response: hopResponse,
                    originalRequest: httpInitial,
                    newRequest: hopRequest
                ),
                "Expected hop \(hop + 1) to succeed"
            )
        }
        XCTAssertNil(
            delegate.resolveRedirect(
                taskIdentifier: 400,
                response: hopResponse,
                originalRequest: httpInitial,
                newRequest: hopRequest
            ),
            "Expected hop 6 to be blocked by maxRedirects"
        )

        // Session holder retains targetUrlValidator across policy updates and resets.
        let holder = EndpointPolicySessionHolder(
            policy: .publicOnly,
            targetUrlValidator: parcelValidator
        )
        let initialDelegate = holder.currentSession.delegate as? EndpointPolicyRedirectDelegate
        XCTAssertNotNil(initialDelegate?.targetUrlValidator)
        holder.updatePolicy(.allowLocal)
        let updatedDelegate = holder.currentSession.delegate as? EndpointPolicyRedirectDelegate
        XCTAssertNotNil(updatedDelegate?.targetUrlValidator)
        holder.resetAndInvalidate(policy: .publicOnly)
        let resetDelegate = holder.currentSession.delegate as? EndpointPolicyRedirectDelegate
        XCTAssertNotNil(resetDelegate?.targetUrlValidator)
    }
}

final class ParcelAudioHudDeclutterGatingTests: XCTestCase {
    private func presentation(
        _ state: ParcelAudioPlaybackState,
        validated: Bool = false,
        activeOnly: Bool = false
    ) -> ParcelAudioHudControlPresentation {
        ParcelAudioHudControlPolicy.presentation(
            playbackState: state,
            hasValidatedStream: validated,
            isParcelMuted: false,
            mainMuted: false,
            activeStreamOnly: activeOnly
        )
    }

    func testNoStreamStatesStayHidden() {
        // Declutter slice 1 (#2444): no permanent
        // no-stream music control in the normal HUD.
        XCTAssertFalse(presentation(.idle).isVisible)
        XCTAssertFalse(presentation(.stopped).isVisible)
    }

    func testAttentionStatesSurfaceWithoutValidatedStream() {
        // Android 256256ab: error / held streams surface
        // for recovery even when nothing is playing.
        XCTAssertTrue(
            presentation(.failed("boom")).isVisible
        )
        XCTAssertTrue(
            presentation(.blocked("ats")).isVisible
        )
        XCTAssertTrue(
            presentation(
                .awaitingConsent(host: "stream.example")
            ).isVisible
        )
        XCTAssertTrue(
            presentation(
                .pausedByFocus(.interruptionNeedsRecovery)
            ).isVisible
        )
        XCTAssertFalse(
            presentation(.failed("boom")).isActive
        )
        XCTAssertTrue(
            presentation(.failed("boom")).nextStreamEnabled
        )
    }

    func testZenActiveOnlyStillHidesAttentionStates() {
        // Zen is an explicit hide; only playing/loading
        // breaks through, as before.
        XCTAssertFalse(
            presentation(
                .failed("boom"), activeOnly: true
            ).isVisible
        )
        XCTAssertTrue(
            presentation(
                .playing, activeOnly: true
            ).isVisible
        )
        XCTAssertTrue(
            presentation(
                .stopped, validated: true
            ).isVisible
        )
    }
}

final class ParcelStreamMessageLabelsTests: XCTestCase {
    func testEnglishDefaultsMatchAndroid() {
        let labels = ParcelStreamMessageLabels.english
        XCTAssertEqual(labels.resolvingLabel(), "Resolving stream\u{2026}")
        XCTAssertEqual(
            labels.reconnectingLabel(attempt: 2, maxAttempts: 5),
            "Reconnecting (2/5)\u{2026}"
        )
        XCTAssertEqual(
            labels.offlineLabel(httpCode: 404),
            "Stream offline (HTTP 404)"
        )
        XCTAssertEqual(
            labels.accessDeniedLabel(httpCode: 403),
            "Stream access denied (HTTP 403)"
        )
        XCTAssertEqual(
            labels.unavailableLabel(httpCode: 503),
            "Stream unavailable (HTTP 503)"
        )
        XCTAssertEqual(
            labels.blockedNonPublicLabel(),
            "Blocked non-public stream URL"
        )
        XCTAssertEqual(
            labels.unsupportedUrlLabel(),
            "Unsupported stream URL (must be http:// or https://)"
        )
        XCTAssertEqual(
            labels.errorLabel(detail: "boom"), "Stream error: boom"
        )
        XCTAssertEqual(
            labels.statusLabel(detail: "Playing"),
            "Stream status: Playing"
        )
    }

    func testBrokenTemplatesDegradeToEnglish() {
        var labels = ParcelStreamMessageLabels.english
        labels.reconnecting = "Reconnecting"
        labels.offlineHttp = ""
        labels.resolving = "  "
        XCTAssertEqual(
            labels.reconnectingLabel(attempt: 1, maxAttempts: 3),
            "Reconnecting (1/3)\u{2026}"
        )
        XCTAssertEqual(
            labels.offlineLabel(httpCode: 500),
            "Stream offline (HTTP 500)"
        )
        XCTAssertEqual(labels.resolvingLabel(), "Resolving stream\u{2026}")
    }

    func testLocalizedTemplatesRenderPositionally() {
        var labels = ParcelStreamMessageLabels.english
        labels.reconnecting = "Wiederverbindung (%1$lld/%2$lld)\u{2026}"
        labels.errorDetail = "Streamfehler: %1$@"
        XCTAssertEqual(
            labels.reconnectingLabel(attempt: 3, maxAttempts: 4),
            "Wiederverbindung (3/4)\u{2026}"
        )
        XCTAssertEqual(labels.errorLabel(detail: "x"), "Streamfehler: x")
    }

    func testBlockedMappingInStatusLabel() {
        var labels = ParcelStreamStatusLabels(
            offMuted: "off", couldNotPlay: "could not",
            connecting: "connecting", playing: "playing",
            paused: "paused", idle: "idle"
        )
        labels.messageLabels.blockedNonPublic = "BLOCKED-NP"
        labels.messageLabels.unsupportedUrl = "UNSUPPORTED"
        XCTAssertEqual(
            ParcelAudioPlaybackState.blocked(
                "Blocked non-public endpoint (10.0.0.1) under "
                    + "public-only policy"
            ).localizedStatusLabel(enabled: true, labels: labels),
            "BLOCKED-NP"
        )
        XCTAssertEqual(
            ParcelAudioPlaybackState.blocked(
                "Blocked unsupported parcel audio stream URL."
            ).localizedStatusLabel(enabled: true, labels: labels),
            "UNSUPPORTED"
        )
        XCTAssertEqual(
            ParcelAudioPlaybackState.failed("raw detail")
                .localizedStatusLabel(enabled: true, labels: labels),
            "raw detail"
        )
        XCTAssertEqual(
            ParcelAudioPlaybackState.failed("  ")
                .localizedStatusLabel(enabled: true, labels: labels),
            "could not"
        )
    }
}

final class ParcelMediaFeedbackLabelsTests: XCTestCase {
    func testEnglishDefaultsMatchAndroid() {
        let labels = ParcelMediaFeedbackLabels.english
        XCTAssertEqual(labels.noneAvailable,
                       "No parcel media available")
        XCTAssertEqual(labels.opening, "Opening parcel media")
        XCTAssertEqual(labels.playing, "Playing parcel media")
        XCTAssertEqual(labels.stopped, "Stopped parcel media")
        XCTAssertEqual(labels.unableOpen,
                       "Unable to open parcel media")
    }

    func testToggleFeedback() {
        let labels = ParcelMediaFeedbackLabels.english
        XCTAssertEqual(
            labels.toggleFeedback(hasMedia: true, wasPlaying: true),
            "Stopped parcel media"
        )
        XCTAssertEqual(
            labels.toggleFeedback(hasMedia: true, wasPlaying: false),
            "Playing parcel media"
        )
        XCTAssertEqual(
            labels.toggleFeedback(hasMedia: false, wasPlaying: true),
            "No parcel media available"
        )
    }

    func testOpenAndNoMediaFeedback() {
        let labels = ParcelMediaFeedbackLabels.english
        XCTAssertEqual(labels.openFeedback(opened: true),
                       "Opening parcel media")
        XCTAssertEqual(labels.openFeedback(opened: false),
                       "Unable to open parcel media")
        XCTAssertEqual(
            labels.noMediaFeedback(parcelLabel: "Welcome Area"),
            "No media available on Welcome Area"
        )
    }

    func testEmptyMediaFeedbackHostWiring() {
        let labels = ParcelMediaFeedbackLabels.english
        XCTAssertEqual(
            labels.emptyMediaFeedback(
                parcelLabel: "Welcome Area"
            ),
            "No media available on Welcome Area"
        )
        XCTAssertEqual(
            labels.emptyMediaFeedback(parcelLabel: "  "),
            "No parcel media available"
        )
        XCTAssertEqual(
            labels.emptyMediaFeedback(parcelLabel: nil),
            "No parcel media available"
        )
    }

    func testPerFieldEnglishDegradation() {
        let labels = ParcelMediaFeedbackLabels(
            noMediaOnTemplate: "world_screen_parcel_media_no_media_on",
            noneAvailable: "  ",
            opening: "Ouverture du média de la parcelle",
            playing: "Lecture du média de la parcelle",
            stopped: "Média de la parcelle arrêté",
            unableOpen: "Impossible d'ouvrir le média de la parcelle"
        )
        XCTAssertEqual(
            labels.noMediaFeedback(parcelLabel: "X"),
            "No media available on X"
        )
        XCTAssertEqual(labels.noneAvailable,
                       "No parcel media available")
        XCTAssertEqual(labels.opening,
                       "Ouverture du média de la parcelle")
    }
}
