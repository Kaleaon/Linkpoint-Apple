import Foundation

/// Mirror cycle 767 (iOS): Android 609e42cc (Publish #639 follow-up)
/// fixes PostGroupNoticeDialogContent sending while disconnected:
/// the localized reconnecting message was wrapped in a Result
/// failure and classified as the generic "Failed to send group
/// notice." Android now (1) checks the empty subject first,
/// (2) surfaces shell_reconnecting_action_unavailable directly
/// when disconnected, draft preserved, and (3) maps a
/// disconnect-race failure carrying that exact message back to
/// the reconnecting copy instead of the generic failure.
/// iOS gap at d6b62811: group notices are receive-only
/// (GroupChat.swift/GroupChatView.swift) — no post-notice
/// composer, no reconnecting-action-unavailable key. This policy
/// pins the send-guard contract for the composer when it lands;
/// it invents no composer, protocol call, or localized string.
/// iOS parameters: pure policy for a single-window touch sheet;
/// the host keeps subject/body/attachment state untouched on
/// every non-send outcome (draft preservation), presents the
/// host-supplied localized copy in the sheet's validation area
/// (VoiceOver reads the same text), and dismisses only on a
/// successful send. No macOS window/menu state.
/// UNVERIFIED-ON-APPLE.
enum GroupNoticeSendGuardPolicy {
    /// What a Send tap should do, in Android's check order.
    enum SendDecision: Equatable {
        /// Subject empty/blank: show the empty-subject copy,
        /// keep the draft, never attempt the send. Checked
        /// first, even while disconnected.
        case emptySubject
        /// Disconnected: show the reconnecting-action copy
        /// directly, keep the draft, never attempt the send.
        case disconnected
        /// Connected with a subject: attempt the send once.
        case attemptSend
    }

    /// How a failed send attempt should be reported.
    enum FailurePresentation: Equatable {
        /// The failure is the disconnect race (its message is
        /// exactly the reconnecting copy): show that copy, not
        /// the generic send-failed copy. Draft preserved.
        case reconnecting
        /// Any other failure: host classifies it (generic
        /// send-failed fallback). Draft preserved.
        case generic
    }

    /// Android order: empty subject, then disconnected, then
    /// send. Subject is trimmed before the emptiness check
    /// (Android `subject.trim().isEmpty()`); body and attachment
    /// never gate the send.
    static func decision(subject: String, isConnected: Bool) -> SendDecision {
        if subject.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .emptySubject
        }
        if !isConnected {
            return .disconnected
        }
        return .attemptSend
    }

    /// Disconnect-race mapping: a failure whose message equals
    /// the host's localized reconnecting copy verbatim is the
    /// reconnecting case (Android compares `error.message`
    /// against the same localized string). A nil/blank
    /// reconnecting copy never matches, so a missing localization
    /// cannot swallow real failures into the reconnecting path.
    static func failurePresentation(
        errorMessage: String?,
        reconnectingMessage: String
    ) -> FailurePresentation {
        let copy = reconnectingMessage.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !copy.isEmpty, errorMessage == reconnectingMessage else {
            return .generic
        }
        return .reconnecting
    }

    /// The sheet dismisses only after a successful send; every
    /// validation/disconnected/failure outcome keeps it open
    /// with the draft intact (Android onSuccess dismisses,
    /// onFailure sets validationError and stays).
    static func shouldDismiss(sendSucceeded: Bool) -> Bool {
        sendSucceeded
    }
}
