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

    func testNilUuidGroupHasNoIdentifier1958() {
        for nilId in [
            "00000000-0000-0000-0000-000000000000",
            " 00000000-0000-0000-0000-000000000000 ",
        ] {
            let p = GroupRowAccessibilityPolicy.plan(
                groupId: nilId, groupName: "X",
                isTagActive: false)
            XCTAssertNil(p.rowIdentifier)
            XCTAssertNil(p.androidTestTag)
        }
        XCTAssertNil(
            GroupRowAccessibilityPolicy.identifier(
                prefix: "group_active_tag_badge",
                groupId:
                    "00000000-0000-0000-0000-000000000000"))
    }

    func testPartiallyZeroUuidKeepsIdentifier1958() {
        XCTAssertEqual(
            GroupRowAccessibilityPolicy.identifier(
                prefix: "group_row",
                groupId:
                    "00000000-0000-0000-0000-000000000001"),
            "group_row_00000000-0000-0000-0000-000000000001")
        let p = GroupRowAccessibilityPolicy.plan(
            groupId: "123E4567-E89B-12D3-A456-426614174000",
            groupName: "X", isTagActive: false)
        XCTAssertEqual(
            p.rowIdentifier,
            "group_chat_item_123E4567-E89B-12D3-A456-426614174000")
    }

    func testBlankPrefixOrIdHasNoIdentifier1958() {
        XCTAssertNil(
            GroupRowAccessibilityPolicy.identifier(
                prefix: " ", groupId: "g1"))
        XCTAssertNil(
            GroupRowAccessibilityPolicy.identifier(
                prefix: "group_row", groupId: " "))
    }

    func testThreadAndNoticePrefixesNilUuid1067() {
        let nilId =
            "00000000-0000-0000-0000-000000000000"
        for prefix in [
            "group_thread_switcher",
            "group_notice_summary",
            "group_notice_card",
            "notice_save_calendar",
            "notice_remind_me",
            "notice_notifications_denied",
            "notice_notifications_settings",
            "notice_export_ics",
            "notice_accept_attachment",
            "notice_decline_attachment",
        ] {
            XCTAssertNil(
                GroupRowAccessibilityPolicy.identifier(
                    prefix: prefix, groupId: nilId),
                prefix)
            XCTAssertEqual(
                GroupRowAccessibilityPolicy.identifier(
                    prefix: prefix, groupId: "abc-123"),
                "\(prefix)_abc-123", prefix)
        }
    }

    func testParticipantPrefixesNilUuid1959() {
        let nilId =
            "00000000-0000-0000-0000-000000000000"
        for prefix in [
            "group_session_participant_personal_mute",
            "group_roster_eject",
            "group_session_participant_mod_menu",
        ] {
            XCTAssertNil(
                GroupRowAccessibilityPolicy.identifier(
                    prefix: prefix, groupId: nilId),
                prefix)
            XCTAssertEqual(
                GroupRowAccessibilityPolicy.identifier(
                    prefix: prefix, groupId: "abc-123"),
                "\(prefix)_abc-123", prefix)
        }
    }

    func testPersonIdentifierNilUuid1962() {
        let nilId =
            "00000000-0000-0000-0000-000000000000"
        for prefix in [
            "voice_mixer_call_resident",
            "recent_im_button",
            "recent_profile_button",
            "recent_person_row",
            "friend_call_button",
            "friend_im_button",
            "friend_row",
            "friend_permissions_strip",
            "friend_perm_given_see_online",
            "nearby_call_button",
            "nearby_im_button",
            "nearby_row",
        ] {
            XCTAssertNil(
                GroupRowAccessibilityPolicy.personIdentifier(
                    prefix: prefix, personId: nilId),
                prefix)
            XCTAssertNil(
                GroupRowAccessibilityPolicy.personIdentifier(
                    prefix: prefix,
                    personId: nilId.uppercased()),
                prefix)
            XCTAssertEqual(
                GroupRowAccessibilityPolicy.personIdentifier(
                    prefix: prefix, personId: "abc-123"),
                "\(prefix)_abc-123", prefix)
        }
        // Partially-zero UUIDs are real ids (Android
        // PersonIdTestTagTest, c3d7e83a).
        XCTAssertEqual(
            GroupRowAccessibilityPolicy.personIdentifier(
                prefix: "friend_row",
                personId:
                    "00000000-0000-0000-0000-000000000001"),
            "friend_row_"
                + "00000000-0000-0000-0000-000000000001")
        XCTAssertEqual(
            GroupRowAccessibilityPolicy.personIdentifier(
                prefix: "friend_row",
                personId:
                    "00000000-0000-0001-0000-000000000000"),
            "friend_row_"
                + "00000000-0000-0001-0000-000000000000")
    }
}
