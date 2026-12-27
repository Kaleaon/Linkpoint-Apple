import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class CommerceConfirmationPolicyTests: XCTestCase {
    func testSwipeAndBackdropNeverDismiss() {
        // Android PR #1474: dismissOnClickOutside=false,
        // swipeDownOnPhone=false, in every state.
        for canDismiss in [true, false] {
            for submitting in [true, false] {
                let dismissal = CommerceConfirmationPolicy.dismissal(
                    canDismiss: canDismiss,
                    submitting: submitting
                )
                XCTAssertFalse(dismissal.allowsSwipeDismiss)
                XCTAssertFalse(dismissal.allowsBackdropDismiss)
            }
        }
    }

    func testEntryStepKeepsOrdinarySwipeDismiss() {
        // Mirror cycle 701: amount entry arms nothing
        // irreversible, so the sheet swipe stays; the
        // confirm step (default) locks it, above.
        let entry = CommerceConfirmationPolicy.dismissal(
            isConfirmation: false
        )
        XCTAssertTrue(entry.allowsSwipeDismiss)
        XCTAssertTrue(entry.allowsBackdropDismiss)
        XCTAssertTrue(entry.allowsExplicitDismiss)
        // A submitting or non-dismissible entry still locks.
        XCTAssertFalse(
            CommerceConfirmationPolicy.dismissal(
                submitting: true,
                isConfirmation: false
            ).allowsSwipeDismiss
        )
        XCTAssertFalse(
            CommerceConfirmationPolicy.dismissal(
                canDismiss: false,
                isConfirmation: false
            ).allowsSwipeDismiss
        )
    }

    func testExplicitDismissRequiresCanDismissAndIdle() {
        XCTAssertTrue(
            CommerceConfirmationPolicy.dismissal()
                .allowsExplicitDismiss
        )
        XCTAssertFalse(
            CommerceConfirmationPolicy.dismissal(canDismiss: false)
                .allowsExplicitDismiss
        )
        XCTAssertFalse(
            CommerceConfirmationPolicy.dismissal(submitting: true)
                .allowsExplicitDismiss
        )
        XCTAssertFalse(
            CommerceConfirmationPolicy.dismissal(
                canDismiss: false,
                submitting: true
            ).allowsExplicitDismiss
        )
    }

    func testEscapeDismissMatchesExplicit() {
        // Android: dismissOnBackPress=canDismiss; Escape is
        // the iOS hardware-keyboard analogue.
        XCTAssertTrue(
            CommerceConfirmationPolicy.dismissal()
                .allowsEscapeDismiss
        )
        XCTAssertFalse(
            CommerceConfirmationPolicy.dismissal(submitting: true)
                .allowsEscapeDismiss
        )
    }

    func testEscapeRoutesToBlockedFeedbackWhileLocked() {
        // Mirror cycle 708 (Android 10b9dccd): Escape
        // always reaches the handler; locked dismissal
        // surfaces feedback, never a silent no-op, and
        // never dismisses a purchase in flight.
        XCTAssertEqual(
            CommerceConfirmationPolicy.escapeRoute(),
            .dismiss
        )
        XCTAssertEqual(
            CommerceConfirmationPolicy.escapeRoute(
                isConfirmation: false
            ),
            .dismiss
        )
        XCTAssertEqual(
            CommerceConfirmationPolicy.escapeRoute(
                submitting: true
            ),
            .blockedFeedback
        )
        XCTAssertEqual(
            CommerceConfirmationPolicy.escapeRoute(
                canDismiss: false
            ),
            .blockedFeedback
        )
        XCTAssertEqual(
            CommerceConfirmationPolicy.escapeRoute(
                canDismiss: false,
                submitting: true,
                isConfirmation: false
            ),
            .blockedFeedback
        )
    }

    func testContentMaxWidthPhoneRegularAndUnknown() {
        XCTAssertNil(
            CommerceConfirmationPolicy.contentMaxWidth(windowWidth: 390)
        )
        XCTAssertNil(
            CommerceConfirmationPolicy.contentMaxWidth(windowWidth: 599)
        )
        XCTAssertEqual(
            CommerceConfirmationPolicy.contentMaxWidth(windowWidth: 600),
            440
        )
        XCTAssertEqual(
            CommerceConfirmationPolicy.contentMaxWidth(windowWidth: 1024),
            440
        )
        XCTAssertEqual(
            CommerceConfirmationPolicy.contentMaxWidth(windowWidth: 0),
            440
        )
    }

    func testBuyLandHostDismissalComposition() {
        // Session 1454 (G-701-1): BuyLandSheetView wires
        // canDismiss = !submitting on a confirmation sheet.
        // Idle: explicit/Escape dismissal only, never
        // swipe/backdrop. Submitting: nothing dismisses
        // and Escape routes to blocked feedback.
        let idle = CommerceConfirmationPolicy.dismissal(
            canDismiss: true,
            submitting: false
        )
        XCTAssertFalse(idle.allowsSwipeDismiss)
        XCTAssertFalse(idle.allowsBackdropDismiss)
        XCTAssertTrue(idle.allowsExplicitDismiss)
        XCTAssertTrue(idle.allowsEscapeDismiss)
        XCTAssertEqual(
            CommerceConfirmationPolicy.escapeRoute(
                canDismiss: true,
                submitting: false
            ),
            .dismiss
        )

        let submitting = CommerceConfirmationPolicy.dismissal(
            canDismiss: false,
            submitting: true
        )
        XCTAssertFalse(submitting.allowsSwipeDismiss)
        XCTAssertFalse(submitting.allowsBackdropDismiss)
        XCTAssertFalse(submitting.allowsExplicitDismiss)
        XCTAssertFalse(submitting.allowsEscapeDismiss)
        XCTAssertEqual(
            CommerceConfirmationPolicy.escapeRoute(
                canDismiss: false,
                submitting: true
            ),
            .blockedFeedback
        )
    }

    func testFormatSignedLinden() {
        XCTAssertEqual(
            CommerceConfirmationPolicy.formatSignedLinden(250),
            "L$ 250"
        )
        XCTAssertEqual(
            CommerceConfirmationPolicy.formatSignedLinden(0),
            "L$ 0"
        )
        XCTAssertEqual(
            CommerceConfirmationPolicy.formatSignedLinden(-75),
            "-L$ 75"
        )
        XCTAssertEqual(
            CommerceConfirmationPolicy.formatSignedLinden(1234) { _ in
                "1,234"
            },
            "L$ 1,234"
        )
    }

    func testLedgerRowsAffordable() {
        let rows = CommerceConfirmationPolicy.ledgerRows(
            amount: 250,
            currentBalance: 1000
        )
        XCTAssertEqual(rows.map(\.kind), [
            .amount, .currentBalance, .projectedBalance,
        ])
        XCTAssertEqual(rows.map(\.value), [250, 1000, 750])
        XCTAssertEqual(rows.map(\.formatted), [
            "L$ 250", "L$ 1000", "L$ 750",
        ])
        XCTAssertEqual(rows.map(\.isError), [false, false, false])
    }

    func testLedgerRowsUnaffordableFlagsBothBalances() {
        let rows = CommerceConfirmationPolicy.ledgerRows(
            amount: 250,
            currentBalance: 100
        )
        XCTAssertEqual(rows.map(\.value), [250, 100, -150])
        XCTAssertEqual(rows[2].formatted, "-L$ 150")
        XCTAssertEqual(rows.map(\.isError), [false, true, true])
    }

    func testLedgerRowsUnknownBalanceStaysUnknown() {
        let rows = CommerceConfirmationPolicy.ledgerRows(
            amount: 250,
            currentBalance: nil
        )
        XCTAssertEqual(rows.map(\.value), [250, nil, nil])
        XCTAssertEqual(rows.map(\.formatted), ["L$ 250", "—", "—"])
        XCTAssertEqual(rows.map(\.isError), [false, false, false])
    }

    func testLedgerRowKindsAreTopLevelIdentities() {
        // Session 1434: Kind de-nested out of LedgerRow
        // (SwiftLint nesting); row order is unchanged.
        let kinds: [CommerceLedgerRowKind] = [
            .amount, .currentBalance, .projectedBalance,
        ]
        XCTAssertEqual(Set(kinds).count, 3)
    }

    func testLedgerRowsFreeAndNegativeAmountClamp() {
        let free = CommerceConfirmationPolicy.ledgerRows(
            amount: 0,
            currentBalance: 0
        )
        XCTAssertEqual(free.map(\.isError), [false, false, false])
        let clamped = CommerceConfirmationPolicy.ledgerRows(
            amount: -50,
            currentBalance: 100
        )
        XCTAssertEqual(clamped.map(\.value), [0, 100, 100])
    }

    func testActiveLocaleWholeNumberGrouping1129() {
        // Mirror cycle 1129 (Android 53239dab): grouping
        // follows the passed active UI locale, never the
        // process default.
        XCTAssertEqual(
            ActiveLocaleAmountPolicy.wholeNumber(
                12500,
                locale: Locale(identifier: "en_US")
            ),
            "12,500"
        )
        XCTAssertEqual(
            ActiveLocaleAmountPolicy.wholeNumber(
                12500,
                locale: Locale(identifier: "de_DE")
            ),
            "12.500"
        )
        XCTAssertEqual(
            ActiveLocaleAmountPolicy.wholeNumber(
                0,
                locale: Locale(identifier: "en_US")
            ),
            "0"
        )
    }

    func testActiveLocaleSignedLinden1129() {
        XCTAssertEqual(
            ActiveLocaleAmountPolicy.signedLinden(
                12500,
                locale: Locale(identifier: "en_US")
            ),
            "L$ 12,500"
        )
        XCTAssertEqual(
            ActiveLocaleAmountPolicy.signedLinden(
                -12500,
                locale: Locale(identifier: "de_DE")
            ),
            "-L$ 12.500"
        )
    }

    func testActiveLocaleLedgerRows1129() {
        let rows = ActiveLocaleAmountPolicy.ledgerRows(
            amount: 12500,
            currentBalance: 10000,
            locale: Locale(identifier: "en_US")
        )
        XCTAssertEqual(
            rows.map(\.formatted),
            ["L$ 12,500", "L$ 10,000", "-L$ 2,500"]
        )
        XCTAssertEqual(
            rows.map(\.isError),
            [false, true, true]
        )
        let unknown = ActiveLocaleAmountPolicy.ledgerRows(
            amount: 12500,
            currentBalance: nil,
            locale: Locale(identifier: "en_US")
        )
        XCTAssertEqual(
            unknown.map(\.formatted),
            ["L$ 12,500", "—", "—"]
        )
    }

    func testBuyLandCallerAmountShapes1130() {
        // Mirror cycle 1130: BuyLandSheetView feeds its
        // Environment locale into the c1129 policy for
        // price, area, balance, shortfall and the buy
        // button; these pin the exact composed shapes.
        let en = Locale(identifier: "en_US")
        let de = Locale(identifier: "de_DE")
        XCTAssertEqual(
            ActiveLocaleAmountPolicy.signedLinden(
                12500, locale: en), "L$ 12,500")
        XCTAssertEqual(
            "\(ActiveLocaleAmountPolicy.wholeNumber(16384, locale: de)) m\u{00B2}",
            "16.384 m\u{00B2}")
        XCTAssertEqual(
            ActiveLocaleAmountPolicy.signedLinden(
                -2500, locale: en), "-L$ 2,500")
        let shortfall = ActiveLocaleAmountPolicy
            .signedLinden(2500, locale: de)
        XCTAssertEqual(
            "You need \(shortfall) more to buy this parcel.",
            "You need L$ 2.500 more to buy this parcel.")
        let priceLabel = ActiveLocaleAmountPolicy
            .signedLinden(12500, locale: en)
        XCTAssertEqual(
            "Buy Land (\(priceLabel))",
            "Buy Land (L$ 12,500)")
        XCTAssertEqual(
            "Buy for Group (\(priceLabel))",
            "Buy for Group (L$ 12,500)")
    }

    func testDeedAndInfoAreaShapes1131() {
        // Mirror cycle 1131: parcel-info Area row and
        // DeedParcelSheetView area row feed their
        // Environment locale into the c1129 policy via
        // LandCommerceCopy.areaValue (private, so the
        // composed shape is pinned here exactly as
        // c1130 pinned the buy-land shapes). 44pt rows
        // and sheet layout unchanged.
        let en = Locale(identifier: "en_US")
        let de = Locale(identifier: "de_DE")
        XCTAssertEqual(
            "\(ActiveLocaleAmountPolicy.wholeNumber(16384, locale: en)) m\u{00B2}",
            "16,384 m\u{00B2}")
        XCTAssertEqual(
            "\(ActiveLocaleAmountPolicy.wholeNumber(16384, locale: de)) m\u{00B2}",
            "16.384 m\u{00B2}")
        XCTAssertEqual(
            "\(ActiveLocaleAmountPolicy.wholeNumber(512, locale: de)) m\u{00B2}",
            "512 m\u{00B2}")
        XCTAssertEqual(
            "\(ActiveLocaleAmountPolicy.wholeNumber(0, locale: en)) m\u{00B2}",
            "0 m\u{00B2}")
    }
}
