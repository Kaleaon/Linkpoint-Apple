// ModifyMaterialParamsClient.swift — Pure-Swift HTTP/LLSD client for Second Life's
// `ModifyMaterialParams` capability (glTF PBR base materials and face overrides).
//
// Sends exactly one batched LLSD XML array POST per user edit for all valid
// deduplicated faces from `BuildStudioAssetPickerPolicy.validBatchSides`,
// enforcing `EndpointSecurityPolicy` URL validation and `HttpResponseCapPolicy`
// response caps.
//
// Pure Foundation (no UIKit or `linkpoint_base` imports) so `Package.swift`
// compiles and unit-tests it directly on Linux and macOS without Xcode.

import Foundation
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
#if canImport(FoundationXML)
    import FoundationXML
#endif

/// One batched element in a `ModifyMaterialParams` LLSD array request.
/// Matches Second Life's `LLGLTFMaterialList` / `linkpoint-base` `MaterialUpdate`:
/// each element carries either `asset_id` or `gltf_json`, never both.
enum ModifyMaterialParamsUpdate: Equatable, Sendable {
    /// Applies a glTF material inventory asset UUID to `side`.
    case applyAsset(objectId: UUID, side: Int, assetId: UUID)
    /// Applies a glTF 2.0 JSON override string to `side` (empty string clears overrides).
    case modifyOverride(objectId: UUID, side: Int, gltfJson: String)

    var objectId: UUID {
        switch self {
        case .applyAsset(let objectId, _, _), .modifyOverride(let objectId, _, _):
            return objectId
        }
    }

    var side: Int {
        switch self {
        case .applyAsset(_, let side, _), .modifyOverride(_, let side, _):
            return side
        }
    }
}

/// Pure-Swift LLSD XML & glTF JSON codec for `ModifyMaterialParams`.
enum ModifyMaterialParamsLlsdCodec {
    static let llsdXmlContentType = "application/llsd+xml"
    /// Official viewer `MAX_TASK_UPDATES` cap per `ModifyMaterialParams` POST.
    static let maxMaterialUpdates = 255

    /// Encodes a `BuildStudioPbrEditorState` override into a glTF 2.0 JSON document
    /// (single material at index 0, matching `linkpoint-base` `GltfMaterial.toGltfJson()`).
    static func encodeGltfOverrideJson(from state: BuildStudioPbrEditorState) -> String {
        var textures: [[String: Any]] = []
        var images: [[String: Any]] = []
        var slotIndices: [PbrTextureSlot: Int] = [:]

        for slot in PbrTextureSlot.allCases {
            if let assetId = state.textureId(for: slot),
               assetId != BuildStudioAssetPickerPolicy.nilUuid {
                let index = textures.count
                slotIndices[slot] = index
                textures.append(["source": images.count])
                images.append(["uri": assetId.uuidString.lowercased()])
            }
        }

        var pbr: [String: Any] = [
            "metallicFactor": Double(state.metallicFactor),
            "roughnessFactor": Double(state.roughnessFactor),
        ]
        if state.alpha < 1.0 {
            pbr["baseColorFactor"] = [1.0, 1.0, 1.0, Double(state.alpha)]
        }
        if let baseColorIndex = slotIndices[.baseColor] {
            pbr["baseColorTexture"] = ["index": baseColorIndex]
        }
        if let metallicRoughnessIndex = slotIndices[.metallicRoughness] {
            pbr["metallicRoughnessTexture"] = ["index": metallicRoughnessIndex]
        }

        var material: [String: Any] = [
            "pbrMetallicRoughness": pbr,
        ]
        if let normalIndex = slotIndices[.normal] {
            material["normalTexture"] = ["index": normalIndex]
        }
        if let emissiveIndex = slotIndices[.emissive] {
            material["emissiveTexture"] = ["index": emissiveIndex]
        }
        if state.alpha < 1.0 {
            material["alphaMode"] = "BLEND"
        }

        var root: [String: Any] = [
            "asset": ["version": "2.0"],
            "materials": [material],
        ]
        if !textures.isEmpty {
            root["textures"] = textures
            root["images"] = images
        }

        guard let data = try? JSONSerialization.data(withJSONObject: root, options: [.sortedKeys]),
              let json = String(data: data, encoding: .utf8) else {
            return "{\"asset\":{\"version\":\"2.0\"},\"materials\":[{}]}"
        }
        return json
    }

    /// Builds one complete batch of `ModifyMaterialParamsUpdate` elements for all valid
    /// deduplicated faces from `BuildStudioAssetPickerPolicy.validBatchSides`.
    /// Returns an empty array if `objectId` is NIL, no valid faces exist, the batch
    /// exceeds `maxMaterialUpdates`, or `state` has no assignable base material.
    static func buildBatchUpdates(
        objectId: UUID,
        sides: [Int],
        state: BuildStudioPbrEditorState
    ) -> [ModifyMaterialParamsUpdate] {
        guard objectId != BuildStudioAssetPickerPolicy.nilUuid else { return [] }
        let validSides = BuildStudioAssetPickerPolicy.validBatchSides(sides)
        guard !validSides.isEmpty, validSides.count <= maxMaterialUpdates else { return [] }

        let updates: [ModifyMaterialParamsUpdate]
        if state.hasOverrides {
            let gltfJson = encodeGltfOverrideJson(from: state)
            updates = validSides.map { side in
                .modifyOverride(objectId: objectId, side: side, gltfJson: gltfJson)
            }
        } else if let baseMaterialId = state.baseMaterialId,
                  baseMaterialId != BuildStudioAssetPickerPolicy.nilUuid {
            updates = validSides.map { side in
                .applyAsset(objectId: objectId, side: side, assetId: baseMaterialId)
            }
        } else {
            return []
        }

        guard case .flushOnce = BuildStudioAssetPickerPolicy.batchDecision(
            inFlight: false,
            sides: validSides,
            queuedCount: updates.count
        ) else {
            return []
        }
        return updates
    }

    /// Encodes a batch of updates into a single LLSD XML `<array>` payload.
    static func encodeBatchXml(_ updates: [ModifyMaterialParamsUpdate]) -> Data {
        var xml = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<llsd><array>"
        for update in updates {
            let objectUuid = update.objectId.uuidString.lowercased()
            xml += "<map>"
            xml += "<key>object_id</key><uuid>\(objectUuid)</uuid>"
            xml += "<key>side</key><integer>\(update.side)</integer>"
            switch update {
            case .applyAsset(_, _, let assetId):
                xml += "<key>asset_id</key><uuid>\(assetId.uuidString.lowercased())</uuid>"
            case .modifyOverride(_, _, let gltfJson):
                xml += "<key>gltf_json</key><string>\(escapeXml(gltfJson))</string>"
            }
            xml += "</map>"
        }
        xml += "</array></llsd>"
        return Data(xml.utf8)
    }

    /// Parses a 2xx `ModifyMaterialParams` LLSD XML response body.
    /// Accepts Second Life `<boolean>true</boolean>`, OpenSim `<integer>1</integer>`,
    /// and empty 2xx bodies; rejects `<boolean>false</boolean>`, `<integer>0</integer>`,
    /// explicit `<key>error</key>` responses, and malformed non-XML payloads.
    static func parseResponse(_ data: Data) -> Bool {
        let trimmed = String(decoding: data, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return true
        }
        let parser = XMLParser(data: data)
        let delegate = ModifyMaterialParamsResponseParser()
        parser.delegate = delegate
        guard parser.parse(), delegate.foundRootMap else {
            return false
        }
        if let successValue = delegate.entries["success"]?.lowercased() {
            return successValue == "true" || successValue == "1"
        }
        if let errorValue = delegate.entries["error"], !errorValue.isEmpty {
            return false
        }
        return true
    }

    static func escapeXml(_ text: String) -> String {
        var out = ""
        out.reserveCapacity(text.count)
        for char in text {
            switch char {
            case "&": out.append("&amp;")
            case "<": out.append("&lt;")
            case ">": out.append("&gt;")
            case "\"": out.append("&quot;")
            case "'": out.append("&apos;")
            default: out.append(char)
            }
        }
        return out
    }
}

private final class ModifyMaterialParamsResponseParser: NSObject, XMLParserDelegate {
    private static let scalarTags: Set<String> = [
        "string", "integer", "real", "boolean", "uuid", "uri", "date", "binary",
    ]

    private(set) var entries: [String: String] = [:]
    private(set) var foundRootMap = false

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

/// Pure-Swift HTTP client for batched `ModifyMaterialParams` capability commits.
final class ModifyMaterialParamsClient {
    typealias Transport = (URLRequest) async throws -> (Data, Int)

    private let transport: Transport

    init(transport: @escaping Transport) {
        self.transport = transport
    }

    /// Validates `capabilityUrl`, encodes one batched LLSD XML POST for all valid faces,
    /// and returns `true` only when the simulator confirms with HTTP 2xx and a non-refusal body.
    func commitBatch(
        capabilityUrl: String,
        objectId: UUID,
        sides: [Int],
        state: BuildStudioPbrEditorState,
        endpointPolicy: EndpointSecurityPolicy = .publicOnly
    ) async throws -> Bool {
        let trimmedUrl = capabilityUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedUrl.isEmpty,
              let validatedUrl = try? endpointPolicy.validateUrl(trimmedUrl) else {
            return false
        }

        let updates = ModifyMaterialParamsLlsdCodec.buildBatchUpdates(
            objectId: objectId,
            sides: sides,
            state: state
        )
        guard !updates.isEmpty else {
            return false
        }

        var request = NotecardFetchSession.makeRequest(url: validatedUrl)
        request.httpMethod = "POST"
        request.setValue(ModifyMaterialParamsLlsdCodec.llsdXmlContentType, forHTTPHeaderField: "Content-Type")
        request.setValue(ModifyMaterialParamsLlsdCodec.llsdXmlContentType, forHTTPHeaderField: "Accept")
        request.httpBody = ModifyMaterialParamsLlsdCodec.encodeBatchXml(updates)

        let (data, status) = try await transport(request)
        guard (200 ... 299).contains(status) else {
            return false
        }
        return ModifyMaterialParamsLlsdCodec.parseResponse(data)
    }
}
