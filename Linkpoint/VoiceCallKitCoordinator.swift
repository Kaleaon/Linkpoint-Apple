// Linkpoint for iOS — CallKit & UNUserNotificationCenter coordinator for
// active-call background audio persistence and incoming voice call handling.
//
// Executes the pure-Swift policies from `IncomingVoiceCallPolicy.swift`:
// - `RingingCallSurfacePlan482` (CallKit primary + time-sensitive
//   `LINKPOINT_VOICE_INCOMING_CALL` notification fallback with Accept/Reject)
// - `ActiveVoiceCallPersistencePlan482` (`.playAndRecord`/`.voiceChat` vs
//   listen-only `.playback`/`.voiceChat` + active call mute/hang-up controls)
// - `IncomingVoiceCallLifecycle482` (45 s monotonic ring timeout, superseded
//   invite dismissal, inline or async-resolved credentials, clear on logout)
//
// Excluded from `LinkpointCore` in `Package.swift` so `swift test` stays
// UIKit-free and CallKit-free on macOS.

#if canImport(CallKit) && (os(iOS) || os(visionOS))
    import AVFAudio
    import CallKit
    import Foundation
    import UserNotifications

    final class VoiceCallKitCoordinator: NSObject, CXProviderDelegate, UNUserNotificationCenterDelegate {
        static let incomingCallCategoryIdentifier = "LINKPOINT_VOICE_INCOMING_CALL"
        private static let incomingNotificationIdentifierPrefix = "linkpoint.voice.incoming."

        private let lock = NSLock()
        private let delegateQueue = DispatchQueue(label: "app.linkpoint.viewer.voice.callkit")
        private let provider: CXProvider
        private let callController: CXCallController
        private let audioSessionCoordinator: AvAudioSessionCoordinator

        private var lifecycle: IncomingVoiceCallLifecycle482
        private var activeCallUUID: UUID?
        private var activeCallIsOutgoing = false
        private var activePersistencePlan: ActiveVoiceCallPersistencePlan482?
        private var ringingCallUUIDByCallId: [String: UUID] = [:]
        private var ringingCallIdByUUID: [UUID: String] = [:]
        private var ringTimeoutTimer: DispatchSourceTimer?

        /// Optional async resolver for invites that arrive without inline channel
        /// credentials (e.g. ChatSessionRequest resolution in future base wiring).
        var credentialResolver: ((IncomingVoiceCall482) async -> (channelUri: String, credentials: String)?)?

        /// Invoked on the main actor when an incoming call is accepted and ready
        /// to join its multiagent voice channel.
        var onAcceptCall: (@MainActor (IncomingVoiceCall482, String, String, String) -> Void)?

        /// Invoked on the main actor when an incoming call is rejected or times out
        /// so the bridge can send any decline verb.
        var onDeclineInvite: (@MainActor (IncomingVoiceCall482) -> Void)?

        /// Invoked on the main actor when the user toggles mute from CallKit UI.
        var onMuteChanged: (@MainActor (Bool) -> Void)?

        /// Invoked on the main actor when the user ends an active call from CallKit UI.
        var onEndCall: (@MainActor () -> Void)?

        /// Invoked on the main actor whenever the ringing invite changes (ringing,
        /// superseded, accepted, rejected, timed out, or cleared) so `VoiceStore`
        /// stays synchronized with CallKit and notification actions.
        var onRingingStateChanged: (@MainActor (IncomingVoiceCall482?) -> Void)?

        /// Whether a ringing or active CallKit call is currently tracked.
        var hasActiveOrRingingCall: Bool {
            lock.lock()
            defer { lock.unlock() }
            return activeCallUUID != nil || lifecycle.ringing != nil
        }

        init(
            audioSessionCoordinator: AvAudioSessionCoordinator,
            ringTimeoutSeconds: Double = IncomingVoiceCallLifecycle482.defaultRingTimeoutSeconds
        ) {
            self.audioSessionCoordinator = audioSessionCoordinator
            self.lifecycle = IncomingVoiceCallLifecycle482(ringTimeoutSeconds: ringTimeoutSeconds)

            let config = CXProviderConfiguration()
            config.supportsVideo = false
            config.maximumCallsPerCallGroup = 1
            config.maximumCallGroups = 1
            config.supportedHandleTypes = [.generic]
            config.includesCallsInRecents = false

            self.provider = CXProvider(configuration: config)
            self.callController = CXCallController(queue: delegateQueue)

            super.init()
            self.provider.setDelegate(self, queue: delegateQueue)
        }

        deinit {
            cancelRingTimeoutTimer()
            provider.invalidate()
        }

        // MARK: - Notification Category Registration (Fallback Surface)

        /// Installs this coordinator as `UNUserNotificationCenter.current().delegate`
        /// and builds the `LINKPOINT_VOICE_INCOMING_CALL` category without
        /// performing an asynchronous `setNotificationCategories` write so callers
        /// can register all app categories in a single atomic batch.
        func prepareIncomingCallNotificationCategory() -> UNNotificationCategory? {
            UNUserNotificationCenter.current().delegate = self

            let acceptAction = UNNotificationAction(
                identifier: VoiceCallSurfaceAction482.accept.rawValue,
                title: "Accept",
                options: [.foreground]
            )
            let rejectAction = UNNotificationAction(
                identifier: VoiceCallSurfaceAction482.reject.rawValue,
                title: "Reject",
                options: [.destructive]
            )
            return UNNotificationCategory(
                identifier: Self.incomingCallCategoryIdentifier,
                actions: [acceptAction, rejectAction],
                intentIdentifiers: [],
                options: []
            )
        }

        /// Registers the `LINKPOINT_VOICE_INCOMING_CALL` category with Accept and
        /// Reject actions on `UNUserNotificationCenter` and installs this
        /// coordinator as delegate for incoming call action responses.
        func registerIncomingCallNotificationCategory() {
            guard let category = prepareIncomingCallNotificationCategory() else { return }
            let center = UNUserNotificationCenter.current()
            center.getNotificationCategories { existing in
                var updated = existing
                updated.update(with: category)
                center.setNotificationCategories(updated)
            }
        }

        // MARK: - Injectable Incoming Call Hook

        /// Receives an incoming voice call invite from the bridge hook, advances
        /// `IncomingVoiceCallLifecycle482`, and presents either the CallKit
        /// incoming call sheet or the time-sensitive fallback notification.
        func receiveIncomingCallInvite(_ invite: IncomingVoiceCall482) {
            lock.lock()
            let events = lifecycle.onInvite(invite)
            lock.unlock()
            handleLifecycleEvents(events)
        }

        /// Accepts the currently ringing invite from in-app UI or a fallback
        /// notification action.
        func acceptIncomingCall(callId: String? = nil) {
            lock.lock()
            let ringing = lifecycle.ringing
            let targetCallId = callId ?? ringing?.callId
            let callKitUUID = targetCallId.flatMap { ringingCallUUIDByCallId[$0] }
            lock.unlock()

            if let callKitUUID {
                let answerAction = CXAnswerCallAction(call: callKitUUID)
                let transaction = CXTransaction(action: answerAction)
                callController.request(transaction) { [weak self] error in
                    guard let self, error != nil else { return }
                    self.acceptIncomingCallDirectly(callId: callId)
                }
                return
            }
            acceptIncomingCallDirectly(callId: callId)
        }

        private func acceptIncomingCallDirectly(callId: String? = nil) {
            lock.lock()
            let needsResolution = lifecycle.acceptNeedsCredentialResolution
            let ringing = lifecycle.ringing
            let events = needsResolution ? [] : lifecycle.accept(callId: callId)
            lock.unlock()

            if !events.isEmpty {
                handleLifecycleEvents(events)
                return
            }
            guard needsResolution, let ringing else { return }
            if let callId, ringing.callId != callId { return }
            resolveCredentialsAndCompleteAccept(for: ringing, answerAction: nil)
        }

        /// Rejects the currently ringing invite from in-app UI or a fallback
        /// notification action.
        func rejectIncomingCall(callId: String? = nil) {
            lock.lock()
            let events = lifecycle.reject(callId: callId)
            lock.unlock()
            handleLifecycleEvents(events)
        }

        // MARK: - Outgoing & Active Call Persistence

        /// Reports an outgoing spatial or group voice call to CallKit and
        /// configures `AVAudioSession` per `ActiveVoiceCallPersistencePlan482`.
        func reportOutgoingCallStarted(
            label: String,
            persistencePlan: ActiveVoiceCallPersistencePlan482
        ) {
            lock.lock()
            let callUUID = activeCallUUID ?? UUID()
            let alreadyReporting = (activeCallUUID != nil)
            activeCallUUID = callUUID
            activeCallIsOutgoing = true
            activePersistencePlan = persistencePlan
            lock.unlock()

            audioSessionCoordinator.configureForVoiceCall(
                captureMode: persistencePlan.captureMode,
                managedByCallKit: true
            )

            if alreadyReporting {
                let update = makeCallUpdate(label: label, handleValue: label)
                provider.reportCall(with: callUUID, updated: update)
                return
            }

            let handle = CXHandle(type: .generic, value: label)
            let startAction = CXStartCallAction(call: callUUID, handle: handle)
            startAction.isVideo = false
            startAction.contactIdentifier = label
            let transaction = CXTransaction(action: startAction)

            callController.request(transaction) { [weak self] error in
                guard let self else { return }
                if error != nil {
                    // Fallback when CallKit is unavailable or restricted: activate
                    // AVAudioSession directly so background audio still works.
                    self.audioSessionCoordinator.configureForVoiceCall(
                        captureMode: persistencePlan.captureMode,
                        managedByCallKit: false
                    )
                } else {
                    let update = self.makeCallUpdate(label: label, handleValue: label)
                    self.provider.reportCall(with: callUUID, updated: update)
                    self.provider.reportOutgoingCall(with: callUUID, startedConnectingAt: Date())
                }
            }
        }

        /// Marks the active call as connected in both `IncomingVoiceCallLifecycle482`
        /// and CallKit, updating the lock-screen caller label and capture mode.
        func reportCallConnected(
            label: String?,
            isSpatial: Bool,
            persistencePlan: ActiveVoiceCallPersistencePlan482
        ) {
            lock.lock()
            lifecycle.onJoinSucceeded(label: label, isSpatial: isSpatial)
            let resolvedLabel = lifecycle.activeCallLabel ?? persistencePlan.label
            let callUUID = activeCallUUID
            let isOutgoing = activeCallIsOutgoing
            activePersistencePlan = persistencePlan
            lock.unlock()

            audioSessionCoordinator.configureForVoiceCall(
                captureMode: persistencePlan.captureMode,
                managedByCallKit: callUUID != nil
            )

            guard let callUUID else { return }
            let update = makeCallUpdate(label: resolvedLabel, handleValue: resolvedLabel)
            provider.reportCall(with: callUUID, updated: update)
            if isOutgoing {
                provider.reportOutgoingCall(with: callUUID, connectedAt: Date())
            }
        }

        /// Synchronizes an in-app mute change to the CallKit system UI.
        func reportMuteState(_ muted: Bool) {
            lock.lock()
            let callUUID = activeCallUUID
            lock.unlock()
            guard let callUUID else { return }

            let muteAction = CXSetMutedCallAction(call: callUUID, muted: muted)
            let transaction = CXTransaction(action: muteAction)
            callController.request(transaction) { _ in }
        }

        /// Ends any active CallKit call and deactivates `AVAudioSession`
        /// immediately so idle sessions comply with App Store Review Guideline 2.5.4.
        func endActiveCall(
            reason: CXCallEndedReason = .remoteEnded,
            initiatedByCallKit: Bool = false
        ) {
            lock.lock()
            lifecycle.onCallEnded()
            let callUUID = activeCallUUID
            activeCallUUID = nil
            activeCallIsOutgoing = false
            activePersistencePlan = nil
            lock.unlock()

            if let callUUID, !initiatedByCallKit {
                if reason == .remoteEnded || reason == .failed || reason == .unanswered {
                    provider.reportCall(with: callUUID, endedAt: Date(), reason: reason)
                } else {
                    let endAction = CXEndCallAction(call: callUUID)
                    let transaction = CXTransaction(action: endAction)
                    callController.request(transaction) { [weak self] error in
                        if error != nil {
                            self?.provider.reportCall(with: callUUID, endedAt: Date(), reason: reason)
                        }
                    }
                }
            }

            audioSessionCoordinator.endVoiceAudioSession()
        }

        /// Logout/disconnect teardown: clears ringing invites with no rejected or
        /// timed-out event, ends any CallKit calls, dismisses fallback
        /// notifications, and deactivates `AVAudioSession` immediately.
        func clearForLogoutOrDisconnect() {
            cancelRingTimeoutTimer()

            lock.lock()
            let events = lifecycle.clear()
            let activeUUID = activeCallUUID
            let ringingUUIDs = Array(ringingCallUUIDByCallId.values)
            let ringingCallIds = Array(ringingCallUUIDByCallId.keys)
            activeCallUUID = nil
            activeCallIsOutgoing = false
            activePersistencePlan = nil
            ringingCallUUIDByCallId.removeAll()
            ringingCallIdByUUID.removeAll()
            lock.unlock()

            for event in events {
                if case .cleared(let call) = event {
                    removeIncomingNotification(callId: call.callId)
                }
            }
            for callId in ringingCallIds {
                removeIncomingNotification(callId: callId)
            }
            for uuid in ringingUUIDs {
                provider.reportCall(with: uuid, endedAt: Date(), reason: .unanswered)
            }
            if let activeUUID {
                provider.reportCall(with: activeUUID, endedAt: Date(), reason: .remoteEnded)
            }

            notifyRingingStateChanged(nil)
            audioSessionCoordinator.endVoiceAudioSession()
        }

        // MARK: - CXProviderDelegate

        func providerDidReset(_ provider: CXProvider) {
            cancelRingTimeoutTimer()

            lock.lock()
            let hadActive = activeCallUUID != nil
            _ = lifecycle.clear()
            activeCallUUID = nil
            activeCallIsOutgoing = false
            activePersistencePlan = nil
            ringingCallUUIDByCallId.removeAll()
            ringingCallIdByUUID.removeAll()
            lock.unlock()

            audioSessionCoordinator.endVoiceAudioSession()
            notifyRingingStateChanged(nil)
            if hadActive {
                Task { @MainActor [weak self] in
                    self?.onEndCall?()
                }
            }
        }

        func provider(_ provider: CXProvider, perform action: CXStartCallAction) {
            lock.lock()
            let captureMode = activePersistencePlan?.captureMode
                ?? (audioSessionCoordinator.hasMicrophonePermission() ? .microphone : .listenOnly)
            lock.unlock()

            audioSessionCoordinator.configureForVoiceCall(
                captureMode: captureMode,
                managedByCallKit: true
            )
            action.fulfill()
        }

        func provider(_ provider: CXProvider, perform action: CXAnswerCallAction) {
            lock.lock()
            let callId = ringingCallIdByUUID[action.callUUID]
            let needsResolution = lifecycle.acceptNeedsCredentialResolution
            let ringing = lifecycle.ringing
            let events = needsResolution ? [] : lifecycle.accept(callId: callId)
            if !events.isEmpty {
                activeCallUUID = action.callUUID
                activeCallIsOutgoing = false
                if let callId {
                    ringingCallUUIDByCallId.removeValue(forKey: callId)
                }
                ringingCallIdByUUID.removeValue(forKey: action.callUUID)
            }
            lock.unlock()

            if !events.isEmpty {
                handleLifecycleEvents(events)
                action.fulfill()
                return
            }

            guard needsResolution, let ringing, callId == nil || ringing.callId == callId else {
                action.fail()
                return
            }
            resolveCredentialsAndCompleteAccept(for: ringing, answerAction: action)
        }

        func provider(_ provider: CXProvider, perform action: CXEndCallAction) {
            lock.lock()
            if let ringingCallId = ringingCallIdByUUID.removeValue(forKey: action.callUUID) {
                ringingCallUUIDByCallId.removeValue(forKey: ringingCallId)
                let events = lifecycle.reject(callId: ringingCallId)
                lock.unlock()
                handleLifecycleEvents(events)
                action.fulfill()
                return
            }

            let isActiveCall = (activeCallUUID == action.callUUID)
            if isActiveCall {
                activeCallUUID = nil
                activeCallIsOutgoing = false
                activePersistencePlan = nil
                lifecycle.onCallEnded()
            }
            lock.unlock()

            if isActiveCall {
                audioSessionCoordinator.endVoiceAudioSession()
                Task { @MainActor [weak self] in
                    self?.onEndCall?()
                }
            }
            action.fulfill()
        }

        func provider(_ provider: CXProvider, perform action: CXSetMutedCallAction) {
            let muted = action.isMuted
            Task { @MainActor [weak self] in
                self?.onMuteChanged?(muted)
            }
            action.fulfill()
        }

        func provider(_ provider: CXProvider, didActivate audioSession: AVAudioSession) {
            audioSessionCoordinator.handleCallKitDidActivate(audioSession)
        }

        func provider(_ provider: CXProvider, didDeactivate audioSession: AVAudioSession) {
            audioSessionCoordinator.handleCallKitDidDeactivate(audioSession)
        }

        // MARK: - UNUserNotificationCenterDelegate (Fallback Actions)

        /// Optional handler invoked for notification responses whose category is not
        /// `incomingCallCategoryIdentifier` (e.g. `ChatDirectReplyPolicy` inline replies).
        /// Return `true` when the handler takes ownership of calling `completionHandler`.
        var onUnhandledNotificationResponse: ((UNNotificationResponse, @escaping () -> Void) -> Bool)?

        func userNotificationCenter(
            _ center: UNUserNotificationCenter,
            willPresent notification: UNNotification,
            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
        ) {
            completionHandler([.banner, .sound, .list])
        }

        func userNotificationCenter(
            _ center: UNUserNotificationCenter,
            didReceive response: UNNotificationResponse,
            withCompletionHandler completionHandler: @escaping () -> Void
        ) {
            let content = response.notification.request.content
            guard content.categoryIdentifier == Self.incomingCallCategoryIdentifier else {
                if onUnhandledNotificationResponse?(response, completionHandler) == true {
                    return
                }
                completionHandler()
                return
            }

            let callId = content.userInfo["callId"] as? String
            switch response.actionIdentifier {
            case VoiceCallSurfaceAction482.accept.rawValue:
                acceptIncomingCall(callId: callId)
            case VoiceCallSurfaceAction482.reject.rawValue, UNNotificationDismissActionIdentifier:
                rejectIncomingCall(callId: callId)
            default:
                break
            }
            completionHandler()
        }

        // MARK: - Lifecycle Event Execution

        private func handleLifecycleEvents(_ events: [IncomingVoiceCallEvent482]) {
            for event in events {
                switch event {
                case .ringing(let call):
                    notifyRingingStateChanged(call)
                    presentRingingSurface(for: call)
                    scheduleRingTimeoutTimer()
                case .superseded(let old):
                    dismissRingingSurface(for: old, reason: .unanswered)
                case .timedOut(let call):
                    cancelRingTimeoutTimer()
                    notifyRingingStateChanged(nil)
                    dismissRingingSurface(for: call, reason: .unanswered)
                    Task { @MainActor [weak self] in
                        self?.onDeclineInvite?(call)
                    }
                case .rejected(let call):
                    cancelRingTimeoutTimer()
                    notifyRingingStateChanged(nil)
                    dismissRingingSurface(for: call, reason: .declinedElsewhere)
                    Task { @MainActor [weak self] in
                        self?.onDeclineInvite?(call)
                    }
                case .accepted(let call, let channelUri, let credentials, let label):
                    cancelRingTimeoutTimer()
                    notifyRingingStateChanged(nil)
                    removeIncomingNotification(callId: call.callId)
                    Task { @MainActor [weak self] in
                        self?.onAcceptCall?(call, channelUri, credentials, label)
                    }
                case .acceptResolutionFailed(let call):
                    // Invite remains ringing with its original deadline intact per
                    // IncomingVoiceCallLifecycle482.
                    notifyRingingStateChanged(call)
                case .cleared(let call):
                    cancelRingTimeoutTimer()
                    notifyRingingStateChanged(nil)
                    dismissRingingSurface(for: call, reason: .unanswered)
                }
            }
        }

        private func notifyRingingStateChanged(_ ringing: IncomingVoiceCall482?) {
            Task { @MainActor [weak self] in
                self?.onRingingStateChanged?(ringing)
            }
        }

        private func resolveCredentialsAndCompleteAccept(
            for call: IncomingVoiceCall482,
            answerAction: CXAnswerCallAction?
        ) {
            let resolver = credentialResolver
            Task { [weak self] in
                guard let self else {
                    answerAction?.fail()
                    return
                }
                let resolved = await resolver?(call)
                self.lock.lock()
                let events = self.lifecycle.completeAcceptResolution(
                    callId: call.callId,
                    resolved: resolved
                )
                let accepted = events.contains {
                    if case .accepted = $0 { return true }
                    return false
                }
                if accepted, let action = answerAction {
                    self.activeCallUUID = action.callUUID
                    self.activeCallIsOutgoing = false
                    self.ringingCallUUIDByCallId.removeValue(forKey: call.callId)
                    self.ringingCallIdByUUID.removeValue(forKey: action.callUUID)
                }
                self.lock.unlock()

                self.handleLifecycleEvents(events)
                if accepted {
                    answerAction?.fulfill()
                } else {
                    answerAction?.fail()
                }
            }
        }

        private func presentRingingSurface(for call: IncomingVoiceCall482) {
            let plan = RingingCallSurfacePlan482(call: call)
            let uuid = UUID()

            lock.lock()
            ringingCallUUIDByCallId[call.callId] = uuid
            ringingCallIdByUUID[uuid] = call.callId
            lock.unlock()

            let update = makeCallUpdate(label: plan.title, handleValue: call.callId)
            provider.reportNewIncomingCall(with: uuid, update: update) { [weak self] error in
                guard let self, error != nil else { return }
                self.lock.lock()
                self.ringingCallUUIDByCallId.removeValue(forKey: call.callId)
                self.ringingCallIdByUUID.removeValue(forKey: uuid)
                self.lock.unlock()
                self.postIncomingCallFallbackNotification(plan: plan)
            }
        }

        private func dismissRingingSurface(for call: IncomingVoiceCall482, reason: CXCallEndedReason) {
            removeIncomingNotification(callId: call.callId)

            lock.lock()
            let uuid = ringingCallUUIDByCallId.removeValue(forKey: call.callId)
            if let uuid {
                ringingCallIdByUUID.removeValue(forKey: uuid)
            }
            lock.unlock()

            if let uuid {
                provider.reportCall(with: uuid, endedAt: Date(), reason: reason)
            }
        }

        private func postIncomingCallFallbackNotification(plan: RingingCallSurfacePlan482) {
            let content = UNMutableNotificationContent()
            content.title = plan.title
            content.body = "Incoming voice call"
            content.categoryIdentifier = plan.categoryIdentifier
            content.sound = .default
            content.interruptionLevel = .timeSensitive
            content.userInfo = ["callId": plan.callId]

            let request = UNNotificationRequest(
                identifier: Self.incomingNotificationIdentifierPrefix + plan.callId,
                content: content,
                trigger: nil
            )
            UNUserNotificationCenter.current().add(request, withCompletionHandler: nil)
        }

        private func removeIncomingNotification(callId: String) {
            let identifier = Self.incomingNotificationIdentifierPrefix + callId
            let center = UNUserNotificationCenter.current()
            center.removePendingNotificationRequests(withIdentifiers: [identifier])
            center.removeDeliveredNotifications(withIdentifiers: [identifier])
        }

        private func scheduleRingTimeoutTimer() {
            cancelRingTimeoutTimer()

            lock.lock()
            guard let deadline = lifecycle.ringingDeadlineMonotonic else {
                lock.unlock()
                return
            }
            lock.unlock()

            let remaining = max(0.05, deadline - ProcessInfo.processInfo.systemUptime)
            let timer = DispatchSource.makeTimerSource(queue: delegateQueue)
            timer.schedule(deadline: .now() + remaining)
            timer.setEventHandler { [weak self] in
                guard let self else { return }
                let now = ProcessInfo.processInfo.systemUptime
                self.lock.lock()
                let events = self.lifecycle.tick(nowMonotonic: now)
                self.lock.unlock()
                self.handleLifecycleEvents(events)
            }
            lock.lock()
            ringTimeoutTimer = timer
            lock.unlock()
            timer.resume()
        }

        private func cancelRingTimeoutTimer() {
            lock.lock()
            let timer = ringTimeoutTimer
            ringTimeoutTimer = nil
            lock.unlock()
            timer?.cancel()
        }

        private func makeCallUpdate(label: String, handleValue: String) -> CXCallUpdate {
            let update = CXCallUpdate()
            update.remoteHandle = CXHandle(type: .generic, value: handleValue)
            update.localizedCallerName = label
            update.hasVideo = false
            update.supportsGrouping = false
            update.supportsUngrouping = false
            update.supportsHolding = false
            update.supportsDTMF = false
            return update
        }
    }
#else
    import Foundation
    #if canImport(UserNotifications)
        import UserNotifications
    #endif

    /// macOS / non-CallKit voice call lifecycle coordinator preserving the
    /// `VoiceCallKitCoordinator` API surface without depending on `CallKit` or
    /// `AVAudioSession`.
    final class VoiceCallKitCoordinator: NSObject {
        static let incomingCallCategoryIdentifier = "LINKPOINT_VOICE_INCOMING_CALL"

        enum CallEndedReason: Int {
            case failed = 1
            case remoteEnded = 2
            case unanswered = 3
            case answeredElsewhere = 4
            case declinedElsewhere = 5
        }

        private let lock = NSLock()
        private let audioSessionCoordinator: AvAudioSessionCoordinator
        private var lifecycle: IncomingVoiceCallLifecycle482
        private var hasActiveCall = false

        var credentialResolver: ((IncomingVoiceCall482) async -> (channelUri: String, credentials: String)?)?
        var onAcceptCall: (@MainActor (IncomingVoiceCall482, String, String, String) -> Void)?
        var onDeclineInvite: (@MainActor (IncomingVoiceCall482) -> Void)?
        var onMuteChanged: (@MainActor (Bool) -> Void)?
        var onEndCall: (@MainActor () -> Void)?
        #if canImport(UserNotifications)
            var onUnhandledNotificationResponse: ((UNNotificationResponse, @escaping () -> Void) -> Bool)?
        #endif
        var onRingingStateChanged: (@MainActor (IncomingVoiceCall482?) -> Void)?

        var hasActiveOrRingingCall: Bool {
            lock.lock()
            defer { lock.unlock() }
            return hasActiveCall || lifecycle.ringing != nil
        }

        init(
            audioSessionCoordinator: AvAudioSessionCoordinator,
            ringTimeoutSeconds: Double = IncomingVoiceCallLifecycle482.defaultRingTimeoutSeconds
        ) {
            self.audioSessionCoordinator = audioSessionCoordinator
            self.lifecycle = IncomingVoiceCallLifecycle482(ringTimeoutSeconds: ringTimeoutSeconds)
            super.init()
        }

        #if canImport(UserNotifications)
            func prepareIncomingCallNotificationCategory() -> UNNotificationCategory? {
                nil
            }
        #endif

        func registerIncomingCallNotificationCategory() {}

        func receiveIncomingCallInvite(_ invite: IncomingVoiceCall482) {
            lock.lock()
            _ = lifecycle.onInvite(invite)
            let ringing = lifecycle.ringing
            lock.unlock()
            Task { @MainActor [weak self] in
                self?.onRingingStateChanged?(ringing)
            }
        }

        func acceptIncomingCall(callId: String? = nil) {
            lock.lock()
            let needsResolution = lifecycle.acceptNeedsCredentialResolution
            let ringing = lifecycle.ringing
            let events = needsResolution ? [] : lifecycle.accept(callId: callId)
            let updatedRinging = lifecycle.ringing
            lock.unlock()
            if !events.isEmpty {
                Task { @MainActor [weak self] in
                    self?.onRingingStateChanged?(updatedRinging)
                }
                for event in events {
                    if case .accepted(let call, let channelUri, let credentials, let label) = event {
                        Task { @MainActor [weak self] in
                            self?.onAcceptCall?(call, channelUri, credentials, label)
                        }
                    }
                }
                return
            }
            guard needsResolution, let ringing else { return }
            if let callId, ringing.callId != callId { return }
            let resolver = credentialResolver
            Task { [weak self] in
                guard let self else { return }
                let resolved = await resolver?(ringing)
                self.lock.lock()
                let resolvedEvents = self.lifecycle.completeAcceptResolution(
                    callId: ringing.callId,
                    resolved: resolved
                )
                let nextRinging = self.lifecycle.ringing
                self.lock.unlock()
                Task { @MainActor [weak self] in
                    self?.onRingingStateChanged?(nextRinging)
                }
                for event in resolvedEvents {
                    if case .accepted(let call, let channelUri, let credentials, let label) = event {
                        Task { @MainActor [weak self] in
                            self?.onAcceptCall?(call, channelUri, credentials, label)
                        }
                    }
                }
            }
        }

        func rejectIncomingCall(callId: String? = nil) {
            lock.lock()
            let events = lifecycle.reject(callId: callId)
            let updatedRinging = lifecycle.ringing
            lock.unlock()
            Task { @MainActor [weak self] in
                self?.onRingingStateChanged?(updatedRinging)
            }
            for event in events {
                if case .rejected(let call) = event {
                    Task { @MainActor [weak self] in
                        self?.onDeclineInvite?(call)
                    }
                }
            }
        }

        func reportOutgoingCallStarted(
            label: String,
            persistencePlan: ActiveVoiceCallPersistencePlan482
        ) {
            _ = label
            _ = persistencePlan
            lock.lock()
            hasActiveCall = true
            lock.unlock()
            audioSessionCoordinator.beginVoiceAudioSession()
        }

        func reportCallConnected(
            label: String?,
            isSpatial: Bool,
            persistencePlan: ActiveVoiceCallPersistencePlan482
        ) {
            _ = persistencePlan
            lock.lock()
            lifecycle.onJoinSucceeded(label: label, isSpatial: isSpatial)
            hasActiveCall = true
            lock.unlock()
        }

        func reportMuteState(_ muted: Bool) {
            _ = muted
        }

        func endActiveCall(
            reason: CallEndedReason = .remoteEnded,
            initiatedByCallKit: Bool = false
        ) {
            _ = reason
            _ = initiatedByCallKit
            lock.lock()
            lifecycle.onCallEnded()
            hasActiveCall = false
            lock.unlock()
            audioSessionCoordinator.endVoiceAudioSession()
        }

        func clearForLogoutOrDisconnect() {
            lock.lock()
            _ = lifecycle.clear()
            hasActiveCall = false
            lock.unlock()
            Task { @MainActor [weak self] in
                self?.onRingingStateChanged?(nil)
            }
            audioSessionCoordinator.endVoiceAudioSession()
        }
    }
#endif
