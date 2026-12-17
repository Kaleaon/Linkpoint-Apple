import Foundation
import XCTest
#if canImport(Network)
    import Network
#endif
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class LocalRegionServerTests: XCTestCase {
    // MARK: - Password hashing & HTTP framing limits

    func testHashPasswordMatchesSecondLifeFormatAndIsIdempotent() {
        let hashed = LocalRegion.hashPassword("12345678")
        XCTAssertTrue(hashed.hasPrefix("$1$"))
        XCTAssertEqual(hashed.count, 35)
        XCTAssertEqual(LocalRegion.hashPassword(hashed), hashed)
        // Truncation at 16 characters matches Second Life login hashing.
        XCTAssertEqual(
            LocalRegion.hashPassword("0123456789abcdefEXTRA"),
            LocalRegion.hashPassword("0123456789abcdef")
        )
    }

    func testHTTPParserEnforcesHeaderAndBodyCaps() {
        let oversizedHeader = Data(repeating: 0x41, count: LocalRegion.maxHeaderBytes + 1)
        XCTAssertThrowsError(try LocalRegionHTTPRequest.parse(from: oversizedHeader)) { error in
            XCTAssertEqual(error as? LocalRegionHTTPParseError, .headerTooLarge)
        }

        let oversizedBodyHeader = "POST /login HTTP/1.1\r\nHost: 127.0.0.1\r\nContent-Length: \(LocalRegion.maxBodyBytes + 1)\r\n\r\n"
        XCTAssertThrowsError(try LocalRegionHTTPRequest.parse(from: Data(oversizedBodyHeader.utf8))) { error in
            XCTAssertEqual(error as? LocalRegionHTTPParseError, .bodyTooLarge)
        }
    }

    func testXmlRpcRejectsXXEDoctypeAndEntityDeclarations() {
        let xxe = """
        <?xml version="1.0"?>
        <!DOCTYPE methodCall [<!ENTITY xxe SYSTEM "file:///etc/passwd">]>
        <methodCall><methodName>login_to_simulator</methodName></methodCall>
        """
        XCTAssertNil(LocalRegionXmlRpc.parseMethodCall(Data(xxe.utf8)))
    }

    // MARK: - HTTP routes (/get_grid_info, /login, /seed, /eq, /inv)

    func testHTTPStateRoutesMatchPinnedLocalRegionVectors() {
        let secret = "0123456789abcdef"
        let state = LocalRegionEngineState(
            advertisedHost: "127.0.0.1",
            httpPort: 19000,
            udpPort: 19001,
            shareable: false,
            inviteCode: nil,
            activeSecret: secret
        )

        // 1. /get_grid_info
        let gridInfoReq = LocalRegionHTTPRequest(method: "GET", path: "/get_grid_info", headers: [:], body: Data())
        guard case .respond(let gridInfoResp) = state.handleHTTP(gridInfoReq) else {
            return XCTFail("Expected immediate response for /get_grid_info")
        }
        XCTAssertEqual(gridInfoResp.statusCode, 200)
        XCTAssertEqual(String(decoding: gridInfoResp.body, as: UTF8.self), LocalRegion.gridInfoXML(host: "127.0.0.1"))

        // 2. /login with active secret
        let loginXML = makeLoginRequestXML(first: "Ada", last: "Resident", passwd: LocalRegion.hashPassword(secret))
        let loginReq = LocalRegionHTTPRequest(method: "POST", path: "/login", headers: [:], body: Data(loginXML.utf8))
        guard case .respond(let loginResp) = state.handleHTTP(loginReq) else {
            return XCTFail("Expected immediate response for /login")
        }
        XCTAssertEqual(loginResp.statusCode, 200)
        let loginBody = String(decoding: loginResp.body, as: UTF8.self)
        XCTAssertTrue(loginBody.contains("<name>login</name><value><string>true</string></value>"))
        XCTAssertTrue(loginBody.contains("004dd551-e2a9-3093-ae0d-64ad15d1b045"))
        XCTAssertTrue(loginBody.contains("7c9d82fa-7bbf-3927-bc89-884a72b22988"))
        XCTAssertTrue(loginBody.contains("<name>region_x</name><value><i4>256000</i4></value>"))
        XCTAssertTrue(loginBody.contains("<name>sim_port</name><value><i4>19001</i4></value>"))

        guard let token = extractSeedToken(from: loginBody) else {
            return XCTFail("Missing seed_capability token in login response")
        }

        // 3. /seed/<token>
        let seedReq = LocalRegionHTTPRequest(method: "POST", path: "/seed/\(token)", headers: [:], body: Data())
        guard case .respond(let seedResp) = state.handleHTTP(seedReq) else {
            return XCTFail("Expected immediate response for /seed")
        }
        XCTAssertEqual(seedResp.statusCode, 200)
        let seedBody = String(decoding: seedResp.body, as: UTF8.self)
        XCTAssertTrue(seedBody.contains("<key>EventQueueGet</key><string>http://127.0.0.1:19000/eq/\(token)</string>"))
        XCTAssertTrue(seedBody.contains("<key>FetchInventoryDescendents2</key><string>http://127.0.0.1:19000/inv/\(token)</string>"))

        // 4. /eq/<token>
        let eqReq = LocalRegionHTTPRequest(method: "POST", path: "/eq/\(token)", headers: [:], body: Data())
        guard case .longPollEventQueue(let delayMs, let eqResp) = state.handleHTTP(eqReq) else {
            return XCTFail("Expected long-poll action for /eq")
        }
        XCTAssertEqual(delayMs, LocalRegion.eventQueuePollMilliseconds)
        XCTAssertEqual(eqResp.statusCode, 200)
        XCTAssertTrue(String(decoding: eqResp.body, as: UTF8.self).contains("<key>events</key><array/>"))

        // 5. /inv/<token>
        let invReq = LocalRegionHTTPRequest(method: "POST", path: "/inv/\(token)", headers: [:], body: Data())
        guard case .respond(let invResp) = state.handleHTTP(invReq) else {
            return XCTFail("Expected immediate response for /inv")
        }
        XCTAssertEqual(invResp.statusCode, 200)
        let invBody = String(decoding: invResp.body, as: UTF8.self)
        XCTAssertTrue(invBody.contains("edb1aef9-23b4-3eca-895d-47af0157c028"))
        XCTAssertTrue(invBody.contains("856c2562-adfe-3383-9265-7bc12b09c703"))
        XCTAssertTrue(invBody.contains("3b98436c-32e5-3c72-aab2-8899ecd80854"))
    }

    func testLanModeRejectsWrongInviteCodeAndAcceptsInviteCodeOrActiveSecret() {
        let inviteCode = "04829173"
        let activeSecret = "fedcba9876543210"
        let state = LocalRegionEngineState(
            advertisedHost: "192.168.1.42",
            httpPort: 19000,
            udpPort: 19001,
            shareable: true,
            inviteCode: inviteCode,
            activeSecret: activeSecret
        )

        // Blank password rejected in LAN mode.
        let blankReq = LocalRegionHTTPRequest(
            method: "POST",
            path: "/login",
            headers: [:],
            body: Data(makeLoginRequestXML(first: "Guest", last: "Visitor", passwd: "").utf8)
        )
        if case .respond(let resp) = state.handleHTTP(blankReq) {
            let body = String(decoding: resp.body, as: UTF8.self)
            XCTAssertTrue(body.contains("<name>login</name><value><string>false</string></value>"))
            XCTAssertTrue(body.contains("<name>reason</name><value><string>key</string></value>"))
        } else {
            XCTFail("Expected login rejection response")
        }

        // Wrong invite code rejected in LAN mode.
        let wrongReq = LocalRegionHTTPRequest(
            method: "POST",
            path: "/login",
            headers: [:],
            body: Data(makeLoginRequestXML(first: "Guest", last: "Visitor", passwd: LocalRegion.hashPassword("99999999")).utf8)
        )
        if case .respond(let resp) = state.handleHTTP(wrongReq) {
            XCTAssertTrue(String(decoding: resp.body, as: UTF8.self).contains("<string>false</string>"))
        } else {
            XCTFail("Expected login rejection response")
        }

        // Valid hashed 8-digit invite code accepted.
        let validInviteReq = LocalRegionHTTPRequest(
            method: "POST",
            path: "/login",
            headers: [:],
            body: Data(makeLoginRequestXML(first: "Guest", last: "Visitor", passwd: LocalRegion.hashPassword(inviteCode)).utf8)
        )
        if case .respond(let resp) = state.handleHTTP(validInviteReq) {
            XCTAssertTrue(String(decoding: resp.body, as: UTF8.self).contains("<string>true</string>"))
        } else {
            XCTFail("Expected login success for valid invite code")
        }

        // Host auto-start active secret also accepted in LAN mode.
        let activeSecretReq = LocalRegionHTTPRequest(
            method: "POST",
            path: "/login",
            headers: [:],
            body: Data(makeLoginRequestXML(first: "Ada", last: "Resident", passwd: LocalRegion.hashPassword(activeSecret)).utf8)
        )
        if case .respond(let resp) = state.handleHTTP(activeSecretReq) {
            XCTAssertTrue(String(decoding: resp.body, as: UTF8.self).contains("<string>true</string>"))
        } else {
            XCTFail("Expected login success for active secret")
        }
    }

    // MARK: - UDP circuit, flat 24m LayerData terrain, starter prims, movement, chat, logout

    func testUDPCircuitHandshakeTerrainObjectsMovementChatAndLogout() {
        let secret = "0123456789abcdef"
        let state = LocalRegionEngineState(
            advertisedHost: "127.0.0.1",
            httpPort: 19000,
            udpPort: 19001,
            shareable: false,
            inviteCode: nil,
            activeSecret: secret
        )

        // Login to obtain circuitCode, sessionID, and agentID.
        let loginReq = LocalRegionHTTPRequest(
            method: "POST",
            path: "/login",
            headers: [:],
            body: Data(makeLoginRequestXML(first: "Ada", last: "Resident", passwd: LocalRegion.hashPassword(secret)).utf8)
        )
        guard case .respond(let loginResp) = state.handleHTTP(loginReq) else {
            return XCTFail("Login failed")
        }
        let loginBody = String(decoding: loginResp.body, as: UTF8.self)
        guard let circuitCode = extractXMLInt(named: "circuit_code", from: loginBody).map(UInt32.init),
              let sessionIDString = extractXMLString(named: "session_id", from: loginBody),
              let sessionID = UUID(uuidString: sessionIDString),
              let agentIDString = extractXMLString(named: "agent_id", from: loginBody),
              let agentID = UUID(uuidString: agentIDString) else {
            return XCTFail("Failed to parse login credentials")
        }

        // 1. UseCircuitCode (reliable) -> PacketAck
        let useCircuit = buildUseCircuitCode(circuitCode: circuitCode, sessionID: sessionID, agentID: agentID, sequence: 1)
        let useActions = state.handleUDPDatagram(useCircuit, from: "peer-1")
        XCTAssertEqual(useActions.count, 1)
        XCTAssertEqual(LocalRegionWireCodec.decodePacket(useActions[0].datagram)?.messageID, LocalRegionWireMessageID.packetAck)

        // 2. CompleteAgentMovement -> PacketAck + AgentMovementComplete + RegionHandshake + 16 LayerData (256 patches) + 4 prims + 1 avatar
        let complete = buildCompleteAgentMovement(agentID: agentID, sessionID: sessionID, circuitCode: circuitCode, sequence: 2)
        let initialActions = state.handleUDPDatagram(complete, from: "peer-1")
        let decodedPackets = initialActions.compactMap { LocalRegionWireCodec.decodePacket($0.datagram) }
        XCTAssertEqual(decodedPackets.filter { $0.messageID == LocalRegionWireMessageID.packetAck }.count, 1)
        XCTAssertEqual(decodedPackets.filter { $0.messageID == LocalRegionWireMessageID.agentMovementComplete }.count, 1)
        XCTAssertEqual(decodedPackets.filter { $0.messageID == LocalRegionWireMessageID.regionHandshake }.count, 1)
        let layerPackets = decodedPackets.filter { $0.messageID == LocalRegionWireMessageID.layerData }
        XCTAssertEqual(layerPackets.count, 16)
        let objectPackets = decodedPackets.filter { $0.messageID == LocalRegionWireMessageID.objectUpdate }
        XCTAssertEqual(objectPackets.count, LocalRegion.sceneObjects.count + 1)

        // Verify all 256 terrain patches decode to 24.0 m.
        var decodedPatches = Set<Int>()
        for packet in layerPackets {
            let patches = decodeFlatLayerDataPatches(body: packet.body)
            for patch in patches {
                XCTAssertEqual(patch.dcOffset, LocalRegion.terrainHeight, accuracy: 0.01)
                decodedPatches.insert(patch.px * 16 + patch.py)
            }
        }
        XCTAssertEqual(decodedPatches.count, 256)

        // 3. AgentUpdate movement (walk forward + run forward)
        let walkUpdate = buildAgentUpdate(agentID: agentID, sessionID: sessionID, controls: LocalRegion.controlForward, sequence: 3)
        let walkActions = state.handleUDPDatagram(walkUpdate, from: "peer-1")
        XCTAssertEqual(walkActions.count, 1)
        XCTAssertEqual(walkActions[0].recipient, .allPeers)
        if let pos = state.activePeerPosition(for: "peer-1") {
            XCTAssertEqual(pos.x, 128.35, accuracy: 0.001)
            XCTAssertEqual(pos.y, 128, accuracy: 0.001)
            XCTAssertEqual(pos.z, 25, accuracy: 0.001)
        } else {
            XCTFail("Missing peer position after walk")
        }

        // 4. ChatFromViewer -> ChatFromSimulator broadcast
        let chatPacket = buildChatFromViewer(agentID: agentID, sessionID: sessionID, message: "Hello local region!", chatType: 1, channel: 0, sequence: 4)
        let chatActions = state.handleUDPDatagram(chatPacket, from: "peer-1")
        let chatResponses = chatActions.compactMap { LocalRegionWireCodec.decodePacket($0.datagram) }
            .filter { $0.messageID == LocalRegionWireMessageID.chatFromSimulator }
        XCTAssertEqual(chatResponses.count, 1)
        XCTAssertTrue(String(decoding: chatResponses[0].body, as: UTF8.self).contains("Hello local region!"))

        // 5. LogoutRequest -> PacketAck + LogoutReply and peer removed
        let logoutPacket = buildLogoutRequest(agentID: agentID, sessionID: sessionID, sequence: 5)
        let logoutActions = state.handleUDPDatagram(logoutPacket, from: "peer-1")
        let logoutDecoded = logoutActions.compactMap { LocalRegionWireCodec.decodePacket($0.datagram) }
        XCTAssertTrue(logoutDecoded.contains { $0.messageID == LocalRegionWireMessageID.logoutReply })
        XCTAssertNil(state.activePeerPosition(for: "peer-1"))
    }

    // MARK: - Keychain -34018 ephemeral fallback & LocalRegionRuntime lifecycle

    func testInviteCodeFallsBackToStableEphemeralCodeOnKeychainEntitlementError() {
        let failingBackend = FailingKeychainBackend(status: -34018)
        let keychain = KeychainStore(backend: failingBackend, logError: { _ in })
        let fallbackBox = LocalRegionEphemeralInviteCodeBox()
        let settings = LocalRegionSettings(
            defaults: UserDefaults(suiteName: "LocalRegionServerTests.\(UUID().uuidString)") ?? .standard,
            keychain: keychain,
            ephemeralFallback: fallbackBox
        )

        let first = settings.inviteCode
        let second = settings.inviteCode
        XCTAssertEqual(first.count, 8)
        XCTAssertTrue(first.allSatisfy(\.isNumber))
        XCTAssertEqual(first, second)
    }

    @MainActor
    func testRuntimeLifecycleStartStopFailureAndPlatformBackgroundPolicy() async {
        let suiteName = "LocalRegionRuntimeTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName) ?? .standard
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let keychain = KeychainStore(backend: FailingKeychainBackend(status: -34018), logError: { _ in })
        let settings = LocalRegionSettings(
            defaults: defaults,
            keychain: keychain,
            ephemeralFallback: LocalRegionEphemeralInviteCodeBox()
        )

        let fakeTransport = FakeLocalRegionTransport()
        let iosRuntime = LocalRegionRuntime(
            settings: settings,
            transportFactory: { fakeTransport },
            lanAddressProvider: { "192.168.1.50" },
            stopsOnBackground: true
        )

        XCTAssertEqual(iosRuntime.status, .stopped)
        let hostingStatus = await iosRuntime.start(shareable: false)
        XCTAssertEqual(
            hostingStatus,
            .hosting(loginURL: "http://127.0.0.1:19000/login", shareable: false, inviteCode: nil)
        )
        XCTAssertNotNil(iosRuntime.activeSecret)
        XCTAssertEqual(fakeTransport.startCount, 1)

        // Switching to background on iOS stops hosting cleanly and clears activeSecret.
        iosRuntime.handleScenePhaseChanged(.background)
        XCTAssertEqual(iosRuntime.status, .stopped)
        XCTAssertNil(iosRuntime.activeSecret)
        XCTAssertEqual(fakeTransport.stopCount, 1)

        // LAN mode fails cleanly when no private LAN address is detected.
        let noLanRuntime = LocalRegionRuntime(
            settings: settings,
            transportFactory: { FakeLocalRegionTransport() },
            lanAddressProvider: { nil },
            stopsOnBackground: true
        )
        let failedLan = await noLanRuntime.start(shareable: true)
        if case .failed(let message) = failedLan {
            XCTAssertFalse(message.isEmpty)
        } else {
            XCTFail("Expected .failed status when no LAN IPv4 is available")
        }

        // Bind failure surfaces typed .failed(message:) and never enters .hosting.
        let failingTransport = FakeLocalRegionTransport(errorToThrow: LocalRegionServerError.bindFailed("Address already in use"))
        let bindFailRuntime = LocalRegionRuntime(
            settings: settings,
            transportFactory: { failingTransport },
            lanAddressProvider: { "192.168.1.50" },
            stopsOnBackground: true
        )
        let failedBind = await bindFailRuntime.start(shareable: false)
        XCTAssertEqual(failedBind, .failed(message: "Address already in use"))
        XCTAssertNil(bindFailRuntime.activeSecret)

        // macOS runtime keeps hosting active across background transitions.
        let macTransport = FakeLocalRegionTransport()
        let macRuntime = LocalRegionRuntime(
            settings: settings,
            transportFactory: { macTransport },
            lanAddressProvider: { "192.168.1.50" },
            stopsOnBackground: false
        )
        _ = await macRuntime.start(shareable: true)
        XCTAssertTrue(macRuntime.status.isHosting)
        macRuntime.handleScenePhaseChanged(.background)
        XCTAssertTrue(macRuntime.status.isHosting)
        macRuntime.stop()
        XCTAssertEqual(macRuntime.status, .stopped)
    }

    // MARK: - Live Network.framework loopback integration tests

    #if canImport(Network)
        func testLiveLoopbackHTTPAndUDPServerIntegration() async throws {
            let server = LocalRegionNetworkServer()
            let secret = LocalRegion.generateActiveSecret()
            let config = LocalRegionServerConfig(
                bindHost: "127.0.0.1",
                advertisedHost: "127.0.0.1",
                httpPort: 0,
                udpPort: 0,
                shareable: false,
                inviteCode: nil,
                activeSecret: secret,
                eventQueuePollMilliseconds: 40
            )
            let binding = try await server.start(config: config)
            defer { server.stop() }

            XCTAssertGreaterThan(binding.httpPort, 0)
            XCTAssertGreaterThan(binding.udpPort, 0)

            // 1. GET /get_grid_info
            let gridInfoURL = try XCTUnwrap(URL(string: "http://127.0.0.1:\(binding.httpPort)/get_grid_info"))
            let (gridInfoData, gridInfoResponse) = try await URLSession.shared.data(from: gridInfoURL)
            XCTAssertEqual((gridInfoResponse as? HTTPURLResponse)?.statusCode, 200)
            XCTAssertEqual(
                String(decoding: gridInfoData, as: UTF8.self),
                LocalRegion.gridInfoXML(host: "127.0.0.1", httpPort: binding.httpPort)
            )

            // 2. POST /login
            let loginURL = try XCTUnwrap(URL(string: LocalRegion.loginURL(host: "127.0.0.1", httpPort: binding.httpPort)))
            var loginRequest = URLRequest(url: loginURL)
            loginRequest.httpMethod = "POST"
            loginRequest.setValue("text/xml", forHTTPHeaderField: "Content-Type")
            loginRequest.httpBody = Data(makeLoginRequestXML(
                first: "Ada",
                last: "Resident",
                passwd: LocalRegion.hashPassword(secret)
            ).utf8)
            let (loginData, loginResponse) = try await URLSession.shared.data(for: loginRequest)
            XCTAssertEqual((loginResponse as? HTTPURLResponse)?.statusCode, 200)
            let loginBody = String(decoding: loginData, as: UTF8.self)
            XCTAssertTrue(loginBody.contains("004dd551-e2a9-3093-ae0d-64ad15d1b045"))
            let token = try XCTUnwrap(extractSeedToken(from: loginBody))
            let circuitCode = try XCTUnwrap(extractXMLInt(named: "circuit_code", from: loginBody).map(UInt32.init))
            let sessionID = try XCTUnwrap(extractXMLString(named: "session_id", from: loginBody).flatMap(UUID.init))
            let agentID = try XCTUnwrap(extractXMLString(named: "agent_id", from: loginBody).flatMap(UUID.init))

            // 3. POST /seed/<token>
            let seedURL = try XCTUnwrap(URL(string: "http://127.0.0.1:\(binding.httpPort)/seed/\(token)"))
            var seedRequest = URLRequest(url: seedURL)
            seedRequest.httpMethod = "POST"
            seedRequest.httpBody = Data("<llsd><array><string>EventQueueGet</string><string>FetchInventoryDescendents2</string></array></llsd>".utf8)
            let (seedData, seedResponse) = try await URLSession.shared.data(for: seedRequest)
            XCTAssertEqual((seedResponse as? HTTPURLResponse)?.statusCode, 200)
            let seedBody = String(decoding: seedData, as: UTF8.self)
            XCTAssertTrue(seedBody.contains("/eq/\(token)"))
            XCTAssertTrue(seedBody.contains("/inv/\(token)"))

            // 4. POST /eq/<token>
            let eqURL = try XCTUnwrap(URL(string: "http://127.0.0.1:\(binding.httpPort)/eq/\(token)"))
            var eqRequest = URLRequest(url: eqURL)
            eqRequest.httpMethod = "POST"
            let (eqData, eqResponse) = try await URLSession.shared.data(for: eqRequest)
            XCTAssertEqual((eqResponse as? HTTPURLResponse)?.statusCode, 200)
            XCTAssertTrue(String(decoding: eqData, as: UTF8.self).contains("<key>events</key><array/>"))

            // 5. POST /inv/<token>
            let invURL = try XCTUnwrap(URL(string: "http://127.0.0.1:\(binding.httpPort)/inv/\(token)"))
            var invRequest = URLRequest(url: invURL)
            invRequest.httpMethod = "POST"
            let (invData, invResponse) = try await URLSession.shared.data(for: invRequest)
            XCTAssertEqual((invResponse as? HTTPURLResponse)?.statusCode, 200)
            XCTAssertTrue(String(decoding: invData, as: UTF8.self).contains("Starter cube"))

            // 6. UDP UseCircuitCode + CompleteAgentMovement + LogoutRequest
            let udpPort = try XCTUnwrap(NWEndpoint.Port(rawValue: UInt16(binding.udpPort)))
            let client = NWConnection(host: .ipv4(.loopback), port: udpPort, using: .udp)
            let queue = DispatchQueue(label: "test.local-region.udp-client")
            defer { client.cancel() }

            try await waitForReady(client, queue: queue)
            try await sendUDP(
                buildUseCircuitCode(circuitCode: circuitCode, sessionID: sessionID, agentID: agentID, sequence: 1),
                on: client
            )
            let ackData = try await receiveUDP(on: client)
            XCTAssertEqual(LocalRegionWireCodec.decodePacket(ackData)?.messageID, LocalRegionWireMessageID.packetAck)

            try await sendUDP(
                buildCompleteAgentMovement(agentID: agentID, sessionID: sessionID, circuitCode: circuitCode, sequence: 2),
                on: client
            )
            var receivedMessageIDs: [UInt32] = []
            for _ in 0 ..< 6 {
                let datagram = try await receiveUDP(on: client)
                if let packet = LocalRegionWireCodec.decodePacket(datagram) {
                    receivedMessageIDs.append(packet.messageID)
                }
            }
            XCTAssertTrue(receivedMessageIDs.contains(LocalRegionWireMessageID.agentMovementComplete))
            XCTAssertTrue(receivedMessageIDs.contains(LocalRegionWireMessageID.regionHandshake))
        }

        private func waitForReady(_ connection: NWConnection, queue: DispatchQueue) async throws {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                var resumed = false
                connection.stateUpdateHandler = { state in
                    guard !resumed else { return }
                    switch state {
                    case .ready:
                        resumed = true
                        continuation.resume()
                    case .failed(let error):
                        resumed = true
                        continuation.resume(throwing: error)
                    default:
                        break
                    }
                }
                connection.start(queue: queue)
            }
        }

        private func sendUDP(_ data: Data, on connection: NWConnection) async throws {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                connection.send(content: data, completion: .contentProcessed { error in
                    if let error {
                        continuation.resume(throwing: error)
                    } else {
                        continuation.resume()
                    }
                })
            }
        }

        private func receiveUDP(on connection: NWConnection) async throws -> Data {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Data, Error>) in
                connection.receiveMessage { content, _, _, error in
                    if let error {
                        continuation.resume(throwing: error)
                    } else {
                        continuation.resume(returning: content ?? Data())
                    }
                }
            }
        }
    #endif

    // MARK: - Test helpers

    private func makeLoginRequestXML(first: String, last: String, passwd: String) -> String {
        """
        <?xml version="1.0"?>
        <methodCall>
          <methodName>login_to_simulator</methodName>
          <params><param><value><struct>
            <member><name>first</name><value><string>\(first)</string></value></member>
            <member><name>last</name><value><string>\(last)</string></value></member>
            <member><name>passwd</name><value><string>\(passwd)</string></value></member>
          </struct></value></param></params>
        </methodCall>
        """
    }

    private func extractSeedToken(from xml: String) -> String? {
        guard let seedURL = extractXMLString(named: "seed_capability", from: xml),
              let range = seedURL.range(of: "/seed/") else {
            return nil
        }
        return String(seedURL[range.upperBound...])
    }

    private func extractXMLString(named key: String, from xml: String) -> String? {
        let marker = "<name>\(key)</name><value><string>"
        guard let start = xml.range(of: marker)?.upperBound,
              let end = xml[start...].range(of: "</string>")?.lowerBound else {
            return nil
        }
        return String(xml[start ..< end])
    }

    private func extractXMLInt(named key: String, from xml: String) -> Int? {
        let marker = "<name>\(key)</name><value><i4>"
        guard let start = xml.range(of: marker)?.upperBound,
              let end = xml[start...].range(of: "</i4>")?.lowerBound else {
            return nil
        }
        return Int(xml[start ..< end])
    }

    private func buildUseCircuitCode(circuitCode: UInt32, sessionID: UUID, agentID: UUID, sequence: UInt32) -> Data {
        var body = Data()
        appendUInt32LE(circuitCode, to: &body)
        appendUUID(sessionID, to: &body)
        appendUUID(agentID, to: &body)
        return LocalRegionWireCodec.encodePacket(
            messageID: LocalRegionWireMessageID.useCircuitCode,
            body: body,
            sequence: sequence,
            reliable: true
        )
    }

    private func buildCompleteAgentMovement(agentID: UUID, sessionID: UUID, circuitCode: UInt32, sequence: UInt32) -> Data {
        var body = Data()
        appendUUID(agentID, to: &body)
        appendUUID(sessionID, to: &body)
        appendUInt32LE(circuitCode, to: &body)
        return LocalRegionWireCodec.encodePacket(
            messageID: LocalRegionWireMessageID.completeAgentMovement,
            body: body,
            sequence: sequence,
            reliable: true
        )
    }

    private func buildAgentUpdate(agentID: UUID, sessionID: UUID, controls: UInt32, sequence: UInt32) -> Data {
        var body = Data()
        appendUUID(agentID, to: &body)
        appendUUID(sessionID, to: &body)
        body.append(Data(repeating: 0, count: 85))
        appendUInt32LE(controls, to: &body)
        body.append(0)
        return LocalRegionWireCodec.encodePacket(
            messageID: LocalRegionWireMessageID.agentUpdate,
            body: body,
            sequence: sequence,
            reliable: false
        )
    }

    private func buildChatFromViewer(agentID: UUID, sessionID: UUID, message: String, chatType: UInt8, channel: Int32, sequence: UInt32) -> Data {
        var body = Data()
        appendUUID(agentID, to: &body)
        appendUUID(sessionID, to: &body)
        var msgBytes = Array(message.utf8)
        msgBytes.append(0)
        body.append(UInt8(msgBytes.count & 0xFF))
        body.append(UInt8((msgBytes.count >> 8) & 0xFF))
        body.append(contentsOf: msgBytes)
        body.append(chatType)
        appendUInt32LE(UInt32(bitPattern: channel), to: &body)
        return LocalRegionWireCodec.encodePacket(
            messageID: LocalRegionWireMessageID.chatFromViewer,
            body: body,
            sequence: sequence,
            reliable: true
        )
    }

    private func buildLogoutRequest(agentID: UUID, sessionID: UUID, sequence: UInt32) -> Data {
        var body = Data()
        appendUUID(agentID, to: &body)
        appendUUID(sessionID, to: &body)
        return LocalRegionWireCodec.encodePacket(
            messageID: LocalRegionWireMessageID.logoutRequest,
            body: body,
            sequence: sequence,
            reliable: true
        )
    }

    private func appendUInt32LE(_ value: UInt32, to data: inout Data) {
        data.append(UInt8(value & 0xFF))
        data.append(UInt8((value >> 8) & 0xFF))
        data.append(UInt8((value >> 16) & 0xFF))
        data.append(UInt8((value >> 24) & 0xFF))
    }

    private func appendUUID(_ uuid: UUID, to data: inout Data) {
        let u = uuid.uuid
        data.append(contentsOf: [
            u.0, u.1, u.2, u.3, u.4, u.5, u.6, u.7,
            u.8, u.9, u.10, u.11, u.12, u.13, u.14, u.15,
        ])
    }

    private struct DecodedTerrainPatch {
        let px: Int
        let py: Int
        let dcOffset: Float
    }

    private func decodeFlatLayerDataPatches(body: Data) -> [DecodedTerrainPatch] {
        let bytes = Array(body)
        guard bytes.count >= 7, bytes[0] == 0x4C else { return [] }
        let payloadLen = Int(bytes[1]) | (Int(bytes[2]) << 8)
        guard bytes.count >= 3 + payloadLen, payloadLen >= 4 else { return [] }
        let payload = Array(bytes[3 ..< (3 + payloadLen)])
        // Header: stride=264 (0x08, 0x01), patchSize=16 (0x10), type='L' (0x4C).
        guard payload[0] == 0x08, payload[1] == 0x01, payload[2] == 0x10, payload[3] == 0x4C else {
            return []
        }

        var bitOffset = 32
        func readBits(_ count: Int) -> UInt32? {
            guard bitOffset + count <= payload.count * 8 else { return nil }
            var value: UInt32 = 0
            for _ in 0 ..< count {
                let byte = payload[bitOffset / 8]
                let bit = (byte >> (7 - (bitOffset % 8))) & 1
                value = (value << 1) | UInt32(bit)
                bitOffset += 1
            }
            return value
        }

        var result: [DecodedTerrainPatch] = []
        while let quantWbits = readBits(8) {
            if quantWbits == 97 { break }
            guard let b0 = readBits(8),
                  let b1 = readBits(8),
                  let b2 = readBits(8),
                  let b3 = readBits(8),
                  readBits(16) != nil,
                  let patchIDs = readBits(10),
                  let eob = readBits(2),
                  eob == 0b10 else {
                break
            }
            let bits = b0 | (b1 << 8) | (b2 << 16) | (b3 << 24)
            let dc = Float(bitPattern: bits)
            let px = Int((patchIDs >> 5) & 0x1F)
            let py = Int(patchIDs & 0x1F)
            result.append(DecodedTerrainPatch(px: px, py: py, dcOffset: dc))
        }
        return result
    }
}

private final class FailingKeychainBackend: KeychainBackend {
    let status: OSStatus

    init(status: OSStatus) {
        self.status = status
    }

    func copyMatching(_ query: CFDictionary, _ result: UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus {
        status
    }

    func add(_ attributes: CFDictionary, _ result: UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus {
        status
    }

    func update(_ query: CFDictionary, _ attributesToUpdate: CFDictionary) -> OSStatus {
        status
    }

    func delete(_ query: CFDictionary) -> OSStatus {
        status
    }
}

private final class FakeLocalRegionTransport: LocalRegionServerTransport {
    private(set) var startCount = 0
    private(set) var stopCount = 0
    private let errorToThrow: Error?

    init(errorToThrow: Error? = nil) {
        self.errorToThrow = errorToThrow
    }

    func start(config: LocalRegionServerConfig) async throws -> LocalRegionServerBinding {
        startCount += 1
        if let errorToThrow {
            throw errorToThrow
        }
        return LocalRegionServerBinding(
            advertisedHost: config.advertisedHost,
            httpPort: config.httpPort == 0 ? 19000 : config.httpPort,
            udpPort: config.udpPort == 0 ? 19001 : config.udpPort
        )
    }

    func stop() {
        stopCount += 1
    }
}
