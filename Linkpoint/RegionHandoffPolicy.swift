// Linkpoint for iOS — simulator region-handoff deduplication
// policy (CrossedRegion / TeleportFinish).
//
// Mirror cycle 735: Android 4fb2c978 fixed
// RegionHandoffCoordinator suppressing a genuine cross-back.
// iOS had no handoff coordinator at all (TeleportSession is
// presentation state only), so this is the decision contract
// in iOS parameters — one session owner in the single-window
// touch shell, pure value state, no transport or scene side
// effects here. Session 1502 host-wired the owner:
// TeleportStore holds the one per-session policy and exposes
// submit/complete/clear/record, resetting it at bind/logout
// and suppressing arrivals with no active session. Feeding
// it real EventQueue + UDP arrivals (cancelling the
// superseded attempt, single-use seedCapability handling)
// still waits on the linkpoint-base arrival surface; nothing
// here invents protocol behaviour.
//
// Contract (Android RegionHandoffCoordinator, post-4fb2c978):
// destinations are keyed by (ip, port, seedCapability) across
// both transports and both handoff kinds.
// - A duplicate matching the in-flight destination is
//   suppressed.
// - A duplicate matching the active destination is suppressed
//   only while no handoff is in flight.
// - Crossing back to the recorded active destination while a
//   handoff away from it is still in flight is genuine, not a
//   duplicate: the active record is stale until that handoff
//   completes, and the reliable CrossedRegion packet is acked
//   and deduped by sequence, so it is never redelivered.
//   Suppressing it would strand the session in the destination
//   it is being told to leave. It starts, cancelling the
//   superseded in-flight handoff.
// - Failed or cancelled handoffs clear only their own
//   in-flight slot, so a later retry can proceed; a stale
//   completion after reset never resurrects an active record.

import Foundation

/// Simulator destination identity for handoff deduplication.
struct RegionHandoffTarget: Equatable, Hashable {
    let ip: String
    let port: Int
    let seedCapability: String
}

/// Kind of simulator handoff. Recorded for the host; it does
/// not affect deduplication keying.
enum RegionHandoffKind: Equatable {
    case crossedRegion
    case teleportFinish
}

/// Transport that delivered the handoff notification. The same
/// destination arriving over the other transport is still a
/// duplicate; transport does not affect keying.
enum RegionHandoffTransport: Equatable {
    case eventQueue
    case udp
}

/// Why a duplicate handoff notification was suppressed.
enum RegionHandoffSuppressionReason: Equatable {
    case inFlight
    case alreadyActive
    /// Host-level suppression (session 1502): no session is
    /// bound, so a stale arrival after logout/bind must not
    /// start a handoff. The pure policy never emits this;
    /// TeleportStore's host entry does.
    case noActiveSession
}

/// Token identifying one started attempt, so its completion or
/// early clear can only ever touch its own in-flight slot.
struct RegionHandoffToken: Equatable {
    let target: RegionHandoffTarget
    let generation: Int
    let resetGeneration: Int
}

/// Decision for one submitted handoff notification.
enum RegionHandoffDecision: Equatable {
    /// Accepted. The host must cancel `cancelledPrior`'s
    /// attempt (if any) before starting this one, and report
    /// the outcome back through `complete`/`clearInFlight`
    /// with `token`.
    case started(token: RegionHandoffToken, cancelledPrior: RegionHandoffTarget?)
    /// Duplicate of the in-flight or already-active
    /// destination; the host must not touch scene state or
    /// the single-use seedCapability URL.
    case suppressed(reason: RegionHandoffSuppressionReason)
}

/// Pure deduplication/serialisation state for simulator
/// handoffs. One owner per session; not thread-safe by design
/// (the iOS shell serialises session events on one queue).
struct RegionHandoffPolicy {
    private(set) var activeDestination: RegionHandoffTarget?
    private(set) var inFlightDestination: RegionHandoffTarget?
    private var inFlightGeneration = 0
    private var resetGeneration = 0

    init() {}

    /// Records the currently entered simulator destination
    /// (e.g. after initial login).
    mutating func recordActiveDestination(_ target: RegionHandoffTarget) {
        activeDestination = target
    }

    /// Submits one handoff notification. Kind and transport
    /// are accepted so the host passes the full arrival, but
    /// keying is by destination alone.
    mutating func submit(
        target: RegionHandoffTarget,
        kind: RegionHandoffKind,
        transport: RegionHandoffTransport
    ) -> RegionHandoffDecision {
        _ = kind
        _ = transport
        if inFlightDestination == target {
            return .suppressed(reason: .inFlight)
        }
        // Only suppress as already-active when nothing else is
        // in flight. While a handoff to a different destination
        // is in flight, activeDestination still names the
        // origin we are leaving; a handoff back to it is a
        // genuine cross-back, not a duplicate.
        if activeDestination == target && inFlightDestination == nil {
            return .suppressed(reason: .alreadyActive)
        }
        let cancelledPrior = inFlightDestination
        inFlightGeneration += 1
        inFlightDestination = target
        let token = RegionHandoffToken(
            target: target,
            generation: inFlightGeneration,
            resetGeneration: resetGeneration
        )
        return .started(token: token, cancelledPrior: cancelledPrior)
    }

    /// Reports a started attempt's outcome. Success records
    /// the destination active unless a reset intervened; the
    /// in-flight slot clears only if it is still this
    /// attempt's generation.
    mutating func complete(token: RegionHandoffToken, succeeded: Bool) {
        if succeeded && token.resetGeneration == resetGeneration {
            activeDestination = token.target
        }
        if token.generation == inFlightGeneration {
            inFlightDestination = nil
        }
    }

    /// Clears this attempt's in-flight slot early (e.g. before
    /// scheduling a retry) if it is still the current
    /// generation. Never touches a newer attempt's slot.
    mutating func clearInFlight(token: RegionHandoffToken) {
        if token.generation == inFlightGeneration {
            inFlightDestination = nil
        }
    }

    /// Clears all state on disconnect/logout. Returns the
    /// in-flight destination the host must cancel, if any.
    /// Stale tokens from before the reset can neither record
    /// an active destination nor clear a newer slot.
    @discardableResult
    mutating func reset() -> RegionHandoffTarget? {
        let cancelled = inFlightDestination
        activeDestination = nil
        inFlightDestination = nil
        inFlightGeneration += 1
        resetGeneration += 1
        return cancelled
    }
}
