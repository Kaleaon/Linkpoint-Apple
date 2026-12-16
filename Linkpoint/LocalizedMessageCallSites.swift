// Linkpoint for iOS — LocalizedMessage call-site adoption.
//
// Mirror cycle 684 (G-683-1 first slice): typed factories for the
// session/chat error surfaces the c683 descriptor was landed for,
// so call sites stop passing raw strings and instead emit the
// canonical base StringKeys key plus named arguments. Keys and
// argument names are copied from linkpoint-base StringKeys /
// StringsTable (en/fr/ja); the shell resolves them through
// AppLocalization / Localizable.xcstrings in the caller's Locale.
//
// iOS parameters: pure Swift, Foundation-only, no UIKit and no
// linkpoint_base dependency, matching LocalizedMessage.swift, so
// LinkpointCore and `swift test` keep building everywhere. The
// user-facing render helpers apply the base protocol-jargon
// guard at the surface: copy that would expose protocol detail
// is replaced by the caller's plain-language fallback instead of
// reaching the user.

import Foundation

extension LocalizedMessage {

    // MARK: - Session error surfaces

    /// Base `session.caps.unreachable` — region capabilities
    /// could not be reached; `reason` is plain-language copy,
    /// never a raw HTTP/protocol diagnostic.
    static func sessionCapsUnreachable(
        reason: String
    ) -> LocalizedMessage {
        .of("session.caps.unreachable", ("reason", reason))
    }

    /// Base `session.circuit.no_answer`.
    static var sessionCircuitNoAnswer: LocalizedMessage {
        .of("session.circuit.no_answer")
    }

    /// Base `session.disconnected.by_simulator`.
    static var sessionDisconnectedBySimulator: LocalizedMessage {
        .of("session.disconnected.by_simulator")
    }

    /// Base `session.disconnected.no_response`.
    static var sessionDisconnectedNoResponse: LocalizedMessage {
        .of("session.disconnected.no_response")
    }

    // MARK: - Chat session error surfaces

    /// Base `chat.session.closed_reason`.
    static func chatSessionClosed(
        reason: String
    ) -> LocalizedMessage {
        .of("chat.session.closed_reason", ("reason", reason))
    }

    /// Base `chat.invite.failed`.
    static func chatInviteFailed(
        reason: String
    ) -> LocalizedMessage {
        .of("chat.invite.failed", ("reason", reason))
    }

    // MARK: - Inventory offer surface

    /// Base `inventory.offer_received` (StringKeys
    /// INVENTORY_OFFER_RECEIVED).
    static func inventoryOfferReceived(
        name: String
    ) -> LocalizedMessage {
        .of("inventory.offer_received", ("name", name))
    }

    // MARK: - Guarded user-facing rendering

    /// Renders an already-resolved catalog template, replacing
    /// the result with `fallback` when it would expose protocol
    /// jargon (base forbidden list). Split from `resolve` so
    /// the guard is testable without a bundle.
    func userFacingRendered(
        template: String,
        fallback: String
    ) -> String {
        let text = rendered(template: template)
        return Self.containsProtocolJargon(text) ? fallback : text
    }

    /// Resolves through the catalog in `locale`, applying the
    /// same jargon guard: a resolved string (including one
    /// whose substituted argument carries protocol detail)
    /// never reaches the user verbatim.
    func userFacingText(
        locale: Locale = Locale(identifier: "en"),
        bundle: Bundle = .main,
        fallback: String
    ) -> String {
        let text = resolve(locale: locale, bundle: bundle)
        return Self.containsProtocolJargon(text) ? fallback : text
    }
}
