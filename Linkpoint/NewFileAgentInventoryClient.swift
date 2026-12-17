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
    static let llsdXmlContentType = LlsdXmlCodec.llsdXmlContentType
    static let octetStreamContentType = LlsdXmlCodec.octetStreamContentType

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
        LlsdXmlCodec.encodeNewFileAgentInventoryQuote(
            folderId: request.folderId,
            name: request.name,
            description: request.description,
            assetType: request.assetType,
            inventoryType: request.inventoryType,
            expectedUploadCost: request.expectedUploadCost,
            nextOwnerMask: request.nextOwnerMask,
            everyoneMask: request.everyoneMask,
            groupMask: request.groupMask
        )
    }

    /// Parses the step-1 LLSD XML quote response and validates the one-time
    /// uploader URL against `endpointPolicy`.
    static func parseQuoteResponse(
        _ data: Data,
        endpointPolicy: EndpointSecurityPolicy = .publicOnly
    ) -> Result<NewFileAgentInventoryQuoteResponse, AssetUploadBridgeError> {
        guard let map = LlsdXmlCodec.parseTopLevelMap(data) else {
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
        let price = LlsdXmlCodec.parseIntValue(map["upload_price"]) ?? 0
        return .success(NewFileAgentInventoryQuoteResponse(
            uploaderURL: uploaderURL,
            uploadPrice: max(price, 0)
        ))
    }

    /// Parses the step-2 LLSD XML upload confirmation response.
    static func parseConfirmResponse(
        _ data: Data
    ) -> Result<NewFileAgentInventoryConfirmResponse, AssetUploadBridgeError> {
        guard let map = LlsdXmlCodec.parseTopLevelMap(data) else {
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
