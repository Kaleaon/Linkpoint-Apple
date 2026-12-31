// WorldMapGridSearchTeleportTests.swift — Unit tests for WorldMapTileStore,
// TeleportHistoryStore, GridSearchModels, heading-up MinimapGeometry, and
// AppContentDispatcher teleport history bindings.

import XCTest
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class WorldMapGridSearchTeleportTests: XCTestCase {
    // MARK: - TeleportHistoryStore

    func testTeleportHistoryBackForwardAndBranchTruncation() {
        let store = TeleportHistoryStore(maxEntries: 5)
        XCTAssertFalse(store.canGoBack)
        XCTAssertFalse(store.canGoForward)
        XCTAssertNil(store.current)

        store.record(TeleportHistoryRecord(regionName: "Ahern", regionHandle: 1001, x: 128, y: 128, z: 30))
        XCTAssertEqual(store.current?.regionName, "Ahern")
        XCTAssertFalse(store.canGoBack)
        XCTAssertFalse(store.canGoForward)

        // Consecutive same-region update does not duplicate history
        store.record(TeleportHistoryRecord(regionName: "Ahern", regionHandle: 1001, x: 200, y: 150, z: 42))
        XCTAssertEqual(store.entries.count, 1)
        XCTAssertEqual(store.current?.x, 200)

        store.record(TeleportHistoryRecord(regionName: "Morris", regionHandle: 1002, x: 64, y: 90, z: 25))
        store.record(TeleportHistoryRecord(regionName: "Sandbox", regionHandle: 1003, x: 10, y: 20, z: 30))
        XCTAssertEqual(store.entries.count, 3)
        XCTAssertTrue(store.canGoBack)
        XCTAssertFalse(store.canGoForward)

        let back1 = store.goBack()
        XCTAssertEqual(back1?.regionName, "Morris")
        XCTAssertTrue(store.canGoBack)
        XCTAssertTrue(store.canGoForward)

        let forward1 = store.goForward()
        XCTAssertEqual(forward1?.regionName, "Sandbox")
        XCTAssertFalse(store.canGoForward)

        // Go back and branch to a new region -> truncates forward stack
        _ = store.goBack()
        store.record(TeleportHistoryRecord(regionName: "Help Island", regionHandle: 1004, x: 128, y: 128, z: 25))
        XCTAssertEqual(store.entries.map(\.regionName), ["Ahern", "Morris", "Help Island"])
        XCTAssertFalse(store.canGoForward)
        XCTAssertTrue(store.canGoBack)

        store.clear()
        XCTAssertTrue(store.entries.isEmpty)
        XCTAssertNil(store.current)
        XCTAssertFalse(store.canGoBack)
        XCTAssertFalse(store.canGoForward)
    }

    func testTeleportHistoryEnforcesMaxEntriesAndClampsCoordinates() {
        let store = TeleportHistoryStore(maxEntries: 3)
        for i in 1 ... 5 {
            store.record(TeleportHistoryRecord(
                regionName: "Region\(i)",
                regionHandle: UInt64(i),
                x: -10,
                y: 999,
                z: 9999
            ))
        }
        XCTAssertEqual(store.entries.count, 3)
        XCTAssertEqual(store.entries.map(\.regionName), ["Region3", "Region4", "Region5"])
        XCTAssertEqual(store.current?.x, 0)
        XCTAssertEqual(store.current?.y, 255)
        XCTAssertEqual(store.current?.z, 4096)
    }

    func testAppContentDispatcherBindTeleportHistory() {
        let store = TeleportHistoryStore()
        store.record(TeleportHistoryRecord(regionName: "Ahern", regionHandle: 1, x: 128, y: 128, z: 30))
        store.record(TeleportHistoryRecord(regionName: "Morris", regionHandle: 2, x: 128, y: 128, z: 30))
        store.record(TeleportHistoryRecord(regionName: "Sandbox", regionHandle: 3, x: 128, y: 128, z: 30))
        _ = store.goBack() // current = Morris -> canGoBack = true, canGoForward = true

        let base = AppContentShellInputs(
            title: "Morris",
            subtitle: "Second Life",
            balance: "L$ 0",
            canGoBack: false,
            canGoForward: false
        )
        var backCalled = false
        var forwardCalled = false
        let bound = AppContentDispatcher.bindTeleportHistory(
            to: base,
            history: store,
            onTeleportBack: { backCalled = true },
            onTeleportForward: { forwardCalled = true }
        )
        XCTAssertTrue(bound.canGoBack)
        XCTAssertTrue(bound.canGoForward)
        bound.onTeleportBack()
        bound.onTeleportForward()
        XCTAssertTrue(backCalled)
        XCTAssertTrue(forwardCalled)
    }

    // MARK: - WorldMapTileStore & Terrain Renderer

    func testWorldMapTileStoreGridAwareURLAndNoSLFallbackOnOpenSim() {
        let store = WorldMapTileStore()
        XCTAssertEqual(store.maxEntries, 64)

        // OpenSim grid without map-server-url must NEVER fall back to Second Life hosts
        store.setGridContext(gridKey: "osgrid", rawMapServerURL: nil)
        XCTAssertNil(store.mapServerURL)
        XCTAssertNil(store.tileURL(x: 10000, y: 10000, zoomLevel: 1))

        // OpenSim grid with its own map-server-url builds URL on that host only
        store.setGridContext(gridKey: "osgrid", rawMapServerURL: "https://map.osgrid.org/tiles/")
        let osURL = store.tileURL(x: 10000, y: 10000, zoomLevel: 1)
        XCTAssertEqual(osURL?.absoluteString, "https://map.osgrid.org/tiles/map-1-10000-10000-objects.jpg")
        XCTAssertFalse(osURL?.absoluteString.contains("secondlife.com") ?? true)

        // Reject userinfo or non-http(s) URLs
        store.setGridContext(gridKey: "osgrid", rawMapServerURL: "https://user:pass@evil.example/tiles")
        XCTAssertNil(store.mapServerURL)
        XCTAssertNil(store.tileURL(x: 1000, y: 1000, zoomLevel: 1))
    }

    func testWorldMapTileStoreLRUCapAndClearOnGridSwitchOrLogout() {
        let store = WorldMapTileStore() // default 64
        store.setGridContext(gridKey: "agni", rawMapServerURL: "https://map.secondlife.com/")

        for i in 0 ..< 80 {
            store.storeTileData(Data([UInt8(i % 255), 1, 2, 3]), x: 1000 + i, y: 1000, zoomLevel: 1)
        }
        XCTAssertEqual(store.cachedCount, 64)
        // Oldest entries (0..<16) evicted
        XCTAssertNil(store.cachedTileData(x: 1000, y: 1000, zoomLevel: 1))
        XCTAssertNotNil(store.cachedTileData(x: 1079, y: 1000, zoomLevel: 1))

        // Switching grids clears cache
        store.setGridContext(gridKey: "osgrid", rawMapServerURL: nil)
        XCTAssertEqual(store.cachedCount, 0)

        // Store and clear on logout
        store.storeTileData(Data([9, 9, 9]), x: 10000, y: 10000, zoomLevel: 1)
        XCTAssertEqual(store.cachedCount, 1)
        store.clear()
        XCTAssertEqual(store.cachedCount, 0)
        XCTAssertNil(store.mapServerURL)
        XCTAssertEqual(store.currentGridKey, "")
    }

    func testWorldMapTerrainRendererAndWaterFallback() {
        // Empty heightfield renders solid waterColor
        let waterRGBA = WorldMapTerrainRenderer.renderTerrainRGBA(
            heights: [],
            gridWidth: 0,
            gridHeight: 0,
            waterHeight: 20,
            tileSize: 16
        )
        XCTAssertEqual(waterRGBA.count, 16 * 16 * 4)
        let waterPixel = WorldMapTerrainRenderer.unpackARGB(MapSearchTeleportPolicy.waterColor)
        XCTAssertEqual(waterRGBA[0], waterPixel.r)
        XCTAssertEqual(waterRGBA[1], waterPixel.g)
        XCTAssertEqual(waterRGBA[2], waterPixel.b)
        XCTAssertEqual(waterRGBA[3], waterPixel.a)

        // 2x2 heightfield: row 0 (south) = deep water (10m), row 1 (north) = high mountain (80m)
        // Output row 0 must be north (mountain), output last row must be south (deep water).
        let heights: [Float] = [10, 10, 80, 80]
        let terrainRGBA = WorldMapTerrainRenderer.renderTerrainRGBA(
            heights: heights,
            gridWidth: 2,
            gridHeight: 2,
            waterHeight: 20,
            tileSize: 16
        )
        let mountainPixel = WorldMapTerrainRenderer.unpackARGB(
            MapSearchTeleportPolicy.terrainBandColor(height: 80, waterHeight: 20)
        )
        let deepWaterPixel = WorldMapTerrainRenderer.unpackARGB(
            MapSearchTeleportPolicy.terrainBandColor(height: 10, waterHeight: 20)
        )
        // Top-left pixel (row 0 = north) -> mountain
        XCTAssertEqual(terrainRGBA[0], mountainPixel.r)
        XCTAssertEqual(terrainRGBA[1], mountainPixel.g)
        XCTAssertEqual(terrainRGBA[2], mountainPixel.b)
        // Bottom-left pixel (row 15 = south) -> deep water
        let southOffset = 15 * 16 * 4
        XCTAssertEqual(terrainRGBA[southOffset], deepWaterPixel.r)
        XCTAssertEqual(terrainRGBA[southOffset + 1], deepWaterPixel.g)
        XCTAssertEqual(terrainRGBA[southOffset + 2], deepWaterPixel.b)

        // Fallback tile color: offline/nil -> waterColor, online -> terrainBandColor
        XCTAssertEqual(
            WorldMapTerrainRenderer.fallbackTileARGB(block: nil, isCurrentRegion: false),
            MapSearchTeleportPolicy.waterColor
        )
        let onlineBlock = MapSearchTeleportPolicy.MapBlock(x: 1000, y: 1000, name: "Ahern", access: 13, waterHeight: 20, agents: 5)
        XCTAssertEqual(
            WorldMapTerrainRenderer.fallbackTileARGB(block: onlineBlock, isCurrentRegion: false),
            MapSearchTeleportPolicy.terrainBandColor(height: 25, waterHeight: 20)
        )
    }

    func testWorldMapAccessibilityAnnouncements() {
        let selection = MapTapResult.onlineRegion(
            gridX: 1000,
            gridY: 1000,
            localX: 128,
            localY: 64,
            regionName: "Ahern",
            access: 13,
            regionHandle: MapSearchTeleportPolicy.regionHandle(gridX: 1000, gridY: 1000)
        )
        let summary = WorldMapAccessibility.canvasSummary(
            currentRegionName: "Ahern",
            visibleOnlineRegionCount: 3,
            selectedRegion: selection
        )
        XCTAssertTrue(summary.contains("Ahern"))
        XCTAssertTrue(summary.contains("3 online regions visible"))
        XCTAssertTrue(summary.contains("General"))
        XCTAssertTrue(summary.contains("128 east"))

        let waterSummary = WorldMapAccessibility.selectionSummary(.offlineWater(gridX: 1001, gridY: 1001))
        XCTAssertTrue(waterSummary.contains("teleport unavailable"))
    }

    // MARK: - GridSearchModels & Inspector Policy

    func testGridSearchPlaceAndEventInspectorTeleportAndCoords() {
        // Place with valid global coords -> byHandle (never parcel title as region)
        let place = GridSearchPlaceResult(
            id: "parcel-1",
            name: "Cozy Cafe",
            description: "Coffee by the sea",
            simName: "Ahern",
            globalX: 256000 + 128,
            globalY: 256000 + 64,
            globalZ: 30,
            flags: 0x01,
            dwell: 42.5,
            area: 1024
        )
        XCTAssertEqual(place.directoryCoords.gridX, 1000)
        XCTAssertEqual(place.directoryCoords.gridY, 1000)
        XCTAssertEqual(place.directoryCoords.localX, 128)
        XCTAssertEqual(place.directoryCoords.localY, 64)
        XCTAssertEqual(place.directoryCoords.maturityLabel, "Moderate")
        if case .byHandle(let handle, let x, let y, let z, let label) = place.inspectorTeleport {
            XCTAssertEqual(handle, MapSearchTeleportPolicy.regionHandle(gridX: 1000, gridY: 1000))
            XCTAssertEqual(x, 128)
            XCTAssertEqual(y, 64)
            XCTAssertEqual(z, 30)
            XCTAssertEqual(label, "Cozy Cafe (128, 64, 30)")
        } else {
            XCTFail("Expected byHandle teleport for place with global coordinates")
        }

        // Event with zero globals -> falls back to simName (not event title)
        let event = GridSearchEventResult(
            id: 77,
            name: "Live Jazz Night",
            category: "Live Music",
            dateText: "8:00 PM SLT",
            simName: "Morris",
            globalX: 0,
            globalY: 0,
            globalZ: 25,
            flags: 0x02
        )
        XCTAssertEqual(event.directoryCoords.maturityLabel, "Adult")
        XCTAssertEqual(event.inspectorTeleport, .bySimName(name: "Morris", x: 1, y: 1, z: 25))

        // Accessibility labels are descriptive
        let placeA11y = GridSearchAccessibility.placeLabel(place)
        XCTAssertTrue(placeA11y.contains("Cozy Cafe"))
        XCTAssertTrue(placeA11y.contains("Ahern"))
        XCTAssertTrue(placeA11y.contains("Moderate"))
    }

    func testGridSearchGroupJoinFeePolicy() {
        XCTAssertTrue(GridSearchGroupJoinPolicy.canJoin(openEnrollment: true, isMember: false))
        XCTAssertFalse(GridSearchGroupJoinPolicy.canJoin(openEnrollment: false, isMember: false))
        XCTAssertFalse(GridSearchGroupJoinPolicy.canJoin(openEnrollment: true, isMember: true))

        XCTAssertTrue(GridSearchGroupJoinPolicy.requiresFeeConfirmation(openEnrollment: true, membershipFee: 50, isMember: false))
        XCTAssertFalse(GridSearchGroupJoinPolicy.requiresFeeConfirmation(openEnrollment: true, membershipFee: 0, isMember: false))
        XCTAssertFalse(GridSearchGroupJoinPolicy.requiresFeeConfirmation(openEnrollment: false, membershipFee: 50, isMember: false))
        XCTAssertFalse(GridSearchGroupJoinPolicy.requiresFeeConfirmation(openEnrollment: true, membershipFee: 50, isMember: true))

        let prompt = GridSearchGroupJoinPolicy.joinFeePrompt(groupName: "Builders Guild", membershipFee: 100)
        XCTAssertTrue(prompt.contains("Builders Guild"))
        XCTAssertTrue(prompt.contains("L$ 100"))
    }

    // MARK: - Minimap Heading Yaw & Rotate Toggle

    func testMinimapHeadingYawAndRotationRoundTrip() {
        // Looking north (dy > 0, dx == 0) -> yaw 0
        let northYaw = MinimapGeometry.cameraYawRadians(
            fromCameraPosition: (x: 128, y: 120),
            focus: (x: 128, y: 140)
        )
        XCTAssertNotNil(northYaw)
        XCTAssertEqual(northYaw ?? 99, 0, accuracy: 0.001)

        // Looking east (dx > 0, dy == 0) -> bearing +90°, yaw -pi/2
        let eastYaw = MinimapGeometry.cameraYawRadians(
            fromCameraPosition: (x: 120, y: 128),
            focus: (x: 140, y: 128)
        )
        XCTAssertNotNil(eastYaw)
        XCTAssertEqual(eastYaw ?? 99, -Float.pi / 2, accuracy: 0.001)

        // Facing east (yaw = -pi/2), a point 10m east of self should project directly UP (+10m on screen)
        let rotated = MinimapGeometry.rotatedOffset(dx: 10, dy: 0, headingYawRadians: -Float.pi / 2)
        XCTAssertEqual(rotated.dx, 0, accuracy: 0.001)
        XCTAssertEqual(rotated.dy, 10, accuracy: 0.001)

        // Inverse rotation recovers original world offset
        let unrotated = MinimapGeometry.unrotatedOffset(screenDx: rotated.dx, screenDy: rotated.dy, headingYawRadians: -Float.pi / 2)
        XCTAssertEqual(unrotated.dx, 10, accuracy: 0.001)
        XCTAssertEqual(unrotated.dy, 0, accuracy: 0.001)

        // Body yaw conversion (0 rad = +X east -> -pi/2 camera yaw, bearing +90° east)
        let bodyEastYaw = MinimapGeometry.cameraYawRadians(fromBodyYaw: 0)
        XCTAssertEqual(bodyEastYaw, -Float.pi / 2, accuracy: 0.001)

        // Status line reflects heading-up vs north-up
        let snap = MinimapSnapshot(
            regionName: "Ahern",
            regionHandle: 1000,
            selfPosition: (128, 128, 30),
            markers: [],
            waypoint: nil,
            isVectorGrid: false,
            cameraYawRadians: 0.5
        )
        XCTAssertTrue(snap.statusLine(zoom: .medium, rotateWithHeading: true).contains("heading-up"))
        XCTAssertTrue(snap.statusLine(zoom: .medium, rotateWithHeading: false).contains("north-up"))
    }

    // MARK: - More Hub Routing Consolidation

    func testAppContentDispatcherMoreDestinationForGridSearchAndOutfits() {
        XCTAssertEqual(AppContentDispatcher.moreDestination(for: .gridSearch), .gridSearch)
        XCTAssertEqual(AppContentDispatcher.moreDestination(for: .outfits), .outfits)
        XCTAssertEqual(AppContentDispatcher.moreDestination(for: .inventory), .hostHandled)
        XCTAssertEqual(AppContentDispatcher.moreDestination(for: .settings), .hostHandled)
        XCTAssertEqual(AppContentDispatcher.moreDestination(for: .groups), .hostHandled)
    }

    // MARK: - TeleportHistoryStore Direct Selection

    func testTeleportHistorySelectByIndexAndIdWithoutTruncating() {
        let store = TeleportHistoryStore(maxEntries: 10)
        let ahern = TeleportHistoryRecord(regionName: "Ahern", regionHandle: 1001, x: 128, y: 128, z: 30)
        let morris = TeleportHistoryRecord(regionName: "Morris", regionHandle: 1002, x: 64, y: 90, z: 25)
        let sandbox = TeleportHistoryRecord(regionName: "Sandbox", regionHandle: 1003, x: 10, y: 20, z: 30)
        store.record(ahern)
        store.record(morris)
        store.record(sandbox)

        // Direct selection by index moves cursor without dropping entries
        let selectedFirst = store.select(index: 0)
        XCTAssertEqual(selectedFirst?.id, ahern.id)
        XCTAssertEqual(store.entries.count, 3)
        XCTAssertFalse(store.canGoBack)
        XCTAssertTrue(store.canGoForward)

        // Direct selection by UUID jumps to middle entry
        let selectedMiddle = store.select(id: morris.id)
        XCTAssertEqual(selectedMiddle?.regionName, "Morris")
        XCTAssertTrue(store.canGoBack)
        XCTAssertTrue(store.canGoForward)
        XCTAssertEqual(store.entries.count, 3)

        // Out-of-bounds index and unknown UUID return nil without altering cursor
        XCTAssertNil(store.select(index: -1))
        XCTAssertNil(store.select(index: 99))
        XCTAssertNil(store.select(id: UUID()))
        XCTAssertEqual(store.current?.id, morris.id)
    }

    // MARK: - GridSearchGroupResult -> SearchActionsPolicy.GroupModalProfile

    func testGridSearchGroupResultConvertsToModalProfileAndPolicy() {
        let groupId = UUID()
        let founderId = UUID()
        let insigniaId = UUID()
        let group = GridSearchGroupResult(
            id: groupId,
            name: "Builders Guild",
            charter: "Constructive collaboration",
            memberCount: 88,
            roleCount: 4,
            openEnrollment: true,
            membershipFee: 250,
            isMember: false,
            memberTitle: "Apprentice",
            insigniaId: insigniaId,
            founderId: founderId,
            founderName: "Ada Builder"
        )
        let profile = group.toModalProfile()
        XCTAssertEqual(profile.name, "Builders Guild")
        XCTAssertEqual(profile.memberCount, 88)
        XCTAssertEqual(profile.roleCount, 4)
        XCTAssertEqual(profile.openEnrollment, true)
        XCTAssertEqual(profile.membershipFee, 250)
        XCTAssertEqual(profile.charter, "Constructive collaboration")
        XCTAssertEqual(profile.memberTitle, "Apprentice")
        XCTAssertEqual(profile.insigniaId, insigniaId)
        XCTAssertEqual(profile.founderId, founderId)

        XCTAssertTrue(SearchActionsPolicy.feeBannerVisible(profile, isMember: group.isMember))
        XCTAssertTrue(SearchActionsPolicy.founderButtonVisible(profile, needsFeeConfirmation: false))
        XCTAssertEqual(SearchActionsPolicy.joinLabel(profile), "Join Group (L$250)")
        XCTAssertEqual(SearchActionsPolicy.confirmJoinLabel(profile), "Confirm Join (L$250)")
    }

    // MARK: - Grid-Aware Destination Guide Catalog

    func testDestinationGuideCatalogIsStrictlyGridAware() {
        XCTAssertTrue(DestinationGuideCatalog.isSupported(gridKey: "agni"))
        XCTAssertTrue(DestinationGuideCatalog.isSupported(gridKey: "ADITI"))
        let slDestinations = DestinationGuideCatalog.destinations(forGridKey: "agni")
        XCTAssertFalse(slDestinations.isEmpty)
        XCTAssertFalse(DestinationGuideCatalog.categories(forGridKey: "agni").isEmpty)
        for item in slDestinations {
            XCTAssertNotNil(item.parsedDestination, "Expected valid SLurl for \(item.name)")
        }

        // OpenSim, Local Region, custom, and empty grids must never show SL destinations
        for nonSlGrid in ["osgrid", "kitely", "local", "custom-grid", "", "   "] {
            XCTAssertFalse(DestinationGuideCatalog.isSupported(gridKey: nonSlGrid))
            XCTAssertTrue(DestinationGuideCatalog.destinations(forGridKey: nonSlGrid).isEmpty)
            XCTAssertTrue(DestinationGuideCatalog.categories(forGridKey: nonSlGrid).isEmpty)
        }
        XCTAssertFalse(DestinationGuideCatalog.isSupported(gridKey: nil))

        // Explicit custom catalog works on custom grids without SL URLs
        let custom = [
            DestinationGuideItem(
                id: "os-plaza",
                name: "Wright Plaza",
                category: "Welcome",
                summary: "OSGrid central hub",
                slurl: "Wright Plaza/128/128/25"
            ),
        ]
        XCTAssertTrue(DestinationGuideCatalog.isSupported(gridKey: "osgrid", customCatalog: custom))
        XCTAssertEqual(DestinationGuideCatalog.destinations(forGridKey: "osgrid", customCatalog: custom), custom)
    }

    func testDestinationGuideServiceParsesLiveFeedAndValidatesThumbnailsAndSlurls() {
        let json = """
        {
          "categories": [
            {
              "name": "Editor's Picks",
              "destinations": [
                {
                  "id": "dest-1",
                  "name": "Calas Galadhon",
                  "summary": "Scenic botanical gardens and romantic trails.",
                  "slurl": "https://maps.secondlife.com/secondlife/Calas%20Galadhon/128/128/25",
                  "maturity": "Moderate",
                  "thumbnail_url": "https://secondlife.com/images/calas.jpg",
                  "traffic_count": 42
                },
                {
                  "id": "dest-insecure-thumb",
                  "name": "HTTP Thumb Park",
                  "summary": "Entry with non-HTTPS thumbnail should drop only the thumbnail.",
                  "slurl": "secondlife://Ahern/128/128/25",
                  "thumbnail_url": "http://secondlife.com/images/insecure.jpg",
                  "traffic_count": 7
                },
                {
                  "id": "dest-private-thumb",
                  "name": "Private IP Thumb Park",
                  "summary": "Entry with loopback thumbnail should drop only the thumbnail.",
                  "slurl": "secondlife://Morris/128/128/25",
                  "thumbnail_url": "https://127.0.0.1/secret.png"
                },
                {
                  "id": "dest-bad-slurl",
                  "name": "Broken Venue",
                  "summary": "Malformed SLurl must be dropped completely.",
                  "slurl": "secondlife://Ahern//bad"
                }
              ]
            },
            {
              "name": "Music",
              "destinations": [
                {
                  "id": "dest-2",
                  "name": "Fogbound Blues",
                  "summary": "Live blues venue.",
                  "slurl": "secondlife://Fogbound/100/120/24",
                  "traffic": 19
                }
              ]
            }
          ]
        }
        """

        let parsed = DestinationGuideService.parseFeed(data: Data(json.utf8))
        XCTAssertEqual(parsed.count, 4)

        XCTAssertEqual(parsed[0].id, "dest-1")
        XCTAssertEqual(parsed[0].name, "Calas Galadhon")
        XCTAssertEqual(parsed[0].category, "Editor's Picks")
        XCTAssertEqual(parsed[0].maturity, "Moderate")
        XCTAssertEqual(parsed[0].thumbnailURL, "https://secondlife.com/images/calas.jpg")
        XCTAssertEqual(parsed[0].trafficCount, 42)
        XCTAssertNotNil(parsed[0].parsedDestination)

        XCTAssertEqual(parsed[1].id, "dest-insecure-thumb")
        XCTAssertNil(parsed[1].thumbnailURL)
        XCTAssertEqual(parsed[1].trafficCount, 7)

        XCTAssertEqual(parsed[2].id, "dest-private-thumb")
        XCTAssertNil(parsed[2].thumbnailURL)

        XCTAssertEqual(parsed[3].id, "dest-2")
        XCTAssertEqual(parsed[3].category, "Music")
        XCTAssertEqual(parsed[3].trafficCount, 19)

        // Direct thumbnail URL validation checks
        XCTAssertNotNil(DestinationGuideService.validatedThumbnailURL("https://secondlife.com/thumb.png"))
        XCTAssertNil(DestinationGuideService.validatedThumbnailURL("http://secondlife.com/thumb.png"))
        XCTAssertNil(DestinationGuideService.validatedThumbnailURL("https://localhost/thumb.png"))
        XCTAssertNil(DestinationGuideService.validatedThumbnailURL("https://192.168.1.10/thumb.png"))
        XCTAssertNil(DestinationGuideService.validatedThumbnailURL("javascript:alert(1)"))
    }

    func testDestinationGuideServiceTrafficCountRejectsBooleansAndSaturates() throws {
        let entries: [[String: Any]] = [
            ["name": "Bool Traffic", "slurl": "secondlife://Ahern/128/128/25",
             "traffic_count": true, "traffic": 19],
            ["name": "Huge Traffic", "slurl": "secondlife://Morris/128/128/25",
             "traffic_count": 1e30],
            ["name": "Fractional Traffic", "slurl": "secondlife://Fogbound/100/120/24",
             "traffic_count": 42.6],
            ["name": "Negative Traffic", "slurl": "secondlife://DaBoom/128/128/25",
             "traffic_count": -5],
            ["name": "String Traffic", "slurl": "secondlife://Waterhead/128/128/25",
             "traffic_count": "17"],
        ]
        let data = try JSONSerialization.data(withJSONObject: entries)
        let parsed = DestinationGuideService.parseFeed(data: data)
        XCTAssertEqual(parsed.count, 5)
        XCTAssertEqual(parsed[0].trafficCount, 19)
        XCTAssertEqual(parsed[1].trafficCount, Int.max)
        XCTAssertEqual(parsed[2].trafficCount, 43)
        XCTAssertNil(parsed[3].trafficCount)
        XCTAssertEqual(parsed[4].trafficCount, 17)
    }

    func testDestinationGuideServiceCapsFeedItemCount() throws {
        let entries: [[String: Any]] = (0 ..< DestinationGuideService.maxFeedItems + 5).map {
            ["name": "Venue \($0)", "slurl": "secondlife://Ahern/128/128/25"]
        }
        let data = try JSONSerialization.data(withJSONObject: entries)
        let parsed = DestinationGuideService.parseFeed(data: data)
        XCTAssertEqual(parsed.count, DestinationGuideService.maxFeedItems)
    }

    func testDestinationGuideCatalogFiltersByCategoryAndSearchQuery() {
        let items = DestinationGuideCatalog.secondLifeCuratedDestinations

        let all = DestinationGuideCatalog.filter(items, category: "All", query: "")
        XCTAssertEqual(all.count, items.count)

        let byName = DestinationGuideCatalog.filter(items, category: "All", query: "builders")
        XCTAssertEqual(byName.map(\.id), ["sl-builders-brewery"])

        let byCategoryText = DestinationGuideCatalog.filter(items, category: "All", query: "music")
        XCTAssertEqual(byCategoryText.map(\.id), ["sl-london-city"])

        let bySummary = DestinationGuideCatalog.filter(items, category: "Newcomer Friendly", query: "orientation")
        XCTAssertEqual(bySummary.map(\.id), ["sl-welcome-hub", "sl-help-island"])

        let noMatch = DestinationGuideCatalog.filter(items, category: "Social & Music", query: "sandbox")
        XCTAssertTrue(noMatch.isEmpty)
    }

    func testDestinationGuideServiceCachesPerGridWithTTLAndForceRefresh() async {
        final class MutableState: @unchecked Sendable {
            var now = Date(timeIntervalSince1970: 1_700_000_000)
            var fetchCount = 0
        }
        let state = MutableState()
        let payload = Data(
            """
            [
              {
                "id": "live-1",
                "name": "Live Hub",
                "category": "Featured",
                "summary": "Live destination entry",
                "slurl": "secondlife://Welcome%20Hub/128/128/25",
                "thumbnail_url": "https://secondlife.com/live.jpg",
                "traffic_count": 33
              }
            ]
            """.utf8
        )

        let service = DestinationGuideService(
            cacheTTL: 60,
            fetcher: { url in
                state.fetchCount += 1
                let response = HTTPURLResponse(
                    url: url,
                    statusCode: 200,
                    httpVersion: nil,
                    headerFields: nil
                )!
                return (payload, response)
            },
            clock: { state.now }
        )

        let first = await service.fetchDestinations(forGridKey: "agni")
        XCTAssertEqual(first.source, .live)
        XCTAssertEqual(first.items.count, 1)
        XCTAssertEqual(state.fetchCount, 1)

        // Within TTL: served from cache without refetching
        state.now = state.now.addingTimeInterval(30)
        let cached = await service.fetchDestinations(forGridKey: "AGNI")
        XCTAssertEqual(cached.source, .live)
        XCTAssertEqual(state.fetchCount, 1)

        // Different Second Life grid key (`aditi`) has its own cache bucket
        let aditi = await service.fetchDestinations(forGridKey: "aditi")
        XCTAssertEqual(aditi.source, .live)
        XCTAssertEqual(state.fetchCount, 2)

        // Force refresh bypasses TTL
        let refreshed = await service.fetchDestinations(forGridKey: "agni", forceRefresh: true)
        XCTAssertEqual(refreshed.source, .live)
        XCTAssertEqual(state.fetchCount, 3)

        // After TTL expiry, cache entry is refreshed
        state.now = state.now.addingTimeInterval(61)
        let expired = await service.fetchDestinations(forGridKey: "agni")
        XCTAssertEqual(expired.source, .live)
        XCTAssertEqual(state.fetchCount, 4)
    }

    func testDestinationGuideServiceFallsBackOfflineOnHttpAndDecodeErrors() async {
        // 1. HTTP 503 error falls back to curated Second Life destinations
        let httpErrorService = DestinationGuideService(
            fetcher: { url in
                let response = HTTPURLResponse(
                    url: url,
                    statusCode: 503,
                    httpVersion: nil,
                    headerFields: nil
                )!
                return (Data(), response)
            }
        )
        let httpFallback = await httpErrorService.fetchDestinations(forGridKey: "agni")
        XCTAssertEqual(httpFallback.source, .offlineFallback)
        XCTAssertTrue(httpFallback.isOfflineFallback)
        XCTAssertEqual(httpFallback.items, DestinationGuideCatalog.secondLifeCuratedDestinations)

        // 2. Network transport error falls back to curated Second Life destinations
        let transportErrorService = DestinationGuideService(
            fetcher: { _ in
                throw URLError(.notConnectedToInternet)
            }
        )
        let transportFallback = await transportErrorService.fetchDestinations(forGridKey: "aditi")
        XCTAssertEqual(transportFallback.source, .offlineFallback)
        XCTAssertEqual(transportFallback.items, DestinationGuideCatalog.secondLifeCuratedDestinations)

        // 3. Invalid payload / unparseable JSON falls back to curated Second Life destinations
        let decodeErrorService = DestinationGuideService(
            fetcher: { url in
                let response = HTTPURLResponse(
                    url: url,
                    statusCode: 200,
                    httpVersion: nil,
                    headerFields: nil
                )!
                return (Data("not valid json or slurls".utf8), response)
            }
        )
        let decodeFallback = await decodeErrorService.fetchDestinations(forGridKey: "agni")
        XCTAssertEqual(decodeFallback.source, .offlineFallback)
        XCTAssertEqual(decodeFallback.items, DestinationGuideCatalog.secondLifeCuratedDestinations)

        // 4. Non-Second Life grids never trigger network fetch or Second Life fallback
        final class Counter: @unchecked Sendable { var calls = 0 }
        let counter = Counter()
        let isolatedService = DestinationGuideService(
            fetcher: { url in
                counter.calls += 1
                let response = HTTPURLResponse(
                    url: url,
                    statusCode: 200,
                    httpVersion: nil,
                    headerFields: nil
                )!
                return (Data(), response)
            }
        )
        let osgrid = await isolatedService.fetchDestinations(forGridKey: "osgrid")
        XCTAssertEqual(osgrid.source, .unavailable)
        XCTAssertTrue(osgrid.items.isEmpty)
        XCTAssertEqual(counter.calls, 0)

        let custom = [
            DestinationGuideItem(
                id: "custom-1",
                name: "Local Plaza",
                category: "Welcome",
                summary: "Custom grid hub",
                slurl: "Local Plaza/128/128/25"
            ),
        ]
        let customResult = await isolatedService.fetchDestinations(forGridKey: "osgrid", customCatalog: custom)
        XCTAssertEqual(customResult.source, .custom)
        XCTAssertEqual(customResult.items, custom)
        XCTAssertEqual(counter.calls, 0)
    }

    // MARK: - Live Directory Wire Codecs

    func testDirectoryWireCodecParcelEventAndJoinGroupRoundTrips() {
        XCTAssertEqual(DirectoryWireCodec.parcelInfoRequestLow, 54)
        XCTAssertEqual(DirectoryWireCodec.parcelInfoReplyLow, 55)
        XCTAssertEqual(DirectoryWireCodec.eventInfoRequestLow, 179)
        XCTAssertEqual(DirectoryWireCodec.eventInfoReplyLow, 180)
        XCTAssertEqual(DirectoryWireCodec.joinGroupRequestLow, 343)
        XCTAssertEqual(DirectoryWireCodec.joinGroupReplyLow, 344)

        let agentId = UUID()
        let sessionId = UUID()
        let parcelId = UUID()
        let groupId = UUID()

        // Request encoders produce expected payload byte lengths
        XCTAssertEqual(
            DirectoryWireCodec.encodeParcelInfoRequest(agentId: agentId, sessionId: sessionId, parcelId: parcelId).count,
            48
        )
        XCTAssertEqual(
            DirectoryWireCodec.encodeEventInfoRequest(agentId: agentId, sessionId: sessionId, eventId: 4242).count,
            36
        )
        XCTAssertEqual(
            DirectoryWireCodec.encodeJoinGroupRequest(agentId: agentId, sessionId: sessionId, groupId: groupId).count,
            48
        )

        // JoinGroupReply (Low 344) round-trip
        var joinReply = Data()
        withUnsafeBytes(of: agentId.uuid) { joinReply.append(contentsOf: $0) }
        withUnsafeBytes(of: groupId.uuid) { joinReply.append(contentsOf: $0) }
        joinReply.append(1) // success = true
        let decodedJoin = DirectoryWireCodec.decodeJoinGroupReply(joinReply)
        XCTAssertEqual(decodedJoin?.agentId, agentId)
        XCTAssertEqual(decodedJoin?.groupId, groupId)
        XCTAssertEqual(decodedJoin?.success, true)
        XCTAssertNil(DirectoryWireCodec.decodeJoinGroupReply(Data([0, 1, 2])))
    }

    // MARK: - TeleportStore Directory Search, Group Join & Host-Scoped Teleport

    @MainActor
    func testTeleportStoreDirectorySearchHandlerAndLocalCacheFallback() async {
        let store = TeleportStore()
        store.bindSession(gridKey: "agni", name: "Resident")
        var capturedQuery: String?
        let expectedPlace = GridSearchPlaceResult(
            id: "p-1",
            name: "Builders Plaza",
            description: "Sandbox hub",
            simName: "BuildersRegion",
            globalX: 256_128,
            globalY: 256_064,
            globalZ: 24,
            flags: 0x01,
            dwell: 120,
            area: 2048
        )
        store.directorySearchHandler = { _, query, completion in
            capturedQuery = query
            completion(.success(GridSearchResultsPage(places: [expectedPlace])))
        }

        store.performGridSearch(tab: .places, query: "Builders")
        await Task.yield()
        XCTAssertEqual(capturedQuery, "Builders")
        XCTAssertFalse(store.gridSearchLoading)
        XCTAssertNil(store.gridSearchStatusMessage)
        XCTAssertEqual(store.gridSearchResults.places, [expectedPlace])

        // Removing the live handler falls back cleanly to local session cache
        store.directorySearchHandler = nil
        store.performGridSearch(tab: .places, query: "anything")
        XCTAssertFalse(store.gridSearchLoading)
        XCTAssertNotNil(store.gridSearchStatusMessage)
    }

    @MainActor
    func testTeleportStoreJoinGroupHandlerAndHostScopedInspectorTeleport() async {
        let store = TeleportStore()
        store.bindSession(gridKey: "agni", name: "Resident")
        let groupId = UUID()
        let group = GridSearchGroupResult(
            id: groupId,
            name: "Builders",
            charter: "Build kindly.",
            memberCount: 10,
            openEnrollment: true,
            membershipFee: 0,
            isMember: false
        )
        store.directorySearchHandler = { _, _, completion in
            completion(.success(GridSearchResultsPage(groups: [group])))
        }
        store.performGridSearch(tab: .groups, query: "Builders")
        await Task.yield()
        XCTAssertEqual(store.gridSearchResults.groups.count, 1)

        var joinedId: UUID?
        store.joinGroupHandler = { id, completion in
            joinedId = id
            completion(.success(true))
        }

        var callbackSuccess = false
        store.joinDirectoryGroup(groupId: groupId, name: "Builders") { ok, _ in
            callbackSuccess = ok
        }
        await Task.yield()
        XCTAssertEqual(joinedId, groupId)
        XCTAssertTrue(callbackSuccess)
        XCTAssertEqual(store.gridSearchResults.groups.first?.isMember, true)

        // Host-scoped inspector teleport routes via SearchActionsPolicy.dialogTeleportRoute
        var dispatchedHandle: UInt64?
        store.onDispatchRegionHandleTeleport = { handle, _, _, _, _ in
            dispatchedHandle = handle
        }
        let coords = MapSearchTeleportPolicy.directoryCoords(
            globalX: 256_128,
            globalY: 256_064,
            globalZ: 24,
            flags: 0x01
        )
        store.teleportFromInspector(name: "Builders Plaza", simName: "BuildersRegion", coords: coords)
        await Task.yield()
        XCTAssertEqual(dispatchedHandle, coords.regionHandle)
    }

    // MARK: - DirectoryWireCodec ParcelInfo (55) & EventInfo (180) Round-Trips

    func testDirectoryWireCodecParcelInfoAndEventInfoRoundTrips() {
        let agentId = UUID()
        let parcelId = UUID()
        let ownerId = UUID()
        let snapshotId = UUID()

        func appendUUID(_ uuid: UUID, to data: inout Data) {
            withUnsafeBytes(of: uuid.uuid) { data.append(contentsOf: $0) }
        }
        func appendVarStr1(_ text: String, to data: inout Data) {
            var bytes = Array(text.utf8)
            bytes.append(0)
            data.append(UInt8(bytes.count))
            data.append(contentsOf: bytes)
        }
        func appendVarStr2(_ text: String, to data: inout Data) {
            var bytes = Array(text.utf8)
            bytes.append(0)
            var len = UInt16(bytes.count).littleEndian
            withUnsafeBytes(of: &len) { data.append(contentsOf: $0) }
            data.append(contentsOf: bytes)
        }
        func appendInt32LE(_ value: Int32, to data: inout Data) {
            var le = value.littleEndian
            withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
        }
        func appendUInt32LE(_ value: UInt32, to data: inout Data) {
            var le = value.littleEndian
            withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
        }
        func appendFloat32LE(_ value: Float, to data: inout Data) {
            var bits = value.bitPattern.littleEndian
            withUnsafeBytes(of: &bits) { data.append(contentsOf: $0) }
        }
        func appendFloat64LE(_ value: Double, to data: inout Data) {
            var bits = value.bitPattern.littleEndian
            withUnsafeBytes(of: &bits) { data.append(contentsOf: $0) }
        }

        // ParcelInfoReply (Low 55)
        var parcelBody = Data()
        appendUUID(agentId, to: &parcelBody)
        appendUUID(parcelId, to: &parcelBody)
        appendUUID(ownerId, to: &parcelBody)
        appendVarStr1("Skyline Hub", to: &parcelBody)
        appendVarStr1("Welcome plaza", to: &parcelBody)
        appendInt32LE(4096, to: &parcelBody) // actualArea
        appendInt32LE(4096, to: &parcelBody) // billableArea
        parcelBody.append(0x01) // flags (Moderate)
        appendFloat32LE(256_128.0, to: &parcelBody)
        appendFloat32LE(256_064.0, to: &parcelBody)
        appendFloat32LE(28.0, to: &parcelBody)
        appendVarStr1("SkylineSim", to: &parcelBody)
        appendUUID(snapshotId, to: &parcelBody)
        appendFloat32LE(512.5, to: &parcelBody)

        let decodedPlace = DirectoryWireCodec.decodeParcelInfoReply(parcelBody)
        XCTAssertEqual(decodedPlace?.id, parcelId.uuidString)
        XCTAssertEqual(decodedPlace?.name, "Skyline Hub")
        XCTAssertEqual(decodedPlace?.description, "Welcome plaza")
        XCTAssertEqual(decodedPlace?.simName, "SkylineSim")
        XCTAssertEqual(decodedPlace?.globalX, 256_128.0)
        XCTAssertEqual(decodedPlace?.globalY, 256_064.0)
        XCTAssertEqual(decodedPlace?.globalZ, 28.0)
        XCTAssertEqual(decodedPlace?.area, 4096)
        XCTAssertEqual(decodedPlace?.dwell, 512.5)
        XCTAssertEqual(decodedPlace?.needsDetailHydration, false)
        XCTAssertNotEqual(decodedPlace?.inspectorTeleport, .unavailable)
        XCTAssertNil(DirectoryWireCodec.decodeParcelInfoReply(Data([1, 2, 3])))

        // EventInfoReply (Low 180)
        var eventBody = Data()
        appendUUID(agentId, to: &eventBody)
        appendUInt32LE(9001, to: &eventBody) // eventId
        appendVarStr1("Host Resident", to: &eventBody) // creator
        appendVarStr1("Live Jazz Night", to: &eventBody) // name
        appendVarStr1("Live Music", to: &eventBody) // category
        appendVarStr2("Smooth acoustic set by the pier.", to: &eventBody) // desc
        appendVarStr1("08/15 19:00", to: &eventBody) // date
        appendUInt32LE(1_755_284_400, to: &eventBody) // dateUtc
        appendUInt32LE(90, to: &eventBody) // duration
        appendUInt32LE(1, to: &eventBody) // cover flag
        appendUInt32LE(50, to: &eventBody) // amount
        appendVarStr1("JazzHarbor", to: &eventBody) // simName
        appendFloat64LE(256_200.0, to: &eventBody)
        appendFloat64LE(256_150.0, to: &eventBody)
        appendFloat64LE(24.0, to: &eventBody)
        appendUInt32LE(0x01, to: &eventBody) // flags

        let decodedEvent = DirectoryWireCodec.decodeEventInfoReply(eventBody)
        XCTAssertEqual(decodedEvent?.id, 9001)
        XCTAssertEqual(decodedEvent?.name, "Live Jazz Night")
        XCTAssertEqual(decodedEvent?.category, "Live Music")
        XCTAssertEqual(decodedEvent?.dateText, "08/15 19:00")
        XCTAssertEqual(decodedEvent?.durationMinutes, 90)
        XCTAssertEqual(decodedEvent?.coverAmount, 50)
        XCTAssertEqual(decodedEvent?.description, "Smooth acoustic set by the pier.")
        XCTAssertEqual(decodedEvent?.simName, "JazzHarbor")
        XCTAssertEqual(decodedEvent?.globalX, 256_200.0)
        XCTAssertEqual(decodedEvent?.globalY, 256_150.0)
        XCTAssertEqual(decodedEvent?.globalZ, 24.0)
        XCTAssertEqual(decodedEvent?.needsDetailHydration, false)
        XCTAssertNotEqual(decodedEvent?.inspectorTeleport, .unavailable)
        XCTAssertNil(DirectoryWireCodec.decodeEventInfoReply(Data([1, 2, 3])))
    }

    // MARK: - Gateway Detail Hydration, Caching, Timeout & Groups Fallback

    func testDirectorySearchGatewayDetailHydrationAndGroupsUnsupportedFallback() {
        let pending = PendingBaseDirectorySearchGateway()
        let parcelId = UUID()
        let groupId = UUID()

        var placeOutcome: DirectoryGatewayOutcome<GridSearchPlaceResult>?
        pending.fetchPlaceDetail(parcelId: parcelId, hasSession: true) { placeOutcome = $0 }
        if case .unsupported = placeOutcome {} else {
            XCTFail("Expected .unsupported for PendingBaseDirectorySearchGateway.fetchPlaceDetail")
        }

        var eventOutcome: DirectoryGatewayOutcome<GridSearchEventResult>?
        pending.fetchEventDetail(eventId: 77, hasSession: false) { eventOutcome = $0 }
        if case .failed = eventOutcome {} else {
            XCTFail("Expected .failed when disconnected")
        }

        var groupOutcome: DirectoryGatewayOutcome<GridSearchGroupResult>?
        pending.fetchGroupProfile(groupId: groupId, hasSession: true) { groupOutcome = $0 }
        if case .unsupported = groupOutcome {} else {
            XCTFail("Expected .unsupported for PendingBaseDirectorySearchGateway.fetchGroupProfile")
        }

        let resolvedPlace = GridSearchPlaceResult(
            id: parcelId.uuidString,
            name: "Art Pier",
            simName: "PierRegion",
            globalX: 256_100,
            globalY: 256_120,
            globalZ: 22
        )
        let resolvedGroup = GridSearchGroupResult(
            id: groupId,
            name: "Creators Guild",
            charter: "Share builds.",
            memberCount: 42,
            roleCount: 4,
            openEnrollment: true,
            membershipFee: 25,
            isMember: false
        )
        let liveGateway = LiveDirectorySearchGateway(
            hasSessionProvider: { true },
            searchHandler: { tab, _, completion in
                if tab == .groups {
                    completion(.unsupported)
                } else {
                    completion(.live(.empty))
                }
            },
            joinGroupHandler: { _, completion in completion(.live(true)) },
            activateGroupTagHandler: { _, completion in completion(.live(true)) },
            placeDetailHandler: { _, completion in completion(.live(resolvedPlace)) },
            groupProfileHandler: { _, completion in completion(.live(resolvedGroup)) }
        )

        var groupsSearch: DirectoryGatewayOutcome<GridSearchResultsPage>?
        liveGateway.searchDirectory(tab: .groups, query: "Guild", hasSession: true) { groupsSearch = $0 }
        if case .unsupported = groupsSearch {} else {
            XCTFail("Expected .unsupported for groups when grid lacks DirGroupsQuery")
        }

        var livePlace: DirectoryGatewayOutcome<GridSearchPlaceResult>?
        liveGateway.fetchPlaceDetail(parcelId: parcelId, hasSession: true) { livePlace = $0 }
        if case .live(let place) = livePlace {
            XCTAssertEqual(place.simName, "PierRegion")
            XCTAssertEqual(place.globalX, 256_100)
        } else {
            XCTFail("Expected .live place detail")
        }

        var liveEvent: DirectoryGatewayOutcome<GridSearchEventResult>?
        liveGateway.fetchEventDetail(eventId: 77, hasSession: true) { liveEvent = $0 }
        if case .unsupported = liveEvent {} else {
            XCTFail("Expected .unsupported when eventDetailHandler is omitted")
        }

        var liveGroup: DirectoryGatewayOutcome<GridSearchGroupResult>?
        liveGateway.fetchGroupProfile(groupId: groupId, hasSession: true) { liveGroup = $0 }
        if case .live(let group) = liveGroup {
            XCTAssertEqual(group.membershipFee, 25)
            XCTAssertEqual(group.charter, "Share builds.")
            XCTAssertEqual(group.roleCount, 4)
        } else {
            XCTFail("Expected .live group profile")
        }
    }

    @MainActor
    func testTeleportStoreInspectorHydrationCacheHitsCoalescingAndLogoutClear() async {
        let store = TeleportStore()
        store.bindSession(gridKey: "agni", name: "Resident")

        let parcelId = UUID()
        let rawPlace = GridSearchPlaceResult(id: parcelId.uuidString, name: "Harbor", simName: "")
        XCTAssertTrue(rawPlace.needsDetailHydration)
        XCTAssertEqual(rawPlace.inspectorTeleport, .unavailable)

        var placeFetchCount = 0
        store.placeDetailHandler = { id, completion in
            placeFetchCount += 1
            XCTAssertEqual(id, parcelId)
            completion(.success(GridSearchPlaceResult(
                id: parcelId.uuidString,
                name: "Harbor",
                description: "Dockside landing",
                simName: "HarborSim",
                globalX: 256_128,
                globalY: 256_128,
                globalZ: 25,
                flags: 0x01
            )))
        }

        var firstPlace: GridSearchPlaceResult?
        store.hydratePlaceDetail(rawPlace) { result in
            if case .success(let value) = result { firstPlace = value }
        }
        await Task.yield()
        XCTAssertEqual(placeFetchCount, 1)
        XCTAssertEqual(firstPlace?.simName, "HarborSim")
        XCTAssertEqual(firstPlace?.needsDetailHydration, false)
        XCTAssertNotEqual(firstPlace?.inspectorTeleport, .unavailable)

        // Second open reuses session cache with zero additional UDP requests
        var secondPlace: GridSearchPlaceResult?
        store.hydratePlaceDetail(rawPlace) { result in
            if case .success(let value) = result { secondPlace = value }
        }
        XCTAssertEqual(placeFetchCount, 1)
        XCTAssertEqual(secondPlace?.simName, "HarborSim")

        // Concurrent event hydration coalesces into a single request
        let rawEvent = GridSearchEventResult(id: 4242, name: "Concert", simName: "")
        XCTAssertTrue(rawEvent.needsDetailHydration)
        var eventFetchCount = 0
        var capturedEventCompletion: ((Result<GridSearchEventResult, Error>) -> Void)?
        store.eventDetailHandler = { id, completion in
            eventFetchCount += 1
            XCTAssertEqual(id, 4242)
            capturedEventCompletion = completion
        }

        var eventResults: [GridSearchEventResult] = []
        store.hydrateEventDetail(rawEvent) { if case .success(let value) = $0 { eventResults.append(value) } }
        store.hydrateEventDetail(rawEvent) { if case .success(let value) = $0 { eventResults.append(value) } }
        XCTAssertEqual(eventFetchCount, 1)
        capturedEventCompletion?(.success(GridSearchEventResult(
            id: 4242,
            name: "Concert",
            simName: "MusicIsle",
            globalX: 256_090,
            globalY: 256_110,
            globalZ: 26
        )))
        await Task.yield()
        XCTAssertEqual(eventResults.count, 2)
        XCTAssertEqual(eventResults.first?.simName, "MusicIsle")

        // Group profile hydration populates enrollment fee, charter, roles, and caches
        let groupId = UUID()
        let rawGroup = GridSearchGroupResult(id: groupId, name: "Explorers", memberCount: 15, isMember: false)
        var groupFetchCount = 0
        store.groupProfileHandler = { id, completion in
            groupFetchCount += 1
            XCTAssertEqual(id, groupId)
            completion(.success(GridSearchGroupResult(
                id: groupId,
                name: "Explorers",
                charter: "Chart every grid.",
                memberCount: 18,
                roleCount: 3,
                openEnrollment: true,
                membershipFee: 100,
                isMember: false
            )))
        }

        var hydratedGroup: GridSearchGroupResult?
        store.hydrateGroupProfile(rawGroup) { if case .success(let value) = $0 { hydratedGroup = value } }
        await Task.yield()
        XCTAssertEqual(groupFetchCount, 1)
        XCTAssertEqual(hydratedGroup?.membershipFee, 100)
        XCTAssertEqual(hydratedGroup?.roleCount, 3)
        XCTAssertEqual(hydratedGroup?.charter, "Chart every grid.")
        XCTAssertNotNil(store.cachedGroupProfile(groupId: groupId))

        // Logout clears session-scoped inspector caches
        store.resetForLogout()
        XCTAssertNil(store.cachedPlaceDetail(parcelId: parcelId))
        XCTAssertNil(store.cachedEventDetail(eventId: 4242))
        XCTAssertNil(store.cachedGroupProfile(groupId: groupId))
    }

    @MainActor
    func testTeleportStoreInspectorHydrationTimeoutDoesNotFabricateFields() async {
        XCTAssertEqual(MapSearchTeleportPolicy.inspectorTimeoutSeconds, 8)
        let store = TeleportStore()
        store.bindSession(gridKey: "agni", name: "Resident")
        store.inspectorDetailTimeoutSeconds = 0.05

        let parcelId = UUID()
        let rawPlace = GridSearchPlaceResult(id: parcelId.uuidString, name: "Silent Parcel", simName: "")
        store.placeDetailHandler = { _, _ in
            // Simulate unresponsive grid (never invokes completion)
        }

        var timeoutError: String?
        store.hydratePlaceDetail(rawPlace) { result in
            if case .failure(let error) = result {
                timeoutError = error.localizedDescription
            }
        }

        // Poll for the timeout instead of a fixed sleep: under simulator
        // load the 50 ms timer can fire well past a 120 ms window.
        for _ in 0 ..< 200 where timeoutError == nil {
            try? await Task.sleep(for: .milliseconds(25))
        }
        XCTAssertNotNil(timeoutError)
        XCTAssertTrue(timeoutError?.contains("8 seconds") == true)
        XCTAssertNil(store.cachedPlaceDetail(parcelId: parcelId))
    }

    @MainActor
    func testGroupsUnsupportedFallbackUsesLocalMembershipsAndWiringAudit() throws {
        let store = TeleportStore()
        store.bindSession(gridKey: "opensim", name: "Resident")
        let joinedId = UUID()
        store.groupMembershipsProvider = {
            [GroupMembership(id: joinedId, name: "Local Builders", acceptNotices: true)]
        }

        let fallback = store.localSessionSearchResults(
            query: "Builders",
            statusNote: "Showing your joined groups — live group directory search is unavailable on this grid."
        )
        XCTAssertEqual(fallback.groups.count, 1)
        XCTAssertEqual(fallback.groups.first?.id, joinedId)
        XCTAssertEqual(fallback.groups.first?.isMember, true)
        XCTAssertTrue(fallback.statusNote?.contains("joined groups") == true)

        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let sessionBridge = try String(
            contentsOf: repoRoot.appendingPathComponent("Linkpoint/SessionBridge.swift"),
            encoding: .utf8
        )
        XCTAssertFalse(sessionBridge.contains("func performLiveDirectorySearch("))
        XCTAssertTrue(sessionBridge.contains("teleportStore.placeDetailHandler"))
        XCTAssertTrue(sessionBridge.contains("teleportStore.eventDetailHandler"))
        XCTAssertTrue(sessionBridge.contains("teleportStore.groupProfileHandler"))

        let buildScript = try String(
            contentsOf: repoRoot.appendingPathComponent("scripts/build-linkpoint-base-xcframework.sh"),
            encoding: .utf8
        )
        XCTAssertFalse(buildScript.contains("linkpoint-base-directory-discovery.patch"))
        XCTAssertFalse(buildScript.contains("linkpoint-base-directory-inspector-verbs.patch"))
        XCTAssertFalse(buildScript.contains("linkpoint-base-directory-classifieds-land.patch"))

        let gateways = try String(
            contentsOf: repoRoot.appendingPathComponent("Linkpoint/LinkpointBaseGateways.swift"),
            encoding: .utf8
        )
        XCTAssertTrue(gateways.contains("searchGroups("))
        XCTAssertTrue(gateways.contains("searchClassifieds("))
        XCTAssertTrue(gateways.contains("searchLand("))
    }

    @MainActor
    func testTeleportStoreLazyInspectorResolutionAndSessionCache() async {
        let store = TeleportStore()
        store.bindSession(gridKey: "agni", name: "Resident")

        let parcelId = UUID()
        var parcelCalls = 0
        store.fetchParcelInfoHandler = { id, completion in
            parcelCalls += 1
            XCTAssertEqual(id, parcelId)
            completion(.success(GridSearchPlaceResult(
                id: parcelId.uuidString,
                name: "Sky Lounge",
                description: "Live parcel description",
                simName: "Ahern",
                globalX: 256_000 + 128,
                globalY: 256_000 + 64,
                globalZ: 32,
                flags: 0x01,
                dwell: 42.0,
                area: 2048
            )))
        }

        // Initial search hit has empty simName and zero coords -> route is .none
        let unresolvedPlace = GridSearchPlaceResult(id: parcelId.uuidString, name: "Sky Lounge", simName: "")
        XCTAssertEqual(
            SearchActionsPolicy.dialogTeleportRoute(
                name: unresolvedPlace.name,
                simName: unresolvedPlace.simName,
                coords: unresolvedPlace.directoryCoords
            ),
            .none
        )

        var resolvedPlace: GridSearchPlaceResult?
        store.resolvePlaceDetail(parcelId: parcelId) { result in
            if case .success(let place) = result {
                resolvedPlace = place
            }
        }
        await Task.yield()
        XCTAssertEqual(parcelCalls, 1)
        XCTAssertEqual(resolvedPlace?.simName, "Ahern")
        if let place = resolvedPlace {
            let route = SearchActionsPolicy.dialogTeleportRoute(
                name: place.name,
                simName: place.simName,
                coords: place.directoryCoords
            )
            XCTAssertNotEqual(route, .none)
        } else {
            XCTFail("Expected resolved place")
        }

        // Second request hits per-session cache without calling handler again
        var cachedPlace: GridSearchPlaceResult?
        store.resolvePlaceDetail(parcelId: parcelId) { result in
            if case .success(let place) = result {
                cachedPlace = place
            }
        }
        XCTAssertEqual(parcelCalls, 1)
        XCTAssertEqual(cachedPlace?.simName, "Ahern")

        // Event resolution + cache
        var eventCalls = 0
        store.fetchEventInfoHandler = { eventId, completion in
            eventCalls += 1
            XCTAssertEqual(eventId, 777)
            completion(.success(GridSearchEventResult(
                id: 777,
                name: "Jazz Night",
                category: "Live Music",
                dateText: "2026-12-16 20:00",
                durationMinutes: 90,
                coverAmount: 25,
                description: "Live quartet",
                simName: "Morris",
                globalX: 256_000 + 96,
                globalY: 256_000 + 96,
                globalZ: 28,
                flags: 0x00
            )))
        }
        var resolvedEvent: GridSearchEventResult?
        store.resolveEventDetail(eventId: 777) { result in
            if case .success(let event) = result {
                resolvedEvent = event
            }
        }
        await Task.yield()
        XCTAssertEqual(eventCalls, 1)
        XCTAssertEqual(resolvedEvent?.simName, "Morris")
        XCTAssertEqual(resolvedEvent?.category, "Live Music")
        XCTAssertEqual(resolvedEvent?.coverAmount, 25)

        // Group profile resolution + fee confirmation policy
        let groupId = UUID()
        var groupCalls = 0
        store.fetchGroupProfileHandler = { id, completion in
            groupCalls += 1
            XCTAssertEqual(id, groupId)
            completion(.success(GridSearchGroupResult(
                id: groupId,
                name: "Builders Guild",
                charter: "Share builds and scripts.",
                memberCount: 250,
                roleCount: 5,
                openEnrollment: true,
                membershipFee: 50,
                isMember: false
            )))
        }
        var resolvedGroup: GridSearchGroupResult?
        store.resolveGroupProfile(groupId: groupId) { result in
            if case .success(let group) = result {
                resolvedGroup = group
            }
        }
        await Task.yield()
        XCTAssertEqual(groupCalls, 1)
        XCTAssertEqual(resolvedGroup?.charter, "Share builds and scripts.")
        XCTAssertEqual(resolvedGroup?.membershipFee, 50)
        XCTAssertTrue(GridSearchGroupJoinPolicy.requiresFeeConfirmation(
            openEnrollment: resolvedGroup?.openEnrollment ?? false,
            membershipFee: resolvedGroup?.membershipFee ?? 0,
            isMember: resolvedGroup?.isMember ?? true
        ))

        // Logout clears caches so subsequent bindSession re-fetches
        store.resetForLogout()
        store.bindSession(gridKey: "agni", name: "Resident")
        store.resolvePlaceDetail(parcelId: parcelId) { _ in }
        await Task.yield()
        XCTAssertEqual(parcelCalls, 2)
    }

    @MainActor
    func testTeleportStoreInspectorResolutionTimeoutAndDisconnectCancellation() async {
        let store = TeleportStore()
        store.bindSession(gridKey: "agni", name: "Resident")
        store.inspectorDetailTimeoutSeconds = 0.05

        // Handler that never responds -> times out cleanly
        store.fetchParcelInfoHandler = { _, _ in }
        var timeoutError: String?
        store.resolvePlaceDetail(parcelId: UUID()) { result in
            if case .failure(let error) = result {
                timeoutError = error.localizedDescription
            }
        }
        for _ in 0 ..< 100 where timeoutError == nil {
            try? await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertNotNil(timeoutError)
        XCTAssertTrue(timeoutError?.lowercased().contains("timed out") ?? false)

        // Handler that never responds -> cancelled immediately on disconnect
        store.inspectorDetailTimeoutSeconds = MapSearchTeleportPolicy.inspectorTimeoutSeconds
        store.fetchEventInfoHandler = { _, _ in }
        var disconnectError: String?
        store.resolveEventDetail(eventId: 999) { result in
            if case .failure(let error) = result {
                disconnectError = error.localizedDescription
            }
        }
        store.resetForLogout()
        XCTAssertNotNil(disconnectError)
        XCTAssertTrue(disconnectError?.lowercased().contains("disconnected") ?? false)
    }

    // MARK: - Row Subtitles, Detail Merging & Inspector Detail Lookups

    func testGridSearchRowSubtitlesOmitBlankSimNameSeparators() {
        let blankSimPlace = GridSearchPlaceResult(
            id: UUID().uuidString,
            name: "Live Place",
            simName: "",
            flags: 0x01
        )
        XCTAssertEqual(blankSimPlace.rowSubtitle, "Moderate")

        let populatedPlace = GridSearchPlaceResult(
            id: UUID().uuidString,
            name: "Live Place",
            simName: "Ahern",
            flags: 0x00
        )
        XCTAssertEqual(populatedPlace.rowSubtitle, "Ahern · General")

        let blankCategoryAndSimEvent = GridSearchEventResult(
            id: 41,
            name: "Live Acoustic Set",
            category: "   ",
            simName: "",
            flags: 0x00
        )
        XCTAssertEqual(blankCategoryAndSimEvent.rowSubtitle, "General")

        let blankSimEvent = GridSearchEventResult(
            id: 42,
            name: "Live Jazz",
            category: "Live Music",
            simName: "   ",
            flags: 0x02
        )
        XCTAssertEqual(blankSimEvent.rowSubtitle, "Live Music · Adult")

        let populatedEvent = GridSearchEventResult(
            id: 43,
            name: "Live Jazz",
            category: "Live Music",
            simName: "Morris",
            flags: 0x00
        )
        XCTAssertEqual(populatedEvent.rowSubtitle, "Live Music · Morris · General")
    }

    func testPlaceAndEventMergingDetailsResolvesCoordinatesAndEnablesTeleport() {
        let barePlace = GridSearchPlaceResult(
            id: "22222222-2222-2222-2222-222222222222",
            name: "Builders Plaza",
            simName: "",
            dwell: 42
        )
        XCTAssertEqual(
            SearchActionsPolicy.dialogTeleportRoute(
                name: barePlace.name,
                simName: barePlace.simName,
                coords: barePlace.directoryCoords
            ),
            .none
        )

        let detailPlace = GridSearchPlaceResult(
            id: barePlace.id,
            name: "Builders Plaza",
            description: "Community sandbox",
            simName: "BuildersRegion",
            globalX: 256_128,
            globalY: 256_064,
            globalZ: 24,
            flags: 0x01,
            dwell: 0,
            area: 4096
        )
        let mergedPlace = barePlace.mergingDetails(detailPlace)
        XCTAssertEqual(mergedPlace.simName, "BuildersRegion")
        XCTAssertEqual(mergedPlace.description, "Community sandbox")
        XCTAssertEqual(mergedPlace.dwell, 42)
        XCTAssertEqual(mergedPlace.area, 4096)
        XCTAssertNotEqual(
            SearchActionsPolicy.dialogTeleportRoute(
                name: mergedPlace.name,
                simName: mergedPlace.simName,
                coords: mergedPlace.directoryCoords
            ),
            .none
        )

        let bareEvent = GridSearchEventResult(
            id: 77,
            name: "Town Hall",
            category: "Discussion",
            dateText: "2026-05-01 18:00",
            simName: ""
        )
        let detailEvent = GridSearchEventResult(
            id: 77,
            name: "Town Hall",
            category: "",
            dateText: "",
            durationMinutes: 90,
            coverAmount: 0,
            description: "Monthly Q&A",
            simName: "Ahern",
            globalX: 256_100,
            globalY: 256_200,
            globalZ: 30,
            flags: 0x00
        )
        let mergedEvent = bareEvent.mergingDetails(detailEvent)
        XCTAssertEqual(mergedEvent.category, "Discussion")
        XCTAssertEqual(mergedEvent.dateText, "2026-05-01 18:00")
        XCTAssertEqual(mergedEvent.simName, "Ahern")
        XCTAssertEqual(mergedEvent.durationMinutes, 90)
        XCTAssertEqual(mergedEvent.description, "Monthly Q&A")
        XCTAssertNotEqual(
            SearchActionsPolicy.dialogTeleportRoute(
                name: mergedEvent.name,
                simName: mergedEvent.simName,
                coords: mergedEvent.directoryCoords
            ),
            .none
        )
    }

    @MainActor
    func testTeleportStoreInspectorDetailLookupMergesAndCancelsStaleWait() async {
        let store = TeleportStore()
        store.bindSession(gridKey: "agni", name: "Resident")
        let parcelId = UUID(uuidString: "33333333-3333-3333-3333-333333333333")!
        let barePlace = GridSearchPlaceResult(
            id: parcelId.uuidString,
            name: "Builders Plaza",
            simName: "",
            dwell: 12
        )
        store.directorySearchHandler = { _, _, completion in
            completion(.success(GridSearchResultsPage(places: [barePlace])))
        }
        store.performGridSearch(tab: .places, query: "Builders")
        await Task.yield()

        var pendingPlaceCompletion: ((Result<GridSearchPlaceResult, Error>) -> Void)?
        store.placeDetailsHandler = { requestedId, completion in
            XCTAssertEqual(requestedId, parcelId)
            pendingPlaceCompletion = completion
        }

        store.loadPlaceDetails(barePlace)
        XCTAssertTrue(store.inspectorDetailLoading)
        XCTAssertEqual(store.resolvedInspectorPlace?.id, barePlace.id)

        // Cancel before completion — stale reply must be ignored.
        store.cancelInspectorDetailLookup()
        XCTAssertFalse(store.inspectorDetailLoading)
        XCTAssertNil(store.resolvedInspectorPlace)
        pendingPlaceCompletion?(.success(GridSearchPlaceResult(
            id: parcelId.uuidString,
            name: "Stale Reply",
            simName: "StaleSim"
        )))
        await Task.yield()
        XCTAssertNil(store.resolvedInspectorPlace)
        XCTAssertEqual(store.gridSearchResults.places.first?.simName, "")

        // Fresh lookup completes and updates both inspector state and search list.
        store.loadPlaceDetails(barePlace)
        XCTAssertTrue(store.inspectorDetailLoading)
        pendingPlaceCompletion?(.success(GridSearchPlaceResult(
            id: parcelId.uuidString,
            name: "Builders Plaza",
            description: "Resolved description",
            simName: "BuildersRegion",
            globalX: 256_128,
            globalY: 256_064,
            globalZ: 24,
            flags: 0x01,
            area: 1024
        )))
        await Task.yield()
        XCTAssertFalse(store.inspectorDetailLoading)
        XCTAssertEqual(store.resolvedInspectorPlace?.simName, "BuildersRegion")
        XCTAssertEqual(store.resolvedInspectorPlace?.description, "Resolved description")
        XCTAssertEqual(store.gridSearchResults.places.first?.simName, "BuildersRegion")

        // Event lookup also merges cleanly.
        let bareEvent = GridSearchEventResult(id: 99, name: "Jazz Night", simName: "")
        store.eventDetailsHandler = { eventId, completion in
            XCTAssertEqual(eventId, 99)
            completion(.success(GridSearchEventResult(
                id: 99,
                name: "Jazz Night",
                category: "Music",
                durationMinutes: 60,
                description: "Live quartet",
                simName: "JazzSim",
                globalX: 256_064,
                globalY: 256_064,
                globalZ: 25
            )))
        }
        store.loadEventDetails(bareEvent)
        await Task.yield()
        XCTAssertFalse(store.inspectorDetailLoading)
        XCTAssertEqual(store.resolvedInspectorEvent?.simName, "JazzSim")
        XCTAssertEqual(store.resolvedInspectorEvent?.description, "Live quartet")
    }

    @MainActor
    func testInspectorResolutionEnablesTeleportAndEnforcesRlva() async throws {
        let store = TeleportStore()
        store.bindSession(gridKey: "agni", name: "Resident")

        let parcelId = UUID()
        let initialPlace = GridSearchPlaceResult(
            id: parcelId.uuidString,
            name: "Plaza",
            simName: "",
            dwell: 120
        )
        XCTAssertEqual(initialPlace.directoryCoords.regionHandle, 0)

        store.placeDetailsHandler = { requestedId, completion in
            XCTAssertEqual(requestedId, parcelId)
            completion(.success(GridSearchPlaceResult(
                id: parcelId.uuidString,
                name: "Plaza",
                description: "Central hub",
                simName: "Ahern",
                globalX: 256_128,
                globalY: 256_064,
                globalZ: 28,
                flags: 0x01,
                dwell: 0,
                area: 4096
            )))
        }

        var resolvedPlace: GridSearchPlaceResult?
        store.fetchPlaceDetails(for: initialPlace) { resolvedPlace = $0 }
        await Task.yield()

        let unwrappedPlace = try XCTUnwrap(resolvedPlace)
        XCTAssertEqual(unwrappedPlace.simName, "Ahern")
        XCTAssertEqual(unwrappedPlace.dwell, 120)
        XCTAssertNotEqual(unwrappedPlace.directoryCoords.regionHandle, 0)

        // Event resolution populates region and global coordinates
        let initialEvent = GridSearchEventResult(
            id: 777,
            name: "Music Night",
            dateText: "08:00 PM",
            simName: ""
        )
        store.eventDetailsHandler = { eventId, completion in
            XCTAssertEqual(eventId, 777)
            completion(.success(GridSearchEventResult(
                id: 777,
                name: "Music Night",
                category: "Live Music",
                dateText: "",
                durationMinutes: 90,
                coverAmount: 10,
                description: "Live band",
                simName: "Morris",
                globalX: 260_100,
                globalY: 261_200,
                globalZ: 32,
                flags: 0x00
            )))
        }

        var resolvedEvent: GridSearchEventResult?
        store.fetchEventDetails(for: initialEvent) { resolvedEvent = $0 }
        await Task.yield()

        XCTAssertEqual(resolvedEvent?.simName, "Morris")
        XCTAssertEqual(resolvedEvent?.dateText, "08:00 PM")
        XCTAssertNotEqual(resolvedEvent?.directoryCoords.regionHandle ?? 0, 0)

        // RLVa location restriction blocks parcel teleport with SearchActionsPolicy.rlvaTeleportNotice
        var dispatchedHandle: UInt64?
        store.onDispatchRegionHandleTeleport = { handle, _, _, _, _ in
            dispatchedHandle = handle
        }
        store.canTeleportLocationProvider = { false }
        let blockedNotice = store.teleportFromInspector(
            name: unwrappedPlace.name,
            simName: unwrappedPlace.simName,
            coords: unwrappedPlace.directoryCoords
        )
        await Task.yield()
        XCTAssertEqual(blockedNotice, SearchActionsPolicy.rlvaTeleportNotice)
        XCTAssertNil(dispatchedHandle)

        // Lifting RLVa restriction allows host-scope teleport launch
        store.canTeleportLocationProvider = { true }
        let launchError = store.teleportFromInspector(
            name: unwrappedPlace.name,
            simName: unwrappedPlace.simName,
            coords: unwrappedPlace.directoryCoords
        )
        await Task.yield()
        XCTAssertNil(launchError)
        XCTAssertEqual(dispatchedHandle, unwrappedPlace.directoryCoords.regionHandle)
    }

    func testLiveDirectoryGatewayDetailsAndGroupSearch() {
        let parcelId = UUID()
        let groupId = UUID()

        let pending = PendingBaseDirectorySearchGateway()
        var pendingParcelResult: DirectoryGatewayOutcome<GridSearchPlaceResult>?
        pending.fetchPlaceDetails(parcelId: parcelId, hasSession: true) { pendingParcelResult = $0 }
        if case .unsupported = pendingParcelResult {} else {
            XCTFail("Expected .unsupported for pending parcel lookup")
        }

        var pendingEventResult: DirectoryGatewayOutcome<GridSearchEventResult>?
        pending.fetchEventDetails(eventId: 12, hasSession: false) { pendingEventResult = $0 }
        if case .failed = pendingEventResult {} else {
            XCTFail("Expected .failed when disconnected")
        }

        let gateway = LiveDirectorySearchGateway(
            hasSessionProvider: { true },
            searchHandler: { tab, _, completion in
                if tab == .groups {
                    completion(.live(GridSearchResultsPage(groups: [
                        GridSearchGroupResult(id: groupId, name: "Builders Guild", memberCount: 42, isMember: false),
                    ])))
                } else {
                    completion(.unsupported)
                }
            },
            placeDetailsHandler: { id, completion in
                completion(.live(GridSearchPlaceResult(
                    id: id.uuidString,
                    name: "Hub",
                    simName: "Ahern",
                    globalX: 256_128,
                    globalY: 256_128,
                    globalZ: 25
                )))
            },
            eventDetailsHandler: { eventId, completion in
                completion(.live(GridSearchEventResult(
                    id: eventId,
                    name: "Concert",
                    simName: "Morris",
                    globalX: 256_128,
                    globalY: 256_128,
                    globalZ: 30
                )))
            },
            joinGroupHandler: { _, completion in completion(.live(true)) },
            activateGroupTagHandler: { _, completion in completion(.live(true)) }
        )

        var placeOutcome: DirectoryGatewayOutcome<GridSearchPlaceResult>?
        gateway.fetchPlaceDetails(parcelId: parcelId, hasSession: true) { placeOutcome = $0 }
        if case .live(let place) = placeOutcome {
            XCTAssertEqual(place.simName, "Ahern")
            XCTAssertNotEqual(place.directoryCoords.regionHandle, 0)
        } else {
            XCTFail("Expected live place details")
        }

        var eventOutcome: DirectoryGatewayOutcome<GridSearchEventResult>?
        gateway.fetchEventDetails(eventId: 99, hasSession: true) { eventOutcome = $0 }
        if case .live(let event) = eventOutcome {
            XCTAssertEqual(event.simName, "Morris")
            XCTAssertNotEqual(event.directoryCoords.regionHandle, 0)
        } else {
            XCTFail("Expected live event details")
        }

        var groupOutcome: DirectoryGatewayOutcome<GridSearchResultsPage>?
        gateway.searchDirectory(tab: .groups, query: "Builders", hasSession: true) { groupOutcome = $0 }
        if case .live(let page) = groupOutcome {
            XCTAssertEqual(page.groups.count, 1)
            XCTAssertEqual(page.groups.first?.id, groupId)
            XCTAssertEqual(page.groups.first?.isMember, false)
        } else {
            XCTFail("Expected live group search results")
        }
    }

    func testDirectoryInspectorAndProfileGroupsWiringAudit() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let baseGateways = try String(
            contentsOf: repoRoot.appendingPathComponent("Linkpoint/LinkpointBaseGateways.swift"),
            encoding: .utf8
        )
        XCTAssertTrue(baseGateways.contains("session.searchGroups("))
        XCTAssertTrue(baseGateways.contains("session.requestParcelInfo("))
        XCTAssertTrue(baseGateways.contains("session.requestEventInfo("))

        let sessionBridge = try String(
            contentsOf: repoRoot.appendingPathComponent("Linkpoint/SessionBridge.swift"),
            encoding: .utf8
        )
        let teleportStore = try String(
            contentsOf: repoRoot.appendingPathComponent("Linkpoint/TeleportStore.swift"),
            encoding: .utf8
        )
        XCTAssertTrue(teleportStore.contains("func teleportFromInspector("))
        XCTAssertTrue(teleportStore.contains("SearchActionsPolicy.teleportToParcelDecision"))
        XCTAssertTrue(sessionBridge.contains("profile.groups"))
        XCTAssertTrue(sessionBridge.contains("canTeleportLocationProvider"))
        XCTAssertFalse(
            sessionBridge.contains("private func performLiveDirectorySearch("),
            "Unused duplicate performLiveDirectorySearch helper must be removed from SessionBridge.swift"
        )
        XCTAssertFalse(
            sessionBridge.contains("Direct-handle teleport is not yet exported by the core runtime"),
            "Internal runtime error text must not leak into user-facing teleport errors"
        )
        if let range = sessionBridge.range(of: "func transportTeleportNamedRegion("),
           let endRange = sessionBridge.range(of: "func transportTeleportRegionHandle(") {
            let body = String(sessionBridge[range.lowerBound ..< endRange.lowerBound])
            XCTAssertFalse(
                body.contains("cmdLinePreferences.enabled"),
                "Named-region teleport must not depend on cmdLinePreferences.enabled"
            )
            XCTAssertFalse(
                body.contains("sendChatLine"),
                "Named-region teleport must not dispatch through chat commands"
            )
            XCTAssertTrue(
                body.contains("session.teleport("),
                "Named-region teleport must dispatch through native session.teleport"
            )
        } else {
            XCTFail("Expected transportTeleportNamedRegion and transportTeleportRegionHandle in SessionBridge.swift")
        }

        XCTAssertFalse(
            FileManager.default.fileExists(
                atPath: repoRoot.appendingPathComponent("docs/linkpoint-base-directory-inspector-verbs.patch").path
            )
        )
        let gateways = try String(
            contentsOf: repoRoot.appendingPathComponent("Linkpoint/LinkpointBaseGateways.swift"),
            encoding: .utf8
        )
        XCTAssertTrue(gateways.contains("requestParcelInfo("))
        XCTAssertTrue(gateways.contains("requestEventInfo("))
        XCTAssertTrue(gateways.contains("searchGroups("))
    }

    func testTeleportHistoryRecordDecodeAndRecordClampCoordinates() throws {
        // Persisted out-of-range coordinates must clamp on decode,
        // not trap displayLabel's Int conversion.
        let json = "{\"id\":\"00000000-0000-0000-0000-000000000001\","
            + "\"regionName\":\"Ahern\",\"regionHandle\":1001,"
            + "\"x\":1e30,\"y\":-5,\"z\":99999,\"visitedAt\":0}"
        let decoded = try JSONDecoder().decode(
            TeleportHistoryRecord.self, from: Data(json.utf8)
        )
        XCTAssertEqual(decoded.x, 255)
        XCTAssertEqual(decoded.y, 0)
        XCTAssertEqual(decoded.z, 4096)
        XCTAssertEqual(decoded.displayLabel, "Ahern (255, 0, 4096)")

        // A mutated entry normalizes on record, and the label
        // itself stays trap-free for NaN/extreme public vars.
        var mutated = TeleportHistoryRecord(
            regionName: "Morris", regionHandle: 1002, x: 64, y: 90, z: 25
        )
        mutated.x = .infinity
        mutated.y = .nan
        mutated.z = -1e30
        XCTAssertEqual(mutated.displayLabel, "Morris (255, 0, 0)")
        let store = TeleportHistoryStore()
        store.record(mutated)
        XCTAssertEqual(store.current?.x, 255)
        XCTAssertEqual(store.current?.y, 0)
        XCTAssertEqual(store.current?.z, 0)

        // In-range values are unchanged, label truncates as before.
        let genuine = TeleportHistoryRecord(
            regionName: "Sandbox", regionHandle: 1003,
            x: 128.9, y: 64.2, z: 30.7
        )
        XCTAssertEqual(genuine.displayLabel, "Sandbox (128, 64, 30)")
    }

    // MARK: - Classifieds, Land Sales, Maturity, Filters & Pagination

    func testGridSearchTabAllCasesAndCapabilities() {
        XCTAssertEqual(
            GridSearchTab.allCases,
            [.places, .people, .events, .groups, .classifieds, .landSales]
        )
        XCTAssertTrue(GridSearchTab.places.supportsMaturityFilter)
        XCTAssertFalse(GridSearchTab.people.supportsMaturityFilter)
        XCTAssertTrue(GridSearchTab.events.supportsMaturityFilter)
        XCTAssertTrue(GridSearchTab.groups.supportsMaturityFilter)
        XCTAssertTrue(GridSearchTab.classifieds.supportsMaturityFilter)
        XCTAssertTrue(GridSearchTab.landSales.supportsMaturityFilter)

        XCTAssertTrue(GridSearchTab.places.supportsFilterSheet)
        XCTAssertFalse(GridSearchTab.people.supportsFilterSheet)
        XCTAssertTrue(GridSearchTab.events.supportsFilterSheet)
        XCTAssertFalse(GridSearchTab.groups.supportsFilterSheet)
        XCTAssertTrue(GridSearchTab.classifieds.supportsFilterSheet)
        XCTAssertTrue(GridSearchTab.landSales.supportsFilterSheet)

        for tab in GridSearchTab.allCases {
            XCTAssertFalse(tab.title.isEmpty)
            XCTAssertFalse(tab.sfSymbol.isEmpty)
            XCTAssertFalse(tab.placeholder.isEmpty)
            XCTAssertEqual(tab.pageSize, 100)
        }
    }

    func testGridSearchRequestAccountMaturityClamping() {
        // General-only account cannot enable Moderate or Adult
        let generalReq = GridSearchRequest(
            tab: .places,
            maturities: [.general, .moderate, .adult],
            accountMaturity: .general
        )
        XCTAssertEqual(generalReq.effectiveMaturities, [.general])
        XCTAssertTrue(GridSearchRequest.isMaturityAllowed(.general, for: .general))
        XCTAssertFalse(GridSearchRequest.isMaturityAllowed(.moderate, for: .general))
        XCTAssertFalse(GridSearchRequest.isMaturityAllowed(.adult, for: .general))
        XCTAssertEqual(
            generalReq.dirFindMaturityFlags,
            GridSearchRequest.dirFindIncludeGeneralFlag | GridSearchRequest.dirFindPgSimsOnlyFlag
        )

        // Moderate account allows General + Moderate, blocks Adult
        let moderateReq = GridSearchRequest(
            tab: .events,
            maturities: [.general, .moderate, .adult],
            accountMaturity: .moderate
        )
        XCTAssertEqual(moderateReq.effectiveMaturities, [.general, .moderate])
        XCTAssertTrue(GridSearchRequest.isMaturityAllowed(.general, for: .moderate))
        XCTAssertTrue(GridSearchRequest.isMaturityAllowed(.moderate, for: .moderate))
        XCTAssertFalse(GridSearchRequest.isMaturityAllowed(.adult, for: .moderate))
        XCTAssertEqual(
            moderateReq.dirFindMaturityFlags,
            GridSearchRequest.dirFindIncludeGeneralFlag | GridSearchRequest.dirFindIncludeModerateFlag
        )

        // Adult account allows all three
        let adultReq = GridSearchRequest(
            tab: .classifieds,
            maturities: [.general, .moderate, .adult],
            accountMaturity: .adult
        )
        XCTAssertEqual(adultReq.effectiveMaturities, [.general, .moderate, .adult])
        XCTAssertEqual(
            adultReq.dirFindMaturityFlags,
            GridSearchRequest.dirFindIncludeGeneralFlag
                | GridSearchRequest.dirFindIncludeModerateFlag
                | GridSearchRequest.dirFindIncludeAdultFlag
        )

        // Toggling off the last remaining maturity keeps it selected (non-empty invariant)
        let single = GridSearchRequest(
            tab: .places,
            maturities: [.general],
            accountMaturity: .adult
        )
        XCTAssertEqual(single.togglingMaturity(.general).effectiveMaturities, [.general])
        // Toggling a disallowed maturity is a no-op
        XCTAssertEqual(generalReq.togglingMaturity(.adult).effectiveMaturities, [.general])
    }

    func testGridSearchRequestWireFlagsAndFilterEncoding() {
        // Places: G + M + DFQ_DWELL_SORT
        let placesReq = GridSearchRequest(
            tab: .places,
            maturities: [.general, .moderate],
            accountMaturity: .adult,
            parcelCategory: .shopping
        )
        XCTAssertEqual(
            placesReq.placesQueryFlags,
            GridSearchRequest.dirFindIncludeGeneralFlag
                | GridSearchRequest.dirFindIncludeModerateFlag
                | GridSearchRequest.dirFindDwellSortFlag
        )
        XCTAssertEqual(placesReq.parcelCategory.rawValue, 11)
        XCTAssertEqual(placesReq.activeFilterCount, 1)

        // Events: G + A + DFQ_DATE_EVENTS
        let eventsReq = GridSearchRequest(
            tab: .events,
            maturities: [.general, .adult],
            accountMaturity: .adult,
            eventCategory: .liveMusic,
            eventDay: .tomorrow
        )
        XCTAssertEqual(
            eventsReq.eventsQueryFlags,
            GridSearchRequest.dirFindIncludeGeneralFlag
                | GridSearchRequest.dirFindIncludeAdultFlag
                | GridSearchRequest.dirFindDateEventsFlag
        )
        XCTAssertEqual(eventsReq.eventCategory.rawValue, 20)
        XCTAssertEqual(eventsReq.eventDay.rawValue, "1")
        XCTAssertEqual(eventsReq.activeFilterCount, 2)

        // Groups: G + DFQ_PG_SIMS_ONLY + DFQ_GROUPS
        let groupsReq = GridSearchRequest(
            tab: .groups,
            maturities: [.general],
            accountMaturity: .general
        )
        XCTAssertEqual(
            groupsReq.groupsQueryFlags,
            GridSearchRequest.dirFindIncludeGeneralFlag
                | GridSearchRequest.dirFindPgSimsOnlyFlag
                | GridSearchRequest.dirFindGroupsFlag
        )
        XCTAssertEqual(groupsReq.activeFilterCount, 0)

        // Classifieds: Firestorm pack_classified_flags_request (PG=4, Mature=8, Adult=64)
        let classifiedsReq = GridSearchRequest(
            tab: .classifieds,
            maturities: [.general, .moderate, .adult],
            accountMaturity: .adult,
            classifiedCategory: .shopping
        )
        XCTAssertEqual(
            classifiedsReq.classifiedsQueryFlags,
            GridSearchRequest.classifiedIncludeGeneralFlag
                | GridSearchRequest.classifiedIncludeModerateFlag
                | GridSearchRequest.classifiedIncludeAdultFlag
        )
        XCTAssertEqual(classifiedsReq.classifiedCategory.rawValue, 1)
        XCTAssertEqual(classifiedsReq.activeFilterCount, 1)

        // Classifieds PG-only sets FILTER_MATURE (2) + INCLUDE_PG (4)
        let pgOnlyClassifieds = GridSearchRequest(
            tab: .classifieds,
            maturities: [.general],
            accountMaturity: .general
        )
        XCTAssertEqual(
            pgOnlyClassifieds.classifiedsQueryFlags,
            GridSearchRequest.classifiedIncludeGeneralFlag | GridSearchRequest.classifiedFilterMatureFlag
        )

        // Land Sales: G + M + sort by area + ascending + maxPrice + minArea
        let landReq = GridSearchRequest(
            tab: .landSales,
            maturities: [.general, .moderate],
            accountMaturity: .adult,
            landType: .mainland,
            landSortKey: .area,
            landSortAscending: true,
            landMaxPrice: 5000,
            landMinArea: 512
        )
        let expectedLandFlags: Int32 = GridSearchRequest.dirFindIncludeGeneralFlag
            | GridSearchRequest.dirFindIncludeModerateFlag
            | GridSearchRequest.dirFindAreaSortFlag
            | GridSearchRequest.dirFindSortAscFlag
            | GridSearchRequest.dirFindLimitByPriceFlag
            | GridSearchRequest.dirFindLimitByAreaFlag
        XCTAssertEqual(landReq.landQueryFlags, expectedLandFlags)
        XCTAssertEqual(landReq.landType.rawValue, 8)
        XCTAssertEqual(landReq.activeFilterCount, 4)

        // Resetting filters clears tab-specific filters and resets queryStart
        var pagedLand = landReq
        pagedLand.queryStart = 200
        let resetLand = pagedLand.resettingFiltersForCurrentTab()
        XCTAssertEqual(resetLand.landType, .all)
        XCTAssertEqual(resetLand.landSortKey, .price)
        XCTAssertTrue(resetLand.landSortAscending)
        XCTAssertNil(resetLand.landMaxPrice)
        XCTAssertNil(resetLand.landMinArea)
        XCTAssertEqual(resetLand.queryStart, 0)
        XCTAssertEqual(resetLand.activeFilterCount, 0)
    }

    func testGridSearchRequestPaginationSteppingAndReset() {
        var req = GridSearchRequest(tab: .places, query: "sandbox")
        XCTAssertEqual(req.queryStart, 0)
        XCTAssertEqual(req.pageNumber, 1)

        // Previous at page 0 clamps at 0
        XCTAssertEqual(req.previousPage().queryStart, 0)

        // Step forward by page size (100)
        req = req.nextPage()
        XCTAssertEqual(req.queryStart, 100)
        XCTAssertEqual(req.pageNumber, 2)

        req = req.nextPage()
        XCTAssertEqual(req.queryStart, 200)
        XCTAssertEqual(req.pageNumber, 3)

        // Step backward
        req = req.previousPage()
        XCTAssertEqual(req.queryStart, 100)
        XCTAssertEqual(req.pageNumber, 2)

        // Resetting pagination returns queryStart to 0
        let reset = req.resettingPagination()
        XCTAssertEqual(reset.queryStart, 0)
        XCTAssertEqual(reset.pageNumber, 1)
    }

    func testClassifiedAndLandSaleResultModelsAndHydrationMerge() {
        let classifiedId = UUID()
        let bareClassified = GridSearchClassifiedResult(
            id: classifiedId,
            name: "Sky Store",
            priceForListing: 500
        )
        XCTAssertTrue(bareClassified.needsDetailHydration)
        XCTAssertEqual(bareClassified.globalX, 0)
        XCTAssertEqual(
            GridSearchAccessibility.classifiedLabel(bareClassified),
            "Sky Store, listing fee L$ 500, rated General"
        )

        let detailClassified = GridSearchClassifiedResult(
            id: classifiedId,
            name: "Sky Store",
            description: "Custom furniture and lighting",
            priceForListing: 500,
            simName: "Ahern",
            parcelName: "Sky Mall",
            globalX: 256_128,
            globalY: 256_064,
            globalZ: 35
        )
        let mergedClassified = bareClassified.mergingDetails(detailClassified)
        XCTAssertFalse(mergedClassified.needsDetailHydration)
        XCTAssertEqual(mergedClassified.simName, "Ahern")
        XCTAssertEqual(mergedClassified.parcelName, "Sky Mall")
        XCTAssertEqual(mergedClassified.description, "Custom furniture and lighting")
        XCTAssertTrue(mergedClassified.globalX > 0 && mergedClassified.globalY > 0)

        let parcelId = UUID()
        let bareLand = GridSearchLandSaleResult(
            id: parcelId.uuidString,
            name: "Waterfront Parcel",
            salePrice: 10240,
            area: 2048,
            isAuction: false
        )
        XCTAssertTrue(bareLand.needsDetailHydration)
        XCTAssertEqual(bareLand.pricePerSquareMeter, 5.0, accuracy: 0.01)
        XCTAssertEqual(bareLand.rowSubtitle, "L$ 10240 · 2048 m² · L$ 5.0/m²")
        XCTAssertEqual(
            GridSearchAccessibility.landSaleLabel(bareLand),
            "Waterfront Parcel, L$ 10240, 2048 square meters"
        )

        let placeDetail = GridSearchPlaceResult(
            id: parcelId.uuidString,
            name: "Waterfront Parcel",
            description: "Protected oceanfront parcel",
            simName: "Blake Sea",
            globalX: 256_128,
            globalY: 256_128,
            globalZ: 22,
            area: 2048
        )
        let mergedLand = bareLand.mergingPlaceDetails(placeDetail)
        XCTAssertFalse(mergedLand.needsDetailHydration)
        XCTAssertEqual(mergedLand.simName, "Blake Sea")
        XCTAssertEqual(mergedLand.description, "Protected oceanfront parcel")
        XCTAssertTrue(mergedLand.globalX > 0 && mergedLand.globalY > 0)
    }

    @MainActor
    func testTeleportStoreForwardsTypedRequestAndHydratesClassifiedAndLand() async {
        let store = TeleportStore()
        store.bindSession(gridKey: "agni", name: "Resident")
        XCTAssertTrue(store.isSessionConnected)
        // performGridSearch stamps the store's account maturity onto the
        // effective request; pin it so the forwarded request matches.
        store.accountMaturityProvider = { .moderate }

        var capturedRequest: GridSearchRequest?
        let classifiedId = UUID()
        let parcelId = UUID()
        store.directorySearchRequestHandler = { request, completion in
            capturedRequest = request
            completion(.success(GridSearchResultsPage(
                classifieds: [
                    GridSearchClassifiedResult(id: classifiedId, name: "Avatar Shop", priceForListing: 250),
                ],
                landSales: [
                    GridSearchLandSaleResult(id: parcelId.uuidString, name: "Hilltop Lot", salePrice: 4096, area: 1024),
                ],
                queryStart: request.queryStart,
                hasMorePages: true
            )))
        }

        let request = GridSearchRequest(
            tab: .classifieds,
            query: "avatar",
            maturities: [.general, .moderate],
            accountMaturity: .moderate,
            classifiedCategory: .shopping,
            queryStart: 100
        )
        store.performGridSearch(request: request)
        await Task.yield()

        XCTAssertEqual(capturedRequest, request)
        XCTAssertEqual(store.activeGridSearchRequest, request)
        XCTAssertEqual(store.gridSearchResults.classifieds.count, 1)
        XCTAssertEqual(store.gridSearchResults.queryStart, 100)
        XCTAssertTrue(store.gridSearchResults.hasMorePages)

        // Classified detail hydration + caching
        var classifiedFetchCount = 0
        store.classifiedDetailHandler = { id, completion in
            classifiedFetchCount += 1
            completion(.success(GridSearchClassifiedResult(
                id: id,
                name: "Avatar Shop",
                description: "Full mesh avatars",
                priceForListing: 250,
                simName: "Morris",
                globalX: 256_128,
                globalY: 256_128,
                globalZ: 25
            )))
        }

        let bareClassified = GridSearchClassifiedResult(id: classifiedId, name: "Avatar Shop", priceForListing: 250)
        var hydratedClassified: GridSearchClassifiedResult?
        store.hydrateClassifiedDetail(bareClassified) { result in
            if case .success(let value) = result {
                hydratedClassified = value
            }
        }
        await Task.yield()
        XCTAssertEqual(classifiedFetchCount, 1)
        XCTAssertEqual(hydratedClassified?.simName, "Morris")
        XCTAssertEqual(store.cachedClassifiedDetail(classifiedId: classifiedId)?.simName, "Morris")

        // Second call hits cache without another round-trip
        store.hydrateClassifiedDetail(bareClassified) { _ in }
        XCTAssertEqual(classifiedFetchCount, 1)

        // Land sale hydration delegates to placeDetailHandler (ParcelInfo)
        store.placeDetailHandler = { id, completion in
            completion(.success(GridSearchPlaceResult(
                id: id.uuidString,
                name: "Hilltop Lot",
                description: "Quiet mainland parcel",
                simName: "Ahern",
                globalX: 256_100,
                globalY: 256_200,
                globalZ: 40,
                area: 1024
            )))
        }
        let bareLand = GridSearchLandSaleResult(id: parcelId.uuidString, name: "Hilltop Lot", salePrice: 4096, area: 1024)
        var hydratedLand: GridSearchLandSaleResult?
        store.hydrateLandSaleDetail(bareLand) { result in
            if case .success(let value) = result {
                hydratedLand = value
            }
        }
        await Task.yield()
        XCTAssertEqual(hydratedLand?.simName, "Ahern")
        XCTAssertEqual(hydratedLand?.description, "Quiet mainland parcel")
        XCTAssertTrue((hydratedLand?.globalX ?? 0) > 0 && (hydratedLand?.globalY ?? 0) > 0)
    }

    func testPendingDirectoryGatewaySignalsUnsupportedForClassifiedsAndLand() {
        let gateway = PendingBaseDirectorySearchGateway()
        var classifiedsOutcome: DirectoryGatewayOutcome<GridSearchResultsPage>?
        gateway.searchDirectory(
            request: GridSearchRequest(tab: .classifieds, query: "test"),
            hasSession: true
        ) { classifiedsOutcome = $0 }
        if case .unsupported = classifiedsOutcome {
            // Expected on grids/builds without live DirClassifiedQuery support
        } else {
            XCTFail("Expected .unsupported for PendingBaseDirectorySearchGateway classifieds")
        }

        var landOutcome: DirectoryGatewayOutcome<GridSearchResultsPage>?
        gateway.searchDirectory(
            request: GridSearchRequest(tab: .landSales),
            hasSession: true
        ) { landOutcome = $0 }
        if case .unsupported = landOutcome {
            // Expected on grids/builds without live DirLandQuery support
        } else {
            XCTFail("Expected .unsupported for PendingBaseDirectorySearchGateway landSales")
        }

        var detailOutcome: DirectoryGatewayOutcome<GridSearchClassifiedResult>?
        gateway.fetchClassifiedDetail(classifiedId: UUID(), hasSession: true) { detailOutcome = $0 }
        if case .unsupported = detailOutcome {
            // Expected
        } else {
            XCTFail("Expected .unsupported for PendingBaseDirectorySearchGateway classified detail")
        }
    }

    @MainActor
    func testTeleportStoreLoadMapTileImageOffMainDecodeBoundedLRUAndClear() async throws {
        #if canImport(ImageIO) && (canImport(UIKit) || canImport(AppKit))
            final class DecodeCounter: @unchecked Sendable {
                private let lock = NSLock()
                private var total = 0
                private var mainThread = 0

                func record(isMainThread: Bool) {
                    lock.lock()
                    total += 1
                    if isMainThread {
                        mainThread += 1
                    }
                    lock.unlock()
                }

                func snapshot() -> (total: Int, mainThread: Int) {
                    lock.lock()
                    defer { lock.unlock() }
                    return (total, mainThread)
                }
            }

            let pngData = Data([
                0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
                0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
                0x00, 0x00, 0x00, 0x04, 0x00, 0x00, 0x00, 0x04,
                0x08, 0x02, 0x00, 0x00, 0x00, 0x26, 0x93, 0x09,
                0x29, 0x00, 0x00, 0x00, 0x10, 0x49, 0x44, 0x41,
                0x54, 0x78, 0x9C, 0x63, 0x50, 0x48, 0x58, 0x00,
                0x47, 0x0C, 0xC4, 0x71, 0x00, 0xCC, 0x43, 0x12,
                0x01, 0xB0, 0xB4, 0x9C, 0xD7, 0x00, 0x00, 0x00,
                0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60,
                0x82,
            ])

            let store = TeleportStore()
            let counter = DecodeCounter()
            store.onMapTileImageDecode = { isMainThread in
                counter.record(isMainThread: isMainThread)
            }
            store.configureMapServerURL("https://tiles.mygrid.example/maps/", gridKey: "agni")
            store.worldMapTileStore.storeTileData(pngData, x: 1000, y: 1000, zoomLevel: 1)

            // First call decodes off @MainActor and caches the PlatformImage.
            let first = try await XCTUnwrap(store.loadMapTileImage(x: 1000, y: 1000, zoomLevel: 1))
            let afterFirst = counter.snapshot()
            XCTAssertEqual(afterFirst.total, 1)
            XCTAssertEqual(afterFirst.mainThread, 0)
            XCTAssertEqual(store.cachedMapTileImageCount, 1)

            // Second call returns the exact cached PlatformImage without re-decoding.
            let second = try await XCTUnwrap(store.loadMapTileImage(x: 1000, y: 1000, zoomLevel: 1))
            XCTAssertTrue(first === second)
            XCTAssertEqual(counter.snapshot().total, 1)

            // Populate 65 distinct tiles to verify the 64-entry LRU cap.
            for idx in 1 ..< 66 {
                store.worldMapTileStore.storeTileData(pngData, x: 1000 + idx, y: 1000, zoomLevel: 1)
                _ = await store.loadMapTileImage(x: 1000 + idx, y: 1000, zoomLevel: 1)
            }
            XCTAssertEqual(store.cachedMapTileImageCount, WorldMapTileStore.defaultMaxEntries)
            XCTAssertEqual(counter.snapshot().mainThread, 0)

            // Switching grids clears decoded image cache immediately.
            store.configureMapServerURL(nil, gridKey: "osgrid")
            XCTAssertEqual(store.cachedMapTileImageCount, 0)

            // Reloading and logging out clears decoded image cache.
            store.worldMapTileStore.storeTileData(pngData, x: 2000, y: 2000, zoomLevel: 1)
            _ = await store.loadMapTileImage(x: 2000, y: 2000, zoomLevel: 1)
            XCTAssertEqual(store.cachedMapTileImageCount, 1)
            store.clear()
            XCTAssertEqual(store.cachedMapTileImageCount, 0)
        #endif
    }
}
