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
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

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

    func searchDirectory(
        request: GridSearchRequest,
        hasSession: Bool,
        completion: @escaping (DirectoryGatewayOutcome<GridSearchResultsPage>) -> Void
    )

    func fetchPlaceDetails(
        parcelId: UUID,
        hasSession: Bool,
        completion: @escaping (DirectoryGatewayOutcome<GridSearchPlaceResult>) -> Void
    )

    func fetchEventDetails(
        eventId: UInt32,
        hasSession: Bool,
        completion: @escaping (DirectoryGatewayOutcome<GridSearchEventResult>) -> Void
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

    func fetchPlaceDetail(
        parcelId: UUID,
        hasSession: Bool,
        completion: @escaping (DirectoryGatewayOutcome<GridSearchPlaceResult>) -> Void
    )

    func fetchParcelInfo(
        parcelId: UUID,
        hasSession: Bool,
        completion: @escaping (DirectoryGatewayOutcome<GridSearchPlaceResult>) -> Void
    )

    func fetchEventDetail(
        eventId: UInt32,
        hasSession: Bool,
        completion: @escaping (DirectoryGatewayOutcome<GridSearchEventResult>) -> Void
    )

    func fetchEventInfo(
        eventId: UInt32,
        hasSession: Bool,
        completion: @escaping (DirectoryGatewayOutcome<GridSearchEventResult>) -> Void
    )

    func fetchGroupProfile(
        groupId: UUID,
        hasSession: Bool,
        completion: @escaping (DirectoryGatewayOutcome<GridSearchGroupResult>) -> Void
    )

    func fetchClassifiedDetail(
        classifiedId: UUID,
        hasSession: Bool,
        completion: @escaping (DirectoryGatewayOutcome<GridSearchClassifiedResult>) -> Void
    )
}

extension DirectorySearchGateway {
    func searchDirectory(
        request: GridSearchRequest,
        hasSession: Bool,
        completion: @escaping (DirectoryGatewayOutcome<GridSearchResultsPage>) -> Void
    ) {
        searchDirectory(tab: request.tab, query: request.query, hasSession: hasSession, completion: completion)
    }

    func fetchClassifiedDetail(
        classifiedId: UUID,
        hasSession: Bool,
        completion: @escaping (DirectoryGatewayOutcome<GridSearchClassifiedResult>) -> Void
    ) {
        _ = classifiedId
        guard hasSession else {
            completion(.failed("Not connected to grid"))
            return
        }
        completion(.unsupported)
    }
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

    func fetchPlaceDetails(
        parcelId: UUID,
        hasSession: Bool,
        completion: @escaping (DirectoryGatewayOutcome<GridSearchPlaceResult>) -> Void
    ) {
        _ = parcelId
        guard hasSession else {
            completion(.failed("Not connected to grid"))
            return
        }
        completion(.unsupported)
    }

    func fetchEventDetails(
        eventId: UInt32,
        hasSession: Bool,
        completion: @escaping (DirectoryGatewayOutcome<GridSearchEventResult>) -> Void
    ) {
        _ = eventId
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

    func fetchPlaceDetail(
        parcelId: UUID,
        hasSession: Bool,
        completion: @escaping (DirectoryGatewayOutcome<GridSearchPlaceResult>) -> Void
    ) {
        fetchParcelInfo(parcelId: parcelId, hasSession: hasSession, completion: completion)
    }

    func fetchParcelInfo(
        parcelId: UUID,
        hasSession: Bool,
        completion: @escaping (DirectoryGatewayOutcome<GridSearchPlaceResult>) -> Void
    ) {
        _ = parcelId
        guard hasSession else {
            completion(.failed("Not connected to grid"))
            return
        }
        completion(.unsupported)
    }

    func fetchEventDetail(
        eventId: UInt32,
        hasSession: Bool,
        completion: @escaping (DirectoryGatewayOutcome<GridSearchEventResult>) -> Void
    ) {
        fetchEventInfo(eventId: eventId, hasSession: hasSession, completion: completion)
    }

    func fetchEventInfo(
        eventId: UInt32,
        hasSession: Bool,
        completion: @escaping (DirectoryGatewayOutcome<GridSearchEventResult>) -> Void
    ) {
        _ = eventId
        guard hasSession else {
            completion(.failed("Not connected to grid"))
            return
        }
        completion(.unsupported)
    }

    func fetchGroupProfile(
        groupId: UUID,
        hasSession: Bool,
        completion: @escaping (DirectoryGatewayOutcome<GridSearchGroupResult>) -> Void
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
    let baseMask: Int64
    let ownerMask: Int64
    let groupMask: Int64
    let everyoneMask: Int64
    let nextOwnerMask: Int64
    let clickAction: Int

    init(
        localId: Int64,
        objectId: UUID?,
        name: String,
        description: String,
        creatorId: UUID?,
        ownerId: UUID?,
        saleType: Int,
        saleTypeLabel: String,
        salePrice: Int,
        baseMask: Int64 = 0,
        ownerMask: Int64 = 0,
        groupMask: Int64 = 0,
        everyoneMask: Int64 = 0,
        nextOwnerMask: Int64 = 0,
        clickAction: Int = 0
    ) {
        self.localId = localId
        self.objectId = objectId
        self.name = name
        self.description = description
        self.creatorId = creatorId
        self.ownerId = ownerId
        self.saleType = saleType
        self.saleTypeLabel = saleTypeLabel
        self.salePrice = salePrice
        self.baseMask = baseMask
        self.ownerMask = ownerMask
        self.groupMask = groupMask
        self.everyoneMask = everyoneMask
        self.nextOwnerMask = nextOwnerMask
        self.clickAction = clickAction
    }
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

/// Live object-properties gateway backed by `ViewerSession.propertiesStore` and
/// `requestObjectProperties(ids:requestFlags:)`. Never fabricates metadata when
/// disconnected or when properties have not yet arrived.
struct LiveObjectPropertiesGateway: ObjectPropertiesGateway {
    private let hasSessionProvider: () -> Bool
    private let supportsObjectPropertiesProvider: () -> Bool
    private let cachedPropertiesProvider: (Int64) -> ObjectPropertiesSnapshot?
    private let requestPropertiesHandler: (Int64) -> Bool

    init(
        hasSessionProvider: @escaping () -> Bool,
        supportsObjectPropertiesProvider: @escaping () -> Bool = { true },
        cachedPropertiesProvider: @escaping (Int64) -> ObjectPropertiesSnapshot?,
        requestPropertiesHandler: @escaping (Int64) -> Bool
    ) {
        self.hasSessionProvider = hasSessionProvider
        self.supportsObjectPropertiesProvider = supportsObjectPropertiesProvider
        self.cachedPropertiesProvider = cachedPropertiesProvider
        self.requestPropertiesHandler = requestPropertiesHandler
    }

    var capabilityStatus: CapabilityAvailability {
        guard hasSessionProvider() else { return .unavailable }
        return supportsObjectPropertiesProvider() ? .available : .pendingBase
    }

    func cachedProperties(localId: Int64, hasSession: Bool) -> ObjectPropertiesSnapshot? {
        guard hasSession, hasSessionProvider(), supportsObjectPropertiesProvider() else {
            return nil
        }
        return cachedPropertiesProvider(localId)
    }

    func requestProperties(localId: Int64, hasSession: Bool) -> CapabilityAvailability {
        guard hasSession, hasSessionProvider() else { return .unavailable }
        guard supportsObjectPropertiesProvider() else { return .pendingBase }
        return requestPropertiesHandler(localId) ? .available : .pendingBase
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
        "In-world object purchases are not available in this build yet."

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

/// Live object-commerce gateway backed by `linkpoint_base` object purchase
/// verbs when the linked binary exposes them.
struct LiveObjectCommerceGateway: ObjectCommerceGateway {
    private let hasSessionProvider: () -> Bool
    private let supportsBuyProvider: () -> Bool
    private let buyHandler: (Int64, Int, Int) async -> BuyObjectResult

    init(
        hasSessionProvider: @escaping () -> Bool,
        supportsBuyProvider: @escaping () -> Bool = { true },
        buyHandler: @escaping (Int64, Int, Int) async -> BuyObjectResult
    ) {
        self.hasSessionProvider = hasSessionProvider
        self.supportsBuyProvider = supportsBuyProvider
        self.buyHandler = buyHandler
    }

    var capabilityStatus: CapabilityAvailability {
        guard hasSessionProvider() else { return .unavailable }
        return supportsBuyProvider() ? .available : .pendingBase
    }

    func buyObject(
        localId: Int64,
        saleType: Int,
        salePrice: Int,
        hasSession: Bool
    ) async -> BuyObjectResult {
        guard hasSession, hasSessionProvider() else { return .disconnected }
        guard supportsBuyProvider() else {
            return .invalidSale(reason: PendingBaseObjectCommerceGateway.pendingBaseNotice)
        }
        return await buyHandler(localId, saleType, salePrice)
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
        "Viewing and editing object contents is not available in this build yet."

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
            "Copying object contents to Inventory is not available in this build yet."
        )
    }

    func copyAndWear(localId: Int64, hasSession: Bool) -> TaskInventoryActionResult {
        _ = localId
        guard hasSession else { return .noSession }
        return .pendingBase(
            "Copy & Wear is not available in this build yet."
        )
    }

    func copyItem(localId: Int64, item: ShoppingTaskItem, hasSession: Bool) -> TaskInventoryActionResult {
        _ = localId
        guard hasSession else { return .noSession }
        return .pendingBase(
            "Copying \(item.name) to Inventory is not available in this build yet."
        )
    }

    func removeItem(localId: Int64, item: ShoppingTaskItem, hasSession: Bool) -> TaskInventoryActionResult {
        _ = localId
        guard hasSession else { return .noSession }
        return .pendingBase(
            "Removing \(item.name) from object contents is not available in this build yet."
        )
    }
}

/// Live task-inventory gateway backed by `linkpoint_base` session verbs when
/// the linked binary exposes them, falling back cleanly per capability when
/// individual verbs are absent.
struct LiveTaskInventoryGateway: TaskInventoryGateway {
    private let hasSessionProvider: () -> Bool
    private let supportsReadProvider: () -> Bool
    private let supportsCopyProvider: () -> Bool
    private let supportsRemoveProvider: () -> Bool
    private let cachedContentsProvider: (Int64) -> [ShoppingTaskItem]?
    private let requestContentsHandler: (Int64) -> Bool
    private let copyToInventoryHandler: (Int64) -> TaskInventoryActionResult
    private let copyAndWearHandler: (Int64) -> TaskInventoryActionResult
    private let copyItemHandler: (Int64, ShoppingTaskItem) -> TaskInventoryActionResult
    private let removeItemHandler: (Int64, ShoppingTaskItem) -> TaskInventoryActionResult

    init(
        hasSessionProvider: @escaping () -> Bool,
        supportsReadProvider: @escaping () -> Bool = { true },
        supportsCopyProvider: @escaping () -> Bool = { true },
        supportsRemoveProvider: @escaping () -> Bool = { true },
        cachedContentsProvider: @escaping (Int64) -> [ShoppingTaskItem]?,
        requestContentsHandler: @escaping (Int64) -> Bool,
        copyToInventoryHandler: @escaping (Int64) -> TaskInventoryActionResult,
        copyAndWearHandler: @escaping (Int64) -> TaskInventoryActionResult,
        copyItemHandler: @escaping (Int64, ShoppingTaskItem) -> TaskInventoryActionResult,
        removeItemHandler: @escaping (Int64, ShoppingTaskItem) -> TaskInventoryActionResult
    ) {
        self.hasSessionProvider = hasSessionProvider
        self.supportsReadProvider = supportsReadProvider
        self.supportsCopyProvider = supportsCopyProvider
        self.supportsRemoveProvider = supportsRemoveProvider
        self.cachedContentsProvider = cachedContentsProvider
        self.requestContentsHandler = requestContentsHandler
        self.copyToInventoryHandler = copyToInventoryHandler
        self.copyAndWearHandler = copyAndWearHandler
        self.copyItemHandler = copyItemHandler
        self.removeItemHandler = removeItemHandler
    }

    var capabilityStatus: CapabilityAvailability {
        guard hasSessionProvider() else { return .unavailable }
        return supportsReadProvider() ? .available : .pendingBase
    }

    func cachedContents(localId: Int64, hasSession: Bool) -> [ShoppingTaskItem]? {
        guard hasSession, hasSessionProvider() else { return nil }
        guard supportsReadProvider() else { return [] }
        return cachedContentsProvider(localId)
    }

    func requestContents(localId: Int64, hasSession: Bool) -> CapabilityAvailability {
        guard hasSession, hasSessionProvider() else { return .unavailable }
        guard supportsReadProvider() else { return .pendingBase }
        return requestContentsHandler(localId) ? .available : .unavailable
    }

    func copyToInventory(localId: Int64, hasSession: Bool) -> TaskInventoryActionResult {
        guard hasSession, hasSessionProvider() else { return .noSession }
        guard supportsCopyProvider() else {
            return .pendingBase(
                "Copying object contents to Inventory is not available in this build yet."
            )
        }
        return copyToInventoryHandler(localId)
    }

    func copyAndWear(localId: Int64, hasSession: Bool) -> TaskInventoryActionResult {
        guard hasSession, hasSessionProvider() else { return .noSession }
        guard supportsCopyProvider() else {
            return .pendingBase(
                "Copy & Wear is not available in this build yet."
            )
        }
        return copyAndWearHandler(localId)
    }

    func copyItem(localId: Int64, item: ShoppingTaskItem, hasSession: Bool) -> TaskInventoryActionResult {
        guard hasSession, hasSessionProvider() else { return .noSession }
        guard supportsCopyProvider() else {
            return .pendingBase(
                "Copying \(item.name) to Inventory is not available in this build yet."
            )
        }
        return copyItemHandler(localId, item)
    }

    func removeItem(localId: Int64, item: ShoppingTaskItem, hasSession: Bool) -> TaskInventoryActionResult {
        guard hasSession, hasSessionProvider() else { return .noSession }
        guard supportsRemoveProvider() else {
            return .pendingBase(
                "Removing \(item.name) from object contents is not available in this build yet."
            )
        }
        return removeItemHandler(localId, item)
    }
}

// MARK: - Resident Profile & Social Actions Gateway

/// Outcome returned by `ResidentProfileGateway` operations.
enum SocialProfileGatewayOutcome<Value> {
    case live(Value)
    case unsupported(String)
    case failed(String)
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

// MARK: - Live Capability-Negotiated Gateways

/// Live U-67 gateway backed by `linkpoint-base` recording-consent session verbs.
struct LiveRecordingConsentGateway: RecordingConsentGateway {
    private let hasSessionProvider: () -> Bool
    private let pushHandler: (Bool) -> Bool
    private let nearbyHandler: () -> [NearbyAvatarConsent]

    init(
        hasSessionProvider: @escaping () -> Bool,
        pushHandler: @escaping (Bool) -> Bool,
        nearbyHandler: @escaping () -> [NearbyAvatarConsent]
    ) {
        self.hasSessionProvider = hasSessionProvider
        self.pushHandler = pushHandler
        self.nearbyHandler = nearbyHandler
    }

    var capabilityStatus: CapabilityAvailability {
        hasSessionProvider() ? .available : .unavailable
    }

    func pushRecordingConsent(_ consent: Bool, hasSession: Bool) -> RecordingConsentPushResult {
        guard hasSession else { return .noSession }
        return pushHandler(consent) ? .pushed : .pendingBase
    }

    func nearbyRecordingConsent(hasSession: Bool) -> [NearbyAvatarConsent] {
        guard hasSession else { return [] }
        return nearbyHandler()
    }
}

/// Live U-68 gateway backed by `linkpoint-base` per-frame `motionTick`.
struct LiveMotionInterpolationGateway: MotionInterpolationGateway {
    private let hasSessionProvider: () -> Bool
    private let tickHandler: () -> Bool

    init(
        hasSessionProvider: @escaping () -> Bool,
        tickHandler: @escaping () -> Bool
    ) {
        self.hasSessionProvider = hasSessionProvider
        self.tickHandler = tickHandler
    }

    var capabilityStatus: CapabilityAvailability {
        hasSessionProvider() ? .available : .unavailable
    }

    var isAvailable: Bool {
        hasSessionProvider()
    }

    func requestMotionTick(hasSession: Bool) -> MotionTickResult {
        guard hasSession else { return .noSession }
        return tickHandler() ? .ticked : .pendingBase
    }
}

/// Native Swift U-69 gateway wrapping `TextureFetchSource` (e.g.
/// `ViewerAssetTextureFetchSource`) and advertising `.available` whenever
/// the region exposes a policy-compliant `ViewerAsset` capability URL.
final class LiveViewerAssetStreamingGateway: AssetStreamingGateway {
    private let textureFetchSource: any TextureFetchSource
    private let capabilityUrlProvider: () -> String?
    private let endpointPolicyProvider: () -> EndpointSecurityPolicy
    private let hasSessionProvider: () -> Bool
    private let defaultTargetMaxDimension: Int

    private let lock = NSLock()
    private var inFlightIds: Set<UUID> = []

    init(
        textureFetchSource: any TextureFetchSource,
        capabilityUrlProvider: @escaping () -> String?,
        endpointPolicyProvider: @escaping () -> EndpointSecurityPolicy = { .publicOnly },
        hasSessionProvider: @escaping () -> Bool,
        defaultTargetMaxDimension: Int = 1024
    ) {
        self.textureFetchSource = textureFetchSource
        self.capabilityUrlProvider = capabilityUrlProvider
        self.endpointPolicyProvider = endpointPolicyProvider
        self.hasSessionProvider = hasSessionProvider
        self.defaultTargetMaxDimension = max(defaultTargetMaxDimension, 64)
    }

    private func validatedViewerAssetURL() -> URL? {
        guard let raw = capabilityUrlProvider()?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return nil
        }
        let policy = endpointPolicyProvider()
        guard let url = try? policy.validateUrl(raw) else { return nil }
        if !policy.isCapabilitySchemeAllowed(url) {
            return nil
        }
        return url
    }

    var capabilityStatus: CapabilityAvailability {
        guard hasSessionProvider(), validatedViewerAssetURL() != nil else {
            return .unavailable
        }
        return .available
    }

    var capabilities: StreamingCapabilities {
        guard capabilityStatus == .available else { return .noneLive }
        return StreamingCapabilities(onDemand: true)
    }

    func requestStreamingTick(hasSession: Bool) -> StreamingTickResult {
        guard hasSession else { return .noSession }
        return validatedViewerAssetURL() != nil ? .ticked : .pendingBase
    }

    func fetchTextureNow(id: String, noAssetFetch: Bool, hasSession: Bool) -> OnDemandFetchResult {
        let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let uuid = UUID(uuidString: trimmed) else {
            return .invalidArgument
        }
        guard !noAssetFetch else { return .gateOn }
        guard hasSession, validatedViewerAssetURL() != nil else {
            return .unsupported
        }

        lock.lock()
        if inFlightIds.contains(uuid) {
            lock.unlock()
            return .queued
        }
        inFlightIds.insert(uuid)
        lock.unlock()

        let started = textureFetchSource.observeFullAsync(
            id: uuid,
            targetMaxDimension: defaultTargetMaxDimension,
            highPriority: true,
            onReady: { [weak self] _ in
                self?.clearInFlight(uuid)
            },
            onFailed: { [weak self] in
                self?.clearInFlight(uuid)
            }
        )
        if !started {
            clearInFlight(uuid)
            return .unsupported
        }
        return .queued
    }

    private func clearInFlight(_ id: UUID) {
        lock.lock()
        inFlightIds.remove(id)
        lock.unlock()
    }
}

/// Live directory search and group enrollment gateway backed by `linkpoint-base`
/// UDP session verbs (`searchPeople`, `searchPlaces`, `searchEvents`, `joinGroup`,
/// `activateGroup`).
struct LiveDirectorySearchGateway: DirectorySearchGateway {
    private let hasSessionProvider: () -> Bool
    private let searchHandler: (GridSearchTab, String, @escaping (DirectoryGatewayOutcome<GridSearchResultsPage>) -> Void) -> Void
    private let requestSearchHandler: ((GridSearchRequest, @escaping (DirectoryGatewayOutcome<GridSearchResultsPage>) -> Void) -> Void)?
    private let placeDetailsHandler: ((UUID, @escaping (DirectoryGatewayOutcome<GridSearchPlaceResult>) -> Void) -> Void)?
    private let eventDetailsHandler: ((UInt32, @escaping (DirectoryGatewayOutcome<GridSearchEventResult>) -> Void) -> Void)?
    private let joinGroupHandler: (UUID, @escaping (DirectoryGatewayOutcome<Bool>) -> Void) -> Void
    private let activateGroupTagHandler: (UUID, @escaping (DirectoryGatewayOutcome<Bool>) -> Void) -> Void
    private let placeDetailHandler: ((UUID, @escaping (DirectoryGatewayOutcome<GridSearchPlaceResult>) -> Void) -> Void)?
    private let eventDetailHandler: ((UInt32, @escaping (DirectoryGatewayOutcome<GridSearchEventResult>) -> Void) -> Void)?
    private let parcelInfoHandler: (UUID, @escaping (DirectoryGatewayOutcome<GridSearchPlaceResult>) -> Void) -> Void
    private let eventInfoHandler: (UInt32, @escaping (DirectoryGatewayOutcome<GridSearchEventResult>) -> Void) -> Void
    private let groupProfileHandler: (UUID, @escaping (DirectoryGatewayOutcome<GridSearchGroupResult>) -> Void) -> Void
    private let classifiedDetailHandler: ((UUID, @escaping (DirectoryGatewayOutcome<GridSearchClassifiedResult>) -> Void) -> Void)?

    init(
        hasSessionProvider: @escaping () -> Bool,
        searchHandler: @escaping (GridSearchTab, String, @escaping (DirectoryGatewayOutcome<GridSearchResultsPage>) -> Void) -> Void,
        requestSearchHandler: ((GridSearchRequest, @escaping (DirectoryGatewayOutcome<GridSearchResultsPage>) -> Void) -> Void)? = nil,
        placeDetailsHandler: ((UUID, @escaping (DirectoryGatewayOutcome<GridSearchPlaceResult>) -> Void) -> Void)? = nil,
        eventDetailsHandler: ((UInt32, @escaping (DirectoryGatewayOutcome<GridSearchEventResult>) -> Void) -> Void)? = nil,
        joinGroupHandler: @escaping (UUID, @escaping (DirectoryGatewayOutcome<Bool>) -> Void) -> Void,
        activateGroupTagHandler: @escaping (UUID, @escaping (DirectoryGatewayOutcome<Bool>) -> Void) -> Void,
        placeDetailHandler: ((UUID, @escaping (DirectoryGatewayOutcome<GridSearchPlaceResult>) -> Void) -> Void)? = nil,
        eventDetailHandler: ((UInt32, @escaping (DirectoryGatewayOutcome<GridSearchEventResult>) -> Void) -> Void)? = nil,
        parcelInfoHandler: @escaping (UUID, @escaping (DirectoryGatewayOutcome<GridSearchPlaceResult>) -> Void) -> Void = { _, completion in
            completion(.unsupported)
        },
        eventInfoHandler: @escaping (UInt32, @escaping (DirectoryGatewayOutcome<GridSearchEventResult>) -> Void) -> Void = { _, completion in
            completion(.unsupported)
        },
        groupProfileHandler: @escaping (UUID, @escaping (DirectoryGatewayOutcome<GridSearchGroupResult>) -> Void) -> Void = { _, completion in
            completion(.unsupported)
        },
        classifiedDetailHandler: ((UUID, @escaping (DirectoryGatewayOutcome<GridSearchClassifiedResult>) -> Void) -> Void)? = nil
    ) {
        self.hasSessionProvider = hasSessionProvider
        self.searchHandler = searchHandler
        self.requestSearchHandler = requestSearchHandler
        self.placeDetailsHandler = placeDetailsHandler
        self.eventDetailsHandler = eventDetailsHandler
        self.joinGroupHandler = joinGroupHandler
        self.activateGroupTagHandler = activateGroupTagHandler
        self.placeDetailHandler = placeDetailHandler
        self.eventDetailHandler = eventDetailHandler
        self.parcelInfoHandler = parcelInfoHandler
        self.eventInfoHandler = eventInfoHandler
        self.groupProfileHandler = groupProfileHandler
        self.classifiedDetailHandler = classifiedDetailHandler
    }

    var capabilityStatus: CapabilityAvailability {
        hasSessionProvider() ? .available : .unavailable
    }

    func searchDirectory(
        tab: GridSearchTab,
        query: String,
        hasSession: Bool,
        completion: @escaping (DirectoryGatewayOutcome<GridSearchResultsPage>) -> Void
    ) {
        guard hasSession else {
            completion(.failed("Not connected to grid"))
            return
        }
        searchHandler(tab, query, completion)
    }

    func searchDirectory(
        request: GridSearchRequest,
        hasSession: Bool,
        completion: @escaping (DirectoryGatewayOutcome<GridSearchResultsPage>) -> Void
    ) {
        guard hasSession else {
            completion(.failed("Not connected to grid"))
            return
        }
        if let requestSearchHandler {
            requestSearchHandler(request, completion)
            return
        }
        searchHandler(request.tab, request.query, completion)
    }

    func fetchClassifiedDetail(
        classifiedId: UUID,
        hasSession: Bool,
        completion: @escaping (DirectoryGatewayOutcome<GridSearchClassifiedResult>) -> Void
    ) {
        guard hasSession else {
            completion(.failed("Not connected to grid"))
            return
        }
        guard let classifiedDetailHandler else {
            completion(.unsupported)
            return
        }
        classifiedDetailHandler(classifiedId, completion)
    }

    func fetchPlaceDetails(
        parcelId: UUID,
        hasSession: Bool,
        completion: @escaping (DirectoryGatewayOutcome<GridSearchPlaceResult>) -> Void
    ) {
        guard hasSession else {
            completion(.failed("Not connected to grid"))
            return
        }
        guard let placeDetailsHandler else {
            completion(.unsupported)
            return
        }
        placeDetailsHandler(parcelId, completion)
    }

    func fetchEventDetails(
        eventId: UInt32,
        hasSession: Bool,
        completion: @escaping (DirectoryGatewayOutcome<GridSearchEventResult>) -> Void
    ) {
        guard hasSession else {
            completion(.failed("Not connected to grid"))
            return
        }
        guard let eventDetailsHandler else {
            completion(.unsupported)
            return
        }
        eventDetailsHandler(eventId, completion)
    }

    func joinGroup(
        groupId: UUID,
        hasSession: Bool,
        completion: @escaping (DirectoryGatewayOutcome<Bool>) -> Void
    ) {
        guard hasSession else {
            completion(.failed("Not connected to grid"))
            return
        }
        joinGroupHandler(groupId, completion)
    }

    func activateGroupTag(
        groupId: UUID,
        hasSession: Bool,
        completion: @escaping (DirectoryGatewayOutcome<Bool>) -> Void
    ) {
        guard hasSession else {
            completion(.failed("Not connected to grid"))
            return
        }
        activateGroupTagHandler(groupId, completion)
    }

    func fetchPlaceDetail(
        parcelId: UUID,
        hasSession: Bool,
        completion: @escaping (DirectoryGatewayOutcome<GridSearchPlaceResult>) -> Void
    ) {
        guard hasSession else {
            completion(.failed("Not connected to grid"))
            return
        }
        if let placeDetailHandler {
            placeDetailHandler(parcelId, completion)
            return
        }
        parcelInfoHandler(parcelId, completion)
    }

    func fetchParcelInfo(
        parcelId: UUID,
        hasSession: Bool,
        completion: @escaping (DirectoryGatewayOutcome<GridSearchPlaceResult>) -> Void
    ) {
        guard hasSession else {
            completion(.failed("Not connected to grid"))
            return
        }
        parcelInfoHandler(parcelId, completion)
    }

    func fetchEventDetail(
        eventId: UInt32,
        hasSession: Bool,
        completion: @escaping (DirectoryGatewayOutcome<GridSearchEventResult>) -> Void
    ) {
        guard hasSession else {
            completion(.failed("Not connected to grid"))
            return
        }
        if let eventDetailHandler {
            eventDetailHandler(eventId, completion)
            return
        }
        eventInfoHandler(eventId, completion)
    }

    func fetchEventInfo(
        eventId: UInt32,
        hasSession: Bool,
        completion: @escaping (DirectoryGatewayOutcome<GridSearchEventResult>) -> Void
    ) {
        guard hasSession else {
            completion(.failed("Not connected to grid"))
            return
        }
        eventInfoHandler(eventId, completion)
    }

    func fetchGroupProfile(
        groupId: UUID,
        hasSession: Bool,
        completion: @escaping (DirectoryGatewayOutcome<GridSearchGroupResult>) -> Void
    ) {
        guard hasSession else {
            completion(.failed("Not connected to grid"))
            return
        }
        groupProfileHandler(groupId, completion)
    }
}

// MARK: - Resident Profile Gateway (AgentProfile HTTP/LLSD + OpenSim UDP Fallback)

/// Parsed grid-fetched resident profile payload returned by `ResidentProfileGateway`.
struct ResidentProfilePayload: Equatable, Sendable {
    let id: UUID
    let bio: String?
    let firstLifeBio: String?
    let bornOn: String?
    let isOnline: Bool?
    let groups: [String]
}

/// Outcome returned by `ResidentProfileGateway.fetchProfile`.
enum ResidentProfileFetchOutcome: Equatable, Sendable {
    case loaded(ResidentProfilePayload)
    case unavailable(String)
}

/// Bounded parallel batcher for resident profile detail requests (picks and
/// classifieds) that caps active simulator calls while preserving summary order.
enum ResidentProfileDetailBatcher {
    static let maxDetailConcurrency = 4
    static let maxDetailItems = 12

    /// Runs `operation` across `items` with at most `maxConcurrency` child tasks
    /// in flight at once, returning non-nil results in the exact order of `items`.
    static func mapOrdered<Input, Output: Sendable>(
        _ items: [Input],
        maxConcurrency: Int = maxDetailConcurrency,
        operation: @escaping @Sendable (Input) async -> Output?
    ) async -> [Output] {
        guard !items.isEmpty else { return [] }
        let limit = max(1, min(maxConcurrency, items.count))
        return await withTaskGroup(of: (Int, Output?).self) { group in
            var results = [Output?](repeating: nil, count: items.count)
            var nextIndex = 0

            while nextIndex < limit {
                let index = nextIndex
                let item = items[index]
                nextIndex += 1
                group.addTask {
                    await (index, operation(item))
                }
            }

            while let (index, output) = await group.next() {
                results[index] = output
                if nextIndex < items.count {
                    let indexToRun = nextIndex
                    let item = items[indexToRun]
                    nextIndex += 1
                    group.addTask {
                        await (indexToRun, operation(item))
                    }
                }
            }

            return results.compactMap { $0 }
        }
    }
}

/// Protocol-typed gateway for resident profiles and social verbs:
/// queries the Second Life `AgentProfile` HTTP/LLSD capability when advertised
/// (with `linkpoint-base` UDP `AvatarPropertiesRequest` fallback on OpenSimulator),
/// and exposes self-profile editing, friend add/remove, teleport lure offers,
/// and server mute-list sync.
protocol ResidentProfileGateway {
    var capabilityStatus: CapabilityAvailability { get }

    func fetchProfile(avatarId: UUID, hasSession: Bool) async -> ResidentProfileFetchOutcome

    func fetchProfile(
        id: UUID,
        hasSession: Bool,
        completion: @escaping (SocialProfileGatewayOutcome<ResidentProfileDetails>) -> Void
    )

    func fetchProfileSummary(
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

    func savePick(
        agentId: UUID,
        draft: ResidentProfilePickDraft,
        hasSession: Bool
    ) async -> SocialProfileGatewayOutcome<ResidentProfileDetails?>

    func deletePick(
        agentId: UUID,
        pickId: UUID,
        hasSession: Bool
    ) async -> SocialProfileGatewayOutcome<ResidentProfileDetails?>

    func saveClassified(
        agentId: UUID,
        draft: ResidentProfileClassifiedDraft,
        hasSession: Bool
    ) async -> SocialProfileGatewayOutcome<ResidentProfileDetails?>

    func deleteClassified(
        agentId: UUID,
        classifiedId: UUID,
        hasSession: Bool
    ) async -> SocialProfileGatewayOutcome<ResidentProfileDetails?>

    func fetchNotes(
        avatarId: UUID,
        hasSession: Bool
    ) async -> SocialProfileGatewayOutcome<String>

    func updateNotes(
        avatarId: UUID,
        notes: String,
        hasSession: Bool
    ) async -> SocialProfileGatewayOutcome<String>
}

extension ResidentProfileGateway {
    func fetchProfile(avatarId: UUID, hasSession: Bool) async -> ResidentProfileFetchOutcome {
        await withCheckedContinuation { continuation in
            fetchProfile(id: avatarId, hasSession: hasSession) { outcome in
                switch outcome {
                case .live(let details):
                    continuation.resume(returning: .loaded(ResidentProfilePayload(
                        id: avatarId,
                        bio: details.bio,
                        firstLifeBio: details.firstLifeBio,
                        bornOn: details.bornOn,
                        isOnline: details.isOnline,
                        groups: details.groups.map(\.name).filter { !$0.isEmpty }
                    )))
                case .unsupported(let reason), .failed(let reason):
                    continuation.resume(returning: .unavailable(reason))
                }
            }
        }
    }

    func fetchProfileSummary(
        id: UUID,
        hasSession: Bool,
        completion: @escaping (SocialProfileGatewayOutcome<ResidentProfileDetails>) -> Void
    ) {
        fetchProfile(id: id, hasSession: hasSession, completion: completion)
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
        completion(.unsupported("Profile editing is not available on this gateway."))
    }

    func savePick(
        agentId: UUID,
        draft: ResidentProfilePickDraft,
        hasSession: Bool
    ) async -> SocialProfileGatewayOutcome<ResidentProfileDetails?> {
        _ = (agentId, draft)
        guard hasSession else {
            return .failed("Not connected to Second Life.")
        }
        return .unsupported("Saving picks is not available on this gateway.")
    }

    func deletePick(
        agentId: UUID,
        pickId: UUID,
        hasSession: Bool
    ) async -> SocialProfileGatewayOutcome<ResidentProfileDetails?> {
        _ = (agentId, pickId)
        guard hasSession else {
            return .failed("Not connected to Second Life.")
        }
        return .unsupported("Deleting picks is not available on this gateway.")
    }

    func saveClassified(
        agentId: UUID,
        draft: ResidentProfileClassifiedDraft,
        hasSession: Bool
    ) async -> SocialProfileGatewayOutcome<ResidentProfileDetails?> {
        _ = (agentId, draft)
        guard hasSession else {
            return .failed("Not connected to Second Life.")
        }
        return .unsupported("Saving classifieds is not available on this gateway.")
    }

    func deleteClassified(
        agentId: UUID,
        classifiedId: UUID,
        hasSession: Bool
    ) async -> SocialProfileGatewayOutcome<ResidentProfileDetails?> {
        _ = (agentId, classifiedId)
        guard hasSession else {
            return .failed("Not connected to Second Life.")
        }
        return .unsupported("Deleting classifieds is not available on this gateway.")
    }

    func fetchNotes(
        avatarId: UUID,
        hasSession: Bool
    ) async -> SocialProfileGatewayOutcome<String> {
        _ = avatarId
        guard hasSession else {
            return .failed("Not connected to Second Life.")
        }
        return .unsupported("Loading resident notes is not available on this gateway.")
    }

    func updateNotes(
        avatarId: UUID,
        notes: String,
        hasSession: Bool
    ) async -> SocialProfileGatewayOutcome<String> {
        _ = (avatarId, notes)
        guard hasSession else {
            return .failed("Not connected to Second Life.")
        }
        return .unsupported("Saving resident notes is not available on this gateway.")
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
        return .unsupported("Friend requests are not available on this gateway.")
    }

    func removeFriend(
        friendId: UUID,
        hasSession: Bool
    ) -> SocialProfileGatewayOutcome<Void> {
        _ = friendId
        guard hasSession else {
            return .failed("Not connected to Second Life.")
        }
        return .unsupported("Removing friends is not available on this gateway.")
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
        return .unsupported("Teleport offers are not available on this gateway.")
    }

    func requestMuteList(hasSession: Bool) -> SocialProfileGatewayOutcome<Void> {
        guard hasSession else {
            return .failed("Not connected to Second Life.")
        }
        return .unsupported("Mute list sync is not available on this gateway.")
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
        return .unsupported("Muting residents is not available on this gateway.")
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
        return .unsupported("Unmuting residents is not available on this gateway.")
    }
}

/// Pure-Swift LLSD XML parser for the Second Life `AgentProfile` capability.
enum AgentProfileLlsdCodec {
    static let acceptHeader = LlsdXmlCodec.llsdXmlContentType

    static func buildProfileURL(capabilityUrl: String, avatarId: UUID) -> URL? {
        let trimmed = capabilityUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let base = trimmed.hasSuffix("/") ? String(trimmed.dropLast()) : trimmed
        return URL(string: "\(base)/\(avatarId.uuidString.lowercased())")
    }

    static func parse(data: Data, expectedId: UUID) -> ResidentProfilePayload? {
        guard let parsed = LlsdXmlCodec.parseTopLevelMapWithArrayOfMaps(
            data,
            arrayKey: "groups"
        ) else {
            return nil
        }
        guard let rawId = parsed.entries["id"],
              let parsedId = UUID(uuidString: rawId),
              parsedId == expectedId else {
            return nil
        }

        let bio = parsed.entries["sl_about_text"].flatMap { value in
            value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : value
        }
        let firstLifeBio = parsed.entries["fl_about_text"].flatMap { value in
            value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : value
        }
        let bornOn: String? = parsed.entries["member_since"].flatMap { raw in
            let datePart = raw.components(separatedBy: "T").first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return datePart.isEmpty ? nil : datePart
        }
        let isOnline: Bool? = parsed.entries["online"].flatMap { raw in
            switch raw.lowercased() {
            case "true", "1": return true
            case "false", "0": return false
            default: return nil
            }
        }
        let groupNames = parsed.arrayMaps.compactMap { entry -> String? in
            guard let name = entry["name"], !name.isEmpty else { return nil }
            return name
        }
        return ResidentProfilePayload(
            id: parsedId,
            bio: bio,
            firstLifeBio: firstLifeBio,
            bornOn: bornOn,
            isOnline: isOnline,
            groups: groupNames
        )
    }
}

/// Capability-negotiated `ResidentProfileGateway` using Second Life's HTTP/LLSD
/// `AgentProfile` capability first and falling back to `linkpoint-base` UDP
/// `AvatarPropertiesRequest` on OpenSimulator grids.
final class LiveAgentProfileGateway: ResidentProfileGateway {
    typealias DataLoader = (URLRequest) async throws -> (Data, Int)
    typealias UdpFallback = (UUID) async -> ResidentProfilePayload?

    private let capabilityUrlProvider: () -> String?
    private let endpointPolicyProvider: () -> EndpointSecurityPolicy
    private let hasSessionProvider: () -> Bool
    private let hasUdpFallbackProvider: () -> Bool
    private let sessionHolder: EndpointPolicySessionHolder?
    private let dataLoader: DataLoader
    private let udpFallback: UdpFallback?

    /// Exposes the active `URLSessionConfiguration` for unit tests.
    var sessionConfiguration: URLSessionConfiguration? {
        sessionHolder?.currentConfiguration
    }

    /// Exposes the active `URLSessionDelegate` for unit tests.
    var sessionDelegate: URLSessionDelegate? {
        sessionHolder?.currentSession.delegate
    }

    init(
        capabilityUrlProvider: @escaping () -> String?,
        endpointPolicyProvider: @escaping () -> EndpointSecurityPolicy = { .publicOnly },
        hasSessionProvider: @escaping () -> Bool,
        hasUdpFallbackProvider: @escaping () -> Bool = { false },
        maxResponseBytes: Int = HttpResponseCapPolicy.maxCapabilityResponseBytes,
        sessionHolder: EndpointPolicySessionHolder? = nil,
        dataLoader: DataLoader? = nil,
        udpFallback: UdpFallback? = nil
    ) {
        self.capabilityUrlProvider = capabilityUrlProvider
        self.endpointPolicyProvider = endpointPolicyProvider
        self.hasSessionProvider = hasSessionProvider
        self.hasUdpFallbackProvider = hasUdpFallbackProvider
        self.udpFallback = udpFallback
        if let dataLoader {
            self.sessionHolder = nil
            self.dataLoader = dataLoader
        } else {
            let holder = sessionHolder ?? EndpointPolicySessionHolder(
                policy: endpointPolicyProvider(),
                timeoutIntervalForRequest: 30,
                timeoutIntervalForResource: 60
            )
            self.sessionHolder = holder
            self.dataLoader = { request in
                holder.updatePolicy(endpointPolicyProvider())
                let (data, response) = try await holder.boundedData(
                    for: request,
                    maxResponseBytes: maxResponseBytes
                )
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                return (data, status)
            }
        }
    }

    private func validatedAgentProfileCap() -> String? {
        guard let raw = capabilityUrlProvider()?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return nil
        }
        let policy = endpointPolicyProvider()
        guard let url = try? policy.validateUrl(raw) else { return nil }
        if !policy.isCapabilitySchemeAllowed(url) {
            return nil
        }
        return raw
    }

    var capabilityStatus: CapabilityAvailability {
        guard hasSessionProvider() else { return .unavailable }
        if validatedAgentProfileCap() != nil || hasUdpFallbackProvider() {
            return .available
        }
        return .unavailable
    }

    func fetchProfile(avatarId: UUID, hasSession: Bool) async -> ResidentProfileFetchOutcome {
        guard hasSession else {
            return .unavailable("Not connected to Second Life.")
        }

        if let capUrl = validatedAgentProfileCap(),
           let url = AgentProfileLlsdCodec.buildProfileURL(capabilityUrl: capUrl, avatarId: avatarId) {
            var request = URLRequest(url: url)
            request.httpMethod = "GET"
            request.setValue(AgentProfileLlsdCodec.acceptHeader, forHTTPHeaderField: "Accept")

            if let (data, status) = try? await dataLoader(request),
               (200 ... 299).contains(status),
               let payload = AgentProfileLlsdCodec.parse(data: data, expectedId: avatarId) {
                return .loaded(payload)
            }
        }

        if let udpFallback, let payload = await udpFallback(avatarId) {
            return .loaded(payload)
        }

        return .unavailable("Resident profile details are unavailable on this region.")
    }

    func fetchProfile(
        id: UUID,
        hasSession: Bool,
        completion: @escaping (SocialProfileGatewayOutcome<ResidentProfileDetails>) -> Void
    ) {
        Task {
            let outcome = await fetchProfile(avatarId: id, hasSession: hasSession)
            switch outcome {
            case .loaded(let payload):
                let details = ResidentProfileDetails(
                    bio: payload.bio,
                    firstLifeBio: payload.firstLifeBio,
                    bornOn: payload.bornOn,
                    groups: payload.groups.map { ResidentProfileGroup(id: ResidentProfile.nilUUID, name: $0) },
                    isOnline: payload.isOnline
                )
                completion(.live(details))
            case .unavailable(let reason):
                completion(.failed(reason))
            }
        }
    }
}

// MARK: - Parcel Administration Gateway

/// Authority context supplied to `ParcelAdminGateway` and `ExperienceCapabilityGateway`
/// so every mutation is verified via `ParcelAdminGatingPolicy.canPerform` at the gateway boundary.
public struct ParcelAdminAuthorityContext: Equatable, Sendable {
    public let parcel: ParcelAdminParcel?
    public let selfId: UUID?
    public let groups: [ParcelAdminGroup]
    public let estateOwnerId: UUID?
    public let isGodlike: Bool
    public let isEstateManager: Bool
    public let regionFlags: UInt64

    public init(
        parcel: ParcelAdminParcel?,
        selfId: UUID?,
        groups: [ParcelAdminGroup],
        estateOwnerId: UUID? = nil,
        isGodlike: Bool = false,
        isEstateManager: Bool = false,
        regionFlags: UInt64 = ParcelAdminGatingPolicy.regionFlagsAllowParcelChanges
    ) {
        self.parcel = parcel
        self.selfId = selfId
        self.groups = groups
        self.estateOwnerId = estateOwnerId
        self.isGodlike = isGodlike
        self.isEstateManager = isEstateManager
        self.regionFlags = regionFlags
    }

    public func canPerform(_ action: ParcelAdminAction) -> Bool {
        ParcelAdminGatingPolicy.canPerform(
            action,
            parcel: parcel,
            selfId: selfId,
            groups: groups,
            estateOwnerId: estateOwnerId,
            isGodlike: isGodlike,
            isEstateManager: isEstateManager,
            regionFlags: regionFlags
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
    let obscureMusic: Bool
    let obscureMedia: Bool
    let flags: UInt32?
    let salePrice: Int?
    let authorizedBuyerId: UUID?
    let updatesSaleInfo: Bool
    let requiredAction: ParcelAdminAction

    init(
        parcelLocalId: Int,
        name: String,
        descriptionText: String,
        musicUrl: String,
        mediaUrl: String,
        obscureMusic: Bool = false,
        obscureMedia: Bool = false,
        flags: UInt32? = nil,
        salePrice: Int? = nil,
        authorizedBuyerId: UUID? = nil,
        updatesSaleInfo: Bool = false,
        requiredAction: ParcelAdminAction = .editIdentity
    ) {
        self.parcelLocalId = parcelLocalId
        self.name = name
        self.descriptionText = descriptionText
        self.musicUrl = musicUrl
        self.mediaUrl = mediaUrl
        self.obscureMusic = obscureMusic
        self.obscureMedia = obscureMedia
        self.flags = flags
        self.salePrice = salePrice
        self.authorizedBuyerId = authorizedBuyerId
        self.updatesSaleInfo = updatesSaleInfo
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
    case selectedOwners

    var requiredAction: ParcelAdminAction {
        switch self {
        case .nonGroup: return .returnNonGroup
        case .groupSet: return .returnGroupSet
        case .groupOwned: return .returnGroupOwned
        case .selectedOwners: return .returnNonGroup
        }
    }

    var label: String {
        switch self {
        case .nonGroup: return "Non-Group Objects"
        case .groupSet: return "Group-Set Objects"
        case .groupOwned: return "Group-Owned Objects"
        case .selectedOwners: return "Selected Owners' Objects"
        }
    }
}

/// Request payload for `returnParcelObjects`.
struct ParcelReturnObjectsRequest: Equatable, Sendable {
    let parcelLocalId: Int
    let mode: ParcelReturnObjectsMode
    let ownerIds: [UUID]
    let requiredActions: [ParcelAdminAction]

    init(
        parcelLocalId: Int,
        mode: ParcelReturnObjectsMode,
        ownerIds: [UUID] = [],
        requiredActions: [ParcelAdminAction] = []
    ) {
        self.parcelLocalId = parcelLocalId
        self.mode = mode
        self.ownerIds = ownerIds
        self.requiredActions = requiredActions
    }

    /// Actions that must all be authorized by `ParcelAdminGatingPolicy.canPerform`
    /// before dispatching this return request.
    var effectiveRequiredActions: [ParcelAdminAction] {
        requiredActions.isEmpty ? [mode.requiredAction] : requiredActions
    }
}

/// Outcome returned by `ParcelAdminGateway.requestParcelObjectOwners`.
enum ParcelObjectOwnersGatewayOutcome: Equatable, Sendable {
    case loaded([ParcelObjectOwnerEntry])
    case unsupported(String)
    case failed(String)
}

/// Pure-Swift selector routing decision for `ParcelReturnObjects` (Low 199) and
/// `ParcelObjectOwnersRequest` (Low 56), ensuring targeted `RT_LIST` (`1 << 4`)
/// requests never fall back to blanket return masks when unsupported.
enum ParcelReturnObjectsSelectorRouter {
    /// Second Life `llparcel.h` `RT_OWNER` (`1 << 1`).
    static let returnTypeOwner: Int32 = 1 << 1
    /// Second Life `llparcel.h` `RT_GROUP` (`1 << 2`).
    static let returnTypeGroup: Int32 = 1 << 2
    /// Second Life `llparcel.h` `RT_OTHER` (`1 << 3`).
    static let returnTypeOther: Int32 = 1 << 3
    /// Second Life `llparcel.h` `RT_LIST` (`1 << 4`).
    static let returnTypeList: Int32 = 1 << 4

    enum ReturnDispatchPlan: Equatable, Sendable {
        case targetedWithReturnType(selector: String, returnType: Int32)
        case targetedOwnerListOnly(selector: String)
        case blanket(selector: String, returnType: Int32)
        case invalidEmptyOwnerList
        case unsupported(String)
    }

    enum ObjectOwnersQueryPlan: Equatable, Sendable {
        case withTimeout(selector: String)
        case withoutTimeout(selector: String)
        case unsupported(String)
    }

    static func returnPlan(
        for request: ParcelReturnObjectsRequest,
        respondsTo: (String) -> Bool
    ) -> ReturnDispatchPlan {
        if request.mode == .selectedOwners || !request.ownerIds.isEmpty {
            guard !request.ownerIds.isEmpty else {
                return .invalidEmptyOwnerList
            }
            for selector in LinkpointBaseCapabilities.returnParcelObjectsByOwnerWithTypeSelectors
                where respondsTo(selector) {
                return .targetedWithReturnType(selector: selector, returnType: returnTypeList)
            }
            for selector in LinkpointBaseCapabilities.returnParcelObjectsOwnerListOnlySelectors
                where respondsTo(selector) {
                return .targetedOwnerListOnly(selector: selector)
            }
            return .unsupported(
                "Per-owner parcel object returns (RT_LIST) are not yet exported by this linkpoint-base build."
            )
        }

        let blanketSelector = "returnParcelObjectsLocalId:returnType:"
        guard respondsTo(blanketSelector) else {
            return .unsupported(
                "Parcel object return verbs are not yet exported by this linkpoint-base build."
            )
        }
        let returnType: Int32
        switch request.mode {
        case .nonGroup:
            returnType = returnTypeOther
        case .groupOwned:
            returnType = returnTypeGroup
        case .groupSet:
            returnType = returnTypeOwner
        case .selectedOwners:
            return .invalidEmptyOwnerList
        }
        return .blanket(selector: blanketSelector, returnType: returnType)
    }

    static func objectOwnersQueryPlan(
        respondsTo: (String) -> Bool
    ) -> ObjectOwnersQueryPlan {
        for selector in LinkpointBaseCapabilities.parcelObjectOwnersTimeoutSelectors
            where respondsTo(selector) {
            return .withTimeout(selector: selector)
        }
        for selector in LinkpointBaseCapabilities.parcelObjectOwnersSimpleSelectors
            where respondsTo(selector) {
            return .withoutTimeout(selector: selector)
        }
        return .unsupported(
            "Parcel object owner queries (ParcelObjectOwnersRequest) are not yet exported by this linkpoint-base build."
        )
    }
}

/// Estate covenant payload returned by `ParcelAdminGateway.requestEstateCovenant`.
struct ParcelCovenantReply: Equatable, Sendable {
    let covenantId: UUID?
    let covenantText: String
    let estateName: String
    let estateOwnerName: String?
    let updatedTimestamp: Int64?

    private static let zeroUUIDString = "00000000-0000-0000-0000-000000000000"

    init(
        covenantId: UUID? = nil,
        covenantText: String = "",
        estateName: String = "",
        estateOwnerName: String? = nil,
        updatedTimestamp: Int64? = nil
    ) {
        self.covenantId = covenantId
        self.covenantText = covenantText
        self.estateName = estateName
        self.estateOwnerName = estateOwnerName
        self.updatedTimestamp = updatedTimestamp
    }

    var requiresAcceptance: Bool {
        covenantId.map { $0.uuidString != Self.zeroUUIDString } ?? false
    }
}

/// Outcome returned by `ParcelAdminGateway.requestEstateCovenant`.
enum ParcelCovenantGatewayOutcome: Equatable, Sendable {
    case loaded(ParcelCovenantReply)
    case unsupported(String)
    case failed(String)
}

/// Request payload for buying a parcel personally or for an active group.
struct ParcelBuyRequest: Equatable, Sendable {
    let parcelLocalId: Int
    let forGroup: Bool
    let groupId: UUID?
    let removeContribution: Bool
    let parcelArea: Int
    let parcelPrice: Int

    init(
        parcelLocalId: Int,
        forGroup: Bool = false,
        groupId: UUID? = nil,
        removeContribution: Bool = false,
        parcelArea: Int = 0,
        parcelPrice: Int = 0
    ) {
        self.parcelLocalId = parcelLocalId
        self.forGroup = forGroup
        self.groupId = groupId
        self.removeContribution = removeContribution
        self.parcelArea = parcelArea
        self.parcelPrice = parcelPrice
    }
}

/// Request payload for purchasing a timed parcel access pass (`ParcelBuyPass`, Low 206).
struct ParcelBuyPassRequest: Equatable, Sendable {
    let parcelLocalId: Int
    let passPrice: Int
    let passHours: Double

    init(
        parcelLocalId: Int,
        passPrice: Int = 0,
        passHours: Double = 0
    ) {
        self.parcelLocalId = parcelLocalId
        self.passPrice = passPrice
        self.passHours = passHours
    }
}

/// Request payload for deeding an owned parcel to a group.
struct ParcelDeedRequest: Equatable, Sendable {
    let parcelLocalId: Int
    let groupId: UUID
    let contributeWithDeed: Bool

    init(
        parcelLocalId: Int,
        groupId: UUID,
        contributeWithDeed: Bool = false
    ) {
        self.parcelLocalId = parcelLocalId
        self.groupId = groupId
        self.contributeWithDeed = contributeWithDeed
    }
}

/// Request payload for abandoning an owned parcel.
struct ParcelAbandonRequest: Equatable, Sendable {
    let parcelLocalId: Int
}

/// Mode for 2D 4-meter grid parcel boundary mutations (`ParcelDivide` / `ParcelJoin`).
public enum ParcelGridMutationMode: String, Identifiable, Equatable, Sendable {
    case divide
    case join

    public var id: String { rawValue }

    public var requiredAction: ParcelAdminAction {
        switch self {
        case .divide: return .subdivideLand
        case .join: return .joinLand
        }
    }
}

/// 4-meter-aligned region selection rectangle (`0...256` metres) for
/// `ParcelDivide` and `ParcelJoin` simulator messages.
public struct ParcelGridSelection: Equatable, Sendable {
    public enum Edge: String, CaseIterable, Sendable {
        case west
        case south
        case east
        case north
    }

    public static let gridStepMetres = 4
    public static let regionMinMetres = 0
    public static let regionMaxMetres = 256
    public static let minimumDivideAreaSquareMetres = 16
    public static let minimumJoinAreaSquareMetres = 32

    public var west: Int
    public var south: Int
    public var east: Int
    public var north: Int

    public init(west: Int, south: Int, east: Int, north: Int) {
        self.west = west
        self.south = south
        self.east = east
        self.north = north
    }

    public var westFloat: Float { Float(west) }
    public var southFloat: Float { Float(south) }
    public var eastFloat: Float { Float(east) }
    public var northFloat: Float { Float(north) }

    public var widthMetres: Int { max(0, east - west) }
    public var heightMetres: Int { max(0, north - south) }

    /// Area in square metres: `(east - west) * (north - south)` when ordered, else `0`.
    public var areaSquareMetres: Int {
        guard east > west, north > south else { return 0 }
        return (east - west) * (north - south)
    }

    /// Number of 4m x 4m (16 m²) land units covered by the selection.
    public var unitCount: Int {
        areaSquareMetres / Self.minimumDivideAreaSquareMetres
    }

    public var isAlignedToGrid: Bool {
        west % Self.gridStepMetres == 0
            && south % Self.gridStepMetres == 0
            && east % Self.gridStepMetres == 0
            && north % Self.gridStepMetres == 0
    }

    public var isWithinRegionBounds: Bool {
        west >= Self.regionMinMetres
            && south >= Self.regionMinMetres
            && east <= Self.regionMaxMetres
            && north <= Self.regionMaxMetres
    }

    public var isValidBounds: Bool {
        isAlignedToGrid
            && isWithinRegionBounds
            && west < east
            && south < north
            && areaSquareMetres >= Self.minimumDivideAreaSquareMetres
    }

    public func isValid(for mode: ParcelGridMutationMode) -> Bool {
        guard isValidBounds else { return false }
        switch mode {
        case .divide:
            return areaSquareMetres >= Self.minimumDivideAreaSquareMetres
        case .join:
            return areaSquareMetres >= Self.minimumJoinAreaSquareMetres
        }
    }

    public var boundsSummary: String {
        "\(areaSquareMetres) m\u{00B2} (W \(west)m, S \(south)m, E \(east)m, N \(north)m)"
    }

    public static func snapDown(_ metres: Double) -> Int {
        guard metres.isFinite else { return regionMinMetres }
        let clamped = min(max(metres, Double(regionMinMetres)), Double(regionMaxMetres))
        return Int(floor(clamped / Double(gridStepMetres))) * gridStepMetres
    }

    public static func snapUp(_ metres: Double) -> Int {
        guard metres.isFinite else { return gridStepMetres }
        let clamped = min(max(metres, Double(regionMinMetres)), Double(regionMaxMetres))
        return Int(ceil(clamped / Double(gridStepMetres))) * gridStepMetres
    }

    /// Builds a normalized 4-meter-snapped rectangle from a 2D drag gesture
    /// in region-local metres (`0...256`).
    public static func fromDrag(
        startX: Double,
        startY: Double,
        endX: Double,
        endY: Double
    ) -> ParcelGridSelection {
        let minX = min(startX, endX)
        let maxX = max(startX, endX)
        let minY = min(startY, endY)
        let maxY = max(startY, endY)

        var w = min(snapDown(minX), regionMaxMetres - gridStepMetres)
        var e = max(snapUp(maxX), w + gridStepMetres)
        if e > regionMaxMetres {
            e = regionMaxMetres
            w = max(regionMinMetres, min(w, e - gridStepMetres))
        }

        var s = min(snapDown(minY), regionMaxMetres - gridStepMetres)
        var n = max(snapUp(maxY), s + gridStepMetres)
        if n > regionMaxMetres {
            n = regionMaxMetres
            s = max(regionMinMetres, min(s, n - gridStepMetres))
        }

        return ParcelGridSelection(west: w, south: s, east: e, north: n)
    }

    /// Returns a sensible initial 8m x 8m (64 m²) snapped selection near `selfPosition`
    /// (valid for both Subdivide and Join).
    public static func defaultSelection(near selfPosition: (x: Double, y: Double)?) -> ParcelGridSelection {
        guard let pos = selfPosition else {
            return ParcelGridSelection(west: 0, south: 0, east: 16, north: 16)
        }
        let centerX = snapDown(pos.x)
        let centerY = snapDown(pos.y)
        let w = max(regionMinMetres, min(centerX - gridStepMetres, regionMaxMetres - 8))
        let s = max(regionMinMetres, min(centerY - gridStepMetres, regionMaxMetres - 8))
        return ParcelGridSelection(west: w, south: s, east: w + 8, north: s + 8)
    }

    /// Adjusts a single boundary edge by a 4-meter step while keeping the
    /// rectangle within `0...256` and at least 4m wide/tall.
    public func adjusted(edge: Edge, deltaMetres: Int) -> ParcelGridSelection {
        let snappedDelta = (deltaMetres / Self.gridStepMetres) * Self.gridStepMetres
        guard snappedDelta != 0 else { return self }
        var next = self
        switch edge {
        case .west:
            next.west = max(Self.regionMinMetres, min(west + snappedDelta, east - Self.gridStepMetres))
        case .east:
            next.east = min(Self.regionMaxMetres, max(east + snappedDelta, west + Self.gridStepMetres))
        case .south:
            next.south = max(Self.regionMinMetres, min(south + snappedDelta, north - Self.gridStepMetres))
        case .north:
            next.north = min(Self.regionMaxMetres, max(north + snappedDelta, south + Self.gridStepMetres))
        }
        return next
    }
}

/// Request payload for `ParcelDivide` (4-meter-aligned region bounds).
struct ParcelDivideRequest: Equatable, Sendable {
    static let requiredGroupPower: ParcelGroupPowers = ParcelGroupPowers.landDivideJoin

    let parcelLocalId: Int
    let selection: ParcelGridSelection

    var west: Float { selection.westFloat }
    var south: Float { selection.southFloat }
    var east: Float { selection.eastFloat }
    var north: Float { selection.northFloat }
}

/// Request payload for `ParcelJoin` (4-meter-aligned region bounds).
struct ParcelJoinRequest: Equatable, Sendable {
    static let requiredGroupPower: ParcelGroupPowers = ParcelGroupPowers.landDivideJoin

    let parcelLocalId: Int
    let selection: ParcelGridSelection

    var west: Float { selection.westFloat }
    var south: Float { selection.southFloat }
    var east: Float { selection.eastFloat }
    var north: Float { selection.northFloat }
}

/// Outcome returned by `ParcelAdminGateway` mutations.
enum ParcelAdminGatewayOutcome: Equatable, Sendable {
    case sent
    case notAuthorized
    case unsupported(String)
    case failed(String)
}

/// Protocol-typed gateway for live parcel administration and land-transfer mutations
/// (`updateParcelProperties`, `updateParcelAccessList`, `returnParcelObjects`,
/// `requestEstateCovenant`, `buyParcel`, `deedParcel`, `abandonParcel`).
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

    func requestParcelAccessList(
        parcelLocalId: Int,
        isBanList: Bool,
        hasSession: Bool
    ) -> ParcelAdminGatewayOutcome

    func requestParcelObjectOwners(
        parcelLocalId: Int,
        hasSession: Bool
    ) async -> ParcelObjectOwnersGatewayOutcome

    func requestEstateCovenant(
        parcelLocalId: Int,
        hasSession: Bool
    ) async -> ParcelCovenantGatewayOutcome

    func buyParcel(
        _ request: ParcelBuyRequest,
        groups: [ParcelAdminGroup],
        hasSession: Bool
    ) -> ParcelAdminGatewayOutcome

    func buyParcelPass(
        _ request: ParcelBuyPassRequest,
        hasSession: Bool
    ) -> ParcelAdminGatewayOutcome

    func deedParcel(
        _ request: ParcelDeedRequest,
        authority: ParcelAdminAuthorityContext,
        hasSession: Bool
    ) -> ParcelAdminGatewayOutcome

    func abandonParcel(
        _ request: ParcelAbandonRequest,
        authority: ParcelAdminAuthorityContext,
        hasSession: Bool
    ) -> ParcelAdminGatewayOutcome

    func divideParcel(
        _ request: ParcelDivideRequest,
        authority: ParcelAdminAuthorityContext,
        hasSession: Bool
    ) -> ParcelAdminGatewayOutcome

    func joinParcel(
        _ request: ParcelJoinRequest,
        authority: ParcelAdminAuthorityContext,
        hasSession: Bool
    ) -> ParcelAdminGatewayOutcome
}

extension ParcelAdminGateway {
    func requestParcelAccessList(
        parcelLocalId: Int,
        isBanList: Bool,
        hasSession: Bool
    ) -> ParcelAdminGatewayOutcome {
        _ = (parcelLocalId, isBanList)
        guard hasSession else {
            return .failed("Not connected to grid")
        }
        return .unsupported("Parcel access-list requests are pending linkpoint-base support.")
    }

    func requestParcelObjectOwners(
        parcelLocalId: Int,
        hasSession: Bool
    ) async -> ParcelObjectOwnersGatewayOutcome {
        _ = parcelLocalId
        guard hasSession else {
            return .failed("Not connected to grid")
        }
        return .unsupported("Parcel object owner queries are pending linkpoint-base support.")
    }

    func requestEstateCovenant(
        parcelLocalId: Int,
        hasSession: Bool
    ) async -> ParcelCovenantGatewayOutcome {
        _ = parcelLocalId
        guard hasSession else {
            return .failed("Not connected to grid")
        }
        return .unsupported("Estate covenant requests are pending linkpoint-base support.")
    }

    func buyParcel(
        _ request: ParcelBuyRequest,
        groups: [ParcelAdminGroup],
        hasSession: Bool
    ) -> ParcelAdminGatewayOutcome {
        if request.forGroup,
           !ParcelAdminGatingPolicy.canBuyForGroup(groupId: request.groupId, groups: groups) {
            return .notAuthorized
        }
        guard hasSession else {
            return .failed("Not connected to grid")
        }
        return .unsupported("Parcel purchase verbs are pending linkpoint-base support.")
    }

    func buyParcelPass(
        _ request: ParcelBuyPassRequest,
        hasSession: Bool
    ) -> ParcelAdminGatewayOutcome {
        _ = request
        guard hasSession else {
            return .failed("Not connected to grid")
        }
        return .unsupported("Parcel pass purchase verbs are pending linkpoint-base support.")
    }

    func deedParcel(
        _ request: ParcelDeedRequest,
        authority: ParcelAdminAuthorityContext,
        hasSession: Bool
    ) -> ParcelAdminGatewayOutcome {
        _ = request
        guard authority.canPerform(.deedToGroup) else {
            return .notAuthorized
        }
        guard hasSession else {
            return .failed("Not connected to grid")
        }
        return .unsupported("Parcel deeding verbs are pending linkpoint-base support.")
    }

    func abandonParcel(
        _ request: ParcelAbandonRequest,
        authority: ParcelAdminAuthorityContext,
        hasSession: Bool
    ) -> ParcelAdminGatewayOutcome {
        _ = request
        guard authority.canPerform(.abandonLand) else {
            return .notAuthorized
        }
        guard hasSession else {
            return .failed("Not connected to grid")
        }
        return .unsupported("Parcel abandonment verbs are pending linkpoint-base support.")
    }

    func divideParcel(
        _ request: ParcelDivideRequest,
        authority: ParcelAdminAuthorityContext,
        hasSession: Bool
    ) -> ParcelAdminGatewayOutcome {
        guard authority.canPerform(.subdivideLand) else {
            return .notAuthorized
        }
        guard request.selection.isValid(for: .divide) else {
            return .failed("Invalid 4-meter selection bounds for parcel subdivide.")
        }
        guard hasSession else {
            return .failed("Not connected to grid")
        }
        return .unsupported("Parcel subdivide verbs are pending linkpoint-base support.")
    }

    func joinParcel(
        _ request: ParcelJoinRequest,
        authority: ParcelAdminAuthorityContext,
        hasSession: Bool
    ) -> ParcelAdminGatewayOutcome {
        guard authority.canPerform(.joinLand) else {
            return .notAuthorized
        }
        guard request.selection.isValid(for: .join) else {
            return .failed("Invalid 4-meter selection bounds for parcel join.")
        }
        guard hasSession else {
            return .failed("Not connected to grid")
        }
        return .unsupported("Parcel join verbs are pending linkpoint-base support.")
    }
}

/// Protocol-typed gateway for Region & Estate administration (`RequestRegionInfo`,
/// `EstateOwnerMessage`, and `LandStatRequest` / `LandStatReply`).
protocol RegionEstateGateway {
    var capabilityStatus: CapabilityAvailability { get }

    func requestRegionInfo(
        hasSession: Bool
    ) async -> RegionEstateInfoGatewayOutcome

    func sendEstateOwnerMessage(
        method: String,
        params: [String],
        authority: RegionEstateAuthorityContext,
        requiredAction: RegionEstateAction,
        hasSession: Bool
    ) -> RegionEstateGatewayOutcome

    func requestTopObjects(
        kind: TopObjectsKind,
        filter: String,
        authority: RegionEstateAuthorityContext,
        hasSession: Bool
    ) async -> TopObjectsGatewayOutcome

    func returnTopObjects(
        taskIds: [UUID],
        ownerId: UUID?,
        authority: RegionEstateAuthorityContext,
        hasSession: Bool
    ) -> RegionEstateGatewayOutcome
}

extension RegionEstateGateway {
    func requestRegionInfo(
        hasSession: Bool
    ) async -> RegionEstateInfoGatewayOutcome {
        guard hasSession else {
            return .failed("Not connected to grid")
        }
        return .unsupported("Region info requests are pending linkpoint-base support.")
    }

    func sendEstateOwnerMessage(
        method: String,
        params: [String],
        authority: RegionEstateAuthorityContext,
        requiredAction: RegionEstateAction,
        hasSession: Bool
    ) -> RegionEstateGatewayOutcome {
        _ = (method, params)
        guard authority.canPerform(requiredAction) else {
            return .notAuthorized
        }
        guard hasSession else {
            return .failed("Not connected to grid")
        }
        return .unsupported("Estate owner commands are pending linkpoint-base support.")
    }

    func requestTopObjects(
        kind: TopObjectsKind,
        filter: String,
        authority: RegionEstateAuthorityContext,
        hasSession: Bool
    ) async -> TopObjectsGatewayOutcome {
        _ = (kind, filter)
        guard authority.canPerform(.queryTopObjects) else {
            return .notAuthorized
        }
        guard hasSession else {
            return .failed("Not connected to grid")
        }
        return .unsupported("Top Objects queries are pending linkpoint-base support.")
    }

    func returnTopObjects(
        taskIds: [UUID],
        ownerId: UUID?,
        authority: RegionEstateAuthorityContext,
        hasSession: Bool
    ) -> RegionEstateGatewayOutcome {
        _ = (taskIds, ownerId)
        let action: RegionEstateAction = ownerId != nil ? .returnTopObjectsByOwner : .returnTopObject
        guard authority.canPerform(action) else {
            return .notAuthorized
        }
        guard hasSession else {
            return .failed("Not connected to grid")
        }
        return .unsupported("Top Objects return commands are pending linkpoint-base support.")
    }
}

/// Default Region & Estate gateway when `linkpoint_base` has not yet exported
/// Region/Estate verbs. Always enforces `RegionEstateAuthorityContext.canPerform`
/// before reporting `.unsupported`.
struct PendingBaseRegionEstateGateway: RegionEstateGateway {
    var capabilityStatus: CapabilityAvailability { .pendingBase }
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
        guard request.effectiveRequiredActions.allSatisfy({ authority.canPerform($0) }) else {
            return .notAuthorized
        }
        guard hasSession else {
            return .failed("Not connected to grid")
        }
        if request.mode == .selectedOwners {
            guard !request.ownerIds.isEmpty else {
                return .failed("Select at least one owner before returning objects.")
            }
            return .unsupported("Per-owner parcel object returns (RT_LIST) are pending linkpoint-base support.")
        }
        return .unsupported("Parcel object returns are pending linkpoint-base support.")
    }

    func requestParcelObjectOwners(
        parcelLocalId: Int,
        hasSession: Bool
    ) async -> ParcelObjectOwnersGatewayOutcome {
        _ = parcelLocalId
        guard hasSession else {
            return .failed("Not connected to grid")
        }
        return .unsupported("Parcel object owner queries are pending linkpoint-base support.")
    }

    func requestEstateCovenant(
        parcelLocalId: Int,
        hasSession: Bool
    ) async -> ParcelCovenantGatewayOutcome {
        _ = parcelLocalId
        guard hasSession else {
            return .failed("Not connected to grid")
        }
        return .unsupported("Estate covenant requests are pending linkpoint-base support.")
    }

    func buyParcel(
        _ request: ParcelBuyRequest,
        groups: [ParcelAdminGroup],
        hasSession: Bool
    ) -> ParcelAdminGatewayOutcome {
        if request.forGroup,
           !ParcelAdminGatingPolicy.canBuyForGroup(groupId: request.groupId, groups: groups) {
            return .notAuthorized
        }
        guard hasSession else {
            return .failed("Not connected to grid")
        }
        return .unsupported("Parcel purchase verbs are pending linkpoint-base support.")
    }

    func deedParcel(
        _ request: ParcelDeedRequest,
        authority: ParcelAdminAuthorityContext,
        hasSession: Bool
    ) -> ParcelAdminGatewayOutcome {
        _ = request
        guard authority.canPerform(.deedToGroup) else {
            return .notAuthorized
        }
        guard hasSession else {
            return .failed("Not connected to grid")
        }
        return .unsupported("Parcel deeding verbs are pending linkpoint-base support.")
    }

    func abandonParcel(
        _ request: ParcelAbandonRequest,
        authority: ParcelAdminAuthorityContext,
        hasSession: Bool
    ) -> ParcelAdminGatewayOutcome {
        _ = request
        guard authority.canPerform(.abandonLand) else {
            return .notAuthorized
        }
        guard hasSession else {
            return .failed("Not connected to grid")
        }
        return .unsupported("Parcel abandonment verbs are pending linkpoint-base support.")
    }

    func divideParcel(
        _ request: ParcelDivideRequest,
        authority: ParcelAdminAuthorityContext,
        hasSession: Bool
    ) -> ParcelAdminGatewayOutcome {
        guard authority.canPerform(.subdivideLand) else {
            return .notAuthorized
        }
        guard request.selection.isValid(for: .divide) else {
            return .failed("Invalid 4-meter selection bounds for parcel subdivide.")
        }
        guard hasSession else {
            return .failed("Not connected to grid")
        }
        return .unsupported("Parcel subdivide verbs are pending linkpoint-base support.")
    }

    func joinParcel(
        _ request: ParcelJoinRequest,
        authority: ParcelAdminAuthorityContext,
        hasSession: Bool
    ) -> ParcelAdminGatewayOutcome {
        guard authority.canPerform(.joinLand) else {
            return .notAuthorized
        }
        guard request.selection.isValid(for: .join) else {
            return .failed("Invalid 4-meter selection bounds for parcel join.")
        }
        guard hasSession else {
            return .failed("Not connected to grid")
        }
        return .unsupported("Parcel join verbs are pending linkpoint-base support.")
    }
}

// MARK: - Group Chat & Conference Moderation Gateway (`ChatSessionRequest`)

/// Protocol-typed gateway for Second Life `ChatSessionRequest` group chat and
/// conference IM text/voice moderation.
protocol GroupChatModerationGateway {
    /// Honest availability status for `ChatSessionRequest` moderation.
    var capabilityStatus: CapabilityAvailability { get }

    /// Send a single-participant or session-wide moderation update.
    func moderate(
        sessionId: UUID,
        action: GroupChatModerationAction,
        targetAgentId: UUID?,
        targetDisplayName: String?,
        hasSession: Bool
    ) async -> GroupChatModerationOutcome
}

/// Default gateway when `ChatSessionRequest` is not wired or unavailable.
struct UnavailableGroupChatModerationGateway: GroupChatModerationGateway {
    var capabilityStatus: CapabilityAvailability { .unavailable }

    func moderate(
        sessionId: UUID,
        action: GroupChatModerationAction,
        targetAgentId: UUID?,
        targetDisplayName: String?,
        hasSession: Bool
    ) async -> GroupChatModerationOutcome {
        _ = (sessionId, action, targetAgentId, targetDisplayName)
        guard hasSession else {
            return .unavailable("Not connected to Second Life.")
        }
        return .unavailable("Chat moderation is unavailable on this region.")
    }
}

/// Live HTTP/LLSD `ChatSessionRequest` moderation gateway, validating capability
/// URLs through `EndpointSecurityPolicy` and sending POST requests through the
/// policy holder's pinned transport (c966: opted-in cleartext caps never ride
/// URLSession-direct, where release ATS would block them).
final class LiveGroupChatModerationGateway: GroupChatModerationGateway {
    typealias DataLoader = (URLRequest) async throws -> (Data, Int)

    private let capabilityUrlProvider: () -> String?
    private let endpointPolicyProvider: () -> EndpointSecurityPolicy
    private let hasSessionProvider: () -> Bool
    private let dataLoader: DataLoader

    init(
        capabilityUrlProvider: @escaping () -> String?,
        endpointPolicyProvider: @escaping () -> EndpointSecurityPolicy = { .publicOnly },
        hasSessionProvider: @escaping () -> Bool,
        dataLoader: DataLoader? = nil
    ) {
        self.capabilityUrlProvider = capabilityUrlProvider
        self.endpointPolicyProvider = endpointPolicyProvider
        self.hasSessionProvider = hasSessionProvider
        if let dataLoader {
            self.dataLoader = dataLoader
        } else {
            let holder = EndpointPolicySessionHolder(
                policy: endpointPolicyProvider(),
                timeoutIntervalForRequest: 30,
                timeoutIntervalForResource: 60
            )
            self.dataLoader = { request in
                holder.updatePolicy(endpointPolicyProvider())
                let (data, response) = try await holder.boundedData(
                    for: request,
                    maxResponseBytes: HttpResponseCapPolicy.maxCapabilityResponseBytes
                )
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                return (data, status)
            }
        }
    }

    private func validatedChatSessionRequestURL() -> URL? {
        guard let raw = capabilityUrlProvider()?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return nil
        }
        let policy = endpointPolicyProvider()
        guard let url = try? policy.validateUrl(raw) else { return nil }
        if !policy.isCapabilitySchemeAllowed(url) {
            return nil
        }
        return url
    }

    var capabilityStatus: CapabilityAvailability {
        guard hasSessionProvider() else { return .unavailable }
        return validatedChatSessionRequestURL() != nil ? .available : .unavailable
    }

    func moderate(
        sessionId: UUID,
        action: GroupChatModerationAction,
        targetAgentId: UUID?,
        targetDisplayName: String?,
        hasSession: Bool
    ) async -> GroupChatModerationOutcome {
        guard hasSession else {
            return .unavailable("Not connected to Second Life.")
        }
        guard let capUrl = validatedChatSessionRequestURL() else {
            return .unavailable("Chat moderation is unavailable on this region.")
        }
        guard let body = LlsdXmlCodec.encodeChatSessionModeration(
            sessionId: sessionId,
            action: action,
            targetAgentId: targetAgentId
        ) else {
            return .failed("Select a participant before applying this moderation action.")
        }

        var request = URLRequest(url: capUrl)
        request.httpMethod = "POST"
        request.httpBody = body
        request.httpShouldHandleCookies = false
        request.setValue(LlsdXmlCodec.llsdXmlContentType, forHTTPHeaderField: "Content-Type")
        request.setValue(LlsdXmlCodec.llsdXmlContentType, forHTTPHeaderField: "Accept")

        do {
            let (data, status) = try await dataLoader(request)
            if (200 ... 299).contains(status) {
                if let errorDetail = Self.extractErrorMessage(from: data) {
                    return .failed(errorDetail)
                }
                return .succeeded(action.successMessage(targetDisplayName: targetDisplayName))
            }
            if let errorDetail = Self.extractErrorMessage(from: data) {
                return .failed("Moderation failed (\(status)): \(errorDetail)")
            }
            return .failed("Moderation request failed (HTTP \(status)).")
        } catch {
            return .failed("Moderation request failed: \(error.localizedDescription)")
        }
    }

    private static func extractErrorMessage(from data: Data) -> String? {
        guard !data.isEmpty,
              let map = LlsdXmlCodec.parseTopLevelMap(data) else {
            return nil
        }
        if let success = map["success"]?.lowercased(),
           success == "false" || success == "0" {
            if let error = map["error"]?.trimmingCharacters(in: .whitespacesAndNewlines),
               !error.isEmpty {
                return error
            }
            return "The region rejected the moderation request."
        }
        if let error = map["error"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !error.isEmpty {
            return error
        }
        return nil
    }
}
