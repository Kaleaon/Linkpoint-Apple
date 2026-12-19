// Mirror cycle 491 (iOS): behaviour tests for PR #177(b)
// parcel-admin gating. Android vectors from
// ParcelPermissionsAndSyncTest, plus per-action and save-wait
// pins for the defects not copied.
// UNVERIFIED-ON-APPLE (no Xcode on the VM; Appetize owed).

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class ParcelAdminGatingPolicyTests: XCTestCase {
    typealias P = ParcelAdminGatingPolicy

    private let selfId = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
    private let otherId = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!
    private let groupId = UUID(uuidString: "33333333-3333-3333-3333-333333333333")!
    private let zeroId = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!

    private func parcel(_ localId: Int, owner: UUID?,
                        group: UUID? = nil, groupOwned: Bool = false) -> ParcelAdminParcel {
        ParcelAdminParcel(localId: localId, ownerId: owner,
                          groupId: group, isGroupOwned: groupOwned)
    }

    func testMaskIsExactAndroid17BitsWithoutSessionModerator() {
        let mask = ParcelGroupPowers.manageParcelMask
        XCTAssertEqual(mask.rawValue.nonzeroBitCount, 17)
        XCTAssertFalse(mask.contains(.sessionModerator))
        XCTAssertTrue(mask.contains(.landChangeIdentity))
        XCTAssertTrue(mask.contains(.landReturnGroupOwned))
        XCTAssertEqual(ParcelGroupPowers.landChangeIdentity.rawValue, 1 << 18)
        XCTAssertEqual(ParcelGroupPowers.landReturnGroupOwned.rawValue, 1 << 48)
    }

    func testOwnerAllowedVisitorPublicUnownedDenied() {
        XCTAssertTrue(P.canManageParcel(parcel: parcel(1, owner: selfId),
                                        selfId: selfId, groups: []))
        XCTAssertFalse(P.canManageParcel(parcel: parcel(2, owner: otherId),
                                         selfId: selfId, groups: []))
        XCTAssertFalse(P.canManageParcel(parcel: parcel(3, owner: zeroId),
                                         selfId: selfId, groups: []))
        XCTAssertFalse(P.canManageParcel(parcel: parcel(4, owner: nil),
                                         selfId: selfId, groups: []))
        XCTAssertFalse(P.canManageParcel(parcel: parcel(1, owner: selfId),
                                         selfId: nil, groups: []))
        XCTAssertFalse(P.canManageParcel(parcel: nil, selfId: selfId, groups: []))
        XCTAssertFalse(P.canManageParcel(parcel: parcel(-1, owner: selfId),
                                         selfId: selfId, groups: []))
    }

    func testGroupPowersForGroupDeededLand() {
        let groupParcel = parcel(5, owner: groupId, group: groupId, groupOwned: true)
        let member = ParcelAdminGroup(id: groupId, powers: 0)
        let identity = ParcelAdminGroup(
            id: groupId, powers: ParcelGroupPowers.landChangeIdentity.rawValue
        )
        let returns = ParcelAdminGroup(
            id: groupId, powers: ParcelGroupPowers.landReturnGroupOwned.rawValue
        )
        let unrelated = ParcelAdminGroup(
            id: otherId, powers: ParcelGroupPowers.manageParcelMask.rawValue
        )
        XCTAssertFalse(P.canManageParcel(parcel: groupParcel, selfId: selfId, groups: []))
        XCTAssertFalse(P.canManageParcel(parcel: groupParcel, selfId: selfId, groups: [member]))
        XCTAssertFalse(P.canManageParcel(parcel: groupParcel, selfId: selfId, groups: [unrelated]))
        XCTAssertTrue(P.canManageParcel(parcel: groupParcel, selfId: selfId, groups: [identity]))
        XCTAssertTrue(P.canManageParcel(parcel: groupParcel, selfId: selfId, groups: [returns]))
        // Session moderator alone never manages a parcel.
        let moderator = ParcelAdminGroup(
            id: groupId, powers: ParcelGroupPowers.sessionModerator.rawValue
        )
        XCTAssertFalse(P.canManageParcel(parcel: groupParcel, selfId: selfId, groups: [moderator]))
    }

    func testGroupIdCandidateOnlyWhenGroupOwned() {
        // Owner record stale, groupId names the owning group.
        let deeded = parcel(6, owner: otherId, group: groupId, groupOwned: true)
        let officer = ParcelAdminGroup(
            id: groupId, powers: ParcelGroupPowers.landChangeIdentity.rawValue
        )
        XCTAssertTrue(P.canManageParcel(parcel: deeded, selfId: selfId, groups: [officer]))
        // Group-set but individually owned: no group authority.
        let groupSet = parcel(7, owner: otherId, group: groupId, groupOwned: false)
        XCTAssertFalse(P.canManageParcel(parcel: groupSet, selfId: selfId, groups: [officer]))
    }

    func testEstateOwnerAndGodlike() {
        let tenant = parcel(8, owner: otherId)
        XCTAssertTrue(P.canManageParcel(parcel: tenant, selfId: selfId, groups: [],
                                        estateOwnerId: selfId))
        XCTAssertFalse(P.canManageParcel(parcel: tenant, selfId: selfId, groups: [],
                                         estateOwnerId: otherId))
        XCTAssertTrue(P.canManageParcel(parcel: tenant, selfId: selfId, groups: [],
                                        isGodlike: true))
        // Defect not copied: godlike still needs an identity.
        XCTAssertFalse(P.canManageParcel(parcel: tenant, selfId: nil, groups: [],
                                         isGodlike: true))
        XCTAssertFalse(P.canManageParcel(parcel: tenant, selfId: zeroId, groups: [],
                                         isGodlike: true))
    }

    func testPerActionGatingFixesAnyBitGrantsAll() {
        let groupParcel = parcel(9, owner: groupId, group: groupId, groupOwned: true)
        let identityOnly = [ParcelAdminGroup(
            id: groupId, powers: ParcelGroupPowers.landChangeIdentity.rawValue
        )]
        XCTAssertTrue(P.canPerform(.editIdentity, parcel: groupParcel,
                                   selfId: selfId, groups: identityOnly))
        XCTAssertFalse(P.canPerform(.returnNonGroup, parcel: groupParcel,
                                    selfId: selfId, groups: identityOnly))
        XCTAssertFalse(P.canPerform(.manageBanned, parcel: groupParcel,
                                    selfId: selfId, groups: identityOnly))
        XCTAssertFalse(P.canPerform(.terraform, parcel: groupParcel,
                                    selfId: selfId, groups: identityOnly))
        let adminOnly = [ParcelAdminGroup(
            id: groupId, powers: ParcelGroupPowers.landAdmin.rawValue
        )]
        XCTAssertTrue(P.canPerform(.editIdentity, parcel: groupParcel,
                                   selfId: selfId, groups: adminOnly))
        XCTAssertFalse(P.canPerform(.returnGroupOwned, parcel: groupParcel,
                                    selfId: selfId, groups: adminOnly))
        // Owner may do everything, including terraform.
        for action in ParcelAdminAction.allCases {
            XCTAssertTrue(P.canPerform(action, parcel: parcel(10, owner: selfId),
                                       selfId: selfId, groups: []), "\(action)")
        }
    }

    func testControlStateReadOnlyAndSaving() {
        let ro = P.controlState(canManage: false, saving: false)
        XCTAssertTrue(ro.bannerVisible)
        XCTAssertTrue(ro.fieldsReadOnly)
        XCTAssertFalse(ro.saveEnabled)
        XCTAssertFalse(ro.flagTogglesEnabled)
        XCTAssertFalse(ro.accessControlsEnabled)
        XCTAssertFalse(ro.returnEnabled)
        XCTAssertFalse(ro.terraformEnabled)
        let saving = P.controlState(canManage: true, saving: true)
        XCTAssertFalse(saving.bannerVisible)
        XCTAssertFalse(saving.fieldsReadOnly)
        XCTAssertFalse(saving.saveEnabled)
        XCTAssertTrue(P.controlState(canManage: true, saving: false).saveEnabled)
        XCTAssertEqual(P.readOnlyBannerAccessibilityId, "parcel_readonly_banner")
        XCTAssertTrue(P.readOnlyNotice.hasPrefix("Read-only: only the parcel owner"))
    }

    func testSaveSyncWaitConfirmedTimeoutAndSameParcelPin() {
        let wait = ParcelSaveSyncWait(parcelLocalId: 42, baselineRevision: 7,
                                      startedAtMonotonic: 100)
        XCTAssertEqual(wait.outcome(revision: 7, parcelLocalId: 42, nowMonotonic: 101),
                       .pending)
        XCTAssertEqual(wait.outcome(revision: 8, parcelLocalId: 42, nowMonotonic: 104.9),
                       .confirmed)
        // Another parcel's revision bump never confirms.
        XCTAssertEqual(wait.outcome(revision: 9, parcelLocalId: 43, nowMonotonic: 101),
                       .pending)
        XCTAssertEqual(wait.outcome(revision: 8, parcelLocalId: 42, nowMonotonic: 105),
                       .timedOut)
        XCTAssertEqual(ParcelSaveSyncWait.message(
            for: .confirmed, confirmedMessage: P.savedMessage
        ), P.savedMessage)
        XCTAssertEqual(ParcelSaveSyncWait.message(
            for: .timedOut, confirmedMessage: P.savedMessage
        ), P.saveTimeoutMessage)
        XCTAssertEqual(ParcelSaveSyncWait.message(
            for: .notAuthorized, confirmedMessage: P.savedMessage
        ),
        P.notAuthorizedMessage)
        XCTAssertEqual(ParcelSaveSyncWait.timeoutSeconds, 5.0)
    }

    func testLandTransferActionsAndGroupPowerGating() {
        let groupParcel = parcel(20, owner: groupId, group: groupId, groupOwned: true)
        let deedOfficer = [ParcelAdminGroup(
            id: groupId, powers: ParcelGroupPowers.landDeed.rawValue
        )]
        let releaseOfficer = [ParcelAdminGroup(
            id: groupId, powers: ParcelGroupPowers.landRelease.rawValue
        )]
        let adminOfficer = [ParcelAdminGroup(
            id: groupId, powers: ParcelGroupPowers.landAdmin.rawValue
        )]

        XCTAssertEqual(ParcelGroupPowers.landDeed.rawValue, 1 << 12)
        XCTAssertEqual(ParcelGroupPowers.landRelease.rawValue, 1 << 13)
        XCTAssertFalse(ParcelAdminAction.buyLand.isLandSetting)
        XCTAssertFalse(ParcelAdminAction.buyForGroup.isLandSetting)
        XCTAssertFalse(ParcelAdminAction.deedToGroup.isLandSetting)
        XCTAssertFalse(ParcelAdminAction.abandonLand.isLandSetting)

        // Visitors with a valid selfId may buy land for themselves, or for a group with landDeed.
        let otherParcel = parcel(21, owner: otherId)
        XCTAssertTrue(P.canPerform(.buyLand, parcel: otherParcel, selfId: selfId, groups: []))
        XCTAssertFalse(P.canPerform(.buyLand, parcel: otherParcel, selfId: nil, groups: []))
        XCTAssertFalse(P.canPerform(.buyForGroup, parcel: otherParcel, selfId: selfId, groups: []))
        XCTAssertTrue(P.canPerform(.buyForGroup, parcel: otherParcel, selfId: selfId, groups: deedOfficer))
        XCTAssertTrue(P.canBuyForGroup(groupId: groupId, groups: deedOfficer))
        XCTAssertFalse(P.canBuyForGroup(groupId: otherId, groups: deedOfficer))
        XCTAssertFalse(P.canBuyForGroup(groupId: groupId, groups: releaseOfficer))

        // Group officer with landDeed can deed; landRelease can abandon; landAdmin alone grants neither.
        XCTAssertTrue(P.canPerform(.deedToGroup, parcel: groupParcel, selfId: selfId, groups: deedOfficer))
        XCTAssertFalse(P.canPerform(.abandonLand, parcel: groupParcel, selfId: selfId, groups: deedOfficer))
        XCTAssertTrue(P.canPerform(.abandonLand, parcel: groupParcel, selfId: selfId, groups: releaseOfficer))
        XCTAssertFalse(P.canPerform(.deedToGroup, parcel: groupParcel, selfId: selfId, groups: releaseOfficer))
        XCTAssertFalse(P.canPerform(.deedToGroup, parcel: groupParcel, selfId: selfId, groups: adminOfficer))
        XCTAssertFalse(P.canPerform(.abandonLand, parcel: groupParcel, selfId: selfId, groups: adminOfficer))
    }
}
