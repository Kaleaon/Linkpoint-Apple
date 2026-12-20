import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class GroupInfoAdminHubTests: XCTestCase {
    // MARK: - Power-Bit Constants & GroupMembership Gating

    func testGroupAdminPowerBitConstantsMatchSecondLifeSpec() {
        XCTAssertEqual(GroupAdminPowers.inviteMembers, 1 << 1)
        XCTAssertEqual(GroupAdminPowers.ejectMembers, 1 << 2)
        XCTAssertEqual(GroupAdminPowers.memberOptions, 1 << 3)
        XCTAssertEqual(GroupAdminPowers.createRoles, 1 << 4)
        XCTAssertEqual(GroupAdminPowers.deleteRoles, 1 << 5)
        XCTAssertEqual(GroupAdminPowers.changeRoleProperties, 1 << 6)
        XCTAssertEqual(GroupAdminPowers.assignLimitedRoles, 1 << 7)
        XCTAssertEqual(GroupAdminPowers.assignAnyRole, 1 << 8)
        XCTAssertEqual(GroupAdminPowers.removeFromRoles, 1 << 9)
        XCTAssertEqual(GroupAdminPowers.changeRoleAbilities, 1 << 10)
        XCTAssertEqual(GroupAdminPowers.changeIdentity, 1 << 11)
        XCTAssertEqual(GroupAdminPowers.sendNotices, 1 << 42)
        XCTAssertEqual(GroupAdminPowers.receiveNotices, 1 << 43)
        XCTAssertEqual(GroupAdminPowers.banMembers, 1 << 51)
    }

    func testGroupMembershipPowerHelpersGateEachBitIndependently() {
        let groupId = UUID()
        let memberOnly = GroupMembership(id: groupId, name: "Builders", acceptNotices: true, powers: 0)
        XCTAssertFalse(memberOnly.canInviteMembers)
        XCTAssertFalse(memberOnly.canEjectMembers)
        XCTAssertFalse(memberOnly.canBanMembers)
        XCTAssertFalse(memberOnly.canCreateRoles)
        XCTAssertFalse(memberOnly.canDeleteRoles)
        XCTAssertFalse(memberOnly.canChangeRoleProperties)
        XCTAssertFalse(memberOnly.canAssignLimitedRoles)
        XCTAssertFalse(memberOnly.canAssignAnyRole)
        XCTAssertFalse(memberOnly.canAssignRoles)
        XCTAssertFalse(memberOnly.canRemoveFromRoles)
        XCTAssertFalse(memberOnly.canChangeRoleAbilities)
        XCTAssertFalse(memberOnly.canManageRoles)
        XCTAssertFalse(memberOnly.canModifyMemberRoles)

        let inviter = GroupMembership(
            id: groupId,
            name: "Builders",
            acceptNotices: true,
            powers: GroupAdminPowers.inviteMembers
        )
        XCTAssertTrue(inviter.canInviteMembers)
        XCTAssertFalse(inviter.canEjectMembers)
        XCTAssertFalse(inviter.canBanMembers)

        let limitedAssigner = GroupMembership(
            id: groupId,
            name: "Builders",
            acceptNotices: true,
            powers: GroupAdminPowers.assignLimitedRoles
        )
        XCTAssertTrue(limitedAssigner.canAssignLimitedRoles)
        XCTAssertFalse(limitedAssigner.canAssignAnyRole)
        XCTAssertTrue(limitedAssigner.canAssignRoles)
        XCTAssertTrue(limitedAssigner.canModifyMemberRoles)

        let banOfficer = GroupMembership(
            id: groupId,
            name: "Builders",
            acceptNotices: true,
            powers: GroupAdminPowers.banMembers | GroupAdminPowers.ejectMembers
        )
        XCTAssertTrue(banOfficer.canBanMembers)
        XCTAssertTrue(banOfficer.canEjectMembers)
        XCTAssertFalse(banOfficer.canManageRoles)

        let roleManager = GroupMembership(
            id: groupId,
            name: "Builders",
            acceptNotices: true,
            powers: GroupAdminPowers.createRoles
                | GroupAdminPowers.deleteRoles
                | GroupAdminPowers.changeRoleProperties
                | GroupAdminPowers.changeRoleAbilities
        )
        XCTAssertTrue(roleManager.canCreateRoles)
        XCTAssertTrue(roleManager.canDeleteRoles)
        XCTAssertTrue(roleManager.canChangeRoleProperties)
        XCTAssertTrue(roleManager.canChangeRoleAbilities)
        XCTAssertTrue(roleManager.canManageRoles)
    }

    // MARK: - Batch Invite Validation (1..100 Residents)

    func testBatchInviteValidationRejectsEmptyDeduplicatesAndEnforcesLimitOf100() {
        if case .valid = GroupInviteBatchValidation.validate(residentIds: []) {
            XCTFail("Empty invite batch must be rejected")
        }

        let a = UUID()
        let b = UUID()
        if case .valid(let deduped) = GroupInviteBatchValidation.validate(residentIds: [a, b, a]) {
            XCTAssertEqual(deduped, [a, b])
        } else {
            XCTFail("Expected valid deduplicated batch")
        }

        let exactly100 = (0 ..< 100).map { _ in UUID() }
        if case .valid(let accepted) = GroupInviteBatchValidation.validate(residentIds: exactly100) {
            XCTAssertEqual(accepted.count, 100)
        } else {
            XCTFail("100 unique residents should be accepted")
        }

        let overLimit101 = (0 ..< 101).map { _ in UUID() }
        if case .valid = GroupInviteBatchValidation.validate(residentIds: overLimit101) {
            XCTFail("101 unique residents must be rejected")
        }

        // 100 unique residents plus a duplicate should still pass after deduplication.
        var withDuplicate = exactly100
        withDuplicate.append(exactly100[0])
        if case .valid(let accepted) = GroupInviteBatchValidation.validate(residentIds: withDuplicate) {
            XCTAssertEqual(accepted.count, 100)
        } else {
            XCTFail("100 unique residents with duplicates should succeed after deduplication")
        }
    }

    // MARK: - Roster Search & Pagination

    func testGroupRosterFilterSearchesByNameAndTitleAndPaginates() {
        let groupId = UUID()
        let members = (0 ..< 65).map { idx in
            GroupMemberRow(
                id: UUID(),
                groupId: groupId,
                name: idx == 0 ? "Aria Vance" : String(format: "Resident %02d", idx),
                title: idx == 1 ? "Lead Builder" : "Member",
                onlineStatus: idx % 5 == 0 ? "Online" : "2026-01-01",
                isOnline: idx % 5 == 0,
                agentPowers: 0,
                isOwner: idx == 0
            )
        }

        let firstPage = GroupRosterFilter.filterAndPaginate(
            members: members,
            query: "",
            visibleCount: 50
        )
        XCTAssertEqual(firstPage.totalMatches, 65)
        XCTAssertEqual(firstPage.items.count, 50)
        XCTAssertTrue(firstPage.hasMore)
        XCTAssertTrue(firstPage.items.first?.isOnline ?? false)

        let byName = GroupRosterFilter.filterAndPaginate(
            members: members,
            query: "aria",
            visibleCount: 50
        )
        XCTAssertEqual(byName.totalMatches, 1)
        XCTAssertEqual(byName.items.first?.name, "Aria Vance")
        XCTAssertFalse(byName.hasMore)

        let byTitle = GroupRosterFilter.filterAndPaginate(
            members: members,
            query: "builder",
            visibleCount: 50
        )
        XCTAssertEqual(byTitle.totalMatches, 1)
        XCTAssertEqual(byTitle.items.first?.title, "Lead Builder")
    }

    // MARK: - Role Validation & Built-In Role Protection

    func testGroupRoleValidationAndCopyDraftAndBuiltInProtection() {
        let groupId = UUID()
        let everyone = GroupRoleRow(
            id: GroupAdminPowers.everyoneRoleId,
            groupId: groupId,
            name: "Everyone",
            title: "Member",
            description: "Default role",
            powers: 0,
            memberCount: 42
        )
        XCTAssertTrue(everyone.isEveryoneRole)
        XCTAssertFalse(everyone.isDeletable)

        let owners = GroupRoleRow(
            id: UUID(),
            groupId: groupId,
            name: "Owners",
            title: "Owner",
            description: "Group owners",
            powers: UInt64.max,
            memberCount: 1,
            isOwnerRole: true
        )
        XCTAssertFalse(owners.isDeletable)

        let officer = GroupRoleRow(
            id: UUID(),
            groupId: groupId,
            name: "Officers",
            title: "Officer",
            description: "Moderation team",
            powers: GroupAdminPowers.inviteMembers | GroupAdminPowers.ejectMembers,
            memberCount: 4
        )
        XCTAssertTrue(officer.isDeletable)

        let copied = GroupRoleDraft.copy(from: officer)
        XCTAssertTrue(copied.isCreate)
        XCTAssertNil(copied.roleId)
        XCTAssertEqual(copied.powers, officer.powers)
        XCTAssertTrue(copied.name.contains("Officers"))

        let blankName = GroupRoleDraft(roleId: nil, name: "   ", title: "Title", description: "", powers: 0)
        if case .valid = GroupRoleValidation.validate(blankName) {
            XCTFail("Blank role name must be rejected")
        }

        let tooLongName = GroupRoleDraft(
            roleId: nil,
            name: String(repeating: "A", count: GroupRoleValidation.maxNameLength + 1),
            title: "Title",
            description: "",
            powers: 0
        )
        if case .valid = GroupRoleValidation.validate(tooLongName) {
            XCTFail("Overly long role name must be rejected")
        }

        let validDraft = GroupRoleDraft(
            roleId: nil,
            name: "  Hosts  ",
            title: "  Event Host  ",
            description: "  Runs events  ",
            powers: GroupAdminPowers.inviteMembers
        )
        if case .valid(let normalized) = GroupRoleValidation.validate(validDraft) {
            XCTAssertEqual(normalized.name, "Hosts")
            XCTAssertEqual(normalized.title, "Event Host")
            XCTAssertEqual(normalized.description, "Runs events")
        } else {
            XCTFail("Valid role draft should pass validation")
        }
    }

    // MARK: - SocialChatStore State Streaming & Merge

    @MainActor
    func testSocialChatStoreStreamsMembersRolesTitlesAndBans() {
        let store = SocialChatStore()
        let groupId = UUID()
        let memberA = UUID()
        let memberB = UUID()
        let roleId = UUID()
        let bannedId = UUID()

        store.applyGroupMembers([
            GroupMemberRow(
                id: memberA,
                groupId: groupId,
                name: "Nova",
                title: "Member",
                onlineStatus: "Online",
                isOnline: true,
                agentPowers: 0,
                isOwner: false
            ),
        ], for: groupId, append: false)
        XCTAssertEqual(store.groupMembersByGroup[groupId]?.count, 1)

        // Incremental chunk append should merge and update existing entries without duplicating.
        store.applyGroupMembers([
            GroupMemberRow(
                id: memberA,
                groupId: groupId,
                name: "Nova",
                title: "Officer",
                onlineStatus: "Online",
                isOnline: true,
                agentPowers: GroupAdminPowers.inviteMembers,
                isOwner: false
            ),
            GroupMemberRow(
                id: memberB,
                groupId: groupId,
                name: "Zephyr",
                title: "Member",
                onlineStatus: "Offline",
                isOnline: false,
                agentPowers: 0,
                isOwner: false
            ),
        ], for: groupId, append: true)
        XCTAssertEqual(store.groupMembersByGroup[groupId]?.count, 2)
        XCTAssertEqual(
            store.groupMembersByGroup[groupId]?.first(where: { $0.id == memberA })?.title,
            "Officer"
        )

        store.applyGroupRoles([
            GroupRoleRow(
                id: roleId,
                groupId: groupId,
                name: "Moderators",
                title: "Mod",
                description: "Handles moderation",
                powers: GroupAdminPowers.ejectMembers,
                memberCount: 2
            ),
            GroupRoleRow(
                id: GroupAdminPowers.everyoneRoleId,
                groupId: groupId,
                name: "Everyone",
                title: "Member",
                description: "",
                powers: 0,
                memberCount: 20
            ),
        ], for: groupId)
        // Production sorts owner, then named roles, with the
        // Everyone base role last (applyGroupRoles).
        XCTAssertEqual(store.groupRolesByGroup[groupId]?.first?.id, roleId)
        XCTAssertEqual(store.groupRolesByGroup[groupId]?.last?.id, GroupAdminPowers.everyoneRoleId)

        store.applyGroupTitles([
            GroupTitleChoiceRow(groupId: groupId, roleId: GroupAdminPowers.everyoneRoleId, title: "Member", isSelected: false),
            GroupTitleChoiceRow(groupId: groupId, roleId: roleId, title: "Mod", isSelected: true),
        ], for: groupId)
        XCTAssertEqual(store.groupTitlesByGroup[groupId]?.count, 2)

        store.applyGroupBans([
            GroupBanRow(groupId: groupId, residentId: bannedId, residentName: "Griefer One", bannedAtMs: 1_700_000_000_000),
        ], for: groupId)
        XCTAssertEqual(store.groupBansByGroup[groupId]?.count, 1)
    }

    @MainActor
    func testInvitableGroupsFiltersMembershipsByInvitePower() {
        let store = SocialChatStore()
        let canInviteId = UUID()
        let cannotInviteId = UUID()
        store.applyGroupMemberships([
            GroupMembership(id: canInviteId, name: "Hosts", acceptNotices: true, powers: GroupAdminPowers.inviteMembers),
            GroupMembership(id: cannotInviteId, name: "Visitors", acceptNotices: true, powers: 0),
        ])

        XCTAssertEqual(store.invitableGroups.map(\.id), [canInviteId])
        // canInviteToGroup is session-gated like the other
        // can* group actions; bind before asserting it.
        XCTAssertFalse(store.canInviteToGroup(groupId: canInviteId))
        store.bindSession(gridKey: "test-grid", name: "Tester")
        XCTAssertTrue(store.canInviteToGroup(groupId: canInviteId))
        XCTAssertFalse(store.canInviteToGroup(groupId: cannotInviteId))
    }

    // MARK: - Power-Bit, Offline, and Unsupported-Bridge Gating

    @MainActor
    func testGroupAdminActionsRejectOfflineUnauthorizedAndUnsupportedBridge() {
        let store = SocialChatStore()
        let groupId = UUID()
        let targetId = UUID()
        let roleId = UUID()

        store.applyGroupMemberships([
            GroupMembership(id: groupId, name: "Builders", acceptNotices: true, powers: 0),
        ])

        // 1. Offline gating when hasActiveSession is false.
        XCTAssertFalse(store.hasActiveSession)
        var offlineOutcome: GroupAdminActionOutcome?
        store.inviteGroupMembers(groupId: groupId, roleId: roleId, residentIds: [targetId]) { offlineOutcome = $0 }
        if case .offline = offlineOutcome {
            // expected
        } else {
            XCTFail("Expected .offline when disconnected, got \(String(describing: offlineOutcome))")
        }

        // 2. Unauthorized gating when connected without required power bits.
        store.bindSession(gridKey: "test-grid", name: "Tester")
        var unauthInvite: GroupAdminActionOutcome?
        store.inviteGroupMembers(groupId: groupId, roleId: roleId, residentIds: [targetId]) { unauthInvite = $0 }
        if case .unauthorized = unauthInvite {
            // expected
        } else {
            XCTFail("Expected .unauthorized for invite without bit 1, got \(String(describing: unauthInvite))")
        }

        var unauthEject: GroupAdminActionOutcome?
        store.ejectGroupMembers(groupId: groupId, memberIds: [targetId]) { unauthEject = $0 }
        if case .unauthorized = unauthEject {
            // expected
        } else {
            XCTFail("Expected .unauthorized for eject without bit 2")
        }

        var unauthBan: GroupAdminActionOutcome?
        store.addGroupBans(groupId: groupId, residentIds: [targetId]) { unauthBan = $0 }
        if case .unauthorized = unauthBan {
            // expected
        } else {
            XCTFail("Expected .unauthorized for ban without bit 54")
        }

        var unauthRoleCreate: GroupAdminActionOutcome?
        store.saveGroupRole(
            groupId: groupId,
            draft: GroupRoleDraft(roleId: nil, name: "Helpers", title: "Helper", description: "", powers: 0)
        ) { unauthRoleCreate = $0 }
        if case .unauthorized = unauthRoleCreate {
            // expected
        } else {
            XCTFail("Expected .unauthorized for role create without bit 4")
        }

        // 3. Unsupported-bridge fallback when authorized but handler closure is nil.
        let fullOfficerPowers = GroupAdminPowers.inviteMembers
            | GroupAdminPowers.ejectMembers
            | GroupAdminPowers.banMembers
            | GroupAdminPowers.createRoles
            | GroupAdminPowers.deleteRoles
            | GroupAdminPowers.changeRoleProperties
            | GroupAdminPowers.assignAnyRole
            | GroupAdminPowers.removeFromRoles
            | GroupAdminPowers.changeRoleAbilities
        store.applyGroupMemberships([
            GroupMembership(id: groupId, name: "Builders", acceptNotices: true, powers: fullOfficerPowers),
        ])

        var unsupportedInvite: GroupAdminActionOutcome?
        store.inviteGroupMembers(groupId: groupId, roleId: roleId, residentIds: [targetId]) { unsupportedInvite = $0 }
        if case .unsupported = unsupportedInvite {
            // expected
        } else {
            XCTFail("Expected .unsupported when onInviteGroupMembers is nil, got \(String(describing: unsupportedInvite))")
        }

        var unsupportedBan: GroupAdminActionOutcome?
        store.addGroupBans(groupId: groupId, residentIds: [targetId]) { unsupportedBan = $0 }
        if case .unsupported = unsupportedBan {
            // expected
        } else {
            XCTFail("Expected .unsupported when onAddGroupBans is nil")
        }

        var unsupportedTitle: GroupAdminActionOutcome?
        store.setActiveGroupTitle(groupId: groupId, roleId: roleId) { unsupportedTitle = $0 }
        if case .unsupported = unsupportedTitle {
            // expected
        } else {
            XCTFail("Expected .unsupported when onSetActiveGroupTitle is nil")
        }
    }

    @MainActor
    func testGroupAdminActionsProtectOwnersAndBuiltInRolesAndUpdateStateOnSuccess() {
        let store = SocialChatStore()
        let groupId = UUID()
        let ownerId = UUID()
        let memberId = UUID()
        let customRoleId = UUID()

        let fullPowers = GroupAdminPowers.inviteMembers
            | GroupAdminPowers.ejectMembers
            | GroupAdminPowers.banMembers
            | GroupAdminPowers.createRoles
            | GroupAdminPowers.deleteRoles
            | GroupAdminPowers.changeRoleProperties
            | GroupAdminPowers.assignAnyRole
            | GroupAdminPowers.removeFromRoles
            | GroupAdminPowers.changeRoleAbilities
        store.bindSession(gridKey: "test-grid", name: "Tester")
        store.applyGroupMemberships([
            GroupMembership(id: groupId, name: "Builders", acceptNotices: true, powers: fullPowers),
        ])
        store.applyGroupMembers([
            GroupMemberRow(id: ownerId, groupId: groupId, name: "Founder", title: "Owner", onlineStatus: "Online", isOnline: true, agentPowers: fullPowers, isOwner: true),
            GroupMemberRow(id: memberId, groupId: groupId, name: "Guest", title: "Member", onlineStatus: "Online", isOnline: true, agentPowers: 0, isOwner: false),
        ], for: groupId, append: false)

        // Owners cannot be ejected or banned.
        var ownerEjectOutcome: GroupAdminActionOutcome?
        store.ejectGroupMembers(groupId: groupId, memberIds: [ownerId]) { ownerEjectOutcome = $0 }
        if case .unauthorized = ownerEjectOutcome {
            // expected
        } else {
            XCTFail("Owners must not be ejectable")
        }

        var ownerBanOutcome: GroupAdminActionOutcome?
        store.addGroupBans(groupId: groupId, residentIds: [ownerId]) { ownerBanOutcome = $0 }
        if case .unauthorized = ownerBanOutcome {
            // expected
        } else {
            XCTFail("Owners must not be bannable")
        }

        // Built-in Everyone role cannot be deleted.
        var everyoneDeleteOutcome: GroupAdminActionOutcome?
        store.deleteGroupRole(groupId: groupId, roleId: GroupAdminPowers.everyoneRoleId) { everyoneDeleteOutcome = $0 }
        if case .invalidInput = everyoneDeleteOutcome {
            // expected
        } else {
            XCTFail("Built-in Everyone role must not be deletable")
        }

        // Successful role creation + deletion updates local store state.
        store.onSaveGroupRole = { gId, draft, completion in
            completion(.success(GroupRoleRow(
                id: customRoleId,
                groupId: gId,
                name: draft.name,
                title: draft.title,
                description: draft.description,
                powers: draft.powers,
                memberCount: 0
            )))
        }
        var saveOutcome: GroupAdminActionOutcome?
        store.saveGroupRole(
            groupId: groupId,
            draft: GroupRoleDraft(roleId: nil, name: "Greeters", title: "Greeter", description: "Welcomes visitors", powers: GroupAdminPowers.inviteMembers)
        ) { saveOutcome = $0 }
        XCTAssertTrue(saveOutcome?.isSuccess ?? false)
        XCTAssertTrue(store.groupRolesByGroup[groupId]?.contains(where: { $0.id == customRoleId }) ?? false)

        // Successful role assignment updates member's roleIds.
        store.onUpdateGroupMemberRoles = { _, _, _, _, completion in completion(.success(())) }
        var assignOutcome: GroupAdminActionOutcome?
        store.updateGroupMemberRoles(
            groupId: groupId,
            memberId: memberId,
            addRoleIds: [customRoleId],
            removeRoleIds: []
        ) { assignOutcome = $0 }
        XCTAssertTrue(assignOutcome?.isSuccess ?? false)
        XCTAssertTrue(
            store.groupMembersByGroup[groupId]?.first(where: { $0.id == memberId })?.roleIds.contains(customRoleId) ?? false
        )

        // Successful ban removes member from roster and adds to ban list.
        store.onAddGroupBans = { _, _, completion in completion(.success(())) }
        var banOutcome: GroupAdminActionOutcome?
        store.addGroupBans(groupId: groupId, residentIds: [memberId], residentNames: [memberId: "Guest"]) { banOutcome = $0 }
        XCTAssertTrue(banOutcome?.isSuccess ?? false)
        XCTAssertFalse(store.groupMembersByGroup[groupId]?.contains(where: { $0.id == memberId }) ?? true)
        XCTAssertTrue(store.groupBansByGroup[groupId]?.contains(where: { $0.residentId == memberId }) ?? false)

        // Successful unban removes from ban list.
        store.onRemoveGroupBans = { _, _, completion in completion(.success(())) }
        var unbanOutcome: GroupAdminActionOutcome?
        store.removeGroupBans(groupId: groupId, residentIds: [memberId]) { unbanOutcome = $0 }
        XCTAssertTrue(unbanOutcome?.isSuccess ?? false)
        XCTAssertFalse(store.groupBansByGroup[groupId]?.contains(where: { $0.residentId == memberId }) ?? true)

        // Successful role delete removes custom role.
        store.onDeleteGroupRole = { _, _, completion in completion(.success(())) }
        var deleteOutcome: GroupAdminActionOutcome?
        store.deleteGroupRole(groupId: groupId, roleId: customRoleId) { deleteOutcome = $0 }
        XCTAssertTrue(deleteOutcome?.isSuccess ?? false)
        XCTAssertFalse(store.groupRolesByGroup[groupId]?.contains(where: { $0.id == customRoleId }) ?? true)
    }

    // MARK: - LinkpointBaseCapabilities Runtime Probing

    func testCapabilitiesProbeDetectsGroupAdminSelectors() {
        let empty = LinkpointBaseCapabilities.probe(sessionRespondsTo: { _ in false }, groupInfoRespondsTo: { _ in false })
        XCTAssertFalse(empty.groupMembers)
        XCTAssertFalse(empty.groupRoles)
        XCTAssertFalse(empty.groupTitles)
        XCTAssertFalse(empty.groupInvites)
        XCTAssertFalse(empty.groupEject)
        XCTAssertFalse(empty.groupBans)
        XCTAssertFalse(empty.groupRoleMutations)

        let probed = LinkpointBaseCapabilities.probe(sessionRespondsTo: { selector in
            switch selector {
            case "requestGroupMembersGroupId:completionHandler:",
                 "requestGroupRolesGroupId:",
                 "setGroupTitleRoleGroupId:roleId:",
                 "inviteToGroupGroupId:inviteeId:roleId:",
                 "ejectGroupMemberGroupId:memberId:",
                 "requestGroupBansGroupId:",
                 "createGroupRoleGroupId:name:title:description:powers:":
                return true
            default:
                return false
            }
        }, groupInfoRespondsTo: { _ in false })
        XCTAssertTrue(probed.groupMembers)
        XCTAssertTrue(probed.groupRoles)
        XCTAssertTrue(probed.groupTitles)
        XCTAssertTrue(probed.groupInvites)
        XCTAssertTrue(probed.groupEject)
        XCTAssertTrue(probed.groupBans)
        XCTAssertTrue(probed.groupRoleMutations)
    }
}
