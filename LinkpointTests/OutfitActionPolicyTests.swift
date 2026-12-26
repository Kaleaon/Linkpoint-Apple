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

    func testClassifyWornAttachmentPlacesHudInHudAndBodyOrUnresolvedInBody() {
        XCTAssertEqual(P.classifyWornAttachment(isHud: true), .hud)
        XCTAssertEqual(P.classifyWornAttachment(isHud: false), .body)
        XCTAssertEqual(P.classifyWornAttachment(isHud: nil), .body)
    }

    func testSavedOutfitItemActionsWearableLayering() {
        func worn(_ slot: Int, _ id: UUID) -> WornWearableInfo {
            WornWearableInfo(
                slotCode: slot, slotLabel: "S\(slot)", itemId: id,
                assetId: nil, name: "W", isBodyPart: slot <= 3,
                isMandatoryBodyPart: slot <= 3
            )
        }
        // Unworn shirt link: Add primary, layering supported.
        let shirt = InventoryItemInfo(
            id: UUID(), parentId: UUID(), name: "Blue Shirt",
            assetType: 5, description: "", assetId: nil,
            invType: 18, flags: 4
        )
        let shirtLink = InventoryItemInfo(
            id: UUID(), parentId: UUID(), name: "Link",
            assetType: 24, description: "", assetId: shirt.id
        )
        let snap = snapshot([shirt, shirtLink])
        let unworn = P.resolveSavedOutfitItemActions(
            snapshot: snap, item: shirtLink, worn: [],
            wornAttachmentIds: []
        )
        XCTAssertEqual(unworn.resolvedName, "Blue Shirt")
        XCTAssertEqual(unworn.typeLabel, "Shirt")
        XCTAssertFalse(unworn.isWorn)
        XCTAssertTrue(unworn.supportsLayering)
        XCTAssertEqual(unworn.primaryAction, .add)
        XCTAssertTrue(unworn.canAdd)
        XCTAssertTrue(unworn.canWearReplace)
        XCTAssertFalse(unworn.canTakeOffOrDetach)
        XCTAssertTrue(unworn.canRemoveFromOutfit)
        XCTAssertTrue(unworn.hasOverflowActions)
        // Non-link original wearable in the outfit folder:
        // wearable verbs stay, removal must not (deleting it
        // would destroy the original asset; Android
        // 285b678f case 10).
        let original = P.resolveSavedOutfitItemActions(
            snapshot: snap, item: shirt, worn: [],
            wornAttachmentIds: []
        )
        XCTAssertTrue(original.isWearable)
        XCTAssertEqual(original.primaryAction, .add)
        XCTAssertTrue(original.canAdd)
        XCTAssertTrue(original.canWearReplace)
        XCTAssertFalse(original.canRemoveFromOutfit)
        XCTAssertTrue(original.hasOverflowActions)
        // Worn via link target: Take Off primary + gate open.
        let wornState = P.resolveSavedOutfitItemActions(
            snapshot: snap, item: shirtLink,
            worn: [worn(4, shirt.id)], wornAttachmentIds: []
        )
        XCTAssertTrue(wornState.isWorn)
        XCTAssertEqual(wornState.primaryAction, .takeOff)
        XCTAssertTrue(wornState.canTakeOffOrDetach)
        XCTAssertTrue(wornState.canWearReplace)
        // Mandatory shape: no layering, take-off gate shut.
        let shape = InventoryItemInfo(
            id: UUID(), parentId: UUID(), name: "Shape",
            assetType: 13, description: "", assetId: nil,
            invType: 18, flags: 0
        )
        let shapeSnap = snapshot([shape])
        let shapeState = P.resolveSavedOutfitItemActions(
            snapshot: shapeSnap, item: shape,
            worn: [worn(0, shape.id)], wornAttachmentIds: []
        )
        XCTAssertTrue(shapeState.isMandatoryBodyPart)
        XCTAssertFalse(shapeState.supportsLayering)
        XCTAssertFalse(shapeState.canAdd)
        XCTAssertFalse(shapeState.canTakeOffOrDetach)
        // Physics (slot 15): single layer, Wear primary.
        let physics = InventoryItemInfo(
            id: UUID(), parentId: UUID(), name: "Physics",
            assetType: 5, description: "", assetId: nil,
            invType: 18, flags: 15
        )
        let physicsState = P.resolveSavedOutfitItemActions(
            snapshot: snapshot([physics]), item: physics, worn: [],
            wornAttachmentIds: []
        )
        XCTAssertFalse(physicsState.supportsLayering)
        XCTAssertEqual(physicsState.primaryAction, .wear)
    }

    func testSavedOutfitItemActionsAttachmentAndOther() {
        let hat = item(UUID(), type: 49)
        let snap = snapshot([hat])
        let unworn = P.resolveSavedOutfitItemActions(
            snapshot: snap, item: hat, worn: [], wornAttachmentIds: []
        )
        XCTAssertTrue(unworn.isAttachment)
        XCTAssertEqual(unworn.typeLabel, "Mesh")
        XCTAssertEqual(unworn.primaryAction, .add)
        let attached = P.resolveSavedOutfitItemActions(
            snapshot: snap, item: hat, worn: [],
            wornAttachmentIds: [hat.id]
        )
        XCTAssertTrue(attached.isWorn)
        XCTAssertEqual(attached.primaryAction, .detach)
        XCTAssertTrue(attached.canTakeOffOrDetach)
        // COF link alone also marks attached.
        let cofId = UUID()
        let cofLink = InventoryItemInfo(
            id: UUID(), parentId: cofId, name: "Hat link",
            assetType: 24, description: "", assetId: hat.id
        )
        let cofSnap = InventorySnapshot(
            folders: [cofId: InventoryFolderInfo(
                id: cofId, parentId: nil, name: "Current Outfit",
                typeDefault: 46, version: 1
            )],
            items: [cofId: [cofLink], UUID(): [hat]]
        )
        XCTAssertTrue(P.isItemAttached(
            snapshot: cofSnap, item: hat, wornAttachmentIds: []
        ))
        // Non-link original non-wearable: no primary action,
        // no removal, no overflow (Android 285b678f case 11).
        let note = item(UUID(), type: 7)
        let noteState = P.resolveSavedOutfitItemActions(
            snapshot: snapshot([note]), item: note, worn: [],
            wornAttachmentIds: []
        )
        XCTAssertEqual(noteState.primaryAction, .none)
        XCTAssertEqual(noteState.typeLabel, "Notecard")
        XCTAssertFalse(noteState.canAdd)
        XCTAssertFalse(noteState.canWearReplace)
        XCTAssertFalse(noteState.canTakeOffOrDetach)
        XCTAssertFalse(noteState.canRemoveFromOutfit)
        XCTAssertFalse(noteState.hasOverflowActions)
        // The same notecard as an AT_LINK entry: removal and
        // overflow return (only the link is deleted).
        let noteLink = InventoryItemInfo(
            id: UUID(), parentId: UUID(), name: "Note link",
            assetType: 24, description: "", assetId: note.id
        )
        let noteLinkState = P.resolveSavedOutfitItemActions(
            snapshot: snapshot([note, noteLink]), item: noteLink,
            worn: [], wornAttachmentIds: []
        )
        XCTAssertEqual(noteLinkState.primaryAction, .none)
        XCTAssertTrue(noteLinkState.canRemoveFromOutfit)
        XCTAssertTrue(noteLinkState.hasOverflowActions)
    }

    // Mirror cycle 795: FT_OUTFIT 47 + library-copy rollback
    // (Android 1aa7509a).
    func testLibraryOutfitDestinationIsFtOutfit47() {
        XCTAssertEqual(OutfitsPresentationLogic.outfitFolderType, 47)
        XCTAssertEqual(LibraryOutfitCopyPolicy.destinationFolderType, 47)
        let typed = InventoryFolderInfo(
            id: UUID(), parentId: nil, name: "Starter Outfit",
            typeDefault: 47, version: 1
        )
        let legacy = InventoryFolderInfo(
            id: UUID(), parentId: nil, name: "Old Outfit",
            typeDefault: -1, version: 1
        )
        XCTAssertTrue(OutfitsPresentationLogic.isOutfitFolder(typed))
        XCTAssertFalse(OutfitsPresentationLogic.isOutfitFolder(legacy))
    }

    func testLibraryCopyOutrightFailureRollsBackPurgeThenRemove() {
        XCTAssertEqual(
            LibraryOutfitCopyPolicy.rollbackSteps(
                createdDestinationId: UUID(),
                failureMessage: "Inventory copy rejected"
            ),
            [.purgeDestination, .removeDestination]
        )
    }

    func testLibraryCopyPartialSuccessAndPreExistingKeepFolder() {
        // Partial copy success: no failure, destination kept.
        XCTAssertTrue(LibraryOutfitCopyPolicy.rollbackSteps(
            createdDestinationId: UUID(), failureMessage: nil
        ).isEmpty)
        // Pre-existing destination: never rolled back.
        XCTAssertTrue(LibraryOutfitCopyPolicy.rollbackSteps(
            createdDestinationId: nil,
            failureMessage: "Inventory copy rejected"
        ).isEmpty)
    }

    func testLibraryCopyRollbackFailurePreservesOriginalFailure() {
        for purge in [true, false] {
            for remove in [true, false] {
                XCTAssertEqual(
                    LibraryOutfitCopyPolicy.reportedFailure(
                        originalFailure: "Inventory copy rejected",
                        purgeSucceeded: purge,
                        removeSucceeded: remove
                    ),
                    "Inventory copy rejected"
                )
            }
        }
    }
}

final class OutfitUpdatingFolderStatusLabelsTests: XCTestCase {
    func testEnglishStatusNamesTheFolder() {
        XCTAssertEqual(
            OutfitUpdatingFolderStatusLabels.english
                .status(folderName: "Evening Look"),
            "Updating Evening Look…"
        )
    }

    func testResolveUsesLocalizedTemplate() {
        let labels = OutfitUpdatingFolderStatusLabels
            .resolve { _ in "{name} wird aktualisiert…" }
        XCTAssertEqual(
            labels.status(folderName: "Abendlook"),
            "Abendlook wird aktualisiert…"
        )
    }

    func testResolveDegradesToEnglish() {
        for bad in ["", "  ",
                    "shell.outfits.updating_folder_status",
                    "outfits_updating_folder_status",
                    "Updating…", "Updating %1$@…",
                    "Updating {name} {name}…",
                    "Updating {name}\u{0007}…"] {
            let labels = OutfitUpdatingFolderStatusLabels
                .resolve { _ in bad }
            XCTAssertEqual(labels, .english)
        }
    }

    func testTypedKeyAndAllKeys() {
        XCTAssertEqual(
            L10n.Shell.Outfits.updatingFolderStatus
                .rawValue,
            "shell.outfits.updating_folder_status"
        )
        XCTAssertTrue(
            L10n.Shell.Outfits.allKeys.contains(
                L10n.Shell.Outfits.updatingFolderStatus
            )
        )
    }
}

final class PersonaSwitchFailureTests: XCTestCase {
    func testKeysAndEnglishFallbacks() {
        let cases: [(PersonaSwitchFailure, String, String)] = [
            (.aoSetNotFound(label: "Missing AO"),
             "roleplay.persona_switch.error.ao_not_found",
             "AO set \"Missing AO\" not found"),
            (.titlerZeroChannel,
             "roleplay.persona_switch.error.titler_zero_channel",
             "Titler command must use a non-zero channel"),
            (.titlerNotConnected,
             "roleplay.persona_switch.error.titler_not_connected",
             "Not connected to send titler command"),
            (.titlerCommandFailed(detail: nil),
             "roleplay.persona_switch.error.titler_failed",
             "Titler command failed"),
            (.outfitNotConnected,
             "roleplay.persona_switch.error.outfit_not_connected",
             "Not connected to wear outfit"),
            (.outfitEquipFailed(detail: nil),
             "roleplay.persona_switch.error.outfit_failed",
             "Failed to wear outfit"),
        ]
        for (failure, key, english) in cases {
            XCTAssertEqual(failure.localizationKey, key)
            XCTAssertEqual(failure.englishFallback, english)
            XCTAssertEqual(
                failure.message { _, fallback in fallback },
                english
            )
        }
    }

    func testNonBlankDetailPassesThroughVerbatim() {
        for failure in [
            PersonaSwitchFailure.titlerCommandFailed(
                detail: "Channel busy"
            ),
            .outfitEquipFailed(detail: "Outfit equip failed"),
        ] {
            XCTAssertNil(failure.localizationKey)
            XCTAssertEqual(
                failure.message { _, _ in "localized" },
                failure.englishFallback
            )
        }
    }

    func testBlankDetailUsesLocalizedFallback() {
        for failure in [
            PersonaSwitchFailure.titlerCommandFailed(
                detail: "  "
            ),
            .outfitEquipFailed(detail: ""),
        ] {
            XCTAssertNotNil(failure.localizationKey)
        }
    }

    func testAoTemplateAndDegradation() {
        let failure = PersonaSwitchFailure.aoSetNotFound(
            label: "Missing AO"
        )
        XCTAssertEqual(
            failure.message { _, _ in
                "AO-Set \"{name}\" nicht gefunden"
            },
            "AO-Set \"Missing AO\" nicht gefunden"
        )
        for bad in ["", "  ",
                    "roleplay.persona_switch.error.ao_not_found",
                    "AO fehlt", "AO {name} {name}"] {
            XCTAssertEqual(
                failure.message { _, _ in bad },
                "AO set \"Missing AO\" not found"
            )
        }
    }
}
