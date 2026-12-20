// CapabilityGatewaysAndUploadsTests.swift — Unit tests for native Swift
// HTTP/LLSD capability gateways (`NewFileAgentInventory`, `ViewerAsset`,
// `AgentProfile`), UDP fallback & live gateway contracts, pay-price queries,
// and movement wire-state transitions.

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

private final class MockTextureFetchSource: TextureFetchSource {
    var maxDimension: Int = 512
    var observeFullCalls: [UUID] = []
    var shouldAccept = true
    var autoComplete = false

    func peek(id: UUID) -> PooledTextureData? { nil }
    func peekMip(id: UUID) -> PooledTextureData? { nil }
    func hasAny(id: UUID) -> Bool { false }
    func release(id: UUID) {}
    func releaseMip(id: UUID) {}
    func clearAll() {}

    @discardableResult
    func observeFullAsync(
        id: UUID,
        targetMaxDimension: Int,
        highPriority: Bool,
        onReady: @escaping (PooledTextureData) -> Void,
        onFailed: @escaping () -> Void
    ) -> Bool {
        _ = (targetMaxDimension, highPriority)
        observeFullCalls.append(id)
        guard shouldAccept else { return false }
        if autoComplete {
            onReady(PooledTextureData(
                width: 4,
                height: 4,
                hasAlpha: false,
                levels: [Data(count: 64)],
                isPreviewMip: false,
                targetMaxDimension: 64
            ))
        }
        return true
    }

    @discardableResult
    func observeMipAsync(
        id: UUID,
        targetMaxDimension: Int,
        onReady: @escaping (PooledTextureData) -> Void,
        onFailed: @escaping () -> Void
    ) -> Bool {
        _ = (id, targetMaxDimension, onReady, onFailed)
        return false
    }
}

private final class StubCapabilityHTTPTransport: CapabilityHTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var recordedURLs: [String] = []
    private var recordedBodies: [Data] = []
    private let handler: (URLRequest, Int) throws -> (Data, Int)

    init(handler: @escaping (URLRequest, Int) throws -> (Data, Int)) {
        self.handler = handler
    }

    var urls: [String] {
        lock.lock()
        defer { lock.unlock() }
        return recordedURLs
    }

    var bodies: [Data] {
        lock.lock()
        defer { lock.unlock() }
        return recordedBodies
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let callIndex: Int
        lock.lock()
        callIndex = recordedURLs.count
        recordedURLs.append(request.url?.absoluteString ?? "")
        recordedBodies.append(request.httpBody ?? Data())
        lock.unlock()

        let (data, status) = try handler(request, callIndex)
        let response = HTTPURLResponse(
            url: request.url ?? URL(string: "https://sim.example.com")!,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: nil
        )!
        return (data, response)
    }
}

final class CapabilityGatewaysAndUploadsTests: XCTestCase {
    // MARK: - NewFileAgentInventory LLSD Codec & Client

    func testNewFileAgentInventoryCodecEncodesAllAssetTypes() {
        let folderId = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
        let pairs: [(String, String, Int)] = [
            ("texture", "texture", 10),
            ("mesh", "mesh", 10),
            ("animation", "animation", 10),
            ("sound", "sound", 10),
            ("material", "material", 0),
            ("lsltext", "script", 0),
            ("notecard", "notecard", 0),
        ]
        for (assetType, inventoryType, cost) in pairs {
            let req = NewFileAgentInventoryRequest(
                folderId: folderId,
                name: "Test <Asset> & Co",
                description: "Desc \"quoted\"",
                assetType: assetType,
                inventoryType: inventoryType,
                expectedUploadCost: cost
            )
            let xml = String(
                decoding: InventoryUploadLlsdCodec.encodeNewFileAgentInventoryRequest(req),
                as: UTF8.self
            )
            XCTAssertTrue(xml.contains("<key>asset_type</key><string>\(assetType)</string>"))
            XCTAssertTrue(xml.contains("<key>inventory_type</key><string>\(inventoryType)</string>"))
            XCTAssertTrue(xml.contains("<key>expected_upload_cost</key><integer>\(cost)</integer>"))
            XCTAssertTrue(xml.contains("<key>folder_id</key><uuid>\(folderId.uuidString.lowercased())</uuid>"))
            XCTAssertTrue(xml.contains("Test &lt;Asset&gt; &amp; Co"))
        }

        let negativeCostReq = NewFileAgentInventoryRequest(
            folderId: folderId,
            name: "Free Note",
            description: "",
            assetType: "notecard",
            inventoryType: "notecard",
            expectedUploadCost: -25
        )
        XCTAssertEqual(negativeCostReq.expectedUploadCost, 0)
        let negativeCostXml = String(
            decoding: InventoryUploadLlsdCodec.encodeNewFileAgentInventoryRequest(negativeCostReq),
            as: UTF8.self
        )
        XCTAssertTrue(negativeCostXml.contains("<key>expected_upload_cost</key><integer>0</integer>"))
    }

    func testInventoryCapabilityUploadClientTwoStepUploadSuccess() async throws {
        let expectedAssetId = UUID(uuidString: "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee")!
        let expectedItemId = UUID(uuidString: "99999999-8888-7777-6666-555555555555")!
        let uploaderUrl = "https://sim.example.com/cap/upload-once-123"

        let transport = StubCapabilityHTTPTransport { _, callIndex in
            if callIndex == 0 {
                let quoteXml = """
                <?xml version="1.0" encoding="UTF-8"?>
                <llsd><map>
                    <key>state</key><string>upload</string>
                    <key>uploader</key><string>\(uploaderUrl)</string>
                    <key>upload_price</key><integer>10</integer>
                </map></llsd>
                """
                return (Data(quoteXml.utf8), 200)
            }
            let confirmXml = """
            <?xml version="1.0" encoding="UTF-8"?>
            <llsd><map>
                <key>state</key><string>complete</string>
                <key>new_asset</key><uuid>\(expectedAssetId.uuidString.lowercased())</uuid>
                <key>new_inventory_item</key><uuid>\(expectedItemId.uuidString.lowercased())</uuid>
            </map></llsd>
            """
            return (Data(confirmXml.utf8), 200)
        }
        let client = InventoryCapabilityUploadClient(transport: transport)

        let payload = Data([0x01, 0x02, 0x03, 0x04])
        let confirm = try await client.uploadNewFileAgentInventory(
            capUrl: "https://sim.example.com/cap/new-file-agent-inventory",
            request: NewFileAgentInventoryRequest(
                folderId: UUID(),
                name: "Wall Texture",
                description: "Brick",
                assetType: "texture",
                inventoryType: "texture"
            ),
            payload: payload,
            endpointPolicy: .publicOnly
        )
        XCTAssertEqual(confirm.assetId, expectedAssetId)
        XCTAssertEqual(confirm.inventoryItemId, expectedItemId)
        XCTAssertEqual(transport.urls, [
            "https://sim.example.com/cap/new-file-agent-inventory",
            uploaderUrl,
        ])
        XCTAssertEqual(transport.bodies.last, payload)
    }

    func testInventoryCapabilityUploadClientEnforcesEndpointSecurityPolicy() async {
        let transport = StubCapabilityHTTPTransport { _, _ in
            XCTFail("Transport must not be called for blocked endpoint")
            return (Data(), 200)
        }
        let client = InventoryCapabilityUploadClient(transport: transport)
        let request = NewFileAgentInventoryRequest(
            folderId: UUID(),
            name: "Blocked",
            description: "",
            assetType: "notecard",
            inventoryType: "notecard",
            expectedUploadCost: 0
        )

        let blockedCases: [(String, EndpointSecurityPolicy)] = [
            ("http://127.0.0.1:9000/cap/new-file", .publicOnly),
            ("http://sim.example.com/cap/new-file", .publicOnly),
            ("http://sim.example.com/cap/new-file", .allowLocal),
        ]
        for (capUrl, policy) in blockedCases {
            do {
                _ = try await client.uploadNewFileAgentInventory(
                    capUrl: capUrl,
                    request: request,
                    payload: Data("hello".utf8),
                    endpointPolicy: policy
                )
                XCTFail("Expected EndpointSecurityPolicy rejection for \(capUrl)")
            } catch let error as AssetUploadBridgeError {
                if case .blockedBySecurityPolicy = error {
                    // expected
                } else {
                    XCTFail("Unexpected error for \(capUrl): \(error)")
                }
            } catch {
                XCTFail("Unexpected error type for \(capUrl): \(error)")
            }
        }
    }

    func testInventoryCapabilityUploadClientReportsHttpAndServerErrors() async {
        let httpErrorClient = InventoryCapabilityUploadClient(
            transport: StubCapabilityHTTPTransport { _, _ in
                (Data(), 503)
            }
        )
        do {
            _ = try await httpErrorClient.requestNewFileAgentInventoryQuote(
                capUrl: "https://sim.example.com/cap/upload",
                request: NewFileAgentInventoryRequest(
                    folderId: UUID(),
                    name: "Sound",
                    description: "",
                    assetType: "sound",
                    inventoryType: "sound"
                )
            )
            XCTFail("Expected HTTP 503 error")
        } catch let error as AssetUploadBridgeError {
            XCTAssertEqual(error, .httpStatus(503))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        let serverErrorClient = InventoryCapabilityUploadClient(
            transport: StubCapabilityHTTPTransport { _, _ in
                let xml = """
                <llsd><map>
                    <key>state</key><string>error</string>
                    <key>message</key><string>Insufficient funds</string>
                </map></llsd>
                """
                return (Data(xml.utf8), 200)
            }
        )
        do {
            _ = try await serverErrorClient.requestNewFileAgentInventoryQuote(
                capUrl: "https://sim.example.com/cap/upload",
                request: NewFileAgentInventoryRequest(
                    folderId: UUID(),
                    name: "Mesh",
                    description: "",
                    assetType: "mesh",
                    inventoryType: "mesh"
                )
            )
            XCTFail("Expected server error")
        } catch let error as AssetUploadBridgeError {
            XCTAssertEqual(error, .serverError("Insufficient funds"))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    @MainActor
    func testCommerceInventoryStoreUploadNewFileAgentInventoryLiveAndOffline() async throws {
        let expectedId = UUID()
        let transport = StubCapabilityHTTPTransport { request, _ in
            if request.url?.absoluteString.contains("quote") == true {
                let xml = """
                <llsd><map>
                    <key>state</key><string>upload</string>
                    <key>uploader</key><string>https://sim.example.com/cap/put</string>
                    <key>upload_price</key><integer>0</integer>
                </map></llsd>
                """
                return (Data(xml.utf8), 200)
            }
            let xml = """
            <llsd><map>
                <key>state</key><string>complete</string>
                <key>new_asset</key><uuid>\(expectedId.uuidString.lowercased())</uuid>
            </map></llsd>
            """
            return (Data(xml.utf8), 200)
        }
        let store = CommerceInventoryStore(uploadTransport: transport)

        // Offline fails with .noSession
        do {
            _ = try await store.uploadNewFileAgentInventory(
                name: "Note",
                description: "",
                assetType: "notecard",
                inventoryType: "notecard",
                expectedUploadCost: 0
            )
            XCTFail("Expected .noSession")
        } catch let error as AssetUploadBridgeError {
            XCTAssertEqual(error, .noSession)
        }

        // Connected without capability fails with .noUploadCapability
        store.bindSession(gridKey: "agni", name: "Test Resident", agentId: UUID())
        do {
            _ = try await store.uploadNewFileAgentInventory(
                name: "Note",
                description: "",
                assetType: "notecard",
                inventoryType: "notecard",
                expectedUploadCost: 0
            )
            XCTFail("Expected .noUploadCapability")
        } catch let error as AssetUploadBridgeError {
            XCTAssertEqual(error, .noUploadCapability)
        }

        // Connected with capability uploads live over HTTP/LLSD
        store.applyCapabilities(["NewFileAgentInventory": "https://sim.example.com/cap/quote"])
        let uploadedId = try await store.uploadNewFileAgentInventory(
            name: "Note",
            description: "Desc",
            assetType: "notecard",
            inventoryType: "notecard",
            expectedUploadCost: 0,
            bytes: Data("Hello SL".utf8)
        )
        XCTAssertEqual(uploadedId, expectedId)
    }

    // MARK: - LiveViewerAssetStreamingGateway

    func testLiveViewerAssetStreamingGatewayNegotiatesCapabilityAndRespectsNoAssetFetch() {
        let mockSource = MockTextureFetchSource()
        var viewerAssetCap: String? = "https://sim.example.com/cap/viewer-asset"
        var hasSession = true
        var policy: EndpointSecurityPolicy = .publicOnly

        let gateway = LiveViewerAssetStreamingGateway(
            textureFetchSource: mockSource,
            capabilityUrlProvider: { viewerAssetCap },
            endpointPolicyProvider: { policy },
            hasSessionProvider: { hasSession }
        )

        XCTAssertEqual(gateway.capabilityStatus, .available)
        XCTAssertTrue(gateway.capabilities.onDemand)
        XCTAssertEqual(gateway.requestStreamingTick(hasSession: true), .ticked)
        XCTAssertEqual(gateway.requestStreamingTick(hasSession: false), .noSession)

        // Invalid UUID
        XCTAssertEqual(gateway.fetchTextureNow(id: "not-a-uuid", noAssetFetch: false, hasSession: true), .invalidArgument)

        // Respects noAssetFetch
        let texId = UUID()
        XCTAssertEqual(gateway.fetchTextureNow(id: texId.uuidString, noAssetFetch: true, hasSession: true), .gateOn)
        XCTAssertTrue(mockSource.observeFullCalls.isEmpty)

        // Live fetch + idempotent in-flight deduplication
        XCTAssertEqual(gateway.fetchTextureNow(id: texId.uuidString, noAssetFetch: false, hasSession: true), .queued)
        XCTAssertEqual(gateway.fetchTextureNow(id: texId.uuidString, noAssetFetch: false, hasSession: true), .queued)
        XCTAssertEqual(mockSource.observeFullCalls.count, 1)

        // Blocked by EndpointSecurityPolicy under .publicOnly
        viewerAssetCap = "http://127.0.0.1:9000/cap/viewer-asset"
        XCTAssertEqual(gateway.capabilityStatus, .unavailable)
        XCTAssertEqual(gateway.capabilities, .noneLive)
        XCTAssertEqual(gateway.fetchTextureNow(id: UUID().uuidString, noAssetFetch: false, hasSession: true), .unsupported)

        // Allowed when local policy is enabled
        policy = .allowLocal
        XCTAssertEqual(gateway.capabilityStatus, .available)

        // Missing capability / offline
        viewerAssetCap = nil
        XCTAssertEqual(gateway.capabilityStatus, .unavailable)
        hasSession = false
        XCTAssertEqual(gateway.capabilityStatus, .unavailable)
    }

    // MARK: - AgentProfile LLSD Codec & LiveAgentProfileGateway

    func testAgentProfileLlsdCodecParsesProfileAndRejectsMismatchedId() {
        let avatarId = UUID(uuidString: "12345678-1234-1234-1234-123456789abc")!
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <llsd><map>
            <key>id</key><uuid>\(avatarId.uuidString.lowercased())</uuid>
            <key>sl_about_text</key><string>Builder and scripter.</string>
            <key>fl_about_text</key><string>First life bio.</string>
            <key>member_since</key><date>2018-05-14T00:00:00Z</date>
            <key>online</key><boolean>true</boolean>
            <key>groups</key><array>
                <map>
                    <key>id</key><uuid>00000000-0000-0000-0000-000000000001</uuid>
                    <key>name</key><string>Builders Guild</string>
                </map>
                <map>
                    <key>id</key><uuid>00000000-0000-0000-0000-000000000002</uuid>
                    <key>name</key><string>Scripters United</string>
                </map>
            </array>
        </map></llsd>
        """
        let parsed = AgentProfileLlsdCodec.parse(data: Data(xml.utf8), expectedId: avatarId)
        XCTAssertEqual(parsed?.id, avatarId)
        XCTAssertEqual(parsed?.bio, "Builder and scripter.")
        XCTAssertEqual(parsed?.firstLifeBio, "First life bio.")
        XCTAssertEqual(parsed?.bornOn, "2018-05-14")
        XCTAssertEqual(parsed?.isOnline, true)
        XCTAssertEqual(parsed?.groups, ["Builders Guild", "Scripters United"])

        // Mismatched avatar ID is rejected
        XCTAssertNil(AgentProfileLlsdCodec.parse(data: Data(xml.utf8), expectedId: UUID()))
    }

    func testLiveAgentProfileGatewayHttpSuccessAndOpenSimUdpFallback() async {
        let avatarId = UUID()
        let xml = """
        <llsd><map>
            <key>id</key><uuid>\(avatarId.uuidString.lowercased())</uuid>
            <key>sl_about_text</key><string>HTTP Bio</string>
            <key>member_since</key><date>2020-01-02T12:00:00Z</date>
            <key>groups</key><array><map><key>name</key><string>Grid Explorers</string></map></array>
        </map></llsd>
        """
        let httpGateway = LiveAgentProfileGateway(
            capabilityUrlProvider: { "https://sim.example.com/cap/agent-profile" },
            hasSessionProvider: { true },
            dataLoader: { request in
                XCTAssertEqual(request.value(forHTTPHeaderField: "Accept"), "application/llsd+xml")
                return (Data(xml.utf8), 200)
            }
        )
        XCTAssertEqual(httpGateway.capabilityStatus, .available)
        let httpOutcome = await httpGateway.fetchProfile(avatarId: avatarId, hasSession: true)
        XCTAssertEqual(
            httpOutcome,
            .loaded(ResidentProfilePayload(
                id: avatarId,
                bio: "HTTP Bio",
                firstLifeBio: nil,
                bornOn: "2020-01-02",
                isOnline: nil,
                groups: ["Grid Explorers"]
            ))
        )

        // OpenSimulator fallback when AgentProfile capability is absent
        let udpPayload = ResidentProfilePayload(
            id: avatarId,
            bio: "OpenSim UDP Bio",
            firstLifeBio: nil,
            bornOn: "2019-07-04",
            isOnline: true,
            groups: []
        )
        let udpGateway = LiveAgentProfileGateway(
            capabilityUrlProvider: { nil },
            hasSessionProvider: { true },
            hasUdpFallbackProvider: { true },
            udpFallback: { _ in udpPayload }
        )
        XCTAssertEqual(udpGateway.capabilityStatus, .available)
        let udpOutcome = await udpGateway.fetchProfile(avatarId: avatarId, hasSession: true)
        XCTAssertEqual(udpOutcome, .loaded(udpPayload))

        // Unavailable when neither HTTP nor UDP succeeds
        let unavailableGateway = LiveAgentProfileGateway(
            capabilityUrlProvider: { nil },
            hasSessionProvider: { true },
            hasUdpFallbackProvider: { false }
        )
        XCTAssertEqual(unavailableGateway.capabilityStatus, .unavailable)
        let unavailableOutcome = await unavailableGateway.fetchProfile(avatarId: avatarId, hasSession: true)
        if case .unavailable = unavailableOutcome {
            // expected
        } else {
            XCTFail("Expected .unavailable when no capability or UDP fallback exists")
        }

        // Offline state
        let offlineOutcome = await httpGateway.fetchProfile(avatarId: avatarId, hasSession: false)
        XCTAssertEqual(offlineOutcome, .unavailable("Not connected to Second Life."))
    }

    @MainActor
    func testSocialChatStoreOpenResidentProfileTransitionsToLoaded() async {
        let avatarId = UUID()
        let xml = """
        <llsd><map>
            <key>id</key><uuid>\(avatarId.uuidString.lowercased())</uuid>
            <key>sl_about_text</key><string>Live grid bio</string>
            <key>member_since</key><date>2021-03-15T00:00:00Z</date>
            <key>groups</key><array><map><key>name</key><string>Linkpoint Testers</string></map></array>
        </map></llsd>
        """
        let store = SocialChatStore()
        store.bindSession(gridKey: "agni", name: "Self Resident")
        store.residentProfileGateway = LiveAgentProfileGateway(
            capabilityUrlProvider: { "https://sim.example.com/cap/agent-profile" },
            hasSessionProvider: { true },
            dataLoader: { _ in (Data(xml.utf8), 200) }
        )

        store.openProfile(id: avatarId, name: "Alice Resident")
        XCTAssertEqual(store.profileTarget?.loadState, .loading)

        for _ in 0 ..< 20 where store.profileTarget?.loadState == .loading {
            try? await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(store.profileTarget?.loadState, .loaded)
        XCTAssertEqual(store.profileTarget?.bio, "Live grid bio")
        XCTAssertEqual(store.profileTarget?.bornOn, "2021-03-15")
        XCTAssertEqual(store.profileTarget?.fetchedGroups, ["Linkpoint Testers"])
    }

    func testResidentProfileDetailBatcherBoundsConcurrencyAndPreservesOrder() async {
        actor ConcurrencyTracker {
            private var current = 0
            private(set) var peak = 0

            func enter() {
                current += 1
                if current > peak {
                    peak = current
                }
            }

            func exit() {
                current -= 1
            }
        }

        let tracker = ConcurrencyTracker()
        let items = Array(0 ..< 12)
        let results = await ResidentProfileDetailBatcher.mapOrdered(
            items,
            maxConcurrency: ResidentProfileDetailBatcher.maxDetailConcurrency
        ) { value -> String? in
            await tracker.enter()
            // Reverse sleep durations so later indices finish before earlier ones.
            let delayMs = (12 - value) * 5
            try? await Task.sleep(for: .milliseconds(delayMs))
            await tracker.exit()
            return value == 5 ? nil : "item-\(value)"
        }

        let peak = await tracker.peak
        XCTAssertLessThanOrEqual(peak, ResidentProfileDetailBatcher.maxDetailConcurrency)
        XCTAssertGreaterThanOrEqual(peak, 2)
        let expected = items.filter { $0 != 5 }.map { "item-\($0)" }
        XCTAssertEqual(results, expected)
    }

    func testResidentProfileGatewayDefaultSummaryDelegatesToFetchProfile() {
        let avatarId = UUID()
        let exp = expectation(description: "default fetchProfileSummary")
        let gateway = PendingBaseResidentProfileGateway()
        gateway.fetchProfileSummary(id: avatarId, hasSession: true) { outcome in
            if case .unsupported = outcome {
                exp.fulfill()
            }
        }
        wait(for: [exp], timeout: 1.0)
    }

    // MARK: - Live UDP Gateways, Pay Price & Movement Wire State

    func testLiveRecordingConsentMotionAndDirectoryGateways() {
        var connected = true
        let consentGateway = LiveRecordingConsentGateway(
            hasSessionProvider: { connected },
            pushHandler: { _ in true },
            nearbyHandler: { [] }
        )
        XCTAssertEqual(consentGateway.capabilityStatus, .available)
        XCTAssertEqual(consentGateway.pushRecordingConsent(true, hasSession: true), .pushed)
        XCTAssertEqual(consentGateway.pushRecordingConsent(true, hasSession: false), .noSession)

        let motionGateway = LiveMotionInterpolationGateway(
            hasSessionProvider: { connected },
            tickHandler: { true }
        )
        XCTAssertEqual(motionGateway.capabilityStatus, .available)
        XCTAssertTrue(motionGateway.isAvailable)
        XCTAssertEqual(motionGateway.requestMotionTick(hasSession: true), .ticked)
        XCTAssertEqual(motionGateway.requestMotionTick(hasSession: false), .noSession)

        let parcelId = UUID()
        let groupId = UUID()
        let dirGateway = LiveDirectorySearchGateway(
            hasSessionProvider: { connected },
            searchHandler: { _, query, completion in
                completion(.live(GridSearchResultsPage(
                    people: [GridSearchPersonResult(id: "1", displayName: query)]
                )))
            },
            joinGroupHandler: { _, completion in completion(.live(true)) },
            activateGroupTagHandler: { _, completion in completion(.live(true)) },
            parcelInfoHandler: { id, completion in
                completion(.live(GridSearchPlaceResult(id: id.uuidString, name: "Cafe", simName: "Ahern")))
            },
            eventInfoHandler: { id, completion in
                completion(.live(GridSearchEventResult(id: id, name: "Concert", simName: "Morris")))
            },
            groupProfileHandler: { id, completion in
                completion(.live(GridSearchGroupResult(id: id, name: "Builders", charter: "Build", openEnrollment: true)))
            }
        )
        XCTAssertEqual(dirGateway.capabilityStatus, .available)
        var searchResult: DirectoryGatewayOutcome<GridSearchResultsPage>?
        dirGateway.searchDirectory(tab: .people, query: "Alice", hasSession: true) { searchResult = $0 }
        if case .live(let page) = searchResult {
            XCTAssertEqual(page.people.first?.displayName, "Alice")
        } else {
            XCTFail("Expected .live directory page")
        }

        var parcelOutcome: DirectoryGatewayOutcome<GridSearchPlaceResult>?
        dirGateway.fetchParcelInfo(parcelId: parcelId, hasSession: true) { parcelOutcome = $0 }
        if case .live(let place) = parcelOutcome {
            XCTAssertEqual(place.simName, "Ahern")
        } else {
            XCTFail("Expected .live parcel info")
        }

        var eventOutcome: DirectoryGatewayOutcome<GridSearchEventResult>?
        dirGateway.fetchEventInfo(eventId: 42, hasSession: true) { eventOutcome = $0 }
        if case .live(let event) = eventOutcome {
            XCTAssertEqual(event.simName, "Morris")
        } else {
            XCTFail("Expected .live event info")
        }

        var groupOutcome: DirectoryGatewayOutcome<GridSearchGroupResult>?
        dirGateway.fetchGroupProfile(groupId: groupId, hasSession: true) { groupOutcome = $0 }
        if case .live(let group) = groupOutcome {
            XCTAssertEqual(group.charter, "Build")
        } else {
            XCTFail("Expected .live group profile")
        }

        let pendingDir = PendingBaseDirectorySearchGateway()
        var pendingParcel: DirectoryGatewayOutcome<GridSearchPlaceResult>?
        pendingDir.fetchParcelInfo(parcelId: parcelId, hasSession: true) { pendingParcel = $0 }
        if case .unsupported = pendingParcel {
            // expected
        } else {
            XCTFail("Expected .unsupported from PendingBaseDirectorySearchGateway")
        }

        connected = false
        XCTAssertEqual(consentGateway.capabilityStatus, .unavailable)
        XCTAssertEqual(motionGateway.capabilityStatus, .unavailable)
        XCTAssertEqual(dirGateway.capabilityStatus, .unavailable)
    }

    @MainActor
    func testPayPriceQueryUnblockedWhileUnwiredTransferFailsClosed() {
        let store = CommerceInventoryStore()
        store.bindSession(gridKey: "agni", name: "Test Resident", agentId: UUID())
        let objectId = UUID()
        let expected = ObjectPayPrice(objectId: objectId, defaultPayPrice: 10, rawButtons: [5, 10, 25, 50])
        store.onRequestObjectPayPrice = { id in
            XCTAssertEqual(id, objectId)
            return .loaded(expected)
        }

        XCTAssertEqual(store.requestObjectPayPrice(objectId: objectId, ownerId: nil), .loaded(expected))

        store.applyLindenBalance(500)
        let submit = store.submitConfirmedPayment(
            target: .inWorldObject(id: objectId, name: "Vendor", localId: 1, ownerId: nil),
            amount: 10,
            isResident: false,
            ownerName: "Owner",
            description: "Tip",
            usingCustomInput: false,
            payPrice: expected
        )
        if case .disconnected = submit {
            // expected fail-closed behavior when onPayObject is not wired
        } else {
            XCTFail("Expected .disconnected when onPayObject is unwired, got \(submit)")
        }
    }

    @MainActor
    func testRenderingSettingsStoreMovementTransitionsWireStateToReady() {
        let store = RenderingSettingsStore()
        var received: MovementControlState?
        store.onSetCoreMovement = { state in
            received = state
            return true
        }
        store.bindSession(gridKey: "agni", name: "Test Resident")
        XCTAssertEqual(store.movementWireState, .ready)

        let state = MovementControlState(forward: 1, strafe: 0, up: 0, turn: 1, yaw: 0.5, fly: false, fast: true, mouselook: true, fromAutoPilot: false)
        store.setMovement(state)
        XCTAssertEqual(store.movementWireState, .ready)
        XCTAssertEqual(received, state)
    }

    func testLiveObjectCommerceGatewayDispatchesOrFallsBackHonestly() async {
        var connected = true
        var supportsBuy = true
        let expectedFolderId = UUID()
        var dispatchCount = 0

        let gateway = LiveObjectCommerceGateway(
            hasSessionProvider: { connected },
            supportsBuyProvider: { supportsBuy },
            buyHandler: { localId, saleType, salePrice in
                dispatchCount += 1
                XCTAssertEqual(localId, 99)
                XCTAssertEqual(saleType, 2)
                XCTAssertEqual(salePrice, 50)
                return .sent(destinationFolderId: expectedFolderId, notice: nil)
            }
        )

        XCTAssertEqual(gateway.capabilityStatus, .available)
        let liveResult = await gateway.buyObject(localId: 99, saleType: 2, salePrice: 50, hasSession: true)
        if case .sent(let folderId, _) = liveResult {
            XCTAssertEqual(folderId, expectedFolderId)
        } else {
            XCTFail("Expected .sent when session and buy selectors exist, got \(liveResult)")
        }
        XCTAssertEqual(dispatchCount, 1)

        // Selectors absent -> .pendingBase status and .invalidSale fallback without dispatching.
        supportsBuy = false
        XCTAssertEqual(gateway.capabilityStatus, .pendingBase)
        let pendingResult = await gateway.buyObject(localId: 99, saleType: 2, salePrice: 50, hasSession: true)
        if case .invalidSale(let reason) = pendingResult {
            XCTAssertEqual(reason, PendingBaseObjectCommerceGateway.pendingBaseNotice)
        } else {
            XCTFail("Expected .invalidSale when buy selectors are absent, got \(pendingResult)")
        }
        XCTAssertEqual(dispatchCount, 1)

        // No session -> .unavailable status and .disconnected result.
        connected = false
        supportsBuy = true
        XCTAssertEqual(gateway.capabilityStatus, .unavailable)
        let disconnectedResult = await gateway.buyObject(localId: 99, saleType: 2, salePrice: 50, hasSession: false)
        if case .disconnected = disconnectedResult {
            // expected
        } else {
            XCTFail("Expected .disconnected without a session, got \(disconnectedResult)")
        }
        XCTAssertEqual(dispatchCount, 1)
    }

    @MainActor
    func testRequestObjectPayPriceAwaitsAsyncHandlerOnFirstCallForUncachedVendor() async {
        let store = CommerceInventoryStore()
        store.bindSession(gridKey: "agni", name: "Shopper Resident", agentId: UUID())
        let vendorId = UUID()
        let expected = ObjectPayPrice(objectId: vendorId, defaultPayPrice: 100, rawButtons: [25, 50, 100, 250])
        var syncFallbackCalled = false
        var asyncCallCount = 0

        store.onRequestObjectPayPrice = { _ in
            syncFallbackCalled = true
            return .loadFailed(reason: "Requested pay prices from simulator — tap Retry.")
        }
        store.onRequestObjectPayPriceAsync = { id in
            asyncCallCount += 1
            XCTAssertEqual(id, vendorId)
            return .loaded(expected)
        }

        let outcome = await store.requestObjectPayPrice(objectId: vendorId, ownerId: nil)
        XCTAssertEqual(outcome, .loaded(expected))
        XCTAssertEqual(asyncCallCount, 1)
        XCTAssertFalse(syncFallbackCalled)
    }
}
