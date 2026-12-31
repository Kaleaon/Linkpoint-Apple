// Linkpoint for iOS — unit tests for Outfits presentation logic.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class OutfitsPresentationTests: XCTestCase {
    func testMandatoryBodyPartGuardMatchesShapeSkinHairEyes() {
        XCTAssertTrue(OutfitsPresentationLogic.isMandatoryBodyPart(slotCode: 0)) // Shape
        XCTAssertTrue(OutfitsPresentationLogic.isMandatoryBodyPart(slotCode: 1)) // Skin
        XCTAssertTrue(OutfitsPresentationLogic.isMandatoryBodyPart(slotCode: 2)) // Hair
        XCTAssertTrue(OutfitsPresentationLogic.isMandatoryBodyPart(slotCode: 3)) // Eyes

        for code in 4 ... 16 {
            XCTAssertFalse(
                OutfitsPresentationLogic.isMandatoryBodyPart(slotCode: code),
                "Slot \(code) should not be mandatory"
            )
        }
    }

    func testBodyPartsAndClothingGroupingAndSorting() {
        let shirt = WornWearableInfo(
            slotCode: 4,
            slotLabel: "Shirt",
            itemId: UUID(),
            assetId: UUID(),
            name: "Blue Tee",
            isBodyPart: false,
            isMandatoryBodyPart: false
        )
        let eyes = WornWearableInfo(
            slotCode: 3,
            slotLabel: "Eyes",
            itemId: UUID(),
            assetId: UUID(),
            name: "Green Eyes",
            isBodyPart: true,
            isMandatoryBodyPart: true
        )
        let shape = WornWearableInfo(
            slotCode: 0,
            slotLabel: "Shape",
            itemId: UUID(),
            assetId: UUID(),
            name: "",
            isBodyPart: true,
            isMandatoryBodyPart: true
        )
        let pants = WornWearableInfo(
            slotCode: 5,
            slotLabel: "Pants",
            itemId: UUID(),
            assetId: UUID(),
            name: "Jeans",
            isBodyPart: false,
            isMandatoryBodyPart: false
        )

        let all = [pants, eyes, shirt, shape]
        let bodyParts = OutfitsPresentationLogic.bodyParts(from: all)
        let clothing = OutfitsPresentationLogic.clothingAndLayers(from: all)

        XCTAssertEqual(bodyParts.map(\.slotCode), [0, 3])
        XCTAssertEqual(clothing.map(\.slotCode), [4, 5])
        XCTAssertEqual(shape.displayName, "Shape")
        XCTAssertFalse(shape.canTakeOff)
        XCTAssertTrue(shirt.canTakeOff)
        XCTAssertTrue(
            OutfitsPresentationLogic.mandatoryRemovalMessage(for: eyes).contains("required body part")
        )
    }

    func testMatchesSearchQueryAndFiltersWornWearablesAndAttachments() {
        let shirt = WornWearableInfo(
            slotCode: 4,
            slotLabel: "Shirt",
            itemId: UUID(),
            assetId: UUID(),
            name: "Vintage Band Tee",
            isBodyPart: false,
            isMandatoryBodyPart: false
        )
        let jacket = WornWearableInfo(
            slotCode: 9,
            slotLabel: "Jacket",
            itemId: UUID(),
            assetId: UUID(),
            name: "Leather Biker Jacket",
            isBodyPart: false,
            isMandatoryBodyPart: false
        )
        let glasses = OutfitAttachmentInfo(
            id: UUID(),
            itemId: UUID(),
            name: "Aviator Sunglasses",
            assetType: OutfitsPresentationLogic.assetObject
        )
        let hud = OutfitAttachmentInfo(
            id: UUID(),
            itemId: UUID(),
            name: "Firestorm AO HUD",
            assetType: OutfitsPresentationLogic.assetObject
        )

        XCTAssertTrue(OutfitsPresentationLogic.matchesSearchQuery("", fields: ["Anything"]))
        XCTAssertTrue(OutfitsPresentationLogic.matchesSearchQuery("   ", fields: []))
        XCTAssertTrue(OutfitsPresentationLogic.matchesSearchQuery("biker", fields: ["Leather Biker Jacket"]))
        XCTAssertFalse(OutfitsPresentationLogic.matchesSearchQuery("hat", fields: ["Leather Biker Jacket", ""]))

        XCTAssertEqual(
            OutfitsPresentationLogic.filterWornWearables([shirt, jacket], query: "").map(\.slotCode),
            [4, 9]
        )
        XCTAssertEqual(
            OutfitsPresentationLogic.filterWornWearables([shirt, jacket], query: "band").map(\.slotCode),
            [4]
        )
        XCTAssertEqual(
            OutfitsPresentationLogic.filterWornWearables([shirt, jacket], query: "jacket").map(\.slotCode),
            [9]
        )
        XCTAssertTrue(
            OutfitsPresentationLogic.filterWornWearables([shirt, jacket], query: "nonexistent").isEmpty
        )

        XCTAssertEqual(
            OutfitsPresentationLogic.filterWornAttachments([glasses, hud], query: "hud").map(\.name),
            ["Firestorm AO HUD"]
        )
        XCTAssertEqual(
            OutfitsPresentationLogic.filterWornAttachments([glasses, hud], query: "   ").count,
            2
        )
        XCTAssertTrue(
            OutfitsPresentationLogic.filterWornAttachments([glasses, hud], query: "bracelet").isEmpty
        )
    }

    func testSavedOutfitsListsChildrenOfMyOutfitsSorted() {
        let rootId = UUID()
        let myOutfitsId = UUID()
        let casualId = UUID()
        let formalId = UUID()
        let otherFolderId = UUID()

        let snapshot = InventorySnapshot(
            rootId: rootId,
            folders: [
                rootId: InventoryFolderInfo(id: rootId, parentId: nil, name: "My Inventory", typeDefault: 8, version: 1),
                myOutfitsId: InventoryFolderInfo(id: myOutfitsId, parentId: rootId, name: "My Outfits", typeDefault: 48, version: 1),
                formalId: InventoryFolderInfo(id: formalId, parentId: myOutfitsId, name: "Formal", typeDefault: -1, version: 1),
                casualId: InventoryFolderInfo(id: casualId, parentId: myOutfitsId, name: "casual", typeDefault: -1, version: 1),
                otherFolderId: InventoryFolderInfo(id: otherFolderId, parentId: rootId, name: "Objects", typeDefault: 6, version: 1),
            ],
            items: [:],
            loaded: [rootId, myOutfitsId]
        )

        let saved = OutfitsPresentationLogic.savedOutfits(in: snapshot)
        XCTAssertEqual(saved.map(\.name), ["casual", "Formal"])
    }

    func testWornAttachmentsDeduplicatesCofLinksAndExcludesClothing() {
        let rootId = UUID()
        let cofId = UUID()
        let objectsId = UUID()
        let targetObjId = UUID()
        let meshId = UUID()
        let shirtId = UUID()

        let targetObj = InventoryItemInfo(
            id: targetObjId,
            parentId: objectsId,
            name: "Mesh Hair",
            assetType: 6,
            description: "",
            assetId: UUID()
        )
        let link1 = InventoryItemInfo(
            id: UUID(),
            parentId: cofId,
            name: "Mesh Hair",
            assetType: 24,
            description: "",
            assetId: targetObjId
        )
        let duplicateLink = InventoryItemInfo(
            id: UUID(),
            parentId: cofId,
            name: "Mesh Hair",
            assetType: 24,
            description: "",
            assetId: targetObjId
        )
        let directMesh = InventoryItemInfo(
            id: meshId,
            parentId: cofId,
            name: "Amulet",
            assetType: 49,
            description: "",
            assetId: UUID()
        )
        let shirt = InventoryItemInfo(
            id: shirtId,
            parentId: cofId,
            name: "Shirt",
            assetType: 5,
            description: "",
            assetId: UUID()
        )

        let snapshot = InventorySnapshot(
            rootId: rootId,
            folders: [
                rootId: InventoryFolderInfo(id: rootId, parentId: nil, name: "My Inventory", typeDefault: 8, version: 1),
                cofId: InventoryFolderInfo(id: cofId, parentId: rootId, name: "Current Outfit", typeDefault: 46, version: 1),
                objectsId: InventoryFolderInfo(id: objectsId, parentId: rootId, name: "Objects", typeDefault: 6, version: 1),
            ],
            items: [
                objectsId: [targetObj],
                cofId: [link1, duplicateLink, directMesh, shirt],
            ],
            loaded: [rootId, cofId, objectsId]
        )

        let attachments = OutfitsPresentationLogic.wornAttachments(in: snapshot)
        XCTAssertEqual(attachments.count, 2)
        XCTAssertEqual(attachments.map(\.name), ["Amulet", "Mesh Hair"])
        XCTAssertEqual(
            OutfitsPresentationLogic.currentlyWornTotal(wornWearables: [], attachments: attachments),
            2
        )
    }
}

final class WornWearableSubtitleLabelsTests: XCTestCase {
    private func subtitle(
        required: Bool = false, layers: Int = 1,
        index: Int = 0
    ) -> String {
        WornWearableSubtitleLabels.subtitle(
            slotLabel: "Shirt",
            isRequiredBodyPart: required,
            layerCount: layers, layerIndex: index,
            requiredTemplate: "%1$@ \u{00B7} Required body part",
            layerTemplate: "%1$@ \u{00B7} Layer %2$lld"
        )
    }

    func testAndroidWhenOrder() {
        XCTAssertEqual(
            subtitle(required: true, layers: 3, index: 1),
            "Shirt \u{00B7} Required body part"
        )
        XCTAssertEqual(
            subtitle(layers: 3, index: 1),
            "Shirt \u{00B7} Layer 2"
        )
        XCTAssertEqual(subtitle(), "Shirt")
        XCTAssertEqual(subtitle(layers: 3, index: -1), "Shirt")
    }

    func testDegradation() {
        XCTAssertEqual(
            WornWearableSubtitleLabels.subtitle(
                slotLabel: "Skin", isRequiredBodyPart: true,
                layerCount: 1, layerIndex: 0,
                requiredTemplate: "outfits_worn_required_body_part",
                layerTemplate: ""
            ),
            "Skin \u{00B7} Required body part"
        )
        XCTAssertEqual(
            WornWearableSubtitleLabels.subtitle(
                slotLabel: "Shirt", isRequiredBodyPart: false,
                layerCount: 2, layerIndex: 0,
                requiredTemplate: "", layerTemplate: "Layer"
            ),
            "Shirt \u{00B7} Layer 1"
        )
    }
}

// Mirror cycle 1042: Try-on revert attachment points
// (Android 822a9aaf).
final class TryOnRevertAttachment1042Tests: XCTestCase {
    private let a = UUID(
        uuidString: "11111111-1111-1111-1111-111111111111")!
    private let b = UUID(
        uuidString: "22222222-2222-2222-2222-222222222222")!
    private let c = UUID(
        uuidString: "33333333-3333-3333-3333-333333333333")!

    func testSanitizeStripsAddFlagAndNegatives() {
        typealias P = TryOnRevertAttachmentPolicy
        XCTAssertEqual(P.sanitizedPointId(5), 5)
        XCTAssertEqual(P.sanitizedPointId(0x85), 5)
        XCTAssertEqual(P.sanitizedPointId(-3), 0)
        XCTAssertEqual(P.sanitizedPointId(0), 0)
    }

    func testAttachmentPointResolutionOrder() {
        typealias P = TryOnRevertAttachmentPolicy
        // Target key wins over item key.
        XCTAssertEqual(P.attachmentPoint(
            pointByItemId: [a: 7, b: 9],
            targetId: a, itemId: b), 0x80 | 7)
        // Item key when target absent.
        XCTAssertEqual(P.attachmentPoint(
            pointByItemId: [b: 9],
            targetId: a, itemId: b), 0x80 | 9)
        // Neither: add flag alone (pre-fix behaviour).
        XCTAssertEqual(P.attachmentPoint(
            pointByItemId: [:], targetId: a, itemId: b), 0x80)
        // Stored raw value sanitized at the wire.
        XCTAssertEqual(P.attachmentPoint(
            pointByItemId: [a: 0x85],
            targetId: a, itemId: b), 0x85)
    }

    func testRestorePlanSkipsWornAndKeysBothIds() {
        typealias P = TryOnRevertAttachmentPolicy
        let plan = P.restorePlan(
            snapshot: [
                .init(itemId: a, targetId: b, pointId: 0x85),
                .init(itemId: c, targetId: c, pointId: 0),
            ],
            currentAttachmentIds: [])
        XCTAssertEqual(plan.entries.map(\.pointId), [5, 0])
        XCTAssertEqual(plan.pointByItemId[a], 5)
        XCTAssertEqual(plan.pointByItemId[b], 5)
        XCTAssertEqual(plan.pointByItemId[c], 0)
        XCTAssertEqual(plan.fallbackRecords.count, 1)
        XCTAssertEqual(plan.fallbackRecords.first?.targetId, b)
        XCTAssertEqual(plan.fallbackRecords.first?.pointId, 5)
        let worn = P.restorePlan(
            snapshot: [.init(itemId: a, targetId: b,
                             pointId: 5)],
            currentAttachmentIds: [a])
        XCTAssertTrue(worn.entries.isEmpty)
        XCTAssertTrue(worn.pointByItemId.isEmpty)
        XCTAssertTrue(worn.fallbackRecords.isEmpty)
    }
}

// Session 1980: Try-On temporary attachments and
// moved-point reconcile (Android 695110a2).
final class TryOnMovedPoint1980Tests: XCTestCase {
    private let a = UUID(
        uuidString: "11111111-1111-1111-1111-111111111111")!
    private let b = UUID(
        uuidString: "22222222-2222-2222-2222-222222222222")!
    private let nilId = UUID(
        uuidString: "00000000-0000-0000-0000-000000000000")!

    func testMovedPointMatrix() {
        typealias P = TryOnRevertAttachmentPolicy
        XCTAssertTrue(P.isMovedAttachmentPoint(
            baselinePointId: 5, currentPointId: 6))
        XCTAssertFalse(P.isMovedAttachmentPoint(
            baselinePointId: 5, currentPointId: 5))
        // Add flag is not part of point identity.
        XCTAssertFalse(P.isMovedAttachmentPoint(
            baselinePointId: 0x85, currentPointId: 5))
        // Unknown on either side is never a move.
        XCTAssertFalse(P.isMovedAttachmentPoint(
            baselinePointId: 0, currentPointId: 6))
        XCTAssertFalse(P.isMovedAttachmentPoint(
            baselinePointId: 5, currentPointId: 0))
        XCTAssertFalse(P.isMovedAttachmentPoint(
            baselinePointId: -3, currentPointId: 6))
    }

    func testRestorePlanMovedTemporaryAndNil() {
        typealias P = TryOnRevertAttachmentPolicy
        // Worn but moved: restores at the baseline point.
        let moved = P.restorePlan(
            snapshot: [.init(itemId: a, targetId: a, pointId: 5)],
            currentAttachmentIds: [a],
            currentPointByItemId: [a: 6])
        XCTAssertEqual(moved.entries.map(\.pointId), [5])
        XCTAssertEqual(moved.pointByItemId[a], 5)
        XCTAssertEqual(moved.fallbackRecords.count, 1)
        // Worn at the same point (add flag aside): skipped.
        let same = P.restorePlan(
            snapshot: [.init(itemId: a, targetId: a, pointId: 0x85)],
            currentAttachmentIds: [a],
            currentPointByItemId: [a: 5])
        XCTAssertTrue(same.entries.isEmpty)
        // Worn at an unknown point: old skip behaviour.
        let unknown = P.restorePlan(
            snapshot: [.init(itemId: a, targetId: a, pointId: 5)],
            currentAttachmentIds: [a])
        XCTAssertTrue(unknown.entries.isEmpty)
        // Temporary-on-rez never restores; nil is no identity.
        let filtered = P.restorePlan(
            snapshot: [
                .init(itemId: a, targetId: a, pointId: 5,
                      isTemporaryOnRez: true),
                .init(itemId: nilId, targetId: b, pointId: 5),
                .init(itemId: b, targetId: nilId, pointId: 5),
            ],
            currentAttachmentIds: [])
        XCTAssertTrue(filtered.entries.isEmpty)
        XCTAssertTrue(filtered.pointByItemId.isEmpty)
        XCTAssertTrue(filtered.fallbackRecords.isEmpty)
    }
}

// Mirror cycle 1088: try-on revert detach gate first,
// blocked slot is the current point (Android 0f2c8812).
final class TryOnDetachGate1088Tests: XCTestCase {
    private let a = UUID(
        uuidString: "11111111-1111-1111-1111-111111111111")!
    private let b = UUID(
        uuidString: "22222222-2222-2222-2222-222222222222")!
    private let c = UUID(
        uuidString: "33333333-3333-3333-3333-333333333333")!
    private typealias P = TryOnRevertAttachmentPolicy

    func testMovedBaselineBlockedSlotIsCurrentPoint() {
        let plan = P.detachGatePlan(
            current: [.init(itemId: a, pointId: 6,
                            pointLabel: "Chest")],
            baselinePointByItemId: [a: 5],
            detachBlockReason: { _, _ in "remattach" })
        XCTAssertEqual(plan.blockedSlots, [.init(
            slotLabel: "Chest", reason: "remattach",
            pointId: 6)])
        XCTAssertTrue(plan.proceedItemIds.isEmpty)
    }

    func testUnmovedBaselineSkipsGateEntirely() {
        var consulted = false
        let plan = P.detachGatePlan(
            current: [.init(itemId: a, pointId: 5,
                            pointLabel: "Chest")],
            baselinePointByItemId: [a: 5],
            detachBlockReason: { _, _ in
                consulted = true
                return "x"
            })
        XCTAssertFalse(consulted)
        XCTAssertTrue(plan.blockedSlots.isEmpty)
        XCTAssertTrue(plan.proceedItemIds.isEmpty)
    }

    func testAddedItemProceedsOrBlocksSanitized() {
        let allowed = P.detachGatePlan(
            current: [.init(itemId: b, pointId: 7,
                            pointLabel: "Hand")],
            baselinePointByItemId: [:],
            detachBlockReason: { _, _ in nil })
        XCTAssertEqual(allowed.proceedItemIds, [b])
        var gatedPoint: Int?
        let blocked = P.detachGatePlan(
            current: [.init(itemId: b, pointId: 0x87,
                            pointLabel: "Hand")],
            baselinePointByItemId: [:],
            detachBlockReason: { _, point in
                gatedPoint = point
                return "remoutfit"
            })
        XCTAssertEqual(gatedPoint, 7)
        XCTAssertEqual(blocked.blockedSlots.first?.pointId, 7)
    }

    func testMixedOrderAndUnknownBaseline() {
        let plan = P.detachGatePlan(
            current: [
                .init(itemId: a, pointId: 6, pointLabel: "Chest"),
                .init(itemId: b, pointId: 7, pointLabel: "Hand"),
                .init(itemId: c, pointId: 8, pointLabel: "Head"),
            ],
            baselinePointByItemId: [a: 5, c: 0],
            detachBlockReason: { item, _ in
                item == b ? nil : "r"
            })
        // a moved+blocked at current 6; b proceeds;
        // c baseline unknown = unmoved, skipped.
        XCTAssertEqual(plan.blockedSlots.map(\.pointId), [6])
        XCTAssertEqual(plan.proceedItemIds, [b])
    }
}

// Session 1991: Crowd Diet labels + typed revert
// failure (Android 425aa110). UNVERIFIED-ON-APPLE.
final class CrowdDietAttachmentLabelPolicyTests:
    XCTestCase {
    private typealias P = CrowdDietAttachmentLabelPolicy
    private let english: (String, String) -> String = {
        _, fallback in fallback
    }

    func testStoredNameArms() {
        // Unnamed, no point: blank, never baked English.
        XCTAssertEqual(
            P.storedName(
                displayName: "   ", scriptName: nil,
                pointLabel: ""),
            "")
        XCTAssertEqual(
            P.storedName(
                displayName: nil, scriptName: "  ",
                pointLabel: "Chest"),
            "Chest")
        // Script name only while display name is blank.
        XCTAssertEqual(
            P.storedName(
                displayName: " ", scriptName: "Scripty",
                pointLabel: "Chest"),
            "Scripty")
        XCTAssertEqual(
            P.storedName(
                displayName: "Hat", scriptName: "Scripty",
                pointLabel: "Chest"),
            "Hat")
        XCTAssertEqual(
            P.storedPointLabel(
                pointLabel: "", scriptPointLabel: "Hand"),
            "Hand")
        XCTAssertEqual(
            P.storedPointLabel(
                pointLabel: "Chest",
                scriptPointLabel: "Hand"),
            "Chest")
        XCTAssertEqual(
            P.storedPointLabel(
                pointLabel: " ", scriptPointLabel: nil),
            "")
    }

    func testDisplayNameGenericAtDisplayTime() {
        XCTAssertEqual(
            P.displayName(name: "", localize: english),
            "Attachment")
        XCTAssertEqual(
            P.displayName(name: "  ") { _, _ in "Anhang" },
            "Anhang")
        XCTAssertEqual(
            P.displayName(name: "Hat") { _, _ in "Anhang" },
            "Hat")
        for bad in ["", P.genericKey] {
            XCTAssertEqual(
                P.displayName(name: "") { _, _ in bad },
                "Attachment")
        }
    }

    func testLockedSlotAndRlvaReason() {
        let slot = P.lockedSlot(
            pointLabel: "", name: "",
            rlvaBlockReason: nil, pointId: 0,
            localize: english)
        XCTAssertEqual(slot.slotLabel, "")
        XCTAssertEqual(
            slot.reason,
            "Detaching is restricted by RLVa")
        XCTAssertEqual(slot.pointId, 0)
        let named = P.lockedSlot(
            pointLabel: "Chest", name: "Hat",
            rlvaBlockReason: "remoutfit", pointId: 6,
            localize: english)
        XCTAssertEqual(named.slotLabel, "Chest")
        XCTAssertEqual(named.reason, "remoutfit")
        XCTAssertEqual(named.pointId, 6)
        // Android ?: keeps even a blank host reason.
        XCTAssertEqual(
            P.rlvaDetachReason(
                blockReason: "", localize: english),
            "")
        XCTAssertEqual(
            P.rlvaDetachReason(blockReason: nil) {
                _, _ in "RLVa sperrt"
            },
            "RLVa sperrt")
    }

    func testBlockedSlotDisplayPrecedence() {
        XCTAssertEqual(
            P.blockedSlotDisplayLabel(
                wearableLabel: "Shirt",
                pointLabel: "Chest", slotLabel: "Hat",
                localize: english),
            "Shirt")
        XCTAssertEqual(
            P.blockedSlotDisplayLabel(
                wearableLabel: nil,
                pointLabel: "Chest", slotLabel: "Hat",
                localize: english),
            "Chest")
        XCTAssertEqual(
            P.blockedSlotDisplayLabel(
                wearableLabel: nil, pointLabel: nil,
                slotLabel: "Hat", localize: english),
            "Hat")
        XCTAssertEqual(
            P.blockedSlotDisplayLabel(
                wearableLabel: nil, pointLabel: nil,
                slotLabel: "  ", localize: english),
            "Attachment")
    }

    func testFailureNoticeTypedFirst() {
        // Disconnected restore: typed reason, no English
        // failure message baked into the result.
        XCTAssertEqual(
            TryOnRevertFailureReason.failureNotice(
                reason: .notConnected, message: nil,
                localize: english),
            "Connect to Second Life before "
                + "using Crowd Diet.")
        XCTAssertEqual(
            TryOnRevertFailureReason.failureNotice(
                reason: .cofSyncFailed,
                message: "ignored", localize: english),
            "Failed to update Current Outfit folder "
                + "while reverting try-on changes.")
        XCTAssertEqual(
            TryOnRevertFailureReason.failureNotice(
                reason: nil, message: "boom",
                localize: english),
            "boom")
        XCTAssertEqual(
            TryOnRevertFailureReason.failureNotice(
                reason: nil, message: "  ",
                localize: english),
            "Outfit action failed.")
    }
}
