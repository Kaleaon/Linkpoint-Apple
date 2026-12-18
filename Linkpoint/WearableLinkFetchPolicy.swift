// Mirror cycle 476 (iOS): Android PR #144 merge
// 51d0368108122e6f014a9bba17e584c373c2b446
// "fix(wearables): resolve shape code zero and fetch unloaded
// link targets via FetchInventory2" (3f +696/-72; ViewerSession
// +166/-62, Models +10/-4, tests +520/-6), read exactly via the
// PAT route (gh.py, GH_LIMIT=1000000). Bounded chunk: the pure
// decision layer below plus the guarded resolver semantics in
// WearableResolutionPolicy / InventoryLinkResolution. The live
// SessionBridge fetch/send wiring is catch-up (see
// docs/WEARABLE-LINK-FETCH-IOS.md); PR #292 (e8b0e834, BoM/ARC/
// VisualParams version-token caching) and the other burst PRs in
// b1aaaf5a..e8b0e834 are queued, not claimed here.
//
// iOS parameters: Swift/SwiftUI, touch, single-window phone/
// tablet, safe areas owned by the shell, strict lifecycle. Pure
// value-type policy: no SwiftUI/UIKit/network. The shell binds
// live inventory + worn map + capabilities (single source),
// presents notices in its safe-area sheet (48 pt targets), and
// executes fetch/send decisions; a backgrounded app must
// re-check connected state before applying a fetched wear,
// exactly as Android re-checks CONNECTED + circuit.
//
// Credited prior iOS work, not duplicated:
// WearableResolutionPolicy (cycles 420-422 slot/COF resolution),
// AgentWearablesCofSyncPolicy / AgentWearablesFoundationPolicy
// (COF sync, AgentWearablesRequest Low 381), Inventory.swift
// snapshot/link resolution, RlvaSharedFolderPolicy (RLVa gates
// are inputs here, never re-decided).
//
// Android defects deliberately NOT copied:
//  - wearItem returns true before the async fetch resolves ->
//    .fetchThenWear is explicitly pending, never "worn".
//  - applyFolderOutfit returns an estimated count before the
//    async apply -> the estimate is labelled, not applied.
//  - CancellationException was swallowed by runCatching ->
//    shell must propagate CancellationError, empty only on
//    ordinary fetch/parse failure (documented contract).
// UNVERIFIED-ON-APPLE (no Xcode); Appetize verdict owed.

import Foundation

enum WearableLinkFetchPolicy {
    typealias Item = WearableResolutionPolicy.Item
    typealias Inventory = WearableResolutionPolicy.Inventory
    typealias Worn = WearableResolutionPolicy.Worn
    typealias Slot = WearableResolutionPolicy.Slot

    static let fetchInventory2Cap = "FetchInventory2"
    static let inventoryApiV3Cap = "InventoryAPIv3"
    /// Android fetchInventoryItems batches FetchInventory2 by 50.
    static let fetchBatchSize = 50
    /// Android ensureLinkTargetsLoaded follows at most 3 rounds
    /// (link -> fetched link -> fetched link).
    static let maxFetchRounds = 3
    /// Notice-sheet controls (Android 48 dp; above 44 pt HIG).
    static let minTouchTarget: Double = 48
    static let nullUuid = UUID(
        uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
    )

    static let rlvaNotice = "Outfit changes are restricted by RLVa"

    static func couldNotLoadNotice(name: String) -> String {
        "Could not load linked item \"\(name)\""
    }

    // MARK: Capability + needs-fetch gate

    /// Android hasItemFetchCapability: either cap present and
    /// non-blank (whitespace-only counts as absent).
    static func hasItemFetchCapability(
        capabilities: [String: String]
    ) -> Bool {
        [fetchInventory2Cap, inventoryApiV3Cap].contains { cap in
            !(capabilities[cap] ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .isEmpty
        }
    }

    /// Android needsLinkTargetFetch, branch order exact: only
    /// AT_LINK with a non-null, unloaded target; object links
    /// (invType 6) and attachment links (invType 17) never
    /// fetch here; a worn entry already carrying a real asset
    /// for the target suppresses the fetch.
    static func needsLinkTargetFetch(
        _ item: Item, inventory: Inventory, worn: [Worn]
    ) -> Bool {
        if item.assetType != WearableResolutionPolicy.assetLink {
            return false
        }
        guard let targetId = item.assetId, targetId != nullUuid
        else { return false }
        if inventory.findItem(targetId) != nil { return false }
        if item.invType == 6 || item.invType == 17 { return false }
        return !worn.contains {
            $0.itemId == targetId && $0.assetId != nullUuid
        }
    }

    // MARK: Single wear decision

    enum WearDecision: Equatable {
        /// Target loaded (or not a link): wear the resolved item.
        case proceedResolved(resolvedId: UUID)
        /// Fetch the target first, re-check connected, then wear
        /// only if resolution leaves AT_LINK; else notice +
        /// AgentWearablesRequest. Pending, not worn.
        case fetchThenWear(targetId: UUID)
        case blockedRlva(notice: String)
        /// No fetch capability (or still unresolved after
        /// fetch): notice + AgentWearablesRequest, wear nothing.
        case couldNotLoad(notice: String)
    }

    /// Android wearItem head: RLVa add-outfit gate runs BEFORE
    /// the fetch (no layer known yet); without a fetch cap the
    /// wear fails immediately instead of recording a null asset.
    static func wearDecision(
        _ item: Item, inventory: Inventory, worn: [Worn],
        capabilities: [String: String], rlvaCanAddOutfit: Bool
    ) -> WearDecision {
        if needsLinkTargetFetch(item, inventory: inventory, worn: worn) {
            if !rlvaCanAddOutfit {
                return .blockedRlva(notice: rlvaNotice)
            }
            if hasItemFetchCapability(capabilities: capabilities) {
                // needsLinkTargetFetch guarantees a target id.
                return .fetchThenWear(targetId: item.assetId ?? item.id)
            }
            return .couldNotLoad(
                notice: couldNotLoadNotice(name: item.name)
            )
        }
        return .proceedResolved(
            resolvedId: inventory.resolveItem(item).id
        )
    }

    /// After the fetch: wear only a genuinely resolved target.
    static func postFetchWearDecision(
        _ item: Item, inventory: Inventory
    ) -> WearDecision {
        let resolved = inventory.resolveItem(item)
        if resolved.assetType != WearableResolutionPolicy.assetLink {
            return .proceedResolved(resolvedId: resolved.id)
        }
        return .couldNotLoad(notice: couldNotLoadNotice(name: item.name))
    }

    /// Android wearResolvedItem asset rule: resolved asset, else
    /// the matching worn entry's asset; null never proceeds.
    static func effectiveAssetId(
        resolved: Item, matchingWorn: Worn?
    ) -> UUID? {
        if let assetId = resolved.assetId, assetId != nullUuid {
            return assetId
        }
        if let assetId = matchingWorn?.assetId, assetId != nullUuid {
            return assetId
        }
        return nil
    }

    enum ResolvedWearDecision: Equatable {
        case proceed(assetId: UUID)
        case blockedRlva(notice: String)
        case couldNotLoad(notice: String)
    }

    /// RLVa layer gate (add, plus remove when replacing) runs
    /// before the null-asset refusal, matching Android order.
    static func resolvedWearDecision(
        resolved: Item, replacedCount: Int,
        rlvaCanAddLayer: Bool, rlvaCanRemoveLayer: Bool,
        matchingWorn: Worn?
    ) -> ResolvedWearDecision {
        if !rlvaCanAddLayer
            || (replacedCount > 0 && !rlvaCanRemoveLayer) {
            return .blockedRlva(notice: rlvaNotice)
        }
        guard let assetId = effectiveAssetId(
            resolved: resolved, matchingWorn: matchingWorn
        )
        else {
            return .couldNotLoad(
                notice: couldNotLoadNotice(name: resolved.name)
            )
        }
        return .proceed(assetId: assetId)
    }

    /// Android transmitWornWearables: after AgentIsNowWearing,
    /// any null-asset worn entry triggers AgentWearablesRequest
    /// so the server re-sends authoritative asset ids.
    static func transmitNeedsWearablesRequest(worn: [Worn]) -> Bool {
        worn.contains { $0.assetId == nullUuid }
    }

    // MARK: Ensure-loaded rounds

    /// One ensureLinkTargetsLoaded round: missing target ids in
    /// first-seen order, skipping visited ids (visited is
    /// threaded across rounds so cycles terminate). Empty
    /// result = done; an empty fetch also ends the loop.
    static func missingTargetIds(
        current: [Item], inventory: Inventory,
        visited: Set<UUID>
    ) -> (missing: [UUID], visited: Set<UUID>) {
        var visited = visited
        var missing: [UUID] = []
        for item in current {
            if item.assetType != WearableResolutionPolicy.assetLink {
                continue
            }
            guard let targetId = item.assetId, targetId != nullUuid
            else { continue }
            if inventory.findItem(targetId) == nil
                && visited.insert(targetId).inserted {
                missing.append(targetId)
            }
        }
        return (missing, visited)
    }

    static func shouldContinueFetchRounds(
        round: Int, fetchedCount: Int
    ) -> Bool {
        round + 1 < maxFetchRounds && fetchedCount > 0
    }

    // MARK: FetchInventory2 request plan

    struct FetchRequestItem: Equatable {
        var itemId: UUID
        var ownerId: UUID
    }

    struct FetchBatch: Equatable {
        /// Top-level agent_id (PR #144 adds it; older requests
        /// omitted it and some grids reject the fetch).
        var agentId: UUID
        var items: [FetchRequestItem]
    }

    /// Batches of 50, order preserved, duplicate ids fetched
    /// once. Remaining ids after FetchInventory2 fall back to
    /// per-item InventoryAPIv3 (AIS) gets in the shell.
    static func fetchBatches(
        missing: [UUID], agentId: UUID
    ) -> [FetchBatch] {
        var seen = Set<UUID>()
        let unique = missing.filter { seen.insert($0).inserted }
        return stride(from: 0, to: unique.count, by: fetchBatchSize)
            .map { start in
                FetchBatch(
                    agentId: agentId,
                    items: unique[start ..< min(
                        start + fetchBatchSize, unique.count
                    )]
                    .map {
                        FetchRequestItem(
                            itemId: $0, ownerId: agentId
                        )
                    }
                )
            }
    }

    // MARK: Fetched-item merge

    struct LocatedItem: Equatable {
        var parentId: UUID
        var item: Item
    }

    /// Android fetch merge: null-id records dropped; a fetched
    /// item is removed from every other folder before landing
    /// in its parent folder (no duplicates across folders);
    /// the parent folder is re-sorted by lowercased name.
    static func mergeFetched(
        folders: [UUID: [Item]], fetched: [LocatedItem]
    ) -> [UUID: [Item]] {
        var next = folders
        for located in fetched {
            let item = located.item
            if item.id == nullUuid { continue }
            for folderId in Array(next.keys)
                where folderId != located.parentId {
                if next[folderId]?.contains(
                    where: { $0.id == item.id }
                ) == true {
                    next[folderId]?.removeAll { $0.id == item.id }
                }
            }
            var parent = next[located.parentId] ?? []
            parent.removeAll { $0.id == item.id }
            parent.append(item)
            next[located.parentId] = parent.sorted {
                $0.name.lowercased() < $1.name.lowercased()
            }
        }
        return next
    }

    // MARK: Folder outfit decisions

    enum FolderOutfitDecision: Equatable {
        case applyNow
        /// Fetch unresolved links, re-check connected, then
        /// apply. estimatedCount is Android's pre-fetch estimate
        /// (slot-resolved or effective 5/13/6/49), NOT applied.
        case fetchThenApply(estimatedCount: Int)
    }

    static func folderOutfitDecision(
        rawItems: [Item], inventory: Inventory, worn: [Worn],
        capabilities: [String: String]
    ) -> FolderOutfitDecision {
        let unresolved = rawItems.filter {
            needsLinkTargetFetch($0, inventory: inventory, worn: worn)
        }
        if unresolved.isEmpty
            || !hasItemFetchCapability(capabilities: capabilities) {
            return .applyNow
        }
        let estimated = rawItems.count { item in
            let eff = inventory.effectiveAssetType(item)
            return WearableResolutionPolicy.resolveWearableSlot(
                item, inventory: inventory, worn: worn
            ) != nil
                || eff == 5 || eff == 13 || eff == 6 || eff == 49
        }
        return .fetchThenApply(estimatedCount: estimated)
    }

    /// Links to prefetch before a replace-outfit apply: the
    /// outfit folder's links, plus the COF's links when
    /// replacing (Android wearOutfit head).
    static func outfitPrefetchLinks(
        folderItems: [Item], cofItems: [Item], replace: Bool
    ) -> [Item] {
        var links = folderItems.filter {
            $0.assetType == WearableResolutionPolicy.assetLink
        }
        if replace {
            links += cofItems.filter {
                $0.assetType == WearableResolutionPolicy.assetLink
            }
        }
        return links
    }

    /// Replace-outfit null-asset skip rule: with a fetch cap a
    /// still-null asset always skips (it should have loaded);
    /// without one, legacy null-asset wear survives only for
    /// stackable clothing with nothing real being displaced.
    static func outfitNullAssetSkips(
        hasFetchCapability: Bool, slot: Slot,
        existingHasRealAsset: Bool, matchingHasRealAsset: Bool
    ) -> Bool {
        if hasFetchCapability || slot.isBodyPart { return true }
        let allowsMultiple = !(slot.isBodyPart || slot == .physics)
        if !allowsMultiple && existingHasRealAsset { return true }
        return matchingHasRealAsset
    }

    enum UnresolvedKind: Equatable {
        case brokenOutfitLink
        case unresolvedWearableLink
    }

    static func unresolvedNotice(
        count: Int, kind: UnresolvedKind
    ) -> String? {
        guard count > 0 else { return nil }
        let noun: String
        switch kind {
        case .brokenOutfitLink:
            noun = count == 1 ? "broken outfit link"
                : "broken outfit links"
        case .unresolvedWearableLink:
            noun = count == 1 ? "unresolved wearable link"
                : "unresolved wearable links"
        }
        return "Skipped \(count) \(noun)"
    }

    /// Replace-outfit: request authoritative wearables only
    /// when nothing applied and nothing was removed.
    static func shouldRequestAfterReplaceOutfit(
        appliedCount: Int, removedCount: Int, unresolvedCount: Int
    ) -> Bool {
        unresolvedCount > 0 && appliedCount == 0 && removedCount == 0
    }

    /// Folder outfit: request when no wearable applied at all.
    static func shouldRequestAfterFolderOutfit(
        appliedWearableCount: Int, unresolvedCount: Int
    ) -> Bool {
        unresolvedCount > 0 && appliedWearableCount == 0
    }

    // MARK: Queue unloaded-link prefetch behind busy operation

    /// Android 99550b9d ("Queue unloaded-link outfit prefetch
    /// behind active operation"): an unloaded link only needs
    /// a background prefetch, so its wear serializes behind
    /// the active outfit operation instead of failing busy;
    /// nothing is rezzed while the guard is held, and the
    /// queued completion runs once the operation finishes.
    /// A resolved item would mutate immediately, so it still
    /// fails fast. Broader than needsLinkTargetFetch: object
    /// links (invType 6) queue too (Android's queued test
    /// item is an invType-6 hat link).
    static func isUnloadedLink(
        _ item: Item, inventory: Inventory
    ) -> Bool {
        if item.assetType != WearableResolutionPolicy.assetLink {
            return false
        }
        guard let targetId = item.assetId, targetId != nullUuid
        else { return false }
        return inventory.findItem(targetId) == nil
    }

    enum OutfitMutationAdmission: Equatable {
        /// No operation in flight: run now.
        case proceed
        /// Busy, but only a prefetch is needed: accept and
        /// queue behind the active operation (reported as
        /// success-queued, never as already worn/rezzed).
        case queuePrefetch
        /// Busy and the item would mutate immediately:
        /// fail fast with outfitBusyNotice.
        case failFastBusy
    }

    /// Android's busy reason contains "in progress".
    static let outfitBusyNotice =
        "Another outfit change is in progress."

    /// Queued is success, never "worn": the shell shows this
    /// until the drain actually rezzes/wears the link.
    static func queuedPrefetchNotice(name: String) -> String {
        "Queued \(name) — it will be worn when the current "
            + "outfit change finishes."
    }

    static func outfitMutationAdmission(
        isBusy: Bool, item: Item, inventory: Inventory
    ) -> OutfitMutationAdmission {
        if !isBusy { return .proceed }
        if isUnloadedLink(item, inventory: inventory) {
            return .queuePrefetch
        }
        return .failFastBusy
    }

    /// One queued unloaded-link wear. Ids only: the shell
    /// re-resolves against the live snapshot at drain time
    /// (strict iOS lifecycle: re-check connected first, a
    /// backgrounded app must not rez on stale state).
    struct QueuedPrefetchWear: Equatable {
        let itemId: UUID
        let targetId: UUID
        let replace: Bool
        /// Encoded attach point when queued from attachItem
        /// (point | 0x80 = add); nil = plain wear. Defaulted
        /// so cycle-730 constructions stay valid.
        var attachPoint: Int? = nil
    }

    /// FIFO of queued prefetch wears. Duplicate taps on the
    /// same link coalesce (first entry wins, including its
    /// replace flag); draining is refused while busy so
    /// nothing rezzes under the active operation's guard.
    struct PrefetchWearQueue: Equatable {
        private(set) var pending: [QueuedPrefetchWear] = []

        var isEmpty: Bool { pending.isEmpty }
        var count: Int { pending.count }

        /// Returns false when the link is already queued.
        @discardableResult
        mutating func enqueue(
            _ entry: QueuedPrefetchWear
        ) -> Bool {
            if pending.contains(where: {
                $0.itemId == entry.itemId
            }) {
                return false
            }
            pending.append(entry)
            return true
        }

        /// Next entry to run, only once the guard is free.
        mutating func dequeueNext(
            isBusy: Bool
        ) -> QueuedPrefetchWear? {
            if isBusy || pending.isEmpty { return nil }
            return pending.removeFirst()
        }

        /// Login/disconnect: queued wears never survive a
        /// session boundary.
        mutating func clear() {
            pending.removeAll()
        }
    }
}
