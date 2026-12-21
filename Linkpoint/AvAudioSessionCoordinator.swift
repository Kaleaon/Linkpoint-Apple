// Linkpoint for iOS — AVFAudio session coordinator for WebRTC voice and
// parcel audio streams, bound to `AudioFocusArbiter` (`AudioFocusPolicy.swift`).
//
// Concrete implementation of `VoiceAdapterAudioSession`
// (`WebRtcVoiceAdapter.swift:L264-L275`): saves the active
// `AVAudioSession` category/mode/options before switching to
// `.playAndRecord` + `.voiceChat` (voice) or `.playback` + `.default` (parcel
// media), ducks parcel streams to `0.2` while voice is active, pauses on audio
// interruption or headset removal (`.oldDeviceUnavailable`), supports explicit
// user recovery, and restores/deactivates idempotently when neither voice nor
// parcel media is active.
//
// Excluded from `LinkpointCore` in `Package.swift` so `swift test`
// stays platform-independent.

#if os(macOS) && canImport(AppKit)
    import AppKit
#endif
#if canImport(AVFAudio)
    import AVFAudio
#endif
#if canImport(AVFoundation)
    import AVFoundation
#endif
import Foundation

#if os(iOS) || os(visionOS)
    final class AvAudioSessionCoordinator: VoiceAdapterAudioSession, AudioSessionFocusBackend {
        private struct SavedSessionState {
            let category: AVAudioSession.Category
            let mode: AVAudioSession.Mode
            let options: AVAudioSession.CategoryOptions
        }

        private let lock = NSLock()
        private let focusCore = AudioFocusCoordinatorCore()
        private var savedState: SavedSessionState?
        private var isVoiceActive = false
        private var parcelMediaWanted = false
        private var inWorldAudioWanted = false
        private var isManagedByCallKit = false
        private var currentCaptureMode: ActiveVoiceCallPersistencePlan482.CaptureMode = .microphone
        private var interruptionObserver: NSObjectProtocol?
        private var routeChangeObserver: NSObjectProtocol?
        private var inWorldSoundInterruptionHandler: (@MainActor (Bool, Bool) -> Void)?
        private var inWorldSoundRouteChangeHandler: (@MainActor () -> Void)?

        /// Called on the main actor when an `AVAudioSession` interruption
        /// begins (`true`) or ends (`false`).
        var onInterruptionChanged: (@MainActor (Bool) -> Void)?

        /// Called on the main actor when `AudioFocusArbiter` suspends (`true`)
        /// or resumes (`false`) voice audio focus.
        var onFocusSuspensionChanged: (@MainActor (Bool) -> Void)?

        /// Called on the main actor when the audio route changes (e.g.
        /// Bluetooth headset connected/disconnected).
        var onRouteChanged: (@MainActor (AVAudioSession.RouteChangeReason) -> Void)?

        /// Called synchronously when CallKit (or direct non-CallKit activation)
        /// activates (`true`) or deactivates (`false`) the `AVAudioSession`, so
        /// `IosWebRtcVoiceEngine` can forward to `RTCAudioSession`.
        var onAudioSessionActivationChanged: ((Bool, AVAudioSession) -> Void)?

        /// True while `AudioFocusArbiter` has suspended voice capture due to an
        /// interruption, route device loss, or denied activation.
        var isVoiceAudioSuspended: Bool {
            focusCore.voiceSuspended
        }

        /// Called on the main actor when `AudioFocusArbiter` updates parcel
        /// media playback state (`.gained`, `.ducked`, `.paused`).
        var onMediaAudioStateChanged: (@MainActor (MediaAudioState, AudioSuspensionReason) -> Void)?

        /// Called on the main actor when `AudioFocusArbiter` updates in-world
        /// audio playback state (`.gained`, `.ducked`, `.paused`).
        var onInWorldAudioStateChanged: (@MainActor (MediaAudioState, AudioSuspensionReason) -> Void)?

        /// Called on the main actor when active spoken readout is preempted by
        /// WebRTC voice, an interruption, or headset disconnect.
        var onSpokenAudioPreempted: (@MainActor () -> Void)?

        /// Called on the main actor whenever the audio route changes, passing
        /// whether headphones are currently connected.
        var onSpokenReadoutRouteChanged: (@MainActor (Bool) -> Void)?

        /// Route probes for `HeadTrackedSpatialAudioPolicy` and `BinauralHrtfMixerPolicy`.
        var currentRouteIsHeadphones: Bool {
            let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
            return outputs.contains { desc in
                switch desc.portType {
                case .headphones, .bluetoothA2DP, .bluetoothHFP, .bluetoothLE, .usbAudio:
                    return true
                default:
                    return false
                }
            }
        }

        var currentRouteIsBuiltInSpeaker: Bool {
            let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
            guard !outputs.isEmpty else { return true }
            return outputs.allSatisfy { $0.portType == .builtInSpeaker || $0.portType == .builtInReceiver }
        }

        var isSystemSpatialAudioLikelyAvailable: Bool {
            let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
            return outputs.contains { $0.isSpatialAudioEnabled }
        }

        /// Called on the main actor when `AudioFocusArbiter` suspends (`true`)
        /// or resumes (`false`) microphone capture due to focus contention.
        var onMicrophoneSuspensionChanged: (@MainActor (Bool) -> Void)?

        /// Alias callback invoked alongside `onMicrophoneSuspensionChanged`.
        var onMicrophoneFocusSuspendedChanged: (@MainActor (Bool) -> Void)?

        var mediaAudioState: MediaAudioState {
            focusCore.mediaState
        }

        var audioSuspensionReason: AudioSuspensionReason {
            focusCore.suspension
        }

        init() {
            focusCore.attachBackend(self)
            focusCore.onMediaAudioStateChanged = { [weak self] state, suspension in
                Task { @MainActor [weak self] in
                    self?.onMediaAudioStateChanged?(state, suspension)
                    self?.onInWorldAudioStateChanged?(state, suspension)
                }
            }
            focusCore.onMicrophoneSuspensionChanged = { [weak self] suspended in
                Task { @MainActor [weak self] in
                    self?.onMicrophoneSuspensionChanged?(suspended)
                    self?.onMicrophoneFocusSuspendedChanged?(suspended)
                    self?.onFocusSuspensionChanged?(suspended)
                }
            }
            focusCore.onSpokenAudioPreempted = { [weak self] in
                Task { @MainActor [weak self] in
                    self?.onSpokenAudioPreempted?()
                }
            }
        }

        deinit {
            releaseAllAudioFocus()
        }

        // MARK: - Parcel Media Focus Arbitration

        /// Registers or clears parcel audio stream interest with `AudioFocusArbiter`.
        func setParcelMediaWanted(_ wanted: Bool) {
            lock.lock()
            parcelMediaWanted = wanted
            let anyMediaWanted = parcelMediaWanted || inWorldAudioWanted
            lock.unlock()
            if anyMediaWanted {
                ensureSessionSavedAndObserversInstalled()
            }
            focusCore.setMediaWanted(anyMediaWanted)
        }

        /// Registers or clears in-world 3D audio engine interest with `AudioFocusArbiter`.
        func setInWorldAudioWanted(_ wanted: Bool) {
            lock.lock()
            inWorldAudioWanted = wanted
            let anyMediaWanted = parcelMediaWanted || inWorldAudioWanted
            lock.unlock()
            if anyMediaWanted {
                ensureSessionSavedAndObserversInstalled()
            }
            focusCore.setMediaWanted(anyMediaWanted)
        }

        /// Requests transient spoken-audio focus, activating `.playback` +
        /// `.spokenAudio` + `.duckOthers` + `.interruptSpokenAudioAndMixWithOthers`
        /// and ducking parcel media to `0.2`. Returns `false` if denied.
        @discardableResult
        func requestSpokenAudioFocus(
            owner: String = AudioFocusCoordinatorCore.defaultSpokenAudioOwner
        ) -> Bool {
            ensureSessionSavedAndObserversInstalled()
            return focusCore.requestSpokenAudio(owner: owner)
        }

        /// Releases transient spoken-audio focus, restoring parcel media or
        /// notifying external audio apps on deactivation.
        func abandonSpokenAudioFocus(
            owner: String = AudioFocusCoordinatorCore.defaultSpokenAudioOwner
        ) {
            focusCore.endSpokenAudio(owner: owner)
        }

        /// Explicit user recovery after an interruption without `.shouldResume`,
        /// headphone disconnect, or denied activation.
        func requestParcelAudioRecovery() {
            ensureSessionSavedAndObserversInstalled()
            focusCore.explicitRecovery()
        }

        /// Alias for `requestParcelAudioRecovery()`.
        func requestExplicitAudioFocusRecovery() {
            requestParcelAudioRecovery()
        }

        /// Registers `InWorldSoundCoordinator` to receive audio interruption
        /// and route-change notifications alongside WebRTC voice and parcel
        /// media without altering voice or media focus arbitration.
        func registerInWorldSoundLifecycle(
            onInterruption: @escaping @MainActor (Bool, Bool) -> Void,
            onRouteChange: @escaping @MainActor () -> Void
        ) {
            ensureSessionSavedAndObserversInstalled()
            lock.lock()
            inWorldSoundInterruptionHandler = onInterruption
            inWorldSoundRouteChangeHandler = onRouteChange
            lock.unlock()
        }

        /// Unregisters `InWorldSoundCoordinator` lifecycle callbacks.
        func unregisterInWorldSoundLifecycle() {
            lock.lock()
            inWorldSoundInterruptionHandler = nil
            inWorldSoundRouteChangeHandler = nil
            lock.unlock()
        }

        /// Releases both voice and parcel media focus, restoring saved session
        /// state and deactivating `AVAudioSession` with `.notifyOthersOnDeactivation`.
        func releaseAllAudioFocus() {
            lock.lock()
            let wasVoice = isVoiceActive
            isVoiceActive = false
            parcelMediaWanted = false
            inWorldAudioWanted = false
            isManagedByCallKit = false
            let activationHandler = onAudioSessionActivationChanged
            lock.unlock()

            if wasVoice {
                activationHandler?(false, AVAudioSession.sharedInstance())
            }
            focusCore.release()
        }

        /// Suspends parcel media (and voice if `hasAudioBackgroundMode` is false)
        /// when the app enters `.background`, releasing `AVAudioSession` with
        /// `.notifyOthersOnDeactivation` when no active voice call holds background audio.
        func handleSceneDidEnterBackground(hasAudioBackgroundMode: Bool) {
            focusCore.enterBackground(hasAudioBackgroundMode: hasAudioBackgroundMode)
        }

        /// Clears background suspension on `.active` and restores parcel media if
        /// still wanted and no external interruption holds.
        func handleSceneDidBecomeActive() {
            focusCore.returnToForeground()
        }

        // MARK: - VoiceAdapterAudioSession

        /// Save the current `AVAudioSession` configuration and configure the
        /// category/mode per `ActiveVoiceCallPersistencePlan482` and `AudioFocusPolicy`:
        /// - `.microphone`: `.playAndRecord` + `.voiceChat` + `.duckOthers`
        /// - `.listenOnly`: `.playback` + `.voiceChat` + `.duckOthers`
        ///
        /// When `managedByCallKit` is `true`, category/mode are configured here
        /// and activation (`setActive(true)`) is owned by CallKit's
        /// `CXProviderDelegate.provider(_:didActivate:)`. Safe to call from any
        /// thread; saves prior state only once while active.
        func configureForVoiceCall(
            captureMode: ActiveVoiceCallPersistencePlan482.CaptureMode,
            managedByCallKit: Bool
        ) {
            ensureSessionSavedAndObserversInstalled()
            lock.lock()
            isVoiceActive = true
            currentCaptureMode = captureMode
            isManagedByCallKit = managedByCallKit
            lock.unlock()

            focusCore.requestVoice(
                owner: AudioFocusCoordinatorCore.defaultVoiceOwner,
                managedByCallKit: managedByCallKit
            )
        }

        /// Save the current `AVAudioSession` configuration and switch to the
        /// appropriate voice category/mode (`.playAndRecord`/`.voiceChat` when
        /// microphone capture is permitted, `.playback`/`.voiceChat` otherwise).
        /// Idempotent while already active (including when configured by CallKit)
        /// so the original state is never overwritten.
        func beginVoiceAudioSession() {
            lock.lock()
            let alreadyActive = isVoiceActive
            lock.unlock()
            guard !alreadyActive else { return }

            let captureMode: ActiveVoiceCallPersistencePlan482.CaptureMode =
                hasMicrophonePermission() ? .microphone : .listenOnly
            configureForVoiceCall(captureMode: captureMode, managedByCallKit: false)
        }

        /// Called synchronously from `CXProviderDelegate.provider(_:didActivate:)`
        /// when CallKit activates the audio session for an active voice call or
        /// resumes audio after a cellular call interruption ends.
        func handleCallKitDidActivate(_ audioSession: AVAudioSession) {
            lock.lock()
            let captureMode = currentCaptureMode
            let activationHandler = onAudioSessionActivationChanged
            lock.unlock()

            applyCategory(for: captureMode, on: audioSession)
            activationHandler?(true, audioSession)
            if focusCore.suspension == .interruption {
                focusCore.interruptionEnded(shouldResume: true)
            } else if focusCore.suspension != .none {
                focusCore.explicitRecovery()
            }
            Task { @MainActor [weak self] in
                self?.onInterruptionChanged?(false)
            }
        }

        /// Called synchronously from `CXProviderDelegate.provider(_:didDeactivate:)`
        /// when CallKit pauses audio (e.g., incoming cellular call) or ends the call.
        func handleCallKitDidDeactivate(_ audioSession: AVAudioSession) {
            lock.lock()
            let stillActiveCall = isVoiceActive
            let activationHandler = onAudioSessionActivationChanged
            lock.unlock()

            activationHandler?(false, audioSession)
            if stillActiveCall {
                focusCore.interruptionBegan()
                Task { @MainActor [weak self] in
                    self?.onInterruptionChanged?(true)
                }
            }
        }

        /// End the voice audio session via `AudioFocusArbiter`. If parcel media
        /// is still wanted, switches back to `.playback` and restores 1.0x volume;
        /// otherwise restores the saved `AVAudioSession` configuration and
        /// deactivates audio immediately so idle sessions comply with App Store
        /// Review Guideline 2.5.4. Strictly idempotent.
        func endVoiceAudioSession() {
            lock.lock()
            guard isVoiceActive else {
                lock.unlock()
                return
            }
            isVoiceActive = false
            isManagedByCallKit = false
            let activationHandler = onAudioSessionActivationChanged
            lock.unlock()

            activationHandler?(false, AVAudioSession.sharedInstance())
            focusCore.endVoice(
                owner: AudioFocusCoordinatorCore.defaultVoiceOwner,
                externalLoss: false
            )
        }

        /// Explicitly attempts to recover voice audio focus after a route loss,
        /// denied activation, or interruption without `shouldResume`.
        @discardableResult
        func requestExplicitVoiceRecovery() -> Bool {
            ensureSessionSavedAndObserversInstalled()
            focusCore.explicitRecovery()
            return !focusCore.voiceSuspended
        }

        // MARK: - AudioSessionFocusBackend

        func activateVoiceSession(managedByCallKit: Bool) -> Bool {
            lock.lock()
            let captureMode = currentCaptureMode
            let activationHandler = onAudioSessionActivationChanged
            lock.unlock()

            let session = AVAudioSession.sharedInstance()
            applyCategory(for: captureMode, on: session)
            if managedByCallKit {
                return true
            }
            do {
                try session.setActive(true)
                activationHandler?(true, session)
                return true
            } catch {
                lock.lock()
                isVoiceActive = false
                isManagedByCallKit = false
                lock.unlock()
                return false
            }
        }

        func activateMediaSession() -> Bool {
            ensureSessionSavedAndObserversInstalled()
            let session = AVAudioSession.sharedInstance()
            do {
                try session.setCategory(
                    .playback,
                    mode: .default,
                    options: [.duckOthers]
                )
                try session.setActive(true)
                return true
            } catch {
                return false
            }
        }

        func activateSpokenAudioSession() -> Bool {
            ensureSessionSavedAndObserversInstalled()
            let policy = AudioFocusPolicy.spokenAudioSession
            var options: AVAudioSession.CategoryOptions = []
            if policy.options.contains("duckOthers") {
                options.insert(.duckOthers)
            }
            if policy.options.contains("interruptSpokenAudioAndMixWithOthers") {
                options.insert(.interruptSpokenAudioAndMixWithOthers)
            }
            let session = AVAudioSession.sharedInstance()
            do {
                try session.setCategory(
                    .playback,
                    mode: .spokenAudio,
                    options: options
                )
                try session.setActive(true)
                return true
            } catch {
                return false
            }
        }

        func deactivateSessionNotifyOthers() {
            lock.lock()
            let previous = savedState
            savedState = nil
            removeNotificationObserversLocked()
            lock.unlock()

            Task { @MainActor [weak self] in
                self?.onFocusSuspensionChanged?(false)
            }

            let session = AVAudioSession.sharedInstance()
            if let previous {
                do {
                    try session.setCategory(
                        previous.category,
                        mode: previous.mode,
                        options: previous.options
                    )
                } catch {
                    // Best-effort restore.
                }
            }
            do {
                try session.setActive(false, options: .notifyOthersOnDeactivation)
            } catch {
                // Best-effort deactivation.
            }
        }

        private func ensureSessionSavedAndObserversInstalled() {
            lock.lock()
            let session = AVAudioSession.sharedInstance()
            if savedState == nil {
                savedState = SavedSessionState(
                    category: session.category,
                    mode: session.mode,
                    options: session.categoryOptions
                )
            }
            if interruptionObserver == nil && routeChangeObserver == nil {
                installNotificationObserversLocked()
            }
            lock.unlock()
        }

        private func applyCategory(
            for captureMode: ActiveVoiceCallPersistencePlan482.CaptureMode,
            on session: AVAudioSession
        ) {
            do {
                switch captureMode {
                case .microphone:
                    try session.setCategory(
                        .playAndRecord,
                        mode: .voiceChat,
                        options: [.allowBluetooth, .defaultToSpeaker, .duckOthers]
                    )
                case .listenOnly:
                    try session.setCategory(
                        .playback,
                        mode: .voiceChat,
                        options: [.duckOthers]
                    )
                }
            } catch {
                // Best-effort category configuration.
            }
        }

        // MARK: - Microphone permission (read-only inside engine; UI prompts)

        /// Read-only check used by `IosWebRtcVoiceEngine` when attaching the
        /// microphone track. Never triggers a system permission prompt.
        func hasMicrophonePermission() -> Bool {
            AVAudioApplication.shared.recordPermission == .granted
        }

        /// On-demand microphone permission request for the UI/bridge layer
        /// before joining a voice channel. Returns `true` if granted,
        /// `false` if denied (caller proceeds in listen-only mode).
        static func requestMicrophonePermission() async -> Bool {
            switch AVAudioApplication.shared.recordPermission {
            case .granted:
                return true
            case .denied:
                return false
            case .undetermined:
                return await AVAudioApplication.requestRecordPermission()
            @unknown default:
                return false
            }
        }

        // MARK: - Notification observers (always dispatched to @MainActor)

        private func installNotificationObserversLocked() {
            let center = NotificationCenter.default
            interruptionObserver = center.addObserver(
                forName: AVAudioSession.interruptionNotification,
                object: AVAudioSession.sharedInstance(),
                queue: nil
            ) { [weak self] notification in
                guard let self else { return }
                guard let rawType = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                      let type = AVAudioSession.InterruptionType(rawValue: rawType)
                else {
                    return
                }
                if type == .began {
                    self.focusCore.interruptionBegan()
                    let soundHandler = self.inWorldSoundInterruptionHandler
                    Task { @MainActor [weak self] in
                        self?.onInterruptionChanged?(true)
                        soundHandler?(true, false)
                    }
                } else if type == .ended {
                    let shouldResume: Bool
                    if let rawOptions = notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt {
                        let options = AVAudioSession.InterruptionOptions(rawValue: rawOptions)
                        shouldResume = options.contains(.shouldResume)
                    } else {
                        shouldResume = false
                    }
                    self.focusCore.interruptionEnded(shouldResume: shouldResume)
                    let soundHandler = self.inWorldSoundInterruptionHandler
                    Task { @MainActor [weak self] in
                        if shouldResume {
                            self?.onInterruptionChanged?(false)
                        }
                        soundHandler?(false, shouldResume)
                    }
                }
            }

            routeChangeObserver = center.addObserver(
                forName: AVAudioSession.routeChangeNotification,
                object: AVAudioSession.sharedInstance(),
                queue: nil
            ) { [weak self] notification in
                guard let self else { return }
                guard let rawReason = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                      let reason = AVAudioSession.RouteChangeReason(rawValue: rawReason)
                else {
                    return
                }
                switch reason {
                case .oldDeviceUnavailable:
                    self.focusCore.routeOldDeviceUnavailable()
                case .newDeviceAvailable:
                    self.focusCore.routeNewDeviceAvailable()
                default:
                    break
                }
                let routeHandler = self.inWorldSoundRouteChangeHandler
                let headphonesConnected = self.currentRouteIsHeadphones
                Task { @MainActor [weak self] in
                    self?.onRouteChanged?(reason)
                    self?.onSpokenReadoutRouteChanged?(headphonesConnected)
                    routeHandler?()
                }
            }
        }

        private func removeNotificationObserversLocked() {
            let center = NotificationCenter.default
            if let observer = interruptionObserver {
                center.removeObserver(observer)
                interruptionObserver = nil
            }
            if let observer = routeChangeObserver {
                center.removeObserver(observer)
                routeChangeObserver = nil
            }
        }
    }
#else
    /// macOS / non-AVAudioSession voice and parcel-media audio coordinator backed
    /// by `AudioFocusArbiter`, `AVAudioEngine` (CoreAudio host), and
    /// `AVCaptureDevice` microphone authorization checks.
    final class AvAudioSessionCoordinator: VoiceAdapterAudioSession, AudioSessionFocusBackend {
        enum RouteChangeReason: UInt {
            case unknown = 0
            case configurationChange = 1
        }

        private let lock = NSLock()
        private let focusCore = AudioFocusCoordinatorCore()
        private var isVoiceActive = false
        private var parcelMediaWanted = false
        private var inWorldAudioWanted = false
        private var inWorldSoundInterruptionHandler: (@MainActor (Bool, Bool) -> Void)?
        private var inWorldSoundRouteChangeHandler: (@MainActor () -> Void)?
        #if canImport(AVFAudio)
            private var engine: AVAudioEngine?
            private var configChangeObserver: NSObjectProtocol?
        #endif
        #if os(macOS) && canImport(AppKit)
            private var sleepObserver: NSObjectProtocol?
            private var wakeObserver: NSObjectProtocol?
        #endif

        /// Called on the main actor when an audio interruption begins (`true`) or ends (`false`).
        var onInterruptionChanged: (@MainActor (Bool) -> Void)?

        /// Called on the main actor when `AudioFocusArbiter` suspends (`true`) or resumes (`false`) voice focus.
        var onFocusSuspensionChanged: (@MainActor (Bool) -> Void)?

        /// Called on the main actor when the CoreAudio hardware configuration changes.
        var onRouteChanged: (@MainActor (RouteChangeReason) -> Void)?

        var isVoiceAudioSuspended: Bool {
            focusCore.voiceSuspended
        }

        @discardableResult
        func requestExplicitVoiceRecovery() -> Bool {
            focusCore.explicitRecovery()
            return !focusCore.voiceSuspended
        }

        /// Called on the main actor when `AudioFocusArbiter` updates parcel media state.
        var onMediaAudioStateChanged: (@MainActor (MediaAudioState, AudioSuspensionReason) -> Void)?

        /// Called on the main actor when `AudioFocusArbiter` updates in-world audio state.
        var onInWorldAudioStateChanged: (@MainActor (MediaAudioState, AudioSuspensionReason) -> Void)?

        /// Called on the main actor when active spoken readout is preempted.
        var onSpokenAudioPreempted: (@MainActor () -> Void)?

        /// Called on the main actor whenever the audio route changes.
        var onSpokenReadoutRouteChanged: (@MainActor (Bool) -> Void)?

        var currentRouteIsHeadphones: Bool { false }
        var currentRouteIsBuiltInSpeaker: Bool { false }
        var isSystemSpatialAudioLikelyAvailable: Bool { false }

        /// Called on the main actor when `AudioFocusArbiter` updates mic suspension.
        var onMicrophoneSuspensionChanged: (@MainActor (Bool) -> Void)?

        /// Alias callback invoked alongside `onMicrophoneSuspensionChanged`.
        var onMicrophoneFocusSuspendedChanged: (@MainActor (Bool) -> Void)?

        var mediaAudioState: MediaAudioState {
            focusCore.mediaState
        }

        var audioSuspensionReason: AudioSuspensionReason {
            focusCore.suspension
        }

        init() {
            focusCore.attachBackend(self)
            focusCore.onMediaAudioStateChanged = { [weak self] state, suspension in
                Task { @MainActor [weak self] in
                    self?.onMediaAudioStateChanged?(state, suspension)
                    self?.onInWorldAudioStateChanged?(state, suspension)
                }
            }
            focusCore.onMicrophoneSuspensionChanged = { [weak self] suspended in
                Task { @MainActor [weak self] in
                    self?.onMicrophoneSuspensionChanged?(suspended)
                    self?.onMicrophoneFocusSuspendedChanged?(suspended)
                    self?.onFocusSuspensionChanged?(suspended)
                }
            }
            focusCore.onSpokenAudioPreempted = { [weak self] in
                Task { @MainActor [weak self] in
                    self?.onSpokenAudioPreempted?()
                }
            }
        }

        deinit {
            releaseAllAudioFocus()
        }

        func setParcelMediaWanted(_ wanted: Bool) {
            lock.lock()
            parcelMediaWanted = wanted
            let anyMediaWanted = parcelMediaWanted || inWorldAudioWanted
            lock.unlock()
            focusCore.setMediaWanted(anyMediaWanted)
        }

        func setInWorldAudioWanted(_ wanted: Bool) {
            lock.lock()
            inWorldAudioWanted = wanted
            let anyMediaWanted = parcelMediaWanted || inWorldAudioWanted
            lock.unlock()
            focusCore.setMediaWanted(anyMediaWanted)
        }

        @discardableResult
        func requestSpokenAudioFocus(
            owner: String = AudioFocusCoordinatorCore.defaultSpokenAudioOwner
        ) -> Bool {
            focusCore.requestSpokenAudio(owner: owner)
        }

        func abandonSpokenAudioFocus(
            owner: String = AudioFocusCoordinatorCore.defaultSpokenAudioOwner
        ) {
            focusCore.endSpokenAudio(owner: owner)
        }

        func requestParcelAudioRecovery() {
            focusCore.explicitRecovery()
        }

        func requestExplicitAudioFocusRecovery() {
            requestParcelAudioRecovery()
        }

        func registerInWorldSoundLifecycle(
            onInterruption: @escaping @MainActor (Bool, Bool) -> Void,
            onRouteChange: @escaping @MainActor () -> Void
        ) {
            lock.lock()
            inWorldSoundInterruptionHandler = onInterruption
            inWorldSoundRouteChangeHandler = onRouteChange
            lock.unlock()
        }

        func unregisterInWorldSoundLifecycle() {
            lock.lock()
            inWorldSoundInterruptionHandler = nil
            inWorldSoundRouteChangeHandler = nil
            lock.unlock()
        }

        func releaseAllAudioFocus() {
            lock.lock()
            isVoiceActive = false
            parcelMediaWanted = false
            inWorldAudioWanted = false
            lock.unlock()
            focusCore.release()
        }

        func handleSceneDidEnterBackground(hasAudioBackgroundMode: Bool) {
            focusCore.enterBackground(hasAudioBackgroundMode: hasAudioBackgroundMode)
        }

        func handleSceneDidBecomeActive() {
            focusCore.returnToForeground()
        }

        func beginVoiceAudioSession() {
            lock.lock()
            guard !isVoiceActive else {
                lock.unlock()
                return
            }
            isVoiceActive = true
            lock.unlock()
            focusCore.requestVoice(owner: AudioFocusCoordinatorCore.defaultVoiceOwner)
        }

        func endVoiceAudioSession() {
            lock.lock()
            guard isVoiceActive else {
                lock.unlock()
                return
            }
            isVoiceActive = false
            lock.unlock()
            focusCore.endVoice(owner: AudioFocusCoordinatorCore.defaultVoiceOwner)
        }

        func activateVoiceSession(managedByCallKit: Bool) -> Bool {
            lock.lock()
            installCoreAudioObserversLocked()
            lock.unlock()
            return true
        }

        func activateMediaSession() -> Bool {
            lock.lock()
            installCoreAudioObserversLocked()
            lock.unlock()
            return true
        }

        func activateSpokenAudioSession() -> Bool {
            lock.lock()
            installCoreAudioObserversLocked()
            lock.unlock()
            return true
        }

        private func installCoreAudioObserversLocked() {
            #if canImport(AVFAudio)
                if engine == nil {
                    let audioEngine = AVAudioEngine()
                    engine = audioEngine
                    configChangeObserver = NotificationCenter.default.addObserver(
                        forName: .AVAudioEngineConfigurationChange,
                        object: audioEngine,
                        queue: nil
                    ) { [weak self] _ in
                        let routeHandler = self?.inWorldSoundRouteChangeHandler
                        Task { @MainActor [weak self] in
                            self?.onRouteChanged?(.configurationChange)
                            routeHandler?()
                        }
                    }
                }
            #endif
            #if os(macOS) && canImport(AppKit)
                let workspaceCenter = NSWorkspace.shared.notificationCenter
                if sleepObserver == nil {
                    sleepObserver = workspaceCenter.addObserver(
                        forName: NSWorkspace.willSleepNotification,
                        object: nil,
                        queue: nil
                    ) { [weak self] _ in
                        guard let self else { return }
                        self.focusCore.interruptionBegan()
                        Task { @MainActor [weak self] in
                            self?.onInterruptionChanged?(true)
                        }
                    }
                }
                if wakeObserver == nil {
                    wakeObserver = workspaceCenter.addObserver(
                        forName: NSWorkspace.didWakeNotification,
                        object: nil,
                        queue: nil
                    ) { [weak self] _ in
                        guard let self else { return }
                        self.focusCore.interruptionEnded(shouldResume: true)
                        Task { @MainActor [weak self] in
                            self?.onInterruptionChanged?(false)
                        }
                    }
                }
            #endif
        }

        func deactivateSessionNotifyOthers() {
            lock.lock()
            #if canImport(AVFAudio)
                if let observer = configChangeObserver {
                    NotificationCenter.default.removeObserver(observer)
                    configChangeObserver = nil
                }
                engine?.stop()
                engine = nil
            #endif
            #if os(macOS) && canImport(AppKit)
                let workspaceCenter = NSWorkspace.shared.notificationCenter
                if let observer = sleepObserver {
                    workspaceCenter.removeObserver(observer)
                    sleepObserver = nil
                }
                if let observer = wakeObserver {
                    workspaceCenter.removeObserver(observer)
                    wakeObserver = nil
                }
            #endif
            lock.unlock()
        }

        func hasMicrophonePermission() -> Bool {
            #if os(macOS) && canImport(AVFoundation)
                return AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
            #else
                return false
            #endif
        }

        static func requestMicrophonePermission() async -> Bool {
            #if os(macOS) && canImport(AVFoundation)
                switch AVCaptureDevice.authorizationStatus(for: .audio) {
                case .authorized:
                    return true
                case .denied, .restricted:
                    return false
                case .notDetermined:
                    return await AVCaptureDevice.requestAccess(for: .audio)
                @unknown default:
                    return false
                }
            #else
                return false
            #endif
        }
    }
#endif
