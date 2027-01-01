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
        XCTAssertNil(InventoryPropertiesPolicy.sanitized(
            item: target, update: InventoryItemPropertiesUpdate(name: "   ")
        ))
        let trimmed = InventoryPropertiesPolicy.sanitized(
            item: target, update: InventoryItemPropertiesUpdate(name: "  Renamed  ")
        )
        XCTAssertEqual(trimmed?.name, "Renamed")
    }

    func testPropertiesObjectSlamPermFlagsAndEditabilityGuards() {
        var objectItem = item("Chair", assetType: InventoryActionLogic.assetObject, parent: userFolder,
                              owner: InventoryPermissions.permAll, base: InventoryPermissions.permAll)
        objectItem.flags = 0x0000_0001
        objectItem.nextOwnerMask = InventoryPermissions.permAll

        let permEdit = InventoryItemPropertiesUpdate(
            nextOwnerMask: InventoryPermissions.permCopy | InventoryPermissions.permTransfer
        )
        XCTAssertEqual(
            InventoryPropertiesPolicy.effectiveFlags(for: objectItem, update: permEdit),
            0x0000_0001 | InventoryPropertiesPolicy.objectSlamPermFlag
        )

        let nameOnlyEdit = InventoryItemPropertiesUpdate(name: "New Chair", description: "Wood")
        XCTAssertNil(InventoryPropertiesPolicy.effectiveFlags(for: objectItem, update: nameOnlyEdit))

        let textureItem = item("Wood", assetType: 0, parent: userFolder,
                               owner: InventoryPermissions.permAll, base: InventoryPermissions.permAll)
        XCTAssertNil(InventoryPropertiesPolicy.effectiveFlags(for: textureItem, update: permEdit))

        XCTAssertTrue(InventoryPropertiesPolicy.isEditable(hasActiveSession: true, item: objectItem))
        XCTAssertFalse(InventoryPropertiesPolicy.isEditable(hasActiveSession: false, item: objectItem))

        let noModItem = item("Locked", assetType: 6, parent: userFolder,
                             owner: InventoryPermissions.permCopy, base: InventoryPermissions.permAll)
        XCTAssertFalse(InventoryPropertiesPolicy.isEditable(hasActiveSession: true, item: noModItem))

        let linkItem = item("Link", assetType: 24, parent: userFolder,
                            owner: InventoryPermissions.permAll, base: InventoryPermissions.permAll)
        XCTAssertFalse(InventoryPropertiesPolicy.isEditable(hasActiveSession: true, item: linkItem))

        XCTAssertTrue(InventoryPropertiesPolicy.canEditPermissionsAndSale(
            hasActiveSession: true, hasAisV3: true, item: objectItem
        ))
        XCTAssertFalse(InventoryPropertiesPolicy.canEditPermissionsAndSale(
            hasActiveSession: true, hasAisV3: false, item: objectItem
        ))
        XCTAssertTrue(InventoryPropertiesPolicy.canEditNameAndDescription(
            hasActiveSession: true, hasAisV3: false, hasBaseUpdateFallback: true, item: objectItem
        ))
        XCTAssertFalse(InventoryPropertiesPolicy.canEditNameAndDescription(
            hasActiveSession: true, hasAisV3: false, hasBaseUpdateFallback: false, item: objectItem
        ))
    }

    func testLlsdXmlCodecEncodesInventoryItemPropertiesPatch() {
        var objectItem = item("Lamp & Shade", assetType: InventoryActionLogic.assetObject, parent: userFolder,
                              owner: InventoryPermissions.permAll, base: InventoryPermissions.permAll)
        objectItem.nextOwnerMask = InventoryPermissions.permAll
        objectItem.groupMask = 0
        objectItem.everyoneMask = 0

        let emptyPatch = LlsdXmlCodec.encodeInventoryItemPropertiesPatch(
            item: objectItem,
            update: InventoryItemPropertiesUpdate()
        )
        XCTAssertNil(emptyPatch)

        let groupUuid = UUID()
        let update = InventoryItemPropertiesUpdate(
            name: "Desk <Lamp> & Shade",
            description: "Warm \"LED\" light",
            nextOwnerMask: InventoryPermissions.permCopy,
            groupMask: InventoryPermissions.permCopy,
            everyoneMask: 0,
            saleType: 2,
            salePrice: 150,
            groupId: groupUuid,
            groupOwned: false
        )
        let data = LlsdXmlCodec.encodeInventoryItemPropertiesPatch(
            item: objectItem,
            update: update
        )
        XCTAssertNotNil(data)
        let xml = String(decoding: data ?? Data(), as: UTF8.self)
        XCTAssertTrue(xml.contains("<key>name</key><string>Desk &lt;Lamp&gt; &amp; Shade</string>"))
        XCTAssertTrue(xml.contains("<key>desc</key><string>Warm &quot;LED&quot; light</string>"))
        XCTAssertTrue(xml.contains("<key>flags</key><integer>\(InventoryPropertiesPolicy.objectSlamPermFlag)</integer>"))
        XCTAssertTrue(xml.contains("<key>permissions</key><map>"))
        XCTAssertTrue(xml.contains("<key>next_owner_mask</key><integer>\(Int32(bitPattern: InventoryPermissions.permCopy))</integer>"))
        XCTAssertTrue(xml.contains("<key>group_mask</key><integer>\(Int32(bitPattern: InventoryPermissions.permCopy))</integer>"))
        XCTAssertTrue(xml.contains("<key>everyone_mask</key><integer>0</integer>"))
        XCTAssertTrue(xml.contains("<key>group_id</key><uuid>\(groupUuid.uuidString.lowercased())</uuid>"))
        XCTAssertTrue(xml.contains("<key>is_owner_group</key><boolean>false</boolean>"))
        XCTAssertTrue(xml.contains("<key>sale_info</key><map>"))
        XCTAssertTrue(xml.contains("<key>sale_type</key><integer>2</integer>"))
        XCTAssertTrue(xml.contains("<key>sale_price</key><integer>150</integer>"))
    }

    func testActionSheetVisibilityPropertiesRowGatingAndSnapshotUpdate() {
        let obj = item("Box", assetType: InventoryActionLogic.assetObject, parent: userFolder,
                       owner: InventoryPermissions.permAll, base: InventoryPermissions.permAll)
        let link = item("Box Link", assetType: 24, parent: userFolder,
                        owner: InventoryPermissions.permCopy, base: InventoryPermissions.permAll)
        let snap = snapshot(items: [userFolder: [obj, link]])
        let folder = snap.folders[userFolder]!

        let folderCaps = InventoryActionLogic.capabilitiesFor(state: snap, target: .folder(folder))
        let folderVis = InventoryActionSheetVisibility.evaluate(
            target: .folder(folder),
            capabilities: folderCaps,
            showsWearableAttachRow: false,
            supportsPurgeInventoryFolder: false,
            supportsNotecardEditing: false,
            supportsBoxUnpacking: false,
            state: snap
        )
        XCTAssertFalse(folderVis.showsProperties)

        let itemCaps = InventoryActionLogic.capabilitiesFor(state: snap, target: .item(obj))
        let itemVis = InventoryActionSheetVisibility.evaluate(
            target: .item(obj),
            capabilities: itemCaps,
            showsWearableAttachRow: false,
            supportsPurgeInventoryFolder: false,
            supportsNotecardEditing: false,
            supportsBoxUnpacking: false,
            state: snap
        )
        XCTAssertTrue(itemVis.showsProperties)

        let linkCaps = InventoryActionLogic.capabilitiesFor(state: snap, target: .item(link))
        let linkVis = InventoryActionSheetVisibility.evaluate(
            target: .item(link),
            capabilities: linkCaps,
            showsWearableAttachRow: false,
            supportsPurgeInventoryFolder: false,
            supportsNotecardEditing: false,
            supportsBoxUnpacking: false,
            state: snap
        )
        XCTAssertTrue(linkVis.showsProperties)

        let update = InventoryItemPropertiesUpdate(
            name: "Renamed Box",
            description: "Updated desc",
            nextOwnerMask: InventoryPermissions.permCopy,
            saleType: 2,
            salePrice: 50
        )
        let flags = InventoryPropertiesPolicy.effectiveFlags(for: obj, update: update)
        let result = snap.applyingItemPropertiesUpdate(itemId: obj.id, update: update, flags: flags)
        XCTAssertTrue(result.changed)
        let updated = result.snapshot.findItem(id: obj.id)
        XCTAssertEqual(updated?.name, "Renamed Box")
        XCTAssertEqual(updated?.description, "Updated desc")
        XCTAssertEqual(updated?.nextOwnerMask, InventoryPermissions.permCopy)
        XCTAssertEqual(updated?.saleType, 2)
        XCTAssertEqual(updated?.salePrice, 50)
        XCTAssertEqual(updated?.flags, InventoryPropertiesPolicy.objectSlamPermFlag)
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

// Mirror cycle 985: bounded mutation undo/redo state +
// plan (Android 4f898232 InventoryUndoCoordinator).
final class InventoryUndoStateTests: XCTestCase {
    private let root = UUID(
        uuidString: "00000000-0000-0000-0000-000000000101")!
    private let trash = UUID(
        uuidString: "00000000-0000-0000-0000-000000000102")!
    private let folderA = UUID(
        uuidString: "00000000-0000-0000-0000-000000000103")!
    private let folderB = UUID(
        uuidString: "00000000-0000-0000-0000-000000000104")!
    private let itemId = UUID(
        uuidString: "00000000-0000-0000-0000-000000000105")!
    private let gone = UUID(
        uuidString: "00000000-0000-0000-0000-000000000106")!

    private func folder(_ id: UUID, parent: UUID?,
                        _ name: String, type: Int = -1)
        -> InventoryFolderInfo {
        InventoryFolderInfo(id: id, parentId: parent, name: name,
                            typeDefault: type, version: 1)
    }

    private func snapshot() -> InventorySnapshot {
        let item = InventoryItemInfo(
            id: itemId, parentId: folderA, name: "Thing",
            assetType: 6, description: "", assetId: nil,
            baseMask: InventoryPermissions.permAll,
            ownerMask: InventoryPermissions.permAll,
            creationDate: 0)
        return InventorySnapshot(
            rootId: root,
            folders: [
                root: folder(root, parent: nil, "My Inventory",
                             type: 8),
                trash: folder(trash, parent: root, "Trash",
                              type: 14),
                folderA: folder(folderA, parent: root, "A"),
                folderB: folder(folderB, parent: root, "B"),
            ],
            items: [folderA: [item]])
    }

    func testRecordCapacityRedoClearAndEmptyRejected() {
        var state = InventoryUndoState(maxCapacity: 2)
        let rename = InventoryUndoCommand.rename(
            targetId: itemId, isFolder: false,
            previousName: "Old", newName: "New")
        state = state.record(rename)
        XCTAssertTrue(state.canUndo)
        XCTAssertEqual(state.peekUndo, rename)
        // Same-name rename and empty batches never record.
        XCTAssertEqual(state.record(.rename(
            targetId: itemId, isFolder: false,
            previousName: "New", newName: "New")), state)
        XCTAssertEqual(state.record(.trash(entries: [])), state)
        let move = InventoryUndoCommand.move(
            entries: [.init(id: itemId, isFolder: false,
                            name: "Thing",
                            previousParentId: folderA)],
            destinationFolderId: folderB, destinationName: "B")
        let trashed = InventoryUndoCommand.trash(entries: [
            .init(id: itemId, isFolder: false, name: "Thing",
                  previousParentId: folderA)])
        state = state.record(move).record(trashed)
        XCTAssertEqual(state.undoStack, [move, trashed])
        XCTAssertFalse(state.canRedo)
    }

    func testRenamePlanUndoRedoAndStale() {
        let snap = snapshot()
        let state = InventoryUndoState().record(.rename(
            targetId: itemId, isFolder: false,
            previousName: "Old", newName: "New"))
        let undo = state.planUndo(snap)
        XCTAssertEqual(undo?.actions,
                       [.renameItem(id: itemId, name: "Old")])
        XCTAssertEqual(undo?.plannedCount, 1)
        let applied = state.resolving(undo!, .applied)
        XCTAssertFalse(applied.canUndo)
        XCTAssertTrue(applied.canRedo)
        XCTAssertEqual(applied.planRedo(snap)?.actions,
                       [.renameItem(id: itemId, name: "New")])
        let staleState = InventoryUndoState().record(.rename(
            targetId: gone, isFolder: true,
            previousName: "Old", newName: "New"))
        let stale = staleState.planUndo(snap)
        XCTAssertEqual(stale?.isStale, true)
        XCTAssertEqual(stale?.skippedMissingCount, 1)
        XCTAssertFalse(
            staleState.resolving(stale!, .stale).canUndo)
        XCTAssertEqual(state.resolving(undo!, .failed), state)
        XCTAssertNil(InventoryUndoState().planUndo(snap))
    }

    func testMovePlanGroupingCycleAndMissingDestination() {
        let snap = snapshot()
        // Undo a 2-entry move: same previous parent groups
        // into one bulk action.
        let bulk = InventoryUndoCommand.move(
            entries: [
                .init(id: itemId, isFolder: false, name: "Thing",
                      previousParentId: folderA),
                .init(id: folderB, isFolder: true, name: "B",
                      previousParentId: folderA),
            ],
            destinationFolderId: root, destinationName: "Root")
        let plan = InventoryUndoState.plan(
            bulk, isRedo: false, snap)
        XCTAssertEqual(plan.actions, [.moveBulk(
            folderIds: [folderB], itemIds: [itemId],
            destinationFolderId: folderA)])
        XCTAssertEqual(plan.plannedCount, 2)
        // Moving a folder into itself is never planned.
        let cycle = InventoryUndoCommand.move(
            entries: [.init(id: folderA, isFolder: true,
                            name: "A", previousParentId: root)],
            destinationFolderId: folderA, destinationName: "A")
        XCTAssertTrue(InventoryUndoState.plan(
            cycle, isRedo: true, snap).isStale)
        // Redo into a missing destination is stale.
        let missing = InventoryUndoCommand.move(
            entries: [.init(id: itemId, isFolder: false,
                            name: "Thing",
                            previousParentId: folderA)],
            destinationFolderId: gone, destinationName: "Gone")
        XCTAssertTrue(InventoryUndoState.plan(
            missing, isRedo: true, snap).isStale)
    }

    func testTrashUndoDirectVsFallbackAndRedo() {
        let snap = snapshot()
        // Previous parent alive outside trash: move back.
        let direct = InventoryUndoCommand.trash(entries: [
            .init(id: itemId, isFolder: false, name: "Thing",
                  previousParentId: folderA)])
        XCTAssertEqual(InventoryUndoState.plan(
            direct, isRedo: false, snap).actions,
            [.moveItem(id: itemId,
                       destinationFolderId: folderA)])
        // Previous parent gone: restore-from-trash fallback.
        let fallback = InventoryUndoCommand.trash(entries: [
            .init(id: itemId, isFolder: false, name: "Thing",
                  previousParentId: gone)])
        XCTAssertEqual(InventoryUndoState.plan(
            fallback, isRedo: false, snap).actions,
            [.restoreItemFromTrash(id: itemId)])
        // Previous parent inside trash also falls back.
        let inTrash = InventoryUndoCommand.trash(entries: [
            .init(id: itemId, isFolder: false, name: "Thing",
                  previousParentId: trash)])
        XCTAssertEqual(InventoryUndoState.plan(
            inTrash, isRedo: false, snap).actions,
            [.restoreItemFromTrash(id: itemId)])
        XCTAssertEqual(InventoryUndoState.plan(
            direct, isRedo: true, snap).actions,
            [.trashItem(id: itemId)])
    }

    func testPruneStaleAndClear() {
        let live = InventoryUndoCommand.rename(
            targetId: itemId, isFolder: false,
            previousName: "Old", newName: "New")
        let dead = InventoryUndoCommand.trash(entries: [
            .init(id: gone, isFolder: false, name: "Gone",
                  previousParentId: folderA)])
        let state = InventoryUndoState(
            undoStack: [dead, live], redoStack: [dead])
        let pruned = state.pruneStale(snapshot())
        XCTAssertEqual(pruned.undoStack, [live])
        XCTAssertEqual(pruned.redoStack, [])
        XCTAssertFalse(pruned.clear().canUndo)
        XCTAssertFalse(pruned.clear().canRedo)
    }

    // Session 1853: single-target command factories.
    func testCommandFactories() {
        let item = InventoryItemInfo(
            id: itemId, parentId: folderA, name: "Thing",
            assetType: 6, description: "", assetId: nil)
        let folderTarget = InventoryTarget.folder(
            folder(folderA, parent: root, "A"))
        let itemTarget = InventoryTarget.item(item)
        let rootTarget = InventoryTarget.folder(
            folder(root, parent: nil, "Inventory"))

        XCTAssertEqual(
            InventoryUndoCommand.renameCommand(
                target: itemTarget, newName: "Renamed"),
            .rename(targetId: itemId, isFolder: false,
                    previousName: "Thing", newName: "Renamed"))
        XCTAssertEqual(
            InventoryUndoCommand.moveCommand(
                target: folderTarget,
                destinationFolderId: folderB,
                destinationName: "B"),
            .move(entries: [.init(
                id: folderA, isFolder: true, name: "A",
                previousParentId: root)],
                destinationFolderId: folderB,
                destinationName: "B"))
        // Already in the destination: nothing to record.
        XCTAssertNil(InventoryUndoCommand.moveCommand(
            target: itemTarget, destinationFolderId: folderA,
            destinationName: "A"))
        XCTAssertEqual(
            InventoryUndoCommand.trashCommand(target: itemTarget),
            .trash(entries: [.init(
                id: itemId, isFolder: false, name: "Thing",
                previousParentId: folderA)]))
        // A root folder has no parent to return to.
        XCTAssertNil(InventoryUndoCommand.moveCommand(
            target: rootTarget, destinationFolderId: folderB,
            destinationName: "B"))
        XCTAssertNil(InventoryUndoCommand.trashCommand(
            target: rootTarget))
        XCTAssertTrue(itemTarget.isFolderTarget == false)
        XCTAssertTrue(folderTarget.isFolderTarget)
        XCTAssertEqual(itemTarget.parentFolderId, folderA)
        XCTAssertNil(rootTarget.parentFolderId)
    }

    // Mirror cycle 988: bulk command factories.
    func testBulkMoveCommandFactory() {
        let item = InventoryItemInfo(
            id: itemId, parentId: folderA, name: "Thing",
            assetType: 6, description: "", assetId: nil)
        let folderTarget = InventoryTarget.folder(
            folder(folderA, parent: root, "A"))
        let itemTarget = InventoryTarget.item(item)
        let rootTarget = InventoryTarget.folder(
            folder(root, parent: nil, "Inventory"))
        // Order preserved, duplicate id and root dropped,
        // already-in-destination target dropped.
        XCTAssertEqual(
            InventoryUndoCommand.bulkCommand(
                action: .move,
                targets: [itemTarget, folderTarget,
                          itemTarget, rootTarget],
                succeededIds: [itemId, folderA, root],
                destinationFolderId: folderB,
                destinationName: "B"),
            .move(entries: [
                .init(id: itemId, isFolder: false,
                      name: "Thing",
                      previousParentId: folderA),
                .init(id: folderA, isFolder: true,
                      name: "A", previousParentId: root),
            ], destinationFolderId: folderB,
               destinationName: "B"))
        XCTAssertNil(InventoryUndoCommand.bulkCommand(
            action: .move,
            targets: [itemTarget],
            succeededIds: [itemId],
            destinationFolderId: folderA,
            destinationName: "A"))
        XCTAssertNil(InventoryUndoCommand.bulkCommand(
            action: .move,
            targets: [],
            succeededIds: [],
            destinationFolderId: folderB,
            destinationName: "B"))
    }

    func testBulkTrashCommandFactoryAndRecord() {
        let item = InventoryItemInfo(
            id: itemId, parentId: folderA, name: "Thing",
            assetType: 6, description: "", assetId: nil)
        let itemTarget = InventoryTarget.item(item)
        let rootTarget = InventoryTarget.folder(
            folder(root, parent: nil, "Inventory"))
        let command = InventoryUndoCommand.bulkCommand(
            action: .deleteToTrash,
            targets: [rootTarget, itemTarget, itemTarget],
            succeededIds: [root, itemId],
            destinationFolderId: nil,
            destinationName: "")
        XCTAssertEqual(command, .trash(entries: [
            .init(id: itemId, isFolder: false,
                  name: "Thing", previousParentId: folderA),
        ]))
        XCTAssertNil(InventoryUndoCommand.bulkCommand(
            action: .deleteToTrash,
            targets: [rootTarget],
            succeededIds: [root],
            destinationFolderId: nil,
            destinationName: ""))
        // A recorded bulk command plans as one bulk action
        // on redo when 2+ entries survive.
        let folderTarget = InventoryTarget.folder(
            folder(folderB, parent: root, "B"))
        let bulk = InventoryUndoCommand.bulkCommand(
            action: .deleteToTrash,
            targets: [itemTarget, folderTarget],
            succeededIds: [itemId, folderB],
            destinationFolderId: nil,
            destinationName: "")!
        let plan = InventoryUndoState().record(bulk)
            .planRedo(snapshot())
        XCTAssertEqual(plan?.actions, [.trashBulk(
            folderIds: [folderB], itemIds: [itemId])])
        XCTAssertEqual(plan?.plannedCount, 2)
    }

    // Session 1857: bulk recording keeps exactly the
    // succeeded targets, in selection order; other
    // bulk actions and a destination-less move record
    // nothing.
    func testBulkCommandRecordsSucceededOnly() {
        let item = InventoryItemInfo(
            id: itemId, parentId: folderA, name: "Thing",
            assetType: 6, description: "", assetId: nil)
        let itemTarget = InventoryTarget.item(item)
        let folderTarget = InventoryTarget.folder(
            folder(folderB, parent: root, "B"))
        XCTAssertEqual(
            InventoryUndoCommand.bulkCommand(
                action: .move,
                targets: [itemTarget, folderTarget],
                succeededIds: [folderB],
                destinationFolderId: folderA,
                destinationName: "A"),
            .move(entries: [.init(
                id: folderB, isFolder: true, name: "B",
                previousParentId: root)],
                destinationFolderId: folderA,
                destinationName: "A"))
        XCTAssertEqual(
            InventoryUndoCommand.bulkCommand(
                action: .deleteToTrash,
                targets: [itemTarget, folderTarget],
                succeededIds: [folderB, itemId],
                destinationFolderId: nil,
                destinationName: ""),
            .trash(entries: [
                .init(id: itemId, isFolder: false,
                      name: "Thing",
                      previousParentId: folderA),
                .init(id: folderB, isFolder: true,
                      name: "B", previousParentId: root),
            ]))
        XCTAssertNil(InventoryUndoCommand.bulkCommand(
            action: .move, targets: [itemTarget],
            succeededIds: [], destinationFolderId: folderB,
            destinationName: "B"))
        XCTAssertNil(InventoryUndoCommand.bulkCommand(
            action: .move, targets: [itemTarget],
            succeededIds: [itemId],
            destinationFolderId: nil,
            destinationName: ""))
        XCTAssertNil(InventoryUndoCommand.bulkCommand(
            action: .share, targets: [itemTarget],
            succeededIds: [itemId],
            destinationFolderId: nil,
            destinationName: ""))
        XCTAssertNil(InventoryUndoCommand.bulkCommand(
            action: .wearOrAdd, targets: [itemTarget],
            succeededIds: [itemId],
            destinationFolderId: nil,
            destinationName: ""))
    }

    func testUndoFeedbackPolicyAppliedStaleFailed() {
        let id = UUID()
        let rename = InventoryUndoCommand.rename(
            targetId: id, isFolder: false,
            previousName: "Old", newName: "New")
        let move = InventoryUndoCommand.move(
            entries: [.init(
                id: id, isFolder: false, name: "Item",
                previousParentId: UUID())],
            destinationFolderId: UUID(),
            destinationName: "Dest")
        let trash = InventoryUndoCommand.trash(
            entries: [.init(
                id: id, isFolder: true, name: "Folder",
                previousParentId: UUID())])
        XCTAssertEqual(
            InventoryUndoFeedbackPolicy.feedback(
                redo: false, resolution: .applied,
                command: rename)?.fallbackMessage,
            "Undid rename")
        XCTAssertEqual(
            InventoryUndoFeedbackPolicy.feedback(
                redo: true, resolution: .applied,
                command: move)?.fallbackMessage,
            "Redid move")
        XCTAssertEqual(
            InventoryUndoFeedbackPolicy.feedback(
                redo: false, resolution: .applied,
                command: trash)?.messageKey,
            "inventory.undo_applied")
        XCTAssertEqual(
            InventoryUndoFeedbackPolicy.feedback(
                redo: false, resolution: .stale,
                command: move)?.fallbackMessage,
            "Cannot undo: item or folder "
                + "no longer exists.")
        XCTAssertEqual(
            InventoryUndoFeedbackPolicy.feedback(
                redo: true, resolution: .stale,
                command: trash)?.messageKey,
            "inventory.redo_target_missing")
        XCTAssertNil(
            InventoryUndoFeedbackPolicy.feedback(
                redo: false, resolution: .failed,
                command: rename))
        XCTAssertNil(
            InventoryUndoFeedbackPolicy.feedback(
                redo: true, resolution: .applied,
                command: nil))
        XCTAssertEqual(
            InventoryUndoFeedbackPolicy.feedback(
                redo: false, resolution: .applied,
                command: rename)?.actionLabelKey,
            "inventory.undo_action_rename")
        XCTAssertEqual(
            InventoryUndoFeedbackPolicy.feedback(
                redo: true, resolution: .applied,
                command: move)?.actionLabelKey,
            "inventory.undo_action_move")
        XCTAssertEqual(
            InventoryUndoFeedbackPolicy.feedback(
                redo: false, resolution: .applied,
                command: trash)?.actionLabelKey,
            "inventory.undo_action_trash")
        XCTAssertNil(
            InventoryUndoFeedbackPolicy.feedback(
                redo: false, resolution: .stale,
                command: move)?.actionLabelKey)
    }

    func testObjectPermissionWireTable1039() {
        // Android bf3a37fb llpermissionsflags golden.
        XCTAssertEqual(ObjectPermissionWirePolicy.permExport, 1 << 11)
        XCTAssertEqual(ObjectPermissionWirePolicy.permTransfer, 1 << 13)
        XCTAssertEqual(ObjectPermissionWirePolicy.permModify, 1 << 14)
        XCTAssertEqual(ObjectPermissionWirePolicy.permCopy, 1 << 15)
        XCTAssertEqual(ObjectPermissionWirePolicy.permMove, 1 << 19)
        XCTAssertEqual(
            Set(ObjectPermissionWirePolicy.permissionBitsInOrder).count, 5)
        XCTAssertEqual(ObjectPermissionWirePolicy.permAll, 0x7FFF_FFFF)
        XCTAssertEqual(
            ObjectPermissionWirePolicy.permFullModCopyTrans, 0x0000_E000)
        XCTAssertEqual(ObjectPermissionWirePolicy.lockMask, 0x0008_4000)
        XCTAssertEqual(
            ObjectPermissionWirePolicy.groupShareMask, 0x0008_C000)
        XCTAssertEqual(ObjectPermissionWirePolicy.fieldBase, 1 << 0)
        XCTAssertEqual(ObjectPermissionWirePolicy.fieldOwner, 1 << 1)
        XCTAssertEqual(ObjectPermissionWirePolicy.fieldGroup, 1 << 2)
        XCTAssertEqual(ObjectPermissionWirePolicy.fieldEveryone, 1 << 3)
        XCTAssertEqual(ObjectPermissionWirePolicy.fieldNextOwner, 1 << 4)
        XCTAssertEqual(
            Set(ObjectPermissionWirePolicy.fieldSelectorsInOrder).count, 5)
        XCTAssertEqual(ObjectPermissionWirePolicy.allFieldsMask, 0x1F)
    }

    // Session 1938: group-owned permission masks.
    func testGroupOwnedDefinition1938() {
        typealias P = GroupOwnedObjectPermissionPolicy
        let group = UUID()
        let other = UUID()
        let zero = GroupOwnedObjectOwnerResolver.nilUUID
        XCTAssertTrue(P.isGroupOwned(ownerId: nil, groupId: group))
        XCTAssertTrue(P.isGroupOwned(ownerId: zero, groupId: group))
        // Deeded: owner == group is group-owned.
        XCTAssertTrue(P.isGroupOwned(ownerId: group, groupId: group))
        XCTAssertFalse(P.isGroupOwned(ownerId: other, groupId: group))
        XCTAssertFalse(P.isGroupOwned(ownerId: nil, groupId: nil))
        XCTAssertFalse(P.isGroupOwned(ownerId: nil, groupId: zero))
    }

    func testGroupOwnedCanModify1938() {
        typealias P = GroupOwnedObjectPermissionPolicy
        let group = UUID()
        let agent = UUID()
        let mod = P.permModify
        // Owner mask carries group modify rights.
        var info = ObjectPermissionSnapshot(
            ownerId: group, groupId: group, ownerMask: mod)
        XCTAssertTrue(P.canModifyObject(
            info, agentId: agent, activeGroupId: group))
        XCTAssertFalse(P.canModifyObject(
            info, agentId: agent, activeGroupId: UUID()))
        // Group mask alone does not grant it.
        info = ObjectPermissionSnapshot(
            ownerId: group, groupId: group, groupMask: mod)
        XCTAssertFalse(P.canModifyObject(
            info, agentId: agent, activeGroupId: group))
        // Everyone modify wins without the active group.
        info = ObjectPermissionSnapshot(
            ownerId: nil, groupId: group, everyoneMask: mod)
        XCTAssertTrue(P.canModifyObject(
            info, agentId: agent, activeGroupId: nil))
        // No masks yet / absent: editable fallback.
        XCTAssertTrue(P.canModifyObject(
            ObjectPermissionSnapshot(
                ownerId: group, groupId: group),
            agentId: agent, activeGroupId: nil))
        XCTAssertTrue(P.canModifyObject(
            nil, agentId: agent, activeGroupId: nil))
        // Task item: same owner-mask rule at item level.
        let prim = ObjectPermissionSnapshot(
            ownerId: group, groupId: group, ownerMask: mod)
        let item = TaskItemPermissionSnapshot(
            ownerId: group, groupId: group, ownerMask: mod)
        XCTAssertTrue(P.canModifyTaskItem(
            object: prim, item: item,
            agentId: agent, activeGroupId: group))
        let groupMaskItem = TaskItemPermissionSnapshot(
            ownerId: group, groupId: group, groupMask: mod)
        XCTAssertFalse(P.canModifyTaskItem(
            object: prim, item: groupMaskItem,
            agentId: agent, activeGroupId: group))
    }

    func testGroupOwnedUnpackAndCopy1938() {
        typealias P = GroupOwnedObjectPermissionPolicy
        let group = UUID()
        let agent = UUID()
        let mod = P.permModify
        let copy = P.permCopy
        let prim = ObjectPermissionSnapshot(
            ownerId: group, groupId: group,
            ownerMask: mod | copy)
        XCTAssertTrue(P.canUnpackObject(
            prim, objectOwnerId: nil,
            agentId: agent, activeGroupId: group))
        XCTAssertFalse(P.canUnpackObject(
            prim, objectOwnerId: nil,
            agentId: agent, activeGroupId: UUID()))
        let noCopy = TaskItemPermissionSnapshot(
            ownerId: group, groupId: group, ownerMask: mod)
        XCTAssertEqual(
            P.taskItemCopyEligibility(
                object: prim, objectOwnerId: nil,
                item: noCopy, agentId: agent,
                activeGroupId: group),
            .noCopyPermission)
        let copyable = TaskItemPermissionSnapshot(
            ownerId: group, groupId: group,
            ownerMask: mod | copy)
        XCTAssertEqual(
            P.taskItemCopyEligibility(
                object: prim, objectOwnerId: nil,
                item: copyable, agentId: agent,
                activeGroupId: group),
            .eligible)
        // Personal no-copy item is move-eligible instead.
        let mine = ObjectPermissionSnapshot(
            ownerId: agent, groupId: nil, ownerMask: mod)
        let myItem = TaskItemPermissionSnapshot(
            ownerId: agent, groupId: nil, ownerMask: mod)
        XCTAssertEqual(
            P.taskItemCopyEligibility(
                object: mine, objectOwnerId: agent,
                item: myItem, agentId: agent),
            .eligibleMove)
    }

    // Mirror cycle 1055 (Android 3bb852d4):
    // dual-pane active requires the side pane, the
    // toggle keys off active, header collapse is
    // mode-gated, and the sticky toolbar stacks
    // earlier per host action.
    func testDualPaneHostSync1055() {
        typealias P = InventoryDualPaneHostPolicy
        XCTAssertTrue(P.isDualPaneActive(
            splitMode: .book,
            isInventoryDestination: true,
            sidePaneVisible: true,
            dualPaneEnabled: true))
        // Enabled but pane hidden: not active.
        XCTAssertFalse(P.isDualPaneActive(
            splitMode: .book,
            isInventoryDestination: true,
            sidePaneVisible: false,
            dualPaneEnabled: true))
        XCTAssertFalse(P.isDualPaneActive(
            splitMode: .none,
            isInventoryDestination: true,
            sidePaneVisible: true,
            dualPaneEnabled: true))
        XCTAssertTrue(P.canToggleDualPane(
            splitMode: .wideHorizontal,
            isInventoryDestination: true))
        XCTAssertFalse(P.canToggleDualPane(
            splitMode: .book,
            isInventoryDestination: false))
        XCTAssertEqual(
            P.toggleOutcome(
                isDualPaneActive: true,
                sidePaneVisible: true),
            P.ToggleOutcome(
                dualPaneEnabled: false,
                revealSidePane: false))
        // Enabled-but-hidden toggle re-enables and
        // reveals instead of switching off.
        XCTAssertEqual(
            P.toggleOutcome(
                isDualPaneActive: false,
                sidePaneVisible: false),
            P.ToggleOutcome(
                dualPaneEnabled: true,
                revealSidePane: true))
        XCTAssertEqual(
            P.toggleOutcome(
                isDualPaneActive: false,
                sidePaneVisible: true),
            P.ToggleOutcome(
                dualPaneEnabled: true,
                revealSidePane: false))
        XCTAssertTrue(P.headerCollapseVisible(
            splitMode: .tabletop,
            sidePaneVisible: true))
        XCTAssertFalse(P.headerCollapseVisible(
            splitMode: .tabletop,
            sidePaneVisible: false))
        XCTAssertFalse(P.headerCollapseVisible(
            splitMode: .other,
            sidePaneVisible: true))
        XCTAssertTrue(P.suppressRailToggle(
            splitMode: .book,
            sidePaneVisible: true))
        XCTAssertEqual(
            P.collapseChevron(splitMode: .tabletop),
            .down)
        XCTAssertEqual(
            P.collapseChevron(
                splitMode: .portraitStacked),
            .down)
        XCTAssertEqual(
            P.collapseChevron(splitMode: .book),
            .right)
        XCTAssertEqual(
            P.collapseChevron(
                splitMode: .wideHorizontal),
            .right)
        // Compact stacking: 292 + 48 per host action.
        XCTAssertTrue(P.stackToolbarActions(
            toolbarWidthPt: 339,
            canToggleDualPane: true,
            hasCollapseAction: false))
        XCTAssertFalse(P.stackToolbarActions(
            toolbarWidthPt: 340,
            canToggleDualPane: true,
            hasCollapseAction: false))
        XCTAssertTrue(P.stackToolbarActions(
            toolbarWidthPt: 387,
            canToggleDualPane: true,
            hasCollapseAction: true))
        XCTAssertFalse(P.stackToolbarActions(
            toolbarWidthPt: 388,
            canToggleDualPane: true,
            hasCollapseAction: true))
        XCTAssertFalse(P.stackToolbarActions(
            toolbarWidthPt: 300,
            canToggleDualPane: false,
            hasCollapseAction: false))
        // Non-compact: 728 with collapse, else 680.
        XCTAssertTrue(P.stackToolbarActions(
            toolbarWidthPt: 727,
            canToggleDualPane: false,
            hasCollapseAction: true))
        XCTAssertFalse(P.stackToolbarActions(
            toolbarWidthPt: 728,
            canToggleDualPane: false,
            hasCollapseAction: true))
        XCTAssertTrue(P.stackToolbarActions(
            toolbarWidthPt: 679,
            canToggleDualPane: false,
            hasCollapseAction: false))
        XCTAssertFalse(P.stackToolbarActions(
            toolbarWidthPt: 680,
            canToggleDualPane: false,
            hasCollapseAction: false))
    }

}

// Session 2017: inventory link visibility tab
// defaults (Android 4a01bbe6 InventoryLinkFilter).
final class InventoryLinkFilterDefaultTests: XCTestCase {
    func testLinkFilterTabDefaults() {
        XCTAssertEqual(
            InventoryLinkFilter.defaultFor(tab: .recent),
            .hide
        )
        for tab in [InventoryTab.all, .worn, .inbox] {
            XCTAssertEqual(
                InventoryLinkFilter.defaultFor(tab: tab),
                .include, "\(tab)"
            )
        }
        XCTAssertTrue(
            InventoryLinkFilter.include.matches(isLink: true)
        )
        XCTAssertFalse(
            InventoryLinkFilter.hide.matches(isLink: true)
        )
        XCTAssertTrue(
            InventoryLinkFilter.hide.matches(isLink: false)
        )
        XCTAssertTrue(
            InventoryLinkFilter.onlyLinks.matches(isLink: true)
        )
        XCTAssertFalse(
            InventoryLinkFilter.onlyLinks.matches(isLink: false)
        )
    }

    func testRecentDefaultHidesAndExplicitIncludeIsActive() {
        var recent = InventoryFilterState(tab: .recent)
        XCTAssertEqual(recent.effectiveLinkFilter, .hide)
        XCTAssertFalse(recent.hasActiveLinkFilter)
        XCTAssertFalse(recent.hasActiveItemFilter)
        XCTAssertEqual(recent.activeFilterCount, 0)
        recent.selectLinkFilter(.include)
        XCTAssertEqual(recent.linkFilter, .include)
        XCTAssertEqual(recent.effectiveLinkFilter, .include)
        XCTAssertTrue(recent.hasActiveLinkFilter)
        XCTAssertTrue(recent.hasActiveItemFilter)
        XCTAssertEqual(recent.activeFilterCount, 1)
        // Choosing the tab default clears the override.
        recent.selectLinkFilter(.hide)
        XCTAssertNil(recent.linkFilter)
        XCTAssertEqual(recent.effectiveLinkFilter, .hide)
        XCTAssertFalse(recent.hasActiveLinkFilter)
    }

    func testAllTabDefaultIncludeAndResetClearsOverride() {
        var all = InventoryFilterState(tab: .all)
        XCTAssertEqual(all.effectiveLinkFilter, .include)
        all.selectLinkFilter(.include)
        XCTAssertNil(all.linkFilter)
        XCTAssertFalse(all.hasActiveLinkFilter)
        all.selectLinkFilter(.onlyLinks)
        XCTAssertTrue(all.hasActiveLinkFilter)
        let reset = all.resettingItemFilters()
        XCTAssertNil(reset.linkFilter)
        XCTAssertEqual(reset.effectiveLinkFilter, .include)
        XCTAssertFalse(reset.hasActiveLinkFilter)
    }
}
