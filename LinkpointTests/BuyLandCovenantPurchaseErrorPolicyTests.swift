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
}
