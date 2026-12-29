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

    func testDivideAndJoinGatingAndRegionFlags() {
        XCTAssertEqual(ParcelGroupPowers.landDivideJoin.rawValue, 1 << 15)
        XCTAssertEqual(P.regionFlagsAllowParcelChanges, 1 << 26)
        XCTAssertEqual(ParcelAdminAction.subdivideLand.requiredPowers, .landDivideJoin)
        XCTAssertEqual(ParcelAdminAction.joinLand.requiredPowers, .landDivideJoin)
        XCTAssertFalse(ParcelAdminAction.subdivideLand.isLandSetting)
        XCTAssertFalse(ParcelAdminAction.joinLand.isLandSetting)

        let ownedParcel = parcel(30, owner: selfId)
        let otherParcel = parcel(31, owner: otherId)
        let groupParcel = parcel(32, owner: groupId, group: groupId, groupOwned: true)
        let divideOfficer = [ParcelAdminGroup(id: groupId, powers: ParcelGroupPowers.landDivideJoin.rawValue)]
        let adminOfficer = [ParcelAdminGroup(id: groupId, powers: ParcelGroupPowers.landAdmin.rawValue)]
        let combinedOfficer = [ParcelAdminGroup(
            id: groupId,
            powers: ParcelGroupPowers.landChangeIdentity.rawValue | ParcelGroupPowers.landDivideJoin.rawValue
        )]

        for action: ParcelAdminAction in [.subdivideLand, .joinLand] {
            // Direct owner allowed when region allows parcel changes, blocked when bit 26 is cleared.
            XCTAssertTrue(P.canPerform(
                action,
                parcel: ownedParcel,
                selfId: selfId,
                groups: [],
                regionFlags: P.regionFlagsAllowParcelChanges
            ))
            XCTAssertFalse(P.canPerform(
                action,
                parcel: ownedParcel,
                selfId: selfId,
                groups: [],
                regionFlags: 0
            ))

            // Estate owner, estate manager, and godlike override missing REGION_FLAGS_ALLOW_PARCEL_CHANGES.
            XCTAssertTrue(P.canPerform(
                action,
                parcel: otherParcel,
                selfId: selfId,
                groups: [],
                estateOwnerId: selfId,
                regionFlags: 0
            ))
            XCTAssertTrue(P.canPerform(
                action,
                parcel: otherParcel,
                selfId: selfId,
                groups: [],
                isEstateManager: true,
                regionFlags: 0
            ))
            XCTAssertTrue(P.canPerform(
                action,
                parcel: otherParcel,
                selfId: selfId,
                groups: [],
                isGodlike: true,
                regionFlags: 0
            ))

            // Group officers need bit 15 (landDivideJoin) + region flag; landAdmin alone never suffices.
            XCTAssertTrue(P.canPerform(
                action,
                parcel: groupParcel,
                selfId: selfId,
                groups: divideOfficer,
                regionFlags: P.regionFlagsAllowParcelChanges
            ))
            XCTAssertTrue(P.canPerform(
                action,
                parcel: groupParcel,
                selfId: selfId,
                groups: combinedOfficer,
                regionFlags: P.regionFlagsAllowParcelChanges
            ))
            XCTAssertFalse(P.canPerform(
                action,
                parcel: groupParcel,
                selfId: selfId,
                groups: divideOfficer,
                regionFlags: 0
            ))
            XCTAssertFalse(P.canPerform(
                action,
                parcel: groupParcel,
                selfId: selfId,
                groups: adminOfficer,
                regionFlags: P.regionFlagsAllowParcelChanges
            ))

            // Visitors and nil/zero selfId are always rejected.
            XCTAssertFalse(P.canPerform(
                action,
                parcel: otherParcel,
                selfId: selfId,
                groups: [],
                regionFlags: P.regionFlagsAllowParcelChanges
            ))
            XCTAssertFalse(P.canPerform(
                action,
                parcel: ownedParcel,
                selfId: nil,
                groups: [],
                isEstateManager: true,
                regionFlags: P.regionFlagsAllowParcelChanges
            ))
        }
    }

    func testParcelGridSelectionSnappingAreaAndValidation() {
        // 512 m² corner split: 16m x 32m.
        let split = ParcelGridSelection(west: 0, south: 0, east: 16, north: 32)
        XCTAssertEqual(split.areaSquareMetres, 512)
        XCTAssertEqual(split.unitCount, 32)
        XCTAssertTrue(split.isValid(for: .divide))
        XCTAssertTrue(split.isValid(for: .join))

        // Single 4x4m unit (16 m²) is valid for subdivide, rejected for join (requires > 1 unit).
        let singleUnit = ParcelGridSelection(west: 8, south: 8, east: 12, north: 12)
        XCTAssertEqual(singleUnit.areaSquareMetres, 16)
        XCTAssertEqual(singleUnit.unitCount, 1)
        XCTAssertTrue(singleUnit.isValid(for: .divide))
        XCTAssertFalse(singleUnit.isValid(for: .join))

        // Zero-area, inverted, unaligned, and out-of-bounds rectangles are rejected.
        XCTAssertFalse(ParcelGridSelection(west: 16, south: 16, east: 16, north: 32).isValid(for: .divide))
        XCTAssertFalse(ParcelGridSelection(west: 32, south: 0, east: 16, north: 16).isValid(for: .divide))
        XCTAssertFalse(ParcelGridSelection(west: 2, south: 0, east: 16, north: 16).isValid(for: .divide))
        XCTAssertFalse(ParcelGridSelection(west: -4, south: 0, east: 16, north: 16).isValid(for: .divide))
        XCTAssertFalse(ParcelGridSelection(west: 0, south: 0, east: 260, north: 16).isValid(for: .divide))

        // Drag snapping normalizes reverse drags and clamps to 0...256 on 4m boundaries.
        let dragged = ParcelGridSelection.fromDrag(startX: 19.2, startY: 31.8, endX: 5.1, endY: 13.3)
        XCTAssertEqual(dragged, ParcelGridSelection(west: 4, south: 12, east: 20, north: 32))
        XCTAssertEqual(dragged.areaSquareMetres, 320)

        // Steppers move edges by 4m increments and enforce non-empty bounds.
        let stepped = singleUnit.adjusted(edge: .east, deltaMetres: 4)
        XCTAssertEqual(stepped, ParcelGridSelection(west: 8, south: 8, east: 16, north: 12))
        XCTAssertTrue(stepped.isValid(for: .join))
        let clampedWest = singleUnit.adjusted(edge: .west, deltaMetres: 4)
        XCTAssertEqual(clampedWest.west, 8)
    }
}
