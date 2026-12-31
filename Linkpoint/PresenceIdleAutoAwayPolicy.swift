// Linkpoint for iOS — pure-Swift presence sync, Busy DND, offer auto-decline,
// and idle auto-away policies.
//
// Keeps simulator animation transitions, Busy DND save-and-restore semantics,
// Busy offer auto-decline filtering across all five PendingOffer kinds, and
// configurable idle auto-away (Firestorm AFKTimeout parity) pure and testable
// in SwiftPM (`LinkpointCore`) without depending on UIKit or `linkpoint_base`.

import Foundation

/// Configurable idle auto-away timeout presets (Firestorm `AFKTimeout` parity,
/// default 300 seconds = 5 minutes).
enum PresenceAutoAwayTimeoutPreset: Int, CaseIterable, Codable, Equatable, Identifiable {
    case off = 0
    case oneMinute = 60
    case fiveMinutes = 300
    case tenMinutes = 600
    case fifteenMinutes = 900

    var id: Int { rawValue }

    /// Closest valid preset for a persisted timeout value (negative -> `.off`).
    static func nearest(to seconds: Int) -> PresenceAutoAwayTimeoutPreset {
        if seconds <= 0 { return .off }
        if let exact = allCases.first(where: { $0.rawValue == seconds }) {
            return exact
        }
        return allCases.min(by: { abs($0.rawValue - seconds) < abs($1.rawValue - seconds) }) ?? .fiveMinutes
    }
}

/// Pure transition helper computing which built-in simulator animation UUID to
/// stop and which to start when resident presence status changes.
enum PresenceAnimationTransition {
    struct Step: Equatable {
        let stopAnimId: UUID?
        let startAnimId: UUID?
        let nextActiveAnimId: UUID?
    }

    private static func targetAnimationId(for status: PresenceStatus) -> UUID? {
        switch status {
        case .online: return nil
        case .away: return PresenceStatus.awayAnimId
        case .busy: return PresenceStatus.busyAnimId
        }
    }

    static func transition(
        activeAnimId: UUID?,
        to nextStatus: PresenceStatus
    ) -> Step {
        let target = targetAnimationId(for: nextStatus)
        if activeAnimId == target {
            return Step(stopAnimId: nil, startAnimId: nil, nextActiveAnimId: activeAnimId)
        }
        return Step(
            stopAnimId: activeAnimId,
            startAnimId: target,
            nextActiveAnimId: target
        )
    }
}

/// Pure state machine coupling `.busy` presence with Do Not Disturb while
/// preserving the resident's prior manual DND preference.
enum PresenceBusyDndPolicy {
    struct State: Equatable {
        /// Saved manual DND value captured when entering `.busy` from a
        /// non-`.busy` status; `nil` when not currently in Busy mode.
        var priorManualDoNotDisturb: Bool?
    }

    struct TransitionResult: Equatable {
        /// Updated DND value to apply if non-nil, or `nil` when unchanged.
        let nextDoNotDisturb: Bool?
    }

    /// Evaluates a presence status transition and returns the DND value to
    /// apply (if any).
    static func handleStatusChange(
        from previousStatus: PresenceStatus,
        to nextStatus: PresenceStatus,
        currentDoNotDisturb: Bool,
        state: inout State
    ) -> TransitionResult {
        if nextStatus == .busy {
            if previousStatus != .busy || state.priorManualDoNotDisturb == nil {
                state.priorManualDoNotDisturb = currentDoNotDisturb
            }
            return TransitionResult(nextDoNotDisturb: true)
        }

        if previousStatus == .busy, let prior = state.priorManualDoNotDisturb {
            state.priorManualDoNotDisturb = nil
            return TransitionResult(nextDoNotDisturb: prior)
        }

        state.priorManualDoNotDisturb = nil
        return TransitionResult(nextDoNotDisturb: nil)
    }

    /// Records a manual DND toggle by the user. If toggled while `.busy`,
    /// updates the saved preference so leaving `.busy` preserves the user's
    /// explicit choice instead of reverting it.
    static func handleManualDoNotDisturbChange(
        enabled: Bool,
        currentStatus: PresenceStatus,
        state: inout State
    ) {
        if currentStatus == .busy {
            state.priorManualDoNotDisturb = enabled
        } else {
            state.priorManualDoNotDisturb = nil
        }
    }
}

/// All five `PendingOffer` kinds supported by Busy auto-decline filtering.
enum PresenceOfferKind: CaseIterable, Equatable {
    case lure
    case teleportRequest
    case friend
    case inventory
    case groupInvite
}

/// Pure Busy offer auto-decline policy covering all five `PendingOffer` kinds
/// while suppressing auto-decline on historical offline offers.
enum PresenceOfferAutoDeclinePolicy {
    static func shouldAutoDeclineOffer(
        kind: PresenceOfferKind,
        config: PresenceConfig,
        isHistoricalOffline: Bool = false
    ) -> Bool {
        guard !isHistoricalOffline, config.status == .busy else {
            return false
        }
        switch kind {
        case .lure, .teleportRequest:
            return config.busyAutoDeclineTp
        case .inventory:
            return config.busyAutoDeclineInventory
        case .friend:
            return config.busyAutoDeclineFriend
        case .groupInvite:
            return config.busyAutoDeclineGroupInvite
        }
    }
}

/// Pure idle and background auto-away policy: tracks foreground interaction
/// timestamps, optionally transitions `.online` -> `.away` on backgrounding
/// when enabled, transitions `.online` -> `.away` after the configured
/// foreground inactivity timeout, and restores `.online` on foreground return
/// or next interaction only when Away was set automatically (never overwriting
/// manual Away or Busy).
enum PresenceIdleAutoAwayPolicy {
    struct State: Equatable {
        var isConnected: Bool = false
        var isForegroundActive: Bool = true
        var lastInteractionMs: Int64 = 0
        var isAutoAwayActive: Bool = false
        var isBackgroundAutoAwayActive: Bool = false
    }

    enum Action: Equatable {
        case none
        case setAutoAway
        case restoreOnline
    }

    static func recordSessionConnected(nowMs: Int64, state: inout State) {
        state.isConnected = true
        state.lastInteractionMs = nowMs
        state.isAutoAwayActive = false
        state.isBackgroundAutoAwayActive = false
    }

    static func recordSessionDisconnected(state: inout State) {
        state.isConnected = false
        state.isAutoAwayActive = false
        state.isBackgroundAutoAwayActive = false
    }

    @discardableResult
    static func recordScenePhase(
        isForegroundActive: Bool,
        autoAwayOnBackground: Bool = false,
        currentStatus: PresenceStatus = .online,
        nowMs: Int64,
        state: inout State
    ) -> Action {
        state.isForegroundActive = isForegroundActive
        if isForegroundActive {
            state.lastInteractionMs = nowMs
            guard state.isAutoAwayActive else {
                return .none
            }
            state.isAutoAwayActive = false
            state.isBackgroundAutoAwayActive = false
            return currentStatus == .away ? .restoreOnline : .none
        }

        guard state.isConnected, autoAwayOnBackground else {
            return .none
        }
        if currentStatus == .away && state.isAutoAwayActive {
            state.isBackgroundAutoAwayActive = true
            return .none
        }
        guard currentStatus == .online else {
            return .none
        }
        state.isAutoAwayActive = true
        state.isBackgroundAutoAwayActive = true
        return .setAutoAway
    }

    static func recordManualStatusChange(
        _ status: PresenceStatus,
        nowMs: Int64,
        state: inout State
    ) {
        _ = status
        state.isAutoAwayActive = false
        state.isBackgroundAutoAwayActive = false
        state.lastInteractionMs = nowMs
    }

    static func recordUserInteraction(
        currentStatus: PresenceStatus,
        nowMs: Int64,
        state: inout State
    ) -> Action {
        state.lastInteractionMs = nowMs
        guard state.isAutoAwayActive else {
            return .none
        }
        if !state.isForegroundActive && state.isBackgroundAutoAwayActive {
            return .none
        }
        state.isAutoAwayActive = false
        state.isBackgroundAutoAwayActive = false
        guard currentStatus == .away else {
            return .none
        }
        return .restoreOnline
    }

    static func evaluateTimeout(
        currentStatus: PresenceStatus,
        timeoutSeconds: Int,
        nowMs: Int64,
        state: inout State
    ) -> Action {
        guard state.isConnected,
              state.isForegroundActive,
              timeoutSeconds > 0,
              currentStatus == .online,
              !state.isAutoAwayActive
        else {
            return .none
        }
        let timeoutMs = Int64(timeoutSeconds) * 1_000
        let elapsedMs = nowMs - state.lastInteractionMs
        guard elapsedMs >= timeoutMs else {
            return .none
        }
        state.isAutoAwayActive = true
        return .setAutoAway
    }

    static func remainingMilliseconds(
        currentStatus: PresenceStatus,
        timeoutSeconds: Int,
        nowMs: Int64,
        state: State
    ) -> Int64? {
        guard state.isConnected,
              state.isForegroundActive,
              timeoutSeconds > 0,
              currentStatus == .online,
              !state.isAutoAwayActive
        else {
            return nil
        }
        let timeoutMs = Int64(timeoutSeconds) * 1_000
        let elapsedMs = max(0, nowMs - state.lastInteractionMs)
        return max(0, timeoutMs - elapsedMs)
    }
}
