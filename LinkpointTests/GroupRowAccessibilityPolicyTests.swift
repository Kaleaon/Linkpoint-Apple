import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class GroupRowAccessibilityPolicyTests: XCTestCase {
    func testIdentifierOnRowNotNameText1954() {
        let p = GroupRowAccessibilityPolicy.plan(
            groupId: "abc-123", groupName: "Builders",
            isTagActive: false)
        XCTAssertEqual(
            p.rowIdentifier, "group_chat_item_abc-123")
        XCTAssertEqual(
            p.androidTestTag, "group_name_abc-123")
        XCTAssertNil(p.nameTextIdentifier)
        XCTAssertTrue(p.combinesChildren)
        XCTAssertTrue(p.isButtonTrait)
        XCTAssertEqual(p.displayName, "Builders")
        XCTAssertEqual(p.nameWeight, .semibold)
        XCTAssertEqual(p.minRowHeightPt, 48)
    }

    func testBlankNameAndActiveTag1954() {
        let p = GroupRowAccessibilityPolicy.plan(
            groupId: "g1", groupName: "  ",
            isTagActive: true)
        XCTAssertEqual(p.displayName, "—")
        XCTAssertEqual(p.nameWeight, .bold)
    }

    func testBlankIdHasNoIdentifier1954() {
        let p = GroupRowAccessibilityPolicy.plan(
            groupId: " ", groupName: "X",
            isTagActive: false)
        XCTAssertNil(p.rowIdentifier)
        XCTAssertNil(p.androidTestTag)
    }
}
