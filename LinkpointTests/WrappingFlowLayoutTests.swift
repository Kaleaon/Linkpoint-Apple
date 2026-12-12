import CoreGraphics
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class WrappingFlowLayoutTests: XCTestCase {
    func testEmptyInputProducesZeroBoundingSize() {
        let result = WrappingFlowLayout.arrange(
            itemSizes: [],
            maxWidth: 375,
            horizontalSpacing: 8,
            verticalSpacing: 8
        )
        XCTAssertTrue(result.rows.isEmpty)
        XCTAssertTrue(result.frames.isEmpty)
        XCTAssertEqual(result.boundingSize, .zero)
    }

    func testItemsFittingOnSingleRowDoNotWrap() {
        // 3 items: 80 + 8 + 80 + 8 + 80 = 256 <= 375
        let sizes = [
            CGSize(width: 80, height: 36),
            CGSize(width: 80, height: 36),
            CGSize(width: 80, height: 36),
        ]
        let result = WrappingFlowLayout.arrange(
            itemSizes: sizes,
            maxWidth: 375,
            horizontalSpacing: 8,
            verticalSpacing: 8
        )
        XCTAssertEqual(result.rows.count, 1)
        XCTAssertEqual(result.rows[0], WrappingFlowRow(indices: [0, 1, 2], width: 256, height: 36))
        XCTAssertEqual(result.boundingSize, CGSize(width: 256, height: 36))
        XCTAssertEqual(result.frames, [
            CGRect(x: 0, y: 0, width: 80, height: 36),
            CGRect(x: 88, y: 0, width: 80, height: 36),
            CGRect(x: 176, y: 0, width: 80, height: 36),
        ])
    }

    func testExactBoundaryFitsWithoutWrapping() {
        // 100 + 8 + 100 = 208 == maxWidth
        let sizes = [
            CGSize(width: 100, height: 40),
            CGSize(width: 100, height: 40),
        ]
        let result = WrappingFlowLayout.arrange(
            itemSizes: sizes,
            maxWidth: 208,
            horizontalSpacing: 8,
            verticalSpacing: 8
        )
        XCTAssertEqual(result.rows.count, 1)
        XCTAssertEqual(result.boundingSize, CGSize(width: 208, height: 40))
    }

    func testCrowdedActionRowWrapsOnCompactIphoneWidth() {
        // Simulates 5 action buttons (e.g. Play, Stop, Loop, Resume, Go to start)
        // in a 343 pt content column on a 375 pt iPhone viewport.
        let sizes = [
            CGSize(width: 72, height: 44),
            CGSize(width: 76, height: 44),
            CGSize(width: 78, height: 44),
            CGSize(width: 98, height: 44),
            CGSize(width: 120, height: 44),
        ]
        // Row 0: 72 + 8 + 76 + 8 + 78 = 242; + 8 + 98 = 348 > 343 -> wraps before index 3
        // Row 1: 98 + 8 + 120 = 226 <= 343
        let result = WrappingFlowLayout.arrange(
            itemSizes: sizes,
            maxWidth: 343,
            horizontalSpacing: 8,
            verticalSpacing: 8
        )
        XCTAssertEqual(result.rows.count, 2)
        XCTAssertEqual(result.rows[0], WrappingFlowRow(indices: [0, 1, 2], width: 242, height: 44))
        XCTAssertEqual(result.rows[1], WrappingFlowRow(indices: [3, 4], width: 226, height: 44))
        XCTAssertEqual(result.boundingSize, CGSize(width: 242, height: 96))
        XCTAssertEqual(result.frames[3], CGRect(x: 0, y: 52, width: 98, height: 44))
        XCTAssertEqual(result.frames[4], CGRect(x: 106, y: 52, width: 120, height: 44))
        for frame in result.frames {
            XCTAssertLessThanOrEqual(frame.maxX, 343)
        }
    }

    func testVariableRowHeightsAdvanceNextRowByTallestItem() {
        let sizes = [
            CGSize(width: 120, height: 32),
            CGSize(width: 120, height: 54),
            CGSize(width: 120, height: 40),
        ]
        // Row 0: 120 + 10 + 120 = 250 <= 260, height = 54
        // Row 1: starts at y = 54 + 12 = 66, height = 40
        let result = WrappingFlowLayout.arrange(
            itemSizes: sizes,
            maxWidth: 260,
            horizontalSpacing: 10,
            verticalSpacing: 12
        )
        XCTAssertEqual(result.rows.count, 2)
        XCTAssertEqual(result.rows[0].height, 54)
        XCTAssertEqual(result.rows[1].height, 40)
        XCTAssertEqual(result.frames[2], CGRect(x: 0, y: 66, width: 120, height: 40))
        XCTAssertEqual(result.boundingSize, CGSize(width: 250, height: 106))
    }

    func testSingleOversizedItemOccupiesItsOwnRow() {
        let sizes = [
            CGSize(width: 400, height: 48),
            CGSize(width: 100, height: 48),
        ]
        let result = WrappingFlowLayout.arrange(
            itemSizes: sizes,
            maxWidth: 320,
            horizontalSpacing: 8,
            verticalSpacing: 8
        )
        XCTAssertEqual(result.rows.count, 2)
        XCTAssertEqual(result.rows[0], WrappingFlowRow(indices: [0], width: 400, height: 48))
        XCTAssertEqual(result.rows[1], WrappingFlowRow(indices: [1], width: 100, height: 48))
        XCTAssertEqual(result.boundingSize, CGSize(width: 400, height: 104))
    }

    func testUnboundedWidthKeepsAllItemsOnOneRow() {
        let sizes = [
            CGSize(width: 150, height: 40),
            CGSize(width: 150, height: 40),
            CGSize(width: 150, height: 40),
        ]
        let result = WrappingFlowLayout.arrange(
            itemSizes: sizes,
            maxWidth: nil,
            horizontalSpacing: 8,
            verticalSpacing: 8
        )
        XCTAssertEqual(result.rows.count, 1)
        XCTAssertEqual(result.boundingSize, CGSize(width: 466, height: 40))
    }

    func testSheetChromePresentationContextControlsDismissButton() {
        XCTAssertTrue(SheetChromeModifier.shouldShowDismissButton(
            override: nil,
            environment: .modalSheet
        ))
        XCTAssertFalse(SheetChromeModifier.shouldShowDismissButton(
            override: nil,
            environment: .dockedPanel
        ))
        XCTAssertFalse(SheetChromeModifier.shouldShowDismissButton(
            override: .dockedPanel,
            environment: .modalSheet
        ))
        XCTAssertTrue(SheetChromeModifier.shouldShowDismissButton(
            override: .modalSheet,
            environment: .dockedPanel
        ))
        XCTAssertFalse(SheetChromeModifier.shouldShowDismissButton(
            override: nil,
            environment: .modalSheet,
            embeddedInNavigationStack: true
        ))
        XCTAssertFalse(SheetChromeModifier.shouldShowDismissButton(
            override: .modalSheet,
            environment: .modalSheet,
            embeddedInNavigationStack: true
        ))
    }
}
