import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Cycle 444 staged tests: PR68 first-migration residual only.
/// Budget maths is asserted in cycle 428's SafeListRow tests;
/// the original-case pins here are checked against that policy
/// at landing.
final class NarrowRowMigrationPolicyTests: XCTestCase {
    typealias P = NarrowRowMigrationPolicy

    func testAllSurfacesTruncateTailWithPinnedLineLimits() {
        let limits: [P.Surface: (Int, Int)] = [
            .chatIm: (1, 1), .chatGroup: (1, 1),
            .peopleFriend: (1, 1), .peopleRadar: (1, 2),
            .moreContact: (1, 2), .moreBlocked: (1, 1),
            .infoObject: (1, 2),
        ]
        XCTAssertEqual(P.Surface.allCases.count, 7)
        for surface in P.Surface.allCases {
            let spec = P.spec(for: surface)
            XCTAssertTrue(spec.truncatesTail)
            XCTAssertEqual(spec.headlineLineLimit, limits[surface]?.0)
            XCTAssertEqual(spec.supportingLineLimit, limits[surface]?.1)
        }
    }

    func testWideActionRowsMoveToBottomScroll() {
        XCTAssertEqual(P.spec(for: .peopleFriend).actionPlacement,
                       .bottomScroll(leadingInset: 32, trailingInset: 12,
                                     bottomInset: 0, spacing: 0))
        XCTAssertEqual(P.spec(for: .peopleRadar).actionPlacement,
                       .bottomScroll(leadingInset: 8, trailingInset: 8,
                                     bottomInset: 2, spacing: 0))
        XCTAssertEqual(P.spec(for: .infoObject).actionPlacement,
                       .bottomScroll(leadingInset: 16, trailingInset: 16,
                                     bottomInset: 8, spacing: 8))
        for surface in [P.Surface.chatIm, .chatGroup,
                        .moreContact, .moreBlocked] {
            XCTAssertEqual(P.spec(for: surface).actionPlacement, .trailing)
        }
        XCTAssertEqual(P.objectActionMinTarget, 48)
    }

    func testConditionalTrailingSlots() {
        XCTAssertTrue(P.chatImTrailingPresent(otherKnown: true,
                                              otherIsSelf: false))
        XCTAssertFalse(P.chatImTrailingPresent(otherKnown: true,
                                               otherIsSelf: true))
        XCTAssertFalse(P.chatImTrailingPresent(otherKnown: false,
                                               otherIsSelf: false))
        XCTAssertFalse(P.chatGroupTrailingPresent(noticeCount: 0,
                                                  isActive: false))
        XCTAssertTrue(P.chatGroupTrailingPresent(noticeCount: 1,
                                                 isActive: false))
        XCTAssertTrue(P.chatGroupTrailingPresent(noticeCount: 0,
                                                 isActive: true))
    }

    func testLabels() {
        XCTAssertEqual(P.chatImHeadline(name: "Ada", blocked: true),
                       "Ada · Blocked")
        XCTAssertEqual(P.chatImHeadline(name: "Ada", blocked: false), "Ada")
        XCTAssertNil(P.noticeBadgeLabel(count: 0))
        XCTAssertEqual(P.noticeBadgeLabel(count: 1), "1 notice")
        XCTAssertEqual(P.noticeBadgeLabel(count: 3), "3 notices")
        XCTAssertEqual(P.liveBadgeLabel(isActive: true), "Live")
        XCTAssertNil(P.liveBadgeLabel(isActive: false))
        XCTAssertEqual(P.displayName(nil), "—")
        XCTAssertEqual(P.displayName("  "), "—")
        XCTAssertEqual(P.displayName("Ada"), "Ada")
    }

    func testContactSupportingAndObjectLabels() {
        XCTAssertEqual(P.contactSupporting(note: "", linkLabels: []),
                       "No note or links")
        XCTAssertEqual(P.contactSupporting(note: "hi", linkLabels: []), "hi")
        XCTAssertEqual(P.contactSupporting(note: "",
                                           linkLabels: ["web", "blog"]),
                       "web, blog")
        XCTAssertEqual(P.contactSupporting(note: "hi",
                                           linkLabels: ["web"]),
                       "hi · web")
        XCTAssertEqual(P.objectActionLabel(custom: nil, fallback: "Touch"),
                       "Touch")
        XCTAssertEqual(P.objectActionLabel(custom: " ", fallback: "Sit"),
                       "Sit")
        XCTAssertEqual(P.objectActionLabel(custom: "Push", fallback: "Touch"),
                       "Push")
        XCTAssertEqual(P.radarContainerAlpha(isSelected: true), 0.45)
        XCTAssertEqual(P.radarContainerAlpha(isSelected: false), 0)
    }

    func testIdentifierPrefixesPreserved() {
        XCTAssertEqual(P.spec(for: .chatGroup).identifierPrefixes,
                       ["group_chat_item_"])
        XCTAssertEqual(P.spec(for: .peopleFriend).identifierPrefixes.count, 4)
        XCTAssertEqual(P.spec(for: .peopleRadar).identifierPrefixes,
                       ["radar_row_", "radar_row_tp_", "radar_block_"])
        XCTAssertEqual(P.spec(for: .infoObject).identifierPrefixes,
                       ["objects_row_", "objects_touch_",
                        "objects_stand_", "objects_sit_"])
    }

    func testOriginalLayoutCasePins() {
        let issue46 = P.issue46Cases()
        XCTAssertEqual(issue46.count, 4)
        XCTAssertTrue(issue46.allSatisfy {
            $0.rowWidth == 360 && $0.contentBudget == 0
                && $0.minRowHeight == 56
        })
        XCTAssertEqual(P.extremeNarrowWidths,
                       [0, 8, 16, 32, 48, 120, 200, 240, 320, 411])
        XCTAssertEqual(P.extremeDensities, [1.0, 2.625, 3.0])
        XCTAssertEqual(P.unboundedCase.rowWidth, 300)
        XCTAssertEqual(P.unboundedCase.minRowHeight, 68)
        XCTAssertEqual(P.tightHeightCase.minRowHeight, 40)
        XCTAssertEqual(P.normalWidthCase.contentBudget, 240)
        XCTAssertEqual(P.normalPlacements.leading, 16)
        XCTAssertEqual(P.normalPlacements.content, 52)
        XCTAssertEqual(P.normalPlacements.trailing, 304)
    }

    func testOriginalNarrowScanFlagsOnlyRowInTrailing() {
        let bad = "ListItem(\n trailingContent = { Row { } }\n)\n"
        let okTrailing = "ListItem(trailingContent = { Text(\"x\") })\n"
        let safe = "SafeListRow(trailingContent = { Row { } })\n"
        XCTAssertEqual(
            P.rowInTrailingViolations(sources: [("A.kt", bad)]), ["A.kt:1"]
        )
        XCTAssertEqual(
            P.rowInTrailingViolations(sources: [("A.kt", okTrailing)]), []
        )
        XCTAssertEqual(
            P.rowInTrailingViolations(sources: [("A.kt", safe)]), []
        )
        // Nested parens inside the block do not end it early.
        let nested = "x\nListItem(a = f(1), trailingContent = { Row() })\n"
        XCTAssertEqual(
            P.rowInTrailingViolations(sources: [("B.kt", nested)]), ["B.kt:2"]
        )
    }
}
