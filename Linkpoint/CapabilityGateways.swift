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

// MARK: - Object Properties Gateway

/// Snapshot of in-world object metadata and sale terms returned when
/// `linkpoint_base` object-properties verbs are live.
struct ObjectPropertiesSnapshot: Equatable, Sendable {
    let localId: Int64
    let objectId: UUID?
    let name: String
    let description: String
    let creatorId: UUID?
    let ownerId: UUID?
    let saleType: Int
    let saleTypeLabel: String
    let salePrice: Int
}

/// Protocol-typed gateway for in-world object properties (`ObjectProperties` /
/// `RequestObjectPropertiesFamily`).
protocol ObjectPropertiesGateway {
    var capabilityStatus: CapabilityAvailability { get }

    /// Returns cached properties for `localId`, or `nil` when unlanded or
    /// unavailable (never fabricates object names or sale prices).
    func cachedProperties(localId: Int64, hasSession: Bool) -> ObjectPropertiesSnapshot?

    /// Requests fresh object properties from the simulator.
    func requestProperties(localId: Int64, hasSession: Bool) -> CapabilityAvailability
}

/// Default object-properties gateway while `linkpoint_base` object-property
/// verbs are unlanded on iOS.
struct PendingBaseObjectPropertiesGateway: ObjectPropertiesGateway {
    var capabilityStatus: CapabilityAvailability { .pendingBase }

    func cachedProperties(localId: Int64, hasSession: Bool) -> ObjectPropertiesSnapshot? {
        _ = (localId, hasSession)
        return nil
    }

    func requestProperties(localId: Int64, hasSession: Bool) -> CapabilityAvailability {
        _ = localId
        return hasSession ? .pendingBase : .unavailable
    }
}

// MARK: - Object Commerce Gateway

/// Protocol-typed gateway for in-world object purchases (`ObjectBuy` /
/// `buyObjectAsync`).
protocol ObjectCommerceGateway {
    var capabilityStatus: CapabilityAvailability { get }

    func buyObject(
        localId: Int64,
        saleType: Int,
        salePrice: Int,
        hasSession: Bool
    ) async -> BuyObjectResult
}

/// Default object-commerce gateway while `linkpoint_base` `buyObjectAsync`
/// is unlanded on iOS.
struct PendingBaseObjectCommerceGateway: ObjectCommerceGateway {
    static let pendingBaseNotice =
        "In-world object purchase requires linkpoint_base buyObjectAsync support (not yet available in this build)."

    var capabilityStatus: CapabilityAvailability { .pendingBase }

    func buyObject(
        localId: Int64,
        saleType: Int,
        salePrice: Int,
        hasSession: Bool
    ) async -> BuyObjectResult {
        _ = (localId, saleType, salePrice)
        guard hasSession else { return .disconnected }
        return .invalidSale(reason: Self.pendingBaseNotice)
    }
}

// MARK: - Task Inventory Gateway

/// Outcome returned by `TaskInventoryGateway` mutation operations.
enum TaskInventoryActionResult: Equatable, Sendable {
    case succeeded(String)
    case pendingBase(String)
    case noSession
    case failed(String)
}

/// Protocol-typed gateway for in-world task-inventory listing and mutations
/// (`requestTaskInventory`, `copyTaskInventory`, `wearFolderOutfitItems`,
/// `removeTaskInventoryItem`).
protocol TaskInventoryGateway {
    var capabilityStatus: CapabilityAvailability { get }

    /// Returns cached task-inventory items for `localId`, or `[]` when unlanded
    /// (never fabricates task-inventory rows).
    func cachedContents(localId: Int64, hasSession: Bool) -> [ShoppingTaskItem]?

    func requestContents(localId: Int64, hasSession: Bool) -> CapabilityAvailability
    func copyToInventory(localId: Int64, hasSession: Bool) -> TaskInventoryActionResult
    func copyAndWear(localId: Int64, hasSession: Bool) -> TaskInventoryActionResult
    func copyItem(localId: Int64, item: ShoppingTaskItem, hasSession: Bool) -> TaskInventoryActionResult
    func removeItem(localId: Int64, item: ShoppingTaskItem, hasSession: Bool) -> TaskInventoryActionResult
}

/// Default task-inventory gateway while `linkpoint_base` task-inventory verbs
/// are unlanded on iOS.
struct PendingBaseTaskInventoryGateway: TaskInventoryGateway {
    static let pendingBaseNotice =
        "Task inventory listing and mutations require linkpoint_base task-inventory verbs (not yet available in this build)."

    var capabilityStatus: CapabilityAvailability { .pendingBase }

    func cachedContents(localId: Int64, hasSession: Bool) -> [ShoppingTaskItem]? {
        _ = (localId, hasSession)
        return []
    }

    func requestContents(localId: Int64, hasSession: Bool) -> CapabilityAvailability {
        _ = localId
        return hasSession ? .pendingBase : .unavailable
    }

    func copyToInventory(localId: Int64, hasSession: Bool) -> TaskInventoryActionResult {
        _ = localId
        guard hasSession else { return .noSession }
        return .pendingBase(
            "Copy to Inventory requires linkpoint_base copyTaskInventory support (not yet available in this build)."
        )
    }

    func copyAndWear(localId: Int64, hasSession: Bool) -> TaskInventoryActionResult {
        _ = localId
        guard hasSession else { return .noSession }
        return .pendingBase(
            "Copy & Wear requires linkpoint_base wearFolderOutfitItems support (not yet available in this build)."
        )
    }

    func copyItem(localId: Int64, item: ShoppingTaskItem, hasSession: Bool) -> TaskInventoryActionResult {
        _ = localId
        guard hasSession else { return .noSession }
        return .pendingBase(
            "Copying \(item.name) requires linkpoint_base copyTaskInventory support (not yet available in this build)."
        )
    }

    func removeItem(localId: Int64, item: ShoppingTaskItem, hasSession: Bool) -> TaskInventoryActionResult {
        _ = localId
        guard hasSession else { return .noSession }
        return .pendingBase(
            "Removing \(item.name) requires linkpoint_base removeTaskInventoryItem support (not yet available in this build)."
        )
    }
}
