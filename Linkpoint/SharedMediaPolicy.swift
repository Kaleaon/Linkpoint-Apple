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
