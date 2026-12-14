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

// MARK: - Resident Profile & Social Actions Gateway

/// Outcome returned by `ResidentProfileGateway` operations.
enum SocialProfileGatewayOutcome<Value> {
    case live(Value)
    case unsupported(String)
    case failed(String)
}

/// Protocol-typed gateway for resident profile fetching (`AgentProfile` cap /
/// `AvatarPropertiesRequest` UDP fallback), self-profile editing, friend
/// add/remove, teleport lure offers, and server mute-list sync.
protocol ResidentProfileGateway {
    var capabilityStatus: CapabilityAvailability { get }

    func fetchProfile(
        id: UUID,
        hasSession: Bool,
        completion: @escaping (SocialProfileGatewayOutcome<ResidentProfileDetails>) -> Void
    )

    func updateOwnProfile(
        agentId: UUID,
        draft: ResidentProfileEditDraft,
        hasSession: Bool,
        completion: @escaping (SocialProfileGatewayOutcome<ResidentProfileDetails?>) -> Void
    )

    func sendFriendRequest(
        toId: UUID,
        message: String,
        hasSession: Bool
    ) -> SocialProfileGatewayOutcome<Void>

    func removeFriend(
        friendId: UUID,
        hasSession: Bool
    ) -> SocialProfileGatewayOutcome<Void>

    func offerTeleport(
        toId: UUID,
        message: String,
        hasSession: Bool
    ) -> SocialProfileGatewayOutcome<Void>

    func requestMuteList(hasSession: Bool) -> SocialProfileGatewayOutcome<Void>

    func muteResident(
        id: UUID,
        name: String,
        hasSession: Bool
    ) -> SocialProfileGatewayOutcome<Void>

    func unmuteResident(
        id: UUID,
        name: String,
        hasSession: Bool
    ) -> SocialProfileGatewayOutcome<Void>
}

/// Default gateway used in pure-Swift tests or before `SessionBridge` wires
/// the live `linkpoint_base` implementation.
struct PendingBaseResidentProfileGateway: ResidentProfileGateway {
    var capabilityStatus: CapabilityAvailability { .pendingBase }

    func fetchProfile(
        id: UUID,
        hasSession: Bool,
        completion: @escaping (SocialProfileGatewayOutcome<ResidentProfileDetails>) -> Void
    ) {
        _ = id
        guard hasSession else {
            completion(.failed("Not connected to Second Life."))
            return
        }
        completion(.unsupported("Grid profile service is not connected."))
    }

    func updateOwnProfile(
        agentId: UUID,
        draft: ResidentProfileEditDraft,
        hasSession: Bool,
        completion: @escaping (SocialProfileGatewayOutcome<ResidentProfileDetails?>) -> Void
    ) {
        _ = (agentId, draft)
        guard hasSession else {
            completion(.failed("Not connected to Second Life."))
            return
        }
        completion(.unsupported("Profile editing is not available without an active grid connection."))
    }

    func sendFriendRequest(
        toId: UUID,
        message: String,
        hasSession: Bool
    ) -> SocialProfileGatewayOutcome<Void> {
        _ = (toId, message)
        guard hasSession else {
            return .failed("Not connected to Second Life.")
        }
        return .unsupported("Friend requests require an active grid connection.")
    }

    func removeFriend(
        friendId: UUID,
        hasSession: Bool
    ) -> SocialProfileGatewayOutcome<Void> {
        _ = friendId
        guard hasSession else {
            return .failed("Not connected to Second Life.")
        }
        return .unsupported("Removing friends requires an active grid connection.")
    }

    func offerTeleport(
        toId: UUID,
        message: String,
        hasSession: Bool
    ) -> SocialProfileGatewayOutcome<Void> {
        _ = (toId, message)
        guard hasSession else {
            return .failed("Not connected to Second Life.")
        }
        return .unsupported("Teleport offers require an active grid connection.")
    }

    func requestMuteList(hasSession: Bool) -> SocialProfileGatewayOutcome<Void> {
        guard hasSession else {
            return .failed("Not connected to Second Life.")
        }
        return .unsupported("Mute list sync requires an active grid connection.")
    }

    func muteResident(
        id: UUID,
        name: String,
        hasSession: Bool
    ) -> SocialProfileGatewayOutcome<Void> {
        _ = (id, name)
        guard hasSession else {
            return .failed("Not connected to Second Life.")
        }
        return .unsupported("Muting residents requires an active grid connection.")
    }

    func unmuteResident(
        id: UUID,
        name: String,
        hasSession: Bool
    ) -> SocialProfileGatewayOutcome<Void> {
        _ = (id, name)
        guard hasSession else {
            return .failed("Not connected to Second Life.")
        }
        return .unsupported("Unmuting residents requires an active grid connection.")
    }
}
