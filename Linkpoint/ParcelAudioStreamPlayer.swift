// Linkpoint for iOS — Native AVPlayer parcel music stream player.
//
// Plays Second Life parcel audio streams (`ParcelSnapshot.musicUrl`) via
// `AVPlayer`, coordinated with `AvAudioSessionCoordinator` (`AudioFocusArbiter`)
// and `SoundAudioSettings`. Never plays silent audio to keep idle sessions
// alive; stops and clears `AVPlayerItem` cleanly whenever playback stops or
// the parcel stream URL is cleared.
//
// Excluded from `LinkpointCore` in `Package.swift` so `swift test` remains
// platform-independent and free of `AVFoundation` imports.

#if canImport(AVFoundation)
    import AVFoundation
#endif
import Foundation

@MainActor
final class ParcelAudioStreamPlayer {
    private let audioSessionCoordinator: AvAudioSessionCoordinator
    private var stateMachine: ParcelAudioStreamStateMachine

    #if canImport(AVFoundation)
        private let player: AVPlayer
        private var timeControlStatusObservation: NSKeyValueObservation?
        private var itemStatusObservation: NSKeyValueObservation?
        private var failedToEndObserver: NSObjectProtocol?
        private var playbackStalledObserver: NSObjectProtocol?
    #endif

    /// Called on the main actor whenever playback state, status label, ducking,
    /// or error message changes.
    var onSnapshotChanged: (@MainActor (ParcelAudioStreamSnapshot) -> Void)?

    var snapshot: ParcelAudioStreamSnapshot {
        stateMachine.snapshot
    }

    init(
        audioSessionCoordinator: AvAudioSessionCoordinator,
        initialSettings: SoundAudioSettings = SoundAudioSettingsStore.load()
    ) {
        self.audioSessionCoordinator = audioSessionCoordinator
        self.stateMachine = ParcelAudioStreamStateMachine(settings: initialSettings)
        #if canImport(AVFoundation)
            let avPlayer = AVPlayer()
            avPlayer.automaticallyWaitsToMinimizeStalling = true
            avPlayer.volume = initialSettings.effectiveParcelStreamVolume(mediaState: .gained)
            self.player = avPlayer
            installPlayerStatusObserver()
        #endif
    }

    deinit {
        #if canImport(AVFoundation)
            timeControlStatusObservation?.invalidate()
            itemStatusObservation?.invalidate()
            if let observer = failedToEndObserver {
                NotificationCenter.default.removeObserver(observer)
            }
            if let observer = playbackStalledObserver {
                NotificationCenter.default.removeObserver(observer)
            }
        #endif
    }

    // MARK: - Public Controls

    func updateParcelStream(rawURL: String?) {
        let commands = stateMachine.updateParcelStream(rawURL: rawURL)
        execute(commands)
        publishSnapshot()
    }

    func applySoundAudioSettings(_ settings: SoundAudioSettings) {
        let commands = stateMachine.applySoundAudioSettings(settings)
        execute(commands)
        publishSnapshot()
    }

    func applyFocusState(
        mediaState: MediaAudioState,
        suspension: AudioSuspensionReason,
        generation: Int
    ) {
        guard audioSessionCoordinator.acceptsFocusCallback(generation: generation) else {
            return
        }
        let commands = stateMachine.applyFocusState(
            mediaState: mediaState,
            suspension: suspension
        )
        execute(commands)
        publishSnapshot()
    }

    func play() {
        let commands = stateMachine.play()
        execute(commands)
        publishSnapshot()
    }

    func pause() {
        let commands = stateMachine.pause()
        execute(commands)
        publishSnapshot()
    }

    func stop() {
        let commands = stateMachine.stop()
        execute(commands)
        publishSnapshot()
    }

    // MARK: - Command Execution

    private func execute(_ commands: [ParcelAudioStreamCommand]) {
        for command in commands {
            switch command {
            case .requestExplicitFocusRecovery:
                audioSessionCoordinator.requestExplicitRecovery()

            case .setMediaFocusWanted(let wanted):
                audioSessionCoordinator.setParcelMediaWanted(wanted)

            case .setVolume(let volume):
                #if canImport(AVFoundation)
                    player.volume = volume
                #endif

            case .loadAndPlay(let url):
                #if canImport(AVFoundation)
                    loadAndPlayItem(url: url, generation: stateMachine.generation)
                #endif

            case .resumePlayback:
                #if canImport(AVFoundation)
                    player.play()
                #endif

            case .pausePlayback:
                #if canImport(AVFoundation)
                    player.pause()
                #endif

            case .stopAndClearItem:
                #if canImport(AVFoundation)
                    clearCurrentItemObservers()
                    player.pause()
                    player.replaceCurrentItem(with: nil)
                #endif
            }
        }
    }

    private func publishSnapshot() {
        onSnapshotChanged?(stateMachine.snapshot)
    }

    // MARK: - AVPlayer Observation

    #if canImport(AVFoundation)
        private func installPlayerStatusObserver() {
            timeControlStatusObservation = player.observe(
                \.timeControlStatus,
                options: [.new]
            ) { [weak self] player, _ in
                let status = player.timeControlStatus
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    let generation = self.stateMachine.generation
                    switch status {
                    case .waitingToPlayAtSpecifiedRate:
                        self.stateMachine.handlePlayerPlaybackEvent(.buffering, generation: generation)
                        self.publishSnapshot()
                    case .playing:
                        self.stateMachine.handlePlayerPlaybackEvent(.playing, generation: generation)
                        self.publishSnapshot()
                    case .paused:
                        break
                    @unknown default:
                        break
                    }
                }
            }
        }

        private func loadAndPlayItem(url: URL, generation: Int) {
            clearCurrentItemObservers()
            let item = AVPlayerItem(url: url)

            itemStatusObservation = item.observe(\.status, options: [.new]) { [weak self] observedItem, _ in
                let status = observedItem.status
                let errorDescription = observedItem.error?.localizedDescription
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    switch status {
                    case .failed:
                        guard self.stateMachine.acceptsCallback(generation: generation) else { return }
                        self.stateMachine.handlePlayerPlaybackEvent(
                            .failed(errorDescription ?? "Unable to load parcel audio stream."),
                            generation: generation
                        )
                        self.audioSessionCoordinator.setParcelMediaWanted(false)
                        self.publishSnapshot()
                    case .readyToPlay, .unknown:
                        break
                    @unknown default:
                        break
                    }
                }
            }

            let center = NotificationCenter.default
            failedToEndObserver = center.addObserver(
                forName: .AVPlayerItemFailedToPlayToEndTime,
                object: item,
                queue: .main
            ) { [weak self] notification in
                let error = notification.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? NSError
                let reason = error?.localizedDescription ?? "Parcel audio stream disconnected."
                Task { @MainActor [weak self] in
                    guard let self, self.stateMachine.acceptsCallback(generation: generation) else { return }
                    self.stateMachine.handlePlayerPlaybackEvent(.failed(reason), generation: generation)
                    self.audioSessionCoordinator.setParcelMediaWanted(false)
                    self.publishSnapshot()
                }
            }

            playbackStalledObserver = center.addObserver(
                forName: .AVPlayerItemPlaybackStalled,
                object: item,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.stateMachine.handlePlayerPlaybackEvent(.buffering, generation: generation)
                    self.publishSnapshot()
                }
            }

            player.replaceCurrentItem(with: item)
            player.play()
        }

        private func clearCurrentItemObservers() {
            itemStatusObservation?.invalidate()
            itemStatusObservation = nil
            let center = NotificationCenter.default
            if let observer = failedToEndObserver {
                center.removeObserver(observer)
                failedToEndObserver = nil
            }
            if let observer = playbackStalledObserver {
                center.removeObserver(observer)
                playbackStalledObserver = nil
            }
        }
    #endif
}
