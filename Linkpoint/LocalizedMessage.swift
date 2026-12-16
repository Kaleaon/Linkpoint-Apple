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
