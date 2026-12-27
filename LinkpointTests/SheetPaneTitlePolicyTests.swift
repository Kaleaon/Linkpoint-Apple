import SwiftUI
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

// Mirror cycle 1064: phototools host slot measure +
// segmented bar apply. UNVERIFIED-ON-APPLE.
final class PhototoolsHostSlotPolicyTests: XCTestCase {
    typealias P = PhototoolsHostSlotPolicy

    private func plan(
        sheetH: Double? = 360,
        sheetW: Double? = 640,
        top: Double? = 0,
        bottom: Double? = 21,
        leading: Double? = 47,
        trailing: Double? = 47,
        header: Double? = 52,
        footer: Double? = 0,
        segments: Int = 3,
        density: Double? = 45,
        previous: Bool = false
    ) -> P.Plan {
        P.plan(
            adaptive: true,
            sheetHeightPt: sheetH,
            sheetWidthPt: sheetW,
            safeAreaTopPt: top,
            safeAreaBottomPt: bottom,
            safeAreaLeadingPt: leading,
            safeAreaTrailingPt: trailing,
            pinnedHeaderPt: header,
            pinnedFooterPt: footer,
            segmentCount: segments,
            densityMinTouchPt: density,
            previousUnpinned: previous)
    }

    func testLandscapeCrushUnpins() {
        // 360 - 21 home indicator - 52 header = 287
        // body: no crush. Shrink sheet to the Android
        // case: 150 - 21 - 52 = 77 body, 0 viewport.
        XCTAssertFalse(plan().unpinChrome)
        let crushed = plan(sheetH: 150)
        XCTAssertEqual(crushed.bodySlotHeightPt, 77)
        XCTAssertTrue(crushed.unpinChrome)
        XCTAssertEqual(crushed.tabViewportHeightPt, 0)
    }

    func testSafeAreasCountedBeforeThreshold() {
        // 185 - 21 - 52 = 112 exactly (s1953 floor):
        // pinned, 24pt tab viewport at the floor.
        XCTAssertFalse(plan(sheetH: 185).unpinChrome)
        XCTAssertEqual(
            plan(sheetH: 185).tabViewportHeightPt, 24)
        // One more point of safe area: 111, unpin.
        XCTAssertTrue(
            plan(sheetH: 185, bottom: 22).unpinChrome)
    }

    func testHysteresisDelaysRepinOnly() {
        // Body 116 (sheet 189): entry says pinned,
        // previously unpinned stays unpinned (<120).
        XCTAssertFalse(plan(sheetH: 189).unpinChrome)
        XCTAssertTrue(
            plan(sheetH: 189, previous: true)
                .unpinChrome)
        // Body 120 (sheet 193): re-pins.
        XCTAssertFalse(
            plan(sheetH: 193, previous: true)
                .unpinChrome)
        // Hysteresis never unpins a roomy/non-compact
        // sheet and never acts on garbage.
        XCTAssertFalse(
            plan(sheetH: 600, previous: true)
                .unpinChrome)
        XCTAssertFalse(
            plan(sheetH: .nan, previous: true)
                .unpinChrome)
    }

    func testGarbageIsUnmeasuredNotCrush() {
        let p = plan(sheetH: nil)
        XCTAssertNil(p.bodySlotHeightPt)
        XCTAssertFalse(p.unpinChrome)
        // Garbage insets count as 0, slot still real.
        XCTAssertEqual(
            plan(top: .nan, bottom: -5)
                .bodySlotHeightPt,
            308)
        // Over-spent chrome clamps to a real 0 crush.
        let zero = plan(sheetH: 60)
        XCTAssertEqual(zero.bodySlotHeightPt, 0)
        XCTAssertTrue(zero.unpinChrome)
    }

    func testSegmentedBarApply() {
        // 45pt density token floored to 48 (s1949).
        XCTAssertEqual(plan().segmentedBarHeightPt, 48)
        XCTAssertEqual(
            plan(density: 52).segmentedBarHeightPt, 52)
        // 640 - 47 - 47 = 546 usable / 3 = 182: fits.
        XCTAssertFalse(plan().segmentedBarScrollable)
        // Narrow sheet: (200 - 94) / 3 < 44: scrolls.
        XCTAssertTrue(
            plan(sheetW: 200).segmentedBarScrollable)
        // Exactly 44 per segment fits; unknown width
        // or zero segments scrolls safely.
        XCTAssertFalse(
            plan(sheetW: 226).segmentedBarScrollable)
        XCTAssertTrue(
            plan(sheetW: nil).segmentedBarScrollable)
        XCTAssertTrue(
            plan(segments: 0).segmentedBarScrollable)
    }
}

final class NearbyChatToastBorderPolicyTests: XCTestCase {
    func testM3JoinsBorderlessChromes1955() {
        // a9360ba4: M3 toast border NONE, with stargate
        // and left rail; no stroke object at all.
        for chrome in [NavChrome.m3Expressive,
                       .stargateCommand, .leftRail] {
            let policy = NearbyChatToastBorderPolicy
                .resolve(navChrome: chrome)
            XCTAssertEqual(policy, .none)
            XCTAssertNil(policy.strokePlan(borderAlpha: 0.8))
        }
    }

    func testBevelTransparentStroke1955() {
        for chrome in [NavChrome.winampClassic,
                       .win95Classic] {
            let policy = NearbyChatToastBorderPolicy
                .resolve(navChrome: chrome)
            XCTAssertEqual(policy, .bevelTransparent)
            let plan = policy.strokePlan(borderAlpha: 0.8)
            XCTAssertEqual(plan?.widthPt, 0.5)
            XCTAssertEqual(plan?.alpha, 0)
        }
    }

    func testStandardUnfocusedRemainder1955() {
        // 17 iOS chromes - 3 none - 2 bevel = 12 standard,
        // pipBoy included (its bar border is separate).
        let standard = NavChrome.allCases.filter {
            NearbyChatToastBorderPolicy
                .resolve(navChrome: $0) == .standardUnfocused
        }
        XCTAssertEqual(standard.count, 12)
        XCTAssertTrue(standard.contains(.pipBoy))
        let policy = NearbyChatToastBorderPolicy
            .resolve(navChrome: .bottomDock)
        let plan = policy.strokePlan(borderAlpha: 0.65)
        XCTAssertNil(plan?.widthPt)
        XCTAssertEqual(plan?.alpha, 0.65)
        // Garbage alpha never turns opaque.
        XCTAssertEqual(
            policy.strokePlan(borderAlpha: .nan)?.alpha, 0)
        XCTAssertEqual(
            policy.strokePlan(borderAlpha: 2)?.alpha, 1)
        XCTAssertEqual(
            policy.strokePlan(borderAlpha: -1)?.alpha, 0)
    }

    func testThemedSurfaceCallerBorder1956() {
        // Presence from effective, value from style (metro wins).
        XCTAssertEqual(
            ThemedSurfaceCallerBorderPolicy.resolve(
                effectiveBorder: "caller", styleBorder: "metro"),
            "metro")
        // No effective border: nil even with a style border.
        XCTAssertNil(
            ThemedSurfaceCallerBorderPolicy.resolve(
                effectiveBorder: String?.none, styleBorder: "metro"))
        // Effective present, style nil: presence lost downstream.
        XCTAssertNil(
            ThemedSurfaceCallerBorderPolicy.resolve(
                effectiveBorder: "caller", styleBorder: String?.none))
        XCTAssertNil(
            ThemedSurfaceCallerBorderPolicy.resolve(
                effectiveBorder: String?.none,
                styleBorder: String?.none))
    }

    func testEntityActionButtonTextLayout1956() {
        let captured = EntityActionButtonTextLayoutPolicy.plan(
            currentLabel: "Touch Cube", capturedForLabel: "Touch Cube")
        XCTAssertTrue(captured.mergedElementSpeaksLabel)
        XCTAssertTrue(captured.innerLabelHidden)
        XCTAssertEqual(captured.labelMaxLines, 1)
        XCTAssertTrue(captured.tailTruncation)
        XCTAssertTrue(captured.exposeLayoutResult)
        // No capture yet, and stale capture for a previous label.
        XCTAssertFalse(
            EntityActionButtonTextLayoutPolicy.plan(
                currentLabel: "Touch Cube",
                capturedForLabel: nil).exposeLayoutResult)
        XCTAssertFalse(
            EntityActionButtonTextLayoutPolicy.plan(
                currentLabel: "Sit Cube",
                capturedForLabel: "Touch Cube").exposeLayoutResult)
    }

    func testChatTranscriptRowBorder1957() {
        func plan(
            active: Bool = false, keyword: Bool = false,
            historical: Bool = false, outgoing: Bool = false,
            command: Bool = false, wireframe: Bool = false,
            control: Double = 1
        ) -> ChatTranscriptRowBorderPolicy.Plan {
            ChatTranscriptRowBorderPolicy.plan(
                isActiveSearchMessage: active,
                isKeywordMatch: keyword,
                isHistorical: historical,
                isOutgoing: outgoing,
                isCommandPromptChrome: command,
                usesWireframeHudChrome: wireframe,
                controlBorderWidthPt: control)
        }
        // Wireframe active search: exactly 1pt even
        // with a fat control width, secondary colour,
        // contrast-clamped route.
        let wire = plan(
            active: true, wireframe: true, control: 3)
        XCTAssertEqual(wire.widthPt, 1)
        XCTAssertEqual(
            wire.colorSource, .activeSearchSecondary)
        XCTAssertEqual(wire.route, .contrastClamped)
        // Active search off wireframe floors at 2.
        XCTAssertEqual(
            plan(active: true, control: 1).widthPt, 2)
        XCTAssertEqual(
            plan(active: true, control: 2.5).widthPt, 2.5)
        // Pip-Boy exact token: keyword under command
        // chrome floors at 2 and still takes the exact
        // route with the keyword colour source.
        let pipKeyword = plan(
            keyword: true, command: true, control: 1)
        XCTAssertEqual(pipKeyword.widthPt, 2)
        XCTAssertEqual(pipKeyword.colorSource, .keywordLive)
        XCTAssertEqual(pipKeyword.route, .exactToken)
        // Pip-Boy token sources by direction/history.
        XCTAssertEqual(
            plan(historical: true, outgoing: true,
                 command: true).colorSource,
            .pipBoyOutgoingHistorical)
        XCTAssertEqual(
            plan(outgoing: true, command: true)
                .colorSource,
            .pipBoyOutgoingLive)
        XCTAssertEqual(
            plan(historical: true, command: true)
                .colorSource,
            .pipBoyIncoming)
        XCTAssertEqual(
            plan(command: true).route, .exactToken)
        // Active search under command chrome leaves
        // the exact route.
        XCTAssertEqual(
            plan(active: true, command: true).route,
            .contrastClamped)
        // Plain rows: 1pt floor, source ladder.
        XCTAssertEqual(plan(control: 0).widthPt, 1)
        XCTAssertEqual(
            plan(historical: true, outgoing: true)
                .colorSource,
            .historicalOutgoingPrimary24)
        XCTAssertEqual(
            plan(historical: true).colorSource,
            .historicalOutlineVariant)
        XCTAssertEqual(
            plan(outgoing: true).colorSource,
            .outgoingPrimary35)
        XCTAssertEqual(
            plan().colorSource, .outlineVariant)
        XCTAssertEqual(
            plan(keyword: true, historical: true)
                .colorSource,
            .keywordHistorical)
        // Garbage control width never thins a row.
        XCTAssertEqual(plan(control: .nan).widthPt, 1)
        XCTAssertEqual(
            plan(active: true, control: -4).widthPt, 2)
        // Wireframe derivation: BOX + exact zero only.
        XCTAssertTrue(
            ChatTranscriptRowBorderPolicy
                .usesWireframeHudChrome(
                    card: .box, cardShadowElevationPt: 0))
        XCTAssertFalse(
            ChatTranscriptRowBorderPolicy
                .usesWireframeHudChrome(
                    card: .box, cardShadowElevationPt: 2))
        XCTAssertFalse(
            ChatTranscriptRowBorderPolicy
                .usesWireframeHudChrome(
                    card: .crt, cardShadowElevationPt: 0))
        XCTAssertFalse(
            ChatTranscriptRowBorderPolicy
                .usesWireframeHudChrome(
                    card: .box,
                    cardShadowElevationPt: .nan))
    }

    func testInteractiveBorderStroke1069() {
        typealias P = InteractiveBorderStrokePolicy
        // Exact-token arm: enforceContrast false preserves
        // the pinned colour, whatever else is supplied.
        XCTAssertTrue(
            P.plan(enforceContrast: false).preserveExactColor)
        XCTAssertTrue(
            P.plan(
                enforceContrast: false, hasContainer: true
            ).preserveExactColor)
        // Transparent / unspecified short-circuit even
        // under enforcement.
        XCTAssertTrue(
            P.plan(colorKind: .transparent).preserveExactColor)
        XCTAssertTrue(
            P.plan(colorKind: .unspecified).preserveExactColor)
        // Default specified border: clamped at AA chrome
        // against card-contrast then panel, opaque kept.
        let plain = P.plan()
        XCTAssertFalse(plain.preserveExactColor)
        XCTAssertEqual(plain.minRatio, 3.0)
        XCTAssertFalse(plain.clampOpaque)
        XCTAssertEqual(
            plain.backgrounds,
            [.cardContrastSurface, .panelSurface])
        // Container or extras: extras first, clampOpaque
        // defaults on; explicit value wins both ways.
        let withContainer = P.plan(hasContainer: true)
        XCTAssertTrue(withContainer.clampOpaque)
        XCTAssertEqual(
            withContainer.backgrounds,
            [.resolvedExtras, .cardContrastSurface,
             .panelSurface])
        XCTAssertTrue(
            P.plan(hasExtraBackgrounds: true).clampOpaque)
        XCTAssertFalse(
            P.plan(hasContainer: true, clampOpaque: false)
                .clampOpaque)
        XCTAssertTrue(P.plan(clampOpaque: true).clampOpaque)
        // Chat-row route mapping (ae1678ac).
        XCTAssertFalse(
            ChatTranscriptRowBorderPolicy.enforceContrast(
                for: .exactToken))
        XCTAssertTrue(
            ChatTranscriptRowBorderPolicy.enforceContrast(
                for: .contrastClamped))
        // Extras-only retry gate.
        XCTAssertTrue(
            P.shouldRetryExtrasOnly(
                hasResolvedExtras: true, clampOpaque: true,
                colorAlpha: 1, anyExtraBelowMinRatio: true))
        XCTAssertTrue(
            P.shouldRetryExtrasOnly(
                hasResolvedExtras: true, clampOpaque: false,
                colorAlpha: 0.5, anyExtraBelowMinRatio: true))
        XCTAssertFalse(
            P.shouldRetryExtrasOnly(
                hasResolvedExtras: true, clampOpaque: false,
                colorAlpha: 1, anyExtraBelowMinRatio: true))
        XCTAssertFalse(
            P.shouldRetryExtrasOnly(
                hasResolvedExtras: true, clampOpaque: true,
                colorAlpha: 0, anyExtraBelowMinRatio: true))
        XCTAssertFalse(
            P.shouldRetryExtrasOnly(
                hasResolvedExtras: false, clampOpaque: true,
                colorAlpha: 0.5, anyExtraBelowMinRatio: true))
        XCTAssertFalse(
            P.shouldRetryExtrasOnly(
                hasResolvedExtras: true, clampOpaque: true,
                colorAlpha: 0.5, anyExtraBelowMinRatio: false))
        XCTAssertFalse(
            P.shouldRetryExtrasOnly(
                hasResolvedExtras: true, clampOpaque: false,
                colorAlpha: .nan, anyExtraBelowMinRatio: true))
    }

    func testPersonaStudioLayout1963() {
        typealias P = PersonaStudioLayoutPolicy
        typealias Spec = AdaptiveSheetArchetypePolicy.Spec
        XCTAssertEqual(P.columnCount(twoColumn: true), 2)
        XCTAssertEqual(P.columnCount(twoColumn: false), 1)
        // Editor caps at 75% of sheet max width only
        // in two-column presentations.
        XCTAssertEqual(
            P.editorMaxWidthPt(spec: Spec(
                presentation: .centeredModal,
                maxWidthPt: 860, twoColumn: true)),
            645)
        XCTAssertEqual(
            P.editorMaxWidthPt(spec: Spec(
                presentation: .trailingSideSheet,
                maxWidthPt: 680, twoColumn: true)),
            510)
        XCTAssertNil(P.editorMaxWidthPt(spec: Spec(
            presentation: .centeredModal,
            maxWidthPt: 640, twoColumn: false)))
        XCTAssertNil(P.editorMaxWidthPt(spec: Spec(
            presentation: .bottomSheet,
            maxWidthPt: nil, twoColumn: false)))
        // Garbage max width invents no cap.
        XCTAssertNil(P.editorMaxWidthPt(spec: Spec(
            presentation: .centeredModal,
            maxWidthPt: .nan, twoColumn: true)))
        XCTAssertNil(P.editorMaxWidthPt(spec: Spec(
            presentation: .centeredModal,
            maxWidthPt: 0, twoColumn: true)))
        XCTAssertNil(P.editorMaxWidthPt(spec: Spec(
            presentation: .centeredModal,
            maxWidthPt: nil, twoColumn: true)))
        // Rows: pairing, odd tail spacer, single
        // column, empty.
        XCTAssertEqual(
            P.cardRows(itemCount: 5, twoColumn: true),
            [P.CardRow(indices: [0, 1],
                       hasTrailingSpacer: false),
             P.CardRow(indices: [2, 3],
                       hasTrailingSpacer: false),
             P.CardRow(indices: [4],
                       hasTrailingSpacer: true)])
        XCTAssertEqual(
            P.cardRows(itemCount: 4, twoColumn: true),
            [P.CardRow(indices: [0, 1],
                       hasTrailingSpacer: false),
             P.CardRow(indices: [2, 3],
                       hasTrailingSpacer: false)])
        XCTAssertEqual(
            P.cardRows(itemCount: 3, twoColumn: false),
            [P.CardRow(indices: [0],
                       hasTrailingSpacer: false),
             P.CardRow(indices: [1],
                       hasTrailingSpacer: false),
             P.CardRow(indices: [2],
                       hasTrailingSpacer: false)])
        XCTAssertEqual(
            P.cardRows(itemCount: 0, twoColumn: true), [])
        XCTAssertEqual(
            P.cardRows(itemCount: -2, twoColumn: true), [])
        // End to end through the resolved spec:
        // studio width is two-column, phone is not.
        let studio = AdaptiveSheetArchetypePolicy.resolve(
            archetype: .creativeStudio,
            windowWidthPt: 1024)
        XCTAssertEqual(
            P.columnCount(twoColumn: studio.twoColumn), 2)
        XCTAssertEqual(P.editorMaxWidthPt(spec: studio), 645)
        let phone = AdaptiveSheetArchetypePolicy.resolve(
            archetype: .creativeStudio,
            windowWidthPt: 390)
        XCTAssertEqual(
            P.columnCount(twoColumn: phone.twoColumn), 1)
        XCTAssertNil(P.editorMaxWidthPt(spec: phone))
    }

    func testLinkManagerLayout1964() {
        typealias P = LinkManagerLayoutPolicy
        typealias Spec = AdaptiveSheetArchetypePolicy.Spec
        XCTAssertEqual(P.columnCount(twoColumn: true), 2)
        XCTAssertEqual(P.columnCount(twoColumn: false), 1)
        XCTAssertEqual(P.columnCount(spec: Spec(
            presentation: .centeredModal,
            maxWidthPt: 860, twoColumn: true)), 2)
        XCTAssertEqual(P.columnCount(spec: Spec(
            presentation: .bottomSheet,
            maxWidthPt: nil, twoColumn: false)), 1)
        // Flat (Replace): pairing, odd tail spacer,
        // single column, empty.
        XCTAssertEqual(
            P.rows(itemCount: 5, twoColumn: true),
            [P.LinkRow(groupIndex: 0, indices: [0, 1],
                       hasTrailingSpacer: false),
             P.LinkRow(groupIndex: 0, indices: [2, 3],
                       hasTrailingSpacer: false),
             P.LinkRow(groupIndex: 0, indices: [4],
                       hasTrailingSpacer: true)])
        XCTAssertEqual(
            P.rows(itemCount: 4, twoColumn: true)
                .map(\.firstIndex), [0, 2])
        XCTAssertEqual(
            P.rows(itemCount: 3, twoColumn: false),
            [P.LinkRow(groupIndex: 0, indices: [0],
                       hasTrailingSpacer: false),
             P.LinkRow(groupIndex: 0, indices: [1],
                       hasTrailingSpacer: false),
             P.LinkRow(groupIndex: 0, indices: [2],
                       hasTrailingSpacer: false)])
        XCTAssertEqual(
            P.rows(itemCount: 0, twoColumn: true), [])
        XCTAssertEqual(
            P.rows(itemCount: -2, twoColumn: true), [])
        // Grouped (Find/Broken): chunking never
        // crosses a folder boundary; each group has
        // its own odd tail; empty groups vanish.
        XCTAssertEqual(
            P.groupedRows(
                groupCounts: [3, 0, 2, -1, 1],
                twoColumn: true),
            [P.LinkRow(groupIndex: 0, indices: [0, 1],
                       hasTrailingSpacer: false),
             P.LinkRow(groupIndex: 0, indices: [2],
                       hasTrailingSpacer: true),
             P.LinkRow(groupIndex: 2, indices: [0, 1],
                       hasTrailingSpacer: false),
             P.LinkRow(groupIndex: 4, indices: [0],
                       hasTrailingSpacer: true)])
        XCTAssertEqual(
            P.groupedRows(
                groupCounts: [2, 1], twoColumn: false)
                .map(\.groupIndex), [0, 0, 1])
        XCTAssertEqual(
            P.groupedRows(
                groupCounts: [], twoColumn: true), [])
        // End to end through the resolved spec:
        // studio width is two-column, phone is not.
        let studio = AdaptiveSheetArchetypePolicy.resolve(
            archetype: .creativeStudio,
            windowWidthPt: 1024)
        XCTAssertEqual(P.columnCount(spec: studio), 2)
        let phone = AdaptiveSheetArchetypePolicy.resolve(
            archetype: .creativeStudio,
            windowWidthPt: 390)
        XCTAssertEqual(P.columnCount(spec: phone), 1)
    }

    func testRoutinesStudioLayout1965() {
        typealias P = RoutinesStudioLayoutPolicy
        typealias Spec = AdaptiveSheetArchetypePolicy.Spec
        // Android routinesStudioFormWidthFraction.
        XCTAssertEqual(
            P.formWidthFraction(twoColumn: true), 0.75)
        XCTAssertEqual(
            P.formWidthFraction(twoColumn: false), 1.0)
        // Two-column cap is 75% of the sheet max.
        XCTAssertEqual(P.formMaxWidthPt(spec: Spec(
            presentation: .centeredModal,
            maxWidthPt: 860, twoColumn: true)), 645)
        XCTAssertEqual(P.formMaxWidthPt(spec: Spec(
            presentation: .trailingSideSheet,
            maxWidthPt: 680, twoColumn: true)), 510)
        // Single-column keeps the sheet width: no
        // cap, whatever the max width says.
        XCTAssertNil(P.formMaxWidthPt(spec: Spec(
            presentation: .centeredModal,
            maxWidthPt: 640, twoColumn: false)))
        XCTAssertNil(P.formMaxWidthPt(spec: Spec(
            presentation: .bottomSheet,
            maxWidthPt: nil, twoColumn: false)))
        // Garbage two-column max widths invent no
        // cap.
        for bad in [CGFloat(0), -10, .nan, .infinity] {
            XCTAssertNil(P.formMaxWidthPt(spec: Spec(
                presentation: .centeredModal,
                maxWidthPt: bad, twoColumn: true)))
        }
        XCTAssertNil(P.formMaxWidthPt(spec: Spec(
            presentation: .centeredModal,
            maxWidthPt: nil, twoColumn: true)))
        // End to end through the resolved spec:
        // studio width caps, phone does not.
        let studio = AdaptiveSheetArchetypePolicy.resolve(
            archetype: .creativeStudio,
            windowWidthPt: 1024)
        XCTAssertEqual(P.formMaxWidthPt(spec: studio), 645)
        let phone = AdaptiveSheetArchetypePolicy.resolve(
            archetype: .creativeStudio,
            windowWidthPt: 390)
        XCTAssertNil(P.formMaxWidthPt(spec: phone))
    }

    func testSharedMediaCanvasLayout1966() {
        typealias P = SharedMediaCanvasLayoutPolicy
        // Android sharedMediaCanvasWidthFraction.
        XCTAssertEqual(
            P.canvasWidthFraction(twoColumn: true), 0.75)
        XCTAssertEqual(
            P.canvasWidthFraction(twoColumn: false), 1.0)
        // Centered in both presentations.
        XCTAssertTrue(
            P.isCenteredHorizontally(twoColumn: true))
        XCTAssertTrue(
            P.isCenteredHorizontally(twoColumn: false))
        // Two-column cap is 75% of content width;
        // single-column keeps the full width.
        XCTAssertEqual(P.canvasWidthPt(
            contentWidthPt: 860, twoColumn: true), 645)
        XCTAssertEqual(P.canvasWidthPt(
            contentWidthPt: 390, twoColumn: false), 390)
        // Garbage content widths invent no canvas.
        for bad in [CGFloat(0), -10, .nan, .infinity] {
            XCTAssertNil(P.canvasWidthPt(
                contentWidthPt: bad, twoColumn: true))
            XCTAssertNil(P.canvasSizePt(
                contentWidthPt: bad, twoColumn: false))
        }
        // 16:9 height follows the capped width.
        XCTAssertEqual(
            P.canvasHeightPt(canvasWidthPt: 640), 360)
        XCTAssertNil(P.canvasHeightPt(canvasWidthPt: 0))
        XCTAssertNil(
            P.canvasHeightPt(canvasWidthPt: .nan))
        let size = P.canvasSizePt(
            contentWidthPt: 800, twoColumn: true)
        XCTAssertEqual(size?.width, 600)
        XCTAssertEqual(size?.height, 337.5)
        // End to end through the resolved spec:
        // studio width caps, phone does not.
        let studio = AdaptiveSheetArchetypePolicy.resolve(
            archetype: .creativeStudio,
            windowWidthPt: 1024)
        XCTAssertEqual(P.canvasWidthPt(
            contentWidthPt: 800, spec: studio), 600)
        let phone = AdaptiveSheetArchetypePolicy.resolve(
            archetype: .creativeStudio,
            windowWidthPt: 390)
        XCTAssertEqual(P.canvasWidthPt(
            contentWidthPt: 390, spec: phone), 390)
    }

    func testAreaSearchBuildStudioLayout1967() {
        typealias P = AreaSearchBuildStudioLayoutPolicy
        // Android areaSearchBuildStudioWidthFraction.
        XCTAssertEqual(
            P.widthFraction(twoColumn: true), 0.75)
        XCTAssertEqual(
            P.widthFraction(twoColumn: false), 1.0)
        // Centered in both presentations.
        XCTAssertTrue(
            P.isCenteredHorizontally(twoColumn: true))
        XCTAssertTrue(
            P.isCenteredHorizontally(twoColumn: false))
        // Two-column cap is 75% of sheet width;
        // single-column keeps the full width.
        XCTAssertEqual(P.widthPt(
            sheetWidthPt: 860, twoColumn: true), 645)
        XCTAssertEqual(P.widthPt(
            sheetWidthPt: 390, twoColumn: false), 390)
        // Garbage sheet widths invent no studio size.
        for bad in [CGFloat(0), -10, .nan, .infinity] {
            XCTAssertNil(P.widthPt(
                sheetWidthPt: bad, twoColumn: true))
            XCTAssertNil(P.widthPt(
                sheetWidthPt: bad, twoColumn: false))
        }
        // End to end through the resolved spec:
        // studio width caps, phone does not.
        let studio = AdaptiveSheetArchetypePolicy.resolve(
            archetype: .creativeStudio,
            windowWidthPt: 1024)
        XCTAssertEqual(P.widthPt(
            sheetWidthPt: 800, spec: studio), 600)
        let phone = AdaptiveSheetArchetypePolicy.resolve(
            archetype: .creativeStudio,
            windowWidthPt: 390)
        XCTAssertEqual(P.widthPt(
            sheetWidthPt: 390, spec: phone), 390)
    }

    func testCompressedRailItemLayout1074() {
        typealias P = CompressedRailItemLayoutPolicy
        // Slot order never changes.
        XCTAssertEqual(P.slotOrder, [
            .leadingChrome, .icon, .label,
            .trailingChrome])
        for compressed in [true, false] {
            // Vertical column, full-width label,
            // two-line cap in both states.
            XCTAssertTrue(P.isVerticalColumn(
                isCompressed: compressed))
            XCTAssertEqual(P.labelWidthFraction(
                isCompressed: compressed), 1.0)
            XCTAssertEqual(P.labelMaxLines(
                isCompressed: compressed), 2)
        }
        // Android default icon sizes.
        XCTAssertEqual(
            P.iconSizePt(isCompressed: true), 18)
        XCTAssertEqual(
            P.iconSizePt(isCompressed: false), 20)
        // Spacing: compressed 0 by default,
        // uncompressed micro spacing, explicit
        // compressed spacing honoured.
        XCTAssertEqual(P.verticalSpacingPt(
            isCompressed: true, microSpacingPt: 4), 0)
        XCTAssertEqual(P.verticalSpacingPt(
            isCompressed: false, microSpacingPt: 4), 4)
        XCTAssertEqual(P.verticalSpacingPt(
            isCompressed: true, microSpacingPt: 4,
            compressedSpacingPt: 2), 2)
        // Garbage spacing resolves to centered 0.
        for bad in [CGFloat(0), -4, .nan, .infinity] {
            XCTAssertEqual(P.verticalSpacingPt(
                isCompressed: false,
                microSpacingPt: bad), 0)
            XCTAssertEqual(P.horizontalPaddingPt(
                isCompressed: false,
                microSpacingPt: bad), 0)
        }
        // Horizontal padding: 2 compressed,
        // micro spacing otherwise.
        XCTAssertEqual(P.horizontalPaddingPt(
            isCompressed: true, microSpacingPt: 4), 2)
        XCTAssertEqual(P.horizontalPaddingPt(
            isCompressed: false, microSpacingPt: 4), 4)
    }

    func testTabInteractiveBorder1969() {
        typealias P = TabInteractiveBorderPolicy
        // Only the filled style strokes, and only
        // with neither bevel family active; tab
        // and segmented item share the gate.
        for surface in [P.Surface.tab, .segmentedItem] {
            XCTAssertTrue(P.shouldDraw(
                surface: surface, segStyle: .fill,
                isRetroBevel: false,
                isSkeuomorphBevel: false))
            for style in [SegStyle.text, .pivot] {
                XCTAssertFalse(P.shouldDraw(
                    surface: surface, segStyle: style,
                    isRetroBevel: false,
                    isSkeuomorphBevel: false))
            }
            XCTAssertFalse(P.shouldDraw(
                surface: surface, segStyle: .fill,
                isRetroBevel: true,
                isSkeuomorphBevel: false))
            XCTAssertFalse(P.shouldDraw(
                surface: surface, segStyle: .fill,
                isRetroBevel: false,
                isSkeuomorphBevel: true))
            XCTAssertFalse(P.shouldDraw(
                surface: surface, segStyle: .fill,
                isRetroBevel: true,
                isSkeuomorphBevel: true))
        }
        // Chips never stroke, whatever the style
        // or bevel state.
        for style in SegStyle.allCases {
            for retro in [true, false] {
                for skeuo in [true, false] {
                    XCTAssertFalse(P.shouldDraw(
                        surface: .chip, segStyle: style,
                        isRetroBevel: retro,
                        isSkeuomorphBevel: skeuo))
                }
            }
        }
    }

    func testCompressedRailHost1075() {
        typealias P = CompressedRailItemLayoutPolicy
        // 6 tabs x 64 + top 8 + 5 gaps x 4 = 412:
        // fits at 412 (Android pass 0, total <=
        // available), compressed below it.
        XCTAssertFalse(P.isCompressed(
            availableHeight: 412, itemCount: 6,
            itemMinHeight: 64, topSpacing: 8,
            itemSpacing: 4))
        XCTAssertTrue(P.isCompressed(
            availableHeight: 411, itemCount: 6,
            itemMinHeight: 64, topSpacing: 8,
            itemSpacing: 4))
        XCTAssertFalse(P.isCompressed(
            availableHeight: 800, itemCount: 6,
            itemMinHeight: 64, topSpacing: 8,
            itemSpacing: 4))
        // Default host budget: 6 x 56 + 8 + 20.
        XCTAssertFalse(P.isCompressed(
            availableHeight: 364, itemCount: 6,
            itemMinHeight: 56, topSpacing: 8,
            itemSpacing: 4))
        XCTAssertTrue(P.isCompressed(
            availableHeight: 363, itemCount: 6,
            itemMinHeight: 56, topSpacing: 8,
            itemSpacing: 4))
        // Garbage resolves uncompressed (Android
        // unspecified / non-finite pass-0 arm).
        for bad in [CGFloat(0), -100, .nan, .infinity] {
            XCTAssertFalse(P.isCompressed(
                availableHeight: bad, itemCount: 6,
                itemMinHeight: 64, topSpacing: 8,
                itemSpacing: 4))
        }
        XCTAssertFalse(P.isCompressed(
            availableHeight: 100, itemCount: 0,
            itemMinHeight: 64, topSpacing: 8,
            itemSpacing: 4))
        XCTAssertFalse(P.isCompressed(
            availableHeight: 100, itemCount: 6,
            itemMinHeight: 0, topSpacing: 8,
            itemSpacing: 4))
        // Negative top/gap sanitise to zero:
        // total is then exactly 6 x 64 = 384.
        XCTAssertFalse(P.isCompressed(
            availableHeight: 384, itemCount: 6,
            itemMinHeight: 64, topSpacing: -8,
            itemSpacing: -4))
        XCTAssertTrue(P.isCompressed(
            availableHeight: 383, itemCount: 6,
            itemMinHeight: 64, topSpacing: -8,
            itemSpacing: -4))
    }

    func testTabInteractiveBorderHost1970() {
        typealias P = TabInteractiveBorderPolicy
        // Every shipped pack: chips never stroke,
        // and tab / segmented item never drift.
        for layout in LayoutPacks.all {
            XCTAssertFalse(P.shouldDraw(
                surface: .chip, layout: layout),
                layout.key)
            XCTAssertEqual(
                P.shouldDraw(
                    surface: .tab, layout: layout),
                P.shouldDraw(
                    surface: .segmentedItem,
                    layout: layout),
                layout.key)
        }
        // Filled style, no bevel: strokes.
        for key in ["terminal", "pipboy", "lcars",
                    "liquid_glass", "m3_expressive",
                    "frutiger_aero", "polished",
                    "orbital", "compact", "stargate",
                    "psp_xmb", "mac_aqua"] {
            XCTAssertTrue(P.shouldDraw(
                surface: .tab,
                layout: LayoutPacks.byKey(key)), key)
        }
        // Borderless editorial styles (pivot /
        // text) and retro-bevel chrome: fill-only.
        for key in ["metro", "rule_rail", "press",
                    "win95", "winamp"] {
            XCTAssertFalse(P.shouldDraw(
                surface: .tab,
                layout: LayoutPacks.byKey(key)), key)
            XCTAssertFalse(P.shouldDraw(
                surface: .segmentedItem,
                layout: LayoutPacks.byKey(key)), key)
        }
    }

    func testTabInteractiveBorderHost1077() {
        typealias P = TabInteractiveBorderPolicy
        // Press (touch) or hover (iPad pointer)
        // strokes only where the gate allows it;
        // idle never strokes.
        for key in ["m3_expressive", "polished",
                    "terminal", "mac_aqua"] {
            let layout = LayoutPacks.byKey(key)
            XCTAssertTrue(P.hostShouldStroke(
                surface: .tab, layout: layout,
                isPressed: true, isHovered: false), key)
            XCTAssertTrue(P.hostShouldStroke(
                surface: .tab, layout: layout,
                isPressed: false, isHovered: true), key)
            XCTAssertFalse(P.hostShouldStroke(
                surface: .tab, layout: layout,
                isPressed: false, isHovered: false), key)
            XCTAssertFalse(P.hostShouldStroke(
                surface: .chip, layout: layout,
                isPressed: true, isHovered: true), key)
        }
        // Fill-only packs stay borderless even
        // pressed and hovered together.
        for key in ["metro", "rule_rail", "press",
                    "win95", "winamp"] {
            let layout = LayoutPacks.byKey(key)
            XCTAssertFalse(P.hostShouldStroke(
                surface: .tab, layout: layout,
                isPressed: true, isHovered: true), key)
            XCTAssertFalse(P.hostShouldStroke(
                surface: .segmentedItem,
                layout: layout,
                isPressed: true, isHovered: false), key)
        }
    }
}

final class SegmentedBarWidthPolicyTests: XCTestCase {
    private func widths(
        _ intrinsic: [Int], _ available: Int, _ spacing: Int
    ) -> [Int] {
        SegmentedBarWidthPolicy.widths(
            intrinsicWidths: intrinsic,
            availableWidth: available, spacing: spacing)
    }

    func testEqualFitFillsTray() {
        XCTAssertEqual(widths([64, 64, 64], 310, 5),
                       [100, 100, 100])
        XCTAssertEqual(widths([64, 70, 80], 310, 4),
                       [101, 101, 100])
    }

    func testUnevenFitDistributesLeftover() {
        XCTAssertEqual(widths([64, 64, 180], 358, 4),
                       [78, 78, 194])
    }

    func testExactFitAndOverflowKeepIntrinsic() {
        XCTAssertEqual(widths([100, 120, 80], 308, 4),
                       [100, 120, 80])
        XCTAssertEqual(widths([140, 140, 140], 300, 4),
                       [140, 140, 140])
    }

    func testEdges() {
        XCTAssertEqual(widths([], 300, 4), [])
        XCTAssertEqual(widths([80, 90], 0, 4), [80, 90])
        XCTAssertEqual(widths([80, 90], -5, 4), [80, 90])
        XCTAssertEqual(widths([10], 100, 4), [100])
        XCTAssertEqual(widths([50, 50], 104, -4), [52, 52])
    }

    // Android 8da3b522: scrollable bars keep intrinsic,
    // density-scaled widths; leftover never distributed.
    func testScrollLayoutKeepsIntrinsicWidths() {
        XCTAssertEqual(
            SegmentedBarWidthPolicy.scrollLayoutWidths(
                intrinsicWidths: [64, 70, 80]),
            [64, 70, 80])
        // Density monotonicity: compact tabs in a wide
        // tray stay narrower than standard tabs, where
        // the old fill distribution inverted them.
        let compact = SegmentedBarWidthPolicy
            .scrollLayoutWidths(
                intrinsicWidths: [64, 64, 64])
        let standard = SegmentedBarWidthPolicy
            .scrollLayoutWidths(
                intrinsicWidths: [80, 80, 80])
        XCTAssertEqual(compact, [64, 64, 64])
        XCTAssertTrue(
            zip(compact, standard).allSatisfy { $0 < $1 })
    }

    func testScrollLayoutFloorsAtMinSegmentWidth() {
        XCTAssertEqual(
            SegmentedBarWidthPolicy.minSegmentWidth, 64)
        XCTAssertEqual(
            SegmentedBarWidthPolicy.scrollLayoutWidths(
                intrinsicWidths: [10, 64, -5, 120]),
            [64, 64, 64, 120])
        XCTAssertEqual(
            SegmentedBarWidthPolicy.scrollLayoutWidths(
                intrinsicWidths: []),
            [])
    }

    // Android 2f76d674: only explicitly scrollable
    // bars keep intrinsic widths; narrow-panel bars
    // fill the tray when their segments fit.
    func testFitOrScrollExplicitKeepsIntrinsic() {
        XCTAssertEqual(
            SegmentedBarWidthPolicy.fitOrScrollWidths(
                intrinsicWidths: [64, 64, 64],
                availableInnerWidth: 310, spacing: 5,
                explicitlyScrollable: true),
            [64, 64, 64])
    }

    func testFitOrScrollNarrowPanelFillsTray() {
        XCTAssertEqual(
            SegmentedBarWidthPolicy.fitOrScrollWidths(
                intrinsicWidths: [64, 64, 64],
                availableInnerWidth: 310, spacing: 5,
                explicitlyScrollable: false),
            [100, 100, 100])
        XCTAssertEqual(
            SegmentedBarWidthPolicy.fitOrScrollWidths(
                intrinsicWidths: [64, 64, 180],
                availableInnerWidth: 358, spacing: 4,
                explicitlyScrollable: false),
            [78, 78, 194])
    }

    func testFitOrScrollOverflowAndUnmeasured() {
        // Overflow keeps floored intrinsic widths so
        // scrolling preserves full labels; the 64 pt
        // floor applies before any fill verdict.
        XCTAssertEqual(
            SegmentedBarWidthPolicy.fitOrScrollWidths(
                intrinsicWidths: [140, 140, 140],
                availableInnerWidth: 300, spacing: 4,
                explicitlyScrollable: false),
            [140, 140, 140])
        XCTAssertEqual(
            SegmentedBarWidthPolicy.fitOrScrollWidths(
                intrinsicWidths: [10, 10],
                availableInnerWidth: 104, spacing: 4,
                explicitlyScrollable: false),
            [64, 64])
        XCTAssertEqual(
            SegmentedBarWidthPolicy.fitOrScrollWidths(
                intrinsicWidths: [10, 70, 80],
                availableInnerWidth: nil, spacing: 4,
                explicitlyScrollable: false),
            [64, 70, 80])
        XCTAssertEqual(
            SegmentedBarWidthPolicy.fitOrScrollWidths(
                intrinsicWidths: [10, 70, 80],
                availableInnerWidth: 0, spacing: 4,
                explicitlyScrollable: false),
            [64, 70, 80])
        XCTAssertEqual(
            SegmentedBarWidthPolicy.fitOrScrollWidths(
                intrinsicWidths: [],
                availableInnerWidth: 310, spacing: 5,
                explicitlyScrollable: false),
            [])
    }

    func testFitOrScrollExcludesPivotAndNonScroll() {
        XCTAssertTrue(SegmentedBarWidthPolicy
            .usesFitOrScrollLayout(
                isScrollMode: true, styleIsPivot: false))
        XCTAssertFalse(SegmentedBarWidthPolicy
            .usesFitOrScrollLayout(
                isScrollMode: true, styleIsPivot: true))
        XCTAssertFalse(SegmentedBarWidthPolicy
            .usesFitOrScrollLayout(
                isScrollMode: false, styleIsPivot: false))
    }
}

final class AdaptiveSheetBodyHeightPolicyTests:
    XCTestCase {
    private typealias Policy =
        AdaptiveSheetBodyHeightPolicy

    func testTrailingSideSheetFillsMaxHeight() {
        let policy = Policy.resolve(
            presentation: .trailingSideSheet,
            unifiedScroll: false,
            windowHeightPt: 1280, maxHeightPt: 620)
        XCTAssertEqual(policy.mode, .fillMaxHeight)
        XCTAssertNil(policy.effectiveMaxHeightPt)
        XCTAssertEqual(
            Policy.listSizingMode(
                presentation: .trailingSideSheet,
                unifiedScroll: false),
            .fillWeight)
    }

    func testCenteredModalOmitsViewportClamp() {
        let policy = Policy.resolve(
            presentation: .centeredModal,
            unifiedScroll: false,
            windowHeightPt: 800, maxHeightPt: 600)
        XCTAssertEqual(policy.mode, .unboundedModal)
        XCTAssertNil(policy.effectiveMaxHeightPt)
        XCTAssertEqual(
            Policy.listSizingMode(
                presentation: .centeredModal,
                unifiedScroll: false),
            .wrapWeight)
    }

    // Android vectors: 640*0.85=544, tall capped at
    // maxHeight, short floored at 240, unknown
    // window height falls back to maxHeight.
    func testBottomSheetClampVectors() {
        let cases: [(CGFloat, CGFloat, CGFloat)] = [
            (640, 620, 544), (1000, 620, 620),
            (250, 620, 240), (0, 760, 760),
        ]
        for (window, maxHeight, expected) in cases {
            let policy = Policy.resolve(
                presentation: .bottomSheet,
                unifiedScroll: false,
                windowHeightPt: window,
                maxHeightPt: maxHeight,
                maxViewportHeightFraction: 0.85)
            XCTAssertEqual(
                policy.mode, .boundedBottomSheet)
            XCTAssertEqual(
                policy.effectiveMaxHeightPt ?? -1,
                expected, accuracy: 0.0001)
        }
        XCTAssertEqual(
            Policy.listSizingMode(
                presentation: .bottomSheet,
                unifiedScroll: false),
            .boundedHeightCap)
    }

    func testUnifiedScrollAlwaysBounded() {
        let presentations: [
            AdaptiveSheetArchetypePolicy.Presentation
        ] = [.bottomSheet, .trailingSideSheet,
             .centeredModal]
        for presentation in presentations {
            let policy = Policy.resolve(
                presentation: presentation,
                unifiedScroll: true,
                windowHeightPt: 360,
                maxHeightPt: 620,
                maxViewportHeightFraction: 0.85)
            XCTAssertEqual(
                policy.mode, .boundedBottomSheet)
            XCTAssertEqual(
                policy.effectiveMaxHeightPt ?? -1,
                306, accuracy: 0.0001)
            XCTAssertEqual(
                Policy.listSizingMode(
                    presentation: presentation,
                    unifiedScroll: true),
                .boundedHeightCap)
        }
    }

    func testListCapAndWeightArms() {
        let bottom = Policy.resolveList(
            presentation: .bottomSheet,
            unifiedScroll: false,
            useWeightOnBottomSheet: true)
        XCTAssertEqual(bottom.mode, .boundedHeightCap)
        XCTAssertEqual(bottom.maxHeightPt, 360)
        XCTAssertTrue(bottom.useWrapWeightWithCap)
        let unified = Policy.resolveList(
            presentation: .bottomSheet,
            unifiedScroll: true,
            useWeightOnBottomSheet: true)
        XCTAssertFalse(unified.useWrapWeightWithCap)
        let trailing = Policy.resolveList(
            presentation: .trailingSideSheet,
            unifiedScroll: false)
        XCTAssertEqual(trailing.mode, .fillWeight)
        XCTAssertNil(trailing.maxHeightPt)
    }

    func testGarbageInputsUseDefaults() {
        let policy = Policy.resolve(
            presentation: .bottomSheet,
            unifiedScroll: false,
            windowHeightPt: .nan,
            maxHeightPt: .infinity,
            maxViewportHeightFraction: .nan)
        XCTAssertEqual(
            policy.effectiveMaxHeightPt ?? -1,
            620, accuracy: 0.0001)
    }
}

final class FitRailFontScaleTests: XCTestCase {
    func testSafeFontScaleFloorsAtOne() {
        XCTAssertEqual(
            CompressedRailItemLayoutPolicy
                .safeFontScale(0.8), 1)
        XCTAssertEqual(
            CompressedRailItemLayoutPolicy
                .safeFontScale(.nan), 1)
        XCTAssertEqual(
            CompressedRailItemLayoutPolicy
                .safeFontScale(.infinity), 1)
        XCTAssertEqual(
            CompressedRailItemLayoutPolicy
                .safeFontScale(1.3), 1.3)
    }

    func testFontScaledHeightCeils() {
        XCTAssertEqual(
            CompressedRailItemLayoutPolicy
                .fontScaledHeightPt(
                    baseHeightPt: 48,
                    fontScale: 1), 48)
        XCTAssertEqual(
            CompressedRailItemLayoutPolicy
                .fontScaledHeightPt(
                    baseHeightPt: 48,
                    fontScale: 1.3), 63)
        XCTAssertEqual(
            CompressedRailItemLayoutPolicy
                .fontScaledHeightPt(
                    baseHeightPt: 0,
                    fontScale: 1.5), 0)
        XCTAssertEqual(
            CompressedRailItemLayoutPolicy
                .fontScaledHeightPt(
                    baseHeightPt: .nan,
                    fontScale: 1.5), 0)
    }

    func testScaledFloorGrowsByTextHeight() {
        XCTAssertEqual(
            CompressedRailItemLayoutPolicy
                .scaledFloorPt(
                    minHeightPt: 30,
                    fontScale: 1), 30)
        XCTAssertEqual(
            CompressedRailItemLayoutPolicy
                .scaledFloorPt(
                    minHeightPt: 30,
                    fontScale: 1.3), 35)
        XCTAssertEqual(
            CompressedRailItemLayoutPolicy
                .scaledFloorPt(
                    minHeightPt: 0,
                    fontScale: 1.5), 0)
    }

    func testClassicLabelAndOverflowThreshold() {
        XCTAssertEqual(
            CompressedRailItemLayoutPolicy
                .classicLabelMaxLines(
                    isCompressed: true), 1)
        XCTAssertEqual(
            CompressedRailItemLayoutPolicy
                .classicLabelMaxLines(
                    isCompressed: false), 2)
        XCTAssertEqual(
            CompressedRailItemLayoutPolicy
                .overflowThresholdPt(
                    requiresScroll: true), 2)
        XCTAssertEqual(
            CompressedRailItemLayoutPolicy
                .overflowThresholdPt(
                    requiresScroll: false), 12)
    }

    func testTopSpacerOnlyUncompressed() {
        XCTAssertEqual(
            CompressedRailItemLayoutPolicy
                .appliedTopSpacerPt(
                    topSpacerPt: 24,
                    compressionPass: 0), 24)
        XCTAssertEqual(
            CompressedRailItemLayoutPolicy
                .appliedTopSpacerPt(
                    topSpacerPt: 24,
                    compressionPass: 1), 0)
        XCTAssertEqual(
            CompressedRailItemLayoutPolicy
                .appliedTopSpacerPt(
                    topSpacerPt: .nan,
                    compressionPass: 0), 0)
    }

    func testFontScaleCompressesFittingRail() {
        XCTAssertFalse(
            CompressedRailItemLayoutPolicy
                .isCompressed(
                    availableHeight: 200,
                    itemCount: 4,
                    itemMinHeight: 48,
                    topSpacing: 0,
                    itemSpacing: 0,
                    fontScale: 1))
        XCTAssertTrue(
            CompressedRailItemLayoutPolicy
                .isCompressed(
                    availableHeight: 200,
                    itemCount: 4,
                    itemMinHeight: 48,
                    topSpacing: 0,
                    itemSpacing: 0,
                    fontScale: 1.3))
        XCTAssertFalse(
            CompressedRailItemLayoutPolicy
                .isCompressed(
                    availableHeight: .nan,
                    itemCount: 4,
                    itemMinHeight: 48,
                    topSpacing: 0,
                    itemSpacing: 0,
                    fontScale: 1.5))
    }
}

final class FitRailSolverTests: XCTestCase {
    private typealias Policy =
        CompressedRailItemLayoutPolicy

    func testFitsUncompressed() {
        let m = Policy.fitRailMetrics(
            availableHeightPt: 500, itemCount: 4)
        XCTAssertEqual(m.compressionPass, 0)
        XCTAssertEqual(m.itemHeightPt, 52)
        XCTAssertEqual(m.totalHeightPt, 220)
        XCTAssertFalse(m.requiresScroll)
    }

    func testPass1Proportional() {
        let m = Policy.fitRailMetrics(
            availableHeightPt: 210, itemCount: 4)
        XCTAssertEqual(m.compressionPass, 1)
        XCTAssertEqual(m.itemHeightPt, 49)
        XCTAssertEqual(m.totalHeightPt, 208)
    }

    func testPass2GapFloor() {
        let m = Policy.fitRailMetrics(
            availableHeightPt: 200, itemCount: 4)
        XCTAssertEqual(m.compressionPass, 2)
        XCTAssertEqual(m.itemHeightPt, 48)
        XCTAssertEqual(m.itemSpacingPt, 2)
        XCTAssertEqual(m.totalHeightPt, 198)
    }

    func testPass3Header() {
        let m = Policy.fitRailMetrics(
            availableHeightPt: 255, itemCount: 4,
            baseHeaderHeightPt: 60)
        XCTAssertEqual(m.compressionPass, 3)
        XCTAssertEqual(m.headerHeightPt, 55)
        XCTAssertEqual(m.totalHeightPt, 255)
    }

    func testPass4SecondaryFits() {
        let m = Policy.fitRailMetrics(
            availableHeightPt: 330, itemCount: 10,
            secondaryItemMinHeightPt: 30)
        XCTAssertEqual(m.compressionPass, 4)
        XCTAssertEqual(m.itemHeightPt, 31)
        XCTAssertEqual(m.totalHeightPt, 328)
        XCTAssertFalse(m.requiresScroll)
    }

    func testPass4RequiresScroll() {
        let m = Policy.fitRailMetrics(
            availableHeightPt: 300, itemCount: 10,
            secondaryItemMinHeightPt: 30)
        XCTAssertEqual(m.compressionPass, 4)
        XCTAssertEqual(m.itemHeightPt, 30)
        XCTAssertEqual(m.totalHeightPt, 318)
        XCTAssertTrue(m.requiresScroll)
    }

    func testPinnedHoldThroughPass4() {
        let m = Policy.fitRailMetrics(
            availableHeightPt: 180, itemCount: 4,
            secondaryItemMinHeightPt: 30,
            pinnedPrimaryItemCount: 1)
        XCTAssertEqual(m.compressionPass, 4)
        XCTAssertEqual(m.itemHeightPt, 42)
        XCTAssertEqual(m.totalHeightPt, 180)
        XCTAssertFalse(m.requiresScroll)
    }

    func testFontScaleRaisesFloors() {
        let m = Policy.fitRailMetrics(
            availableHeightPt: 220, itemCount: 4,
            fontScale: 1.3)
        XCTAssertEqual(m.compressionPass, 2)
        XCTAssertEqual(m.itemHeightPt, 53)
        XCTAssertEqual(m.itemSpacingPt, 2)
        XCTAssertEqual(m.totalHeightPt, 218)
    }

    func testSubItemsPass4() {
        let m = Policy.fitRailMetrics(
            availableHeightPt: 180, itemCount: 2,
            subItemCount: 2,
            secondaryItemMinHeightPt: 30,
            secondarySubItemMinHeightPt: 30)
        XCTAssertEqual(m.compressionPass, 4)
        XCTAssertEqual(m.itemHeightPt, 45)
        XCTAssertEqual(m.subItemHeightPt, 41)
        XCTAssertEqual(m.totalHeightPt, 178)
    }

    func testGarbageAvailableIsPass0() {
        let m = Policy.fitRailMetrics(
            availableHeightPt: .nan, itemCount: 4)
        XCTAssertEqual(m.compressionPass, 0)
        XCTAssertEqual(m.itemHeightPt, 52)
        let empty = Policy.fitRailMetrics(
            availableHeightPt: 100, itemCount: -3)
        XCTAssertEqual(empty.totalHeightPt, 0)
        XCTAssertEqual(empty.compressionPass, 0)
    }
}

final class PipBoyTelemetryDockTests: XCTestCase {
    private typealias Policy =
        CompressedRailItemLayoutPolicy

    func testBudgetUnmerged() {
        let undocked = Policy.pipBoyRailChromeBudget(
            baseGapPt: 4, mergeHeaderIntoRail: false,
            dockTelemetryInRail: false,
            dividerThicknessPt: 1)
        XCTAssertEqual(undocked.baseHeaderHeightPt, 28)
        XCTAssertEqual(undocked.minHeaderHeightPt, 28)
        XCTAssertEqual(undocked.extraFixedHeightPt, 5)
        let docked = Policy.pipBoyRailChromeBudget(
            baseGapPt: 4, mergeHeaderIntoRail: false,
            dockTelemetryInRail: true,
            dividerThicknessPt: 1)
        XCTAssertEqual(docked.extraFixedHeightPt, 182)
    }

    func testBudgetMerged() {
        let undocked = Policy.pipBoyRailChromeBudget(
            baseGapPt: 4, mergeHeaderIntoRail: true,
            dockTelemetryInRail: false,
            dividerThicknessPt: 1)
        XCTAssertEqual(undocked.baseHeaderHeightPt, 76)
        XCTAssertEqual(undocked.minHeaderHeightPt, 76)
        XCTAssertEqual(undocked.extraFixedHeightPt, 14)
        let docked = Policy.pipBoyRailChromeBudget(
            baseGapPt: 4, mergeHeaderIntoRail: true,
            dockTelemetryInRail: true,
            dividerThicknessPt: 1)
        XCTAssertEqual(docked.extraFixedHeightPt, 191)
    }

    func testBudgetFontScaleAndGarbage() {
        let scaled = Policy.pipBoyRailChromeBudget(
            baseGapPt: 4, mergeHeaderIntoRail: false,
            dockTelemetryInRail: true,
            dividerThicknessPt: 1, fontScale: 1.5)
        XCTAssertEqual(scaled.baseHeaderHeightPt, 42)
        XCTAssertEqual(scaled.extraFixedHeightPt, 266)
        let merged = Policy.pipBoyRailChromeBudget(
            baseGapPt: 4, mergeHeaderIntoRail: true,
            dockTelemetryInRail: false,
            dividerThicknessPt: 1, fontScale: 1.5)
        XCTAssertEqual(merged.baseHeaderHeightPt, 90)
        let garbage = Policy.pipBoyRailChromeBudget(
            baseGapPt: .nan, mergeHeaderIntoRail: false,
            dockTelemetryInRail: false,
            dividerThicknessPt: -2, fontScale: .nan)
        XCTAssertEqual(garbage.baseHeaderHeightPt, 28)
        XCTAssertEqual(garbage.extraFixedHeightPt, 0)
    }

    func testShouldDockSolverArm() {
        // 10 items at 48 + header 28 + gaps 40 +
        // docked extra 182 = 730 uncompressed.
        XCTAssertTrue(
            Policy.shouldDockPipBoyTelemetryInRail(
                useStartRail: true,
                availableRailHeightPt: 1000,
                baseGapPt: 4,
                mergeHeaderIntoRail: false,
                dividerThicknessPt: 1,
                itemCount: 10))
        // Pass 2 gap shrink to 3 fits exactly 720.
        XCTAssertTrue(
            Policy.shouldDockPipBoyTelemetryInRail(
                useStartRail: true,
                availableRailHeightPt: 720,
                baseGapPt: 4,
                mergeHeaderIntoRail: false,
                dividerThicknessPt: 1,
                itemCount: 10))
        // 600 still requires scroll at the 48 pt
        // primary/secondary floors: stays bottom.
        XCTAssertFalse(
            Policy.shouldDockPipBoyTelemetryInRail(
                useStartRail: true,
                availableRailHeightPt: 600,
                baseGapPt: 4,
                mergeHeaderIntoRail: false,
                dividerThicknessPt: 1,
                itemCount: 10))
    }

    func testShouldDockFontScale() {
        XCTAssertTrue(
            Policy.shouldDockPipBoyTelemetryInRail(
                useStartRail: true,
                availableRailHeightPt: 900,
                baseGapPt: 4,
                mergeHeaderIntoRail: false,
                dividerThicknessPt: 1,
                fontScale: 1.5,
                itemCount: 10))
        XCTAssertFalse(
            Policy.shouldDockPipBoyTelemetryInRail(
                useStartRail: true,
                availableRailHeightPt: 850,
                baseGapPt: 4,
                mergeHeaderIntoRail: false,
                dividerThicknessPt: 1,
                fontScale: 1.5,
                itemCount: 10))
    }

    func testDockArms() {
        // No start rail never docks, even unmeasured.
        XCTAssertFalse(
            Policy.shouldDockPipBoyTelemetryInRail(
                useStartRail: false,
                availableRailHeightPt: .nan,
                baseGapPt: 4,
                mergeHeaderIntoRail: false,
                dividerThicknessPt: 1,
                itemCount: 10))
        // Unmeasured rail docks (Android unspecified).
        XCTAssertTrue(
            Policy.shouldDockPipBoyTelemetryInRail(
                useStartRail: true,
                availableRailHeightPt: .infinity,
                baseGapPt: 4,
                mergeHeaderIntoRail: false,
                dividerThicknessPt: 1,
                itemCount: 10))
        // Merged / single-line header forces the
        // dock even where the solver would scroll.
        XCTAssertTrue(
            Policy.pipBoyTelemetryDockedInRail(
                useStartRail: true,
                mergeHeaderIntoRail: true,
                collapseHeaderToSingleLine: false,
                availableRailHeightPt: 600,
                baseGapPt: 4,
                dividerThicknessPt: 1,
                itemCount: 10))
        XCTAssertTrue(
            Policy.pipBoyTelemetryDockedInRail(
                useStartRail: true,
                mergeHeaderIntoRail: false,
                collapseHeaderToSingleLine: true,
                availableRailHeightPt: 600,
                baseGapPt: 4,
                dividerThicknessPt: 1,
                itemCount: 10))
        XCTAssertFalse(
            Policy.pipBoyTelemetryDockedInRail(
                useStartRail: false,
                mergeHeaderIntoRail: true,
                collapseHeaderToSingleLine: true,
                availableRailHeightPt: 1000,
                baseGapPt: 4,
                dividerThicknessPt: 1,
                itemCount: 10))
    }

    // s1997: Android 8dfd313f two-pass border clamp.
    func testThemedSurfaceBorderClamp1997() {
        typealias P = ThemedSurfaceBorderClampPolicy
        // Translucent overlay, no explicit container:
        // borderColor pass 1 clampOpaque=false against
        // raw container, pass 2 opaque against the
        // composited backdrop (the 159->160 step).
        var plan = P.plan(
            callerBorder: .borderColor,
            hasExplicitContainer: false,
            containerIsTransparent: false,
            containerAlpha: 0.62)
        XCTAssertEqual(plan.outcome, .clampedCallerBorder)
        XCTAssertEqual(plan.policyPass, P.Pass(
            clampOpaque: false,
            backdrop: .rawResolvedContainer))
        XCTAssertEqual(plan.stylePass, P.Pass(
            clampOpaque: true,
            backdrop: .containerCompositedOverSurface))
        // Explicit container: both passes opaque, but
        // backdrops still differ when translucent.
        plan = P.plan(
            callerBorder: .borderColor,
            hasExplicitContainer: true,
            containerIsTransparent: false,
            containerAlpha: 0.62)
        XCTAssertEqual(plan.policyPass?.clampOpaque, true)
        XCTAssertEqual(
            plan.stylePass?.backdrop,
            .containerCompositedOverSurface)
        // Solid stroke: policy pass only when explicit.
        plan = P.plan(
            callerBorder: .solidStroke,
            hasExplicitContainer: false,
            containerIsTransparent: false,
            containerAlpha: 1)
        XCTAssertNil(plan.policyPass)
        XCTAssertEqual(plan.stylePass, P.Pass(
            clampOpaque: true, backdrop: .containerItself))
        plan = P.plan(
            callerBorder: .solidStroke,
            hasExplicitContainer: true,
            containerIsTransparent: true,
            containerAlpha: 0)
        XCTAssertEqual(plan.policyPass, P.Pass(
            clampOpaque: true,
            backdrop: .rawResolvedContainer))
        XCTAssertEqual(plan.stylePass?.backdrop, .surface)
        // Direct style call: no policy pass at all.
        plan = P.plan(
            callerBorder: .borderColor,
            hasExplicitContainer: true,
            containerIsTransparent: false,
            containerAlpha: 1,
            viaPolicy: false)
        XCTAssertNil(plan.policyPass)
        XCTAssertEqual(plan.stylePass?.clampOpaque, true)
        // Non-solid stroke never clamps, never defaults.
        plan = P.plan(
            callerBorder: .nonSolidStroke,
            hasExplicitContainer: true,
            containerIsTransparent: false,
            containerAlpha: 0.5)
        XCTAssertEqual(plan.outcome, .callerStrokeUnchanged)
        XCTAssertNil(plan.policyPass)
        XCTAssertNil(plan.stylePass)
        // Suppressed / absent caller border.
        XCTAssertEqual(P.plan(
            callerBorder: .solidStroke,
            hasExplicitContainer: true,
            containerIsTransparent: false,
            containerAlpha: 1,
            suppressCallerBorder: true).outcome,
            .defaultBorder)
        XCTAssertEqual(P.plan(
            callerBorder: .none,
            hasExplicitContainer: false,
            containerIsTransparent: false,
            containerAlpha: 1,
            useDefaultBorder: false).outcome, .noBorder)
        // Backdrop arms incl. NaN preserved.
        XCTAssertEqual(P.contrastBackdrop(
            containerIsTransparent: true,
            containerAlpha: 1), .surface)
        XCTAssertEqual(P.contrastBackdrop(
            containerIsTransparent: false,
            containerAlpha: .nan), .containerItself)
    }
}

final class PipBoyTelemetryPlacementTests: XCTestCase {
    private typealias Policy =
        CompressedRailItemLayoutPolicy

    private func placement(
        wide: Bool, keyboard: Bool, height: CGFloat
    ) -> Policy.PipBoyTelemetryPlacement {
        Policy.pipBoyTelemetryPlacement(
            isWide: wide, keyboardVisible: keyboard,
            availableRailHeightPt: height,
            baseGapPt: 4, dividerThicknessPt: 1,
            itemCount: 10)
    }

    func testPlacementRailBottomHidden1097() {
        // Wide + tall enough for the docked
        // budget (c1094 vector: 1000 docks).
        XCTAssertEqual(
            placement(wide: true, keyboard: false,
                      height: 1000), .rail)
        // Wide but too short (600 requires
        // scroll): cells stay in the bottom bar.
        XCTAssertEqual(
            placement(wide: true, keyboard: false,
                      height: 600), .bottomBar)
        // Narrow never docks, however tall.
        XCTAssertEqual(
            placement(wide: false, keyboard: false,
                      height: 1000), .bottomBar)
        // Keyboard hides telemetry in both forms.
        XCTAssertEqual(
            placement(wide: true, keyboard: true,
                      height: 1000), .hidden)
        XCTAssertEqual(
            placement(wide: false, keyboard: true,
                      height: 1000), .hidden)
        // Unmeasured rail height docks (Android
        // unspecified arm, c1094).
        XCTAssertEqual(
            placement(wide: true, keyboard: false,
                      height: .infinity), .rail)
    }
}

final class PanelHeaderCompactPolicyTests:
    XCTestCase {
    private func twoRow(
        _ width: CGFloat,
        actions: Bool = true,
        fontScale: CGFloat = 1
    ) -> Bool {
        PanelHeaderCompactPolicy
            .shouldUseCompactTwoRow(
                maxWidthPt: width,
                hasHeaderActions: actions,
                fontScale: fontScale)
    }

    func testCompactBreakpointIs380() {
        // 8da3b522 moved 340 -> 380: a 360pt
        // panel with actions now splits.
        XCTAssertTrue(twoRow(379))
        XCTAssertTrue(twoRow(360))
        XCTAssertFalse(twoRow(380))
        XCTAssertFalse(twoRow(412))
    }

    func testLargeFontArm() {
        XCTAssertTrue(twoRow(599, fontScale: 1.5))
        XCTAssertFalse(twoRow(600, fontScale: 1.5))
        XCTAssertFalse(twoRow(500, fontScale: 1.49))
        XCTAssertFalse(twoRow(700, fontScale: 2))
    }

    func testNoActionsNeverSplits() {
        XCTAssertFalse(twoRow(300, actions: false))
        XCTAssertFalse(
            twoRow(300, actions: false,
                   fontScale: 2))
    }

    func testGarbageWidthNeverSplits() {
        XCTAssertFalse(twoRow(.nan, fontScale: 2))
        XCTAssertFalse(
            twoRow(.infinity, fontScale: 2))
    }
}

final class CompactChromeScrollContractPolicyTests:
    XCTestCase {
    private typealias Policy =
        CompactChromeScrollContractPolicy

    func testDefaultThresholdIs72() {
        XCTAssertEqual(
            Policy.effectiveCompactMinBodyHeight(),
            72)
    }

    func testHeaderReserveAddsToThreshold() {
        XCTAssertEqual(
            Policy.effectiveCompactMinBodyHeight(
                compactBodyHeaderReserve:
                    Policy
                    .emojiPickerHeaderReservePt),
            196)
        XCTAssertEqual(
            Policy.effectiveCompactMinBodyHeight(
                compactBodyHeaderReserve:
                    Policy
                    .regionDebugHeaderReservePt),
            196)
    }

    func testRegionDebugReserveMatchesEmoji1105() {
        // e306e79c: 56 -> 124, same reserve as the
        // emoji picker, so crushed configs unpin
        // before the transcript drops under 72pt.
        XCTAssertEqual(
            Policy.regionDebugHeaderReservePt, 124)
        XCTAssertEqual(
            Policy.regionDebugHeaderReservePt,
            Policy.emojiPickerHeaderReservePt)
    }

    func testUnspecifiedAndGarbageDefaults() {
        XCTAssertEqual(
            Policy.effectiveCompactMinBodyHeight(
                compactMinBodyHeight: nil,
                compactBodyHeaderReserve: 56),
            128)
        XCTAssertEqual(
            Policy.effectiveCompactMinBodyHeight(
                compactMinBodyHeight: -5,
                compactBodyHeaderReserve: -1),
            0)
        XCTAssertEqual(
            Policy.effectiveCompactMinBodyHeight(
                compactMinBodyHeight: .nan,
                compactBodyHeaderReserve: .infinity),
            72)
    }

    func testAdaptiveModesFollowUnifiedScroll() {
        XCTAssertEqual(
            Policy.adaptiveListMode(
                unifiedScroll: false),
            .lazy)
        XCTAssertEqual(
            Policy.adaptiveListMode(
                unifiedScroll: true),
            .nonLazyColumn)
        XCTAssertEqual(
            Policy.adaptiveGridMode(
                unifiedScroll: false),
            .lazy)
        XCTAssertEqual(
            Policy.adaptiveGridMode(
                unifiedScroll: true),
            .chunkedRows)
    }

    func testUnifiedGridColumns() {
        XCTAssertEqual(
            Policy.unifiedGridColumns(
                widthPt: 320, minCellSizePt: 64,
                horizontalSpacingPt: 8),
            4)
        XCTAssertEqual(
            Policy.unifiedGridColumns(
                widthPt: 100, minCellSizePt: 64,
                horizontalSpacingPt: 8),
            1)
        XCTAssertEqual(
            Policy.unifiedGridColumns(
                widthPt: nil, minCellSizePt: 64,
                horizontalSpacingPt: 8),
            1)
        XCTAssertEqual(
            Policy.unifiedGridColumns(
                widthPt: .infinity,
                minCellSizePt: 64,
                horizontalSpacingPt: 8),
            1)
    }

    func testBadgedIconLeadingOffset() {
        // Android cdf361c4: badged vertical rail
        // icons shift 17pt leading-ward so the
        // top-end badge clears the centered
        // label; unbadged icons never shift.
        typealias Rail = CompressedRailItemLayoutPolicy
        XCTAssertEqual(
            Rail.badgedIconLeadingOffsetPt(
                badgeCount: 0), 0)
        XCTAssertEqual(
            Rail.badgedIconLeadingOffsetPt(
                badgeCount: 1), -17)
        XCTAssertEqual(
            Rail.badgedIconLeadingOffsetPt(
                badgeCount: 99), -17)
        XCTAssertEqual(
            Rail.badgedIconLeadingOffsetPt(
                badgeCount: -3), 0)
    }

    func testRailInitialSelectionNeverScrolls() {
        // Android cdf361c4: first composition
        // (no recorded previous selection) never
        // scrolls the initially selected tab
        // into view; only false -> true on a
        // scrollable rail does.
        typealias Rail = CompressedRailItemLayoutPolicy
        XCTAssertFalse(
            Rail.shouldScrollRailItemIntoView(
                previousSelected: nil,
                selected: true, isScrollable: true))
        XCTAssertTrue(
            Rail.shouldScrollRailItemIntoView(
                previousSelected: false,
                selected: true, isScrollable: true))
        XCTAssertFalse(
            Rail.shouldScrollRailItemIntoView(
                previousSelected: true,
                selected: true, isScrollable: true))
        XCTAssertFalse(
            Rail.shouldScrollRailItemIntoView(
                previousSelected: false,
                selected: false, isScrollable: true))
        XCTAssertFalse(
            Rail.shouldScrollRailItemIntoView(
                previousSelected: false,
                selected: true, isScrollable: false))
    }
}

// Session 2005: region-debug transcript heights
// (Android 127758d5 unified 72 floor, pinned 220).
final class RegionDebugTranscriptHeightTests:
    XCTestCase {
    typealias Policy = CompactChromeScrollContractPolicy

    func testUnifiedTranscriptFloorsAt72() {
        // Crushed viewports measured 63/67/46 on
        // Android; the floor wins over the clamp.
        for window in [46.0, 63.0, 67.0, 71.0] {
            XCTAssertEqual(
                Policy
                    .regionDebugTranscriptUnifiedHeightPt(
                        windowHeightPt: window),
                72, "window \(window)")
        }
    }

    func testUnifiedTranscriptClampsRequestToWindow() {
        XCTAssertEqual(
            Policy.regionDebugTranscriptUnifiedHeightPt(
                windowHeightPt: 100), 100)
        XCTAssertEqual(
            Policy.regionDebugTranscriptUnifiedHeightPt(
                windowHeightPt: 120), 120)
        XCTAssertEqual(
            Policy.regionDebugTranscriptUnifiedHeightPt(
                windowHeightPt: 480), 120)
    }

    func testUnifiedTranscriptUnknownWindowKeeps120() {
        XCTAssertEqual(
            Policy.regionDebugTranscriptUnifiedHeightPt(
                windowHeightPt: nil), 120)
        XCTAssertEqual(
            Policy.regionDebugTranscriptUnifiedHeightPt(
                windowHeightPt: .infinity), 120)
        XCTAssertEqual(
            Policy.regionDebugTranscriptUnifiedHeightPt(
                windowHeightPt: .nan), 120)
        XCTAssertEqual(
            Policy.regionDebugTranscriptUnifiedHeightPt(
                windowHeightPt: -50), 72)
    }

    func testPinnedTranscriptBoundsClamp220() {
        let roomy = Policy
            .regionDebugTranscriptPinnedBoundsPt(
                availableHeightPt: 600)
        XCTAssertEqual(roomy.minHeight, 220)
        XCTAssertEqual(roomy.maxHeight, 600)
        let crushed = Policy
            .regionDebugTranscriptPinnedBoundsPt(
                availableHeightPt: 150)
        XCTAssertEqual(crushed.minHeight, 150)
        XCTAssertEqual(crushed.maxHeight, 150)
        let unknown = Policy
            .regionDebugTranscriptPinnedBoundsPt(
                availableHeightPt: nil)
        XCTAssertEqual(unknown.minHeight, 220)
        XCTAssertNil(unknown.maxHeight)
    }
}

final class FrutigerAeroHeaderPolicyTests:
    XCTestCase {
    private typealias Policy =
        FrutigerAeroHeaderPolicy

    func testNonWideCollapsesWithoutCompactHeight() {
        // cdf361c4: non-wide phones collapse even
        // when the compact-height policy does not.
        XCTAssertTrue(Policy.collapseToSingleLine(
            compactHeightCollapse: false,
            isWide: false))
        XCTAssertEqual(
            Policy.topBarVerticalPaddingPt(
                compactHeightCollapse: false,
                isWide: false), 0)
        XCTAssertEqual(
            Policy.headerRowVerticalPaddingPt(
                compactHeightCollapse: false,
                isWide: false), 0)
    }

    func testCompactHeightCollapsesWhenWide() {
        XCTAssertTrue(Policy.collapseToSingleLine(
            compactHeightCollapse: true,
            isWide: true))
        XCTAssertEqual(
            Policy.topBarVerticalPaddingPt(
                compactHeightCollapse: true,
                isWide: true), 0)
        XCTAssertEqual(
            Policy.headerRowVerticalPaddingPt(
                compactHeightCollapse: true,
                isWide: true), 0)
    }

    func testWideNonCompactKeepsTwoLinePadding() {
        XCTAssertFalse(Policy.collapseToSingleLine(
            compactHeightCollapse: false,
            isWide: true))
        XCTAssertEqual(
            Policy.topBarVerticalPaddingPt(
                compactHeightCollapse: false,
                isWide: true), 2)
        XCTAssertEqual(
            Policy.headerRowVerticalPaddingPt(
                compactHeightCollapse: false,
                isWide: true), 1)
    }

    func testBothArmsAndIdentifier() {
        XCTAssertTrue(Policy.collapseToSingleLine(
            compactHeightCollapse: true,
            isWide: false))
        XCTAssertEqual(Policy.topBarIdentifier,
            "shell_frutiger_aero_topbar")
    }
}

final class MinimapCollapsedPillPolicyTests:
    XCTestCase {
    private typealias Policy =
        MinimapCollapsedPillPolicy

    func testNoTopStripInCollapsedPill() {
        // 8da3b522: strip off so the 48 pt close
        // button keeps its touch target.
        XCTAssertFalse(
            Policy.showTopStripInCollapsedPill)
        XCTAssertEqual(
            Policy.closeButtonTouchTargetPt, 48)
        XCTAssertEqual(Policy.overlayIdentifier,
            "world_minimap_overlay")
    }

    func testStackedHeaderPaddingIsTwoPerSide() {
        XCTAssertEqual(
            Policy.stackedHeaderVerticalPaddingPt, 2)
        XCTAssertEqual(
            Policy.stackedHeaderVerticalInsetsPt, 4)
        XCTAssertEqual(
            Policy.stackedHeaderHeightPt(
                contentHeightPt: 44), 48)
    }

    func testUnmeasuredContentKeepsIntrinsic() {
        XCTAssertNil(Policy.stackedHeaderHeightPt(
            contentHeightPt: nil))
        XCTAssertNil(Policy.stackedHeaderHeightPt(
            contentHeightPt: 0))
        XCTAssertNil(Policy.stackedHeaderHeightPt(
            contentHeightPt: -12))
        XCTAssertNil(Policy.stackedHeaderHeightPt(
            contentHeightPt: .nan))
        XCTAssertNil(Policy.stackedHeaderHeightPt(
            contentHeightPt: .infinity))
    }

    func testCloseTargetFitVerdict() {
        XCTAssertTrue(Policy.fitsCloseTouchTarget(
            pillHeightPt: 48))
        XCTAssertTrue(Policy.fitsCloseTouchTarget(
            pillHeightPt: 56))
        XCTAssertFalse(Policy.fitsCloseTouchTarget(
            pillHeightPt: 47.5))
        XCTAssertFalse(Policy.fitsCloseTouchTarget(
            pillHeightPt: nil))
        XCTAssertFalse(Policy.fitsCloseTouchTarget(
            pillHeightPt: .nan))
    }
}

// Session 2007: segmented label frosted-host scope
// (Android 2f76d674 ThemedSegmentedSubViewBar).
final class SegmentedLabelFrostedHostPolicyTests:
    XCTestCase {
    private typealias Policy =
        SegmentedLabelFrostedHostPolicy

    func testFrostedFillPackPromotesLabelScope() {
        XCTAssertTrue(Policy.labelScopeFrostedHost(
            callerInFrostedHost: false,
            navChromeIsPipBoy: false,
            seg: .fill,
            surfaceTreatment: .frosted,
            glassEffectsEnabled: true))
        XCTAssertTrue(Policy.labelScopeFrostedHost(
            callerInFrostedHost: false,
            layoutKey: "liquid_glass",
            navChromeIsPipBoy: false,
            seg: .fill,
            glassEffectsEnabled: true))
    }

    func testCallerHostAlwaysWins() {
        // Already inside a frosted host: labels observe
        // it regardless of pack, seg, or glass switch.
        XCTAssertTrue(Policy.labelScopeFrostedHost(
            callerInFrostedHost: true,
            navChromeIsPipBoy: true,
            seg: .pivot,
            surfaceTreatment: .standard,
            glassEffectsEnabled: false))
    }

    func testPromotionGates() {
        // PipBoy nav chrome never promotes.
        XCTAssertFalse(Policy.labelScopeFrostedHost(
            callerInFrostedHost: false,
            navChromeIsPipBoy: true,
            seg: .fill,
            surfaceTreatment: .frosted,
            glassEffectsEnabled: true))
        // Only the fill seg style promotes.
        for seg in [SegStyle.pivot, .text] {
            XCTAssertFalse(Policy.labelScopeFrostedHost(
                callerInFrostedHost: false,
                navChromeIsPipBoy: false,
                seg: seg,
                surfaceTreatment: .frosted,
                glassEffectsEnabled: true), "\(seg)")
        }
        // Only frosted treatment promotes; unknown
        // (nil) never does.
        for treatment in [SurfaceTreatment.standard,
                          .gloss, .aquaPorcelain,
                          .bevel] {
            XCTAssertFalse(Policy.labelScopeFrostedHost(
                callerInFrostedHost: false,
                navChromeIsPipBoy: false,
                seg: .fill,
                surfaceTreatment: treatment,
                glassEffectsEnabled: true),
                "\(treatment)")
        }
        XCTAssertFalse(Policy.labelScopeFrostedHost(
            callerInFrostedHost: false,
            navChromeIsPipBoy: false,
            seg: .fill,
            surfaceTreatment: nil,
            glassEffectsEnabled: true))
        XCTAssertFalse(Policy.labelScopeFrostedHost(
            callerInFrostedHost: false,
            layoutKey: "no_such_pack",
            navChromeIsPipBoy: false,
            seg: .fill,
            glassEffectsEnabled: true))
        // Glass effects off: no promotion.
        XCTAssertFalse(Policy.labelScopeFrostedHost(
            callerInFrostedHost: false,
            navChromeIsPipBoy: false,
            seg: .fill,
            surfaceTreatment: .frosted,
            glassEffectsEnabled: false))
    }

    func testSelectorStaysUnderCallerScope() {
        XCTAssertFalse(Policy.selectorScopeFrostedHost(
            callerInFrostedHost: false))
        XCTAssertTrue(Policy.selectorScopeFrostedHost(
            callerInFrostedHost: true))
    }
}

// Mirror cycle 1104: frosted-host environment wiring
// over the s2007 verdict.
final class SegmentedFrostedHostWiringTests: XCTestCase {
    func testEnvironmentDefaultsToNoFrostedHost() {
        XCTAssertFalse(
            EnvironmentValues().frostedBackdropHost)
    }

    func testFrostedFillPromotesLabelOnly() {
        let scopes = SegmentedLabelFrostedHostPolicy.scopes(
            callerInFrostedHost: false,
            navChrome: .liquidGlass,
            seg: .fill,
            surfaceTreatment: .frosted,
            glassEffectsEnabled: true)
        XCTAssertEqual(
            scopes,
            SegmentedFrostedHostScopes(
                label: true, selector: false))
    }

    func testLayoutKeyScopesPromoteLabelOnly() {
        let scopes = SegmentedLabelFrostedHostPolicy.scopes(
            callerInFrostedHost: false,
            layoutKey: "liquid_glass",
            navChrome: .liquidGlass,
            seg: .fill,
            glassEffectsEnabled: true)
        XCTAssertTrue(scopes.label)
        XCTAssertFalse(scopes.selector)
        let unknown = SegmentedLabelFrostedHostPolicy.scopes(
            callerInFrostedHost: false,
            layoutKey: "no_such_pack",
            navChrome: .liquidGlass,
            seg: .fill,
            glassEffectsEnabled: true)
        XCTAssertEqual(
            unknown,
            SegmentedFrostedHostScopes(
                label: false, selector: false))
    }

    func testPipBoyAndGlassOffNeverPromote() {
        for (nav, glass) in [(NavChrome.pipBoy, true),
                             (.liquidGlass, false)] {
            let scopes =
                SegmentedLabelFrostedHostPolicy.scopes(
                    callerInFrostedHost: false,
                    navChrome: nav,
                    seg: .fill,
                    surfaceTreatment: .frosted,
                    glassEffectsEnabled: glass)
            XCTAssertEqual(
                scopes,
                SegmentedFrostedHostScopes(
                    label: false, selector: false),
                "\(nav) glass=\(glass)")
        }
    }

    func testCallerHostKeepsBothScopes() {
        let scopes = SegmentedLabelFrostedHostPolicy.scopes(
            callerInFrostedHost: true,
            navChrome: .pipBoy,
            seg: .pivot,
            surfaceTreatment: .standard,
            glassEffectsEnabled: false)
        XCTAssertEqual(
            scopes,
            SegmentedFrostedHostScopes(
                label: true, selector: true))
    }
}

// Session 2008: LiquidGlass book-compact rail
// verdict (Android cdf361c4).
final class LiquidGlassBookRailTests: XCTestCase {
    typealias P = LiquidGlassBookRailPolicy

    private func verdict(
        sharedRail: Bool = false,
        hideDock: Bool = false,
        keyboard: Bool = false,
        compactHeight: Bool = true,
        ultraCompact: Bool = false,
        book: Double? = 400,
        rail: Double? = 84,
        gap: Double = 12,
        micro: Double = 2
    ) -> P.Verdict {
        P.verdict(
            sharedUseStartRail: sharedRail,
            hideBottomBar: hideDock,
            keyboardVisible: keyboard,
            isCompactHeight: compactHeight,
            isUltraCompactWidth: ultraCompact,
            bookLeadingPaneWidthPt: book,
            startRailWidthPt: rail,
            panelGapPt: gap,
            microSpacingPt: micro)
    }

    func testBookCompactHeightPromotesRail() {
        let v = verdict()
        XCTAssertTrue(v.useBookCompactRail)
        XCTAssertTrue(v.useStartRail)
        XCTAssertFalse(v.showBottomDock)
        XCTAssertNil(v.bookDockWidthPt)
        // 400 - 84 - 2 * 12, between rail and hinge.
        XCTAssertEqual(
            v.bookRailCanopyMaxWidthPt, 292)
        XCTAssertFalse(v.applyStatusBarsPadding)
    }

    func testNoPromotionWithoutBookOrCompact() {
        for v in [verdict(compactHeight: false),
                  verdict(book: nil),
                  verdict(book: .nan),
                  verdict(book: 0)] {
            XCTAssertFalse(v.useBookCompactRail)
            XCTAssertFalse(v.useStartRail)
            XCTAssertTrue(v.showBottomDock)
            XCTAssertNil(v.bookRailCanopyMaxWidthPt)
        }
        // Book pane without promotion keeps its
        // leading-pane dock width, no status pad.
        let book = verdict(compactHeight: false)
        XCTAssertEqual(book.bookDockWidthPt, 400)
        XCTAssertFalse(book.applyStatusBarsPadding)
        XCTAssertTrue(
            verdict(book: nil).applyStatusBarsPadding)
    }

    func testSharedRailAndDockGates() {
        // Shared rail already stands: no local
        // promotion, dock still shows (Android
        // clears it only for the book rail).
        let shared = verdict(sharedRail: true)
        XCTAssertFalse(shared.useBookCompactRail)
        XCTAssertTrue(shared.useStartRail)
        XCTAssertTrue(shared.showBottomDock)
        XCTAssertNil(shared.bookDockWidthPt)
        XCTAssertEqual(
            shared.bookRailCanopyMaxWidthPt, 292)
        XCTAssertFalse(
            verdict(hideDock: true).showBottomDock)
        XCTAssertFalse(
            verdict(keyboard: true).showBottomDock)
    }

    func testCanopyFloorAndUnknownRail() {
        XCTAssertEqual(
            verdict(book: 100)
                .bookRailCanopyMaxWidthPt, 0)
        XCTAssertNil(
            verdict(rail: nil)
                .bookRailCanopyMaxWidthPt)
        XCTAssertNil(
            verdict(rail: .infinity)
                .bookRailCanopyMaxWidthPt)
    }

    func testUltraCompactDockPaddingDrops() {
        let ultra = verdict(ultraCompact: true)
        XCTAssertEqual(
            ultra.dockOuterVerticalPaddingPt, 0)
        XCTAssertEqual(
            ultra.dockContentVerticalPaddingPt, 0)
        XCTAssertEqual(
            ultra.dockTabVerticalPaddingPt, 0)
        let normal = verdict()
        XCTAssertEqual(
            normal.dockOuterVerticalPaddingPt, 6)
        XCTAssertEqual(
            normal.dockContentVerticalPaddingPt, 4)
        XCTAssertEqual(
            normal.dockTabVerticalPaddingPt, 2)
        // Panel-gap floor 4; garbage gap/micro
        // sanitise to the floor / 0, never NaN.
        XCTAssertEqual(
            verdict(gap: 4)
                .dockOuterVerticalPaddingPt, 4)
        XCTAssertEqual(
            verdict(gap: .nan, micro: .nan)
                .dockOuterVerticalPaddingPt, 4)
        XCTAssertEqual(
            verdict(gap: .nan, micro: .nan)
                .dockTabVerticalPaddingPt, 0)
    }
}

// Session 2009: dialog footer + camera chip order.
final class ThemedDialogFooterPolicyTests: XCTestCase {
    func testFooterGainsTwoPointEndClearance() {
        let v = ThemedDialogFooterPolicy.verdict(
            spacingUnitPt: 16, compactSpacingPt: 4)
        XCTAssertEqual(v.dialogPadPt, 16)
        XCTAssertEqual(v.footerLeadingPt, 18)
        XCTAssertEqual(v.footerTrailingPt, 18)
        XCTAssertEqual(v.footerTopPt, 8)
        XCTAssertEqual(v.footerBottomPt, 16)
    }

    func testPadClampsAndCompactSpacingFloorsTop() {
        let low = ThemedDialogFooterPolicy.verdict(
            spacingUnitPt: 4, compactSpacingPt: 10)
        XCTAssertEqual(low.dialogPadPt, 12)
        XCTAssertEqual(low.footerLeadingPt, 14)
        XCTAssertEqual(low.footerTopPt, 10)
        let high = ThemedDialogFooterPolicy.verdict(
            spacingUnitPt: 99, compactSpacingPt: 4)
        XCTAssertEqual(high.dialogPadPt, 20)
        XCTAssertEqual(high.footerTrailingPt, 22)
        XCTAssertEqual(high.footerBottomPt, 20)
    }

    func testGarbageNeverPoisonsLayout() {
        let v = ThemedDialogFooterPolicy.verdict(
            spacingUnitPt: .nan, compactSpacingPt: .nan)
        XCTAssertEqual(v.dialogPadPt, 12)
        XCTAssertEqual(v.footerLeadingPt, 14)
        XCTAssertEqual(v.footerTopPt, 6)
        let inf = ThemedDialogFooterPolicy.verdict(
            spacingUnitPt: .infinity,
            compactSpacingPt: -3)
        XCTAssertEqual(inf.dialogPadPt, 12)
        XCTAssertEqual(inf.footerTopPt, 6)
    }

    func testCameraChipsLeadTerrainSculptLast() {
        XCTAssertEqual(
            WorldToolsCameraChipOrderPolicy
                .orderedChipIdentifiers,
            ["world_phototools_chip",
             "world_snapshot_chip",
             "world_camera_presets_chip",
             "world_pip_chip",
             "world_terrain_sculpt_chip"])
        XCTAssertFalse(
            WorldToolsCameraChipOrderPolicy
                .terrainSculptLeadsGrid)
    }
}

// Session 2010: phototools pinned-footer spacing.
final class PhototoolsPinnedFooterPolicyTests:
    XCTestCase {
    func testComfortablePhotoFooterUsesCompact() {
        let v = PhototoolsPinnedFooterPolicy.verdict(
            profile: .comfortable, captureMode: .photo)
        XCTAssertEqual(v.rowSpacingPt, 8)
        XCTAssertEqual(v.listSpacingPt, 14)
        XCTAssertEqual(v.rowCount, 3)
        XCTAssertEqual(v.gapCount, 2)
        XCTAssertEqual(v.spacingSavingVsListPt, 12)
        XCTAssertTrue(v.showsFreezeRow)
        XCTAssertEqual(v.compactMinBodyHeightPt, 112)
        XCTAssertEqual(v.bodySpacingOverridePt, 8)
        XCTAssertEqual(
            PhototoolsPinnedFooterPolicy.identifier,
            "phototools_pinned_capture_bar")
    }

    func testStandardAndCompactProfiles() {
        let std = PhototoolsPinnedFooterPolicy
            .verdict(profile: .standard,
                     captureMode: .lens)
        XCTAssertEqual(std.rowSpacingPt, 6)
        XCTAssertEqual(std.listSpacingPt, 10)
        XCTAssertEqual(std.spacingSavingVsListPt, 8)
        let cmp = PhototoolsPinnedFooterPolicy
            .verdict(profile: .compact,
                     captureMode: .video)
        XCTAssertEqual(cmp.rowSpacingPt, 4)
        XCTAssertEqual(cmp.listSpacingPt, 6)
        XCTAssertEqual(cmp.rowCount, 2)
        XCTAssertEqual(cmp.gapCount, 1)
        XCTAssertEqual(cmp.spacingSavingVsListPt, 2)
        XCTAssertFalse(cmp.showsFreezeRow)
    }

    func testNavOverridesMoveCompactSpacing() {
        let swiss = PhototoolsPinnedFooterPolicy
            .verdict(profile: .standard,
                     navOverride: .swissGrid,
                     captureMode: .photo)
        XCTAssertEqual(swiss.rowSpacingPt, 8)
        XCTAssertEqual(swiss.listSpacingPt, 16)
        let frut = PhototoolsPinnedFooterPolicy
            .verdict(profile: .comfortable,
                     navOverride: .frutigerAero,
                     captureMode: .photo, gapPt: 11)
        XCTAssertEqual(frut.rowSpacingPt, 8)
        XCTAssertEqual(frut.listSpacingPt, 11)
        let term = PhototoolsPinnedFooterPolicy
            .verdict(profile: .comfortable,
                     navOverride: .bottomTerminal,
                     captureMode: .photo, gapPt: 10)
        XCTAssertEqual(term.rowSpacingPt, 6)
        XCTAssertEqual(term.listSpacingPt, 10)
    }

    func testCompactDensityForcesCompactTokens() {
        let v = PhototoolsPinnedFooterPolicy.verdict(
            profile: .comfortable,
            navOverride: .swissGrid,
            compactDensityEnabled: true,
            captureMode: .photo)
        XCTAssertEqual(v.rowSpacingPt, 4)
        XCTAssertEqual(v.listSpacingPt, 6)
        let pack = PhototoolsPinnedFooterPolicy
            .verdict(profile: .compact,
                     compactDensityEnabled: true,
                     captureMode: .photo, gapPt: 9)
        XCTAssertEqual(pack.listSpacingPt, 6)
        let low = PhototoolsPinnedFooterPolicy
            .verdict(profile: .compact,
                     compactDensityEnabled: true,
                     captureMode: .photo, gapPt: 2)
        XCTAssertEqual(low.listSpacingPt, 4)
    }

    func testGarbageGapNeverPoisonsSpacing() {
        let v = PhototoolsPinnedFooterPolicy.verdict(
            profile: .comfortable,
            navOverride: .frutigerAero,
            captureMode: .photo, gapPt: .nan)
        XCTAssertEqual(v.rowSpacingPt, 8)
        XCTAssertEqual(v.listSpacingPt, 14)
        let inf = PhototoolsPinnedFooterPolicy
            .verdict(profile: .standard,
                     navOverride: .bottomTerminal,
                     captureMode: .lens,
                     gapPt: .infinity)
        XCTAssertEqual(inf.rowSpacingPt, 6)
        XCTAssertEqual(inf.listSpacingPt, 10)
    }

    // Session 2011: density-token producer.
    func testDensityTokenTiers2011() {
        typealias P = DensityTokenPolicy
        let cmp = P.tokens(profile: .compact)
        XCTAssertEqual(cmp.microSpacingPt, 2)
        XCTAssertEqual(cmp.compactSpacingPt, 4)
        XCTAssertEqual(cmp.listSpacingPt, 6)
        XCTAssertEqual(cmp.itemSpacingPt, 4)
        XCTAssertEqual(cmp.hudChipHorizontalPaddingPt, 5)
        let std = P.tokens(profile: .standard)
        XCTAssertEqual(std.microSpacingPt, 4)
        XCTAssertEqual(std.compactSpacingPt, 6)
        XCTAssertEqual(std.listSpacingPt, 10)
        XCTAssertEqual(std.controlHorizontalPaddingPt, 18)
        let com = P.tokens(profile: .comfortable)
        XCTAssertEqual(com.microSpacingPt, 6)
        XCTAssertEqual(com.compactSpacingPt, 8)
        XCTAssertEqual(com.listSpacingPt, 14)
        XCTAssertEqual(com.sectionSpacingPt, 20)
        // Touch floor never scales down.
        for t in [cmp, std, com] {
            XCTAssertEqual(t.minTouchTargetPt, 48)
        }
        // Monotonic micro/compact/list across tiers.
        XCTAssertLessThan(cmp.compactSpacingPt,
                          std.compactSpacingPt)
        XCTAssertLessThan(std.listSpacingPt,
                          com.listSpacingPt)
    }

    func testDensityTokenOverrides2011() {
        typealias P = DensityTokenPolicy
        let swiss = P.tokens(profile: .standard,
                             navOverride: .swissGrid)
        XCTAssertEqual(swiss.compactSpacingPt, 8)
        XCTAssertEqual(swiss.listSpacingPt, 16)
        XCTAssertEqual(swiss.sectionSpacingPt, 24)
        XCTAssertEqual(swiss.rowVerticalPaddingPt, 16)
        let frut = P.tokens(profile: .comfortable,
                            navOverride: .frutigerAero,
                            gapPt: 11, spacingUnitPt: 13)
        XCTAssertEqual(frut.microSpacingPt, 4)
        XCTAssertEqual(frut.listSpacingPt, 11)
        XCTAssertEqual(frut.screenPaddingPt, 13)
        XCTAssertEqual(frut.cardPaddingPt, 13)
        let term = P.tokens(profile: .comfortable,
                            navOverride: .bottomTerminal,
                            gapPt: 10)
        XCTAssertEqual(term.microSpacingPt, 3)
        XCTAssertEqual(term.compactSpacingPt, 6)
        XCTAssertEqual(term.listSpacingPt, 10)
        // Compact-density beats every override.
        let forced = P.tokens(profile: .comfortable,
                              navOverride: .swissGrid,
                              compactDensityEnabled: true)
        XCTAssertEqual(forced.profile, .compact)
        XCTAssertEqual(forced.compactSpacingPt, 4)
        XCTAssertEqual(forced.listSpacingPt, 6)
        // Compact pack gap clamps list 4...6 both ways.
        XCTAssertEqual(
            P.tokens(profile: .compact, gapPt: 9)
                .listSpacingPt, 6)
        XCTAssertEqual(
            P.tokens(profile: .compact, gapPt: 2)
                .listSpacingPt, 4)
        XCTAssertEqual(
            P.tokens(profile: .compact,
                     compactDensityEnabled: true,
                     gapPt: 2).listSpacingPt, 4)
        // Garbage never poisons.
        XCTAssertEqual(
            P.tokens(profile: .comfortable,
                     navOverride: .frutigerAero,
                     gapPt: .nan, spacingUnitPt: -1)
                .listSpacingPt, 14)
        XCTAssertEqual(
            P.tokens(profile: .comfortable,
                     navOverride: .frutigerAero,
                     gapPt: .nan, spacingUnitPt: -1)
                .screenPaddingPt, 16)
    }

    func testCardStackSpacing2011() {
        typealias P = DensityTokenPolicy
        let std = P.tokens(profile: .standard)
        XCTAssertEqual(
            P.cardStackSpacingPt(
                tokens: std, gapPt: 0,
                isQuietOrRuleCard: true), 0)
        XCTAssertEqual(
            P.cardStackSpacingPt(
                tokens: std, gapPt: 0,
                isQuietOrRuleCard: false), 10)
        XCTAssertEqual(
            P.cardStackSpacingPt(
                tokens: std, gapPt: .nan,
                isQuietOrRuleCard: true), 10)
        XCTAssertEqual(
            P.cardStackSpacingPt(
                tokens: std, gapPt: nil,
                isQuietOrRuleCard: true), 10)
    }
}

// Session 2012: resolved-layout density host.
final class DensityTokenLayoutHost2012Tests: XCTestCase {
    typealias P = DensityTokenPolicy

    func testAllCanonicalPacksResolve2012() {
        let keys = [
            "terminal", "pipboy", "win95", "swiss",
            "brutalist", "skeuomorph", "lcars", "metro",
            "frutiger_aero", "rule_rail", "press",
            "liquid_glass", "m3_expressive", "cyberpunk",
            "polished", "orbital", "compact", "stargate",
            "winamp", "psp_xmb", "mac_aqua",
        ]
        XCTAssertEqual(keys.count, 21)
        for key in keys {
            XCTAssertNotNil(
                P.tokens(forLayoutKey: key), key)
            XCTAssertEqual(
                P.tokens(forLayoutKey: key)?
                    .minTouchTargetPt, 48, key)
        }
    }

    func testNavOverridesByPack2012() {
        // Swiss: comfortable base, 8/16/24 rhythm.
        let swiss = P.tokens(forLayoutKey: "swiss")
        XCTAssertEqual(swiss?.profile, .comfortable)
        XCTAssertEqual(swiss?.compactSpacingPt, 8)
        XCTAssertEqual(swiss?.listSpacingPt, 16)
        XCTAssertEqual(swiss?.sectionSpacingPt, 24)
        // Frutiger: list = gap 11, screen/card =
        // canonical spacingUnit 14 (iOS pack says 10).
        let frut = P.tokens(forLayoutKey: "frutiger_aero")
        XCTAssertEqual(frut?.microSpacingPt, 4)
        XCTAssertEqual(frut?.listSpacingPt, 11)
        XCTAssertEqual(frut?.screenPaddingPt, 14)
        XCTAssertEqual(frut?.cardPaddingPt, 14)
        // Terminal: micro 3, compact 6, list = gap 9.
        let term = P.tokens(forLayoutKey: "terminal")
        XCTAssertEqual(term?.profile, .standard)
        XCTAssertEqual(term?.microSpacingPt, 3)
        XCTAssertEqual(term?.compactSpacingPt, 6)
        XCTAssertEqual(term?.listSpacingPt, 9)
    }

    func testCompactPackGapClampByPack2012() {
        XCTAssertEqual(
            P.tokens(forLayoutKey: "brutalist")?
                .listSpacingPt, 4)
        // Metro gap 2 clamps up to the 4 floor.
        XCTAssertEqual(
            P.tokens(forLayoutKey: "metro")?
                .listSpacingPt, 4)
        // Zero-gap compact packs keep base list 6.
        XCTAssertEqual(
            P.tokens(forLayoutKey: "rule_rail")?
                .listSpacingPt, 6)
        XCTAssertEqual(
            P.tokens(forLayoutKey: "press")?
                .listSpacingPt, 6)
        // Compact pack gap 8 clamps down to 6.
        XCTAssertEqual(
            P.tokens(forLayoutKey: "compact")?
                .listSpacingPt, 6)
        XCTAssertEqual(
            P.tokens(forLayoutKey: "polished")?
                .listSpacingPt, 14)
    }

    func testCompactDensityAndAliases2012() {
        let forced = P.tokens(
            forLayoutKey: "frutiger_aero",
            compactDensityEnabled: true)
        XCTAssertEqual(forced?.profile, .compact)
        XCTAssertEqual(forced?.listSpacingPt, 6)
        // Alias keys resolve to their pack.
        XCTAssertEqual(
            P.tokens(forLayoutKey: "glass")?
                .listSpacingPt, 11)
        XCTAssertEqual(
            P.tokens(forLayoutKey: "psp-xmb")?
                .profile, .standard)
        XCTAssertNil(P.tokens(forLayoutKey: "nope"))
        XCTAssertNil(P.tokens(forLayoutKey: nil))
        XCTAssertNil(P.tokens(forLayoutKey: "  "))
    }

    func testLayoutPackAndPhototoolsHosts2012() {
        XCTAssertEqual(
            LayoutPacks.frutigerAero.densityTokens()?
                .listSpacingPt, 11)
        XCTAssertEqual(
            LayoutPacks.terminal.densityTokens()?
                .compactSpacingPt, 6)
        XCTAssertEqual(
            LayoutPacks.polished.densityTokens(
                compactDensityEnabled: true)?.profile,
            .compact)
        let footer = PhototoolsPinnedFooterPolicy
            .verdict(forLayoutKey: "frutiger_aero",
                     captureMode: .photo)
        XCTAssertEqual(footer?.rowSpacingPt, 8)
        XCTAssertEqual(footer?.listSpacingPt, 11)
        XCTAssertEqual(footer?.rowCount, 3)
        XCTAssertNil(PhototoolsPinnedFooterPolicy
            .verdict(forLayoutKey: "nope",
                     captureMode: .photo))
    }
}

// Session 2014: material editor compact rows
// (Android ef414c6e).
final class MaterialEditorCompactLayoutPolicyTests:
    XCTestCase {
    private typealias P = MaterialEditorCompactLayoutPolicy

    func testStandard360At1xStaysInline2014() {
        let v = P.verdict(
            windowWidthPt: 360, containerWidthPt: 360,
            effectiveFontScale: 1.0)
        XCTAssertFalse(v.isUltraCompact)
        XCTAssertFalse(v.stackHeaderActions)
        XCTAssertFalse(v.stackActionRowVertically)
        XCTAssertEqual(v.swatchColumns, 2)
        XCTAssertTrue(v.alphaModeRowWraps)
        XCTAssertTrue(v.uvSlotRowWraps)
    }

    func testLargeFontStacksEverything2014() {
        for scale in [CGFloat(1.5), 2.0] {
            let v = P.verdict(
                windowWidthPt: 360, containerWidthPt: 360,
                effectiveFontScale: scale)
            XCTAssertTrue(v.isUltraCompact)
            XCTAssertTrue(v.stackHeaderActions)
            XCTAssertTrue(v.stackActionRowVertically)
            XCTAssertEqual(v.swatchColumns, 1)
        }
    }

    func testUltraCompact320HeaderStacksActionsSideBySide2014() {
        let v = P.verdict(
            windowWidthPt: 320, containerWidthPt: 320,
            effectiveFontScale: 1.0)
        XCTAssertTrue(v.isUltraCompact)
        XCTAssertTrue(v.stackHeaderActions)
        // 320 >= 312: actions stay equal-width side
        // by side even though the header stacked.
        // Ultra-compact alone would stack them, so
        // this pins the container arm only when the
        // window is wide but the pane is 320.
        let pane = P.verdict(
            windowWidthPt: 800, containerWidthPt: 320,
            effectiveFontScale: 1.0)
        XCTAssertFalse(pane.isUltraCompact)
        XCTAssertTrue(pane.stackHeaderActions)
        XCTAssertFalse(pane.stackActionRowVertically)
        XCTAssertEqual(pane.swatchColumns, 1)
        let narrow = P.verdict(
            windowWidthPt: 800, containerWidthPt: 311,
            effectiveFontScale: 1.0)
        XCTAssertTrue(narrow.stackActionRowVertically)
    }

    func testUnknownContainerAndInsets2014() {
        let v = P.verdict(
            windowWidthPt: nil, containerWidthPt: nil,
            effectiveFontScale: nil)
        XCTAssertFalse(v.stackHeaderActions)
        XCTAssertFalse(v.stackActionRowVertically)
        // Grid rule verbatim: unmeasured collapses.
        XCTAssertEqual(v.swatchColumns, 1)
        let insets = P.contentInsetsPt(
            safeTopPt: 36, safeBottomPt: 48,
            keyboardHeightPt: 280)
        XCTAssertEqual(insets.top, 36)
        XCTAssertEqual(insets.bottom, 280)
        let noKeyboard = P.contentInsetsPt(
            safeTopPt: nil, safeBottomPt: 48,
            keyboardHeightPt: 0)
        XCTAssertEqual(noKeyboard.top, 0)
        XCTAssertEqual(noKeyboard.bottom, 48)
        XCTAssertTrue(P.textureClearVisible(
            hasAsset: true, enabled: true))
        XCTAssertFalse(P.textureClearVisible(
            hasAsset: true, enabled: false))
        XCTAssertFalse(P.textureClearVisible(
            hasAsset: false, enabled: true))
    }
}

// Mirror cycle 1115: Press compact/section card-stack
// spacing (Android dcf175cf).
final class PressCardStackSpacing1115Tests: XCTestCase {
    typealias P = DensityTokenPolicy

    func testPressFlushOthersPreserveToken1115() {
        let keys = [
            "terminal", "pipboy", "win95", "swiss",
            "brutalist", "skeuomorph", "lcars", "metro",
            "frutiger_aero", "rule_rail", "press",
            "liquid_glass", "m3_expressive", "cyberpunk",
            "polished", "orbital", "compact", "stargate",
            "winamp", "psp_xmb", "mac_aqua",
        ]
        XCTAssertEqual(keys.count, 21)
        for key in keys {
            for compact in [false, true] {
                let tokens = P.tokens(
                    forLayoutKey: key,
                    compactDensityEnabled: compact)
                XCTAssertEqual(
                    P.compactCardStackSpacingPt(
                        forLayoutKey: key,
                        compactDensityEnabled: compact),
                    key == "press"
                        ? 0 : tokens?.compactSpacingPt,
                    key)
                XCTAssertEqual(
                    P.sectionCardStackSpacingPt(
                        forLayoutKey: key,
                        compactDensityEnabled: compact),
                    key == "press"
                        ? 0 : tokens?.sectionSpacingPt,
                    key)
            }
        }
    }

    func testRuleRailZeroGapKeepsTokens1115() {
        // Android: only Press is flush here; rule_rail
        // preserves compact 4 / section 12.
        XCTAssertEqual(
            P.compactCardStackSpacingPt(
                forLayoutKey: "rule_rail"), 4)
        XCTAssertEqual(
            P.sectionCardStackSpacingPt(
                forLayoutKey: "rule_rail"), 12)
        XCTAssertEqual(
            P.compactCardStackSpacingPt(
                forLayoutKey: "rules"), 4)
        XCTAssertEqual(
            P.compactCardStackSpacingPt(
                forLayoutKey: "press",
                compactDensityEnabled: true), 0)
        XCTAssertEqual(
            P.sectionCardStackSpacingPt(
                forLayoutKey: "press",
                compactDensityEnabled: true), 0)
    }

    func testTierNumbersAndUnknown1115() {
        // Android tier numbers: compact 4/12,
        // standard 6/16, comfortable 8/20; Swiss
        // nav override 8/24.
        XCTAssertEqual(
            P.compactCardStackSpacingPt(
                forLayoutKey: "brutalist"), 4)
        XCTAssertEqual(
            P.sectionCardStackSpacingPt(
                forLayoutKey: "brutalist"), 12)
        XCTAssertEqual(
            P.compactCardStackSpacingPt(
                forLayoutKey: "orbital"), 6)
        XCTAssertEqual(
            P.sectionCardStackSpacingPt(
                forLayoutKey: "orbital"), 16)
        XCTAssertEqual(
            P.compactCardStackSpacingPt(
                forLayoutKey: "polished"), 8)
        XCTAssertEqual(
            P.sectionCardStackSpacingPt(
                forLayoutKey: "polished"), 20)
        XCTAssertEqual(
            P.sectionCardStackSpacingPt(
                forLayoutKey: "swiss"), 24)
        XCTAssertNil(P.compactCardStackSpacingPt(
            forLayoutKey: "nope"))
        XCTAssertNil(P.sectionCardStackSpacingPt(
            forLayoutKey: nil))
        XCTAssertNil(P.compactCardStackSpacingPt(
            forLayoutKey: "  "))
    }
}

// Session 2023: Android 7934b5fd segmented-bar
// remainder reservation.
final class SegmentedBarRemainderS2023Tests: XCTestCase {
    typealias P = SegmentedBarWidthPolicy

    func testSegmentedRemainderReservedForIntrinsicS2023() {
        // Android SegmentedBarWidthsTest numbers verbatim.
        let widths = P.widths(
            intrinsicWidths: [64, 101, 64],
            availableWidth: 309, spacing: 4)
        XCTAssertEqual(widths, [100, 101, 100])
        XCTAssertEqual(widths.reduce(0, +) + 8, 309)
        XCTAssertEqual(
            P.widths(
                intrinsicWidths: [64, 64, 101],
                availableWidth: 310, spacing: 4),
            [101, 100, 101])
        // Two labels need the extra point, one available:
        // uneven-fill fallback, never below intrinsic.
        XCTAssertEqual(
            P.widths(
                intrinsicWidths: [64, 101, 101],
                availableWidth: 309, spacing: 4),
            [76, 113, 112])
    }

    func testSegmentedBalancedWheneverAllocationExistsS2023() {
        for a in 1...5 {
            for b in 1...5 {
                for c in 1...5 {
                    let intrinsic = [a, b, c]
                    for spacing in 0...2 {
                        for available in 1...24 {
                            let content =
                                available - spacing * 2
                            let widths = P.widths(
                                intrinsicWidths: intrinsic,
                                availableWidth: available,
                                spacing: spacing)
                            if content
                                <= intrinsic.reduce(0, +) {
                                XCTAssertEqual(
                                    widths, intrinsic)
                            } else {
                                XCTAssertEqual(
                                    widths.reduce(0, +)
                                        + spacing * 2,
                                    available)
                                for i in widths.indices {
                                    XCTAssertGreaterThanOrEqual(
                                        widths[i],
                                        intrinsic[i])
                                }
                                let base = content / 3
                                let remainder = content % 3
                                let maxSlot = base
                                    + (remainder > 0 ? 1 : 0)
                                let canBalance =
                                    intrinsic.allSatisfy {
                                        $0 <= maxSlot
                                    }
                                    && intrinsic.filter {
                                        $0 > base
                                    }.count <= remainder
                                if canBalance {
                                    XCTAssertLessThanOrEqual(
                                        (widths.max() ?? 0)
                                            - (widths.min()
                                                ?? 0),
                                        1)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

// Session 2024: rule-rail compact tab separation
// floor (Android 94e72894 numbers verbatim).
final class RuleRailCompactTabTopPaddingTests: XCTestCase {
    private typealias P = DensityTokenPolicy

    func testRuleRailMicroSpacingFloorsAtFour() {
        // rule_rail microSpacing is 2; the tab stripe
        // must clear the double rule by >=3.5, floored
        // at exactly 4.
        XCTAssertEqual(
            P.ruleRailCompactTabTopPaddingPt(
                microSpacingPt: 2), 4)
        XCTAssertEqual(
            P.ruleRailCompactTabTopPaddingPt(
                forLayoutKey: "rule_rail"), 4)
        XCTAssertEqual(
            P.ruleRailCompactTabTopPaddingPt(
                forLayoutKey: "rule_rail",
                compactDensityEnabled: true), 4)
    }

    func testLargerMicroSpacingUnchanged() {
        XCTAssertEqual(
            P.ruleRailCompactTabTopPaddingPt(
                microSpacingPt: 4), 4)
        XCTAssertEqual(
            P.ruleRailCompactTabTopPaddingPt(
                microSpacingPt: 6), 6)
    }

    func testOtherPacksAndUnknownAreNil() {
        // The Android floor lives in RuleAndRailShell
        // only; other packs keep their own shell
        // padding, never a guessed verdict here.
        for key in ["press", "brutalist", "compact",
                    "polished"] {
            XCTAssertNil(
                P.ruleRailCompactTabTopPaddingPt(
                    forLayoutKey: key), key)
        }
        XCTAssertNil(P.ruleRailCompactTabTopPaddingPt(
            forLayoutKey: "nope"))
        XCTAssertNil(P.ruleRailCompactTabTopPaddingPt(
            forLayoutKey: nil))
        XCTAssertNil(P.ruleRailCompactTabTopPaddingPt(
            forLayoutKey: "  "))
    }

    func testGarbageMicroSpacingResolvesToFloor() {
        for bad in [Double.nan, .infinity, -2, 0] {
            XCTAssertEqual(
                P.ruleRailCompactTabTopPaddingPt(
                    microSpacingPt: bad), 4)
        }
    }
}

final class RailItemHeightEnforcementTests: XCTestCase {
    private typealias Policy =
        CompressedRailItemLayoutPolicy

    func testCompressedFitsEnforcesExactSolvedHeight() {
        // Android 5f39e892: compressionPass > 0 and
        // !requiresScroll -> heightIn(min: max:).
        for pass in 1...4 {
            let b = Policy.railItemHeightBounds(
                solvedHeightPt: 48,
                compressionPass: pass,
                requiresScroll: false)
            XCTAssertEqual(b.enforcement, .exact)
            XCTAssertEqual(b.minHeightPt, 48)
            XCTAssertEqual(b.maxHeightPt, 48)
        }
    }

    func testUncompressedIsMinimumOnly() {
        let b = Policy.railItemHeightBounds(
            solvedHeightPt: 52,
            compressionPass: 0,
            requiresScroll: false)
        XCTAssertEqual(b.enforcement, .minimumOnly)
        XCTAssertEqual(b.minHeightPt, 52)
        XCTAssertNil(b.maxHeightPt)
    }

    func testRequiresScrollIsMinimumOnly() {
        // Solver could not fit it; growth + scroll
        // is the designed arm, never exact.
        let b = Policy.railItemHeightBounds(
            solvedHeightPt: 30,
            compressionPass: 4,
            requiresScroll: true)
        XCTAssertEqual(b.enforcement, .minimumOnly)
        XCTAssertEqual(b.minHeightPt, 30)
        XCTAssertNil(b.maxHeightPt)
    }

    func testApplyMinHeightFalseOptsOut() {
        for pass in [0, 2, 4] {
            let b = Policy.railItemHeightBounds(
                applyMinHeight: false,
                solvedHeightPt: 48,
                compressionPass: pass,
                requiresScroll: false)
            XCTAssertEqual(b.enforcement, .none)
            XCTAssertEqual(b.minHeightPt, 0)
            XCTAssertNil(b.maxHeightPt)
        }
    }

    func testMetricsOverloadMatchesSolverArms() {
        let fits = Policy.fitRailMetrics(
            availableHeightPt: 210, itemCount: 4)
        XCTAssertEqual(fits.compressionPass, 1)
        let exact = Policy.railItemHeightBounds(
            solvedHeightPt: fits.itemHeightPt,
            metrics: fits)
        XCTAssertEqual(exact.enforcement, .exact)
        XCTAssertEqual(exact.minHeightPt, 49)
        XCTAssertEqual(exact.maxHeightPt, 49)
        let scrolls = Policy.fitRailMetrics(
            availableHeightPt: 300, itemCount: 10,
            secondaryItemMinHeightPt: 30)
        XCTAssertTrue(scrolls.requiresScroll)
        let minimum = Policy.railItemHeightBounds(
            solvedHeightPt: scrolls.itemHeightPt,
            metrics: scrolls)
        XCTAssertEqual(
            minimum.enforcement, .minimumOnly)
        XCTAssertNil(minimum.maxHeightPt)
    }

    func testGarbageSolvedHeightResolvesToZero() {
        for bad in [CGFloat.nan, .infinity, -8] {
            let b = Policy.railItemHeightBounds(
                solvedHeightPt: bad,
                compressionPass: 2,
                requiresScroll: false)
            XCTAssertEqual(b.enforcement, .exact)
            XCTAssertEqual(b.minHeightPt, 0)
            XCTAssertEqual(b.maxHeightPt, 0)
        }
    }
}

final class WinampLedHeaderLayoutPolicyTests: XCTestCase {
    private typealias Policy = WinampLedHeaderLayoutPolicy

    func testEqReserveByStripAndUltraCompact() {
        XCTAssertEqual(
            Policy.leadingEqReservedWidthPt(
                compactStrip: true,
                isUltraCompactWidth: false), 28)
        XCTAssertEqual(
            Policy.leadingEqReservedWidthPt(
                compactStrip: false,
                isUltraCompactWidth: false), 60)
        XCTAssertEqual(
            Policy.leadingEqReservedWidthPt(
                compactStrip: false,
                isUltraCompactWidth: true), 0)
        XCTAssertEqual(
            Policy.leadingEqReservedWidthPt(
                compactStrip: true,
                isUltraCompactWidth: true), 0)
    }

    func testStripMetricsAndEndTrim() {
        XCTAssertEqual(Policy.eqWidthPt(compactStrip: true), 24)
        XCTAssertEqual(Policy.eqWidthPt(compactStrip: false), 52)
        XCTAssertEqual(
            Policy.innerStartPaddingPt(compactStrip: true), 6)
        XCTAssertEqual(
            Policy.innerStartPaddingPt(compactStrip: false), 8)
        XCTAssertEqual(Policy.readoutEndPaddingPt(microSpacingPt: 4), 4)
        XCTAssertEqual(Policy.readoutEndPaddingPt(microSpacingPt: .nan), 0)
        XCTAssertEqual(Policy.readoutEndPaddingPt(microSpacingPt: -2), 0)
    }

    func testHeaderTextUsesActiveLocale() {
        let turkish = Locale(identifier: "tr_TR")
        XCTAssertEqual(
            Policy.titleText("i", locale: turkish), "İ")
        XCTAssertEqual(
            Policy.titleText(
                "i", locale: Locale(identifier: "en_US")), "I")
        XCTAssertEqual(
            Policy.subtitleText(
                "  ", fallbackStatus: "online",
                locale: Locale(identifier: "en_US")), "ONLINE")
        XCTAssertEqual(
            Policy.subtitleText(
                " ahern ", fallbackStatus: "online",
                locale: Locale(identifier: "en_US")), "AHERN")
    }

    func testPhoneSheetSpecsSession2055() {
        typealias Policy = PhoneSheetCompactChromePolicy
        XCTAssertEqual(Policy.Surface.allCases.count, 5)
        let bulk = Policy.spec(
            for: .bulkContentPermissions, fontScale: 1
        )
        XCTAssertEqual(bulk.compactHeightScrollAdaptive, true)
        XCTAssertEqual(
            bulk.subtitleIdentifier,
            "bulk_content_header_subtitle"
        )
        XCTAssertEqual(bulk.closeIdentifier, "bulk_content_close")
        let proxy = Policy.spec(
            for: .proxySettings, fontScale: 1
        )
        XCTAssertEqual(proxy.compactHeightScrollAdaptive, true)
        XCTAssertEqual(
            proxy.closeIdentifier, "proxy_settings_close_button"
        )
        XCTAssertNil(proxy.subtitleIdentifier)
        let quick = Policy.spec(
            for: .quickPrefsEdit, fontScale: 1
        )
        XCTAssertEqual(quick.compactHeightScrollAdaptive, true)
        XCTAssertEqual(quick.compactBodyHeaderReservePt, 124)
        XCTAssertEqual(
            Policy.spec(for: .textureConsole, fontScale: 1.4)
                .compactBodyHeaderReservePt,
            160
        )
        XCTAssertEqual(
            Policy.spec(for: .textureConsole, fontScale: 1.5)
                .compactBodyHeaderReservePt,
            320
        )
        XCTAssertEqual(
            Policy.textureConsoleHeaderReservePt(fontScale: .nan),
            160
        )
        let gestures = Policy.spec(
            for: .worldGestures, fontScale: 1
        )
        XCTAssertNil(gestures.compactHeightScrollAdaptive)
        XCTAssertNil(gestures.compactBodyHeaderReservePt)
    }

    func testPhoneSheetCloseRulesSession2055() {
        typealias Policy = PhoneSheetCompactChromePolicy
        XCTAssertTrue(Policy.closeEnabled(
            canDismiss: true, hasDismissBlockedHandler: false
        ))
        XCTAssertTrue(Policy.closeEnabled(
            canDismiss: false, hasDismissBlockedHandler: true
        ))
        XCTAssertTrue(Policy.closeEnabled(
            canDismiss: true, hasDismissBlockedHandler: true
        ))
        XCTAssertFalse(Policy.closeEnabled(
            canDismiss: false, hasDismissBlockedHandler: false
        ))
        XCTAssertEqual(
            Policy.resolvedCloseIdentifier(nil),
            "tool_panel_close"
        )
        XCTAssertEqual(
            Policy.resolvedCloseIdentifier("bulk_content_close"),
            "bulk_content_close"
        )
        let ids = Policy.subtitleIdentifiers(
            explicit: "bulk_content_header_subtitle"
        )
        XCTAssertEqual(ids.inline, "bulk_content_header_subtitle")
        XCTAssertEqual(
            ids.belowTitle, "bulk_content_header_subtitle"
        )
        XCTAssertNil(
            Policy.subtitleIdentifiers(explicit: nil).inline
        )
    }

    func testPhoneSheetFlowRowSession2055() {
        typealias Policy = PhoneSheetCompactChromePolicy
        let row = Policy.flowActionRow(compactSpacingPt: 8)
        XCTAssertEqual(row.horizontalSpacingPt, 8)
        XCTAssertEqual(row.verticalSpacingPt, 8)
        XCTAssertTrue(row.wraps)
        XCTAssertFalse(row.hasWeightSpacer)
        XCTAssertTrue(row.centresItemsVertically)
        XCTAssertEqual(
            Policy.flowActionRow(compactSpacingPt: .nan)
                .horizontalSpacingPt,
            0
        )
        XCTAssertEqual(
            Policy.flowActionRow(compactSpacingPt: -4)
                .verticalSpacingPt,
            0
        )
    }

    func testPhoneSheetCloseHostSession2056() {
        // Non-phone sheets are unchanged: no imposed
        // identifier, close always enabled.
        XCTAssertNil(
            SheetChromeModifier
                .phoneSheetCloseIdentifier(surface: nil)
        )
        XCTAssertTrue(
            SheetChromeModifier.phoneSheetCloseEnabled(
                surface: nil,
                canDismiss: false,
                hasDismissBlockedHandler: false
            )
        )
        // Explicit spec identifiers win; surfaces
        // without one take the single default.
        XCTAssertEqual(
            SheetChromeModifier
                .phoneSheetCloseIdentifier(
                    surface: .bulkContentPermissions
                ),
            "bulk_content_close"
        )
        XCTAssertEqual(
            SheetChromeModifier
                .phoneSheetCloseIdentifier(
                    surface: .proxySettings
                ),
            "proxy_settings_close_button"
        )
        XCTAssertEqual(
            SheetChromeModifier
                .phoneSheetCloseIdentifier(
                    surface: .worldGestures
                ),
            "tool_panel_close"
        )
    }

    func testPhoneSheetCloseGateSession2056() {
        typealias Modifier = SheetChromeModifier
        XCTAssertTrue(Modifier.phoneSheetCloseEnabled(
            surface: .worldGestures,
            canDismiss: true,
            hasDismissBlockedHandler: false
        ))
        XCTAssertTrue(Modifier.phoneSheetCloseEnabled(
            surface: .worldGestures,
            canDismiss: false,
            hasDismissBlockedHandler: true
        ))
        XCTAssertFalse(Modifier.phoneSheetCloseEnabled(
            surface: .worldGestures,
            canDismiss: false,
            hasDismissBlockedHandler: false
        ))
    }
}
