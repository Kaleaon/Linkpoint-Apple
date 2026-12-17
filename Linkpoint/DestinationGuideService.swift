// DestinationGuideService.swift — Live Second Life Destination Guide fetcher
// with SSRF-guarded HTTPS transport, in-memory TTL caching, and offline fallback.

import Foundation
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// Indicates where a `DestinationGuideFetchResult` originated.
public enum DestinationGuideSource: Equatable, Sendable {
    /// Fetched live from the Second Life Destination Guide endpoint (or served from live cache).
    case live
    /// Fell back to `DestinationGuideCatalog.secondLifeCuratedDestinations` after a network or parse failure.
    case offlineFallback
    /// Supplied directly via an explicit `customCatalog`.
    case custom
    /// Grid does not support a Destination Guide catalog (e.g. OpenSim, Local Region, custom grid).
    case unavailable
}

/// Result returned by `DestinationGuideService.fetchDestinations(forGridKey:customCatalog:forceRefresh:)`.
public struct DestinationGuideFetchResult: Equatable, Sendable {
    public let items: [DestinationGuideItem]
    public let categories: [String]
    public let source: DestinationGuideSource

    public init(
        items: [DestinationGuideItem],
        categories: [String],
        source: DestinationGuideSource
    ) {
        self.items = items
        self.categories = categories
        self.source = source
    }

    public var isOfflineFallback: Bool {
        source == .offlineFallback
    }
}

/// Async closure used by `DestinationGuideService` to fetch raw feed bytes.
public typealias DestinationGuideDataFetcher = @Sendable (URL) async throws -> (Data, URLResponse)

/// Clock closure used by `DestinationGuideService` for deterministic TTL expiration tests.
public typealias DestinationGuideClock = @Sendable () -> Date

/// Fetches live Second Life Destination Guide categories and entries over HTTPS
/// using `EndpointPolicySessionHolder(policy: .publicOnly)` with in-memory
/// per-grid TTL caching and automatic fallback to `DestinationGuideCatalog.secondLifeCuratedDestinations`.
public actor DestinationGuideService {
    public static let shared = DestinationGuideService()

    public static let defaultFeedURL: URL = {
        guard let url = URL(string: "https://secondlife.com/destinations") else {
            preconditionFailure("Invalid default Destination Guide URL")
        }
        return url
    }()

    public static let defaultCacheTTL: TimeInterval = 300
    public static let maxResponseBytes: Int = 2 * 1024 * 1024

    /// Upper bound on parsed feed entries. The byte cap alone
    /// still admits tens of thousands of minimal entries from a
    /// hostile or broken feed; the guide UI never needs more.
    public static let maxFeedItems: Int = 1000

    private struct CacheEntry {
        let result: DestinationGuideFetchResult
        let fetchedAt: Date
    }

    private let feedURL: URL
    private let cacheTTL: TimeInterval
    private let sessionHolder: EndpointPolicySessionHolder?
    private let fetcher: DestinationGuideDataFetcher
    private let clock: DestinationGuideClock
    private var cache: [String: CacheEntry] = [:]

    public init(
        feedURL: URL = DestinationGuideService.defaultFeedURL,
        cacheTTL: TimeInterval = DestinationGuideService.defaultCacheTTL,
        fetcher: DestinationGuideDataFetcher? = nil,
        clock: @escaping DestinationGuideClock = { Date() }
    ) {
        self.feedURL = feedURL
        self.cacheTTL = max(0, cacheTTL)
        self.clock = clock
        if let fetcher {
            self.sessionHolder = nil
            self.fetcher = fetcher
        } else {
            let holder = EndpointPolicySessionHolder(
                policy: .publicOnly,
                timeoutIntervalForRequest: 15,
                timeoutIntervalForResource: 20
            )
            self.sessionHolder = holder
            self.fetcher = { url in
                try await holder.boundedData(
                    from: url,
                    maxResponseBytes: DestinationGuideService.maxResponseBytes
                )
            }
        }
    }

    /// Fetches Destination Guide items for `gridKey`.
    /// - Custom catalogs return immediately without network I/O.
    /// - Non-Second Life grids return `.unavailable` without network I/O.
    /// - Second Life grids (`agni` / `aditi`) serve from per-grid TTL cache unless
    ///   `forceRefresh` is true, and fall back to `DestinationGuideCatalog.secondLifeCuratedDestinations`
    ///   on HTTP, transport, or parse failure.
    public func fetchDestinations(
        forGridKey gridKey: String?,
        customCatalog: [DestinationGuideItem] = [],
        forceRefresh: Bool = false
    ) async -> DestinationGuideFetchResult {
        if !customCatalog.isEmpty {
            return DestinationGuideFetchResult(
                items: customCatalog,
                categories: DestinationGuideCatalog.categories(in: customCatalog),
                source: .custom
            )
        }

        guard let normalizedKey = Self.normalizedSecondLifeGridKey(gridKey) else {
            return DestinationGuideFetchResult(items: [], categories: [], source: .unavailable)
        }

        let now = clock()
        if !forceRefresh,
           let cached = cache[normalizedKey],
           now.timeIntervalSince(cached.fetchedAt) < cacheTTL {
            return cached.result
        }

        do {
            try EndpointSecurityPolicy.publicOnly.validateUrl(feedURL.absoluteString)
            let (data, response) = try await fetcher(feedURL)
            guard !Task.isCancelled else {
                return Self.offlineFallbackResult()
            }
            if let httpResponse = response as? HTTPURLResponse,
               !(200 ... 299).contains(httpResponse.statusCode) {
                return Self.offlineFallbackResult()
            }
            let parsed = Self.parseFeed(data: data)
            guard !parsed.isEmpty else {
                return Self.offlineFallbackResult()
            }
            let result = DestinationGuideFetchResult(
                items: parsed,
                categories: DestinationGuideCatalog.categories(in: parsed),
                source: .live
            )
            cache[normalizedKey] = CacheEntry(result: result, fetchedAt: clock())
            return result
        } catch {
            return Self.offlineFallbackResult()
        }
    }

    /// Clears all in-memory cached feeds.
    public func clearCache() {
        cache.removeAll()
    }

    // MARK: - Helpers & Parsing

    private static func normalizedSecondLifeGridKey(_ gridKey: String?) -> String? {
        guard let normalized = gridKey?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !normalized.isEmpty,
              DestinationGuideCatalog.secondLifeGridKeys.contains(normalized) else {
            return nil
        }
        return normalized
    }

    private static func offlineFallbackResult() -> DestinationGuideFetchResult {
        let items = DestinationGuideCatalog.secondLifeCuratedDestinations
        return DestinationGuideFetchResult(
            items: items,
            categories: DestinationGuideCatalog.categories(in: items),
            source: .offlineFallback
        )
    }

    /// Validates that a thumbnail URL string is a public HTTPS URL.
    /// Rejects HTTP, non-HTTPS schemes, empty hosts, loopback, and private/LAN targets.
    public static func validatedThumbnailURL(_ rawValue: String?) -> URL? {
        guard let trimmed = rawValue?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty,
              let url = URL(string: trimmed),
              url.scheme?.lowercased() == "https",
              let host = url.host,
              !host.isEmpty else {
            return nil
        }
        do {
            try EndpointSecurityPolicy.publicOnly.validateUrl(url.absoluteString)
            return url
        } catch {
            return nil
        }
    }

    /// Parses a live Destination Guide payload (JSON or HTML fallback), dropping
    /// any malformed entries that fail `SlurlParser.parse` and stripping non-HTTPS
    /// or non-public thumbnail URLs.
    public static func parseFeed(data: Data) -> [DestinationGuideItem] {
        guard !data.isEmpty else { return [] }
        if let jsonItems = parseJSONFeed(data: data), !jsonItems.isEmpty {
            return jsonItems
        }
        if let html = String(data: data, encoding: .utf8) {
            return parseHTMLFallback(html)
        }
        return []
    }

    private static func parseJSONFeed(data: Data) -> [DestinationGuideItem]? {
        guard let root = try? JSONSerialization.jsonObject(with: data, options: []) else {
            return nil
        }

        var collected: [DestinationGuideItem] = []
        var seenIDs: Set<String> = []

        if let array = root as? [[String: Any]] {
            appendEntries(array, defaultCategory: nil, into: &collected, seenIDs: &seenIDs)
            return collected
        }

        guard let object = root as? [String: Any] else {
            return nil
        }

        if let categories = object["categories"] as? [[String: Any]] {
            for categoryDict in categories {
                let categoryName = firstNonEmptyString(in: categoryDict, keys: ["name", "title", "category"])
                let nestedEntries = (categoryDict["destinations"] as? [[String: Any]])
                    ?? (categoryDict["items"] as? [[String: Any]])
                    ?? (categoryDict["entries"] as? [[String: Any]])
                    ?? []
                appendEntries(
                    nestedEntries,
                    defaultCategory: categoryName,
                    into: &collected,
                    seenIDs: &seenIDs
                )
            }
        }

        let topLevelEntries = (object["destinations"] as? [[String: Any]])
            ?? (object["items"] as? [[String: Any]])
            ?? (object["entries"] as? [[String: Any]])
        if let topLevelEntries {
            appendEntries(topLevelEntries, defaultCategory: nil, into: &collected, seenIDs: &seenIDs)
        }

        return collected
    }

    private static func appendEntries(
        _ entries: [[String: Any]],
        defaultCategory: String?,
        into collected: inout [DestinationGuideItem],
        seenIDs: inout Set<String>
    ) {
        for dict in entries {
            guard collected.count < maxFeedItems else { return }
            guard let item = decodeJSONEntry(dict, defaultCategory: defaultCategory) else {
                continue
            }
            if seenIDs.insert(item.id).inserted {
                collected.append(item)
            }
        }
    }

    private static func decodeJSONEntry(
        _ dict: [String: Any],
        defaultCategory: String?
    ) -> DestinationGuideItem? {
        guard let name = firstNonEmptyString(in: dict, keys: ["name", "title"]),
              let slurl = firstNonEmptyString(in: dict, keys: ["slurl", "teleport_url", "teleportUrl", "url"]),
              SlurlParser.parse(slurl) != nil else {
            return nil
        }

        let category = firstNonEmptyString(in: dict, keys: ["category", "category_name", "categoryName"])
            ?? defaultCategory
            ?? "Featured"
        let summary = firstNonEmptyString(in: dict, keys: ["summary", "description", "excerpt"]) ?? ""
        let maturity = firstNonEmptyString(in: dict, keys: ["maturity", "rating"]) ?? "General"
        let rawThumbnail = firstNonEmptyString(
            in: dict,
            keys: ["thumbnail_url", "thumbnailUrl", "thumbnail", "image_url", "imageUrl", "image", "img"]
        )
        let thumbnailURL = validatedThumbnailURL(rawThumbnail)
        let trafficCount = extractTrafficCount(in: dict)
        let identifier = firstNonEmptyString(in: dict, keys: ["id", "slug", "uuid"])
            ?? "\(category.lowercased())::\(name.lowercased())::\(slurl.lowercased())"

        return DestinationGuideItem(
            id: identifier,
            name: name,
            category: category,
            summary: summary,
            slurl: slurl,
            maturity: maturity,
            thumbnailURL: thumbnailURL?.absoluteString,
            visitorCount: trafficCount
        )
    }

    private static func firstNonEmptyString(in dict: [String: Any], keys: [String]) -> String? {
        for key in keys {
            if let value = dict[key] as? String {
                let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    return trimmed
                }
            } else if let number = dict[key] as? NSNumber, !(number is Bool) {
                return number.stringValue
            }
        }
        return nil
    }

    /// Same saturating semantics as the store's feed parser
    /// (session 1462): negative or NaN counts are absent,
    /// out-of-range counts saturate instead of truncating
    /// through `NSNumber.intValue`.
    private static func saturatingRoundedCount(_ value: Double) -> Int? {
        guard value >= 0 else { return nil }
        guard value.isFinite else { return Int.max }
        return Int(exactly: value.rounded()) ?? Int.max
    }

    private static func extractTrafficCount(in dict: [String: Any]) -> Int? {
        let keys = ["traffic_count", "trafficCount", "traffic", "avatars", "agent_count", "agentCount"]
        for key in keys {
            guard let raw = dict[key] else { continue }
            // JSON booleans bridge to NSNumber/Int (true reads as
            // a traffic count of 1); treat them as absent so a
            // later valid key can still win. CF type identity
            // distinguishes booleans from 0/1 numbers.
            if let number = raw as? NSNumber,
               CFGetTypeID(number) == CFBooleanGetTypeID() {
                continue
            }
            if let intValue = raw as? Int {
                return intValue >= 0 ? intValue : nil
            }
            if let number = raw as? NSNumber {
                return saturatingRoundedCount(number.doubleValue)
            }
            if let str = raw as? String,
               let parsed = Int(str.trimmingCharacters(in: .whitespacesAndNewlines)),
               parsed >= 0 {
                return parsed
            }
        }
        return nil
    }

    private static let htmlAnchorRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"<a\b[^>]*href=["']((?:https?://maps\.secondlife\.com/secondlife/|secondlife://)[^"']+)["'][^>]*>(.*?)</a>"#,
        options: [.caseInsensitive, .dotMatchesLineSeparators]
    )

    private static let htmlTagStripRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"<[^>]+>"#,
        options: []
    )

    private static func parseHTMLFallback(_ html: String) -> [DestinationGuideItem] {
        guard let anchorRegex = htmlAnchorRegex else { return [] }
        let fullRange = NSRange(html.startIndex ..< html.endIndex, in: html)
        let matches = anchorRegex.matches(in: html, options: [], range: fullRange)
        guard !matches.isEmpty else { return [] }

        var items: [DestinationGuideItem] = []
        var seenSlurls: Set<String> = []
        for match in matches {
            guard items.count < maxFeedItems else { break }
            guard match.numberOfRanges >= 3,
                  let hrefRange = Range(match.range(at: 1), in: html),
                  let labelRange = Range(match.range(at: 2), in: html) else {
                continue
            }
            let slurl = String(html[hrefRange]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard let parsed = SlurlParser.parse(slurl),
                  seenSlurls.insert(slurl.lowercased()).inserted else {
                continue
            }
            let rawLabel = String(html[labelRange])
            let strippedLabel = stripHTMLTags(rawLabel).trimmingCharacters(in: .whitespacesAndNewlines)
            let name = strippedLabel.isEmpty ? parsed.region : strippedLabel
            items.append(
                DestinationGuideItem(
                    id: "html-\(parsed.region.lowercased())-\(parsed.x)-\(parsed.y)-\(parsed.z)",
                    name: name,
                    category: "Featured",
                    summary: "",
                    slurl: slurl,
                    maturity: "General"
                )
            )
        }
        return items
    }

    private static func stripHTMLTags(_ input: String) -> String {
        guard let regex = htmlTagStripRegex else { return input }
        let range = NSRange(input.startIndex ..< input.endIndex, in: input)
        return regex.stringByReplacingMatches(in: input, options: [], range: range, withTemplate: " ")
    }
}
