// Linkpoint for iOS — Shared Media URL security policy, domain allowlist/blocklist
// matching, user preferences, and per-grid WKWebsiteDataStore registry store.
//
// Pure Foundation + Observation (no UIKit/WebKit) so both the Xcode app target and
// SwiftPM `LinkpointCore` unit tests verify every security and lifecycle rule.

import Foundation
#if canImport(FoundationXML)
    import FoundationXML
#endif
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

// MARK: - Parcel Video, Ephemeral Shared Media & Audio Policy

/// Navigation bar style for Shared Media prim faces (Firestorm / Second Life
/// `ObjectMedia` `controls` field: 0 = Standard, 1 = Mini).
public enum SharedMediaNavBarStyle: Int, Equatable, Hashable, Sendable, CaseIterable {
    case standard = 0
    case mini = 1
    case none = 2

    public static func fromObjectMediaCode(_ code: Int?) -> SharedMediaNavBarStyle {
        switch code {
        case 1:
            return .mini
        case 2:
            return .none
        default:
            return .standard
        }
    }

    public var showsFullNavigation: Bool {
        self == .standard
    }

    public var showsCompactNavigation: Bool {
        self == .mini
    }
}

/// Classification of a validated parcel or prim media URL for in-app playback.
public enum ParcelMediaContentKind: Equatable, Hashable, Sendable {
    case directVideo
    case webPage

    private static let directVideoExtensions: Set<String> = [
        "m3u8",
        "mp4",
        "m4v",
        "mov",
    ]

    private static let directVideoMimeTypes: Set<String> = [
        "application/vnd.apple.mpegurl",
        "application/x-mpegurl",
        "video/mp4",
        "video/quicktime",
        "video/x-m4v",
    ]

    /// Routes direct video streams (`HLS`, `MP4`, `MOV`) to `AVPlayerViewController`
    /// and all other HTTPS URLs to the sandboxed `WKWebView` sheet.
    public static func classify(url: URL, mimeType: String? = nil) -> ParcelMediaContentKind {
        if let mimeType {
            let normalizedMime = mimeType
                .split(separator: ";")
                .first
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() } ?? ""
            if directVideoMimeTypes.contains(normalizedMime) {
                return .directVideo
            }
        }
        let ext = url.pathExtension.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if directVideoExtensions.contains(ext) {
            return .directVideo
        }
        return .webPage
    }
}

/// Host allowlist / blocklist matcher supporting exact hosts (`example.com`)
/// and subdomain wildcards (`*.example.com`).
public enum SharedMediaHostMatcher {
    /// Normalizes a user-entered host pattern (strips scheme/path if pasted,
    /// lowercases, trims whitespace and trailing dots).
    public static func normalizePattern(_ raw: String) -> String? {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return nil }
        if trimmed.contains("://"), let url = URL(string: trimmed), let host = url.host {
            trimmed = host.lowercased()
        } else if let slashIndex = trimmed.firstIndex(of: "/") {
            trimmed = String(trimmed[..<slashIndex])
        }
        if let colonIndex = trimmed.firstIndex(of: ":"), !trimmed.hasPrefix("[") {
            trimmed = String(trimmed[..<colonIndex])
        }
        while trimmed.hasSuffix(".") {
            trimmed.removeLast()
        }
        guard !trimmed.isEmpty else { return nil }
        return trimmed
    }

    public static func normalizePatterns(_ rawList: [String]) -> [String] {
        var seen: Set<String> = []
        var result: [String] = []
        for raw in rawList {
            guard let normalized = normalizePattern(raw), !seen.contains(normalized) else {
                continue
            }
            seen.insert(normalized)
            result.append(normalized)
        }
        return result
    }

    public static func host(_ host: String, matchesPattern rawPattern: String) -> Bool {
        let normalizedHost = EndpointSecurityPolicy.normalizedHost(host)
        guard !normalizedHost.isEmpty, let pattern = normalizePattern(rawPattern) else {
            return false
        }
        if pattern.hasPrefix("*.") {
            let suffix = String(pattern.dropFirst(2))
            guard !suffix.isEmpty else { return false }
            return normalizedHost == suffix || normalizedHost.hasSuffix(".\(suffix)")
        }
        return normalizedHost == pattern
    }

    public static func host(_ host: String, matchesAny patterns: [String]) -> Bool {
        patterns.contains { Self.host(host, matchesPattern: $0) }
    }
}

/// Per-face media metadata returned by the Second Life `ObjectMedia` capability.
public struct SharedMediaFaceEntry: Equatable, Hashable, Sendable {
    public let faceIndex: Int
    public let currentUrl: String
    public let homeUrl: String
    public let autoPlay: Bool
    public let autoLoop: Bool
    public let autoScale: Bool
    public let autoZoom: Bool
    public let widthPixels: Int
    public let heightPixels: Int
    public let controls: SharedMediaNavBarStyle
    public let firstClickInteract: Bool
    public let permsInteract: Int
    public let permsControl: Int
    public let whitelistEnable: Bool
    public let whitelist: [String]

    public init(
        faceIndex: Int,
        currentUrl: String = "",
        homeUrl: String = "",
        autoPlay: Bool = false,
        autoLoop: Bool = false,
        autoScale: Bool = true,
        autoZoom: Bool = false,
        widthPixels: Int = 1024,
        heightPixels: Int = 1024,
        controls: SharedMediaNavBarStyle = .standard,
        firstClickInteract: Bool = true,
        permsInteract: Int = 0,
        permsControl: Int = 0,
        whitelistEnable: Bool = false,
        whitelist: [String] = []
    ) {
        self.faceIndex = faceIndex
        self.currentUrl = currentUrl
        self.homeUrl = homeUrl
        self.autoPlay = autoPlay
        self.autoLoop = autoLoop
        self.autoScale = autoScale
        self.autoZoom = autoZoom
        self.widthPixels = widthPixels
        self.heightPixels = heightPixels
        self.controls = controls
        self.firstClickInteract = firstClickInteract
        self.permsInteract = permsInteract
        self.permsControl = permsControl
        self.whitelistEnable = whitelistEnable
        self.whitelist = whitelist
    }

    /// Best starting URL advertised by the prim face (`currentUrl` falling back to `homeUrl`).
    public var preferredUrl: String? {
        let current = currentUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        if !current.isEmpty { return current }
        let home = homeUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        return home.isEmpty ? nil : home
    }

    /// Home URL advertised by the prim face (`homeUrl` falling back to `currentUrl`).
    public var resolvedHomeUrl: String? {
        let home = homeUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        if !home.isEmpty { return home }
        let current = currentUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        return current.isEmpty ? nil : current
    }
}

/// Complete `ObjectMedia` capability response for an in-world prim or HUD object.
public struct ObjectMediaRecord: Equatable, Hashable, Sendable {
    public let objectId: UUID
    public let mediaVersion: String
    public let faces: [SharedMediaFaceEntry]

    public init(
        objectId: UUID,
        mediaVersion: String = "",
        faces: [SharedMediaFaceEntry]
    ) {
        self.objectId = objectId
        self.mediaVersion = mediaVersion
        self.faces = faces
    }

    /// Resolves the face record for `faceIndex`, or optionally falls back to the
    /// first face carrying a media URL (useful for HUD attachments where taps
    /// default to face 0).
    public func face(at faceIndex: Int, fallbackToFirstWithUrl: Bool = false) -> SharedMediaFaceEntry? {
        if let exact = faces.first(where: { $0.faceIndex == faceIndex && $0.preferredUrl != nil }) {
            return exact
        }
        if fallbackToFirstWithUrl {
            return faces.first(where: { $0.preferredUrl != nil })
        }
        return faces.first(where: { $0.faceIndex == faceIndex })
    }
}

/// Additional `ObjectMedia` LLSD codec helpers for `ObjectMediaRecord` decoding.
extension ObjectMediaLlsdCodec {
    public static let capabilityKey = capabilityName

    /// Parses an `ObjectMedia` LLSD XML response into an `ObjectMediaRecord`.
    public static func parseResponse(from data: Data, fallbackObjectId: UUID) -> ObjectMediaRecord? {
        guard !data.isEmpty else { return nil }
        let delegate = ObjectMediaXmlParserDelegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        guard parser.parse() else { return nil }

        guard case .map(let rootMap) = delegate.rootValue else {
            return nil
        }

        let objectId = rootMap["object_id"].flatMap(\.uuidValue) ?? fallbackObjectId
        let mediaVersion = rootMap["media_version"]?.stringValue ?? ""

        var faces: [SharedMediaFaceEntry] = []
        if case .array(let faceValues) = rootMap["object_media_data"] {
            for (index, item) in faceValues.enumerated() {
                guard case .map(let faceMap) = item else { continue }
                let currentUrl = faceMap["current_url"]?.stringValue ?? ""
                let homeUrl = faceMap["home_url"]?.stringValue ?? ""
                let autoPlay = faceMap["auto_play"]?.boolValue ?? false
                let autoLoop = faceMap["auto_loop"]?.boolValue ?? false
                let autoScale = faceMap["auto_scale"]?.boolValue ?? true
                let autoZoom = faceMap["auto_zoom"]?.boolValue ?? false
                let widthPixels = faceMap["width_pixels"]?.intValue ?? 1024
                let heightPixels = faceMap["height_pixels"]?.intValue ?? 1024
                let controls = SharedMediaNavBarStyle.fromObjectMediaCode(faceMap["controls"]?.intValue)
                let firstClickInteract = faceMap["first_click_interact"]?.boolValue ?? true
                let permsInteract = faceMap["perms_interact"]?.intValue ?? 0
                let permsControl = faceMap["perms_control"]?.intValue ?? 0
                let whitelistEnable = faceMap["whitelist_enable"]?.boolValue ?? false
                var whitelist: [String] = []
                if case .array(let wlItems) = faceMap["whitelist"] {
                    whitelist = wlItems.compactMap(\.stringValue).filter { !$0.isEmpty }
                }
                faces.append(
                    SharedMediaFaceEntry(
                        faceIndex: index,
                        currentUrl: currentUrl,
                        homeUrl: homeUrl,
                        autoPlay: autoPlay,
                        autoLoop: autoLoop,
                        autoScale: autoScale,
                        autoZoom: autoZoom,
                        widthPixels: widthPixels,
                        heightPixels: heightPixels,
                        controls: controls,
                        firstClickInteract: firstClickInteract,
                        permsInteract: permsInteract,
                        permsControl: permsControl,
                        whitelistEnable: whitelistEnable,
                        whitelist: whitelist
                    )
                )
            }
        }

        return ObjectMediaRecord(
            objectId: objectId,
            mediaVersion: mediaVersion,
            faces: faces
        )
    }

    private enum XmlLlsdNode {
        case map([String: XmlLlsdNode])
        case array([XmlLlsdNode])
        case string(String)
        case integer(Int)
        case boolean(Bool)
        case uuid(UUID)
        case undef

        var stringValue: String? {
            switch self {
            case .string(let s): return s
            case .uuid(let u): return u.uuidString.lowercased()
            default: return nil
            }
        }

        var intValue: Int? {
            switch self {
            case .integer(let i): return i
            case .boolean(let b): return b ? 1 : 0
            case .string(let s): return Int(s)
            default: return nil
            }
        }

        var boolValue: Bool? {
            switch self {
            case .boolean(let b): return b
            case .integer(let i): return i != 0
            case .string(let s):
                let lower = s.lowercased()
                if lower == "true" || lower == "1" { return true }
                if lower == "false" || lower == "0" { return false }
                return nil
            default: return nil
            }
        }

        var uuidValue: UUID? {
            switch self {
            case .uuid(let u): return u
            case .string(let s): return UUID(uuidString: s)
            default: return nil
            }
        }
    }

    private enum XmlLlsdParserContainer {
        case map([String: XmlLlsdNode], pendingKey: String?)
        case array([XmlLlsdNode])
    }

    private final class ObjectMediaXmlParserDelegate: NSObject, XMLParserDelegate {
        var rootValue: XmlLlsdNode?
        private var stack: [XmlLlsdParserContainer] = []
        private var currentText = ""

        func parser(
            _ parser: XMLParser,
            didStartElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?,
            attributes attributeDict: [String: String] = [:]
        ) {
            let tag = elementName.lowercased()
            currentText = ""
            switch tag {
            case "map":
                stack.append(.map([:], pendingKey: nil))
            case "array":
                stack.append(.array([]))
            default:
                break
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            currentText += string
        }

        func parser(
            _ parser: XMLParser,
            didEndElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?
        ) {
            let tag = elementName.lowercased()
            let trimmed = currentText.trimmingCharacters(in: .whitespacesAndNewlines)
            defer {
                currentText = ""
            }

            switch tag {
            case "llsd":
                break
            case "key":
                if case .map(let dict, _)? = stack.last {
                    stack[stack.count - 1] = .map(dict, pendingKey: trimmed)
                }
            case "map":
                if case .map(let dict, _) = stack.popLast() {
                    insert(.map(dict))
                }
            case "array":
                if case .array(let list) = stack.popLast() {
                    insert(.array(list))
                }
            case "string", "uri":
                insert(.string(currentText))
            case "integer":
                insert(.integer(Int(trimmed) ?? 0))
            case "boolean":
                let isTrue = trimmed == "1" || trimmed.lowercased() == "true"
                insert(.boolean(isTrue))
            case "uuid":
                if let uuid = UUID(uuidString: trimmed) {
                    insert(.uuid(uuid))
                } else {
                    insert(.undef)
                }
            case "undef":
                insert(.undef)
            default:
                break
            }
        }

        private func insert(_ node: XmlLlsdNode) {
            guard !stack.isEmpty else {
                rootValue = node
                return
            }
            switch stack[stack.count - 1] {
            case .map(var dict, let pendingKey):
                if let key = pendingKey {
                    dict[key] = node
                }
                stack[stack.count - 1] = .map(dict, pendingKey: nil)
            case .array(var list):
                list.append(node)
                stack[stack.count - 1] = .array(list)
            }
        }
    }
}

/// Active web Shared Media target presented in `HudOverlaySlot.sharedMedia`.
public struct SharedMediaTarget: Identifiable, Equatable, Hashable, Sendable {
    public let id: UUID
    public let title: String
    public let currentUrl: URL
    public let homeUrl: URL
    public let verifiedHost: String
    public let navBarStyle: SharedMediaNavBarStyle
    public let objectId: UUID?
    public let localId: Int64?
    public let faceIndex: Int?
    public let source: ParcelMediaUrlSource

    public init(
        id: UUID = UUID(),
        title: String,
        currentUrl: URL,
        homeUrl: URL? = nil,
        verifiedHost: String,
        navBarStyle: SharedMediaNavBarStyle = .standard,
        objectId: UUID? = nil,
        localId: Int64? = nil,
        faceIndex: Int? = nil,
        source: ParcelMediaUrlSource
    ) {
        self.id = id
        self.title = title
        self.currentUrl = currentUrl
        self.homeUrl = homeUrl ?? currentUrl
        self.verifiedHost = verifiedHost
        self.navBarStyle = navBarStyle
        self.objectId = objectId
        self.localId = localId
        self.faceIndex = faceIndex
        self.source = source
    }
}

/// Active direct video stream target presented in `ParcelVideoPlayerSheetView`.
public struct ParcelVideoTarget: Identifiable, Equatable, Hashable, Sendable {
    public let id: UUID
    public let title: String
    public let url: URL
    public let verifiedHost: String
    public let source: ParcelMediaUrlSource

    public init(
        id: UUID = UUID(),
        title: String,
        url: URL,
        verifiedHost: String,
        source: ParcelMediaUrlSource = .parcelMedia
    ) {
        self.id = id
        self.title = title
        self.url = url
        self.verifiedHost = verifiedHost
        self.source = source
    }
}

/// Prompt displayed when domain filtering blocks an untrusted HTTPS host so the
/// resident can choose Allow Once, Allow Domain, or Open Externally.
public struct SharedMediaApprovalPrompt: Identifiable, Equatable, Hashable, Sendable {
    public let id: UUID
    public let title: String
    public let url: URL
    public let host: String
    public let source: ParcelMediaUrlSource
    public let navBarStyle: SharedMediaNavBarStyle
    public let homeUrl: URL?
    public let objectId: UUID?
    public let localId: Int64?
    public let faceIndex: Int?

    public init(
        id: UUID = UUID(),
        title: String,
        url: URL,
        host: String,
        source: ParcelMediaUrlSource,
        navBarStyle: SharedMediaNavBarStyle = .standard,
        homeUrl: URL? = nil,
        objectId: UUID? = nil,
        localId: Int64? = nil,
        faceIndex: Int? = nil
    ) {
        self.id = id
        self.title = title
        self.url = url
        self.host = host
        self.source = source
        self.navBarStyle = navBarStyle
        self.homeUrl = homeUrl
        self.objectId = objectId
        self.localId = localId
        self.faceIndex = faceIndex
    }
}

/// Pure-Swift audio mute & volume coordination between `SoundAudioSettings`,
/// `MediaAudioState`, parcel video, and Shared Media.
public enum SharedMediaAudioPolicy {
    /// Effective `AVPlayer.volume` for parcel video playback in `[0.0, 1.0]`.
    /// Returns `0.0` when `SoundAudioSettings.mainMuted` or `videoMuted` is true.
    static func effectiveVideoVolume(
        settings: SoundAudioSettings,
        mediaState: MediaAudioState = .gained,
        videoMuted: Bool = false
    ) -> Float {
        let safe = settings.clamped()
        if safe.mainMuted || videoMuted {
            return 0.0
        }
        let focusScale = mediaState.volumeScale.isFinite
            ? min(max(mediaState.volumeScale, 0.0), 1.0)
            : 0.0
        let product = Double(safe.mainVolume) * Double(safe.parcelStreamVolume) * focusScale
        guard product.isFinite else { return 0.0 }
        return Float(min(max(product, 0.0), 1.0))
    }

    /// Whether Shared Media web audio output must be muted.
    /// Enabling `SoundAudioSettings.mainMuted` always forces mute.
    static func isSharedMediaMuted(
        settings: SoundAudioSettings,
        sheetMuted: Bool
    ) -> Bool {
        settings.mainMuted || sheetMuted
    }
}

/// Pure-Swift HUD overlay & inset coordinator binding `HudOverlayState`,
/// `WorldToolInsetSurface.sharedMediaSheet`, `ModalOverlaySurfaces`, and
/// `WorldHudSlotArchitecture` for Shared Media.
enum SharedMediaOverlayCoordinator {
    static let insetSurface: WorldToolInsetSurface = .sharedMediaSheet

    static func overlayState(
        activeTool: HudToolSlot?,
        hasSelectedPick: Bool,
        camControlsExpanded: Bool = false,
        hasSharedMediaTarget: Bool
    ) -> HudOverlayState {
        var state = HudOverlayState(
            activeTool: activeTool,
            hasSelectedPick: hasSelectedPick,
            camControlsExpanded: camControlsExpanded
        )
        state = state.setSharedMediaTarget(present: hasSharedMediaTarget)
        return state
    }

    static func modalSurfaces(
        hasSelectedPick: Bool,
        hasSharedMediaTarget: Bool,
        snapshotPreviewShown: Bool = false
    ) -> ModalOverlaySurfaces {
        var surfaces = ModalOverlaySurfaces()
        surfaces.selectedPick = hasSelectedPick
        surfaces.sharedMediaTarget = hasSharedMediaTarget
        surfaces.snapshotPreviewShown = snapshotPreviewShown
        return surfaces
    }

    static func anySheetOrPickExpanded(
        camControlsExpanded: Bool,
        activeToolPresent: Bool,
        pickPresent: Bool,
        sharedMediaPresent: Bool
    ) -> Bool {
        WorldHudSlotArchitecture.anySheetOrPickExpanded(
            camControlsExpanded: camControlsExpanded,
            activeToolPresent: activeToolPresent,
            pickPresent: pickPresent,
            sharedMediaPresent: sharedMediaPresent
        )
    }
}
