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

    func testContactMuteExperienceIdentifierNilUuid1070() {
        let nilId =
            "00000000-0000-0000-0000-000000000000"
        // Contact directory ids are composed
        // friend-/local- strings (merger lowercases).
        for prefix in [
            "contact_edit", "contact_delete",
            "contact_profile", "contact_message",
            "contact_sets", "contact_alias",
            "contact_slurl", "contact_row",
        ] {
            XCTAssertNil(
                GroupRowAccessibilityPolicy.contactIdentifier(
                    prefix: prefix,
                    entryId: "friend-\(nilId)"), prefix)
            XCTAssertNil(
                GroupRowAccessibilityPolicy.contactIdentifier(
                    prefix: prefix,
                    entryId: "local-\(nilId)"), prefix)
            XCTAssertEqual(
                GroupRowAccessibilityPolicy.contactIdentifier(
                    prefix: prefix,
                    entryId: "friend-abc-123"),
                "\(prefix)_friend-abc-123", prefix)
            XCTAssertEqual(
                GroupRowAccessibilityPolicy.contactIdentifier(
                    prefix: prefix,
                    entryId: "local-abc-123"),
                "\(prefix)_local-abc-123", prefix)
        }
        // Partially-zero composed ids are real.
        XCTAssertEqual(
            GroupRowAccessibilityPolicy.contactIdentifier(
                prefix: "contact_row",
                entryId:
                    "friend-00000000-0000-0000-0000-000000000001"),
            "contact_row_friend-"
                + "00000000-0000-0000-0000-000000000001")
        // Mute flag composition keeps channel segment.
        XCTAssertNil(
            GroupRowAccessibilityPolicy.personIdentifier(
                prefix: "mute_flag_text",
                personId: nilId.uppercased()))
        XCTAssertEqual(
            GroupRowAccessibilityPolicy.personIdentifier(
                prefix: "mute_flag_text",
                personId: "abc-123"),
            "mute_flag_text_abc-123")
        // Experience entity spelling, lowercased id.
        XCTAssertNil(
            GroupRowAccessibilityPolicy.entityIdentifier(
                prefix: "experience_row",
                entityId: nilId))
        XCTAssertEqual(
            GroupRowAccessibilityPolicy.entityIdentifier(
                prefix: "experience_row",
                entityId: "abc-123"),
            "experience_row_abc-123")
    }

    func testResidentSocialIdentifierNilUuid1071() {
        let nilId =
            "00000000-0000-0000-0000-000000000000"
        // Resident social actions: permission
        // switches, social menu + permissions
        // entry, quick permission switches.
        // uuidString is uppercase on iOS.
        for prefix in [
            "social_perm_online", "social_perm_map",
            "social_perm_modify",
            "resident_social_menu_permissions",
            "resident_social_menu",
            "quick_perm_online", "quick_perm_map",
            "quick_perm_modify",
        ] {
            XCTAssertNil(
                GroupRowAccessibilityPolicy
                    .personIdentifier(
                        prefix: prefix,
                        personId: nilId.uppercased()),
                prefix)
            XCTAssertNil(
                GroupRowAccessibilityPolicy
                    .personIdentifier(
                        prefix: prefix,
                        personId: nilId), prefix)
            XCTAssertEqual(
                GroupRowAccessibilityPolicy
                    .personIdentifier(
                        prefix: prefix,
                        personId: "ABC-123"),
                "\(prefix)_ABC-123", prefix)
        }
        // Partially-zero resident ids are real.
        XCTAssertEqual(
            GroupRowAccessibilityPolicy.personIdentifier(
                prefix: "resident_social_menu",
                personId:
                    "00000000-0000-0000-0000-000000000001"),
            "resident_social_menu_"
                + "00000000-0000-0000-0000-000000000001")
        XCTAssertNil(
            GroupRowAccessibilityPolicy.personIdentifier(
                prefix: "resident_social_menu",
                personId: "  "))
    }

    func testMessagesIdentifierNilUuid1073() {
        let nilId =
            "00000000-0000-0000-0000-000000000000"
        for prefix in [
            "conference_invite_join",
            "conference_invite_dismiss",
            "conference_thread_row",
            "im_thread_row",
            "im_thread_switcher",
            "conference_set_chip",
        ] {
            XCTAssertNil(
                GroupRowAccessibilityPolicy
                    .entityIdentifier(
                        prefix: prefix,
                        entityId: nilId.uppercased()),
                prefix)
            XCTAssertNil(
                GroupRowAccessibilityPolicy
                    .entityIdentifier(
                        prefix: prefix,
                        entityId: nilId), prefix)
            XCTAssertEqual(
                GroupRowAccessibilityPolicy
                    .entityIdentifier(
                        prefix: prefix,
                        entityId: "ABC-123"),
                "\(prefix)_ABC-123", prefix)
        }
        XCTAssertNil(
            GroupRowAccessibilityPolicy
                .personIdentifier(
                    prefix: "conference_friend_row",
                    personId: nilId.uppercased()))
        XCTAssertEqual(
            GroupRowAccessibilityPolicy
                .personIdentifier(
                    prefix: "conference_friend_row",
                    personId: "ABC-123"),
            "conference_friend_row_ABC-123")
        XCTAssertEqual(
            GroupRowAccessibilityPolicy
                .entityIdentifier(
                    prefix: "im_thread_row",
                    entityId:
                        "00000000-0000-0000-0000-000000000001"),
            "im_thread_row_"
                + "00000000-0000-0000-0000-000000000001")
        XCTAssertNil(
            GroupRowAccessibilityPolicy
                .personIdentifier(
                    prefix: "friend_set_badge",
                    personId: nilId.uppercased(),
                    suffix: "set-1"))
        XCTAssertNil(
            GroupRowAccessibilityPolicy
                .personIdentifier(
                    prefix: "radar_set_badge",
                    personId: nilId, suffix: "set-1"))
        XCTAssertEqual(
            GroupRowAccessibilityPolicy
                .personIdentifier(
                    prefix: "friend_set_badge",
                    personId: "ABC-123",
                    suffix: "set-1"),
            "friend_set_badge_ABC-123_set-1")
        XCTAssertNil(
            GroupRowAccessibilityPolicy
                .personIdentifier(
                    prefix: "friend_set_badge",
                    personId: "ABC-123", suffix: "  "))
    }

    func testContactSetIdentifierNilUuid1968() {
        let nilId = "00000000-0000-0000-0000-000000000000"
        for prefix in [
            "contact_set_chip",
            "contact_set_active_header",
            "resident_set_toggle",
        ] {
            XCTAssertNil(
                GroupRowAccessibilityPolicy
                    .entityIdentifier(
                        prefix: prefix,
                        entityId: nilId.uppercased()))
            XCTAssertNil(
                GroupRowAccessibilityPolicy
                    .entityIdentifier(
                        prefix: prefix, entityId: nilId))
            XCTAssertEqual(
                GroupRowAccessibilityPolicy
                    .entityIdentifier(
                        prefix: prefix,
                        entityId: "ABC-123"),
                "\(prefix)_ABC-123")
        }
        XCTAssertEqual(
            GroupRowAccessibilityPolicy
                .entityIdentifier(
                    prefix: "contact_set_chip",
                    entityId:
                        "00000000-0000-0000-0000-000000000001"),
            "contact_set_chip_"
                + "00000000-0000-0000-0000-000000000001")
    }

    // Mirror cycle 1076: GroupInfoHubView person-id
    // surfaces (Android fb3441a0 principle).
    func testGroupInfoPersonIdentifiers1076() {
        let nilId = "00000000-0000-0000-0000-000000000000"
        let real = "123E4567-E89B-12D3-A456-426614174000"
        for prefix in [
            "group_info_member_row",
            "group_info_unban",
            "group_info_ban_row",
            "group_batch_invite_candidate",
        ] {
            XCTAssertNil(
                GroupRowAccessibilityPolicy
                    .personIdentifier(
                        prefix: prefix, personId: nilId),
                prefix)
            XCTAssertEqual(
                GroupRowAccessibilityPolicy
                    .personIdentifier(
                        prefix: prefix, personId: real),
                "\(prefix)_\(real)", prefix)
            XCTAssertEqual(
                GroupRowAccessibilityPolicy
                    .personIdentifier(
                        prefix: prefix,
                        personId:
                            "00000000-0000-0000-0000-000000000001"),
                "\(prefix)_"
                    + "00000000-0000-0000-0000-000000000001",
                prefix)
        }
    }

    // Session 1971: group-owned parcel surfaces.
    func testGroupParcelIdentifiers1971() {
        let nilId = "00000000-0000-0000-0000-000000000000"
        let real = "123E4567-E89B-12D3-A456-426614174000"
        let composite = real + "|Sim|256|256|Parcel"
        for prefix in [
            "group_info_parcel_map",
            "group_info_parcel_teleport",
            "group_info_parcel_row",
        ] {
            XCTAssertNil(
                GroupRowAccessibilityPolicy
                    .entityIdentifier(
                        prefix: prefix, entityId: nilId),
                prefix)
            XCTAssertNil(
                GroupRowAccessibilityPolicy
                    .entityIdentifier(
                        prefix: prefix, entityId: "  "),
                prefix)
            XCTAssertEqual(
                GroupRowAccessibilityPolicy
                    .entityIdentifier(
                        prefix: prefix, entityId: real),
                "\(prefix)_\(real)", prefix)
            XCTAssertEqual(
                GroupRowAccessibilityPolicy
                    .entityIdentifier(
                        prefix: prefix,
                        entityId: composite),
                "\(prefix)_\(composite)", prefix)
        }
    }

    // Session 1972: Android 00f13465 nil-string
    // contact ids + composite badge arm.
    func testContactCompositeIdentifier1972() {
        let nilId = "00000000-0000-0000-0000-000000000000"
        let real = "123e4567-e89b-12d3-a456-426614174000"
        typealias P = GroupRowAccessibilityPolicy
        // Nil/blank contact omits the whole tag,
        // suffix included, in every id spelling.
        for entry in [nilId, "friend-" + nilId,
                      "local-" + nilId.uppercased(),
                      "", "  "] {
            XCTAssertNil(P.contactIdentifier(
                prefix: "contact_set_badge",
                entryId: entry, suffix: "set-1"), entry)
        }
        // Real entries keep the exact composite,
        // composition and legacy keys included.
        XCTAssertEqual(P.contactIdentifier(
            prefix: "contact_set_badge",
            entryId: "friend-" + real, suffix: "set-1"),
            "contact_set_badge_friend-" + real + "_set-1")
        XCTAssertEqual(P.contactIdentifier(
            prefix: "contact_set_badge",
            entryId: real, suffix: "set-1"),
            "contact_set_badge_" + real + "_set-1")
        XCTAssertEqual(P.contactIdentifier(
            prefix: "contact_set_badge",
            entryId: "legacy-key", suffix: "set-1"),
            "contact_set_badge_legacy-key_set-1")
        // Blank suffix: nil, no trailing underscore.
        XCTAssertNil(P.contactIdentifier(
            prefix: "contact_set_badge",
            entryId: real, suffix: "  "))
    }

    // Session 1973 (iOS): radar resident identifiers
    // route through personIdentifier; a nil/blank
    // resident id omits every radar identifier,
    // composite action prefixes included, while
    // real and partially-zero ids keep theirs exact.
    func testRadarResidentIdentifiers1973() {
        typealias P = GroupRowAccessibilityPolicy
        let nilId = "00000000-0000-0000-0000-000000000000"
        let real = "123E4567-E89B-12D3-A456-426614174000"
        let prefixes = [
            "radar_resident_age_badge",
            "radar_resident_row",
            "radar_avatar_action_pay",
            "radar_moderation_toggle",
            "radar_mod_mute",
            "radar_mod_unsupported_notice",
        ]
        for prefix in prefixes {
            XCTAssertNil(P.personIdentifier(
                prefix: prefix, personId: nilId), prefix)
            XCTAssertNil(P.personIdentifier(
                prefix: prefix,
                personId: nilId.uppercased()), prefix)
            XCTAssertNil(P.personIdentifier(
                prefix: prefix, personId: "  "), prefix)
            XCTAssertEqual(P.personIdentifier(
                prefix: prefix, personId: real),
                "\(prefix)_\(real)", prefix)
            XCTAssertEqual(P.personIdentifier(
                prefix: prefix,
                personId:
                    "00000000-0000-0000-0000-000000000001"),
                "\(prefix)_"
                    + "00000000-0000-0000-0000-000000000001",
                prefix)
        }
    }
}
