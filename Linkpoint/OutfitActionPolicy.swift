import Foundation

// MARK: - Link-aware outfit actions, typed results (cycle 494)

//
// Android PR #149 (merge bc68a81b, shipped v2.0.0.346):
// link-aware (AT_LINK 24) and mesh (ASSET_MESH 49) outfit /
// wearable / attachment / rez actions, typed
// OutfitActionResult instead of requireConnected throws:
// NotConnected, RLVa block, mandatory body part,
// unsupported item, not-worn, failure distinguished.
// Folders offer Wear (Replace) / Add; attachment picker
// defaults Add (point | 0x80); BoM removable layers are
// take-off controls, mandatory SHAPE/SKIN/HAIR/EYES badges.
//
// iOS credit (not duplicated): InventorySnapshot
// linkTargetId/effectiveAssetType (invType 6/17 -> 6,
// 22 -> 49 link fallbacks), OutfitsPresentationLogic
// mandatory codes + wornAttachments, canTakeOff.
//
// Android defects NOT copied: premature Success
// (PendingOutfitAction resolves exactly once, only on
// ack), double notices (single consumable notice),
// hardcoded English (localize closure, stable keys),
// & 0x7F point truncation (out-of-range -> nil),
// nondeterministic findWorn (sorted slot/item), folder
// result shoehorned into item result (own type).
// iOS translation: touch sheet/context-menu value
// models; execution disabled until base typed verbs
// (U-67), NotConnected surfaced, never faked.
// UNVERIFIED-ON-APPLE (no Xcode; Appetize owed).

/// Typed outfit-action outcome (Android OutfitActionResult, 7 kinds).
enum OutfitActionResult: Equatable {
    case success(itemCount: Int, detail: String?)
    case notConnected
    case blockedByRlva(reason: String?)
    case mandatoryBodyPart(slotCode: Int?, slotLabel: String?)
    case unsupportedItem(assetType: Int?, detail: String?)
    case notWorn(detail: String?)
    case failed(reason: String)

    var isSuccess: Bool {
        if case .success = self { return true }
        return false
    }

    var messageKey: String {
        switch self {
        case .success: return "outfit_action.success"
        case .notConnected: return "outfit_action.not_connected"
        case .blockedByRlva: return "outfit_action.blocked_rlva"
        case .mandatoryBodyPart: return "outfit_action.mandatory_body_part"
        case .unsupportedItem: return "outfit_action.unsupported_item"
        case .notWorn: return "outfit_action.not_worn"
        case .failed: return "outfit_action.failed"
        }
    }
}

enum OutfitActionPolicy {
    static let assetClothing = 5
    static let assetObject = 6
    static let assetBodyPart = 13
    static let assetLink = 24
    static let assetMesh = 49
    static let attachmentAddFlag = 0x80

    static func isWearable(snapshot: InventorySnapshot,
                           item: InventoryItemInfo) -> Bool {
        let eff = snapshot.effectiveAssetType(item)
        return eff == assetClothing || eff == assetBodyPart
    }

    /// Attachable object OR mesh (49) via effective type.
    static func isAttachableObject(snapshot: InventorySnapshot,
                                   item: InventoryItemInfo) -> Bool {
        let eff = snapshot.effectiveAssetType(item)
        return eff == assetObject || eff == assetMesh
    }

    static func isWearableOrAttachable(snapshot: InventorySnapshot,
                                       item: InventoryItemInfo) -> Bool {
        isWearable(snapshot: snapshot, item: item)
            || isAttachableObject(snapshot: snapshot, item: item)
    }

    /// Worn match by item id or AT_LINK target id,
    /// deterministic order (slotCode, itemId).
    static func findWornWearable(snapshot: InventorySnapshot,
                                 item: InventoryItemInfo,
                                 worn: [WornWearableInfo]) -> WornWearableInfo? {
        let targetId = snapshot.linkTargetId(item)
        return worn
            .filter { $0.itemId == targetId || $0.itemId == item.id }
            .sorted {
                ($0.slotCode, $0.itemId.uuidString)
                    < ($1.slotCode, $1.itemId.uuidString)
            }
            .first
    }

    /// Add sets 0x80, Replace clears it. Points 0...127;
    /// else nil -- never & 0x7F truncated to another point.
    static func encodeAttachmentPoint(_ pointId: Int, add: Bool) -> Int? {
        guard (0 ... 127).contains(pointId) else { return nil }
        return add ? pointId | attachmentAddFlag : pointId
    }

    /// Copy via localize(key, englishFallback). Blank
    /// detail/reason falls back to the localized default.
    static func format(
        _ result: OutfitActionResult,
        localize: (String, String) -> String = { _, fallback in fallback }
    ) -> String {
        func nonBlank(_ s: String?) -> String? {
            guard let s,
                  !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else { return nil }
            return s
        }
        switch result {
        case .success(_, let detail):
            return nonBlank(detail) ?? localize(result.messageKey, "Done.")
        case .notConnected:
            return localize(
                result.messageKey,
                "Not connected to Second Life. Connect first to make outfit changes."
            )
        case .blockedByRlva(let reason):
            return nonBlank(reason)
                ?? localize(result.messageKey, "Action is restricted by RLVa.")
        case .mandatoryBodyPart(_, let label):
            let name = nonBlank(label) ?? "body part"
            return localize(
                result.messageKey,
                "Cannot remove required \(name) without a replacement."
            )
        case .unsupportedItem(_, let detail):
            return nonBlank(detail)
                ?? localize(
                    result.messageKey,
                    "This item type cannot be worn, attached, or rezzed."
                )
        case .notWorn(let detail):
            return nonBlank(detail)
                ?? localize(result.messageKey, "Item is not currently worn.")
        case .failed(let reason):
            return nonBlank(reason)
                ?? localize(result.messageKey, "Outfit action failed.")
        }
    }

    /// Wear/attach/rez gate: NotConnected, unsupported,
    /// then RLVa. Nil means proceed. Never throws.
    static func wearGate(connected: Bool, rlvaReason: String?,
                         snapshot: InventorySnapshot,
                         item: InventoryItemInfo) -> OutfitActionResult? {
        if !connected { return .notConnected }
        if !isWearableOrAttachable(snapshot: snapshot, item: item) {
            return .unsupportedItem(
                assetType: snapshot.effectiveAssetType(item), detail: nil
            )
        }
        if let rlvaReason { return .blockedByRlva(reason: rlvaReason) }
        return nil
    }

    /// Take-off gate: NotConnected, mandatory (before
    /// RLVa), RLVa, then NotWorn.
    static func takeOffGate(connected: Bool, rlvaReason: String?,
                            worn: WornWearableInfo?) -> OutfitActionResult? {
        if !connected { return .notConnected }
        if let worn, worn.isMandatoryBodyPart {
            return .mandatoryBodyPart(
                slotCode: worn.slotCode, slotLabel: worn.slotLabel
            )
        }
        if let rlvaReason { return .blockedByRlva(reason: rlvaReason) }
        guard worn != nil else { return .notWorn(detail: nil) }
        return nil
    }

    enum FolderWearMode: String, CaseIterable {
        case replace = "Wear (Replace)"
        case add = "Add"
        var replaceFlag: Bool { self == .replace }
        var messageKey: String {
            self == .replace
                ? "outfit_action.folder_wear_replace"
                : "outfit_action.folder_add"
        }
    }

    /// Folder outcome is its own type, not shoehorned
    /// into the per-item result.
    enum FolderWearResult: Equatable {
        case applied(itemCount: Int, folderName: String, mode: FolderWearMode)
        case empty(folderName: String)
        case syncing
        case notConnected
        case blockedByRlva(reason: String?)
        case failed(reason: String)

        var isSuccess: Bool {
            if case .applied = self { return true }
            return false
        }
    }

    static func folderGate(connected: Bool, rlvaReason: String?,
                           itemCount: Int,
                           folderName: String) -> FolderWearResult? {
        if !connected { return .notConnected }
        if itemCount <= 0 { return .empty(folderName: folderName) }
        if let rlvaReason { return .blockedByRlva(reason: rlvaReason) }
        return nil
    }

    /// Attachment picker: Add default, keyed helper copy.
    struct AttachmentPicker: Equatable {
        var itemName: String
        var addMode: Bool = true
        var helperKey: String {
            addMode
                ? "outfit_action.attach_add_helper"
                : "outfit_action.attach_replace_helper"
        }

        var helperFallback: String {
            addMode
                ? "Adds alongside existing attachments on the chosen point."
                : "Replaces existing attachments on the chosen point."
        }

        func encoded(pointId: Int) -> Int? {
            OutfitActionPolicy.encodeAttachmentPoint(pointId, add: addMode)
        }
    }

    enum BomChipKind: Equatable {
        case removable(slotCode: Int)
        case mandatoryBadge(slotCode: Int)
        case statusOnly
    }

    static func bomChipKind(slotCode: Int?) -> BomChipKind {
        guard let slotCode else { return .statusOnly }
        return OutfitsPresentationLogic.isMandatoryBodyPart(slotCode: slotCode)
            ? .mandatoryBadge(slotCode: slotCode)
            : .removable(slotCode: slotCode)
    }
}

/// Exactly-once pending action: no result (no premature
/// Success) until resolve() with the acked outcome;
/// later resolves ignored, notice consumable once.
struct PendingOutfitAction: Equatable {
    private(set) var result: OutfitActionResult?
    private var noticeConsumed = false

    var isPending: Bool { result == nil }

    @discardableResult
    mutating func resolve(_ outcome: OutfitActionResult) -> Bool {
        guard result == nil else { return false }
        result = outcome
        return true
    }

    mutating func consumeNotice(
        localize: (String, String) -> String = { _, fallback in fallback }
    ) -> String? {
        guard let result, !noticeConsumed else { return nil }
        noticeConsumed = true
        return OutfitActionPolicy.format(result, localize: localize)
    }
}
