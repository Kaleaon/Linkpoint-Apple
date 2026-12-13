// Linkpoint for iOS — inventory shopping tools tests (mirror cycle 342).
//
// XCTest goldens for the pure logic in InventoryShoppingTools.swift,
// cross-checked against the independent Python re-implementation
// /tmp/c342-ios-shopping-vectors.py (49/49 PASS), which was written
// from the ANDROID source, not from these Swift files. Where a
// vector disagrees, the Python side wins and the Swift code is
// wrong — fix the code, never the vector.
//
// Android sources: InventoryShoppingToolsUi.kt blob e9572564…,
// InventoryActionLogic.kt blob 0f92479c…, ViewerHost.kt
// unpackBoxItem (commit a60b1d1c patch), InventoryActionLogicTest.kt
// blob 6d013be9… (texture-preview decision change).

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class InventoryShoppingToolsTests: XCTestCase {
    // MARK: - Primary tap: texture opens the preview (Android test change)

    private func item(assetType: Int, name: String = "Item") -> InventoryItemInfo {
        InventoryItemInfo(
            id: UUID(), parentId: UUID(), name: name,
            assetType: assetType, description: "", assetId: UUID()
        )
    }

    func testTexturePrimaryTapOpensPreview() {
        // Android: trashedItem (assetType 0) changed from
        // OPEN_ACTION_SHEET to OPEN_TEXTURE_PREVIEW in a60b1d1c.
        XCTAssertEqual(
            InventoryActionLogic.primaryTapDecision(item(assetType: 0)),
            .openTexturePreview
        )
    }

    func testObjectPrimaryTapStillOpensActionSheet() {
        // Android: object item (assetType 6) stays OPEN_ACTION_SHEET.
        XCTAssertEqual(
            InventoryActionLogic.primaryTapDecision(item(assetType: 6, name: "Boxed Jacket")),
            .openActionSheet
        )
    }

    func testLandmarkAndNotecardDecisionsUnchanged() {
        XCTAssertEqual(
            InventoryActionLogic.primaryTapDecision(item(assetType: 3)),
            .openLandmarkTeleportConfirm
        )
        XCTAssertEqual(
            InventoryActionLogic.primaryTapDecision(item(assetType: 7)),
            .openNotecardReader
        )
    }

    func testAnimationDecisionUnchanged() {
        XCTAssertEqual(
            InventoryActionLogic.primaryTapDecision(item(assetType: 20)),
            .openActionSheet
        )
    }

    func testAssetConstants() {
        XCTAssertEqual(InventoryActionLogic.assetTexture, 0)
        XCTAssertEqual(InventoryActionLogic.assetAnimation, 20)
        XCTAssertEqual(InventoryActionLogic.assetTypeLabel(0), "Texture")
        XCTAssertEqual(InventoryActionLogic.assetTypeLabel(20), "Animation")
    }

    // MARK: - Unpack progress strings (verbatim)

    func testBannerTitlesAndDetails() {
        XCTAssertEqual(
            UnpackProgressState.working(itemName: "Boxed Jacket", stepLabel: "Rezzing box in front of avatar…").title,
            "Unpacking Boxed Jacket"
        )
        XCTAssertEqual(
            UnpackProgressState.working(itemName: "Boxed Jacket", stepLabel: "Rezzing box in front of avatar…").detail,
            "Rezzing box in front of avatar…"
        )
        XCTAssertEqual(
            UnpackProgressState.done(itemName: "Boxed Jacket", summary: "Copied 3 items into \"Boxed Jacket\".").title,
            "Unpacked Boxed Jacket"
        )
        XCTAssertEqual(
            UnpackProgressState.error(itemName: "Boxed Jacket", reason: "Not connected to a region.").title,
            "Could not unpack Boxed Jacket"
        )
        XCTAssertEqual(UnpackProgressState.idle.title, "")
        XCTAssertEqual(UnpackProgressState.idle.detail, "")
    }

    func testStepLabelsAndSummaries() {
        XCTAssertEqual(UnpackStepLabels.rezzing, "Rezzing box in front of avatar…")
        XCTAssertEqual(UnpackStepLabels.reading, "Reading contents inside box…")
        XCTAssertEqual(UnpackStepLabels.copying(3), "Creating folder & copying 3 items…")
        XCTAssertEqual(UnpackStepLabels.cleaningUp, "Cleaning up temporary box…")
        XCTAssertEqual(
            UnpackStepLabels.doneSummary(copied: 1, boxName: "Boxed Jacket"),
            "Copied 1 item into \"Boxed Jacket\"."
        )
        XCTAssertEqual(
            UnpackStepLabels.doneSummary(copied: 3, boxName: "Boxed Jacket"),
            "Copied 3 items into \"Boxed Jacket\"."
        )
        XCTAssertEqual(UnpackStepLabels.notConnected, "Not connected to a region.")
        XCTAssertEqual(
            UnpackStepLabels.boxDidNotRez,
            "Box did not rez here. Check that this parcel allows building/rezzing, or move to a sandbox."
        )
        XCTAssertEqual(
            UnpackStepLabels.noCopyableItems(boxName: "Boxed Jacket"),
            "No copyable items were found inside \"Boxed Jacket\" (it may use a touch-to-unpack script — try wearing or touching it in-world)."
        )
    }

    // MARK: - Rezzed-object matcher

    private func candidate(
        localId: Int64, parentId: Int64 = 0, isAvatar: Bool = false, name: String? = nil
    ) -> RezzedObjectCandidate {
        RezzedObjectCandidate(localId: localId, parentId: parentId, isAvatar: isAvatar, name: name)
    }

    func testMatcherSkipsBeforeAvatarAndChildren() {
        // D342.2: name is nil on iOS today, so the fallback (first
        // new non-avatar root) is what runs; the name-priority arm
        // is exercised by the next test with names supplied.
        let objects = [
            candidate(localId: 1, name: "Boxed Jacket"),
            candidate(localId: 2, isAvatar: true),
            candidate(localId: 3, parentId: 9),
            candidate(localId: 4),
            candidate(localId: 5),
        ]
        XCTAssertEqual(
            firstRezzedCandidate(beforeLocalIds: [1], objects: objects, boxName: "Boxed Jacket")?.localId, 4
        )
    }

    func testMatcherNamePriorityWhenNameAvailable() {
        let objects = [
            candidate(localId: 4, name: "Other Box"),
            candidate(localId: 5, name: "Boxed Jacket"),
        ]
        XCTAssertEqual(
            firstRezzedCandidate(beforeLocalIds: [], objects: objects, boxName: "Boxed Jacket")?.localId, 5
        )
        XCTAssertEqual(
            firstRezzedCandidate(beforeLocalIds: [], objects: objects, boxName: "BOXED JACKET")?.localId, 5
        )
    }

    func testMatcherReturnsNilWhenNothingNew() {
        let objects = [candidate(localId: 1), candidate(localId: 2, isAvatar: true)]
        XCTAssertNil(firstRezzedCandidate(beforeLocalIds: [1, 2], objects: objects, boxName: "Box"))
        XCTAssertNil(firstRezzedCandidate(beforeLocalIds: [], objects: [], boxName: "Box"))
    }

    // MARK: - RGBA row flip

    func testUprightFlip2x2() {
        // Bottom-up rows: [A B] (bottom) then [C D] (top).
        let bottomUp = Data([10, 20, 30, 255, 40, 50, 60, 255,
                             70, 80, 90, 255, 100, 110, 120, 255])
        let want = Data([70, 80, 90, 255, 100, 110, 120, 255,
                         10, 20, 30, 255, 40, 50, 60, 255])
        XCTAssertEqual(TexturePixelConversion.uprightRGBA8(bottomUp, width: 2, height: 2), want)
    }

    func testUprightFlipRejectsBadInput() {
        XCTAssertNil(TexturePixelConversion.uprightRGBA8(Data(), width: 0, height: 2))
        XCTAssertNil(TexturePixelConversion.uprightRGBA8(Data([1, 2, 3]), width: 2, height: 2))
    }

    func testTextureInfoLine() {
        XCTAssertEqual(
            TexturePixelConversion.infoLine(width: 512, height: 512, hasAlpha: true),
            "512 × 512px · RGBA (alpha)"
        )
        XCTAssertEqual(
            TexturePixelConversion.infoLine(width: 256, height: 128, hasAlpha: false),
            "256 × 128px · RGB opaque"
        )
    }

    func testZoomPanClamps() {
        XCTAssertEqual(TexturePixelConversion.clampedZoom(9), 4)
        XCTAssertEqual(TexturePixelConversion.clampedZoom(0.2), 1)
        XCTAssertEqual(
            TexturePixelConversion.clampedPan(zoom: 1, pan: CGSize(width: 50, height: 50), change: CGSize(width: 10, height: 10)),
            .zero
        )
        XCTAssertEqual(
            TexturePixelConversion.clampedPan(zoom: 2, pan: CGSize(width: 350, height: 0), change: CGSize(width: 50, height: 0)),
            CGSize(width: 360, height: 0)
        )
    }

    // MARK: - Notecard editor rules

    func testNotecardByteCount() {
        XCTAssertEqual(NotecardEditorRules.byteCount("hello"), 5)
        XCTAssertEqual(NotecardEditorRules.byteCount("Jöhn Dœ"), 9)
        XCTAssertEqual(NotecardEditorRules.byteCount(""), 0)
    }

    func testNotecardDirtyAndCanSave() {
        XCTAssertTrue(NotecardEditorRules.isDirty(isCreate: true, body: "", initialBody: ""))
        XCTAssertFalse(NotecardEditorRules.isDirty(isCreate: false, body: "abc", initialBody: "abc"))
        XCTAssertTrue(NotecardEditorRules.isDirty(isCreate: false, body: "abd", initialBody: "abc"))
        XCTAssertFalse(NotecardEditorRules.canSave(isCreate: true, title: "   ", saving: false))
        XCTAssertTrue(NotecardEditorRules.canSave(isCreate: true, title: "New Notecard", saving: false))
        XCTAssertFalse(NotecardEditorRules.canSave(isCreate: false, title: "", saving: true))
        XCTAssertTrue(NotecardEditorRules.canSave(isCreate: false, title: "", saving: false))
    }

    func testCleanedNewTitle() {
        XCTAssertEqual(NotecardEditorRules.cleanedNewTitle("   "), "New Note")
        XCTAssertEqual(NotecardEditorRules.cleanedNewTitle("  My Note  "), "My Note")
        XCTAssertEqual(NotecardEditorRules.cleanedNewTitle(String(repeating: "x", count: 100)).count, 63)
    }

    func testNotecardEditModeIdentity() {
        let folder = UUID()
        let item = item(assetType: 7, name: "Card")
        XCTAssertEqual(NotecardEditMode.create(folderId: folder).id, "create-\(folder.uuidString)")
        XCTAssertEqual(NotecardEditMode.edit(item: item, initialText: "hi").id, "edit-\(item.id.uuidString)")
        XCTAssertTrue(NotecardEditMode.create(folderId: folder).isCreate)
        XCTAssertFalse(NotecardEditMode.edit(item: item, initialText: "hi").isCreate)
        XCTAssertEqual(NotecardEditMode.create(folderId: folder).defaultTitle, "New Notecard")
        XCTAssertEqual(NotecardEditMode.edit(item: item, initialText: "hi").initialBody, "hi")
    }
}
