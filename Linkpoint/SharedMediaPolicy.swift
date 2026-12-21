// Linkpoint for iOS — Shared Media URL security policy, domain allowlist/blocklist
// matching, user preferences, and per-grid WKWebsiteDataStore registry store.
//
// Pure Foundation + Observation (no UIKit/WebKit) so both the Xcode app target and
// SwiftPM `LinkpointCore` unit tests verify every security and lifecycle rule.

import Foundation
import Observation

/// User-configurable Shared Media safety and playback preferences.
/// Autoplay is off by default on mobile to protect battery and bandwidth.
public struct SharedMediaPreferences: Equatable, Codable, Sendable {
    public var enabled: Bool
    public var autoplayEnabled: Bool
    public var allowedDomains: [String]
    public var blockedDomains: [String]

    public static let `default` = SharedMediaPreferences(
        enabled: true,
        autoplayEnabled: false,
        allowedDomains: [],
        blockedDomains: []
    )

    public init(
        enabled: Bool = true,
        autoplayEnabled: Bool = false,
        allowedDomains: [String] = [],
        blockedDomains: [String] = []
    ) {
        self.enabled = enabled
        self.autoplayEnabled = autoplayEnabled
        self.allowedDomains = allowedDomains
        self.blockedDomains = blockedDomains
    }
}

/// Domain and URL-pattern matcher supporting Second Life / Firestorm `ObjectMedia`
/// whitelist syntax (`example.com`, `*.example.com`, `.example.com`,
/// `https://*.example.com/store/*`).
public enum SharedMediaDomainMatcher {
    /// Normalizes a user-entered domain or URL pattern; returns `nil` if empty or invalid.
    public static func normalizePattern(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !trimmed.contains(where: \.isWhitespace) else {
            return nil
        }
        return trimmed.lowercased()
    }

    /// Returns `true` when `url` matches `pattern`.
    public static func matches(url: URL, pattern rawPattern: String) -> Bool {
        guard let pattern = normalizePattern(rawPattern),
              let rawHost = url.host,
              !rawHost.isEmpty else {
            return false
        }
        let host = EndpointSecurityPolicy.normalizedHost(rawHost)
        guard !host.isEmpty else { return false }

        // Pattern with explicit scheme (e.g. "https://*.example.com/shop/*")
        if pattern.contains("://") {
            let parts = pattern.components(separatedBy: "://")
            guard parts.count == 2 else { return false }
            let expectedScheme = parts[0]
            guard let actualScheme = url.scheme?.lowercased(),
                  actualScheme == expectedScheme else {
                return false
            }
            let remainder = parts[1]
            let hostAndPath = splitHostAndPath(remainder)
            guard matchHost(host, against: hostAndPath.hostPattern) else {
                return false
            }
            if let pathPattern = hostAndPath.pathPattern, !pathPattern.isEmpty {
                let actualPath = url.path.isEmpty ? "/" : url.path.lowercased()
                return matchGlob(actualPath, pattern: pathPattern)
            }
            return true
        }

        // Pattern without scheme, possibly with path (e.g. "example.com/store/*")
        let hostAndPath = splitHostAndPath(pattern)
        guard matchHost(host, against: hostAndPath.hostPattern) else {
            return false
        }
        if let pathPattern = hostAndPath.pathPattern, !pathPattern.isEmpty {
            let actualPath = url.path.isEmpty ? "/" : url.path.lowercased()
            return matchGlob(actualPath, pattern: pathPattern)
        }
        return true
    }

    private static func splitHostAndPath(_ input: String) -> (hostPattern: String, pathPattern: String?) {
        if let slashIndex = input.firstIndex(of: "/") {
            let hostPart = String(input[..<slashIndex])
            let pathPart = String(input[slashIndex...])
            return (stripPort(hostPart), pathPart)
        }
        return (stripPort(input), nil)
    }

    private static func stripPort(_ hostPattern: String) -> String {
        guard !hostPattern.hasPrefix("["),
              let colonIndex = hostPattern.lastIndex(of: ":") else {
            return hostPattern
        }
        let portPart = hostPattern[hostPattern.index(after: colonIndex)...]
        if !portPart.isEmpty, portPart.allSatisfy(\.isNumber) {
            return String(hostPattern[..<colonIndex])
        }
        return hostPattern
    }

    private static func matchHost(_ host: String, against rawHostPattern: String) -> Bool {
        let pattern = EndpointSecurityPolicy.normalizedHost(rawHostPattern)
        guard !pattern.isEmpty else { return false }

        if pattern == "*" {
            return true
        }
        if pattern.hasPrefix("*.") {
            let suffix = String(pattern.dropFirst(2))
            guard !suffix.isEmpty else { return false }
            return host.hasSuffix("." + suffix) && host.count > suffix.count + 1
        }
        if pattern.hasPrefix(".") {
            let suffix = String(pattern.dropFirst())
            guard !suffix.isEmpty else { return false }
            return host == suffix || host.hasSuffix("." + suffix)
        }
        if pattern.contains("*") {
            return matchGlob(host, pattern: pattern)
        }
        return host == pattern
    }

    /// Simple wildcard glob matcher where `*` matches zero or more characters.
    private static func matchGlob(_ text: String, pattern: String) -> Bool {
        let textChars = Array(text)
        let patChars = Array(pattern)
        var ti = 0
        var pi = 0
        var starIndex: Int?
        var matchIndex = 0

        while ti < textChars.count {
            if pi < patChars.count, patChars[pi] == textChars[ti] {
                ti += 1
                pi += 1
            } else if pi < patChars.count, patChars[pi] == "*" {
                starIndex = pi
                matchIndex = ti
                pi += 1
            } else if let star = starIndex {
                pi = star + 1
                matchIndex += 1
                ti = matchIndex
            } else {
                return false
            }
        }
        while pi < patChars.count, patChars[pi] == "*" {
            pi += 1
        }
        return pi == patChars.count
    }
}

/// Outcome of validating a Shared Media navigation target before loading or redirecting.
public enum SharedMediaNavigationDecision: Equatable, Sendable {
    case allowed(url: URL, host: String)
    case blocked(reason: String)

    public var isAllowed: Bool {
        if case .allowed = self { return true }
        return false
    }

    public var blockedReason: String? {
        if case .blocked(let reason) = self { return reason }
        return nil
    }
}

/// Enforces `EndpointSecurityPolicy`, `ObjectMedia` face whitelists, and user-managed
/// Shared Media domain rules before initial load and on every redirect hop.
public enum SharedMediaUrlValidator {
    public static func validate(
        _ rawUrl: String?,
        face: ObjectMediaFace?,
        endpointPolicy: EndpointSecurityPolicy,
        preferences: SharedMediaPreferences
    ) -> SharedMediaNavigationDecision {
        guard preferences.enabled else {
            return .blocked(reason: "Shared Media is disabled in Settings.")
        }
        guard let trimmed = rawUrl?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return .blocked(reason: "This media face does not have a valid URL.")
        }
        guard let components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              !scheme.isEmpty else {
            return .blocked(reason: "Blocked malformed Shared Media URL.")
        }
        if components.user != nil || components.password != nil {
            return .blocked(reason: "Blocked Shared Media URL containing embedded credentials.")
        }
        if scheme == "http" {
            guard endpointPolicy.allowsLocal else {
                return .blocked(reason: "Shared Media requires HTTPS; blocked 'http://' URL.")
            }
        } else if scheme != "https" {
            return .blocked(reason: "Shared Media only allows HTTPS URLs; blocked '\(scheme)://' scheme.")
        }

        let validatedUrl: URL
        do {
            validatedUrl = try endpointPolicy.validateUrl(trimmed)
        } catch let error as EndpointBlockedError {
            return .blocked(reason: error.message)
        } catch {
            return .blocked(reason: error.localizedDescription)
        }

        guard let rawHost = validatedUrl.host, !rawHost.isEmpty else {
            return .blocked(reason: "Blocked Shared Media URL without a host.")
        }
        let host = EndpointSecurityPolicy.normalizedHost(rawHost)

        if scheme == "http" {
            let isLocalTarget = EndpointSecurityPolicy.isLoopbackHost(host)
                || isPrivateOrLocalIpLiteral(host)
            if !isLocalTarget {
                return .blocked(
                    reason: "Cleartext HTTP is only permitted for local grids; blocked 'http://\(host)'."
                )
            }
        }

        if preferences.blockedDomains.contains(where: {
            SharedMediaDomainMatcher.matches(url: validatedUrl, pattern: $0)
        }) {
            return .blocked(reason: "Blocked '\(host)' by your Shared Media blocked domains list.")
        }

        if !preferences.allowedDomains.isEmpty,
           !preferences.allowedDomains.contains(where: {
               SharedMediaDomainMatcher.matches(url: validatedUrl, pattern: $0)
           }) {
            return .blocked(reason: "Domain '\(host)' is not in your Shared Media allowed domains list.")
        }

        if let face, face.whitelistEnabled {
            let matched = face.whitelist.contains { pattern in
                SharedMediaDomainMatcher.matches(url: validatedUrl, pattern: pattern)
            }
            if !matched {
                return .blocked(reason: "Domain '\(host)' is not permitted by this object's media whitelist.")
            }
        }

        return .allowed(url: validatedUrl, host: host)
    }

    private static func isPrivateOrLocalIpLiteral(_ normalizedHost: String) -> Bool {
        if let v4 = EndpointSecurityPolicy.parseIpv4(normalizedHost) {
            return !EndpointSecurityPolicy.publicOnly.isAllowed(addressBytes: v4)
        }
        if normalizedHost.contains(":"),
           let v6 = EndpointSecurityPolicy.parseIpv6(normalizedHost) {
            return !EndpointSecurityPolicy.publicOnly.isAllowed(addressBytes: v6)
        }
        return false
    }
}

private struct SharedMediaContentRuleTrigger: Encodable {
    let urlFilter: String
    let resourceType: [String]

    enum CodingKeys: String, CodingKey {
        case urlFilter = "url-filter"
        case resourceType = "resource-type"
    }
}

/// Pure-Foundation WebKit Content Blocker JSON builder that compiles
/// `EndpointSecurityPolicy`, `SharedMediaPreferences`, and `ObjectMediaFace.whitelist`
/// into ASCII-only `WKContentRuleList` rules covering all WebKit resource types
/// (including `raw` for `fetch`, `XMLHttpRequest`, and `WebSocket`).
public enum SharedMediaContentRuleListBuilder {
    private typealias Trigger = SharedMediaContentRuleTrigger

    private struct Rule: Encodable {
        let trigger: Trigger
        let action: Action
    }

    private struct Action: Encodable {
        let type: String
    }

    private static let allResourceTypes: [String] = [
        "document",
        "image",
        "style-sheet",
        "script",
        "font",
        "raw",
        "svg-document",
        "media",
        "popup",
    ]

    private static let anySchemePrefix = "^[a-z][a-z0-9+.-]*://([^/@]*@)?"
    private static let httpCleartextPrefixes = [
        "^http://([^/@]*@)?",
        "^ws://([^/@]*@)?",
    ]
    private static let failClosedFallbackJSON =
        "[{\"action\":{\"type\":\"block\"},\"trigger\":{\"resource-type\":[\"document\",\"image\",\"style-sheet\",\"script\",\"font\",\"raw\",\"svg-document\",\"media\",\"popup\"],\"url-filter\":\".*\"}}]"

    /// Non-public host regex suffixes using WebKit Content Blocker's strict ASCII
    /// regular-expression subset (no `|`, no `{m,n}`, no `\d`/`\w`/`\s`/`\b`, no lookarounds).
    private static let nonPublicHostSuffixes: [String] = [
        "localhost\\.?([:/?#].*)?$",
        "[^/?#]+\\.localhost\\.?([:/?#].*)?$",
        "[^/?#]+\\.local\\.?([:/?#].*)?$",
        "127\\.[0-9]+\\.[0-9]+\\.[0-9]+\\.?([:/?#].*)?$",
        "\\[::1\\]([:/?#].*)?$",
        "\\[0+:0+:0+:0+:0+:0+:0+:0*1\\]([:/?#].*)?$",
        "0\\.[0-9]+\\.[0-9]+\\.[0-9]+\\.?([:/?#].*)?$",
        "\\[::\\]([:/?#].*)?$",
        "10\\.[0-9]+\\.[0-9]+\\.[0-9]+\\.?([:/?#].*)?$",
        "172\\.1[6-9]\\.[0-9]+\\.[0-9]+\\.?([:/?#].*)?$",
        "172\\.2[0-9]\\.[0-9]+\\.[0-9]+\\.?([:/?#].*)?$",
        "172\\.3[0-1]\\.[0-9]+\\.[0-9]+\\.?([:/?#].*)?$",
        "192\\.168\\.[0-9]+\\.[0-9]+\\.?([:/?#].*)?$",
        "169\\.254\\.[0-9]+\\.[0-9]+\\.?([:/?#].*)?$",
        "\\[fe[89ab][0-9a-f]:[^\\]]*\\]([:/?#].*)?$",
        "\\[fe[cdef][0-9a-f]:[^\\]]*\\]([:/?#].*)?$",
        "100\\.6[4-9]\\.[0-9]+\\.[0-9]+\\.?([:/?#].*)?$",
        "100\\.[7-9][0-9]\\.[0-9]+\\.[0-9]+\\.?([:/?#].*)?$",
        "100\\.1[0-1][0-9]\\.[0-9]+\\.[0-9]+\\.?([:/?#].*)?$",
        "100\\.12[0-7]\\.[0-9]+\\.[0-9]+\\.?([:/?#].*)?$",
        "\\[f[cd][0-9a-f][0-9a-f]:[^\\]]*\\]([:/?#].*)?$",
        "\\[ff[0-9a-f][0-9a-f]:[^\\]]*\\]([:/?#].*)?$",
        "22[4-9]\\.[0-9]+\\.[0-9]+\\.[0-9]+\\.?([:/?#].*)?$",
        "2[3-5][0-9]\\.[0-9]+\\.[0-9]+\\.[0-9]+\\.?([:/?#].*)?$",
        "\\[::ffff:[^\\]]*\\]([:/?#].*)?$",
        "\\[0+:0+:0+:0+:0+:ffff:[^\\]]*\\]([:/?#].*)?$",
    ]

    /// Compiles the active Shared Media policy into a WebKit Content Blocker JSON string.
    ///
    /// Rule ordering guarantees:
    /// 1. Default-deny rules appear before `ignore-previous-rules` allowlist entries.
    /// 2. `.publicOnly` cleartext and non-public-host block rules appear after allowlist
    ///    `ignore-previous-rules` entries so untrusted face whitelists cannot bypass SSRF guards.
    /// 3. Explicit `preferences.blockedDomains` block rules appear last so user blocklists always win.
    public static func buildJSON(
        face: ObjectMediaFace?,
        endpointPolicy: EndpointSecurityPolicy,
        preferences: SharedMediaPreferences
    ) -> String {
        let rules = buildRules(
            face: face,
            endpointPolicy: endpointPolicy,
            preferences: preferences
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes, .sortedKeys]
        guard let data = try? encoder.encode(rules),
              let json = String(data: data, encoding: .utf8) else {
            return failClosedFallbackJSON
        }
        return json
    }

    /// Deterministic cache identifier for `WKContentRuleListStore` keyed by the exact
    /// compiled JSON payload so any change to `face`, `endpointPolicy`, or `preferences`
    /// triggers recompilation and rule-list replacement.
    public static func ruleListIdentifier(
        face: ObjectMediaFace?,
        endpointPolicy: EndpointSecurityPolicy,
        preferences: SharedMediaPreferences
    ) -> String {
        let json = buildJSON(
            face: face,
            endpointPolicy: endpointPolicy,
            preferences: preferences
        )
        return "linkpoint.sharedmedia.rules.\(fnv1a64Hex(json))"
    }

    private static func buildRules(
        face: ObjectMediaFace?,
        endpointPolicy: EndpointSecurityPolicy,
        preferences: SharedMediaPreferences
    ) -> [Rule] {
        guard preferences.enabled else {
            return [makeRule(urlFilter: ".*", actionType: "block")]
        }

        let hasFaceWhitelist = face?.whitelistEnabled == true
        let faceWhitelist = face?.whitelist ?? []
        if hasFaceWhitelist, faceWhitelist.isEmpty {
            return [makeRule(urlFilter: ".*", actionType: "block")]
        }

        var rules: [Rule] = []
        let hasUserAllowlist = !preferences.allowedDomains.isEmpty
        let hasAllowlist = hasUserAllowlist || hasFaceWhitelist

        if hasAllowlist {
            // Default-deny all HTTP(S) and WebSocket network requests before allowlist exceptions.
            rules.append(makeRule(urlFilter: "^https?://", actionType: "block"))
            rules.append(makeRule(urlFilter: "^wss?://", actionType: "block"))

            let effectivePatterns: [String]
            if hasUserAllowlist && hasFaceWhitelist {
                effectivePatterns = intersectAllowlists(
                    userAllowed: preferences.allowedDomains,
                    faceWhitelist: faceWhitelist
                )
            } else if hasUserAllowlist {
                effectivePatterns = preferences.allowedDomains
            } else {
                effectivePatterns = faceWhitelist
            }

            for pattern in effectivePatterns {
                let filters = urlFilters(
                    forPattern: pattern,
                    allowCleartextForLocalOnly: endpointPolicy.allowsLocal
                )
                for filter in filters {
                    rules.append(makeRule(urlFilter: filter, actionType: "ignore-previous-rules"))
                }
            }
        } else if endpointPolicy.allowsLocal {
            // Local grids still block remote cleartext HTTP/WS while permitting local targets.
            rules.append(makeRule(urlFilter: "^http://", actionType: "block"))
            rules.append(makeRule(urlFilter: "^ws://", actionType: "block"))
            for prefix in httpCleartextPrefixes {
                for suffix in nonPublicHostSuffixes {
                    rules.append(
                        makeRule(
                            urlFilter: prefix + suffix,
                            actionType: "ignore-previous-rules"
                        )
                    )
                }
            }
        }

        if !endpointPolicy.allowsLocal {
            // Placed after any allowlist `ignore-previous-rules` so `.publicOnly` cannot be bypassed.
            rules.append(makeRule(urlFilter: "^http://", actionType: "block"))
            rules.append(makeRule(urlFilter: "^ws://", actionType: "block"))
            for suffix in nonPublicHostSuffixes {
                rules.append(makeRule(urlFilter: anySchemePrefix + suffix, actionType: "block"))
            }
        }

        // Explicit user blocklist rules always appear last so they override all allowlists.
        for pattern in preferences.blockedDomains {
            for filter in urlFilters(forPattern: pattern, allowCleartextForLocalOnly: false) {
                rules.append(makeRule(urlFilter: filter, actionType: "block"))
            }
        }

        return rules
    }

    private static func makeRule(urlFilter: String, actionType: String) -> Rule {
        Rule(
            trigger: Trigger(urlFilter: urlFilter, resourceType: allResourceTypes),
            action: Action(type: actionType)
        )
    }

    private static func intersectAllowlists(
        userAllowed: [String],
        faceWhitelist: [String]
    ) -> [String] {
        var result: [String] = []
        var seen: Set<String> = []

        func appendIfUnique(_ pattern: String) {
            if let normalized = SharedMediaDomainMatcher.normalizePattern(pattern),
               seen.insert(normalized).inserted {
                result.append(normalized)
            }
        }

        for pattern in userAllowed {
            if let sample = syntheticSampleUrl(forPattern: pattern),
               faceWhitelist.contains(where: { SharedMediaDomainMatcher.matches(url: sample, pattern: $0) }) {
                appendIfUnique(pattern)
            }
        }
        for pattern in faceWhitelist {
            if let sample = syntheticSampleUrl(forPattern: pattern),
               userAllowed.contains(where: { SharedMediaDomainMatcher.matches(url: sample, pattern: $0) }) {
                appendIfUnique(pattern)
            }
        }
        return result
    }

    private static func syntheticSampleUrl(forPattern rawPattern: String) -> URL? {
        guard let normalized = SharedMediaDomainMatcher.normalizePattern(rawPattern) else {
            return nil
        }
        let scheme: String
        let remainder: String
        if normalized.contains("://") {
            let parts = normalized.components(separatedBy: "://")
            guard parts.count == 2, !parts[0].isEmpty else { return nil }
            scheme = parts[0]
            remainder = parts[1]
        } else {
            scheme = "https"
            remainder = normalized
        }

        let hostPart: String
        let pathPart: String
        if let slash = remainder.firstIndex(of: "/") {
            hostPart = String(remainder[..<slash])
            pathPart = String(remainder[slash...]).replacingOccurrences(of: "*", with: "item")
        } else {
            hostPart = remainder
            pathPart = "/"
        }

        let cleanHost: String
        if hostPart == "*" {
            cleanHost = "example.com"
        } else if hostPart.hasPrefix("*.") {
            cleanHost = "sub." + String(hostPart.dropFirst(2))
        } else if hostPart.hasPrefix(".") {
            cleanHost = String(hostPart.dropFirst())
        } else {
            cleanHost = hostPart.replacingOccurrences(of: "*", with: "sub")
        }

        return URL(string: "\(scheme)://\(cleanHost)\(pathPart)")
    }

    private static func urlFilters(
        forPattern rawPattern: String,
        allowCleartextForLocalOnly: Bool
    ) -> [String] {
        guard let normalized = SharedMediaDomainMatcher.normalizePattern(rawPattern),
              normalized.utf8.allSatisfy({ $0 < 128 }) else {
            return []
        }

        let explicitScheme: String?
        let remainder: String
        if normalized.contains("://") {
            let parts = normalized.components(separatedBy: "://")
            guard parts.count == 2, !parts[0].isEmpty else { return [] }
            explicitScheme = parts[0]
            remainder = parts[1]
        } else {
            explicitScheme = nil
            remainder = normalized
        }

        let rawHostPart: String
        let pathPart: String?
        if let slashIndex = remainder.firstIndex(of: "/") {
            rawHostPart = String(remainder[..<slashIndex])
            pathPart = String(remainder[slashIndex...])
        } else {
            rawHostPart = remainder
            pathPart = nil
        }

        let strippedHost = stripPortFromHostPattern(rawHostPart)
        guard let hostRegex = buildHostRegex(strippedHost) else {
            return []
        }

        let pathRegex: String
        if let pathPart, !pathPart.isEmpty {
            let escapedPath = escapeGlobToWebKitRegex(pathPart, wildcard: ".*")
            if pathPart.hasSuffix("*") {
                pathRegex = "(:[0-9]+)?" + escapedPath + "$"
            } else {
                pathRegex = "(:[0-9]+)?" + escapedPath + "([?#].*)?$"
            }
        } else {
            pathRegex = "([:/?#].*)?$"
        }

        let schemePrefixes: [String]
        if let explicitScheme {
            let escapedScheme = escapeLiteralToWebKitRegex(explicitScheme)
            if allowCleartextForLocalOnly
                && (explicitScheme == "http" || explicitScheme == "ws")
                && !isLocalHostPattern(strippedHost) {
                return []
            }
            schemePrefixes = ["^\(escapedScheme)://([^/@]*@)?"]
        } else if allowCleartextForLocalOnly {
            if isLocalHostPattern(strippedHost) {
                schemePrefixes = ["^https?://([^/@]*@)?", "^wss?://([^/@]*@)?"]
            } else {
                schemePrefixes = ["^https://([^/@]*@)?", "^wss://([^/@]*@)?"]
            }
        } else {
            schemePrefixes = [anySchemePrefix]
        }

        return schemePrefixes.compactMap { prefix in
            let full = prefix + hostRegex + pathRegex
            return full.utf8.allSatisfy { $0 < 128 } ? full : nil
        }
    }

    private static func stripPortFromHostPattern(_ hostPattern: String) -> String {
        guard !hostPattern.hasPrefix("["),
              let colonIndex = hostPattern.lastIndex(of: ":") else {
            return hostPattern
        }
        let portPart = hostPattern[hostPattern.index(after: colonIndex)...]
        if !portPart.isEmpty, portPart.allSatisfy(\.isNumber) {
            return String(hostPattern[..<colonIndex])
        }
        return hostPattern
    }

    private static func buildHostRegex(_ rawHostPattern: String) -> String? {
        var pattern = rawHostPattern.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        while pattern.hasSuffix(".") {
            pattern.removeLast()
        }
        guard !pattern.isEmpty else { return nil }

        if pattern == "*" {
            return "[^/?#]+"
        }
        if pattern.hasPrefix("*.") {
            let suffix = String(pattern.dropFirst(2))
            guard !suffix.isEmpty else { return nil }
            return "[^/?#]+\\." + escapeGlobToWebKitRegex(suffix, wildcard: "[^/?#]*") + "\\.?"
        }
        if pattern.hasPrefix(".") {
            let suffix = String(pattern.dropFirst())
            guard !suffix.isEmpty else { return nil }
            return "([^/?#]+\\.)?" + escapeGlobToWebKitRegex(suffix, wildcard: "[^/?#]*") + "\\.?"
        }
        if pattern.hasPrefix("[") && pattern.hasSuffix("]") {
            return escapeLiteralToWebKitRegex(pattern)
        }
        if pattern.contains("*") {
            return escapeGlobToWebKitRegex(pattern, wildcard: "[^/?#]*") + "\\.?"
        }
        return escapeLiteralToWebKitRegex(pattern) + "\\.?"
    }

    private static func isLocalHostPattern(_ rawHostPattern: String) -> Bool {
        let normalized = EndpointSecurityPolicy.normalizedHost(rawHostPattern)
        if normalized == "localhost"
            || normalized.hasSuffix(".localhost")
            || normalized.hasSuffix(".local") {
            return true
        }
        if EndpointSecurityPolicy.isLoopbackHost(normalized)
            || EndpointSecurityPolicy.isIpv4MappedIpv6Literal(normalized) {
            return true
        }
        if let v4 = EndpointSecurityPolicy.parseIpv4(normalized) {
            return EndpointSecurityPolicy.isDisallowedIpv4(v4)
        }
        if normalized.contains(":"),
           let v6 = EndpointSecurityPolicy.parseIpv6(normalized) {
            return EndpointSecurityPolicy.isDisallowedIpv6(v6)
        }
        return false
    }

    private static func escapeGlobToWebKitRegex(_ text: String, wildcard: String) -> String {
        var out = ""
        out.reserveCapacity(text.count * 2)
        for ch in text {
            if ch == "*" {
                out.append(wildcard)
            } else {
                appendEscapedRegexChar(ch, to: &out)
            }
        }
        return out
    }

    private static func escapeLiteralToWebKitRegex(_ text: String) -> String {
        var out = ""
        out.reserveCapacity(text.count * 2)
        for ch in text {
            appendEscapedRegexChar(ch, to: &out)
        }
        return out
    }

    private static func appendEscapedRegexChar(_ ch: Character, to out: inout String) {
        switch ch {
        case "\\", ".", "+", "?", "^", "$", "(", ")", "[", "]", "{", "}", "|", "*":
            out.append("\\")
            out.append(ch)
        default:
            out.append(ch)
        }
    }

    private static func fnv1a64Hex(_ input: String) -> String {
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in input.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 1_099_511_628_211
        }
        return String(format: "%016llx", hash)
    }
}

/// Observable Shared Media store owning user preferences and the `GridWebStoreRegistry`
/// lifecycle state machine for per-grid `WKWebsiteDataStore` isolation.
@MainActor
@Observable
public final class SharedMediaStore {
    public static let preferencesDefaultsKey = "linkpoint.sharedMedia.preferences.v1"
    public static let knownGridsDefaultsKey = "linkpoint.sharedMedia.knownGrids.v1"

    public private(set) var preferences: SharedMediaPreferences
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var registry: GridWebStoreRegistry

    public var liveViewCount: Int {
        registry.liveViews.count
    }

    public var knownGridKeys: Set<String> {
        registry.knownGridKeys
    }

    public init(
        defaults: UserDefaults = .standard,
        osMajorVersion: Int = ProcessInfo.processInfo.operatingSystemVersion.majorVersion,
        identifiedStoreAvailable: Bool = true
    ) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.preferencesDefaultsKey),
           let decoded = try? JSONDecoder().decode(SharedMediaPreferences.self, from: data) {
            self.preferences = decoded
        } else {
            self.preferences = .default
        }
        let persistedGrids = Set(defaults.stringArray(forKey: Self.knownGridsDefaultsKey) ?? [])
        let mode = GridWebDataStorePolicy.mode(
            osMajorVersion: osMajorVersion,
            identifiedStoreAvailable: identifiedStoreAvailable
        )
        self.registry = GridWebStoreRegistry(
            mode: mode,
            knownGridKeys: persistedGrids
        )
    }

    // MARK: - Preferences

    public func setEnabled(_ enabled: Bool) {
        guard preferences.enabled != enabled else { return }
        preferences.enabled = enabled
        persistPreferences()
    }

    public func setAutoplayEnabled(_ enabled: Bool) {
        guard preferences.autoplayEnabled != enabled else { return }
        preferences.autoplayEnabled = enabled
        persistPreferences()
    }

    @discardableResult
    public func addAllowedDomain(_ raw: String) -> Bool {
        guard let normalized = SharedMediaDomainMatcher.normalizePattern(raw),
              !preferences.allowedDomains.contains(normalized) else {
            return false
        }
        preferences.allowedDomains.append(normalized)
        preferences.allowedDomains.sort()
        persistPreferences()
        return true
    }

    public func removeAllowedDomain(_ pattern: String) {
        preferences.allowedDomains.removeAll { $0 == pattern }
        persistPreferences()
    }

    @discardableResult
    public func addBlockedDomain(_ raw: String) -> Bool {
        guard let normalized = SharedMediaDomainMatcher.normalizePattern(raw),
              !preferences.blockedDomains.contains(normalized) else {
            return false
        }
        preferences.blockedDomains.append(normalized)
        preferences.blockedDomains.sort()
        persistPreferences()
        return true
    }

    public func removeBlockedDomain(_ pattern: String) {
        preferences.blockedDomains.removeAll { $0 == pattern }
        persistPreferences()
    }

    // MARK: - GridWebStoreRegistry lifecycle

    func attach(
        viewID: String,
        gridKey: String,
        purpose: GridWebDataStorePolicy.Purpose = .gridContent
    ) -> [GridWebDataStorePolicy.Action] {
        let actions = registry.attach(viewID: viewID, gridKey: gridKey, purpose: purpose)
        persistKnownGrids()
        return actions
    }

    func bindFailed(viewID: String) -> [GridWebDataStorePolicy.Action] {
        let actions = registry.bindFailed(viewID: viewID)
        persistKnownGrids()
        return actions
    }

    func detach(viewID: String) -> [GridWebDataStorePolicy.Action] {
        let actions = registry.detach(viewID: viewID)
        persistKnownGrids()
        return actions
    }

    func gridSwitched(to gridKey: String) -> [GridWebDataStorePolicy.Action] {
        let actions = registry.gridSwitched(to: gridKey)
        persistKnownGrids()
        return actions
    }

    func clearGrid(_ gridKey: String) -> [GridWebDataStorePolicy.Action] {
        let actions = registry.clearGrid(gridKey)
        persistKnownGrids()
        return actions
    }

    func clearAllGrids() -> [GridWebDataStorePolicy.Action] {
        let actions = registry.clearAllGrids()
        persistKnownGrids()
        return actions
    }

    func handleSceneDidEnterBackground() -> [GridWebDataStorePolicy.Action] {
        registry.sceneDidEnterBackground()
    }

    func handleMemoryWarning() -> [GridWebDataStorePolicy.Action] {
        registry.memoryWarning()
    }

    func liveViewCount(forGridKey gridKey: String) -> Int {
        registry.liveViewCount(forGridKey: gridKey)
    }

    func isPendingDeletion(_ gridKey: String) -> Bool {
        registry.isPendingDeletion(gridKey)
    }

    private func persistPreferences() {
        if let data = try? JSONEncoder().encode(preferences) {
            defaults.set(data, forKey: Self.preferencesDefaultsKey)
        }
    }

    private func persistKnownGrids() {
        defaults.set(registry.knownGridKeys.sorted(), forKey: Self.knownGridsDefaultsKey)
    }
}

/// RLVa touch-block notice for Shared Media (mirror cycle 747,
/// landed cycle 754; Android 4e9eea69
/// `SharedMediaRecovery.touchBlockedNotice`).
///
/// A known finite reach limit is shown; an unknown, non-finite, or
/// negative limit must never render as a fabricated "0 m" — it uses
/// the distance-free notice instead. Android previously coalesced
/// `maxDistanceMeters ?: 0f`, so an unknown limit read as a real
/// zero-metre limit; iOS had no touch notice at all (no touch-reach
/// seam in `SharedMediaSheetView`), so this policy lands ahead of
/// host wiring rather than faking a call site.
///
/// Labels are verbatim pending Localizable.xcstrings catalog keys,
/// matching the s1513 keyword-settings precedent.
public enum SharedMediaTouchNoticePolicy {
    /// The reach limit worth showing, or `nil` when the limit is
    /// unknown / non-finite / negative. Negative zero normalizes
    /// to plain zero so it never renders as "-0.0 m".
    private static func knownDistanceMeters(
        _ maxDistanceMeters: Float?
    ) -> Float? {
        guard let distance = maxDistanceMeters,
              distance.isFinite,
              distance >= 0 else {
            return nil
        }
        return distance == 0 ? 0 : distance
    }

    public static func notice(maxDistanceMeters: Float?) -> String {
        if let distance = knownDistanceMeters(maxDistanceMeters) {
            return String(
                format: "Touch is blocked by RLVa beyond %.1f m.",
                Double(distance)
            )
        }
        return "Touch is blocked by RLVa at this distance."
    }
}
