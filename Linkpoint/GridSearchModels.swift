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
}

/// A group directory result (`GroupProfile` / `DirGroupsReply`).
public struct GridSearchGroupResult: Equatable, Identifiable {
    public var id: UUID
    public var name: String
    public var charter: String
    public var memberCount: Int
    public var openEnrollment: Bool
    public var membershipFee: Int
    public var isMember: Bool

    public init(
        id: UUID,
        name: String,
        charter: String = "",
        memberCount: Int = 0,
        openEnrollment: Bool = true,
        membershipFee: Int = 0,
        isMember: Bool = false
    ) {
        self.id = id
        self.name = name
        self.charter = charter
        self.memberCount = max(0, memberCount)
        self.openEnrollment = openEnrollment
        self.membershipFee = max(0, membershipFee)
        self.isMember = isMember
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
