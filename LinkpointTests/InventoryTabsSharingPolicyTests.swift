// XCTest goldens for InventoryTabsSharingPolicy.swift (mirror
// cycle 473, Android PR #190 merge 1878bf86).
// UNVERIFIED-ON-APPLE: no Xcode/swift on the Linux VM.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class InventoryTabsSharingPolicyTests: XCTestCase {
    private let root = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    private let trash = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
    private let inbox = UUID(uuidString: "00000000-0000-0000-0000-000000000003")!
    private let cof = UUID(uuidString: "00000000-0000-0000-0000-000000000004")!
    private let userFolder = UUID(uuidString: "00000000-0000-0000-0000-000000000005")!

    private func folder(_ id: UUID, _ name: String, type: Int = -1) -> InventoryFolderInfo {
        InventoryFolderInfo(id: id, parentId: root, name: name,
                            typeDefault: type, version: 1)
    }

    private func item(_ name: String, parent: UUID, assetType: Int = 6,
                      owner: UInt32 = InventoryPermissions.permAll,
                      base: UInt32 = InventoryPermissions.permAll,
                      created: Int32 = 0) -> InventoryItemInfo {
        InventoryItemInfo(
            id: UUID(), parentId: parent, name: name, assetType: assetType,
            description: "", assetId: nil, baseMask: base, ownerMask: owner,
            creationDate: created
        )
    }

    private func snapshot(items: [UUID: [InventoryItemInfo]]) -> InventorySnapshot {
        InventorySnapshot(
            rootId: root,
            folders: [root: folder(root, "My Inventory", type: 8),
                      trash: folder(trash, "Trash", type: 14),
                      inbox: folder(inbox, "Received Items", type: 50),
                      cof: folder(cof, "Current Outfit", type: 46),
                      userFolder: folder(userFolder, "Stuff")],
            items: items,
            loaded: [root, trash, inbox, cof, userFolder]
        )
    }

    func testEffectiveAllowedMaskIsOwnerAndBaseNeverWidened() {
        let copyMod = InventoryPermissions.permCopy | InventoryPermissions.permModify
        let item = item("x", parent: userFolder, owner: copyMod,
                        base: copyMod | InventoryPermissions.permTransfer)
        XCTAssertEqual(item.effectiveAllowedMask(), copyMod)
        XCTAssertFalse(item.canOwnerTransfer)
    }

    func testSharingGuards() {
        let transferable = item("gift", parent: userFolder,
                                owner: InventoryPermissions.permTransfer)
        let noTransfer = item("keep", parent: userFolder,
                              owner: InventoryPermissions.permCopy)
        let trashed = item("junk", parent: trash)
        let link = item("link", parent: userFolder, assetType: 24)
        let state = snapshot(items: [userFolder: [transferable, noTransfer, link],
                                     trash: [trashed]])
        let gift = InventorySharingPolicy.capabilities(state: state, target: .item(transferable))
        XCTAssertTrue(gift.canShare)
        XCTAssertTrue(gift.requiresNoCopyTransferConfirm)
        XCTAssertTrue(gift.canViewProperties)
        XCTAssertFalse(InventorySharingPolicy.capabilities(
            state: state, target: .item(noTransfer)
        ).canShare)
        XCTAssertFalse(InventorySharingPolicy.capabilities(
            state: state, target: .item(trashed)
        ).canShare)
        XCTAssertFalse(InventorySharingPolicy.capabilities(
            state: state, target: .item(link)
        ).canShare)
        XCTAssertTrue(InventorySharingPolicy.capabilities(
            state: state, target: .folder(folder(userFolder, "Stuff"))
        ).canShare)
        XCTAssertFalse(InventorySharingPolicy.capabilities(
            state: state, target: .folder(folder(inbox, "Received Items", type: 50))
        ).canShare)
        XCTAssertFalse(InventorySharingPolicy.capabilities(
            state: state, target: .folder(folder(trash, "Trash", type: 14))
        ).canShare)
    }

    func testRecentWornInboxTabsAndFilters() {
        let old = item("Old Box", parent: userFolder, created: 10)
        let new = item("New Box", parent: userFolder,
                       owner: InventoryPermissions.permCopy, created: 20)
        let wornItem = item("Shirt", parent: cof, assetType: 5, created: 5)
        let received = item("Gift", parent: inbox, created: 30)
        let state = snapshot(items: [userFolder: [old, new], cof: [wornItem],
                                     inbox: [received]])
        let recent = InventoryTabsPolicy.resolveVisibleEntries(
            state: state, currentFolderId: root, query: "",
            filter: InventoryFilterState(tab: .recent)
        )
        XCTAssertEqual(recent.items.map(\.name),
                       ["Gift", "New Box", "Old Box", "Shirt"])
        let transferable = InventoryTabsPolicy.resolveVisibleEntries(
            state: state, currentFolderId: root, query: "",
            filter: InventoryFilterState(
                tab: .all, assetFilter: .objects,
                permissionFilters: [.transferable]
            )
        )
        XCTAssertEqual(transferable.items.map(\.name), ["Gift", "Old Box"])
        let worn = InventoryTabsPolicy.resolveVisibleEntries(
            state: state, currentFolderId: root, query: "",
            filter: InventoryFilterState(tab: .worn),
            wornItemIds: [wornItem.id, wornItem.id]
        )
        XCTAssertEqual(worn.items.map(\.name), ["Shirt"])
        let inboxTab = InventoryTabsPolicy.resolveVisibleEntries(
            state: state, currentFolderId: root, query: "",
            filter: InventoryFilterState(tab: .inbox)
        )
        XCTAssertEqual(inboxTab.items.map(\.name), ["Gift"])
        XCTAssertFalse(inboxTab.isGlobalSearch)
    }

    func testInboxSearchFilteringSubfoldersAndMissingFolderFallback() {
        let inboxSubfolder = UUID(uuidString: "00000000-0000-0000-0000-000000000006")!
        let otherInboxSubfolder = UUID(uuidString: "00000000-0000-0000-0000-000000000007")!
        let outfitBox = InventoryFolderInfo(
            id: inboxSubfolder, parentId: inbox, name: "Market Outfit Box",
            typeDefault: -1, version: 1
        )
        let chairFolder = InventoryFolderInfo(
            id: otherInboxSubfolder, parentId: inbox, name: "Chair Pack",
            typeDefault: -1, version: 1
        )
        let giftItem = item("Marketplace Dress", parent: inbox, assetType: 5, created: 40)
        let lampItem = item("Desk Lamp", parent: inbox, assetType: 6, created: 30)
        let state = InventorySnapshot(
            rootId: root,
            folders: [root: folder(root, "My Inventory", type: 8),
                      trash: folder(trash, "Trash", type: 14),
                      inbox: folder(inbox, "Received Items", type: 50),
                      inboxSubfolder: outfitBox,
                      otherInboxSubfolder: chairFolder,
                      userFolder: folder(userFolder, "Stuff")],
            items: [inbox: [lampItem, giftItem]],
            loaded: [root, trash, inbox, inboxSubfolder, otherInboxSubfolder, userFolder]
        )

        XCTAssertEqual(InventoryTabsPolicy.receivedItemsFolderId(state), inbox)

        let allInbox = InventoryTabsPolicy.resolveVisibleEntries(
            state: state, currentFolderId: root, query: "",
            filter: InventoryFilterState(tab: .inbox)
        )
        XCTAssertFalse(allInbox.isGlobalSearch)
        XCTAssertEqual(Set(allInbox.folders.map(\.name)), ["Market Outfit Box", "Chair Pack"])
        XCTAssertEqual(allInbox.items.map(\.name), ["Marketplace Dress", "Desk Lamp"])

        let searchedInbox = InventoryTabsPolicy.resolveVisibleEntries(
            state: state, currentFolderId: root, query: "market",
            filter: InventoryFilterState(tab: .inbox)
        )
        XCTAssertFalse(searchedInbox.isGlobalSearch)
        XCTAssertEqual(searchedInbox.folders.map(\.name), ["Market Outfit Box"])
        XCTAssertEqual(searchedInbox.items.map(\.name), ["Marketplace Dress"])

        let missingInboxSnapshot = InventorySnapshot(
            rootId: root,
            folders: [root: folder(root, "My Inventory", type: 8),
                      trash: folder(trash, "Trash", type: 14),
                      userFolder: folder(userFolder, "Stuff")],
            items: [userFolder: [lampItem]],
            loaded: [root, trash, userFolder]
        )
        XCTAssertNil(InventoryTabsPolicy.receivedItemsFolderId(missingInboxSnapshot))
        let missingEntries = InventoryTabsPolicy.resolveVisibleEntries(
            state: missingInboxSnapshot, currentFolderId: root, query: "",
            filter: InventoryFilterState(tab: .inbox)
        )
        XCTAssertFalse(missingEntries.isGlobalSearch)
        XCTAssertTrue(missingEntries.folders.isEmpty)
        XCTAssertTrue(missingEntries.items.isEmpty)
    }

    func testPropertiesUpdateClampsToAllowedMask() {
        var target = item("x", parent: userFolder,
                          owner: InventoryPermissions.permCopy
                              | InventoryPermissions.permModify,
                          base: InventoryPermissions.permAll)
        target.nextOwnerMask = InventoryPermissions.permMove
        let sanitized = InventoryPropertiesPolicy.sanitized(
            item: target,
            update: InventoryItemPropertiesUpdate(
                nextOwnerMask: InventoryPermissions.permCopy
                    | InventoryPermissions.permTransfer,
                groupMask: InventoryPermissions.permTransfer
            )
        )
        XCTAssertEqual(sanitized?.nextOwnerMask,
                       InventoryPermissions.permCopy | InventoryPermissions.permMove)
        XCTAssertEqual(sanitized?.groupMask, 0)
        XCTAssertNil(InventoryPropertiesPolicy.sanitized(
            item: target, update: InventoryItemPropertiesUpdate(saleType: 9)
        ))
        XCTAssertNil(InventoryPropertiesPolicy.sanitized(
            item: target, update: InventoryItemPropertiesUpdate(salePrice: -1)
        ))
    }

    func testCrawlerBoundsAndLifecycle() {
        let bounds = InventoryCrawlerPolicy.clampedBounds(
            batchSize: 99, maxConcurrentBatches: 99
        )
        XCTAssertEqual(bounds.batch, 8)
        XCTAssertEqual(bounds.concurrency, 2)
        XCTAssertEqual(InventoryCrawlerPolicy.clampedBounds(
            batchSize: 0, maxConcurrentBatches: 0
        ).batch, 1)
        XCTAssertTrue(InventoryCrawlerPolicy.shouldStart(
            isConnected: true, hasFetchDescendentsCapability: true,
            alreadyCrawling: false
        ))
        XCTAssertFalse(InventoryCrawlerPolicy.shouldStart(
            isConnected: true, hasFetchDescendentsCapability: true,
            alreadyCrawling: true
        ))
        XCTAssertFalse(InventoryCrawlerPolicy.stoppedProgress(
            InventoryCrawlProgress(isCrawling: true)
        ).isCrawling)
    }

    func testCreatorOwnershipAndLinkFilters() {
        let me = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
        let other = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!

        var myItem = item("My Sculpture", parent: userFolder, assetType: 6, created: 100)
        myItem.creatorId = me
        var otherItem = item("Friend Dress", parent: userFolder, assetType: 5, created: 90)
        otherItem.creatorId = other
        var itemLink = item("Shirt Link", parent: userFolder, assetType: 24, created: 80)
        itemLink.creatorId = me
        var folderLink = item("Outfit Folder Link", parent: userFolder, assetType: 25, created: 70)
        folderLink.creatorId = other

        let state = snapshot(items: [userFolder: [myItem, otherItem, itemLink, folderLink]])

        let byMe = InventoryTabsPolicy.resolveVisibleEntries(
            state: state,
            currentFolderId: root,
            query: "",
            filter: InventoryFilterState(tab: .all, creatorFilter: .createdByMe),
            selfId: me
        )
        XCTAssertEqual(Set(byMe.items.map(\.name)), ["My Sculpture", "Shirt Link"])

        let byOthers = InventoryTabsPolicy.resolveVisibleEntries(
            state: state,
            currentFolderId: root,
            query: "",
            filter: InventoryFilterState(tab: .all, creatorFilter: .createdByOthers),
            selfId: me
        )
        XCTAssertEqual(Set(byOthers.items.map(\.name)), ["Friend Dress", "Outfit Folder Link"])

        let hideLinks = InventoryTabsPolicy.resolveVisibleEntries(
            state: state,
            currentFolderId: root,
            query: "",
            filter: InventoryFilterState(tab: .all, linkFilter: .hide),
            selfId: me
        )
        XCTAssertEqual(Set(hideLinks.items.map(\.name)), ["My Sculpture", "Friend Dress"])

        let onlyLinks = InventoryTabsPolicy.resolveVisibleEntries(
            state: state,
            currentFolderId: root,
            query: "",
            filter: InventoryFilterState(tab: .all, linkFilter: .onlyLinks),
            selfId: me
        )
        XCTAssertEqual(Set(onlyLinks.items.map(\.name)), ["Shirt Link", "Outfit Folder Link"])

        // Without a logged-in selfId, creator ownership filters fail closed.
        let noSelf = InventoryTabsPolicy.resolveVisibleEntries(
            state: state,
            currentFolderId: root,
            query: "",
            filter: InventoryFilterState(tab: .all, creatorFilter: .createdByMe),
            selfId: nil
        )
        XCTAssertTrue(noSelf.items.isEmpty)
    }

    func testSearchScopeUuidCreatorNameAndDescription() {
        let itemId = UUID(uuidString: "aaaaaaaa-1111-2222-3333-444444444444")!
        let assetId = UUID(uuidString: "bbbbbbbb-1111-2222-3333-444444444444")!
        let creatorId = UUID(uuidString: "cccccccc-1111-2222-3333-444444444444")!
        let targetItem = InventoryItemInfo(
            id: itemId,
            parentId: userFolder,
            name: "Crystal Lantern",
            assetType: 6,
            description: "Warm garden light",
            assetId: assetId,
            creatorId: creatorId,
            ownerMask: InventoryPermissions.permModify | InventoryPermissions.permTransfer,
            creationDate: 200
        )
        let otherItem = item("Wooden Chair", parent: userFolder, assetType: 6, created: 150)
        let state = snapshot(items: [userFolder: [targetItem, otherItem]])

        // UUID scope matches item UUID, asset UUID, and creator UUID (exact or prefix).
        XCTAssertEqual(state.searchItems("aaaaaaaa-1111", scope: .uuid).map(\.id), [itemId])
        XCTAssertEqual(state.searchItems(assetId.uuidString, scope: .uuid).map(\.id), [itemId])
        XCTAssertEqual(state.searchItems(creatorId.uuidString, scope: .uuid).map(\.id), [itemId])
        XCTAssertTrue(state.searchItems("Crystal", scope: .uuid).isEmpty)

        // Creator scope matches creator UUID only.
        XCTAssertEqual(state.searchItems("cccccccc", scope: .creator).map(\.id), [itemId])
        XCTAssertTrue(state.searchItems("aaaaaaaa", scope: .creator).isEmpty)

        // Name vs Description scopes stay isolated.
        XCTAssertEqual(state.searchItems("Lantern", scope: .name).map(\.id), [itemId])
        XCTAssertTrue(state.searchItems("garden", scope: .name).isEmpty)
        XCTAssertEqual(state.searchItems("garden", scope: .description).map(\.id), [itemId])
        XCTAssertTrue(state.searchItems("Lantern", scope: .description).isEmpty)

        // All scope matches across name, description, and UUIDs.
        XCTAssertEqual(state.searchItems(assetId.uuidString, scope: .all).map(\.id), [itemId])
        XCTAssertEqual(state.searchItems("garden", scope: .all).map(\.id), [itemId])

        // Clearing filters restores normal folder view.
        let cleared = InventoryFilterState(
            tab: .all,
            permissionFilters: [.modifiable],
            creatorFilter: .createdByMe,
            linkFilter: .hide,
            searchScope: .uuid
        ).resettingItemFilters()
        XCTAssertFalse(cleared.hasActiveItemFilter)
        XCTAssertEqual(cleared.activeFilterCount, 0)
        let restored = InventoryTabsPolicy.resolveVisibleEntries(
            state: state,
            currentFolderId: userFolder,
            query: "",
            filter: cleared
        )
        XCTAssertFalse(restored.isGlobalSearch)
        XCTAssertEqual(restored.items.count, 2)
    }

    func testRecentAndReceivedComposePermissionCreatorAndLinkFilters() {
        let me = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
        let other = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!
        let now: Int64 = 10_000

        var recentModTrans = item(
            "Recent Gift",
            parent: inbox,
            assetType: 6,
            owner: InventoryPermissions.permModify | InventoryPermissions.permTransfer,
            created: 9_900
        )
        recentModTrans.creatorId = me

        var recentNoTrans = item(
            "Recent Copy Only",
            parent: inbox,
            assetType: 6,
            owner: InventoryPermissions.permCopy,
            created: 9_950
        )
        recentNoTrans.creatorId = other

        var recentLink = item(
            "Recent Link",
            parent: inbox,
            assetType: 24,
            owner: InventoryPermissions.permAll,
            created: 9_960
        )
        recentLink.creatorId = me

        let state = snapshot(items: [inbox: [recentModTrans, recentNoTrans, recentLink]])
        let filter = InventoryFilterState(
            tab: .inbox,
            permissionFilters: [.modifiable, .transferable],
            creatorFilter: .createdByMe,
            linkFilter: .hide
        )

        let recentFiltered = InventoryRecentGivePolicy.recentItems(
            state: state,
            window: .last24Hours,
            nowEpochSec: now,
            loginEpochSec: 9_000,
            filter: filter,
            selfId: me
        )
        XCTAssertEqual(recentFiltered.map(\.name), ["Recent Gift"])

        let receivedFiltered = InventoryTabsPolicy.resolveVisibleEntries(
            state: state,
            currentFolderId: inbox,
            query: "",
            filter: filter,
            selfId: me
        )
        XCTAssertEqual(receivedFiltered.items.map(\.name), ["Recent Gift"])
    }

    func testDualPanePolicyAndMoveToOtherPaneGuards() {
        // Compact iPhone stays single-pane regardless of width; wide iPad/macOS allows dual-pane.
        XCTAssertFalse(InventoryDualPanePolicy.supportsDualPane(availableWidth: 900, isCompactHorizontalSizeClass: true))
        XCTAssertFalse(InventoryDualPanePolicy.supportsDualPane(availableWidth: 500, isCompactHorizontalSizeClass: false))
        XCTAssertTrue(InventoryDualPanePolicy.supportsDualPane(availableWidth: 640, isCompactHorizontalSizeClass: false))
        XCTAssertTrue(InventoryDualPanePolicy.supportsDualPane(availableWidth: 1024, isCompactHorizontalSizeClass: false))

        let destFolderId = UUID(uuidString: "00000000-0000-0000-0000-000000000009")!
        let childFolderId = UUID(uuidString: "00000000-0000-0000-0000-000000000010")!
        let movableItem = item("Lamp", parent: userFolder)
        let state = InventorySnapshot(
            rootId: root,
            folders: [
                root: folder(root, "My Inventory", type: 8),
                trash: folder(trash, "Trash", type: 14),
                inbox: folder(inbox, "Received Items", type: 50),
                cof: folder(cof, "Current Outfit", type: 46),
                userFolder: folder(userFolder, "Stuff"),
                destFolderId: folder(destFolderId, "Outfits"),
                childFolderId: InventoryFolderInfo(
                    id: childFolderId,
                    parentId: userFolder,
                    name: "Nested",
                    typeDefault: -1,
                    version: 1
                ),
            ],
            items: [userFolder: [movableItem]],
            loaded: [root, trash, inbox, cof, userFolder, destFolderId, childFolderId]
        )

        // Valid move into another user folder.
        XCTAssertTrue(InventoryDualPanePolicy.canMoveToOtherPane(
            state: state,
            target: .item(movableItem),
            destinationFolderId: destFolderId
        ))
        // Reject moving into the item's current parent folder.
        XCTAssertFalse(InventoryDualPanePolicy.canMoveToOtherPane(
            state: state,
            target: .item(movableItem),
            destinationFolderId: userFolder
        ))
        // Reject Trash and COF as raw move destinations.
        XCTAssertFalse(InventoryDualPanePolicy.canMoveToOtherPane(
            state: state,
            target: .item(movableItem),
            destinationFolderId: trash
        ))
        XCTAssertFalse(InventoryDualPanePolicy.canMoveToOtherPane(
            state: state,
            target: .item(movableItem),
            destinationFolderId: cof
        ))
        // Reject moving a folder into its own descendant (cycle).
        XCTAssertFalse(InventoryDualPanePolicy.canMoveToOtherPane(
            state: state,
            target: .folder(state.folders[userFolder]!),
            destinationFolderId: childFolderId
        ))
    }
}

// Mirror cycle 984 / session 1852: navigation history.
final class InventoryNavigationHistoryTests: XCTestCase {
    private let root = UUID()
    private let folderA = UUID()
    private let folderB = UUID()
    private let gone = UUID()

    private func snapshot(
        movedB: Bool = false
    ) -> InventorySnapshot {
        InventorySnapshot(rootId: root, folders: [
            root: InventoryFolderInfo(
                id: root, parentId: nil, name: "Root",
                typeDefault: -1, version: 1),
            folderA: InventoryFolderInfo(
                id: folderA, parentId: root, name: "A",
                typeDefault: -1, version: 1),
            folderB: InventoryFolderInfo(
                id: folderB,
                parentId: movedB ? folderA : root, name: "B",
                typeDefault: -1, version: 1),
        ])
    }

    private func loc(
        _ tab: InventoryTab, _ path: [UUID] = []
    ) -> InventoryNavigationLocation {
        InventoryNavigationLocation(tab: tab, path: path)
    }

    func testRecordPushesFromAndClearsForward() {
        let s = InventoryNavigationHistoryState(
            forwardStack: [loc(.worn)])
            .recordTransition(from: loc(.all), to: loc(.all, [folderA]))
        XCTAssertEqual(s.backStack, [loc(.all)])
        XCTAssertTrue(s.forwardStack.isEmpty)
        XCTAssertTrue(s.canGoBack)
        XCTAssertFalse(s.canGoForward)
    }

    func testRecordSameLocationIsNoOp() {
        let s = InventoryNavigationHistoryState()
            .recordTransition(from: loc(.recent), to: loc(.recent))
        XCTAssertTrue(s.backStack.isEmpty)
    }

    func testRecordDoesNotDuplicateTopAndEvictsOldest() {
        var s = InventoryNavigationHistoryState(maxCapacity: 2)
        s = s.recordTransition(from: loc(.all), to: loc(.recent))
        s = s.recordTransition(from: loc(.all), to: loc(.worn))
        XCTAssertEqual(s.backStack, [loc(.all)])
        s = s.recordTransition(from: loc(.recent), to: loc(.worn))
        s = s.recordTransition(from: loc(.inbox), to: loc(.worn))
        XCTAssertEqual(s.backStack, [loc(.recent), loc(.inbox)])
    }

    func testStepBackSkipsStaleAndPushesCurrentForward() {
        let s = InventoryNavigationHistoryState(
            backStack: [loc(.all, [folderA]), loc(.all, [gone])])
        let r = s.stepBack(
            current: loc(.all, [folderB]), snapshot: snapshot())
        XCTAssertEqual(r.target, loc(.all, [folderA]))
        XCTAssertEqual(r.skippedStaleCount, 1)
        XCTAssertTrue(r.state.backStack.isEmpty)
        XCTAssertEqual(r.state.forwardStack, [loc(.all, [folderB])])
    }

    func testStepBackReconcilesMovedFolderPath() {
        let s = InventoryNavigationHistoryState(
            backStack: [loc(.all, [folderB])])
        let r = s.stepBack(
            current: loc(.recent), snapshot: snapshot(movedB: true))
        XCTAssertEqual(r.target, loc(.all, [folderA, folderB]))
    }

    func testStepForwardAndEmptyStacks() {
        let empty = InventoryNavigationHistoryState()
        XCTAssertNil(empty.stepBack(
            current: loc(.all), snapshot: snapshot()).target)
        let s = InventoryNavigationHistoryState(
            forwardStack: [loc(.worn, [folderA])])
        let r = s.stepForward(
            current: loc(.all), snapshot: snapshot())
        // Non-.all tabs resolve path-free.
        XCTAssertEqual(r.target, loc(.worn))
        XCTAssertEqual(r.state.backStack, [loc(.all)])
    }

    func testResolveRootAndMissingRoot() {
        XCTAssertEqual(
            InventoryNavigationHistoryState.resolve(
                loc(.all, [root]), snapshot()),
            loc(.all))
        XCTAssertNil(InventoryNavigationHistoryState.resolve(
            loc(.all, [folderA]), InventorySnapshot()))
    }

    func testPruneAndClear() {
        let s = InventoryNavigationHistoryState(
            backStack: [loc(.all, [gone]), loc(.recent),
                        loc(.recent, [folderA])],
            forwardStack: [loc(.all, [folderA])])
        let p = s.pruneMissing(snapshot())
        XCTAssertEqual(p.backStack, [loc(.recent)])
        XCTAssertEqual(p.forwardStack, [loc(.all, [folderA])])
        XCTAssertFalse(p.clear().canGoBack)
        XCTAssertFalse(p.clear().canGoForward)
    }

    func testSubViewKeys() {
        XCTAssertEqual(loc(.all).subViewKey, "all")
        XCTAssertEqual(loc(.recent).subViewKey, "recent")
        XCTAssertEqual(loc(.worn).subViewKey, "worn")
        XCTAssertEqual(loc(.inbox).subViewKey, "inbox")
    }

    func testInboxLocationKeepsSubfolderPath() {
        // Session 1852: Received mode navigates subfolders,
        // so .inbox resolves path-bearing like .all.
        XCTAssertEqual(
            InventoryNavigationHistoryState.resolve(
                loc(.inbox, [folderB]), snapshot(movedB: true)),
            loc(.inbox, [folderA, folderB]))
        XCTAssertEqual(
            InventoryNavigationHistoryState.resolve(
                loc(.inbox, [root]), snapshot()),
            loc(.inbox))
        XCTAssertNil(InventoryNavigationHistoryState.resolve(
            loc(.inbox, [gone]), snapshot()))
    }
}
