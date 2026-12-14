import Foundation

// Mirror cycle 588 (iOS): production transport boundary —
// test doubles and legacy transports out of the app target.
//
// Android PR #756, merge
// 2ece76dcc144ac4cad7ecf70ae2a6c6865e2bf78 (11 files):
// OkHttpAisTransport was deleted from production
// AisClient.kt (-34) and reappears byte-equivalent as
// FakeAisTransport in core tests; UrlConnectionHttp
// (477 lines of java.net HTTP) was deleted from
// production Http.kt and now lives in core testFixtures
// (+482); EndpointPolicy's doc now lists only the live
// transports (OkHttpViewerHttp, Circuit, Caps,
// ViewerSession). The contract: exactly one production
// HTTP stack, the live AIS transport bridges that stack
// (HttpAisTransport, 30 s timeout, Content-Type split
// from extra headers), and fake/legacy transports exist
// only where tests compile — never in the shipped app.
//
// iOS audit at 0ac8bd9c: no Fake/Mock/Stub transport
// files under Linkpoint/ (tree search, 0 hits).
// Credited, not duplicated: CachingHttp (URLSession
// ephemeral, no cookie jar, redirect delegate enforcing
// EndpointSecurityPolicy), EndpointSecurityPolicy,
// AisBatchCofSyncPolicy (cycle 480), LoginTransportSecurity.
// What was missing is the boundary itself as a checked
// contract, so a future double cannot drift into the
// app target the way OkHttpAisTransport had.
//
// iOS parameters (translation, not copy): touch,
// single-window — no new surface; a transport failure
// surfaces in the presenting sheet inside the safe area
// with a 44 pt retry target. URLSession is the single
// production stack under App Transport Security; there
// is no raw-socket HTTP fallback in the app target (the
// UrlConnectionHttp analogue), and no extra network
// entitlement is claimed — LAN/OpenSim grids go through
// the local-network privacy prompt, not a silent bypass.
// Strict lifecycle: the boundary holds in every build
// configuration, because a DEBUG app target is still
// what TestFlight and device builds run; doubles belong
// to LinkpointTests only.
//
// Defects not copied: the Android fake was named for a
// live stack (OkHttpAisTransport was a closure double,
// never OkHttp) — doubles here must carry an honest
// Fake/Mock/Stub name and production types must not.
// The fake also duplicated the live bridge's status
// mapping verbatim, a drift risk — here one shared
// mapping serves both.

enum TransportKind: String, Equatable, Sendable, CaseIterable {
    /// The one production HTTP stack (URLSession on iOS).
    case liveHttpStack
    /// Live AIS bridge over the production HTTP stack.
    case liveAisBridge
    /// Cache wrapper over the live stack; not a stack.
    case cachingWrapper
    /// Closure/scripted AIS double for tests.
    case fakeAis
    /// Mock/stub HTTP double for tests.
    case mockHttp
    /// Legacy raw-socket HTTP, kept only for tests.
    case legacyRawSocketHttp

    var isLive: Bool {
        switch self {
        case .liveHttpStack, .liveAisBridge, .cachingWrapper:
            return true
        case .fakeAis, .mockHttp, .legacyRawSocketHttp:
            return false
        }
    }

    var isTestDouble: Bool { !isLive }

    /// Only the stack itself counts toward the
    /// single-production-stack rule; the AIS bridge and
    /// the caching wrapper ride on it.
    var isHttpStack: Bool { self == .liveHttpStack || self == .legacyRawSocketHttp }
}

enum TransportTarget: String, Equatable, Sendable {
    case app
    case tests
}

enum TransportBoundaryDecision: Equatable, Sendable {
    case allowed
    case forbidden(reason: String)

    var isAllowed: Bool {
        if case .allowed = self { return true }
        return false
    }
}

struct TransportDeclaration: Equatable, Sendable {
    var name: String
    var kind: TransportKind
    var target: TransportTarget

    init(name: String, kind: TransportKind, target: TransportTarget) {
        self.name = name
        self.kind = kind
        self.target = target
    }
}

enum AisTransportOutcome: Equatable, Sendable {
    case success(status: Int)
    /// HTTP 405/501: the grid endpoint does not offer
    /// the WebDAV verb — capability unavailable, the
    /// caller falls back instead of retrying.
    case capabilityUnavailable(status: Int)
    case httpError(status: Int, retryAfterSeconds: Int?)
}

enum ProductionTransportBoundaryPolicy {
    /// Minimum touch target for the retry affordance a
    /// transport failure surfaces in its sheet.
    static let retryTouchTargetPt: Double = 44
    /// Live AIS bridge timeout, matching Android's
    /// HttpAisTransport default of 30 s.
    static let aisTimeoutSeconds: Double = 30
    /// Retry-After is honoured only inside this bound;
    /// a hostile or broken grid cannot park the client.
    static let maxRetryAfterSeconds: Int = 86_400

    static func hasHonestDoubleName(_ name: String) -> Bool {
        let prefixes = ["Fake", "Mock", "Stub"]
        return prefixes.contains { name.hasPrefix($0) }
    }

    static func decision(
        for declaration: TransportDeclaration
    ) -> TransportBoundaryDecision {
        let name = declaration.name.trimmingCharacters(
            in: .whitespacesAndNewlines)
        if name.isEmpty {
            return .forbidden(reason: "transport name is empty")
        }
        switch declaration.target {
        case .app:
            if declaration.kind.isTestDouble {
                return .forbidden(
                    reason: "\(name): test/legacy transport "
                        + "\(declaration.kind.rawValue) must not "
                        + "compile into the app target")
            }
            if hasHonestDoubleName(name) {
                return .forbidden(
                    reason: "\(name): production transport "
                        + "carries a test-double name")
            }
            return .allowed
        case .tests:
            if declaration.kind.isTestDouble
                && !hasHonestDoubleName(name) {
                return .forbidden(
                    reason: "\(name): test double must carry "
                        + "an honest Fake/Mock/Stub name, not "
                        + "a live-stack name")
            }
            return .allowed
        }
    }

    /// Deterministic audit of a target manifest: every
    /// violation, sorted by declaration name so two runs
    /// over the same manifest agree byte for byte. Also
    /// enforces the single-production-stack rule across
    /// the app target as a whole.
    static func violations(
        in declarations: [TransportDeclaration]
    ) -> [String] {
        var found: [String] = []
        for declaration in declarations {
            if case .forbidden(let reason) = decision(for: declaration) {
                found.append(reason)
            }
        }
        let appStacks = declarations.filter {
            $0.target == .app && $0.kind.isHttpStack
        }
        if appStacks.count > 1 {
            let names = appStacks.map(\.name).sorted()
                .joined(separator: ", ")
            found.append(
                "app target declares \(appStacks.count) HTTP "
                    + "stacks (\(names)); exactly one production "
                    + "stack is allowed")
        }
        return found.sorted()
    }

    /// Transports the endpoint policy governs. After
    /// Android #756 this list names live transports only;
    /// a test double is never an endpoint-policy subject
    /// because it never reaches a socket in production.
    static func isEndpointPolicySubject(
        _ kind: TransportKind
    ) -> Bool {
        kind.isLive
    }

    /// The one shared AIS status mapping, used by the
    /// live bridge and by test doubles alike so the two
    /// cannot drift. 405/501 mean the verb is unavailable
    /// at this grid endpoint; other non-2xx statuses are
    /// errors carrying a bounded Retry-After.
    static func aisOutcome(
        status: Int,
        headers: [String: String]
    ) -> AisTransportOutcome {
        if status == 405 || status == 501 {
            return .capabilityUnavailable(status: status)
        }
        if (200...299).contains(status) {
            return .success(status: status)
        }
        return .httpError(
            status: status,
            retryAfterSeconds: retryAfterSeconds(headers: headers))
    }

    /// Delta-seconds Retry-After only, case-insensitive
    /// header name, clamped to [0, maxRetryAfterSeconds].
    /// An HTTP-date or garbage value yields nil rather
    /// than a guessed delay.
    static func retryAfterSeconds(
        headers: [String: String]
    ) -> Int? {
        let raw = headers.first {
            $0.key.lowercased() == "retry-after"
        }?.value
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(
            in: .whitespacesAndNewlines)
        guard let seconds = Int(trimmed), seconds >= 0 else {
            return nil
        }
        return min(seconds, maxRetryAfterSeconds)
    }

    /// iOS production plan constants: URLSession under
    /// ATS is the stack, ephemeral configuration (no
    /// cookie jar or shared credential storage, per
    /// CachingHttp), LAN grids need the local-network
    /// privacy prompt, and no background-session or
    /// network entitlement is claimed by this boundary.
    static let productionStackName = "URLSession (ephemeral)"
    static let requiresAppTransportSecurity = true
    static let lanGridNeedsLocalNetworkPrompt = true
    static let claimsNetworkEntitlement = false
}
