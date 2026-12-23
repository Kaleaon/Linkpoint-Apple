// Linkpoint for iOS — Unit tests for InventoryCapabilityUploadClient,
// InventoryUploadLlsdCodec, AssetUploadPayloadPreparer, and
// CommerceInventoryStore asset upload, notecard save/create, and unpack gate.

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

private final class MockCapabilityHTTPTransport: CapabilityHTTPTransport, @unchecked Sendable {
    struct RecordedRequest {
        let method: String
        let url: String
        let contentType: String?
        let accept: String?
        let cachePolicy: URLRequest.CachePolicy
        let body: Data
    }

    private let lock = NSLock()
    private var recorded: [RecordedRequest] = []
    private let handler: (URLRequest, Int) throws -> (Data, Int)

    init(handler: @escaping (URLRequest, Int) throws -> (Data, Int)) {
        self.handler = handler
    }

    var requests: [RecordedRequest] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let body = request.httpBody ?? Data()
        let entry = RecordedRequest(
            method: request.httpMethod ?? "GET",
            url: request.url?.absoluteString ?? "",
            contentType: request.value(forHTTPHeaderField: "Content-Type"),
            accept: request.value(forHTTPHeaderField: "Accept"),
            cachePolicy: request.cachePolicy,
            body: body
        )
        let callIndex: Int
        lock.lock()
        callIndex = recorded.count
        recorded.append(entry)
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

final class InventoryCapabilityUploadTests: XCTestCase {
    // MARK: - LLSD Request Encoding

    func testEncodeNewFileAgentInventoryRequestEscapesXmlAndFields() {
        let folderId = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
        let request = NewFileAgentInventoryRequest(
            folderId: folderId,
            name: "Chair & <Table>",
            description: "Quote \"a\" & 'b'",
            assetType: "mesh",
            inventoryType: "mesh",
            expectedUploadCost: 10,
            nextOwnerMask: AssetUploadLogic.fullPermissionsMask
        )
        let xml = String(
            decoding: InventoryUploadLlsdCodec.encodeNewFileAgentInventoryRequest(request),
            as: UTF8.self
        )
        XCTAssertTrue(xml.contains("<key>folder_id</key><uuid>11111111-2222-3333-4444-555555555555</uuid>"))
        XCTAssertTrue(xml.contains("<key>asset_type</key><string>mesh</string>"))
        XCTAssertTrue(xml.contains("<key>inventory_type</key><string>mesh</string>"))
        XCTAssertTrue(xml.contains("<key>expected_upload_cost</key><integer>10</integer>"))
        XCTAssertTrue(xml.contains("<key>next_owner_mask</key><integer>581632</integer>"))
        XCTAssertTrue(xml.contains("<key>everyone_mask</key><integer>0</integer>"))
        XCTAssertTrue(xml.contains("<key>group_mask</key><integer>0</integer>"))
        XCTAssertTrue(xml.contains("Chair &amp; &lt;Table&gt;"))
        XCTAssertTrue(xml.contains("Quote &quot;a&quot; &amp; &apos;b&apos;"))
    }

    func testEncodeUpdateNotecardAgentInventoryRequestContainsItemId() {
        let itemId = UUID(uuidString: "aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee")!
        let xml = String(
            decoding: InventoryUploadLlsdCodec.encodeUpdateNotecardAgentInventoryRequest(itemId: itemId),
            as: UTF8.self
        )
        XCTAssertTrue(xml.contains("<key>item_id</key><uuid>aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee</uuid>"))
    }

    // MARK: - Uploader URL Validation

    func testUploaderUrlValidationEnforcesHttpsAndLocalHttpRules() {
        let httpsUrl = URL(string: "https://sim.secondlife.com/cap/uploader-1")!
        let localHttpUrl = URL(string: "http://127.0.0.1:9000/cap/uploader-1")!
        let localhostHttpUrl = URL(string: "http://localhost:8080/cap/uploader-1")!
        let remoteHttpUrl = URL(string: "http://untrusted.example.com/cap/uploader-1")!
        let fileUrl = URL(string: "file:///etc/passwd")!

        XCTAssertTrue(InventoryUploadLlsdCodec.isAllowedUploadURL(httpsUrl, allowInsecureLocalHttp: false))
        XCTAssertFalse(InventoryUploadLlsdCodec.isAllowedUploadURL(localHttpUrl, allowInsecureLocalHttp: false))
        XCTAssertTrue(InventoryUploadLlsdCodec.isAllowedUploadURL(localHttpUrl, allowInsecureLocalHttp: true))
        XCTAssertTrue(InventoryUploadLlsdCodec.isAllowedUploadURL(localhostHttpUrl, allowInsecureLocalHttp: true))
        XCTAssertFalse(InventoryUploadLlsdCodec.isAllowedUploadURL(remoteHttpUrl, allowInsecureLocalHttp: false))
        XCTAssertFalse(InventoryUploadLlsdCodec.isAllowedUploadURL(remoteHttpUrl, allowInsecureLocalHttp: true))
        XCTAssertFalse(InventoryUploadLlsdCodec.isAllowedUploadURL(fileUrl, allowInsecureLocalHttp: true))

        XCTAssertTrue(InventoryUploadLlsdCodec.allowsLocalHttpFallback(forCapabilityURL: localHttpUrl))
        XCTAssertFalse(InventoryUploadLlsdCodec.allowsLocalHttpFallback(forCapabilityURL: httpsUrl))
        XCTAssertFalse(InventoryUploadLlsdCodec.allowsLocalHttpFallback(forCapabilityURL: remoteHttpUrl))

        let loopbackHttpsUrl = URL(string: "https://127.0.0.1:9000/cap/uploader-1")!
        XCTAssertFalse(
            InventoryUploadLlsdCodec.isAllowedUploadURL(
                loopbackHttpsUrl,
                endpointPolicy: .publicOnly,
                allowInsecureLocalHttp: false
            )
        )
        XCTAssertTrue(
            InventoryUploadLlsdCodec.isAllowedUploadURL(
                loopbackHttpsUrl,
                endpointPolicy: .allowLocal,
                allowInsecureLocalHttp: false
            )
        )
        XCTAssertFalse(
            InventoryUploadLlsdCodec.isAllowedUploadURL(
                remoteHttpUrl,
                endpointPolicy: .allowLocal,
                allowInsecureLocalHttp: true
            )
        )
    }

    func testNewFileAgentInventoryRequestClampsNegativeUploadCost() {
        let request = NewFileAgentInventoryRequest(
            folderId: UUID(),
            name: "Clamped",
            description: "",
            assetType: "texture",
            inventoryType: "texture",
            expectedUploadCost: -10
        )
        XCTAssertEqual(request.expectedUploadCost, 0)
    }

    // MARK: - Server Error & Response Parsing

    func testParseStep1AndStep2ErrorResponses() {
        let step1Error = Data("""
        <llsd><map>
            <key>state</key><string>error</string>
            <key>message</key><string>Insufficient funds for upload.</string>
        </map></llsd>
        """.utf8)
        XCTAssertEqual(
            InventoryUploadLlsdCodec.parseStep1UploaderResponse(step1Error),
            .failure(.serverError("Insufficient funds for upload."))
        )

        let step1BadUploader = Data("""
        <llsd><map>
            <key>state</key><string>upload</string>
            <key>uploader</key><string>http://evil.example.com/upload</string>
        </map></llsd>
        """.utf8)
        XCTAssertEqual(
            InventoryUploadLlsdCodec.parseStep1UploaderResponse(step1BadUploader, allowInsecureLocalHttp: false),
            .failure(.invalidUploaderUrl)
        )

        let step2Error = Data("""
        <llsd><map>
            <key>state</key><string>error</string>
            <key>error</key><string>Asset storage timeout</string>
        </map></llsd>
        """.utf8)
        XCTAssertEqual(
            InventoryUploadLlsdCodec.parseStep2CompletionResponse(step2Error),
            .failure(.serverError("Asset storage timeout"))
        )

        let step2NullUuid = Data("""
        <llsd><map>
            <key>state</key><string>complete</string>
            <key>new_asset</key><uuid>00000000-0000-0000-0000-000000000000</uuid>
        </map></llsd>
        """.utf8)
        if case .failure(.malformedResponse) = InventoryUploadLlsdCodec.parseStep2CompletionResponse(step2NullUuid) {
            // Expected: null UUID must not be accepted as a valid asset ID.
        } else {
            XCTFail("Expected malformedResponse for null new_asset UUID")
        }

        let malformedXml = Data("not xml at all".utf8)
        if case .failure(.malformedResponse) = InventoryUploadLlsdCodec.parseStep1UploaderResponse(malformedXml) {
            // Expected.
        } else {
            XCTFail("Expected malformedResponse for invalid XML")
        }
    }

    // MARK: - Ephemeral URLSession Configuration

    @MainActor
    func testDefaultUploadClientUsesEphemeralSessionWithoutCacheOrCookies() {
        let store = CommerceInventoryStore()
        let config = store.uploadSessionConfiguration
        XCTAssertNotNil(config)
        XCTAssertNil(config?.urlCache)
        XCTAssertNil(config?.httpCookieStorage)
        XCTAssertEqual(config?.requestCachePolicy, .reloadIgnoringLocalCacheData)
    }

    // MARK: - All Six UploadAssetKind Cases + Local Validation Before Charging

    @MainActor
    func testUploadAssetSupportsAllSixKindsAndSendsPayloadBytes() async throws {
        let expectedAssetId = UUID(uuidString: "12345678-1234-4123-8123-123456789abc")!
        let newItemId = UUID(uuidString: "87654321-4321-4321-8321-cba987654321")!

        let testCases: [(
            kind: UploadAssetKind,
            name: String,
            bytes: Data,
            inspection: AssetInspection?,
            expectedAssetType: String,
            expectedInventoryType: String,
            expectedCost: Int,
            verifyStep2Body: (Data) -> Void
        )] = [
            (
                .mesh,
                "CrateMesh",
                Data([0x01, 0x02, 0x03, 0x04]),
                nil,
                "mesh",
                "mesh",
                0,
                { XCTAssertEqual($0, Data([0x01, 0x02, 0x03, 0x04])) }
            ),
            (
                .image,
                "Logo.png",
                Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]),
                .image(AssetInspection.Image(formatLabel: "PNG", widthPx: 512, heightPx: 512, byteSize: 8, isPowerOfTwo: true)),
                "texture",
                "texture",
                10,
                { XCTAssertEqual($0, Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])) }
            ),
            (
                .animation,
                "Wave.bvh",
                Data("""
                HIERARCHY
                ROOT hip
                {
                    OFFSET 0.0 0.0 0.0
                    CHANNELS 3 Zrotation Xrotation Yrotation
                }
                MOTION
                Frames: 2
                Frame Time: 0.033333
                0.0 0.0 0.0
                15.0 0.0 0.0
                """.utf8),
                nil,
                "animation",
                "animation",
                10,
                { payload in
                    let decoded = try? PoserAnimEncoder.decode(payload)
                    XCTAssertEqual(decoded?.version, 1)
                    XCTAssertEqual(decoded?.subVersion, 0)
                    XCTAssertEqual(decoded?.joints.first?.jointName, "mPelvis")
                }
            ),
            (
                .sound,
                "Chime.ogg",
                Data("OggS\u{00}\u{02}test-ogg-bytes".utf8),
                nil,
                "sound",
                "sound",
                10,
                { XCTAssertTrue($0.starts(with: Data("OggS".utf8))) }
            ),
            (
                .material,
                "Metal.gltf",
                Data("{\"materials\":[{\"name\":\"Steel\",\"pbrMetallicRoughness\":{\"metallicFactor\":1.0}}]}".utf8),
                nil,
                "material",
                "material",
                0,
                { XCTAssertTrue(String(decoding: $0, as: UTF8.self).contains("pbrMetallicRoughness")) }
            ),
            (
                .text,
                "Welcome.txt",
                Data("Hello café ✨".utf8),
                .text(AssetInspection.Text(isLslScript: false, lineCount: 1, charCount: 12, previewSnippet: "Hello café ✨", byteSize: 16)),
                "notecard",
                "notecard",
                0,
                { XCTAssertEqual($0, NotecardEncoder.encodeLindenTextV2("Hello café ✨")) }
            ),
            (
                .text,
                "Greeter.lsl",
                Data("default { state_entry() { llSay(0, \"Hi\"); } }".utf8),
                .text(AssetInspection.Text(isLslScript: true, lineCount: 1, charCount: 45, previewSnippet: "default", byteSize: 45)),
                "lsltext",
                "script",
                0,
                { XCTAssertEqual(String(decoding: $0, as: UTF8.self), "default { state_entry() { llSay(0, \"Hi\"); } }") }
            ),
        ]

        for testCase in testCases {
            let transport = MockCapabilityHTTPTransport { _, callIndex in
                if callIndex == 0 {
                    let step1 = """
                    <?xml version="1.0" encoding="UTF-8"?>
                    <llsd><map>
                        <key>state</key><string>upload</string>
                        <key>uploader</key><string>https://sim.secondlife.com/cap/uploader-\(testCase.expectedAssetType)</string>
                        <key>upload_price</key><integer>\(testCase.expectedCost)</integer>
                    </map></llsd>
                    """
                    return (Data(step1.utf8), 200)
                }
                let step2 = """
                <?xml version="1.0" encoding="UTF-8"?>
                <llsd><map>
                    <key>state</key><string>complete</string>
                    <key>new_asset</key><uuid>\(expectedAssetId.uuidString.lowercased())</uuid>
                    <key>new_inventory_item</key><uuid>\(newItemId.uuidString.lowercased())</uuid>
                </map></llsd>
                """
                return (Data(step2.utf8), 200)
            }

            let store = CommerceInventoryStore(uploadTransport: transport)
            store.bindSession(gridKey: "agni", name: "Tester Resident", agentId: UUID())
            store.applyCapabilities([
                "NewFileAgentInventory": "https://sim.secondlife.com/cap/newfile",
            ])

            var reportedPrice: Int?
            let returnedAssetId = try await store.uploadAsset(
                kind: testCase.kind,
                name: testCase.name,
                description: "Uploaded in test",
                bytes: testCase.bytes,
                inspection: testCase.inspection,
                onServerUploadPrice: { price in
                    reportedPrice = price
                }
            )

            XCTAssertEqual(returnedAssetId, expectedAssetId)
            XCTAssertEqual(reportedPrice, testCase.expectedCost)
            XCTAssertEqual(transport.requests.count, 2)

            let step1Req = transport.requests[0]
            XCTAssertEqual(step1Req.method, "POST")
            XCTAssertEqual(step1Req.url, "https://sim.secondlife.com/cap/newfile")
            XCTAssertEqual(step1Req.contentType, "application/llsd+xml")
            XCTAssertEqual(step1Req.cachePolicy, .reloadIgnoringLocalCacheData)
            let step1Xml = String(decoding: step1Req.body, as: UTF8.self)
            XCTAssertTrue(step1Xml.contains("<key>asset_type</key><string>\(testCase.expectedAssetType)</string>"))
            XCTAssertTrue(step1Xml.contains("<key>inventory_type</key><string>\(testCase.expectedInventoryType)</string>"))
            XCTAssertTrue(step1Xml.contains("<key>expected_upload_cost</key><integer>\(testCase.expectedCost)</integer>"))

            let step2Req = transport.requests[1]
            XCTAssertEqual(step2Req.method, "POST")
            XCTAssertEqual(step2Req.url, "https://sim.secondlife.com/cap/uploader-\(testCase.expectedAssetType)")
            XCTAssertEqual(step2Req.contentType, "application/octet-stream")
            testCase.verifyStep2Body(step2Req.body)
        }
    }

    @MainActor
    func testInvalidPayloadFailsLocallyWithoutChargingOrSendingHttp() async {
        let transport = MockCapabilityHTTPTransport { _, _ in
            XCTFail("HTTP transport must not be called when local validation fails")
            return (Data(), 500)
        }
        let store = CommerceInventoryStore(uploadTransport: transport)
        store.bindSession(gridKey: "agni", name: "Tester Resident", agentId: UUID())
        store.applyCapabilities([
            "NewFileAgentInventory": "https://sim.secondlife.com/cap/newfile",
        ])

        do {
            _ = try await store.uploadAsset(
                kind: .material,
                name: "Broken.json",
                description: "",
                bytes: Data("not json".utf8)
            )
            XCTFail("Expected invalidPayload error")
        } catch let error as AssetUploadBridgeError {
            if case .invalidPayload = error {
                // Expected.
            } else {
                XCTFail("Unexpected error: \(error)")
            }
        } catch {
            XCTFail("Unexpected error type: \(error)")
        }

        do {
            _ = try await store.uploadAsset(
                kind: .sound,
                name: "BadAudio.bin",
                description: "",
                bytes: Data([0x00, 0x01, 0x02, 0x03])
            )
            XCTFail("Expected invalidPayload error for unrecognized audio header")
        } catch let error as AssetUploadBridgeError {
            if case .invalidPayload = error {
                // Expected.
            } else {
                XCTFail("Unexpected error: \(error)")
            }
        } catch {
            XCTFail("Unexpected error type: \(error)")
        }

        XCTAssertTrue(transport.requests.isEmpty)
    }

    // MARK: - Notecard Save & Create Flows

    @MainActor
    func testSaveNotecardTextUsesUpdateNotecardAgentInventoryAndLindenTextV2() async throws {
        let itemId = UUID(uuidString: "aaaaaaaa-1111-4222-8333-444444444444")!
        let parentId = UUID(uuidString: "bbbbbbbb-1111-4222-8333-444444444444")!
        let newAssetId = UUID(uuidString: "cccccccc-1111-4222-8333-444444444444")!

        let transport = MockCapabilityHTTPTransport { _, callIndex in
            if callIndex == 0 {
                let step1 = """
                <llsd><map>
                    <key>state</key><string>upload</string>
                    <key>uploader</key><string>https://sim.secondlife.com/cap/notecard-uploader</string>
                </map></llsd>
                """
                return (Data(step1.utf8), 200)
            }
            let step2 = """
            <llsd><map>
                <key>state</key><string>complete</string>
                <key>new_asset</key><uuid>\(newAssetId.uuidString.lowercased())</uuid>
            </map></llsd>
            """
            return (Data(step2.utf8), 200)
        }

        let store = CommerceInventoryStore(uploadTransport: transport)
        store.bindSession(gridKey: "agni", name: "Tester Resident", agentId: UUID())
        store.applyCapabilities([
            "UpdateNotecardAgentInventory": "https://sim.secondlife.com/cap/update-notecard",
        ])

        XCTAssertEqual(
            store.updateNotecardAgentInventoryCapUrl,
            "https://sim.secondlife.com/cap/update-notecard"
        )
        XCTAssertTrue(store.hasUpdateNotecardCapability)

        var refreshedFolder: UUID?
        store.onFetchInventoryFolder = { folderId, completion in
            refreshedFolder = folderId
            completion(nil)
        }

        let item = InventoryItemInfo(
            id: itemId,
            parentId: parentId,
            name: "Rules",
            assetType: InventoryActionLogic.assetNotecard,
            description: "",
            assetId: UUID()
        )
        let plainContext = NotecardEmbeddedItemsPolicy.EditContext(
            itemId: itemId.uuidString,
            parsed: NotecardParser.ParsedNotecard(bodyText: "")
        )
        try await store.saveNotecardText(
            item: item,
            body: "Line 1\r\nCafé ✨",
            editContext: plainContext
        )

        XCTAssertEqual(transport.requests.count, 2)
        XCTAssertEqual(transport.requests[0].url, "https://sim.secondlife.com/cap/update-notecard")
        let step1Xml = String(decoding: transport.requests[0].body, as: UTF8.self)
        XCTAssertTrue(step1Xml.contains("<key>item_id</key><uuid>\(itemId.uuidString.lowercased())</uuid>"))

        XCTAssertEqual(transport.requests[1].url, "https://sim.secondlife.com/cap/notecard-uploader")
        XCTAssertEqual(
            transport.requests[1].body,
            Data(NotecardParser.encodeLindenNotecard("Line 1\r\nCafé ✨"))
        )
        XCTAssertEqual(refreshedFolder, parentId)
    }

    @MainActor
    func testUpdateNotecardAgentInventoryPreservesEmbeddedItemsBlockVerbatim() async throws {
        let itemId = UUID(uuidString: "aaaaaaaa-1111-4222-8333-444444444444")!
        let parentId = UUID(uuidString: "bbbbbbbb-1111-4222-8333-444444444444")!
        let newAssetId = UUID(uuidString: "cccccccc-1111-4222-8333-444444444444")!
        let block = Array((
            "LLEmbeddedItems version 1\n{\ncount 1\n{\n"
                + "ext char index 0\ninv_item\t0\n\t{\n"
                + "\tname\tHome Landmark|\n\t}\n}\n}"
        ).utf8)

        let transport = MockCapabilityHTTPTransport { _, callIndex in
            if callIndex == 0 {
                let step1 = """
                <llsd><map>
                    <key>state</key><string>upload</string>
                    <key>uploader</key><string>https://sim.secondlife.com/cap/notecard-uploader</string>
                </map></llsd>
                """
                return (Data(step1.utf8), 200)
            }
            let step2 = """
            <llsd><map>
                <key>state</key><string>complete</string>
                <key>new_asset</key><uuid>\(newAssetId.uuidString.lowercased())</uuid>
            </map></llsd>
            """
            return (Data(step2.utf8), 200)
        }

        let store = CommerceInventoryStore(uploadTransport: transport)
        store.bindSession(gridKey: "agni", name: "Tester Resident", agentId: UUID())
        store.applyCapabilities([
            "UpdateNotecardAgentInventory": "https://sim.secondlife.com/cap/update-notecard",
        ])

        let item = InventoryItemInfo(
            id: itemId,
            parentId: parentId,
            name: "Landmarks",
            assetType: InventoryActionLogic.assetNotecard,
            description: "",
            assetId: UUID()
        )
        let originalWire = NotecardParser.encodeLindenNotecard(
            "Old body",
            embeddedItemsBlock: block
        )
        let editContext = NotecardEmbeddedItemsPolicy.EditContext(
            itemId: itemId.uuidString,
            parsed: NotecardParser.parse(originalWire)
        )

        try await store.saveNotecardText(
            item: item,
            body: "Updated body",
            editContext: editContext
        )

        XCTAssertEqual(transport.requests.count, 2)
        XCTAssertEqual(
            transport.requests[1].body,
            Data(NotecardParser.encodeLindenNotecard("Updated body", embeddedItemsBlock: block))
        )
        let reparsed = NotecardParser.parse(Array(transport.requests[1].body))
        XCTAssertEqual(reparsed.bodyText, "Updated body")
        XCTAssertEqual(reparsed.embeddedItemsBlock, block)
        XCTAssertEqual(reparsed.embeddedItemCount, 1)
    }

    @MainActor
    func testCreateNotecardUsesNewFileAgentInventoryZeroCostAndRefreshesFolder() async throws {
        let folderId = UUID(uuidString: "dddddddd-1111-4222-8333-444444444444")!
        let newAssetId = UUID(uuidString: "eeeeeeee-1111-4222-8333-444444444444")!

        let transport = MockCapabilityHTTPTransport { _, callIndex in
            if callIndex == 0 {
                let step1 = """
                <llsd><map>
                    <key>state</key><string>upload</string>
                    <key>uploader</key><string>https://sim.secondlife.com/cap/create-nc-uploader</string>
                    <key>upload_price</key><integer>0</integer>
                </map></llsd>
                """
                return (Data(step1.utf8), 200)
            }
            let step2 = """
            <llsd><map>
                <key>state</key><string>complete</string>
                <key>new_asset</key><uuid>\(newAssetId.uuidString.lowercased())</uuid>
            </map></llsd>
            """
            return (Data(step2.utf8), 200)
        }

        let store = CommerceInventoryStore(uploadTransport: transport)
        store.bindSession(gridKey: "agni", name: "Tester Resident", agentId: UUID())
        store.applyCapabilities([
            "NewFileAgentInventory": "https://sim.secondlife.com/cap/newfile",
        ])

        var refreshedFolder: UUID?
        store.onFetchInventoryFolder = { id, completion in
            refreshedFolder = id
            completion(nil)
        }

        try await store.createNotecard(folderId: folderId, name: "  My Note  ", body: "Hello world")

        XCTAssertEqual(transport.requests.count, 2)
        let step1Xml = String(decoding: transport.requests[0].body, as: UTF8.self)
        XCTAssertTrue(step1Xml.contains("<key>folder_id</key><uuid>\(folderId.uuidString.lowercased())</uuid>"))
        XCTAssertTrue(step1Xml.contains("<key>asset_type</key><string>notecard</string>"))
        XCTAssertTrue(step1Xml.contains("<key>inventory_type</key><string>notecard</string>"))
        XCTAssertTrue(step1Xml.contains("<key>expected_upload_cost</key><integer>0</integer>"))
        XCTAssertTrue(step1Xml.contains("<key>name</key><string>My Note</string>"))
        XCTAssertEqual(transport.requests[1].body, NotecardEncoder.encodeLindenTextV2("Hello world"))
        XCTAssertEqual(refreshedFolder, folderId)
    }

    @MainActor
    func testMissingCapabilitiesSurfaceCapabilitySpecificErrorsAndUnpackGate() async {
        let store = CommerceInventoryStore()
        store.bindSession(gridKey: "agni", name: "Tester Resident", agentId: UUID())
        store.applyCapabilities([:])

        XCTAssertFalse(store.supportsQuickUnpack)
        XCTAssertNil(store.updateNotecardAgentInventoryCapUrl)
        XCTAssertFalse(store.hasUpdateNotecardCapability)
        XCTAssertFalse(store.hasUploadCapability)

        let item = InventoryItemInfo(
            id: UUID(),
            parentId: UUID(),
            name: "Note",
            assetType: InventoryActionLogic.assetNotecard,
            description: "",
            assetId: UUID()
        )

        do {
            try await store.saveNotecardText(item: item, body: "Hi")
            XCTFail("Expected noUpdateNotecardCap")
        } catch let error as InventoryBridgeError {
            XCTAssertEqual(error, .noUpdateNotecardCap)
            XCTAssertTrue(error.localizedDescription.contains("UpdateNotecardAgentInventory"))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        do {
            try await store.createNotecard(folderId: UUID(), name: "New", body: "Hi")
            XCTFail("Expected noNewFileAgentInventoryCap")
        } catch let error as InventoryBridgeError {
            XCTAssertEqual(error, .noNewFileAgentInventoryCap)
            XCTAssertTrue(error.localizedDescription.contains("NewFileAgentInventory"))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        do {
            _ = try await store.uploadAsset(
                kind: .text,
                name: "Doc.txt",
                description: "",
                bytes: Data("Hello".utf8)
            )
            XCTFail("Expected noUploadCapability")
        } catch let error as AssetUploadBridgeError {
            XCTAssertEqual(error, .noUploadCapability)
            XCTAssertTrue(error.localizedDescription.contains("NewFileAgentInventory"))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    @MainActor
    func testRequestTextureUploadQuoteNoSession() async {
        let store = CommerceInventoryStore()
        do {
            _ = try await store.requestTextureUploadQuote(
                name: "Studio Texture"
            )
            XCTFail("Expected noSession")
        } catch let error as AssetUploadBridgeError {
            XCTAssertEqual(error, .noSession)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
        // Default description matches Android's session
        // seam; the wizard passes "Uploaded from <plan>".
        do {
            _ = try await store.requestTextureUploadQuote(
                name: "A", description: "Uploaded from Forge"
            )
            XCTFail("Expected noSession")
        } catch let error as AssetUploadBridgeError {
            XCTAssertEqual(error, .noSession)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    @MainActor
    func testQuoteStudioPlanLocalTexturesEmptyPlan() async throws {
        let store = CommerceInventoryStore()
        guard case .success(let plan) = StudioPlanCodec.parse(
            #"{"prims":[{}]}"#
        ) else {
            XCTFail("decode failed")
            return
        }
        // No referenced local textures: no quote call, so
        // no session is needed and the summary is empty.
        let summary = try await store
            .quoteStudioPlanLocalTextures(plan: plan)
        XCTAssertEqual(summary, StudioPlanTextureQuoteSummary(
            quotesByLocalId: [:], totalUploadPrice: 0,
            missingPayloadIds: []
        ))
        XCTAssertEqual(
            UploadAssetKind.image.expectedUploadCostLinden, 10
        )
        XCTAssertEqual(UploadAssetKind.image.defaultFolderType, 0)
    }

    func testUploadClientAttachesRedirectDelegateAndMapsEndpointBlockedError() async {
        let client = InventoryCapabilityUploadClient()
        XCTAssertEqual((client.sessionDelegate as? EndpointPolicyRedirectDelegate)?.policy, .publicOnly)

        client.updateEndpointSecurityPolicy(.allowLocal)
        XCTAssertEqual((client.sessionDelegate as? EndpointPolicyRedirectDelegate)?.policy, .allowLocal)

        client.resetEndpointSecurityPolicy(to: .publicOnly)
        XCTAssertEqual((client.sessionDelegate as? EndpointPolicyRedirectDelegate)?.policy, .publicOnly)

        let blockingTransport = MockCapabilityHTTPTransport { _, _ in
            throw EndpointBlockedError("Redirect blocked by EndpointSecurityPolicy")
        }
        let guardedClient = InventoryCapabilityUploadClient(transport: blockingTransport)
        let request = NewFileAgentInventoryRequest(
            folderId: UUID(),
            name: "Probe.txt",
            description: "",
            assetType: "notecard",
            inventoryType: "notecard",
            expectedUploadCost: 0
        )

        do {
            _ = try await guardedClient.uploadNewFileAgentInventory(
                capUrl: "https://sim.secondlife.com/cap/newfile",
                request: request,
                payload: Data("hello".utf8),
                endpointPolicy: .publicOnly
            )
            XCTFail("Expected blockedBySecurityPolicy error")
        } catch let error as AssetUploadBridgeError {
            XCTAssertEqual(error, .blockedBySecurityPolicy("Redirect blocked by EndpointSecurityPolicy"))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }
}
