// Linkpoint for iOS — Pure-Swift parcel audio stream URL validation and
// playback state machine.
//
// Shared by `ParcelAudioStreamCoordinator` (iOS app target), `VoiceStore`,
// `SoundSettingsView`, and `ParcelInfoView`. Kept free of `AVFoundation` and
// `UIKit` imports so `LinkpointCore` compiles and tests cleanly on Linux.

import Foundation

/// High-level playback state reported for the active parcel audio stream.
enum ParcelAudioStreamPlaybackState: Equatable, Sendable {
    case stopped
    case buffering(url: String)
    case playing(url: String)
    case pausedForVoice(url: String)
    case pausedForInterruption(url: String)
    case error(String)

    var isActive: Bool {
        switch self {
        case .buffering, .playing:
            return true
        case .stopped, .pausedForVoice, .pausedForInterruption, .error:
            return false
        }
    }

    var isPausedBySystem: Bool {
        switch self {
        case .pausedForVoice, .pausedForInterruption:
            return true
        case .stopped, .buffering, .playing, .error:
            return false
        }
    }

    var isError: Bool {
        if case .error = self { return true }
        return false
    }

    var statusLabel: String {
        switch self {
        case .stopped:
            return "Stopped"
        case .buffering:
            return "Buffering..."
        case .playing:
            return "Playing"
        case .pausedForVoice:
            return "Paused for voice"
        case .pausedForInterruption:
            return "Paused (interrupted)"
        case .error(let message):
            let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "Stream error" : "Error: \(trimmed)"
        }
    }
}

/// Strict scheme validator for parcel audio stream URLs.
/// Allows only `http` and `https` URLs with a non-empty host before any
/// `AVPlayerItem` is constructed.
enum ParcelAudioStreamURLValidator {
    private static let allowedSchemes: Set<String> = ["http", "https"]

    static func validatedStreamURL(from rawUrl: String?) -> URL? {
        guard let rawUrl else { return nil }
        let trimmed = rawUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              allowedSchemes.contains(scheme),
              let host = url.host,
              !host.isEmpty else {
            return nil
        }
        return url
    }

    static func hasNonEmptyRawURL(_ rawUrl: String?) -> Bool {
        guard let rawUrl else { return false }
        return !rawUrl.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

/// Deterministic, `AVFoundation`-free state machine driving
/// `ParcelAudioStreamCoordinator`.
struct ParcelAudioStreamStateMachine: Equatable, Sendable {
    enum BackendStatus: Equatable, Sendable {
        case idle
        case buffering
        case playing
        case failed(String)
    }

    enum Action: Equatable, Sendable {
        case none
        case loadAndPlay(URL)
        case play
        case pause
        case stopAndRelease
    }

    private(set) var playbackEnabled: Bool = false
    private(set) var currentParcelURL: URL?
    private(set) var hasInvalidRawParcelURL: Bool = false
    private(set) var loadedStreamURL: URL?
    private(set) var isVoiceActive: Bool = false
    private(set) var isAudioInterrupted: Bool = false
    private(set) var isPausedByDataSaver: Bool = false
    private(set) var backendStatus: BackendStatus = .idle

    var playbackState: ParcelAudioStreamPlaybackState {
        if case .failed(let message) = backendStatus {
            return .error(message)
        }
        guard playbackEnabled else {
            return .stopped
        }
        guard let url = currentParcelURL else {
            if hasInvalidRawParcelURL {
                return .error("Unsupported audio stream URL")
            }
            return .stopped
        }
        if isPausedByDataSaver {
            return .stopped
        }
        if isVoiceActive {
            return .pausedForVoice(url: url.absoluteString)
        }
        if isAudioInterrupted {
            return .pausedForInterruption(url: url.absoluteString)
        }
        switch backendStatus {
        case .playing:
            return .playing(url: url.absoluteString)
        case .buffering:
            return .buffering(url: url.absoluteString)
        case .idle:
            return .stopped
        case .failed(let message):
            return .error(message)
        }
    }

    mutating func setPlaybackEnabled(_ enabled: Bool) -> Action {
        if !enabled {
            let hadLoaded = loadedStreamURL != nil
            playbackEnabled = false
            loadedStreamURL = nil
            backendStatus = .idle
            return hadLoaded ? .stopAndRelease : .none
        }

        playbackEnabled = true
        if case .failed = backendStatus {
            backendStatus = .idle
        }
        return reconcilePlaybackAction()
    }

    mutating func updateParcelMusicUrl(_ rawUrl: String?) -> Action {
        let nextURL = ParcelAudioStreamURLValidator.validatedStreamURL(from: rawUrl)
        let nextInvalid = (nextURL == nil) && ParcelAudioStreamURLValidator.hasNonEmptyRawURL(rawUrl)

        if nextURL == currentParcelURL && nextInvalid == hasInvalidRawParcelURL {
            return .none
        }

        currentParcelURL = nextURL
        hasInvalidRawParcelURL = nextInvalid

        guard let nextURL else {
            let hadLoaded = loadedStreamURL != nil
            loadedStreamURL = nil
            backendStatus = .idle
            return hadLoaded ? .stopAndRelease : .none
        }

        if !playbackEnabled {
            let hadLoaded = loadedStreamURL != nil
            loadedStreamURL = nil
            backendStatus = .idle
            return hadLoaded ? .stopAndRelease : .none
        }

        if isVoiceActive || isAudioInterrupted || isPausedByDataSaver {
            // Defer loading the new parcel's stream until voice/interruption/Data Saver ends,
            // releasing any stale previous stream item immediately.
            let hadLoaded = loadedStreamURL != nil
            loadedStreamURL = nil
            backendStatus = .idle
            return hadLoaded ? .stopAndRelease : .none
        }

        loadedStreamURL = nextURL
        backendStatus = .buffering
        return .loadAndPlay(nextURL)
    }

    mutating func setVoiceActive(_ active: Bool) -> Action {
        guard isVoiceActive != active else { return .none }
        isVoiceActive = active

        if active {
            guard playbackEnabled, loadedStreamURL != nil else { return .none }
            return .pause
        }
        return reconcilePlaybackAction()
    }

    mutating func setAudioInterrupted(_ interrupted: Bool, shouldResume: Bool = true) -> Action {
        if interrupted {
            guard !isAudioInterrupted else { return .none }
            isAudioInterrupted = true
            guard playbackEnabled, loadedStreamURL != nil, !isVoiceActive else { return .none }
            return .pause
        }

        guard isAudioInterrupted else { return .none }
        isAudioInterrupted = false
        guard shouldResume else {
            let hadLoaded = loadedStreamURL != nil
            playbackEnabled = false
            loadedStreamURL = nil
            backendStatus = .idle
            return hadLoaded ? .stopAndRelease : .none
        }
        return reconcilePlaybackAction()
    }

    /// Applies non-destructive Data Saver gating without mutating `playbackEnabled`.
    /// Releases any active player immediately when paused so cellular buffering stops,
    /// and resumes automatically when Data Saver is lifted or overridden.
    mutating func setPausedByDataSaver(_ paused: Bool) -> Action {
        guard isPausedByDataSaver != paused else { return .none }
        isPausedByDataSaver = paused
        if paused {
            let hadLoaded = loadedStreamURL != nil
            loadedStreamURL = nil
            backendStatus = .idle
            return hadLoaded ? .stopAndRelease : .none
        }
        return reconcilePlaybackAction()
    }

    mutating func noteBackendStatus(_ status: BackendStatus) {
        if case .failed = status {
            loadedStreamURL = nil
        }
        backendStatus = status
    }

    mutating func handleSessionDisconnected() -> Action {
        let hadLoaded = loadedStreamURL != nil
        playbackEnabled = false
        currentParcelURL = nil
        hasInvalidRawParcelURL = false
        loadedStreamURL = nil
        isVoiceActive = false
        isAudioInterrupted = false
        isPausedByDataSaver = false
        backendStatus = .idle
        return hadLoaded ? .stopAndRelease : .none
    }

    private mutating func reconcilePlaybackAction() -> Action {
        guard playbackEnabled, !isVoiceActive, !isAudioInterrupted, !isPausedByDataSaver else {
            return .none
        }
        guard let targetURL = currentParcelURL else {
            let hadLoaded = loadedStreamURL != nil
            loadedStreamURL = nil
            backendStatus = .idle
            return hadLoaded ? .stopAndRelease : .none
        }
        if loadedStreamURL == targetURL {
            if backendStatus == .idle {
                backendStatus = .buffering
            }
            return .play
        }
        loadedStreamURL = targetURL
        backendStatus = .buffering
        return .loadAndPlay(targetURL)
    }
}
