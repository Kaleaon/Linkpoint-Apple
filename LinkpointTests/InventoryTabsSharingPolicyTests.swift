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
}
