import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

private final class LockedCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var storage = 0

    var value: Int {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    func increment() {
        lock.lock()
        storage += 1
        lock.unlock()
    }
}

final class DestinationGuideTests: XCTestCase {
    // MARK: - Model & Maturity Normalization

    func testDestinationGuideItemNormalizesMaturityAndOptionalFields() {
        let generalPG = DestinationGuideItem(
            id: "1",
            name: "Hub",
            category: "Newcomer",
            summary: "Welcome",
            slurl: "secondlife://Welcome%20Hub/128/128/25",
            maturity: "PG",
            thumbnailURL: "  https://example.com/thumb.jpg  ",
            visitorCount: 42,
            regionName: "  Welcome Hub ",
            gridKey: "  AGNI "
        )
        XCTAssertEqual(generalPG.maturity, "General")
        XCTAssertEqual(generalPG.maturityLevel, .general)
        XCTAssertEqual(generalPG.thumbnailURL, "https://example.com/thumb.jpg")
        XCTAssertEqual(generalPG.visitorCount, 42)
        XCTAssertEqual(generalPG.regionName, "Welcome Hub")
        XCTAssertEqual(generalPG.gridKey, "agni")

        let moderateM = DestinationGuideItem(
            id: "2",
            name: "Club",
            category: "Music",
            summary: "",
            slurl: "secondlife://Club/10/20/30",
            maturity: "Mature",
            thumbnailURL: "   ",
            visitorCount: -5
        )
        XCTAssertEqual(moderateM.maturity, "Moderate")
        XCTAssertEqual(moderateM.maturityLevel, .moderate)
        XCTAssertNil(moderateM.thumbnailURL)
        XCTAssertNil(moderateM.visitorCount)

        let adultA = DestinationGuideItem(
            id: "3",
            name: "Lounge",
            category: "Social",
            summary: "",
            slurl: "secondlife://Lounge/10/20/30",
            maturity: "A"
        )
        XCTAssertEqual(adultA.maturity, "Adult")
        XCTAssertEqual(adultA.maturityLevel, .adult)

        XCTAssertEqual(DestinationGuideMaturity.normalize("g"), .general)
        XCTAssertEqual(DestinationGuideMaturity.normalize("m"), .moderate)
        XCTAssertEqual(DestinationGuideMaturity.normalize("adult"), .adult)
        XCTAssertEqual(DestinationGuideMaturity.normalize(nil), .general)
        XCTAssertEqual(DestinationGuideMaturity.normalize("unknown"), .general)
    }

    // MARK: - Feed JSON Parsing

    func testParseCategorizedSecondLifeFeedJSONHandlesThumbnailsVisitorsAndMalformedSlurls() throws {
        let json = """
        {
          "categories": [
            {
              "name": "What's Hot Now",
              "destinations": [
                {
                  "id": "hot-1",
                  "name": "Neon Jazz Club",
                  "summary": "Live saxophone every evening.",
                  "slurl": "secondlife://Neon%20Jazz/120/80/25",
                  "maturity": "M",
                  "thumbnail_url": "https://cdn.example.com/neon.jpg",
                  "visitor_count": 37,
                  "region_name": "Neon Jazz"
                },
                {
                  "id": "hot-2",
                  "name": "Broken Link Venue",
                  "summary": "Malformed SLurl should not crash.",
                  "slurl": "://not a valid slurl",
                  "maturity": "A",
                  "thumbnail_url": "javascript:alert(1)",
                  "visitor_count": 0
                }
              ]
            },
            {
              "title": "Editors' Picks",
              "items": [
                {
                  "id": "pick-1",
                  "title": "Botanical Gardens",
                  "description": "Calm walking trails.",
                  "region": "Botanical Isle",
                  "x": 64,
                  "y": 92,
                  "z": 28,
                  "rating": "PG",
                  "image_url": "https://cdn.example.com/garden.png",
                  "visitors": 12
                }
              ]
            }
          ]
        }
        """

        let parsed = try DestinationGuideFeedParser.parseFeedJSON(Data(json.utf8), gridKey: "AGNI")
        XCTAssertEqual(parsed.categories, ["What's Hot Now", "Editors' Picks"])
        XCTAssertEqual(parsed.items.count, 3)

        let first = parsed.items[0]
        XCTAssertEqual(first.id, "hot-1")
        XCTAssertEqual(first.category, "What's Hot Now")
        XCTAssertEqual(first.maturity, "Moderate")
        XCTAssertEqual(first.thumbnailURL, "https://cdn.example.com/neon.jpg")
        XCTAssertEqual(first.visitorCount, 37)
        XCTAssertEqual(first.gridKey, "agni")
        XCTAssertNotNil(first.parsedDestination)

        let broken = parsed.items[1]
        XCTAssertEqual(broken.maturity, "Adult")
        XCTAssertNil(broken.thumbnailURL, "Non-http(s) thumbnail URLs must be rejected")
        XCTAssertEqual(broken.visitorCount, 0)
        XCTAssertNil(broken.parsedDestination, "Malformed SLurl should degrade to nil parsedDestination")

        let synthesized = parsed.items[2]
        XCTAssertEqual(synthesized.category, "Editors' Picks")
        XCTAssertEqual(synthesized.maturity, "General")
        XCTAssertEqual(synthesized.regionName, "Botanical Isle")
        XCTAssertEqual(synthesized.visitorCount, 12)
        XCTAssertNotNil(synthesized.parsedDestination)
    }

    func testParseInvalidOrEmptyFeedJSONThrows() {
        XCTAssertThrowsError(
            try DestinationGuideFeedParser.parseFeedJSON(Data(), gridKey: "agni")
        )
        XCTAssertThrowsError(
            try DestinationGuideFeedParser.parseFeedJSON(Data("{not json".utf8), gridKey: "agni")
        )
        XCTAssertThrowsError(
            try DestinationGuideFeedParser.parseFeedJSON(Data("{\"destinations\":[]}".utf8), gridKey: "agni")
        )
    }

    // MARK: - Local Filtering (Search, Category, Maturity)

    func testFilterByCategoryMaturityAndSearchQuery() {
        let items = [
            DestinationGuideItem(
                id: "1",
                name: "Welcome Hub",
                category: "Newcomer Friendly",
                summary: "Orientation plaza",
                slurl: "secondlife://Welcome%20Hub/128/128/25",
                maturity: "General",
                regionName: "Welcome Hub",
                gridKey: "agni"
            ),
            DestinationGuideItem(
                id: "2",
                name: "Midnight Club",
                category: "Social & Music",
                summary: "Live DJs all night",
                slurl: "secondlife://Midnight/128/128/25",
                maturity: "Moderate",
                regionName: "Midnight",
                gridKey: "agni"
            ),
            DestinationGuideItem(
                id: "3",
                name: "Velvet Lounge",
                category: "Social & Music",
                summary: "Late night jazz",
                slurl: "secondlife://Velvet/128/128/25",
                maturity: "Adult",
                regionName: "Velvet",
                gridKey: "agni"
            ),
        ]

        let generalOnly = DestinationGuideCatalog.filter(
            items: items,
            category: DestinationGuideCatalog.allCategoriesKey,
            allowedMaturities: [.general],
            searchQuery: ""
        )
        XCTAssertEqual(generalOnly.map(\.id), ["1"])

        let musicModerateAndAdult = DestinationGuideCatalog.filter(
            items: items,
            category: "Social & Music",
            allowedMaturities: [.moderate, .adult],
            searchQuery: ""
        )
        XCTAssertEqual(musicModerateAndAdult.map(\.id), ["2", "3"])

        let searchJazz = DestinationGuideCatalog.filter(
            items: items,
            category: DestinationGuideCatalog.allCategoriesKey,
            allowedMaturities: Set(DestinationGuideMaturity.allCases),
            searchQuery: "jazz"
        )
        XCTAssertEqual(searchJazz.map(\.id), ["3"])
    }

    // MARK: - LocalRegion /get_grid_info XML Extraction

    func testLocalRegionGridInfoXMLOptionalDestinationGuideAndXXERejection() {
        let defaultXML = LocalRegion.gridInfoXML(host: "127.0.0.1")
        XCTAssertNil(LocalRegion.extractDestinationGuideURL(fromGridInfoXML: defaultXML))

        let withDestXML = LocalRegion.gridInfoXML(
            host: "127.0.0.1",
            destinationGuideURL: "https://grid.example.org/destinations.json?v=1&lang=en"
        )
        XCTAssertEqual(
            LocalRegion.extractDestinationGuideURL(fromGridInfoXML: withDestXML),
            "https://grid.example.org/destinations.json?v=1&lang=en"
        )

        let xxeXML = """
        <?xml version="1.0"?>
        <!DOCTYPE gridinfo [<!ENTITY xxe SYSTEM "file:///etc/passwd">]>
        <gridinfo><destination_guide>&xxe;</destination_guide></gridinfo>
        """
        XCTAssertNil(LocalRegion.extractDestinationGuideURL(fromGridInfoXML: xxeXML))

        XCTAssertEqual(
            LocalRegion.gridInfoURL(fromLoginURL: "https://login.osgrid.org:8002/")?.absoluteString,
            "https://login.osgrid.org:8002/get_grid_info"
        )
    }

    // MARK: - OpenSim Directory Mapping

    func testMapDirectoryPlacesSortsByPopularityAndScopesToGrid() {
        let places = [
            GridSearchPlaceResult(
                id: "p-1",
                name: "Quiet Park",
                description: "Peaceful lake",
                simName: "Emerald",
                globalX: 256_000 + 64,
                globalY: 256_000 + 80,
                globalZ: 22,
                flags: 0,
                dwell: 4
            ),
            GridSearchPlaceResult(
                id: "p-2",
                name: "Wright Plaza",
                description: "Central OpenSim hub",
                simName: "Wright Plaza",
                globalX: 256_000 + 128,
                globalY: 256_000 + 128,
                globalZ: 25,
                flags: 0,
                dwell: 58
            ),
        ]

        let mapped = DestinationGuideFeedParser.mapDirectoryPlaces(places, gridKey: "osgrid")
        XCTAssertEqual(mapped.count, 2)
        XCTAssertEqual(mapped[0].name, "Wright Plaza")
        XCTAssertEqual(mapped[0].visitorCount, 58)
        XCTAssertEqual(mapped[0].gridKey, "osgrid")
        XCTAssertEqual(mapped[0].regionName, "Wright Plaza")
        XCTAssertNotNil(mapped[0].parsedDestination)
        XCTAssertFalse(mapped[0].slurl.lowercased().hasPrefix("secondlife://"))
        XCTAssertEqual(mapped[1].name, "Quiet Park")
    }

    // MARK: - Store TTL Cache, Offline Fallback, and Grid Isolation

    @MainActor
    func testSecondLifeStoreFetchesLiveCachesWithinTTLAndFiltersLocally() async {
        let fetchCount = LockedCounter()
        var now = Date(timeIntervalSince1970: 1_000)

        let payload = """
        {
          "categories": [
            {
              "name": "Editors' Picks",
              "destinations": [
                {
                  "id": "ep-1",
                  "name": "Starlight Gallery",
                  "summary": "Interactive art",
                  "slurl": "secondlife://Starlight/128/128/25",
                  "maturity": "General",
                  "thumbnail_url": "https://cdn.example.com/starlight.jpg",
                  "visitor_count": 19
                }
              ]
            }
          ]
        }
        """

        let store = DestinationGuideStore(
            cacheTTL: 300,
            clock: { now },
            feedFetcher: { _, _ in
                fetchCount.increment()
                return Data(payload.utf8)
            }
        )

        await store.load(gridKey: "agni")
        XCTAssertEqual(fetchCount.value, 1)
        XCTAssertEqual(store.items.count, 1)
        XCTAssertFalse(store.isUsingFallback)
        XCTAssertFalse(store.isUsingCachedData)

        // Filtering locally must not trigger network calls
        store.searchQuery = "Starlight"
        XCTAssertEqual(store.filteredItems.count, 1)
        store.searchQuery = "Nonexistent"
        XCTAssertEqual(store.filteredItems.count, 0)
        XCTAssertEqual(fetchCount.value, 1)

        // Within TTL: serves cache without network fetch
        now = now.addingTimeInterval(120)
        await store.load(gridKey: "agni")
        XCTAssertEqual(fetchCount.value, 1)
        XCTAssertTrue(store.isUsingCachedData)

        // Pull-to-refresh bypasses TTL
        await store.refresh(gridKey: "agni")
        XCTAssertEqual(fetchCount.value, 2)
        XCTAssertFalse(store.isUsingCachedData)
    }

    @MainActor
    func testSecondLifeOfflineFallbackAndOpenSimGridIsolation() async {
        let slRequests = LockedCounter()
        let store = DestinationGuideStore(
            feedFetcher: { url, _ in
                if url.host == "secondlife.com" {
                    slRequests.increment()
                }
                throw URLError(.notConnectedToInternet)
            }
        )

        // Offline on agni falls back to the 6 curated SL places
        await store.load(gridKey: "agni")
        XCTAssertEqual(slRequests.value, 1)
        XCTAssertTrue(store.isUsingFallback)
        XCTAssertEqual(store.items.count, 6)
        XCTAssertTrue(store.items.allSatisfy { $0.parsedDestination != nil })

        // Switching to OpenSim with a directory handler must NEVER fetch SL or show SL fallback
        let dirHandler: DestinationGuideStore.DirectorySearchClosure = { tab, _, completion in
            XCTAssertEqual(tab, .places)
            let page = GridSearchResultsPage(
                places: [
                    GridSearchPlaceResult(
                        id: "os-1",
                        name: "OSGrid Plaza",
                        description: "Welcome plaza",
                        simName: "Wright Plaza",
                        globalX: 256_128,
                        globalY: 256_128,
                        globalZ: 25,
                        dwell: 23
                    ),
                ],
                people: [],
                events: [],
                groups: []
            )
            completion(.success(page))
        }

        await store.load(gridKey: "osgrid", directorySearchHandler: dirHandler)
        XCTAssertEqual(slRequests.value, 1, "OpenSim grid must never fetch Second Life feed")
        XCTAssertFalse(store.isUsingFallback)
        XCTAssertEqual(store.items.count, 1)
        XCTAssertEqual(store.items[0].name, "OSGrid Plaza")
        XCTAssertEqual(store.items[0].gridKey, "osgrid")

        // Offline local/custom grid with no directory handler returns empty — never SL places
        await store.load(gridKey: "local")
        XCTAssertEqual(slRequests.value, 1)
        XCTAssertTrue(store.items.isEmpty)
        XCTAssertFalse(store.isUsingFallback)
    }

    @MainActor
    func testOpenSimLoadsFromGetGridInfoDestinationDirectoryURL() async {
        let gridInfoXML = LocalRegion.gridInfoXML(
            host: "grid.example.org",
            destinationGuideURL: "https://grid.example.org/api/destinations.json"
        )
        let customFeedJSON = """
        {
          "destinations": [
            {
              "id": "kitely-1",
              "name": "Kitely Welcome Center",
              "category": "Welcome",
              "summary": "Entry plaza",
              "slurl": "Kitely Welcome Center/128/128/25",
              "maturity": "General",
              "visitor_count": 9
            }
          ]
        }
        """

        let store = DestinationGuideStore(
            feedFetcher: { url, _ in
                if url.path == "/get_grid_info" {
                    return Data(gridInfoXML.utf8)
                }
                if url.absoluteString == "https://grid.example.org/api/destinations.json" {
                    return Data(customFeedJSON.utf8)
                }
                throw URLError(.fileDoesNotExist)
            }
        )

        await store.load(
            gridKey: "kitely",
            gridLoginURL: "https://grid.example.org:8002/"
        )
        XCTAssertEqual(store.items.count, 1)
        XCTAssertEqual(store.items[0].name, "Kitely Welcome Center")
        XCTAssertEqual(store.items[0].gridKey, "kitely")
    }

    // MARK: - Thumbnail Loader LRU Eviction, SSRF Policy, & Cancellation

    @MainActor
    func testThumbnailLoaderLRUEvictionEndpointPolicyAndCancellation() async {
        let loader = DestinationThumbnailLoader(
            maxEntries: 2,
            maxConcurrentFetches: 2,
            endpointSecurityPolicy: .publicOnly,
            fetcher: { url in
                Data("img-\(url.lastPathComponent)".utf8)
            }
        )

        // Private/loopback URLs must be rejected under .publicOnly
        XCTAssertNil(loader.requestThumbnail(urlString: "http://127.0.0.1:8080/thumb.png"))
        XCTAssertNil(loader.requestThumbnail(urlString: "http://192.168.1.5/thumb.png"))

        let url1 = "https://cdn.example.com/1.png"
        let url2 = "https://cdn.example.com/2.png"
        let url3 = "https://cdn.example.com/3.png"

        await loader.requestThumbnail(urlString: url1)?.value
        await loader.requestThumbnail(urlString: url2)?.value
        XCTAssertEqual(loader.cachedCount, 2)

        // Touch url1 so url2 becomes the LRU eldest entry
        XCTAssertEqual(loader.cachedData(for: url1), Data("img-1.png".utf8))

        await loader.requestThumbnail(urlString: url3)?.value
        XCTAssertEqual(loader.cachedCount, 2)
        XCTAssertNotNil(loader.cachedData(for: url1))
        XCTAssertNil(loader.cachedData(for: url2), "LRU eldest thumbnail should be evicted")
        XCTAssertNotNil(loader.cachedData(for: url3))

        // Pause prevents new fetches
        loader.pauseAndCancelInFlight()
        XCTAssertTrue(loader.isPaused)
        XCTAssertNil(loader.requestThumbnail(urlString: "https://cdn.example.com/4.png"))
        loader.resume()
        XCTAssertFalse(loader.isPaused)
    }

    func testExtremeFeedAndDirectoryValuesClampInsteadOfTrapping() throws {
        // Server feed values are untrusted: 1e30 coordinates and
        // visitor counts, "inf"/"nan" coordinate strings, and an
        // infinite wire dwell all trapped in Int(rounded()).
        let json = """
        {"destinations": [{
          "id": "extreme-1",
          "name": "Extreme Venue",
          "region": "Extreme",
          "x": 1e30,
          "y": "inf",
          "z": "nan",
          "visitor_count": 1e30
        }]}
        """
        let parsed = try DestinationGuideFeedParser.parseFeedJSON(
            Data(json.utf8), gridKey: "agni"
        )
        XCTAssertEqual(parsed.items.count, 1)
        XCTAssertEqual(parsed.items[0].slurl, "secondlife://Extreme/255/255/25")
        XCTAssertEqual(parsed.items[0].visitorCount, Int.max)

        let mapped = DestinationGuideFeedParser.mapDirectoryPlaces(
            [GridSearchPlaceResult(
                id: "p-inf",
                name: "Infinite Dwell",
                simName: "Emerald",
                globalX: 256_000 + 64,
                globalY: 256_000 + 80,
                globalZ: 22,
                dwell: .infinity
            )],
            gridKey: "osgrid"
        )
        XCTAssertEqual(mapped.count, 1)
        XCTAssertEqual(mapped[0].visitorCount, Int.max)
    }

    func testBooleanFeedValuesAreAbsentNotOne() throws {
        // JSON booleans bridge to NSNumber/Int: `true` read as a
        // visitor count / coordinate / id of 1. They are absent,
        // so later valid keys win and defaults hold; genuine
        // 0/1 numbers still count.
        let json = """
        {"destinations": [{
          "id": "bool-1",
          "name": "Boolean Venue",
          "region": "Boolean",
          "x": true,
          "local_x": 64,
          "y": false,
          "z": 1,
          "visitor_count": true,
          "visitors": 7
        }, {
          "id": true,
          "name": "Boolean Id Venue",
          "region": "BoolId",
          "visitor_count": false
        }]}
        """
        let parsed = try DestinationGuideFeedParser.parseFeedJSON(
            Data(json.utf8), gridKey: "agni"
        )
        XCTAssertEqual(parsed.items.count, 2)
        XCTAssertEqual(parsed.items[0].slurl, "secondlife://Boolean/64/128/1")
        XCTAssertEqual(parsed.items[0].visitorCount, 7)
        XCTAssertNotEqual(parsed.items[1].id, "1")
        XCTAssertNil(parsed.items[1].visitorCount)
    }
}
