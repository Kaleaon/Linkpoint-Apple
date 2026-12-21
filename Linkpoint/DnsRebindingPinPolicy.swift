// Linkpoint for iOS — DNS-rebinding pinning policy
// (mirror cycle 505).
//
// Swift translation of Android PR #369 (merge
// 8f6955cd0f75e8f5ece720ec06e4765dbd2b8dc4, feature
// 0c3739fc5d57f45308e98f9ad7516f2ad72db05a, 3 files
// +430/-120): `UrlConnectionHttp` no longer validates
// with EndpointPolicy and then lets HttpURLConnection
// re-resolve DNS at connect time (TTL=0 rebinding TOCTOU:
// public on lookup 1, 127.0.0.1/private on lookup 2).
// Every hop now connects a raw TCP/TLS socket directly
// to the validated address list, in order, with SNI +
// HTTPS hostname verification against the original host,
// one resolver call per hop, bounded redirects (max 5),
// cross-host Authorization/Cookie stripping, 301/302/303
// POST-to-GET conversion, 1xx skipping, HEAD/204/304
// empty bodies, chunked / Content-Length / close bodies
// under the cycle-455 byte caps.
//
// Credited, not duplicated: cycle-469
// EndpointSecurityPolicy (address classifier, literal
// validation, redirectDecision, ATS contract — its
// recorded gap G-469-1 is exactly this pinning seam) and
// cycle-455 HttpResponseCapPolicy (byte caps).
//
// iOS PARAMETERS (translation, never an Android/macOS
// copy):
// - URLSession has NO custom-DNS / pinned-address API, so
//   a URLSession request can never claim this defence
//   (`urlSessionCanPin == false`). The pinned transport
//   on iOS is Network.framework: NWConnection to an
//   IP-literal endpoint taken from `PinnedHopPlan`,
//   TLS server name = `tlsServerName`, certificate
//   verification against `verificationHost`. That live
//   wiring (plus a getaddrinfo-backed resolver) is the
//   recorded catch-up; this file is the pure, testable
//   decision layer it must obey, with the resolver
//   injected exactly like Android's internal
//   `EndpointPolicy.withResolver` test seam.
// - Touch / single-window / safe areas: no UI surface.
// - Strict lifecycle/background: planning is synchronous
//   and allocation-light; a plan is single-hop and must
//   not be cached across backgrounding or reused for a
//   later request — re-resolve and re-validate per hop,
//   per request. No new entitlement; local targets stay
//   behind NSLocalNetworkUsageDescription + ATS local
//   networking (cycle 469).
//
// Android defects NOT copied:
// - Caller header names/values were written to the raw
//   socket unsanitised (CRLF injection now reachable on
//   every request, not just PATCH fallback): rejected.
// - 303 rewrote HEAD to GET: HEAD stays HEAD (RFC 9110).
// - Per-address connect timeouts could multiply the
//   caller's budget: attempts share one deadline.
// - Duplicate validated addresses were retried verbatim:
//   de-duplicated, order preserved.
// - SNI was set from the raw host even for IP literals:
//   `tlsServerName` is nil for IP literals while
//   verification still uses the literal (IP SAN).
//
// UNVERIFIED-ON-APPLE: no Xcode on the Linux VM;
// Appetize verdict owed.

import Foundation
#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import Glibc
#endif
#if canImport(Network)
    import Network
#endif

/// One validated connect target: raw address bytes,
/// 4 (IPv4) or 16 (IPv6). The transport connects to
/// these bytes and nothing else — never to a hostname.
public struct PinnedAddress: Equatable, Hashable, Sendable {
    public let bytes: [UInt8]
    public init?(bytes: [UInt8]) {
        guard bytes.count == 4 || bytes.count == 16 else { return nil }
        self.bytes = bytes
    }

    public var isIpv6: Bool { bytes.count == 16 }

    /// Canonical IP literal formatted directly from the validated address bytes.
    public var ipLiteral: String {
        if bytes.count == 4 {
            return "\(bytes[0]).\(bytes[1]).\(bytes[2]).\(bytes[3])"
        }
        var addr = in6_addr()
        withUnsafeMutableBytes(of: &addr) { raw in
            raw.copyBytes(from: bytes.prefix(16))
        }
        var buffer = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
        let formatted = withUnsafePointer(to: &addr) { ptr in
            inet_ntop(AF_INET6, ptr, &buffer, socklen_t(INET6_ADDRSTRLEN))
        }
        if formatted != nil {
            return String(cString: buffer)
        }
        var groups: [String] = []
        groups.reserveCapacity(8)
        for idx in stride(from: 0, to: 16, by: 2) {
            let value = (UInt16(bytes[idx]) << 8) | UInt16(bytes[idx + 1])
            groups.append(String(value, radix: 16))
        }
        return groups.joined(separator: ":")
    }

    #if canImport(Network)
        /// IP-literal `NWEndpoint.Host` built directly from raw address bytes
        /// so `NWConnection` never performs a second DNS lookup.
        public var nwEndpointHost: NWEndpoint.Host {
            if bytes.count == 4, let ipv4 = IPv4Address(Data(bytes)) {
                return .ipv4(ipv4)
            }
            if bytes.count == 16, let ipv6 = IPv6Address(Data(bytes)) {
                return .ipv6(ipv6)
            }
            return NWEndpoint.Host(ipLiteral)
        }
    #endif
}

/// POSIX `getaddrinfo`-backed DNS resolver conforming to `DnsRebindingPinPolicy`'s
/// `(String) throws -> [PinnedAddress]` resolver contract. Resolves both IPv4 and
/// IPv6 addresses in a single call and returns deduplicated `PinnedAddress` values
/// preserving resolver order.
public enum PinnedDnsResolver {
    public static func resolve(_ rawHost: String) throws -> [PinnedAddress] {
        var host = rawHost.trimmingCharacters(in: .whitespacesAndNewlines)
        if host.hasPrefix("[") && host.hasSuffix("]") {
            host = String(host.dropFirst().dropLast())
        }
        guard !host.isEmpty else {
            throw DnsPinError.unknownHost(rawHost)
        }

        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        #if canImport(Glibc)
            hints.ai_socktype = Int32(SOCK_STREAM.rawValue)
        #else
            hints.ai_socktype = SOCK_STREAM
        #endif

        var resultList: UnsafeMutablePointer<addrinfo>?
        let status = getaddrinfo(host, nil, &hints, &resultList)
        guard status == 0, let head = resultList else {
            throw DnsPinError.unknownHost(host)
        }
        defer { freeaddrinfo(head) }

        var addresses: [PinnedAddress] = []
        var seen = Set<PinnedAddress>()
        var cursor: UnsafeMutablePointer<addrinfo>? = head
        while let current = cursor {
            let info = current.pointee
            if let sa = info.ai_addr {
                if info.ai_family == AF_INET,
                   Int(info.ai_addrlen) >= MemoryLayout<sockaddr_in>.size {
                    var addr = sa.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
                        $0.pointee.sin_addr
                    }
                    let bytes = withUnsafeBytes(of: &addr) { Array($0.prefix(4)) }
                    if let pinned = PinnedAddress(bytes: bytes), seen.insert(pinned).inserted {
                        addresses.append(pinned)
                    }
                } else if info.ai_family == AF_INET6,
                          Int(info.ai_addrlen) >= MemoryLayout<sockaddr_in6>.size {
                    var addr = sa.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) {
                        $0.pointee.sin6_addr
                    }
                    let bytes = withUnsafeBytes(of: &addr) { Array($0.prefix(16)) }
                    if let pinned = PinnedAddress(bytes: bytes), seen.insert(pinned).inserted {
                        addresses.append(pinned)
                    }
                }
            }
            cursor = info.ai_next
        }

        guard !addresses.isEmpty else {
            throw DnsPinError.unknownHost(host)
        }
        return addresses
    }
}

public enum DnsPinError: Error, Equatable, Sendable {
    /// Resolver returned no addresses (Android
    /// `UnknownHostException` on an empty result).
    case unknownHost(String)
    /// Header/method would inject into the request line.
    case invalidRequestField(String)
}

/// Everything a pinned transport needs for ONE hop.
/// Produced only after resolution + validation; the
/// address list is the complete, ordered connect set.
public struct PinnedHopPlan: Equatable, Sendable {
    public let url: URL
    public let method: String
    public let peerHost: String
    public let port: Int
    public let isHttps: Bool
    public let addresses: [PinnedAddress]
    public let hostHeader: String
    /// SNI server name; nil for IP-literal hosts.
    public let tlsServerName: String?
    /// Hostname the certificate must verify against.
    public let verificationHost: String
    public let pathAndQuery: String
    /// Caller headers minus transport-managed ones
    /// (Host / Connection / Content-Length).
    public let headers: [(name: String, value: String)]
    public let sendContentLength: Bool
    public let contentType: String?

    public static func == (lhs: PinnedHopPlan, rhs: PinnedHopPlan) -> Bool {
        lhs.url == rhs.url && lhs.method == rhs.method
            && lhs.peerHost == rhs.peerHost && lhs.port == rhs.port
            && lhs.isHttps == rhs.isHttps && lhs.addresses == rhs.addresses
            && lhs.hostHeader == rhs.hostHeader
            && lhs.tlsServerName == rhs.tlsServerName
            && lhs.verificationHost == rhs.verificationHost
            && lhs.pathAndQuery == rhs.pathAndQuery
            && lhs.headers.count == rhs.headers.count
            && zip(lhs.headers, rhs.headers).allSatisfy {
                $0.name == $1.name && $0.value == $1.value
            }
            && lhs.sendContentLength == rhs.sendContentLength
            && lhs.contentType == rhs.contentType
    }
}

/// Connect-attempt state machine over a plan's validated
/// addresses: fall through to the next address ONLY on
/// a connect failure, never re-resolve, and never fall
/// through after a connection succeeded (TLS/response
/// failures propagate, as on Android).
public struct PinnedConnectAttempts: Equatable, Sendable {
    public let addresses: [PinnedAddress]
    public private(set) var index: Int = 0
    public private(set) var connected: Bool = false
    public private(set) var exhausted: Bool = false

    public init(addresses: [PinnedAddress]) {
        self.addresses = addresses
        self.exhausted = addresses.isEmpty
    }

    public var current: PinnedAddress? {
        guard !connected, !exhausted, index < addresses.count else { return nil }
        return addresses[index]
    }

    /// Record a connect failure; returns the next address
    /// to try, or nil when the validated set is exhausted
    /// (the caller then throws the last connect error —
    /// Android: `lastConnectException`, or "No validated
    /// addresses" for an empty set).
    @discardableResult
    public mutating func recordConnectFailure() -> PinnedAddress? {
        guard !connected, !exhausted else { return nil }
        index += 1
        if index >= addresses.count {
            exhausted = true
            return nil
        }
        return addresses[index]
    }

    public mutating func recordConnected() {
        connected = true
    }

    /// Per-attempt timeout from one shared deadline
    /// (improvement over Android's per-address timeout):
    /// never negative, never above the remaining budget.
    public static func attemptTimeoutMs(
        budgetMs: Int, elapsedMs: Int
    ) -> Int {
        max(0, budgetMs - max(0, elapsedMs))
    }
}

public struct DnsRebindingPinPolicy {
    public let endpointPolicy: EndpointSecurityPolicy
    /// Injected resolver (Android `withResolver` seam).
    /// Live wiring supplies getaddrinfo; tests supply a
    /// rebinding resolver. Called at most once per hop.
    public let resolver: (String) throws -> [PinnedAddress]

    public init(
        endpointPolicy: EndpointSecurityPolicy = .publicOnly,
        resolver: @escaping (String) throws -> [PinnedAddress] = PinnedDnsResolver.resolve
    ) {
        self.endpointPolicy = endpointPolicy
        self.resolver = resolver
    }

    /// URLSession cannot pin DNS on iOS; only a socket
    /// transport (Network.framework) honouring a
    /// `PinnedHopPlan` may claim rebinding defence.
    public static let urlSessionCanPin = false
    public static let maxRedirects = EndpointSecurityPolicy.maxRedirects
    public static let redirectStatuses = EndpointSecurityPolicy.redirectStatuses

    // MARK: - Resolve + validate (Android resolveAndValidate)

    /// Resolve `host` ONCE and validate EVERY returned
    /// address: one disallowed address blocks the whole
    /// hop, even if an earlier address is public (a
    /// fallback must never reach an unvalidated target).
    /// Loopback / IPv4-mapped literals under public-only
    /// are blocked before the resolver is consulted.
    public func resolveAndValidate(host rawHost: String) throws -> [PinnedAddress] {
        var host = rawHost.trimmingCharacters(in: .whitespacesAndNewlines)
        if host.hasPrefix("[") && host.hasSuffix("]") {
            host = String(host.dropFirst().dropLast())
        }
        guard !host.isEmpty else {
            throw EndpointBlockedError("Empty host is not permitted")
        }
        if !endpointPolicy.allowsLocal,
           EndpointSecurityPolicy.isLoopbackHost(host)
           || EndpointSecurityPolicy.isIpv4MappedIpv6Literal(host) {
            throw EndpointBlockedError(
                "Blocked non-public host \(host) under public-only policy"
            )
        }
        let resolved = try resolver(host)
        guard !resolved.isEmpty else {
            throw DnsPinError.unknownHost(host)
        }
        for address in resolved {
            try endpointPolicy.validate(addressBytes: address.bytes, context: host)
        }
        // De-duplicate, first occurrence wins (order is
        // the fallback order).
        var seen = Set<PinnedAddress>()
        return resolved.filter { seen.insert($0).inserted }
    }

    // MARK: - Hop planning

    /// Android `formatHostHeader`: bracket IPv6, omit the
    /// scheme-default port only.
    public static func formatHostHeader(
        host: String, port: Int, isHttps: Bool
    ) -> String {
        var clean = host.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.hasPrefix("[") && clean.hasSuffix("]") {
            clean = String(clean.dropFirst().dropLast())
        }
        let formatted = clean.contains(":") ? "[\(clean)]" : clean
        if (isHttps && port == 443) || (!isHttps && port == 80) {
            return formatted
        }
        return "\(formatted):\(port)"
    }

    static func validateRequestField(_ value: String, _ what: String) throws {
        for scalar in value.unicodeScalars
            where scalar.value < 0x20 || scalar.value == 0x7F {
            throw DnsPinError.invalidRequestField(what)
        }
    }

    /// Plan one hop: parse (http/https, no userinfo —
    /// cycle 469), resolve+validate once, sanitise
    /// headers, pin SNI/verification to the original
    /// host. `sendContentLength` follows Android: body
    /// present, or POST/PUT/PATCH even when empty.
    public func plan(
        url rawUrl: String,
        method rawMethod: String,
        headers: [(name: String, value: String)] = [],
        hasBody: Bool = false,
        contentType: String? = nil
    ) throws -> PinnedHopPlan {
        let url = try EndpointSecurityPolicy.parseHttpUrl(rawUrl)
        let method = rawMethod.uppercased()
        guard !method.isEmpty,
              method.allSatisfy({ $0.isLetter || $0 == "-" }) else {
            throw DnsPinError.invalidRequestField("method")
        }
        guard let host = url.host, !host.isEmpty else {
            throw EndpointBlockedError("URL is missing a host")
        }
        let isHttps = url.scheme?.lowercased() == "https"
        let port = url.port ?? (isHttps ? 443 : 80)
        var peerHost = host
        if peerHost.hasPrefix("[") && peerHost.hasSuffix("]") {
            peerHost = String(peerHost.dropFirst().dropLast())
        }
        var cleanHeaders: [(name: String, value: String)] = []
        var hasContentType = false
        for header in headers {
            try Self.validateRequestField(header.name, "header name")
            try Self.validateRequestField(header.value, "header value")
            let lower = header.name.lowercased()
            if lower == "host" || lower == "connection"
                || lower == "content-length" {
                continue // transport-managed (Android)
            }
            if lower == "content-type" { hasContentType = true }
            cleanHeaders.append(header)
        }
        let addresses = try resolveAndValidate(host: peerHost)
        var pathAndQuery = url.path.isEmpty ? "/" : url.path
        if let query = url.query, !query.isEmpty {
            pathAndQuery += "?" + query
        }
        let isIpLiteral = EndpointSecurityPolicy.isIpLiteral(peerHost)
        return PinnedHopPlan(
            url: url,
            method: method,
            peerHost: peerHost,
            port: port,
            isHttps: isHttps,
            addresses: addresses,
            hostHeader: Self.formatHostHeader(
                host: peerHost, port: port, isHttps: isHttps
            ),
            tlsServerName: isHttps && !isIpLiteral ? peerHost : nil,
            verificationHost: peerHost,
            pathAndQuery: pathAndQuery,
            headers: cleanHeaders,
            sendContentLength: hasBody
                || method == "POST" || method == "PUT" || method == "PATCH",
            contentType: hasBody && !hasContentType
                ? (contentType ?? "application/octet-stream") : nil
        )
    }

    // MARK: - Redirects

    public struct RedirectPlan: Equatable {
        public let plan: PinnedHopPlan
        public let dropBody: Bool
        public let stripSensitiveHeaders: Bool
    }

    /// Plan a redirect hop, or nil when the response is
    /// final (non-redirect status, or a redirect status
    /// with a blank Location — Android returns it as the
    /// final response). Rules reuse cycle-469
    /// `redirectDecision` (downgrade / cross-origin POST /
    /// max-5 bound); the next host is then resolved and
    /// validated exactly once for this hop. Cross-host
    /// hops strip Authorization/Cookie; 303 and 301/302
    /// on POST rewrite to GET and drop the body (HEAD
    /// stays HEAD on 303 — Android defect not copied).
    public func redirectPlan(
        status: Int,
        method: String,
        current: URL,
        location: String?,
        redirectsSoFar: Int,
        headers: [(name: String, value: String)] = [],
        hasBody: Bool = false,
        contentType: String? = nil
    ) throws -> RedirectPlan? {
        guard Self.redirectStatuses.contains(status) else { return nil }
        guard let location,
              !location.trimmingCharacters(in: .whitespaces).isEmpty
        else { return nil }
        let decision = try endpointPolicy.redirectDecision(
            status: status, method: method, current: current,
            location: location, redirectsSoFar: redirectsSoFar
        )
        let upper = method.uppercased()
        let rewrite = (status == 303 && upper != "HEAD")
            || ((status == 301 || status == 302) && upper == "POST")
        let nextHeaders = decision.stripSensitiveHeaders
            ? headers.filter {
                let lower = $0.name.lowercased()
                return lower != "authorization" && lower != "cookie"
            }
            : headers
        let nextPlan = try plan(
            url: decision.nextUrl.absoluteString,
            method: rewrite ? "GET" : upper,
            headers: nextHeaders,
            hasBody: rewrite ? false : hasBody,
            contentType: rewrite ? nil : contentType
        )
        return RedirectPlan(
            plan: nextPlan,
            dropBody: rewrite,
            stripSensitiveHeaders: decision.stripSensitiveHeaders
        )
    }

    // MARK: - Response framing (Android pinnedSocketRequest)

    /// 1xx informational responses are skipped (headers
    /// discarded, shared header-byte budget) except 101.
    public static func isInformational(status: Int) -> Bool {
        (100 ... 199).contains(status) && status != 101
    }

    public enum BodyKind: Equatable {
        case empty
        case chunked
        case fixedLength(Int)
        case untilClose
    }

    /// Body framing: HEAD / 204 / 304 are empty whatever
    /// Content-Length claims; then chunked; then a
    /// validated Content-Length; else read to close.
    /// Byte caps themselves are cycle-455
    /// HttpResponseCapPolicy — applied by the transport
    /// to whichever kind this returns.
    public static func bodyKind(
        method: String, status: Int,
        headers: [String: String]
    ) throws -> BodyKind {
        if method.uppercased() == "HEAD" || status == 204 || status == 304 {
            return .empty
        }
        let lower = Dictionary(
            headers.map { ($0.key.lowercased(), $0.value) },
            uniquingKeysWith: { _, last in last }
        )
        if let encoding = lower["transfer-encoding"],
           encoding.lowercased().contains("chunked") {
            return .chunked
        }
        if let length = lower["content-length"] {
            guard let value = Int(length.trimmingCharacters(in: .whitespaces)),
                  value >= 0 else {
                throw EndpointBlockedError(
                    "Malformed Content-Length: \(length)"
                )
            }
            return .fixedLength(value)
        }
        return .untilClose
    }
}
