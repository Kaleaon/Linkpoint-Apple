// GridSearchModels.swift — Pure-Swift models, inspector teleport resolution,
// group join fee policy, and VoiceOver formatters for GridSearchView.
//
// Compiled in `LinkpointCore` and `Linkpoint.app`.

import Foundation

/// Directory search categories for `GridSearchView`.
public enum GridSearchTab: String, CaseIterable, Identifiable {
    case places
    case people
    case events
    case groups

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .places: return "Places"
        case .people: return "People"
        case .events: return "Events"
        case .groups: return "Groups"
        }
    }

    public var sfSymbol: String {
        switch self {
        case .places: return "mappin.and.ellipse"
        case .people: return "person.2"
        case .events: return "calendar"
        case .groups: return "person.3"
        }
    }

    public var placeholder: String {
        switch self {
        case .places: return "Search places and parcels"
        case .people: return "Search residents"
        case .events: return "Search grid events"
        case .groups: return "Search groups"
        }
    }
}

/// A place / parcel directory result (`ParcelInfo` / `DirPlacesReply`).
public struct GridSearchPlaceResult: Equatable, Identifiable {
    public var id: String
    public var name: String
    public var description: String
    public var simName: String
    public var globalX: Double
    public var globalY: Double
    public var globalZ: Double
    public var flags: Int64
    public var dwell: Float
    public var area: Int

    public init(
        id: String,
        name: String,
        description: String = "",
        simName: String,
        globalX: Double = 0,
        globalY: Double = 0,
        globalZ: Double = 25,
        flags: Int64 = 0,
        dwell: Float = 0,
        area: Int = 0
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.simName = simName
        self.globalX = globalX
        self.globalY = globalY
        self.globalZ = globalZ
        self.flags = flags
        self.dwell = dwell
        self.area = area
    }

    public var directoryCoords: MapSearchTeleportPolicy.DirectoryCoords {
        MapSearchTeleportPolicy.directoryCoords(
            globalX: globalX,
            globalY: globalY,
            globalZ: globalZ,
            flags: flags
        )
    }

    public var inspectorTeleport: MapSearchTeleportPolicy.InspectorTeleport {
        MapSearchTeleportPolicy.inspectorTeleport(
            name: name,
            simName: simName,
            coords: directoryCoords
        )
    }

    /// True when this hit came from a live `DirPlacesReply` (UUID parcel ID)
    /// and is missing its region name or teleportable coordinates.
    public var needsDetailHydration: Bool {
        guard UUID(uuidString: id) != nil else { return false }
        return simName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || inspectorTeleport == .unavailable
    }

    /// List row subtitle omitting blank `simName` so no leading middle dot renders.
    public var rowSubtitle: String {
        [simName, directoryCoords.maturityLabel]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }

    /// Merges resolved `ParcelInfo` detail fields onto a list hit while
    /// preserving non-empty list values if the reply omits them.
    public func mergingDetails(_ details: GridSearchPlaceResult) -> GridSearchPlaceResult {
        let hasCoords = details.globalX > 0 || details.globalY > 0
        return GridSearchPlaceResult(
            id: details.id.isEmpty ? id : details.id,
            name: details.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? name : details.name,
            description: details.description.isEmpty ? description : details.description,
            simName: details.simName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? simName : details.simName,
            globalX: hasCoords ? details.globalX : globalX,
            globalY: hasCoords ? details.globalY : globalY,
            globalZ: hasCoords ? details.globalZ : globalZ,
            flags: details.flags != 0 ? details.flags : flags,
            dwell: details.dwell > 0 ? details.dwell : dwell,
            area: details.area > 0 ? details.area : area
        )
    }
}

/// A resident directory result (`DirPeopleReply`).
public struct GridSearchPersonResult: Equatable, Identifiable {
    public var id: String
    public var displayName: String
    public var username: String
    public var isOnline: Bool
    public var isFriend: Bool
    public var about: String

    public init(
        id: String,
        displayName: String,
        username: String = "",
        isOnline: Bool = false,
        isFriend: Bool = false,
        about: String = ""
    ) {
        self.id = id
        self.displayName = displayName
        self.username = username
        self.isOnline = isOnline
        self.isFriend = isFriend
        self.about = about
    }
}

/// An event directory result (`EventInfo` / `DirEventsReply`).
public struct GridSearchEventResult: Equatable, Identifiable {
    public var id: UInt32
    public var name: String
    public var category: String
    public var dateText: String
    public var dateUtc: UInt32
    public var durationMinutes: Int
    public var coverAmount: Int
    public var description: String
    public var simName: String
    public var globalX: Double
    public var globalY: Double
    public var globalZ: Double
    public var flags: Int64

    public init(
        id: UInt32,
        name: String,
        category: String = "General",
        dateText: String = "",
        dateUtc: UInt32 = 0,
        durationMinutes: Int = 60,
        coverAmount: Int = 0,
        description: String = "",
        simName: String,
        globalX: Double = 0,
        globalY: Double = 0,
        globalZ: Double = 25,
        flags: Int64 = 0
    ) {
        self.id = id
        self.name = name
        self.category = category
        self.dateText = dateText
        self.dateUtc = dateUtc
        self.durationMinutes = durationMinutes
        self.coverAmount = coverAmount
        self.description = description
        self.simName = simName
        self.globalX = globalX
        self.globalY = globalY
        self.globalZ = globalZ
        self.flags = flags
    }

    public var directoryCoords: MapSearchTeleportPolicy.DirectoryCoords {
        MapSearchTeleportPolicy.directoryCoords(
            globalX: globalX,
            globalY: globalY,
            globalZ: globalZ,
            flags: flags
        )
    }

    public var inspectorTeleport: MapSearchTeleportPolicy.InspectorTeleport {
        MapSearchTeleportPolicy.inspectorTeleport(
            name: name,
            simName: simName,
            coords: directoryCoords
        )
    }

    /// True when this hit came from a live `DirEventsReply` and is missing
    /// its region name or teleportable coordinates.
    public var needsDetailHydration: Bool {
        guard id != 0 else { return false }
        return simName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || inspectorTeleport == .unavailable
    }

    /// List row subtitle omitting blank `simName` or `category` so no empty middle-dot separators render.
    public var rowSubtitle: String {
        [category, simName, directoryCoords.maturityLabel]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }

    /// Merges resolved `EventInfo` detail fields onto a list hit while
    /// preserving non-empty list values if the reply omits them.
    public func mergingDetails(_ details: GridSearchEventResult) -> GridSearchEventResult {
        let hasCoords = details.globalX > 0 || details.globalY > 0
        return GridSearchEventResult(
            id: details.id != 0 ? details.id : id,
            name: details.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? name : details.name,
            category: details.category.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? category : details.category,
            dateText: details.dateText.isEmpty ? dateText : details.dateText,
            durationMinutes: details.durationMinutes > 0 ? details.durationMinutes : durationMinutes,
            coverAmount: details.coverAmount > 0 ? details.coverAmount : coverAmount,
            description: details.description.isEmpty ? description : details.description,
            simName: details.simName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? simName : details.simName,
            globalX: hasCoords ? details.globalX : globalX,
            globalY: hasCoords ? details.globalY : globalY,
            globalZ: hasCoords ? details.globalZ : globalZ,
            flags: details.flags != 0 ? details.flags : flags
        )
    }
}

/// A group directory result (`GroupProfile` / `DirGroupsReply`).
public struct GridSearchGroupResult: Equatable, Identifiable {
    public var id: UUID
    public var name: String
    public var charter: String
    public var memberCount: Int
    public var roleCount: Int
    public var openEnrollment: Bool
    public var membershipFee: Int
    public var isMember: Bool
    public var memberTitle: String
    public var insigniaId: UUID?
    public var founderId: UUID?
    public var founderName: String?
    public var showInList: Bool
    public var allowPublish: Bool
    public var maturePublish: Bool

    public init(
        id: UUID,
        name: String,
        charter: String = "",
        memberCount: Int = 0,
        roleCount: Int = 0,
        openEnrollment: Bool = true,
        membershipFee: Int = 0,
        isMember: Bool = false,
        memberTitle: String = "",
        insigniaId: UUID? = nil,
        founderId: UUID? = nil,
        founderName: String? = nil,
        showInList: Bool = true,
        allowPublish: Bool = false,
        maturePublish: Bool = false
    ) {
        self.id = id
        self.name = name
        self.charter = charter
        self.memberCount = max(0, memberCount)
        self.roleCount = max(0, roleCount)
        self.openEnrollment = openEnrollment
        self.membershipFee = max(0, membershipFee)
        self.isMember = isMember
        self.memberTitle = memberTitle
        self.insigniaId = insigniaId
        self.founderId = founderId
        self.founderName = founderName
        self.showInList = showInList
        self.allowPublish = allowPublish
        self.maturePublish = maturePublish
    }

    public func toModalProfile() -> SearchActionsPolicy.GroupModalProfile {
        SearchActionsPolicy.GroupModalProfile(
            name: name,
            memberCount: memberCount,
            roleCount: roleCount,
            openEnrollment: openEnrollment,
            membershipFee: membershipFee,
            charter: charter,
            memberTitle: memberTitle,
            insigniaId: insigniaId,
            founderId: founderId
        )
    }
}

/// Combined results container for a directory query.
public struct GridSearchResultsPage: Equatable {
    public var places: [GridSearchPlaceResult]
    public var people: [GridSearchPersonResult]
    public var events: [GridSearchEventResult]
    public var groups: [GridSearchGroupResult]
    public var statusNote: String?

    public init(
        places: [GridSearchPlaceResult] = [],
        people: [GridSearchPersonResult] = [],
        events: [GridSearchEventResult] = [],
        groups: [GridSearchGroupResult] = [],
        statusNote: String? = nil
    ) {
        self.places = places
        self.people = people
        self.events = events
        self.groups = groups
        self.statusNote = statusNote
    }

    public static let empty = GridSearchResultsPage()
}

/// Selection state for the search inspector sheet.
public enum GridSearchInspectorSelection: Equatable, Identifiable {
    case place(GridSearchPlaceResult)
    case person(GridSearchPersonResult)
    case event(GridSearchEventResult)
    case group(GridSearchGroupResult)

    public var id: String {
        switch self {
        case .place(let p): return "place-\(p.id)"
        case .person(let p): return "person-\(p.id)"
        case .event(let e): return "event-\(e.id)"
        case .group(let g): return "group-\(g.id.uuidString)"
        }
    }
}

/// Pure policy for group join eligibility and fee confirmation
/// (mirrors `docs/MAP-SEARCH-TELEPORT-IOS.md`: fee confirm when open + fee > 0 + not member).
public enum GridSearchGroupJoinPolicy {
    public static func canJoin(openEnrollment: Bool, isMember: Bool) -> Bool {
        openEnrollment && !isMember
    }

    public static func requiresFeeConfirmation(
        openEnrollment: Bool,
        membershipFee: Int,
        isMember: Bool
    ) -> Bool {
        openEnrollment && membershipFee > 0 && !isMember
    }

    public static func joinFeePrompt(groupName: String, membershipFee: Int) -> String {
        "Joining \(groupName) costs L$ \(membershipFee). Do you want to pay the enrollment fee and join?"
    }
}

/// VoiceOver labels for directory search rows (descriptive, never raw grid coordinates alone).
public enum GridSearchAccessibility {
    public static func placeLabel(_ place: GridSearchPlaceResult) -> String {
        let coords = place.directoryCoords
        let sim = place.simName.trimmingCharacters(in: .whitespacesAndNewlines)
        var parts = [place.name]
        if !sim.isEmpty {
            parts.append("in region \(sim)")
        }
        parts.append("rated \(coords.maturityLabel)")
        if place.area > 0 {
            parts.append("\(place.area) square meters")
        }
        return parts.joined(separator: ", ")
    }

    public static func personLabel(_ person: GridSearchPersonResult) -> String {
        var parts = [person.displayName]
        parts.append(person.isOnline ? "online" : "offline")
        if person.isFriend {
            parts.append("friend")
        }
        return parts.joined(separator: ", ")
    }

    public static func eventLabel(_ event: GridSearchEventResult) -> String {
        let coords = event.directoryCoords
        var parts = [event.name, event.category]
        if !event.dateText.isEmpty {
            parts.append(event.dateText)
        }
        if !event.simName.isEmpty {
            parts.append("at \(event.simName)")
        }
        parts.append("rated \(coords.maturityLabel)")
        if event.coverAmount > 0 {
            parts.append("cover L$ \(event.coverAmount)")
        }
        return parts.joined(separator: ", ")
    }

    public static func groupLabel(_ group: GridSearchGroupResult) -> String {
        var parts = [group.name, "\(group.memberCount) members"]
        if group.isMember {
            parts.append("already a member")
        } else if !group.openEnrollment {
            parts.append("invite only")
        } else if group.membershipFee > 0 {
            parts.append("open enrollment, fee L$ \(group.membershipFee)")
        } else {
            parts.append("open enrollment, free")
        }
        return parts.joined(separator: ", ")
    }
}

// MARK: - Directory Wire Codecs (ParcelInfo 54/55, EventInfo 179/180, JoinGroup 343/344)

/// Pure-Swift SL UDP message codecs matching `MapSearchTeleportPolicy` wire IDs
/// and `docs/MAP-SEARCH-TELEPORT-IOS.md` field layouts.
public enum DirectoryWireCodec {
    public static let parcelInfoRequestLow = MapSearchTeleportPolicy.parcelInfoRequestLow
    public static let parcelInfoReplyLow = MapSearchTeleportPolicy.parcelInfoReplyLow
    public static let eventInfoRequestLow = MapSearchTeleportPolicy.eventInfoRequestLow
    public static let eventInfoReplyLow = MapSearchTeleportPolicy.eventInfoReplyLow
    public static let joinGroupRequestLow = MapSearchTeleportPolicy.joinGroupRequestLow
    public static let joinGroupReplyLow = MapSearchTeleportPolicy.joinGroupReplyLow

    public struct JoinGroupReply: Equatable {
        public var agentId: UUID
        public var groupId: UUID
        public var success: Bool

        public init(agentId: UUID, groupId: UUID, success: Bool) {
            self.agentId = agentId
            self.groupId = groupId
            self.success = success
        }
    }

    /// Encodes `ParcelInfoRequest` (Low 54): AgentData(AgentID, SessionID) + Data(ParcelID).
    public static func encodeParcelInfoRequest(
        agentId: UUID,
        sessionId: UUID,
        parcelId: UUID
    ) -> Data {
        var data = Data(capacity: 48)
        appendUUID(agentId, to: &data)
        appendUUID(sessionId, to: &data)
        appendUUID(parcelId, to: &data)
        return data
    }

    /// Decodes `ParcelInfoReply` (Low 55) into a `GridSearchPlaceResult`.
    public static func decodeParcelInfoReply(_ body: Data) -> GridSearchPlaceResult? {
        var offset = 0
        guard readUUID(from: body, offset: &offset) != nil, // agentId
              let parcelId = readUUID(from: body, offset: &offset),
              readUUID(from: body, offset: &offset) != nil, // ownerId
              let name = readVariableString(from: body, offset: &offset, lengthBytes: 1),
              let desc = readVariableString(from: body, offset: &offset, lengthBytes: 1),
              let actualArea = readInt32LE(from: body, offset: &offset),
              readInt32LE(from: body, offset: &offset) != nil, // billableArea
              let flags = readUInt8(from: body, offset: &offset),
              let globalX = readFloat32LE(from: body, offset: &offset),
              let globalY = readFloat32LE(from: body, offset: &offset),
              let globalZ = readFloat32LE(from: body, offset: &offset),
              let simName = readVariableString(from: body, offset: &offset, lengthBytes: 1),
              readUUID(from: body, offset: &offset) != nil, // snapshotId
              let dwell = readFloat32LE(from: body, offset: &offset) else {
            return nil
        }
        return GridSearchPlaceResult(
            id: parcelId.uuidString,
            name: name,
            description: desc,
            simName: simName,
            globalX: Double(globalX),
            globalY: Double(globalY),
            globalZ: Double(globalZ),
            flags: Int64(flags),
            dwell: dwell,
            area: max(0, Int(actualArea))
        )
    }

    /// Encodes `EventInfoRequest` (Low 179): AgentData(AgentID, SessionID) + EventData(EventID u32).
    public static func encodeEventInfoRequest(
        agentId: UUID,
        sessionId: UUID,
        eventId: UInt32
    ) -> Data {
        var data = Data(capacity: 36)
        appendUUID(agentId, to: &data)
        appendUUID(sessionId, to: &data)
        appendUInt32LE(eventId, to: &data)
        return data
    }

    /// Decodes `EventInfoReply` (Low 180) into a `GridSearchEventResult`.
    public static func decodeEventInfoReply(_ body: Data) -> GridSearchEventResult? {
        var offset = 0
        guard readUUID(from: body, offset: &offset) != nil, // agentId
              let eventId = readUInt32LE(from: body, offset: &offset),
              readVariableString(from: body, offset: &offset, lengthBytes: 1) != nil, // creator
              let name = readVariableString(from: body, offset: &offset, lengthBytes: 1),
              let category = readVariableString(from: body, offset: &offset, lengthBytes: 1),
              let desc = readVariableString(from: body, offset: &offset, lengthBytes: 2),
              let dateText = readVariableString(from: body, offset: &offset, lengthBytes: 1),
              let dateUtc = readUInt32LE(from: body, offset: &offset),
              let duration = readUInt32LE(from: body, offset: &offset),
              let cover = readUInt32LE(from: body, offset: &offset),
              let amount = readUInt32LE(from: body, offset: &offset),
              let simName = readVariableString(from: body, offset: &offset, lengthBytes: 1),
              let globalX = readFloat64LE(from: body, offset: &offset),
              let globalY = readFloat64LE(from: body, offset: &offset),
              let globalZ = readFloat64LE(from: body, offset: &offset),
              let flags = readUInt32LE(from: body, offset: &offset) else {
            return nil
        }
        return GridSearchEventResult(
            id: eventId,
            name: name,
            category: category.isEmpty ? "General" : category,
            dateText: dateText,
            dateUtc: dateUtc,
            durationMinutes: Int(duration),
            coverAmount: cover > 0 ? Int(amount) : 0,
            description: desc,
            simName: simName,
            globalX: globalX,
            globalY: globalY,
            globalZ: globalZ,
            flags: Int64(flags)
        )
    }

    /// Encodes `JoinGroupRequest` (Low 343): AgentData(AgentID, SessionID) + GroupData(GroupID).
    public static func encodeJoinGroupRequest(
        agentId: UUID,
        sessionId: UUID,
        groupId: UUID
    ) -> Data {
        var data = Data(capacity: 48)
        appendUUID(agentId, to: &data)
        appendUUID(sessionId, to: &data)
        appendUUID(groupId, to: &data)
        return data
    }

    /// Decodes `JoinGroupReply` (Low 344): AgentData(AgentID) + GroupData(GroupID, Success bool).
    public static func decodeJoinGroupReply(_ body: Data) -> JoinGroupReply? {
        var offset = 0
        guard let agentId = readUUID(from: body, offset: &offset),
              let groupId = readUUID(from: body, offset: &offset),
              let successByte = readUInt8(from: body, offset: &offset) else {
            return nil
        }
        return JoinGroupReply(agentId: agentId, groupId: groupId, success: successByte != 0)
    }

    // MARK: Binary helpers

    private static func appendUUID(_ uuid: UUID, to data: inout Data) {
        withUnsafeBytes(of: uuid.uuid) { data.append(contentsOf: $0) }
    }

    private static func appendUInt32LE(_ value: UInt32, to data: inout Data) {
        var le = value.littleEndian
        withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
    }

    private static func readUUID(from data: Data, offset: inout Int) -> UUID? {
        guard offset + 16 <= data.count else { return nil }
        let bytes = Array(data[offset ..< (offset + 16)])
        offset += 16
        return UUID(uuid: (
            bytes[0], bytes[1], bytes[2], bytes[3],
            bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11],
            bytes[12], bytes[13], bytes[14], bytes[15]
        ))
    }

    private static func readUInt8(from data: Data, offset: inout Int) -> UInt8? {
        guard offset + 1 <= data.count else { return nil }
        let value = data[offset]
        offset += 1
        return value
    }

    private static func readUInt32LE(from data: Data, offset: inout Int) -> UInt32? {
        guard offset + 4 <= data.count else { return nil }
        let value = UInt32(data[offset])
            | (UInt32(data[offset + 1]) << 8)
            | (UInt32(data[offset + 2]) << 16)
            | (UInt32(data[offset + 3]) << 24)
        offset += 4
        return value
    }

    private static func readInt32LE(from data: Data, offset: inout Int) -> Int32? {
        guard let raw = readUInt32LE(from: data, offset: &offset) else { return nil }
        return Int32(bitPattern: raw)
    }

    private static func readFloat32LE(from data: Data, offset: inout Int) -> Float? {
        guard let raw = readUInt32LE(from: data, offset: &offset) else { return nil }
        return Float(bitPattern: raw)
    }

    private static func readFloat64LE(from data: Data, offset: inout Int) -> Double? {
        guard offset + 8 <= data.count else { return nil }
        var bits: UInt64 = 0
        for i in 0 ..< 8 {
            bits |= UInt64(data[offset + i]) << UInt64(i * 8)
        }
        offset += 8
        return Double(bitPattern: bits)
    }

    private static func readVariableString(from data: Data, offset: inout Int, lengthBytes: Int) -> String? {
        let count: Int
        if lengthBytes == 1 {
            guard let n = readUInt8(from: data, offset: &offset) else { return nil }
            count = Int(n)
        } else if lengthBytes == 2 {
            guard offset + 2 <= data.count else { return nil }
            count = Int(UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8))
            offset += 2
        } else {
            return nil
        }
        guard offset + count <= data.count else { return nil }
        let slice = data[offset ..< (offset + count)]
        offset += count
        let trimmed = slice.last == 0 ? slice.dropLast() : slice
        return String(data: Data(trimmed), encoding: .utf8) ?? ""
    }
}

// MARK: - Grid-Aware Destination Guide Catalog

/// Normalized maturity level for Destination Guide filtering and display.
public enum DestinationGuideMaturity: String, CaseIterable, Identifiable, Equatable, Hashable, Sendable {
    case general = "General"
    case moderate = "Moderate"
    case adult = "Adult"

    public var id: String { rawValue }

    /// Normalizes raw feed or grid-directory maturity values (`PG`, `G`, `General`,
    /// `M`, `Mature`, `Moderate`, `A`, `Adult`) into one of the three canonical labels.
    public static func normalize(_ raw: String?) -> DestinationGuideMaturity {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !trimmed.isEmpty else {
            return .general
        }
        switch trimmed {
        case "a", "adult", "r", "restricted":
            return .adult
        case "m", "moderate", "mature":
            return .moderate
        case "g", "pg", "general":
            return .general
        default:
            if trimmed.contains("adult") {
                return .adult
            }
            if trimmed.contains("moderate") || trimmed.contains("mature") {
                return .moderate
            }
            return .general
        }
    }
}

/// A destination entry surfaced in `MapTabView`'s Destination Guide.
public struct DestinationGuideItem: Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var category: String
    public var summary: String
    public var slurl: String
    public var maturity: String
    public var thumbnailURL: String?
    public var visitorCount: Int?
    public var regionName: String?
    public var gridKey: String?

    /// Alias for `visitorCount` used by traffic-oriented Destination Guide feeds.
    public var trafficCount: Int? {
        get { visitorCount }
        set { visitorCount = newValue }
    }

    public init(
        id: String,
        name: String,
        category: String,
        summary: String,
        slurl: String,
        maturity: String = DestinationGuideMaturity.general.rawValue,
        thumbnailURL: String? = nil,
        visitorCount: Int? = nil,
        regionName: String? = nil,
        gridKey: String? = nil
    ) {
        self.id = id
        self.name = name
        self.category = category
        self.summary = summary
        self.slurl = slurl
        self.maturity = DestinationGuideMaturity.normalize(maturity).rawValue

        let trimmedThumb = thumbnailURL?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.thumbnailURL = (trimmedThumb?.isEmpty == false) ? trimmedThumb : nil

        if let visitorCount, visitorCount >= 0 {
            self.visitorCount = visitorCount
        } else {
            self.visitorCount = nil
        }

        let trimmedRegion = regionName?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.regionName = (trimmedRegion?.isEmpty == false) ? trimmedRegion : nil

        let trimmedGrid = gridKey?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        self.gridKey = (trimmedGrid?.isEmpty == false) ? trimmedGrid : nil
    }

    public var maturityLevel: DestinationGuideMaturity {
        DestinationGuideMaturity.normalize(maturity)
    }

    var parsedDestination: SlurlDestination? {
        SlurlParser.parse(slurl)
    }

    public var resolvedRegionName: String? {
        if let regionName, !regionName.isEmpty {
            return regionName
        }
        return parsedDestination?.region
    }
}

/// Grid-aware destination catalog. Second Life destinations are strictly scoped
/// to Second Life grids (`agni` / `aditi`) and are never shown on OpenSim,
/// Local Region, or custom grids without an explicitly configured catalog.
public enum DestinationGuideCatalog {
    public static let allCategoriesKey = "All"
    public static let secondLifeGridKeys: Set<String> = ["agni", "aditi"]

    public static func normalizedGridKey(_ gridKey: String?) -> String {
        gridKey?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
    }

    public static func isSecondLifeGrid(_ gridKey: String?) -> Bool {
        let normalized = normalizedGridKey(gridKey)
        guard !normalized.isEmpty else { return false }
        return secondLifeGridKeys.contains(normalized)
    }

    public static func isSupported(
        gridKey: String?,
        customCatalog: [DestinationGuideItem] = []
    ) -> Bool {
        if !customCatalog.isEmpty {
            return true
        }
        return isSecondLifeGrid(gridKey)
    }

    public static func destinations(
        forGridKey gridKey: String?,
        customCatalog: [DestinationGuideItem] = []
    ) -> [DestinationGuideItem] {
        if !customCatalog.isEmpty {
            return customCatalog
        }
        return curatedFallbackDestinations(forGridKey: gridKey)
    }

    /// Returns the 6 curated Second Life fallback destinations strictly when `gridKey`
    /// is `agni` or `aditi`; returns an empty array for all other grids.
    public static func curatedFallbackDestinations(forGridKey gridKey: String?) -> [DestinationGuideItem] {
        let normalized = normalizedGridKey(gridKey)
        guard secondLifeGridKeys.contains(normalized) else {
            return []
        }
        return secondLifeCuratedDestinations.map { item in
            var tagged = item
            tagged.gridKey = normalized
            return tagged
        }
    }

    public static func categories(
        forGridKey gridKey: String?,
        customCatalog: [DestinationGuideItem] = []
    ) -> [String] {
        categories(for: destinations(forGridKey: gridKey, customCatalog: customCatalog))
    }

    public static func categories(for items: [DestinationGuideItem]) -> [String] {
        var seen: Set<String> = []
        var ordered: [String] = []
        for item in items where !item.category.isEmpty && seen.insert(item.category).inserted {
            ordered.append(item.category)
        }
        return ordered
    }

    /// Returns ordered, deduplicated category titles present in `items`.
    public static func categories(in items: [DestinationGuideItem]) -> [String] {
        categories(for: items)
    }

    /// Filters destinations locally by category, allowed maturity set, and search query
    /// without issuing any network requests.
    public static func filter(
        items: [DestinationGuideItem],
        category: String = allCategoriesKey,
        allowedMaturities: Set<DestinationGuideMaturity> = Set(DestinationGuideMaturity.allCases),
        searchQuery: String = ""
    ) -> [DestinationGuideItem] {
        let trimmedQuery = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return items.filter { item in
            if category != allCategoriesKey && item.category != category {
                return false
            }
            if !allowedMaturities.isEmpty && !allowedMaturities.contains(item.maturityLevel) {
                return false
            }
            if !trimmedQuery.isEmpty {
                let matchesName = item.name.lowercased().contains(trimmedQuery)
                let matchesSummary = item.summary.lowercased().contains(trimmedQuery)
                let matchesCategory = item.category.lowercased().contains(trimmedQuery)
                let matchesRegion = (item.resolvedRegionName ?? "").lowercased().contains(trimmedQuery)
                if !(matchesName || matchesSummary || matchesCategory || matchesRegion) {
                    return false
                }
            }
            return true
        }
    }

    /// Filters `items` by optional category (ignoring `"All"` or `nil`) and
    /// case-insensitive substring `query` matching `name`, `category`, `summary`, or region.
    public static func filter(
        _ items: [DestinationGuideItem],
        category: String? = nil,
        query: String = ""
    ) -> [DestinationGuideItem] {
        let activeCategory: String = {
            guard let category, !category.isEmpty else {
                return allCategoriesKey
            }
            return category
        }()
        return filter(items: items, category: activeCategory, searchQuery: query)
    }

    /// Offline fallback catalog for Second Life grids (`agni` and `aditi`).
    public static let secondLifeCuratedDestinations: [DestinationGuideItem] = [
        DestinationGuideItem(
            id: "sl-welcome-hub",
            name: "Second Life Welcome Hub",
            category: "Newcomer Friendly",
            summary: "Official arrival plaza with avatar help, orientation, and community portals.",
            slurl: "secondlife://Welcome%20Hub/128/128/25",
            maturity: "General",
            regionName: "Welcome Hub",
            gridKey: "agni"
        ),
        DestinationGuideItem(
            id: "sl-ahern",
            name: "Ahern Welcome Area",
            category: "Newcomer Friendly",
            summary: "Historic mainland hub connecting roads, sandboxes, and public meeting spaces.",
            slurl: "secondlife://Ahern/128/128/25",
            maturity: "General",
            regionName: "Ahern",
            gridKey: "agni"
        ),
        DestinationGuideItem(
            id: "sl-help-island",
            name: "Help Island Public",
            category: "Newcomer Friendly",
            summary: "Volunteer-staffed orientation region for movement, inventory, and building tips.",
            slurl: "secondlife://Help%20Island%20Public/128/128/25",
            maturity: "General",
            regionName: "Help Island Public",
            gridKey: "agni"
        ),
        DestinationGuideItem(
            id: "sl-builders-brewery",
            name: "Builders Brewery",
            category: "Learning & Sandboxes",
            summary: "Public building classes, scripting workshops, and open sandbox space.",
            slurl: "secondlife://Builders%20Brewery/128/128/25",
            maturity: "Moderate",
            regionName: "Builders Brewery",
            gridKey: "agni"
        ),
        DestinationGuideItem(
            id: "sl-morris",
            name: "Morris Sandbox",
            category: "Learning & Sandboxes",
            summary: "Classic mainland region adjacent to Ahern with open exploration.",
            slurl: "secondlife://Morris/128/128/25",
            maturity: "General",
            regionName: "Morris",
            gridKey: "agni"
        ),
        DestinationGuideItem(
            id: "sl-london-city",
            name: "London City",
            category: "Social & Music",
            summary: "Live DJs, social venues, shops, and sightseeing landmarks.",
            slurl: "secondlife://London%20City/128/128/25",
            maturity: "Moderate",
            regionName: "London City",
            gridKey: "agni"
        ),
    ]
}
