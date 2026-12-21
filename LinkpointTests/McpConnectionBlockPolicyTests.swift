// McpConnectionBlockPolicyTests.swift — session 1542 (iOS leg).
// Mirror of Android McpConnectionBlockTest (5070772f/fd29b37c),
// adapted where iOS honestly differs: no relay registration token
// or TLS fingerprint exists on iOS, and the Bearer token is
// persistent in Keychain rather than fresh per enable.
// UNVERIFIED-ON-APPLE (Linux sandbox, no Xcode).
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class McpConnectionBlockPolicyTests: XCTestCase {
    func testReadyHttpBlockCarriesEverythingAnAgentNeeds() {
        let block = McpConnectionBlockPolicy.build(
            transport: McpConnectionBlockPolicy.transportHttp,
            endpointUrl: "https://tunnel.example.org/mcp",
            bearerToken: "bearer-1234567890",
            serverRunning: true
        )
        XCTAssertTrue(block.contains("Status: READY"))
        XCTAssertTrue(block.contains("Endpoint: https://tunnel.example.org/mcp"))
        XCTAssertTrue(block.contains("Authorization: Bearer bearer-1234567890"))
        XCTAssertTrue(block.contains("initialize"))
        XCTAssertTrue(block.contains("tools/list"))
        XCTAssertFalse(block.contains("Relay registration token"))
        // iOS token is persistent: never claim fresh-per-enable.
        XCTAssertTrue(block.contains("stays the same until you rotate it"))
        XCTAssertFalse(block.contains("fresh every time"))
    }

    func testReadyRelayBlockCarriesTokenAndEnvelopeNote() {
        let block = McpConnectionBlockPolicy.build(
            transport: McpConnectionBlockPolicy.transportRelay,
            endpointUrl: "wss://relay.example.org/relay/room?role=client",
            bearerToken: "bearer-1234567890",
            serverRunning: true
        )
        XCTAssertTrue(block.contains("Status: READY"))
        XCTAssertTrue(block.contains("Authorization: Bearer <Token>"))
        XCTAssertTrue(block.contains("Relay: wss://relay.example.org/relay/room"))
        XCTAssertTrue(block.contains("Token: bearer-1234567890"))
        XCTAssertTrue(block.contains("Rotate Token revokes this token"))
    }

    func testPlaceholderEndpointIsNotReadyAndSaysWhy() {
        let block = McpConnectionBlockPolicy.build(
            transport: McpConnectionBlockPolicy.transportRelay,
            endpointUrl: "wss://your-relay.example.com/mcp-relay",
            bearerToken: "bearer-1234567890",
            serverRunning: true
        )
        XCTAssertTrue(block.contains("Status: NOT READY YET"))
        XCTAssertTrue(block.contains("placeholder"))
        XCTAssertFalse(block.contains("Status: READY"))
    }

    func testStoppedServerIsNotReadyButKeepsConfiguredValues() {
        let block = McpConnectionBlockPolicy.build(
            transport: McpConnectionBlockPolicy.transportHttp,
            endpointUrl: "http://127.0.0.1:8765/mcp",
            bearerToken: "bearer-1234567890",
            serverRunning: false
        )
        XCTAssertTrue(block.contains("Status: NOT READY YET"))
        XCTAssertTrue(block.contains("not started yet"))
        XCTAssertTrue(block.contains("not over the internet"))
        XCTAssertTrue(block.contains("Endpoint: http://127.0.0.1:8765/mcp"))
        XCTAssertTrue(block.contains("Authorization: Bearer bearer-1234567890"))
    }

    func testBlankTokenIsNotReadyAndNeverPrintsAnEmptyBearerLine() {
        let block = McpConnectionBlockPolicy.build(
            transport: McpConnectionBlockPolicy.transportHttp,
            endpointUrl: "http://127.0.0.1:8765/mcp",
            bearerToken: "  ",
            serverRunning: true
        )
        XCTAssertTrue(block.contains("Status: NOT READY YET"))
        XCTAssertTrue(block.contains("no Bearer token"))
        XCTAssertFalse(block.contains("Authorization: Bearer"))
    }

    func testLanEndpointIsNotReadyForInternetAgent() {
        let block = McpConnectionBlockPolicy.build(
            transport: McpConnectionBlockPolicy.transportHttp,
            endpointUrl: "https://192.168.1.40:8765/mcp",
            bearerToken: "bearer-1234567890",
            serverRunning: true
        )
        XCTAssertTrue(block.contains("Status: NOT READY YET"))
        XCTAssertTrue(block.contains("not over the internet"))
        XCTAssertTrue(block.contains("Internet WSS Relay"))
        // Local-only detection is private to the policy; pin it
        // through the public block: loopback and private-LAN
        // endpoints are NOT READY even while running with a token,
        // a public relay endpoint is READY.
        for localUrl in ["http://127.0.0.1:8765/mcp",
                         "https://10.0.0.5:8765/mcp"] {
            let localBlock = McpConnectionBlockPolicy.build(
                transport: McpConnectionBlockPolicy.transportHttp,
                endpointUrl: localUrl,
                bearerToken: "bearer-1234567890",
                serverRunning: true
            )
            XCTAssertTrue(localBlock.contains("Status: NOT READY YET"))
            XCTAssertTrue(localBlock.contains("not over the internet"))
        }
        let publicBlock = McpConnectionBlockPolicy.build(
            transport: McpConnectionBlockPolicy.transportHttp,
            endpointUrl: "wss://relay.example.org/relay/room",
            bearerToken: "bearer-1234567890",
            serverRunning: true
        )
        XCTAssertTrue(publicBlock.contains("Status: READY"))
    }

    func testClientRelayEndpointFlipsAppRoleToClient() {
        XCTAssertEqual(
            McpConnectionBlockPolicy.clientRelayEndpoint(
                "wss://relay.example.org/relay/room123?role=app"
            ),
            "wss://relay.example.org/relay/room123?role=client"
        )
        XCTAssertEqual(
            McpConnectionBlockPolicy.clientRelayEndpoint(
                "wss://relay.example.org/relay/room123"
            ),
            "wss://relay.example.org/relay/room123?role=client"
        )
    }

    func testPlaceholderDetectionCoversScreenStandIns() {
        XCTAssertTrue(McpConnectionBlockPolicy.isPlaceholderEndpoint(""))
        XCTAssertTrue(
            McpConnectionBlockPolicy.isPlaceholderEndpoint(
                "https://<wifi-ip>:8765/mcp"
            )
        )
        XCTAssertTrue(
            McpConnectionBlockPolicy.isPlaceholderEndpoint(
                "https://your-tunnel.example.com/mcp"
            )
        )
        XCTAssertFalse(
            McpConnectionBlockPolicy.isPlaceholderEndpoint(
                "http://127.0.0.1:8765/mcp"
            )
        )
        XCTAssertFalse(
            McpConnectionBlockPolicy.isPlaceholderEndpoint(
                "wss://relay.example.org/relay/room"
            )
        )
    }
}
