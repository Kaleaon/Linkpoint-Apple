// Linkpoint for iOS — Native AVPlayer parcel audio controller.
//
// Observes `TeleportStore.currentParcel`, validates `musicUrl` against
// `EndpointSecurityPolicy` and strict ATS rules, arbitrates audio focus
// through `AvAudioSessionCoordinator` (`AudioFocusArbiter`), and scales
// `AVPlayer.volume` from `SoundAudioSettings` and `MediaAudioState.volumeScale`.
//
// Excluded from `LinkpointCore` in `Package.swift` because it imports
// `AVFoundation` and depends on `AvAudioSessionCoordinator`.

#if canImport(AVFoundation)
    import AVFoundation
#endif
import Foundation
import Observation

@MainActor
@Observable
final class ParcelAudioPlayerController {
    /// Raw `musicUrl` string from the active `ParcelSnapshot`, if any.
    private(set) var currentParcelUrl: String?
    /// Validated stream `URL` currently loaded or ready to play.
    private(set) var validatedStreamUrl: URL?
    /// Current user-visible playback state.
    private(set) var playbackState: ParcelAudioPlaybackState = .idle {
        didSet {
            if oldValue != playbackState {
                publishStreamState()
            }
        }
    }
    /// User preference for parcel stream playback (enabled by default; toggling
    /// pause/play updates this flag).
    private(set) var isStreamEnabled = true {
        didSet {
            if oldValue != isStreamEnabled {
                publishStreamState()
            }
        }
    }
    /// Per-parcel mute toggle independent of master mute.
    private(set) var isParcelMuted = false
    /// Latest audio-focus media state from `AvAudioSessionCoordinator`.
    private(set) var mediaAudioState: MediaAudioState = .gained
    /// Latest audio-focus suspension reason from `AvAudioSessionCoordinator`.
    private(set) var suspensionReason: AudioSuspensionReason = .none
    /// Current effective volume applied to `AVPlayer.volume` (`[0.0, 1.0]`).
    private(set) var effectiveVolume: Float = 0.0
    /// True when Adaptive Cellular / Low Data Mode Saver is pausing metered
    /// parcel audio (without mutating `isStreamEnabled` or saved preferences).
    private(set) var isPausedByDataSaver = false
    /// Human-readable reason shown in UI while paused by Data Saver.
    private(set) var dataSaverPauseReason: String?

    /// Dispatched on `@MainActor` whenever mapped stream playback state or
    /// user enable state changes so `VoiceStore.applyParcelAudioState` stays in sync.
    @ObservationIgnored var onStreamStateChanged: (@MainActor (ParcelAudioStreamPlaybackState, Bool) -> Void)?

    @ObservationIgnored private let audioSessionCoordinator: AvAudioSessionCoordinator
    @ObservationIgnored private var soundSettings: SoundAudioSettings = .default
    @ObservationIgnored private var endpointPolicyProvider: () -> EndpointSecurityPolicy = { .publicOnly }
    @ObservationIgnored private weak var observedTeleportStore: TeleportStore?

    #if canImport(AVFoundation)
        @ObservationIgnored private var player: AVPlayer?
        @ObservationIgnored private var itemStatusObservation: NSKeyValueObservation?
        @ObservationIgnored private var itemFailureObserver: NSObjectProtocol?
    #endif

    init(audioSessionCoordinator: AvAudioSessionCoordinator) {
        self.audioSessionCoordinator = audioSessionCoordinator
        recomputeVolume()
    }

    deinit {
        #if canImport(AVFoundation)
            itemStatusObservation?.invalidate()
            if let observer = itemFailureObserver {
                NotificationCenter.default.removeObserver(observer)
            }
            player?.pause()
            player?.replaceCurrentItem(with: nil)
        #endif
    }

    /// Binds this controller to `TeleportStore.currentParcel`, the active grid's
    /// `EndpointSecurityPolicy`, and initial `SoundAudioSettings`.
    func attach(
        teleportStore: TeleportStore,
        endpointPolicyProvider: @escaping () -> EndpointSecurityPolicy,
        soundSettings: SoundAudioSettings
    ) {
        observedTeleportStore = teleportStore
        self.endpointPolicyProvider = endpointPolicyProvider
        self.soundSettings = soundSettings.clamped()
        isStreamEnabled = self.soundSettings.parcelStreamEnabled
        recomputeVolume()

        teleportStore.onParcelChanged = { [weak self] parcel in
            self?.handleParcelChanged(parcel)
        }
        teleportStore.onResetForLogout = { [weak self] in
            self?.stopAndResetForLogout()
        }

        handleParcelChanged(teleportStore.currentParcel)
        publishStreamState()
    }

    /// Updates `AVPlayer.volume` immediately when `SoundAudioSettings` changes
    /// (e.g. `SoundSettingsView` slider, parcel stream switch, or `Mute all audio` toggle).
    func applySoundAudioSettings(_ settings: SoundAudioSettings) {
        let wasEnabled = soundSettings.parcelStreamEnabled
        soundSettings = settings.clamped()
        recomputeVolume()

        if !soundSettings.parcelStreamEnabled {
            if isStreamEnabled || playbackState.isPlayingOrLoading {
                pause()
            }
        } else if !wasEnabled {
            isStreamEnabled = true
            if validatedStreamUrl != nil, !playbackState.isPlayingOrLoading {
                play()
            }
        }
    }

    /// Applies `AudioFocusArbiter` state transitions forwarded by
    /// `AvAudioSessionCoordinator` (`.gained`, `.ducked`, `.paused`).
    func applyMediaAudioState(_ state: MediaAudioState, suspension: AudioSuspensionReason) {
        mediaAudioState = state
        suspensionReason = suspension
        recomputeVolume()

        guard validatedStreamUrl != nil, isStreamEnabled, !isPausedByDataSaver else { return }

        switch state {
        case .paused:
            #if canImport(AVFoundation)
                player?.pause()
            #endif
            playbackState = .pausedByFocus(suspension)
        case .ducked:
            #if canImport(AVFoundation)
                if player != nil {
                    player?.play()
                } else if let url = validatedStreamUrl {
                    startPlayer(for: url)
                }
            #endif
            if playbackState != .loading {
                playbackState = .ducked
            }
        case .gained:
            #if canImport(AVFoundation)
                if player != nil {
                    player?.play()
                } else if let url = validatedStreamUrl {
                    startPlayer(for: url)
                }
            #endif
            if playbackState != .loading {
                playbackState = .playing
            }
        }
    }

    /// Handles `TeleportStore.currentParcel` updates across parcel crossings.
    func handleParcelChanged(_ parcel: ParcelSnapshot?) {
        let rawUrl = parcel?.musicUrl?.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedRaw = (rawUrl?.isEmpty == false) ? rawUrl : nil
        currentParcelUrl = normalizedRaw

        let validation = ParcelStreamUrlValidation.validate(
            normalizedRaw,
            policy: endpointPolicyProvider()
        )
        switch validation {
        case .empty:
            validatedStreamUrl = nil
            tearDownPlayer(deactivateFocus: true)
            playbackState = .idle
        case .blockedCleartextAts(_, let message):
            validatedStreamUrl = nil
            tearDownPlayer(deactivateFocus: true)
            playbackState = .blocked(message)
        case .blocked(let reason):
            validatedStreamUrl = nil
            tearDownPlayer(deactivateFocus: true)
            playbackState = .blocked(reason)
        case .allowed(let url):
            let previousUrl = validatedStreamUrl
            validatedStreamUrl = url
            if previousUrl == url, isStreamEnabled, playbackState.isPlayingOrLoading {
                recomputeVolume()
                return
            }
            if isStreamEnabled && !isPausedByDataSaver {
                beginPlayback(for: url)
            } else {
                tearDownPlayer(deactivateFocus: true)
                playbackState = .stopped
            }
        }
    }

    /// Starts or resumes parcel audio playback for the active parcel stream.
    func play() {
        guard let url = validatedStreamUrl else {
            if let parcel = observedTeleportStore?.currentParcel {
                isStreamEnabled = true
                handleParcelChanged(parcel)
            }
            return
        }
        isStreamEnabled = true
        if suspensionReason != .none {
            audioSessionCoordinator.requestParcelAudioRecovery()
        }
        beginPlayback(for: url)
    }

    /// Pauses parcel audio playback and releases media audio focus when idle.
    func pause() {
        isStreamEnabled = false
        tearDownPlayer(deactivateFocus: true)
        if validatedStreamUrl != nil {
            playbackState = .stopped
        } else if case .blocked = playbackState {
            // Preserve blocked diagnostic state.
        } else {
            playbackState = .idle
        }
    }

    func togglePlayPause() {
        if playbackState.isPlayingOrLoading {
            pause()
        } else {
            play()
        }
    }

    func setParcelMuted(_ muted: Bool) {
        isParcelMuted = muted
        recomputeVolume()
    }

    func toggleParcelMuted() {
        setParcelMuted(!isParcelMuted)
    }

    /// Applies non-destructive Data Saver gating to parcel audio without
    /// mutating `isStreamEnabled` or `soundSettings.parcelStreamEnabled`.
    /// Resumes automatically when returning to unmetered Wi-Fi or when the
    /// session-scoped "Play anyway" override is activated.
    func applyDataSaverAudioPolicy(pausedByDataSaver: Bool, reason: String?) {
        let wasPaused = isPausedByDataSaver
        isPausedByDataSaver = pausedByDataSaver
        dataSaverPauseReason = pausedByDataSaver ? reason : nil

        if pausedByDataSaver {
            let isPausedByFocus: Bool
            if case .pausedByFocus = playbackState {
                isPausedByFocus = true
            } else {
                isPausedByFocus = false
            }
            if playbackState.isPlayingOrLoading || isPausedByFocus {
                tearDownPlayer(deactivateFocus: true)
                if validatedStreamUrl != nil {
                    playbackState = .stopped
                }
            }
        } else if wasPaused, isStreamEnabled, let url = validatedStreamUrl, !playbackState.isPlayingOrLoading {
            beginPlayback(for: url)
        }
    }

    /// Suspends parcel stream playback when the app enters `.background` while
    /// preserving `isStreamEnabled` so returning to `.active` resumes automatically
    /// unless the user paused manually or Data Saver holds a pause.
    func suspendForBackground() {
        #if canImport(AVFoundation)
            player?.pause()
        #endif
        if validatedStreamUrl != nil, isStreamEnabled, !isPausedByDataSaver {
            mediaAudioState = .paused
            if suspensionReason == .none {
                suspensionReason = .backgrounded
            }
            recomputeVolume()
            playbackState = .pausedByFocus(suspensionReason)
        }
    }

    /// Resumes parcel stream playback on `.active` if `isStreamEnabled` is `true`,
    /// Data Saver is not pausing metered parcel audio, and no external audio
    /// interruption holds.
    func resumeFromBackground() {
        guard validatedStreamUrl != nil, isStreamEnabled, !isPausedByDataSaver else { return }
        let currentSuspension = audioSessionCoordinator.audioSuspensionReason
        guard currentSuspension == .none || currentSuspension == .backgrounded else {
            return
        }
        let currentMediaState = audioSessionCoordinator.mediaAudioState
        mediaAudioState = currentMediaState
        suspensionReason = currentSuspension == .backgrounded ? .none : currentSuspension
        recomputeVolume()

        guard currentMediaState != .paused else { return }
        #if canImport(AVFoundation)
            if player != nil {
                player?.play()
                playbackState = currentMediaState == .ducked ? .ducked : .playing
            } else if let url = validatedStreamUrl {
                startPlayer(for: url)
            }
        #else
            playbackState = currentMediaState == .ducked ? .ducked : .playing
        #endif
    }

    /// Stops and tears down `AVPlayer` playback on logout and deactivates the
    /// audio session when idle.
    func stopAndResetForLogout() {
        currentParcelUrl = nil
        validatedStreamUrl = nil
        isParcelMuted = false
        isPausedByDataSaver = false
        dataSaverPauseReason = nil
        mediaAudioState = .gained
        suspensionReason = .none
        tearDownPlayer(deactivateFocus: true)
        playbackState = .idle
        recomputeVolume()
    }

    // MARK: - Private AVPlayer Lifecycle

    private func beginPlayback(for url: URL) {
        if isPausedByDataSaver {
            tearDownPlayer(deactivateFocus: true)
            playbackState = .stopped
            return
        }
        audioSessionCoordinator.setParcelMediaWanted(true)
        let currentMediaState = audioSessionCoordinator.mediaAudioState
        let currentSuspension = audioSessionCoordinator.audioSuspensionReason
        mediaAudioState = currentMediaState
        suspensionReason = currentSuspension
        recomputeVolume()

        if currentMediaState == .paused {
            tearDownPlayer(deactivateFocus: false)
            playbackState = .pausedByFocus(currentSuspension)
            return
        }
        startPlayer(for: url)
    }

    private func startPlayer(for url: URL) {
        #if canImport(AVFoundation)
            tearDownPlayer(deactivateFocus: false)

            let item = AVPlayerItem(url: url)
            let newPlayer = AVPlayer(playerItem: item)
            newPlayer.automaticallyWaitsToMinimizeStalling = true
            newPlayer.volume = effectiveVolume
            player = newPlayer
            playbackState = .loading

            itemStatusObservation = item.observe(\.status, options: [.initial, .new]) { [weak self] observedItem, _ in
                Task { @MainActor [weak self] in
                    self?.handlePlayerItemStatus(observedItem)
                }
            }
            itemFailureObserver = NotificationCenter.default.addObserver(
                forName: .AVPlayerItemFailedToPlayToEndTime,
                object: item,
                queue: .main
            ) { [weak self] notification in
                let errorText = (notification.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error)?
                    .localizedDescription ?? "Stream playback interrupted."
                Task { @MainActor [weak self] in
                    self?.handlePlayerFailure(errorText)
                }
            }
            newPlayer.play()
        #else
            playbackState = mediaAudioState == .ducked ? .ducked : .playing
        #endif
    }

    #if canImport(AVFoundation)
        private func handlePlayerItemStatus(_ item: AVPlayerItem) {
            guard player?.currentItem === item else { return }
            switch item.status {
            case .readyToPlay:
                recomputeVolume()
                if mediaAudioState == .paused {
                    player?.pause()
                    playbackState = .pausedByFocus(suspensionReason)
                } else {
                    playbackState = mediaAudioState == .ducked ? .ducked : .playing
                }
            case .failed:
                let message = item.error?.localizedDescription ?? "Unable to play parcel audio stream."
                handlePlayerFailure(message)
            case .unknown:
                playbackState = .loading
            @unknown default:
                break
            }
        }
    #endif

    private func handlePlayerFailure(_ message: String) {
        tearDownPlayer(deactivateFocus: true)
        playbackState = .failed(message)
    }

    private func tearDownPlayer(deactivateFocus: Bool) {
        #if canImport(AVFoundation)
            itemStatusObservation?.invalidate()
            itemStatusObservation = nil
            if let observer = itemFailureObserver {
                NotificationCenter.default.removeObserver(observer)
                itemFailureObserver = nil
            }
            player?.pause()
            player?.replaceCurrentItem(with: nil)
            player = nil
        #endif
        if deactivateFocus {
            audioSessionCoordinator.setParcelMediaWanted(false)
        }
    }

    private func recomputeVolume() {
        let computed = soundSettings.effectiveParcelStreamVolume(
            mediaState: mediaAudioState,
            parcelMuted: isParcelMuted
        )
        effectiveVolume = computed
        #if canImport(AVFoundation)
            player?.volume = computed
        #endif
    }

    /// Maps `ParcelAudioPlaybackState` onto `ParcelAudioStreamPlaybackState`
    /// for `VoiceStore` and `SoundSettingsView` status indicators.
    func mappedStreamPlaybackState() -> ParcelAudioStreamPlaybackState {
        let urlString = validatedStreamUrl?.absoluteString ?? currentParcelUrl ?? ""
        switch playbackState {
        case .idle, .stopped:
            return .stopped
        case .loading:
            return .buffering(url: urlString)
        case .playing, .ducked:
            return .playing(url: urlString)
        case .pausedByFocus(let reason):
            switch reason {
            case .interruption, .interruptionNeedsRecovery, .routeDeviceLost, .backgrounded:
                return .pausedForInterruption(url: urlString)
            case .activationDenied, .none:
                return .pausedForVoice(url: urlString)
            }
        case .blocked(let reason):
            return .error(reason)
        case .failed(let message):
            return .error(message)
        }
    }

    private func publishStreamState() {
        onStreamStateChanged?(mappedStreamPlaybackState(), isStreamEnabled)
    }
}
