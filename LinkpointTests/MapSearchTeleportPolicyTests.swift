// Mirror cycle 433 (iOS, STAGED): XCTest mirror of Android PR74
// d7d60550 tests. UNVERIFIED-ON-APPLE (no Xcode).
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class MapSearchTeleportPolicyTests: XCTestCase {
    func testTileURLGridAwareNeverSecondLife() {
        XCTAssertNil(MapSearchTeleportPolicy.tileURL(x: 1000, y: 1000, mapServerURL: nil))
        XCTAssertNil(MapSearchTeleportPolicy.tileURL(x: 1000, y: 1000, mapServerURL: ""))
        XCTAssertNil(MapSearchTeleportPolicy.tileURL(x: 1000, y: 1000, mapServerURL: "   "))
        XCTAssertNil(MapSearchTeleportPolicy.tileURL(x: 1000, y: 1000, mapServerURL: "javascript:alert(1)"))
        XCTAssertNil(MapSearchTeleportPolicy.tileURL(x: 1000, y: 1000, mapServerURL: "https://user:pass@example.com/map"))
        XCTAssertNil(MapSearchTeleportPolicy.tileURL(x: -1, y: 1000, mapServerURL: "https://map.example.org"))
        XCTAssertEqual(MapSearchTeleportPolicy.tileURL(x: 1000, y: 1001, mapServerURL: "https://map.example.org/"),
                       "https://map.example.org/map-1-1000-1001-objects.jpg")
        XCTAssertNil(MapSearchTeleportPolicy.tileURL(x: 1001, y: 1001, mapServerURL: "http://127.0.0.1:19000/map", zoomLevel: 2))
        XCTAssertEqual(MapSearchTeleportPolicy.tileURL(x: 1001, y: 1001, mapServerURL: "http://127.0.0.1:19000/map", zoomLevel: 2, policy: .allowLocal),
                       "http://127.0.0.1:19000/map/map-2-1000-1000-objects.jpg")
    }

    func testSanitizeMapServerBaseEnforcesEndpointSecurityPolicy() {
        let localTargets = [
            "http://127.0.0.1:8080/internal-probe",
            "http://localhost/tile",
            "http://[::1]/tile",
            "http://192.168.1.1/tile",
            "http://10.0.0.1/tile",
            "http://169.254.169.254/latest",
        ]
        for url in localTargets {
            XCTAssertNil(
                MapSearchTeleportPolicy.sanitizeMapServerBase(url, policy: .publicOnly),
                "Expected .publicOnly to reject \(url)"
            )
            XCTAssertNil(
                MapSearchTeleportPolicy.sanitizeMapServerBase(url),
                "Expected default policy to reject \(url)"
            )
            XCTAssertEqual(
                MapSearchTeleportPolicy.sanitizeMapServerBase(url, policy: .allowLocal),
                url,
                "Expected .allowLocal to permit \(url)"
            )
        }
        XCTAssertNil(MapSearchTeleportPolicy.sanitizeMapServerBase("file:///etc/passwd", policy: .allowLocal))
        XCTAssertNil(MapSearchTeleportPolicy.sanitizeMapServerBase("http://user:pass@127.0.0.1:9000/map", policy: .allowLocal))
    }

    func testCoordinateMathAndOnline() {
        XCTAssertEqual(MapSearchTeleportPolicy.globalToRegionHandle(globalX: 256128, globalY: 256064),
                       MapSearchTeleportPolicy.regionHandle(gridX: 1000, gridY: 1000))
        XCTAssertEqual(MapSearchTeleportPolicy.globalToLocal(256128), 128, accuracy: 0.01)
        XCTAssertEqual(MapSearchTeleportPolicy.globalToLocal(256000), 1, accuracy: 0.01)
        XCTAssertEqual(MapSearchTeleportPolicy.globalToLocal(256255), 254, accuracy: 0.01)
        XCTAssertTrue(MapSearchTeleportPolicy.isBlockOnline(.init(x: 1000, y: 1000, name: "Ahern", access: 13, waterHeight: 20, agents: 5)))
        XCTAssertFalse(MapSearchTeleportPolicy.isBlockOnline(.init(x: 1000, y: 1000, name: "OfflineSim", access: 254, waterHeight: 20, agents: 0)))
        XCTAssertFalse(MapSearchTeleportPolicy.isBlockOnline(nil))
        XCTAssertEqual(MapSearchTeleportPolicy.ratingName(access: 254), "Offline")
        XCTAssertEqual(MapSearchTeleportPolicy.ratingName(access: 255), "Water")
    }

    func testLoginMapServerURL() {
        XCTAssertEqual(MapSearchTeleportPolicy.loginMapServerURL("https://map.example.org/tiles/"),
                       "https://map.example.org/tiles")
        XCTAssertEqual(MapSearchTeleportPolicy.loginMapServerURL(["http://grid.local:8002/map/"]),
                       "http://grid.local:8002/map")
        XCTAssertNil(MapSearchTeleportPolicy.loginMapServerURL(nil))
        XCTAssertNil(MapSearchTeleportPolicy.loginMapServerURL("ftp://evil.example/map"))
    }

    func testDirectoryCoords() {
        let parcel = MapSearchTeleportPolicy.directoryCoords(
            globalX: 256042, globalY: 256256 + 180, globalZ: 28, flags: 0
        )
        XCTAssertEqual(parcel.gridX, 1000); XCTAssertEqual(parcel.gridY, 1001)
        XCTAssertEqual(parcel.localX, 42, accuracy: 0.01)
        XCTAssertEqual(parcel.localY, 180, accuracy: 0.01)
        let event = MapSearchTeleportPolicy.directoryCoords(
            globalX: 256512 + 100, globalY: 256000 + 200, globalZ: 34.5, flags: 0x02
        )
        XCTAssertEqual(event.gridX, 1002); XCTAssertEqual(event.maturityLabel, "Adult")
        let zero = MapSearchTeleportPolicy.directoryCoords(globalX: 0, globalY: 0, globalZ: 0, flags: 0)
        XCTAssertEqual(zero.regionHandle, 0)
    }

    func testViewport() {
        let vp = WorldMapViewport(centerGridX: 1000.5, centerGridY: 1000.5, tileSize: 100)
        let center = vp.screenToGrid(tapX: 200, tapY: 200, width: 400, height: 400)
        XCTAssertEqual(center.0, 1000.5, accuracy: 0.001)
        let en = vp.screenToGrid(tapX: 300, tapY: 100, width: 400, height: 400)
        XCTAssertEqual(en.0, 1001.5, accuracy: 0.001); XCTAssertEqual(en.1, 1001.5, accuracy: 0.001)
        let panned = vp.panByPoints(panX: 100, panY: -50)
        XCTAssertEqual(panned.centerGridX, 999.5, accuracy: 0.001)
        XCTAssertEqual(panned.centerGridY, 1000.0, accuracy: 0.001)
        XCTAssertEqual(vp.zoomBy(factor: 10).tileSize, WorldMapViewport.maxTileSize, accuracy: 0.001)
        XCTAssertEqual(vp.zoomBy(factor: 0.01).tileSize, WorldMapViewport.minTileSize, accuracy: 0.001)
        let bounds = vp.visibleGridBounds(width: 300, height: 300, paddingTiles: 1)
        XCTAssertEqual(bounds, GridBounds(minX: 998, maxX: 1003, minY: 998, maxY: 1003))
        let big = WorldMapViewport(centerGridX: 1000.5, centerGridY: 1000.5,
                                   tileSize: WorldMapViewport.minTileSize)
        let rendered = big.renderGridBounds(visible: big.visibleGridBounds(width: 2200, height: 1600))
        XCTAssertEqual(rendered.minX, 988); XCTAssertEqual(rendered.maxX, 1012)
    }

    func testResolveTapAndLRU() {
        let vp = WorldMapViewport(centerGridX: 1000.5, centerGridY: 1000.5, tileSize: 100)
        let blocks = ["1001,1000": MapSearchTeleportPolicy.MapBlock(
            x: 1001, y: 1000, name: "Neighbor East", access: 21, waterHeight: 20, agents: 4
        )]
        let hit = vp.resolveTap(tapX: 300, tapY: 200, width: 400, height: 400,
                                blocks: blocks, currentGridX: 1000, currentGridY: 1000,
                                currentRegionName: "Linkpoint Local", currentAccess: 13)
        if case .onlineRegion(let gx, _, let lx, _, let name, _, _) = hit {
            XCTAssertEqual(gx, 1001); XCTAssertEqual(name, "Neighbor East")
            XCTAssertEqual(lx, 128, accuracy: 0.5)
        } else { XCTFail("expected online region") }
        let water = vp.resolveTap(tapX: 100, tapY: 200, width: 400, height: 400,
                                  blocks: blocks, currentGridX: 1000, currentGridY: 1000,
                                  currentRegionName: nil, currentAccess: nil)
        XCTAssertEqual(water, .offlineWater(gridX: 999, gridY: 1000))
        let cache = MapTileLRUCache<String>(maxEntries: 3)
        cache.put("a", "1"); cache.put("b", "2"); cache.put("c", "3")
        XCTAssertEqual(cache.get("a"), "1")
        cache.put("d", "4")
        XCTAssertEqual(cache.size(), 3); XCTAssertNil(cache.get("b"))
    }

    func testSlashAndInspectorMessages() {
        XCTAssertEqual(MapSearchTeleportPolicy.slashTeleportFailure(
            regionName: "Nowhere", reason: nil
        ),
        "Teleport to \"Nowhere\" failed: Region lookup failed")
        let coords = MapSearchTeleportPolicy.directoryCoords(
            globalX: 0, globalY: 0, globalZ: 10, flags: 1
        )
        XCTAssertEqual(coords.maturityLabel, "Moderate")
        if case .bySimName(let name, _, _, _) = MapSearchTeleportPolicy.inspectorTeleport(
            name: "Place", simName: "Ahern", coords: coords
        ) {
            XCTAssertEqual(name, "Ahern")
        } else { XCTFail("expected sim-name fallback") }
    }

    func testMapOverlayItemCoordinateConversionAndMetadata() {
        let people = MapOverlayItem(
            category: .people,
            globalX: 1000 * 256 + 128,
            globalY: 1001 * 256 + 64,
            extra: 7,
            extra2: 0,
            name: ""
        )
        XCTAssertEqual(people.gridX, 1000)
        XCTAssertEqual(people.gridY, 1001)
        XCTAssertEqual(people.localX, 128, accuracy: 0.01)
        XCTAssertEqual(people.localY, 64, accuracy: 0.01)
        XCTAssertEqual(people.worldX, 1000.5, accuracy: 0.001)
        XCTAssertEqual(people.worldY, 1001.25, accuracy: 0.001)
        XCTAssertEqual(people.regionHandle, MapSearchTeleportPolicy.regionHandle(gridX: 1000, gridY: 1001))
        XCTAssertEqual(people.agentCount, 7)
        XCTAssertEqual(people.displayTitle, "People")

        // Clamping edge coordinates (0 -> 1, 255 -> 254)
        let edge = MapOverlayItem(
            category: .landForSale,
            globalX: 1000 * 256,
            globalY: 1000 * 256 + 255,
            extra: 1024,
            extra2: 4500,
            name: "Waterfront Parcel"
        )
        XCTAssertEqual(edge.localX, 1, accuracy: 0.01)
        XCTAssertEqual(edge.localY, 254, accuracy: 0.01)
        XCTAssertEqual(edge.parcelAreaSqm, 1024)
        XCTAssertEqual(edge.parcelPriceLinden, 4500)
        XCTAssertEqual(edge.displayTitle, "Waterfront Parcel")

        let adultEvent = MapOverlayItem(
            category: .adultEvents,
            globalX: 1002 * 256 + 50,
            globalY: 1003 * 256 + 75,
            extra: 1_700_000_000,
            extra2: 98765,
            name: "Late Night Jazz"
        )
        XCTAssertTrue(adultEvent.isEvent)
        XCTAssertEqual(adultEvent.eventStartEpoch, 1_700_000_000)
        XCTAssertEqual(adultEvent.eventId, 98765)
        XCTAssertEqual(adultEvent.maturityLabel, "Adult")
    }

    func testMapOverlayCacheTTLExpirationAndThrottling() {
        var now = Date(timeIntervalSince1970: 1_000_000)
        let cache = MapItemOverlayCache(now: { now })
        let handle = MapSearchTeleportPolicy.regionHandle(gridX: 1000, gridY: 1000)
        let bounds = GridBounds(minX: 999, maxX: 1001, minY: 999, maxY: 1001)

        let person = MapOverlayItem(
            category: .people,
            globalX: 1000 * 256 + 100,
            globalY: 1000 * 256 + 100,
            extra: 3
        )
        let event = MapOverlayItem(
            category: .generalEvents,
            globalX: 1000 * 256 + 140,
            globalY: 1000 * 256 + 140,
            extra: 1_700_000_000,
            extra2: 42,
            name: "Live Music"
        )

        cache.storeBatch(wireItemType: MapSearchTeleportPolicy.mapItemTypeAgentLocations, items: [person], accountMaturity: .adult)
        cache.storeBatch(wireItemType: MapSearchTeleportPolicy.mapItemTypePgEvent, items: [event], accountMaturity: .adult)

        XCTAssertTrue(cache.isFresh(regionHandle: handle, category: .people))
        XCTAssertTrue(cache.isFresh(regionHandle: handle, category: .generalEvents))
        XCTAssertEqual(cache.freshItems(in: bounds, categories: [.people, .generalEvents]).count, 2)

        // Advance 61 seconds: People (60s TTL) expires, General Event (180s TTL) stays fresh.
        now = now.addingTimeInterval(61)
        XCTAssertFalse(cache.isFresh(regionHandle: handle, category: .people))
        XCTAssertTrue(cache.isFresh(regionHandle: handle, category: .generalEvents))
        let remaining = cache.freshItems(in: bounds, categories: [.people, .generalEvents])
        XCTAssertEqual(remaining.map(\.name), ["Live Music"])

        // Request throttling prevents immediate duplicate requests within 5 seconds.
        XCTAssertTrue(cache.shouldRequest(regionHandle: handle, category: .people))
        cache.markRequested(regionHandle: handle, wireItemType: MapSearchTeleportPolicy.mapItemTypeAgentLocations)
        XCTAssertFalse(cache.shouldRequest(regionHandle: handle, category: .people))
        now = now.addingTimeInterval(6)
        XCTAssertTrue(cache.shouldRequest(regionHandle: handle, category: .people))

        // Advance past 180 seconds total: Event also expires.
        now = now.addingTimeInterval(120)
        XCTAssertFalse(cache.isFresh(regionHandle: handle, category: .generalEvents))
        XCTAssertTrue(cache.freshItems(in: bounds, categories: [.people, .generalEvents]).isEmpty)
    }

    func testMapOverlayMaturityFilteringAndLegendPersistence() {
        XCTAssertEqual(MapAccountMaturity.parse("PG"), .general)
        XCTAssertEqual(MapAccountMaturity.parse("G"), .general)
        XCTAssertEqual(MapAccountMaturity.parse("M"), .moderate)
        XCTAssertEqual(MapAccountMaturity.parse("A"), .adult)
        XCTAssertEqual(MapAccountMaturity.parse(nil), .adult)
        XCTAssertEqual(MapAccountMaturity.parse("unknown_token"), .general)

        XCTAssertTrue(MapItemOverlayCategory.generalEvents.isAllowed(for: .general))
        XCTAssertFalse(MapItemOverlayCategory.moderateEvents.isAllowed(for: .general))
        XCTAssertFalse(MapItemOverlayCategory.adultEvents.isAllowed(for: .general))
        XCTAssertTrue(MapItemOverlayCategory.moderateEvents.isAllowed(for: .moderate))
        XCTAssertFalse(MapItemOverlayCategory.adultEvents.isAllowed(for: .moderate))
        XCTAssertTrue(MapItemOverlayCategory.adultEvents.isAllowed(for: .adult))

        // Restricted items are rejected by cache storeBatch.
        let cache = MapItemOverlayCache()
        let adultEvent = MapOverlayItem(
            category: .adultEvents,
            globalX: 1000 * 256 + 128,
            globalY: 1000 * 256 + 128,
            name: "Restricted Club"
        )
        XCTAssertFalse(cache.storeBatch(
            wireItemType: MapSearchTeleportPolicy.mapItemTypeAdultEvent,
            items: [adultEvent],
            accountMaturity: .moderate
        ))
        XCTAssertEqual(cache.cachedRegionEntryCount, 0)

        // Legend persistence round-trip across separate UserDefaults-backed instances.
        let suiteName = "MapOverlayLegendPreferencesTests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            XCTFail("Could not create isolated UserDefaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let prefs1 = MapOverlayLegendPreferences(defaults: defaults)
        prefs1.setEnabled(true, for: .landForSale)
        prefs1.setEnabled(true, for: .adultEvents)
        prefs1.setEnabled(false, for: .infohubs)

        let prefs2 = MapOverlayLegendPreferences(defaults: defaults)
        XCTAssertTrue(prefs2.isEnabled(.landForSale))
        XCTAssertTrue(prefs2.isEnabled(.adultEvents))
        XCTAssertFalse(prefs2.isEnabled(.infohubs))
        XCTAssertFalse(prefs2.effectiveCategories(for: .general).contains(.adultEvents))
        XCTAssertTrue(prefs2.effectiveCategories(for: .adult).contains(.adultEvents))
    }

    func testMapOverlayTapHitTestingAndAccessibilitySummary() {
        let viewport = WorldMapViewport(centerGridX: 1000.5, centerGridY: 1000.5, tileSize: 100)
        let person = MapOverlayItem(
            category: .people,
            globalX: 1000 * 256 + 128,
            globalY: 1000 * 256 + 128,
            extra: 4
        )
        let infohub = MapOverlayItem(
            category: .infohubs,
            globalX: 1000 * 256 + 132,
            globalY: 1000 * 256 + 128,
            extra: 0,
            name: "Ahern Welcome Hub"
        )

        // Center of 400x400 viewport is (200, 200) -> (1000.5, 1000.5).
        // Interactive Infohub marker takes priority over People dot when both are within 22 pt radius.
        let hit = MapSearchTeleportPolicy.hitTestOverlayItem(
            tapX: 200,
            tapY: 200,
            width: 400,
            height: 400,
            viewport: viewport,
            items: [person, infohub]
        )
        XCTAssertEqual(hit, infohub)

        // Tapping far outside the 22 pt radius returns nil.
        let miss = MapSearchTeleportPolicy.hitTestOverlayItem(
            tapX: 50,
            tapY: 50,
            width: 400,
            height: 400,
            viewport: viewport,
            items: [person, infohub]
        )
        XCTAssertNil(miss)

        let summary = WorldMapAccessibility.canvasSummary(
            currentRegionName: "Ahern",
            visibleOnlineRegionCount: 2,
            selectedRegion: nil,
            overlayCounts: [.people: 5, .infohubs: 1, .landForSale: 2]
        )
        XCTAssertTrue(summary.contains("5 people"))
        XCTAssertTrue(summary.contains("1 infohub"))
        XCTAssertTrue(summary.contains("2 land parcels for sale"))
    }
}

final class RegionRatingLabelsTests: XCTestCase {
    func testRatingKindMappingMatchesAndroid() {
        XCTAssertEqual(
            MapSearchTeleportPolicy.ratingKind(access: 13),
            .general
        )
        XCTAssertEqual(
            MapSearchTeleportPolicy.ratingKind(access: 21),
            .moderate
        )
        XCTAssertEqual(
            MapSearchTeleportPolicy.ratingKind(access: 42),
            .adult
        )
        XCTAssertEqual(
            MapSearchTeleportPolicy.ratingKind(access: 254),
            .offline
        )
        XCTAssertEqual(
            MapSearchTeleportPolicy.ratingKind(access: 255),
            .water
        )
        XCTAssertEqual(
            MapSearchTeleportPolicy.ratingKind(access: nil),
            .unknown
        )
        XCTAssertEqual(
            MapSearchTeleportPolicy.ratingKind(access: 99),
            .unknown
        )
    }

    func testEnglishLabelsMatchRatingName() {
        for access in [13, 21, 42, 254, 255, 99] {
            XCTAssertEqual(
                RegionRatingLabels.english.label(
                    for: MapSearchTeleportPolicy
                        .ratingKind(access: access)
                ),
                MapSearchTeleportPolicy.ratingName(
                    access: access
                )
            )
        }
    }

    func testLocalizedLabelsAndDegradation() {
        let labels = RegionRatingLabels.resolve { key in
            switch key.rawValue {
            case "world_map_sim_rating_general":
                return "Allgemein"
            case "world_map_sim_rating_adult":
                return "  "
            case "world_map_sim_status_water":
                return "world_map_sim_status_water"
            default:
                return "OK"
            }
        }
        XCTAssertEqual(labels.general, "Allgemein")
        XCTAssertEqual(labels.adult, "Adult")
        XCTAssertEqual(labels.water, "Water")
        XCTAssertEqual(labels.moderate, "OK")
        XCTAssertEqual(
            labels.label(for: .unknown), "OK"
        )
    }

    func testRatingKeysAreTyped() {
        XCTAssertEqual(
            L10n.World.mapSimRatingGeneral.rawValue,
            "world_map_sim_rating_general"
        )
        XCTAssertTrue(L10n.World.allKeys.contains(
            L10n.World.mapSimStatusWater
        ))
    }
}

final class RegionFlagLabelsTests: XCTestCase {
    func testDecodeZeroAndUnknownBitsEmpty() {
        XCTAssertEqual(RegionFlagKind.decode(flags: 0), [])
        XCTAssertEqual(
            RegionFlagKind.decode(flags: 0x0000_0008), []
        )
        XCTAssertEqual(
            RegionFlagKind.decodeLabels(flags: 0), []
        )
    }

    func testDecodeOrderMatchesAndroid() {
        let all: UInt64 = 0x0200_0000 | 0x0010_0000
            | 0x0002_0000 | 0x0001_0000 | 0x0000_8000
            | 0x0000_0100 | 0x0000_0080 | 0x0000_0040
            | 0x0000_0010 | 0x0000_0004 | 0x0000_0002
            | 0x0000_0001
        XCTAssertEqual(
            RegionFlagKind.decodeLabels(flags: all),
            ["Damage", "Allow Landmark", "Allow Set Home",
             "Fixed Sun", "No Collisions", "No Scripts",
             "No Physics", "Sandbox", "No Fly",
             "Direct TP", "No Push", "Voice"]
        )
    }

    func testEnglishLabelsByteIdentical() {
        let kinds: [RegionFlagKind] = [
            .damage, .allowLandmark, .allowSetHome,
            .fixedSun, .noCollisions, .noScripts,
            .noPhysics, .sandbox, .noFly, .directTp,
            .noPush, .voice,
        ]
        XCTAssertEqual(
            RegionFlagLabels.english.labels(for: kinds),
            kinds.map { $0.label }
        )
    }

    func testResolveDegradesPerField() {
        let labels = RegionFlagLabels.resolve { key in
            switch key.rawValue {
            case "world_map_sim_flag_damage":
                return "Schaden"
            case "world_map_sim_flag_voice":
                return "world_map_sim_flag_voice"
            case "world_map_sim_flag_no_fly":
                return "  "
            default:
                return key.rawValue
            }
        }
        XCTAssertEqual(labels.damage, "Schaden")
        XCTAssertEqual(labels.voice, "Voice")
        XCTAssertEqual(labels.noFly, "No Fly")
        XCTAssertEqual(labels.sandbox, "Sandbox")
    }
}

final class MapItemTypeLabelsTests: XCTestCase {
    func testEnglishMatchesAndroidCoreLabel() {
        let labels = MapItemTypeLabels.english
        XCTAssertEqual(labels.label(forItemType: 1), "Telehub")
        XCTAssertEqual(
            labels.label(forItemType: 2), "General Event"
        )
        XCTAssertEqual(
            labels.label(forItemType: 3), "Moderate Event"
        )
        XCTAssertEqual(
            labels.label(forItemType: 11), "Adult Event"
        )
        XCTAssertEqual(
            labels.label(forItemType: 4), "Popular Place"
        )
        XCTAssertEqual(labels.label(forItemType: 5), "Infohub")
        XCTAssertEqual(
            labels.label(forItemType: 6), "Land for Sale"
        )
        XCTAssertEqual(
            labels.label(forItemType: 8), "Land for Sale"
        )
        XCTAssertEqual(
            labels.label(forItemType: 10),
            "Adult Land for Sale"
        )
        XCTAssertEqual(
            labels.label(forItemType: 7), "Residents"
        )
        XCTAssertEqual(
            labels.label(forItemType: 9), "Classified"
        )
        XCTAssertEqual(labels.label(forItemType: 0), "Map Item")
        XCTAssertEqual(labels.label(forItemType: 99), "Map Item")
    }

    func testResolveDegradesPerField() {
        let labels = MapItemTypeLabels.resolve { key in
            if key == L10n.World.mapItemTypeTelehub {
                return "Tele X"
            }
            return key.rawValue
        }
        XCTAssertEqual(labels.label(forItemType: 1), "Tele X")
        XCTAssertEqual(
            labels.label(forItemType: 7), "Residents"
        )
    }
}

final class WorldMapAccessibilityLabelsTests: XCTestCase {
    func testEnglishGridAndBadge() {
        let labels = WorldMapAccessibilityLabels.english
        XCTAssertEqual(labels.centerBadgeYou, "YOU")
        XCTAssertEqual(
            labels.gridDescription(
                regionName: " Ahern ", gridX: 1000,
                gridY: 1000
            ),
            "5 by 5 region map centered on current "
                + "region Ahern"
        )
        XCTAssertEqual(
            labels.gridDescription(
                regionName: "  ", gridX: 1000,
                gridY: 1001
            ),
            "5 by 5 region map centered on current "
                + "region 1000, 1001"
        )
        XCTAssertEqual(
            labels.gridDescription(
                regionName: nil, gridX: 1, gridY: 2
            ),
            "5 by 5 region map centered on current "
                + "region 1, 2"
        )
    }

    func testEnglishTileDescriptions() {
        let labels = WorldMapAccessibilityLabels.english
        XCTAssertEqual(
            labels.tileDescription(
                regionName: "Ahern", gridX: 1000,
                gridY: 1000, isCurrent: false,
                isOnline: true
            ),
            "Ahern, grid 1000, 1000"
        )
        XCTAssertEqual(
            labels.tileDescription(
                regionName: "Ahern", gridX: 1000,
                gridY: 1000, isCurrent: true,
                isOnline: true
            ),
            "Ahern, grid 1000, 1000, current region"
        )
        XCTAssertEqual(
            labels.tileDescription(
                regionName: nil, gridX: 3, gridY: 4,
                isCurrent: true, isOnline: true
            ),
            "Region at grid 3, 4, current region"
        )
        XCTAssertEqual(
            labels.tileDescription(
                regionName: "Ahern", gridX: 3, gridY: 4,
                isCurrent: true, isOnline: false
            ),
            "Offline water tile at 3, 4"
        )
    }

    func testResolveDegradesPerField() {
        let labels = WorldMapAccessibilityLabels.resolve {
            key in
            switch key {
            case L10n.World.mapCenterBadgeYou:
                return "DU"
            case L10n.World.mapTileNamed:
                return "%1$@, Raster %2$lld, %3$lld"
            default:
                return key.rawValue
            }
        }
        XCTAssertEqual(labels.centerBadgeYou, "DU")
        XCTAssertEqual(
            labels.tileDescription(
                regionName: "Ahern", gridX: 1, gridY: 2,
                isCurrent: false, isOnline: true
            ),
            "Ahern, Raster 1, 2"
        )
        XCTAssertEqual(
            labels.gridDescription(
                regionName: nil, gridX: 1, gridY: 2
            ),
            WorldMapAccessibilityLabels.english
                .gridDescription(
                    regionName: nil, gridX: 1, gridY: 2
                )
        )
    }
}
