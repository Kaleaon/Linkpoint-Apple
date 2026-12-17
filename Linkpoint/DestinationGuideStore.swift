// DestinationGuideStore.swift — Live Second Life & OpenSim Destination Guide
// store, defensive feed/directory parser, and bounded foreground-only thumbnail
// loader.
//
// Strict grid isolation:
// - Second Life feeds and the 6 curated Second Life fallback places are ONLY
//   served on `agni` and `aditi`.
// - OpenSim, Local Region, and custom grids query their own `/get_grid_info`
//   destination directory URL (when configured) and/or
//   `TeleportStore.directorySearchHandler` (`.places`) and NEVER leak Second
//   Life venues.
//
// All HTTP fetches route through `EndpointPolicySessionHolder` with
// `HttpResponseCapPolicy` byte caps, and cancel on view disappear or when the
// app leaves `.active`.

import Foundation
import Observation
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
#if canImport(FoundationXML)
    import FoundationXML
#endif
#if canImport(UIKit)
    import UIKit
#elseif canImport(AppKit)
    import AppKit
#endif

// MARK: - GridInfo XML Destination Extractor Delegate

final class GridInfoDestinationXMLDelegate: NSObject, XMLParserDelegate {
    private static let destinationTagNames: Set<String> = [
        "destination_guide",
        "destinationguide",
        "destinations",
        "destination_url",
    ]

    private(set) var sawGridInfoRoot = false
    private(set) var extractedURL: String?
    private var inDestinationElement = false
    private var currentText = ""

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        let lower = elementName.lowercased()
        if lower == "gridinfo" {
            sawGridInfoRoot = true
        } else if sawGridInfoRoot && extractedURL == nil && Self.destinationTagNames.contains(lower) {
            inDestinationElement = true
            currentText = ""
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if inDestinationElement {
            currentText += string
        }
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        if inDestinationElement && Self.destinationTagNames.contains(elementName.lowercased()) {
            inDestinationElement = false
            let candidate = currentText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !candidate.isEmpty {
                extractedURL = candidate
            }
            currentText = ""
        }
    }
}

// MARK: - Feed JSON & Directory Places Parser

public enum DestinationGuideFeedError: Error, Equatable, Sendable {
    case invalidJSON
    case emptyFeed
}

/// Pure, defensive parser for live Destination Guide JSON feeds and OpenSim
/// directory place results.
public enum DestinationGuideFeedParser {
    /// Parses a live Destination Guide JSON payload into grid-tagged items and
    /// ordered category names. Accepts categorized objects, wrapped arrays,
    /// top-level arrays, or category-keyed dictionaries.
    public static func parseFeedJSON(
        _ data: Data,
        gridKey: String
    ) throws -> (items: [DestinationGuideItem], categories: [String]) {
        guard !data.isEmpty else {
            throw DestinationGuideFeedError.emptyFeed
        }
        let rawObject: Any
        do {
            rawObject = try JSONSerialization.jsonObject(with: data, options: [])
        } catch {
            throw DestinationGuideFeedError.invalidJSON
        }

        let normalizedGrid = DestinationGuideCatalog.normalizedGridKey(gridKey)
        var items: [DestinationGuideItem] = []
        var categories: [String] = []
        var seenCategories: Set<String> = []
        var seenIDs: Set<String> = []

        func recordCategory(_ name: String) {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, seenCategories.insert(trimmed).inserted {
                categories.append(trimmed)
            }
        }

        func appendEntry(_ dict: [String: Any], defaultCategory: String?) {
            guard let item = parseDestinationObject(
                dict,
                defaultCategory: defaultCategory,
                gridKey: normalizedGrid
            ) else {
                return
            }
            if seenIDs.insert(item.id).inserted {
                items.append(item)
                recordCategory(item.category)
            }
        }

        if let array = rawObject as? [[String: Any]] {
            for entry in array {
                appendEntry(entry, defaultCategory: nil)
            }
        } else if let root = rawObject as? [String: Any] {
            if let categoryList = root["categories"] as? [[String: Any]] {
                for categoryDict in categoryList {
                    let categoryName = firstNonEmptyString(in: categoryDict, keys: ["name", "title", "category"]) ?? "Featured"
                    let entries = extractEntryArray(from: categoryDict)
                    for entry in entries {
                        appendEntry(entry, defaultCategory: categoryName)
                    }
                }
            } else if let directEntries = extractEntryArrayIfPresent(from: root) {
                for entry in directEntries {
                    appendEntry(entry, defaultCategory: nil)
                }
            } else {
                for key in root.keys.sorted() {
                    if let entries = root[key] as? [[String: Any]] {
                        for entry in entries {
                            appendEntry(entry, defaultCategory: key)
                        }
                    } else if let nested = root[key] as? [String: Any] {
                        let catName = firstNonEmptyString(in: nested, keys: ["name", "title"]) ?? key
                        for entry in extractEntryArray(from: nested) {
                            appendEntry(entry, defaultCategory: catName)
                        }
                    }
                }
            }
        } else {
            throw DestinationGuideFeedError.invalidJSON
        }

        guard !items.isEmpty else {
            throw DestinationGuideFeedError.emptyFeed
        }
        return (items: items, categories: categories)
    }

    /// Maps OpenSim / custom grid directory `GridSearchPlaceResult` entries into
    /// grid-scoped `DestinationGuideItem` cards sorted by popularity.
    public static func mapDirectoryPlaces(
        _ places: [GridSearchPlaceResult],
        gridKey: String
    ) -> [DestinationGuideItem] {
        let normalizedGrid = DestinationGuideCatalog.normalizedGridKey(gridKey)
        var seenIDs: Set<String> = []
        var mapped: [DestinationGuideItem] = []

        for place in places {
            let trimmedName = place.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let trimmedSim = place.simName.trimmingCharacters(in: .whitespacesAndNewlines)
            let displayName = trimmedName.isEmpty ? trimmedSim : trimmedName
            guard !displayName.isEmpty else { continue }

            let coords = place.directoryCoords
            let slurl: String
            if !trimmedSim.isEmpty {
                let x = clampedRoundedCoordinate(Double(coords.localX), upper: 255)
                let y = clampedRoundedCoordinate(Double(coords.localY), upper: 255)
                let z = clampedRoundedCoordinate(Double(coords.localZ), upper: 4095)
                slurl = "\(trimmedSim)/\(x)/\(y)/\(z)"
            } else {
                slurl = ""
            }

            let rawID = place.id.trimmingCharacters(in: .whitespacesAndNewlines)
            let itemID = "dir-\(normalizedGrid)-\(rawID.isEmpty ? displayName.lowercased() : rawID)"
            guard seenIDs.insert(itemID).inserted else { continue }

            // Wire dwell is a Float32: infinity must saturate, not trap.
            let visitors = place.dwell > 0
                ? saturatingRoundedCount(Double(place.dwell)) : nil
            let summary = place.description.trimmingCharacters(in: .whitespacesAndNewlines)

            mapped.append(
                DestinationGuideItem(
                    id: itemID,
                    name: displayName,
                    category: "Popular Places",
                    summary: summary,
                    slurl: slurl,
                    maturity: coords.maturityLabel,
                    thumbnailURL: nil,
                    visitorCount: visitors,
                    regionName: trimmedSim.isEmpty ? nil : trimmedSim,
                    gridKey: normalizedGrid
                )
            )
        }

        return mapped.sorted { lhs, rhs in
            let leftCount = lhs.visitorCount ?? 0
            let rightCount = rhs.visitorCount ?? 0
            if leftCount != rightCount {
                return leftCount > rightCount
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    // MARK: - Private JSON Helpers

    private static func extractEntryArrayIfPresent(from dict: [String: Any]) -> [[String: Any]]? {
        for key in ["destinations", "places", "items", "results", "entries"] {
            if let array = dict[key] as? [[String: Any]] {
                return array
            }
        }
        return nil
    }

    private static func extractEntryArray(from dict: [String: Any]) -> [[String: Any]] {
        extractEntryArrayIfPresent(from: dict) ?? []
    }

    private static func parseDestinationObject(
        _ dict: [String: Any],
        defaultCategory: String?,
        gridKey: String
    ) -> DestinationGuideItem? {
        guard let name = firstNonEmptyString(in: dict, keys: ["name", "title"]) else {
            return nil
        }

        let category = firstNonEmptyString(
            in: dict,
            keys: ["category", "category_name", "section"]
        ) ?? defaultCategory ?? "Featured"

        let summary = firstNonEmptyString(
            in: dict,
            keys: ["summary", "description", "tagline", "excerpt"]
        ) ?? ""

        let regionName = firstNonEmptyString(
            in: dict,
            keys: ["region_name", "regionName", "region", "sim_name", "simName"]
        )

        let slurl = resolveSlurl(from: dict, regionName: regionName, gridKey: gridKey)

        let maturity = firstNonEmptyString(
            in: dict,
            keys: ["maturity", "rating", "access", "maturity_rating"]
        ) ?? DestinationGuideMaturity.general.rawValue

        let rawThumb = firstNonEmptyString(
            in: dict,
            keys: ["thumbnail_url", "thumbnailURL", "image_url", "imageURL", "image", "snapshot_url"]
        )
        let thumbnailURL = sanitizeOptionalHTTPURL(rawThumb)

        let visitorCount = extractVisitorCount(from: dict)

        let rawID = firstNonEmptyString(in: dict, keys: ["id", "uuid", "slug"])
            ?? intString(in: dict, keys: ["id"])
            ?? "\(gridKey)-\(category)-\(name)-\(slurl)".lowercased()

        return DestinationGuideItem(
            id: rawID,
            name: name,
            category: category,
            summary: summary,
            slurl: slurl,
            maturity: maturity,
            thumbnailURL: thumbnailURL,
            visitorCount: visitorCount,
            regionName: regionName,
            gridKey: gridKey
        )
    }

    private static func resolveSlurl(
        from dict: [String: Any],
        regionName: String?,
        gridKey: String
    ) -> String {
        if let explicit = firstNonEmptyString(
            in: dict,
            keys: ["slurl", "teleport_url", "teleportURL", "url"]
        ) {
            return explicit
        }
        guard let regionName, !regionName.isEmpty else {
            return ""
        }
        let x = extractCoordinate(
            in: dict, keys: ["x", "local_x", "pos_x"], defaultValue: 128, upper: 255)
        let y = extractCoordinate(
            in: dict, keys: ["y", "local_y", "pos_y"], defaultValue: 128, upper: 255)
        let z = extractCoordinate(
            in: dict, keys: ["z", "local_z", "pos_z"], defaultValue: 25, upper: 4095)
        if DestinationGuideCatalog.isSecondLifeGrid(gridKey) {
            let encoded = regionName.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? regionName
            return "secondlife://\(encoded)/\(x)/\(y)/\(z)"
        }
        return "\(regionName)/\(x)/\(y)/\(z)"
    }

    /// Rounds a feed/directory-supplied coordinate into
    /// `0...upper` before the `Int` conversion, which traps on
    /// NaN/infinity/out-of-range server values (JSON numbers
    /// like 1e30, strings like "inf"). NaN keeps the caller's
    /// fallback: it carries no position information.
    private static func clampedRoundedCoordinate(
        _ value: Double,
        upper: Double,
        fallback: Int = 0
    ) -> Int {
        guard !value.isNaN else { return fallback }
        return Int(min(max(value.rounded(), 0), upper))
    }

    /// Saturating visitor/dwell count: negative and NaN are
    /// absent, infinity and out-of-range magnitudes saturate
    /// at `Int.max` instead of trapping in `Int(...)`.
    private static func saturatingRoundedCount(_ value: Double) -> Int? {
        guard value >= 0 else { return nil }
        guard value.isFinite else { return Int.max }
        return Int(exactly: value.rounded()) ?? Int.max
    }

    /// JSON booleans bridge to NSNumber/Int/Double (`true`
    /// reads as 1); they carry no count or position, so feed
    /// extraction treats them as absent and a later valid key
    /// can still win. CF type identity distinguishes booleans
    /// from genuine 0/1 numbers (session 1463, service side).
    private static func isBooleanValue(_ raw: Any?) -> Bool {
        guard let number = raw as? NSNumber else { return false }
        return CFGetTypeID(number) == CFBooleanGetTypeID()
    }

    private static func extractCoordinate(
        in dict: [String: Any],
        keys: [String],
        defaultValue: Int,
        upper: Double
    ) -> Int {
        for key in keys {
            if isBooleanValue(dict[key]) { continue }
            if let value = dict[key] as? Int {
                return min(max(value, 0), Int(upper))
            }
            if let value = dict[key] as? Double {
                return clampedRoundedCoordinate(
                    value, upper: upper, fallback: defaultValue)
            }
            if let value = dict[key] as? String, let parsed = Double(value.trimmingCharacters(in: .whitespacesAndNewlines)) {
                return clampedRoundedCoordinate(
                    parsed, upper: upper, fallback: defaultValue)
            }
        }
        return defaultValue
    }

    private static func extractVisitorCount(from dict: [String: Any]) -> Int? {
        for key in ["visitor_count", "visitorCount", "visitors", "agents", "agent_count", "traffic", "dwell"] {
            if isBooleanValue(dict[key]) { continue }
            if let value = dict[key] as? Int {
                return value >= 0 ? value : nil
            }
            if let value = dict[key] as? Double {
                return saturatingRoundedCount(value)
            }
            if let value = dict[key] as? String,
               let parsed = Int(value.trimmingCharacters(in: .whitespacesAndNewlines)) {
                return parsed >= 0 ? parsed : nil
            }
        }
        return nil
    }

    private static func sanitizeOptionalHTTPURL(_ raw: String?) -> String? {
        guard let raw else { return nil }
        guard let url = try? EndpointSecurityPolicy.parseHttpUrl(raw) else {
            return nil
        }
        return url.absoluteString
    }

    private static func firstNonEmptyString(in dict: [String: Any], keys: [String]) -> String? {
        for key in keys {
            if let raw = dict[key] as? String {
                let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    return trimmed
                }
            }
        }
        return nil
    }

    private static func intString(in dict: [String: Any], keys: [String]) -> String? {
        for key in keys {
            if isBooleanValue(dict[key]) { continue }
            if let value = dict[key] as? Int {
                return String(value)
            }
        }
        return nil
    }
}

// MARK: - Foreground-Only Bounded Thumbnail Loader

/// Bounded, foreground-only Destination Guide thumbnail loader modeled on
/// `MapTileLoader`. Caches thumbnail bytes in `MapTileLRUCache`, tracks failed
/// URLs in a bounded negative cache, routes all fetches through
/// `EndpointPolicySessionHolder` + `HttpResponseCapPolicy`, and cancels in-flight
/// work on view disappear or app backgrounding.
@MainActor
@Observable
final class DestinationThumbnailLoader {
    typealias ThumbnailFetcher = @Sendable (URL) async throws -> Data

    nonisolated static let defaultMaxEntries = 96
    nonisolated static let defaultMaxFailedEntries = 192
    nonisolated static let defaultMaxConcurrentFetches = 4

    private struct ActiveTask {
        let id: UInt64
        let task: Task<Void, Never>
    }

    private struct PendingRequest {
        let key: String
        let url: URL
    }

    /// Incremented whenever a thumbnail finishes loading or on clear so SwiftUI
    /// cards re-render newly arrived imagery.
    private(set) var revision: Int = 0

    let maxConcurrentFetches: Int

    @ObservationIgnored private let cache: MapTileLRUCache<Data>
    @ObservationIgnored private let failedCache: MapTileLRUCache<Bool>
    @ObservationIgnored private let sessionHolder: EndpointPolicySessionHolder
    @ObservationIgnored private let customFetcher: ThumbnailFetcher?
    @ObservationIgnored private var inFlight: [String: ActiveTask] = [:]
    @ObservationIgnored private var pendingQueue: [PendingRequest] = []
    @ObservationIgnored private var pendingKeys: Set<String> = []
    @ObservationIgnored private var nextTaskID: UInt64 = 0
    @ObservationIgnored private(set) var isPaused: Bool = false

    var endpointSecurityPolicy: EndpointSecurityPolicy {
        sessionHolder.currentPolicy
    }

    var cachedCount: Int { cache.size() }
    var failedCachedCount: Int { failedCache.size() }
    var inFlightCount: Int { inFlight.count }
    var pendingCount: Int { pendingQueue.count }

    init(
        maxEntries: Int = DestinationThumbnailLoader.defaultMaxEntries,
        maxFailedEntries: Int = DestinationThumbnailLoader.defaultMaxFailedEntries,
        maxConcurrentFetches: Int = DestinationThumbnailLoader.defaultMaxConcurrentFetches,
        endpointSecurityPolicy: EndpointSecurityPolicy = .publicOnly,
        fetcher: ThumbnailFetcher? = nil
    ) {
        self.cache = MapTileLRUCache<Data>(maxEntries: max(1, maxEntries))
        self.failedCache = MapTileLRUCache<Bool>(maxEntries: max(1, maxFailedEntries))
        self.maxConcurrentFetches = max(1, maxConcurrentFetches)
        self.sessionHolder = EndpointPolicySessionHolder(
            policy: endpointSecurityPolicy,
            timeoutIntervalForRequest: 12,
            timeoutIntervalForResource: 20
        )
        self.customFetcher = fetcher
    }

    static func makeDefaultFetcher(sessionHolder: EndpointPolicySessionHolder) -> ThumbnailFetcher {
        { url in
            let (data, response) = try await sessionHolder.boundedData(
                from: url,
                maxResponseBytes: HttpResponseCapPolicy.maxTextureResponseBytes
            )
            if let http = response as? HTTPURLResponse, !(200 ... 299).contains(http.statusCode) {
                throw URLError(.badServerResponse)
            }
            guard !data.isEmpty else { throw URLError(.zeroByteResource) }
            return data
        }
    }

    func updateEndpointSecurityPolicy(_ policy: EndpointSecurityPolicy) {
        guard policy != sessionHolder.currentPolicy else { return }
        cancelAllInFlight()
        cache.clear()
        failedCache.clear()
        sessionHolder.updatePolicy(policy)
        revision &+= 1
    }

    func cachedData(for urlString: String?) -> Data? {
        guard let key = normalizedKey(urlString) else { return nil }
        return cache.get(key)
    }

    #if canImport(UIKit) || canImport(AppKit)
        func cachedImage(for urlString: String?) -> PlatformImage? {
            guard let data = cachedData(for: urlString) else { return nil }
            return PlatformImage(data: data)
        }
    #endif

    @discardableResult
    func requestThumbnail(urlString: String?) -> Task<Void, Never>? {
        guard !isPaused,
              let key = normalizedKey(urlString),
              let url = try? endpointSecurityPolicy.validateUrl(key) else {
            return nil
        }
        if cache.get(key) != nil || failedCache.get(key) != nil {
            return nil
        }
        if let existing = inFlight[key] {
            return existing.task
        }
        if pendingKeys.contains(key) {
            return nil
        }
        if inFlight.count < maxConcurrentFetches {
            return startFetch(key: key, url: url)
        }
        pendingQueue.append(PendingRequest(key: key, url: url))
        pendingKeys.insert(key)
        return nil
    }

    func pauseAndCancelInFlight() {
        isPaused = true
        cancelAllInFlight()
    }

    func resume() {
        isPaused = false
    }

    func cancelAllInFlight() {
        for active in inFlight.values {
            active.task.cancel()
        }
        inFlight.removeAll()
        pendingQueue.removeAll()
        pendingKeys.removeAll()
    }

    func clear() {
        cancelAllInFlight()
        cache.clear()
        failedCache.clear()
        sessionHolder.resetAndInvalidate(policy: endpointSecurityPolicy)
        revision &+= 1
    }

    private func normalizedKey(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    private func drainPendingQueue() {
        guard !isPaused else { return }
        while inFlight.count < maxConcurrentFetches, !pendingQueue.isEmpty {
            let next = pendingQueue.removeFirst()
            pendingKeys.remove(next.key)
            if cache.get(next.key) != nil || failedCache.get(next.key) != nil || inFlight[next.key] != nil {
                continue
            }
            startFetch(key: next.key, url: next.url)
        }
    }

    @discardableResult
    private func startFetch(key: String, url: URL) -> Task<Void, Never> {
        nextTaskID &+= 1
        let taskID = nextTaskID
        let fetcher = customFetcher ?? Self.makeDefaultFetcher(sessionHolder: sessionHolder)
        let task = Task { @MainActor [weak self] in
            defer {
                if let self {
                    if self.inFlight[key]?.id == taskID {
                        self.inFlight.removeValue(forKey: key)
                    }
                    self.drainPendingQueue()
                }
            }
            do {
                let data = try await fetcher(url)
                guard !Task.isCancelled, let self else { return }
                self.cache.put(key, data)
                self.revision &+= 1
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, let self else { return }
                if let urlError = error as? URLError, urlError.code == .cancelled {
                    return
                }
                self.failedCache.put(key, true)
            }
        }
        inFlight[key] = ActiveTask(id: taskID, task: task)
        return task
    }
}

// MARK: - Live Destination Guide Store

/// Grid-aware `@MainActor @Observable` store for live Second Life and OpenSim
/// Destination Guide feeds with TTL caching, local filtering, pull-to-refresh,
/// and offline fallback.
@MainActor
@Observable
final class DestinationGuideStore {
    typealias FeedFetcher = @Sendable (URL, Int) async throws -> Data
    typealias DirectorySearchClosure = (GridSearchTab, String, @escaping (Result<GridSearchResultsPage, Error>) -> Void) -> Void

    nonisolated static let defaultSecondLifeFeedURL = URL(string: "https://secondlife.com/destinations/json")!
    nonisolated static let defaultCacheTTL: TimeInterval = 300

    private struct CachedFeed {
        let items: [DestinationGuideItem]
        let categories: [String]
        let fetchedAt: Date
    }

    private(set) var items: [DestinationGuideItem] = []
    private(set) var categories: [String] = []
    private(set) var isLoading: Bool = false
    private(set) var isUsingFallback: Bool = false
    private(set) var isUsingCachedData: Bool = false
    private(set) var statusMessage: String?
    private(set) var activeGridKey: String = ""
    private(set) var lastUpdatedAt: Date?

    var searchQuery: String = ""
    var selectedCategory: String = DestinationGuideCatalog.allCategoriesKey
    var selectedMaturities: Set<DestinationGuideMaturity> = Set(DestinationGuideMaturity.allCases)

    var availableCategories: [String] {
        [DestinationGuideCatalog.allCategoriesKey] + categories
    }

    var filteredItems: [DestinationGuideItem] {
        DestinationGuideCatalog.filter(
            items: items,
            category: selectedCategory,
            allowedMaturities: selectedMaturities,
            searchQuery: searchQuery
        )
    }

    var endpointSecurityPolicy: EndpointSecurityPolicy {
        sessionHolder.currentPolicy
    }

    @ObservationIgnored private let sessionHolder: EndpointPolicySessionHolder
    @ObservationIgnored private let secondLifeFeedURL: URL
    @ObservationIgnored private let cacheTTL: TimeInterval
    @ObservationIgnored private let clock: () -> Date
    @ObservationIgnored private let customFetcher: FeedFetcher?
    @ObservationIgnored private var cacheByGridKey: [String: CachedFeed] = [:]
    @ObservationIgnored private var activeLoadTask: Task<Void, Never>?
    @ObservationIgnored private var loadGeneration: UInt64 = 0

    init(
        endpointSecurityPolicy: EndpointSecurityPolicy = .publicOnly,
        secondLifeFeedURL: URL = DestinationGuideStore.defaultSecondLifeFeedURL,
        cacheTTL: TimeInterval = DestinationGuideStore.defaultCacheTTL,
        clock: @escaping () -> Date = Date.init,
        feedFetcher: FeedFetcher? = nil
    ) {
        self.sessionHolder = EndpointPolicySessionHolder(
            policy: endpointSecurityPolicy,
            timeoutIntervalForRequest: 12,
            timeoutIntervalForResource: 20
        )
        self.secondLifeFeedURL = secondLifeFeedURL
        self.cacheTTL = max(0, cacheTTL)
        self.clock = clock
        self.customFetcher = feedFetcher
    }

    func updateEndpointSecurityPolicy(_ policy: EndpointSecurityPolicy) {
        guard policy != sessionHolder.currentPolicy else { return }
        cancelPendingFetch()
        sessionHolder.updatePolicy(policy)
    }

    func toggleMaturity(_ maturity: DestinationGuideMaturity) {
        if selectedMaturities.contains(maturity) {
            if selectedMaturities.count > 1 {
                selectedMaturities.remove(maturity)
            }
        } else {
            selectedMaturities.insert(maturity)
        }
    }

    func cancelPendingFetch() {
        loadGeneration &+= 1
        activeLoadTask?.cancel()
        activeLoadTask = nil
        isLoading = false
    }

    func clear() {
        cancelPendingFetch()
        cacheByGridKey.removeAll()
        items = []
        categories = []
        isUsingFallback = false
        isUsingCachedData = false
        statusMessage = nil
        activeGridKey = ""
        lastUpdatedAt = nil
        selectedCategory = DestinationGuideCatalog.allCategoriesKey
        searchQuery = ""
        sessionHolder.resetAndInvalidate(policy: endpointSecurityPolicy)
    }

    /// Loads destinations for `gridKey`, serving valid TTL cache when available
    /// unless `forceRefresh` is true. Enforces strict grid isolation.
    func load(
        gridKey: String,
        customCatalog: [DestinationGuideItem] = [],
        gridLoginURL: String? = nil,
        explicitDirectoryURL: String? = nil,
        directorySearchHandler: DirectorySearchClosure? = nil,
        forceRefresh: Bool = false
    ) async {
        let normalizedGrid = DestinationGuideCatalog.normalizedGridKey(gridKey)
        let gridChanged = normalizedGrid != activeGridKey
        if gridChanged {
            selectedCategory = DestinationGuideCatalog.allCategoriesKey
            searchQuery = ""
            items = []
            categories = []
            isUsingFallback = false
            isUsingCachedData = false
            statusMessage = nil
            lastUpdatedAt = nil
        }
        activeGridKey = normalizedGrid

        if !customCatalog.isEmpty {
            cancelPendingFetch()
            applyLoadedItems(
                customCatalog,
                categories: DestinationGuideCatalog.categories(for: customCatalog),
                fromFallback: false,
                fromCache: false,
                status: nil,
                updatedAt: clock()
            )
            return
        }

        guard !normalizedGrid.isEmpty else {
            cancelPendingFetch()
            applyLoadedItems([], categories: [], fromFallback: false, fromCache: false, status: nil, updatedAt: nil)
            return
        }

        let now = clock()
        if !forceRefresh,
           let cached = cacheByGridKey[normalizedGrid],
           now.timeIntervalSince(cached.fetchedAt) <= cacheTTL {
            applyLoadedItems(
                cached.items,
                categories: cached.categories,
                fromFallback: false,
                fromCache: true,
                status: nil,
                updatedAt: cached.fetchedAt
            )
            return
        }

        cancelPendingFetch()
        loadGeneration &+= 1
        let generation = loadGeneration
        isLoading = true
        statusMessage = nil

        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.performLoad(
                generation: generation,
                normalizedGrid: normalizedGrid,
                gridLoginURL: gridLoginURL,
                explicitDirectoryURL: explicitDirectoryURL,
                directorySearchHandler: directorySearchHandler
            )
        }
        activeLoadTask = task
        await task.value
    }

    func refresh(
        gridKey: String,
        customCatalog: [DestinationGuideItem] = [],
        gridLoginURL: String? = nil,
        explicitDirectoryURL: String? = nil,
        directorySearchHandler: DirectorySearchClosure? = nil
    ) async {
        await load(
            gridKey: gridKey,
            customCatalog: customCatalog,
            gridLoginURL: gridLoginURL,
            explicitDirectoryURL: explicitDirectoryURL,
            directorySearchHandler: directorySearchHandler,
            forceRefresh: true
        )
    }

    // MARK: - Private Load Pipeline

    private func performLoad(
        generation: UInt64,
        normalizedGrid: String,
        gridLoginURL: String?,
        explicitDirectoryURL: String?,
        directorySearchHandler: DirectorySearchClosure?
    ) async {
        defer {
            if loadGeneration == generation {
                isLoading = false
                activeLoadTask = nil
            }
        }

        if DestinationGuideCatalog.isSecondLifeGrid(normalizedGrid) {
            await loadSecondLifeDestinations(generation: generation, normalizedGrid: normalizedGrid)
        } else {
            await loadOpenSimOrCustomDestinations(
                generation: generation,
                normalizedGrid: normalizedGrid,
                gridLoginURL: gridLoginURL,
                explicitDirectoryURL: explicitDirectoryURL,
                directorySearchHandler: directorySearchHandler
            )
        }
    }

    private func loadSecondLifeDestinations(generation: UInt64, normalizedGrid: String) async {
        do {
            let data = try await fetchData(
                from: secondLifeFeedURL,
                maxResponseBytes: HttpResponseCapPolicy.maxGridMetadataBytes
            )
            guard !Task.isCancelled, loadGeneration == generation else { return }
            let parsed: (items: [DestinationGuideItem], categories: [String])
            do {
                parsed = try DestinationGuideFeedParser.parseFeedJSON(data, gridKey: normalizedGrid)
            } catch DestinationGuideFeedError.invalidJSON {
                let htmlItems = DestinationGuideService.parseFeed(data: data).map { item in
                    var tagged = item
                    tagged.gridKey = normalizedGrid
                    return tagged
                }
                guard !htmlItems.isEmpty else {
                    throw DestinationGuideFeedError.invalidJSON
                }
                parsed = (items: htmlItems, categories: DestinationGuideCatalog.categories(for: htmlItems))
            }
            let now = clock()
            cacheByGridKey[normalizedGrid] = CachedFeed(
                items: parsed.items,
                categories: parsed.categories,
                fetchedAt: now
            )
            applyLoadedItems(
                parsed.items,
                categories: parsed.categories,
                fromFallback: false,
                fromCache: false,
                status: nil,
                updatedAt: now
            )
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled, loadGeneration == generation else { return }
            if let urlError = error as? URLError, urlError.code == .cancelled {
                return
            }
            if let cached = cacheByGridKey[normalizedGrid] {
                applyLoadedItems(
                    cached.items,
                    categories: cached.categories,
                    fromFallback: false,
                    fromCache: true,
                    status: "Offline — showing cached destinations.",
                    updatedAt: cached.fetchedAt
                )
            } else {
                let fallback = DestinationGuideCatalog.curatedFallbackDestinations(forGridKey: normalizedGrid)
                applyLoadedItems(
                    fallback,
                    categories: DestinationGuideCatalog.categories(for: fallback),
                    fromFallback: true,
                    fromCache: false,
                    status: "Live guide unavailable — showing curated Second Life destinations.",
                    updatedAt: nil
                )
            }
        }
    }

    private func loadOpenSimOrCustomDestinations(
        generation: UInt64,
        normalizedGrid: String,
        gridLoginURL: String?,
        explicitDirectoryURL: String?,
        directorySearchHandler: DirectorySearchClosure?
    ) async {
        // 1. Try explicit or /get_grid_info-discovered destination directory URL.
        if let feedResult = await fetchGridConfiguredFeed(
            normalizedGrid: normalizedGrid,
            gridLoginURL: gridLoginURL,
            explicitDirectoryURL: explicitDirectoryURL
        ) {
            guard !Task.isCancelled, loadGeneration == generation else { return }
            let now = clock()
            cacheByGridKey[normalizedGrid] = CachedFeed(
                items: feedResult.items,
                categories: feedResult.categories,
                fetchedAt: now
            )
            applyLoadedItems(
                feedResult.items,
                categories: feedResult.categories,
                fromFallback: false,
                fromCache: false,
                status: nil,
                updatedAt: now
            )
            return
        }

        guard !Task.isCancelled, loadGeneration == generation else { return }

        // 2. Query TeleportStore.directorySearchHandler for popular places on this grid.
        if let directorySearchHandler {
            let places = await queryDirectoryPlaces(using: directorySearchHandler)
            guard !Task.isCancelled, loadGeneration == generation else { return }
            let mapped = DestinationGuideFeedParser.mapDirectoryPlaces(places, gridKey: normalizedGrid)
            if !mapped.isEmpty {
                let cats = DestinationGuideCatalog.categories(for: mapped)
                let now = clock()
                cacheByGridKey[normalizedGrid] = CachedFeed(
                    items: mapped,
                    categories: cats,
                    fetchedAt: now
                )
                applyLoadedItems(
                    mapped,
                    categories: cats,
                    fromFallback: false,
                    fromCache: false,
                    status: nil,
                    updatedAt: now
                )
                return
            }
        }

        guard !Task.isCancelled, loadGeneration == generation else { return }

        // 3. Degrade to last grid-scoped cache if present; NEVER leak Second Life items.
        if let cached = cacheByGridKey[normalizedGrid] {
            applyLoadedItems(
                cached.items,
                categories: cached.categories,
                fromFallback: false,
                fromCache: true,
                status: "Offline — showing cached grid places.",
                updatedAt: cached.fetchedAt
            )
        } else {
            applyLoadedItems(
                [],
                categories: [],
                fromFallback: false,
                fromCache: false,
                status: nil,
                updatedAt: nil
            )
        }
    }

    private func fetchGridConfiguredFeed(
        normalizedGrid: String,
        gridLoginURL: String?,
        explicitDirectoryURL: String?
    ) async -> (items: [DestinationGuideItem], categories: [String])? {
        var candidateURLString: String?
        if let explicit = explicitDirectoryURL?.trimmingCharacters(in: .whitespacesAndNewlines),
           !explicit.isEmpty {
            candidateURLString = explicit
        } else if let loginURL = gridLoginURL,
                  let gridInfoURL = LocalRegion.gridInfoURL(fromLoginURL: loginURL) {
            do {
                let xmlData = try await fetchData(
                    from: gridInfoURL,
                    maxResponseBytes: HttpResponseCapPolicy.maxGridInfoResponseBytes
                )
                if let xml = String(data: xmlData, encoding: .utf8) {
                    candidateURLString = LocalRegion.extractDestinationGuideURL(fromGridInfoXML: xml)
                }
            } catch {
                candidateURLString = nil
            }
        }

        guard let rawFeedURL = candidateURLString,
              let feedURL = try? endpointSecurityPolicy.validateUrl(rawFeedURL) else {
            return nil
        }
        do {
            let data = try await fetchData(
                from: feedURL,
                maxResponseBytes: HttpResponseCapPolicy.maxGridMetadataBytes
            )
            return try DestinationGuideFeedParser.parseFeedJSON(data, gridKey: normalizedGrid)
        } catch {
            return nil
        }
    }

    private func queryDirectoryPlaces(
        using handler: DirectorySearchClosure
    ) async -> [GridSearchPlaceResult] {
        await withCheckedContinuation { continuation in
            let lock = NSLock()
            var didResume = false
            func finish(_ places: [GridSearchPlaceResult]) {
                lock.lock()
                let shouldResume = !didResume
                didResume = true
                lock.unlock()
                if shouldResume {
                    continuation.resume(returning: places)
                }
            }

            let timeoutTask = Task {
                try? await Task.sleep(for: .seconds(MapSearchTeleportPolicy.inspectorTimeoutSeconds))
                finish([])
            }

            handler(.places, "") { result in
                timeoutTask.cancel()
                switch result {
                case .success(let page):
                    finish(page.places)
                case .failure:
                    finish([])
                }
            }
        }
    }

    private func fetchData(from url: URL, maxResponseBytes: Int) async throws -> Data {
        try endpointSecurityPolicy.validateUrl(url.absoluteString)
        if let customFetcher {
            return try await customFetcher(url, maxResponseBytes)
        }
        let (data, response) = try await sessionHolder.boundedData(
            from: url,
            maxResponseBytes: maxResponseBytes
        )
        if let http = response as? HTTPURLResponse, !(200 ... 299).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
        return data
    }

    private func applyLoadedItems(
        _ newItems: [DestinationGuideItem],
        categories newCategories: [String],
        fromFallback: Bool,
        fromCache: Bool,
        status: String?,
        updatedAt: Date?
    ) {
        items = newItems
        categories = newCategories
        if selectedCategory != DestinationGuideCatalog.allCategoriesKey,
           !newCategories.contains(selectedCategory) {
            selectedCategory = DestinationGuideCatalog.allCategoriesKey
        }
        isUsingFallback = fromFallback
        isUsingCachedData = fromCache
        statusMessage = status
        lastUpdatedAt = updatedAt
    }
}
