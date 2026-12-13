// Linkpoint for iOS — disconnect ordering, kick handling, and
// reconnect-attempt cancellation (mirror cycle 507).
// Swift translation of Android PR #380 (merge b90f15c1, feature
// 0255b38f, 8 files +678/-93, read exactly via PAT route).
// Credited: cycle-426 BackgroundSessionPolicy (45 s/500 ms
// resolveOutcome, retained login) + BackgroundGraceReconnect
// (finite background task, RAM-only context). Gaps: kick
// ordering/stops-reconnect, timeout cleanup action, local-secret
// gate, retained remember (426 hardcodes remember=true),
// explicit notification clearing, refcounted reasons.
// iOS: Swift/SwiftUI, Filament Metal, iosArm64/iosSimulatorArm64,
// touch, single-window, safe areas, strict lifecycle. No FGS /
// wake lock / ongoing notification: stop = end finite background
// task + clear local-notification fields. Pure value types.
// UNVERIFIED-ON-APPLE: no Xcode here, Appetize owed.
import Foundation

enum DisconnectOrderingPolicy {
    static let attemptTimeoutMs: Int64 = 45_000
    static let attemptPollMs: Int64 = 500
    static let defaultKickReason = "You were disconnected by the simulator"
    static let defaultStatusText = "Connected"
    static let reconnectingStatusText = "Reconnecting…"
    static let minTouchTargetPt: Double = 44

    enum SessionEvent: Equatable {
        case kickNotice(reason: String, kicked: Bool)
        case teardown(preserveVoiceIntent: Bool)
        case disconnectedState
    }

    /// Kick notice strictly BEFORE teardown/DISCONNECTED;
    /// blank reason -> exact Android default; voice preserved.
    static func kickEventSequence(reason: String) -> [SessionEvent] {
        let trimmed = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolved = trimmed.isEmpty ? defaultKickReason : reason
        return [
            .kickNotice(reason: resolved, kicked: true),
            .teardown(preserveVoiceIntent: true),
            .disconnectedState,
        ]
    }

    struct KickDecision: Equatable {
        let cancelAutoReconnect: Bool
        let stopBackgroundSession: Bool
        let clearNotificationFields: Bool
    }

    /// Exactly-once kick gate per generation, order-independent
    /// (notice-first or state-first, same outcome, stop once).
    /// Android tryEmit can drop the notice on a full buffer —
    /// not copied: shell must deliver/queue before DISCONNECTED.
    struct KickGate: Equatable {
        private(set) var generation: Int = 0
        private(set) var kickHandledGeneration: Int = -1
        private(set) var userWantsConnected: Bool = false
        private(set) var lastDisconnectWasKick: Bool = false
        private(set) var stopServiceCount: Int = 0

        mutating func beginConnection() -> Int {
            generation += 1
            userWantsConnected = true
            lastDisconnectWasKick = false
            return generation
        }

        mutating func handleKick(generation gen: Int) -> KickDecision? {
            guard gen == generation, kickHandledGeneration != gen else { return nil }
            kickHandledGeneration = gen
            lastDisconnectWasKick = true
            userWantsConnected = false
            stopServiceCount += 1
            return KickDecision(cancelAutoReconnect: true,
                                stopBackgroundSession: true,
                                clearNotificationFields: true)
        }

        func mayAutoReconnect() -> Bool {
            userWantsConnected && !lastDisconnectWasKick
        }
    }

    enum AttemptOutcome: Equatable {
        case connected
        case abortNeedsMfa(stopBackgroundSession: Bool)
        case retryFailedCleanly
        case retryAfterTimeoutCleanup
        case keepWaiting
    }

    /// One poll tick, Android order exact: connected, MFA abort,
    /// failed-cleanly (only disconnected), timeout/user-revoked
    /// cleanup. Negative elapsed clamped; monotonic elapsed
    /// (Android waited += poll overshoot not copied).
    static func attemptTick(
        elapsedMs: Int64, timeoutMs: Int64 = attemptTimeoutMs,
        isConnected: Bool, needsMfa: Bool, loginFailed: Bool,
        isDisconnected: Bool, userWantsConnected: Bool
    ) -> AttemptOutcome {
        if isConnected { return .connected }
        if needsMfa { return .abortNeedsMfa(stopBackgroundSession: true) }
        if loginFailed && isDisconnected { return .retryFailedCleanly }
        if !userWantsConnected || max(0, elapsedMs) >= max(0, timeoutMs) {
            return .retryAfterTimeoutCleanup
        }
        return .keepWaiting
    }

    /// Generation-guarded cleanup: cancel stalled login task +
    /// session connection, reset login UI idle. Android cancels
    /// loginJob unconditionally (newer-attempt race not copied).
    struct TimeoutCleanup: Equatable {
        let generation: Int
        let cancelLoginTask: Bool
        let cancelSessionConnection: Bool
        let resetLoginUiToIdle: Bool
    }

    static func timeoutCleanup(attemptGeneration: Int,
                               currentGeneration: Int) -> TimeoutCleanup? {
        guard attemptGeneration == currentGeneration else { return nil }
        return TimeoutCleanup(generation: attemptGeneration,
                              cancelLoginTask: true,
                              cancelSessionConnection: true,
                              resetLoginUiToIdle: true)
    }

    /// Exact Android gate: no grid / blank name never; secret
    /// suffices anywhere; local secret only on the local grid.
    static func canAutoReconnectCredentials(
        hasGrid: Bool, name: String, secret: String,
        isLocalGrid: Bool, hasLocalSecret: Bool
    ) -> Bool {
        if !hasGrid { return false }
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return false }
        if !secret.isEmpty { return true }
        return isLocalGrid && hasLocalSecret
    }

    /// Retained remember: recorded at login, reused (never
    /// hardcoded true), cleared on logout / account switch.
    struct RetainedRemember: Equatable {
        private(set) var remember: Bool = false
        mutating func recordLogin(remember: Bool) { self.remember = remember }
        mutating func clearForLogoutOrAccountSwitch() { remember = false }
        var reconnectRemember: Bool { remember }
    }

    /// Tri-state fields: omit preserves, explicit clear resets
    /// status to default / others to nil, supplied blank clears
    /// those three, clear wins over value. Grid/region: blank
    /// preserves (no clear flag on Android; asymmetry pinned).
    struct NotificationFields: Equatable {
        var statusText: String = DisconnectOrderingPolicy.defaultStatusText
        var nowPlaying: String?
        var voiceCallLabel: String?
        var gridName: String?
        var regionName: String?

        mutating func update(
            statusText: String? = nil, clearStatusText: Bool = false,
            nowPlaying: String? = nil, clearNowPlaying: Bool = false,
            voiceCallLabel: String? = nil, clearVoiceCallLabel: Bool = false,
            gridName: String? = nil, regionName: String? = nil
        ) {
            if clearStatusText {
                self.statusText = DisconnectOrderingPolicy.defaultStatusText
            } else if let statusText {
                self.statusText = Self.nonBlank(statusText)
                    ?? DisconnectOrderingPolicy.defaultStatusText
            }
            if clearNowPlaying {
                self.nowPlaying = nil
            } else if let nowPlaying {
                self.nowPlaying = Self.nonBlank(nowPlaying)
            }
            if clearVoiceCallLabel {
                self.voiceCallLabel = nil
            } else if let voiceCallLabel {
                self.voiceCallLabel = Self.nonBlank(voiceCallLabel)
            }
            if let gridName, let v = Self.nonBlank(gridName) { self.gridName = v }
            if let regionName, let v = Self.nonBlank(regionName) { self.regionName = v }
        }

        /// Single consolidated sync; nil override clears stale
        /// "Reconnecting…" / now-playing / voice label.
        mutating func sync(statusOverride: String?, nowPlaying: String?,
                           voiceCallLabel: String?) {
            update(statusText: statusOverride,
                   clearStatusText: statusOverride == nil,
                   nowPlaying: nowPlaying,
                   clearNowPlaying: nowPlaying == nil,
                   voiceCallLabel: voiceCallLabel,
                   clearVoiceCallLabel: voiceCallLabel == nil)
        }

        private static func nonBlank(_ value: String) -> String? {
            value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : value
        }
    }

    /// Refcounted background-task reasons: overlapping same-
    /// reason acquires, release floors at zero, blank ->
    /// "handshake"; release returns true when last reason goes.
    struct RefcountedReasons: Equatable {
        private(set) var counts: [String: Int] = [:]
        var activeReasons: Set<String> { Set(counts.keys) }
        var isHeld: Bool { !counts.isEmpty }

        private static func clean(_ reason: String) -> String {
            let t = reason.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty ? "handshake" : t
        }

        mutating func acquire(reason: String) {
            counts[Self.clean(reason), default: 0] += 1
        }

        @discardableResult
        mutating func release(reason: String) -> Bool {
            let key = Self.clean(reason)
            let count = counts[key] ?? 0
            if count <= 1 {
                counts.removeValue(forKey: key)
            } else {
                counts[key] = count - 1
            }
            return counts.isEmpty
        }
    }
}
