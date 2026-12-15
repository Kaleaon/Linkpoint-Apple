// Linkpoint for iOS — offline-IM presence ordering policy
// (mirror cycle 601).
//
// Android bb0fb41bab144d121a49981a892f5f262bb29df3
// "fix(core-test): set Busy after connect in OfflineImTest"
// (parent eddd26e6, 1 test file +11/-2; range eddd26e6..bb0fb41b
// is that single commit). The test pins production behaviour:
// connect() resets presence to ONLINE (resetPresenceState), so
// Busy configured before connect never takes effect; Busy must
// be re-applied after connect, and historical offline IMs/lures
// routed while Busy must not trigger BUSY_AUTO_RESPONSE or
// DENY_LURE, while a live IM while Busy still auto-replies.
// Fallback PR #776 not needed. No Xcode here —
// UNVERIFIED-ON-APPLE (G-601-2).
//
// Credited prior iOS surface: PresenceViews/PresenceTests
// (status config, messages, 10-minute throttle, busy-auto-
// decline flag) and PresenceWidgetPolicy (cycle 518). Gap
// mirrored here: connect-reset ordering, explicit post-connect
// reapply, and historical-vs-live auto-action suppression —
// none existed on iOS (no resetPresence surface at a13c99dc).
//
// iOS parameters (translation, never Android/macOS copy):
// single-window touch shell — a pending reapply is surfaced as
// an in-app banner with a 44pt target, not a desktop prompt;
// scenePhase background/foreground never resets presence (only
// connect/reconnect does, per Android semantics); iOS strict
// lifecycle means disconnect clears effective presence to
// Online while the saved preference is retained for reapply.
// Pure value types; live wiring is catch-up G-601-1.
//
// Defects not copied: Android silently drops a pre-connect Busy
// config — here it is retained as pending and surfaced for
// explicit reapply, never silently lost and never auto-applied
// (auto-apply would defeat the reset contract). Suppression
// keys off historical origin, not fetch timing; unknown origin
// fails closed (deliver only, no auto-reply/auto-decline).

import Foundation

enum OfflinePresenceOrderingPolicy {
    enum Status: String, Equatable, CaseIterable {
        case online, away, busy
    }

    enum Phase: Equatable {
        case disconnected, connecting, connected
    }

    struct Config: Equatable {
        var status: Status = .online
        var awayMessage =
            "I am currently away from my device and will reply "
                + "when I return."
        var busyMessage =
            "I am in Busy mode right now and cannot respond "
                + "to messages."
        var busyAutoDeclineTp = true

        func autoReplyText() -> String? {
            let raw: String
            switch status {
            case .online: return nil
            case .away: raw = awayMessage
            case .busy: raw = busyMessage
            }
            let text = raw.trimmingCharacters(
                in: .whitespacesAndNewlines
            )
            // Blank falls back to the credited default
            // (PresenceConfig.activeAutoReplyText).
            if !text.isEmpty { return text }
            return status == .busy
                ? Config().busyMessage : Config().awayMessage
        }
    }

    struct State: Equatable {
        var phase: Phase = .disconnected
        /// Effective presence; connect() resets this to Online.
        var effective = Config()
        /// Saved preference awaiting explicit post-connect
        /// reapply; retained across disconnect, never dropped.
        var pendingReapply: Config?

        var needsReapplyBanner: Bool {
            phase == .connected && pendingReapply != nil
                && pendingReapply?.status != .online
        }
    }

    enum ApplyOutcome: Equatable {
        case applied
        case deferredUntilAfterConnect
    }

    /// Configuring presence before connect does not take
    /// effect (Android reset semantics); it is retained as
    /// pending instead of silently dropped.
    static func apply(
        _ config: Config,
        to state: inout State
    ) -> ApplyOutcome {
        guard state.phase == .connected else {
            state.pendingReapply = config
            return .deferredUntilAfterConnect
        }
        state.effective = config
        state.pendingReapply = nil
        return .applied
    }

    /// connect() resets effective presence to Online. Any
    /// saved non-Online preference stays pending until the
    /// shell explicitly reapplies it after connect.
    static func connect(_ state: inout State) {
        state.phase = .connected
        state.effective = Config()
    }

    static func disconnect(_ state: inout State) {
        if state.effective.status != .online {
            state.pendingReapply = state.effective
        }
        state.phase = .disconnected
        state.effective = Config()
    }

    /// scenePhase transitions never reset presence; only
    /// connect/reconnect does.
    static func scenePhaseChanged(_ state: inout State) {
        // Intentionally no state change.
        _ = state
    }

    // MARK: - Historical vs live auto-actions

    enum Origin: Equatable {
        case historicalOffline, live, unknown
    }

    enum Kind: Equatable {
        case message, lure
    }

    struct Decision: Equatable {
        var deliver = true
        var autoReplyText: String?
        var autoDeclineLure = false
    }

    /// Historical offline IMs/lures are delivered but never
    /// auto-replied to or auto-declined, whatever the current
    /// presence. Unknown origin fails closed the same way.
    /// Live traffic keeps existing Away/Busy behaviour.
    static func decide(
        origin: Origin, kind: Kind, config: Config
    ) -> Decision {
        guard origin == .live else { return Decision() }
        switch kind {
        case .message:
            return Decision(autoReplyText: config.autoReplyText())
        case .lure:
            return Decision(
                autoDeclineLure: config.status == .busy
                    && config.busyAutoDeclineTp
            )
        }
    }

    // MARK: - iOS presentation parameters

    /// Pending-reapply banner touch target floor (points).
    static let reapplyBannerMinHeight: Double = 44

    static func reapplyBannerLabel(_ state: State) -> String? {
        guard state.needsReapplyBanner,
              let pending = state.pendingReapply
        else { return nil }
        let name = pending.status == .busy ? "Busy" : "Away"
        return "Reapply \(name) presence"
    }
}
