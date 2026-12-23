// Linkpoint for iOS — inventory Recent / asset-chip / Give policy
// (mirror cycle 499).
//
// Translation of Android PR #280 ("Add inline Recent tab, asset-type
// filter chips, and Give to resident sheet", merge ef4e9a3c, head
// 96f4ae43, base d92d55df, 14 files +1459/-271) into iOS parameters:
// SwiftUI single-window phone/tablet, touch input, safe-area segmented
// All/Recent control + horizontally scrolling chip row, sheet-based
// resident picker, strict lifecycle (login timestamp is session state,
// cleared on disconnect; no background crawl to fill Recent), and the
// 44pt HIG touch-target floor instead of Android's 48dp.
//
// Credited prior work, not duplicated: cycle 473
// InventoryTabsSharingPolicy already has the All/Recent/Worn/Inbox
// tabs, single asset filter, permission filters, and share guards
// (transferable = not trashed, not a link, canOwnerTransfer; no-copy
// confirm), and Inventory.swift carries the snapshot, masks,
// creationDate, trash and effective-asset-type helpers. What PR #280
// adds and iOS lacked is the delta below: Recent time windows
// (since login / 24h / 7d / 30d), multi-select asset-type chips
// (including Gesture/Script/Sound, absent from the cycle-473 filter),
// A-Z / Newest sort, unloaded-folder count, relative age, and the
// Give-to-resident decision (recipient validation + no-copy handling).
//
// Foundation-only so LinkpointCore compiles it and LinkpointTests
// unit-tests it under swift test (Appetize step 8); the SwiftUI
// surfaces and the base giveInventoryItem verb consume these
// decisions (live wiring owed). No protocol behaviour is invented
// here: the offer itself (ImprovedInstantMessage /
// INVENTORY_OFFERED / [assetType][itemId] bucket) stays in the base.
//
// Defects in the Android original that are NOT copied:
// - Since-login with no login timestamp fell back to cutoff 0, so
//   "Recent since login" silently showed everything. Here the window
//   is unavailable (nil cutoff) and Recent is empty until login.
// - Items with unknown creationDate (<= 0) passed a zero cutoff and
//   appeared in Recent; unknown age cannot prove recency, excluded.
// - Relative age returned hardcoded English strings; here it is a
//   structured value the view localizes.
// - No-copy items were removed from local state immediately after
//   sending the offer, before any acceptance; here removal is
//   modelled as after a confirmed send only.
// UNVERIFIED-ON-APPLE (no Xcode); Appetize verdict owed.

import Foundation

/// Inline All / Recent / Received toggle (Android InventoryViewMode).
enum InventoryRecentViewMode: CaseIterable, Equatable {
    case all
    case recent
    case received
}

/// Recent time window (Android RecentTimeWindow).
enum InventoryRecentTimeWindow: CaseIterable, Equatable {
    case sinceLogin
    case last24Hours
    case last7Days
    case last30Days

    var durationSeconds: Int64? {
        switch self {
        case .sinceLogin: return nil
        case .last24Hours: return 86_400
        case .last7Days: return 7 * 86_400
        case .last30Days: return 30 * 86_400
        }
    }

    /// Earliest creation epoch second that counts as recent, or nil
    /// when the window is unavailable (since-login before login).
    func cutoffEpochSec(nowEpochSec: Int64, loginEpochSec: Int64?) -> Int64? {
        switch self {
        case .sinceLogin:
            guard let loginEpochSec, loginEpochSec > 0 else { return nil }
            return loginEpochSec
        case .last24Hours, .last7Days, .last30Days:
            let duration = durationSeconds ?? 0
            return max(0, nowEpochSec - duration)
        }
    }
}

/// A-Z / Newest sort (Android InventorySortOrder).
enum InventoryItemSortOrder: CaseIterable, Equatable {
    case nameAscending
    case newestFirst
}

/// One multi-select asset-type filter chip. The label is a
/// localization key, never a hardcoded visible string.
struct InventoryAssetTypeChip: Equatable, Hashable {
    let labelKey: String
    let assetType: Int
}

/// Structured relative age for a Recent row; the view localizes it.
enum InventoryRelativeAge: Equatable {
    case justNow
    case minutes(Int64)
    case hours(Int64)
    case days(Int64)
    case months(Int64)
}

/// Why a Give-to-resident offer may not be sent.
enum InventoryGiveDenial: Equatable {
    case notConnected
    case invalidRecipient
    case selfRecipient
    case isLink
    case noTransferPermission
    case inTrash
}

/// Compatibility alias retained for `CommerceInventoryStore` and tests.
typealias InventoryGiveDenyReason = InventoryGiveDenial

/// The Give decision the sheet renders and the base verb enforces.
enum InventoryGiveDecision: Equatable {
    case allowed(requiresNoCopyConfirm: Bool, removesLocalCopyAfterConfirmedSend: Bool)
    case denied(InventoryGiveDenial)
}

enum InventoryRecentGivePolicy {
    /// 44pt HIG floor for chips and the Give row (not Android 48dp).
    static let minimumTouchTargetPoints: Double = 44

    /// Android ASSET_TYPE_FILTER_CHIPS, in Android's order.
    static let assetTypeChips: [InventoryAssetTypeChip] = [
        InventoryAssetTypeChip(labelKey: "inventory.chip.clothing", assetType: 5),
        InventoryAssetTypeChip(labelKey: "inventory.chip.object", assetType: 6),
        InventoryAssetTypeChip(labelKey: "inventory.chip.landmark", assetType: 3),
        InventoryAssetTypeChip(labelKey: "inventory.chip.notecard", assetType: 7),
        InventoryAssetTypeChip(labelKey: "inventory.chip.texture", assetType: 0),
        InventoryAssetTypeChip(labelKey: "inventory.chip.animation", assetType: 20),
        InventoryAssetTypeChip(labelKey: "inventory.chip.gesture", assetType: 21),
        InventoryAssetTypeChip(labelKey: "inventory.chip.script", assetType: 10),
        InventoryAssetTypeChip(labelKey: "inventory.chip.sound", assetType: 1),
    ]

    /// Toggle one chip in the multi-select set (empty = no filter).
    static func togglingChip(_ chip: InventoryAssetTypeChip,
                             in selected: Set<Int>) -> Set<Int> {
        var next = selected
        if next.contains(chip.assetType) {
            next.remove(chip.assetType)
        } else {
            next.insert(chip.assetType)
        }
        return next
    }

    /// Known skeleton folders whose contents are not loaded yet.
    /// Display only: Recent never triggers a background crawl.
    static func unloadedFolderCount(state: InventorySnapshot) -> Int {
        state.folders.keys.filter { !state.loaded.contains($0) }.count
    }

    static func sorted(_ items: [InventoryItemInfo],
                       sortOrder: InventoryItemSortOrder) -> [InventoryItemInfo] {
        switch sortOrder {
        case .nameAscending:
            return items.sorted { $0.name.lowercased() < $1.name.lowercased() }
        case .newestFirst:
            return items.sorted {
                $0.creationDate != $1.creationDate
                    ? $0.creationDate > $1.creationDate
                    : $0.name.lowercased() < $1.name.lowercased()
            }
        }
    }

    /// Filter by selected asset types (effective type, so links match
    /// their target), optional permission/creator/link/search-scope filter,
    /// and sort — Android filterAndSortItems.
    static func filterAndSort(state: InventorySnapshot,
                              items: [InventoryItemInfo],
                              selectedAssetTypes: Set<Int>,
                              sortOrder: InventoryItemSortOrder,
                              filter: InventoryFilterState = InventoryFilterState(),
                              query: String = "",
                              selfId: UUID? = nil,
                              nowEpochSec: Int64 = Int64(
                                  Date().timeIntervalSince1970
                              ),
                              lastLogoffEpochSec: Int64? = nil,
                              loginEpochSec: Int64? = nil) -> [InventoryItemInfo] {
        let filtered = items.filter { item in
            if !selectedAssetTypes.isEmpty,
               !selectedAssetTypes.contains(state.effectiveAssetType(item)) {
                return false
            }
            if filter.hasActiveItemFilter || !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return InventoryTabsPolicy.matchesFilters(
                    state: state,
                    item: item,
                    query: query,
                    filter: filter,
                    selfId: selfId,
                    nowEpochSec: nowEpochSec,
                    lastLogoffEpochSec: lastLogoffEpochSec,
                    loginEpochSec: loginEpochSec
                )
            }
            return true
        }
        return sorted(filtered, sortOrder: sortOrder)
    }

    /// Loaded, non-trashed items inside the Recent window, optionally
    /// chip-filtered, permission/creator/link-filtered, and query-filtered —
    /// Android recentItems, with unknown creation dates excluded (see header).
    static func recentItems(state: InventorySnapshot,
                            window: InventoryRecentTimeWindow,
                            nowEpochSec: Int64,
                            loginEpochSec: Int64?,
                            selectedAssetTypes: Set<Int> = [],
                            query: String = "",
                            sortOrder: InventoryItemSortOrder = .newestFirst,
                            filter: InventoryFilterState = InventoryFilterState(),
                            selfId: UUID? = nil,
                            lastLogoffEpochSec: Int64? = nil) -> [InventoryItemInfo] {
        guard let cutoff = window.cutoffEpochSec(
            nowEpochSec: nowEpochSec, loginEpochSec: loginEpochSec
        ) else {
            return []
        }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var seen = Set<UUID>()
        var matches: [InventoryItemInfo] = []
        for folderId in state.items.keys.sorted(by: { $0.uuidString < $1.uuidString }) {
            for item in state.items[folderId] ?? [] {
                guard seen.insert(item.id).inserted else { continue }
                if state.isItemInTrash(item) { continue }
                if item.creationDate <= 0 { continue }
                if Int64(item.creationDate) < cutoff { continue }
                if !selectedAssetTypes.isEmpty,
                   !selectedAssetTypes.contains(state.effectiveAssetType(item)) {
                    continue
                }
                if !InventoryTabsPolicy.matchesFilters(
                    state: state,
                    item: item,
                    query: trimmed,
                    filter: filter,
                    selfId: selfId,
                    nowEpochSec: nowEpochSec,
                    lastLogoffEpochSec: lastLogoffEpochSec,
                    loginEpochSec: loginEpochSec
                ) {
                    continue
                }
                matches.append(item)
            }
        }
        return sorted(matches, sortOrder: sortOrder)
    }

    /// Android formatRelativeAge thresholds, as a structured value.
    /// Nil when the creation date is unknown.
    static func relativeAge(creationDateSec: Int32,
                            nowEpochSec: Int64) -> InventoryRelativeAge? {
        guard creationDateSec > 0 else { return nil }
        let diff = max(0, nowEpochSec - Int64(creationDateSec))
        switch diff {
        case ..<60: return .justNow
        case ..<3_600: return .minutes(diff / 60)
        case ..<86_400: return .hours(diff / 3_600)
        case ..<(30 * 86_400): return .days(diff / 86_400)
        default: return .months(diff / (30 * 86_400))
        }
    }

    /// Give-to-resident decision, in Android giveInventoryItem's
    /// guard order: connected, recipient, link, transfer, trash.
    static func giveDecision(state: InventorySnapshot,
                             item: InventoryItemInfo,
                             recipientId: UUID,
                             selfId: UUID?,
                             isConnected: Bool) -> InventoryGiveDecision {
        guard isConnected else { return .denied(.notConnected) }
        guard recipientId != InventoryStreaming.nullUuid else {
            return .denied(.invalidRecipient)
        }
        guard recipientId != selfId else { return .denied(.selfRecipient) }
        guard !item.isLink else { return .denied(.isLink) }
        guard item.canOwnerTransfer else { return .denied(.noTransferPermission) }
        guard !state.isItemInTrash(item) else { return .denied(.inTrash) }
        let noCopy = !item.canOwnerCopy
        return .allowed(requiresNoCopyConfirm: noCopy,
                        removesLocalCopyAfterConfirmedSend: noCopy)
    }
}
