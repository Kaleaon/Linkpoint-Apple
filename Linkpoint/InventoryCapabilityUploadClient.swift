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
#if canImport(FoundationXML)
    import FoundationXML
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

    init(
        folderId: UUID,
        name: String,
        description: String,
        assetType: String,
        inventoryType: String,
        expectedUploadCost: Int,
        nextOwnerMask: Int = AssetUploadLogic.fullPermissionsMask,
        everyoneMask: Int = 0,
        groupMask: Int = 0
    ) {
        self.folderId = folderId
        self.name = name
        self.description = description
        self.assetType = assetType
        self.inventoryType = inventoryType
        self.expectedUploadCost = expectedUploadCost
        self.nextOwnerMask = nextOwnerMask
        self.everyoneMask = everyoneMask
        self.groupMask = groupMask
    }
}

/// Parsed Step 1 response containing the one-time uploader URL and server fee quote.
struct CapabilityUploaderQuote: Equatable, Sendable {
    let uploaderURL: URL
    let uploadPrice: Int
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
        inspection: AssetInspection? = nil
    ) throws -> PreparedAssetUploadPayload {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let sanitizedName = String((trimmedName.isEmpty ? "Uploaded Asset" : trimmedName).prefix(maxNameLength))
        let sanitizedDescription = String(
            description.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxDescriptionLength)
        )

        switch kind {
        case .mesh:
            let meshBytes: Data
            if case .mesh(let meshInspection) = inspection {
                meshBytes = meshInspection.llMeshBytes
            } else {
                meshBytes = bytes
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
                sanitizedDescription: sanitizedDescription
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
            let animInfo: AssetInspection.Animation
            if case .animation(let existing) = inspection {
                animInfo = existing
            } else {
                animInfo = AssetUploadLogic.inspectAnimation(bytes: bytes, fileName: sanitizedName)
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
    static let llsdXmlContentType = "application/llsd+xml"
    static let octetStreamContentType = "application/octet-stream"
    static let nullUuid = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!

    static func encodeNewFileAgentInventoryRequest(_ request: NewFileAgentInventoryRequest) -> Data {
        let xml = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>"
            + "<llsd><map>"
            + "<key>asset_type</key><string>\(xmlEscape(request.assetType))</string>"
            + "<key>description</key><string>\(xmlEscape(request.description))</string>"
            + "<key>everyone_mask</key><integer>\(request.everyoneMask)</integer>"
            + "<key>expected_upload_cost</key><integer>\(request.expectedUploadCost)</integer>"
            + "<key>folder_id</key><uuid>\(request.folderId.uuidString.lowercased())</uuid>"
            + "<key>group_mask</key><integer>\(request.groupMask)</integer>"
            + "<key>inventory_type</key><string>\(xmlEscape(request.inventoryType))</string>"
            + "<key>name</key><string>\(xmlEscape(request.name))</string>"
            + "<key>next_owner_mask</key><integer>\(request.nextOwnerMask)</integer>"
            + "</map></llsd>"
        return Data(xml.utf8)
    }

    static func encodeUpdateNotecardAgentInventoryRequest(itemId: UUID) -> Data {
        let xml = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>"
            + "<llsd><map>"
            + "<key>item_id</key><uuid>\(itemId.uuidString.lowercased())</uuid>"
            + "</map></llsd>"
        return Data(xml.utf8)
    }

    /// Rejects non-HTTPS or untrusted uploader URLs unless the originating
    /// capability URL uses local HTTP for simulator testing, matching
    /// `SnapshotLlsdCodec.isAllowedUploadURL`.
    static func isAllowedUploadURL(_ url: URL, allowInsecureLocalHttp: Bool) -> Bool {
        guard let scheme = url.scheme?.lowercased(), let host = url.host, !host.isEmpty else {
            return false
        }
        if scheme == "https" {
            return true
        }
        if scheme == "http" && allowInsecureLocalHttp && isLocalTestingHost(host) {
            return true
        }
        return false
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
        allowInsecureLocalHttp: Bool = false
    ) -> Result<CapabilityUploaderQuote, AssetUploadBridgeError> {
        guard let map = parseTopLevelLlsdMap(data) else {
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
              isAllowedUploadURL(uploaderURL, allowInsecureLocalHttp: allowInsecureLocalHttp) else {
            return .failure(.invalidUploaderUrl)
        }
        let price = parseIntValue(map["upload_price"]) ?? 0
        return .success(CapabilityUploaderQuote(uploaderURL: uploaderURL, uploadPrice: max(price, 0)))
    }

    static func parseStep2CompletionResponse(
        _ data: Data
    ) -> Result<CapabilityUploadCompletion, AssetUploadBridgeError> {
        guard let map = parseTopLevelLlsdMap(data) else {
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
        guard let assetIdRaw = map["new_asset"] ?? map["asset_id"],
              let assetId = UUID(uuidString: assetIdRaw),
              assetId != nullUuid else {
            let detail = map["message"] ?? map["error"] ?? "Upload completed without a valid new_asset UUID."
            return .failure(.malformedResponse(detail))
        }
        let itemId = map["new_inventory_item"].flatMap { raw -> UUID? in
            guard let parsed = UUID(uuidString: raw), parsed != nullUuid else { return nil }
            return parsed
        }
        return .success(CapabilityUploadCompletion(assetId: assetId, inventoryItemId: itemId))
    }

    static func xmlEscape(_ text: String) -> String {
        var out = ""
        out.reserveCapacity(text.count)
        for ch in text {
            switch ch {
            case "&": out.append("&amp;")
            case "<": out.append("&lt;")
            case ">": out.append("&gt;")
            case "\"": out.append("&quot;")
            case "'": out.append("&apos;")
            default: out.append(ch)
            }
        }
        return out
    }

    private static func parseIntValue(_ raw: String?) -> Int? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        if let intValue = Int(raw) { return intValue }
        if let doubleValue = Double(raw), doubleValue.isFinite { return Int(doubleValue.rounded()) }
        return nil
    }

    private static func parseTopLevelLlsdMap(_ data: Data) -> [String: String]? {
        let delegate = LlsdMapParserDelegate()
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = delegate
        guard parser.parse(), delegate.foundRootMap else { return nil }
        return delegate.entries
    }

    private final class LlsdMapParserDelegate: NSObject, XMLParserDelegate {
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
            } else if currentKey != nil, Self.scalarTags.contains(tag) {
                capturingValue = true
                buffer = ""
            } else if currentKey != nil, tag == "undef" {
                currentKey = nil
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if capturingKey || capturingValue {
                buffer += string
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
            if tag == "key" && capturingKey {
                currentKey = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
                capturingKey = false
                buffer = ""
            } else if capturingValue, Self.scalarTags.contains(tag), let key = currentKey {
                let value = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
                if entries[key] == nil || !value.isEmpty {
                    entries[key] = value
                }
                currentKey = nil
                capturingValue = false
                buffer = ""
            }
        }
    }
}

/// Reusable ephemeral-session HTTP client for two-step `NewFileAgentInventory`
/// and `UpdateNotecardAgentInventory` capability uploads.
final class InventoryCapabilityUploadClient: Sendable {
    static let defaultStep1TimeoutSec: TimeInterval = 30
    static let defaultStep2TimeoutSec: TimeInterval = 60

    private let transport: any CapabilityHTTPTransport
    private let ephemeralTransport: EphemeralCapabilityHTTPTransport?

    init(transport: (any CapabilityHTTPTransport)? = nil) {
        if let transport {
            self.transport = transport
            self.ephemeralTransport = transport as? EphemeralCapabilityHTTPTransport
        } else {
            let ephemeral = EphemeralCapabilityHTTPTransport()
            self.transport = ephemeral
            self.ephemeralTransport = ephemeral
        }
    }

    /// Exposes the ephemeral `URLSessionConfiguration` for unit tests.
    var sessionConfiguration: URLSessionConfiguration? {
        ephemeralTransport?.configuration
    }

    /// Executes Step 1 + Step 2 of `NewFileAgentInventory`.
    func uploadNewFileAgentInventory(
        capUrl: String,
        request: NewFileAgentInventoryRequest,
        payload: Data,
        onQuote: (@MainActor (Int) -> Void)? = nil
    ) async throws -> CapabilityUploadCompletion {
        guard !payload.isEmpty else {
            throw AssetUploadBridgeError.invalidPayload("Upload payload is empty.")
        }
        guard let step1Url = validatedCapabilityURL(capUrl) else {
            throw AssetUploadBridgeError.invalidCapabilityUrl
        }
        let step1Body = InventoryUploadLlsdCodec.encodeNewFileAgentInventoryRequest(request)
        let quote = try await performStep1(capURL: step1Url, body: step1Body)
        await onQuote?(quote.uploadPrice)
        return try await performStep2(uploaderURL: quote.uploaderURL, payload: payload)
    }

    /// Executes Step 1 + Step 2 of `UpdateNotecardAgentInventory`.
    func updateNotecardAgentInventory(
        capUrl: String,
        itemId: UUID,
        encodedNotecardData: Data
    ) async throws -> CapabilityUploadCompletion {
        guard !encodedNotecardData.isEmpty else {
            throw AssetUploadBridgeError.invalidPayload("Notecard payload is empty.")
        }
        guard let step1Url = validatedCapabilityURL(capUrl) else {
            throw AssetUploadBridgeError.invalidCapabilityUrl
        }
        let step1Body = InventoryUploadLlsdCodec.encodeUpdateNotecardAgentInventoryRequest(itemId: itemId)
        let quote = try await performStep1(capURL: step1Url, body: step1Body)
        return try await performStep2(uploaderURL: quote.uploaderURL, payload: encodedNotecardData)
    }

    // MARK: - Private Two-Step Transport

    private func validatedCapabilityURL(_ raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              let host = url.host,
              !host.isEmpty else {
            return nil
        }
        if scheme == "https" {
            return url
        }
        if scheme == "http" && InventoryUploadLlsdCodec.isLocalTestingHost(host) {
            return url
        }
        return nil
    }

    private func performStep1(capURL: URL, body: Data) async throws -> CapabilityUploaderQuote {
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
        } catch {
            throw AssetUploadBridgeError.transportError(error.localizedDescription)
        }

        guard (200 ... 299).contains(response.statusCode) else {
            throw AssetUploadBridgeError.httpStatus(response.statusCode)
        }
        let allowLocalHttp = InventoryUploadLlsdCodec.allowsLocalHttpFallback(forCapabilityURL: capURL)
        return try InventoryUploadLlsdCodec.parseStep1UploaderResponse(
            data,
            allowInsecureLocalHttp: allowLocalHttp
        ).get()
    }

    private func performStep2(uploaderURL: URL, payload: Data) async throws -> CapabilityUploadCompletion {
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
        } catch {
            throw AssetUploadBridgeError.transportError(error.localizedDescription)
        }

        guard (200 ... 299).contains(response.statusCode) else {
            throw AssetUploadBridgeError.httpStatus(response.statusCode)
        }
        return try InventoryUploadLlsdCodec.parseStep2CompletionResponse(data).get()
    }
}
