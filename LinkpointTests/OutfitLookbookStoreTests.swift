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

        let pinnedAndSearched = store.sortedEntries(
            folders: [zeta, alpha, beta],
            filter: .pinned,
            query: "  formal "
        )
        XCTAssertEqual(pinnedAndSearched.map(\.folder.name), ["Beta Formal"])

        let pinnedNonMatching = store.sortedEntries(
            folders: [zeta, alpha, beta],
            filter: .pinned,
            query: "casual"
        )
        XCTAssertTrue(pinnedNonMatching.isEmpty)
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

    // MARK: - Bounded Store (Android 5726655a)

    @MainActor
    func testPerAccountFileCapEvictsOldestUnpinnedThumbnailFirst() throws {
        let store = OutfitLookbookStore(
            defaults: defaults,
            rootDirectory: tempRoot,
            maxTotalBytes: 512,
            maxFilesPerAccount: 2
        )
        store.bindAccount(gridKey: "agni", name: "Cap Tester")
        let pinnedOld = UUID()
        let unpinnedOld = UUID()
        let unpinnedNew = UUID()
        let payload = Data(repeating: 0x2A, count: 128)

        store.setPinned(pinnedOld, pinned: true)
        XCTAssertTrue(store.saveThumbnailData(payload, for: pinnedOld, format: .jpeg))
        try setThumbnailModified(store, gridKey: "agni", name: "Cap Tester",
                                 folderId: pinnedOld, secondsSince1970: 1_000)
        XCTAssertTrue(store.saveThumbnailData(payload, for: unpinnedOld, format: .jpeg))
        try setThumbnailModified(store, gridKey: "agni", name: "Cap Tester",
                                 folderId: unpinnedOld, secondsSince1970: 2_000)

        // Third thumbnail exceeds the per-account cap of 2; the oldest
        // unpinned thumbnail is evicted while the pinned favorite survives.
        XCTAssertTrue(store.saveThumbnailData(payload, for: unpinnedNew, format: .jpeg))
        XCTAssertTrue(store.hasThumbnail(for: pinnedOld))
        XCTAssertFalse(store.hasThumbnail(for: unpinnedOld))
        XCTAssertTrue(store.hasThumbnail(for: unpinnedNew))
        XCTAssertEqual(store.totalBytesOnDisk(), 256)
    }

    @MainActor
    func testUpdateLimitsAndReclaimBytesPreservePinnedFavoritesLongest() throws {
        let store = OutfitLookbookStore(
            defaults: defaults,
            rootDirectory: tempRoot,
            maxTotalBytes: 4_096,
            maxFilesPerAccount: 16
        )
        let pinnedA = UUID()
        let unpinnedA = UUID()
        let unpinnedB = UUID()
        let payload = Data(repeating: 0x11, count: 300)

        store.bindAccount(gridKey: "agni", name: "Reclaim Alice")
        store.setPinned(pinnedA, pinned: true)
        XCTAssertTrue(store.saveThumbnailData(payload, for: pinnedA, format: .jpeg))
        try setThumbnailModified(store, gridKey: "agni", name: "Reclaim Alice",
                                 folderId: pinnedA, secondsSince1970: 1_000)
        XCTAssertTrue(store.saveThumbnailData(payload, for: unpinnedA, format: .jpeg))
        try setThumbnailModified(store, gridKey: "agni", name: "Reclaim Alice",
                                 folderId: unpinnedA, secondsSince1970: 2_000)
        store.bindAccount(gridKey: "agni", name: "Reclaim Bob")
        XCTAssertTrue(store.saveThumbnailData(payload, for: unpinnedB, format: .jpeg))
        try setThumbnailModified(store, gridKey: "agni", name: "Reclaim Bob",
                                 folderId: unpinnedB, secondsSince1970: 3_000)
        XCTAssertEqual(store.totalBytesOnDisk(), 900)

        // Reclaiming 300 bytes deletes the oldest unpinned thumbnail and
        // preserves the pinned favorite and the newer unpinned one.
        let reclaimed = store.reclaimBytes(300)
        XCTAssertEqual(reclaimed.filesRemoved, 1)
        XCTAssertEqual(reclaimed.bytesFreed, 300)
        store.bindAccount(gridKey: "agni", name: "Reclaim Alice")
        XCTAssertTrue(store.hasThumbnail(for: pinnedA))
        XCTAssertFalse(store.hasThumbnail(for: unpinnedA))
        store.bindAccount(gridKey: "agni", name: "Reclaim Bob")
        XCTAssertTrue(store.hasThumbnail(for: unpinnedB))

        // Tightening the global ceiling to 350 bytes evicts Bob's
        // unpinned thumbnail and keeps Alice's pinned favorite.
        store.updateLimits(maxTotalBytes: 350, maxFilesPerAccount: 4)
        XCTAssertEqual(store.totalBytesOnDisk(), 300)
        XCTAssertFalse(store.hasThumbnail(for: unpinnedB))
        store.bindAccount(gridKey: "agni", name: "Reclaim Alice")
        XCTAssertTrue(store.hasThumbnail(for: pinnedA))

        // Non-positive reclaim is a no-op.
        XCTAssertEqual(store.reclaimBytes(0), OutfitLookbookReclaimResult())
    }

    @MainActor
    private func setThumbnailModified(
        _ store: OutfitLookbookStore,
        gridKey: String,
        name: String,
        folderId: UUID,
        secondsSince1970: TimeInterval
    ) throws {
        let scope = OutfitLookbookStore.accountScope(gridKey: gridKey, name: name)
        let url = tempRoot
            .appendingPathComponent("linkpoint", isDirectory: true)
            .appendingPathComponent(OutfitLookbookStore.storageCategory, isDirectory: true)
            .appendingPathComponent(scope, isDirectory: true)
            .appendingPathComponent(OutfitLookbookStore.thumbnailFileName(folderId: folderId))
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSince1970: secondsSince1970)],
            ofItemAtPath: url.path
        )
    }

    // MARK: - Active Outfit Dirty State Detection

    @MainActor
    func testActiveOutfitDirtyReturnsFalseWhenUnloadedOrNoActiveOutfit() {
        let rootId = UUID()
        let cofId = UUID()
        let myOutfitsId = UUID()
        let activeId = UUID()
        let shirtId = UUID()

        let baseFolders: [UUID: InventoryFolderInfo] = [
            rootId: InventoryFolderInfo(id: rootId, parentId: nil, name: "My Inventory", typeDefault: 8, version: 1),
            cofId: InventoryFolderInfo(id: cofId, parentId: rootId, name: "Current Outfit", typeDefault: 46, version: 1),
            myOutfitsId: InventoryFolderInfo(id: myOutfitsId, parentId: rootId, name: "My Outfits", typeDefault: 48, version: 1),
            activeId: InventoryFolderInfo(id: activeId, parentId: myOutfitsId, name: "Casual", typeDefault: -1, version: 1),
        ]

        // 1. No AT_LINK_FOLDER in COF -> not dirty.
        let noActiveSnap = InventorySnapshot(
            rootId: rootId,
            folders: baseFolders,
            items: [
                cofId: [
                    InventoryItemInfo(id: UUID(), parentId: cofId, name: "Shirt Link", assetType: 24, description: "", assetId: shirtId, invType: 18, flags: 4),
                ],
            ],
            loaded: [rootId, cofId, myOutfitsId, activeId]
        )
        XCTAssertFalse(OutfitLookbookStore.isActiveOutfitDirty(in: noActiveSnap))

        // 2. Active outfit folder not loaded yet -> never show a false dirty badge.
        let cofWithActiveLink: [InventoryItemInfo] = [
            InventoryItemInfo(id: UUID(), parentId: cofId, name: "Casual", assetType: 25, description: "", assetId: activeId, invType: 8),
            InventoryItemInfo(id: UUID(), parentId: cofId, name: "Shirt Link", assetType: 24, description: "", assetId: shirtId, invType: 18, flags: 4),
        ]
        let unloadedActiveSnap = InventorySnapshot(
            rootId: rootId,
            folders: baseFolders,
            items: [cofId: cofWithActiveLink],
            loaded: [rootId, cofId, myOutfitsId]
        )
        XCTAssertFalse(OutfitLookbookStore.isActiveOutfitDirty(in: unloadedActiveSnap))

        // 3. COF not loaded yet -> not dirty.
        let unloadedCofSnap = InventorySnapshot(
            rootId: rootId,
            folders: baseFolders,
            items: [cofId: cofWithActiveLink, activeId: []],
            loaded: [rootId, myOutfitsId, activeId]
        )
        XCTAssertFalse(OutfitLookbookStore.isActiveOutfitDirty(in: unloadedCofSnap))
    }

    @MainActor
    func testActiveOutfitDirtyDetectsChangesAndClearsWhenSynced() {
        let rootId = UUID()
        let cofId = UUID()
        let myOutfitsId = UUID()
        let activeId = UUID()
        let otherId = UUID()
        let shirtId = UUID()
        let jacketId = UUID()

        let activeFolder = InventoryFolderInfo(id: activeId, parentId: myOutfitsId, name: "Casual", typeDefault: -1, version: 1)
        let otherFolder = InventoryFolderInfo(id: otherId, parentId: myOutfitsId, name: "Formal", typeDefault: -1, version: 1)
        let folders: [UUID: InventoryFolderInfo] = [
            rootId: InventoryFolderInfo(id: rootId, parentId: nil, name: "My Inventory", typeDefault: 8, version: 1),
            cofId: InventoryFolderInfo(id: cofId, parentId: rootId, name: "Current Outfit", typeDefault: 46, version: 1),
            myOutfitsId: InventoryFolderInfo(id: myOutfitsId, parentId: rootId, name: "My Outfits", typeDefault: 48, version: 1),
            activeId: activeFolder,
            otherId: otherFolder,
        ]

        // Matching deduplicated target IDs (with AT_LINK_FOLDER ignored and duplicate link deduped) -> clean.
        let cleanSnap = InventorySnapshot(
            rootId: rootId,
            folders: folders,
            items: [
                cofId: [
                    InventoryItemInfo(id: UUID(), parentId: cofId, name: "Casual", assetType: 25, description: "", assetId: activeId, invType: 8),
                    InventoryItemInfo(id: UUID(), parentId: cofId, name: "Shirt Link 1", assetType: 24, description: "", assetId: shirtId, invType: 18, flags: 4),
                    InventoryItemInfo(id: UUID(), parentId: cofId, name: "Shirt Link 2", assetType: 24, description: "", assetId: shirtId, invType: 18, flags: 4),
                ],
                activeId: [
                    InventoryItemInfo(id: UUID(), parentId: activeId, name: "Shirt Link", assetType: 24, description: "", assetId: shirtId, invType: 18, flags: 4),
                ],
            ],
            loaded: [rootId, cofId, myOutfitsId, activeId]
        )
        XCTAssertFalse(OutfitLookbookStore.isActiveOutfitDirty(in: cleanSnap))

        // Extra jacket worn in COF -> dirty.
        let dirtySnap = InventorySnapshot(
            rootId: rootId,
            folders: folders,
            items: [
                cofId: [
                    InventoryItemInfo(id: UUID(), parentId: cofId, name: "Casual", assetType: 25, description: "", assetId: activeId, invType: 8),
                    InventoryItemInfo(id: UUID(), parentId: cofId, name: "Shirt Link", assetType: 24, description: "", assetId: shirtId, invType: 18, flags: 4),
                    InventoryItemInfo(id: UUID(), parentId: cofId, name: "Jacket Link", assetType: 24, description: "", assetId: jacketId, invType: 18, flags: 8),
                ],
                activeId: [
                    InventoryItemInfo(id: UUID(), parentId: activeId, name: "Shirt Link", assetType: 24, description: "", assetId: shirtId, invType: 18, flags: 4),
                ],
            ],
            loaded: [rootId, cofId, myOutfitsId, activeId]
        )
        XCTAssertTrue(OutfitLookbookStore.isActiveOutfitDirty(in: dirtySnap))

        // sortedEntries marks only the active entry as having unsaved changes.
        let store = OutfitLookbookStore(defaults: defaults, rootDirectory: tempRoot)
        let entries = store.sortedEntries(
            folders: [activeFolder, otherFolder],
            activeFolderId: activeId,
            isActiveDirty: OutfitLookbookStore.isActiveOutfitDirty(in: dirtySnap)
        )
        let activeEntry = entries.first { $0.id == activeId }
        let otherEntry = entries.first { $0.id == otherId }
        XCTAssertEqual(activeEntry?.hasUnsavedChanges, true)
        XCTAssertEqual(otherEntry?.hasUnsavedChanges, false)
    }

    // MARK: - Nil Folder Identity (Session 1977)

    func testNilFolderIdIsNoOutfitFolder() {
        let nilId = UUID(
            uuidString: "00000000-0000-0000-0000-000000000000"
        )!
        let partialZero = UUID(
            uuidString: "00000000-0000-0000-0000-000000000001"
        )!
        XCTAssertTrue(OutfitLookbookStore.isNilFolderId(nilId))
        XCTAssertFalse(OutfitLookbookStore.isNilFolderId(partialZero))
        XCTAssertNil(OutfitLookbookStore.validFolderId(nilId))
        XCTAssertEqual(
            OutfitLookbookStore.validFolderId(partialZero),
            partialZero
        )
        // Nil-stem files never list as outfit folders.
        XCTAssertNil(
            OutfitLookbookStore.folderId(
                fromThumbnailFileName: "\(nilId.uuidString.lowercased()).jpg"
            )
        )
        XCTAssertNil(
            OutfitLookbookStore.folderId(
                fromSidecarFileName: "\(nilId.uuidString.lowercased()).asset_id"
            )
        )
        XCTAssertEqual(
            OutfitLookbookStore.folderId(
                fromThumbnailFileName:
                    "\(partialZero.uuidString.lowercased()).jpg"
            ),
            partialZero
        )
        // The nil folder cannot be pinned or saved.
        let store = OutfitLookbookStore(
            defaults: defaults,
            rootDirectory: tempRoot
        )
        store.bindAccount(gridKey: "agni", name: "Alice Resident")
        XCTAssertFalse(store.togglePin(nilId))
        store.setPinned(nilId, pinned: true)
        XCTAssertFalse(store.isPinned(nilId))
        XCTAssertFalse(
            store.saveThumbnailData(Data([0xFF]), for: nilId)
        )
        XCTAssertFalse(store.hasThumbnail(for: nilId))
        // A persisted legacy nil pin is dropped on load.
        let key = OutfitLookbookStore.pinnedDefaultsKey(
            gridKey: "agni",
            name: "Alice Resident"
        )
        defaults.set(
            [nilId.uuidString.lowercased(),
             partialZero.uuidString.lowercased()],
            forKey: key
        )
        let reloaded = OutfitLookbookStore(
            defaults: defaults,
            rootDirectory: tempRoot
        )
        reloaded.bindAccount(gridKey: "agni", name: "Alice Resident")
        XCTAssertFalse(reloaded.isPinned(nilId))
        XCTAssertTrue(reloaded.isPinned(partialZero))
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
