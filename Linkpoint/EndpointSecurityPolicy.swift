// Linkpoint for iOS — transport SSRF / login-redirect /
// HTTPS endpoint policy (mirror cycle 469).
//
// Swift translation of Android PR #296 merge
// 1cf86c091fa79ee770cbce799b2a791463962d47 (71 files; core
// EndpointPolicy.kt +336 new, Login.kt +117/-8, Http.kt /
// OkHttpViewerHttp.kt bounded redirects, Caps.kt seed/cap
// filtering, Circuit.kt UDP address validation,
// network_security_config cleartext=false with debug-only
// 127.0.0.1/localhost/10.0.2.2 exceptions, OSgrid/Kitely
// login+splash+grid-info upgraded http->https, splash
// WebView mixed-content NEVER_ALLOW + https-only
// navigation). Credited, not duplicated: cycle-455
// HttpResponseCapPolicy (byte caps) and prior URL
// validation surfaces stay as they are.
//
// iOS PARAMETERS (translation, never an Android/macOS copy):
// - ATS is the platform cleartext gate and is ALREADY in
//   Info.plist: NSAllowsLocalNetworking=true, no
//   NSAllowsArbitraryLoads, no per-host exception — the
//   exact analogue of Android's base-config
//   cleartextTrafficPermitted=false + debug loopback
//   exceptions. `atsContract` below pins that shape.
// - URLSession has no OkHttp-style custom Dns pinning API,
//   so DNS-rebinding defence here is literal-host
//   validation before the request plus the
//   resolved-address classifier for any seam that does
//   resolve (base appleMain / Network.framework). A
//   public hostname resolving to a private address is
//   NOT caught by URLSession alone — recorded gap
//   G-469-1, never claimed otherwise.
// - Redirects: URLSession follows automatically unless a
//   delegate intervenes; `redirectDecision` is the pure
//   rule a URLSessionTaskDelegate
//   willPerformHTTPRedirection handler applies (return
//   nil to block). Sessions created without that delegate
//   are not yet guarded — gap G-469-2.
// - Touch / single-window / safe areas: no UI surface.
//   Strict lifecycle: validation is synchronous and
//   allocation-light, safe on the login path before any
//   backgrounding. No new entitlement; local-network
//   access stays behind the existing
//   NSLocalNetworkUsageDescription prompt.
//
// UNVERIFIED-ON-APPLE: no Xcode on the Linux VM; Appetize
// verdict owed.

import Foundation
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// Thrown when a transport blocks a connection, redirect,
/// or capability URL under the active policy (Android
/// `EndpointBlockedException`).
public struct EndpointBlockedError: Error, Equatable, Sendable {
    public let message: String
    public init(_ message: String) { self.message = message }
}

/// Which address ranges a transport may contact (Android
/// `EndpointPolicy`). Default `.publicOnly` blocks
/// loopback, RFC 1918, link-local, CGNAT, ULA, multicast,
/// unspecified, reserved, and IPv4-mapped IPv6 targets.
/// Local/OpenSim grids opt in explicitly via `.allowLocal`.
public struct EndpointSecurityPolicy: Equatable, Sendable {
    public let allowsLocal: Bool
    /// Per-grid cleartext opt-in (Android 13c99ecc
    /// `Grid.allowCleartextCaps`): true only when the
    /// user opted this specific grid into http://
    /// login/seed/capability URLs (custom/OpenSim;
    /// OSgrid/Kitely/Local presets on, Agni/Aditi
    /// strict). Never a global loosening: the policy
    /// is swapped per active grid, capability URLs
    /// are used verbatim, schemes never rewritten.
    /// iOS parameter (c966 scoped route): ATS has no
    /// per-custom-grid exception and arbitrary loads
    /// stay refused, so opted-in cleartext capability
    /// URLs load only through the pinned
    /// Network.framework transport, never
    /// URLSession-direct (ATS-blocked in release).
    public let allowCleartextCaps: Bool
    /// Per-grid unverified-TLS opt-in (Android
    /// `Grid.allowInsecureTls`, official viewer
    /// `NoVerifySSLCert` equivalent) for self-signed
    /// OpenSim https; default strict. Honoured
    /// since c964 by the
    /// URLSession challenge delegate below and by
    /// PinnedHttpTransport's verify block: chain and
    /// hostname verification are both skipped, exactly
    /// like Android's insecureTlsPolicyClient (13c99ecc).
    /// The session/transport is bound per active grid
    /// and swapped on grid change, so a strict grid
    /// (Agni/Aditi) never relaxes verification.
    public let allowInsecureTls: Bool
    public init(
        allowsLocal: Bool,
        allowCleartextCaps: Bool = false,
        allowInsecureTls: Bool = false
    ) {
        self.allowsLocal = allowsLocal
        self.allowCleartextCaps = allowCleartextCaps
        self.allowInsecureTls = allowInsecureTls
    }

    public static let publicOnly = EndpointSecurityPolicy(allowsLocal: false)
    /// Local grid: Android LOCAL preset also carries
    /// the cleartext opt-in, so local OpenSim caps
    /// on private literals survive filtering.
    public static let allowLocal = EndpointSecurityPolicy(
        allowsLocal: true, allowCleartextCaps: true
    )

    /// c964 pure TLS-challenge decision (Android
    /// 13c99ecc): unverified server trust is accepted
    /// only for this grid's explicit opt-in and only
    /// for a server-trust challenge -- every other
    /// challenge (client cert, basic/digest auth, ...)
    /// keeps system default handling, opt-in or not.
    public func acceptsUnverifiedServerTrust(
        authenticationMethod: String
    ) -> Bool {
        allowInsecureTls
            && authenticationMethod
            == NSURLAuthenticationMethodServerTrust
    }

    /// c966 ATS scoped cleartext route: which
    /// transport may carry a capability URL on this
    /// grid. https is ATS-safe on either transport;
    /// http is loadable only for this grid's
    /// cleartext opt-in (or the local preset) and
    /// only via the pinned transport -- a static
    /// plist cannot scope ATS per custom grid, and
    /// `NSAllowsArbitraryLoads` stays refused.
    /// Every other scheme, and http on a strict
    /// grid, is blocked before any socket opens.
    public enum CapabilityTransportRoute: Equatable, Sendable {
        case urlSession
        case pinnedCleartext
        case blocked
    }

    public func capabilityTransportRoute(
        for url: URL
    ) -> CapabilityTransportRoute {
        switch url.scheme?.lowercased() {
        case "https":
            return .urlSession
        case "http":
            return (allowCleartextCaps || allowsLocal)
                ? .pinnedCleartext : .blocked
        default:
            return .blocked
        }
    }

    /// Capability-URL scheme gate for gateway
    /// validators: replaces the pre-c966
    /// `!allowsLocal && scheme != https` check,
    /// which rejected opted-in cleartext custom
    /// grids even after s1828 persisted the toggle.
    public func isCapabilitySchemeAllowed(_ url: URL) -> Bool {
        capabilityTransportRoute(for: url) != .blocked
    }

    /// Bounded redirect chain (Android `MAX_REDIRECTS`).
    public static let maxRedirects = 5
    public static let redirectStatuses: Set<Int> = [301, 302, 303, 307, 308]

    /// ATS shape already declared in Info.plist; pinned so
    /// a future plist edit cannot silently widen cleartext.
    public static let atsAllowsArbitraryLoads = false
    /// No per-domain ATS cleartext exceptions are
    /// declared in Info.plist (s1731): the trusted-
    /// grid registry denies cleartext in code, it
    /// never widens ATS.
    public static let atsExceptionDomains: [String]
        = []
    /// Media-only ATS exception (`NSAllowsArbitraryLoadsForMedia`):
    /// parcel audio streams are commonly plain HTTP on arbitrary
    /// third-party hosts (SHOUTcast/Icecast) and AVFoundation
    /// cannot wildcard them; every non-media load stays under
    /// strict ATS. Scoped in code by `isParcelMediaUrlAllowed`.
    public static let atsAllowsArbitraryLoadsForMedia = true
    #if DEBUG
        public static let atsAllowsLocalNetworking = true
    #else
        public static let atsAllowsLocalNetworking = false
    #endif

    // MARK: - Host literals

    /// Exact loopback literals only — never prefix-spoofed
    /// domains such as `127.0.0.1.attacker.example`
    /// (Android `isLoopbackHost`; 10.0.2.2 kept for
    /// contract parity, iOS has no emulator host).
    public static func isLoopbackHost(_ rawHost: String?) -> Bool {
        guard let rawHost else { return false }
        let host = normalizedHost(rawHost)
        return host == "localhost" || host.hasSuffix(".localhost")
            || host == "127.0.0.1"
            || host == "::1" || host == "0:0:0:0:0:0:0:1"
            || host == "10.0.2.2"
    }

    public static func isIpv4MappedIpv6Literal(_ host: String) -> Bool {
        let h = normalizedHost(host)
        return h.hasPrefix("::ffff:")
            || h.hasPrefix("0:0:0:0:0:ffff:")
            || h.hasPrefix("0000:0000:0000:0000:0000:ffff:")
    }

    public static func isIpLiteral(_ host: String) -> Bool {
        let h = normalizedHost(host)
        if h.isEmpty { return false }
        if h.contains(":") { return true }
        return parseIpv4(h) != nil
    }

    static func normalizedHost(_ raw: String) -> String {
        var host = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if host.hasPrefix("[") && host.hasSuffix("]") {
            host = String(host.dropFirst().dropLast())
        }
        while host.hasSuffix(".") {
            host.removeLast()
        }
        return host
    }

    // MARK: - Address ranges (Android isDisallowedPublicAddress)

    private static func parseIpv4Part(_ part: Substring) -> UInt64? {
        guard !part.isEmpty else { return nil }
        let radix: Int
        let digits: Substring
        if part.hasPrefix("0x") {
            digits = part.dropFirst(2)
            guard !digits.isEmpty else { return nil }
            radix = 16
        } else if part.count > 1 && part.hasPrefix("0") {
            digits = part.dropFirst()
            radix = 8
        } else {
            digits = part
            radix = 10
        }
        guard digits.allSatisfy({ ch in
            guard let ascii = ch.asciiValue else { return false }
            switch radix {
            case 8: return ascii >= 48 && ascii <= 55
            case 10: return ascii >= 48 && ascii <= 57
            case 16: return (ascii >= 48 && ascii <= 57) || (ascii >= 97 && ascii <= 102)
            default: return false
            }
        }) else { return nil }
        return UInt64(digits, radix: radix)
    }

    private static func looksLikeNumericIpv4Host(_ normalized: String) -> Bool {
        guard let lastLabel = normalized.split(separator: ".", omittingEmptySubsequences: false).last,
              !lastLabel.isEmpty else { return false }
        if lastLabel.allSatisfy({ ch in
            guard let ascii = ch.asciiValue else { return false }
            return ascii >= 48 && ascii <= 57
        }) {
            return true
        }
        if lastLabel.hasPrefix("0x") {
            let rest = lastLabel.dropFirst(2)
            return rest.isEmpty || rest.allSatisfy { ch in
                guard let ascii = ch.asciiValue else { return false }
                return (ascii >= 48 && ascii <= 57) || (ascii >= 97 && ascii <= 102)
            }
        }
        return false
    }

    /// Parses canonical dotted-quad and POSIX `inet_aton`
    /// shorthand/integer/octal/hex IPv4 literals to 4 bytes.
    /// Leading-zero octets (e.g. `0177.0.0.1`) are parsed as
    /// octal rather than decimal.
    public static func parseIpv4(_ host: String) -> [UInt8]? {
        let normalized = normalizedHost(host)
        guard !normalized.isEmpty else { return nil }
        let parts = normalized.split(separator: ".", omittingEmptySubsequences: false)
        guard (1 ... 4).contains(parts.count) else { return nil }
        var values: [UInt64] = []
        values.reserveCapacity(parts.count)
        for part in parts {
            guard let value = parseIpv4Part(part) else { return nil }
            values.append(value)
        }
        let addr: UInt32
        switch values.count {
        case 1:
            guard values[0] <= 0xFFFF_FFFF else { return nil }
            addr = UInt32(values[0])
        case 2:
            guard values[0] <= 0xFF, values[1] <= 0xFF_FFFF else { return nil }
            addr = (UInt32(values[0]) << 24) | UInt32(values[1])
        case 3:
            guard values[0] <= 0xFF, values[1] <= 0xFF, values[2] <= 0xFFFF else { return nil }
            addr = (UInt32(values[0]) << 24) | (UInt32(values[1]) << 16) | UInt32(values[2])
        case 4:
            guard values.allSatisfy({ $0 <= 0xFF }) else { return nil }
            addr = (UInt32(values[0]) << 24) | (UInt32(values[1]) << 16)
                | (UInt32(values[2]) << 8) | UInt32(values[3])
        default:
            return nil
        }
        return [
            UInt8((addr >> 24) & 0xFF),
            UInt8((addr >> 16) & 0xFF),
            UInt8((addr >> 8) & 0xFF),
            UInt8(addr & 0xFF),
        ]
    }

    /// Expands an IPv6 literal (with optional `::` and a
    /// trailing embedded IPv4) to 16 bytes, nil if invalid.
    public static func parseIpv6(_ host: String) -> [UInt8]? {
        var text = normalizedHost(host)
        if let zone = text.firstIndex(of: "%") {
            text = String(text[..<zone])
        }
        var embedded: [UInt8] = []
        if text.contains(".") {
            guard let colon = text.lastIndex(of: ":"),
                  let v4 = parseIpv4(String(text[text.index(after: colon)...]))
            else { return nil }
            embedded = v4
            text = String(text[..<colon]) + ":0:0"
        }
        let halves = text.components(separatedBy: "::")
        guard halves.count <= 2 else { return nil }
        func groups(_ side: String) -> [UInt16]? {
            if side.isEmpty { return [] }
            var out: [UInt16] = []
            for part in side.split(separator: ":", omittingEmptySubsequences: false) {
                guard (1 ... 4).contains(part.count),
                      let value = UInt16(part, radix: 16) else { return nil }
                out.append(value)
            }
            return out
        }
        guard let head = groups(halves[0]) else { return nil }
        var all = head
        if halves.count == 2 {
            guard let tail = groups(halves[1]) else { return nil }
            let missing = 8 - head.count - tail.count
            guard missing >= 1 else { return nil }
            all += Array(repeating: 0, count: missing) + tail
        }
        guard all.count == 8 else { return nil }
        var bytes: [UInt8] = []
        for group in all {
            bytes.append(UInt8(group >> 8))
            bytes.append(UInt8(group & 0xFF))
        }
        if !embedded.isEmpty {
            bytes.replaceSubrange(12 ..< 16, with: embedded)
        }
        return bytes
    }

    public static func isDisallowedIpv4(_ b: [UInt8]) -> Bool {
        guard b.count == 4 else { return true }
        let b0 = Int(b[0]), b1 = Int(b[1])
        switch true {
        case b0 == 0: return true // 0.0.0.0/8
        case b0 == 10: return true // RFC 1918
        case b0 == 100 && (b1 & 0xC0) == 64: return true // CGNAT /10
        case b0 == 127: return true // loopback /8
        case b0 == 169 && b1 == 254: return true // link-local
        case b0 == 172 && (16 ... 31).contains(b1): return true
        case b0 == 192 && b1 == 168: return true // RFC 1918
        case (b0 & 0xF0) == 224: return true // multicast /4
        case (b0 & 0xF0) == 240: return true // reserved /4
        default: return false
        }
    }

    public static func isDisallowedIpv6(_ b: [UInt8]) -> Bool {
        guard b.count == 16 else { return true }
        if b[0 ..< 15].allSatisfy({ $0 == 0 }) && (b[15] == 0 || b[15] == 1) {
            return true // :: unspecified, ::1 loopback
        }
        if b[0 ..< 10].allSatisfy({ $0 == 0 }) && b[10] == 0xFF && b[11] == 0xFF {
            return true // ::ffff:0:0/96 IPv4-mapped
        }
        if b[0 ..< 8].allSatisfy({ $0 == 0 })
            && b[8] == 0xFF && b[9] == 0xFF && b[10] == 0 && b[11] == 0 {
            return true // ::ffff:0:0:0/96 IPv4-translated (RFC 2765)
        }
        if b[0 ..< 12].allSatisfy({ $0 == 0 }) {
            return true // ::/96 deprecated IPv4-compatible (RFC 4291)
        }
        let b0 = Int(b[0]), b1 = Int(b[1]), b2 = Int(b[2]), b3 = Int(b[3])
        if b0 == 0x00 && b1 == 0x64 && b2 == 0xFF && b3 == 0x9B {
            if b[4] == 0x00 && b[5] == 0x01 {
                return true // 64:ff9b:1::/48 local-use NAT64 (RFC 8215)
            }
            if b[4 ..< 12].allSatisfy({ $0 == 0 }) {
                // 64:ff9b::/96 well-known NAT64 (RFC 6052): keep public IPv4 destinations allowed for iOS NAT64/DNS64
                return isDisallowedIpv4(Array(b[12 ..< 16]))
            }
        }
        if b0 == 0x20 && b1 == 0x02 { return true } // 2002::/16 6to4 (RFC 3056, deprecated RFC 7526)
        if b0 == 0x20 && b1 == 0x01 && b2 == 0x00 && b3 == 0x00 { return true } // 2001:0000::/32 Teredo (RFC 4380)
        if (b0 & 0xFE) == 0xFC { return true } // fc00::/7 ULA
        if b0 == 0xFE && (b1 & 0xC0) == 0x80 { return true } // fe80::/10
        if b0 == 0xFE && (b1 & 0xC0) == 0xC0 { return true } // fec0::/10
        if b0 == 0xFF { return true } // ff00::/8
        return false
    }

    /// Classifier for a resolved address (4 or 16 bytes) —
    /// the seam a resolving transport validates every
    /// answer through (Android `validateAddress`).
    public func isAllowed(addressBytes bytes: [UInt8]) -> Bool {
        if allowsLocal { return true }
        switch bytes.count {
        case 4: return !Self.isDisallowedIpv4(bytes)
        case 16: return !Self.isDisallowedIpv6(bytes)
        default: return false
        }
    }

    public func validate(addressBytes bytes: [UInt8], context: String) throws {
        if !isAllowed(addressBytes: bytes) {
            throw EndpointBlockedError(
                "Blocked non-public endpoint (\(context)) under public-only policy"
            )
        }
    }

    /// True when a user-entered URL syntactically targets a
    /// local/private literal (Android `isExplicitLocalUrl`)
    /// — scopes `.allowLocal` strictly from grid entry.
    public static func isExplicitLocalUrl(_ rawUrl: String) -> Bool {
        guard let host = URLComponents(string: rawUrl.trimmingCharacters(in: .whitespaces))?.host
        else { return false }
        if isLoopbackHost(host) { return true }
        let normalized = normalizedHost(host)
        if let v4 = parseIpv4(normalized) { return isDisallowedIpv4(v4) }
        if let v6 = parseIpv6(normalized) { return isDisallowedIpv6(v6) }
        return false
    }

    /// Policy for a grid (Android `endpointPolicyForGrid`):
    /// the local grid, or a custom grid whose login URL is
    /// an explicit local literal, gets `.allowLocal`;
    /// everything else stays `.publicOnly`.
    public static func policyForGrid(
        key: String, localKey: String, isCustom: Bool, loginUrl: String,
        allowCleartextCaps: Bool = false,
        allowInsecureTls: Bool = false
    ) -> EndpointSecurityPolicy {
        let local = key == localKey
            || (isCustom && isExplicitLocalUrl(loginUrl))
        return EndpointSecurityPolicy(
            allowsLocal: local,
            // Local preset opt-in OR the grid's own
            // user toggle; Agni/Aditi pass false.
            allowCleartextCaps: local || allowCleartextCaps,
            allowInsecureTls: allowInsecureTls
        )
    }

    // MARK: - URL parsing / HTTPS

    /// Strict http(s) URL: non-blank host, no userinfo,
    /// port in 1...65535 (Android `parseHttpUri`).
    public static func parseHttpUrl(_ rawUrl: String) throws -> URL {
        let trimmed = rawUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            throw EndpointBlockedError("Only http(s) URLs are supported")
        }
        guard components.user == nil && components.password == nil else {
            throw EndpointBlockedError("URL must not contain userinfo")
        }
        guard let host = components.host, !host.isEmpty else {
            throw EndpointBlockedError("URL is missing a host")
        }
        if let port = components.port, !(1 ... 65535).contains(port) {
            throw EndpointBlockedError("URL port is out of range")
        }
        guard let url = components.url else {
            throw EndpointBlockedError("Invalid URL")
        }
        return url
    }

    /// HTTPS for every non-loopback host; cleartext only
    /// for exact loopback literals when allowed (Android
    /// `requireHttpsOrLoopback` — login, grid-info, status).
    public static func requireHttpsOrLoopback(
        _ rawUrl: String, allowLoopback: Bool = true,
        allowCleartext: Bool = false
    ) throws -> URL {
        let url = try parseHttpUrl(rawUrl)
        if url.scheme?.lowercased() == "https" { return url }
        if allowLoopback && isLoopbackHost(url.host) { return url }
        // Per-grid opt-in only; URL used verbatim,
        // never scheme-rewritten (Android 13c99ecc).
        if allowCleartext { return url }
        throw EndpointBlockedError(
            "HTTPS is required for remote host '\(url.host ?? "")' "
                + "(cleartext http:// is only allowed for loopback)"
        )
    }

    /// `requireHttpsOrLoopback` honouring this
    /// grid's cleartext opt-in, for capability /
    /// login use sites (Android
    /// `requireHttpsOrLoopbackOrGridOptIn`).
    @discardableResult
    public func requireHttpsOrLoopbackOrGridOptIn(
        _ rawUrl: String
    ) throws -> URL {
        try Self.requireHttpsOrLoopback(
            rawUrl, allowCleartext: allowCleartextCaps
        )
    }

    /// Literal-host validation (Android `validateUrl` with
    /// `allowUnresolvedHost` semantics): loopback/mapped/
    /// private literals rejected immediately under
    /// `.publicOnly`; public hostnames pass here and are
    /// the resolving transport's responsibility (G-469-1).
    @discardableResult
    public func validateUrl(_ rawUrl: String) throws -> URL {
        let url = try Self.parseHttpUrl(rawUrl)
        guard let host = url.host, !host.isEmpty else {
            throw EndpointBlockedError("URL is missing a host")
        }
        let normalized = Self.normalizedHost(host)
        guard !normalized.isEmpty else {
            throw EndpointBlockedError("URL is missing a host")
        }
        if !allowsLocal {
            if Self.isLoopbackHost(host) || Self.isIpv4MappedIpv6Literal(host) {
                throw EndpointBlockedError(
                    "Blocked non-public host \(host) under public-only policy"
                )
            }
            if let v4 = Self.parseIpv4(normalized) {
                try validate(addressBytes: v4, context: host)
            } else if normalized.contains(":") {
                guard let v6 = Self.parseIpv6(normalized) else {
                    throw EndpointBlockedError("Blocked invalid IP host \(host)")
                }
                try validate(addressBytes: v6, context: host)
            } else if Self.looksLikeNumericIpv4Host(normalized) {
                throw EndpointBlockedError("Blocked invalid IP host \(host)")
            }
        }
        return url
    }

    public func isUrlAllowed(_ rawUrl: String) -> Bool {
        (try? validateUrl(rawUrl)) != nil
    }

    /// Parcel media/music scope for cleartext (Android
    /// `EndpointPolicy.isParcelMediaUrlAllowed`, c5d75e2c):
    /// Second Life parcel streams live on arbitrary third-party
    /// hosts and are commonly plain HTTP, so `http://` is
    /// permitted for public non-grid hosts under the media-only
    /// ATS exception. Cleartext to HTTPS-only hosts (Linden
    /// Lab grid + GitHub update domains, `HttpsOnlyDomains`)
    /// is never permitted here, and loopback/private literals stay
    /// blocked. Credentials, caps, login, splash, updater, and
    /// MCP traffic do not use this scope; they keep
    /// `requireHttpsOrLoopback` / `wss://` enforcement.
    public static func isParcelMediaUrlAllowed(_ rawUrl: String) -> Bool {
        guard let url = try? parseHttpUrl(rawUrl),
              let host = url.host, !host.isEmpty else {
            return false
        }
        if url.scheme?.lowercased() == "http"
            && HttpsOnlyDomains.isHttpsOnlyHost(host) {
            return false
        }
        return publicOnly.isUrlAllowed(rawUrl)
    }

    /// Linden Lab grid hosts (Android `isTrustedGridHost`):
    /// every `TrustedGridDomains` registry domain and
    /// its subdomains (s1731; previously only
    /// lindenlab.com / secondlife.com, so cleartext
    /// parcel media to secondlife.io /
    /// secondlifegrid.net escaped the denial).
    private static func isTrustedGridHost(_ rawHost: String) -> Bool {
        TrustedGridDomains.isTrustedHost(rawHost)
    }

    /// Capability-map filtering (Android `Caps`
    /// 13c99ecc): entries whose URL fails the
    /// policy are dropped, never contacted; the
    /// seed itself is validated by caller.
    /// Cleartext caps are kept only for loopback,
    /// this grid's cleartext opt-in, or the one
    /// official cleartext path -- ViewerAsset on
    /// Linden Lab's own asset CDN
    /// (asset-cdn.glb.agni.lindenlab.com), without
    /// which sound/material/EEP fetch dies on SL.
    /// Dropped cleartext cap NAMES (never URLs or
    /// tokens) are reported for the user notice,
    /// sorted because Swift dictionaries are
    /// unordered (Android keeps seed order).
    public func filterCapabilityUrlsReportingDropped(
        _ caps: [String: String]
    ) -> (caps: [String: String], droppedCleartextCaps: [String]) {
        var kept: [String: String] = [:]
        var dropped: [String] = []
        for (name, rawUrl) in caps {
            guard let url = try? Self.parseHttpUrl(rawUrl) else {
                continue
            }
            let officialViewerAsset = name == "ViewerAsset"
                && Self.isTrustedGridHost(url.host ?? "")
            let httpsOk = (try? Self.requireHttpsOrLoopback(
                rawUrl,
                allowCleartext: allowCleartextCaps
                    || officialViewerAsset
            )) != nil
            if httpsOk && isUrlAllowed(rawUrl) {
                kept[name] = rawUrl
            } else if !httpsOk
                && url.scheme?.lowercased() == "http"
                && !Self.isLoopbackHost(url.host) {
                dropped.append(name)
            }
        }
        return (kept, dropped.sorted())
    }

    public func filterCapabilityUrls(
        _ caps: [String: String]
    ) -> [String: String] {
        filterCapabilityUrlsReportingDropped(caps).caps
    }

    // MARK: - Redirects

    /// Methods whose request body must never be forwarded across origins on redirect.
    private static let crossOriginBlockedRedirectMethods: Set<String> = [
        "POST",
        "PUT",
        "PATCH",
        "DELETE",
    ]

    /// One redirect hop (Android `validateRedirectHop`):
    /// http(s) only, no userinfo, no https->http
    /// downgrade unless this grid opted into cleartext
    /// caps or it is a GET to Linden Lab's own hosts
    /// (official ViewerAsset CDN path is plain HTTP;
    /// Android 13c99ecc), no cross-host POST/PUT/PATCH/
    /// DELETE (same-host http->https upgrade allowed),
    /// target literal must satisfy this policy.
    public func validateRedirectHop(
        method: String, current: URL, location: String
    ) throws -> URL {
        let trimmed = location.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw EndpointBlockedError("Empty redirect Location header")
        }
        guard let next = URL(string: trimmed, relativeTo: current)?.absoluteURL,
              let scheme = next.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            throw EndpointBlockedError("Blocked redirect to unsupported scheme")
        }
        guard next.user == nil && next.password == nil else {
            throw EndpointBlockedError("Blocked redirect containing URL userinfo")
        }
        guard let nextHost = next.host, !nextHost.isEmpty else {
            throw EndpointBlockedError("Blocked redirect missing target host")
        }
        let currentScheme = current.scheme?.lowercased()
        let upperMethod = method.uppercased()
        // Android 13c99ecc: downgrade followed only for
        // this grid's cleartext opt-in, or a GET to
        // Linden Lab's own hosts. POST downgrade stays
        // blocked by the cross-origin check below.
        let allowDowngrade = allowCleartextCaps
            || (upperMethod == "GET"
                && Self.isTrustedGridHost(nextHost))
        if currentScheme == "https" && scheme != "https"
            && !allowDowngrade {
            throw EndpointBlockedError(
                "Blocked HTTPS-to-HTTP redirect downgrade to \(nextHost)"
            )
        }
        if Self.crossOriginBlockedRedirectMethods.contains(upperMethod) {
            let sameScheme = currentScheme == scheme
            let sameHost = (current.host ?? "").lowercased() == nextHost.lowercased()
            // Same-host http->https upgrade (reverse-
            // proxy fronted OpenSim caps) keeps the
            // request on the host the cap pointed at.
            let sameHostUpgrade = sameHost
                && currentScheme == "http" && scheme == "https"
            if (!sameScheme && !sameHostUpgrade) || !sameHost {
                throw EndpointBlockedError(
                    "Blocked cross-origin \(upperMethod) redirect to \(scheme)://\(nextHost)"
                )
            }
        }
        try validateUrl(next.absoluteString)
        return next
    }

    public struct RedirectDecision: Equatable, Sendable {
        public let nextUrl: URL
        public let nextMethod: String
        public let dropBody: Bool
        /// Strip Authorization/Cookie when the host changes.
        public let stripSensitiveHeaders: Bool
    }

    /// Full hop decision for a URLSession redirect delegate:
    /// status set, `maxRedirects` bound, 303 on non-POST
    /// rewrites to GET with body dropped; a cap POST on
    /// 301/302/303 same-host preserves method and body
    /// like 307/308, never silently becomes a bodyless
    /// GET (Android 13c99ecc; cross-host POST throws in
    /// `validateRedirectHop`), sensitive headers stripped
    /// cross-host. Throws to block.
    public func redirectDecision(
        status: Int, method: String, current: URL,
        location: String, redirectsSoFar: Int
    ) throws -> RedirectDecision {
        guard Self.redirectStatuses.contains(status) else {
            throw EndpointBlockedError("Not a redirect status: \(status)")
        }
        guard redirectsSoFar < Self.maxRedirects else {
            throw EndpointBlockedError(
                "Too many HTTP redirects (max \(Self.maxRedirects))"
            )
        }
        let next = try validateRedirectHop(
            method: method, current: current, location: location
        )
        let upper = method.uppercased()
        let rewrite = status == 303 && upper != "POST"
        return RedirectDecision(
            nextUrl: next,
            nextMethod: rewrite ? "GET" : upper,
            dropBody: rewrite,
            stripSensitiveHeaders: (current.host ?? "").lowercased() != (next.host ?? "").lowercased()
        )
    }

    // MARK: - Login redirects (Android Login.kt)

    private static let multiLabelPublicSuffixes: Set<String> = [
        "co.uk", "org.uk", "ac.uk", "gov.uk", "me.uk", "net.uk",
        "com.au", "net.au", "org.au", "edu.au", "gov.au",
        "co.nz", "org.nz", "net.nz",
        "co.jp", "or.jp", "ne.jp", "ac.jp", "go.jp",
        "com.br", "org.br", "net.br", "gov.br",
        "com.mx", "org.mx", "com.cn", "org.cn", "net.cn",
        "co.kr", "co.in", "org.in", "net.in", "co.za",
        "com.sg", "com.hk", "com.tw",
    ]

    public static func registrableDomain(_ rawHost: String) -> String {
        let host = normalizedHost(rawHost)
        if isIpLiteral(host) || !host.contains(".") { return host }
        let labels = host.split(separator: ".").map(String.init)
        if labels.count <= 2 { return host }
        let lastTwo = "\(labels[labels.count - 2]).\(labels[labels.count - 1])"
        if multiLabelPublicSuffixes.contains(lastTwo) && labels.count >= 3 {
            return "\(labels[labels.count - 3]).\(lastTwo)"
        }
        return lastTwo
    }

    static func isLocalHostTarget(_ rawHost: String) -> Bool {
        let host = normalizedHost(rawHost)
        if isLoopbackHost(host) { return true }
        if let v4 = parseIpv4(host) { return isDisallowedIpv4(v4) }
        if let v6 = parseIpv6(host) { return isDisallowedIpv6(v6) }
        return false
    }

    /// Login `indeterminate` next_url / get_grid_info
    /// `<login>` override validation: no malformed/userinfo
    /// URLs, no https->http downgrade, no cross-site
    /// registrable-domain change, no private/loopback
    /// target unless the initial URL already targets that
    /// local host. DNS-resolution check is G-469-1.
    /// Throws `EndpointBlockedError` ("redirect_blocked"
    /// semantics) without including credentials.
    public static func validateLoginRedirectTarget(
        initialUrl: String, candidateUrl: String
    ) throws -> String {
        func blocked(_ detail: String) -> EndpointBlockedError {
            EndpointBlockedError("redirect_blocked: \(detail)")
        }
        guard let initial = try? parseHttpUrl(initialUrl) else {
            throw blocked("Initial login URL is invalid")
        }
        guard let candidate = try? parseHttpUrl(candidateUrl) else {
            throw blocked("Blocked invalid login redirect target")
        }
        if initial.scheme?.lowercased() == "https"
            && candidate.scheme?.lowercased() != "https" {
            throw blocked("Blocked login redirect downgrading HTTPS to HTTP")
        }
        let initialHost = normalizedHost(initial.host ?? "")
        let candidateHost = normalizedHost(candidate.host ?? "")
        let sameSite: Bool
        if initialHost == candidateHost {
            sameSite = true
        } else if isIpLiteral(initialHost) || isIpLiteral(candidateHost) {
            sameSite = false
        } else {
            sameSite = registrableDomain(initialHost)
                == registrableDomain(candidateHost)
        }
        guard sameSite else {
            throw blocked("Blocked cross-domain login redirect to '\(candidateHost)'")
        }
        if !isLocalHostTarget(initialHost) {
            if isLoopbackHost(candidateHost)
                || isIpv4MappedIpv6Literal(candidateHost) {
                throw blocked(
                    "Blocked login redirect to disallowed local host '\(candidateHost)'"
                )
            }
            if isIpLiteral(candidateHost) && isLocalHostTarget(candidateHost) {
                throw blocked(
                    "Blocked login redirect to non-public IP '\(candidateHost)'"
                )
            }
        }
        return candidate.absoluteString
    }

    // MARK: - Splash / WebView (Android GridSplashPanel)

    /// Valid https URL without userinfo, else nil
    /// (Android `sanitizeOptionalHttpsUrl` contract).
    public static func sanitizeOptionalHttpsUrl(_ raw: String) -> String? {
        guard let url = try? parseHttpUrl(raw),
              url.scheme?.lowercased() == "https" else { return nil }
        return url.absoluteString
    }

    /// First candidate that is valid https, else "".
    public static func selectHttpsSplashUrl(_ candidates: [String?]) -> String {
        for candidate in candidates {
            if let candidate, let clean = sanitizeOptionalHttpsUrl(candidate) {
                return clean
            }
        }
        return ""
    }

    /// WKWebView navigation gate: anything but valid
    /// https is blocked (mixed content never allowed is
    /// the WKWebView default under ATS).
    public static func shouldBlockSplashNavigation(_ target: String) -> Bool {
        sanitizeOptionalHttpsUrl(target) == nil
    }
}

// MARK: - URLSession Redirect Guard & Ephemeral Session Factory

/// Shared `URLSessionTaskDelegate` enforcing `EndpointSecurityPolicy.redirectDecision`
/// on every HTTP redirect hop:
/// - Tracks per-task redirect counts up to `EndpointSecurityPolicy.maxRedirects`.
/// - Rejects HTTPS-to-HTTP downgrades (cleartext-opted grids and GETs to
///   Linden Lab hosts excepted), cross-origin POST/PUT/PATCH/DELETE
///   redirects, userinfo, non-HTTP(S) schemes, and non-public hosts
///   under `.publicOnly`.
/// - Strips `Authorization`, `Cookie`, and `Proxy-Authorization` on cross-host hops.
/// - Rewrites 303 on non-POST to GET and drops the body; same-host cap
///   POSTs on 301/302/303 keep method and body (restored below when
///   URLSession's proposed request already stripped them).
public final class EndpointPolicyRedirectDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    public typealias TargetUrlValidator = @Sendable (URL) -> Bool

    public let policy: EndpointSecurityPolicy
    public let targetUrlValidator: TargetUrlValidator?
    private let lock = NSLock()
    private var redirectCounts: [Int: Int] = [:]

    private static let sensitiveHeaderNames: Set<String> = [
        "authorization",
        "cookie",
        "proxy-authorization",
    ]

    private static let bodyHeaderNames: Set<String> = [
        "content-length",
        "content-type",
        "transfer-encoding",
    ]

    public init(
        policy: EndpointSecurityPolicy = .publicOnly,
        targetUrlValidator: TargetUrlValidator? = nil
    ) {
        self.policy = policy
        self.targetUrlValidator = targetUrlValidator
        super.init()
    }

    /// Pure redirect-resolution helper shared by `URLSessionTaskDelegate` and unit tests.
    /// Returns a sanitized `URLRequest` when the hop is permitted, or `nil` to block.
    public func resolveRedirect(
        taskIdentifier: Int,
        response: HTTPURLResponse,
        originalRequest: URLRequest?,
        newRequest: URLRequest
    ) -> URLRequest? {
        guard let currentURL = response.url ?? originalRequest?.url else {
            clearRedirectCount(for: taskIdentifier)
            return nil
        }
        let method = originalRequest?.httpMethod ?? newRequest.httpMethod ?? "GET"
        let location = Self.extractLocationHeader(from: response) ?? newRequest.url?.absoluteString ?? ""

        lock.lock()
        let redirectsSoFar = redirectCounts[taskIdentifier, default: 0]
        lock.unlock()

        guard let decision = try? policy.redirectDecision(
            status: response.statusCode,
            method: method,
            current: currentURL,
            location: location,
            redirectsSoFar: redirectsSoFar
        ) else {
            clearRedirectCount(for: taskIdentifier)
            return nil
        }

        if let targetUrlValidator, !targetUrlValidator(decision.nextUrl) {
            clearRedirectCount(for: taskIdentifier)
            return nil
        }

        lock.lock()
        redirectCounts[taskIdentifier] = redirectsSoFar + 1
        lock.unlock()

        var sanitized = newRequest
        sanitized.url = decision.nextUrl
        sanitized.httpMethod = decision.nextMethod
        if decision.dropBody {
            sanitized.httpBody = nil
            sanitized.httpBodyStream = nil
            Self.stripHeaders(Self.bodyHeaderNames, from: &sanitized)
        } else if sanitized.httpBody == nil,
                  sanitized.httpBodyStream == nil,
                  let originalRequest {
            // URLSession proposes a bodyless GET for
            // 301/302/303; a preserved cap POST gets its
            // body and body headers back verbatim.
            sanitized.httpBody = originalRequest.httpBody
            sanitized.httpBodyStream = originalRequest.httpBodyStream
            for name in ["Content-Type", "Content-Length"] {
                if sanitized.value(forHTTPHeaderField: name) == nil,
                   let value = originalRequest
                       .value(forHTTPHeaderField: name) {
                    sanitized.setValue(value, forHTTPHeaderField: name)
                }
            }
        }
        if decision.stripSensitiveHeaders {
            Self.stripHeaders(Self.sensitiveHeaderNames, from: &sanitized)
        }
        return sanitized
    }

    public func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        let next = resolveRedirect(
            taskIdentifier: task.taskIdentifier,
            response: response,
            originalRequest: task.currentRequest ?? task.originalRequest,
            newRequest: request
        )
        completionHandler(next)
    }

    public func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didCompleteWithError error: Error?
    ) {
        clearRedirectCount(for: task.taskIdentifier)
    }

    /// c964: per-grid unverified-TLS opt-in at the
    /// transport layer (Android 13c99ecc
    /// insecureTlsPolicyClient / NoVerifySSLCert).
    /// Only a server-trust challenge on an opted-in
    /// grid's session accepts the presented trust
    /// (chain + hostname both unverified, matching
    /// Android/official viewer); everything else
    /// performs default handling, so strict grids
    /// keep full system verification. Sessions not
    /// built by EndpointPolicySessionFactory/holder
    /// have no such delegate and stay strict.
    public func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (
            URLSession.AuthChallengeDisposition,
            URLCredential?
        ) -> Void
    ) {
        guard policy.acceptsUnverifiedServerTrust(
                  authenticationMethod: challenge
                      .protectionSpace.authenticationMethod
              ),
              let serverTrust = challenge
                  .protectionSpace.serverTrust else {
            completionHandler(.performDefaultHandling, nil)
            return
        }
        completionHandler(
            .useCredential,
            URLCredential(trust: serverTrust)
        )
    }

    private func clearRedirectCount(for taskIdentifier: Int) {
        lock.lock()
        redirectCounts.removeValue(forKey: taskIdentifier)
        lock.unlock()
    }

    private static func extractLocationHeader(from response: HTTPURLResponse) -> String? {
        for (rawKey, rawValue) in response.allHeaderFields {
            if let key = rawKey as? String, key.lowercased() == "location" {
                return rawValue as? String ?? String(describing: rawValue)
            }
        }
        return nil
    }

    private static func stripHeaders(_ lowercasedNames: Set<String>, from request: inout URLRequest) {
        guard let existing = request.allHTTPHeaderFields, !existing.isEmpty else { return }
        for key in existing.keys where lowercasedNames.contains(key.lowercased()) {
            request.setValue(nil, forHTTPHeaderField: key)
        }
    }
}

/// Shared factory for ephemeral, foreground-only, redirect-guarded `URLSession`
/// instances bound to an `EndpointSecurityPolicy` (no disk cache, no shared cookie jar).
public enum EndpointPolicySessionFactory {
    public static func makeEphemeralConfiguration(
        timeoutIntervalForRequest: TimeInterval? = nil,
        timeoutIntervalForResource: TimeInterval? = nil,
        protocolClasses: [AnyClass]? = nil
    ) -> URLSessionConfiguration {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        #if !canImport(FoundationNetworking)
            config.waitsForConnectivity = false
        #endif
        if let timeoutIntervalForRequest {
            config.timeoutIntervalForRequest = timeoutIntervalForRequest
        }
        if let timeoutIntervalForResource {
            config.timeoutIntervalForResource = timeoutIntervalForResource
        }
        if let protocolClasses {
            config.protocolClasses = protocolClasses
        }
        return config
    }

    public static func makeSession(
        policy: EndpointSecurityPolicy = .publicOnly,
        timeoutIntervalForRequest: TimeInterval? = nil,
        timeoutIntervalForResource: TimeInterval? = nil,
        delegateQueue: OperationQueue? = nil,
        targetUrlValidator: EndpointPolicyRedirectDelegate.TargetUrlValidator? = nil,
        protocolClasses: [AnyClass]? = nil
    ) -> URLSession {
        let config = makeEphemeralConfiguration(
            timeoutIntervalForRequest: timeoutIntervalForRequest,
            timeoutIntervalForResource: timeoutIntervalForResource,
            protocolClasses: protocolClasses
        )
        return makeSession(
            configuration: config,
            policy: policy,
            delegateQueue: delegateQueue,
            targetUrlValidator: targetUrlValidator
        )
    }

    public static func makeSession(
        configuration: URLSessionConfiguration,
        policy: EndpointSecurityPolicy = .publicOnly,
        delegateQueue: OperationQueue? = nil,
        targetUrlValidator: EndpointPolicyRedirectDelegate.TargetUrlValidator? = nil
    ) -> URLSession {
        let delegate = EndpointPolicyRedirectDelegate(
            policy: policy,
            targetUrlValidator: targetUrlValidator
        )
        return URLSession(configuration: configuration, delegate: delegate, delegateQueue: delegateQueue)
    }
}

/// Thread-safe holder for a lifecycle-managed pinned HTTP transport and ephemeral
/// `URLSession` bound to an `EndpointSecurityPolicy`. Cleanly invalidates replaced
/// transports and sessions on policy switch, logout, and `deinit` so stale
/// redirect or DNS-pinning policies never persist.
public final class EndpointPolicySessionHolder: @unchecked Sendable {
    private let lock = NSLock()
    private let timeoutIntervalForRequest: TimeInterval?
    private let timeoutIntervalForResource: TimeInterval?
    private let transportFactory: (EndpointSecurityPolicy, TimeInterval) -> PinnedHttpTransport
    private let targetUrlValidator: EndpointPolicyRedirectDelegate.TargetUrlValidator?
    private let protocolClasses: [AnyClass]?
    private var policy: EndpointSecurityPolicy
    private var session: URLSession
    private var pinnedTransport: PinnedHttpTransport

    public convenience init(
        policy: EndpointSecurityPolicy = .publicOnly,
        timeoutIntervalForRequest: TimeInterval? = nil,
        timeoutIntervalForResource: TimeInterval? = nil,
        targetUrlValidator: EndpointPolicyRedirectDelegate.TargetUrlValidator? = nil,
        protocolClasses: [AnyClass]? = nil,
        resolver: @escaping (String) throws -> [PinnedAddress] = PinnedDnsResolver.resolve
    ) {
        self.init(
            policy: policy,
            timeoutIntervalForRequest: timeoutIntervalForRequest,
            timeoutIntervalForResource: timeoutIntervalForResource,
            targetUrlValidator: targetUrlValidator,
            protocolClasses: protocolClasses,
            transportFactory: { activePolicy, timeout in
                PinnedHttpTransport(
                    endpointPolicy: activePolicy,
                    defaultTimeoutInterval: timeout,
                    resolver: resolver
                )
            }
        )
    }

    init(
        policy: EndpointSecurityPolicy = .publicOnly,
        timeoutIntervalForRequest: TimeInterval? = nil,
        timeoutIntervalForResource: TimeInterval? = nil,
        targetUrlValidator: EndpointPolicyRedirectDelegate.TargetUrlValidator? = nil,
        protocolClasses: [AnyClass]? = nil,
        transportFactory: @escaping (EndpointSecurityPolicy, TimeInterval) -> PinnedHttpTransport
    ) {
        self.policy = policy
        self.timeoutIntervalForRequest = timeoutIntervalForRequest
        self.timeoutIntervalForResource = timeoutIntervalForResource
        self.targetUrlValidator = targetUrlValidator
        self.protocolClasses = protocolClasses
        self.transportFactory = transportFactory
        let effectiveTimeout = timeoutIntervalForResource
            ?? timeoutIntervalForRequest
            ?? PinnedHttpTransport.defaultTimeoutSeconds
        self.pinnedTransport = transportFactory(policy, effectiveTimeout)
        self.session = Self.makeSession(
            policy: policy,
            timeoutIntervalForRequest: timeoutIntervalForRequest,
            timeoutIntervalForResource: timeoutIntervalForResource,
            targetUrlValidator: targetUrlValidator,
            protocolClasses: protocolClasses
        )
    }

    deinit {
        pinnedTransport.cancelAll()
        session.invalidateAndCancel()
    }

    private static func makeSession(
        policy: EndpointSecurityPolicy,
        timeoutIntervalForRequest: TimeInterval?,
        timeoutIntervalForResource: TimeInterval?,
        targetUrlValidator: EndpointPolicyRedirectDelegate.TargetUrlValidator?,
        protocolClasses: [AnyClass]?
    ) -> URLSession {
        let config = EndpointPolicySessionFactory.makeEphemeralConfiguration(
            timeoutIntervalForRequest: timeoutIntervalForRequest,
            timeoutIntervalForResource: timeoutIntervalForResource
        )
        if let protocolClasses {
            config.protocolClasses = protocolClasses
        }
        return EndpointPolicySessionFactory.makeSession(
            configuration: config,
            policy: policy,
            targetUrlValidator: targetUrlValidator
        )
    }

    public var currentPolicy: EndpointSecurityPolicy {
        lock.lock()
        defer { lock.unlock() }
        return policy
    }

    public var currentSession: URLSession {
        lock.lock()
        defer { lock.unlock() }
        return session
    }

    public var currentConfiguration: URLSessionConfiguration {
        currentSession.configuration
    }

    private var defaultTimeoutInterval: TimeInterval {
        timeoutIntervalForResource
            ?? timeoutIntervalForRequest
            ?? PinnedHttpTransport.defaultTimeoutSeconds
    }

    /// Updates the active policy, cancelling in-flight pinned connections,
    /// invalidating the prior `URLSession`, and creating a fresh pinned
    /// transport and redirect-guarded session when the policy changes.
    public func updatePolicy(_ newPolicy: EndpointSecurityPolicy) {
        lock.lock()
        guard newPolicy != policy else {
            lock.unlock()
            return
        }
        let previousSession = session
        let previousTransport = pinnedTransport
        policy = newPolicy
        pinnedTransport = transportFactory(newPolicy, defaultTimeoutInterval)
        session = Self.makeSession(
            policy: newPolicy,
            timeoutIntervalForRequest: timeoutIntervalForRequest,
            timeoutIntervalForResource: timeoutIntervalForResource,
            targetUrlValidator: targetUrlValidator,
            protocolClasses: protocolClasses
        )
        lock.unlock()
        previousTransport.cancelAll()
        previousSession.invalidateAndCancel()
    }

    /// Always cancels active pinned connections, invalidates the current
    /// `URLSession`, and creates fresh instances bound to `policy` (called on
    /// logout or grid switch).
    public func resetAndInvalidate(policy newPolicy: EndpointSecurityPolicy = .publicOnly) {
        lock.lock()
        let previousSession = session
        let previousTransport = pinnedTransport
        policy = newPolicy
        pinnedTransport = transportFactory(newPolicy, defaultTimeoutInterval)
        session = Self.makeSession(
            policy: newPolicy,
            timeoutIntervalForRequest: timeoutIntervalForRequest,
            timeoutIntervalForResource: timeoutIntervalForResource,
            targetUrlValidator: targetUrlValidator,
            protocolClasses: protocolClasses
        )
        lock.unlock()
        previousTransport.cancelAll()
        previousSession.invalidateAndCancel()
    }

    /// Defense-in-depth GET request validating `url` against the active policy
    /// before dispatching through the pinned `Network.framework` HTTP transport
    /// with `HttpResponseCapPolicy.defaultMaxResponseBytes` enforced.
    public func data(from url: URL) async throws -> (Data, URLResponse) {
        try await boundedData(
            from: url,
            maxResponseBytes: HttpResponseCapPolicy.defaultMaxResponseBytes
        )
    }

    /// Defense-in-depth request validating `request.url` against the active policy
    /// before dispatching through the pinned `Network.framework` HTTP transport
    /// with `HttpResponseCapPolicy.defaultMaxResponseBytes` enforced.
    public func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        try await boundedData(
            for: request,
            maxResponseBytes: HttpResponseCapPolicy.defaultMaxResponseBytes
        )
    }

    /// Defense-in-depth GET request validating `url` against the active policy
    /// and enforcing DNS pinning plus `HttpResponseCapPolicy` streaming caps.
    /// When custom `protocolClasses` are injected for `URLProtocol`-stubbed
    /// unit tests, dispatches through the redirect-guarded `URLSession`.
    func boundedData(
        from url: URL,
        maxResponseBytes: Int = HttpResponseCapPolicy.defaultMaxResponseBytes
    ) async throws -> (Data, URLResponse) {
        let (activePolicy, activeSession, activeTransport) = snapshotState()
        try activePolicy.validateUrl(url.absoluteString)
        if protocolClasses != nil {
            return try await activeSession.boundedData(
                from: url,
                maxResponseBytes: maxResponseBytes
            )
        }
        let (data, response) = try await activeTransport.execute(
            url: url,
            method: "GET",
            maxResponseBytes: maxResponseBytes
        )
        return (data, response)
    }

    /// Defense-in-depth request validating `request.url` against the active policy
    /// and enforcing DNS pinning plus `HttpResponseCapPolicy` streaming caps.
    /// When custom `protocolClasses` are injected for `URLProtocol`-stubbed
    /// unit tests, dispatches through the redirect-guarded `URLSession`.
    func boundedData(
        for request: URLRequest,
        maxResponseBytes: Int = HttpResponseCapPolicy.defaultMaxResponseBytes
    ) async throws -> (Data, URLResponse) {
        let (activePolicy, activeSession, activeTransport) = snapshotState()
        guard let url = request.url else {
            throw EndpointBlockedError("Request is missing a URL")
        }
        try activePolicy.validateUrl(url.absoluteString)
        if protocolClasses != nil {
            return try await activeSession.boundedData(
                for: request,
                maxResponseBytes: maxResponseBytes
            )
        }
        let (data, response) = try await activeTransport.execute(
            request: request,
            maxResponseBytes: maxResponseBytes
        )
        return (data, response)
    }

    private func snapshotState() -> (EndpointSecurityPolicy, URLSession, PinnedHttpTransport) {
        lock.lock()
        defer { lock.unlock() }
        return (policy, session, pinnedTransport)
    }
}

// Mirror cycle 882 (iOS): TrustedGridDomains registry.
// Android core TrustedGridDomains.kt (<=1eea9094, contract
// read live c880): canonical official Linden Lab / Second
// Life domain suffixes shared by EndpointPolicy trust,
// GridPlatform detection and the Android cleartext-denial
// parity test, so code checks and platform rules cannot
// drift. iOS had no implementation (c880 code search; only
// a SESSION-1716 docs mention).
// iOS parameters (translation, never copy): single window,
// touch login sheet; Info.plist declares no ATS
// NSExceptionDomains (media-only arbitrary loads, scoped
// in code), so parity is the pinned empty exception set
// `EndpointSecurityPolicy.atsExceptionDomains`, never a
// per-domain cleartext widening; trust failure surfaces
// as the existing
// endpoint-security error in the presenting sheet, never a
// "trusted" badge, never a modal steal. Hosts normally
// arrive from Foundation URL parsing (already IDNA/
// punycode); raw user-typed grid hosts are checked on
// submit, not per keystroke.
// Guarded divergences from Android (c880 defects 1+3):
// bracketed hosts never trust (brackets are IPv6-literal
// syntax, never a DNS suffix), and any character outside
// [a-z0-9.-] after ASCII folding rejects, so embedded
// control/NUL/underscore/Unicode lookalikes fail closed.
enum TrustedGridDomains {
    // Alphabetical, lowercase, no leading dot (Android
    // linkedSetOf order preserved for parity diffing).
    static let domains: [String] = [
        "lindenlab.com",
        "secondlife.com",
        "secondlife.io",
        "secondlifegrid.net",
    ]

    static func isTrustedHost(_ rawHost: String?) -> Bool {
        guard let rawHost else { return false }
        // Trim surrounding whitespace, ASCII-fold case
        // (never locale-sensitive: Turkish-i class bug),
        // strip trailing root dot(s).
        var host = rawHost.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        host = String(host.unicodeScalars.map { scalar in
            if scalar.value >= 65, scalar.value <= 90 {
                return Character(
                    UnicodeScalar(scalar.value + 32)!
                )
            }
            return Character(scalar)
        })
        while host.hasSuffix(".") { host.removeLast() }
        guard !host.isEmpty,
              !host.hasPrefix("."),
              !host.contains("..")
        else { return false }
        // Fail closed on brackets, controls, underscores,
        // percent escapes and non-ASCII lookalikes.
        for scalar in host.unicodeScalars {
            let v = scalar.value
            let ok = (v >= 97 && v <= 122)
                || (v >= 48 && v <= 57)
                || v == 45 || v == 46
            if !ok { return false }
        }
        return matches(host: host, domains: domains)
    }

    static func matches(host: String, domains: [String]) -> Bool {
        domains.contains { domain in
            host == domain || host.hasSuffix("." + domain)
        }
    }
}

// Session 1849 (iOS): HTTPS-only domain registry.
// Android CoilImageHttpGuard.HTTPS_ONLY_DOMAINS after
// ff40c49b (read live s1849): Linden Lab domains plus
// github.com / api.github.com / githubusercontent.com.
// OSgrid and Kitely were REMOVED there -- their OpenSim
// regions may serve cleartext caps/tiles, so they are
// not hardcoded HTTPS-only; unscoped cleartext to them
// is still rejected by the strict default policies, and
// parcel-media cleartext follows the arbitrary-public-
// host rule. iOS already matched on the grid side
// (TrustedGridDomains is Linden-Lab-only, ATS exception
// set empty) but parcel-media cleartext to the GitHub
// update domains was still allowed -- this registry
// closes that. Host hardening (trim, ASCII fold,
// trailing-dot strip, bracket/control/lookalike fail-
// closed) is TrustedGridDomains' own, shared via
// matches(host:domains:) after its normalization gate:
// isHttpsOnlyHost first runs the trusted check (which
// normalizes), then re-checks the GitHub suffixes on a
// host that passed the same character gate. iOS
// parameters: no ATS NSExceptionDomains widening, no
// sheet/badge surface -- denial is silent in the
// existing parcel-media scope.
enum HttpsOnlyDomains {
    fileprivate static let updateDomains: [String] = [
        "github.com",
        "api.github.com",
        "githubusercontent.com",
    ]

    fileprivate static func isHttpsOnlyHost(_ rawHost: String?) -> Bool {
        if TrustedGridDomains.isTrustedHost(rawHost) {
            return true
        }
        guard let rawHost else { return false }
        var host = rawHost.trimmingCharacters(
            in: .whitespacesAndNewlines
        ).lowercased()
        while host.hasSuffix(".") { host.removeLast() }
        guard !host.isEmpty,
              !host.hasPrefix("."),
              !host.contains("..")
        else { return false }
        for scalar in host.unicodeScalars {
            let v = scalar.value
            let ok = (v >= 97 && v <= 122)
                || (v >= 48 && v <= 57)
                || v == 45 || v == 46
            if !ok { return false }
        }
        return TrustedGridDomains.matches(
            host: host, domains: updateDomains
        )
    }
}

// Session 1752 (iOS), landing the c908 stage:
// GridPlatform detection (Android GridCapabilities.kt
// enum + detect(), read live @744e7981 c908; iOS had
// only the c882 comment naming it). Pure classification
// for later capability gates -- consumers (seed cap,
// STUN defaults, DirectDelivery, UDP inventory
// fallback, PBR, export) land one at a time, none
// invented here. iOS parameters: the shell's own grid
// key (agni/aditi/osgrid/kitely/custom/local, DEBUG
// opensim-local, legacy mock), Foundation URL host
// parsing, the SimulatorFeatures dictionary the
// session already holds (null value still counts as
// present, Android parity). Guarded divergences:
// mock -> local and opensim-local -> opensim (iOS-only
// keys, key-first so the DEBUG grid is OPENSIM before
// features load); custom falls through to host/
// features (Android isCustom only at step 5, so a
// custom grid on a trusted host is still SECOND_LIFE);
// ASCII-only case fold, never locale; trusted check
// routes through TrustedGridDomains.isTrustedHost
// (fail-closed), never re-implemented; URL host for
// [::1] arrives unbracketed and is compared exactly,
// brackets never stripped off a typed host.
// Preserved-and-disclosed (parity, not defects to
// silently fix): key-first precedence (agni key +
// foreign host still SECOND_LIFE -- detect() is NOT
// host authentication, EndpointSecurity trust stays
// authoritative); catch-all unknown public host ->
// OPENSIM; UNKNOWN only with no key/host/features/grid.
enum GridPlatform: Equatable {
    case secondLife
    case opensim
    case local
    case unknown

    private static func asciiFoldedKey(
        _ key: String?
    ) -> String {
        guard let key else { return "" }
        let trimmed = key.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        return String(trimmed.unicodeScalars.map { s in
            if s.value >= 65, s.value <= 90 {
                return Character(
                    UnicodeScalar(s.value + 32)!
                )
            }
            return Character(s)
        })
    }

    static func isSecondLifeKey(_ key: String?) -> Bool {
        let folded = asciiFoldedKey(key)
        return folded == "agni" || folded == "aditi"
    }

    static func detect(
        gridKey: String?,
        loginUrl: String?,
        simulatorFeatures: [String: String?]?,
        hasGridInfoUrl: Bool = false,
        isCustomGrid: Bool = false
    ) -> GridPlatform {
        switch asciiFoldedKey(gridKey) {
        case "local", "legacy-mock", "mock":
            return .local
        case "agni", "aditi":
            return .secondLife
        case "osgrid", "kitely", "opensim-local":
            return .opensim
        default:
            break
        }
        let hasExtras = simulatorFeatures?
            .keys.contains("OpenSimExtras") ?? false
        let host = loginUrl.flatMap {
            URL(string: $0.trimmingCharacters(
                in: .whitespacesAndNewlines
            ))?.host
        } ?? ""
        let foldedHost = asciiFoldedKey(host)
        if foldedHost == "127.0.0.1"
            || foldedHost == "localhost"
            || foldedHost == "::1" {
            return hasExtras ? .opensim : .local
        }
        if TrustedGridDomains.isTrustedHost(host) {
            return .secondLife
        }
        if hasExtras { return .opensim }
        if hasGridInfoUrl || isCustomGrid {
            return .opensim
        }
        if !foldedHost.isEmpty { return .opensim }
        return .unknown
    }
}

// Session 1753 (iOS): GridCapabilityProfile derived
// flags -- the first GridPlatform capability consumer
// (Android GridCapabilities.kt GridCapabilityProfile
// getters + Caps.kt constants, read live @903dfe2c;
// code search: no iOS profile/flag names existed).
// Pure value type beside GridPlatform; session wiring
// (seed fetch, separator/generation guard, limits,
// SLua targets) lands separately, none invented here.
// iOS parameters: capabilities/extras dictionaries
// the session already holds, plus
// simulatorFeatureBooleans carrying ONLY genuine
// Boolean-typed SimulatorFeatures values -- Android
// casts `as? Boolean`, so a string "false" never
// disables PBR and a string "true" never enables
// BakesOnMesh; the caller must not string-coerce.
// Construction always cleans like Android
// fromSessionData (blank key/value caps dropped, seed
// trimmed, OpenSimExtras isolated to .opensim), so no
// raw uncleaned profile can exist. Preserved parity,
// disclosed: DirectDelivery and UDP inventory fallback
// admit .unknown (Android excludes only LOCAL/OPENSIM
// resp. SECOND_LIFE); export-supported compares
// case-insensitively with NO trim (" true " is false).
// Session 1759 (iOS): SLua script targets + per-grid
// server limits (Android GridCapabilities.kt
// supportsSlua/sluaTargetWireValue/
// supportedScriptTargets/GridServerLimits and
// Models.kt ScriptTarget, read live @fa03eb6d; iOS
// profile had none of them). Typed feature inputs
// (strings/numbers/lists beside the s1753 booleans)
// mirror Android's single Any? SimulatorFeatures
// value: the caller puts each value in exactly one
// typed dictionary, never string-coerced copies.
// Preserved parity: number truthiness truncates to
// Int first (0.5 is false), string truthiness is
// only trimmed "true"/"1", explicit SLua target
// wins over advertised lists, advertised "luau"
// wins over "slua", default wire value is "luau",
// OpenSimExtras ranges beat feature ranges and stay
// isolated to .opensim, login max-agent-groups is
// only a fallback. Guarded divergence: non-finite
// or out-of-Int-range numbers yield nil instead of
// trapping (Kotlin toInt saturates; no limit is
// safer than a wrong one).
enum GridScriptTarget: Equatable {
    case mono
    case lsl2
    case slua

    var wireValue: String {
        switch self {
        case .mono: return "mono"
        case .lsl2: return "lsl2"
        case .slua: return "luau"
        }
    }

    var isMono: Bool { self == .mono }
    var isSlua: Bool { self == .slua }

    func wireValue(sluaOverride: String?) -> String {
        guard self == .slua else { return wireValue }
        let trimmed = sluaOverride?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased() ?? ""
        return trimmed.isEmpty ? wireValue : trimmed
    }

    static func fromMonoFlag(_ isMono: Bool)
        -> GridScriptTarget {
        isMono ? .mono : .lsl2
    }

    static func fromWireValue(_ raw: String?)
        -> GridScriptTarget {
        switch raw?.trimmingCharacters(
            in: .whitespacesAndNewlines
        ).lowercased() {
        case "lsl2", "lso": return .lsl2
        case "luau", "slua": return .slua
        default: return .mono
        }
    }
}

/// Per-grid simulator limits; nil means the simulator
/// did not advertise an explicit limit (Android
/// GridServerLimits).
struct GridServerLimits: Equatable {
    var maxAgentGroups: Int?
    var maxInventoryItemsTransfer: Int?
    var sayRange: Double?
    var shoutRange: Double?
    var whisperRange: Double?
    var meshUploadEnabled: Bool?
}

struct GridCapabilityProfile: Equatable {
    let platform: GridPlatform
    let seedCapabilityUrl: String
    let capabilities: [String: String]
    let openSimExtras: [String: String]
    let simulatorFeatureBooleans: [String: Bool]
    let simulatorFeatureStrings: [String: String]
    let simulatorFeatureNumbers: [String: Double]
    let simulatorFeatureLists: [String: [String]]
    let loginMaxAgentGroups: Int?

    init(
        platform: GridPlatform = .unknown,
        seedCapabilityUrl: String = "",
        capabilities: [String: String] = [:],
        openSimExtras: [String: String] = [:],
        simulatorFeatureBooleans: [String: Bool] = [:],
        simulatorFeatureStrings: [String: String] = [:],
        simulatorFeatureNumbers: [String: Double] = [:],
        simulatorFeatureLists: [String: [String]] = [:],
        loginMaxAgentGroups: Int? = nil
    ) {
        self.platform = platform
        self.seedCapabilityUrl = seedCapabilityUrl
            .trimmingCharacters(
                in: .whitespacesAndNewlines
            )
        self.capabilities = capabilities.filter { entry in
            !entry.key.trimmingCharacters(
                in: .whitespacesAndNewlines
            ).isEmpty
                && !entry.value.trimmingCharacters(
                    in: .whitespacesAndNewlines
                ).isEmpty
        }
        self.openSimExtras = platform == .opensim
            ? openSimExtras : [:]
        self.simulatorFeatureBooleans =
            simulatorFeatureBooleans
        self.simulatorFeatureStrings =
            simulatorFeatureStrings
        self.simulatorFeatureNumbers =
            simulatorFeatureNumbers
        self.simulatorFeatureLists = simulatorFeatureLists
        self.loginMaxAgentGroups = loginMaxAgentGroups
    }

    func capability(_ name: String) -> String? {
        guard let value = capabilities[name],
              !value.trimmingCharacters(
                  in: .whitespacesAndNewlines
              ).isEmpty
        else { return nil }
        return value
    }

    private func hasCapability(_ name: String) -> Bool {
        capability(name) != nil
    }

    var singleUseSeedCapability: Bool {
        platform == .secondLife
    }

    var supportsSlStunDefaults: Bool {
        platform == .secondLife
    }

    var supportsAis3: Bool {
        hasCapability("InventoryAPIv3")
    }

    var supportsDirectDelivery: Bool {
        platform != .local && platform != .opensim
            && hasCapability("DirectDelivery")
    }

    var supportsFetchInventory2: Bool {
        hasCapability("FetchInventoryDescendents2")
            || hasCapability("FetchInventory2")
    }

    var supportsUdpInventoryFolderFetch: Bool {
        platform != .secondLife
    }

    var supportsViewerAsset: Bool {
        hasCapability("ViewerAsset")
    }

    var supportsPbrMaterials: Bool {
        supportsViewerAsset && platform != .local
            && simulatorFeatureBooleans[
                "PBRTerrainEnabled"
            ] != false
    }

    var supportsBakesOnMesh: Bool {
        hasCapability("UpdateAvatarAppearance")
            || simulatorFeatureBooleans[
                "BakesOnMeshEnabled"
            ] == true
    }

    var supportsWebRtcVoice: Bool {
        hasCapability("ProvisionVoiceAccountRequest")
    }

    var supportsNewFileUpload: Bool {
        hasCapability("NewFileAgentInventory")
    }

    var supportsEnvironmentCap: Bool {
        hasCapability("ExtEnvironment")
    }

    var supportsOfflineMsgsCap: Bool {
        hasCapability("ReadOfflineMsgs")
    }

    var supportsServerChatHistoryCap: Bool {
        hasCapability(
            "PersistentChatConversationsRequest"
        )
            && hasCapability(
                "PersistentChatHistoryRequest"
            )
    }

    var supportsMapLayerCap: Bool {
        hasCapability("MapLayer")
    }

    var supportsServerReleaseNotes: Bool {
        hasCapability("ServerReleaseNotes")
    }

    var supportsUploadBakedTexture: Bool {
        hasCapability("UploadBakedTexture")
    }

    var supportsOpenSimExport: Bool {
        platform == .opensim
            && openSimExtras["export-supported"]?
            .lowercased() == "true"
    }

    private func isTruthyFeatureFlag(_ key: String)
        -> Bool {
        if simulatorFeatureBooleans[key] == true {
            return true
        }
        if let number = simulatorFeatureNumbers[key],
           let int = Self.intValue(number), int != 0 {
            return true
        }
        let string = simulatorFeatureStrings[key]?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        return string == "true" || string == "1"
    }

    private var advertisedScriptTargets: [String] {
        ["ScriptTargets", "SupportedScriptTargets",
         "ScriptLanguages"].flatMap { key in
            (simulatorFeatureLists[key] ?? []).compactMap {
                entry in
                let cleaned = entry.trimmingCharacters(
                    in: .whitespacesAndNewlines
                )
                .lowercased()
                return cleaned.isEmpty ? nil : cleaned
            }
        }
    }

    /// Region advertises SLua (Luau) compilation.
    var supportsSlua: Bool {
        if isTruthyFeatureFlag("SLuaEnabled")
            || isTruthyFeatureFlag("LuauEnabled")
            || isTruthyFeatureFlag("SluaEnabled") {
            return true
        }
        return advertisedScriptTargets.contains {
            $0 == "luau" || $0 == "slua"
        }
    }

    /// Exact wire `target` for SLua compilation.
    var sluaTargetWireValue: String {
        let explicit = (simulatorFeatureStrings["SLuaTarget"]
            ?? simulatorFeatureStrings["ScriptTargetSLua"])?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased() ?? ""
        if !explicit.isEmpty { return explicit }
        let advertised = advertisedScriptTargets
        if advertised.contains("luau") { return "luau" }
        if advertised.contains("slua") { return "slua" }
        return GridScriptTarget.slua.wireValue
    }

    var supportedScriptTargets: [GridScriptTarget] {
        supportsSlua ? [.mono, .lsl2, .slua]
            : [.mono, .lsl2]
    }

    private static func intValue(_ number: Double)
        -> Int? {
        guard number.isFinite,
              number >= Double(Int.min),
              number <= Double(Int.max) else { return nil }
        return Int(number)
    }

    private func featureInt(_ key: String) -> Int? {
        if let number = simulatorFeatureNumbers[key],
           let int = Self.intValue(number) {
            return int
        }
        guard let string = simulatorFeatureStrings[key]
        else { return nil }
        return Int(string.trimmingCharacters(
            in: .whitespacesAndNewlines
        ))
    }

    private func featureRange(
        extrasKey: String, featureKey: String
    ) -> Double? {
        if let extra = openSimExtras[extrasKey],
           let value = Double(extra.trimmingCharacters(
               in: .whitespacesAndNewlines
           )) {
            return value
        }
        if let number = simulatorFeatureNumbers[featureKey] {
            return number
        }
        guard let string =
            simulatorFeatureStrings[featureKey]
        else { return nil }
        return Double(string.trimmingCharacters(
            in: .whitespacesAndNewlines
        ))
    }

    var serverLimits: GridServerLimits {
        GridServerLimits(
            maxAgentGroups: featureInt("MaxAgentGroups")
                ?? loginMaxAgentGroups,
            maxInventoryItemsTransfer: featureInt("MaxInventoryItemsTransfer"),
            sayRange: featureRange(
                extrasKey: "say-range",
                featureKey: "SayRange"
            ),
            shoutRange: featureRange(
                extrasKey: "shout-range",
                featureKey: "ShoutRange"
            ),
            whisperRange: featureRange(
                extrasKey: "whisper-range",
                featureKey: "WhisperRange"
            ),
            meshUploadEnabled: simulatorFeatureBooleans[
                "MeshUploadEnabled"
            ]
                ?? simulatorFeatureBooleans[
                    "MeshRezEnabled"
                ]
        )
    }
}

// Session 1735 (iOS), landing the s1733 stage:
// Shared Media external-open guard + HTTPS-to-
// HTTP downgrade detection (Android c7a4bbf1,
// vectors in SharedMediaSheetLogicTest). The
// external-open decision is the parcel-media
// scope above plus the active-probe guard
// block: a target the probe blocked must not
// be handed to the external browser either.
// Wired in SharedMediaSheetView (external-open
// validation + top-level navigation delegate).
enum SharedMediaExternalGuardPolicy {
    /// Android `canOpenExternalUrl`: suppressed
    /// whenever the active probe blocked the target;
    /// otherwise the parcel-media scope decides
    /// (public http/https allowed, loopback/private
    /// literals, userinfo, cleartext trusted-grid
    /// hosts and non-http(s) schemes refused).
    static func canOpenExternalUrl(
        _ rawUrl: String, isBlockedByGuard: Bool
    ) -> Bool {
        guard !isBlockedByGuard else { return false }
        return EndpointSecurityPolicy
            .isParcelMediaUrlAllowed(rawUrl)
    }

    /// Android `isHttpsToHttpDowngrade`: top-level
    /// navigation only; scheme comparison is
    /// case-insensitive, a missing or non-https
    /// source never counts, and a non-http target
    /// (e.g. about:blank) is not a downgrade.
    static func isHttpsToHttpDowngrade(
        from currentUrl: String?, to nextUrl: String
    ) -> Bool {
        scheme(of: currentUrl) == "https"
            && scheme(of: nextUrl) == "http"
    }

    private static func scheme(of rawUrl: String?) -> String? {
        guard let rawUrl else { return nil }
        return URLComponents(
            string: rawUrl.trimmingCharacters(
                in: .whitespacesAndNewlines
            )
        )?.scheme?
            .lowercased()
    }
}
