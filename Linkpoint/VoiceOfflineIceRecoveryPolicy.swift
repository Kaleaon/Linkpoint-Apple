import Foundation

/// Mirror cycle 768 (iOS): Android a56dea42 "Fix VoiceController
/// offline ICE recovery and ViewerSession capability publish
/// races" (merged in 9a2572b6..d413aeb6). The voice contract:
/// (1) parking offline recovery now reports success and
/// re-checks connectivity inside the lock at the park instant —
/// a park that fails because connectivity returned must fall
/// through to immediate recovery, never strand the spec, while
/// a park that fails on a stale generation/session aborts;
/// (2) ICE failure is decided synchronously inside session
/// teardown, before the FAILED state transition and event emit,
/// exactly once for the current session — the event collector
/// no longer re-handles IceConnectionFailed, so there is no
/// double emit and no race with state observers.
/// iOS gap at 6370ba86: no offline-recovery park at all
/// (offlineRecovery/pendingOffline/onIceFailed absent;
/// VoiceParityPolicy/IceRestartReconnectPolicy cover ICE-server
/// retry and ICE-restart renegotiation, credited not copied).
/// This policy pins the park/ICE-failure decisions only; it
/// invents no protocol call, attempt cap value, or string.
/// iOS parameters: pure policy for the single-window touch
/// shell — the host (NWPathMonitor + scenePhase, one voice
/// sheet/banner) re-reads connectivity synchronously inside
/// its own lock/actor at the park instant, never a value cached
/// at failure time; there is no foreground service, and
/// continuity state surfaces in that one sheet. No macOS
/// window/menu state. UNVERIFIED-ON-APPLE.
enum VoiceOfflineIceRecoveryPolicy {
    /// Outcome of trying to park a recovery spec until
    /// connectivity returns (Android parkPendingOfflineRecovery
    /// returning Bool, callers branching on it).
    enum ParkDecision: Equatable {
        /// Still offline, generation and required session
        /// current: store the pending spec, mark continuity
        /// active, wait for the connectivity-return handover.
        case parked
        /// Connectivity already returned at the park instant:
        /// do not park, proceed to immediate recovery/join
        /// instead of dropping the spec.
        case proceedImmediately
        /// Generation moved or the required session is no
        /// longer current: abort, touch nothing.
        case abortStale
    }

    /// What the synchronous ICE-failure handler should do.
    enum IceFailureAction: Equatable {
        /// Not the current session: no emit, no recovery.
        case ignoreStaleSession
        /// Current session but stale generation: emit the
        /// failure once, start no recovery.
        case emitOnly
        /// Offline: park the spec for connectivity return.
        /// Checked before the attempt budget, so an exhausted
        /// budget still parks while offline (Android order).
        case parkOffline
        /// Online with budget left and no retry already
        /// triggered: launch recovery at nextAttempt;
        /// immediateTurnRetry is Android's first-attempt TURN
        /// shortcut (attempt 0, started without cached ICE
        /// servers, cached servers now available). The retry
        /// budget is not reset on first-attempt success.
        case launchRecovery(nextAttempt: Int, immediateTurnRetry: Bool)
        /// A retry was already triggered for this failure:
        /// do nothing further (Android retryTriggered CAS).
        case alreadyRetrying
        /// Online with the attempt budget exhausted: clear any
        /// pending offline recovery and end continuity.
        case terminateContinuity
    }

    /// Full ICE-failure decision: whether to emit
    /// IceConnectionFailed (current session only, exactly
    /// once, from the synchronous handler) plus the action.
    struct IceFailureDecision: Equatable {
        var shouldEmitIceFailed: Bool
        var action: IceFailureAction
    }

    /// Android park guard, evaluated at the park instant:
    /// stale generation or mismatched required session aborts;
    /// online proceeds immediately; only still-offline parks.
    /// `requiredSessionMatches` is true when the caller has no
    /// required session (Android `requiredSession == null`).
    static func parkDecision(
        generationCurrent: Bool,
        requiredSessionMatches: Bool,
        isOnlineAtParkInstant: Bool
    ) -> ParkDecision {
        guard generationCurrent, requiredSessionMatches else {
            return .abortStale
        }
        return isOnlineAtParkInstant ? .proceedImmediately : .parked
    }

    /// Android onIceFailed order: stale session ignored
    /// entirely; current session emits once; recovery only
    /// when the generation is still current; offline parks
    /// before any budget check; online launches the next
    /// attempt while budget remains (once — an already
    /// triggered retry is left alone); exhausted budget
    /// terminates continuity. `maxAttempts` is supplied by
    /// the host from the Android cap at wiring time; no cap
    /// value is pinned here.
    static func iceFailureDecision(
        isCurrentSession: Bool,
        generationCurrent: Bool,
        isOnlineAtParkInstant: Bool,
        currentAttempt: Int,
        maxAttempts: Int,
        retryAlreadyTriggered: Bool,
        startedWithCachedIceServers: Bool,
        hasCachedIceServers: Bool
    ) -> IceFailureDecision {
        guard isCurrentSession else {
            return IceFailureDecision(
                shouldEmitIceFailed: false,
                action: .ignoreStaleSession
            )
        }
        guard generationCurrent else {
            return IceFailureDecision(
                shouldEmitIceFailed: true,
                action: .emitOnly
            )
        }
        if !isOnlineAtParkInstant {
            return IceFailureDecision(
                shouldEmitIceFailed: true,
                action: .parkOffline
            )
        }
        if currentAttempt < maxAttempts {
            if retryAlreadyTriggered {
                return IceFailureDecision(
                    shouldEmitIceFailed: true,
                    action: .alreadyRetrying
                )
            }
            return IceFailureDecision(
                shouldEmitIceFailed: true,
                action: .launchRecovery(
                    nextAttempt: currentAttempt + 1,
                    immediateTurnRetry: currentAttempt == 0
                        && !startedWithCachedIceServers
                        && hasCachedIceServers
                )
            )
        }
        return IceFailureDecision(
            shouldEmitIceFailed: true,
            action: .terminateContinuity
        )
    }

    /// The session-event collector must not re-handle
    /// IceConnectionFailed — the synchronous handler above
    /// owns it (Android collector now skips that event) — and
    /// forwards nothing from a stale session. Every other
    /// event from the current session forwards as before.
    static func shouldForwardCollectedEvent(
        isCurrentSession: Bool,
        isIceConnectionFailed: Bool
    ) -> Bool {
        isCurrentSession && !isIceConnectionFailed
    }
}
