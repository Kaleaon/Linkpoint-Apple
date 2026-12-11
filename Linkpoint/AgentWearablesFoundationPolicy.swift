// Linkpoint for iOS — AgentWearablesUpdate / COF foundation
// (mirror cycle 423, STAGED).
//
// Swift translation of Android merge
// 46ea14d6dba81f3f0d77d3616222c9c693d20d64 (PR #59, "Wire
// AgentWearablesUpdate and Current Outfit Folder sync",
// +1346/-100, parents e66ea600 + ed023207), read exactly via
// PAT route (GH_LIMIT=1000000, STATUS 200): ViewerSession
// +480/-41, Messages +45, Wire +1, Models +11, RlvaEngine +5/-1,
// UI +188/-58, test +603. This is the DISTINCT prerequisite
// (G-422-2) under cycle 422's PR #69 delta and beside cycle
// 420's wearable resolution — neither substitutes for it.
// Landing BLOCKED on s896 flag — staged only, not landed to
// Kaleaon/Linkpoint-Apple (remote 22510a82). No Xcode here —
// Apple proof pending, UNVERIFIED-ON-APPLE.
//
// iOS parameters: Swift/SwiftUI, touch, single-window phone/
// tablet, safe areas owned by shell, strict lifecycle. Pure
// value-type policy: no SwiftUI/UIKit/network. Shell owns the
// worn map single source, circuit/AIS execution, inventory,
// notices, RLVa state. Base-candidate: wire/session contract
// belongs in linkpoint-base commonMain once U-67 clears; base
// untouched this cycle. Where PR #69 (cycle 422) or the later
// resolution work (cycle 420) supersede a foundation rule, the
// supersession is noted — land 420 -> 422 -> 423 reconciled,
// never 423 alone claiming parity.

import Foundation

enum AgentWearablesFoundationPolicy {
    static let msgAgentWearablesRequestLow = 381
    static let msgAgentWearablesUpdateLow = 382
    static let msgAgentIsNowWearingLow = 383
    static let ftCurrentOutfit = 46
    static let ftMyOutfits = 48
    static let assetClothing = 5
    static let assetObject = 6
    static let assetBodyPart = 13
    static let assetLink = 24 // AT_LINK
    static let assetLinkFolder = 25 // AT_LINK_FOLDER
    static let assetMesh = 49
    static let invTypeFolder = 8
    static let invTypeWearable = 18
    static let wearableEntryBytes = 33 // itemId 16 + assetId 16 + type 1
    static let maxEncodedEntries = 255
    static let linkNameTruncation = 254 // PR59; removed by PR69/422

    // Slot codes 0...16; 0...3 (Shape/Skin/Hair/Eyes) are the
    // mandatory body parts (WearableType.isBodyPart; PR59
    // WornWearable.isMandatoryBodyPart reads it directly —
    // cycle 422 moves it onto the slot property).
    static func isMandatoryBodyPart(code: Int) -> Bool {
        code >= 0 && code <= 3
    }

    static func isKnownSlot(code: Int) -> Bool {
        code >= 0 && code <= 16
    }

    // MARK: Wire (Messages.kt / Wire.kt)

    // Outbound AgentWearablesUpdate (Low 382, NotTrusted,
    // Zerocoded): agentId, sessionId, serial u32, count u8,
    // then per entry itemId + assetId + type-code u8
    // (code & 0xFF). List is take(255) BEFORE count is written.
    static func encodedEntryCount(_ wearables: Int) -> Int {
        min(max(0, wearables), maxEncodedEntries)
    }

    static func encodedTypeByte(code: Int) -> Int { code & 0xFF }
    static func encodedPayloadBytes(entries: Int) -> Int {
        // agent 16 + session 16 + serial 4 + count 1 + 33/entry
        37 + wearableEntryBytes * encodedEntryCount(entries)
    }

    // Inbound decode: agentId, sessionId, serial u32, count u8,
    // entries of 33 bytes. An entry whose type code is unknown
    // (WearableType.fromCode == nil) is DROPPED but still
    // consumed; decoded name defaults to "". (Cycle 422 adds
    // the truncated-packet guard on top.)
    static func decodedSlots(typeCodes: [Int]) -> [Int] {
        typeCodes.filter { isKnownSlot(code: $0) }
    }

    // MARK: Worn map (ViewerSession)

    // Inbound update applies ONLY when agentId == self or
    // NULL_UUID; otherwise map AND serial are untouched.
    enum AgentMatch: Equatable { case selfAgent, nullAgent, other }
    static func acceptsInbound(_ match: AgentMatch) -> Bool {
        match != .other
    }

    // Serial only ever moves forward on inbound:
    // wearableSerial = max(current, inboundSerial + 1).
    // Initial value 1. PR59 does NOT reset it at login/
    // disconnect (cycle 422 adds reset-to-1 at both sites).
    static func serialAfterInbound(current: Int64, inbound: Int64) -> Int64 {
        max(current, inbound + 1)
    }

    // The inbound map REPLACES the whole worn map (not a
    // merge): NULL_UUID itemIds are skipped, a duplicate slot
    // is last-wins. Name resolution per entry, in order:
    // entry name (if non-blank) -> inventory item name ->
    // existing worn name for same slot+itemId -> slot label.
    // Note: an inventory name that is blank still wins over
    // the later fallbacks (only entry.name is blank-checked).
    enum NameSource: Equatable {
        case entry, inventory, existingWorn, slotLabel
    }

    static func nameSource(
        entryNameBlank: Bool, inventoryNamePresent: Bool,
        existingSameItem: Bool
    ) -> NameSource {
        if !entryNameBlank { return .entry }
        if inventoryNamePresent { return .inventory }
        if existingSameItem { return .existingWorn }
        return .slotLabel
    }

    static func inboundEntryKept(itemIdIsNull: Bool) -> Bool {
        !itemIdIsNull
    }

    // One-shot request: on connect, if CONNECTED and not yet
    // synced, the synced flag is set true FIRST and
    // AgentWearablesRequest (Low 381) is sent if a circuit
    // exists — a missing circuit still consumes the one shot
    // (mirrored quirk). Login reset and disconnect reset both
    // clear the worn map and the synced flag.
    static func shouldRequestWearables(
        connected: Bool, alreadySynced: Bool
    ) -> Bool {
        connected && !alreadySynced
    }

    // Transmit: entries sorted by slot code ascending, serial
    // is getAndIncrement (use current, then +1), then
    // AgentIsNowWearing (Low 383) with (itemId, code) pairs
    // in the same sorted order. No circuit -> nothing sent
    // and the serial is NOT consumed.
    static func transmitOrder(codes: [Int]) -> [Int] { codes.sorted() }
    static func serialAfterTransmit(
        current: Int64, circuitPresent: Bool
    ) -> Int64 {
        circuitPresent ? current + 1 : current
    }

    // syncAppearanceToGrid: no-op unless CONNECTED with a
    // circuit; visual params = existing avatar params if
    // non-empty else defaults; appearance serial increments
    // only on an actual send (AgentSetAppearance, Low 84).
    static func appearanceSend(
        connected: Bool, circuitPresent: Bool,
        existingParamsNonEmpty: Bool
    ) -> (sends: Bool, usesExistingParams: Bool) {
        let sends = connected && circuitPresent
        return (sends, sends && existingParamsNonEmpty)
    }

    // MARK: Link / slot resolution (foundation form)

    // PR59 resolveLinkedItem: non-AT_LINK passes through; an
    // AT_LINK with no assetId or an unloaded target returns
    // the link ITSELF (cycle 422 synthesizes instead).
    enum LinkedResolution: Equatable {
        case original, loadedTarget
    }

    static func resolveLinked(
        assetType: Int, hasAssetId: Bool, targetLoaded: Bool
    ) -> LinkedResolution {
        if assetType != assetLink || !hasAssetId { return .original }
        return targetLoaded ? .loadedTarget : .original
    }

    // PR59 resolveWearableType (on the resolved item):
    // assetType 13 -> flags&0xFF if body-part else SHAPE (0);
    // assetType 5 -> flags&0xFF if non-body-part else SHIRT
    // (4) — so clothing with flags 0 never overwrites SHAPE;
    // anything else -> nil. Cycle 420's guarded resolver is
    // the later form; reconcile at landing, do not stack both.
    static func resolveWearableSlot(assetType: Int, flags: Int) -> Int? {
        let code = flags & 0xFF
        switch assetType {
        case assetBodyPart:
            return isMandatoryBodyPart(code: code) ? code : 0
        case assetClothing:
            return (isKnownSlot(code: code)
                && !isMandatoryBodyPart(code: code)) ? code : 4
        default:
            return nil
        }
    }

    // MARK: RLVa (RlvaEngine)

    // canAddOutfit(layer) = no @addoutfit and (layer empty or
    // no @addoutfit:<layer>); canRemoveOutfit likewise with
    // @remoutfit; canModifyOutfit = both (no layer).
    static func rlvaAllows(
        globallyRestricted: Bool, layerRestricted: Bool,
        layerSpecified: Bool
    ) -> Bool {
        !globallyRestricted && (!layerSpecified || !layerRestricted)
    }

    static func canModifyOutfit(canAdd: Bool, canRemove: Bool) -> Bool {
        canAdd && canRemove
    }

    // MARK: Wear / take off

    // wearItem: slot nil -> attach route for assetType 6/49,
    // else refuse. Slot present: refuse unless canAddOutfit
    // (layer) and (slot empty or canRemoveOutfit (layer)).
    // On success: worn map updated, transmit, COF sync with
    // replacedIds = {old itemId} iff old exists and differs,
    // appearance sync. Worn entry assetId falls back to
    // NULL_UUID, name to slot label when blank.
    enum WearRoute: Equatable {
        case wear, attach, refusedRlva, refusedNotWearable
    }

    static func wearRoute(
        slot: Int?, assetType: Int,
        canAddLayer: Bool, slotOccupied: Bool, canRemoveLayer: Bool
    ) -> WearRoute {
        guard slot != nil else {
            return (assetType == assetObject || assetType == assetMesh)
                ? .attach : .refusedNotWearable
        }
        if !canAddLayer || (slotOccupied && !canRemoveLayer) {
            return .refusedRlva
        }
        return .wear
    }

    static func replacedIdsCount(
        hadExisting: Bool, existingDiffers: Bool
    ) -> Int {
        (hadExisting && existingDiffers) ? 1 : 0
    }

    // takeOffWearable: mandatory body part refused first
    // ("Cannot remove required body part (<label>) without a
    // replacement"), then RLVa @remoutfit:<layer>, then absent
    // slot returns false silently. Success: map remove,
    // transmit, stale COF links removed (id match or AT_LINK
    // assetId match), appearance sync.
    enum TakeOffRoute: Equatable {
        case takeOff, refusedMandatory, refusedRlva, absent
    }

    static func takeOffRoute(
        slot: Int, canRemoveLayer: Bool, slotOccupied: Bool
    ) -> TakeOffRoute {
        if isMandatoryBodyPart(code: slot) { return .refusedMandatory }
        if !canRemoveLayer { return .refusedRlva }
        return slotOccupied ? .takeOff : .absent
    }

    // takeOffWearableItem: worn-map hit delegates to
    // takeOffWearable; else COF entry hit (id or AT_LINK
    // assetId) resolves its slot — mandatory/RLVa refusals as
    // above, else ONLY the COF link is removed + appearance
    // sync (no transmit, worn map untouched — mirrored).
    // No hit or unresolvable slot -> false.
    enum TakeOffItemRoute: Equatable {
        case delegateToSlot, cofLinkOnly, refusedMandatory,
             refusedRlva, notFound
    }

    static func takeOffItemRoute(
        wornHit: Bool, cofHit: Bool, cofSlot: Int?,
        canRemoveLayer: Bool
    ) -> TakeOffItemRoute {
        if wornHit { return .delegateToSlot }
        guard cofHit, let slot = cofSlot else { return .notFound }
        if isMandatoryBodyPart(code: slot) { return .refusedMandatory }
        if !canRemoveLayer { return .refusedRlva }
        return .cofLinkOnly
    }

    // attachInventoryItem: resolved clothing/body-part routes
    // to wearItem; objects need canAddOutfit (no layer) else
    // refuse; else RezSingleAttachmentFromInv with the
    // RESOLVED item's id/name/description.
    enum AttachRoute: Equatable { case wear, attach, refusedRlva }
    static func attachRoute(
        resolvedAssetType: Int, canAddOutfit: Bool
    ) -> AttachRoute {
        if resolvedAssetType == assetClothing
            || resolvedAssetType == assetBodyPart {
            return .wear
        }
        return canAddOutfit ? .attach : .refusedRlva
    }

    // MARK: COF core

    // currentOutfitFolderId = first folder with
    // typeDefault == 46 (FT_CURRENT_OUTFIT); My Outfits 48.
    static func isCurrentOutfitFolder(typeDefault: Int) -> Bool {
        typeDefault == ftCurrentOutfit
    }

    // createInventoryLink (foundation): AIS first when the
    // InventoryAPIv3 cap is non-blank — POST links payload
    // {linked_id,type,inv_type,name,desc}, name/desc truncated
    // to 254; a returned id that parses is the link id, an
    // unparseable return is a fresh random UUID (NOT targetId
    // — that fallback is PR69/422). ANY AIS exception falls
    // through to UDP LinkInventoryItem, which returns a fresh
    // random UUID. No cap -> straight to UDP.
    enum CreateLinkOutcome: Equatable {
        case aisReturnedId, freshRandomId
    }

    static func createLinkOutcome(
        aisAttempted: Bool, aisThrew: Bool, returnedIdParses: Bool
    ) -> CreateLinkOutcome {
        if aisAttempted && !aisThrew && returnedIdParses {
            return .aisReturnedId
        }
        return .freshRandomId
    }

    static func truncatedLinkName(_ name: String) -> String {
        String(name.prefix(linkNameTruncation))
    }

    // removeCofLinkItems: empty list no-ops; each id is
    // deleteItem'd best-effort (failures swallowed), then the
    // local COF list is filtered by id regardless of outcome.
    // (Cycle 422 wraps this in the COF mutex.)
    static func removeCofNoOps(count: Int) -> Bool { count == 0 }

    // syncCofAddItems: no COF folder -> return. Stale links
    // for replacedItemIds removed first (id in set, or
    // AT_LINK with assetId in set). Each item resolves its
    // link target; already-linked check runs against the
    // COF snapshot taken BEFORE this call's additions, so a
    // duplicate inside itemsToLink links twice (mirrored
    // quirk). Link invType: 18 for assetType 5/13, else the
    // target's invType; added entry copies name/desc/flags,
    // assetId = target id. A base outfit folder additionally
    // removes ALL old AT_LINK_FOLDER entries and adds one
    // AT_LINK_FOLDER / invType 8 / flags 0 / desc "" link.
    static func linkInvType(assetType: Int, targetInvType: Int) -> Int {
        (assetType == assetClothing || assetType == assetBodyPart)
            ? invTypeWearable : targetInvType
    }

    static func alreadyLinked(
        entryIdIsTarget: Bool, entryIsLink: Bool,
        entryAssetIdIsTarget: Bool
    ) -> Bool {
        entryIdIsTarget || (entryIsLink && entryAssetIdIsTarget)
    }

    static func isStaleForReplaced(
        entryIdInSet: Bool, entryIsLink: Bool,
        entryAssetIdInSet: Bool
    ) -> Bool {
        entryIdInSet || (entryIsLink && entryAssetIdInSet)
    }

    // MARK: Outfit folder / batch wear

    // wearOutfitFolder gate: replace needs canModifyOutfit,
    // add-only needs canAddOutfit. Items classify by resolved
    // slot (wearable) vs assetType 6/49 (attachment); the rest
    // are ignored. Replace preserves mandatory body parts
    // unless replaced, collects removed non-body worn ids,
    // and clears COF: AT_LINK_FOLDER and non-body wearable
    // entries go stale, attachment entries detach + go stale,
    // body-part entries stay. Per wearable: skip unless
    // canAdd(layer) and (no prev or canRemove(layer)).
    // Transmit only if applied or removed is non-empty;
    // attachments attach at point 0; COF sync links applied +
    // attachments with base folder only in replace mode.
    static func outfitGate(replace: Bool, canModify: Bool, canAdd: Bool) -> Bool {
        replace ? canModify : canAdd
    }

    enum CofReplaceAction: Equatable {
        case keep, staleOnly, detachAndStale
    }

    static func cofReplaceAction(
        entryAssetType: Int, resolvedSlot: Int?,
        resolvedAssetType: Int
    ) -> CofReplaceAction {
        if entryAssetType == assetLinkFolder { return .staleOnly }
        if let slot = resolvedSlot, !isMandatoryBodyPart(code: slot) {
            return .staleOnly
        }
        if resolvedAssetType == assetObject
            || resolvedAssetType == assetMesh {
            return .detachAndStale
        }
        return .keep
    }

    static func outfitTransmits(applied: Int, removed: Int) -> Bool {
        applied > 0 || removed > 0
    }

    // wearFolderOutfitItems: canAddOutfit gate (refuse = 0).
    // Same per-item RLVa skip; transmit only if at least one
    // wearable applied; attachments rez directly; count =
    // applied + attachments; COF sync launched iff count > 0;
    // appearance sync iff applied > 0.
    static func batchTransmits(appliedWearables: Int) -> Bool {
        appliedWearables > 0
    }

    static func batchCount(applied: Int, attachments: Int) -> Int {
        applied + attachments
    }

    // MARK: UI surface (iOS translation, touch)

    // Android: worn list sorted by slot code; Take Off row
    // disabled for mandatory body parts with supporting text
    // "Required body part cannot be removed without a
    // replacement" (else "Remove from <label>"); Wear row
    // shows the slot label; currently-worn total = worn
    // wearables + worn attachments not already counted as
    // wearables (by id or link assetId). iOS: same decisions
    // in a SwiftUI list/sheet, 44pt touch targets, safe areas
    // shell-owned — no macOS menu/window parameters.
    static func takeOffRowEnabled(isMandatory: Bool) -> Bool {
        !isMandatory
    }

    static func currentlyWornTotal(
        wornWearables: Int, uncountedAttachments: Int
    ) -> Int {
        wornWearables + uncountedAttachments
    }
}
