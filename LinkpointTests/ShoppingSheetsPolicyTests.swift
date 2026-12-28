// XCTest goldens for ShoppingSheetsPolicy.swift (mirror
// cycle 463, Android PR #117B shell half). Android source:
// ShoppingSheetsAndUnpackTest.kt in c99b1162, plus the
// ViewerHost/BuildStudio/InfoScreens shell logic it pins.
// UNVERIFIED-ON-APPLE: no Xcode on the Linux VM; goldens
// cross-checked by the cycle-463 python vectors.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class ShoppingSheetsPolicyTests: XCTestCase {
    func testAffordabilityAndRemainingBalance() {
        XCTAssertEqual(ObjectBuySheetLogic.formatLinden(1420), "1,420")
        XCTAssertEqual(ObjectBuySheetLogic.formatLinden(250), "250")
        XCTAssertEqual(ObjectBuySheetLogic.formatLinden(1_000_000), "1,000,000")
        XCTAssertEqual(ObjectBuySheetLogic.remainingBalance(balance: 1420, price: 250), 1170)
        XCTAssertFalse(ObjectBuySheetLogic.isUnaffordable(balance: 1420, price: 250))
        XCTAssertFalse(ObjectBuySheetLogic.isUnaffordable(balance: 250, price: 250))
        XCTAssertEqual(ObjectBuySheetLogic.remainingBalance(balance: 200, price: 250), -50)
        XCTAssertTrue(ObjectBuySheetLogic.isUnaffordable(balance: 200, price: 250))
        XCTAssertFalse(ObjectBuySheetLogic.isUnaffordable(balance: 0, price: 0))
        XCTAssertFalse(ObjectBuySheetLogic.isUnaffordable(balance: nil, price: 250))
        XCTAssertNil(ObjectBuySheetLogic.remainingBalance(balance: nil, price: 250))
        XCTAssertEqual(ObjectBuySheetLogic.remainingFormatted(balance: 200, price: 250), "-L$50")
        XCTAssertEqual(ObjectBuySheetLogic.balanceFormatted(balance: nil), "—")
        XCTAssertEqual(ObjectBuySheetLogic.clampedPrice(-5), 0)
    }

    func testNextOwnerPermsAndDeliverySummary() {
        XCTAssertEqual(ObjectBuySheetLogic.formatNextOwnerPerms(mask: 0x0000_C000), "Copy · Modify")
        XCTAssertEqual(ObjectBuySheetLogic.formatNextOwnerPerms(mask: 0x0000_8000), "Copy")
        XCTAssertEqual(ObjectBuySheetLogic.formatNextOwnerPerms(mask: 0x0000_A000), "Copy · Transfer")
        XCTAssertEqual(
            ObjectBuySheetLogic.formatNextOwnerPerms(mask: 0x0000_E000),
            "Copy · Modify · Transfer"
        )
        XCTAssertEqual(ObjectBuySheetLogic.formatNextOwnerPerms(mask: 0), "No transfer")
        XCTAssertTrue(ObjectBuySheetLogic.deliverySummary(saleType: 1, objectName: "Vase")
            .lowercased().contains("original"))
        XCTAssertTrue(ObjectBuySheetLogic.deliverySummary(saleType: 2, objectName: "Jacket")
            .contains("Received Items"))
        XCTAssertTrue(ObjectBuySheetLogic.deliverySummary(
            saleType: 3, objectName: "Cyberpunk Vendor"
        ).contains("Cyberpunk Vendor"))
        XCTAssertTrue(ObjectBuySheetLogic.deliverySummary(saleType: 3, objectName: " ")
            .contains("Purchased Contents"))
    }

    func testBuySheetCopyAndFeedback() {
        XCTAssertEqual(ObjectBuySheetLogic.contentsCountLabel(count: nil), "Contents (loading…)")
        XCTAssertEqual(ObjectBuySheetLogic.contentsCountLabel(count: 1), "Contents (1 item)")
        XCTAssertEqual(ObjectBuySheetLogic.contentsCountLabel(count: 3), "Contents (3 items)")
        XCTAssertEqual(
            ObjectBuySheetLogic.emptyContentsText(saleType: 3),
            "No contained items reported for this object."
        )
        XCTAssertEqual(ObjectBuySheetLogic.confirmTitle(submitting: false, price: 250),
                       "Confirm Buy L$250")
        XCTAssertEqual(ObjectBuySheetLogic.confirmTitle(submitting: true, price: 250),
                       "Processing…")
        XCTAssertFalse(ObjectBuySheetLogic.confirmEnabled(
            submitting: true, balance: 999, price: 1
        ))
        XCTAssertEqual(
            ObjectBuySheetLogic.feedbackError(
                for: .insufficientBalance(balance: 200, price: 250)
            ),
            "Insufficient balance (have L$200, need L$250)."
        )
        XCTAssertEqual(
            ObjectBuySheetLogic.feedbackError(for: .disconnected),
            "Not connected to simulator."
        )
        XCTAssertEqual(ObjectBuySheetLogic.taskItemSymbol(assetType: 0), "photo")
        XCTAssertEqual(ObjectBuySheetLogic.taskItemSymbol(assetType: 10),
                       "chevron.left.forwardslash.chevron.right")
        XCTAssertEqual(ObjectBuySheetLogic.taskItemSymbol(assetType: 99),
                       "slider.horizontal.3")
    }

    func testObjectBuySheetGuardrailGateSoftWarningHardBlockAndFreeItem() {
        let nowMs: Int64 = 1_766_664_000_000
        let objectId = UUID(uuidString: "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee")!
        let priorSpend = PaymentNotice(
            id: 1,
            direction: .outgoing,
            status: .confirmed,
            targetId: objectId,
            targetName: "Cyberpunk Vendor",
            isResident: false,
            ownerName: nil,
            amount: 400,
            description: "",
            simulatorMessage: "",
            balanceAfter: nil,
            timestampMs: nowMs - 10_000
        )

        // Soft warning: confirm disabled until acknowledged.
        let softConfig = LindenSpendGuardrailConfig(
            dailyCapLinden: 500,
            singlePaymentThresholdLinden: 200,
            mode: .softWarning,
            duplicateWindowSeconds: 60
        )
        let unackedSoft = ObjectBuySheetLogic.spendGuardrailGate(
            price: 200,
            objectId: objectId,
            objectName: "Cyberpunk Vendor",
            ledger: [priorSpend],
            config: softConfig,
            acknowledged: false,
            nowMs: nowMs
        )
        XCTAssertFalse(unackedSoft.canSend)
        XCTAssertTrue(unackedSoft.evaluation.requiresExplicitConfirmation)
        XCTAssertFalse(unackedSoft.bannerMessages.isEmpty)
        XCTAssertFalse(
            ObjectBuySheetLogic.confirmEnabled(
                submitting: false,
                balance: 1_000,
                price: 200,
                guardrailGate: unackedSoft
            )
        )

        let ackedSoft = ObjectBuySheetLogic.spendGuardrailGate(
            price: 200,
            objectId: objectId,
            objectName: "Cyberpunk Vendor",
            ledger: [priorSpend],
            config: softConfig,
            acknowledged: true,
            nowMs: nowMs
        )
        XCTAssertTrue(ackedSoft.canSend)
        XCTAssertTrue(
            ObjectBuySheetLogic.confirmEnabled(
                submitting: false,
                balance: 1_000,
                price: 200,
                guardrailGate: ackedSoft
            )
        )

        // Hard block: confirm stays disabled even if acknowledged is true.
        let hardConfig = LindenSpendGuardrailConfig(
            dailyCapLinden: 500,
            singlePaymentThresholdLinden: 200,
            mode: .hardBlock,
            duplicateWindowSeconds: 60
        )
        let hardGate = ObjectBuySheetLogic.spendGuardrailGate(
            price: 200,
            objectId: objectId,
            objectName: "Cyberpunk Vendor",
            ledger: [priorSpend],
            config: hardConfig,
            acknowledged: true,
            nowMs: nowMs
        )
        XCTAssertFalse(hardGate.canSend)
        XCTAssertNotNil(hardGate.blockedMessage)
        XCTAssertFalse(
            ObjectBuySheetLogic.confirmEnabled(
                submitting: false,
                balance: 1_000,
                price: 200,
                guardrailGate: hardGate
            )
        )

        // Free objects (L$0) never trip spend guardrails even in hard-block mode.
        let freeGate = ObjectBuySheetLogic.spendGuardrailGate(
            price: 0,
            objectId: objectId,
            objectName: "Free Gift",
            ledger: [priorSpend],
            config: hardConfig,
            acknowledged: false,
            nowMs: nowMs
        )
        XCTAssertTrue(freeGate.canSend)
        XCTAssertTrue(freeGate.bannerMessages.isEmpty)
        XCTAssertTrue(
            ObjectBuySheetLogic.confirmEnabled(
                submitting: false,
                balance: 0,
                price: 0,
                guardrailGate: freeGate
            )
        )
    }

    func testUnconfirmedRetainsBoxLocalId() {
        let state = UnpackProgressState.unconfirmed(
            itemName: "Starter Box", reason: "Kept in-world", boxLocalId: 12345
        )
        XCTAssertEqual(state.title, "Copy unconfirmed — box kept in-world")
        XCTAssertEqual(state.detail, "Kept in-world")
        if case .unconfirmed(let name, _, let boxLocalId) = state {
            XCTAssertEqual(name, "Starter Box")
            XCTAssertEqual(boxLocalId, 12345)
        } else {
            XCTFail("expected unconfirmed")
        }
    }

    func testSafeUnpackVerification() {
        let dest = UUID()
        let old = UUID()
        let fresh = UUID()
        let other = UUID()
        let confirmed = SafeUnpackPolicy.confirmedIds(
            delivered: [(old, dest), (fresh, dest), (other, UUID())],
            destinationFolderId: dest, preExistingIds: [old]
        )
        XCTAssertEqual(confirmed, [fresh])

        var tracker = UnpackVerificationTracker(expectedCount: 3)
        XCTAssertEqual(tracker.tick(elapsedMs: 250, arrived: 1), .keepWaiting)
        XCTAssertEqual(tracker.tick(elapsedMs: 500, arrived: 1), .keepWaiting)
        XCTAssertEqual(tracker.tick(elapsedMs: 750, arrived: 1), .keepWaiting)
        XCTAssertEqual(tracker.tick(elapsedMs: 1000, arrived: 1), .stop(confirmed: 1))

        var full = UnpackVerificationTracker(expectedCount: 2)
        XCTAssertEqual(full.tick(elapsedMs: 250, arrived: 2), .stop(confirmed: 2))
        var none = UnpackVerificationTracker(expectedCount: 2)
        XCTAssertEqual(none.tick(elapsedMs: 8000, arrived: 0), .stop(confirmed: 0))

        XCTAssertEqual(
            UnpackVerificationTracker.finalState(
                confirmed: 0, copied: 2, boxName: "Box", boxLocalId: 7
            ),
            .unconfirmed(
                itemName: "Box",
                reason: SafeUnpackPolicy.unconfirmedReason(boxName: "Box"),
                boxLocalId: 7
            )
        )
        XCTAssertEqual(
            UnpackVerificationTracker.finalState(
                confirmed: 1, copied: 2, boxName: "Box", boxLocalId: 7
            ),
            .done(itemName: "Box", summary: "Verified 1 of 2 items in \"Box\".")
        )
    }

    func testRefreshAndContentsPolicies() {
        XCTAssertTrue(InventoryRefreshPolicy.shouldFetch(loaded: true, isForcedRefresh: true))
        XCTAssertFalse(InventoryRefreshPolicy.shouldFetch(loaded: true, isForcedRefresh: false))
        XCTAssertTrue(InventoryRefreshPolicy.shouldFetch(loaded: false, isForcedRefresh: false))
        XCTAssertFalse(InventoryRefreshPolicy.showRefreshButton(isGlobalSearch: true))
        XCTAssertFalse(InventoryRefreshPolicy.refreshEnabled(loading: true, mutationBusy: false))
        XCTAssertEqual(ContentsActionsPolicy.containerName(inspectName: nil, localId: 42),
                       "Prim #42")
        XCTAssertEqual(ContentsActionsPolicy.containerName(inspectName: "Vendor", localId: 42),
                       "Vendor")
        XCTAssertEqual(
            ContentsActionsPolicy.copiedAndWearingStatus(containerName: "Box", worn: 0),
            "Copied into \"Box\" (no wearable items ready yet)"
        )
        XCTAssertTrue(ContentsActionsPolicy.deleteConfirmText(name: "Hat")
            .contains("cannot be undone for no-copy items"))
    }

    func testObjectSaleMetadataAndSaleTypeLabels() {
        XCTAssertFalse(ObjectBuySheetLogic.isForSale(saleType: 0))
        XCTAssertTrue(ObjectBuySheetLogic.isForSale(saleType: 1))
        XCTAssertTrue(ObjectBuySheetLogic.isForSale(saleType: 2))
        XCTAssertTrue(ObjectBuySheetLogic.isForSale(saleType: 3))
        XCTAssertFalse(ObjectBuySheetLogic.isForSale(saleType: 4))

        XCTAssertEqual(ObjectBuySheetLogic.saleTypeLabel(for: 0), "Not for sale")
        XCTAssertEqual(ObjectBuySheetLogic.saleTypeLabel(for: 1), "Original")
        XCTAssertEqual(ObjectBuySheetLogic.saleTypeLabel(for: 2), "Copy")
        XCTAssertEqual(ObjectBuySheetLogic.saleTypeLabel(for: 3), "Contents")

        let objId = UUID()
        let groupId = UUID()
        let groupSale = ObjectSaleMetadata(
            objectId: objId,
            name: "Group Vendor",
            description: "Sells copy",
            ownerId: GroupOwnedObjectOwnerResolver.nilUUID,
            groupId: groupId,
            saleType: 2,
            salePrice: 50
        )
        XCTAssertTrue(groupSale.isForSale)
        XCTAssertTrue(groupSale.isGroupOwned)
        XCTAssertEqual(groupSale.saleTypeLabel, "Copy")
    }

    @MainActor
    func testCommerceInventoryStoreBuyObjectGatingAndLiveCallback() async {
        let selfId = UUID()
        let objId = UUID()
        let destFolderId = UUID()

        let store = CommerceInventoryStore()
        store.maintainerLiveTransfersEnabled = false

        // Disconnected returns .disconnected.
        let disconnected = await store.buyObject(
            objectId: objId, localId: 10, saleType: 2, salePrice: 25, objectName: "Jacket"
        )
        if case .disconnected = disconnected {
            // Expected
        } else {
            XCTFail("Expected .disconnected when no session is bound")
        }

        // Not-for-sale (saleType 0) rejected locally.
        store.bindSession(gridKey: "osgrid", name: "Shopper Resident", agentId: selfId)
        store.applyLindenBalance(100)
        let notForSale = await store.buyObject(
            objectId: objId, localId: 10, saleType: 0, salePrice: 0, objectName: "Bench"
        )
        if case .invalidSale(let reason) = notForSale {
            XCTAssertTrue(reason.lowercased().contains("not for sale"))
        } else {
            XCTFail("Expected .invalidSale for saleType 0")
        }

        // Insufficient balance rejected locally.
        let unaffordable = await store.buyObject(
            objectId: objId, localId: 10, saleType: 2, salePrice: 250, objectName: "Expensive Jacket"
        )
        if case .insufficientBalance(let balance, let price) = unaffordable {
            XCTAssertEqual(balance, 100)
            XCTAssertEqual(price, 250)
        } else {
            XCTFail("Expected .insufficientBalance")
        }

        // Paid buy on Agni is gated when maintainer flag is off (never calls onBuyObject).
        var buyCalls = 0
        var refreshCalls = 0
        store.onBuyObject = { _, _, _, _, _ in
            buyCalls += 1
            return .sent(destinationFolderId: destFolderId, notice: nil)
        }
        store.onRequestBalanceRefresh = { refreshCalls += 1 }
        store.bindSession(gridKey: "agni", name: "Shopper Resident", agentId: selfId)
        store.applyLindenBalance(100)
        let agniGated = await store.buyObject(
            objectId: objId, localId: 10, saleType: 2, salePrice: 25, objectName: "Jacket"
        )
        if case .invalidSale = agniGated {
            XCTAssertEqual(buyCalls, 0)
        } else {
            XCTFail("Expected paid purchase on Agni to be gated")
        }

        // Paid buy on OpenSim calls onBuyObject and refreshes balance on .sent.
        store.bindSession(gridKey: "osgrid", name: "Shopper Resident", agentId: selfId)
        store.applyLindenBalance(100)
        let osgridBuy = await store.buyObject(
            objectId: objId, localId: 10, saleType: 2, salePrice: 25, objectName: "Jacket"
        )
        if case .sent(let folderId, _) = osgridBuy {
            XCTAssertEqual(folderId, destFolderId)
        } else {
            XCTFail("Expected .sent on osgrid")
        }
        XCTAssertEqual(buyCalls, 1)
        XCTAssertEqual(refreshCalls, 1)
    }

    @MainActor
    func testCommerceInventoryStoreBuyObjectByLocalIdEnforcesGridPolicyAndRefreshesBalance() async {
        let selfId = UUID()
        let destFolderId = UUID()
        let store = CommerceInventoryStore()
        store.maintainerLiveTransfersEnabled = false
        store.applyBaseCapabilities(.allLive)

        var localBuyCalls = 0
        var refreshCalls = 0
        store.onBuyObjectByLocalId = { localId, saleType, salePrice, _ in
            localBuyCalls += 1
            XCTAssertEqual(localId, 42)
            XCTAssertEqual(saleType, 2)
            XCTAssertEqual(salePrice, 30)
            return .sent(destinationFolderId: destFolderId, notice: nil)
        }
        store.onRequestBalanceRefresh = { refreshCalls += 1 }

        // Paid purchase on Agni is blocked when maintainer flag is off.
        store.bindSession(gridKey: "agni", name: "Shopper Resident", agentId: selfId)
        store.applyLindenBalance(100)
        let agniBlocked = await store.buyObject(localId: 42, saleType: 2, salePrice: 30)
        if case .invalidSale = agniBlocked {
            XCTAssertEqual(localBuyCalls, 0)
            XCTAssertEqual(refreshCalls, 0)
        } else {
            XCTFail("Expected Agni paid purchase via buyObject(localId:) to be gated")
        }

        // Paid purchase on OpenSim invokes onBuyObjectByLocalId and refreshes balance on .sent.
        store.bindSession(gridKey: "osgrid", name: "Shopper Resident", agentId: selfId)
        store.applyLindenBalance(100)
        let osgridSent = await store.buyObject(localId: 42, saleType: 2, salePrice: 30)
        if case .sent(let folderId, _) = osgridSent {
            XCTAssertEqual(folderId, destFolderId)
        } else {
            XCTFail("Expected .sent on osgrid via buyObject(localId:)")
        }
        XCTAssertEqual(localBuyCalls, 1)
        XCTAssertEqual(refreshCalls, 1)
    }
}

final class ObjectBuyNextOwnerPermLabelsTests: XCTestCase {
    func testLocalizedLabelsRenderInMaskOrder() {
        let labels = ObjectBuyNextOwnerPermLabels(
            copy: "Kopie", modify: "Ändern",
            transfer: "Übertragung",
            noTransfer: "Keine Übertragung"
        )
        XCTAssertEqual(
            ObjectBuySheetLogic.formatNextOwnerPerms(
                mask: 0x0000_E000, labels: labels
            ),
            "Kopie · Ändern · Übertragung"
        )
        XCTAssertEqual(
            ObjectBuySheetLogic.formatNextOwnerPerms(
                mask: 0, labels: labels
            ),
            "Keine Übertragung"
        )
        XCTAssertEqual(
            ObjectBuySheetLogic.formatNextOwnerPerms(mask: 0),
            "No transfer"
        )
    }

    func testResolveDegradesPerField() {
        let labels = ObjectBuyNextOwnerPermLabels.resolve { key in
            switch key.rawValue {
            case "shell.common.copy": return "Kopieren"
            case "shell.upload.modify": return "  "
            case "shell.upload.transfer":
                return "shell.upload.transfer"
            default: return "Keine %1$@ Übertragung"
            }
        }
        XCTAssertEqual(labels.copy, "Kopieren")
        XCTAssertEqual(labels.modify, "Modify")
        XCTAssertEqual(labels.transfer, "Transfer")
        XCTAssertEqual(labels.noTransfer, "No transfer")
    }
}

final class ObjectBuyDeliveryLabelsTests: XCTestCase {
    func testEnglishDefaultsMatchPreviousLiterals() {
        XCTAssertEqual(
            ObjectBuySheetLogic.deliverySummary(
                saleType: 1, objectName: "Vase"
            ),
            "Transfers original object in-world"
        )
        XCTAssertEqual(
            ObjectBuySheetLogic.deliverySummary(
                saleType: 2, objectName: "Jacket"
            ),
            "Delivers live to Received Items folder"
        )
        XCTAssertEqual(
            ObjectBuySheetLogic.deliverySummary(
                saleType: 3, objectName: "Cyberpunk Vendor"
            ),
            "Delivers live to \"Cyberpunk Vendor\" folder"
        )
        XCTAssertEqual(
            ObjectBuySheetLogic.deliverySummary(
                saleType: 3, objectName: " "
            ),
            "Delivers live to \"Purchased Contents\" folder"
        )
    }

    func testLocalizedLabelsDriveSummary() {
        let labels = ObjectBuyDeliveryLabels(
            original: "ORIG",
            contentsDefault: "DEFAULT",
            contentsNamedTemplate: "NAMED %1$@ END",
            receivedItems: "RECEIVED"
        )
        XCTAssertEqual(
            ObjectBuySheetLogic.deliverySummary(
                saleType: 1, objectName: "Vase",
                labels: labels
            ),
            "ORIG"
        )
        XCTAssertEqual(
            ObjectBuySheetLogic.deliverySummary(
                saleType: 3, objectName: "Vase",
                labels: labels
            ),
            "NAMED Vase END"
        )
        XCTAssertEqual(
            ObjectBuySheetLogic.deliverySummary(
                saleType: 3, objectName: "",
                labels: labels
            ),
            "DEFAULT"
        )
        XCTAssertEqual(
            ObjectBuySheetLogic.deliverySummary(
                saleType: 0, objectName: "Vase",
                labels: labels
            ),
            "RECEIVED"
        )
    }

    func testMalformedCatalogDegradesPerField() {
        let labels = ObjectBuyDeliveryLabels.resolve {
            key in
            switch key.rawValue {
            case "world_object_buy_delivery_original":
                return "  "
            case "world_object_buy_delivery_contents_named":
                return "No placeholder"
            case "world_object_buy_delivery_received_items":
                return "world_object_buy_delivery_received_items"
            default:
                return "OK default"
            }
        }
        XCTAssertEqual(
            labels.original,
            ObjectBuyDeliveryLabels.english.original
        )
        XCTAssertEqual(
            labels.contentsNamedTemplate,
            ObjectBuyDeliveryLabels.english
                .contentsNamedTemplate
        )
        XCTAssertEqual(
            labels.receivedItems,
            ObjectBuyDeliveryLabels.english.receivedItems
        )
        XCTAssertEqual(labels.contentsDefault, "OK default")
    }

    func testDeliveryKeysAreTyped() {
        XCTAssertEqual(
            L10n.World.objectBuyDeliveryOriginal.rawValue,
            "world_object_buy_delivery_original"
        )
        XCTAssertTrue(L10n.World.allKeys.contains(
            L10n.World.objectBuyDeliveryContentsNamed
        ))
    }
}

final class ObjectSaleTypeLabelsTests: XCTestCase {
    func testEnglishMatchesCoreLabel() {
        for code in [-1, 0, 1, 2, 3, 4] {
            XCTAssertEqual(
                ObjectSaleTypeLabels.english
                    .label(for: code),
                ObjectBuySheetLogic.saleTypeLabel(
                    for: code
                )
            )
        }
    }

    func testResolveUsesCatalogValues() {
        let labels = ObjectSaleTypeLabels.resolve {
            key in
            switch key.rawValue {
            case "inventory_properties_sale_none":
                return "NONE"
            case "inventory_properties_sale_original":
                return "ORIG"
            case "inventory_properties_sale_copy":
                return "COPY"
            case "inventory_properties_sale_contents":
                return "CONT"
            default:
                return "?"
            }
        }
        XCTAssertEqual(labels.label(for: 0), "NONE")
        XCTAssertEqual(labels.label(for: 1), "ORIG")
        XCTAssertEqual(labels.label(for: 2), "COPY")
        XCTAssertEqual(labels.label(for: 3), "CONT")
        XCTAssertEqual(labels.label(for: 99), "NONE")
    }

    func testMalformedDegradesPerField() {
        let labels = ObjectSaleTypeLabels.resolve {
            key in
            switch key.rawValue {
            case "inventory_properties_sale_none":
                return "  "
            case "inventory_properties_sale_original":
                return "inventory_properties_sale_original"
            case "inventory_properties_sale_copy":
                return "%1$@"
            default:
                return "OK contents"
            }
        }
        XCTAssertEqual(
            labels.notForSale,
            ObjectSaleTypeLabels.english.notForSale
        )
        XCTAssertEqual(
            labels.original,
            ObjectSaleTypeLabels.english.original
        )
        XCTAssertEqual(
            labels.copy,
            ObjectSaleTypeLabels.english.copy
        )
        XCTAssertEqual(labels.contents, "OK contents")
    }

    func testSaleKeysAreTyped() {
        XCTAssertEqual(
            L10n.Shell.BuildStudio.saleOriginal.rawValue,
            "inventory_properties_sale_original"
        )
        XCTAssertTrue(
            L10n.Shell.BuildStudio.allKeys.contains(
                L10n.Shell.BuildStudio.saleContents
            )
        )
    }
}

final class WorldPickLocalizedSaleLabelTests: XCTestCase {
    private func resolved(
        saleType: Int, salePrice: Int, showBuy: Bool
    ) -> WorldPickResolvedActions {
        WorldPickResolvedActions(
            object: TextModeObject(
                localId: 42, fullId: nil,
                isAvatar: false, isAnimeshRoot: false
            ),
            paymentTarget: nil,
            isAvatar: false,
            showTouch: true,
            showBuild: true,
            showScanSign: true,
            clickAction: .buy,
            isForSale: showBuy,
            saleType: saleType,
            saleTypeLabel: "Copy",
            salePrice: salePrice,
            formattedBuyLabel: showBuy
                ? "Buy " + ObjectBuySheetLogic.priceFormatted(
                    price: ObjectBuySheetLogic.clampedPrice(
                        salePrice
                    )
                )
                : nil,
            showBuy: showBuy,
            showOpen: false,
            showTake: false,
            showTakeCopy: false,
            showDerender: false,
            showTextureRefresh: false,
            showDelete: false,
            needsObjectPropertiesFetch: false,
            avatarId: nil,
            isSelfAvatar: false,
            avatarActions: []
        )
    }

    func testLocalizedSaleTypeLabelUsesLabelsNotModel() {
        let labels = ObjectSaleTypeLabels(
            notForSale: "NONE", original: "ORIG",
            copy: "COPY", contents: "CONT"
        )
        XCTAssertEqual(
            resolved(saleType: 2, salePrice: 250, showBuy: true)
                .localizedSaleTypeLabel(labels: labels),
            "COPY"
        )
        XCTAssertEqual(
            resolved(saleType: 99, salePrice: 0, showBuy: false)
                .localizedSaleTypeLabel(labels: labels),
            "NONE"
        )
    }

    func testLocalizedBuyLabelEnglishMatchesModel() {
        let pick = resolved(
            saleType: 2, salePrice: 1420, showBuy: true
        )
        XCTAssertEqual(
            pick.localizedBuyLabel(buyWord: "Buy"),
            pick.formattedBuyLabel
        )
        XCTAssertEqual(
            pick.localizedBuyLabel(buyWord: "Kaufen"),
            "Kaufen " + ObjectBuySheetLogic.priceFormatted(
                price: 1420
            )
        )
    }

    func testLocalizedBuyLabelDegradesAndGates() {
        let pick = resolved(
            saleType: 2, salePrice: 250, showBuy: true
        )
        for bad in ["", "  ", "shell.docked.area_buy_action",
                    "%1$@", "{price}"] {
            XCTAssertEqual(
                pick.localizedBuyLabel(buyWord: bad),
                pick.formattedBuyLabel
            )
        }
        XCTAssertNil(
            resolved(saleType: 0, salePrice: 0, showBuy: false)
                .localizedBuyLabel(buyWord: "Buy")
        )
    }
}
