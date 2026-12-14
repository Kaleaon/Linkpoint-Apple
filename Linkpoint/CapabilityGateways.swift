// CapabilityGateways.swift — protocol-typed feature gateways for
// unlanded linkpoint-base capabilities (U-67 RecordingConsent,
// U-68 MotionInterpolation, U-69 AssetStreaming).
//
// Each domain store queries its typed capability gateway instead of
// embedding inline `.pendingBase` stubs in live session code. When
// `linkpoint-base` ships a capability, swapping in the live gateway
// implementation activates live behavior automatically with zero UI
// rewrites, while unlanded capabilities continue reporting honest
// `.pendingBase` status without fabricating grid state or frame ticks.

import Foundation

/// Honest availability status reported by a protocol-typed capability
/// gateway.
enum CapabilityAvailability: Equatable, Sendable {
    /// No active session or prerequisite is missing.
    case unavailable
    /// The iOS shell surface is wired, but `linkpoint-base` has not yet
    /// shipped the underlying core capability.
    case pendingBase
    /// The core capability is live and active.
    case available
}

// MARK: - Recording Consent Gateway (U-67)

/// Protocol-typed gateway for the U-67 recording-consent session flag
/// and nearby avatar ride-home snapshot.
protocol RecordingConsentGateway {
    /// Honest capability status for U-67 recording consent.
    var capabilityStatus: CapabilityAvailability { get }

    /// Push the stored consent value (`true` = consent, `false` = opt-out)
    /// into the core session flag once per login or on toggle flip.
    func pushRecordingConsent(_ consent: Bool, hasSession: Bool) -> RecordingConsentPushResult

    /// Read the nearby avatars' recording-consent ride-home snapshot.
    /// Returns an empty array when unlanded (never fabricates rows).
    func nearbyRecordingConsent(hasSession: Bool) -> [NearbyAvatarConsent]
}

/// Default U-67 gateway while B8.17 is unlanded in `linkpoint-base`.
struct PendingBaseRecordingConsentGateway: RecordingConsentGateway {
    var capabilityStatus: CapabilityAvailability { .pendingBase }

    func pushRecordingConsent(_ consent: Bool, hasSession: Bool) -> RecordingConsentPushResult {
        _ = consent
        guard hasSession else { return .noSession }
        return .pendingBase
    }

    func nearbyRecordingConsent(hasSession: Bool) -> [NearbyAvatarConsent] {
        _ = hasSession
        return []
    }
}

// MARK: - Motion Interpolation Gateway (U-68)

/// Protocol-typed gateway for the U-68 per-frame motion interpolation
/// tick and capability flag.
protocol MotionInterpolationGateway {
    /// Honest capability status for U-68 motion interpolation.
    var capabilityStatus: CapabilityAvailability { get }

    /// Mirrors the `motion_interpolation` capabilities key (`false` in M2
    /// while the base claim is unlanded).
    var isAvailable: Bool { get }

    /// Request one per-frame `lp_motion_tick()` from the Filament render loop.
    func requestMotionTick(hasSession: Bool) -> MotionTickResult
}

/// Default U-68 gateway while the U-68 base claim is unlanded in `linkpoint-base`.
struct PendingBaseMotionInterpolationGateway: MotionInterpolationGateway {
    var capabilityStatus: CapabilityAvailability { .pendingBase }

    var isAvailable: Bool { MotionInterpolation.capabilityAvailableInM2 }

    func requestMotionTick(hasSession: Bool) -> MotionTickResult {
        guard hasSession else { return .noSession }
        return .pendingBase
    }
}

// MARK: - Asset Streaming Gateway (U-69)

/// Protocol-typed gateway for the U-69 asset-streaming priority pump,
/// capabilities, and on-demand texture fetch.
protocol AssetStreamingGateway {
    /// Honest capability status for U-69 asset streaming.
    var capabilityStatus: CapabilityAvailability { get }

    /// Streaming capability flags (`lp_streaming_capabilities_json`).
    var capabilities: StreamingCapabilities { get }

    /// Request one per-frame `lp_streaming_tick()` beside `lp_motion_tick()`.
    func requestStreamingTick(hasSession: Bool) -> StreamingTickResult

    /// Request an on-demand texture fetch (`lp_streaming_fetch_now`).
    func fetchTextureNow(id: String, noAssetFetch: Bool, hasSession: Bool) -> OnDemandFetchResult
}

/// Default U-69 gateway while the U-69 priority surface is unlanded in
/// `linkpoint-base`.
struct PendingBaseAssetStreamingGateway: AssetStreamingGateway {
    var capabilityStatus: CapabilityAvailability { .pendingBase }

    var capabilities: StreamingCapabilities { .noneLive }

    func requestStreamingTick(hasSession: Bool) -> StreamingTickResult {
        guard hasSession else { return .noSession }
        return .pendingBase
    }

    func fetchTextureNow(id: String, noAssetFetch: Bool, hasSession: Bool) -> OnDemandFetchResult {
        guard !id.isEmpty else { return .invalidArgument }
        guard !noAssetFetch else { return .gateOn }
        guard hasSession else { return .unsupported }
        return .unsupported
    }
}

// MARK: - Directory Search & Group Enrollment Gateway

/// Outcome returned by `DirectorySearchGateway` operations.
enum DirectoryGatewayOutcome<Value> {
    case live(Value)
    case unsupported
    case failed(String)
}

/// Protocol-typed gateway for live directory search (`DirFindQuery` / `ParcelInfo` 54-55 /
/// `EventInfo` 179-180) and group enrollment (`JoinGroup` 343-344 / `ActivateGroup`).
protocol DirectorySearchGateway {
    var capabilityStatus: CapabilityAvailability { get }

    func searchDirectory(
        tab: GridSearchTab,
        query: String,
        hasSession: Bool,
        completion: @escaping (DirectoryGatewayOutcome<GridSearchResultsPage>) -> Void
    )

    func joinGroup(
        groupId: UUID,
        hasSession: Bool,
        completion: @escaping (DirectoryGatewayOutcome<Bool>) -> Void
    )

    func activateGroupTag(
        groupId: UUID,
        hasSession: Bool,
        completion: @escaping (DirectoryGatewayOutcome<Bool>) -> Void
    )
}

/// Default gateway when `linkpoint_base` has not yet exported live directory or
/// `JoinGroup` endpoints; signals `.unsupported` so `SessionBridge` cleanly falls
/// back to session caches without fabricating directory responses.
struct PendingBaseDirectorySearchGateway: DirectorySearchGateway {
    var capabilityStatus: CapabilityAvailability { .pendingBase }

    func searchDirectory(
        tab: GridSearchTab,
        query: String,
        hasSession: Bool,
        completion: @escaping (DirectoryGatewayOutcome<GridSearchResultsPage>) -> Void
    ) {
        _ = (tab, query)
        guard hasSession else {
            completion(.failed("Not connected to grid"))
            return
        }
        completion(.unsupported)
    }

    func joinGroup(
        groupId: UUID,
        hasSession: Bool,
        completion: @escaping (DirectoryGatewayOutcome<Bool>) -> Void
    ) {
        _ = groupId
        guard hasSession else {
            completion(.failed("Not connected to grid"))
            return
        }
        completion(.unsupported)
    }

    func activateGroupTag(
        groupId: UUID,
        hasSession: Bool,
        completion: @escaping (DirectoryGatewayOutcome<Bool>) -> Void
    ) {
        _ = groupId
        guard hasSession else {
            completion(.failed("Not connected to grid"))
            return
        }
        completion(.unsupported)
    }
}

// MARK: - Parcel Administration Gateway

/// Authority context supplied to `ParcelAdminGateway` so every mutation is
/// verified via `ParcelAdminGatingPolicy.canPerform` at the gateway boundary.
struct ParcelAdminAuthorityContext: Equatable, Sendable {
    let parcel: ParcelAdminParcel?
    let selfId: UUID?
    let groups: [ParcelAdminGroup]
    let estateOwnerId: UUID?
    let isGodlike: Bool

    init(
        parcel: ParcelAdminParcel?,
        selfId: UUID?,
        groups: [ParcelAdminGroup],
        estateOwnerId: UUID? = nil,
        isGodlike: Bool = false
    ) {
        self.parcel = parcel
        self.selfId = selfId
        self.groups = groups
        self.estateOwnerId = estateOwnerId
        self.isGodlike = isGodlike
    }

    func canPerform(_ action: ParcelAdminAction) -> Bool {
        ParcelAdminGatingPolicy.canPerform(
            action,
            parcel: parcel,
            selfId: selfId,
            groups: groups,
            estateOwnerId: estateOwnerId,
            isGodlike: isGodlike
        )
    }
}

/// Request payload for `updateParcelProperties`.
struct ParcelPropertiesUpdateRequest: Equatable, Sendable {
    let parcelLocalId: Int
    let name: String
    let descriptionText: String
    let musicUrl: String
    let mediaUrl: String
    let flags: Int?
    let requiredAction: ParcelAdminAction

    init(
        parcelLocalId: Int,
        name: String,
        descriptionText: String,
        musicUrl: String,
        mediaUrl: String,
        flags: Int? = nil,
        requiredAction: ParcelAdminAction = .editIdentity
    ) {
        self.parcelLocalId = parcelLocalId
        self.name = name
        self.descriptionText = descriptionText
        self.musicUrl = musicUrl
        self.mediaUrl = mediaUrl
        self.flags = flags
        self.requiredAction = requiredAction
    }
}

/// Request payload for `updateParcelAccessList`.
struct ParcelAccessListUpdateRequest: Equatable, Sendable {
    let parcelLocalId: Int
    let isBanList: Bool
    let entryIds: [UUID]

    var requiredAction: ParcelAdminAction {
        isBanList ? .manageBanned : .manageAllowed
    }
}

/// Object return scope for `returnParcelObjects`.
enum ParcelReturnObjectsMode: String, CaseIterable, Equatable, Sendable {
    case nonGroup
    case groupSet
    case groupOwned

    var requiredAction: ParcelAdminAction {
        switch self {
        case .nonGroup: return .returnNonGroup
        case .groupSet: return .returnGroupSet
        case .groupOwned: return .returnGroupOwned
        }
    }

    var label: String {
        switch self {
        case .nonGroup: return "Non-Group Objects"
        case .groupSet: return "Group-Set Objects"
        case .groupOwned: return "Group-Owned Objects"
        }
    }
}

/// Request payload for `returnParcelObjects`.
struct ParcelReturnObjectsRequest: Equatable, Sendable {
    let parcelLocalId: Int
    let mode: ParcelReturnObjectsMode
    let ownerIds: [UUID]

    init(
        parcelLocalId: Int,
        mode: ParcelReturnObjectsMode,
        ownerIds: [UUID] = []
    ) {
        self.parcelLocalId = parcelLocalId
        self.mode = mode
        self.ownerIds = ownerIds
    }
}

/// Outcome returned by `ParcelAdminGateway` mutations.
enum ParcelAdminGatewayOutcome: Equatable, Sendable {
    case sent
    case notAuthorized
    case unsupported(String)
    case failed(String)
}

/// Protocol-typed gateway for live parcel administration mutations
/// (`updateParcelProperties`, `updateParcelAccessList`, `returnParcelObjects`).
protocol ParcelAdminGateway {
    var capabilityStatus: CapabilityAvailability { get }

    func updateParcelProperties(
        _ request: ParcelPropertiesUpdateRequest,
        authority: ParcelAdminAuthorityContext,
        hasSession: Bool
    ) -> ParcelAdminGatewayOutcome

    func updateParcelAccessList(
        _ request: ParcelAccessListUpdateRequest,
        authority: ParcelAdminAuthorityContext,
        hasSession: Bool
    ) -> ParcelAdminGatewayOutcome

    func returnParcelObjects(
        _ request: ParcelReturnObjectsRequest,
        authority: ParcelAdminAuthorityContext,
        hasSession: Bool
    ) -> ParcelAdminGatewayOutcome
}

/// Default parcel administration gateway when `linkpoint_base` has not yet
/// exported parcel mutation verbs. Always enforces
/// `ParcelAdminGatingPolicy.canPerform` before reporting `.unsupported`.
struct PendingBaseParcelAdminGateway: ParcelAdminGateway {
    var capabilityStatus: CapabilityAvailability { .pendingBase }

    func updateParcelProperties(
        _ request: ParcelPropertiesUpdateRequest,
        authority: ParcelAdminAuthorityContext,
        hasSession: Bool
    ) -> ParcelAdminGatewayOutcome {
        guard authority.canPerform(request.requiredAction) else {
            return .notAuthorized
        }
        guard hasSession else {
            return .failed("Not connected to grid")
        }
        return .unsupported("Parcel property updates are pending linkpoint-base support.")
    }

    func updateParcelAccessList(
        _ request: ParcelAccessListUpdateRequest,
        authority: ParcelAdminAuthorityContext,
        hasSession: Bool
    ) -> ParcelAdminGatewayOutcome {
        guard authority.canPerform(request.requiredAction) else {
            return .notAuthorized
        }
        guard hasSession else {
            return .failed("Not connected to grid")
        }
        return .unsupported("Parcel access-list updates are pending linkpoint-base support.")
    }

    func returnParcelObjects(
        _ request: ParcelReturnObjectsRequest,
        authority: ParcelAdminAuthorityContext,
        hasSession: Bool
    ) -> ParcelAdminGatewayOutcome {
        guard authority.canPerform(request.mode.requiredAction) else {
            return .notAuthorized
        }
        guard hasSession else {
            return .failed("Not connected to grid")
        }
        return .unsupported("Parcel object returns are pending linkpoint-base support.")
    }
}
