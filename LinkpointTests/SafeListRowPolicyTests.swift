// Linkpoint for iOS — safe list row tests (mirror cycle 428,
// STAGED). XCTest mirror of SafeListRowVectors.py goldens;
// Android origin: e2584fd5 sub-chunk C (#55) +
// SafeListItemLayoutTest.noRawMaterial3ListItemAnywhereInUi.
// Landing blocked on s896 flag; no Xcode here — Apple proof
// pending, UNVERIFIED-ON-APPLE.

#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif
import XCTest

final class SafeListRowPolicyTests: XCTestCase {
    func testRoomyRowBudgets() {
        let b = SafeListRowPolicy.budget(
            maxWidth: 390, leadingIntrinsic: 24,
            trailingIntrinsic: 40, contentIntrinsic: 200
        )
        XCTAssertEqual(b.availableWidth, 358)
        XCTAssertEqual(b.leadingWidth, 24)
        XCTAssertEqual(b.trailingWidth, 40)
        XCTAssertEqual(b.contentMaxWidth, 270)
        XCTAssertEqual(b.layoutWidth, 390)
        let p = SafeListRowPolicy.placement(budget: b)
        XCTAssertEqual(p.leadingX, 16)
        XCTAssertEqual(p.contentX, 52)
        XCTAssertEqual(p.trailingX, 334)
    }

    func testBareAndSingleSlotRows() {
        let bare = SafeListRowPolicy.budget(maxWidth: 320)
        XCTAssertEqual(bare.contentMaxWidth, 288)
        XCTAssertNil(bare.leadingWidth)
        XCTAssertNil(bare.trailingWidth)
        XCTAssertEqual(
            SafeListRowPolicy.budget(maxWidth: 320, leadingIntrinsic: 24)
                .contentMaxWidth, 252
        )
        XCTAssertEqual(
            SafeListRowPolicy.budget(maxWidth: 320, trailingIntrinsic: 40)
                .contentMaxWidth, 236
        )
    }

    /// #46/#55 crash class: leading + trailing + padding exceed
    /// the row width — every budget clamps at 0, never negative.
    func testOversizeSlotsClampToZero() {
        let b = SafeListRowPolicy.budget(
            maxWidth: 100, leadingIntrinsic: 80, trailingIntrinsic: 80
        )
        XCTAssertEqual(b.availableWidth, 68)
        XCTAssertEqual(b.leadingWidth, 68)
        XCTAssertEqual(b.trailingWidth, 0)
        XCTAssertEqual(b.contentMaxWidth, 0)
        let tiny = SafeListRowPolicy.budget(
            maxWidth: 20, leadingIntrinsic: 24, trailingIntrinsic: 24
        )
        XCTAssertEqual(tiny.availableWidth, 0)
        XCTAssertEqual(tiny.contentMaxWidth, 0)
    }

    func testLeadingMeasuredBeforeTrailing() {
        let b = SafeListRowPolicy.budget(
            maxWidth: 132, leadingIntrinsic: 90, trailingIntrinsic: 90
        )
        XCTAssertEqual(b.leadingWidth, 90)
        XCTAssertEqual(b.trailingWidth, 0)
        XCTAssertEqual(b.contentMaxWidth, 0)
    }

    func testUnboundedWidthIsIntrinsic() {
        let b = SafeListRowPolicy.budget(
            maxWidth: nil, leadingIntrinsic: 24,
            trailingIntrinsic: 40, contentIntrinsic: 200
        )
        XCTAssertNil(b.availableWidth)
        XCTAssertNil(b.contentMaxWidth)
        XCTAssertEqual(b.layoutWidth, 320)
        XCTAssertEqual(
            SafeListRowPolicy.budget(
                maxWidth: nil, minWidth: 500, contentIntrinsic: 100
            ).layoutWidth, 500
        )
    }

    func testHeightContract() {
        XCTAssertEqual(SafeListRowPolicy.layoutHeight(tallestSlotHeight: 20), 56)
        XCTAssertEqual(SafeListRowPolicy.layoutHeight(tallestSlotHeight: 60), 80)
        XCTAssertEqual(
            SafeListRowPolicy.layoutHeight(
                tallestSlotHeight: 200, maxRowHeight: 100
            ), 100
        )
        XCTAssertEqual(
            SafeListRowPolicy.layoutHeight(
                tallestSlotHeight: 20, minRowHeight: 72
            ), 72
        )
        XCTAssertEqual(SafeListRowPolicy.centredY(layoutHeight: 56, slotHeight: 24), 16)
        XCTAssertEqual(SafeListRowPolicy.centredY(layoutHeight: 56, slotHeight: 80), 0)
    }

    func testNegativeInputsClamp() {
        let b = SafeListRowPolicy.budget(
            maxWidth: 320, leadingIntrinsic: -5, trailingIntrinsic: -1,
            horizontalPadding: -16, itemSpacing: -12
        )
        XCTAssertEqual(b.availableWidth, 320)
        XCTAssertEqual(b.contentMaxWidth, 320)
    }

    /// Source-scan ban analogue: raw ListItem construction is
    /// flagged with file:line; SafeListRow and lookalike names
    /// are not. At landing this runs over the app target's
    /// Swift sources (excluding the policy file and tests).
    func testRawListItemScanBan() {
        XCTAssertEqual(
            SafeListRowPolicy.rawListItemViolations(sources: [
                (name: "A.swift", content: "SafeListRow(headline: x)\n"),
            ]), []
        )
        XCTAssertEqual(
            SafeListRowPolicy.rawListItemViolations(sources: [
                (name: "A.swift", content: "let a = 1\nListItem(headline: x)\n"),
            ]), ["A.swift:2"]
        )
        XCTAssertEqual(
            SafeListRowPolicy.rawListItemViolations(sources: [
                (name: "A.swift", content: "MyListItem(x)\nListItems(y)\n"),
            ]), []
        )
        XCTAssertEqual(
            SafeListRowPolicy.rawListItemViolations(sources: [
                (name: "B.kt",
                 content: "import androidx.compose.material3.ListItem\n"),
            ]), ["B.kt:import"]
        )
    }
}
