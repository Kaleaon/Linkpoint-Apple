import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class BuyLandCovenantPurchaseErrorPolicyTests: XCTestCase {
    typealias P = BuyLandCovenantPurchaseErrorPolicy

    func testConstantsMatchAndroid() {
        XCTAssertEqual(P.covenantReplyTimeoutMs, 8_000)
        XCTAssertEqual(P.retryMinHeightPt, 48.0)
        XCTAssertTrue(P.retryIsFullWidth)
        XCTAssertEqual(P.retryAccessibilityIdentifier,
                       "buy_land_covenant_retry_btn")
        XCTAssertEqual(P.submissionErrorAccessibilityIdentifier,
                       "buy_land_submission_error")
    }

    func testLocalizedKeysVerbatim() {
        XCTAssertEqual(P.timeoutMessageKey,
                       "commerce_buy_land_covenant_timeout")
        XCTAssertEqual(P.requestFailedMessageKey,
                       "commerce_buy_land_covenant_request_failed")
        XCTAssertEqual(P.disconnectedMessageKey,
                       "commerce_buy_land_disconnected")
    }

    func testTimeoutFailsStillLoadingGeneration() {
        let s = P.beginRequest(generation: 3)
        XCTAssertEqual(
            P.timeoutElapsed(current: s, generation: 3,
                             covenantReplyArrived: false),
            .failed(messageKey: P.timeoutMessageKey, detail: nil)
        )
    }

    func testStaleGenerationTimeoutIsNoOp() {
        let s = P.beginRequest(generation: 4)
        XCTAssertEqual(
            P.timeoutElapsed(current: s, generation: 3,
                             covenantReplyArrived: false), s
        )
    }

    func testArrivedReplyCancelsTimeout() {
        let s = P.beginRequest(generation: 1)
        XCTAssertEqual(
            P.timeoutElapsed(current: s, generation: 1,
                             covenantReplyArrived: true), s
        )
        XCTAssertEqual(
            P.timeoutElapsed(current: .loaded, generation: 1,
                             covenantReplyArrived: false), .loaded
        )
    }

    func testRequestThrewUsesFallbackAndSanitizes() {
        XCTAssertEqual(
            P.requestThrew(detail: nil),
            .failed(messageKey: P.requestFailedMessageKey,
                    detail: nil)
        )
        XCTAssertEqual(
            P.requestThrew(detail: "   "),
            .failed(messageKey: P.requestFailedMessageKey,
                    detail: nil)
        )
        XCTAssertEqual(
            P.requestThrew(detail: "  boom  "),
            .failed(messageKey: P.requestFailedMessageKey,
                    detail: "boom")
        )
        let long = String(repeating: "x", count: 500)
        XCTAssertEqual(P.sanitizedDetail(long)?.count,
                       P.maxErrorDetailCharacters)
    }

    func testReplyAcceptanceGate() {
        XCTAssertEqual(P.replyArrived(requiresAcceptance: true),
                       .loaded)
        XCTAssertEqual(P.replyArrived(requiresAcceptance: false),
                       .notRequired)
    }

    func testSentClearsBannerAndForwards() {
        let d = P.decide(result: .sent)
        XCTAssertNil(d.bannerMessageKey)
        XCTAssertTrue(d.forwardsToStatus)
        XCTAssertFalse(d.announcesPolitely)
    }

    func testRejectedShowsBannerAndForwards() {
        let d = P.decide(result: .rejected(reasonSummary: "no funds"))
        XCTAssertEqual(d.bannerMessageKey, P.rejectedMessageKey)
        XCTAssertEqual(d.detail, "no funds")
        XCTAssertTrue(d.forwardsToStatus)
        XCTAssertTrue(d.announcesPolitely)
    }

    func testDisconnectedUsesLocalizedDetail() {
        let d = P.decide(result: .disconnected)
        XCTAssertEqual(d.bannerMessageKey, P.rejectedMessageKey)
        XCTAssertEqual(d.detail, P.disconnectedMessageKey)
        XCTAssertTrue(d.forwardsToStatus)
    }

    func testClearingEdits() {
        for edit in [P.ClearingEdit.ownershipMode, .groupSelection,
                     .covenantAcceptance, .covenantRetry,
                     .targetChanged, .submissionSent] {
            XCTAssertTrue(P.clearsBanner(edit))
        }
    }

    func testBannerPlacementContract() {
        XCTAssertTrue(P.bannerAboveActionBar)
        XCTAssertTrue(P.bannerInsideBottomSafeArea)
        XCTAssertTrue(P.bannerIconPlusText)
    }

    func testBuyLandShortfallOfferIntegratesWithPolicy() {
        let offer = BuyLindenShortfallPolicy.buyLandOffer(
            price: 2500,
            balance: 1000,
            rawBuyCurrencyURL: "https://secondlife.com/my/lindex/buy.php"
        )
        XCTAssertNotNil(offer)
        XCTAssertEqual(offer?.placement, .buyLandShortfall)
        XCTAssertEqual(offer?.accessibilityIdentifier, "buy_land_buy_l_button")
        XCTAssertEqual(BuyLindenShortfallPolicy.shortfall(price: 2500, balance: 1000), 1500)

        // Covered balance or missing/invalid URL produces no offer.
        XCTAssertNil(BuyLindenShortfallPolicy.buyLandOffer(
            price: 2500,
            balance: 2500,
            rawBuyCurrencyURL: "https://secondlife.com/my/lindex/buy.php"
        ))
        XCTAssertNil(BuyLindenShortfallPolicy.buyLandOffer(
            price: 2500,
            balance: 1000,
            rawBuyCurrencyURL: "http://insecure.example.com"
        ))
    }

    func testBuyLandValidationLabelsMirrorAndroidReasons() {
        let labels = BuyLandValidationLabels.english
        XCTAssertEqual(labels.summary(for: .valid), "")
        XCTAssertEqual(
            labels.summary(for: .notForSale),
            "This parcel is not marked for sale."
        )
        XCTAssertEqual(
            labels.summary(for: .invalidPrice),
            "Parcel sale price is invalid."
        )
        XCTAssertEqual(
            labels.summary(for: .restrictedToAnotherBuyer),
            "This parcel is reserved for another buyer."
        )
        XCTAssertEqual(
            labels.summary(for: .balanceUnavailable),
            "Live L$ balance is currently unavailable."
        )
        XCTAssertEqual(
            labels.summary(
                for: .insufficientBalance(shortfall: "L$ 250")
            ),
            "Insufficient L$ balance (short by L$ 250)."
        )
        XCTAssertEqual(
            labels.summary(for: .covenantNotLoaded),
            "Estate covenant has not finished loading."
        )
        XCTAssertEqual(
            labels.summary(for: .covenantNotAccepted),
            "You must accept the estate covenant "
                + "before purchasing."
        )
        XCTAssertEqual(
            labels.summary(for: .noEligibleGroupSelected),
            "Select an eligible group with land-deed powers."
        )
        XCTAssertEqual(
            labels.summary(
                for: .missingGroupLandDeedPower(
                    groupName: "Builders"
                )
            ),
            "You lack land-deed powers in Builders."
        )
        // Blank / raw-key catalog values degrade to English;
        // a template without {shortfall} degrades, never traps.
        var broken = labels
        broken.notForSale = "shell.buy_land.validation_not_for_sale"
        broken.insufficientBalance = "Insufficient."
        XCTAssertEqual(
            broken.summary(for: .notForSale),
            "This parcel is not marked for sale."
        )
        XCTAssertEqual(
            broken.summary(
                for: .insufficientBalance(shortfall: "L$ 1")
            ),
            "Insufficient."
        )
        XCTAssertEqual(
            L10n.Shell.BuyLandValidation.allKeys.map(\.rawValue),
            [
                "shell.buy_land.validation_balance_unavailable",
                "shell.buy_land.validation_covenant_not_accepted",
                "shell.buy_land.validation_covenant_not_loaded",
                "shell.buy_land.validation_insufficient_balance",
                "shell.buy_land.validation_invalid_price",
                "shell.buy_land.validation_missing_group_power",
                "shell.buy_land.validation_no_eligible_group",
                "shell.buy_land.validation_not_for_sale",
                "shell.buy_land.validation_restricted_buyer"
            ]
        )
    }

    func testBuyLandValidationDerivePrecedence() {
        typealias Reason = BuyLandValidationReason
        func derive(
            isForSale: Bool = true,
            isAuthorizedBuyer: Bool = true,
            rawSalePrice: Int? = 1000,
            lindenBalance: Int? = 2000,
            shortfallAmount: Int? = nil,
            buyForGroup: Bool = false,
            selectedGroupName: String? = nil,
            selectedGroupHasDeedPower: Bool = false,
            covenantState: BuyLandCovenantPurchaseErrorPolicy
                .CovenantLoadState = .notRequired,
            covenantAccepted: Bool = false
        ) -> Reason {
            Reason.derive(
                isForSale: isForSale,
                isAuthorizedBuyer: isAuthorizedBuyer,
                rawSalePrice: rawSalePrice,
                lindenBalance: lindenBalance,
                shortfallAmount: shortfallAmount,
                buyForGroup: buyForGroup,
                selectedGroupName: selectedGroupName,
                selectedGroupHasDeedPower:
                    selectedGroupHasDeedPower,
                covenantState: covenantState,
                covenantAccepted: covenantAccepted
            )
        }
        XCTAssertEqual(derive(), .valid)
        XCTAssertEqual(
            derive(isForSale: false),
            .notForSale
        )
        XCTAssertEqual(
            derive(isAuthorizedBuyer: false),
            .restrictedToAnotherBuyer
        )
        XCTAssertEqual(
            derive(rawSalePrice: -5),
            .invalidPrice
        )
        // Free parcel: no balance needed, never insufficient.
        XCTAssertEqual(
            derive(rawSalePrice: 0, lindenBalance: nil),
            .valid
        )
        XCTAssertEqual(
            derive(lindenBalance: nil),
            .balanceUnavailable
        )
        XCTAssertEqual(
            derive(shortfallAmount: 250),
            .insufficientBalance(shortfall: "L$ 250")
        )
        XCTAssertEqual(
            derive(buyForGroup: true),
            .noEligibleGroupSelected
        )
        XCTAssertEqual(
            derive(
                buyForGroup: true,
                selectedGroupName: "Builders"
            ),
            .missingGroupLandDeedPower(groupName: "Builders")
        )
        XCTAssertEqual(
            derive(
                covenantState: BuyLandCovenantPurchaseErrorPolicy
                    .beginRequest(generation: 1)
            ),
            .covenantNotLoaded
        )
        XCTAssertEqual(
            derive(
                covenantState: BuyLandCovenantPurchaseErrorPolicy
                    .replyArrived(requiresAcceptance: true)
            ),
            .covenantNotAccepted
        )
        XCTAssertEqual(
            derive(
                covenantState: BuyLandCovenantPurchaseErrorPolicy
                    .replyArrived(requiresAcceptance: true),
                covenantAccepted: true
            ),
            .valid
        )
    }
}
