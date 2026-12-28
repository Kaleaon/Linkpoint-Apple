// Cycle 420 staged XCTest cases — Apple proof pending (s896).
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class WearableResolutionPolicyTests: XCTestCase {
    typealias P = WearableResolutionPolicy
    let id1 = UUID(), id2 = UUID(), id9 = UUID()

    func item(_ id: UUID, _ asset: Int, inv: Int = 0,
              flags: Int = 0, assetId: UUID? = nil) -> P.Item {
        P.Item(id: id, assetType: asset, invType: inv,
               assetId: assetId, flags: flags)
    }

    func testSlotTable() {
        XCTAssertEqual(P.Slot.allCases.count, 17)
        XCTAssertEqual(P.Slot.alpha.label, "Alpha Mask")
        XCTAssertEqual(P.Slot.universal.label, "Universal BoM")
        XCTAssertTrue(P.Slot.eyes.isBodyPart)
        XCTAssertFalse(P.Slot.shirt.isBodyPart)
        XCTAssertTrue(P.Slot.tattoo.isBomLayer)
        XCTAssertNil(P.Slot.fromCode(17))
    }

    func testGuardedSessionResolver() {
        let inv = P.Inventory()
        XCTAssertEqual(
            P.sessionResolveWearableType(
                item(id1, 5, flags: 0), inventory: inv
            ), .shirt
        )
        XCTAssertEqual(
            P.sessionResolveWearableType(
                item(id1, 13, flags: 99), inventory: inv
            ), .shape
        )
        XCTAssertNil(P.sessionResolveWearableType(
            item(id1, 6, flags: 4), inventory: inv
        ))
    }

    func testSlotOrderWornThenStateThenFallback() {
        let shirt = item(id2, 5, flags: 8)
        let link = item(id1, 24, inv: 18, flags: 4, assetId: id2)
        let inv = P.Inventory(items: [link, shirt])
        XCTAssertEqual(P.resolveWearableSlot(
            link, inventory: inv, worn: []
        ), .jacket)
        XCTAssertEqual(P.resolveWearableSlot(
            link, inventory: inv,
            worn: [P.Worn(slot: .tattoo, itemId: id2)]
        ), .tattoo)
        // Unresolved link code 0 reaches step 3 -> SHAPE.
        XCTAssertEqual(P.resolveWearableSlot(
            item(id1, 24, inv: 18, flags: 0, assetId: id9),
            inventory: P.Inventory(), worn: []
        ), .shape)
        // Invalid clothing code falls back to SHIRT.
        XCTAssertEqual(P.resolveWearableSlot(
            item(id1, 5, flags: 99),
            inventory: P.Inventory(), worn: []
        ), .shirt)
    }

    func testEffectiveAssetType() {
        let inv = P.Inventory()
        // PR #144: shape code 0 -> body part 13, not clothing.
        XCTAssertEqual(inv.effectiveAssetType(
            item(id1, 24, inv: 18, flags: 0, assetId: id9)
        ), 13)
        XCTAssertEqual(inv.effectiveAssetType(
            item(id1, 24, inv: 18, flags: 1, assetId: id9)
        ), 13)
        XCTAssertEqual(inv.effectiveAssetType(
            item(id1, 24, inv: 22, assetId: id9)
        ), 49)
        XCTAssertEqual(inv.effectiveAssetType(
            item(id1, 24, inv: 99, assetId: id9)
        ), 24)
    }

    func testCofStaleOrder() {
        let inv = P.Inventory()
        XCTAssertEqual(P.cofStaleDecision(
            item(id1, 25), inventory: inv, worn: [],
            incomingTargetIds: []
        ), .staleLink)
        XCTAssertEqual(P.cofStaleDecision(
            item(id1, 13, flags: 1), inventory: inv, worn: [],
            incomingTargetIds: []
        ), .keep)
        XCTAssertEqual(P.cofStaleDecision(
            item(id1, 6), inventory: inv, worn: [],
            incomingTargetIds: []
        ), .detachAndStale)
        XCTAssertEqual(P.cofStaleDecision(
            item(id1, 5, flags: 4), inventory: inv, worn: [],
            incomingTargetIds: [id1]
        ), .keep)
    }

    // d5c1e82b reconciliation delta (s1015).
    func testD5cReconciliation() {
        let inv = P.Inventory()
        // Unresolved AT_LINK: state code, else worn-by-target.
        XCTAssertEqual(P.sessionResolveWearableType(
            item(id1, 24, inv: 18, flags: 14, assetId: id9),
            inventory: inv
        ), .tattoo)
        XCTAssertEqual(P.sessionResolveWearableType(
            item(id1, 24, inv: 18, flags: 0, assetId: id9),
            inventory: inv,
            worn: [P.Worn(slot: .shape, itemId: id9)]
        ), .shape)
        // PR #144: link code 0 resolves SHAPE without worn help.
        XCTAssertEqual(P.sessionResolveWearableType(
            item(id1, 24, inv: 18, flags: 0, assetId: id9),
            inventory: inv
        ), .shape)
        // PR #144 guarded: clothing with skin code is Shirt.
        XCTAssertFalse(P.isBodyPartItem(
            item(id1, 5, flags: 1), inventory: inv, worn: []
        ))
        XCTAssertFalse(P.isBodyPartItem(
            item(id1, 5, flags: 4), inventory: inv, worn: []
        ))
        // Take-off pre-refusal + no double attempt.
        XCTAssertEqual(P.takeOffRoute(
            item(id1, 13, flags: 1), inventory: inv, worn: []
        ),
        .refuseBodyPart(notice:
            "Cannot remove required body part (Skin) "
                + "without a replacement"))
        XCTAssertEqual(P.takeOffRoute(
            item(id1, 5, flags: 4), inventory: inv, worn: []
        ),
        .wearableTryTargetOnly)
        // Unresolved link applied record: null asset UUID.
        let applied = P.appliedWorn(
            slot: .shirt,
            item: item(id1, 24, inv: 18, flags: 4, assetId: id9),
            inventory: inv
        )
        XCTAssertEqual(applied.itemId, id9)
        XCTAssertEqual(applied.assetId,
                       UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)))
    }

    func testInventoryLinkResolution() {
        let notecard = item(id1, 7)
        let noteLink = item(id2, 24, inv: 7, assetId: id1)
        let clothLink = item(UUID(), 24, inv: 18, flags: 14, assetId: id9)
        let inv = P.Inventory(items: [notecard, noteLink, clothLink])
        XCTAssertEqual(inv.resolveItem(noteLink).id, id1)
        XCTAssertEqual(inv.linkTargetId(clothLink), id9)
        XCTAssertEqual(inv.effectiveAssetType(clothLink), 5)
        XCTAssertEqual(inv.resolveWearableType(clothLink), .tattoo)
        XCTAssertEqual(inv.resolveWearableType(clothLink)?.code, 14)
    }

    func testNoticesAndAttachPoint() {
        XCTAssertEqual(P.outfitAttachPoint, 0x80)
        XCTAssertEqual(
            P.bodyPartRemovalNotice(slot: nil),
            "Cannot remove required body part (Body part) "
                + "without a replacement"
        )
        XCTAssertEqual(P.rlvaRemovalNotice(slot: .shirt),
                       "Removing Shirt is restricted by RLVa")
    }

    func testInventoryIndexPreservesFirstMatchOnDuplicatesAndRebuildsOnMutation() {
        let first = P.Item(id: id1, name: "First Shirt", assetType: 5, invType: 18, flags: 4)
        let duplicate = P.Item(id: id1, name: "Duplicate Jacket", assetType: 5, invType: 18, flags: 8)
        let other = P.Item(id: id2, name: "Pants", assetType: 5, invType: 18, flags: 5)

        var inv = P.Inventory(items: [first, duplicate, other])
        XCTAssertEqual(inv.findItem(id1), first)
        XCTAssertEqual(inv.findItem(id2), other)
        XCTAssertNil(inv.findItem(id9))

        let equalInv = P.Inventory(items: [first, duplicate, other])
        let reorderedInv = P.Inventory(items: [duplicate, first, other])
        XCTAssertEqual(inv, equalInv)
        XCTAssertNotEqual(inv, reorderedInv)

        // Mutating items rebuilds the index in first-match order.
        inv.items = [duplicate, first]
        XCTAssertEqual(inv.findItem(id1), duplicate)
        XCTAssertNil(inv.findItem(id2))
    }

    func testInventoryMultiHopCyclicAndMissingLinkResolution() {
        let targetId = UUID()
        let link1Id = UUID()
        let link2Id = UUID()
        let link3Id = UUID()
        let cycleAId = UUID()
        let cycleBId = UUID()
        let selfCycleId = UUID()
        let danglingId = UUID()
        let missingTargetId = UUID()

        let target = P.Item(id: targetId, name: "Final Sword", assetType: 49, invType: 22)
        let link1 = P.Item(id: link1Id, name: "Hop 1", assetType: 24, invType: 22, assetId: targetId)
        let link2 = P.Item(id: link2Id, name: "Hop 2", assetType: 24, invType: 22, assetId: link1Id)
        let link3 = P.Item(id: link3Id, name: "Hop 3", assetType: 24, invType: 22, assetId: link2Id)
        let cycleA = P.Item(id: cycleAId, name: "Cycle A", assetType: 24, invType: 18, assetId: cycleBId)
        let cycleB = P.Item(id: cycleBId, name: "Cycle B", assetType: 24, invType: 18, assetId: cycleAId)
        let selfCycle = P.Item(id: selfCycleId, name: "Self Cycle", assetType: 24, invType: 18, assetId: selfCycleId)
        let dangling = P.Item(id: danglingId, name: "Dangling", assetType: 24, invType: 6, assetId: missingTargetId)

        let inv = P.Inventory(items: [target, link1, link2, link3, cycleA, cycleB, selfCycle, dangling])

        // Multi-hop chain resolves to final target.
        XCTAssertEqual(inv.resolveItem(link3), target)
        XCTAssertEqual(inv.linkTargetId(link3), targetId)

        // Cyclic links terminate safely via visited set.
        let resolvedCycle = inv.resolveItem(cycleA)
        XCTAssertTrue(resolvedCycle.id == cycleAId || resolvedCycle.id == cycleBId)
        let cycleTarget = inv.linkTargetId(cycleA)
        XCTAssertTrue(cycleTarget == cycleAId || cycleTarget == cycleBId)
        XCTAssertEqual(inv.resolveItem(selfCycle), selfCycle)
        XCTAssertEqual(inv.linkTargetId(selfCycle), selfCycleId)

        // Missing target stops at link for resolveItem, returns missingTargetId for linkTargetId.
        XCTAssertEqual(inv.resolveItem(dangling), dangling)
        XCTAssertEqual(inv.linkTargetId(dangling), missingTargetId)
    }

    func testSavedOutfitLinksLayerOrderDescriptions() {
        let shirt1 = UUID(), shirt2 = UUID(), shirt3 = UUID()
        let link1 = UUID(), link2 = UUID(), link3 = UUID()
        let inv = P.Inventory(items: [
            P.Item(id: shirt1, name: "Shirt A", assetType: 5,
                   invType: 18, description: "plain A", flags: 4),
            P.Item(id: shirt2, name: "Shirt B", assetType: 5,
                   invType: 18, description: "plain B", flags: 4),
            P.Item(id: shirt3, name: "Shirt C", assetType: 5,
                   invType: 18, description: "plain C", flags: 4),
        ])
        // Desired worn order wins over stale COF tokens.
        let cof = [
            P.Item(id: link1, assetType: 24, invType: 18,
                   description: "@401", assetId: shirt1, flags: 4),
            P.Item(id: link2, assetType: 24, invType: 18,
                   description: "@400", assetId: shirt2, flags: 4),
        ]
        let worn = [
            P.Worn(slot: .shirt, itemId: shirt1),
            P.Worn(slot: .shirt, itemId: shirt2),
        ]
        let links = P.savedOutfitLinks(
            cofItems: cof, worn: worn, inventory: inv)
        XCTAssertEqual(links.map(\.description), ["@400", "@401"])
        // Valid COF token preserved when not in worn plan.
        let tokenOnly = P.savedOutfitLinks(
            cofItems: [
                P.Item(id: link3, assetType: 24, invType: 18,
                       description: "@402", assetId: shirt3,
                       flags: 4),
            ],
            worn: [], inventory: inv)
        XCTAssertEqual(tokenOnly.map(\.description), ["@402"])
    }

    func testSavedOutfitLinksWornSupplementDescriptions() {
        let tattoo = UUID(), shape = UUID()
        let inv = P.Inventory(items: [
            P.Item(id: tattoo, name: "Tat", assetType: 5,
                   invType: 18, description: "tat desc", flags: 14),
            P.Item(id: shape, name: "Shape", assetType: 13,
                   invType: 18, description: "shape desc", flags: 0),
        ])
        let links = P.savedOutfitLinks(
            cofItems: [],
            worn: [
                P.Worn(slot: .tattoo, itemId: tattoo),
                P.Worn(slot: .shape, itemId: shape),
            ],
            inventory: inv)
        // Stackable supplement gets its layer token;
        // non-stackable keeps the resolved description.
        XCTAssertEqual(
            links.map(\.description), ["@1400", "shape desc"])
    }

    func testReconciledWornSortsStackableByCofToken() {
        let shirt1 = UUID(), shirt2 = UUID(), tattoo = UUID()
        let link1 = UUID(), link2 = UUID(), folder = UUID()
        let inv = P.Inventory(items: [
            P.Item(id: shirt1, name: "Shirt A", assetType: 5,
                   invType: 18, flags: 4),
            P.Item(id: shirt2, name: "Shirt B", assetType: 5,
                   invType: 18, flags: 4),
            P.Item(id: tattoo, name: "Tat", assetType: 5,
                   invType: 18, flags: 14),
        ])
        // Link-folder entry skipped; later invalid
        // description does not overwrite the valid token.
        let cof = [
            P.Item(id: folder, assetType: 25, invType: 18,
                   description: "@400", assetId: shirt1,
                   flags: 4),
            P.Item(id: link1, assetType: 24, invType: 18,
                   description: "@401", assetId: shirt1,
                   flags: 4),
            P.Item(id: link2, assetType: 24, invType: 18,
                   description: "@400", assetId: shirt2,
                   flags: 4),
            P.Item(id: UUID(), assetType: 24, invType: 18,
                   description: "junk", assetId: shirt1,
                   flags: 4),
        ]
        let worn = [
            P.Worn(slot: .shirt, itemId: shirt1),
            P.Worn(slot: .tattoo, itemId: tattoo),
            P.Worn(slot: .shirt, itemId: shirt2),
        ]
        let result = P.reconciledWorn(
            worn: worn, cofItems: cof, inventory: inv)
        XCTAssertEqual(
            result.map(\.itemId), [shirt2, shirt1, tattoo])
        // No COF tokens: slot-grouped order preserved.
        let untouched = P.reconciledWorn(
            worn: worn, cofItems: [], inventory: inv)
        XCTAssertEqual(
            untouched.map(\.itemId), [shirt1, shirt2, tattoo])
    }

    func testReplacementWornPreservesStackIndex() {
        let shirt1 = UUID(), shirt2 = UUID(), shirt3 = UUID()
        let tattoo = UUID(), copied = UUID()
        let worn = [
            P.Worn(slot: .shirt, itemId: shirt1),
            P.Worn(slot: .tattoo, itemId: tattoo),
            P.Worn(slot: .shirt, itemId: shirt2),
            P.Worn(slot: .shirt, itemId: shirt3),
        ]
        // Copy-save replacement keeps the replaced layer's
        // exact stack index; other slots keep slot order.
        let result = P.replacementWorn(
            worn: worn,
            newWorn: P.Worn(slot: .shirt, itemId: copied),
            replacedItemId: shirt2)
        XCTAssertEqual(
            result.map(\.itemId),
            [shirt1, copied, shirt3, tattoo])
    }

    func testReplacementWornAppendAndCollapse() {
        let shirt1 = UUID(), shirt2 = UUID(), shape = UUID()
        let newShape = UUID(), pants = UUID()
        let worn = [
            P.Worn(slot: .shirt, itemId: shirt1),
            P.Worn(slot: .shirt, itemId: shirt2),
            P.Worn(slot: .shape, itemId: shape),
        ]
        // Replaced id absent: existing entry with the new
        // item id drops, new entry appends on top.
        let appended = P.replacementWorn(
            worn: worn,
            newWorn: P.Worn(slot: .shirt, itemId: shirt1),
            replacedItemId: UUID())
        XCTAssertEqual(
            appended.map(\.itemId), [shirt2, shirt1, shape])
        // Non-stackable slot collapses to the new entry.
        let collapsed = P.replacementWorn(
            worn: worn,
            newWorn: P.Worn(slot: .shape, itemId: newShape),
            replacedItemId: shape)
        XCTAssertEqual(
            collapsed.map(\.itemId),
            [shirt1, shirt2, newShape])
        // Slot not yet present is appended last.
        let newSlot = P.replacementWorn(
            worn: worn,
            newWorn: P.Worn(slot: .pants, itemId: pants),
            replacedItemId: nil)
        XCTAssertEqual(
            newSlot.map(\.itemId),
            [shirt1, shirt2, shape, pants])
    }
}
