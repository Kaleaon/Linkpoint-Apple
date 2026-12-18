// WearableLayerOrderCodec.swift — Pure-Swift codec for Second Life Current Outfit Folder
// `@<type_code><layer_index>` wearable layer ordering metadata (parity with Android
// `WearableLayerOrderCodec.kt`).

import Foundation

public extension WearableResolutionPolicy.Slot {
    /// True when multiple ordered wearables may be stacked in this slot simultaneously
    /// (clothing and Bakes on Mesh layers). Mandatory body parts (`shape`, `skin`,
    /// `hair`, `eyes`) and `physics` allow only one active item.
    var allowsMultipleLayers: Bool {
        !isBodyPart && self != .physics
    }
}

/// Parsed Second Life Current Outfit Folder (COF) wearable layer ordering metadata.
///
/// Second Life Server-Side Appearance (SSA) reads `@<type_code><layer_index>` descriptions on
/// stackable wearable `AT_LINK` items (e.g. `@400`, `@401` for Shirt layers 0 and 1; `@1400`,
/// `@1401` for Tattoo layers 0 and 1) to composite multi-layer wearables in deterministic
/// bottom-to-top order.
public struct WearableLayerOrder: Equatable, Hashable, Sendable {
    public let wearableType: WearableResolutionPolicy.Slot
    public let layerIndex: Int

    public init(wearableType: WearableResolutionPolicy.Slot, layerIndex: Int) {
        self.wearableType = wearableType
        self.layerIndex = layerIndex
    }
}

/// Shared codec for formatting and parsing Second Life `@<type_code><layer_index>` COF link
/// descriptions for stackable `WearableResolutionPolicy.Slot` values.
public enum WearableLayerOrderCodec {
    public static let orderPrefix = "@"
    public static let maxLayerIndex = 99

    /// Format a COF link description for `wearableType` at zero-based `layerIndex`, or return `nil`
    /// for non-stackable slots (body parts, Physics) or out-of-range indices.
    public static func format(
        wearableType: WearableResolutionPolicy.Slot,
        layerIndex: Int
    ) -> String? {
        guard wearableType.allowsMultipleLayers else { return nil }
        guard (0 ... maxLayerIndex).contains(layerIndex) else { return nil }
        let paddedLayer = layerIndex < 10 ? "0\(layerIndex)" : "\(layerIndex)"
        return "\(orderPrefix)\(wearableType.code)\(paddedLayer)"
    }

    /// Parse a Second Life `@<type_code><layer_index>` link description, returning `nil` if
    /// `description` does not match a valid wearable layer order token.
    public static func parse(_ description: String) -> WearableLayerOrder? {
        let trimmed = description.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix(orderPrefix) else { return nil }
        let digits = trimmed.dropFirst(orderPrefix.count)
        guard digits.count >= 3 else { return nil }
        for scalar in digits.unicodeScalars where !(scalar.value >= 48 && scalar.value <= 57) {
            return nil
        }
        let typeCodeStr = String(digits.dropLast(2))
        let layerIndexStr = String(digits.suffix(2))
        guard let typeCode = Int(typeCodeStr),
              let layerIndex = Int(layerIndexStr),
              let wearableType = WearableResolutionPolicy.Slot.fromCode(typeCode) else {
            return nil
        }
        return WearableLayerOrder(wearableType: wearableType, layerIndex: layerIndex)
    }

    /// Parse the zero-based layer index for `slot` from `description`, returning `nil` when
    /// `description` is not a valid ordering token for `slot`.
    public static func parseForSlot(
        _ description: String,
        slot: WearableResolutionPolicy.Slot
    ) -> Int? {
        guard slot.allowsMultipleLayers else { return nil }
        guard let parsed = parse(description) else { return nil }
        return parsed.wearableType == slot ? parsed.layerIndex : nil
    }

    /// Stably sort wearable entries within each stackable `WearableResolutionPolicy.Slot` by their
    /// parsed `@<type_code><layer_index>` link description while preserving relative order for
    /// entries without ordering metadata and leaving non-stackable slots untouched.
    public static func sortBySlotOrder<T>(
        _ entries: [T],
        slotOf: (T) -> WearableResolutionPolicy.Slot,
        descriptionOf: (T) -> String
    ) -> [T] {
        guard entries.count >= 2 else { return entries }
        var slotOrder: [WearableResolutionPolicy.Slot] = []
        var grouped: [WearableResolutionPolicy.Slot: [T]] = [:]
        for entry in entries {
            let slot = slotOf(entry)
            if grouped[slot] == nil {
                slotOrder.append(slot)
                grouped[slot] = [entry]
            } else {
                grouped[slot]?.append(entry)
            }
        }
        var result: [T] = []
        result.reserveCapacity(entries.count)
        for slot in slotOrder {
            guard let slotEntries = grouped[slot] else { continue }
            if !slot.allowsMultipleLayers || slotEntries.count < 2 {
                result.append(contentsOf: slotEntries)
            } else {
                let sorted = slotEntries.enumerated().sorted { lhs, rhs in
                    let leftOrder = parseForSlot(descriptionOf(lhs.element), slot: slot) ?? Int.max
                    let rightOrder = parseForSlot(descriptionOf(rhs.element), slot: slot) ?? Int.max
                    if leftOrder != rightOrder {
                        return leftOrder < rightOrder
                    }
                    return lhs.offset < rhs.offset
                }.map(\.element)
                result.append(contentsOf: sorted)
            }
        }
        return result
    }
}
