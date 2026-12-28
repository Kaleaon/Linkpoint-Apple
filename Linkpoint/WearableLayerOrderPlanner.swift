// WearableLayerOrderPlanner.swift — Pure-Swift planner for
// Second Life stacked wearable layer ordering (parity with
// Android `WearableLayerOrderPlanner.kt`, appearance
// layer-order audit, mirror cycle 1194).
//
// Android keeps worn wearables in a LinkedHashMap; Swift
// dictionaries are unordered, so slot order travels as an
// ordered array of `WearableSlotLayers` / slot-target pairs
// and is preserved exactly. Generic over the worn-entry and
// COF-entry types so the planner stays in the pure core
// without coupling to shell inventory types.

import Foundation

/// Planned `@<type_code><layer_index>` COF/outfit link
/// descriptions and ordered target item UUIDs per stackable
/// slot, in input slot order.
struct WearableLayerOrderPlan: Equatable {
    struct SlotTargets: Equatable {
        let slot: WearableResolutionPolicy.Slot
        let targetIds: [UUID]
    }

    let descriptionsByTargetId: [UUID: String]
    let orderedTargetIdsBySlot: [SlotTargets]
}

/// One slot's worn layers, bottom-to-top, in slot order.
struct WearableSlotLayers<Worn: Equatable>: Equatable {
    let slot: WearableResolutionPolicy.Slot
    var layers: [Worn]
}

/// Shared planner for Second Life stacked wearable layer
/// ordering across outfit saves, in-place outfit updates,
/// wearable copy saves, folder wear, and Current Outfit
/// Folder (COF) reconciliation.
enum WearableLayerOrderPlanner {
    static let nullUuid = UUID(
        uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))
    static let assetTypeLinkFolder = 25

    /// Build desired `@<type_code><layer_index>` link
    /// descriptions and per-slot ordered target UUIDs from
    /// worn target ids for all stackable slots.
    ///
    /// Non-stackable slots (body parts and Physics) are
    /// omitted because `WearableLayerOrderCodec.format`
    /// returns `nil` for them. Null target ids are dropped
    /// before layer indices are assigned; layers past the
    /// codec's max index keep their ordered id but get no
    /// description, matching Android.
    static func plan(
        targetIdsBySlot: [(
            slot: WearableResolutionPolicy.Slot,
            targetIds: [UUID]
        )]
    ) -> WearableLayerOrderPlan {
        var descriptionsByTargetId: [UUID: String] = [:]
        var orderedTargetIdsBySlot:
            [WearableLayerOrderPlan.SlotTargets] = []
        for (slot, targetIds) in targetIdsBySlot {
            guard slot.allowsMultipleLayers,
                  !targetIds.isEmpty else { continue }
            let validTargetIds = targetIds.filter {
                $0 != nullUuid
            }
            guard !validTargetIds.isEmpty else { continue }
            orderedTargetIdsBySlot.append(
                .init(slot: slot, targetIds: validTargetIds))
            for (layerIndex, targetId)
                in validTargetIds.enumerated() {
                if let description = WearableLayerOrderCodec
                    .format(
                        wearableType: slot,
                        layerIndex: layerIndex) {
                    descriptionsByTargetId[targetId] =
                        description
                }
            }
        }
        return WearableLayerOrderPlan(
            descriptionsByTargetId: descriptionsByTargetId,
            orderedTargetIdsBySlot: orderedTargetIdsBySlot)
    }

    /// Resolve the desired link description for an outfit
    /// or COF item.
    ///
    /// For stackable wearable slots, prefers the planned
    /// description in `desiredDescriptions`, falling back
    /// to a valid `@<type_code><layer_index>` token already
    /// present on `cofLinkDescription`, and finally
    /// `fallbackDescription`.
    ///
    /// For non-stackable wearables (body parts, Physics)
    /// and non-wearable items, preserves
    /// `fallbackDescription` unchanged.
    static func resolveLinkDescription(
        slot: WearableResolutionPolicy.Slot?,
        targetId: UUID,
        desiredDescriptions: [UUID: String],
        cofLinkDescription: String? = nil,
        fallbackDescription: String
    ) -> String {
        guard let slot, slot.allowsMultipleLayers else {
            return fallbackDescription
        }
        if let desired = desiredDescriptions[targetId] {
            return desired
        }
        if let cofLinkDescription,
           WearableLayerOrderCodec.parseForSlot(
               cofLinkDescription, slot: slot) != nil {
            return cofLinkDescription
        }
        return fallbackDescription
    }

    /// Compute the post-replacement worn wearables when
    /// replacing `replacedItemId` (or appending when not
    /// found) with `newWorn` in `slot`, preserving the
    /// replaced layer's exact stack index and the input
    /// slot order. A slot not yet present is appended.
    static func planReplacement<Worn: Equatable>(
        currentWearables: [WearableSlotLayers<Worn>],
        slot: WearableResolutionPolicy.Slot,
        newWorn: Worn,
        replacedItemId: UUID?,
        itemIdOf: (Worn) -> UUID
    ) -> [WearableSlotLayers<Worn>] {
        var updated = currentWearables
        let index = updated.firstIndex { $0.slot == slot }
        let latestLayers = index.map { updated[$0].layers }
            ?? []
        let nextLayers: [Worn]
        if !slot.allowsMultipleLayers
            || latestLayers.isEmpty {
            nextLayers = [newWorn]
        } else if let replacedItemId,
                  latestLayers.contains(where: {
                      itemIdOf($0) == replacedItemId
                  }) {
            nextLayers = latestLayers.map {
                itemIdOf($0) == replacedItemId ? newWorn : $0
            }
        } else {
            nextLayers = latestLayers.filter {
                itemIdOf($0) != itemIdOf(newWorn)
            } + [newWorn]
        }
        if let index {
            updated[index].layers = nextLayers
        } else {
            updated.append(
                WearableSlotLayers(
                    slot: slot, layers: nextLayers))
        }
        return updated
    }

    /// Stably sort stackable slots in `wornWearables`
    /// against `@<type_code><layer_index>` descriptions
    /// found in `cofItems`, leaving non-stackable slots
    /// and entries without COF ordering metadata in their
    /// relative order. Link-folder COF entries and null
    /// targets are skipped; a later valid token overwrites
    /// an earlier description, a later invalid one does
    /// not overwrite an existing entry.
    static func reconcileWithCof<Worn: Equatable, CofItem>(
        wornWearables: [WearableSlotLayers<Worn>],
        cofItems: [CofItem],
        assetTypeOf: (CofItem) -> Int,
        descriptionOf: (CofItem) -> String,
        resolveTargetId: (CofItem) -> UUID,
        itemIdOf: (Worn) -> UUID
    ) -> [WearableSlotLayers<Worn>] {
        guard !wornWearables.isEmpty, !cofItems.isEmpty
        else { return wornWearables }
        var cofDescriptionByTargetId: [UUID: String] = [:]
        for entry in cofItems {
            guard assetTypeOf(entry) != assetTypeLinkFolder
            else { continue }
            let targetId = resolveTargetId(entry)
            guard targetId != nullUuid else { continue }
            let description = descriptionOf(entry)
            if cofDescriptionByTargetId[targetId] == nil
                || WearableLayerOrderCodec
                    .parse(description) != nil {
                cofDescriptionByTargetId[targetId] =
                    description
            }
        }
        guard !cofDescriptionByTargetId.isEmpty else {
            return wornWearables
        }
        var changed = false
        let reconciled = wornWearables.map { slotLayers in
            guard slotLayers.slot.allowsMultipleLayers,
                  slotLayers.layers.count >= 2 else {
                return slotLayers
            }
            let sorted = WearableLayerOrderCodec
                .sortBySlotOrder(
                    slotLayers.layers,
                    slotOf: { _ in slotLayers.slot },
                    descriptionOf: { worn in
                        cofDescriptionByTargetId[
                            itemIdOf(worn)] ?? ""
                    })
            if sorted != slotLayers.layers {
                changed = true
            }
            return WearableSlotLayers(
                slot: slotLayers.slot, layers: sorted)
        }
        return changed ? reconciled : wornWearables
    }
}
