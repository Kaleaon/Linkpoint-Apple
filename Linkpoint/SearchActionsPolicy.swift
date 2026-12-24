// Mirror cycle 464 (iOS): pure policy mirror of Android PR #118
// feature 2c0aea4cd85c9b740b06e7dcfaaa337c1ebf2e4c "feat(search):
// wire parcel/event/group search actions and align group modal"
// (5 files +262/-38: ViewerHost, GridSearchScreen, ViewerSession,
// ProfileIntegrationTest, SplashGestureSearchParcelTest).
// Cycle 433 credited: ParcelInfo/EventInfo/JoinGroup wire IDs, 8s
// inspector waits, directory coords, inspector teleport label
// (MapSearchTeleportPolicy). This file is the remaining gap:
// teleportToParcel policy, host-scope launch survival, and the
// group-modal alignment copy/layout. iOS translation: touch,
// single-window sheet, safe areas, 48pt-equivalent targets
// (Android 48dp; iOS floor is 44pt, Android value kept).
// No live wiring: base session owns the codecs/session waits
// (U-67); views are callback-driven. UNVERIFIED-ON-APPLE.
import Foundation

public enum SearchActionsPolicy {
    // Android ViewerHost.teleportByRegionHandle default label.
    public static let defaultDestinationLabel = "Map Destination"
    // Android result-card action + group dialog buttons:
    // defaultMinSize(minHeight = 48.dp); 40dp is forbidden
    // (ProfileIntegrationTest asserts no "minHeight = 40.dp").
    public static let actionMinHeightPt: Double = 48
    public static let forbiddenActionMinHeightPt: Double = 40
    // Group modal scroll area: heightIn(max = 360.dp), was 320.
    public static let groupModalScrollMaxHeightPt: Double = 360
    public static let groupModalSpacingPt: Double = 12
    // Insignia header card: 56dp preview, 12dp padding/spacing.
    public static let insigniaSizePt: Double = 56
    public static let insigniaCardPaddingPt: Double = 12
    // Fee banner: padding h12/v8, spacing 8, 18dp Info icon.
    public static let feeBannerIconSizePt: Double = 18
    // ParcelInfo resolve wait is the cycle-433 inspector wait.
    public static let parcelInfoTimeoutSeconds =
        MapSearchTeleportPolicy.inspectorTimeoutSeconds

    // Accessibility identifiers = Android test tags, verbatim.
    public static let placeDialogTag = "grid_search_place_dialog"
    public static let placeTeleportTag = "grid_search_place_teleport"
    public static let placeOwnerProfileTag = "grid_search_place_owner_profile"
    public static let eventDialogTag = "grid_search_event_dialog"
    public static let eventTeleportTag = "grid_search_event_teleport"
    public static let eventHostProfileTag = "grid_search_event_host_profile"
    public static let groupDialogTag = "grid_search_group_dialog"
    public static let groupFounderProfileTag = "grid_search_group_founder_profile"
    public static let groupJoinTag = "grid_search_group_join"
    public static let groupJoinConfirmTag = "grid_search_group_join_confirm"
    public static let groupInviteOnlyTag = "grid_search_group_invite_only"

    private static func isBlank(_ s: String) -> Bool {
        s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // MARK: Host-scope launch survival (ViewerHost)

    //
    // Android launches teleportByRegionHandle / teleportToParcel
    // on the host scope, not the dialog composition scope, so
    // closing the search dialog does not cancel the teleport.
    // iOS equivalent: the caller owns the Task (app/host level),
    // never the sheet's .task; dismissal must not cancel it.
    public enum TeleportLaunchScope: Equatable {
        case hostScopeSurvivesDialogClose
    }

    public static let teleportLaunchScope =
        TeleportLaunchScope.hostScopeSurvivesDialogClose

    // Place/event dialog teleport routing (GridSearchScreen):
    // handle first via host, sim-name fallback, else no-op.
    // A zero handle is never launched (ViewerHost guard).
    public enum DialogTeleportRoute: Equatable {
        case hostByRegionHandle(handle: UInt64, x: Float, y: Float,
                                z: Float, label: String)
        case hostBySimName(name: String, x: Float, y: Float, z: Float)
        case none
    }

    public static func dialogTeleportRoute(
        name: String, simName: String,
        coords: MapSearchTeleportPolicy.DirectoryCoords
    ) -> DialogTeleportRoute {
        switch MapSearchTeleportPolicy.inspectorTeleport(
            name: name, simName: simName, coords: coords
        ) {
        case .byHandle(let handle, let x, let y, let z, let label):
            return .hostByRegionHandle(handle: handle, x: x, y: y,
                                       z: z, label: label)
        case .bySimName(let sim, let x, let y, let z):
            return .hostBySimName(name: sim, x: x, y: y, z: z)
        case .unavailable:
            return .none
        }
    }

    // MARK: teleportToParcel (ViewerSession)

    //
    // Order is Android's: connected (caller), RLVa location gate,
    // ParcelInfoRequest resolve (8s, cycle 433), then handle /
    // sim-name / unavailable. Notices are verbatim.
    public struct ParcelTeleportInfo: Equatable {
        public var name: String; public var simName: String
        public var localX: Float; public var localY: Float
        public var localZ: Float; public var regionHandle: UInt64
        public init(name: String, simName: String, localX: Float,
                    localY: Float, localZ: Float, regionHandle: UInt64) {
            self.name = name; self.simName = simName
            self.localX = localX; self.localY = localY
            self.localZ = localZ; self.regionHandle = regionHandle
        }
    }

    public enum ParcelTeleportDecision: Equatable {
        case byHandle(handle: UInt64, x: Float, y: Float, z: Float,
                      label: String)
        case bySimName(name: String, x: Float, y: Float, z: Float)
        case restrictedByRlva(notice: String)
        case parcelUnavailable(notice: String)
        case destinationUnavailable(notice: String)
    }

    public static let rlvaTeleportNotice =
        "Teleporting by location is restricted by RLVa"
    public static let parcelUnavailableNotice =
        "Parcel details unavailable for teleport"

    public static func teleportToParcelDecision(
        canTeleportLocation: Bool, info: ParcelTeleportInfo?
    ) -> ParcelTeleportDecision {
        if !canTeleportLocation {
            return .restrictedByRlva(notice: rlvaTeleportNotice)
        }
        guard let info = info else {
            return .parcelUnavailable(notice: parcelUnavailableNotice)
        }
        let shown = isBlank(info.name) ? info.simName : info.name
        let label = shown + " (" + String(Int(info.localX)) + ", "
            + String(Int(info.localY)) + ", " + String(Int(info.localZ)) + ")"
        if info.regionHandle != 0 {
            return .byHandle(handle: info.regionHandle, x: info.localX,
                             y: info.localY, z: info.localZ, label: label)
        }
        if !isBlank(info.simName) {
            return .bySimName(name: info.simName, x: info.localX,
                              y: info.localY, z: info.localZ)
        }
        return .destinationUnavailable(
            notice: "Destination coordinates unavailable for " + info.name
        )
    }

    // awaitGroupProfile is an alias of requestGroupProfileAsync
    // for directory inspectors; no separate wire behaviour.
    public static let groupProfileAlias = "awaitGroupProfile"

    // MARK: Group modal alignment (GridSearchScreen)

    public struct GroupModalProfile: Equatable {
        public var name: String; public var memberCount: Int
        public var roleCount: Int; public var openEnrollment: Bool
        public var membershipFee: Int; public var charter: String
        public var memberTitle: String
        public var insigniaId: UUID?; public var founderId: UUID?
        public init(name: String, memberCount: Int, roleCount: Int,
                    openEnrollment: Bool, membershipFee: Int,
                    charter: String, memberTitle: String,
                    insigniaId: UUID?, founderId: UUID?) {
            self.name = name; self.memberCount = memberCount
            self.roleCount = roleCount
            self.openEnrollment = openEnrollment
            self.membershipFee = membershipFee; self.charter = charter
            self.memberTitle = memberTitle
            self.insigniaId = CapabilityAssetSentinelPolicy.snapshotOrInsigniaId(insigniaId)
            self.founderId = founderId
        }
    }

    public static func groupTitle(_ p: GroupModalProfile) -> String {
        isBlank(p.name) ? "Group" : p.name
    }

    // Subtitle no longer carries roleCount (moved to header card).
    public static func groupSubtitle(_ p: GroupModalProfile) -> String {
        var s = String(p.memberCount) + " members · "
        s += p.openEnrollment ? "Open enrollment" : "Invite only"
        s += p.membershipFee > 0
            ? " · Fee: L$" + String(p.membershipFee) : " · Free"
        return s
    }

    public static func insigniaContentDescription(
        _ p: GroupModalProfile
    ) -> String {
        groupTitle(p) + " insignia"
    }

    public static func memberTitleLine(_ p: GroupModalProfile) -> String {
        "Member title: " + (isBlank(p.memberTitle) ? "—" : p.memberTitle)
    }

    public static func rolesLine(_ p: GroupModalProfile) -> String {
        String(p.roleCount) + " roles · "
            + (p.openEnrollment ? "Open enrollment" : "Invite only")
    }

    public static let charterHeading = "CHARTER"

    public static func charterText(_ p: GroupModalProfile) -> String {
        isBlank(p.charter) ? "No group charter provided." : p.charter
    }

    // Fee banner: only non-members of an open, fee-charging group.
    public static func feeBannerVisible(
        _ p: GroupModalProfile, isMember: Bool
    ) -> Bool {
        !isMember && p.openEnrollment && p.membershipFee > 0
    }

    public static func feeBannerText(
        _ p: GroupModalProfile, needsFeeConfirmation: Bool
    ) -> String {
        if needsFeeConfirmation {
            return "Confirm joining " + p.name + " for L$"
                + String(p.membershipFee)
                + ". Tap Confirm Join to proceed."
        }
        return "Joining this group charges a L$"
            + String(p.membershipFee) + " enrollment fee."
    }

    // Banner icon tint: tertiary while confirming, primary else.
    public enum FeeBannerTint: Equatable { case primary, tertiary }
    public static func feeBannerTint(
        needsFeeConfirmation: Bool
    ) -> FeeBannerTint {
        needsFeeConfirmation ? .tertiary : .primary
    }

    // Founder Profile: hidden during fee confirmation and when
    // founder is the null UUID; name falls back to "Founder".
    public static func founderButtonVisible(
        _ p: GroupModalProfile, needsFeeConfirmation: Bool
    ) -> Bool {
        !needsFeeConfirmation && p.founderId != nil
    }

    public static let founderButtonLabel = "Founder Profile"

    public static func founderDisplayName(knownName: String?) -> String {
        if let knownName = knownName, !isBlank(knownName) {
            return knownName
        }
        return "Founder"
    }

    public static func joinLabel(_ p: GroupModalProfile) -> String {
        p.membershipFee > 0
            ? "Join Group (L$" + String(p.membershipFee) + ")"
            : "Join Group"
    }

    // Pre-existing dialog actions the alignment reflows into
    // the FlowRow (labels/tags/status verbatim from Android).
    public static let groupActivateTag = "grid_search_group_activate"
    public static let groupChatTag = "grid_search_group_chat"
    public static let activateTagLabel = "Activate Tag"
    public static let groupChatLabel = "Group Chat"
    public static let inviteOnlyLabel = "Invite Only"

    public static func confirmJoinLabel(
        _ p: GroupModalProfile
    ) -> String {
        "Confirm Join (L$" + String(p.membershipFee) + ")"
    }

    public static func activatedTagMessage(
        _ p: GroupModalProfile
    ) -> String {
        "Activated tag for " + p.name
    }

    public static func groupChatStartedMessage(
        _ p: GroupModalProfile
    ) -> String {
        "Group chat started for " + p.name
    }

    public static func joinResultMessage(
        _ p: GroupModalProfile, ok: Bool
    ) -> String {
        ok ? "Joined " + p.name : "Could not join " + p.name
    }
}
