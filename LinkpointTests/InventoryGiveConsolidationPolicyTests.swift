// Mirror cycle 562 — XCTest mirror of Android PR #508
// (merge e00c5c5b): InventoryGiveAndFilterTest /
// InventoryPermissionsAndPropertiesTest /
// NotecardSafetyAndInventoryActionsTest give-path pins plus the
// AttachmentUiControlsTest sole-owner attach-tag pin, translated
// to the iOS consolidation policy. Not executed here: no Xcode
// on this VM — UNVERIFIED-ON-APPLE, Appetize owed (G-562-2).

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class InventoryGiveConsolidationPolicyTests: XCTestCase {
    private let itemId = UUID(uuidString:
        "11111111-AAAA-4AAA-8AAA-111111111111")!
    private let recipientId = UUID(uuidString:
        "22222222-BBBB-4BBB-8BBB-222222222222")!
    private let selfId = UUID(uuidString:
        "33333333-CCCC-4CCC-8CCC-333333333333")!
    private let txnId = UUID(uuidString:
        "44444444-DDDD-4DDD-8DDD-444444444444")!
    private let txnId2 = UUID(uuidString:
        "55555555-EEEE-4EEE-8EEE-555555555555")!

    private func request(
        entryPoint: InventoryGiveEntryPoint = .shareInventoryItem,
        isConnected: Bool = true,
        hasCircuit: Bool = true,
        isLink: Bool = false,
        canOwnerTransfer: Bool = true,
        canOwnerCopy: Bool = true,
        inTrash: Bool = false,
        recipient: UUID? = nil,
        transaction: UUID? = nil
    ) -> InventoryGiveOfferRequest {
        InventoryGiveOfferRequest(
            entryPoint: entryPoint,
            isConnected: isConnected,
            hasCircuit: hasCircuit,
            itemId: itemId,
            assetType: 6,
            itemName: "Welcome Hub",
            isLink: isLink,
            canOwnerTransfer: canOwnerTransfer,
            canOwnerCopy: canOwnerCopy,
            inTrash: inTrash,
            recipientId: recipient ?? recipientId,
            recipientName: " Bob Resident ",
            selfId: selfId,
            loginFullName: "Alice Tester",
            selfName: nil,
            transactionId: transaction ?? txnId
        )
    }

    private func plan(_ outcome: InventoryGiveOfferOutcome)
        -> InventoryGiveOfferPlan? {
        if case .send(let plan) = outcome { return plan }
        return nil
    }

    func testOnlyCanonicalPathSendsAndDelegateResolvesToIt() {
        XCTAssertEqual(InventoryGiveEntryPoint.shareInventoryItem.resolution,
                       .canonical)
        XCTAssertEqual(InventoryGiveEntryPoint.giveInventoryItem.resolution,
                       .delegateToCanonical)
        XCTAssertEqual(InventoryGiveEntryPoint.giveInventory.resolution,
                       .removed)
        XCTAssertFalse(InventoryGiveEntryPoint.giveInventory.maySend)
        // The delegate produces the identical canonical plan.
        XCTAssertEqual(
            plan(InventoryGiveConsolidationPolicy.plan(request())),
            plan(InventoryGiveConsolidationPolicy.plan(
                request(entryPoint: .giveInventoryItem)
            ))
        )
        // The removed path never sends, even when all guards pass.
        XCTAssertEqual(
            InventoryGiveConsolidationPolicy.plan(
                request(entryPoint: .giveInventory)
            ),
            .removedEntryPoint
        )
    }

    func testCopyableItemStaysAndUsesFreshTransactionId() {
        let sent = plan(InventoryGiveConsolidationPolicy.plan(request()))
        XCTAssertNotNil(sent)
        XCTAssertEqual(sent?.transactionId, txnId)
        XCTAssertNotEqual(sent?.transactionId, itemId)
        XCTAssertNotEqual(sent?.transactionId,
                          InventoryGiveConsolidationPolicy.nullUuid)
        XCTAssertEqual(sent?.dialogName, "INVENTORY_OFFERED")
        XCTAssertEqual(sent?.assetType, 6)
        XCTAssertEqual(sent?.recipientName, "Bob Resident")
        XCTAssertEqual(sent?.fromName, "Alice Tester")
        XCTAssertEqual(sent?.requiresNoCopyConfirm, false)
        XCTAssertEqual(sent?.removesLocalCopyAfterSend, false,
                       "copyable item stays in local inventory")
    }

    func testNoCopyItemRemovedLocallyAfterSend() {
        let sent = plan(InventoryGiveConsolidationPolicy.plan(
            request(canOwnerCopy: false)
        ))
        XCTAssertEqual(sent?.requiresNoCopyConfirm, true)
        XCTAssertEqual(sent?.removesLocalCopyAfterSend, true,
                       "no-copy item must be removed locally")
    }

    func testEachOfferUsesDistinctTransactionId() {
        let first = plan(InventoryGiveConsolidationPolicy.plan(request()))
        let second = plan(InventoryGiveConsolidationPolicy.plan(
            request(transaction: txnId2)
        ))
        XCTAssertNotNil(first)
        XCTAssertNotNil(second)
        if let first, let second {
            XCTAssertTrue(InventoryGiveConsolidationPolicy
                .transactionIdsAreFresh(first, second))
        }
    }

    func testTransactionIdMustNotReuseItemOrNull() {
        XCTAssertEqual(
            InventoryGiveConsolidationPolicy.plan(
                request(transaction: itemId)
            ),
            .denied(.invalidTransactionId)
        )
        XCTAssertEqual(
            InventoryGiveConsolidationPolicy.plan(request(
                transaction: InventoryGiveConsolidationPolicy.nullUuid
            )),
            .denied(.invalidTransactionId)
        )
    }

    func testGuardOrderDenials() {
        XCTAssertEqual(
            InventoryGiveConsolidationPolicy.plan(
                request(isConnected: false)
            ),
            .denied(.notConnected)
        )
        XCTAssertEqual(
            InventoryGiveConsolidationPolicy.plan(
                request(hasCircuit: false)
            ),
            .denied(.notConnected)
        )
        XCTAssertEqual(
            InventoryGiveConsolidationPolicy.plan(request(
                recipient: InventoryGiveConsolidationPolicy.nullUuid
            )),
            .denied(.invalidRecipient)
        )
        XCTAssertEqual(
            InventoryGiveConsolidationPolicy.plan(
                request(recipient: selfId)
            ),
            .denied(.selfRecipient)
        )
        XCTAssertEqual(
            InventoryGiveConsolidationPolicy.plan(request(isLink: true)),
            .denied(.isLink)
        )
        XCTAssertEqual(
            InventoryGiveConsolidationPolicy.plan(
                request(canOwnerTransfer: false)
            ),
            .denied(.noTransferPermission)
        )
        XCTAssertEqual(
            InventoryGiveConsolidationPolicy.plan(request(inTrash: true)),
            .denied(.inTrash)
        )
    }

    func testFromNameFallbackNeverForceUnwrapsLogin() {
        XCTAssertEqual(InventoryGiveConsolidationPolicy.resolvedFromName(
            loginFullName: "Alice Tester", selfName: "Alice"
        ),
        "Alice Tester")
        XCTAssertEqual(InventoryGiveConsolidationPolicy.resolvedFromName(
            loginFullName: nil, selfName: "Alice"
        ), "Alice")
        XCTAssertEqual(InventoryGiveConsolidationPolicy.resolvedFromName(
            loginFullName: "  ", selfName: nil
        ), "")
        XCTAssertEqual(InventoryGiveConsolidationPolicy.resolvedFromName(
            loginFullName: nil, selfName: nil
        ), "")
    }

    func testAttachPickerTagHasSoleModalOwner() {
        XCTAssertTrue(InventoryGiveConsolidationPolicy
            .catalogueIsCollisionFree)
        XCTAssertEqual(
            InventoryGiveConsolidationPolicy.owners(
                of: "attach_picker_mode_add"
            ),
            [.attachmentPointPicker]
        )
        XCTAssertEqual(
            InventoryGiveConsolidationPolicy.owners(
                of: "inventory_sheet_attach_slot"
            ), [.itemSheet]
        )
        XCTAssertEqual(
            InventoryGiveConsolidationPolicy.owners(
                of: "inventory_sheet_add_attachment"
            ), [.itemSheet]
        )
        XCTAssertEqual(
            InventoryGiveConsolidationPolicy.owners(
                of: "inventory_sheet_wear_attachment"
            ), [.itemSheet]
        )
        XCTAssertEqual(
            InventoryGiveConsolidationPolicy.owners(
                of: "inventory_give_send_button"
            ), [.giveSheet]
        )
    }

    func testCopyAssetUuidRowHiddenWithoutAssetUuid() {
        XCTAssertFalse(InventoryGiveConsolidationPolicy
            .showsCopyAssetUuid(assetId: nil))
        XCTAssertFalse(InventoryGiveConsolidationPolicy.showsCopyAssetUuid(
            assetId: InventoryGiveConsolidationPolicy.nullUuid
        ))
        XCTAssertTrue(InventoryGiveConsolidationPolicy
            .showsCopyAssetUuid(assetId: itemId))
        XCTAssertEqual(
            InventoryGiveConsolidationPolicy.owners(
                of: "inventory_properties_copy_asset_uuid"
            ),
            [.propertiesSheet]
        )
    }

    func testCopiedUuidNoticeUsesLocalizedTemplateOnly() {
        XCTAssertEqual(
            InventoryGiveConsolidationPolicy.copiedUuidNotice(
                template: "Copied %1$s to clipboard.", label: "Item UUID"
            ),
            "Copied Item UUID to clipboard."
        )
        XCTAssertEqual(
            InventoryGiveConsolidationPolicy.copiedUuidNotice(
                template: "%@ in die Zwischenablage kopiert.",
                label: "Item UUID"
            ),
            "Item UUID in die Zwischenablage kopiert."
        )
        XCTAssertNil(InventoryGiveConsolidationPolicy.copiedUuidNotice(
            template: "Copied to clipboard.", label: "Item UUID"
        ),
        "no placeholder means no hardcoded-English fallback")
        XCTAssertNil(InventoryGiveConsolidationPolicy.copiedUuidNotice(
            template: "%1$s %1$s", label: "Item UUID"
        ))
        XCTAssertEqual(InventoryGiveConsolidationPolicy.minimumTouchTargetPoints,
                       44)
    }
}
