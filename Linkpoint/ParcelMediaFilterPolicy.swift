// Linkpoint for iOS — Pure-Swift Parcel Media Filter policy, preferences,
// decision model, and host/wildcard evaluation.
//
// Kept free of AVFoundation / UIKit / WebKit imports so `LinkpointCore`
// compiles and tests cleanly under `swift test` on Linux and macOS.

import Foundation

/// Persisted user preferences for the dedicated Parcel Media Filter
/// (parcel audio streams and parcel media URLs, isolated from Shared Media
/// object-face rules).
public struct ParcelMediaFilterPreferences: Equatable, Codable, Sendable {
    public var isEnabled: Bool
    public var allowedDomains: [String]
    public var blockedDomains: [String]

    public static let `default` = ParcelMediaFilterPreferences(
        isEnabled: true,
        allowedDomains: [],
        blockedDomains: []
    )

    public init(
        isEnabled: Bool = true,
        allowedDomains: [String] = [],
        blockedDomains: [String] = []
    ) {
        self.isEnabled = isEnabled
        self.allowedDomains = allowedDomains
        self.blockedDomains = blockedDomains
    }
}

/// Kind of parcel media connection gated by the Media Filter.
public enum ParcelMediaFilterMediaKind: String, Equatable, Sendable {
    case audio
    case video
    case webPage
    case safari
}

/// Evaluation outcome for a validated parcel audio or parcel media URL.
public enum ParcelMediaFilterDecision: Equatable, Sendable {
    case allow
    case deny(reason: String)
    case prompt(host: String)
}

/// Resident choice taken from the Media Filter crossing prompt or inline card.
public enum ParcelMediaFilterAction: Equatable, Sendable {
    case allowOnce
    case denyOnce
    case alwaysAllow
    case alwaysDeny
}

/// Pending interactive consent request for an unknown parcel audio or media host.
public struct PendingParcelMediaPrompt: Equatable, Sendable, Identifiable {
    public let id: UUID
    public let url: URL
    public let host: String
    public let parcelName: String
    public let mediaKind: ParcelMediaFilterMediaKind

    public init(
        id: UUID = UUID(),
        url: URL,
        host: String,
        parcelName: String,
        mediaKind: ParcelMediaFilterMediaKind
    ) {
        self.id = id
        self.url = url
        self.host = host
        self.parcelName = parcelName
        self.mediaKind = mediaKind
    }
}

/// Pure-Swift evaluator for parcel audio and parcel media domain filtering.
///
/// Reuses `SharedMediaDomainMatcher` for host and wildcard pattern matching
/// while enforcing strict blocklist-before-allowlist precedence so explicit
/// block rules always override broader allowlist wildcards.
public enum ParcelMediaFilterPolicy {
    /// Returns the normalized lowercase host (without trailing dot or brackets)
    /// for `url`, or `nil` if the URL has no host.
    public static func normalizedHost(for url: URL) -> String? {
        guard let rawHost = url.host, !rawHost.isEmpty else {
            return nil
        }
        let normalized = EndpointSecurityPolicy.normalizedHost(rawHost)
        return normalized.isEmpty ? nil : normalized
    }

    /// Normalizes a user-entered domain or wildcard pattern using
    /// `SharedMediaDomainMatcher.normalizePattern`.
    public static func normalizedDomainPattern(_ raw: String) -> String? {
        SharedMediaDomainMatcher.normalizePattern(raw)
    }

    /// Evaluates `url` against persisted Media Filter preferences and
    /// session-only host decisions.
    ///
    /// Precedence when `preferences.isEnabled` is `true`:
    /// 1. Persisted `blockedDomains` (always overrides allowlist wildcards)
    /// 2. Session-only `sessionDeniedHosts`
    /// 3. Persisted `allowedDomains`
    /// 4. Session-only `sessionAllowedHosts`
    /// 5. `.prompt(host:)` for any remaining unknown host
    public static func evaluate(
        url: URL,
        preferences: ParcelMediaFilterPreferences,
        sessionAllowedHosts: Set<String> = [],
        sessionDeniedHosts: Set<String> = []
    ) -> ParcelMediaFilterDecision {
        guard preferences.isEnabled else {
            return .allow
        }
        guard let host = normalizedHost(for: url) else {
            return .deny(reason: "Blocked parcel media URL without a host.")
        }

        if preferences.blockedDomains.contains(where: {
            SharedMediaDomainMatcher.matches(url: url, pattern: $0)
        }) {
            return .deny(reason: "Blocked '\(host)' by your Media Filter blocklist.")
        }

        if sessionDeniedHosts.contains(host) {
            return .deny(reason: "Denied '\(host)' for this session.")
        }

        if preferences.allowedDomains.contains(where: {
            SharedMediaDomainMatcher.matches(url: url, pattern: $0)
        }) {
            return .allow
        }

        if sessionAllowedHosts.contains(host) {
            return .allow
        }

        return .prompt(host: host)
    }
}
