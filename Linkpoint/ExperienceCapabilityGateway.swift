// ExperienceCapabilityGateway.swift — Pure-Swift HTTP/LLSD client, codec,
// and deduplicating in-memory cache for Second Life Experiences capabilities
// (`AgentExperiences`, `GetExperiences`, `FindExperienceByName`,
// `GetAdminExperiences`, `GetCreatorExperiences`, `UpdateExperience`, and
// `RegionExperiences`).
//
// Compiled in `LinkpointCore` (pure Foundation + Observation, no UIKit or
// `linkpoint_base` imports) so SwiftPM unit tests verify LLSD serialization,
// lookup deduplication, capability security filtering, HTTP 404/410 expiry,
// and parcel mutation gating directly on macOS and Linux.

import Foundation
import Observation
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

// MARK: - Capability Keys & Models

/// Canonical Second Life capability keys for Experiences management.
public enum ExperienceCapabilityKey {
    public static let agentExperiences = "AgentExperiences"
    public static let getExperiences = "GetExperiences"
    public static let findExperienceByName = "FindExperienceByName"
    public static let getAdminExperiences = "GetAdminExperiences"
    public static let getCreatorExperiences = "GetCreatorExperiences"
    public static let updateExperience = "UpdateExperience"
    public static let regionExperiences = "RegionExperiences"

    public static let allKeys: [String] = [
        agentExperiences,
        getExperiences,
        findExperienceByName,
        getAdminExperiences,
        getCreatorExperiences,
        updateExperience,
        regionExperiences,
    ]
}

/// Content maturity rating advertised for a Second Life Experience.
public enum ExperienceMaturity: String, Codable, Equatable, Hashable, Sendable {
    case general
    case moderate
    case adult
    case unknown

    public var displayLabel: String {
        switch self {
        case .general: return "General"
        case .moderate: return "Moderate"
        case .adult: return "Adult"
        case .unknown: return "Unrated"
        }
    }

    public static func parse(_ raw: String?) -> ExperienceMaturity {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return .unknown
        }
        switch trimmed.lowercased() {
        case "pg", "general", "13":
            return .general
        case "m", "moderate", "mature", "21":
            return .moderate
        case "a", "adult", "42":
            return .adult
        default:
            return .unknown
        }
    }
}

/// Avatar-level permission status for an Experience.
public enum ExperiencePermissionState: String, Equatable, Hashable, Sendable {
    case allowed
    case blocked
    case none

    public var displayLabel: String {
        switch self {
        case .allowed: return "Allowed"
        case .blocked: return "Blocked"
        case .none: return "Not Set"
        }
    }
}

/// Avatar-level action sent to `AgentExperiences`.
public enum AgentExperienceAction: String, Equatable, Hashable, Sendable {
    case allow
    case forget
    case block
}

/// Tabs exposed by the Avatar Experiences manager (matching Firestorm `LLFloaterExperiences`).
public enum ExperienceListTab: String, CaseIterable, Identifiable, Equatable, Hashable, Sendable {
    case allowed
    case blocked
    case search
    case admin
    case contributor
    case owned

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .allowed: return "Allowed"
        case .blocked: return "Blocked"
        case .search: return "Search"
        case .admin: return "Admin"
        case .contributor: return "Contributor"
        case .owned: return "Owned"
        }
    }
}

/// Second Life Experience metadata returned by `GetExperiences` and
/// `FindExperienceByName` (`LLExperienceCache` record).
public struct ExperienceProfile: Identifiable, Equatable, Hashable, Sendable {
    // Property bit flags from Second Life `llexperiencecache.h`.
    public static let propertyInvalid = 1 << 0
    public static let propertyPrivileged = 1 << 1
    public static let propertyGridWide = 1 << 2
    public static let propertyPrivate = 1 << 3
    public static let propertyDisabled = 1 << 4
    public static let propertySuspended = 1 << 5

    public let id: UUID
    public let name: String
    public let description: String
    public let ownerId: UUID?
    public let groupId: UUID?
    public let slurl: String?
    public let marketplaceUrl: String?
    public let logoId: UUID?
    public let properties: Int
    public let maturity: ExperienceMaturity

    public init(
        id: UUID,
        name: String,
        description: String = "",
        ownerId: UUID? = nil,
        groupId: UUID? = nil,
        slurl: String? = nil,
        marketplaceUrl: String? = nil,
        logoId: UUID? = nil,
        properties: Int = 0,
        maturity: ExperienceMaturity = .unknown
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.ownerId = ownerId
        self.groupId = groupId
        self.slurl = slurl
        self.marketplaceUrl = marketplaceUrl
        // BoM sentinel logo masks like null (s1884).
        self.logoId = CapabilityAssetSentinelPolicy.experienceLogoId(logoId)
        self.properties = properties
        self.maturity = maturity
    }

    public var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? id.uuidString : trimmed
    }

    public var isPrivileged: Bool { properties & Self.propertyPrivileged != 0 }
    public var isGridWide: Bool { properties & Self.propertyGridWide != 0 }
    public var isPrivate: Bool { properties & Self.propertyPrivate != 0 }
    public var isDisabled: Bool { properties & Self.propertyDisabled != 0 }
    public var isSuspended: Bool { properties & Self.propertySuspended != 0 }
}

/// Snapshot of the resident's Allowed and Blocked Experiences (`AgentExperiences`).
public struct AgentExperiencesSnapshot: Equatable, Sendable {
    public let allowed: [UUID]
    public let blocked: [UUID]

    public init(allowed: [UUID] = [], blocked: [UUID] = []) {
        self.allowed = LandExperiencesPolicy.deduped(allowed)
        self.blocked = LandExperiencesPolicy.deduped(blocked)
    }

    public func permissionState(for id: UUID) -> ExperiencePermissionState {
        if allowed.contains(id) { return .allowed }
        if blocked.contains(id) { return .blocked }
        return .none
    }

    public func applying(action: AgentExperienceAction, for id: UUID) -> AgentExperiencesSnapshot {
        switch action {
        case .allow:
            return AgentExperiencesSnapshot(
                allowed: LandExperiencesPolicy.applyingAdd(id, to: allowed),
                blocked: LandExperiencesPolicy.applyingRemove(id, from: blocked)
            )
        case .block:
            return AgentExperiencesSnapshot(
                allowed: LandExperiencesPolicy.applyingRemove(id, from: allowed),
                blocked: LandExperiencesPolicy.applyingAdd(id, to: blocked)
            )
        case .forget:
            return AgentExperiencesSnapshot(
                allowed: LandExperiencesPolicy.applyingRemove(id, from: allowed),
                blocked: LandExperiencesPolicy.applyingRemove(id, from: blocked)
            )
        }
    }
}

/// Snapshot of parcel and estate Experience lists returned by `RegionExperiences`.
public struct RegionExperiencesSnapshot: Equatable, Sendable {
    public let parcelAllowed: [UUID]
    public let parcelBlocked: [UUID]
    public let estateKey: [UUID]
    public let estateAllowed: [UUID]
    public let estateBlocked: [UUID]

    public init(
        parcelAllowed: [UUID] = [],
        parcelBlocked: [UUID] = [],
        estateKey: [UUID] = [],
        estateAllowed: [UUID] = [],
        estateBlocked: [UUID] = []
    ) {
        self.parcelAllowed = LandExperiencesPolicy.deduped(parcelAllowed)
        self.parcelBlocked = LandExperiencesPolicy.deduped(parcelBlocked)
        self.estateKey = LandExperiencesPolicy.deduped(estateKey)
        self.estateAllowed = LandExperiencesPolicy.deduped(estateAllowed)
        self.estateBlocked = LandExperiencesPolicy.deduped(estateBlocked)
    }
}

/// Outcome returned by `ExperienceCapabilityGateway` operations.
public enum ExperienceGatewayOutcome<Value: Equatable & Sendable>: Equatable, Sendable {
    case live(Value)
    case unavailable(String)
    case capabilityGone(CapabilityGoneError)
    case notAuthorized
    case failed(String)
}

/// Mirror cycle 1135 + session 2052: experience failure copy,
/// mirroring Android d040b0e0 (NotificationCardSections
/// experience-permission actions). A failed or unavailable
/// experience operation presents only the localized
/// `core_error_generic` fallback: raw exception / server
/// text never reaches the UI, and the disconnected message
/// is not a fallback either. The store carries the catalog
/// key; views resolve it through the Environment locale so
/// live language switching applies (iOS parameters: touch
/// sheet/hub, VoiceOver polite status reads the resolved
/// string, no entitlement or lifecycle change).
enum ExperiencePermissionErrorPolicy {
    static let failureMessageKey =
        UserFacingErrorClassifier.genericKey

    static func messageKey(rawMessage: String?) -> String {
        _ = rawMessage
        return failureMessageKey
    }
}

/// Session 2052: canonical name for the store-wide rule;
/// the cycle-1135 permission name remains as an alias.
typealias ExperienceFailureErrorPolicy =
    ExperiencePermissionErrorPolicy

// MARK: - LLSD XML Codec

/// Pure-Foundation LLSD XML encoder, URL builder, and response parser for
/// Second Life Experiences capabilities.
public enum ExperienceLlsdCodec {
    public static let contentType = LlsdXmlCodec.llsdXmlContentType
    public static let acceptHeader = LlsdXmlCodec.llsdXmlContentType

    /// Validates and extracts an Experience capability URL from `capabilities`
    /// through `EndpointSecurityPolicy.filterCapabilityUrls` and the grid's
    /// HTTPS/loopback/cleartext-opt-in rules (s1830: the opt-in was not
    /// threaded here, so an opted-in cleartext custom grid's Experience
    /// caps were rejected after filtering kept them). Returns `nil` when
    /// missing, empty, or rejected by security policy.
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

    /// Returns the subset of registered Experience capabilities that pass
    /// `EndpointSecurityPolicy.filterCapabilityUrls` and HTTPS/loopback rules.
    public static func filteredExperienceCapabilities(
        from capabilities: [String: String],
        policy: EndpointSecurityPolicy
    ) -> [String: String] {
        var result: [String: String] = [:]
        for key in ExperienceCapabilityKey.allKeys {
            if let url = validatedCapabilityURL(for: key, from: capabilities, policy: policy) {
                result[key] = url
            }
        }
        return result
    }

    // MARK: URL Builders

    /// Builds a `GetExperiences` request URL with deduplicated `experience_id`
    /// query parameters (filtering out the nil UUID).
    public static func buildGetExperiencesURL(
        capabilityUrl: String,
        experienceIds: [UUID]
    ) -> URL? {
        let validIds = LandExperiencesPolicy.deduped(
            experienceIds.filter { $0 != LlsdXmlCodec.nilUuid }
        )
        guard !validIds.isEmpty,
              var components = URLComponents(
                  string: capabilityUrl.trimmingCharacters(in: .whitespacesAndNewlines)
              ) else {
            return nil
        }
        var items = components.queryItems ?? []
        items.removeAll { $0.name.lowercased() == "experience_id" }
        for id in validIds {
            items.append(URLQueryItem(name: "experience_id", value: id.uuidString.lowercased()))
        }
        components.queryItems = items
        return components.url
    }

    /// Builds a `FindExperienceByName` request URL with `query`, `page`, and `page_size`.
    public static func buildFindExperienceByNameURL(
        capabilityUrl: String,
        query: String,
        page: Int = 1,
        pageSize: Int = 50
    ) -> URL? {
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedQuery.isEmpty,
              var components = URLComponents(
                  string: capabilityUrl.trimmingCharacters(in: .whitespacesAndNewlines)
              ) else {
            return nil
        }
        var items = components.queryItems ?? []
        items.removeAll {
            let lower = $0.name.lowercased()
            return lower == "query" || lower == "page" || lower == "page_size"
        }
        items.append(URLQueryItem(name: "query", value: trimmedQuery))
        items.append(URLQueryItem(name: "page", value: String(max(1, page))))
        items.append(URLQueryItem(name: "page_size", value: String(min(max(1, pageSize), 100))))
        components.queryItems = items
        return components.url
    }

    /// Builds a `RegionExperiences` request URL, optionally scoped to `parcel_id`.
    public static func buildRegionExperiencesURL(
        capabilityUrl: String,
        parcelLocalId: Int? = nil
    ) -> URL? {
        let trimmed = capabilityUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, var components = URLComponents(string: trimmed) else {
            return nil
        }
        if let parcelLocalId, parcelLocalId >= 0 {
            var items = components.queryItems ?? []
            items.removeAll { $0.name.lowercased() == "parcel_id" }
            items.append(URLQueryItem(name: "parcel_id", value: String(parcelLocalId)))
            components.queryItems = items
        }
        return components.url
    }

    // MARK: Encoders

    /// Encodes an `AgentExperiences` Allow / Forget / Block mutation as LLSD XML.
    public static func encodeAgentExperienceMutation(
        experienceId: UUID,
        action: AgentExperienceAction
    ) -> Data {
        let idString = experienceId.uuidString.lowercased()
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <llsd><map>\
        <key>experience_id</key><uuid>\(idString)</uuid>\
        <key>action</key><string>\(LlsdXmlCodec.xmlEscape(action.rawValue))</string>\
        </map></llsd>
        """
        return Data(xml.utf8)
    }

    /// Encodes a parcel `RegionExperiences` Allowed / Blocked update as LLSD XML.
    public static func encodeRegionExperiencesUpdate(
        parcelLocalId: Int,
        allowed: [UUID],
        blocked: [UUID]
    ) -> Data {
        let allowedXml = LandExperiencesPolicy.deduped(
            allowed.filter { $0 != LlsdXmlCodec.nilUuid }
        )
        .map { "<uuid>\($0.uuidString.lowercased())</uuid>" }
        .joined()
        let blockedXml = LandExperiencesPolicy.deduped(
            blocked.filter { $0 != LlsdXmlCodec.nilUuid }
        )
        .map { "<uuid>\($0.uuidString.lowercased())</uuid>" }
        .joined()
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <llsd><map>\
        <key>parcel_id</key><integer>\(parcelLocalId)</integer>\
        <key>allowed</key><array>\(allowedXml)</array>\
        <key>blocked</key><array>\(blockedXml)</array>\
        </map></llsd>
        """
        return Data(xml.utf8)
    }

    /// Encodes an `UpdateExperience` metadata update payload as LLSD XML.
    public static func encodeUpdateExperience(profile: ExperienceProfile) -> Data {
        var body = """
        <key>public_id</key><uuid>\(profile.id.uuidString.lowercased())</uuid>\
        <key>name</key><string>\(LlsdXmlCodec.xmlEscape(profile.name))</string>\
        <key>description</key><string>\(LlsdXmlCodec.xmlEscape(profile.description))</string>\
        <key>properties</key><integer>\(profile.properties)</integer>
        """
        if let groupId = profile.groupId, groupId != LlsdXmlCodec.nilUuid {
            body += "<key>group_id</key><uuid>\(groupId.uuidString.lowercased())</uuid>"
        }
        if let slurl = profile.slurl, !slurl.isEmpty {
            body += "<key>slurl</key><string>\(LlsdXmlCodec.xmlEscape(slurl))</string>"
        }
        if let marketplaceUrl = profile.marketplaceUrl, !marketplaceUrl.isEmpty {
            body += "<key>marketplace</key><string>\(LlsdXmlCodec.xmlEscape(marketplaceUrl))</string>"
        }
        if let logoId = CapabilityAssetSentinelPolicy.experienceLogoId(profile.logoId) {
            body += "<key>logo</key><uuid>\(logoId.uuidString.lowercased())</uuid>"
        }
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <llsd><map>\(body)</map></llsd>
        """
        return Data(xml.utf8)
    }

    // MARK: Parsers

    /// Parses a `GetExperiences` or `FindExperienceByName` LLSD XML response into
    /// `[ExperienceProfile]`.
    public static func parseExperiencesResponse(_ data: Data) -> [ExperienceProfile] {
        guard !data.isEmpty, let root = LlsdXmlCodec.parseLlsdTree(data) else {
            return []
        }
        var rawRecords: [[String: Any]] = []
        if let dict = root as? [String: Any] {
            if let keysArray = dict["experience_keys"] as? [Any] {
                rawRecords = keysArray.compactMap { $0 as? [String: Any] }
            } else if let expArray = dict["experiences"] as? [Any] {
                rawRecords = expArray.compactMap { $0 as? [String: Any] }
            } else if dict["public_id"] != nil || dict["experience_id"] != nil {
                rawRecords = [dict]
            }
        } else if let arr = root as? [Any] {
            rawRecords = arr.compactMap { $0 as? [String: Any] }
        }

        var seen: Set<UUID> = []
        var profiles: [ExperienceProfile] = []
        for record in rawRecords {
            guard let profile = parseExperienceRecord(record),
                  seen.insert(profile.id).inserted else {
                continue
            }
            profiles.append(profile)
        }
        return profiles
    }

    /// Parses an LLSD XML response containing an array of Experience UUIDs
    /// (`GetAdminExperiences` / `GetCreatorExperiences`).
    public static func parseExperienceIdList(
        _ data: Data,
        keys: [String] = ["experience_ids", "experiences", "ids"]
    ) -> [UUID] {
        guard !data.isEmpty, let root = LlsdXmlCodec.parseLlsdTree(data) else {
            return []
        }
        if let arr = root as? [Any] {
            return extractUuids(from: arr)
        }
        guard let dict = root as? [String: Any] else {
            return []
        }
        for key in keys {
            if let arr = dict[key] as? [Any] {
                return extractUuids(from: arr)
            }
        }
        return []
    }

    /// Parses an `AgentExperiences` LLSD XML response into Allowed and Blocked UUID lists.
    public static func parseAgentExperiences(_ data: Data) -> AgentExperiencesSnapshot {
        guard !data.isEmpty,
              let root = LlsdXmlCodec.parseLlsdTree(data) as? [String: Any] else {
            return AgentExperiencesSnapshot()
        }
        let allowed = extractUuids(from: root["experiences"] ?? root["allowed"])
        let blocked = extractUuids(from: root["blocked"])
        return AgentExperiencesSnapshot(allowed: allowed, blocked: blocked)
    }

    /// Parses a `RegionExperiences` LLSD XML response into parcel and estate Experience lists.
    public static func parseRegionExperiences(_ data: Data) -> RegionExperiencesSnapshot {
        guard !data.isEmpty,
              let root = LlsdXmlCodec.parseLlsdTree(data) as? [String: Any] else {
            return RegionExperiencesSnapshot()
        }
        let parcelAllowed = extractUuids(from: root["allowed"] ?? root["parcel_allowed"])
        let parcelBlocked = extractUuids(from: root["blocked"] ?? root["parcel_blocked"])
        let estateKey = extractUuids(from: root["key_experiences"] ?? root["trusted"] ?? root["estate_key"])
        let estateAllowed = extractUuids(from: root["estate_allowed"] ?? root["allowed_experiences"])
        let estateBlocked = extractUuids(from: root["estate_blocked"] ?? root["blocked_experiences"])
        return RegionExperiencesSnapshot(
            parcelAllowed: parcelAllowed,
            parcelBlocked: parcelBlocked,
            estateKey: estateKey,
            estateAllowed: estateAllowed,
            estateBlocked: estateBlocked
        )
    }

    /// Returns a server rejection message if the LLSD XML response explicitly
    /// indicates `success == false` or contains an `error` string.
    public static func parseServerRejectionMessage(from data: Data) -> String? {
        guard !data.isEmpty,
              let topLevel = LlsdXmlCodec.parseTopLevelMap(data, options: .default) else {
            return nil
        }
        if let rawSuccess = topLevel["success"]?.lowercased(),
           rawSuccess == "false" || rawSuccess == "0" {
            let message = topLevel["message"]?.trimmingCharacters(in: .whitespacesAndNewlines)
            if let message, !message.isEmpty {
                return message
            }
            return "Simulator rejected the Experiences request."
        }
        if let error = topLevel["error"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !error.isEmpty {
            return error
        }
        return nil
    }

    // MARK: Private Helpers

    private static func parseExperienceRecord(_ record: [String: Any]) -> ExperienceProfile? {
        guard let id = parseUuid(record["public_id"] ?? record["experience_id"] ?? record["id"]) else {
            return nil
        }
        let name = (record["name"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let description = (record["description"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let ownerId = parseUuid(record["agent_id"] ?? record["owner_id"])
        let groupId = parseUuid(record["group_id"])
        let slurl = nonEmptyString(record["slurl"])
        let marketplaceUrl = nonEmptyString(record["marketplace"] ?? record["marketplace_url"])
        let logoId = parseUuid(record["logo"] ?? record["logo_id"])
        let properties = LlsdXmlCodec.parseIntValue(record["properties"] as? String) ?? 0
        let maturity = ExperienceMaturity.parse(record["maturity"] as? String)
        return ExperienceProfile(
            id: id,
            name: name,
            description: description,
            ownerId: ownerId,
            groupId: groupId,
            slurl: slurl,
            marketplaceUrl: marketplaceUrl,
            logoId: logoId,
            properties: properties,
            maturity: maturity
        )
    }

    private static func parseUuid(_ raw: Any?) -> UUID? {
        guard let str = raw as? String else { return nil }
        let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let uuid = UUID(uuidString: trimmed),
              uuid != LlsdXmlCodec.nilUuid else {
            return nil
        }
        return uuid
    }

    private static func extractUuids(from raw: Any?) -> [UUID] {
        guard let array = raw as? [Any] else { return [] }
        let parsed = array.compactMap { parseUuid($0) }
        return LandExperiencesPolicy.deduped(parsed)
    }

    private static func nonEmptyString(_ raw: Any?) -> String? {
        guard let str = raw as? String else { return nil }
        let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

// MARK: - Experience Capability Gateway

/// Protocol-typed gateway for Second Life Experiences HTTP/LLSD capabilities.
protocol ExperienceCapabilityGateway {
    func availability(
        hasSession: Bool,
        capabilities: [String: String],
        policy: EndpointSecurityPolicy
    ) -> CapabilityAvailability

    func fetchExperiences(
        ids: [UUID],
        hasSession: Bool
    ) async -> ExperienceGatewayOutcome<[ExperienceProfile]>

    func findExperiencesByName(
        query: String,
        hasSession: Bool
    ) async -> ExperienceGatewayOutcome<[ExperienceProfile]>

    func fetchAgentExperiences(
        hasSession: Bool
    ) async -> ExperienceGatewayOutcome<AgentExperiencesSnapshot>

    func updateAgentExperience(
        id: UUID,
        action: AgentExperienceAction,
        hasSession: Bool
    ) async -> ExperienceGatewayOutcome<AgentExperiencesSnapshot>

    func fetchAdminExperiences(
        hasSession: Bool
    ) async -> ExperienceGatewayOutcome<[UUID]>

    func fetchCreatorExperiences(
        hasSession: Bool
    ) async -> ExperienceGatewayOutcome<[UUID]>

    func fetchRegionExperiences(
        parcelLocalId: Int?,
        hasSession: Bool
    ) async -> ExperienceGatewayOutcome<RegionExperiencesSnapshot>

    func updateParcelExperiences(
        parcelLocalId: Int,
        allowed: [UUID],
        blocked: [UUID],
        authority: ParcelAdminAuthorityContext,
        hasSession: Bool
    ) async -> ExperienceGatewayOutcome<RegionExperiencesSnapshot>
}

/// Pure-Swift `ExperienceCapabilityGateway` backed by the policy holder's
/// pinned transport (s1830, c966 route: opted-in cleartext caps never ride
/// URLSession-direct, where release ATS blocks them; responses are capped)
/// or an injectable `DataLoader` for unit tests,
/// `EndpointSecurityPolicy.filterCapabilityUrls`, `ParcelAdminGatingPolicy`,
/// and `CapsGonePolicy` (HTTP 404/410 capability expiry).
final class LiveExperienceCapabilityGateway: ExperienceCapabilityGateway {
    typealias DataLoader = (URLRequest) async throws -> (Data, Int)

    private let capabilitiesProvider: @MainActor () -> [String: String]
    private let endpointPolicyProvider: @MainActor () -> EndpointSecurityPolicy
    private let onCapabilityGone: (@MainActor (String, String) -> Void)?
    private let dataLoader: DataLoader

    init(
        capabilitiesProvider: @escaping @MainActor () -> [String: String],
        endpointPolicyProvider: @escaping @MainActor () -> EndpointSecurityPolicy = { .publicOnly },
        onCapabilityGone: (@MainActor (String, String) -> Void)? = nil,
        dataLoader: DataLoader? = nil
    ) {
        self.capabilitiesProvider = capabilitiesProvider
        self.endpointPolicyProvider = endpointPolicyProvider
        self.onCapabilityGone = onCapabilityGone
        if let dataLoader {
            self.dataLoader = dataLoader
        } else {
            // The policy provider is @MainActor and cannot
            // be read synchronously here; the strict
            // placeholder never carries traffic because
            // the loader refreshes the holder from the
            // provider before every request (c966
            // moderation-gateway pattern).
            let holder = EndpointPolicySessionHolder(
                policy: .publicOnly,
                timeoutIntervalForRequest: 30,
                timeoutIntervalForResource: 60
            )
            self.dataLoader = { request in
                await holder.updatePolicy(endpointPolicyProvider())
                let (data, response) = try await holder.boundedData(
                    for: request,
                    maxResponseBytes: HttpResponseCapPolicy.maxCapabilityResponseBytes
                )
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                return (data, status)
            }
        }
    }

    func availability(
        hasSession: Bool,
        capabilities: [String: String],
        policy: EndpointSecurityPolicy
    ) -> CapabilityAvailability {
        guard hasSession else { return .unavailable }
        let filtered = ExperienceLlsdCodec.filteredExperienceCapabilities(
            from: capabilities,
            policy: policy
        )
        return filtered.isEmpty ? .unavailable : .available
    }

    func fetchExperiences(
        ids: [UUID],
        hasSession: Bool
    ) async -> ExperienceGatewayOutcome<[ExperienceProfile]> {
        guard hasSession else { return .unavailable("Not connected to grid.") }
        guard let capUrl = await resolveValidatedUrl(for: ExperienceCapabilityKey.getExperiences) else {
            return .unavailable("GetExperiences capability is unavailable on this region.")
        }
        guard let url = ExperienceLlsdCodec.buildGetExperiencesURL(
            capabilityUrl: capUrl,
            experienceIds: ids
        ) else {
            return .live([])
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(ExperienceLlsdCodec.acceptHeader, forHTTPHeaderField: "Accept")
        return await execute(
            request: request,
            capabilityKey: ExperienceCapabilityKey.getExperiences,
            capabilityUrl: capUrl
        ) { data in
            ExperienceLlsdCodec.parseExperiencesResponse(data)
        }
    }

    func findExperiencesByName(
        query: String,
        hasSession: Bool
    ) async -> ExperienceGatewayOutcome<[ExperienceProfile]> {
        guard hasSession else { return .unavailable("Not connected to grid.") }
        guard let capUrl = await resolveValidatedUrl(for: ExperienceCapabilityKey.findExperienceByName) else {
            return .unavailable("FindExperienceByName capability is unavailable on this region.")
        }
        guard let url = ExperienceLlsdCodec.buildFindExperienceByNameURL(
            capabilityUrl: capUrl,
            query: query
        ) else {
            return .live([])
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(ExperienceLlsdCodec.acceptHeader, forHTTPHeaderField: "Accept")
        return await execute(
            request: request,
            capabilityKey: ExperienceCapabilityKey.findExperienceByName,
            capabilityUrl: capUrl
        ) { data in
            ExperienceLlsdCodec.parseExperiencesResponse(data)
        }
    }

    func fetchAgentExperiences(
        hasSession: Bool
    ) async -> ExperienceGatewayOutcome<AgentExperiencesSnapshot> {
        guard hasSession else { return .unavailable("Not connected to grid.") }
        guard let capUrl = await resolveValidatedUrl(for: ExperienceCapabilityKey.agentExperiences) else {
            return .unavailable("AgentExperiences capability is unavailable on this region.")
        }
        guard let url = URL(string: capUrl) else {
            return .failed("AgentExperiences capability URL is invalid.")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(ExperienceLlsdCodec.acceptHeader, forHTTPHeaderField: "Accept")
        return await execute(
            request: request,
            capabilityKey: ExperienceCapabilityKey.agentExperiences,
            capabilityUrl: capUrl
        ) { data in
            ExperienceLlsdCodec.parseAgentExperiences(data)
        }
    }

    func updateAgentExperience(
        id: UUID,
        action: AgentExperienceAction,
        hasSession: Bool
    ) async -> ExperienceGatewayOutcome<AgentExperiencesSnapshot> {
        guard hasSession else { return .unavailable("Not connected to grid.") }
        guard let capUrl = await resolveValidatedUrl(for: ExperienceCapabilityKey.agentExperiences) else {
            return .unavailable("AgentExperiences capability is unavailable on this region.")
        }
        guard let url = URL(string: capUrl) else {
            return .failed("AgentExperiences capability URL is invalid.")
        }
        var request = URLRequest(url: url)
        request.httpMethod = action == .forget ? "DELETE" : "POST"
        request.setValue(ExperienceLlsdCodec.contentType, forHTTPHeaderField: "Content-Type")
        request.setValue(ExperienceLlsdCodec.acceptHeader, forHTTPHeaderField: "Accept")
        request.httpBody = ExperienceLlsdCodec.encodeAgentExperienceMutation(
            experienceId: id,
            action: action
        )
        return await execute(
            request: request,
            capabilityKey: ExperienceCapabilityKey.agentExperiences,
            capabilityUrl: capUrl
        ) { data in
            ExperienceLlsdCodec.parseAgentExperiences(data)
        }
    }

    func fetchAdminExperiences(
        hasSession: Bool
    ) async -> ExperienceGatewayOutcome<[UUID]> {
        guard hasSession else { return .unavailable("Not connected to grid.") }
        guard let capUrl = await resolveValidatedUrl(for: ExperienceCapabilityKey.getAdminExperiences) else {
            return .unavailable("GetAdminExperiences capability is unavailable on this region.")
        }
        guard let url = URL(string: capUrl) else {
            return .failed("GetAdminExperiences capability URL is invalid.")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(ExperienceLlsdCodec.acceptHeader, forHTTPHeaderField: "Accept")
        return await execute(
            request: request,
            capabilityKey: ExperienceCapabilityKey.getAdminExperiences,
            capabilityUrl: capUrl
        ) { data in
            ExperienceLlsdCodec.parseExperienceIdList(data)
        }
    }

    func fetchCreatorExperiences(
        hasSession: Bool
    ) async -> ExperienceGatewayOutcome<[UUID]> {
        guard hasSession else { return .unavailable("Not connected to grid.") }
        guard let capUrl = await resolveValidatedUrl(for: ExperienceCapabilityKey.getCreatorExperiences) else {
            return .unavailable("GetCreatorExperiences capability is unavailable on this region.")
        }
        guard let url = URL(string: capUrl) else {
            return .failed("GetCreatorExperiences capability URL is invalid.")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(ExperienceLlsdCodec.acceptHeader, forHTTPHeaderField: "Accept")
        return await execute(
            request: request,
            capabilityKey: ExperienceCapabilityKey.getCreatorExperiences,
            capabilityUrl: capUrl
        ) { data in
            ExperienceLlsdCodec.parseExperienceIdList(data)
        }
    }

    func fetchRegionExperiences(
        parcelLocalId: Int?,
        hasSession: Bool
    ) async -> ExperienceGatewayOutcome<RegionExperiencesSnapshot> {
        guard hasSession else { return .unavailable("Not connected to grid.") }
        guard let capUrl = await resolveValidatedUrl(for: ExperienceCapabilityKey.regionExperiences) else {
            return .unavailable("RegionExperiences capability is unavailable on this region.")
        }
        guard let url = ExperienceLlsdCodec.buildRegionExperiencesURL(
            capabilityUrl: capUrl,
            parcelLocalId: parcelLocalId
        ) else {
            return .failed("RegionExperiences capability URL is invalid.")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(ExperienceLlsdCodec.acceptHeader, forHTTPHeaderField: "Accept")
        return await execute(
            request: request,
            capabilityKey: ExperienceCapabilityKey.regionExperiences,
            capabilityUrl: capUrl
        ) { data in
            ExperienceLlsdCodec.parseRegionExperiences(data)
        }
    }

    func updateParcelExperiences(
        parcelLocalId: Int,
        allowed: [UUID],
        blocked: [UUID],
        authority: ParcelAdminAuthorityContext,
        hasSession: Bool
    ) async -> ExperienceGatewayOutcome<RegionExperiencesSnapshot> {
        guard hasSession else { return .unavailable("Not connected to grid.") }
        let canManageAllowed = ParcelAdminGatingPolicy.canPerform(
            .manageAllowed,
            parcel: authority.parcel,
            selfId: authority.selfId,
            groups: authority.groups,
            estateOwnerId: authority.estateOwnerId,
            isGodlike: authority.isGodlike
        )
        let canManageBanned = ParcelAdminGatingPolicy.canPerform(
            .manageBanned,
            parcel: authority.parcel,
            selfId: authority.selfId,
            groups: authority.groups,
            estateOwnerId: authority.estateOwnerId,
            isGodlike: authority.isGodlike
        )
        guard canManageAllowed || canManageBanned else {
            return .notAuthorized
        }
        guard let capUrl = await resolveValidatedUrl(for: ExperienceCapabilityKey.regionExperiences) else {
            return .unavailable("RegionExperiences capability is unavailable on this region.")
        }
        guard let url = ExperienceLlsdCodec.buildRegionExperiencesURL(
            capabilityUrl: capUrl,
            parcelLocalId: parcelLocalId
        ) else {
            return .failed("RegionExperiences capability URL is invalid.")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(ExperienceLlsdCodec.contentType, forHTTPHeaderField: "Content-Type")
        request.setValue(ExperienceLlsdCodec.acceptHeader, forHTTPHeaderField: "Accept")
        request.httpBody = ExperienceLlsdCodec.encodeRegionExperiencesUpdate(
            parcelLocalId: parcelLocalId,
            allowed: allowed,
            blocked: blocked
        )
        return await execute(
            request: request,
            capabilityKey: ExperienceCapabilityKey.regionExperiences,
            capabilityUrl: capUrl
        ) { data in
            if data.isEmpty {
                return RegionExperiencesSnapshot(parcelAllowed: allowed, parcelBlocked: blocked)
            }
            let parsed = ExperienceLlsdCodec.parseRegionExperiences(data)
            if parsed.parcelAllowed.isEmpty, parsed.parcelBlocked.isEmpty,
               !allowed.isEmpty || !blocked.isEmpty {
                return RegionExperiencesSnapshot(
                    parcelAllowed: allowed,
                    parcelBlocked: blocked,
                    estateKey: parsed.estateKey,
                    estateAllowed: parsed.estateAllowed,
                    estateBlocked: parsed.estateBlocked
                )
            }
            return parsed
        }
    }

    // MARK: Private Transport

    private func resolveValidatedUrl(for key: String) async -> String? {
        let capabilities = await capabilitiesProvider()
        let policy = await endpointPolicyProvider()
        return ExperienceLlsdCodec.validatedCapabilityURL(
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
    ) async -> ExperienceGatewayOutcome<Value> {
        do {
            let (data, status) = try await dataLoader(request)
            switch CapsGonePolicy.classifyEnvironmentFetch(status: status) {
            case .ok:
                if let rejection = ExperienceLlsdCodec.parseServerRejectionMessage(from: data) {
                    return .failed(rejection)
                }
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

// MARK: - In-Memory Cache & Observable Store

/// Pure-Swift `@MainActor @Observable` store mirroring `LLExperienceCache` with
/// bounded LRU caching, concurrent `GetExperiences` lookup deduplication,
/// avatar Experience list management, and parcel/estate Experience helpers.
@MainActor
@Observable
final class ExperienceCacheStore {
    private(set) var profilesById: [UUID: ExperienceProfile] = [:]
    private(set) var allowedIds: [UUID] = []
    private(set) var blockedIds: [UUID] = []
    private(set) var adminIds: [UUID] = []
    private(set) var contributorIds: [UUID] = []
    private(set) var ownedIds: [UUID] = []
    private(set) var searchResults: [ExperienceProfile] = []
    private(set) var isLoading = false
    private(set) var isUpdatingPermission = false
    private(set) var statusMessage: String?
    private(set) var errorMessage: String?
    private(set) var errorMessageKey: String?

    /// Session 2052: raw gateway failure text never reaches
    /// the UI on any store arm (fetch, refresh tabs, search,
    /// permission update) -- the Android d040b0e0 rule from
    /// mirror cycle 1135, generalised. Only the localized
    /// generic catalog key is presented; views resolve it
    /// through the Environment locale.
    private func presentRawFailure(_ message: String) {
        errorMessage = nil
        errorMessageKey = ExperienceFailureErrorPolicy
            .messageKey(rawMessage: message)
    }
    private(set) var capabilityAvailability: CapabilityAvailability = .unavailable
    private(set) var hasRegionExperiencesCapability = false
    private(set) var hasAgentExperiencesCapability = false
    private(set) var hasFindByNameCapability = false
    private(set) var hasSession = false

    @ObservationIgnored private var lruOrder: [UUID] = []
    @ObservationIgnored private let maxEntries: Int
    @ObservationIgnored private var inFlightLookups: [UUID: Task<ExperienceProfile?, Never>] = [:]
    @ObservationIgnored private var gateway: any ExperienceCapabilityGateway

    init(
        maxEntries: Int = 256,
        gateway: (any ExperienceCapabilityGateway)? = nil
    ) {
        self.maxEntries = max(1, maxEntries)
        self.gateway = gateway ?? LiveExperienceCapabilityGateway(
            capabilitiesProvider: { [:] },
            endpointPolicyProvider: { .publicOnly }
        )
    }

    func configureGateway(_ gateway: any ExperienceCapabilityGateway) {
        self.gateway = gateway
    }

    func applyCapabilities(
        _ capabilities: [String: String],
        policy: EndpointSecurityPolicy,
        hasSession: Bool
    ) {
        self.hasSession = hasSession
        capabilityAvailability = gateway.availability(
            hasSession: hasSession,
            capabilities: capabilities,
            policy: policy
        )
        let filtered = ExperienceLlsdCodec.filteredExperienceCapabilities(
            from: capabilities,
            policy: policy
        )
        hasRegionExperiencesCapability = hasSession && filtered[ExperienceCapabilityKey.regionExperiences] != nil
        hasAgentExperiencesCapability = hasSession && filtered[ExperienceCapabilityKey.agentExperiences] != nil
        hasFindByNameCapability = hasSession && filtered[ExperienceCapabilityKey.findExperienceByName] != nil
    }

    func resetForSessionChange() {
        for task in inFlightLookups.values {
            task.cancel()
        }
        inFlightLookups.removeAll()
        profilesById.removeAll()
        lruOrder.removeAll()
        allowedIds = []
        blockedIds = []
        adminIds = []
        contributorIds = []
        ownedIds = []
        searchResults = []
        isLoading = false
        isUpdatingPermission = false
        statusMessage = nil
        errorMessage = nil
        errorMessageKey = nil
        capabilityAvailability = .unavailable
        hasRegionExperiencesCapability = false
        hasAgentExperiencesCapability = false
        hasFindByNameCapability = false
        hasSession = false
    }

    // MARK: Cache Operations

    func profile(for id: UUID) -> ExperienceProfile? {
        guard let cached = profilesById[id] else { return nil }
        touchLru(id)
        return cached
    }

    func store(_ profiles: [ExperienceProfile]) {
        for profile in profiles {
            profilesById[profile.id] = profile
            touchLru(profile.id)
        }
        evictIfNeeded()
    }

    func permissionState(for id: UUID) -> ExperiencePermissionState {
        if allowedIds.contains(id) { return .allowed }
        if blockedIds.contains(id) { return .blocked }
        return .none
    }

    func experienceIds(for tab: ExperienceListTab) -> [UUID] {
        switch tab {
        case .allowed: return allowedIds
        case .blocked: return blockedIds
        case .search: return searchResults.map(\.id)
        case .admin: return adminIds
        case .contributor: return contributorIds
        case .owned: return ownedIds
        }
    }

    /// Fetches metadata for a single Experience, deduplicating concurrent
    /// `GetExperiences` lookups for the same UUID (`LLExperienceCache` pattern).
    @discardableResult
    func fetchProfile(id: UUID, forceRefresh: Bool = false) async -> ExperienceProfile? {
        guard id != LlsdXmlCodec.nilUuid else { return nil }
        if !forceRefresh, let cached = profile(for: id) {
            return cached
        }
        if let existingTask = inFlightLookups[id] {
            return await existingTask.value
        }

        let task = Task<ExperienceProfile?, Never> { [weak self] in
            guard let self else { return nil }
            let outcome = await self.gateway.fetchExperiences(ids: [id], hasSession: self.hasSession)
            switch outcome {
            case .live(let fetched):
                self.store(fetched)
                return fetched.first { $0.id == id }
            case .unavailable(let message), .failed(let message):
                self.presentRawFailure(message)
                return nil
            case .capabilityGone:
                self.errorMessageKey = nil
                self.errorMessage = "Experience lookup capability expired on this region."
                return nil
            case .notAuthorized:
                return nil
            }
        }
        inFlightLookups[id] = task
        let result = await task.value
        inFlightLookups.removeValue(forKey: id)
        return result
    }

    /// Batch-fetches uncached Experience profiles in a single `GetExperiences` call,
    /// skipping UUIDs already cached or currently in flight.
    func prefetchProfiles(ids: [UUID]) async {
        let missing = LandExperiencesPolicy.deduped(ids).filter {
            $0 != LlsdXmlCodec.nilUuid && profilesById[$0] == nil && inFlightLookups[$0] == nil
        }
        guard !missing.isEmpty else { return }

        let batchTask = Task<[UUID: ExperienceProfile], Never> { [weak self] in
            guard let self else { return [:] }
            let outcome = await self.gateway.fetchExperiences(ids: missing, hasSession: self.hasSession)
            if case .live(let fetched) = outcome {
                self.store(fetched)
                return Dictionary(uniqueKeysWithValues: fetched.map { ($0.id, $0) })
            }
            return [:]
        }

        for id in missing {
            inFlightLookups[id] = Task<ExperienceProfile?, Never> {
                let map = await batchTask.value
                return map[id]
            }
        }
        _ = await batchTask.value
        for id in missing {
            inFlightLookups.removeValue(forKey: id)
        }
    }

    // MARK: Avatar Experience Lists

    func refreshTab(_ tab: ExperienceListTab) async {
        guard hasSession, capabilityAvailability == .available else {
            errorMessage = nil
            errorMessageKey = nil
            return
        }
        isLoading = true
        errorMessage = nil
        errorMessageKey = nil
        defer { isLoading = false }

        switch tab {
        case .allowed, .blocked:
            let outcome = await gateway.fetchAgentExperiences(hasSession: hasSession)
            switch outcome {
            case .live(let snapshot):
                allowedIds = snapshot.allowed
                blockedIds = snapshot.blocked
                await prefetchProfiles(ids: snapshot.allowed + snapshot.blocked)
            case .unavailable(let message), .failed(let message):
                presentRawFailure(message)
            case .capabilityGone:
                hasAgentExperiencesCapability = false
                errorMessageKey = nil
                errorMessage = "AgentExperiences capability expired on this region."
            case .notAuthorized:
                errorMessageKey = nil
                errorMessage = "Not authorized to view avatar Experiences."
            }

        case .admin:
            let outcome = await gateway.fetchAdminExperiences(hasSession: hasSession)
            switch outcome {
            case .live(let ids):
                adminIds = ids
                await prefetchProfiles(ids: ids)
            case .unavailable(let message), .failed(let message):
                presentRawFailure(message)
            case .capabilityGone:
                errorMessageKey = nil
                errorMessage = "GetAdminExperiences capability expired on this region."
            case .notAuthorized:
                errorMessageKey = nil
                errorMessage = "Not authorized to view admin Experiences."
            }

        case .contributor, .owned:
            let outcome = await gateway.fetchCreatorExperiences(hasSession: hasSession)
            switch outcome {
            case .live(let ids):
                ownedIds = ids
                contributorIds = ids
                await prefetchProfiles(ids: ids)
            case .unavailable(let message), .failed(let message):
                presentRawFailure(message)
            case .capabilityGone:
                errorMessageKey = nil
                errorMessage = "GetCreatorExperiences capability expired on this region."
            case .notAuthorized:
                errorMessageKey = nil
                errorMessage = "Not authorized to view creator Experiences."
            }

        case .search:
            break
        }
    }

    func search(query: String) async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            searchResults = []
            errorMessage = nil
            errorMessageKey = nil
            return
        }
        guard hasSession, hasFindByNameCapability else {
            searchResults = []
            errorMessageKey = nil
            errorMessage = "Experience search is unavailable on this region."
            return
        }
        isLoading = true
        errorMessage = nil
        errorMessageKey = nil
        defer { isLoading = false }

        let outcome = await gateway.findExperiencesByName(query: trimmed, hasSession: hasSession)
        switch outcome {
        case .live(let profiles):
            store(profiles)
            searchResults = profiles
        case .unavailable(let message), .failed(let message):
            presentRawFailure(message)
        case .capabilityGone:
            hasFindByNameCapability = false
            errorMessageKey = nil
            errorMessage = "FindExperienceByName capability expired on this region."
        case .notAuthorized:
            errorMessageKey = nil
            errorMessage = "Not authorized to search Experiences."
        }
    }

    @discardableResult
    func setAgentPermission(id: UUID, action: AgentExperienceAction) async -> Bool {
        guard hasSession, hasAgentExperiencesCapability else {
            errorMessageKey = nil
            errorMessage = "AgentExperiences capability is unavailable on this region."
            return false
        }
        isUpdatingPermission = true
        errorMessage = nil
        errorMessageKey = nil
        statusMessage = nil
        defer { isUpdatingPermission = false }

        let outcome = await gateway.updateAgentExperience(
            id: id,
            action: action,
            hasSession: hasSession
        )
        switch outcome {
        case .live(let returnedSnapshot):
            let updated: AgentExperiencesSnapshot
            if returnedSnapshot.allowed.isEmpty, returnedSnapshot.blocked.isEmpty {
                updated = AgentExperiencesSnapshot(allowed: allowedIds, blocked: blockedIds)
                    .applying(action: action, for: id)
            } else {
                updated = returnedSnapshot
            }
            allowedIds = updated.allowed
            blockedIds = updated.blocked
            switch action {
            case .allow:
                statusMessage = "Experience allowed."
            case .forget:
                statusMessage = "Experience forgotten."
            case .block:
                statusMessage = "Experience blocked."
            }
            return true
        case .unavailable(let message), .failed(let message):
            // Mirror cycle 1135 (Android d040b0e0): raw failure
            // text must not reach the UI; present only the
            // localized generic fallback key.
            presentRawFailure(message)
            return false
        case .capabilityGone:
            hasAgentExperiencesCapability = false
            errorMessageKey = nil
            errorMessage = "AgentExperiences capability expired on this region."
            return false
        case .notAuthorized:
            errorMessageKey = nil
            errorMessage = "Not authorized to update Experience permissions."
            return false
        }
    }

    // MARK: Parcel & Estate Experiences

    func fetchParcelExperiences(
        parcelLocalId: Int?
    ) async -> ExperienceGatewayOutcome<RegionExperiencesSnapshot> {
        let outcome = await gateway.fetchRegionExperiences(
            parcelLocalId: parcelLocalId,
            hasSession: hasSession
        )
        if case .live(let snapshot) = outcome {
            let allIds = snapshot.parcelAllowed
                + snapshot.parcelBlocked
                + snapshot.estateKey
                + snapshot.estateAllowed
                + snapshot.estateBlocked
            await prefetchProfiles(ids: allIds)
        } else if case .capabilityGone = outcome {
            hasRegionExperiencesCapability = false
        }
        return outcome
    }

    func updateParcelExperiences(
        parcelLocalId: Int,
        allowed: [UUID],
        blocked: [UUID],
        authority: ParcelAdminAuthorityContext
    ) async -> ExperienceGatewayOutcome<RegionExperiencesSnapshot> {
        let outcome = await gateway.updateParcelExperiences(
            parcelLocalId: parcelLocalId,
            allowed: allowed,
            blocked: blocked,
            authority: authority,
            hasSession: hasSession
        )
        if case .capabilityGone = outcome {
            hasRegionExperiencesCapability = false
        }
        return outcome
    }

    // MARK: Private LRU Helpers

    private func touchLru(_ id: UUID) {
        if let idx = lruOrder.firstIndex(of: id) {
            lruOrder.remove(at: idx)
        }
        lruOrder.append(id)
    }

    private func evictIfNeeded() {
        while lruOrder.count > maxEntries {
            let oldest = lruOrder.removeFirst()
            profilesById.removeValue(forKey: oldest)
        }
    }
}
