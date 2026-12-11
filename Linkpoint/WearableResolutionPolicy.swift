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

enum WearableResolutionPolicy {
    static let assetClothing = 5
    static let assetObject = 6
    static let assetBodyPart = 13
    static let assetLink = 24 // AT_LINK
    static let assetLinkFolder = 25 // AT_LINK_FOLDER
    static let assetMesh = 49
    static let invTypeWearable = 18
    static let outfitAttachPoint = 0x80 // wearOutfit; was 0

    enum Slot: Int, CaseIterable, Equatable {
        case shape = 0, skin, hair, eyes, shirt, pants, shoes
        case socks, jacket, gloves, undershirt, underpants
        case skirt, alpha, tattoo, physics, universal

        var code: Int { rawValue }
        var label: String {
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

        // SHAPE/SKIN/HAIR/EYES only (codes 0...3).
        var isBodyPart: Bool { code <= 3 }
        var isBomLayer: Bool {
            self == .alpha || self == .tattoo || self == .universal
        }

        static func fromCode(_ code: Int) -> Slot? {
            Slot(rawValue: code)
        }

        // Kotlin name.lowercase() for RLVa layer names.
        var rlvaLayerName: String {
            String(describing: self).lowercased()
        }
    }

    struct Item: Equatable {
        var id: UUID
        var name: String = ""
        var assetType: Int
        var invType: Int
        var description: String = ""
        var assetId: UUID?
        var flags: Int = 0

        var isLink: Bool { assetType == 24 || assetType == 25 }
        // Models.kt InventoryItem.wearableType: NO body-part guard.
        var wearableType: Slot? {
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
    struct Inventory: Equatable {
        var items: [Item] = []

        func findItem(_ id: UUID) -> Item? {
            items.first { $0.id == id }
        }

        // Follow AT_LINK chain while target loaded; cycle-safe
        // via visited ids. Missing target: stop AT the link.
        func resolveItem(_ item: Item) -> Item {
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
        func linkTargetId(_ item: Item) -> UUID {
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
        func effectiveAssetType(_ item: Item) -> Int {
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
                // Body part only if code names one AND != 0:
                // flags 0 (uninitialised / SHAPE) -> clothing 5.
                let code = resolved.flags & 0xFF
                let wt = Slot.fromCode(code)
                return (wt?.isBodyPart == true && code != 0) ? 13 : 5
            case 19: return 20
            case 20: return 21
            case 22: return 49
            case 25: return 56
            case 26: return 57
            default: return resolved.assetType // 24
            }
        }

        // Models.kt InventoryState.resolveWearableType: resolved
        // item's own type first (unguarded), else unresolved
        // wearable link with code 1...16 (SHAPE 0 excluded).
        func resolveWearableType(_ item: Item) -> Slot? {
            let resolved = resolveItem(item)
            if let wt = resolved.wearableType { return wt }
            if resolved.assetType == 24 && resolved.invType == 18 {
                let code = resolved.flags & 0xFF
                if (1 ... 16).contains(code) {
                    return Slot.fromCode(code)
                }
            }
            return nil
        }
    }

    // ViewerSession.resolveWearableType (d5c1e82b form): full
    // AT_LINK chain via inventory.resolveItem (was single-hop
    // resolveLinkedItem), then guarded fallback — body-part
    // asset with non-body/invalid code -> SHAPE; clothing with
    // body/invalid code (incl. flags 0) -> SHIRT, so clothing
    // never overwrites SHAPE. Still-unresolved AT_LINK: state
    // resolver (link code 1...16), else the worn entry whose
    // itemId is the link target id, else nil.
    static func sessionResolveWearableType(
        _ item: Item, inventory: Inventory, worn: [Worn] = []
    ) -> Slot? {
        let resolved = inventory.resolveItem(item)
        switch resolved.assetType {
        case 13, 5:
            return guardedSlot(resolved)
        case assetLink:
            if let slot = inventory.resolveWearableType(item) {
                return slot
            }
            let targetId = inventory.linkTargetId(item)
            return worn.first { $0.itemId == targetId }?.slot
        default:
            return nil
        }
    }

    private static func guardedSlot(_ resolved: Item) -> Slot? {
        switch resolved.assetType {
        case 13:
            if let s = Slot.fromCode(resolved.flags & 0xFF),
               s.isBodyPart { return s }
            return .shape
        case 5:
            if let s = Slot.fromCode(resolved.flags & 0xFF),
               !s.isBodyPart { return s }
            return .shirt
        default:
            return nil
        }
    }

    // NEW resolveWearableSlot — order is the contract:
    // 1. live worn entry matching item.id OR link target id
    //    (first match; Android iterates map values — shell
    //    must pass a deterministically ordered array, gap).
    // 2. InventoryState.resolveWearableType (unguarded /
    //    link code 1...16).
    // 3. guarded fallback on resolved item, plus unresolved
    //    AT_LINK invType 18 -> fromCode with NO range/guard
    //    (code 0 -> SHAPE here, unlike step 2; >16 -> nil).
    // Step 3 therefore fires mainly for invalid codes on
    // 5/13 (-> SHAPE/SHIRT) and link code 0.
    static func resolveWearableSlot(
        _ item: Item, inventory: Inventory, worn: [Worn]
    ) -> Slot? {
        let targetId = inventory.linkTargetId(item)
        if let hit = worn.first(where: {
            $0.itemId == item.id || $0.itemId == targetId
        }) { return hit.slot }
        if let slot = inventory.resolveWearableType(item) {
            return slot
        }
        let resolved = inventory.resolveItem(item)
        if resolved.assetType == assetLink {
            return resolved.invType == 18
                ? Slot.fromCode(resolved.flags & 0xFF) : nil
        }
        return guardedSlot(resolved)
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
        // d5c1e82b: state-resolved body-part slot also counts
        // (e.g. clothing asset with a body-part code, incl.
        // flags 0 -> SHAPE via the unguarded state resolver).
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
    static func savedOutfitLinks(
        cofItems: [Item], worn: [Worn], inventory: Inventory
    ) -> [SavedOutfitLink] {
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
                description: resolved.description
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
                description: resolved?.description ?? ""
            ))
        }
        return links
    }
}
