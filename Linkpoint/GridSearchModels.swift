// GridSearchModels.swift — Pure-Swift models, inspector teleport resolution,
// group join fee policy, and VoiceOver formatters for GridSearchView.
//
// Compiled in `LinkpointCore` and `Linkpoint.app`.

import Foundation

/// Directory search categories for `GridSearchView`.
public enum GridSearchTab: String, CaseIterable, Identifiable, Sendable {
    case places
    case people
    case events
    case groups
    case classifieds
    case landSales

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .places: return "Places"
        case .people: return "People"
        case .events: return "Events"
        case .groups: return "Groups"
        case .classifieds: return "Classifieds"
        case .landSales: return "Land Sales"
        }
    }

    public var sfSymbol: String {
        switch self {
        case .places: return "mappin.and.ellipse"
        case .people: return "person.2"
        case .events: return "calendar"
        case .groups: return "person.3"
        case .classifieds: return "megaphone"
        case .landSales: return "map"
        }
    }

    public var placeholder: String {
        switch self {
        case .places: return "Search places and parcels"
        case .people: return "Search residents"
        case .events: return "Search grid events"
        case .groups: return "Search groups"
        case .classifieds: return "Search classifieds"
        case .landSales: return "Filter land listings by name"
        }
    }

    /// True for directory tabs whose wire protocol supports maturity bitmasks.
    public var supportsMaturityFilter: Bool {
        self != .people
    }

    /// True for directory tabs that expose category, date, sort, or land bounds filters.
    public var supportsFilterSheet: Bool {
        switch self {
        case .places, .events, .classifieds, .landSales:
            return true
        case .people, .groups:
            return false
        }
    }

    /// Protocol page size used to step `QueryStart` forward and backward.
    public var pageSize: Int {
        GridSearchRequest.defaultPageSize
    }
}

/// Parcel category values for `DirPlacesQuery` (`ParcelCategory` in `linkpoint_base`).
public enum GridSearchParcelCategory: Int32, CaseIterable, Identifiable, Equatable, Hashable, Sendable {
    case any = -1
    case linden = 1
    case adult = 2
    case arts = 3
    case business = 4
    case educational = 5
    case gaming = 6
    case hangout = 7
    case newcomer = 8
    case park = 9
    case residential = 10
    case shopping = 11
    case stage = 12
    case other = 13

    public var id: Int32 { rawValue }

    public var title: String {
        switch self {
        case .any: return "Any Category"
        case .linden: return "Linden Location"
        case .adult: return "Adult"
        case .arts: return "Arts & Culture"
        case .business: return "Business"
        case .educational: return "Educational"
        case .gaming: return "Gaming"
        case .hangout: return "Hangout"
        case .newcomer: return "Newcomer Friendly"
        case .park: return "Parks & Nature"
        case .residential: return "Residential"
        case .shopping: return "Shopping"
        case .stage: return "Stage & Performance"
        case .other: return "Other"
        }
    }
}

/// Classified category values for `DirClassifiedQuery` (`ClassifiedCategory` in `linkpoint_base`).
public enum GridSearchClassifiedCategory: Int32, CaseIterable, Identifiable, Equatable, Hashable, Sendable {
    case any = 0
    case shopping = 1
    case landRental = 2
    case propertyRental = 3
    case specialAttraction = 4
    case newProducts = 5
    case employment = 6
    case wanted = 7
    case service = 8
    case personal = 9

    public var id: Int32 { rawValue }

    public var title: String {
        switch self {
        case .any: return "Any Category"
        case .shopping: return "Shopping"
        case .landRental: return "Land Rental"
        case .propertyRental: return "Property Rental"
        case .specialAttraction: return "Special Attraction"
        case .newProducts: return "New Products"
        case .employment: return "Employment"
        case .wanted: return "Wanted"
        case .service: return "Service"
        case .personal: return "Personal"
        }
    }
}

/// Event category values packed into `DirFindQuery` (`EventCategory` in `linkpoint_base`).
public enum GridSearchEventCategory: Int32, CaseIterable, Identifiable, Equatable, Hashable, Sendable {
    case all = 0
    case discussion = 18
    case sports = 19
    case liveMusic = 20
    case commercial = 22
    case nightlife = 23
    case games = 24
    case pageants = 25
    case education = 26
    case arts = 27
    case charity = 28
    case miscellaneous = 29

    public var id: Int32 { rawValue }

    public var title: String {
        switch self {
        case .all: return "All Categories"
        case .discussion: return "Discussion"
        case .sports: return "Sports"
        case .liveMusic: return "Live Music"
        case .commercial: return "Commercial"
        case .nightlife: return "Nightlife / Entertainment"
        case .games: return "Games / Contests"
        case .pageants: return "Pageants"
        case .education: return "Education"
        case .arts: return "Arts & Culture"
        case .charity: return "Charity / Support Groups"
        case .miscellaneous: return "Miscellaneous"
        }
    }
}

/// Event day offset values packed into `DirFindQuery` (`"u"`, `"0"`, `"1"`, etc.).
public enum GridSearchEventDayFilter: String, CaseIterable, Identifiable, Equatable, Hashable, Sendable {
    case upcoming = "u"
    case today = "0"
    case tomorrow = "1"
    case inTwoDays = "2"
    case inThreeDays = "3"
    case yesterday = "-1"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .upcoming: return "Upcoming & In Progress"
        case .today: return "Today"
        case .tomorrow: return "Tomorrow"
        case .inTwoDays: return "In 2 Days"
        case .inThreeDays: return "In 3 Days"
        case .yesterday: return "Yesterday"
        }
    }
}

/// Relative day stepping for the Events "By Date"
/// mode (Android 4cd2af93). The step controls are
/// actions, not states: they are labelled
/// "Previous day" / "Next day" (never
/// "Yesterday" / "Tomorrow", which would be wrong
/// once the offset is not -1/+1) and are never
/// shown selected. Only "Today" carries selection,
/// exactly when the offset is 0. Offsets clamp to
/// Android GridSearchFilter EVENT_DAY_OFFSET_MIN /
/// MAX (-365...365); stepping past either end is
/// disabled rather than wrapping. Host wiring (the
/// By Date row in the touch filter sheet, SLT date
/// readout) is owed; this policy is the shared
/// contract it will consume. UNVERIFIED-ON-APPLE.
public enum GridSearchEventDayStepPolicy {
    public static let minimumOffset = -365
    public static let maximumOffset = 365
    public static let previousDayTitle = "Previous day"
    public static let todayTitle = "Today"
    public static let nextDayTitle = "Next day"

    /// Android `stepEventDayOffset`: add and clamp.
    public static func steppedOffset(
        currentOffset: Int,
        deltaDays: Int
    ) -> Int {
        min(
            max(currentOffset + deltaDays, minimumOffset),
            maximumOffset
        )
    }

    public static func canStepPrevious(
        currentOffset: Int,
        canStepDays: Bool
    ) -> Bool {
        canStepDays && currentOffset > minimumOffset
    }

    public static func canStepNext(
        currentOffset: Int,
        canStepDays: Bool
    ) -> Bool {
        canStepDays && currentOffset < maximumOffset
    }

    /// Step actions are never selected; Today is
    /// selected exactly at offset 0.
    public static func isPreviousSelected(
        currentOffset: Int
    ) -> Bool {
        _ = currentOffset
        return false
    }

    public static func isNextSelected(
        currentOffset: Int
    ) -> Bool {
        _ = currentOffset
        return false
    }

    public static func isTodaySelected(
        currentOffset: Int
    ) -> Bool {
        currentOffset == 0
    }
}

/// Land sale `SearchType` values for `DirLandQuery` (`llqueryflags.h` `ST_*`).
public enum GridSearchLandType: Int32, CaseIterable, Identifiable, Equatable, Hashable, Sendable {
    case all = -1
    case mainland = 8
    case estate = 16
    case auction = 2

    public var id: Int32 { rawValue }

    public var title: String {
        switch self {
        case .all: return "All Types"
        case .mainland: return "Mainland"
        case .estate: return "Estate"
        case .auction: return "Auction"
        }
    }
}

/// Land sale sort keys for `DirLandQuery` (`DFQ_*_SORT`).
public enum GridSearchLandSortKey: String, CaseIterable, Identifiable, Equatable, Hashable, Sendable {
    case price
    case pricePerSquareMeter
    case area
    case name

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .price: return "Price"
        case .pricePerSquareMeter: return "Price per m²"
        case .area: return "Area"
        case .name: return "Name"
        }
    }

    public var dirFindFlag: Int32 {
        switch self {
        case .price: return GridSearchRequest.dirFindPriceSortFlag
        case .pricePerSquareMeter: return GridSearchRequest.dirFindPerMeterSortFlag
        case .area: return GridSearchRequest.dirFindAreaSortFlag
        case .name: return GridSearchRequest.dirFindNameSortFlag
        }
    }
}

/// Typed directory search request encoding maturity flags, per-tab filters,
/// sort order, land bounds, and `QueryStart` pagination.
public struct GridSearchRequest: Equatable, Sendable {
    /// Standard Second Life / OpenSim directory page size (replies carry up to `PAGE_SIZE + 1` hits).
    public static let defaultPageSize = 100

    // DirFindFlags bit values matching `linkpoint-base` `DirFindFlags` / `llqueryflags.h`.
    public static let dirFindGroupsFlag: Int32 = 16
    public static let dirFindDateEventsFlag: Int32 = 32
    public static let dirFindDwellSortFlag: Int32 = 1024
    public static let dirFindPgSimsOnlyFlag: Int32 = 2048
    public static let dirFindSortAscFlag: Int32 = 32_768
    public static let dirFindPriceSortFlag: Int32 = 65_536
    public static let dirFindPerMeterSortFlag: Int32 = 131_072
    public static let dirFindAreaSortFlag: Int32 = 262_144
    public static let dirFindNameSortFlag: Int32 = 524_288
    public static let dirFindLimitByPriceFlag: Int32 = 1_048_576
    public static let dirFindLimitByAreaFlag: Int32 = 2_097_152
    public static let dirFindIncludeGeneralFlag: Int32 = 16_777_216
    public static let dirFindIncludeModerateFlag: Int32 = 33_554_432
    public static let dirFindIncludeAdultFlag: Int32 = 67_108_864

    // ClassifiedQueryFlags bit values matching `llclassifiedflags.h` / `pack_classified_flags_request`.
    public static let classifiedFilterMatureFlag: Int32 = 2
    public static let classifiedIncludeGeneralFlag: Int32 = 4
    public static let classifiedIncludeModerateFlag: Int32 = 8
    public static let classifiedIncludeAdultFlag: Int32 = 64

    public var tab: GridSearchTab
    public var query: String
    public var maturities: Set<DestinationGuideMaturity>
    public var accountMaturity: MapAccountMaturity
    public var parcelCategory: GridSearchParcelCategory
    public var classifiedCategory: GridSearchClassifiedCategory
    public var eventCategory: GridSearchEventCategory
    public var eventDay: GridSearchEventDayFilter
    public var landType: GridSearchLandType
    public var landSortKey: GridSearchLandSortKey
    public var landSortAscending: Bool
    public var landMaxPrice: Int?
    public var landMinArea: Int?
    public var queryStart: Int

    public init(
        tab: GridSearchTab,
        query: String = "",
        maturities: Set<DestinationGuideMaturity> = Set(DestinationGuideMaturity.allCases),
        accountMaturity: MapAccountMaturity = .adult,
        parcelCategory: GridSearchParcelCategory = .any,
        classifiedCategory: GridSearchClassifiedCategory = .any,
        eventCategory: GridSearchEventCategory = .all,
        eventDay: GridSearchEventDayFilter = .upcoming,
        landType: GridSearchLandType = .all,
        landSortKey: GridSearchLandSortKey = .price,
        landSortAscending: Bool = true,
        landMaxPrice: Int? = nil,
        landMinArea: Int? = nil,
        queryStart: Int = 0
    ) {
        self.tab = tab
        self.query = query
        self.maturities = maturities
        self.accountMaturity = accountMaturity
        self.parcelCategory = parcelCategory
        self.classifiedCategory = classifiedCategory
        self.eventCategory = eventCategory
        self.eventDay = eventDay
        self.landType = landType
        self.landSortKey = landSortKey
        self.landSortAscending = landSortAscending
        if let landMaxPrice, landMaxPrice > 0 {
            self.landMaxPrice = landMaxPrice
        } else {
            self.landMaxPrice = nil
        }
        if let landMinArea, landMinArea > 0 {
            self.landMinArea = landMinArea
        } else {
            self.landMinArea = nil
        }
        self.queryStart = max(0, queryStart)
    }

    public static func isMaturityAllowed(
        _ maturity: DestinationGuideMaturity,
        for accountMaturity: MapAccountMaturity
    ) -> Bool {
        switch maturity {
        case .general:
            return true
        case .moderate:
            return accountMaturity >= .moderate
        case .adult:
            return accountMaturity >= .adult
        }
    }

    public static func allowedMaturities(
        for accountMaturity: MapAccountMaturity
    ) -> Set<DestinationGuideMaturity> {
        Set(DestinationGuideMaturity.allCases.filter { isMaturityAllowed($0, for: accountMaturity) })
    }

    /// Selected maturities clamped to the resident's `accountMaturity` limit.
    /// Always includes at least `.general` so a valid wire query is formed.
    public var effectiveMaturities: Set<DestinationGuideMaturity> {
        let clamped = maturities.intersection(Self.allowedMaturities(for: accountMaturity))
        return clamped.isEmpty ? [.general] : clamped
    }

    /// `DFQ_INC_PG` / `DFQ_INC_MATURE` / `DFQ_INC_ADULT` bitmask respecting `accountMaturity`.
    public var dirFindMaturityFlags: Int32 {
        let active = effectiveMaturities
        var flags: Int32 = 0
        if active.contains(.general) {
            flags |= Self.dirFindIncludeGeneralFlag
        }
        if active.contains(.moderate) {
            flags |= Self.dirFindIncludeModerateFlag
        }
        if active.contains(.adult) {
            flags |= Self.dirFindIncludeAdultFlag
        }
        if accountMaturity == .general {
            flags |= Self.dirFindPgSimsOnlyFlag
        }
        return flags
    }

    public var placesQueryFlags: Int32 {
        Self.dirFindDwellSortFlag | dirFindMaturityFlags
    }

    public var eventsQueryFlags: Int32 {
        Self.dirFindDateEventsFlag | dirFindMaturityFlags
    }

    public var groupsQueryFlags: Int32 {
        Self.dirFindGroupsFlag | dirFindMaturityFlags
    }

    /// Encodes `DirClassifiedQuery` flags matching Firestorm `pack_classified_flags_request`.
    public var classifiedsQueryFlags: Int32 {
        let active = effectiveMaturities
        let incPG = active.contains(.general)
        let incMature = active.contains(.moderate)
        let incAdult = active.contains(.adult)
        var flags: Int32 = 0
        if incPG {
            flags |= Self.classifiedIncludeGeneralFlag
        }
        if incMature {
            flags |= Self.classifiedIncludeModerateFlag
        }
        if incPG && !incMature {
            flags |= Self.classifiedFilterMatureFlag
        }
        if incAdult {
            flags |= Self.classifiedIncludeAdultFlag
        }
        return flags
    }

    /// Encodes `DirLandQuery` flags matching Firestorm `FSPanelSearchLand::find`.
    public var landQueryFlags: Int32 {
        var flags = dirFindMaturityFlags | landSortKey.dirFindFlag
        if landSortAscending {
            flags |= Self.dirFindSortAscFlag
        }
        if landMaxPrice != nil {
            flags |= Self.dirFindLimitByPriceFlag
        }
        if landMinArea != nil {
            flags |= Self.dirFindLimitByAreaFlag
        }
        return flags
    }

    /// Count of non-default filter-sheet options active for the current tab.
    public var activeFilterCount: Int {
        switch tab {
        case .places:
            return parcelCategory == .any ? 0 : 1
        case .classifieds:
            return classifiedCategory == .any ? 0 : 1
        case .events:
            var count = 0
            if eventCategory != .all { count += 1 }
            if eventDay != .upcoming { count += 1 }
            return count
        case .landSales:
            var count = 0
            if landType != .all { count += 1 }
            if landSortKey != .price || !landSortAscending { count += 1 }
            if landMaxPrice != nil { count += 1 }
            if landMinArea != nil { count += 1 }
            return count
        case .people, .groups:
            return 0
        }
    }

    /// 1-based page number derived from `queryStart` and the tab's protocol page size.
    public var pageNumber: Int {
        (max(0, queryStart) / max(1, tab.pageSize)) + 1
    }

    public func resettingPagination() -> GridSearchRequest {
        var copy = self
        copy.queryStart = 0
        return copy
    }

    public func nextPage(pageSize: Int = GridSearchRequest.defaultPageSize) -> GridSearchRequest {
        var copy = self
        copy.queryStart = max(0, queryStart) + max(1, pageSize)
        return copy
    }

    public func previousPage(pageSize: Int = GridSearchRequest.defaultPageSize) -> GridSearchRequest {
        var copy = self
        copy.queryStart = max(0, queryStart - max(1, pageSize))
        return copy
    }

    public func resettingFiltersForCurrentTab() -> GridSearchRequest {
        var copy = self
        switch tab {
        case .places:
            copy.parcelCategory = .any
        case .classifieds:
            copy.classifiedCategory = .any
        case .events:
            copy.eventCategory = .all
            copy.eventDay = .upcoming
        case .landSales:
            copy.landType = .all
            copy.landSortKey = .price
            copy.landSortAscending = true
            copy.landMaxPrice = nil
            copy.landMinArea = nil
        case .people, .groups:
            break
        }
        copy.queryStart = 0
        return copy
    }

    /// Toggles a maturity chip if permitted by `accountMaturity`, keeping at least
    /// one maturity active and resetting pagination to 0.
    public func togglingMaturity(_ maturity: DestinationGuideMaturity) -> GridSearchRequest {
        guard Self.isMaturityAllowed(maturity, for: accountMaturity) else {
            return self
        }
        var copy = self
        var next = effectiveMaturities
        if next.contains(maturity) {
            if next.count > 1 {
                next.remove(maturity)
            }
        } else {
            next.insert(maturity)
        }
        copy.maturities = next
        copy.queryStart = 0
        return copy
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
        self.insigniaId = CapabilityAssetSentinelPolicy.snapshotOrInsigniaId(insigniaId)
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

/// A classified ad directory result (`DirClassifiedReply` / `ClassifiedInfoReply`).
public struct GridSearchClassifiedResult: Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var description: String
    public var category: Int
    public var classifiedFlags: Int
    public var priceForListing: Int
    public var creationDate: Int64?
    public var expirationDate: Int64?
    public var simName: String
    public var parcelName: String
    public var parcelId: UUID?
    public var snapshotId: UUID?
    public var globalX: Double
    public var globalY: Double
    public var globalZ: Double

    public init(
        id: UUID,
        name: String,
        description: String = "",
        category: Int = 0,
        classifiedFlags: Int = 0,
        priceForListing: Int = 0,
        creationDate: Int64? = nil,
        expirationDate: Int64? = nil,
        simName: String = "",
        parcelName: String = "",
        parcelId: UUID? = nil,
        snapshotId: UUID? = nil,
        globalX: Double = 0,
        globalY: Double = 0,
        globalZ: Double = 25
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.category = category
        self.classifiedFlags = classifiedFlags
        self.priceForListing = max(0, priceForListing)
        self.creationDate = creationDate
        self.expirationDate = expirationDate
        self.simName = simName
        self.parcelName = parcelName
        self.parcelId = parcelId
        self.snapshotId = CapabilityAssetSentinelPolicy.snapshotOrInsigniaId(snapshotId)
        self.globalX = globalX
        self.globalY = globalY
        self.globalZ = globalZ
    }

    public var maturity: DestinationGuideMaturity {
        if (classifiedFlags & Int(GridSearchRequest.classifiedIncludeAdultFlag)) != 0 {
            return .adult
        }
        if (classifiedFlags & (Int(GridSearchRequest.classifiedFilterMatureFlag) | Int(GridSearchRequest.classifiedIncludeModerateFlag))) != 0 {
            return .moderate
        }
        return .general
    }

    public var categoryTitle: String {
        GridSearchClassifiedCategory(rawValue: Int32(category))?.title ?? "Classified"
    }

    public var directoryCoords: MapSearchTeleportPolicy.DirectoryCoords {
        let maturityBits: Int64
        switch maturity {
        case .adult: maturityBits = 0x02
        case .moderate: maturityBits = 0x01
        case .general: maturityBits = 0x00
        }
        return MapSearchTeleportPolicy.directoryCoords(
            globalX: globalX,
            globalY: globalY,
            globalZ: globalZ,
            flags: maturityBits
        )
    }

    public var inspectorTeleport: MapSearchTeleportPolicy.InspectorTeleport {
        MapSearchTeleportPolicy.inspectorTeleport(
            name: name,
            simName: simName,
            coords: directoryCoords
        )
    }

    /// True when this hit came from `DirClassifiedReply` and has not yet been
    /// hydrated via `ClassifiedInfoRequest`.
    public var needsDetailHydration: Bool {
        simName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || inspectorTeleport == .unavailable
    }

    public var rowSubtitle: String {
        var parts: [String] = []
        if priceForListing > 0 {
            parts.append("L$ \(priceForListing)")
        }
        let trimmedSim = simName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedSim.isEmpty {
            parts.append(trimmedSim)
        }
        parts.append(maturity.rawValue)
        return parts.joined(separator: " · ")
    }

    public func mergingDetails(_ details: GridSearchClassifiedResult) -> GridSearchClassifiedResult {
        let hasCoords = details.globalX > 0 || details.globalY > 0
        return GridSearchClassifiedResult(
            id: details.id,
            name: details.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? name : details.name,
            description: details.description.isEmpty ? description : details.description,
            category: details.category != 0 ? details.category : category,
            classifiedFlags: details.classifiedFlags != 0 ? details.classifiedFlags : classifiedFlags,
            priceForListing: details.priceForListing > 0 ? details.priceForListing : priceForListing,
            creationDate: details.creationDate ?? creationDate,
            expirationDate: details.expirationDate ?? expirationDate,
            simName: details.simName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? simName : details.simName,
            parcelName: details.parcelName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? parcelName : details.parcelName,
            parcelId: details.parcelId ?? parcelId,
            snapshotId: details.snapshotId ?? snapshotId,
            globalX: hasCoords ? details.globalX : globalX,
            globalY: hasCoords ? details.globalY : globalY,
            globalZ: hasCoords ? details.globalZ : globalZ
        )
    }
}

/// A land-for-sale directory result (`DirLandReply` / `ParcelInfoReply`).
public struct GridSearchLandSaleResult: Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var description: String
    public var simName: String
    public var salePrice: Int
    public var area: Int
    public var isAuction: Bool
    public var isForSale: Bool
    public var globalX: Double
    public var globalY: Double
    public var globalZ: Double
    public var flags: Int64
    public var dwell: Float

    public init(
        id: String,
        name: String,
        description: String = "",
        simName: String = "",
        salePrice: Int = 0,
        area: Int = 0,
        isAuction: Bool = false,
        isForSale: Bool = true,
        globalX: Double = 0,
        globalY: Double = 0,
        globalZ: Double = 25,
        flags: Int64 = 0,
        dwell: Float = 0
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.simName = simName
        self.salePrice = max(0, salePrice)
        self.area = max(0, area)
        self.isAuction = isAuction
        self.isForSale = isForSale
        self.globalX = globalX
        self.globalY = globalY
        self.globalZ = globalZ
        self.flags = flags
        self.dwell = dwell
    }

    public var pricePerSquareMeter: Double {
        guard area > 0 else { return 0 }
        return Double(salePrice) / Double(area)
    }

    public var formattedPricePerSquareMeter: String {
        guard area > 0 else { return "—" }
        return String(format: "L$ %.1f/m²", pricePerSquareMeter)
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

    public var needsDetailHydration: Bool {
        guard UUID(uuidString: id) != nil else { return false }
        return simName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || inspectorTeleport == .unavailable
    }

    public var rowSubtitle: String {
        var parts: [String] = []
        if isAuction {
            parts.append("Auction")
        } else {
            parts.append("L$ \(salePrice)")
        }
        if area > 0 {
            parts.append("\(area) m²")
            if !isAuction {
                parts.append(formattedPricePerSquareMeter)
            }
        }
        let trimmedSim = simName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedSim.isEmpty {
            parts.append(trimmedSim)
        }
        return parts.joined(separator: " · ")
    }

    /// Merges resolved `ParcelInfo` metadata onto this land sale hit.
    public func mergingPlaceDetails(_ details: GridSearchPlaceResult) -> GridSearchLandSaleResult {
        let hasCoords = details.globalX > 0 || details.globalY > 0
        return GridSearchLandSaleResult(
            id: details.id.isEmpty ? id : details.id,
            name: details.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? name : details.name,
            description: details.description.isEmpty ? description : details.description,
            simName: details.simName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? simName : details.simName,
            salePrice: salePrice,
            area: details.area > 0 ? details.area : area,
            isAuction: isAuction,
            isForSale: isForSale,
            globalX: hasCoords ? details.globalX : globalX,
            globalY: hasCoords ? details.globalY : globalY,
            globalZ: hasCoords ? details.globalZ : globalZ,
            flags: details.flags != 0 ? details.flags : flags,
            dwell: details.dwell > 0 ? details.dwell : dwell
        )
    }
}

/// Combined results container for a directory query.
public struct GridSearchResultsPage: Equatable {
    public var places: [GridSearchPlaceResult]
    public var people: [GridSearchPersonResult]
    public var events: [GridSearchEventResult]
    public var groups: [GridSearchGroupResult]
    public var classifieds: [GridSearchClassifiedResult]
    public var landSales: [GridSearchLandSaleResult]
    public var queryStart: Int
    public var hasMorePages: Bool
    public var statusNote: String?

    public init(
        places: [GridSearchPlaceResult] = [],
        people: [GridSearchPersonResult] = [],
        events: [GridSearchEventResult] = [],
        groups: [GridSearchGroupResult] = [],
        classifieds: [GridSearchClassifiedResult] = [],
        landSales: [GridSearchLandSaleResult] = [],
        queryStart: Int = 0,
        hasMorePages: Bool = false,
        statusNote: String? = nil
    ) {
        self.places = places
        self.people = people
        self.events = events
        self.groups = groups
        self.classifieds = classifieds
        self.landSales = landSales
        self.queryStart = max(0, queryStart)
        self.hasMorePages = hasMorePages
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
    case classified(GridSearchClassifiedResult)
    case landSale(GridSearchLandSaleResult)

    public var id: String {
        switch self {
        case .place(let p): return "place-\(p.id)"
        case .person(let p): return "person-\(p.id)"
        case .event(let e): return "event-\(e.id)"
        case .group(let g): return "group-\(g.id.uuidString)"
        case .classified(let c): return "classified-\(c.id.uuidString)"
        case .landSale(let l): return "land-\(l.id)"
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

    public static func classifiedLabel(_ classified: GridSearchClassifiedResult) -> String {
        var parts = [classified.name]
        if classified.priceForListing > 0 {
            parts.append("listing fee L$ \(classified.priceForListing)")
        }
        let sim = classified.simName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !sim.isEmpty {
            parts.append("in region \(sim)")
        }
        parts.append("rated \(classified.maturity.rawValue)")
        return parts.joined(separator: ", ")
    }

    public static func landSaleLabel(_ land: GridSearchLandSaleResult) -> String {
        var parts = [land.name]
        if land.isAuction {
            parts.append("auction")
        } else {
            parts.append("L$ \(land.salePrice)")
        }
        if land.area > 0 {
            parts.append("\(land.area) square meters")
        }
        let sim = land.simName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !sim.isEmpty {
            parts.append("in region \(sim)")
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
