import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class GroupInfoSheetModerationTests: XCTestCase {
    // MARK: - Group Identity Edit Power Gating

    func testGroupIdentityPowerBitMatchesSecondLifeSpec() {
        XCTAssertEqual(GroupAdminPowers.changeIdentity, 1 << 11)
        XCTAssertEqual(GroupMembership.changeIdentityPowerBit, 1 << 11)

        let groupId = UUID()
        let memberOnly = GroupMembership(
            id: groupId,
            name: "Builders",
            acceptNotices: true,
            powers: GroupAdminPowers.inviteMembers | GroupAdminPowers.ejectMembers,
            listInProfile: true
        )
        XCTAssertFalse(memberOnly.canEditGroupIdentity)
        XCTAssertFalse(memberOnly.canChangeIdentity)

        let officer = GroupMembership(
            id: groupId,
            name: "Builders",
            acceptNotices: true,
            powers: GroupMembership.changeIdentityPowerBit,
            listInProfile: true
        )
        XCTAssertTrue(officer.canEditGroupIdentity)
        XCTAssertTrue(officer.canChangeIdentity)
    }

    // MARK: - Group Info Edit Draft Validation

    func testGroupInfoEditValidationTrimsCharterAndEnforcesBounds() {
        let profile = GridSearchGroupResult(
            id: UUID(),
            name: "Builders",
            charter: "Welcome to Builders",
            memberCount: 42,
            openEnrollment: true,
            membershipFee: 50,
            showInList: true,
            allowPublish: true,
            maturePublish: false
        )
        var draft = GroupInfoEditDraft.fromProfile(profile)
        XCTAssertEqual(draft.charter, "Welcome to Builders")
        XCTAssertTrue(draft.openEnrollment)
        XCTAssertEqual(draft.membershipFee, 50)
        XCTAssertTrue(draft.showInList)
        XCTAssertTrue(draft.allowPublish)
        XCTAssertFalse(draft.maturePublish)

        draft.charter = "  Updated charter  \n"
        if case .valid(let normalized) = GroupInfoEditValidation.validate(draft) {
            XCTAssertEqual(normalized.charter, "Updated charter")
        } else {
            XCTFail("Expected valid draft")
        }

        var tooLong = draft
        tooLong.charter = String(repeating: "a", count: GroupInfoEditValidation.maxCharterLength + 1)
        if case .invalid = GroupInfoEditValidation.validate(tooLong) {
            // Expected
        } else {
            XCTFail("Charter longer than maxCharterLength must be rejected")
        }

        var negativeFee = draft
        negativeFee.membershipFee = -1
        if case .invalid = GroupInfoEditValidation.validate(negativeFee) {
            // Expected
        } else {
            XCTFail("Negative membership fee must be rejected")
        }

        var excessiveFee = draft
        excessiveFee.membershipFee = GroupInfoEditValidation.maxMembershipFee + 1
        if case .invalid = GroupInfoEditValidation.validate(excessiveFee) {
            // Expected
        } else {
            XCTFail("Excessive membership fee must be rejected")
        }
    }

    // MARK: - Receive Notices & List in Profile Independent Toggles

    @MainActor
    func testSetGroupAcceptNoticesAndListInProfileUpdateIndependently() {
        let store = SocialChatStore()
        let groupId = UUID()
        store.bindSession(gridKey: "test-grid", name: "Tester")
        store.applyGroupMemberships([
            GroupMembership(
                id: groupId,
                name: "Builders",
                acceptNotices: true,
                powers: 0,
                listInProfile: true
            ),
        ])

        store.applyMuteCapabilities(.allLive)

        var recordedCalls: [(UUID, Bool, Bool)] = []
        store.onSetGroupAcceptNotices = { id, acceptNotices, listInProfile in
            recordedCalls.append((id, acceptNotices, listInProfile))
            return true
        }

        // Disable notices only — listInProfile stays true.
        XCTAssertTrue(store.setGroupAcceptNotices(groupId: groupId, acceptNotices: false))
        XCTAssertEqual(recordedCalls.count, 1)
        XCTAssertEqual(recordedCalls[0].0, groupId)
        XCTAssertFalse(recordedCalls[0].1)
        XCTAssertTrue(recordedCalls[0].2)
        XCTAssertEqual(store.membership(for: groupId)?.acceptNotices, false)
        XCTAssertEqual(store.membership(for: groupId)?.listInProfile, true)

        // Disable listInProfile only — acceptNotices stays false.
        XCTAssertTrue(store.setGroupListInProfile(groupId: groupId, listInProfile: false))
        XCTAssertEqual(recordedCalls.count, 2)
        XCTAssertFalse(recordedCalls[1].1)
        XCTAssertFalse(recordedCalls[1].2)
        XCTAssertEqual(store.membership(for: groupId)?.acceptNotices, false)
        XCTAssertEqual(store.membership(for: groupId)?.listInProfile, false)

        // Unsupported bridge returns false and preserves state.
        store.onSetGroupAcceptNotices = nil
        XCTAssertFalse(store.setGroupListInProfile(groupId: groupId, listInProfile: true))
        XCTAssertEqual(store.membership(for: groupId)?.listInProfile, false)
    }

    // MARK: - Group Titles & ownTitles Resolution

    @MainActor
    func testActiveGroupTitleResolvesFromOwnTitlesThenSelectedChoiceThenProfile() {
        let store = SocialChatStore()
        let groupId = UUID()
        let roleA = UUID()
        let roleB = UUID()
        store.bindSession(gridKey: "test-grid", name: "Tester")

        XCTAssertNil(store.activeGroupTitle(for: groupId))

        store.applyGroupProfile(
            GridSearchGroupResult(
                id: groupId,
                name: "Builders",
                memberTitle: "Member"
            )
        )
        XCTAssertEqual(store.activeGroupTitle(for: groupId), "Member")

        store.applyGroupTitles(
            [
                GroupTitleChoiceRow(groupId: groupId, roleId: roleA, title: "Member", isSelected: false),
                GroupTitleChoiceRow(groupId: groupId, roleId: roleB, title: "Officer", isSelected: true),
            ],
            for: groupId
        )
        XCTAssertEqual(store.activeGroupTitle(for: groupId), "Officer")

        store.applyGroupOwnTitles([groupId: "Lead Architect"])
        XCTAssertEqual(store.activeGroupTitle(for: groupId), "Lead Architect")

        store.applyGroupMemberships([
            GroupMembership(id: groupId, name: "Builders", acceptNotices: true, powers: 0),
        ])

        // Setting active title updates both groupOwnTitlesByGroup and groupTitlesByGroup.
        var sentRoleId: UUID?
        store.onSetActiveGroupTitle = { _, roleId, completion in
            sentRoleId = roleId
            completion(.success(()))
        }
        var outcome: GroupAdminActionOutcome?
        store.setActiveGroupTitle(groupId: groupId, roleId: roleA) { outcome = $0 }
        XCTAssertEqual(sentRoleId, roleA)
        if case .succeeded = outcome {
            // Expected
        } else {
            XCTFail("Expected .succeeded, got \(String(describing: outcome))")
        }
        XCTAssertEqual(store.activeGroupTitle(for: groupId), "Member")
        XCTAssertEqual(store.groupTitlesByGroup[groupId]?.first(where: \.isSelected)?.roleId, roleA)

        // Nil handler degrades gracefully to .unsupported.
        store.onSetActiveGroupTitle = nil
        var unsupportedOutcome: GroupAdminActionOutcome?
        store.setActiveGroupTitle(groupId: groupId, roleId: roleB) { unsupportedOutcome = $0 }
        if case .unsupported = unsupportedOutcome {
            // Expected
        } else {
            XCTFail("Expected .unsupported, got \(String(describing: unsupportedOutcome))")
        }
    }

    // MARK: - UpdateGroupInfo Gating & Fallback

    @MainActor
    func testUpdateGroupInfoEnforcesSessionPowerValidationAndCapability() {
        let store = SocialChatStore()
        let groupId = UUID()
        let draft = GroupInfoEditDraft(
            charter: "New charter",
            openEnrollment: true,
            membershipFee: 25
        )

        // Offline session -> .offline
        var outcome: GroupAdminActionOutcome?
        store.updateGroupInfo(groupId: groupId, draft: draft) { outcome = $0 }
        if case .offline = outcome {
            // Expected
        } else {
            XCTFail("Expected .offline, got \(String(describing: outcome))")
        }

        // Active session without changeIdentity power -> .unauthorized
        store.bindSession(gridKey: "test-grid", name: "Tester")
        store.applyGroupMemberships([
            GroupMembership(id: groupId, name: "Builders", acceptNotices: true, powers: 0),
        ])
        store.updateGroupInfo(groupId: groupId, draft: draft) { outcome = $0 }
        if case .unauthorized = outcome {
            // Expected
        } else {
            XCTFail("Expected .unauthorized, got \(String(describing: outcome))")
        }

        // Grant changeIdentity power, test invalid input -> .invalidInput
        store.applyGroupMemberships([
            GroupMembership(
                id: groupId,
                name: "Builders",
                acceptNotices: true,
                powers: GroupMembership.changeIdentityPowerBit
            ),
        ])
        var badDraft = draft
        badDraft.membershipFee = -10
        store.updateGroupInfo(groupId: groupId, draft: badDraft) { outcome = $0 }
        if case .invalidInput = outcome {
            // Expected
        } else {
            XCTFail("Expected .invalidInput, got \(String(describing: outcome))")
        }

        // Valid draft with nil handler -> .unsupported
        store.onUpdateGroupInfo = nil
        store.updateGroupInfo(groupId: groupId, draft: draft) { outcome = $0 }
        if case .unsupported = outcome {
            // Expected
        } else {
            XCTFail("Expected .unsupported, got \(String(describing: outcome))")
        }

        // Valid draft with handler -> .succeeded and updates local profile
        store.applyGroupProfile(GridSearchGroupResult(id: groupId, name: "Builders"))
        var receivedDraft: GroupInfoEditDraft?
        store.onUpdateGroupInfo = { _, updated, completion in
            receivedDraft = updated
            completion(.success(()))
        }
        store.updateGroupInfo(groupId: groupId, draft: draft) { outcome = $0 }
        if case .succeeded = outcome {
            // Expected
        } else {
            XCTFail("Expected .succeeded, got \(String(describing: outcome))")
        }
        XCTAssertEqual(receivedDraft?.charter, "New charter")
        XCTAssertEqual(store.groupProfilesByGroup[groupId]?.charter, "New charter")
        XCTAssertEqual(store.groupProfilesByGroup[groupId]?.openEnrollment, true)
        XCTAssertEqual(store.groupProfilesByGroup[groupId]?.membershipFee, 25)
    }

    // MARK: - Per-Tab Error States & Clearing on Retry

    @MainActor
    func testPerTabErrorsPopulateOnFailureAndClearOnApply() {
        let store = SocialChatStore()
        let groupId = UUID()
        store.bindSession(gridKey: "test-grid", name: "Tester")

        store.onRequestGroupMembers = nil
        store.refreshGroupMembers(groupId: groupId)
        XCTAssertNotNil(store.groupMembersErrorByGroup[groupId])

        store.applyGroupMembers(
            [GroupMemberRow(id: UUID(), groupId: groupId, name: "Test Resident")],
            for: groupId,
            append: false
        )
        XCTAssertNil(store.groupMembersErrorByGroup[groupId])

        store.onRequestGroupRoles = nil
        store.refreshGroupRoles(groupId: groupId)
        XCTAssertNotNil(store.groupRolesErrorByGroup[groupId])

        store.applyGroupRoles(
            [GroupRoleRow(id: UUID(), groupId: groupId, name: "Everyone", title: "Member", description: "", powers: 0, memberCount: 1)],
            for: groupId
        )
        XCTAssertNil(store.groupRolesErrorByGroup[groupId])
    }

    // MARK: - LinkpointBaseCapabilities Selector Probing

    func testCapabilitiesProbeDetectsPinnedLinkpointBaseGroupSelectors() {
        let supportedSelectors: Set<String> = [
            "requestGroupMembersGroupId:completionHandler:",
            "setGroupTitleRoleGroupId:roleId:",
            "inviteToGroupGroupId:inviteeId:roleId:",
            "ejectGroupMemberGroupId:memberId:",
            "setGroupRoleMembershipGroupId:roleId:memberId:add:",
            "updateGroupInfoGroupId:charter:showInList:insigniaId:membershipFee:openEnrollment:allowPublish:maturePublish:",
        ]
        let caps = LinkpointBaseCapabilities.probe(
            sessionRespondsTo: { supportedSelectors.contains($0) },
            groupInfoRespondsTo: { _ in false }
        )
        XCTAssertTrue(caps.groupMembers)
        XCTAssertTrue(caps.groupTitles)
        XCTAssertTrue(caps.groupInvites)
        XCTAssertTrue(caps.groupEject)
        XCTAssertTrue(caps.groupRoleMutations)
        XCTAssertTrue(caps.groupInfoUpdate)

        let emptyCaps = LinkpointBaseCapabilities.probe(
            sessionRespondsTo: { _ in false },
            groupInfoRespondsTo: { _ in false }
        )
        XCTAssertFalse(emptyCaps.groupMembers)
        XCTAssertFalse(emptyCaps.groupTitles)
        XCTAssertFalse(emptyCaps.groupInvites)
        XCTAssertFalse(emptyCaps.groupEject)
        XCTAssertFalse(emptyCaps.groupRoleMutations)
        XCTAssertFalse(emptyCaps.groupInfoUpdate)
    }
}
