// ParcelAudioModel.swift — Pure-Swift parcel audio playback state, URL
// sanitization, and effective volume policy for `ParcelAudioPlayer`,
// `VoiceStore`, `SoundSettingsView`, and `ParcelInfoView`.
//
// Kept free of `AVFoundation` / `UIKit` imports so `LinkpointCore` stays
// buildable under `swift test` on Linux and macOS.

import Foundation

/// Playback lifecycle status for the active parcel's `musicUrl` audio stream.
enum ParcelAudioPlaybackStatus: Equatable, Sendable {
    case idle
    case buffering
    case playing
    case paused
    case suspended(AudioSuspensionReason)
    case failed(String)
}

/// Parsed live stream metadata (e.g. ICY `StreamTitle` or timed ID3/HLS tags)
/// for the active parcel audio stream.
struct ParcelAudioStreamMetadata: Equatable, Sendable {
    var trackTitle: String?
    var artist: String?
    var stationName: String?
    var rawStreamTitle: String?

    init(
        trackTitle: String? = nil,
        artist: String? = nil,
        stationName: String? = nil,
        rawStreamTitle: String? = nil
    ) {
        self.trackTitle = trackTitle
        self.artist = artist
        self.stationName = stationName
        self.rawStreamTitle = rawStreamTitle
    }

    static let empty = ParcelAudioStreamMetadata()

    /// True when at least a track title or artist name is available.
    var hasTrackInfo: Bool {
        trackTitle != nil || artist != nil
    }

    /// Single-line formatted readout (`"Artist — Title"` or single available field).
    var displayText: String? {
        if let artist, let trackTitle {
            return "\(artist) \u{2014} \(trackTitle)"
        }
        return trackTitle ?? artist
    }

    /// VoiceOver-friendly announcement describing track title and artist without raw URLs.
    var accessibilityDescription: String? {
        if let artist, let trackTitle {
            return "Now playing: \(trackTitle) by \(artist)"
        }
        if let trackTitle {
            return "Now playing: \(trackTitle)"
        }
        if let artist {
            return "Now playing: \(artist)"
        }
        return nil
    }
}

/// Observable snapshot of the parcel audio player surfaced via `VoiceStore`
/// to `ParcelInfoView` and audio controls.
struct ParcelAudioState: Equatable, Sendable {
    var streamURL: String?
    var status: ParcelAudioPlaybackStatus
    var mediaAudioState: MediaAudioState
    var suspensionReason: AudioSuspensionReason
    var effectiveVolume: Float
    var userRequestedPlayback: Bool
    var trackTitle: String?
    var artist: String?
    var stationName: String?
    var rawStreamTitle: String?

    init(
        streamURL: String?,
        status: ParcelAudioPlaybackStatus,
        mediaAudioState: MediaAudioState,
        suspensionReason: AudioSuspensionReason,
        effectiveVolume: Float,
        userRequestedPlayback: Bool,
        trackTitle: String? = nil,
        artist: String? = nil,
        stationName: String? = nil,
        rawStreamTitle: String? = nil
    ) {
        self.streamURL = streamURL
        self.status = status
        self.mediaAudioState = mediaAudioState
        self.suspensionReason = suspensionReason
        self.effectiveVolume = effectiveVolume
        self.userRequestedPlayback = userRequestedPlayback
        self.trackTitle = trackTitle
        self.artist = artist
        self.stationName = stationName
        self.rawStreamTitle = rawStreamTitle
    }

    static let idle = ParcelAudioState(
        streamURL: nil,
        status: .idle,
        mediaAudioState: .gained,
        suspensionReason: .none,
        effectiveVolume: 0.0,
        userRequestedPlayback: false,
        trackTitle: nil,
        artist: nil,
        stationName: nil,
        rawStreamTitle: nil
    )

    var streamMetadata: ParcelAudioStreamMetadata {
        ParcelAudioStreamMetadata(
            trackTitle: trackTitle,
            artist: artist,
            stationName: stationName,
            rawStreamTitle: rawStreamTitle
        )
    }

    var hasStream: Bool {
        ParcelAudioPolicy.sanitizedStreamURL(streamURL) != nil
    }

    var isPlaying: Bool {
        switch status {
        case .playing, .buffering:
            return true
        case .idle, .paused, .suspended, .failed:
            return false
        }
    }

    var isDucked: Bool {
        isPlaying && mediaAudioState == .ducked
    }

    var needsRecovery: Bool {
        switch suspensionReason {
        case .interruptionNeedsRecovery, .routeDeviceLost, .activationDenied:
            return hasStream && userRequestedPlayback
        case .none, .interruption, .backgrounded:
            return false
        }
    }

    var statusLabel: String {
        switch status {
        case .idle:
            return hasStream ? "Ready" : "No stream"
        case .buffering:
            return mediaAudioState == .ducked ? "Buffering (Ducked)" : "Buffering\u{2026}"
        case .playing:
            return mediaAudioState == .ducked
                ? "Playing (Ducked for Voice)"
                : "Playing"
        case .paused:
            return "Paused"
        case .suspended(let reason):
            switch reason {
            case .interruption:
                return "Paused (Audio Interrupted)"
            case .interruptionNeedsRecovery:
                return "Paused — Tap Resume Audio"
            case .routeDeviceLost:
                return "Paused (Headset Unplugged)"
            case .activationDenied:
                return "Paused (Audio Session Unavailable)"
            case .backgrounded:
                return "Paused (Background)"
            case .none:
                return "Paused"
            }
        case .failed(let message):
            return message.isEmpty ? "Stream Error" : "Error: \(message)"
        }
    }
}

/// Pure-Swift URL validation and volume calculation for parcel audio streams.
enum ParcelAudioPolicy {
    /// Returns a validated `http` or `https` URL for a parcel `musicUrl`,
    /// or `nil` when empty or invalid.
    static func sanitizedStreamURL(_ raw: String?) -> URL? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty,
              let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host,
              !host.isEmpty
        else {
            return nil
        }
        return url
    }

    /// Computes effective `AVPlayer.volume` in `[0.0, 1.0]` from
    /// `SoundAudioSettings` and `AudioFocusArbiter`'s `MediaAudioState`.
    /// - Master mute or `.paused` always yields `0.0`.
    /// - `.ducked` scales by `AudioFocusPolicy.duckVolumeMultiplier` (`0.2`).
    /// - `.gained` scales by `1.0`.
    static func effectiveVolume(
        settings: SoundAudioSettings,
        mediaState: MediaAudioState
    ) -> Float {
        let safe = settings.clamped()
        guard !safe.mainMuted else { return 0.0 }
        let base = Double(safe.mainVolume * safe.parcelStreamVolume)
        let scaled = base * mediaState.volumeScale
        guard scaled.isFinite else { return 0.0 }
        return Float(min(max(scaled, 0.0), 1.0))
    }

    /// Parses an ICY `StreamTitle` string (commonly `"Artist - Title"`) into
    /// trimmed artist and track title fields.
    ///
    /// - Splits on the first `" - "` separator so extra hyphens inside artist
    ///   names (e.g. `"Jean-Michel Jarre"`) or track titles (e.g. `"Oxygene - Part IV"`)
    ///   are preserved safely.
    /// - Preserves single-field titles when no `" - "` separator is present or
    ///   when one side is empty after trimming.
    /// - Returns empty track/artist fields for `nil`, empty, or whitespace-only inputs.
    static func parseIcyStreamTitle(
        _ rawStreamTitle: String?,
        stationName: String? = nil
    ) -> ParcelAudioStreamMetadata {
        let normalizedStation = normalizedMetadataField(stationName)
        guard let trimmed = normalizedMetadataField(rawStreamTitle) else {
            return ParcelAudioStreamMetadata(stationName: normalizedStation)
        }

        if let separatorRange = trimmed.range(of: " - ") {
            let left = normalizedMetadataField(String(trimmed[..<separatorRange.lowerBound]))
            let right = normalizedMetadataField(String(trimmed[separatorRange.upperBound...]))
            if let artist = left, let trackTitle = right {
                return ParcelAudioStreamMetadata(
                    trackTitle: trackTitle,
                    artist: artist,
                    stationName: normalizedStation,
                    rawStreamTitle: trimmed
                )
            }
            if let fallbackTitle = right ?? left {
                return ParcelAudioStreamMetadata(
                    trackTitle: fallbackTitle,
                    artist: nil,
                    stationName: normalizedStation,
                    rawStreamTitle: trimmed
                )
            }
        }

        return ParcelAudioStreamMetadata(
            trackTitle: trimmed,
            artist: nil,
            stationName: normalizedStation,
            rawStreamTitle: trimmed
        )
    }

    /// Combines timed metadata fields from ICY `StreamTitle` and/or separate
    /// common `title` and `artist` metadata items into a normalized snapshot.
    static func resolveStreamMetadata(
        rawStreamTitle: String?,
        title: String? = nil,
        artist: String? = nil,
        stationName: String? = nil
    ) -> ParcelAudioStreamMetadata {
        let normalizedStation = normalizedMetadataField(stationName)
        let normalizedArtist = normalizedMetadataField(artist)
        let normalizedTitle = normalizedMetadataField(title)

        if let raw = normalizedMetadataField(rawStreamTitle) {
            var parsed = parseIcyStreamTitle(raw, stationName: normalizedStation)
            if parsed.artist == nil, let normalizedArtist {
                parsed.artist = normalizedArtist
            }
            if parsed.trackTitle == nil, let normalizedTitle {
                parsed.trackTitle = normalizedTitle
            }
            return parsed
        }

        if let normalizedTitle, let normalizedArtist {
            return ParcelAudioStreamMetadata(
                trackTitle: normalizedTitle,
                artist: normalizedArtist,
                stationName: normalizedStation,
                rawStreamTitle: "\(normalizedArtist) - \(normalizedTitle)"
            )
        }

        if let normalizedTitle {
            return parseIcyStreamTitle(normalizedTitle, stationName: normalizedStation)
        }

        if let normalizedArtist {
            return ParcelAudioStreamMetadata(
                trackTitle: nil,
                artist: normalizedArtist,
                stationName: normalizedStation,
                rawStreamTitle: normalizedArtist
            )
        }

        return ParcelAudioStreamMetadata(stationName: normalizedStation)
    }

    private static func normalizedMetadataField(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty
        else {
            return nil
        }
        return trimmed
    }
}
