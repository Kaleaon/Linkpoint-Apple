import Foundation

// MARK: - VoiceController detachActiveSession (cycle 537)

//
// Android PR #381 bundled slice, VoiceController.kt +27/-7
// (head d7ea1814, base 5486102b, merge 3bb6ed93; split out
// unmirrored in cycle 532): leaveInternal was split into a
// synchronous detachActiveSession(clearSpatialIntent,
// currentJob) returning the detached VoiceChannelSession?,
// plus callers that own the actual leave(). onDisconnected
// now detaches synchronously on the caller's thread and
// only the detached session's leave() runs async in scope;
// previously the whole leaveInternal was launched async, so
// the dead session stayed attached (and a reconnect could
// race it) until the coroutine ran. leaveInternal detaches
// with currentJob = the calling coroutine's Job, awaits
// s.leave(), then re-asserts IDLE / empty participants /
// cleared label ONLY if session is still null, so a session
// joined during the await is never clobbered.
//
// Detach itself, in origin order: clear spatial intent +
// pending parcel/multiagent rejoin when asked; cancel the
// ICE-retry job unless it IS the caller (self-cancel guard),
// then null its slot either way; capture session, null
// session/activeSpec/activeChannelUri, isSpatialChannel =
// false, label cleared iff clearing intent, hasMicCapture /
// pttActive / listenOnly / moderatorMuted = false,
// microphoneMuted = pttEnabled ? true : openMicMuted,
// known participants cleared, mirror jobs cancelled +
// cleared; if a session existed, state = IDLE and
// participants empty immediately, before leave() runs.
// Returns the session (nil = nothing to leave, no launch).
//
// Distinct from cycle 527 (VoiceControllerMirrorPolicy,
// b71188f2): that gate decides whether mirrored emissions
// may commit; this policy decides how the active session is
// detached and who leaves it. They compose: detach clears
// the current identity first (527 teardown rule), so late
// emissions from the detached session drop at the 527 gate,
// and the (sessionId, generation) identity type is shared.
//
// iOS translation (never an Android/macOS copy): touch
// single-window shell, strict lifecycle. Detach is a
// synchronous, lock-held state transition with NO effects
// run inline — cancel/leave work is returned as an effect
// list for the caller to run outside the lock (disconnect:
// fire-and-forget Task; explicit leave / CallKit end /
// logout: awaited). scenePhase leaving .active and
// AVAudioSession interruption do NOT detach (they cut PTT
// via cycle-527 PttRearmGate); only disconnect, explicit
// leave, logout and grid switch detach. Safe areas/notch
// do not affect voice detach. Policy only; live wiring
// into VoiceSessionCoordinator / SessionBridge is
// catch-up G-537-1. UNVERIFIED-ON-APPLE.
//
// Defects in the origin slice, recorded, not copied:
// (1) No origin tests for the slice — tests below pin it.
// (2) No-session detach left state/participants stale
//     (reset only ran when s != nil) — detach here always
//     normalises to idle/empty.
// (3) onDisconnected detached unconditionally, so a stale
//     disconnect arriving after a reconnect joined could
//     detach the NEW session — detach(expected:) refuses
//     a mismatched identity and changes nothing.
// (4) Mirror jobs were cancelled unconditionally, incl. a
//     caller running inside one — the caller's own task id
//     is excluded from the cancel list and reported.
// (5) onDisconnected swallowed every Exception from
//     leave(), incl. CancellationException — outcomes here
//     distinguish failed from cancelled, and cancelled
//     must propagate, never be logged-and-dropped.
// (6) leave() throwing skipped the post-leave reset —
//     finishLeave applies it on failure too (state is
//     already idle from detach; this re-asserts it) while
//     still surfacing the failure to the caller.

/// How the caller must run the detached session's leave().
enum VoiceLeaveMode: Equatable {
    /// Disconnect: detach already done synchronously;
    /// leave runs fire-and-forget, failure only logged.
    case fireAndForget
    /// Explicit leave / logout / CallKit end: caller
    /// awaits leave(), then calls finishLeave.
    case awaited
    /// Nothing was attached; no leave to run at all.
    case none
}

/// Effects detach asks the caller to perform, outside the
/// lock, in list order. Detach itself performs none.
enum VoiceDetachEffect: Equatable {
    case cancelIceRetry(taskId: UInt64)
    /// Caller was the ICE-retry task: slot cleared, but
    /// the caller is not cancelled under itself.
    case iceRetrySelfDetach(taskId: UInt64)
    case cancelMirrorTasks(taskIds: [UInt64])
    /// Caller's own mirror task, excluded from cancelling.
    case mirrorCallerRetained(taskId: UInt64)
    case leaveSession(VoiceMirrorIdentity, mode: VoiceLeaveMode)
}

/// Observable controller state after a detach (or attach).
struct VoiceDetachSnapshot: Equatable {
    var identity: VoiceMirrorIdentity?
    var activeSpec: String?
    var activeChannelUri: String?
    var isSpatialChannel: Bool
    var activeCallLabel: String?
    var isIdle: Bool
    var participantIds: Set<String>
    var knownParticipantIds: Set<String>
    var hasMicrophoneCapture: Bool
    var pttActive: Bool
    var microphoneMuted: Bool
    var listenOnly: Bool
    var moderatorMuted: Bool
    var spatialJoinDesired: Bool
    var pendingParcelForRejoin: String?
    var pendingMultiagentForRejoin: String?
    var iceRetryTaskId: UInt64?
    var mirrorTaskIds: [UInt64]
}

struct VoiceDetachOutcome: Equatable {
    /// The session that was detached, nil if none / refused.
    var detached: VoiceMirrorIdentity?
    /// True when detach(expected:) refused a stale identity.
    var refusedStale: Bool
    var effects: [VoiceDetachEffect]
    var snapshot: VoiceDetachSnapshot
}

/// Result of the caller-run leave() for finishLeave.
enum VoiceLeaveResult: Equatable {
    case succeeded
    case failed
    /// Cancellation must propagate to the caller, never
    /// be swallowed as a teardown failure (defect 5).
    case cancelled
}

/// Synchronous-detach gate for the active voice session.
/// All state is NSLock-protected; effects run outside.
final class VoiceDetachGate {
    private let lock = NSLock()
    private var nextGeneration: UInt64 = 0
    private var snapshot: VoiceDetachSnapshot
    private let pttEnabled: Bool
    private let openMicMuted: Bool
    /// Identity detached and awaiting finishLeave, if any.
    private var awaitingLeave: VoiceMirrorIdentity?

    init(pttEnabled: Bool, openMicMuted: Bool) {
        self.pttEnabled = pttEnabled
        self.openMicMuted = openMicMuted
        self.snapshot = VoiceDetachSnapshot(
            identity: nil, activeSpec: nil, activeChannelUri: nil,
            isSpatialChannel: false, activeCallLabel: nil,
            isIdle: true, participantIds: [], knownParticipantIds: [],
            hasMicrophoneCapture: false, pttActive: false,
            microphoneMuted: pttEnabled ? true : openMicMuted,
            listenOnly: false, moderatorMuted: false,
            spatialJoinDesired: false, pendingParcelForRejoin: nil,
            pendingMultiagentForRejoin: nil, iceRetryTaskId: nil,
            mirrorTaskIds: []
        )
    }

    func currentSnapshot() -> VoiceDetachSnapshot {
        lock.lock()
        defer { lock.unlock() }
        return snapshot
    }

    /// Attach a freshly joined session. Generation only
    /// increases (cycle-527 ABA rule); nil if exhausted.
    /// Intent fields are caller-managed via setIntent.
    func attach(
        sessionId: String, spec: String, channelUri: String?,
        label: String?, isSpatial: Bool,
        participantIds: Set<String> = [],
        iceRetryTaskId: UInt64? = nil,
        mirrorTaskIds: [UInt64] = []
    ) -> VoiceMirrorIdentity? {
        lock.lock()
        defer { lock.unlock() }
        guard nextGeneration < UInt64.max else { return nil }
        nextGeneration += 1
        let identity = VoiceMirrorIdentity(
            sessionId: sessionId, generation: nextGeneration
        )
        snapshot.identity = identity
        snapshot.activeSpec = spec
        snapshot.activeChannelUri =
            (channelUri?.isEmpty == true) ? nil : channelUri
        snapshot.activeCallLabel = label
        snapshot.isSpatialChannel = isSpatial
        snapshot.isIdle = false
        snapshot.participantIds = participantIds
        snapshot.knownParticipantIds = participantIds
        snapshot.iceRetryTaskId = iceRetryTaskId
        snapshot.mirrorTaskIds = mirrorTaskIds
        return identity
    }

    /// Record rejoin intent (disconnect preserve path sets
    /// this BEFORE detaching, as the origin does).
    func setIntent(
        spatialJoinDesired: Bool, pendingParcel: String?,
        pendingMultiagent: String?
    ) {
        lock.lock()
        defer { lock.unlock() }
        snapshot.spatialJoinDesired = spatialJoinDesired
        snapshot.pendingParcelForRejoin = pendingParcel
        snapshot.pendingMultiagentForRejoin = pendingMultiagent
    }

    /// Core detach. Synchronous and effect-free: returns
    /// the detached identity plus effects for the caller.
    /// `expected` non-nil guards against stale disconnects
    /// detaching a newer session (defect 3). `callerTaskId`
    /// is the origin's currentJob: it is never cancelled.
    func detach(
        clearSpatialIntent: Bool,
        callerTaskId: UInt64?,
        mode: VoiceLeaveMode,
        expected: VoiceMirrorIdentity? = nil
    ) -> VoiceDetachOutcome {
        lock.lock()
        defer { lock.unlock() }
        if let expected, snapshot.identity != expected {
            return VoiceDetachOutcome(
                detached: nil, refusedStale: true,
                effects: [], snapshot: snapshot
            )
        }
        var effects: [VoiceDetachEffect] = []
        if clearSpatialIntent {
            snapshot.spatialJoinDesired = false
            snapshot.pendingParcelForRejoin = nil
            snapshot.pendingMultiagentForRejoin = nil
            snapshot.activeCallLabel = nil
        }
        if let retry = snapshot.iceRetryTaskId {
            effects.append(retry == callerTaskId
                ? .iceRetrySelfDetach(taskId: retry)
                : .cancelIceRetry(taskId: retry))
        }
        snapshot.iceRetryTaskId = nil
        let detached = snapshot.identity
        snapshot.identity = nil
        snapshot.activeSpec = nil
        snapshot.activeChannelUri = nil
        snapshot.isSpatialChannel = false
        snapshot.hasMicrophoneCapture = false
        snapshot.pttActive = false
        snapshot.microphoneMuted = pttEnabled ? true : openMicMuted
        snapshot.listenOnly = false
        snapshot.moderatorMuted = false
        snapshot.knownParticipantIds = []
        let mirrors = snapshot.mirrorTaskIds
        snapshot.mirrorTaskIds = []
        let toCancel = mirrors.filter { $0 != callerTaskId }
        if !toCancel.isEmpty {
            effects.append(.cancelMirrorTasks(taskIds: toCancel))
        }
        if let callerTaskId, mirrors.contains(callerTaskId) {
            effects.append(.mirrorCallerRetained(taskId: callerTaskId))
        }
        // Always idle/empty, session or not (defect 2).
        snapshot.isIdle = true
        snapshot.participantIds = []
        if let detached {
            awaitingLeave = detached
            effects.append(.leaveSession(
                detached, mode: mode == .none ? .awaited : mode
            ))
        }
        return VoiceDetachOutcome(
            detached: detached, refusedStale: false,
            effects: effects, snapshot: snapshot
        )
    }

    /// onDisconnected: detach NOW on the caller's thread;
    /// only leave() is async. preserveIntent keeps rejoin
    /// intent + label for auto-reconnect; otherwise intent
    /// and label clear. No session = no leave effect.
    func detachForDisconnect(
        preserveIntent: Bool,
        expected: VoiceMirrorIdentity? = nil
    ) -> VoiceDetachOutcome {
        detach(
            clearSpatialIntent: !preserveIntent,
            callerTaskId: nil, mode: .fireAndForget,
            expected: expected
        )
    }

    /// Explicit leave(): detach with the caller's task id
    /// (self-cancel guard), intent always cleared, caller
    /// awaits leave() then calls finishLeave.
    func beginLeave(callerTaskId: UInt64?) -> VoiceDetachOutcome {
        detach(
            clearSpatialIntent: true,
            callerTaskId: callerTaskId, mode: .awaited
        )
    }

    /// Post-leave re-assert, origin rule: only if still
    /// detached (no new session joined during the await)
    /// are idle/empty/label re-applied; a newer session is
    /// never clobbered. Returns true iff applied. Applies
    /// on failure too (defect 6); `.cancelled` still
    /// applies the reset but the caller must rethrow.
    @discardableResult
    func finishLeave(
        _ identity: VoiceMirrorIdentity,
        clearSpatialIntent: Bool,
        result: VoiceLeaveResult
    ) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        // Only the identity actually detached and awaiting
        // its leave() may finish it; a stale/foreign identity
        // must not re-assert idle over (or report success
        // against) state it never owned.
        guard awaitingLeave == identity else { return false }
        awaitingLeave = nil
        guard snapshot.identity == nil else { return false }
        snapshot.isIdle = true
        snapshot.participantIds = []
        if clearSpatialIntent { snapshot.activeCallLabel = nil }
        _ = result
        return true
    }
}
