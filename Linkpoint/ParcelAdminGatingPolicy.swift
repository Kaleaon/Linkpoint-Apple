// Mirror cycle 491 (iOS): PR #177(b) parcel-admin gating.
//
// Android merge f941349300862ce0273d4905f0ac29ac75664419
// (31 files, shipped v2.0.0.346): "Confirm irreversible
// server/cache actions, add 5s Undo for local resets, and gate
// parcel admin permissions". Cycle 490 mirrored (a)
// confirm/Undo; this file mirrors (b): canManageParcel
// (Models.kt ParcelGroupPowers + canManageParcel), the
// ViewerSession mutation gates (updateParcelProperties /
// updateParcelAccessList / returnParcelObjects return false
// and send nothing when unauthorized), the ParcelAdminScreen
// read-only banner + readOnly/disabled controls, and the
// simulator-sync save wait (parcelPropertiesRevision baseline,
// 5s timeout, confirmed/timeout copy).
//
// Credited, not duplicated: cycle 490 confirm catalog already
// carries the return-others/return-group confirm entries;
// U-62 voice moderation already gates parcel voice by owner /
// flags; SessionBridge already observes base ParcelInfo
// localId changes for voice refresh. iOS has no parcel-admin
// surface and GroupMembership carries no powers yet, so this
// is the pure policy + vectors; live wiring (sheet, banner,
// base GroupInfo powers / estate owner / godlike feeds) is
// owed and recorded in docs/MIRROR-CYCLE-491.md.
//
// iOS translation (touch, single-window, safe areas, strict
// lifecycle): the admin surface is a sheet; read-only fields
// stay focusable for VoiceOver/copy but reject edits, mutating
// controls disable at the 44pt floor, the banner sits under
// the tab row inside the safe area and is announced politely,
// and the save wait runs on a monotonic deadline that
// backgrounding never extends (scenePhase .background cancels
// the wait UI; the revision check resumes on .active).
//
// Android defects not copied:
// - Any single MANAGE_PARCEL_MASK bit granted full management
//   including object returns. canManageParcel keeps that
//   any-bit answer for banner parity, but canPerform gates
//   each action on its own power bit (landAdmin also satisfies
//   land-setting actions, never access/returns).
// - Group match was on ownerId only, ignoring groupId /
//   isGroupOwned. Candidate owning groups here are the owner
//   plus, for group-owned parcels, the groupId.
// - isGodlike granted even with a nil self identity. Identity
//   is required first here.
// - ViewerSession.terraformLand was ungated while its UI
//   button was gated; terraform is an action here.
// - The save wait confirmed on ANY ParcelProperties revision
//   bump, even another parcel's. ParcelSaveSyncWait requires
//   the same localId.
// UNVERIFIED-ON-APPLE (no Xcode on the VM; Appetize owed).

import Foundation

/// Second Life group power bits (llgroupmgr.h) that authorize
/// land/parcel management, exact Android ParcelGroupPowers.
/// Bit positions are official roles_constants.h GP_LAND_*
/// values (Android db170a0e); the land block is not
/// sequential from 15 (mirror cycle 773).
public struct ParcelGroupPowers: OptionSet, Equatable, Sendable {
    public let rawValue: UInt64
    public init(rawValue: UInt64) { self.rawValue = rawValue }

    public static let landDeed = ParcelGroupPowers(rawValue: 1 << 12)
    public static let landRelease = ParcelGroupPowers(rawValue: 1 << 13)
    public static let landSetSaleInfo = ParcelGroupPowers(rawValue: 1 << 14)
    public static let landDivideJoin = ParcelGroupPowers(rawValue: 1 << 15)
    public static let landChangeIdentity = ParcelGroupPowers(rawValue: 1 << 18)
    public static let landSetLandingPoint = ParcelGroupPowers(rawValue: 1 << 19)
    public static let landChangeMedia = ParcelGroupPowers(rawValue: 1 << 20)
    public static let landEdit = ParcelGroupPowers(rawValue: 1 << 21)
    public static let landOptions = ParcelGroupPowers(rawValue: 1 << 22)
    public static let landAllowEditLand = ParcelGroupPowers(rawValue: 1 << 23)
    public static let landAllowFly = ParcelGroupPowers(rawValue: 1 << 24)
    public static let landAllowCreate = ParcelGroupPowers(rawValue: 1 << 25)
    public static let landAllowLandmark = ParcelGroupPowers(rawValue: 1 << 26)
    public static let landAllowSetHome = ParcelGroupPowers(rawValue: 1 << 28)
    public static let landManageAllowed = ParcelGroupPowers(rawValue: 1 << 29)
    public static let landManageBanned = ParcelGroupPowers(rawValue: 1 << 30)
    public static let landManagePasses = ParcelGroupPowers(rawValue: 1 << 31)
    public static let landAdmin = ParcelGroupPowers(rawValue: 1 << 32)
    public static let landReturnGroupSet = ParcelGroupPowers(rawValue: 1 << 33)
    public static let landReturnNonGroup = ParcelGroupPowers(rawValue: 1 << 34)
    /// Defined by Android but deliberately NOT in the mask.
    public static let sessionModerator = ParcelGroupPowers(rawValue: 1 << 37)
    public static let landReturnGroupOwned = ParcelGroupPowers(rawValue: 1 << 48)

    /// Exact Android MANAGE_PARCEL_MASK (17 bits; session
    /// moderator excluded).
    public static let manageParcelMask: ParcelGroupPowers = [
        .landChangeIdentity, .landSetLandingPoint, .landChangeMedia,
        .landEdit, .landOptions, .landAllowEditLand, .landAllowFly,
        .landAllowCreate, .landAllowLandmark, .landAllowSetHome,
        .landManageAllowed, .landManageBanned, .landManagePasses,
        .landAdmin, .landReturnGroupSet, .landReturnNonGroup,
        .landReturnGroupOwned,
    ]
}

/// The parcel facts gating needs (base ParcelInfo projection).
public struct ParcelAdminParcel: Equatable, Sendable {
    public let localId: Int
    public let ownerId: UUID?
    public let groupId: UUID?
    public let isGroupOwned: Bool
    public init(localId: Int, ownerId: UUID?, groupId: UUID? = nil,
                isGroupOwned: Bool = false) {
        self.localId = localId
        self.ownerId = ownerId
        self.groupId = groupId
        self.isGroupOwned = isGroupOwned
    }
}

/// One membership with its AgentGroupDataUpdate powers word.
public struct ParcelAdminGroup: Equatable, Sendable {
    public let id: UUID
    public let powers: UInt64
    public init(id: UUID, powers: UInt64) {
        self.id = id
        self.powers = powers
    }
}

/// Why the resident may manage the parcel, if they may.
public enum ParcelAdminAuthority: Equatable, Sendable {
    case none
    case owner
    case estateOwner
    case godlike
    case groupOfficer(powers: ParcelGroupPowers)
}

/// Mutating parcel-admin actions, each pinned to its power.
public enum ParcelAdminAction: String, CaseIterable, Sendable {
    case editIdentity
    case setLandingPoint
    case changeMedia
    case editLand
    case changeOptions
    case allowEditLand
    case allowFly
    case allowCreate
    case allowLandmark
    case allowSetHome
    case manageAllowed
    case manageBanned
    case managePasses
    case landAdmin
    case returnGroupSet
    case returnNonGroup
    case returnGroupOwned
    case terraform
    case buyLand
    case buyForGroup
    case deedToGroup
    case abandonLand
    case sellLand
    case subdivideLand
    case joinLand

    /// Power bit(s) that authorize this action for a group
    /// officer; any one suffices. Terraform rides landEdit
    /// (Android gated its button but not the session verb).
    public var requiredPowers: ParcelGroupPowers {
        switch self {
        case .editIdentity: return .landChangeIdentity
        case .setLandingPoint: return .landSetLandingPoint
        case .changeMedia: return .landChangeMedia
        case .editLand, .terraform: return .landEdit
        case .changeOptions: return .landOptions
        case .allowEditLand: return .landAllowEditLand
        case .allowFly: return .landAllowFly
        case .allowCreate: return .landAllowCreate
        case .allowLandmark: return .landAllowLandmark
        case .allowSetHome: return .landAllowSetHome
        case .manageAllowed: return .landManageAllowed
        case .manageBanned: return .landManageBanned
        case .managePasses: return .landManagePasses
        case .landAdmin: return .landAdmin
        case .returnGroupSet: return .landReturnGroupSet
        case .returnNonGroup: return .landReturnNonGroup
        case .returnGroupOwned: return [.landReturnGroupOwned, .landReturnGroupSet]
        case .buyLand: return []
        case .buyForGroup, .deedToGroup: return .landDeed
        case .abandonLand: return .landRelease
        case .sellLand: return .landSetSaleInfo
        case .subdivideLand, .joinLand: return .landDivideJoin
        }
    }

    /// Land-setting actions landAdmin also satisfies; access
    /// lists, object returns, and land ownership transfers
    /// never ride the admin bit.
    public var isLandSetting: Bool {
        switch self {
        case .manageAllowed, .manageBanned, .managePasses,
             .returnGroupSet, .returnNonGroup, .returnGroupOwned,
             .buyLand, .buyForGroup, .deedToGroup, .abandonLand, .sellLand,
             .subdivideLand, .joinLand:
            return false
        default:
            return true
        }
    }
}

/// Control enablement for the admin sheet (Android readOnly /
/// enabled = canManage wiring, save also blocked while saving).
public struct ParcelAdminControlState: Equatable, Sendable {
    public let bannerVisible: Bool
    public let fieldsReadOnly: Bool
    public let saveEnabled: Bool
    public let flagTogglesEnabled: Bool
    public let accessControlsEnabled: Bool
    public let returnEnabled: Bool
    public let terraformEnabled: Bool
}

public enum ParcelAdminGatingPolicy {
    /// Second Life `llregionflags.h`: `REGION_FLAGS_ALLOW_PARCEL_CHANGES = (1ULL << 26)`.
    public static let regionFlagsAllowParcelChanges: UInt64 = 1 << 26

    // Exact Android strings_settings.xml copy.
    public static let waitingMessage =
        "Waiting for parcel data from the region\u{2026}"
    public static let readOnlyNotice =
        "Read-only: only the parcel owner or authorized group officers can modify parcel settings or return objects."
    public static let notAuthorizedMessage =
        "You do not have permission to edit this parcel."
    public static let savingMessage =
        "Waiting for simulator confirmation\u{2026}"
    public static let savedMessage =
        "Saved parcel properties (confirmed by simulator)."
    public static let permissionsConfirmedMessage =
        "Applied parcel permissions (confirmed by simulator)."
    public static let saveTimeoutMessage =
        "Update sent, but no simulator confirmation arrived yet."
    public static let readOnlyBannerAccessibilityId = "parcel_readonly_banner"

    private static func isZero(_ id: UUID?) -> Bool {
        guard let id else { return true }
        return id.uuidString == "00000000-0000-0000-0000-000000000000"
    }

    /// Android canManageParcel authority, with the defects
    /// above fixed: nil/negative parcel, then identity, then
    /// godlike, estate owner, direct owner, group officer.
    /// Public/unowned (nil or zero owner) is never manageable
    /// by a visitor.
    public static func authority(
        parcel: ParcelAdminParcel?,
        selfId: UUID?,
        groups: [ParcelAdminGroup],
        estateOwnerId: UUID? = nil,
        isGodlike: Bool = false
    ) -> ParcelAdminAuthority {
        guard let parcel, parcel.localId >= 0 else { return .none }
        guard let selfId, !isZero(selfId) else { return .none }
        if isGodlike { return .godlike }
        if let estateOwnerId, estateOwnerId == selfId { return .estateOwner }
        guard let owner = parcel.ownerId, !isZero(owner) else { return .none }
        if owner == selfId { return .owner }
        var candidates: [UUID] = [owner]
        if parcel.isGroupOwned, let groupId = parcel.groupId,
           !isZero(groupId), groupId != owner {
            candidates.append(groupId)
        }
        var powers: ParcelGroupPowers = []
        for group in groups where candidates.contains(group.id) {
            powers.formUnion(ParcelGroupPowers(rawValue: group.powers))
        }
        guard !powers.isDisjoint(with: .manageParcelMask) else { return .none }
        return .groupOfficer(powers: powers)
    }

    /// Banner-parity answer: any authority at all (Android
    /// any-single-mask-bit semantics for group officers).
    public static func canManageParcel(
        parcel: ParcelAdminParcel?,
        selfId: UUID?,
        groups: [ParcelAdminGroup],
        estateOwnerId: UUID? = nil,
        isGodlike: Bool = false
    ) -> Bool {
        authority(parcel: parcel, selfId: selfId, groups: groups,
                  estateOwnerId: estateOwnerId, isGodlike: isGodlike) != .none
    }

    /// Whether the resident holds `GP_LAND_DEED` power in `groupId` to
    /// buy land for that group or deed owned land to it.
    public static func canBuyForGroup(
        groupId: UUID?,
        groups: [ParcelAdminGroup]
    ) -> Bool {
        guard let groupId, !isZero(groupId) else { return false }
        for group in groups where group.id == groupId {
            let powers = ParcelGroupPowers(rawValue: group.powers)
            if powers.contains(.landDeed) {
                return true
            }
        }
        return false
    }

    /// Per-action gate the session verbs and controls use:
    /// owner/estate/godlike may do everything; a group officer
    /// needs the action's own bit (landAdmin covers land
    /// settings only). `subdivideLand` and `joinLand` also
    /// require `REGION_FLAGS_ALLOW_PARCEL_CHANGES` unless the
    /// resident is an estate owner, estate manager, or godlike.
    public static func canPerform(
        _ action: ParcelAdminAction,
        parcel: ParcelAdminParcel?,
        selfId: UUID?,
        groups: [ParcelAdminGroup],
        estateOwnerId: UUID? = nil,
        isGodlike: Bool = false,
        isEstateManager: Bool = false,
        regionFlags: UInt64 = ParcelAdminGatingPolicy.regionFlagsAllowParcelChanges
    ) -> Bool {
        let auth = authority(
            parcel: parcel,
            selfId: selfId,
            groups: groups,
            estateOwnerId: estateOwnerId,
            isGodlike: isGodlike
        )
        let isDivideOrJoin = action == .subdivideLand || action == .joinLand
        let regionAllowsParcelChanges = (regionFlags & Self.regionFlagsAllowParcelChanges) != 0

        if isDivideOrJoin {
            guard let parcel, parcel.localId >= 0,
                  let selfId, !isZero(selfId)
            else {
                return false
            }
            if auth == .godlike || auth == .estateOwner || isEstateManager {
                return true
            }
            guard regionAllowsParcelChanges else {
                return false
            }
            switch auth {
            case .owner:
                return true
            case .groupOfficer(let powers):
                return !powers.isDisjoint(with: action.requiredPowers)
            case .none:
                guard let owner = parcel.ownerId, !isZero(owner) else { return false }
                var candidates: [UUID] = [owner]
                if parcel.isGroupOwned, let groupId = parcel.groupId,
                   !isZero(groupId), groupId != owner {
                    candidates.append(groupId)
                }
                var powers: ParcelGroupPowers = []
                for group in groups where candidates.contains(group.id) {
                    powers.formUnion(ParcelGroupPowers(rawValue: group.powers))
                }
                return !powers.isDisjoint(with: action.requiredPowers)
            case .estateOwner, .godlike:
                return true
            }
        }

        switch auth {
        case .owner, .estateOwner, .godlike:
            return true
        case .groupOfficer(let powers):
            if action == .buyLand { return true }
            if !powers.isDisjoint(with: action.requiredPowers) { return true }
            return action.isLandSetting && powers.contains(.landAdmin)
        case .none:
            guard let parcel, parcel.localId >= 0,
                  let selfId, !isZero(selfId)
            else {
                return false
            }
            switch action {
            case .buyLand:
                return true
            case .buyForGroup:
                return groups.contains { group in
                    ParcelGroupPowers(rawValue: group.powers).contains(.landDeed)
                }
            case .deedToGroup, .abandonLand, .sellLand:
                guard let owner = parcel.ownerId, !isZero(owner) else { return false }
                var candidates: [UUID] = [owner]
                if parcel.isGroupOwned, let groupId = parcel.groupId,
                   !isZero(groupId), groupId != owner {
                    candidates.append(groupId)
                }
                var powers: ParcelGroupPowers = []
                for group in groups where candidates.contains(group.id) {
                    powers.formUnion(ParcelGroupPowers(rawValue: group.powers))
                }
                return !powers.isDisjoint(with: action.requiredPowers)
            default:
                return false
            }
        }
    }

    public static func controlState(canManage: Bool, saving: Bool) -> ParcelAdminControlState {
        ParcelAdminControlState(
            bannerVisible: !canManage,
            fieldsReadOnly: !canManage,
            saveEnabled: canManage && !saving,
            flagTogglesEnabled: canManage,
            accessControlsEnabled: canManage,
            returnEnabled: canManage,
            terraformEnabled: canManage
        )
    }
}

/// Simulator-sync save wait: Android captured
/// parcelPropertiesRevision before sending, waited up to 5s
/// for a greater revision, then reported confirmed or the
/// timeout copy; unauthorized sends never start a wait and
/// report notAuthorized instead. Same-parcel pin added.
public struct ParcelSaveSyncWait: Equatable, Sendable {
    public enum Outcome: Equatable, Sendable {
        case pending
        case confirmed
        case timedOut
        case notAuthorized
    }

    public static let timeoutSeconds: Double = 5.0

    public let parcelLocalId: Int
    public let baselineRevision: Int64
    public let startedAtMonotonic: Double

    public init(parcelLocalId: Int, baselineRevision: Int64,
                startedAtMonotonic: Double) {
        self.parcelLocalId = parcelLocalId
        self.baselineRevision = baselineRevision
        self.startedAtMonotonic = startedAtMonotonic
    }

    public var deadlineMonotonic: Double {
        startedAtMonotonic + Self.timeoutSeconds
    }

    public func outcome(revision: Int64, parcelLocalId: Int,
                        nowMonotonic: Double) -> Outcome {
        if nowMonotonic >= deadlineMonotonic { return .timedOut }
        if parcelLocalId == self.parcelLocalId && revision > baselineRevision {
            return .confirmed
        }
        return .pending
    }

    public static func message(for outcome: Outcome,
                               confirmedMessage: String) -> String {
        switch outcome {
        case .pending: return ParcelAdminGatingPolicy.savingMessage
        case .confirmed: return confirmedMessage
        case .timedOut: return ParcelAdminGatingPolicy.saveTimeoutMessage
        case .notAuthorized: return ParcelAdminGatingPolicy.notAuthorizedMessage
        }
    }
}
