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
        guard token.count == 36,
              let id = UUID(uuidString: token) else { return nil }
        // Session 1979 (Android a84184e1 launcher-shortcut
        // parseIdentityUuid): the nil UUID is no identity.
        // A deep link naming it as agent/group/parcel/
        // experience/object (or object owner) must not
        // resolve to an action addressed to nobody;
        // partial-zero ids are real and kept.
        return id.uuidString
            == "00000000-0000-0000-0000-000000000000"
            ? nil : id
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

// MARK: - Hop itinerary snapshot + reducer (mirror cycle 987)

/// Persisted snapshot of all hop itineraries and active tour
/// progress for one account+grid scope. Mirrors Android
/// `HopItinerarySnapshot`; file persistence (account/grid-scoped
/// JSON under Application Support) is the next chunk, not this one.
struct HopItinerarySnapshot: Equatable, Sendable {
    let itineraries: [HopItinerary]
    let activeItineraryId: String?
    let activePaused: Bool

    init(
        itineraries: [HopItinerary] = [],
        activeItineraryId: String? = nil,
        activePaused: Bool = false
    ) {
        self.itineraries = itineraries
        self.activeItineraryId = activeItineraryId
        self.activePaused = activePaused
    }
}

/// Pure state-transition reducer for `HopItinerarySnapshot`,
/// mirroring Android `HopItineraryReducer` transition-for-transition:
/// caps (50 itineraries / 64 stops), blank-name rules, duplicate and
/// import resetting stops to pending with fresh ids, delete clearing
/// a deleted active tour (and its pause), restore refusing duplicate
/// ids, arrival matching preferring the targeted stop, and deferral
/// selecting the next pending stop. No I/O, no teleport side effects;
/// the iOS controller/panel/deep-link wiring consumes this next.
enum HopItineraryReducer {
    static let maxItineraries = 50
    static let maxStopsPerItinerary = 64

    static func createItinerary(
        _ snapshot: HopItinerarySnapshot,
        name: String,
        nowMs: Int64,
        id: String = UUID().uuidString.lowercased()
    ) -> (snapshot: HopItinerarySnapshot, created: HopItinerary) {
        let cleanName = trimmed(name).isEmpty ? "Hop Tour" : trimmed(name)
        let created = HopItinerary(
            id: id, name: cleanName, stops: [],
            createdAtMs: nowMs, updatedAtMs: nowMs
        )
        let updated = Array(([created] + snapshot.itineraries).prefix(maxItineraries))
        return (replacing(snapshot, itineraries: updated), created)
    }

    static func renameItinerary(
        _ snapshot: HopItinerarySnapshot,
        itineraryId: String,
        newName: String,
        nowMs: Int64
    ) -> HopItinerarySnapshot {
        let cleanName = trimmed(newName)
        if cleanName.isEmpty { return snapshot }
        return replacing(snapshot, itineraries: snapshot.itineraries.map { item in
            item.id == itineraryId
                ? copy(item, name: cleanName, updatedAtMs: nowMs) : item
        })
    }

    static func moveItinerary(
        _ snapshot: HopItinerarySnapshot,
        itineraryId: String,
        delta: Int
    ) -> HopItinerarySnapshot {
        guard let idx = snapshot.itineraries.firstIndex(where: { $0.id == itineraryId })
        else { return snapshot }
        let target = min(max(idx + delta, 0), snapshot.itineraries.count - 1)
        if target == idx { return snapshot }
        var mutable = snapshot.itineraries
        let moved = mutable.remove(at: idx)
        mutable.insert(moved, at: target)
        return replacing(snapshot, itineraries: mutable)
    }

    static func duplicateItinerary(
        _ snapshot: HopItinerarySnapshot,
        itineraryId: String,
        copySuffix: String,
        nowMs: Int64
    ) -> (snapshot: HopItinerarySnapshot, duplicated: HopItinerary?) {
        guard let idx = snapshot.itineraries.firstIndex(where: { $0.id == itineraryId })
        else { return (snapshot, nil) }
        let source = snapshot.itineraries[idx]
        let duplicated = HopItinerary(
            id: UUID().uuidString.lowercased(),
            name: trimmed("\(source.name) \(copySuffix)"),
            stops: source.stops.map { resetStop($0) },
            createdAtMs: nowMs, updatedAtMs: nowMs
        )
        var mutable = snapshot.itineraries
        mutable.insert(duplicated, at: min(idx + 1, mutable.count))
        return (
            replacing(snapshot, itineraries: Array(mutable.prefix(maxItineraries))),
            duplicated
        )
    }

    static func deleteItinerary(
        _ snapshot: HopItinerarySnapshot,
        itineraryId: String
    ) -> HopItinerarySnapshot {
        let remaining = snapshot.itineraries.filter { $0.id != itineraryId }
        let clearedActive = snapshot.activeItineraryId == itineraryId
            ? nil : snapshot.activeItineraryId
        return HopItinerarySnapshot(
            itineraries: remaining,
            activeItineraryId: clearedActive,
            activePaused: clearedActive == nil ? false : snapshot.activePaused
        )
    }

    static func restoreItinerary(
        _ snapshot: HopItinerarySnapshot,
        itinerary: HopItinerary,
        index: Int,
        wasActive: Bool = false,
        wasPaused: Bool = false
    ) -> HopItinerarySnapshot {
        if snapshot.itineraries.contains(where: { $0.id == itinerary.id }) {
            return snapshot
        }
        var mutable = snapshot.itineraries
        mutable.insert(itinerary, at: min(max(index, 0), mutable.count))
        let updated = Array(mutable.prefix(maxItineraries))
        let restoredPresent = updated.contains { $0.id == itinerary.id }
        let restoreActive = wasActive && snapshot.activeItineraryId == nil && restoredPresent
        return HopItinerarySnapshot(
            itineraries: updated,
            activeItineraryId: restoreActive ? itinerary.id : snapshot.activeItineraryId,
            activePaused: restoreActive ? wasPaused : snapshot.activePaused
        )
    }

    static func addStop(
        _ snapshot: HopItinerarySnapshot,
        itineraryId: String,
        stop: HopItineraryStop,
        nowMs: Int64
    ) -> HopItinerarySnapshot {
        mapItinerary(snapshot, itineraryId: itineraryId) { item in
            copy(
                item,
                stops: Array((item.stops + [stop]).prefix(maxStopsPerItinerary)),
                updatedAtMs: nowMs
            )
        }
    }

    static func removeStop(
        _ snapshot: HopItinerarySnapshot,
        itineraryId: String,
        stopId: String,
        nowMs: Int64
    ) -> HopItinerarySnapshot {
        mapItinerary(snapshot, itineraryId: itineraryId) { item in
            copy(
                item,
                stops: item.stops.filter { $0.id != stopId },
                updatedAtMs: nowMs
            )
        }
    }

    static func restoreStop(
        _ snapshot: HopItinerarySnapshot,
        itineraryId: String,
        stop: HopItineraryStop,
        index: Int,
        nowMs: Int64
    ) -> HopItinerarySnapshot {
        guard let target = snapshot.itineraries.first(where: { $0.id == itineraryId }),
              !target.stops.contains(where: { $0.id == stop.id })
        else { return snapshot }
        return mapItinerary(snapshot, itineraryId: itineraryId) { item in
            var mutable = item.stops
            mutable.insert(stop, at: min(max(index, 0), mutable.count))
            return copy(
                item,
                stops: Array(mutable.prefix(maxStopsPerItinerary)),
                updatedAtMs: nowMs
            )
        }
    }

    static func moveStop(
        _ snapshot: HopItinerarySnapshot,
        itineraryId: String,
        stopId: String,
        delta: Int,
        nowMs: Int64
    ) -> HopItinerarySnapshot {
        mapItinerary(snapshot, itineraryId: itineraryId) { item in
            guard let idx = item.stops.firstIndex(where: { $0.id == stopId })
            else { return item }
            let target = min(max(idx + delta, 0), item.stops.count - 1)
            if target == idx { return item }
            var mutable = item.stops
            let moved = mutable.remove(at: idx)
            mutable.insert(moved, at: target)
            return copy(item, stops: mutable, updatedAtMs: nowMs)
        }
    }

    static func toggleStopVisited(
        _ snapshot: HopItinerarySnapshot,
        itineraryId: String,
        stopId: String,
        nowMs: Int64
    ) -> HopItinerarySnapshot {
        mapItinerary(snapshot, itineraryId: itineraryId) { item in
            copy(item, stops: item.stops.map { stop in
                guard stop.id == stopId else { return stop }
                return stop.status == .visited
                    ? copy(stop, status: .pending, visitedAtMs: nil)
                    : copy(stop, status: .visited, visitedAtMs: nowMs)
            }, updatedAtMs: nowMs)
        }
    }

    /// Marks the arrival-matched stop visited: the preferred (targeted)
    /// stop wins when unvisited and region-compatible; otherwise the
    /// first unvisited stop in the arrived region. Blank region only
    /// ever matches the preferred stop, as on Android.
    static func markArrivalVisited(
        _ snapshot: HopItinerarySnapshot,
        itineraryId: String,
        arrivedRegionName: String?,
        preferredStopId: String?,
        nowMs: Int64
    ) -> (snapshot: HopItinerarySnapshot, matched: HopItineraryStop?) {
        guard let itinerary = snapshot.itineraries.first(where: { $0.id == itineraryId })
        else { return (snapshot, nil) }
        let normalizedRegion = trimmed(arrivedRegionName ?? "")
        let matched = itinerary.stops.first { stop in
            stop.id == preferredStopId && stop.status != .visited
                && (normalizedRegion.isEmpty
                    || stop.regionName.caseInsensitiveCompare(normalizedRegion) == .orderedSame)
        } ?? (normalizedRegion.isEmpty ? nil : itinerary.stops.first { stop in
            stop.status != .visited
                && stop.regionName.caseInsensitiveCompare(normalizedRegion) == .orderedSame
        })
        guard let matched else { return (snapshot, nil) }
        let updatedStop = copy(matched, status: .visited, visitedAtMs: nowMs)
        let updated = mapItinerary(snapshot, itineraryId: itineraryId) { item in
            copy(item, stops: item.stops.map {
                $0.id == matched.id ? updatedStop : $0
            }, updatedAtMs: nowMs)
        }
        return (updated, updatedStop)
    }

    /// Marks `stopId` deferred (full venue, retry later) and returns
    /// the next pending stop to teleport to immediately, if any.
    static func deferStopAndSelectNextOpen(
        _ snapshot: HopItinerarySnapshot,
        itineraryId: String,
        stopId: String,
        nowMs: Int64
    ) -> (snapshot: HopItinerarySnapshot, nextOpen: HopItineraryStop?) {
        guard let itinerary = snapshot.itineraries.first(where: { $0.id == itineraryId }),
              itinerary.stops.contains(where: { $0.id == stopId })
        else { return (snapshot, nil) }
        let updatedStops = itinerary.stops.map { stop in
            stop.id == stopId
                ? copy(stop, status: .deferred, visitedAtMs: nil) : stop
        }
        let nextOpen = updatedStops.first { $0.status == .pending && $0.id != stopId }
        let updated = mapItinerary(snapshot, itineraryId: itineraryId) { item in
            copy(item, stops: updatedStops, updatedAtMs: nowMs)
        }
        return (updated, nextOpen)
    }

    static func importTour(
        _ snapshot: HopItinerarySnapshot,
        decoded: DecodedHopTour,
        nowMs: Int64
    ) -> (snapshot: HopItinerarySnapshot, imported: HopItinerary) {
        let imported = HopItinerary(
            id: UUID().uuidString.lowercased(),
            name: trimmed(decoded.name).isEmpty
                ? HopTourShareCodec.defaultTourName : trimmed(decoded.name),
            stops: decoded.stops.prefix(maxStopsPerItinerary).map { resetStop($0) },
            createdAtMs: nowMs, updatedAtMs: nowMs
        )
        let updated = Array(([imported] + snapshot.itineraries).prefix(maxItineraries))
        return (replacing(snapshot, itineraries: updated), imported)
    }

    // MARK: - Copy helpers (value types with let fields)

    private static func trimmed(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func replacing(
        _ snapshot: HopItinerarySnapshot,
        itineraries: [HopItinerary]
    ) -> HopItinerarySnapshot {
        HopItinerarySnapshot(
            itineraries: itineraries,
            activeItineraryId: snapshot.activeItineraryId,
            activePaused: snapshot.activePaused
        )
    }

    private static func mapItinerary(
        _ snapshot: HopItinerarySnapshot,
        itineraryId: String,
        _ transform: (HopItinerary) -> HopItinerary
    ) -> HopItinerarySnapshot {
        replacing(snapshot, itineraries: snapshot.itineraries.map {
            $0.id == itineraryId ? transform($0) : $0
        })
    }

    private static func copy(
        _ item: HopItinerary,
        name: String? = nil,
        stops: [HopItineraryStop]? = nil,
        updatedAtMs: Int64? = nil
    ) -> HopItinerary {
        HopItinerary(
            id: item.id, name: name ?? item.name, stops: stops ?? item.stops,
            createdAtMs: item.createdAtMs,
            updatedAtMs: updatedAtMs ?? item.updatedAtMs
        )
    }

    private static func copy(
        _ stop: HopItineraryStop,
        status: HopStopStatus,
        visitedAtMs: Int64?
    ) -> HopItineraryStop {
        HopItineraryStop(
            id: stop.id, title: stop.title, regionName: stop.regionName,
            x: stop.x, y: stop.y, z: stop.z, slurl: stop.slurl,
            gridScope: stop.gridScope, landmarkAssetId: stop.landmarkAssetId,
            status: status, visitedAtMs: visitedAtMs
        )
    }

    /// Fresh id, pending, unvisited — duplicate/import stop reset.
    private static func resetStop(_ stop: HopItineraryStop) -> HopItineraryStop {
        HopItineraryStop(
            title: stop.title, regionName: stop.regionName,
            x: stop.x, y: stop.y, z: stop.z, slurl: stop.slurl,
            gridScope: stop.gridScope, landmarkAssetId: stop.landmarkAssetId,
            status: .pending, visitedAtMs: nil
        )
    }
}

/// JSON persistence codec for `HopItinerarySnapshot`, mirroring
/// Android `HopItineraryStore.encode`/`decode` (schema v1) field
/// for field so an `itineraries.json` written on either platform
/// reads on the other: defaults encoded, nulls omitted, unknown
/// keys ignored, any other schema version refused. Decode repairs
/// exactly as Android does — blank ids get fresh UUIDs, a blank
/// tour name becomes "Hop Tour", a blank stop title falls back to
/// the region name, an unknown status becomes pending, a blank
/// SLURL is rebuilt canonically, and the active tour (and its
/// pause) survive only when the id still exists. File placement
/// (account+grid scope, legacy migration) is the store's job,
/// not this codec's.
enum HopItineraryPersistenceCodec {
    static let currentSchemaVersion = 1
    static let itinerariesFilename = "itineraries.json"

    private struct StopDto: Codable {
        let id: String
        let title: String
        let regionName: String
        var x: Int = SlurlParser.defaultX
        var y: Int = SlurlParser.defaultY
        var z: Int = SlurlParser.defaultZ
        var slurl: String = ""
        var gridScope: String = ""
        var landmarkAssetId: String?
        var status: String = HopStopStatus.pending.rawValue
        var visitedAtMs: Int64?

        enum CodingKeys: String, CodingKey {
            case id, title, regionName, x, y, z, slurl, gridScope
            case landmarkAssetId, status, visitedAtMs
        }

        init(
            id: String, title: String, regionName: String, x: Int, y: Int,
            z: Int, slurl: String, gridScope: String,
            landmarkAssetId: String?, status: String, visitedAtMs: Int64?
        ) {
            self.id = id
            self.title = title
            self.regionName = regionName
            self.x = x
            self.y = y
            self.z = z
            self.slurl = slurl
            self.gridScope = gridScope
            self.landmarkAssetId = landmarkAssetId
            self.status = status
            self.visitedAtMs = visitedAtMs
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(String.self, forKey: .id)
            title = try c.decode(String.self, forKey: .title)
            regionName = try c.decode(String.self, forKey: .regionName)
            x = try c.decodeIfPresent(Int.self, forKey: .x) ?? SlurlParser.defaultX
            y = try c.decodeIfPresent(Int.self, forKey: .y) ?? SlurlParser.defaultY
            z = try c.decodeIfPresent(Int.self, forKey: .z) ?? SlurlParser.defaultZ
            slurl = try c.decodeIfPresent(String.self, forKey: .slurl) ?? ""
            gridScope = try c.decodeIfPresent(String.self, forKey: .gridScope) ?? ""
            landmarkAssetId = try c.decodeIfPresent(String.self, forKey: .landmarkAssetId)
            status = try c.decodeIfPresent(String.self, forKey: .status)
                ?? HopStopStatus.pending.rawValue
            visitedAtMs = try c.decodeIfPresent(Int64.self, forKey: .visitedAtMs)
        }
    }

    private struct ItineraryDto: Codable {
        let id: String
        let name: String
        var stops: [StopDto] = []
        var createdAtMs: Int64 = 0
        var updatedAtMs: Int64 = 0

        enum CodingKeys: String, CodingKey {
            case id, name, stops, createdAtMs, updatedAtMs
        }

        init(
            id: String, name: String, stops: [StopDto],
            createdAtMs: Int64, updatedAtMs: Int64
        ) {
            self.id = id
            self.name = name
            self.stops = stops
            self.createdAtMs = createdAtMs
            self.updatedAtMs = updatedAtMs
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(String.self, forKey: .id)
            name = try c.decode(String.self, forKey: .name)
            stops = try c.decodeIfPresent([StopDto].self, forKey: .stops) ?? []
            createdAtMs = try c.decodeIfPresent(Int64.self, forKey: .createdAtMs) ?? 0
            updatedAtMs = try c.decodeIfPresent(Int64.self, forKey: .updatedAtMs) ?? 0
        }
    }

    private struct SnapshotDto: Codable {
        var schemaVersion: Int = HopItineraryPersistenceCodec.currentSchemaVersion
        var itineraries: [ItineraryDto] = []
        var activeItineraryId: String?
        var activePaused: Bool = false

        enum CodingKeys: String, CodingKey {
            case schemaVersion, itineraries, activeItineraryId, activePaused
        }

        init(
            schemaVersion: Int, itineraries: [ItineraryDto],
            activeItineraryId: String?, activePaused: Bool
        ) {
            self.schemaVersion = schemaVersion
            self.itineraries = itineraries
            self.activeItineraryId = activeItineraryId
            self.activePaused = activePaused
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion)
                ?? HopItineraryPersistenceCodec.currentSchemaVersion
            itineraries = try c.decodeIfPresent([ItineraryDto].self, forKey: .itineraries) ?? []
            activeItineraryId = try c.decodeIfPresent(String.self, forKey: .activeItineraryId)
            activePaused = try c.decodeIfPresent(Bool.self, forKey: .activePaused) ?? false
        }
    }

    static func encode(_ snapshot: HopItinerarySnapshot) -> String? {
        let dto = SnapshotDto(
            schemaVersion: currentSchemaVersion,
            itineraries: snapshot.itineraries.map { item in
                ItineraryDto(
                    id: item.id,
                    name: item.name,
                    stops: item.stops.map { stop in
                        StopDto(
                            id: stop.id,
                            title: stop.title,
                            regionName: stop.regionName,
                            x: stop.x,
                            y: stop.y,
                            z: stop.z,
                            slurl: stop.slurl,
                            gridScope: stop.gridScope,
                            landmarkAssetId: stop.landmarkAssetId,
                            status: stop.status.rawValue,
                            visitedAtMs: stop.visitedAtMs
                        )
                    },
                    createdAtMs: item.createdAtMs,
                    updatedAtMs: item.updatedAtMs
                )
            },
            activeItineraryId: snapshot.activeItineraryId,
            activePaused: snapshot.activePaused
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(dto) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func decode(_ raw: String) -> HopItinerarySnapshot? {
        guard let data = raw.data(using: .utf8),
              let dto = try? JSONDecoder().decode(SnapshotDto.self, from: data),
              dto.schemaVersion == currentSchemaVersion
        else { return nil }
        let itineraries = dto.itineraries.map { item in
            HopItinerary(
                id: isBlank(item.id) ? UUID().uuidString.lowercased() : item.id,
                name: trimmed(item.name).isEmpty ? "Hop Tour" : trimmed(item.name),
                stops: item.stops.map { stop in
                    HopItineraryStop(
                        id: isBlank(stop.id) ? UUID().uuidString.lowercased() : stop.id,
                        title: trimmed(stop.title).isEmpty
                            ? stop.regionName : trimmed(stop.title),
                        regionName: trimmed(stop.regionName),
                        x: stop.x,
                        y: stop.y,
                        z: stop.z,
                        slurl: isBlank(stop.slurl)
                            ? HopTourShareCodec.canonicalSlurl(
                                regionName: stop.regionName,
                                x: stop.x, y: stop.y, z: stop.z
                            )
                            : stop.slurl,
                        gridScope: stop.gridScope,
                        landmarkAssetId: stop.landmarkAssetId,
                        status: HopStopStatus(rawValue: stop.status) ?? .pending,
                        visitedAtMs: stop.visitedAtMs
                    )
                },
                createdAtMs: item.createdAtMs,
                updatedAtMs: item.updatedAtMs
            )
        }
        let validActiveId = dto.activeItineraryId.flatMap { id in
            itineraries.contains(where: { $0.id == id }) ? id : nil
        }
        return HopItinerarySnapshot(
            itineraries: itineraries,
            activeItineraryId: validActiveId,
            activePaused: validActiveId != nil && dto.activePaused
        )
    }

    private static func trimmed(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func isBlank(_ value: String) -> Bool {
        trimmed(value).isEmpty
    }
}

/// File persistence for hop itineraries, mirroring Android
/// `HopItineraryStore` (viewer-data) placement-for-placement:
/// canonical account scopes (`<gridCacheKey>_<64-hex-sha256>`)
/// land at `<storage>/<grid>/<accountHash>/itineraries.json`,
/// non-canonical scopes under a truncated SHA-256 directory name
/// so raw account names never reach disk, and legacy flat
/// `itineraries_<24hex>.json` files migrate into the canonical
/// location on first load (and are removed after a successful
/// save). Saving an empty snapshot deletes the files instead of
/// writing an empty document. All operations are serialized on
/// one lock, as on Android; encoding/decoding is
/// `HopItineraryPersistenceCodec` (schema v1, s1855). The
/// controller/panel/deep-link wiring consumes this next.
final class HopItineraryFileStore: @unchecked Sendable {
    static let directoryName = "hop_itineraries"
    static let itinerariesFilename =
        HopItineraryPersistenceCodec.itinerariesFilename
    private static let legacyFilePrefix = "itineraries_"
    private static let legacyFileSuffix = ".json"
    private static let tmpSuffix = ".tmp"

    let storageDirectory: URL
    private let fileManager: FileManager
    private let lock = NSLock()

    init(storageDirectory: URL, fileManager: FileManager = .default) {
        self.storageDirectory = storageDirectory
        self.fileManager = fileManager
    }

    /// Application Support/linkpoint/hop_itineraries, matching the
    /// chat-log store's root convention.
    convenience init(fileManager: FileManager = .default) {
        let base = fileManager.urls(
            for: .applicationSupportDirectory, in: .userDomainMask
        ).first ?? fileManager.temporaryDirectory
        self.init(
            storageDirectory: base
                .appendingPathComponent("linkpoint", isDirectory: true)
                .appendingPathComponent(
                    Self.directoryName, isDirectory: true
                ),
            fileManager: fileManager
        )
    }

    func load(accountScope: String) -> HopItinerarySnapshot {
        lock.lock()
        defer { lock.unlock() }
        guard let resolved = resolveFiles(accountScope: accountScope)
        else { return HopItinerarySnapshot() }
        if !isFile(resolved.primary), isFile(resolved.legacy) {
            migrateLegacyFile(
                legacy: resolved.legacy, canonical: resolved.primary
            )
        }
        let readable: URL
        if isFile(resolved.primary) {
            readable = resolved.primary
        } else if isFile(resolved.legacy) {
            readable = resolved.legacy
        } else {
            return HopItinerarySnapshot()
        }
        guard let raw = try? String(
            contentsOf: readable, encoding: .utf8
        ) else { return HopItinerarySnapshot() }
        return HopItineraryPersistenceCodec.decode(raw)
            ?? HopItinerarySnapshot()
    }

    func save(accountScope: String, snapshot: HopItinerarySnapshot) {
        lock.lock()
        defer { lock.unlock() }
        guard let resolved = resolveFiles(accountScope: accountScope)
        else { return }
        if snapshot.itineraries.isEmpty,
           snapshot.activeItineraryId == nil {
            if fileManager.fileExists(atPath: resolved.primary.path) {
                try? fileManager.removeItem(at: resolved.primary)
                pruneEmptyParents(
                    from: resolved.primary.deletingLastPathComponent()
                )
            }
            if fileManager.fileExists(atPath: resolved.legacy.path) {
                try? fileManager.removeItem(at: resolved.legacy)
            }
            return
        }
        let parent = resolved.primary.deletingLastPathComponent()
        guard (try? fileManager.createDirectory(
            at: parent, withIntermediateDirectories: true
        )) != nil,
              let encoded = HopItineraryPersistenceCodec.encode(snapshot)
        else { return }
        let tmp = parent.appendingPathComponent(
            resolved.primary.lastPathComponent + Self.tmpSuffix
        )
        var written = false
        if (try? encoded.write(
            to: tmp, atomically: false, encoding: .utf8
        )) != nil {
            if (try? fileManager.moveItem(
                at: tmp, to: resolved.primary
            )) != nil {
                written = true
            } else if (try? encoded.write(
                to: resolved.primary, atomically: false, encoding: .utf8
            )) != nil {
                try? fileManager.removeItem(at: tmp)
                written = true
            }
        }
        if !written {
            try? fileManager.removeItem(at: tmp)
        } else if fileManager.fileExists(atPath: resolved.legacy.path) {
            try? fileManager.removeItem(at: resolved.legacy)
        }
    }

    /// Delete canonical/flat itinerary files and any legacy flat
    /// file for `accountScope`, pruning empty parents.
    func clearAccount(accountScope: String) {
        guard let resolved = resolveFiles(accountScope: accountScope)
        else { return }
        lock.lock()
        defer { lock.unlock() }
        let accountDir = resolved.primary.deletingLastPathComponent()
        if accountDir.standardizedFileURL.path
            != storageDirectory.standardizedFileURL.path,
           fileManager.fileExists(atPath: accountDir.path) {
            try? fileManager.removeItem(at: accountDir)
            pruneEmptyParents(
                from: accountDir.deletingLastPathComponent()
            )
        } else if fileManager.fileExists(atPath: resolved.primary.path) {
            try? fileManager.removeItem(at: resolved.primary)
        }
        if fileManager.fileExists(atPath: resolved.legacy.path) {
            try? fileManager.removeItem(at: resolved.legacy)
        }
    }

    /// Delete all hop itineraries stored under
    /// `<storage>/<safeGrid>/`. Blank grid keys are rejected so
    /// the default namespace is never accidentally purged.
    func clearGrid(gridCacheKey: String) {
        if gridCacheKey.trimmingCharacters(
            in: .whitespacesAndNewlines
        ).isEmpty { return }
        let safeGrid = GridWebDataStorePolicy.sanitize(gridCacheKey)
        lock.lock()
        defer { lock.unlock() }
        let gridDir = storageDirectory.appendingPathComponent(
            safeGrid, isDirectory: true
        )
        if fileManager.fileExists(atPath: gridDir.path) {
            try? fileManager.removeItem(at: gridDir)
        }
    }

    /// Delete all persisted hop itineraries across every grid and
    /// legacy location.
    func clearAllGrids() {
        lock.lock()
        defer { lock.unlock() }
        guard isDirectory(storageDirectory),
              let children = try? fileManager.contentsOfDirectory(
                  at: storageDirectory, includingPropertiesForKeys: nil
              )
        else { return }
        for child in children {
            try? fileManager.removeItem(at: child)
        }
    }

    /// Per-grid itinerary bytes across canonical
    /// `<storage>/<gridCacheKey>/<accountHash>/itineraries.json`
    /// files.
    func perGridBytesOnDisk() -> [String: Int64] {
        lock.lock()
        defer { lock.unlock() }
        return perGridBytesOnDiskLocked()
    }

    /// Bytes in unmigrated legacy flat files and non-canonical
    /// flat-subdirectory itinerary files.
    func sharedLegacyBytesOnDisk() -> Int64 {
        lock.lock()
        defer { lock.unlock() }
        return sharedLegacyBytesOnDiskLocked()
    }

    /// Total bytes across canonical and legacy locations.
    func totalBytesOnDisk() -> Int64 {
        lock.lock()
        defer { lock.unlock() }
        return perGridBytesOnDiskLocked().values.reduce(0, +)
            + sharedLegacyBytesOnDiskLocked()
    }

    func directoryURL(forAccountScope accountScope: String) -> URL? {
        let normalized = accountScope.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        if normalized.isEmpty { return nil }
        if let canonical = Self.parseCanonicalAccountScope(normalized) {
            return storageDirectory
                .appendingPathComponent(canonical.grid, isDirectory: true)
                .appendingPathComponent(
                    canonical.accountHash, isDirectory: true
                )
        }
        return storageDirectory.appendingPathComponent(
            Self.accountDirectoryName(normalized), isDirectory: true
        )
    }

    func fileURL(forAccountScope accountScope: String) -> URL? {
        directoryURL(forAccountScope: accountScope)?
            .appendingPathComponent(Self.itinerariesFilename)
    }

    func legacyFileURL(forAccountScope accountScope: String) -> URL {
        var normalized = accountScope.trimmingCharacters(
            in: .whitespacesAndNewlines
        ).lowercased()
        if normalized.isEmpty { normalized = "default" }
        let hex = Self.sha256HexPrefix(normalized, byteCount: 12)
        return storageDirectory.appendingPathComponent(
            Self.legacyFilePrefix + hex + Self.legacyFileSuffix
        )
    }

    /// Splits a canonical `<gridCacheKey>_<64-hex-sha256>` account
    /// scope, mirroring base `GridCacheKey.parseCanonicalAccountScope`
    /// (the grid part is re-sanitized, as there).
    static func parseCanonicalAccountScope(
        _ accountScope: String
    ) -> (grid: String, accountHash: String)? {
        let trimmed = accountScope.trimmingCharacters(
            in: .whitespacesAndNewlines
        ).lowercased()
        guard let sep = trimmed.lastIndex(of: "_"),
              sep != trimmed.startIndex
        else { return nil }
        let hashPart = String(trimmed[trimmed.index(after: sep)...])
        guard hashPart.count == 64,
              hashPart.allSatisfy({ ch in
                  ch.isASCII
                      && (ch.isNumber
                          || ("a"..."f").contains(ch))
              })
        else { return nil }
        let gridPart = String(trimmed[..<sep])
        return (GridWebDataStorePolicy.sanitize(gridPart), hashPart)
    }

    /// Truncated SHA-256 hex for non-canonical account scopes so
    /// raw names never reach disk (Android `accountDirName`:
    /// first 16 digest bytes).
    static func accountDirectoryName(_ accountScope: String) -> String {
        sha256HexPrefix(
            accountScope.trimmingCharacters(
                in: .whitespacesAndNewlines
            ).lowercased(),
            byteCount: 16
        )
    }

    /// True if `accountScope` belongs to `gridCacheKey`.
    static func matchesGrid(
        accountScope: String, gridCacheKey: String
    ) -> Bool {
        if accountScope.trimmingCharacters(
            in: .whitespacesAndNewlines
        ).isEmpty
            || gridCacheKey.trimmingCharacters(
                in: .whitespacesAndNewlines
            ).isEmpty {
            return false
        }
        let safeGrid = GridWebDataStorePolicy.sanitize(gridCacheKey)
        if let canonical = parseCanonicalAccountScope(accountScope) {
            return canonical.grid == safeGrid
        }
        let trimmed = accountScope.trimmingCharacters(
            in: .whitespacesAndNewlines
        ).lowercased()
        return trimmed.hasPrefix(safeGrid + "_")
            || trimmed.hasPrefix(safeGrid + ":")
    }

    private static func sha256HexPrefix(
        _ value: String, byteCount: Int
    ) -> String {
        AutoBugReporter.sha256Bytes(Data(value.utf8))
            .prefix(byteCount)
            .map { String(format: "%02x", $0) }
            .joined()
    }

    private func resolveFiles(
        accountScope: String
    ) -> (primary: URL, legacy: URL)? {
        guard let primary = fileURL(forAccountScope: accountScope)
        else { return nil }
        return (primary, legacyFileURL(forAccountScope: accountScope))
    }

    private func migrateLegacyFile(legacy: URL, canonical: URL) {
        let canonicalDir = canonical.deletingLastPathComponent()
        guard (try? fileManager.createDirectory(
            at: canonicalDir, withIntermediateDirectories: true
        )) != nil else { return }
        var moved = (try? fileManager.moveItem(
            at: legacy, to: canonical
        )) != nil
        if !moved {
            let tmp = canonicalDir.appendingPathComponent(
                canonical.lastPathComponent + Self.tmpSuffix
            )
            if (try? fileManager.copyItem(at: legacy, to: tmp)) != nil,
               (try? fileManager.moveItem(
                   at: tmp, to: canonical
               )) != nil {
                try? fileManager.removeItem(at: legacy)
                moved = true
            } else {
                try? fileManager.removeItem(at: tmp)
            }
        }
        if moved {
            pruneEmptyParents(from: legacy.deletingLastPathComponent())
        }
    }

    private func perGridBytesOnDiskLocked() -> [String: Int64] {
        guard isDirectory(storageDirectory),
              let children = try? fileManager.contentsOfDirectory(
                  at: storageDirectory, includingPropertiesForKeys: nil
              )
        else { return [:] }
        var byGrid: [String: Int64] = [:]
        for child in children where isDirectory(child) {
            guard let grandChildren = try? fileManager
                .contentsOfDirectory(
                    at: child, includingPropertiesForKeys: nil
                )
            else { continue }
            let gridKey = GridWebDataStorePolicy.sanitize(
                child.lastPathComponent
            )
            var gridBytes: Int64 = 0
            for grandChild in grandChildren where isDirectory(grandChild) {
                let file = grandChild.appendingPathComponent(
                    Self.itinerariesFilename
                )
                if isFile(file) {
                    gridBytes += max(fileSize(file), 0)
                }
            }
            if gridBytes > 0 {
                byGrid[gridKey] = (byGrid[gridKey] ?? 0) + gridBytes
            }
        }
        return byGrid
    }

    private func sharedLegacyBytesOnDiskLocked() -> Int64 {
        guard isDirectory(storageDirectory),
              let children = try? fileManager.contentsOfDirectory(
                  at: storageDirectory, includingPropertiesForKeys: nil
              )
        else { return 0 }
        var total: Int64 = 0
        for child in children {
            if isFile(child),
               child.lastPathComponent.hasPrefix(Self.legacyFilePrefix),
               child.lastPathComponent.hasSuffix(Self.legacyFileSuffix) {
                total += max(fileSize(child), 0)
            } else if isDirectory(child) {
                let flatFile = child.appendingPathComponent(
                    Self.itinerariesFilename
                )
                if isFile(flatFile) {
                    total += max(fileSize(flatFile), 0)
                }
            }
        }
        return total
    }

    private func pruneEmptyParents(from dir: URL) {
        var current = dir
        while current.standardizedFileURL.path
            != storageDirectory.standardizedFileURL.path {
            guard let children = try? fileManager.contentsOfDirectory(
                at: current, includingPropertiesForKeys: nil
            ), children.isEmpty,
                  (try? fileManager.removeItem(at: current)) != nil
            else { break }
            current = current.deletingLastPathComponent()
        }
    }

    private func isFile(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        return fileManager.fileExists(
            atPath: url.path, isDirectory: &isDir
        ) && !isDir.boolValue
    }

    private func isDirectory(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        return fileManager.fileExists(
            atPath: url.path, isDirectory: &isDir
        ) && isDir.boolValue
    }

    private func fileSize(_ url: URL) -> Int64 {
        let attrs = try? fileManager.attributesOfItem(atPath: url.path)
        return (attrs?[.size] as? NSNumber)?.int64Value ?? 0
    }
}


// MARK: - Hop itinerary controller (mirror cycle 991)

/// Result of importing a shared `DecodedHopTour`, indicating whether
/// it was staged until next login. Mirrors Android
/// `HopTourImportResult`.
struct HopTourImportResult: Equatable, Sendable {
    let itinerary: HopItinerary
    let stagedForNextLogin: Bool
}

/// Undo token capturing a deleted tour and its prior index and active
/// state for one account scope. Mirrors Android
/// `DeletedHopItinerary`.
struct DeletedHopItinerary: Equatable, Sendable {
    let accountScope: String
    let itinerary: HopItinerary
    let originalIndex: Int
    let wasActive: Bool
    let wasPaused: Bool
}

/// Undo token capturing a removed stop and its prior index within a
/// tour for one account scope. Mirrors Android `DeletedHopStop`.
struct DeletedHopStop: Equatable, Sendable {
    let accountScope: String
    let itineraryId: String
    let itineraryName: String
    let stop: HopItineraryStop
    let originalIndex: Int
}

/// Confirmation prompt shown when an itinerary stop targets a
/// different grid than the active session. Mirrors Android
/// `CrossGridHopStopPrompt`; the cross-grid dispatch that raises it
/// lands with the teleport slice.
struct CrossGridHopStopPrompt: Equatable, Sendable {
    let itineraryId: String
    let stop: HopItineraryStop
    let stopGridScope: String
    let activeGridScope: String
}

/// Immutable UI state exposed by `HopItineraryController` to the
/// Places sheet, calendar, HUD pill, and teleport banner. Mirrors
/// Android `HopItineraryUiState`. iOS parameters: a single-window
/// touch shell reads this value; `hudCollapsed` drives the compact
/// safe-area HUD pill, never a desktop menu/taskbar surface.
struct HopItineraryUiState: Equatable, Sendable {
    let itineraries: [HopItinerary]
    let activeItineraryId: String?
    let activePaused: Bool
    let hudCollapsed: Bool
    let activeTargetStopId: String?
    let pendingCrossGridStop: CrossGridHopStopPrompt?

    init(
        itineraries: [HopItinerary] = [],
        activeItineraryId: String? = nil,
        activePaused: Bool = false,
        hudCollapsed: Bool = false,
        activeTargetStopId: String? = nil,
        pendingCrossGridStop: CrossGridHopStopPrompt? = nil
    ) {
        self.itineraries = itineraries
        self.activeItineraryId = activeItineraryId
        self.activePaused = activePaused
        self.hudCollapsed = hudCollapsed
        self.activeTargetStopId = activeTargetStopId
        self.pendingCrossGridStop = pendingCrossGridStop
    }

    var activeItinerary: HopItinerary? {
        guard let activeItineraryId else { return nil }
        return itineraries.first { $0.id == activeItineraryId }
    }

    var nextActionableStop: HopItineraryStop? {
        activeItinerary?.nextActionableStop
    }

    var isHudVisible: Bool { activeItinerary != nil }

    func replacing(
        itineraries: [HopItinerary]? = nil,
        activeItineraryId: String?? = nil,
        activePaused: Bool? = nil,
        hudCollapsed: Bool? = nil,
        activeTargetStopId: String?? = nil,
        pendingCrossGridStop: CrossGridHopStopPrompt?? = nil
    ) -> HopItineraryUiState {
        HopItineraryUiState(
            itineraries: itineraries ?? self.itineraries,
            activeItineraryId: activeItineraryId ?? self.activeItineraryId,
            activePaused: activePaused ?? self.activePaused,
            hudCollapsed: hudCollapsed ?? self.hudCollapsed,
            activeTargetStopId:
                activeTargetStopId ?? self.activeTargetStopId,
            pendingCrossGridStop:
                pendingCrossGridStop ?? self.pendingCrossGridStop
        )
    }
}

/// Coordinates persistent multi-stop hop itineraries over
/// `HopItineraryReducer` + `HopItineraryFileStore`, mirroring Android
/// `HopItineraryController` transition-for-transition for the
/// account-binding, CRUD/undo, start/pause/resume/exit, and
/// import/staging surface, plus teleport dispatch, skip-and-retry,
/// arrival marking, and cross-grid confirmation (s1860); no
/// protocol behaviour is invented here. The launch/cancel/grid
/// seams default to no-ops until the SwiftUI host binds them to
/// the live teleport store. State is a value snapshot
/// republished through `onStateChange` (the SwiftUI host wraps it in
/// an observable object); the recursive lock mirrors Android's
/// reentrant `synchronized(lock)`.
final class HopItineraryController: @unchecked Sendable {
    private let store: HopItineraryFileStore
    private let activeGridScopeProvider: () -> String
    private let normalizeGridScope: (String) -> String
    private let launchTeleport: (HopItineraryStop) -> Void
    private let cancelActiveTeleport: () -> Void
    private let clock: () -> Int64
    private let lock = NSRecursiveLock()
    private var boundAccountScope: String?
    private var lastCompletedAttemptId: Int64 = -1
    private var pendingPreLoginTours: [DecodedHopTour] = []

    private(set) var state = HopItineraryUiState()
    var onStateChange: ((HopItineraryUiState) -> Void)?

    init(
        store: HopItineraryFileStore = HopItineraryFileStore(),
        activeGridScopeProvider: @escaping () -> String = { "" },
        normalizeGridScope: @escaping (String) -> String = {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
        },
        launchTeleport: @escaping (HopItineraryStop) -> Void = { _ in },
        cancelActiveTeleport: @escaping () -> Void = {},
        clock: @escaping () -> Int64 = {
            Int64(Date().timeIntervalSince1970 * 1000)
        }
    ) {
        self.store = store
        self.activeGridScopeProvider = activeGridScopeProvider
        self.normalizeGridScope = normalizeGridScope
        self.launchTeleport = launchTeleport
        self.cancelActiveTeleport = cancelActiveTeleport
        self.clock = clock
    }

    var isAccountBound: Bool {
        lock.lock()
        defer { lock.unlock() }
        return boundAccountScope != nil
    }

    func currentState() -> HopItineraryUiState {
        lock.lock()
        defer { lock.unlock() }
        return state
    }

    func bindAccount(_ accountScope: String) {
        let normalized = accountScope.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        if normalized.isEmpty {
            reset()
            return
        }
        lock.lock()
        defer { lock.unlock() }
        boundAccountScope = normalized
        lastCompletedAttemptId = -1
        var snap = store.load(accountScope: normalized)
        if !pendingPreLoginTours.isEmpty {
            for staged in pendingPreLoginTours {
                snap = HopItineraryReducer.importTour(
                    snap, decoded: staged, nowMs: clock()
                ).snapshot
            }
            pendingPreLoginTours.removeAll()
            store.save(accountScope: normalized, snapshot: snap)
        }
        state = HopItineraryUiState(
            itineraries: snap.itineraries,
            activeItineraryId: snap.activeItineraryId,
            activePaused: snap.activePaused,
            hudCollapsed: false,
            activeTargetStopId: nil,
            pendingCrossGridStop: nil
        )
        publishLocked()
    }

    /// Clears the bound account scope and in-memory itinerary UI
    /// state on logout or disconnect.
    func reset() {
        lock.lock()
        defer { lock.unlock() }
        resetLocked()
    }

    /// Evicts matching in-memory itinerary state if `accountScope`
    /// is currently bound and removes all persisted hop itinerary
    /// files for `accountScope`.
    func clearAccount(_ accountScope: String) {
        let normalized = accountScope.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        if normalized.isEmpty { return }
        lock.lock()
        defer { lock.unlock() }
        if let current = boundAccountScope,
           current.caseInsensitiveCompare(normalized) == .orderedSame {
            resetLocked()
        }
        store.clearAccount(accountScope: normalized)
    }

    /// Evicts matching in-memory itinerary state if the bound
    /// account belongs to `gridCacheKey` and purges all persisted
    /// hop itinerary directories for that grid.
    func clearGrid(_ gridCacheKey: String) {
        if gridCacheKey.trimmingCharacters(
            in: .whitespacesAndNewlines
        ).isEmpty { return }
        let safeGrid = GridWebDataStorePolicy.sanitize(gridCacheKey)
        lock.lock()
        defer { lock.unlock() }
        if let current = boundAccountScope,
           HopItineraryFileStore.matchesGrid(
               accountScope: current, gridCacheKey: safeGrid
           ) {
            resetLocked()
        }
        store.clearGrid(gridCacheKey: gridCacheKey)
    }

    private func resetLocked() {
        boundAccountScope = nil
        lastCompletedAttemptId = -1
        state = HopItineraryUiState()
        publishLocked()
    }

    private func publishLocked() {
        onStateChange?(state)
    }

    @discardableResult
    func createItinerary(name: String) -> HopItinerary {
        var created: HopItinerary?
        mutateSnapshot { snap in
            let result = HopItineraryReducer.createItinerary(
                snap, name: name, nowMs: clock()
            )
            created = result.created
            return result.snapshot
        }
        return created ?? HopItineraryReducer.createItinerary(
            HopItinerarySnapshot(), name: name, nowMs: clock()
        ).created
    }

    func renameItinerary(itineraryId: String, newName: String) {
        mutateSnapshot { snap in
            HopItineraryReducer.renameItinerary(
                snap, itineraryId: itineraryId, newName: newName,
                nowMs: clock()
            )
        }
    }

    func moveItinerary(itineraryId: String, delta: Int) {
        mutateSnapshot { snap in
            HopItineraryReducer.moveItinerary(
                snap, itineraryId: itineraryId, delta: delta
            )
        }
    }

    @discardableResult
    func duplicateItinerary(
        itineraryId: String, copySuffix: String = "(Copy)"
    ) -> HopItinerary? {
        var duplicated: HopItinerary?
        mutateSnapshot { snap in
            let result = HopItineraryReducer.duplicateItinerary(
                snap, itineraryId: itineraryId,
                copySuffix: copySuffix, nowMs: clock()
            )
            duplicated = result.duplicated
            return result.snapshot
        }
        return duplicated
    }

    func deleteItinerary(itineraryId: String) {
        mutateSnapshot { snap in
            HopItineraryReducer.deleteItinerary(
                snap, itineraryId: itineraryId
            )
        }
    }

    /// Deletes `itineraryId` and returns a `DeletedHopItinerary`
    /// undo token capturing its original index and active/paused
    /// state, or nil if no account is bound or the tour does not
    /// exist.
    func deleteItineraryWithUndo(
        itineraryId: String
    ) -> DeletedHopItinerary? {
        lock.lock()
        defer { lock.unlock() }
        guard let scope = boundAccountScope else { return nil }
        let currentUi = state
        guard let originalIndex = currentUi.itineraries.firstIndex(
            where: { $0.id == itineraryId }
        ) else { return nil }
        let removed = currentUi.itineraries[originalIndex]
        let wasActive = currentUi.activeItineraryId == itineraryId
        let wasPaused = wasActive && currentUi.activePaused
        let nextSnap = HopItineraryReducer.deleteItinerary(
            snapshotLocked(), itineraryId: itineraryId
        )
        store.save(accountScope: scope, snapshot: nextSnap)
        state = currentUi.replacing(
            itineraries: nextSnap.itineraries,
            activeItineraryId: nextSnap.activeItineraryId,
            activePaused: nextSnap.activePaused,
            activeTargetStopId: wasActive
                ? .some(nil) : .some(currentUi.activeTargetStopId),
            pendingCrossGridStop:
                currentUi.pendingCrossGridStop?.itineraryId == itineraryId
                ? .some(nil)
                : .some(currentUi.pendingCrossGridStop)
        )
        publishLocked()
        return DeletedHopItinerary(
            accountScope: scope,
            itinerary: removed,
            originalIndex: originalIndex,
            wasActive: wasActive,
            wasPaused: wasPaused
        )
    }

    /// Restores a previously deleted tour captured by
    /// `deleteItineraryWithUndo`. Returns false if the bound account
    /// changed or logged out, or if a tour with the same ID already
    /// exists.
    @discardableResult
    func restoreItinerary(_ deleted: DeletedHopItinerary) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let scope = boundAccountScope,
              scope.caseInsensitiveCompare(deleted.accountScope)
                  == .orderedSame
        else { return false }
        let currentSnap = snapshotLocked()
        if currentSnap.itineraries.contains(
            where: { $0.id == deleted.itinerary.id }
        ) { return false }
        let nextSnap = HopItineraryReducer.restoreItinerary(
            currentSnap,
            itinerary: deleted.itinerary,
            index: deleted.originalIndex,
            wasActive: deleted.wasActive,
            wasPaused: deleted.wasPaused
        )
        if nextSnap == currentSnap { return false }
        store.save(accountScope: scope, snapshot: nextSnap)
        state = state.replacing(
            itineraries: nextSnap.itineraries,
            activeItineraryId: nextSnap.activeItineraryId,
            activePaused: nextSnap.activePaused
        )
        publishLocked()
        return true
    }

    @discardableResult
    func addStop(
        itineraryId: String?,
        stop: HopItineraryStop,
        defaultItineraryName: String = "My Hop Tour"
    ) -> HopItinerary {
        if !isAccountBound {
            let created = HopItineraryReducer.createItinerary(
                HopItinerarySnapshot(),
                name: defaultItineraryName,
                nowMs: clock()
            )
            return HopItineraryReducer.addStop(
                created.snapshot, itineraryId: created.created.id,
                stop: stop, nowMs: clock()
            ).itineraries.first ?? created.created
        }
        var targetId = itineraryId
            ?? currentState().activeItineraryId
            ?? currentState().itineraries.first?.id
        if targetId == nil {
            targetId = createItinerary(name: defaultItineraryName).id
        }
        guard let resolvedId = targetId else {
            return HopItinerary(
                name: defaultItineraryName, stops: [stop],
                createdAtMs: clock(), updatedAtMs: clock()
            )
        }
        let mutated = mutateSnapshot { snap in
            HopItineraryReducer.addStop(
                snap, itineraryId: resolvedId, stop: stop,
                nowMs: clock()
            )
        }
        if mutated,
           let found = currentState().itineraries.first(
               where: { $0.id == resolvedId }
           ) {
            return found
        }
        return HopItinerary(
            id: resolvedId, name: defaultItineraryName, stops: [stop],
            createdAtMs: clock(), updatedAtMs: clock()
        )
    }

    func removeStop(itineraryId: String, stopId: String) {
        mutateSnapshot { snap in
            HopItineraryReducer.removeStop(
                snap, itineraryId: itineraryId, stopId: stopId,
                nowMs: clock()
            )
        }
    }

    /// Removes `stopId` from `itineraryId` and returns a
    /// `DeletedHopStop` undo token capturing its original index and
    /// stop state, or nil if unbound or the tour/stop does not
    /// exist.
    func removeStopWithUndo(
        itineraryId: String, stopId: String
    ) -> DeletedHopStop? {
        lock.lock()
        defer { lock.unlock() }
        guard let scope = boundAccountScope else { return nil }
        let currentUi = state
        guard let itinerary = currentUi.itineraries.first(
            where: { $0.id == itineraryId }
        ), let originalIndex = itinerary.stops.firstIndex(
            where: { $0.id == stopId }
        ) else { return nil }
        let removed = itinerary.stops[originalIndex]
        let nextSnap = HopItineraryReducer.removeStop(
            snapshotLocked(), itineraryId: itineraryId,
            stopId: stopId, nowMs: clock()
        )
        store.save(accountScope: scope, snapshot: nextSnap)
        let prompt = currentUi.pendingCrossGridStop
        state = currentUi.replacing(
            itineraries: nextSnap.itineraries,
            activeItineraryId: nextSnap.activeItineraryId,
            activePaused: nextSnap.activePaused,
            activeTargetStopId: currentUi.activeTargetStopId == stopId
                ? .some(nil) : .some(currentUi.activeTargetStopId),
            pendingCrossGridStop:
                prompt?.itineraryId == itineraryId
                    && prompt?.stop.id == stopId
                ? .some(nil) : .some(prompt)
        )
        publishLocked()
        return DeletedHopStop(
            accountScope: scope,
            itineraryId: itineraryId,
            itineraryName: itinerary.name,
            stop: removed,
            originalIndex: originalIndex
        )
    }

    /// Restores a previously removed stop captured by
    /// `removeStopWithUndo`. Returns false if the bound account
    /// changed or logged out, the tour no longer exists, or the stop
    /// ID already exists.
    @discardableResult
    func restoreStop(_ deleted: DeletedHopStop) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let scope = boundAccountScope,
              scope.caseInsensitiveCompare(deleted.accountScope)
                  == .orderedSame
        else { return false }
        let currentSnap = snapshotLocked()
        guard let target = currentSnap.itineraries.first(
            where: { $0.id == deleted.itineraryId }
        ), !target.stops.contains(where: { $0.id == deleted.stop.id })
        else { return false }
        let nextSnap = HopItineraryReducer.restoreStop(
            currentSnap, itineraryId: deleted.itineraryId,
            stop: deleted.stop, index: deleted.originalIndex,
            nowMs: clock()
        )
        if nextSnap == currentSnap { return false }
        store.save(accountScope: scope, snapshot: nextSnap)
        state = state.replacing(
            itineraries: nextSnap.itineraries,
            activeItineraryId: nextSnap.activeItineraryId,
            activePaused: nextSnap.activePaused
        )
        publishLocked()
        return true
    }

    func moveStop(itineraryId: String, stopId: String, delta: Int) {
        mutateSnapshot { snap in
            HopItineraryReducer.moveStop(
                snap, itineraryId: itineraryId, stopId: stopId,
                delta: delta, nowMs: clock()
            )
        }
    }

    func toggleStopVisited(itineraryId: String, stopId: String) {
        mutateSnapshot { snap in
            HopItineraryReducer.toggleStopVisited(
                snap, itineraryId: itineraryId, stopId: stopId,
                nowMs: clock()
            )
        }
    }

    func startItinerary(itineraryId: String) {
        if currentState().itineraries.allSatisfy(
            { $0.id != itineraryId }
        ) { return }
        if mutateSnapshot({ snap in
            HopItinerarySnapshot(
                itineraries: snap.itineraries,
                activeItineraryId: itineraryId,
                activePaused: false
            )
        }) {
            lock.lock()
            state = state.replacing(hudCollapsed: false)
            publishLocked()
            lock.unlock()
        }
    }

    func pauseActiveItinerary() {
        mutateSnapshot { snap in
            snap.activeItineraryId == nil ? snap : HopItinerarySnapshot(
                itineraries: snap.itineraries,
                activeItineraryId: snap.activeItineraryId,
                activePaused: true
            )
        }
    }

    func resumeActiveItinerary() {
        mutateSnapshot { snap in
            snap.activeItineraryId == nil ? snap : HopItinerarySnapshot(
                itineraries: snap.itineraries,
                activeItineraryId: snap.activeItineraryId,
                activePaused: false
            )
        }
    }

    func exitActiveItinerary() {
        if mutateSnapshot({ snap in
            HopItinerarySnapshot(
                itineraries: snap.itineraries,
                activeItineraryId: nil,
                activePaused: false
            )
        }) {
            lock.lock()
            state = state.replacing(
                activeTargetStopId: .some(nil),
                pendingCrossGridStop: .some(nil)
            )
            publishLocked()
            lock.unlock()
        }
    }

    func toggleHudCollapsed() {
        lock.lock()
        defer { lock.unlock() }
        state = state.replacing(hudCollapsed: !state.hudCollapsed)
        publishLocked()
    }

    @discardableResult
    func importTour(_ decoded: DecodedHopTour) -> HopItinerary {
        importTourWithResult(decoded).itinerary
    }

    /// Imports `decoded` into the bound account immediately, or
    /// stages it in memory when no account is currently bound so it
    /// flushes on the next `bindAccount` call without writing to a
    /// logged-out account or fallback file.
    func importTourWithResult(
        _ decoded: DecodedHopTour
    ) -> HopTourImportResult {
        lock.lock()
        defer { lock.unlock() }
        guard let scope = boundAccountScope else {
            while pendingPreLoginTours.count
                >= HopItineraryReducer.maxItineraries {
                pendingPreLoginTours.removeFirst()
            }
            pendingPreLoginTours.append(decoded)
            let preview = HopItineraryReducer.importTour(
                HopItinerarySnapshot(), decoded: decoded,
                nowMs: clock()
            ).imported
            return HopTourImportResult(
                itinerary: preview, stagedForNextLogin: true
            )
        }
        let result = HopItineraryReducer.importTour(
            snapshotLocked(), decoded: decoded, nowMs: clock()
        )
        store.save(accountScope: scope, snapshot: result.snapshot)
        state = state.replacing(
            itineraries: result.snapshot.itineraries,
            activeItineraryId: result.snapshot.activeItineraryId,
            activePaused: result.snapshot.activePaused
        )
        publishLocked()
        return HopTourImportResult(
            itinerary: result.imported, stagedForNextLogin: false
        )
    }

    /// Teleports to the active itinerary's next actionable stop,
    /// resuming first when paused, as on Android.
    @discardableResult
    func teleportToNextStop() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let active = state.activeItinerary,
              let stop = active.nextActionableStop
        else { return false }
        if state.activePaused {
            resumeActiveItinerary()
        }
        return dispatchStopTeleport(
            itineraryId: active.id, stop: stop
        )
    }

    /// Teleports directly to a specific stop in `itineraryId`.
    @discardableResult
    func teleportToStop(itineraryId: String, stopId: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let itinerary = state.itineraries.first(
            where: { $0.id == itineraryId }
        ), let stop = itinerary.stops.first(
            where: { $0.id == stopId }
        ) else { return false }
        return dispatchStopTeleport(
            itineraryId: itineraryId, stop: stop
        )
    }

    /// Skips the current actionable stop (marking it deferred so it
    /// can be retried later) and immediately teleports to the next
    /// open pending stop if available.
    @discardableResult
    func skipCurrentStop() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let active = state.activeItinerary else { return false }
        let targetStop = state.activeTargetStopId.flatMap { id in
            active.stops.first {
                $0.id == id && $0.status != .visited
            }
        }
        guard let stopToDefer = targetStop
            ?? active.nextActionableStop
        else { return false }
        var nextOpen: HopItineraryStop?
        mutateSnapshot { snap in
            let result = HopItineraryReducer
                .deferStopAndSelectNextOpen(
                    snap, itineraryId: active.id,
                    stopId: stopToDefer.id, nowMs: clock()
                )
            nextOpen = result.nextOpen
            return result.snapshot
        }
        if let target = nextOpen {
            return dispatchStopTeleport(
                itineraryId: active.id, stop: target
            )
        }
        state = state.replacing(activeTargetStopId: .some(nil))
        publishLocked()
        return false
    }

    /// Defers `stopId` (or the active target stop when nil) and
    /// immediately advances to the next open stop without waiting
    /// for a full-region failure.
    @discardableResult
    func deferStopAndAdvance(stopId: String? = nil) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let active = state.activeItinerary else { return false }
        let namedStop = stopId.flatMap { id in
            active.stops.first {
                $0.id == id && $0.status != .visited
            }
        }
        let targetStop = state.activeTargetStopId.flatMap { id in
            active.stops.first {
                $0.id == id && $0.status != .visited
            }
        }
        guard let stopToDefer = namedStop ?? targetStop
            ?? active.nextActionableStop
        else { return false }
        var nextOpen: HopItineraryStop?
        mutateSnapshot { snap in
            let result = HopItineraryReducer
                .deferStopAndSelectNextOpen(
                    snap, itineraryId: active.id,
                    stopId: stopToDefer.id, nowMs: clock()
                )
            nextOpen = result.nextOpen
            return result.snapshot
        }
        if let target = nextOpen {
            return dispatchStopTeleport(
                itineraryId: active.id, stop: target
            )
        }
        state = state.replacing(activeTargetStopId: .some(nil))
        publishLocked()
        return false
    }

    /// Triggered from the full-region teleport failure banner:
    /// cancels the pending backoff retry, marks the full stop
    /// deferred, and teleports immediately to the next open stop.
    @discardableResult
    func skipAndRetryLaterCurrentStop() -> Bool {
        cancelActiveTeleport()
        return skipCurrentStop()
    }

    /// True when the teleport banner should offer Skip and Retry
    /// Later for a full stop: a failed region-full or parcel-full
    /// attempt (Android `CODE_REGION_FULL` / `CODE_PARCEL_FULL`;
    /// iOS carries the region code as
    /// `TeleportFailurePolicy.codeRegionFull`) with an unpaused
    /// active itinerary that still has an unvisited stop.
    func canSkipAndRetryLater(
        _ teleportState: TeleportSessionState?
    ) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let teleportState,
              teleportState.phase == .failed
        else { return false }
        let code = teleportState.reasonCode
        if code != TeleportFailurePolicy.codeRegionFull
            && code != "parcel_full" {
            return false
        }
        guard let active = state.activeItinerary else { return false }
        if state.activePaused { return false }
        return active.stops.contains { $0.status != .visited }
    }

    /// Observes teleport session updates and automatically marks
    /// the matching stop in the active itinerary visited upon
    /// completion. A repeated non-zero attempt id is ignored, as
    /// on Android; attempt 0 (unstamped) always processes.
    func onTeleportSessionStateChanged(
        _ teleportState: TeleportSessionState?
    ) {
        lock.lock()
        defer { lock.unlock() }
        guard let teleportState,
              teleportState.phase == .completed
        else { return }
        if teleportState.attemptId != 0
            && teleportState.attemptId == lastCompletedAttemptId {
            return
        }
        lastCompletedAttemptId = teleportState.attemptId
        guard let activeId = state.activeItineraryId else { return }
        let arrivedRegion = Self.nonBlank(teleportState.regionName)
            ?? Self.nonBlank(teleportState.destination)
        let preferredStopId = state.activeTargetStopId
        var markedStop: HopItineraryStop?
        mutateSnapshot { snap in
            let result = HopItineraryReducer.markArrivalVisited(
                snap, itineraryId: activeId,
                arrivedRegionName: arrivedRegion,
                preferredStopId: preferredStopId, nowMs: clock()
            )
            markedStop = result.matched
            return result.snapshot
        }
        if let markedStop, markedStop.id == preferredStopId {
            state = state.replacing(activeTargetStopId: .some(nil))
            publishLocked()
        }
    }

    func confirmCrossGridStopTeleport() {
        lock.lock()
        defer { lock.unlock() }
        guard let prompt = state.pendingCrossGridStop else { return }
        state = state.replacing(
            activeTargetStopId: .some(prompt.stop.id),
            pendingCrossGridStop: .some(nil)
        )
        publishLocked()
        launchTeleport(prompt.stop)
    }

    func dismissCrossGridStopTeleport() {
        lock.lock()
        defer { lock.unlock() }
        state = state.replacing(pendingCrossGridStop: .some(nil))
        publishLocked()
    }

    private static func nonBlank(_ value: String?) -> String? {
        guard let value,
              !value.trimmingCharacters(
                  in: .whitespacesAndNewlines
              ).isEmpty
        else { return nil }
        return value
    }

    /// Same-grid stops launch immediately with the target recorded;
    /// a stop scoped to a different grid instead stages the
    /// cross-grid prompt and launches nothing until confirmed.
    /// Blank scopes on either side never prompt, and scope
    /// comparison is case-insensitive, as on Android.
    private func dispatchStopTeleport(
        itineraryId: String, stop: HopItineraryStop
    ) -> Bool {
        let trimmedScope = stop.gridScope.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        let stopScope = trimmedScope.isEmpty
            ? "" : normalizeGridScope(trimmedScope)
        let currentScope = normalizeGridScope(
            activeGridScopeProvider()
        )
        if !stopScope.isEmpty && !currentScope.isEmpty
            && stopScope.caseInsensitiveCompare(currentScope)
                != .orderedSame {
            state = state.replacing(
                pendingCrossGridStop: .some(
                    CrossGridHopStopPrompt(
                        itineraryId: itineraryId,
                        stop: stop,
                        stopGridScope: stopScope,
                        activeGridScope: currentScope
                    )
                )
            )
            publishLocked()
            return true
        }
        state = state.replacing(
            activeTargetStopId: .some(stop.id)
        )
        publishLocked()
        launchTeleport(stop)
        return true
    }

    private func snapshotLocked() -> HopItinerarySnapshot {
        HopItinerarySnapshot(
            itineraries: state.itineraries,
            activeItineraryId: state.activeItineraryId,
            activePaused: state.activePaused
        )
    }

    @discardableResult
    private func mutateSnapshot(
        _ transform: (HopItinerarySnapshot) -> HopItinerarySnapshot
    ) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let scope = boundAccountScope else { return false }
        let nextSnap = transform(snapshotLocked())
        store.save(accountScope: scope, snapshot: nextSnap)
        state = state.replacing(
            itineraries: nextSnap.itineraries,
            activeItineraryId: nextSnap.activeItineraryId,
            activePaused: nextSnap.activePaused
        )
        publishLocked()
        return true
    }
}
