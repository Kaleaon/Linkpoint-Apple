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

    /// Returns deduplicated target item UUIDs currently linked (or directly
    /// present) in `folderId`, excluding `AT_LINK_FOLDER` (25) pointers.
    static func linkedTargetIds(in snapshot: InventorySnapshot,
                                folderId: UUID) -> Set<UUID> {
        var targets = Set<UUID>()
        for entry in snapshot.items[folderId] ?? [] {
            if entry.assetType == 25 { continue }
            targets.insert(snapshot.linkTargetId(entry))
        }
        return targets
    }

    /// Returns non-link wearable and attachable inventory items eligible to be
    /// linked into a saved outfit folder, excluding items inside Trash and
    /// filtered by an optional case-insensitive search `query`.
    static func eligibleItemsToAddToOutfit(
        snapshot: InventorySnapshot,
        query: String = ""
    ) -> [InventoryItemInfo] {
        let trashId = snapshot.trashFolderId()
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var seenIds = Set<UUID>()
        var candidates: [InventoryItemInfo] = []

        for (folderId, list) in snapshot.items {
            if let trashId, snapshot.isInSubtree(folderId, trashId) {
                continue
            }
            for item in list {
                if item.assetType == assetLink || item.assetType == 25 {
                    continue
                }
                guard isWearableOrAttachable(snapshot: snapshot, item: item) else {
                    continue
                }
                if !trimmedQuery.isEmpty,
                   !item.name.lowercased().contains(trimmedQuery) {
                    continue
                }
                if seenIds.insert(item.id).inserted {
                    candidates.append(item)
                }
            }
        }

        return candidates.sorted { lhs, rhs in
            let order = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
            if order != .orderedSame {
                return order == .orderedAscending
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }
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
        var labelKey: L10nKey {
            self == .replace
                ? L10n.Shell.Typed.EnumLabel.outfitWearReplace
                : L10n.Shell.Typed.EnumLabel.outfitWearAdd
        }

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

    /// One canonical Second Life attachment point (`0...55`) for the
    /// iOS attachment picker sheet. Matches `linkpoint-base` `AttachmentPoint`.
    struct AttachmentPointOption: Identifiable, Equatable, Hashable {
        let id: Int
        let label: String
        let isHud: Bool
    }

    /// Canonical attachment points ordered for touch selection:
    /// Default (`0`), world body points (`1...30`, `39...55`), and HUD (`31...38`).
    static let attachmentPoints: [AttachmentPointOption] = [
        AttachmentPointOption(id: 0, label: "Default (Last Used)", isHud: false),
        AttachmentPointOption(id: 1, label: "Chest", isHud: false),
        AttachmentPointOption(id: 2, label: "Skull", isHud: false),
        AttachmentPointOption(id: 3, label: "Left Shoulder", isHud: false),
        AttachmentPointOption(id: 4, label: "Right Shoulder", isHud: false),
        AttachmentPointOption(id: 5, label: "Left Hand", isHud: false),
        AttachmentPointOption(id: 6, label: "Right Hand", isHud: false),
        AttachmentPointOption(id: 7, label: "Left Foot", isHud: false),
        AttachmentPointOption(id: 8, label: "Right Foot", isHud: false),
        AttachmentPointOption(id: 9, label: "Spine", isHud: false),
        AttachmentPointOption(id: 10, label: "Pelvis", isHud: false),
        AttachmentPointOption(id: 11, label: "Mouth", isHud: false),
        AttachmentPointOption(id: 12, label: "Chin", isHud: false),
        AttachmentPointOption(id: 13, label: "Left Ear", isHud: false),
        AttachmentPointOption(id: 14, label: "Right Ear", isHud: false),
        AttachmentPointOption(id: 15, label: "Left Eyeball", isHud: false),
        AttachmentPointOption(id: 16, label: "Right Eyeball", isHud: false),
        AttachmentPointOption(id: 17, label: "Nose", isHud: false),
        AttachmentPointOption(id: 18, label: "R Upper Arm", isHud: false),
        AttachmentPointOption(id: 19, label: "R Forearm", isHud: false),
        AttachmentPointOption(id: 20, label: "L Upper Arm", isHud: false),
        AttachmentPointOption(id: 21, label: "L Forearm", isHud: false),
        AttachmentPointOption(id: 22, label: "Right Hip", isHud: false),
        AttachmentPointOption(id: 23, label: "R Upper Leg", isHud: false),
        AttachmentPointOption(id: 24, label: "R Lower Leg", isHud: false),
        AttachmentPointOption(id: 25, label: "Left Hip", isHud: false),
        AttachmentPointOption(id: 26, label: "L Upper Leg", isHud: false),
        AttachmentPointOption(id: 27, label: "L Lower Leg", isHud: false),
        AttachmentPointOption(id: 28, label: "Stomach", isHud: false),
        AttachmentPointOption(id: 29, label: "Left Pec", isHud: false),
        AttachmentPointOption(id: 30, label: "Right Pec", isHud: false),
        AttachmentPointOption(id: 39, label: "Neck", isHud: false),
        AttachmentPointOption(id: 40, label: "Avatar Center", isHud: false),
        AttachmentPointOption(id: 41, label: "Left Ring Finger", isHud: false),
        AttachmentPointOption(id: 42, label: "Right Ring Finger", isHud: false),
        AttachmentPointOption(id: 43, label: "Tail Base", isHud: false),
        AttachmentPointOption(id: 44, label: "Tail Tip", isHud: false),
        AttachmentPointOption(id: 45, label: "Left Wing", isHud: false),
        AttachmentPointOption(id: 46, label: "Right Wing", isHud: false),
        AttachmentPointOption(id: 47, label: "Jaw", isHud: false),
        AttachmentPointOption(id: 48, label: "Alt Left Ear", isHud: false),
        AttachmentPointOption(id: 49, label: "Alt Right Ear", isHud: false),
        AttachmentPointOption(id: 50, label: "Alt Left Eye", isHud: false),
        AttachmentPointOption(id: 51, label: "Alt Right Eye", isHud: false),
        AttachmentPointOption(id: 52, label: "Tongue", isHud: false),
        AttachmentPointOption(id: 53, label: "Groin", isHud: false),
        AttachmentPointOption(id: 54, label: "Left Hind Foot", isHud: false),
        AttachmentPointOption(id: 55, label: "Right Hind Foot", isHud: false),
        AttachmentPointOption(id: 31, label: "HUD Center 2", isHud: true),
        AttachmentPointOption(id: 32, label: "HUD Top Right", isHud: true),
        AttachmentPointOption(id: 33, label: "HUD Top", isHud: true),
        AttachmentPointOption(id: 34, label: "HUD Top Left", isHud: true),
        AttachmentPointOption(id: 35, label: "HUD Center", isHud: true),
        AttachmentPointOption(id: 36, label: "HUD Bottom Left", isHud: true),
        AttachmentPointOption(id: 37, label: "HUD Bottom", isHud: true),
        AttachmentPointOption(id: 38, label: "HUD Bottom Right", isHud: true),
    ]

    static var bodyAttachmentPoints: [AttachmentPointOption] {
        attachmentPoints.filter { !$0.isHud }
    }

    static var hudAttachmentPoints: [AttachmentPointOption] {
        attachmentPoints.filter(\.isHud)
    }

    enum WornAttachmentGroup: Equatable, Sendable {
        case hud
        case body
    }

    static func classifyWornAttachment(isHud: Bool?) -> WornAttachmentGroup {
        isHud == true ? .hud : .body
    }

    enum BulkDetachScope: Equatable, Sendable {
        case huds
        case allAttachments
    }

    // MARK: - Saved-outfit per-item actions (cycle 678)

    /// Inline primary action for one item inside an expanded
    /// saved outfit (Android SavedOutfitItemPrimaryAction).
    enum SavedOutfitItemPrimaryAction: Equatable {
        case add
        case wear
        case takeOff
        case detach
        case none

        var messageKey: String {
            switch self {
            case .add: return "outfit_action.saved_item_add"
            case .wear: return "outfit_action.saved_item_wear"
            case .takeOff: return "outfit_action.saved_item_take_off"
            case .detach: return "outfit_action.saved_item_detach"
            case .none: return "outfit_action.saved_item_none"
            }
        }
    }

    /// Live worn status + inline/overflow actions for one
    /// saved-outfit item (Android SavedOutfitItemActionState).
    struct SavedOutfitItemActionState: Equatable {
        let resolvedName: String
        let typeLabel: String
        let isWorn: Bool
        let isAttachment: Bool
        let isWearable: Bool
        let isMandatoryBodyPart: Bool
        let supportsLayering: Bool
        let primaryAction: SavedOutfitItemPrimaryAction
        let canAdd: Bool
        let canWearReplace: Bool
        let canTakeOffOrDetach: Bool
        let canRemoveFromOutfit: Bool

        /// Overflow (context-menu) gate: shown only when an
        /// overflow verb exists (Android hasOverflowActions).
        /// A non-link original with no wearable/attachment
        /// verbs offers no overflow at all.
        var hasOverflowActions: Bool {
            canAdd || canWearReplace || isWorn
                || canRemoveFromOutfit
        }
    }

    /// Asset-type label unwrapping AT_LINK (Android
    /// assetTypeLabel(state:item:)); slot labels win in
    /// outfitContentLabel below.
    static func assetTypeLabel(snapshot: InventorySnapshot,
                               item: InventoryItemInfo) -> String {
        func label(_ type: Int) -> String {
            switch type {
            case 0: return "Texture"
            case 1: return "Sound"
            case 2: return "Calling card"
            case 3: return "Landmark"
            case assetClothing: return "Clothing"
            case assetObject: return "Object"
            case 7: return "Notecard"
            case 10: return "Script"
            case assetBodyPart: return "Body part"
            case 20: return "Animation"
            case 21: return "Gesture"
            case assetLink: return "Link"
            case 25: return "Folder link"
            case assetMesh: return "Mesh"
            case 56: return "Settings"
            case 57: return "Material"
            default: return "Item (\(type))"
            }
        }
        if item.assetType == assetLink {
            let eff = snapshot.effectiveAssetType(item)
            return eff == assetLink ? "Link" : "\(label(eff)) link"
        }
        return label(snapshot.resolveLinkedItem(item).assetType)
    }

    /// Concise type/slot label for a saved-outfit item
    /// (Android resolveOutfitContentLabel).
    static func outfitContentLabel(snapshot: InventorySnapshot,
                                   item: InventoryItemInfo) -> String {
        if let slot = snapshot.resolveWearableSlot(item) {
            return slot.label
        }
        return assetTypeLabel(snapshot: snapshot, item: item)
    }

    /// True when an attachable item (or its link target) is
    /// tracked attached or linked in Current Outfit
    /// (Android isItemAttached, FT_CURRENT_OUTFIT = 46).
    static func isItemAttached(snapshot: InventorySnapshot,
                               item: InventoryItemInfo,
                               wornAttachmentIds: Set<UUID>) -> Bool {
        guard isAttachableObject(snapshot: snapshot, item: item) else {
            return false
        }
        let targetId = snapshot.linkTargetId(item)
        if wornAttachmentIds.contains(item.id)
            || wornAttachmentIds.contains(targetId) {
            return true
        }
        guard let cofId = snapshot.folders.values.first(
            where: { $0.typeDefault == 46 }
        )?.id else { return false }
        return (snapshot.items[cofId] ?? []).contains { cofItem in
            cofItem.id == item.id || cofItem.id == targetId
                || (cofItem.assetType == assetLink
                    && (cofItem.assetId == item.id
                        || cofItem.assetId == targetId))
        }
    }

    /// Live worn status and inline/overflow actions for one
    /// item inside an expanded saved outfit (Android PR
    /// #1149 resolveSavedOutfitItemActions). Layering follows
    /// WearableType.allowsMultipleLayers: false for mandatory
    /// body parts and Physics (slot 15), true otherwise.
    /// canTakeOffOrDetach is the gate for the primary
    /// take-off/detach action (mandatory parts stay worn).
    /// Removal is link-only (Android 285b678f): deleting a
    /// non-link original placed directly in an outfit folder
    /// would destroy the asset, so canRemoveFromOutfit
    /// requires the raw item to be AT_LINK (24), never the
    /// resolved target.
    static func resolveSavedOutfitItemActions(
        snapshot: InventorySnapshot,
        item: InventoryItemInfo,
        worn: [WornWearableInfo],
        wornAttachmentIds: Set<UUID>
    ) -> SavedOutfitItemActionState {
        let resolved = snapshot.resolveLinkedItem(item)
        let resolvedName = resolved.name.trimmingCharacters(
            in: .whitespacesAndNewlines
        ).isEmpty ? item.name : resolved.name
        let wornWearable = findWornWearable(
            snapshot: snapshot, item: item, worn: worn
        )
        let slot = wornWearable.flatMap {
            WearableResolutionPolicy.Slot.fromCode($0.slotCode)
        } ?? snapshot.resolveWearableSlot(item)
        let effectiveType = snapshot.effectiveAssetType(item)
        let isWearableItem = isWearable(snapshot: snapshot, item: item)
            || wornWearable != nil
        let isAttachmentItem = !isWearableItem
            && isAttachableObject(snapshot: snapshot, item: item)
        let isWorn: Bool
        if isWearableItem {
            isWorn = wornWearable != nil
        } else if isAttachmentItem {
            isWorn = isItemAttached(
                snapshot: snapshot, item: item,
                wornAttachmentIds: wornAttachmentIds
            )
        } else {
            isWorn = false
        }
        let isMandatory = (slot?.isBodyPart ?? false)
            || (isWearableItem && slot == nil
                && effectiveType == assetBodyPart)
        let supportsLayering: Bool
        if isAttachmentItem {
            supportsLayering = true
        } else if isWearableItem {
            if let slot {
                supportsLayering = !slot.isBodyPart && slot != .physics
            } else {
                supportsLayering = effectiveType != assetBodyPart
            }
        } else {
            supportsLayering = false
        }
        let primary: SavedOutfitItemPrimaryAction
        if !isWearableItem && !isAttachmentItem {
            primary = .none
        } else if isWorn && isAttachmentItem {
            primary = .detach
        } else if isWorn {
            primary = .takeOff
        } else if supportsLayering {
            primary = .add
        } else {
            primary = .wear
        }
        return SavedOutfitItemActionState(
            resolvedName: resolvedName,
            typeLabel: outfitContentLabel(snapshot: snapshot, item: item),
            isWorn: isWorn,
            isAttachment: isAttachmentItem,
            isWearable: isWearableItem,
            isMandatoryBodyPart: isMandatory,
            supportsLayering: supportsLayering,
            primaryAction: primary,
            canAdd: (isWearableItem || isAttachmentItem)
                && supportsLayering,
            canWearReplace: (isWearableItem || isAttachmentItem)
                && (!isWorn || supportsLayering),
            canTakeOffOrDetach: isWorn && !isMandatory
                && (isWearableItem || isAttachmentItem),
            canRemoveFromOutfit: item.assetType == assetLink
        )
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

/// Library outfit copy contract (Android 1aa7509a, mirror
/// cycle 795): wearing a Library outfit first copies it into
/// a new personal folder under My Outfits typed `FT_OUTFIT`
/// (47). If materialising that copy fails outright, the
/// just-created destination is rolled back -- purge, then
/// remove -- best-effort: a purge failure still attempts the
/// removal, and neither rollback failure replaces the
/// original copy failure shown to the user. A partial copy
/// that succeeds keeps the destination (no rollback), and a
/// copy into a pre-existing folder is never rolled back.
/// Cancellation is not a copy failure and never rolls back
/// through this policy. iOS parameters: pure value policy for
/// the single-window touch shell; the session bridge owns
/// the actual AIS purge/remove execution and its lifecycle.
/// UNVERIFIED-ON-APPLE (no Xcode; Appetize owed).
enum LibraryOutfitCopyPolicy {
    /// Folder type for the personal destination folder.
    static let destinationFolderType =
        OutfitsPresentationLogic.outfitFolderType

    enum RollbackStep: Equatable {
        case purgeDestination
        case removeDestination
    }

    /// Ordered rollback steps for a finished copy attempt.
    /// Non-empty only when this attempt created the
    /// destination folder and materialising failed outright
    /// (`failureMessage` non-nil); success, partial success,
    /// and pre-existing destinations all keep the folder.
    static func rollbackSteps(
        createdDestinationId: UUID?,
        failureMessage: String?
    ) -> [RollbackStep] {
        guard createdDestinationId != nil, failureMessage != nil else {
            return []
        }
        return [.purgeDestination, .removeDestination]
    }

    /// The failure the user sees after rollback: always the
    /// original copy failure, whatever purge/remove did.
    static func reportedFailure(
        originalFailure: String,
        purgeSucceeded: Bool,
        removeSucceeded: Bool
    ) -> String {
        _ = purgeSucceeded
        _ = removeSucceeded
        return originalFailure
    }
}

// MARK: - OutfitUpdatingFolderStatusLabels (session 1725)

/// Android 6a13428b: the outfit busy loaders announce
/// the name-specific localized
/// outfits_updating_folder_status ("Updating {name}…",
/// x11) as their polite status instead of hardcoded
/// English, and the syncing row reuses its localized
/// syncing string. iOS has no per-folder busy loader
/// yet -- OutfitsView's toolbar spinner is global
/// (controller.isBusy, no folder name) and already
/// announces the localized generic updatingOutfit, and
/// the syncing outcome already resolves the localized
/// syncInProgress -- so this seam carries the named
/// status for the per-folder loader when it lands,
/// resolved in the in-app locale. Blank, raw-key,
/// placeholder-less, or control-character catalog
/// values degrade to English.
struct OutfitUpdatingFolderStatusLabels: Equatable {
    var updatingTemplate = "Updating {name}…"

    static let english = OutfitUpdatingFolderStatusLabels()

    static func localized(
        in locale: Locale
    ) -> OutfitUpdatingFolderStatusLabels {
        resolve { $0.localized(in: locale) }
    }

    static func resolve(
        localized: (L10nKey) -> String
    ) -> OutfitUpdatingFolderStatusLabels {
        OutfitUpdatingFolderStatusLabels(
            updatingTemplate: template(
                localized(
                    L10n.Shell.Outfits.updatingFolderStatus
                )
            ) ?? english.updatingTemplate
        )
    }

    func status(folderName: String) -> String {
        updatingTemplate.replacingOccurrences(
            of: "{name}", with: folderName
        )
    }

    private static func template(
        _ value: String
    ) -> String? {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty,
              trimmed != L10n.Shell.Outfits
                  .updatingFolderStatus.rawValue,
              trimmed != "outfits_updating_folder_status",
              trimmed.components(
                  separatedBy: "{name}"
              ).count == 2,
              !trimmed.contains("%"),
              !trimmed.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters
                      .contains($0)
              })
        else { return nil }
        return trimmed
    }
}

// MARK: - Persona-switch typed failures (mirror c1091)

// Android 425aa110 localizes controller errors: persona
// switch failures stop being hardcoded English strings
// and become a typed PersonaSwitchFailure whose UI text
// is a string resource, except a non-blank caller detail
// which passes through verbatim. iOS had no roleplay
// persona seam at all (code search 0). This lands the
// typed value + stable localization keys + Android
// English fallbacks verbatim; host wiring (persona
// switch coordinator, xcstrings entries for the keys,
// touch sheet notice) is owed. Pure value policy: no
// lifecycle/safe-area surface. UNVERIFIED-ON-APPLE.

/// Typed persona-switch failure (Android 425aa110).
enum PersonaSwitchFailure: Equatable, Sendable {
    case aoSetNotFound(label: String)
    case titlerZeroChannel
    case titlerNotConnected
    case titlerCommandFailed(detail: String?)
    case outfitNotConnected
    case outfitEquipFailed(detail: String?)

    /// Non-blank caller detail, verbatim (Android
    /// takeIf { isNotBlank } then DynamicString).
    private var dynamicDetail: String? {
        switch self {
        case .titlerCommandFailed(let detail),
             .outfitEquipFailed(let detail):
            guard let detail,
                  !detail.trimmingCharacters(
                      in: .whitespacesAndNewlines
                  ).isEmpty
            else { return nil }
            return detail
        default:
            return nil
        }
    }

    /// Stable catalog key, nil when dynamic detail wins.
    var localizationKey: String? {
        if dynamicDetail != nil { return nil }
        switch self {
        case .aoSetNotFound:
            return "roleplay.persona_switch.error.ao_not_found"
        case .titlerZeroChannel:
            return "roleplay.persona_switch.error.titler_zero_channel"
        case .titlerNotConnected:
            return "roleplay.persona_switch.error.titler_not_connected"
        case .titlerCommandFailed:
            return "roleplay.persona_switch.error.titler_failed"
        case .outfitNotConnected:
            return "roleplay.persona_switch.error.outfit_not_connected"
        case .outfitEquipFailed:
            return "roleplay.persona_switch.error.outfit_failed"
        }
    }

    /// Android fallbackText verbatim (AO label inlined).
    var englishFallback: String {
        if let dynamicDetail { return dynamicDetail }
        switch self {
        case .aoSetNotFound(let label):
            return "AO set \"\(label)\" not found"
        case .titlerZeroChannel:
            return "Titler command must use a non-zero channel"
        case .titlerNotConnected:
            return "Not connected to send titler command"
        case .titlerCommandFailed:
            return "Titler command failed"
        case .outfitNotConnected:
            return "Not connected to wear outfit"
        case .outfitEquipFailed:
            return "Failed to wear outfit"
        }
    }

    /// Resolve via host localize(key, englishFallback).
    /// Blank / raw-key / control-char results degrade to
    /// English; the AO template must carry {name} once.
    func message(
        localize: (String, String) -> String
    ) -> String {
        guard let key = localizationKey else {
            return englishFallback
        }
        let raw = localize(key, englishFallback)
        let trimmed = raw.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty, trimmed != key,
              !trimmed.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0)
              })
        else { return englishFallback }
        if case .aoSetNotFound(let label) = self {
            guard trimmed.components(
                separatedBy: "{name}"
            ).count == 2 else { return englishFallback }
            return trimmed.replacingOccurrences(
                of: "{name}", with: label
            )
        }
        return trimmed
    }
}
