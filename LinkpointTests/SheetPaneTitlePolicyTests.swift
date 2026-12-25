import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class SheetPaneTitlePolicyTests: XCTestCase {
    func testExplicitPaneTitleWinsOverHeader() {
        XCTAssertEqual(
            SheetPaneTitlePolicy.resolve(
                paneTitle: "Create in Objects",
                headerTitle: "Objects"
            ),
            "Create in Objects"
        )
    }

    func testHeaderTitleIsTheFallbackPaneTitle() {
        // Android 72a653c3: paneTitleText is the same title
        // the sheet header shows.
        XCTAssertEqual(
            SheetPaneTitlePolicy.resolve(headerTitle: "Objects"),
            "Objects"
        )
    }

    func testBlankPaneTitleFallsBackToHeader() {
        XCTAssertEqual(
            SheetPaneTitlePolicy.resolve(
                paneTitle: "  \n ",
                headerTitle: "My Folder"
            ),
            "My Folder"
        )
    }

    func testNeitherTitleResolvesToNil() {
        XCTAssertNil(SheetPaneTitlePolicy.resolve())
        XCTAssertNil(
            SheetPaneTitlePolicy.resolve(
                paneTitle: "",
                headerTitle: "   "
            )
        )
    }

    func testContractRequiresTitleOrPaneTitle() {
        XCTAssertFalse(SheetPaneTitlePolicy.isSatisfied())
        XCTAssertTrue(
            SheetPaneTitlePolicy.isSatisfied(headerTitle: "Objects")
        )
        XCTAssertTrue(
            SheetPaneTitlePolicy.isSatisfied(paneTitle: "Create")
        )
    }

    func testWhitespaceFoldsToOneAnnouncementLine() {
        XCTAssertEqual(
            SheetPaneTitlePolicy.resolve(
                headerTitle: "  My\n  Folder\tName "
            ),
            "My Folder Name"
        )
    }

    func testUserNamesAreNeverTruncated() {
        let longName = String(repeating: "LongFolderName ", count: 20)
            .trimmingCharacters(in: .whitespaces)
        XCTAssertEqual(
            SheetPaneTitlePolicy.resolve(headerTitle: longName),
            longName
        )
    }

    func testNormalizedNilAndBlankAreNil() {
        XCTAssertNil(SheetPaneTitlePolicy.normalized(nil))
        XCTAssertNil(SheetPaneTitlePolicy.normalized(" \n\t "))
        XCTAssertEqual(
            SheetPaneTitlePolicy.normalized(" Objects "),
            "Objects"
        )
    }

    // Session 1927: bottom-sheet top inset (Android
    // 480aef3f) -- scrim full-window, clearance inside,
    // height bound window/pane minus clearance.
    func testBottomSheetTopInset1927() {
        typealias P = BottomSheetTopInsetPolicy
        XCTAssertTrue(P.scrimIgnoresSafeArea)
        XCTAssertTrue(P.topClearanceInsideSheet)
        XCTAssertEqual(P.topClearance(topSafeInset: 47), 47)
        XCTAssertEqual(P.topClearance(topSafeInset: 0), 0)
        XCTAssertEqual(P.topClearance(topSafeInset: -5), 0)
        XCTAssertEqual(P.topClearance(topSafeInset: .nan), 0)
        XCTAssertEqual(
            P.maxHeight(windowHeight: 800, topSafeInset: 47), 753)
        XCTAssertEqual(
            P.maxHeight(windowHeight: 800, topSafeInset: 0), 800)
        // Inset taller than the window clamps at zero.
        XCTAssertEqual(
            P.maxHeight(windowHeight: 40, topSafeInset: 47), 0)
        // Unknown window height: no bound.
        XCTAssertNil(P.maxHeight(windowHeight: 0, topSafeInset: 47))
        XCTAssertNil(
            P.maxHeight(windowHeight: -1, topSafeInset: 47))
        XCTAssertNil(
            P.maxHeight(windowHeight: .infinity, topSafeInset: 47))
    }

    func testBottomSheetPaneTopInset1927() {
        typealias P = BottomSheetTopInsetPolicy
        // Pane top already clears part of the inset.
        XCTAssertEqual(
            P.remainingTopClearance(
                topSafeInset: 47, paneTopOffset: 20), 27)
        // Pane below the inset owes nothing.
        XCTAssertEqual(
            P.remainingTopClearance(
                topSafeInset: 47, paneTopOffset: 60), 0)
        XCTAssertEqual(
            P.remainingTopClearance(
                topSafeInset: 47, paneTopOffset: 47), 0)
        XCTAssertEqual(
            P.maxHeight(
                paneHeight: 600, topSafeInset: 47,
                paneTopOffset: 20), 573)
        XCTAssertEqual(
            P.maxHeight(
                paneHeight: 600, topSafeInset: 47,
                paneTopOffset: 60), 600)
        XCTAssertEqual(
            P.maxHeight(
                paneHeight: 20, topSafeInset: 47,
                paneTopOffset: 0), 0)
        XCTAssertNil(
            P.maxHeight(
                paneHeight: 0, topSafeInset: 47,
                paneTopOffset: 0))
    }

    func testBottomSheetTopInsetSanitises1927() {
        typealias P = BottomSheetTopInsetPolicy
        XCTAssertEqual(P.sanitised(.nan), 0)
        XCTAssertEqual(P.sanitised(.infinity), 0)
        XCTAssertEqual(P.sanitised(-0.5), 0)
        XCTAssertEqual(P.sanitised(12.5), 12.5)
        XCTAssertEqual(
            P.remainingTopClearance(
                topSafeInset: .nan, paneTopOffset: 10), 0)
        XCTAssertEqual(
            P.maxHeight(windowHeight: 800, topSafeInset: .nan),
            800)
    }
}
