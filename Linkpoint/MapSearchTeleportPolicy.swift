// Mirror cycle 433 (iOS, STAGED behind s896): pure policy mirror of
// Android PR74 d7d60550 "Interactive grid-aware world map, search
// inspector teleports, and safe slash teleports". Touch/single-window
// iOS translation: viewport/tap math is in points (caller converts),
// no macOS window/menu assumptions. No live wiring yet: base session
// owns MapBlock/ParcelInfo/EventInfo/JoinGroup codecs (U-67).
// UNVERIFIED-ON-APPLE (no Xcode).
import Foundation

/// Typed Second Life / OpenSimulator `SimAccess` rating
/// (Android 06d02979 RegionRatingKind); `label` is the
/// English debug/fallback, localized via
/// RegionRatingLabels.
public enum RegionRatingKind: Equatable {
    case general
    case moderate
    case adult
    case offline
    case water
    case unknown

    public var label: String {
        switch self {
        case .general: return "General"
        case .moderate: return "Moderate"
        case .adult: return "Adult"
        case .offline: return "Offline"
        case .water: return "Water"
        case .unknown: return "Unknown"
        }
    }
}

public enum MapSearchTeleportPolicy {
    // Wire IDs (Low): ParcelInfo 54/55, EventInfo 179/180,
    // JoinGroup 343/344, MapBlockRequest 407 (reply pre-existing).
    public static let parcelInfoRequestLow = 54
    public static let parcelInfoReplyLow = 55
    public static let eventInfoRequestLow = 179
    public static let eventInfoReplyLow = 180
    public static let joinGroupRequestLow = 343
    public static let joinGroupReplyLow = 344
    public static let mapBlockRequestLow = 407
    public static let mapItemRequestLow = 410
    public static let mapItemReplyLow = 411

    // Firestorm / SL MapItemRequest ItemType values (llworldmapmessage.cpp).
    public static let mapItemTypeTelehub = 1
    public static let mapItemTypePgEvent = 2
    public static let mapItemTypeMatureEvent = 3
    public static let mapItemTypeAgentLocations = 6
    public static let mapItemTypeLandForSale = 7
    public static let mapItemTypeAdultEvent = 9
    public static let mapItemTypeLandForSaleAdult = 10

    // MapItem overlay cache TTLs, throttling, region cap, and tap hit radius.
    public static let mapItemPeopleTTLSeconds: TimeInterval = 60
    public static let mapItemMetadataTTLSeconds: TimeInterval = 180
    public static let mapItemRequestThrottleSeconds: TimeInterval = 5
    public static let mapItemMaxRegionsPerViewportSync = 16
    public static let mapItemDefaultHitRadiusPoints: Float = 22

    // Session waits: inspector/join/profile await 8s, timeout = nil/false.
    public static let inspectorTimeoutSeconds: Double = 8
    // MapBlockRequest suppresses empty-reply completion for 3s and is
    // not sent while a MapName lookup is pending or disconnected.
    public static let mapBlockActiveSeconds: Double = 3
    public static let mapBlockDebounceMs = 200

    // SimAccess: 13 PG, 21 Mature, 42 Adult, 254 Down, 255 Water.
    public static func ratingKind(
        access: Int?
    ) -> RegionRatingKind {
        switch access {
        case 13: return .general
        case 21: return .moderate
        case 42: return .adult
        case 254: return .offline
        case 255: return .water
        default: return .unknown
        }
    }

    /// English label for `ratingKind`; debug/fallback and
    /// existing tests. Display surfaces localize through
    /// RegionRatingLabels.
    public static func ratingName(access: Int?) -> String {
        ratingKind(access: access).label
    }

    public struct MapBlock: Equatable {
        public var x: Int; public var y: Int; public var name: String
        public var access: Int; public var waterHeight: Int; public var agents: Int
        /// RegionFlags bitmask (Android b87bd57a);
        /// zero until the base gateway populates it
        /// from MapBlockReply.
        public var regionFlags: UInt64
        /// MapBlockReply map-tile texture id
        /// (Android MapBlockInfo.mapImageId); nil
        /// until the base gateway populates it.
        /// Masked at init (mirror cycle 1009,
        /// Android 2b0c3d87): a BoM sentinel names
        /// no map tile and masks like the null
        /// UUID, blank/invisible stay real. A `let`
        /// so no later assignment can reintroduce
        /// a sentinel the gateway already masked.
        public let mapImageId: UUID?
        public init(x: Int, y: Int, name: String, access: Int, waterHeight: Int, agents: Int, regionFlags: UInt64 = 0, mapImageId: UUID? = nil) {
            self.x = x; self.y = y; self.name = name
            self.access = access; self.waterHeight = waterHeight; self.agents = agents
            self.regionFlags = regionFlags
            self.mapImageId = CapabilityAssetSentinelPolicy
                .mapOrDialogImageId(mapImageId)
        }
    }

    public static func isBlockOnline(_ block: MapBlock?) -> Bool {
        guard let block = block else { return false }
        return !block.name.trimmingCharacters(in: .whitespaces).isEmpty
            && block.access != 254 && block.access != 255
    }

    public static func regionHandle(gridX: Int, gridY: Int) -> UInt64 {
        let hi = UInt64(bitPattern: Int64(gridX) * 256) << 32
        let lo = UInt64(bitPattern: Int64(gridY) * 256) & 0xFFFF_FFFF
        return hi | lo
    }

    public static func globalToRegionHandle(globalX: Double, globalY: Double) -> UInt64 {
        let gx = max(0, Int(floor(globalX / 256.0)))
        let gy = max(0, Int(floor(globalY / 256.0)))
        return regionHandle(gridX: gx, gridY: gy)
    }

    public static func globalToLocal(_ globalCoord: Double) -> Float {
        let m = ((globalCoord.truncatingRemainder(dividingBy: 256.0)) + 256.0)
            .truncatingRemainder(dividingBy: 256.0)
        return min(254, max(1, Float(m)))
    }

    // Grid-aware tile URL from login map-server-url. Nil for missing/
    // invalid base or negative coords: NEVER fall back to Second Life.
    public static func tileURL(
        x: Int,
        y: Int,
        mapServerURL: String?,
        zoomLevel: Int = 1,
        policy: EndpointSecurityPolicy = .publicOnly
    ) -> String? {
        if x < 0 || y < 0 { return nil }
        guard let base = sanitizeMapServerBase(mapServerURL, policy: policy) else { return nil }
        let z = min(8, max(1, zoomLevel))
        let step = 1 << (z - 1)
        let alignedX = (x / step) * step
        let alignedY = (y / step) * step
        return base + "/map-" + String(z) + "-" + String(alignedX)
            + "-" + String(alignedY) + "-objects.jpg"
    }

    public static func sanitizeMapServerBase(
        _ raw: String?,
        policy: EndpointSecurityPolicy = .publicOnly
    ) -> String? {
        guard var trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        while trimmed.hasSuffix("/") { trimmed.removeLast() }
        if trimmed.isEmpty { return nil }
        guard (try? policy.validateUrl(trimmed)) != nil else { return nil }
        return trimmed
    }

    // Login: map-server-url may be String or list (first element);
    // sanitized, trailing slash stripped, empty -> nil.
    public static func loginMapServerURL(
        _ value: Any?,
        policy: EndpointSecurityPolicy = .publicOnly
    ) -> String? {
        let raw: String
        if let s = value as? String { raw = s } else if let list = value as? [Any] { raw = list.first.map { String(describing: $0) } ?? "" } else if let v = value { raw = String(describing: v) } else { raw = "" }
        return sanitizeMapServerBase(raw, policy: policy)
    }

    // Directory derived coordinates (Parcel f32 / Event f64 globals).
    public struct DirectoryCoords: Equatable {
        public var gridX: Int; public var gridY: Int
        public var localX: Float; public var localY: Float; public var localZ: Float
        public var regionHandle: UInt64; public var maturityLabel: String
        /// True when directory data carried a real position (nonzero
        /// region handle); zero coords mean "no position known".
        public var hasPosition: Bool { regionHandle != 0 }
    }

    public static func directoryCoords(globalX: Double, globalY: Double,
                                       globalZ: Double, flags: Int64) -> DirectoryCoords {
        // Android truncates toward zero for grid (not floor), clamps >=0.
        let gx = max(0, Int(globalX / 256.0))
        let gy = max(0, Int(globalY / 256.0))
        let handle: UInt64 = (globalX > 0 || globalY > 0)
            ? regionHandle(gridX: gx, gridY: gy) : 0
        let maturity = (flags & 0x02) != 0 ? "Adult"
            : ((flags & 0x01) != 0 ? "Moderate" : "General")
        return DirectoryCoords(gridX: gx, gridY: gy,
                               localX: globalToLocal(globalX), localY: globalToLocal(globalY),
                               localZ: min(4096, max(0, Float(globalZ))),
                               regionHandle: handle, maturityLabel: maturity)
    }

    // Inspector teleport: handle first, sim-name fallback, else none.
    // Label: "<name|simName> (<x>, <y>, <z>)" truncated ints.
    public enum InspectorTeleport: Equatable {
        case byHandle(handle: UInt64, x: Float, y: Float, z: Float, label: String)
        case bySimName(name: String, x: Float, y: Float, z: Float)
        case unavailable
    }

    public static func inspectorTeleport(name: String, simName: String,
                                         coords: DirectoryCoords) -> InspectorTeleport {
        let shown = name.trimmingCharacters(in: .whitespaces).isEmpty ? simName : name
        let label = shown + " (" + String(Int(coords.localX)) + ", "
            + String(Int(coords.localY)) + ", " + String(Int(coords.localZ)) + ")"
        if coords.regionHandle != 0 {
            return .byHandle(handle: coords.regionHandle, x: coords.localX,
                             y: coords.localY, z: coords.localZ, label: label)
        }
        if !simName.trimmingCharacters(in: .whitespaces).isEmpty {
            return .bySimName(name: simName, x: coords.localX, y: coords.localY, z: coords.localZ)
        }
        return .unavailable
    }

    public static func inspectorFailureMessage(name: String, reason: String?) -> String {
        if let reason = reason, !reason.isEmpty { return reason }
        return "Could not teleport to " + name
    }

    // Safe slash teleport messages (cancellation rethrown by caller).
    public static func slashTeleportFailure(regionName: String, reason: String?) -> String {
        let r = (reason?.trimmingCharacters(in: .whitespaces).isEmpty == false)
            ? reason! : "Region lookup failed"
        return "Teleport to \"" + regionName + "\" failed: " + r
    }

    // MapBlockReply merge: store blocks with x>0||y>0 keyed (x,y);
    // complete a name-lookup waiter only on match, canonical sentinel
    // (0,0,blank), no target, or empty reply after active window.
    public static func shouldCompleteMapLookup(hasTarget: Bool, matched: Bool,
                                               sentinel: Bool, empty: Bool,
                                               activeWindowExpired: Bool) -> Bool {
        return !hasTarget || matched || sentinel || (empty && activeWindowExpired)
    }

    public static func shouldStoreMapBlock(x: Int, y: Int) -> Bool { x > 0 || y > 0 }

    // Seed current region: access default 13, water default 20 clamp
    // 0...255, agents = nearby+1 clamp <=255, skip if same name exists.
    public static func seedBlock(gridX: Int, gridY: Int, name: String?,
                                 access: Int?, waterHeight: Float?,
                                 nearbyCount: Int, existingName: String?) -> MapBlock? {
        guard let name = name, !name.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        if existingName == name { return nil }
        return MapBlock(x: gridX, y: gridY, name: name, access: access ?? 13,
                        waterHeight: min(255, max(0, Int(waterHeight ?? 20))),
                        agents: min(255, nearbyCount + 1))
    }

    // Procedural terrain tile spec (renderer wiring is catch-up):
    // size 16...512, north row 0, bands vs waterHeight, PNG RGB24.
    public static func terrainBandColor(height: Float, waterHeight: Float) -> UInt32 {
        if height < waterHeight - 2 { return 0xFF19_354F }
        if height < waterHeight { return 0xFF21_4A6B }
        if height < waterHeight + 1.5 { return 0xFF8C_8668 }
        if height < waterHeight + 10 { return 0xFF3A_5A46 }
        if height < waterHeight + 25 { return 0xFF4B_6451 }
        return 0xFF6B_7375
    }

    public static let waterColor: UInt32 = 0xFF1B_3A5C
    public static let footprintColor: UInt32 = 0xFF80_E8B8

    /// Plans throttled, region-capped outbound `MapItemRequest` packets for online
    /// regions inside `visibleBounds`, ordered closest to `viewportCenter` first.
    public static func planMapItemRequests(
        visibleBounds: GridBounds,
        blocks: [String: MapBlock],
        currentGrid: (x: Int, y: Int)?,
        enabledCategories: Set<MapItemOverlayCategory>,
        accountMaturity: MapAccountMaturity,
        viewportCenter: (x: Float, y: Float),
        cache: MapItemOverlayCache,
        maxRegions: Int = mapItemMaxRegionsPerViewportSync,
        at date: Date? = nil
    ) -> [(regionHandle: UInt64, category: MapItemOverlayCategory, wireItemType: Int)] {
        let allowedCategories = MapItemOverlayCategory.allCases.filter {
            enabledCategories.contains($0) && $0.isAllowed(for: accountMaturity)
        }
        guard !allowedCategories.isEmpty, maxRegions > 0 else { return [] }

        var onlineRegions: [(gx: Int, gy: Int, distSq: Float)] = []
        for gx in visibleBounds.minX ... visibleBounds.maxX {
            for gy in visibleBounds.minY ... visibleBounds.maxY {
                let isCurrent = currentGrid.map { $0.x == gx && $0.y == gy } ?? false
                let block = blocks["\(gx),\(gy)"]
                guard isCurrent || isBlockOnline(block) else { continue }
                let dx = (Float(gx) + 0.5) - viewportCenter.x
                let dy = (Float(gy) + 0.5) - viewportCenter.y
                onlineRegions.append((gx: gx, gy: gy, distSq: dx * dx + dy * dy))
            }
        }
        onlineRegions.sort { $0.distSq < $1.distSq }

        var planned: [(regionHandle: UInt64, category: MapItemOverlayCategory, wireItemType: Int)] = []
        for region in onlineRegions.prefix(maxRegions) {
            let handle = regionHandle(gridX: region.gx, gridY: region.gy)
            for category in allowedCategories {
                for wireType in category.requestWireTypes(for: accountMaturity) where cache.shouldRequest(
                    regionHandle: handle,
                    category: category,
                    wireItemType: wireType,
                    at: date
                ) {
                    planned.append((regionHandle: handle, category: category, wireItemType: wireType))
                }
            }
        }
        return planned
    }

    /// Hit-tests visible overlay items in screen space within `hitRadiusPoints`
    /// (default 22 pt = 44 pt touch diameter). Interactive callout markers
    /// (Events, Infohubs, Land for Sale) take priority over People dots within radius.
    public static func hitTestOverlayItem(
        tapX: Float,
        tapY: Float,
        width: Float,
        height: Float,
        viewport: WorldMapViewport,
        items: [MapOverlayItem],
        hitRadiusPoints: Float = mapItemDefaultHitRadiusPoints
    ) -> MapOverlayItem? {
        guard hitRadiusPoints > 0, !items.isEmpty else { return nil }
        let maxDistSq = hitRadiusPoints * hitRadiusPoints
        var bestInteractive: (item: MapOverlayItem, distSq: Float)?
        var bestPeople: (item: MapOverlayItem, distSq: Float)?

        for item in items {
            let screen = viewport.gridToScreen(
                worldX: item.worldX,
                worldY: item.worldY,
                width: width,
                height: height
            )
            let dx = screen.0 - tapX
            let dy = screen.1 - tapY
            let distSq = dx * dx + dy * dy
            guard distSq <= maxDistSq else { continue }

            if item.category.isInteractiveCalloutPriority {
                if bestInteractive == nil || distSq < bestInteractive!.distSq {
                    bestInteractive = (item, distSq)
                }
            } else {
                if bestPeople == nil || distSq < bestPeople!.distSq {
                    bestPeople = (item, distSq)
                }
            }
        }
        return bestInteractive?.item ?? bestPeople?.item
    }
}

// MARK: - MapItem Overlay Domain Types, Preferences & TTL Cache

/// Account maturity access level used to gate Moderate and Adult World Map overlays.
public enum MapAccountMaturity: Int, Comparable, CaseIterable, Codable, Hashable, Sendable {
    case general = 13
    case moderate = 21
    case adult = 42

    public static func < (lhs: MapAccountMaturity, rhs: MapAccountMaturity) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    /// Parses login `agent_access_max` / `agent_access` strings (`PG`, `G`, `M`, `A`).
    /// Returns `.adult` when the grid omits maturity metadata (e.g., OpenSim) and
    /// fails closed to `.general` for unrecognized non-empty tokens.
    public static func parse(_ raw: String?) -> MapAccountMaturity {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return .adult
        }
        switch trimmed.uppercased() {
        case "A", "ADULT":
            return .adult
        case "M", "MATURE", "MODERATE":
            return .moderate
        case "PG", "G", "GENERAL":
            return .general
        default:
            return .general
        }
    }
}

/// Firestorm-parity World Map overlay categories toggled from the Legend control.
public enum MapItemOverlayCategory: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case people = "people"
    case infohubs = "infohubs"
    case landForSale = "land_for_sale"
    case generalEvents = "general_events"
    case moderateEvents = "moderate_events"
    case adultEvents = "adult_events"

    public var id: String { rawValue }

    /// Primary Second Life `MapItemRequest` `ItemType` wire value.
    public var wireItemType: Int {
        switch self {
        case .people:
            return MapSearchTeleportPolicy.mapItemTypeAgentLocations
        case .infohubs:
            return MapSearchTeleportPolicy.mapItemTypeTelehub
        case .landForSale:
            return MapSearchTeleportPolicy.mapItemTypeLandForSale
        case .generalEvents:
            return MapSearchTeleportPolicy.mapItemTypePgEvent
        case .moderateEvents:
            return MapSearchTeleportPolicy.mapItemTypeMatureEvent
        case .adultEvents:
            return MapSearchTeleportPolicy.mapItemTypeAdultEvent
        }
    }

    /// Cache TTL in seconds (60 s for People, 180 s for Events/Infohubs/Land for Sale).
    public var ttlSeconds: TimeInterval {
        switch self {
        case .people:
            return MapSearchTeleportPolicy.mapItemPeopleTTLSeconds
        case .infohubs, .landForSale, .generalEvents, .moderateEvents, .adultEvents:
            return MapSearchTeleportPolicy.mapItemMetadataTTLSeconds
        }
    }

    /// Minimum account maturity required to view and request this overlay category.
    public var requiredMaturity: MapAccountMaturity {
        switch self {
        case .moderateEvents:
            return .moderate
        case .adultEvents:
            return .adult
        case .people, .infohubs, .landForSale, .generalEvents:
            return .general
        }
    }

    public func isAllowed(for maturity: MapAccountMaturity) -> Bool {
        maturity >= requiredMaturity
    }

    /// Outbound `MapItemRequest` wire types to send for this category under `maturity`.
    public func requestWireTypes(for maturity: MapAccountMaturity) -> [Int] {
        guard isAllowed(for: maturity) else { return [] }
        if self == .landForSale && maturity >= .adult {
            return [
                MapSearchTeleportPolicy.mapItemTypeLandForSale,
                MapSearchTeleportPolicy.mapItemTypeLandForSaleAdult,
            ]
        }
        return [wireItemType]
    }

    public static func fromWireItemType(_ wireType: Int) -> MapItemOverlayCategory? {
        switch wireType {
        case MapSearchTeleportPolicy.mapItemTypeAgentLocations:
            return .people
        case MapSearchTeleportPolicy.mapItemTypeTelehub:
            return .infohubs
        case MapSearchTeleportPolicy.mapItemTypeLandForSale,
             MapSearchTeleportPolicy.mapItemTypeLandForSaleAdult:
            return .landForSale
        case MapSearchTeleportPolicy.mapItemTypePgEvent:
            return .generalEvents
        case MapSearchTeleportPolicy.mapItemTypeMatureEvent:
            return .moderateEvents
        case MapSearchTeleportPolicy.mapItemTypeAdultEvent:
            return .adultEvents
        default:
            return nil
        }
    }

    public var isInteractiveCalloutPriority: Bool {
        self != .people
    }

    public var defaultDisplayTitle: String {
        switch self {
        case .people:
            return "People"
        case .infohubs:
            return "Infohub"
        case .landForSale:
            return "Land for Sale"
        case .generalEvents:
            return "General Event"
        case .moderateEvents:
            return "Moderate Event"
        case .adultEvents:
            return "Adult Event"
        }
    }
}

/// One decoded `MapItemReply` entry ready for pure-Swift caching, hit-testing, and rendering.
public struct MapOverlayItem: Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let category: MapItemOverlayCategory
    public let globalX: UInt32
    public let globalY: UInt32
    public let itemId: UUID?
    public let extra: Int32
    public let extra2: Int32
    public let name: String
    public let wireItemType: Int

    public init(
        category: MapItemOverlayCategory,
        globalX: UInt32,
        globalY: UInt32,
        itemId: UUID? = nil,
        extra: Int32 = 0,
        extra2: Int32 = 0,
        name: String = "",
        wireItemType: Int? = nil
    ) {
        self.category = category
        self.globalX = globalX
        self.globalY = globalY
        self.itemId = itemId
        self.extra = extra
        self.extra2 = extra2
        self.name = name
        let resolvedWireType = wireItemType ?? category.wireItemType
        self.wireItemType = resolvedWireType
        let uuidPart = itemId?.uuidString ?? "0"
        self.id = "\(resolvedWireType):\(globalX):\(globalY):\(uuidPart):\(extra):\(extra2):\(name)"
    }

    public var gridX: Int { Int(globalX / 256) }
    public var gridY: Int { Int(globalY / 256) }
    public var localX: Float { min(254, max(1, Float(globalX % 256))) }
    public var localY: Float { min(254, max(1, Float(globalY % 256))) }
    public var worldX: Float { Float(globalX) / 256.0 }
    public var worldY: Float { Float(globalY) / 256.0 }
    public var regionHandle: UInt64 { MapSearchTeleportPolicy.regionHandle(gridX: gridX, gridY: gridY) }

    public var isEvent: Bool {
        category == .generalEvents || category == .moderateEvents || category == .adultEvents
    }

    public var agentCount: Int {
        category == .people ? max(1, Int(extra)) : 0
    }

    public var parcelAreaSqm: Int {
        category == .landForSale ? max(0, Int(extra)) : 0
    }

    public var parcelPriceLinden: Int {
        category == .landForSale ? max(0, Int(extra2)) : 0
    }

    public var eventStartEpoch: Int64 {
        isEvent ? Int64(extra) : 0
    }

    public var eventId: Int32 {
        isEvent ? extra2 : 0
    }

    public var isInfohub: Bool {
        category == .infohubs && extra == 0
    }

    public var isAdultLandForSale: Bool {
        wireItemType == MapSearchTeleportPolicy.mapItemTypeLandForSaleAdult
    }

    public var displayTitle: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? category.defaultDisplayTitle : trimmed
    }

    public var maturityLabel: String? {
        switch category {
        case .generalEvents:
            return "General"
        case .moderateEvents:
            return "Moderate"
        case .adultEvents:
            return "Adult"
        case .landForSale where isAdultLandForSale:
            return "Adult"
        default:
            return nil
        }
    }
}

/// Persistent `UserDefaults`-backed Legend toggle preferences for World Map overlays.
public final class MapOverlayLegendPreferences {
    public static let storageKey = "linkpoint.worldmap.overlayLegend.v1"
    public static let defaultEnabledCategories: Set<MapItemOverlayCategory> = [
        .people,
        .infohubs,
        .generalEvents,
    ]

    private let defaults: UserDefaults
    private let key: String
    public private(set) var enabledCategories: Set<MapItemOverlayCategory>

    public init(defaults: UserDefaults = .standard, storageKey: String = MapOverlayLegendPreferences.storageKey) {
        self.defaults = defaults
        self.key = storageKey
        if let raw = defaults.stringArray(forKey: storageKey) {
            self.enabledCategories = Set(raw.compactMap(MapItemOverlayCategory.init(rawValue:)))
        } else {
            self.enabledCategories = Self.defaultEnabledCategories
        }
    }

    public func isEnabled(_ category: MapItemOverlayCategory) -> Bool {
        enabledCategories.contains(category)
    }

    public func setEnabled(_ enabled: Bool, for category: MapItemOverlayCategory) {
        if enabled {
            enabledCategories.insert(category)
        } else {
            enabledCategories.remove(category)
        }
        persist()
    }

    @discardableResult
    public func toggle(_ category: MapItemOverlayCategory) -> Bool {
        let next = !enabledCategories.contains(category)
        setEnabled(next, for: category)
        return next
    }

    /// Returns enabled categories filtered by the active account's maturity ceiling.
    public func effectiveCategories(for maturity: MapAccountMaturity) -> Set<MapItemOverlayCategory> {
        enabledCategories.filter { $0.isAllowed(for: maturity) }
    }

    private func persist() {
        let raw = enabledCategories.map(\.rawValue).sorted()
        defaults.set(raw, forKey: key)
    }
}

/// TTL-backed, throttled cache of `MapItemReply` entries keyed by `(regionHandle, wireItemType)`.
public final class MapItemOverlayCache {
    private struct WireKey: Hashable {
        let regionHandle: UInt64
        let wireItemType: Int
    }

    private struct CacheEntry {
        let category: MapItemOverlayCategory
        let items: [MapOverlayItem]
        let fetchedAt: Date
    }

    private let now: () -> Date
    private var entries: [WireKey: CacheEntry] = [:]
    private var lastRequestedAt: [WireKey: Date] = [:]

    public init(now: @escaping () -> Date = { Date() }) {
        self.now = now
    }

    public func store(
        items: [MapOverlayItem],
        forRegionHandle handle: UInt64,
        category: MapItemOverlayCategory,
        wireItemType: Int? = nil,
        at date: Date? = nil
    ) {
        let timestamp = date ?? now()
        let key = WireKey(regionHandle: handle, wireItemType: wireItemType ?? category.wireItemType)
        entries[key] = CacheEntry(category: category, items: items, fetchedAt: timestamp)
    }

    /// Stores one incoming `MapItemReply` batch, grouping entries by `regionHandle`
    /// and enforcing `accountMaturity` so restricted items are never cached.
    @discardableResult
    public func storeBatch(
        wireItemType: Int,
        items: [MapOverlayItem],
        accountMaturity: MapAccountMaturity,
        at date: Date? = nil
    ) -> Bool {
        guard let category = MapItemOverlayCategory.fromWireItemType(wireItemType),
              category.isAllowed(for: accountMaturity) else {
            return false
        }
        if wireItemType == MapSearchTeleportPolicy.mapItemTypeLandForSaleAdult && accountMaturity < .adult {
            return false
        }
        let timestamp = date ?? now()
        var grouped: [UInt64: [MapOverlayItem]] = [:]
        for item in items {
            grouped[item.regionHandle, default: []].append(item)
        }
        for (handle, regionItems) in grouped {
            let key = WireKey(regionHandle: handle, wireItemType: wireItemType)
            entries[key] = CacheEntry(category: category, items: regionItems, fetchedAt: timestamp)
        }
        return !grouped.isEmpty
    }

    public func isFresh(
        regionHandle: UInt64,
        category: MapItemOverlayCategory,
        wireItemType: Int? = nil,
        at date: Date? = nil
    ) -> Bool {
        let key = WireKey(regionHandle: regionHandle, wireItemType: wireItemType ?? category.wireItemType)
        guard let entry = entries[key] else { return false }
        let current = date ?? now()
        return current.timeIntervalSince(entry.fetchedAt) < category.ttlSeconds
    }

    public func shouldRequest(
        regionHandle: UInt64,
        category: MapItemOverlayCategory,
        wireItemType: Int? = nil,
        at date: Date? = nil
    ) -> Bool {
        let resolvedWire = wireItemType ?? category.wireItemType
        let current = date ?? now()
        if isFresh(regionHandle: regionHandle, category: category, wireItemType: resolvedWire, at: current) {
            return false
        }
        let key = WireKey(regionHandle: regionHandle, wireItemType: resolvedWire)
        if let requestedAt = lastRequestedAt[key],
           current.timeIntervalSince(requestedAt) < MapSearchTeleportPolicy.mapItemRequestThrottleSeconds {
            return false
        }
        return true
    }

    public func markRequested(regionHandle: UInt64, wireItemType: Int, at date: Date? = nil) {
        let key = WireKey(regionHandle: regionHandle, wireItemType: wireItemType)
        lastRequestedAt[key] = date ?? now()
    }

    public func freshItems(
        in bounds: GridBounds,
        categories: Set<MapItemOverlayCategory>,
        at date: Date? = nil
    ) -> [MapOverlayItem] {
        guard !categories.isEmpty else { return [] }
        let current = date ?? now()
        var result: [MapOverlayItem] = []
        for entry in entries.values {
            guard categories.contains(entry.category) else { continue }
            guard current.timeIntervalSince(entry.fetchedAt) < entry.category.ttlSeconds else { continue }
            for item in entry.items {
                if item.gridX >= bounds.minX && item.gridX <= bounds.maxX
                    && item.gridY >= bounds.minY && item.gridY <= bounds.maxY {
                    result.append(item)
                }
            }
        }
        return result
    }

    public func pruneExpired(at date: Date? = nil) {
        let current = date ?? now()
        entries = entries.filter { _, entry in
            current.timeIntervalSince(entry.fetchedAt) < entry.category.ttlSeconds
        }
    }

    public var cachedRegionEntryCount: Int { entries.count }

    public func removeAll() {
        entries.removeAll()
        lastRequestedAt.removeAll()
    }
}

public struct GridBounds: Equatable {
    public var minX: Int; public var maxX: Int; public var minY: Int; public var maxY: Int
}

public enum MapTapResult: Equatable {
    case onlineRegion(gridX: Int, gridY: Int, localX: Float, localY: Float,
                      regionName: String, access: Int?, regionHandle: UInt64)
    case offlineWater(gridX: Int, gridY: Int)
}

// Pure viewport: grid X east, Y north; tile size in points on iOS.
public struct WorldMapViewport: Equatable {
    public var centerGridX: Float; public var centerGridY: Float; public var tileSize: Float
    public static let minTileSize: Float = 48
    public static let maxTileSize: Float = 280
    public static let defaultTileSize: Float = 112
    public static let maxRenderHalfSpan = 12

    public init(centerGridX: Float, centerGridY: Float, tileSize: Float = defaultTileSize) {
        self.centerGridX = centerGridX; self.centerGridY = centerGridY; self.tileSize = tileSize
    }

    public func screenToGrid(tapX: Float, tapY: Float, width: Float, height: Float) -> (Float, Float) {
        let safe = max(1, tileSize)
        return (centerGridX + (tapX - width / 2) / safe,
                centerGridY - (tapY - height / 2) / safe)
    }

    public func gridToScreen(worldX: Float, worldY: Float, width: Float, height: Float) -> (Float, Float) {
        return (width / 2 + (worldX - centerGridX) * tileSize,
                height / 2 - (worldY - centerGridY) * tileSize)
    }

    public func panByPoints(panX: Float, panY: Float) -> WorldMapViewport {
        let safe = max(1, tileSize)
        return WorldMapViewport(
            centerGridX: min(65535, max(0, centerGridX - panX / safe)),
            centerGridY: min(65535, max(0, centerGridY + panY / safe)),
            tileSize: tileSize
        )
    }

    public func panByRegions(dx: Float, dy: Float) -> WorldMapViewport {
        return WorldMapViewport(
            centerGridX: min(65535, max(0, centerGridX + dx)),
            centerGridY: min(65535, max(0, centerGridY + dy)),
            tileSize: tileSize
        )
    }

    public func zoomBy(factor: Float) -> WorldMapViewport {
        return WorldMapViewport(centerGridX: centerGridX, centerGridY: centerGridY,
                                tileSize: min(Self.maxTileSize, max(Self.minTileSize, tileSize * factor)))
    }

    public func visibleGridBounds(width: Float, height: Float, paddingTiles: Int = 1) -> GridBounds {
        let safe = max(1, tileSize)
        let halfW = (width / 2) / safe
        let halfH = (height / 2) / safe
        let minX = max(0, Int(floor(centerGridX - halfW)) - paddingTiles)
        let maxX = min(65535, max(minX, Int(ceil(centerGridX + halfW)) + paddingTiles))
        let minY = max(0, Int(floor(centerGridY - halfH)) - paddingTiles)
        let maxY = min(65535, max(minY, Int(ceil(centerGridY + halfH)) + paddingTiles))
        return GridBounds(minX: minX, maxX: maxX, minY: minY, maxY: maxY)
    }

    public func renderGridBounds(visible: GridBounds,
                                 maxHalfSpan: Int = maxRenderHalfSpan) -> GridBounds {
        let cx = Int(floor(centerGridX)); let cy = Int(floor(centerGridY))
        let startX = max(visible.minX, max(0, cx - maxHalfSpan))
        let endX = min(visible.maxX, min(65535, cx + maxHalfSpan))
        let startY = max(visible.minY, max(0, cy - maxHalfSpan))
        let endY = min(visible.maxY, min(65535, cy + maxHalfSpan))
        return GridBounds(minX: startX, maxX: max(startX, endX),
                          minY: startY, maxY: max(startY, endY))
    }

    public func resolveTap(tapX: Float, tapY: Float, width: Float, height: Float,
                           blocks: [String: MapSearchTeleportPolicy.MapBlock],
                           currentGridX: Int, currentGridY: Int,
                           currentRegionName: String?, currentAccess: Int?) -> MapTapResult {
        let (worldX, worldY) = screenToGrid(tapX: tapX, tapY: tapY, width: width, height: height)
        let gx = Int(floor(worldX)); let gy = Int(floor(worldY))
        if gx < 0 || gy < 0 { return .offlineWater(gridX: gx, gridY: gy) }
        let isCurrent = gx == currentGridX && gy == currentGridY
        let block = blocks[String(gx) + "," + String(gy)]
        if !isCurrent && !MapSearchTeleportPolicy.isBlockOnline(block) {
            return .offlineWater(gridX: gx, gridY: gy)
        }
        let localX = min(254, max(1, (worldX - Float(gx)) * 256))
        let localY = min(254, max(1, (worldY - Float(gy)) * 256))
        var name = "Region " + String(gx) + ", " + String(gy)
        if let b = block, !b.name.trimmingCharacters(in: .whitespaces).isEmpty { name = b.name } else if isCurrent, let cur = currentRegionName,
                                                                                                         !cur.trimmingCharacters(in: .whitespaces).isEmpty { name = cur }
        let access = block?.access ?? (isCurrent ? currentAccess : nil)
        return .onlineRegion(gridX: gx, gridY: gy, localX: localX, localY: localY,
                             regionName: name, access: access,
                             regionHandle: MapSearchTeleportPolicy.regionHandle(gridX: gx, gridY: gy))
    }
}

// Bounded LRU (default 64), O(1) access-order eviction.
public final class MapTileLRUCache<Value> {
    private final class Node {
        let key: String
        var value: Value
        weak var prev: Node?
        var next: Node?

        init(key: String, value: Value) {
            self.key = key
            self.value = value
        }
    }

    public let maxEntries: Int
    private var store: [String: Node] = [:]
    private var head: Node?
    private var tail: Node?

    public init(maxEntries: Int = 64) { self.maxEntries = maxEntries }

    public func get(_ key: String) -> Value? {
        guard let node = store[key] else { return nil }
        moveToTail(node)
        return node.value
    }

    public func put(_ key: String, _ value: Value) {
        if let existing = store[key] {
            existing.value = value
            moveToTail(existing)
        } else {
            let node = Node(key: key, value: value)
            store[key] = node
            appendToTail(node)
        }
        while store.count > maxEntries {
            removeHead()
        }
    }

    public func size() -> Int { store.count }

    public func clear() {
        store.removeAll()
        head = nil
        tail = nil
    }

    private func appendToTail(_ node: Node) {
        node.prev = tail
        node.next = nil
        if let currentTail = tail {
            currentTail.next = node
        } else {
            head = node
        }
        tail = node
    }

    private func moveToTail(_ node: Node) {
        guard tail !== node else { return }
        let prevNode = node.prev
        let nextNode = node.next
        if let prevNode {
            prevNode.next = nextNode
        } else {
            head = nextNode
        }
        nextNode?.prev = prevNode
        node.prev = tail
        node.next = nil
        tail?.next = node
        tail = node
    }

    private func removeHead() {
        guard let eldest = head else { return }
        let nextNode = eldest.next
        nextNode?.prev = nil
        head = nextNode
        if head == nil {
            tail = nil
        }
        eldest.next = nil
        store.removeValue(forKey: eldest.key)
    }
}

// MARK: - RegionRatingLabels (session 1703)

/// Android 06d02979: localized region-rating label.
/// The six world_map_sim_rating_*/status_* catalog keys
/// are verbatim Android x11 (rating adult/general/
/// moderate/unknown new there; offline/water reuse the
/// pre-existing Android status keys); English defaults
/// reproduce MapSearchTeleportPolicy.ratingName literals
/// byte-for-byte. Blank, raw-key, control-character, or
/// %-bearing catalog values degrade per-field to English.
/// iOS parameters: the selected-region card rating in
/// the in-app locale; VoiceOver selection summary takes
/// the same labels seam (default English).
struct RegionRatingLabels: Equatable {
    var general = "General"
    var moderate = "Moderate"
    var adult = "Adult"
    var offline = "Offline"
    var water = "Water"
    var unknown = "Unknown"

    static let english = RegionRatingLabels()

    static func localized(
        in locale: Locale
    ) -> RegionRatingLabels {
        resolve { $0.localized(in: locale) }
    }

    func label(for kind: RegionRatingKind) -> String {
        switch kind {
        case .general: return general
        case .moderate: return moderate
        case .adult: return adult
        case .offline: return offline
        case .water: return water
        case .unknown: return unknown
        }
    }

    static func resolve(
        localized: (L10nKey) -> String
    ) -> RegionRatingLabels {
        RegionRatingLabels(
            general: plain(
                localized(L10n.World.mapSimRatingGeneral),
                key: L10n.World.mapSimRatingGeneral,
                androidKey: "world_map_sim_rating_general"
            ) ?? english.general,
            moderate: plain(
                localized(L10n.World.mapSimRatingModerate),
                key: L10n.World.mapSimRatingModerate,
                androidKey: "world_map_sim_rating_moderate"
            ) ?? english.moderate,
            adult: plain(
                localized(L10n.World.mapSimRatingAdult),
                key: L10n.World.mapSimRatingAdult,
                androidKey: "world_map_sim_rating_adult"
            ) ?? english.adult,
            offline: plain(
                localized(L10n.World.mapSimStatusOffline),
                key: L10n.World.mapSimStatusOffline,
                androidKey: "world_map_sim_status_offline"
            ) ?? english.offline,
            water: plain(
                localized(L10n.World.mapSimStatusWater),
                key: L10n.World.mapSimStatusWater,
                androidKey: "world_map_sim_status_water"
            ) ?? english.water,
            unknown: plain(
                localized(L10n.World.mapSimRatingUnknown),
                key: L10n.World.mapSimRatingUnknown,
                androidKey: "world_map_sim_rating_unknown"
            ) ?? english.unknown
        )
    }

    private static func plain(
        _ value: String, key: L10nKey, androidKey: String
    ) -> String? {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty,
              trimmed != key.rawValue,
              trimmed != androidKey,
              !trimmed.contains("%"),
              !trimmed.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0)
              })
        else { return nil }
        return trimmed
    }
}

// MARK: - RegionFlagKind + RegionFlagLabels (session 1704)

/// Typed Second Life / OpenSimulator `RegionFlags` bits
/// (Android b87bd57a RegionFlagKind, MapTiles.kt);
/// `label` is the English debug/fallback, localized via
/// RegionFlagLabels. Bit values and decode order are
/// verbatim Android decodeRegionFlagKinds; unknown or
/// unset bits are omitted, zero decodes empty.
public enum RegionFlagKind: Equatable {
    case damage
    case allowLandmark
    case allowSetHome
    case fixedSun
    case noCollisions
    case noScripts
    case noPhysics
    case sandbox
    case noFly
    case directTp
    case noPush
    case voice

    public var label: String {
        switch self {
        case .damage: return "Damage"
        case .allowLandmark: return "Allow Landmark"
        case .allowSetHome: return "Allow Set Home"
        case .fixedSun: return "Fixed Sun"
        case .noCollisions: return "No Collisions"
        case .noScripts: return "No Scripts"
        case .noPhysics: return "No Physics"
        case .sandbox: return "Sandbox"
        case .noFly: return "No Fly"
        case .directTp: return "Direct TP"
        case .noPush: return "No Push"
        case .voice: return "Voice"
        }
    }

    public static func decode(
        flags: UInt64
    ) -> [RegionFlagKind] {
        if flags == 0 { return [] }
        var out: [RegionFlagKind] = []
        if flags & 0x0000_0001 != 0 { out.append(.damage) }
        if flags & 0x0000_0002 != 0 {
            out.append(.allowLandmark)
        }
        if flags & 0x0000_0004 != 0 {
            out.append(.allowSetHome)
        }
        if flags & 0x0000_0010 != 0 { out.append(.fixedSun) }
        if flags & 0x0000_0040 != 0 {
            out.append(.noCollisions)
        }
        if flags & 0x0000_0080 != 0 { out.append(.noScripts) }
        if flags & 0x0000_0100 != 0 { out.append(.noPhysics) }
        if flags & 0x0000_8000 != 0 { out.append(.sandbox) }
        if flags & 0x0001_0000 != 0 { out.append(.noFly) }
        if flags & 0x0002_0000 != 0 { out.append(.directTp) }
        if flags & 0x0010_0000 != 0 { out.append(.noPush) }
        if flags & 0x0200_0000 != 0 { out.append(.voice) }
        return out
    }

    /// English labels for `decode`; debug/fallback and
    /// existing tests (Android decodeRegionFlags).
    public static func decodeLabels(
        flags: UInt64
    ) -> [String] {
        decode(flags: flags).map { $0.label }
    }
}

/// Android b87bd57a: localized region-flag chip labels.
/// The twelve world_map_sim_flag_* catalog keys are
/// verbatim Android x11; English defaults reproduce
/// RegionFlagKind.label byte-for-byte. Blank, raw-key,
/// control-character, or %-bearing catalog values
/// degrade per-field to English. iOS parameters: the
/// selected-region card flag chips in the in-app
/// locale; MapBlock.regionFlags defaults zero until
/// the base gateway populates it, so chips render
/// only when real flag data arrives.
struct RegionFlagLabels: Equatable {
    var damage = "Damage"
    var allowLandmark = "Allow Landmark"
    var allowSetHome = "Allow Set Home"
    var fixedSun = "Fixed Sun"
    var noCollisions = "No Collisions"
    var noScripts = "No Scripts"
    var noPhysics = "No Physics"
    var sandbox = "Sandbox"
    var noFly = "No Fly"
    var directTp = "Direct TP"
    var noPush = "No Push"
    var voice = "Voice"

    static let english = RegionFlagLabels()

    static func localized(
        in locale: Locale
    ) -> RegionFlagLabels {
        resolve { $0.localized(in: locale) }
    }

    func label(for kind: RegionFlagKind) -> String {
        switch kind {
        case .damage: return damage
        case .allowLandmark: return allowLandmark
        case .allowSetHome: return allowSetHome
        case .fixedSun: return fixedSun
        case .noCollisions: return noCollisions
        case .noScripts: return noScripts
        case .noPhysics: return noPhysics
        case .sandbox: return sandbox
        case .noFly: return noFly
        case .directTp: return directTp
        case .noPush: return noPush
        case .voice: return voice
        }
    }

    func labels(for kinds: [RegionFlagKind]) -> [String] {
        kinds.map { label(for: $0) }
    }

    static func resolve(
        localized: (L10nKey) -> String
    ) -> RegionFlagLabels {
        RegionFlagLabels(
            damage: plain(
                localized(L10n.World.mapSimFlagDamage),
                key: L10n.World.mapSimFlagDamage,
                androidKey: "world_map_sim_flag_damage"
            ) ?? english.damage,
            allowLandmark: plain(
                localized(L10n.World.mapSimFlagAllowLandmark),
                key: L10n.World.mapSimFlagAllowLandmark,
                androidKey: "world_map_sim_flag_allow_landmark"
            ) ?? english.allowLandmark,
            allowSetHome: plain(
                localized(L10n.World.mapSimFlagAllowSetHome),
                key: L10n.World.mapSimFlagAllowSetHome,
                androidKey: "world_map_sim_flag_allow_set_home"
            ) ?? english.allowSetHome,
            fixedSun: plain(
                localized(L10n.World.mapSimFlagFixedSun),
                key: L10n.World.mapSimFlagFixedSun,
                androidKey: "world_map_sim_flag_fixed_sun"
            ) ?? english.fixedSun,
            noCollisions: plain(
                localized(L10n.World.mapSimFlagNoCollisions),
                key: L10n.World.mapSimFlagNoCollisions,
                androidKey: "world_map_sim_flag_no_collisions"
            ) ?? english.noCollisions,
            noScripts: plain(
                localized(L10n.World.mapSimFlagNoScripts),
                key: L10n.World.mapSimFlagNoScripts,
                androidKey: "world_map_sim_flag_no_scripts"
            ) ?? english.noScripts,
            noPhysics: plain(
                localized(L10n.World.mapSimFlagNoPhysics),
                key: L10n.World.mapSimFlagNoPhysics,
                androidKey: "world_map_sim_flag_no_physics"
            ) ?? english.noPhysics,
            sandbox: plain(
                localized(L10n.World.mapSimFlagSandbox),
                key: L10n.World.mapSimFlagSandbox,
                androidKey: "world_map_sim_flag_sandbox"
            ) ?? english.sandbox,
            noFly: plain(
                localized(L10n.World.mapSimFlagNoFly),
                key: L10n.World.mapSimFlagNoFly,
                androidKey: "world_map_sim_flag_no_fly"
            ) ?? english.noFly,
            directTp: plain(
                localized(L10n.World.mapSimFlagDirectTp),
                key: L10n.World.mapSimFlagDirectTp,
                androidKey: "world_map_sim_flag_direct_tp"
            ) ?? english.directTp,
            noPush: plain(
                localized(L10n.World.mapSimFlagNoPush),
                key: L10n.World.mapSimFlagNoPush,
                androidKey: "world_map_sim_flag_no_push"
            ) ?? english.noPush,
            voice: plain(
                localized(L10n.World.mapSimFlagVoice),
                key: L10n.World.mapSimFlagVoice,
                androidKey: "world_map_sim_flag_voice"
            ) ?? english.voice
        )
    }

    private static func plain(
        _ value: String, key: L10nKey, androidKey: String
    ) -> String? {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty,
              trimmed != key.rawValue,
              trimmed != androidKey,
              !trimmed.contains("%"),
              !trimmed.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0)
              })
        else { return nil }
        return trimmed
    }
}

// MARK: - MapItemTypeLabels (session 1715)

/// Android 77546ffc: localized world-map item type
/// labels. The eleven world_map_item_type_* catalog
/// keys are verbatim Android x11; English defaults
/// reproduce core MapItemType.label byte-for-byte.
/// Keyed by the Android/core wire codes (Telehub 1,
/// General 2, Moderate 3, Popular 4, Infohub 5,
/// Land-for-sale-old 6, Residents 7, Land for Sale 8,
/// Classified 9, Adult Land 10, Adult Event 11);
/// unknown codes keep the Map Item fallback. Blank,
/// raw-key, control-character, or %-bearing catalog
/// values degrade per-field to English. iOS has no
/// sim-info map-items list yet (overlay category
/// titles already localize via overlay* keys), so
/// this is the seam that list binds. NOTE: iOS
/// MapSearchTeleportPolicy wire constants diverge
/// (agent 6, land 7, adult event 9) from Android
/// core; that protocol audit is queued, not changed
/// here.
struct MapItemTypeLabels: Equatable {
    var telehub = "Telehub"
    var generalEvent = "General Event"
    var moderateEvent = "Moderate Event"
    var adultEvent = "Adult Event"
    var popularPlace = "Popular Place"
    var infohub = "Infohub"
    var landForSale = "Land for Sale"
    var adultLandForSale = "Adult Land for Sale"
    var residents = "Residents"
    var classified = "Classified"
    var unknown = "Map Item"

    static let english = MapItemTypeLabels()

    static func localized(
        in locale: Locale
    ) -> MapItemTypeLabels {
        resolve { $0.localized(in: locale) }
    }

    func label(forItemType itemType: Int) -> String {
        switch itemType {
        case 1: return telehub
        case 2: return generalEvent
        case 3: return moderateEvent
        case 11: return adultEvent
        case 4: return popularPlace
        case 5: return infohub
        case 6, 8: return landForSale
        case 10: return adultLandForSale
        case 7: return residents
        case 9: return classified
        default: return unknown
        }
    }

    static func resolve(
        localized: (L10nKey) -> String
    ) -> MapItemTypeLabels {
        MapItemTypeLabels(
            telehub: plain(
                localized(L10n.World.mapItemTypeTelehub),
                key: L10n.World.mapItemTypeTelehub,
                androidKey: "world_map_item_type_telehub"
            ) ?? english.telehub,
            generalEvent: plain(
                localized(L10n.World.mapItemTypeGeneralEvent),
                key: L10n.World.mapItemTypeGeneralEvent,
                androidKey: "world_map_item_type_general_event"
            ) ?? english.generalEvent,
            moderateEvent: plain(
                localized(L10n.World.mapItemTypeModerateEvent),
                key: L10n.World.mapItemTypeModerateEvent,
                androidKey: "world_map_item_type_moderate_event"
            ) ?? english.moderateEvent,
            adultEvent: plain(
                localized(L10n.World.mapItemTypeAdultEvent),
                key: L10n.World.mapItemTypeAdultEvent,
                androidKey: "world_map_item_type_adult_event"
            ) ?? english.adultEvent,
            popularPlace: plain(
                localized(L10n.World.mapItemTypePopularPlace),
                key: L10n.World.mapItemTypePopularPlace,
                androidKey: "world_map_item_type_popular_place"
            ) ?? english.popularPlace,
            infohub: plain(
                localized(L10n.World.mapItemTypeInfohub),
                key: L10n.World.mapItemTypeInfohub,
                androidKey: "world_map_item_type_infohub"
            ) ?? english.infohub,
            landForSale: plain(
                localized(L10n.World.mapItemTypeLandForSale),
                key: L10n.World.mapItemTypeLandForSale,
                androidKey: "world_map_item_type_land_for_sale"
            ) ?? english.landForSale,
            adultLandForSale: plain(
                localized(
                    L10n.World.mapItemTypeAdultLandForSale
                ),
                key: L10n.World.mapItemTypeAdultLandForSale,
                androidKey: "world_map_item_type_adult_land_for_sale"
            ) ?? english.adultLandForSale,
            residents: plain(
                localized(L10n.World.mapItemTypeResidents),
                key: L10n.World.mapItemTypeResidents,
                androidKey: "world_map_item_type_residents"
            ) ?? english.residents,
            classified: plain(
                localized(L10n.World.mapItemTypeClassified),
                key: L10n.World.mapItemTypeClassified,
                androidKey: "world_map_item_type_classified"
            ) ?? english.classified,
            unknown: plain(
                localized(L10n.World.mapItemTypeUnknown),
                key: L10n.World.mapItemTypeUnknown,
                androidKey: "world_map_item_type_unknown"
            ) ?? english.unknown
        )
    }

    private static func plain(
        _ value: String, key: L10nKey, androidKey: String
    ) -> String? {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty,
              trimmed != key.rawValue,
              trimmed != androidKey,
              !trimmed.contains("%"),
              !trimmed.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0)
              })
        else { return nil }
        return trimmed
    }
}

// MARK: - WorldMapAccessibilityLabels (session 1717)

/// Android 1eea9094: localized world-map accessibility
/// descriptions and center YOU badge. The six
/// world_map_* catalog keys are verbatim Android x11
/// (specifiers converted %1$s -> %1$@, %n$d -> %n$lld);
/// English defaults reproduce Android's previous raw
/// text byte-for-byte. Semantics mirror Android
/// MapScreenAccessibility: offline water wins over
/// name/current, blank names fall back to coordinates
/// (grid) or the unnamed tile, current appends via
/// the current-region template. Blank, raw-key,
/// control-character, or wrong-specifier catalog
/// values degrade per-field to English. iOS world map
/// is one canvas accessibility element with a summary
/// (no 5x5 tile grid or YOU badge surface yet), so
/// this is the seam that surface binds; the existing
/// summary stays as-is, disclosed.
struct WorldMapAccessibilityLabels: Equatable {
    var centerBadgeYou = "YOU"
    var gridDescription =
        "5 by 5 region map centered on current region %1$@"
    var tileCurrentRegion = "%1$@, current region"
    var tileNamed = "%1$@, grid %2$lld, %3$lld"
    var tileOfflineWater =
        "Offline water tile at %1$lld, %2$lld"
    var tileUnnamed = "Region at grid %1$lld, %2$lld"

    static let english = WorldMapAccessibilityLabels()

    static func localized(
        in locale: Locale
    ) -> WorldMapAccessibilityLabels {
        resolve { $0.localized(in: locale) }
    }

    func gridDescription(
        regionName: String?, gridX: Int, gridY: Int
    ) -> String {
        let label = Self.cleaned(regionName)
            ?? "\(gridX), \(gridY)"
        return String(format: gridDescription, label)
    }

    func tileDescription(
        regionName: String?,
        gridX: Int,
        gridY: Int,
        isCurrent: Bool,
        isOnline: Bool
    ) -> String {
        if !isOnline {
            return String(
                format: tileOfflineWater, gridX, gridY
            )
        }
        let base: String
        if let name = Self.cleaned(regionName) {
            base = String(
                format: tileNamed, name, gridX, gridY
            )
        } else {
            base = String(
                format: tileUnnamed, gridX, gridY
            )
        }
        return isCurrent
            ? String(format: tileCurrentRegion, base)
            : base
    }

    private static func cleaned(
        _ name: String?
    ) -> String? {
        let trimmed = name?.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        return (trimmed?.isEmpty == false) ? trimmed : nil
    }

    static func resolve(
        localized: (L10nKey) -> String
    ) -> WorldMapAccessibilityLabels {
        WorldMapAccessibilityLabels(
            centerBadgeYou: plain(
                localized(L10n.World.mapCenterBadgeYou),
                key: L10n.World.mapCenterBadgeYou,
                androidKey: "world_map_center_badge_you"
            ) ?? english.centerBadgeYou,
            gridDescription: template(
                localized(L10n.World.mapGridDescription),
                key: L10n.World.mapGridDescription,
                androidKey: "world_map_grid_description",
                specifiers: ["%1$@"]
            ) ?? english.gridDescription,
            tileCurrentRegion: template(
                localized(L10n.World.mapTileCurrentRegion),
                key: L10n.World.mapTileCurrentRegion,
                androidKey: "world_map_tile_current_region",
                specifiers: ["%1$@"]
            ) ?? english.tileCurrentRegion,
            tileNamed: template(
                localized(L10n.World.mapTileNamed),
                key: L10n.World.mapTileNamed,
                androidKey: "world_map_tile_named",
                specifiers: ["%1$@", "%2$lld", "%3$lld"]
            ) ?? english.tileNamed,
            tileOfflineWater: template(
                localized(L10n.World.mapTileOfflineWater),
                key: L10n.World.mapTileOfflineWater,
                androidKey: "world_map_tile_offline_water",
                specifiers: ["%1$lld", "%2$lld"]
            ) ?? english.tileOfflineWater,
            tileUnnamed: template(
                localized(L10n.World.mapTileUnnamed),
                key: L10n.World.mapTileUnnamed,
                androidKey: "world_map_tile_unnamed",
                specifiers: ["%1$lld", "%2$lld"]
            ) ?? english.tileUnnamed
        )
    }

    private static func plain(
        _ value: String, key: L10nKey, androidKey: String
    ) -> String? {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty,
              trimmed != key.rawValue,
              trimmed != androidKey,
              !trimmed.contains("%"),
              !trimmed.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0)
              })
        else { return nil }
        return trimmed
    }

    private static func template(
        _ value: String,
        key: L10nKey,
        androidKey: String,
        specifiers: [String]
    ) -> String? {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty,
              trimmed != key.rawValue,
              trimmed != androidKey,
              specifiers.allSatisfy({ trimmed.contains($0) }),
              trimmed.filter({ $0 == "%" }).count
              == specifiers.count,
              !trimmed.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0)
              })
        else { return nil }
        return trimmed
    }
}
