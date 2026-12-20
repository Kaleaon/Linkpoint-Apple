// Linkpoint for iOS — Native AVPlayer parcel audio controller.
//
// Observes `TeleportStore.currentParcel`, validates `musicUrl` against
// `EndpointSecurityPolicy` and strict ATS rules, arbitrates audio focus
// through `AvAudioSessionCoordinator` (`AudioFocusArbiter`), and scales
// `AVPlayer.volume` from `SoundAudioSettings` and `MediaAudioState.volumeScale`.
//
// Excluded from `LinkpointCore` in `Package.swift` because it imports
// `AVFoundation` and depends on `AvAudioSessionCoordinator`.

import Foundation
import Observation
#if canImport(AVFoundation)
    import AVFoundation
#endif
#if canImport(MediaPlayer)
    import MediaPlayer
#endif

@MainActor
@Observable
final class ParcelAudioPlayerController {
    /// Raw `musicUrl` string from the active `ParcelSnapshot`, if any.
    private(set) var currentParcelUrl: String?
    /// Validated stream `URL` currently loaded or ready to play.
    private(set) var validatedStreamUrl: URL?
    /// Current user-visible playback state.
    private(set) var playbackState: ParcelAudioPlaybackState = .idle
    /// User preference for parcel stream playback (enabled by default; toggling
    /// pause/play updates this flag).
    private(set) var isStreamEnabled = true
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
    /// True while an in-app parcel video player holds media focus so the
    /// parcel audio stream yields cleanly and restores when video closes.
    private(set) var isPausedForParcelVideo = false
    /// Live ICY / timed stream metadata for the active parcel stream.
    private(set) var streamMetadata: ParcelAudioStreamMetadata = .empty
    /// Display name of the current parcel for Now Playing context fallback.
    private(set) var currentParcelName: String?

    var trackTitle: String? { streamMetadata.trackTitle }
    var artist: String? { streamMetadata.artist }
    var stationName: String? { streamMetadata.stationName }
    var rawStreamTitle: String? { streamMetadata.rawStreamTitle }

    @ObservationIgnored var onParcelAudioStateChanged: ((ParcelAudioState) -> Void)?

    @ObservationIgnored private let audioSessionCoordinator: AvAudioSessionCoordinator
    @ObservationIgnored private let mediaFilterStore: ParcelMediaFilterStore
    @ObservationIgnored private var soundSettings: SoundAudioSettings = .default
    @ObservationIgnored private var endpointPolicyProvider: () -> EndpointSecurityPolicy = { .publicOnly }
    @ObservationIgnored private weak var observedTeleportStore: TeleportStore?
    @ObservationIgnored private var lastParcelSnapshot: ParcelSnapshot?

    #if canImport(AVFoundation)
        @ObservationIgnored private var player: AVPlayer?
        @ObservationIgnored private var itemStatusObservation: NSKeyValueObservation?
        @ObservationIgnored private var itemFailureObserver: NSObjectProtocol?
        @ObservationIgnored private var metadataOutput: AVPlayerItemMetadataOutput?
        @ObservationIgnored private var metadataOutputDelegate: ParcelAudioMetadataOutputDelegate?
        @ObservationIgnored private weak var metadataObservedItem: AVPlayerItem?
    #endif

    #if canImport(MediaPlayer)
        @ObservationIgnored private var remotePlayCommandTarget: Any?
        @ObservationIgnored private var remotePauseCommandTarget: Any?
        @ObservationIgnored private var remoteTogglePlayPauseCommandTarget: Any?
    #endif

    init(
        audioSessionCoordinator: AvAudioSessionCoordinator,
        mediaFilterStore: ParcelMediaFilterStore = ParcelMediaFilterStore()
    ) {
        self.audioSessionCoordinator = audioSessionCoordinator
        self.mediaFilterStore = mediaFilterStore
        self.mediaFilterStore.onRulesChanged = { [weak self] in
            self?.reevaluateCurrentParcelForMediaFilter()
        }
        recomputeVolume()
    }

    deinit {
        #if canImport(AVFoundation)
            itemStatusObservation?.invalidate()
            if let observer = itemFailureObserver {
                NotificationCenter.default.removeObserver(observer)
            }
            if let output = metadataOutput {
                output.setDelegate(nil, queue: nil)
                metadataObservedItem?.remove(output)
            }
            player?.pause()
            player?.replaceCurrentItem(with: nil)
        #endif
        #if canImport(MediaPlayer)
            let commandCenter = MPRemoteCommandCenter.shared()
            if let target = remotePlayCommandTarget {
                commandCenter.playCommand.removeTarget(target)
                commandCenter.playCommand.isEnabled = false
            }
            if let target = remotePauseCommandTarget {
                commandCenter.pauseCommand.removeTarget(target)
                commandCenter.pauseCommand.isEnabled = false
            }
            if let target = remoteTogglePlayPauseCommandTarget {
                commandCenter.togglePlayPauseCommand.removeTarget(target)
                commandCenter.togglePlayPauseCommand.isEnabled = false
            }
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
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
            updateNowPlayingInfo()
            publishParcelAudioState()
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
            updateNowPlayingInfo()
            publishParcelAudioState()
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
            updateNowPlayingInfo()
            publishParcelAudioState()
        }
    }

    /// Handles `TeleportStore.currentParcel` updates across parcel crossings.
    func handleParcelChanged(_ parcel: ParcelSnapshot?) {
        lastParcelSnapshot = parcel
        mediaFilterStore.supersedePendingPrompt(matchingKinds: [.audio])

        let trimmedParcelName = parcel?.name.trimmingCharacters(in: .whitespacesAndNewlines)
        currentParcelName = (trimmedParcelName?.isEmpty == false) ? trimmedParcelName : nil

        let normalizedRaw = ParcelAudioStreamURLValidator.hasNonEmptyRawURL(parcel?.musicUrl)
            ? parcel?.musicUrl?.trimmingCharacters(in: .whitespacesAndNewlines)
            : nil
        currentParcelUrl = normalizedRaw

        let validation = ParcelStreamUrlValidation.validate(
            normalizedRaw,
            policy: endpointPolicyProvider()
        )
        switch validation {
        case .empty:
            validatedStreamUrl = nil
            clearStreamMetadataAndNowPlaying()
            tearDownPlayer(deactivateFocus: true)
            playbackState = .idle
            publishParcelAudioState()
        case .blockedCleartextAts(_, let message):
            validatedStreamUrl = nil
            clearStreamMetadataAndNowPlaying()
            tearDownPlayer(deactivateFocus: true)
            playbackState = .blocked(message)
            publishParcelAudioState()
        case .blocked(let reason):
            validatedStreamUrl = nil
            clearStreamMetadataAndNowPlaying()
            tearDownPlayer(deactivateFocus: true)
            playbackState = .blocked(reason)
            publishParcelAudioState()
        case .allowed(let url):
            // Live cleartext-scope gate at playback: re-check the
            // media-only ATS scope here so no future validator
            // change can start a cleartext grid/private stream.
            // Local targets stay exempt (local OpenSim grids).
            if url.scheme?.lowercased() == "http",
               !EndpointSecurityPolicy.isLocalHostTarget(url.host ?? ""),
               !EndpointSecurityPolicy.isParcelMediaUrlAllowed(
                   url.absoluteString
               ) {
                validatedStreamUrl = nil
                clearStreamMetadataAndNowPlaying()
                tearDownPlayer(deactivateFocus: true)
                playbackState = .blocked(
                    "Blocked cleartext HTTP audio stream on "
                        + "'\(url.host ?? "")'. Cleartext parcel "
                        + "streams are only allowed on public "
                        + "non-grid hosts."
                )
                publishParcelAudioState()
                return
            }

            switch mediaFilterStore.evaluate(url: url) {
            case .deny(let reason):
                validatedStreamUrl = nil
                clearStreamMetadataAndNowPlaying()
                tearDownPlayer(deactivateFocus: true)
                playbackState = .blocked(reason)
                publishParcelAudioState()
                return
            case .prompt(let host):
                validatedStreamUrl = nil
                clearStreamMetadataAndNowPlaying()
                tearDownPlayer(deactivateFocus: true)
                playbackState = .awaitingConsent(host: host)
                if isStreamEnabled {
                    mediaFilterStore.setPendingPrompt(
                        PendingParcelMediaPrompt(
                            url: url,
                            host: host,
                            parcelName: currentParcelName ?? "Current Parcel",
                            mediaKind: .audio
                        )
                    )
                }
                publishParcelAudioState()
                return
            case .allow:
                break
            }

            let previousUrl = validatedStreamUrl
            validatedStreamUrl = url
            if previousUrl == url, isStreamEnabled, playbackState.isPlayingOrLoading {
                recomputeVolume()
                updateNowPlayingInfo()
                publishParcelAudioState()
                return
            }
            clearStreamMetadataAndNowPlaying()
            if isStreamEnabled && !isPausedByDataSaver {
                beginPlayback(for: url)
            } else {
                tearDownPlayer(deactivateFocus: true)
                playbackState = .stopped
                publishParcelAudioState()
            }
        }
    }

    private func reevaluateCurrentParcelForMediaFilter() {
        let parcel = lastParcelSnapshot ?? observedTeleportStore?.currentParcel
        guard parcel != nil || currentParcelUrl != nil else { return }
        handleParcelChanged(parcel)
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
        clearStreamMetadataAndNowPlaying()
        tearDownPlayer(deactivateFocus: true)
        if validatedStreamUrl != nil {
            playbackState = .stopped
        } else if case .blocked = playbackState {
            // Preserve blocked diagnostic state.
        } else if case .awaitingConsent = playbackState {
            mediaFilterStore.supersedePendingPrompt(matchingKinds: [.audio])
        } else {
            playbackState = .idle
        }
        publishParcelAudioState()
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
                clearStreamMetadataAndNowPlaying()
                tearDownPlayer(deactivateFocus: true)
                if validatedStreamUrl != nil {
                    playbackState = .stopped
                }
                publishParcelAudioState()
            }
        } else if wasPaused, isStreamEnabled, let url = validatedStreamUrl, !playbackState.isPlayingOrLoading {
            beginPlayback(for: url)
        }
    }

    /// Coordinates audio focus with in-app parcel video playback. While parcel
    /// video is active, parcel audio yields without altering `isStreamEnabled`;
    /// once parcel video closes, parcel audio resumes if still enabled.
    func setParcelVideoActive(_ active: Bool) {
        guard isPausedForParcelVideo != active else { return }
        isPausedForParcelVideo = active
        if active {
            if playbackState.isPlayingOrLoading {
                clearStreamMetadataAndNowPlaying()
                tearDownPlayer(deactivateFocus: false)
                if validatedStreamUrl != nil {
                    playbackState = .stopped
                }
                publishParcelAudioState()
            }
        } else if isStreamEnabled, !isPausedByDataSaver, let url = validatedStreamUrl,
                  !playbackState.isPlayingOrLoading {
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
            updateNowPlayingInfo()
            publishParcelAudioState()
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
                updateNowPlayingInfo()
                publishParcelAudioState()
            } else if let url = validatedStreamUrl {
                startPlayer(for: url)
            }
        #else
            playbackState = currentMediaState == .ducked ? .ducked : .playing
            updateNowPlayingInfo()
            publishParcelAudioState()
        #endif
    }

    /// Stops and tears down `AVPlayer` playback on logout and deactivates the
    /// audio session when idle.
    func stopAndResetForLogout() {
        lastParcelSnapshot = nil
        currentParcelUrl = nil
        currentParcelName = nil
        validatedStreamUrl = nil
        isParcelMuted = false
        isPausedByDataSaver = false
        dataSaverPauseReason = nil
        isPausedForParcelVideo = false
        mediaAudioState = .gained
        suspensionReason = .none
        mediaFilterStore.clearSessionDecisions()
        clearStreamMetadataAndNowPlaying()
        tearDownPlayer(deactivateFocus: true)
        playbackState = .idle
        recomputeVolume()
        publishParcelAudioState()
    }

    // MARK: - Private AVPlayer Lifecycle

    private func beginPlayback(for url: URL) {
        if isPausedByDataSaver || isPausedForParcelVideo {
            clearStreamMetadataAndNowPlaying()
            tearDownPlayer(deactivateFocus: true)
            playbackState = .stopped
            publishParcelAudioState()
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
            updateNowPlayingInfo()
            publishParcelAudioState()
            return
        }
        startPlayer(for: url)
    }

    private func startPlayer(for url: URL) {
        #if canImport(AVFoundation)
            tearDownPlayer(deactivateFocus: false)
            // Same-endpoint reopen: drop the stale track, keep the
            // station (mirror cycle 756).
            streamMetadata = streamMetadata.droppingTrackForReopen()

            let item = AVPlayerItem(url: url)
            let metadataOutput = AVPlayerItemMetadataOutput(identifiers: nil)
            let metadataDelegate = ParcelAudioMetadataOutputDelegate { [weak self, weak item] groups in
                Task { @MainActor [weak self, weak item] in
                    guard let self, let item else { return }
                    await self.handleTimedMetadataGroups(groups, for: item)
                }
            }
            metadataOutput.setDelegate(metadataDelegate, queue: .main)
            item.add(metadataOutput)
            self.metadataOutput = metadataOutput
            self.metadataOutputDelegate = metadataDelegate
            self.metadataObservedItem = item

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
        registerRemoteCommandsIfNeeded()
        updateNowPlayingInfo()
        publishParcelAudioState()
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
                updateNowPlayingInfo()
                publishParcelAudioState()
            case .failed:
                let message = item.error?.localizedDescription ?? "Unable to play parcel audio stream."
                handlePlayerFailure(message)
            case .unknown:
                playbackState = .loading
                updateNowPlayingInfo()
                publishParcelAudioState()
            @unknown default:
                break
            }
        }

        private func handleTimedMetadataGroups(_ groups: [AVTimedMetadataGroup], for item: AVPlayerItem) async {
            guard player?.currentItem === item else { return }

            var foundRelevantMetadata = false
            var rawIcyStreamTitle: String?
            var commonTitle: String?
            var commonArtist: String?
            var stationName: String?

            for group in groups {
                for metadataItem in group.items {
                    let isIcyStreamTitle = metadataItem.identifier == .icyMetadataStreamTitle
                        || (metadataItem.key as? String)?.caseInsensitiveCompare("StreamTitle") == .orderedSame
                    let commonKey = metadataItem.commonKey
                    let isRelevant = isIcyStreamTitle
                        || commonKey == .commonKeyTitle
                        || commonKey == .commonKeyArtist
                        || commonKey == .commonKeyAlbumName
                    guard isRelevant else { continue }

                    let value = try? await metadataItem.load(.stringValue)
                    if isIcyStreamTitle {
                        foundRelevantMetadata = true
                        rawIcyStreamTitle = value ?? ""
                    } else if commonKey == .commonKeyTitle {
                        foundRelevantMetadata = true
                        commonTitle = value
                    } else if commonKey == .commonKeyArtist {
                        foundRelevantMetadata = true
                        commonArtist = value
                    } else if commonKey == .commonKeyAlbumName {
                        foundRelevantMetadata = true
                        stationName = value
                    }
                }
            }

            guard foundRelevantMetadata, player?.currentItem === item else { return }

            let nextMetadata = ParcelAudioPolicy.resolveStreamMetadata(
                rawStreamTitle: rawIcyStreamTitle,
                title: commonTitle,
                artist: commonArtist,
                stationName: stationName ?? streamMetadata.stationName
            )
            guard nextMetadata != streamMetadata else { return }
            streamMetadata = nextMetadata
            updateNowPlayingInfo()
            publishParcelAudioState()
        }
    #endif

    private func handlePlayerFailure(_ message: String) {
        clearStreamMetadataAndNowPlaying()
        tearDownPlayer(deactivateFocus: true)
        playbackState = .failed(message)
        publishParcelAudioState()
    }

    private func tearDownPlayer(deactivateFocus: Bool) {
        #if canImport(AVFoundation)
            itemStatusObservation?.invalidate()
            itemStatusObservation = nil
            if let observer = itemFailureObserver {
                NotificationCenter.default.removeObserver(observer)
                itemFailureObserver = nil
            }
            if let output = metadataOutput {
                output.setDelegate(nil, queue: nil)
                metadataObservedItem?.remove(output)
                metadataOutput = nil
            }
            metadataOutputDelegate = nil
            metadataObservedItem = nil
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
        publishParcelAudioState()
    }

    // MARK: - Metadata, VoiceStore Mirroring & iOS Now Playing

    private func clearStreamMetadataAndNowPlaying() {
        streamMetadata = .empty
        clearNowPlayingInfo()
    }

    private func registerRemoteCommandsIfNeeded() {
        #if canImport(MediaPlayer)
            let commandCenter = MPRemoteCommandCenter.shared()
            if remotePlayCommandTarget == nil {
                commandCenter.playCommand.isEnabled = true
                remotePlayCommandTarget = commandCenter.playCommand.addTarget { [weak self] _ in
                    guard let self else { return .commandFailed }
                    Task { @MainActor in
                        self.play()
                    }
                    return .success
                }
            }
            if remotePauseCommandTarget == nil {
                commandCenter.pauseCommand.isEnabled = true
                remotePauseCommandTarget = commandCenter.pauseCommand.addTarget { [weak self] _ in
                    guard let self else { return .commandFailed }
                    Task { @MainActor in
                        self.pause()
                    }
                    return .success
                }
            }
            if remoteTogglePlayPauseCommandTarget == nil {
                commandCenter.togglePlayPauseCommand.isEnabled = true
                remoteTogglePlayPauseCommandTarget = commandCenter.togglePlayPauseCommand.addTarget { [weak self] _ in
                    guard let self else { return .commandFailed }
                    Task { @MainActor in
                        self.togglePlayPause()
                    }
                    return .success
                }
            }
        #endif
    }

    private func unregisterRemoteCommands() {
        #if canImport(MediaPlayer)
            let commandCenter = MPRemoteCommandCenter.shared()
            if let target = remotePlayCommandTarget {
                commandCenter.playCommand.removeTarget(target)
                commandCenter.playCommand.isEnabled = false
                remotePlayCommandTarget = nil
            }
            if let target = remotePauseCommandTarget {
                commandCenter.pauseCommand.removeTarget(target)
                commandCenter.pauseCommand.isEnabled = false
                remotePauseCommandTarget = nil
            }
            if let target = remoteTogglePlayPauseCommandTarget {
                commandCenter.togglePlayPauseCommand.removeTarget(target)
                commandCenter.togglePlayPauseCommand.isEnabled = false
                remoteTogglePlayPauseCommandTarget = nil
            }
        #endif
    }

    private func updateNowPlayingInfo() {
        #if canImport(MediaPlayer)
            guard validatedStreamUrl != nil else {
                clearNowPlayingInfo()
                return
            }
            let isActivelyPlaying: Bool
            switch playbackState {
            case .playing, .ducked:
                isActivelyPlaying = true
            case .loading, .pausedByFocus:
                isActivelyPlaying = false
            case .idle, .stopped, .awaitingConsent, .blocked, .failed:
                clearNowPlayingInfo()
                return
            }

            registerRemoteCommandsIfNeeded()

            let fallbackTitle = currentParcelName ?? "Parcel Audio Stream"
            var info: [String: Any] = [
                MPMediaItemPropertyTitle: streamMetadata.trackTitle ?? fallbackTitle,
                MPNowPlayingInfoPropertyIsLiveStream: true,
                MPNowPlayingInfoPropertyPlaybackRate: isActivelyPlaying ? 1.0 : 0.0,
            ]
            if let artist = streamMetadata.artist {
                info[MPMediaItemPropertyArtist] = artist
            } else if streamMetadata.trackTitle != nil, let context = streamMetadata.stationName ?? currentParcelName {
                info[MPMediaItemPropertyArtist] = context
            }
            if let album = streamMetadata.stationName ?? currentParcelName,
               album != (info[MPMediaItemPropertyTitle] as? String) {
                info[MPMediaItemPropertyAlbumTitle] = album
            }
            MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        #endif
    }

    private func clearNowPlayingInfo() {
        #if canImport(MediaPlayer)
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            unregisterRemoteCommands()
        #endif
    }

    private func publishParcelAudioState() {
        let mappedStatus: ParcelAudioPlaybackStatus
        switch playbackState {
        case .idle:
            mappedStatus = .idle
        case .stopped:
            mappedStatus = .paused
        case .loading:
            mappedStatus = .buffering
        case .playing, .ducked:
            mappedStatus = .playing
        case .pausedByFocus(let reason):
            mappedStatus = .suspended(reason)
        case .awaitingConsent:
            mappedStatus = .paused
        case .blocked(let reason):
            mappedStatus = .failed(reason)
        case .failed(let message):
            mappedStatus = .failed(message)
        }

        let snapshot = ParcelAudioState(
            streamURL: currentParcelUrl,
            status: mappedStatus,
            mediaAudioState: mediaAudioState,
            suspensionReason: suspensionReason,
            effectiveVolume: effectiveVolume,
            userRequestedPlayback: isStreamEnabled,
            trackTitle: streamMetadata.trackTitle,
            artist: streamMetadata.artist,
            stationName: streamMetadata.stationName,
            rawStreamTitle: streamMetadata.rawStreamTitle
        )
        onParcelAudioStateChanged?(snapshot)
    }
}

#if canImport(AVFoundation)
    private final class ParcelAudioMetadataOutputDelegate: NSObject, AVPlayerItemMetadataOutputPushDelegate {
        private let onTimedMetadataGroups: ([AVTimedMetadataGroup]) -> Void

        init(onTimedMetadataGroups: @escaping ([AVTimedMetadataGroup]) -> Void) {
            self.onTimedMetadataGroups = onTimedMetadataGroups
        }

        func metadataOutput(
            _ output: AVPlayerItemMetadataOutput,
            didOutputTimedMetadataGroups groups: [AVTimedMetadataGroup],
            from track: AVPlayerItemTrack?
        ) {
            onTimedMetadataGroups(groups)
        }
    }
#endif
