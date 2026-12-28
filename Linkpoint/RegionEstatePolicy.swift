// RegionEstatePolicy.swift — Pure-Swift authority gating, confirmation rules,
// protocol payload builders, and Top Objects sorting/filtering for Region &
// Estate administration (`MoreScreen.regionEstate`, docked `region_estate`,
// and split cockpit `.regionEstate`).

import Foundation

/// Top-level tabs in the Region and Estate management workspace.
public enum RegionEstateTab: String, CaseIterable, Identifiable, Equatable, Sendable {
    case regionDebug
    case access
    case topObjects
    case estateCovenant

    public var id: String { rawValue }
}

/// Resolved authority role for the active resident in the current region.
public enum RegionEstateRole: String, Equatable, Sendable {
    case godlike
    case estateOwner
    case estateManager
    case resident
}

/// Actions gated by region and estate authority.
public enum RegionEstateAction: String, CaseIterable, Equatable, Sendable {
    case toggleDisableScripts
    case toggleDisableCollisions
    case toggleDisablePhysics
    case scheduleRestart
    case cancelRestart
    case sendEstateMessage
    case kickResident
    case kickAllResidents
    case manageEstateManagers
    case manageAllowedResidents
    case manageAllowedGroups
    case manageBannedResidents
    case queryTopObjects
    case returnTopObject
    case returnTopObjectsByOwner
    case refreshCovenant
    case rebakeNavMesh
}

/// Authority inputs sourced directly from `TeleportStore`'s existing region
/// authority fields (`currentRegionEstateOwnerId`, `isCurrentRegionEstateManager`,
/// `isCurrentSessionGodlike`) and `SessionLifecycleStore.selfId`.
public struct RegionEstateAuthorityContext: Equatable, Sendable {
    public let selfId: UUID?
    public let estateOwnerId: UUID?
    public let isEstateManager: Bool
    public let isGodlike: Bool

    public init(
        selfId: UUID?,
        estateOwnerId: UUID?,
        isEstateManager: Bool,
        isGodlike: Bool
    ) {
        self.selfId = selfId
        self.estateOwnerId = estateOwnerId
        self.isEstateManager = isEstateManager
        self.isGodlike = isGodlike
    }

    public var role: RegionEstateRole {
        if isGodlike {
            return .godlike
        }
        if let selfId, let estateOwnerId, selfId == estateOwnerId {
            return .estateOwner
        }
        if isEstateManager {
            return .estateManager
        }
        return .resident
    }

    public var canAdministerRegion: Bool {
        role != .resident
    }

    public var canManageEstateManagers: Bool {
        role == .godlike || role == .estateOwner
    }

    public func canPerform(_ action: RegionEstateAction) -> Bool {
        switch action {
        case .refreshCovenant:
            return true
        case .manageEstateManagers:
            return canManageEstateManagers
        case .toggleDisableScripts,
             .toggleDisableCollisions,
             .toggleDisablePhysics,
             .scheduleRestart,
             .cancelRestart,
             .sendEstateMessage,
             .kickResident,
             .kickAllResidents,
             .manageAllowedResidents,
             .manageAllowedGroups,
             .manageBannedResidents,
             .queryTopObjects,
             .returnTopObject,
             .returnTopObjectsByOwner,
             .rebakeNavMesh:
            return canAdministerRegion
        }
    }
}

/// Region simulator debug flags matching Second Life `llregionflags.h`.
public struct RegionDebugFlags: Equatable, Sendable {
    private static let skipScriptsBit: UInt64 = 1 << 11
    private static let skipCollisionsBit: UInt64 = 1 << 12
    private static let skipPhysicsBit: UInt64 = 1 << 14

    public var disableScripts: Bool
    public var disableCollisions: Bool
    public var disablePhysics: Bool

    public init(
        disableScripts: Bool = false,
        disableCollisions: Bool = false,
        disablePhysics: Bool = false
    ) {
        self.disableScripts = disableScripts
        self.disableCollisions = disableCollisions
        self.disablePhysics = disablePhysics
    }

    public init(rawRegionFlags: UInt64) {
        disableScripts = (rawRegionFlags & Self.skipScriptsBit) != 0
        disableCollisions = (rawRegionFlags & Self.skipCollisionsBit) != 0
        disablePhysics = (rawRegionFlags & Self.skipPhysicsBit) != 0
    }
}

/// Snapshot of live `RegionInfo` metadata for the Region & Estate screen.
public struct RegionEstateInfoSnapshot: Equatable, Sendable {
    public var regionName: String
    public var estateName: String
    public var estateId: UInt32
    public var simAccess: Int
    public var maxAgents: Int
    public var billableFactor: Float
    public var objectBonusFactor: Float
    public var waterHeight: Float
    public var debugFlags: RegionDebugFlags
    public var restartPending: Bool
    public var restartDelaySeconds: Int?

    public init(
        regionName: String,
        estateName: String = "",
        estateId: UInt32 = 0,
        simAccess: Int = 0,
        maxAgents: Int = 0,
        billableFactor: Float = 1.0,
        objectBonusFactor: Float = 1.0,
        waterHeight: Float = 20.0,
        debugFlags: RegionDebugFlags = RegionDebugFlags(),
        restartPending: Bool = false,
        restartDelaySeconds: Int? = nil
    ) {
        self.regionName = regionName
        self.estateName = estateName
        self.estateId = estateId
        self.simAccess = simAccess
        self.maxAgents = maxAgents
        self.billableFactor = billableFactor
        self.objectBonusFactor = objectBonusFactor
        self.waterHeight = waterHeight
        self.debugFlags = debugFlags
        self.restartPending = restartPending
        self.restartDelaySeconds = restartDelaySeconds
    }
}

/// Estate access list categories managed via `EstateOwnerMessage` (`estateaccessdelta`).
public enum EstateAccessListKind: String, CaseIterable, Identifiable, Equatable, Sendable {
    case estateManagers
    case allowedResidents
    case allowedGroups
    case bannedResidents

    public var id: String { rawValue }

    /// Second Life `ESTATE_ACCESS_*` bitmask for adding an entry.
    public var addOperationFlag: UInt32 {
        switch self {
        case .allowedResidents: return 4
        case .allowedGroups: return 16
        case .bannedResidents: return 64
        case .estateManagers: return 256
        }
    }

    /// Second Life `ESTATE_ACCESS_*` bitmask for removing an entry.
    public var removeOperationFlag: UInt32 {
        switch self {
        case .allowedResidents: return 8
        case .allowedGroups: return 32
        case .bannedResidents: return 128
        case .estateManagers: return 512
        }
    }

    public var requiredAction: RegionEstateAction {
        switch self {
        case .estateManagers: return .manageEstateManagers
        case .allowedResidents: return .manageAllowedResidents
        case .allowedGroups: return .manageAllowedGroups
        case .bannedResidents: return .manageBannedResidents
        }
    }
}

/// One resident or group entry in an estate access list.
public struct EstateAccessEntry: Identifiable, Equatable, Hashable, Sendable {
    public let id: UUID
    public let displayName: String

    public init(id: UUID, displayName: String) {
        self.id = id
        self.displayName = displayName
    }
}

/// Combined estate access lists for the active region's estate.
public struct EstateAccessListsSnapshot: Equatable, Sendable {
    public var managers: [EstateAccessEntry]
    public var allowedResidents: [EstateAccessEntry]
    public var allowedGroups: [EstateAccessEntry]
    public var bannedResidents: [EstateAccessEntry]

    public init(
        managers: [EstateAccessEntry] = [],
        allowedResidents: [EstateAccessEntry] = [],
        allowedGroups: [EstateAccessEntry] = [],
        bannedResidents: [EstateAccessEntry] = []
    ) {
        self.managers = managers
        self.allowedResidents = allowedResidents
        self.allowedGroups = allowedGroups
        self.bannedResidents = bannedResidents
    }

    public func entries(for kind: EstateAccessListKind) -> [EstateAccessEntry] {
        switch kind {
        case .estateManagers: return managers
        case .allowedResidents: return allowedResidents
        case .allowedGroups: return allowedGroups
        case .bannedResidents: return bannedResidents
        }
    }

    public mutating func apply(
        entry: EstateAccessEntry,
        to kind: EstateAccessListKind,
        add: Bool
    ) {
        var list = entries(for: kind)
        if add {
            if !list.contains(where: { $0.id == entry.id }) {
                list.append(entry)
                list.sort {
                    $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending
                }
            }
        } else {
            list.removeAll { $0.id == entry.id }
        }
        switch kind {
        case .estateManagers: managers = list
        case .allowedResidents: allowedResidents = list
        case .allowedGroups: allowedGroups = list
        case .bannedResidents: bannedResidents = list
        }
    }
}

/// Top Objects diagnostic report kind (`LandStatRequest` `ReportType`).
public enum TopObjectsKind: UInt32, CaseIterable, Identifiable, Equatable, Sendable {
    case topColliders = 1
    case topScripts = 2

    public var id: UInt32 { rawValue }
}

/// One ranked object returned by `LandStatReply` (Low 422).
public struct TopObjectEntry: Identifiable, Equatable, Hashable, Sendable {
    public let taskId: UUID
    public let localId: UInt32
    public let name: String
    public let ownerName: String
    public let ownerId: UUID?
    public let score: Double
    public let locationX: Float
    public let locationY: Float
    public let locationZ: Float
    public let scriptMemoryKb: Double?
    public let publicUrlCount: Int?

    public var id: UUID { taskId }

    public init(
        taskId: UUID,
        localId: UInt32 = 0,
        name: String,
        ownerName: String,
        ownerId: UUID? = nil,
        score: Double,
        locationX: Float,
        locationY: Float,
        locationZ: Float,
        scriptMemoryKb: Double? = nil,
        publicUrlCount: Int? = nil
    ) {
        self.taskId = taskId
        self.localId = localId
        self.name = name
        self.ownerName = ownerName
        self.ownerId = ownerId
        self.score = score
        self.locationX = locationX
        self.locationY = locationY
        self.locationZ = locationZ
        self.scriptMemoryKb = scriptMemoryKb
        self.publicUrlCount = publicUrlCount
    }
}

/// Sort order for Top Scripts / Top Colliders results.
public enum TopObjectsSortOrder: String, CaseIterable, Identifiable, Equatable, Sendable {
    case scoreDescending
    case nameAscending
    case ownerAscending

    public var id: String { rawValue }
}

/// Destructive Region & Estate actions that require explicit confirmation
/// before sending any simulator packet.
public enum RegionEstateDestructiveAction: Equatable, Identifiable, Sendable {
    case disableScripts
    case disablePhysics
    case scheduleRestart(delaySeconds: Int)
    case kickResident(id: UUID, name: String)
    case kickAllResidents
    case returnSelectedObject(entry: TopObjectEntry)
    case returnAllByOwner(ownerName: String, ownerId: UUID?, taskIds: [UUID])
    case rebakeNavMesh

    public var id: String {
        switch self {
        case .disableScripts:
            return "disable_scripts"
        case .disablePhysics:
            return "disable_physics"
        case .scheduleRestart(let delay):
            return "schedule_restart_\(delay)"
        case .kickResident(let id, _):
            return "kick_resident_\(id.uuidString)"
        case .kickAllResidents:
            return "kick_all"
        case .returnSelectedObject(let entry):
            return "return_object_\(entry.taskId.uuidString)"
        case .returnAllByOwner(let ownerName, _, _):
            return "return_owner_\(ownerName)"
        case .rebakeNavMesh:
            return "rebake_navmesh"
        }
    }
}

/// Gateway outcomes for Region & Estate operations.
public enum RegionEstateGatewayOutcome: Equatable, Sendable {
    case sent
    case notAuthorized
    case unsupported(String)
    case failed(String)
}

/// Gateway outcome for `RequestRegionInfo` (`RegionInfo` Low 142).
public enum RegionEstateInfoGatewayOutcome: Equatable, Sendable {
    case loaded(RegionEstateInfoSnapshot)
    case unsupported(String)
    case failed(String)
}

/// Gateway outcome for `LandStatRequest` / `LandStatReply` (Low 421/422).
public enum TopObjectsGatewayOutcome: Equatable, Sendable {
    case loaded([TopObjectEntry])
    case notAuthorized
    case unsupported(String)
    case failed(String)
}

/// Pure policy helpers for confirmation gating, `EstateOwnerMessage` parameter
/// formatting, and Top Objects filtering/sorting.
public enum RegionEstatePolicy {
    public static let restartDelayPresetsSeconds: [Int] = [120, 300, 900]

    public static func requiresConfirmation(
        for action: RegionEstateAction,
        enabling: Bool = true
    ) -> Bool {
        switch action {
        case .toggleDisableScripts, .toggleDisablePhysics:
            return enabling
        case .scheduleRestart,
             .kickResident,
             .kickAllResidents,
             .returnTopObject,
             .returnTopObjectsByOwner,
             .rebakeNavMesh:
            return true
        case .toggleDisableCollisions,
             .cancelRestart,
             .sendEstateMessage,
             .manageEstateManagers,
             .manageAllowedResidents,
             .manageAllowedGroups,
             .manageBannedResidents,
             .queryTopObjects,
             .refreshCovenant:
            return false
        }
    }

    public static func debugFlagsParams(flags: RegionDebugFlags) -> [String] {
        [
            flags.disableScripts ? "1" : "0",
            flags.disableCollisions ? "1" : "0",
            flags.disablePhysics ? "1" : "0",
        ]
    }

    public static func restartParams(delaySeconds: Int) -> [String] {
        let clamped = max(15, min(delaySeconds, 7200))
        return ["restart", String(clamped)]
    }

    public static func cancelRestartParams() -> [String] {
        ["restart", "-1"]
    }

    public static func estateMessageParams(senderName: String, message: String) -> [String] {
        [senderName, message.trimmingCharacters(in: .whitespacesAndNewlines)]
    }

    public static func accessDeltaParams(
        agentId: UUID,
        kind: EstateAccessListKind,
        add: Bool,
        targetId: UUID
    ) -> [String] {
        let opFlag = add ? kind.addOperationFlag : kind.removeOperationFlag
        return [
            agentId.uuidString.lowercased(),
            String(opFlag),
            targetId.uuidString.lowercased(),
        ]
    }

    public static func filterAndSortTopObjects(
        _ entries: [TopObjectEntry],
        query: String,
        sortOrder: TopObjectsSortOrder
    ) -> [TopObjectEntry] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered: [TopObjectEntry]
        if needle.isEmpty {
            filtered = entries
        } else {
            filtered = entries.filter { entry in
                entry.name.localizedCaseInsensitiveContains(needle)
                    || entry.ownerName.localizedCaseInsensitiveContains(needle)
            }
        }
        return filtered.sorted { lhs, rhs in
            switch sortOrder {
            case .scoreDescending:
                if lhs.score != rhs.score {
                    return lhs.score > rhs.score
                }
                let nameOrder = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
                if nameOrder != .orderedSame {
                    return nameOrder == .orderedAscending
                }
                return lhs.taskId.uuidString < rhs.taskId.uuidString
            case .nameAscending:
                let nameOrder = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
                if nameOrder != .orderedSame {
                    return nameOrder == .orderedAscending
                }
                return lhs.score > rhs.score
            case .ownerAscending:
                let ownerOrder = lhs.ownerName.localizedCaseInsensitiveCompare(rhs.ownerName)
                if ownerOrder != .orderedSame {
                    return ownerOrder == .orderedAscending
                }
                return lhs.score > rhs.score
            }
        }
    }

    public static func formattedLocation(for entry: TopObjectEntry) -> String {
        "(\(Int(entry.locationX.rounded())), \(Int(entry.locationY.rounded())), \(Int(entry.locationZ.rounded())))"
    }

    public static func formattedScore(for entry: TopObjectEntry, kind: TopObjectsKind) -> String {
        switch kind {
        case .topScripts:
            return String(format: "%.3f ms", entry.score)
        case .topColliders:
            return String(format: "%.2f", entry.score)
        }
    }
}
