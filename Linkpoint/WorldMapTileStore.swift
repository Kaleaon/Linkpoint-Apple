// WorldMapTileStore.swift — Grid-aware map tile LRU cache, procedural terrain
// fallback renderer, and VoiceOver formatters for WorldMapView.
//
// Pure-Swift module compiled in `LinkpointCore` and `Linkpoint.app`.
// Strictly honors `MapSearchTeleportPolicy`:
// - Tile URLs come exclusively from the sanitized login `map-server-url` and
//   NEVER fall back to Second Life hosts on OpenSim grids.
// - Cache is bounded by `MapTileLRUCache` (default 64 entries) and cleared on
//   logout or grid switch.
// - Procedural terrain tiles use `MapSearchTeleportPolicy.terrainBandColor`
//   and `MapSearchTeleportPolicy.waterColor`.

import Foundation

/// Cache key for a world map tile at grid coordinates `(x, y)` and zoom level.
public struct WorldMapTileKey: Equatable, Hashable {
    public var x: Int
    public var y: Int
    public var zoomLevel: Int

    public init(x: Int, y: Int, zoomLevel: Int = 1) {
        self.x = x
        self.y = y
        self.zoomLevel = min(8, max(1, zoomLevel))
    }

    public var cacheKey: String {
        "\(zoomLevel):\(x),\(y)"
    }
}

/// Bounded LRU store for grid-aware map tile image bytes.
/// Clears automatically on grid switch or explicit `clear()` (logout).
public final class WorldMapTileStore {
    public static let defaultMaxEntries = 64

    private let cache: MapTileLRUCache<Data>
    public private(set) var currentGridKey: String = ""
    public private(set) var mapServerURL: String?
    public private(set) var endpointSecurityPolicy: EndpointSecurityPolicy = .publicOnly
    public private(set) var cacheGeneration: UInt64 = 0

    public init(maxEntries: Int = defaultMaxEntries) {
        self.cache = MapTileLRUCache<Data>(maxEntries: max(1, maxEntries))
    }

    /// Updates the active grid context and login `map-server-url`.
    /// Clears cached tiles whenever the grid, map server, or endpoint policy changes.
    public func setGridContext(
        gridKey: String,
        rawMapServerURL: Any?,
        policy: EndpointSecurityPolicy = .publicOnly
    ) {
        let sanitized = MapSearchTeleportPolicy.loginMapServerURL(rawMapServerURL, policy: policy)
        if gridKey != currentGridKey || sanitized != mapServerURL || policy != endpointSecurityPolicy {
            cache.clear()
            cacheGeneration &+= 1
        }
        currentGridKey = gridKey
        endpointSecurityPolicy = policy
        mapServerURL = sanitized
    }

    /// Clears all cached tile data and resets grid context (called on logout).
    public func clear() {
        cache.clear()
        cacheGeneration &+= 1
        currentGridKey = ""
        endpointSecurityPolicy = .publicOnly
        mapServerURL = nil
    }

    /// Returns the grid-aware tile URL from the sanitized login `map-server-url`.
    /// Returns nil when `mapServerURL` is missing/invalid or coordinates are negative;
    /// never falls back to Second Life tile hosts.
    public func tileURL(x: Int, y: Int, zoomLevel: Int = 1) -> URL? {
        guard let raw = MapSearchTeleportPolicy.tileURL(
            x: x,
            y: y,
            mapServerURL: mapServerURL,
            zoomLevel: zoomLevel,
            policy: endpointSecurityPolicy
        ) else {
            return nil
        }
        return URL(string: raw)
    }

    /// Retrieves cached tile bytes (updating LRU recency).
    public func cachedTileData(x: Int, y: Int, zoomLevel: Int = 1) -> Data? {
        cache.get(WorldMapTileKey(x: x, y: y, zoomLevel: zoomLevel).cacheKey)
    }

    /// Stores tile bytes into the bounded LRU cache.
    public func storeTileData(_ data: Data, x: Int, y: Int, zoomLevel: Int = 1) {
        guard !data.isEmpty else { return }
        cache.put(WorldMapTileKey(x: x, y: y, zoomLevel: zoomLevel).cacheKey, data)
    }

    /// Current number of cached tiles (<= `maxEntries`).
    public var cachedCount: Int {
        cache.size()
    }

    /// Maximum bounded capacity of the LRU cache.
    public var maxEntries: Int {
        cache.maxEntries
    }
}

/// Pure-Swift procedural terrain RGBA8888 tile generator using
/// `MapSearchTeleportPolicy.terrainBandColor` and `waterColor`.
public enum WorldMapTerrainRenderer {
    public static let minTilePixels = 16
    public static let maxTilePixels = 512

    /// Unpacks an ARGB `0xAARRGGBB` color literal into `(r, g, b, a)` bytes.
    public static func unpackARGB(_ argb: UInt32) -> (r: UInt8, g: UInt8, b: UInt8, a: UInt8) {
        let a = UInt8((argb >> 24) & 0xFF)
        let r = UInt8((argb >> 16) & 0xFF)
        let g = UInt8((argb >> 8) & 0xFF)
        let b = UInt8(argb & 0xFF)
        return (r, g, b, a)
    }

    /// Renders a procedural terrain tile into RGBA8888 bytes (row 0 = north, matching
    /// `MapSearchTeleportPolicy` spec). Samples `heights` (row-major south-to-north
    /// heightfield of size `gridWidth * gridHeight`) onto a `tileSize x tileSize` output.
    /// Falls back to `MapSearchTeleportPolicy.waterColor` when `heights` is empty.
    public static func renderTerrainRGBA(
        heights: [Float],
        gridWidth: Int,
        gridHeight: Int,
        waterHeight: Float,
        tileSize: Int = 64
    ) -> [UInt8] {
        let size = min(maxTilePixels, max(minTilePixels, tileSize))
        var rgba = [UInt8](repeating: 0, count: size * size * 4)

        guard !heights.isEmpty, gridWidth > 0, gridHeight > 0, heights.count >= gridWidth * gridHeight else {
            let water = unpackARGB(MapSearchTeleportPolicy.waterColor)
            for i in stride(from: 0, to: rgba.count, by: 4) {
                rgba[i] = water.r
                rgba[i + 1] = water.g
                rgba[i + 2] = water.b
                rgba[i + 3] = water.a
            }
            return rgba
        }

        for py in 0 ..< size {
            // Row 0 is north (highest Y in SL region coordinates).
            let normY = 1.0 - (Double(py) + 0.5) / Double(size)
            let hy = min(gridHeight - 1, max(0, Int(normY * Double(gridHeight))))
            for px in 0 ..< size {
                let normX = (Double(px) + 0.5) / Double(size)
                let hx = min(gridWidth - 1, max(0, Int(normX * Double(gridWidth))))
                let height = heights[hy * gridWidth + hx]
                let argb = MapSearchTeleportPolicy.terrainBandColor(height: height, waterHeight: waterHeight)
                let pixel = unpackARGB(argb)
                let offset = (py * size + px) * 4
                rgba[offset] = pixel.r
                rgba[offset + 1] = pixel.g
                rgba[offset + 2] = pixel.b
                rgba[offset + 3] = pixel.a
            }
        }
        return rgba
    }

    /// Deterministic fallback fill color (ARGB) for a map tile when no heightfield or
    /// tile image is available: online region terrain band vs deep water.
    public static func fallbackTileARGB(
        block: MapSearchTeleportPolicy.MapBlock?,
        isCurrentRegion: Bool
    ) -> UInt32 {
        if isCurrentRegion || MapSearchTeleportPolicy.isBlockOnline(block) {
            let waterHeight = Float(block?.waterHeight ?? 20)
            // Mid-lowland band so online regions visually stand out from water.
            return MapSearchTeleportPolicy.terrainBandColor(
                height: waterHeight + 5,
                waterHeight: waterHeight
            )
        }
        return MapSearchTeleportPolicy.waterColor
    }
}

/// VoiceOver summary formatters for `WorldMapView` (never exposing raw grid coordinates alone).
public enum WorldMapAccessibility {
    /// Spoken summary for the interactive world map canvas.
    public static func canvasSummary(
        currentRegionName: String?,
        visibleOnlineRegionCount: Int,
        selectedRegion: MapTapResult?,
        overlayCounts: [MapItemOverlayCategory: Int] = [:]
    ) -> String {
        let regionLabel: String = {
            let trimmed = currentRegionName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return trimmed.isEmpty ? "current region" : trimmed
        }()

        var parts = ["Interactive world map centered near \(regionLabel)"]
        if visibleOnlineRegionCount == 1 {
            parts.append("1 online region visible")
        } else {
            parts.append("\(visibleOnlineRegionCount) online regions visible")
        }

        let overlaySummary = overlayCountsSummary(overlayCounts)
        if !overlaySummary.isEmpty {
            parts.append("Active overlays: \(overlaySummary)")
        }

        if let selectedRegion {
            parts.append(selectionSummary(selectedRegion))
        } else {
            parts.append("Tap any online region to inspect and teleport")
        }
        return parts.joined(separator: ". ")
    }

    /// Formats non-zero visible overlay counts in canonical Legend order for VoiceOver.
    public static func overlayCountsSummary(_ counts: [MapItemOverlayCategory: Int]) -> String {
        var segments: [String] = []
        for category in MapItemOverlayCategory.allCases {
            guard let count = counts[category], count > 0 else { continue }
            switch category {
            case .people:
                segments.append("\(count) people")
            case .infohubs:
                segments.append(count == 1 ? "1 infohub" : "\(count) infohubs")
            case .landForSale:
                segments.append(count == 1 ? "1 land parcel for sale" : "\(count) land parcels for sale")
            case .generalEvents:
                segments.append(count == 1 ? "1 General event" : "\(count) General events")
            case .moderateEvents:
                segments.append(count == 1 ? "1 Moderate event" : "\(count) Moderate events")
            case .adultEvents:
                segments.append(count == 1 ? "1 Adult event" : "\(count) Adult events")
            }
        }
        return segments.joined(separator: ", ")
    }

    /// Spoken summary for a tapped map selection (region name, rating, local position).
    public static func selectionSummary(_ selection: MapTapResult) -> String {
        switch selection {
        case .onlineRegion(_, _, let localX, let localY, let regionName, let access, _):
            let rating = MapSearchTeleportPolicy.ratingName(access: access)
            return "Selected region \(regionName), rated \(rating), landing point \(Int(localX)) east, \(Int(localY)) north"
        case .offlineWater:
            return "Selected open water or offline area, teleport unavailable"
        }
    }
}
