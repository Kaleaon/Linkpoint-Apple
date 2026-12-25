// Mirror cycle 581 — Android PR #640 track tokens +
// ThemedCard kits. UNVERIFIED-ON-APPLE until Xcode /
// Appetize executes these.

#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif
import XCTest

final class ProgressTrackTokensPolicyTests: XCTestCase {
    typealias Policy = ProgressTrackTokensPolicy

    func testFlatRectangleCapTonalPill() {
        XCTAssertEqual(
            Policy.progressTrackShape(card: .flat, cornerSmall: 8),
            .rectangle
        )
        XCTAssertEqual(
            Policy.progressTrackShape(card: .cap, cornerSmall: 0),
            .pill
        )
        XCTAssertEqual(
            Policy.progressTrackShape(card: .tonal, cornerSmall: 2),
            .pill
        )
    }

    func testChamferCutFloorsAtFour() {
        XCTAssertEqual(
            Policy.progressTrackShape(card: .chamfer, cornerSmall: 2),
            .chamfer(cut: 4)
        )
        XCTAssertEqual(
            Policy.progressTrackShape(card: .chamfer, cornerSmall: 6),
            .chamfer(cut: 6)
        )
    }

    func testBoxRuleQuietCornerOrRectangle() {
        for card in [CardStyle.box, .rule, .quiet] {
            XCTAssertEqual(
                Policy.progressTrackShape(card: card, cornerSmall: 0),
                .rectangle
            )
            XCTAssertEqual(
                Policy.progressTrackShape(card: card, cornerSmall: 3),
                .rounded(radius: 3)
            )
        }
    }

    func testSoftPillAtTenElseFloored() {
        XCTAssertEqual(
            Policy.progressTrackShape(card: .soft, cornerSmall: 10),
            .pill
        )
        XCTAssertEqual(
            Policy.progressTrackShape(card: .soft, cornerSmall: 8),
            .rounded(radius: 8)
        )
        XCTAssertEqual(
            Policy.progressTrackShape(card: .soft, cornerSmall: 1),
            .rounded(radius: 6)
        )
    }

    func testCrtBevelGlossFrostedTrackShapes() {
        XCTAssertEqual(
            Policy.progressTrackShape(card: .crt, cornerSmall: 0),
            .rectangle
        )
        XCTAssertEqual(
            Policy.progressTrackShape(card: .crt, cornerSmall: 2),
            .rounded(radius: 2)
        )
        XCTAssertEqual(
            Policy.progressTrackShape(card: .bevel, cornerSmall: 0),
            .rectangle
        )
        XCTAssertEqual(
            Policy.progressTrackShape(card: .bevel, cornerSmall: 10),
            .pill
        )
        XCTAssertEqual(
            Policy.progressTrackShape(card: .bevel, cornerSmall: 3),
            .rounded(radius: 6)
        )
        for card in [CardStyle.gloss, .frosted] {
            XCTAssertEqual(
                Policy.progressTrackShape(card: card, cornerSmall: 10),
                .pill
            )
            XCTAssertEqual(
                Policy.progressTrackShape(card: card, cornerSmall: 1),
                .rounded(radius: 6)
            )
        }
    }

    func testNonFiniteCornerSanitised() {
        XCTAssertEqual(
            Policy.progressTrackShape(card: .box, cornerSmall: .nan),
            .rectangle
        )
        XCTAssertEqual(
            Policy.progressTrackShape(card: .chamfer, cornerSmall: -2),
            .chamfer(cut: 4)
        )
        XCTAssertEqual(
            Policy.progressTrackShape(
                card: .soft, cornerSmall: .infinity
            ),
            .rounded(radius: 6)
        )
    }

    func testPillRadiusHalfHeight() {
        XCTAssertEqual(
            Policy.resolvedRadius(shape: .pill, height: 6), 3
        )
        XCTAssertEqual(
            Policy.resolvedRadius(shape: .pill, height: 16), 8
        )
        XCTAssertEqual(
            Policy.resolvedRadius(
                shape: .chamfer(cut: 6), height: 6
            ), 3
        )
        XCTAssertEqual(
            Policy.resolvedRadius(shape: .rectangle, height: 16), 0
        )
    }

    func testTrackChromeDefaultsBorderFloor() {
        let linear = Policy.trackChrome(
            card: .flat, cornerSmall: 0,
            controlBorderWidth: 0, stacked: false
        )
        XCTAssertEqual(linear.shape, .rectangle)
        XCTAssertEqual(linear.height, 6)
        XCTAssertEqual(linear.borderWidth, 1)
        XCTAssertEqual(linear.minimumRowHeight, 44)
        let stacked = Policy.trackChrome(
            card: .cap, cornerSmall: 0,
            controlBorderWidth: 2, stacked: true
        )
        XCTAssertEqual(stacked.shape, .pill)
        XCTAssertEqual(stacked.height, 16)
        XCTAssertEqual(stacked.radius, 8)
        let overridden = Policy.trackChrome(
            card: .cap, cornerSmall: 0,
            controlBorderWidth: 1, stacked: false,
            shapeOverride: .rectangle
        )
        XCTAssertEqual(overridden.shape, .rectangle)
    }

    func testProgressClampAndSegments() {
        XCTAssertEqual(Policy.clampedProgress(-1), 0)
        XCTAssertEqual(Policy.clampedProgress(2), 1)
        XCTAssertEqual(Policy.clampedProgress(.nan), 0)
        let widths = Policy.segmentWidths(
            fractions: [0.5, 0.01, .nan, -1, 0.9],
            trackWidth: 100
        )
        XCTAssertEqual(widths, [50, 3, 0, 0, 47])
        XCTAssertEqual(
            Policy.segmentWidths(fractions: [1], trackWidth: 0),
            [0]
        )
    }

    func testStateBlockPlans() {
        let error = Policy.stateBlockPlan(
            kind: .error, card: .box, cornerSmall: 4,
            controlBorderWidth: 2
        )
        XCTAssertEqual(
            error.container, .errorContainer(alpha: 0.28)
        )
        XCTAssertEqual(error.semanticBorderWidth, 2)
        XCTAssertEqual(error.semanticBorderAlpha, 0.45)
        XCTAssertFalse(error.useDefaultBorder)
        XCTAssertEqual(error.accent, .error)
        XCTAssertTrue(error.iconBoxUsesBadgeShape)
        XCTAssertTrue(error.detailBoxUsesTileShape)
        XCTAssertEqual(error.skeletonBarShape, .rounded(radius: 4))
        let flatError = Policy.stateBlockPlan(
            kind: .error, card: .flat, cornerSmall: 0,
            controlBorderWidth: 2
        )
        XCTAssertNil(flatError.semanticBorderWidth)
        XCTAssertEqual(flatError.skeletonBarShape, .rectangle)
        let stale = Policy.stateBlockPlan(
            kind: .stale, card: .soft, cornerSmall: 12,
            controlBorderWidth: 1
        )
        XCTAssertEqual(stale.accent, .warning)
        XCTAssertEqual(stale.container, .themedDefault)
        XCTAssertEqual(stale.skeletonBarShape, .pill)
        XCTAssertEqual(
            Policy.stateBlockPlan(
                kind: .empty, card: .box, cornerSmall: 4,
                controlBorderWidth: 1
            ).accent, .none
        )
    }

    func testAsyncBannerAndCompactPadding() {
        let failure = Policy.asyncBannerPlan(
            isError: true, card: .chamfer, cornerSmall: 4,
            controlBorderWidth: 1
        )
        XCTAssertEqual(failure.container, .errorContainerSolid)
        XCTAssertEqual(failure.accent, .error)
        XCTAssertFalse(failure.useDefaultBorder)
        XCTAssertEqual(failure.skeletonBarShape, .chamfer(cut: 4))
        let success = Policy.asyncBannerPlan(
            isError: false, card: .tonal, cornerSmall: 0,
            controlBorderWidth: 1
        )
        XCTAssertEqual(success.container, .primaryContainerSolid)
        XCTAssertNil(success.semanticBorderWidth)
        let compact = Policy.compactCardPadding(accentBarWidth: 10)
        XCTAssertEqual(compact.leading, 8)
        XCTAssertEqual(compact.trailing, 12)
        XCTAssertEqual(compact.maximumLines, 1)
        XCTAssertTrue(compact.truncatesWithEllipsis)
        XCTAssertEqual(
            Policy.compactCardPadding(accentBarWidth: 0).leading, 12
        )
    }

    func testStateBlockScroll1948() {
        typealias P = StateBlockScrollPolicy
        // Bounded host: the block scrolls itself.
        XCTAssertEqual(
            P.decision(
                scrollable: true, boundedHeightPt: 400),
            P.Decision(
                usesOwnScroll: true,
                parentOwnsScroll: false))
        // Unbounded / unknown host (lazy-list row):
        // intrinsic height, parent owns scrolling.
        for height in [nil, Double.infinity] {
            XCTAssertEqual(
                P.decision(
                    scrollable: true,
                    boundedHeightPt: height),
                P.Decision(
                    usesOwnScroll: false,
                    parentOwnsScroll: true))
        }
        // Garbage heights count as unbounded.
        for bad in [Double.nan, 0, -10] {
            XCTAssertFalse(
                P.decision(
                    scrollable: true,
                    boundedHeightPt: bad).usesOwnScroll)
        }
        // Not scrollable: never own-scrolls, even
        // in a bounded host.
        XCTAssertEqual(
            P.decision(
                scrollable: false, boundedHeightPt: 400),
            P.Decision(
                usesOwnScroll: false,
                parentOwnsScroll: true))
    }

    func testStateBlockScrollHost1060() {
        typealias H = StateBlockScrollHostPolicy
        // Bounded sheet: own-scroll, capped to
        // measured minus safe area.
        XCTAssertEqual(
            H.plan(
                host: .boundedSheet, scrollable: true,
                measuredHeightPt: 400,
                safeAreaBottomPt: 34),
            H.Plan(
                usesOwnScroll: true,
                parentOwnsScroll: false,
                effectiveBoundedHeightPt: 366,
                showsScrollIndicators: true,
                capsHeightToEffectiveBound: true,
                scrollGestureEnabled: true,
                accessibilityAdjustable: true))
        // Keyboard shrinks the effective bound.
        XCTAssertEqual(
            H.plan(
                host: .boundedSheet, scrollable: true,
                measuredHeightPt: 400,
                safeAreaBottomPt: 34,
                keyboardHeightPt: 300
            ).effectiveBoundedHeightPt, 66)
        // Keyboard + safe area consume the host:
        // unbounded, parent owns scrolling.
        XCTAssertFalse(
            H.plan(
                host: .boundedSheet, scrollable: true,
                measuredHeightPt: 400,
                safeAreaBottomPt: 34,
                keyboardHeightPt: 400).usesOwnScroll)
        // Lazy-list / unknown hosts are unbounded
        // by declaration even with a finite
        // measurement.
        for host in [H.HostContext.lazyListRow, .unknown] {
            let plan = H.plan(
                host: host, scrollable: true,
                measuredHeightPt: 400)
            XCTAssertFalse(plan.usesOwnScroll)
            XCTAssertTrue(plan.parentOwnsScroll)
            XCTAssertNil(plan.effectiveBoundedHeightPt)
            XCTAssertFalse(plan.showsScrollIndicators)
            XCTAssertFalse(plan.scrollGestureEnabled)
        }
        // Not scrollable: never own-scrolls.
        XCTAssertFalse(
            H.plan(
                host: .boundedSheet, scrollable: false,
                measuredHeightPt: 400).usesOwnScroll)
        // Garbage measured height is unbounded;
        // garbage insets count as zero.
        XCTAssertFalse(
            H.plan(
                host: .boundedSheet, scrollable: true,
                measuredHeightPt: .nan).usesOwnScroll)
        XCTAssertEqual(
            H.plan(
                host: .boundedSheet, scrollable: true,
                measuredHeightPt: 400,
                safeAreaBottomPt: .nan,
                keyboardHeightPt: -5
            ).effectiveBoundedHeightPt, 400)
    }
}
