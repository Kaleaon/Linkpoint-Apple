// McpConnectionBlockPolicy.swift — session 1542 (iOS leg).
// Mirror of Android McpConnectionBlock (5070772f + fd29b37c,
// Joe, Dec 18, 2026: "Make the connection a copy paste bit.
// Nothing complicated", phone-only, internet-reachable, no PC).
//
// One plain copy-paste block that connects any MCP agent to
// Linkpoint, instead of the separate copy buttons for URL, token,
// and client JSON. Honesty rules, pinned by
// McpConnectionBlockPolicyTests:
// - A placeholder endpoint (the example.com / <wifi-ip> stand-ins
//   shown before a scope is configured) yields a NOT READY block
//   naming what to fix first.
// - A stopped server, a missing token, or a LAN-only endpoint is
//   likewise NOT READY with the reason named; the configured
//   values still ride along so the same paste works once fixed.
// - The only credential in the block is the MCP Bearer token the
//   Control Center already exposes for copying. No account
//   credentials, session keys, or grid passwords ever enter it.
//
// iOS divergences from the Android wording, stated honestly:
// the iOS Bearer token is persistent in Keychain (not fresh per
// enable), so the block says switching MCP off stops access and
// Rotate Token revokes the token, rather than claiming the token
// itself is revoked by switching off. iOS has no separate relay
// registration token or TLS fingerprint surface, so neither is
// invented here. UNVERIFIED-ON-APPLE (Linux sandbox, no Xcode).

import Foundation

public enum McpConnectionBlockPolicy {
    /// Transport wording for the Internet WSS relay scope.
    public static let transportRelay = "Internet WSS relay (websocket)"

    /// Transport wording for the direct Streamable HTTP scopes.
    public static let transportHttp = "Streamable HTTP (MCP 2025-03-26)"

    private static let placeholderMarkers = [
        "example.com",
        "<wifi-ip>",
        "your-relay",
        "your-tunnel",
    ]

    /// True when `endpointUrl` is one of the screen's stand-in
    /// values rather than an address an agent could reach.
    public static func isPlaceholderEndpoint(_ endpointUrl: String) -> Bool {
        let url = endpointUrl
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        return url.isEmpty || placeholderMarkers.contains { url.contains($0) }
    }

    /// True when `endpointUrl` can only be reached from this
    /// device or the home Wi-Fi (loopback / private LAN / .local),
    /// never from the internet — a LAN-only block is NOT READY,
    /// with the relay named as the fix.
    private static func isLocalOnlyEndpoint(_ endpointUrl: String) -> Bool {
        let trimmed = endpointUrl
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        guard let schemeEnd = trimmed.range(of: "://") else { return false }
        var host = String(trimmed[schemeEnd.upperBound...])
        host = host.components(separatedBy: "/").first ?? ""
        host = host.components(separatedBy: ":").first ?? ""
        if host.hasPrefix("[") && host.hasSuffix("]") {
            host = String(host.dropFirst().dropLast())
        }
        if host.isEmpty { return false }
        if host == "localhost" || host.hasSuffix(".local") { return true }
        let parts = host.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 4 else { return false }
        return parts[0] == 127 || parts[0] == 10
            || (parts[0] == 192 && parts[1] == 168)
            || (parts[0] == 172 && (16 ... 31).contains(parts[1]))
            || (parts[0] == 169 && parts[1] == 254)
    }

    /// The internet address an agent dials for a stored app relay
    /// URL: same relay room, client role. The phone dials out to
    /// the relay (role=app), so no inbound port, PC, or bridge is
    /// involved.
    public static func clientRelayEndpoint(_ appRelayUrl: String) -> String {
        let url = appRelayUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        if url.contains("role=app") {
            return url.replacingOccurrences(of: "role=app", with: "role=client")
        }
        if url.contains("role=client") { return url }
        return url.contains("?") ? url + "&role=client" : url + "?role=client"
    }

    /// Builds the paste-ready block.
    public static func build(
        transport: String,
        endpointUrl: String,
        bearerToken: String,
        serverRunning: Bool,
        extraProblem: String? = nil
    ) -> String {
        let endpoint = endpointUrl
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let token = bearerToken
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let isRelay = transport == transportRelay

        var problems: [String] = []
        if isPlaceholderEndpoint(endpoint) {
            problems.append(
                "the endpoint below is still a placeholder - in Linkpoint, "
                    + "pick an access scope and set a real URL first"
            )
        }
        if token.isEmpty {
            problems.append(
                "no Bearer token is loaded yet - reopen the MCP Control Center"
            )
        }
        if !serverRunning {
            problems.append(
                "the MCP server is not started yet - start it in the "
                    + "MCP Control Center"
            )
        }
        if isLocalOnlyEndpoint(endpoint) {
            problems.append(
                "this endpoint is only reachable on this phone or home "
                    + "Wi-Fi, not over the internet - select the Internet "
                    + "WSS Relay scope (phone dials out to the relay, no PC "
                    + "needed) or a public https tunnel"
            )
        }
        if let extraProblem,
           !extraProblem.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            problems.append(extraProblem)
        }
        let status = problems.isEmpty
            ? "Status: READY"
            : "Status: NOT READY YET - " + problems.joined(separator: "; ")

        if isRelay {
            // Shared FlipPipe/TeleFlip/Linkpoint block shape
            // (MCP-RELAY-BLOCK-SPEC.md, Dec 18, 2026): internet
            // relay address + client token, phone-only.
            var lines = [
                "MCP connection \u{2014} Linkpoint",
                "Relay: " + (endpoint.components(separatedBy: "?").first ?? endpoint),
            ]
            if !token.isEmpty {
                lines.append("Token: " + token)
            }
            lines.append(
                "Protocol: MCP JSON-RPC 2.0 over WebSocket. Connect with "
                    + "?role=client and Authorization: Bearer <Token>. Valid "
                    + "only while MCP controls are switched on in Linkpoint "
                    + "on Joe's phone; switching off stops access, and "
                    + "Rotate Token revokes this token."
            )
            lines.append(status)
            lines.append(
                "Send initialize first, then tools/list. Per-tool "
                    + "permissions and approval prompts on the phone still "
                    + "apply; the Emergency Kill Switch stops everything. "
                    + "Treat the token like a password: do not share or log it."
            )
            return lines.joined(separator: "\n")
        }

        var lines = [
            "Linkpoint MCP connection - paste this whole block to any agent",
            status,
            "Transport: Streamable HTTP MCP",
            "Endpoint: " + endpoint,
        ]
        if !token.isEmpty {
            lines.append("Authorization: Bearer " + token)
        }
        lines.append(
            "How to connect: POST JSON-RPC 2.0 to the endpoint with the "
                + "Authorization header above. Send an MCP initialize "
                + "request first (protocol 2025-03-26), then tools/list."
        )
        lines.append(
            "The Bearer token stays the same until you rotate it in "
                + "Linkpoint; switching MCP off stops access but does "
                + "not change the token."
        )
        lines.append(
            "Rules: this only works while MCP is enabled in Linkpoint. "
                + "Tool permissions and approval prompts on the phone may "
                + "apply; the Emergency Kill Switch stops everything. "
                + "Treat the token like a password: do not share or log it."
        )
        return lines.joined(separator: "\n")
    }
}
