// Mirror cycle 473 (iOS): Android PR #190 merge 1878bf86
// "feat(inventory): add tabs, filters, outbound sharing, item
// properties, and background crawler", translated to iOS
// parameters: touch, single-window phone/tablet, safe-area
// segmented tab bar + sheet (never Android Compose/bottom-sheet,
// never macOS window/menu), strict lifecycle (crawler intent
// stops on sheet dismissal, backgrounding, disconnect/logout).
// Credited prior work, not duplicated: Inventory.swift snapshot /
// masks / protected folders / COF / trash / search (Apple #76
// snapshot lineage), InventoryStreamingPolicy received-items
// folder (FT_INBOX 50) + CRC, WearableResolutionPolicy AT_LINK.
// This file adds only the PR #190 delta as pure policy; live
// SessionBridge wiring (share send, AIS/UDP properties update,
// FetchInventoryDescendents2 crawl) is catch-up.
// UNVERIFIED-ON-APPLE (no Xcode); Appetize verdict owed.

import Foundation

// MARK: - Permission bitmask (Android InventoryPermissions)

enum InventoryPermissions {
    static let permTransfer: UInt32 = 0x0000_2000
    static let permModify: UInt32 = 0x0000_4000
    static let permCopy: UInt32 = 0x0000_8000
    static let permMove: UInt32 = 0x0008_0000
    static let permAll: UInt32 = 0x7FFF_FFFF
    static let permCMT: UInt32 = permCopy | permModify | permTransfer
}

extension InventoryItemInfo {
    var isLink: Bool { assetType == 24 || assetType == 25 }
    var canOwnerCopy: Bool { ownerMask & InventoryPermissions.permCopy != 0 }
    var canOwnerModify: Bool { ownerMask & InventoryPermissions.permModify != 0 }
    var canOwnerTransfer: Bool { ownerMask & InventoryPermissions.permTransfer != 0 }
    /// Android `effectiveAllowedMask()`: owner & base — the ceiling
    /// for next-owner/group/everyone; never widens either mask.
    func effectiveAllowedMask() -> UInt32 { ownerMask & baseMask }
}

// MARK: - Tabs + filters (Android InventoryTab / FilterState)

enum InventoryTab: CaseIterable, Equatable {
    case all, recent, worn, inbox
}

enum InventoryAssetFilter: CaseIterable, Equatable {
    case all, clothing, objects, landmarks, notecards, textures, animations

    func matches(effectiveAssetType: Int) -> Bool {
        switch self {
        case .all: return true
        case .clothing: return effectiveAssetType == 5 || effectiveAssetType == 13
        case .objects: return effectiveAssetType == 6 || effectiveAssetType == 49
        case .landmarks: return effectiveAssetType == 3
        case .notecards: return effectiveAssetType == 7
        case .textures: return effectiveAssetType == 0
        case .animations: return effectiveAssetType == 20 || effectiveAssetType == 21
        }
    }
}

enum InventoryPermissionFilter: CaseIterable, Equatable, Hashable, Sendable {
    case transferable, copyable, modifiable
}

enum InventoryCreatorFilter: String, CaseIterable, Equatable, Hashable, Sendable {
    case all
    case createdByMe
    case createdByOthers
}

enum InventoryLinkFilter: String, CaseIterable, Equatable, Hashable, Sendable {
    case include
    case hide
    case onlyLinks
}

struct InventoryFilterState: Equatable {
    var tab: InventoryTab = .all
    var assetFilter: InventoryAssetFilter = .all
    var permissionFilters: Set<InventoryPermissionFilter> = []
    var creatorFilter: InventoryCreatorFilter = .all
    var linkFilter: InventoryLinkFilter = .include
    var searchScope: InventorySearchScope = .all
    var includeTrash: Bool = false
    /// Creation-date / Since Logoff filter (cycle 972 policy,
    /// wired session 1837). Inactive by default; the anchors are
    /// session state supplied to matchesFilters, never stored
    /// in the filter itself.
    var dateFilter = InventoryDateFilter()

    var hasActiveItemFilter: Bool {
        assetFilter != .all
            || !permissionFilters.isEmpty
            || creatorFilter != .all
            || linkFilter != .include
            || dateFilter.isActive
    }

    var activeFilterCount: Int {
        permissionFilters.count
            + (creatorFilter != .all ? 1 : 0)
            + (linkFilter != .include ? 1 : 0)
            + (searchScope != .all ? 1 : 0)
            + (dateFilter.isActive ? 1 : 0)
    }

    func resettingItemFilters() -> InventoryFilterState {
        var next = self
        next.assetFilter = .all
        next.permissionFilters = []
        next.creatorFilter = .all
        next.linkFilter = .include
        next.searchScope = .all
        next.dateFilter = InventoryDateFilter()
        return next
    }
}

enum InventoryDualPanePolicy {
    private static let minimumDualPaneWidthPt: Double = 640

    static func supportsDualPane(
        availableWidth: Double,
        isCompactHorizontalSizeClass: Bool
    ) -> Bool {
        guard !isCompactHorizontalSizeClass else { return false }
        return availableWidth >= minimumDualPaneWidthPt
    }

    static func canMoveToOtherPane(
        state: InventorySnapshot,
        target: InventoryTarget,
        destinationFolderId: UUID?
    ) -> Bool {
        guard let destinationFolderId,
              state.folders[destinationFolderId] != nil else {
            return false
        }
        let caps = InventoryActionLogic.capabilitiesFor(state: state, target: target)
        guard caps.canMove else { return false }
        let movingFolderId: UUID?
        let currentParentId: UUID?
        switch target {
        case .folder(let folder):
            movingFolderId = folder.id
            currentParentId = folder.parentId
        case .item(let item):
            movingFolderId = nil
            currentParentId = item.parentId
        }
        if currentParentId == destinationFolderId {
            return false
        }
        return state.eligibleMoveTargets(movingFolderId: movingFolderId)
            .contains { $0.id == destinationFolderId }
    }
}

enum InventoryTabsPolicy {
    static let ftInbox = MarketplaceFolderType.inbox
    static let ftOutbox = MarketplaceFolderType.outbox
    static let ftMarketplaceListings = MarketplaceFolderType.listings
    static let ftMarketplaceStock = MarketplaceFolderType.stock
    static let ftMarketplaceVersion = MarketplaceFolderType.version

    static func receivedItemsFolderId(_ state: InventorySnapshot) -> UUID? {
        state.inboxFolderId() ?? state.folders.values.first { $0.typeDefault == ftInbox }?.id
    }

    static func outboxFolderId(_ state: InventorySnapshot) -> UUID? {
        state.outboxFolderId() ?? state.folders.values.first { $0.typeDefault == ftOutbox }?.id
    }

    static func marketplaceListingsFolderId(_ state: InventorySnapshot) -> UUID? {
        state.marketplaceListingsFolderId()
            ?? state.folders.values.first { $0.typeDefault == ftMarketplaceListings }?.id
    }

    static func matchesFilters(state: InventorySnapshot,
                               item: InventoryItemInfo,
                               query: String,
                               filter: InventoryFilterState,
                               selfId: UUID? = nil,
                               nowEpochSec: Int64 = Int64(
                                   Date().timeIntervalSince1970
                               ),
                               lastLogoffEpochSec: Int64? = nil,
                               loginEpochSec: Int64? = nil) -> Bool {
        switch filter.linkFilter {
        case .include:
            break
        case .hide:
            if item.isLink { return false }
        case .onlyLinks:
            if !item.isLink { return false }
        }
        let resolved = state.resolveLinkedItem(item)
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty,
           !state.matchesSearchQuery(item, query: trimmed, scope: filter.searchScope) {
            return false
        }
        guard filter.assetFilter.matches(
            effectiveAssetType: state.effectiveAssetType(item)
        ) else { return false }
        for permission in filter.permissionFilters {
            switch permission {
            case .transferable where !resolved.canOwnerTransfer: return false
            case .copyable where !resolved.canOwnerCopy: return false
            case .modifiable where !resolved.canOwnerModify: return false
            default: break
            }
        }
        switch filter.creatorFilter {
        case .all:
            break
        case .createdByMe:
            guard let selfId else { return false }
            let effectiveCreator = resolved.creatorId != InventoryStreaming.nullUuid
                ? resolved.creatorId : item.creatorId
            if effectiveCreator != selfId { return false }
        case .createdByOthers:
            guard let selfId else { return false }
            let effectiveCreator = resolved.creatorId != InventoryStreaming.nullUuid
                ? resolved.creatorId : item.creatorId
            if effectiveCreator == selfId { return false }
        }
        // Session 1837: creation-date / Since Logoff rule. The
        // resolved item's date governs (a link matches on its
        // target, like the permission/creator rules above).
        // Since Logoff with no anchor matches nothing (cycle 972
        // defect fix), so callers must thread the session
        // anchors through; age windows only need `now`.
        guard filter.dateFilter.matches(
            creationDateSec: resolved.creationDate,
            nowEpochSec: nowEpochSec,
            lastLogoffEpochSec: lastLogoffEpochSec,
            loginEpochSec: loginEpochSec
        ) else { return false }
        return true
    }

    static func allLoadedItems(state: InventorySnapshot,
                               excludeTrash: Bool) -> [InventoryItemInfo] {
        var seen = Set<UUID>()
        var result: [InventoryItemInfo] = []
        for folderId in state.items.keys.sorted(by: { $0.uuidString < $1.uuidString }) {
            for item in state.items[folderId] ?? [] {
                if excludeTrash && state.isItemInTrash(item) { continue }
                if seen.insert(item.id).inserted { result.append(item) }
            }
        }
        return result
    }

    private static func byRecent(_ items: [InventoryItemInfo]) -> [InventoryItemInfo] {
        items.sorted {
            $0.creationDate != $1.creationDate
                ? $0.creationDate > $1.creationDate
                : $0.name.lowercased() < $1.name.lowercased()
        }
    }

    /// Tab resolution. `.all` delegates to the credited
    /// InventoryActionLogic folder/search behaviour; worn ids are
    /// the live worn-wearable item ids from the bridge (deduped,
    /// then COF contents), mirroring Android's two sources.
    static func resolveVisibleEntries(state: InventorySnapshot,
                                      currentFolderId: UUID,
                                      query: String,
                                      filter: InventoryFilterState,
                                      wornItemIds: [UUID] = [],
                                      selfId: UUID? = nil,
                                      nowEpochSec: Int64 = Int64(
                                          Date().timeIntervalSince1970
                                      ),
                                      lastLogoffEpochSec: Int64? = nil,
                                      loginEpochSec: Int64? = nil) -> InventoryVisibleEntries {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        switch filter.tab {
        case .all:
            if !filter.hasActiveItemFilter {
                return InventoryActionLogic.resolveVisibleEntries(
                    state: state,
                    currentFolderId: currentFolderId,
                    query: query,
                    searchScope: filter.searchScope
                )
            }
            let items = allLoadedItems(state: state, excludeTrash: !filter.includeTrash)
                .filter {
                    matchesFilters(
                        state: state,
                        item: $0,
                        query: trimmed,
                        filter: filter,
                        selfId: selfId,
                        nowEpochSec: nowEpochSec,
                        lastLogoffEpochSec: lastLogoffEpochSec,
                        loginEpochSec: loginEpochSec
                    )
                }
            return InventoryVisibleEntries(
                isGlobalSearch: true, folders: [], items: byRecent(items)
            )
        case .recent:
            let items = allLoadedItems(state: state, excludeTrash: !filter.includeTrash)
                .filter {
                    (filter.linkFilter != .include || !$0.isLink) && matchesFilters(
                        state: state,
                        item: $0,
                        query: trimmed,
                        filter: filter,
                        selfId: selfId,
                        nowEpochSec: nowEpochSec,
                        lastLogoffEpochSec: lastLogoffEpochSec,
                        loginEpochSec: loginEpochSec
                    )
                }
            return InventoryVisibleEntries(
                isGlobalSearch: true, folders: [], items: byRecent(items)
            )
        case .worn:
            var seen = Set<UUID>()
            var worn: [InventoryItemInfo] = []
            func add(_ item: InventoryItemInfo) {
                let resolved = state.resolveLinkedItem(item)
                if seen.insert(resolved.id).inserted,
                   matchesFilters(
                       state: state,
                       item: resolved,
                       query: trimmed,
                       filter: filter,
                       selfId: selfId,
                       nowEpochSec: nowEpochSec,
                       lastLogoffEpochSec: lastLogoffEpochSec,
                       loginEpochSec: loginEpochSec
                   ) {
                    worn.append(resolved)
                }
            }
            let byId = Dictionary(
                allLoadedItems(state: state, excludeTrash: false).map { ($0.id, $0) },
                uniquingKeysWith: { first, _ in first }
            )
            for id in wornItemIds { if let item = byId[id] { add(item) } }
            if let cof = state.currentOutfitFolderId() {
                for item in state.items[cof] ?? [] { add(item) }
            }
            return InventoryVisibleEntries(
                isGlobalSearch: true, folders: [], items: worn
            )
        case .inbox:
            guard let inbox = receivedItemsFolderId(state) else {
                return InventoryVisibleEntries(
                    isGlobalSearch: false, folders: [], items: []
                )
            }
            let folders = filter.hasActiveItemFilter ? [] :
                state.children(of: inbox).filter {
                    trimmed.isEmpty
                        || $0.name.localizedCaseInsensitiveContains(trimmed)
                        || (
                            (filter.searchScope == .all || filter.searchScope == .uuid)
                                && $0.id.uuidString.localizedCaseInsensitiveContains(trimmed)
                        )
                }
            let items = (state.items[inbox] ?? [])
                .filter {
                    matchesFilters(
                        state: state,
                        item: $0,
                        query: trimmed,
                        filter: filter,
                        selfId: selfId,
                        nowEpochSec: nowEpochSec,
                        lastLogoffEpochSec: lastLogoffEpochSec,
                        loginEpochSec: loginEpochSec
                    )
                }
            return InventoryVisibleEntries(
                isGlobalSearch: false, folders: folders, items: byRecent(items)
            )
        }
    }
}

// MARK: - Sharing guards + properties intent

struct InventoryShareCapabilities: Equatable {
    let canShare: Bool
    let requiresNoCopyTransferConfirm: Bool
    let canViewProperties: Bool
}

enum InventorySharingPolicy {
    static func capabilities(state: InventorySnapshot,
                             target: InventoryTarget) -> InventoryShareCapabilities {
        switch target {
        case .folder(let folder):
            let blocked = state.isProtectedFolder(folder.id)
                || state.isFolderInTrash(folder.id)
                || folder.typeDefault == 14
                || state.isCurrentOutfitFolder(folder.id)
            return InventoryShareCapabilities(
                canShare: !blocked,
                requiresNoCopyTransferConfirm: false,
                canViewProperties: false
            )
        case .item(let item):
            let transferable = !state.isItemInTrash(item)
                && !state.isItemInCurrentOutfit(item)
                && !item.isLink && item.canOwnerTransfer
            return InventoryShareCapabilities(
                canShare: transferable,
                requiresNoCopyTransferConfirm: transferable && !item.canOwnerCopy,
                canViewProperties: true
            )
        }
    }
}

/// Android InventoryItemPropertiesUpdate; nil = unchanged.
struct InventoryItemPropertiesUpdate: Equatable {
    var name: String?
    var description: String?
    var nextOwnerMask: UInt32?
    var groupMask: UInt32?
    var everyoneMask: UInt32?
    var saleType: Int?
    var salePrice: Int?
    var groupId: UUID?
    var groupOwned: Bool?
}

enum InventoryPropertiesPolicy {
    /// Clamp requested CMT bits to effectiveAllowedMask, preserving
    /// non-CMT bits of the current mask (Android ViewerSession
    /// sanitisation verbatim); invalid sale fields reject (nil).
    static func sanitized(item: InventoryItemInfo,
                          update: InventoryItemPropertiesUpdate) -> InventoryItemPropertiesUpdate? {
        if let saleType = update.saleType, !(0 ... 3).contains(saleType) { return nil }
        if let salePrice = update.salePrice, salePrice < 0 { return nil }
        let allowed = item.effectiveAllowedMask()
        func clamp(_ requested: UInt32?, current: UInt32) -> UInt32? {
            requested.map {
                ($0 & allowed) | (current & ~InventoryPermissions.permCMT)
            }
        }
        return InventoryItemPropertiesUpdate(
            name: update.name?.trimmingCharacters(in: .whitespacesAndNewlines),
            description: update.description,
            nextOwnerMask: clamp(update.nextOwnerMask, current: item.nextOwnerMask),
            groupMask: clamp(update.groupMask, current: item.groupMask),
            everyoneMask: clamp(update.everyoneMask, current: item.everyoneMask),
            saleType: update.saleType, salePrice: update.salePrice,
            groupId: update.groupId, groupOwned: update.groupOwned
        )
    }
}

// MARK: - Background crawler bounds

struct InventoryCrawlProgress: Equatable {
    var isCrawling: Bool = false
    var loadedFolders: Int = 0
    var totalFolders: Int = 0
    var indexedItems: Int = 0
}

enum InventoryCrawlerPolicy {
    static let defaultBatchSize = 8
    static let defaultMaxConcurrentBatches = 2
    static let defaultBatchDelayMs = 50

    /// Android bounds: batch coerceIn(1,8), concurrency (1,2).
    static func clampedBounds(batchSize: Int,
                              maxConcurrentBatches: Int) -> (batch: Int, concurrency: Int) {
        (min(max(batchSize, 1), 8), min(max(maxConcurrentBatches, 1), 2))
    }

    /// Start only when connected, capability present, not already
    /// crawling (Android startInventoryCrawl guards).
    static func shouldStart(isConnected: Bool,
                            hasFetchDescendentsCapability: Bool,
                            alreadyCrawling: Bool) -> Bool {
        isConnected && hasFetchDescendentsCapability && !alreadyCrawling
    }

    /// iOS lifecycle translation: stop on inventory sheet dismissal,
    /// app backgrounding, disconnect/logout (Android: dispose +
    /// disconnect). Pure decision; bridge owns the task.
    enum StopReason: Equatable {
        case sheetDismissed, appBackgrounded, disconnected, completed
    }

    static func stoppedProgress(_ progress: InventoryCrawlProgress) -> InventoryCrawlProgress {
        var stopped = progress
        stopped.isCrawling = false
        return stopped
    }

    static func unloadedFolderIds(state: InventorySnapshot,
                                  attempted: Set<UUID>) -> [UUID] {
        state.folders.keys
            .filter { !state.loaded.contains($0) && !attempted.contains($0) }
            .sorted { $0.uuidString < $1.uuidString }
    }
}
