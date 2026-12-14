// ParcelAudioPlayer.swift — Native AVPlayer-backed parcel audio stream player.
//
// Consumes `musicUrl` from `TeleportStore.currentParcel`, applies
// `SoundAudioSettings` (master mute, master volume, parcel stream volume) and
// `AudioFocusArbiter` ducking/pause transitions immediately, and coordinates
// `AVAudioSession` activation/teardown through `AvAudioSessionCoordinator`.
//
// Excluded from `LinkpointCore` in `Package.swift` so pure-Swift `swift test`
// stays free of `AVFoundation` imports.

#if canImport(AVFoundation)
    import AVFoundation
#endif
import Foundation

@MainActor
final class ParcelAudioPlayer {
    private let audioSessionCoordinator: AvAudioSessionCoordinator
    private var settings: SoundAudioSettings = SoundAudioSettingsStore.load()
    private var state: ParcelAudioState = .idle

    #if canImport(AVFoundation)
        private var player: AVPlayer?
        private var itemStatusObservation: NSKeyValueObservation?
        private var timeControlObservation: NSKeyValueObservation?
    #endif

    /// Called on `@MainActor` whenever playback status, volume, ducking, or
    /// recovery state changes.
    var onStateChanged: ((ParcelAudioState) -> Void)?

    init(audioSessionCoordinator: AvAudioSessionCoordinator) {
        self.audioSessionCoordinator = audioSessionCoordinator
    }

    var currentState: ParcelAudioState { state }

    /// Updates the parcel stream URL from `TeleportStore.currentParcel?.musicUrl`.
    /// When the resident moves to a parcel with a new stream while playback was
    /// active, transitions cleanly to the new URL; if the new parcel has no
    /// stream, stops playback and releases media audio focus.
    func updateStreamURL(_ rawURL: String?) {
        let normalized = ParcelAudioPolicy.sanitizedStreamURL(rawURL)?.absoluteString
        guard normalized != state.streamURL else { return }

        let wasPlaying = state.userRequestedPlayback
        teardownPlayer()
        state.streamURL = normalized

        guard normalized != nil else {
            state.userRequestedPlayback = false
            state.status = .idle
            state.suspensionReason = .none
            state.mediaAudioState = .gained
            state.effectiveVolume = 0.0
            audioSessionCoordinator.setParcelMediaWanted(false)
            publishState()
            return
        }

        if wasPlaying {
            play()
        } else {
            state.status = .idle
            state.suspensionReason = .none
            publishState()
        }
    }

    /// Starts or resumes playback of the current parcel's `musicUrl`.
    func play() {
        guard let url = ParcelAudioPolicy.sanitizedStreamURL(state.streamURL) else {
            state.status = .failed("Invalid or missing parcel audio stream URL.")
            state.userRequestedPlayback = false
            publishState()
            return
        }

        state.userRequestedPlayback = true
        if state.suspensionReason != .none {
            audioSessionCoordinator.requestExplicitAudioFocusRecovery()
        }
        audioSessionCoordinator.setParcelMediaWanted(true)

        #if canImport(AVFoundation)
            let activePlayer: AVPlayer
            if let existing = player {
                activePlayer = existing
            } else {
                let item = AVPlayerItem(url: url)
                let created = AVPlayer(playerItem: item)
                created.automaticallyWaitsToMinimizeStalling = true
                player = created
                installObservers(player: created, item: item)
                activePlayer = created
            }
            applyEffectiveVolume(to: activePlayer)
            if state.mediaAudioState == .paused {
                activePlayer.pause()
                state.status = .suspended(state.suspensionReason)
            } else {
                state.status = .buffering
                activePlayer.play()
            }
        #else
            state.status = .paused
        #endif
        publishState()
    }

    /// Pauses playback at the user's request and releases media audio focus.
    func pause() {
        state.userRequestedPlayback = false
        state.suspensionReason = .none
        #if canImport(AVFoundation)
            player?.pause()
        #endif
        audioSessionCoordinator.setParcelMediaWanted(false)
        state.status = state.hasStream ? .paused : .idle
        publishState()
    }

    /// Explicit recovery action after an audio interruption or headset unplug.
    func recover() {
        guard state.hasStream else { return }
        state.userRequestedPlayback = true
        state.suspensionReason = .none
        state.mediaAudioState = .gained
        audioSessionCoordinator.requestExplicitAudioFocusRecovery()
        audioSessionCoordinator.setParcelMediaWanted(true)
        #if canImport(AVFoundation)
            if let player {
                applyEffectiveVolume(to: player)
                state.status = .buffering
                player.play()
            } else {
                play()
                return
            }
        #endif
        publishState()
    }

    /// Stops playback, tears down `AVPlayer`, and releases media focus (logout / teardown).
    func stop() {
        teardownPlayer()
        state = .idle
        audioSessionCoordinator.setParcelMediaWanted(false)
        publishState()
    }

    /// Applies updated `SoundAudioSettings` (master mute, master volume, parcel
    /// stream volume) immediately to the active `AVPlayer`.
    func applyAudioSettings(_ next: SoundAudioSettings) {
        settings = next.clamped()
        #if canImport(AVFoundation)
            if let player {
                applyEffectiveVolume(to: player)
            }
        #endif
        state.effectiveVolume = ParcelAudioPolicy.effectiveVolume(
            settings: settings,
            mediaState: state.mediaAudioState
        )
        publishState()
    }

    /// Applies `AudioFocusArbiter` transitions (`.gained`, `.ducked` at `0.2`,
    /// or `.paused` on interruption / headset unplug).
    func applyMediaAudioState(_ mediaState: MediaAudioState, suspension: AudioSuspensionReason) {
        state.mediaAudioState = mediaState
        state.suspensionReason = suspension
        state.effectiveVolume = ParcelAudioPolicy.effectiveVolume(
            settings: settings,
            mediaState: mediaState
        )

        #if canImport(AVFoundation)
            if let player {
                applyEffectiveVolume(to: player)
                switch mediaState {
                case .paused:
                    player.pause()
                    if state.userRequestedPlayback {
                        state.status = .suspended(suspension)
                    }
                case .gained, .ducked:
                    if state.userRequestedPlayback {
                        if player.timeControlStatus != .playing {
                            state.status = .buffering
                            player.play()
                        } else {
                            state.status = .playing
                        }
                    }
                }
            }
        #endif
        publishState()
    }

    // MARK: - Internals

    #if canImport(AVFoundation)
        private func applyEffectiveVolume(to player: AVPlayer) {
            let volume = ParcelAudioPolicy.effectiveVolume(
                settings: settings,
                mediaState: state.mediaAudioState
            )
            state.effectiveVolume = volume
            player.volume = volume
            player.isMuted = settings.mainMuted
        }

        private func installObservers(player: AVPlayer, item: AVPlayerItem) {
            itemStatusObservation = item.observe(\.status, options: [.new]) { [weak self] observedItem, _ in
                let status = observedItem.status
                let errorMessage = observedItem.error?.localizedDescription
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if status == .failed {
                        self.state.status = .failed(errorMessage ?? "Unable to play parcel audio stream.")
                        self.state.userRequestedPlayback = false
                        self.audioSessionCoordinator.setParcelMediaWanted(false)
                        self.publishState()
                    }
                }
            }

            timeControlObservation = player.observe(\.timeControlStatus, options: [.new]) { [weak self] observedPlayer, _ in
                let controlStatus = observedPlayer.timeControlStatus
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    guard self.state.userRequestedPlayback else { return }
                    switch controlStatus {
                    case .playing:
                        self.state.status = .playing
                    case .waitingToPlayAtSpecifiedRate:
                        self.state.status = .buffering
                    case .paused:
                        if self.state.mediaAudioState == .paused {
                            self.state.status = .suspended(self.state.suspensionReason)
                        } else if case .failed = self.state.status {
                            break
                        } else {
                            self.state.status = .paused
                        }
                    @unknown default:
                        break
                    }
                    self.publishState()
                }
            }
        }
    #endif

    private func teardownPlayer() {
        #if canImport(AVFoundation)
            itemStatusObservation?.invalidate()
            itemStatusObservation = nil
            timeControlObservation?.invalidate()
            timeControlObservation = nil
            player?.pause()
            player?.replaceCurrentItem(with: nil)
            player = nil
        #endif
    }

    private func publishState() {
        onStateChanged?(state)
    }
}
