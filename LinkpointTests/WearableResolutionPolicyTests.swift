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
}
