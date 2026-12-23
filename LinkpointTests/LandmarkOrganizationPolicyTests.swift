// LandmarkOrganizationPolicyTests.swift — Unit tests for LandmarkOrganizationPolicy.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class LandmarkOrganizationPolicyTests: XCTestCase {
    // MARK: - Helpers

    private func makeFolder(
        id: UUID = UUID(),
        parentId: UUID,
        name: String,
        typeDefault: Int = -1
    ) -> InventoryFolderInfo {
        InventoryFolderInfo(
            id: id,
            parentId: parentId,
            name: name,
            typeDefault: typeDefault,
            version: 1
        )
    }

    private func makeItem(
        id: UUID = UUID(),
        parentId: UUID,
        name: String,
        assetType: Int = 3,
        invType: Int = 3,
        assetId: UUID? = UUID(),
        description: String = ""
    ) -> InventoryItemInfo {
        InventoryItemInfo(
            id: id,
            parentId: parentId,
            name: name,
            assetType: assetType,
            description: description,
            assetId: assetId,
            invType: invType
        )
    }

    private func makeHistoryEntry(
        regionName: String,
        x: Float = 128,
        y: Float = 128,
        z: Float = 25,
        timestampMs: Int64
    ) -> TeleportHistoryEntry {
        TeleportHistoryEntry(
            regionName: regionName,
            regionHandle: 0,
            x: x,
            y: y,
            z: z,
            timestampMs: timestampMs
        )
    }

    // MARK: - Folder Tree Extraction

    func testExtractsRecursiveFolderTreeWithDepthsLoadedStateAndDestinationFolders() {
        let rootId = UUID()
        let landmarksId = UUID()
        let clubsId = UUID()
        let jazzId = UUID()
        let unloadedId = UUID()

        let rootLandmark = makeItem(parentId: landmarksId, name: "Home Base")
        let clubLandmark = makeItem(parentId: clubsId, name: "Blue Note")
        let jazzLandmark = makeItem(parentId: jazzId, name: "Midnight Lounge")
        let notecard = makeItem(parentId: landmarksId, name: "Readme", assetType: 7, invType: 7)

        let snapshot = InventorySnapshot(
            rootId: rootId,
            folders: [
                rootId: makeFolder(id: rootId, parentId: InventoryStreaming.nullUuid, name: "My Inventory", typeDefault: 8),
                landmarksId: makeFolder(id: landmarksId, parentId: rootId, name: "Landmarks", typeDefault: 3),
                clubsId: makeFolder(id: clubsId, parentId: landmarksId, name: "Clubs"),
                jazzId: makeFolder(id: jazzId, parentId: clubsId, name: "Jazz"),
                unloadedId: makeFolder(id: unloadedId, parentId: landmarksId, name: "Unloaded Spots"),
            ],
            items: [
                landmarksId: [rootLandmark, notecard],
                clubsId: [clubLandmark],
                jazzId: [jazzLandmark],
            ],
            loaded: [rootId, landmarksId, clubsId, jazzId]
        )

        let tree = LandmarkOrganizationPolicy.extractLandmarkFolderTree(from: snapshot)

        XCTAssertEqual(tree.rootFolderId, landmarksId)
        XCTAssertEqual(tree.rootName, "Landmarks")
        XCTAssertEqual(tree.rootLandmarks.map(\.id), [rootLandmark.id])
        XCTAssertEqual(tree.subfolders.map(\.name), ["Clubs", "Unloaded Spots"])

        let clubsNode = tree.subfolders[0]
        XCTAssertEqual(clubsNode.depth, 0)
        XCTAssertTrue(clubsNode.isLoaded)
        XCTAssertEqual(clubsNode.directLandmarks.map(\.id), [clubLandmark.id])
        XCTAssertEqual(clubsNode.totalLandmarkCount, 2)
        XCTAssertEqual(clubsNode.subfolders.count, 1)

        let jazzNode = clubsNode.subfolders[0]
        XCTAssertEqual(jazzNode.name, "Jazz")
        XCTAssertEqual(jazzNode.depth, 1)
        XCTAssertEqual(jazzNode.path, "Landmarks / Clubs / Jazz")
        XCTAssertEqual(jazzNode.directLandmarks.map(\.id), [jazzLandmark.id])

        let unloadedNode = tree.subfolders[1]
        XCTAssertFalse(unloadedNode.isLoaded)
        XCTAssertEqual(unloadedNode.totalLandmarkCount, 0)

        XCTAssertNil(tree.otherFoldersNode)
        XCTAssertEqual(tree.allLandmarks.count, 3)
        XCTAssertEqual(tree.folderPathByItemId[jazzLandmark.id], "Landmarks / Clubs / Jazz")

        XCTAssertEqual(
            tree.destinationFolders.map { "\($0.depth):\($0.path)" },
            [
                "0:Landmarks",
                "1:Landmarks / Clubs",
                "2:Landmarks / Clubs / Jazz",
                "1:Landmarks / Unloaded Spots",
            ]
        )
    }

    func testExcludesTrashAndLibraryFoldersAndResolvesLinks() {
        let rootId = UUID()
        let landmarksId = UUID()
        let trashId = UUID()
        let trashSubId = UUID()
        let libraryId = UUID()
        let librarySubId = UUID()

        let realLandmarkAssetId = UUID()
        let realLandmark = makeItem(
            parentId: landmarksId,
            name: "Original Plaza",
            assetId: realLandmarkAssetId
        )
        let linkToLandmark = makeItem(
            parentId: landmarksId,
            name: "Link to Plaza",
            assetType: 24, // AT_LINK
            invType: 3,
            assetId: realLandmark.id
        )
        let trashedLandmark = makeItem(parentId: trashSubId, name: "Trashed Place")
        let libraryLandmark = makeItem(parentId: librarySubId, name: "Library Welcome")

        let snapshot = InventorySnapshot(
            rootId: rootId,
            folders: [
                rootId: makeFolder(id: rootId, parentId: InventoryStreaming.nullUuid, name: "My Inventory", typeDefault: 8),
                landmarksId: makeFolder(id: landmarksId, parentId: rootId, name: "Landmarks", typeDefault: 3),
                trashId: makeFolder(id: trashId, parentId: rootId, name: "Trash", typeDefault: 14),
                trashSubId: makeFolder(id: trashSubId, parentId: trashId, name: "Deleted Landmarks"),
                libraryId: makeFolder(id: libraryId, parentId: InventoryStreaming.nullUuid, name: "Library", typeDefault: 8),
                librarySubId: makeFolder(id: librarySubId, parentId: libraryId, name: "Landmarks", typeDefault: 3),
            ],
            items: [
                landmarksId: [realLandmark, linkToLandmark],
                trashSubId: [trashedLandmark],
                librarySubId: [libraryLandmark],
            ],
            loaded: [rootId, landmarksId, trashId, trashSubId, libraryId, librarySubId]
        )

        let tree = LandmarkOrganizationPolicy.extractLandmarkFolderTree(
            from: snapshot,
            libraryFolderIds: [libraryId]
        )

        XCTAssertEqual(tree.rootFolderId, landmarksId)
        XCTAssertEqual(Set(tree.rootLandmarks.map(\.id)), Set([realLandmark.id, linkToLandmark.id]))
        XCTAssertNil(tree.otherFoldersNode)
        XCTAssertFalse(tree.allLandmarks.contains { $0.id == trashedLandmark.id })
        XCTAssertFalse(tree.allLandmarks.contains { $0.id == libraryLandmark.id })
    }

    func testGroupsOutsideLandmarksIntoVirtualOtherFoldersAndDeduplicatesFavorites() {
        let rootId = UUID()
        let landmarksId = UUID()
        let objectsId = UUID()
        let favoritesId = UUID()

        let sharedAssetId = UUID()
        let inLandmarks = makeItem(parentId: landmarksId, name: "Sandbox", assetId: sharedAssetId)
        let inObjects = makeItem(parentId: objectsId, name: "Event Venue")
        let dupInFavorites = makeItem(parentId: favoritesId, name: "Sandbox", assetId: sharedAssetId)
        let uniqueInFavorites = makeItem(parentId: favoritesId, name: "Favorite Only Spot")

        let snapshot = InventorySnapshot(
            rootId: rootId,
            folders: [
                rootId: makeFolder(id: rootId, parentId: InventoryStreaming.nullUuid, name: "My Inventory", typeDefault: 8),
                landmarksId: makeFolder(id: landmarksId, parentId: rootId, name: "Landmarks", typeDefault: 3),
                objectsId: makeFolder(id: objectsId, parentId: rootId, name: "Objects", typeDefault: 6),
                favoritesId: makeFolder(id: favoritesId, parentId: rootId, name: "Favorites", typeDefault: 23),
            ],
            items: [
                landmarksId: [inLandmarks],
                objectsId: [inObjects],
                favoritesId: [dupInFavorites, uniqueInFavorites],
            ],
            loaded: [rootId, landmarksId, objectsId, favoritesId]
        )

        let tree = LandmarkOrganizationPolicy.extractLandmarkFolderTree(from: snapshot)

        XCTAssertNotNil(tree.otherFoldersNode)
        XCTAssertTrue(tree.otherFoldersNode?.isVirtualOther == true)
        XCTAssertEqual(
            tree.otherFoldersNode?.directLandmarks.map(\.name),
            ["Event Venue", "Favorite Only Spot"]
        )
        XCTAssertEqual(tree.folderPathByItemId[inObjects.id], "Objects")
        XCTAssertEqual(tree.folderPathByItemId[uniqueInFavorites.id], "Favorites")
        XCTAssertFalse(tree.allLandmarks.contains { $0.id == dupInFavorites.id })
    }

    // MARK: - Search Filtering

    func testFilterLandmarksMatchesNameDescriptionAndFolderPath() {
        let rootId = UUID()
        let landmarksId = UUID()
        let shoppingId = UUID()

        let lm1 = makeItem(
            parentId: shoppingId,
            name: "Hair Boutique",
            description: "Mainstore in Ahern"
        )
        let lm2 = makeItem(
            parentId: landmarksId,
            name: "Quiet Beach",
            description: "secondlife://Coral%20Bay/120/80/22"
        )

        let snapshot = InventorySnapshot(
            rootId: rootId,
            folders: [
                rootId: makeFolder(id: rootId, parentId: InventoryStreaming.nullUuid, name: "My Inventory", typeDefault: 8),
                landmarksId: makeFolder(id: landmarksId, parentId: rootId, name: "Landmarks", typeDefault: 3),
                shoppingId: makeFolder(id: shoppingId, parentId: landmarksId, name: "Shopping"),
            ],
            items: [
                landmarksId: [lm2],
                shoppingId: [lm1],
            ],
            loaded: [rootId, landmarksId, shoppingId]
        )

        let tree = LandmarkOrganizationPolicy.extractLandmarkFolderTree(from: snapshot)

        XCTAssertEqual(LandmarkOrganizationPolicy.filterLandmarks(tree, query: "  ").count, 2)
        XCTAssertEqual(LandmarkOrganizationPolicy.filterLandmarks(tree, query: "boutique").map(\.id), [lm1.id])
        XCTAssertEqual(LandmarkOrganizationPolicy.filterLandmarks(tree, query: "coral").map(\.id), [lm2.id])
        XCTAssertEqual(LandmarkOrganizationPolicy.filterLandmarks(tree, query: "shopping").map(\.id), [lm1.id])
        XCTAssertTrue(LandmarkOrganizationPolicy.filterLandmarks(tree, query: "nonexistent").isEmpty)
    }

    // MARK: - Teleport History Date Bucketing

    func testGroupHistoryByDateBucketsIntoTodayYesterdayAndEarlier() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!

        // 2026-06-15 14:00:00 UTC
        let nowComponents = DateComponents(year: 2026, month: 6, day: 15, hour: 14, minute: 0, second: 0)
        let nowDate = calendar.date(from: nowComponents)!
        let nowMs = Int64(nowDate.timeIntervalSince1970 * 1000)

        let todayEntry = makeHistoryEntry(
            regionName: "Ahern",
            timestampMs: Int64(calendar.date(from: DateComponents(year: 2026, month: 6, day: 15, hour: 0, minute: 1))!.timeIntervalSince1970 * 1000)
        )
        let yesterdayEntry = makeHistoryEntry(
            regionName: "Morris",
            timestampMs: Int64(calendar.date(from: DateComponents(year: 2026, month: 6, day: 14, hour: 23, minute: 59))!.timeIntervalSince1970 * 1000)
        )
        let earlierEntry = makeHistoryEntry(
            regionName: "Da Boom",
            timestampMs: Int64(calendar.date(from: DateComponents(year: 2026, month: 6, day: 10, hour: 12, minute: 0))!.timeIntervalSince1970 * 1000)
        )

        let sections = LandmarkOrganizationPolicy.groupHistoryByDate(
            [todayEntry, yesterdayEntry, earlierEntry],
            nowMs: nowMs,
            calendar: calendar
        )

        XCTAssertEqual(sections.map(\.bucket), [.today, .yesterday, .earlier])
        XCTAssertEqual(sections[0].entries.map(\.regionName), ["Ahern"])
        XCTAssertEqual(sections[1].entries.map(\.regionName), ["Morris"])
        XCTAssertEqual(sections[2].entries.map(\.regionName), ["Da Boom"])

        let emptySections = LandmarkOrganizationPolicy.groupHistoryByDate([], nowMs: nowMs, calendar: calendar)
        XCTAssertTrue(emptySections.isEmpty)
    }

    // MARK: - SLURL Formatting

    func testFormatSlurlSupportsSecondLifeAndOpenSimHopUrls() {
        XCTAssertEqual(
            LandmarkOrganizationPolicy.formatSlurl(region: "Da Boom", x: 128, y: 64, z: 25),
            "secondlife://Da%20Boom/128/64/25"
        )
        XCTAssertEqual(
            LandmarkOrganizationPolicy.formatSlurl(
                region: "Welcome Hub",
                x: 300,
                y: -5,
                z: 40,
                gridHost: "grid.osgrid.org:8002"
            ),
            "hop://grid.osgrid.org:8002/Welcome%20Hub/255/0/40"
        )

        let historyEntry = makeHistoryEntry(regionName: "Ahern", x: 100.7, y: 200.2, z: 33.9, timestampMs: 1_000)
        XCTAssertEqual(
            LandmarkOrganizationPolicy.formatSlurl(for: historyEntry),
            "secondlife://Ahern/100/200/33"
        )
    }

    // MARK: - Favorite Eligibility

    func testCanToggleLandmarkFavoriteRejectsEmbeddedNotecardAndMissingItems() {
        let rootId = UUID()
        let landmarksId = UUID()
        let realItem = makeItem(parentId: landmarksId, name: "Real Landmark")
        let embeddedItem = makeItem(parentId: InventoryStreaming.nullUuid, name: "Embedded Landmark")
        let orphanItem = makeItem(parentId: landmarksId, name: "Orphan Landmark")

        let snapshot = InventorySnapshot(
            rootId: rootId,
            folders: [
                rootId: makeFolder(id: rootId, parentId: InventoryStreaming.nullUuid, name: "My Inventory", typeDefault: 8),
                landmarksId: makeFolder(id: landmarksId, parentId: rootId, name: "Landmarks", typeDefault: 3),
            ],
            items: [landmarksId: [realItem]],
            loaded: [rootId, landmarksId]
        )

        XCTAssertTrue(LandmarkOrganizationPolicy.canToggleLandmarkFavorite(realItem, in: snapshot))
        XCTAssertFalse(LandmarkOrganizationPolicy.canToggleLandmarkFavorite(embeddedItem, in: snapshot))
        XCTAssertFalse(LandmarkOrganizationPolicy.canToggleLandmarkFavorite(orphanItem, in: snapshot))
    }

    // MARK: - Landmark Asset Parsing & Destination Resolution

    func testParseLandmarkAssetParsesVersion2Payload() {
        let regionUuid = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
        // Grid (1000, 1000) -> global (256000, 256000) -> handle = (256000 << 32) | 256000
        let handle: UInt64 = (UInt64(256_000) << 32) | UInt64(256_000)
        let raw = """
        Landmark version 2
        region_id \(regionUuid.uuidString.lowercased())
        local_pos 128.5 64.25 32.0
        region_handle \(handle)
        """

        let parsed = LandmarkOrganizationPolicy.parseLandmarkAsset(raw)
        XCTAssertNotNil(parsed)
        XCTAssertEqual(parsed?.version, 2)
        XCTAssertEqual(parsed?.regionId, regionUuid)
        XCTAssertEqual(parsed?.regionHandle, handle)
        XCTAssertEqual(parsed?.gridX, 1000)
        XCTAssertEqual(parsed?.gridY, 1000)
        XCTAssertEqual(parsed?.localX, 128.5)
        XCTAssertEqual(parsed?.localY, 64.25)
        XCTAssertEqual(parsed?.localZ, 32.0)

        XCTAssertNil(LandmarkOrganizationPolicy.parseLandmarkAsset("   "))
        XCTAssertNil(LandmarkOrganizationPolicy.parseLandmarkAsset("not a landmark"))
    }

    func testResolveCachedOrHintDestinationPrefersCacheThenSlurlThenParenthesizedCoords() {
        let rootId = UUID()
        let landmarksId = UUID()
        let cachedItem = makeItem(
            parentId: landmarksId,
            name: "Cached Spot",
            description: "secondlife://Fallback/1/2/3"
        )
        let slurlItem = makeItem(
            parentId: landmarksId,
            name: "SLURL Spot",
            description: "Visit secondlife://Ahern/120/90/24 today"
        )
        let parenItem = makeItem(
            parentId: landmarksId,
            name: "Club, Da Boom (150, 200, 35)",
            description: ""
        )

        let snapshot = InventorySnapshot(
            rootId: rootId,
            folders: [
                rootId: makeFolder(id: rootId, parentId: InventoryStreaming.nullUuid, name: "My Inventory", typeDefault: 8),
                landmarksId: makeFolder(id: landmarksId, parentId: rootId, name: "Landmarks", typeDefault: 3),
            ],
            items: [landmarksId: [cachedItem, slurlItem, parenItem]],
            loaded: [rootId, landmarksId]
        )

        let cachedDest = SlurlDestination(region: "Morris", x: 42, y: 84, z: 21)
        let resolvedCached = LandmarkOrganizationPolicy.resolveCachedOrHintDestination(
            item: cachedItem,
            snapshot: snapshot,
            cachedDestinations: [cachedItem.id: cachedDest]
        )
        XCTAssertEqual(resolvedCached?.destination, cachedDest)
        XCTAssertEqual(resolvedCached?.slurl, "secondlife://Morris/42/84/21")

        let resolvedSlurl = LandmarkOrganizationPolicy.resolveCachedOrHintDestination(
            item: slurlItem,
            snapshot: snapshot,
            cachedDestinations: [:]
        )
        XCTAssertEqual(resolvedSlurl?.destination.region, "Ahern")
        XCTAssertEqual(resolvedSlurl?.destination.x, 120)
        XCTAssertEqual(resolvedSlurl?.destination.y, 90)
        XCTAssertEqual(resolvedSlurl?.destination.z, 24)

        let resolvedParen = LandmarkOrganizationPolicy.resolveCachedOrHintDestination(
            item: parenItem,
            snapshot: snapshot,
            cachedDestinations: [:]
        )
        XCTAssertEqual(resolvedParen?.destination.region, "Da Boom")
        XCTAssertEqual(resolvedParen?.destination.x, 150)
        XCTAssertEqual(resolvedParen?.destination.y, 200)
        XCTAssertEqual(resolvedParen?.destination.z, 35)
    }

    // s1832: ViewerAsset landmark URL builder mirrors
    // the gesture/notecard builders -- opted-in
    // cleartext cap validates, strict grid rejects,
    // stale id replaced.
    func testLandmarkViewerAssetURLBuilder() {
        let assetId = UUID(
            uuidString: "11111111-2222-3333-4444-555555555555"
        )!
        let cleartext = "http://sim.example.com:9000/cap/va"
            + "?landmark_id=00000000-0000-0000-0000-000000000001"
        let opted = EndpointSecurityPolicy.policyForGrid(
            key: "custom", localKey: "local", isCustom: true,
            loginUrl: "https://sim.example.com/",
            allowCleartextCaps: true, allowInsecureTls: false
        )
        XCTAssertEqual(
            LandmarkViewerAssetURL.build(
                capUrl: cleartext, assetId: assetId, policy: opted
            )?
                .absoluteString,
            "http://sim.example.com:9000/cap/va"
                + "?landmark_id=11111111-2222-3333-4444-555555555555"
        )
        XCTAssertNil(
            LandmarkViewerAssetURL.build(
                capUrl: cleartext, assetId: assetId, policy: .publicOnly
            )
        )
        XCTAssertEqual(
            LandmarkViewerAssetURL.build(
                capUrl: "https://sim.example.com/cap/va",
                assetId: assetId, policy: .publicOnly
            )?.absoluteString,
            "https://sim.example.com/cap/va"
                + "?landmark_id=11111111-2222-3333-4444-555555555555"
        )
    }
}
