import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Mirror cycle 587: Android PR #697 inline Buy L$
/// shortfall actions, iOS parameters.
final class BuyLindenShortfallPolicyTests: XCTestCase {
    typealias P = BuyLindenShortfallPolicy
    let valid = "https://secondlife.com/my/lindex/buy.php"

    func testValidatedURLAcceptsHttpsGridPortal() {
        XCTAssertEqual(P.validatedURL(raw: valid)?.absoluteString,
                       valid)
        XCTAssertEqual(
            P.validatedURL(raw: "  \(valid)  ")?.absoluteString,
            valid
        )
        XCTAssertNotNil(P.validatedURL(
            raw: "HTTPS://grid.example.org:8443/buy?x=1"
        ))
    }

    func testValidatedURLRejectsUnsafeOrBlank() {
        for raw in [nil, "", "   ",
                    "http://secondlife.com/my/lindex/buy.php",
                    "secondlife.com/my/lindex/buy.php",
                    "https://",
                    "https://user:pass@grid.example.org/buy",
                    "https://user@grid.example.org/buy",
                    "javascript:alert(1)",
                    "https://grid.example.org/buy now"] {
            XCTAssertNil(P.validatedURL(raw: raw), "\(raw ?? "nil")")
        }
    }

    func testObjectBuyOfferPlacements() {
        let card = P.objectBuyOffer(
            unaffordable: true, lateInsufficientBalance: false,
            rawBuyCurrencyURL: valid
        )
        XCTAssertEqual(card?.placement, .objectBuyShortfallCard)
        XCTAssertEqual(card?.accessibilityIdentifier,
                       "object_buy_buy_l_button")
        let late = P.objectBuyOffer(
            unaffordable: false, lateInsufficientBalance: true,
            rawBuyCurrencyURL: valid
        )
        XCTAssertEqual(late?.placement, .objectBuyLateFeedback)
        XCTAssertEqual(late?.accessibilityIdentifier,
                       "object_buy_buy_l_button_late")
        let both = P.objectBuyOffer(
            unaffordable: true, lateInsufficientBalance: true,
            rawBuyCurrencyURL: valid
        )
        XCTAssertEqual(both?.placement, .objectBuyShortfallCard)
    }

    func testObjectBuyOfferNeedsShortfallAndValidURL() {
        XCTAssertNil(P.objectBuyOffer(
            unaffordable: false, lateInsufficientBalance: false,
            rawBuyCurrencyURL: valid
        ))
        XCTAssertNil(P.objectBuyOffer(
            unaffordable: true, lateInsufficientBalance: true,
            rawBuyCurrencyURL: nil
        ))
        XCTAssertNil(P.objectBuyOffer(
            unaffordable: true, lateInsufficientBalance: false,
            rawBuyCurrencyURL: "http://grid.example.org/buy"
        ))
        XCTAssertNil(P.objectBuyOffer(
            unaffordable: true, lateInsufficientBalance: false,
            rawBuyCurrencyURL: ""
        ))
    }

    func testPaymentOfferEntryAndConfirm() {
        let shortfall = PaymentValidationResult
            .insufficientBalance(available: 50, requested: 250)
        let entry = P.paymentOffer(
            step: .entry, validation: shortfall,
            rejectedReason: nil, rawBuyCurrencyURL: valid
        )
        XCTAssertEqual(entry?.accessibilityIdentifier,
                       "payment_entry_buy_l_button")
        let confirm = P.paymentOffer(
            step: .confirm, validation: .valid(amount: 250),
            rejectedReason: shortfall,
            rawBuyCurrencyURL: valid
        )
        XCTAssertEqual(confirm?.accessibilityIdentifier,
                       "payment_confirm_buy_l_button")
        XCTAssertNil(P.paymentOffer(
            step: .entry, validation: .valid(amount: 250),
            rejectedReason: shortfall,
            rawBuyCurrencyURL: valid
        ))
    }

    func testPaymentOfferRejectsOtherStates() {
        let states: [PaymentValidationResult?] = [
            .valid(amount: 50), .emptyAmount, .invalidAmount,
            .balanceUnavailable, .selfTransferNotAllowed,
            .customAmountHidden, .objectNotPayable, nil,
        ]
        for state in states {
            XCTAssertNil(P.paymentOffer(
                step: .entry, validation: state,
                rejectedReason: nil, rawBuyCurrencyURL: valid
            ))
            XCTAssertNil(P.paymentOffer(
                step: .confirm, validation: state,
                rejectedReason: state,
                rawBuyCurrencyURL: valid
            ))
        }
        let shortfall = PaymentValidationResult
            .insufficientBalance(available: 50, requested: 250)
        XCTAssertNil(P.paymentOffer(
            step: .entry, validation: shortfall,
            rejectedReason: nil, rawBuyCurrencyURL: "   "
        ))
    }

    func testOfferPresentationContract() {
        let offer = P.objectBuyOffer(
            unaffordable: true, lateInsufficientBalance: false,
            rawBuyCurrencyURL: valid
        )
        XCTAssertEqual(offer?.label, "Buy L$")
        XCTAssertEqual(offer?.symbolName,
                       "arrow.up.right.square")
        XCTAssertEqual(offer?.minTouchHeight, 44)
        XCTAssertEqual(
            offer?.accessibilityHint,
            "Opens your grid's Buy L$ page in the browser"
        )
        let ids = [
            BuyLindenPlacement.objectBuyShortfallCard,
            .objectBuyLateFeedback, .paymentEntry,
            .paymentConfirm,
        ].map(\.accessibilityIdentifier)
        XCTAssertEqual(Set(ids).count, 4)
    }

    func testShortfallAndClearingRules() {
        XCTAssertEqual(P.shortfall(price: 250, balance: 50), 200)
        XCTAssertNil(P.shortfall(price: 250, balance: 250))
        XCTAssertNil(P.shortfall(price: 250, balance: nil))
        XCTAssertNil(P.shortfall(price: 0, balance: 0))
        XCTAssertTrue(P.objectLateErrorClears(
            balance: 250, price: 250
        ))
        XCTAssertFalse(P.objectLateErrorClears(
            balance: 249, price: 250
        ))
        XCTAssertFalse(P.objectLateErrorClears(
            balance: nil, price: 250
        ))
        XCTAssertFalse(P.objectLateErrorClears(
            balance: 250, price: 0
        ))
        let reason = PaymentValidationResult
            .insufficientBalance(available: 50, requested: 250)
        XCTAssertTrue(P.rejectedReasonClears(
            reason, newBalance: 300
        ))
        XCTAssertFalse(P.rejectedReasonClears(
            reason, newBalance: 60
        ))
        XCTAssertFalse(P.rejectedReasonClears(
            reason, newBalance: nil
        ))
        XCTAssertFalse(P.rejectedReasonClears(
            .balanceUnavailable, newBalance: 300
        ))
        XCTAssertFalse(P.rejectedReasonClears(
            nil, newBalance: 300
        ))
    }

    func testLaunchSingleFlightAndReturnPlan() {
        let offer = P.paymentOffer(
            step: .entry,
            validation: .insufficientBalance(
                available: 50, requested: 250
            ),
            rejectedReason: nil, rawBuyCurrencyURL: valid
        )
        XCTAssertEqual(
            P.launchDecision(offer: offer,
                             browserTripOutstanding: false),
            .open(URL(string: valid)!)
        )
        XCTAssertEqual(
            P.launchDecision(offer: offer,
                             browserTripOutstanding: true),
            .ignoreDuplicateTap
        )
        XCTAssertEqual(
            P.launchDecision(offer: nil,
                             browserTripOutstanding: false),
            .noOffer
        )
        XCTAssertTrue(P.returnPlan.refreshBalance)
        XCTAssertTrue(P.returnPlan.reevaluateShortfall)
        XCTAssertFalse(P.returnPlan.autoResubmit)

        let url = URL(string: valid)!
        XCTAssertEqual(
            P.launchDecision(url: url, browserTripOutstanding: false),
            .open(url)
        )
        XCTAssertEqual(
            P.launchDecision(url: url, browserTripOutstanding: true),
            .ignoreDuplicateTap
        )
        XCTAssertEqual(
            P.launchDecision(url: nil, browserTripOutstanding: false),
            .noOffer
        )
    }

    func testResolvedBuyCurrencyURLMapsSecondLifeAndNeverFallsBackOnCustomGrids() {
        XCTAssertEqual(
            P.resolvedBuyCurrencyURL(gridKey: "agni")?.absoluteString,
            valid
        )
        XCTAssertEqual(
            P.resolvedBuyCurrencyURL(gridKey: "aditi")?.absoluteString,
            valid
        )
        XCTAssertEqual(
            P.resolvedBuyCurrencyURL(gridKey: "  AGNI ")?.absoluteString,
            valid
        )
        for nonSecondLife in [nil, "", "osgrid", "kitely", "local", "custom-grid"] {
            XCTAssertNil(
                P.resolvedBuyCurrencyURL(gridKey: nonSecondLife),
                "Expected nil for \(nonSecondLife ?? "nil")"
            )
        }
        let customUrl = "https://grid.example.org/buy"
        XCTAssertEqual(
            P.resolvedBuyCurrencyURL(
                gridKey: "custom-grid",
                configuredRawURL: customUrl
            )?.absoluteString,
            customUrl
        )
        XCTAssertNil(
            P.resolvedBuyCurrencyURL(
                gridKey: "agni",
                configuredRawURL: "http://insecure.example.org/buy"
            )
        )
        XCTAssertNil(
            P.resolvedBuyCurrencyURL(
                gridKey: "custom-grid",
                configuredRawURL: "http://insecure.example.org/buy"
            )
        )
    }

    @MainActor
    func testCommerceInventoryStoreBuyCurrencyUrlResolvesOnBindAndClearsOnLogout() {
        let store = CommerceInventoryStore()
        XCTAssertNil(store.buyCurrencyUrl)

        store.bindSession(gridKey: "agni", name: "Tester Resident", agentId: UUID())
        XCTAssertEqual(store.buyCurrencyUrl?.absoluteString, valid)

        store.bindSession(gridKey: "aditi", name: "Tester Resident", agentId: UUID())
        XCTAssertEqual(store.buyCurrencyUrl?.absoluteString, valid)

        store.bindSession(gridKey: "osgrid", name: "Tester Resident", agentId: UUID())
        XCTAssertNil(store.buyCurrencyUrl)

        let customUrl = "https://grid.example.org/currency/buy"
        store.bindSession(
            gridKey: "custom-grid",
            name: "Tester Resident",
            agentId: UUID(),
            buyCurrencyUrl: customUrl
        )
        XCTAssertEqual(store.buyCurrencyUrl?.absoluteString, customUrl)

        store.applyBuyCurrencyUrl("http://not-https.example.org/buy")
        XCTAssertNil(store.buyCurrencyUrl)

        store.bindSession(gridKey: "agni", name: "Tester Resident", agentId: UUID())
        XCTAssertEqual(store.buyCurrencyUrl?.absoluteString, valid)
        store.resetForLogout()
        XCTAssertNil(store.buyCurrencyUrl)
    }

    @MainActor
    func testCommerceStorePropagatesAndClearsActiveGridBuyCurrencyUrl() {
        let store = CommerceInventoryStore()
        XCTAssertNil(store.buyCurrencyUrl)

        store.bindSession(
            gridKey: "agni",
            name: "Shopper Resident",
            agentId: UUID(),
            buyCurrencyUrl: CustomGridStore.buyCurrencyURL(forGridKey: "agni")
        )
        XCTAssertEqual(store.buyCurrencyUrl?.absoluteString, valid)

        // OpenSim without buyCurrencyUrl yields nil (never falls back to Second Life).
        store.bindSession(
            gridKey: "osgrid",
            name: "Shopper Resident",
            agentId: UUID(),
            buyCurrencyUrl: CustomGridStore.buyCurrencyURL(forGridKey: "osgrid")
        )
        XCTAssertNil(store.buyCurrencyUrl)

        store.clearPaymentState()
        XCTAssertNil(store.buyCurrencyUrl)
    }

    func testShortfallPolicyAndBalanceSheetWiringInProductionViews() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let shoppingSource = try String(
            contentsOf: repoRoot.appendingPathComponent("Linkpoint/ShoppingSheetsViews.swift"),
            encoding: .utf8
        )
        let paymentSource = try String(
            contentsOf: repoRoot.appendingPathComponent("Linkpoint/LindenPaymentModal.swift"),
            encoding: .utf8
        )

        // ObjectBuySheetView wires shortfall policy, both placements, single-flight launch, and scenePhase return.
        XCTAssertTrue(shoppingSource.contains("BuyLindenShortfallPolicy.objectBuyOffer("))
        XCTAssertTrue(shoppingSource.contains(".objectBuyShortfallCard"))
        XCTAssertTrue(shoppingSource.contains(".objectBuyLateFeedback"))
        XCTAssertTrue(shoppingSource.contains("BuyLindenShortfallPolicy.objectLateErrorClears("))
        XCTAssertTrue(shoppingSource.contains("BuyLindenShortfallPolicy.launchDecision("))
        XCTAssertTrue(shoppingSource.contains("BuyLindenShortfallPolicy.returnPlan"))
        XCTAssertTrue(shoppingSource.contains("@Environment(\\.scenePhase)"))

        // LindenPaymentView wires shortfall policy, both placements, rejectedReason clearing, and scenePhase return.
        XCTAssertTrue(paymentSource.contains("BuyLindenShortfallPolicy.paymentOffer("))
        XCTAssertTrue(paymentSource.contains(".paymentEntry"))
        XCTAssertTrue(paymentSource.contains(".paymentConfirm"))
        XCTAssertTrue(paymentSource.contains("BuyLindenShortfallPolicy.rejectedReasonClears("))
        XCTAssertTrue(paymentSource.contains("BuyLindenShortfallPolicy.launchDecision("))
        XCTAssertTrue(paymentSource.contains("BuyLindenShortfallPolicy.returnPlan"))
        XCTAssertTrue(paymentSource.contains("@Environment(\\.scenePhase)"))

        // BalanceAndPaymentsView validates buyCurrencyUrl instead of opening hardcoded buyLindenUrl.
        XCTAssertTrue(paymentSource.contains("BuyLindenShortfallPolicy.validatedURL("))
        XCTAssertFalse(paymentSource.contains("openURL(LindenPaymentModalDefaults.buyLindenUrl)"))
    }
}
