// Linkpoint for iOS — wearable type/slot resolution contract
// (mirror cycle 420, STAGED).
//
// Swift translation of Android d963979582da3db4f4eee7eecc40802a5ce8138e
// "refactor(viewer): improve wearable resolution and texture
// uploads" (parent 5959400e), wearable part only: core
// ViewerSession.kt +174/-46, PLUS the d5c1e82bdc7207393cae339f
// 0ab0c719db3843a9 reconciliation delta (PR #78 merge, Viewer-
// Session.kt +19/-7; applied s1015, cycle-421 catch-up item 1),
// plus the Models.kt helpers it calls
// (InventoryState.resolveItem/linkTargetId/effectiveAssetType/
// resolveWearableType, WearableType). Read exactly via PAT route.
// Texture-upload files and the teleport-history hunks in the same
// commit are NOT this cycle. Landing BLOCKED on s896 flag —
// staged only, not landed to Kaleaon/Linkpoint-Apple. No Xcode
// here — Apple proof pending, UNVERIFIED-ON-APPLE.
//
// iOS parameters: Swift/SwiftUI, touch, single-window phone/
// tablet, safe areas owned by shell, strict lifecycle. Pure
// value-type policy: no SwiftUI/UIKit/network. Shell binds live
// inventory + worn map (single source) and executes the returned
// decisions (notices, RLVa, packets) — none invented here.

import Foundation

public enum WearableResolutionPolicy {
    static let assetClothing = 5
    static let assetObject = 6
    static let assetBodyPart = 13
    static let assetLink = 24 // AT_LINK
    static let assetLinkFolder = 25 // AT_LINK_FOLDER
    static let assetMesh = 49
    static let invTypeWearable = 18
    static let outfitAttachPoint = 0x80 // wearOutfit; was 0

    public enum Slot: Int, CaseIterable, Equatable, Sendable {
        case shape = 0, skin, hair, eyes, shirt, pants, shoes
        case socks, jacket, gloves, undershirt, underpants
        case skirt, alpha, tattoo, physics, universal

        public var code: Int { rawValue }
        public var label: String {
            switch self {
            case .shape: return "Shape"
            case .skin: return "Skin"
            case .hair: return "Hair"
            case .eyes: return "Eyes"
            case .shirt: return "Shirt"
            case .pants: return "Pants"
            case .shoes: return "Shoes"
            case .socks: return "Socks"
            case .jacket: return "Jacket"
            case .gloves: return "Gloves"
            case .undershirt: return "Undershirt"
            case .underpants: return "Underpants"
            case .skirt: return "Skirt"
            case .alpha: return "Alpha Mask"
            case .tattoo: return "Tattoo"
            case .physics: return "Physics"
            case .universal: return "Universal BoM"
            }
        }

        public var labelKey: L10nKey {
            switch self {
            case .shape: return L10n.Shell.Typed.WearableSlot.shape
            case .skin: return L10n.Shell.Typed.WearableSlot.skin
            case .hair: return L10n.Shell.Typed.WearableSlot.hair
            case .eyes: return L10n.Shell.Typed.WearableSlot.eyes
            case .shirt: return L10n.Shell.Typed.WearableSlot.shirt
            case .pants: return L10n.Shell.Typed.WearableSlot.pants
            case .shoes: return L10n.Shell.Typed.WearableSlot.shoes
            case .socks: return L10n.Shell.Typed.WearableSlot.socks
            case .jacket: return L10n.Shell.Typed.WearableSlot.jacket
            case .gloves: return L10n.Shell.Typed.WearableSlot.gloves
            case .undershirt: return L10n.Shell.Typed.WearableSlot.undershirt
            case .underpants: return L10n.Shell.Typed.WearableSlot.underpants
            case .skirt: return L10n.Shell.Typed.WearableSlot.skirt
            case .alpha: return L10n.Shell.Typed.WearableSlot.alpha
            case .tattoo: return L10n.Shell.Typed.WearableSlot.tattoo
            case .physics: return L10n.Shell.Typed.WearableSlot.physics
            case .universal: return L10n.Shell.Typed.WearableSlot.universal
            }
        }

        // SHAPE/SKIN/HAIR/EYES only (codes 0...3).
        public var isBodyPart: Bool { code <= 3 }
        public var isBomLayer: Bool {
            self == .alpha || self == .tattoo || self == .universal
        }

        public static func fromCode(_ code: Int) -> Slot? {
            Slot(rawValue: code)
        }

        // Kotlin name.lowercase() for RLVa layer names.
        public var rlvaLayerName: String {
            String(describing: self).lowercased()
        }
    }

    public struct Item: Equatable, Sendable {
        public var id: UUID
        public var name: String
        public var assetType: Int
        public var invType: Int
        public var description: String
        public var assetId: UUID?
        public var flags: Int

        public init(
            id: UUID,
            name: String = "",
            assetType: Int,
            invType: Int = 0,
            description: String = "",
            assetId: UUID? = nil,
            flags: Int = 0
        ) {
            self.id = id
            self.name = name
            self.assetType = assetType
            self.invType = invType
            self.description = description
            self.assetId = assetId
            self.flags = flags
        }

        public var isLink: Bool { assetType == 24 || assetType == 25 }
        // Models.kt InventoryItem.wearableType: NO body-part guard.
        public var wearableType: Slot? {
            (assetType == 5 || assetType == 13)
                ? Slot.fromCode(flags & 0xFF) : nil
        }
    }

    struct Worn: Equatable {
        var slot: Slot
        var itemId: UUID
        var assetId: UUID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))
        var name: String = ""
        var isMandatoryBodyPart: Bool { slot.isBodyPart }
    }

    // Flattened loaded inventory; order = first-match order.
    public struct Inventory: Equatable, Sendable {
        public var items: [Item] {
            didSet {
                itemsById = Self.buildIndex(for: items)
            }
        }

        private var itemsById: [UUID: Item]

        public init(items: [Item] = []) {
            self.items = items
            itemsById = Self.buildIndex(for: items)
        }

        /// Direct single-pass initializer for callers that already built
        /// `items` and its first-match `itemsById` index together.
        init(items: [Item], preindexedById itemsById: [UUID: Item]) {
            self.items = items
            self.itemsById = itemsById
        }

        public static func == (lhs: Inventory, rhs: Inventory) -> Bool {
            lhs.items == rhs.items
        }

        private static func buildIndex(for items: [Item]) -> [UUID: Item] {
            var index: [UUID: Item] = [:]
            index.reserveCapacity(items.count)
            for item in items where index[item.id] == nil {
                index[item.id] = item
            }
            return index
        }

        public func findItem(_ id: UUID) -> Item? {
            itemsById[id]
        }

        // Follow AT_LINK chain while target loaded; cycle-safe
        // via visited ids. Missing target: stop AT the link.
        public func resolveItem(_ item: Item) -> Item {
            var cur = item
            var visited = Set<UUID>()
            while cur.assetType == 24 && visited.insert(cur.id).inserted {
                guard let targetId = cur.assetId,
                      let next = findItem(targetId) else { break }
                cur = next
            }
            return cur
        }

        // Like resolveItem but a missing target still yields its
        // id; a link with no assetId yields its own id.
        public func linkTargetId(_ item: Item) -> UUID {
            var cur = item
            var visited = Set<UUID>()
            while cur.assetType == 24 && visited.insert(cur.id).inserted {
                guard let targetId = cur.assetId else { break }
                guard let next = findItem(targetId) else {
                    return targetId
                }
                cur = next
            }
            return cur.id
        }

        // Resolved non-link type wins; unresolved link falls
        // back to invType mapping (exact Android table).
        public func effectiveAssetType(_ item: Item) -> Int {
            let resolved = resolveItem(item)
            if resolved.assetType != 24 { return resolved.assetType }
            switch resolved.invType {
            case 0, 15: return 0
            case 1: return 1
            case 2: return 2
            case 3: return 3
            case 6, 17: return 6
            case 7: return 7
            case 10: return 10
            case 18:
                // PR #144 (cycle 476): code 0 IS Shape, a body
                // part -> 13. The old code != 0 exclusion made
                // unloaded shape links classify as clothing.
                let code = resolved.flags & 0xFF
                let wt = Slot.fromCode(code)
                return wt?.isBodyPart == true ? 13 : 5
            case 19: return 20
            case 20: return 21
            case 22: return 49
            case 25: return 56
            case 26: return 57
            default: return resolved.assetType // 24
            }
        }

        // Models.kt InventoryState.resolveWearableType, PR #144
        // form (cycle 476): guarded by asset type — body-part
        // asset with non-body/invalid code -> SHAPE; clothing
        // with body/invalid code (incl. flags 0) -> SHIRT, so
        // clothing never overwrites SHAPE; unresolved wearable
        // link code 0...16 (SHAPE 0 included, was 1...16).
        public func resolveWearableType(_ item: Item) -> Slot? {
            let resolved = resolveItem(item)
            switch resolved.assetType {
            case 13:
                if let s = Slot.fromCode(resolved.flags & 0xFF),
                   s.isBodyPart { return s }
                return .shape
            case 5:
                if let s = Slot.fromCode(resolved.flags & 0xFF),
                   !s.isBodyPart { return s }
                return .shirt
            case 24:
                guard resolved.invType == 18 else { return nil }
                let code = resolved.flags & 0xFF
                return (0 ... 16).contains(code)
                    ? Slot.fromCode(code) : nil
            default:
                return nil
            }
        }
    }

    // ViewerSession.resolveWearableType, PR #144 form (cycle
    // 476): delegates to resolveWearableSlot — one resolver,
    // no divergent session/state pair.
    static func sessionResolveWearableType(
        _ item: Item, inventory: Inventory, worn: [Worn] = []
    ) -> Slot? {
        resolveWearableSlot(item, inventory: inventory, worn: worn)
    }

    // resolveWearableSlot, PR #144 form — order is the contract:
    // 1. live worn entry matching item.id OR link target id
    //    (first match; Android iterates map values — shell
    //    must pass a deterministically ordered array, gap).
    // 2. InventoryState.resolveWearableType (guarded 13/5,
    //    unresolved link code 0...16 incl. SHAPE).
    static func resolveWearableSlot(
        _ item: Item, inventory: Inventory, worn: [Worn]
    ) -> Slot? {
        let targetId = inventory.linkTargetId(item)
        if let hit = worn.first(where: {
            $0.itemId == item.id || $0.itemId == targetId
        }) { return hit.slot }
        return inventory.resolveWearableType(item)
    }

    static func isWearableItem(
        _ item: Item, inventory: Inventory, worn: [Worn]
    ) -> Bool {
        let eff = inventory.effectiveAssetType(item)
        if eff == 5 || eff == 13 { return true }
        let targetId = inventory.linkTargetId(item)
        return worn.contains {
            $0.itemId == item.id || $0.itemId == targetId
        }
    }

    static func isBodyPartItem(
        _ item: Item, inventory: Inventory, worn: [Worn]
    ) -> Bool {
        // PR #144 guarded resolver: clothing asset with a
        // body-part code resolves SHIRT (not body part); an
        // unloaded shape link (code 0) resolves SHAPE.
        if inventory.effectiveAssetType(item) == 13
            || inventory.resolveWearableType(item)?.isBodyPart == true {
            return true
        }
        let targetId = inventory.linkTargetId(item)
        return worn.contains {
            ($0.itemId == item.id || $0.itemId == targetId)
                && $0.slot.isBodyPart
        }
    }

    // COF / saved-outfit link invType: wearable effective
    // types link as 18, everything else keeps resolved invType.
    static func linkInvType(
        _ item: Item, inventory: Inventory
    ) -> Int {
        let eff = inventory.effectiveAssetType(item)
        return (eff == 5 || eff == 13)
            ? 18 : inventory.resolveItem(item).invType
    }

    enum OutfitClass: Equatable {
        case wearable(Slot)
        case attachment // effective 6 or 49, attach pt 0x80
        case ignored
    }

    // wearOutfit classification: slot wins over attachment.
    static func classifyOutfitItem(
        _ item: Item, inventory: Inventory, worn: [Worn]
    ) -> OutfitClass {
        if let slot = resolveWearableSlot(
            item, inventory: inventory, worn: worn
        ) {
            return .wearable(slot)
        }
        let eff = inventory.effectiveAssetType(item)
        return (eff == 6 || eff == 49) ? .attachment : .ignored
    }

    enum CofStaleDecision: Equatable {
        case staleLink // remove COF link only
        case keep // body part / carried over / other
        case detachAndStale // detach target, remove link
    }

    // wearOutfit(replace) COF sweep, exact branch order
    // (d5c1e82b: existing COF read from the same inventory
    // snapshot as the rest of the sweep — here, the single
    // `inventory` value passed in):
    // link-folder stale; body part NEVER stale; incoming
    // target carried over keeps its link; slot or clothing
    // stale; object/mesh detach+stale; else keep.
    static func cofStaleDecision(
        _ entry: Item, inventory: Inventory, worn: [Worn],
        incomingTargetIds: Set<UUID>
    ) -> CofStaleDecision {
        if entry.assetType == assetLinkFolder { return .staleLink }
        if isBodyPartItem(entry, inventory: inventory, worn: worn) {
            return .keep
        }
        let targetId = inventory.linkTargetId(entry)
        if incomingTargetIds.contains(targetId) { return .keep }
        let slot = resolveWearableSlot(
            entry, inventory: inventory, worn: worn
        )
        let eff = inventory.effectiveAssetType(entry)
        if slot != nil || eff == 5 { return .staleLink }
        if eff == 6 || eff == 49 { return .detachAndStale }
        return .keep
    }

    // Applied-wearable bookkeeping: replacing a different
    // item marks prev removed; re-applying same target
    // un-marks it. Worn record uses target id + resolved
    // asset/name (blank name -> slot label).
    static func appliedWorn(
        slot: Slot, item: Item, inventory: Inventory
    ) -> Worn {
        let resolved = inventory.resolveItem(item)
        // d5c1e82b: a still-unresolved AT_LINK records the null
        // UUID, never the link's own assetId (its target id).
        let nullId = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))
        return Worn(
            slot: slot,
            itemId: inventory.linkTargetId(item),
            assetId: resolved.assetType == assetLink
                ? nullId : (resolved.assetId ?? nullId),
            name: isBlank(resolved.name) ? slot.label : resolved.name
        )
    }

    enum TakeOffRoute: Equatable {
        // d5c1e82b pre-refusal: mandatory body part, emit the
        // notice and return false before any take-off/detach.
        case refuseBodyPart(notice: String)
        case wearableTryTargetOnly
        case wearableTryTargetThenItem
        case detachTarget
    }

    // takeOffOrDetachItem (d5c1e82b form): body-part refusal
    // first (slot from resolveWearableSlot); wearable ->
    // takeOffWearableItem(targetId), and only if that fails
    // AND item.id != targetId, takeOffWearableItem(item.id)
    // (no double attempt on the same id); else detach target.
    static func takeOffRoute(
        _ item: Item, inventory: Inventory, worn: [Worn]
    ) -> TakeOffRoute {
        if isBodyPartItem(item, inventory: inventory, worn: worn) {
            let slot = resolveWearableSlot(
                item, inventory: inventory, worn: worn
            )
            return .refuseBodyPart(
                notice: bodyPartRemovalNotice(slot: slot)
            )
        }
        guard isWearableItem(
            item, inventory: inventory, worn: worn
        ) else {
            return .detachTarget
        }
        return item.id == inventory.linkTargetId(item)
            ? .wearableTryTargetOnly : .wearableTryTargetThenItem
    }

    // takeOffWearableItem body-part refusal notice, exact text
    // (slot label, or "Body part" when slot unresolved).
    static func bodyPartRemovalNotice(slot: Slot?) -> String {
        "Cannot remove required body part "
            + "(\(slot?.label ?? "Body part")) without a replacement"
    }

    static func rlvaRemovalNotice(slot: Slot) -> String {
        "Removing \(slot.label) is restricted by RLVa"
    }

    // attachInventoryItem: effective type OF THE RESOLVED item
    // 5/13 -> wear(resolved); else rez target id at given pt.
    enum AttachRoute: Equatable {
        case wearResolved
        case rezTarget
    }

    static func attachRoute(
        _ item: Item, inventory: Inventory
    ) -> AttachRoute {
        let resolved = inventory.resolveItem(item)
        let eff = inventory.effectiveAssetType(resolved)
        return (eff == 5 || eff == 13) ? .wearResolved : .rezTarget
    }

    // Kotlin ifBlank: empty or whitespace-only.
    static func isBlank(_ s: String) -> Bool {
        s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    struct SavedOutfitLink: Equatable {
        var targetId: UUID
        var invType: Int
        var name: String
        var description: String
    }

    // saveOutfit link plan: COF entries first (skip link
    // folders, dedupe by target id, resolved name falling
    // back to entry name only when resolved name blank),
    // then worn entries not already linked (skip null id,
    // invType 18, label = worn name, else resolved name —
    // even if blank — else slot label). Count = links sent.
    // Descriptions via WearableLayerOrderPlanner (Android
    // OutfitLinkPlanner, s2137): desired @<type><layer>
    // from worn order wins, then a valid COF token, then
    // the resolved description.
    static func savedOutfitLinks(
        cofItems: [Item], worn: [Worn], inventory: Inventory
    ) -> [SavedOutfitLink] {
        var targetIdsBySlot: [(slot: Slot, targetIds: [UUID])] = []
        for entry in worn {
            if let index = targetIdsBySlot.firstIndex(
                where: { $0.slot == entry.slot }
            ) {
                targetIdsBySlot[index].targetIds.append(entry.itemId)
            } else {
                targetIdsBySlot.append(
                    (slot: entry.slot, targetIds: [entry.itemId]))
            }
        }
        let desiredDescriptions = WearableLayerOrderPlanner
            .plan(targetIdsBySlot: targetIdsBySlot)
            .descriptionsByTargetId
        var seen = Set<UUID>()
        var links: [SavedOutfitLink] = []
        for item in cofItems {
            if item.assetType == assetLinkFolder { continue }
            let targetId = inventory.linkTargetId(item)
            if !seen.insert(targetId).inserted { continue }
            let resolved = inventory.resolveItem(item)
            links.append(SavedOutfitLink(
                targetId: targetId,
                invType: linkInvType(item, inventory: inventory),
                name: isBlank(resolved.name) ? item.name : resolved.name,
                description: WearableLayerOrderPlanner
                    .resolveLinkDescription(
                        slot: resolveWearableSlot(
                            item, inventory: inventory, worn: worn),
                        targetId: targetId,
                        desiredDescriptions: desiredDescriptions,
                        cofLinkDescription: item.description,
                        fallbackDescription: resolved.description)
            ))
        }
        let nullId = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))
        for entry in worn {
            if entry.itemId == nullId { continue }
            if !seen.insert(entry.itemId).inserted { continue }
            let resolved = inventory.findItem(entry.itemId)
            let label = !isBlank(entry.name)
                ? entry.name : (resolved?.name ?? entry.slot.label)
            links.append(SavedOutfitLink(
                targetId: entry.itemId, invType: 18, name: label,
                description: WearableLayerOrderPlanner
                    .resolveLinkDescription(
                        slot: entry.slot,
                        targetId: entry.itemId,
                        desiredDescriptions: desiredDescriptions,
                        fallbackDescription: resolved?.description ?? "")
            ))
        }
        return links
    }

    // Worn-order reconciliation against COF layer tokens
    // via WearableLayerOrderPlanner.reconcileWithCof
    // (Android reconcileWithCof, mirror cycle 1196): worn
    // entries group by slot in first-appearance order,
    // stackable slots stably sort by their COF
    // `@<type><layer>` token (missing token last, relative
    // order kept), non-stackable slots untouched, then
    // flatten in slot order. Link-folder COF entries and
    // null targets are skipped by the planner; a later
    // valid token overwrites an earlier one, a later
    // invalid description does not.
    static func reconciledWorn(
        worn: [Worn], cofItems: [Item],
        inventory: Inventory
    ) -> [Worn] {
        var grouped: [WearableSlotLayers<Worn>] = []
        for entry in worn {
            if let index = grouped.firstIndex(
                where: { $0.slot == entry.slot }
            ) {
                grouped[index].layers.append(entry)
            } else {
                grouped.append(WearableSlotLayers(
                    slot: entry.slot, layers: [entry]))
            }
        }
        let reconciled = WearableLayerOrderPlanner
            .reconcileWithCof(
                wornWearables: grouped,
                cofItems: cofItems,
                assetTypeOf: { $0.assetType },
                descriptionOf: { $0.description },
                resolveTargetId: {
                    inventory.linkTargetId($0)
                },
                itemIdOf: { $0.itemId })
        return reconciled.flatMap(\.layers)
    }

    // Post-replacement worn order via
    // WearableLayerOrderPlanner.planReplacement (Android
    // planReplacement call sites: wearable copy save and
    // try-on remediation, mirror cycle 1197): worn entries
    // group by slot in first-appearance order, the planner
    // swaps `newWorn` into the replaced layer's exact stack
    // index (stackable slot), collapses a non-stackable or
    // empty slot to the single new entry, or appends after
    // dropping any existing entry with the new item id when
    // the replaced id is absent/nil; a slot not yet present
    // is appended last. Flattened in slot order, matching
    // reconciledWorn. The live wornBySlot map is
    // single-entry per slot, so this is the policy seam
    // stacked worn lists replace through; no live state
    // shape was invented.
    static func replacementWorn(
        worn: [Worn], newWorn: Worn,
        replacedItemId: UUID?
    ) -> [Worn] {
        var grouped: [WearableSlotLayers<Worn>] = []
        for entry in worn {
            if let index = grouped.firstIndex(
                where: { $0.slot == entry.slot }
            ) {
                grouped[index].layers.append(entry)
            } else {
                grouped.append(WearableSlotLayers(
                    slot: entry.slot, layers: [entry]))
            }
        }
        let planned = WearableLayerOrderPlanner
            .planReplacement(
                currentWearables: grouped,
                slot: newWorn.slot,
                newWorn: newWorn,
                replacedItemId: replacedItemId,
                itemIdOf: { $0.itemId })
        return planned.flatMap(\.layers)
    }
}
