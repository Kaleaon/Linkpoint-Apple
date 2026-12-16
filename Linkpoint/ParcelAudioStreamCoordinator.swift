// Linkpoint for iOS — Native AVPlayer coordinator for parcel audio streams.
//
// Excluded from `LinkpointCore` in `Package.swift` so pure-Swift Linux/macOS
// `swift test` builds remain free of `AVFoundation` and `UIKit` dependencies.
// All URL validation, volume gain math, and pause/resume transition rules live
// in `ParcelAudioStreamPolicy.swift` and `SoundAudioSettings.swift`.

#if canImport(AVFAudio)
    import AVFAudio
#endif
#if canImport(AVFoundation)
    import AVFoundation
#endif
import Foundation

@MainActor
final class ParcelAudioStreamCoordinator {
    private var stateMachine = ParcelAudioStreamStateMachine()
    private var effectiveVolume: Float = SoundAudioSettings.default.effectiveParcelStreamGain

    #if canImport(AVFoundation)
        private var player: AVPlayer?
        private var itemStatusObservation: NSKeyValueObservation?
        private var timeControlObservation: NSKeyValueObservation?
        private var failedToPlayObserver: NSObjectProtocol?
    #endif
    #if os(iOS) || os(visionOS)
        private var interruptionObserver: NSObjectProtocol?
    #endif

    /// Dispatched on `@MainActor` whenever playback state or user toggle state changes.
    var onStateChanged: (@MainActor (ParcelAudioStreamPlaybackState, Bool) -> Void)?

    var playbackState: ParcelAudioStreamPlaybackState {
        stateMachine.playbackState
    }

    var isPlaybackEnabled: Bool {
        stateMachine.playbackEnabled
    }

    var isPausedByDataSaver: Bool {
        stateMachine.isPausedByDataSaver
    }

    init() {
        #if os(iOS) || os(visionOS)
            installInterruptionObserver()
        #endif
    }

    deinit {
        #if canImport(AVFoundation)
            itemStatusObservation?.invalidate()
            timeControlObservation?.invalidate()
            if let failedToPlayObserver {
                NotificationCenter.default.removeObserver(failedToPlayObserver)
            }
        #endif
        #if os(iOS) || os(visionOS)
            if let interruptionObserver {
                NotificationCenter.default.removeObserver(interruptionObserver)
            }
        #endif
    }

    // MARK: - Controls & Lifecycle

    func setPlaybackEnabled(_ enabled: Bool) {
        let action = stateMachine.setPlaybackEnabled(enabled)
        execute(action)
        publishState()
    }

    func updateParcelMusicUrl(_ rawUrl: String?) {
        let action = stateMachine.updateParcelMusicUrl(rawUrl)
        execute(action)
        publishState()
    }

    func applySoundAudioSettings(_ settings: SoundAudioSettings) {
        effectiveVolume = settings.effectiveParcelStreamGain
        #if canImport(AVFoundation)
            player?.volume = effectiveVolume
        #endif
    }

    func setVoiceActive(_ active: Bool) {
        let action = stateMachine.setVoiceActive(active)
        execute(action)
        publishState()
    }

    func setAudioInterrupted(_ interrupted: Bool, shouldResume: Bool = true) {
        let action = stateMachine.setAudioInterrupted(interrupted, shouldResume: shouldResume)
        execute(action)
        publishState()
    }

    func setPausedByDataSaver(_ paused: Bool) {
        let action = stateMachine.setPausedByDataSaver(paused)
        execute(action)
        publishState()
    }

    /// Stops and releases any active `AVPlayer` / `AVPlayerItem` immediately.
    /// Called on session disconnect or logout to prevent background network drain.
    func stopAndRelease() {
        _ = stateMachine.handleSessionDisconnected()
        teardownPlayer()
        publishState()
    }

    // MARK: - Action Execution

    private func execute(_ action: ParcelAudioStreamStateMachine.Action) {
        switch action {
        case .none:
            break
        case .loadAndPlay(let url):
            loadAndPlay(url: url)
        case .play:
            #if canImport(AVFoundation)
                player?.volume = effectiveVolume
                player?.play()
            #endif
        case .pause:
            #if canImport(AVFoundation)
                player?.pause()
            #endif
        case .stopAndRelease:
            teardownPlayer()
        }
    }

    private func loadAndPlay(url: URL) {
        teardownPlayer()
        #if canImport(AVFoundation)
            guard ParcelAudioStreamURLValidator.validatedStreamURL(from: url.absoluteString) != nil else {
                stateMachine.noteBackendStatus(.failed("Unsupported audio stream URL"))
                return
            }

            let item = AVPlayerItem(url: url)
            let avPlayer = AVPlayer(playerItem: item)
            avPlayer.volume = effectiveVolume
            avPlayer.automaticallyWaitsToMinimizeStalling = true
            self.player = avPlayer

            itemStatusObservation = item.observe(\.status, options: [.new]) { [weak self] observedItem, _ in
                Task { @MainActor [weak self] in
                    guard let self, self.player?.currentItem === observedItem else { return }
                    switch observedItem.status {
                    case .failed:
                        let message = observedItem.error?.localizedDescription ?? "Unable to load stream"
                        self.stateMachine.noteBackendStatus(.failed(message))
                        self.teardownPlayer()
                        self.publishState()
                    case .readyToPlay, .unknown:
                        break
                    @unknown default:
                        break
                    }
                }
            }

            timeControlObservation = avPlayer.observe(\.timeControlStatus, options: [.initial, .new]) { [weak self] observedPlayer, _ in
                Task { @MainActor [weak self] in
                    guard let self, self.player === observedPlayer else { return }
                    switch observedPlayer.timeControlStatus {
                    case .playing:
                        self.stateMachine.noteBackendStatus(.playing)
                        self.publishState()
                    case .waitingToPlayAtSpecifiedRate:
                        if self.stateMachine.playbackEnabled
                            && !self.stateMachine.isVoiceActive
                            && !self.stateMachine.isAudioInterrupted
                            && !self.stateMachine.isPausedByDataSaver {
                            self.stateMachine.noteBackendStatus(.buffering)
                            self.publishState()
                        }
                    case .paused:
                        break
                    @unknown default:
                        break
                    }
                }
            }

            failedToPlayObserver = NotificationCenter.default.addObserver(
                forName: .AVPlayerItemFailedToPlayToEndTime,
                object: item,
                queue: .main
            ) { [weak self] notification in
                let err = notification.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? NSError
                let message = err?.localizedDescription ?? "Stream playback failed"
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.stateMachine.noteBackendStatus(.failed(message))
                    self.teardownPlayer()
                    self.publishState()
                }
            }

            avPlayer.play()
        #endif
    }

    private func teardownPlayer() {
        #if canImport(AVFoundation)
            itemStatusObservation?.invalidate()
            itemStatusObservation = nil
            timeControlObservation?.invalidate()
            timeControlObservation = nil
            if let failedToPlayObserver {
                NotificationCenter.default.removeObserver(failedToPlayObserver)
                self.failedToPlayObserver = nil
            }
            player?.pause()
            player?.replaceCurrentItem(with: nil)
            player = nil
        #endif
    }

    #if os(iOS) || os(visionOS)
        private func installInterruptionObserver() {
            interruptionObserver = NotificationCenter.default.addObserver(
                forName: AVAudioSession.interruptionNotification,
                object: AVAudioSession.sharedInstance(),
                queue: nil
            ) { [weak self] notification in
                guard let rawType = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                      let type = AVAudioSession.InterruptionType(rawValue: rawType) else {
                    return
                }
                let interrupted = (type == .began)
                var shouldResume = false
                if type == .ended,
                   let rawOptions = notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt {
                    let options = AVAudioSession.InterruptionOptions(rawValue: rawOptions)
                    shouldResume = options.contains(.shouldResume)
                }
                Task { @MainActor [weak self] in
                    self?.setAudioInterrupted(interrupted, shouldResume: shouldResume)
                }
            }
        }
    #endif

    private func publishState() {
        onStateChanged?(stateMachine.playbackState, stateMachine.playbackEnabled)
    }
}
