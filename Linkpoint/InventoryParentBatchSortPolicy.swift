// Linkpoint for iOS — inventory item->parent index and
// sort-touched-folders-once-per-batch live merge (mirror
// cycle 483).
//
// Swift translation of Android PR #194, merge c47f9d33
// "perf(core): index inventory item parent folders and sort
// touched folders once per batch" (feature parent ee0b345c;
// merge diff vs first parent 7ba8e83b: 4 files +462/-73 —
// ViewerSession.kt +165/-69, CofSyncCoordinator.kt +15/-4,
// SharedTextureStreamer.kt +7, InventoryLiveMergeTest.kt
// +275; read exactly via PAT gh.py, GH_LIMIT=1000000,
// STATUS 200). PR #197 (75b2f526, rulesets/Dependabot) is
// tooling-only, no iOS surface.
//
// Android semantics mirrored: a HashMap<UUID,UUID>
// itemParentIndex guarded by one inventoryLock serializing
// every _inventory mutation (updateInventoryState); index
// maintained on login reset (clear), synthetic/favourite
// insert, folder delete/purge subtree, item move/copy/link,
// item remove, no-copy give-away removal, shape/upload/
// create-item insert, folder-emptying, fetched-items merge,
// FetchInventoryDescendents2 folder replacement, and COF
// add/remove via CofSyncCoordinator callbacks
// (onItemsAddedToFolder only for actually-missing entries;
// onItemsRemovedFromFolder guarded by index==folder).
// mergeLiveInventoryUpdate: empty batch is a no-op with no
// delivery event; null-id folders and null id/parent items
// skipped; folder typeDefault -1 / blank name / version 0 /
// nil parent / descendents -1 keep prior values; item
// crc32 0 computed; replaceItemIds resolved O(1) via the
// index; a moved item is removed from its indexed prior
// folder only (no scan of every folder); same-folder
// replacement is in place; each destination folder is
// sorted ONCE after the whole batch (foldersToSort), by
// name.lowercase() only; source folders are not re-sorted
// (removal preserves order). No batch-size limit is added.
//
// Credited existing iOS surfaces (not re-derived): cycle
// 462 InventoryStreaming.mergeLiveInventoryUpdate (same
// folder-merge/null/crc/event rules, but O(folders) scan
// per item and a sort per item — the exact cost PR #194
// removes), InventorySnapshot/InventoryItemInfo
// (Inventory.swift), cycles 473/474
// InventoryTabsSharingPolicy (tabs/filters/sharing; its
// case-fold sort is a display sort, untouched here), D83-1
// id tie-break for equal lowercased names. This chunk is
// the indexed batch state those surfaces lacked; wiring it
// as the session's live inventory store is base U-67.
//
// Defects in PR #194 NOT copied: (1) sort key is lowercase
// name only — equal names keep insertion/replacement-slot
// order and can flicker across re-reads; iOS keeps the
// D83-1 uuidString tie-break. (2) A cross-folder move does
// not add the source folder to touchedFolders, so observers
// of the source folder are never notified; iOS touches it.
// (3) Same-folder duplicate entries survive (indexOfFirst
// replaces one); a pre-existing copy in a second folder is
// orphaned forever because the index names one parent; iOS
// collapses duplicates deterministically at state build and
// on same-folder replace, recording duplicateItemIds.
// (4) The fetched-items path still sorts per item; iOS
// batch-sorts it once. (5) Fetched items skip only null id,
// so a null parent would be indexed; iOS skips both.
// (6) replaceItemIds drops the index entry even when the
// item is absent from its indexed folder, silently losing
// tracking; iOS reports such ids in staleReplaceIds.
// (7) The Android benchmark test asserts wall-clock
// <10 ms median — flaky under CI load; iOS asserts sort
// pass counts instead. (8) SharedTextureStreamer dedupe
// early-return in the same merge is texture-pool logic,
// not inventory; not mirrored here (texture cycle owns it).
//
// iOS translation, never a macOS/Android copy: a pure value
// state the single-window shell owns on the main actor —
// main-actor serialization replaces Android's synchronized
// lock, so no lock type crosses the bridge; touch, safe
// areas and lifecycle do not touch this layer, and merges
// only run while the app is active and connected (caller
// gates). Swift + SwiftUI, Filament Metal, base
// iosArm64/iosSimulatorArm64 XCFramework. No Xcode here:
// Apple proof pending, UNVERIFIED-ON-APPLE.

import Foundation

extension InventoryItemInfo {
    /// Copy filed under a different parent (the snapshot
    /// item's parentId is immutable; moves rebuild it).
    func withParent(_ parent: UUID) -> InventoryItemInfo {
        InventoryItemInfo(
            id: id, parentId: parent, name: name,
            assetType: assetType, description: description,
            assetId: assetId, invType: invType, flags: flags,
            creatorId: creatorId, ownerId: ownerId,
            lastOwnerId: lastOwnerId, groupId: groupId,
            groupOwned: groupOwned, baseMask: baseMask,
            ownerMask: ownerMask, groupMask: groupMask,
            everyoneMask: everyoneMask,
            nextOwnerMask: nextOwnerMask, saleType: saleType,
            salePrice: salePrice, creationDate: creationDate,
            crc32: crc32
        )
    }
}

/// Indexed inventory state: folders + items by folder + the
/// item->parent index, mutated in batches that sort each
/// touched destination folder exactly once.
struct InventoryParentBatchState: Equatable {
    var rootId: UUID?
    private(set) var folders: [UUID: InventoryFolderInfo]
    private(set) var items: [UUID: [InventoryItemInfo]]
    var loaded: Set<UUID>
    /// item id -> containing folder id (Android
    /// itemParentIndex). Invariant: exactly the ids present
    /// in `items`, each naming its containing folder.
    private(set) var parentByItem: [UUID: UUID]
    /// Ids found in more than one place when the state was
    /// built (collapsed to the first folder in uuidString
    /// order); empty for a consistent snapshot.
    private(set) var duplicateItemIds: Set<UUID>
    /// Destination folders sorted by the most recent batch,
    /// in first-touch order — one sort pass each.
    private(set) var lastBatchSortedFolders: [UUID] = []
    /// Cumulative folder sort passes (the measurable form
    /// of "sort once per batch", replacing a timing assert).
    private(set) var totalSortPasses: Int = 0

    static func == (lhs: InventoryParentBatchState,
                    rhs: InventoryParentBatchState) -> Bool {
        lhs.rootId == rhs.rootId && lhs.folders == rhs.folders
            && lhs.items == rhs.items && lhs.loaded == rhs.loaded
            && lhs.parentByItem == rhs.parentByItem
    }

    init(snapshot: InventorySnapshot) {
        rootId = snapshot.rootId
        folders = snapshot.folders
        loaded = snapshot.loaded
        var index: [UUID: UUID] = [:]
        var duplicates: Set<UUID> = []
        var cleaned: [UUID: [InventoryItemInfo]] = [:]
        for folderId in snapshot.items.keys.sorted(
            by: { $0.uuidString < $1.uuidString }
        ) {
            var seen: Set<UUID> = []
            var list: [InventoryItemInfo] = []
            for item in snapshot.items[folderId] ?? [] {
                if index[item.id] != nil || seen.contains(item.id) {
                    duplicates.insert(item.id)
                    continue
                }
                seen.insert(item.id)
                index[item.id] = folderId
                list.append(item.parentId == folderId
                    ? item : item.withParent(folderId))
            }
            cleaned[folderId] = list
        }
        items = cleaned
        parentByItem = index
        duplicateItemIds = duplicates
    }

    var snapshot: InventorySnapshot {
        InventorySnapshot(rootId: rootId, folders: folders,
                          items: items, loaded: loaded)
    }

    func parent(of itemId: UUID) -> UUID? { parentByItem[itemId] }

    /// Index/items invariant check for tests and debug.
    var indexIsConsistent: Bool {
        var count = 0
        for (folderId, list) in items {
            for item in list {
                count += 1
                if parentByItem[item.id] != folderId { return false }
                if item.parentId != folderId { return false }
            }
        }
        return count == parentByItem.count
    }

    /// Deterministic order: lowercased name, id tie-break
    /// (D83-1; Android sorts by lowercase name only).
    static func itemOrder(_ a: InventoryItemInfo,
                          _ b: InventoryItemInfo) -> Bool {
        let an = a.name.lowercased()
        let bn = b.name.lowercased()
        if an != bn { return an < bn }
        return a.id.uuidString < b.id.uuidString
    }

    private mutating func sortFoldersOnce(_ ordered: [UUID]) {
        lastBatchSortedFolders = ordered
        for folderId in ordered {
            items[folderId]?.sort(by: Self.itemOrder)
            totalSortPasses += 1
        }
    }

    /// Login reset: new skeleton, empty items, index
    /// cleared (Android clears itemParentIndex on login).
    mutating func resetForLogin(
        rootId: UUID?, folders: [InventoryFolderInfo]
    ) {
        self.rootId = rootId
        self.folders = Dictionary(
            folders.map { ($0.id, $0) },
            uniquingKeysWith: { _, last in last }
        )
        items = [:]
        loaded = []
        parentByItem = [:]
        duplicateItemIds = []
        lastBatchSortedFolders = []
    }

    /// Live merge (UpdateCreateInventoryItem /
    /// BulkUpdateInventory): indexed moves, destination
    /// folders sorted once at the end. Returns the delivery
    /// event, or nil for an empty batch. `staleReplaceIds`
    /// names replace ids whose index entry pointed at a
    /// folder not containing them (Android drops these
    /// silently).
    mutating func mergeLive(
        folders incomingFolders: [InventoryFolderInfo],
        items incomingItems: [InventoryItemInfo],
        replaceItemIds: Set<UUID> = []
    ) -> (event: InventoryDeliveryEvent,
          staleReplaceIds: Set<UUID>)? {
        if incomingFolders.isEmpty && incomingItems.isEmpty
            && replaceItemIds.isEmpty { return nil }
        var touched: Set<UUID> = []
        var stale: Set<UUID> = []
        for folder in incomingFolders {
            if folder.id == InventoryStreaming.nullUuid { continue }
            let prior = folders[folder.id]
            let effectiveParent = folder.parentId ?? prior?.parentId
            folders[folder.id] = InventoryFolderInfo(
                id: folder.id, parentId: effectiveParent,
                name: folder.name.isEmpty
                    ? (prior?.name ?? "") : folder.name,
                typeDefault: folder.typeDefault != -1
                    ? folder.typeDefault : (prior?.typeDefault ?? -1),
                version: folder.version != 0
                    ? folder.version : (prior?.version ?? 0)
            )
            touched.insert(folder.id)
            if let effectiveParent { touched.insert(effectiveParent) }
        }
        for replaceId in replaceItemIds {
            guard let priorFolder = parentByItem[replaceId] else {
                stale.insert(replaceId)
                continue
            }
            parentByItem.removeValue(forKey: replaceId)
            if items[priorFolder]?.contains(
                where: { $0.id == replaceId }
            ) == true {
                items[priorFolder]?.removeAll { $0.id == replaceId }
                touched.insert(priorFolder)
            } else {
                stale.insert(replaceId)
            }
        }
        var foldersToSort: [UUID] = []
        var sortSet: Set<UUID> = []
        for raw in incomingItems {
            if raw.id == InventoryStreaming.nullUuid
                || raw.parentId == InventoryStreaming.nullUuid {
                continue
            }
            var item = raw
            if item.crc32 == 0 { item.crc32 = item.computeCrc32() }
            let priorFolder = parentByItem[item.id]
            if let priorFolder, priorFolder != item.parentId {
                items[priorFolder]?.removeAll { $0.id == item.id }
                touched.insert(priorFolder)
            }
            var dest = items[item.parentId] ?? []
            if priorFolder == item.parentId,
               let existing = dest.firstIndex(
                   where: { $0.id == item.id }
               ) {
                dest[existing] = item
                // Collapse any same-folder duplicates.
                var seen = false
                dest = dest.filter {
                    if $0.id != item.id { return true }
                    if seen { return false }
                    seen = true
                    return true
                }
            } else {
                dest.removeAll { $0.id == item.id }
                dest.append(item)
            }
            items[item.parentId] = dest
            parentByItem[item.id] = item.parentId
            if sortSet.insert(item.parentId).inserted {
                foldersToSort.append(item.parentId)
            }
            touched.insert(item.parentId)
        }
        sortFoldersOnce(foldersToSort)
        return (InventoryDeliveryEvent(
            folderIds: touched, folders: incomingFolders,
            items: incomingItems
        ), stale)
    }

    /// Fetched-items merge (Android's per-item-sort path,
    /// batch-sorted here): indexed dedupe across folders,
    /// null id/parent skipped, destinations sorted once.
    mutating func applyFetchedItems(
        _ fetched: [InventoryItemInfo]
    ) -> Set<UUID> {
        var touched: Set<UUID> = []
        var foldersToSort: [UUID] = []
        var sortSet: Set<UUID> = []
        for raw in fetched {
            if raw.id == InventoryStreaming.nullUuid
                || raw.parentId == InventoryStreaming.nullUuid {
                continue
            }
            if let priorFolder = parentByItem[raw.id],
               priorFolder != raw.parentId {
                items[priorFolder]?.removeAll { $0.id == raw.id }
                touched.insert(priorFolder)
            }
            var dest = items[raw.parentId] ?? []
            dest.removeAll { $0.id == raw.id }
            dest.append(raw)
            items[raw.parentId] = dest
            parentByItem[raw.id] = raw.parentId
            if sortSet.insert(raw.parentId).inserted {
                foldersToSort.append(raw.parentId)
            }
            touched.insert(raw.parentId)
        }
        sortFoldersOnce(foldersToSort)
        return touched
    }

    /// FetchInventoryDescendents2 replacement: refreshed
    /// folders' contents are replaced wholesale and removed
    /// folders dropped; the index is unregistered for every
    /// displaced item and registered for every new one.
    /// Item parent fields are normalized to their folder key
    /// (Android registers under the key regardless).
    mutating func replaceFolderContents(
        _ newItems: [UUID: [InventoryItemInfo]],
        removedFolderIds: Set<UUID> = []
    ) {
        for folderId in removedFolderIds.union(newItems.keys) {
            for item in items[folderId] ?? []
                where parentByItem[item.id] == folderId {
                parentByItem.removeValue(forKey: item.id)
            }
        }
        for folderId in removedFolderIds {
            items.removeValue(forKey: folderId)
            folders.removeValue(forKey: folderId)
            loaded.remove(folderId)
        }
        var ordered: [UUID] = []
        for folderId in newItems.keys.sorted(
            by: { $0.uuidString < $1.uuidString }
        ) {
            var list: [InventoryItemInfo] = []
            var seen: Set<UUID> = []
            for raw in newItems[folderId] ?? [] {
                if raw.id == InventoryStreaming.nullUuid
                    || seen.contains(raw.id) { continue }
                if let prior = parentByItem[raw.id],
                   prior != folderId {
                    items[prior]?.removeAll { $0.id == raw.id }
                }
                seen.insert(raw.id)
                list.append(raw.withParent(folderId))
                parentByItem[raw.id] = folderId
            }
            items[folderId] = list
            ordered.append(folderId)
        }
        sortFoldersOnce(ordered)
    }

    /// COF/synthetic/copy/link/upload insert: only ids not
    /// already in the folder are added (Android COF callback
    /// fires only for missing entries); returns added ids.
    @discardableResult
    mutating func registerAdded(
        folderId: UUID, newItems: [InventoryItemInfo]
    ) -> [UUID] {
        var dest = items[folderId] ?? []
        var existing = Set(dest.map(\.id))
        var added: [UUID] = []
        for raw in newItems
            where raw.id != InventoryStreaming.nullUuid
            && !existing.contains(raw.id) {
            if let prior = parentByItem[raw.id], prior != folderId {
                items[prior]?.removeAll { $0.id == raw.id }
            }
            dest.append(raw.withParent(folderId))
            parentByItem[raw.id] = folderId
            existing.insert(raw.id)
            added.append(raw.id)
        }
        items[folderId] = dest
        sortFoldersOnce(added.isEmpty ? [] : [folderId])
        return added
    }

    /// COF removal: an id is unregistered only when the
    /// index still names this folder (Android guard).
    mutating func unregisterRemoved(
        folderId: UUID, itemIds: [UUID]
    ) {
        let removing = Set(itemIds)
        items[folderId]?.removeAll { removing.contains($0.id) }
        for id in itemIds where parentByItem[id] == folderId {
            parentByItem.removeValue(forKey: id)
        }
        lastBatchSortedFolders = []
    }

    /// Single-item removal wherever the index places it.
    mutating func removeItem(_ itemId: UUID) {
        if let folderId = parentByItem.removeValue(forKey: itemId) {
            items[folderId]?.removeAll { $0.id == itemId }
        }
        lastBatchSortedFolders = []
    }

    /// Folder delete/purge: drop the given folder ids'
    /// contents and unregister exactly the items the index
    /// places there. `keepFolderIds` (purge target) stay as
    /// empty folders; the rest are removed entirely.
    mutating func deleteFolders(
        _ folderIds: Set<UUID>, keepFolderIds: Set<UUID> = []
    ) {
        for folderId in folderIds {
            for item in items[folderId] ?? []
                where parentByItem[item.id] == folderId {
                parentByItem.removeValue(forKey: item.id)
            }
            if keepFolderIds.contains(folderId) {
                items[folderId] = []
            } else {
                items.removeValue(forKey: folderId)
                folders.removeValue(forKey: folderId)
                loaded.remove(folderId)
            }
        }
        lastBatchSortedFolders = []
    }
}
