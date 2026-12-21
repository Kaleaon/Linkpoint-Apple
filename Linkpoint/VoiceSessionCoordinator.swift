// Linkpoint for iOS — pure-Swift voice session coordinator & WebRTC
// constraint mapper (compiled in both LinkpointCore and Linkpoint.app).
//
// Keeps all VoiceParityPolicy runtime orchestration (TURN/ICE caching &
// retry-once, 10 Hz spatial frame deduplication, parcel/region auto-rejoin,
// foreground-only background suspension, reactive mute / push-to-talk, and
// VoiceProcessingSettingsValue -> WebRTC audio constraint mapping) testable
// under `swift test` without requiring binary WebRTC artifacts on macOS.

import Foundation

// MARK: - Voice session state mirror

/// Pure-Swift mirror of `linkpoint_base.VoiceSessionState` for UI and
/// coordinator logic.
enum VoiceSessionStateValue: String, Equatable {
    case idle
    case connecting
    case connected
    case closing
    case closed
    case failed

    var isActive: Bool {
        self == .connecting || self == .connected
    }

    var isConnected: Bool {
        self == .connected
    }

    var statusText: String {
        switch self {
        case .idle, .closed:
            return "Voice: disconnected"
        case .connecting:
            return "Voice: connecting…"
        case .connected:
            return "Voice: connected"
        case .closing:
            return "Voice: disconnecting…"
        case .failed:
            return "Voice: connection failed"
        }
    }
}

// MARK: - Voice processing -> WebRTC media constraints

/// Maps `VoiceProcessingSettingsValue` (U-62) into WebRTC mandatory
/// `RTCMediaConstraints` dictionaries for `RTCAudioSource` and offer creation.
///
/// Fine-grained 4-level C++ `webrtc::AudioProcessing::Config` tuning is out of
/// scope for prebuilt ObjC WebRTC binaries; noise suppression maps to boolean
/// `"true"` whenever `noiseSuppressionLevel > nsNone` (0), paired with iOS
/// `VoiceProcessingIO`.
enum VoiceProcessingConstraintMapper {
    static func processing(from settings: VoiceProcessingSettingsValue) -> VoiceParityPolicy.Processing {
        let clamped = settings.clamped()
        return VoiceParityPolicy.Processing(
            echoCancellation: clamped.echoCancellation,
            automaticGainControl: clamped.automaticGainControl,
            noiseSuppressionLevel: clamped.noiseSuppressionLevel
        )
    }

    static func audioSourceConstraints(for settings: VoiceProcessingSettingsValue) -> [String: String] {
        let proc = processing(from: settings)
        return [
            WebRtcAdapterContract.apmConstraintEchoCancellation: proc.echoCancellation ? "true" : "false",
            WebRtcAdapterContract.apmConstraintAutoGainControl: proc.automaticGainControl ? "true" : "false",
            WebRtcAdapterContract.apmConstraintNoiseSuppression: proc.noiseSuppressionOn ? "true" : "false",
            WebRtcAdapterContract.apmConstraintHighpassFilter: proc.highpassFilter ? "true" : "false",
        ]
    }

    static func offerConstraints(iceRestart: Bool = false) -> [String: String] {
        var constraints: [String: String] = [
            "OfferToReceiveAudio": WebRtcAdapterContract.offerToReceiveAudio ? "true" : "false",
            "OfferToReceiveVideo": WebRtcAdapterContract.offerToReceiveVideo ? "true" : "false",
        ]
        if iceRestart {
            constraints["IceRestart"] = "true"
        }
        return constraints
    }
}

// MARK: - Foreground spatial voice parity coordinator

/// Stateful coordinator enforcing `VoiceParityPolicy` rules for foreground
/// iOS spatial voice sessions: TURN caching, at-most-once ICE retry, parcel
/// and region auto-rejoin, foreground-only background suspension/resume,
/// spatial pose deduplication, and single-source reactive mute / push-to-talk.
final class VoiceParityCoordinator {
    struct PendingParcel: Equatable {
        var parcelLocalId: Int
        var channelUri: String
        var voiceServerType: String
    }

    struct GroupCallTarget: Equatable {
        var groupId: String
        var groupName: String
    }

    enum BackgroundRejoinTarget: Equatable {
        case spatial(parcelLocalId: Int?)
        case group(GroupCallTarget)
    }

    private(set) var generation: Int = 0
    private(set) var spatialJoinDesired: Bool = false
    private(set) var activeSpec: VoiceParityPolicy.Spec?
    private(set) var activeChannelUri: String?
    private(set) var activeGroupTarget: GroupCallTarget?
    private(set) var pendingBackgroundRejoin: BackgroundRejoinTarget?
    private(set) var pendingParcel: PendingParcel?
    private(set) var cachedProvisionedIceServers: [VoiceParityPolicy.IceServer] = []
    private(set) var startedWithCachedIceServers: Bool = false
    private(set) var isIceRetry: Bool = false
    private(set) var retryAlreadyTriggered: Bool = false
    private(set) var pendingOfflineRecoverySpec: VoiceParityPolicy.Spec?
    private(set) var microphoneMuted: Bool = VoiceParityPolicy.initialMicrophoneMuted
    private(set) var pushToTalkActive: Bool = false
    private(set) var listenOnly: Bool = false
    private(set) var moderatorMuted: Bool = false
    private(set) var suspendedForBackground: Bool = false
    private(set) var lastSentSpatialFrame: VoiceParityPolicy.SpatialFrame?
    private(set) var lastGridKey: String?
    let mirrorGate = VoiceMirrorGate()
    let detachGate = VoiceDetachGate(
        pttEnabled: false,
        openMicMuted: VoiceParityPolicy.initialMicrophoneMuted
    )
    private(set) var activeDetachIdentity: VoiceMirrorIdentity?
    private(set) var lastDetachOutcome: VoiceDetachOutcome?

    /// Evaluate grid transition using `IceRestartReconnectPolicy` so same-grid
    /// reconnects preserve voice rejoin intent while cross-grid switches reset.
    func evaluateGridTransition(nextGridKey: String?) -> IceRestartReconnectPolicy.GridTransition {
        let transition = IceRestartReconnectPolicy.gridTransition(previous: lastGridKey, next: nextGridKey)
        switch transition {
        case .initialAdopt(let next), .sameGridPreserve(let next), .crossGridReset(_, let next):
            lastGridKey = next
        case .rejectedBlankTarget:
            break
        }
        return transition
    }

    func teardownIntentOutcome(_ kind: IceRestartReconnectPolicy.TeardownKind) -> IceRestartReconnectPolicy.IntentOutcome {
        IceRestartReconnectPolicy.intentOutcome(kind)
    }

    func beginMirrorSession(sessionId: String) -> VoiceMirrorIdentity? {
        mirrorGate.beginSession(sessionId: sessionId)
    }

    func commitMirrorEmission(
        _ identity: VoiceMirrorIdentity,
        channel: VoiceMirrorChannel,
        sequence: UInt64
    ) -> Bool {
        mirrorGate.commit(identity, channel: channel, sequence: sequence)
    }

    // MARK: - Join & ICE / TURN policy

    /// Record a channel join attempt and resolve the initial ICE servers
    /// (`VoiceParityPolicy.initialIceServers`).
    @discardableResult
    func beginJoin(
        spec: VoiceParityPolicy.Spec,
        gridKey: String?,
        isIceRetry: Bool = false,
        groupTarget: GroupCallTarget? = nil
    ) -> [VoiceParityPolicy.IceServer] {
        if !isIceRetry {
            spatialJoinDesired = VoiceParityPolicy.spatialJoinDesired(afterJoining: spec)
            pendingParcel = nil
            retryAlreadyTriggered = false
        }
        activeSpec = spec
        activeChannelUri = nil
        if case .multiagent = spec {
            if let groupTarget {
                activeGroupTarget = groupTarget
            }
        } else {
            activeGroupTarget = nil
        }
        pendingBackgroundRejoin = nil
        suspendedForBackground = false
        lastSentSpatialFrame = nil
        self.isIceRetry = isIceRetry
        startedWithCachedIceServers = !cachedProvisionedIceServers.isEmpty
        detachGate.setIntent(
            spatialJoinDesired: spatialJoinDesired,
            pendingParcel: pendingParcel?.channelUri,
            pendingMultiagent: activeGroupTarget?.groupId
        )
        activeDetachIdentity = detachGate.attach(
            sessionId: "\(generation)-\(spec)",
            spec: "\(spec)",
            channelUri: activeChannelUri,
            label: activeGroupTarget?.groupName,
            isSpatial: spec.isLocal
        )

        let defaults = VoiceParityPolicy.defaultStunServers(gridKey: gridKey)
        return VoiceParityPolicy.initialIceServers(
            cached: cachedProvisionedIceServers,
            gridDefaults: defaults
        )
    }

    /// Apply provisioned TURN/ICE servers from the provision answer.
    /// Non-empty lists are cached and flagged for `updateIceServers` before
    /// remote answer SDP; empty lists do neither.
    func noteProvisionedIceServers(
        _ servers: [VoiceParityPolicy.IceServer]
    ) -> (cache: Bool, updateBeforeRemote: Bool) {
        let action = VoiceParityPolicy.provisionedIceAction(servers: servers)
        if action.cache {
            cachedProvisionedIceServers = servers
        }
        return action
    }

    /// Record that the active session reached `.connected` on `channelUri`.
    func noteConnected(channelUri: String?) {
        activeChannelUri = channelUri
    }

    /// Evaluate whether an ICE connection failure should trigger the single
    /// permitted retry (`VoiceParityPolicy.shouldRetryIce`).
    func consumeIceFailureRetryIfAllowed(sessionIsCurrent: Bool) -> Bool {
        let shouldRetry = VoiceParityPolicy.shouldRetryIce(
            isIceRetry: isIceRetry,
            startedWithCachedIceServers: startedWithCachedIceServers,
            cachedNow: cachedProvisionedIceServers,
            sessionIsCurrent: sessionIsCurrent,
            retryAlreadyTriggered: retryAlreadyTriggered
        )
        if shouldRetry {
            retryAlreadyTriggered = true
        }
        return shouldRetry
    }

    /// Park a voice recovery spec until connectivity returns
    /// (mirror cycle 768, Android a56dea42). The host re-reads
    /// connectivity (NWPathMonitor/scenePhase) synchronously at
    /// the park instant and passes it in: still-offline parks,
    /// already-online proceeds immediately so the spec is never
    /// stranded, stale generation/session aborts untouched.
    @discardableResult
    func parkOfflineRecovery(
        spec: VoiceParityPolicy.Spec,
        expectedGeneration: Int,
        requiredSessionMatches: Bool,
        isOnlineAtParkInstant: Bool
    ) -> VoiceOfflineIceRecoveryPolicy.ParkDecision {
        let decision = VoiceOfflineIceRecoveryPolicy.parkDecision(
            generationCurrent: expectedGeneration == generation,
            requiredSessionMatches: requiredSessionMatches,
            isOnlineAtParkInstant: isOnlineAtParkInstant
        )
        if decision == .parked {
            pendingOfflineRecoverySpec = spec
        }
        return decision
    }

    /// Hand the parked spec to the connectivity-return handover,
    /// exactly once.
    func takePendingOfflineRecoverySpec() -> VoiceParityPolicy.Spec? {
        defer { pendingOfflineRecoverySpec = nil }
        return pendingOfflineRecoverySpec
    }

    /// Synchronous ICE-failure decision (mirror cycle 768): the
    /// host calls this inside session teardown, before the failed
    /// state transition and event emit, so the current session
    /// emits IceConnectionFailed exactly once. Offline parks
    /// before the attempt budget; online launches one recovery
    /// (retryAlreadyTriggered is the once-only latch); exhausted
    /// budget clears any parked spec and ends continuity. On
    /// `.parkOffline` the host follows with `parkOfflineRecovery`.
    /// `maxAttempts` is supplied by the host; no cap is pinned here.
    func offlineIceFailureDecision(
        sessionIsCurrent: Bool,
        expectedGeneration: Int,
        isOnlineAtParkInstant: Bool,
        currentAttempt: Int,
        maxAttempts: Int
    ) -> VoiceOfflineIceRecoveryPolicy.IceFailureDecision {
        let decision = VoiceOfflineIceRecoveryPolicy.iceFailureDecision(
            isCurrentSession: sessionIsCurrent,
            generationCurrent: expectedGeneration == generation,
            isOnlineAtParkInstant: isOnlineAtParkInstant,
            currentAttempt: currentAttempt,
            maxAttempts: maxAttempts,
            retryAlreadyTriggered: retryAlreadyTriggered,
            startedWithCachedIceServers: startedWithCachedIceServers,
            hasCachedIceServers: !cachedProvisionedIceServers.isEmpty
        )
        switch decision.action {
        case .launchRecovery:
            retryAlreadyTriggered = true
        case .terminateContinuity:
            pendingOfflineRecoverySpec = nil
        default:
            break
        }
        return decision
    }

    /// The session-event collector must not re-handle
    /// IceConnectionFailed (the synchronous handler above owns
    /// it) and forwards nothing from a stale session.
    func shouldForwardCollectedVoiceEvent(
        sessionIsCurrent: Bool,
        isIceConnectionFailed: Bool
    ) -> Bool {
        VoiceOfflineIceRecoveryPolicy.shouldForwardCollectedEvent(
            isCurrentSession: sessionIsCurrent,
            isIceConnectionFailed: isIceConnectionFailed
        )
    }

    // MARK: - Region / parcel auto-rejoin

    /// Handle entering a new region. Preserves Multiagent calls; disconnects
    /// spatial voice while keeping rejoin intent, bumps generation, and
    /// clears any pending parcel.
    func onRegionEntered() -> VoiceParityPolicy.RegionEntryAction {
        generation &+= 1
        pendingParcel = nil
        lastSentSpatialFrame = nil
        let action = VoiceParityPolicy.regionEntryAction(activeSpec: activeSpec)
        if action == .leaveSpatialKeepIntent {
            applyLeaveEffects(VoiceParityPolicy.internalLeave)
            activeSpec = nil
            activeChannelUri = nil
        }
        return action
    }

    /// Handle a parcel voice info refresh under the current region availability.
    func onParcelRefreshed(
        parcelLocalId: Int,
        channelUri: String,
        voiceServerType: String,
        availability: VoiceParityPolicy.Availability,
        sessionConnected: Bool,
        expectedGeneration: Int? = nil
    ) -> VoiceParityPolicy.ApplyParcelAction {
        let generationCurrent = (expectedGeneration ?? generation) == generation
        guard generationCurrent else { return .ignore }

        let refreshAction = VoiceParityPolicy.parcelRefreshAction(
            activeSpec: activeSpec,
            spatialJoinDesired: spatialJoinDesired,
            availability: availability
        )
        switch refreshAction {
        case .infoOnly:
            return .ignore
        case .stashPendingUntilFeatures:
            pendingParcel = PendingParcel(
                parcelLocalId: parcelLocalId,
                channelUri: channelUri,
                voiceServerType: voiceServerType
            )
            return .ignore
        case .leaveLocalKeepIntent:
            applyLeaveEffects(VoiceParityPolicy.internalLeave)
            activeSpec = nil
            activeChannelUri = nil
            return .leaveLocalKeepIntent
        case .applyForSpatial:
            let decision = VoiceParityPolicy.applyParcelAction(
                generationCurrent: generationCurrent,
                spatialJoinDesired: spatialJoinDesired,
                activeSpec: activeSpec,
                channelUri: channelUri,
                voiceServerType: voiceServerType,
                parcelLocalId: parcelLocalId,
                sessionConnected: sessionConnected,
                activeChannelUri: activeChannelUri
            )
            if decision == .leaveLocalKeepIntent {
                applyLeaveEffects(VoiceParityPolicy.internalLeave)
                activeSpec = nil
                activeChannelUri = nil
            }
            return decision
        }
    }

    /// Drain any stashed parcel once SimulatorFeatures resolves availability.
    func onAvailabilityUpdated(
        _ availability: VoiceParityPolicy.Availability,
        sessionConnected: Bool
    ) -> VoiceParityPolicy.ApplyParcelAction {
        switch availability {
        case .unknown:
            return .ignore
        case .unavailable:
            pendingParcel = nil
            if activeSpec?.isLocal == true {
                applyLeaveEffects(VoiceParityPolicy.internalLeave)
                activeSpec = nil
                activeChannelUri = nil
                return .leaveLocalKeepIntent
            }
            return .ignore
        case .webRtc:
            guard let pending = pendingParcel else { return .ignore }
            pendingParcel = nil
            return onParcelRefreshed(
                parcelLocalId: pending.parcelLocalId,
                channelUri: pending.channelUri,
                voiceServerType: pending.voiceServerType,
                availability: .webRtc,
                sessionConnected: sessionConnected
            )
        }
    }

    // MARK: - Leave, disconnect & foreground-only background lifecycle

    func onUserLeave() {
        let outcome = detachGate.beginLeave(callerTaskId: nil)
        lastDetachOutcome = outcome
        activeDetachIdentity = nil
        if let detached = outcome.detached {
            detachGate.finishLeave(detached, clearSpatialIntent: true, result: .succeeded)
        }
        applyLeaveEffects(VoiceParityPolicy.userLeave)
        activeSpec = nil
        activeChannelUri = nil
        activeGroupTarget = nil
        pendingBackgroundRejoin = nil
        suspendedForBackground = false
        pushToTalkActive = false
        listenOnly = false
        moderatorMuted = false
        lastSentSpatialFrame = nil
    }

    func onInternalLeave() {
        let outcome = detachGate.detach(
            clearSpatialIntent: false,
            callerTaskId: nil,
            mode: .awaited
        )
        lastDetachOutcome = outcome
        activeDetachIdentity = nil
        if let detached = outcome.detached {
            detachGate.finishLeave(detached, clearSpatialIntent: false, result: .succeeded)
        }
        applyLeaveEffects(VoiceParityPolicy.internalLeave)
        activeSpec = nil
        activeChannelUri = nil
        pushToTalkActive = false
        listenOnly = false
        moderatorMuted = false
        lastSentSpatialFrame = nil
    }

    func onDisconnect() {
        let outcome = detachGate.detachForDisconnect(preserveIntent: false)
        lastDetachOutcome = outcome
        activeDetachIdentity = nil
        applyLeaveEffects(VoiceParityPolicy.disconnect)
        activeSpec = nil
        activeChannelUri = nil
        activeGroupTarget = nil
        pendingBackgroundRejoin = nil
        suspendedForBackground = false
        microphoneMuted = VoiceParityPolicy.initialMicrophoneMuted
        pushToTalkActive = false
        listenOnly = false
        moderatorMuted = false
        lastSentSpatialFrame = nil
        generation &+= 1
    }

    /// Synchronous disconnect detach with optional stale-identity protection
    /// (`VoiceDetachPolicy`, cycle 537). Refuses to detach a newer session when
    /// `expected` does not match the currently attached identity.
    @discardableResult
    func detachForDisconnect(
        preserveIntent: Bool,
        expected: VoiceMirrorIdentity? = nil
    ) -> VoiceDetachOutcome {
        let outcome = detachGate.detachForDisconnect(
            preserveIntent: preserveIntent,
            expected: expected
        )
        lastDetachOutcome = outcome
        if !outcome.refusedStale {
            activeDetachIdentity = nil
            if !preserveIntent {
                applyLeaveEffects(VoiceParityPolicy.disconnect)
                activeGroupTarget = nil
                pendingBackgroundRejoin = nil
                suspendedForBackground = false
            } else {
                applyLeaveEffects(VoiceParityPolicy.internalLeave)
            }
            activeSpec = nil
            activeChannelUri = nil
            pushToTalkActive = false
            listenOnly = false
            moderatorMuted = false
            lastSentSpatialFrame = nil
        }
        return outcome
    }

    /// Re-asserts idle/empty state after an awaited detached `leave()` completes,
    /// without clobbering any newer session attached in the meantime.
    @discardableResult
    func finishDetachedLeave(
        _ identity: VoiceMirrorIdentity,
        clearSpatialIntent: Bool,
        result: VoiceLeaveResult
    ) -> Bool {
        detachGate.finishLeave(
            identity,
            clearSpatialIntent: clearSpatialIntent,
            result: result
        )
    }

    /// Records a background suspension or involuntary voice drop while
    /// backgrounded, preserving auto-rejoin intent for both spatial and group
    /// calls so returning to the foreground can rejoin cleanly. Always resets
    /// push-to-talk and mutes the local microphone.
    @discardableResult
    func onBackgroundSuspend() -> Bool {
        let target = computeBackgroundRejoinTarget()
        pendingBackgroundRejoin = target
        let hadVoice = target != nil
        suspendedForBackground = hadVoice
        if activeSpec != nil {
            applyLeaveEffects(VoiceParityPolicy.internalLeave)
            activeSpec = nil
            activeChannelUri = nil
        }
        pushToTalkActive = false
        microphoneMuted = true
        lastSentSpatialFrame = nil
        return hadVoice
    }

    /// Called when an active spatial or group voice call continuing in the
    /// background drops due to an audio interruption or network loss.
    /// Preserves the rejoin target for foreground recovery.
    @discardableResult
    func onBackgroundCallDropped() -> BackgroundRejoinTarget? {
        let target = computeBackgroundRejoinTarget()
        pendingBackgroundRejoin = target
        suspendedForBackground = (target != nil)
        if activeSpec != nil {
            applyLeaveEffects(VoiceParityPolicy.internalLeave)
            activeSpec = nil
            activeChannelUri = nil
        }
        pushToTalkActive = false
        lastSentSpatialFrame = nil
        return target
    }

    /// Consumes and returns any pending spatial or group rejoin target when
    /// returning to the foreground.
    func consumeForegroundRejoinTarget() -> BackgroundRejoinTarget? {
        guard suspendedForBackground else { return nil }
        let target = pendingBackgroundRejoin
            ?? (spatialJoinDesired ? .spatial(parcelLocalId: nil) : nil)
        suspendedForBackground = false
        pendingBackgroundRejoin = nil
        return target
    }

    /// Returns `true` when foreground return should automatically rejoin
    /// spatial or group voice.
    func onForegroundResume() -> Bool {
        consumeForegroundRejoinTarget() != nil
    }

    private func computeBackgroundRejoinTarget() -> BackgroundRejoinTarget? {
        if case .multiagent = activeSpec, let group = activeGroupTarget {
            return .group(group)
        }
        if case .local(let parcelLocalId) = activeSpec {
            return .spatial(parcelLocalId: parcelLocalId)
        }
        if spatialJoinDesired {
            return .spatial(parcelLocalId: nil)
        }
        return nil
    }

    private func applyLeaveEffects(_ effects: VoiceParityPolicy.LeaveEffects) {
        if effects.clearsSpatialIntent {
            spatialJoinDesired = false
        }
        if effects.clearsPendingParcel {
            pendingParcel = nil
        }
        if effects.clearsCachedIceServers {
            cachedProvisionedIceServers = []
        }
        if effects.cancelsIceRetry {
            isIceRetry = false
            retryAlreadyTriggered = false
        }
    }

    // MARK: - Reactive mute & push-to-talk

    var canUsePushToTalk: Bool {
        !listenOnly && !moderatorMuted
    }

    @discardableResult
    func toggleMute() -> Bool {
        guard !listenOnly else {
            pushToTalkActive = false
            microphoneMuted = true
            return microphoneMuted
        }
        pushToTalkActive = false
        microphoneMuted = VoiceParityPolicy.toggledMute(current: microphoneMuted)
        return microphoneMuted
    }

    /// Deterministically sets microphone mute state (used by CallKit
    /// `CXSetMutedCallAction` and direct mute controls).
    @discardableResult
    func setMuted(_ muted: Bool) -> Bool {
        guard !listenOnly else {
            pushToTalkActive = false
            microphoneMuted = true
            return microphoneMuted
        }
        pushToTalkActive = false
        microphoneMuted = muted
        return microphoneMuted
    }

    @discardableResult
    func setListenOnly(_ enabled: Bool) -> Bool {
        listenOnly = enabled
        if enabled {
            pushToTalkActive = false
            microphoneMuted = true
        }
        return microphoneMuted
    }

    @discardableResult
    func applyListenOnlyMute() -> Bool {
        setListenOnly(true)
    }

    /// Inbound self-moderator mute cuts the mic immediately; moderator unmute
    /// never auto-unmutes the local microphone.
    @discardableResult
    func applyModeratorMute(_ moderatorMuted: Bool) -> Bool {
        self.moderatorMuted = moderatorMuted
        if moderatorMuted {
            pushToTalkActive = false
        }
        microphoneMuted = VoiceParityPolicy.muteAfterModeratorEvent(
            current: microphoneMuted,
            moderatorMuted: moderatorMuted
        )
        return microphoneMuted
    }

    /// Audio session interruption resets push-to-talk and mutes the microphone
    /// when beginning; ending an interruption never auto-unmutes locally.
    @discardableResult
    func onAudioInterruption(_ interrupted: Bool) -> Bool {
        if interrupted {
            pushToTalkActive = false
            microphoneMuted = true
        }
        return microphoneMuted
    }

    /// Hold-to-talk control: pressing unmutes the microphone; releasing mutes it.
    /// Blocked while listen-only mode or moderator mute is active.
    @discardableResult
    func setPushToTalk(_ active: Bool) -> Bool {
        guard canUsePushToTalk else {
            pushToTalkActive = false
            microphoneMuted = true
            return microphoneMuted
        }
        pushToTalkActive = active
        microphoneMuted = !active
        return microphoneMuted
    }

    var microphoneEnabled: Bool {
        VoiceParityPolicy.microphoneEnabled(muted: microphoneMuted)
    }

    // MARK: - Spatial pose deduplication (10 Hz tick)

    /// Compute and deduplicate the next spatial frame for the 10 Hz ticker.
    /// Returns `nil` when no speaker position is known or the frame matches
    /// the last transmitted frame.
    func nextSpatialFrame(
        regionHandle: Int64,
        avatarPos: VoiceParityPolicy.Vec3?,
        regionPos: VoiceParityPolicy.Vec3?,
        bodyYawRadians: Float,
        earsAtCamera: Bool,
        cameraEye: VoiceParityPolicy.Vec3?,
        cameraForward: VoiceParityPolicy.Vec3?
    ) -> VoiceParityPolicy.SpatialFrame? {
        guard let next = VoiceParityPolicy.spatialFrame(
            regionHandle: regionHandle,
            avatarPos: avatarPos,
            regionPos: regionPos,
            bodyYawRadians: bodyYawRadians,
            earsAtCamera: earsAtCamera,
            cameraEye: cameraEye,
            cameraForward: cameraForward
        ) else {
            return nil
        }
        guard VoiceParityPolicy.shouldSendSpatial(previous: lastSentSpatialFrame, next: next) else {
            return nil
        }
        lastSentSpatialFrame = next
        return next
    }

    // MARK: - Mic recorder failure presentation

    static func micCaptureDisplayMessage(
        for error: Error?,
        unavailableMessage: String
    ) -> String? {
        MicRecorderFailurePolicy.captureDisplayMessage(
            for: error,
            unavailableMessage: unavailableMessage
        )
    }

    static func micPlaybackDisplayMessage(
        for error: Error?,
        playbackFailedMessage: String
    ) -> String? {
        MicRecorderFailurePolicy.playbackDisplayMessage(
            for: error,
            playbackFailedMessage: playbackFailedMessage
        )
    }

    static func micEncodeDisplayMessage(
        for error: Error?,
        encodeFailedMessage: String
    ) -> String? {
        MicRecorderFailurePolicy.encodeDisplayMessage(
            for: error,
            encodeFailedMessage: encodeFailedMessage
        )
    }

    static func micReadFailedDisplayMessage(
        code: Int,
        locale: Locale = .current
    ) -> String {
        MicRecorderLabels.localized(in: locale).readFailedText(code: code)
    }

    static var micCaptureDurationBounds: ClosedRange<Double> {
        MicRecorderShellPolicy.minimumCaptureSeconds ... MicRecorderShellPolicy.maximumCaptureSeconds
    }
}
