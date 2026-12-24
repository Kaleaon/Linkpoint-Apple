// SlurlParser.swift — SLurl + coordinate parsing, iOS shell-side
// mirror (mirror cycle 74, 2026-12-02).
//
// Mirrors `core/tools/SlurlParser.kt` + `SlurlDestination` from
// Linkpoint-Android remote main 9fc18230 (Merge PR #4,
// 2026-12-02T19:23:16Z; parent cb2c91d2, tree d451ccf20ad5a5c4c2890678ce10e66672903d84)
// — blob f7bc67808c29c96a9247809cf05f33bb62a702c9, SHA-verified by
// recomputation. The parser is a pure-Swift translation of the
// Kotlin original, which is itself modeled after the official
// viewer's `llslurl.cpp` — no SLurl form is invented here, and no
// form the trunk accepts is dropped.
//
// BASE FOLLOW-UP (recorded, not done here): the parser lives in
// Linkpoint-Android's core module (`app.linkpoint.core.tools`),
// not in linkpoint-base commonMain. If the SLurl parser lands in
// base commonMain, this file becomes a thin shell wrapper around
// the core export — the two spellings (`SlurlDestination`,
// `SlurlParser`) would collide with the core export and must be
// renamed first (same name-collision pin as the XR seam, cycle
// 71). Do NOT touch base-seed from this leg (U-67 in flight there).
//
// iOS parameters honoured: pure value types, Foundation only —
// no UI, no network, no entitlements. The parser never decides
// what the app DOES with a destination; the deep-link store
// (SessionBridge.handleExternalSlurl) owns that.
//
// Translation pins (D74.1–D74.5, see docs/SLURL-IOS.md):
// - D74.1 region alphabet: Kotlin `\w` is ASCII-only
//   ([A-Za-z0-9_]); ICU `\w` (what NSRegularExpression uses) is
//   Unicode, so the Swift check spells the ASCII class out
//   explicitly — a region with a non-ASCII letter is rejected on
//   both sides.
// - D74.2 percent-decoding is a manual byte scan (Kotlin's
//   `decodePercentUtf8`), NOT Foundation's
//   `removingPercentEncoding` — the manual scan rejects a
//   dangling `%`, a non-hex pair, and invalid UTF-8 exactly as
//   the trunk does.
// - D74.3 `roundToInt` is `floor(x + 0.5)` (ties toward +inf),
//   with saturation to `Int.max`/`Int.min` for out-of-range
//   doubles — Swift's `Int(Double)` traps on overflow, Kotlin's
//   `toInt()` saturates, so the guard is load-bearing, not style.
// - D74.4 Kotlin's `split('/')` keeps empty segments; Swift's
//   `split(separator:)` drops them by default — every segment
//   split here passes `omittingEmptySubsequences: false`, so
//   `Ahern//30` is rejected on both sides.
// - D74.5 there is no iOS `normalizeStart` equivalent: the
//   parser only ever emits well-formed `uri:Region&x&y&z`
//   strings (region matches the alphabet, coords clamped), and
//   the core LoginClient validates the start at login.
//
// UNVERIFIED-ON-APPLE: no Xcode compile here — Apple proof pending.

import Foundation

/// Parsed destination from a Second Life / OpenSim SLurl
/// (`secondlife://`, `sl://`, `hop://`,
/// `https://maps.secondlife.com/secondlife/`), a
/// `uri:Region&x&y&z` login start location, or a `Region/x/y/z` /
/// plain region string. Mirrors `SlurlDestination`
/// (SlurlParser.kt:14-27, 9fc18230).
struct SlurlDestination: Equatable, Hashable {
    let region: String
    let x: Int
    let y: Int
    let z: Int
    let gridHost: String?

    init(
        region: String,
        x: Int = SlurlParser.defaultX,
        y: Int = SlurlParser.defaultY,
        z: Int = SlurlParser.defaultZ,
        gridHost: String? = nil
    ) {
        self.region = region
        self.x = x
        self.y = y
        self.z = z
        self.gridHost = gridHost
    }

    /// Login `start` parameter format, mirroring
    /// `SlurlDestination.toStartLocationUri()` — validated through
    /// the core's `LoginClient.normalizeStart` on Android; on iOS
    /// the core LoginClient validates it at login (D74.5).
    func toStartLocationUri() -> String {
        "uri:\(region)&\(x)&\(y)&\(z)"
    }

    func toDisplayLabel() -> String {
        "\(region) (\(x), \(y), \(z))"
    }

    func toCoordinatePath() -> String {
        "\(region)/\(x)/\(y)/\(z)"
    }
}

/// Parsed Viewer URI (`secondlife:///app/...` or `sl:///app/...`) covering
/// teleport, worldmap, agent, group, parcel, chat, and objectim namespaces.
enum ViewerUri: Equatable, Hashable, Sendable {
    enum AgentAction: String, Equatable, Hashable, Sendable {
        case about
        case inspect
        case im
        case completename
        case displayname
        case username
        case mention
        case pay
        case offerteleport
        case requestfriend
    }

    enum GroupAction: String, Equatable, Hashable, Sendable {
        case about
        case inspect
        case show
    }

    enum ParcelAction: String, Equatable, Hashable, Sendable {
        case about
        case inspect
    }

    enum ExperienceAction: String, Equatable, Hashable, Sendable {
        case profile
        case about
        case inspect
    }

    case teleport(SlurlDestination)
    case worldmap(SlurlDestination)
    case agent(id: UUID, action: AgentAction)
    case group(id: UUID, action: GroupAction)
    case parcel(id: UUID, action: ParcelAction)
    case experience(id: UUID, action: ExperienceAction)
    case chat(channel: Int32, message: String)
    case objectIm(
        id: UUID,
        name: String?,
        ownerId: UUID?,
        groupOwned: Bool,
        slurl: String?
    )
}

/// Pure-Swift SLurl and coordinate string parser, mirroring
/// `SlurlParser` (SlurlParser.kt:32-262, 9fc18230).
enum SlurlParser {
    static let defaultX = 128
    static let defaultY = 128
    static let defaultZ = 30
    static let minXY = 0
    static let maxXY = 255
    static let minZ = 0
    static let maxZ = 4095

    /// Region alphabet, mirroring `REGION_NAME_REGEX`
    /// (`[\w .'-]{1,64}`) — spelled out explicitly because
    /// Kotlin `\w` is ASCII-only while ICU `\w` is Unicode
    /// (D74.1).
    private static let regionAlphabet = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_ .'-")
    private static let maxRegionLength = 64

    /// Host authority (`[ipv6]` | hostname, optional `:port`),
    /// mirroring `HOST_AUTHORITY_REGEX`.
    private static let hostAuthorityRegex: NSRegularExpression = {
        do {
            return try NSRegularExpression(
                pattern: #"^(\[[0-9a-fA-F:]+\]|[A-Za-z0-9.-]+)(:\d{1,5})?$"#
            )
        } catch {
            preconditionFailure("Invalid host authority regex: \(error)")
        }
    }()

    private static let webSlurlHosts: Set<String> = [
        "maps.secondlife.com",
        "slurl.com",
        "www.slurl.com",
    ]

    /// Strictly parses explicit SLurl link schemes
    /// (`secondlife://`, `sl://`, `hop://`,
    /// `http(s)://maps.secondlife.com/secondlife/`,
    /// `http(s)://(www.)slurl.com/secondlife/`). Rejects plain
    /// region names so external deep links and link interceptors
    /// only trigger on genuine SLurl links. Mirrors
    /// `SlurlParser.parseUrl` (SlurlParser.kt:56-86).
    static func parseUrl(_ rawUrl: String) -> SlurlDestination? {
        let url = rawUrl.trimmingCharacters(in: .whitespaces)
        if url.isEmpty { return nil }
        let stripped = stripQueryAndFragment(url)
        let lower = stripped.lowercased()

        if lower.hasPrefix("secondlife://") {
            return parseViewerScheme(String(stripped.dropFirst("secondlife://".count)))
        }
        if lower.hasPrefix("sl://") {
            return parseViewerScheme(String(stripped.dropFirst("sl://".count)))
        }
        if lower.hasPrefix("hop://") {
            return parseHopScheme(String(stripped.dropFirst("hop://".count)))
        }
        if lower.hasPrefix("https://") {
            return parseWebMapScheme(String(stripped.dropFirst("https://".count)))
        }
        if lower.hasPrefix("http://") {
            return parseWebMapScheme(String(stripped.dropFirst("http://".count)))
        }
        return nil
    }

    /// Parses Second Life Viewer URIs under `secondlife:///app/` or
    /// `sl:///app/` for `teleport`, `worldmap`, `agent`, `group`,
    /// `parcel`, `chat`, and `objectim` namespaces. Rejects malformed
    /// UUIDs, unknown namespaces, invalid actions, and malformed
    /// percent-encoding.
    static func parseViewerUri(_ rawUrl: String) -> ViewerUri? {
        let trimmed = rawUrl.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return nil }

        // Strip fragment (#...) while keeping query (?...) for objectim metadata.
        let withoutFragment: String
        if let hashIndex = trimmed.firstIndex(of: "#") {
            withoutFragment = String(trimmed[..<hashIndex])
        } else {
            withoutFragment = trimmed
        }

        let lower = withoutFragment.lowercased()
        let body: String
        if lower.hasPrefix("secondlife://") {
            body = String(withoutFragment.dropFirst("secondlife://".count))
        } else if lower.hasPrefix("sl://") {
            body = String(withoutFragment.dropFirst("sl://".count))
        } else {
            return nil
        }

        let pathPart: String
        let queryPart: String?
        if let queryIndex = body.firstIndex(of: "?") {
            pathPart = String(body[..<queryIndex])
            queryPart = String(body[body.index(after: queryIndex)...])
        } else {
            pathPart = body
            queryPart = nil
        }

        let normalizedApp = pathPart.drop(while: { $0 == "/" })
        guard normalizedApp.lowercased().hasPrefix("app/") else { return nil }
        let afterApp = normalizedApp.dropFirst("app/".count)
        guard !afterApp.isEmpty else { return nil }

        let namespaceEnd = afterApp.firstIndex(of: "/") ?? afterApp.endIndex
        let namespace = String(afterApp[..<namespaceEnd]).lowercased()
        guard namespaceEnd < afterApp.endIndex else { return nil }
        let remainder = String(afterApp[afterApp.index(after: namespaceEnd)...])

        switch namespace {
        case "teleport":
            let clean = remainder.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            if clean.isEmpty { return nil }
            guard let dest = parseRegionSegments(
                clean.split(separator: "/", omittingEmptySubsequences: false).map(String.init),
                gridHost: nil
            ) else { return nil }
            return .teleport(dest)

        case "worldmap":
            let clean = remainder.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            if clean.isEmpty { return nil }
            guard let dest = parseRegionSegments(
                clean.split(separator: "/", omittingEmptySubsequences: false).map(String.init),
                gridHost: nil
            ) else { return nil }
            return .worldmap(dest)

        case "agent":
            return parseAgentViewerUri(remainder)

        case "group":
            return parseGroupViewerUri(remainder)

        case "parcel":
            return parseParcelViewerUri(remainder)

        case "experience":
            return parseExperienceViewerUri(remainder)

        case "chat":
            return parseChatViewerUri(remainder)

        case "objectim":
            return parseObjectImViewerUri(remainder, query: queryPart)

        default:
            return nil
        }
    }

    private static func parseAgentViewerUri(_ remainder: String) -> ViewerUri? {
        let clean = remainder.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if clean.isEmpty { return nil }
        let segments = clean.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard segments.count == 1 || segments.count == 2,
              let id = parseStrictUuid(segments[0]) else { return nil }
        if segments.count == 1 {
            return .agent(id: id, action: .about)
        }
        guard let action = ViewerUri.AgentAction(rawValue: segments[1].lowercased()) else {
            return nil
        }
        return .agent(id: id, action: action)
    }

    private static func parseGroupViewerUri(_ remainder: String) -> ViewerUri? {
        let clean = remainder.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if clean.isEmpty { return nil }
        let segments = clean.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard segments.count == 1 || segments.count == 2,
              let id = parseStrictUuid(segments[0]) else { return nil }
        if segments.count == 1 {
            return .group(id: id, action: .about)
        }
        guard let action = ViewerUri.GroupAction(rawValue: segments[1].lowercased()) else {
            return nil
        }
        return .group(id: id, action: action)
    }

    private static func parseParcelViewerUri(_ remainder: String) -> ViewerUri? {
        let clean = remainder.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if clean.isEmpty { return nil }
        let segments = clean.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard segments.count == 1 || segments.count == 2,
              let id = parseStrictUuid(segments[0]) else { return nil }
        if segments.count == 1 {
            return .parcel(id: id, action: .about)
        }
        guard let action = ViewerUri.ParcelAction(rawValue: segments[1].lowercased()) else {
            return nil
        }
        return .parcel(id: id, action: action)
    }

    private static func parseExperienceViewerUri(_ remainder: String) -> ViewerUri? {
        let clean = remainder.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if clean.isEmpty { return nil }
        let segments = clean.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard segments.count == 1 || segments.count == 2,
              let id = parseStrictUuid(segments[0]) else { return nil }
        if segments.count == 1 {
            return .experience(id: id, action: .profile)
        }
        guard let action = ViewerUri.ExperienceAction(rawValue: segments[1].lowercased()) else {
            return nil
        }
        return .experience(id: id, action: action)
    }

    private static func parseChatViewerUri(_ remainder: String) -> ViewerUri? {
        guard let slash = remainder.firstIndex(of: "/"),
              slash != remainder.startIndex,
              remainder.index(after: slash) != remainder.endIndex else { return nil }
        let channelToken = String(remainder[..<slash])
        guard let channel = Int32(channelToken) else { return nil }
        let rawMessage = String(remainder[remainder.index(after: slash)...])
        guard !rawMessage.isEmpty,
              let decoded = decodePercentUtf8(rawMessage),
              !decoded.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        return .chat(channel: channel, message: decoded)
    }

    private static func parseObjectImViewerUri(_ remainder: String, query: String?) -> ViewerUri? {
        let clean = remainder.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if clean.isEmpty { return nil }
        let segments = clean.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard segments.count == 1, let id = parseStrictUuid(segments[0]) else { return nil }

        var name: String?
        var ownerId: UUID?
        var groupOwned = false
        var slurl: String?

        if let query, !query.isEmpty {
            for pair in query.split(separator: "&", omittingEmptySubsequences: true) {
                let parts = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
                let key = String(parts[0]).lowercased()
                let rawValue = parts.count > 1 ? String(parts[1]) : ""
                guard let decodedValue = decodePercentUtf8(rawValue) else { return nil }
                switch key {
                case "name":
                    let trimmed = decodedValue.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty { name = trimmed }
                case "owner":
                    let trimmed = decodedValue.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty {
                        guard let parsedOwner = parseStrictUuid(trimmed) else { return nil }
                        ownerId = parsedOwner
                    }
                case "groupowned":
                    let normalized = decodedValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    groupOwned = (normalized == "true" || normalized == "1")
                case "slurl":
                    let trimmed = decodedValue.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty { slurl = trimmed }
                default:
                    break
                }
            }
        }

        return .objectIm(
            id: id,
            name: name,
            ownerId: ownerId,
            groupOwned: groupOwned,
            slurl: slurl
        )
    }

    private static func parseStrictUuid(_ token: String) -> UUID? {
        guard token.count == 36 else { return nil }
        return UUID(uuidString: token)
    }

    /// Parses any SLurl link supported by `parseUrl`,
    /// `uri:Region&x&y&z` login start URIs, `Region/x/y/z`
    /// coordinate strings, and plain region names. Mirrors
    /// `SlurlParser.parse` (SlurlParser.kt:92-113).
    static func parse(_ rawInput: String) -> SlurlDestination? {
        let input = rawInput.trimmingCharacters(in: .whitespaces)
        if input.isEmpty { return nil }

        if let dest = parseUrl(input) { return dest }

        if input.lowercased().hasPrefix("uri:") {
            return parseStartUri(String(input.dropFirst(4)))
        }

        // Reject any other URI schemes (e.g. https://example.com,
        // javascript:, mailto:) rather than misinterpreting them
        // as region names.
        if input.contains(":") { return nil }

        let clean = stripQueryAndFragment(input)
            .trimmingCharacters(in: .whitespaces)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if clean.isEmpty { return nil }
        return parseRegionSegments(
            clean.split(separator: "/", omittingEmptySubsequences: false).map(String.init),
            gridHost: nil
        )
    }

    /// Maps a known SLurl/hop grid authority to a built-in grid
    /// key, if recognized. Mirrors `SlurlParser.matchKnownGridKey`
    /// (SlurlParser.kt:115-126). All four keys exist in the iOS
    /// grid list (SessionBridge.grids: agni / aditi / osgrid /
    /// kitely), so a match always resolves on this shell.
    static func matchKnownGridKey(_ gridHost: String?) -> String? {
        guard var host = gridHost?
            .split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false).first
            .map(String.init)?
            .trimmingCharacters(in: .whitespaces)
            .lowercased(),
            !host.isEmpty
        else { return nil }
        if host.hasSuffix(".") {
            host.removeLast()
        }
        guard !host.isEmpty,
              !host.split(separator: ".", omittingEmptySubsequences: false).contains(where: { $0.isEmpty })
        else { return nil }

        if matchesDomain(host, "osgrid.org") { return "osgrid" }
        if matchesDomain(host, "kitely.com") { return "kitely" }
        if matchesDomain(host, "aditi.lindenlab.com") { return "aditi" }
        if matchesDomain(host, "agni.lindenlab.com") || matchesDomain(host, "secondlife.com") { return "agni" }
        return nil
    }

    private static func matchesDomain(_ host: String, _ domain: String) -> Bool {
        host == domain || host.hasSuffix(".\(domain)")
    }

    private static func parseViewerScheme(_ body: String) -> SlurlDestination? {
        let trimmed = body.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return nil }

        // Handle secondlife:///app/... and secondlife://app/...
        let normalizedApp = trimmed.drop(while: { $0 == "/" })
        if normalizedApp.lowercased().hasPrefix("app/") {
            let afterApp = normalizedApp.dropFirst("app/".count)
            let locationRemainder: Substring?
            if afterApp.lowercased().hasPrefix("teleport/") {
                locationRemainder = afterApp.dropFirst("teleport/".count)
            } else if afterApp.lowercased().hasPrefix("worldmap/") {
                locationRemainder = afterApp.dropFirst("worldmap/".count)
            } else {
                return nil
            }
            guard let remainder = locationRemainder else { return nil }
            let clean = remainder.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            if clean.isEmpty { return nil }
            return parseRegionSegments(
                clean.split(separator: "/", omittingEmptySubsequences: false).map(String.init),
                gridHost: nil
            )
        }

        let clean = String(normalizedApp).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if clean.isEmpty { return nil }
        let segments = clean.split(separator: "/", omittingEmptySubsequences: false).map(String.init)

        // Support grid-qualified viewer SLurls like
        // secondlife://util.aditi.lindenlab.com/secondlife/Region/x/y/z
        if segments.count >= 3,
           segments[1].lowercased() == "secondlife",
           isHostAuthority(segments[0]),
           segments[0].contains(".") {
            return parseRegionSegments(Array(segments.dropFirst(2)), gridHost: segments[0])
        }

        return parseRegionSegments(segments, gridHost: nil)
    }

    private static func parseHopScheme(_ body: String) -> SlurlDestination? {
        guard let slash = body.firstIndex(of: "/"),
              slash != body.startIndex,
              body.index(after: slash) != body.endIndex
        else { return nil }
        let host = String(body[..<slash]).trimmingCharacters(in: .whitespaces)
        if !isHostAuthority(host) { return nil }

        let remainder = String(body[body.index(after: slash)...])
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if remainder.isEmpty { return nil }

        if remainder.lowercased().hasPrefix("app/") {
            let afterApp = remainder.dropFirst("app/".count)
            let locationRemainder: Substring?
            if afterApp.lowercased().hasPrefix("teleport/") {
                locationRemainder = afterApp.dropFirst("teleport/".count)
            } else if afterApp.lowercased().hasPrefix("worldmap/") {
                locationRemainder = afterApp.dropFirst("worldmap/".count)
            } else {
                return nil
            }
            guard let remainder = locationRemainder else { return nil }
            let clean = remainder.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            if clean.isEmpty { return nil }
            return parseRegionSegments(
                clean.split(separator: "/", omittingEmptySubsequences: false).map(String.init),
                gridHost: host
            )
        }

        return parseRegionSegments(
            remainder.split(separator: "/", omittingEmptySubsequences: false).map(String.init),
            gridHost: host
        )
    }

    private static func parseWebMapScheme(_ body: String) -> SlurlDestination? {
        guard let slash = body.firstIndex(of: "/"),
              slash != body.startIndex,
              body.index(after: slash) != body.endIndex
        else { return nil }
        let host = String(body[..<slash]).split(separator: ":", maxSplits: 1).first
            .map(String.init)?.lowercased() ?? ""
        if !webSlurlHosts.contains(host) { return nil }

        let path = String(body[body.index(after: slash)...])
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let prefix = "secondlife/"
        if !path.lowercased().hasPrefix(prefix) { return nil }
        let remainder = String(path.dropFirst(prefix.count))
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if remainder.isEmpty { return nil }
        return parseRegionSegments(
            remainder.split(separator: "/", omittingEmptySubsequences: false).map(String.init),
            gridHost: nil
        )
    }

    private static func parseStartUri(_ body: String) -> SlurlDestination? {
        let trimmed = stripQueryAndFragment(body).trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return nil }
        let parts = trimmed.split(separator: "&", omittingEmptySubsequences: false).map(String.init)
        if parts.count != 1 && parts.count != 4 { return nil }
        return parseRegionSegments(parts, gridHost: nil)
    }

    private static func parseRegionSegments(_ segments: [String], gridHost: String?) -> SlurlDestination? {
        if segments.isEmpty || segments.count > 4 { return nil }
        if segments.contains(where: { $0.isEmpty }) { return nil }

        guard let decodedRegion = decodePercentUtf8(segments[0])?
            .trimmingCharacters(in: .whitespaces),
            isValidRegionName(decodedRegion)
        else { return nil }

        let x: Int
        if segments.count >= 2 {
            guard let parsed = parseCoordinate(segments[1]) else { return nil }
            x = min(max(parsed, minXY), maxXY)
        } else {
            x = defaultX
        }
        let y: Int
        if segments.count >= 3 {
            guard let parsed = parseCoordinate(segments[2]) else { return nil }
            y = min(max(parsed, minXY), maxXY)
        } else {
            y = defaultY
        }
        let z: Int
        if segments.count >= 4 {
            guard let parsed = parseCoordinate(segments[3]) else { return nil }
            z = min(max(parsed, minZ), maxZ)
        } else {
            z = defaultZ
        }

        return SlurlDestination(region: decodedRegion, x: x, y: y, z: z, gridHost: gridHost)
    }

    /// Region-name rule, mirroring `REGION_NAME_REGEX`
    /// (`[\w .'-]{1,64}`) with the ASCII `\w` spelled out (D74.1).
    private static func isValidRegionName(_ name: String) -> Bool {
        if name.isEmpty || name.count > maxRegionLength { return false }
        return name.unicodeScalars.allSatisfy { regionAlphabet.contains($0) }
    }

    private static func isHostAuthority(_ host: String) -> Bool {
        let range = NSRange(host.startIndex ..< host.endIndex, in: host)
        return hostAuthorityRegex.firstMatch(in: host, range: range) != nil
    }

    private static func parseCoordinate(_ token: String) -> Int? {
        let s = token.trimmingCharacters(in: .whitespaces)
        if s.isEmpty { return nil }
        if let int = Int(s) { return int }
        guard let dbl = Double(s), dbl.isFinite else { return nil }
        // Kotlin `roundToInt` is floor(x + 0.5) (ties toward +inf),
        // and Kotlin's `toInt()` saturates where Swift's
        // `Int(Double)` traps — the saturation guard is
        // load-bearing (D74.3).
        if dbl >= Double(Int.max) { return Int.max }
        if dbl <= Double(Int.min) { return Int.min }
        return Int(floor(dbl + 0.5))
    }

    private static func stripQueryAndFragment(_ value: String) -> String {
        var v = value
        if let i = v.firstIndex(of: "?") { v = String(v[..<i]) }
        if let i = v.firstIndex(of: "#") { v = String(v[..<i]) }
        return v
    }

    /// Strict percent-decoding, mirroring Kotlin's
    /// `decodePercentUtf8`: a dangling `%`, a non-hex pair, or
    /// invalid UTF-8 all fail (D74.2). A manual byte scan, not
    /// Foundation's `removingPercentEncoding`.
    private static func decodePercentUtf8(_ value: String) -> String? {
        if !value.contains("%") { return value }
        var bytes = [UInt8]()
        bytes.reserveCapacity(value.utf8.count)
        let chars = Array(value)
        var i = 0
        while i < chars.count {
            let ch = chars[i]
            if ch == "%" {
                if i + 2 >= chars.count { return nil }
                guard let hi = chars[i + 1].hexDigitValue,
                      let lo = chars[i + 2].hexDigitValue
                else { return nil }
                bytes.append(UInt8(hi * 16 + lo))
                i += 3
            } else {
                bytes.append(contentsOf: String(ch).utf8)
                i += 1
            }
        }
        // Strict UTF-8: String(bytes:encoding:) returns nil on
        // malformed input, matching Kotlin's REPORT decoder.
        return String(bytes: bytes, encoding: .utf8)
    }
}

// MARK: - Hop tour share/import codec (c986, landed s1854)

/// Visit lifecycle state of a stop inside a `HopItinerary`.
/// Mirrors Android `HopStopStatus`.
enum HopStopStatus: String, Equatable, Hashable, Sendable {
    case pending = "PENDING"
    case visited = "VISITED"
    case deferred = "DEFERRED"
}

/// A single destination stop inside a persistent multi-stop
/// `HopItinerary`. Mirrors Android `HopItineraryStop`; the default
/// `slurl` is the canonical SLURL for the region/coords, as on Android.
struct HopItineraryStop: Equatable, Hashable, Sendable {
    let id: String
    let title: String
    let regionName: String
    let x: Int
    let y: Int
    let z: Int
    let slurl: String
    let gridScope: String
    let landmarkAssetId: String?
    let status: HopStopStatus
    let visitedAtMs: Int64?

    init(
        id: String = UUID().uuidString.lowercased(),
        title: String,
        regionName: String,
        x: Int = SlurlParser.defaultX,
        y: Int = SlurlParser.defaultY,
        z: Int = SlurlParser.defaultZ,
        slurl: String? = nil,
        gridScope: String = "",
        landmarkAssetId: String? = nil,
        status: HopStopStatus = .pending,
        visitedAtMs: Int64? = nil
    ) {
        self.id = id
        self.title = title
        self.regionName = regionName
        self.x = x
        self.y = y
        self.z = z
        self.slurl = slurl ?? HopTourShareCodec.canonicalSlurl(
            regionName: regionName, x: x, y: y, z: z
        )
        self.gridScope = gridScope
        self.landmarkAssetId = landmarkAssetId
        self.status = status
        self.visitedAtMs = visitedAtMs
    }
}

/// A persistent multi-stop hop itinerary. Mirrors Android
/// `HopItinerary`, including the pending-then-deferred
/// `nextActionableStop` retry rule for full venues.
struct HopItinerary: Equatable, Hashable, Sendable {
    let id: String
    let name: String
    let stops: [HopItineraryStop]
    let createdAtMs: Int64
    let updatedAtMs: Int64

    init(
        id: String = UUID().uuidString.lowercased(),
        name: String,
        stops: [HopItineraryStop] = [],
        createdAtMs: Int64 = 0,
        updatedAtMs: Int64 = 0
    ) {
        self.id = id
        self.name = name
        self.stops = stops
        self.createdAtMs = createdAtMs
        self.updatedAtMs = updatedAtMs
    }

    var visitedCount: Int { stops.filter { $0.status == .visited }.count }
    var deferredCount: Int { stops.filter { $0.status == .deferred }.count }
    var pendingCount: Int { stops.filter { $0.status == .pending }.count }
    var isCompleted: Bool {
        !stops.isEmpty && stops.allSatisfy { $0.status == .visited }
    }

    /// First pending stop, or if none remain the first deferred stop
    /// so full venues can be retried. Nil when neither exists.
    var nextActionableStop: HopItineraryStop? {
        stops.first { $0.status == .pending }
            ?? stops.first { $0.status == .deferred }
    }
}

/// Decoded representation of a shared multi-stop hop tour (from QR or
/// plain-text SLURL list). Mirrors Android `DecodedHopTour`.
struct DecodedHopTour: Equatable, Hashable, Sendable {
    let name: String
    let stops: [HopItineraryStop]
}

/// Pure encoder/parser for sharing and importing multi-stop hop tours
/// via compact QR URI payloads (`linkpoint://tour?name=...&s=...`) and
/// plain-text multi-line SLURL lists. Mirrors Android
/// `HopTourShareCodec` byte-for-byte where the formats are observable:
/// field separator `~`, stop separator `;`, Java URLEncoder component
/// encoding with `+` rewritten to `%20`, and the 2,200-byte QR cap.
enum HopTourShareCodec {
    static let maxQrPayloadBytes = 2_200
    static let maxImportStops = 64
    static let defaultTourName = "Shared Hop Tour"

    private static let schemeLinkpoint = "linkpoint"
    private static let hostTour = "tour"
    private static let fieldSeparator = "~"
    private static let stopSeparator = ";"

    private static let slurlRegex = makeRegex(#"(?:secondlife|sl|hop|https?)://\S+"#)
    private static let regionCoordsRegex = makeRegex(#"^[^/]+/\d+(?:/\d+(?:/\d+)?)?$"#)
    private static let leadingBulletRegex = makeRegex(#"^\s*(?:\d+[.)]\s*|[-*•]\s*)"#)

    private static func makeRegex(_ pattern: String) -> NSRegularExpression {
        do {
            return try NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
        } catch {
            preconditionFailure("Invalid hop-tour regex: \(error)")
        }
    }

    /// Formats a canonical SLURL (`secondlife://...`, or
    /// `hop://<gridHost>/...` when a grid host is given) for a stop.
    /// Blank region yields the empty string; coords clamp to the
    /// SlurlParser ranges; spaces in the region become `%20`.
    static func canonicalSlurl(
        regionName: String,
        x: Int = SlurlParser.defaultX,
        y: Int = SlurlParser.defaultY,
        z: Int = SlurlParser.defaultZ,
        gridHost: String? = nil
    ) -> String {
        let cleanRegion = trimmed(regionName)
        if cleanRegion.isEmpty { return "" }
        let cx = clamp(x, SlurlParser.minXY, SlurlParser.maxXY)
        let cy = clamp(y, SlurlParser.minXY, SlurlParser.maxXY)
        let cz = clamp(z, SlurlParser.minZ, SlurlParser.maxZ)
        let encodedRegion = cleanRegion.replacingOccurrences(of: " ", with: "%20")
        let host = gridHost.map(trimmed).flatMap { $0.isEmpty ? nil : $0 }
        if let host {
            return "hop://\(host)/\(encodedRegion)/\(cx)/\(cy)/\(cz)"
        }
        return "secondlife://\(encodedRegion)/\(cx)/\(cy)/\(cz)"
    }

    /// Human-readable plain-text SLURL bundle for clipboard sharing:
    /// a `# <name>` header then numbered `Title - SLURL` lines. A stop
    /// with a blank stored SLURL re-derives its canonical one, using
    /// its grid scope as host only when it looks like a host (contains
    /// `.` or `:`), exactly as Android does.
    static func encodePlainText(_ itinerary: HopItinerary) -> String {
        let title = nonEmpty(trimmed(itinerary.name)) ?? defaultTourName
        var lines = ["# \(title)"]
        for (index, stop) in itinerary.stops.enumerated() {
            let stored = trimmed(stop.slurl)
            let slurl = stored.isEmpty
                ? canonicalSlurl(
                    regionName: stop.regionName,
                    x: stop.x,
                    y: stop.y,
                    z: stop.z,
                    gridHost: (stop.gridScope.contains(".") || stop.gridScope.contains(":"))
                        ? stop.gridScope : nil
                )
                : stored
            let label = nonEmpty(trimmed(stop.title)) ?? trimmed(stop.regionName)
            lines.append("\(index + 1). \(label) - \(slurl)")
        }
        return lines.joined(separator: "\n")
    }

    /// Compact `linkpoint://tour?...` QR payload, or nil when the
    /// itinerary has no valid stops or the payload exceeds
    /// `maxQrPayloadBytes` UTF-8 bytes. At most `maxImportStops`
    /// stops are encoded; blank-region stops are skipped.
    static func encodeQrPayload(_ itinerary: HopItinerary) -> String? {
        if itinerary.stops.isEmpty { return nil }
        let cleanName = nonEmpty(sanitizeComponent(itinerary.name)) ?? defaultTourName
        var encodedStops: [String] = []
        for stop in itinerary.stops.prefix(maxImportStops) {
            let region = sanitizeComponent(stop.regionName)
            if region.isEmpty { continue }
            let title = nonEmpty(sanitizeComponent(stop.title)) ?? region
            let fields = [
                encodePart(region),
                String(clamp(stop.x, SlurlParser.minXY, SlurlParser.maxXY)),
                String(clamp(stop.y, SlurlParser.minXY, SlurlParser.maxXY)),
                String(clamp(stop.z, SlurlParser.minZ, SlurlParser.maxZ)),
                encodePart(title),
                encodePart(sanitizeComponent(stop.gridScope)),
            ]
            encodedStops.append(fields.joined(separator: fieldSeparator))
        }
        if encodedStops.isEmpty { return nil }
        let payload = "\(schemeLinkpoint)://\(hostTour)?name=\(encodeQuery(cleanName))"
            + "&s=\(encodedStops.joined(separator: stopSeparator))"
        if payload.utf8.count > maxQrPayloadBytes { return nil }
        return payload
    }

    /// Decodes a `linkpoint://tour?...` QR URI payload, or nil if
    /// invalid. Rejects control characters, a foreign scheme/host,
    /// userinfo, an explicit port, a fragment, a missing/blank query,
    /// and any query pair without a non-empty key. Malformed stops
    /// (fewer than 4 fields, blank region) are skipped, not fatal;
    /// non-numeric coords fall back to the SlurlParser defaults.
    static func decodeQrUri(_ raw: String) -> DecodedHopTour? {
        let trimmedRaw = trimmed(raw)
        if !trimmedRaw.lowercased().hasPrefix("\(schemeLinkpoint)://") { return nil }
        if trimmedRaw.unicodeScalars.contains(where: {
            CharacterSet.controlCharacters.contains($0)
        }) { return nil }
        guard let components = URLComponents(string: trimmedRaw),
              components.scheme?.lowercased() == schemeLinkpoint,
              components.host?.lowercased() == hostTour,
              components.user == nil,
              components.password == nil,
              components.port == nil,
              components.fragment == nil,
              let rawQuery = components.percentEncodedQuery,
              !trimmed(rawQuery).isEmpty
        else { return nil }

        var params: [String: String] = [:]
        for pair in rawQuery.split(separator: "&", omittingEmptySubsequences: false) {
            if pair.isEmpty { continue }
            guard let eq = pair.firstIndex(of: "="),
                  pair.distance(from: pair.startIndex, to: eq) > 0,
                  let key = decodeQuery(String(pair[..<eq]))
            else { return nil }
            params[key] = String(pair[pair.index(after: eq)...])
        }

        let name = params["name"].flatMap(decodeQuery).map(trimmed)
            .flatMap(nonEmpty) ?? defaultTourName
        guard let rawStops = params["s"], !trimmed(rawStops).isEmpty else { return nil }
        var stops: [HopItineraryStop] = []
        for token in rawStops.split(
            separator: Character(stopSeparator), omittingEmptySubsequences: false
        ) {
            if stops.count >= maxImportStops { break }
            if trimmed(String(token)).isEmpty { continue }
            let parts = token.split(
                separator: Character(fieldSeparator), omittingEmptySubsequences: false
            ).map(String.init)
            if parts.count < 4 { continue }
            guard let region = decodePart(parts[0]).map(trimmed).flatMap(nonEmpty)
            else { continue }
            let x = coord(parts[1], SlurlParser.minXY, SlurlParser.maxXY, SlurlParser.defaultX)
            let y = coord(parts[2], SlurlParser.minXY, SlurlParser.maxXY, SlurlParser.defaultY)
            let z = coord(parts[3], SlurlParser.minZ, SlurlParser.maxZ, SlurlParser.defaultZ)
            let title = (parts.count > 4 ? decodePart(parts[4]) : nil)
                .map(trimmed).flatMap(nonEmpty) ?? region
            let gridScope = (parts.count > 5 ? decodePart(parts[5]) : nil)
                .map(trimmed) ?? ""
            let gridHost = (gridScope.contains(".") || gridScope.contains(":"))
                ? gridScope : nil
            stops.append(HopItineraryStop(
                title: title,
                regionName: region,
                x: x,
                y: y,
                z: z,
                slurl: canonicalSlurl(regionName: region, x: x, y: y, z: z, gridHost: gridHost),
                gridScope: gridScope
            ))
        }
        if stops.isEmpty { return nil }
        return DecodedHopTour(name: name, stops: stops)
    }

    /// Decodes either a `linkpoint://tour?...` QR URI or a plain-text
    /// multi-line SLURL list (optional `#` tour header, then numbered
    /// or plain `Title - SLURL` lines, or bare `Region/x/y/z` lines).
    /// Nil when no valid SLURL stops are found. Only the first `#`
    /// header names the tour; later headers are ignored.
    static func decode(_ raw: String) -> DecodedHopTour? {
        let trimmedRaw = trimmed(raw)
        if trimmedRaw.isEmpty { return nil }
        if trimmedRaw.lowercased().hasPrefix("\(schemeLinkpoint)://\(hostTour)") {
            return decodeQrUri(trimmedRaw)
        }

        var tourName: String?
        var stops: [HopItineraryStop] = []
        for rawLine in trimmedRaw.split(separator: "\n", omittingEmptySubsequences: false) {
            if stops.count >= maxImportStops { break }
            let line = trimmed(String(rawLine))
            if line.isEmpty { continue }
            if line.hasPrefix("#") {
                if tourName == nil {
                    let candidate = trimmed(String(line.dropFirst()))
                    if !candidate.isEmpty { tourName = candidate }
                }
                continue
            }

            let nsLine = line as NSString
            let match = slurlRegex.firstMatch(
                in: line, range: NSRange(location: 0, length: nsLine.length)
            )
            let candidateUrl: String
            if let match {
                candidateUrl = trimTrailing(
                    nsLine.substring(with: match.range), characters: ",;)]"
                )
            } else {
                let stripped = trimmed(replaceMatches(leadingBulletRegex, in: line, with: ""))
                if !fullMatch(regionCoordsRegex, stripped) { continue }
                candidateUrl = stripped
            }
            guard let dest = SlurlParser.parse(candidateUrl) else { continue }
            var title = dest.region
            if let match {
                let beforeUrl = trimmed(trimTrailing(
                    trimmed(replaceMatches(
                        leadingBulletRegex,
                        in: nsLine.substring(to: match.range.location),
                        with: ""
                    )),
                    characters: "-:—–|"
                ))
                if !beforeUrl.isEmpty { title = beforeUrl }
            }
            let gridHost = trimmed(dest.gridHost ?? "")
            let slurl = match != nil
                ? candidateUrl
                : canonicalSlurl(
                    regionName: dest.region, x: dest.x, y: dest.y, z: dest.z,
                    gridHost: gridHost.isEmpty ? nil : gridHost
                )
            stops.append(HopItineraryStop(
                title: title,
                regionName: dest.region,
                x: dest.x,
                y: dest.y,
                z: dest.z,
                slurl: slurl,
                gridScope: gridHost
            ))
        }
        if stops.isEmpty { return nil }
        return DecodedHopTour(name: tourName ?? defaultTourName, stops: stops)
    }

    // MARK: - Component coding (Java URLEncoder/URLDecoder semantics)

    private static func sanitizeComponent(_ raw: String) -> String {
        trimmed(raw)
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
    }

    /// Java `URLEncoder.encode` keeps `[A-Za-z0-9.-*_]` and turns a
    /// space into `+`; Android then rewrites `+` to `%20`. Every other
    /// UTF-8 byte becomes uppercase `%XX`.
    private static func encodeQuery(_ value: String) -> String {
        var out = ""
        for byte in value.utf8 {
            switch byte {
            case 0x41...0x5A, 0x61...0x7A, 0x30...0x39, 0x2E, 0x2D, 0x2A, 0x5F:
                out.append(Character(UnicodeScalar(byte)))
            case 0x20:
                out.append("%20")
            default:
                out += String(format: "%%%02X", byte)
            }
        }
        return out
    }

    /// Java `URLDecoder.decode`: `+` is a space, `%XX` is a byte, and
    /// malformed escapes or invalid UTF-8 yield nil.
    private static func decodeQuery(_ value: String) -> String? {
        var bytes: [UInt8] = []
        let utf8 = Array(value.utf8)
        var index = 0
        while index < utf8.count {
            switch utf8[index] {
            case 0x2B:
                bytes.append(0x20)
                index += 1
            case 0x25:
                guard index + 2 < utf8.count,
                      let hi = hexValue(utf8[index + 1]),
                      let lo = hexValue(utf8[index + 2])
                else { return nil }
                bytes.append(hi << 4 | lo)
                index += 3
            default:
                bytes.append(utf8[index])
                index += 1
            }
        }
        return String(bytes: bytes, encoding: .utf8)
    }

    private static func hexValue(_ byte: UInt8) -> UInt8? {
        switch byte {
        case 0x30...0x39: return byte - 0x30
        case 0x41...0x46: return byte - 0x41 + 10
        case 0x61...0x66: return byte - 0x61 + 10
        default: return nil
        }
    }

    private static func encodePart(_ value: String) -> String {
        encodeQuery(value)
            .replacingOccurrences(of: "~", with: "%7E")
            .replacingOccurrences(of: ";", with: "%3B")
    }

    private static func decodePart(_ value: String) -> String? {
        decodeQuery(value)
    }

    // MARK: - Small helpers

    private static func trimmed(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func nonEmpty(_ value: String) -> String? {
        value.isEmpty ? nil : value
    }

    private static func clamp(_ value: Int, _ low: Int, _ high: Int) -> Int {
        min(max(value, low), high)
    }

    private static func coord(_ raw: String, _ low: Int, _ high: Int, _ fallback: Int) -> Int {
        guard let parsed = Int(raw) else { return fallback }
        return clamp(parsed, low, high)
    }

    private static func trimTrailing(_ value: String, characters: String) -> String {
        var result = value
        while let last = result.last, characters.contains(last) {
            result.removeLast()
        }
        return result
    }

    private static func replaceMatches(
        _ regex: NSRegularExpression, in value: String, with template: String
    ) -> String {
        regex.stringByReplacingMatches(
            in: value,
            range: NSRange(location: 0, length: (value as NSString).length),
            withTemplate: template
        )
    }

    private static func fullMatch(_ regex: NSRegularExpression, _ value: String) -> Bool {
        let length = (value as NSString).length
        guard let match = regex.firstMatch(
            in: value, range: NSRange(location: 0, length: length)
        ) else { return false }
        return match.range.location == 0 && match.range.length == length
    }
}
