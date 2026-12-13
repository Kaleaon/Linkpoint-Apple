// Linkpoint for iOS — HTTPS transport security for login and password recovery.
//
// Enforces HTTPS for remote grid logins and password recovery links so
// credentials are never silently sent over cleartext HTTP. Loopback hosts
// (`127.0.0.1`, `localhost`, `::1`) used by `LocalRegion.localLoginURL` and
// `#if DEBUG` `opensim-local`, as well as private RFC 1918 LAN hosts paired
// explicitly with `LocalRegion`, remain permitted over HTTP.

import Foundation

/// Outcome of validating a grid login endpoint URL against transport
/// security policy.
public enum LoginTransportDecision: Equatable {
    /// Transport is permitted (HTTPS, loopback HTTP, private-LAN LocalRegion
    /// HTTP, or explicitly consented cleartext HTTP).
    case allow
    /// Rejected because the URL cannot be parsed, has no host, or uses a
    /// non-HTTP(S) scheme.
    case rejectInvalidURL(reason: String)
    /// Rejected because the URL uses cleartext HTTP to a non-loopback host
    /// without explicit user confirmation.
    case rejectInsecureHTTP(host: String, reason: String)

    /// True when login may proceed.
    public var isAllowed: Bool {
        if case .allow = self { return true }
        return false
    }

    /// User-facing failure message when rejected; `nil` when allowed.
    public var failureMessage: String? {
        switch self {
        case .allow:
            return nil
        case .rejectInvalidURL(let reason), .rejectInsecureHTTP(_, let reason):
            return reason
        }
    }
}

/// Pure-Swift URL scheme upgrade and login transport guard shared between
/// `LinkpointCore` (SwiftPM) and the iOS `Linkpoint` app target.
public enum LoginTransportSecurity {
    /// Rewrites an `http` URL string to `https` using `URLComponents`,
    /// preserving `https` and all other schemes unchanged. Returns `nil`
    /// if `urlString` cannot be parsed into a valid `URL`.
    public static func upgradingHTTPToHTTPS(_ urlString: String) -> URL? {
        // URLComponents percent-encodes stray spaces on modern
        // Foundation instead of failing; a string containing
        // whitespace was never a URL.
        guard urlString.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
              var components = URLComponents(string: urlString) else {
            return nil
        }
        if components.scheme?.lowercased() == "http" {
            components.scheme = "https"
        }
        return components.url
    }

    /// Rewrites an `http` `URL` to `https` using `URLComponents`, preserving
    /// `https` and all other schemes unchanged.
    public static func upgradingHTTPToHTTPS(_ url: URL) -> URL {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.scheme?.lowercased() == "http" else {
            return url
        }
        components.scheme = "https"
        return components.url ?? url
    }

    /// Normalizes a host string for comparison (lowercased, stripping
    /// optional IPv6 square brackets).
    static func normalizedHost(_ host: String) -> String {
        var normalized = host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if normalized.hasPrefix("[") && normalized.hasSuffix("]") && normalized.count >= 2 {
            normalized = String(normalized.dropFirst().dropLast())
        }
        return normalized
    }

    /// True for loopback hosts (`127.0.0.1`, `localhost`, `::1`) where
    /// cleartext HTTP is safe for on-device or simulator local regions.
    public static func isLoopbackHost(_ host: String) -> Bool {
        let normalized = normalizedHost(host)
        return normalized == "127.0.0.1"
            || normalized == "localhost"
            || normalized == "::1"
    }

    /// True when `host` is a valid RFC 1918 private LAN IPv4 address
    /// (10/8, 172.16/12, 192.168/16) and `gridKey` is the paired
    /// `LocalRegion` grid.
    public static func isPrivateLANLocalRegionHost(_ host: String, gridKey: String) -> Bool {
        guard gridKey == LocalRegion.gridKey else { return false }
        let normalized = normalizedHost(host)
        let parts = normalized.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return false }
        let octets = parts.compactMap { Int($0) }
        guard octets.count == 4, octets.allSatisfy({ (0 ... 255).contains($0) }) else {
            return false
        }
        return LocalRegion.isPrivateLanAddress(normalized)
    }

    /// Validates a grid login URL before transmitting credentials.
    ///
    /// - Parameters:
    ///   - loginURLString: The grid's login endpoint URL string.
    ///   - gridKey: Optional grid key (e.g. `"local"` for `LocalRegion`).
    ///   - allowInsecureHTTP: Explicit user confirmation permitting cleartext
    ///     HTTP to a legacy remote OpenSim grid. Defaults to `false`.
    public static func validateLoginURL(
        _ loginURLString: String,
        gridKey: String = "",
        allowInsecureHTTP: Bool = false
    ) -> LoginTransportDecision {
        let trimmed = loginURLString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let components = URLComponents(string: trimmed),
              let rawScheme = components.scheme?.lowercased(), !rawScheme.isEmpty,
              let rawHost = components.host, !rawHost.isEmpty else {
            return .rejectInvalidURL(reason: "Invalid login URL. Login endpoints must be valid HTTPS URLs.")
        }

        let host = normalizedHost(rawHost)
        guard !host.isEmpty else {
            return .rejectInvalidURL(reason: "Invalid login URL. Login endpoints must include a host.")
        }

        switch rawScheme {
        case "https":
            return .allow
        case "http":
            if isLoopbackHost(host) || isPrivateLANLocalRegionHost(host, gridKey: gridKey) || allowInsecureHTTP {
                return .allow
            }
            return .rejectInsecureHTTP(
                host: host,
                reason: "Refusing to send login credentials over insecure HTTP to \(host). Use an HTTPS login URL or explicitly confirm insecure HTTP login."
            )
        default:
            return .rejectInvalidURL(
                reason: "Unsupported login URL scheme '\(rawScheme)'. Login endpoints must use HTTPS."
            )
        }
    }
}
