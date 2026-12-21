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
#if canImport(Darwin)
    import Darwin
#endif
#if canImport(MediaPlayer)
    import MediaPlayer
#endif
#if canImport(Network)
    import Network
#endif
#if canImport(UniformTypeIdentifiers)
    import UniformTypeIdentifiers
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
    /// User preference for parcel stream playback (opt-in by default; toggling
    /// play/pause or stop updates this flag and syncs back to settings).
    private(set) var isStreamEnabled = false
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
    @ObservationIgnored var onNowPlayingOwnershipChanged: ((Bool) -> Void)?
    @ObservationIgnored var onStreamEnabledChanged: ((Bool) -> Void)?
    @ObservationIgnored private var isOwningNowPlaying = false

    /// True while parcel audio owns `MPNowPlayingInfoCenter` and `MPRemoteCommandCenter`.
    var ownsNowPlayingControls: Bool {
        guard validatedStreamUrl != nil else { return false }
        switch playbackState {
        case .playing, .ducked, .loading, .pausedByFocus:
            return true
        case .idle, .stopped, .blocked, .failed:
            return false
        }
    }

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
        @ObservationIgnored private var resourceLoaderDelegate: ParcelAudioResourceLoaderDelegate?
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
            resourceLoaderDelegate?.cancelAll()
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
            } else {
                isStreamEnabled = false
            }
        } else if !wasEnabled || !isStreamEnabled {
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
        let wasSettingEnabled = soundSettings.parcelStreamEnabled
        guard let url = validatedStreamUrl else {
            if let parcel = observedTeleportStore?.currentParcel {
                isStreamEnabled = true
                soundSettings.parcelStreamEnabled = true
                if !wasSettingEnabled {
                    onStreamEnabledChanged?(true)
                }
                handleParcelChanged(parcel)
            }
            return
        }
        isStreamEnabled = true
        soundSettings.parcelStreamEnabled = true
        if !wasSettingEnabled {
            onStreamEnabledChanged?(true)
        }
        if suspensionReason != .none {
            audioSessionCoordinator.requestParcelAudioRecovery()
        }
        beginPlayback(for: url)
    }

    /// Pauses parcel audio playback and releases media audio focus when idle.
    func pause() {
        let wasSettingEnabled = soundSettings.parcelStreamEnabled
        isStreamEnabled = false
        soundSettings.parcelStreamEnabled = false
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
        if wasSettingEnabled {
            onStreamEnabledChanged?(false)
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

            let policy = endpointPolicyProvider()
            guard let proxiedUrl = ParcelAudioResourceLoaderDelegate.proxiedUrl(for: url) else {
                clearStreamMetadataAndNowPlaying()
                tearDownPlayer(deactivateFocus: true)
                playbackState = .blocked("Blocked unsupported parcel audio stream URL.")
                publishParcelAudioState()
                return
            }

            let loaderDelegate = ParcelAudioResourceLoaderDelegate(policy: policy)
            let asset = AVURLAsset(url: proxiedUrl)
            asset.resourceLoader.setDelegate(loaderDelegate, queue: loaderDelegate.callbackQueue)
            let item = AVPlayerItem(asset: asset)
            loaderDelegate.setOnBlocked { [weak self, weak item] reason in
                Task { @MainActor [weak self, weak item] in
                    guard let self, let item else { return }
                    self.handlePlayerBlocked(reason, for: item)
                }
            }
            resourceLoaderDelegate = loaderDelegate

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
                if let blockedReason = Self.extractBlockedReason(from: item.error) {
                    handlePlayerBlocked(blockedReason, for: item)
                    return
                }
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

    #if canImport(AVFoundation)
        private func handlePlayerBlocked(_ reason: String, for item: AVPlayerItem) {
            guard player?.currentItem === item else { return }
            clearStreamMetadataAndNowPlaying()
            tearDownPlayer(deactivateFocus: true)
            playbackState = .blocked(reason)
            publishParcelAudioState()
        }

        private static func extractBlockedReason(from error: Error?) -> String? {
            guard let error else { return nil }
            if let blocked = error as? EndpointBlockedError {
                return blocked.message
            }
            let nsError = error as NSError
            if let underlying = nsError.userInfo[NSUnderlyingErrorKey] as? EndpointBlockedError {
                return underlying.message
            }
            return nil
        }
    #endif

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
            resourceLoaderDelegate?.cancelAll()
            resourceLoaderDelegate = nil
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

            if !isOwningNowPlaying {
                isOwningNowPlaying = true
                onNowPlayingOwnershipChanged?(true)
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
            let wasOwning = isOwningNowPlaying
            isOwningNowPlaying = false
            if wasOwning {
                MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            }
            unregisterRemoteCommands()
            if wasOwning {
                onNowPlayingOwnershipChanged?(false)
            }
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

    private protocol ParcelAudioLoadingTask: AnyObject, Sendable {
        func cancel()
    }

    /// Redirect-guarded `AVAssetResourceLoaderDelegate` for parcel audio streams.
    ///
    /// - Rewrites `http://` and `https://` URLs to custom schemes so AVFoundation
    ///   never follows redirects directly without policy validation.
    /// - Routes `https://` streams and `.allowLocal` local streams through an
    ///   ephemeral `EndpointPolicySessionHolder` using `EndpointPolicyRedirectDelegate`
    ///   with a parcel-media `targetUrlValidator`.
    /// - Routes public non-grid `http://` streams through a bounded `NWConnection`
    ///   HTTP client (since `NSAllowsArbitraryLoadsForMedia` does not exempt
    ///   `URLSession` from ATS), enforcing `ParcelStreamUrlValidation.validateRedirectHop`
    ///   and `policy.isAllowed(addressBytes:)` on every hop.
    /// - Never hands raw `http://` or `https://` URLs back via `loadingRequest.redirect`.
    private final class ParcelAudioResourceLoaderDelegate: NSObject, AVAssetResourceLoaderDelegate, @unchecked Sendable {
        static let httpCustomScheme = "linkpoint-parcel-http"
        static let httpsCustomScheme = "linkpoint-parcel-https"

        let callbackQueue = DispatchQueue(label: "app.linkpoint.parcel-audio.resource-loader")

        private let policy: EndpointSecurityPolicy
        private let sessionHolder: EndpointPolicySessionHolder
        private let lock = NSLock()
        private var onBlockedHandler: (@Sendable (String) -> Void)?
        private var activeLoads: [ObjectIdentifier: any ParcelAudioLoadingTask] = [:]
        private var isCancelled = false

        init(policy: EndpointSecurityPolicy) {
            self.policy = policy
            self.sessionHolder = EndpointPolicySessionHolder(
                policy: policy,
                timeoutIntervalForRequest: 30,
                targetUrlValidator: { nextUrl in
                    if case .allowed = ParcelStreamUrlValidation.validate(
                        nextUrl.absoluteString,
                        policy: policy
                    ) {
                        return true
                    }
                    return false
                }
            )
            super.init()
        }

        deinit {
            cancelAll()
        }

        static func proxiedUrl(for url: URL) -> URL? {
            guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
                  let scheme = components.scheme?.lowercased() else {
                return nil
            }
            switch scheme {
            case "http":
                components.scheme = httpCustomScheme
            case "https":
                components.scheme = httpsCustomScheme
            default:
                return nil
            }
            return components.url
        }

        static func originalUrl(from proxiedUrl: URL) -> URL? {
            guard var components = URLComponents(url: proxiedUrl, resolvingAgainstBaseURL: false),
                  let scheme = components.scheme?.lowercased() else {
                return nil
            }
            switch scheme {
            case httpCustomScheme:
                components.scheme = "http"
            case httpsCustomScheme:
                components.scheme = "https"
            default:
                return nil
            }
            return components.url
        }

        func setOnBlocked(_ handler: (@Sendable (String) -> Void)?) {
            lock.lock()
            onBlockedHandler = handler
            lock.unlock()
        }

        func cancelAll() {
            lock.lock()
            if isCancelled {
                lock.unlock()
                return
            }
            isCancelled = true
            onBlockedHandler = nil
            let loads = Array(activeLoads.values)
            activeLoads.removeAll()
            lock.unlock()

            for load in loads {
                load.cancel()
            }
            sessionHolder.currentSession.invalidateAndCancel()
        }

        func resourceLoader(
            _ resourceLoader: AVAssetResourceLoader,
            shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest
        ) -> Bool {
            lock.lock()
            let cancelled = isCancelled
            lock.unlock()
            guard !cancelled else {
                loadingRequest.finishLoading(with: CancellationError())
                return false
            }

            guard let requestedUrl = loadingRequest.request.url,
                  let targetUrl = Self.originalUrl(from: requestedUrl) else {
                let reason = "Blocked unsupported parcel audio stream URL."
                notifyBlocked(reason)
                loadingRequest.finishLoading(with: EndpointBlockedError(reason))
                return true
            }

            let validatedUrl: URL
            switch ParcelStreamUrlValidation.validate(targetUrl.absoluteString, policy: policy) {
            case .allowed(let url):
                validatedUrl = url
            case .blockedCleartextAts(_, let message):
                notifyBlocked(message)
                loadingRequest.finishLoading(with: EndpointBlockedError(message))
                return true
            case .blocked(let reason):
                notifyBlocked(reason)
                loadingRequest.finishLoading(with: EndpointBlockedError(reason))
                return true
            case .empty:
                let reason = "Blocked empty parcel audio stream URL."
                notifyBlocked(reason)
                loadingRequest.finishLoading(with: EndpointBlockedError(reason))
                return true
            }

            let requestId = ObjectIdentifier(loadingRequest)
            let scheme = validatedUrl.scheme?.lowercased() ?? ""
            let host = validatedUrl.host ?? ""
            let isLocalAllowedHttp = scheme == "http"
                && policy.allowsLocal
                && EndpointSecurityPolicy.isLocalHostTarget(host)

            let onBlocked: @Sendable (String) -> Void = { [weak self] reason in
                self?.notifyBlocked(reason)
            }
            let onComplete: @Sendable () -> Void = { [weak self] in
                self?.removeLoad(for: requestId)
            }

            let task: any ParcelAudioLoadingTask
            if scheme == "https" || isLocalAllowedHttp {
                let urlSessionLoad = ParcelAudioUrlSessionLoad(
                    session: sessionHolder.currentSession,
                    policy: policy,
                    initialUrl: validatedUrl,
                    loadingRequest: loadingRequest,
                    onBlocked: onBlocked,
                    onComplete: onComplete
                )
                task = urlSessionLoad
                registerLoad(task, for: requestId)
                urlSessionLoad.start()
            } else {
                #if canImport(Network)
                    let networkLoad = ParcelAudioNetworkHttpLoad(
                        policy: policy,
                        initialUrl: validatedUrl,
                        loadingRequest: loadingRequest,
                        queue: callbackQueue,
                        onBlocked: onBlocked,
                        onComplete: onComplete
                    )
                    task = networkLoad
                    registerLoad(task, for: requestId)
                    networkLoad.start()
                #else
                    let reason = "Network transport unavailable for HTTP parcel stream."
                    notifyBlocked(reason)
                    loadingRequest.finishLoading(with: EndpointBlockedError(reason))
                #endif
            }
            return true
        }

        func resourceLoader(
            _ resourceLoader: AVAssetResourceLoader,
            didCancel loadingRequest: AVAssetResourceLoadingRequest
        ) {
            let requestId = ObjectIdentifier(loadingRequest)
            if let load = removeLoad(for: requestId) {
                load.cancel()
            }
        }

        private func registerLoad(_ load: any ParcelAudioLoadingTask, for id: ObjectIdentifier) {
            lock.lock()
            let cancelled = isCancelled
            if !cancelled {
                activeLoads[id] = load
            }
            lock.unlock()
            if cancelled {
                load.cancel()
            }
        }

        @discardableResult
        private func removeLoad(for id: ObjectIdentifier) -> (any ParcelAudioLoadingTask)? {
            lock.lock()
            let removed = activeLoads.removeValue(forKey: id)
            lock.unlock()
            return removed
        }

        private func notifyBlocked(_ reason: String) {
            lock.lock()
            let handler = onBlockedHandler
            lock.unlock()
            handler?(reason)
        }

        static func contentTypeIdentifier(forMimeType rawMimeType: String?) -> String {
            let mimeType = rawMimeType?
                .split(separator: ";", maxSplits: 1)
                .first?
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased() ?? ""
            switch mimeType {
            case "audio/mpeg", "audio/mp3", "audio/x-mpeg":
                return "public.mp3"
            case "audio/aac", "audio/aacp", "audio/x-aac":
                return "public.aac-audio"
            case "audio/mp4", "audio/x-m4a":
                return "public.mpeg-4-audio"
            case "audio/wav", "audio/x-wav":
                return "com.microsoft.waveform-audio"
            case "audio/ogg", "application/ogg":
                return "org.xiph.ogg"
            case "audio/flac":
                return "org.xiph.flac"
            default:
                #if canImport(UniformTypeIdentifiers)
                    if !mimeType.isEmpty, let utType = UTType(mimeType: mimeType) {
                        return utType.identifier
                    }
                    return UTType.mp3.identifier
                #else
                    return "public.mp3"
                #endif
            }
        }

        static func populateContentInformation(
            for loadingRequest: AVAssetResourceLoadingRequest,
            mimeType: String?,
            contentLength: Int64?,
            supportsByteRanges: Bool,
            isChunked: Bool
        ) {
            guard let info = loadingRequest.contentInformationRequest else { return }
            info.contentType = contentTypeIdentifier(forMimeType: mimeType)
            if let contentLength, contentLength > 0, !isChunked {
                info.contentLength = contentLength
                info.isByteRangeAccessSupported = supportsByteRanges
            } else {
                info.isByteRangeAccessSupported = false
            }
        }

        static func rangeHeaderValue(for loadingRequest: AVAssetResourceLoadingRequest) -> String? {
            guard let dataRequest = loadingRequest.dataRequest else { return nil }
            let start = dataRequest.requestedOffset
            if dataRequest.requestsAllDataToEndOfResource {
                guard start > 0 else { return nil }
                return "bytes=\(start)-"
            }
            let length = Int64(dataRequest.requestedLength)
            guard length > 0 else { return nil }
            if start == 0 && length <= 2 {
                return "bytes=0-\(length - 1)"
            }
            guard start > 0 else { return nil }
            return "bytes=\(start)-\(start + length - 1)"
        }
    }

    /// Streams `https://` and `.allowLocal` local parcel audio requests through
    /// `EndpointPolicySessionHolder`'s ephemeral, redirect-guarded `URLSession`.
    private final class ParcelAudioUrlSessionLoad: NSObject, URLSessionDataDelegate, ParcelAudioLoadingTask, @unchecked Sendable {
        private let session: URLSession
        private let policy: EndpointSecurityPolicy
        private let initialUrl: URL
        private let loadingRequest: AVAssetResourceLoadingRequest
        private let onBlocked: @Sendable (String) -> Void
        private let onComplete: @Sendable () -> Void

        private let lock = NSLock()
        private var dataTask: URLSessionDataTask?
        private var deliveredBytes: Int64 = 0
        private var isFinished = false

        init(
            session: URLSession,
            policy: EndpointSecurityPolicy,
            initialUrl: URL,
            loadingRequest: AVAssetResourceLoadingRequest,
            onBlocked: @escaping @Sendable (String) -> Void,
            onComplete: @escaping @Sendable () -> Void
        ) {
            self.session = session
            self.policy = policy
            self.initialUrl = initialUrl
            self.loadingRequest = loadingRequest
            self.onBlocked = onBlocked
            self.onComplete = onComplete
            super.init()
        }

        func start() {
            var request = URLRequest(url: initialUrl)
            request.cachePolicy = .reloadIgnoringLocalCacheData
            request.httpMethod = "GET"
            if let range = ParcelAudioResourceLoaderDelegate.rangeHeaderValue(for: loadingRequest) {
                request.setValue(range, forHTTPHeaderField: "Range")
            }

            let task = session.dataTask(with: request)
            task.delegate = self
            lock.lock()
            let finished = isFinished
            if !finished {
                dataTask = task
            }
            lock.unlock()

            if finished {
                task.cancel()
            } else {
                task.resume()
            }
        }

        func cancel() {
            lock.lock()
            let alreadyFinished = isFinished
            isFinished = true
            let task = dataTask
            dataTask = nil
            lock.unlock()

            task?.cancel()
            if !alreadyFinished, !loadingRequest.isFinished, !loadingRequest.isCancelled {
                loadingRequest.finishLoading(with: CancellationError())
            }
        }

        func urlSession(
            _ session: URLSession,
            task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest,
            completionHandler: @escaping (URLRequest?) -> Void
        ) {
            guard let redirectDelegate = session.delegate as? EndpointPolicyRedirectDelegate else {
                completionHandler(nil)
                return
            }
            redirectDelegate.urlSession(
                session,
                task: task,
                willPerformHTTPRedirection: response,
                newRequest: request,
                completionHandler: completionHandler
            )
        }

        func urlSession(
            _ session: URLSession,
            dataTask: URLSessionDataTask,
            didReceive response: URLResponse,
            completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
        ) {
            lock.lock()
            let finished = isFinished
            lock.unlock()
            guard !finished else {
                completionHandler(.cancel)
                return
            }

            guard let httpResponse = response as? HTTPURLResponse else {
                completionHandler(.cancel)
                finishWithError(
                    NSError(
                        domain: NSURLErrorDomain,
                        code: NSURLErrorBadServerResponse,
                        userInfo: [NSLocalizedDescriptionKey: "Invalid parcel audio stream response."]
                    )
                )
                return
            }

            if EndpointSecurityPolicy.redirectStatuses.contains(httpResponse.statusCode) {
                completionHandler(.cancel)
                let location = Self.headerValue("location", in: httpResponse) ?? ""
                let method = dataTask.currentRequest?.httpMethod ?? "GET"
                let currentUrl = httpResponse.url ?? initialUrl
                let reason: String
                do {
                    _ = try ParcelStreamUrlValidation.validateRedirectHop(
                        status: httpResponse.statusCode,
                        method: method,
                        current: currentUrl,
                        location: location,
                        redirectsSoFar: 0,
                        policy: policy
                    )
                    reason = "Too many HTTP redirects (max \(EndpointSecurityPolicy.maxRedirects))"
                } catch let error as EndpointBlockedError {
                    reason = error.message
                } catch {
                    reason = "Blocked unsafe parcel audio redirect (HTTP \(httpResponse.statusCode))."
                }
                finishBlocked(reason)
                return
            }

            guard (200 ... 299).contains(httpResponse.statusCode) else {
                completionHandler(.cancel)
                finishWithError(
                    NSError(
                        domain: NSURLErrorDomain,
                        code: NSURLErrorBadServerResponse,
                        userInfo: [
                            NSLocalizedDescriptionKey: "Parcel audio stream returned HTTP \(httpResponse.statusCode).",
                        ]
                    )
                )
                return
            }

            let transferEncoding = Self.headerValue("transfer-encoding", in: httpResponse)?.lowercased() ?? ""
            let isChunked = transferEncoding.contains("chunked")
            let acceptRanges = Self.headerValue("accept-ranges", in: httpResponse)?.lowercased() ?? ""
            let supportsByteRanges = httpResponse.statusCode == 206 || acceptRanges.contains("bytes")
            let contentLength: Int64? = {
                if let raw = Self.headerValue("content-length", in: httpResponse)?
                    .trimmingCharacters(in: .whitespacesAndNewlines),
                   let parsed = Int64(raw), parsed > 0 {
                    return parsed
                }
                return httpResponse.expectedContentLength > 0 ? httpResponse.expectedContentLength : nil
            }()

            ParcelAudioResourceLoaderDelegate.populateContentInformation(
                for: loadingRequest,
                mimeType: Self.headerValue("content-type", in: httpResponse) ?? httpResponse.mimeType,
                contentLength: contentLength,
                supportsByteRanges: supportsByteRanges,
                isChunked: isChunked
            )

            if loadingRequest.dataRequest == nil {
                completionHandler(.cancel)
                finishSuccess()
                return
            }

            completionHandler(.allow)
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
            guard !data.isEmpty else { return }
            lock.lock()
            let finished = isFinished
            lock.unlock()
            guard !finished, let dataRequest = loadingRequest.dataRequest else { return }

            if dataRequest.requestsAllDataToEndOfResource {
                dataRequest.respond(with: data)
                return
            }

            let requestedLength = Int64(dataRequest.requestedLength)
            lock.lock()
            let remaining = requestedLength - deliveredBytes
            guard remaining > 0 else {
                lock.unlock()
                return
            }
            let countToSend = Int(min(Int64(data.count), remaining))
            deliveredBytes += Int64(countToSend)
            let satisfied = deliveredBytes >= requestedLength
            lock.unlock()

            dataRequest.respond(with: countToSend == data.count ? data : data.prefix(countToSend))
            if satisfied {
                dataTask.cancel()
                finishSuccess()
            }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            if let redirectDelegate = session.delegate as? EndpointPolicyRedirectDelegate {
                redirectDelegate.urlSession(session, task: task, didCompleteWithError: error)
            }
            if let error {
                finishWithError(error)
            } else {
                finishSuccess()
            }
        }

        private func finishBlocked(_ reason: String) {
            guard markFinished() else { return }
            onBlocked(reason)
            if !loadingRequest.isFinished, !loadingRequest.isCancelled {
                loadingRequest.finishLoading(with: EndpointBlockedError(reason))
            }
            onComplete()
        }

        private func finishSuccess() {
            guard markFinished() else { return }
            if !loadingRequest.isFinished, !loadingRequest.isCancelled {
                loadingRequest.finishLoading()
            }
            onComplete()
        }

        private func finishWithError(_ error: Error) {
            guard markFinished() else { return }
            if !loadingRequest.isFinished, !loadingRequest.isCancelled {
                loadingRequest.finishLoading(with: error)
            }
            onComplete()
        }

        private func markFinished() -> Bool {
            lock.lock()
            if isFinished {
                lock.unlock()
                return false
            }
            isFinished = true
            let task = dataTask
            dataTask = nil
            lock.unlock()
            task?.cancel()
            return true
        }

        private static func headerValue(_ lowercasedName: String, in response: HTTPURLResponse) -> String? {
            for (rawKey, rawValue) in response.allHeaderFields {
                if let key = rawKey as? String, key.lowercased() == lowercasedName {
                    return rawValue as? String ?? String(describing: rawValue)
                }
            }
            return nil
        }
    }

    #if canImport(Network)
        /// Bounded `NWConnection` HTTP/1.1 client for public non-grid `http://`
        /// parcel audio streams (and any validated hops from them).
        ///
        /// Validates every redirect hop with `ParcelStreamUrlValidation.validateRedirectHop`,
        /// strips sensitive headers (`Authorization`, `Cookie`, `Proxy-Authorization`)
        /// across hosts, resolves DNS per hop and validates every resolved IPv4/IPv6
        /// address with `policy.isAllowed(addressBytes:)` before connecting directly
        /// to the validated address bytes, and streams both chunked and infinite
        /// SHOUTcast/Icecast responses without `Content-Length`.
        private final class ParcelAudioNetworkHttpLoad: ParcelAudioLoadingTask, @unchecked Sendable {
            private static let maxHeaderBytes = 65_536
            private static let maxChunkLineBytes = 1024
            private static let sensitiveHeaderNames: Set<String> = [
                "authorization",
                "cookie",
                "proxy-authorization",
            ]

            private let policy: EndpointSecurityPolicy
            private let initialUrl: URL
            private let loadingRequest: AVAssetResourceLoadingRequest
            private let queue: DispatchQueue
            private let onBlocked: @Sendable (String) -> Void
            private let onComplete: @Sendable () -> Void

            private let lock = NSLock()
            private var currentConnection: NWConnection?
            private var isCancelled = false

            // Accessed exclusively on `queue`.
            private var isFinished = false
            private var currentConnectionReady = false
            private var redirectsSoFar = 0
            private var carriedHeaders: [(name: String, value: String)] = []
            private var headerBuffer = Data()
            private var headersParsed = false
            private var isChunked = false
            private var chunkDecoder = HttpChunkedBodyDecoder()
            private var expectedContentLength: Int64?
            private var bodyBytesReceived: Int64 = 0
            private var deliveredToRequest: Int64 = 0

            init(
                policy: EndpointSecurityPolicy,
                initialUrl: URL,
                loadingRequest: AVAssetResourceLoadingRequest,
                queue: DispatchQueue,
                onBlocked: @escaping @Sendable (String) -> Void,
                onComplete: @escaping @Sendable () -> Void
            ) {
                self.policy = policy
                self.initialUrl = initialUrl
                self.loadingRequest = loadingRequest
                self.queue = queue
                self.onBlocked = onBlocked
                self.onComplete = onComplete
                if let range = ParcelAudioResourceLoaderDelegate.rangeHeaderValue(for: loadingRequest) {
                    self.carriedHeaders.append((name: "Range", value: range))
                }
            }

            func start() {
                queue.async { [weak self] in
                    guard let self, !self.checkCancelledOrFinished() else { return }
                    self.startHop(url: self.initialUrl, method: "GET")
                }
            }

            func cancel() {
                lock.lock()
                isCancelled = true
                let connection = currentConnection
                currentConnection = nil
                lock.unlock()

                connection?.cancel()
                queue.async { [weak self] in
                    guard let self, !self.isFinished else { return }
                    self.isFinished = true
                    if !self.loadingRequest.isFinished, !self.loadingRequest.isCancelled {
                        self.loadingRequest.finishLoading(with: CancellationError())
                    }
                    self.onComplete()
                }
            }

            private func checkCancelledOrFinished() -> Bool {
                lock.lock()
                let cancelled = isCancelled
                lock.unlock()
                return cancelled || isFinished
            }

            private func startHop(url: URL, method: String) {
                guard !checkCancelledOrFinished() else { return }
                guard let scheme = url.scheme?.lowercased(),
                      scheme == "http" || scheme == "https",
                      let rawHost = url.host, !rawHost.isEmpty else {
                    finishBlocked("Blocked parcel audio stream URL with unsupported scheme or missing host.")
                    return
                }
                let isHttps = scheme == "https"
                let port = url.port ?? (isHttps ? 443 : 80)
                guard let portValue = UInt16(exactly: port),
                      let nwPort = NWEndpoint.Port(rawValue: portValue) else {
                    finishBlocked("Blocked parcel audio stream URL with invalid port.")
                    return
                }

                let resolvedAddresses: [[UInt8]]
                do {
                    resolvedAddresses = try Self.resolveAndValidateAddresses(
                        host: rawHost,
                        port: port,
                        policy: policy
                    )
                } catch let error as EndpointBlockedError {
                    finishBlocked(error.message)
                    return
                } catch {
                    finishFailure(error)
                    return
                }

                connectAddress(
                    at: 0,
                    addresses: resolvedAddresses,
                    url: url,
                    method: method,
                    host: rawHost,
                    port: port,
                    nwPort: nwPort,
                    isHttps: isHttps
                )
            }

            private func connectAddress(
                at index: Int,
                addresses: [[UInt8]],
                url: URL,
                method: String,
                host: String,
                port: Int,
                nwPort: NWEndpoint.Port,
                isHttps: Bool
            ) {
                guard !checkCancelledOrFinished() else { return }
                guard index < addresses.count else {
                    finishFailure(
                        NSError(
                            domain: NSURLErrorDomain,
                            code: NSURLErrorCannotConnectToHost,
                            userInfo: [NSLocalizedDescriptionKey: "Unable to connect to parcel audio stream host."]
                        )
                    )
                    return
                }

                let addressBytes = addresses[index]
                let nwHost: NWEndpoint.Host
                if addressBytes.count == 4, let ipv4 = IPv4Address(Data(addressBytes)) {
                    nwHost = .ipv4(ipv4)
                } else if addressBytes.count == 16, let ipv6 = IPv6Address(Data(addressBytes)) {
                    nwHost = .ipv6(ipv6)
                } else {
                    connectAddress(
                        at: index + 1,
                        addresses: addresses,
                        url: url,
                        method: method,
                        host: host,
                        port: port,
                        nwPort: nwPort,
                        isHttps: isHttps
                    )
                    return
                }

                let parameters: NWParameters
                if isHttps {
                    let tlsOptions = NWProtocolTLS.Options()
                    let normalizedHost = EndpointSecurityPolicy.normalizedHost(host)
                    if !EndpointSecurityPolicy.isIpLiteral(normalizedHost) {
                        normalizedHost.withCString { cString in
                            sec_protocol_options_set_tls_server_name(
                                tlsOptions.securityProtocolOptions,
                                cString
                            )
                        }
                    }
                    parameters = NWParameters(tls: tlsOptions)
                } else {
                    parameters = .tcp
                }

                let connection = NWConnection(host: nwHost, port: nwPort, using: parameters)
                lock.lock()
                if isCancelled {
                    lock.unlock()
                    connection.cancel()
                    return
                }
                currentConnection = connection
                lock.unlock()

                currentConnectionReady = false
                connection.stateUpdateHandler = { [weak self, weak connection] state in
                    guard let self, let connection else { return }
                    guard self.isCurrentConnection(connection), !self.checkCancelledOrFinished() else { return }

                    switch state {
                    case .ready:
                        self.currentConnectionReady = true
                        self.sendHttpRequest(
                            on: connection,
                            url: url,
                            method: method,
                            host: host,
                            port: port,
                            isHttps: isHttps
                        )
                    case .waiting(let error), .failed(let error):
                        connection.cancel()
                        self.clearCurrentConnection(ifMatching: connection)
                        if !self.currentConnectionReady && index + 1 < addresses.count {
                            self.connectAddress(
                                at: index + 1,
                                addresses: addresses,
                                url: url,
                                method: method,
                                host: host,
                                port: port,
                                nwPort: nwPort,
                                isHttps: isHttps
                            )
                        } else {
                            self.finishFailure(error)
                        }
                    case .cancelled:
                        break
                    default:
                        break
                    }
                }
                connection.start(queue: queue)
            }

            private func sendHttpRequest(
                on connection: NWConnection,
                url: URL,
                method: String,
                host: String,
                port: Int,
                isHttps: Bool
            ) {
                guard let requestData = Self.buildHttpRequest(
                    url: url,
                    method: method,
                    host: host,
                    port: port,
                    isHttps: isHttps,
                    extraHeaders: carriedHeaders
                ) else {
                    connection.cancel()
                    clearCurrentConnection(ifMatching: connection)
                    finishBlocked("Blocked malformed parcel audio stream request.")
                    return
                }

                connection.send(content: requestData, completion: .contentProcessed { [weak self, weak connection] error in
                    guard let self, let connection else { return }
                    guard self.isCurrentConnection(connection), !self.checkCancelledOrFinished() else { return }
                    if let error {
                        connection.cancel()
                        self.clearCurrentConnection(ifMatching: connection)
                        self.finishFailure(error)
                        return
                    }
                    self.receiveLoop(on: connection, url: url, method: method)
                })
            }

            private func receiveLoop(on connection: NWConnection, url: URL, method: String) {
                guard isCurrentConnection(connection), !checkCancelledOrFinished() else { return }
                connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self, weak connection] content, _, isComplete, error in
                    guard let self, let connection else { return }
                    guard self.isCurrentConnection(connection), !self.checkCancelledOrFinished() else { return }

                    if let content, !content.isEmpty {
                        if !self.headersParsed {
                            let shouldContinue = self.processHeaderBytes(
                                content,
                                on: connection,
                                url: url,
                                method: method
                            )
                            if !shouldContinue {
                                return
                            }
                        } else {
                            self.processBodyBytes(content, on: connection)
                            if self.checkCancelledOrFinished() {
                                return
                            }
                        }
                    }

                    if isComplete {
                        connection.cancel()
                        self.clearCurrentConnection(ifMatching: connection)
                        if self.headersParsed {
                            self.finishSuccess()
                        } else {
                            self.finishFailure(
                                NSError(
                                    domain: NSURLErrorDomain,
                                    code: NSURLErrorBadServerResponse,
                                    userInfo: [NSLocalizedDescriptionKey: "Parcel audio stream closed before headers completed."]
                                )
                            )
                        }
                        return
                    }

                    if let error {
                        connection.cancel()
                        self.clearCurrentConnection(ifMatching: connection)
                        self.finishFailure(error)
                        return
                    }

                    self.receiveLoop(on: connection, url: url, method: method)
                }
            }

            private func processHeaderBytes(
                _ chunk: Data,
                on connection: NWConnection,
                url: URL,
                method: String
            ) -> Bool {
                headerBuffer.append(chunk)
                let delimiter = Data([13, 10, 13, 10])
                guard let headerEndRange = headerBuffer.range(of: delimiter) else {
                    if headerBuffer.count > Self.maxHeaderBytes {
                        connection.cancel()
                        clearCurrentConnection(ifMatching: connection)
                        finishFailure(
                            NSError(
                                domain: NSURLErrorDomain,
                                code: NSURLErrorBadServerResponse,
                                userInfo: [NSLocalizedDescriptionKey: "Parcel audio stream response headers exceeded size limit."]
                            )
                        )
                        return false
                    }
                    return true
                }

                let headerData = headerBuffer[..<headerEndRange.lowerBound]
                let trailingBody = Data(headerBuffer[headerEndRange.upperBound...])
                headerBuffer.removeAll(keepingCapacity: false)

                guard let parsed = Self.parseResponseHeaders(headerData) else {
                    connection.cancel()
                    clearCurrentConnection(ifMatching: connection)
                    finishFailure(
                        NSError(
                            domain: NSURLErrorDomain,
                            code: NSURLErrorBadServerResponse,
                            userInfo: [NSLocalizedDescriptionKey: "Invalid HTTP response from parcel audio stream."]
                        )
                    )
                    return false
                }

                if EndpointSecurityPolicy.redirectStatuses.contains(parsed.statusCode) {
                    connection.cancel()
                    clearCurrentConnection(ifMatching: connection)
                    let location = parsed.headers["location"] ?? ""
                    do {
                        let decision = try ParcelStreamUrlValidation.validateRedirectHop(
                            status: parsed.statusCode,
                            method: method,
                            current: url,
                            location: location,
                            redirectsSoFar: redirectsSoFar,
                            policy: policy
                        )
                        redirectsSoFar += 1
                        if decision.stripSensitiveHeaders {
                            carriedHeaders.removeAll { Self.sensitiveHeaderNames.contains($0.name.lowercased()) }
                        }
                        resetHopState()
                        startHop(url: decision.nextUrl, method: decision.nextMethod)
                    } catch let error as EndpointBlockedError {
                        finishBlocked(error.message)
                    } catch {
                        finishBlocked("Blocked unsafe parcel audio redirect (HTTP \(parsed.statusCode)).")
                    }
                    return false
                }

                guard (200 ... 299).contains(parsed.statusCode) else {
                    connection.cancel()
                    clearCurrentConnection(ifMatching: connection)
                    finishFailure(
                        NSError(
                            domain: NSURLErrorDomain,
                            code: NSURLErrorBadServerResponse,
                            userInfo: [
                                NSLocalizedDescriptionKey: "Parcel audio stream returned HTTP \(parsed.statusCode).",
                            ]
                        )
                    )
                    return false
                }

                headersParsed = true
                let transferEncoding = parsed.headers["transfer-encoding"]?.lowercased() ?? ""
                isChunked = transferEncoding.contains("chunked")
                let acceptRanges = parsed.headers["accept-ranges"]?.lowercased() ?? ""
                let supportsByteRanges = parsed.statusCode == 206 || acceptRanges.contains("bytes")
                expectedContentLength = isChunked
                    ? nil
                    : parsed.headers["content-length"]
                        .flatMap { Int64($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
                        .flatMap { $0 > 0 ? $0 : nil }

                ParcelAudioResourceLoaderDelegate.populateContentInformation(
                    for: loadingRequest,
                    mimeType: parsed.headers["content-type"],
                    contentLength: expectedContentLength,
                    supportsByteRanges: supportsByteRanges,
                    isChunked: isChunked
                )

                if loadingRequest.dataRequest == nil {
                    connection.cancel()
                    clearCurrentConnection(ifMatching: connection)
                    finishSuccess()
                    return false
                }

                if !trailingBody.isEmpty {
                    processBodyBytes(trailingBody, on: connection)
                    if checkCancelledOrFinished() {
                        return false
                    }
                }
                return true
            }

            private func processBodyBytes(_ chunk: Data, on connection: NWConnection) {
                guard !chunk.isEmpty, !checkCancelledOrFinished() else { return }

                if isChunked {
                    do {
                        let result = try chunkDecoder.append(chunk, maxLineBytes: Self.maxChunkLineBytes)
                        if !result.output.isEmpty {
                            deliverAudioBytes(result.output, on: connection)
                        }
                        if result.isFinished && !checkCancelledOrFinished() {
                            connection.cancel()
                            clearCurrentConnection(ifMatching: connection)
                            finishSuccess()
                        }
                    } catch {
                        connection.cancel()
                        clearCurrentConnection(ifMatching: connection)
                        finishFailure(error)
                    }
                    return
                }

                var payload = chunk
                if let expected = expectedContentLength {
                    let remaining = expected - bodyBytesReceived
                    if remaining <= 0 {
                        connection.cancel()
                        clearCurrentConnection(ifMatching: connection)
                        finishSuccess()
                        return
                    }
                    if Int64(payload.count) > remaining {
                        payload = payload.prefix(Int(remaining))
                    }
                }

                bodyBytesReceived += Int64(payload.count)
                deliverAudioBytes(payload, on: connection)

                if let expected = expectedContentLength,
                   bodyBytesReceived >= expected,
                   !checkCancelledOrFinished() {
                    connection.cancel()
                    clearCurrentConnection(ifMatching: connection)
                    finishSuccess()
                }
            }

            private func deliverAudioBytes(_ data: Data, on connection: NWConnection) {
                guard !data.isEmpty, let dataRequest = loadingRequest.dataRequest else { return }

                if dataRequest.requestsAllDataToEndOfResource {
                    dataRequest.respond(with: data)
                    return
                }

                let requestedLength = Int64(dataRequest.requestedLength)
                let remaining = requestedLength - deliveredToRequest
                guard remaining > 0 else { return }

                let countToSend = Int(min(Int64(data.count), remaining))
                deliveredToRequest += Int64(countToSend)
                dataRequest.respond(with: countToSend == data.count ? data : data.prefix(countToSend))

                if deliveredToRequest >= requestedLength {
                    connection.cancel()
                    clearCurrentConnection(ifMatching: connection)
                    finishSuccess()
                }
            }

            private func resetHopState() {
                headerBuffer.removeAll(keepingCapacity: false)
                headersParsed = false
                isChunked = false
                chunkDecoder = HttpChunkedBodyDecoder()
                expectedContentLength = nil
                bodyBytesReceived = 0
            }

            private func isCurrentConnection(_ connection: NWConnection) -> Bool {
                lock.lock()
                let matches = currentConnection === connection
                lock.unlock()
                return matches
            }

            private func clearCurrentConnection(ifMatching connection: NWConnection) {
                lock.lock()
                if currentConnection === connection {
                    currentConnection = nil
                }
                lock.unlock()
            }

            private func finishBlocked(_ reason: String) {
                guard !isFinished else { return }
                isFinished = true
                cancelCurrentConnection()
                onBlocked(reason)
                if !loadingRequest.isFinished, !loadingRequest.isCancelled {
                    loadingRequest.finishLoading(with: EndpointBlockedError(reason))
                }
                onComplete()
            }

            private func finishSuccess() {
                guard !isFinished else { return }
                isFinished = true
                cancelCurrentConnection()
                if !loadingRequest.isFinished, !loadingRequest.isCancelled {
                    loadingRequest.finishLoading()
                }
                onComplete()
            }

            private func finishFailure(_ error: Error) {
                guard !isFinished else { return }
                isFinished = true
                cancelCurrentConnection()
                if !loadingRequest.isFinished, !loadingRequest.isCancelled {
                    loadingRequest.finishLoading(with: error)
                }
                onComplete()
            }

            private func cancelCurrentConnection() {
                lock.lock()
                let connection = currentConnection
                currentConnection = nil
                lock.unlock()
                connection?.cancel()
            }

            private static func resolveAndValidateAddresses(
                host rawHost: String,
                port: Int,
                policy: EndpointSecurityPolicy
            ) throws -> [[UInt8]] {
                let normalized = EndpointSecurityPolicy.normalizedHost(rawHost)
                guard !normalized.isEmpty else {
                    throw EndpointBlockedError("Blocked parcel audio stream with empty host.")
                }

                if let v4 = EndpointSecurityPolicy.parseIpv4(normalized) {
                    guard policy.isAllowed(addressBytes: v4) else {
                        throw EndpointBlockedError(
                            "Blocked non-public endpoint (\(rawHost)) under public-only policy"
                        )
                    }
                    return [v4]
                }

                if let v6 = EndpointSecurityPolicy.parseIpv6(normalized) {
                    guard policy.isAllowed(addressBytes: v6) else {
                        throw EndpointBlockedError(
                            "Blocked non-public endpoint (\(rawHost)) under public-only policy"
                        )
                    }
                    return [v6]
                }

                #if canImport(Darwin)
                    var hints = addrinfo()
                    hints.ai_family = AF_UNSPEC
                    hints.ai_socktype = SOCK_STREAM
                    var resultPointer: UnsafeMutablePointer<addrinfo>?
                    let status = getaddrinfo(normalized, String(port), &hints, &resultPointer)
                    guard status == 0, let first = resultPointer else {
                        throw NSError(
                            domain: NSURLErrorDomain,
                            code: NSURLErrorCannotFindHost,
                            userInfo: [NSLocalizedDescriptionKey: "Unable to resolve parcel audio stream host '\(rawHost)'."]
                        )
                    }
                    defer { freeaddrinfo(first) }

                    var addresses: [[UInt8]] = []
                    var seen: Set<[UInt8]> = []
                    var cursor: UnsafeMutablePointer<addrinfo>? = first
                    while let info = cursor {
                        if info.pointee.ai_family == AF_INET,
                           let rawAddr = info.pointee.ai_addr {
                            let ipv4 = rawAddr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { ptr -> [UInt8] in
                                var addr = ptr.pointee.sin_addr
                                return withUnsafeBytes(of: &addr) { Array($0) }
                            }
                            guard policy.isAllowed(addressBytes: ipv4) else {
                                throw EndpointBlockedError(
                                    "Blocked non-public endpoint (\(rawHost)) under public-only policy"
                                )
                            }
                            if seen.insert(ipv4).inserted {
                                addresses.append(ipv4)
                            }
                        } else if info.pointee.ai_family == AF_INET6,
                                  let rawAddr = info.pointee.ai_addr {
                            let ipv6 = rawAddr.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { ptr -> [UInt8] in
                                var addr = ptr.pointee.sin6_addr
                                return withUnsafeBytes(of: &addr) { Array($0) }
                            }
                            guard policy.isAllowed(addressBytes: ipv6) else {
                                throw EndpointBlockedError(
                                    "Blocked non-public endpoint (\(rawHost)) under public-only policy"
                                )
                            }
                            if seen.insert(ipv6).inserted {
                                addresses.append(ipv6)
                            }
                        }
                        cursor = info.pointee.ai_next
                    }

                    guard !addresses.isEmpty else {
                        throw NSError(
                            domain: NSURLErrorDomain,
                            code: NSURLErrorCannotFindHost,
                            userInfo: [NSLocalizedDescriptionKey: "No valid IP addresses resolved for '\(rawHost)'."]
                        )
                    }
                    return addresses
                #else
                    throw NSError(
                        domain: NSURLErrorDomain,
                        code: NSURLErrorCannotFindHost,
                        userInfo: [NSLocalizedDescriptionKey: "DNS resolution unavailable for '\(rawHost)'."]
                    )
                #endif
            }

            private static func buildHttpRequest(
                url: URL,
                method: String,
                host: String,
                port: Int,
                isHttps: Bool,
                extraHeaders: [(name: String, value: String)]
            ) -> Data? {
                guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
                    return nil
                }
                let rawPath = components.percentEncodedPath.isEmpty ? "/" : components.percentEncodedPath
                let target: String
                if let query = components.percentEncodedQuery, !query.isEmpty {
                    target = "\(rawPath)?\(query)"
                } else {
                    target = rawPath
                }

                let normalizedHost = EndpointSecurityPolicy.normalizedHost(host)
                let bracketedHost = normalizedHost.contains(":") ? "[\(normalizedHost)]" : normalizedHost
                let hostHeader: String
                if (isHttps && port == 443) || (!isHttps && port == 80) {
                    hostHeader = bracketedHost
                } else {
                    hostHeader = "\(bracketedHost):\(port)"
                }

                func containsCrlf(_ value: String) -> Bool {
                    value.contains("\r") || value.contains("\n")
                }

                guard !containsCrlf(method), !containsCrlf(target), !containsCrlf(hostHeader) else {
                    return nil
                }

                var lines: [String] = [
                    "\(method) \(target) HTTP/1.1",
                    "Host: \(hostHeader)",
                    "User-Agent: Linkpoint-iOS",
                    "Accept: */*",
                    "Icy-MetaData: 0",
                    "Connection: close",
                ]
                for header in extraHeaders {
                    let lowered = header.name.lowercased()
                    if lowered == "host" || lowered == "connection" || lowered == "icy-metadata" {
                        continue
                    }
                    guard !containsCrlf(header.name), !containsCrlf(header.value) else {
                        return nil
                    }
                    lines.append("\(header.name): \(header.value)")
                }
                lines.append("")
                lines.append("")
                return lines.joined(separator: "\r\n").data(using: .utf8)
            }

            private static func parseResponseHeaders(
                _ headerData: Data
            ) -> (statusCode: Int, headers: [String: String])? {
                guard let headerString = String(data: headerData, encoding: .utf8)
                    ?? String(data: headerData, encoding: .isoLatin1) else {
                    return nil
                }
                let lines = headerString.components(separatedBy: "\r\n")
                guard let statusLine = lines.first, !statusLine.isEmpty else {
                    return nil
                }
                let parts = statusLine.split(separator: " ", omittingEmptySubsequences: true)
                guard parts.count >= 2 else { return nil }
                let proto = parts[0].uppercased()
                guard proto.hasPrefix("HTTP/") || proto == "ICY",
                      let statusCode = Int(parts[1]) else {
                    return nil
                }

                var headers: [String: String] = [:]
                for line in lines.dropFirst() {
                    guard let colon = line.firstIndex(of: ":") else { continue }
                    let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                    let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                    if !name.isEmpty {
                        headers[name] = value
                    }
                }
                return (statusCode, headers)
            }
        }

        private struct HttpChunkedBodyDecoder {
            private enum State {
                case readingSizeLine
                case readingChunkData(remaining: Int)
                case readingChunkTrailingCRLF
                case finished
            }

            private var state: State = .readingSizeLine
            private var buffer = Data()

            mutating func append(
                _ data: Data,
                maxLineBytes: Int
            ) throws -> (output: Data, isFinished: Bool) {
                buffer.append(data)
                var output = Data()
                let crlf = Data([13, 10])

                while true {
                    switch state {
                    case .readingSizeLine:
                        guard let range = buffer.range(of: crlf) else {
                            if buffer.count > maxLineBytes {
                                throw NSError(
                                    domain: NSURLErrorDomain,
                                    code: NSURLErrorCannotDecodeContentData,
                                    userInfo: [NSLocalizedDescriptionKey: "Chunked stream size line exceeded limit."]
                                )
                            }
                            return (output, false)
                        }
                        let lineData = buffer[..<range.lowerBound]
                        buffer.removeSubrange(..<range.upperBound)
                        guard let line = String(data: lineData, encoding: .ascii) else {
                            throw NSError(
                                domain: NSURLErrorDomain,
                                code: NSURLErrorCannotDecodeContentData,
                                userInfo: [NSLocalizedDescriptionKey: "Invalid chunked stream size line."]
                            )
                        }
                        let sizeHex = line.split(separator: ";", maxSplits: 1).first?
                            .trimmingCharacters(in: .whitespaces) ?? ""
                        guard let chunkSize = Int(sizeHex, radix: 16), chunkSize >= 0 else {
                            throw NSError(
                                domain: NSURLErrorDomain,
                                code: NSURLErrorCannotDecodeContentData,
                                userInfo: [NSLocalizedDescriptionKey: "Malformed chunk size in parcel audio stream."]
                            )
                        }
                        if chunkSize == 0 {
                            state = .finished
                            return (output, true)
                        }
                        state = .readingChunkData(remaining: chunkSize)

                    case .readingChunkData(let remaining):
                        guard !buffer.isEmpty else { return (output, false) }
                        let take = min(remaining, buffer.count)
                        output.append(buffer.prefix(take))
                        buffer.removeFirst(take)
                        let nextRemaining = remaining - take
                        if nextRemaining == 0 {
                            state = .readingChunkTrailingCRLF
                        } else {
                            state = .readingChunkData(remaining: nextRemaining)
                            return (output, false)
                        }

                    case .readingChunkTrailingCRLF:
                        guard buffer.count >= 2 else { return (output, false) }
                        if buffer[buffer.startIndex] == 13,
                           buffer[buffer.index(after: buffer.startIndex)] == 10 {
                            buffer.removeFirst(2)
                            state = .readingSizeLine
                        } else {
                            throw NSError(
                                domain: NSURLErrorDomain,
                                code: NSURLErrorCannotDecodeContentData,
                                userInfo: [NSLocalizedDescriptionKey: "Malformed chunk terminator in parcel audio stream."]
                            )
                        }

                    case .finished:
                        return (output, true)
                    }
                }
            }
        }
    #endif
#endif
