// PathfindingCapabilityGateway.swift — Pure-Swift HTTP/LLSD client, codec,
// policy filters, and observable store for Second Life Pathfinding capabilities
// (`RetrieveNavMeshSrc`, `NavMeshGenerationStatus`, `RegionObjects`,
// `ObjectNavMeshProperties`, `TerrainNavMeshProperties`, `CharacterProperties`,
// and `AgentState`) plus `/message/NavMeshStatusUpdate` and
// `/message/AgentStateUpdate` event-queue notifications.
//
// Compiled in `LinkpointCore` (pure Foundation + Observation, zero UIKit or
// `linkpoint_base` imports) so SwiftPM unit tests verify LLSD serialization,
// capability security filtering, HTTP 404/410 expiry, linkset filtering,
// character CPU sorting, and estate authority gating on macOS and Linux.

import Foundation
import Observation
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
#if canImport(FoundationXML)
    import FoundationXML
#endif

// MARK: - Capability Keys & Event Queue Names

/// Canonical Second Life simulator capability keys for Pathfinding
/// (matching `secondlife/viewer` `indra/newview/llpathfindingmanager.cpp`).
public enum PathfindingCapabilityKey {
    public static let retrieveNavMeshSrc = "RetrieveNavMeshSrc"
    public static let navMeshGenerationStatus = "NavMeshGenerationStatus"
    public static let regionObjects = "RegionObjects"
    public static let objectNavMeshProperties = "ObjectNavMeshProperties"
    public static let terrainNavMeshProperties = "TerrainNavMeshProperties"
    public static let characterProperties = "CharacterProperties"
    public static let agentState = "AgentState"

    public static let allKeys: [String] = [
        retrieveNavMeshSrc,
        navMeshGenerationStatus,
        regionObjects,
        objectNavMeshProperties,
        terrainNavMeshProperties,
        characterProperties,
        agentState,
    ]
}

/// Canonical Second Life event-queue notification paths for Pathfinding.
public enum PathfindingEventQueueMessage {
    public static let navMeshStatusUpdate = "/message/NavMeshStatusUpdate"
    public static let agentStateUpdate = "/message/AgentStateUpdate"
}

// MARK: - Domain Models

/// Region navmesh status reported by `NavMeshGenerationStatus` and
/// `/message/NavMeshStatusUpdate`.
public enum PathfindingNavMeshStatus: String, Equatable, Hashable, Sendable {
    case ok
    case dirty
    case rebuilding
    case unknown

    public var displayLabel: String {
        switch self {
        case .ok: return "OK"
        case .dirty: return "Dirty"
        case .rebuilding: return "Rebuilding"
        case .unknown: return "Unknown"
        }
    }

    public static func parse(_ raw: String?) -> PathfindingNavMeshStatus {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return .unknown
        }
        switch trimmed.lowercased() {
        case "ok", "complete", "ready", "clean", "0":
            return .ok
        case "dirty", "pending", "outdated", "stale", "1":
            return .dirty
        case "rebuilding", "building", "generating", "in_progress", "2":
            return .rebuilding
        default:
            return .unknown
        }
    }
}

/// Snapshot of region navmesh generation status and version metadata.
public struct PathfindingNavMeshSnapshot: Equatable, Sendable {
    public let status: PathfindingNavMeshStatus
    public let version: Int
    public let regionId: UUID?

    public init(
        status: PathfindingNavMeshStatus = .unknown,
        version: Int = 0,
        regionId: UUID? = nil
    ) {
        self.status = status
        self.version = max(0, version)
        self.regionId = regionId
    }
}

/// Agent pathfinding permissions reported by `AgentState` and
/// `/message/AgentStateUpdate`.
public struct PathfindingAgentState: Equatable, Sendable {
    public let canModifyNavMesh: Bool
    public let canModifyTerrain: Bool

    public init(
        canModifyNavMesh: Bool = false,
        canModifyTerrain: Bool = false
    ) {
        self.canModifyNavMesh = canModifyNavMesh
        self.canModifyTerrain = canModifyTerrain
    }
}

/// Editable linkset pathfinding use types matching Second Life
/// `LLPathfindingLinkset::ELinksetUse` and Firestorm `LLFloaterPathfindingLinksets`.
public enum PathfindingLinksetUseType: Int, CaseIterable, Identifiable, Equatable, Hashable, Sendable {
    case walkable = 0
    case staticObstacle = 1
    case dynamicObstacle = 2
    case materialVolume = 3
    case exclusionVolume = 4
    case dynamicPhantom = 5

    public var id: Int { rawValue }

    public var displayLabel: String {
        switch self {
        case .walkable: return "Walkable"
        case .staticObstacle: return "Static Obstacle"
        case .dynamicObstacle: return "Dynamic Obstacle"
        case .materialVolume: return "Material Volume"
        case .exclusionVolume: return "Exclusion Volume"
        case .dynamicPhantom: return "Dynamic Phantom"
        }
    }

    public var wireKey: String {
        switch self {
        case .walkable: return "walkable"
        case .staticObstacle: return "static_obstacle"
        case .dynamicObstacle: return "dynamic_obstacle"
        case .materialVolume: return "material_volume"
        case .exclusionVolume: return "exclusion_volume"
        case .dynamicPhantom: return "dynamic_phantom"
        }
    }

    public static func parse(intValue: Int) -> PathfindingLinksetUseType? {
        PathfindingLinksetUseType(rawValue: intValue)
    }

    public static func parse(stringValue: String?) -> PathfindingLinksetUseType? {
        guard let trimmed = stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        if let intVal = Int(trimmed) {
            return parse(intValue: intVal)
        }
        switch trimmed.lowercased().replacingOccurrences(of: " ", with: "_") {
        case "walkable": return .walkable
        case "static_obstacle", "staticobstacle": return .staticObstacle
        case "dynamic_obstacle", "dynamicobstacle", "movable_obstacle", "movableobstacle":
            return .dynamicObstacle
        case "material_volume", "materialvolume": return .materialVolume
        case "exclusion_volume", "exclusionvolume": return .exclusionVolume
        case "dynamic_phantom", "dynamicphantom", "movable_phantom", "movablephantom":
            return .dynamicPhantom
        default:
            return nil
        }
    }
}

/// Pathfinding walkability coefficients A through D (each clamped to `0...100`).
public struct PathfindingWalkabilityCoefficients: Equatable, Hashable, Sendable {
    public static let minValue = 0
    public static let maxValue = 100
    public static let `default` = PathfindingWalkabilityCoefficients(a: 100, b: 100, c: 100, d: 100)

    public var a: Int
    public var b: Int
    public var c: Int
    public var d: Int

    public init(a: Int = 100, b: Int = 100, c: Int = 100, d: Int = 100) {
        self.a = Self.clamp(a)
        self.b = Self.clamp(b)
        self.c = Self.clamp(c)
        self.d = Self.clamp(d)
    }

    public func clamped() -> PathfindingWalkabilityCoefficients {
        PathfindingWalkabilityCoefficients(a: a, b: b, c: c, d: d)
    }

    public static func clamp(_ value: Int) -> Int {
        max(minValue, min(maxValue, value))
    }
}

/// Region linkset entry merged from `RegionObjects` and `ObjectNavMeshProperties`.
public struct PathfindingLinksetRecord: Identifiable, Equatable, Hashable, Sendable {
    public let id: UUID
    public let localId: Int64?
    public let name: String
    public let descriptionText: String
    public let ownerId: UUID?
    public let ownerName: String
    public let isGroupOwned: Bool
    public let landImpact: Int
    public var useType: PathfindingLinksetUseType
    public var coefficients: PathfindingWalkabilityCoefficients
    public let isModifiable: Bool
    public let isTerrain: Bool
    public let positionX: Float
    public let positionY: Float
    public let positionZ: Float

    public init(
        id: UUID,
        localId: Int64? = nil,
        name: String = "",
        descriptionText: String = "",
        ownerId: UUID? = nil,
        ownerName: String = "",
        isGroupOwned: Bool = false,
        landImpact: Int = 0,
        useType: PathfindingLinksetUseType = .walkable,
        coefficients: PathfindingWalkabilityCoefficients = .default,
        isModifiable: Bool = true,
        isTerrain: Bool = false,
        positionX: Float = 0,
        positionY: Float = 0,
        positionZ: Float = 0
    ) {
        self.id = id
        self.localId = localId
        self.name = name
        self.descriptionText = descriptionText
        self.ownerId = ownerId
        self.ownerName = ownerName
        self.isGroupOwned = isGroupOwned
        self.landImpact = max(0, landImpact)
        self.useType = useType
        self.coefficients = coefficients.clamped()
        self.isModifiable = isModifiable
        self.isTerrain = isTerrain
        self.positionX = positionX
        self.positionY = positionY
        self.positionZ = positionZ
    }

    public var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? id.uuidString : trimmed
    }
}

/// Payload for updating one linkset's pathfinding type and walkability coefficients.
public struct PathfindingLinksetUpdate: Equatable, Hashable, Sendable {
    public let objectId: UUID
    public let useType: PathfindingLinksetUseType
    public let coefficients: PathfindingWalkabilityCoefficients

    public init(
        objectId: UUID,
        useType: PathfindingLinksetUseType,
        coefficients: PathfindingWalkabilityCoefficients = .default
    ) {
        self.objectId = objectId
        self.useType = useType
        self.coefficients = coefficients.clamped()
    }
}

/// Active pathfinding AI character record returned by `CharacterProperties`.
public struct PathfindingCharacterRecord: Identifiable, Equatable, Hashable, Sendable {
    public let id: UUID
    public let localId: Int64?
    public let name: String
    public let descriptionText: String
    public let ownerId: UUID?
    public let ownerName: String
    public let isGroupOwned: Bool
    public let cpuTimeMs: Double
    public let isHorizontal: Bool
    public let length: Double
    public let radius: Double
    public let positionX: Float
    public let positionY: Float
    public let positionZ: Float

    public init(
        id: UUID,
        localId: Int64? = nil,
        name: String = "",
        descriptionText: String = "",
        ownerId: UUID? = nil,
        ownerName: String = "",
        isGroupOwned: Bool = false,
        cpuTimeMs: Double = 0,
        isHorizontal: Bool = false,
        length: Double = 0,
        radius: Double = 0,
        positionX: Float = 0,
        positionY: Float = 0,
        positionZ: Float = 0
    ) {
        self.id = id
        self.localId = localId
        self.name = name
        self.descriptionText = descriptionText
        self.ownerId = ownerId
        self.ownerName = ownerName
        self.isGroupOwned = isGroupOwned
        self.cpuTimeMs = cpuTimeMs.isFinite ? max(0, cpuTimeMs) : 0
        self.isHorizontal = isHorizontal
        self.length = length.isFinite ? max(0, length) : 0
        self.radius = radius.isFinite ? max(0, radius) : 0
        self.positionX = positionX
        self.positionY = positionY
        self.positionZ = positionZ
    }

    public var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? id.uuidString : trimmed
    }
}

/// Filter criteria for the Pathfinding Linksets list.
public struct PathfindingLinksetFilter: Equatable, Sendable {
    public var query: String
    public var useType: PathfindingLinksetUseType?

    public init(query: String = "", useType: PathfindingLinksetUseType? = nil) {
        self.query = query
        self.useType = useType
    }
}

/// Sort orders for the Pathfinding Characters list.
public enum PathfindingCharacterSortOrder: String, CaseIterable, Identifiable, Equatable, Sendable {
    case cpuDescending
    case nameAscending
    case ownerAscending

    public var id: String { rawValue }
}

/// Top-level tabs in the native Pathfinding hub.
public enum PathfindingHubTab: String, CaseIterable, Identifiable, Equatable, Sendable {
    case linksets
    case characters

    public var id: String { rawValue }
}

/// Outcome returned by `PathfindingCapabilityGateway` operations.
public enum PathfindingGatewayOutcome<Value: Equatable & Sendable>: Equatable, Sendable {
    case live(Value)
    case unavailable(String)
    case capabilityGone(CapabilityGoneError)
    case notAuthorized
    case failed(String)
}

// MARK: - Pure Filtering & Formatting Policy

/// Pure-Swift filtering, sorting, and formatting helpers for Pathfinding linksets
/// and characters.
public enum PathfindingPolicy {
    public static func filterLinksets(
        _ linksets: [PathfindingLinksetRecord],
        filter: PathfindingLinksetFilter
    ) -> [PathfindingLinksetRecord] {
        let needle = filter.query.trimmingCharacters(in: .whitespacesAndNewlines)
        return linksets.filter { record in
            if let requiredType = filter.useType, record.useType != requiredType {
                return false
            }
            guard !needle.isEmpty else { return true }
            return record.name.localizedCaseInsensitiveContains(needle)
                || record.descriptionText.localizedCaseInsensitiveContains(needle)
                || record.ownerName.localizedCaseInsensitiveContains(needle)
                || record.useType.displayLabel.localizedCaseInsensitiveContains(needle)
        }
        .sorted { lhs, rhs in
            let order = lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName)
            if order != .orderedSame {
                return order == .orderedAscending
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    public static func sortCharacters(
        _ characters: [PathfindingCharacterRecord],
        query: String = "",
        sortOrder: PathfindingCharacterSortOrder = .cpuDescending
    ) -> [PathfindingCharacterRecord] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered: [PathfindingCharacterRecord]
        if needle.isEmpty {
            filtered = characters
        } else {
            filtered = characters.filter { entry in
                entry.name.localizedCaseInsensitiveContains(needle)
                    || entry.descriptionText.localizedCaseInsensitiveContains(needle)
                    || entry.ownerName.localizedCaseInsensitiveContains(needle)
            }
        }
        return filtered.sorted { lhs, rhs in
            switch sortOrder {
            case .cpuDescending:
                if lhs.cpuTimeMs != rhs.cpuTimeMs {
                    return lhs.cpuTimeMs > rhs.cpuTimeMs
                }
                let nameOrder = lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName)
                if nameOrder != .orderedSame {
                    return nameOrder == .orderedAscending
                }
                return lhs.id.uuidString < rhs.id.uuidString
            case .nameAscending:
                let nameOrder = lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName)
                if nameOrder != .orderedSame {
                    return nameOrder == .orderedAscending
                }
                return lhs.cpuTimeMs > rhs.cpuTimeMs
            case .ownerAscending:
                let ownerOrder = lhs.ownerName.localizedCaseInsensitiveCompare(rhs.ownerName)
                if ownerOrder != .orderedSame {
                    return ownerOrder == .orderedAscending
                }
                return lhs.cpuTimeMs > rhs.cpuTimeMs
            }
        }
    }

    public static func formattedPosition(x: Float, y: Float, z: Float) -> String {
        "(\(Int(x.rounded())), \(Int(y.rounded())), \(Int(z.rounded())))"
    }

    public static func formattedCpuTime(_ cpuTimeMs: Double) -> String {
        String(format: "%.3f ms", max(0, cpuTimeMs))
    }
}

// MARK: - LLSD XML Codec

/// Recursive pure-Foundation LLSD value tree used for nested Pathfinding XML maps.
indirect enum PathfindingLlsdValue: Equatable, Sendable {
    case map([String: PathfindingLlsdValue])
    case array([PathfindingLlsdValue])
    case string(String)
    case integer(Int)
    case real(Double)
    case boolean(Bool)
    case uuid(UUID)
    case undef

    var mapValue: [String: PathfindingLlsdValue]? {
        if case .map(let dict) = self { return dict }
        return nil
    }

    var arrayValue: [PathfindingLlsdValue]? {
        if case .array(let list) = self { return list }
        return nil
    }

    var stringValue: String? {
        switch self {
        case .string(let s): return s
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
        case .string(let s): return LlsdXmlCodec.parseIntValue(s)
        case .boolean(let b): return b ? 1 : 0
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
            switch s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            case "1", "true", "yes": return true
            case "0", "false", "no": return false
            default: return nil
            }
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
}

private final class PathfindingLlsdXmlTreeParser: NSObject, XMLParserDelegate {
    private enum Container {
        case map([String: PathfindingLlsdValue], pendingKey: String?)
        case array([PathfindingLlsdValue])
    }

    private var stack: [Container] = []
    private var rootValue: PathfindingLlsdValue?
    private var currentScalarTag: String?
    private var currentText = ""

    func parse(_ data: Data) -> PathfindingLlsdValue? {
        guard !data.isEmpty else { return nil }
        stack.removeAll(keepingCapacity: true)
        rootValue = nil
        currentScalarTag = nil
        currentText = ""

        let parser = XMLParser(data: data)
        parser.delegate = self
        parser.shouldResolveExternalEntities = false
        guard parser.parse() else { return nil }
        return rootValue
    }

    private func appendValue(_ value: PathfindingLlsdValue) {
        guard var top = stack.popLast() else {
            if rootValue == nil {
                rootValue = value
            }
            return
        }
        switch top {
        case .map(var dict, let pendingKey):
            if let key = pendingKey {
                dict[key] = value
            }
            top = .map(dict, pendingKey: nil)
        case .array(var items):
            items.append(value)
            top = .array(items)
        }
        stack.append(top)
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        _ = parser
        _ = namespaceURI
        _ = qName
        _ = attributeDict
        let tag = elementName.lowercased()
        switch tag {
        case "map":
            stack.append(.map([:], pendingKey: nil))
        case "array":
            stack.append(.array([]))
        case "key", "string", "integer", "real", "boolean", "uuid", "uri", "date", "binary":
            currentScalarTag = tag
            currentText = ""
        case "undef":
            appendValue(.undef)
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        _ = parser
        if currentScalarTag != nil {
            currentText.append(string)
        }
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        _ = parser
        _ = namespaceURI
        _ = qName
        let tag = elementName.lowercased()
        switch tag {
        case "map":
            if case .map(let dict, _) = stack.popLast() {
                appendValue(.map(dict))
            }
        case "array":
            if case .array(let items) = stack.popLast() {
                appendValue(.array(items))
            }
        case "key":
            let key = currentText.trimmingCharacters(in: .whitespacesAndNewlines)
            if case .map(let dict, _) = stack.popLast() {
                stack.append(.map(dict, pendingKey: key))
            }
            currentScalarTag = nil
            currentText = ""
        case "string", "uri", "date", "binary":
            appendValue(.string(currentText))
            currentScalarTag = nil
            currentText = ""
        case "integer":
            let parsed = LlsdXmlCodec.parseIntValue(currentText) ?? 0
            appendValue(.integer(parsed))
            currentScalarTag = nil
            currentText = ""
        case "real":
            let parsed = LlsdXmlCodec.parseDoubleValue(currentText) ?? 0
            appendValue(.real(parsed))
            currentScalarTag = nil
            currentText = ""
        case "boolean":
            let lowered = currentText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            appendValue(.boolean(lowered == "1" || lowered == "true"))
            currentScalarTag = nil
            currentText = ""
        case "uuid":
            let trimmed = currentText.trimmingCharacters(in: .whitespacesAndNewlines)
            if let uuid = UUID(uuidString: trimmed) {
                appendValue(.uuid(uuid))
            } else {
                appendValue(.string(trimmed))
            }
            currentScalarTag = nil
            currentText = ""
        default:
            break
        }
    }
}

/// Pure-Foundation LLSD XML encoder, decoder, and capability URL security filter
/// for Second Life Pathfinding capabilities.
public enum PathfindingLlsdCodec {
    public static let contentType = LlsdXmlCodec.llsdXmlContentType
    public static let acceptHeader = LlsdXmlCodec.llsdXmlContentType

    // MARK: Capability URL Security Filtering

    /// Validates and extracts a Pathfinding capability URL through
    /// `EndpointSecurityPolicy.filterCapabilityUrls` and
    /// `EndpointSecurityPolicy.requireHttpsOrLoopback`.
    public static func validatedCapabilityURL(
        for key: String,
        from capabilities: [String: String],
        policy: EndpointSecurityPolicy
    ) -> String? {
        let filtered = policy.filterCapabilityUrls(capabilities)
        guard let raw = filtered[key]?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return nil
        }
        guard (try? EndpointSecurityPolicy.requireHttpsOrLoopback(
            raw,
            allowLoopback: policy.allowsLocal,
            allowCleartext: policy.allowCleartextCaps
        )) != nil else {
            return nil
        }
        return raw
    }

    /// Returns only the Pathfinding capability URLs that pass
    /// `EndpointSecurityPolicy.filterCapabilityUrls` and HTTPS/loopback rules.
    public static func filteredPathfindingCapabilities(
        from capabilities: [String: String],
        policy: EndpointSecurityPolicy
    ) -> [String: String] {
        var result: [String: String] = [:]
        for key in PathfindingCapabilityKey.allKeys {
            if let url = validatedCapabilityURL(for: key, from: capabilities, policy: policy) {
                result[key] = url
            }
        }
        return result
    }

    // MARK: Encoders

    /// Encodes the Second Life `NavMeshGenerationStatus` rebake command:
    /// `{"command": "rebuild"}`.
    public static func encodeNavMeshRebuildCommand() -> Data {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <llsd><map><key>command</key><string>rebuild</string></map></llsd>
        """
        return Data(xml.utf8)
    }

    /// Encodes a batch or single linkset update payload for `ObjectNavMeshProperties`.
    public static func encodeLinksetPropertiesUpdate(
        _ updates: [PathfindingLinksetUpdate]
    ) -> Data {
        let sorted = updates.sorted { $0.objectId.uuidString < $1.objectId.uuidString }
        var entries = ""
        for update in sorted {
            let coeffs = update.coefficients.clamped()
            let key = LlsdXmlCodec.xmlEscape(update.objectId.uuidString.lowercased())
            entries += "<key>\(key)</key><map>"
            entries += "<key>type</key><integer>\(update.useType.rawValue)</integer>"
            entries += "<key>a</key><integer>\(coeffs.a)</integer>"
            entries += "<key>b</key><integer>\(coeffs.b)</integer>"
            entries += "<key>c</key><integer>\(coeffs.c)</integer>"
            entries += "<key>d</key><integer>\(coeffs.d)</integer>"
            entries += "</map>"
        }
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <llsd><map>\(entries)</map></llsd>
        """
        return Data(xml.utf8)
    }

    /// Encodes terrain walkability coefficients A through D for `TerrainNavMeshProperties`.
    public static func encodeTerrainWalkabilityUpdate(
        _ coefficients: PathfindingWalkabilityCoefficients
    ) -> Data {
        let coeffs = coefficients.clamped()
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <llsd><map>\
        <key>a</key><integer>\(coeffs.a)</integer>\
        <key>b</key><integer>\(coeffs.b)</integer>\
        <key>c</key><integer>\(coeffs.c)</integer>\
        <key>d</key><integer>\(coeffs.d)</integer>\
        </map></llsd>
        """
        return Data(xml.utf8)
    }

    // MARK: Decoders

    /// Parses `NavMeshGenerationStatus` HTTP responses and `/message/NavMeshStatusUpdate`
    /// event-queue payloads (which may wrap fields in a `"body"` sub-map).
    public static func parseNavMeshStatus(_ data: Data) -> PathfindingNavMeshSnapshot? {
        guard let root = PathfindingLlsdXmlTreeParser().parse(data)?.mapValue else {
            return nil
        }
        let body = root["body"]?.mapValue ?? root
        let rawStatus = body["status"]?.stringValue
            ?? body["state"]?.stringValue
            ?? body["navmesh_status"]?.stringValue
        let status = PathfindingNavMeshStatus.parse(rawStatus)
        let version = body["version"]?.intValue ?? 0
        let regionId = body["region_id"]?.uuidValue ?? body["regionId"]?.uuidValue
        if rawStatus == nil && body["version"] == nil && regionId == nil {
            return nil
        }
        return PathfindingNavMeshSnapshot(
            status: status,
            version: version,
            regionId: regionId
        )
    }

    /// Parses `AgentState` HTTP responses and `/message/AgentStateUpdate`
    /// event-queue payloads.
    public static func parseAgentState(_ data: Data) -> PathfindingAgentState? {
        guard let root = PathfindingLlsdXmlTreeParser().parse(data)?.mapValue else {
            return nil
        }
        let body = root["body"]?.mapValue ?? root
        let navMesh = body["can_modify_navmesh"]?.boolValue
            ?? body["canModifyNavMesh"]?.boolValue
            ?? body["can_modify_nav_mesh"]?.boolValue
        let terrain = body["can_modify_terrain"]?.boolValue
            ?? body["canModifyTerrain"]?.boolValue
        if navMesh == nil && terrain == nil {
            return nil
        }
        return PathfindingAgentState(
            canModifyNavMesh: navMesh ?? false,
            canModifyTerrain: terrain ?? false
        )
    }

    /// Parses `TerrainNavMeshProperties` walkability coefficients A through D.
    public static func parseTerrainWalkability(_ data: Data) -> PathfindingWalkabilityCoefficients? {
        guard let root = PathfindingLlsdXmlTreeParser().parse(data)?.mapValue else {
            return nil
        }
        let body = root["terrain"]?.mapValue ?? root["body"]?.mapValue ?? root
        guard body["a"] != nil || body["b"] != nil || body["c"] != nil || body["d"] != nil else {
            return nil
        }
        return PathfindingWalkabilityCoefficients(
            a: body["a"]?.intValue ?? 100,
            b: body["b"]?.intValue ?? 100,
            c: body["c"]?.intValue ?? 100,
            d: body["d"]?.intValue ?? 100
        )
    }

    /// Parses `ObjectNavMeshProperties` or `RegionObjects` LLSD XML maps keyed by object UUID.
    public static func parseLinksetRecords(_ data: Data) -> [PathfindingLinksetRecord] {
        guard let root = PathfindingLlsdXmlTreeParser().parse(data)?.mapValue else {
            return []
        }
        let container = root["objects"]?.mapValue ?? root["linksets"]?.mapValue ?? root
        var records: [PathfindingLinksetRecord] = []
        for (rawKey, rawValue) in container {
            guard let id = UUID(uuidString: rawKey),
                  let entry = rawValue.mapValue else {
                continue
            }
            let useType = entry["type"]?.intValue.flatMap(PathfindingLinksetUseType.parse(intValue:))
                ?? PathfindingLinksetUseType.parse(stringValue: entry["type"]?.stringValue)
                ?? .walkable
            let coefficients = PathfindingWalkabilityCoefficients(
                a: entry["a"]?.intValue ?? 100,
                b: entry["b"]?.intValue ?? 100,
                c: entry["c"]?.intValue ?? 100,
                d: entry["d"]?.intValue ?? 100
            )
            let position = parsePositionTuple(from: entry["pos"] ?? entry["position"])
            records.append(
                PathfindingLinksetRecord(
                    id: id,
                    localId: entry["local_id"]?.intValue.map(Int64.init),
                    name: entry["name"]?.stringValue ?? "",
                    descriptionText: entry["description"]?.stringValue ?? "",
                    ownerId: entry["owner"]?.uuidValue ?? entry["owner_id"]?.uuidValue,
                    ownerName: entry["owner_name"]?.stringValue ?? "",
                    isGroupOwned: entry["groupowned"]?.boolValue ?? entry["group_owned"]?.boolValue ?? false,
                    landImpact: entry["landimpact"]?.intValue ?? entry["land_impact"]?.intValue ?? 0,
                    useType: useType,
                    coefficients: coefficients,
                    isModifiable: entry["modifiable"]?.boolValue ?? true,
                    isTerrain: entry["terrain"]?.boolValue ?? false,
                    positionX: position.0,
                    positionY: position.1,
                    positionZ: position.2
                )
            )
        }
        return records.sorted { $0.id.uuidString < $1.id.uuidString }
    }

    /// Merges metadata from `RegionObjects` with pathfinding properties from
    /// `ObjectNavMeshProperties` into a unified list of linkset records.
    public static func mergeLinksets(
        regionObjects: [PathfindingLinksetRecord],
        navMeshProperties: [PathfindingLinksetRecord]
    ) -> [PathfindingLinksetRecord] {
        var byId: [UUID: PathfindingLinksetRecord] = [:]
        for obj in regionObjects {
            byId[obj.id] = obj
        }
        for prop in navMeshProperties {
            if let existing = byId[prop.id] {
                byId[prop.id] = PathfindingLinksetRecord(
                    id: prop.id,
                    localId: prop.localId ?? existing.localId,
                    name: prop.name.isEmpty ? existing.name : prop.name,
                    descriptionText: prop.descriptionText.isEmpty ? existing.descriptionText : prop.descriptionText,
                    ownerId: prop.ownerId ?? existing.ownerId,
                    ownerName: prop.ownerName.isEmpty ? existing.ownerName : prop.ownerName,
                    isGroupOwned: prop.isGroupOwned || existing.isGroupOwned,
                    landImpact: prop.landImpact > 0 ? prop.landImpact : existing.landImpact,
                    useType: prop.useType,
                    coefficients: prop.coefficients,
                    isModifiable: prop.isModifiable && existing.isModifiable,
                    isTerrain: prop.isTerrain || existing.isTerrain,
                    positionX: prop.positionX != 0 ? prop.positionX : existing.positionX,
                    positionY: prop.positionY != 0 ? prop.positionY : existing.positionY,
                    positionZ: prop.positionZ != 0 ? prop.positionZ : existing.positionZ
                )
            } else {
                byId[prop.id] = prop
            }
        }
        return byId.values.sorted { lhs, rhs in
            let order = lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName)
            if order != .orderedSame {
                return order == .orderedAscending
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    /// Parses `CharacterProperties` LLSD XML maps keyed by character object UUID.
    public static func parseCharacterProperties(_ data: Data) -> [PathfindingCharacterRecord] {
        guard let root = PathfindingLlsdXmlTreeParser().parse(data)?.mapValue else {
            return []
        }
        let container = root["characters"]?.mapValue ?? root
        var records: [PathfindingCharacterRecord] = []
        for (rawKey, rawValue) in container {
            guard let id = UUID(uuidString: rawKey),
                  let entry = rawValue.mapValue else {
                continue
            }
            let position = parsePositionTuple(from: entry["pos"] ?? entry["position"])
            let cpuMs = entry["cpu_time"]?.doubleValue
                ?? entry["cpuTime"]?.doubleValue
                ?? entry["cpu"]?.doubleValue
                ?? 0
            records.append(
                PathfindingCharacterRecord(
                    id: id,
                    localId: entry["local_id"]?.intValue.map(Int64.init),
                    name: entry["name"]?.stringValue ?? "",
                    descriptionText: entry["description"]?.stringValue ?? "",
                    ownerId: entry["owner"]?.uuidValue ?? entry["owner_id"]?.uuidValue,
                    ownerName: entry["owner_name"]?.stringValue ?? "",
                    isGroupOwned: entry["groupowned"]?.boolValue ?? entry["group_owned"]?.boolValue ?? false,
                    cpuTimeMs: cpuMs,
                    isHorizontal: entry["horizontal"]?.boolValue ?? false,
                    length: entry["length"]?.doubleValue ?? 0,
                    radius: entry["radius"]?.doubleValue ?? 0,
                    positionX: position.0,
                    positionY: position.1,
                    positionZ: position.2
                )
            )
        }
        return PathfindingPolicy.sortCharacters(records, sortOrder: .cpuDescending)
    }

    private static func parsePositionTuple(from value: PathfindingLlsdValue?) -> (Float, Float, Float) {
        guard let array = value?.arrayValue, array.count >= 3 else {
            return (0, 0, 0)
        }
        let x = Float(array[0].doubleValue ?? 0)
        let y = Float(array[1].doubleValue ?? 0)
        let z = Float(array[2].doubleValue ?? 0)
        return (x, y, z)
    }
}

// MARK: - Gateway Protocol & Live HTTP Implementation

/// Protocol-typed gateway for Second Life Pathfinding HTTP capabilities.
public protocol PathfindingCapabilityGateway: Sendable {
    func fetchNavMeshStatus(
        hasSession: Bool
    ) async -> PathfindingGatewayOutcome<PathfindingNavMeshSnapshot>

    func requestNavMeshRebuild(
        authority: RegionEstateAuthorityContext,
        hasSession: Bool
    ) async -> PathfindingGatewayOutcome<PathfindingNavMeshSnapshot>

    func fetchAgentState(
        hasSession: Bool
    ) async -> PathfindingGatewayOutcome<PathfindingAgentState>

    func fetchLinksets(
        hasSession: Bool
    ) async -> PathfindingGatewayOutcome<[PathfindingLinksetRecord]>

    func updateLinksets(
        _ updates: [PathfindingLinksetUpdate],
        hasSession: Bool
    ) async -> PathfindingGatewayOutcome<[PathfindingLinksetRecord]>

    func fetchTerrainWalkability(
        hasSession: Bool
    ) async -> PathfindingGatewayOutcome<PathfindingWalkabilityCoefficients>

    func updateTerrainWalkability(
        _ coefficients: PathfindingWalkabilityCoefficients,
        hasSession: Bool
    ) async -> PathfindingGatewayOutcome<PathfindingWalkabilityCoefficients>

    func fetchCharacters(
        hasSession: Bool
    ) async -> PathfindingGatewayOutcome<[PathfindingCharacterRecord]>
}

/// Default unavailable gateway used before a live session attaches capabilities.
public struct UnavailablePathfindingCapabilityGateway: PathfindingCapabilityGateway {
    public init() {}

    public func fetchNavMeshStatus(
        hasSession: Bool
    ) async -> PathfindingGatewayOutcome<PathfindingNavMeshSnapshot> {
        _ = hasSession
        return .unavailable("Pathfinding capabilities are unavailable on this region.")
    }

    public func requestNavMeshRebuild(
        authority: RegionEstateAuthorityContext,
        hasSession: Bool
    ) async -> PathfindingGatewayOutcome<PathfindingNavMeshSnapshot> {
        _ = hasSession
        guard authority.canPerform(.rebakeNavMesh) else { return .notAuthorized }
        return .unavailable("NavMeshGenerationStatus capability is unavailable on this region.")
    }

    public func fetchAgentState(
        hasSession: Bool
    ) async -> PathfindingGatewayOutcome<PathfindingAgentState> {
        _ = hasSession
        return .unavailable("AgentState capability is unavailable on this region.")
    }

    public func fetchLinksets(
        hasSession: Bool
    ) async -> PathfindingGatewayOutcome<[PathfindingLinksetRecord]> {
        _ = hasSession
        return .unavailable("ObjectNavMeshProperties capability is unavailable on this region.")
    }

    public func updateLinksets(
        _ updates: [PathfindingLinksetUpdate],
        hasSession: Bool
    ) async -> PathfindingGatewayOutcome<[PathfindingLinksetRecord]> {
        _ = updates
        _ = hasSession
        return .unavailable("ObjectNavMeshProperties capability is unavailable on this region.")
    }

    public func fetchTerrainWalkability(
        hasSession: Bool
    ) async -> PathfindingGatewayOutcome<PathfindingWalkabilityCoefficients> {
        _ = hasSession
        return .unavailable("TerrainNavMeshProperties capability is unavailable on this region.")
    }

    public func updateTerrainWalkability(
        _ coefficients: PathfindingWalkabilityCoefficients,
        hasSession: Bool
    ) async -> PathfindingGatewayOutcome<PathfindingWalkabilityCoefficients> {
        _ = coefficients
        _ = hasSession
        return .unavailable("TerrainNavMeshProperties capability is unavailable on this region.")
    }

    public func fetchCharacters(
        hasSession: Bool
    ) async -> PathfindingGatewayOutcome<[PathfindingCharacterRecord]> {
        _ = hasSession
        return .unavailable("CharacterProperties capability is unavailable on this region.")
    }
}

/// Live HTTP/LLSD actor implementing `PathfindingCapabilityGateway` with
/// `EndpointSecurityPolicy` URL filtering and HTTP 404/410 capability expiry.
public actor LivePathfindingCapabilityGateway: PathfindingCapabilityGateway {
    public typealias DataLoader = @Sendable (URLRequest) async throws -> (Data, Int)
    public typealias CapabilitiesProvider = @Sendable () async -> [String: String]
    public typealias EndpointPolicyProvider = @Sendable () async -> EndpointSecurityPolicy
    public typealias CapabilityGoneHandler = @Sendable (String, String) async -> Void

    private let capabilitiesProvider: CapabilitiesProvider
    private let endpointPolicyProvider: EndpointPolicyProvider
    private let dataLoader: DataLoader
    private let onCapabilityGone: CapabilityGoneHandler?

    public init(
        capabilitiesProvider: @escaping CapabilitiesProvider,
        endpointPolicyProvider: @escaping EndpointPolicyProvider,
        onCapabilityGone: CapabilityGoneHandler? = nil,
        dataLoader: DataLoader? = nil
    ) {
        self.capabilitiesProvider = capabilitiesProvider
        self.endpointPolicyProvider = endpointPolicyProvider
        self.onCapabilityGone = onCapabilityGone
        self.dataLoader = dataLoader ?? { request in
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            return (data, status)
        }
    }

    public func fetchNavMeshStatus(
        hasSession: Bool
    ) async -> PathfindingGatewayOutcome<PathfindingNavMeshSnapshot> {
        guard hasSession else { return .unavailable("Not connected to grid.") }
        guard let capUrl = await resolveValidatedUrl(for: PathfindingCapabilityKey.navMeshGenerationStatus) else {
            return .unavailable("NavMeshGenerationStatus capability is unavailable on this region.")
        }
        guard let url = URL(string: capUrl) else {
            return .failed("NavMeshGenerationStatus capability URL is invalid.")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(PathfindingLlsdCodec.acceptHeader, forHTTPHeaderField: "Accept")
        return await execute(
            request: request,
            capabilityKey: PathfindingCapabilityKey.navMeshGenerationStatus,
            capabilityUrl: capUrl
        ) { data in
            PathfindingLlsdCodec.parseNavMeshStatus(data) ?? PathfindingNavMeshSnapshot(status: .unknown)
        }
    }

    public func requestNavMeshRebuild(
        authority: RegionEstateAuthorityContext,
        hasSession: Bool
    ) async -> PathfindingGatewayOutcome<PathfindingNavMeshSnapshot> {
        guard hasSession else { return .unavailable("Not connected to grid.") }
        guard authority.canPerform(.rebakeNavMesh) else {
            return .notAuthorized
        }
        guard let capUrl = await resolveValidatedUrl(for: PathfindingCapabilityKey.navMeshGenerationStatus) else {
            return .unavailable("NavMeshGenerationStatus capability is unavailable on this region.")
        }
        guard let url = URL(string: capUrl) else {
            return .failed("NavMeshGenerationStatus capability URL is invalid.")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(PathfindingLlsdCodec.contentType, forHTTPHeaderField: "Content-Type")
        request.setValue(PathfindingLlsdCodec.acceptHeader, forHTTPHeaderField: "Accept")
        request.httpBody = PathfindingLlsdCodec.encodeNavMeshRebuildCommand()
        return await execute(
            request: request,
            capabilityKey: PathfindingCapabilityKey.navMeshGenerationStatus,
            capabilityUrl: capUrl
        ) { data in
            PathfindingLlsdCodec.parseNavMeshStatus(data) ?? PathfindingNavMeshSnapshot(status: .rebuilding)
        }
    }

    public func fetchAgentState(
        hasSession: Bool
    ) async -> PathfindingGatewayOutcome<PathfindingAgentState> {
        guard hasSession else { return .unavailable("Not connected to grid.") }
        guard let capUrl = await resolveValidatedUrl(for: PathfindingCapabilityKey.agentState) else {
            return .unavailable("AgentState capability is unavailable on this region.")
        }
        guard let url = URL(string: capUrl) else {
            return .failed("AgentState capability URL is invalid.")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(PathfindingLlsdCodec.acceptHeader, forHTTPHeaderField: "Accept")
        return await execute(
            request: request,
            capabilityKey: PathfindingCapabilityKey.agentState,
            capabilityUrl: capUrl
        ) { data in
            PathfindingLlsdCodec.parseAgentState(data) ?? PathfindingAgentState()
        }
    }

    public func fetchLinksets(
        hasSession: Bool
    ) async -> PathfindingGatewayOutcome<[PathfindingLinksetRecord]> {
        guard hasSession else { return .unavailable("Not connected to grid.") }
        let objectPropsUrl = await resolveValidatedUrl(for: PathfindingCapabilityKey.objectNavMeshProperties)
        let regionObjectsUrl = await resolveValidatedUrl(for: PathfindingCapabilityKey.regionObjects)
        guard objectPropsUrl != nil || regionObjectsUrl != nil else {
            return .unavailable("ObjectNavMeshProperties and RegionObjects capabilities are unavailable.")
        }

        var regionRecords: [PathfindingLinksetRecord] = []
        if let capUrl = regionObjectsUrl, let url = URL(string: capUrl) {
            var request = URLRequest(url: url)
            request.httpMethod = "GET"
            request.setValue(PathfindingLlsdCodec.acceptHeader, forHTTPHeaderField: "Accept")
            let outcome = await execute(
                request: request,
                capabilityKey: PathfindingCapabilityKey.regionObjects,
                capabilityUrl: capUrl
            ) { data in
                PathfindingLlsdCodec.parseLinksetRecords(data)
            }
            switch outcome {
            case .live(let parsed):
                regionRecords = parsed
            case .capabilityGone(let error):
                if objectPropsUrl == nil { return .capabilityGone(error) }
            case .failed(let message):
                if objectPropsUrl == nil { return .failed(message) }
            case .unavailable, .notAuthorized:
                break
            }
        }

        var navMeshRecords: [PathfindingLinksetRecord] = []
        if let capUrl = objectPropsUrl, let url = URL(string: capUrl) {
            var request = URLRequest(url: url)
            request.httpMethod = "GET"
            request.setValue(PathfindingLlsdCodec.acceptHeader, forHTTPHeaderField: "Accept")
            let outcome = await execute(
                request: request,
                capabilityKey: PathfindingCapabilityKey.objectNavMeshProperties,
                capabilityUrl: capUrl
            ) { data in
                PathfindingLlsdCodec.parseLinksetRecords(data)
            }
            switch outcome {
            case .live(let parsed):
                navMeshRecords = parsed
            case .capabilityGone(let error):
                return .capabilityGone(error)
            case .failed(let message):
                return .failed(message)
            case .unavailable(let message):
                if regionRecords.isEmpty { return .unavailable(message) }
            case .notAuthorized:
                return .notAuthorized
            }
        }

        return .live(
            PathfindingLlsdCodec.mergeLinksets(
                regionObjects: regionRecords,
                navMeshProperties: navMeshRecords
            )
        )
    }

    public func updateLinksets(
        _ updates: [PathfindingLinksetUpdate],
        hasSession: Bool
    ) async -> PathfindingGatewayOutcome<[PathfindingLinksetRecord]> {
        guard hasSession else { return .unavailable("Not connected to grid.") }
        guard !updates.isEmpty else { return .live([]) }
        guard let capUrl = await resolveValidatedUrl(for: PathfindingCapabilityKey.objectNavMeshProperties) else {
            return .unavailable("ObjectNavMeshProperties capability is unavailable on this region.")
        }
        guard let url = URL(string: capUrl) else {
            return .failed("ObjectNavMeshProperties capability URL is invalid.")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "PUT"
        request.setValue(PathfindingLlsdCodec.contentType, forHTTPHeaderField: "Content-Type")
        request.setValue(PathfindingLlsdCodec.acceptHeader, forHTTPHeaderField: "Accept")
        request.httpBody = PathfindingLlsdCodec.encodeLinksetPropertiesUpdate(updates)
        return await execute(
            request: request,
            capabilityKey: PathfindingCapabilityKey.objectNavMeshProperties,
            capabilityUrl: capUrl
        ) { data in
            PathfindingLlsdCodec.parseLinksetRecords(data)
        }
    }

    public func fetchTerrainWalkability(
        hasSession: Bool
    ) async -> PathfindingGatewayOutcome<PathfindingWalkabilityCoefficients> {
        guard hasSession else { return .unavailable("Not connected to grid.") }
        guard let capUrl = await resolveValidatedUrl(for: PathfindingCapabilityKey.terrainNavMeshProperties) else {
            return .unavailable("TerrainNavMeshProperties capability is unavailable on this region.")
        }
        guard let url = URL(string: capUrl) else {
            return .failed("TerrainNavMeshProperties capability URL is invalid.")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(PathfindingLlsdCodec.acceptHeader, forHTTPHeaderField: "Accept")
        return await execute(
            request: request,
            capabilityKey: PathfindingCapabilityKey.terrainNavMeshProperties,
            capabilityUrl: capUrl
        ) { data in
            PathfindingLlsdCodec.parseTerrainWalkability(data) ?? .default
        }
    }

    public func updateTerrainWalkability(
        _ coefficients: PathfindingWalkabilityCoefficients,
        hasSession: Bool
    ) async -> PathfindingGatewayOutcome<PathfindingWalkabilityCoefficients> {
        guard hasSession else { return .unavailable("Not connected to grid.") }
        guard let capUrl = await resolveValidatedUrl(for: PathfindingCapabilityKey.terrainNavMeshProperties) else {
            return .unavailable("TerrainNavMeshProperties capability is unavailable on this region.")
        }
        guard let url = URL(string: capUrl) else {
            return .failed("TerrainNavMeshProperties capability URL is invalid.")
        }
        let clamped = coefficients.clamped()
        var request = URLRequest(url: url)
        request.httpMethod = "PUT"
        request.setValue(PathfindingLlsdCodec.contentType, forHTTPHeaderField: "Content-Type")
        request.setValue(PathfindingLlsdCodec.acceptHeader, forHTTPHeaderField: "Accept")
        request.httpBody = PathfindingLlsdCodec.encodeTerrainWalkabilityUpdate(clamped)
        return await execute(
            request: request,
            capabilityKey: PathfindingCapabilityKey.terrainNavMeshProperties,
            capabilityUrl: capUrl
        ) { data in
            PathfindingLlsdCodec.parseTerrainWalkability(data) ?? clamped
        }
    }

    public func fetchCharacters(
        hasSession: Bool
    ) async -> PathfindingGatewayOutcome<[PathfindingCharacterRecord]> {
        guard hasSession else { return .unavailable("Not connected to grid.") }
        guard let capUrl = await resolveValidatedUrl(for: PathfindingCapabilityKey.characterProperties) else {
            return .unavailable("CharacterProperties capability is unavailable on this region.")
        }
        guard let url = URL(string: capUrl) else {
            return .failed("CharacterProperties capability URL is invalid.")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(PathfindingLlsdCodec.acceptHeader, forHTTPHeaderField: "Accept")
        return await execute(
            request: request,
            capabilityKey: PathfindingCapabilityKey.characterProperties,
            capabilityUrl: capUrl
        ) { data in
            PathfindingLlsdCodec.parseCharacterProperties(data)
        }
    }

    // MARK: Private Transport

    private func resolveValidatedUrl(for key: String) async -> String? {
        let capabilities = await capabilitiesProvider()
        let policy = await endpointPolicyProvider()
        return PathfindingLlsdCodec.validatedCapabilityURL(
            for: key,
            from: capabilities,
            policy: policy
        )
    }

    private func execute<Value: Equatable & Sendable>(
        request: URLRequest,
        capabilityKey: String,
        capabilityUrl: String,
        decode: (Data) -> Value
    ) async -> PathfindingGatewayOutcome<Value> {
        do {
            let (data, status) = try await dataLoader(request)
            switch CapsGonePolicy.classifyEnvironmentFetch(status: status) {
            case .ok:
                return .live(decode(data))
            case .gone(let error):
                await onCapabilityGone?(capabilityKey, capabilityUrl)
                return .capabilityGone(error)
            case .httpFailure(let code, _):
                return .failed("\(capabilityKey) request failed (HTTP \(code)).")
            }
        } catch {
            return .failed("\(capabilityKey) request failed: \(error.localizedDescription)")
        }
    }
}

// MARK: - Observable Store

/// Pure-Swift `@MainActor @Observable` store for Pathfinding navmesh status,
/// region linksets, terrain walkability, AI characters, and event-queue updates.
@MainActor
@Observable
final class PathfindingStore {
    private(set) var capabilityAvailability: CapabilityAvailability = .unavailable
    private(set) var hasNavMeshStatusCapability = false
    private(set) var hasRegionObjectsCapability = false
    private(set) var hasObjectPropertiesCapability = false
    private(set) var hasTerrainPropertiesCapability = false
    private(set) var hasCharacterPropertiesCapability = false
    private(set) var hasAgentStateCapability = false
    private(set) var hasSession = false

    private(set) var navMeshSnapshot: PathfindingNavMeshSnapshot?
    private(set) var agentState: PathfindingAgentState?
    private(set) var linksets: [PathfindingLinksetRecord] = []
    private(set) var terrainCoefficients: PathfindingWalkabilityCoefficients?
    private(set) var characters: [PathfindingCharacterRecord] = []

    private(set) var isLoading = false
    private(set) var isRebaking = false
    private(set) var isUpdating = false
    private(set) var lastError: PathfindingErrorKind?
    private(set) var statusMessage: String?

    private var gateway: any PathfindingCapabilityGateway

    init(gateway: any PathfindingCapabilityGateway = UnavailablePathfindingCapabilityGateway()) {
        self.gateway = gateway
    }

    func configureGateway(_ gateway: any PathfindingCapabilityGateway) {
        self.gateway = gateway
    }

    func applyCapabilities(
        _ capabilities: [String: String],
        policy: EndpointSecurityPolicy,
        hasSession: Bool
    ) {
        self.hasSession = hasSession
        let filtered = PathfindingLlsdCodec.filteredPathfindingCapabilities(
            from: capabilities,
            policy: policy
        )
        hasNavMeshStatusCapability = filtered[PathfindingCapabilityKey.navMeshGenerationStatus] != nil
        hasRegionObjectsCapability = filtered[PathfindingCapabilityKey.regionObjects] != nil
        hasObjectPropertiesCapability = filtered[PathfindingCapabilityKey.objectNavMeshProperties] != nil
        hasTerrainPropertiesCapability = filtered[PathfindingCapabilityKey.terrainNavMeshProperties] != nil
        hasCharacterPropertiesCapability = filtered[PathfindingCapabilityKey.characterProperties] != nil
        hasAgentStateCapability = filtered[PathfindingCapabilityKey.agentState] != nil

        if !hasSession || filtered.isEmpty {
            capabilityAvailability = .unavailable
        } else {
            capabilityAvailability = .available
        }
    }

    func resetForSessionChange() {
        hasSession = false
        capabilityAvailability = .unavailable
        hasNavMeshStatusCapability = false
        hasRegionObjectsCapability = false
        hasObjectPropertiesCapability = false
        hasTerrainPropertiesCapability = false
        hasCharacterPropertiesCapability = false
        hasAgentStateCapability = false
        navMeshSnapshot = nil
        agentState = nil
        linksets = []
        terrainCoefficients = nil
        characters = []
        isLoading = false
        isRebaking = false
        isUpdating = false
        lastError = nil
        statusMessage = nil
    }

    // MARK: Event-Queue Notifications

    /// Handles `/message/NavMeshStatusUpdate` event-queue payloads.
    @discardableResult
    func handleNavMeshStatusUpdateEvent(_ payload: Data) -> Bool {
        guard let parsed = PathfindingLlsdCodec.parseNavMeshStatus(payload) else {
            return false
        }
        navMeshSnapshot = parsed
        isRebaking = parsed.status == .rebuilding
        return true
    }

    /// Handles `/message/AgentStateUpdate` event-queue payloads.
    @discardableResult
    func handleAgentStateUpdateEvent(_ payload: Data) -> Bool {
        guard let parsed = PathfindingLlsdCodec.parseAgentState(payload) else {
            return false
        }
        agentState = parsed
        return true
    }

    // MARK: Queries & Polling

    func refreshNavMeshStatus() async {
        guard hasSession, hasNavMeshStatusCapability else { return }
        let outcome = await gateway.fetchNavMeshStatus(hasSession: hasSession)
        switch outcome {
        case .live(let snapshot):
            navMeshSnapshot = snapshot
            isRebaking = snapshot.status == .rebuilding
            lastError = nil
        case .capabilityGone:
            hasNavMeshStatusCapability = false
            lastError = .capabilityUnavailable(capabilityName: PathfindingCapabilityKey.navMeshGenerationStatus)
        case .unavailable:
            lastError = .unavailableInRegion
        case .notAuthorized:
            lastError = .permissionDeniedNavMesh
        case .failed:
            lastError = .navMeshStatusLoadFailed
        }
    }

    func refreshAgentState() async {
        guard hasSession, hasAgentStateCapability else { return }
        let outcome = await gateway.fetchAgentState(hasSession: hasSession)
        switch outcome {
        case .live(let state):
            agentState = state
        case .capabilityGone:
            hasAgentStateCapability = false
            lastError = .capabilityUnavailable(capabilityName: PathfindingCapabilityKey.agentState)
        case .failed:
            lastError = .agentStateLoadFailed
        case .unavailable, .notAuthorized:
            break
        }
    }

    func refreshAll() async {
        guard hasSession, capabilityAvailability == .available else { return }
        isLoading = true
        defer { isLoading = false }
        lastError = nil

        if hasNavMeshStatusCapability {
            await refreshNavMeshStatus()
        }
        if hasAgentStateCapability {
            await refreshAgentState()
        }
        if hasObjectPropertiesCapability || hasRegionObjectsCapability {
            let outcome = await gateway.fetchLinksets(hasSession: hasSession)
            switch outcome {
            case .live(let records):
                linksets = records
            case .capabilityGone:
                hasObjectPropertiesCapability = false
                lastError = .capabilityUnavailable(capabilityName: PathfindingCapabilityKey.objectNavMeshProperties)
            case .failed:
                lastError = .refreshFailed
            case .unavailable, .notAuthorized:
                break
            }
        }
        if hasTerrainPropertiesCapability {
            let outcome = await gateway.fetchTerrainWalkability(hasSession: hasSession)
            if case .live(let coeffs) = outcome {
                terrainCoefficients = coeffs
            }
        }
        if hasCharacterPropertiesCapability {
            let outcome = await gateway.fetchCharacters(hasSession: hasSession)
            switch outcome {
            case .live(let records):
                characters = records
            case .capabilityGone:
                hasCharacterPropertiesCapability = false
                lastError = .capabilityUnavailable(capabilityName: PathfindingCapabilityKey.characterProperties)
            case .failed:
                lastError = .refreshFailed
            case .unavailable, .notAuthorized:
                break
            }
        }
    }

    // MARK: Mutations

    /// Triggers a region navmesh rebake (`{"command": "rebuild"}`) gated by
    /// `RegionEstateAuthorityContext.canPerform(.rebakeNavMesh)`.
    @discardableResult
    func rebakeNavMesh(authority: RegionEstateAuthorityContext) async -> Bool {
        guard authority.canPerform(.rebakeNavMesh) else {
            lastError = .permissionDeniedNavMesh
            return false
        }
        guard hasSession, hasNavMeshStatusCapability else {
            lastError = .capabilityUnavailable(capabilityName: PathfindingCapabilityKey.navMeshGenerationStatus)
            return false
        }
        isRebaking = true
        let outcome = await gateway.requestNavMeshRebuild(authority: authority, hasSession: hasSession)
        switch outcome {
        case .live(let snapshot):
            navMeshSnapshot = snapshot
            isRebaking = snapshot.status == .rebuilding
            lastError = nil
            return true
        case .notAuthorized:
            isRebaking = false
            lastError = .permissionDeniedNavMesh
            return false
        case .capabilityGone:
            isRebaking = false
            hasNavMeshStatusCapability = false
            lastError = .capabilityUnavailable(capabilityName: PathfindingCapabilityKey.navMeshGenerationStatus)
            return false
        case .unavailable:
            isRebaking = false
            lastError = .unavailableInRegion
            return false
        case .failed:
            isRebaking = false
            lastError = .rebakeFailed
            return false
        }
    }

    /// Commits a batch of linkset walkability updates via `ObjectNavMeshProperties`.
    @discardableResult
    func updateLinksets(_ updates: [PathfindingLinksetUpdate]) async -> Bool {
        guard !updates.isEmpty else { return true }
        guard hasSession, hasObjectPropertiesCapability else {
            lastError = .capabilityUnavailable(capabilityName: PathfindingCapabilityKey.objectNavMeshProperties)
            return false
        }
        isUpdating = true
        defer { isUpdating = false }
        let outcome = await gateway.updateLinksets(updates, hasSession: hasSession)
        switch outcome {
        case .live(let returned):
            applyUpdatedLinksets(updates: updates, returned: returned)
            lastError = nil
            return true
        case .capabilityGone:
            hasObjectPropertiesCapability = false
            lastError = .capabilityUnavailable(capabilityName: PathfindingCapabilityKey.objectNavMeshProperties)
            return false
        case .notAuthorized:
            lastError = .permissionDeniedNavMesh
            return false
        case .unavailable:
            lastError = .unavailableInRegion
            return false
        case .failed:
            lastError = .linksetUpdateFailed
            return false
        }
    }

    /// Commits a single linkset's pathfinding use type (e.g. inline from Build Studio).
    @discardableResult
    func updateSingleLinkset(
        objectId: UUID,
        useType: PathfindingLinksetUseType,
        coefficients: PathfindingWalkabilityCoefficients? = nil
    ) async -> Bool {
        let existingCoeffs = coefficients
            ?? linksets.first(where: { $0.id == objectId })?.coefficients
            ?? .default
        return await updateLinksets([
            PathfindingLinksetUpdate(
                objectId: objectId,
                useType: useType,
                coefficients: existingCoeffs
            ),
        ])
    }

    /// Returns the cached linkset record for a given object UUID, if loaded.
    func linkset(for objectId: UUID) -> PathfindingLinksetRecord? {
        linksets.first { $0.id == objectId }
    }

    /// Commits terrain walkability coefficients A through D via `TerrainNavMeshProperties`.
    @discardableResult
    func updateTerrainWalkability(
        _ coefficients: PathfindingWalkabilityCoefficients
    ) async -> Bool {
        guard hasSession, hasTerrainPropertiesCapability else {
            lastError = .capabilityUnavailable(capabilityName: PathfindingCapabilityKey.terrainNavMeshProperties)
            return false
        }
        isUpdating = true
        defer { isUpdating = false }
        let outcome = await gateway.updateTerrainWalkability(coefficients, hasSession: hasSession)
        switch outcome {
        case .live(let updated):
            terrainCoefficients = updated
            lastError = nil
            return true
        case .capabilityGone:
            hasTerrainPropertiesCapability = false
            lastError = .capabilityUnavailable(capabilityName: PathfindingCapabilityKey.terrainNavMeshProperties)
            return false
        case .notAuthorized:
            lastError = .permissionDeniedTerrain
            return false
        case .unavailable:
            lastError = .unavailableInRegion
            return false
        case .failed:
            lastError = .terrainWalkabilityUpdateFailed
            return false
        }
    }

    private func applyUpdatedLinksets(
        updates: [PathfindingLinksetUpdate],
        returned: [PathfindingLinksetRecord]
    ) {
        if !returned.isEmpty {
            linksets = PathfindingLlsdCodec.mergeLinksets(
                regionObjects: linksets,
                navMeshProperties: returned
            )
            return
        }
        let byId = Dictionary(uniqueKeysWithValues: updates.map { ($0.objectId, $0) })
        var updatedList = linksets
        for index in updatedList.indices {
            if let patch = byId[updatedList[index].id] {
                updatedList[index].useType = patch.useType
                updatedList[index].coefficients = patch.coefficients
            }
        }
        linksets = updatedList
    }
}
