#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

// XCTest mirror for AgentWearablesFoundationPolicy
// (mirror cycle 423, STAGED — s896, Apple proof pending).
import XCTest

final class AgentWearablesFoundationPolicyTests: XCTestCase {
    typealias P = AgentWearablesFoundationPolicy

    func testWireConstantsAndEncoding() {
        XCTAssertEqual(P.msgAgentWearablesUpdateLow, 382)
        XCTAssertEqual(P.msgAgentWearablesRequestLow, 381)
        XCTAssertEqual(P.ftCurrentOutfit, 46)
        XCTAssertEqual(P.assetLink, 24)
        XCTAssertEqual(P.assetLinkFolder, 25)
        XCTAssertEqual(P.encodedEntryCount(300), 255)
        XCTAssertEqual(P.encodedEntryCount(3), 3)
        XCTAssertEqual(P.encodedTypeByte(code: 0x104), 4)
        XCTAssertEqual(P.encodedPayloadBytes(entries: 2), 103)
        XCTAssertEqual(P.decodedSlots(typeCodes: [0, 4, 99, 16]), [0, 4, 16])
    }

    func testInboundWornMapRules() {
        XCTAssertTrue(P.acceptsInbound(.selfAgent))
        XCTAssertTrue(P.acceptsInbound(.nullAgent))
        XCTAssertFalse(P.acceptsInbound(.other))
        XCTAssertEqual(P.serialAfterInbound(current: 5, inbound: 3), 5)
        XCTAssertEqual(P.serialAfterInbound(current: 5, inbound: 9), 10)
        XCTAssertFalse(P.inboundEntryKept(itemIdIsNull: true))
        XCTAssertEqual(
            P.nameSource(entryNameBlank: false,
                         inventoryNamePresent: true,
                         existingSameItem: true), .entry
        )
        XCTAssertEqual(
            P.nameSource(entryNameBlank: true,
                         inventoryNamePresent: true,
                         existingSameItem: true), .inventory
        )
        XCTAssertEqual(
            P.nameSource(entryNameBlank: true,
                         inventoryNamePresent: false,
                         existingSameItem: true), .existingWorn
        )
        XCTAssertEqual(
            P.nameSource(entryNameBlank: true,
                         inventoryNamePresent: false,
                         existingSameItem: false), .slotLabel
        )
    }

    func testRequestOnceAndTransmit() {
        XCTAssertTrue(P.shouldRequestWearables(
            connected: true, alreadySynced: false
        ))
        XCTAssertFalse(P.shouldRequestWearables(
            connected: true, alreadySynced: true
        ))
        XCTAssertFalse(P.shouldRequestWearables(
            connected: false, alreadySynced: false
        ))
        XCTAssertEqual(P.transmitOrder(codes: [4, 0, 13]), [0, 4, 13])
        XCTAssertEqual(
            P.serialAfterTransmit(current: 7, circuitPresent: true), 8
        )
        XCTAssertEqual(
            P.serialAfterTransmit(current: 7, circuitPresent: false), 7
        )
        XCTAssertTrue(P.appearanceSend(
            connected: true, circuitPresent: true,
            existingParamsNonEmpty: true
        ).usesExistingParams)
        XCTAssertFalse(P.appearanceSend(
            connected: false, circuitPresent: true,
            existingParamsNonEmpty: true
        ).sends)
    }

    func testResolutionFoundation() {
        XCTAssertEqual(
            P.resolveLinked(assetType: 5, hasAssetId: true,
                            targetLoaded: true), .original
        )
        XCTAssertEqual(
            P.resolveLinked(assetType: 24, hasAssetId: false,
                            targetLoaded: true), .original
        )
        XCTAssertEqual(
            P.resolveLinked(assetType: 24, hasAssetId: true,
                            targetLoaded: false), .original
        )
        XCTAssertEqual(
            P.resolveLinked(assetType: 24, hasAssetId: true,
                            targetLoaded: true), .loadedTarget
        )
        XCTAssertEqual(P.resolveWearableSlot(assetType: 13, flags: 2), 2)
        XCTAssertEqual(P.resolveWearableSlot(assetType: 13, flags: 4), 0)
        XCTAssertEqual(P.resolveWearableSlot(assetType: 5, flags: 0), 4)
        XCTAssertEqual(P.resolveWearableSlot(assetType: 5, flags: 6), 6)
        XCTAssertNil(P.resolveWearableSlot(assetType: 6, flags: 4))
    }

    func testRlvaAndWearTakeOff() {
        XCTAssertTrue(P.rlvaAllows(
            globallyRestricted: false, layerRestricted: true,
            layerSpecified: false
        ))
        XCTAssertFalse(P.rlvaAllows(
            globallyRestricted: false, layerRestricted: true,
            layerSpecified: true
        ))
        XCTAssertFalse(P.canModifyOutfit(canAdd: true, canRemove: false))
        XCTAssertEqual(
            P.wearRoute(slot: nil, assetType: 49, canAddLayer: true,
                        slotOccupied: false, canRemoveLayer: true),
            .attach
        )
        XCTAssertEqual(
            P.wearRoute(slot: nil, assetType: 7, canAddLayer: true,
                        slotOccupied: false, canRemoveLayer: true),
            .refusedNotWearable
        )
        XCTAssertEqual(
            P.wearRoute(slot: 4, assetType: 5, canAddLayer: true,
                        slotOccupied: true, canRemoveLayer: false),
            .refusedRlva
        )
        XCTAssertEqual(
            P.takeOffRoute(slot: 0, canRemoveLayer: true,
                           slotOccupied: true), .refusedMandatory
        )
        XCTAssertEqual(
            P.takeOffRoute(slot: 4, canRemoveLayer: true,
                           slotOccupied: false), .absent
        )
        XCTAssertEqual(
            P.takeOffItemRoute(wornHit: false, cofHit: true,
                               cofSlot: 4, canRemoveLayer: true),
            .cofLinkOnly
        )
        XCTAssertEqual(
            P.attachRoute(resolvedAssetType: 13, canAddOutfit: false),
            .wear
        )
    }

    func testCofCore() {
        XCTAssertTrue(P.isCurrentOutfitFolder(typeDefault: 46))
        XCTAssertEqual(P.linkInvType(assetType: 13, targetInvType: 0), 18)
        XCTAssertEqual(P.linkInvType(assetType: 6, targetInvType: 6), 6)
        XCTAssertTrue(P.alreadyLinked(
            entryIdIsTarget: false, entryIsLink: true,
            entryAssetIdIsTarget: true
        ))
        XCTAssertFalse(P.alreadyLinked(
            entryIdIsTarget: false, entryIsLink: false,
            entryAssetIdIsTarget: true
        ))
        XCTAssertEqual(
            P.createLinkOutcome(aisAttempted: true, aisThrew: false,
                                returnedIdParses: true),
            .aisReturnedId
        )
        XCTAssertEqual(
            P.createLinkOutcome(aisAttempted: true, aisThrew: true,
                                returnedIdParses: true),
            .freshRandomId
        )
        XCTAssertEqual(
            P.truncatedLinkName(String(repeating: "a", count: 300)).count,
            254
        )
        XCTAssertTrue(P.removeCofNoOps(count: 0))
    }

    func testOutfitAndUi() {
        XCTAssertTrue(P.outfitGate(
            replace: true, canModify: true, canAdd: false
        ))
        XCTAssertFalse(P.outfitGate(
            replace: false, canModify: true, canAdd: false
        ))
        XCTAssertEqual(
            P.cofReplaceAction(entryAssetType: 25, resolvedSlot: nil,
                               resolvedAssetType: 25), .staleOnly
        )
        XCTAssertEqual(
            P.cofReplaceAction(entryAssetType: 24, resolvedSlot: 0,
                               resolvedAssetType: 13), .keep
        )
        XCTAssertEqual(
            P.cofReplaceAction(entryAssetType: 24, resolvedSlot: nil,
                               resolvedAssetType: 49),
            .detachAndStale
        )
        XCTAssertTrue(P.outfitTransmits(applied: 0, removed: 1))
        XCTAssertFalse(P.batchTransmits(appliedWearables: 0))
        XCTAssertEqual(P.batchCount(applied: 2, attachments: 1), 3)
        XCTAssertFalse(P.takeOffRowEnabled(isMandatory: true))
        XCTAssertEqual(
            P.currentlyWornTotal(wornWearables: 5,
                                 uncountedAttachments: 2), 7
        )
    }
}
