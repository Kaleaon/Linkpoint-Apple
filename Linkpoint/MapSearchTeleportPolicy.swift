// Mirror cycle 433 (iOS, STAGED behind s896): pure policy mirror of
// Android PR74 d7d60550 "Interactive grid-aware world map, search
// inspector teleports, and safe slash teleports". Touch/single-window
// iOS translation: viewport/tap math is in points (caller converts),
// no macOS window/menu assumptions. No live wiring yet: base session
// owns MapBlock/ParcelInfo/EventInfo/JoinGroup codecs (U-67).
// UNVERIFIED-ON-APPLE (no Xcode).
import Foundation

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
    // Session waits: inspector/join/profile await 8s, timeout = nil/false.
    public static let inspectorTimeoutSeconds: Double = 8
    // MapBlockRequest suppresses empty-reply completion for 3s and is
    // not sent while a MapName lookup is pending or disconnected.
    public static let mapBlockActiveSeconds: Double = 3
    public static let mapBlockDebounceMs = 200

    // SimAccess: 13 PG, 21 Mature, 42 Adult, 254 Down, 255 Water.
    public static func ratingName(access: Int?) -> String {
        switch access {
        case 13: return "General"
        case 21: return "Moderate"
        case 42: return "Adult"
        case 254: return "Offline"
        case 255: return "Water"
        default: return "Unknown"
        }
    }

    public struct MapBlock: Equatable {
        public var x: Int; public var y: Int; public var name: String
        public var access: Int; public var waterHeight: Int; public var agents: Int
        public init(x: Int, y: Int, name: String, access: Int, waterHeight: Int, agents: Int) {
            self.x = x; self.y = y; self.name = name
            self.access = access; self.waterHeight = waterHeight; self.agents = agents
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

    public static func slashTeleportNotStarted(regionName: String) -> String {
        return "Teleport to \"" + regionName + "\" could not be started"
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

// Bounded LRU (default 64), access-order eviction.
public final class MapTileLRUCache<Value> {
    public let maxEntries: Int
    private var order: [String] = []
    private var store: [String: Value] = [:]
    public init(maxEntries: Int = 64) { self.maxEntries = maxEntries }
    public func get(_ key: String) -> Value? {
        guard let value = store[key] else { return nil }
        order.removeAll { $0 == key }; order.append(key)
        return value
    }

    public func put(_ key: String, _ value: Value) {
        order.removeAll { $0 == key }; order.append(key); store[key] = value
        while order.count > maxEntries {
            let eldest = order.removeFirst(); store.removeValue(forKey: eldest)
        }
    }

    public func size() -> Int { store.count }
    public func clear() { order.removeAll(); store.removeAll() }
}
