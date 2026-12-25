// Linkpoint for iOS — AgentWearablesUpdate / COF sync delta
// (mirror cycle 422, STAGED).
//
// Swift translation of Android merge 16c129fbc5417c03ff814d7e8562
// abf64309d16b (PR #69, "Wire AgentWearablesUpdate and Current
// Outfit Folder sync", parents 9038f39c + e9a431ae), read exactly
// via PAT route: ViewerSession.kt +110/-50, AisClient.kt +38,
// InventoryRepository.kt +13, UdpInventoryDataSource.kt +30,
// Models.kt +11/-1, Messages.kt +3/-2, ThemedToolChrome.kt +1/-1,
// tests +437/+48/+2. Landing BLOCKED on s896 flag — staged only,
// not landed to Kaleaon/Linkpoint-Apple. No Xcode here — Apple
// proof pending, UNVERIFIED-ON-APPLE.
//
// PR #59 OVERLAP (checked): PR #59 (merge 46ea14d6, same title,
// 2026-12-10 20:30Z) is DISTINCT and foundational — wire decode/
// encode, worn state, COF sync, mandatory/RLVa guards, UI. PR #69
// (22:25Z) is a delta ON TOP of it and does NOT supersede it.
// PR #59 remains unmirrored on iOS (G-422-2); this policy stages
// only the PR #69 delta decisions, assuming that foundation.
//
// iOS parameters: Swift/SwiftUI, touch, single-window phone/
// tablet, safe areas owned by shell, strict lifecycle/background
// limits, iOS sandbox. Pure value-type policy: no SwiftUI/UIKit/
// network. Shell owns the COF serial queue (the Android Mutex),
// live inventory/worn single source, AIS/UDP execution, notices
// and RLVa — none invented here. Base-candidate: wire/session
// contract belongs in linkpoint-base commonMain once U-67 clears;
// base untouched this cycle.

import Foundation

enum AgentWearablesCofSyncPolicy {
    static let assetClothing = 5
    static let assetObject = 6
    static let assetBodyPart = 13
    static let assetLink = 24 // AT_LINK
    static let invTypeWearable = 18
    static let wearableEntryBytes = 33 // itemId 16 + assetId 16 + type 1
    static let serialResetValue: Int64 = 1
    static let disabledChipForegroundAlpha = 0.38 // was fg @ 0.42

    // Slot codes 0...16 as cycle 420. rlvaName = Android enum
    // name lowercased (Models.kt: name.lowercase()).
    static let rlvaNames = [
        "shape", "skin", "hair", "eyes", "shirt", "pants",
        "shoes", "socks", "jacket", "gloves", "undershirt",
        "underpants", "skirt", "alpha", "tattoo", "physics",
        "universal",
    ]

    // SHAPE/SKIN/HAIR/EYES only. Models.kt: WearableType gains
    // isMandatoryBodyPart; WornWearable.isMandatoryBodyPart now
    // reads it instead of isBodyPart (equivalent set today), and
    // WornWearable.type aliases wearableType.
    static func isMandatoryBodyPart(code: Int) -> Bool {
        code >= 0 && code <= 3
    }

    static func rlvaName(code: Int) -> String? {
        rlvaNames.indices.contains(code) ? rlvaNames[code] : nil
    }

    // Messages.kt truncated-packet guard: missing count byte
    // decodes as 0 entries; each entry needs 33 bytes remaining
    // or decoding stops (partial tail dropped, no throw).
    static func decodedEntryCount(
        countBytePresent: Bool, declaredCount: Int,
        bytesAfterCount: Int
    ) -> Int {
        if !countBytePresent { return 0 }
        let whole = max(0, bytesAfterCount) / wearableEntryBytes
        return min(max(0, declaredCount), whole)
    }

    // wearableSerial resets to 1 at BOTH login reset and
    // disconnect reset (two sites), alongside worn map clear
    // and wearablesSyncedFromServer = false.
    enum SerialResetSite: Equatable { case login, disconnect }
    static func serialAfterReset(_ site: SerialResetSite) -> Int64 {
        _ = site
        return serialResetValue
    }

    // resolveLinkedItem: non-link or link without assetId passes
    // through; loaded target wins; otherwise SYNTHESIZE the
    // target: id = link assetId, assetId = worn entry's assetId
    // for that target (else nil), assetType inferred from
    // invType (18 -> body-part code ? 13 : 5, incl. invalid
    // code -> 5; 6 -> 6; else stays AT_LINK 24). Snapshot is
    // the caller-passed inventory (default current).
    enum LinkedResolution: Equatable {
        case original
        case loadedTarget
        case synthesized(assetType: Int, assetIdKnown: Bool)
    }

    static func resolveLinked(
        assetType: Int, invType: Int, flags: Int,
        hasAssetId: Bool, targetLoaded: Bool,
        wornAssetIdKnown: Bool
    ) -> LinkedResolution {
        if assetType != assetLink || !hasAssetId { return .original }
        if targetLoaded { return .loadedTarget }
        let inferred: Int
        switch invType {
        case invTypeWearable:
            inferred = isMandatoryBodyPart(code: flags & 0xFF)
                ? assetBodyPart : assetClothing
        case assetObject:
            inferred = assetObject
        default:
            inferred = assetLink
        }
        return .synthesized(
            assetType: inferred, assetIdKnown: wornAssetIdKnown
        )
    }

    // createInventoryLink now routes through InventoryRepository
    // .createLink: AIS first (POST category/<folderId>, body
    // {"links":[{linked_id,type,inv_type,name,desc}]}, defaults
    // type 24 / inv_type 18), UDP LinkInventoryItem fallback via
    // UdpInventoryDataSource.linkItem -> packet sender. NOTE:
    // the old 254-char name/desc truncation is GONE on both
    // paths (mirrored, G-422-3). Returned-id quirks: AIS extract
    // falls back to targetId, UDP always returns targetId, so
    // the "new link id" may equal the target id; repository
    // failure or unparseable id -> fresh random UUID.
    enum CreateLinkOutcome: Equatable {
        case aisReturnedId, targetIdFallback, freshRandomId
    }

    static func createLinkOutcome(
        aisSucceeded: Bool, aisIdExtracted: Bool,
        udpSent: Bool, returnedIdParses: Bool
    ) -> CreateLinkOutcome {
        if !aisSucceeded && !udpSent { return .freshRandomId }
        if !returnedIdParses { return .freshRandomId }
        if aisSucceeded && aisIdExtracted { return .aisReturnedId }
        return .targetIdFallback
    }

    static func linkNameTruncated(_ name: String) -> String { name }

    // COF serialization: one Mutex (iOS: serial queue/actor)
    // guards removeCofLinkItems, the whole COF sync, and the
    // take-off stale-link computation+removal (computed INSIDE
    // the lock, not before). Empty removal is a no-op without
    // locking. Callers already holding the lock MUST use the
    // Locked variant (sync + take-off do; detach does not hold
    // it and uses the locking entry). Deadlock if nested wrong.
    enum CofOperation: Equatable {
        case removeLinks(count: Int)
        case syncCof, takeOffStaleCleanup, detachStaleCleanup
    }

    static func cofLocking(
        _ op: CofOperation, alreadyHoldingLock: Bool
    ) -> (locks: Bool, useLockedVariant: Bool) {
        if case .removeLinks(let count) = op, count == 0 {
            return (false, false)
        }
        if alreadyHoldingLock { return (false, true) }
        return (true, false)
    }

    // Stale COF link selection: entry id in the set, or AT_LINK
    // entry whose assetId is in the set. Take-off uses the worn
    // itemId as the singleton set; detach uses {itemId, targetId}
    // for ids plus targetId for link assetIds (same predicate
    // with the pair as the set, since targetId is in it).
    static func isStaleCofEntry(
        entryIsLink: Bool, entryIdInSet: Bool,
        entryAssetIdInSet: Bool
    ) -> Bool {
        entryIdInSet || (entryIsLink && entryAssetIdInSet)
    }

    // detachInventoryItem routing: a worn match — direct itemId
    // hit, or COF link whose assetId is worn — routes to
    // takeOffWearable(slot) BEFORE the RLVa @detach gate (the
    // take-off path carries its own @remoutfit gate from PR59).
    // Otherwise: @detach gate, detach the unwrapped target
    // (COF AT_LINK assetId else the item itself), then remove
    // stale COF links if any. removeWearable(type) is a plain
    // alias of takeOffWearable(type).
    enum DetachRoute: Equatable {
        case takeOffWearable, rlvaRefused, detachTarget
    }

    static func detachRoute(
        wornDirect: Bool, wornViaCofLink: Bool, canDetach: Bool
    ) -> DetachRoute {
        if wornDirect || wornViaCofLink { return .takeOffWearable }
        if !canDetach { return .rlvaRefused }
        return .detachTarget
    }

    // Save-outfit supplement (second loop): every worn entry not
    // already linked and not null-UUID gets an AT_LINK /
    // invType 18 link, name = worn name or slot label if blank,
    // desc "". QUIRK: this loop does not increment the sent
    // count (mirrored, G-422-3). Dedup set grows as it goes.
    static func supplementLink(
        itemIdIsNull: Bool, alreadyLinked: Bool,
        wornName: String, slotLabel: String
    ) -> (link: Bool, name: String, countsTowardSent: Bool) {
        if itemIdIsNull || alreadyLinked {
            return (false, "", false)
        }
        return (true, wornName.isEmpty ? slotLabel : wornName, false)
    }
}

// Mirror cycle 1045: wearable layer-order mutation
// release (Android 1fb1cd49 hypergrid COF fix).
// Android guards COF layer reconciliation with a
// pending-token set: reconcileWornWearablesWithCof
// is skipped while any token is pending, and
// releaseWearableLayerOrderMutation reconciles only
// when its token was present and the set becomes
// empty. The hypergrid suitcase remediation path
// bare-removed its token in finally, skipping the
// deferred reconciliation; it now releases like
// the saved-copy path. iOS has no pending-token set
// or hypergrid remediation host yet (search 0), so
// this pins the pure decision contract for the
// session host to adopt; token storage, COF fetch
// and the planner stay host-owned. UNVERIFIED-ON-APPLE.

enum LayerOrderMutationReleasePolicy {
    /// Which paths hold a pending token during their
    /// COF sync: hypergrid remediation always; the
    /// saved-copy equip only for multi-layer slots.
    enum MutationPath: Equatable {
        case hypergridRemediation
        case savedCopyEquip(allowsMultipleLayers: Bool)
    }

    static func holdsPendingToken(_ path: MutationPath) -> Bool {
        switch path {
        case .hypergridRemediation:
            return true
        case .savedCopyEquip(let allowsMultipleLayers):
            return allowsMultipleLayers
        }
    }

    /// Reconciliation is deferred while any layer-order
    /// mutation is pending (Android shouldSkip).
    static func shouldSkipReconcile(pendingCount: Int) -> Bool {
        pendingCount > 0
    }

    /// Release decision: reconcile exactly when the
    /// released token was pending and no tokens remain.
    /// Unknown/double release and non-final release
    /// never reconcile; a bare token removal without
    /// this check is the 1fb1cd49 bug.
    static func shouldReconcileOnRelease(
        tokenWasPending: Bool,
        remainingPendingCount: Int
    ) -> Bool {
        tokenWasPending && remainingPendingCount <= 0
    }

    /// Reconcile guards once released: no COF, an
    /// unloaded COF, or an empty COF leaves worn
    /// wearables untouched (Android returns null).
    static func canReconcile(
        cofKnown: Bool,
        cofLoaded: Bool,
        cofItemCount: Int
    ) -> Bool {
        cofKnown && cofLoaded && cofItemCount > 0
    }
}
