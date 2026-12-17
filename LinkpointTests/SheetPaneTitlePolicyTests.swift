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
}
