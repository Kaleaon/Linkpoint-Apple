// Mirror cycle 486 (iOS): behaviour tests for the PR #223
// localization restoration + guardrail expansion policy.
// UNVERIFIED-ON-APPLE (no Xcode on the VM; Appetize owed).

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class LocalizationRestoration486PolicyTests: XCTestCase {
    typealias P = LocalizationRestoration486

    func testCatalogDeltaCountsAndFormats() {
        XCTAssertEqual(P.commerceEntries.count, 18)
        XCTAssertEqual(P.updateEntries.count, 20)
        let strings = P.entries.filter { $0.kind == .string }
        let plurals = P.entries.filter { $0.kind == .plurals }
        XCTAssertEqual(strings.count, 37)
        XCTAssertEqual(plurals.count, 1)
        XCTAssertEqual(Set(P.entries.map(\.key)).count, 38)
        for e in strings {
            XCTAssertTrue(
                LocalizationCatalogPolicy.formatIsValid(e.source),
                e.key
            )
        }
        let count = plurals[0]
        XCTAssertEqual(count.key,
                       "commerce_object_buy_contents_count")
        XCTAssertEqual(Set(count.variants.keys),
                       ["one", "other"])
        for text in count.variants.values {
            XCTAssertTrue(
                LocalizationCatalogPolicy.formatIsValid(text)
            )
            XCTAssertEqual(
                LocalizationCatalogPolicy
                    .positionalIndices(text), [1]
            )
        }
        // %1$d%% — escaped percent is not a second argument.
        let progress = P.updateEntries.first {
            $0.key == "shell_update_downloading_progress"
        }
        XCTAssertEqual(progress.map {
            LocalizationCatalogPolicy.positionalIndices($0.source)
        }, [1, 2])
    }

    func testAndroidOnlyAndTeleportCorrection() {
        XCTAssertTrue(P.androidOnlyKeys.contains(
            "shell_update_permission_body"
        ))
        XCTAssertEqual(P.teleportKeyCorrection.from,
                       "commerce_grid_search_teleport")
        XCTAssertEqual(P.teleportKeyCorrection.to,
                       "social_info_teleport")
        XCTAssertEqual(P.androidRatchetCeiling, 488)
        XCTAssertEqual(P.androidCoverage.localized, 881)
        XCTAssertEqual(P.androidCoverage.total, 900)
    }

    func testContentsHeader() {
        let known = P.contentsHeader(count: 1, hasError: true)
        XCTAssertEqual(known.key,
                       "commerce_object_buy_contents_count")
        XCTAssertTrue(known.isPlural)
        XCTAssertEqual(known.count, 1)
        XCTAssertEqual(
            P.contentsHeader(count: nil, hasError: true).key,
            "commerce_object_buy_contents_unavailable"
        )
        XCTAssertEqual(
            P.contentsHeader(count: nil, hasError: false).key,
            "commerce_object_buy_contents_loading"
        )
        XCTAssertEqual(
            P.contentsHeader(count: 0, hasError: false).count, 0
        )
    }

    func testDeliverySummary() {
        XCTAssertEqual(
            P.deliverySummary(saleType: 1, folderName: "X").key,
            "commerce_object_buy_delivery_original"
        )
        let named = P.deliverySummary(saleType: 3,
                                      folderName: "Box")
        XCTAssertEqual(named.key,
                       "commerce_object_buy_delivery_contents")
        XCTAssertEqual(named.argumentCount, 1)
        let blank = P.deliverySummary(saleType: 3,
                                      folderName: "  ")
        XCTAssertEqual(
            blank.key,
            "commerce_object_buy_purchased_contents_folder"
        )
        XCTAssertEqual(blank.argumentCount, 0)
        XCTAssertEqual(
            P.deliverySummary(saleType: 2, folderName: "").key,
            "commerce_object_buy_delivery_received_items"
        )
    }

    func testBuyFeedbackKeys() {
        XCTAssertEqual(P.BuyFeedback.purchased.message?
            .argumentCount, 2)
        XCTAssertEqual(P.BuyFeedback.insufficientBalance
            .message?.key,
            "commerce_object_buy_insufficient_balance_short")
        XCTAssertEqual(P.BuyFeedback.disconnected.message?.key,
                       "commerce_object_buy_disconnected")
        XCTAssertEqual(P.BuyFeedback.failed.message?.key,
                       "commerce_object_buy_failed")
        XCTAssertNil(P.BuyFeedback
            .invalidSale(detail: "nope").message)
    }

    func testUpdateSurfaceKeys() {
        XCTAssertEqual(P.updateKeys(for: .available).count, 6)
        XCTAssertTrue(P.updateKeys(for: .available)
            .contains("shell_update_now"))
        XCTAssertEqual(
            P.updateKeys(for: .downloading(determinate: true))[1],
            "shell_update_downloading_progress"
        )
        XCTAssertEqual(
            P.updateKeys(for: .downloading(determinate: false))[1],
            "shell_update_downloading_indeterminate"
        )
        XCTAssertEqual(P.updateKeys(for: .failed),
                       ["shell_update_failed_title",
                        "shell_update_retry",
                        "shell_update_dismiss"])
        XCTAssertEqual(
            P.updateKeys(for: .settingsRow(
                checking: true, upToDate: false
            )),
            ["shell_update_checking"]
        )
        XCTAssertEqual(
            P.updateKeys(for: .settingsRow(
                checking: false, upToDate: true
            )),
            ["shell_update_up_to_date"]
        )
        // No iOS surface presents the Android-only keys.
        let surfaces: [P.UpdateSurface] = [
            .available, .downloading(determinate: true),
            .downloading(determinate: false), .failed,
            .settingsRow(checking: false, upToDate: false),
        ]
        for s in surfaces {
            XCTAssertTrue(Set(P.updateKeys(for: s))
                .isDisjoint(with: P.androidOnlyKeys))
        }
    }

    func testCoreSurfaceViolations() {
        let clean = """
        Text(String(localized: "shell_update_now"))
        """
        XCTAssertTrue(P.coreSurfaceViolations(
            sources: [("AppUpdateViews.swift", clean)]
        ).isEmpty)
        let dirty = """
        Text("Update now")
        """
        let v = P.coreSurfaceViolations(
            sources: [("AppUpdateViews.swift", dirty)]
        )
        XCTAssertEqual(v.count, 2)
        let exemptOnly = """
        Text(String(localized: "x"))
        Text("L$")
        """
        XCTAssertTrue(P.coreSurfaceViolations(
            sources: [("A.swift", exemptOnly)]
        ).isEmpty)
    }

    func testWrapperRatchet() {
        let src = """
        Toggle("Show names", isOn: $flag)
        Button("Save") { save() }
        Button(role: .destructive) { delete() }
        TextField("Search", text: $query)
        view.accessibilityLabel("Close purchase preview")
        view.accessibilityLabel(String(localized: "x"))
        func Toggle(_ title: String) {}
        Label(title: "Profile", systemImage: "person")
        """
        let r = P.wrapperRatchet(
            sources: [("A.swift", src)], ceiling: 5
        )
        XCTAssertEqual(r.total, 5)
        XCTAssertEqual(r.breakdown["Toggle"], 1)
        XCTAssertEqual(r.breakdown["Button"], 1)
        XCTAssertEqual(r.breakdown["accessibilityLabel"], 1)
        XCTAssertEqual(r.breakdown["Label"], 1)
        XCTAssertTrue(r.passes)
        XCTAssertFalse(P.wrapperRatchet(
            sources: [("A.swift", src)], ceiling: 4
        ).passes)
    }

    func testExtractAndSplitArgs() {
        let args = P.extractCallArgs(
            "Button(\"Save, now\") { f(1, 2) }",
            callName: "Button"
        )
        XCTAssertEqual(args.count, 1)
        XCTAssertEqual(P.splitTopLevelArgs(args[0]),
                       ["\"Save, now\""])
        XCTAssertEqual(
            P.splitTopLevelArgs("\"a\", isOn: $x, [1, 2]"),
            ["\"a\"", "isOn: $x", "[1, 2]"]
        )
        XCTAssertTrue(P.extractCallArgs(
            "func Button() {}", callName: "Button"
        ).isEmpty)
        XCTAssertTrue(P.extractCallArgs(
            "MyButton(\"Save\")", callName: "Button"
        ).isEmpty)
    }

    func testWholeTreeCoverage() {
        let src = """
        Text(String(localized: "a"))
        Text(String(localized: "b"))
        Text("Hardcoded words here")
        """
        let r = P.wholeTreeCoverage(
            sources: [("A.swift", src)]
        )
        XCTAssertEqual(r.localized, 2)
        XCTAssertEqual(r.hardcoded, 1)
        XCTAssertFalse(r.passes)
    }
}
