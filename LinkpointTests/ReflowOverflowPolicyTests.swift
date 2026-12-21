// Mirror cycle 498 — reflow / overflow policy tests.
// Android origin: PR #257 ReflowAndOverflowUiTest boundary cases,
// updated by declutter slice 5 (c383a0f6: 420/720/839 collapse;
// 840 at 1.0 and 1.3 stays expanded; 480 at 1.35 and 840 at 2.0
// collapse), translated to iOS points / Dynamic Type scale, plus
// the defect fixes documented in the policy file.

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class ReflowOverflowPolicyTests: XCTestCase {
    func testCollapsesOnCompactWidthOrLargeTextScale() {
        XCTAssertTrue(ReflowOverflowPolicy.shouldCollapseHeaderActions(availableWidth: 320, textScale: 1.0))
        XCTAssertTrue(ReflowOverflowPolicy.shouldCollapseHeaderActions(availableWidth: 360, textScale: 1.0))
        XCTAssertTrue(ReflowOverflowPolicy.shouldCollapseHeaderActions(availableWidth: 419, textScale: 1.0))
        XCTAssertTrue(ReflowOverflowPolicy.shouldCollapseHeaderActions(availableWidth: 420, textScale: 1.0))
        XCTAssertTrue(ReflowOverflowPolicy.shouldCollapseHeaderActions(availableWidth: 720, textScale: 1.15))
        XCTAssertTrue(ReflowOverflowPolicy.shouldCollapseHeaderActions(availableWidth: 839, textScale: 1.0))
        XCTAssertTrue(ReflowOverflowPolicy.shouldCollapseHeaderActions(availableWidth: 480, textScale: 1.35))
        XCTAssertTrue(ReflowOverflowPolicy.shouldCollapseHeaderActions(availableWidth: 840, textScale: 2.0))
    }

    func testStaysExpandedOnWideWidthAtNormalTextScale() {
        XCTAssertFalse(ReflowOverflowPolicy.shouldCollapseHeaderActions(availableWidth: 840, textScale: 1.0))
        XCTAssertFalse(ReflowOverflowPolicy.shouldCollapseHeaderActions(availableWidth: 840, textScale: 1.3))
        XCTAssertFalse(ReflowOverflowPolicy.shouldCollapseHeaderActions(availableWidth: 1280, textScale: 1.15))
    }

    func testUnmeasuredWidthCollapsesFailSafe() {
        XCTAssertTrue(ReflowOverflowPolicy.shouldCollapseHeaderActions(availableWidth: 0, textScale: 1.0))
        XCTAssertTrue(ReflowOverflowPolicy.shouldCollapseHeaderActions(availableWidth: -10, textScale: 1.0))
        XCTAssertTrue(ReflowOverflowPolicy.shouldCollapseHeaderActions(availableWidth: .nan, textScale: 1.0))
        XCTAssertTrue(ReflowOverflowPolicy.shouldCollapseHeaderActions(availableWidth: .infinity, textScale: 1.0))
    }

    func testTextScaleIsClamped() {
        XCTAssertFalse(ReflowOverflowPolicy.shouldCollapseHeaderActions(availableWidth: 840, textScale: 0.5))
        XCTAssertFalse(ReflowOverflowPolicy.shouldCollapseHeaderActions(availableWidth: 840, textScale: .nan))
        XCTAssertFalse(ReflowOverflowPolicy.shouldCollapseHeaderActions(availableWidth: 840, textScale: .infinity))
    }

    private func headerActions() -> [ReflowOverflowAction] {
        [
            ReflowOverflowAction(identifier: "topbar_balance_pill", titleKey: "topbar.balance", placement: .primary),
            ReflowOverflowAction(identifier: "topbar_notifications_menu_item", titleKey: "topbar.notifications"),
            ReflowOverflowAction(identifier: "topbar_appearance_button", titleKey: "topbar.appearance"),
            ReflowOverflowAction(identifier: "topbar_account_hub_button", titleKey: "topbar.accountHub"),
            ReflowOverflowAction(identifier: "topbar_overflow_tp_back", titleKey: "topbar.teleportBack", isEnabled: false),
            ReflowOverflowAction(identifier: "topbar_overflow_tp_forward", titleKey: "topbar.teleportForward"),
        ]
    }

    func testExpandedKeepsEverythingInline() {
        let partition = ReflowOverflowPolicy.partition(headerActions(), collapsed: false)
        XCTAssertEqual(partition.inline.count, 6)
        XCTAssertTrue(partition.overflow.isEmpty)
        XCTAssertFalse(partition.showsOverflowTrigger)
    }

    func testCollapsedKeepsPrimaryInlineAndSecondariesInOverflow() {
        let partition = ReflowOverflowPolicy.partition(headerActions(), collapsed: true)
        XCTAssertEqual(partition.inline.map(\.identifier), ["topbar_balance_pill"])
        XCTAssertEqual(
            partition.overflow.map(\.identifier),
            [
                "topbar_notifications_menu_item",
                "topbar_appearance_button",
                "topbar_account_hub_button",
                "topbar_overflow_tp_back",
                "topbar_overflow_tp_forward",
            ]
        )
        XCTAssertTrue(partition.showsOverflowTrigger)
        // Disabled state survives the collapse (teleport-back with no history).
        XCTAssertEqual(partition.overflow.first { $0.identifier == "topbar_overflow_tp_back" }?.isEnabled, false)
    }

    func testDuplicateAndBlankIdentifiersAreDropped() {
        let actions = [
            ReflowOverflowAction(identifier: "friend_more_1", titleKey: "friend.more"),
            ReflowOverflowAction(identifier: "friend_more_1", titleKey: "friend.moreDuplicate"),
            ReflowOverflowAction(identifier: "  ", titleKey: "friend.blank"),
        ]
        let partition = ReflowOverflowPolicy.partition(actions, collapsed: true)
        XCTAssertEqual(partition.overflow.map(\.titleKey), ["friend.more"])
    }

    func testEmptyOverflowShowsNoTrigger() {
        let actions = [
            ReflowOverflowAction(identifier: "radar_teleport", titleKey: "radar.teleport", placement: .primary),
        ]
        let partition = ReflowOverflowPolicy.partition(actions, collapsed: true)
        XCTAssertEqual(partition.inline.count, 1)
        XCTAssertFalse(partition.showsOverflowTrigger)
    }

    func testDestructiveFlagIsPreserved() {
        let actions = [
            ReflowOverflowAction(identifier: "voice_leave", titleKey: "voice.leave", isDestructive: true),
        ]
        let partition = ReflowOverflowPolicy.partition(actions, collapsed: true)
        XCTAssertEqual(partition.overflow.first?.isDestructive, true)
        XCTAssertEqual(partition.overflow.first?.isEnabled, true)
    }

    func testPanelScrollPlans() {
        XCTAssertEqual(
            ReflowOverflowPolicy.panelScrollPlan(scrollableBody: false, hasNestedVerticalScroller: false, hasHorizontalStrip: false),
            .none
        )
        XCTAssertEqual(
            ReflowOverflowPolicy.panelScrollPlan(scrollableBody: true, hasNestedVerticalScroller: false, hasHorizontalStrip: false),
            .singleVertical
        )
        XCTAssertEqual(
            ReflowOverflowPolicy.panelScrollPlan(scrollableBody: true, hasNestedVerticalScroller: true, hasHorizontalStrip: false),
            .flattenNested
        )
        XCTAssertEqual(
            ReflowOverflowPolicy.panelScrollPlan(scrollableBody: true, hasNestedVerticalScroller: true, hasHorizontalStrip: true),
            .flowWrap
        )
        XCTAssertEqual(
            ReflowOverflowPolicy.panelScrollPlan(scrollableBody: false, hasNestedVerticalScroller: false, hasHorizontalStrip: true),
            .flowWrap
        )
    }

    func testIosParametersNotAndroidOnes() {
        // 44pt HIG floor, not Android 48dp; spacing matches WrappingFlowLayout.
        XCTAssertEqual(ReflowOverflowPolicy.minTouchTarget, 44)
        XCTAssertEqual(ReflowOverflowPolicy.flowHorizontalSpacing, 8)
        XCTAssertEqual(ReflowOverflowPolicy.flowVerticalSpacing, 8)
        XCTAssertEqual(ReflowOverflowPolicy.titleLineLimit, 2)
        XCTAssertEqual(ReflowOverflowPolicy.summaryLineLimit, 3)
        XCTAssertEqual(ReflowOverflowPolicy.statusLineLimit, 4)
    }
}
