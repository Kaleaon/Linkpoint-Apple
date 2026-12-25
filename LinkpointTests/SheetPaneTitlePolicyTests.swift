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

    func testCompactHeightSheetScroll1941() {
        typealias P = CompactHeightSheetScrollPolicy
        XCTAssertEqual(P.compactHeightThreshold, 480)
        XCTAssertEqual(P.compactMinBodyHeight, 72)
        // Adaptive by default; explicit opt-out wins
        // for independently scrolling bodies.
        XCTAssertTrue(P.resolveAdaptive(explicit: nil))
        XCTAssertTrue(P.resolveAdaptive(explicit: true))
        XCTAssertFalse(P.resolveAdaptive(explicit: false))
        // Unified scroll only bounded + under 480.
        XCTAssertTrue(P.useUnifiedScroll(
            adaptive: true, boundedHeight: 479))
        XCTAssertFalse(P.useUnifiedScroll(
            adaptive: true, boundedHeight: 480))
        XCTAssertFalse(P.useUnifiedScroll(
            adaptive: true, boundedHeight: 800))
        XCTAssertFalse(P.useUnifiedScroll(
            adaptive: false, boundedHeight: 300))
        XCTAssertFalse(P.useUnifiedScroll(
            adaptive: true, boundedHeight: nil))
        XCTAssertFalse(P.useUnifiedScroll(
            adaptive: true, boundedHeight: .infinity))
        XCTAssertFalse(P.useUnifiedScroll(
            adaptive: true, boundedHeight: -1))
        // Scroll on if body asked or unified kicked in.
        XCTAssertTrue(P.enableVerticalScroll(
            scrollableBody: true, unifiedScroll: false))
        XCTAssertTrue(P.enableVerticalScroll(
            scrollableBody: false, unifiedScroll: true))
        XCTAssertFalse(P.enableVerticalScroll(
            scrollableBody: false, unifiedScroll: false))
    }

    func testCompactHeightClampBounds1941() {
        typealias P = CompactHeightSheetScrollPolicy
        var b = P.clampHeightBounds(
            availableHeight: 300, minHeight: 400,
            maxHeight: 600)
        XCTAssertEqual(b.minHeight, 300)
        XCTAssertEqual(b.maxHeight, 300)
        b = P.clampHeightBounds(
            availableHeight: 300, minHeight: 100,
            maxHeight: 600)
        XCTAssertEqual(b.minHeight, 100)
        XCTAssertEqual(b.maxHeight, 300)
        b = P.clampHeightBounds(
            availableHeight: 300, minHeight: nil,
            maxHeight: nil)
        XCTAssertNil(b.minHeight)
        XCTAssertEqual(b.maxHeight, 300)
        // Unbounded viewport: bounds unchanged.
        b = P.clampHeightBounds(
            availableHeight: nil, minHeight: 100,
            maxHeight: 600)
        XCTAssertEqual(b.minHeight, 100)
        XCTAssertEqual(b.maxHeight, 600)
        b = P.clampHeightBounds(
            availableHeight: .infinity, minHeight: 100,
            maxHeight: 600)
        XCTAssertEqual(b.maxHeight, 600)
        // Negative available/bounds sanitise to 0.
        b = P.clampHeightBounds(
            availableHeight: -50, minHeight: 100,
            maxHeight: 600)
        XCTAssertEqual(b.minHeight, 0)
        XCTAssertEqual(b.maxHeight, 0)
        b = P.clampHeightBounds(
            availableHeight: 300, minHeight: -10,
            maxHeight: -5)
        XCTAssertEqual(b.minHeight, 0)
        XCTAssertEqual(b.maxHeight, 0)
    }

    func testCompactMinBodyHeight1941() {
        typealias P = CompactHeightSheetScrollPolicy
        XCTAssertEqual(
            P.effectiveMinBodyHeight(availableHeight: 800),
            72)
        XCTAssertEqual(
            P.effectiveMinBodyHeight(availableHeight: 50),
            50)
        XCTAssertEqual(
            P.effectiveMinBodyHeight(availableHeight: nil),
            72)
        XCTAssertEqual(
            P.effectiveMinBodyHeight(
                availableHeight: 300, requested: 400),
            300)
    }

    func testPhototoolsCompactBody1949() {
        typealias P = PhototoolsCompactBodyPolicy
        // Android wave42 b8c6698d: 160 unpinned the
        // capture footer at a 380pt panel, so the
        // request floor is 112 (24pt viewport at
        // the floor); 72 remains the usable ideal.
        XCTAssertEqual(P.compactMinBodyHeightPt, 112)
        XCTAssertEqual(P.usableTabViewportPt, 72)
        XCTAssertEqual(
            P.tabViewportHeightPt(bodySlotHeightPt: 112),
            24)
        // The Android crush: 77pt slot, 0pt viewport,
        // yet it cleared the old 72pt default.
        XCTAssertEqual(
            P.tabViewportHeightPt(bodySlotHeightPt: 77),
            0)
        XCTAssertEqual(
            P.tabViewportHeightPt(bodySlotHeightPt: 160),
            72)
        XCTAssertEqual(
            P.tabViewportHeightPt(bodySlotHeightPt: 200),
            112)
        XCTAssertEqual(
            P.tabViewportHeightPt(bodySlotHeightPt: .nan),
            0)
        // Compact + crushed slot unpins chrome;
        // exactly 112 does not need to, and a 159pt
        // slot no longer unpins (footer stays put).
        XCTAssertTrue(P.shouldUnpinChrome(
            adaptive: true, boundedHeightPt: 360,
            bodySlotHeightPt: 77))
        XCTAssertTrue(P.shouldUnpinChrome(
            adaptive: true, boundedHeightPt: 360,
            bodySlotHeightPt: 111))
        XCTAssertFalse(P.shouldUnpinChrome(
            adaptive: true, boundedHeightPt: 360,
            bodySlotHeightPt: 112))
        XCTAssertFalse(P.shouldUnpinChrome(
            adaptive: true, boundedHeightPt: 360,
            bodySlotHeightPt: 159))
        // Non-compact / opted-out / unmeasured: no.
        XCTAssertFalse(P.shouldUnpinChrome(
            adaptive: true, boundedHeightPt: 480,
            bodySlotHeightPt: 77))
        XCTAssertFalse(P.shouldUnpinChrome(
            adaptive: false, boundedHeightPt: 360,
            bodySlotHeightPt: 77))
        XCTAssertFalse(P.shouldUnpinChrome(
            adaptive: true, boundedHeightPt: nil,
            bodySlotHeightPt: 77))
        XCTAssertFalse(P.shouldUnpinChrome(
            adaptive: true, boundedHeightPt: 360,
            bodySlotHeightPt: nil))
        // Segmented tabs: 48pt floor in every style,
        // even under a 45pt density token or a low
        // explicit minimum; larger values raise it.
        XCTAssertEqual(
            P.segmentedTabTouchHeightPt(
                densityMinTouchPt: 45), 48)
        XCTAssertEqual(
            P.segmentedTabTouchHeightPt(
                densityMinTouchPt: 45,
                explicitMinTouchPt: 40), 48)
        XCTAssertEqual(
            P.segmentedTabTouchHeightPt(
                densityMinTouchPt: 52), 52)
        XCTAssertEqual(
            P.segmentedTabTouchHeightPt(
                densityMinTouchPt: .nan), 48)
    }

    func testPanelContentWidthPolicy1952() {
        typealias P = PanelContentWidthPolicy
        XCTAssertEqual(P.reading.defaultMaxWidthPt, 760)
        XCTAssertNil(P.wideGrid.defaultMaxWidthPt)
        XCTAssertNil(P.fullWorkspace.defaultMaxWidthPt)
        XCTAssertTrue(P.reading.respectLookMeasure)
        XCTAssertFalse(P.wideGrid.respectLookMeasure)
        XCTAssertFalse(P.fullWorkspace.respectLookMeasure)
        // Panel reading measure: reading only.
        XCTAssertEqual(
            P.resolvePanelReadingMeasurePt(
                lookMeasurePt: 520), 520)
        XCTAssertNil(P.resolvePanelReadingMeasurePt(
            lookMeasurePt: 520, policy: .wideGrid))
        XCTAssertNil(P.resolvePanelReadingMeasurePt(
            lookMeasurePt: 520, policy: .fullWorkspace))
        XCTAssertNil(P.resolvePanelReadingMeasurePt(
            lookMeasurePt: 520,
            applyReadingMeasure: false))
        XCTAssertNil(P.resolvePanelReadingMeasurePt(
            lookMeasurePt: .nan))
        // Effective cap: reading clamps to Press 520,
        // wide keeps explicit 720, full drops even that.
        XCTAssertEqual(
            P.effectiveResponsiveMaxWidthPt(
                lookMeasurePt: 520), 520)
        XCTAssertEqual(
            P.effectiveResponsiveMaxWidthPt(
                maxWidthPt: 720, lookMeasurePt: 520,
                policy: .wideGrid), 720)
        XCTAssertNil(P.effectiveResponsiveMaxWidthPt(
            maxWidthPt: 720, lookMeasurePt: 520,
            policy: .fullWorkspace))
        XCTAssertEqual(
            P.effectiveResponsiveMaxWidthPt(
                maxWidthPt: nil, lookMeasurePt: 520),
            520)
        XCTAssertEqual(
            P.effectiveResponsiveMaxWidthPt(
                lookMeasurePt: nil), 760)
        XCTAssertEqual(
            P.effectiveResponsiveMaxWidthPt(
                lookMeasurePt: 520,
                respectLookMeasure: false), 760)
        XCTAssertNil(P.effectiveResponsiveMaxWidthPt(
            maxWidthPt: .infinity, lookMeasurePt: nil))
        // Places: full > wide tile >=600 > reading.
        XCTAssertEqual(
            P.placesPanelWidthPolicy(
                windowWidthPt: 390, isFullWidth: true,
                isTileViewActive: false),
            .fullWorkspace)
        XCTAssertEqual(
            P.placesPanelWidthPolicy(
                windowWidthPt: 600, isFullWidth: false,
                isTileViewActive: true),
            .wideGrid)
        XCTAssertEqual(
            P.placesPanelWidthPolicy(
                windowWidthPt: 599, isFullWidth: false,
                isTileViewActive: true),
            .reading)
        XCTAssertEqual(
            P.placesPanelWidthPolicy(
                windowWidthPt: .nan, isFullWidth: false,
                isTileViewActive: true),
            .reading)
        XCTAssertEqual(
            P.placesDrawerMaxWidthPt(
                windowWidthPt: 1024,
                isTileViewActive: true), 720)
        XCTAssertEqual(
            P.placesDrawerMaxWidthPt(
                windowWidthPt: 1024,
                isTileViewActive: false), 420)
    }
}
