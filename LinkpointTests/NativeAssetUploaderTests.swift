// Unit tests for the native Swift two-step NewFileAgentInventory asset uploader:
// LLSD XML quote encoding, binary upload, folder refresh, HTTPS scheme validation,
// error mapping, raw .bvh/.wav gating, and J2K image transcoding across all six
// UploadAssetKind values.

import Foundation
import XCTest
#if canImport(CoreGraphics)
    import CoreGraphics
#endif
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
#if canImport(ImageIO)
    import ImageIO
#endif
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

private final class MockAssetUploadURLProtocol: URLProtocol {
    struct CapturedRequest {
        let url: URL?
        let method: String?
        let headers: [String: String]
        let body: Data
    }

    private static let lock = NSLock()
    private static var requestHandler: ((CapturedRequest) throws -> (HTTPURLResponse, Data))?

    static func setHandler(_ handler: ((CapturedRequest) throws -> (HTTPURLResponse, Data))?) {
        lock.lock()
        requestHandler = handler
        lock.unlock()
    }

    override static func canInit(with request: URLRequest) -> Bool {
        true
    }

    override static func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        Self.lock.lock()
        let handler = Self.requestHandler
        Self.lock.unlock()

        guard let handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }

        let captured = CapturedRequest(
            url: request.url,
            method: request.httpMethod,
            headers: request.allHTTPHeaderFields ?? [:],
            body: Self.extractBody(from: request)
        )

        do {
            let (response, data) = try handler(captured)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}

    private static func extractBody(from request: URLRequest) -> Data {
        if let body = request.httpBody {
            return body
        }
        guard let stream = request.httpBodyStream else {
            return Data()
        }
        stream.open()
        defer { stream.close() }
        var result = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count > 0 {
                result.append(buffer, count: count)
            } else {
                break
            }
        }
        return result
    }
}

@MainActor
final class NativeAssetUploaderTests: XCTestCase {
    private let defaultCapURL = "https://sim.secondlife.com/cap/new-file-agent-inventory"
    private let defaultUploaderURL = "https://sim.secondlife.com/cap/one-time-uploader-abc"

    override func tearDown() {
        MockAssetUploadURLProtocol.setHandler(nil)
        super.tearDown()
    }

    private func makeMockSession() -> URLSession {
        let config = NotecardFetchSession.makeConfiguration()
        config.protocolClasses = [MockAssetUploadURLProtocol.self]
        return URLSession(configuration: config)
    }

    private func makeConnectedStore(
        capURL: String? = nil,
        folderTypeDefault: Int? = nil,
        folderId: UUID? = nil,
        endpointSecurityPolicy: EndpointSecurityPolicy = .publicOnly
    ) -> CommerceInventoryStore {
        let store = CommerceInventoryStore()
        store.bindSession(
            gridKey: "agni",
            name: "Creator Resident",
            agentId: UUID(),
            endpointSecurityPolicy: endpointSecurityPolicy
        )
        if let capURL {
            store.applyCapabilities(["NewFileAgentInventory": capURL])
        }
        let rootId = UUID(uuidString: "00000000-0000-0000-0000-000000000010")!
        var folders: [UUID: InventoryFolderInfo] = [
            rootId: InventoryFolderInfo(id: rootId, parentId: nil, name: "My Inventory", typeDefault: 8, version: 1),
        ]
        if let folderTypeDefault, let folderId {
            folders[folderId] = InventoryFolderInfo(
                id: folderId,
                parentId: rootId,
                name: "Target Folder",
                typeDefault: folderTypeDefault,
                version: 1
            )
        }
        store.applyInventorySnapshot(InventorySnapshot(rootId: rootId, folders: folders, items: [:]))
        return store
    }

    private func makeHttpResponse(url: URL, statusCode: Int) -> HTTPURLResponse {
        HTTPURLResponse(
            url: url,
            statusCode: statusCode,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/llsd+xml"]
        )!
    }

    private func makeQuoteXml(uploader: String, uploadPrice: Int) -> Data {
        Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <llsd><map>
            <key>state</key><string>upload</string>
            <key>uploader</key><string>\(uploader)</string>
            <key>upload_price</key><integer>\(uploadPrice)</integer>
        </map></llsd>
        """.utf8)
    }

    private func makeCompleteXml(assetId: UUID, itemId: UUID) -> Data {
        Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <llsd><map>
            <key>state</key><string>complete</string>
            <key>new_asset</key><uuid>\(assetId.uuidString.lowercased())</uuid>
            <key>new_inventory_item</key><uuid>\(itemId.uuidString.lowercased())</uuid>
        </map></llsd>
        """.utf8)
    }

    private func makeValidJ2cCodestream(width: Int = 64, height: Int = 64) -> Data {
        var bytes = Data([0xFF, 0x4F, 0xFF, 0x51, 0x00, 0x2F, 0x00, 0x00])
        func appendBE32(_ value: UInt32) {
            bytes.append(UInt8((value >> 24) & 0xFF))
            bytes.append(UInt8((value >> 16) & 0xFF))
            bytes.append(UInt8((value >> 8) & 0xFF))
            bytes.append(UInt8(value & 0xFF))
        }
        appendBE32(UInt32(width))
        appendBE32(UInt32(height))
        appendBE32(0)
        appendBE32(0)
        bytes.append(contentsOf: [0x01, 0x02, 0x03, 0x04])
        return bytes
    }

    // MARK: - Ephemeral URLSession Configuration

    func testAssetUploadSessionUsesEphemeralNoCacheConfiguration() {
        let store = CommerceInventoryStore()
        let config = store.assetUploadSessionConfiguration
        XCTAssertNil(config.urlCache)
        XCTAssertNil(config.httpCookieStorage)
        XCTAssertEqual(config.requestCachePolicy, .reloadIgnoringLocalCacheData)
    }

    // MARK: - All Six UploadAssetKind Values (Step 1 + Step 2 + Folder Refresh)

    func testTwoStepUploadAcrossAllSixUploadAssetKinds() async throws {
        struct UploadCase {
            let kind: UploadAssetKind
            let fileName: String
            let payload: Data
            let inspection: AssetInspection?
            let expectedAssetType: String
            let expectedInventoryType: String
            let expectedCost: Int
        }

        let j2cBytes = makeValidJ2cCodestream(width: 128, height: 128)
        let animBytes = Data([0x01, 0x00, 0x00, 0x00, 0x03, 0x00, 0x00, 0x00, 0x00, 0x00, 0x80, 0x3F])
        let oggBytes = Data("OggS\u{00}\u{02}mock-vorbis-stream".utf8)
        let materialBytes = Data(#"{"materials":[{"name":"Gold","pbrMetallicRoughness":{"metallicFactor":1.0}}]}"#.utf8)
        let notecardBytes = Data("Hello Second Life notecard".utf8)
        let scriptBytes = Data("default { state_entry() { llSay(0, \"Hi\"); } }".utf8)

        let cases: [UploadCase] = [
            UploadCase(
                kind: .mesh,
                fileName: "crate.glb",
                payload: Data([0x4C, 0x4C, 0x4D, 0x45, 0x53, 0x48]),
                inspection: nil,
                expectedAssetType: "mesh",
                expectedInventoryType: "mesh",
                expectedCost: 10
            ),
            UploadCase(
                kind: .image,
                fileName: "albedo.j2c",
                payload: j2cBytes,
                inspection: .image(AssetUploadLogic.inspectImage(
                    bytes: j2cBytes,
                    fileName: "albedo.j2c",
                    widthPx: 128,
                    heightPx: 128
                )),
                expectedAssetType: "texture",
                expectedInventoryType: "texture",
                expectedCost: 10
            ),
            UploadCase(
                kind: .animation,
                fileName: "wave.anim",
                payload: animBytes,
                inspection: .animation(AssetUploadLogic.inspectAnimation(bytes: animBytes, fileName: "wave.anim")),
                expectedAssetType: "animation",
                expectedInventoryType: "animation",
                expectedCost: 10
            ),
            UploadCase(
                kind: .sound,
                fileName: "chime.ogg",
                payload: oggBytes,
                inspection: .sound(AssetUploadLogic.inspectSound(bytes: oggBytes, fileName: "chime.ogg")),
                expectedAssetType: "sound",
                expectedInventoryType: "sound",
                expectedCost: 10
            ),
            UploadCase(
                kind: .material,
                fileName: "gold.gltf",
                payload: materialBytes,
                inspection: .material(try AssetUploadLogic.inspectMaterial(bytes: materialBytes)),
                expectedAssetType: "material",
                expectedInventoryType: "material",
                expectedCost: 0
            ),
            UploadCase(
                kind: .text,
                fileName: "readme.txt",
                payload: notecardBytes,
                inspection: .text(AssetUploadLogic.inspectText(bytes: notecardBytes, fileName: "readme.txt")),
                expectedAssetType: "notecard",
                expectedInventoryType: "notecard",
                expectedCost: 0
            ),
            UploadCase(
                kind: .text,
                fileName: "greeter.lsl",
                payload: scriptBytes,
                inspection: .text(AssetUploadLogic.inspectText(bytes: scriptBytes, fileName: "greeter.lsl")),
                expectedAssetType: "lsltext",
                expectedInventoryType: "script",
                expectedCost: 0
            ),
        ]

        let session = makeMockSession()
        let nextOwnerMask = AssetUploadLogic.nextOwnerPermissionsMask(modify: true, copy: true, transfer: false)

        for testCase in cases {
            let folderId = UUID()
            let returnedAssetId = UUID()
            let returnedItemId = UUID()
            let store = makeConnectedStore(
                capURL: defaultCapURL,
                folderTypeDefault: testCase.kind.defaultFolderType,
                folderId: folderId
            )

            var refreshedFolderIds: [UUID] = []
            store.onFetchInventoryFolder = { id, completion in
                refreshedFolderIds.append(id)
                completion(nil)
            }

            var capturedRequests: [MockAssetUploadURLProtocol.CapturedRequest] = []
            MockAssetUploadURLProtocol.setHandler { request in
                capturedRequests.append(request)
                let url = request.url ?? URL(string: self.defaultCapURL)!
                if capturedRequests.count == 1 {
                    return (
                        self.makeHttpResponse(url: url, statusCode: 200),
                        self.makeQuoteXml(uploader: self.defaultUploaderURL, uploadPrice: testCase.expectedCost)
                    )
                }
                return (
                    self.makeHttpResponse(url: url, statusCode: 200),
                    self.makeCompleteXml(assetId: returnedAssetId, itemId: returnedItemId)
                )
            }

            let assetId = try await store.uploadAsset(
                kind: testCase.kind,
                name: "Asset & <\(testCase.kind.rawValue)>",
                description: "Uploaded in test",
                bytes: testCase.payload,
                nextOwnerMask: nextOwnerMask,
                targetFolderId: nil,
                inspection: testCase.inspection,
                fileName: testCase.fileName,
                urlSession: session
            )

            XCTAssertEqual(assetId, returnedAssetId, "kind=\(testCase.kind.rawValue)")
            XCTAssertEqual(capturedRequests.count, 2, "Expected Step 1 + Step 2 for \(testCase.kind.rawValue)")
            XCTAssertEqual(refreshedFolderIds, [folderId], "Expected folder refresh for \(testCase.kind.rawValue)")

            // Verify Step 1 LLSD XML quote request.
            let step1 = capturedRequests[0]
            XCTAssertEqual(step1.url?.absoluteString, defaultCapURL)
            XCTAssertEqual(step1.method, "POST")
            XCTAssertEqual(step1.headers["Content-Type"], SnapshotLlsdCodec.llsdXmlContentType)
            let xml = String(decoding: step1.body, as: UTF8.self)
            XCTAssertTrue(xml.contains("<key>folder_id</key><uuid>\(folderId.uuidString.lowercased())</uuid>"))
            XCTAssertTrue(xml.contains("<key>asset_type</key><string>\(testCase.expectedAssetType)</string>"))
            XCTAssertTrue(xml.contains("<key>inventory_type</key><string>\(testCase.expectedInventoryType)</string>"))
            XCTAssertTrue(xml.contains("<key>next_owner_mask</key><integer>\(nextOwnerMask)</integer>"))
            XCTAssertTrue(xml.contains("<key>expected_upload_cost</key><integer>\(testCase.expectedCost)</integer>"))
            XCTAssertTrue(xml.contains("Asset &amp; &lt;\(testCase.kind.rawValue)&gt;"))

            // Verify Step 2 binary payload upload.
            let step2 = capturedRequests[1]
            XCTAssertEqual(step2.url?.absoluteString, defaultUploaderURL)
            XCTAssertEqual(step2.method, "POST")
            XCTAssertEqual(step2.headers["Content-Type"], SnapshotLlsdCodec.octetStreamContentType)
            XCTAssertEqual(step2.body, testCase.payload)
        }
    }

    // MARK: - Explicit Two-Step Quote & Fee Confirmation

    func testStep1QuoteDoesNotExecuteStep2UntilConfirmed() async throws {
        let folderId = UUID()
        let returnedAssetId = UUID()
        let returnedItemId = UUID()
        let store = makeConnectedStore(capURL: defaultCapURL, folderTypeDefault: 49, folderId: folderId)
        let session = makeMockSession()

        var refreshedFolders: [UUID] = []
        store.onFetchInventoryFolder = { id, completion in
            refreshedFolders.append(id)
            completion(nil)
        }

        var requestCount = 0
        MockAssetUploadURLProtocol.setHandler { request in
            requestCount += 1
            let url = request.url ?? URL(string: self.defaultCapURL)!
            if requestCount == 1 {
                return (
                    self.makeHttpResponse(url: url, statusCode: 200),
                    self.makeQuoteXml(uploader: self.defaultUploaderURL, uploadPrice: 15)
                )
            }
            return (
                self.makeHttpResponse(url: url, statusCode: 200),
                self.makeCompleteXml(assetId: returnedAssetId, itemId: returnedItemId)
            )
        }

        let quote = try await store.requestAssetUploadQuote(
            kind: .mesh,
            name: "Chair",
            description: "Mesh test",
            targetFolderId: folderId,
            fileName: "chair.glb",
            rawBytes: Data([0x01, 0x02, 0x03]),
            urlSession: session
        )

        XCTAssertEqual(requestCount, 1)
        XCTAssertEqual(quote.uploadPrice, 15)
        XCTAssertEqual(quote.uploaderURL.absoluteString, defaultUploaderURL)
        XCTAssertTrue(refreshedFolders.isEmpty)
        XCTAssertTrue(AssetUploadLogic.requiresFeeConfirmation(quotedPrice: 15, expectedPrice: 10))
        XCTAssertTrue(AssetUploadLogic.requiresFeeConfirmation(quotedPrice: 10, expectedPrice: 10))
        XCTAssertTrue(AssetUploadLogic.requiresFeeConfirmation(quotedPrice: 0, expectedPrice: 10))
        XCTAssertFalse(AssetUploadLogic.requiresFeeConfirmation(quotedPrice: 0, expectedPrice: 0))

        let completion = try await store.confirmAssetUpload(
            quote: quote,
            payload: Data([0x01, 0x02, 0x03]),
            urlSession: session
        )

        XCTAssertEqual(requestCount, 2)
        XCTAssertEqual(completion.assetId, returnedAssetId)
        XCTAssertEqual(completion.inventoryItemId, returnedItemId)
        XCTAssertEqual(refreshedFolders, [folderId])
    }

    // MARK: - HTTPS Scheme Validation

    func testHttpsCapabilityRejectsInsecureHttpUploaderURL() async {
        let store = makeConnectedStore(capURL: defaultCapURL)
        let session = makeMockSession()

        var requestCount = 0
        MockAssetUploadURLProtocol.setHandler { request in
            requestCount += 1
            let url = request.url ?? URL(string: self.defaultCapURL)!
            return (
                self.makeHttpResponse(url: url, statusCode: 200),
                self.makeQuoteXml(uploader: "http://sim.secondlife.com/cap/insecure-upload", uploadPrice: 10)
            )
        }

        do {
            _ = try await store.uploadAsset(
                kind: .text,
                name: "Note",
                description: "Desc",
                bytes: Data("Hello".utf8),
                urlSession: session
            )
            XCTFail("Expected invalidUploaderURL error")
        } catch let error as AssetUploadBridgeError {
            XCTAssertEqual(error, .invalidUploaderURL)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
        XCTAssertEqual(requestCount, 1, "Step 2 must not execute when uploader URL fails HTTPS validation")
    }

    func testLocalHttpCapabilityAllowsLocalHttpUploaderURL() async throws {
        let localCap = "http://127.0.0.1:9000/cap/new-file"
        let localUploader = "http://127.0.0.1:9000/cap/upload-1"
        let assetId = UUID()
        let itemId = UUID()
        let store = makeConnectedStore(capURL: localCap, endpointSecurityPolicy: .allowLocal)
        let session = makeMockSession()

        var step = 0
        MockAssetUploadURLProtocol.setHandler { request in
            step += 1
            let url = request.url ?? URL(string: localCap)!
            if step == 1 {
                return (
                    self.makeHttpResponse(url: url, statusCode: 200),
                    self.makeQuoteXml(uploader: localUploader, uploadPrice: 0)
                )
            }
            return (
                self.makeHttpResponse(url: url, statusCode: 200),
                self.makeCompleteXml(assetId: assetId, itemId: itemId)
            )
        }

        let uploadedId = try await store.uploadAsset(
            kind: .text,
            name: "Local Note",
            description: "OpenSim test",
            bytes: Data("OpenSim".utf8),
            urlSession: session
        )
        XCTAssertEqual(uploadedId, assetId)
        XCTAssertEqual(step, 2)
    }

    // MARK: - Error Mapping

    func testErrorMappingForSessionCapabilityHttpLlsdAndSimulatorErrors() async {
        let session = makeMockSession()

        // 1. Disconnected session
        let disconnectedStore = CommerceInventoryStore()
        do {
            _ = try await disconnectedStore.uploadAsset(
                kind: .text,
                name: "Note",
                description: "Desc",
                bytes: Data("Hi".utf8),
                urlSession: session
            )
            XCTFail("Expected noSession")
        } catch let error as AssetUploadBridgeError {
            XCTAssertEqual(error, .noSession)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        // 2. Missing capability
        let noCapStore = makeConnectedStore(capURL: nil)
        do {
            _ = try await noCapStore.uploadAsset(
                kind: .text,
                name: "Note",
                description: "Desc",
                bytes: Data("Hi".utf8),
                urlSession: session
            )
            XCTFail("Expected noUploadCapability")
        } catch let error as AssetUploadBridgeError {
            XCTAssertEqual(error, .noUploadCapability)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        // 3. Invalid capability URL scheme (filtered out at capability ingestion)
        let badCapStore = makeConnectedStore(capURL: "ftp://bad.example.com/cap")
        XCTAssertNil(badCapStore.uploadCapabilityUrl)
        do {
            _ = try await badCapStore.uploadAsset(
                kind: .text,
                name: "Note",
                description: "Desc",
                bytes: Data("Hi".utf8),
                urlSession: session
            )
            XCTFail("Expected noUploadCapability")
        } catch let error as AssetUploadBridgeError {
            XCTAssertEqual(error, .noUploadCapability)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        let store = makeConnectedStore(capURL: defaultCapURL)

        // 4. Step 1 HTTP 500
        MockAssetUploadURLProtocol.setHandler { request in
            (self.makeHttpResponse(url: request.url!, statusCode: 500), Data())
        }
        do {
            _ = try await store.uploadAsset(
                kind: .text,
                name: "Note",
                description: "Desc",
                bytes: Data("Hi".utf8),
                urlSession: session
            )
            XCTFail("Expected httpStatus(500)")
        } catch let error as AssetUploadBridgeError {
            XCTAssertEqual(error, .httpStatus(500))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        // 5. Step 1 simulator error message
        MockAssetUploadURLProtocol.setHandler { request in
            let xml = Data("""
            <llsd><map>
                <key>state</key><string>error</string>
                <key>message</key><string>Insufficient funds</string>
            </map></llsd>
            """.utf8)
            return (self.makeHttpResponse(url: request.url!, statusCode: 200), xml)
        }
        do {
            _ = try await store.uploadAsset(
                kind: .text,
                name: "Note",
                description: "Desc",
                bytes: Data("Hi".utf8),
                urlSession: session
            )
            XCTFail("Expected serverError")
        } catch let error as AssetUploadBridgeError {
            XCTAssertEqual(error, .serverError("Insufficient funds"))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        // 6. Step 2 HTTP 403
        var step = 0
        MockAssetUploadURLProtocol.setHandler { request in
            step += 1
            if step == 1 {
                return (
                    self.makeHttpResponse(url: request.url!, statusCode: 200),
                    self.makeQuoteXml(uploader: self.defaultUploaderURL, uploadPrice: 0)
                )
            }
            return (self.makeHttpResponse(url: request.url!, statusCode: 403), Data())
        }
        do {
            _ = try await store.uploadAsset(
                kind: .text,
                name: "Note",
                description: "Desc",
                bytes: Data("Hi".utf8),
                urlSession: session
            )
            XCTFail("Expected httpStatus(403)")
        } catch let error as AssetUploadBridgeError {
            XCTAssertEqual(error, .httpStatus(403))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        // 7. Step 2 malformed new_asset UUID
        step = 0
        MockAssetUploadURLProtocol.setHandler { request in
            step += 1
            if step == 1 {
                return (
                    self.makeHttpResponse(url: request.url!, statusCode: 200),
                    self.makeQuoteXml(uploader: self.defaultUploaderURL, uploadPrice: 0)
                )
            }
            let badComplete = Data("""
            <llsd><map>
                <key>state</key><string>complete</string>
                <key>new_asset</key><string>not-a-valid-uuid</string>
            </map></llsd>
            """.utf8)
            return (self.makeHttpResponse(url: request.url!, statusCode: 200), badComplete)
        }
        do {
            _ = try await store.uploadAsset(
                kind: .text,
                name: "Note",
                description: "Desc",
                bytes: Data("Hi".utf8),
                urlSession: session
            )
            XCTFail("Expected malformedResponse")
        } catch let error as AssetUploadBridgeError {
            if case .malformedResponse = error {
                // Expected
            } else {
                XCTFail("Expected malformedResponse, got \(error)")
            }
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    // MARK: - Raw .bvh and .wav Format Gating

    func testRawBvhAndWavBlockedBeforeAnyNetworkRequest() async {
        let store = makeConnectedStore(capURL: defaultCapURL)
        let session = makeMockSession()

        var networkCalls = 0
        MockAssetUploadURLProtocol.setHandler { request in
            networkCalls += 1
            return (self.makeHttpResponse(url: request.url!, statusCode: 200), Data())
        }

        let invalidBvhBytes = Data("HIERARCHY\nROOT hip\n{\n}\nMOTION\nFrames: 1\nFrame Time: 0.033\n".utf8)
        let bvhInspection = AssetInspection.animation(
            AssetUploadLogic.inspectAnimation(bytes: invalidBvhBytes, fileName: "dance.bvh")
        )
        XCTAssertNotNil(AssetUploadLogic.unsupportedRawEncodingMessage(
            kind: .animation,
            fileName: "dance.bvh",
            bytes: invalidBvhBytes,
            inspection: bvhInspection
        ))
        XCTAssertFalse(AssetUploadLogic.isReadyForGridUpload(
            kind: .animation,
            meshStage: .noFile,
            inspection: bvhInspection,
            rawBytes: invalidBvhBytes,
            parseError: nil,
            fileName: "dance.bvh"
        ))

        do {
            _ = try await store.requestAssetUploadQuote(
                kind: .animation,
                name: "Dance",
                description: "BVH test",
                inspection: bvhInspection,
                fileName: "dance.bvh",
                rawBytes: invalidBvhBytes,
                urlSession: session
            )
            XCTFail("Expected unsupportedRawEncoding for invalid .bvh")
        } catch let error as AssetUploadBridgeError {
            if case .unsupportedRawEncoding(let message) = error {
                XCTAssertTrue(message.contains(".anim"))
            } else {
                XCTFail("Expected unsupportedRawEncoding, got \(error)")
            }
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        var wavBytes = Data("RIFF".utf8)
        wavBytes.append(contentsOf: [0x24, 0x00, 0x00, 0x00])
        wavBytes.append(Data("WAVE".utf8))
        wavBytes.append(contentsOf: [UInt8](repeating: 0, count: 32))
        let wavInspection = AssetInspection.sound(
            AssetUploadLogic.inspectSound(bytes: wavBytes, fileName: "beep.wav")
        )
        XCTAssertNotNil(AssetUploadLogic.unsupportedRawEncodingMessage(
            kind: .sound,
            fileName: "beep.wav",
            bytes: wavBytes,
            inspection: wavInspection
        ))
        XCTAssertFalse(AssetUploadLogic.isReadyForGridUpload(
            kind: .sound,
            meshStage: .noFile,
            inspection: wavInspection,
            rawBytes: wavBytes,
            parseError: nil,
            fileName: "beep.wav"
        ))

        do {
            _ = try await store.uploadAsset(
                kind: .sound,
                name: "Beep",
                description: "WAV test",
                bytes: wavBytes,
                inspection: wavInspection,
                fileName: "beep.wav",
                urlSession: session
            )
            XCTFail("Expected unsupportedRawEncoding for .wav")
        } catch let error as AssetUploadBridgeError {
            if case .unsupportedRawEncoding(let message) = error {
                XCTAssertTrue(message.contains(".ogg"))
            } else {
                XCTFail("Expected unsupportedRawEncoding, got \(error)")
            }
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        XCTAssertEqual(networkCalls, 0, "Raw .bvh and .wav must fail before any network quote request")

        // Pre-encoded .anim and .ogg are allowed immediately.
        let animBytes = Data([0x01, 0x00, 0x00, 0x00, 0x02, 0x00, 0x00, 0x00, 0x00, 0x00, 0x80, 0x3F])
        XCTAssertNil(AssetUploadLogic.unsupportedRawEncodingMessage(
            kind: .animation,
            fileName: "wave.anim",
            bytes: animBytes
        ))
        XCTAssertTrue(AssetUploadLogic.isReadyForGridUpload(
            kind: .animation,
            meshStage: .noFile,
            inspection: .animation(AssetUploadLogic.inspectAnimation(bytes: animBytes, fileName: "wave.anim")),
            rawBytes: animBytes,
            parseError: nil,
            fileName: "wave.anim"
        ))

        let oggBytes = Data("OggS\u{00}\u{02}audio".utf8)
        XCTAssertNil(AssetUploadLogic.unsupportedRawEncodingMessage(
            kind: .sound,
            fileName: "chime.ogg",
            bytes: oggBytes
        ))
        XCTAssertTrue(AssetUploadLogic.isReadyForGridUpload(
            kind: .sound,
            meshStage: .noFile,
            inspection: .sound(AssetUploadLogic.inspectSound(bytes: oggBytes, fileName: "chime.ogg")),
            rawBytes: oggBytes,
            parseError: nil,
            fileName: "chime.ogg"
        ))
    }

    // MARK: - J2K Passthrough & Non-J2K Image Transcoding

    func testJ2kCodestreamPassthroughPreservesExactBytes() throws {
        let rawJ2c = makeValidJ2cCodestream(width: 256, height: 128)
        let prepared = try AssetUploadLogic.prepareImagePayload(bytes: rawJ2c)
        XCTAssertEqual(prepared.bytes, rawJ2c)
        XCTAssertEqual(prepared.width, 256)
        XCTAssertEqual(prepared.height, 128)
        XCTAssertTrue(SnapshotCaptureLogic.isValidJ2kPayload(
            bytes: prepared.bytes,
            width: prepared.width,
            height: prepared.height
        ))
    }

    #if canImport(ImageIO) && canImport(CoreGraphics)
        func testNonJ2kPngTranscodesToValidPowerOfTwoJ2cCodestream() throws {
            let width = 300
            let height = 180
            let colorSpace = CGColorSpaceCreateDeviceRGB()
            guard let context = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else {
                XCTFail("Could not create test CGContext")
                return
            }
            context.setFillColor(red: 0.2, green: 0.6, blue: 0.9, alpha: 1.0)
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            guard let image = context.makeImage() else {
                XCTFail("Could not create test CGImage")
                return
            }

            let pngData = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(
                pngData as CFMutableData,
                "public.png" as CFString,
                1,
                nil
            ) else {
                XCTFail("Could not create PNG destination")
                return
            }
            CGImageDestinationAddImage(destination, image, nil)
            XCTAssertTrue(CGImageDestinationFinalize(destination))

            let prepared = try AssetUploadLogic.prepareImagePayload(bytes: pngData as Data)
            XCTAssertTrue(AssetUploadLogic.isPowerOfTwo(prepared.width))
            XCTAssertTrue(AssetUploadLogic.isPowerOfTwo(prepared.height))
            XCTAssertLessThanOrEqual(prepared.width, 1024)
            XCTAssertLessThanOrEqual(prepared.height, 1024)
            XCTAssertTrue(SnapshotCaptureLogic.isValidJ2kPayload(
                bytes: prepared.bytes,
                width: prepared.width,
                height: prepared.height
            ))
        }
    #endif
}
