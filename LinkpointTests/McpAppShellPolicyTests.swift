// McpAppShellPolicyTests.swift — Mirror cycle 446 (iOS, STAGED, s896)
// XCTest pins for sub-chunk B. No live sockets. Lands after cycle 445
// (McpRelayCorePolicy types). Apple proof pending (no Xcode).

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class McpAppShellPolicyTests: XCTestCase {
    func testRelayStateDefaultsAndConstants() {
        XCTAssertEqual(McpRelayConnectionState(),
                       McpRelayConnectionState(active: false, connected: false,
                                               relayUrl: "", statusText: "Off"))
        XCTAssertEqual(McpRelayClientPolicy.workerThreadCount, 4)
        XCTAssertEqual(McpRelayClientPolicy.connectTimeoutSeconds, 15)
        XCTAssertEqual(McpRelayClientPolicy.readTimeoutMillis, 0)
        XCTAssertEqual(McpRelayClientPolicy.pingIntervalSeconds, 25)
        XCTAssertEqual(McpRelayClientPolicy.helloFrame(),
                       "{\"type\":\"linkpoint_ready\",\"protocolVersion\":\"2025-03-26\"}")
        XCTAssertEqual(McpRelayClientPolicy.authorizationValue(bearerToken: "tok"),
                       "Bearer tok")
    }

    func testRelayStartValidationGate() {
        let invalid = McpRelayClientPolicy.start(
            rawRelayUrl: "ws://relay.example.com/mcp"
        )
        if case .invalid(let state, let reason) = invalid {
            XCTAssertFalse(state.active)
            XCTAssertEqual(state.relayUrl, "ws://relay.example.com/mcp")
            XCTAssertEqual(state.statusText, reason)
        } else {
            XCTFail("cleartext relay must be invalid")
        }
        XCTAssertEqual(
            McpRelayClientPolicy.start(rawRelayUrl: "wss://relay.example.com/ws"),
            .dial(validatedUrl: "wss://relay.example.com/ws")
        )
    }

    func testRelayLifecycleStates() {
        XCTAssertNil(McpRelayClientPolicy.dialState(closed: true,
                                                    validatedUrl: "wss://r"))
        XCTAssertEqual(
            McpRelayClientPolicy.dialState(closed: false, validatedUrl: "wss://r")?.statusText,
            "Connecting to internet relay…"
        )
        XCTAssertEqual(
            McpRelayClientPolicy.onOpen(closed: true, validatedUrl: "wss://r"),
            .closeImmediately(code: 1000, reason: "Service stopped")
        )
        XCTAssertEqual(McpRelayClientPolicy.closingReconnectStatus(closed: false, code: 1001),
                       "Relay closed (1001)")
        XCTAssertNil(McpRelayClientPolicy.closingReconnectStatus(closed: true, code: 1001))
        XCTAssertEqual(
            McpRelayClientPolicy.failureReconnectStatus(closed: false, httpCode: 401,
                                                        errorTypeName: "X"),
            "Reconnecting (HTTP 401)…"
        )
        XCTAssertEqual(
            McpRelayClientPolicy.failureReconnectStatus(closed: false, httpCode: nil,
                                                        errorTypeName: nil),
            "Reconnecting (Network error)…"
        )
        XCTAssertEqual(McpRelayClientPolicy.disconnectedState(validatedUrl: "").statusText,
                       "Disconnected")
    }

    func testReconnectBackoff() {
        XCTAssertEqual((1 ... 6).map {
            McpRelayClientPolicy.reconnectDelaySeconds(attemptAfterIncrement: $0)
        }, [2, 2, 4, 8, 16, 16])
        XCTAssertEqual(
            McpRelayClientPolicy.reconnectState(status: "Relay closed (1001)",
                                                attemptAfterIncrement: 3,
                                                validatedUrl: "wss://r").statusText,
            "Relay closed (1001) · retry in 4s"
        )
    }

    func testTestRunnerSuitesAndReport() {
        XCTAssertEqual(McpAppTestRunnerPolicy.suiteKey("  "), "all")
        XCTAssertEqual(McpAppTestRunnerPolicy.cases(suite: "all",
                                                    includeNetworkProbe: false).count, 12)
        XCTAssertEqual(McpAppTestRunnerPolicy.cases(suite: "all",
                                                    includeNetworkProbe: true).count, 13)
        XCTAssertEqual(McpAppTestRunnerPolicy.cases(suite: "shaders",
                                                    includeNetworkProbe: false).count, 3)
        XCTAssertTrue(McpAppTestRunnerPolicy.cases(suite: "bogus",
                                                   includeNetworkProbe: false).isEmpty)
        let report = McpTestSuiteReport(suite: "all", results: [
            McpTestCaseResult(suite: "security", name: "a", status: .pass,
                              durationMs: -5, details: ""),
            McpTestCaseResult(suite: "session", name: "b", status: .skip,
                              durationMs: 1, details: ""),
        ], durationMs: 10)
        XCTAssertEqual(report.passedCount, 1)
        XCTAssertEqual(report.skippedCount, 1)
        XCTAssertTrue(report.allPassed)
        XCTAssertEqual(report.results[0].durationMs, 0)
    }

    func testTestRunnerVerdicts() {
        XCTAssertEqual(McpAppTestRunnerPolicy.bearerTokenVerdict(length: 22).0, .pass)
        XCTAssertEqual(McpAppTestRunnerPolicy.bearerTokenVerdict(length: 21).0, .fail)
        XCTAssertEqual(McpAppTestRunnerPolicy.urlGuardVerdict().0, .pass)
        XCTAssertEqual(McpAppTestRunnerPolicy.renderStatsVerdict(
            connected: false, drawn: 9, objectsInRegion: 1
        ), .skip)
        XCTAssertEqual(McpAppTestRunnerPolicy.renderStatsVerdict(
            connected: true, drawn: 6, objectsInRegion: 5
        ), .fail)
        XCTAssertEqual(McpAppTestRunnerPolicy.sessionVerdict(
            connected: true, hasRegion: true, x: 0, y: 256
        ), .pass)
        XCTAssertEqual(McpAppTestRunnerPolicy.gridProbeStatus(
            indicator: "", description: ""
        ), "ok")
    }

    func testNavigateApp() {
        let implied = McpSessionBridgePolicy.navigate(
            tab: nil, moreScreen: " settings ", worldTool: nil,
            zenMode: nil, startupOverlay: nil
        )
        XCTAssertNil(implied.error)
        XCTAssertEqual(implied.tab, "MORE")
        XCTAssertEqual(implied.moreScreen, "SETTINGS")
        let cleared = McpSessionBridgePolicy.navigate(
            tab: "chat", moreScreen: "none", worldTool: nil,
            zenMode: nil, startupOverlay: nil
        )
        XCTAssertTrue(cleared.clearMoreScreen)
        XCTAssertNil(cleared.moreScreen)
        XCTAssertEqual(
            McpSessionBridgePolicy.navigate(tab: "home", moreScreen: nil,
                                            worldTool: nil, zenMode: nil,
                                            startupOverlay: nil).error,
            "Unknown tab 'HOME'. Use one of: CHAT, PEOPLE, RADAR, MAP, WORLD, MORE"
        )
    }

    func testMovementMapping() {
        let up = McpSessionBridgePolicy.movement(action: "ascend",
                                                 flyRequested: false)
        XCTAssertEqual(up.up, 1)
        XCTAssertTrue(up.fly)
        let left = McpSessionBridgePolicy.movement(action: "strafe_left",
                                                   flyRequested: false)
        XCTAssertEqual(left.strafe, 1)
        let stop = McpSessionBridgePolicy.movement(action: "stop",
                                                   flyRequested: true)
        XCTAssertTrue(stop.isStop)
        XCTAssertFalse(stop.fly)
        XCTAssertNotNil(McpSessionBridgePolicy.movement(
            action: "jump", flyRequested: false
        ).error)
        XCTAssertEqual(McpSessionBridgePolicy.clampDurationMs(9999), 3000)
        XCTAssertEqual(McpSessionBridgePolicy.clampDrawDistance(900), 512)
    }

    func testSettingsAndCapturePins() {
        XCTAssertEqual(McpSessionBridgePolicy.renderBackendAlias("pbr"), "FILAMENT")
        XCTAssertEqual(McpSessionBridgePolicy.renderBackendAlias("lumiya"), "OPENGL_ES")
        XCTAssertNil(McpSessionBridgePolicy.renderBackendAlias("metal"))
        XCTAssertEqual(McpSessionBridgePolicy.captureMime(hasImage: false,
                                                          snapshotMime: "image/png"),
                       nil)
        XCTAssertEqual(McpSessionBridgePolicy.captureMime(hasImage: true,
                                                          snapshotMime: nil),
                       "image/jpeg")
        XCTAssertEqual(McpSessionBridgePolicy.rezPrimShapes.count, 5)
        XCTAssertTrue(McpSessionBridgePolicy.homeTeleportBlocked(
            canLandmark: false, canLocation: false
        ))
        XCTAssertFalse(McpSessionBridgePolicy.homeTeleportBlocked(
            canLandmark: true, canLocation: false
        ))
        XCTAssertEqual(McpSessionBridgePolicy.cappedSocialMessage(
            String(repeating: "x", count: 2000)
        ).count, 1024)
    }

    func testAssertAppState() {
        let failures = McpSessionBridgePolicy.assertFailures(
            expectedConnectionState: "connected",
            actualConnectionState: "DISCONNECTED",
            expectedTab: "chat", actualTab: "CHAT",
            expectedMoreScreen: nil, actualMoreScreen: "NONE",
            expectedRegionContains: "ahern", actualRegion: "Ahern",
            expectedRenderBackend: "filament", backendKey: "filament",
            backendShortLabel: "Filament", backendName: "FILAMENT",
            requireZeroShaderErrors: true, failedShaderNames: ["sky"],
            requireNoActiveRecoveryError: false, recoveryError: nil
        )
        XCTAssertEqual(failures.count, 2)
        XCTAssertEqual(failures[0],
                       "Expected connectionState=connected but was DISCONNECTED")
    }

    func testBridgeServiceResidual() {
        XCTAssertEqual(McpBridgeServicePolicy.resolveScope(
            scopeExtra: "INTERNET_RELAY", hasLanExtra: true,
            lanExtra: true, persisted: .lan
        ), .internetRelay)
        XCTAssertEqual(McpBridgeServicePolicy.resolveScope(
            scopeExtra: "BOGUS", hasLanExtra: true,
            lanExtra: false, persisted: .lan
        ), .loopback)
        XCTAssertEqual(McpBridgeServicePolicy.resolveScope(
            scopeExtra: nil, hasLanExtra: false,
            lanExtra: false, persisted: .remotePublic
        ), .remotePublic)
        XCTAssertEqual(McpBridgeServicePolicy.advertisedAndBind(
            scope: .internetRelay, lanAddress: "192.168.1.5"
        ).bind, "127.0.0.1")
        XCTAssertEqual(McpBridgeServicePolicy.advertisedAndBind(
            scope: .lan, lanAddress: "192.168.1.5"
        ).bind, "192.168.1.5")
        XCTAssertEqual(McpBridgeServicePolicy.modeLabel(
            scope: .internetRelay, endpointUrl: "u", activeRelayUrl: nil
        ),
        "Internet WSS Relay · Connecting")
        XCTAssertEqual(McpBridgeServicePolicy.relayOffState(scope: .lan).statusText,
                       "Off (Private Wi-Fi / LAN)")
        XCTAssertEqual(McpRuntimeStatus.running(endpointUrl: "u",
                                                lanEnabled: true, port: 8765),
                       .running(endpointUrl: "u", lanEnabled: true, port: 8765,
                                scope: .lan, localLoopbackUrl: "u",
                                publicEndpointUrl: nil, relayUrl: nil))
    }

    func testViewerHostPolicy() {
        XCTAssertEqual(McpViewerHostPolicy.lanShimScope(lan: true), .lan)
        XCTAssertEqual(McpViewerHostPolicy.lanShimScope(lan: false), .loopback)
        XCTAssertEqual(McpViewerHostPolicy.clampPort(80), 1024)
        XCTAssertEqual(McpViewerHostPolicy.clampPort(99999), 65535)
        let request = McpViewerHostPolicy.navigationRequest(
            tab: " more ", moreScreen: "SETTINGS", clearMoreScreen: true,
            worldTool: " ", zenMode: false, startupOverlay: nil
        )
        XCTAssertEqual(request.tab, "MORE")
        XCTAssertNil(request.moreScreen)
        XCTAssertTrue(request.clearMoreScreen)
        XCTAssertNil(request.worldTool)
        XCTAssertTrue(McpViewerHostPolicy.shouldConsume(pendingStamp: 7,
                                                        requestStamp: 7))
        XCTAssertFalse(McpViewerHostPolicy.shouldConsume(pendingStamp: nil,
                                                         requestStamp: 7))
        XCTAssertFalse(McpViewerHostPolicy.shouldMergeTeleportHistory(
            incomingCount: 0
        ))
    }

    func testMcpRelayStatusTypedAndLocalized() {
        // Typed constructors keep the historical English
        // statusText seam byte-identical.
        let dial = McpRelayClientPolicy.dialState(
            closed: false, validatedUrl: "wss://relay.example"
        )
        XCTAssertEqual(dial?.status, .connecting)
        XCTAssertEqual(
            dial?.statusText, "Connecting to internet relay\u{2026}"
        )
        let closed = McpRelayClientPolicy.closedRetryState(
            code: 1006, attemptAfterIncrement: 3,
            validatedUrl: "wss://relay.example"
        )
        XCTAssertEqual(
            closed.status, .closedRetry(code: 1006, delaySec: 4)
        )
        XCTAssertEqual(
            closed.statusText,
            "Relay closed (1006) \u{00B7} retry in 4s"
        )
        let retry = McpRelayClientPolicy.reconnectingRetryState(
            detail: "HTTP 503", attemptAfterIncrement: 1,
            validatedUrl: "wss://relay.example"
        )
        XCTAssertEqual(
            retry.statusText,
            "Reconnecting (HTTP 503)\u{2026} \u{00B7} retry in 2s"
        )
        XCTAssertEqual(
            McpRelayClientPolicy.failureReconnectDetail(
                closed: true, httpCode: 503, errorTypeName: nil
            ),
            nil
        )
        XCTAssertEqual(
            McpRelayClientPolicy.failureReconnectDetail(
                closed: false, httpCode: nil, errorTypeName: nil
            ),
            "Network error"
        )
        // Localized rendering + per-field degradation.
        let german: [String: String] = [
            L10n.Shell.Mcp.relayStatusClosedRetry.rawValue:
                "Relay geschlossen (%1$lld) \u{00B7} "
                + "erneut in %2$llds",
            L10n.Shell.Mcp.relayStatusReconnectingRetry.rawValue:
                "Verbindet erneut (%1$@)\u{2026} \u{00B7} "
                + "erneut in %2$llds",
            L10n.Shell.Mcp.relayStatusConnected.rawValue:
                "Verbunden",
        ]
        let labels = McpRelayStatusLabels.resolve {
            german[$0.rawValue] ?? $0.rawValue
        }
        XCTAssertEqual(
            labels.text(for: .closedRetry(code: 1006, delaySec: 4)),
            "Relay geschlossen (1006) \u{00B7} erneut in 4s"
        )
        XCTAssertEqual(
            labels.text(
                for: .reconnectingRetry(
                    detail: "%2$lld", delaySec: 2
                )
            ),
            "Verbindet erneut (%2$lld)\u{2026} \u{00B7} "
                + "erneut in 2s"
        )
        XCTAssertEqual(labels.text(for: .connected), "Verbunden")
        XCTAssertEqual(labels.text(for: .off), "Off")
        XCTAssertEqual(
            labels.text(for: .detail("Off (LAN)")), "Off (LAN)"
        )
        let degraded = McpRelayStatusLabels.resolve { key in
            key == L10n.Shell.Mcp.relayStatusClosedRetry
                ? "Closed" : key.rawValue
        }
        XCTAssertEqual(degraded, .english)
    }

    func testMcpUrlValidationTypedAndLocalized() {
        // Typed kind keeps the historical English reason
        // seam byte-identical, through relay start status.
        let outcome = McpRelayClientPolicy.start(
            rawRelayUrl: "ws://relay.example.com/mcp"
        )
        guard case .invalid(let state, let throwReason) = outcome
        else {
            XCTFail("expected invalid start outcome")
            return
        }
        XCTAssertEqual(state.status, .validation(.relayPlainWs))
        XCTAssertEqual(
            state.statusText,
            "Plain ws:// is allowed only on loopback; "
                + "use encrypted wss:// for internet relays."
        )
        XCTAssertEqual(throwReason, state.statusText)
        XCTAssertEqual(
            McpRelayProtocol.validatePublicEndpointUrl(""),
            .invalid(
                reason: "Enter your public https:// tunnel or "
                    + "reverse-proxy URL (ending with /mcp or domain).",
                kind: .publicEmpty
            )
        )
        // Localized rendering + per-field degradation.
        let german: [String: String] = [
            L10n.Shell.Mcp.relayValidationRelayPlainWs.rawValue:
                "Klares ws:// nur auf Loopback.",
            L10n.Shell.Mcp.relayValidationPublicEmpty.rawValue:
                "Oeffentliche https:// URL eingeben.",
        ]
        let labels = McpUrlValidationLabels.resolve {
            german[$0.rawValue] ?? $0.rawValue
        }
        XCTAssertEqual(
            labels.text(for: .relayPlainWs),
            "Klares ws:// nur auf Loopback."
        )
        XCTAssertEqual(
            labels.text(for: .publicEmpty),
            "Oeffentliche https:// URL eingeben."
        )
        XCTAssertEqual(
            labels.text(for: .relayEmpty),
            "Enter a wss:// WebSocket relay URL."
        )
        let statusLabels = McpRelayStatusLabels.resolve {
            german[$0.rawValue] ?? $0.rawValue
        }
        XCTAssertEqual(
            statusLabels.text(for: .validation(.relayPlainWs)),
            "Klares ws:// nur auf Loopback."
        )
        let degraded = McpUrlValidationLabels.resolve { $0.rawValue }
        XCTAssertEqual(degraded, .english)
    }
}
