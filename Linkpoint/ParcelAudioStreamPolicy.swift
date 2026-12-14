// Linkpoint for iOS — pure-Swift parcel music stream policy, URL validation,
// volume math, and AudioFocusArbiter integration state machine.
//
// Kept strictly free of AVFoundation / UIKit / SwiftUI imports so
// `LinkpointCore` compiles and passes `swift test` on Linux and macOS.

import Foundation

/// Result of validating a Second Life parcel `musicUrl` string.
enum ParcelAudioStreamURLValidation: Equatable, Sendable {
    /// No stream URL is configured on the parcel (`nil` or whitespace-only).
    case empty
    /// Valid HTTP or HTTPS stream URL normalized for `AVPlayer`.
    case valid(URL)
    /// Malformed or unsupported scheme with a user-facing reason.
    case invalid(String)
}

/// Playback lifecycle state for the parcel music stream player.
enum ParcelAudioStreamState: Equatable, Sendable {
    case idle
    case loading
    case playing
    case paused
    case failed(String)

    var isActive: Bool {
        switch self {
        case .loading, .playing:
            return true
        case .idle, .paused, .failed:
            return false
        }
    }

    var errorMessage: String? {
        if case .failed(let message) = self {
            return message
        }
        return nil
    }
}

/// Immutable UI-facing snapshot published by `ParcelAudioStreamPlayer` into
/// `VoiceStore` for `SoundSettingsView` and `ParcelInfoView`.
struct ParcelAudioStreamSnapshot: Equatable, Sendable {
    let rawURL: String?
    let normalizedURL: String?
    let state: ParcelAudioStreamState
    let mediaAudioState: MediaAudioState
    let suspensionReason: AudioSuspensionReason
    let effectiveVolume: Float
    let parcelMusicEnabled: Bool

    static let idle = ParcelAudioStreamSnapshot(
        rawURL: nil,
        normalizedURL: nil,
        state: .idle,
        mediaAudioState: .gained,
        suspensionReason: .none,
        effectiveVolume: 0.0,
        parcelMusicEnabled: true
    )

    var hasStreamURL: Bool {
        guard let rawURL else { return false }
        return !rawURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var isDucked: Bool {
        state.isActive && mediaAudioState == .ducked
    }

    var isSuspendedByFocusLoss: Bool {
        suspensionReason == .interruption
            || suspensionReason == .interruptionNeedsRecovery
            || suspensionReason == .routeDeviceLost
            || suspensionReason == .activationDenied
    }

    var errorMessage: String? {
        state.errorMessage
    }

    var canPlay: Bool {
        guard hasStreamURL, parcelMusicEnabled else { return false }
        switch state {
        case .idle, .paused, .failed:
            return true
        case .loading, .playing:
            return false
        }
    }

    var canPause: Bool {
        state.isActive
    }

    /// Human-readable live playback status label for `SoundSettingsView`
    /// and `ParcelInfoView`.
    var statusLabel: String {
        if !parcelMusicEnabled {
            return "Off"
        }
        if !hasStreamURL {
            return "No parcel stream"
        }
        switch state {
        case .idle:
            return "Ready"
        case .loading:
            return isDucked ? "Buffering (ducked)" : "Buffering…"
        case .playing:
            return isDucked ? "Playing (ducked)" : "Playing"
        case .paused:
            switch suspensionReason {
            case .routeDeviceLost:
                return "Paused (audio output disconnected)"
            case .interruption, .interruptionNeedsRecovery:
                return "Paused (interrupted)"
            case .activationDenied:
                return "Paused (audio unavailable)"
            case .none:
                return "Paused"
            }
        case .failed:
            return "Unavailable"
        }
    }
}

/// Pure-Swift validation, volume calculation, and state-transition helpers
/// for parcel music stream playback.
enum ParcelAudioStreamPolicy {
    static let allowedSchemes: Set<String> = ["http", "https"]

    /// Validates and normalizes a raw parcel `musicUrl`.
    /// Accepts `http://` and `https://` URLs with a non-empty host.
    static func validateStreamURL(_ rawURL: String?) -> ParcelAudioStreamURLValidation {
        guard let rawURL else { return .empty }
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .empty }

        guard let components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              !scheme.isEmpty else {
            return .invalid("Invalid stream URL format.")
        }

        guard allowedSchemes.contains(scheme) else {
            return .invalid("Unsupported stream scheme '\(scheme)'. Only HTTP and HTTPS streams are supported.")
        }

        guard let host = components.host?.trimmingCharacters(in: .whitespacesAndNewlines),
              !host.isEmpty else {
            return .invalid("Stream URL is missing a host address.")
        }

        guard let url = components.url else {
            return .invalid("Invalid stream URL format.")
        }

        return .valid(url)
    }

    /// Computes effective `AVPlayer.volume` in `[0.0, 1.0]` from
    /// `SoundAudioSettings` and `MediaAudioState.volumeScale`.
    /// Returns `0.0` when muted, disabled, or paused by audio focus.
    static func effectiveVolume(
        settings: SoundAudioSettings,
        mediaState: MediaAudioState
    ) -> Float {
        let safe = settings.clamped()
        guard !safe.mainMuted, safe.parcelStreamEnabled else {
            return 0.0
        }
        let scale = mediaState.volumeScale
        guard scale.isFinite, scale > 0.0 else {
            return 0.0
        }
        let raw = Double(safe.mainVolume) * Double(safe.parcelStreamVolume) * scale
        guard raw.isFinite else { return 0.0 }
        return Float(min(max(raw, 0.0), 1.0))
    }

    /// Formats a user-facing stream error message from a raw failure reason.
    static func formattedErrorMessage(_ rawReason: String?) -> String {
        let trimmed = rawReason?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty {
            return "Unable to play parcel audio stream."
        }
        return trimmed
    }
}

/// Side effects emitted by `ParcelAudioStreamStateMachine` for `AVPlayer`
/// and `AvAudioSessionCoordinator`.
enum ParcelAudioStreamCommand: Equatable, Sendable {
    case loadAndPlay(URL)
    case resumePlayback
    case pausePlayback
    case stopAndClearItem
    case setVolume(Float)
    case setMediaFocusWanted(Bool)
    case requestExplicitFocusRecovery
}

/// Pure-Swift deterministic state machine unifying parcel URL changes,
/// user settings, manual Play/Pause, player status callbacks, and
/// `AudioFocusArbiter` transitions. Exercised directly under `swift test`.
struct ParcelAudioStreamStateMachine: Equatable {
    private(set) var rawURL: String?
    private(set) var activeURL: URL?
    private(set) var settings: SoundAudioSettings
    private(set) var state: ParcelAudioStreamState = .idle
    private(set) var mediaAudioState: MediaAudioState = .gained
    private(set) var suspensionReason: AudioSuspensionReason = .none
    private(set) var userPaused: Bool = false
    private(set) var generation: Int = 0

    init(settings: SoundAudioSettings = .default) {
        self.settings = settings.clamped()
    }

    var snapshot: ParcelAudioStreamSnapshot {
        ParcelAudioStreamSnapshot(
            rawURL: rawURL,
            normalizedURL: activeURL?.absoluteString,
            state: state,
            mediaAudioState: mediaAudioState,
            suspensionReason: suspensionReason,
            effectiveVolume: ParcelAudioStreamPolicy.effectiveVolume(
                settings: settings,
                mediaState: mediaAudioState
            ),
            parcelMusicEnabled: settings.parcelStreamEnabled
        )
    }

    func acceptsCallback(generation callbackGeneration: Int) -> Bool {
        callbackGeneration == generation
    }

    /// Handles a parcel `musicUrl` update (entering/leaving a parcel or stream change).
    mutating func updateParcelStream(rawURL nextRawURL: String?) -> [ParcelAudioStreamCommand] {
        let normalizedRaw = nextRawURL?.trimmingCharacters(in: .whitespacesAndNewlines)
        let currentRaw = rawURL?.trimmingCharacters(in: .whitespacesAndNewlines)
        if normalizedRaw == currentRaw {
            return []
        }

        generation += 1
        rawURL = nextRawURL
        userPaused = false
        suspensionReason = .none

        switch ParcelAudioStreamPolicy.validateStreamURL(nextRawURL) {
        case .empty:
            activeURL = nil
            state = .idle
            return [.stopAndClearItem, .setMediaFocusWanted(false)]

        case .invalid(let reason):
            activeURL = nil
            state = .failed(reason)
            return [.stopAndClearItem, .setMediaFocusWanted(false)]

        case .valid(let url):
            activeURL = url
            guard settings.parcelStreamEnabled else {
                state = .idle
                return [.stopAndClearItem, .setMediaFocusWanted(false)]
            }
            state = .loading
            let volume = ParcelAudioStreamPolicy.effectiveVolume(
                settings: settings,
                mediaState: mediaAudioState
            )
            return [
                .setMediaFocusWanted(true),
                .setVolume(volume),
                .loadAndPlay(url),
            ]
        }
    }

    /// Handles `SoundAudioSettings` updates (master mute, volume sliders, parcel music toggle).
    mutating func applySoundAudioSettings(_ nextSettings: SoundAudioSettings) -> [ParcelAudioStreamCommand] {
        let clamped = nextSettings.clamped()
        let wasEnabled = settings.parcelStreamEnabled
        settings = clamped

        if !clamped.parcelStreamEnabled {
            if state != .idle || activeURL != nil {
                generation += 1
                state = .idle
                return [.stopAndClearItem, .setMediaFocusWanted(false)]
            }
            return []
        }

        // Re-enabled while standing on a parcel with a valid URL.
        if !wasEnabled, clamped.parcelStreamEnabled, !userPaused {
            if let url = activeURL {
                generation += 1
                state = .loading
                let volume = ParcelAudioStreamPolicy.effectiveVolume(
                    settings: settings,
                    mediaState: mediaAudioState
                )
                return [
                    .setMediaFocusWanted(true),
                    .setVolume(volume),
                    .loadAndPlay(url),
                ]
            } else if case .invalid(let reason) = ParcelAudioStreamPolicy.validateStreamURL(rawURL) {
                state = .failed(reason)
                return []
            }
        }

        let volume = ParcelAudioStreamPolicy.effectiveVolume(
            settings: settings,
            mediaState: mediaAudioState
        )
        return [.setVolume(volume)]
    }

    /// Handles explicit Play tap from UI (invokes `explicitRecovery()` if suspended).
    mutating func play() -> [ParcelAudioStreamCommand] {
        guard settings.parcelStreamEnabled else { return [] }

        switch ParcelAudioStreamPolicy.validateStreamURL(rawURL) {
        case .empty:
            activeURL = nil
            state = .idle
            return []
        case .invalid(let reason):
            activeURL = nil
            state = .failed(reason)
            return [.stopAndClearItem, .setMediaFocusWanted(false)]
        case .valid(let url):
            let wasSuspended = suspensionReason == .interruptionNeedsRecovery
                || suspensionReason == .routeDeviceLost
                || suspensionReason == .activationDenied
            let needsReload = (activeURL != url) || state == .idle || state.errorMessage != nil
            activeURL = url
            userPaused = false
            suspensionReason = .none
            generation += 1

            var commands: [ParcelAudioStreamCommand] = []
            if wasSuspended {
                commands.append(.requestExplicitFocusRecovery)
            }
            commands.append(.setMediaFocusWanted(true))
            let volume = ParcelAudioStreamPolicy.effectiveVolume(
                settings: settings,
                mediaState: mediaAudioState == .paused ? .gained : mediaAudioState
            )
            commands.append(.setVolume(volume))
            if needsReload {
                state = .loading
                commands.append(.loadAndPlay(url))
            } else {
                state = .playing
                commands.append(.resumePlayback)
            }
            return commands
        }
    }

    /// Handles explicit Pause tap from UI.
    mutating func pause() -> [ParcelAudioStreamCommand] {
        guard state.isActive else { return [] }
        userPaused = true
        state = .paused
        return [.pausePlayback, .setMediaFocusWanted(false)]
    }

    /// Handles `AudioFocusArbiter` media state changes from `AvAudioSessionCoordinator`.
    mutating func applyFocusState(
        mediaState nextMediaState: MediaAudioState,
        suspension nextSuspension: AudioSuspensionReason
    ) -> [ParcelAudioStreamCommand] {
        mediaAudioState = nextMediaState
        suspensionReason = nextSuspension

        switch nextMediaState {
        case .paused:
            if state.isActive {
                state = .paused
                return [.pausePlayback, .setVolume(0.0)]
            }
            return [.setVolume(0.0)]

        case .ducked, .gained:
            let volume = ParcelAudioStreamPolicy.effectiveVolume(
                settings: settings,
                mediaState: nextMediaState
            )
            if state == .paused, !userPaused, settings.parcelStreamEnabled, activeURL != nil {
                state = .playing
                return [.setVolume(volume), .resumePlayback]
            }
            return [.setVolume(volume)]
        }
    }

    /// Handles asynchronous `AVPlayer` status notifications guarded by `generation`.
    mutating func handlePlayerPlaybackEvent(
        _ event: ParcelAudioStreamPlaybackEvent,
        generation callbackGeneration: Int
    ) {
        guard acceptsCallback(generation: callbackGeneration) else { return }
        switch event {
        case .buffering:
            if state != .paused && state != .idle {
                state = .loading
            }
        case .playing:
            if !userPaused && mediaAudioState != .paused && settings.parcelStreamEnabled {
                state = .playing
            }
        case .failed(let reason):
            state = .failed(ParcelAudioStreamPolicy.formattedErrorMessage(reason))
        }
    }

    /// Full teardown on logout/disconnect.
    mutating func stop() -> [ParcelAudioStreamCommand] {
        generation += 1
        rawURL = nil
        activeURL = nil
        state = .idle
        mediaAudioState = .gained
        suspensionReason = .none
        userPaused = false
        return [.stopAndClearItem, .setMediaFocusWanted(false)]
    }
}

/// Asynchronous player callbacks fed back into `ParcelAudioStreamStateMachine`.
enum ParcelAudioStreamPlaybackEvent: Equatable, Sendable {
    case buffering
    case playing
    case failed(String?)
}
