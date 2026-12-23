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
