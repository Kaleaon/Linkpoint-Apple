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
        XCTAssertEqual(MapSearchTeleportPolicy.slashTeleportNotStarted(regionName: "Nowhere"),
                       "Teleport to \"Nowhere\" could not be started")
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
}
