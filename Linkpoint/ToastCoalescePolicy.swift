import Foundation

// Mirror cycle 758 (iOS), landed session 1537.
// Android 21d097e0 "Stop toast coalescing from swallowing distinct
// live alerts" parity, translated to iOS parameters (single-window
// touch overlay, FloatingToastTarget identity; no macOS copy):
// 1. Within the coalesce window, a duplicate is attached to the
//    visible matching toast only when one is still on screen. If it
//    was dismissed, evicted by the cap, or auto-expired, the new
//    record is presented instead of being silently swallowed.
// 2. Kind and source are part of the coalesce identity: identical
//    wording from a different kind, sender, DM partner, or group is
//    a distinct live alert and must not be marked read by dismissing
//    the toast already on screen. iOS NotificationRecord has no
//    groupId field, so simulator alerts key on kind + senderId
//    (referenceId is not assumed to be a group) plus display text,
//    so distinct alerts never fold into one another. DM/group
//    toasts key on target kind + partner/group UUID only —
//    Android QuickReplyToastPolicy.coalesceKey parity (kind plus
//    conversation, never display text): a follow-up line in the
//    same conversation folds into the visible card (latest body
//    and count, session 1540) instead of stacking a second card.
//
// Wiring (session 1537): enqueueToast switches on
// ToastCoalescePolicy.decision(...) (.coalesce attaches the id to
// the visible toast and returns; .present falls through), and
// coalesceKey(for:) delegates to ToastCoalescePolicy.key(for:).
public enum ToastCoalescePolicy {
    public enum Decision: Equatable, Sendable {
        case present
        case coalesce(intoVisibleToastId: String)
    }

    public static func decision(
        lastShownMs: Int64?,
        nowMs: Int64,
        windowMs: Int64,
        visibleMatchId: String?,
        toastId: String
    ) -> Decision {
        guard let lastShownMs, nowMs - lastShownMs < windowMs,
              let visibleMatchId, visibleMatchId != toastId else {
            return .present
        }
        return .coalesce(intoVisibleToastId: visibleMatchId)
    }

    public static func key(for toast: FloatingToastItem) -> String {
        switch toast.target {
        case .simulatorAlert(let record):
            return [record.kind.rawValue, trimmed(record.senderId),
                    trimmed(toast.title), trimmed(toast.subtitle),
                    trimmed(toast.body)]
                .joined(separator: "\u{0000}")
        case .directMessage(let partnerId, _):
            return ["DIRECT_MESSAGE",
                    partnerId.uuidString.lowercased()]
                .joined(separator: "\u{0000}")
        case .groupMessage(let groupId, _, _):
            return ["GROUP_MESSAGE",
                    groupId.uuidString.lowercased()]
                .joined(separator: "\u{0000}")
        }
    }

    private static func trimmed(_ value: String?) -> String {
        (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
