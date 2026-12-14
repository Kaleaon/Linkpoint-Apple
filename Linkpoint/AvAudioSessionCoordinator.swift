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

        private static let voiceFocusOwner = "webrtc-voice"

        private let lock = NSLock()
        private var arbiter = AudioFocusArbiter()
        private var savedState: SavedSessionState?
        private var isSessionOwned = false
        private var isVoiceActive = false
        private var isManagedByCallKit = false
        private var currentCaptureMode: ActiveVoiceCallPersistencePlan482.CaptureMode = .microphone
        private var interruptionObserver: NSObjectProtocol?
        private var routeChangeObserver: NSObjectProtocol?

        /// Called on the main actor when an `AVAudioSession` interruption
        /// begins (`true`) or ends (`false`).
        var onInterruptionChanged: (@MainActor (Bool) -> Void)?

        /// Called on the main actor when the audio route changes (e.g.
        /// Bluetooth headset connected/disconnected).
        var onRouteChanged: (@MainActor (AVAudioSession.RouteChangeReason) -> Void)?

        /// Called synchronously when CallKit (or direct non-CallKit activation)
        /// activates (`true`) or deactivates (`false`) the `AVAudioSession`, so
        /// `IosWebRtcVoiceEngine` can forward to `RTCAudioSession`.
        var onAudioSessionActivationChanged: ((Bool, AVAudioSession) -> Void)?

        /// Called on the main actor whenever `AudioFocusArbiter` changes parcel
        /// media playback state (`.gained`, `.ducked` at `0.2`, or `.paused`)
        /// or suspension reason.
        var onMediaAudioStateChanged: (@MainActor (MediaAudioState, AudioSuspensionReason) -> Void)?

        /// Called on the main actor when `AudioFocusArbiter` suspends (`true`)
        /// or resumes (`false`) microphone capture due to focus loss/recovery.
        var onMicrophoneFocusSuspendedChanged: (@MainActor (Bool) -> Void)?

        deinit {
            releaseAllAudioFocus()
        }

        // MARK: - VoiceAdapterAudioSession

        /// Save the current `AVAudioSession` configuration and configure the
        /// category/mode per `ActiveVoiceCallPersistencePlan482` and
        /// `AudioFocusArbiter`:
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
            lock.lock()
            let session = AVAudioSession.sharedInstance()
            captureSavedStateIfNeededLocked(session: session)
            isVoiceActive = true
            currentCaptureMode = captureMode
            isManagedByCallKit = managedByCallKit
            let actions = arbiter.requestVoice(owner: Self.voiceFocusOwner)
            let mediaState = arbiter.mediaState
            let suspension = arbiter.suspension
            lock.unlock()

            performActions(
                actions,
                mediaState: mediaState,
                suspension: suspension,
                captureMode: captureMode,
                managedByCallKit: managedByCallKit,
                on: session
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
            let actions = arbiter.interruptionEnded(shouldResume: true)
            let mediaState = arbiter.mediaState
            let suspension = arbiter.suspension
            lock.unlock()

            applyVoiceCategory(for: captureMode, on: audioSession)
            activationHandler?(true, audioSession)
            dispatchMediaAndMicActions(actions, mediaState: mediaState, suspension: suspension)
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
            let actions = stillActiveCall ? arbiter.interruptionBegan() : []
            let mediaState = arbiter.mediaState
            let suspension = arbiter.suspension
            lock.unlock()

            activationHandler?(false, audioSession)
            if stillActiveCall {
                dispatchMediaAndMicActions(actions, mediaState: mediaState, suspension: suspension)
                Task { @MainActor [weak self] in
                    self?.onInterruptionChanged?(true)
                }
            }
        }

        /// End voice audio focus. If parcel media is still wanted, `AudioFocusArbiter`
        /// switches back to `.playback`/`.default` and restores full parcel audio
        /// volume (`1.0`); otherwise restores the saved `AVAudioSession` and
        /// deactivates immediately (App Store Review Guideline 2.5.4).
        func endVoiceAudioSession() {
            lock.lock()
            guard isVoiceActive else {
                lock.unlock()
                return
            }
            isVoiceActive = false
            isManagedByCallKit = false
            let actions = arbiter.endVoice(owner: Self.voiceFocusOwner, externalLoss: false)
            let mediaState = arbiter.mediaState
            let suspension = arbiter.suspension
            let activationHandler = onAudioSessionActivationChanged
            let captureMode = currentCaptureMode
            lock.unlock()

            let session = AVAudioSession.sharedInstance()
            activationHandler?(false, session)
            performActions(
                actions,
                mediaState: mediaState,
                suspension: suspension,
                captureMode: captureMode,
                managedByCallKit: false,
                on: session
            )
        }

        // MARK: - Parcel Media & Explicit Audio Focus Recovery

        /// Expresses whether the parcel audio stream currently wants playback.
        /// While voice is active, `AudioFocusArbiter` keeps parcel streams ducked
        /// at `0.2` without disturbing the voice session.
        func setParcelMediaWanted(_ wanted: Bool) {
            lock.lock()
            let session = AVAudioSession.sharedInstance()
            if wanted {
                captureSavedStateIfNeededLocked(session: session)
            }
            let actions = arbiter.setMediaWanted(wanted)
            let mediaState = arbiter.mediaState
            let suspension = arbiter.suspension
            let captureMode = currentCaptureMode
            let managedByCallKit = isManagedByCallKit
            lock.unlock()

            performActions(
                actions,
                mediaState: mediaState,
                suspension: suspension,
                captureMode: captureMode,
                managedByCallKit: managedByCallKit,
                on: session
            )
        }

        /// Explicit user recovery (Resume Audio / Unmute / PTT press) after an
        /// interruption without `.shouldResume`, headset unplug, or denied activation.
        func requestExplicitAudioFocusRecovery() {
            lock.lock()
            let session = AVAudioSession.sharedInstance()
            let actions = arbiter.explicitRecovery()
            let mediaState = arbiter.mediaState
            let suspension = arbiter.suspension
            let captureMode = currentCaptureMode
            let managedByCallKit = isManagedByCallKit
            lock.unlock()

            performActions(
                actions,
                mediaState: mediaState,
                suspension: suspension,
                captureMode: captureMode,
                managedByCallKit: managedByCallKit,
                on: session
            )
        }

        /// Clean teardown on logout or deinit: releases both voice and parcel
        /// media focus and deactivates `AVAudioSession` with `.notifyOthersOnDeactivation`.
        func releaseAllAudioFocus() {
            lock.lock()
            let wasVoice = isVoiceActive
            isVoiceActive = false
            isManagedByCallKit = false
            let actions = arbiter.release()
            let mediaState = arbiter.mediaState
            let suspension = arbiter.suspension
            let activationHandler = onAudioSessionActivationChanged
            lock.unlock()

            let session = AVAudioSession.sharedInstance()
            if wasVoice {
                activationHandler?(false, session)
            }
            performActions(
                actions,
                mediaState: mediaState,
                suspension: suspension,
                captureMode: .microphone,
                managedByCallKit: false,
                on: session
            )
        }

        // MARK: - Action Execution

        private func captureSavedStateIfNeededLocked(session: AVAudioSession) {
            guard !isSessionOwned else { return }
            savedState = SavedSessionState(
                category: session.category,
                mode: session.mode,
                options: session.categoryOptions
            )
            isSessionOwned = true
            installNotificationObserversLocked()
        }

        private func performActions(
            _ actions: [AudioFocusAction],
            mediaState: MediaAudioState,
            suspension: AudioSuspensionReason,
            captureMode: ActiveVoiceCallPersistencePlan482.CaptureMode,
            managedByCallKit: Bool,
            on session: AVAudioSession
        ) {
            for action in actions {
                switch action {
                case .activateVoiceSession:
                    applyVoiceCategory(for: captureMode, on: session)
                    if !managedByCallKit {
                        do {
                            try session.setActive(true)
                            lock.lock()
                            let handler = onAudioSessionActivationChanged
                            lock.unlock()
                            handler?(true, session)
                        } catch {
                            handleVoiceActivationDenied(on: session)
                            return
                        }
                    }
                case .activateMediaSession:
                    applyMediaCategory(on: session)
                    do {
                        try session.setActive(true)
                    } catch {
                        // Best-effort activation for parcel media.
                    }
                case .deactivateNotifyOthers:
                    deactivateAndRestoreSession(on: session)
                case .duckParcelStreams, .restoreParcelStreams, .pauseParcelStreams:
                    Task { @MainActor [weak self] in
                        self?.onMediaAudioStateChanged?(mediaState, suspension)
                    }
                case .suspendMicrophone:
                    Task { @MainActor [weak self] in
                        self?.onMicrophoneFocusSuspendedChanged?(true)
                    }
                case .resumeMicrophone:
                    Task { @MainActor [weak self] in
                        self?.onMicrophoneFocusSuspendedChanged?(false)
                    }
                }
            }
        }

        private func dispatchMediaAndMicActions(
            _ actions: [AudioFocusAction],
            mediaState: MediaAudioState,
            suspension: AudioSuspensionReason
        ) {
            for action in actions {
                switch action {
                case .duckParcelStreams, .restoreParcelStreams, .pauseParcelStreams:
                    Task { @MainActor [weak self] in
                        self?.onMediaAudioStateChanged?(mediaState, suspension)
                    }
                case .suspendMicrophone:
                    Task { @MainActor [weak self] in
                        self?.onMicrophoneFocusSuspendedChanged?(true)
                    }
                case .resumeMicrophone:
                    Task { @MainActor [weak self] in
                        self?.onMicrophoneFocusSuspendedChanged?(false)
                    }
                case .activateVoiceSession, .activateMediaSession, .deactivateNotifyOthers:
                    break
                }
            }
        }

        private func handleVoiceActivationDenied(on session: AVAudioSession) {
            lock.lock()
            isVoiceActive = false
            isManagedByCallKit = false
            let fallbackActions = arbiter.voiceActivationDenied(owner: Self.voiceFocusOwner)
            let mediaState = arbiter.mediaState
            let suspension = arbiter.suspension
            let captureMode = currentCaptureMode
            lock.unlock()

            performActions(
                fallbackActions,
                mediaState: mediaState,
                suspension: suspension,
                captureMode: captureMode,
                managedByCallKit: false,
                on: session
            )
        }

        private func deactivateAndRestoreSession(on session: AVAudioSession) {
            lock.lock()
            guard isSessionOwned else {
                lock.unlock()
                return
            }
            isSessionOwned = false
            let previous = savedState
            savedState = nil
            removeNotificationObserversLocked()
            lock.unlock()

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

        private func applyVoiceCategory(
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

        private func applyMediaCategory(on session: AVAudioSession) {
            do {
                try session.setCategory(
                    .playback,
                    mode: .default,
                    options: [.duckOthers]
                )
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
                let actions = interrupted
                    ? self.arbiter.interruptionBegan()
                    : self.arbiter.interruptionEnded(shouldResume: shouldResume)
                let mediaState = self.arbiter.mediaState
                let suspension = self.arbiter.suspension
                let captureMode = self.currentCaptureMode
                let managedByCallKit = self.isManagedByCallKit
                self.lock.unlock()

                self.performActions(
                    actions,
                    mediaState: mediaState,
                    suspension: suspension,
                    captureMode: captureMode,
                    managedByCallKit: managedByCallKit,
                    on: AVAudioSession.sharedInstance()
                )
                Task { @MainActor [weak self] in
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
                      let reason = AVAudioSession.RouteChangeReason(rawValue: rawReason)
                else {
                    return
                }
                let actions: [AudioFocusAction]
                let mediaState: MediaAudioState
                let suspension: AudioSuspensionReason
                let captureMode: ActiveVoiceCallPersistencePlan482.CaptureMode
                let managedByCallKit: Bool

                self.lock.lock()
                switch reason {
                case .oldDeviceUnavailable:
                    actions = self.arbiter.routeOldDeviceUnavailable()
                case .newDeviceAvailable:
                    actions = self.arbiter.routeNewDeviceAvailable()
                default:
                    actions = []
                }
                mediaState = self.arbiter.mediaState
                suspension = self.arbiter.suspension
                captureMode = self.currentCaptureMode
                managedByCallKit = self.isManagedByCallKit
                self.lock.unlock()

                if !actions.isEmpty {
                    self.performActions(
                        actions,
                        mediaState: mediaState,
                        suspension: suspension,
                        captureMode: captureMode,
                        managedByCallKit: managedByCallKit,
                        on: AVAudioSession.sharedInstance()
                    )
                }
                Task { @MainActor [weak self] in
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
    /// macOS / non-AVAudioSession voice and parcel-media audio coordinator backed
    /// by `AudioFocusArbiter`, `AVAudioEngine` (CoreAudio host), and
    /// `AVCaptureDevice` microphone authorization checks.
    final class AvAudioSessionCoordinator: VoiceAdapterAudioSession {
        enum RouteChangeReason: UInt {
            case unknown = 0
            case configurationChange = 1
        }

        private static let voiceFocusOwner = "webrtc-voice"

        private let lock = NSLock()
        private var arbiter = AudioFocusArbiter()
        private var isVoiceActive = false
        #if canImport(AVFAudio)
            private var engine: AVAudioEngine?
            private var configChangeObserver: NSObjectProtocol?
        #endif

        /// Called on the main actor when an audio interruption begins (`true`) or ends (`false`).
        var onInterruptionChanged: (@MainActor (Bool) -> Void)?

        /// Called on the main actor when the CoreAudio hardware configuration changes.
        var onRouteChanged: (@MainActor (RouteChangeReason) -> Void)?

        /// Called on the main actor when `AudioFocusArbiter` updates parcel media
        /// ducking/pause state.
        var onMediaAudioStateChanged: (@MainActor (MediaAudioState, AudioSuspensionReason) -> Void)?

        /// Called on the main actor when `AudioFocusArbiter` suspends/resumes mic capture.
        var onMicrophoneFocusSuspendedChanged: (@MainActor (Bool) -> Void)?

        deinit {
            releaseAllAudioFocus()
        }

        func beginVoiceAudioSession() {
            lock.lock()
            guard !isVoiceActive else {
                lock.unlock()
                return
            }
            isVoiceActive = true
            let actions = arbiter.requestVoice(owner: Self.voiceFocusOwner)
            let mediaState = arbiter.mediaState
            let suspension = arbiter.suspension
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
            dispatchMacActions(actions, mediaState: mediaState, suspension: suspension)
        }

        func endVoiceAudioSession() {
            lock.lock()
            guard isVoiceActive else {
                lock.unlock()
                return
            }
            isVoiceActive = false
            let actions = arbiter.endVoice(owner: Self.voiceFocusOwner, externalLoss: false)
            let mediaState = arbiter.mediaState
            let suspension = arbiter.suspension
            #if canImport(AVFAudio)
                if let observer = configChangeObserver {
                    NotificationCenter.default.removeObserver(observer)
                    configChangeObserver = nil
                }
                engine?.stop()
                engine = nil
            #endif
            lock.unlock()
            dispatchMacActions(actions, mediaState: mediaState, suspension: suspension)
        }

        func setParcelMediaWanted(_ wanted: Bool) {
            lock.lock()
            let actions = arbiter.setMediaWanted(wanted)
            let mediaState = arbiter.mediaState
            let suspension = arbiter.suspension
            lock.unlock()
            dispatchMacActions(actions, mediaState: mediaState, suspension: suspension)
        }

        func requestExplicitAudioFocusRecovery() {
            lock.lock()
            let actions = arbiter.explicitRecovery()
            let mediaState = arbiter.mediaState
            let suspension = arbiter.suspension
            lock.unlock()
            dispatchMacActions(actions, mediaState: mediaState, suspension: suspension)
        }

        func releaseAllAudioFocus() {
            lock.lock()
            isVoiceActive = false
            let actions = arbiter.release()
            let mediaState = arbiter.mediaState
            let suspension = arbiter.suspension
            #if canImport(AVFAudio)
                if let observer = configChangeObserver {
                    NotificationCenter.default.removeObserver(observer)
                    configChangeObserver = nil
                }
                engine?.stop()
                engine = nil
            #endif
            lock.unlock()
            dispatchMacActions(actions, mediaState: mediaState, suspension: suspension)
        }

        private func dispatchMacActions(
            _ actions: [AudioFocusAction],
            mediaState: MediaAudioState,
            suspension: AudioSuspensionReason
        ) {
            for action in actions {
                switch action {
                case .duckParcelStreams, .restoreParcelStreams, .pauseParcelStreams:
                    Task { @MainActor [weak self] in
                        self?.onMediaAudioStateChanged?(mediaState, suspension)
                    }
                case .suspendMicrophone:
                    Task { @MainActor [weak self] in
                        self?.onMicrophoneFocusSuspendedChanged?(true)
                    }
                case .resumeMicrophone:
                    Task { @MainActor [weak self] in
                        self?.onMicrophoneFocusSuspendedChanged?(false)
                    }
                case .activateVoiceSession, .activateMediaSession, .deactivateNotifyOthers:
                    break
                }
            }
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
