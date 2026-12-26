// Linkpoint for iOS — WearablesController, WearablesCofCoordinator,
// and WearablesTransport.
//
// Reconciles the three staged wearable policies:
// - WearableResolutionPolicy (cycle 420 + d5c1e82b): 17 slots,
//   AT_LINK chain resolution, guarded fallback, mandatory body-part
//   protection, COF stale decision, save-outfit link plan.
// - AgentWearablesCofSyncPolicy (cycle 422 / PR #69): serial reset
//   to 1 on login & disconnect, COF mutex/actor serialization,
//   detach-to-take-off routing, save-outfit supplement link.
// - AgentWearablesFoundationPolicy (cycle 423 / PR #59): COF folder
//   types (46 / 48), inbound AgentWearablesUpdate replacement,
//   one-shot AgentWearablesRequest, sorted transmit order, RLVa
//   gates, and touch-row helpers.
//
// Pure Swift (Foundation + Observation) so LinkpointCore SwiftPM unit
// tests run without UIKit or linkpoint_base. Wire serialization
// belongs in linkpoint-base commonMain — this coordinator never
// encodes raw UDP packets.

import Foundation
import Observation

// MARK: - Transport contract

/// Session transport adapter for live wearable packet verbs, RLVa
/// gates, and inventory/COF operations. Conformed to by
/// `SessionBridge` on iOS and mocked in unit tests.
@MainActor
protocol WearablesTransport: AnyObject {
    var isConnected: Bool { get }
    var hasCircuit: Bool { get }
    /// True only when `linkpoint-base` exposes live wearable packet
    /// verbs (`AgentWearablesRequest`, `AgentWearablesUpdate`,
    /// `AgentIsNowWearing`, `AgentSetAppearance`,
    /// `RezSingleAttachmentFromInv`, `ObjectDetach`). When false,
    /// live packet-backed mutations are gated cleanly while COF
    /// inspection and save-outfit creation still use existing
    /// inventory verbs.
    var supportsLiveWearablePackets: Bool { get }
    var currentInventorySnapshot: InventorySnapshot { get }

    // RLVa gates
    func canAddOutfit(layer: String?) -> Bool
    func canRemoveOutfit(layer: String?) -> Bool
    func canDetach(itemId: UUID) -> Bool

    // Live wearable packet verbs (delegated to linkpoint-base)
    func sendAgentWearablesRequest() async -> Bool
    func sendAgentWearablesUpdate(
        serial: Int64,
        wearables: [WearableResolutionPolicy.Worn]
    ) async -> Bool
    func sendAgentIsNowWearing(
        wearables: [WearableResolutionPolicy.Worn]
    ) async -> Bool
    func sendAgentSetAppearance() async -> Bool
    func rezSingleAttachmentFromInv(
        itemId: UUID,
        name: String,
        description: String,
        attachPoint: Int
    ) async -> Bool
    func detachObject(itemId: UUID) async -> Bool

    // Existing inventory verbs (COF inspection, link cleanup, save outfit)
    func fetchInventoryFolder(id: UUID) async throws
    func createInventoryFolder(parentId: UUID, name: String) async throws -> UUID
    func createInventoryLink(
        folderId: UUID,
        targetId: UUID,
        assetType: Int,
        invType: Int,
        name: String,
        description: String
    ) async -> UUID
    func createInventoryLinks(
        folderId: UUID,
        requests: [AisLinkRequest]
    ) async throws -> [UUID?]
    func deleteInventoryItem(itemId: UUID) async -> Bool
    func refreshInventorySnapshot() async -> InventorySnapshot
    /// Delete transport mode for `WearablesCofCoordinator` bounded delete waves.
    /// Defaults to `.udpSequential` (wave width 1) until AIS HTTP delete is wired.
    var cofDeleteTransport: AisBatchCofSyncPolicy.Transport { get }

    // Optional ViewerSession single-source-of-truth delegation hooks.
    // When `delegatesMutationsToSession` is true, `WearablesController`
    // delegates live wear/take-off/attach/detach/outfit mutations directly
    // to `ViewerSession` (which owns `wornWearables`, `wearableSerial`,
    // and `cofMutex`-serialized COF sync) and receives authoritative worn
    // updates via `handleInboundAgentWearablesUpdate`.
    var delegatesMutationsToSession: Bool { get }
    func sessionWearInventoryItem(itemId: UUID) async -> Bool
    func sessionTakeOffWearable(slotCode: Int) async -> Bool
    func sessionDetachInventoryItem(itemId: UUID) async -> Bool
    func sessionAttachInventoryItem(itemId: UUID, attachPoint: Int) async -> Bool
    func sessionWearOutfitFolder(folderId: UUID, replace: Bool) async -> Int
}

extension WearablesTransport {
    var cofDeleteTransport: AisBatchCofSyncPolicy.Transport { .udpSequential }
    var delegatesMutationsToSession: Bool { false }
    func createInventoryLinks(
        folderId: UUID,
        requests: [AisLinkRequest]
    ) async throws -> [UUID?] {
        guard !requests.isEmpty else { return [] }
        var results: [UUID?] = []
        results.reserveCapacity(requests.count)
        for request in requests {
            try Task.checkCancellation()
            guard let targetId = UUID(uuidString: request.targetId) else {
                results.append(nil)
                continue
            }
            let created = await createInventoryLink(
                folderId: folderId,
                targetId: targetId,
                assetType: request.assetType,
                invType: request.invType,
                name: request.name,
                description: request.description
            )
            results.append(created)
        }
        return results
    }

    func sessionWearInventoryItem(itemId: UUID) async -> Bool { false }
    func sessionTakeOffWearable(slotCode: Int) async -> Bool { false }
    func sessionDetachInventoryItem(itemId: UUID) async -> Bool { false }
    func sessionAttachInventoryItem(itemId: UUID, attachPoint: Int) async -> Bool { false }
    func sessionWearOutfitFolder(folderId: UUID, replace: Bool) async -> Int { 0 }
}

// MARK: - Inbound update payload (decoded by base / test fixture)

struct InboundWearableEntry: Equatable, Sendable {
    let slotCode: Int
    let itemId: UUID
    let assetId: UUID
    let name: String

    init(slotCode: Int, itemId: UUID, assetId: UUID, name: String = "") {
        self.slotCode = slotCode
        self.itemId = itemId
        self.assetId = assetId
        self.name = name
    }
}

// MARK: - Save-outfit result

struct SaveOutfitResult: Equatable {
    let succeeded: Bool
    let folderId: UUID?
    let sentLinkCount: Int
    let supplementedLinkCount: Int
    let message: String
}

// MARK: - Inventory action-sheet specification

/// Pure decision model for `InventoryActionSheetView` wearable &
/// attachment rows. Keeps UI logic testable under `LinkpointCore`.
struct InventoryWearableActionSpec: Equatable {
    let resolvedSlot: WearableResolutionPolicy.Slot?
    let isWearable: Bool
    let isAttachment: Bool
    let isMandatoryBodyPart: Bool
    let isCurrentlyWorn: Bool
    let isInCurrentOutfit: Bool

    var showsWearRow: Bool { isWearable }
    var showsTakeOffRow: Bool { isWearable && (isCurrentlyWorn || isInCurrentOutfit || isMandatoryBodyPart) }
    var takeOffEnabled: Bool {
        AgentWearablesFoundationPolicy.takeOffRowEnabled(isMandatory: isMandatoryBodyPart)
    }

    var showsAttachRow: Bool { isAttachment && !isWearable }
    var showsDetachRow: Bool { isAttachment && !isWearable }

    var wearSubtitle: String? {
        resolvedSlot?.label
    }

    var takeOffSubtitle: String {
        if isMandatoryBodyPart {
            return "Required body part cannot be removed without a replacement"
        }
        if let slot = resolvedSlot {
            return "Remove from \(slot.label)"
        }
        return "Remove wearable"
    }

    var mandatoryRefusalNotice: String {
        WearableResolutionPolicy.bodyPartRemovalNotice(slot: resolvedSlot)
    }

    static func evaluate(
        item: InventoryItemInfo,
        snapshot: InventorySnapshot,
        worn: [WearableResolutionPolicy.Worn]
    ) -> InventoryWearableActionSpec {
        let policyInv = snapshot.toWearablePolicyInventory()
        let policyItem = item.toWearablePolicyItem()
        let slot = WearableResolutionPolicy.resolveWearableSlot(
            policyItem, inventory: policyInv, worn: worn
        )
        let isWearable = WearableResolutionPolicy.isWearableItem(
            policyItem, inventory: policyInv, worn: worn
        )
        let isMandatory = WearableResolutionPolicy.isBodyPartItem(
            policyItem, inventory: policyInv, worn: worn
        )
        let eff = policyInv.effectiveAssetType(policyItem)
        let isAttachment = !isWearable && (
            eff == WearableResolutionPolicy.assetObject
                || eff == WearableResolutionPolicy.assetMesh
        )
        let targetId = policyInv.linkTargetId(policyItem)
        let isWorn = worn.contains { $0.itemId == item.id || $0.itemId == targetId }
        let cofItems: [InventoryItemInfo]
        if let cofId = snapshot.currentOutfitFolderId() {
            cofItems = snapshot.items[cofId] ?? []
        } else {
            cofItems = []
        }
        let inCof = cofItems.contains { entry in
            AgentWearablesFoundationPolicy.alreadyLinked(
                entryIdIsTarget: entry.id == item.id || entry.id == targetId,
                entryIsLink: entry.assetType == WearableResolutionPolicy.assetLink,
                entryAssetIdIsTarget: entry.assetId == targetId || entry.assetId == item.id
            )
        }
        return InventoryWearableActionSpec(
            resolvedSlot: slot,
            isWearable: isWearable,
            isAttachment: isAttachment,
            isMandatoryBodyPart: isMandatory,
            isCurrentlyWorn: isWorn,
            isInCurrentOutfit: inCof
        )
    }
}

// MARK: - Single-actor COF serializer (Requirement 5)

/// Serializes all COF link removals, outfit sweeps, COF add syncs,
/// take-off cleanups, and detach cleanups inside a single Swift actor
/// queue matching `AgentWearablesCofSyncPolicy.swift:L144-L164`.
actor WearablesCofCoordinator {
    struct SweepOutcome: Equatable, Sendable {
        let detachedTargetIds: [UUID]
        let removedLinkIds: [UUID]
    }

    struct SyncOutcome: Equatable, Sendable {
        let removedStaleLinkIds: [UUID]
        let createdLinkIds: [UUID]
    }

    // FIFO operation lock. A Swift actor alone does NOT serialize
    // these operations: actor jobs interleave at every suspension
    // point (await deleteItem/createLink), so concurrent COF
    // cleanups overlapped (Appetize 48990289772: maxConcurrent 3).
    // Every public operation holds this lock across its awaits,
    // matching the Android COF mutex. Compound operations call the
    // *Locked helpers directly and never re-enter a public entry,
    // so the lock cannot self-deadlock. Ownership transfers to the
    // longest-waiting caller on release (lockHeld stays true).
    private var operationLockHeld = false
    private var operationLockWaiters: [CheckedContinuation<Void, Never>] = []

    private func acquireOperationLock() async {
        if !operationLockHeld {
            operationLockHeld = true
            return
        }
        await withCheckedContinuation { continuation in
            operationLockWaiters.append(continuation)
        }
    }

    private func releaseOperationLock() {
        if operationLockWaiters.isEmpty {
            operationLockHeld = false
        } else {
            operationLockWaiters.removeFirst().resume()
        }
    }

    /// Best-effort deletion of COF link items. Empty list is a no-op
    /// without invoking the delete closure.
    func removeCofLinks(
        itemIds: [UUID],
        deleteTransport: AisBatchCofSyncPolicy.Transport = .udpSequential,
        maxDeleteConcurrency: Int = AisBatchCofSyncPolicy.defaultDeleteConcurrency,
        deleteItem: @Sendable @escaping (UUID) async -> Bool
    ) async -> [UUID] {
        await acquireOperationLock()
        defer { releaseOperationLock() }
        let lockDecision = AgentWearablesCofSyncPolicy.cofLocking(
            .removeLinks(count: itemIds.count), alreadyHoldingLock: false
        )
        guard lockDecision.locks else { return [] }
        return await removeCofLinksLocked(
            itemIds: itemIds,
            deleteTransport: deleteTransport,
            maxConcurrency: maxDeleteConcurrency,
            deleteItem: deleteItem
        )
    }

    /// Internal locked variant called by actor-isolated compound
    /// operations (syncCof, takeOffStaleCleanup, outfitReplaceSweep).
    /// Executes deletes in bounded waves from `AisBatchCofSyncPolicy.deleteWaves`
    /// while holding the FIFO operation lock and preserving input order.
    private func removeCofLinksLocked(
        itemIds: [UUID],
        deleteTransport: AisBatchCofSyncPolicy.Transport = .udpSequential,
        maxConcurrency: Int = AisBatchCofSyncPolicy.defaultDeleteConcurrency,
        deleteItem: @Sendable @escaping (UUID) async -> Bool
    ) async -> [UUID] {
        guard !AgentWearablesFoundationPolicy.removeCofNoOps(count: itemIds.count) else {
            return []
        }
        let idByString = Dictionary(
            itemIds.map { ($0.uuidString.lowercased(), $0) },
            uniquingKeysWith: { first, _ in first }
        )
        let waves = AisBatchCofSyncPolicy.deleteWaves(
            itemIds: itemIds.map { $0.uuidString.lowercased() },
            transport: deleteTransport,
            maxConcurrency: maxConcurrency
        )
        var removed: [UUID] = []
        removed.reserveCapacity(itemIds.count)
        for wave in waves {
            if Task.isCancelled { break }
            let waveUUIDs = wave.compactMap { idByString[$0] }
            if waveUUIDs.count <= 1 {
                for id in waveUUIDs {
                    if Task.isCancelled { break }
                    _ = await deleteItem(id)
                    removed.append(id)
                }
            } else {
                await withTaskGroup(of: Void.self) { group in
                    for id in waveUUIDs {
                        group.addTask {
                            guard !Task.isCancelled else { return }
                            _ = await deleteItem(id)
                        }
                    }
                    await group.waitForAll()
                }
                removed.append(contentsOf: waveUUIDs)
            }
        }
        return removed
    }

    /// Computes stale COF entries INSIDE the actor lock and removes
    /// them (matches `AgentWearablesCofSyncPolicy.swift:L144-L176`).
    func takeOffStaleCleanup(
        cofItems: [InventoryItemInfo],
        removedItemId: UUID,
        deleteTransport: AisBatchCofSyncPolicy.Transport = .udpSequential,
        maxDeleteConcurrency: Int = AisBatchCofSyncPolicy.defaultDeleteConcurrency,
        deleteItem: @Sendable @escaping (UUID) async -> Bool
    ) async -> [UUID] {
        await acquireOperationLock()
        defer { releaseOperationLock() }
        let staleIds = cofItems.compactMap { entry -> UUID? in
            let isStale = AgentWearablesCofSyncPolicy.isStaleCofEntry(
                entryIsLink: entry.assetType == AgentWearablesCofSyncPolicy.assetLink,
                entryIdInSet: entry.id == removedItemId,
                entryAssetIdInSet: entry.assetId == removedItemId
            )
            return isStale ? entry.id : nil
        }
        return await removeCofLinksLocked(
            itemIds: staleIds,
            deleteTransport: deleteTransport,
            maxConcurrency: maxDeleteConcurrency,
            deleteItem: deleteItem
        )
    }

    /// Computes stale COF entries for a detached attachment
    /// (`{itemId, targetId}`) inside the actor and removes them.
    func detachStaleCleanup(
        cofItems: [InventoryItemInfo],
        itemId: UUID,
        targetId: UUID,
        deleteTransport: AisBatchCofSyncPolicy.Transport = .udpSequential,
        maxDeleteConcurrency: Int = AisBatchCofSyncPolicy.defaultDeleteConcurrency,
        deleteItem: @Sendable @escaping (UUID) async -> Bool
    ) async -> [UUID] {
        await acquireOperationLock()
        defer { releaseOperationLock() }
        let ids: Set<UUID> = [itemId, targetId]
        let staleIds = cofItems.compactMap { entry -> UUID? in
            let isStale = AgentWearablesCofSyncPolicy.isStaleCofEntry(
                entryIsLink: entry.assetType == AgentWearablesCofSyncPolicy.assetLink,
                entryIdInSet: ids.contains(entry.id),
                entryAssetIdInSet: entry.assetId.map { ids.contains($0) } ?? false
            )
            return isStale ? entry.id : nil
        }
        return await removeCofLinksLocked(
            itemIds: staleIds,
            deleteTransport: deleteTransport,
            maxConcurrency: maxDeleteConcurrency,
            deleteItem: deleteItem
        )
    }

    /// Runs the `wearOutfit(replace: true)` COF sweep inside the
    /// actor using `WearableResolutionPolicy.cofStaleDecision`.
    func outfitReplaceSweep(
        cofItems: [InventoryItemInfo],
        inventory: WearableResolutionPolicy.Inventory,
        worn: [WearableResolutionPolicy.Worn],
        incomingTargetIds: Set<UUID>,
        deleteTransport: AisBatchCofSyncPolicy.Transport = .udpSequential,
        maxDeleteConcurrency: Int = AisBatchCofSyncPolicy.defaultDeleteConcurrency,
        detachItem: @Sendable (UUID) async -> Bool,
        deleteItem: @Sendable @escaping (UUID) async -> Bool
    ) async -> SweepOutcome {
        await acquireOperationLock()
        defer { releaseOperationLock() }
        var detached: [UUID] = []
        var staleLinkIds: [UUID] = []

        for entry in cofItems {
            if Task.isCancelled { break }
            let policyEntry = entry.toWearablePolicyItem()
            let decision = WearableResolutionPolicy.cofStaleDecision(
                policyEntry,
                inventory: inventory,
                worn: worn,
                incomingTargetIds: incomingTargetIds
            )
            switch decision {
            case .keep:
                continue
            case .staleLink:
                staleLinkIds.append(entry.id)
            case .detachAndStale:
                let targetId = inventory.linkTargetId(policyEntry)
                _ = await detachItem(targetId)
                detached.append(targetId)
                staleLinkIds.append(entry.id)
            }
        }

        let removed = await removeCofLinksLocked(
            itemIds: staleLinkIds,
            deleteTransport: deleteTransport,
            maxConcurrency: maxDeleteConcurrency,
            deleteItem: deleteItem
        )
        return SweepOutcome(detachedTargetIds: detached, removedLinkIds: removed)
    }

    /// Synchronizes COF links after wearing items or applying an outfit
    /// inside the single actor lock using batched AIS v3 link creation.
    func syncCofAddItems(
        cofFolderId: UUID,
        existingCofItems: [InventoryItemInfo],
        itemsToLink: [WearableResolutionPolicy.Item],
        replacedItemIds: Set<UUID>,
        baseOutfitFolder: (id: UUID, name: String)?,
        inventory: WearableResolutionPolicy.Inventory,
        deleteTransport: AisBatchCofSyncPolicy.Transport = .udpSequential,
        maxDeleteConcurrency: Int = AisBatchCofSyncPolicy.defaultDeleteConcurrency,
        deleteItem: @Sendable @escaping (UUID) async -> Bool,
        createLinks: @Sendable (UUID, [AisLinkRequest]) async throws -> [UUID?]
    ) async -> SyncOutcome {
        await acquireOperationLock()
        defer { releaseOperationLock() }

        // 1. Remove stale links for replaced items (and old AT_LINK_FOLDER in replace mode).
        let cofEntries = existingCofItems.map {
            AisBatchCofSyncPolicy.CofEntry(
                id: $0.id.uuidString.lowercased(),
                assetType: $0.assetType,
                assetId: $0.assetId?.uuidString.lowercased()
            )
        }
        let idByString = Dictionary(
            existingCofItems.map { ($0.id.uuidString.lowercased(), $0.id) },
            uniquingKeysWith: { first, _ in first }
        )
        let staleIdStrings = AisBatchCofSyncPolicy.staleLinkIds(
            existingCof: cofEntries,
            replacedItemIds: Set(replacedItemIds.map { $0.uuidString.lowercased() }),
            hasBaseOutfitFolder: baseOutfitFolder != nil
        )
        let staleIds = staleIdStrings.compactMap { idByString[$0] }

        let removed = await removeCofLinksLocked(
            itemIds: staleIds,
            deleteTransport: deleteTransport,
            maxConcurrency: maxDeleteConcurrency,
            deleteItem: deleteItem
        )
        if Task.isCancelled {
            return SyncOutcome(removedStaleLinkIds: removed, createdLinkIds: [])
        }

        let staleSet = Set(removed)
        let preAddCof = existingCofItems.filter { !staleSet.contains($0.id) }
        var alreadyLinkedTargets = Set<UUID>()
        for entry in preAddCof {
            alreadyLinkedTargets.insert(entry.id)
            if entry.assetType == AgentWearablesFoundationPolicy.assetLink, let assetId = entry.assetId {
                alreadyLinkedTargets.insert(assetId)
            }
        }

        // 2. Collect incoming wearable, attachment, and base-outfit AT_LINK_FOLDER link requests.
        var pendingRequests: [AisLinkRequest] = []
        for item in itemsToLink {
            let targetId = inventory.linkTargetId(item)
            guard alreadyLinkedTargets.insert(targetId).inserted else { continue }
            let resolved = inventory.resolveItem(item)
            let invType = WearableResolutionPolicy.linkInvType(item, inventory: inventory)
            let name = AgentWearablesCofSyncPolicy.linkNameTruncated(
                WearableResolutionPolicy.isBlank(resolved.name) ? item.name : resolved.name
            )
            pendingRequests.append(AisLinkRequest(
                targetId: targetId.uuidString.lowercased(),
                assetType: AgentWearablesCofSyncPolicy.assetLink,
                invType: invType,
                name: name,
                description: resolved.description
            ))
        }

        if let base = baseOutfitFolder {
            pendingRequests.append(AisLinkRequest(
                targetId: base.id.uuidString.lowercased(),
                assetType: AgentWearablesFoundationPolicy.assetLinkFolder,
                invType: AgentWearablesFoundationPolicy.invTypeFolder,
                name: AgentWearablesCofSyncPolicy.linkNameTruncated(base.name),
                description: ""
            ))
        }

        // 3. Submit links in AIS v3 batches of up to 50 links per request.
        var created: [UUID] = []
        for chunk in AisBatchCofSyncPolicy.chunks(
            pendingRequests,
            maxPerBatch: AisBatchCofSyncPolicy.maxLinksPerBatch
        ) {
            if Task.isCancelled { break }
            do {
                let returnedIds = try await createLinks(cofFolderId, chunk)
                created.append(contentsOf: returnedIds.compactMap { $0 })
            } catch {
                let isCancel = (error is CancellationError) || Task.isCancelled
                let status = (error as? AisBatchCofSyncPolicy.HttpError)?.statusCode
                switch AisBatchCofSyncPolicy.batchErrorRoute(
                    isCancellation: isCancel,
                    aisStatus: status
                ) {
                case .propagateCancellation, .failure:
                    return SyncOutcome(removedStaleLinkIds: removed, createdLinkIds: created)
                case .refreshOnly:
                    continue
                }
            }
        }

        return SyncOutcome(removedStaleLinkIds: removed, createdLinkIds: created)
    }
}

// MARK: - WearablesController

/// Single-source coordinator for worn wearables, COF synchronization,
/// outfit switching, save-outfit creation, and inventory wear actions.
@MainActor
@Observable
final class WearablesController {
    static let nullUUID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))
    static let liveWearablesUnavailableNotice =
        "Live wearable updates are not yet available in linkpoint-base. You can still inspect Currently Worn and save outfits."

    private(set) var wornBySlot: [WearableResolutionPolicy.Slot: WearableResolutionPolicy.Worn] = [:]
    private(set) var wearableSerial: Int64 = AgentWearablesCofSyncPolicy.serialResetValue
    private(set) var wearablesSyncedFromServer: Bool = false
    private(set) var lastNotice: String?
    private(set) var lastActionResult: OutfitActionResult?
    private(set) var lastFolderResult: OutfitActionPolicy.FolderWearResult?
    private(set) var outfitsLoadState: AsyncLoadState<Int> = .idle
    private(set) var isBusy: Bool = false
    /// Cycle 731: c730 PrefetchWearQueue host storage. Count
    /// is published for the shell; the queue itself is ids
    /// only and re-resolves against the live snapshot at
    /// drain time (strict iOS lifecycle).
    private(set) var queuedPrefetchCount: Int = 0
    @ObservationIgnored private var prefetchQueue =
        WearableLinkFetchPolicy.PrefetchWearQueue()
    @ObservationIgnored private var isDrainingPrefetchQueue = false

    @ObservationIgnored private weak var transport: (any WearablesTransport)?
    @ObservationIgnored let cofCoordinator = WearablesCofCoordinator()

    init(transport: (any WearablesTransport)? = nil) {
        self.transport = transport
    }

    func attachTransport(_ transport: any WearablesTransport) {
        self.transport = transport
    }

    /// Deterministic worn-item order sorted by slot code ascending
    /// (0...16), addressing gap G-420-3 in `docs/WEARABLE-RESOLUTION-IOS.md`.
    var wornSorted: [WearableResolutionPolicy.Worn] {
        wornBySlot.values.sorted { $0.slot.code < $1.slot.code }
    }

    var supportsLiveWearablePackets: Bool {
        transport?.supportsLiveWearablePackets ?? false
    }

    func clearNotice() {
        lastNotice = nil
    }

    func recordNotice(_ message: String) {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        lastNotice = trimmed.isEmpty ? nil : trimmed
    }

    private func resolvePending(
        _ pending: inout PendingOutfitAction,
        with outcome: OutfitActionResult,
        publishNoticeOnSuccess: Bool = false
    ) {
        guard pending.resolve(outcome) else { return }
        lastActionResult = outcome
        if publishNoticeOnSuccess || !outcome.isSuccess {
            if let notice = pending.consumeNotice() {
                lastNotice = notice
            }
        }
    }

    // MARK: - Queued unloaded-link prefetch (cycles 730-731)

    /// Admission at wear/attach entry: idle proceeds; busy +
    /// unloaded link queues behind the active operation
    /// (success-queued, nothing rezzes under the guard);
    /// busy + anything else fails fast with the busy notice.
    /// Duplicate taps coalesce in the queue (first wins).
    private func admitOutfitMutation(
        item: InventoryItemInfo,
        policyItem: WearableResolutionPolicy.Item,
        policyInv: WearableResolutionPolicy.Inventory,
        attachPoint: Int?
    ) -> WearableLinkFetchPolicy.OutfitMutationAdmission {
        let admission = WearableLinkFetchPolicy
            .outfitMutationAdmission(
                isBusy: isBusy, item: policyItem,
                inventory: policyInv
            )
        switch admission {
        case .proceed:
            break
        case .queuePrefetch:
            // isUnloadedLink guarantees a non-null target id.
            let entry = WearableLinkFetchPolicy.QueuedPrefetchWear(
                itemId: item.id,
                targetId: policyItem.assetId ?? item.id,
                replace: attachPoint.map { ($0 & 0x80) == 0 }
                    ?? false,
                attachPoint: attachPoint
            )
            if prefetchQueue.enqueue(entry) {
                queuedPrefetchCount = prefetchQueue.count
            }
            lastNotice = WearableLinkFetchPolicy
                .queuedPrefetchNotice(name: item.name)
        case .failFastBusy:
            lastNotice = WearableLinkFetchPolicy.outfitBusyNotice
        }
        return admission
    }

    /// Every busy operation ends here so queued prefetch
    /// wears drain once the guard clears, whichever
    /// operation held it.
    private func finishBusyOperation() {
        isBusy = false
        guard !prefetchQueue.isEmpty else { return }
        Task { [weak self] in
            await self?.drainPrefetchQueue()
        }
    }

    /// FIFO drain, refused while busy (policy gate). Each
    /// entry re-checks connected and re-resolves against
    /// the live snapshot before re-entering wear/attach —
    /// a backgrounded app must not rez on stale state, and
    /// queued wears never survive a session boundary
    /// (resets clear the queue; disconnect drops the rest).
    private func drainPrefetchQueue() async {
        guard !isDrainingPrefetchQueue else { return }
        isDrainingPrefetchQueue = true
        defer { isDrainingPrefetchQueue = false }
        while let entry = prefetchQueue.dequeueNext(
            isBusy: isBusy
        ) {
            queuedPrefetchCount = prefetchQueue.count
            guard let transport, transport.isConnected else {
                prefetchQueue.clear()
                queuedPrefetchCount = 0
                lastNotice =
                    "Queued outfit change dropped: not connected."
                return
            }
            guard let item = transport.currentInventorySnapshot
                .findItem(id: entry.itemId)
            else {
                lastNotice =
                    "Queued item is no longer in inventory."
                continue
            }
            if let attachPoint = entry.attachPoint {
                _ = await attachItem(
                    item, attachPoint: attachPoint
                )
            } else {
                _ = await wearItem(item)
            }
        }
    }

    // MARK: - Lifecycle resets (Constraint 4 / PR #69)

    func resetForLogin() {
        wearableSerial = AgentWearablesCofSyncPolicy.serialAfterReset(.login)
        wornBySlot = [:]
        wearablesSyncedFromServer = false
        lastNotice = nil
        lastActionResult = nil
        lastFolderResult = nil
        outfitsLoadState = .idle
        isBusy = false
        prefetchQueue.clear()
        queuedPrefetchCount = 0
    }

    func resetForDisconnect() {
        wearableSerial = AgentWearablesCofSyncPolicy.serialAfterReset(.disconnect)
        wornBySlot = [:]
        wearablesSyncedFromServer = false
        lastNotice = nil
        lastActionResult = nil
        lastFolderResult = nil
        outfitsLoadState = .idle
        isBusy = false
        prefetchQueue.clear()
        queuedPrefetchCount = 0
    }

    // MARK: - One-shot server sync & inbound AgentWearablesUpdate

    @discardableResult
    func requestWearablesIfNeeded() async -> Bool {
        guard let transport else { return false }
        guard AgentWearablesFoundationPolicy.shouldRequestWearables(
            connected: transport.isConnected,
            alreadySynced: wearablesSyncedFromServer
        ) else {
            return false
        }
        // Foundation contract: mark synced FIRST (even if circuit absent).
        wearablesSyncedFromServer = true
        guard transport.supportsLiveWearablePackets && transport.hasCircuit else {
            return false
        }
        return await transport.sendAgentWearablesRequest()
    }

    func handleInboundAgentWearablesUpdate(
        agentMatch: AgentWearablesFoundationPolicy.AgentMatch,
        serial: Int64,
        entries: [InboundWearableEntry],
        inventory: InventorySnapshot? = nil
    ) {
        guard AgentWearablesFoundationPolicy.acceptsInbound(agentMatch) else {
            return
        }
        wearableSerial = AgentWearablesFoundationPolicy.serialAfterInbound(
            current: wearableSerial, inbound: serial
        )

        let snap = inventory ?? transport?.currentInventorySnapshot ?? InventorySnapshot()
        let policyInv = snap.toWearablePolicyInventory()
        let previousBySlot = wornBySlot
        var nextMap: [WearableResolutionPolicy.Slot: WearableResolutionPolicy.Worn] = [:]

        for entry in entries {
            guard AgentWearablesFoundationPolicy.inboundEntryKept(
                itemIdIsNull: entry.itemId == Self.nullUUID
            ) else {
                continue
            }
            guard let slot = WearableResolutionPolicy.Slot.fromCode(entry.slotCode) else {
                continue
            }
            let invItem = policyInv.findItem(entry.itemId)
            let existing = previousBySlot[slot]
            let existingSame = existing?.itemId == entry.itemId
            let source = AgentWearablesFoundationPolicy.nameSource(
                entryNameBlank: WearableResolutionPolicy.isBlank(entry.name),
                inventoryNamePresent: invItem != nil,
                existingSameItem: existingSame
            )
            let resolvedName: String
            switch source {
            case .entry:
                resolvedName = entry.name
            case .inventory:
                resolvedName = invItem?.name ?? slot.label
            case .existingWorn:
                resolvedName = existing?.name ?? slot.label
            case .slotLabel:
                resolvedName = slot.label
            }
            nextMap[slot] = WearableResolutionPolicy.Worn(
                slot: slot,
                itemId: entry.itemId,
                assetId: entry.assetId,
                name: resolvedName
            )
        }
        wornBySlot = nextMap
    }

    // MARK: - Inspection helpers (work without live wearable packets)

    /// Returns COF attachments (effective assetType 6 or 49) not already
    /// counted as worn wearables (by item id or link target id).
    func wornAttachments(in snapshot: InventorySnapshot) -> [InventoryItemInfo] {
        guard let cofId = snapshot.currentOutfitFolderId(),
              let cofItems = snapshot.items[cofId] else {
            return []
        }
        let policyInv = snapshot.toWearablePolicyInventory()
        let worn = wornSorted
        let wornIds = Set(worn.map(\.itemId))
        var seenTargets = Set<UUID>()
        var result: [InventoryItemInfo] = []

        for entry in cofItems {
            let policyEntry = entry.toWearablePolicyItem()
            let targetId = policyInv.linkTargetId(policyEntry)
            if wornIds.contains(entry.id) || wornIds.contains(targetId) {
                continue
            }
            if case .attachment = WearableResolutionPolicy.classifyOutfitItem(
                policyEntry, inventory: policyInv, worn: worn
            ) {
                if seenTargets.insert(targetId).inserted {
                    result.append(entry)
                }
            }
        }
        return result
    }

    func currentlyWornTotal(in snapshot: InventorySnapshot) -> Int {
        AgentWearablesFoundationPolicy.currentlyWornTotal(
            wornWearables: wornSorted.count,
            uncountedAttachments: wornAttachments(in: snapshot).count
        )
    }

    func myOutfitFolders(in snapshot: InventorySnapshot) -> [InventoryFolderInfo] {
        guard let myOutfitsId = snapshot.myOutfitsFolderId() else { return [] }
        return snapshot.children(of: myOutfitsId)
    }

    /// Fetches Current Outfit (46) and My Outfits (48) folders concurrently
    /// via existing inventory verbs and refreshes the snapshot.
    func refreshOutfitsInventory() async {
        guard let transport, transport.isConnected else { return }
        let previousState = outfitsLoadState
        outfitsLoadState = .loading(label: "Loading outfits…")
        isBusy = true
        defer { finishBusyOperation() }
        var snap = await transport.refreshInventorySnapshot()
        let cofId = snap.currentOutfitFolderId()
        let myOutfitsId = snap.myOutfitsFolderId()
        do {
            switch (cofId, myOutfitsId) {
            case (let cof?, let myOutfits?) where cof != myOutfits:
                async let cofFetch: Void = transport.fetchInventoryFolder(id: cof)
                async let outfitsFetch: Void = transport.fetchInventoryFolder(id: myOutfits)
                _ = try await (cofFetch, outfitsFetch)
            case (let cof?, _):
                try await transport.fetchInventoryFolder(id: cof)
            case (nil, let myOutfits?):
                try await transport.fetchInventoryFolder(id: myOutfits)
            case (nil, nil):
                break
            }
        } catch is CancellationError {
            outfitsLoadState = previousState.kind == .loading ? .idle : previousState
            return
        } catch {
            _ = await transport.refreshInventorySnapshot()
            outfitsLoadState = .error(
                message: "Could not refresh outfits. Check your connection and try again."
            )
            return
        }
        if Task.isCancelled {
            outfitsLoadState = previousState.kind == .loading ? .idle : previousState
            return
        }
        snap = await transport.refreshInventorySnapshot()
        let folders = myOutfitFolders(in: snap)
        outfitsLoadState = folders.isEmpty ? .empty(message: nil) : .loaded(folders.count)
    }

    private func fetchOutfitAndCofFolders(
        folderId: UUID,
        cofId: UUID?,
        fetchPlan: AisBatchCofSyncPolicy.FetchPlan,
        transport: any WearablesTransport
    ) async throws {
        switch fetchPlan {
        case .none:
            break
        case .outfitOnly:
            try await transport.fetchInventoryFolder(id: folderId)
        case .cofOnly:
            if let cofId {
                try await transport.fetchInventoryFolder(id: cofId)
            }
        case .concurrent:
            if let cofId {
                async let outfitFetch: Void = transport.fetchInventoryFolder(id: folderId)
                async let cofFetch: Void = transport.fetchInventoryFolder(id: cofId)
                _ = try await (outfitFetch, cofFetch)
            } else {
                try await transport.fetchInventoryFolder(id: folderId)
            }
        }
    }

    // MARK: - Wear / Take Off / Attach / Detach

    @discardableResult
    func wearItem(_ item: InventoryItemInfo) async -> Bool {
        var pending = PendingOutfitAction()
        guard let transport, transport.isConnected else {
            resolvePending(&pending, with: .notConnected)
            return false
        }
        let snap = transport.currentInventorySnapshot
        let policyInv = snap.toWearablePolicyInventory()
        let policyItem = item.toWearablePolicyItem()
        let slot = WearableResolutionPolicy.resolveWearableSlot(
            policyItem, inventory: policyInv, worn: wornSorted
        )
        let eff = policyInv.effectiveAssetType(policyItem)
        let layer = slot?.rlvaLayerName
        let occupied = slot.map { wornBySlot[$0] != nil } ?? false
        let canAdd = transport.canAddOutfit(layer: layer)
        let canRemove = transport.canRemoveOutfit(layer: layer)

        switch admitOutfitMutation(
            item: item, policyItem: policyItem,
            policyInv: policyInv, attachPoint: nil
        ) {
        case .proceed:
            break
        case .queuePrefetch:
            resolvePending(
                &pending,
                with: .success(itemCount: 0, detail: nil)
            )
            return true
        case .failFastBusy:
            resolvePending(
                &pending,
                with: .failed(
                    reason: WearableLinkFetchPolicy
                        .outfitBusyNotice
                )
            )
            return false
        }

        let route = AgentWearablesFoundationPolicy.wearRoute(
            slot: slot?.code,
            assetType: eff,
            canAddLayer: canAdd,
            slotOccupied: occupied,
            canRemoveLayer: canRemove
        )

        switch route {
        case .attach:
            return await attachItem(item, attachPoint: 0)
        case .refusedNotWearable:
            resolvePending(
                &pending,
                with: .unsupportedItem(assetType: eff, detail: "\(item.name) cannot be worn.")
            )
            return false
        case .refusedRlva:
            let reason: String
            if let slot {
                reason = !canRemove && occupied
                    ? WearableResolutionPolicy.rlvaRemovalNotice(slot: slot)
                    : "Wearing \(slot.label) is restricted by RLVa"
            } else {
                reason = "Modifying outfit is restricted by RLVa"
            }
            resolvePending(&pending, with: .blockedByRlva(reason: reason))
            return false
        case .wear:
            guard let slot else { return false }
            guard transport.supportsLiveWearablePackets else {
                resolvePending(&pending, with: .failed(reason: Self.liveWearablesUnavailableNotice))
                return false
            }
            isBusy = true
            defer { finishBusyOperation() }

            if transport.delegatesMutationsToSession {
                let ok = await transport.sessionWearInventoryItem(itemId: item.id)
                if ok {
                    resolvePending(&pending, with: .success(itemCount: 1, detail: nil))
                } else {
                    resolvePending(&pending, with: .failed(reason: "Could not wear \(item.name)."))
                }
                return ok
            }

            let applied = WearableResolutionPolicy.appliedWorn(
                slot: slot, item: policyItem, inventory: policyInv
            )
            let previous = wornBySlot[slot]
            var replacedIds = Set<UUID>()
            if let prev = previous, prev.itemId != applied.itemId {
                replacedIds.insert(prev.itemId)
            }
            wornBySlot[slot] = applied
            await transmitCurrentWearables(transport: transport)

            if let cofId = snap.currentOutfitFolderId() {
                let cofItems = snap.items[cofId] ?? []
                _ = await cofCoordinator.syncCofAddItems(
                    cofFolderId: cofId,
                    existingCofItems: cofItems,
                    itemsToLink: [policyItem],
                    replacedItemIds: replacedIds,
                    baseOutfitFolder: nil,
                    inventory: policyInv,
                    deleteTransport: transport.cofDeleteTransport,
                    deleteItem: { [weak transport] id in
                        await transport?.deleteInventoryItem(itemId: id) ?? false
                    },
                    createLinks: { [weak transport] folderId, requests in
                        guard let transport else { return [] }
                        return try await transport.createInventoryLinks(
                            folderId: folderId,
                            requests: requests
                        )
                    }
                )
            }
            await syncAppearanceIfReady(transport: transport)
            _ = await transport.refreshInventorySnapshot()
            resolvePending(&pending, with: .success(itemCount: 1, detail: nil))
            return true
        }
    }

    @discardableResult
    func takeOffWearable(slot: WearableResolutionPolicy.Slot) async -> Bool {
        var pending = PendingOutfitAction()
        guard let transport, transport.isConnected else {
            resolvePending(&pending, with: .notConnected)
            return false
        }
        let canRemove = transport.canRemoveOutfit(layer: slot.rlvaLayerName)
        let occupied = wornBySlot[slot] != nil
        let route = AgentWearablesFoundationPolicy.takeOffRoute(
            slot: slot.code, canRemoveLayer: canRemove, slotOccupied: occupied
        )

        switch route {
        case .refusedMandatory:
            let notice = WearableResolutionPolicy.bodyPartRemovalNotice(slot: slot)
            resolvePending(&pending, with: .mandatoryBodyPart(slotCode: slot.code, slotLabel: slot.label))
            lastNotice = notice
            return false
        case .refusedRlva:
            let notice = WearableResolutionPolicy.rlvaRemovalNotice(slot: slot)
            resolvePending(&pending, with: .blockedByRlva(reason: notice))
            return false
        case .absent:
            resolvePending(&pending, with: .notWorn(detail: nil))
            return false
        case .takeOff:
            guard transport.supportsLiveWearablePackets else {
                resolvePending(&pending, with: .failed(reason: Self.liveWearablesUnavailableNotice))
                return false
            }
            if transport.delegatesMutationsToSession {
                isBusy = true
                defer { finishBusyOperation() }
                let ok = await transport.sessionTakeOffWearable(slotCode: slot.code)
                if ok {
                    resolvePending(&pending, with: .success(itemCount: 1, detail: nil))
                } else {
                    resolvePending(&pending, with: .failed(reason: "Could not take off \(slot.label)."))
                }
                return ok
            }
            guard let removed = wornBySlot.removeValue(forKey: slot) else {
                resolvePending(&pending, with: .notWorn(detail: nil))
                return false
            }
            isBusy = true
            defer { finishBusyOperation() }

            await transmitCurrentWearables(transport: transport)
            let snap = transport.currentInventorySnapshot
            if let cofId = snap.currentOutfitFolderId() {
                let cofItems = snap.items[cofId] ?? []
                _ = await cofCoordinator.takeOffStaleCleanup(
                    cofItems: cofItems,
                    removedItemId: removed.itemId,
                    deleteTransport: transport.cofDeleteTransport,
                    deleteItem: { [weak transport] id in
                        await transport?.deleteInventoryItem(itemId: id) ?? false
                    }
                )
            }
            await syncAppearanceIfReady(transport: transport)
            _ = await transport.refreshInventorySnapshot()
            resolvePending(&pending, with: .success(itemCount: 1, detail: nil))
            return true
        }
    }

    @discardableResult
    func detachAttachment(itemId: UUID, displayName: String) async -> Bool {
        var pending = PendingOutfitAction()
        guard let transport, transport.isConnected else {
            resolvePending(&pending, with: .notConnected)
            return false
        }
        guard transport.canDetach(itemId: itemId) else {
            resolvePending(
                &pending,
                with: .blockedByRlva(reason: "Detaching \(displayName) is restricted by RLVa")
            )
            return false
        }
        guard transport.supportsLiveWearablePackets else {
            resolvePending(&pending, with: .failed(reason: Self.liveWearablesUnavailableNotice))
            return false
        }
        isBusy = true
        defer { finishBusyOperation() }
        let ok: Bool
        if transport.delegatesMutationsToSession {
            ok = await transport.sessionDetachInventoryItem(itemId: itemId)
        } else {
            ok = await transport.detachObject(itemId: itemId)
            _ = await transport.refreshInventorySnapshot()
        }
        if ok {
            resolvePending(&pending, with: .success(itemCount: 1, detail: nil))
        } else {
            resolvePending(&pending, with: .failed(reason: "Could not detach \(displayName)."))
        }
        return ok
    }

    @discardableResult
    func takeOffOrDetachItem(_ item: InventoryItemInfo) async -> Bool {
        var pending = PendingOutfitAction()
        guard let transport, transport.isConnected else {
            resolvePending(&pending, with: .notConnected)
            return false
        }
        let snap = transport.currentInventorySnapshot
        let policyInv = snap.toWearablePolicyInventory()
        let policyItem = item.toWearablePolicyItem()
        let worn = wornSorted

        let route = WearableResolutionPolicy.takeOffRoute(
            policyItem, inventory: policyInv, worn: worn
        )

        switch route {
        case .refuseBodyPart(let notice):
            let slot = WearableResolutionPolicy.resolveWearableSlot(
                policyItem, inventory: policyInv, worn: worn
            )
            resolvePending(&pending, with: .mandatoryBodyPart(slotCode: slot?.code, slotLabel: slot?.label))
            lastNotice = notice
            return false

        case .wearableTryTargetOnly:
            let targetId = policyInv.linkTargetId(policyItem)
            return await takeOffWearableItem(itemId: targetId, snapshot: snap)

        case .wearableTryTargetThenItem:
            let targetId = policyInv.linkTargetId(policyItem)
            if await takeOffWearableItem(itemId: targetId, snapshot: snap) {
                return true
            }
            return await takeOffWearableItem(itemId: item.id, snapshot: snap)

        case .detachTarget:
            let targetId = policyInv.linkTargetId(policyItem)
            let directWorn = worn.first { $0.itemId == item.id }
            let cofWorn = worn.first { $0.itemId == targetId }
            let detachRoute = AgentWearablesCofSyncPolicy.detachRoute(
                wornDirect: directWorn != nil,
                wornViaCofLink: cofWorn != nil,
                canDetach: transport.canDetach(itemId: targetId)
            )

            switch detachRoute {
            case .takeOffWearable:
                if let slot = (directWorn ?? cofWorn)?.slot {
                    return await takeOffWearable(slot: slot)
                }
                return false
            case .rlvaRefused:
                resolvePending(
                    &pending,
                    with: .blockedByRlva(reason: "Detaching \(item.name) is restricted by RLVa")
                )
                return false
            case .detachTarget:
                guard transport.supportsLiveWearablePackets else {
                    resolvePending(&pending, with: .failed(reason: Self.liveWearablesUnavailableNotice))
                    return false
                }
                isBusy = true
                defer { finishBusyOperation() }
                if transport.delegatesMutationsToSession {
                    let ok = await transport.sessionDetachInventoryItem(itemId: item.id)
                    if ok {
                        resolvePending(&pending, with: .success(itemCount: 1, detail: nil))
                    } else {
                        resolvePending(&pending, with: .failed(reason: "Could not detach \(item.name)."))
                    }
                    return ok
                }
                let ok = await transport.detachObject(itemId: targetId)
                if let cofId = snap.currentOutfitFolderId() {
                    let cofItems = snap.items[cofId] ?? []
                    _ = await cofCoordinator.detachStaleCleanup(
                        cofItems: cofItems,
                        itemId: item.id,
                        targetId: targetId,
                        deleteTransport: transport.cofDeleteTransport,
                        deleteItem: { [weak transport] id in
                            await transport?.deleteInventoryItem(itemId: id) ?? false
                        }
                    )
                }
                _ = await transport.refreshInventorySnapshot()
                if ok {
                    resolvePending(&pending, with: .success(itemCount: 1, detail: nil))
                } else {
                    resolvePending(&pending, with: .failed(reason: "Could not detach \(item.name)."))
                }
                return ok
            }
        }
    }

    private func takeOffWearableItem(itemId: UUID, snapshot: InventorySnapshot) async -> Bool {
        guard let transport else { return false }
        if let wornHit = wornSorted.first(where: { $0.itemId == itemId }) {
            return await takeOffWearable(slot: wornHit.slot)
        }
        let cofItems: [InventoryItemInfo]
        if let cofId = snapshot.currentOutfitFolderId() {
            cofItems = snapshot.items[cofId] ?? []
        } else {
            cofItems = []
        }
        let cofEntry = cofItems.first { entry in
            entry.id == itemId
                || (entry.assetType == AgentWearablesFoundationPolicy.assetLink && entry.assetId == itemId)
        }
        let policyInv = snapshot.toWearablePolicyInventory()
        let cofSlot = cofEntry.flatMap {
            WearableResolutionPolicy.resolveWearableSlot(
                $0.toWearablePolicyItem(), inventory: policyInv, worn: wornSorted
            )
        }
        let canRemove = cofSlot.map { transport.canRemoveOutfit(layer: $0.rlvaLayerName) } ?? true
        let itemRoute = AgentWearablesFoundationPolicy.takeOffItemRoute(
            wornHit: false,
            cofHit: cofEntry != nil,
            cofSlot: cofSlot?.code,
            canRemoveLayer: canRemove
        )

        switch itemRoute {
        case .delegateToSlot:
            if let slot = cofSlot {
                return await takeOffWearable(slot: slot)
            }
            return false
        case .refusedMandatory:
            lastNotice = WearableResolutionPolicy.bodyPartRemovalNotice(slot: cofSlot)
            return false
        case .refusedRlva:
            if let slot = cofSlot {
                lastNotice = WearableResolutionPolicy.rlvaRemovalNotice(slot: slot)
            }
            return false
        case .notFound:
            return false
        case .cofLinkOnly:
            guard let cofEntry else { return false }
            _ = await cofCoordinator.takeOffStaleCleanup(
                cofItems: cofItems,
                removedItemId: cofEntry.assetId ?? cofEntry.id,
                deleteTransport: transport.cofDeleteTransport,
                deleteItem: { [weak transport] id in
                    await transport?.deleteInventoryItem(itemId: id) ?? false
                }
            )
            if transport.supportsLiveWearablePackets {
                await syncAppearanceIfReady(transport: transport)
            }
            _ = await transport.refreshInventorySnapshot()
            return true
        }
    }

    /// Mirror cycle 1083 (Android 707b050b AttachmentRlvaGate): moving a
    /// worn attachment enforces the RLVa detach lock only when the
    /// destination point differs from its current point, or the current
    /// point is unknown. A same-point re-attach skips the detach check so
    /// it keeps working under `@detach=n`. Points are masked to the low
    /// 7 bits (the add-mode bit is not part of the point identity);
    /// a zero/garbage point on either side is unknown, never same-point.
    /// Pure current-outfit link expansion (Android cbff4914,
/// extracted there from the group/notecard handler with no
/// behaviour change): given the COF entries as
/// (entry id, link target id) pairs -- target nil for
/// non-link entries -- widen a set of attachment item ids
/// to include both sides of any COF link it touches. The
/// host owns session state (COF lookup, inventory
/// snapshot, AT_LINK classification) and delegates the set
/// logic here. Single pass over the entries, matching
/// Android verbatim: ids added by expansion do not
/// themselves trigger further expansion, and input order
/// is preserved ahead of added ids.
enum AttachmentItemIdExpansionPolicy {
    static func expandWithCofLinks(
        itemIds: [UUID],
        cofLinks: [(entryId: UUID, linkTargetId: UUID?)]
    ) -> [UUID] {
        if itemIds.isEmpty { return [] }
        let input = Set(itemIds)
        var out: [UUID] = []
        var seen = Set<UUID>()
        for id in itemIds where seen.insert(id).inserted {
            out.append(id)
        }
        for (entryId, linkTargetId) in cofLinks {
            if input.contains(entryId) {
                if let linkTargetId, seen.insert(linkTargetId).inserted {
                    out.append(linkTargetId)
                }
            } else if let linkTargetId, input.contains(linkTargetId),
                      seen.insert(entryId).inserted {
                out.append(entryId)
            }
        }
        return out
    }
}

enum AttachmentMoveDetachPolicy {
        enum Decision: Equatable {
            case skipSamePoint
            case skipAdditiveDefault
            case enforceDetach
        }

        /// Session 1985 (Android 0f2c8812), narrowed
        /// session 1987 (Android 46fded2d): only the
        /// explicit additive form -- `add`, base point 0,
        /// and the raw `0x80` flag present -- asserts a
        /// non-displacing stack, so removal locks
        /// (`@remattach` / `@remoutfit`) must not block
        /// it, whatever the current point. The ambiguous
        /// destination 0 / `add` form (no raw flag), an
        /// explicit destination point, and a replace
        /// (`add == false`) keep the detach check. The
        /// raw destination must reach this policy
        /// unmasked or the flag is lost.
        static func decision(
            currentPointId: Int?, destinationPointId: Int,
            add: Bool = false
        ) -> Decision {
            if add, destinationPointId & 0x7F == 0,
               destinationPointId & 0x80 != 0 {
                return .skipAdditiveDefault
            }
            guard let currentPointId else { return .enforceDetach }
            let current = currentPointId & 0x7F
            let destination = destinationPointId & 0x7F
            guard current > 0, destination > 0 else { return .enforceDetach }
            return current == destination ? .skipSamePoint : .enforceDetach
        }

        /// Session 1981 (Android dc7a0d1c): the Attach-to / Move
        /// entry itself is never detach-gated — a detach-locked
        /// worn item can still open the picker, because same-point
        /// re-attach is allowed. Only outfit-mutation state gates
        /// the entry.
        static func pickerEntryEnabled(canMutateOutfit: Bool) -> Bool {
            canMutateOutfit
        }

        /// The picker gates each destination individually: the
        /// current point stays enabled under a detach lock, every
        /// other point follows `canDetach`. An unknown current
        /// point enforces detach for all destinations.
        static func destinationEnabled(
            currentPointId: Int?, destinationPointId: Int,
            canDetach: Bool, add: Bool = false
        ) -> Bool {
            decision(
                currentPointId: currentPointId,
                destinationPointId: destinationPointId, add: add
            ) != .enforceDetach || canDetach
        }
    }

    /// RLVa detach verdict for a worn item, resolved through its
    /// link target exactly as `moveAttachment` resolves it, so the
    /// attachment-point picker can gate destinations before a move
    /// is attempted. No transport / not connected reports allowed:
    /// the move itself surfaces the not-connected notice.
    func attachmentDetachAllowed(_ item: InventoryItemInfo) -> Bool {
        guard let transport, transport.isConnected else { return true }
        let policyInv = transport.currentInventorySnapshot
            .toWearablePolicyInventory()
        let targetId = policyInv.linkTargetId(item.toWearablePolicyItem())
        return transport.canDetach(itemId: targetId)
    }

    /// Move a worn attachment to a new attachment point in place, enforcing RLVa
    /// detach locks before delegating to `attachItem(_:pointId:add:)`.
    @discardableResult
    func moveAttachment(
        _ item: InventoryItemInfo, pointId: Int, add: Bool,
        currentPointId: Int? = nil
    ) async -> Bool {
        var pending = PendingOutfitAction()
        guard let transport, transport.isConnected else {
            resolvePending(&pending, with: .notConnected)
            return false
        }
        let snap = transport.currentInventorySnapshot
        let policyInv = snap.toWearablePolicyInventory()
        let policyItem = item.toWearablePolicyItem()
        let targetId = policyInv.linkTargetId(policyItem)
        guard AttachmentMoveDetachPolicy.decision(
            currentPointId: currentPointId, destinationPointId: pointId,
            add: add
        ) != .enforceDetach || transport.canDetach(itemId: targetId) else {
            resolvePending(
                &pending,
                with: .blockedByRlva(reason: "Moving \(item.name) is restricted by RLVa")
            )
            return false
        }
        return await attachItem(item, pointId: pointId, add: add)
    }

    /// Bulk-detach worn attachments in the chosen scope (`huds` or `allAttachments`),
    /// enforcing RLVa `canDetach` per item, cleaning up stale Current Outfit Folder
    /// links in a single pass, and refreshing the inventory snapshot once.
    @discardableResult
    func detachAttachments(
        _ items: [InventoryItemInfo],
        scope: OutfitActionPolicy.BulkDetachScope
    ) async -> Bool {
        guard let transport, transport.isConnected else {
            lastNotice = "Not connected to Second Life."
            return false
        }
        guard transport.supportsLiveWearablePackets else {
            lastNotice = Self.liveWearablesUnavailableNotice
            return false
        }
        guard !isBusy else {
            lastNotice = WearableLinkFetchPolicy.outfitBusyNotice
            return false
        }
        guard !items.isEmpty else {
            return false
        }

        isBusy = true
        defer { finishBusyOperation() }

        let snap = transport.currentInventorySnapshot
        let policyInv = snap.toWearablePolicyInventory()
        let cofId = snap.currentOutfitFolderId()
        let cofItems = cofId.flatMap { snap.items[$0] } ?? []

        var processedTargets = Set<UUID>()
        var detachedTargetIds = Set<UUID>()
        var removedTargetIds = Set<UUID>()
        var skippedRlvaCount = 0

        for item in items {
            if Task.isCancelled { break }
            let policyItem = item.toWearablePolicyItem()
            let targetId = policyInv.linkTargetId(policyItem)
            guard processedTargets.insert(targetId).inserted else { continue }
            guard transport.canDetach(itemId: targetId) else {
                skippedRlvaCount += 1
                continue
            }
            let detached: Bool
            if transport.delegatesMutationsToSession {
                detached = await transport.sessionDetachInventoryItem(itemId: targetId)
            } else {
                detached = await transport.detachObject(itemId: targetId)
            }
            if detached {
                detachedTargetIds.insert(targetId)
                removedTargetIds.insert(targetId)
                removedTargetIds.insert(item.id)
            }
        }

        if !transport.delegatesMutationsToSession, cofId != nil, !removedTargetIds.isEmpty {
            let staleCofLinkIds = cofItems.compactMap { entry -> UUID? in
                guard entry.assetType == WearableResolutionPolicy.assetLink else {
                    return nil
                }
                let matchesId = removedTargetIds.contains(entry.id)
                let matchesAsset = entry.assetId.map { removedTargetIds.contains($0) } ?? false
                return (matchesId || matchesAsset) ? entry.id : nil
            }
            if !staleCofLinkIds.isEmpty {
                _ = await cofCoordinator.removeCofLinks(
                    itemIds: staleCofLinkIds,
                    deleteTransport: transport.cofDeleteTransport,
                    deleteItem: { [weak transport] id in
                        await transport?.deleteInventoryItem(itemId: id) ?? false
                    }
                )
            }
        }

        _ = await transport.refreshInventorySnapshot()

        let detachedCount = detachedTargetIds.count
        let nounSingular = scope == .huds ? "HUD" : "attachment"
        let nounPlural = scope == .huds ? "HUDs" : "attachments"
        let detachedNoun = detachedCount == 1 ? nounSingular : nounPlural
        let skippedNoun = skippedRlvaCount == 1 ? nounSingular : nounPlural

        if detachedCount > 0 && skippedRlvaCount > 0 {
            lastNotice = "Detached \(detachedCount) \(detachedNoun); \(skippedRlvaCount) \(skippedNoun) stayed attached due to RLVa."
        } else if detachedCount > 0 {
            lastNotice = "Detached \(detachedCount) \(detachedNoun)."
        } else if skippedRlvaCount > 0 {
            lastNotice = "Detaching \(skippedRlvaCount) \(skippedNoun) is restricted by RLVa."
        } else {
            lastNotice = "Could not detach \(nounPlural)."
        }
        return detachedCount > 0
    }

    /// Attach an inventory item at `pointId` (`0...127`) with `add` (`point | 0x80`)
    /// or Replace (`point`). Rejects out-of-range point IDs outside `0...127`
    /// without bit truncation.
    @discardableResult
    func attachItem(_ item: InventoryItemInfo, pointId: Int, add: Bool) async -> Bool {
        var pending = PendingOutfitAction()
        guard let encoded = OutfitActionPolicy.encodeAttachmentPoint(pointId, add: add) else {
            resolvePending(
                &pending,
                with: .failed(reason: "Invalid attachment point (\(pointId)). Choose a point between 0 and 127.")
            )
            return false
        }
        return await attachItem(item, attachPoint: encoded)
    }

    @discardableResult
    func attachItem(_ item: InventoryItemInfo, attachPoint: Int = 0) async -> Bool {
        var pending = PendingOutfitAction()
        guard let transport, transport.isConnected else {
            resolvePending(&pending, with: .notConnected)
            return false
        }
        guard (0 ... 255).contains(attachPoint) else {
            resolvePending(
                &pending,
                with: .failed(reason: "Invalid attachment point (\(attachPoint)). Choose a point between 0 and 127.")
            )
            return false
        }
        let snap = transport.currentInventorySnapshot
        let policyInv = snap.toWearablePolicyInventory()
        let policyItem = item.toWearablePolicyItem()

        switch admitOutfitMutation(
            item: item, policyItem: policyItem,
            policyInv: policyInv, attachPoint: attachPoint
        ) {
        case .proceed:
            break
        case .queuePrefetch:
            resolvePending(
                &pending,
                with: .success(itemCount: 0, detail: nil)
            )
            return true
        case .failFastBusy:
            resolvePending(
                &pending,
                with: .failed(
                    reason: WearableLinkFetchPolicy
                        .outfitBusyNotice
                )
            )
            return false
        }

        let route = WearableResolutionPolicy.attachRoute(policyItem, inventory: policyInv)

        switch route {
        case .wearResolved:
            let resolved = snap.resolveLinkedItem(item)
            return await wearItem(resolved)
        case .rezTarget:
            let resolved = policyInv.resolveItem(policyItem)
            let eff = policyInv.effectiveAssetType(resolved)
            let foundationRoute = AgentWearablesFoundationPolicy.attachRoute(
                resolvedAssetType: eff,
                canAddOutfit: transport.canAddOutfit(layer: nil)
            )
            switch foundationRoute {
            case .wear:
                return await wearItem(snap.resolveLinkedItem(item))
            case .refusedRlva:
                resolvePending(
                    &pending,
                    with: .blockedByRlva(reason: "Attaching \(item.name) is restricted by RLVa")
                )
                return false
            case .attach:
                guard transport.supportsLiveWearablePackets else {
                    resolvePending(&pending, with: .failed(reason: Self.liveWearablesUnavailableNotice))
                    return false
                }
                isBusy = true
                defer { finishBusyOperation() }
                if transport.delegatesMutationsToSession {
                    let ok = await transport.sessionAttachInventoryItem(
                        itemId: item.id,
                        attachPoint: attachPoint
                    )
                    if ok {
                        resolvePending(&pending, with: .success(itemCount: 1, detail: nil))
                    } else {
                        resolvePending(&pending, with: .failed(reason: "Could not attach \(item.name)."))
                    }
                    return ok
                }
                let targetId = policyInv.linkTargetId(policyItem)
                let ok = await transport.rezSingleAttachmentFromInv(
                    itemId: targetId,
                    name: WearableResolutionPolicy.isBlank(resolved.name) ? item.name : resolved.name,
                    description: resolved.description,
                    attachPoint: attachPoint
                )
                if ok, let cofId = snap.currentOutfitFolderId() {
                    let cofItems = snap.items[cofId] ?? []
                    _ = await cofCoordinator.syncCofAddItems(
                        cofFolderId: cofId,
                        existingCofItems: cofItems,
                        itemsToLink: [policyItem],
                        replacedItemIds: [],
                        baseOutfitFolder: nil,
                        inventory: policyInv,
                        deleteTransport: transport.cofDeleteTransport,
                        deleteItem: { [weak transport] id in
                            await transport?.deleteInventoryItem(itemId: id) ?? false
                        },
                        createLinks: { [weak transport] folderId, requests in
                            guard let transport else { return [] }
                            return try await transport.createInventoryLinks(
                                folderId: folderId,
                                requests: requests
                            )
                        }
                    )
                }
                _ = await transport.refreshInventorySnapshot()
                if ok {
                    resolvePending(&pending, with: .success(itemCount: 1, detail: nil))
                } else {
                    resolvePending(&pending, with: .failed(reason: "Could not attach \(item.name)."))
                }
                return ok
            }
        }
    }

    // MARK: - Outfit switching (Replace / Add)

    @discardableResult
    func wearOutfitFolder(_ folder: InventoryFolderInfo, replace: Bool) async -> Bool {
        let mode: OutfitActionPolicy.FolderWearMode = replace ? .replace : .add
        guard let transport, transport.isConnected else {
            lastFolderResult = .notConnected
            lastNotice = OutfitActionPolicy.format(.notConnected)
            return false
        }
        let canAddGlobal = transport.canAddOutfit(layer: nil)
        let canRemoveGlobal = transport.canRemoveOutfit(layer: nil)
        let canModify = AgentWearablesFoundationPolicy.canModifyOutfit(
            canAdd: canAddGlobal, canRemove: canRemoveGlobal
        )

        guard AgentWearablesFoundationPolicy.outfitGate(
            replace: replace, canModify: canModify, canAdd: canAddGlobal
        ) else {
            let reason = replace
                ? "Replacing outfit is restricted by RLVa"
                : "Adding outfit items is restricted by RLVa"
            lastFolderResult = .blockedByRlva(reason: reason)
            lastNotice = reason
            return false
        }
        guard transport.supportsLiveWearablePackets else {
            lastFolderResult = .failed(reason: Self.liveWearablesUnavailableNotice)
            lastNotice = Self.liveWearablesUnavailableNotice
            return false
        }

        isBusy = true
        defer { finishBusyOperation() }

        var snap = transport.currentInventorySnapshot
        let initialCofId = snap.currentOutfitFolderId()
        let loadedIds = Set(snap.loaded.map { $0.uuidString.lowercased() })
        let fetchPlan = AisBatchCofSyncPolicy.fetchPlan(
            folderId: folder.id.uuidString.lowercased(),
            cofId: initialCofId?.uuidString.lowercased(),
            loaded: loadedIds
        )
        do {
            try await fetchOutfitAndCofFolders(
                folderId: folder.id,
                cofId: initialCofId,
                fetchPlan: fetchPlan,
                transport: transport
            )
            if fetchPlan != .none {
                snap = await transport.refreshInventorySnapshot()
            }
        } catch is CancellationError {
            return false
        } catch {
            let reason = "Could not load outfit \"\(folder.name)\". Check your connection and try again."
            lastFolderResult = .failed(reason: reason)
            lastNotice = reason
            return false
        }
        if Task.isCancelled {
            return false
        }

        if transport.delegatesMutationsToSession {
            let count = await transport.sessionWearOutfitFolder(folderId: folder.id, replace: replace)
            if count > 0 {
                lastFolderResult = .applied(itemCount: count, folderName: folder.name, mode: mode)
                return true
            }
            let folderItems = snap.items[folder.id] ?? []
            if folderItems.isEmpty {
                lastFolderResult = .empty(folderName: folder.name)
                lastNotice = "Outfit \"\(folder.name)\" has no wearable items or attachments."
            } else {
                lastFolderResult = .failed(reason: "Could not apply outfit \"\(folder.name)\".")
                lastNotice = "Could not apply outfit \"\(folder.name)\"."
            }
            return false
        }

        let folderItems = snap.items[folder.id] ?? []
        let policyInv = snap.toWearablePolicyInventory()
        let currentWorn = wornSorted

        var incomingWearables: [(WearableResolutionPolicy.Slot, WearableResolutionPolicy.Item)] = []
        var incomingAttachments: [WearableResolutionPolicy.Item] = []
        var incomingTargetIds = Set<UUID>()

        for item in folderItems {
            let policyItem = item.toWearablePolicyItem()
            switch WearableResolutionPolicy.classifyOutfitItem(
                policyItem, inventory: policyInv, worn: currentWorn
            ) {
            case .wearable(let slot):
                incomingWearables.append((slot, policyItem))
                incomingTargetIds.insert(policyInv.linkTargetId(policyItem))
            case .attachment:
                incomingAttachments.append(policyItem)
                incomingTargetIds.insert(policyInv.linkTargetId(policyItem))
            case .ignored:
                continue
            }
        }

        var removedIds = Set<UUID>()
        var sweptLinkIds = Set<UUID>()
        if replace {
            if let cofId = snap.currentOutfitFolderId() {
                let cofItems = snap.items[cofId] ?? []
                let sweep = await cofCoordinator.outfitReplaceSweep(
                    cofItems: cofItems,
                    inventory: policyInv,
                    worn: currentWorn,
                    incomingTargetIds: incomingTargetIds,
                    deleteTransport: transport.cofDeleteTransport,
                    detachItem: { [weak transport] id in
                        await transport?.detachObject(itemId: id) ?? false
                    },
                    deleteItem: { [weak transport] id in
                        await transport?.deleteInventoryItem(itemId: id) ?? false
                    }
                )
                sweptLinkIds = Set(sweep.removedLinkIds)
            }
            if Task.isCancelled {
                return false
            }
            for entry in currentWorn {
                if entry.isMandatoryBodyPart { continue }
                if incomingTargetIds.contains(entry.itemId) { continue }
                if transport.canRemoveOutfit(layer: entry.slot.rlvaLayerName) {
                    wornBySlot.removeValue(forKey: entry.slot)
                    removedIds.insert(entry.itemId)
                }
            }
        }

        var appliedItems: [WearableResolutionPolicy.Item] = []
        for (slot, policyItem) in incomingWearables {
            let layer = slot.rlvaLayerName
            let existing = wornBySlot[slot]
            guard transport.canAddOutfit(layer: layer)
                && (existing == nil || transport.canRemoveOutfit(layer: layer)) else {
                continue
            }
            let applied = WearableResolutionPolicy.appliedWorn(
                slot: slot, item: policyItem, inventory: policyInv
            )
            if let prev = existing, prev.itemId != applied.itemId {
                removedIds.insert(prev.itemId)
            } else if let prev = existing, prev.itemId == applied.itemId {
                removedIds.remove(applied.itemId)
            }
            wornBySlot[slot] = applied
            appliedItems.append(policyItem)
        }

        if AgentWearablesFoundationPolicy.outfitTransmits(
            applied: appliedItems.count, removed: removedIds.count
        ) {
            await transmitCurrentWearables(transport: transport)
        }

        for attachment in incomingAttachments {
            let resolved = policyInv.resolveItem(attachment)
            let targetId = policyInv.linkTargetId(attachment)
            _ = await transport.rezSingleAttachmentFromInv(
                itemId: targetId,
                name: WearableResolutionPolicy.isBlank(resolved.name) ? attachment.name : resolved.name,
                description: resolved.description,
                attachPoint: WearableResolutionPolicy.outfitAttachPoint
            )
        }

        let itemsToLink = appliedItems + incomingAttachments
        if let cofId = snap.currentOutfitFolderId(), !itemsToLink.isEmpty || replace {
            let cofItems = (snap.items[cofId] ?? []).filter { !sweptLinkIds.contains($0.id) }
            _ = await cofCoordinator.syncCofAddItems(
                cofFolderId: cofId,
                existingCofItems: cofItems,
                itemsToLink: itemsToLink,
                replacedItemIds: removedIds,
                baseOutfitFolder: replace ? (id: folder.id, name: folder.name) : nil,
                inventory: policyInv,
                deleteTransport: transport.cofDeleteTransport,
                deleteItem: { [weak transport] id in
                    await transport?.deleteInventoryItem(itemId: id) ?? false
                },
                createLinks: { [weak transport] folderId, requests in
                    guard let transport else { return [] }
                    return try await transport.createInventoryLinks(
                        folderId: folderId,
                        requests: requests
                    )
                }
            )
        }

        if AgentWearablesFoundationPolicy.outfitTransmits(
            applied: appliedItems.count, removed: removedIds.count
        ) {
            await syncAppearanceIfReady(transport: transport)
        }
        _ = await transport.refreshInventorySnapshot()
        lastFolderResult = .applied(
            itemCount: appliedItems.count + incomingAttachments.count,
            folderName: folder.name,
            mode: mode
        )
        return true
    }

    // MARK: - Take Off Outfit Folder

    /// Removes all matching removable wearables and attachments belonging to
    /// `folder` from the avatar while preserving mandatory body parts (Shape,
    /// Skin, Hair, Eyes) and respecting RLVa `canRemoveOutfit` / `canDetach`
    /// locks and `supportsLiveWearablePackets`.
    @discardableResult
    func takeOffOutfitFolder(_ folder: InventoryFolderInfo) async -> Bool {
        guard let transport, transport.isConnected else {
            lastFolderResult = .notConnected
            lastNotice = OutfitActionPolicy.format(.notConnected)
            return false
        }
        guard transport.supportsLiveWearablePackets else {
            lastFolderResult = .failed(reason: Self.liveWearablesUnavailableNotice)
            lastNotice = Self.liveWearablesUnavailableNotice
            return false
        }

        isBusy = true
        defer { finishBusyOperation() }

        var snap = transport.currentInventorySnapshot
        let initialCofId = snap.currentOutfitFolderId()
        let loadedIds = Set(snap.loaded.map { $0.uuidString.lowercased() })
        let fetchPlan = AisBatchCofSyncPolicy.fetchPlan(
            folderId: folder.id.uuidString.lowercased(),
            cofId: initialCofId?.uuidString.lowercased(),
            loaded: loadedIds
        )
        do {
            try await fetchOutfitAndCofFolders(
                folderId: folder.id,
                cofId: initialCofId,
                fetchPlan: fetchPlan,
                transport: transport
            )
            if fetchPlan != .none {
                snap = await transport.refreshInventorySnapshot()
            }
        } catch is CancellationError {
            return false
        } catch {
            let reason = "Could not load outfit \"\(folder.name)\". Check your connection and try again."
            lastFolderResult = .failed(reason: reason)
            lastNotice = reason
            return false
        }
        if Task.isCancelled {
            return false
        }

        let folderItems = snap.items[folder.id] ?? []
        let policyInv = snap.toWearablePolicyInventory()
        let currentWorn = wornSorted
        let cofId = snap.currentOutfitFolderId()
        let cofItems = cofId.flatMap { snap.items[$0] } ?? []

        var removedWearableIds = Set<UUID>()
        var detachedTargetIds = Set<UUID>()
        var removedTargetIds = Set<UUID>()
        var processedWearableSlots = Set<WearableResolutionPolicy.Slot>()
        var processedAttachmentTargets = Set<UUID>()
        var skippedMandatoryCount = 0
        var skippedRlvaCount = 0

        for item in folderItems {
            if Task.isCancelled { break }
            if item.assetType == WearableResolutionPolicy.assetLinkFolder { continue }
            let policyItem = item.toWearablePolicyItem()
            let targetId = policyInv.linkTargetId(policyItem)

            switch WearableResolutionPolicy.classifyOutfitItem(
                policyItem, inventory: policyInv, worn: currentWorn
            ) {
            case .wearable(let slot):
                guard let worn = wornBySlot[slot],
                      worn.itemId == targetId || worn.itemId == item.id else {
                    continue
                }
                guard processedWearableSlots.insert(slot).inserted else { continue }
                if slot.isBodyPart
                    || WearableResolutionPolicy.isBodyPartItem(
                        policyItem, inventory: policyInv, worn: currentWorn
                    ) {
                    skippedMandatoryCount += 1
                    continue
                }
                guard transport.canRemoveOutfit(layer: slot.rlvaLayerName) else {
                    skippedRlvaCount += 1
                    continue
                }
                if transport.delegatesMutationsToSession {
                    if await transport.sessionTakeOffWearable(slotCode: slot.code) {
                        removedWearableIds.insert(worn.itemId)
                        removedTargetIds.insert(worn.itemId)
                        removedTargetIds.insert(targetId)
                    }
                } else {
                    wornBySlot.removeValue(forKey: slot)
                    removedWearableIds.insert(worn.itemId)
                    removedTargetIds.insert(worn.itemId)
                    removedTargetIds.insert(targetId)
                }

            case .attachment:
                guard processedAttachmentTargets.insert(targetId).inserted else { continue }
                let isAttachedInCof = cofItems.contains { entry in
                    entry.id == targetId || entry.id == item.id
                        || (entry.assetType == WearableResolutionPolicy.assetLink
                            && (entry.assetId == targetId || entry.assetId == item.id))
                }
                guard isAttachedInCof else { continue }
                guard transport.canDetach(itemId: targetId) else {
                    skippedRlvaCount += 1
                    continue
                }
                if transport.delegatesMutationsToSession {
                    if await transport.sessionDetachInventoryItem(itemId: targetId) {
                        detachedTargetIds.insert(targetId)
                        removedTargetIds.insert(targetId)
                        removedTargetIds.insert(item.id)
                    }
                } else {
                    if await transport.detachObject(itemId: targetId) {
                        detachedTargetIds.insert(targetId)
                        removedTargetIds.insert(targetId)
                        removedTargetIds.insert(item.id)
                    }
                }

            case .ignored:
                continue
            }
        }

        if !transport.delegatesMutationsToSession {
            if !removedWearableIds.isEmpty {
                await transmitCurrentWearables(transport: transport)
            }
            if cofId != nil, !removedTargetIds.isEmpty {
                let staleCofLinkIds = cofItems.compactMap { entry -> UUID? in
                    guard entry.assetType == WearableResolutionPolicy.assetLink else {
                        return nil
                    }
                    let matchesId = removedTargetIds.contains(entry.id)
                    let matchesAsset = entry.assetId.map { removedTargetIds.contains($0) } ?? false
                    return (matchesId || matchesAsset) ? entry.id : nil
                }
                if !staleCofLinkIds.isEmpty {
                    _ = await cofCoordinator.removeCofLinks(
                        itemIds: staleCofLinkIds,
                        deleteTransport: transport.cofDeleteTransport,
                        deleteItem: { [weak transport] id in
                            await transport?.deleteInventoryItem(itemId: id) ?? false
                        }
                    )
                }
            }
            if !removedWearableIds.isEmpty {
                await syncAppearanceIfReady(transport: transport)
            }
        }

        _ = await transport.refreshInventorySnapshot()
        let totalRemoved = removedWearableIds.count + detachedTargetIds.count
        if totalRemoved > 0 {
            lastNotice = "Took off \(totalRemoved) item\(totalRemoved == 1 ? "" : "s") from \"\(folder.name)\"."
        } else if skippedRlvaCount > 0 {
            lastNotice = "Taking off items from \"\(folder.name)\" is restricted by RLVa."
        } else if skippedMandatoryCount > 0 {
            lastNotice = "Required body parts in \"\(folder.name)\" cannot be removed without a replacement."
        } else {
            lastNotice = "No removable items from \"\(folder.name)\" are currently worn."
        }
        return totalRemoved > 0
    }

    // MARK: - Save & Edit Outfits (works even when live packets unavailable)

    private func buildCurrentOutfitLinkRequests(
        snapshot: InventorySnapshot
    ) -> (requests: [AisLinkRequest], sentCount: Int, supplementedCount: Int) {
        let policyInv = snapshot.toWearablePolicyInventory()
        let cofItems: [WearableResolutionPolicy.Item]
        if let cofId = snapshot.currentOutfitFolderId() {
            cofItems = (snapshot.items[cofId] ?? []).map { $0.toWearablePolicyItem() }
        } else {
            cofItems = []
        }
        let worn = wornSorted

        // 1. Primary COF + worn plan from WearableResolutionPolicy.
        let cofOnlyLinks = WearableResolutionPolicy.savedOutfitLinks(
            cofItems: cofItems, worn: [], inventory: policyInv
        )
        var seenTargets = Set<UUID>()
        var sentCount = 0
        var linkRequests: [AisLinkRequest] = []

        for link in cofOnlyLinks {
            guard seenTargets.insert(link.targetId).inserted else { continue }
            linkRequests.append(AisLinkRequest(
                targetId: link.targetId.uuidString.lowercased(),
                assetType: AgentWearablesCofSyncPolicy.assetLink,
                invType: link.invType,
                name: AgentWearablesCofSyncPolicy.linkNameTruncated(link.name),
                description: link.description
            ))
            sentCount += 1
        }

        // 2. Supplement unlinked worn entries via AgentWearablesCofSyncPolicy.supplementLink.
        var supplementedCount = 0
        for entry in worn {
            let alreadyLinked = seenTargets.contains(entry.itemId)
            let decision = AgentWearablesCofSyncPolicy.supplementLink(
                itemIdIsNull: entry.itemId == Self.nullUUID,
                alreadyLinked: alreadyLinked,
                wornName: entry.name.trimmingCharacters(in: .whitespacesAndNewlines),
                slotLabel: entry.slot.label
            )
            guard decision.link else { continue }
            seenTargets.insert(entry.itemId)
            let resolved = policyInv.findItem(entry.itemId)
            let label = !WearableResolutionPolicy.isBlank(entry.name)
                ? entry.name : (resolved?.name ?? decision.name)
            linkRequests.append(AisLinkRequest(
                targetId: entry.itemId.uuidString.lowercased(),
                assetType: AgentWearablesCofSyncPolicy.assetLink,
                invType: AgentWearablesCofSyncPolicy.invTypeWearable,
                name: AgentWearablesCofSyncPolicy.linkNameTruncated(label),
                description: resolved?.description ?? ""
            ))
            supplementedCount += 1
            if decision.countsTowardSent {
                sentCount += 1
            }
        }

        return (linkRequests, sentCount, supplementedCount)
    }

    /// Creates a new folder under My Outfits (type 48) and writes
    /// deduplicated inventory links using
    /// `WearableResolutionPolicy.savedOutfitLinks` and
    /// `AgentWearablesCofSyncPolicy.supplementLink`.
    @discardableResult
    func saveCurrentOutfit(named rawName: String) async -> SaveOutfitResult {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            let msg = "Enter an outfit name before saving."
            lastNotice = msg
            return SaveOutfitResult(
                succeeded: false, folderId: nil, sentLinkCount: 0,
                supplementedLinkCount: 0, message: msg
            )
        }
        guard let transport, transport.isConnected else {
            let msg = "Connect to a grid before saving an outfit."
            lastNotice = msg
            return SaveOutfitResult(
                succeeded: false, folderId: nil, sentLinkCount: 0,
                supplementedLinkCount: 0, message: msg
            )
        }

        let snap = transport.currentInventorySnapshot
        guard let myOutfitsId = snap.myOutfitsFolderId() else {
            let msg = "My Outfits folder is not available yet."
            lastNotice = msg
            return SaveOutfitResult(
                succeeded: false, folderId: nil, sentLinkCount: 0,
                supplementedLinkCount: 0, message: msg
            )
        }

        isBusy = true
        defer { finishBusyOperation() }

        do {
            let newFolderId = try await transport.createInventoryFolder(
                parentId: myOutfitsId, name: trimmed
            )
            let plan = buildCurrentOutfitLinkRequests(snapshot: snap)

            // 3. Submit all deduplicated links in AIS v3 batches of up to 50.
            for chunk in AisBatchCofSyncPolicy.chunks(
                plan.requests,
                maxPerBatch: AisBatchCofSyncPolicy.maxLinksPerBatch
            ) {
                try Task.checkCancellation()
                _ = try await transport.createInventoryLinks(
                    folderId: newFolderId,
                    requests: chunk
                )
            }

            _ = await transport.refreshInventorySnapshot()
            let totalWritten = plan.sentCount + plan.supplementedCount
            let msg = "Saved outfit \"\(trimmed)\" (\(totalWritten) item\(totalWritten == 1 ? "" : "s"))."
            lastNotice = msg
            return SaveOutfitResult(
                succeeded: true,
                folderId: newFolderId,
                sentLinkCount: plan.sentCount,
                supplementedLinkCount: plan.supplementedCount,
                message: msg
            )
        } catch {
            let msg = "Could not save outfit: \(error.localizedDescription)"
            lastNotice = msg
            return SaveOutfitResult(
                succeeded: false, folderId: nil, sentLinkCount: 0,
                supplementedLinkCount: 0, message: msg
            )
        }
    }

    /// Overwrites an existing saved outfit folder in place to match the
    /// currently worn look (COF + worn wearables). Always creates missing links
    /// before deleting stale `AT_LINK` entries so a mid-flight network error
    /// never leaves an empty outfit folder, and never deletes non-link original
    /// items.
    @discardableResult
    func overwriteOutfitFolder(_ folder: InventoryFolderInfo) async -> SaveOutfitResult {
        guard let transport, transport.isConnected else {
            let msg = "Connect to a grid before saving an outfit."
            lastNotice = msg
            return SaveOutfitResult(
                succeeded: false, folderId: nil, sentLinkCount: 0,
                supplementedLinkCount: 0, message: msg
            )
        }

        isBusy = true
        defer { finishBusyOperation() }

        var snap = transport.currentInventorySnapshot
        let initialCofId = snap.currentOutfitFolderId()
        let loadedIds = Set(snap.loaded.map { $0.uuidString.lowercased() })
        let fetchPlan = AisBatchCofSyncPolicy.fetchPlan(
            folderId: folder.id.uuidString.lowercased(),
            cofId: initialCofId?.uuidString.lowercased(),
            loaded: loadedIds
        )
        do {
            try await fetchOutfitAndCofFolders(
                folderId: folder.id,
                cofId: initialCofId,
                fetchPlan: fetchPlan,
                transport: transport
            )
            if fetchPlan != .none {
                snap = await transport.refreshInventorySnapshot()
            }
        } catch is CancellationError {
            return SaveOutfitResult(
                succeeded: false, folderId: folder.id, sentLinkCount: 0,
                supplementedLinkCount: 0, message: ""
            )
        } catch {
            let msg = "Could not load outfit \"\(folder.name)\". Check your connection and try again."
            lastNotice = msg
            return SaveOutfitResult(
                succeeded: false, folderId: folder.id, sentLinkCount: 0,
                supplementedLinkCount: 0, message: msg
            )
        }

        let plan = buildCurrentOutfitLinkRequests(snapshot: snap)
        let desiredTargetIds = Set(plan.requests.compactMap { UUID(uuidString: $0.targetId) })

        let existingItems = snap.items[folder.id] ?? []
        var keptTargets = Set<UUID>()
        var staleLinkIds: [UUID] = []

        for existing in existingItems {
            if existing.assetType == WearableResolutionPolicy.assetLinkFolder { continue }
            let targetId = snap.linkTargetId(existing)
            if desiredTargetIds.contains(targetId) {
                if keptTargets.insert(targetId).inserted {
                    continue
                }
                if existing.assetType == WearableResolutionPolicy.assetLink {
                    staleLinkIds.append(existing.id)
                }
            } else if existing.assetType == WearableResolutionPolicy.assetLink {
                staleLinkIds.append(existing.id)
            }
        }

        let missingRequests = plan.requests.filter { req in
            guard let targetUUID = UUID(uuidString: req.targetId) else { return false }
            return !keptTargets.contains(targetUUID)
        }

        do {
            // 1. Add missing links first so mid-flight failure never empties the outfit.
            for chunk in AisBatchCofSyncPolicy.chunks(
                missingRequests,
                maxPerBatch: AisBatchCofSyncPolicy.maxLinksPerBatch
            ) {
                try Task.checkCancellation()
                _ = try await transport.createInventoryLinks(
                    folderId: folder.id,
                    requests: chunk
                )
            }

            // 2. Delete stale AT_LINK entries only after all new links succeeded.
            for staleId in staleLinkIds {
                try Task.checkCancellation()
                _ = await transport.deleteInventoryItem(itemId: staleId)
            }

            _ = await transport.refreshInventorySnapshot()
            let totalWritten = plan.sentCount + plan.supplementedCount
            let msg = "Updated outfit \"\(folder.name)\" (\(totalWritten) item\(totalWritten == 1 ? "" : "s"))."
            lastNotice = msg
            return SaveOutfitResult(
                succeeded: true,
                folderId: folder.id,
                sentLinkCount: plan.sentCount,
                supplementedLinkCount: plan.supplementedCount,
                message: msg
            )
        } catch {
            let msg = "Could not update outfit \"\(folder.name)\": \(error.localizedDescription)"
            lastNotice = msg
            return SaveOutfitResult(
                succeeded: false, folderId: folder.id, sentLinkCount: 0,
                supplementedLinkCount: 0, message: msg
            )
        }
    }

    /// Removes a single `AT_LINK` entry from `folder` without touching the
    /// target original inventory item.
    @discardableResult
    func removeItemFromOutfitFolder(
        _ item: InventoryItemInfo,
        folder: InventoryFolderInfo
    ) async -> Bool {
        guard let transport, transport.isConnected else {
            lastNotice = OutfitActionPolicy.format(.notConnected)
            return false
        }
        guard item.parentId == folder.id else {
            lastNotice = "\"\(item.name)\" does not belong to \"\(folder.name)\"."
            return false
        }
        guard item.assetType == WearableResolutionPolicy.assetLink else {
            lastNotice = "Only outfit links can be removed from a saved outfit."
            return false
        }

        let snap = transport.currentInventorySnapshot
        if snap.loaded.contains(folder.id),
           !(snap.items[folder.id] ?? []).contains(where: { $0.id == item.id }) {
            lastNotice = "\"\(item.name)\" is no longer in \"\(folder.name)\"."
            return false
        }

        isBusy = true
        defer { finishBusyOperation() }

        let ok = await transport.deleteInventoryItem(itemId: item.id)
        _ = await transport.refreshInventorySnapshot()
        if ok {
            lastNotice = "Removed \"\(item.name)\" from \"\(folder.name)\"."
        } else {
            lastNotice = "Could not remove \"\(item.name)\" from \"\(folder.name)\"."
        }
        return ok
    }

    /// Adds an `AT_LINK` entry for an eligible wearable or attachable `item`
    /// into `folder`, rejecting duplicate targets already linked in `folder`.
    @discardableResult
    func addItemToOutfitFolder(
        _ item: InventoryItemInfo,
        folder: InventoryFolderInfo
    ) async -> Bool {
        guard let transport, transport.isConnected else {
            lastNotice = OutfitActionPolicy.format(.notConnected)
            return false
        }

        var snap = transport.currentInventorySnapshot
        guard OutfitActionPolicy.isWearableOrAttachable(snapshot: snap, item: item) else {
            lastNotice = "\"\(item.name)\" cannot be added to an outfit."
            return false
        }

        isBusy = true
        defer { finishBusyOperation() }

        if !snap.loaded.contains(folder.id) {
            do {
                try await transport.fetchInventoryFolder(id: folder.id)
                snap = await transport.refreshInventorySnapshot()
            } catch is CancellationError {
                return false
            } catch {
                lastNotice = "Could not load outfit \"\(folder.name)\". Check your connection and try again."
                return false
            }
        }

        let targetId = snap.linkTargetId(item)
        let resolved = snap.resolveLinkedItem(item)
        let displayName = WearableResolutionPolicy.isBlank(resolved.name) ? item.name : resolved.name

        let existingTargets = OutfitActionPolicy.linkedTargetIds(in: snap, folderId: folder.id)
        if existingTargets.contains(targetId) {
            lastNotice = "\"\(displayName)\" is already in \"\(folder.name)\"."
            return false
        }

        let policyInv = snap.toWearablePolicyInventory()
        let invType = WearableResolutionPolicy.linkInvType(
            item.toWearablePolicyItem(),
            inventory: policyInv
        )
        _ = await transport.createInventoryLink(
            folderId: folder.id,
            targetId: targetId,
            assetType: AgentWearablesCofSyncPolicy.assetLink,
            invType: invType,
            name: AgentWearablesCofSyncPolicy.linkNameTruncated(displayName),
            description: resolved.description
        )
        _ = await transport.refreshInventorySnapshot()
        lastNotice = "Added \"\(displayName)\" to \"\(folder.name)\"."
        return true
    }

    // MARK: - SSA Wearable Save-As COF link

    /// Replaces the currently worn Shape entry (`slot == .shape`) and
    /// links the newly created bodypart wearable into the Current Outfit Folder.
    func linkAndWearSavedShape(
        itemId: UUID,
        assetId: UUID,
        name: String,
        description: String
    ) async {
        await linkAndWearSavedWearable(
            slot: .shape,
            itemId: itemId,
            assetId: assetId,
            name: name,
            description: description
        )
    }

    /// Replaces the currently worn entry for `slot` (0–16) and links the newly
    /// created bodypart (`AT_BODYPART = 13`) or clothing (`AT_CLOTHING = 5`)
    /// wearable into the Current Outfit Folder via AIS3 (`InventoryAPIv3`) so
    /// `UpdateAvatarAppearance` bakes the new wearable cleanly.
    func linkAndWearSavedWearable(
        slot: WearableResolutionPolicy.Slot,
        itemId: UUID,
        assetId: UUID,
        name: String,
        description: String
    ) async {
        let previous = wornBySlot[slot]
        var replacedIds = Set<UUID>()
        if let prev = previous, prev.itemId != itemId {
            replacedIds.insert(prev.itemId)
        }

        wornBySlot[slot] = WearableResolutionPolicy.Worn(
            slot: slot,
            itemId: itemId,
            assetId: assetId,
            name: name
        )

        guard let transport, transport.isConnected else { return }

        if transport.supportsLiveWearablePackets && transport.hasCircuit {
            await transmitCurrentWearables(transport: transport)
        }

        let snap = transport.currentInventorySnapshot
        if let cofId = snap.currentOutfitFolderId() {
            let cofItems = snap.items[cofId] ?? []
            let policyInv = snap.toWearablePolicyInventory()
            let newItem = WearableResolutionPolicy.Item(
                id: itemId,
                name: name,
                assetType: SsaShapeSaveBakePolicy.newAssetTypeCode(forSlotCode: slot.code),
                invType: SsaShapeSaveBakePolicy.newInventoryTypeCode,
                description: description,
                assetId: assetId,
                flags: slot.code
            )
            _ = await cofCoordinator.syncCofAddItems(
                cofFolderId: cofId,
                existingCofItems: cofItems,
                itemsToLink: [newItem],
                replacedItemIds: replacedIds,
                baseOutfitFolder: nil,
                inventory: policyInv,
                deleteTransport: transport.cofDeleteTransport,
                deleteItem: { [weak transport] id in
                    await transport?.deleteInventoryItem(itemId: id) ?? false
                },
                createLinks: { [weak transport] folderId, requests in
                    guard let transport else { return [] }
                    return try await transport.createInventoryLinks(
                        folderId: folderId,
                        requests: requests
                    )
                }
            )
        }
        _ = await transport.refreshInventorySnapshot()
    }

    // MARK: - Private transmit & appearance helpers

    private func transmitCurrentWearables(transport: any WearablesTransport) async {
        guard transport.supportsLiveWearablePackets, transport.hasCircuit else {
            return
        }
        let sorted = wornSorted
        let serialToSend = wearableSerial
        wearableSerial = AgentWearablesFoundationPolicy.serialAfterTransmit(
            current: wearableSerial, circuitPresent: true
        )
        // PR #148 (cycle 488): AgentWearablesUpdate is
        // simulator-only (Trusted); the client transmits
        // AgentIsNowWearing only. Serial still advances.
        _ = serialToSend
        _ = await transport.sendAgentIsNowWearing(wearables: sorted)
    }

    private func syncAppearanceIfReady(transport: any WearablesTransport) async {
        let decision = AgentWearablesFoundationPolicy.appearanceSend(
            connected: transport.isConnected,
            circuitPresent: transport.hasCircuit && transport.supportsLiveWearablePackets,
            existingParamsNonEmpty: false
        )
        guard decision.sends else { return }
        _ = await transport.sendAgentSetAppearance()
    }
}
