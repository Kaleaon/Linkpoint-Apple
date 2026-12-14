// NewFileAgentInventoryClient.swift — Native Swift two-step HTTP/LLSD client
// for Second Life's `NewFileAgentInventory` capability.
//
// Generalizes `SnapshotLlsdCodec` to support general asset uploads: textures,
// meshes, animations, sounds, materials, LSL scripts, and notecards. Enforces
// `EndpointSecurityPolicy` transport checks on both the capability URL and the
// one-time uploader URL returned in step 1.
//
// Pure Foundation (no UIKit or `linkpoint_base` imports) so `Package.swift`
// compiles and unit-tests it directly on macOS and visionOS targets.

import Foundation
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
#if canImport(FoundationXML)
    import FoundationXML
#endif

/// Quote request payload for step 1 of `NewFileAgentInventory`.
struct NewFileAgentInventoryQuoteRequest: Equatable, Sendable {
    let folderId: UUID
    let name: String
    let description: String
    let assetType: String
    let inventoryType: String
    let expectedUploadCost: Int
    let nextOwnerMask: Int
    let everyoneMask: Int
    let groupMask: Int

    init(
        folderId: UUID,
        name: String,
        description: String,
        assetType: String,
        inventoryType: String,
        expectedUploadCost: Int = 10,
        nextOwnerMask: Int = AssetUploadLogic.fullPermissionsMask,
        everyoneMask: Int = 0,
        groupMask: Int = 0
    ) {
        self.folderId = folderId
        self.name = name
        self.description = description
        self.assetType = assetType
        self.inventoryType = inventoryType
        self.expectedUploadCost = max(expectedUploadCost, 0)
        self.nextOwnerMask = nextOwnerMask
        self.everyoneMask = everyoneMask
        self.groupMask = groupMask
    }
}

/// Parsed response from step 1 (`NewFileAgentInventory` fee quote).
struct NewFileAgentInventoryQuoteResponse: Equatable, Sendable {
    let uploaderURL: URL
    let uploadPrice: Int
}

/// Parsed response from step 2 (one-time uploader confirmation).
struct NewFileAgentInventoryConfirmResponse: Equatable, Sendable {
    let assetId: UUID
    let inventoryItemId: UUID?
}

/// Pure-Swift LLSD XML codec for general `NewFileAgentInventory` asset uploads.
enum NewFileAgentInventoryLlsdCodec {
    static let llsdXmlContentType = "application/llsd+xml"
    static let octetStreamContentType = "application/octet-stream"

    /// Supported Second Life `asset_type` values for `NewFileAgentInventory`.
    static let supportedAssetTypes: Set<String> = [
        "texture",
        "mesh",
        "animation",
        "sound",
        "material",
        "lsltext",
        "notecard",
        "snapshot",
    ]

    /// Encodes the step-1 LLSD XML quote request map.
    static func encodeQuoteRequest(_ request: NewFileAgentInventoryQuoteRequest) -> Data {
        let escapedName = SnapshotLlsdCodec.xmlEscape(request.name)
        let escapedDescription = SnapshotLlsdCodec.xmlEscape(request.description)
        let escapedAssetType = SnapshotLlsdCodec.xmlEscape(request.assetType)
        let escapedInventoryType = SnapshotLlsdCodec.xmlEscape(request.inventoryType)
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <llsd><map>\
        <key>asset_type</key><string>\(escapedAssetType)</string>\
        <key>description</key><string>\(escapedDescription)</string>\
        <key>everyone_mask</key><integer>\(request.everyoneMask)</integer>\
        <key>expected_upload_cost</key><integer>\(request.expectedUploadCost)</integer>\
        <key>folder_id</key><uuid>\(request.folderId.uuidString.lowercased())</uuid>\
        <key>group_mask</key><integer>\(request.groupMask)</integer>\
        <key>inventory_type</key><string>\(escapedInventoryType)</string>\
        <key>name</key><string>\(escapedName)</string>\
        <key>next_owner_mask</key><integer>\(request.nextOwnerMask)</integer>\
        </map></llsd>
        """
        return Data(xml.utf8)
    }

    /// Parses the step-1 LLSD XML quote response and validates the one-time
    /// uploader URL against `endpointPolicy`.
    static func parseQuoteResponse(
        _ data: Data,
        endpointPolicy: EndpointSecurityPolicy = .publicOnly
    ) -> Result<NewFileAgentInventoryQuoteResponse, AssetUploadBridgeError> {
        guard let map = parseTopLevelLlsdMap(data) else {
            return .failure(.malformedResponse("Unable to parse NewFileAgentInventory quote response."))
        }
        let state = (map["state"] ?? "").lowercased()
        if state == "error" {
            return .failure(.serverError(map["message"] ?? "Server rejected asset upload quote."))
        }
        guard state == "upload" else {
            let detail = map["message"] ?? "Unexpected quote state: \(state.isEmpty ? "missing" : state)"
            return .failure(.malformedResponse(detail))
        }
        guard let uploaderRaw = map["uploader"], !uploaderRaw.isEmpty else {
            return .failure(.invalidUploaderUrl)
        }
        let uploaderURL: URL
        do {
            uploaderURL = try endpointPolicy.validateUrl(uploaderRaw)
        } catch {
            return .failure(.blockedBySecurityPolicy(error.localizedDescription))
        }
        if !endpointPolicy.allowsLocal && uploaderURL.scheme?.lowercased() != "https" {
            return .failure(.blockedBySecurityPolicy("HTTPS is required for remote asset uploader URLs."))
        }
        let price = parseIntValue(map["upload_price"]) ?? 0
        return .success(NewFileAgentInventoryQuoteResponse(
            uploaderURL: uploaderURL,
            uploadPrice: max(price, 0)
        ))
    }

    /// Parses the step-2 LLSD XML upload confirmation response.
    static func parseConfirmResponse(
        _ data: Data
    ) -> Result<NewFileAgentInventoryConfirmResponse, AssetUploadBridgeError> {
        guard let map = parseTopLevelLlsdMap(data) else {
            return .failure(.malformedResponse("Unable to parse NewFileAgentInventory confirmation response."))
        }
        let state = (map["state"] ?? "").lowercased()
        if state == "error" {
            return .failure(.serverError(map["message"] ?? "Server rejected asset upload payload."))
        }
        guard state == "complete" else {
            let detail = map["message"] ?? "Unexpected upload state: \(state.isEmpty ? "missing" : state)"
            return .failure(.malformedResponse(detail))
        }
        let rawAssetId = map["new_asset"] ?? map["asset_id"] ?? ""
        guard let assetId = UUID(uuidString: rawAssetId) else {
            return .failure(.malformedResponse("Missing or invalid new_asset UUID in upload completion."))
        }
        let itemId = map["new_inventory_item"].flatMap { UUID(uuidString: $0) }
        return .success(NewFileAgentInventoryConfirmResponse(
            assetId: assetId,
            inventoryItemId: itemId
        ))
    }

    private static func parseIntValue(_ raw: String?) -> Int? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        if let value = Int(raw) { return value }
        if let doubleVal = Double(raw), doubleVal.isFinite { return Int(doubleVal.rounded()) }
        return nil
    }

    private static func parseTopLevelLlsdMap(_ data: Data) -> [String: String]? {
        let delegate = FlatLlsdMapParserDelegate()
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = delegate
        guard parser.parse(), delegate.foundRootMap else { return nil }
        return delegate.entries
    }
}

private final class FlatLlsdMapParserDelegate: NSObject, XMLParserDelegate {
    private static let scalarTags: Set<String> = [
        "string", "integer", "real", "uuid", "uri", "boolean", "date",
    ]

    var foundRootMap = false
    var entries: [String: String] = [:]

    private var mapDepth = 0
    private var currentKey: String?
    private var capturingKey = false
    private var capturingValue = false
    private var buffer = ""

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        let tag = elementName.lowercased()
        if tag == "map" {
            mapDepth += 1
            if mapDepth == 1 {
                foundRootMap = true
            }
            return
        }
        guard mapDepth == 1 else { return }
        if tag == "key" {
            capturingKey = true
            buffer = ""
        } else if Self.scalarTags.contains(tag), currentKey != nil {
            capturingValue = true
            buffer = ""
        } else if tag == "undef", let key = currentKey {
            entries[key] = ""
            currentKey = nil
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if capturingKey || capturingValue {
            buffer.append(string)
        }
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let tag = elementName.lowercased()
        if tag == "map" {
            mapDepth = max(0, mapDepth - 1)
            return
        }
        guard mapDepth == 1 else { return }
        if tag == "key", capturingKey {
            currentKey = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
            capturingKey = false
            buffer = ""
        } else if Self.scalarTags.contains(tag), capturingValue {
            if let key = currentKey {
                entries[key] = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            capturingValue = false
            currentKey = nil
            buffer = ""
        }
    }
}

/// Native Swift HTTP/LLSD client for Second Life's two-step
/// `NewFileAgentInventory` asset upload capability.
final class NewFileAgentInventoryClient {
    typealias Transport = (URLRequest) async throws -> (Data, Int)

    private let transport: Transport

    private static func makeEphemeralSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        #if !os(Linux)
            config.waitsForConnectivity = false
        #endif
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 120
        return URLSession(configuration: config)
    }

    init(transport: Transport? = nil, urlSession: URLSession? = nil) {
        if let transport {
            self.transport = transport
        } else {
            let session = urlSession ?? Self.makeEphemeralSession()
            self.transport = { request in
                let (data, response) = try await session.data(for: request)
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                return (data, status)
            }
        }
    }

    /// Step 1: requests a fee quote and one-time uploader URL from `NewFileAgentInventory`.
    func requestQuote(
        capabilityUrl: String,
        request quoteRequest: NewFileAgentInventoryQuoteRequest,
        endpointPolicy: EndpointSecurityPolicy = .publicOnly
    ) async throws -> NewFileAgentInventoryQuoteResponse {
        let capURL = try validateCapabilityURL(capabilityUrl, endpointPolicy: endpointPolicy)
        let body = NewFileAgentInventoryLlsdCodec.encodeQuoteRequest(quoteRequest)

        var httpRequest = URLRequest(url: capURL)
        httpRequest.httpMethod = "POST"
        httpRequest.setValue(NewFileAgentInventoryLlsdCodec.llsdXmlContentType, forHTTPHeaderField: "Content-Type")
        httpRequest.setValue(NewFileAgentInventoryLlsdCodec.llsdXmlContentType, forHTTPHeaderField: "Accept")
        httpRequest.httpBody = body

        let (data, status) = try await sendRequest(httpRequest)
        guard (200 ... 299).contains(status) else {
            throw AssetUploadBridgeError.httpStatus(status)
        }
        return try NewFileAgentInventoryLlsdCodec.parseQuoteResponse(
            data,
            endpointPolicy: endpointPolicy
        ).get()
    }

    /// Step 2: uploads raw asset bytes to the one-time `uploaderURL` returned by step 1.
    func uploadPayload(
        uploaderURL: URL,
        bytes: Data,
        endpointPolicy: EndpointSecurityPolicy = .publicOnly
    ) async throws -> NewFileAgentInventoryConfirmResponse {
        _ = try validateCapabilityURL(uploaderURL.absoluteString, endpointPolicy: endpointPolicy)
        var httpRequest = URLRequest(url: uploaderURL)
        httpRequest.httpMethod = "POST"
        httpRequest.setValue(NewFileAgentInventoryLlsdCodec.octetStreamContentType, forHTTPHeaderField: "Content-Type")
        httpRequest.setValue(NewFileAgentInventoryLlsdCodec.llsdXmlContentType, forHTTPHeaderField: "Accept")
        httpRequest.httpBody = bytes

        let (data, status) = try await sendRequest(httpRequest)
        guard (200 ... 299).contains(status) else {
            throw AssetUploadBridgeError.httpStatus(status)
        }
        return try NewFileAgentInventoryLlsdCodec.parseConfirmResponse(data).get()
    }

    /// Executes both steps (quote + byte upload) and returns the created asset UUID.
    func upload(
        capabilityUrl: String,
        request quoteRequest: NewFileAgentInventoryQuoteRequest,
        bytes: Data,
        endpointPolicy: EndpointSecurityPolicy = .publicOnly
    ) async throws -> NewFileAgentInventoryConfirmResponse {
        let quote = try await requestQuote(
            capabilityUrl: capabilityUrl,
            request: quoteRequest,
            endpointPolicy: endpointPolicy
        )
        return try await uploadPayload(
            uploaderURL: quote.uploaderURL,
            bytes: bytes,
            endpointPolicy: endpointPolicy
        )
    }

    private func validateCapabilityURL(
        _ rawUrl: String,
        endpointPolicy: EndpointSecurityPolicy
    ) throws -> URL {
        let trimmed = rawUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw AssetUploadBridgeError.noUploadCapability
        }
        let url: URL
        do {
            url = try endpointPolicy.validateUrl(trimmed)
        } catch {
            throw AssetUploadBridgeError.blockedBySecurityPolicy(error.localizedDescription)
        }
        if !endpointPolicy.allowsLocal && url.scheme?.lowercased() != "https" {
            throw AssetUploadBridgeError.blockedBySecurityPolicy(
                "HTTPS is required for remote NewFileAgentInventory endpoints."
            )
        }
        return url
    }

    private func sendRequest(_ request: URLRequest) async throws -> (Data, Int) {
        do {
            return try await transport(request)
        } catch let error as AssetUploadBridgeError {
            throw error
        } catch {
            throw AssetUploadBridgeError.networkFailure(error.localizedDescription)
        }
    }
}
