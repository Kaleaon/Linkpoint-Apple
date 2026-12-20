// Linkpoint for iOS — pure-Swift policy for in-app AVPlayer parcel video
// playback and parcel media routing into SharedMediaSheetView.
//
// Kept free of UIKit / AVFoundation / WebKit imports so `LinkpointCore`
// compiles cleanly under `swift test` on Linux and macOS.

import Foundation

/// Distinguishes direct video streams playable natively in `AVPlayer` from
/// general HTTPS web pages opened in `SharedMediaSheetView`.
public enum ParcelMediaContentKind: Equatable, Hashable, Sendable {
    case directVideo
    case webPage

    private static let directVideoExtensions: Set<String> = [
        "m3u8",
        "mp4",
        "m4v",
        "mov",
    ]

    private static let directVideoMimePrefixes: [String] = [
        "video/",
    ]

    private static let directVideoMimeTypes: Set<String> = [
        "application/vnd.apple.mpegurl",
        "application/x-mpegurl",
    ]

    /// Classifies a validated parcel media URL (and optional MIME type hint)
    /// into a native `AVPlayer` video stream vs an in-app web page.
    public static func classify(url: URL, mimeType: String? = nil) -> ParcelMediaContentKind {
        if let rawMime = mimeType?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased(),
            !rawMime.isEmpty {
            let baseMime = rawMime.split(separator: ";").first.map(String.init) ?? rawMime
            if directVideoMimeTypes.contains(baseMime)
                || directVideoMimePrefixes.contains(where: { baseMime.hasPrefix($0) }) {
                return .directVideo
            }
        }

        let pathExtension = url.pathExtension.lowercased()
        if directVideoExtensions.contains(pathExtension) {
            return .directVideo
        }

        if let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
           let queryItems = components.queryItems {
            for item in queryItems {
                let value = (item.value ?? "").lowercased()
                if value == "m3u8" || value == "hls" || value == "mp4" || value == "m4v" || value == "mov" {
                    return .directVideo
                }
            }
        }

        return .webPage
    }
}

/// Pure-Swift target model representing an active in-app `AVPlayer` parcel video session.
public struct ParcelVideoTarget: Identifiable, Equatable, Hashable, Sendable {
    public let id: UUID
    public let title: String
    public let url: URL
    public let verifiedHost: String

    public init(
        id: UUID = UUID(),
        title: String,
        url: URL,
        verifiedHost: String
    ) {
        self.id = id
        self.title = title
        self.url = url
        self.verifiedHost = verifiedHost
    }
}

/// Pure-Swift volume and mute coordination for in-app parcel video playback
/// driven by `SoundAudioSettings` and `MediaAudioState`.
enum ParcelVideoAudioPolicy {
    /// Computes the effective `AVPlayer.volume` in `[0.0, 1.0]` for parcel video.
    /// Respects master mute (`SoundAudioSettings.mainMuted`), per-player mute,
    /// `mainVolume`, `parcelStreamVolume`, and `MediaAudioState.volumeScale`.
    static func effectiveVolume(
        settings: SoundAudioSettings,
        mediaState: MediaAudioState,
        isVideoMuted: Bool
    ) -> Float {
        let clamped = settings.clamped()
        if clamped.mainMuted || isVideoMuted {
            return 0.0
        }
        let raw = Float(Double(clamped.mainVolume * clamped.parcelStreamVolume) * mediaState.volumeScale)
        guard raw.isFinite else { return 0.0 }
        return min(max(raw, 0.0), 1.0)
    }

    /// True when parcel video audio should be muted (either by master mute,
    /// per-player mute, or paused audio-focus state).
    static func isEffectivelyMuted(
        settings: SoundAudioSettings,
        mediaState: MediaAudioState,
        isVideoMuted: Bool
    ) -> Bool {
        effectiveVolume(
            settings: settings,
            mediaState: mediaState,
            isVideoMuted: isVideoMuted
        ) <= 0.0
    }
}

/// Builds a single-face `ObjectMediaSnapshot` for a validated parcel web URL so
/// `ParcelInfoView` can reuse `SharedMediaSheetView` (isolated per-grid `WKWebView`).
public enum ParcelMediaSnapshotBuilder {
    public static func snapshot(
        title: String,
        url: URL,
        objectId: UUID = UUID()
    ) -> ObjectMediaSnapshot {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let displayTitle = trimmedTitle.isEmpty ? "Parcel Media" : trimmedTitle
        let face = ObjectMediaFace(
            faceIndex: 0,
            currentUrl: url.absoluteString,
            homeUrl: url.absoluteString,
            autoPlay: false,
            controls: .standard
        )
        return ObjectMediaSnapshot(
            objectId: objectId,
            localId: 0,
            objectName: displayTitle,
            faces: [face]
        )
    }
}

/// Pure-Swift resolution outcome for launching parcel media from either
/// `ParcelInfoView` or an in-world click action in `WorldViewportHostView`.
public enum ParcelMediaLaunchDecision: Equatable, Sendable {
    case directVideo(ParcelVideoTarget)
    case webPage(ObjectMediaSnapshot)
    case blocked(reason: String)
}

/// Pure-Swift launch policy that validates a parcel media URL, classifies it as
/// direct video vs web page, applies blocked-domain and `SharedMediaUrlValidator`
/// checks, and builds the corresponding launch target or error message.
public enum ParcelMediaLaunchPolicy {
    public static func resolve(
        rawUrl: String?,
        parcelDisplayName: String?,
        endpointPolicy: EndpointSecurityPolicy,
        preferences: SharedMediaPreferences
    ) -> ParcelMediaLaunchDecision {
        let validation = ParcelMediaUrlValidation.validate(
            rawUrl,
            policy: endpointPolicy
        )
        switch validation {
        case .allowed(let url, let host):
            switch ParcelMediaContentKind.classify(url: url) {
            case .directVideo:
                let isBlockedHost = preferences.blockedDomains.contains { pattern in
                    SharedMediaDomainMatcher.matches(url: url, pattern: pattern)
                }
                if isBlockedHost {
                    return .blocked(
                        reason: "Blocked media domain '\(host)' in Sound & Media settings."
                    )
                }
                return .directVideo(
                    ParcelVideoTarget(
                        title: parcelDisplayName ?? "Parcel Video",
                        url: url,
                        verifiedHost: host
                    )
                )
            case .webPage:
                let webDecision = SharedMediaUrlValidator.validate(
                    url.absoluteString,
                    face: nil,
                    endpointPolicy: endpointPolicy,
                    preferences: preferences
                )
                switch webDecision {
                case .allowed(let validatedUrl, _):
                    return .webPage(
                        ParcelMediaSnapshotBuilder.snapshot(
                            title: parcelDisplayName ?? "Parcel Media",
                            url: validatedUrl
                        )
                    )
                case .blocked(let reason):
                    return .blocked(reason: reason)
                }
            }
        case .blocked(let reason):
            return .blocked(reason: reason)
        case .empty:
            return .blocked(reason: "No parcel media URL is set for this parcel.")
        }
    }
}
