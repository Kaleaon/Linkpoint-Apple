// LlsdXmlCodec.swift — Shared pure-Foundation LLSD XML serializer, escaping,
// integer parsing, and XMLParserDelegate map parser for Second Life / OpenSim
// HTTP capabilities (`NewFileAgentInventory`, `UpdateNotecardAgentInventory`,
// `AgentProfile`, and `ModifyMaterialParams`).
//
// Pure Foundation (no UIKit or `linkpoint_base` imports) with
// `#if canImport(FoundationXML)` so `Package.swift` compiles and unit-tests it
// directly on both macOS and Linux.

import Foundation
#if canImport(FoundationXML)
    import FoundationXML
#endif

/// Mesh resource metadata attached as `asset_resources` in Step 1 of
/// `NewFileAgentInventory` so Second Life / OpenSim computes live upload fees
/// and Land Impact weights before any L$ are charged.
struct MeshAssetResourcesQuote: Equatable, Sendable {
    let meshName: String
    let scaleX: Double
    let scaleY: Double
    let scaleZ: Double
    let highLodBytes: Int
    let mediumLodBytes: Int
    let lowLodBytes: Int
    let lowestLodBytes: Int
    let physicsShapeBytes: Int
    let physicsConvexBytes: Int
    let skinBytes: Int
    let submeshCount: Int
    let hasSkin: Bool
    let meshPayloadBytes: Data?
    let metric: String

    init(
        meshName: String,
        scaleX: Double = 1.0,
        scaleY: Double = 1.0,
        scaleZ: Double = 1.0,
        highLodBytes: Int,
        mediumLodBytes: Int = 0,
        lowLodBytes: Int = 0,
        lowestLodBytes: Int = 0,
        physicsShapeBytes: Int = 0,
        physicsConvexBytes: Int = 0,
        skinBytes: Int = 0,
        submeshCount: Int = 1,
        hasSkin: Bool = false,
        meshPayloadBytes: Data? = nil,
        metric: String = "v2_streaming"
    ) {
        self.meshName = meshName
        self.scaleX = scaleX.isFinite && scaleX > 0 ? scaleX : 1.0
        self.scaleY = scaleY.isFinite && scaleY > 0 ? scaleY : 1.0
        self.scaleZ = scaleZ.isFinite && scaleZ > 0 ? scaleZ : 1.0
        self.highLodBytes = max(highLodBytes, 0)
        self.mediumLodBytes = max(mediumLodBytes, 0)
        self.lowLodBytes = max(lowLodBytes, 0)
        self.lowestLodBytes = max(lowestLodBytes, 0)
        self.physicsShapeBytes = max(physicsShapeBytes, 0)
        self.physicsConvexBytes = max(physicsConvexBytes, 0)
        self.skinBytes = max(skinBytes, 0)
        self.submeshCount = max(submeshCount, 1)
        self.hasSkin = hasSkin
        self.meshPayloadBytes = meshPayloadBytes
        self.metric = metric
    }
}

/// Server-returned Land Impact weight breakdown from Step 1 of
/// `NewFileAgentInventory` for 3D mesh uploads.
struct MeshLandImpactWeights: Equatable, Sendable {
    let downloadWeight: Double?
    let physicsWeight: Double?
    let serverWeight: Double?

    var hasAnyWeight: Bool {
        downloadWeight != nil || physicsWeight != nil || serverWeight != nil
    }

    /// Second Life Land Impact is the maximum of Download, Physics, and Server weights.
    var landImpact: Double {
        max(downloadWeight ?? 0, max(physicsWeight ?? 0, serverWeight ?? 0))
    }
}

/// Shared pure-Foundation LLSD XML encoding, escaping, integer parsing, and
/// top-level map parsing helpers.
enum LlsdXmlCodec {
    static let llsdXmlContentType = "application/llsd+xml"
    static let octetStreamContentType = "application/octet-stream"

    /// Controls caller-specific scalar parsing behavior so each capability
    /// codec preserves exact runtime semantics.
    struct MapParseOptions: Equatable, Sendable {
        var trimValues: Bool
        var storeEmptyStringForUndef: Bool
        var preserveNonEmptyOnDuplicateKey: Bool
        var includeBinaryScalarTag: Bool

        init(
            trimValues: Bool = true,
            storeEmptyStringForUndef: Bool = true,
            preserveNonEmptyOnDuplicateKey: Bool = false,
            includeBinaryScalarTag: Bool = false
        ) {
            self.trimValues = trimValues
            self.storeEmptyStringForUndef = storeEmptyStringForUndef
            self.preserveNonEmptyOnDuplicateKey = preserveNonEmptyOnDuplicateKey
            self.includeBinaryScalarTag = includeBinaryScalarTag
        }

        static let `default` = MapParseOptions()
    }

    /// Parsed top-level LLSD map together with maps extracted from a named
    /// top-level `<array>` of `<map>` entries (e.g. `AgentProfile` `groups`).
    struct MapWithArrayOfMapsResult: Equatable, Sendable {
        let entries: [String: String]
        let arrayMaps: [[String: String]]
    }

    static func xmlEscape(_ text: String) -> String {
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

    static func parseIntValue(_ raw: String?) -> Int? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        if let intValue = Int(raw) { return intValue }
        // Session 1455: Int(Double) traps when the rounded
        // value is outside Int range, and these strings are
        // server-supplied LLSD scalars (upload cost, masks)
        // — "1e30" or a long digit run crashed the parse.
        // Int(exactly:) keeps in-range rounding identical
        // and returns nil instead of trapping out of range.
        if let doubleValue = Double(raw), doubleValue.isFinite {
            return Int(exactly: doubleValue.rounded())
        }
        return nil
    }

    static func parseDoubleValue(_ raw: String?) -> Double? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        guard let value = Double(raw), value.isFinite else { return nil }
        return value
    }

    /// Extracts Second Life / OpenSim mesh Land Impact weights from a parsed
    /// Step 1 `NewFileAgentInventory` LLSD response map.
    static func parseLandImpactWeights(from map: [String: String]) -> MeshLandImpactWeights? {
        let download = parseDoubleValue(map["mesh_streaming_cost"])
            ?? parseDoubleValue(map["streaming_cost"])
            ?? parseDoubleValue(map["download_weight"])
            ?? parseDoubleValue(map["resource_cost"])
        let physics = parseDoubleValue(map["mesh_physics_cost"])
            ?? parseDoubleValue(map["physics_cost"])
            ?? parseDoubleValue(map["physics_weight"])
        let server = parseDoubleValue(map["mesh_simulation_cost"])
            ?? parseDoubleValue(map["simulation_cost"])
            ?? parseDoubleValue(map["server_weight"])
            ?? parseDoubleValue(map["mesh_server_cost"])
        let weights = MeshLandImpactWeights(
            downloadWeight: download.map { max($0, 0) },
            physicsWeight: physics.map { max($0, 0) },
            serverWeight: server.map { max($0, 0) }
        )
        return weights.hasAnyWeight ? weights : nil
    }

    static func encodeNewFileAgentInventoryQuote(
        folderId: UUID,
        name: String,
        description: String,
        assetType: String,
        inventoryType: String,
        expectedUploadCost: Int,
        nextOwnerMask: Int,
        everyoneMask: Int = 0,
        groupMask: Int = 0,
        assetResources: MeshAssetResourcesQuote? = nil
    ) -> Data {
        let escapedName = xmlEscape(name)
        let escapedDescription = xmlEscape(description)
        let escapedAssetType = xmlEscape(assetType)
        let escapedInventoryType = xmlEscape(inventoryType)
        let assetResourcesXml: String
        if let resources = assetResources {
            let escapedMeshName = xmlEscape(resources.meshName)
            let escapedMetric = xmlEscape(resources.metric)
            let meshListEntries: String
            if let payload = resources.meshPayloadBytes, !payload.isEmpty {
                meshListEntries = "<binary encoding=\"base64\">\(payload.base64EncodedString())</binary>"
            } else {
                meshListEntries = ""
            }
            let hasSkinTag = resources.hasSkin ? "<boolean>1</boolean>" : "<boolean>0</boolean>"
            assetResourcesXml = "<key>asset_resources</key><map>"
                + "<key>instance_list</key><array><map>"
                + "<key>mesh</key><integer>0</integer>"
                + "<key>mesh_name</key><string>\(escapedMeshName)</string>"
                + "<key>scale</key><array><real>\(resources.scaleX)</real><real>\(resources.scaleY)</real><real>\(resources.scaleZ)</real></array>"
                + "</map></array>"
                + "<key>lod_byte_counts</key><map>"
                + "<key>high_lod</key><integer>\(resources.highLodBytes)</integer>"
                + "<key>medium_lod</key><integer>\(resources.mediumLodBytes)</integer>"
                + "<key>low_lod</key><integer>\(resources.lowLodBytes)</integer>"
                + "<key>lowest_lod</key><integer>\(resources.lowestLodBytes)</integer>"
                + "<key>physics_shape</key><integer>\(resources.physicsShapeBytes)</integer>"
                + "<key>physics_convex</key><integer>\(resources.physicsConvexBytes)</integer>"
                + "<key>skin</key><integer>\(resources.skinBytes)</integer>"
                + "<key>submesh_count</key><integer>\(resources.submeshCount)</integer>"
                + "<key>has_skin</key>\(hasSkinTag)"
                + "</map>"
                + "<key>mesh_list</key><array>\(meshListEntries)</array>"
                + "<key>metric</key><string>\(escapedMetric)</string>"
                + "<key>texture_list</key><array></array>"
                + "</map>"
        } else {
            assetResourcesXml = ""
        }
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <llsd><map>\
        \(assetResourcesXml)\
        <key>asset_type</key><string>\(escapedAssetType)</string>\
        <key>description</key><string>\(escapedDescription)</string>\
        <key>everyone_mask</key><integer>\(everyoneMask)</integer>\
        <key>expected_upload_cost</key><integer>\(expectedUploadCost)</integer>\
        <key>folder_id</key><uuid>\(folderId.uuidString.lowercased())</uuid>\
        <key>group_mask</key><integer>\(groupMask)</integer>\
        <key>inventory_type</key><string>\(escapedInventoryType)</string>\
        <key>name</key><string>\(escapedName)</string>\
        <key>next_owner_mask</key><integer>\(nextOwnerMask)</integer>\
        </map></llsd>
        """
        return Data(xml.utf8)
    }

    /// Canonical Second Life nil UUID (`00000000-0000-0000-0000-000000000000`).
    static let nilUuid = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!

    /// Parsed AISv3 `GET /category/{folderId}` thumbnail metadata for the
    /// requested category, its direct child folders, and its direct items.
    struct AisCategoryThumbnails: Equatable, Sendable {
        let categoryId: UUID?
        let hasCategoryThumbnail: Bool
        let categoryThumbnailId: UUID?
        let childFolderThumbnails: [UUID: UUID?]
        let itemThumbnails: [UUID: UUID?]
    }

    /// Normalizes a thumbnail UUID, mapping `nil`, `nilUuid`,
    /// and BoM sentinels (`IMG_USE_BAKED_*`) to `nil`
    /// (session 1880, Android fd4dbea4): a BoM sentinel
    /// names no thumbnail texture, so it clears like the
    /// null UUID at every layer this choke point feeds --
    /// inbound AIS parsing, folder/item thumbnail PATCH
    /// encoding, overlay application, and lookbook sync.
    /// Blank/invisible stay real thumbnail textures, as on
    /// texture uploads.
    static func normalizeThumbnailId(_ uuid: UUID?) -> UUID? {
        guard let uuid, uuid != nilUuid,
              !AvatarTextureSlots.isBomSentinel(uuid)
        else { return nil }
        return uuid
    }

    /// Parses an AISv3 / LLSD inventory `thumbnail` value into a non-nil `UUID`,
    /// or `nil` when absent, empty, malformed, equal to `nilUuid`, or a BoM
    /// sentinel (blank/invisible stay real thumbnail textures).
    ///
    /// Official Second Life Viewer encodes thumbnails as a map
    /// `{"asset_id": <uuid>}` (or an empty map `{}` when cleared). Direct
    /// UUID/string values are also tolerated for interoperability (matching
    /// `Linkpoint-Android`'s `InventoryThumbnailParsing.kt`).
    static func parseThumbnailId(fromRawValue raw: Any?) -> UUID? {
        let candidate: Any?
        if let map = raw as? [String: Any] {
            candidate = map["asset_id"]
        } else if let map = raw as? [String: Any?] {
            candidate = map["asset_id"] ?? nil
        } else {
            candidate = raw
        }
        guard let candidate else { return nil }
        let parsed: UUID?
        if let uuid = candidate as? UUID {
            parsed = uuid
        } else if let str = candidate as? String {
            let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
            parsed = trimmed.isEmpty ? nil : UUID(uuidString: trimmed)
        } else {
            parsed = nil
        }
        return normalizeThumbnailId(parsed)
    }

    /// Encodes an AISv3 `PATCH /category/{id}` or `PATCH /item/{id}` thumbnail
    /// payload as LLSD XML:
    /// - non-nil UUID: `{"thumbnail": {"asset_id": <uuid>}}`
    /// - nil, nil UUID, or BoM sentinel: `{"thumbnail": {}}`
    static func encodeThumbnailPatch(thumbnailId: UUID?) -> Data {
        let xml: String
        if let effective = normalizeThumbnailId(thumbnailId) {
            xml = """
            <?xml version="1.0" encoding="UTF-8"?>
            <llsd><map><key>thumbnail</key><map><key>asset_id</key><uuid>\(effective.uuidString.lowercased())</uuid></map></map></llsd>
            """
        } else {
            xml = """
            <?xml version="1.0" encoding="UTF-8"?>
            <llsd><map><key>thumbnail</key><map></map></map></llsd>
            """
        }
        return Data(xml.utf8)
    }

    /// Encodes an AISv3 `PATCH /item/{itemId}` inventory item properties update
    /// as LLSD XML matching `LLInventoryItem::asLLSD()`:
    /// - `name` (`<string>`) and `desc` (`<string>`) when present
    /// - `flags` (`<integer>`) when explicitly provided or when
    ///   `InventoryPropertiesPolicy.effectiveFlags(for:update:)` sets
    ///   `II_FLAGS_OBJECT_SLAM_PERM` for object permission edits
    /// - `permissions` (`<map>`) with `next_owner_mask`, `group_mask`,
    ///   `everyone_mask`, `group_id`, and `is_owner_group`
    /// - `sale_info` (`<map>`) with `sale_type` and `sale_price`
    /// Returns `nil` if `update` contains no fields to patch.
    static func encodeInventoryItemPropertiesPatch(
        item: InventoryItemInfo,
        update: InventoryItemPropertiesUpdate,
        flags: Int? = nil
    ) -> Data? {
        var entries: [String] = []
        if let name = update.name {
            entries.append("<key>name</key><string>\(xmlEscape(name))</string>")
        }
        if let description = update.description {
            entries.append("<key>desc</key><string>\(xmlEscape(description))</string>")
        }
        let resolvedFlags: Int? = {
            if let explicitFlags = flags {
                return explicitFlags
            }
            if let computed = InventoryPropertiesPolicy.effectiveFlags(for: item, update: update) {
                return computed | InventoryPropertiesPolicy.objectSlamPermFlag
            }
            return nil
        }()
        if let resolvedFlags {
            entries.append("<key>flags</key><integer>\(resolvedFlags)</integer>")
        }

        var permissionEntries: [String] = []
        if let nextOwnerMask = update.nextOwnerMask {
            permissionEntries.append(
                "<key>next_owner_mask</key><integer>\(Int32(bitPattern: nextOwnerMask))</integer>"
            )
        }
        if let groupMask = update.groupMask {
            permissionEntries.append(
                "<key>group_mask</key><integer>\(Int32(bitPattern: groupMask))</integer>"
            )
        }
        if let everyoneMask = update.everyoneMask {
            permissionEntries.append(
                "<key>everyone_mask</key><integer>\(Int32(bitPattern: everyoneMask))</integer>"
            )
        }
        if let groupId = update.groupId {
            permissionEntries.append(
                "<key>group_id</key><uuid>\(groupId.uuidString.lowercased())</uuid>"
            )
        }
        if let groupOwned = update.groupOwned {
            permissionEntries.append(
                "<key>is_owner_group</key><boolean>\(groupOwned ? "true" : "false")</boolean>"
            )
        }
        if !permissionEntries.isEmpty {
            entries.append("<key>permissions</key><map>\(permissionEntries.joined())</map>")
        }

        var saleEntries: [String] = []
        if let saleType = update.saleType {
            saleEntries.append("<key>sale_type</key><integer>\(saleType)</integer>")
        }
        if let salePrice = update.salePrice {
            saleEntries.append("<key>sale_price</key><integer>\(salePrice)</integer>")
        }
        if !saleEntries.isEmpty {
            entries.append("<key>sale_info</key><map>\(saleEntries.joined())</map>")
        }

        guard !entries.isEmpty else { return nil }
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <llsd><map>\(entries.joined())</map></llsd>
        """
        return Data(xml.utf8)
    }

    /// Encodes a Second Life `ChatSessionRequest` group/conference moderation
    /// request as LLSD XML:
    /// - Single-participant actions (`muteText`, `allowText`, `muteVoice`,
    ///   `allowVoice`) emit `method = "mute update"` with `params.agent_id`
    ///   and `params.mute_info.{text|voice}`. Returns `nil` if `targetAgentId`
    ///   is missing.
    /// - Session-wide actions (`muteAllText`, `allowAllText`, `muteAllVoice`,
    ///   `allowAllVoice`) emit `method = "session update"` with
    ///   `params.update_info.moderated_mode.{text|voice}`.
    static func encodeChatSessionModeration(
        sessionId: UUID,
        action: GroupChatModerationAction,
        targetAgentId: UUID? = nil
    ) -> Data? {
        let sessionUuid = sessionId.uuidString.lowercased()
        let method = xmlEscape(action.wireMethod)
        let channel = xmlEscape(action.wireChannel)
        let flag = action.isMute ? "true" : "false"
        let xml: String
        if action.isSessionWide {
            xml = """
            <?xml version="1.0" encoding="UTF-8"?>
            <llsd><map>\
            <key>method</key><string>\(method)</string>\
            <key>params</key><map>\
            <key>update_info</key><map>\
            <key>moderated_mode</key><map>\
            <key>\(channel)</key><boolean>\(flag)</boolean>\
            </map>\
            </map>\
            </map>\
            <key>session-id</key><uuid>\(sessionUuid)</uuid>\
            </map></llsd>
            """
        } else {
            guard let targetAgentId else { return nil }
            let targetUuid = targetAgentId.uuidString.lowercased()
            xml = """
            <?xml version="1.0" encoding="UTF-8"?>
            <llsd><map>\
            <key>method</key><string>\(method)</string>\
            <key>params</key><map>\
            <key>agent_id</key><uuid>\(targetUuid)</uuid>\
            <key>mute_info</key><map>\
            <key>\(channel)</key><boolean>\(flag)</boolean>\
            </map>\
            </map>\
            <key>session-id</key><uuid>\(sessionUuid)</uuid>\
            </map></llsd>
            """
        }
        return Data(xml.utf8)
    }

    /// Parses an AISv3 `GET /category/{folderId}` LLSD XML or LLSD JSON
    /// response, extracting `thumbnail.asset_id` metadata for the category,
    /// its child categories, and its items.
    static func parseAisCategoryThumbnails(_ data: Data) -> AisCategoryThumbnails? {
        if let rootMap = parseLlsdXmlRootMap(data) {
            return extractAisCategoryThumbnails(from: rootMap)
        }
        if let jsonObj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            return extractAisCategoryThumbnails(from: jsonObj)
        }
        return nil
    }

    /// Parses an LLSD XML payload into a recursive Foundation tree of
    /// `[String: Any]`, `[Any]`, `String`, and `NSNull`, with external entity
    /// resolution disabled.
    static func parseLlsdTree(_ data: Data) -> Any? {
        let delegate = LlsdTreeParserDelegate()
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = delegate
        guard parser.parse() else { return nil }
        return delegate.rootValue
    }

    static func parseLlsdXmlRootMap(_ data: Data) -> [String: Any]? {
        parseLlsdTree(data) as? [String: Any]
    }

    private static func extractAisCategoryThumbnails(from root: [String: Any]) -> AisCategoryThumbnails {
        let categoryId = firstNonNilUuid(in: root, keys: ["category_id", "folder_id", "id"])
        let hasCategoryThumbnail = root["thumbnail"] != nil
        let categoryThumbnailId = parseThumbnailId(fromRawValue: root["thumbnail"])

        var childFolderThumbnails: [UUID: UUID?] = [:]
        var itemThumbnails: [UUID: UUID?] = [:]

        let embedded = root["_embedded"] as? [String: Any]
        let rawCategories = embedded?["categories"] ?? root["categories"]
        for (keyId, catMap) in collectRecordMaps(from: rawCategories) {
            guard let fid = firstNonNilUuid(in: catMap, keys: ["category_id", "folder_id", "id"]) ?? keyId else {
                continue
            }
            if catMap["thumbnail"] != nil {
                childFolderThumbnails[fid] = parseThumbnailId(fromRawValue: catMap["thumbnail"])
            }
        }

        let rawItems = embedded?["items"] ?? root["items"]
        for (keyId, itemMap) in collectRecordMaps(from: rawItems) {
            guard let itemId = firstNonNilUuid(in: itemMap, keys: ["item_id", "id"]) ?? keyId else {
                continue
            }
            if itemMap["thumbnail"] != nil {
                itemThumbnails[itemId] = parseThumbnailId(fromRawValue: itemMap["thumbnail"])
            }
        }

        return AisCategoryThumbnails(
            categoryId: categoryId,
            hasCategoryThumbnail: hasCategoryThumbnail,
            categoryThumbnailId: categoryThumbnailId,
            childFolderThumbnails: childFolderThumbnails,
            itemThumbnails: itemThumbnails
        )
    }

    private static func collectRecordMaps(from raw: Any?) -> [(UUID?, [String: Any])] {
        if let array = raw as? [Any] {
            return array.compactMap { element in
                guard let dict = element as? [String: Any] else { return nil }
                return (nil, dict)
            }
        }
        if let dict = raw as? [String: Any] {
            return dict.compactMap { key, value in
                guard let record = value as? [String: Any] else { return nil }
                let parsedKey = normalizeThumbnailId(UUID(uuidString: key.trimmingCharacters(in: .whitespacesAndNewlines)))
                return (parsedKey, record)
            }
        }
        return []
    }

    private static func firstNonNilUuid(in map: [String: Any], keys: [String]) -> UUID? {
        for key in keys {
            if let uuid = parseThumbnailId(fromRawValue: map[key]) {
                return uuid
            }
        }
        return nil
    }

    /// Typed recursive LLSD value representation for pure-Foundation LLSD XML
    /// serialization and parsing (used by `.oxp` backup archives and capabilities).
    indirect enum LlsdValue: Equatable, Sendable {
        case undef
        case boolean(Bool)
        case integer(Int)
        case real(Double)
        case uuid(UUID)
        case string(String)
        case uri(String)
        case date(String)
        case binary(Data)
        case array([LlsdValue])
        case map([String: LlsdValue])

        var stringValue: String? {
            switch self {
            case .string(let s), .uri(let s), .date(let s): return s
            case .uuid(let u): return u.uuidString.lowercased()
            case .integer(let i): return String(i)
            case .real(let r): return String(r)
            case .boolean(let b): return b ? "true" : "false"
            default: return nil
            }
        }

        var intValue: Int? {
            switch self {
            case .integer(let i): return i
            case .real(let r): return r.isFinite ? Int(exactly: r.rounded()) : nil
            case .boolean(let b): return b ? 1 : 0
            case .string(let s): return LlsdXmlCodec.parseIntValue(s)
            default: return nil
            }
        }

        var doubleValue: Double? {
            switch self {
            case .real(let r): return r.isFinite ? r : nil
            case .integer(let i): return Double(i)
            case .string(let s): return LlsdXmlCodec.parseDoubleValue(s)
            default: return nil
            }
        }

        var boolValue: Bool? {
            switch self {
            case .boolean(let b): return b
            case .integer(let i): return i != 0
            case .string(let s):
                let lowered = s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if lowered == "true" || lowered == "1" { return true }
                if lowered == "false" || lowered == "0" || lowered.isEmpty { return false }
                return nil
            default: return nil
            }
        }

        var uuidValue: UUID? {
            switch self {
            case .uuid(let u): return u
            case .string(let s): return UUID(uuidString: s.trimmingCharacters(in: .whitespacesAndNewlines))
            default: return nil
            }
        }

        var arrayValue: [LlsdValue]? {
            if case .array(let arr) = self { return arr }
            return nil
        }

        var mapValue: [String: LlsdValue]? {
            if case .map(let dict) = self { return dict }
            return nil
        }

        var binaryValue: Data? {
            switch self {
            case .binary(let data): return data
            case .string(let s): return Data(base64Encoded: s)
            default: return nil
            }
        }
    }

    /// Serializes a typed `LlsdValue` tree into canonical UTF-8 LLSD XML
    /// (`<?xml version="1.0" encoding="UTF-8"?><llsd>...</llsd>`), sorting map
    /// keys lexicographically for deterministic output.
    static func encodeLlsdXml(_ value: LlsdValue) -> Data {
        var xml = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<llsd>"
        appendLlsdXml(value, to: &xml)
        xml.append("</llsd>\n")
        return Data(xml.utf8)
    }

    private static func appendLlsdXml(_ value: LlsdValue, to out: inout String) {
        switch value {
        case .undef:
            out.append("<undef />")
        case .boolean(let b):
            out.append(b ? "<boolean>true</boolean>" : "<boolean>false</boolean>")
        case .integer(let i):
            out.append("<integer>\(i)</integer>")
        case .real(let r):
            let safe = r.isFinite ? r : 0.0
            out.append("<real>\(safe)</real>")
        case .uuid(let u):
            out.append("<uuid>\(u.uuidString.lowercased())</uuid>")
        case .string(let s):
            out.append("<string>\(xmlEscape(s))</string>")
        case .uri(let u):
            out.append("<uri>\(xmlEscape(u))</uri>")
        case .date(let d):
            out.append("<date>\(xmlEscape(d))</date>")
        case .binary(let data):
            out.append("<binary encoding=\"base64\">\(data.base64EncodedString())</binary>")
        case .array(let elements):
            out.append("<array>")
            for item in elements {
                appendLlsdXml(item, to: &out)
            }
            out.append("</array>")
        case .map(let dict):
            out.append("<map>")
            for key in dict.keys.sorted() {
                if let entry = dict[key] {
                    out.append("<key>\(xmlEscape(key))</key>")
                    appendLlsdXml(entry, to: &out)
                }
            }
            out.append("</map>")
        }
    }

    /// Parses an LLSD XML payload into a typed `LlsdValue` tree with external
    /// entity resolution disabled and a strict nesting-depth cap (`maxDepth`)
    /// so untrusted `.oxp` manifests cannot trigger stack/memory exhaustion.
    static func parseLlsdValue(_ data: Data, maxDepth: Int = 32) -> LlsdValue? {
        let delegate = LlsdTypedParserDelegate(maxDepth: max(maxDepth, 1))
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = delegate
        guard parser.parse(), !delegate.failed else { return nil }
        return delegate.rootValue
    }

    /// Parses the top-level `<llsd><map>...</map></llsd>` into a flat
    /// `[key: value]` dictionary with external entity resolution disabled.
    static func parseTopLevelMap(
        _ data: Data,
        options: MapParseOptions = .default
    ) -> [String: String]? {
        let delegate = LlsdMapParserDelegate(options: options, targetArrayKey: nil)
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = delegate
        guard parser.parse(), delegate.foundRootMap else { return nil }
        return delegate.entries
    }

    /// Parses the top-level `<llsd><map>...</map></llsd>` plus any nested
    /// `<map>` elements inside `<key>\(arrayKey)</key><array>...</array>`,
    /// with external entity resolution disabled.
    static func parseTopLevelMapWithArrayOfMaps(
        _ data: Data,
        arrayKey: String,
        options: MapParseOptions = .default
    ) -> MapWithArrayOfMapsResult? {
        let delegate = LlsdMapParserDelegate(options: options, targetArrayKey: arrayKey)
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = delegate
        guard parser.parse(), delegate.foundRootMap else { return nil }
        return MapWithArrayOfMapsResult(
            entries: delegate.entries,
            arrayMaps: delegate.arrayMaps
        )
    }
}

private final class LlsdMapParserDelegate: NSObject, XMLParserDelegate {
    private static let baseScalarTags: Set<String> = [
        "string", "integer", "real", "uuid", "uri", "boolean", "date",
    ]
    private static let scalarTagsWithBinary: Set<String> = [
        "string", "integer", "real", "uuid", "uri", "boolean", "date", "binary",
    ]

    private let options: LlsdXmlCodec.MapParseOptions
    private let scalarTags: Set<String>
    private let targetArrayKey: String?

    var foundRootMap = false
    var entries: [String: String] = [:]
    var arrayMaps: [[String: String]] = []

    private var mapDepth = 0
    private var inTargetArray = false
    private var targetArrayDepth = 0
    private var currentTopKey: String?
    private var currentNestedKey: String?
    private var currentNestedMap: [String: String] = [:]
    private var capturingKey = false
    private var capturingValue = false
    private var buffer = ""

    init(options: LlsdXmlCodec.MapParseOptions, targetArrayKey: String?) {
        self.options = options
        self.scalarTags = options.includeBinaryScalarTag
            ? Self.scalarTagsWithBinary
            : Self.baseScalarTags
        self.targetArrayKey = targetArrayKey
    }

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
            } else if mapDepth == 2 {
                if inTargetArray, targetArrayDepth == 1 {
                    currentNestedMap = [:]
                    currentNestedKey = nil
                } else {
                    currentTopKey = nil
                }
            }
            return
        }
        if tag == "array" {
            if inTargetArray {
                targetArrayDepth += 1
            } else if mapDepth == 1, let targetArrayKey, currentTopKey == targetArrayKey {
                inTargetArray = true
                targetArrayDepth = 1
                currentTopKey = nil
            } else if mapDepth == 1 {
                currentTopKey = nil
            }
            return
        }
        if mapDepth == 1 {
            if tag == "key" {
                capturingKey = true
                buffer = ""
            } else if currentTopKey != nil, scalarTags.contains(tag) {
                capturingValue = true
                buffer = ""
            } else if tag == "undef", let key = currentTopKey {
                if options.storeEmptyStringForUndef {
                    entries[key] = ""
                }
                currentTopKey = nil
            }
        } else if mapDepth == 2, inTargetArray, targetArrayDepth == 1 {
            if tag == "key" {
                capturingKey = true
                buffer = ""
            } else if currentNestedKey != nil, scalarTags.contains(tag) {
                capturingValue = true
                buffer = ""
            } else if tag == "undef" {
                currentNestedKey = nil
            }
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
            if mapDepth == 2, inTargetArray, targetArrayDepth == 1 {
                arrayMaps.append(currentNestedMap)
                currentNestedMap = [:]
                currentNestedKey = nil
            }
            mapDepth = max(0, mapDepth - 1)
            return
        }
        if tag == "array", inTargetArray {
            targetArrayDepth = max(0, targetArrayDepth - 1)
            if targetArrayDepth == 0 {
                inTargetArray = false
            }
            return
        }
        if mapDepth == 1 {
            if tag == "key", capturingKey {
                currentTopKey = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
                capturingKey = false
                buffer = ""
            } else if scalarTags.contains(tag), capturingValue {
                if let key = currentTopKey {
                    let value = options.trimValues
                        ? buffer.trimmingCharacters(in: .whitespacesAndNewlines)
                        : buffer
                    if !options.preserveNonEmptyOnDuplicateKey || entries[key] == nil || !value.isEmpty {
                        entries[key] = value
                    }
                }
                capturingValue = false
                currentTopKey = nil
                buffer = ""
            }
        } else if mapDepth == 2, inTargetArray, targetArrayDepth == 1 {
            if tag == "key", capturingKey {
                currentNestedKey = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
                capturingKey = false
                buffer = ""
            } else if scalarTags.contains(tag), capturingValue {
                if let key = currentNestedKey {
                    let value = options.trimValues
                        ? buffer.trimmingCharacters(in: .whitespacesAndNewlines)
                        : buffer
                    currentNestedMap[key] = value
                }
                capturingValue = false
                currentNestedKey = nil
                buffer = ""
            }
        }
    }
}

/// Recursive LLSD XML parser supporting nested `<map>` and `<array>` containers
/// for AISv3 `GET /category/{folderId}` responses.
private final class LlsdTreeParserDelegate: NSObject, XMLParserDelegate {
    private enum Container {
        case map([String: Any], pendingKey: String?)
        case array([Any])
    }

    private static let scalarTags: Set<String> = [
        "string", "integer", "real", "uuid", "uri", "boolean", "date", "binary",
    ]

    var rootValue: Any?

    private var stack: [Container] = []
    private var capturingKey = false
    private var capturingScalar = false
    private var buffer = ""

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        let tag = elementName.lowercased()
        switch tag {
        case "map":
            stack.append(.map([:], pendingKey: nil))
        case "array":
            stack.append(.array([]))
        case "key":
            capturingKey = true
            buffer = ""
        case "undef":
            commitValue(NSNull())
        default:
            if Self.scalarTags.contains(tag) {
                capturingScalar = true
                buffer = ""
            }
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if capturingKey || capturingScalar {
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
        switch tag {
        case "map":
            if case .map(let dict, _) = stack.popLast() {
                commitValue(dict)
            }
        case "array":
            if case .array(let arr) = stack.popLast() {
                commitValue(arr)
            }
        case "key":
            let key = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
            capturingKey = false
            buffer = ""
            if case .map(let dict, _) = stack.last {
                stack[stack.count - 1] = .map(dict, pendingKey: key)
            }
        default:
            if capturingScalar, Self.scalarTags.contains(tag) {
                let value = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
                capturingScalar = false
                buffer = ""
                commitValue(value)
            }
        }
    }

    private func commitValue(_ value: Any) {
        guard let top = stack.last else {
            rootValue = value
            return
        }
        switch top {
        case .map(var dict, let pendingKey):
            if let key = pendingKey {
                dict[key] = value
            }
            stack[stack.count - 1] = .map(dict, pendingKey: nil)
        case .array(var arr):
            arr.append(value)
            stack[stack.count - 1] = .array(arr)
        }
    }
}

/// Depth-bounded typed LLSD XML parser delegate for untrusted `.oxp` manifests.
private final class LlsdTypedParserDelegate: NSObject, XMLParserDelegate {
    private enum Container {
        case map([String: LlsdXmlCodec.LlsdValue], pendingKey: String?)
        case array([LlsdXmlCodec.LlsdValue])
    }

    private static let scalarTags: Set<String> = [
        "string", "integer", "real", "uuid", "uri", "boolean", "date", "binary",
    ]

    private let maxDepth: Int
    var rootValue: LlsdXmlCodec.LlsdValue?
    var failed = false

    private var stack: [Container] = []
    private var seenLlsdRoot = false
    private var capturingKey = false
    private var capturingScalarTag: String?
    private var binaryEncoding: String?
    private var buffer = ""

    init(maxDepth: Int) {
        self.maxDepth = maxDepth
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        guard !failed else { return }
        let tag = elementName.lowercased()
        if tag == "llsd" {
            seenLlsdRoot = true
            return
        }
        guard seenLlsdRoot else {
            failed = true
            parser.abortParsing()
            return
        }
        switch tag {
        case "map":
            guard stack.count < maxDepth else {
                failed = true
                parser.abortParsing()
                return
            }
            stack.append(.map([:], pendingKey: nil))
        case "array":
            guard stack.count < maxDepth else {
                failed = true
                parser.abortParsing()
                return
            }
            stack.append(.array([]))
        case "key":
            capturingKey = true
            buffer = ""
        case "undef":
            commitValue(.undef)
        default:
            if Self.scalarTags.contains(tag) {
                capturingScalarTag = tag
                binaryEncoding = attributeDict["encoding"]?.lowercased()
                buffer = ""
            }
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard !failed else { return }
        if capturingKey || capturingScalarTag != nil {
            buffer.append(string)
        }
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        guard !failed else { return }
        let tag = elementName.lowercased()
        switch tag {
        case "map":
            if case .map(let dict, _) = stack.popLast() {
                commitValue(.map(dict))
            }
        case "array":
            if case .array(let arr) = stack.popLast() {
                commitValue(.array(arr))
            }
        case "key":
            let key = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
            capturingKey = false
            buffer = ""
            if case .map(let dict, _) = stack.last {
                stack[stack.count - 1] = .map(dict, pendingKey: key)
            }
        default:
            if let scalarTag = capturingScalarTag, scalarTag == tag {
                let raw = buffer
                let encoding = binaryEncoding
                capturingScalarTag = nil
                binaryEncoding = nil
                buffer = ""
                commitValue(parseScalar(tag: scalarTag, raw: raw, binaryEncoding: encoding))
            }
        }
    }

    private func parseScalar(
        tag: String,
        raw: String,
        binaryEncoding: String?
    ) -> LlsdXmlCodec.LlsdValue {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        switch tag {
        case "string":
            return .string(raw)
        case "uri":
            return .uri(trimmed)
        case "date":
            return .date(trimmed)
        case "boolean":
            let lower = trimmed.lowercased()
            return .boolean(lower == "true" || lower == "1")
        case "integer":
            return .integer(LlsdXmlCodec.parseIntValue(trimmed) ?? 0)
        case "real":
            return .real(LlsdXmlCodec.parseDoubleValue(trimmed) ?? 0.0)
        case "uuid":
            return .uuid(UUID(uuidString: trimmed) ?? LlsdXmlCodec.nilUuid)
        case "binary":
            if binaryEncoding == "base16" {
                return .binary(Self.decodeHex(trimmed))
            }
            return .binary(Data(base64Encoded: trimmed, options: .ignoreUnknownCharacters) ?? Data())
        default:
            return .string(trimmed)
        }
    }

    private static func decodeHex(_ hex: String) -> Data {
        let chars = Array(hex.filter { !$0.isWhitespace })
        guard chars.count % 2 == 0 else { return Data() }
        var out = Data()
        out.reserveCapacity(chars.count / 2)
        var idx = 0
        while idx < chars.count {
            if let byte = UInt8(String(chars[idx ... idx + 1]), radix: 16) {
                out.append(byte)
            }
            idx += 2
        }
        return out
    }

    private func commitValue(_ value: LlsdXmlCodec.LlsdValue) {
        guard let top = stack.last else {
            rootValue = value
            return
        }
        switch top {
        case .map(var dict, let pendingKey):
            if let key = pendingKey {
                dict[key] = value
            }
            stack[stack.count - 1] = .map(dict, pendingKey: nil)
        case .array(var arr):
            arr.append(value)
            stack[stack.count - 1] = .array(arr)
        }
    }
}
