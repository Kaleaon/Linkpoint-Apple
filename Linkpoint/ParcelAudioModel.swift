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

/// Observable snapshot of the parcel audio player surfaced via `VoiceStore`
/// to `ParcelInfoView` and audio controls.
struct ParcelAudioState: Equatable, Sendable {
    var streamURL: String?
    var status: ParcelAudioPlaybackStatus
    var mediaAudioState: MediaAudioState
    var suspensionReason: AudioSuspensionReason
    var effectiveVolume: Float
    var userRequestedPlayback: Bool

    static let idle = ParcelAudioState(
        streamURL: nil,
        status: .idle,
        mediaAudioState: .gained,
        suspensionReason: .none,
        effectiveVolume: 0.0,
        userRequestedPlayback: false
    )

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
}
