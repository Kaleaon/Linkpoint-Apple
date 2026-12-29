// Linkpoint for iOS — AISv3 inventory mutations and item actions
// (Android PR #15 mirror, cycle 83).
//
// Mirror cycle 179 (Android PR #22, merge e70ddb41):
// server-authoritative folder ids, strict created-id
// validation, stale-descendant purge spec, load-failure
// retry — see InventorySnapshot's consistency section,
// InventoryView's retry UI, and SessionBridge's
// createInventoryFolder validation. The base halves are
// BF-179-1…BF-179-3 in docs/INVENTORY-MUTATIONS-IOS.md.
//
// PR #15 ("feat(inventory): wire AISv3 inventory mutations and
// item actions in InventoryScreen", Linkpoint-Android merge
// e2a91ee2, parents 03109733 + 8c7f03f7, merged
// 2026-12-03T01:27:39Z) turns InventoryScreen into a daily
// inventory workspace: Caps.InventoryAPIv3 in WANTED;
// Http.request(method,url,body,contentType,headers,timeoutMs)
// with WebDAV verbs (POST/DELETE/PATCH/MOVE/COPY) + a TCP/TLS
// fallback for verbs HttpURLConnection rejects; AisClient
// renameFolder / renameItem / moveItem / purgeFolder;
// HttpAisTransport mapping 405/501 to
// AisCapabilityUnavailableException; UdpInventoryDataSource +
// InventoryRepository fallback for OpenSim.
//
// The trunk core half (core/src/main/kotlin/app/linkpoint/core/)
// is NOT in linkpoint-base commonMain — so, as in cycle 82, this
// shell wires against the BASE surface that already exists and
// records the trunk-only core behaviour as base follow-ups
// (BF-83-1…BF-83-7 in docs/INVENTORY-MUTATIONS-IOS.md). The pure
// logic that needs no core — the InventoryState helpers, the
// InventoryActionLogic UI rules, the NotecardParser — is ported
// here verbatim in Swift, because the base does not carry it.
//
// BASE SURFACE THIS SHELL USES (verified read-only against
// base-seed, NOT assumed — see the parity spec for file:line pins):
// - Caps.WANTED already contains "InventoryAPIv3"
//   (base net/Caps.kt:35) — the PR #15 Caps hunk is a no-op here.
// - `session.inventory` — StateFlow<InventoryState> (rootId /
//   folders / items / loaded); InventoryState.children() is the
//   only helper the base carries — the other eleven PR #15
//   helpers (trashFolderId, isProtectedFolder, isInSubtree,
//   isItemInTrash, isFolderInTrash, subtreeFolderIds,
//   folderBreadcrumb, navigationPathTo, searchFolders,
//   searchItems, eligibleMoveTargets) are ported onto
//   InventorySnapshot below (BF-83-5).
// - `session.fetchInventoryFolder(folderId:)` — suspend; fetches
//   one folder's contents (FetchInventoryDescendents2 / AIS3).
// - Mutation verbs (U-22, base ViewerSession.kt): suspend
//   createInventoryFolder(parentId:name:typeDefault:),
//   deleteInventoryItem(itemId:), deleteInventoryFolder(folderId:),
//   renameInventoryItem(itemId:newName:),
//   renameInventoryFolder(folderId:newName:),
//   updateInventoryItem(itemId:name:description:),
//   updateInventoryFolder(folderId:name:typeDefault:); sync
//   moveInventoryItem(itemId:targetFolderId:newName:),
//   moveInventoryFolder(folderId:targetParentId:),
//   createInventoryLink, copyInventoryItem, createInventoryItem.
//   All route AIS3-first with UDP fallback inside the base
//   (InventoryRepository, U-22). The base has NO purge verb —
//   Empty Trash is gated off in the view (BF-83-1).
// - `session.capabilities` — [String: String]; the ViewerAsset
//   cap URL drives the shell-side notecard fetch (base has no
//   fetchNotecardText — BF-83-4).
// - Http.request(method,...) — the base interface already has
//   it; the Apple actual (NSURLSessionHttp) sends arbitrary
//   verbs natively, so the trunk's TCP/TLS raw-socket fallback
//   has no iOS equivalent and is not needed (BF-83-2 is only
//   about the commonMain default dispatch).
// - `session.playGesture(itemId:)` — the v2 gesture player
//   (U-60); the sheet's Play Gesture row uses it. There is NO
//   base attachInventoryItem / rezInventoryItem / activateGesture
//   (trunk-core only) — Wear / Attach / Rez / Activate rows are
//   omitted (BF-83-6, O83-1).
// - `session.teleportToLandmark(landmarkId:)` — the bridge
//   already exposes teleportToLandmark(id:) by item id.
//
// iOS parameters honoured here (never a copy of the Android UI):
// - Touch-first, single-window phone/tablet: the workspace is a
//   NavigationStack list with a bottom-sheet action list (SwiftUI
//   .sheet), not a ModalBottomSheet; long-press opens the same
//   sheet as the ••• button (one gesture model, not two).
// - Safe areas: list content stays inside the safe area; only
//   the theme background extends under it.
// - Lifecycle: no background keepalive is assumed — folder
//   contents are re-fetched on appear when not loaded; the view
//   never claims a mutation landed while the app was suspended.
// - 44 pt touch floor on rows and sheet actions; Dynamic Type
//   via system fonts, no fixed row heights; Reduce Motion
//   respected where the trunk animates (none here — the sheet
//   uses the system presentation).
//
// UNVERIFIED-ON-APPLE: no Xcode, macOS SDK or iOS simulator exists
// on the Linux VM where this was written. This file compiles under
// Xcode when the linkpoint-base XCFramework is linked — it has never
// been compiled here. Do not present a Linux-side check as an
// Apple build.

import Foundation
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
#if canImport(linkpoint_base)
    import linkpoint_base
#endif

// MARK: - Shell snapshot of the base inventory state

/// One folder as the shell sees it — the base `InventoryFolder`
/// (id / parentId / name / typeDefault / version) with its ids as
/// Foundation UUIDs. The base type stays behind the bridge; the
/// snapshot is a plain value type so the pure helpers below (and
/// the Python vector mirrors) need no Kotlin bridge.
struct InventoryFolderInfo: Identifiable, Equatable, Hashable, Sendable {
    let id: UUID
    let parentId: UUID?
    let name: String
    /// Preferred folder type (-1 = none). System folders carry a
    /// non-negative type; FT_TRASH = 14.
    let typeDefault: Int
    let version: Int
    /// Synced AISv3 thumbnail texture asset UUID (`thumbnail.asset_id`), or `nil` when unset.
    var thumbnailId: UUID?

    /// System root and default-typed folders (`typeDefault != -1`)
    /// cannot be renamed, moved, or deleted (trunk Models.kt).
    var isProtectedDefault: Bool { typeDefault != -1 }
}

/// Search scope matching Firestorm `LLInventoryFilter::ESearchType`.
enum InventorySearchScope: String, CaseIterable, Equatable, Hashable, Sendable {
    case all
    case name
    case description
    case creator
    case uuid
}

/// One item as the shell sees it — the base `InventoryItem` fields
/// the workspace renders or acts on (id / parentId / name /
/// assetType / description / assetId / invType / flags).
///
/// Mirror cycle 462 (Android PR #117A core c99b1162): the item
/// also carries the authentic metadata Android added — creator /
/// owner / lastOwner / group ids, groupOwned, the five permission
/// masks, saleType / salePrice, creationDate and crc32 — with
/// Android's exact defaults (null ids, base/owner/nextOwner masks
/// 0x7FFFFFFF, group/everyone 0, sale 0/0, creation 0, crc 0 =
/// compute). `invType` / `flags` ride along (Android already had
/// them; the shell snapshot dropped them). All defaulted, so every
/// existing construction site is unchanged. CRC / streaming /
/// buy logic lives in InventoryStreamingPolicy.swift.
struct InventoryItemInfo: Identifiable, Equatable, Hashable, Sendable {
    let id: UUID
    let parentId: UUID
    let name: String
    let assetType: Int
    let description: String
    let assetId: UUID?
    var invType: Int = 0
    var flags: Int = 0
    var creatorId: UUID = InventoryStreaming.nullUuid
    var ownerId: UUID = InventoryStreaming.nullUuid
    var lastOwnerId: UUID = InventoryStreaming.nullUuid
    var groupId: UUID = InventoryStreaming.nullUuid
    var groupOwned: Bool = false
    var baseMask: UInt32 = 0x7FFFFFFF
    var ownerMask: UInt32 = 0x7FFFFFFF
    var groupMask: UInt32 = 0
    var everyoneMask: UInt32 = 0
    var nextOwnerMask: UInt32 = 0x7FFFFFFF
    var saleType: Int = 0
    var salePrice: Int = 0
    var creationDate: Int32 = 0
    var crc32: UInt32 = 0
    /// Synced AISv3 thumbnail texture asset UUID (`thumbnail.asset_id`), or `nil` when unset.
    var thumbnailId: UUID?

    /// Authentic CRC32 for UDP messages (`RezObject` /
    /// `UpdateCreateInventoryItem`), computed per
    /// `LLInventoryItem::getCRC32()` when `crc32` is 0
    /// (Android `effectiveCrc32` verbatim).
    var effectiveCrc32: UInt32 {
        crc32 != 0 ? crc32 : computeCrc32()
    }

    func computeCrc32() -> UInt32 {
        InventoryStreaming.computeCrc32(
            itemId: id, parentId: parentId,
            creatorId: creatorId, ownerId: ownerId,
            lastOwnerId: lastOwnerId, groupId: groupId,
            baseMask: baseMask, ownerMask: ownerMask,
            everyoneMask: everyoneMask, groupMask: groupMask,
            nextOwnerMask: nextOwnerMask,
            assetId: assetId ?? InventoryStreaming.nullUuid,
            assetType: assetType, invType: invType,
            flags: flags, salePrice: salePrice,
            saleType: saleType, creationDate: creationDate
        )
    }

    func toWearablePolicyItem() -> WearableResolutionPolicy.Item {
        WearableResolutionPolicy.Item(
            id: id,
            name: name,
            assetType: assetType,
            invType: invType,
            description: description,
            assetId: assetId,
            flags: flags
        )
    }
}

/// Thread-safe lazy cache for `WearableResolutionPolicy.Inventory` stored
/// inside `InventorySnapshot` so value copies share the materialized index
/// without rebuilding it eagerly on every `session.inventory` emission.
private final class LazyWearablePolicyInventoryBox: @unchecked Sendable {
    private let lock = NSLock()
    private var cached: WearableResolutionPolicy.Inventory?

    var isMaterialized: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cached != nil
    }

    func getOrBuild(
        _ build: () -> WearableResolutionPolicy.Inventory
    ) -> WearableResolutionPolicy.Inventory {
        lock.lock()
        if let existing = cached {
            lock.unlock()
            return existing
        }
        lock.unlock()

        let built = build()
        lock.lock()
        if let existing = cached {
            lock.unlock()
            return existing
        }
        cached = built
        lock.unlock()
        return built
    }
}

/// A value-type copy of the base `InventoryState` (rootId /
/// folders / items / loaded), converted once at the bridge so the
/// workspace and the pure helpers work in Foundation types.
/// The base state itself is the authority; the snapshot is a
/// read — mutations go through the bridge verbs and the view
/// re-reads the snapshot after each one.
struct InventorySnapshot: Equatable, Sendable {
    let rootId: UUID?
    let folders: [UUID: InventoryFolderInfo]
    let items: [UUID: [InventoryItemInfo]]
    /// Folders whose contents have been fetched.
    let loaded: Set<UUID>
    private let childrenByParent: [UUID: [InventoryFolderInfo]]
    private let cachedTrashFolderId: UUID?
    private let cachedCurrentOutfitFolderId: UUID?
    private let cachedMyOutfitsFolderId: UUID?
    private let cachedInboxFolderId: UUID?
    private let cachedOutboxFolderId: UUID?
    private let cachedMarketplaceListingsFolderId: UUID?
    private let cachedMarketplaceStockFolderIds: Set<UUID>
    private let cachedMarketplaceVersionFolderIds: Set<UUID>
    private let itemById: [UUID: InventoryItemInfo]
    private let policyInventoryBox: LazyWearablePolicyInventoryBox

    /// True once `toWearablePolicyInventory()` (or a wearable helper that
    /// resolves links) has materialized the cached wearable policy index.
    var hasCachedWearablePolicyInventory: Bool {
        policyInventoryBox.isMaterialized
    }

    init(rootId: UUID? = nil,
         folders: [UUID: InventoryFolderInfo] = [:],
         items: [UUID: [InventoryItemInfo]] = [:],
         loaded: Set<UUID> = []) {
        self.rootId = rootId
        self.folders = folders
        self.items = items
        self.loaded = loaded
        var byParent: [UUID: [InventoryFolderInfo]] = [:]
        var trashId: UUID?
        var currentOutfitId: UUID?
        var myOutfitsId: UUID?
        var inboxId: UUID?
        var outboxId: UUID?
        var marketplaceListingsId: UUID?
        var marketplaceStockIds = Set<UUID>()
        var marketplaceVersionIds = Set<UUID>()
        for folder in folders.values {
            if let parentId = folder.parentId {
                byParent[parentId, default: []].append(folder)
            }
            if trashId == nil && folder.typeDefault == 14 {
                trashId = folder.id
            }
            if currentOutfitId == nil && folder.typeDefault == AgentWearablesFoundationPolicy.ftCurrentOutfit {
                currentOutfitId = folder.id
            }
            if myOutfitsId == nil && folder.typeDefault == AgentWearablesFoundationPolicy.ftMyOutfits {
                myOutfitsId = folder.id
            }
            if inboxId == nil && folder.typeDefault == MarketplaceFolderType.inbox {
                inboxId = folder.id
            }
            if outboxId == nil && folder.typeDefault == InventoryTabsPolicy.ftOutbox {
                outboxId = folder.id
            }
            if marketplaceListingsId == nil && folder.typeDefault == InventoryTabsPolicy.ftMarketplaceListings {
                marketplaceListingsId = folder.id
            }
            if folder.typeDefault == InventoryTabsPolicy.ftMarketplaceStock {
                marketplaceStockIds.insert(folder.id)
            }
            if folder.typeDefault == InventoryTabsPolicy.ftMarketplaceVersion {
                marketplaceVersionIds.insert(folder.id)
            }
        }
        self.childrenByParent = byParent
        self.cachedTrashFolderId = trashId
        self.cachedCurrentOutfitFolderId = currentOutfitId
        self.cachedMyOutfitsFolderId = myOutfitsId
        self.cachedInboxFolderId = inboxId
        self.cachedOutboxFolderId = outboxId
        self.cachedMarketplaceListingsFolderId = marketplaceListingsId
        self.cachedMarketplaceStockFolderIds = marketplaceStockIds
        self.cachedMarketplaceVersionFolderIds = marketplaceVersionIds

        let totalItemCount = items.values.reduce(0) { $0 + $1.count }
        var byId: [UUID: InventoryItemInfo] = [:]
        byId.reserveCapacity(totalItemCount)
        for list in items.values {
            for item in list where byId[item.id] == nil {
                byId[item.id] = item
            }
        }
        self.itemById = byId
        self.policyInventoryBox = LazyWearablePolicyInventoryBox()
    }

    init(rootId: UUID?,
         folders: [UUID: InventoryFolderInfo],
         items: [UUID: [InventoryItemInfo]],
         loaded: Set<UUID>,
         childrenByParent: [UUID: [InventoryFolderInfo]],
         cachedTrashFolderId: UUID?,
         cachedCurrentOutfitFolderId: UUID?,
         cachedMyOutfitsFolderId: UUID?,
         cachedInboxFolderId: UUID? = nil,
         cachedOutboxFolderId: UUID? = nil,
         cachedMarketplaceListingsFolderId: UUID? = nil,
         cachedMarketplaceStockFolderIds: Set<UUID> = [],
         cachedMarketplaceVersionFolderIds: Set<UUID> = [],
         itemById: [UUID: InventoryItemInfo]) {
        self.rootId = rootId
        self.folders = folders
        self.items = items
        self.loaded = loaded
        self.childrenByParent = childrenByParent
        self.cachedTrashFolderId = cachedTrashFolderId
        self.cachedCurrentOutfitFolderId = cachedCurrentOutfitFolderId
        self.cachedMyOutfitsFolderId = cachedMyOutfitsFolderId
        self.cachedInboxFolderId = cachedInboxFolderId
        self.cachedOutboxFolderId = cachedOutboxFolderId
        self.cachedMarketplaceListingsFolderId = cachedMarketplaceListingsFolderId
        self.cachedMarketplaceStockFolderIds = cachedMarketplaceStockFolderIds
        self.cachedMarketplaceVersionFolderIds = cachedMarketplaceVersionFolderIds
        self.itemById = itemById
        self.policyInventoryBox = LazyWearablePolicyInventoryBox()
    }

    static func == (lhs: InventorySnapshot, rhs: InventorySnapshot) -> Bool {
        lhs.rootId == rhs.rootId
            && lhs.folders == rhs.folders
            && lhs.items == rhs.items
            && lhs.loaded == rhs.loaded
    }

    #if canImport(linkpoint_base)
        /// Builds the snapshot from a live base `InventoryState`.
        /// Entries whose ids do not parse as canonical UUIDs are
        /// skipped, never invented — a base Uuid always renders
        /// canonical, so a skip means a bridge bug, not bad data.
        init(_ base: InventoryState) {
            let rootId = base.rootId.map { UUID(uuidString: "\($0)") } ?? nil
            var folders: [UUID: InventoryFolderInfo] = [:]
            for (key, folder) in base.folders {
                guard let id = UUID(uuidString: "\(key)") else { continue }
                folders[id] = InventoryFolderInfo(
                    id: id,
                    parentId: folder.parentId.map { UUID(uuidString: "\($0)") } ?? nil,
                    name: folder.name,
                    typeDefault: Int(folder.typeDefault),
                    version: Int(folder.version)
                )
            }
            var items: [UUID: [InventoryItemInfo]] = [:]
            for (key, list) in base.items {
                guard let folderId = UUID(uuidString: "\(key)") else { continue }
                items[folderId] = list.compactMap { item in
                    guard let id = UUID(uuidString: "\(item.id)") else { return nil }
                    return InventoryItemInfo(
                        id: id,
                        parentId: folderId,
                        name: item.name,
                        assetType: Int(item.assetType),
                        description: item.description_,
                        assetId: item.assetId.map { UUID(uuidString: "\($0)") } ?? nil,
                        invType: Int(item.invType),
                        flags: Int(item.flags),
                        creatorId: UUID(uuidString: "\(item.creatorId)") ?? InventoryStreaming.nullUuid,
                        ownerId: UUID(uuidString: "\(item.ownerId)") ?? InventoryStreaming.nullUuid,
                        groupId: UUID(uuidString: "\(item.groupId)") ?? InventoryStreaming.nullUuid,
                        groupOwned: item.groupOwned,
                        baseMask: UInt32(bitPattern: item.baseMask),
                        ownerMask: UInt32(bitPattern: item.ownerMask),
                        groupMask: UInt32(bitPattern: item.groupMask),
                        everyoneMask: UInt32(bitPattern: item.everyoneMask),
                        nextOwnerMask: UInt32(bitPattern: item.nextOwnerMask),
                        saleType: Int(item.saleType),
                        salePrice: Int(item.salePrice),
                        creationDate: item.creationDate
                    )
                }
            }
            let loaded = Set(base.loaded.compactMap { UUID(uuidString: "\($0)") })
            self.init(rootId: rootId, folders: folders, items: items, loaded: loaded)
        }
    #endif

    // MARK: InventoryState helpers (trunk Models.kt, verbatim)

    func children(of folder: UUID) -> [InventoryFolderInfo] {
        (childrenByParent[folder] ?? []).sorted(by: inventoryNameOrder)
    }

    fileprivate func unsortedChildren(of folder: UUID) -> [InventoryFolderInfo] {
        childrenByParent[folder] ?? []
    }

    /// Returns the Trash system folder (`FT_TRASH = 14`), if
    /// present in the folder skeleton.
    func trashFolderId() -> UUID? {
        cachedTrashFolderId
    }

    /// Returns the Current Outfit system folder (`FT_CURRENT_OUTFIT = 46`),
    /// if present in the folder skeleton.
    func currentOutfitFolderId() -> UUID? {
        cachedCurrentOutfitFolderId
    }

    /// Returns the My Outfits system folder (`FT_MY_OUTFITS = 48`),
    /// if present in the folder skeleton.
    func myOutfitsFolderId() -> UUID? {
        cachedMyOutfitsFolderId
    }

    /// Returns the Received Items system folder (`FT_INBOX = 50`), if present.
    func inboxFolderId() -> UUID? {
        cachedInboxFolderId
    }

    /// Returns the Merchant Outbox system folder (`FT_OUTBOX = 51`), if present.
    func outboxFolderId() -> UUID? {
        cachedOutboxFolderId
    }

    /// Returns the Marketplace Listings root folder (`FT_MARKETPLACE_LISTINGS = 53`),
    /// if present in the folder skeleton.
    func marketplaceListingsFolderId() -> UUID? {
        cachedMarketplaceListingsFolderId
    }

    /// Returns all cached `FT_MARKETPLACE_STOCK` (`54`) folder UUIDs.
    func marketplaceStockFolderIds() -> Set<UUID> {
        cachedMarketplaceStockFolderIds
    }

    /// Returns all cached `FT_MARKETPLACE_VERSION` (`55`) folder UUIDs.
    func marketplaceVersionFolderIds() -> Set<UUID> {
        cachedMarketplaceVersionFolderIds
    }

    /// True when `folderId` carries a Marketplace system folder type
    /// (`FT_OUTBOX`, `FT_MARKETPLACE_LISTINGS`, `FT_MARKETPLACE_STOCK`, or
    /// `FT_MARKETPLACE_VERSION`).
    func isMarketplaceSystemFolder(_ folderId: UUID) -> Bool {
        guard let folder = folders[folderId] else { return false }
        return MarketplaceFolderType.isMarketplaceSystemType(folder.typeDefault)
    }

    /// True when `folderId` is `FT_MARKETPLACE_LISTINGS` or resides inside its subtree.
    func isInMarketplaceListings(_ folderId: UUID) -> Bool {
        guard let listingsRoot = cachedMarketplaceListingsFolderId else { return false }
        return isInSubtree(folderId, listingsRoot)
    }

    /// True when `folderId` must be protected from accidental deletion or invalid
    /// moves because it is a Marketplace system folder or an active SLM version folder.
    func isMarketplaceProtectedFolder(
        _ folderId: UUID,
        activeVersionFolderIds: Set<UUID> = []
    ) -> Bool {
        isMarketplaceSystemFolder(folderId) || activeVersionFolderIds.contains(folderId)
    }

    /// Validates whether moving `folderId` under `destinationParentId` is allowed
    /// with respect to Marketplace folder hierarchy rules.
    func isValidMarketplaceMove(
        folderId: UUID,
        destinationParentId: UUID,
        activeVersionFolderIds: Set<UUID> = []
    ) -> Bool {
        guard let folder = folders[folderId] else { return false }
        if folder.typeDefault == MarketplaceFolderType.listings
            || folder.typeDefault == MarketplaceFolderType.outbox {
            return false
        }
        let isProtectedMarketplaceSubfolder =
            folder.typeDefault == MarketplaceFolderType.stock
                || folder.typeDefault == MarketplaceFolderType.version
                || activeVersionFolderIds.contains(folderId)
        if isProtectedMarketplaceSubfolder {
            if isInTrashSubtree(destinationParentId) || isCurrentOutfitFolder(destinationParentId) {
                return false
            }
            if let listingsRoot = cachedMarketplaceListingsFolderId,
               !isInSubtree(destinationParentId, listingsRoot) {
                return false
            }
        }
        return true
    }

    /// Direct child listing folders under `FT_MARKETPLACE_LISTINGS`, sorted by name.
    func marketplaceListingFolders() -> [InventoryFolderInfo] {
        guard let listingsRoot = cachedMarketplaceListingsFolderId else { return [] }
        return children(of: listingsRoot)
    }

    /// Direct child version folders (`FT_MARKETPLACE_VERSION`) inside a listing folder.
    func marketplaceVersionFolders(in listingFolderId: UUID) -> [InventoryFolderInfo] {
        children(of: listingFolderId).filter {
            $0.typeDefault == MarketplaceFolderType.version
        }
    }

    /// All `FT_MARKETPLACE_STOCK` folders inside `folderId`'s subtree (including `folderId`).
    func marketplaceStockFolders(in folderId: UUID) -> [InventoryFolderInfo] {
        subtreeFolderIds(folderId)
            .compactMap { folders[$0] }
            .filter { $0.typeDefault == MarketplaceFolderType.stock }
            .sorted(by: inventoryNameOrder)
    }

    /// Returns the Body Parts system folder (`FT_BODYPART = 13`),
    /// if present in the folder skeleton.
    func bodyPartsFolderId() -> UUID? {
        folders.values.first { $0.typeDefault == SsaShapeSaveBakePolicy.newTypeDefaultFolder }?.id
    }

    /// Returns the Clothing system folder (`FT_CLOTHING = 5`),
    /// if present in the folder skeleton.
    func clothingFolderId() -> UUID? {
        folders.values.first { $0.typeDefault == SsaShapeSaveBakePolicy.newClothingTypeDefaultFolder }?.id
    }

    /// Returns the target system folder for saving a wearable copy:
    /// Body Parts (`FT_BODYPART = 13`) for slots 0–3, Clothing (`FT_CLOTHING = 5`) for slots 4–16.
    func wearableFolderId(for slot: WearableResolutionPolicy.Slot) -> UUID? {
        slot.isBodyPart ? bodyPartsFolderId() : clothingFolderId()
    }

    /// Looks up an `InventoryItemInfo` by item UUID across all loaded folders.
    func findItem(id: UUID) -> InventoryItemInfo? {
        itemById[id]
    }

    /// Returns a new snapshot with `item` inserted or replaced in its target
    /// folder, updating only the affected folder list(s) and `itemById` without
    /// rebuilding folder indexes or wearable caches.
    func upsertingItem(_ item: InventoryItemInfo) -> InventorySnapshot {
        var nextItems = items
        var nextItemById = itemById
        if let existing = nextItemById[item.id] {
            if var oldList = nextItems[existing.parentId] {
                oldList.removeAll { $0.id == item.id }
                nextItems[existing.parentId] = oldList
            }
            if existing.parentId != item.parentId,
               var destList = nextItems[item.parentId] {
                destList.removeAll { $0.id == item.id }
                nextItems[item.parentId] = destList
            }
        }
        var dest = nextItems[item.parentId] ?? []
        dest.append(item)
        nextItems[item.parentId] = dest
        nextItemById[item.id] = item
        return InventorySnapshot(
            rootId: rootId,
            folders: folders,
            items: nextItems,
            loaded: loaded,
            childrenByParent: childrenByParent,
            cachedTrashFolderId: cachedTrashFolderId,
            cachedCurrentOutfitFolderId: cachedCurrentOutfitFolderId,
            cachedMyOutfitsFolderId: cachedMyOutfitsFolderId,
            cachedInboxFolderId: cachedInboxFolderId,
            cachedOutboxFolderId: cachedOutboxFolderId,
            cachedMarketplaceListingsFolderId: cachedMarketplaceListingsFolderId,
            cachedMarketplaceStockFolderIds: cachedMarketplaceStockFolderIds,
            cachedMarketplaceVersionFolderIds: cachedMarketplaceVersionFolderIds,
            itemById: nextItemById
        )
    }

    /// Returns a new snapshot with `itemIds` removed from their owning folders,
    /// touching only folders that actually contain a removed item.
    func removingItems(ids itemIds: Set<UUID>) -> (snapshot: InventorySnapshot, changed: Bool) {
        guard !itemIds.isEmpty else { return (self, false) }
        var affectedFolderIds: Set<UUID> = []
        for itemId in itemIds {
            if let existing = itemById[itemId] {
                affectedFolderIds.insert(existing.parentId)
            }
        }
        guard !affectedFolderIds.isEmpty else { return (self, false) }

        var nextItems = items
        var nextItemById = itemById
        var changed = false
        for folderId in affectedFolderIds {
            guard let list = nextItems[folderId] else { continue }
            let filtered = list.filter { !itemIds.contains($0.id) }
            if filtered.count != list.count {
                nextItems[folderId] = filtered
                changed = true
            }
        }
        guard changed else { return (self, false) }
        for itemId in itemIds {
            nextItemById.removeValue(forKey: itemId)
        }
        let next = InventorySnapshot(
            rootId: rootId,
            folders: folders,
            items: nextItems,
            loaded: loaded,
            childrenByParent: childrenByParent,
            cachedTrashFolderId: cachedTrashFolderId,
            cachedCurrentOutfitFolderId: cachedCurrentOutfitFolderId,
            cachedMyOutfitsFolderId: cachedMyOutfitsFolderId,
            cachedInboxFolderId: cachedInboxFolderId,
            cachedOutboxFolderId: cachedOutboxFolderId,
            cachedMarketplaceListingsFolderId: cachedMarketplaceListingsFolderId,
            cachedMarketplaceStockFolderIds: cachedMarketplaceStockFolderIds,
            cachedMarketplaceVersionFolderIds: cachedMarketplaceVersionFolderIds,
            itemById: nextItemById
        )
        return (next, true)
    }

    /// Applies folder and item thumbnail overlays incrementally without
    /// rebuilding unchanged folder or item indexes.
    func applyingThumbnailOverlay(
        folderOverlay: [UUID: UUID?],
        itemOverlay: [UUID: UUID?]
    ) -> (snapshot: InventorySnapshot, changed: Bool) {
        guard !folderOverlay.isEmpty || !itemOverlay.isEmpty else {
            return (self, false)
        }

        var nextFolders = folders
        var nextChildrenByParent = childrenByParent
        var foldersChanged = false
        for (folderId, overlayThumb) in folderOverlay {
            guard var folder = nextFolders[folderId] else { continue }
            let normalized = LlsdXmlCodec.normalizeThumbnailId(overlayThumb)
            if folder.thumbnailId != normalized {
                folder.thumbnailId = normalized
                nextFolders[folderId] = folder
                if let parentId = folder.parentId,
                   var siblings = nextChildrenByParent[parentId],
                   let idx = siblings.firstIndex(where: { $0.id == folderId }) {
                    siblings[idx] = folder
                    nextChildrenByParent[parentId] = siblings
                }
                foldersChanged = true
            }
        }

        var nextItems = items
        var nextItemById = itemById
        var itemsChanged = false
        if !itemOverlay.isEmpty {
            var affectedFolderIds: Set<UUID> = []
            for (itemId, overlayThumb) in itemOverlay {
                guard let existing = nextItemById[itemId] else { continue }
                let normalized = LlsdXmlCodec.normalizeThumbnailId(overlayThumb)
                if existing.thumbnailId != normalized {
                    affectedFolderIds.insert(existing.parentId)
                }
            }
            for folderId in affectedFolderIds {
                guard var list = nextItems[folderId] else { continue }
                var listChanged = false
                for index in list.indices {
                    let itemId = list[index].id
                    if let overlayThumb = itemOverlay[itemId] {
                        let normalized = LlsdXmlCodec.normalizeThumbnailId(overlayThumb)
                        if list[index].thumbnailId != normalized {
                            list[index].thumbnailId = normalized
                            nextItemById[itemId] = list[index]
                            listChanged = true
                        }
                    }
                }
                if listChanged {
                    nextItems[folderId] = list
                    itemsChanged = true
                }
            }
        }

        guard foldersChanged || itemsChanged else {
            return (self, false)
        }
        let next = InventorySnapshot(
            rootId: rootId,
            folders: nextFolders,
            items: nextItems,
            loaded: loaded,
            childrenByParent: nextChildrenByParent,
            cachedTrashFolderId: cachedTrashFolderId,
            cachedCurrentOutfitFolderId: cachedCurrentOutfitFolderId,
            cachedMyOutfitsFolderId: cachedMyOutfitsFolderId,
            cachedInboxFolderId: cachedInboxFolderId,
            cachedOutboxFolderId: cachedOutboxFolderId,
            cachedMarketplaceListingsFolderId: cachedMarketplaceListingsFolderId,
            cachedMarketplaceStockFolderIds: cachedMarketplaceStockFolderIds,
            cachedMarketplaceVersionFolderIds: cachedMarketplaceVersionFolderIds,
            itemById: nextItemById
        )
        return (next, true)
    }

    /// Applies a confirmed `InventoryItemPropertiesUpdate` (and optional flags)
    /// to a single item in-place without rebuilding folder indexes.
    func applyingItemPropertiesUpdate(
        itemId: UUID,
        update: InventoryItemPropertiesUpdate,
        flags: Int? = nil
    ) -> (snapshot: InventorySnapshot, changed: Bool) {
        guard let existing = itemById[itemId] else {
            return (self, false)
        }
        let updated = InventoryPropertiesPolicy.applying(update, flags: flags, to: existing)
        guard updated != existing else {
            return (self, false)
        }
        var nextItems = items
        var nextItemById = itemById
        if var list = nextItems[existing.parentId],
           let idx = list.firstIndex(where: { $0.id == itemId }) {
            list[idx] = updated
            nextItems[existing.parentId] = list
        }
        nextItemById[itemId] = updated
        let next = InventorySnapshot(
            rootId: rootId,
            folders: folders,
            items: nextItems,
            loaded: loaded,
            childrenByParent: childrenByParent,
            cachedTrashFolderId: cachedTrashFolderId,
            cachedCurrentOutfitFolderId: cachedCurrentOutfitFolderId,
            cachedMyOutfitsFolderId: cachedMyOutfitsFolderId,
            cachedInboxFolderId: cachedInboxFolderId,
            cachedOutboxFolderId: cachedOutboxFolderId,
            cachedMarketplaceListingsFolderId: cachedMarketplaceListingsFolderId,
            cachedMarketplaceStockFolderIds: cachedMarketplaceStockFolderIds,
            cachedMarketplaceVersionFolderIds: cachedMarketplaceVersionFolderIds,
            itemById: nextItemById
        )
        return (next, true)
    }

    /// Builds a deterministically ordered `WearableResolutionPolicy.Inventory`
    /// across all loaded folders on first use so `AT_LINK` chains resolve
    /// consistently without eagerly double-indexing on every snapshot update.
    func toWearablePolicyInventory() -> WearableResolutionPolicy.Inventory {
        policyInventoryBox.getOrBuild {
            let sortedFolderIds = items.keys.sorted { $0.uuidString < $1.uuidString }
            let totalItemCount = items.values.reduce(0) { $0 + $1.count }
            var flattened: [WearableResolutionPolicy.Item] = []
            flattened.reserveCapacity(totalItemCount)
            var byId: [UUID: WearableResolutionPolicy.Item] = [:]
            byId.reserveCapacity(totalItemCount)
            for folderId in sortedFolderIds {
                if let list = items[folderId] {
                    for item in list {
                        let policyItem = item.toWearablePolicyItem()
                        flattened.append(policyItem)
                        if byId[policyItem.id] == nil {
                            byId[policyItem.id] = policyItem
                        }
                    }
                }
            }
            return WearableResolutionPolicy.Inventory(items: flattened, preindexedById: byId)
        }
    }

    /// Follows `AT_LINK` (24) chains across loaded folders using
    /// `WearableResolutionPolicy.Inventory.resolveItem(_:)`.
    func resolveLinkedItem(_ item: InventoryItemInfo) -> InventoryItemInfo {
        guard item.assetType == WearableResolutionPolicy.assetLink else { return item }
        let resolved = toWearablePolicyInventory().resolveItem(item.toWearablePolicyItem())
        if resolved.id == item.id { return item }
        return itemById[resolved.id] ?? item
    }

    /// Follows `AT_LINK` (24) chains and returns the target UUID even
    /// when the final target item is not yet loaded.
    func linkTargetId(_ item: InventoryItemInfo) -> UUID {
        toWearablePolicyInventory().linkTargetId(item.toWearablePolicyItem())
    }

    /// Effective asset type after `AT_LINK` resolution and `invType`/`flags`
    /// fallback (exact `WearableResolutionPolicy` table).
    func effectiveAssetType(_ item: InventoryItemInfo) -> Int {
        toWearablePolicyInventory().effectiveAssetType(item.toWearablePolicyItem())
    }

    /// Resolves which of the 17 wearable slots `item` belongs to,
    /// using `worn` first, then `invType`/`flags`, then guarded fallback.
    func resolveWearableSlot(
        _ item: InventoryItemInfo,
        worn: [WearableResolutionPolicy.Worn] = []
    ) -> WearableResolutionPolicy.Slot? {
        WearableResolutionPolicy.resolveWearableSlot(
            item.toWearablePolicyItem(),
            inventory: toWearablePolicyInventory(),
            worn: worn
        )
    }

    /// Classifies `item` as one of the 17 wearable slots, an attachment
    /// (object 6 / mesh 49), or ignored.
    func classifyOutfitItem(
        _ item: InventoryItemInfo,
        worn: [WearableResolutionPolicy.Worn] = []
    ) -> WearableResolutionPolicy.OutfitClass {
        WearableResolutionPolicy.classifyOutfitItem(
            item.toWearablePolicyItem(),
            inventory: toWearablePolicyInventory(),
            worn: worn
        )
    }

    /// True when [folderId] is the root folder or carries a
    /// protected system `typeDefault != -1`.
    func isProtectedFolder(_ folderId: UUID) -> Bool {
        if folderId == rootId { return true }
        guard let folder = folders[folderId] else { return false }
        return folder.isProtectedDefault
    }

    /// True when [folderId] is eligible for folder purge (Empty Trash /
    /// Lost and Found): only Trash (`typeDefault == 14`) and Lost and
    /// Found (`typeDefault == 16`) allow purging their descendants.
    func canPurgeFolder(_ folderId: UUID) -> Bool {
        guard let folder = folders[folderId] else { return false }
        return folder.typeDefault == 14 || folder.typeDefault == 16
    }

    /// True when any actively worn item sits in [folderId]'s
    /// subtree (Android a19e6e13 `hasWornDescendant`): such a
    /// folder must not be permanently deleted or emptied
    /// until the worn item is taken off / detached.
    func hasWornDescendant(_ folderId: UUID, activeWornItemIds: Set<UUID>) -> Bool {
        guard !activeWornItemIds.isEmpty else { return false }
        for subtreeId in subtreeFolderIds(folderId) {
            for item in items[subtreeId] ?? [] where activeWornItemIds.contains(item.id) {
                return true
            }
        }
        return false
    }

    /// Cycle-safe check returning true when [folderOrAncestorId]
    /// equals [ancestorId] or lies inside [ancestorId]'s subtree.
    func isInSubtree(_ folderOrAncestorId: UUID, _ ancestorId: UUID) -> Bool {
        var current: UUID? = folderOrAncestorId
        var visited = Set<UUID>()
        while let cur = current, visited.insert(cur).inserted {
            if cur == ancestorId { return true }
            current = folders[cur]?.parentId
        }
        return false
    }

    /// True when [item] resides directly in Trash or inside a
    /// subfolder under Trash.
    func isItemInTrash(_ item: InventoryItemInfo) -> Bool {
        guard let trash = trashFolderId() else { return false }
        return isInSubtree(item.parentId, trash)
    }

    /// True when [folderId] is inside Trash (strictly below the
    /// Trash root itself).
    func isFolderInTrash(_ folderId: UUID) -> Bool {
        guard let trash = trashFolderId() else { return false }
        return folderId != trash && isInSubtree(folderId, trash)
    }

    /// True when [folderId] is the Current Outfit folder
    /// (`FT_CURRENT_OUTFIT = 46`) or lies inside its subtree
    /// (Android PR #609 `isCurrentOutfitFolder`). Walks the
    /// parent chain checking every ancestor's typeDefault --
    /// cycle-safe, and does not depend on a single first-match
    /// COF lookup when the skeleton carries duplicates.
    func isCurrentOutfitFolder(_ folderId: UUID) -> Bool {
        var current: UUID? = folderId
        var visited = Set<UUID>()
        while let cur = current, visited.insert(cur).inserted {
            guard let folder = folders[cur] else { return false }
            if folder.typeDefault == AgentWearablesFoundationPolicy.ftCurrentOutfit {
                return true
            }
            current = folder.parentId
        }
        return false
    }

    /// True when [item] resides directly in Current Outfit or
    /// inside a subfolder under Current Outfit (PR #609
    /// `isItemInCurrentOutfit`).
    func isItemInCurrentOutfit(_ item: InventoryItemInfo) -> Bool {
        isCurrentOutfitFolder(item.parentId)
    }

    /// True when [folderId] is the Trash root or inside Trash
    /// (the subtree form; `isFolderInTrash` stays strict).
    func isInTrashSubtree(_ folderId: UUID) -> Bool {
        guard let trash = trashFolderId() else { return false }
        return isInSubtree(folderId, trash)
    }

    /// Collects [folderId] and all loaded/known descendant folder
    /// UUIDs recursively.
    func subtreeFolderIds(_ folderId: UUID) -> Set<UUID> {
        var result = Set<UUID>()
        var queue: [UUID] = [folderId]
        var head = 0
        while head < queue.count {
            let current = queue[head]
            head += 1
            if !result.insert(current).inserted { continue }
            if let directChildren = childrenByParent[current] {
                for child in directChildren where !result.contains(child.id) {
                    queue.append(child.id)
                }
            }
        }
        return result
    }

    /// Human-readable `/` path for [folderId] (e.g.
    /// `My Inventory / Notecards`).
    func folderBreadcrumb(_ folderId: UUID) -> String {
        var segments: [String] = []
        var current: UUID? = folderId
        var visited = Set<UUID>()
        while let cur = current, visited.insert(cur).inserted {
            guard let folder = folders[cur] else { break }
            segments.append(folder.name.isEmpty ? "Folder" : folder.name)
            if cur == rootId { break }
            current = folder.parentId
        }
        if segments.isEmpty { return "—" }
        return segments.reversed().joined(separator: " / ")
    }

    /// Navigation path from immediately below [rootId] down to
    /// [folderId], suitable for UI `path` state.
    func navigationPathTo(_ folderId: UUID) -> [UUID] {
        if folderId == rootId { return [] }
        var chain: [UUID] = []
        var current: UUID? = folderId
        var visited = Set<UUID>()
        while let cur = current, cur != rootId, visited.insert(cur).inserted {
            guard let folder = folders[cur] else { break }
            chain.append(folder.id)
            current = folder.parentId
        }
        return chain.reversed()
    }

    /// Searches across all known folders (excluding [rootId]
    /// itself) matching [query] according to [scope].
    func searchFolders(_ query: String, scope: InventorySearchScope = .all) -> [InventoryFolderInfo] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty { return [] }
        switch scope {
        case .description, .creator:
            return []
        case .name:
            return folders.values
                .filter { $0.id != rootId && $0.name.localizedCaseInsensitiveContains(q) }
                .sorted(by: inventoryNameOrder)
        case .uuid:
            return folders.values
                .filter { $0.id != rootId && $0.id.uuidString.localizedCaseInsensitiveContains(q) }
                .sorted(by: inventoryNameOrder)
        case .all:
            return folders.values
                .filter {
                    $0.id != rootId && (
                        $0.name.localizedCaseInsensitiveContains(q) ||
                            $0.id.uuidString.localizedCaseInsensitiveContains(q)
                    )
                }
                .sorted(by: inventoryNameOrder)
        }
    }

    /// Evaluates whether [item] (or its resolved link target) matches
    /// [query] under [scope].
    func matchesSearchQuery(
        _ item: InventoryItemInfo,
        query: String,
        scope: InventorySearchScope = .all
    ) -> Bool {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty { return true }
        let resolved = resolveLinkedItem(item)
        let matchesName =
            item.name.localizedCaseInsensitiveContains(q) ||
            resolved.name.localizedCaseInsensitiveContains(q)
        let matchesDescription =
            item.description.localizedCaseInsensitiveContains(q) ||
            resolved.description.localizedCaseInsensitiveContains(q)
        let matchesCreator =
            item.creatorId.uuidString.localizedCaseInsensitiveContains(q) ||
            resolved.creatorId.uuidString.localizedCaseInsensitiveContains(q)
        let matchesUuid =
            item.id.uuidString.localizedCaseInsensitiveContains(q) ||
            resolved.id.uuidString.localizedCaseInsensitiveContains(q) ||
            (item.assetId?.uuidString.localizedCaseInsensitiveContains(q) ?? false) ||
            (resolved.assetId?.uuidString.localizedCaseInsensitiveContains(q) ?? false) ||
            matchesCreator
        switch scope {
        case .all:
            return matchesName || matchesDescription || matchesUuid
        case .name:
            return matchesName
        case .description:
            return matchesDescription
        case .creator:
            return matchesCreator
        case .uuid:
            return matchesUuid
        }
    }

    /// Searches across all loaded items in all loaded folders
    /// matching [query] under [scope] (name, description, creator, or UUID).
    func searchItems(_ query: String, scope: InventorySearchScope = .all) -> [InventoryItemInfo] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty { return [] }
        var seen = Set<UUID>()
        var matches: [InventoryItemInfo] = []
        for folderItems in items.values {
            for item in folderItems {
                if matchesSearchQuery(item, query: q, scope: scope) &&
                    seen.insert(item.id).inserted {
                    matches.append(item)
                }
            }
        }
        return matches.sorted(by: inventoryNameOrder)
    }

    /// Eligible destination folders when moving an item or folder:
    /// excludes Trash and Current Outfit and their descendants
    /// (use "Move to Trash" explicitly for trashing; COF is
    /// never a raw move destination, PR #609), and when moving
    /// [movingFolderId], excludes that folder and its
    /// descendants to prevent cycles.
    func eligibleMoveTargets(
        movingFolderId: UUID? = nil,
        activeMarketplaceVersionFolderIds: Set<UUID> = []
    ) -> [InventoryFolderInfo] {
        let excludedTrash = trashFolderId().map { subtreeFolderIds($0) } ?? []
        let excludedCof = currentOutfitFolderId().map { subtreeFolderIds($0) } ?? []
        let excludedMoving = movingFolderId.map { subtreeFolderIds($0) } ?? []
        var keyed: [(folder: InventoryFolderInfo, isRootRank: Int, sortKey: String)] = []
        keyed.reserveCapacity(folders.count)
        for candidate in folders.values {
            if excludedTrash.contains(candidate.id) || excludedCof.contains(candidate.id)
                || excludedMoving.contains(candidate.id) {
                continue
            }
            if let movingFolderId,
               !isValidMarketplaceMove(
                   folderId: movingFolderId,
                   destinationParentId: candidate.id,
                   activeVersionFolderIds: activeMarketplaceVersionFolderIds
               ) {
                continue
            }
            keyed.append((
                folder: candidate,
                isRootRank: candidate.id == rootId ? 0 : 1,
                sortKey: folderBreadcrumb(candidate.id).lowercased()
            ))
        }
        keyed.sort { lhs, rhs in
            if lhs.isRootRank != rhs.isRootRank { return lhs.isRootRank < rhs.isRootRank }
            return lhs.sortKey < rhs.sortKey
        }
        return keyed.map(\.folder)
    }

    // MARK: Inventory consistency rules (Android PR #22 mirror, cycle 179)

    /// The zero UUID — never a real folder id. The trunk's
    /// AisClient rejects a created id that is blank or equals
    /// the parent (PR #22); the zero UUID is the same class of
    /// non-id on the shell side, where ids are Foundation UUIDs
    /// and "blank" cannot occur.
    static let zeroUUID = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!

    /// True when [id] is a real server-assigned folder id for a
    /// folder created under [parentId]: present, not the zero
    /// UUID, and different from the parent. Mirrors the trunk
    /// AisClient.createFolder check (PR #22: a blank or
    /// parent-equal created id throws AisHttpException). The
    /// bridge applies this to the id the base hands back before
    /// reporting create success.
    static func isValidCreatedFolderId(_ id: UUID?, parentId: UUID) -> Bool {
        guard let id else { return false }
        return id != zeroUUID && id != parentId
    }

    /// The stale-descendant purge set for a folder refresh
    /// (trunk ViewerSession PR #22): the locally-known
    /// descendants of [refreshedParent] that the server reply
    /// did NOT carry. The caller drops these folders, their
    /// cached items, and their `loaded` entries — the reply is
    /// authoritative for the refreshed subtree, so anything it
    /// omits is gone, not merely unfetched.
    ///
    /// The shell cannot feed this today: the base files the
    /// reply into its own model and the snapshot only sees the
    /// filed state (BF-179-1 — the base must purge in
    /// applyFetchReply). This is the testable spec of the rule,
    /// so the base landing and the shell agree on the set.
    func staleDescendantIds(under refreshedParent: UUID, serverFolderIds: Set<UUID>) -> Set<UUID> {
        subtreeFolderIds(refreshedParent).subtracting([refreshedParent]).subtracting(serverFolderIds)
    }
}

/// Per-session incremental builder for `InventorySnapshot`.
///
/// Caches parsed `UUID` values (bounded to `maxUuidCacheEntries`), reuses
/// unchanged `InventoryFolderInfo` entries and `[InventoryItemInfo]` arrays
/// across emissions, and updates `childrenByParent`, `itemById`, and system
/// folder caches incrementally for only the folders that changed.
final class InventorySnapshotBridge {
    static let defaultMaxUuidCacheEntries = 65_536

    private let maxUuidCacheEntries: Int
    private var uuidCache: [String: UUID] = [:]
    private var folders: [UUID: InventoryFolderInfo] = [:]
    private var items: [UUID: [InventoryItemInfo]] = [:]
    private var childrenByParent: [UUID: [InventoryFolderInfo]] = [:]
    private var itemById: [UUID: InventoryItemInfo] = [:]
    private var cachedTrashFolderId: UUID?
    private var cachedCurrentOutfitFolderId: UUID?
    private var cachedMyOutfitsFolderId: UUID?
    private var cachedInboxFolderId: UUID?
    private var cachedOutboxFolderId: UUID?
    private var cachedMarketplaceListingsFolderId: UUID?
    private var cachedMarketplaceStockFolderIds: Set<UUID> = []
    private var cachedMarketplaceVersionFolderIds: Set<UUID> = []

    #if canImport(linkpoint_base)
        private var previousKotlinFolders: [UUID: InventoryFolder] = [:]
        private var previousRawItemsByFolder: [UUID: AnyObject] = [:]
        private var previousKotlinItemsByFolder: [UUID: [InventoryItem]] = [:]
    #endif

    init(maxUuidCacheEntries: Int = InventorySnapshotBridge.defaultMaxUuidCacheEntries) {
        self.maxUuidCacheEntries = max(0, maxUuidCacheEntries)
    }

    var cachedUUIDCount: Int {
        uuidCache.count
    }

    /// Resets all cached UUID parses, converted folder/item slices, and
    /// incremental indexes on disconnect, reconnect, or logout.
    func reset() {
        uuidCache.removeAll(keepingCapacity: false)
        folders.removeAll(keepingCapacity: false)
        items.removeAll(keepingCapacity: false)
        childrenByParent.removeAll(keepingCapacity: false)
        itemById.removeAll(keepingCapacity: false)
        cachedTrashFolderId = nil
        cachedCurrentOutfitFolderId = nil
        cachedMyOutfitsFolderId = nil
        cachedInboxFolderId = nil
        cachedOutboxFolderId = nil
        cachedMarketplaceListingsFolderId = nil
        cachedMarketplaceStockFolderIds.removeAll(keepingCapacity: false)
        cachedMarketplaceVersionFolderIds.removeAll(keepingCapacity: false)
        #if canImport(linkpoint_base)
            previousKotlinFolders.removeAll(keepingCapacity: false)
            previousRawItemsByFolder.removeAll(keepingCapacity: false)
            previousKotlinItemsByFolder.removeAll(keepingCapacity: false)
        #endif
    }

    /// Parses a UUID string using the bounded per-session cache so repeated
    /// folder, creator, owner, and group UUIDs parse once per session.
    func parseUUID(_ raw: String) -> UUID? {
        if let cached = uuidCache[raw] {
            return cached
        }
        guard let parsed = UUID(uuidString: raw) else { return nil }
        if uuidCache.count < maxUuidCacheEntries {
            uuidCache[raw] = parsed
        }
        return parsed
    }

    /// Incrementally applies a pure-Swift folder/item state against the
    /// previous converted state, reusing unchanged folder slices and updating
    /// `childrenByParent`, `itemById`, and system folder caches only for
    /// changed folders.
    func apply(
        rootId: UUID?,
        folders incomingFolders: [UUID: InventoryFolderInfo],
        items incomingItems: [UUID: [InventoryItemInfo]],
        loaded: Set<UUID>
    ) -> InventorySnapshot {
        applyFolderDelta(incomingFolders)
        applyItemDelta(incomingItems)
        return InventorySnapshot(
            rootId: rootId,
            folders: folders,
            items: items,
            loaded: loaded,
            childrenByParent: childrenByParent,
            cachedTrashFolderId: cachedTrashFolderId,
            cachedCurrentOutfitFolderId: cachedCurrentOutfitFolderId,
            cachedMyOutfitsFolderId: cachedMyOutfitsFolderId,
            cachedInboxFolderId: cachedInboxFolderId,
            cachedOutboxFolderId: cachedOutboxFolderId,
            cachedMarketplaceListingsFolderId: cachedMarketplaceListingsFolderId,
            cachedMarketplaceStockFolderIds: cachedMarketplaceStockFolderIds,
            cachedMarketplaceVersionFolderIds: cachedMarketplaceVersionFolderIds,
            itemById: itemById
        )
    }

    #if canImport(linkpoint_base)
        /// Incrementally converts a live `linkpoint_base.InventoryState` into an
        /// `InventorySnapshot`, reusing unchanged folder/item conversions and
        /// caching parsed UUID strings across emissions.
        func convert(_ base: InventoryState) -> InventorySnapshot {
            let rootId = base.rootId.flatMap { parseUUID("\($0)") }

            var nextFolders: [UUID: InventoryFolderInfo] = [:]
            nextFolders.reserveCapacity(base.folders.count)
            var nextKotlinFolders: [UUID: InventoryFolder] = [:]
            nextKotlinFolders.reserveCapacity(base.folders.count)
            for (key, folder) in base.folders {
                guard let id = parseUUID("\(key)") else { continue }
                nextKotlinFolders[id] = folder
                if let prevKotlin = previousKotlinFolders[id],
                   prevKotlin === folder,
                   let prevConverted = folders[id] {
                    nextFolders[id] = prevConverted
                } else {
                    let converted = InventoryFolderInfo(
                        id: id,
                        parentId: folder.parentId.flatMap { parseUUID("\($0)") },
                        name: folder.name,
                        typeDefault: Int(folder.typeDefault),
                        version: Int(folder.version)
                    )
                    if let prevConverted = folders[id], prevConverted == converted {
                        nextFolders[id] = prevConverted
                    } else {
                        nextFolders[id] = converted
                    }
                }
            }
            previousKotlinFolders = nextKotlinFolders

            var nextItems: [UUID: [InventoryItemInfo]] = [:]
            nextItems.reserveCapacity(base.items.count)
            var nextRawItems: [UUID: AnyObject] = [:]
            nextRawItems.reserveCapacity(base.items.count)
            var nextKotlinItems: [UUID: [InventoryItem]] = [:]
            nextKotlinItems.reserveCapacity(base.items.count)
            for (key, list) in base.items {
                guard let folderId = parseUUID("\(key)") else { continue }
                let rawObj = list as AnyObject
                nextRawItems[folderId] = rawObj
                nextKotlinItems[folderId] = list
                if let prevRaw = previousRawItemsByFolder[folderId],
                   prevRaw === rawObj,
                   let prevConverted = items[folderId] {
                    nextItems[folderId] = prevConverted
                } else if let prevKotlinList = previousKotlinItemsByFolder[folderId],
                          prevKotlinList.count == list.count,
                          zip(prevKotlinList, list).allSatisfy({ $0 === $1 }),
                          let prevConverted = items[folderId] {
                    nextItems[folderId] = prevConverted
                } else {
                    let converted = convertKotlinItems(list, folderId: folderId)
                    if let prevConverted = items[folderId], prevConverted == converted {
                        nextItems[folderId] = prevConverted
                    } else {
                        nextItems[folderId] = converted
                    }
                }
            }
            previousRawItemsByFolder = nextRawItems
            previousKotlinItemsByFolder = nextKotlinItems

            var loaded = Set<UUID>()
            loaded.reserveCapacity(base.loaded.count)
            for rawId in base.loaded {
                if let uuid = parseUUID("\(rawId)") {
                    loaded.insert(uuid)
                }
            }

            return apply(
                rootId: rootId,
                folders: nextFolders,
                items: nextItems,
                loaded: loaded
            )
        }

        private func convertKotlinItems(
            _ list: [InventoryItem],
            folderId: UUID
        ) -> [InventoryItemInfo] {
            var converted: [InventoryItemInfo] = []
            converted.reserveCapacity(list.count)
            for item in list {
                guard let id = parseUUID("\(item.id)") else { continue }
                converted.append(InventoryItemInfo(
                    id: id,
                    parentId: folderId,
                    name: item.name,
                    assetType: Int(item.assetType),
                    description: item.description_,
                    assetId: item.assetId.flatMap { parseUUID("\($0)") },
                    invType: Int(item.invType),
                    flags: Int(item.flags),
                    creatorId: parseUUID("\(item.creatorId)") ?? InventoryStreaming.nullUuid,
                    ownerId: parseUUID("\(item.ownerId)") ?? InventoryStreaming.nullUuid,
                    groupId: parseUUID("\(item.groupId)") ?? InventoryStreaming.nullUuid,
                    groupOwned: item.groupOwned,
                    baseMask: UInt32(bitPattern: item.baseMask),
                    ownerMask: UInt32(bitPattern: item.ownerMask),
                    groupMask: UInt32(bitPattern: item.groupMask),
                    everyoneMask: UInt32(bitPattern: item.everyoneMask),
                    nextOwnerMask: UInt32(bitPattern: item.nextOwnerMask),
                    saleType: Int(item.saleType),
                    salePrice: Int(item.salePrice),
                    creationDate: item.creationDate
                ))
            }
            return converted
        }
    #endif

    // MARK: - Incremental Index Maintenance

    private func applyFolderDelta(_ incoming: [UUID: InventoryFolderInfo]) {
        var needsTrashRecompute = false
        var needsCurrentOutfitRecompute = false
        var needsMyOutfitsRecompute = false
        var needsInboxRecompute = false
        var needsOutboxRecompute = false
        var needsMarketplaceListingsRecompute = false

        // 1. Remove deleted folders.
        if !folders.isEmpty {
            var removedIds: [UUID] = []
            for id in folders.keys where incoming[id] == nil {
                removedIds.append(id)
            }
            for id in removedIds {
                if let old = folders.removeValue(forKey: id) {
                    removeChild(old)
                    if cachedTrashFolderId == id {
                        cachedTrashFolderId = nil
                        needsTrashRecompute = true
                    }
                    if cachedCurrentOutfitFolderId == id {
                        cachedCurrentOutfitFolderId = nil
                        needsCurrentOutfitRecompute = true
                    }
                    if cachedMyOutfitsFolderId == id {
                        cachedMyOutfitsFolderId = nil
                        needsMyOutfitsRecompute = true
                    }
                    if cachedInboxFolderId == id {
                        cachedInboxFolderId = nil
                        needsInboxRecompute = true
                    }
                    if cachedOutboxFolderId == id {
                        cachedOutboxFolderId = nil
                        needsOutboxRecompute = true
                    }
                    if cachedMarketplaceListingsFolderId == id {
                        cachedMarketplaceListingsFolderId = nil
                        needsMarketplaceListingsRecompute = true
                    }
                    cachedMarketplaceStockFolderIds.remove(id)
                    cachedMarketplaceVersionFolderIds.remove(id)
                }
            }
        }

        // 2. Insert added folders and update modified folders.
        for (id, incomingFolder) in incoming {
            if let existing = folders[id] {
                if existing == incomingFolder { continue }
                folders[id] = incomingFolder
                if existing.parentId == incomingFolder.parentId {
                    replaceChild(incomingFolder)
                } else {
                    removeChild(existing)
                    appendChild(incomingFolder)
                }
                if cachedTrashFolderId == id && incomingFolder.typeDefault != 14 {
                    cachedTrashFolderId = nil
                    needsTrashRecompute = true
                } else if cachedTrashFolderId == nil && incomingFolder.typeDefault == 14 {
                    cachedTrashFolderId = id
                }
                if cachedCurrentOutfitFolderId == id
                    && incomingFolder.typeDefault != AgentWearablesFoundationPolicy.ftCurrentOutfit {
                    cachedCurrentOutfitFolderId = nil
                    needsCurrentOutfitRecompute = true
                } else if cachedCurrentOutfitFolderId == nil
                    && incomingFolder.typeDefault == AgentWearablesFoundationPolicy.ftCurrentOutfit {
                    cachedCurrentOutfitFolderId = id
                }
                if cachedMyOutfitsFolderId == id
                    && incomingFolder.typeDefault != AgentWearablesFoundationPolicy.ftMyOutfits {
                    cachedMyOutfitsFolderId = nil
                    needsMyOutfitsRecompute = true
                } else if cachedMyOutfitsFolderId == nil
                    && incomingFolder.typeDefault == AgentWearablesFoundationPolicy.ftMyOutfits {
                    cachedMyOutfitsFolderId = id
                }
                if cachedInboxFolderId == id
                    && incomingFolder.typeDefault != MarketplaceFolderType.inbox {
                    cachedInboxFolderId = nil
                    needsInboxRecompute = true
                } else if cachedInboxFolderId == nil
                    && incomingFolder.typeDefault == MarketplaceFolderType.inbox {
                    cachedInboxFolderId = id
                }
                if cachedOutboxFolderId == id
                    && incomingFolder.typeDefault != InventoryTabsPolicy.ftOutbox {
                    cachedOutboxFolderId = nil
                    needsOutboxRecompute = true
                } else if cachedOutboxFolderId == nil
                    && incomingFolder.typeDefault == InventoryTabsPolicy.ftOutbox {
                    cachedOutboxFolderId = id
                }
                if cachedMarketplaceListingsFolderId == id
                    && incomingFolder.typeDefault != InventoryTabsPolicy.ftMarketplaceListings {
                    cachedMarketplaceListingsFolderId = nil
                    needsMarketplaceListingsRecompute = true
                } else if cachedMarketplaceListingsFolderId == nil
                    && incomingFolder.typeDefault == InventoryTabsPolicy.ftMarketplaceListings {
                    cachedMarketplaceListingsFolderId = id
                }
                if incomingFolder.typeDefault == InventoryTabsPolicy.ftMarketplaceStock {
                    cachedMarketplaceStockFolderIds.insert(id)
                } else {
                    cachedMarketplaceStockFolderIds.remove(id)
                }
                if incomingFolder.typeDefault == InventoryTabsPolicy.ftMarketplaceVersion {
                    cachedMarketplaceVersionFolderIds.insert(id)
                } else {
                    cachedMarketplaceVersionFolderIds.remove(id)
                }
            } else {
                folders[id] = incomingFolder
                appendChild(incomingFolder)
                if cachedTrashFolderId == nil && incomingFolder.typeDefault == 14 {
                    cachedTrashFolderId = id
                }
                if cachedCurrentOutfitFolderId == nil
                    && incomingFolder.typeDefault == AgentWearablesFoundationPolicy.ftCurrentOutfit {
                    cachedCurrentOutfitFolderId = id
                }
                if cachedMyOutfitsFolderId == nil
                    && incomingFolder.typeDefault == AgentWearablesFoundationPolicy.ftMyOutfits {
                    cachedMyOutfitsFolderId = id
                }
                if cachedInboxFolderId == nil
                    && incomingFolder.typeDefault == MarketplaceFolderType.inbox {
                    cachedInboxFolderId = id
                }
                if cachedOutboxFolderId == nil
                    && incomingFolder.typeDefault == InventoryTabsPolicy.ftOutbox {
                    cachedOutboxFolderId = id
                }
                if cachedMarketplaceListingsFolderId == nil
                    && incomingFolder.typeDefault == InventoryTabsPolicy.ftMarketplaceListings {
                    cachedMarketplaceListingsFolderId = id
                }
                if incomingFolder.typeDefault == InventoryTabsPolicy.ftMarketplaceStock {
                    cachedMarketplaceStockFolderIds.insert(id)
                }
                if incomingFolder.typeDefault == InventoryTabsPolicy.ftMarketplaceVersion {
                    cachedMarketplaceVersionFolderIds.insert(id)
                }
            }
        }

        if needsTrashRecompute && cachedTrashFolderId == nil {
            cachedTrashFolderId = folders.values.first { $0.typeDefault == 14 }?.id
        }
        if needsCurrentOutfitRecompute && cachedCurrentOutfitFolderId == nil {
            cachedCurrentOutfitFolderId = folders.values.first {
                $0.typeDefault == AgentWearablesFoundationPolicy.ftCurrentOutfit
            }?.id
        }
        if needsMyOutfitsRecompute && cachedMyOutfitsFolderId == nil {
            cachedMyOutfitsFolderId = folders.values.first {
                $0.typeDefault == AgentWearablesFoundationPolicy.ftMyOutfits
            }?.id
        }
        if needsInboxRecompute && cachedInboxFolderId == nil {
            cachedInboxFolderId = folders.values.first {
                $0.typeDefault == MarketplaceFolderType.inbox
            }?.id
        }
        if needsOutboxRecompute && cachedOutboxFolderId == nil {
            cachedOutboxFolderId = folders.values.first {
                $0.typeDefault == InventoryTabsPolicy.ftOutbox
            }?.id
        }
        if needsMarketplaceListingsRecompute && cachedMarketplaceListingsFolderId == nil {
            cachedMarketplaceListingsFolderId = folders.values.first {
                $0.typeDefault == InventoryTabsPolicy.ftMarketplaceListings
            }?.id
        }
    }

    private func applyItemDelta(_ incoming: [UUID: [InventoryItemInfo]]) {
        var removedFolderIds: [UUID] = []
        if !items.isEmpty {
            for folderId in items.keys where incoming[folderId] == nil {
                removedFolderIds.append(folderId)
            }
        }

        var changedFolders: [(folderId: UUID, oldList: [InventoryItemInfo]?, newList: [InventoryItemInfo])] = []
        for (folderId, incomingList) in incoming {
            if let existingList = items[folderId] {
                if Self.sharesIdenticalBuffer(existingList, incomingList) || existingList == incomingList {
                    continue
                }
                changedFolders.append((folderId: folderId, oldList: existingList, newList: incomingList))
            } else {
                changedFolders.append((folderId: folderId, oldList: nil, newList: incomingList))
            }
        }

        guard !removedFolderIds.isEmpty || !changedFolders.isEmpty else { return }

        // Phase 1: remove old items from removed/changed folders first so
        // cross-folder moves within a single emission cannot clobber the
        // destination folder's insertion in Phase 2.
        for folderId in removedFolderIds {
            if let oldList = items.removeValue(forKey: folderId) {
                for item in oldList where itemById[item.id]?.parentId == folderId {
                    itemById.removeValue(forKey: item.id)
                }
            }
        }
        for change in changedFolders {
            if let oldList = change.oldList {
                for item in oldList where itemById[item.id]?.parentId == change.folderId {
                    itemById.removeValue(forKey: item.id)
                }
            }
        }

        // Phase 2: apply new item lists and index their items.
        for change in changedFolders {
            items[change.folderId] = change.newList
            for item in change.newList {
                itemById[item.id] = item
            }
        }
    }

    private func appendChild(_ folder: InventoryFolderInfo) {
        guard let parentId = folder.parentId else { return }
        childrenByParent[parentId, default: []].append(folder)
    }

    private func removeChild(_ folder: InventoryFolderInfo) {
        guard let parentId = folder.parentId,
              var siblings = childrenByParent[parentId] else { return }
        siblings.removeAll { $0.id == folder.id }
        if siblings.isEmpty {
            childrenByParent.removeValue(forKey: parentId)
        } else {
            childrenByParent[parentId] = siblings
        }
    }

    private func replaceChild(_ folder: InventoryFolderInfo) {
        guard let parentId = folder.parentId else { return }
        if var siblings = childrenByParent[parentId],
           let idx = siblings.firstIndex(where: { $0.id == folder.id }) {
            siblings[idx] = folder
            childrenByParent[parentId] = siblings
        } else {
            childrenByParent[parentId, default: []].append(folder)
        }
    }

    /// O(1) fast path checking whether two Swift arrays share the exact same
    /// copy-on-write storage buffer (or are both empty).
    private static func sharesIdenticalBuffer(
        _ lhs: [InventoryItemInfo],
        _ rhs: [InventoryItemInfo]
    ) -> Bool {
        if lhs.count != rhs.count { return false }
        if lhs.isEmpty { return true }
        return lhs.withUnsafeBufferPointer { lBuf in
            rhs.withUnsafeBufferPointer { rBuf in
                lBuf.baseAddress != nil && lBuf.baseAddress == rBuf.baseAddress
            }
        }
    }
}

/// Deterministic folder/item ordering: lowercase name first
/// (the trunk's `sortedBy { it.name.lowercase() }`), with the id
/// as tie-break. D83-1: the trunk's stable sort keeps insertion
/// order on ties; the iOS snapshot has no insertion order after
/// the Kotlin-map round-trip, so the id tie-break keeps the list
/// stable across re-reads instead of flickering.
private func inventoryNameOrder<T>(_ a: T, _ b: T) -> Bool where T: InventoryNamed {
    let an = a.inventoryName.lowercased()
    let bn = b.inventoryName.lowercased()
    if an != bn { return an < bn }
    return a.inventoryId.uuidString < b.inventoryId.uuidString
}

private protocol InventoryNamed {
    var inventoryName: String { get }
    var inventoryId: UUID { get }
}

extension InventoryFolderInfo: InventoryNamed {
    var inventoryName: String { name }
    var inventoryId: UUID { id }
}

extension InventoryItemInfo: InventoryNamed {
    var inventoryName: String { name }
    var inventoryId: UUID { id }
}

// MARK: - Inventory action logic (trunk InventoryActionLogic.kt, verbatim)

/// One organisation target: a folder or an item.
enum InventoryTarget: Identifiable, Equatable, Sendable {
    case folder(InventoryFolderInfo)
    case item(InventoryItemInfo)

    var id: UUID {
        switch self {
        case .folder(let folder): return folder.id
        case .item(let item): return item.id
        }
    }

    var name: String {
        switch self {
        case .folder(let folder): return folder.name
        case .item(let item): return item.name
        }
    }
}

enum InventoryPrimaryTapDecision {
    case openLandmarkTeleportConfirm
    case openNotecardReader
    case openTexturePreview
    case openActionSheet
}

struct InventoryClipboardItem: Equatable, Hashable, Sendable {
    let itemId: UUID
    let assetType: Int
    let invType: Int
    let name: String
    let description: String
    let canOwnerCopy: Bool
    let assetId: UUID?

    init(
        itemId: UUID,
        assetType: Int,
        invType: Int,
        name: String,
        description: String,
        canOwnerCopy: Bool,
        assetId: UUID? = nil
    ) {
        self.itemId = itemId
        self.assetType = assetType
        self.invType = invType
        self.name = name
        self.description = description
        self.canOwnerCopy = canOwnerCopy
        self.assetId = assetId
    }

    init(item: InventoryItemInfo) {
        self.itemId = item.id
        self.assetType = item.assetType
        self.invType = item.invType
        self.name = item.name
        self.description = item.description
        self.canOwnerCopy = item.canOwnerCopy
        self.assetId = item.assetId
    }

    var isLink: Bool {
        assetType == WearableResolutionPolicy.assetLink
            || assetType == WearableResolutionPolicy.assetLinkFolder
    }

    /// Duplication via `copyInventoryItem` is allowed only when the owner has
    /// copy permission and the copied entry is not an inventory link.
    var canPasteCopy: Bool {
        canOwnerCopy && !isLink
    }
}

struct InventoryPasteLinkPayload: Equatable, Sendable {
    let targetId: UUID
    let assetType: Int
    let invType: Int
    let name: String
    let description: String
}

struct InventoryRestoreDestination: Equatable, Sendable {
    let folderId: UUID
    let folderName: String
}

struct InventoryActionCapabilities: Equatable {
    let isProtectedSystemFolder: Bool
    let isTrashRootFolder: Bool
    let canCreateSubfolder: Bool
    let canCreateItems: Bool
    let canRename: Bool
    let canMove: Bool
    let canMoveToTrash: Bool
    let canDeletePermanentlyWithConfirm: Bool
    let canEmptyTrashWithConfirm: Bool
    let canWearOrAttach: Bool
    let canRezInWorld: Bool
    let canToggleGestureActive: Bool
    let canCopy: Bool
    let canPaste: Bool
    let canPasteAsLink: Bool
    let canRestoreFromTrash: Bool
}

struct InventoryVisibleEntries: Equatable {
    let isGlobalSearch: Bool
    let folders: [InventoryFolderInfo]
    let items: [InventoryItemInfo]
}

/// Pure, testable UI rules for `InventoryView` search, primary
/// item taps, and long-press organisation actions (trunk
/// InventoryActionLogic.kt — ported verbatim, including the label
/// strings, which differ from GroupChat.swift's assetTypeLabel:
/// "Calling card" / "Body part" here vs "Calling Card" /
/// "Body Part" there, and the default "Item (\(type))" here vs
/// "Item" there — D83-2, each kept verbatim from its own trunk
/// source; unifying them would change a user-visible string).
enum InventoryActionLogic {
    static let assetTexture = 0
    static let assetSound = 1
    static let assetCallingCard = 2
    static let assetLandmark = 3
    static let assetClothing = 5
    static let assetObject = 6
    static let assetNotecard = 7
    static let assetScript = 10
    static let assetBodyPart = 13
    static let assetAnimation = 20
    static let assetGesture = 21
    static let assetMesh = 49
    static let assetSettings = 56
    static let assetMaterial = 57

    static func assetTypeLabel(_ type: Int) -> String {
        switch type {
        case assetTexture: return "Texture"
        case 1: return "Sound"
        case 2: return "Calling card"
        case assetLandmark: return "Landmark"
        case assetClothing: return "Clothing"
        case assetObject: return "Object"
        case assetNotecard: return "Notecard"
        case 10: return "Script"
        case assetBodyPart: return "Body part"
        case assetAnimation: return "Animation"
        case assetGesture: return "Gesture"
        case 49: return "Mesh"
        case 56: return "Settings"
        default: return "Item (\(type))"
        }
    }

    /// Resolves visible folders and items:
    /// - When [query] is blank, shows the direct children and
    ///   items of [currentFolderId].
    /// - When [query] is non-blank, searches across ALL loaded
    ///   folders and items in [state].
    static func resolveVisibleEntries(
        state: InventorySnapshot,
        currentFolderId: UUID,
        query: String,
        searchScope: InventorySearchScope = .all
    ) -> InventoryVisibleEntries {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return InventoryVisibleEntries(
                isGlobalSearch: false,
                folders: state.children(of: currentFolderId),
                items: state.items[currentFolderId] ?? []
            )
        }
        return InventoryVisibleEntries(
            isGlobalSearch: true,
            folders: state.searchFolders(trimmed, scope: searchScope),
            items: state.searchItems(trimmed, scope: searchScope)
        )
    }

    /// Primary single-tap behaviour on an [InventoryItemInfo].
    static func primaryTapDecision(_ item: InventoryItemInfo) -> InventoryPrimaryTapDecision {
        switch item.assetType {
        case assetLandmark: return .openLandmarkTeleportConfirm
        case assetNotecard: return .openNotecardReader
        case assetTexture: return .openTexturePreview
        default: return .openActionSheet
        }
    }

    /// Computes which organisation actions are permitted for
    /// [target]:
    /// - Protected system folders (`typeDefault != -1` or
    ///   `rootId`) can NEVER be renamed, moved, or deleted.
    /// - Deleting user folders or items moves them to Trash first
    ///   when Trash exists and they are not already in Trash;
    ///   permanent deletion is only offered (with confirmation)
    ///   once in Trash or when the grid has no Trash folder.
    static func capabilitiesFor(
        state: InventorySnapshot,
        target: InventoryTarget,
        clipboard: InventoryClipboardItem? = nil,
        activeMarketplaceVersionFolderIds: Set<UUID> = [],
        isReadOnly: Bool = false,
        activeWornItemIds: Set<UUID> = []
    ) -> InventoryActionCapabilities {
        let trashId = state.trashFolderId()
        switch target {
        case .folder(let folder):
            let protectedFolder = state.isProtectedFolder(folder.id)
                || state.isMarketplaceProtectedFolder(
                    folder.id,
                    activeVersionFolderIds: activeMarketplaceVersionFolderIds
                )
            let isTrashRoot = folder.typeDefault == 14 || (trashId != nil && folder.id == trashId)
            let inTrash = state.isFolderInTrash(folder.id)
            let inCurrentOutfit = state.isCurrentOutfitFolder(folder.id)
            let hasWornDescendant = state.hasWornDescendant(
                folder.id, activeWornItemIds: activeWornItemIds
            )
            let isWritableFolder = !isTrashRoot && !inTrash && !inCurrentOutfit
            let canReceivePaste = isWritableFolder
            let canPaste = canReceivePaste && (clipboard?.canPasteCopy ?? false)
            let canPasteAsLink = canReceivePaste
                && resolvePasteLinkTarget(state: state, clipboard: clipboard) != nil
            let canRestoreFromTrash = inTrash && !isTrashRoot && !protectedFolder && !inCurrentOutfit
            return InventoryActionCapabilities(
                isProtectedSystemFolder: protectedFolder,
                isTrashRootFolder: isTrashRoot,
                canCreateSubfolder: isWritableFolder,
                canCreateItems: isWritableFolder && !isReadOnly,
                canRename: !protectedFolder && !inCurrentOutfit,
                canMove: !protectedFolder && !inCurrentOutfit,
                canMoveToTrash: !protectedFolder && !inCurrentOutfit && trashId != nil && !inTrash && !isTrashRoot,
                canDeletePermanentlyWithConfirm: !protectedFolder && !inCurrentOutfit && !hasWornDescendant && (inTrash || trashId == nil),
                canEmptyTrashWithConfirm: isTrashRoot && !hasWornDescendant,
                canWearOrAttach: false,
                canRezInWorld: false,
                canToggleGestureActive: false,
                canCopy: false,
                canPaste: canPaste,
                canPasteAsLink: canPasteAsLink,
                canRestoreFromTrash: canRestoreFromTrash
            )
        case .item(let item):
            let inTrash = state.isItemInTrash(item)
            let inCurrentOutfit = state.isItemInCurrentOutfit(item)
            let isActivelyWorn = activeWornItemIds.contains(item.id)
            // Trashed items (and links resolving into Trash)
            // lose use actions; COF items keep them so
            // take-off/detach stays available (PR #609).
            let canUseItemActions = !inTrash
                && !state.isItemInTrash(state.resolveLinkedItem(item))
            let canWearOrAttach = canUseItemActions
                && (item.assetType == assetClothing
                    || item.assetType == assetBodyPart
                    || item.assetType == assetObject)
            let canRezInWorld = canUseItemActions && item.assetType == assetObject
            let canToggleGestureActive = canUseItemActions && item.assetType == assetGesture
            let parentWritable = !inCurrentOutfit
                && (trashId == nil || !state.isInSubtree(item.parentId, trashId!))
            return InventoryActionCapabilities(
                isProtectedSystemFolder: false,
                isTrashRootFolder: false,
                canCreateSubfolder: parentWritable,
                canCreateItems: parentWritable && !isReadOnly,
                canRename: !inCurrentOutfit,
                canMove: !inCurrentOutfit,
                canMoveToTrash: !inCurrentOutfit && trashId != nil && !inTrash,
                canDeletePermanentlyWithConfirm: !inCurrentOutfit && !isActivelyWorn && (inTrash || trashId == nil),
                canEmptyTrashWithConfirm: false,
                canWearOrAttach: canWearOrAttach,
                canRezInWorld: canRezInWorld,
                canToggleGestureActive: canToggleGestureActive,
                canCopy: !inTrash && !inCurrentOutfit,
                canPaste: false,
                canPasteAsLink: false,
                canRestoreFromTrash: inTrash && !inCurrentOutfit
            )
        }
    }

    /// Resolves the `AT_LINK` payload for pasting [clipboard] as an inventory
    /// link. Unwraps any existing `AT_LINK` chain via
    /// `InventorySnapshot.linkTargetId(_:)` so links always point to the
    /// original item UUID, and rejects `AT_LINK_FOLDER`, cycles, and null UUIDs.
    static func resolvePasteLinkTarget(
        state: InventorySnapshot,
        clipboard: InventoryClipboardItem?
    ) -> InventoryPasteLinkPayload? {
        guard let clipboard else { return nil }
        if clipboard.assetType == WearableResolutionPolicy.assetLinkFolder {
            return nil
        }

        let targetId: UUID
        let resolvedInvType: Int
        if clipboard.assetType == WearableResolutionPolicy.assetLink {
            if let loadedItem = state.findItem(id: clipboard.itemId) {
                let unwrappedId = state.linkTargetId(loadedItem)
                guard unwrappedId != loadedItem.id,
                      unwrappedId != InventoryStreaming.nullUuid else {
                    return nil
                }
                if let resolvedItem = state.findItem(id: unwrappedId) {
                    guard !resolvedItem.isLink else { return nil }
                    resolvedInvType = resolvedItem.invType
                } else {
                    resolvedInvType = clipboard.invType
                }
                targetId = unwrappedId
            } else if let assetId = clipboard.assetId,
                      assetId != clipboard.itemId,
                      assetId != InventoryStreaming.nullUuid {
                if let targetItem = state.findItem(id: assetId) {
                    let unwrappedId = state.linkTargetId(targetItem)
                    guard unwrappedId != InventoryStreaming.nullUuid else { return nil }
                    if let resolvedItem = state.findItem(id: unwrappedId) {
                        guard !resolvedItem.isLink else { return nil }
                        resolvedInvType = resolvedItem.invType
                    } else {
                        guard !targetItem.isLink || unwrappedId != targetItem.id else { return nil }
                        resolvedInvType = targetItem.invType
                    }
                    targetId = unwrappedId
                } else {
                    targetId = assetId
                    resolvedInvType = clipboard.invType
                }
            } else {
                return nil
            }
        } else {
            guard clipboard.itemId != InventoryStreaming.nullUuid else { return nil }
            targetId = clipboard.itemId
            resolvedInvType = clipboard.invType
        }

        return InventoryPasteLinkPayload(
            targetId: targetId,
            assetType: WearableResolutionPolicy.assetLink,
            invType: resolvedInvType,
            name: clipboard.name,
            description: clipboard.description
        )
    }

    /// Toolbar gate for Paste inside [currentFolderId]: blocked in Trash,
    /// Current Outfit, global search, and Recent views, and enabled only when
    /// the clipboard item is copyable and not a link.
    static func canPasteInCurrentFolder(
        state: InventorySnapshot,
        currentFolderId: UUID,
        isGlobalSearch: Bool,
        isRecentView: Bool,
        clipboard: InventoryClipboardItem?
    ) -> Bool {
        canShowCreationControls(
            state: state,
            currentFolderId: currentFolderId,
            isGlobalSearch: isGlobalSearch,
            isRecentView: isRecentView
        ) && (clipboard?.canPasteCopy ?? false)
    }

    /// Toolbar gate for Paste as Link inside [currentFolderId]: blocked in
    /// Trash, Current Outfit, global search, and Recent views, and enabled
    /// whenever the clipboard resolves to a valid non-link target UUID.
    static func canPasteAsLinkInCurrentFolder(
        state: InventorySnapshot,
        currentFolderId: UUID,
        isGlobalSearch: Bool,
        isRecentView: Bool,
        clipboard: InventoryClipboardItem?
    ) -> Bool {
        canShowCreationControls(
            state: state,
            currentFolderId: currentFolderId,
            isGlobalSearch: isGlobalSearch,
            isRecentView: isRecentView
        ) && resolvePasteLinkTarget(state: state, clipboard: clipboard) != nil
    }

    /// Multi-item form of the Paste toolbar gate: enabled when
    /// any clipboard entry may paste-copy into the current folder.
    static func canPasteInCurrentFolder(
        state: InventorySnapshot,
        currentFolderId: UUID,
        isGlobalSearch: Bool,
        isRecentView: Bool,
        clipboard: [InventoryClipboardItem]
    ) -> Bool {
        canShowCreationControls(
            state: state,
            currentFolderId: currentFolderId,
            isGlobalSearch: isGlobalSearch,
            isRecentView: isRecentView
        ) && canPasteAny(
            state: state, folderId: currentFolderId, clipboard: clipboard
        )
    }

    /// Multi-item form of the Paste as Link toolbar gate:
    /// enabled when any clipboard entry resolves to a link target.
    static func canPasteAsLinkInCurrentFolder(
        state: InventorySnapshot,
        currentFolderId: UUID,
        isGlobalSearch: Bool,
        isRecentView: Bool,
        clipboard: [InventoryClipboardItem]
    ) -> Bool {
        canShowCreationControls(
            state: state,
            currentFolderId: currentFolderId,
            isGlobalSearch: isGlobalSearch,
            isRecentView: isRecentView
        ) && canPasteAsLinkAny(
            state: state, folderId: currentFolderId, clipboard: clipboard
        )
    }

    // MARK: - Multi-item clipboard (Android 18c1a841, cycle 755)

    /// Captures a multi-selection into clipboard entries, in selection
    /// order: items in Trash or Current Outfit are skipped (the same
    /// gate as the single-item Copy capability) and duplicate item ids
    /// collapse to their first occurrence, so pasting never duplicates
    /// an entry selected twice through overlapping views. Folders are
    /// not clipboard entries; callers pass only the selected items.
    /// iOS parameters: touch multi-select in the single inventory
    /// window; the entries are session-only, never persisted.
    static func captureSelection(
        state: InventorySnapshot,
        items: [InventoryItemInfo]
    ) -> [InventoryClipboardItem] {
        var seen: Set<UUID> = []
        return items
            .filter { !state.isItemInTrash($0) && !state.isItemInCurrentOutfit($0) }
            .filter { seen.insert($0.id).inserted }
            .map { InventoryClipboardItem(item: $0) }
    }

    /// A folder may receive a paste only when it exists and is outside
    /// Trash (root included) and Current Outfit -- the same gate the
    /// single-item folder capabilities apply. (Android also excludes
    /// the Library; the iOS snapshot has no library-folder helper and
    /// its single-item paste has no such gate, so none is invented.)
    static func canReceivePaste(
        state: InventorySnapshot,
        folderId: UUID
    ) -> Bool {
        guard let folder = state.folders[folderId] else { return false }
        let trashId = state.trashFolderId()
        let isTrashRoot = folder.typeDefault == 14
            || (trashId != nil && folderId == trashId)
        return !isTrashRoot
            && !state.isFolderInTrash(folderId)
            && !state.isCurrentOutfitFolder(folderId)
    }

    /// True when at least one clipboard entry may paste-copy into
    /// [folderId].
    static func canPasteAny(
        state: InventorySnapshot,
        folderId: UUID,
        clipboard: [InventoryClipboardItem]
    ) -> Bool {
        !pasteCopyEntries(state: state, folderId: folderId, clipboard: clipboard).isEmpty
    }

    /// The entries a Paste into [folderId] would copy: owner-copyable
    /// non-links only, in clipboard order. Empty when the folder
    /// cannot receive a paste at all, so callers can iterate the
    /// result directly.
    static func pasteCopyEntries(
        state: InventorySnapshot,
        folderId: UUID,
        clipboard: [InventoryClipboardItem]
    ) -> [InventoryClipboardItem] {
        guard canReceivePaste(state: state, folderId: folderId) else { return [] }
        return clipboard.filter { $0.canPasteCopy }
    }

    /// True when at least one clipboard entry may paste as a link into
    /// [folderId].
    static func canPasteAsLinkAny(
        state: InventorySnapshot,
        folderId: UUID,
        clipboard: [InventoryClipboardItem]
    ) -> Bool {
        !pasteLinkPayloads(state: state, folderId: folderId, clipboard: clipboard).isEmpty
    }

    /// The link payloads a Paste as Link into [folderId] would create,
    /// in clipboard order. Entries that cannot resolve (folder links,
    /// degenerate targets) are skipped, and payloads dedupe by target
    /// id: copying both an item and a link to it creates one link, not
    /// two. Empty when the folder cannot receive a paste at all.
    static func pasteLinkPayloads(
        state: InventorySnapshot,
        folderId: UUID,
        clipboard: [InventoryClipboardItem]
    ) -> [InventoryPasteLinkPayload] {
        guard canReceivePaste(state: state, folderId: folderId) else { return [] }
        var seen: Set<UUID> = []
        return clipboard
            .compactMap { resolvePasteLinkTarget(state: state, clipboard: $0) }
            .filter { seen.insert($0.targetId).inserted }
    }

    /// Clipboard after [deletedItemIds] are deleted: only the deleted
    /// entries drop out, the rest stay pasteable (unlike the
    /// single-item clipboard, which cleared outright).
    static func pruneOnItemsDeleted(
        clipboard: [InventoryClipboardItem],
        deletedItemIds: [UUID]
    ) -> [InventoryClipboardItem] {
        let deleted = Set(deletedItemIds)
        return clipboard.filter { !deleted.contains($0.itemId) }
    }

    /// Clipboard after [deletedFolderId] is deleted: entries whose
    /// item lived in that folder's subtree (checked against the
    /// pre-delete [state]) drop out, the rest stay pasteable.
    static func pruneOnFolderDeleted(
        state: InventorySnapshot,
        clipboard: [InventoryClipboardItem],
        deletedFolderId: UUID
    ) -> [InventoryClipboardItem] {
        clipboard.filter { entry in
            guard let item = state.findItem(id: entry.itemId) else { return true }
            return !state.isInSubtree(item.parentId, deletedFolderId)
        }
    }

    /// Maps a Second Life item `assetType` to its default system folder
    /// `typeDefault` (matching Firestorm `LLFolderType::assetTypeToFolderType`
    /// and `CommerceInventoryStore.uploadFolderId(forTypeDefault:)`).
    static func defaultRestoreFolderType(forAssetType assetType: Int) -> Int? {
        switch assetType {
        case assetTexture: return 0
        case assetSound: return 1
        case assetCallingCard: return 2
        case assetLandmark: return 3
        case assetClothing: return 5
        case assetObject: return 6
        case assetNotecard: return 7
        case assetScript: return 10
        case assetBodyPart: return 13
        case assetAnimation: return 20
        case assetGesture: return 21
        case assetMesh: return 6
        case assetSettings: return 56
        case assetMaterial: return 57
        default: return nil
        }
    }

    /// Resolves the restore destination folder for a trashed item or
    /// non-root trashed folder (matching Firestorm `LLItemBridge::restoreItem`
    /// and `LLFolderBridge::restoreItem`). Falls back to `rootId` when the
    /// default system folder is missing, and returns `nil` when [target] is
    /// not eligible for Trash restore.
    static func resolveRestoreDestination(
        state: InventorySnapshot,
        target: InventoryTarget
    ) -> InventoryRestoreDestination? {
        guard capabilitiesFor(state: state, target: target).canRestoreFromTrash else {
            return nil
        }

        func eligibleSystemFolder(typeDefault: Int) -> InventoryFolderInfo? {
            state.folders.values
                .filter {
                    $0.typeDefault == typeDefault
                        && !state.isInTrashSubtree($0.id)
                        && !state.isCurrentOutfitFolder($0.id)
                }
                .min { $0.id.uuidString < $1.id.uuidString }
        }

        switch target {
        case .item(let item):
            let effectiveType = item.assetType == WearableResolutionPolicy.assetLink
                ? state.effectiveAssetType(item)
                : item.assetType
            if effectiveType == assetMesh,
               let meshFolder = eligibleSystemFolder(typeDefault: assetMesh) {
                return InventoryRestoreDestination(
                    folderId: meshFolder.id,
                    folderName: meshFolder.name.isEmpty ? "My Inventory" : meshFolder.name
                )
            }
            if let folderType = defaultRestoreFolderType(forAssetType: effectiveType),
               let systemFolder = eligibleSystemFolder(typeDefault: folderType) {
                return InventoryRestoreDestination(
                    folderId: systemFolder.id,
                    folderName: systemFolder.name.isEmpty ? "My Inventory" : systemFolder.name
                )
            }
            guard let rootId = state.rootId else { return nil }
            let candidateRootName = state.folders[rootId]?.name ?? ""
            let rootName = candidateRootName.isEmpty ? "My Inventory" : candidateRootName
            return InventoryRestoreDestination(
                folderId: rootId,
                folderName: rootName
            )
        case .folder:
            guard let rootId = state.rootId else { return nil }
            let candidateRootName = state.folders[rootId]?.name ?? ""
            let rootName = candidateRootName.isEmpty ? "My Inventory" : candidateRootName
            return InventoryRestoreDestination(
                folderId: rootId,
                folderName: rootName
            )
        }
    }

    // MARK: - Current Outfit / Trash guards (Android PR #609, cycle 579)

    //
    // Raw inventory mutations must never corrupt the Current
    // Outfit folder, create self-referential AT_LINK_FOLDER
    // entries, or wear/attach/rez trashed items. These verdicts
    // are the iOS shell-side contract the bridge/view consult
    // before any repository or UDP call; nil means allowed.
    // iOS parameters: the reason is VoiceOver-readable sheet
    // text (not colour alone), 44pt rows, single window,
    // safe areas. Unknown folders reject with a refresh
    // reason -- Android silently proceeds when findItem misses
    // on some paths; that defect is not copied.

    /// Rejection reason for renaming/moving/deleting a folder,
    /// or nil when allowed.
    static func currentOutfitFolderGuardReason(
        state: InventorySnapshot, folderId: UUID
    ) -> String? {
        guard state.folders[folderId] != nil else {
            return "Folder is not loaded; refresh inventory before changing it."
        }
        if state.isCurrentOutfitFolder(folderId) {
            return "Folders inside Current Outfit cannot be renamed, moved, or deleted."
        }
        return nil
    }

    /// Rejection reason for creating a folder under [parentId].
    static func createFolderGuardReason(
        state: InventorySnapshot, parentId: UUID
    ) -> String? {
        guard state.folders[parentId] != nil else {
            return "Folder is not loaded; refresh inventory before changing it."
        }
        if state.isCurrentOutfitFolder(parentId) {
            return "Cannot create folders inside Current Outfit."
        }
        return nil
    }

    /// Rejection reason for raw item mutations (rename, move,
    /// copy, link, trash, delete, share) on a COF item.
    /// Properties and take-off/detach stay available -- they
    /// are not raw mutations.
    static func currentOutfitItemGuardReason(
        state: InventorySnapshot, item: InventoryItemInfo
    ) -> String? {
        if state.isItemInCurrentOutfit(item) {
            return "Items in Current Outfit cannot be changed directly. Take off or detach the worn item instead."
        }
        return nil
    }

    /// Rejection reason for wearing [folderId] as an outfit
    /// folder (PR #609 `wearOutfitFolderResult` head guard):
    /// Current Outfit itself, its subfolders, Trash, and
    /// folders inside Trash all reject before any RLVa or
    /// fetch work.
    static func wearOutfitFolderRejection(
        state: InventorySnapshot, folderId: UUID
    ) -> String? {
        guard let folder = state.folders[folderId] else {
            return "Outfit folder is not loaded; refresh inventory before wearing it."
        }
        if folderId == state.currentOutfitFolderId()
            || state.isCurrentOutfitFolder(folderId) {
            return "Current Outfit cannot be worn as an outfit folder."
        }
        if folder.typeDefault == 14 || state.isInTrashSubtree(folderId) {
            return "Restore this folder from Trash before wearing it as an outfit."
        }
        return nil
    }

    /// The base outfit folder COF sync may link with
    /// AT_LINK_FOLDER, or nil when linking it would be
    /// self-referential: the base is COF itself or lies inside
    /// Current Outfit (PR #609 `CofSyncCoordinator`). Internal
    /// COF item-link sync is unaffected; only the folder link
    /// (and its stale-link sweep) is suppressed.
    static func effectiveBaseOutfitFolderId(
        state: InventorySnapshot, baseOutfitFolderId: UUID?, cofId: UUID?
    ) -> UUID? {
        guard let base = baseOutfitFolderId else { return nil }
        if base == cofId || state.isCurrentOutfitFolder(base) { return nil }
        return base
    }

    /// Inventory creation controls (New Notecard / Upload /
    /// New Folder) show only outside search, Recent, Trash,
    /// and Current Outfit (PR #609 InfoScreens toolbar gate).
    static func canShowCreationControls(
        state: InventorySnapshot, currentFolderId: UUID,
        isGlobalSearch: Bool, isRecentView: Bool
    ) -> Bool {
        !isGlobalSearch && !isRecentView
            && !state.isInTrashSubtree(currentFolderId)
            && !state.isCurrentOutfitFolder(currentFolderId)
    }

    /// True when the Inventory toolbar should expose the unified Create New menu
    /// for `currentFolderId`. Blocks creation in Trash, Current Outfit,
    /// multi-select mode, global search, Recent view, and read-only states.
    static func canCreateInCurrentFolder(
        state: InventorySnapshot,
        currentFolderId: UUID?,
        isGlobalSearch: Bool,
        isRecentView: Bool,
        isMultiSelectMode: Bool,
        isReadOnly: Bool = false
    ) -> Bool {
        guard !isMultiSelectMode, !isReadOnly, let currentFolderId else {
            return false
        }
        guard canShowCreationControls(
            state: state,
            currentFolderId: currentFolderId,
            isGlobalSearch: isGlobalSearch,
            isRecentView: isRecentView
        ) else {
            return false
        }
        if let folder = state.folders[currentFolderId] {
            return capabilitiesFor(
                state: state,
                target: .folder(folder),
                isReadOnly: isReadOnly
            ).canCreateItems
        }
        return true
    }

    /// The folder outfit banner (Replace / Add) shows only
    /// when the folder holds wearables and is outside Trash
    /// and Current Outfit (PR #609 InfoScreens banner gate).
    static func canShowOutfitBanner(
        state: InventorySnapshot, currentFolderId: UUID, wearableCount: Int
    ) -> Bool {
        wearableCount > 0
            && !state.isInTrashSubtree(currentFolderId)
            && !state.isCurrentOutfitFolder(currentFolderId)
    }

    /// True when [folder] must never be bulk-deleted or moved:
    /// protected system folder, root, Trash root, Lost and
    /// Found root, or inside Current Outfit (PR #609
    /// `isProtectedForBulkDelete`).
    static func isProtectedForBulkDelete(
        state: InventorySnapshot, folder: InventoryFolderInfo
    ) -> Bool {
        state.isProtectedFolder(folder.id)
            || state.isCurrentOutfitFolder(folder.id)
            || folder.id == state.rootId
            || folder.id == state.trashFolderId()
            || folder.typeDefault == 14
            || folder.typeDefault == 16
    }
}

/// Pure visibility rules for `InventoryActionSheetView` rows.
/// Centralises store capability gating, Empty Trash deduplication,
/// and object Attach/Add deduplication so `LinkpointCore` unit tests
/// can verify every action-sheet combination without UIKit.
struct InventoryActionSheetVisibility: Equatable {
    let showsEditNotecard: Bool
    let showsUnpackBox: Bool
    let showsAddAttachment: Bool
    let showsRezInWorld: Bool
    let emptyTrashRowCount: Int
    let showsCopy: Bool
    let showsPaste: Bool
    let showsPasteAsLink: Bool
    let showsRestoreFromTrash: Bool
    let showsCreateNew: Bool
    let showsProperties: Bool

    var showsEmptyTrash: Bool { emptyTrashRowCount > 0 }

    static func evaluate(
        target: InventoryTarget,
        capabilities: InventoryActionCapabilities,
        showsWearableAttachRow: Bool,
        supportsPurgeInventoryFolder: Bool,
        supportsNotecardEditing: Bool,
        supportsBoxUnpacking: Bool,
        supportsCopyInventoryItem: Bool = true,
        supportsCreateInventoryLink: Bool = true,
        state: InventorySnapshot = .empty
    ) -> InventoryActionSheetVisibility {
        let shareCaps = InventorySharingPolicy.capabilities(state: state, target: target)
        switch target {
        case .folder:
            let canEmptyTrash = capabilities.canEmptyTrashWithConfirm && supportsPurgeInventoryFolder
            return InventoryActionSheetVisibility(
                showsEditNotecard: false,
                showsUnpackBox: false,
                showsAddAttachment: false,
                showsRezInWorld: false,
                emptyTrashRowCount: canEmptyTrash ? 1 : 0,
                showsCopy: false,
                showsPaste: capabilities.canPaste && supportsCopyInventoryItem,
                showsPasteAsLink: capabilities.canPasteAsLink && supportsCreateInventoryLink,
                showsRestoreFromTrash: capabilities.canRestoreFromTrash,
                showsCreateNew: capabilities.canCreateItems,
                showsProperties: shareCaps.canViewProperties
            )
        case .item(let item):
            let showsEditNotecard = item.assetType == InventoryActionLogic.assetNotecard
                && supportsNotecardEditing
                && item.canOwnerModify
            let showsUnpackBox = item.assetType == InventoryActionLogic.assetObject
                && supportsBoxUnpacking
            let showsAddAttachment = capabilities.canWearOrAttach
                && item.assetType != InventoryActionLogic.assetClothing
                && item.assetType != InventoryActionLogic.assetBodyPart
                && !showsWearableAttachRow
            return InventoryActionSheetVisibility(
                showsEditNotecard: showsEditNotecard,
                showsUnpackBox: showsUnpackBox,
                showsAddAttachment: showsAddAttachment,
                showsRezInWorld: capabilities.canRezInWorld,
                emptyTrashRowCount: 0,
                showsCopy: capabilities.canCopy,
                showsPaste: false,
                showsPasteAsLink: false,
                showsRestoreFromTrash: capabilities.canRestoreFromTrash,
                showsCreateNew: capabilities.canCreateItems,
                showsProperties: shareCaps.canViewProperties
            )
        }
    }
}

// MARK: - Unified Create New menu hierarchy & default payloads

/// Unified Create New hierarchy matching Firestorm Viewer and Official Second Life
/// Viewer `menu_inventory_add.xml`.
enum InventoryCreateItemKind: Equatable, Hashable, Sendable {
    case folder
    case script
    case notecard
    case gesture
    case material
    case clothing(WearableResolutionPolicy.Slot)
    case bodyPart(WearableResolutionPolicy.Slot)
    case settings(EepSettingsKind)

    static let clothingSlots: [WearableResolutionPolicy.Slot] =
        WearableResolutionPolicy.Slot.allCases.filter { !$0.isBodyPart }

    static let bodyPartSlots: [WearableResolutionPolicy.Slot] =
        WearableResolutionPolicy.Slot.allCases.filter(\.isBodyPart)

    static let settingKinds: [EepSettingsKind] = EepSettingsKind.allCases

    var defaultName: String {
        switch self {
        case .folder:
            return "New Folder"
        case .script:
            return LSLEditorRules.defaultNewScriptName
        case .notecard:
            return "New Notecard"
        case .gesture:
            return "New Gesture"
        case .material:
            return "New Material"
        case .clothing(let slot), .bodyPart(let slot):
            return "New \(slot.label)"
        case .settings(let kind):
            switch kind {
            case .sky: return "New Sky"
            case .water: return "New Water"
            case .dayCycle: return "New Day Cycle"
            }
        }
    }

    /// Wearables must use the acknowledged UDP `CreateInventoryItem` pipeline
    /// (`WearableUdpPersistencePolicy.usesNewFileAgentInventory(isWearable:)`).
    var usesUdpCreateInventoryItem: Bool {
        switch self {
        case .clothing, .bodyPart:
            return !WearableUdpPersistencePolicy.usesNewFileAgentInventory(isWearable: true)
        default:
            return false
        }
    }

    /// True when the Inventory workspace should immediately open a dedicated
    /// editor sheet after creating this asset type.
    var opensEditorOnCreate: Bool {
        switch self {
        case .notecard, .script, .gesture:
            return true
        default:
            return false
        }
    }
}

/// Pure-Swift default payload builders for Create New inventory assets.
enum InventoryCreatePayloadBuilder {
    /// Builds a valid glTF 2.0 PBR material JSON payload (`assetMaterial = 57`)
    /// matching `ParsedGltfMaterial` and `AssetUploadLogic.inspectMaterial`.
    static func defaultMaterialGltfPayload(name: String = "New Material") -> Data {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedName = trimmed.isEmpty ? "New Material" : trimmed
        let document: [String: Any] = [
            "asset": [
                "version": "2.0",
            ],
            "materials": [
                [
                    "name": resolvedName,
                    "pbrMetallicRoughness": [
                        "baseColorFactor": [1.0, 1.0, 1.0, 1.0],
                        "metallicFactor": 0.0,
                        "roughnessFactor": 1.0,
                    ],
                    "emissiveFactor": [0.0, 0.0, 0.0],
                    "alphaMode": "OPAQUE",
                    "alphaCutoff": 0.5,
                ],
            ],
        ]
        if let data = try? JSONSerialization.data(withJSONObject: document, options: [.sortedKeys]) {
            return data
        }
        let fallback = #"{"asset":{"version":"2.0"},"materials":[{"alphaCutoff":0.5,"alphaMode":"OPAQUE","emissiveFactor":[0,0,0],"name":"New Material","pbrMetallicRoughness":{"baseColorFactor":[1,1,1,1],"metallicFactor":0,"roughnessFactor":1}}]}"#
        return Data(fallback.utf8)
    }

    /// Builds a valid Second Life EEP Settings LLSD XML payload (`assetSettings = 56`)
    /// for Sky, Water, or Day Cycle environment settings.
    static func defaultEepSettingsLlsdPayload(kind: EepSettingsKind, name: String? = nil) -> Data {
        let trimmed = (name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedName: String
        if trimmed.isEmpty {
            switch kind {
            case .sky: resolvedName = "New Sky"
            case .water: resolvedName = "New Water"
            case .dayCycle: resolvedName = "New Day Cycle"
            }
        } else {
            resolvedName = trimmed
        }
        let escapedName = LlsdXmlCodec.xmlEscape(resolvedName)
        let xml: String
        switch kind {
        case .sky:
            xml = """
            <?xml version="1.0" encoding="UTF-8"?>
            <llsd><map>
              <key>type</key><string>sky</string>
              <key>name</key><string>\(escapedName)</string>
              <key>sunlight_color</key><array><real>0.734</real><real>0.782</real><real>0.900</real><real>1.0</real></array>
              <key>ambient</key><array><real>0.25</real><real>0.25</real><real>0.25</real><real>1.0</real></array>
              <key>blue_horizon</key><array><real>0.25</real><real>0.38</real><real>0.55</real><real>1.0</real></array>
              <key>blue_density</key><array><real>0.24</real><real>0.38</real><real>0.64</real><real>1.0</real></array>
              <key>haze_horizon</key><real>0.19</real>
              <key>haze_density</key><real>0.70</real>
              <key>cloud_shadow</key><real>0.27</real>
              <key>cloud_scale</key><real>0.42</real>
              <key>gamma</key><real>1.0</real>
              <key>star_brightness</key><real>0.0</real>
              <key>moon_brightness</key><real>0.5</real>
              <key>probe_ambiance</key><real>1.0</real>
            </map></llsd>
            """
        case .water:
            xml = """
            <?xml version="1.0" encoding="UTF-8"?>
            <llsd><map>
              <key>type</key><string>water</string>
              <key>name</key><string>\(escapedName)</string>
              <key>water_fog_color</key><array><real>0.0157</real><real>0.149</real><real>0.251</real><real>1.0</real></array>
              <key>water_fog_density</key><real>16.0</real>
              <key>under_water_fog_mod</key><real>0.25</real>
              <key>fresnel_scale</key><real>0.40</real>
              <key>fresnel_offset</key><real>0.50</real>
              <key>blur_multiplier</key><real>0.04</real>
              <key>scale_above</key><real>0.03</real>
              <key>scale_below</key><real>0.20</real>
              <key>wave1_direction</key><array><real>1.05</real><real>-0.42</real></array>
              <key>wave2_direction</key><array><real>1.11</real><real>-1.16</real></array>
            </map></llsd>
            """
        case .dayCycle:
            let dayLength = Int(EepSettingsPolicy.defaultDayLengthSeconds)
            let dayOffset = Int(EepSettingsPolicy.defaultDayOffsetSeconds)
            xml = """
            <?xml version="1.0" encoding="UTF-8"?>
            <llsd><map>
              <key>type</key><string>daycycle</string>
              <key>name</key><string>\(escapedName)</string>
              <key>day_length</key><integer>\(dayLength)</integer>
              <key>day_offset</key><integer>\(dayOffset)</integer>
              <key>tracks</key><array>
                <array><map><key>key_name</key><string>water:default</string><key>time</key><real>0.0</real></map></array>
                <array><map><key>key_name</key><string>sky:default</string><key>time</key><real>0.0</real></map></array>
              </array>
              <key>frames</key><map>
                <key>water:default</key><map>
                  <key>type</key><string>water</string>
                  <key>name</key><string>Default Water</string>
                  <key>water_fog_color</key><array><real>0.0157</real><real>0.149</real><real>0.251</real><real>1.0</real></array>
                  <key>water_fog_density</key><real>16.0</real>
                </map>
                <key>sky:default</key><map>
                  <key>type</key><string>sky</string>
                  <key>name</key><string>Default Sky</string>
                  <key>sunlight_color</key><array><real>0.734</real><real>0.782</real><real>0.900</real><real>1.0</real></array>
                  <key>blue_horizon</key><array><real>0.25</real><real>0.38</real><real>0.55</real><real>1.0</real></array>
                </map>
              </map>
            </map></llsd>
            """
        }
        return Data(xml.utf8)
    }

    /// Maps a wearable slot to validated UDP `CreateInventoryItem` wire parameters.
    static func wearableCreateParameters(
        slot: WearableResolutionPolicy.Slot,
        name: String? = nil,
        description: String = ""
    ) -> WearableUdpPersistencePolicy.CreateParameters? {
        let trimmed = (name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedName = trimmed.isEmpty ? "New \(slot.label)" : trimmed
        return WearableUdpPersistencePolicy.createParameters(
            isBodyPart: slot.isBodyPart,
            wearableTypeCode: slot.code,
            name: resolvedName,
            description: description
        )
    }
}

// MARK: - Multi-select bulk organisation & deep search logic

/// Pure, testable selection state for bulk inventory actions (Move to
/// Folder, Move to Trash, Delete Permanently). Protected system folders
/// (`typeDefault != -1` or `rootId`) are never selectable.
struct InventoryBulkSelection: Equatable {
    var selectedFolderIds: Set<UUID> = []
    var selectedItemIds: Set<UUID> = []

    var count: Int { selectedFolderIds.count + selectedItemIds.count }
    var isEmpty: Bool { count == 0 }

    func contains(folderId: UUID) -> Bool {
        selectedFolderIds.contains(folderId)
    }

    func contains(itemId: UUID) -> Bool {
        selectedItemIds.contains(itemId)
    }

    /// Protected system folders (root or `typeDefault != -1`) cannot be
    /// selected for bulk move, trash, or permanent delete.
    func canSelectFolder(_ folderId: UUID, in snapshot: InventorySnapshot) -> Bool {
        !snapshot.isProtectedFolder(folderId)
            && !snapshot.isCurrentOutfitFolder(folderId)
    }

    /// Toggles selection of [folderId]. Returns false and leaves
    /// selection unchanged when [folderId] is a protected system folder.
    @discardableResult
    mutating func toggleFolder(_ folderId: UUID, in snapshot: InventorySnapshot) -> Bool {
        if selectedFolderIds.contains(folderId) {
            selectedFolderIds.remove(folderId)
            return true
        }
        guard canSelectFolder(folderId, in: snapshot) else { return false }
        selectedFolderIds.insert(folderId)
        return true
    }

    mutating func toggleItem(_ itemId: UUID) {
        if selectedItemIds.contains(itemId) {
            selectedItemIds.remove(itemId)
        } else {
            selectedItemIds.insert(itemId)
        }
    }

    mutating func clear() {
        selectedFolderIds.removeAll()
        selectedItemIds.removeAll()
    }

    /// Drops any selected folder or item that no longer exists in
    /// [snapshot] or became protected.
    mutating func prune(against snapshot: InventorySnapshot) {
        selectedFolderIds = selectedFolderIds.filter { id in
            snapshot.folders[id] != nil && !snapshot.isProtectedFolder(id)
                && !snapshot.isCurrentOutfitFolder(id)
        }
        var knownItems: [UUID: InventoryItemInfo] = [:]
        for list in snapshot.items.values {
            for item in list { knownItems[item.id] = item }
        }
        selectedItemIds = selectedItemIds.filter { id in
            guard let item = knownItems[id] else { return false }
            return !snapshot.isItemInCurrentOutfit(item)
        }
    }

    /// Eligible destination folders for bulk move: excludes Trash,
    /// Trash descendants, and every selected folder's own subtree
    /// (cycle guard).
    func eligibleMoveTargets(in snapshot: InventorySnapshot) -> [InventoryFolderInfo] {
        snapshot.eligibleMoveTargets(movingFolderId: nil).filter { candidate in
            !selectedFolderIds.contains { movingId in
                snapshot.isInSubtree(candidate.id, movingId)
            }
        }
    }

    /// Resolves selected folders and items into non-redundant targets:
    /// skips protected folders and skips any entry whose ancestor folder
    /// is already selected so bulk operations never double-process a subtree.
    func resolvedTargets(in snapshot: InventorySnapshot) -> [InventoryTarget] {
        let validFolders = selectedFolderIds.compactMap { id -> InventoryFolderInfo? in
            guard let folder = snapshot.folders[id], !snapshot.isProtectedFolder(id),
                  !snapshot.isCurrentOutfitFolder(id) else { return nil }
            return folder
        }
        let validFolderSet = Set(validFolders.map(\.id))
        let topLevelFolders = validFolders.filter { folder in
            guard let parentId = folder.parentId else { return true }
            return !validFolderSet.contains { ancestor in
                ancestor != folder.id && snapshot.isInSubtree(parentId, ancestor)
            }
        }.sorted(by: inventoryNameOrder)

        var seenItems = Set<UUID>()
        var matchedItems: [InventoryItemInfo] = []
        for list in snapshot.items.values {
            for item in list where selectedItemIds.contains(item.id)
                && !snapshot.isItemInCurrentOutfit(item)
                && seenItems.insert(item.id).inserted {
                let underSelectedFolder = validFolderSet.contains { folderId in
                    snapshot.isInSubtree(item.parentId, folderId)
                }
                if !underSelectedFolder {
                    matchedItems.append(item)
                }
            }
        }
        matchedItems.sort(by: inventoryNameOrder)

        return topLevelFolders.map(InventoryTarget.folder) + matchedItems.map(InventoryTarget.item)
    }

    /// True when the grid has a Trash folder and at least one selected
    /// target is not already in Trash.
    func canMoveToTrash(in snapshot: InventorySnapshot) -> Bool {
        guard snapshot.trashFolderId() != nil else { return false }
        return resolvedTargets(in: snapshot).contains { target in
            switch target {
            case .folder(let folder):
                return !snapshot.isFolderInTrash(folder.id) && folder.typeDefault != 14
                    && !snapshot.isCurrentOutfitFolder(folder.id)
            case .item(let item):
                return !snapshot.isItemInTrash(item)
                    && !snapshot.isItemInCurrentOutfit(item)
            }
        }
    }

    /// True when at least one non-protected folder or item is selected.
    func canDeletePermanently(in snapshot: InventorySnapshot) -> Bool {
        !resolvedTargets(in: snapshot).isEmpty
    }
}

/// Pure helpers for running bulk inventory mutations with bounded
/// concurrency while preserving deterministic failure summaries.
enum InventoryBulkMutationLogic {
    /// Maximum number of concurrent bulk inventory mutation RPCs in flight
    /// at once so multi-item deletions finish quickly without saturating
    /// the session bridge.
    static let maxConcurrentMutations = 4

    /// One failed target mutation, carrying its original index in the input
    /// batch so failure summaries stay deterministic regardless of task
    /// completion order.
    struct Failure: Equatable, Sendable {
        let index: Int
        let targetName: String
        let errorDescription: String
    }

    /// Runs `operation` across `targets` in a `withTaskGroup` sliding window
    /// bounded by `maxConcurrent` (clamped to at least 1). Never
    /// short-circuits on error; returns failures sorted by original target
    /// index.
    static func run(
        targets: [InventoryTarget],
        maxConcurrent: Int = maxConcurrentMutations,
        operation: @escaping @Sendable (InventoryTarget) async -> Error?
    ) async -> [Failure] {
        guard !targets.isEmpty else { return [] }
        let limit = max(1, min(maxConcurrent, targets.count))
        var failures: [Failure] = []
        var nextIndex = 0

        await withTaskGroup(of: Failure?.self) { group in
            while nextIndex < limit {
                let index = nextIndex
                let target = targets[index]
                nextIndex += 1
                group.addTask {
                    if let error = await operation(target) {
                        return Failure(
                            index: index,
                            targetName: target.name,
                            errorDescription: error.localizedDescription
                        )
                    }
                    return nil
                }
            }

            for await result in group {
                if let failure = result {
                    failures.append(failure)
                }
                if nextIndex < targets.count {
                    let index = nextIndex
                    let target = targets[index]
                    nextIndex += 1
                    group.addTask {
                        if let error = await operation(target) {
                            return Failure(
                                index: index,
                                targetName: target.name,
                                errorDescription: error.localizedDescription
                            )
                        }
                        return nil
                    }
                }
            }
        }

        return failures.sorted { $0.index < $1.index }
    }

    /// Formats a user-facing batch failure message matching
    /// `InventoryView.runBulkMutation`, or `nil` when `failures` is empty.
    static func formatErrorSummary(
        actionLabel: String,
        totalCount: Int,
        failures: [Failure]
    ) -> String? {
        guard !failures.isEmpty else { return nil }
        let sorted = failures.sorted { $0.index < $1.index }
        let head = sorted.prefix(3)
            .map { "\($0.targetName): \($0.errorDescription)" }
            .joined(separator: "; ")
        let suffix = sorted.count > 3 ? " (+\(sorted.count - 3) more)" : ""
        return "Failed to \(actionLabel) \(sorted.count)/\(totalCount): \(head)\(suffix)"
    }
}

/// Pure decision for moving an item the local snapshot does not know
/// (its source folder was never loaded) into a destination folder
/// (Android fcf8348f). A known item is spliced into the destination
/// list locally, so nothing invalidates. An unknown item cannot be
/// spliced: when the destination was loaded, its cached contents are
/// now stale and must drop out of `loaded` so the next open re-fetches
/// instead of showing a list missing the moved item. When that
/// destination is also the folder currently open on the single iOS
/// inventory surface, a background refresh is due; inside a bulk move
/// or bulk trash the refresh is deferred and coalesced per folder so
/// the batch schedules one refresh, not one per item. An unloaded
/// destination needs nothing: it will fetch fresh contents, moved
/// item included, when first opened.
enum InventoryUnloadedMoveInvalidationPolicy {
    struct Decision: Equatable {
        /// Drop the destination from the snapshot's `loaded` set.
        let invalidateDestination: Bool
        /// The destination is the open folder: refresh it in the
        /// background (best-effort; it stays invalidated for retry).
        let refreshActiveDestination: Bool
        /// Bulk operation: record the refresh for the batch to
        /// schedule once at the end instead of scheduling now.
        let deferRefresh: Bool

        static let none = Decision(
            invalidateDestination: false,
            refreshActiveDestination: false,
            deferRefresh: false
        )
    }

    static func decision(
        itemKnownLocally: Bool,
        destinationLoaded: Bool,
        destinationIsActive: Bool,
        inBulkOperation: Bool
    ) -> Decision {
        guard !itemKnownLocally, destinationLoaded else { return .none }
        return Decision(
            invalidateDestination: true,
            refreshActiveDestination: destinationIsActive,
            deferRefresh: destinationIsActive && inBulkOperation
        )
    }

    /// Folds one move's decision into the batch's deferred-refresh
    /// set; only a deferred decision records its destination, and
    /// repeats of the same folder coalesce to one entry.
    static func coalescedDeferredRefreshes(
        _ existing: Set<UUID>,
        destinationFolderId: UUID,
        decision: Decision
    ) -> Set<UUID> {
        guard decision.deferRefresh else { return existing }
        return existing.union([destinationFolderId])
    }

    /// Guard re-checked when a scheduled refresh actually runs: only
    /// fetch while the folder is still the open one and still
    /// invalidated (a reload or navigation away makes it moot).
    static func shouldRefreshActiveDestination(
        folderId: UUID,
        activeFolderId: UUID?,
        loaded: Set<UUID>
    ) -> Bool {
        activeFolderId == folderId && !loaded.contains(folderId)
    }
}

/// Pure helpers for throttled, cancellable deep search across unloaded
/// inventory folders.
enum InventoryDeepSearchLogic {
    /// Maximum number of concurrent `fetchInventoryFolder` calls during
    /// deep search so large inventories do not stall the session.
    static let maxConcurrentFetches = 3

    /// Returns the number of known folders in `snapshot` that have not yet
    /// been fetched, excluding any in `excluded`, in O(F) time without BFS
    /// traversal, queue allocation, or string sorting.
    static func unloadedFolderCount(
        in snapshot: InventorySnapshot,
        excluding excluded: Set<UUID> = []
    ) -> Int {
        var count = 0
        for folderId in snapshot.folders.keys where !snapshot.loaded.contains(folderId)
            && !excluded.contains(folderId) {
            count += 1
        }
        return count
    }

    /// Returns known folder UUIDs that have not yet been fetched,
    /// excluding any in [excluded]. Ordered breadth-first from `rootId`
    /// (with deterministic name order per level) so shallow folders load
    /// first.
    static func unloadedFolderIds(
        in snapshot: InventorySnapshot,
        excluding excluded: Set<UUID> = []
    ) -> [UUID] {
        let folderCount = snapshot.folders.count
        if folderCount == 0 { return [] }

        var visited = Set<UUID>()
        visited.reserveCapacity(folderCount)
        var result: [UUID] = []

        if let rootId = snapshot.rootId, snapshot.folders[rootId] != nil {
            var queue: [UUID] = [rootId]
            queue.reserveCapacity(folderCount)
            var head = 0
            visited.insert(rootId)
            while head < queue.count {
                let current = queue[head]
                head += 1
                if !snapshot.loaded.contains(current) && !excluded.contains(current) {
                    result.append(current)
                }
                let children = snapshot.unsortedChildren(of: current)
                if children.count == 1 {
                    let childId = children[0].id
                    if visited.insert(childId).inserted {
                        queue.append(childId)
                    }
                } else if children.count > 1 {
                    for childId in sortedFolderIds(children) where visited.insert(childId).inserted {
                        queue.append(childId)
                    }
                }
            }
        }

        if visited.count < folderCount {
            var unloadedOrphans: [InventoryFolderInfo] = []
            for folder in snapshot.folders.values where !visited.contains(folder.id)
                && !snapshot.loaded.contains(folder.id)
                && !excluded.contains(folder.id) {
                unloadedOrphans.append(folder)
            }
            if !unloadedOrphans.isEmpty {
                result.append(contentsOf: sortedFolderIds(unloadedOrphans))
            }
        }
        return result
    }

    /// Drains up to `limit` pending folder IDs from `wave` starting at
    /// `cursor`, skipping IDs that were removed, already loaded, or
    /// already `attempted`.
    static func nextWaveBatch(
        from wave: [UUID],
        cursor: inout Int,
        in snapshot: InventorySnapshot,
        attempted: inout Set<UUID>,
        limit: Int = maxConcurrentFetches
    ) -> [UUID] {
        guard limit > 0 else { return [] }
        var batch: [UUID] = []
        batch.reserveCapacity(limit)
        while cursor < wave.count && batch.count < limit {
            let candidate = wave[cursor]
            cursor += 1
            if snapshot.folders[candidate] == nil
                || snapshot.loaded.contains(candidate)
                || attempted.contains(candidate) {
                continue
            }
            attempted.insert(candidate)
            batch.append(candidate)
        }
        return batch
    }

    private static func sortedFolderIds(_ folders: [InventoryFolderInfo]) -> [UUID] {
        if folders.count <= 1 {
            return folders.map { $0.id }
        }
        var keyed: [(id: UUID, lowercaseName: String)] = []
        keyed.reserveCapacity(folders.count)
        for folder in folders {
            keyed.append((id: folder.id, lowercaseName: folder.name.lowercased()))
        }
        keyed.sort { lhs, rhs in
            if lhs.lowercaseName != rhs.lowercaseName {
                return lhs.lowercaseName < rhs.lowercaseName
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }
        return keyed.map { $0.id }
    }
}

// MARK: - Notecard parser (trunk core/inventory/NotecardParser.kt, verbatim)

/// Decodes Second Life / OpenSim notecard assets
/// (`AT_NOTECARD = 7`).
///
/// Official `LLNotecard::importStream` wire format
/// (`llnotecard.cpp`):
/// ```
/// Linden text version 2
/// {
/// LLEmbeddedItems version 1
/// {
/// count 0
/// }
/// Text length <byte_count>
/// <byte_count UTF-8 bytes>}
/// ```
/// Notice `Text length` specifies the UTF-8 **byte** length of
/// the body, not UTF-16 code units. If the asset is raw UTF-8
/// text without a `Linden text version` header (e.g. a custom
/// OpenSim text asset), the full UTF-8 string is returned
/// directly. BC-1 (base ecf69357) made NotecardParser canonical
/// in linkpoint-base commonMain; this shell-local copy is
/// byte-identical and stays until the base XCFramework binding
/// is verified (mirror cycle 425, G-425-1) — byte-for-byte the
/// trunk's algorithm
/// (scan raw bytes line by line; never decode-then-slice, so
/// multi-byte UTF-8 inside embedded item names or body text
/// never skews byte offsets).
enum NotecardParser {
    private static let headerPrefix: [UInt8] = Array("Linden text version ".utf8)
    private static let embeddedItemsPrefix: [UInt8] = Array("LLEmbeddedItems ".utf8)
    private static let countPrefix: [UInt8] = Array("count ".utf8)
    private static let textLengthMarker: [UInt8] = Array("Text length ".utf8)

    /// Parsed notecard preserving the raw `LLEmbeddedItems`
    /// block verbatim so text edits never drop embedded
    /// inventory items (Android PR #806, mirror cycle 593).
    /// `embeddedSectionPresent` distinguishes "no embedded
    /// section" from "section present but unreadable", so a
    /// save can fail closed instead of stripping unknown
    /// embedded content.
    struct ParsedNotecard: Equatable, Sendable {
        var bodyText: String
        var embeddedItemsBlock: [UInt8]?
        var embeddedItemCount: Int
        var embeddedSectionPresent: Bool

        init(
            bodyText: String,
            embeddedItemsBlock: [UInt8]? = nil,
            embeddedItemCount: Int = 0,
            embeddedSectionPresent: Bool = false
        ) {
            self.bodyText = bodyText
            self.embeddedItemsBlock = embeddedItemsBlock
            self.embeddedItemCount = embeddedItemCount
            self.embeddedSectionPresent = embeddedSectionPresent
        }
    }

    static func parse(_ assetBytes: [UInt8]) -> ParsedNotecard {
        if assetBytes.isEmpty { return ParsedNotecard(bodyText: "") }
        let startOffset = skipUtf8Bom(assetBytes)
        let headerStart = skipHorizontalWhitespace(assetBytes, from: startOffset, to: assetBytes.count)
        if !startsWithAt(assetBytes, offset: headerStart, prefix: headerPrefix) {
            return ParsedNotecard(
                bodyText: decodeCleanUtf8(
                    assetBytes, offset: startOffset,
                    length: assetBytes.count - startOffset
                )
            )
        }

        // Scan line-by-line in raw bytes for the outer `Text length
        // <N>` header so multi-byte UTF-8 inside embedded item
        // names or body text never skews byte offsets.
        var cursor = startOffset
        var braceDepth = 0
        var embeddedStart = -1
        var embeddedEnd = -1
        var embeddedCount = 0
        var inEmbeddedBlock = false
        var embeddedBlockOpened = false
        while cursor < assetBytes.count {
            let lineEnd = indexOfByte(assetBytes, 0x0A, from: cursor)
            let contentEnd: Int
            if lineEnd == -1 {
                contentEnd = assetBytes.count
            } else if lineEnd > cursor && assetBytes[lineEnd - 1] == 0x0D {
                contentEnd = lineEnd - 1
            } else {
                contentEnd = lineEnd
            }
            let trimmedStart = skipHorizontalWhitespace(assetBytes, from: cursor, to: contentEnd)
            // Outer notecard block is braceDepth == 1 (`Linden text
            // version N` followed by `{`). Embedded items live at
            // braceDepth >= 2, so checking braceDepth == 1 avoids
            // mistaking an embedded item's description for the outer
            // `Text length` header.
            if braceDepth <= 1 && startsWithAt(assetBytes, offset: trimmedStart, prefix: textLengthMarker, limit: contentEnd) {
                let lengthStart = trimmedStart + textLengthMarker.count
                let lengthStr = String(decoding: Array(assetBytes[lengthStart ..< contentEnd]), as: UTF8.self)
                    .trimmingCharacters(in: .whitespaces)
                if let byteLength = Int(lengthStr), lineEnd != -1 {
                    let bodyStart = lineEnd + 1
                    let safeLen = max(0, byteLength).clamped(to: 0 ... (assetBytes.count - bodyStart))
                    let embeddedBlock: [UInt8]? =
                        embeddedStart >= 0 && embeddedEnd > embeddedStart
                            ? Array(assetBytes[embeddedStart ..< embeddedEnd])
                            : nil
                    return ParsedNotecard(
                        bodyText: decodeCleanUtf8(
                            assetBytes, offset: bodyStart, length: safeLen
                        ),
                        embeddedItemsBlock: embeddedBlock,
                        embeddedItemCount: embeddedBlock != nil ? embeddedCount : 0,
                        embeddedSectionPresent: embeddedStart >= 0
                    )
                }
            } else if braceDepth == 1 && !inEmbeddedBlock
                && embeddedStart == -1
                && startsWithAt(
                    assetBytes, offset: trimmedStart,
                    prefix: embeddedItemsPrefix, limit: contentEnd
                ) {
                embeddedStart = trimmedStart
                inEmbeddedBlock = true
                embeddedBlockOpened = false
            } else if inEmbeddedBlock && embeddedBlockOpened
                && braceDepth == 2
                && startsWithAt(
                    assetBytes, offset: trimmedStart,
                    prefix: countPrefix, limit: contentEnd
                ) {
                let countStart = trimmedStart + countPrefix.count
                let countStr = String(
                    decoding: Array(assetBytes[countStart ..< contentEnd]),
                    as: UTF8.self
                ).trimmingCharacters(in: .whitespaces)
                embeddedCount = max(0, Int(countStr) ?? 0)
            }

            // Track `{` and `}` depth on header lines prior to
            // `Text length`.
            for i in trimmedStart ..< contentEnd {
                if assetBytes[i] == 0x7B { // "{"
                    braceDepth += 1
                    if inEmbeddedBlock && !embeddedBlockOpened
                        && braceDepth == 2 {
                        embeddedBlockOpened = true
                    }
                } else if assetBytes[i] == 0x7D { // "}"
                    if braceDepth > 0 { braceDepth -= 1 }
                    if inEmbeddedBlock && embeddedBlockOpened
                        && braceDepth == 1 {
                        embeddedEnd = i + 1
                        inEmbeddedBlock = false
                    }
                }
            }
            if lineEnd == -1 { break }
            cursor = lineEnd + 1
        }

        let embeddedBlock: [UInt8]? =
            embeddedStart >= 0 && embeddedEnd > embeddedStart
                ? Array(assetBytes[embeddedStart ..< embeddedEnd])
                : nil
        return ParsedNotecard(
            bodyText: decodeCleanUtf8(
                assetBytes, offset: startOffset,
                length: assetBytes.count - startOffset
            ),
            embeddedItemsBlock: embeddedBlock,
            embeddedItemCount: embeddedBlock != nil ? embeddedCount : 0,
            embeddedSectionPresent: embeddedStart >= 0
        )
    }

    static func extractBodyText(_ assetBytes: [UInt8]) -> String {
        parse(assetBytes).bodyText
    }

    /// Encodes a plain UTF-8 string into a standard
    /// `Linden text version 2` notecard payload. When
    /// `embeddedItemsBlock` is non-empty its raw bytes are
    /// written verbatim before `Text length` instead of an
    /// empty `count 0` block (Android PR #806).
    static func encodeLindenNotecard(
        _ bodyText: String, embeddedItemsBlock: [UInt8]? = nil
    ) -> [UInt8] {
        let utf8Body = Array(bodyText.utf8)
        let prefix = Array("Linden text version 2\n{\n".utf8)
        let embedded: [UInt8]
        if let embeddedItemsBlock, !embeddedItemsBlock.isEmpty {
            embedded = embeddedItemsBlock.last == 0x0A
                ? embeddedItemsBlock
                : embeddedItemsBlock + [0x0A]
        } else {
            embedded = Array(
                "LLEmbeddedItems version 1\n{\ncount 0\n}\n".utf8
            )
        }
        let textLengthLine = Array("Text length \(utf8Body.count)\n".utf8)
        return prefix + embedded + textLengthLine + utf8Body
            + Array("\n}\n".utf8)
    }

    /// Encodes a `Linden text version 2` notecard payload from structured
    /// embedded items, preserving untouched entries' `rawEntryBytes` verbatim.
    static func encodeLindenNotecard(
        _ bodyText: String,
        embeddedItems: [NotecardEmbeddedItemsPolicy.EmbeddedItem]
    ) -> [UInt8] {
        let block = NotecardEmbeddedItemsPolicy.encodeEmbeddedItemsBlock(embeddedItems)
        return encodeLindenNotecard(bodyText, embeddedItemsBlock: block)
    }

    /// Base Unicode Private Use Area scalar used by Second Life notecards
    /// to mark inline embedded item positions (`0xF700 + extCharIndex`).
    static let embeddedItemMarkerBase: UInt32 = 0xF700
    static let embeddedItemMarkerMax: UInt32 = 0xF7FF

    /// Replaces `0xF700...0xF7FF` inline embedded-item marker scalars in
    /// reader display text with readable `[Item Name]` labels (or removes
    /// unmatched markers) so unknown tofu glyph boxes never appear.
    static func sanitizedDisplayText(
        _ bodyText: String,
        embeddedItems: [NotecardEmbeddedItemsPolicy.EmbeddedItem] = []
    ) -> String {
        guard bodyText.unicodeScalars.contains(where: {
            $0.value >= embeddedItemMarkerBase && $0.value <= embeddedItemMarkerMax
        }) else {
            return bodyText
        }
        var nameByExtCharIndex: [Int: String] = [:]
        for item in embeddedItems where item.extCharIndex >= 0 {
            let trimmed = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                nameByExtCharIndex[item.extCharIndex] = trimmed
            }
        }
        var output = ""
        output.reserveCapacity(bodyText.count)
        for scalar in bodyText.unicodeScalars {
            if scalar.value >= embeddedItemMarkerBase && scalar.value <= embeddedItemMarkerMax {
                let markerIndex = Int(scalar.value - embeddedItemMarkerBase)
                if let name = nameByExtCharIndex[markerIndex] {
                    output.append("[\(name)]")
                }
            } else {
                output.unicodeScalars.append(scalar)
            }
        }
        return output
    }

    /// Removes the inline `0xF700 + extCharIndex` marker scalar for a deleted
    /// embedded item while leaving all other markers and body bytes intact.
    static func removingInlineMarker(
        at extCharIndex: Int,
        from bodyText: String
    ) -> String {
        guard extCharIndex >= 0,
              let targetValue = UInt32(exactly: extCharIndex).map({ embeddedItemMarkerBase + $0 }),
              targetValue <= embeddedItemMarkerMax else {
            return bodyText
        }
        guard bodyText.unicodeScalars.contains(where: { $0.value == targetValue }) else {
            return bodyText
        }
        var scalars = String.UnicodeScalarView()
        scalars.reserveCapacity(bodyText.unicodeScalars.count)
        for scalar in bodyText.unicodeScalars where scalar.value != targetValue {
            scalars.append(scalar)
        }
        return String(scalars)
    }

    /// Extracts distinct SLurl destinations embedded inside
    /// notecard body text (trunk tools/NotecardParser.kt:
    /// findAll, trim trailing `.` `,` `)` `]`, parse, distinct,
    /// first-seen order). Matches through the shell's own
    /// SlurlParser, never a second parser.
    static func extractSlurls(_ text: String) -> [SlurlDestination] {
        let pattern = #"(?:secondlife://[^\s<>"']+|hop://[^\s<>"']+|https?://maps\.secondlife\.com/secondlife/[^\s<>"']+)"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        var out: [SlurlDestination] = []
        for match in regex.matches(in: text, range: range) {
            guard let matchRange = Range(match.range, in: text) else { continue }
            let tailTrimmed = trimSlurlTail(String(text[matchRange]))
            guard let dest = SlurlParser.parseUrl(tailTrimmed), !out.contains(dest) else { continue }
            out.append(dest)
        }
        return out
    }

    /// Extracts distinct inline links (teleport SLURLs, web links, and
    /// Viewer URIs) embedded inside notecard body text in first-seen order,
    /// using the shared `InlineChatLinkParser`.
    static func extractLinks(_ text: String) -> [InlineChatLinkSpan] {
        var out: [InlineChatLinkSpan] = []
        var seenDestinations: Set<SlurlDestination> = []
        var seenViewerUris: Set<ViewerUri> = []
        var seenWebUrls: Set<String> = []

        for span in InlineChatLinkParser.parse(text) {
            switch span.kind {
            case .slurl:
                if let dest = span.slurl {
                    if seenDestinations.insert(dest).inserted {
                        out.append(span)
                    }
                } else if seenWebUrls.insert(span.url).inserted {
                    out.append(span)
                }
            case .viewerUri(let uri):
                if seenViewerUris.insert(uri).inserted {
                    out.append(span)
                }
            case .web:
                if seenWebUrls.insert(span.url).inserted {
                    out.append(span)
                }
            }
        }
        return out
    }

    /// Extracts distinct Viewer URIs (`secondlife:///app/...` and
    /// `sl:///app/...`) embedded inside notecard body text in first-seen order.
    static func extractViewerUris(_ text: String) -> [ViewerUri] {
        var out: [ViewerUri] = []
        var seen: Set<ViewerUri> = []
        for span in InlineChatLinkParser.parse(text) {
            if let uri = SlurlParser.parseViewerUri(span.url), seen.insert(uri).inserted {
                out.append(uri)
            }
        }
        return out
    }

    /// Trims trailing '.', ',', ')' and ']' — the trunk's
    /// `trimEnd('.', ',', ')', ']')`, in order, repeatedly.
    private static func trimSlurlTail(_ value: String) -> String {
        var s = value
        while let last = s.last, last == "." || last == "," || last == ")" || last == "]" {
            s.removeLast()
        }
        return s
    }

    private static func decodeCleanUtf8(_ bytes: [UInt8], offset: Int, length: Int) -> String {
        if length <= 0 { return "" }
        // Strip trailing NUL terminator if present in legacy assets.
        var actualLen = length
        while actualLen > 0 && bytes[offset + actualLen - 1] == 0 {
            actualLen -= 1
        }
        let slice = Array(bytes[offset ..< (offset + actualLen)])
        return String(decoding: slice, as: UTF8.self).replacingOccurrences(of: "\r\n", with: "\n")
    }

    private static func skipUtf8Bom(_ bytes: [UInt8]) -> Int {
        if bytes.count >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF {
            return 3
        }
        return 0
    }

    private static func skipHorizontalWhitespace(_ bytes: [UInt8], from: Int, to: Int) -> Int {
        var i = from
        while i < to && (bytes[i] == 0x20 || bytes[i] == 0x09) { i += 1 }
        return i
    }

    private static func indexOfByte(_ bytes: [UInt8], _ target: UInt8, from: Int) -> Int {
        for i in from ..< bytes.count where bytes[i] == target {
            return i
        }
        return -1
    }

    private static func startsWithAt(_ bytes: [UInt8], offset: Int, prefix: [UInt8], limit: Int? = nil) -> Bool {
        let lim = limit ?? bytes.count
        if offset < 0 || offset + prefix.count > lim { return false }
        for i in prefix.indices where bytes[offset + i] != prefix[i] {
            return false
        }
        return true
    }
}

/// Pure `ViewerAsset` LSL script download URL builder
/// (`?lsltext_id=<uuid>`) with `EndpointSecurityPolicy`
/// enforcement (session 1833), mirroring
/// `NotecardViewerAssetURL`: an opted-in cleartext
/// custom grid's cap validates, a strict grid rejects
/// it, and a stale `lsltext_id` query item is replaced,
/// never duplicated.
enum ScriptViewerAssetURL {
    static func build(
        capUrl: String,
        assetId: UUID,
        policy: EndpointSecurityPolicy
    ) -> URL? {
        let trimmed = capUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              (try? policy.validateUrl(trimmed)) != nil,
              var components = URLComponents(string: trimmed) else {
            return nil
        }
        var items = components.queryItems ?? []
        items.removeAll { $0.name == "lsltext_id" }
        items.append(URLQueryItem(name: "lsltext_id", value: assetId.uuidString.lowercased()))
        components.queryItems = items
        guard let url = components.url,
              (try? policy.validateUrl(url.absoluteString)) != nil else {
            return nil
        }
        return url
    }
}

/// Ephemeral `URLSession` configuration and request factory for
/// fetching notecards over the region `ViewerAsset` capability URL.
/// Disables `URLCache` and cookie storage so bearer capability URLs
/// and private notecard payloads are never persisted to disk.
enum NotecardFetchSession {
    static func makeConfiguration() -> URLSessionConfiguration {
        EndpointPolicySessionFactory.makeEphemeralConfiguration()
    }

    static func makeSession(policy: EndpointSecurityPolicy = .publicOnly) -> URLSession {
        EndpointPolicySessionFactory.makeSession(
            configuration: makeConfiguration(),
            policy: policy
        )
    }

    static func makeRequest(url: URL) -> URLRequest {
        URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
    }

    /// Executes a notecard or capability asset request through
    /// `PinnedHttpTransport`, enforcing resolved-IP DNS pinning and
    /// `HttpResponseCapPolicy` streaming bounds.
    static func boundedData(
        for request: URLRequest,
        policy: EndpointSecurityPolicy = .publicOnly,
        maxResponseBytes: Int = HttpResponseCapPolicy.defaultMaxResponseBytes,
        resolver: @escaping (String) throws -> [PinnedAddress] = PinnedDnsResolver.resolve
    ) async throws -> (Data, URLResponse) {
        let transport = PinnedHttpTransport(
            endpointPolicy: policy,
            resolver: resolver
        )
        let (data, response) = try await transport.execute(
            request: request,
            maxResponseBytes: maxResponseBytes
        )
        return (data, response)
    }

    /// Downloads LSL script source via `ViewerAsset?lsltext_id=<uuid>`.
    /// Routes through `PinnedHttpTransport` by default; when a `URLSession` is
    /// explicitly supplied (for example in `URLProtocol`-stubbed tests), uses
    /// that redirect-guarded session without invalidating it.
    static func fetchScriptSource(
        assetId: UUID,
        viewerAssetCapUrl: String,
        policy: EndpointSecurityPolicy,
        session: URLSession? = nil,
        resolver: @escaping (String) throws -> [PinnedAddress] = PinnedDnsResolver.resolve
    ) async throws -> String {
        guard let url = ScriptViewerAssetURL.build(
            capUrl: viewerAssetCapUrl, assetId: assetId,
            policy: policy
        ) else {
            throw InventoryBridgeError.badCapUrl
        }
        let request = makeRequest(url: url)
        let (data, response): (Data, URLResponse)
        if let session {
            (data, response) = try await session.boundedData(
                for: request,
                maxResponseBytes: HttpResponseCapPolicy.maxCapabilityResponseBytes
            )
        } else {
            (data, response) = try await boundedData(
                for: request,
                policy: policy,
                maxResponseBytes: HttpResponseCapPolicy.maxCapabilityResponseBytes,
                resolver: resolver
            )
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200 ..< 300).contains(status) else {
            throw InventoryBridgeError.notecardFetchFailed(status)
        }
        return String(decoding: data, as: UTF8.self)
    }
}

private extension Int {
    /// Clamps to a closed range (the trunk's coerceAtLeast /
    /// coerceAtMost pair, in one call).
    func clamped(to range: ClosedRange<Int>) -> Int {
        Swift.min(Swift.max(self, range.lowerBound), range.upperBound)
    }
}
