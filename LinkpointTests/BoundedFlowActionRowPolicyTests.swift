import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class BoundedFlowActionRowPolicyTests: XCTestCase {
    func testEmptyStripPartitionsToNothing() {
        let split = BoundedFlowActionRowPolicy.partition(count: 0)
        XCTAssertEqual(split.inline, [])
        XCTAssertEqual(split.overflow, [])
    }

    func testWithinCapKeepsEverythingInline() {
        let split = BoundedFlowActionRowPolicy.partition(count: 6)
        XCTAssertEqual(split.inline, [0, 1, 2, 3, 4, 5])
        XCTAssertEqual(split.overflow, [])
    }

    func testNonPositiveCapKeepsEverythingInline() {
        let split = BoundedFlowActionRowPolicy.partition(
            count: 9, maxInline: 0
        )
        XCTAssertEqual(split.inline, Array(0 ..< 9))
        XCTAssertEqual(split.overflow, [])
    }

    func testOverflowCapsInlineAtSix() {
        // Android group switcher: 8 groups -> 6 inline,
        // overflow menu "More groups (2)".
        let split = BoundedFlowActionRowPolicy.partition(count: 8)
        XCTAssertEqual(split.inline, [0, 1, 2, 3, 4, 5])
        XCTAssertEqual(split.overflow, [6, 7])
        XCTAssertEqual(
            BoundedFlowOverflowKind.groups.label(overflowCount: 2),
            "More groups (2)"
        )
    }

    func testSelectedBeyondCapStaysInline() {
        // Android chat-log vector: All(0) pinned, selected 7.
        let split = BoundedFlowActionRowPolicy.partition(
            count: 9, selectedIndex: 7, pinnedIndices: [0], maxInline: 6
        )
        XCTAssertEqual(split.inline, [0, 1, 2, 3, 4, 7])
        XCTAssertEqual(split.overflow, [5, 6, 8])
    }

    func testBothPinnedAndSelectedBeyondCapStayInline() {
        // Android chat-log vector: selected 7, All pinned at 8.
        let split = BoundedFlowActionRowPolicy.partition(
            count: 9, selectedIndex: 7, pinnedIndices: [8], maxInline: 6
        )
        XCTAssertEqual(split.inline.count, 6)
        XCTAssertTrue(split.inline.contains(7))
        XCTAssertTrue(split.inline.contains(8))
        XCTAssertEqual(split.overflow, [4, 5, 6])
    }

    func testSelectedWinsWhenRequiredExceedsCap() {
        let split = BoundedFlowActionRowPolicy.partition(
            count: 9, selectedIndex: 8,
            pinnedIndices: [5, 6, 7], maxInline: 2
        )
        XCTAssertEqual(split.inline.count, 2)
        XCTAssertTrue(split.inline.contains(8))
    }

    func testInvalidIndicesAreIgnored() {
        let split = BoundedFlowActionRowPolicy.partition(
            count: 8, selectedIndex: 99,
            pinnedIndices: [-1, 42], maxInline: 6
        )
        XCTAssertEqual(split.inline, [0, 1, 2, 3, 4, 5])
        XCTAssertEqual(split.overflow, [6, 7])
    }

    func testItemsPartitionUsesSelectedAndPinnedFlags() {
        let items = (0 ..< 8).map { index in
            BoundedFlowActionItem(
                id: "g\(index)", title: "Guild \(index + 1)",
                isSelected: index == 7, isPinned: index == 0
            )
        }
        let split = BoundedFlowActionRowPolicy.partition(items: items)
        XCTAssertEqual(split.inline, [0, 1, 2, 3, 4, 7])
        XCTAssertEqual(split.overflow, [5, 6])
    }

    func testOverflowLabelsMatchAndroidStrings() {
        XCTAssertEqual(
            BoundedFlowOverflowKind.conversations.label(overflowCount: 3),
            "More conversations (3)"
        )
        XCTAssertEqual(
            BoundedFlowOverflowKind.logChannels.label(overflowCount: 1),
            "More log channels (1)"
        )
        XCTAssertEqual(
            BoundedFlowOverflowKind.groupThreads.label(overflowCount: 2),
            "More group threads (2)"
        )
        XCTAssertEqual(
            BoundedFlowOverflowKind.imThreads.label(overflowCount: 2),
            "More IM threads (2)"
        )
        XCTAssertNil(BoundedFlowOverflowKind.groups.label(overflowCount: 0))
    }

    func testOverflowLocalizationKeys() {
        // Session 1435 (G-698-1): every overflow kind maps
        // to its catalog key; zero overflow stays nil in
        // the localized label too.
        XCTAssertEqual(
            BoundedFlowOverflowKind.groups.localizationKey.rawValue,
            "shell.more.groups_count"
        )
        XCTAssertEqual(
            BoundedFlowOverflowKind.conversations.localizationKey.rawValue,
            "shell.more.conversations_count"
        )
        XCTAssertEqual(
            BoundedFlowOverflowKind.logChannels.localizationKey.rawValue,
            "shell.more.log_channels_count"
        )
        XCTAssertEqual(
            BoundedFlowOverflowKind.groupThreads.localizationKey.rawValue,
            "shell.more.group_threads_count"
        )
        XCTAssertEqual(
            BoundedFlowOverflowKind.imThreads.localizationKey.rawValue,
            "shell.more.im_threads_count"
        )
        XCTAssertNil(
            BoundedFlowOverflowKind.groups.label(
                overflowCount: 0, locale: Locale(identifier: "en")
            )
        )
    }

    func testAccessibilityLabelPreservedAndTrimmed() {
        let item = BoundedFlowActionItem(
            id: "a", title: "Very Long Group Name",
            accessibilityLabel: "  Very Long Group Name, 12 unread  "
        )
        XCTAssertEqual(item.accessibilityLabel, "Very Long Group Name, 12 unread")
        let fallback = BoundedFlowActionItem(
            id: "b", title: "Guild", accessibilityLabel: "   "
        )
        XCTAssertEqual(fallback.accessibilityLabel, "Guild")
    }

    func testBoundedStripHeightClampsDynamicType() {
        XCTAssertEqual(
            BoundedFlowActionRowPolicy.boundedStripHeight(dynamicTypeScale: 1),
            44
        )
        XCTAssertEqual(
            BoundedFlowActionRowPolicy.boundedStripHeight(dynamicTypeScale: 1.5),
            66
        )
        XCTAssertEqual(
            BoundedFlowActionRowPolicy.boundedStripHeight(dynamicTypeScale: 4),
            96
        )
        XCTAssertEqual(
            BoundedFlowActionRowPolicy.boundedStripHeight(dynamicTypeScale: .nan),
            44
        )
        XCTAssertEqual(
            BoundedFlowActionRowPolicy.boundedStripHeight(dynamicTypeScale: 0.5),
            44
        )
    }

    // Mirror cycle 1102: IM close sibling (2f76d674).
    func testImCloseIsSiblingWithSeparateIdentifiers() {
        let v = ImThreadCloseSiblingPolicy.verdict(
            threadId: "abc-123", isSelected: true,
            isOverflow: false
        )
        XCTAssertEqual(v.placement, .sibling)
        XCTAssertEqual(v.chipIdentifier, "im_thread_chip_abc-123")
        XCTAssertEqual(
            v.closeIdentifier, "im_thread_close_chip_abc-123"
        )
        XCTAssertEqual(v.closeMinTargetPt, 48)
        XCTAssertEqual(v.closeIconPt, 16)
        XCTAssertTrue(v.chipHasSelectedTrait)
        XCTAssertFalse(v.closeHasSelectedTrait)
        XCTAssertTrue(v.separateAccessibilityElements)
    }

    func testImCloseRoutingIsDisjoint() {
        XCTAssertEqual(
            ImThreadCloseSiblingPolicy.action(for: .chip),
            .switchThread
        )
        XCTAssertEqual(
            ImThreadCloseSiblingPolicy.action(for: .close),
            .closeThread
        )
    }

    func testImCloseOmittedInOverflow() {
        let v = ImThreadCloseSiblingPolicy.verdict(
            threadId: "abc", isSelected: false,
            isOverflow: true
        )
        XCTAssertEqual(v.placement, .omittedOverflow)
        XCTAssertEqual(v.chipIdentifier, "im_thread_chip_abc")
        XCTAssertNil(v.closeIdentifier)
        XCTAssertFalse(v.chipHasSelectedTrait)
    }

    func testImCloseOmittedForBlankAndNilUuid() {
        for bad in [nil, "", "   ",
                    "00000000-0000-0000-0000-000000000000",
                    "00000000000000000000000000000000"] {
            let v = ImThreadCloseSiblingPolicy.verdict(
                threadId: bad, isSelected: false,
                isOverflow: false
            )
            XCTAssertEqual(v.placement, .omittedMissingId)
            XCTAssertNil(v.chipIdentifier)
            XCTAssertNil(v.closeIdentifier)
        }
    }

    func testImCloseTrimsThreadId() {
        let v = ImThreadCloseSiblingPolicy.verdict(
            threadId: "  abc  ", isSelected: false,
            isOverflow: false
        )
        XCTAssertEqual(v.placement, .sibling)
        XCTAssertEqual(v.closeIdentifier, "im_thread_close_chip_abc")
    }
}
