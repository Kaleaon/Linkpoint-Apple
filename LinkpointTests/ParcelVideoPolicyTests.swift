// ParcelVideoPolicyTests.swift — Pure-Swift unit and contract tests for
// in-app AVPlayer parcel video playback, audio focus yielding, and parcel
// media routing into SharedMediaSheetView.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class ParcelVideoPolicyTests: XCTestCase {
    // MARK: - Content Classification (Video vs Web)

    func testContentKindClassifiesHlsMp4MovAndQueryStreamsAsDirectVideo() throws {
        let hlsUrl = try XCTUnwrap(URL(string: "https://cdn.example.com/live/stream.m3u8"))
        let mp4Url = try XCTUnwrap(URL(string: "https://cdn.example.com/movies/intro.mp4"))
        let m4vUrl = try XCTUnwrap(URL(string: "https://cdn.example.com/movies/clip.m4v"))
        let movUrl = try XCTUnwrap(URL(string: "https://cdn.example.com/movies/reel.MOV"))
        let queryHls = try XCTUnwrap(URL(string: "https://cdn.example.com/watch?format=hls"))
        let mimeVideo = try XCTUnwrap(URL(string: "https://cdn.example.com/stream/12345"))

        XCTAssertEqual(ParcelMediaContentKind.classify(url: hlsUrl), .directVideo)
        XCTAssertEqual(ParcelMediaContentKind.classify(url: mp4Url), .directVideo)
        XCTAssertEqual(ParcelMediaContentKind.classify(url: m4vUrl), .directVideo)
        XCTAssertEqual(ParcelMediaContentKind.classify(url: movUrl), .directVideo)
        XCTAssertEqual(ParcelMediaContentKind.classify(url: queryHls), .directVideo)
        XCTAssertEqual(ParcelMediaContentKind.classify(url: mimeVideo, mimeType: "video/mp4"), .directVideo)
        XCTAssertEqual(
            ParcelMediaContentKind.classify(url: mimeVideo, mimeType: "application/vnd.apple.mpegurl; charset=utf-8"),
            .directVideo
        )
    }

    func testContentKindClassifiesHtmlAndGeneralUrlsAsWebPage() throws {
        let htmlUrl = try XCTUnwrap(URL(string: "https://gallery.example.com/index.html"))
        let rootUrl = try XCTUnwrap(URL(string: "https://example.com/"))

        XCTAssertEqual(ParcelMediaContentKind.classify(url: htmlUrl), .webPage)
        XCTAssertEqual(ParcelMediaContentKind.classify(url: rootUrl), .webPage)
        XCTAssertEqual(ParcelMediaContentKind.classify(url: rootUrl, mimeType: "text/html"), .webPage)
    }

    // MARK: - Audio Mute & Volume Coordination

    func testParcelVideoAudioPolicyRespectsMainMutedPerPlayerMuteAndAudioFocus() {
        var settings = SoundAudioSettings.default
        settings.mainMuted = false
        settings.mainVolume = 0.8
        settings.parcelStreamVolume = 0.5

        let gainedVolume = ParcelVideoAudioPolicy.effectiveVolume(
            settings: settings,
            mediaState: .gained,
            isVideoMuted: false
        )
        XCTAssertEqual(gainedVolume, 0.4, accuracy: 0.0001)
        XCTAssertFalse(
            ParcelVideoAudioPolicy.isEffectivelyMuted(
                settings: settings,
                mediaState: .gained,
                isVideoMuted: false
            )
        )

        let duckedVolume = ParcelVideoAudioPolicy.effectiveVolume(
            settings: settings,
            mediaState: .ducked,
            isVideoMuted: false
        )
        XCTAssertLessThan(duckedVolume, gainedVolume)
        XCTAssertGreaterThan(duckedVolume, 0.0)

        XCTAssertEqual(
            ParcelVideoAudioPolicy.effectiveVolume(
                settings: settings,
                mediaState: .paused,
                isVideoMuted: false
            ),
            0.0,
            accuracy: 0.0001
        )
        XCTAssertTrue(
            ParcelVideoAudioPolicy.isEffectivelyMuted(
                settings: settings,
                mediaState: .gained,
                isVideoMuted: true
            )
        )

        settings.mainMuted = true
        XCTAssertEqual(
            ParcelVideoAudioPolicy.effectiveVolume(
                settings: settings,
                mediaState: .gained,
                isVideoMuted: false
            ),
            0.0,
            accuracy: 0.0001
        )
        XCTAssertTrue(
            ParcelVideoAudioPolicy.isEffectivelyMuted(
                settings: settings,
                mediaState: .gained,
                isVideoMuted: false
            )
        )
    }

    // MARK: - Parcel Web Media Snapshot Builder

    func testParcelMediaSnapshotBuilderConstructsSingleFaceSnapshot() throws {
        let url = try XCTUnwrap(URL(string: "https://parcel.example.com/welcome"))
        let snapshot = ParcelMediaSnapshotBuilder.snapshot(title: "Welcome Hub", url: url)

        XCTAssertEqual(snapshot.objectName, "Welcome Hub")
        XCTAssertEqual(snapshot.faces.count, 1)
        XCTAssertEqual(snapshot.navigableFaces.first?.faceIndex, 0)
        XCTAssertEqual(snapshot.navigableFaces.first?.currentUrl, url.absoluteString)
        XCTAssertEqual(snapshot.navigableFaces.first?.homeUrl, url.absoluteString)
        XCTAssertEqual(snapshot.navigableFaces.first?.autoPlay, false)
        XCTAssertTrue(snapshot.hasMedia)

        let fallbackTitle = ParcelMediaSnapshotBuilder.snapshot(title: "   ", url: url)
        XCTAssertEqual(fallbackTitle.objectName, "Parcel Media")
    }

    // MARK: - Parcel Media Launch Policy

    func testLaunchPolicyBlocksEmptyOrWhitespaceUrls() {
        let nilDecision = ParcelMediaLaunchPolicy.resolve(
            rawUrl: nil,
            parcelDisplayName: "Welcome Hub",
            endpointPolicy: .publicOnly,
            preferences: .default
        )
        XCTAssertEqual(nilDecision, .blocked(reason: "No parcel media URL is set for this parcel."))

        let whitespaceDecision = ParcelMediaLaunchPolicy.resolve(
            rawUrl: "   ",
            parcelDisplayName: "Welcome Hub",
            endpointPolicy: .publicOnly,
            preferences: .default
        )
        XCTAssertEqual(whitespaceDecision, .blocked(reason: "No parcel media URL is set for this parcel."))
    }

    func testLaunchPolicyBlocksEndpointSecurityPolicyViolations() {
        let httpDecision = ParcelMediaLaunchPolicy.resolve(
            rawUrl: "http://cdn.example.com/live/stream.m3u8",
            parcelDisplayName: "Cinema Plaza",
            endpointPolicy: .publicOnly,
            preferences: .default
        )
        XCTAssertEqual(
            httpDecision,
            .blocked(reason: "Parcel media requires HTTPS; blocked 'http://' URL.")
        )

        let userInfoDecision = ParcelMediaLaunchPolicy.resolve(
            rawUrl: "https://user:pass@cdn.example.com/live/stream.m3u8",
            parcelDisplayName: "Cinema Plaza",
            endpointPolicy: .publicOnly,
            preferences: .default
        )
        XCTAssertEqual(
            userInfoDecision,
            .blocked(reason: "Blocked parcel media URL containing embedded credentials (userinfo).")
        )

        let loopbackDecision = ParcelMediaLaunchPolicy.resolve(
            rawUrl: "https://127.0.0.1/live/stream.m3u8",
            parcelDisplayName: "Cinema Plaza",
            endpointPolicy: .publicOnly,
            preferences: .default
        )
        switch loopbackDecision {
        case .blocked(let reason):
            XCTAssertFalse(reason.isEmpty)
        case .directVideo, .webPage:
            XCTFail("Expected loopback URL to be blocked under .publicOnly")
        }
    }

    func testLaunchPolicyBlocksDirectVideoOnBlockedDomains() {
        let preferences = SharedMediaPreferences(
            enabled: true,
            autoplayEnabled: false,
            allowedDomains: [],
            blockedDomains: ["ads.example.com", "*.blocked.example"]
        )

        let exactMatch = ParcelMediaLaunchPolicy.resolve(
            rawUrl: "https://ads.example.com/live/stream.m3u8",
            parcelDisplayName: "Cinema Plaza",
            endpointPolicy: .publicOnly,
            preferences: preferences
        )
        XCTAssertEqual(
            exactMatch,
            .blocked(reason: "Blocked media domain 'ads.example.com' in Sound & Media settings.")
        )

        let wildcardMatch = ParcelMediaLaunchPolicy.resolve(
            rawUrl: "https://cdn.blocked.example/movies/intro.mp4",
            parcelDisplayName: "Cinema Plaza",
            endpointPolicy: .publicOnly,
            preferences: preferences
        )
        XCTAssertEqual(
            wildcardMatch,
            .blocked(reason: "Blocked media domain 'cdn.blocked.example' in Sound & Media settings.")
        )
    }

    func testLaunchPolicyResolvesDirectVideoTargetsWithFallbackTitle() {
        let namedDecision = ParcelMediaLaunchPolicy.resolve(
            rawUrl: "https://cdn.example.com/live/stream.m3u8",
            parcelDisplayName: "Cinema Plaza",
            endpointPolicy: .publicOnly,
            preferences: .default
        )
        switch namedDecision {
        case .directVideo(let target):
            XCTAssertEqual(target.title, "Cinema Plaza")
            XCTAssertEqual(target.url.absoluteString, "https://cdn.example.com/live/stream.m3u8")
            XCTAssertEqual(target.verifiedHost, "cdn.example.com")
        case .webPage, .blocked:
            XCTFail("Expected directVideo launch decision")
        }

        let fallbackDecision = ParcelMediaLaunchPolicy.resolve(
            rawUrl: "https://cdn.example.com/movies/intro.mp4",
            parcelDisplayName: nil,
            endpointPolicy: .publicOnly,
            preferences: .default
        )
        switch fallbackDecision {
        case .directVideo(let target):
            XCTAssertEqual(target.title, "Parcel Video")
            XCTAssertEqual(target.url.absoluteString, "https://cdn.example.com/movies/intro.mp4")
            XCTAssertEqual(target.verifiedHost, "cdn.example.com")
        case .webPage, .blocked:
            XCTFail("Expected directVideo launch decision with fallback title")
        }
    }

    func testLaunchPolicyBlocksDisallowedWebUrls() {
        let disabledDecision = ParcelMediaLaunchPolicy.resolve(
            rawUrl: "https://gallery.example.com/index.html",
            parcelDisplayName: "Art Gallery",
            endpointPolicy: .publicOnly,
            preferences: SharedMediaPreferences(enabled: false)
        )
        XCTAssertEqual(disabledDecision, .blocked(reason: "Shared Media is disabled in Settings."))

        let blockedDomainDecision = ParcelMediaLaunchPolicy.resolve(
            rawUrl: "https://gallery.example.com/index.html",
            parcelDisplayName: "Art Gallery",
            endpointPolicy: .publicOnly,
            preferences: SharedMediaPreferences(blockedDomains: ["gallery.example.com"])
        )
        XCTAssertEqual(
            blockedDomainDecision,
            .blocked(reason: "Blocked 'gallery.example.com' by your Shared Media blocked domains list.")
        )
    }

    func testLaunchPolicyResolvesAllowedWebSnapshotsWithFallbackTitle() {
        let namedDecision = ParcelMediaLaunchPolicy.resolve(
            rawUrl: "https://gallery.example.com/index.html",
            parcelDisplayName: "Art Gallery",
            endpointPolicy: .publicOnly,
            preferences: .default
        )
        switch namedDecision {
        case .webPage(let snapshot):
            XCTAssertEqual(snapshot.objectName, "Art Gallery")
            XCTAssertEqual(snapshot.faces.count, 1)
            XCTAssertEqual(snapshot.navigableFaces.first?.currentUrl, "https://gallery.example.com/index.html")
            XCTAssertEqual(snapshot.navigableFaces.first?.homeUrl, "https://gallery.example.com/index.html")
            XCTAssertEqual(snapshot.navigableFaces.first?.autoPlay, false)
        case .directVideo, .blocked:
            XCTFail("Expected webPage launch decision")
        }

        let fallbackDecision = ParcelMediaLaunchPolicy.resolve(
            rawUrl: "https://gallery.example.com/welcome",
            parcelDisplayName: nil,
            endpointPolicy: .publicOnly,
            preferences: .default
        )
        switch fallbackDecision {
        case .webPage(let snapshot):
            XCTAssertEqual(snapshot.objectName, "Parcel Media")
            XCTAssertEqual(snapshot.navigableFaces.first?.currentUrl, "https://gallery.example.com/welcome")
        case .directVideo, .blocked:
            XCTFail("Expected webPage launch decision with fallback title")
        }
    }

    // MARK: - Static Wiring Contracts

    func testParcelInfoAndAudioControllerWireVideoPlayerAndAudioFocus() throws {
        let parcelInfo = try readRepoFile("Linkpoint/ParcelInfoView.swift")
        XCTAssertTrue(parcelInfo.contains("parcelVideoPlayerSheet("))
        XCTAssertTrue(parcelInfo.contains("ParcelMediaLaunchPolicy"))
        XCTAssertTrue(parcelInfo.contains("ParcelMediaContentKind"))
        XCTAssertTrue(parcelInfo.contains("SharedMediaSheetView"))
        XCTAssertTrue(parcelInfo.contains("setParcelVideoActive(true)"))
        XCTAssertTrue(parcelInfo.contains("parcel_media_open_button"))
        XCTAssertTrue(parcelInfo.contains("parcel_media_safari_button"))

        let videoSheet = try readRepoFile("Linkpoint/ParcelVideoPlayerSheetView.swift")
        XCTAssertTrue(videoSheet.contains("ParcelVideoAudioPolicy"))
        XCTAssertTrue(videoSheet.contains("setParcelVideoActive(false)"))
        XCTAssertTrue(videoSheet.contains("AVPlayerViewController"))
        XCTAssertTrue(videoSheet.contains("parcel_video_host_badge"))
        XCTAssertTrue(videoSheet.contains("parcel_video_mute_button"))
        XCTAssertTrue(videoSheet.contains("parcel_video_close_button"))

        let audioController = try readRepoFile("Linkpoint/ParcelAudioPlayerController.swift")
        XCTAssertTrue(audioController.contains("func setParcelVideoActive(_ active: Bool)"))
        XCTAssertTrue(audioController.contains("isPausedForParcelVideo"))
    }

    private func readRepoFile(_ relativePath: String) throws -> String {
        let testFileUrl = URL(fileURLWithPath: #filePath)
        let repoRoot = testFileUrl.deletingLastPathComponent().deletingLastPathComponent()
        let fileUrl = repoRoot.appendingPathComponent(relativePath)
        return try String(contentsOf: fileUrl, encoding: .utf8)
    }
}
