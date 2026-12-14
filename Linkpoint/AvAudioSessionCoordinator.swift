// Linkpoint for iOS — AVFAudio session coordinator for WebRTC voice and
// parcel music stream playback, arbitrated by `AudioFocusArbiter`.
//
// Concrete implementation of `VoiceAdapterAudioSession`
// (`WebRtcVoiceAdapter.swift:L264-L275`): arbitrates WebRTC voice calls
// against parcel music streams through a single `AudioFocusArbiter` contract
// (`AudioFocusPolicy.swift:L153-L335`). Saves the prior `AVAudioSession`
// category/mode/options on first activation and deactivates with
// `.notifyOthersOnDeactivation` as soon as both voice and parcel playback
// stop, preserving compliance with App Store Review Guideline 2.5.4.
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

        private struct ActionExecutionPlan {
            let actions: [AudioFocusAction]
            let mediaState: MediaAudioState
            let suspension: AudioSuspensionReason
            let generation: Int
            let captureMode: ActiveVoiceCallPersistencePlan482.CaptureMode
            let managedByCallKit: Bool
            let notifyVoiceDeactivated: Bool
            let restoreState: SavedSessionState?
            let activationHandler: ((Bool, AVAudioSession) -> Void)?
            let mediaHandler: (@MainActor (MediaAudioState, AudioSuspensionReason, Int) -> Void)?
            let micHandler: (@MainActor (Bool) -> Void)?
        }

        private static let voiceOwnerId = "webrtc.voice"

        private let lock = NSLock()
        private var savedState: SavedSessionState?
        private var focusArbiter = AudioFocusArbiter()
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

        /// Called on the main actor when `AudioFocusArbiter` updates parcel
        /// media playback state (gained, ducked at 0.2, or paused).
        var onParcelMediaFocusChanged: (@MainActor (MediaAudioState, AudioSuspensionReason, Int) -> Void)?

        /// Called on the main actor when `AudioFocusArbiter` suspends (`true`)
        /// or resumes (`false`) microphone capture due to audio focus loss.
        var onMicrophoneFocusSuspendedChanged: (@MainActor (Bool) -> Void)?

        /// Whether voice capture is currently suspended by audio focus loss.
        var isVoiceFocusSuspended: Bool {
            lock.lock()
            defer { lock.unlock() }
            return focusArbiter.voiceSuspended
        }

        deinit {
            releaseAllAudioFocus()
        }

        /// Drops stale async callbacks from superseded arbitration generations.
        func acceptsFocusCallback(generation: Int) -> Bool {
            lock.lock()
            defer { lock.unlock() }
            return focusArbiter.acceptsCallback(generation: generation)
        }

        // MARK: - VoiceAdapterAudioSession

        /// Save the current `AVAudioSession` configuration and configure the
        /// category/mode per `ActiveVoiceCallPersistencePlan482` and
        /// `AudioFocusArbiter.requestVoice(owner:)`:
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
            ensureSessionStateSavedAndObservedLocked(session: session)
            currentCaptureMode = captureMode
            isManagedByCallKit = managedByCallKit
            let actions = focusArbiter.requestVoice(owner: Self.voiceOwnerId)
            let plan = makePlanLocked(actions: actions, notifyVoiceDeactivated: false)
            lock.unlock()

            executePlan(plan, on: session)
        }

        /// Save the current `AVAudioSession` configuration and switch to the
        /// appropriate voice category/mode (`.playAndRecord`/`.voiceChat` when
        /// microphone capture is permitted, `.playback`/`.voiceChat` otherwise).
        /// Idempotent while already active (including when configured by CallKit)
        /// so the original state is never overwritten.
        func beginVoiceAudioSession() {
            lock.lock()
            let alreadyActive = focusArbiter.voiceActive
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
            let actions = focusArbiter.suspension == .interruption
                ? focusArbiter.interruptionEnded(shouldResume: true)
                : []
            let plan = makePlanLocked(actions: actions, notifyVoiceDeactivated: false)
            lock.unlock()

            applyVoiceCategory(for: captureMode, on: audioSession)
            activationHandler?(true, audioSession)
            if !plan.actions.isEmpty {
                executePlan(plan, on: audioSession, skipVoiceActivation: true)
            }
            Task { @MainActor [weak self] in
                self?.onInterruptionChanged?(false)
            }
        }

        /// Called synchronously from `CXProviderDelegate.provider(_:didDeactivate:)`
        /// when CallKit pauses audio (e.g., incoming cellular call) or ends the call.
        func handleCallKitDidDeactivate(_ audioSession: AVAudioSession) {
            lock.lock()
            let stillActiveCall = focusArbiter.voiceActive
            let activationHandler = onAudioSessionActivationChanged
            let actions = stillActiveCall ? focusArbiter.interruptionBegan() : []
            let plan = makePlanLocked(actions: actions, notifyVoiceDeactivated: false)
            lock.unlock()

            activationHandler?(false, audioSession)
            if !plan.actions.isEmpty {
                executePlan(plan, on: audioSession)
            }
            if stillActiveCall {
                Task { @MainActor [weak self] in
                    self?.onInterruptionChanged?(true)
                }
            }
        }

        /// End the active WebRTC voice session. If a parcel music stream is
        /// still wanted, switches back to `.playback`/`.default` and restores
        /// full stream volume; otherwise deactivates `AVAudioSession` with
        /// `.notifyOthersOnDeactivation` (App Store Review Guideline 2.5.4).
        /// Strictly idempotent.
        func endVoiceAudioSession() {
            endVoiceAudioSession(externalLoss: false)
        }

        func endVoiceAudioSession(externalLoss: Bool) {
            lock.lock()
            guard focusArbiter.voiceActive else {
                lock.unlock()
                return
            }
            isManagedByCallKit = false
            let actions = focusArbiter.endVoice(owner: Self.voiceOwnerId, externalLoss: externalLoss)
            let plan = makePlanLocked(actions: actions, notifyVoiceDeactivated: true)
            lock.unlock()

            executePlan(plan, on: AVAudioSession.sharedInstance())
        }

        // MARK: - Parcel Media Focus Arbitration

        /// Declares whether parcel music playback wants audio focus.
        /// While WebRTC voice is active, parcel streams remain ducked at 0.2;
        /// when neither voice nor parcel playback is active, deactivates
        /// `AVAudioSession` with `.notifyOthersOnDeactivation`.
        func setParcelMediaWanted(_ wanted: Bool) {
            lock.lock()
            let session = AVAudioSession.sharedInstance()
            if wanted {
                ensureSessionStateSavedAndObservedLocked(session: session)
            }
            let actions = focusArbiter.setMediaWanted(wanted)
            let plan = makePlanLocked(actions: actions, notifyVoiceDeactivated: false)
            lock.unlock()

            executePlan(plan, on: session)
        }

        /// Explicit user recovery (Play tap in Parcel Info, unmute tap, or PTT press).
        /// Invokes `AudioFocusArbiter.explicitRecovery()` and re-activates the
        /// appropriate voice or media session.
        func requestExplicitRecovery() {
            lock.lock()
            let session = AVAudioSession.sharedInstance()
            let actions = focusArbiter.explicitRecovery()
            guard !actions.isEmpty else {
                lock.unlock()
                return
            }
            ensureSessionStateSavedAndObservedLocked(session: session)
            let plan = makePlanLocked(actions: actions, notifyVoiceDeactivated: false)
            lock.unlock()

            executePlan(plan, on: session)
        }

        /// Full teardown of both voice and parcel audio focus (e.g. logout).
        /// Idempotent; deactivates with `.notifyOthersOnDeactivation` if active.
        func releaseAllAudioFocus() {
            lock.lock()
            let wasVoiceActive = focusArbiter.voiceActive
            isManagedByCallKit = false
            let actions = focusArbiter.release()
            let plan = makePlanLocked(actions: actions, notifyVoiceDeactivated: wasVoiceActive)
            if actions.isEmpty {
                removeNotificationObserversLocked()
                savedState = nil
            }
            lock.unlock()

            if !plan.actions.isEmpty {
                executePlan(plan, on: AVAudioSession.sharedInstance())
            }
        }

        // MARK: - Action Execution

        private func ensureSessionStateSavedAndObservedLocked(session: AVAudioSession) {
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
        }

        private func makePlanLocked(
            actions: [AudioFocusAction],
            notifyVoiceDeactivated: Bool
        ) -> ActionExecutionPlan {
            var restoreState: SavedSessionState?
            if actions.contains(.deactivateNotifyOthers) {
                removeNotificationObserversLocked()
                restoreState = savedState
                savedState = nil
            }
            return ActionExecutionPlan(
                actions: actions,
                mediaState: focusArbiter.mediaState,
                suspension: focusArbiter.suspension,
                generation: focusArbiter.generation,
                captureMode: currentCaptureMode,
                managedByCallKit: isManagedByCallKit,
                notifyVoiceDeactivated: notifyVoiceDeactivated,
                restoreState: restoreState,
                activationHandler: onAudioSessionActivationChanged,
                mediaHandler: onParcelMediaFocusChanged,
                micHandler: onMicrophoneFocusSuspendedChanged
            )
        }

        private func executePlan(
            _ plan: ActionExecutionPlan,
            on session: AVAudioSession,
            skipVoiceActivation: Bool = false
        ) {
            if plan.notifyVoiceDeactivated {
                plan.activationHandler?(false, session)
            }

            var dispatchedMediaUpdate = false
            for action in plan.actions {
                switch action {
                case .activateVoiceSession:
                    applyVoiceCategory(for: plan.captureMode, on: session)
                    if !plan.managedByCallKit && !skipVoiceActivation {
                        do {
                            try session.setActive(true)
                            plan.activationHandler?(true, session)
                        } catch {
                            handleVoiceActivationDenied(generation: plan.generation, on: session)
                            return
                        }
                    }

                case .activateMediaSession:
                    applyMediaCategory(on: session)
                    do {
                        try session.setActive(true)
                    } catch {
                        let mediaHandler = plan.mediaHandler
                        let generation = plan.generation
                        Task { @MainActor [weak self] in
                            guard let self, self.acceptsFocusCallback(generation: generation) else { return }
                            mediaHandler?(.paused, .activationDenied, generation)
                        }
                        return
                    }

                case .deactivateNotifyOthers:
                    if let previous = plan.restoreState {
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

                case .duckParcelStreams, .restoreParcelStreams, .pauseParcelStreams:
                    if !dispatchedMediaUpdate {
                        dispatchedMediaUpdate = true
                        let mediaHandler = plan.mediaHandler
                        let mediaState = plan.mediaState
                        let suspension = plan.suspension
                        let generation = plan.generation
                        Task { @MainActor [weak self] in
                            guard let self, self.acceptsFocusCallback(generation: generation) else { return }
                            mediaHandler?(mediaState, suspension, generation)
                        }
                    }

                case .suspendMicrophone:
                    let micHandler = plan.micHandler
                    let generation = plan.generation
                    Task { @MainActor [weak self] in
                        guard let self, self.acceptsFocusCallback(generation: generation) else { return }
                        micHandler?(true)
                    }

                case .resumeMicrophone:
                    let micHandler = plan.micHandler
                    let generation = plan.generation
                    Task { @MainActor [weak self] in
                        guard let self, self.acceptsFocusCallback(generation: generation) else { return }
                        micHandler?(false)
                    }
                }
            }
        }

        private func handleVoiceActivationDenied(generation: Int, on session: AVAudioSession) {
            lock.lock()
            guard focusArbiter.acceptsCallback(generation: generation) else {
                lock.unlock()
                return
            }
            let fallbackActions = focusArbiter.voiceActivationDenied(owner: Self.voiceOwnerId)
            let fallbackPlan = makePlanLocked(actions: fallbackActions, notifyVoiceDeactivated: true)
            lock.unlock()

            executePlan(fallbackPlan, on: session)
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
                // Best-effort media category configuration.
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
                let actions = interrupted
                    ? self.focusArbiter.interruptionBegan()
                    : self.focusArbiter.interruptionEnded(shouldResume: shouldResume)
                let plan = self.makePlanLocked(actions: actions, notifyVoiceDeactivated: false)
                self.lock.unlock()

                self.executePlan(plan, on: AVAudioSession.sharedInstance())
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
                      let reason = AVAudioSession.RouteChangeReason(rawValue: rawReason) else {
                    return
                }

                self.lock.lock()
                let actions: [AudioFocusAction]
                switch reason {
                case .oldDeviceUnavailable:
                    actions = self.focusArbiter.routeOldDeviceUnavailable()
                case .newDeviceAvailable:
                    actions = self.focusArbiter.routeNewDeviceAvailable()
                default:
                    actions = []
                }
                let plan = self.makePlanLocked(actions: actions, notifyVoiceDeactivated: false)
                self.lock.unlock()

                if !plan.actions.isEmpty {
                    self.executePlan(plan, on: AVAudioSession.sharedInstance())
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
    /// macOS / non-AVAudioSession voice audio coordinator backed by `AVAudioEngine`
    /// (CoreAudio host) and `AVCaptureDevice` microphone authorization checks.
    final class AvAudioSessionCoordinator: VoiceAdapterAudioSession {
        enum RouteChangeReason: UInt {
            case unknown = 0
            case configurationChange = 1
        }

        private static let voiceOwnerId = "webrtc.voice"

        private let lock = NSLock()
        private var focusArbiter = AudioFocusArbiter()
        #if canImport(AVFAudio)
            private var engine: AVAudioEngine?
            private var configChangeObserver: NSObjectProtocol?
        #endif

        /// Called on the main actor when an audio interruption begins (`true`) or ends (`false`).
        var onInterruptionChanged: (@MainActor (Bool) -> Void)?

        /// Called on the main actor when the CoreAudio hardware configuration changes.
        var onRouteChanged: (@MainActor (RouteChangeReason) -> Void)?

        /// Called on the main actor when `AudioFocusArbiter` updates parcel media playback state.
        var onParcelMediaFocusChanged: (@MainActor (MediaAudioState, AudioSuspensionReason, Int) -> Void)?

        /// Called on the main actor when `AudioFocusArbiter` suspends or resumes microphone capture.
        var onMicrophoneFocusSuspendedChanged: (@MainActor (Bool) -> Void)?

        var isVoiceFocusSuspended: Bool {
            lock.lock()
            defer { lock.unlock() }
            return focusArbiter.voiceSuspended
        }

        deinit {
            releaseAllAudioFocus()
        }

        func acceptsFocusCallback(generation: Int) -> Bool {
            lock.lock()
            defer { lock.unlock() }
            return focusArbiter.acceptsCallback(generation: generation)
        }

        func beginVoiceAudioSession() {
            lock.lock()
            guard !focusArbiter.voiceActive else {
                lock.unlock()
                return
            }
            let actions = focusArbiter.requestVoice(owner: Self.voiceOwnerId)
            let mediaState = focusArbiter.mediaState
            let suspension = focusArbiter.suspension
            let generation = focusArbiter.generation
            let mediaHandler = onParcelMediaFocusChanged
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

            if actions.contains(.duckParcelStreams) || actions.contains(.pauseParcelStreams) {
                Task { @MainActor [weak self] in
                    guard let self, self.acceptsFocusCallback(generation: generation) else { return }
                    mediaHandler?(mediaState, suspension, generation)
                }
            }
        }

        func endVoiceAudioSession() {
            lock.lock()
            guard focusArbiter.voiceActive else {
                lock.unlock()
                return
            }
            let actions = focusArbiter.endVoice(owner: Self.voiceOwnerId, externalLoss: false)
            let mediaState = focusArbiter.mediaState
            let suspension = focusArbiter.suspension
            let generation = focusArbiter.generation
            let mediaHandler = onParcelMediaFocusChanged
            #if canImport(AVFAudio)
                if let observer = configChangeObserver {
                    NotificationCenter.default.removeObserver(observer)
                    configChangeObserver = nil
                }
                engine?.stop()
                engine = nil
            #endif
            lock.unlock()

            if actions.contains(.restoreParcelStreams) || actions.contains(.pauseParcelStreams) {
                Task { @MainActor [weak self] in
                    guard let self, self.acceptsFocusCallback(generation: generation) else { return }
                    mediaHandler?(mediaState, suspension, generation)
                }
            }
        }

        func setParcelMediaWanted(_ wanted: Bool) {
            lock.lock()
            let actions = focusArbiter.setMediaWanted(wanted)
            let mediaState = focusArbiter.mediaState
            let suspension = focusArbiter.suspension
            let generation = focusArbiter.generation
            let mediaHandler = onParcelMediaFocusChanged
            lock.unlock()

            if actions.contains(.duckParcelStreams)
                || actions.contains(.restoreParcelStreams)
                || actions.contains(.pauseParcelStreams) {
                Task { @MainActor [weak self] in
                    guard let self, self.acceptsFocusCallback(generation: generation) else { return }
                    mediaHandler?(mediaState, suspension, generation)
                }
            }
        }

        func requestExplicitRecovery() {
            lock.lock()
            let actions = focusArbiter.explicitRecovery()
            let mediaState = focusArbiter.mediaState
            let suspension = focusArbiter.suspension
            let generation = focusArbiter.generation
            let mediaHandler = onParcelMediaFocusChanged
            lock.unlock()

            if actions.contains(.duckParcelStreams) || actions.contains(.restoreParcelStreams) {
                Task { @MainActor [weak self] in
                    guard let self, self.acceptsFocusCallback(generation: generation) else { return }
                    mediaHandler?(mediaState, suspension, generation)
                }
            }
        }

        func releaseAllAudioFocus() {
            lock.lock()
            _ = focusArbiter.release()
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
