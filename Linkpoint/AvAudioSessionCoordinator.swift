// Linkpoint for iOS — AVFAudio session coordinator for WebRTC voice.
//
// Concrete implementation of `VoiceAdapterAudioSession`
// (`WebRtcVoiceAdapter.swift:L264-L275`): saves the active
// `AVAudioSession` category/mode/options before switching to
// `.playAndRecord` + `.voiceChat`, and restores them idempotently on
// teardown. Never prompts for microphone permission inside the voice
// engine — permission requests belong to the UI/bridge layer, while
// this coordinator exposes a read-only `hasMicrophonePermission()`
// check for listen-only fallback (`WebRtcAdapterContract.listenOnlyWithoutMicrophone`).
//
// Excluded from `LinkpointCore` in `Package.swift` so `swift test`
// stays platform-independent.

#if canImport(AVFAudio)
    import AVFAudio
#endif
#if canImport(AVFoundation)
    import AVFoundation
#endif
import Foundation

#if os(iOS) || os(visionOS)
    final class AvAudioSessionCoordinator: VoiceAdapterAudioSession {
        private struct SavedSessionState {
            let category: AVAudioSession.Category
            let mode: AVAudioSession.Mode
            let options: AVAudioSession.CategoryOptions
        }

        private let lock = NSLock()
        private let voiceFocusOwner = "webrtc_voice"
        private var focusArbiter = AudioFocusArbiter()
        private var savedState: SavedSessionState?
        private var isVoiceActive = false
        private var isManagedByCallKit = false
        private var currentCaptureMode: ActiveVoiceCallPersistencePlan482.CaptureMode = .microphone
        private var interruptionObserver: NSObjectProtocol?
        private var routeChangeObserver: NSObjectProtocol?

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
            lock.lock()
            defer { lock.unlock() }
            return focusArbiter.voiceSuspended
        }

        deinit {
            endVoiceAudioSession()
        }

        // MARK: - VoiceAdapterAudioSession

        /// Save the current `AVAudioSession` configuration and configure the
        /// category/mode per `ActiveVoiceCallPersistencePlan482`:
        /// - `.microphone`: `.playAndRecord` + `.voiceChat`
        /// - `.listenOnly`: `.playback` + `.voiceChat`
        ///
        /// When `managedByCallKit` is `true`, category/mode are configured here
        /// and activation (`setActive(true)`) is owned by CallKit's
        /// `CXProviderDelegate.provider(_:didActivate:)`. Safe to call from any
        /// thread; saves prior state only once while active.
        func configureForVoiceCall(
            captureMode: ActiveVoiceCallPersistencePlan482.CaptureMode,
            managedByCallKit: Bool
        ) {
            lock.lock()
            let session = AVAudioSession.sharedInstance()
            if !isVoiceActive {
                savedState = SavedSessionState(
                    category: session.category,
                    mode: session.mode,
                    options: session.categoryOptions
                )
                isVoiceActive = true
                installNotificationObserversLocked()
            }
            currentCaptureMode = captureMode
            isManagedByCallKit = managedByCallKit
            let actions = focusArbiter.requestVoice(owner: voiceFocusOwner)
            let suspended = focusArbiter.voiceSuspended
            let activationHandler = onAudioSessionActivationChanged
            lock.unlock()

            if actions.contains(.suspendMicrophone) {
                Task { @MainActor [weak self] in
                    self?.onFocusSuspensionChanged?(suspended)
                }
                return
            }

            applyCategory(for: captureMode, on: session)
            if !managedByCallKit {
                do {
                    try session.setActive(true)
                    activationHandler?(true, session)
                    Task { @MainActor [weak self] in
                        self?.onFocusSuspensionChanged?(false)
                    }
                } catch {
                    lock.lock()
                    _ = focusArbiter.voiceActivationDenied(owner: voiceFocusOwner)
                    let deniedSuspended = focusArbiter.voiceSuspended
                    lock.unlock()
                    Task { @MainActor [weak self] in
                        self?.onFocusSuspensionChanged?(deniedSuspended)
                    }
                }
            }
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
                Task { @MainActor [weak self] in
                    self?.onInterruptionChanged?(true)
                }
            }
        }

        /// Restore the saved `AVAudioSession` configuration and deactivate audio
        /// immediately so idle sessions comply with App Store Review Guideline 2.5.4.
        /// Strictly idempotent: subsequent calls after the first restore are no-ops.
        func endVoiceAudioSession() {
            lock.lock()
            guard isVoiceActive else {
                lock.unlock()
                return
            }
            isVoiceActive = false
            isManagedByCallKit = false
            _ = focusArbiter.endVoice(owner: voiceFocusOwner, externalLoss: false)
            let previous = savedState
            savedState = nil
            let activationHandler = onAudioSessionActivationChanged
            removeNotificationObserversLocked()
            lock.unlock()

            Task { @MainActor [weak self] in
                self?.onFocusSuspensionChanged?(false)
            }

            let session = AVAudioSession.sharedInstance()
            activationHandler?(false, session)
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

        /// Explicitly attempts to recover voice audio focus after a route loss,
        /// denied activation, or interruption without `shouldResume`.
        @discardableResult
        func requestExplicitVoiceRecovery() -> Bool {
            lock.lock()
            let actions = focusArbiter.explicitRecovery()
            let captureMode = currentCaptureMode
            let managedByCallKit = isManagedByCallKit
            let suspended = focusArbiter.voiceSuspended
            let activationHandler = onAudioSessionActivationChanged
            lock.unlock()

            guard actions.contains(.activateVoiceSession) else {
                Task { @MainActor [weak self] in
                    self?.onFocusSuspensionChanged?(suspended)
                }
                return !suspended
            }

            let session = AVAudioSession.sharedInstance()
            applyCategory(for: captureMode, on: session)
            if !managedByCallKit {
                do {
                    try session.setActive(true)
                    activationHandler?(true, session)
                } catch {
                    lock.lock()
                    _ = focusArbiter.voiceActivationDenied(owner: voiceFocusOwner)
                    let deniedSuspended = focusArbiter.voiceSuspended
                    lock.unlock()
                    Task { @MainActor [weak self] in
                        self?.onFocusSuspensionChanged?(deniedSuspended)
                    }
                    return false
                }
            }
            Task { @MainActor [weak self] in
                self?.onFocusSuspensionChanged?(false)
            }
            return true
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
                      let type = AVAudioSession.InterruptionType(rawValue: rawType) else {
                    return
                }
                let interrupted = (type == .began)
                let shouldResume: Bool
                if type == .ended,
                   let rawOptions = notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt {
                    let options = AVAudioSession.InterruptionOptions(rawValue: rawOptions)
                    shouldResume = options.contains(.shouldResume)
                } else {
                    shouldResume = false
                }

                self.lock.lock()
                let actions: [AudioFocusAction]
                if interrupted {
                    actions = self.focusArbiter.interruptionBegan()
                } else {
                    actions = self.focusArbiter.interruptionEnded(shouldResume: shouldResume)
                }
                let captureMode = self.currentCaptureMode
                let suspended = self.focusArbiter.voiceSuspended
                self.lock.unlock()

                if actions.contains(.activateVoiceSession) {
                    let audioSession = AVAudioSession.sharedInstance()
                    self.applyCategory(for: captureMode, on: audioSession)
                    try? audioSession.setActive(true)
                }
                Task { @MainActor [weak self] in
                    self?.onFocusSuspensionChanged?(suspended)
                    self?.onInterruptionChanged?(interrupted)
                }
            }

            routeChangeObserver = center.addObserver(
                forName: AVAudioSession.routeChangeNotification,
                object: AVAudioSession.sharedInstance(),
                queue: nil
            ) { [weak self] notification in
                guard let self else { return }
                guard let rawReason = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                      let reason = AVAudioSession.RouteChangeReason(rawValue: rawReason) else {
                    return
                }
                var suspensionUpdate: Bool?
                self.lock.lock()
                switch reason {
                case .oldDeviceUnavailable:
                    _ = self.focusArbiter.routeOldDeviceUnavailable()
                    suspensionUpdate = self.focusArbiter.voiceSuspended
                case .newDeviceAvailable:
                    _ = self.focusArbiter.routeNewDeviceAvailable()
                default:
                    break
                }
                self.lock.unlock()
                Task { @MainActor [weak self] in
                    if let suspensionUpdate {
                        self?.onFocusSuspensionChanged?(suspensionUpdate)
                    }
                    self?.onRouteChanged?(reason)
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
    /// macOS / non-AVAudioSession voice audio coordinator backed by `AVAudioEngine`
    /// (CoreAudio host) and `AVCaptureDevice` microphone authorization checks.
    final class AvAudioSessionCoordinator: VoiceAdapterAudioSession {
        enum RouteChangeReason: UInt {
            case unknown = 0
            case configurationChange = 1
        }

        private let lock = NSLock()
        private var isVoiceActive = false
        #if canImport(AVFAudio)
            private var engine: AVAudioEngine?
            private var configChangeObserver: NSObjectProtocol?
        #endif

        /// Called on the main actor when an audio interruption begins (`true`) or ends (`false`).
        var onInterruptionChanged: (@MainActor (Bool) -> Void)?

        /// Called on the main actor when `AudioFocusArbiter` suspends (`true`) or resumes (`false`) voice focus.
        var onFocusSuspensionChanged: (@MainActor (Bool) -> Void)?

        /// Called on the main actor when the CoreAudio hardware configuration changes.
        var onRouteChanged: (@MainActor (RouteChangeReason) -> Void)?

        var isVoiceAudioSuspended: Bool { false }

        @discardableResult
        func requestExplicitVoiceRecovery() -> Bool { true }

        deinit {
            endVoiceAudioSession()
        }

        func beginVoiceAudioSession() {
            lock.lock()
            guard !isVoiceActive else {
                lock.unlock()
                return
            }
            isVoiceActive = true
            #if canImport(AVFAudio)
                let audioEngine = AVAudioEngine()
                engine = audioEngine
                configChangeObserver = NotificationCenter.default.addObserver(
                    forName: .AVAudioEngineConfigurationChange,
                    object: audioEngine,
                    queue: nil
                ) { [weak self] _ in
                    Task { @MainActor [weak self] in
                        self?.onRouteChanged?(.configurationChange)
                    }
                }
            #endif
            lock.unlock()
        }

        func endVoiceAudioSession() {
            lock.lock()
            guard isVoiceActive else {
                lock.unlock()
                return
            }
            isVoiceActive = false
            #if canImport(AVFAudio)
                if let observer = configChangeObserver {
                    NotificationCenter.default.removeObserver(observer)
                    configChangeObserver = nil
                }
                engine?.stop()
                engine = nil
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
