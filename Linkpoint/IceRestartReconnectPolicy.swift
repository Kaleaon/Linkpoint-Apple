import Foundation

// MARK: - WebRTC ICE-restart renegotiation + grid-aware voice

// reconnect (mirror cycle 546, Android PR #371)
//
// Origin: Linkpoint-Android PR #371 (merge
// 28352ca33f9d7920df752dbf8eb8920a63d156ed, shipped
// v2.0.0.414, 10 files +745/-69). macOS mirrored it in
// cycle 545 (e617dd9b); this is the iOS translation —
// behaviour only, never the mac shell: iOS is touch,
// single-window, safe areas, strict scene lifecycle.
//
// Android semantics mirrored, as one bounded contract:
//  * createOffer(iceRestart:) — a mid-session restart
//    offer carries fresh ICE credentials; the peer's
//    renegotiation-needed callback stays a no-op so no
//    duplicate unsolicited offer is minted.
//  * VoiceSignaling.reoffer posts {viewer_session,
//    voice_server_type: "webrtc", jsep:{type:"offer",
//    sdp}} to the VoiceSignalingRequest cap and parses
//    jsep.sdp from the answer; null on any failure.
//  * Network handover (Wi-Fi <-> cellular) and ICE
//    DISCONNECTED both schedule a serialized, coalesced
//    ICE restart, gated on CONNECTED: cancel trickle
//    flush, restartIce() best-effort, createOffer
//    (iceRestart: true), Opus-munge, clear stale pending
//    candidates, gatheringComplete = false, setLocal,
//    reoffer, setRemote(answer), restart trickle flush,
//    (re)start the disconnect grace timer.
//  * Missing viewer session / missing cap / rejected or
//    blank answer / thrown renegotiation / grace expiry
//    escalate immediately to ICE failure, so the
//    controller re-provisions (cached ICE servers) while
//    preserving mic mute, PTT, listen-only and per-peer
//    volume. Cancellation propagates, never escalates.
//  * Trickle flush is bounded: 150 ms polling, exits on
//    gathering-complete OR a 15 s gathering timeout,
//    flushing once more and sending the completion
//    sentinel either way. Grace is 5 s.
//  * Grid-aware reconnect: resetForGridSwitch only
//    disconnects (preserveIntent = false) when the new
//    grid key differs from a non-null previous key
//    (trimmed, lowercased). Same-grid reconnects —
//    including EventQueue GONE_404 exhaustion teardown
//    with preserveVoiceIntent — keep rejoin intent, the
//    active channel label and the multiagent call.
//    Explicit logout, manual leave and cross-grid
//    switches clear label + call + pending outgoing.
//
// Credited, not duplicated: IosWebRtcVoiceEngine,
// VoiceSessionCoordinator, VoiceControllerMirrorPolicy,
// VoiceDetachPolicy, IncomingVoiceCallPolicy,
// VoiceParityPolicy, BackgroundSessionPolicy (c426),
// NotificationsConnectionSettingsPolicy (c545). None
// carried an ICE-restart offer, a reoffer, a coalescing
// scheduler, a bounded trickle deadline, or grid-aware
// intent preservation.
//
// Origin defects NOT copied:
//  * The pending flag is cleared when the mutex is
//    acquired, before the restart runs — a handover
//    during the restart queues a second full restart
//    even if the first recovered. Here the slot is held
//    for the whole attempt and a request during it only
//    marks one follow-up, dropped if ICE reconnected.
//  * The grace timer starts before the offer and again
//    after the answer with no generation guard, so a
//    slow reoffer can be failed by its own first timer.
//    Here every timer/answer carries the attempt epoch.
//  * iceGatheringTimeoutMs <= 0 silently unbounds the
//    flush loop, and the completion sentinel is sent on
//    timeout as if gathering completed. Here the
//    deadline is clamped positive and timeout is a
//    distinct, labelled outcome.
//  * Pending candidates are cleared after createOffer,
//    discarding candidates the restart itself gathered.
//    Here stale candidates are cleared before restartIce.
//  * reoffer validates neither answer type nor blank
//    session/cap. Here all three are typed rejections.
//  * A blank new grid key overwrites gridKey and reads
//    as a cross-grid switch, wiping intent. Here a
//    blank target is rejected and state is untouched.
//  * Preserved label/call after GONE_404 have no expiry.
//    Here preservation is bounded by a reconnect window.
//
// iOS translation (touch parameters, never a macOS or
// Android copy): triggers are NWPathMonitor interface
// handover (Wi-Fi <-> cellular), ICE state, scene
// becoming active again, AVAudioSession interruption
// end, and a touch button in the single voice sheet.
// There is no foreground service, no WifiLock and no
// battery-exemption prompt. Strict lifecycle: a restart
// never starts while the scene is inactive/background
// or an audio interruption is live — the request is
// deferred (coalesced) and re-evaluated on foreground /
// interruption-end, still gated on CONNECTED. The
// reconnect control is present-but-disabled in flight,
// at least 48 pt tall, inside the safe area, and
// VoiceOver announces once per episode. Policy only:
// live wiring is catch-up G-546-1. UNVERIFIED-ON-APPLE.

enum IceRestartReconnectPolicy {
    static let trickleFlushIntervalMs = 150
    static let iceDisconnectGraceMs = 5_000
    static let iceGatheringTimeoutMs = 15_000
    /// How long preserved intent survives a same-grid
    /// drop before it is stale (origin: unbounded).
    static let preservedIntentWindowMs = 10 * 60 * 1_000
    static let voiceServerType = "webrtc"
    static let signalingCap = "VoiceSignalingRequest"
    /// Minimum touch height for the reconnect control.
    static let reconnectTouchTargetPt = 48

    // MARK: Grid identity

    static func normalizedGridKey(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return trimmed.isEmpty ? nil : trimmed
    }

    enum GridTransition: Equatable {
        /// No previous grid: adopt, nothing to tear down.
        case initialAdopt(next: String)
        /// Same grid (normalized): preserve rejoin intent,
        /// label, multiagent call; do not disconnect.
        case sameGridPreserve(key: String)
        /// Different grid: disconnect preserveIntent=false,
        /// clear label, call and pending outgoing.
        case crossGridReset(previous: String, next: String)
        /// Blank target: reject, leave state untouched.
        case rejectedBlankTarget(previous: String?)
    }

    static func gridTransition(previous: String?, next: String?) -> GridTransition {
        let prev = normalizedGridKey(previous)
        guard let target = normalizedGridKey(next) else {
            return .rejectedBlankTarget(previous: prev)
        }
        guard let prev else { return .initialAdopt(next: target) }
        return prev == target
            ? .sameGridPreserve(key: target)
            : .crossGridReset(previous: prev, next: target)
    }

    enum TeardownKind: Equatable {
        case eventQueueGoneExhausted
        case sameGridReconnect
        case explicitLogout
        case manualLeaveVoice
        case crossGridSwitch
    }

    struct IntentOutcome: Equatable {
        var preserveRejoinIntent: Bool
        var preserveChannelLabel: Bool
        var preserveMultiagentCall: Bool
        var clearPendingOutgoing: Bool
    }

    static func intentOutcome(_ kind: TeardownKind) -> IntentOutcome {
        switch kind {
        case .eventQueueGoneExhausted, .sameGridReconnect:
            return IntentOutcome(
                preserveRejoinIntent: true,
                preserveChannelLabel: true,
                preserveMultiagentCall: true,
                clearPendingOutgoing: true
            )
        case .explicitLogout, .manualLeaveVoice, .crossGridSwitch:
            return IntentOutcome(
                preserveRejoinIntent: false,
                preserveChannelLabel: false,
                preserveMultiagentCall: false,
                clearPendingOutgoing: true
            )
        }
    }

    /// Preserved intent is only honoured inside its
    /// window and only back on the same grid.
    static func preservedIntentUsable(
        preservedAtMs: Int, nowMs: Int,
        preservedGrid: String?, reconnectGrid: String?
    ) -> Bool {
        guard nowMs >= preservedAtMs,
              nowMs - preservedAtMs <= preservedIntentWindowMs,
              let a = normalizedGridKey(preservedGrid),
              let b = normalizedGridKey(reconnectGrid)
        else { return false }
        return a == b
    }

    // MARK: Restart scheduling (serialized + coalesced)

    enum SessionState: Equatable {
        case idle, connecting, connected, failed, closed
    }

    enum Trigger: Equatable {
        case networkHandover
        case iceDisconnected
        case sceneBecameActive
        case audioInterruptionEnded
        case touchReconnectVoice
    }

    /// iOS scene lifecycle, as the shell reports it.
    enum ScenePhase: Equatable {
        case active, inactive, background
    }

    enum ScheduleDecision: Equatable {
        case startAttempt(epoch: Int)
        /// An attempt is in flight; remember at most one
        /// follow-up, re-checked when it finishes.
        case coalescedIntoInFlight(epoch: Int)
        case ignoredNotConnected(state: SessionState)
        /// Scene inactive/background or audio interrupted:
        /// remember one deferred request, re-evaluated on
        /// foreground / interruption-end. Never start a
        /// restart the system is about to suspend.
        case deferredUntilForeground
    }

    struct Scheduler: Equatable {
        private(set) var epoch = 0
        private(set) var inFlightEpoch: Int?
        private(set) var followUpRequested = false
        private(set) var deferredRequested = false

        mutating func request(
            state: SessionState, scene: ScenePhase,
            audioInterrupted: Bool
        ) -> ScheduleDecision {
            guard state == .connected else {
                return .ignoredNotConnected(state: state)
            }
            if let inFlightEpoch {
                followUpRequested = true
                return .coalescedIntoInFlight(epoch: inFlightEpoch)
            }
            guard scene == .active, !audioInterrupted else {
                deferredRequested = true
                return .deferredUntilForeground
            }
            deferredRequested = false
            epoch += 1
            inFlightEpoch = epoch
            return .startAttempt(epoch: epoch)
        }

        /// Foreground / interruption-end re-evaluation of
        /// a deferred request; nil when nothing deferred.
        mutating func resumeDeferred(
            state: SessionState, scene: ScenePhase,
            audioInterrupted: Bool, iceReconnected: Bool
        ) -> ScheduleDecision? {
            guard deferredRequested else { return nil }
            if iceReconnected {
                deferredRequested = false
                return nil
            }
            return request(state: state, scene: scene,
                           audioInterrupted: audioInterrupted)
        }

        /// Finish the in-flight attempt. A coalesced
        /// follow-up only becomes a new attempt if ICE is
        /// still not reconnected; otherwise it is dropped
        /// (origin queued a duplicate restart blindly).
        mutating func finish(
            epoch finished: Int, iceReconnected: Bool,
            state: SessionState, scene: ScenePhase,
            audioInterrupted: Bool
        ) -> ScheduleDecision? {
            guard inFlightEpoch == finished else { return nil }
            inFlightEpoch = nil
            let wanted = followUpRequested
            followUpRequested = false
            guard wanted, !iceReconnected else { return nil }
            return request(state: state, scene: scene,
                           audioInterrupted: audioInterrupted)
        }

        /// Stale timers/answers from an older epoch (or a
        /// replaced peer) must never act on the session.
        func isCurrent(epoch candidate: Int, peerMatches: Bool) -> Bool {
            peerMatches && inFlightEpoch == candidate
        }
    }

    // MARK: Restart sequence

    enum Step: Equatable, CaseIterable {
        case startGraceTimer
        case cancelTrickleFlush
        case clearStalePendingCandidates
        case restartIceBestEffort
        case createOfferIceRestart
        case mungeOpusSdp
        case markGatheringIncomplete
        case setLocalDescription
        case reofferToSignalingCap
        case validateAnswer
        case verifySamePeerStillConnected
        case setRemoteDescription
        case restartTrickleFlush
        case restartGraceTimer
    }

    static let restartSequence: [Step] = Step.allCases

    struct Preconditions: Equatable {
        var state: SessionState
        var remoteDescriptionSet: Bool
        var viewerSession: String?
        var signalingCapUrl: String?
    }

    enum Failure: Equatable {
        case missingViewerSession
        case missingSignalingCap
        case answerRejectedOrBlank
        case answerWrongType(String)
        case renegotiationThrew(String)
        case graceExpired
    }

    enum Eligibility: Equatable {
        case eligible
        case notConnected
        case remoteDescriptionNotSet
        case escalate(Failure)
    }

    static func eligibility(_ p: Preconditions) -> Eligibility {
        guard p.state == .connected else { return .notConnected }
        guard p.remoteDescriptionSet else { return .remoteDescriptionNotSet }
        if normalizedGridKey(p.viewerSession) == nil {
            return .escalate(.missingViewerSession)
        }
        if normalizedGridKey(p.signalingCapUrl) == nil {
            return .escalate(.missingSignalingCap)
        }
        return .eligible
    }

    /// Reoffer payload shape; the SDP itself is opaque
    /// here and Opus-munged by the existing munger.
    struct ReofferFields: Equatable {
        var viewerSession: String
        var voiceServerType: String
        var jsepType: String
        var jsepSdp: String
    }

    static func reofferFields(viewerSession: String, mungedOfferSdp: String) -> ReofferFields? {
        let session = viewerSession.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !session.isEmpty,
              !mungedOfferSdp.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return nil }
        return ReofferFields(
            viewerSession: session,
            voiceServerType: voiceServerType,
            jsepType: "offer",
            jsepSdp: mungedOfferSdp
        )
    }

    static func validateAnswer(type: String?, sdp: String?) -> Failure? {
        guard let sdp,
              !sdp.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return .answerRejectedOrBlank }
        if let type, type.lowercased() != "answer" {
            return .answerWrongType(type)
        }
        return nil
    }

    // MARK: Bounded trickle flush

    enum TrickleOutcome: Equatable {
        case gatheringComplete
        /// Deadline hit first: flush what we have and say
        /// so; never claim gathering completed.
        case gatheringTimedOut
        case keepPolling
    }

    /// Origin: timeout <= 0 meant unbounded. Here any
    /// non-positive request falls back to the default.
    static func effectiveGatheringTimeoutMs(requested: Int) -> Int {
        requested > 0 ? requested : iceGatheringTimeoutMs
    }

    static func trickleOutcome(
        gatheringComplete: Bool, elapsedMs: Int, requestedTimeoutMs: Int
    ) -> TrickleOutcome {
        if gatheringComplete { return .gatheringComplete }
        return elapsedMs >= effectiveGatheringTimeoutMs(requested: requestedTimeoutMs)
            ? .gatheringTimedOut
            : .keepPolling
    }

    // MARK: Failure escalation + preserved user state

    struct PreservedUserState: Equatable {
        var microphoneMuted: Bool
        var pushToTalkEnabled: Bool
        var listenOnly: Bool
        var perPeerVolumes: [String: Double]
    }

    enum Escalation: Equatable {
        /// Re-provision with cached ICE servers, restoring
        /// the user's mute/PTT/listen-only/volumes.
        case reprovisionPreserving(PreservedUserState)
        /// Cancellation is not a failure; it propagates.
        case propagateCancellation
    }

    static func escalation(
        for failure: Failure?, cancelled: Bool,
        preserving state: PreservedUserState
    ) -> Escalation? {
        if cancelled { return .propagateCancellation }
        guard failure != nil else { return nil }
        return .reprovisionPreserving(state)
    }

    // MARK: iOS shell surface (single window, touch)

    struct ShellSurface: Equatable {
        var reconnectTitle: String
        /// Present-but-disabled while a restart is in
        /// flight or the session is not connected; the
        /// control never disappears mid-episode.
        var reconnectEnabled: Bool
        var touchTargetPt: Int
        /// Status lives in the one voice sheet / banner,
        /// inset by the safe area — never under the notch
        /// or home indicator.
        var respectsSafeArea: Bool
        var statusText: String
        var announceOncePerEpisode: Bool
    }

    static func shellSurface(
        state: SessionState, restartInFlight: Bool,
        scene: ScenePhase
    ) -> ShellSurface {
        let status: String
        if restartInFlight {
            status = "Voice reconnecting…"
        } else if state == .connected {
            status = "Voice connected"
        } else if state == .failed {
            status = "Voice disconnected"
        } else {
            status = "Voice off"
        }
        return ShellSurface(
            reconnectTitle: "Reconnect Voice",
            reconnectEnabled: state == .connected
                && !restartInFlight && scene == .active,
            touchTargetPt: reconnectTouchTargetPt,
            respectsSafeArea: true,
            statusText: status,
            announceOncePerEpisode: restartInFlight
                && scene == .active
        )
    }
}
