// McpRelayCorePolicyTests.swift — Mirror cycle 445 (iOS, STAGED, s896)
// XCTest pins for sub-chunk A. No live sockets (Android postMcpRaw
// cases translated to pure policy calls). Apple proof pending.

import Foundation
import XCTest
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class McpRelayCorePolicyTests: XCTestCase {
    func testRelayUrlValidation() {
        XCTAssertEqual(
            McpRelayProtocol.validateRelayUrl("ws://relay.example.com/mcp"),
            .invalid(reason: "Plain ws:// is allowed only on loopback; use encrypted wss:// for internet relays.", kind: .relayPlainWs)
        )
        XCTAssertEqual(
            McpRelayProtocol.validateRelayUrl("wss://user:pass@relay.example.com/ws"),
            .invalid(reason: "Relay URL must not embed credentials.", kind: .relayCredentials)
        )
        XCTAssertEqual(
            McpRelayProtocol.validateRelayUrl("  wss://relay.example.com/ws "),
            .valid(normalizedUrl: "wss://relay.example.com/ws",
                   host: "relay.example.com", port: 443, isTls: true)
        )
        XCTAssertEqual(
            McpRelayProtocol.validateRelayUrl("ws://127.0.0.1:8765/ws"),
            .valid(normalizedUrl: "ws://127.0.0.1:8765/ws",
                   host: "127.0.0.1", port: 8765, isTls: false)
        )
        XCTAssertEqual(
            McpRelayProtocol.validateRelayUrl(""),
            .invalid(reason: "Enter a wss:// WebSocket relay URL.", kind: .relayEmpty)
        )
        XCTAssertEqual(
            McpRelayProtocol.validateRelayUrl("https://relay.example.com"),
            .invalid(reason: "Relay URL must start with wss:// (or ws:// on localhost for testing).", kind: .relayScheme)
        )
    }

    func testPublicEndpointValidationAndMetadataBlock() {
        XCTAssertEqual(
            McpRelayProtocol.validatePublicEndpointUrl("https://169.254.169.254/latest"),
            .invalid(reason: "Blocked link-local or cloud metadata host.", kind: .blockedMetadataHost)
        )
        XCTAssertEqual(
            McpRelayProtocol.validatePublicEndpointUrl("https://metadata.google.internal/"),
            .invalid(reason: "Blocked link-local or cloud metadata host.", kind: .blockedMetadataHost)
        )
        XCTAssertEqual(
            McpRelayProtocol.validatePublicEndpointUrl("https://[fd00:ec2::254]/"),
            .invalid(reason: "Blocked link-local or cloud metadata host.", kind: .blockedMetadataHost)
        )
        XCTAssertEqual(
            McpRelayProtocol.validatePublicEndpointUrl("https://my-phone.example.org"),
            .valid(normalizedUrl: "https://my-phone.example.org/mcp",
                   host: "my-phone.example.org", port: 443, isTls: true)
        )
        XCTAssertEqual(
            McpRelayProtocol.validatePublicEndpointUrl("https://my-phone.example.org/"),
            .valid(normalizedUrl: "https://my-phone.example.org/mcp",
                   host: "my-phone.example.org", port: 443, isTls: true)
        )
        XCTAssertEqual(
            McpRelayProtocol.validatePublicEndpointUrl("http://192.168.1.20:8765/mcp"),
            .valid(normalizedUrl: "http://192.168.1.20:8765/mcp",
                   host: "192.168.1.20", port: 8765, isTls: false)
        )
        XCTAssertEqual(
            McpRelayProtocol.validatePublicEndpointUrl("http://example.org/mcp"),
            .invalid(reason: "Use https:// for public internet access to protect Bearer tokens in transit.", kind: .publicPlainHttp)
        )
    }

    func testRelayAndPublicEndpointRejectNonCanonicalAndDisallowedHosts() {
        let blockedReason = "Blocked link-local or cloud metadata host."
        let blockedRelayUrls = [
            "wss://[::ffff:169.254.169.254]/relay",
            "wss://[::ffff:192.168.1.10]/relay",
            "wss://2852039166/relay",
            "wss://0xa9fea9fe/relay",
            "wss://0177.0.0.1/relay",
            "wss://127.1/relay",
            "wss://08.0.0.1/relay",
            "wss://127.0.0.256/relay",
            "wss://metadata.google.internal./relay",
            "wss://metadata.goog./relay",
            "wss://[fe80::1]/relay",
            "wss://[fd00::1]/relay",
            "wss://[fc00::1]/relay",
            "wss://192.168.1.10/relay",
            "wss://10.0.0.5/relay",
            "wss://172.16.0.1/relay",
            "wss://100.64.0.1/relay",
            "wss://0.0.0.0/relay",
            "wss://224.0.0.1/relay",
            "wss://240.0.0.1/relay",
            "wss://sub.localhost/relay",
        ]
        for url in blockedRelayUrls {
            XCTAssertEqual(
                McpRelayProtocol.validateRelayUrl(url),
                .invalid(reason: blockedReason, kind: .blockedMetadataHost),
                url
            )
        }

        // Exact loopback remains allowed for local testing.
        XCTAssertEqual(
            McpRelayProtocol.validateRelayUrl("ws://localhost:8765/ws"),
            .valid(normalizedUrl: "ws://localhost:8765/ws", host: "localhost", port: 8765, isTls: false)
        )
        XCTAssertEqual(
            McpRelayProtocol.validateRelayUrl("ws://[::1]:8765/ws"),
            .valid(normalizedUrl: "ws://[::1]:8765/ws", host: "::1", port: 8765, isTls: false)
        )
        XCTAssertEqual(
            McpRelayProtocol.validateRelayUrl("wss://8.8.8.8/relay"),
            .valid(normalizedUrl: "wss://8.8.8.8/relay", host: "8.8.8.8", port: 443, isTls: true)
        )

        let blockedPublicUrls = [
            "https://[::ffff:169.254.169.254]/latest",
            "https://[::ffff:192.168.1.20]/mcp",
            "https://2852039166/latest",
            "https://0xa9fea9fe/latest",
            "https://0xc0a80114/mcp",
            "https://0177.0.0.1/mcp",
            "https://127.1/mcp",
            "https://08.0.0.1/mcp",
            "https://127.0.0.256/mcp",
            "https://metadata.google.internal./",
            "https://[fe80::1]/mcp",
            "https://[fd00::1]/mcp",
            "https://[fc00::1]/mcp",
            "https://100.64.0.1/mcp",
            "https://0.0.0.0/mcp",
            "https://224.0.0.1/mcp",
            "https://240.0.0.1/mcp",
            "https://sub.localhost/mcp",
        ]
        for url in blockedPublicUrls {
            XCTAssertEqual(
                McpRelayProtocol.validatePublicEndpointUrl(url),
                .invalid(reason: blockedReason, kind: .blockedMetadataHost),
                url
            )
        }

        // Explicit RFC 1918 LAN and exact loopback remain allowed for LAN/local mode.
        XCTAssertEqual(
            McpRelayProtocol.validatePublicEndpointUrl("http://10.0.0.5:8765/mcp"),
            .valid(normalizedUrl: "http://10.0.0.5:8765/mcp", host: "10.0.0.5", port: 8765, isTls: false)
        )
        XCTAssertEqual(
            McpRelayProtocol.validatePublicEndpointUrl("http://127.0.0.1:8765/mcp"),
            .valid(normalizedUrl: "http://127.0.0.1:8765/mcp", host: "127.0.0.1", port: 8765, isTls: false)
        )
    }

    #if !canImport(FoundationNetworking)
        func testRelayTransportRejectsHttpRedirects() {
            let transport = McpRelayWebSocketTransport()
            let session = URLSession(configuration: .ephemeral)
            defer { session.invalidateAndCancel() }

            let originalUrl = URL(string: "wss://relay.example.com/ws")!
            let redirectTargets = [
                "http://169.254.169.254/latest/meta-data/",
                "https://relay.example.com/other-path",
                "wss://attacker.example/ws",
            ]

            for target in redirectTargets {
                let redirectUrl = URL(string: target)!
                let task = session.dataTask(with: originalUrl)
                let response = HTTPURLResponse(
                    url: originalUrl,
                    statusCode: 302,
                    httpVersion: "HTTP/1.1",
                    headerFields: ["Location": target]
                )!
                var newRequest = URLRequest(url: redirectUrl)
                newRequest.setValue("Bearer secret", forHTTPHeaderField: "Authorization")

                var callbackInvoked = false
                var redirectedRequest: URLRequest? = newRequest
                transport.urlSession(
                    session,
                    task: task,
                    willPerformHTTPRedirection: response,
                    newRequest: newRequest
                ) { nextRequest in
                    callbackInvoked = true
                    redirectedRequest = nextRequest
                }

                XCTAssertTrue(callbackInvoked, target)
                XCTAssertNil(redirectedRequest, target)
            }
        }
    #endif

    func testPrivateLanAndLinkLocal() {
        XCTAssertTrue(McpRelayProtocol.isPrivateLanIpv4("10.0.0.5"))
        XCTAssertTrue(McpRelayProtocol.isPrivateLanIpv4("172.16.0.1"))
        XCTAssertTrue(McpRelayProtocol.isPrivateLanIpv4("172.31.255.1"))
        XCTAssertFalse(McpRelayProtocol.isPrivateLanIpv4("172.32.0.1"))
        XCTAssertTrue(McpRelayProtocol.isPrivateLanIpv4("192.168.0.1"))
        XCTAssertFalse(McpRelayProtocol.isPrivateLanIpv4("8.8.8.8"))
        XCTAssertFalse(McpRelayProtocol.isPrivateLanIpv4("192.168.0.256"))
        XCTAssertTrue(McpRelayProtocol.isLinkLocalIpv4("169.254.10.1"))
        XCTAssertFalse(McpRelayProtocol.isLinkLocalIpv4("169.253.10.1"))
    }

    func testRelayFramePingEnvelopeAndRejection() {
        var executed: [String] = []
        let seam = McpRelayProtocol.ServerSeam(
            verifyRawToken: { $0 == "secret-token" },
            processJsonRpc: { body, _ in
                executed.append(body)
                return "{\"jsonrpc\":\"2.0\",\"id\":2,\"result\":{}}"
            }
        )
        XCTAssertEqual(
            McpRelayProtocol.handleIncomingRelayFrame("{\"type\":\"ping\"}", server: seam),
            .replyText("{\"type\":\"pong\"}")
        )
        XCTAssertEqual(
            McpRelayProtocol.handleIncomingRelayFrame("{\"type\":\"pong\"}", server: seam),
            .noReply
        )
        XCTAssertEqual(
            McpRelayProtocol.handleIncomingRelayFrame("{\"type\":\"relay_ack\"}", server: seam),
            .noReply
        )

        let bad = "{\"bearerToken\":\"wrong\",\"correlationId\":\"c1\",\"payload\":{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"tools/call\"}}"
        guard case .rejected(let reason, let errorText) =
            McpRelayProtocol.handleIncomingRelayFrame(bad, server: seam)
        else { return XCTFail("expected rejection") }
        XCTAssertEqual(reason, "Invalid or missing bearerToken in relay envelope")
        XCTAssertTrue(errorText?.contains("-32001") ?? false)
        XCTAssertTrue(errorText?.contains("c1") ?? false)
        XCTAssertTrue(executed.isEmpty)

        let good = "{\"bearerToken\":\"secret-token\",\"clientName\":\"CloudAgent\",\"correlationId\":\"c2\",\"payload\":{\"jsonrpc\":\"2.0\",\"id\":2,\"method\":\"tools/call\"}}"
        guard case .replyText(let reply) =
            McpRelayProtocol.handleIncomingRelayFrame(good, server: seam)
        else { return XCTFail("expected reply") }
        XCTAssertTrue(reply.contains("mcp_response"))
        XCTAssertTrue(reply.contains("c2"))
        XCTAssertEqual(executed.count, 1)
    }

    func testRelayFrameMalformedAndUnenveloped() {
        let seam = McpRelayProtocol.ServerSeam(
            verifyRawToken: { $0 == "secret-token" },
            processJsonRpc: { _, _ in nil }
        )
        guard case .rejected(_, let errorText) =
            McpRelayProtocol.handleIncomingRelayFrame("not json", server: seam)
        else { return XCTFail("expected rejection") }
        XCTAssertTrue(errorText?.contains("-32700") ?? false)

        guard case .rejected(let reason, _) = McpRelayProtocol
            .handleIncomingRelayFrame("{\"jsonrpc\":\"2.0\",\"id\":1}", server: seam)
        else { return XCTFail("expected rejection") }
        XCTAssertEqual(reason, "Unauthenticated relay frame rejected")

        // Authenticated socket, no token, notification -> no reply.
        XCTAssertEqual(
            McpRelayProtocol.handleIncomingRelayFrame(
                "{\"jsonrpc\":\"2.0\",\"method\":\"notifications/initialized\"}",
                server: seam, allowUnenvelopedOnAuthenticatedSocket: true
            ),
            .noReply
        )
        // Authenticated socket but wrong token present -> rejected.
        guard case .rejected(let badReason, _) = McpRelayProtocol
            .handleIncomingRelayFrame(
                "{\"jsonrpc\":\"2.0\",\"id\":1,\"bearerToken\":\"wrong\"}",
                server: seam, allowUnenvelopedOnAuthenticatedSocket: true
            )
        else { return XCTFail("expected rejection") }
        XCTAssertEqual(badReason, "Invalid bearerToken on frame")
    }

    func testAuthRateLimitFivePerSixtySeconds() {
        var limiter = McpAuthRateLimiter()
        let now: Int64 = 1_000_000
        for _ in 0 ..< 4 { limiter.recordAuthFailure("203.0.113.9", nowMs: now) }
        XCTAssertFalse(limiter.isRateLimited("203.0.113.9", nowMs: now))
        limiter.recordAuthFailure("203.0.113.9", nowMs: now)
        XCTAssertTrue(limiter.isRateLimited("203.0.113.9", nowMs: now))
        XCTAssertEqual(McpLocalServerPolicy.maxAuthFailures, 5)
        XCTAssertEqual(McpLocalServerPolicy.authLockoutMs, 60_000)
        XCTAssertEqual(McpLocalServerPolicy.retryAfterSeconds, 60)
        XCTAssertTrue(limiter.isRateLimited("203.0.113.9", nowMs: now + 59_999))
        XCTAssertFalse(limiter.isRateLimited("203.0.113.9", nowMs: now + 65_000))
        limiter.recordAuthFailure("203.0.113.9", nowMs: now)
        limiter.recordAuthSuccess("203.0.113.9")
        XCTAssertNil(limiter.buckets["203.0.113.9"])
    }

    func testHostOriginAllowlistsAndEndpointUrl() {
        XCTAssertTrue(McpLocalServerPolicy.isAllowedHostHeader(
            "mcp.linkpoint.example", advertisedHost: "127.0.0.1",
            bindAddress: "127.0.0.1", scope: .remotePublic,
            allowedPublicHosts: ["mcp.linkpoint.example"]
        ))
        XCTAssertFalse(McpLocalServerPolicy.isAllowedHostHeader(
            "attacker.example", advertisedHost: "127.0.0.1",
            bindAddress: "127.0.0.1", scope: .remotePublic,
            allowedPublicHosts: ["mcp.linkpoint.example"]
        ))
        XCTAssertTrue(McpLocalServerPolicy.isAllowedHostHeader(
            "192.168.1.20:8765", advertisedHost: "192.168.1.20",
            bindAddress: "0.0.0.0", scope: .lan
        ))
        XCTAssertFalse(McpLocalServerPolicy.isAllowedHostHeader(
            "192.168.1.20", advertisedHost: "127.0.0.1",
            bindAddress: "127.0.0.1", scope: .loopback
        ))
        XCTAssertFalse(McpLocalServerPolicy.isAllowedHostHeader(
            nil, advertisedHost: "127.0.0.1", bindAddress: "127.0.0.1"
        ))
        XCTAssertTrue(McpLocalServerPolicy.isAllowedOriginHeader(
            "https://mcp.linkpoint.example", advertisedHost: "127.0.0.1",
            allowedPublicHosts: ["mcp.linkpoint.example"]
        ))
        XCTAssertFalse(McpLocalServerPolicy.isAllowedOriginHeader(
            "null", advertisedHost: "127.0.0.1"
        ))
        XCTAssertFalse(McpLocalServerPolicy.isAllowedOriginHeader(
            "https://attacker.example", advertisedHost: "127.0.0.1"
        ))
        XCTAssertEqual(
            McpLocalServerPolicy.mcpUrl(
                scope: .remotePublic,
                publicEndpointUrl: "https://mcp.linkpoint.example/mcp",
                advertisedHost: "127.0.0.1", port: 8765
            ),
            "https://mcp.linkpoint.example/mcp"
        )
        XCTAssertEqual(
            McpLocalServerPolicy.mcpUrl(
                scope: .loopback, publicEndpointUrl: nil,
                advertisedHost: "127.0.0.1", port: 8765
            ),
            "http://127.0.0.1:8765/mcp"
        )
    }

    func testVerifyRawTokenAndBearer() {
        XCTAssertTrue(McpLocalServerPolicy.verifyRawToken("abc123", expected: "abc123"))
        XCTAssertTrue(McpLocalServerPolicy.verifyRawToken(" abc123 ", expected: "abc123"))
        XCTAssertFalse(McpLocalServerPolicy.verifyRawToken("abc124", expected: "abc123"))
        XCTAssertFalse(McpLocalServerPolicy.verifyRawToken("abc12", expected: "abc123"))
        XCTAssertFalse(McpLocalServerPolicy.verifyRawToken(nil, expected: "abc123"))
        XCTAssertFalse(McpLocalServerPolicy.verifyRawToken("  ", expected: "abc123"))
        XCTAssertTrue(McpLocalServerPolicy.verifyBearerToken(
            "Bearer abc123", expected: "abc123"
        ))
        XCTAssertFalse(McpLocalServerPolicy.verifyBearerToken(
            "bearer abc123", expected: "abc123"
        ))
        XCTAssertFalse(McpLocalServerPolicy.verifyBearerToken(
            nil, expected: "abc123"
        ))
    }

    func testPermissionProfilesAndAuditRedaction() {
        let tools = McpCatalogDelta.newTools + [
            McpToolDescriptor("rez_prim", .worldBuild, .off, floor: true),
            McpToolDescriptor("rename_object", .worldBuild, .off, floor: true),
            McpToolDescriptor("stop_movement", .navigation, .allow),
        ]
        let full = McpPolicyProfile.permissions(profile: .fullAppTest, tools: tools)
        XCTAssertEqual(full["navigate_app"], .allow)
        XCTAssertEqual(full["manage_session"], .allow)
        XCTAssertEqual(full["run_app_test_suite"], .allow)
        XCTAssertEqual(full["rez_prim"], .ask)
        XCTAssertEqual(full["rename_object"], .ask)

        let guided = McpPolicyProfile.permissions(profile: .interactiveAsk, tools: tools)
        XCTAssertEqual(guided["get_app_state"], .allow)
        XCTAssertEqual(guided["stop_movement"], .allow)
        XCTAssertEqual(guided["navigate_app"], .ask)
        XCTAssertEqual(guided["rez_prim"], .off)

        let safe = McpPolicyProfile.permissions(profile: .safeDefault, tools: tools)
        XCTAssertEqual(safe["navigate_app"], .ask)
        XCTAssertEqual(safe["capture_viewport_and_scene"], .allow)
        XCTAssertEqual(safe["rez_prim"], .off)
        XCTAssertEqual(McpPolicyProfile.auditAction(profile: .fullAppTest),
                       "PROFILE_FULL_APP_TEST")
        XCTAssertEqual(McpPolicyProfile.auditSummary(profile: .fullAppTest),
                       "Applied permission profile: Full App & Test Mode")

        let summary = McpPolicyProfile.summarizeArguments([
            (key: "action", renderedValue: "\"login_credentials\""),
            (key: "password", renderedValue: "\"SuperSecretPassword123\""),
            (key: "bearerToken", renderedValue: "\"tok\""),
        ])
        XCTAssertFalse(summary.contains("SuperSecretPassword123"))
        XCTAssertTrue(summary.contains("password=[REDACTED]"))
        XCTAssertTrue(summary.contains("bearerToken=[REDACTED]"))
        XCTAssertEqual(McpPolicyProfile.summarizeArguments([]), "(no arguments)")
    }

    func testCatalogPinsImageResultAndSchemaHelpers() {
        XCTAssertEqual(McpCatalogPins.serverVersion, "1.1.0")
        XCTAssertEqual(McpCatalogPins.protocolVersion, "2025-03-26")
        XCTAssertEqual(McpAccessScope.allCases.count, 4)
        XCTAssertEqual(McpPermissionProfile.allCases.count, 3)
        XCTAssertEqual(McpCatalogDelta.newTools.count, 13)
        XCTAssertEqual(McpCatalogDelta.newResources.count, 3)
        XCTAssertEqual(McpCatalogDelta.newPromptName, "run_full_app_qa")

        let image = McpExecutionResult(
            text: "{\"captured\":true}",
            imageBase64: "AQIDBA==", imageMimeType: "image/jpeg"
        )
        XCTAssertEqual(image.contentBlocks.count, 2)
        XCTAssertEqual(image.contentBlocks[1]["type"], "image")
        XCTAssertEqual(image.contentBlocks[1]["data"], "AQIDBA==")
        XCTAssertEqual(image.contentBlocks[1]["mimeType"], "image/jpeg")
        let defaultMime = McpExecutionResult(text: "x", imageBase64: "AQID")
        XCTAssertEqual(defaultMime.contentBlocks[1]["mimeType"], "image/jpeg")
        XCTAssertEqual(McpExecutionResult(text: "x").contentBlocks.count, 1)
        XCTAssertEqual(
            McpExecutionResult(text: "x", imageBase64: "  ").contentBlocks.count, 1
        )

        let schema = McpObjectSchema.objectSchema(
            [("action", McpObjectSchema.prop("string"))], required: ["action"]
        )
        XCTAssertEqual(schema.type, "object")
        XCTAssertEqual(schema.properties["action"], "string")
        XCTAssertEqual(schema.required, ["action"])
        XCTAssertEqual(McpObjectSchema.emptyObjectSchema().properties.count, 0)
        XCTAssertEqual(McpObjectSchema.emptyObjectSchema().required.count, 0)
    }
}

// Session 1887: LAN bind/TLS fail-closed (Android
// McpLocalServer validateAndResolveBindAddress +
// useTls = requireTls || !isLoopback).
final class Session1887McpBindTlsTests: XCTestCase {
    func testWildcardAndBlankBindRefused() {
        for bind in ["0.0.0.0", "::", "*", "  "] {
            XCTAssertNotNil(
                McpLocalServerPolicy.validateBindAddress(
                    bind, advertisedHost: "192.168.1.5",
                    scope: .lan
                ), bind
            )
        }
    }

    func testNonLanScopesBindLoopbackOnly() {
        for scope in [McpAccessScope.loopback,
                      .remotePublic, .internetRelay] {
            XCTAssertNil(
                McpLocalServerPolicy.validateBindAddress(
                    "127.0.0.1", advertisedHost: "127.0.0.1",
                    scope: scope
                )
            )
            XCTAssertNotNil(
                McpLocalServerPolicy.validateBindAddress(
                    "192.168.1.5", advertisedHost: "192.168.1.5",
                    scope: scope
                )
            )
        }
        XCTAssertTrue(
            McpLocalServerPolicy.isLoopbackBindAddress("127.0.0.2")
        )
        XCTAssertTrue(
            McpLocalServerPolicy.isLoopbackBindAddress("::1")
        )
        XCTAssertFalse(
            McpLocalServerPolicy.isLoopbackBindAddress("0177.0.0.1")
        )
    }

    func testLanBindsExactPrivateAdvertisedAddress() {
        XCTAssertNil(
            McpLocalServerPolicy.validateBindAddress(
                "192.168.1.5", advertisedHost: "192.168.1.5",
                scope: .lan
            )
        )
        XCTAssertNotNil(
            McpLocalServerPolicy.validateBindAddress(
                "192.168.1.5", advertisedHost: "192.168.1.6",
                scope: .lan
            )
        )
        XCTAssertNotNil(
            McpLocalServerPolicy.validateBindAddress(
                "8.8.8.8", advertisedHost: "8.8.8.8",
                scope: .lan
            )
        )
        XCTAssertNotNil(
            McpLocalServerPolicy.validateBindAddress(
                "127.0.0.1", advertisedHost: "127.0.0.1",
                scope: .lan
            )
        )
    }

    func testTlsRequiredOffLoopbackAndHttpsUrl() {
        XCTAssertFalse(
            McpLocalServerPolicy.requiresTls(
                bindAddress: "127.0.0.1"
            )
        )
        XCTAssertTrue(
            McpLocalServerPolicy.requiresTls(
                bindAddress: "192.168.1.5"
            )
        )
        XCTAssertTrue(
            McpLocalServerPolicy.requiresTls(
                bindAddress: "127.0.0.1", requireTls: true
            )
        )
        XCTAssertEqual(
            McpLocalServerPolicy.mcpUrl(
                scope: .lan, publicEndpointUrl: nil,
                advertisedHost: "192.168.1.5", port: 8765,
                tlsEnabled: true
            ),
            "https://192.168.1.5:8765/mcp"
        )
        XCTAssertEqual(
            McpBridgeServicePolicy.advertisedAndBind(
                scope: .lan, lanAddress: "192.168.1.5"
            ).bind, "192.168.1.5"
        )
        XCTAssertEqual(
            McpBridgeServicePolicy.advertisedAndBind(
                scope: .remotePublic, lanAddress: "192.168.1.5"
            ).bind, "127.0.0.1"
        )
    }
}
