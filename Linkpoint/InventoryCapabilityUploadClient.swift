// Linkpoint for iOS — Reusable pure-Swift two-step HTTP LLSD capability client
// for `NewFileAgentInventory` (local asset uploads & notecard creation) and
// `UpdateNotecardAgentInventory` (in-place notecard edits).
//
// Modeled on `SsaShapeSyncCoordinator.performNewFileAgentInventory` and
// `SnapshotLlsdCodec`, backed by `CapabilityHTTPTransport` /
// `EphemeralCapabilityHTTPTransport` (matching `NotecardFetchSession`) so
// bearer capability URLs and private payloads stay out of shared caches.

import Foundation
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// Parameters for Step 1 of `NewFileAgentInventory`.
struct NewFileAgentInventoryRequest: Equatable, Sendable {
    let folderId: UUID
    let name: String
    let description: String
    let assetType: String
    let inventoryType: String
    let expectedUploadCost: Int
    let nextOwnerMask: Int
    let everyoneMask: Int
    let groupMask: Int
    let assetResources: MeshAssetResourcesQuote?

    init(
        folderId: UUID,
        name: String,
        description: String,
        assetType: String,
        inventoryType: String,
        expectedUploadCost: Int = 10,
        nextOwnerMask: Int = AssetUploadLogic.fullPermissionsMask,
        everyoneMask: Int = 0,
        groupMask: Int = 0,
        assetResources: MeshAssetResourcesQuote? = nil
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
        self.assetResources = assetResources
    }
}

/// Parsed Step 1 response containing the one-time uploader URL, server fee quote,
/// and optional mesh Land Impact weight breakdown.
struct CapabilityUploaderQuote: Equatable, Sendable {
    let uploaderURL: URL
    let uploadPrice: Int
    let landImpactWeights: MeshLandImpactWeights?

    init(
        uploaderURL: URL,
        uploadPrice: Int,
        landImpactWeights: MeshLandImpactWeights? = nil
    ) {
        self.uploaderURL = uploaderURL
        self.uploadPrice = uploadPrice
        self.landImpactWeights = landImpactWeights
    }
}

/// Parsed Step 2 completion receipt containing the created/updated asset UUID
/// and optional new inventory item UUID.
struct CapabilityUploadCompletion: Equatable, Sendable {
    let assetId: UUID
    let inventoryItemId: UUID?
}

/// Validated and encoded asset upload payload ready for `NewFileAgentInventory`.
struct PreparedAssetUploadPayload: Equatable, Sendable {
    let assetType: String
    let inventoryType: String
    let expectedUploadCost: Int
    let payload: Data
    let sanitizedName: String
    let sanitizedDescription: String
    let assetResources: MeshAssetResourcesQuote?

    init(
        assetType: String,
        inventoryType: String,
        expectedUploadCost: Int,
        payload: Data,
        sanitizedName: String,
        sanitizedDescription: String,
        assetResources: MeshAssetResourcesQuote? = nil
    ) {
        self.assetType = assetType
        self.inventoryType = inventoryType
        self.expectedUploadCost = expectedUploadCost
        self.payload = payload
        self.sanitizedName = sanitizedName
        self.sanitizedDescription = sanitizedDescription
        self.assetResources = assetResources
    }
}

/// Pure-Swift local payload validation and encoding for all six `UploadAssetKind`
/// cases prior to invoking `NewFileAgentInventory` (preventing L$ charges on
/// locally invalid payloads).
enum AssetUploadPayloadPreparer {
    static let maxNameLength = 63
    static let maxDescriptionLength = 127

    static func prepare(
        kind: UploadAssetKind,
        name: String,
        description: String,
        bytes: Data,
        inspection: AssetInspection? = nil,
        fileName: String? = nil,
        animationOptions: BvhAnimationOptions = BvhAnimationOptions(),
        defaultAssetName: String = "Uploaded Asset"
    ) throws -> PreparedAssetUploadPayload {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedDefault = defaultAssetName
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let fallbackName = trimmedDefault.isEmpty
            ? "Uploaded Asset" : trimmedDefault
        let sanitizedName = String(
            (trimmedName.isEmpty ? fallbackName : trimmedName)
                .prefix(maxNameLength)
        )
        let sanitizedDescription = String(
            description.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxDescriptionLength)
        )

        switch kind {
        case .mesh:
            let meshBytes: Data
            let meshAssetResources: MeshAssetResourcesQuote?
            if case .mesh(let meshInspection) = inspection {
                meshBytes = meshInspection.llMeshBytes
                meshAssetResources = AssetUploadLogic.buildMeshAssetResourcesQuote(
                    for: meshInspection,
                    name: sanitizedName
                )
            } else {
                meshBytes = bytes
                meshAssetResources = !bytes.isEmpty
                    ? MeshAssetResourcesQuote(
                        meshName: sanitizedName,
                        highLodBytes: bytes.count,
                        meshPayloadBytes: bytes
                    )
                    : nil
            }
            guard !meshBytes.isEmpty else {
                throw AssetUploadBridgeError.invalidPayload("Mesh payload is empty. Convert or select a valid mesh first.")
            }
            return PreparedAssetUploadPayload(
                assetType: "mesh",
                inventoryType: "mesh",
                expectedUploadCost: kind.expectedUploadCostLinden,
                payload: meshBytes,
                sanitizedName: sanitizedName,
                sanitizedDescription: sanitizedDescription,
                assetResources: meshAssetResources
            )

        case .image:
            guard !bytes.isEmpty else {
                throw AssetUploadBridgeError.invalidPayload("Image payload is empty.")
            }
            if case .image(let imageInspection) = inspection {
                guard imageInspection.widthPx > 0, imageInspection.heightPx > 0 else {
                    throw AssetUploadBridgeError.invalidPayload("Image dimensions must be positive.")
                }
            }
            return PreparedAssetUploadPayload(
                assetType: "texture",
                inventoryType: "texture",
                expectedUploadCost: kind.expectedUploadCostLinden,
                payload: bytes,
                sanitizedName: sanitizedName,
                sanitizedDescription: sanitizedDescription
            )

        case .animation:
            guard !bytes.isEmpty else {
                throw AssetUploadBridgeError.invalidPayload("Animation payload is empty.")
            }
            let effectiveFileName = fileName ?? sanitizedName
            if AssetUploadLogic.isBvhAnimation(bytes: bytes, fileName: effectiveFileName, inspection: inspection) ||
                BvhAnimationEncoder.isBvhData(bytes, fileName: effectiveFileName) {
                let encodedAnim: Data
                do {
                    encodedAnim = try AssetUploadLogic.prepareAnimationPayload(
                        bytes: bytes,
                        fileName: effectiveFileName,
                        options: animationOptions
                    )
                } catch {
                    throw AssetUploadBridgeError.invalidPayload(error.localizedDescription)
                }
                return PreparedAssetUploadPayload(
                    assetType: "animation",
                    inventoryType: "animation",
                    expectedUploadCost: kind.expectedUploadCostLinden,
                    payload: encodedAnim,
                    sanitizedName: sanitizedName,
                    sanitizedDescription: sanitizedDescription
                )
            }
            let animInfo: AssetInspection.Animation
            if case .animation(let existing) = inspection {
                animInfo = existing
            } else {
                animInfo = AssetUploadLogic.inspectAnimation(bytes: bytes, fileName: effectiveFileName)
            }
            if let warning = animInfo.warning {
                throw AssetUploadBridgeError.invalidPayload(warning)
            }
            return PreparedAssetUploadPayload(
                assetType: "animation",
                inventoryType: "animation",
                expectedUploadCost: kind.expectedUploadCostLinden,
                payload: bytes,
                sanitizedName: sanitizedName,
                sanitizedDescription: sanitizedDescription
            )

        case .sound:
            guard !bytes.isEmpty else {
                throw AssetUploadBridgeError.invalidPayload("Sound payload is empty.")
            }
            let soundInfo: AssetInspection.Sound
            if case .sound(let existing) = inspection {
                soundInfo = existing
            } else {
                soundInfo = AssetUploadLogic.inspectSound(bytes: bytes, fileName: sanitizedName)
            }
            if let warning = soundInfo.warning, !warning.contains("Sample rate is") {
                throw AssetUploadBridgeError.invalidPayload(warning)
            }
            return PreparedAssetUploadPayload(
                assetType: "sound",
                inventoryType: "sound",
                expectedUploadCost: kind.expectedUploadCostLinden,
                payload: bytes,
                sanitizedName: sanitizedName,
                sanitizedDescription: sanitizedDescription
            )

        case .material:
            guard !bytes.isEmpty else {
                throw AssetUploadBridgeError.invalidPayload("Material payload is empty.")
            }
            do {
                _ = try AssetUploadLogic.inspectMaterial(bytes: bytes)
            } catch {
                throw AssetUploadBridgeError.invalidPayload(error.localizedDescription)
            }
            return PreparedAssetUploadPayload(
                assetType: "material",
                inventoryType: "material",
                expectedUploadCost: kind.expectedUploadCostLinden,
                payload: bytes,
                sanitizedName: sanitizedName,
                sanitizedDescription: sanitizedDescription
            )

        case .text:
            guard !bytes.isEmpty else {
                throw AssetUploadBridgeError.invalidPayload("Text payload is empty.")
            }
            let isLslScript: Bool
            if case .text(let textInspection) = inspection {
                isLslScript = textInspection.isLslScript
            } else {
                isLslScript = false
            }
            if isLslScript {
                return PreparedAssetUploadPayload(
                    assetType: "lsltext",
                    inventoryType: "script",
                    expectedUploadCost: kind.expectedUploadCostLinden,
                    payload: bytes,
                    sanitizedName: sanitizedName,
                    sanitizedDescription: sanitizedDescription
                )
            }
            let plainText = String(decoding: bytes, as: UTF8.self)
            let encodedNotecard = NotecardEncoder.encodeLindenTextV2(plainText)
            return PreparedAssetUploadPayload(
                assetType: "notecard",
                inventoryType: "notecard",
                expectedUploadCost: kind.expectedUploadCostLinden,
                payload: encodedNotecard,
                sanitizedName: sanitizedName,
                sanitizedDescription: sanitizedDescription
            )
        }
    }
}

/// Pure-Swift LLSD XML serializer, URL validator, and response parser for
/// `NewFileAgentInventory` and `UpdateNotecardAgentInventory`.
enum InventoryUploadLlsdCodec {
    static let llsdXmlContentType = LlsdXmlCodec.llsdXmlContentType
    static let octetStreamContentType = LlsdXmlCodec.octetStreamContentType
    static let nullUuid = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!

    private static let mapParseOptions = LlsdXmlCodec.MapParseOptions(
        trimValues: true,
        storeEmptyStringForUndef: false,
        preserveNonEmptyOnDuplicateKey: true,
        includeBinaryScalarTag: false
    )

    static func encodeNewFileAgentInventoryRequest(_ request: NewFileAgentInventoryRequest) -> Data {
        LlsdXmlCodec.encodeNewFileAgentInventoryQuote(
            folderId: request.folderId,
            name: request.name,
            description: request.description,
            assetType: request.assetType,
            inventoryType: request.inventoryType,
            expectedUploadCost: request.expectedUploadCost,
            nextOwnerMask: request.nextOwnerMask,
            everyoneMask: request.everyoneMask,
            groupMask: request.groupMask,
            assetResources: request.assetResources
        )
    }

    static func encodeUpdateNotecardAgentInventoryRequest(itemId: UUID) -> Data {
        let xml = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>"
            + "<llsd><map>"
            + "<key>item_id</key><uuid>\(itemId.uuidString.lowercased())</uuid>"
            + "</map></llsd>"
        return Data(xml.utf8)
    }

    static func encodeUpdateGestureAgentInventoryRequest(itemId: UUID) -> Data {
        let xml = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>"
            + "<llsd><map>"
            + "<key>item_id</key><uuid>\(itemId.uuidString.lowercased())</uuid>"
            + "</map></llsd>"
        return Data(xml.utf8)
    }

    /// Rejects non-HTTPS or untrusted uploader URLs using `endpointPolicy.validateUrl`
    /// unless the originating capability URL uses local HTTP for simulator testing
    /// under an `.allowLocal` policy.
    static func isAllowedUploadURL(
        _ url: URL,
        endpointPolicy: EndpointSecurityPolicy,
        allowInsecureLocalHttp: Bool
    ) -> Bool {
        guard (try? endpointPolicy.validateUrl(url.absoluteString)) != nil,
              let scheme = url.scheme?.lowercased(),
              let host = url.host,
              !host.isEmpty else {
            return false
        }
        if scheme == "https" {
            return true
        }
        if scheme == "http"
            && endpointPolicy.allowsLocal
            && allowInsecureLocalHttp
            && isLocalTestingHost(host) {
            return true
        }
        return false
    }

    /// Rejects non-HTTPS or untrusted uploader URLs unless the originating
    /// capability URL uses local HTTP for simulator testing, matching
    /// `SnapshotLlsdCodec.isAllowedUploadURL`.
    static func isAllowedUploadURL(_ url: URL, allowInsecureLocalHttp: Bool) -> Bool {
        isAllowedUploadURL(
            url,
            endpointPolicy: allowInsecureLocalHttp ? .allowLocal : .publicOnly,
            allowInsecureLocalHttp: allowInsecureLocalHttp
        )
    }

    /// True when the originating capability URL uses local HTTP for simulator testing.
    static func allowsLocalHttpFallback(forCapabilityURL capURL: URL) -> Bool {
        guard capURL.scheme?.lowercased() == "http",
              let host = capURL.host,
              !host.isEmpty else {
            return false
        }
        return isLocalTestingHost(host)
    }

    static func isLocalTestingHost(_ host: String) -> Bool {
        let lower = host.lowercased()
        return lower == "localhost"
            || lower == "127.0.0.1"
            || lower == "::1"
            || lower == "[::1]"
            || lower.hasSuffix(".local")
    }

    static func parseStep1UploaderResponse(
        _ data: Data,
        endpointPolicy: EndpointSecurityPolicy = .publicOnly,
        allowInsecureLocalHttp: Bool = false
    ) -> Result<CapabilityUploaderQuote, AssetUploadBridgeError> {
        guard let map = LlsdXmlCodec.parseTopLevelMap(data, options: mapParseOptions) else {
            return .failure(.malformedResponse("Unable to parse LLSD uploader response."))
        }
        let state = (map["state"] ?? "").lowercased()
        if state == "error" {
            let detail = map["message"] ?? map["error"] ?? "Upload authorization failed."
            return .failure(.serverError(detail))
        }
        if !state.isEmpty && state != "upload" {
            let detail = map["message"] ?? map["error"] ?? "Unexpected upload state: \(state)"
            return .failure(.malformedResponse(detail))
        }
        guard let uploaderString = map["uploader"],
              !uploaderString.isEmpty,
              let uploaderURL = URL(string: uploaderString),
              isAllowedUploadURL(
                  uploaderURL,
                  endpointPolicy: endpointPolicy,
                  allowInsecureLocalHttp: allowInsecureLocalHttp
              ) else {
            return .failure(.invalidUploaderUrl)
        }
        let price = LlsdXmlCodec.parseIntValue(map["upload_price"]) ?? 0
        let weights = LlsdXmlCodec.parseLandImpactWeights(from: map)
        return .success(
            CapabilityUploaderQuote(
                uploaderURL: uploaderURL,
                uploadPrice: max(price, 0),
                landImpactWeights: weights
            )
        )
    }

    /// Which completion reply is being parsed. A
    /// `NewFileAgentInventory` reply mints both an
    /// asset and an item, so the surviving real id
    /// fills both roles (Android 5d5a7f98). An
    /// update reply (notecard/gesture) mints only a
    /// new asset for an existing item: a masked
    /// sentinel asset is reported as the null UUID
    /// so the caller refreshes instead of stamping
    /// it (s1877), never as the item id.
    enum UploadCompletionKind {
        case newFile(assetType: String)
        case update(assetType: String)
    }

    static func parseStep2CompletionResponse(
        _ data: Data,
        kind: UploadCompletionKind = .newFile(assetType: "")
    ) -> Result<CapabilityUploadCompletion, AssetUploadBridgeError> {
        guard let map = LlsdXmlCodec.parseTopLevelMap(data, options: mapParseOptions) else {
            return .failure(.malformedResponse("Unable to parse LLSD upload completion response."))
        }
        let state = (map["state"] ?? "").lowercased()
        if state == "error" {
            let detail = map["message"] ?? map["error"] ?? "Asset upload failed on server."
            return .failure(.serverError(detail))
        }
        if !state.isEmpty && state != "complete" {
            let detail = map["message"] ?? map["error"] ?? "Unexpected upload completion state: \(state)"
            return .failure(.malformedResponse(detail))
        }
        let rawAssetId = (map["new_asset"] ?? map["asset_id"])
            .flatMap(UUID.init(uuidString:))
        let rawItemId = map["new_inventory_item"]
            .flatMap(UUID.init(uuidString:))
        switch kind {
        case .newFile(let assetType):
            guard let resolved = CapabilityAssetSentinelPolicy
                .resolvedUploadCompletion(
                    assetId: rawAssetId,
                    itemId: rawItemId,
                    assetType: assetType
                ) else {
                let detail = map["message"] ?? map["error"]
                    ?? "Asset upload completed without returning an asset or inventory item ID"
                return .failure(.malformedResponse(detail))
            }
            return .success(CapabilityUploadCompletion(
                assetId: resolved.assetId,
                inventoryItemId: resolved.inventoryItemId))
        case .update(let assetType):
            let assetId = CapabilityAssetSentinelPolicy
                .uploadCompletionAssetId(
                    rawAssetId, assetType: assetType)
                ?? nullUuid
            return .success(CapabilityUploadCompletion(
                assetId: assetId,
                inventoryItemId: CapabilityAssetSentinelPolicy
                    .uploadCompletionItemId(rawItemId)))
        }
    }

    static func xmlEscape(_ text: String) -> String {
        LlsdXmlCodec.xmlEscape(text)
    }
}

/// Lightweight `CapabilityHTTPTransport` adapter wrapping a caller-supplied
/// `URLSession` without taking ownership of its lifecycle.
final class URLSessionCapabilityHTTPTransport: CapabilityHTTPTransport, @unchecked Sendable {
    private let session: URLSession
    private let maxResponseBytes: Int

    init(
        session: URLSession,
        maxResponseBytes: Int = HttpResponseCapPolicy.maxCapabilityResponseBytes
    ) {
        self.session = session
        self.maxResponseBytes = maxResponseBytes
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.boundedData(
            for: request,
            maxResponseBytes: maxResponseBytes
        )
        guard let http = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        return (data, http)
    }
}

/// Reusable ephemeral-session HTTP client for two-step `NewFileAgentInventory`
/// and `UpdateNotecardAgentInventory` capability uploads.
final class InventoryCapabilityUploadClient: Sendable {
    static let defaultStep1TimeoutSec: TimeInterval = 30
    static let defaultStep2TimeoutSec: TimeInterval = 60

    private let transport: any CapabilityHTTPTransport
    private let ephemeralTransport: EphemeralCapabilityHTTPTransport?

    init(
        transport: (any CapabilityHTTPTransport)? = nil,
        endpointSecurityPolicy: EndpointSecurityPolicy = .publicOnly
    ) {
        if let transport {
            self.transport = transport
            self.ephemeralTransport = transport as? EphemeralCapabilityHTTPTransport
        } else {
            let ephemeral = EphemeralCapabilityHTTPTransport(policy: endpointSecurityPolicy)
            self.transport = ephemeral
            self.ephemeralTransport = ephemeral
        }
    }

    /// Exposes the ephemeral `URLSessionConfiguration` for unit tests.
    var sessionConfiguration: URLSessionConfiguration? {
        ephemeralTransport?.configuration
    }

    /// Exposes the ephemeral `URLSessionDelegate` for unit tests.
    var sessionDelegate: URLSessionDelegate? {
        ephemeralTransport?.sessionDelegate
    }

    /// Updates the active grid `EndpointSecurityPolicy` on the underlying
    /// ephemeral transport if the policy changed.
    func updateEndpointSecurityPolicy(_ policy: EndpointSecurityPolicy) {
        ephemeralTransport?.updatePolicy(policy)
    }

    /// Invalidates the current session and resets the underlying transport
    /// policy on grid switch or logout.
    func resetEndpointSecurityPolicy(to policy: EndpointSecurityPolicy = .publicOnly) {
        ephemeralTransport?.resetAndInvalidate(policy: policy)
    }

    /// Step 1: requests a fee quote and one-time uploader URL from `NewFileAgentInventory`.
    func requestNewFileAgentInventoryQuote(
        capUrl: String,
        request: NewFileAgentInventoryRequest,
        endpointPolicy: EndpointSecurityPolicy = .publicOnly
    ) async throws -> CapabilityUploaderQuote {
        let step1Url = try validateCapabilityURL(capUrl, endpointPolicy: endpointPolicy)
        let step1Body = InventoryUploadLlsdCodec.encodeNewFileAgentInventoryRequest(request)
        return try await performStep1(
            capURL: step1Url,
            body: step1Body,
            endpointPolicy: endpointPolicy
        )
    }

    /// Step 2: uploads raw asset bytes to the one-time `uploaderURL` returned by Step 1.
    func uploadPayload(
        uploaderURL: URL,
        payload: Data,
        endpointPolicy: EndpointSecurityPolicy = .publicOnly,
        allowInsecureLocalHttp: Bool = false,
        assetType: String = ""
    ) async throws -> CapabilityUploadCompletion {
        guard !payload.isEmpty else {
            throw AssetUploadBridgeError.invalidPayload("Upload payload is empty.")
        }
        let validatedUrl = try validateEndpointURL(
            uploaderURL.absoluteString,
            endpointPolicy: endpointPolicy,
            allowInsecureLocalHttp: allowInsecureLocalHttp
        )
        return try await performStep2(
            uploaderURL: validatedUrl, payload: payload,
            kind: .newFile(assetType: assetType))
    }

    /// Executes Step 1 + Step 2 of `NewFileAgentInventory`.
    func uploadNewFileAgentInventory(
        capUrl: String,
        request: NewFileAgentInventoryRequest,
        payload: Data,
        endpointPolicy: EndpointSecurityPolicy = .publicOnly,
        onQuote: (@MainActor (Int) -> Void)? = nil
    ) async throws -> CapabilityUploadCompletion {
        guard !payload.isEmpty else {
            throw AssetUploadBridgeError.invalidPayload("Upload payload is empty.")
        }
        let quote = try await requestNewFileAgentInventoryQuote(
            capUrl: capUrl,
            request: request,
            endpointPolicy: endpointPolicy
        )
        await onQuote?(quote.uploadPrice)
        return try await performStep2(
            uploaderURL: quote.uploaderURL, payload: payload,
            kind: .newFile(assetType: request.assetType))
    }

    /// Executes Step 1 + Step 2 of `UpdateNotecardAgentInventory`.
    func updateNotecardAgentInventory(
        capUrl: String,
        itemId: UUID,
        encodedNotecardData: Data,
        endpointPolicy: EndpointSecurityPolicy = .publicOnly
    ) async throws -> CapabilityUploadCompletion {
        guard !encodedNotecardData.isEmpty else {
            throw AssetUploadBridgeError.invalidPayload("Notecard payload is empty.")
        }
        let step1Url = try validateCapabilityURL(capUrl, endpointPolicy: endpointPolicy)
        let step1Body = InventoryUploadLlsdCodec.encodeUpdateNotecardAgentInventoryRequest(itemId: itemId)
        let quote = try await performStep1(
            capURL: step1Url,
            body: step1Body,
            endpointPolicy: endpointPolicy
        )
        return try await performStep2(
            uploaderURL: quote.uploaderURL,
            payload: encodedNotecardData,
            kind: .update(assetType: "notecard"))
    }

    /// Executes Step 1 + Step 2 of `UpdateGestureAgentInventory`.
    func updateGestureAgentInventory(
        capUrl: String,
        itemId: UUID,
        encodedGestureData: Data,
        endpointPolicy: EndpointSecurityPolicy = .publicOnly
    ) async throws -> CapabilityUploadCompletion {
        guard !encodedGestureData.isEmpty else {
            throw AssetUploadBridgeError.invalidPayload("Gesture payload is empty.")
        }
        let step1Url = try validateCapabilityURL(capUrl, endpointPolicy: endpointPolicy)
        let step1Body = InventoryUploadLlsdCodec.encodeUpdateGestureAgentInventoryRequest(itemId: itemId)
        let quote = try await performStep1(
            capURL: step1Url,
            body: step1Body,
            endpointPolicy: endpointPolicy
        )
        return try await performStep2(
            uploaderURL: quote.uploaderURL,
            payload: encodedGestureData,
            kind: .update(assetType: "gesture"))
    }

    // MARK: - Private Two-Step Transport

    private func validateCapabilityURL(
        _ raw: String,
        endpointPolicy: EndpointSecurityPolicy
    ) throws -> URL {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw AssetUploadBridgeError.invalidCapabilityUrl
        }
        return try validateEndpointURL(
            trimmed,
            endpointPolicy: endpointPolicy,
            allowInsecureLocalHttp: endpointPolicy.allowsLocal
        )
    }

    private func validateEndpointURL(
        _ raw: String,
        endpointPolicy: EndpointSecurityPolicy,
        allowInsecureLocalHttp: Bool
    ) throws -> URL {
        let url: URL
        do {
            url = try endpointPolicy.validateUrl(raw)
        } catch let error as EndpointBlockedError {
            throw AssetUploadBridgeError.blockedBySecurityPolicy(error.message)
        } catch {
            throw AssetUploadBridgeError.blockedBySecurityPolicy(error.localizedDescription)
        }
        if url.scheme?.lowercased() != "https" {
            let host = url.host ?? ""
            let localHttpPermitted = endpointPolicy.allowsLocal
                && allowInsecureLocalHttp
                && InventoryUploadLlsdCodec.isLocalTestingHost(host)
            if !localHttpPermitted {
                throw AssetUploadBridgeError.blockedBySecurityPolicy(
                    "HTTPS is required for remote capability upload endpoints."
                )
            }
        }
        return url
    }

    private func performStep1(
        capURL: URL,
        body: Data,
        endpointPolicy: EndpointSecurityPolicy
    ) async throws -> CapabilityUploaderQuote {
        var req = NotecardFetchSession.makeRequest(url: capURL)
        req.httpMethod = "POST"
        req.timeoutInterval = Self.defaultStep1TimeoutSec
        req.setValue(InventoryUploadLlsdCodec.llsdXmlContentType, forHTTPHeaderField: "Content-Type")
        req.setValue(InventoryUploadLlsdCodec.llsdXmlContentType, forHTTPHeaderField: "Accept")
        req.httpBody = body

        let data: Data
        let response: HTTPURLResponse
        do {
            (data, response) = try await transport.send(req)
        } catch let error as AssetUploadBridgeError {
            throw error
        } catch let error as EndpointBlockedError {
            throw AssetUploadBridgeError.blockedBySecurityPolicy(error.message)
        } catch {
            throw AssetUploadBridgeError.transportError(error.localizedDescription)
        }

        guard (200 ... 299).contains(response.statusCode) else {
            throw AssetUploadBridgeError.httpStatus(response.statusCode)
        }
        let allowLocalHttp = endpointPolicy.allowsLocal
            && InventoryUploadLlsdCodec.allowsLocalHttpFallback(forCapabilityURL: capURL)
        return try InventoryUploadLlsdCodec.parseStep1UploaderResponse(
            data,
            endpointPolicy: endpointPolicy,
            allowInsecureLocalHttp: allowLocalHttp
        ).get()
    }

    private func performStep2(
        uploaderURL: URL,
        payload: Data,
        kind: InventoryUploadLlsdCodec.UploadCompletionKind
    ) async throws -> CapabilityUploadCompletion {
        var req = NotecardFetchSession.makeRequest(url: uploaderURL)
        req.httpMethod = "POST"
        req.timeoutInterval = Self.defaultStep2TimeoutSec
        req.setValue(InventoryUploadLlsdCodec.octetStreamContentType, forHTTPHeaderField: "Content-Type")
        req.setValue(InventoryUploadLlsdCodec.llsdXmlContentType, forHTTPHeaderField: "Accept")
        req.httpBody = payload

        let data: Data
        let response: HTTPURLResponse
        do {
            (data, response) = try await transport.send(req)
        } catch let error as AssetUploadBridgeError {
            throw error
        } catch let error as EndpointBlockedError {
            throw AssetUploadBridgeError.blockedBySecurityPolicy(error.message)
        } catch {
            throw AssetUploadBridgeError.transportError(error.localizedDescription)
        }

        guard (200 ... 299).contains(response.statusCode) else {
            throw AssetUploadBridgeError.httpStatus(response.statusCode)
        }
        return try InventoryUploadLlsdCodec
            .parseStep2CompletionResponse(data, kind: kind).get()
    }
}
