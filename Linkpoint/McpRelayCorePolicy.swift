// McpRelayCorePolicy.swift — Mirror cycle 445 (iOS leg, STAGED behind s896)
//
// Android 5959400e1f409846bf418f3b11eb1c38b9743f84 sub-chunk A ONLY:
// core McpRelayProtocol (new, +268), McpProtocol (+316/-106),
// McpLocalServer policy (+123/-22), McpPolicyController (+37/-2).
// Sub-chunks B-E NOT mirrored here; PR80 / cycle 436 NOT re-mirrored.
//
// iOS translation (touch, single-window, safe areas, strict lifecycle /
// background limits, iOS entitlements/sandbox): pure-Foundation policy
// only. No socket, no URLSession WebSocket, no background listener is
// created or implied — iOS has no MCP surface in-tree yet, so this is
// honestly UNWIRED. Wiring must respect iOS background execution limits
// (a relay socket cannot be assumed to survive suspension) and the app
// sandbox / entitlements; that design is a landing-time decision.
// Apple proof pending (no Xcode): UNVERIFIED-ON-APPLE.

import Foundation

// MARK: - McpProtocol delta

/// Network transport scope. Labels exact from Android; summaries
/// translated only where they named Android/ADB (noted in doc).
public enum McpAccessScope: String, CaseIterable {
    case loopback = "LOOPBACK"
    case lan = "LAN"
    case remotePublic = "REMOTE_PUBLIC"
    case internetRelay = "INTERNET_RELAY"

    public var label: String {
        switch self {
        case .loopback: return "Device Only (127.0.0.1)"
        case .lan: return "Private Wi-Fi / LAN"
        case .remotePublic: return "Public / Tunnel Direct"
        case .internetRelay: return "Internet WSS Relay"
        }
    }

    public var summary: String {
        switch self {
        case .loopback:
            return "Reachable only on this iOS device."
        case .lan:
            return "Reachable by laptops & MCP clients on your local Wi-Fi using Bearer auth."
        case .remotePublic:
            return "Accepts internet requests forwarded via an HTTPS tunnel, VPN, or reverse proxy to your configured public URL."
        case .internetRelay:
            return "Connects outbound over encrypted TLS WebSocket (wss://) so remote MCP clients work behind cellular CGNAT or firewalls."
        }
    }
}

/// One-tap governance preset. Labels/descriptions exact from Android.
public enum McpPermissionProfile: String, CaseIterable {
    case safeDefault = "SAFE_DEFAULT"
    case interactiveAsk = "INTERACTIVE_ASK"
    case fullAppTest = "FULL_APP_TEST"

    public var label: String {
        switch self {
        case .safeDefault: return "Safe Default"
        case .interactiveAsk: return "Guided (Ask)"
        case .fullAppTest: return "Full App & Test Mode"
        }
    }

    public var profileDescription: String {
        switch self {
        case .safeDefault:
            return "Read-only inspection allowed; movement, social, app control, and tests ask first; world-building off."
        case .interactiveAsk:
            return "Read-only & diagnostics allowed; all mutating and navigation tools require live tap confirmation."
        case .fullAppTest:
            return "Allows MCP to drive UI navigation, graphics/settings, avatar controls, and full in-app test suites; world-building still asks."
        }
    }
}

/// Category delta: APP_CONTROL + TESTING added after READ_ONLY.
public enum McpToolCategory: String, CaseIterable {
    case readOnly = "READ_ONLY"
    case appControl = "APP_CONTROL"
    case testing = "TESTING"
    case navigation = "NAVIGATION"
    case social = "SOCIAL"
    case creative = "CREATIVE"
    case worldBuild = "WORLD_BUILD"

    public var label: String {
        switch self {
        case .readOnly: return "Read-Only Inspection"
        case .appControl: return "App Control & Navigation"
        case .testing: return "App Testing & QA"
        case .navigation: return "Navigation & Camera"
        case .social: return "Social & Avatar"
        case .creative: return "Weather & Photography"
        case .worldBuild: return "World Building"
        }
    }
}

public enum McpToolPermission: String {
    case allow = "ALLOW"
    case ask = "ASK"
    case off = "OFF"
}

/// Execution result delta: optional image content block fields.
public struct McpExecutionResult {
    public var text: String
    public var isError: Bool
    public var imageBase64: String?
    public var imageMimeType: String?

    public init(text: String, isError: Bool = false,
                imageBase64: String? = nil, imageMimeType: String? = nil) {
        self.text = text
        self.isError = isError
        self.imageBase64 = imageBase64
        self.imageMimeType = imageMimeType
    }

    /// Content blocks as McpLocalServer emits them: text first, then an
    /// image block only when imageBase64 is non-blank; mime defaults to
    /// "image/jpeg".
    public var contentBlocks: [[String: String]] {
        var blocks: [[String: String]] = [["type": "text", "text": text]]
        if let image = imageBase64,
           !image.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            blocks.append([
                "type": "image",
                "data": image,
                "mimeType": imageMimeType ?? "image/jpeg",
            ])
        }
        return blocks
    }
}

public enum McpCatalogPins {
    public static let protocolVersion = "2025-03-26"
    /// Android pin. iOS server name is a wiring-time translation call;
    /// do not ship "linkpoint-android" from an iOS build.
    public static let androidServerName = "linkpoint-android"
    public static let serverVersion = "1.1.0" // was "1.0.0"
}

/// Schema helpers (prop / objectSchema / emptyObjectSchema), value form:
/// {type:"object", properties:{k:{type:t}}, required:[...] if non-empty}.
public struct McpObjectSchema: Equatable {
    public var type: String = "object"
    public var properties: [String: String] = [:] // name -> JSON type
    public var required: [String] = []

    public static func prop(_ type: String) -> String { type }

    public static func objectSchema(
        _ props: [(String, String)], required: [String] = []
    ) -> McpObjectSchema {
        var schema = McpObjectSchema()
        for (key, value) in props { schema.properties[key] = value }
        schema.required = required
        return schema
    }

    public static func emptyObjectSchema() -> McpObjectSchema {
        McpObjectSchema()
    }
}

/// Delta tool descriptors from sub-chunk A (new tools + schema-helper
/// conversions are represented by name/category/default/required/props;
/// pre-existing tools not touched by A are NOT re-listed).
public struct McpToolDescriptor: Equatable {
    public var name: String
    public var category: McpToolCategory
    public var defaultPermission: McpToolPermission
    public var requireConfirmationFloor: Bool
    public var schema: McpObjectSchema

    public init(_ name: String, _ category: McpToolCategory,
                _ permission: McpToolPermission, floor: Bool = false,
                schema: McpObjectSchema = .emptyObjectSchema()) {
        self.name = name
        self.category = category
        self.defaultPermission = permission
        self.requireConfirmationFloor = floor
        self.schema = schema
    }
}

public enum McpCatalogDelta {
    public static let newTools: [McpToolDescriptor] = [
        .init("get_app_state", .readOnly, .allow),
        .init("get_app_diagnostics", .readOnly, .allow, schema: .objectSchema([
            ("includeBreadcrumbs", "boolean"), ("includeMeshScan", "boolean"),
        ])),
        .init("list_saved_accounts", .readOnly, .allow),
        .init("navigate_app", .appControl, .ask, schema: .objectSchema([
            ("tab", "string"), ("moreScreen", "string"),
            ("worldTool", "string"), ("zenMode", "boolean"),
            ("startupOverlay", "string"),
        ])),
        .init("manage_session", .appControl, .ask, schema: .objectSchema([
                ("action", "string"), ("gridKey", "string"),
                ("residentName", "string"), ("password", "string"),
                ("startLocation", "string"), ("shareable", "boolean"),
            ],
            required: ["action"])),
        .init("configure_viewer_settings", .appControl, .ask, schema: .objectSchema([
            ("renderBackend", "string"), ("graphicsPreset", "string"),
            ("showRenderStats", "boolean"), ("developerMode", "boolean"),
            ("performanceMonitor", "boolean"), ("drawDistanceMeters", "number"),
            ("palette", "string"), ("layout", "string"),
            ("rlvaEnabled", "boolean"), ("miniMapVisible", "boolean"),
            ("aoEnabled", "boolean"), ("localHoverHeight", "number"),
        ])),
        .init("capture_viewport_and_scene", .testing, .allow, schema: .objectSchema([
            ("includeScene", "boolean"), ("includeSnapshot", "boolean"),
            ("resolveMissingNames", "boolean"),
        ])),
        .init("run_app_test_suite", .testing, .ask, schema: .objectSchema([
            ("suite", "string"), ("includeNetworkProbe", "boolean"),
            ("restoreOriginalRoute", "boolean"),
        ])),
        .init("assert_app_state", .testing, .allow, schema: .objectSchema([
            ("expectedConnectionState", "string"), ("expectedTab", "string"),
            ("expectedMoreScreen", "string"), ("expectedRegionContains", "string"),
            ("expectedRenderBackend", "string"),
            ("requireZeroShaderErrors", "boolean"),
            ("requireNoActiveRecoveryError", "boolean"),
        ])),
        .init("control_movement", .navigation, .ask, schema: .objectSchema([
                ("action", "string"), ("durationMs", "integer"),
                ("fly", "boolean"), ("hoverHeightMeters", "number"),
            ],
            required: ["action"])),
        .init("teleport_history_action", .navigation, .ask, schema: .objectSchema([
                ("action", "string"), ("query", "string"),
                ("regionName", "string"), ("index", "integer"),
            ],
            required: ["action"])),
        .init("send_social_message", .social, .ask, schema: .objectSchema([
            ("mode", "string"), ("targetUuid", "string"),
            ("recipientName", "string"), ("message", "string"),
            ("presence", "string"),
        ], required: ["mode"])),
        .init("wear_or_detach_inventory", .social, .ask, schema: .objectSchema([
            ("action", "string"), ("itemUuid", "string"),
            ("folderUuid", "string"), ("query", "string"),
            ("replaceOutfit", "boolean"),
        ], required: ["action"])),
    ]

    /// Required-arg pins for pre-existing tools converted to objectSchema.
    public static let convertedRequired: [String: [String]] = [
        "walk_to_position": ["x", "y"],
        "sit_or_stand": ["action"],
        "set_camera_preset": ["preset"],
        "apply_avatar_pose": ["preset"],
        "rez_prim": ["shape"],
        "rename_object": ["localId", "name"],
    ]

    public static let newResources: [(uri: String, name: String)] = [
        ("linkpoint://app/state", "Full App & Navigation State"),
        ("linkpoint://app/diagnostics", "Diagnostics & Shader Status"),
        ("linkpoint://app/render-stats", "Live Render Stats"),
    ]

    public static let newPromptName = "run_full_app_qa"
}

// MARK: - McpRelayProtocol: URL validation

/// Typed MCP URL validation failure (session 1667, Android
/// 24cffd6e). `englishText` is the historical English
/// `McpUrlValidation.invalid` reason seam for tests/logs/
/// exceptions; consumers localize the kind. Android's
/// blocked-non-public-host kind has no iOS branch (no such
/// check here), so it is not mirrored.
public enum McpUrlValidationReason: Equatable {
    case relayCredentials
    case relayScheme
    case relayPlainWs
    case relayEmpty
    case relayHostMissing
    case blockedMetadataHost
    case relayMalformed
    case publicEmpty
    case publicMalformed
    case publicScheme
    case publicCredentials
    case publicHostMissing
    case publicPlainHttp

    public var englishText: String {
        switch self {
        case .blockedMetadataHost:
            return "Blocked link-local or cloud metadata host."
        case .publicCredentials:
            return "Public URL must not embed credentials."
        case .publicEmpty:
            return "Enter your public https:// tunnel or reverse-proxy URL (ending with /mcp or domain)."
        case .publicHostMissing:
            return "Public URL is missing a hostname."
        case .publicMalformed:
            return "Malformed public endpoint URL."
        case .publicPlainHttp:
            return "Use https:// for public internet access to protect Bearer tokens in transit."
        case .publicScheme:
            return "Public URL must start with https:// (or http:// on local LAN)."
        case .relayCredentials:
            return "Relay URL must not embed credentials."
        case .relayEmpty:
            return "Enter a wss:// WebSocket relay URL."
        case .relayHostMissing:
            return "Relay URL is missing a valid hostname."
        case .relayMalformed:
            return "Malformed relay URL."
        case .relayPlainWs:
            return "Plain ws:// is allowed only on loopback; use encrypted wss:// for internet relays."
        case .relayScheme:
            return "Relay URL must start with wss:// (or ws:// on localhost for testing)."
        }
    }
}

public enum McpUrlValidation: Equatable {
    case valid(normalizedUrl: String, host: String, port: Int, isTls: Bool)
    case invalid(reason: String, kind: McpUrlValidationReason)
}

public enum McpRelayProtocol {
    public static let blockedMetadataHosts: Set<String> = [
        "169.254.169.254",
        "metadata.google.internal",
        "metadata.goog",
        "100.100.100.200",
        "fd00:ec2::254",
    ]

    public static func isLinkLocalIpv4(_ host: String) -> Bool {
        let octets = host.split(separator: ".").compactMap { Int($0) }
        return octets.count == 4 && octets[0] == 169 && octets[1] == 254
    }

    public static func isPrivateLanIpv4(_ host: String) -> Bool {
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        let octets = parts.compactMap { Int($0) }
        guard parts.count == 4, octets.count == 4,
              octets.allSatisfy({ (0 ... 255).contains($0) }) else { return false }
        return octets[0] == 10
            || (octets[0] == 172 && (16 ... 31).contains(octets[1]))
            || (octets[0] == 192 && octets[1] == 168)
    }

    private struct Parsed {
        var scheme: String
        var host: String
        var port: Int?
        var hasUserInfo: Bool
        var path: String
    }

    private static func parse(_ trimmed: String) -> Parsed? {
        guard let components = URLComponents(string: trimmed),
              let scheme = components.scheme else { return nil }
        let host = EndpointSecurityPolicy.normalizedHost(components.host ?? "")
        let user = components.user
        let hasUserInfo = !(user == nil || (user!.isEmpty && components.password == nil))
        return Parsed(scheme: scheme.lowercased(), host: host,
                      port: components.port, hasUserInfo: hasUserInfo,
                      path: components.path)
    }

    private static func isExactLoopbackHost(_ normalizedHost: String) -> Bool {
        normalizedHost == "127.0.0.1" || normalizedHost == "localhost" || normalizedHost == "::1"
    }

    private static func canonicalIpv4String(_ bytes: [UInt8]) -> String {
        "\(bytes[0]).\(bytes[1]).\(bytes[2]).\(bytes[3])"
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

    private static func isBlockedEndpointHost(
        _ normalizedHost: String,
        allowPrivateLanIpv4: Bool
    ) -> Bool {
        if blockedMetadataHosts.contains(normalizedHost)
            || EndpointSecurityPolicy.isIpv4MappedIpv6Literal(normalizedHost) {
            return true
        }
        let isLoopback = isExactLoopbackHost(normalizedHost)
        if let v4 = EndpointSecurityPolicy.parseIpv4(normalizedHost) {
            if normalizedHost != canonicalIpv4String(v4) {
                return true
            }
            if EndpointSecurityPolicy.isDisallowedIpv4(v4) {
                if isLoopback {
                    return false
                }
                if allowPrivateLanIpv4 && isPrivateLanIpv4(normalizedHost) {
                    return false
                }
                return true
            }
            return false
        }
        if normalizedHost.contains(":") {
            if isLoopback {
                return false
            }
            guard let v6 = EndpointSecurityPolicy.parseIpv6(normalizedHost) else {
                return true
            }
            return EndpointSecurityPolicy.isDisallowedIpv6(v6)
        }
        if looksLikeNumericIpv4Host(normalizedHost) {
            return true
        }
        if !isLoopback && EndpointSecurityPolicy.isLoopbackHost(normalizedHost) {
            return true
        }
        return false
    }

    public static func validateRelayUrl(_ rawUrl: String) -> McpUrlValidation {
        let trimmed = rawUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return .invalid(
                reason: McpUrlValidationReason.relayEmpty.englishText,
                kind: .relayEmpty
            )
        }
        guard let uri = parse(trimmed) else {
            return .invalid(
                reason: McpUrlValidationReason.relayMalformed.englishText,
                kind: .relayMalformed
            )
        }
        if uri.scheme != "wss" && uri.scheme != "ws" {
            return .invalid(
                reason: McpUrlValidationReason.relayScheme.englishText,
                kind: .relayScheme
            )
        }
        if uri.hasUserInfo {
            return .invalid(
                reason: McpUrlValidationReason.relayCredentials.englishText,
                kind: .relayCredentials
            )
        }
        if uri.host.isEmpty {
            return .invalid(
                reason: McpUrlValidationReason.relayHostMissing.englishText,
                kind: .relayHostMissing
            )
        }
        if isBlockedEndpointHost(uri.host, allowPrivateLanIpv4: false) {
            return .invalid(
                reason: McpUrlValidationReason.blockedMetadataHost.englishText,
                kind: .blockedMetadataHost
            )
        }
        let isLoopback = isExactLoopbackHost(uri.host)
        if uri.scheme == "ws" && !isLoopback {
            return .invalid(
                reason: McpUrlValidationReason.relayPlainWs.englishText,
                kind: .relayPlainWs
            )
        }
        let port = (uri.port ?? 0) > 0 ? uri.port! : (uri.scheme == "wss" ? 443 : 80)
        return .valid(normalizedUrl: trimmed, host: uri.host, port: port,
                      isTls: uri.scheme == "wss")
    }

    public static func validatePublicEndpointUrl(_ rawUrl: String) -> McpUrlValidation {
        let trimmed = rawUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return .invalid(
                reason: McpUrlValidationReason.publicEmpty.englishText,
                kind: .publicEmpty
            )
        }
        guard let uri = parse(trimmed) else {
            return .invalid(
                reason: McpUrlValidationReason.publicMalformed.englishText,
                kind: .publicMalformed
            )
        }
        if uri.scheme != "https" && uri.scheme != "http" {
            return .invalid(
                reason: McpUrlValidationReason.publicScheme.englishText,
                kind: .publicScheme
            )
        }
        if uri.hasUserInfo {
            return .invalid(
                reason: McpUrlValidationReason.publicCredentials.englishText,
                kind: .publicCredentials
            )
        }
        if uri.host.isEmpty {
            return .invalid(
                reason: McpUrlValidationReason.publicHostMissing.englishText,
                kind: .publicHostMissing
            )
        }
        if isBlockedEndpointHost(uri.host, allowPrivateLanIpv4: true) {
            return .invalid(
                reason: McpUrlValidationReason.blockedMetadataHost.englishText,
                kind: .blockedMetadataHost
            )
        }
        let isLocal = isExactLoopbackHost(uri.host) || isPrivateLanIpv4(uri.host)
        if uri.scheme == "http" && !isLocal {
            return .invalid(
                reason: McpUrlValidationReason.publicPlainHttp.englishText,
                kind: .publicPlainHttp
            )
        }
        var normalized = trimmed
        if uri.path.isEmpty || uri.path == "/" {
            while normalized.hasSuffix("/") { normalized.removeLast() }
            normalized += "/mcp"
        }
        let port = (uri.port ?? 0) > 0 ? uri.port! : (uri.scheme == "https" ? 443 : 80)
        return .valid(normalizedUrl: normalized, host: uri.host, port: port,
                      isTls: uri.scheme == "https")
    }
}

// MARK: - McpRelayProtocol: frame envelope / ping / correlation

public enum McpRelayFrameOutcome: Equatable {
    case replyText(String)
    case rejected(reason: String, errorResponseText: String?)
    case noReply
}

extension McpRelayProtocol {
    /// Server seam: verifyRawToken + processJsonRpc (nil = notification).
    public struct ServerSeam {
        public var verifyRawToken: (String?) -> Bool
        public var processJsonRpc: (String, String) -> String?
        public init(verifyRawToken: @escaping (String?) -> Bool,
                    processJsonRpc: @escaping (String, String) -> String?) {
            self.verifyRawToken = verifyRawToken
            self.processJsonRpc = processJsonRpc
        }
    }

    private static func jsonString(_ object: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(
                  withJSONObject: object, options: [.sortedKeys]
              ),
              let text = String(data: data, encoding: .utf8) else { return "{}" }
        return text
    }

    private static func clientName(_ root: [String: Any],
                                   _ fallback: String) -> String {
        let raw = (root["clientName"] as? String) ?? ""
        let trimmed = String(raw.trimmingCharacters(
            in: .whitespacesAndNewlines
        ).prefix(48))
        return trimmed.isEmpty ? fallback : trimmed
    }

    private static func envelopeError(correlationId: Any?, rpcId: Any?,
                                      code: Int, message: String) -> String {
        let rpcErr: [String: Any] = [
            "jsonrpc": "2.0",
            "id": rpcId ?? NSNull(),
            "error": ["code": code, "message": message],
        ]
        if let correlationId = correlationId {
            return jsonString(["type": "mcp_response",
                               "correlationId": correlationId,
                               "payload": rpcErr])
        }
        return jsonString(rpcErr)
    }

    public static func handleIncomingRelayFrame(
        _ rawText: String,
        server: ServerSeam,
        allowUnenvelopedOnAuthenticatedSocket: Bool = false,
        defaultClientName: String = "Internet Relay Client"
    ) -> McpRelayFrameOutcome {
        guard let data = rawText.data(using: .utf8),
              let root = (try? JSONSerialization.jsonObject(with: data))
              as? [String: Any] else {
            return .rejected(
                reason: "Malformed JSON frame",
                errorResponseText: "{\"jsonrpc\":\"2.0\",\"id\":null,\"error\":{\"code\":-32700,\"message\":\"Parse error: invalid JSON\"}}"
            )
        }

        let frameType = root["type"] as? String
        if frameType == "ping" { return .replyText("{\"type\":\"pong\"}") }
        if frameType == "pong" || frameType == "relay_ack" { return .noReply }

        let payload = root["payload"] as? [String: Any]
        let tokenInFrame = root["bearerToken"] as? String
        if let payload = payload {
            if !server.verifyRawToken(tokenInFrame) {
                return .rejected(
                    reason: "Invalid or missing bearerToken in relay envelope",
                    errorResponseText: envelopeError(
                        correlationId: root["correlationId"],
                        rpcId: payload["id"], code: -32001,
                        message: "Unauthorized: missing or invalid bearerToken"
                    )
                )
            }
            guard let response = server.processJsonRpc(
                jsonString(payload), clientName(root, defaultClientName)
            )
            else { return .noReply }
            if let correlationId = root["correlationId"],
               let respData = response.data(using: .utf8),
               let parsed = (try? JSONSerialization.jsonObject(with: respData))
               as? [String: Any] {
                return .replyText(jsonString([
                    "type": "mcp_response",
                    "correlationId": correlationId,
                    "payload": parsed,
                ]))
            }
            return .replyText(response)
        }

        if !allowUnenvelopedOnAuthenticatedSocket {
            if !server.verifyRawToken(tokenInFrame) {
                return .rejected(
                    reason: "Unauthenticated relay frame rejected",
                    errorResponseText: "{\"jsonrpc\":\"2.0\",\"id\":null,\"error\":{\"code\":-32001,\"message\":\"Unauthorized: relay envelope with bearerToken required\"}}"
                )
            }
        } else if let token = tokenInFrame, !server.verifyRawToken(token) {
            return .rejected(
                reason: "Invalid bearerToken on frame",
                errorResponseText: "{\"jsonrpc\":\"2.0\",\"id\":null,\"error\":{\"code\":-32001,\"message\":\"Unauthorized: invalid bearerToken\"}}"
            )
        }

        var rpcBody = root
        rpcBody.removeValue(forKey: "bearerToken")
        rpcBody.removeValue(forKey: "clientName")
        guard let response = server.processJsonRpc(
            jsonString(rpcBody), clientName(root, defaultClientName)
        )
        else { return .noReply }
        return .replyText(response)
    }
}

// MARK: - McpLocalServer policy delta (no socket)

public enum McpLocalServerPolicy {
    public static let defaultLoopbackHost = "127.0.0.1"
    public static let defaultPort = 8765
    public static let maxBodyBytes = 64 * 1024
    public static let maxAuthFailures = 5
    public static let authLockoutMs: Int64 = 60_000
    public static let retryAfterSeconds = authLockoutMs / 1000 // 60

    /// Endpoint mcpUrl (Android McpServerEndpoint):
    /// REMOTE_PUBLIC + non-blank public URL wins, else
    /// https when TLS is on, else http loopback form.
    public static func mcpUrl(scope: McpAccessScope,
                              publicEndpointUrl: String?,
                              advertisedHost: String, port: Int,
                              tlsEnabled: Bool = false) -> String {
        if scope == .remotePublic,
           let url = publicEndpointUrl,
           !url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return url
        }
        let scheme = tlsEnabled ? "https" : "http"
        return "\(scheme)://\(advertisedHost):\(port)/mcp"
    }

    /// Session 1887 (LAN TLS audit): Android
    /// validateAndResolveBindAddress invariants.
    /// Loopback = 127.0.0.0/8, ::1, or localhost.
    public static func isLoopbackBindAddress(
        _ bindAddress: String
    ) -> Bool {
        let trimmed = bindAddress.trimmingCharacters(
            in: .whitespacesAndNewlines
        ).lowercased()
        if trimmed == "localhost" || trimmed == "::1"
            || trimmed == "[::1]" {
            return true
        }
        let parts = trimmed.split(
            separator: ".", omittingEmptySubsequences: false
        )
        let octets = parts.compactMap { Int($0) }
        return parts.count == 4 && octets.count == 4
            && octets[0] == 127
            && octets.allSatisfy { (0 ... 255).contains($0) }
            && parts.allSatisfy { String(Int($0) ?? -1) == $0 }
    }

    public static func isWildcardBindAddress(
        _ bindAddress: String
    ) -> Bool {
        let trimmed = bindAddress.trimmingCharacters(
            in: .whitespacesAndNewlines
        ).lowercased()
        return trimmed == "0.0.0.0" || trimmed == "::"
            || trimmed == "[::]" || trimmed == "*"
    }

    /// Nil when the bind is valid for `scope`, else the
    /// Android refusal message verbatim. Wildcard is
    /// always prohibited; LOOPBACK / REMOTE_PUBLIC /
    /// INTERNET_RELAY bind loopback only; LAN binds the
    /// exact private RFC-1918 address it advertises.
    public static func validateBindAddress(
        _ bindAddress: String, advertisedHost: String,
        scope: McpAccessScope
    ) -> String? {
        let trimmed = bindAddress.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        if trimmed.isEmpty {
            return "MCP bindAddress must not be blank."
        }
        if isWildcardBindAddress(trimmed) {
            return "Wildcard bind address (\(trimmed)) "
                + "is prohibited for MCP server."
        }
        switch scope {
        case .loopback, .remotePublic, .internetRelay:
            if !isLoopbackBindAddress(trimmed) {
                return "MCP scope \(scope.rawValue) must bind "
                    + "strictly to a loopback address "
                    + "(127.0.0.1), not \(trimmed)."
            }
        case .lan:
            if !McpRelayProtocol.isPrivateLanIpv4(trimmed) {
                return "MCP LAN scope must bind strictly to "
                    + "a private RFC-1918 Wi-Fi IPv4 "
                    + "address, not \(trimmed)."
            }
            let advertised = advertisedHost.trimmingCharacters(
                in: .whitespacesAndNewlines
            )
            if advertised != trimmed {
                return "MCP LAN advertisedHost (\(advertised)) "
                    + "must match the bound Wi-Fi IPv4 "
                    + "address (\(trimmed))."
            }
        }
        return nil
    }

    /// Android: useTls = requireTls || !addr.isLoopback.
    /// Plaintext HTTP is permitted only on loopback.
    public static func requiresTls(
        bindAddress: String, requireTls: Bool = false
    ) -> Bool {
        requireTls || !isLoopbackBindAddress(bindAddress)
    }

    /// Constant-time raw-token check (length gate first, as Android).
    /// Wiring must use a constant-time compare (e.g. CryptoKit / memcmp
    /// equivalent); this policy form never short-circuits on content.
    public static func verifyRawToken(_ rawToken: String?,
                                      expected: String) -> Bool {
        guard let raw = rawToken else { return false }
        let provided = Array(raw.trimmingCharacters(
            in: .whitespacesAndNewlines
        ).utf8)
        let token = Array(expected.utf8)
        if provided.isEmpty || provided.count != token.count { return false }
        var diff: UInt8 = 0
        for index in provided.indices { diff |= provided[index] ^ token[index] }
        return diff == 0
    }

    public static func verifyBearerToken(_ authHeader: String?,
                                         expected: String) -> Bool {
        guard let header = authHeader, !header.isEmpty,
              header.hasPrefix("Bearer ") else { return false }
        return verifyRawToken(String(header.dropFirst(7)), expected: expected)
    }

    static func stripPort(_ authority: String) -> String {
        if authority.hasPrefix("[") {
            if let close = authority.firstIndex(of: "]") {
                return String(authority[authority.index(after: authority.startIndex) ..< close])
            }
            return authority
        }
        return String(authority.split(separator: ":", maxSplits: 1).first ?? "")
    }

    public static func isAllowedHostHeader(
        _ hostHeader: String?, advertisedHost: String, bindAddress: String,
        scope: McpAccessScope? = nil, allowedPublicHosts: Set<String> = []
    ) -> Bool {
        guard let header = hostHeader,
              !header.trimmingCharacters(in: .whitespaces).isEmpty
        else { return false }
        let effectiveScope = scope
            ?? (bindAddress == "0.0.0.0" ? .lan : .loopback)
        let hostOnly = stripPort(header.trimmingCharacters(
            in: .whitespaces
        ).lowercased())
        var allowed: Set<String> = ["127.0.0.1", "localhost", "::1",
                                    advertisedHost.lowercased()]
        if bindAddress != "0.0.0.0" { allowed.insert(bindAddress.lowercased()) }
        if effectiveScope == .remotePublic {
            for host in allowedPublicHosts { allowed.insert(host.lowercased()) }
        }
        if allowed.contains(hostOnly) { return true }
        return (effectiveScope == .lan || effectiveScope == .remotePublic)
            && bindAddress == "0.0.0.0"
            && McpRelayProtocol.isPrivateLanIpv4(hostOnly)
    }

    public static func isAllowedOriginHeader(
        _ originHeader: String, advertisedHost: String,
        allowedPublicHosts: Set<String> = []
    ) -> Bool {
        let cleaned = originHeader.trimmingCharacters(
            in: .whitespaces
        ).lowercased()
        if cleaned == "null" { return false }
        var afterScheme = cleaned
        if cleaned.hasPrefix("http://") { afterScheme = String(cleaned.dropFirst(7)) }
        if cleaned.hasPrefix("https://") { afterScheme = String(cleaned.dropFirst(8)) }
        let authority = String(afterScheme.split(separator: "/").first ?? "")
        let host = stripPort(authority)
        return host == "127.0.0.1" || host == "localhost" || host == "::1"
            || host == advertisedHost.lowercased()
            || allowedPublicHosts.contains { $0.lowercased() == host }
    }

    /// Authenticated GET /health body fields (order-free).
    public static func healthFields(scope: McpAccessScope,
                                    killSwitchEngaged: Bool,
                                    serverName: String,
                                    tlsEnabled: Bool = false)
        -> [String: String] {
        [
            "status": "ok",
            "server": serverName,
            "version": McpCatalogPins.serverVersion,
            "protocolVersion": McpCatalogPins.protocolVersion,
            "scope": scope.rawValue,
            "tlsEnabled": tlsEnabled ? "true" : "false",
            "killSwitchEngaged": killSwitchEngaged ? "true" : "false",
        ]
    }

    public static func initializeInstructions(scope: McpAccessScope) -> String {
        // Android text names the platform; iOS translation swaps that word.
        "Linkpoint iOS MCP server (\(scope.label)). Supports full app control, diagnostics, and automated QA testing. Guarded tools obey user policy, RLVa locks, and the Emergency Kill Switch."
    }
}

/// Per-source-IP auth failure bucket: 5 failures -> 60 s lockout (429,
/// Retry-After 60). Success clears the bucket; an expired lockout
/// clears it on next check. Clock is injected (ms).
public struct McpAuthRateLimiter {
    public struct Bucket: Equatable {
        public var failures: Int
        public var blockedUntilMs: Int64
    }

    public private(set) var buckets: [String: Bucket] = [:]
    public init() {}

    public mutating func isRateLimited(_ remoteIp: String, nowMs: Int64) -> Bool {
        guard let bucket = buckets[remoteIp] else { return false }
        if bucket.blockedUntilMs > nowMs { return true }
        if bucket.blockedUntilMs >= 1 && bucket.blockedUntilMs <= nowMs {
            buckets.removeValue(forKey: remoteIp)
        }
        return false
    }

    public mutating func recordAuthFailure(_ remoteIp: String, nowMs: Int64) {
        let count = (buckets[remoteIp]?.failures ?? 0) + 1
        let blockedUntil: Int64 = count >= McpLocalServerPolicy.maxAuthFailures
            ? nowMs + McpLocalServerPolicy.authLockoutMs : 0
        buckets[remoteIp] = Bucket(failures: count, blockedUntilMs: blockedUntil)
    }

    public mutating func recordAuthSuccess(_ remoteIp: String) {
        buckets.removeValue(forKey: remoteIp)
    }
}

// MARK: - McpPolicyController delta

public enum McpPolicyProfile {
    /// applyPermissionProfile over a tool list. Caller clears
    /// session-approved tools first and records audit
    /// action "PROFILE_<NAME>", summary "Applied permission profile:
    /// <label>", decision ALLOWED, client "User".
    public static func permissions(
        profile: McpPermissionProfile, tools: [McpToolDescriptor]
    ) -> [String: McpToolPermission] {
        var result: [String: McpToolPermission] = [:]
        for tool in tools {
            switch profile {
            case .safeDefault:
                result[tool.name] = tool.defaultPermission
            case .interactiveAsk:
                if tool.category == .readOnly || tool.name == "stop_movement" {
                    result[tool.name] = .allow
                } else if tool.requireConfirmationFloor {
                    result[tool.name] = .off
                } else {
                    result[tool.name] = .ask
                }
            case .fullAppTest:
                result[tool.name] = tool.requireConfirmationFloor ? .ask : .allow
            }
        }
        return result
    }

    public static func auditAction(profile: McpPermissionProfile) -> String {
        "PROFILE_\(profile.rawValue)"
    }

    public static func auditSummary(profile: McpPermissionProfile) -> String {
        "Applied permission profile: \(profile.label)"
    }

    /// Audit argument summary: "(no arguments)" if empty; else
    /// "k=v" joined ", ", each value truncated to 48 chars, whole
    /// string truncated to 160; password/token keys (case-insensitive
    /// substring) redacted to "[REDACTED]". Values are pre-rendered strings.
    public static func summarizeArguments(
        _ args: [(key: String, renderedValue: String)]
    ) -> String {
        if args.isEmpty { return "(no arguments)" }
        let joined = args.map { entry -> String in
            let lowered = entry.key.lowercased()
            let value = (lowered.contains("password") || lowered.contains("token"))
                ? "[REDACTED]" : String(entry.renderedValue.prefix(48))
            return "\(entry.key)=\(value)"
        }.joined(separator: ", ")
        return String(joined.prefix(160))
    }
}
