import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif
#if canImport(Network)
    import Network
#endif
#if canImport(Security)
    import Security
#endif

final class LocalRegionEngineTests: XCTestCase {
    // MARK: - HTTP Routes & XML-RPC Login

    func testGetGridInfoReturnsExpectedXML() {
        let core = makeEngineCore(shareable: false, activeSecret: "secret-abc")
        let req = LocalRegionProtocol.HttpRequest(
            method: "GET",
            path: "/get_grid_info",
            headers: [:],
            body: Data()
        )
        let action = core.handleHttpRequest(req)
        XCTAssertEqual(action.status, 200)
        XCTAssertEqual(action.delayMilliseconds, 0)
        let xml = String(decoding: action.body, as: UTF8.self)
        XCTAssertEqual(xml, LocalRegion.gridInfoXML(host: "127.0.0.1", httpPort: 19000))
    }

    func testXmlRpcLoginMatchesPinnedVectorsAndIssuesCapabilities() {
        let core = makeEngineCore(shareable: false, activeSecret: "local-active-secret")
        let loginBody = makeXmlRpcLoginRequest(
            first: "Ada",
            last: "Resident",
            passwd: LocalRegionProtocol.hashPassword("local-active-secret")
        )
        let action = core.handleHttpRequest(.init(
            method: "POST",
            path: "/login",
            headers: ["content-type": "text/xml"],
            body: Data(loginBody.utf8)
        ))
        XCTAssertEqual(action.status, 200)
        let xml = String(decoding: action.body, as: UTF8.self)
        XCTAssertTrue(xml.contains("<name>login</name><value><string>true</string></value>"))
        XCTAssertTrue(xml.contains("<name>agent_id</name><value><string>004dd551-e2a9-3093-ae0d-64ad15d1b045</string></value>"))
        XCTAssertTrue(xml.contains("<name>folder_id</name><value><string>7c9d82fa-7bbf-3927-bc89-884a72b22988</string></value>"))
        XCTAssertTrue(xml.contains("<name>region_x</name><value><int>256000</int></value>"))
        XCTAssertTrue(xml.contains("<name>region_y</name><value><int>256000</int></value>"))
        XCTAssertTrue(xml.contains("<name>sim_ip</name><value><string>127.0.0.1</string></value>"))
        XCTAssertTrue(xml.contains("<name>sim_port</name><value><int>19001</int></value>"))

        guard let seedURL = extractXmlRpcStringValue(xml, named: "seed_capability"),
              let token = seedURL.split(separator: "/").last.map(String.init) else {
            XCTFail("Expected seed_capability URL in login response")
            return
        }

        // /seed/<token>
        let seedAction = core.handleHttpRequest(.init(method: "POST", path: "/seed/\(token)", headers: [:], body: Data()))
        XCTAssertEqual(seedAction.status, 200)
        let seedXML = String(decoding: seedAction.body, as: UTF8.self)
        XCTAssertTrue(seedXML.contains("<key>EventQueueGet</key><string>http://127.0.0.1:19000/eq/\(token)</string>"))
        XCTAssertTrue(seedXML.contains("<key>FetchInventoryDescendents2</key><string>http://127.0.0.1:19000/inv/\(token)</string>"))

        // /eq/<token>
        let eqAction = core.handleHttpRequest(.init(method: "POST", path: "/eq/\(token)", headers: [:], body: Data()))
        XCTAssertEqual(eqAction.status, 200)
        XCTAssertEqual(eqAction.delayMilliseconds, LocalRegion.eventQueuePollMilliseconds)
        let eqXML = String(decoding: eqAction.body, as: UTF8.self)
        XCTAssertTrue(eqXML.contains("<key>events</key><array></array>"))

        // /inv/<token>
        let objectsFolderID = LocalRegion.childFolderID(
            root: LocalRegion.inventoryRootID(first: "Ada", last: "Resident"),
            name: "Objects"
        )
        let invRequest = "<llsd><map><key>folders</key><array><map><key>folder_id</key><uuid>\(objectsFolderID.uuidString.lowercased())</uuid></map></array></map></llsd>"
        let invAction = core.handleHttpRequest(.init(
            method: "POST",
            path: "/inv/\(token)",
            headers: [:],
            body: Data(invRequest.utf8)
        ))
        XCTAssertEqual(invAction.status, 200)
        let invXML = String(decoding: invAction.body, as: UTF8.self)
        XCTAssertTrue(invXML.contains("<string>Starter cube</string>"))
        XCTAssertTrue(invXML.contains("edb1aef9-23b4-3eca-895d-47af0157c028"))

        // Unknown capability tokens return 404
        XCTAssertEqual(core.handleHttpRequest(.init(method: "POST", path: "/seed/bad", headers: [:], body: Data())).status, 404)
        XCTAssertEqual(core.handleHttpRequest(.init(method: "POST", path: "/eq/bad", headers: [:], body: Data())).status, 404)
        XCTAssertEqual(core.handleHttpRequest(.init(method: "POST", path: "/inv/bad", headers: [:], body: Data())).status, 404)
    }

    func testInviteCodeAuthInLanModeAndRejectionInDeviceOnlyMode() {
        let lanCore = makeEngineCore(shareable: true, activeSecret: "active-secret", inviteCode: "01234567")
        let validInviteLogin = makeXmlRpcLoginRequest(
            first: "Guest",
            last: "Visitor",
            passwd: LocalRegionProtocol.hashPassword("01234567")
        )
        let lanOK = lanCore.handleHttpRequest(.init(method: "POST", path: "/login", headers: [:], body: Data(validInviteLogin.utf8)))
        XCTAssertTrue(String(decoding: lanOK.body, as: UTF8.self).contains("<name>login</name><value><string>true</string></value>"))

        let badInviteLogin = makeXmlRpcLoginRequest(
            first: "Guest",
            last: "Visitor",
            passwd: LocalRegionProtocol.hashPassword("99999999")
        )
        let lanReject = lanCore.handleHttpRequest(.init(method: "POST", path: "/login", headers: [:], body: Data(badInviteLogin.utf8)))
        let rejectXML = String(decoding: lanReject.body, as: UTF8.self)
        XCTAssertTrue(rejectXML.contains("<name>login</name><value><string>false</string></value>"))
        XCTAssertTrue(rejectXML.contains("<name>reason</name><value><string>key</string></value>"))

        // Device-only mode must NOT accept the LAN invite code
        let deviceCore = makeEngineCore(shareable: false, activeSecret: "active-secret", inviteCode: "01234567")
        let deviceReject = deviceCore.handleHttpRequest(.init(method: "POST", path: "/login", headers: [:], body: Data(validInviteLogin.utf8)))
        XCTAssertTrue(String(decoding: deviceReject.body, as: UTF8.self).contains("<name>login</name><value><string>false</string></value>"))
    }

    func testHttpParserEnforcesHeaderAndBodyCaps() {
        let oversizedHeader = Data(repeating: 0x41, count: LocalRegion.maxHeaderBytes + 1)
        XCTAssertEqual(LocalRegionProtocol.parseHttpRequest(oversizedHeader), .tooLargeHeader)

        let oversizedBodyHeader = "POST /login HTTP/1.1\r\nContent-Length: \(LocalRegion.maxBodyBytes + 1)\r\n\r\n"
        XCTAssertEqual(LocalRegionProtocol.parseHttpRequest(Data(oversizedBodyHeader.utf8)), .tooLargeBody)

        let xxePayload = "<!DOCTYPE foo [<!ENTITY xxe SYSTEM \"file:///etc/passwd\">]><methodCall><methodName>login_to_simulator</methodName></methodCall>"
        XCTAssertNil(LocalRegionProtocol.parseXmlRpcMethodCall(xxePayload))
    }

    // MARK: - UDP Circuit Handshake, Terrain, Movement & Chat

    func testUdpCircuitHandshakeTerrainMovementChatAndLogout() {
        let core = makeEngineCore(shareable: false, activeSecret: "udp-secret")
        let loginBody = makeXmlRpcLoginRequest(
            first: "Ada",
            last: "Resident",
            passwd: LocalRegionProtocol.hashPassword("udp-secret")
        )
        let loginAction = core.handleHttpRequest(.init(method: "POST", path: "/login", headers: [:], body: Data(loginBody.utf8)))
        let loginXML = String(decoding: loginAction.body, as: UTF8.self)

        guard let agentStr = extractXmlRpcStringValue(loginXML, named: "agent_id"),
              let sessionStr = extractXmlRpcStringValue(loginXML, named: "session_id"),
              let agentID = UUID(uuidString: agentStr),
              let sessionID = UUID(uuidString: sessionStr),
              let circuitCode = extractXmlRpcIntValue(loginXML, named: "circuit_code") else {
            XCTFail("Missing login circuit fields")
            return
        }

        // 1. UseCircuitCode -> PacketAck
        var useBody = LocalRegionUDPCodec.WireWriter()
        useBody.u32(UInt32(circuitCode))
        useBody.uuid(sessionID)
        useBody.uuid(agentID)
        let usePacket = LocalRegionUDPCodec.encodePacket(
            sequence: 1,
            flags: LocalRegionUDPCodec.PacketFlags.reliable,
            messageID: LocalRegionUDPCodec.MessageID.useCircuitCode,
            body: useBody.data
        )
        let useReplies = core.handleUdpDatagram(usePacket, from: "peer-1")
        XCTAssertEqual(useReplies.count, 1)
        let ackPacket = LocalRegionUDPCodec.decodePacket(useReplies[0].datagram)
        XCTAssertEqual(ackPacket?.messageID, LocalRegionUDPCodec.MessageID.packetAck)

        // 2. CompleteAgentMovement -> PacketAck + AgentMovementComplete + RegionHandshake + 16 LayerData + 4 prims + 1 avatar
        var completeBody = LocalRegionUDPCodec.WireWriter()
        completeBody.uuid(agentID)
        completeBody.uuid(sessionID)
        completeBody.u32(UInt32(circuitCode))
        let completePacket = LocalRegionUDPCodec.encodePacket(
            sequence: 2,
            flags: LocalRegionUDPCodec.PacketFlags.reliable,
            messageID: LocalRegionUDPCodec.MessageID.completeAgentMovement,
            body: completeBody.data
        )
        let burst = core.handleUdpDatagram(completePacket, from: "peer-1")
            .compactMap { LocalRegionUDPCodec.decodePacket($0.datagram) }

        XCTAssertEqual(burst.filter { $0.messageID == LocalRegionUDPCodec.MessageID.packetAck }.count, 1)
        XCTAssertEqual(burst.filter { $0.messageID == LocalRegionUDPCodec.MessageID.agentMovementComplete }.count, 1)
        XCTAssertEqual(burst.filter { $0.messageID == LocalRegionUDPCodec.MessageID.regionHandshake }.count, 1)

        let layerPackets = burst.filter { $0.messageID == LocalRegionUDPCodec.MessageID.layerData }
        XCTAssertEqual(layerPackets.count, 16)
        var decodedPatchCoords = Set<Int>()
        for layerPacket in layerPackets {
            let patches = decodeFlatLayerDataPatches(layerPacket.body)
            XCTAssertEqual(patches.count, 16)
            for patch in patches {
                XCTAssertEqual(patch.height, 24.0, accuracy: 0.001)
                decodedPatchCoords.insert(patch.py * 16 + patch.px)
            }
        }
        XCTAssertEqual(decodedPatchCoords.count, 256)

        let objectPackets = burst.filter { $0.messageID == LocalRegionUDPCodec.MessageID.objectUpdate }
        XCTAssertEqual(objectPackets.count, 5) // 4 starter prims + 1 avatar
        let objectLocalIDs = objectPackets.compactMap { extractObjectUpdateLocalID($0.body) }
        XCTAssertTrue(objectLocalIDs.contains(1))
        XCTAssertTrue(objectLocalIDs.contains(2))
        XCTAssertTrue(objectLocalIDs.contains(3))
        XCTAssertTrue(objectLocalIDs.contains(4))
        XCTAssertTrue(objectLocalIDs.contains(12397)) // Ada Resident avatar local ID

        // 3. AgentUpdate walk + run
        let walkPacket = makeAgentUpdatePacket(
            sequence: 3,
            agentID: agentID,
            sessionID: sessionID,
            controls: LocalRegion.controlForward
        )
        let walkReplies = core.handleUdpDatagram(walkPacket, from: "peer-1")
        XCTAssertEqual(walkReplies.count, 1)
        let walkedPos = core.peerPosition(for: "peer-1")
        XCTAssertEqual(walkedPos?.x ?? 0, 128.35, accuracy: 0.001)
        XCTAssertEqual(walkedPos?.y ?? 0, 128.0, accuracy: 0.001)
        XCTAssertEqual(walkedPos?.z ?? 0, 25.0, accuracy: 0.001)

        let runPacket = makeAgentUpdatePacket(
            sequence: 4,
            agentID: agentID,
            sessionID: sessionID,
            controls: LocalRegion.controlForward | LocalRegion.controlRun
        )
        _ = core.handleUdpDatagram(runPacket, from: "peer-1")
        let ranPos = core.peerPosition(for: "peer-1")
        XCTAssertEqual(ranPos?.x ?? 0, 129.35, accuracy: 0.001)
        XCTAssertEqual(ranPos?.z ?? 0, 25.0, accuracy: 0.001)

        // 4. ChatFromViewer -> PacketAck + ChatFromSimulator
        var chatBody = LocalRegionUDPCodec.WireWriter()
        chatBody.uuid(agentID)
        chatBody.uuid(sessionID)
        chatBody.str2("Hello Local Region!")
        chatBody.u8(1) // normal say
        chatBody.s32(0) // public channel 0
        let chatPacket = LocalRegionUDPCodec.encodePacket(
            sequence: 5,
            flags: LocalRegionUDPCodec.PacketFlags.reliable,
            messageID: LocalRegionUDPCodec.MessageID.chatFromViewer,
            body: chatBody.data
        )
        let chatReplies = core.handleUdpDatagram(chatPacket, from: "peer-1")
            .compactMap { LocalRegionUDPCodec.decodePacket($0.datagram) }
        XCTAssertEqual(chatReplies.count, 2)
        let simChat = chatReplies.first { $0.messageID == LocalRegionUDPCodec.MessageID.chatFromSimulator }
        XCTAssertNotNil(simChat)
        let simChatString = String(decoding: simChat?.body ?? Data(), as: UTF8.self)
        XCTAssertTrue(simChatString.contains("Ada Resident"))
        XCTAssertTrue(simChatString.contains("Hello Local Region!"))

        // 5. LogoutRequest -> PacketAck + LogoutReply + peer removal
        var logoutBody = LocalRegionUDPCodec.WireWriter()
        logoutBody.uuid(agentID)
        logoutBody.uuid(sessionID)
        let logoutPacket = LocalRegionUDPCodec.encodePacket(
            sequence: 6,
            flags: LocalRegionUDPCodec.PacketFlags.reliable,
            messageID: LocalRegionUDPCodec.MessageID.logoutRequest,
            body: logoutBody.data
        )
        let logoutReplies = core.handleUdpDatagram(logoutPacket, from: "peer-1")
            .compactMap { LocalRegionUDPCodec.decodePacket($0.datagram) }
        XCTAssertEqual(logoutReplies.count, 2)
        XCTAssertTrue(logoutReplies.contains { $0.messageID == LocalRegionUDPCodec.MessageID.logoutReply })
        XCTAssertNil(core.peerPosition(for: "peer-1"))
    }

    // MARK: - LocalRegionRuntime Lifecycle, Coalescing & Keychain Fallback

    @MainActor
    func testRuntimeStartStopCoalescingAndSceneLifecycle() async {
        let fakeEngine = FakeLocalRegionHostEngine()
        let runtime = LocalRegionRuntime(engineFactory: { fakeEngine })

        XCTAssertEqual(runtime.status, .stopped)
        XCTAssertNil(runtime.currentActiveSecret())

        // Concurrent ensureReadyForLocalLogin calls coalesce into one engine start.
        async let first = runtime.ensureReadyForLocalLogin(shareable: false)
        async let second = runtime.ensureReadyForLocalLogin(shareable: false)
        let (statusA, statusB) = await (first, second)

        XCTAssertEqual(statusA, statusB)
        XCTAssertTrue(runtime.status.isHosting)
        XCTAssertEqual(fakeEngine.startCount, 1)
        XCTAssertNotNil(runtime.currentActiveSecret())

        // macOS keeps hosting alive on background transitions.
        runtime.handleScenePhaseChanged(.background, keepAliveInBackground: true)
        XCTAssertTrue(runtime.status.isHosting)

        // iOS / visionOS stops hosting cleanly on background transitions.
        runtime.handleScenePhaseChanged(.background, keepAliveInBackground: false)
        XCTAssertEqual(runtime.status, .stopped)
        XCTAssertNil(runtime.currentActiveSecret())
        XCTAssertEqual(fakeEngine.stopCount, 1)
    }

    @MainActor
    func testRuntimeSurfacesTypedBindFailure() async {
        let failingEngine = FakeLocalRegionHostEngine()
        failingEngine.errorToThrow = LocalRegionServerError.noPrivateLanAddress
        let runtime = LocalRegionRuntime(engineFactory: { failingEngine })

        let status = await runtime.start(shareable: true)
        guard case .failed(let message) = status else {
            XCTFail("Expected .failed status, got \(status)")
            return
        }
        XCTAssertFalse(message.isEmpty)
        XCTAssertNil(runtime.currentActiveSecret())
    }

    func testLocalRegionStartFailureLabels() {
        let english = LocalRegionStartFailureLabels.english
        XCTAssertEqual(
            english.backgroundStartMessage(),
            "Local Region cannot start while Linkpoint is in "
                + "the background. Return to the app to resume."
        )
        XCTAssertEqual(
            english.startTimeoutMessage(seconds: 10),
            "Local region simulator did not start within "
                + "10 seconds."
        )
        XCTAssertEqual(
            english.startTimeoutMessage(seconds: -3),
            "Local region simulator did not start within "
                + "0 seconds."
        )
        let blank = LocalRegionStartFailureLabels(
            backgroundStart: "  ",
            startTimeout: "shell.login.local_region_start_timeout"
        )
        XCTAssertEqual(
            blank.backgroundStartMessage(),
            english.backgroundStartMessage()
        )
        XCTAssertEqual(
            blank.startTimeoutMessage(seconds: 10),
            english.startTimeoutMessage(seconds: 10)
        )
        XCTAssertEqual(
            english.startTimeoutMessage(seconds: 1),
            "Local region simulator did not start within "
                + "1 second."
        )
        let localizedEnglish = LocalRegionStartFailureLabels
            .localized(in: Locale(identifier: "en"))
        XCTAssertEqual(
            localizedEnglish.startTimeoutMessage(seconds: 1),
            "Local region simulator did not start within "
                + "1 second."
        )
        XCTAssertEqual(
            localizedEnglish.startTimeoutMessage(seconds: 10),
            english.startTimeoutMessage(seconds: 10)
        )
        let localizedGerman = LocalRegionStartFailureLabels
            .localized(in: Locale(identifier: "de"))
        XCTAssertTrue(
            localizedGerman.startTimeoutMessage(seconds: 10)
                .contains("10 Sekunden")
        )
    }

    @MainActor
    func testEnsureReadyTimesOutOnHungEngine() async {
        let hungEngine = FakeLocalRegionHostEngine()
        hungEngine.startDelayNanoseconds = 2_000_000_000
        let runtime = LocalRegionRuntime(
            engineFactory: { hungEngine }
        )
        let status = await runtime.ensureReadyForLocalLogin(
            shareable: false,
            timeoutSeconds: 0.05
        )
        guard case .failed(let message) = status else {
            XCTFail("Expected .failed timeout, got \(status)")
            return
        }
        XCTAssertEqual(
            message,
            "Local region simulator did not start within "
                + "0 seconds."
        )
        runtime.stop()
        XCTAssertEqual(runtime.status, .stopped)
    }

    #if canImport(Security)
        func testInviteCodeFallsBackToStableEphemeralCodeOnKeychainEntitlementError() {
            LocalRegionSettings.resetEphemeralInviteCodeCacheForTesting()
            let failingKeychain = KeychainStore(
                backend: FailingKeychainBackend(status: -34018),
                logError: { _ in }
            )
            let settings = LocalRegionSettings(defaults: UserDefaults(suiteName: "LocalRegionEngineTests.ephemeral") ?? .standard, keychain: failingKeychain)
            let first = settings.inviteCode
            let second = settings.inviteCode
            XCTAssertEqual(first.count, 8)
            XCTAssertTrue(first.allSatisfy(\.isNumber))
            XCTAssertEqual(first, second)
        }
    #endif

    #if canImport(Network)
        @MainActor
        func testLiveNetworkFrameworkLoopbackHttpAndUdpRoundTrip() async throws {
            let runtime = LocalRegionRuntime(
                httpPort: 0,
                udpPort: 0,
                eventQueuePollMilliseconds: 25
            )
            defer { runtime.stop() }

            let status = await runtime.start(shareable: false)
            guard case .hosting(let loginURL, let shareable, _) = status,
                  let secret = runtime.currentActiveSecret(),
                  let udpPort = runtime.boundUDPPort else {
                XCTFail("Expected .hosting status from live NWListener, got \(status)")
                return
            }
            XCTAssertFalse(shareable)
            XCTAssertTrue(LocalSimulatorAutoStartPolicy.isTrustedLocalLoginURL(loginURL))

            // 1. Live HTTP /get_grid_info
            let gridInfoURL = URL(string: loginURL.replacingOccurrences(of: "/login", with: "/get_grid_info"))!
            let (gridData, gridResp) = try await URLSession.shared.data(from: gridInfoURL)
            XCTAssertEqual((gridResp as? HTTPURLResponse)?.statusCode, 200)
            XCTAssertTrue(String(decoding: gridData, as: UTF8.self).contains("<gridname>Linkpoint Local</gridname>"))

            // 2. Live HTTP XML-RPC /login
            var loginReq = URLRequest(url: URL(string: loginURL)!)
            loginReq.httpMethod = "POST"
            loginReq.setValue("text/xml", forHTTPHeaderField: "Content-Type")
            loginReq.httpBody = Data(makeXmlRpcLoginRequest(
                first: "Ada",
                last: "Resident",
                passwd: LocalRegionProtocol.hashPassword(secret)
            ).utf8)
            let (loginData, loginResp) = try await URLSession.shared.data(for: loginReq)
            XCTAssertEqual((loginResp as? HTTPURLResponse)?.statusCode, 200)
            let loginXML = String(decoding: loginData, as: UTF8.self)
            XCTAssertTrue(loginXML.contains("<name>login</name><value><string>true</string></value>"))
            XCTAssertTrue(loginXML.contains("004dd551-e2a9-3093-ae0d-64ad15d1b045"))

            guard let seedURL = extractXmlRpcStringValue(loginXML, named: "seed_capability"),
                  let agentID = extractXmlRpcStringValue(loginXML, named: "agent_id").flatMap(UUID.init(uuidString:)),
                  let sessionID = extractXmlRpcStringValue(loginXML, named: "session_id").flatMap(UUID.init(uuidString:)),
                  let circuitCode = extractXmlRpcIntValue(loginXML, named: "circuit_code") else {
                XCTFail("Missing fields from live login response")
                return
            }

            // 3. Live HTTP /seed/<token> + /eq/<token>
            var seedReq = URLRequest(url: URL(string: seedURL)!)
            seedReq.httpMethod = "POST"
            let (seedData, seedResp) = try await URLSession.shared.data(for: seedReq)
            XCTAssertEqual((seedResp as? HTTPURLResponse)?.statusCode, 200)
            let seedXML = String(decoding: seedData, as: UTF8.self)
            XCTAssertTrue(seedXML.contains("EventQueueGet"))
            XCTAssertTrue(seedXML.contains("FetchInventoryDescendents2"))

            // 4. Live UDP UseCircuitCode -> PacketAck
            let udpConn = NWConnection(
                host: .ipv4(.loopback),
                port: NWEndpoint.Port(rawValue: UInt16(udpPort))!,
                using: .udp
            )
            defer { udpConn.cancel() }
            let udpQueue = DispatchQueue(label: "LocalRegionEngineTests.udp")
            udpConn.start(queue: udpQueue)

            var useBody = LocalRegionUDPCodec.WireWriter()
            useBody.u32(UInt32(circuitCode))
            useBody.uuid(sessionID)
            useBody.uuid(agentID)
            let usePacket = LocalRegionUDPCodec.encodePacket(
                sequence: 1,
                flags: LocalRegionUDPCodec.PacketFlags.reliable,
                messageID: LocalRegionUDPCodec.MessageID.useCircuitCode,
                body: useBody.data
            )

            let receivedAck: LocalRegionUDPCodec.Packet? = try await withCheckedThrowingContinuation { cont in
                udpConn.send(content: usePacket, completion: .contentProcessed { sendErr in
                    if let sendErr {
                        cont.resume(throwing: sendErr)
                        return
                    }
                    udpConn.receiveMessage { data, _, _, recvErr in
                        if let recvErr {
                            cont.resume(throwing: recvErr)
                            return
                        }
                        cont.resume(returning: data.flatMap { LocalRegionUDPCodec.decodePacket($0) })
                    }
                })
            }
            XCTAssertEqual(receivedAck?.messageID, LocalRegionUDPCodec.MessageID.packetAck)
        }
    #endif

    // MARK: - Helpers

    private func makeEngineCore(
        shareable: Bool,
        activeSecret: String,
        inviteCode: String? = nil
    ) -> LocalRegionEngineCore {
        LocalRegionEngineCore(configuration: .init(
            advertisedHost: "127.0.0.1",
            httpPort: 19000,
            udpPort: 19001,
            shareable: shareable,
            activeSecret: activeSecret,
            inviteCode: inviteCode
        ))
    }

    private func makeXmlRpcLoginRequest(first: String, last: String, passwd: String) -> String {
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

    private func makeAgentUpdatePacket(
        sequence: UInt32,
        agentID: UUID,
        sessionID: UUID,
        controls: UInt32
    ) -> Data {
        var w = LocalRegionUDPCodec.WireWriter()
        w.uuid(agentID)
        w.uuid(sessionID)
        w.zeros(77) // bodyRot(12) + headRot(12) + state(1) + 4*vec3(48) + far(4)
        w.u32(controls)
        w.u8(0) // flags
        return LocalRegionUDPCodec.encodePacket(
            sequence: sequence,
            flags: 0,
            messageID: LocalRegionUDPCodec.MessageID.agentUpdate,
            body: w.data
        )
    }

    private func extractXmlRpcStringValue(_ xml: String, named name: String) -> String? {
        let marker = "<name>\(name)</name><value><string>"
        guard let start = xml.range(of: marker)?.upperBound,
              let end = xml.range(of: "</string>", range: start ..< xml.endIndex)?.lowerBound else {
            return nil
        }
        return String(xml[start ..< end])
    }

    private func extractXmlRpcIntValue(_ xml: String, named name: String) -> Int? {
        let marker = "<name>\(name)</name><value><int>"
        guard let start = xml.range(of: marker)?.upperBound,
              let end = xml.range(of: "</int>", range: start ..< xml.endIndex)?.lowerBound else {
            return nil
        }
        return Int(xml[start ..< end])
    }

    private func extractObjectUpdateLocalID(_ body: Data) -> UInt32? {
        var reader = LocalRegionUDPCodec.WireReader(body)
        guard reader.skip(11) else { return nil } // regionHandle(8) + timeDilation(2) + count(1)
        return reader.u32()
    }

    private struct DecodedFlatPatch {
        let px: Int
        let py: Int
        let height: Float
    }

    /// Mirrors `TerrainDecoder.decode` + `BitReader` from `linkpoint-base` to
    /// prove wire compatibility of our flat 24 m `LayerData` packets.
    private func decodeFlatLayerDataPatches(_ body: Data) -> [DecodedFlatPatch] {
        var reader = LocalRegionUDPCodec.WireReader(body)
        guard let layerType = reader.u8(), layerType == 0x4C,
              let payloadLen = reader.u16().map(Int.init) else {
            return []
        }
        let payloadBytes = Array(body.dropFirst(3).prefix(payloadLen))
        var bits = TestBitReader(payloadBytes)
        _ = bits.int(16) // stride
        let patchSize = bits.int(8)
        let type = bits.int(8)
        guard patchSize == 16, type == 0x4C else { return [] }

        var patches: [DecodedFlatPatch] = []
        while true {
            let quantWBits = bits.int(8)
            if quantWBits == 97 { break }
            let dcOffset = bits.float()
            let range = bits.int(16)
            let patchIDs = bits.int(10)
            let px = patchIDs >> 5
            let py = patchIDs & 0x1F
            // Read EOB marker (bits `10`)
            let b0 = bits.int(1)
            let b1 = bits.int(1)
            XCTAssertEqual(b0, 1)
            XCTAssertEqual(b1, 0)
            XCTAssertEqual(range, 0)
            patches.append(DecodedFlatPatch(px: px, py: py, height: dcOffset))
        }
        return patches
    }
}

private struct TestBitReader {
    private let data: [UInt8]
    private var bytePos = 0
    private var bitPos = 0

    init(_ data: [UInt8]) {
        self.data = data
    }

    private mutating func bit() -> Int {
        guard bytePos < data.count else { return 0 }
        let value = Int((data[bytePos] >> (7 - bitPos)) & 1)
        bitPos += 1
        if bitPos >= 8 {
            bitPos = 0
            bytePos += 1
        }
        return value
    }

    mutating func bits(_ count: Int) -> UInt64 {
        var out: UInt64 = 0
        var left = count
        var byteIndex = 0
        while left > 0 {
            let take = min(8, left)
            var value = 0
            for _ in 0 ..< take {
                value = (value << 1) | bit()
            }
            out |= UInt64(value) << (8 * byteIndex)
            byteIndex += 1
            left -= take
        }
        return out
    }

    mutating func int(_ count: Int) -> Int {
        Int(bits(count))
    }

    mutating func float() -> Float {
        Float(bitPattern: UInt32(truncatingIfNeeded: bits(32)))
    }
}

private final class FakeLocalRegionHostEngine: LocalRegionHostEngine, @unchecked Sendable {
    var isSupported: Bool { true }
    var startCount = 0
    var stopCount = 0
    var errorToThrow: Error?
    var startDelayNanoseconds: UInt64 = 10_000_000

    func start(
        shareable: Bool,
        httpPort: UInt16,
        udpPort: UInt16,
        activeSecret _: String,
        inviteCode: String?,
        eventQueuePollMilliseconds _: Int,
        onUnexpectedStop _: @escaping @Sendable (String) -> Void
    ) async throws -> LocalRegionRunningHandle {
        startCount += 1
        try? await Task.sleep(for: .nanoseconds(startDelayNanoseconds))
        if let errorToThrow {
            throw errorToThrow
        }
        let host = shareable ? "192.168.1.42" : "127.0.0.1"
        let resolvedHTTP = httpPort == 0 ? 19000 : Int(httpPort)
        let resolvedUDP = udpPort == 0 ? 19001 : Int(udpPort)
        return LocalRegionRunningHandle(
            loginURL: LocalRegion.loginURL(host: host, httpPort: resolvedHTTP),
            advertisedHost: host,
            httpPort: resolvedHTTP,
            udpPort: resolvedUDP,
            shareable: shareable,
            inviteCode: shareable ? inviteCode : nil
        )
    }

    func stop() {
        stopCount += 1
    }
}

#if canImport(Security)
    private struct FailingKeychainBackend: KeychainBackend {
        let status: OSStatus

        func copyMatching(_: CFDictionary, _: UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus { status }
        func add(_: CFDictionary, _: UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus { status }
        func update(_: CFDictionary, _: CFDictionary) -> OSStatus { status }
        func delete(_: CFDictionary) -> OSStatus { status }
    }
#endif
