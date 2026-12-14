// Mirror cycle 566 — iOS translation of Android PR #537
// (merge b66738fd) "Unify wearable save flows onto
// acknowledged UDP persistence pipeline", at contract/policy
// level in iOS parameters: touch-first single-window SwiftUI
// scene, safe areas, strict scene lifecycle/background limits,
// iOS sandbox cache — no Android/macOS shell code copied.
//
// Contract mirrored: every wearable save flow
// (saveAndSyncShape, saveWornShape, saveWornShapeAs,
// saveWearableInPlace, saveWearableAsCopy, public
// uploadWearableAsset) rides ONE acknowledged UDP pipeline:
// CreateInventoryItem (copies only) -> AssetUploadRequest
// (+ outbound Xfer) -> UpdateInventoryItem ->
// UpdateCreateInventoryItem / BulkUpdateInventory
// confirmation, with a bounded folder-refresh fallback.
// Wearable copies are never routed to NewFileAgentInventory
// (unchanged for non-wearables); no synthetic item UUID is
// ever fabricated — timeout / NULL_UUID replies fail with a
// retryable error. Copy saves reset permissions to owner
// full-perm defaults and clear sale info. COF link sync is
// checked before wearing/baking: failure throws without
// mutating worn state or triggering appearance updates.
// Existing-asset fetch is disk-cache backed; an existing
// asset that cannot be fetched/parsed aborts instead of
// fabricating a blank wearable.
//
// Origin defects NOT copied (docs/MIRROR-CYCLE-566.md): the
// pending-update registry silently evicts the oldest entry
// past 64 (its waiter then hangs to timeout); delivery
// matching takes the first pending entry matching callback
// OR transaction, so a packet whose callback and transaction
// name different waiters resolves the wrong one; the
// folder-refresh fallback accepts the first new item of the
// right asset type, ambiguous when two saves race; timeout /
// poll knobs are unvalidated mutable vars; blank names pass
// after trim; next-owner mask is truncated without noting.
//
// UNVERIFIED-ON-APPLE (no Xcode on this VM); Appetize owed
// (G-566-2). Live wiring is G-566-1.

import Foundation

// MARK: - Flows and pipeline

enum WearableSaveFlow: String, CaseIterable, Equatable {
    case saveAndSyncShape
    case saveWornShape
    case saveWornShapeAs
    case saveWearableInPlace
    case saveWearableAsCopy
    case uploadWearableAsset

    enum Kind: Equatable { case inPlace, copy, uploadOnly }

    var kind: Kind {
        switch self {
        case .saveWearableAsCopy, .saveWornShapeAs: return .copy
        case .uploadWearableAsset: return .uploadOnly
        case .saveAndSyncShape, .saveWornShape,
             .saveWearableInPlace: return .inPlace
        }
    }

    /// saveAndSyncShape(saveAsNew:) is the one flow whose kind
    /// is chosen by the caller.
    func kind(saveAsNew: Bool) -> Kind {
        if self == .saveAndSyncShape && saveAsNew { return .copy }
        return kind
    }

    /// Checked COF link sync runs before wearing/baking for
    /// every flow that changes what is worn; a bare asset
    /// upload changes no worn state.
    var requiresCofSync: Bool { kind != .uploadOnly }
}

enum WearablePersistenceStep: String, CaseIterable, Equatable {
    case createInventoryItem
    case assetUploadRequest
    case outboundXfer
    case updateInventoryItem
    case awaitConfirmation
    case folderRefreshFallback
    case cofLinkSync
    case wearAndBake
}

enum WearableUdpPersistencePolicy {
    /// Ordered steps for a flow kind. Copies create first;
    /// in-place saves reuse the existing item; upload-only
    /// stops at confirmation (no COF, no wear/bake).
    static func steps(for kind: WearableSaveFlow.Kind)
        -> [WearablePersistenceStep] {
        var steps: [WearablePersistenceStep] = []
        if kind == .copy { steps.append(.createInventoryItem) }
        steps += [.assetUploadRequest, .outboundXfer,
                  .updateInventoryItem, .awaitConfirmation,
                  .folderRefreshFallback]
        if kind != .uploadOnly {
            steps += [.cofLinkSync, .wearAndBake]
        }
        return steps
    }

    /// Wearables never use the HTTP inventory-create cap;
    /// non-wearable assets keep their existing route.
    static func usesNewFileAgentInventory(isWearable: Bool) -> Bool {
        !isWearable
    }

    // MARK: Create parameters

    static let bodyPartAssetType = 13
    static let clothingAssetType = 5
    static let wearableInvType = 18
    static let maxNameLength = 63
    static let maxDescriptionLength = 127

    struct CreateParameters: Equatable {
        let assetType: Int
        let invType: Int
        let wearableTypeCode: Int
        let name: String
        let description: String
    }

    /// Exact wire parameters for CreateInventoryItem. Blank
    /// names are rejected (origin trims and sends ""), and a
    /// negative wearable type code never reaches the wire.
    static func createParameters(
        isBodyPart: Bool, wearableTypeCode: Int,
        name: String, description: String
    ) -> CreateParameters? {
        guard wearableTypeCode >= 0 else { return nil }
        let cleanName = String(
            name.trimmingCharacters(in: .whitespacesAndNewlines)
                .prefix(maxNameLength)
        )
        guard !cleanName.isEmpty else { return nil }
        let cleanDesc = String(
            description
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .prefix(maxDescriptionLength)
        )
        return CreateParameters(
            assetType: isBodyPart ? bodyPartAssetType
                : clothingAssetType,
            invType: wearableInvType,
            wearableTypeCode: wearableTypeCode,
            name: cleanName, description: cleanDesc
        )
    }

    // MARK: Timing (validated; origin vars are unvalidated)

    static let createTimeoutMs = 1_500
    static let updateTimeoutMs = 1_500
    static let fallbackPollAttempts = 4
    static let fallbackPollDelayMs = 450
    static let pendingCapacity = 64

    struct Timing: Equatable {
        let createTimeoutMs: Int
        let updateTimeoutMs: Int
        let fallbackPollAttempts: Int
        let fallbackPollDelayMs: Int

        static let standard = Timing(
            createTimeoutMs: WearableUdpPersistencePolicy
                .createTimeoutMs,
            updateTimeoutMs: WearableUdpPersistencePolicy
                .updateTimeoutMs,
            fallbackPollAttempts: WearableUdpPersistencePolicy
                .fallbackPollAttempts,
            fallbackPollDelayMs: WearableUdpPersistencePolicy
                .fallbackPollDelayMs
        )

        var isValid: Bool {
            createTimeoutMs > 0 && updateTimeoutMs > 0
                && (1 ... 16).contains(fallbackPollAttempts)
                && fallbackPollDelayMs > 0
        }

        /// Delay before fallback poll `attempt` (0-based):
        /// 450 ms first, then 600 ms (450 * 4 / 3), matching
        /// the origin schedule exactly.
        func fallbackDelayMs(attempt: Int) -> Int? {
            guard isValid,
                  (0 ..< fallbackPollAttempts).contains(attempt)
            else { return nil }
            return attempt == 0 ? fallbackPollDelayMs
                : max(1, fallbackPollDelayMs * 4 / 3)
        }
    }

    // MARK: Pending delivery registry

    static let nullUUID = UUID(
        uuidString: "00000000-0000-0000-0000-000000000000"
    )!

    struct PendingUpdate: Equatable {
        let callbackId: Int64
        let transactionId: UUID
        let itemId: UUID
        let expectedAssetId: UUID
    }

    enum RegisterResult: Equatable {
        case registered
        /// Full: the new save fails retryably. The origin
        /// silently evicts the oldest waiter instead — not
        /// copied; no waiter is ever dropped silently.
        case capacityExceeded
        case duplicateCallback
        case duplicateTransaction
        case invalidIdentity
    }

    static func register(
        _ entry: PendingUpdate, into pending: [PendingUpdate]
    ) -> RegisterResult {
        guard entry.callbackId != 0,
              entry.transactionId != nullUUID,
              entry.itemId != nullUUID else {
            return .invalidIdentity
        }
        if pending.contains(where: {
            $0.callbackId == entry.callbackId
        }) {
            return .duplicateCallback
        }
        if pending.contains(where: {
            $0.transactionId == entry.transactionId
        }) {
            return .duplicateTransaction
        }
        guard pending.count < pendingCapacity else {
            return .capacityExceeded
        }
        return .registered
    }

    enum ConfirmationSource: Equatable {
        case updateCreateInventoryItem
        case bulkUpdateInventory
    }

    struct DeliveredItem: Equatable {
        let itemId: UUID
        let assetId: UUID
        let callbackId: Int64
        let transactionId: UUID
    }

    enum MatchResult: Equatable {
        case matched(PendingUpdate)
        case noMatch
        /// Callback and transaction name different waiters:
        /// resolve neither (origin takes the first OR-match).
        case ambiguous
        case nullItem
    }

    /// Update confirmation matching: by callbackId, by
    /// transactionId, or by (itemId, expectedAssetId) — all
    /// signals present must agree on one waiter.
    static func matchUpdate(
        _ item: DeliveredItem, pending: [PendingUpdate]
    ) -> MatchResult {
        guard item.itemId != nullUUID else { return .nullItem }
        var hits: [PendingUpdate] = []
        for entry in pending {
            let byCallback = item.callbackId != 0
                && entry.callbackId == item.callbackId
            let byTransaction = item.transactionId != nullUUID
                && entry.transactionId == item.transactionId
            let byItemAsset = entry.itemId == item.itemId
                && entry.expectedAssetId == item.assetId
                && item.assetId != nullUUID
            if byCallback || byTransaction || byItemAsset {
                hits.append(entry)
            }
        }
        switch hits.count {
        case 0: return .noMatch
        case 1: return .matched(hits[0])
        default: return .ambiguous
        }
    }

    /// Creation matching: callbackId / transactionId only,
    /// and a delivered item whose id contradicts a known
    /// synthetic placeholder is rejected, never adopted.
    static func matchCreation(
        _ item: DeliveredItem, callbackId: Int64,
        transactionId: UUID, syntheticItemId: UUID
    ) -> Bool {
        guard item.itemId != nullUUID else { return false }
        if syntheticItemId != nullUUID
            && syntheticItemId != item.itemId { return false }
        let byCallback = item.callbackId != 0
            && item.callbackId == callbackId && callbackId != 0
        let byTransaction = item.transactionId != nullUUID
            && item.transactionId == transactionId
            && transactionId != nullUUID
        return byCallback || byTransaction
    }

    // MARK: Folder-refresh fallback

    struct FolderItem: Equatable {
        let itemId: UUID
        let assetType: Int
    }

    enum FallbackResult: Equatable {
        case accepted(UUID)
        case keepPolling
        /// More than one new candidate: accepting the first
        /// (origin behaviour) can adopt another save's item.
        case ambiguous([UUID])
    }

    static func fallbackCandidate(
        folderItems: [FolderItem], beforeIds: Set<UUID>,
        assetType: Int
    ) -> FallbackResult {
        let fresh = folderItems.filter {
            $0.assetType == assetType
                && !beforeIds.contains($0.itemId)
                && $0.itemId != nullUUID
        }
        switch fresh.count {
        case 0: return .keepPolling
        case 1: return .accepted(fresh[0].itemId)
        default: return .ambiguous(fresh.map(\.itemId))
        }
    }

    /// A timeout / NULL_UUID creation reply is a retryable
    /// failure — never a fabricated item.
    enum CreateOutcome: Equatable {
        case created(UUID)
        case retryableFailure
    }

    static func createOutcome(deliveredItemId: UUID?)
        -> CreateOutcome {
        guard let id = deliveredItemId, id != nullUUID else {
            return .retryableFailure
        }
        return .created(id)
    }

    // MARK: Copy permissions / sale info

    struct CopyPermissions: Equatable {
        let baseMaskAll: Bool
        let ownerMaskAll: Bool
        let groupMask: UInt32
        let everyoneMask: UInt32
        let nextOwnerMask: UInt32
        let creatorId: UUID
        let ownerId: UUID
        let lastOwnerId: UUID
        let groupId: UUID
        let saleInfoReset: Bool
    }

    /// Owner full-perm defaults; group/everyone cleared;
    /// next-owner masked to 32 bits; sale info reset. A null
    /// agent id can never own a copy.
    static func copyPermissions(
        agentId: UUID, nextOwnerMask: UInt64
    ) -> CopyPermissions? {
        guard agentId != nullUUID else { return nil }
        return CopyPermissions(
            baseMaskAll: true, ownerMaskAll: true,
            groupMask: 0, everyoneMask: 0,
            nextOwnerMask: UInt32(
                truncatingIfNeeded: nextOwnerMask
            ),
            creatorId: agentId, ownerId: agentId,
            lastOwnerId: nullUUID, groupId: nullUUID,
            saleInfoReset: true
        )
    }

    // MARK: Target folder

    /// Explicit folder > body-parts/clothing default folder >
    /// inventory root > retryable failure.
    static func targetFolder(
        explicit: UUID?, defaultFolder: UUID?, root: UUID?
    ) -> UUID? {
        for candidate in [explicit, defaultFolder, root] {
            if let id = candidate, id != nullUUID { return id }
        }
        return nil
    }

    // MARK: Existing-asset fetch

    enum ExistingAssetPlan: Equatable {
        /// No existing asset: a fresh wearable may be built.
        case buildFresh
        case fetch(UUID)
        /// Existing asset unfetchable/unparseable: abort
        /// retryably; never fabricate a blank wearable.
        case abortRetryable
    }

    static func existingAssetPlan(
        liveWornAssetId: UUID?, itemAssetId: UUID?,
        fetchSucceeded: Bool, parseSucceeded: Bool
    ) -> ExistingAssetPlan {
        let existing = [liveWornAssetId, itemAssetId]
            .compactMap { $0 }
            .first { $0 != nullUUID }
        guard let assetId = existing else { return .buildFresh }
        guard fetchSucceeded && parseSucceeded else {
            return .abortRetryable
        }
        return .fetch(assetId)
    }

    /// Disk-cache key (app sandbox Application Support on
    /// iOS): bodypart/clothing namespace + asset id. The
    /// legacy shape-only key is read as a fallback for shape
    /// assets only.
    static func cacheKey(isBodyPart: Bool, assetId: UUID)
        -> String {
        "wearable_\(isBodyPart ? "bodypart" : "clothing")_"
            + assetId.uuidString.lowercased()
    }

    static func legacyShapeCacheKey(
        isShape: Bool, assetId: UUID
    ) -> String? {
        isShape ? "wearable_" + assetId.uuidString.lowercased()
            : nil
    }

    // MARK: COF sync gate

    enum CofSyncOutcome: Equatable {
        case proceedToWear
        /// Sync failed: worn state untouched, no appearance
        /// update triggered, retryable error surfaced.
        case abortUnmutated
    }

    static func cofSyncOutcome(syncSucceeded: Bool)
        -> CofSyncOutcome {
        syncSucceeded ? .proceedToWear : .abortUnmutated
    }

    // MARK: iOS lifecycle / presentation parameters

    /// Single-window scene: dismissing the save sheet never
    /// cancels an in-flight save (session-owned state);
    /// backgrounding never fabricates success — pending
    /// waiters reconcile on foreground via confirmation or
    /// the bounded fallback; logout/teardown cancels and
    /// clears every waiter.
    enum LifecycleEvent: Equatable {
        case sheetDismissed
        case sceneBackgrounded
        case sceneForegrounded
        case logout
    }

    enum LifecycleAction: Equatable {
        case keepWaiting
        case reconcileOnForeground
        case cancelAndClearAll
    }

    static func lifecycleAction(_ event: LifecycleEvent)
        -> LifecycleAction {
        switch event {
        case .sheetDismissed, .sceneBackgrounded:
            return .keepWaiting
        case .sceneForegrounded: return .reconcileOnForeground
        case .logout: return .cancelAndClearAll
        }
    }

    /// Touch target floor for save/retry controls in the
    /// sheet (safe-area aware layout is the view's job).
    static let minimumTouchTargetPt: Double = 44

    /// Retryable failures announce politely (VoiceOver),
    /// never assertively, and always offer retry.
    static let failureAnnouncementIsAssertive = false
    static let failureOffersRetry = true
}
