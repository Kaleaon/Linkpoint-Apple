// Linkpoint for iOS — structured localized message descriptor.
//
// Mirrors linkpoint-base `LocalizedMessage` (base 1d7b1ed6,
// src/commonMain/kotlin/app/linkpoint/core/i18n/LocalizedMessage.kt):
// a canonical string-catalog key plus named `{variable}`
// substitution arguments. Core subsystems that do not hold a
// session emit descriptors so the shell can render plain-language
// copy in the active language, while raw protocol or HTTP details
// stay in separate diagnostic properties and never reach the user.
//
// iOS parameters: resolution goes through `AppLocalization`
// (Localizable.xcstrings, en/fr/ja) with the caller's `Locale`
// (SwiftUI environment or bridge locale), never the OS process
// locale, so live language switching applies. Pure Swift and
// Foundation-only: no UIKit, no linkpoint_base dependency, so
// LinkpointCore and `swift test` keep building everywhere.

import Foundation

/// A structured user-facing message: catalog key + named args.
struct LocalizedMessage: Equatable, Hashable, Sendable {
    /// Canonical `Localizable.xcstrings` / base StringKeys key.
    let key: String

    /// Named `{variable}` substitution arguments.
    let args: [String: String]

    init(key: String, args: [String: String] = [:]) {
        self.key = key
        self.args = args
    }

    /// Convenience factory mirroring base `LocalizedMessage.of`.
    static func of(
        _ key: String,
        _ args: (String, String)...
    ) -> LocalizedMessage {
        LocalizedMessage(
            key: key,
            args: Dictionary(args, uniquingKeysWith: { _, last in last })
        )
    }

    /// Resolves this message in `locale` through the catalog,
    /// applying `{variable}` substitution for `args`. Unknown
    /// placeholders stay literal; argument values are never
    /// re-scanned (see `AppLocalization.substitutePlaceholders`).
    func resolve(
        locale: Locale = Locale(identifier: "en"),
        bundle: Bundle = .main
    ) -> String {
        AppLocalization.string(
            key,
            locale: locale,
            bundle: bundle,
            placeholders: args
        )
    }

    /// Renders an already-resolved catalog template with `args`.
    /// Split from `resolve` so template rendering is testable
    /// without a bundle, matching the base test vectors.
    func rendered(template: String) -> String {
        AppLocalization.substitutePlaceholders(template, values: args)
    }

    /// Protocol/core jargon that must never appear in resolved
    /// user-facing copy (base LocalizedMessageTest forbidden list).
    static let protocolJargonTerms: [String] = [
        "ProvisionVoiceAccountRequest",
        "ParcelVoiceInfoRequest",
        "VoiceSignalingRequest",
        "EventQueueGet",
        "UpdateAgentLanguage",
        "ICE",
        "WebRTC",
        "in core",
    ]

    /// True when `text` exposes any forbidden jargon term.
    static func containsProtocolJargon(_ text: String) -> Bool {
        protocolJargonTerms.contains { text.contains($0) }
    }
}


/// Session 2016: raw-error classification for user-facing copy,
/// mirroring Android `classifyRawErrorMessageResId` +
/// `Throwable.toUserFacingError` (LocalizedCoreMessages.kt,
/// estate/material routing 10fd2b2e). Raw exception text, UUIDs,
/// capability names, and HTTP status codes never reach the user:
/// a raw message maps to a plain localized catalog key, or to
/// the caller's fallback when nothing classifies. Category
/// order is Android's exactly: timeout, not-connected,
/// capability, server, offline, fallback.
enum UserFacingErrorCategory: Equatable, Sendable {
    case timeout
    case notConnected
    case capabilityUnavailable
    case serverRequestFailed
    case offline
    case fallback

    /// Catalog key (Android `R.string` name) for classified
    /// categories; nil for `.fallback`, where the caller's
    /// fallback key or literal governs.
    var messageKey: String? {
        switch self {
        case .timeout: return "core_error_timeout"
        case .notConnected: return "core_notice_not_connected"
        case .capabilityUnavailable:
            return "core_error_capability_unavailable"
        case .serverRequestFailed:
            return "core_error_server_request_failed"
        case .offline: return "core_error_offline"
        case .fallback: return nil
        }
    }
}

/// What a caller should show for a raw error: a catalog key to
/// resolve, or an already-localized literal fallback.
enum UserFacingErrorResolution: Equatable, Sendable {
    case catalogKey(String)
    case literal(String)
}

enum UserFacingErrorClassifier {
    /// Android `R.string.core_error_generic`.
    static let genericKey = "core_error_generic"

    /// Android `HTTP_STATUS_ERROR_PATTERN`:
    /// `\b(?:http|status)\s*[:=]?\s*[45]\d{2}\b`, case-insensitive.
    private static let httpStatusPattern: NSRegularExpression? =
        try? NSRegularExpression(
            pattern: "\\b(?:http|status)\\s*[:=]?\\s*[45]\\d{2}\\b",
            options: [.caseInsensitive]
        )

    static func category(
        rawMessage: String?
    ) -> UserFacingErrorCategory {
        guard let rawMessage else { return .fallback }
        let msg = rawMessage.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !msg.isEmpty else { return .fallback }
        let lower = msg.lowercased()
        if lower.contains("timed out") || lower.contains("timeout") {
            return .timeout
        }
        if lower.contains("not connected")
            || lower.contains("disconnected") {
            return .notConnected
        }
        if lower.contains("no capability")
            || (lower.contains("capability")
                && (lower.contains("unavailable")
                    || lower.contains("not available")
                    || lower.contains("missing")))
            || lower.contains("missing scriptresourcesummary")
            || lower.contains("scriptresourcedetails")
            || lower.contains("fetchinventorydescendents2")
            || lower.contains("fetchlibdescendents2") {
            return .capabilityUnavailable
        }
        if hasHttpStatusCode(msg)
            || lower.contains("byte limit")
            || lower.contains("empty response")
            || lower.contains("unrecognized") {
            return .serverRequestFailed
        }
        if lower.contains("unable to resolve host")
            || lower.contains("network is unreachable")
            || lower.contains("connection refused")
            || lower.contains("connection reset")
            || lower.contains("no route to host") {
            return .offline
        }
        return .fallback
    }

    private static func hasHttpStatusCode(_ msg: String) -> Bool {
        guard let httpStatusPattern else { return false }
        let range = NSRange(msg.startIndex..., in: msg)
        return httpStatusPattern.firstMatch(
            in: msg, range: range
        ) != nil
    }

    /// Android `classifyRawErrorMessageResId(raw, fallbackResId)`:
    /// the classified key, else the caller's fallback key.
    static func messageKey(
        rawMessage: String?,
        fallbackKey: String = genericKey
    ) -> String {
        category(rawMessage: rawMessage).messageKey ?? fallbackKey
    }

    /// Android `toUserFacingError(context, fallbackMessage)`:
    /// a classified key wins; otherwise the non-blank literal
    /// fallback; a blank fallback degrades to the generic key.
    /// The literal is returned untrimmed, as on Android.
    static func resolve(
        rawMessage: String?,
        fallbackMessage: String
    ) -> UserFacingErrorResolution {
        if let key = category(rawMessage: rawMessage).messageKey {
            return .catalogKey(key)
        }
        let trimmed = fallbackMessage.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        return trimmed.isEmpty
            ? .catalogKey(genericKey)
            : .literal(fallbackMessage)
    }
}

extension Error {
    /// Session 2016: `Throwable.toUserFacingError` counterpart.
    /// Classifies `localizedDescription` without ever surfacing
    /// it; callers resolve the returned key through the catalog.
    /// Diagnostic logging stays with the caller (Android logs
    /// under its `logTag` before classifying).
    func userFacingMessageKey(
        fallbackKey: String = UserFacingErrorClassifier.genericKey
    ) -> String {
        UserFacingErrorClassifier.messageKey(
            rawMessage: localizedDescription,
            fallbackKey: fallbackKey
        )
    }
}
