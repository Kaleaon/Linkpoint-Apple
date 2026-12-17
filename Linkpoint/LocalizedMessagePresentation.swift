// Linkpoint for iOS — LocalizedMessage presentation mapping.
//
// Mirror cycle 687 (G-686-1, from the c686 staged spec): where each
// of the seven c684 factory messages surfaces on iOS, in iOS
// parameters — touch, single-window, safe areas, strict lifecycle.
// Translated for this shell, never copied from macOS/Android:
// session-ended is a blocking alert with explicit OK back to login,
// recoverable session trouble is a top banner inside the safe area
// with a retry action, chat failures persist inline in the
// transcript, and an inventory offer is a non-blocking banner whose
// dismissal leaves the offer actionable in inventory.
//
// Pure Swift, Foundation-only, matching LocalizedMessage.swift, so
// LinkpointCore and `swift test` keep building everywhere. Rendered
// text still comes only from userFacingText/userFacingRendered
// (jargon guard); this policy routes surfaces, it never renders.

import Foundation

/// Where a localized message surfaces on iOS.
enum LocalizedMessageSurface: Equatable {
    /// Top banner inside the safe area; must not cover the chat
    /// composer or safe-area insets.
    case safeAreaBanner
    /// Blocking alert; the session has ended.
    case blockingAlert
    /// Inline notice persisted in the chat transcript.
    case inlineTranscript
    /// Non-blocking banner; dismissal loses nothing.
    case nonBlockingBanner
}

/// VoiceOver treatment for a surfaced message.
enum LocalizedMessageVoiceOver: Equatable {
    /// Announced without interrupting the current task.
    case announce
    /// Takes alert focus; the user must acknowledge it.
    case alertFocus
}

/// How a surfaced message goes away.
enum LocalizedMessageDismissal: Equatable {
    case autoOnReconnectOrSwipe
    case explicitOKToLogin
    case persistsInTranscript
    case swipeOrTimeout
}

/// Optional action offered beside the message.
enum LocalizedMessageAction: Equatable {
    case retry
    case view
    /// Explicit acknowledgement of a session-ended alert; the
    /// host routes back to login (mirror cycle 689, G-688-1).
    case acknowledgeToLogin
    case none
}

/// Presentation routing for one catalog key.
struct LocalizedMessagePresentation: Equatable {
    let surface: LocalizedMessageSurface
    let voiceOver: LocalizedMessageVoiceOver
    let dismissal: LocalizedMessageDismissal
    let action: LocalizedMessageAction

    /// A session-ended alert preempts any active banner; banners
    /// never preempt an alert.
    var preemptsBanners: Bool {
        surface == .blockingAlert
    }

    /// The seven c684 factory keys with a defined iOS surface.
    static let mappedKeys: [String] = [
        "session.caps.unreachable",
        "session.circuit.no_answer",
        "session.disconnected.by_simulator",
        "session.disconnected.no_response",
        "chat.session.closed_reason",
        "chat.invite.failed",
        "inventory.offer_received",
    ]

    /// Surface for `key`, or nil when the key has no defined
    /// presentation yet (caller keeps its existing route).
    static func presentation(forKey key: String) -> LocalizedMessagePresentation? {
        switch key {
        case "session.caps.unreachable", "session.circuit.no_answer":
            return LocalizedMessagePresentation(surface: .safeAreaBanner, voiceOver: .announce, dismissal: .autoOnReconnectOrSwipe, action: .retry)
        case "session.disconnected.by_simulator", "session.disconnected.no_response":
            return LocalizedMessagePresentation(surface: .blockingAlert, voiceOver: .alertFocus, dismissal: .explicitOKToLogin, action: .acknowledgeToLogin)
        case "chat.session.closed_reason", "chat.invite.failed":
            return LocalizedMessagePresentation(surface: .inlineTranscript, voiceOver: .announce, dismissal: .persistsInTranscript, action: .none)
        case "inventory.offer_received":
            return LocalizedMessagePresentation(surface: .nonBlockingBanner, voiceOver: .announce, dismissal: .swipeOrTimeout, action: .view)
        default:
            return nil
        }
    }
}

extension LocalizedMessage {
    /// Defined iOS presentation for this message's key, if any.
    var presentation: LocalizedMessagePresentation? {
        LocalizedMessagePresentation.presentation(forKey: key)
    }
}

/// One-banner-at-a-time presentation state: duplicate same-key
/// banners coalesce (replace, never stack), a session-ended alert
/// preempts the active banner, banners are suppressed while an
/// alert is up, and transcript notices append and survive banner
/// dismissal. Dynamic Type wrapping is the view's job; the reason
/// argument is never truncated by this policy.
struct LocalizedMessagePresentationState: Equatable {
    private(set) var bannerKey: String?
    private(set) var alertKey: String?
    private(set) var transcriptKeys: [String] = []

    /// Routes `message` by its presentation. Returns false when
    /// the key is unmapped or a banner is suppressed by an alert.
    @discardableResult
    mutating func present(_ message: LocalizedMessage) -> Bool {
        guard let presentation = message.presentation else { return false }
        switch presentation.surface {
        case .blockingAlert:
            alertKey = message.key
            bannerKey = nil
            return true
        case .safeAreaBanner, .nonBlockingBanner:
            guard alertKey == nil else { return false }
            bannerKey = message.key
            return true
        case .inlineTranscript:
            transcriptKeys.append(message.key)
            return true
        }
    }

    mutating func dismissBanner() {
        bannerKey = nil
    }

    mutating func dismissAlert() {
        alertKey = nil
    }
}

extension ViewerNoticeItem {
    /// Defined iOS presentation for this notice's catalog key,
    /// if any (mirror cycle 688, G-687-1 view binding).
    var localizedPresentation: LocalizedMessagePresentation? {
        guard let key else { return nil }
        return LocalizedMessagePresentation.presentation(forKey: key)
    }
}

/// Banner routing for the mounted notice stack: a session-ended
/// blocking alert preempts every banner, so while one is queued
/// only the alert notices render. Inline-transcript notices
/// (chat session/invite failures) no longer render here — the
/// chat transcript host adopted them in mirror cycle 711
/// (G-689-1), where they persist inline until dismissed, per
/// their `persistsInTranscript` dismissal. Unmapped notices keep
/// the banner route, never lost.
enum LocalizedMessageBannerRouting {
    static func visibleBannerItems(_ items: [ViewerNoticeItem]) -> [ViewerNoticeItem] {
        let alerts = items.filter { $0.localizedPresentation?.surface == .blockingAlert }
        if !alerts.isEmpty { return alerts }
        return items.filter { $0.localizedPresentation?.surface != .inlineTranscript }
    }
}

/// Inline-transcript routing (mirror cycle 711, G-689-1): the
/// notices the chat transcript renders inline, in queue order.
/// They survive banner dismissal and segment switches because
/// they live in the same notice queue; only an explicit
/// transcript-row dismiss (or queue clear) removes them.
enum LocalizedMessageTranscriptRouting {
    static func inlineTranscriptItems(
        _ items: [ViewerNoticeItem]
    ) -> [ViewerNoticeItem] {
        items.filter { $0.localizedPresentation?.surface == .inlineTranscript }
    }
}

/// Controls the mounted banner offers for one notice (mirror
/// cycle 689, G-688-1). A session-ended alert gets exactly one
/// explicit acknowledgement control, never acknowledgement plus
/// a duplicate dismiss. Retry keeps the notice up until
/// reconnect clears it (autoOnReconnectOrSwipe owns removal);
/// view dismisses the banner while the offer stays actionable
/// in inventory. The view label is the catalog's common.view
/// (session 1416, G-689-1); the banner renders it only with a
/// host inventory route, never as dead copy.
struct LocalizedMessageBannerControls: Equatable {
    let primaryAction: LocalizedMessageAction?
    let primaryLabelKey: String?
    let showsDismiss: Bool
    let dismissesOnPrimary: Bool

    static let dismissOnly = LocalizedMessageBannerControls(primaryAction: nil, primaryLabelKey: nil, showsDismiss: true, dismissesOnPrimary: false)

    static func controls(for presentation: LocalizedMessagePresentation?) -> LocalizedMessageBannerControls {
        guard let presentation else { return .dismissOnly }
        switch presentation.action {
        case .retry:
            return LocalizedMessageBannerControls(primaryAction: .retry, primaryLabelKey: "common.retry", showsDismiss: true, dismissesOnPrimary: false)
        case .view:
            return LocalizedMessageBannerControls(primaryAction: .view, primaryLabelKey: "common.view", showsDismiss: true, dismissesOnPrimary: true)
        case .acknowledgeToLogin:
            return LocalizedMessageBannerControls(primaryAction: .acknowledgeToLogin, primaryLabelKey: "common.dismiss", showsDismiss: false, dismissesOnPrimary: true)
        case .none:
            return .dismissOnly
        }
    }
}

extension ViewerNoticeItem {
    /// Banner controls for this notice's presentation, if mapped.
    var bannerControls: LocalizedMessageBannerControls {
        LocalizedMessageBannerControls.controls(for: localizedPresentation)
    }
}
