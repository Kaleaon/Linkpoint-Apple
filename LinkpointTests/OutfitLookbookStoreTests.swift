// OutfitLookbookStoreTests.swift — Unit tests for OutfitLookbookStore,
// thumbnail downscaling bounds (<= 256x320 px), multi-account isolation,
// pinned-first sorting, orphan cleanup, and World Tools Outfits wiring.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class OutfitLookbookStoreTests: XCTestCase {
    private var tempRoot: URL!
    private var defaultsSuiteName: String!
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("outfit-lookbook-tests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defaultsSuiteName = "com.linkpoint.tests.lookbook.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: defaultsSuiteName)
        defaults.removePersistentDomain(forName: defaultsSuiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: defaultsSuiteName)
        try? FileManager.default.removeItem(at: tempRoot)
        defaults = nil
        defaultsSuiteName = nil
        tempRoot = nil
        super.tearDown()
    }

    // MARK: - Thumbnail Downscaling Bounds (<= 256x320)

    func testThumbnailBoundsDownscalesLargePortraitProportionally() {
        let scaled = OutfitLookbookThumbnailBounds.scaledSize(width: 1080, height: 1920)
        XCTAssertNotNil(scaled)
        XCTAssertLessThanOrEqual(scaled!.width, 256)
        XCTAssertLessThanOrEqual(scaled!.height, 320)
        XCTAssertEqual(scaled!.width, 180)
        XCTAssertEqual(scaled!.height, 320)
        XCTAssertTrue(OutfitLookbookThumbnailBounds.isWithinBounds(width: scaled!.width, height: scaled!.height))
    }

    func testThumbnailBoundsDownscalesLargeLandscapeProportionally() {
        let scaled = OutfitLookbookThumbnailBounds.scaledSize(width: 1920, height: 1080)
        XCTAssertNotNil(scaled)
        XCTAssertLessThanOrEqual(scaled!.width, 256)
        XCTAssertLessThanOrEqual(scaled!.height, 320)
        XCTAssertEqual(scaled!.width, 256)
        XCTAssertEqual(scaled!.height, 144)
        XCTAssertTrue(OutfitLookbookThumbnailBounds.isWithinBounds(width: scaled!.width, height: scaled!.height))
    }

    func testThumbnailBoundsDoesNotUpscaleSmallImage() {
        let scaled = OutfitLookbookThumbnailBounds.scaledSize(width: 120, height: 160)
        XCTAssertEqual(scaled, OutfitLookbookPixelSize(width: 120, height: 160))
    }

    func testThumbnailBoundsRejectsZeroOrNegativeDimensions() {
        XCTAssertNil(OutfitLookbookThumbnailBounds.scaledSize(width: 0, height: 320))
        XCTAssertNil(OutfitLookbookThumbnailBounds.scaledSize(width: 256, height: -10))
        XCTAssertFalse(OutfitLookbookThumbnailBounds.isWithinBounds(width: 0, height: 100))
        XCTAssertFalse(OutfitLookbookThumbnailBounds.isWithinBounds(width: 257, height: 320))
        XCTAssertFalse(OutfitLookbookThumbnailBounds.isWithinBounds(width: 256, height: 321))
    }

    // MARK: - Multi-Account Isolation

    @MainActor
    func testMultiAccountIsolationForPinsAndThumbnails() {
        let store = OutfitLookbookStore(defaults: defaults, rootDirectory: tempRoot)
        let folderA = UUID()
        let folderB = UUID()
        let thumbA = Data([0xFF, 0xD8, 0xFF, 0x01])
        let thumbB = Data([0x89, 0x50, 0x4E, 0x47])

        // Bind Account A and store pin + thumbnail.
        store.bindAccount(gridKey: "agni", name: "Alice Resident")
        store.setPinned(folderA, pinned: true)
        XCTAssertTrue(store.saveThumbnailData(thumbA, for: folderA, format: .jpeg))
        XCTAssertTrue(store.isPinned(folderA))
        XCTAssertEqual(store.thumbnailData(for: folderA), thumbA)

        // Verify exact UserDefaults key prefix `outfit_pinned_v1_<accountScope>`.
        let keyA = OutfitLookbookStore.pinnedDefaultsKey(gridKey: "agni", name: "Alice Resident")
        XCTAssertTrue(keyA.hasPrefix("outfit_pinned_v1_"))
        XCTAssertEqual(defaults.stringArray(forKey: keyA), [folderA.uuidString.lowercased()])

        // Switch to Account B: Account A's pins and thumbnails must not leak.
        store.bindAccount(gridKey: "agni", name: "Bob Resident")
        XCTAssertFalse(store.isPinned(folderA))
        XCTAssertNil(store.thumbnailData(for: folderA))
        XCTAssertFalse(store.hasThumbnail(for: folderA))

        store.setPinned(folderB, pinned: true)
        XCTAssertTrue(store.saveThumbnailData(thumbB, for: folderB, format: .png))
        XCTAssertTrue(store.isPinned(folderB))
        XCTAssertEqual(store.thumbnailData(for: folderB), thumbB)

        // Switch back to Account A: Account A's state is intact and Account B's is isolated.
        store.bindAccount(gridKey: "agni", name: "Alice Resident")
        XCTAssertTrue(store.isPinned(folderA))
        XCTAssertFalse(store.isPinned(folderB))
        XCTAssertEqual(store.thumbnailData(for: folderA), thumbA)
        XCTAssertNil(store.thumbnailData(for: folderB))
    }

    // MARK: - Pinned-First Sorting, Filtering & Active Outfit

    @MainActor
    func testPinnedFirstSortingFilteringAndSearch() {
        let store = OutfitLookbookStore(defaults: defaults, rootDirectory: tempRoot)
        store.bindAccount(gridKey: "agni", name: "Alice Resident")

        let zeta = makeFolder(name: "Zeta Evening")
        let alpha = makeFolder(name: "Alpha Casual")
        let beta = makeFolder(name: "Beta Formal")

        store.setPinned(zeta.id, pinned: true)
        store.setPinned(beta.id, pinned: true)

        let allEntries = store.sortedEntries(
            folders: [zeta, alpha, beta],
            itemCounts: [zeta.id: 5, alpha.id: 3, beta.id: 8],
            activeFolderId: alpha.id,
            filter: .all
        )
        XCTAssertEqual(allEntries.map(\.folder.name), ["Beta Formal", "Zeta Evening", "Alpha Casual"])
        XCTAssertEqual(allEntries.map(\.isPinned), [true, true, false])
        XCTAssertEqual(allEntries.map(\.isActive), [false, false, true])
        XCTAssertEqual(allEntries.map(\.itemCount), [8, 5, 3])

        let pinnedOnly = store.sortedEntries(
            folders: [zeta, alpha, beta],
            filter: .pinned
        )
        XCTAssertEqual(pinnedOnly.map(\.folder.name), ["Beta Formal", "Zeta Evening"])

        let searched = store.sortedEntries(
            folders: [zeta, alpha, beta],
            filter: .all,
            query: "evening"
        )
        XCTAssertEqual(searched.map(\.folder.name), ["Zeta Evening"])
    }

    @MainActor
    func testActiveOutfitFolderIdResolvesFromCofLinkFolder() {
        let rootId = UUID()
        let cofId = UUID()
        let myOutfitsId = UUID()
        let activeOutfitId = UUID()

        let root = InventoryFolderInfo(id: rootId, parentId: nil, name: "My Inventory", typeDefault: 8, version: 1)
        let cof = InventoryFolderInfo(id: cofId, parentId: rootId, name: "Current Outfit", typeDefault: 46, version: 1)
        let myOutfits = InventoryFolderInfo(id: myOutfitsId, parentId: rootId, name: "My Outfits", typeDefault: 48, version: 1)
        let outfit = InventoryFolderInfo(id: activeOutfitId, parentId: myOutfitsId, name: "Cyberpunk", typeDefault: -1, version: 1)

        let baseLink = InventoryItemInfo(
            id: UUID(),
            parentId: cofId,
            name: "Cyberpunk",
            assetType: InventoryFindOriginalLogic.assetLinkFolder,
            description: "",
            assetId: activeOutfitId
        )

        let snapshot = InventorySnapshot(
            rootId: rootId,
            folders: [
                rootId: root,
                cofId: cof,
                myOutfitsId: myOutfits,
                activeOutfitId: outfit,
            ],
            items: [cofId: [baseLink]],
            loaded: [rootId, cofId, myOutfitsId, activeOutfitId]
        )

        XCTAssertEqual(OutfitLookbookStore.activeOutfitFolderId(in: snapshot), activeOutfitId)
    }

    // MARK: - Orphan Cleanup & Account Removal

    @MainActor
    func testRemoveOutfitArtifactsAndPruneOrphans() {
        let store = OutfitLookbookStore(defaults: defaults, rootDirectory: tempRoot)
        store.bindAccount(gridKey: "agni", name: "Alice Resident")

        let keepId = UUID()
        let deletedId = UUID()
        let orphanedId = UUID()

        store.setPinned(keepId, pinned: true)
        store.setPinned(deletedId, pinned: true)
        store.setPinned(orphanedId, pinned: true)

        XCTAssertTrue(store.saveThumbnailData(Data([1, 2, 3]), for: keepId, format: .jpeg))
        XCTAssertTrue(store.saveThumbnailData(Data([4, 5, 6]), for: deletedId, format: .heic))
        XCTAssertTrue(store.saveThumbnailData(Data([7, 8, 9]), for: orphanedId, format: .png))

        // Deleting a single outfit folder removes its pin and thumbnail.
        store.removeOutfitArtifacts(for: deletedId)
        XCTAssertFalse(store.isPinned(deletedId))
        XCTAssertFalse(store.hasThumbnail(for: deletedId))
        XCTAssertTrue(store.isPinned(keepId))
        XCTAssertTrue(store.hasThumbnail(for: keepId))

        // Bulk prune removes any remaining pins/thumbnails not in validFolderIds.
        let removed = store.pruneOrphans(validFolderIds: [keepId])
        XCTAssertGreaterThanOrEqual(removed, 2)
        XCTAssertTrue(store.isPinned(keepId))
        XCTAssertTrue(store.hasThumbnail(for: keepId))
        XCTAssertFalse(store.isPinned(orphanedId))
        XCTAssertFalse(store.hasThumbnail(for: orphanedId))
    }

    @MainActor
    func testClearAccountDataRemovesAllAccountPinsAndThumbnails() {
        let store = OutfitLookbookStore(defaults: defaults, rootDirectory: tempRoot)
        store.bindAccount(gridKey: "agni", name: "Alice Resident")
        let folderId = UUID()
        store.setPinned(folderId, pinned: true)
        XCTAssertTrue(store.saveThumbnailData(Data([10, 20, 30]), for: folderId, format: .jpeg))

        store.clearAccountData(gridKey: "agni", name: "Alice Resident")

        XCTAssertFalse(store.isPinned(folderId))
        XCTAssertFalse(store.hasThumbnail(for: folderId))
        let key = OutfitLookbookStore.pinnedDefaultsKey(gridKey: "agni", name: "Alice Resident")
        XCTAssertNil(defaults.object(forKey: key))
    }

    @MainActor
    func testRemoveSavedAccountClearsOutfitLookbookData() {
        let store = OutfitLookbookStore(defaults: defaults, rootDirectory: tempRoot)
        store.bindAccount(gridKey: "agni", name: "Alice Resident")
        let folderId = UUID()
        store.setPinned(folderId, pinned: true)
        XCTAssertTrue(store.saveThumbnailData(Data([10, 20, 30]), for: folderId, format: .jpeg))

        let lifecycleStore = SessionLifecycleStore(defaults: defaults)
        lifecycleStore.onRemoveSavedAccount = { profile in
            store.clearAccountData(gridKey: profile.gridKey, name: profile.name)
        }
        let profile = LoginProfile.sanitized(name: "Alice Resident", gridKey: "agni", customUrl: "", start: "last")
        lifecycleStore.removeSavedAccount(profile)

        XCTAssertFalse(store.isPinned(folderId))
        XCTAssertFalse(store.hasThumbnail(for: folderId))
        let key = OutfitLookbookStore.pinnedDefaultsKey(gridKey: "agni", name: "Alice Resident")
        XCTAssertNil(defaults.object(forKey: key))
    }

    // MARK: - World Tools Outfits Entry Wiring

    func testWorldToolsMenuOutfitsEntryResolvesToLookbookSheet() {
        var cockpit = WorldCockpitState()
        cockpit.outfitsAvailable = true
        let menu = WorldToolsMenu(
            cockpit: cockpit,
            supportedItems: WorldToolsMenu.hostSupportedItems
        )
        XCTAssertTrue(menu.visibleItems.contains(.outfits))
        XCTAssertEqual(WorldToolsMenuItem.outfits.testTag, "world_outfits_chip")
        XCTAssertEqual(WorldToolsMenuItem.outfits.label, "Outfits")

        let resolution = WorldViewportActionCoordinator.resolveToolsMenuAction(
            item: .outfits,
            selectedPick: nil,
            canOpenEepEditor: false
        )
        XCTAssertEqual(resolution.action, .presentOutfitLookbookSheet)
    }

    // MARK: - Helpers

    private func makeFolder(name: String) -> InventoryFolderInfo {
        InventoryFolderInfo(
            id: UUID(),
            parentId: UUID(),
            name: name,
            typeDefault: -1,
            version: 1
        )
    }
}
