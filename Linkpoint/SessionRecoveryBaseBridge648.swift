// Mirror cycle 648 (iOS): base recoveryState -> c646 banner feed.
//
// linkpoint-base PR #33 exposes `ViewerSession.recoveryState`
// (StateFlow<SessionRecoveryState>: phase IDLE / DETECTING /
// RECONNECTING / RECOVERED / FAILED, attempts, maxRetries,
// isOnline, message, canRetry) and `retryRecovery()`. The c646
// banner controller already had the `apply(...)` seam for it;
// this file is the pure mapping half of the bridge. It has no
// linkpoint_base import: SessionBridge probes the session
// dynamically (confirmed cycle 649: the pinned base in
// linkpoint-base.rev, ecf69357, predates PR #33 — its
// ViewerSession has no recoveryState/retryRecovery, so the
// probe no-ops and the shell feed drives until the pin moves
// past PR #33; base head 4fa5741c exposes the exact contract
// mapped below) and hands plain
// snapshots here, so nothing is fabricated when the base surface
// is absent — no snapshot, no banner change, and the shell
// auto-relogin feed keeps driving exactly as in c646.
//
// Mapping rules (no invented state):
// - Unknown phase names are ignored, never guessed.
// - IDLE only clears a banner the base feed itself raised.
// - RECOVERED is only forwarded after a base detecting /
//   reconnecting / failed phase, so a replayed or stray
//   recovered value never announces a recovery that the user
//   did not see in flight.
// - Exact duplicate snapshots are dropped (StateFlow replay).
// - Negative attempt counts clamp to zero, matching c646.
//
// UNVERIFIED-ON-APPLE: no Xcode on this VM.

import Foundation

enum SessionRecoveryBaseBridge648 {
    /// Plain snapshot of one base `SessionRecoveryState`
    /// emission, extracted dynamically by SessionBridge.
    struct Snapshot: Equatable {
        let phaseName: String
        let attempts: Int
        let maxRetries: Int
        let isOnline: Bool
        let canRetry: Bool

        init(
            phaseName: String, attempts: Int, maxRetries: Int,
            isOnline: Bool, canRetry: Bool
        ) {
            self.phaseName = phaseName
            self.attempts = attempts
            self.maxRetries = maxRetries
            self.isOnline = isOnline
            self.canRetry = canRetry
        }
    }

    enum Decision: Equatable {
        /// Not a state the shell may present; leave banner as is.
        case ignore
        /// Base returned to IDLE after raising the banner.
        case clear
        /// Drive the c646 controller's `apply(...)` seam.
        case apply(
            phase: SessionRecoveryPolicy645.Phase, attempt: Int,
            maxRetries: Int, baseCanRetry: Bool
        )
    }

    /// Normalizes a Kotlin enum name (`RECONNECTING`, possibly
    /// qualified) to the shell phase; `nil` for IDLE/unknown,
    /// distinguished by `isIdleName`.
    static func phase(forName name: String) -> SessionRecoveryPolicy645.Phase? {
        switch normalized(name) {
        case "detecting": return .detecting
        case "reconnecting": return .reconnecting
        case "recovered": return .recovered
        case "failed": return .failed
        default: return nil
        }
    }

    static func isIdleName(_ name: String) -> Bool {
        normalized(name) == "idle"
    }

    private static func normalized(_ name: String) -> String {
        let tail = name.split(separator: ".").last.map(String.init) ?? name
        return tail.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
    }
}

/// Stateful mapper: one per banner controller. Tracks what the
/// base feed last raised so IDLE/RECOVERED gating and duplicate
/// suppression above can be decided without inventing state.
struct SessionRecoveryBaseMapper648 {
    private var lastSnapshot: SessionRecoveryBaseBridge648.Snapshot?
    private var lastRaisedPhase: SessionRecoveryPolicy645.Phase?

    /// True while the banner is showing a base-raised phase;
    /// the shell auto-relogin feed defers to base meanwhile.
    var baseFeedActive: Bool { lastRaisedPhase != nil }

    mutating func decide(
        _ snapshot: SessionRecoveryBaseBridge648.Snapshot
    ) -> SessionRecoveryBaseBridge648.Decision {
        if snapshot == lastSnapshot { return .ignore }
        lastSnapshot = snapshot
        if SessionRecoveryBaseBridge648.isIdleName(snapshot.phaseName) {
            guard lastRaisedPhase != nil else { return .ignore }
            lastRaisedPhase = nil
            return .clear
        }
        guard let phase = SessionRecoveryBaseBridge648.phase(
            forName: snapshot.phaseName
        ) else { return .ignore }
        if phase == .recovered, lastRaisedPhase == nil {
            return .ignore
        }
        lastRaisedPhase = phase == .recovered ? nil : phase
        return .apply(
            phase: phase, attempt: max(snapshot.attempts, 0),
            maxRetries: max(snapshot.maxRetries, 0),
            baseCanRetry: snapshot.canRetry
        )
    }

    mutating func reset() {
        lastSnapshot = nil
        lastRaisedPhase = nil
    }
}
