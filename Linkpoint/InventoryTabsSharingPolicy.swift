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

    /// Android `InventoryLinkFilter.matches` (s2017):
    /// include = SHOW_LINKS, hide = HIDE_LINKS,
    /// onlyLinks = ONLY_LINKS.
    func matches(isLink: Bool) -> Bool {
        switch self {
        case .include: return true
        case .hide: return !isLink
        case .onlyLinks: return isLink
        }
    }

    /// Android `defaultFor(tab)`: Recent hides links
    /// by default, every other tab shows them.
    static func defaultFor(tab: InventoryTab) -> InventoryLinkFilter {
        tab == .recent ? .hide : .include
    }
}

struct InventoryFilterState: Equatable {
    var tab: InventoryTab = .all
    var assetFilter: InventoryAssetFilter = .all
    var permissionFilters: Set<InventoryPermissionFilter> = []
    var creatorFilter: InventoryCreatorFilter = .all
    /// Explicit link-visibility override (Android
    /// `linkFilter: InventoryLinkFilter?`, s2017).
    /// nil means the tab default applies: Recent
    /// hides links, other tabs include them. An
    /// explicit `.include` on Recent is therefore a
    /// real, active choice that shows links there.
    var linkFilter: InventoryLinkFilter?

    var effectiveLinkFilter: InventoryLinkFilter {
        linkFilter ?? InventoryLinkFilter.defaultFor(tab: tab)
    }

    var hasActiveLinkFilter: Bool {
        effectiveLinkFilter
            != InventoryLinkFilter.defaultFor(tab: tab)
    }

    /// Android `selectLinkFilter`: choosing the tab
    /// default clears the override instead of
    /// storing it, so the filter reads inactive.
    mutating func selectLinkFilter(
        _ selection: InventoryLinkFilter
    ) {
        linkFilter = selection
            == InventoryLinkFilter.defaultFor(tab: tab)
            ? nil : selection
    }
    var searchScope: InventorySearchScope = .all
    var includeTrash: Bool = false
    /// Creation-date / Since Logoff filter (cycle 972 policy,
    /// wired session 1837). Inactive by default; the anchors are
    /// session state supplied to matchesFilters, never stored
    /// in the filter itself.
    var dateFilter: InventoryDateFilter = InventoryDateFilter()

    var hasActiveItemFilter: Bool {
        assetFilter != .all
            || !permissionFilters.isEmpty
            || creatorFilter != .all
            || hasActiveLinkFilter
            || dateFilter.isActive
    }

    var activeFilterCount: Int {
        permissionFilters.count
            + (creatorFilter != .all ? 1 : 0)
            + (hasActiveLinkFilter ? 1 : 0)
            + (searchScope != .all ? 1 : 0)
            + (dateFilter.isActive ? 1 : 0)
    }

    func resettingItemFilters() -> InventoryFilterState {
        var next = self
        next.assetFilter = .all
        next.permissionFilters = []
        next.creatorFilter = .all
        next.linkFilter = nil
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
                               nowEpochSec: Int64 = Int64(Date().timeIntervalSince1970),
                               lastLogoffEpochSec: Int64? = nil,
                               loginEpochSec: Int64? = nil) -> Bool {
        switch filter.effectiveLinkFilter {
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
                    // s2017: Recent's hide-links default
                    // now flows through effectiveLinkFilter
                    // inside matchesFilters; an explicit
                    // .include override shows links here.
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
    /// Second Life / Firestorm `II_FLAGS_OBJECT_SLAM_PERM` (0x0000_0100):
    /// set on inventory objects (`assetType == 6`) whenever permissions are
    /// edited so the simulator slams the updated masks onto the rezzed object.
    static let objectSlamPermFlag: Int = 0x0000_0100

    /// Clamp requested CMT bits to effectiveAllowedMask, preserving
    /// non-CMT bits of the current mask (Android ViewerSession
    /// sanitisation verbatim); invalid sale fields reject (nil).
    static func sanitized(item: InventoryItemInfo,
                          update: InventoryItemPropertiesUpdate) -> InventoryItemPropertiesUpdate? {
        if let saleType = update.saleType, !(0 ... 3).contains(saleType) { return nil }
        if let salePrice = update.salePrice, salePrice < 0 { return nil }
        if let name = update.name,
           name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return nil
        }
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

    /// True when the item itself can be edited in the active session
    /// (connected, owner has modify permission, and item is not a link).
    static func isEditable(hasActiveSession: Bool, item: InventoryItemInfo) -> Bool {
        hasActiveSession && item.canOwnerModify && !item.isLink
    }

    /// True when permissions and sale fields can be persisted (requires AISv3).
    static func canEditPermissionsAndSale(
        hasActiveSession: Bool,
        hasAisV3: Bool,
        item: InventoryItemInfo
    ) -> Bool {
        isEditable(hasActiveSession: hasActiveSession, item: item) && hasAisV3
    }

    /// True when name and description can be persisted (via AISv3 or base fallback).
    static func canEditNameAndDescription(
        hasActiveSession: Bool,
        hasAisV3: Bool,
        hasBaseUpdateFallback: Bool,
        item: InventoryItemInfo
    ) -> Bool {
        isEditable(hasActiveSession: hasActiveSession, item: item)
            && (hasAisV3 || hasBaseUpdateFallback)
    }

    /// True when the update modifies any permission field relative to `item`.
    private static func hasPermissionChanges(
        in update: InventoryItemPropertiesUpdate,
        relativeTo item: InventoryItemInfo
    ) -> Bool {
        if let nextOwner = update.nextOwnerMask, nextOwner != item.nextOwnerMask { return true }
        if let group = update.groupMask, group != item.groupMask { return true }
        if let everyone = update.everyoneMask, everyone != item.everyoneMask { return true }
        if let groupId = update.groupId, groupId != item.groupId { return true }
        if let groupOwned = update.groupOwned, groupOwned != item.groupOwned { return true }
        return false
    }

    /// True when the update modifies any permission or sale field relative to `item`.
    static func hasPermissionOrSaleChanges(
        in update: InventoryItemPropertiesUpdate,
        relativeTo item: InventoryItemInfo
    ) -> Bool {
        if hasPermissionChanges(in: update, relativeTo: item) { return true }
        if let saleType = update.saleType, saleType != item.saleType { return true }
        if let salePrice = update.salePrice, salePrice != item.salePrice { return true }
        return false
    }

    /// Returns the updated `flags` integer with `II_FLAGS_OBJECT_SLAM_PERM`
    /// ORed in when `item` is an object (`assetType == 6`) and any permission
    /// field changes; returns `nil` when flags do not need to change.
    static func effectiveFlags(
        for item: InventoryItemInfo,
        update: InventoryItemPropertiesUpdate
    ) -> Int? {
        guard item.assetType == InventoryActionLogic.assetObject,
              hasPermissionChanges(in: update, relativeTo: item)
        else {
            return nil
        }
        return item.flags | objectSlamPermFlag
    }

    /// Returns a copy of `item` with the sanitized update and optional flags applied.
    static func applying(
        _ update: InventoryItemPropertiesUpdate,
        flags: Int? = nil,
        to item: InventoryItemInfo
    ) -> InventoryItemInfo {
        InventoryItemInfo(
            id: item.id,
            parentId: item.parentId,
            name: update.name ?? item.name,
            assetType: item.assetType,
            description: update.description ?? item.description,
            assetId: item.assetId,
            invType: item.invType,
            flags: flags ?? item.flags,
            creatorId: item.creatorId,
            ownerId: item.ownerId,
            lastOwnerId: item.lastOwnerId,
            groupId: update.groupId ?? item.groupId,
            groupOwned: update.groupOwned ?? item.groupOwned,
            baseMask: item.baseMask,
            ownerMask: item.ownerMask,
            groupMask: update.groupMask ?? item.groupMask,
            everyoneMask: update.everyoneMask ?? item.everyoneMask,
            nextOwnerMask: update.nextOwnerMask ?? item.nextOwnerMask,
            saleType: update.saleType ?? item.saleType,
            salePrice: update.salePrice ?? item.salePrice,
            creationDate: item.creationDate,
            crc32: 0,
            thumbnailId: item.thumbnailId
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

// MARK: - Session navigation history (mirror cycle 984,
// landed session 1852; Android 4f898232 nav-history half.
// The bounded mutation undo/redo coordinator from that
// commit remains a separate intake, not claimed here.)
// Pure value-type back/forward state, capacity 50,
// stale-skip + moved-path reconcile against
// InventorySnapshot. Session memory only: the pane clears
// on disconnect/account switch, prunes on snapshot
// revision. iOS InventoryTab is all/recent/worn/inbox;
// the pane maps All->.all, Recent->.recent,
// Received->.inbox (.worn has no pane surface and is
// never recorded). Touch: 44pt header buttons
// inventory_nav_back / inventory_nav_forward,
// disabled-not-hidden, safe-area, single window.

/// Snapshot of a visited inventory location (tab + ancestor
/// folder path below the root). Session memory only.
struct InventoryNavigationLocation: Equatable, Sendable {
    let tab: InventoryTab
    let path: [UUID]

    var targetFolderId: UUID? { path.last }

    var subViewKey: String {
        switch tab {
        case .all: return "all"
        case .recent: return "recent"
        case .worn: return "worn"
        case .inbox: return "inbox"
        }
    }
}

struct InventoryNavigationStepResult: Equatable, Sendable {
    let target: InventoryNavigationLocation?
    let state: InventoryNavigationHistoryState
    let skippedStaleCount: Int
}

/// Session-scoped back/forward folder navigation history.
/// Pure value type; every transition returns a new state.
struct InventoryNavigationHistoryState: Equatable, Sendable {
    private static let defaultMaxHistory = 50

    private(set) var backStack: [InventoryNavigationLocation]
    private(set) var forwardStack: [InventoryNavigationLocation]
    let maxCapacity: Int

    init(backStack: [InventoryNavigationLocation] = [],
         forwardStack: [InventoryNavigationLocation] = [],
         maxCapacity: Int = InventoryNavigationHistoryState
            .defaultMaxHistory) {
        precondition(maxCapacity > 0, "maxCapacity must be positive")
        self.backStack = backStack
        self.forwardStack = forwardStack
        self.maxCapacity = maxCapacity
    }

    var canGoBack: Bool { !backStack.isEmpty }
    var canGoForward: Bool { !forwardStack.isEmpty }

    /// Records a transition. No-op when from == to; pushes
    /// `from` (evicting oldest past capacity, never
    /// duplicating the current top) and clears forward.
    func recordTransition(
        from: InventoryNavigationLocation,
        to: InventoryNavigationLocation
    ) -> InventoryNavigationHistoryState {
        if from == to { return self }
        let nextBack = backStack.last == from
            ? backStack
            : Array((backStack + [from]).suffix(maxCapacity))
        return InventoryNavigationHistoryState(
            backStack: nextBack, forwardStack: [],
            maxCapacity: maxCapacity)
    }

    /// Steps backward, skipping stale entries (target folder
    /// gone) and reconciling moved-folder paths.
    func stepBack(
        current: InventoryNavigationLocation,
        snapshot: InventorySnapshot
    ) -> InventoryNavigationStepResult {
        step(current: current, snapshot: snapshot, backward: true)
    }

    /// Steps forward, same stale-skip / reconcile rules.
    func stepForward(
        current: InventoryNavigationLocation,
        snapshot: InventorySnapshot
    ) -> InventoryNavigationStepResult {
        step(current: current, snapshot: snapshot, backward: false)
    }

    private func step(
        current: InventoryNavigationLocation,
        snapshot: InventorySnapshot,
        backward: Bool
    ) -> InventoryNavigationStepResult {
        var remaining = backward ? backStack : forwardStack
        if remaining.isEmpty {
            return InventoryNavigationStepResult(
                target: nil, state: self, skippedStaleCount: 0)
        }
        var skipped = 0
        while !remaining.isEmpty {
            let candidate = remaining.removeLast()
            guard let resolved = Self.resolve(candidate, snapshot)
            else {
                skipped += 1
                continue
            }
            if resolved == current { continue }
            let other = backward ? forwardStack : backStack
            let nextOther = other.last == current
                ? other
                : Array((other + [current]).suffix(maxCapacity))
            let next = backward
                ? InventoryNavigationHistoryState(
                    backStack: remaining, forwardStack: nextOther,
                    maxCapacity: maxCapacity)
                : InventoryNavigationHistoryState(
                    backStack: nextOther, forwardStack: remaining,
                    maxCapacity: maxCapacity)
            return InventoryNavigationStepResult(
                target: resolved, state: next,
                skippedStaleCount: skipped)
        }
        let drained = backward
            ? InventoryNavigationHistoryState(
                backStack: [], forwardStack: forwardStack,
                maxCapacity: maxCapacity)
            : InventoryNavigationHistoryState(
                backStack: backStack, forwardStack: [],
                maxCapacity: maxCapacity)
        return InventoryNavigationStepResult(
            target: nil, state: drained, skippedStaleCount: skipped)
    }

    /// Drops entries whose target folder no longer exists,
    /// reconciles moved paths, collapses consecutive dupes.
    func pruneMissing(
        _ snapshot: InventorySnapshot
    ) -> InventoryNavigationHistoryState {
        let prunedBack = Self.prune(backStack, snapshot)
        let prunedForward = Self.prune(forwardStack, snapshot)
        if prunedBack == backStack && prunedForward == forwardStack {
            return self
        }
        return InventoryNavigationHistoryState(
            backStack: prunedBack, forwardStack: prunedForward,
            maxCapacity: maxCapacity)
    }

    func clear() -> InventoryNavigationHistoryState {
        if backStack.isEmpty && forwardStack.isEmpty { return self }
        return InventoryNavigationHistoryState(
            maxCapacity: maxCapacity)
    }

    /// Android resolveLocation, iOS-shaped: .recent/.worn
    /// are path-free; .all/.inbox (session 1852: the pane's
    /// Received mode navigates subfolders) need a root, an
    /// existing target, and a reconciled path actually
    /// ending at the target.
    static func resolve(
        _ location: InventoryNavigationLocation,
        _ snapshot: InventorySnapshot
    ) -> InventoryNavigationLocation? {
        guard location.tab == .all || location.tab == .inbox else {
            return InventoryNavigationLocation(
                tab: location.tab, path: [])
        }
        guard let rootId = snapshot.rootId else { return nil }
        guard let target = location.targetFolderId else {
            return InventoryNavigationLocation(
                tab: location.tab, path: [])
        }
        if target == rootId {
            return InventoryNavigationLocation(
                tab: location.tab, path: [])
        }
        guard snapshot.folders[target] != nil else { return nil }
        let reconciled = snapshot.navigationPathTo(target)
        guard reconciled.last == target else { return nil }
        return InventoryNavigationLocation(
            tab: location.tab, path: reconciled)
    }

    private static func prune(
        _ stack: [InventoryNavigationLocation],
        _ snapshot: InventorySnapshot
    ) -> [InventoryNavigationLocation] {
        var result: [InventoryNavigationLocation] = []
        for entry in stack {
            guard let resolved = resolve(entry, snapshot) else {
                continue
            }
            if result.last != resolved { result.append(resolved) }
        }
        return result
    }
}

// MARK: - Bounded mutation undo/redo (mirror cycle 985;
// Android 4f898232 InventoryUndoCoordinator.kt, the half
// left as a separate intake by c984/s1852). Pure value-type
// state + execution PLAN: this file decides what an undo or
// redo would do against an InventorySnapshot and returns
// the ordered actions; the caller executes them through the
// existing inventory verbs (rename/move/trash/restore) and
// reports the resolution back. No protocol behaviour is
// invented here. Session 1853 wires the single-target
// hosts (rename / move / move-to-Trash record on success,
// executor through the existing verbs, 44pt undo/redo
// header buttons, clear/prune lifecycle); bulk-action
// recording and the applied/missing snackbar remain owed
// (see docs/SESSION-1853.md). Permanent operations (empty
// trash / lost-and-found, permanent deletion) must never
// be recorded, exactly as on Android. Session memory only,
// capacity 20, clear on disconnect/account switch.

/// Reversible inventory mutation captured before execution.
enum InventoryUndoCommand: Equatable, Sendable {
    struct MovedEntry: Equatable, Sendable {
        let id: UUID
        let isFolder: Bool
        let name: String
        let previousParentId: UUID
    }

    struct TrashedEntry: Equatable, Sendable {
        let id: UUID
        let isFolder: Bool
        let name: String
        let previousParentId: UUID
    }

    case rename(targetId: UUID, isFolder: Bool,
                previousName: String, newName: String)
    case move(entries: [MovedEntry],
              destinationFolderId: UUID, destinationName: String)
    case trash(entries: [TrashedEntry])

    /// Android isNonEmpty: a rename to the same name and
    /// empty move/trash batches are never recorded.
    var isNonEmpty: Bool {
        switch self {
        case .rename(_, _, let previousName, let newName):
            return previousName != newName
        case .move(let entries, _, _):
            return !entries.isEmpty
        case .trash(let entries):
            return !entries.isEmpty
        }
    }

    var targetCount: Int {
        switch self {
        case .rename:
            return 1
        case .move(let entries, _, _):
            return entries.count
        case .trash(let entries):
            return entries.count
        }
    }
}

/// One executor step of an undo/redo plan, in order.
/// Single-target groups stay single; groups of 2+ use the
/// bulk form, matching Android's executor calls.
enum InventoryUndoAction: Equatable, Sendable {
    case renameFolder(id: UUID, name: String)
    case renameItem(id: UUID, name: String)
    case moveFolder(id: UUID, destinationFolderId: UUID)
    case moveItem(id: UUID, destinationFolderId: UUID)
    case moveBulk(folderIds: [UUID], itemIds: [UUID],
                  destinationFolderId: UUID)
    case trashFolder(id: UUID)
    case trashItem(id: UUID)
    case trashBulk(folderIds: [UUID], itemIds: [UUID])
    case restoreFolderFromTrash(id: UUID)
    case restoreItemFromTrash(id: UUID)
    case restoreBulkFromTrash(folderIds: [UUID], itemIds: [UUID])
}

/// What undoing/redoing one command would do right now.
/// `isStale` (no actions) is Android StaleTarget: the
/// caller drops the command without touching the other
/// stack. `plannedCount` counts targets the plan covers;
/// a bulk executor may still succeed on fewer, and the
/// caller reports `.applied` only when at least one target
/// actually applied (Android: applied == 0 is stale).
struct InventoryUndoPlan: Equatable, Sendable {
    let command: InventoryUndoCommand
    let isRedo: Bool
    let actions: [InventoryUndoAction]
    let plannedCount: Int
    let skippedMissingCount: Int

    var isStale: Bool { actions.isEmpty }
}

/// How an executed plan ended, fed back into the state.
/// Android: Applied moves the command to the other stack,
/// StaleTarget drops it, Failed leaves both stacks as-is.
enum InventoryUndoResolution: Equatable, Sendable {
    case applied, stale, failed
}

/// Bounded session-scoped undo/redo stacks (Android
/// InventoryUndoState + coordinator transitions).
struct InventoryUndoState: Equatable, Sendable {
    private static let defaultMaxCapacity = 20

    private(set) var undoStack: [InventoryUndoCommand]
    private(set) var redoStack: [InventoryUndoCommand]
    let maxCapacity: Int

    init(undoStack: [InventoryUndoCommand] = [],
         redoStack: [InventoryUndoCommand] = [],
         maxCapacity: Int = InventoryUndoState
            .defaultMaxCapacity) {
        precondition(maxCapacity > 0, "maxCapacity must be positive")
        self.undoStack = undoStack
        self.redoStack = redoStack
        self.maxCapacity = maxCapacity
    }

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }
    var peekUndo: InventoryUndoCommand? { undoStack.last }
    var peekRedo: InventoryUndoCommand? { redoStack.last }

    /// Records a completed reversible mutation, evicting
    /// the oldest past capacity and clearing redo.
    func record(_ command: InventoryUndoCommand)
        -> InventoryUndoState {
        guard command.isNonEmpty else { return self }
        return InventoryUndoState(
            undoStack: Array((undoStack + [command])
                .suffix(maxCapacity)),
            redoStack: [], maxCapacity: maxCapacity)
    }

    /// Drops commands with no live target left.
    func pruneStale(_ snapshot: InventorySnapshot)
        -> InventoryUndoState {
        let prunedUndo = undoStack.filter {
            Self.hasAnyLiveTarget($0, snapshot)
        }
        let prunedRedo = redoStack.filter {
            Self.hasAnyLiveTarget($0, snapshot)
        }
        if prunedUndo == undoStack && prunedRedo == redoStack {
            return self
        }
        return InventoryUndoState(
            undoStack: prunedUndo, redoStack: prunedRedo,
            maxCapacity: maxCapacity)
    }

    func clear() -> InventoryUndoState {
        if undoStack.isEmpty && redoStack.isEmpty { return self }
        return InventoryUndoState(maxCapacity: maxCapacity)
    }

    /// Plan for undoing the top command, nil when empty
    /// (Android NothingToApply).
    func planUndo(_ snapshot: InventorySnapshot)
        -> InventoryUndoPlan? {
        guard let command = peekUndo else { return nil }
        return Self.plan(command, isRedo: false, snapshot)
    }

    func planRedo(_ snapshot: InventorySnapshot)
        -> InventoryUndoPlan? {
        guard let command = peekRedo else { return nil }
        return Self.plan(command, isRedo: true, snapshot)
    }

    /// Stack transition after executing a plan. Mirrors
    /// Android, including only dropping the top entry when
    /// it is still the planned command.
    func resolving(_ plan: InventoryUndoPlan,
                   _ resolution: InventoryUndoResolution)
        -> InventoryUndoState {
        switch resolution {
        case .failed:
            return self
        case .stale:
            if plan.isRedo {
                return InventoryUndoState(
                    undoStack: undoStack,
                    redoStack: redoStack.last == plan.command
                        ? Array(redoStack.dropLast()) : redoStack,
                    maxCapacity: maxCapacity)
            }
            return InventoryUndoState(
                undoStack: undoStack.last == plan.command
                    ? Array(undoStack.dropLast()) : undoStack,
                redoStack: redoStack, maxCapacity: maxCapacity)
        case .applied:
            if plan.isRedo {
                return InventoryUndoState(
                    undoStack: Array((undoStack + [plan.command])
                        .suffix(maxCapacity)),
                    redoStack: redoStack.last == plan.command
                        ? Array(redoStack.dropLast()) : redoStack,
                    maxCapacity: maxCapacity)
            }
            return InventoryUndoState(
                undoStack: undoStack.last == plan.command
                    ? Array(undoStack.dropLast()) : undoStack,
                redoStack: Array((redoStack + [plan.command])
                    .suffix(maxCapacity)),
                maxCapacity: maxCapacity)
        }
    }

    // MARK: Plan construction (Android executeInverse /
    // executeForward, as data instead of executor calls)

    static func plan(_ command: InventoryUndoCommand,
                     isRedo: Bool,
                     _ snapshot: InventorySnapshot)
        -> InventoryUndoPlan {
        func make(_ actions: [InventoryUndoAction],
                  _ planned: Int) -> InventoryUndoPlan {
            InventoryUndoPlan(
                command: command, isRedo: isRedo,
                actions: actions, plannedCount: planned,
                skippedMissingCount: max(
                    0, command.targetCount - planned))
        }
        switch command {
        case .rename(let targetId, let isFolder,
                     let previousName, let newName):
            guard targetExists(snapshot, targetId, isFolder)
            else { return make([], 0) }
            let name = isRedo ? newName : previousName
            return make([isFolder
                ? .renameFolder(id: targetId, name: name)
                : .renameItem(id: targetId, name: name)], 1)
        case .move(let entries, let destinationFolderId, _):
            if isRedo {
                guard snapshot.folders[destinationFolderId] != nil
                else { return make([], 0) }
                let valid = entries.filter {
                    targetExists(snapshot, $0.id, $0.isFolder)
                        && canMoveIntoDestination(
                            snapshot, $0.id, $0.isFolder,
                            destinationFolderId)
                }
                guard !valid.isEmpty else { return make([], 0) }
                return make(
                    moveActions(valid.map {
                        ($0.id, $0.isFolder)
                    }, destinationFolderId), valid.count)
            }
            let valid = entries.filter {
                targetExists(snapshot, $0.id, $0.isFolder)
                    && canMoveIntoDestination(
                        snapshot, $0.id, $0.isFolder,
                        $0.previousParentId)
            }
            guard !valid.isEmpty else { return make([], 0) }
            var actions: [InventoryUndoAction] = []
            for (destId, group) in groupedByPreviousParent(valid) {
                actions += moveActions(
                    group.map { ($0.id, $0.isFolder) }, destId)
            }
            return make(actions, valid.count)
        case .trash(let entries):
            let live = entries.filter {
                targetExists(snapshot, $0.id, $0.isFolder)
            }
            guard !live.isEmpty else { return make([], 0) }
            if isRedo {
                if live.count == 1 {
                    let single = live[0]
                    return make([single.isFolder
                        ? .trashFolder(id: single.id)
                        : .trashItem(id: single.id)], 1)
                }
                return make([.trashBulk(
                    folderIds: live.filter { $0.isFolder }
                        .map { $0.id },
                    itemIds: live.filter { !$0.isFolder }
                        .map { $0.id })], live.count)
            }
            // Undo trash: move straight back when the old
            // parent still exists outside trash and accepts
            // the entry; otherwise fall back to restore.
            let trashId = snapshot.trashFolderId()
            var direct: [InventoryUndoCommand.TrashedEntry] = []
            var fallback: [InventoryUndoCommand.TrashedEntry] = []
            for entry in live {
                let parentExists =
                    snapshot.folders[entry.previousParentId] != nil
                let parentInTrash = trashId.map {
                    snapshot.isInSubtree(
                        entry.previousParentId, $0)
                } ?? false
                if parentExists && !parentInTrash
                    && canMoveIntoDestination(
                        snapshot, entry.id, entry.isFolder,
                        entry.previousParentId) {
                    direct.append(entry)
                } else {
                    fallback.append(entry)
                }
            }
            var actions: [InventoryUndoAction] = []
            for (destId, group) in groupedByPreviousParent(direct) {
                actions += moveActions(
                    group.map { ($0.id, $0.isFolder) }, destId)
            }
            if fallback.count == 1 {
                let single = fallback[0]
                actions.append(single.isFolder
                    ? .restoreFolderFromTrash(id: single.id)
                    : .restoreItemFromTrash(id: single.id))
            } else if fallback.count > 1 {
                actions.append(.restoreBulkFromTrash(
                    folderIds: fallback.filter { $0.isFolder }
                        .map { $0.id },
                    itemIds: fallback.filter { !$0.isFolder }
                        .map { $0.id }))
            }
            return make(actions, live.count)
        }
    }

    private static func moveActions(
        _ targets: [(id: UUID, isFolder: Bool)],
        _ destinationFolderId: UUID
    ) -> [InventoryUndoAction] {
        if targets.count == 1 {
            let single = targets[0]
            return [single.isFolder
                ? .moveFolder(id: single.id,
                              destinationFolderId: destinationFolderId)
                : .moveItem(id: single.id,
                            destinationFolderId: destinationFolderId)]
        }
        return [.moveBulk(
            folderIds: targets.filter { $0.isFolder }.map { $0.id },
            itemIds: targets.filter { !$0.isFolder }.map { $0.id },
            destinationFolderId: destinationFolderId)]
    }

    /// First-seen destination order, like Android groupBy.
    private static func groupedByPreviousParent<T>(
        _ entries: [T]
    ) -> [(UUID, [T])]
        where T: InventoryUndoPreviousParent {
        var order: [UUID] = []
        var groups: [UUID: [T]] = [:]
        for entry in entries {
            if groups[entry.previousParentId] == nil {
                order.append(entry.previousParentId)
            }
            groups[entry.previousParentId, default: []]
                .append(entry)
        }
        return order.map { ($0, groups[$0] ?? []) }
    }

    private static func targetExists(
        _ snapshot: InventorySnapshot, _ id: UUID,
        _ isFolder: Bool
    ) -> Bool {
        isFolder ? snapshot.folders[id] != nil
            : snapshot.findItem(id: id) != nil
    }

    private static func canMoveIntoDestination(
        _ snapshot: InventorySnapshot, _ targetId: UUID,
        _ isFolder: Bool, _ destinationFolderId: UUID
    ) -> Bool {
        guard snapshot.folders[destinationFolderId] != nil
        else { return false }
        // isInSubtree is inclusive, covering destination ==
        // target as well as destination inside the target.
        if isFolder && snapshot.isInSubtree(
            destinationFolderId, targetId) {
            return false
        }
        return true
    }

    private static func hasAnyLiveTarget(
        _ command: InventoryUndoCommand,
        _ snapshot: InventorySnapshot
    ) -> Bool {
        switch command {
        case .rename(let targetId, let isFolder, _, _):
            return targetExists(snapshot, targetId, isFolder)
        case .move(let entries, _, _):
            return entries.contains {
                targetExists(snapshot, $0.id, $0.isFolder)
            }
        case .trash(let entries):
            return entries.contains {
                targetExists(snapshot, $0.id, $0.isFolder)
            }
        }
    }
}

protocol InventoryUndoPreviousParent {
    var previousParentId: UUID { get }
}

extension InventoryUndoCommand.MovedEntry:
    InventoryUndoPreviousParent {}
extension InventoryUndoCommand.TrashedEntry:
    InventoryUndoPreviousParent {}

// MARK: - Undo command factories (session 1853)

extension InventoryTarget {
    var isFolderTarget: Bool {
        if case .folder = self { return true }
        return false
    }

    /// Parent folder id, nil only for a root folder (which
    /// can never be moved or trashed, so no undo command
    /// is recorded for it).
    var parentFolderId: UUID? {
        switch self {
        case .folder(let folder): return folder.parentId
        case .item(let item): return item.parentId
        }
    }
}

extension InventoryUndoCommand {
    /// Single-target rename captured before execution; a
    /// same-name rename constructs but `record` rejects it.
    static func renameCommand(
        target: InventoryTarget, newName: String
    ) -> InventoryUndoCommand {
        .rename(targetId: target.id,
                isFolder: target.isFolderTarget,
                previousName: target.name, newName: newName)
    }

    /// Single-target move; nil when the target has no
    /// parent (root) or already sits in the destination.
    static func moveCommand(
        target: InventoryTarget,
        destinationFolderId: UUID, destinationName: String
    ) -> InventoryUndoCommand? {
        guard let previousParentId = target.parentFolderId,
              previousParentId != destinationFolderId
        else { return nil }
        return .move(entries: [.init(
            id: target.id, isFolder: target.isFolderTarget,
            name: target.name,
            previousParentId: previousParentId)],
            destinationFolderId: destinationFolderId,
            destinationName: destinationName)
    }

    /// Single-target move-to-Trash; nil for a root folder.
    static func trashCommand(
        target: InventoryTarget
    ) -> InventoryUndoCommand? {
        guard let previousParentId = target.parentFolderId
        else { return nil }
        return .trash(entries: [.init(
            id: target.id, isFolder: target.isFolderTarget,
            name: target.name,
            previousParentId: previousParentId)])
    }
}

// MARK: - Bulk undo command factories (mirror cycle 988;
// staged while s1856 held the Apple lock, base 31d37bce)
//
// Multi-select move/trash recording, the half session
// 1853 left owed: the plan/executor already handle bulk
// commands once recorded, so this only builds the one
// command a completed bulk action records on success.
// Selection order is preserved (Android records entries
// in selection order); duplicate ids keep the first
// occurrence only, root folders (no parent to return
// to) are dropped, and a bulk move drops targets
// already in the destination. Nil when nothing
// recordable remains, matching the single factories.

extension InventoryUndoCommand {
    /// Bulk move captured before execution.
    private static func bulkMoveCommand(
        targets: [InventoryTarget],
        destinationFolderId: UUID, destinationName: String
    ) -> InventoryUndoCommand? {
        var seen: Set<UUID> = []
        var entries: [MovedEntry] = []
        for target in targets {
            guard seen.insert(target.id).inserted,
                  let previousParentId = target.parentFolderId,
                  previousParentId != destinationFolderId
            else { continue }
            entries.append(.init(
                id: target.id,
                isFolder: target.isFolderTarget,
                name: target.name,
                previousParentId: previousParentId))
        }
        guard !entries.isEmpty else { return nil }
        return .move(entries: entries,
                     destinationFolderId: destinationFolderId,
                     destinationName: destinationName)
    }

    /// Bulk move-to-Trash captured before execution.
    /// Permanent deletion is never recorded (Android).
    private static func bulkTrashCommand(
        targets: [InventoryTarget]
    ) -> InventoryUndoCommand? {
        var seen: Set<UUID> = []
        var entries: [TrashedEntry] = []
        for target in targets {
            guard seen.insert(target.id).inserted,
                  let previousParentId = target.parentFolderId
            else { continue }
            entries.append(.init(
                id: target.id,
                isFolder: target.isFolderTarget,
                name: target.name,
                previousParentId: previousParentId))
        }
        guard !entries.isEmpty else { return nil }
        return .trash(entries: entries)
    }
}

// MARK: - Bulk undo recording (session 1857)
//
// Host wiring for the c988 factories: a completed
// bulk move/trash records exactly the targets whose
// step succeeded, in selection order -- failed,
// blocked, and never-attempted targets are not
// recorded, so undo never tries to reverse a change
// that did not happen. Other bulk actions (wear,
// detach, share) record nothing. A bulk move without
// a destination records nothing.

extension InventoryUndoCommand {
    static func bulkCommand(
        action: InventoryBulkAction,
        targets: [InventoryTarget],
        succeededIds: [UUID],
        destinationFolderId: UUID?,
        destinationName: String
    ) -> InventoryUndoCommand? {
        let succeeded = Set(succeededIds)
        let done = targets.filter {
            succeeded.contains($0.id)
        }
        switch action {
        case .move:
            guard let destinationFolderId else {
                return nil
            }
            return bulkMoveCommand(
                targets: done,
                destinationFolderId: destinationFolderId,
                destinationName: destinationName)
        case .deleteToTrash:
            return bulkTrashCommand(targets: done)
        case .wearOrAdd, .detach, .share:
            return nil
        }
    }
}

// MARK: - Undo applied/missing feedback (mirror cycle 989;
// Android InventoryScreen runUndoOrRedo snackbar:
// inventory_undo_applied / inventory_redo_applied with
// inventory_undo_action_* label, inventory_undo_target_
// missing / inventory_redo_target_missing on StaleTarget,
// Failed surfaces the error only, NothingToApply silent).
// iOS translation: the dismissible 44pt bulk-summary banner
// in the single window is the snackbar host (touch, safe
// areas inherited); no shell SnackbarHost exists on iOS.
// Catalog keys landed s1858 in Localizable.xcstrings
// (7 keys x 11 locales, Android values verbatim,
// %1$s -> {name}); English fallbacks remain for tests
// and bundle-miss safety.

enum InventoryUndoFeedbackPolicy {
    struct Feedback: Equatable, Sendable {
        let messageKey: String
        /// Catalog key for the {name} action label on
        /// applied feedback; nil for stale (no label).
        let actionLabelKey: String?
        let fallbackMessage: String
    }

    /// Android describeUndoCommandAction catalog key.
    static func actionLabelKey(
        _ command: InventoryUndoCommand
    ) -> String {
        switch command {
        case .rename:
            return "inventory.undo_action_rename"
        case .move:
            return "inventory.undo_action_move"
        case .trash:
            return "inventory.undo_action_trash"
        }
    }

    /// Android describeUndoCommandAction label.
    static func actionLabel(
        _ command: InventoryUndoCommand
    ) -> String {
        switch command {
        case .rename: return "rename"
        case .move: return "move"
        case .trash: return "move to Trash"
        }
    }

    /// Nil for .failed (error line only, as on Android)
    /// and for no command (NothingToApply stays silent).
    static func feedback(
        redo: Bool,
        resolution: InventoryUndoResolution,
        command: InventoryUndoCommand?
    ) -> Feedback? {
        guard let command else { return nil }
        switch resolution {
        case .applied:
            let label = actionLabel(command)
            return Feedback(
                messageKey: redo
                    ? "inventory.redo_applied"
                    : "inventory.undo_applied",
                actionLabelKey: actionLabelKey(command),
                fallbackMessage: redo
                    ? "Redid \(label)"
                    : "Undid \(label)")
        case .stale:
            return Feedback(
                messageKey: redo
                    ? "inventory.redo_target_missing"
                    : "inventory.undo_target_missing",
                actionLabelKey: nil,
                fallbackMessage: redo
                    ? "Cannot redo: item or folder "
                        + "no longer exists."
                    : "Cannot undo: item or folder "
                        + "no longer exists.")
        case .failed:
            return nil
        }
    }
}

// MARK: - Object permission wire table (mirror cycle 1039)

// Android bf3a37fb pins the llpermissionsflags U32 permission
// bits and the U8 ObjectPermissions field selectors that every
// consumer previously referenced only symbolically. iOS already
// carried transfer/modify/copy/move/all in InventoryPermissions
// above; this table adds the missing export bit, the derived
// full/lock/group-share masks, and the field selectors, in iOS
// parameters: pure value policy for the touch inventory/object
// sheets, no packet send and no host wiring claimed here.
// UNVERIFIED-ON-APPLE (no Xcode here).
enum ObjectPermissionWirePolicy {
    static let permExport: UInt32 = 1 << 11
    static let permTransfer: UInt32 = InventoryPermissions.permTransfer
    static let permModify: UInt32 = InventoryPermissions.permModify
    static let permCopy: UInt32 = InventoryPermissions.permCopy
    static let permMove: UInt32 = InventoryPermissions.permMove
    static let permAll: UInt32 = InventoryPermissions.permAll
    static let permFullModCopyTrans: UInt32 =
        permModify | permCopy | permTransfer
    static let lockMask: UInt32 = permMove | permModify
    static let groupShareMask: UInt32 = permMove | permCopy | permModify

    static let fieldBase: UInt8 = 1 << 0
    static let fieldOwner: UInt8 = 1 << 1
    static let fieldGroup: UInt8 = 1 << 2
    static let fieldEveryone: UInt8 = 1 << 3
    static let fieldNextOwner: UInt8 = 1 << 4
    static let allFieldsMask: UInt8 =
        fieldBase | fieldOwner | fieldGroup | fieldEveryone
        | fieldNextOwner

    static let permissionBitsInOrder: [UInt32] = [
        permExport, permTransfer, permModify, permCopy, permMove,
    ]
    static let fieldSelectorsInOrder: [UInt8] = [
        fieldBase, fieldOwner, fieldGroup, fieldEveryone,
        fieldNextOwner,
    ]
}

// MARK: - Group-owned permission masks (session 1938)

// Android 23419a68 + 7132ee90 unified group-owned mask
// resolution in ObjectPermissionsLogic: a deeded object
// reports owner == group, and for group-owned prims and
// task items the OWNER mask (not the group mask) carries
// the group's modify rights, gated on the active group.
// iOS had only the old !hasOwner isGroupOwned and no
// canModify/canUnpack/task-copy resolution at all. Pure
// value policy for the touch object-contents sheet; host
// wiring (feeding live ObjectPropertiesFamily + task
// items, active-group selection) is owed, not claimed.
// UNVERIFIED-ON-APPLE (no Xcode here).

struct ObjectPermissionSnapshot: Equatable {
    var ownerId: UUID?
    var groupId: UUID?
    var ownerMask: Int64 = 0
    var baseMask: Int64 = 0
    var groupMask: Int64 = 0
    var everyoneMask: Int64 = 0

    var hasAnyPermissionMask: Bool {
        ownerMask != 0 || baseMask != 0
            || groupMask != 0 || everyoneMask != 0
    }
}

struct TaskItemPermissionSnapshot: Equatable {
    var ownerId: UUID?
    var groupId: UUID?
    var ownerMask: Int64 = 0
    var groupMask: Int64 = 0
    var everyoneMask: Int64 = 0
}

enum TaskItemCopyEligibility: Equatable {
    case eligible
    case eligibleMove
    case notOwner
    case noCopyPermission
}

enum GroupOwnedObjectPermissionPolicy {
    static let permModify: Int64 =
        Int64(InventoryPermissions.permModify)
    static let permCopy: Int64 =
        Int64(InventoryPermissions.permCopy)

    private static func effective(_ id: UUID?) -> UUID? {
        guard let id,
            id != GroupOwnedObjectOwnerResolver.nilUUID
        else { return nil }
        return id
    }

    /// Group-owned: non-zero group with a nil, zero, or
    /// group-matching owner (Android isGroupOwned).
    static func isGroupOwned(
        ownerId: UUID?, groupId: UUID?
    ) -> Bool {
        guard let group = effective(groupId) else {
            return false
        }
        let owner = effective(ownerId)
        return owner == nil || owner == group
    }

    /// Android canModifyObject. Absent properties or no
    /// masks yet stay editable (simulator authoritative).
    static func canModifyObject(
        _ info: ObjectPermissionSnapshot?,
        agentId: UUID?, activeGroupId: UUID?
    ) -> Bool {
        guard let info, info.hasAnyPermissionMask else {
            return true
        }
        let owner = effective(info.ownerId)
        let group = effective(info.groupId)
        if isGroupOwned(ownerId: owner, groupId: group) {
            if info.everyoneMask & permModify != 0 {
                return true
            }
            return group == activeGroupId
                && info.ownerMask & permModify != 0
        }
        if owner == nil || agentId == nil {
            return info.ownerMask & permModify != 0
                || info.everyoneMask & permModify != 0
        }
        if owner == agentId {
            return info.ownerMask & permModify != 0
        }
        if info.everyoneMask & permModify != 0 {
            return true
        }
        return group != nil && group == activeGroupId
            && info.groupMask & permModify != 0
    }

    /// Android canModifyTaskItem: prim modify plus the
    /// item-level mask resolution (group-owned items use
    /// the item owner mask under the active group).
    static func canModifyTaskItem(
        object info: ObjectPermissionSnapshot?,
        item: TaskItemPermissionSnapshot,
        agentId: UUID?, activeGroupId: UUID?
    ) -> Bool {
        guard canModifyObject(
            info, agentId: agentId,
            activeGroupId: activeGroupId)
        else { return false }
        let owner = effective(item.ownerId)
            ?? effective(info?.ownerId)
        let group = effective(item.groupId)
            ?? effective(info?.groupId)
        if isGroupOwned(ownerId: owner, groupId: group) {
            if item.everyoneMask & permModify != 0 {
                return true
            }
            return group == activeGroupId
                && item.ownerMask & permModify != 0
        }
        if agentId == nil {
            return item.ownerMask & permModify != 0
                || item.everyoneMask & permModify != 0
        }
        if owner == agentId {
            return item.ownerMask & permModify != 0
        }
        if owner == nil && group == nil {
            return item.ownerMask & permModify != 0
        }
        if item.everyoneMask & permModify != 0 {
            return true
        }
        return group != nil && group == activeGroupId
            && item.groupMask & permModify != 0
    }

    /// Android canUnpackObject: group-owned prims unpack
    /// only under their active group with owner-mask
    /// modify (or no masks yet); personal prims only for
    /// their owner, with metadata-pending fallback.
    static func canUnpackObject(
        _ info: ObjectPermissionSnapshot?,
        objectOwnerId: UUID?,
        agentId: UUID?, activeGroupId: UUID? = nil
    ) -> Bool {
        guard let agentId else { return true }
        if let info,
            isGroupOwned(
                ownerId: info.ownerId, groupId: info.groupId)
        {
            let group = effective(info.groupId)
            let sameActiveGroup = group != nil
                && group == activeGroupId
            let groupCanModify = !info.hasAnyPermissionMask
                || info.ownerMask & permModify != 0
            return sameActiveGroup && groupCanModify
        }
        let resolvedOwner = effective(info?.ownerId)
            ?? effective(objectOwnerId)
        return resolvedOwner == nil
            || resolvedOwner == agentId
    }

    /// Android evaluateTaskItemCopyEligibility.
    static func taskItemCopyEligibility(
        object info: ObjectPermissionSnapshot?,
        objectOwnerId: UUID?,
        item: TaskItemPermissionSnapshot,
        agentId: UUID?, activeGroupId: UUID? = nil
    ) -> TaskItemCopyEligibility {
        let groupOwnedPrim = info.map {
            isGroupOwned(
                ownerId: $0.ownerId, groupId: $0.groupId)
        } ?? false
        let group = effective(item.groupId)
            ?? effective(info?.groupId)
        let groupOwnedItem: Bool
        if groupOwnedPrim {
            groupOwnedItem = isGroupOwned(
                ownerId: item.ownerId, groupId: group)
        } else {
            groupOwnedItem = info == nil && isGroupOwned(
                ownerId: item.ownerId, groupId: item.groupId)
        }
        if agentId != nil {
            if !canUnpackObject(
                info, objectOwnerId: objectOwnerId,
                agentId: agentId,
                activeGroupId: activeGroupId)
            {
                return .notOwner
            }
            if groupOwnedItem {
                if group != activeGroupId {
                    return .notOwner
                }
            } else if let itemOwner = effective(item.ownerId),
                itemOwner != agentId
            {
                return .notOwner
            }
        }
        if item.ownerMask & permCopy == 0 {
            return groupOwnedPrim || groupOwnedItem
                ? .noCopyPermission : .eligibleMove
        }
        return .eligible
    }
}

// MARK: - Dual-pane host sync + header collapse
// (mirror cycle 1055, Android 3bb852d4)

// Android 3bb852d4 synced dual-pane inventory state
// with the side pane and added a header collapse
// affordance:
// - dual-pane is ACTIVE only while the side pane is
//   actually visible; enabled-but-hidden is not
//   active (it previously reported active with no
//   second pane on screen).
// - the toggle keys off ACTIVE, not the enabled
//   flag: toggling while enabled-but-hidden now
//   re-enables and reveals the pane instead of
//   silently switching dual-pane off; toggling
//   while active disables it.
// - in book / tabletop / portrait-stacked /
//   wide-horizontal split modes the collapse
//   affordance moves into the inventory header
//   (chevron-down for the stacked modes,
//   chevron-right otherwise) and the rail/bar
//   toggle is suppressed; the header action exists
//   only while the side pane is visible.
// - the classic sticky toolbar stacks its actions
//   earlier to make room for the extra host
//   actions: compact (<460pt) stacks under
//   292 + 48 per host action; non-compact stacks
//   under 728pt with a collapse action, else 680pt.
//
// iOS audit at 99f81840: InventoryDualPanePolicy
// carried only the width/size-class support gate
// and move eligibility - no active/toggle sync, no
// header-collapse policy, no toolbar stacking
// rule. This is that seam, pure and host-applied:
// the split host owns side-pane visibility, the
// inventory header renders the collapse button
// (48pt frame, above the 44pt touch floor) only
// when headerCollapseVisible fires, and the sticky
// toolbar asks stackToolbarActions before laying
// out. Single-window touch parameters only; no
// macOS shell code is shared.
enum InventoryDualPaneHostPolicy {
    enum SplitMode: Equatable {
        case none
        case book
        case tabletop
        case portraitStacked
        case wideHorizontal
        case other
    }

    enum CollapseChevron: Equatable {
        case down
        case right
    }

    struct ToggleOutcome: Equatable {
        let dualPaneEnabled: Bool
        let revealSidePane: Bool
    }

    static func isDualPaneActive(
        splitMode: SplitMode,
        isInventoryDestination: Bool,
        sidePaneVisible: Bool,
        dualPaneEnabled: Bool
    ) -> Bool {
        splitMode != .none
            && isInventoryDestination
            && sidePaneVisible
            && dualPaneEnabled
    }

    static func canToggleDualPane(
        splitMode: SplitMode,
        isInventoryDestination: Bool
    ) -> Bool {
        splitMode != .none && isInventoryDestination
    }

    static func toggleOutcome(
        isDualPaneActive: Bool,
        sidePaneVisible: Bool
    ) -> ToggleOutcome {
        if isDualPaneActive {
            return ToggleOutcome(
                dualPaneEnabled: false,
                revealSidePane: false)
        }
        return ToggleOutcome(
            dualPaneEnabled: true,
            revealSidePane: !sidePaneVisible)
    }

    static func useHeaderCollapse(
        splitMode: SplitMode
    ) -> Bool {
        switch splitMode {
        case .book, .tabletop, .portraitStacked,
             .wideHorizontal:
            return true
        case .none, .other:
            return false
        }
    }

    static func headerCollapseVisible(
        splitMode: SplitMode,
        sidePaneVisible: Bool
    ) -> Bool {
        useHeaderCollapse(splitMode: splitMode)
            && sidePaneVisible
    }

    // While the header carries collapse, the rail /
    // bar side-pane toggle is suppressed so the two
    // affordances never duplicate.
    static func suppressRailToggle(
        splitMode: SplitMode,
        sidePaneVisible: Bool
    ) -> Bool {
        headerCollapseVisible(
            splitMode: splitMode,
            sidePaneVisible: sidePaneVisible)
    }

    static func collapseChevron(
        splitMode: SplitMode
    ) -> CollapseChevron {
        switch splitMode {
        case .tabletop, .portraitStacked:
            return .down
        case .none, .book, .wideHorizontal, .other:
            return .right
        }
    }

    static let compactToolbarWidthPt: Double = 460
    static let hostActionWidthPt: Double = 48

    static func stackToolbarActions(
        toolbarWidthPt: Double,
        canToggleDualPane: Bool,
        hasCollapseAction: Bool
    ) -> Bool {
        let hostActionCount =
            (canToggleDualPane ? 1 : 0)
            + (hasCollapseAction ? 1 : 0)
        if toolbarWidthPt < compactToolbarWidthPt {
            return hostActionCount > 0
                && toolbarWidthPt
                    < 292 + hostActionWidthPt
                        * Double(hostActionCount)
        }
        return toolbarWidthPt
            < (hasCollapseAction ? 728 : 680)
    }
}
