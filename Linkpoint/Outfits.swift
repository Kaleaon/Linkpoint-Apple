// Linkpoint for iOS — avatar outfits & worn wearables presentation model.
//
// Pure-Swift data structures and presentation rules for `OutfitsView`.
// Kept free of UIKit and `linkpoint_base` imports so `Package.swift`
// compiles and unit-tests it directly on macOS as part of `LinkpointCore`.

import Foundation

/// One worn avatar wearable bridged from `ViewerSession.wornWearables`
/// (`AgentWearablesUpdate`, Low 382).
struct WornWearableInfo: Identifiable, Equatable, Hashable {
    /// Wearable slot code (`WT_SHAPE = 0` .. `WT_UNIVERSAL = 16`).
    let slotCode: Int
    /// Human-readable slot name (e.g., "Shape", "Shirt", "Tattoo").
    let slotLabel: String
    let itemId: UUID
    let assetId: UUID?
    let name: String
    let isBodyPart: Bool
    /// Mandatory body parts (Shape=0, Skin=1, Hair=2, Eyes=3) cannot be
    /// taken off without wearing a replacement.
    let isMandatoryBodyPart: Bool

    var id: Int { slotCode }

    /// Display name for the row, falling back to the slot label when the
    /// inventory item has not yet been fetched.
    var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? slotLabel : trimmed
    }

    /// Whether the user may take off this wearable directly.
    var canTakeOff: Bool { !isMandatoryBodyPart }
}

/// One worn attachment derived from the Current Outfit Folder (`FT_CURRENT_OUTFIT = 46`).
struct OutfitAttachmentInfo: Identifiable, Equatable, Hashable {
    /// Deduplication key (target asset/item UUID when available, else the COF item UUID).
    let id: UUID
    /// Inventory item UUID passed to `SessionBridge.detachInventoryItem(itemId:)`.
    let itemId: UUID
    let name: String
    let assetType: Int
}

/// Pure, testable rules for grouping worn wearables, listing COF attachments,
/// locating saved outfits under My Outfits, and enforcing mandatory body-part
/// removal guards.
enum OutfitsPresentationLogic {
    /// `FT_CURRENT_OUTFIT` (`Current Outfit` system folder).
    static let currentOutfitFolderType = 46
    /// `FT_OUTFIT` (a saved outfit folder under My Outfits;
    /// Android 1aa7509a, mirror cycle 795). Library outfit
    /// copies create their personal destination with this
    /// type, never the generic folder type.
    static let outfitFolderType = 47
    /// `FT_MY_OUTFITS` (`My Outfits` system folder).
    static let myOutfitsFolderType = 48
    /// `AT_OBJECT` / `AT_MESH` attachment asset types.
    static let assetObject = 6
    static let assetMesh = 49
    /// `AT_LINK` inventory link asset type.
    static let assetLink = 24
    /// Mandatory body-part slot codes: Shape (0), Skin (1), Hair (2), Eyes (3).
    static let mandatoryBodyPartCodes: Set<Int> = [0, 1, 2, 3]

    /// True when [slotCode] is one of the four mandatory body-part slots.
    static func isMandatoryBodyPart(slotCode: Int) -> Bool {
        mandatoryBodyPartCodes.contains(slotCode)
    }

    /// Explanation shown when a user cannot remove a mandatory body part.
    static func mandatoryRemovalMessage(for wearable: WornWearableInfo) -> String {
        "\(wearable.slotLabel) is a required body part. Wear another \(wearable.slotLabel.lowercased()) to replace it."
    }

    /// Body parts sorted in canonical slot order (Shape, Skin, Hair, Eyes).
    static func bodyParts(from worn: [WornWearableInfo]) -> [WornWearableInfo] {
        worn
            .filter { $0.isBodyPart }
            .sorted { $0.slotCode < $1.slotCode }
    }

    /// Non-body-part clothing and Bakes-on-Mesh layers sorted in slot order.
    static func clothingAndLayers(from worn: [WornWearableInfo]) -> [WornWearableInfo] {
        worn
            .filter { !$0.isBodyPart }
            .sorted { $0.slotCode < $1.slotCode }
    }

    /// Locates the Current Outfit Folder (`typeDefault == 46`).
    static func currentOutfitFolderId(in snapshot: InventorySnapshot) -> UUID? {
        snapshot.folders.values
            .first(where: { $0.typeDefault == currentOutfitFolderType })?
            .id
    }

    /// Locates the My Outfits folder (`typeDefault == 48`).
    static func myOutfitsFolderId(in snapshot: InventorySnapshot) -> UUID? {
        snapshot.folders.values
            .first(where: { $0.typeDefault == myOutfitsFolderType })?
            .id
    }

    /// True when [folder] is a typed saved-outfit folder
    /// (`FT_OUTFIT`, 47). Legacy untyped folders under My
    /// Outfits still list in `savedOutfits` below; this only
    /// identifies the typed kind, it does not filter them out.
    static func isOutfitFolder(_ folder: InventoryFolderInfo) -> Bool {
        folder.typeDefault == outfitFolderType
    }

    /// Saved outfit folders directly under My Outfits, sorted case-insensitively.
    static func savedOutfits(in snapshot: InventorySnapshot) -> [InventoryFolderInfo] {
        guard let outfitsRoot = myOutfitsFolderId(in: snapshot) else { return [] }
        return snapshot.children(of: outfitsRoot)
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Deduplicated attachments currently linked in the Current Outfit Folder.
    /// Includes `AT_OBJECT` (6), `AT_MESH` (49), and `AT_LINK` (24) entries whose
    /// resolved target is an object or mesh.
    static func wornAttachments(in snapshot: InventorySnapshot) -> [OutfitAttachmentInfo] {
        guard let cofId = currentOutfitFolderId(in: snapshot),
              let cofItems = snapshot.items[cofId] else {
            return []
        }

        // Index all known inventory items so COF links can resolve their target assetType.
        var byId: [UUID: InventoryItemInfo] = [:]
        for list in snapshot.items.values {
            for item in list {
                byId[item.id] = item
            }
        }

        var seenKeys: Set<UUID> = []
        var result: [OutfitAttachmentInfo] = []

        for entry in cofItems {
            let resolved: InventoryItemInfo
            if entry.assetType == assetLink, let targetId = entry.assetId, let target = byId[targetId] {
                resolved = target
            } else {
                resolved = entry
            }

            guard resolved.assetType == assetObject || resolved.assetType == assetMesh else {
                continue
            }

            let dedupKey = resolved.id
            guard seenKeys.insert(dedupKey).inserted else { continue }

            result.append(OutfitAttachmentInfo(
                id: dedupKey,
                itemId: resolved.id,
                name: resolved.name.isEmpty ? entry.name : resolved.name,
                assetType: resolved.assetType
            ))
        }

        return result.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Total count of currently worn items (wearables + deduplicated COF attachments).
    static func currentlyWornTotal(
        wornWearables: [WornWearableInfo],
        attachments: [OutfitAttachmentInfo]
    ) -> Int {
        wornWearables.count + attachments.count
    }
}

/// Android 8477cc33: currently-worn wearable subtitle
/// (`outfits_worn_required_body_part` / `outfits_worn_layer`).
/// Mirrors Android's when: required body part wins, else
/// a multi-layer slot shows its 1-based layer, else the
/// bare slot label. The iOS worn row carries no layer
/// index yet (slot + Required chip + note), so this is
/// the seam that row binds when layers land; per-field
/// English degradation, English byte-identical.
enum WornWearableSubtitleLabels {
    static func subtitle(
        slotLabel: String,
        isRequiredBodyPart: Bool,
        layerCount: Int,
        layerIndex: Int,
        requiredTemplate: String,
        layerTemplate: String
    ) -> String {
        if isRequiredBodyPart {
            return fill(
                requiredTemplate,
                key: "outfits_worn_required_body_part",
                slotLabel: slotLabel,
                fallback: "\(slotLabel) \u{00B7} "
                    + "Required body part"
            )
        }
        if layerCount > 1 && layerIndex >= 0 {
            let filled = fill(
                layerTemplate,
                key: "outfits_worn_layer",
                slotLabel: slotLabel,
                fallback: "\(slotLabel) \u{00B7} "
                    + "Layer \(layerIndex + 1)"
            )
            return filled.replacingOccurrences(
                of: "%2$lld", with: "\(layerIndex + 1)"
            )
        }
        return slotLabel
    }

    static func subtitle(
        slotLabel: String,
        isRequiredBodyPart: Bool,
        layerCount: Int,
        layerIndex: Int,
        locale: Locale
    ) -> String {
        subtitle(
            slotLabel: slotLabel,
            isRequiredBodyPart: isRequiredBodyPart,
            layerCount: layerCount,
            layerIndex: layerIndex,
            requiredTemplate: L10n.Shell.Outfits
                .wornRequiredBodyPart.localized(in: locale),
            layerTemplate: L10n.Shell.Outfits
                .wornLayer.localized(in: locale)
        )
    }

    private static func fill(
        _ template: String, key: String,
        slotLabel: String, fallback: String
    ) -> String {
        let trimmed = template.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty, trimmed != key,
              trimmed.contains("%1$@") else {
            return fallback
        }
        return trimmed.replacingOccurrences(
            of: "%1$@", with: slotLabel
        )
    }
}
