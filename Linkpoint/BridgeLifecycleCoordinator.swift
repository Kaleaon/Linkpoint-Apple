// BridgeLifecycleCoordinator.swift — pure-Swift lifecycle coordinator
// for SessionBridge.scenePhaseChanged(_:).
//
// Tracks iOS background entry timestamps and decides on foreground
// return whether to refresh live session mirrors or transition a dead
// session cleanly back to `.idle` with a plain-language disconnect
// notice. Declares no UIBackgroundModes and starts no background
// networking (per LinkpointApp.swift's milestone contract).

import Foundation

/// Pure-Swift coordinator for `SessionBridge.scenePhaseChanged(_:)`.
struct BridgeLifecycleCoordinator: Equatable {
    /// Snapshot of the bridge's live session health at foreground return.
    struct SessionHealthSnapshot: Equatable {
        /// True when `SessionBridge.state` is `.connected(...)`.
        let isConnectedState: Bool
        /// True when `SessionBridge.session` is non-nil.
        let hasLiveSession: Bool
        /// True when the live session still reports active region or
        /// capability state (i.e. has not been torn down).
        let hasActiveSessionSignals: Bool
    }

    /// Reconciliation decision returned on `.active` foregrounding.
    enum ReconciliationAction: Equatable {
        /// Not connected; nothing to reconcile.
        case noAction
        /// Session appears live; refresh active shell mirrors.
        case refreshMirrors
        /// Session died or expired while suspended; transition to
        /// `.idle` and surface `notice` on the login screen.
        case transitionToIdle(notice: String)
    }

    /// Default background suspension duration (seconds) after which a
    /// session with no active region/capability signals is treated as
    /// expired on foreground return.
    static let defaultStaleBackgroundThreshold: TimeInterval = 180

    static let droppedSessionNotice =
        "Your session ended while Linkpoint was in the background. Please sign in again."
    static let expiredSessionNotice =
        "Your session expired after being suspended in the background. Please sign in again."

    let staleBackgroundThreshold: TimeInterval
    private(set) var lastBackgroundedAt: Date?
    private(set) var lastForegroundedAt: Date?

    init(staleBackgroundThreshold: TimeInterval = BridgeLifecycleCoordinator.defaultStaleBackgroundThreshold) {
        self.staleBackgroundThreshold = max(0, staleBackgroundThreshold)
    }

    /// Records when the app entered `.background`.
    mutating func recordBackground(at date: Date = Date()) {
        lastBackgroundedAt = date
    }

    /// Reconciles live session state when the app returns to `.active`.
    mutating func reconcileForeground(
        health: SessionHealthSnapshot,
        now: Date = Date()
    ) -> ReconciliationAction {
        lastForegroundedAt = now
        let elapsed = lastBackgroundedAt.map { max(0, now.timeIntervalSince($0)) }
        lastBackgroundedAt = nil

        guard health.isConnectedState else {
            return .noAction
        }
        guard health.hasLiveSession else {
            return .transitionToIdle(notice: Self.droppedSessionNotice)
        }
        if let elapsed,
           elapsed >= staleBackgroundThreshold,
           !health.hasActiveSessionSignals {
            return .transitionToIdle(notice: Self.expiredSessionNotice)
        }
        return .refreshMirrors
    }

    /// Clears recorded timestamps when a session ends or resets.
    mutating func reset() {
        lastBackgroundedAt = nil
        lastForegroundedAt = nil
    }
}
