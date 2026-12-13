// Mirror cycle 494 (iOS): PR #149 outfit-action tests
// (cycle-493 catch-up). UNVERIFIED-ON-APPLE (Appetize owed).

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class OutfitActionPolicyTests: XCTestCase {
    typealias P = OutfitActionPolicy

    private func item(_ id: UUID, type: Int, assetId: UUID? = nil,
                      invType: Int = 0) -> InventoryItemInfo {
        InventoryItemInfo(
            id: id, parentId: UUID(), name: "Item", assetType: type,
            description: "", assetId: assetId, invType: invType
        )
    }

    private func snapshot(_ items: [InventoryItemInfo]) -> InventorySnapshot {
        InventorySnapshot(items: [UUID(): items])
    }

    func testWearableAttachableSplitIncludesMesh() {
        let clothing = item(UUID(), type: 5)
        let bodyPart = item(UUID(), type: 13)
        let object = item(UUID(), type: 6)
        let mesh = item(UUID(), type: 49)
        let notecard = item(UUID(), type: 7)
        let snap = snapshot([clothing, bodyPart, object, mesh, notecard])
        XCTAssertTrue(P.isWearable(snapshot: snap, item: clothing))
        XCTAssertTrue(P.isWearable(snapshot: snap, item: bodyPart))
        XCTAssertFalse(P.isWearable(snapshot: snap, item: mesh))
        XCTAssertTrue(P.isAttachableObject(snapshot: snap, item: object))
        XCTAssertTrue(P.isAttachableObject(snapshot: snap, item: mesh))
        XCTAssertFalse(P.isWearableOrAttachable(snapshot: snap, item: notecard))
    }

    func testLinkAwareEffectiveType() {
        let target = item(UUID(), type: 5)
        let link = item(UUID(), type: 24, assetId: target.id)
        let meshLink = item(UUID(), type: 24, invType: 22)
        let snap = snapshot([target, link, meshLink])
        XCTAssertTrue(P.isWearable(snapshot: snap, item: link))
        XCTAssertTrue(P.isAttachableObject(snapshot: snap, item: meshLink))
    }

    func testEncodeAttachmentPointNoTruncation() {
        XCTAssertEqual(P.encodeAttachmentPoint(1, add: true), 0x81)
        XCTAssertEqual(P.encodeAttachmentPoint(1, add: false), 1)
        XCTAssertEqual(P.encodeAttachmentPoint(127, add: true), 255)
        XCTAssertNil(P.encodeAttachmentPoint(128, add: true))
        XCTAssertNil(P.encodeAttachmentPoint(0x81, add: false))
        XCTAssertNil(P.encodeAttachmentPoint(-1, add: true))
    }

    func testFindWornDeterministicAndLinkAware() {
        let target = item(UUID(), type: 5)
        let link = item(UUID(), type: 24, assetId: target.id)
        let snap = snapshot([target, link])
        func worn(_ slot: Int, _ id: UUID) -> WornWearableInfo {
            WornWearableInfo(
                slotCode: slot, slotLabel: "S\(slot)", itemId: id,
                assetId: nil, name: "W", isBodyPart: false,
                isMandatoryBodyPart: slot <= 3
            )
        }
        let shuffled = [worn(9, target.id), worn(4, target.id), worn(7, UUID())]
        XCTAssertEqual(
            P.findWornWearable(snapshot: snap, item: link, worn: shuffled)?.slotCode, 4
        )
        XCTAssertEqual(
            P.findWornWearable(
                snapshot: snap, item: link,
                worn: Array(shuffled.reversed())
            )?.slotCode, 4
        )
        XCTAssertNil(
            P.findWornWearable(snapshot: snap, item: link, worn: [worn(7, UUID())])
        )
    }

    func testWearGatePrecedenceNotConnectedFirst() {
        let notecard = item(UUID(), type: 7)
        let snap = snapshot([notecard])
        XCTAssertEqual(
            P.wearGate(connected: false, rlvaReason: "locked",
                       snapshot: snap, item: notecard),
            .notConnected
        )
        XCTAssertEqual(
            P.wearGate(connected: true, rlvaReason: "locked",
                       snapshot: snap, item: notecard),
            .unsupportedItem(assetType: 7, detail: nil)
        )
        let mesh = item(UUID(), type: 49)
        let snap2 = snapshot([mesh])
        XCTAssertEqual(
            P.wearGate(connected: true, rlvaReason: "locked",
                       snapshot: snap2, item: mesh),
            .blockedByRlva(reason: "locked")
        )
        XCTAssertNil(
            P.wearGate(connected: true, rlvaReason: nil,
                       snapshot: snap2, item: mesh)
        )
    }

    func testTakeOffGateMandatoryBeforeRlva() {
        let skin = WornWearableInfo(
            slotCode: 1, slotLabel: "Skin", itemId: UUID(),
            assetId: nil, name: "Skin", isBodyPart: true,
            isMandatoryBodyPart: true
        )
        XCTAssertEqual(
            P.takeOffGate(connected: true, rlvaReason: "locked", worn: skin),
            .mandatoryBodyPart(slotCode: 1, slotLabel: "Skin")
        )
        XCTAssertEqual(
            P.takeOffGate(connected: false, rlvaReason: nil, worn: skin),
            .notConnected
        )
        XCTAssertEqual(
            P.takeOffGate(connected: true, rlvaReason: nil, worn: nil),
            .notWorn(detail: nil)
        )
    }

    func testFormatLocalizedKeysAndBlankFallback() {
        let localize: (String, String) -> String = { key, _ in "[\(key)]" }
        XCTAssertEqual(
            P.format(.notConnected, localize: localize),
            "[outfit_action.not_connected]"
        )
        XCTAssertEqual(
            P.format(.blockedByRlva(reason: "  "), localize: localize),
            "[outfit_action.blocked_rlva]"
        )
        XCTAssertEqual(
            P.format(.blockedByRlva(reason: "No detach"), localize: localize),
            "No detach"
        )
        XCTAssertTrue(P.format(.notConnected).contains("Not connected"))
        XCTAssertFalse(OutfitActionResult.notConnected.isSuccess)
        XCTAssertTrue(
            OutfitActionResult.success(itemCount: 2, detail: nil).isSuccess
        )
    }

    func testFolderModesAndOwnResultType() {
        XCTAssertEqual(P.FolderWearMode.replace.rawValue, "Wear (Replace)")
        XCTAssertEqual(P.FolderWearMode.add.rawValue, "Add")
        XCTAssertTrue(P.FolderWearMode.replace.replaceFlag)
        XCTAssertFalse(P.FolderWearMode.add.replaceFlag)
        XCTAssertEqual(
            P.folderGate(connected: true, rlvaReason: nil,
                         itemCount: 0, folderName: "Look"),
            .empty(folderName: "Look")
        )
        XCTAssertEqual(
            P.folderGate(connected: false, rlvaReason: nil,
                         itemCount: 3, folderName: "Look"),
            .notConnected
        )
        XCTAssertNil(
            P.folderGate(connected: true, rlvaReason: nil,
                         itemCount: 3, folderName: "Look")
        )
        XCTAssertTrue(
            P.FolderWearResult.applied(
                itemCount: 3, folderName: "Look", mode: .add
            ).isSuccess
        )
    }

    func testPickerDefaultsAddAndBomChips() {
        var picker = P.AttachmentPicker(itemName: "Hat")
        XCTAssertTrue(picker.addMode)
        XCTAssertEqual(picker.encoded(pointId: 2), 0x82)
        picker.addMode = false
        XCTAssertEqual(picker.encoded(pointId: 2), 2)
        XCTAssertNil(picker.encoded(pointId: 200))
        XCTAssertEqual(P.bomChipKind(slotCode: 0), .mandatoryBadge(slotCode: 0))
        XCTAssertEqual(P.bomChipKind(slotCode: 3), .mandatoryBadge(slotCode: 3))
        XCTAssertEqual(P.bomChipKind(slotCode: 4), .removable(slotCode: 4))
        XCTAssertEqual(P.bomChipKind(slotCode: nil), .statusOnly)
    }

    func testPendingExactlyOnceNoPrematureSuccess() {
        var pending = PendingOutfitAction()
        XCTAssertTrue(pending.isPending)
        XCTAssertNil(pending.result)
        XCTAssertNil(pending.consumeNotice())
        XCTAssertTrue(
            pending.resolve(.success(itemCount: 1, detail: "Wearing Hat"))
        )
        XCTAssertFalse(pending.resolve(.failed(reason: "late")))
        XCTAssertEqual(
            pending.result, .success(itemCount: 1, detail: "Wearing Hat")
        )
        XCTAssertEqual(pending.consumeNotice(), "Wearing Hat")
        XCTAssertNil(pending.consumeNotice())
    }

    func testAttachmentPointCatalogCoversDefaultBodyAndHudPoints() {
        XCTAssertEqual(P.attachmentPoints.count, 56) // 0...55
        XCTAssertEqual(Set(P.attachmentPoints.map(\.id)).count, 56)
        XCTAssertEqual(P.attachmentPoints.first?.id, 0)
        XCTAssertEqual(P.hudAttachmentPoints.map(\.id), Array(31 ... 38))
        XCTAssertEqual(P.bodyAttachmentPoints.count, 48)
        let picker = P.AttachmentPicker(itemName: "Sword")
        XCTAssertEqual(picker.encoded(pointId: 6), 6 | 0x80)
    }
}
