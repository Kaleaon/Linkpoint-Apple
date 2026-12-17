// LinkpointTests — Pure-Swift unit tests for Shared Media & parcel video
// policy, ObjectMedia LLSD XML codec, URL allowlist/blocklist validation,
// content-kind routing, audio mute coordination, HUD dismissal order, and
// static UI/security contract guardrails.

import Foundation
@testable import LinkpointCore
import XCTest

final class SharedMediaPolicyTests: XCTestCase {
    // MARK: - Content Kind Classification

    func testParcelMediaContentKindRoutesVideoToAvPlayerAndWebToSheet() throws {
        let hls = try XCTUnwrap(URL(string: "https://cdn.example.com/live/stage.m3u8"))
        let mp4 = try XCTUnwrap(URL(string: "https://cdn.example.com/movies/show.mp4"))
        let m4v = try XCTUnwrap(URL(string: "https://cdn.example.com/movies/clip.m4v"))
        let mov = try XCTUnwrap(URL(string: "https://cdn.example.com/movies/trailer.MOV"))
        let web = try XCTUnwrap(URL(string: "https://kiosk.example.com/store?page=1"))

        XCTAssertEqual(ParcelMediaContentKind.classify(url: hls), .directVideo)
        XCTAssertEqual(ParcelMediaContentKind.classify(url: mp4), .directVideo)
        XCTAssertEqual(ParcelMediaContentKind.classify(url: m4v), .directVideo)
        XCTAssertEqual(ParcelMediaContentKind.classify(url: mov), .directVideo)
        XCTAssertEqual(ParcelMediaContentKind.classify(url: web), .webPage)
        XCTAssertEqual(
            ParcelMediaContentKind.classify(url: web, mimeType: "application/vnd.apple.mpegurl"),
            .directVideo
        )
    }

    // MARK: - Host Matcher & Allowlist / Blocklist Validation

    func testHostMatcherSupportsExactAndWildcardPatterns() {
        XCTAssertTrue(SharedMediaHostMatcher.host("kiosk.example.com", matchesPattern: "kiosk.example.com"))
        XCTAssertTrue(SharedMediaHostMatcher.host("kiosk.example.com", matchesPattern: "*.example.com"))
        XCTAssertTrue(SharedMediaHostMatcher.host("example.com", matchesPattern: "*.example.com"))
        XCTAssertFalse(SharedMediaHostMatcher.host("evil-example.com", matchesPattern: "*.example.com"))
        XCTAssertEqual(
            SharedMediaHostMatcher.normalizePattern("  HTTPS://Kiosk.Example.COM/path "),
            "kiosk.example.com"
        )
    }

    func testParcelMediaUrlValidationEnforcesHttpsCredentialsPrivateHostsAndFilterLists() {
        let blockFilter = ParcelMediaHostFilter(
            filterEnabled: false,
            allowedHosts: [],
            blockedHosts: ["blocked.example.org", "*.ads.example.net"]
        )

        // HTTP rejected
        if case .blocked(let reason) = ParcelMediaUrlValidation.validate(
            "http://stream.example.org/live.m3u8",
            policy: .publicOnly,
            hostFilter: blockFilter,
            source: .sharedMedia
        ) {
            XCTAssertTrue(reason.contains("HTTPS"))
        } else {
            XCTFail("Expected HTTP URL to be blocked")
        }

        // Embedded credentials rejected
        if case .blocked(let reason) = ParcelMediaUrlValidation.validate(
            "https://user:pass@stream.example.org/live.m3u8",
            policy: .publicOnly,
            hostFilter: blockFilter,
            source: .sharedMedia
        ) {
            XCTAssertTrue(reason.lowercased().contains("credentials") || reason.lowercased().contains("userinfo"))
        } else {
            XCTFail("Expected URL with embedded credentials to be blocked")
        }

        // Private host rejected
        if case .blocked = ParcelMediaUrlValidation.validate(
            "https://192.168.1.50/kiosk",
            policy: .publicOnly,
            hostFilter: blockFilter,
            source: .sharedMedia
        ) {
            // Expected
        } else {
            XCTFail("Expected private IP host to be blocked")
        }

        // Blocklist host rejected
        if case .blocked(let reason) = ParcelMediaUrlValidation.validate(
            "https://tracker.ads.example.net/banner",
            policy: .publicOnly,
            hostFilter: blockFilter,
            source: .sharedMedia
        ) {
            XCTAssertTrue(reason.lowercased().contains("blocklist"))
        } else {
            XCTFail("Expected blocklisted host to be blocked")
        }

        // Allowlist filtering requires approval for unlisted hosts and allows matching hosts
        let allowFilter = ParcelMediaHostFilter(
            filterEnabled: true,
            allowedHosts: ["*.trusted-venue.example"],
            blockedHosts: [],
            sessionAllowedHosts: ["once.example.org"]
        )

        if case .allowed(_, let host) = ParcelMediaUrlValidation.evaluate(
            "https://video.trusted-venue.example/live.m3u8",
            policy: .publicOnly,
            hostFilter: allowFilter,
            source: .parcelMedia
        ) {
            XCTAssertEqual(host, "video.trusted-venue.example")
        } else {
            XCTFail("Expected wildcard-allowlisted host to be allowed")
        }

        if case .allowed(_, let host) = ParcelMediaUrlValidation.evaluate(
            "https://once.example.org/kiosk",
            policy: .publicOnly,
            hostFilter: allowFilter,
            source: .sharedMedia
        ) {
            XCTAssertEqual(host, "once.example.org")
        } else {
            XCTFail("Expected session-allowed host to be allowed")
        }

        if case .requiresUserApproval(_, let host, _) = ParcelMediaUrlValidation.evaluate(
            "https://unknown.example.com/page",
            policy: .publicOnly,
            hostFilter: allowFilter,
            source: .sharedMedia
        ) {
            XCTAssertEqual(host, "unknown.example.com")
        } else {
            XCTFail("Expected unlisted host to require user approval when filter is enabled")
        }
    }

    // MARK: - ObjectMedia LLSD XML Codec

    func testObjectMediaLlsdCodecEncodesRequestAndParsesFaceMetadata() throws {
        let objectId = UUID()
        let requestXml = String(decoding: ObjectMediaLlsdCodec.encodeGetRequest(objectId: objectId), as: UTF8.self)
        XCTAssertTrue(requestXml.contains("<key>verb</key><string>GET</string>"))
        XCTAssertTrue(requestXml.contains("<key>object_id</key><uuid>\(objectId.uuidString.lowercased())</uuid>"))

        let responseXml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <llsd>
          <map>
            <key>object_id</key><uuid>\(objectId.uuidString.lowercased())</uuid>
            <key>media_version</key><string>x-mv:0000000001/1234</string>
            <key>object_media_data</key>
            <array>
              <undef />
              <map>
                <key>current_url</key><string>https://kiosk.example.com/catalog</string>
                <key>home_url</key><string>https://kiosk.example.com/home</string>
                <key>auto_play</key><boolean>1</boolean>
                <key>auto_loop</key><boolean>0</boolean>
                <key>controls</key><integer>1</integer>
                <key>perms_interact</key><integer>7</integer>
                <key>perms_control</key><integer>3</integer>
                <key>whitelist_enable</key><boolean>1</boolean>
                <key>whitelist</key>
                <array>
                  <string>https://kiosk.example.com/*</string>
                </array>
              </map>
            </array>
          </map>
        </llsd>
        """
        let data = try XCTUnwrap(responseXml.data(using: .utf8))
        let record = try XCTUnwrap(
            ObjectMediaLlsdCodec.parseResponse(from: data, fallbackObjectId: UUID())
        )
        XCTAssertEqual(record.objectId, objectId)
        XCTAssertEqual(record.mediaVersion, "x-mv:0000000001/1234")

        let face = try XCTUnwrap(record.face(at: 1))
        XCTAssertEqual(face.currentUrl, "https://kiosk.example.com/catalog")
        XCTAssertEqual(face.homeUrl, "https://kiosk.example.com/home")
        XCTAssertEqual(face.controls, .mini)
        XCTAssertTrue(face.autoPlay)
        XCTAssertEqual(face.permsInteract, 7)
        XCTAssertEqual(face.permsControl, 3)
        XCTAssertTrue(face.whitelistEnable)
        XCTAssertEqual(face.whitelist, ["https://kiosk.example.com/*"])

        // Fallback to first face with URL works for HUD taps targeting face 0
        let fallbackFace = try XCTUnwrap(record.face(at: 0, fallbackToFirstWithUrl: true))
        XCTAssertEqual(fallbackFace.faceIndex, 1)
    }

    // MARK: - Settings Defaults, Persistence & Audio Mute Coordination

    func testSoundAudioSettingsAutoplayDefaultsOffAndPersistsMediaPreferences() {
        let suiteName = "SharedMediaPolicyTests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            XCTFail("Failed to create isolated UserDefaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let initial = SoundAudioSettingsStore.load(defaults: defaults)
        XCTAssertTrue(initial.sharedMediaEnabled)
        XCTAssertFalse(initial.autoplayMedia, "Autoplay must default to off for IP/privacy protection")
        XCTAssertFalse(initial.mediaFilterEnabled)
        XCTAssertTrue(initial.mediaAllowedHosts.isEmpty)
        XCTAssertTrue(initial.mediaBlockedHosts.isEmpty)

        var updated = initial
        updated.sharedMediaEnabled = false
        updated.autoplayMedia = true
        updated.mediaFilterEnabled = true
        updated.mediaAllowedHosts = ["  HTTPS://Club.Example.COM/live ", "*.venue.example"]
        updated.mediaBlockedHosts = ["Tracker.Example.NET"]

        SoundAudioSettingsStore.save(updated, defaults: defaults)
        let loaded = SoundAudioSettingsStore.load(defaults: defaults)

        XCTAssertFalse(loaded.sharedMediaEnabled)
        XCTAssertTrue(loaded.autoplayMedia)
        XCTAssertTrue(loaded.mediaFilterEnabled)
        XCTAssertEqual(loaded.mediaAllowedHosts, ["club.example.com", "*.venue.example"])
        XCTAssertEqual(loaded.mediaBlockedHosts, ["tracker.example.net"])
    }

    func testMainMutedSilencesBothParcelVideoAndSharedMedia() {
        var settings = SoundAudioSettings.default
        settings.mainVolume = 0.8
        settings.parcelStreamVolume = 0.5
        settings.mainMuted = false

        XCTAssertEqual(
            SharedMediaAudioPolicy.effectiveVideoVolume(settings: settings, mediaState: .gained, videoMuted: false),
            0.4,
            accuracy: 0.001
        )
        XCTAssertFalse(SharedMediaAudioPolicy.isSharedMediaMuted(settings: settings, sheetMuted: false))

        settings.mainMuted = true
        XCTAssertEqual(
            SharedMediaAudioPolicy.effectiveVideoVolume(settings: settings, mediaState: .gained, videoMuted: false),
            0.0,
            accuracy: 0.0001
        )
        XCTAssertTrue(SharedMediaAudioPolicy.isSharedMediaMuted(settings: settings, sheetMuted: false))
    }

    // MARK: - HUD Overlay Dismissal Order & Inset Surface Contract

    func testSharedMediaOverlayFollowsDismissalOrderZenResetAndInsetContract() {
        XCTAssertEqual(SharedMediaOverlayCoordinator.insetSurface, .sharedMediaSheet)
        XCTAssertTrue(SharedMediaOverlayCoordinator.insetSurface.requiresKeyboardAvoidance)
        XCTAssertTrue(SharedMediaOverlayCoordinator.insetSurface.requiresBottomSafeArea)

        var state = SharedMediaOverlayCoordinator.overlayState(
            activeTool: .toolsMenu,
            hasSelectedPick: true,
            hasSharedMediaTarget: true
        )
        XCTAssertEqual(state.topOverlay, .sharedMedia)

        state = state.dismissTopOverlay()
        XCTAssertFalse(state.hasSharedMediaTarget)
        XCTAssertEqual(state.topOverlay, .selectedPick)

        let zenReset = SharedMediaOverlayCoordinator.overlayState(
            activeTool: .toolsMenu,
            hasSelectedPick: true,
            hasSharedMediaTarget: true
        ).resetForZenMode()
        XCTAssertFalse(zenReset.hasSharedMediaTarget)
        XCTAssertFalse(zenReset.anyTransientOverlayOpen)

        let surfaces = SharedMediaOverlayCoordinator.modalSurfaces(
            hasSelectedPick: false,
            hasSharedMediaTarget: true
        )
        XCTAssertTrue(surfaces.sharedMediaTarget)
        XCTAssertTrue(surfaces.anyBlocking)
        XCTAssertTrue(
            SharedMediaOverlayCoordinator.anySheetOrPickExpanded(
                camControlsExpanded: false,
                activeToolPresent: false,
                pickPresent: false,
                sharedMediaPresent: true
            )
        )
    }

    // MARK: - Static Guardrails

    private static var repositoryRootDirectory: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private func readRepoFile(_ relativePath: String) throws -> String {
        let url = Self.repositoryRootDirectory.appendingPathComponent(relativePath)
        return try String(contentsOf: url, encoding: .utf8)
    }

    func testSharedMediaSheetUsesEphemeralDataStoreAndNeverReusesJoinWebView() throws {
        let sheetSource = try readRepoFile("Linkpoint/SharedMediaSheetView.swift")
        XCTAssertTrue(sheetSource.contains("WKWebsiteDataStore.nonPersistent()"))
        XCTAssertFalse(sheetSource.contains("JoinWebView"))
        XCTAssertTrue(sheetSource.contains("AVPlayerViewController"))
        XCTAssertTrue(sheetSource.contains("shared_media_back_button"))
        XCTAssertTrue(sheetSource.contains("shared_media_forward_button"))
        XCTAssertTrue(sheetSource.contains("shared_media_reload_button"))
        XCTAssertTrue(sheetSource.contains("shared_media_home_button"))
        XCTAssertTrue(sheetSource.contains("shared_media_mute_button"))
        XCTAssertTrue(sheetSource.contains("shared_media_close_button"))
        XCTAssertTrue(sheetSource.contains("shared_media_host_badge"))

        let soundSettings = try readRepoFile("Linkpoint/SoundSettingsView.swift")
        XCTAssertTrue(soundSettings.contains("L10n.Settings.sharedMedia"))
        XCTAssertTrue(soundSettings.contains("L10n.Settings.autoplayMedia"))

        let parcelInfo = try readRepoFile("Linkpoint/ParcelInfoView.swift")
        XCTAssertTrue(parcelInfo.contains("ParcelVideoPlayerSheetView"))
        XCTAssertTrue(parcelInfo.contains("SharedMediaSheetView"))
        XCTAssertTrue(parcelInfo.contains("SFSafariViewController"))
    }
}
