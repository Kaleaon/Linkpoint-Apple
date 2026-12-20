// McpBridgeRuntimeTests.swift — Unit tests for the native Apple MCP automation
// bridge runtime: McpBridgeCoordinator lifecycle, KeychainStore bearer token
// persistence/rotation, McpHttpRequestEvaluator security & JSON-RPC dispatch,
// outbound WSS relay frame routing, and HUD/WorldTools shell integration.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

// MARK: - Test Doubles

private final class MockMcpLocalServer: McpLocalServerTransporting {
    private(set) var isRunning = false
    private(set) var boundPort = McpLocalServerPolicy.defaultPort
    private(set) var startCalls = 0
    private(set) var stopCalls = 0
    private(set) var lastConfig: McpHttpServerConfig?
    private(set) var lastEvaluator: McpHttpRequestEvaluator?
    var startResult: Result<Int, Error>?

    func start(
        config: McpHttpServerConfig,
        evaluator: McpHttpRequestEvaluator,
        onReady: @escaping (Result<Int, Error>) -> Void
    ) {
        startCalls += 1
        lastConfig = config
        lastEvaluator = evaluator
        let outcome = startResult ?? .success(config.port)
        switch outcome {
        case .success(let port):
            isRunning = true
            boundPort = port
        case .failure:
            isRunning = false
        }
        onReady(outcome)
    }

    func stop() {
        stopCalls += 1
        isRunning = false
    }
}

private final class MockMcpRelayTransport: McpRelayTransporting {
    private(set) var startCalls = 0
    private(set) var closeCalls = 0
    private(set) var lastUrl: String?
    private(set) var lastToken: String?
    private var serverSeam: McpRelayProtocol.ServerSeam?
    private var stateHandler: ((McpRelayConnectionState) -> Void)?

    func start(
        rawRelayUrl: String,
        bearerToken: String,
        serverSeam: McpRelayProtocol.ServerSeam,
        onStateChanged: @escaping (McpRelayConnectionState) -> Void
    ) throws {
        startCalls += 1
        lastUrl = rawRelayUrl
        lastToken = bearerToken
        self.serverSeam = serverSeam
        stateHandler = onStateChanged
        onStateChanged(McpRelayConnectionState(
            active: true, connected: true, relayUrl: rawRelayUrl,
            statusText: "Connected via encrypted WSS relay"
        ))
    }

    func close() {
        closeCalls += 1
        stateHandler?(McpRelayConnectionState(
            active: false, connected: false,
            relayUrl: lastUrl ?? "", statusText: "Off"
        ))
    }

    func simulateIncomingRelayFrame(_ text: String) -> String? {
        guard let serverSeam else { return nil }
        let outcome = McpRelayProtocol.handleIncomingRelayFrame(
            text, server: serverSeam
        )
        return McpRelayClientPolicy.replyText(for: outcome)
    }
}

private final class MockBackgroundAssertionManager: McpBackgroundAssertionManaging {
    private(set) var beginCalls = 0
    private(set) var endCalls = 0
    private(set) var isActive = false
    private var expirationHandler: (() -> Void)?

    func beginAssertion(expirationHandler: @escaping () -> Void) -> Bool {
        beginCalls += 1
        isActive = true
        self.expirationHandler = expirationHandler
        return true
    }

    func endAssertion() {
        endCalls += 1
        isActive = false
        expirationHandler = nil
    }

    func triggerExpiration() {
        let handler = expirationHandler
        expirationHandler = nil
        isActive = false
        handler?()
    }
}

// MARK: - Runtime Tests

@MainActor
final class McpBridgeRuntimeTests: XCTestCase {
    private var defaultsSuiteName: String!
    private var defaults: UserDefaults!
    private var keychainBackend: MockKeychainBackend!
    private var keychain: KeychainStore!
    private var mockServer: MockMcpLocalServer!
    private var mockRelay: MockMcpRelayTransport!
    private var mockBackground: MockBackgroundAssertionManager!
    private var nowMs: Int64 = 1_700_000_000_000

    override func setUp() {
        super.setUp()
        defaultsSuiteName = "McpBridgeRuntimeTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: defaultsSuiteName)!
        keychainBackend = MockKeychainBackend()
        keychain = KeychainStore(backend: keychainBackend)
        mockServer = MockMcpLocalServer()
        mockRelay = MockMcpRelayTransport()
        mockBackground = MockBackgroundAssertionManager()
        nowMs = 1_700_000_000_000
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: defaultsSuiteName)
        defaults = nil
        defaultsSuiteName = nil
        keychain = nil
        keychainBackend = nil
        mockServer = nil
        mockRelay = nil
        mockBackground = nil
        super.tearDown()
    }

    private func makeCoordinator(
        hostActions: McpHostActions = McpHostActions()
    ) -> McpBridgeCoordinator {
        McpBridgeCoordinator(
            keychain: keychain,
            defaults: defaults,
            serverFactory: { [unowned self] in self.mockServer },
            relayFactory: { [unowned self] in self.mockRelay },
            backgroundAssertions: mockBackground,
            hostActions: hostActions,
            clockMs: { [unowned self] in self.nowMs }
        )
    }

    private func assertRuntimeRunning(
        _ coordinator: McpBridgeCoordinator,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        if case .running = coordinator.runtimeStatus {
            // Running carries endpoint/scope payloads; case is the contract.
        } else {
            XCTFail(
                "Expected .running runtimeStatus, got \(coordinator.runtimeStatus)",
                file: file, line: line
            )
        }
    }

    // MARK: - Platform Identity

    func testPlatformIdentityNeverUsesAndroidServerName() {
        let name = McpPlatformIdentity.serverName
        XCTAssertNotEqual(name, "linkpoint-android")
        XCTAssertTrue(
            ["linkpoint-macos", "linkpoint-ios", "linkpoint-visionos"].contains(name),
            "Unexpected MCP server name: \(name)"
        )
    }

    // MARK: - Keychain Token Storage & Rotation

    func testBearerTokenStoredInKeychainAndRotatesCleanly() {
        let coordinator = makeCoordinator()
        let firstToken = coordinator.bearerToken
        XCTAssertGreaterThanOrEqual(
            firstToken.count,
            McpAppTestRunnerPolicy.minBearerTokenLength
        )
        // Token must live in Keychain, never in UserDefaults.
        let allDefaultsValues = defaults.dictionaryRepresentation().values.compactMap { $0 as? String }
        XCTAssertFalse(allDefaultsValues.contains(firstToken))

        let rotatedToken = coordinator.rotateBearerToken()
        XCTAssertNotEqual(firstToken, rotatedToken)
        XCTAssertGreaterThanOrEqual(
            rotatedToken.count,
            McpAppTestRunnerPolicy.minBearerTokenLength
        )
        XCTAssertEqual(coordinator.bearerToken, rotatedToken)

        // A new coordinator reading the same KeychainStore loads the rotated token.
        let reloaded = makeCoordinator()
        XCTAssertEqual(reloaded.bearerToken, rotatedToken)
    }

    // MARK: - Lifecycle, Kill Switch, ScenePhase, and Idle Watchdog

    func testNoAutoRestartOnRelaunchAndExplicitStartStop() {
        let coordinator = makeCoordinator()
        XCTAssertEqual(coordinator.runtimeStatus, .stopped)
        XCTAssertEqual(coordinator.lifecycleStatus, .stopped)
        XCTAssertFalse(coordinator.killSwitchChipVisible)
        XCTAssertEqual(mockServer.startCalls, 0)

        coordinator.setServerEnabled(true)
        XCTAssertEqual(mockServer.startCalls, 1)
        assertRuntimeRunning(coordinator)
        XCTAssertEqual(coordinator.lifecycleStatus, .running)
        XCTAssertTrue(coordinator.killSwitchChipVisible)

        coordinator.setServerEnabled(false)
        XCTAssertEqual(mockServer.stopCalls, 1)
        XCTAssertEqual(coordinator.runtimeStatus, .stopped)
        XCTAssertEqual(coordinator.lifecycleStatus, .stopped)
        XCTAssertFalse(coordinator.killSwitchChipVisible)
    }

    func testStartFailureTransitionsToErrorState() {
        mockServer.startResult = .failure(McpLocalServerError.listenerFailed("Port already in use"))
        let coordinator = makeCoordinator()
        coordinator.setServerEnabled(true)

        XCTAssertEqual(coordinator.lifecycleStatus, .failed("Port already in use"))
        if case .failed(let message) = coordinator.runtimeStatus {
            XCTAssertTrue(message.contains("Port already in use"))
        } else {
            XCTFail("Expected .failed runtimeStatus, got \(coordinator.runtimeStatus)")
        }
    }

    func testKillSwitchStopsMovementBlocksMutationsAndResumes() {
        var stopMovementCalls = 0
        var teleportHomeCalls = 0
        let coordinator = makeCoordinator(
            hostActions: McpHostActions(
                snapshotProvider: { McpHostSnapshot(isConnected: true, regionName: "Ahern") },
                onStopMovement: { stopMovementCalls += 1 },
                onTeleportHome: {
                    teleportHomeCalls += 1
                    return true
                }
            )
        )
        coordinator.applyPermissionProfile(.fullAppTest)
        coordinator.setServerEnabled(true)

        coordinator.engageKillSwitch()
        XCTAssertTrue(coordinator.killSwitchEngaged)
        XCTAssertEqual(stopMovementCalls, 1)
        XCTAssertTrue(coordinator.killSwitchChipVisible)

        // Mutating tool must be rejected while kill switch is engaged.
        let blockedRequest = """
        {"jsonrpc":"2.0","id":7,"method":"tools/call","params":{"name":"teleport_history_action","arguments":{"action":"home"}}}
        """
        let blockedResponse = coordinator.processJsonRpc(blockedRequest, clientName: "TestClient") ?? ""
        XCTAssertTrue(blockedResponse.contains("Kill Switch"))
        XCTAssertEqual(teleportHomeCalls, 0)

        // Resuming restores mutating execution.
        coordinator.resumeFromKillSwitch()
        XCTAssertFalse(coordinator.killSwitchEngaged)
        let allowedResponse = coordinator.processJsonRpc(blockedRequest, clientName: "TestClient") ?? ""
        XCTAssertTrue(allowedResponse.contains("Teleport home initiated"))
        XCTAssertEqual(teleportHomeCalls, 1)
    }

    func testScenePhaseBackgroundAssertionAndExpirationStopsServer() {
        let coordinator = makeCoordinator()
        coordinator.setServerEnabled(true)
        assertRuntimeRunning(coordinator)

        coordinator.handleScenePhase(.background)
        #if os(iOS) || os(visionOS)
            XCTAssertEqual(mockBackground.beginCalls, 1)
            mockBackground.triggerExpiration()
            XCTAssertEqual(coordinator.runtimeStatus, .stopped)
            XCTAssertEqual(mockServer.stopCalls, 1)
        #else
            // macOS keeps the listener running in background without iOS task assertions.
            assertRuntimeRunning(coordinator)
        #endif

        coordinator.handleScenePhase(.active)
        coordinator.destroy()
        XCTAssertEqual(coordinator.runtimeStatus, .stopped)
    }

    func testIdleWatchdogStopsAfterDisconnectedTimeout() {
        let coordinator = makeCoordinator(
            hostActions: McpHostActions(
                snapshotProvider: { McpHostSnapshot(isConnected: false) }
            )
        )
        coordinator.setServerEnabled(true)
        assertRuntimeRunning(coordinator)

        // 5 minutes elapsed: should NOT stop yet (disconnected timeout is 15 minutes).
        nowMs += 5 * 60 * 1_000
        XCTAssertFalse(coordinator.evaluateIdleWatchdogOnce())
        assertRuntimeRunning(coordinator)

        // Advance past 15 minutes total idle: watchdog must stop server.
        nowMs += 11 * 60 * 1_000
        XCTAssertTrue(coordinator.evaluateIdleWatchdogOnce())
        XCTAssertEqual(coordinator.runtimeStatus, .stopped)
    }

    // MARK: - HTTP Security Evaluator & Rate Limiter

    func testHttpEvaluatorEnforcesHostOriginBodyLimitAuthAndRateLimit() {
        let coordinator = makeCoordinator(
            hostActions: McpHostActions(
                snapshotProvider: { McpHostSnapshot(isConnected: true, regionName: "Sandboxed") }
            )
        )
        coordinator.setServerEnabled(true)
        guard let evaluator = mockServer.lastEvaluator else {
            return XCTFail("Expected MockMcpLocalServer to receive evaluator")
        }
        let token = coordinator.bearerToken
        let validHost = "127.0.0.1:\(coordinator.port)"

        // 1. Disallowed Host -> 403
        let badHost = evaluator.evaluate(
            McpHttpRequest(
                method: "GET",
                path: "/health",
                headers: ["Host": "evil.example.com", "Authorization": "Bearer \(token)"]
            ),
            remoteIp: "127.0.0.1"
        )
        XCTAssertEqual(badHost.statusCode, 403)

        // 2. Disallowed Origin -> 403
        let badOrigin = evaluator.evaluate(
            McpHttpRequest(
                method: "GET",
                path: "/health",
                headers: [
                    "Host": validHost,
                    "Origin": "https://evil.example.com",
                    "Authorization": "Bearer \(token)",
                ]
            ),
            remoteIp: "127.0.0.1"
        )
        XCTAssertEqual(badOrigin.statusCode, 403)

        // 3. Body > 64 KiB -> 413
        let oversizedBody = Data(repeating: 0x41, count: McpLocalServerPolicy.maxBodyBytes + 1)
        let tooLarge = evaluator.evaluate(
            McpHttpRequest(
                method: "POST",
                path: "/mcp",
                headers: ["Host": validHost, "Authorization": "Bearer \(token)"],
                body: oversizedBody
            ),
            remoteIp: "127.0.0.1"
        )
        XCTAssertEqual(tooLarge.statusCode, 413)

        // 4. 5 auth failures -> 401 x4 then 429 with Retry-After: 60
        for attempt in 1 ... 4 {
            let response = evaluator.evaluate(
                McpHttpRequest(
                    method: "GET",
                    path: "/health",
                    headers: ["Host": validHost, "Authorization": "Bearer wrong-\(attempt)"]
                ),
                remoteIp: "192.0.2.55"
            )
            XCTAssertEqual(response.statusCode, 401, "Attempt \(attempt) should return 401")
        }
        let lockedOut = evaluator.evaluate(
            McpHttpRequest(
                method: "GET",
                path: "/health",
                headers: ["Host": validHost, "Authorization": "Bearer wrong-5"]
            ),
            remoteIp: "192.0.2.55"
        )
        XCTAssertEqual(lockedOut.statusCode, 429)
        XCTAssertEqual(lockedOut.headers["Retry-After"], "60")

        // 5. Authenticated GET /health -> 200 with Apple server name (never linkpoint-android)
        let health = evaluator.evaluate(
            McpHttpRequest(
                method: "GET",
                path: "/health",
                headers: ["Host": validHost, "Authorization": "Bearer \(token)"]
            ),
            remoteIp: "127.0.0.1"
        )
        XCTAssertEqual(health.statusCode, 200)
        XCTAssertTrue(health.bodyString.contains(McpPlatformIdentity.serverName))
        XCTAssertFalse(health.bodyString.contains("linkpoint-android"))

        // 6. Authenticated POST /mcp initialize -> 200 with Apple serverInfo.name
        let initReq = Data(
            #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"clientInfo":{"name":"Claude"}}}"#.utf8
        )
        let initResp = evaluator.evaluate(
            McpHttpRequest(
                method: "POST",
                path: "/mcp",
                headers: ["Host": validHost, "Authorization": "Bearer \(token)"],
                body: initReq
            ),
            remoteIp: "127.0.0.1"
        )
        XCTAssertEqual(initResp.statusCode, 200)
        XCTAssertTrue(initResp.bodyString.contains(McpPlatformIdentity.serverName))
        XCTAssertFalse(initResp.bodyString.contains("linkpoint-android"))
    }

    func testHttpRequestParserRejectsOversizedContentLength() {
        let raw = "POST /mcp HTTP/1.1\r\nHost: 127.0.0.1:47891\r\nContent-Length: 70000\r\n\r\n"
        let result = McpHttpRequestParser.parse(Data(raw.utf8))
        XCTAssertEqual(result, .payloadTooLarge)
    }

    // MARK: - World-Build Capability Gate & Test Suite Tool

    func testWorldBuildToolIsExplicitlyCapabilityGatedAndTestSuiteRuns() {
        let coordinator = makeCoordinator(
            hostActions: McpHostActions(
                snapshotProvider: {
                    McpHostSnapshot(
                        sessionInitialised: true,
                        isConnected: true,
                        regionName: "Sandbox",
                        worldBuildFfiAvailable: false
                    )
                }
            )
        )
        coordinator.applyPermissionProfile(.fullAppTest)
        coordinator.setServerEnabled(true)

        let rezRequest = """
        {"jsonrpc":"2.0","id":11,"method":"tools/call","params":{"name":"rez_prim","arguments":{"shape":"box"}}}
        """
        // Confirmation floor: rez_prim asks even under fullAppTest;
        // approve for the session, then the capability gate answers.
        let approvalResponse = coordinator.processJsonRpc(rezRequest, clientName: "QA") ?? ""
        XCTAssertTrue(approvalResponse.contains("requires interactive user approval"))
        coordinator.approvePendingTool(forSession: true)
        let rezResponse = coordinator.processJsonRpc(rezRequest, clientName: "QA") ?? ""
        XCTAssertTrue(rezResponse.contains("capability-gated") || rezResponse.contains("unavailable"))

        let suiteRequest = """
        {"jsonrpc":"2.0","id":12,"method":"tools/call","params":{"name":"run_app_test_suite","arguments":{"suite":"security"}}}
        """
        let suiteResponse = coordinator.processJsonRpc(suiteRequest, clientName: "QA") ?? ""
        XCTAssertTrue(suiteResponse.contains("bearer_token_entropy"))
        XCTAssertTrue(suiteResponse.contains("world_build_confirmation_floor"))
    }

    // MARK: - Outbound WSS Relay Transport

    func testRelayModeStartsWssTransportWithoutCredentialsInHelloFrameAndRoutesRpc() {
        let coordinator = makeCoordinator(
            hostActions: McpHostActions(
                snapshotProvider: { McpHostSnapshot(isConnected: true, regionName: "RelayGrid") }
            )
        )
        coordinator.setRelayUrl("wss://relay.example.com/mcp")
        coordinator.setAccessScope(.internetRelay)
        coordinator.setServerEnabled(true)

        XCTAssertEqual(mockRelay.startCalls, 1)
        XCTAssertEqual(mockRelay.lastUrl, "wss://relay.example.com/mcp")
        XCTAssertEqual(mockRelay.lastToken, coordinator.bearerToken)
        // Hello frame MUST NOT carry the bearer token or credentials.
        let hello = McpRelayClientPolicy.helloFrame()
        XCTAssertTrue(hello.contains("linkpoint_ready"))
        XCTAssertFalse(hello.contains(coordinator.bearerToken))

        // Relay RPC frame round-trip.
        let frame = """
        {"bearerToken":"\(coordinator.bearerToken)","clientName":"RelayTest",\
        "correlationId":"req-42","payload":{"jsonrpc":"2.0","id":42,\
        "method":"tools/list"}}
        """
        let responseFrame = mockRelay.simulateIncomingRelayFrame(frame) ?? ""
        XCTAssertTrue(responseFrame.contains("mcp_response"))
        XCTAssertTrue(responseFrame.contains("req-42"))
        XCTAssertTrue(responseFrame.contains("get_app_state"))

        // Preferences persisted non-secret relay URL.
        XCTAssertEqual(
            defaults.string(forKey: McpPrefsPolicy.relayUrlKey),
            "wss://relay.example.com/mcp"
        )
        XCTAssertEqual(
            defaults.string(forKey: McpPrefsPolicy.accessScopeKey),
            McpAccessScope.internetRelay.rawValue
        )
    }

    // MARK: - HUD & World Tools Shell Integration

    func testHudTopSlotsAndWorldToolsVisibilityReflectMcpKillSwitchState() {
        let hiddenPlan = HudMeasuredSlotLayout.solveTopSlots(
            viewportWidth: 420, viewportHeight: 844,
            mcpKillSwitchVisible: false
        )
        // No kill-switch chip: top-end cluster is the 48pt Zen toggle only.
        XCTAssertEqual(hiddenPlan.topEndBounds.width, 48, accuracy: 0.001)

        let visiblePlan = HudMeasuredSlotLayout.solveTopSlots(
            viewportWidth: 420, viewportHeight: 844,
            mcpKillSwitchVisible: true
        )
        // Kill-switch chip (112pt) + gap (8pt) widens the top-end cluster.
        XCTAssertEqual(visiblePlan.topEndBounds.width, 168, accuracy: 0.001)

        var cockpit = WorldCockpitState()
        XCTAssertFalse(WorldToolsMenu(cockpit: cockpit).visibleItems.contains(.mcpAgent))
        XCTAssertFalse(WorldToolsMenu(cockpit: cockpit).visibleItems.contains(.mcpKillSwitch))

        cockpit.mcpAgentAvailable = true
        XCTAssertTrue(WorldToolsMenu(cockpit: cockpit).visibleItems.contains(.mcpAgent))
        XCTAssertFalse(WorldToolsMenu(cockpit: cockpit).visibleItems.contains(.mcpKillSwitch))

        cockpit.mcpRunning = true
        XCTAssertTrue(WorldToolsMenu(cockpit: cockpit).visibleItems.contains(.mcpKillSwitch))
    }
}
